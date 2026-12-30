/*
 * learnwork.c - what src/learn.c works out of each function of a C file, before
 * it writes any JP10: the blocks, the loops, what each instruction reads and
 * writes, the values, and their types.
 *
 *   self/cparse/learnwork FILE.c FOLDER [OPTIONS]
 *
 * self/learnwork.j10 writes the same from self/learn.j10, and
 * self/learntest.sh compares the two.  It takes src/learn.c whole, for its
 * static functions, and does the first half of its translate().
 */
#define _GNU_SOURCE
#include "../../src/learn.c"
#include <malloc.h>

#include "learnwrap.h"

/* translate(), up to the values */
static void first_half(LFn *F)
{
    const char *why;
    int i, k, n = 0;

    F->in = xmalloc(sizeof *F->in * (size_t)(F->c->ninsns + 1));
    for (i = 0; i < F->c->ninsns; i++)
        if (!is_nop(&F->c->insns[i]))
            F->in[n++] = F->c->insns[i];
    F->ninsns = n;
    if (F->ninsns == 0)
        refuse(-1, "no instructions");
    F->has_result = fn_returns_value(F->c);
    if (F->has_result) {
        char *t = jp10_type(F->c->type, &why);

        if (t == NULL)
            refuse(-1, "the function gives %s", why);
        snprintf(F->result_type, sizeof F->result_type, "%s", t);
        F->result_reg = result_reg_of(F->c);
    }
    if (F->c->nparams > 6)
        refuse(-1, "more than six parameters");
    for (k = 0; k < F->c->nparams; k++)
        if (jp10_type(F->c->params[k].type, &why) == NULL)
            refuse(-1, "the parameter %s is %s", F->c->params[k].name, why);
    for (k = 0; k < F->c->nvars; k++)
        if (F->c->vars[k].type != NULL && jp10_type(F->c->vars[k].type, &why) == NULL)
            refuse(-1, "the variable %s is %s", F->c->vars[k].name, why);
    /* A jump whose target is not known, as goto *p makes, is one out of the
     * function.  make_blocks() reads block_of[-1] for it instead
     * (changeover.md), so it gets an address here that no instruction has. */
    for (i = 0; i < F->ninsns; i++)
        if (F->in[i].mn[0] == 'j' && !F->in[i].has_target) {
            F->in[i].has_target = 1;
            F->in[i].target = ~0UL;
        }
    prologue(F);
    make_blocks(F);
    dominators(F);
    loops(F);
    liveness(F);
    values(F);
    make_webs(F);
}

static void show_name(const char *s)
{
    if (s == NULL)
        printf(" -");
    else
        printf(" \"%s\"", s);
}

static void show_blocks(const LFn *F)
{
    int i, k;

    for (i = 0; i < F->nb; i++) {
        const LBlock *b = &F->b[i];

        printf("  block %d: %d to %d ends %d goes %d %d order %d above %d loop %d short %d from", i, b->start,
               b->end, b->term, b->taken, b->fall, b->rpo, b->idom, b->loop, b->retchain);
        for (k = 0; k < b->npred; k++)
            printf(" %d", b->pred[k]);
        printf(" live %x\n", F->live_in[i]);
    }
    for (i = 0; i < F->nloops; i++) {
        printf("  loop %d after %d around %d has", F->loops[i].header, F->loops[i].follow, F->loops[i].parent);
        for (k = 0; k < F->nb; k++)
            if (F->loops[i].body[k])
                printf(" %d", k);
        printf("\n");
    }
}

static void show_values(LFn *F)
{
    int i, r;

    for (i = 0; i < F->ninsns; i++) {
        unsigned use, def, clob, two;

        effects(F, i, &use, &def, &clob, &two);
        printf("  %d", i);
        show_name(F->in[i].text);
        printf(" skip %d block %d reads %x writes %x loses %x keeps %x:", F->skip[i], F->block_of[i], use, def,
               clob, two);
        for (r = 0; r < NR; r++) {
            if (use & bit(r))
                printf(" %d=%d", r, F->web_of[F->at[i][r]]);
            if (F->dfn[i][r] >= 0)
                printf(" %d:%d", r, F->web_of[F->dfn[i][r]]);
        }
        printf("\n");
    }
    for (i = 0; i < F->ndefs; i++) {
        printf("  def %d reg %d at %d by %d web %d", i, F->defs[i].reg, F->defs[i].insn, F->defs[i].kind,
               F->web_of[i]);
        show_name(F->defs[i].cname);
        printf("\n");
    }
    for (i = 0; i < F->nwebs; i++) {
        const LWeb *w = &F->webs[i];

        printf("  web %d from %d reg %d", i, w->root, w->reg);
        show_name(w->cname);
        printf(" param %d read %d first %d bits %d %d %d whole %d\n", w->is_param, w->used, w->first,
               w->maxuse, w->minuse, w->maxdef, w->whole_at);
    }
}

static void show_calls(LFn *F)
{
    int i, k;

    for (i = 0; i < F->ninsns; i++) {
        const CallInfo *call;

        if (strcmp(F->in[i].mn, "call") != 0)
            continue;
        printf("  call %d", i);
        show_name(F->in[i].callee);
        call = call_info(F, i);
        if (call != NULL) {
            printf(" fixed %d count at %d gives %d", call->nfixed, call->al,
                   call->result_reg == REG_NONE ? -1 : call->result_reg);
            show_name(call->result_type);
            printf(" takes");
            for (k = 0; k < call->nargs; k++) {
                printf(" %d", call->reg[k]);
                show_name(call->type[k]);
            }
        }
        printf("\n");
    }
}

/* For each copy of a register, which of the lines after it could read the first one */
static void show_copies(LFn *F)
{
    int i, k;

    for (i = 0; i + 1 < F->ninsns; i++) {
        const CInsn *in = &F->in[i];
        char name[24];

        base_mn(in, name);
        if (strcmp(name, "mov") != 0 || in->nops != 2 || in->op[0].kind != O_REG || in->op[1].kind != O_REG
            || F->skip[i])
            continue;
        printf("  copy %d:", i);
        for (k = i + 1; k < F->ninsns && k <= i + 24; k++)
            printf("%d", !copy_outlives(F, in->op[0].reg, in->op[1].reg, i + 1, k));
        printf("\n");
    }
}

/* The type of each value, and gcc's own steps of an index that were folded */
static void show_types(const LFn *F)
{
    int i;

    for (i = 0; i < F->nwebs; i++) {
        const LWeb *w = &F->webs[i];

        printf("  type %d", i);
        show_name(w->type);
        printf(" bits %d sign %d pointer %d from C %d scales %d at %d address %d", w->bits, w->sign, w->is_ptr,
               w->ctype != NULL, w->scaled_of, w->scaled_at, w->lea_of);
        show_name(w->comment);
        printf("\n");
    }
    for (i = 0; i < F->ninsns; i++)
        if (F->skip[i] != 0 && F->skip[i] != 2)
            printf("  folded %d %d\n", i, F->skip[i]);
}

int main(int argc, char **argv)
{
    CFile *f;
    char *options = NULL;
    size_t size = 1;
    int i, k;

    if (argc < 3) {
        fprintf(stderr, "learnwork: FILE.c FOLDER [OPTIONS]\n");
        return 2;
    }
    for (i = 3; i < argc; i++)
        size += strlen(argv[i]) + 3;
    if (argc > 3) {
        options = calloc(1, size);
        for (i = 3; i < argc; i++)
            sprintf(options + strlen(options), "%s'%s'", i > 3 ? " " : "", argv[i]);
    }
    learn_user_options = options;
    f = learn_read(argv[1], argv[2]);
    /* as learn_main does, main too */
    for (i = 0; i < f->nfuncs; i++) {
        LFn F;

        if (!f->funcs[i].defined)
            continue;
        memset(&F, 0, sizeof F);
        F.file = f;
        F.c = &f->funcs[i];
        F.why_insn = -1;
        fns = grow_one(fns, (size_t)nfns, sizeof F);
        fns[nfns++] = F;
    }
    for (i = 0; i < nfns; i++)
        for (k = i + 1; k < nfns; k++)
            if (fns[k].c->lo < fns[i].c->lo) {
                LFn t = fns[i];

                fns[i] = fns[k];
                fns[k] = t;
            }
    for (i = 0; i < nfns; i++) {
        LFn *F = &fns[i];

        F->index = i;
        printf("function");
        show_name(F->c->name);
        printf("\n");
        if (setjmp(refuse_jump) != 0) {
            printf("  refused at %d: %s\n", refuse_at, refuse_why);
            continue;
        }
        first_half(F);
        printf("  instructions %d result %d %d", F->ninsns, F->has_result, F->has_result ? F->result_reg : 0);
        show_name(F->result_type);
        printf(" lined up %d pushed", F->align);
        for (k = 0; k < F->npushed; k++)
            printf(" %d", F->pushed[k]);
        printf("\n");
        show_blocks(F);
        show_values(F);
        show_calls(F);
        show_copies(F);
        if (setjmp(refuse_jump) != 0) {
            printf("  no types at %d: %s\n", refuse_at, refuse_why);
            continue;
        }
        assign_types(F);
        show_types(F);
    }
    for (i = 0; i < nlstructs; i++) {
        printf("struct");
        show_name(lstructs[i]->name);
        printf("\n");
    }
    return 0;
}

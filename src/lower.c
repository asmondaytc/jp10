/*
 * lower.c - step 4: turn each statement into simple steps.
 *
 * A system call becomes:
 *   - one load for each argument, into the register its declaration names
 *   - a load of the call's number into rax
 *   - the system call itself
 *
 * Strings become data items in read-only memory: each text entry, and
 * each string written in a call.  A step refers to a data item by its
 * index; write.c decides what its label looks like.
 *
 * This file knows registers and sizes, but not how GAS spells anything.
 */
#include <stdlib.h>
#include <string.h>

#include "jp10.h"

static void add_step(LFunc *f, Step s)
{
    f->steps = xrealloc(f->steps, (f->nsteps + 1) * sizeof *f->steps);
    f->steps[f->nsteps++] = s;
}

static int add_data(Lowered *low, DataItem d)
{
    low->data = xrealloc(low->data, (low->ndata + 1) * sizeof *low->data);
    low->data[low->ndata] = d;
    return low->ndata++;
}

static Step load_number(int line, Reg reg, int bits, int negative, unsigned long long value)
{
    Step s;

    memset(&s, 0, sizeof s);
    s.kind = L_LOAD_NUMBER;
    s.line = line;
    s.reg = reg;
    s.bits = bits;
    s.negative = negative;
    s.value = value;
    return s;
}

/*
 * text_index[i] is the data item for text entry i.  Strings written in
 * calls are numbered from 1, in the order they appear.
 */
static void lower_call(Lowered *low, LFunc *f, const Program *prog,
                       const Stmt *s, const int *text_index, int *inline_count)
{
    const SysDecl *d = s->decl;
    int i;

    /*
     * The order of the loads.  In stage 1 every value is a constant or
     * an address, so no load can overwrite a value another one still
     * needs, and they can go in parameter order.  Stage 3 must order
     * them safely once values come from registers (chapter 5).
     */
    for (i = 0; i < d->nparams; i++) {
        const Param *pa = &d->params[i];
        const Value *v = &s->values[i];
        Step st;

        if (v->kind == V_NUMBER) {
            add_step(f, load_number(s->line, pa->reg, pa->type->bits, v->negative, v->value));
            continue;
        }

        memset(&st, 0, sizeof st);
        st.kind = L_LOAD_ADDRESS;
        st.line = s->line;
        st.reg = pa->reg;
        if (v->kind == V_TEXT) {
            st.data = text_index[v->text - prog->texts];
        } else {
            DataItem item;

            item.name = NULL;
            item.number = ++*inline_count;
            item.line = s->line;
            item.bytes = v->arg->bytes;
            item.len = v->arg->len;
            st.data = add_data(low, item);
        }
        add_step(f, st);
    }

    /* The call number goes in rax; it fits in 32 bits. */
    add_step(f, load_number(s->line, RAX, 32, 0, d->number));

    {
        Step st;

        memset(&st, 0, sizeof st);
        st.kind = L_SYSCALL;
        st.line = s->line;
        add_step(f, st);
    }
}

Lowered *lower_program(const Program *prog)
{
    Lowered *low = xmalloc(sizeof *low);
    int *text_index = xmalloc((size_t)prog->ntexts * sizeof *text_index);
    int inline_count = 0;
    int i, j;

    memset(low, 0, sizeof *low);
    low->path = prog->src->path;

    /* The text section, in the order it was written. */
    for (i = 0; i < prog->ntexts; i++) {
        DataItem item;

        item.name = prog->texts[i].name;
        item.number = 0;
        item.line = prog->texts[i].line;
        item.bytes = prog->texts[i].bytes;
        item.len = prog->texts[i].len;
        text_index[i] = add_data(low, item);
    }

    for (i = 0; i < prog->nfuncs; i++) {
        const FuncDef *fd = &prog->funcs[i];
        LFunc f;

        memset(&f, 0, sizeof f);
        f.name = fd->name;
        f.line = fd->line;
        f.end_line = fd->end_line;
        f.is_entry = (strcmp(fd->name, "start") == 0);

        for (j = 0; j < fd->nstmts; j++)
            lower_call(low, &f, prog, &fd->stmts[j], text_index, &inline_count);

        low->funcs = xrealloc(low->funcs, (low->nfuncs + 1) * sizeof *low->funcs);
        low->funcs[low->nfuncs++] = f;
    }

    free(text_index);
    return low;
}

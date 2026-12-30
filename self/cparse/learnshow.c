/*
 * learnshow.c - what src/learn_read.c read of a C file, all of it, as text.
 *
 *   self/cparse/learnshow FILE.c FOLDER [OPTIONS]
 *
 * self/learnshow.j10 writes the same from self/learnread.j10, and
 * self/learntest.sh compares the two.  FOLDER is there already, and what gcc
 * and objdump write goes in it; OPTIONS go to gcc.  learn_read.c is the one
 * jp10-seed is made of.
 */
#define _GNU_SOURCE
#include <malloc.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../../src/learn.h"

/*
 * A section whose lines leave out some addresses has bytes that learn_read.c
 * never sets.  Here they are 0, as in learnread.j10: the linker puts this in
 * place of realloc (-Wl,--wrap=realloc).
 */
void *__real_realloc(void *p, size_t size);
void *__wrap_realloc(void *p, size_t size);

void *__wrap_realloc(void *p, size_t size)
{
    size_t old = p != NULL ? malloc_usable_size(p) : 0;
    char *made = __real_realloc(p, size);

    if (made != NULL && malloc_usable_size(made) > old)
        memset(made + old, 0, malloc_usable_size(made) - old);
    return made;
}

static void show_name(const char *s)
{
    if (s == NULL)
        printf(" -");
    else
        printf(" \"%s\"", s);
}

static void show_type(const CType *t)
{
    if (t == NULL)
        printf(" none");
    else
        printf(" <%lx>", (unsigned long)t->die);
}

static void show_vars(const char *what, const CVar *v, int n)
{
    int i, k;

    for (i = 0; i < n; i++) {
        printf("  %s", what);
        show_name(v[i].name);
        printf(" type %lx", (unsigned long)v[i].type_die);
        show_type(v[i].type);
        printf(" param %d line %d whole %d %d places %d:", v[i].is_param, v[i].decl_line,
               v[i].whole_function, v[i].whole_reg, v[i].nranges);
        for (k = 0; k < v[i].nranges; k++)
            printf(" %lx-%lx %d", v[i].ranges[k].lo, v[i].ranges[k].hi, v[i].ranges[k].reg);
        printf("\n");
    }
}

static void show_insn(const CInsn *in)
{
    int k;

    printf("  %lx %lx line %d", in->addr, in->next, in->line);
    show_name(in->mn);
    show_name(in->text);
    printf(" to %d %lx", in->has_target, in->target);
    show_name(in->callee);
    printf(" %lld ops %d\n", in->symoff, in->nops);
    for (k = 0; k < in->nops; k++) {
        const COp *o = &in->op[k];

        printf("    kind %d reg %d bits %d imm %lld base %d index %d scale %d disp %lld", (int)o->kind,
               o->reg, o->bits, o->imm, o->base, o->index, o->scale, o->disp);
        show_name(o->sym);
        printf(" %lld\n", o->symoff);
    }
}

int main(int argc, char **argv)
{
    CFile *f;
    char *options = NULL;
    size_t size = 1;
    int i, k;

    if (argc < 3) {
        fprintf(stderr, "learnshow: FILE.c FOLDER [OPTIONS]\n");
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

    printf("file \"%s\" \"%s\"\n", f->path, f->base);
    for (i = 0; i < f->nlines; i++)
        printf("line %d|%s\n", i + 1, f->lines[i]);
    for (i = 0; i < f->ntypes; i++) {
        const CType *t = f->types[i];

        printf("type <%lx> kind %d size %ld signed %d count %ld to %lx", (unsigned long)t->die, (int)t->kind,
               t->size, t->is_signed, t->count, (unsigned long)t->target_die);
        show_type(t->target);
        show_name(t->name);
        printf("\n");
        for (k = 0; k < t->nmembers; k++) {
            printf("  member %ld", t->members[k].offset);
            show_type(t->members[k].type);
            show_name(t->members[k].name);
            printf("\n");
        }
    }
    for (i = 0; i < f->nfuncs; i++) {
        const CFunc *fn = &f->funcs[i];

        printf("function");
        show_name(fn->name);
        printf(" external %d defined %d at %lx %lx type %lx", fn->external, fn->defined, fn->lo, fn->hi,
               (unsigned long)fn->type_die);
        show_type(fn->type);
        printf("\n");
        show_vars("parameter", fn->params, fn->nparams);
        show_vars("variable", fn->vars, fn->nvars);
        for (k = 0; k < fn->ninsns; k++)
            show_insn(&fn->insns[k]);
    }
    for (i = 0; i < f->nsecs; i++) {
        printf("section \"%s\" %ld", f->secs[i].name, f->secs[i].size);
        for (k = 0; k < f->secs[i].size; k++)
            printf("%s%x", k % 32 == 0 ? "\n  " : " ", f->secs[i].bytes[k]);
        printf("\n");
    }
    return 0;
}

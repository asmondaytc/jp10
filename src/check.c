/*
 * check.c - step 3: check names, types and sizes.
 *
 * In stage 1 this means:
 *   - start is declared once in functions, and has one body in code
 *   - every name in the text section is new
 *   - every call names a system call from the declarations file
 *   - every argument fits the parameter it goes into
 *   - start ends with a call declared "returns never", such as exit
 *
 * It also decides which value goes into each parameter.  Usually that is
 * one argument each, but a length marked "= buf.len" in the declaration
 * may be left out, and is then the length of the string passed for buf:
 * call write(1, "Hello\n") gives write three values.
 *
 * Registers are not checked against contracts yet; that is stage 3.
 */
#include <stdio.h>
#include <string.h>

#include "jp10.h"

/* ------------------------------------------------------------------ */
/* Types                                                              */
/* ------------------------------------------------------------------ */

static int is_number_type(const Type *t)
{
    return t->letter == 'i' || t->letter == 'u';
}

/* A pointer to bytes, the kind a string can be passed as. */
static int is_text_pointer(const Type *t)
{
    return t->letter == '*' && t->to->letter == 'u' && t->to->bits == 8;
}

/* Write a type the way it is written in the source: i32, *u8, **u8 */
static const char *type_name(const Type *t)
{
    static char buf[80];
    char tmp[64];

    if (t->letter == '*') {
        snprintf(tmp, sizeof tmp, "%s", type_name(t->to));
        snprintf(buf, sizeof buf, "*%s", tmp);
    } else {
        snprintf(buf, sizeof buf, "%c%d", t->letter, t->bits);
    }
    return buf;
}

/* The smallest and largest value of a number type, as text. */
static void type_range(const Type *t, char *low, char *high, size_t size)
{
    if (t->letter == 'u') {
        snprintf(low, size, "0");
        if (t->bits == 64)
            snprintf(high, size, "18446744073709551615");
        else
            snprintf(high, size, "%llu", (1ULL << t->bits) - 1);
    } else {
        snprintf(low, size, "-%llu", 1ULL << (t->bits - 1));
        snprintf(high, size, "%llu", (1ULL << (t->bits - 1)) - 1);
    }
}

/* Does the number (negative, value) fit in the number type t? */
static int fits(int negative, unsigned long long value, const Type *t)
{
    if (t->letter == 'u') {
        if (negative)
            return 0;
        return t->bits == 64 || value <= (1ULL << t->bits) - 1;
    }
    if (negative)
        return value <= (1ULL << (t->bits - 1));
    return value <= (1ULL << (t->bits - 1)) - 1;
}

/* ------------------------------------------------------------------ */
/* Names                                                              */
/* ------------------------------------------------------------------ */

static TextEntry *find_text(Program *prog, const char *name)
{
    int i;

    for (i = 0; i < prog->ntexts; i++)
        if (strcmp(prog->texts[i].name, name) == 0)
            return &prog->texts[i];
    return NULL;
}

static SysDecl *find_syscall(Program *prog, const char *name)
{
    int i;

    for (i = 0; i < prog->nsys; i++)
        if (strcmp(prog->sys[i].name, name) == 0)
            return &prog->sys[i];
    return NULL;
}

/* A list of the system calls, for messages: "write, exit" */
static const char *syscall_list(Program *prog)
{
    static char buf[1024];
    int i;

    buf[0] = '\0';
    for (i = 0; i < prog->nsys; i++) {
        if (i > 0)
            strncat(buf, ", ", sizeof buf - strlen(buf) - 1);
        strncat(buf, prog->sys[i].name, sizeof buf - strlen(buf) - 1);
    }
    return buf;
}

static void check_names(Program *prog)
{
    const char *path = prog->src->path;
    int i, j;

    for (i = 0; i < prog->ntexts; i++) {
        TextEntry *e = &prog->texts[i];
        SysDecl *d = find_syscall(prog, e->name);

        for (j = 0; j < i; j++)
            if (strcmp(prog->texts[j].name, e->name) == 0)
                error_at(path, e->line, "%s is already declared, on line %d\n"
                         "Give one of them another name.", e->name, prog->texts[j].line);
        if (d != NULL)
            error_at(path, e->line, "%s is already the name of a system call\n"
                     "Give the text entry another name.", e->name);
        if (strcmp(e->name, "start") == 0)
            error_at(path, e->line, "start is already the name of a function\n"
                     "Give the text entry another name.");
    }

    if (prog->functions_line == 0)
        error_at(path, prog->line, "the program has no functions section\n"
                 "Add one after the program line:\n"
                 "functions\n"
                 "    start()");
    if (prog->code_line == 0)
        error_at(path, prog->line, "the program has no code section\n"
                 "Add one at the end:\n"
                 "code\n"
                 "function start {\n"
                 "    call exit(0)\n"
                 "}");

    /* start, declared once and defined once */
    for (i = 1; i < prog->ndecls; i++)
        error_at(path, prog->decls[i].line, "start is already declared, on line %d\n"
                 "Remove this line.", prog->decls[0].line);
    for (i = 1; i < prog->nfuncs; i++)
        error_at(path, prog->funcs[i].line, "function start already has a body, on line %d\n"
                 "Remove one of them.", prog->funcs[0].line);
    if (prog->ndecls == 0)
        error_at(path, prog->functions_line, "start is not declared\n"
                 "Every program needs start.  Add this line below functions:\n"
                 "    start()");
    if (prog->nfuncs == 0)
        error_at(path, prog->decls[0].line, "start has no body\n"
                 "Add it to the code section:\n"
                 "function start {\n"
                 "    call exit(0)\n"
                 "}");
}

/* ------------------------------------------------------------------ */
/* Calls                                                              */
/* ------------------------------------------------------------------ */

/* Is this argument a string: one written in the call, or a text name? */
static int is_string_arg(Program *prog, const Arg *a)
{
    return a->kind == A_STRING || (a->kind == A_NAME && find_text(prog, a->name) != NULL);
}

/* How many parameters are marked as the .len of a text pointer. */
static int count_lengths(const SysDecl *d)
{
    int i, n = 0;

    for (i = 0; i < d->nparams; i++)
        if (d->params[i].length_of >= 0)
            n++;
    return n;
}

/* "fd, buf and len" */
static const char *param_list(const SysDecl *d)
{
    static char buf[512];
    int i;

    buf[0] = '\0';
    for (i = 0; i < d->nparams; i++) {
        if (i > 0)
            strncat(buf, i == d->nparams - 1 ? " and " : ", ", sizeof buf - strlen(buf) - 1);
        strncat(buf, d->params[i].name, sizeof buf - strlen(buf) - 1);
    }
    return buf;
}

static void wrong_count(Program *prog, const Stmt *s, const SysDecl *d)
{
    const char *path = prog->src->path;
    int i;

    for (i = 0; i < d->nparams; i++)
        if (d->params[i].length_of >= 0)
            error_at(path, s->line, "%s takes %s, but %d argument%s given\n"
                     "Give all %d, or leave out %s when %s is a string, "
                     "as in: call %s(1, \"Hello\\n\")",
                     d->name, param_list(d), s->nargs, s->nargs == 1 ? " was" : "s were",
                     d->nparams, d->params[i].name,
                     d->params[d->params[i].length_of].name, d->name);

    if (d->nparams == 0)
        error_at(path, s->line, "%s takes no arguments, but %d %s given\n"
                 "Write it as: call %s()", d->name, s->nargs,
                 s->nargs == 1 ? "was" : "were", d->name);
    error_at(path, s->line, "%s takes %d argument%s (%s), but %d %s given\n"
             "Give exactly %d.", d->name, d->nparams, d->nparams == 1 ? "" : "s",
             param_list(d), s->nargs, s->nargs == 1 ? "was" : "were", d->nparams);
}

/* Check one argument against parameter i, and fill in values[i]. */
static void check_value(Program *prog, Stmt *s, Arg *a, int argno, int i)
{
    const char *path = prog->src->path;
    const Param *pa = &s->decl->params[i];
    const char *callee = s->decl->name;
    Value *v = &s->values[i];
    TextEntry *e = NULL;

    memset(v, 0, sizeof *v);

    /* A name must be a text entry. */
    if (a->kind == A_NAME || a->kind == A_LEN) {
        e = find_text(prog, a->name);
        if (e == NULL && (find_syscall(prog, a->name) != NULL || strcmp(a->name, "start") == 0))
            error_at(path, s->line, "%s is a function, not a value\n"
                     "Pass a number, a string, or a name from the text section.", a->name);
        if (e == NULL)
            error_at(path, s->line, "%s is not declared\n"
                     "Check the spelling, or add it to the text section: %s = \"...\"",
                     a->name, a->name);
    }

    if (is_number_type(pa->type)) {
        char low[32], high[32];

        if (a->kind == A_STRING || a->kind == A_NAME)
            error_at(path, s->line, "argument %d of %s, %s, is a number (%s), but %s is a string\n"
                     "Pass a number here.%s", argno, callee, pa->name, type_name(pa->type),
                     a->kind == A_STRING ? "the argument" : a->name,
                     a->kind == A_NAME ? "  For its length, write NAME.len." : "");

        v->kind = V_NUMBER;
        if (a->kind == A_LEN) {
            v->negative = 0;
            v->value = (unsigned long long)e->len;
        } else {
            v->negative = a->negative;
            v->value = a->value;
        }
        if (!fits(v->negative, v->value, pa->type)) {
            type_range(pa->type, low, high, sizeof low);
            error_at(path, s->line, "%s%llu does not fit in %s, argument %d of %s, which is %s\n"
                     "%s holds %s to %s.", v->negative ? "-" : "", v->value,
                     pa->name, argno, callee, type_name(pa->type),
                     type_name(pa->type), low, high);
        }
        return;
    }

    /* The parameter is a pointer. */
    if (a->kind == A_NUMBER || a->kind == A_LEN)
        error_at(path, s->line, "argument %d of %s, %s, is a pointer (%s), but a number was given\n"
                 "Pass a string, or a name from the text section.",
                 argno, callee, pa->name, type_name(pa->type));
    if (!is_text_pointer(pa->type))
        error_at(path, s->line, "argument %d of %s, %s, is %s, but a string was given\n"
                 "A string can only be passed as *u8.",
                 argno, callee, pa->name, type_name(pa->type));

    if (a->kind == A_STRING) {
        v->kind = V_INLINE;
        v->arg = a;
    } else {
        v->kind = V_TEXT;
        v->text = e;
    }
}

static void check_call(Program *prog, Stmt *s)
{
    const char *path = prog->src->path;
    SysDecl *d = find_syscall(prog, s->callee);
    Arg *from_arg[MAX_PARAMS];      /* the argument that filled each parameter */
    int leave_out = 0, i, argno;

    if (d == NULL && strcmp(s->callee, "start") == 0)
        error_at(path, s->line, "calling your own functions is not supported yet\n"
                 "In stage 1 call can only run a system call: %s.", syscall_list(prog));
    if (d == NULL)
        error_at(path, s->line, "%s is not declared\n"
                 "Check the spelling.  The system calls are: %s.",
                 s->callee, syscall_list(prog));
    s->decl = d;

    /*
     * Each argument fills one parameter.  A parameter marked as the .len
     * of a text pointer may be left out: then the length comes from the
     * string passed for that pointer.  Either every marked length is
     * written, or every one is left out.
     */
    if (s->nargs == d->nparams)
        leave_out = 0;
    else if (count_lengths(d) > 0 && s->nargs == d->nparams - count_lengths(d))
        leave_out = 1;
    else
        wrong_count(prog, s, d);

    argno = 0;
    for (i = 0; i < d->nparams; i++) {
        const Param *pa = &d->params[i];

        if (leave_out && pa->length_of >= 0) {
            const Arg *from = from_arg[pa->length_of];
            const Param *ptr = &d->params[pa->length_of];
            Value *v = &s->values[i];

            /*
             * Only a quoted string or a text name has a known length.
             * In stage 1 nothing else can be passed as a pointer, so
             * this is a guard for later stages.
             */
            if (!is_string_arg(prog, from))
                error_at(path, s->line, "%s of %s can only be left out when %s is a string\n"
                         "Write the length as well.", pa->name, d->name, ptr->name);

            memset(v, 0, sizeof *v);
            v->kind = V_NUMBER;
            v->value = (unsigned long long)(from->kind == A_STRING
                                            ? from->len : find_text(prog, from->name)->len);
            if (!fits(0, v->value, pa->type))
                error_at(path, s->line, "the string is %llu bytes long, "
                         "which does not fit in %s of %s, a %s\n"
                         "Write a shorter string, or pass the length yourself.",
                         v->value, pa->name, d->name, type_name(pa->type));
            continue;
        }

        from_arg[i] = &s->args[argno++];
        check_value(prog, s, from_arg[i], argno, i);
    }
}

void check_program(Program *prog)
{
    FuncDef *start;
    Stmt *last;
    int i;

    check_names(prog);

    start = &prog->funcs[0];
    for (i = 0; i < start->nstmts; i++)
        check_call(prog, &start->stmts[i]);

    /*
     * start never returns: the processor would run on past its end.  So
     * its last line must call something declared "returns never", such
     * as exit.  Stage 3 replaces this with a check of every path.
     */
    last = start->nstmts > 0 ? &start->stmts[start->nstmts - 1] : NULL;
    if (last == NULL || !last->decl->never_returns)
        error_at(prog->src->path, start->end_line,
                 "start reaches its closing } without a call that never returns\n"
                 "start never returns.  Make its last line a call declared "
                 "returns never, such as: call exit(0)");
}

/*
 * check.c - step 3, first part: check names, types, sizes and contracts.
 *
 * It looks at one line at a time:
 *   - every name is declared, and no name hides another
 *   - every function is declared once, has one body, and has a sound
 *     contract: parameters, result, uses and changes
 *   - every operand fits the instruction: sizes, signs and constants
 *   - how many scratch registers the line needs (r11, or the via register)
 *   - every call names a function or system call, and its arguments and
 *     result fit
 *   - return, preserve and restore are written correctly
 *   - every variable a function reads or writes is in its uses or changes
 *   - fit is followed by je or jne; break and continue are inside a loop
 *
 * Then regcheck.c follows every path of each function for registers and
 * flags.
 */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "jp10.h"

/* ------------------------------------------------------------------ */
/* Types                                                              */
/* ------------------------------------------------------------------ */

static int is_number_type(const Type *t)
{
    return t->letter == 'i' || t->letter == 'u';
}

static int is_signed(const Type *t)
{
    return t->letter == 'i';
}

/* A pointer to bytes, the kind a string can be passed as. */
static int is_text_pointer(const Type *t)
{
    return t->letter == '*' && t->to->letter == 'u' && t->to->bits == 8;
}

/* Write a type the way it is written in the source: i32, *u8, **u8 */
static const char *type_name(const Type *t)
{
    static char buf[4][80];
    static int which = 0;
    char *b = buf[which++ % 4];     /* a few at once can be in one message */

    if (t->letter == '*') {
        char tmp[64];

        snprintf(tmp, sizeof tmp, "%s", type_name(t->to));
        snprintf(b, 80, "*%s", tmp);
    } else {
        snprintf(b, 80, "%c%d", t->letter, t->bits);
    }
    return b;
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

/* Does type b hold every value of type a? */
static int holds(const Type *a, const Type *b)
{
    if (a->letter == b->letter)
        return a->bits <= b->bits;
    if (a->letter == 'u' && b->letter == 'i')
        return a->bits < b->bits;
    return 0;       /* a signed type never fits in an unsigned one */
}

/* Can the constant go straight into a 64-bit instruction?  The processor
 * takes 32 bits and extends their sign. */
static int fits_imm32(int negative, unsigned long long value)
{
    return negative ? value <= 0x80000000ULL : value <= 0x7FFFFFFFULL;
}

/* A number with its sign, as text: -5, 300 */
static const char *number_text(int negative, unsigned long long value)
{
    static char buf[4][32];
    static int which = 0;
    char *b = buf[which++ % 4];

    snprintf(b, 32, "%s%llu", negative ? "-" : "", value);
    return b;
}

/* ------------------------------------------------------------------ */
/* The state of the check                                             */
/* ------------------------------------------------------------------ */

typedef struct {
    Program *prog;
    const char *path;
    FuncDef *func;
    Decl *decl;

    RegEntry *locals;       /* the function's register names: parameters,
                               a named result, and regs */
    int nlocals;

    const Stmt **loops;     /* the loops around the current line */
    int nloops;
} Ctx;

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

static ConstEntry *find_const(Program *prog, const char *name)
{
    int i;

    for (i = 0; i < prog->nconsts; i++)
        if (strcmp(prog->consts[i].name, name) == 0)
            return &prog->consts[i];
    return NULL;
}

static DataEntry *find_data(Program *prog, const char *name)
{
    int i;

    for (i = 0; i < prog->ndatas; i++)
        if (strcmp(prog->datas[i].name, name) == 0)
            return &prog->datas[i];
    return NULL;
}

/* A register name of the function being checked: a parameter, a named
 * result, or a name in regs. */
static RegEntry *find_local(Ctx *ctx, const char *name)
{
    int i;

    for (i = 0; i < ctx->nlocals; i++)
        if (strcmp(ctx->locals[i].name, name) == 0)
            return &ctx->locals[i];
    return NULL;
}

static Decl *find_syscall(Program *prog, const char *name)
{
    int i;

    for (i = 0; i < prog->nsys; i++)
        if (strcmp(prog->sys[i].name, name) == 0)
            return &prog->sys[i];
    return NULL;
}

static Decl *find_func(Program *prog, const char *name)
{
    int i;

    for (i = 0; i < prog->ndecls; i++)
        if (strcmp(prog->decls[i].name, name) == 0)
            return &prog->decls[i];
    return NULL;
}

/* Where a const, data or text name, or a function, was declared; 0 if
 * nowhere.  These share one set of names (chapter 3). */
static int global_line(Program *prog, const char *name)
{
    ConstEntry *c = find_const(prog, name);
    DataEntry *d = find_data(prog, name);
    TextEntry *t = find_text(prog, name);
    Decl *f = find_func(prog, name);

    if (c != NULL) return c->line;
    if (d != NULL) return d->line;
    if (t != NULL) return t->line;
    if (f != NULL) return f->line;
    return 0;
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

static void check_not_reserved(Program *prog, const char *name, int line)
{
    if (is_reserved_word(name))
        error_at(prog->src->path, line, "%s is a word JP10 keeps for itself\n"
                 "Keywords, instruction names, jumps and registers cannot be names.  "
                 "Choose another name.", name);
}

/* Each const, data and text name once, and start, in one set of names. */
static void check_global_names(Program *prog)
{
    const char *path = prog->src->path;
    int i;

    for (i = 0; i < prog->nconsts; i++) {
        int first = global_line(prog, prog->consts[i].name);

        check_not_reserved(prog, prog->consts[i].name, prog->consts[i].line);
        if (find_func(prog, prog->consts[i].name) != NULL)
            continue;   /* reported below */
        if (first != prog->consts[i].line)
            error_at(path, prog->consts[i].line, "%s is already declared, on line %d\n"
                     "Give one of them another name.", prog->consts[i].name, first);
    }
    for (i = 0; i < prog->ndatas; i++) {
        int first = global_line(prog, prog->datas[i].name);

        check_not_reserved(prog, prog->datas[i].name, prog->datas[i].line);
        if (find_func(prog, prog->datas[i].name) != NULL)
            continue;   /* reported below */
        if (first != prog->datas[i].line)
            error_at(path, prog->datas[i].line, "%s is already declared, on line %d\n"
                     "Give one of them another name.", prog->datas[i].name, first);
    }
    for (i = 0; i < prog->ntexts; i++) {
        TextEntry *e = &prog->texts[i];
        int first = global_line(prog, e->name);

        check_not_reserved(prog, e->name, e->line);
        if (strcmp(e->name, "start") == 0)
            error_at(path, e->line, "start is already the name of a function\n"
                     "Give the text entry another name.");
        if (find_func(prog, e->name) != NULL)
            continue;   /* reported below */
        if (first != e->line)
            error_at(path, e->line, "%s is already declared, on line %d\n"
                     "Give one of them another name.", e->name, first);
    }
    for (i = 0; i < prog->nconsts; i++)
        if (find_func(prog, prog->consts[i].name) != NULL)
            error_at(path, prog->consts[i].line, "%s is already the name of a function\n"
                     "Give the constant another name.", prog->consts[i].name);
    for (i = 0; i < prog->ndatas; i++)
        if (find_func(prog, prog->datas[i].name) != NULL)
            error_at(path, prog->datas[i].line, "%s is already the name of a function\n"
                     "Give the variable another name.", prog->datas[i].name);
    for (i = 0; i < prog->ntexts; i++)
        if (find_func(prog, prog->texts[i].name) != NULL
            && strcmp(prog->texts[i].name, "start") != 0)
            error_at(path, prog->texts[i].line, "%s is already the name of a function\n"
                     "Give the text entry another name.", prog->texts[i].name);
}

static const char *type_name(const Type *t);

/* A name that belongs to one function: a parameter, a named result or a
 * name in regs.  It may not hide a const, data or text name, or a
 * function, and it is not a word JP10 keeps. */
static void check_local_name(Program *prog, const char *name, int line, const char *what)
{
    int first = global_line(prog, name);

    check_not_reserved(prog, name, line);
    if (first != 0)
        error_at(prog->src->path, line, "%s is already declared, on line %d\n"
                 "A name in %s cannot hide a const, data or text name, or a function.  "
                 "Choose another name.", name, first, what);
}

/* A variable named in uses or changes must be a data variable. */
static void check_listed_var(Program *prog, const Decl *d, const Listed *v, const char *list)
{
    const char *path = prog->src->path;

    if (find_data(prog, v->name) != NULL)
        return;
    if (find_const(prog, v->name) != NULL)
        error_at(path, v->line, "%s is a constant, so it cannot be in %s\n"
                 "%s lists data variables.  Remove %s.", v->name, list, list, v->name);
    if (find_text(prog, v->name) != NULL)
        error_at(path, v->line, "%s is a text string, so it cannot be in %s\n"
                 "Text strings never change, and reading them needs no listing.  "
                 "Remove %s.", v->name, list, v->name);
    error_at(path, v->line, "%s in the %s of %s is not declared\n"
             "%s lists variables from the data section.  Check the spelling.",
             v->name, list, d->name, list);
}

/* One declaration in the functions section, on its own. */
static void check_decl(Program *prog, Decl *d)
{
    const char *path = prog->src->path;
    int i, j;

    check_not_reserved(prog, d->name, d->line);
    if (find_syscall(prog, d->name) != NULL)
        error_at(path, d->line, "%s is the name of a system call\n"
                 "Give the function another name.", d->name);

    for (i = 0; i < d->nparams; i++) {
        Param *pa = &d->params[i];

        if (pa->reg == RSP)
            error_at(path, pa->line, "rsp cannot hold an argument\n"
                     "It holds the stack pointer.  Choose another register.");
        check_local_name(prog, pa->name, pa->line, "an argument list");
        for (j = 0; j < i; j++) {
            if (d->params[j].reg == pa->reg)
                error_at(path, pa->line, "%s and %s are both in %s\n"
                         "Each argument needs a register of its own.",
                         d->params[j].name, pa->name, reg_names[pa->reg]);
            if (strcmp(d->params[j].name, pa->name) == 0)
                error_at(path, pa->line, "%s is already the name of argument %d of %s\n"
                         "Give each argument its own name.", pa->name, j + 1, d->name);
        }
    }

    if (d->has_result) {
        if (d->result_reg == RSP)
            error_at(path, d->result_line, "rsp cannot hold a result\n"
                     "It holds the stack pointer.  Choose another register, such as rax.");
        if (d->result_name != NULL) {
            check_local_name(prog, d->result_name, d->result_line, "returns");
            for (j = 0; j < d->nparams; j++)
                if (strcmp(d->params[j].name, d->result_name) == 0)
                    error_at(path, d->result_line, "%s is already the name of argument %d "
                             "of %s\nGive the result its own name.", d->result_name, j + 1,
                             d->name);
        }
        if (decl_changes_reg(d, d->result_reg))
            for (j = 0; j < d->nchanges; j++)
                if (d->changes[j] == d->result_reg)
                    error_at(path, d->change_line[j], "%s is the result register of %s, so "
                             "it is not listed in changes\n"
                             "returns already names it.  Remove it from changes.",
                             reg_names[d->result_reg], d->name);
    }

    for (j = 0; j < d->nchanges; j++)
        if (d->changes[j] == RSP)
            error_at(path, d->change_line[j], "rsp cannot be in changes\n"
                     "Every function gives the stack pointer back as it found it.");
    for (i = 0; i < d->nuses; i++)
        check_listed_var(prog, d, &d->uses[i], "uses");
    for (i = 0; i < d->nchange_vars; i++)
        check_listed_var(prog, d, &d->change_vars[i], "changes");
    for (i = 0; i < d->nuses; i++)
        for (j = 0; j < d->nchange_vars; j++)
            if (strcmp(d->uses[i].name, d->change_vars[j].name) == 0)
                warning_at(path, d->uses[i].line, "%s is in both the uses and the changes "
                           "of %s\n"
                           "changes is enough: remove it from uses.", d->uses[i].name,
                           d->name);
}

/* The functions section and the bodies in the code section match. */
static void check_functions(Program *prog)
{
    const char *path = prog->src->path;
    Decl *start;
    int i, j;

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

    /* Each function declared once, with one body. */
    for (i = 0; i < prog->ndecls; i++)
        for (j = 0; j < i; j++)
            if (strcmp(prog->decls[i].name, prog->decls[j].name) == 0)
                error_at(path, prog->decls[i].line, "%s is already declared, on line %d\n"
                         "Remove this line.", prog->decls[i].name, prog->decls[j].line);
    for (i = 0; i < prog->nfuncs; i++) {
        FuncDef *f = &prog->funcs[i];
        Decl *d = find_func(prog, f->name);

        for (j = 0; j < i; j++)
            if (strcmp(prog->funcs[j].name, f->name) == 0)
                error_at(path, f->line, "function %s already has a body, on line %d\n"
                         "Remove one of them.", f->name, prog->funcs[j].line);
        if (d == NULL)
            error_at(path, f->line, "%s is not declared\n"
                     "Declare it in the functions section first, such as: %s()",
                     f->name, f->name);
        d->def = f;
        f->decl = d;
    }

    start = find_func(prog, "start");
    if (start == NULL)
        error_at(path, prog->functions_line, "start is not declared\n"
                 "Every program needs start.  Add this line below functions:\n"
                 "    start()");
    for (i = 0; i < prog->ndecls; i++) {
        Decl *d = &prog->decls[i];

        if (d->def != NULL)
            continue;
        if (d == start)
            error_at(path, d->line, "start has no body\n"
                     "Add it to the code section:\n"
                     "function start {\n"
                     "    call exit(0)\n"
                     "}");
        error_at(path, d->line, "%s has no body\n"
                 "Add it to the code section:\n"
                 "function %s {\n"
                 "    ...\n"
                 "}", d->name, d->name);
    }

    for (i = 0; i < prog->ndecls; i++)
        check_decl(prog, &prog->decls[i]);
}

/* The register names of one function: its parameters, a named result and
 * its regs.  Two names may share a register (chapter 5). */
static void collect_locals(Ctx *ctx)
{
    Program *prog = ctx->prog;
    FuncDef *f = ctx->func;
    Decl *d = ctx->decl;
    int i, j;

    ctx->nlocals = 0;
    ctx->locals = xmalloc((size_t)(d->nparams + 1 + f->nregs) * sizeof *ctx->locals);
    for (i = 0; i < d->nparams; i++) {
        RegEntry e;

        e.reg = d->params[i].reg;
        e.name = d->params[i].name;
        e.type = d->params[i].type;
        e.line = d->params[i].line;
        ctx->locals[ctx->nlocals++] = e;
    }
    if (d->has_result && d->result_name != NULL) {
        RegEntry e;

        e.reg = d->result_reg;
        e.name = d->result_name;
        e.type = d->result_type;
        e.line = d->result_line;
        ctx->locals[ctx->nlocals++] = e;
    }
    for (i = 0; i < f->nregs; i++) {
        RegEntry *r = &f->regs[i];

        check_local_name(prog, r->name, r->line, "regs");
        if (r->reg == RSP)
            error_at(ctx->path, r->line, "rsp cannot be named in regs\n"
                     "It holds the stack pointer.  Choose another register.");
        for (j = 0; j < ctx->nlocals; j++)
            if (strcmp(ctx->locals[j].name, r->name) == 0)
                error_at(ctx->path, r->line, "%s is already declared, on line %d\n"
                         "Give one of them another name.", r->name, ctx->locals[j].line);
        ctx->locals[ctx->nlocals++] = *r;
    }
    (void)type_name;
}

/* ------------------------------------------------------------------ */
/* Constants                                                          */
/* ------------------------------------------------------------------ */

static void const_value(Program *prog, ConstEntry *c);

/*
 * The value of an operand that must be a constant: a number, name.len,
 * or the name of a const.  Fills in (negative, value); 0 if it is not one.
 */
static int constant_of(Program *prog, const Arg *a, int *negative, unsigned long long *value)
{
    if (a->kind == A_NUMBER) {
        *negative = a->negative;
        *value = a->value;
        return 1;
    }
    if (a->kind == A_LEN) {
        TextEntry *e = find_text(prog, a->name);

        if (e == NULL)
            return 0;
        *negative = 0;
        *value = (unsigned long long)e->len;
        return 1;
    }
    if (a->kind == A_NAME) {
        ConstEntry *c = find_const(prog, a->name);

        if (c == NULL)
            return 0;
        const_value(prog, c);
        *value = c->number;
        *negative = c->negative;
        if (a->negative && c->number != 0)
            *negative = !*negative;
        if (*negative && *value > 0x8000000000000000ULL)
            error_at(prog->src->path, a->line, "-%s is too small for any type\n"
                     "The smallest number JP10 holds is -9223372036854775808, in an i64.",
                     a->name);
        return 1;
    }
    return 0;
}

/* Work out a const, following other consts it is made from. */
static void const_value(Program *prog, ConstEntry *c)
{
    const char *path = prog->src->path;
    const Arg *a = &c->value;

    if (c->state == 2)
        return;
    if (c->state == 1)
        error_at(path, c->line, "%s is worked out from itself\n"
                 "A constant cannot depend on itself, through other constants or not.",
                 c->name);
    c->state = 1;

    if (a->kind == A_LEN && find_text(prog, a->name) == NULL)
        error_at(path, c->line, "%s is not a text string, so it has no .len\n"
                 "Only names from the text section have a length.", a->name);
    if (a->kind == A_NAME && find_const(prog, a->name) == NULL) {
        if (global_line(prog, a->name) != 0)
            error_at(path, c->line, "the value of %s must be a constant, but %s is not one\n"
                     "A constant is made from numbers, characters and other constants.",
                     c->name, a->name);
        error_at(path, c->line, "%s is not declared\n"
                 "Check the spelling, or declare it in the const section.", a->name);
    }
    constant_of(prog, a, &c->negative, &c->number);
    if (c->negative && c->number > 0x8000000000000000ULL)
        error_at(path, c->line, "%s is too small for any type\n"
                 "The smallest number JP10 holds is -9223372036854775808, in an i64.",
                 number_text(1, c->number));
    c->state = 2;
}

static void check_consts_and_data(Program *prog)
{
    const char *path = prog->src->path;
    int i;

    for (i = 0; i < prog->nconsts; i++)
        const_value(prog, &prog->consts[i]);

    for (i = 0; i < prog->ndatas; i++) {
        DataEntry *d = &prog->datas[i];
        char low[32], high[32];

        if (d->init.kind == A_LEN && find_text(prog, d->init.name) == NULL)
            error_at(path, d->line, "%s is not a text string, so it has no .len\n"
                     "Only names from the text section have a length.", d->init.name);
        if (!constant_of(prog, &d->init, &d->negative, &d->number)) {
            if (global_line(prog, d->init.name) != 0)
                error_at(path, d->line, "the starting value of %s must be a constant, "
                         "but %s is not one\n"
                         "Write a number, a character or the name of a const.",
                         d->name, d->init.name);
            error_at(path, d->line, "%s is not declared\n"
                     "Check the spelling, or declare it in the const section.",
                     d->init.name);
        }
        if (!fits(d->negative, d->number, d->type)) {
            type_range(d->type, low, high, sizeof low);
            error_at(path, d->line, "%s does not fit in %s, which is %s\n"
                     "%s holds %s to %s.", number_text(d->negative, d->number),
                     d->name, type_name(d->type), type_name(d->type), low, high);
        }
    }
}

/* ------------------------------------------------------------------ */
/* Operands                                                           */
/* ------------------------------------------------------------------ */

/* The lines that use a name, for size errors: "also used on lines 9 and 22" */
static void add_use(int **lines, int *n, int line)
{
    int i;

    for (i = 0; i < *n; i++)
        if ((*lines)[i] == line)
            return;
    *lines = xrealloc(*lines, (*n + 1) * sizeof **lines);
    (*lines)[(*n)++] = line;
}

static void uses_in_cond(const Cond *c, const char *name, int **lines, int *n)
{
    int i;

    if (c->kind != C_TEST) {
        for (i = 0; i < c->nkids; i++)
            uses_in_cond(c->kids[i], name, lines, n);
        return;
    }
    if (c->left.name != NULL && strcmp(c->left.name, name) == 0)
        add_use(lines, n, c->line);
    if (c->right.name != NULL && strcmp(c->right.name, name) == 0)
        add_use(lines, n, c->line);
}

static void uses_in_block(const Block *b, const char *name, int **lines, int *n)
{
    int i, j;

    for (i = 0; i < b->n; i++) {
        const Stmt *s = &b->stmts[i];

        for (j = 0; j < s->nops; j++)
            if (s->ops[j].name != NULL && strcmp(s->ops[j].name, name) == 0)
                add_use(lines, n, s->line);
        if (s->cond != NULL)
            uses_in_cond(s->cond, name, lines, n);
        uses_in_block(&s->body, name, lines, n);
        uses_in_block(&s->other, name, lines, n);
    }
}

/* "  toInt : i32   declared on line 4, also used on lines 9 and 22" */
static void describe_variable(Ctx *ctx, const Place *p, int this_line, int name_width,
                              int type_width, char *out, size_t size)
{
    int *lines = NULL, n = 0, i, k = 0;
    char also[256] = "";
    int len;

    uses_in_block(&ctx->func->body, p->name, &lines, &n);
    for (i = 0; i < n; i++)
        if (lines[i] != this_line)
            lines[k++] = lines[i];
    n = k;

    if (n > 0) {
        len = snprintf(also, sizeof also, ", also used on line%s ", n == 1 ? "" : "s");
        for (i = 0; i < n && len < (int)sizeof also - 16; i++)
            len += snprintf(also + len, sizeof also - (size_t)len, "%s%d",
                            i == 0 ? "" : (i == n - 1 ? " and " : ", "), lines[i]);
    }
    free(lines);
    snprintf(out, size, "%-*s : %-*s   declared on line %d%s", name_width, p->name,
             type_width, type_name(p->type), p->decl_line, also);
}

/* The two declarations of a size error, one per line. */
static const char *two_declarations(Ctx *ctx, const Place *a, const Place *b, int line)
{
    static char buf[700];
    char one[340], two[340];
    int nw = (int)strlen(a->name), tw = (int)strlen(type_name(a->type));

    if ((int)strlen(b->name) > nw) nw = (int)strlen(b->name);
    if ((int)strlen(type_name(b->type)) > tw) tw = (int)strlen(type_name(b->type));
    describe_variable(ctx, a, line, nw, tw, one, sizeof one);
    describe_variable(ctx, b, line, nw, tw, two, sizeof two);
    snprintf(buf, sizeof buf, "%s\n%s", one, two);
    return buf;
}

/* Find where an operand lives: a constant, a register in regs, or memory. */
static Place resolve(Ctx *ctx, const Arg *a, int line)
{
    Program *prog = ctx->prog;
    Place p;
    RegEntry *r;
    DataEntry *d;

    memset(&p, 0, sizeof p);
    p.reg = REG_NONE;

    if (a->kind == A_LEN && find_text(prog, a->name) == NULL) {
        if (global_line(prog, a->name) != 0 || find_local(ctx, a->name) != NULL)
            error_at(ctx->path, line, "%s is not a text string, so it has no .len\n"
                     "Only names from the text section have a length.", a->name);
        error_at(ctx->path, line, "%s is not declared\n"
                 "Check the spelling, or add it to the text section.", a->name);
    }
    if (constant_of(prog, a, &p.negative, &p.value)) {
        p.kind = P_CONST;
        return p;
    }

    /* a->kind is A_NAME, and it is not a const. */
    r = find_local(ctx, a->name);
    if (r == NULL && strcmp(a->name, "start") == 0)
        error_at(ctx->path, line, "start is a function, not a value\n"
                 "start is where the program begins; it is never called or used as a value.");
    if (r == NULL && find_func(prog, a->name) != NULL)
        error_at(ctx->path, line, "%s is a function, not a value\n"
                 "Keep its result with mov %s(...), x, and then use x.", a->name, a->name);
    d = find_data(prog, a->name);
    if (a->negative && (r != NULL || d != NULL))
        error_at(ctx->path, line, "-%s: only a constant can follow a minus sign\n"
                 "To change the sign of a variable, use neg.", a->name);
    if (r != NULL) {
        p.kind = P_REG;
        p.type = r->type;
        p.reg = r->reg;
        p.name = r->name;
        p.decl_line = r->line;
        return p;
    }
    if (d != NULL) {
        p.kind = P_MEM;
        p.type = d->type;
        p.name = d->name;
        p.decl_line = d->line;
        return p;
    }
    if (find_text(prog, a->name) != NULL)
        error_at(ctx->path, line, "%s is a string, and instructions work on numbers\n"
                 "%s.len is its length.", a->name, a->name);
    if (reg_lookup(a->name) != REG_NONE)
        error_at(ctx->path, line, "%s is a register, so it needs a name\n"
                 "Declare it in regs, such as: regs %s n : i64, then write n.",
                 a->name, a->name);
    error_at(ctx->path, line, "%s is not declared\n"
             "Check the spelling, or declare it in regs, data or const.", a->name);
    return p;
}

/* "300 does not fit in small, which is u8" with the type's range. */
static void constant_too_big(Ctx *ctx, int line, const Place *c, const Place *v,
                             const char *extra)
{
    char low[32], high[32];

    type_range(v->type, low, high, sizeof low);
    error_at(ctx->path, line, "%s does not fit in %s, which is %s%s\n"
             "%s holds %s to %s.", number_text(c->negative, c->value), v->name,
             type_name(v->type), extra, type_name(v->type), low, high);
}

/* ------------------------------------------------------------------ */
/* Pass 1: instructions                                               */
/* ------------------------------------------------------------------ */

static int is_op(const Stmt *s, const char *op)
{
    return s->kind == S_OP && strcmp(s->op, op) == 0;
}

static int is_shift(const Stmt *s)
{
    return is_op(s, "shl") || is_op(s, "shr") || is_op(s, "sar");
}

/*
 * How many scratch registers the line needs (chapter 4).  The rules here
 * must match what lower.c produces; lower.c stops if they ever differ.
 */
static int scratch_needed(const Stmt *s)
{
    const Place *a = &s->places[0], *b = &s->places[1];
    int bits;

    if (s->nops == 1 || is_shift(s))
        return 0;
    if (is_op(s, "fit"))
        return 1;

    if (is_op(s, "cmp") || is_op(s, "test")) {
        if (a->kind == P_CONST)
            return b->type->bits == 64 && !fits_imm32(a->negative, a->value);
        if (a->type->bits != b->type->bits)
            return 1;                           /* extend the smaller in r11 */
        return a->kind == P_MEM && b->kind == P_MEM;
    }

    bits = b->type->bits;

    if (is_op(s, "imul")) {
        if (bits == 8) {
            /* Done in 32 bits: each value in memory is extended first. */
            int n = (b->kind == P_MEM) + (a->kind == P_MEM);

            return b->kind == P_MEM || a->kind == P_MEM ? (n == 2 ? 2 : 1) : 0;
        }
        if (b->kind == P_MEM)
            return 1;                           /* the answer is made in r11 */
        if (a->kind == P_CONST)
            return bits == 64 && !fits_imm32(a->negative, a->value);
        return a->type->bits != bits;
    }

    if (is_op(s, "mov")) {
        if (a->kind == P_CONST)
            return b->kind == P_MEM && bits == 64 && !fits_imm32(a->negative, a->value);
        if (a->type->bits != bits)
            return b->kind == P_MEM;            /* extend straight into a register */
        return a->kind == P_MEM && b->kind == P_MEM;
    }

    /* add, sub, and, or, xor */
    if (a->kind == P_CONST)
        return bits == 64 && !fits_imm32(a->negative, a->value);
    if (a->type->bits != bits)
        return 1;
    return a->kind == P_MEM && b->kind == P_MEM;
}

/*
 * A scratch register must be one the line does not use as an operand:
 * the scratch work would destroy the operand before it is read.
 */
static void scratch_clash(Ctx *ctx, int line, Reg scratch, const Place *p, const char *what)
{
    if (scratch == REG_NONE || p->kind != P_REG || p->reg != scratch)
        return;
    error_at(ctx->path, line, "%s needs %s as its scratch register, but %s is in %s\n"
             "Name another scratch register with via, or keep %s in another register.",
             what, reg_names[scratch], p->name, reg_names[scratch], p->name);
}

static void check_op_types(Ctx *ctx, Stmt *s)
{
    const char *op = s->op;
    Place *a = &s->places[0], *b = &s->places[1];
    int line = s->line;

    if (s->nops == 1) {
        if (a->kind == P_CONST)
            error_at(ctx->path, line, "%s needs a variable, not a constant\n"
                     "Write it as: %s x", op, op);
        return;
    }

    /* cmp and test: either order, but a constant comes first. */
    if (is_op(s, "cmp") || is_op(s, "test")) {
        if (a->kind == P_CONST && b->kind == P_CONST)
            error_at(ctx->path, line, "%s has two constants\n"
                     "One of them must be a variable.", op);
        if (b->kind == P_CONST)
            error_at(ctx->path, line, "a constant cannot come second in %s\n"
                     "Write %s %s, %s.", op, op, number_text(b->negative, b->value),
                     a->name);
        if (a->kind == P_CONST) {
            if (!fits(a->negative, a->value, b->type))
                constant_too_big(ctx, line, a, b, ", so the answer would always be the same");
            return;
        }
        if (!holds(a->type, b->type) && !holds(b->type, a->type))
            error_at(ctx->path, line, "%s and %s cannot be compared\n%s\n"
                     "Neither type holds every value of the other.  "
                     "Use fit to put one into a type that holds both.",
                     a->name, b->name, two_declarations(ctx, a, b, line));
        return;
    }

    if (b->kind == P_CONST)
        error_at(ctx->path, line, "the second operand of %s must be a variable\n"
                 "The answer goes there, so it cannot be a constant.", op);

    if (is_shift(s)) {
        if (a->kind == P_CONST
            && (a->negative || a->value > (unsigned long long)(b->type->bits - 1)))
            error_at(ctx->path, line, "%s %s: the count must be 0 to %d\n"
                     "%s is %s, so it has %d bits.", op, number_text(a->negative, a->value),
                     b->type->bits - 1, b->name, type_name(b->type), b->type->bits);
        if (is_op(s, "shr") && is_signed(b->type))
            error_at(ctx->path, line, "shr is for unsigned values, and %s is %s\n"
                     "Use sar, which keeps the sign.", b->name, type_name(b->type));
        if (is_op(s, "sar") && !is_signed(b->type))
            error_at(ctx->path, line, "sar is for signed values, and %s is %s\n"
                     "Use shr.", b->name, type_name(b->type));
        return;
    }

    if (is_op(s, "fit")) {
        if (a->kind == P_CONST)
            error_at(ctx->path, line, "fit needs a variable to check, not a constant\n"
                     "The translator already knows whether a constant fits.  Use mov.");
        if (holds(a->type, b->type))
            error_at(ctx->path, line, "%s always fits in %s\n%s\n"
                     "Use mov.  fit is only for values that might not fit.",
                     a->name, b->name, two_declarations(ctx, a, b, line));
        return;
    }

    /* mov, add, sub, and, or, xor, imul: the source must fit the destination. */
    if (a->kind == P_CONST) {
        if (!fits(a->negative, a->value, b->type))
            constant_too_big(ctx, line, a, b, "");
        return;
    }
    if (!holds(a->type, b->type)) {
        if (a->type->bits == b->type->bits)
            error_at(ctx->path, line, "%s does not fit in %s\n%s\n"
                     "Reading the same bits as another type needs as, which comes in "
                     "stage 4.  Use fit to check the value.",
                     a->name, b->name, two_declarations(ctx, a, b, line));
        if (is_signed(a->type) && !is_signed(b->type))
            error_at(ctx->path, line, "%s does not fit in %s\n%s\n"
                     "A signed value can be negative, so it never fits in an unsigned "
                     "type of any size.  Use fit to check the value.",
                     a->name, b->name, two_declarations(ctx, a, b, line));
        error_at(ctx->path, line, "%s does not fit in %s\n%s\n"
                 "Widen %s, or use fit to check the value.",
                 a->name, b->name, two_declarations(ctx, a, b, line), b->name);
    }
}

static void check_op(Ctx *ctx, Stmt *s)
{
    int i, n;

    for (i = 0; i < s->nops; i++)
        s->places[i] = resolve(ctx, &s->ops[i], s->line);
    check_op_types(ctx, s);

    /* Which scratch registers: r11, or the via register (chapter 4). */
    n = scratch_needed(s);
    s->nscratch = n;
    s->scratch[0] = s->scratch[1] = REG_NONE;
    if (s->via != REG_NONE) {
        if (s->via == RSP)
            error_at(ctx->path, s->line, "via rsp is not allowed\n"
                     "rsp holds the stack pointer.  Name another register.");
        if (s->via == R11)
            error_at(ctx->path, s->line, "via r11 is not needed\n"
                     "r11 is already the scratch register.  Remove via, or name another one.");
        if (n == 0)
            error_at(ctx->path, s->line, "this line needs no scratch register\n"
                     "Remove via %s.", reg_names[s->via]);
        for (i = 0; i < s->nops; i++)
            if (s->places[i].kind == P_REG && s->places[i].reg == s->via)
                error_at(ctx->path, s->line, "via %s is the register of %s\n"
                         "The scratch register must be one this line does not use.",
                         reg_names[s->via], s->places[i].name);
        if (n == 1) {
            s->scratch[0] = s->via;
        } else {
            s->scratch[0] = R11;
            s->scratch[1] = s->via;
        }
    } else if (n == 2) {
        error_at(ctx->path, s->line, "this line needs two scratch registers\n"
                 "Both values are 8 bits and in memory, so each is extended first.  "
                 "Name the second with via, as in: %s a, b via rax", s->op);
    } else if (n == 1) {
        s->scratch[0] = R11;
    }

    /* r11 cannot be an operand of a line that uses it as scratch. */
    for (i = 0; i < s->nops; i++)
        if (s->scratch[0] == R11)
            scratch_clash(ctx, s->line, R11, &s->places[i], "this line");

    /* Shifting a value in rcx by a count elsewhere: loading cl would
     * destroy the value first. */
    if (is_shift(s) && s->places[0].kind != P_CONST
        && !(s->places[0].kind == P_REG && s->places[0].reg == RCX)
        && s->places[1].kind == P_REG && s->places[1].reg == RCX)
        error_at(ctx->path, s->line, "%s is in rcx, so it cannot be shifted by a count "
                 "in another place\n"
                 "The count goes in cl, which would destroy %s first.  Keep %s in another "
                 "register, or the count in rcx.", s->places[1].name, s->places[1].name,
                 s->places[1].name);
}

/* ------------------------------------------------------------------ */
/* Pass 1: if                                                         */
/* ------------------------------------------------------------------ */

static void check_test(Ctx *ctx, Cond *c, int *scratch)
{
    Place *l = &c->pleft, *r = &c->pright;
    const Place *v;

    if (c->kind != C_TEST) {
        int i;

        for (i = 0; i < c->nkids; i++)
            check_test(ctx, c->kids[i], scratch);
        return;
    }

    *l = resolve(ctx, &c->left, c->line);
    *r = resolve(ctx, &c->right, c->line);
    if (l->kind == P_CONST && r->kind == P_CONST)
        error_at(ctx->path, c->line, "this test compares two constants\n"
                 "One of them must be a variable.");

    if (l->kind == P_CONST || r->kind == P_CONST) {
        const Place *k = l->kind == P_CONST ? l : r;

        v = l->kind == P_CONST ? r : l;
        if (!fits(k->negative, k->value, v->type))
            constant_too_big(ctx, c->line, k, v, ", so the test would always give the same answer");
        c->is_signed = is_signed(v->type);
        c->bits = v->type->bits;
        if (v->type->bits == 64 && !fits_imm32(k->negative, k->value))
            *scratch = 1;
        return;
    }

    if (!holds(l->type, r->type) && !holds(r->type, l->type))
        error_at(ctx->path, c->line, "%s and %s cannot be compared\n%s\n"
                 "Neither type holds every value of the other.  "
                 "Use fit to put one into a type that holds both.",
                 l->name, r->name, two_declarations(ctx, l, r, c->line));
    v = holds(l->type, r->type) ? r : l;    /* the larger type */
    c->is_signed = is_signed(v->type);
    c->bits = v->type->bits;
    if (l->type->bits != r->type->bits || (l->kind == P_MEM && r->kind == P_MEM))
        *scratch = 1;
}

/* No test of an if that uses r11 as scratch may read a value in r11. */
static void check_test_clash(Ctx *ctx, Cond *c)
{
    int i;

    if (c->kind != C_TEST) {
        for (i = 0; i < c->nkids; i++)
            check_test_clash(ctx, c->kids[i]);
        return;
    }
    scratch_clash(ctx, c->line, R11, &c->pleft, "this if");
    scratch_clash(ctx, c->line, R11, &c->pright, "this if");
}

/* ------------------------------------------------------------------ */
/* Pass 1: calls                                                      */
/* ------------------------------------------------------------------ */

/* Is this argument a string: one written in the call, or a text name? */
static int is_string_arg(Program *prog, const Arg *a)
{
    return a->kind == A_STRING || (a->kind == A_NAME && !a->negative
                                   && find_text(prog, a->name) != NULL);
}

/* How many parameters are marked as the .len of a text pointer. */
static int count_lengths(const Decl *d)
{
    int i, n = 0;

    for (i = 0; i < d->nparams; i++)
        if (d->params[i].length_of >= 0)
            n++;
    return n;
}

/* "fd, buf and len" */
static const char *param_list(const Decl *d)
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

static void wrong_count(Program *prog, const Stmt *s, const Decl *d)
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

/* "price, argument 1 of add_tax" */
static const char *param_text(const Decl *d, int i)
{
    static char buf[300];

    snprintf(buf, sizeof buf, "%s, argument %d of %s", d->params[i].name, i + 1, d->name);
    return buf;
}

/* Check one argument against parameter i, and fill in values[i]. */
static void check_value(Ctx *ctx, Stmt *s, Arg *a, int argno, int i)
{
    Program *prog = ctx->prog;
    const char *path = ctx->path;
    const Param *pa = &s->decl->params[i];
    const char *callee = s->decl->name;
    Value *v = &s->values[i];
    TextEntry *e = NULL;

    memset(v, 0, sizeof *v);

    if (a->kind == A_NAME || a->kind == A_LEN) {
        e = find_text(prog, a->name);
        if (a->kind == A_LEN && e == NULL) {
            if (global_line(prog, a->name) != 0 || find_local(ctx, a->name) != NULL)
                error_at(path, s->line, "%s is not a text string, so it has no .len\n"
                         "Only names from the text section have a length.", a->name);
            error_at(path, s->line, "%s is not declared\n"
                     "Check the spelling, or add it to the text section: %s = \"...\"",
                     a->name, a->name);
        }
        if (a->kind == A_NAME && e != NULL && a->negative)
            error_at(path, s->line, "-%s: only a number or a constant can follow a minus sign\n"
                     "%s is a string.", a->name, a->name);
    }

    /* A string, for a text pointer of a system call. */
    if (is_string_arg(prog, a)) {
        if (is_number_type(pa->type))
            error_at(path, s->line, "argument %d of %s, %s, is a number (%s), but %s is a string\n"
                     "Pass a number here.%s", argno, callee, pa->name, type_name(pa->type),
                     a->kind == A_STRING ? "the argument" : a->name,
                     a->kind == A_NAME ? "  For its length, write NAME.len." : "");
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
        return;
    }

    /* A number or a variable. */
    v->place = resolve(ctx, a, s->line);
    if (!is_number_type(pa->type))
        error_at(path, s->line, "argument %d of %s, %s, is a pointer (%s), but a %s was given\n"
                 "Pass a string, or a name from the text section.  Passing pointers "
                 "comes in stage 4.", argno, callee, pa->name, type_name(pa->type),
                 v->place.kind == P_CONST ? "number" : "variable");

    if (v->place.kind == P_CONST) {
        char low[32], high[32];

        v->kind = V_NUMBER;
        v->negative = v->place.negative;
        v->value = v->place.value;
        if (!fits(v->negative, v->value, pa->type)) {
            type_range(pa->type, low, high, sizeof low);
            error_at(path, s->line, "%s does not fit in %s, argument %d of %s, which is %s\n"
                     "%s holds %s to %s.", number_text(v->negative, v->value),
                     pa->name, argno, callee, type_name(pa->type),
                     type_name(pa->type), low, high);
        }
        return;
    }

    v->kind = V_PLACE;
    if (!holds(v->place.type, pa->type)) {
        if (v->place.type->bits == pa->type->bits)
            error_at(path, s->line, "%s (%s) does not fit in %s, which is %s\n"
                     "Reading the same bits as another type needs as, which comes in "
                     "stage 4.  Use fit to check the value first.", v->place.name,
                     type_name(v->place.type), param_text(s->decl, i), type_name(pa->type));
        error_at(path, s->line, "%s (%s) does not fit in %s, which is %s\n"
                 "Use fit to put it into a variable of type %s first.", v->place.name,
                 type_name(v->place.type), param_text(s->decl, i), type_name(pa->type),
                 type_name(pa->type));
    }
}

/* mov f(...), place: the result must fit where it goes. */
static void check_dest(Ctx *ctx, Stmt *s)
{
    Decl *d = s->decl;
    Place *dst = &s->dest_place;
    Place *res = &s->result_place;

    if (d->never_returns)
        error_at(ctx->path, s->line, "%s never returns, so it has no result to keep\n"
                 "Write: call %s(...)", d->name, d->name);
    if (!d->has_result)
        error_at(ctx->path, s->line, "%s has no result to keep\n"
                 "Write: call %s(...)", d->name, d->name);

    *dst = resolve(ctx, &s->dest, s->line);
    if (dst->kind == P_CONST)
        error_at(ctx->path, s->line, "the result of %s must go into a variable, not a constant\n"
                 "Write it as: mov %s(...), x", d->name, d->name);

    memset(res, 0, sizeof *res);
    res->kind = P_REG;
    res->reg = d->result_reg;
    res->type = d->result_type;
    res->name = d->result_name != NULL ? d->result_name : "the result";
    res->decl_line = d->result_line != 0 ? d->result_line : d->line;

    if (!holds(res->type, dst->type)) {
        if (res->type->bits == dst->type->bits)
            error_at(ctx->path, s->line, "the result of %s (%s) does not fit in %s (%s)\n"
                     "Reading the same bits as another type needs as, which comes in "
                     "stage 4.  Use fit to check the value.", d->name,
                     type_name(res->type), dst->name, type_name(dst->type));
        error_at(ctx->path, s->line, "the result of %s (%s) does not fit in %s (%s)\n"
                 "Widen %s, or keep the result in a variable of type %s and use fit.", d->name,
                 type_name(res->type), dst->name, type_name(dst->type), dst->name,
                 type_name(res->type));
    }

    /* Extending the result into memory goes through r11. */
    s->nscratch = 0;
    s->scratch[0] = s->scratch[1] = REG_NONE;
    if (dst->kind == P_MEM && res->type->bits != dst->type->bits) {
        s->nscratch = 1;
        s->scratch[0] = R11;
    }
}

static void check_call(Ctx *ctx, Stmt *s)
{
    Program *prog = ctx->prog;
    const char *path = ctx->path;
    Decl *d = find_func(prog, s->callee);
    Arg *from_arg[MAX_PARAMS];      /* the argument that filled each parameter */
    int leave_out = 0, i, argno;

    if (d != NULL && strcmp(d->name, "start") == 0)
        error_at(path, s->line, "start cannot be called\n"
                 "start is where the program begins.  Put the work in a function of its own.");
    if (d == NULL)
        d = find_syscall(prog, s->callee);
    if (d == NULL)
        error_at(path, s->line, "%s is not declared\n"
                 "Check the spelling, or declare it in the functions section.  "
                 "The system calls are: %s.", s->callee, syscall_list(prog));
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
             * Nothing else can be passed as a pointer yet, so this is a
             * guard for later stages.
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
        check_value(ctx, s, from_arg[i], argno, i);
    }

    if (s->has_dest)
        check_dest(ctx, s);
    else
        s->nscratch = 0;
}

/* return, or return VALUE (chapter 5, "Naming a result"). */
static void check_return(Ctx *ctx, Stmt *s)
{
    Decl *d = ctx->decl;
    Place *v = &s->dest_place;
    Place *res = &s->result_place;

    if (strcmp(d->name, "start") == 0)
        error_at(ctx->path, s->line, "start cannot return\n"
                 "start never returns: end the program with call exit(...).");
    if (!d->has_result && s->has_value)
        error_at(ctx->path, s->line, "%s has no result, so return takes no value\n"
                 "Write return on its own, or add a returns line to %s.", d->name, d->name);
    if (d->has_result && d->result_name == NULL && !s->has_value)
        error_at(ctx->path, s->line, "%s has an unnamed result, so return needs a value\n"
                 "Write it as: return VALUE", d->name);
    if (d->has_result && d->result_name != NULL && s->has_value)
        error_at(ctx->path, s->line, "%s has a named result, %s, so return takes no value\n"
                 "Write: mov VALUE, %s, and then return.", d->name, d->result_name,
                 d->result_name);
    if (!s->has_value)
        return;

    memset(res, 0, sizeof *res);
    res->kind = P_REG;
    res->reg = d->result_reg;
    res->type = d->result_type;
    res->name = "the result";
    res->decl_line = d->result_line;

    *v = resolve(ctx, &s->value, s->line);
    if (v->kind == P_CONST) {
        char low[32], high[32];

        if (!fits(v->negative, v->value, res->type)) {
            type_range(res->type, low, high, sizeof low);
            error_at(ctx->path, s->line, "%s does not fit in the result of %s, which is %s\n"
                     "%s holds %s to %s.", number_text(v->negative, v->value), d->name,
                     type_name(res->type), type_name(res->type), low, high);
        }
        return;
    }
    if (!holds(v->type, res->type)) {
        if (v->type->bits == res->type->bits)
            error_at(ctx->path, s->line, "%s (%s) does not fit in the result of %s (%s)\n"
                     "Reading the same bits as another type needs as, which comes in "
                     "stage 4.  Use fit to check the value.", v->name, type_name(v->type),
                     d->name, type_name(res->type));
        error_at(ctx->path, s->line, "%s (%s) does not fit in the result of %s (%s)\n"
                 "Use fit to put it into a variable of type %s first.", v->name,
                 type_name(v->type), d->name, type_name(res->type), type_name(res->type));
    }
}

/* preserve: work out which registers it saves. */
static void check_preserve(Ctx *ctx, Stmt *s)
{
    int i, j;

    s->nsaved = 0;
    if (!s->all) {
        for (i = 0; i < s->nregs; i++)
            s->saved[s->nsaved++] = s->regs[i];
        return;
    }
    /* Every register named in this function: parameters, a named result
     * and regs, each once. */
    for (i = 0; i < ctx->nlocals; i++) {
        for (j = 0; j < s->nsaved; j++)
            if (s->saved[j] == ctx->locals[i].reg)
                break;
        if (j == s->nsaved)
            s->saved[s->nsaved++] = ctx->locals[i].reg;
    }
    if (s->nsaved == 0)
        error_at(ctx->path, s->line, "%s names no registers, so there is nothing to preserve\n"
                 "Name the registers, as in: preserve rcx", ctx->decl->name);
}

/* ------------------------------------------------------------------ */
/* Pass 1: blocks                                                     */
/* ------------------------------------------------------------------ */

static void check_block(Ctx *ctx, Block *b);

static int jump_is(const char *jump, const char *name)
{
    return jump != NULL && strcmp(jump, name) == 0;
}

/* The loop a break or continue goes to. */
static void find_target(Ctx *ctx, Stmt *s)
{
    const char *word = s->kind == S_BREAK ? "break" : "continue";
    int i;

    if (ctx->nloops == 0)
        error_at(ctx->path, s->line, "%s must be inside a loop\n"
                 "It leaves or restarts the loop around it.", word);
    if (s->loop_name == NULL) {
        s->target = (Stmt *)ctx->loops[ctx->nloops - 1];
        return;
    }
    for (i = ctx->nloops - 1; i >= 0; i--)
        if (ctx->loops[i]->loop_name != NULL
            && strcmp(ctx->loops[i]->loop_name, s->loop_name) == 0) {
            s->target = (Stmt *)ctx->loops[i];
            return;
        }
    error_at(ctx->path, s->line, "there is no loop named %s around this line\n"
             "Name the loop, as in: loop %s { ... }, or check the spelling.",
             s->loop_name, s->loop_name);
}

/* Every loop name in a function is different, and is not a variable. */
static void check_loop_name(Ctx *ctx, const Stmt *s, const Block *b)
{
    int i;

    for (i = 0; i < b->n; i++) {
        const Stmt *o = &b->stmts[i];

        if (o != s && o->kind == S_LOOP && o->loop_name != NULL
            && strcmp(o->loop_name, s->loop_name) == 0 && o->line < s->line)
            error_at(ctx->path, s->line, "there is already a loop named %s, on line %d\n"
                     "Give each loop in a function its own name.", s->loop_name, o->line);
        check_loop_name(ctx, s, &o->body);
        check_loop_name(ctx, s, &o->other);
    }
}

static void check_stmt(Ctx *ctx, Stmt *s)
{
    switch (s->kind) {
    case S_CALL:
        check_call(ctx, s);
        break;
    case S_OP:
        check_op(ctx, s);
        break;
    case S_JUMP:
        check_block(ctx, &s->body);
        if (s->has_else)
            check_block(ctx, &s->other);
        break;
    case S_LOOP:
        if (s->loop_name != NULL) {
            int first = global_line(ctx->prog, s->loop_name);

            check_not_reserved(ctx->prog, s->loop_name, s->line);
            if (first != 0 || find_local(ctx, s->loop_name) != NULL)
                error_at(ctx->path, s->line, "%s is already the name of a variable\n"
                         "Give the loop another name.", s->loop_name);
            check_loop_name(ctx, s, &ctx->func->body);
        }
        ctx->loops = xrealloc(ctx->loops, (ctx->nloops + 1) * sizeof *ctx->loops);
        ctx->loops[ctx->nloops++] = s;
        check_block(ctx, &s->body);
        ctx->nloops--;
        break;
    case S_BREAK:
    case S_CONTINUE:
        find_target(ctx, s);
        break;
    case S_IF: {
        int scratch = 0;

        check_test(ctx, s->cond, &scratch);
        s->nscratch = scratch;
        if (scratch)
            check_test_clash(ctx, s->cond);
        check_block(ctx, &s->body);
        if (s->has_else)
            check_block(ctx, &s->other);
        break;
    }
    case S_RETURN:
        check_return(ctx, s);
        break;
    case S_PRESERVE:
        check_preserve(ctx, s);
        if (s->has_block)
            check_block(ctx, &s->body);
        break;
    case S_RESTORE:
        break;
    }
}

static void check_block(Ctx *ctx, Block *b)
{
    int i;

    for (i = 0; i < b->n; i++) {
        Stmt *s = &b->stmts[i];

        check_stmt(ctx, s);

        /* fit must be followed directly by je or jne. */
        if (is_op(s, "fit")) {
            const Stmt *n = i + 1 < b->n ? &b->stmts[i + 1] : NULL;
            const char *j = n != NULL ? n->jump : NULL;

            if (jump_is(j, "jz") || jump_is(j, "jnz"))
                error_at(ctx->path, n->line, "fit must be followed by je or jne, not %s\n"
                         "Write %s.", j, jump_is(j, "jz") ? "je" : "jne");
            if (!jump_is(j, "je") && !jump_is(j, "jne"))
                error_at(ctx->path, s->line, "fit must be followed by je or jne\n"
                         "The jump decides what happens when the value does not fit, "
                         "as in: je { call exit(1) }");
        }
    }
}

/* ------------------------------------------------------------------ */
/* Variables: uses and changes                                        */
/* ------------------------------------------------------------------ */

static int in_listed(const Listed *list, int n, const char *name)
{
    int i;

    for (i = 0; i < n; i++)
        if (strcmp(list[i].name, name) == 0)
            return 1;
    return 0;
}

/* What the walk of one function's variables found. */
typedef struct {
    Ctx *ctx;
    int *read_uses;         /* each uses entry was read */
    int *wrote_changes;     /* each changes variable was written */
} VarWalk;

/* The function reads a data variable, on this line or through a call. */
static void var_read(VarWalk *vw, const char *name, int line, const Decl *via)
{
    Decl *d = vw->ctx->decl;
    int i;

    for (i = 0; i < d->nuses; i++)
        if (strcmp(d->uses[i].name, name) == 0)
            vw->read_uses[i] = 1;
    if (in_listed(d->uses, d->nuses, name) || in_listed(d->change_vars, d->nchange_vars, name))
        return;
    if (via != NULL)
        error_at(vw->ctx->path, line, "%s calls %s, which uses %s, but %s is not in the "
                 "uses or changes of %s\n"
                 "Add %s to the uses of %s.", d->name, via->name, name, name, d->name,
                 name, d->name);
    error_at(vw->ctx->path, line, "%s reads %s, which is not in its uses or changes\n"
             "Add %s to the uses of %s, or to its changes if it also writes %s.",
             d->name, name, name, d->name, name);
}

/* The function writes a data variable, on this line or through a call. */
static void var_write(VarWalk *vw, const char *name, int line, const Decl *via)
{
    Decl *d = vw->ctx->decl;
    int i;

    for (i = 0; i < d->nchange_vars; i++)
        if (strcmp(d->change_vars[i].name, name) == 0) {
            vw->wrote_changes[i] = 1;
            return;
        }
    if (via != NULL)
        error_at(vw->ctx->path, line, "%s calls %s, which changes %s, but %s is not in the "
                 "changes of %s\n"
                 "Add %s to the changes of %s.", d->name, via->name, name, name, d->name,
                 name, d->name);
    error_at(vw->ctx->path, line, "%s writes %s, which is not in its changes\n"
             "Add %s to the changes of %s.", d->name, name, name, d->name);
}

static void var_read_place(VarWalk *vw, const Place *p, int line)
{
    if (p->kind == P_MEM)
        var_read(vw, p->name, line, NULL);
}

static void var_write_place(VarWalk *vw, const Place *p, int line)
{
    if (p->kind == P_MEM)
        var_write(vw, p->name, line, NULL);
}

static void var_cond(VarWalk *vw, const Cond *c)
{
    int i;

    if (c->kind != C_TEST) {
        for (i = 0; i < c->nkids; i++)
            var_cond(vw, c->kids[i]);
        return;
    }
    var_read_place(vw, &c->pleft, c->line);
    var_read_place(vw, &c->pright, c->line);
}

static void var_block(VarWalk *vw, const Block *b)
{
    int i, j;

    for (i = 0; i < b->n; i++) {
        const Stmt *s = &b->stmts[i];

        switch (s->kind) {
        case S_OP:
            if (s->nops == 1) {
                var_read_place(vw, &s->places[0], s->line);
                var_write_place(vw, &s->places[0], s->line);
            } else {
                var_read_place(vw, &s->places[0], s->line);
                if (!is_op(s, "mov") && !is_op(s, "fit"))
                    var_read_place(vw, &s->places[1], s->line);
                if (!is_op(s, "cmp") && !is_op(s, "test"))
                    var_write_place(vw, &s->places[1], s->line);
            }
            break;
        case S_IF:
            var_cond(vw, s->cond);
            break;
        case S_CALL:
            for (j = 0; j < s->decl->nparams; j++)
                if (s->values[j].kind == V_PLACE)
                    var_read_place(vw, &s->values[j].place, s->line);
            /* What the function it calls uses and changes, unless it is
             * calling itself: that touches nothing new. */
            if (!s->decl->is_syscall && s->decl != vw->ctx->decl) {
                for (j = 0; j < s->decl->nuses; j++)
                    var_read(vw, s->decl->uses[j].name, s->line, s->decl);
                for (j = 0; j < s->decl->nchange_vars; j++)
                    var_write(vw, s->decl->change_vars[j].name, s->line, s->decl);
            }
            if (s->has_dest)
                var_write_place(vw, &s->dest_place, s->line);
            break;
        case S_RETURN:
            if (s->has_value)
                var_read_place(vw, &s->dest_place, s->line);
            break;
        default:
            break;
        }
        var_block(vw, &s->body);
        var_block(vw, &s->other);
    }
}

/* Every variable the function reads or writes is listed, and everything
 * listed is touched.  start may read and write any variable. */
static void check_vars(Ctx *ctx)
{
    Decl *d = ctx->decl;
    VarWalk vw;
    int i;

    if (strcmp(d->name, "start") == 0)
        return;
    vw.ctx = ctx;
    vw.read_uses = xmalloc((size_t)d->nuses * sizeof(int) + 1);
    vw.wrote_changes = xmalloc((size_t)d->nchange_vars * sizeof(int) + 1);
    memset(vw.read_uses, 0, (size_t)d->nuses * sizeof(int) + 1);
    memset(vw.wrote_changes, 0, (size_t)d->nchange_vars * sizeof(int) + 1);

    var_block(&vw, &ctx->func->body);

    for (i = 0; i < d->nuses; i++)
        if (!vw.read_uses[i] && !in_listed(d->change_vars, d->nchange_vars, d->uses[i].name))
            warning_at(ctx->path, d->uses[i].line, "%s is in the uses of %s, but %s never "
                       "reads it\nRemove it from the list.", d->uses[i].name, d->name,
                       d->name);
    for (i = 0; i < d->nchange_vars; i++)
        if (!vw.wrote_changes[i])
            warning_at(ctx->path, d->change_vars[i].line, "%s is in the changes of %s, but "
                       "%s never changes it\nRemove it from the list, or move it to uses "
                       "if %s only reads it.", d->change_vars[i].name, d->name, d->name,
                       d->name);
    free(vw.read_uses);
    free(vw.wrote_changes);
}

/* ------------------------------------------------------------------ */
/* The whole program                                                  */
/* ------------------------------------------------------------------ */

void check_program(Program *prog)
{
    int i;

    check_global_names(prog);
    check_functions(prog);
    check_consts_and_data(prog);

    for (i = 0; i < prog->nfuncs; i++) {
        Ctx ctx;

        memset(&ctx, 0, sizeof ctx);
        ctx.prog = prog;
        ctx.path = prog->src->path;
        ctx.func = &prog->funcs[i];
        ctx.decl = prog->funcs[i].decl;
        collect_locals(&ctx);
        check_block(&ctx, &ctx.func->body);
        check_vars(&ctx);
        regcheck_function(prog, ctx.func);
        free(ctx.loops);
    }
}

/*
 * check.c - step 3: check names, types, sizes, scratch registers and flags.
 *
 * It works in two passes over each function.
 *
 * Pass 1 looks at one line at a time:
 *   - every name is declared, and no name hides another
 *   - every operand fits the instruction: sizes, signs and constants
 *   - how many scratch registers the line needs (r11, or the via register)
 *   - the stage 2 safety rule: no line may destroy a register named in
 *     regs, unless it is storing its own result there
 *   - every call names a system call, and its arguments fit
 *   - fit is followed by je or jne; break and continue are inside a loop
 *
 * Pass 2 follows every path through the function, as chapter 4 says,
 * tracking the flags like a register.  A jump must find flags that were
 * set by something whose flags it can use.  Where two paths meet, the
 * flags count as destroyed unless both paths bring flags from the same
 * line.  Loops are followed again until nothing changes.  Lines no path
 * reaches get a warning.
 *
 * Reading a register before it has a value is left to the stage 3 check.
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

/* The flags, as pass 2 sees them at one point of a function. */
typedef struct {
    int reachable;          /* some path gets here */
    const Stmt *setter;     /* the line that set the flags, or NULL */
    unsigned allowed;       /* the jumps those flags are good for */
    int is_signed;          /* the setter's values were signed */
    /* Why there are no flags, for messages: */
    int lost_line;          /* the line that destroyed them, or 0 */
    const char *lost_by;    /* "shl", "the call", "if" ... */
    int mixed;              /* different paths brought different flags */
} Flags;

/* A loop that pass 2 is inside, collecting the flags of break and continue. */
typedef struct {
    const Stmt *loop;
    Flags breaks;
    Flags continues;
} LoopState;

typedef struct {
    Program *prog;
    const char *path;
    FuncDef *func;

    const Stmt **loops;     /* pass 1: the loops around the current line */
    int nloops;

    LoopState *states;      /* pass 2: the loops around the current line */
    int nstates;
    int quiet;              /* pass 2: above 0 while finding a loop's flags */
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

static RegEntry *find_reg_name(FuncDef *f, const char *name)
{
    int i;

    if (f == NULL)
        return NULL;
    for (i = 0; i < f->nregs; i++)
        if (strcmp(f->regs[i].name, name) == 0)
            return &f->regs[i];
    return NULL;
}

static RegEntry *find_reg(FuncDef *f, Reg r)
{
    int i;

    for (i = 0; i < f->nregs; i++)
        if (f->regs[i].reg == r)
            return &f->regs[i];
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

/* Where a const, data or text name, or start, was declared; 0 if nowhere. */
static int global_line(Program *prog, const char *name)
{
    ConstEntry *c = find_const(prog, name);
    DataEntry *d = find_data(prog, name);
    TextEntry *t = find_text(prog, name);

    if (c != NULL) return c->line;
    if (d != NULL) return d->line;
    if (t != NULL) return t->line;
    if (strcmp(name, "start") == 0 && prog->ndecls > 0) return prog->decls[0].line;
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
        if (first != prog->consts[i].line)
            error_at(path, prog->consts[i].line, "%s is already declared, on line %d\n"
                     "Give one of them another name.", prog->consts[i].name, first);
    }
    for (i = 0; i < prog->ndatas; i++) {
        int first = global_line(prog, prog->datas[i].name);

        check_not_reserved(prog, prog->datas[i].name, prog->datas[i].line);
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
        if (first != e->line)
            error_at(path, e->line, "%s is already declared, on line %d\n"
                     "Give one of them another name.", e->name, first);
    }
    for (i = 0; i < prog->nconsts; i++)
        if (strcmp(prog->consts[i].name, "start") == 0)
            error_at(path, prog->consts[i].line, "start is already the name of a function\n"
                     "Give the constant another name.");
    for (i = 0; i < prog->ndatas; i++)
        if (strcmp(prog->datas[i].name, "start") == 0)
            error_at(path, prog->datas[i].line, "start is already the name of a function\n"
                     "Give the variable another name.");
}

static void check_sections(Program *prog)
{
    const char *path = prog->src->path;
    int i;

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

/* The registers a function names in regs. */
static void check_regs(Program *prog, FuncDef *f)
{
    const char *path = prog->src->path;
    int i, j;

    for (i = 0; i < f->nregs; i++) {
        RegEntry *r = &f->regs[i];
        int first = global_line(prog, r->name);

        check_not_reserved(prog, r->name, r->line);
        if (r->reg == RSP)
            error_at(path, r->line, "rsp cannot be named in regs\n"
                     "It holds the stack pointer.  Choose another register.");
        if (first != 0)
            error_at(path, r->line, "%s is already declared, on line %d\n"
                     "A name in regs cannot hide a const, data or text name.  "
                     "Choose another name.", r->name, first);
        for (j = 0; j < i; j++) {
            if (strcmp(f->regs[j].name, r->name) == 0)
                error_at(path, r->line, "%s is already declared, on line %d\n"
                         "Give one of them another name.", r->name, f->regs[j].line);
            if (f->regs[j].reg == r->reg)
                error_at(path, r->line, "two names for one register are not supported yet\n"
                         "%s already holds %s, on line %d.  Use another register.",
                         reg_names[r->reg], f->regs[j].name, f->regs[j].line);
        }
    }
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
        if (global_line(prog, a->name) != 0 || find_reg_name(ctx->func, a->name) != NULL)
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
    r = find_reg_name(ctx->func, a->name);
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
    if (strcmp(a->name, "start") == 0)
        error_at(ctx->path, line, "start is a function, not a value\n"
                 "Instructions work on numbers and variables.");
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
 * The stage 2 safety rule: refuse a line that destroys a register named
 * in regs.  (A line storing its own result in a register does not count
 * as destroying it; callers only pass registers that are destroyed.)
 * 'what' is the first line of the message, with %s for the register and
 * then %s for the name it holds.
 */
static void safety(Ctx *ctx, int line, Reg destroyed, const char *what)
{
    RegEntry *r;
    char first[200];

    if (destroyed == REG_NONE)
        return;
    r = find_reg(ctx->func, destroyed);
    if (r == NULL)
        return;
    snprintf(first, sizeof first, what, reg_names[destroyed], r->name);
    error_at(ctx->path, line, "%s\n"
             "Until stage 3, a line may not destroy a register named in regs.  "
             "Stage 3 will allow it where %s is no longer needed.\n"
             "Keep %s in another register%s.", first, r->name, r->name,
             destroyed == R11 ? ", or name another scratch register with via" : "");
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

    /*
     * The safety rule.  A scratch register never holds the line's result
     * (via cannot name an operand's register), and loading cl for a shift
     * destroys rcx before the shift reads it, so nothing is exempt here.
     */
    for (i = 0; i < n; i++)
        safety(ctx, s->line, s->scratch[i], s->scratch[i] == s->via
               ? "via %s would destroy %s"
               : "this line needs %s as its scratch register, but it holds %s");
    if (is_shift(s) && s->places[0].kind != P_CONST
        && !(s->places[0].kind == P_REG && s->places[0].reg == RCX))
        safety(ctx, s->line, RCX, "this shift puts its count in cl, so %s would lose %s");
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
static void check_value(Ctx *ctx, Stmt *s, Arg *a, int argno, int i)
{
    Program *prog = ctx->prog;
    const char *path = ctx->path;
    const Param *pa = &s->decl->params[i];
    const char *callee = s->decl->name;
    Value *v = &s->values[i];
    TextEntry *e = NULL;

    memset(v, 0, sizeof *v);

    /* A name must be a const or a text entry; variables come later. */
    if (a->kind == A_NAME || a->kind == A_LEN) {
        e = find_text(prog, a->name);
        if (a->kind == A_NAME && e == NULL && find_const(prog, a->name) == NULL) {
            if (strcmp(a->name, "start") == 0)
                error_at(path, s->line, "start is a function, not a value\n"
                         "Pass a number, a string, or a name from the text section.");
            if (find_data(prog, a->name) != NULL || find_reg_name(ctx->func, a->name) != NULL)
                error_at(path, s->line, "passing a variable to a call is not supported yet\n"
                         "For now, arguments are numbers, constants and strings.");
            error_at(path, s->line, "%s is not declared\n"
                     "Check the spelling, or declare it in the const or text section.",
                     a->name);
        }
        if (a->kind == A_LEN && e == NULL) {
            if (global_line(prog, a->name) != 0 || find_reg_name(ctx->func, a->name) != NULL)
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

    if (is_number_type(pa->type)) {
        char low[32], high[32];

        if (is_string_arg(prog, a))
            error_at(path, s->line, "argument %d of %s, %s, is a number (%s), but %s is a string\n"
                     "Pass a number here.%s", argno, callee, pa->name, type_name(pa->type),
                     a->kind == A_STRING ? "the argument" : a->name,
                     a->kind == A_NAME ? "  For its length, write NAME.len." : "");

        v->kind = V_NUMBER;
        constant_of(prog, a, &v->negative, &v->value);
        if (!fits(v->negative, v->value, pa->type)) {
            type_range(pa->type, low, high, sizeof low);
            error_at(path, s->line, "%s does not fit in %s, argument %d of %s, which is %s\n"
                     "%s holds %s to %s.", number_text(v->negative, v->value),
                     pa->name, argno, callee, type_name(pa->type),
                     type_name(pa->type), low, high);
        }
        return;
    }

    /* The parameter is a pointer. */
    if (!is_string_arg(prog, a))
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

static void check_call(Ctx *ctx, Stmt *s)
{
    Program *prog = ctx->prog;
    const char *path = ctx->path;
    SysDecl *d = find_syscall(prog, s->callee);
    Arg *from_arg[MAX_PARAMS];      /* the argument that filled each parameter */
    int leave_out = 0, i, argno;

    if (d == NULL && strcmp(s->callee, "start") == 0)
        error_at(path, s->line, "calling your own functions is not supported yet\n"
                 "For now call can only run a system call: %s.", syscall_list(prog));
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

    /* The safety rule: a call that returns destroys its registers. */
    if (!d->never_returns) {
        char what[120];

        snprintf(what, sizeof what, "%s would destroy %%s, which holds %%s", d->name);
        for (i = 0; i < d->nparams; i++)
            safety(ctx, s->line, d->params[i].reg, what);
        if (d->has_result)
            safety(ctx, s->line, d->result_reg, what);
        for (i = 0; i < d->nchanges; i++)
            safety(ctx, s->line, d->changes[i], what);
    }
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
            if (first != 0 || find_reg_name(ctx->func, s->loop_name) != NULL)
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
        if (scratch)
            safety(ctx, s->line, R11, "this test needs %s as its scratch register, "
                   "but it holds %s");
        s->nscratch = scratch;
        check_block(ctx, &s->body);
        if (s->has_else)
            check_block(ctx, &s->other);
        break;
    }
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
/* Pass 2: flags                                                      */
/* ------------------------------------------------------------------ */

/* The jumps, as bits of Flags.allowed. */
static const char *const jump_names[] = {
    "je", "jne", "jz", "jnz", "jl", "jle", "jg", "jge",
    "jb", "jbe", "ja", "jae", "jo", "jno"
};
#define NJUMPS 14
#define J_EQUAL     0x000Fu     /* je jne jz jnz */
#define J_SIGNED    0x00F0u     /* jl jle jg jge */
#define J_UNSIGNED  0x0F00u     /* jb jbe ja jae */
#define J_OVERFLOW  0x3000u     /* jo jno */
#define J_FIT       0x0003u     /* je jne */

static unsigned jump_bit(const char *jump)
{
    int i;

    for (i = 0; i < NJUMPS; i++)
        if (strcmp(jump_names[i], jump) == 0)
            return 1u << i;
    return 0;
}

/* The signed jump for an unsigned one, and back: jl <-> jb ... */
static const char *other_kind(const char *jump)
{
    static const char *const pairs[][2] = {
        { "jl", "jb" }, { "jle", "jbe" }, { "jg", "ja" }, { "jge", "jae" }
    };
    int i;

    for (i = 0; i < 4; i++) {
        if (strcmp(pairs[i][0], jump) == 0) return pairs[i][1];
        if (strcmp(pairs[i][1], jump) == 0) return pairs[i][0];
    }
    return jump;
}

static Flags unreachable(void)
{
    Flags f;

    memset(&f, 0, sizeof f);
    return f;
}

static Flags destroyed(int line, const char *by)
{
    Flags f = unreachable();

    f.reachable = 1;
    f.lost_line = line;
    f.lost_by = by;
    return f;
}

static Flags set_by(const Stmt *s, unsigned allowed, int is_signed_value)
{
    Flags f = unreachable();

    f.reachable = 1;
    f.setter = s;
    f.allowed = allowed;
    f.is_signed = is_signed_value;
    return f;
}

/* Where two paths meet. */
static Flags merge(Flags a, Flags b)
{
    if (!a.reachable)
        return b;
    if (!b.reachable)
        return a;
    if (a.setter != NULL && a.setter == b.setter)
        return a;
    /* If one path destroyed the flags, that path explains why they are gone. */
    if (a.setter == NULL && b.setter != NULL)
        return a;
    if (b.setter == NULL && a.setter != NULL)
        return b;
    if (a.setter == NULL && b.setter == NULL) {
        a.mixed = a.mixed || b.mixed;
        return a;
    }
    /* Both paths set the flags, on different lines. */
    a.setter = NULL;
    a.allowed = 0;
    a.lost_line = 0;
    a.mixed = 1;
    return a;
}

static int same_flags(Flags a, Flags b)
{
    return a.reachable == b.reachable && a.setter == b.setter && a.mixed == b.mixed
        && a.lost_line == b.lost_line;
}

/* The flags after an instruction (chapter 4's table). */
static Flags flags_after_op(const Stmt *s, Flags in)
{
    const char *op = s->op;
    const Place *dst = &s->places[s->nops - 1];
    int sig;

    if (is_op(s, "mov") || is_op(s, "not"))
        return in;
    if (is_shift(s))
        return destroyed(s->line, op);
    if (is_op(s, "fit"))
        return set_by(s, J_FIT, 0);

    if (is_op(s, "cmp") || is_op(s, "test")) {
        const Place *a = &s->places[0], *b = &s->places[1];

        if (a->kind == P_CONST)
            sig = is_signed(b->type);
        else
            sig = is_signed(holds(a->type, b->type) ? b->type : a->type);
        return set_by(s, J_EQUAL | (sig ? J_SIGNED : J_UNSIGNED), sig);
    }

    sig = is_signed(dst->type);
    if (is_op(s, "imul")) {
        if (!sig || dst->type->bits == 8)
            return destroyed(s->line, op);
        return set_by(s, J_OVERFLOW, 1);
    }
    if (is_op(s, "inc") || is_op(s, "dec"))
        return set_by(s, J_EQUAL | (sig ? J_SIGNED | J_OVERFLOW : 0), sig);
    if (is_op(s, "add") || is_op(s, "sub") || is_op(s, "neg"))
        return set_by(s, J_EQUAL | (sig ? J_SIGNED | J_OVERFLOW : J_UNSIGNED), sig);
    /* and, or, xor */
    return set_by(s, J_EQUAL | (sig ? J_SIGNED : J_UNSIGNED), sig);
}

/* Can this jump use the flags it finds?  If not, say why. */
static void check_jump(Ctx *ctx, const char *jump, int line, Flags f)
{
    unsigned bit = jump_bit(jump);
    const Stmt *setter = f.setter;

    if (ctx->quiet > 0 || !f.reachable)
        return;

    if (setter == NULL) {
        if (f.mixed)
            error_at(ctx->path, line, "%s needs the flags, but different paths reach it "
                     "with different flags\n"
                     "Put a cmp or test right before the jump.", jump);
        if (f.lost_line != 0)
            error_at(ctx->path, line, "%s needs the flags, but %s on line %d destroyed them\n"
                     "Shifts, calls, 8-bit and unsigned imul, and if all destroy the flags.  "
                     "Put a cmp or test right before the jump.", jump, f.lost_by, f.lost_line);
        error_at(ctx->path, line, "%s needs the flags, but nothing before it sets them\n"
                 "Put a cmp or test before the jump.", jump);
    }

    if (f.allowed & bit)
        return;

    if (is_op(setter, "fit"))
        error_at(ctx->path, line, "only je or jne can follow fit\n"
                 "je is taken when the value fitted, jne when it did not.");
    if (is_op(setter, "imul"))
        error_at(ctx->path, line, "only jo or jno can follow imul\n"
                 "imul sets the flags for overflow only.  Use cmp for other tests.");
    if (bit & J_OVERFLOW) {
        if ((is_op(setter, "add") || is_op(setter, "sub") || is_op(setter, "neg")
             || is_op(setter, "inc") || is_op(setter, "dec")) && !f.is_signed)
            error_at(ctx->path, line, "%s must follow signed arithmetic, but the %s on line %d "
                     "is on an unsigned value\n"
                     "Unsigned arithmetic wraps without overflow.  Use jb or jae for a carry "
                     "after add or sub.", jump, setter->op, setter->line);
        error_at(ctx->path, line, "%s must follow a signed add, sub, neg, inc, dec or imul\n"
                 "The flags here come from the %s on line %d.", jump, setter->op, setter->line);
    }
    if ((bit & J_UNSIGNED) && (is_op(setter, "inc") || is_op(setter, "dec")))
        error_at(ctx->path, line, "%s does not set the carry flag, so %s cannot follow it\n"
                 "Use cmp before the jump.", setter->op, jump);
    if ((is_op(setter, "inc") || is_op(setter, "dec")) && !f.is_signed)
        error_at(ctx->path, line, "%s after %s on an unsigned value cannot be used\n"
                 "After inc and dec on an unsigned value, only je, jne, jz and jnz "
                 "work.  Use cmp before the jump.", jump, setter->op);
    if (bit & J_UNSIGNED)
        error_at(ctx->path, line, "%s after %s signed values: use %s\n"
                 "%s is for unsigned values.  The flags come from the %s on line %d.",
                 jump, is_op(setter, "cmp") || is_op(setter, "test") ? "comparing" : "working on",
                 other_kind(jump), jump, setter->op, setter->line);
    error_at(ctx->path, line, "%s after %s unsigned values: use %s\n"
             "%s is for signed values.  The flags come from the %s on line %d.",
             jump, is_op(setter, "cmp") || is_op(setter, "test") ? "comparing" : "working on",
             other_kind(jump), jump, setter->op, setter->line);
}

static Flags flow_block(Ctx *ctx, const Block *b, Flags in);

static LoopState *loop_state(Ctx *ctx, const Stmt *loop)
{
    int i;

    for (i = ctx->nstates - 1; i >= 0; i--)
        if (ctx->states[i].loop == loop)
            return &ctx->states[i];
    return NULL;
}

/*
 * A loop: the flags at its first line come from the line before it, from
 * the end of the body going round again, and from every continue.  Follow
 * the body until that stops changing, then once more to report.
 */
static Flags flow_loop(Ctx *ctx, const Stmt *s, Flags in)
{
    Flags top = in, end, out;
    LoopState st;
    int idx;

    if (s->jump != NULL)
        check_jump(ctx, s->jump, s->line, in);

    ctx->states = xrealloc(ctx->states, (ctx->nstates + 1) * sizeof *ctx->states);
    idx = ctx->nstates++;

    ctx->quiet++;
    for (;;) {
        Flags next_top;

        memset(&st, 0, sizeof st);
        st.loop = s;
        st.breaks = unreachable();
        st.continues = unreachable();
        ctx->states[idx] = st;

        end = flow_block(ctx, &s->body, top);
        next_top = merge(in, merge(end, ctx->states[idx].continues));
        if (same_flags(next_top, top))
            break;
        top = next_top;
    }
    ctx->quiet--;

    /* Once more, reporting what it finds. */
    st.loop = s;
    st.breaks = unreachable();
    st.continues = unreachable();
    ctx->states[idx] = st;
    end = flow_block(ctx, &s->body, top);
    if (s->bottom != NULL)
        check_jump(ctx, s->bottom, s->body.close_line, end);

    out = ctx->states[idx].breaks;
    if (s->jump != NULL)
        out = merge(out, in);           /* the jump at the top skipped it */
    if (s->bottom != NULL)
        out = merge(out, end);          /* the jump at the bottom was not taken */
    ctx->nstates--;
    return out;
}

static Flags flow_stmt(Ctx *ctx, const Stmt *s, Flags in)
{
    switch (s->kind) {
    case S_CALL:
        if (s->decl->never_returns)
            return unreachable();
        return destroyed(s->line, "the call");
    case S_OP:
        return flags_after_op(s, in);
    case S_JUMP: {
        Flags body;

        check_jump(ctx, s->jump, s->line, in);
        body = flow_block(ctx, &s->body, in);
        if (s->has_else)
            return merge(body, flow_block(ctx, &s->other, in));
        return merge(body, in);
    }
    case S_LOOP:
        return flow_loop(ctx, s, in);
    case S_BREAK:
    case S_CONTINUE: {
        LoopState *ls = loop_state(ctx, s->target);

        if (s->jump != NULL)
            check_jump(ctx, s->jump, s->line, in);
        if (ls != NULL) {
            if (s->kind == S_BREAK)
                ls->breaks = merge(ls->breaks, in);
            else
                ls->continues = merge(ls->continues, in);
        }
        return s->jump != NULL ? in : unreachable();
    }
    case S_IF: {
        Flags lost = destroyed(s->line, "the if");
        Flags body = flow_block(ctx, &s->body, lost);

        if (s->has_else)
            return merge(body, flow_block(ctx, &s->other, lost));
        return merge(body, lost);
    }
    }
    return in;
}

static Flags flow_block(Ctx *ctx, const Block *b, Flags in)
{
    int i, warned = 0;

    for (i = 0; i < b->n; i++) {
        if (!in.reachable) {
            if (!warned && ctx->quiet == 0)
                warning_at(ctx->path, b->stmts[i].line, "this line can never run\n"
                           "The lines before it always leave the block: "
                           "a break, a continue, an exit or a loop that never ends.");
            warned = 1;
            continue;
        }
        in = flow_stmt(ctx, &b->stmts[i], in);
    }
    return in;
}

/* ------------------------------------------------------------------ */
/* The whole program                                                  */
/* ------------------------------------------------------------------ */

void check_program(Program *prog)
{
    Ctx ctx;
    FuncDef *start;
    Stmt *last;
    Flags at_start;

    memset(&ctx, 0, sizeof ctx);
    ctx.prog = prog;
    ctx.path = prog->src->path;

    check_global_names(prog);
    check_sections(prog);
    check_consts_and_data(prog);

    start = &prog->funcs[0];
    ctx.func = start;
    check_regs(prog, start);
    check_block(&ctx, &start->body);

    /* No flags at the start of a function. */
    at_start = unreachable();
    at_start.reachable = 1;
    flow_block(&ctx, &start->body, at_start);

    /*
     * start never returns: the processor would run on past its end.  So
     * its last line must call something declared "returns never", such
     * as exit.  Stage 3 replaces this with a check of every path.
     */
    last = start->body.n > 0 ? &start->body.stmts[start->body.n - 1] : NULL;
    if (last == NULL || last->kind != S_CALL || !last->decl->never_returns)
        error_at(prog->src->path, start->end_line,
                 "start reaches its closing } without a call that never returns\n"
                 "start never returns.  Make its last line a call declared "
                 "returns never, such as: call exit(0)");

    free(ctx.loops);
    free(ctx.states);
}

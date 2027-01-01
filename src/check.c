/*
 * check.c - step 3, first part: check names, types, sizes and contracts.
 *
 * It looks at one line at a time:
 *   - every name is declared, and no name hides another
 *   - struct layouts, with warnings for padding C would add; constant
 *     sums; array lengths
 *   - every place in memory: fields, items, pointers, its address and
 *     the scratch registers that address needs (chapter 4)
 *   - every function is declared once, has one body, and has a sound
 *     contract: parameters, result, uses and changes
 *   - every operand fits the instruction: sizes, signs and constants
 *   - how many scratch registers the line needs (r11, or the via register)
 *   - every call names a function or system call, and its arguments and
 *     result fit
 *   - return, preserve and restore are written correctly
 *   - every variable a function reads or writes is in its uses or changes
 *   - fit is followed by je or jne; break and continue are inside a loop
 *   - pointers, lea, as and reads are used as chapters 3 and 5 say, and
 *     an asm block's lists are sound
 *
 * Then regcheck.c follows every path of each function for registers and
 * flags.
 */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>

#include <math.h>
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

/* A decimal, f32 or f64 (stage 8). */
static int is_decimal(const Type *t)
{
    return t != NULL && t->letter == 'f';
}

/* The decimal types, for constants and for messages. */
static Type f64_type = { 'f', 64, 0, NULL, NULL, 0, NULL, NULL, 0 };
static Type f32_type = { 'f', 32, 0, NULL, NULL, 0, NULL, NULL, 0 };

/* A pointer to bytes, the kind a string can be passed as. */
static int is_text_pointer(const Type *t)
{
    return t->letter == '*' && t->to->letter == 'u' && t->to->bits == 8;
}

/* reads *u8: the one pointer that data can start as something else than 0 */
int is_reads_text(const Type *t)
{
    return is_text_pointer(t) && t->reads;
}

static int is_pointer(const Type *t)
{
    return t->letter == '*';
}

/* An array or a struct: something that cannot be moved whole. */
static int is_aggregate(const Type *t)
{
    return t->letter == 'a' || t->letter == 's';
}

/* Write a type the way it is written in the source: i32, *u8, u8[64], Item */
/* Each text a message helper gives is a copy of its own (xstrdup), so a
 * message that names several types, numbers or places can never find one
 * of them overwritten by the next: a nested type takes a buffer for each
 * level, and the few buffers there were ran out (after 1.0.1).  jp10 runs
 * once and exits, so the copies are never freed. */
static const char *type_name(const Type *t)
{
    if (t->letter == '*')
        return textf("%s*%s", t->reads ? "reads " : "", type_name(t->to));
    if (t->letter == 'a')
        return textf("%s[%lld]", type_name(t->to), t->count);
    if (t->letter == 's')
        return textf("%s", t->sname);
    return textf("%c%d", t->letter, t->bits);
}

/* How to point at a type: *Item for a struct, and for an array a
 * pointer to its item, since a pointer to a whole array is not supported
 * (chapter 3). */
static const char *pointer_to(const Type *t)
{
    return textf("*%s", type_name(t->letter == 'a' ? t->to : t));
}

/* For an array of pointers, the note that *u8[4] is not a pointer. */
static const char *array_note(const Type *t)
{
    if (t->letter != 'a' || t->to->letter != '*')
        return "";
    return textf("  %s is an array of %lld pointers.  A pointer to a whole array "
                   "is not supported: point to its item type, or to a struct that holds the array.",
                   type_name(t), t->count);
}

/* A type as written, for jp10 regs: a copy that stays. */
const char *type_text(const Type *t)
{
    return xstrdup(type_name(t));
}

/* The same type, ignoring reads on the outermost pointer. */
static int same_type(const Type *a, const Type *b)
{
    if (a->letter != b->letter)
        return 0;
    switch (a->letter) {
    case '*': return same_type(a->to, b->to) && a->to->reads == b->to->reads;
    case 'a': return a->count == b->count && same_type(a->to, b->to);
    case 's': return a->sdef == b->sdef;
    default:  return a->bits == b->bits;
    }
}

/* The smallest and largest value of a number type, as text. */
static void type_range(const Type *t, char *low, char *high, size_t size)
{
    if (is_pointer(t)) {
        snprintf(low, size, "0");
        snprintf(high, size, "0 (the only constant a pointer takes)");
        return;
    }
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

/* Does the number (negative, value) fit in the number type t?  A pointer
 * takes only 0 (chapter 3). */
static int fits(int negative, unsigned long long value, const Type *t)
{
    if (is_pointer(t))
        return value == 0;
    if (is_aggregate(t))
        return 0;
    if (t->letter == 'u') {
        if (negative)
            return 0;
        return t->bits == 64 || value <= (1ULL << t->bits) - 1;
    }
    if (negative)
        return value <= (1ULL << (t->bits - 1));
    return value <= (1ULL << (t->bits - 1)) - 1;
}

/*
 * Does type b hold every value of type a?  For numbers, the rules of
 * chapter 3.  A pointer holds a pointer to the same type, and a reads
 * pointer also holds one without reads, but not the other way round.
 * What they point to must agree on reads too: the address of a reads *u8
 * is a *reads *u8, and a **u8 would let the text be changed (a bug fix
 * after 1.0.1: lea names, list with list : **u8 was taken).
 */
static int holds(const Type *a, const Type *b)
{
    if (is_pointer(a) || is_pointer(b))
        return is_pointer(a) && is_pointer(b) && same_type(a->to, b->to)
               && a->to->reads == b->to->reads && (!a->reads || b->reads);
    if (is_aggregate(a) || is_aggregate(b))
        return 0;
    if (is_decimal(a) || is_decimal(b))     /* decimals: the same size only (stage 8) */
        return a->letter == b->letter && a->bits == b->bits;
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
    return xstrdup(b);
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

    int lea_source;         /* resolving what lea takes the address of: a
                               text name is a place then (stage 7) */
} Ctx;

/* ------------------------------------------------------------------ */
/* Names                                                              */
/* ------------------------------------------------------------------ */

/* The slot of NAME in T, or the empty one where it belongs.  LIST is the list
 * T is of: SIZE bytes for each entry, whose name is a char * at byte AT. */
static int *name_slot(const NameTable *t, const char *list, size_t size, size_t at,
                      const char *name)
{
    const unsigned char *c;
    unsigned h = 2166136261u;           /* FNV-1a */

    for (c = (const unsigned char *)name; *c != 0; c++)
        h = (h ^ *c) * 16777619u;
    for (;; h++) {
        int *slot = &t->slots[h & (unsigned)(t->nslots - 1)];

        if (*slot == 0
            || strcmp(*(char *const *)(list + (size_t)(*slot - 1) * size + at), name) == 0)
            return slot;
    }
}

/* Where NAME is in a list of N entries, each SIZE bytes with its name at byte
 * AT: the first with it, or -1. */
int name_at(NameTable *t, const void *list, size_t size, size_t at, int n,
                   const char *name)
{
    if (n > t->count) {                 /* the list has grown (it never shrinks) */
        if (t->nslots < 2 * n) {
            t->nslots = t->nslots == 0 ? 64 : t->nslots;
            while (t->nslots < 2 * n)
                t->nslots *= 2;
            free(t->slots);
            t->slots = xmalloc((size_t)t->nslots * sizeof *t->slots);
            memset(t->slots, 0, (size_t)t->nslots * sizeof *t->slots);
            t->count = 0;
        }
        for (; t->count < n; t->count++) {
            int *slot = name_slot(t, list, size, at,
                                  *(char *const *)((const char *)list
                                                   + (size_t)t->count * size + at));

            if (*slot == 0)             /* a second one of a name is not found */
                *slot = t->count + 1;
        }
    }
    return n == 0 ? -1 : *name_slot(t, list, size, at, name) - 1;
}

#define NAME_AT(table, list, n, name) \
    name_at(&(table), (list), sizeof *(list), \
            (size_t)((const char *)&(list)->name - (const char *)(list)), (n), (name))

static int const_at(Program *prog, const char *name)
{
    return NAME_AT(prog->const_names, prog->consts, prog->nconsts, name);
}

static int struct_at(Program *prog, const char *name)
{
    return NAME_AT(prog->struct_names, prog->structs, prog->nstructs, name);
}

static int data_at(Program *prog, const char *name)
{
    return NAME_AT(prog->data_names, prog->datas, prog->ndatas, name);
}

static int buf_at(Program *prog, const char *name)
{
    return NAME_AT(prog->buf_names, prog->bufs, prog->nbufs, name);
}

static int text_at(Program *prog, const char *name)
{
    return NAME_AT(prog->text_names, prog->texts, prog->ntexts, name);
}

static int decl_at(Program *prog, const char *name)
{
    return NAME_AT(prog->decl_names, prog->decls, prog->ndecls, name);
}

static TextEntry *find_text(Program *prog, const char *name)
{
    int i = text_at(prog, name);

    return i < 0 ? NULL : &prog->texts[i];
}

static ConstEntry *find_const(Program *prog, const char *name)
{
    int i = const_at(prog, name);

    return i < 0 ? NULL : &prog->consts[i];
}

static DataEntry *find_data(Program *prog, const char *name)
{
    int i = data_at(prog, name);

    return i < 0 ? NULL : &prog->datas[i];
}

/* A register name of the function being checked: a parameter, a named
 * result, or a name in regs. */
static StructDef *find_struct(Program *prog, const char *name)
{
    int i = struct_at(prog, name);

    if (i < 0)
        return NULL;
    /* another library's public struct: its types point to the original, so
     * both sides have the same type */
    return prog->structs[i].origin != NULL ? prog->structs[i].origin : &prog->structs[i];
}

static BufEntry *find_buf(Program *prog, const char *name)
{
    int i = buf_at(prog, name);

    return i < 0 ? NULL : &prog->bufs[i];
}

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
    int i = decl_at(prog, name);

    return i < 0 ? NULL : &prog->decls[i];
}

/* Where a const, data or text name, or a function, was declared; 0 if
 * nowhere.  These share one set of names (chapter 3). */
static int global_line(Program *prog, const char *name)
{
    ConstEntry *c = find_const(prog, name);
    DataEntry *d = find_data(prog, name);
    TextEntry *t = find_text(prog, name);
    Decl *f = find_func(prog, name);
    StructDef *s = find_struct(prog, name);
    BufEntry *b = find_buf(prog, name);

    if (c != NULL) return c->line;
    if (s != NULL) return s->line;
    if (d != NULL) return d->line;
    if (b != NULL) return b->line;
    if (t != NULL) return t->line;
    if (f != NULL) return f->line;
    return 0;
}

/* A list of the system calls, for messages: "write, exit" */
static const char *syscall_list(Program *prog)
{
    const char *list = "";
    int i;

    for (i = 0; i < prog->nsys; i++)
        list = textf("%s%s%s", list, i > 0 ? ", " : "", prog->sys[i].name);
    return list;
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

        if (prog->consts[i].lib != NULL)
            continue;   /* another library's: checked there, and at import */
        check_not_reserved(prog, prog->consts[i].name, prog->consts[i].line);
        if (find_func(prog, prog->consts[i].name) != NULL)
            continue;   /* reported below */
        if (first != prog->consts[i].line) {
            /* A constant of the declarations file (lib/syscalls.j10) is
             * in the same set: name that file, and point at the program's
             * own line. */
            int j;

            for (j = 0; j < i; j++)
                if (strcmp(prog->consts[j].name, prog->consts[i].name) == 0)
                    break;
            if (j < i && prog->consts[j].file != NULL && prog->consts[i].file != NULL
                && strcmp(prog->consts[j].file, prog->consts[i].file) != 0) {
                const ConstEntry *mine = strcmp(prog->consts[i].file, path) == 0
                                         ? &prog->consts[i] : &prog->consts[j];
                const ConstEntry *theirs = mine == &prog->consts[i]
                                           ? &prog->consts[j] : &prog->consts[i];

                error_at(path, mine->line, "%s is already declared, in %s on line %d\n"
                         "The system call declarations come with every program, and their "
                         "names are taken.  Give yours another name.", mine->name,
                         shown_path(theirs->file), theirs->line);
            }
            error_at(path, prog->consts[i].line, "%s is already declared, on line %d\n"
                     "Give one of them another name.", prog->consts[i].name, first);
        }
    }
    for (i = 0; i < prog->ndatas; i++) {
        int first = global_line(prog, prog->datas[i].name);

        if (prog->datas[i].lib != NULL)
            continue;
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

        if (e->lib != NULL)
            continue;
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
    for (i = 0; i < prog->nstructs; i++) {
        int first = global_line(prog, prog->structs[i].name);

        if (prog->structs[i].lib != NULL)
            continue;
        if (first != prog->structs[i].line)
            error_at(path, prog->structs[i].line, "%s is already declared, on line %d\n"
                     "Give one of them another name.", prog->structs[i].name, first);
        if (find_func(prog, prog->structs[i].name) != NULL)
            error_at(path, prog->structs[i].line, "%s is already the name of a function\n"
                     "Give the struct another name.", prog->structs[i].name);
    }
    for (i = 0; i < prog->nbufs; i++) {
        int first = global_line(prog, prog->bufs[i].name);

        if (prog->bufs[i].lib != NULL)
            continue;
        check_not_reserved(prog, prog->bufs[i].name, prog->bufs[i].line);
        if (first != prog->bufs[i].line)
            error_at(path, prog->bufs[i].line, "%s is already declared, on line %d\n"
                     "Give one of them another name.", prog->bufs[i].name, first);
        if (find_func(prog, prog->bufs[i].name) != NULL)
            error_at(path, prog->bufs[i].line, "%s is already the name of a function\n"
                     "Give the buffer another name.", prog->bufs[i].name);
    }
    for (i = 0; i < prog->nconsts; i++)
        if (prog->consts[i].lib == NULL && find_func(prog, prog->consts[i].name) != NULL)
            error_at(path, prog->consts[i].line, "%s is already the name of a function\n"
                     "Give the constant another name.", prog->consts[i].name);
    for (i = 0; i < prog->ndatas; i++)
        if (prog->datas[i].lib == NULL && find_func(prog, prog->datas[i].name) != NULL)
            error_at(path, prog->datas[i].line, "%s is already the name of a function\n"
                     "Give the variable another name.", prog->datas[i].name);
    for (i = 0; i < prog->ntexts; i++)
        if (prog->texts[i].lib == NULL && find_func(prog, prog->texts[i].name) != NULL
            && strcmp(prog->texts[i].name, "start") != 0)
            error_at(path, prog->texts[i].line, "%s is already the name of a function\n"
                     "Give the text entry another name.", prog->texts[i].name);
}

static const char *type_name(const Type *t);
static void resolve_type(Program *prog, Type *t, int need_layout, const char *path);
static long long type_size(const Type *t);
static int type_align(const Type *t);

/* The largest array or struct, and the most data and buffers together:
 * 1 GiB, so named variables stay below 2 GiB (chapter 3). */
#define MAX_OBJECT (1LL << 30)

static int find_global(Program *prog, const char *name, const char **file, const char **lib);

/* A name that belongs to one function: a parameter, a named result or a
 * name in regs.  It may not hide a const, data or text name, or a
 * function, and it is not a word JP10 keeps. */
static void check_local_name(Program *prog, const char *name, int line, const char *what)
{
    const char *file = NULL, *lib;
    int first = find_global(prog, name, &file, &lib);

    check_not_reserved(prog, name, line);
    if (first == 0)
        return;
    /* (a name of lib/syscalls.j10 is no library's, but stands in another file too) */
    error_at(prog->src->path, line, "%s is already declared, %son line %d\n"
             "A name in %s cannot hide a const, data or text name, or a function.  "
             "Choose another name.", name,
             file == NULL || strcmp(file, prog->src->path) == 0
                 ? "" : textf("in %s ", shown_path(file)), first, what);
}

/* A variable named in uses or changes must be a data variable. */
static void check_listed_var(Program *prog, const Decl *d, const Listed *v, const char *list)
{
    const char *path = prog->src->path;

    if (find_data(prog, v->name) != NULL || find_buf(prog, v->name) != NULL)
        return;
    if (find_const(prog, v->name) != NULL)
        error_at(path, v->line, "%s is a constant, so it cannot be in %s\n"
                 "%s lists data variables.  Remove %s.", v->name, list, list, v->name);
    if (find_text(prog, v->name) != NULL)
        error_at(path, v->line, "%s is a text string, so it cannot be in %s\n"
                 "Text strings never change, and reading them needs no listing.  "
                 "Remove %s.", v->name, list, v->name);
    error_at(path, v->line, "%s in the %s of %s is not declared\n"
             "%s lists variables from the data and buffers sections.  Check the spelling.",
             v->name, list, d->name, list);
}

/* The names in an asks line are system calls that return; in the clause of an
 * asm block exit may stand too. */
static void check_asked_names(Program *prog, const Decl *d, int in_asm)
{
    const char *path = prog->src->path;
    int i;

    for (i = 0; i < d->nasks; i++) {
        const Decl *sys = find_syscall(prog, d->asks[i].name);

        if (sys == NULL)
            error_at(path, d->asks[i].line, "%s is not a system call JP10 knows\n"
                     "The system calls are: %s.", d->asks[i].name, syscall_list(prog));
        if (sys->never_returns && !in_asm)
            error_at(path, d->asks[i].line, "%s never returns, so it is not listed in asks\n"
                     "Remove it.", d->asks[i].name);
    }
}

/* A register and the type it is declared with (stage 8): xmm registers
 * hold decimals, and decimals live only in xmm registers. */
static void reg_fits_type(const char *path, int line, Reg r, const Type *t, const char *name)
{
    if (IS_XMM(r) && !is_decimal(t))
        error_at(path, line, "%s is in %s, which holds decimals, but %s is %s\n"
                 "Use a whole-number register such as rbx, or make %s an f64.", name,
                 reg_names[r], name, type_name(t), name);
    if (!IS_XMM(r) && is_decimal(t))
        error_at(path, line, "%s is %s, which lives in an xmm register, not %s\n"
                 "Declare it in one of xmm0 to xmm14 (xmm15 is the scratch register for "
                 "decimals).", name, type_name(t), reg_names[r]);
}

/* One declaration in the functions section, on its own. */
static void check_c_decl(Program *prog, Decl *d);
static void check_callback_decl(Program *prog, Decl *d);

static void check_decl(Program *prog, Decl *d)
{
    const char *path = prog->src->path;
    int i, j;

    if (d->is_c) {
        check_c_decl(prog, d);
        return;
    }
    check_not_reserved(prog, d->name, d->line);
    /* Functions and system calls have names of their own, but call exit(...)
     * is the end of the program everywhere (docs/papers/ask.md). */
    if (strcmp(d->name, "exit") == 0)
        error_at(path, d->line, "%s is the name of a system call\n"
                 "Give the function another name.", d->name);

    /* Registers hold numbers and pointers. */
    for (i = 0; i < d->nparams; i++) {
        resolve_type(prog, d->params[i].type, 0, path);
        if (is_aggregate(d->params[i].type))
            error_at(path, d->params[i].line, "%s is %s, which does not fit in a register\n"
                     "Pass a pointer to it instead, such as: %s %s: %s%s", d->params[i].name,
                     type_name(d->params[i].type), reg_names[d->params[i].reg],
                     d->params[i].name, pointer_to(d->params[i].type),
                     array_note(d->params[i].type));
    }
    if (d->has_result) {
        resolve_type(prog, d->result_type, 0, path);
        if (is_aggregate(d->result_type))
            error_at(path, d->result_line, "a result cannot be %s, which does not fit in a "
                     "register\nReturn a pointer to it instead, such as %s.%s",
                     type_name(d->result_type), pointer_to(d->result_type),
                     array_note(d->result_type));
    }

    /* A function that never returns works like start: no lists. */
    if (d->never_returns && !d->is_syscall && (d->nchanges > 0 || d->nchange_vars > 0
                                               || d->nuses > 0))
        error_at(path, d->line, "%s never returns, so it has no uses or changes\n"
                 "Like start, it may read and write any register and variable.  Remove the "
                 "lines.", d->name);
    if (d->never_returns && d->nasks > 0)
        error_at(path, d->asks[0].line, "%s never returns, so it has no asks\n"
                 "Like start, it may ask for anything.  Remove the line.", d->name);

    /* Program arguments: the count, an i64, and the list, a **u8. */
    if (strcmp(d->name, "start") == 0) {
        for (i = 0; i < d->nparams; i++) {
            const Type *t = d->params[i].type;
            int ok = i == 0 ? (t->letter == 'i' && t->bits == 64)
                            : (is_pointer(t) && is_pointer(t->to) && t->to->to->letter == 'u'
                               && t->to->to->bits == 8);

            if (!ok)
                error_at(path, d->params[i].line, "%s of start must be %s, not %s\n"
                         "Write them as: start(r14 argc: i64, r15 argv: **u8)",
                         i == 0 ? "the count" : "the list", i == 0 ? "i64" : "**u8",
                         type_name(t));
        }
    }

    for (i = 0; i < d->nparams; i++) {
        Param *pa = &d->params[i];

        reg_fits_type(path, pa->line, pa->reg, pa->type, pa->name);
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
        reg_fits_type(path, d->result_line, d->result_reg, d->result_type,
                      d->result_name != NULL ? d->result_name : "the result");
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
    check_asked_names(prog, d, 0);
    for (i = 0; i < d->nuses; i++)
        for (j = 0; j < d->nchange_vars; j++)
            if (strcmp(d->uses[i].name, d->change_vars[j].name) == 0)
                warning_at(path, d->uses[i].line, "%s is in both the uses and the changes "
                           "of %s\n"
                           "changes is enough: remove it from uses.", d->uses[i].name,
                           d->name);
    if (d->is_callback)
        check_callback_decl(prog, d);
}

/* ------------------------------------------------------------------ */
/* Calling C (stage 8, chapter 9)                                     */
/* ------------------------------------------------------------------ */

/* Where C puts whole numbers and pointers, in order; decimals go in
 * xmm0 to xmm7.  The rest go on the stack. */
static const Reg c_int_regs[6] = { RDI, RSI, RDX, RCX, R8, R9 };

/* A type C passes in an xmm register. */
static int c_decimal(const Type *t)
{
    return t->letter == 'f';
}

/*
 * Fill in where C passes each argument: the next whole-number or decimal
 * register, or else the next 8-byte stack slot.  Counts the slots, and
 * the decimals in registers (for al, when the function takes ...).
 */
static void c_registers(Decl *d)
{
    int ints = 0, decs = 0, i;

    d->nstack = 0;
    for (i = 0; i < d->nparams; i++) {
        Param *pa = &d->params[i];

        pa->reg = REG_NONE;
        pa->stack_slot = -1;
        if (c_decimal(pa->type) && decs < 8)
            pa->reg = (Reg)(XMM0 + decs++);
        else if (!c_decimal(pa->type) && ints < 6)
            pa->reg = c_int_regs[ints++];
        else
            pa->stack_slot = d->nstack++;
    }
    d->nxmm = decs;
}

/* A type C can pass in a register: a number, a decimal or a pointer. */
static void c_type(Program *prog, Decl *d, Type *t, int line, const char *what, int is_param)
{
    const char *path = prog->src->path;

    if (t->letter == 'c') {
        if (!is_param)
            error_at(path, line, "the result of %s cannot be a callback\n"
                     "Give it back as a pointer: returns *u8.", d->name);
        return;
    }
    resolve_type(prog, t, 0, path);
    if (t->letter == 's')
        error_at(path, line, "%s of %s is the struct %s, passed whole, which JP10 "
                 "does not do\n"
                 "Only pointers to structs can be passed to C, such as *%s.",
                 what, d->name, t->sname, t->sname);
    if (t->letter == 'a')
        error_at(path, line, "%s of %s is an array, which C never passes whole\n"
                 "Write a pointer to its items, such as *u8.", what, d->name);
}

/* c NAME(...): its types, and the registers and stack slots C uses. */
static void check_c_decl(Program *prog, Decl *d)
{
    const char *path = prog->src->path;
    int i, j;

    check_not_reserved(prog, d->name, d->line);
    if (strcmp(d->name, "exit") == 0)
        error_at(path, d->line, "exit is C's exit already\n"
                 "Leave this line out, and write: call exit(...)");
    for (i = 0; i < d->nparams; i++) {
        Param *pa = &d->params[i];
        char what[64];

        snprintf(what, sizeof what, "argument %d", i + 1);
        check_not_reserved(prog, pa->name, pa->line);
        for (j = 0; j < i; j++)
            if (strcmp(d->params[j].name, pa->name) == 0)
                error_at(path, pa->line, "%s is already the name of argument %d of %s\n"
                         "Give each argument its own name.", pa->name, j + 1, d->name);
        c_type(prog, d, pa->type, pa->line, what, 1);
    }
    if (d->has_result)
        c_type(prog, d, d->result_type, d->result_line, "the result", 0);
    c_registers(d);

    /* C fixes these: every C function may destroy rax, rcx, rdx, rsi,
     * rdi, r8-r11 and every xmm register (chapter 9). */
    d->result_reg = REG_NONE;
    if (d->has_result)
        d->result_reg = c_decimal(d->result_type) ? XMM0 : RAX;
    d->nchanges = 0;
    if (!d->never_returns) {
        static const Reg changed[] = { RAX, RCX, RDX, RSI, RDI, R8, R9, R10, R11 };

        for (i = 0; i < (int)(sizeof changed / sizeof changed[0]); i++)
            if (changed[i] != d->result_reg) {
                d->change_line[d->nchanges] = d->line;
                d->changes[d->nchanges++] = changed[i];
            }
        for (i = XMM0; i <= XMM15; i++)
            if ((Reg)i != d->result_reg) {
                d->change_line[d->nchanges] = d->line;
                d->changes[d->nchanges++] = (Reg)i;
            }
    }
}

/*
 * callback NAME(...): C calls it, so its arguments and result are where
 * C puts them, and it keeps the registers C expects kept.
 */
static void check_callback_decl(Program *prog, Decl *d)
{
    static const char order[] = "C passes whole numbers and pointers in rdi, rsi, rdx, rcx, "
                                "r8 and r9, and decimals in xmm0 to xmm7, each in that order.";
    static const Reg kept[] = { RBX, RBP, R12, R13, R14, R15 };
    const char *path = prog->src->path;
    int ints = 0, decs = 0, i, j;

    for (i = 0; i < d->nparams; i++) {
        Param *pa = &d->params[i];
        int dec = c_decimal(pa->type);
        Reg want;

        if ((dec && decs == 8) || (!dec && ints == 6))
            error_at(path, pa->line, "%s is argument %d of the callback %s, which C would "
                     "pass on the stack\n"
                     "A callback takes at most six whole numbers and pointers and eight "
                     "decimals, all in registers.", pa->name, i + 1, d->name);
        want = dec ? (Reg)(XMM0 + decs++) : c_int_regs[ints++];
        if (pa->reg != want)
            error_at(path, pa->line, "%s, argument %d of the callback %s, must be in %s, "
                     "where C puts it\n%s", pa->name, i + 1, d->name, reg_names[want], order);
    }
    if (d->has_result) {
        Reg want = c_decimal(d->result_type) ? XMM0 : RAX;

        if (d->result_reg != want)
            error_at(path, d->result_line, "the callback %s must return its result in %s, "
                     "where C looks for it\n"
                     "Write it as: returns %s %s%s%s", d->name, reg_names[want],
                     reg_names[want], d->result_name != NULL ? d->result_name : "",
                     d->result_name != NULL ? ": " : "", type_name(d->result_type));
    }
    for (i = 0; i < d->nchanges; i++)
        for (j = 0; j < (int)(sizeof kept / sizeof kept[0]); j++)
            if (d->changes[i] == kept[j])
                error_at(path, d->change_line[i], "the callback %s cannot change %s\n"
                         "C expects rbx, rbp and r12 to r15 kept.  Put it back with "
                         "preserve and restore, and take it off the list.",
                         d->name, reg_names[kept[j]]);
}

/* The functions section and the bodies in the code section match. */
static void check_functions(Program *prog)
{
    const char *path = prog->src->path;
    Decl *start;
    int i, j;

    if (prog->is_library) {
        /* A library has no start, and needs no sections at all. */
        for (i = 0; i < prog->ndecls; i++)
            if (strcmp(prog->decls[i].name, "start") == 0)
                error_at(path, prog->decls[i].line, "a library has no start\n"
                         "start belongs to the program.  Remove it.");
    } else if (prog->functions_line == 0)
        error_at(path, prog->line, "the program has no functions section\n"
                 "Add one after the program line:\n"
                 "functions\n"
                 "    start()");
    if (prog->code_line == 0 && !prog->is_library)
        error_at(path, prog->line, "the program has no code section\n"
                 "Add one at the end:\n"
                 "code\n"
                 "function start {\n"
                 "    call exit(0)\n"
                 "}");

    /* Each function declared once, with one body. */
    for (i = 0; i < prog->ndecls; i++) {
        j = decl_at(prog, prog->decls[i].name);         /* the first of the name */
        if (j < i)
            error_at(path, prog->decls[i].line, "%s is already declared, on line %d\n"
                     "Remove this line.", prog->decls[i].name, prog->decls[j].line);
    }
    for (i = 0; i < prog->nfuncs; i++) {
        FuncDef *f = &prog->funcs[i];
        Decl *d = find_func(prog, f->name);

        if (d != NULL && d->lib != NULL)
            error_at(path, f->line, "%s is a public function of the %s library\n"
                     "Give your function another name.", f->name, d->lib);
        if (d != NULL && d->is_c)
            error_at(path, f->line, "%s is a C function, so it has no body here\n"
                     "Its code is in the C library.  Remove this body.", f->name);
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

    /* In a program that uses C, start is C's main (chapter 9). */
    if (prog->uses_c && !prog->is_library)
        for (i = 0; i < prog->ndecls; i++)
            if (strcmp(prog->decls[i].name, "main") == 0 && prog->decls[i].lib == NULL)
                error_at(path, prog->decls[i].line, "main is the name C gives the program's "
                         "start\n"
                         "In a program that uses C, start becomes C's main.  Give the "
                         "function another name.");

    start = find_func(prog, "start");
    if (start == NULL && !prog->is_library)
        error_at(path, prog->functions_line, "start is not declared\n"
                 "Every program needs start.  Add this line below functions:\n"
                 "    start()");
    for (i = 0; i < prog->ndecls; i++) {
        Decl *d = &prog->decls[i];

        if (d->def != NULL || d->lib != NULL || d->is_c)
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
        if (prog->decls[i].lib == NULL)    /* a library checks its own */
            check_decl(prog, &prog->decls[i]);
}

/* An entry of regs in REG, or of stack (REG_NONE), with the name of the result:
 * in the result's own register it is one too many, and elsewhere another value. */
static void not_the_result(const Ctx *ctx, const char *name, int line, Reg reg)
{
    const Decl *d = ctx->decl;
    const char *result;

    if (!d->has_result || d->result_name == NULL || strcmp(d->result_name, name) != 0)
        return;
    result = reg_names[d->result_reg];
    if (reg == d->result_reg)
        error_at(ctx->path, line, "%s is already the name of the result, in %s\n"
                 "Remove %s from regs: returns %s %s on line %d names it.", name, result,
                 name, result, name, d->result_line);
    error_at(ctx->path, line, "%s is already the name of the result, in %s\n"
             "This one is %s%s, so the two are different values.  Give one of them another "
             "name.", name, result, reg == REG_NONE ? "on the " : "in ",
             reg == REG_NONE ? "stack" : reg_names[reg]);
}

/* The register names of one function: its parameters, a named result and
 * its regs.  Two names may share a register (chapter 5). */
static void collect_locals(Ctx *ctx)
{
    Program *prog = ctx->prog;
    FuncDef *f = ctx->func;
    Decl *d = ctx->decl;
    int i, j, notes = 0;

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

        resolve_type(prog, r->type, 0, ctx->path);
        if (is_aggregate(r->type))
            error_at(ctx->path, r->line, "%s is %s, which does not fit in a register\n"
                     "Put it on the stack instead, or keep a pointer to it in %s, such as "
                     "%s.%s", r->name, type_name(r->type), reg_names[r->reg],
                     pointer_to(r->type), array_note(r->type));
        check_local_name(prog, r->name, r->line, "regs");
        not_the_result(ctx, r->name, r->line, r->reg);
        reg_fits_type(ctx->path, r->line, r->reg, r->type, r->name);
        if (r->reg == RSP)
            error_at(ctx->path, r->line, "rsp cannot be named in regs\n"
                     "It holds the stack pointer.  Choose another register.");
        for (j = 0; j < ctx->nlocals; j++)
            if (strcmp(ctx->locals[j].name, r->name) == 0)
                error_at(ctx->path, r->line, "%s is already declared, on line %d\n"
                         "Give one of them another name.", r->name, ctx->locals[j].line);
        ctx->locals[ctx->nlocals++] = *r;
    }

    /* The stack section: names that belong to this function too. */
    for (i = 0; i < f->nstack; i++) {
        BufEntry *b = &f->stack[i];

        resolve_type(prog, b->type, 1, ctx->path);
        check_local_name(prog, b->name, b->line, "stack");
        not_the_result(ctx, b->name, b->line, REG_NONE);
        for (j = 0; j < ctx->nlocals; j++)
            if (strcmp(ctx->locals[j].name, b->name) == 0)
                error_at(ctx->path, b->line, "%s is already declared, on line %d\n"
                         "Give one of them another name.", b->name, ctx->locals[j].line);
        for (j = 0; j < i; j++)
            if (strcmp(f->stack[j].name, b->name) == 0)
                error_at(ctx->path, b->line, "%s is already declared, on line %d\n"
                         "Give one of them another name.", b->name, f->stack[j].line);

        /* The check follows every stack number and pointer: refuse more
         * than it can follow, rather than leave some out. */
        if (!is_aggregate(b->type) && ++notes > MAX_STACK_NOTES)
            error_at(ctx->path, b->line, "%s has more than %d numbers and pointers on its "
                     "stack\n"
                     "The check follows each one.  Put some of them in a struct or an array "
                     "on the stack.", ctx->func->name, MAX_STACK_NOTES);

        /* Its place among the stack names, aligned like a field. */
        b->size = type_size(b->type);
        b->align = type_align(b->type);
        f->stack_size = (f->stack_size + b->align - 1) / b->align * b->align;
        b->offset = f->stack_size;
        f->stack_size += b->size;
    }
}

/* ------------------------------------------------------------------ */
/* Constants                                                          */
/* ------------------------------------------------------------------ */

static void const_value(Program *prog, ConstEntry *c);
static void resolve_type(Program *prog, Type *t, int need_layout, const char *path);
static long long type_size(const Type *t);

/* A number with its sign, for constant sums. */
typedef struct {
    int negative;
    unsigned long long value;
} Num;

static Num make_num(int negative, unsigned long long value)
{
    Num n;

    n.negative = negative && value != 0;
    n.value = value;
    return n;
}

/* Too large or too small for 64 bits. */
static void sum_too_big(const char *path, int line)
{
    error_at(path, line, "this sum does not fit in 64 bits\n"
             "A constant runs from -9223372036854775808 to 18446744073709551615.");
}

static Num num_add(Num a, Num b, const char *path, int line)
{
    if (a.negative == b.negative) {
        unsigned long long limit = a.negative ? 0x8000000000000000ULL : ~0ULL;

        if (a.value > limit - b.value)
            sum_too_big(path, line);
        return make_num(a.negative, a.value + b.value);
    }
    if (a.value >= b.value)
        return make_num(a.negative, a.value - b.value);
    return make_num(b.negative, b.value - a.value);
}

static Num num_mul(Num a, Num b, const char *path, int line)
{
    int negative = a.negative != b.negative;
    unsigned long long limit = negative ? 0x8000000000000000ULL : ~0ULL;

    if (b.value != 0 && a.value > limit / b.value)
        sum_too_big(path, line);
    return make_num(negative, a.value * b.value);
}

/* Work out a constant sum (chapter 3). */
static void layout_struct(Program *prog, StructDef *s);

/* What is being worked out now, each for the one before it: constants, structs
 * and the operators of sums.  parse.c has the same limit for what is written in
 * one place; this one is for a constant or struct that needs one further down,
 * which needs one further down. */
static int working;

static void work_on(const char *path, const char *name, int line)
{
    if (++working > MAX_DEPTH)
        error_at(path, line, "%s is nested more than %d deep\n"
                 "Constants, structs and the operators of a sum count together, when each "
                 "needs one further down.  Write each above the ones that need it.",
                 name, MAX_DEPTH);
}

static Num eval_operator(Program *prog, Expr *e, const char *path);

static Num eval_expr(Program *prog, Expr *e, const char *path)
{
    Num n;

    if (e->kind == E_NUM)
        return make_num(0, e->value);
    if (e->kind == E_NAME || e->kind == E_LEN)
        return eval_operator(prog, e, path);
    working++;
    n = eval_operator(prog, e, path);
    working--;
    return n;
}

static Num eval_operator(Program *prog, Expr *e, const char *path)
{
    Num a, b;

    switch (e->kind) {
    case E_NUM:
        return make_num(0, e->value);
    case E_NAME: {
        ConstEntry *c = find_const(prog, e->name);

        if (c == NULL) {
            if (global_line(prog, e->name) != 0)
                error_at(path, e->line, "%s is not a constant, so it cannot be in a sum\n"
                         "A sum is made of numbers, constants, .len and sizeof.", e->name);
            error_at(path, e->line, "%s is not declared\n"
                     "Check the spelling, or declare it in the const section.", e->name);
        }
        const_value(prog, c);
        return make_num(c->negative, c->number);
    }
    case E_LEN: {
        TextEntry *t = find_text(prog, e->name);

        if (t == NULL)
            error_at(path, e->line, "%s is not a text string, so it has no .len\n"
                     "Only names from the text section have a length.", e->name);
        return make_num(0, (unsigned long long)t->len);
    }
    case E_SIZEOF:
        resolve_type(prog, e->type, 1, path);
        return make_num(0, (unsigned long long)type_size(e->type));
    case E_OFFSETOF: {
        StructDef *s = find_struct(prog, e->name);
        int i;

        if (s == NULL)
            error_at(path, e->line, "%s is not a struct\n"
                     "offsetof takes a struct and one of its fields, as in: offsetof(Item, size).",
                     e->name);
        if (s->opaque)
            error_at(path, e->line, "%s has no fields JP10 knows: only C knows what is in it\n"
                     "offsetof works on a struct written with its fields.", e->name);
        layout_struct(prog, s);
        for (i = 0; i < s->nfields; i++)
            if (strcmp(s->fields[i].name, e->field) == 0)
                return make_num(0, (unsigned long long)s->fields[i].offset);
        error_at(path, e->line, "%s has no field named %s\n"
                 "Check the spelling in struct %s.", e->name, e->field, e->name);
        return make_num(0, 0);
    }
    case E_NEG:
        a = eval_expr(prog, e->a, path);
        if (!a.negative && a.value > 0x8000000000000000ULL)
            sum_too_big(path, e->line);
        return make_num(!a.negative, a.value);
    case E_ADD:
    case E_SUB:
        a = eval_expr(prog, e->a, path);
        b = eval_expr(prog, e->b, path);
        if (e->kind == E_SUB)
            b = make_num(!b.negative, b.value);
        return num_add(a, b, path, e->line);
    case E_MUL:
        return num_mul(eval_expr(prog, e->a, path), eval_expr(prog, e->b, path), path, e->line);
    case E_DIV:
        a = eval_expr(prog, e->a, path);
        b = eval_expr(prog, e->b, path);
        if (b.value == 0)
            error_at(path, e->line, "this sum divides by 0\n"
                     "Check the constants it uses.");
        return make_num(a.negative != b.negative, a.value / b.value);  /* toward zero */
    }
    return make_num(0, 0);
}

/* ------------------------------------------------------------------ */
/* Struct layout (chapter 3)                                          */
/* ------------------------------------------------------------------ */

static int type_align(const Type *t)
{
    switch (t->letter) {
    case '*': return 8;
    case 'a': return type_align(t->to);
    case 's': return t->sdef->align;
    default:  return t->bits / 8;
    }
}

static long long type_size(const Type *t)
{
    switch (t->letter) {
    case '*': return 8;
    case 'a': return t->count * type_size(t->to);
    case 's': return t->sdef->size;
    default:  return t->bits / 8;
    }
}


/*
 * Find what a type names: a struct's definition and an array's length.
 * need_layout: its size must be known (a pointer's target need not be,
 * so a struct can point to its own kind).
 */
static void resolve_type(Program *prog, Type *t, int need_layout, const char *path)
{
    switch (t->letter) {
    case '*':
        resolve_type(prog, t->to, 0, path);
        break;
    case 'a': {
        Num n = eval_expr(prog, t->count_expr, path);

        if (n.negative || n.value == 0 || n.value > 0x7FFFFFFFFFFFULL)
            error_at(path, t->line, "an array needs a length above 0, not %s%llu\n"
                     "Write it as: u8[64]", n.negative ? "-" : "", n.value);
        t->count = (long long)n.value;
        resolve_type(prog, t->to, 1, path);
        /* Named variables live at fixed addresses below 2 GiB (chapter 3). */
        if (type_size(t->to) > MAX_OBJECT / t->count)
            error_at(path, t->line, "this array is more than 1 GiB\n"
                     "An array or struct may be at most %lld bytes, so that named variables "
                     "stay at their fixed low addresses.", MAX_OBJECT);
        break;
    }
    case 's':
        if (t->sdef == NULL) {
            t->sdef = find_struct(prog, t->sname);
            if (t->sdef == NULL)
                error_at(path, t->line, "%s is not a type\n"
                         "Types are i8 ... i64, u8 ... u64, pointers, arrays, and the "
                         "structs in the struct section.", t->sname);
        }
        if (need_layout && t->sdef->opaque)
            error_at(path, t->line, "%s is C's own struct, and JP10 does not know what it "
                     "holds\n"
                     "Only a pointer to it can be used, such as *%s.", t->sname, t->sname);
        if (need_layout)
            layout_struct(prog, t->sdef);
        break;
    case 'c':
        error_at(path, t->line, "callback is a type only for an argument of a c line\n"
                 "It is where C takes a function to call, such as qsort's compare.");
        break;
    default:
        break;
    }
}

/*
 * Lay out a struct: its fields in the order written, with no padding
 * added.  A field that is not aligned, and a size that is not a multiple
 * of the alignment, give warnings (chapter 3).
 */
static void layout_struct(Program *prog, StructDef *s)
{
    const char *path = prog->src->path;
    long long offset = 0;
    int align = 1, i, j;

    if (s->state == 2)
        return;
    if (s->state == 1)
        error_at(path, s->line, "%s holds itself\n"
                 "A struct cannot hold its own kind; it can hold a pointer to it.", s->name);
    s->state = 1;
    work_on(path, s->name, s->line);

    for (i = 0; i < s->nfields; i++) {
        Field *f = &s->fields[i];
        int a;

        check_not_reserved(prog, f->name, f->line);
        for (j = 0; j < i; j++)
            if (strcmp(s->fields[j].name, f->name) == 0)
                error_at(path, f->line, "%s already has a field named %s, on line %d\n"
                         "Give each field its own name.", s->name, f->name, s->fields[j].line);
        resolve_type(prog, f->type, 1, path);
        a = type_align(f->type);
        if (offset % a != 0)
            warning_at(path, f->line, "%s starts at byte %lld of %s, which is not a multiple "
                       "of its alignment, %d\n"
                       "Add a padding field before it, such as: _pad%d: u8[%lld]",
                       f->name, offset, s->name, a, i, a - offset % a);
        f->offset = offset;
        f->size = type_size(f->type);
        offset += f->size;
        if (a > align)
            align = a;
    }
    if (offset % align != 0)
        warning_at(path, s->line, "%s is %lld bytes, which is not a multiple of its "
                   "alignment, %d\n"
                   "Add a padding field at the end, such as: _pad: u8[%lld], so that items in "
                   "an array stay aligned.", s->name, offset, align, align - offset % align);
    if (offset > MAX_OBJECT)
        error_at(path, s->line, "%s is more than 1 GiB\n"
                 "An array or struct may be at most %lld bytes, so that named variables stay "
                 "at their fixed low addresses.", s->name, MAX_OBJECT);
    s->size = offset;
    s->align = align;
    s->state = 2;
    working--;
}

/*
 * The value of an operand that must be a constant: a number, name.len,
 * or the name of a const.  Fills in (negative, value); 0 if it is not one.
 */
/*
 * A decimal constant's bits once rounded to a type of BITS (stage 8).
 * The text is rounded exactly once, by the C library's strtod or strtof,
 * which round to the nearest as the processor does.
 */
static unsigned long long decimal_bits(const char *path, int line, int negative,
                                       const char *text, int bits)
{
    char buf[DECIMAL_MOST + 2];         /* and a minus sign */
    unsigned long long out = 0;

    snprintf(buf, sizeof buf, "%s%s", negative ? "-" : "", text);
    if (bits == 64) {
        double d = strtod(buf, NULL);

        if (isinf(d))
            error_at(path, line, "%s is too large for an f64\n"
                     "The largest f64 is about 1.7976931348623157e308.", buf);
        memcpy(&out, &d, sizeof d);
    } else {
        float f = strtof(buf, NULL);
        unsigned int u;

        if (isinf(f))
            error_at(path, line, "%s is too large for an f32\n"
                     "The largest f32 is about 3.4028235e38.  Use an f64.", buf);
        memcpy(&u, &f, sizeof u);
        out = u;
    }
    return out;
}

static void const_value(Program *prog, ConstEntry *c);

/* Is A a decimal constant: written, or the name of a decimal const?  Its
 * sign and text. */
static int decimal_constant_of(Program *prog, const Arg *a, int *negative, const char **text)
{
    if (a->kind == A_DECIMAL) {
        *negative = a->negative;
        *text = a->text;
        return 1;
    }
    if (a->kind == A_NAME && a->npath == 0) {
        ConstEntry *c = find_const(prog, a->name);

        if (c == NULL)
            return 0;
        const_value(prog, c);
        if (!c->is_decimal)
            return 0;
        *negative = c->negative ^ a->negative;
        *text = c->dtext;
        return 1;
    }
    return 0;
}

static int constant_of(Program *prog, const Arg *a, int *negative, unsigned long long *value)
{
    if (a->kind == A_DECIMAL)
        error_at(prog->src->path, a->line, "%s%s is a decimal, and a whole number goes here\n"
                 "Write a whole number.  To turn a decimal into a whole number, use fit.",
                 a->negative ? "-" : "", a->text);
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
    if (a->kind == A_EXPR) {
        Num n = eval_expr(prog, a->expr, prog->src->path);

        *negative = n.negative;
        *value = n.value;
        return 1;
    }
    if (a->kind == A_NAME && a->npath == 0) {
        ConstEntry *c = find_const(prog, a->name);

        if (c == NULL)
            return 0;
        const_value(prog, c);
        if (c->is_decimal)
            error_at(prog->src->path, a->line, "%s is a decimal constant, and a whole number "
                     "goes here\n"
                     "Write a whole number.  To turn a decimal into a whole number, use fit.",
                     a->name);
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
    const char *path = c->file != NULL ? c->file : prog->src->path;
    const Arg *a = &c->value;

    if (c->state == 2)
        return;
    if (c->state == 1)
        error_at(path, c->line, "%s is worked out from itself\n"
                 "A constant cannot depend on itself, through other constants or not.",
                 c->name);
    c->state = 1;
    work_on(path, c->name, c->line);

    /* A decimal constant (stage 8): kept as written, rounded where used */
    {
        int neg;
        const char *text;

        if (decimal_constant_of(prog, a, &neg, &text)) {
            c->is_decimal = 1;
            c->negative = neg;
            c->dtext = text;
            c->state = 2;
            working--;
            return;
        }
    }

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
    working--;
}

/* Where a starting value goes: a variable, or a field or an item of another. */
typedef struct Spot {
    const struct Spot *up;      /* NULL: the variable */
    const char *name;           /* its name, or the field's; NULL: an item */
    int index;
} Spot;

/* It as it would be written in code: options[1].kind */
static const char *spot_name(const Spot *at)
{
    const char *up;
    char *s;

    if (at->up == NULL)
        return at->name;
    up = spot_name(at->up);
    s = xmalloc(strlen(up) + (at->name != NULL ? strlen(at->name) : 12) + 3);
    if (at->name != NULL)
        sprintf(s, "%s.%s", up, at->name);
    else
        sprintf(s, "%s[%d]", up, at->index);
    return s;
}

/* A string or a name from text, whose address is stored: is v one? */
static int text_value(Program *prog, DataValue *v)
{
    const Arg *a = &v->arg;

    if (a->kind == A_STRING) {
        v->text = xmalloc(sizeof *v->text);
        memset(v->text, 0, sizeof *v->text);
        v->text->line = a->line;
        v->text->bytes = a->bytes;
        v->text->len = a->len;
        return 1;                       /* no name: a string written here */
    }
    if (a->kind != A_NAME || a->negative || a->npath > 0 || a->as_type != NULL)
        return 0;
    v->text = find_text(prog, a->name);
    return v->text != NULL;
}

/*
 * One number or pointer: a variable, a field of a struct or, with in_array, an
 * item of the array at.  Its messages name the array, which may be long, and
 * not the item.
 */
static void check_one_value(Program *prog, DataValue *v, const Type *type, const Spot *at,
                            int in_array, long long count)
{
    const char *path = prog->src->path;
    const Arg *a = &v->arg;
    char low[64], high[64];

    if (is_pointer(type)) {
        if (!in_array && a->kind == A_NUMBER && a->value == 0)
            return;
        if (!is_reads_text(type)) {
            if (at->up == NULL)
                error_at(path, v->line, "a pointer in data starts as 0\n"
                         "Write it as: %s : %s = 0", at->name, type_name(type));
            error_at(path, v->line, "%s is %s, and a pointer in data starts as 0\n"
                     "Write 0, or leave the field out.", spot_name(at), type_name(type));
        }
        if (text_value(prog, v))
            return;
        if (a->kind == A_NAME && !(in_array && a->negative) && global_line(prog, a->name) == 0)
            error_at(path, v->line, "%s is not declared\n"
                     "Check the spelling, or add it to the text section.", a->name);
        if (in_array)
            error_at(path, v->line, "a starting value of %s must be a string or a name from "
                     "text\n"
                     "%s holds reads pointers to text.", spot_name(at), spot_name(at));
        error_at(path, v->line, "%s must start as a string, a name from text, or 0\n"
                 "It is reads *u8, a pointer to text.", spot_name(at));
    }

    if (is_decimal(type)) {
        /* its bits, rounded once (stage 8) */
        int neg;
        const char *text;

        if (!decimal_constant_of(prog, a, &neg, &text))
            error_at(path, v->line, "%s starting value of %s must be a decimal, such as 0.0\n"
                     "%s %s %s.", in_array ? "a" : "the", spot_name(at), spot_name(at),
                     in_array ? "holds" : "is", type_name(type));
        v->number = decimal_bits(path, v->line, neg, text, type->bits);
        return;
    }

    if (a->kind == A_STRING && in_array)
        error_at(path, v->line, "%s holds numbers, so a string cannot go in it\n"
                 "For strings, declare it as reads *u8[%lld].", spot_name(at), count);
    if (a->kind == A_STRING)
        error_at(path, v->line, "%s must start as a number, not a string\n"
                 "It is %s.  A field that holds a string is reads *u8.", spot_name(at),
                 type_name(type));
    if (a->kind == A_LEN && find_text(prog, a->name) == NULL)
        error_at(path, v->line, "%s is not a text string, so it has no .len\n"
                 "Only names from the text section have a length.", a->name);
    if (!constant_of(prog, a, &v->negative, &v->number)) {
        if (global_line(prog, a->name) != 0)
            error_at(path, v->line, "%s starting value of %s must be a constant, but %s is not "
                     "one\n"
                     "Write a number, a character or the name of a const.",
                     in_array ? "a" : "the", spot_name(at), a->name);
        error_at(path, v->line, "%s is not declared\n"
                 "Check the spelling, or declare it in the const section.", a->name);
    }
    if (!fits(v->negative, v->number, type)) {
        type_range(type, low, high, sizeof low);
        error_at(path, v->line, "%s does not fit in %s%s, which is %s\n"
                 "%s holds %s to %s.", number_text(v->negative, v->number),
                 in_array ? "an item of " : "", spot_name(at), type_name(type),
                 type_name(type), low, high);
    }
}

static void check_start(Program *prog, DataValue *v, const Type *type, const Spot *at);

/* A struct: { x = 1, y = 2 }.  A field that is not given is zero. */
static void check_struct_values(Program *prog, DataValue *v, const Type *type, const Spot *at)
{
    const char *path = prog->src->path;
    const StructDef *def = type->sdef;
    int i, j;

    if (!v->in_braces)
        error_at(path, v->line, "%s is a struct, so its starting values go in braces\n"
                 "Name its fields, as in: { %s = ... }.  A field left out is zero.",
                 spot_name(at), def->fields[0].name);
    if (v->nvalues > 0 && v->values[0].field == NULL)
        error_at(path, v->line, "%s is a struct, so each value needs the name of its field\n"
                 "Name its fields, as in: { %s = ... }.  A field left out is zero.",
                 spot_name(at), def->fields[0].name);
    for (i = 0; i < v->nvalues; i++) {
        DataValue *one = &v->values[i];
        Spot here;

        here.up = at;
        here.name = one->field;
        here.index = 0;
        one->place = 0;
        while (one->place < def->nfields
               && strcmp(def->fields[one->place].name, one->field) != 0)
            one->place++;
        if (one->place == def->nfields)
            error_at(path, one->line, "%s has no field named %s\n"
                     "Check the spelling in struct %s.", def->name, one->field, def->name);
        for (j = 0; j < i; j++)
            if (v->values[j].place == one->place)
                error_at(path, one->line, "%s already has a starting value, on line %d\n"
                         "Give each field one value.", spot_name(&here), v->values[j].line);
        check_start(prog, one, def->fields[one->place].type, &here);
    }
}

/* An array: { 1, 2, 3 }, one value for each item (stage 7). */
static void check_array_values(Program *prog, DataValue *v, const Type *type, const Spot *at)
{
    const char *path = prog->src->path;
    const Type *item = type->to;
    int i;

    if (!v->in_braces && at->up == NULL)
        error_at(path, v->line, "%s is an array, so its starting values go in braces\n"
                 "Write one for each item, as in: %s : %s = { 1, 2, ... }.  An array that "
                 "starts as zeros goes in buffers.", at->name, at->name, type_name(type));
    if (!v->in_braces)
        error_at(path, v->line, "%s is an array, so its starting values go in braces\n"
                 "Write one for each item, as in: { 1, 2, ... }.  Leave the field out if all "
                 "are zero.", spot_name(at));
    if (v->nvalues == 0)
        error_at(path, v->line, "%s has no values between the braces\n"
                 "Give one value for each item, or leave the field out if all are zero.",
                 spot_name(at));
    if (v->values[0].field != NULL)
        error_at(path, v->line, "%s is an array, so its values have no names\n"
                 "Write one for each item, in order, as in: { 1, 2, ... }", spot_name(at));
    if (is_pointer(item) && !is_reads_text(item)) {
        if (at->up == NULL)
            error_at(path, v->line, "an array of %s in data can only start as zeros\n"
                     "Put %s in buffers.  Only an array of reads *u8 takes strings and text "
                     "names.", type_name(item), at->name);
        error_at(path, v->line, "an array of %s in data can only start as zeros\n"
                 "Leave %s out.  Only an array of reads *u8 takes strings and text names.",
                 type_name(item), spot_name(at));
    }
    if (v->nvalues != type->count)
        error_at(path, v->values[v->nvalues < type->count ? v->nvalues - 1 : type->count].line,
                 "%s has %lld items but %d starting values\n"
                 "Give exactly one value for each item.", spot_name(at), type->count,
                 v->nvalues);
    for (i = 0; i < v->nvalues; i++) {
        Spot here;

        here.up = at;
        here.name = NULL;
        here.index = i;
        if (item->letter == 's' || v->values[i].in_braces)
            check_start(prog, &v->values[i], item, &here);
        else
            check_one_value(prog, &v->values[i], item, at, 1, type->count);
    }
}

/* A starting value against the type of its place.  The first mistake is, for
 * each pair of braces, that they are of the wrong kind, then how many values
 * they have, and then each value as written. */
static void check_start(Program *prog, DataValue *v, const Type *type, const Spot *at)
{
    if (type->letter == 's') {
        check_struct_values(prog, v, type, at);
        return;
    }
    if (type->letter == 'a') {
        check_array_values(prog, v, type, at);
        return;
    }
    if (v->in_braces && at->up == NULL)
        error_at(prog->src->path, v->line, "%s is %s, so it has one starting value, not "
                 "braces\n"
                 "Only an array or a struct takes its values in braces.  Write it as: "
                 "%s : %s = 0", at->name, type_name(type), at->name, type_name(type));
    if (v->in_braces)
        error_at(prog->src->path, v->line, "%s is %s, so it has one starting value, not "
                 "braces\n"
                 "Only an array or a struct takes its values in braces.",
                 spot_name(at), type_name(type));
    check_one_value(prog, v, type, at, 0, 0);
}

static void check_consts_and_data(Program *prog)
{
    const char *path = prog->src->path;
    long long total = 8 * (long long)prog->ndatas;     /* data holds at most 8 bytes each */
    int i;

    /* Another library's public entries were checked in that library. */
    for (i = 0; i < prog->nconsts; i++)
        if (prog->consts[i].lib == NULL)
            const_value(prog, &prog->consts[i]);

    /* Every struct is laid out, in order, so its warnings come once. */
    for (i = 0; i < prog->nstructs; i++) {
        if (prog->structs[i].lib != NULL)
            continue;
        check_not_reserved(prog, prog->structs[i].name, prog->structs[i].line);
        layout_struct(prog, &prog->structs[i]);
    }

    for (i = 0; i < prog->nbufs; i++) {
        if (prog->bufs[i].lib != NULL)
            continue;
        resolve_type(prog, prog->bufs[i].type, 1, path);
        prog->bufs[i].size = type_size(prog->bufs[i].type);
        prog->bufs[i].align = type_align(prog->bufs[i].type);
        /* data and buffers together, with room for alignment */
        total += prog->bufs[i].size + prog->bufs[i].align;
        if (total > MAX_OBJECT)
            error_at(path, prog->bufs[i].line, "data and buffers come to more than 1 GiB "
                     "with %s\n"
                     "Together they may be at most %lld bytes, so that named variables stay at "
                     "their fixed low addresses.", prog->bufs[i].name, MAX_OBJECT);
    }

    for (i = 0; i < prog->ndatas; i++) {
        DataEntry *d = &prog->datas[i];
        Spot at;

        if (d->lib != NULL)
            continue;
        resolve_type(prog, d->type, 1, path);
        at.up = NULL;
        at.name = d->name;
        at.index = 0;
        check_start(prog, &d->value, d->type, &at);
        d->size = type_size(d->type);
        d->align = type_align(d->type);
        if (!d->value.in_braces)
            continue;                   /* counted above */
        total += d->size + d->align;
        if (total > MAX_OBJECT)
            error_at(path, d->line, "data and buffers come to more than 1 GiB with %s\n"
                     "Together they may be at most %lld bytes, so that named variables "
                     "stay at their fixed low addresses.", d->name, MAX_OBJECT);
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

#define LINES_NAMED 20          /* of the lines that use a variable; then "and 60 more" */

/* "  toInt : i32   declared on line 4, also used on lines 9 and 22" */
static const char *describe_variable(Ctx *ctx, const Place *p, int this_line, int name_width,
                                     int type_width)
{
    int *lines = NULL, n = 0, i, k = 0;
    const char *also = "";

    uses_in_block(&ctx->func->body, p->name, &lines, &n);
    for (i = 0; i < n; i++)
        if (lines[i] != this_line)
            lines[k++] = lines[i];
    n = k;

    if (n > 0) {
        also = textf(", also used on line%s ", n == 1 ? "" : "s");
        for (i = 0; i < n && i < LINES_NAMED; i++)
            also = textf("%s%s%d", also, i == 0 ? "" : (i == n - 1 ? " and " : ", "), lines[i]);
        if (n > LINES_NAMED)
            also = textf("%s and %d more", also, n - LINES_NAMED);
    }
    free(lines);
    return textf("%-*s : %-*s   declared on line %d%s", name_width, p->name,
                   type_width, type_name(p->type), p->decl_line, also);
}

/* The two declarations of a size error, one per line. */
static const char *two_declarations(Ctx *ctx, const Place *a, const Place *b, int line)
{
    int nw = (int)strlen(a->name), tw = (int)strlen(type_name(a->type));

    if ((int)strlen(b->name) > nw) nw = (int)strlen(b->name);
    if ((int)strlen(type_name(b->type)) > tw) tw = (int)strlen(type_name(b->type));
    return textf("%s\n%s", describe_variable(ctx, a, line, nw, tw),
                   describe_variable(ctx, b, line, nw, tw));
}

static Place resolve(Ctx *ctx, const Arg *a, int line);

static BufEntry *find_stack(Ctx *ctx, const char *name, int *index)
{
    int i;

    for (i = 0; i < ctx->func->nstack; i++)
        if (strcmp(ctx->func->stack[i].name, name) == 0) {
            *index = i;
            return &ctx->func->stack[i];
        }
    return NULL;
}

static Place *copy_place(const Place *p)
{
    Place *c = xmalloc(sizeof *c);

    *c = *p;
    return c;
}

/* The name alone: a constant, a register, or a variable in data, buffers
 * or on the stack. */
static Place resolve_name(Ctx *ctx, const Arg *a, int line)
{
    Program *prog = ctx->prog;
    Place p;
    RegEntry *r;
    DataEntry *d;
    BufEntry *b, *st;
    int si = 0;

    memset(&p, 0, sizeof p);
    p.reg = REG_NONE;
    p.addr.length = -1;
    p.addr.reg = REG_NONE;

    /* A decimal constant (stage 8): rounded once the type it meets is known */
    {
        int neg;
        const char *text;

        if (decimal_constant_of(prog, a, &neg, &text)) {
            p.kind = P_CONST;
            p.is_decimal = 1;
            p.negative = neg;
            p.dtext = text;
            return p;
        }
    }
    if (a->kind == A_LEN && find_text(prog, a->name) == NULL) {
        if (global_line(prog, a->name) != 0 || find_local(ctx, a->name) != NULL)
            error_at(ctx->path, line, "%s is not a text string, so it has no .len\n"
                     "Only names from the text section have a length.", a->name);
        error_at(ctx->path, line, "%s is not declared\n"
                 "Check the spelling, or add it to the text section.", a->name);
    }
    if (a->npath == 0 && constant_of(prog, a, &p.negative, &p.value)) {
        p.kind = P_CONST;
        return p;
    }

    /* a->kind is A_NAME, and it is not a const. */
    r = find_local(ctx, a->name);
    if (r == NULL && strcmp(a->name, "start") == 0)
        error_at(ctx->path, line, "start is a function, not a value\n"
                 "start is where the program begins; it is never called or used as a value.");
    if (r == NULL && find_func(prog, a->name) != NULL && find_func(prog, a->name)->is_callback)
        error_at(ctx->path, line, "%s is a callback, not a value\n"
                 "Its name is a value only where a c line takes a callback, as qsort's "
                 "compare does.", a->name);
    if (r == NULL && find_func(prog, a->name) != NULL)
        error_at(ctx->path, line, "%s is a function, not a value\n"
                 "Keep its result with mov %s(...), x, and then use x.", a->name, a->name);
    d = find_data(prog, a->name);
    b = find_buf(prog, a->name);
    st = find_stack(ctx, a->name, &si);
    if (a->negative && (r != NULL || d != NULL || b != NULL || st != NULL))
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
    if (d != NULL || b != NULL || st != NULL) {
        p.kind = P_MEM;
        p.whole = 1;
        p.name = a->name;
        if (st != NULL) {
            p.type = st->type;
            p.decl_line = st->line;
            p.addr.base = AB_STACK;
            p.addr.stack = si;
            p.is_stack = 1;
        } else {
            p.type = d != NULL ? d->type : b->type;
            p.decl_line = d != NULL ? d->line : b->line;
            p.addr.base = AB_SYM;
            p.addr.sym = a->name;
        }
        if (p.type->letter == 'a') {
            p.addr.length = p.type->count;
            p.addr.array = a->name;
        }
        return p;
    }
    if (find_text(prog, a->name) != NULL && ctx->lea_source && a->npath == 0
        && a->kind == A_NAME) {
        /* lea usage, p: the address of text, which nothing may write
         * through, so it is a reads *u8 (stage 7) */
        Type *arr = xmalloc(sizeof *arr), *byte = xmalloc(sizeof *byte);

        memset(arr, 0, sizeof *arr);
        memset(byte, 0, sizeof *byte);
        byte->letter = 'u';
        byte->bits = 8;
        arr->letter = 'a';
        arr->to = byte;
        arr->count = find_text(prog, a->name)->len + 1;
        p.kind = P_MEM;
        p.whole = 1;
        p.name = a->name;
        p.type = arr;
        p.decl_line = find_text(prog, a->name)->line;
        p.addr.base = AB_SYM;
        p.addr.sym = a->name;
        p.addr.reads = 1;
        p.is_text = 1;
        return p;
    }
    if (find_text(prog, a->name) != NULL)
        error_at(ctx->path, line, "%s is a string, and instructions work on numbers\n"
                 "%s.len is its length, and lea %s, p gives its address in a reads *u8.",
                 a->name, a->name, a->name);
    if (find_struct(prog, a->name) != NULL)
        error_at(ctx->path, line, "%s is a type, not a value\n"
                 "For its size, write sizeof(%s).", a->name, a->name);
    if (reg_lookup(a->name) != REG_NONE)
        error_at(ctx->path, line, "%s is a register, so it needs a name\n"
                 "Declare it in regs, such as: regs %s n : i64, then write n.",
                 a->name, a->name);
    error_at(ctx->path, line, "%s is not declared\n"
             "Check the spelling, or declare it in regs, data, buffers, stack or const.",
             a->name);
    return p;
}

/* What a pointer points to: memory reached through a register (AB_REG)
 * or through a pointer loaded from memory (AB_LOAD). */
static Place through_pointer(const Place *ptr)
{
    Place m;

    memset(&m, 0, sizeof m);
    m.kind = P_MEM;
    m.reg = REG_NONE;
    m.name = ptr->name;
    m.decl_line = ptr->decl_line;
    m.type = ptr->type->to;
    m.addr.length = -1;
    m.addr.reg = REG_NONE;
    m.addr.reads = ptr->type->reads;
    if (ptr->kind == P_REG) {
        m.addr.base = AB_REG;
        m.addr.reg = ptr->reg;
        m.addr.reg_name = ptr->name;
    } else {
        m.addr.base = AB_LOAD;
        m.addr.load = copy_place(ptr);
    }
    return m;
}

/* Is this name a variable: of the function, or in data or buffers? */
static int is_variable(Ctx *ctx, const char *name)
{
    int si;

    return find_local(ctx, name) != NULL || find_stack(ctx, name, &si) != NULL
        || (find_const(ctx->prog, name) == NULL && global_line(ctx->prog, name) != 0);
}

/* The first variable in a sum, or NULL. */
static const char *sum_variable(Ctx *ctx, const Expr *e)
{
    const char *v;

    if (e == NULL)
        return NULL;
    if (e->kind == E_NAME && is_variable(ctx, e->name))
        return e->name;
    v = sum_variable(ctx, e->a);
    return v != NULL ? v : sum_variable(ctx, e->b);
}

/*
 * An index.  A variable may have one constant added or taken away, as in
 * ways[k - 1] (stage 10): the constant goes in *plus, and the variable is
 * the answer.  Nothing else goes with a variable in an index.
 */
static Place resolve_index(Ctx *ctx, const Arg *a, int line, long long *plus)
{
    const Expr *e = a->kind == A_EXPR ? a->expr : NULL;
    const char *v = sum_variable(ctx, e);
    Arg name;
    Num n;

    *plus = 0;
    if (v == NULL)
        return resolve(ctx, a, line);
    if (!a->name_plus || !is_variable(ctx, e->a->name) || sum_variable(ctx, e->b) != NULL)
        error_at(ctx->path, line, "%s is a variable, and only one constant can go with it in an "
                 "index\n"
                 "Write it after the variable, added or taken away, as in buf[n + 1].  "
                 "Work out anything else first.", v);
    n = eval_expr(ctx->prog, e->b, ctx->path);
    if (n.negative || n.value > 0x3FFFFFFFULL)
        error_at(ctx->path, line, "%s is too far to add to an index\n"
                 "It can be 0 to 1073741823.", number_text(n.negative, n.value));
    *plus = e->kind == E_ADD ? (long long)n.value : -(long long)n.value;
    memset(&name, 0, sizeof name);
    name.kind = A_NAME;
    name.name = e->a->name;
    name.line = a->line;
    return resolve(ctx, &name, line);
}

/* One step along a place: .field or [index]. */
static void step(Ctx *ctx, Place *p, const Access *acc)
{
    const char *path = ctx->path;
    Type *t = p->type;

    if (p->kind == P_CONST)
        error_at(path, acc->line, "a constant has no %s\n"
                 "Only variables have fields and items.", acc->is_index ? "items" : "fields");

    /* Through a pointer: p.field and p[i] mean what it points to. */
    if (is_pointer(t)) {
        Type *to = t->to;
        int reads = t->reads;

        if (!acc->is_index && to->letter != 's')
            error_at(path, acc->line, "%s points to %s, which has no fields\n"
                     "Use %s[0] for what it points to.", p->name, type_name(to), p->name);
        *p = through_pointer(p);
        p->addr.reads = reads;
        if (acc->is_index) {
            /* p[i]: the item i places along; a pointer does not know its length */
            p->type = to;
            p->whole = 0;
            p->addr.length = -1;
            goto index_item;
        }
        t = p->type;
    } else if (p->kind == P_REG) {
        error_at(path, acc->line, "%s is %s, so it has no %s\n"
                 "Only arrays have items, structs fields, and pointers both.", p->name,
                 type_name(t), acc->is_index ? "items" : "fields");
    }

    if (!acc->is_index) {
        int i;
        StructDef *s;

        if (t->letter != 's')
            error_at(path, acc->line, "%s is %s, so it has no fields\n"
                     "Only structs have fields.", p->name, type_name(t));
        s = t->sdef;
        layout_struct(ctx->prog, s);
        for (i = 0; i < s->nfields; i++)
            if (strcmp(s->fields[i].name, acc->field) == 0)
                break;
        if (i == s->nfields)
            error_at(path, acc->line, "%s has no field named %s\n"
                     "Check the spelling in struct %s.", s->name, acc->field, s->name);
        p->addr.disp += s->fields[i].offset;
        p->type = s->fields[i].type;
        p->whole = 0;
        if (p->type->letter == 'a') {
            p->addr.length = p->type->count;
            p->addr.array = acc->field;
        } else {
            p->addr.length = -1;
        }
        return;
    }

    if (t->letter != 'a')
        error_at(path, acc->line, "%s is %s, so it has no items\n"
                 "Only arrays and pointers have items.", p->name, type_name(t));
    p->type = t->to;
    p->whole = 0;

index_item: {
        long long plus;
        Place idx = resolve_index(ctx, acc->index, acc->line, &plus);
        long long size = type_size(p->type);

        if (idx.kind == P_CONST) {
            if (p->addr.length >= 0 && (idx.negative || idx.value >= (unsigned long long)p->addr.length))
                error_at(path, acc->line, "index %s is outside %s, which has %lld items\n"
                         "The items are 0 to %lld.", number_text(idx.negative, idx.value),
                         p->addr.array, p->addr.length, p->addr.length - 1);
            if (idx.value > 0x7FFFFFFFFFFFULL)
                error_at(path, acc->line, "index %s is too far for any address\n"
                         "Check the index.", number_text(idx.negative, idx.value));
            p->addr.disp += (idx.negative ? -1 : 1) * (long long)idx.value * size;
        } else {
            if (!is_number_type(idx.type))
                error_at(path, acc->line, "%s is %s, but an index must be a whole number\n"
                         "Use an integer variable as the index.", idx.name,
                         type_name(idx.type));
            if (p->addr.index != NULL)
                error_at(path, acc->line, "this place has two variable indexes\n"
                         "Make a pointer to the first part with lea, then index that.");
            if (plus * size > 0x3FFFFFFFLL || plus * size < -0x3FFFFFFFLL)
                error_at(path, acc->line, "%s items of %lld bytes are too far for one address\n"
                         "Make a pointer nearer to it with lea first.",
                         number_text(0, (unsigned long long)(plus < 0 ? -plus : plus)), size);
            p->addr.disp += plus * size;
            p->addr.index = copy_place(&idx);
            p->addr.index_plus = plus;
            p->addr.index_length = p->addr.length;
            p->addr.index_array = p->addr.array;
            p->addr.scale = size;
            p->addr.odd = !(size == 1 || size == 2 || size == 4 || size == 8);
        }
        if (p->type->letter == 'a') {
            p->addr.length = p->type->count;
        } else {
            p->addr.length = -1;
        }
    }
}

/* A reads pointer anywhere below t's outermost pointer: t points to texts
 * (or other things) that cannot be changed. */
static int reads_inside(const Type *t)
{
    for (t = t->to; t != NULL && is_pointer(t); t = t->to)
        if (t->reads)
            return 1;
    return 0;
}

/* Would reading F as T lose a reads below the outermost pointer?  as may
 * add one, as in p as *reads *u8, but never take one away (after 1.0.1). */
static int drops_inner_reads(const Type *f, const Type *t)
{
    for (f = f->to, t = t->to; f != NULL && is_pointer(f);
         f = f->to, t = (t != NULL && is_pointer(t)) ? t->to : NULL)
        if (f->reads && !(t != NULL && is_pointer(t) && t->reads))
            return 1;
    return 0;
}

/* X as T: the same bits, read as another type of the same size. */
static void apply_as(Ctx *ctx, Place *p, Type *as, int line)
{
    const char *path = ctx->path;

    resolve_type(ctx->prog, as, 0, path);
    if (p->kind == P_CONST)
        error_at(path, line, "a constant needs no as\n"
                 "as reads a variable's bits as another type.  Write the constant itself.");
    if (is_aggregate(p->type) || is_aggregate(as))
        error_at(path, line, "as cannot read %s as %s\n"
                 "as works on numbers and pointers of the same size.", type_name(p->type),
                 type_name(as));
    if (type_size(p->type) != type_size(as))
        error_at(path, line, "%s is %lld bytes, and %s is %lld\n"
                 "as never changes the size: it only reads the same bits another way.  "
                 "To change the size, use mov or fit.", type_name(p->type),
                 type_size(p->type), type_name(as), type_size(as));
    if (is_pointer(p->type) && p->type->reads && is_pointer(as) && !as->reads)
        error_at(path, line, "as cannot drop reads: %s is a reads pointer\n"
                 "Write: as reads %s", p->name, type_name(as));
    if (is_pointer(p->type) && p->type->reads && !is_pointer(as))
        error_at(path, line, "as cannot read a reads pointer as a number\n"
                 "That would let something write through it later.");
    if (is_pointer(p->type) && reads_inside(p->type) && !is_pointer(as))
        error_at(path, line, "as cannot read %s as a number: it points to reads pointers\n"
                 "That would let something write through them later.", p->name);
    if (is_pointer(p->type) && is_pointer(as) && drops_inner_reads(p->type, as))
        error_at(path, line, "as cannot drop reads: %s points to reads pointers, and %s "
                 "does not\nKeep the reads inside, as in: as %s", p->name, type_text(as),
                 type_text(p->type));
    p->type = as;
}

/* How many scratch registers an address needs (chapter 4). */
static void count_needs(Place *p)
{
    Addr *a = &p->addr;
    int index_needs = 0;

    if (p->kind != P_MEM)
        return;
    if (a->index != NULL) {
        Place *i = a->index;

        index_needs = !(i->kind == P_REG && i->type->bits == 64 && !a->odd);
    }
    if (a->base == AB_LOAD) {
        count_needs(a->load);
        if (a->load->addr.needs > 1)
            a->needs = 3;       /* refused by the caller */
        else
            a->needs = 1 + index_needs;
    } else {
        a->needs = index_needs;
    }
}

/* lea p + n*S + K: plain bytes added to a pointer. */
static Place resolve_bytes(Ctx *ctx, const Arg *a, int line)
{
    Arg base;
    Place ptr, m;

    memset(&base, 0, sizeof base);
    base.kind = A_NAME;
    base.name = a->name;
    base.line = a->line;
    ptr = resolve_name(ctx, &base, line);
    /* lea does no arithmetic on numbers, on purpose: it never sets the
     * overflow flag, so a result too big would be wrong with nothing to
     * test, and measured, it was no faster than imul (chapter 4,
     * "Refused, with the reason"). */
    if (ptr.kind == P_CONST || (ptr.type != NULL && (ptr.type->letter == 'i'
                                                     || ptr.type->letter == 'u')))
        error_at(ctx->path, line, "%s is a number, and lea only works on addresses\n"
                 "It would hide an overflow.  Use imul%s.\n"
                 "For the address of %s, write: lea %s, p", a->name,
                 /* jo cannot follow imul of an unsigned or 8-bit number:
                  * it destroys the flags there (chapter 4) */
                 ptr.kind != P_CONST && (ptr.type->letter == 'u' || ptr.type->bits == 8) ? ""
                 : ", then jo to test for one", a->name, a->name);
    if (!is_pointer(ptr.type))
        error_at(ctx->path, line, "%s is not a pointer, so lea cannot add bytes to it\n"
                 "For the address of a variable, write: lea %s, p", a->name, a->name);
    m = through_pointer(&ptr);
    if (a->expr != NULL) {
        Num n;

        if (a->expr->kind == E_NAME && find_const(ctx->prog, a->expr->name) == NULL
            && (find_local(ctx, a->expr->name) != NULL || global_line(ctx->prog, a->expr->name)))
            error_at(ctx->path, line, "%s is a variable, so lea needs its size\n"
                     "Write: lea %s + %s*1, q", a->expr->name, a->name, a->expr->name);
        n = eval_expr(ctx->prog, a->expr, ctx->path);
        m.addr.disp = n.negative ? -(long long)n.value : (long long)n.value;
    }
    if (a->index != NULL) {
        Place idx = resolve(ctx, a->index, line);

        if (idx.kind == P_CONST) {
            m.addr.disp += (idx.negative ? -1 : 1) * (long long)idx.value * a->scale;
        } else {
            if (!is_number_type(idx.type))
                error_at(ctx->path, line, "%s is %s, but an index must be a whole number\n"
                         "Use an integer variable.", idx.name, type_name(idx.type));
            m.addr.index = copy_place(&idx);
            m.addr.index_length = -1;
            m.addr.scale = a->scale;
        }
    }
    count_needs(&m);
    return m;
}

/* A place as written, for messages: items[i].flags, p.next[2] */
static char *place_text(const Arg *a, int upto)
{
    char *text = textf("%s", a->name);
    int i;

    for (i = 0; i < upto; i++) {
        const Access *acc = &a->path[i];

        if (!acc->is_index) {
            text = textf("%s.%s", text, acc->field);
        } else if (acc->index->kind == A_NUMBER) {
            text = textf("%s[%s]", text,
                           number_text(acc->index->negative, acc->index->value));
        } else if (acc->index->kind == A_NAME) {
            text = textf("%s[%s]", text, place_text(acc->index, acc->index->npath));
        } else if (acc->index->name_plus) {
            const Expr *e = acc->index->expr;

            text = textf("%s[%s %c %s]", text, e->a->name,
                           e->kind == E_ADD ? '+' : '-',
                           e->b->kind == E_NUM ? e->b->text : e->b->name);
        } else {
            text = textf("%s[...]", text);
        }
    }
    return text;
}

/* A name in a sum must be a constant: a variable of the function is
 * caught here, where its name is known (chapter 3). */
static void sum_has_no_variables(Ctx *ctx, const Expr *e, int line)
{
    int si;

    if (e == NULL)
        return;
    if (e->kind == E_NAME && (find_local(ctx, e->name) != NULL
                              || find_stack(ctx, e->name, &si) != NULL))
        error_at(ctx->path, line, "%s is a variable, so it cannot be in a sum\n"
                 "A sum is made of numbers, constants, .len and sizeof.  To add a variable, "
                 "use add.", e->name);
    sum_has_no_variables(ctx, e->a, line);
    sum_has_no_variables(ctx, e->b, line);
}

/*
 * Find where an operand lives: a constant, a register in regs, or a place
 * in memory with its address.
 */
/* The register D's own result goes in, as the place return f(...) keeps
 * its call's result. */
static Place result_of(const Decl *d)
{
    Place p;
    char *name = xmalloc(strlen(d->name) + sizeof "the result of ");

    sprintf(name, "the result of %s", d->name);
    memset(&p, 0, sizeof p);
    p.kind = P_REG;
    p.reg = d->result_reg;
    p.type = d->result_type;
    p.name = name;
    p.decl_line = d->result_line;
    p.addr.length = -1;
    p.addr.reg = REG_NONE;
    return p;
}

static Place resolve(Ctx *ctx, const Arg *a, int line)
{
    Place p;
    int i;

    if (a->kind == A_RESULT)
        return result_of(ctx->decl);
    if (a->kind == A_BYTES)
        return resolve_bytes(ctx, a, line);
    if (a->kind == A_EXPR)
        sum_has_no_variables(ctx, a->expr, line);
    if (a->kind == A_NAME && a->npath > 0 && find_const(ctx->prog, a->name) != NULL)
        error_at(ctx->path, line, "%s is a constant, so it has no fields or items\n"
                 "Only variables have fields and items.", a->name);
    p = resolve_name(ctx, a, line);
    for (i = 0; i < a->npath; i++) {
        /* Messages name the place as far as it goes: items[i].id */
        if (i > 0)
            p.name = place_text(a, i);
        step(ctx, &p, &a->path[i]);
    }
    if (a->npath > 0 && p.kind == P_MEM)
        p.name = place_text(a, a->npath);
    if (a->as_type != NULL)
        apply_as(ctx, &p, a->as_type, line);
    count_needs(&p);
    if (p.kind == P_MEM && p.addr.needs > 2)
        error_at(ctx->path, line, "reaching this place needs more than two scratch registers\n"
                 "Load the pointer into a register of its own first.");
    return p;
}

/* "300 does not fit in small, which is u8" with the type's range. */
static void constant_too_big(Ctx *ctx, int line, const Place *c, const Place *v,
                             const char *extra)
{
    char low[64], high[64];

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

/* shl, shr and sar, and the rotates rol and ror (after 1.0.1), which
 * follow the same rules for the count */
static int is_shift(const Stmt *s)
{
    return is_op(s, "shl") || is_op(s, "shr") || is_op(s, "sar")
        || is_op(s, "rol") || is_op(s, "ror");
}

/* Which numbers an instruction is only for: 'i' signed, 'u' unsigned, or 0. */
static int only_for(const char *op)
{
    if (strcmp(op, "sar") == 0 || strcmp(op, "idiv") == 0)
        return 'i';
    if (strcmp(op, "shr") == 0 || strcmp(op, "div") == 0)
        return 'u';
    return 0;
}

/* What a pointer may do: these, and lea, which makes one (chapter 3). */
static int takes_pointers(const char *op)
{
    return strcmp(op, "mov") == 0 || strcmp(op, "cmp") == 0 || strcmp(op, "add") == 0
        || strcmp(op, "sub") == 0;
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
    if (is_op(s, "lea"))
        return b->kind == P_MEM;                /* lea cannot store in memory */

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

/* ---- why a line takes r11, for the message that it is not in changes ---- */

/* The words here and their order are the same in self/check. */

/* An address that needs a scratch register; NULL when it needs none. */
static const char *why_address(const Place *p)
{
    const Place *index;

    if (p->kind != P_MEM || p->addr.needs == 0)
        return NULL;
    if (p->addr.base == AB_LOAD)
        return "A pointer read from memory on the way";
    index = p->addr.index;
    if (index->kind == P_MEM)
        return "An index in memory";
    if (index->type->bits < 64)
        return "An index below 64 bits";
    return textf("An index of items of %lld bytes", p->addr.scale);
}

/* The line's own work, by the first of its reasons */
static const char *why_own_work(const Stmt *s)
{
    const Place *a = &s->places[0], *b = &s->places[1];
    int in_memory = a->kind == P_MEM && b->kind == P_MEM;

    if (is_op(s, "lea"))
        return "lea into memory";
    if (is_op(s, "fit"))
        return "fit";
    if (is_op(s, "cvtsi2sd") || is_op(s, "cvtsi2ss"))
        return textf("%s of %s", s->op, a->kind == P_CONST ? "a constant"
                     : a->type->letter == 'u' ? "an unsigned value" : "a value below 32 bits");
    if (is_op(s, "mov")) {
        if (a->kind == P_CONST)
            return a->is_decimal ? "mov of a decimal constant into memory"
                                 : "mov of a constant over 32 bits into memory";
        return a->type->bits != b->type->bits ? "mov of a smaller value into larger memory"
                                              : "mov from memory to memory";
    }
    if (is_op(s, "imul") && b->kind == P_MEM)
        return "imul with its answer in memory";
    if (is_op(s, "imul") && b->type->bits == 8)
        return "imul of 8 bits";
    if (in_memory)
        return textf(is_op(s, "cmp") || is_op(s, "test") ? "%s of two places in memory"
                                                         : "%s from memory to memory", s->op);
    return textf(a->kind == P_CONST ? "%s with a constant over 32 bits" : "%s of two sizes", s->op);
}

static const char *why_division(const Stmt *s)
{
    const Place *divisor = &s->places[0];
    const char *why;
    int i;

    if (s->divisor_scratch)
        return textf("%s by %s", s->op, divisor->kind == P_CONST ? "a constant"
                     : divisor->type->bits < s->div_bits ? "a value of a smaller size"
                     : divisor->kind == P_REG ? "a value in rax or rdx"
                     : "a value reached through rax or rdx");
    for (i = 0; i < 2; i++)
        if ((why = why_address(&s->places[i])) != NULL)
            return why;
    for (i = 0; i < 2; i++)
        if (s->has_answer[i] && s->answers[i].kind == P_MEM
            && s->answers[i].type->bits != s->answer_type[i]->bits)
            return textf("%s with an answer widened into memory", s->op);
    for (i = 0; i < 2; i++)
        if (s->has_answer[i] && (why = why_address(&s->answers[i])) != NULL)
            return why;
    return NULL;
}

/* What of the line S borrows r11: "fit", or "An index in memory" */
const char *why_r11(const Stmt *s)
{
    const char *why = NULL;
    int i;

    if (s->kind == S_CALL)
        return s->nown ? "Keeping a result in larger memory" : why_address(&s->dest_place);
    if (s->kind == S_RETURN)
        return why_address(&s->dest_place);
    if (s->is_div)
        return why_division(s);
    if (s->nown)
        return why_own_work(s);
    for (i = 0; i < s->nops && why == NULL; i++)
        why = why_address(&s->places[i]);
    return why;
}

/* The same for one test of an if */
const char *why_test_r11(const Cond *c)
{
    const Place *l = &c->pleft, *r = &c->pright;
    const Place *k = l->kind == P_CONST ? l : r->kind == P_CONST ? r : NULL;
    const char *why;

    if (!c->is_decimal) {
        if (k != NULL && (k == l ? r : l)->type->bits == 64 && !fits_imm32(k->negative, k->value))
            return "A test with a constant over 32 bits";
        if (k == NULL && l->type->bits != r->type->bits)
            return "A test of two sizes";
        if (k == NULL && l->kind == P_MEM && r->kind == P_MEM)
            return "A test of two places in memory";
    }
    why = why_address(l);
    return why != NULL ? why : why_address(r);
}

/* The first test of an if that borrows r11, or NULL */
const Cond *first_borrower(const Cond *c)
{
    const Cond *found = NULL;
    int i;

    if (c->kind == C_TEST)
        return c->takes_r11 ? c : NULL;
    for (i = 0; i < c->nkids && found == NULL; i++)
        found = first_borrower(c->kids[i]);
    return found;
}

/* What to do about NAME, which is in the scratch register.  INSTEAD: what to
 * write where there is no via, or NULL where the line can have one. */
static const char *keep_elsewhere(const char *name, const char *instead)
{
    if (instead == NULL)
        return textf("Name another scratch register with via, or keep %s in another register.",
                     name);
    return textf("Keep %s in another register, or %s, which can name another scratch register "
                 "with via.", name, instead);
}

/*
 * A scratch register must be one the line does not use as an operand:
 * the scratch work would destroy the operand before it is read.
 */
static void scratch_clash(Ctx *ctx, int line, Reg scratch, const Place *p, const char *what,
                          const char *instead)
{
    if (scratch == REG_NONE)
        return;
    if (p->kind == P_MEM) {
        /* The registers an address reads: its pointer and its index. */
        if (p->addr.base == AB_REG && p->addr.reg == scratch)
            error_at(ctx->path, line, "%s needs %s as its scratch register, but the pointer "
                     "%s is in %s\n%s",
                     what, reg_names[scratch], p->addr.reg_name, reg_names[scratch],
                     keep_elsewhere(p->addr.reg_name, instead));
        if (p->addr.index != NULL)
            scratch_clash(ctx, line, scratch, p->addr.index, what, instead);
        if (p->addr.base == AB_LOAD)
            scratch_clash(ctx, line, scratch, p->addr.load, what, instead);
        return;
    }
    if (p->kind != P_REG || p->reg != scratch)
        return;
    error_at(ctx->path, line, "%s needs %s as its scratch register, but %s is in %s\n%s",
             what, reg_names[scratch], p->name, reg_names[scratch],
             keep_elsewhere(p->name, instead));
}

/* Does any register this place reads equal r? */
static int place_uses_reg(const Place *p, Reg r)
{
    if (p->kind == P_REG)
        return p->reg == r;
    if (p->kind != P_MEM)
        return 0;
    if (p->addr.base == AB_REG && p->addr.reg == r)
        return 1;
    if (p->addr.index != NULL && place_uses_reg(p->addr.index, r))
        return 1;
    return p->addr.base == AB_LOAD && place_uses_reg(p->addr.load, r);
}

/* lea PLACE, p  and  lea p + n*S + K, q (chapter 4) */
static void check_lea(Ctx *ctx, Stmt *s)
{
    Place *a = &s->places[0], *b = &s->places[1];
    Type *want;

    if (a->kind == P_CONST)
        error_at(ctx->path, s->line, "lea needs a place, not a constant\n"
                 "Write it as: lea buf, at");
    if (a->kind == P_REG)
        error_at(ctx->path, s->line, "%s is in a register, so it has no address\n"
                 "lea takes a place in memory: a variable, an item or a field.", a->name);
    if (b->kind == P_CONST || !is_pointer(b->type))
        error_at(ctx->path, s->line, "the address goes into a pointer, and %s is %s\n"
                 "Declare %s as a pointer, such as %s.%s", b->kind == P_CONST ? "a constant"
                 : b->name, b->kind == P_CONST ? "a number" : type_name(b->type),
                 b->kind == P_CONST ? "it" : b->name, pointer_to(a->type),
                 b->kind == P_CONST ? "" : array_note(b->type));

    /* The address of an array is a pointer to its first item. */
    want = xmalloc(sizeof *want);
    memset(want, 0, sizeof *want);
    want->letter = '*';
    want->bits = 64;
    want->to = a->type->letter == 'a' ? a->type->to : a->type;
    want->reads = a->addr.reads;
    if (!holds(want, b->type)) {
        if (is_pointer(want->to) && want->to->reads && is_pointer(b->type->to)
            && !b->type->to->reads)
            error_at(ctx->path, s->line, "%s holds reads pointers, so its address is %s, "
                     "and %s is %s\nDeclare %s as %s, so nothing can change what they point "
                     "to through it.", a->name, type_text(want), b->name, type_text(b->type),
                     b->name, type_text(want));
        if (a->is_text && !b->type->reads)
            error_at(ctx->path, s->line, "%s is text, which nothing may change, so its "
                     "address goes into a reads pointer, and %s is not one\n"
                     "Declare %s as reads %s.", a->name, b->name, b->name, type_name(b->type));
        if (want->reads && !b->type->reads)
            error_at(ctx->path, s->line, "this address is reached through a reads pointer, "
                     "but %s is not one\n"
                     "Declare %s as reads %s.", b->name, b->name, type_name(b->type));
        error_at(ctx->path, s->line, "this address is %s, which does not fit in %s (%s)\n"
                 "Declare %s as %s, or use as to read it as another pointer type.",
                 type_name(want), b->name, type_name(b->type), b->name, type_name(want));
    }
    if (b->kind == P_MEM && b->addr.reads)
        error_at(ctx->path, s->line, "%s is reached through a reads pointer, so nothing can "
                 "be written there\nPut the address in a register.", b->name);
}

/* What a pointer may do: mov, cmp, add, sub and lea (chapter 3). */
static void check_pointer_op(Ctx *ctx, Stmt *s)
{
    Place *a = &s->places[0], *b = &s->places[1];
    const char *op = s->op;
    int line = s->line;

    if (!takes_pointers(op))
        error_at(ctx->path, line, "%s does not work on pointers\n"
                 "A pointer can be moved, compared, stepped with add and sub, or made with "
                 "lea.", op);
    if (is_op(s, "cmp")) {
        if (a->kind == P_CONST) {
            if (!fits(a->negative, a->value, b->type))
                error_at(ctx->path, line, "a pointer can only be compared with 0, or with "
                         "another pointer\nWrite: cmp 0, %s", b->name);
            return;
        }
        if (!is_pointer(a->type) || !is_pointer(b->type) || !same_type(a->type->to, b->type->to))
            error_at(ctx->path, line, "%s (%s) and %s (%s) cannot be compared\n"
                     "A pointer can only be compared with 0, or with another pointer to the "
                     "same type.", a->name, type_name(a->type), b->name, type_name(b->type));
        return;
    }
    if (b->kind == P_CONST)
        error_at(ctx->path, line, "the second operand of %s must be a variable\n"
                 "The answer goes there, so it cannot be a constant.", op);
    if (is_op(s, "add") || is_op(s, "sub")) {
        long long size;

        if (!is_pointer(b->type))
            error_at(ctx->path, line, "%s is a pointer, and %s is %s\n"
                     "A pointer can be added to a pointer, not to a number.",
                     a->name, b->name, type_name(b->type));
        if (a->kind != P_CONST && is_pointer(a->type))
            error_at(ctx->path, line, "%s one pointer %s another is refused for now\n"
                     "Keep a count in a number instead.", is_op(s, "add") ? "adding" : "taking",
                     is_op(s, "add") ? "to" : "from");
        size = type_size(b->type->to);
        if (a->kind == P_CONST && size > 0 && a->value % (unsigned long long)size != 0)
            warning_at(ctx->path, line, "%s steps %s by %s bytes, but it points to %s, which "
                       "is %lld bytes\n"
                       "add on a pointer adds bytes.  If you meant items, write %s * "
                       "sizeof(%s).", op, b->name, number_text(a->negative, a->value),
                       type_name(b->type->to), size, number_text(0, a->value),
                       type_name(b->type->to));
        return;
    }
    /* mov */
    if (a->kind == P_CONST) {
        if (!fits(a->negative, a->value, b->type))
            error_at(ctx->path, line, "a pointer takes only the constant 0\n"
                     "For an address, use lea.");
        return;
    }
    if (!holds(a->type, b->type)) {
        if (is_pointer(a->type) && is_pointer(b->type) && a->type->reads && !b->type->reads)
            error_at(ctx->path, line, "%s is a reads pointer, and %s is not\n"
                     "Copying it would let something write through it.  Declare %s as %s.",
                     a->name, b->name, b->name, type_name(a->type));
        if (is_pointer(a->type) && is_pointer(b->type) && reads_inside(a->type)
            && drops_inner_reads(a->type, b->type))
            error_at(ctx->path, line, "%s points to reads pointers, and %s does not\n"
                     "Copying it would let something change what they point to.  Declare %s "
                     "as %s.", a->name, b->name, b->name, type_text(a->type));
        error_at(ctx->path, line, "%s (%s) does not fit in %s (%s)\n"
                 "Use as to read it as another type of the same size.", a->name,
                 type_name(a->type), b->name, type_name(b->type));
    }
}

static void check_op_types(Ctx *ctx, Stmt *s)
{
    const char *op = s->op;
    Place *a = &s->places[0], *b = &s->places[1];
    int line = s->line, i;

    if (is_op(s, "lea")) {
        check_lea(ctx, s);
        return;
    }
    for (i = 0; i < s->nops; i++)
        if (s->places[i].kind != P_CONST && is_aggregate(s->places[i].type))
            error_at(ctx->path, line, "%s is %s, which cannot be used whole\n"
                     "Work on its fields or items, one at a time.", s->places[i].name,
                     type_name(s->places[i].type));
    /* Nothing is written through a reads pointer (chapter 5). */
    {
        const Place *dst = &s->places[s->nops - 1];

        if (!(is_op(s, "cmp") || is_op(s, "test")) && dst->kind == P_MEM && dst->addr.reads) {
            /* The reads pointer: in a register, or loaded from memory. */
            const char *ptr = dst->addr.base == AB_REG ? dst->addr.reg_name
                              : dst->addr.base == AB_LOAD ? dst->addr.load->name : dst->name;

            error_at(ctx->path, line, "%s is a reads pointer, so nothing can be written "
                     "through it\nOnly read through %s, or declare it without reads.",
                     ptr, ptr);
        }
    }

    if (s->nops == 1) {
        if (a->kind == P_CONST)
            error_at(ctx->path, line, "%s needs a variable, not a constant\n"
                     "Write it as: %s x", op, op);
        if (is_pointer(a->type))
            error_at(ctx->path, line, "%s does not work on pointers\n"
                     "Step a pointer with add or sub.", op);
        return;
    }
    if ((a->kind != P_CONST && is_pointer(a->type)) || (b->kind != P_CONST && is_pointer(b->type))) {
        check_pointer_op(ctx, s);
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
        if (only_for(op) == 'u' && is_signed(b->type))
            error_at(ctx->path, line, "shr is for unsigned values, and %s is %s\n"
                     "Use sar, which keeps the sign.", b->name, type_name(b->type));
        if (only_for(op) == 'i' && !is_signed(b->type))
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
                     "To read the same bits as another type, use as.  "
                     "Use fit to check the value.",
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

/* Are two places the same place?  Registers by register, memory by its
 * address: where it starts, the bytes added, and the variable index with the
 * size it counts.  So cells[2 + 1] is cells[3], however they are written.  Two
 * pointers may still hold one address: that is not known here. */
static int same_place(const Place *a, const Place *b)
{
    const Addr *x = &a->addr, *y = &b->addr;

    if (a->kind != b->kind || a->kind == P_CONST)
        return 0;
    if (a->kind == P_REG)
        return a->reg == b->reg;
    if (x->base != y->base || x->disp != y->disp)
        return 0;
    if ((x->base == AB_SYM && strcmp(x->sym, y->sym) != 0)
        || (x->base == AB_REG && x->reg != y->reg)
        || (x->base == AB_STACK && x->stack != y->stack)
        || (x->base == AB_LOAD && !same_place(x->load, y->load)))
        return 0;
    if (x->index == NULL || y->index == NULL)
        return x->index == y->index;
    return x->scale == y->scale && same_place(x->index, y->index);
}

static int place_is_decimal(const Place *p);
static void whole_only(Ctx *ctx, int line, const char *op, const Place *d);
static void only_moves(Ctx *ctx, int line, const Place *p);

/*
 * div and idiv (chapter 4): idiv 5, total -> answer, left_over.  The
 * number divided goes into rax and is extended into rdx; the divisor
 * stays where it is, or goes into the scratch register first.  The
 * quotient comes back in rax and the remainder in rdx.
 */
static void check_div(Ctx *ctx, Stmt *s)
{
    const char *op = s->op, *path = ctx->path;
    Place *a = &s->places[0], *b = &s->places[1];
    int line = s->line, signed_op = only_for(op) == 'i', i, n_before, n_after = 0, n;
    const Type *ta, *tb;

    for (i = 0; i < 2; i++) {
        only_moves(ctx, line, &s->places[i]);
        if (place_is_decimal(&s->places[i]))
            whole_only(ctx, line, op, &s->places[i]);
    }
    for (i = 0; i < 2; i++) {
        const Place *p = &s->places[i];

        if (p->kind != P_CONST && (is_aggregate(p->type) || is_pointer(p->type)))
            error_at(path, line, "%s is %s, but %s works on whole numbers\n"
                     "Divide a number: a field or an item, or a pointer read as a number "
                     "with as.", p->name, type_name(p->type), op);
    }
    if (a->kind == P_CONST && b->kind == P_CONST)
        error_at(path, line, "%s has two constants\n"
                 "Work the answer out yourself, or as a constant sum.", op);

    /* A constant takes the type of the other value. */
    ta = a->kind == P_CONST ? b->type : a->type;
    tb = b->kind == P_CONST ? a->type : b->type;
    if (is_signed(ta) != is_signed(tb))
        error_at(path, line, "%s and %s cannot be divided: one is signed and the other "
                 "not\n%s\nBoth must be signed, or both unsigned.  Use fit or as to "
                 "make them match.", a->name, b->name, two_declarations(ctx, a, b, line));
    if (signed_op && !is_signed(ta))
        error_at(path, line, "idiv is for signed values, and %s is %s\n"
                 "Use div.", a->kind == P_CONST ? b->name : a->name, type_name(ta));
    if (!signed_op && is_signed(ta))
        error_at(path, line, "div is for unsigned values, and %s is %s\n"
                 "Use idiv.", a->kind == P_CONST ? b->name : a->name, type_name(ta));
    if (a->kind == P_CONST) {
        if (a->value == 0)
            error_at(path, line, "dividing by 0\n"
                     "There is no answer.  Check the constant.");
        if (!fits(a->negative, a->value, ta))
            constant_too_big(ctx, line, a, b, "");
    }
    if (b->kind == P_CONST && !fits(b->negative, b->value, tb))
        constant_too_big(ctx, line, b, a, "");

    /* The size it is done in, and the types of the answers: the quotient
     * has the type of the number divided, the remainder the smaller of
     * the two (it fits in both). */
    s->div_bits = ta->bits > tb->bits ? ta->bits : tb->bits;
    if (s->div_bits < 32)
        s->div_bits = 32;
    s->answer_type[0] = (Type *)tb;
    s->answer_type[1] = (Type *)(ta->bits < tb->bits ? ta : tb);

    /* The divisor goes into a scratch register when it is a constant,
     * smaller than the division, in rax or rdx, or reached through them. */
    s->divisor_scratch = a->kind == P_CONST || a->type->bits < s->div_bits
                         || place_uses_reg(a, RAX) || place_uses_reg(a, RDX);
    if (s->via == RAX || s->via == RDX)
        error_at(path, line, "via %s is a register the division uses\n"
                 "Name another register: %s uses rax and rdx.", reg_names[s->via], op);

    /* The answers. */
    for (i = 0; i < 2; i++) {
        Place *d = &s->answers[i];
        const char *what = i == 0 ? "the quotient" : "the remainder";
        Type *t = s->answer_type[i];

        if (!s->has_answer[i])
            continue;
        *d = resolve(ctx, &s->answer[i], line);
        only_moves(ctx, line, d);
        if (d->kind == P_CONST)
            error_at(path, line, "%s must go into a variable, not a constant\n"
                     "Write it as: %s 5, total -> answer, left_over", what, op);
        if (is_aggregate(d->type))
            error_at(path, line, "%s is %s, which cannot hold %s\n"
                     "Keep it in a field or an item.", d->name, type_name(d->type), what);
        if (d->kind == P_MEM && d->addr.reads)
            error_at(path, line, "%s is reached through a reads pointer, so nothing can be "
                     "written there\nKeep %s somewhere else.", d->name, what);
        if (!holds(t, d->type))
            error_at(path, line, "%s (%s) does not fit in %s (%s)\n"
                     "The quotient has the type of the number divided, and the remainder "
                     "the smaller of the two types.  Widen %s, or keep it in %s %s and use "
                     "fit.", what, type_name(t), d->name, type_name(d->type), d->name,
                     t->letter == 'i' ? "an" : "a", type_name(t));
        if (d->kind == P_MEM && (place_uses_reg(d, RAX) || place_uses_reg(d, RDX)))
            error_at(path, line, "the address of %s uses %s, which the division destroys\n"
                     "Keep the pointer or index in another register.", d->name,
                     place_uses_reg(d, RAX) ? "rax" : "rdx");
        if (d->kind == P_MEM) {
            int after = d->addr.needs + (d->type->bits != t->bits);

            if (after > n_after)
                n_after = after;
        }
    }
    if (s->has_answer[0] && s->has_answer[1] && same_place(&s->answers[0], &s->answers[1]))
        error_at(path, line, "the quotient and the remainder both go into %s\n"
                 "Give each answer its own place, or write _ for the one you do not "
                 "want.", s->answers[0].name);

    /* Scratch registers: the divisor's own (the line's own work), then
     * the addresses of the divisor and the number divided; after the
     * division, an answer stored in memory may need them again. */
    s->nown = s->divisor_scratch;
    n_before = s->nown + (a->kind == P_MEM ? a->addr.needs : 0)
               + (b->kind == P_MEM ? b->addr.needs : 0);
    n = n_before > n_after ? n_before : n_after;
    if (n > 2)
        error_at(path, line, "this line needs %d scratch registers\n"
                 "There can be two: r11 and one named with via.  Put a value in a register "
                 "first.", n);
    s->nscratch = n;
    s->scratch[0] = s->scratch[1] = REG_NONE;
    s->xscratch = REG_NONE;
    if (s->via != REG_NONE) {
        if (s->via == RSP || s->via == R11)
            error_at(path, line, "via %s is not allowed here\n"
                     "Name another register.", reg_names[s->via]);
        if (n == 0)
            error_at(path, line, "this line needs no scratch register\n"
                     "Remove via %s.", reg_names[s->via]);
        for (i = 0; i < 2; i++)
            if (place_uses_reg(&s->places[i], s->via)
                || (s->has_answer[i] && place_uses_reg(&s->answers[i], s->via)
                    && s->answers[i].kind == P_MEM))
                error_at(path, line, "via %s is a register this line reads\n"
                         "The scratch register must be one this line does not use.",
                         reg_names[s->via]);
        if (n == 1) {
            s->scratch[0] = s->via;
        } else {
            s->scratch[0] = R11;
            s->scratch[1] = s->via;
        }
    } else if (n == 2) {
        error_at(path, line, "this line needs two scratch registers\n"
                 "Name the second with via, as in: %s d, total -> q via rcx", op);
    } else if (n == 1) {
        s->scratch[0] = R11;
    }
    for (i = 0; i < 2; i++) {
        if (s->scratch[0] == R11 || s->scratch[1] == R11) {
            scratch_clash(ctx, line, R11, &s->places[i], "this line", NULL);
            if (s->has_answer[i] && s->answers[i].kind == P_MEM)
                scratch_clash(ctx, line, R11, &s->answers[i], "this line", NULL);
        }
    }
}

static int check_decimal_op(Ctx *ctx, Stmt *s);
static void assign_scratch(Ctx *ctx, Stmt *s, int own);

static void check_op(Ctx *ctx, Stmt *s)
{
    int i;

    if (s->is_div) {
        for (i = 0; i < s->nops; i++)
            s->places[i] = resolve(ctx, &s->ops[i], s->line);
        check_div(ctx, s);
        return;
    }
    for (i = 0; i < s->nops; i++) {
        ctx->lea_source = i == 0 && is_op(s, "lea");
        s->places[i] = resolve(ctx, &s->ops[i], s->line);
        ctx->lea_source = 0;
    }
    if (check_decimal_op(ctx, s))
        return;
    check_op_types(ctx, s);
    assign_scratch(ctx, s, scratch_needed(s));
}

/*
 * Which scratch registers a line gets: r11, or the via register (chapter
 * 4).  Addresses take theirs first, then the line's own work, which
 * needs OWN.
 */
static void assign_scratch(Ctx *ctx, Stmt *s, int own)
{
    int i, n;

    n = own;
    s->nown = n;
    for (i = 0; i < s->nops; i++)
        if (s->places[i].kind == P_MEM)
            n += s->places[i].addr.needs;
    if (n > 2)
        error_at(ctx->path, s->line, "this line needs %d scratch registers\n"
                 "There can be two: r11 and one named with via.  Put one of the values in a "
                 "register first.", n);
    s->nscratch = n;
    s->scratch[0] = s->scratch[1] = REG_NONE;
    if (s->via != REG_NONE) {
        if (s->via == RSP)
            error_at(ctx->path, s->line, "via rsp is not allowed\n"
                     "rsp holds the stack pointer.  Name another register.");
        if (s->via == R11)
            error_at(ctx->path, s->line, "via r11 is not needed\n"
                     "r11 is already the scratch register.  Remove via, or name another one.");
        /* A shift by a variable writes its count into cl after the
         * address is made, so rcx cannot carry the address (as rax and
         * rdx cannot for a division).  Also when the count is already in
         * rcx: the via register would overwrite the count. */
        if (s->via == RCX && is_shift(s) && s->places[0].kind != P_CONST)
            error_at(ctx->path, s->line, "via rcx is the register the count goes through\n"
                     "Name another register: %s by a variable puts its count in cl.", s->op);
        if (n == 0)
            error_at(ctx->path, s->line, "this line needs no scratch register\n"
                     "Remove via %s.", reg_names[s->via]);
        for (i = 0; i < s->nops; i++) {
            if (s->places[i].kind == P_REG && s->places[i].reg == s->via)
                error_at(ctx->path, s->line, "via %s is the register of %s\n"
                         "The scratch register must be one this line does not use.",
                         reg_names[s->via], s->places[i].name);
            if (place_uses_reg(&s->places[i], s->via))
                error_at(ctx->path, s->line, "via %s is a register the address of %s reads\n"
                         "The scratch register must be one this line does not use.",
                         reg_names[s->via], s->places[i].name);
        }
        if (n == 1) {
            s->scratch[0] = s->via;
        } else {
            s->scratch[0] = R11;
            s->scratch[1] = s->via;
        }
    } else if (n == 2) {
        if (s->nown == 2)
            error_at(ctx->path, s->line, "this line needs two scratch registers\n"
                     "Both values are 8 bits and in memory, so each is extended first.  "
                     "Name the second with via, as in: %s a, b via rax", s->op);
        error_at(ctx->path, s->line, "this line needs two scratch registers\n"
                 "Its addresses and its own work each need one.  Name the second with via, "
                 "as in: %s a, b via rax", s->op);
    } else if (n == 1) {
        s->scratch[0] = R11;
    }

    /* r11 cannot be an operand of a line that uses it as scratch. */
    for (i = 0; i < s->nops; i++)
        if (s->scratch[0] == R11 || s->scratch[1] == R11)
            scratch_clash(ctx, s->line, R11, &s->places[i], "this line", NULL);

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
/* Decimals (stage 8)                                                 */
/* ------------------------------------------------------------------ */

/* The size a decimal instruction works at: 64 for ...sd, 32 for ...ss,
 * 0 for one that is not arithmetic, a square root or a compare. */
static int sse_size(const char *op)
{
    static const char *const ops[] = {
        "addsd", "subsd", "mulsd", "divsd", "sqrtsd", "ucomisd",
        "addss", "subss", "mulss", "divss", "sqrtss", "ucomiss", NULL
    };
    int i;

    for (i = 0; ops[i] != NULL; i++)
        if (strcmp(ops[i], op) == 0)
            return i < 6 ? 64 : 32;
    return 0;
}

static int is_cvt(const char *op)
{
    return strcmp(op, "cvtsi2sd") == 0 || strcmp(op, "cvtsi2ss") == 0
        || strcmp(op, "cvtss2sd") == 0 || strcmp(op, "cvtsd2ss") == 0;
}

/* The decimal an instruction reads and the one it ends in: 64, 32, or 0 for
 * none.  mov, fit and lea have rules of their own, and so 0. */
static void decimal_sizes(const char *op, int *from, int *to)
{
    *from = *to = sse_size(op);
    if (strcmp(op, "cvtsi2sd") == 0 || strcmp(op, "cvtsi2ss") == 0) {
        *to = op[7] == 'd' ? 64 : 32;
    } else if (is_cvt(op)) {
        *from = strcmp(op, "cvtss2sd") == 0 ? 32 : 64;
        *to = 96 - *from;
    }
}

/* What the checks here know of an instruction, for jp10 instructions. */
void op_types(const char *op, OpTypes *t)
{
    Stmt s;

    memset(&s, 0, sizeof s);
    s.kind = S_OP;
    s.op = (char *)op;
    t->sign = only_for(op);
    t->pointers = takes_pointers(op) || is_op(&s, "lea");
    t->shifts = is_shift(&s);
    t->converts = is_cvt(op);
    decimal_sizes(op, &t->from, &t->to);
}

static int place_is_decimal(const Place *p)
{
    return p->kind == P_CONST ? p->is_decimal : is_decimal(p->type);
}

static int in_xmm(const Place *p)
{
    return p->kind == P_REG && IS_XMM(p->reg);
}

/* A place for messages: its name, or the constant as written. */
static const char *shown(const Place *p)
{
    if (p->kind != P_CONST)
        return p->name;
    if (p->is_decimal)
        return textf("%s%s", p->negative ? "-" : "", p->dtext);
    return textf("%s", number_text(p->negative, p->value));
}

/* A decimal constant meets a type of BITS: round it now. */
static void round_constant(Ctx *ctx, Place *p, int bits, int line)
{
    p->dbits = decimal_bits(ctx->path, line, p->negative, p->dtext, bits);
    p->type = bits == 64 ? &f64_type : &f32_type;
}

/* The decimal instruction for a whole-number one, for messages. */
static const char *decimal_hint(const char *op, int bits)
{
    static char buf[200];
    const char *sfx = bits == 32 ? "ss" : "sd";

    if (strcmp(op, "add") == 0 || strcmp(op, "sub") == 0)
        snprintf(buf, sizeof buf, "For decimals, use %s%s.", op, sfx);
    else if (strcmp(op, "imul") == 0)
        snprintf(buf, sizeof buf, "For decimals, use mul%s.", sfx);
    else if (strcmp(op, "div") == 0 || strcmp(op, "idiv") == 0)
        snprintf(buf, sizeof buf, "For decimals, use div%s.", sfx);
    else if (strcmp(op, "cmp") == 0 || strcmp(op, "test") == 0)
        snprintf(buf, sizeof buf, "For decimals, use ucomi%s, then ja or jae (chapter 4).", sfx);
    else if (strcmp(op, "neg") == 0)
        snprintf(buf, sizeof buf, "To change a decimal's sign, write: mul%s -1.0, x", sfx);
    else
        snprintf(buf, sizeof buf, "Decimals take add%s, sub%s, mul%s, div%s, sqrt%s, ucomi%s, "
                 "mov and fit.", sfx, sfx, sfx, sfx, sfx, sfx);
    return xstrdup(buf);
}

/* OP is for whole numbers, and D is a decimal. */
static void whole_only(Ctx *ctx, int line, const char *op, const Place *d)
{
    error_at(ctx->path, line, "%s works on whole numbers, and %s is %s\n%s", op, shown(d),
             d->kind == P_CONST ? "a decimal" : type_name(d->type),
             decimal_hint(op, d->kind == P_CONST ? 64 : d->type->bits));
}

/* A decimal register read as bits with as: only mov moves bits. */
static void only_moves(Ctx *ctx, int line, const Place *p)
{
    if (in_xmm(p) && !is_decimal(p->type))
        error_at(ctx->path, line, "%s is in %s, which holds decimals\n"
                 "Its bits read as a whole number can only be moved: mov %s as u64, n.",
                 p->name, reg_names[p->reg], p->name);
}

/* jp10 upgrade reads the old form in the file it changes, and only there. */
static Program *upgrading;

/* fit from a whole number into a decimal.  Until 2.0 it was taken, and copied
 * the bits: 7 gave 3.5e-323.  jp10 upgrade cannot know what was meant, so it
 * says so for every such line of its file. */
static int fits_to_judge;

static void fit_into_decimal(Ctx *ctx, int line, const Place *a, const Place *b)
{
    void (*say)(const char *, int, const char *, ...) = error_at;
    const char *use = b->type->bits == 64 ? "cvtsi2sd" : "cvtsi2ss";

    if (ctx->prog == upgrading) {
        fits_to_judge++;
        say = error_goes_on;
    }
    if (a->type->letter == 'u' && a->type->bits == 64)
        say(ctx->path, line, "fit gives a whole number, and %s is %s\n"
            "A u64 cannot be turned into a decimal directly.  If the value fits an i64, "
            "fit it into one first, then use %s.", b->name, type_name(b->type), use);
    else
        say(ctx->path, line, "fit gives a whole number, and %s is %s\n"
            "To turn a whole number into a decimal, use %s.", b->name, type_name(b->type), use);
}

/*
 * An instruction that works on decimals, or one given a decimal (stage
 * 8).  Returns 0 if neither, so the whole-number checks go on.
 */
static int check_decimal_op(Ctx *ctx, Stmt *s)
{
    Place *a = &s->places[0], *b = &s->places[s->nops - 1];
    const char *op = s->op, *path = ctx->path;
    int line = s->line, size = sse_size(op), i, xs = 0, gs = 0, any = 0;

    if (is_op(s, "lea"))
        return 0;                       /* the address of a decimal is a pointer */
    for (i = 0; i < s->nops; i++)
        if (place_is_decimal(&s->places[i]) || in_xmm(&s->places[i]))
            any = 1;
    if (size == 0 && !is_cvt(op) && !any)
        return 0;

    if (!is_op(s, "mov"))
        for (i = 0; i < s->nops; i++)
            only_moves(ctx, line, &s->places[i]);

    /* A whole-number instruction given a decimal */
    if (size == 0 && !is_cvt(op) && !is_op(s, "mov") && !is_op(s, "fit")) {
        whole_only(ctx, line, op, place_is_decimal(a) ? a : b);
    }
    for (i = 0; i < s->nops; i++)
        if (s->places[i].kind != P_CONST && is_aggregate(s->places[i].type))
            error_at(path, line, "%s is %s, which cannot be used whole\n"
                     "Work on its fields or items, one at a time.", s->places[i].name,
                     type_name(s->places[i].type));
    if (b->kind == P_MEM && b->addr.reads && !is_op(s, "ucomisd") && !is_op(s, "ucomiss"))
        error_at(path, line, "%s is reached through a reads pointer, so nothing can be "
                 "written there\nOnly read through it.", b->name);

    /* Read as bits with as, a decimal register moves only with mov. */
    if (!is_op(s, "mov"))
        for (i = 0; i < s->nops; i++) {
            const Place *p = &s->places[i];

            if (in_xmm(p) && !is_decimal(p->type))
                error_at(path, line, "%s is in %s, which holds decimals\n"
                         "Its bits read as a whole number can only be moved: mov %s as u64, n.",
                         p->name, reg_names[p->reg], p->name);
            if (p->kind == P_REG && !in_xmm(p) && is_decimal(p->type))
                error_at(path, line, "%s is in %s, which holds whole numbers\n"
                         "Its bits read as a decimal can only be moved: mov %s as f64, x.",
                         p->name, reg_names[p->reg], p->name);
        }

    if (is_op(s, "mov")) {
        if (a->kind == P_CONST && a->is_decimal) {
            if (!is_decimal(b->type))
                error_at(path, line, "%s is a decimal, and %s is %s\n"
                         "To turn a decimal into a whole number, use fit.", shown(a), b->name,
                         type_name(b->type));
            round_constant(ctx, a, b->type->bits, line);
            gs = b->kind == P_MEM && b->type->bits == 64;   /* 64 bits go through r11 */
        } else if (a->kind == P_CONST) {
            error_at(path, line, "%s is a whole number, and %s is %s\n"
                     "Write a decimal, such as %s.0.", shown(a), b->name, type_name(b->type),
                     shown(a));
        } else {
            int ad = is_decimal(a->type), bd = is_decimal(b->type);

            if (ad != bd)
                error_at(path, line, "%s is %s and %s is %s: one is a decimal and the other "
                         "is not\n"
                         "Whole number to decimal: cvtsi2sd.  Decimal to whole number: fit.  "
                         "The same bits read another way: as.", a->name, type_name(a->type),
                         b->name, type_name(b->type));
            /* A decimal's bits read as a whole number (f as i32): only
             * moved, at their own size. */
            if (!ad && a->type->bits != b->type->bits && in_xmm(a))
                error_at(path, line, "%s is %s and %s is %s\n"
                         "Bits in an xmm register move only at their own size.  Move them "
                         "into %s %s first, then %s it into %s.", a->name,
                         type_name(a->type), b->name, type_name(b->type),
                         a->type->letter == 'i' ? "an" : "a", type_name(a->type),
                         a->type->bits < b->type->bits ? "mov" : "fit", b->name);
            if (!ad && a->type->bits != b->type->bits)
                error_at(path, line, "%s is %s and %s is %s\n"
                         "Bits go into an xmm register only at their own size.  First %s %s "
                         "into %s %s.", a->name, type_name(a->type), b->name,
                         type_name(b->type), a->type->bits < b->type->bits ? "mov" : "fit",
                         a->name, b->type->letter == 'i' ? "an" : "a", type_name(b->type));
            if (a->type->bits != b->type->bits)
                error_at(path, line, "%s is %s and %s is %s\n"
                         "Change the size with %s.", a->name, type_name(a->type), b->name,
                         type_name(b->type), a->type->bits == 32 ? "cvtss2sd" : "cvtsd2ss");
            gs = a->kind == P_MEM && b->kind == P_MEM;  /* the bits through r11 */
        }
    } else if (is_op(s, "fit")) {
        if (a->kind == P_CONST)
            error_at(path, line, "fit needs a variable, not a constant\n"
                     "The translator already knows whether a constant fits: use mov.");
        if (!is_decimal(a->type)) {
            if (is_decimal(b->type) && !is_pointer(a->type))
                fit_into_decimal(ctx, line, a, b);
            return 0;
        }
        if (is_decimal(b->type) || is_pointer(b->type))
            error_at(path, line, "fit turns a decimal into a whole number, and %s is %s\n"
                     "To change a decimal's size, use cvtss2sd or cvtsd2ss.", b->name,
                     type_name(b->type));
        if (b->type->letter == 'u' && b->type->bits == 64)
            error_at(path, line, "fit from a decimal into a u64 is not supported\n"
                     "Use an i64, or a u32.  It waits until a program needs it.");
        gs = 1;                                 /* the whole number is made in r11 */
        xs = !in_xmm(a);                        /* the compares need it in a register */
    } else if (size != 0) {
        Type *want = size == 64 ? &f64_type : &f32_type;

        for (i = 0; i < 2; i++) {
            Place *p = &s->places[i];

            if (p->kind == P_CONST && !p->is_decimal)
                error_at(path, line, "%s is a whole number, and %s works on %s\n"
                         "Write a decimal, such as %s.0.", shown(p), op, type_name(want),
                         shown(p));
            if (p->kind != P_CONST && !(is_decimal(p->type) && p->type->bits == size))
                error_at(path, line, "%s works on %s, and %s is %s\n%s", op, type_name(want),
                         p->name, type_name(p->type),
                         is_decimal(p->type) ? (size == 64 ? "Convert it with cvtss2sd first."
                                                           : "Convert it with cvtsd2ss first.")
                         : "Turn a whole number into a decimal with cvtsi2sd first.");
        }
        if (b->kind == P_CONST)
            error_at(path, line, "a constant cannot come second in %s\n"
                     "The second is the one %s.  Write %s %s, %s%s", op,
                     strncmp(op, "ucomi", 5) == 0 ? "compared" : "written", op, shown(b),
                     shown(a), strncmp(op, "ucomi", 5) == 0
                     ? ", and turn the jump round: ja for jb, jae for jbe." : ".");
        if (a->kind == P_CONST)
            round_constant(ctx, a, size, line);
        xs = b->kind == P_MEM;                  /* worked on in a register */
    } else if (strcmp(op, "cvtsi2sd") == 0 || strcmp(op, "cvtsi2ss") == 0) {
        int from, bits;

        decimal_sizes(op, &from, &bits);

        if (a->kind == P_CONST && a->is_decimal)
            error_at(path, line, "%s turns a whole number into a decimal, and %s is a decimal\n"
                     "Use mov.", op, shown(a));
        if (a->kind != P_CONST && (is_decimal(a->type) || is_pointer(a->type)))
            error_at(path, line, "%s turns a whole number into a decimal, and %s is %s\n"
                     "%s", op, a->name, type_name(a->type),
                     is_decimal(a->type) ? "To change a decimal's size, use cvtss2sd or cvtsd2ss."
                                         : "A pointer is not a number to turn.");
        if (a->kind != P_CONST && a->type->letter == 'u' && a->type->bits == 64)
            error_at(path, line, "%s from a u64 is not supported\n"
                     "Use an i64 if the value fits one.  It waits until a program needs it.",
                     op);
        if (!(is_decimal(b->type) && b->type->bits == bits))
            error_at(path, line, "%s makes %s, and %s is %s\n"
                     "%s", op, bits == 64 ? "an f64" : "an f32", b->name, type_name(b->type),
                     bits == 64 ? "Use cvtsi2ss for an f32." : "Use cvtsi2sd for an f64.");
        /* 32 and 64-bit signed values go straight in; the others are
         * extended in r11 first, and so is a constant */
        gs = a->kind == P_CONST || !(a->type->letter == 'i' && a->type->bits >= 32);
        xs = b->kind == P_MEM;
    } else {
        /* cvtss2sd, cvtsd2ss */
        int from, to;

        decimal_sizes(op, &from, &to);

        if (a->kind == P_CONST) {
            if (!a->is_decimal)
                error_at(path, line, "%s is a whole number\nWrite a decimal, such as %s.0.",
                         shown(a), shown(a));
            round_constant(ctx, a, from, line);
        } else if (!(is_decimal(a->type) && a->type->bits == from)) {
            error_at(path, line, "%s changes an f%d into an f%d, and %s is %s\n"
                     "%s", op, from, to, a->name, type_name(a->type),
                     is_decimal(a->type) ? "It is already that size: use mov."
                                         : "Turn a whole number into a decimal with cvtsi2sd.");
        }
        if (!(is_decimal(b->type) && b->type->bits == to))
            error_at(path, line, "%s makes an f%d, and %s is %s\n"
                     "Use %s.", op, to, b->name, type_name(b->type),
                     to == 64 ? "cvtsd2ss for an f32" : "cvtss2sd for an f64");
        xs = b->kind == P_MEM;
    }

    /* The scratch registers: whole-number scratch as for any line, and
     * xmm15 (or an xmm register named with via) for decimal work. */
    {
        Reg via = s->via;

        if (via != REG_NONE && IS_XMM(via)) {
            if (!xs)
                error_at(path, line, "this line needs no scratch register for decimals\n"
                         "Remove via %s.", reg_names[via]);
            if (via == XMM15)
                error_at(path, line, "via xmm15 is not needed\n"
                         "xmm15 is already the scratch register for decimals.  Remove via, or "
                         "name another one.");
            s->xscratch = via;
            s->via = REG_NONE;
        } else if (xs) {
            s->xscratch = XMM15;
        }
        assign_scratch(ctx, s, gs);
        if (s->xscratch != REG_NONE) {
            if (via != REG_NONE && IS_XMM(via))
                s->via = via;
            for (i = 0; i < s->nops; i++)
                if (s->places[i].kind == P_REG && s->places[i].reg == s->xscratch)
                    error_at(path, line, "%s is in %s, the scratch register this line uses for "
                             "decimals\n"
                             "Name another with via, as in: %s a, b via xmm14", s->places[i].name,
                             reg_names[s->xscratch], op);
        }
    }
    return 1;
}

/* ------------------------------------------------------------------ */
/* Pass 1: if                                                         */
/* ------------------------------------------------------------------ */

static void check_stmt(Ctx *ctx, Stmt *s);

/* The call of a test, or NULL */
static Block *test_call(const Cond *c)
{
    return c->call[0] != NULL ? c->call[0] : c->call[1];
}

/* How a message writes a call: with ask in front, when it is one. */
static const char *asked(const Stmt *s)
{
    return s->is_ask ? "ask " : "";
}

/* What comes before a call that keeps nothing.  Of what never returns, exit
 * is written with call in every program. */
static const char *call_word(const Decl *d)
{
    return d->is_syscall && strcmp(d->name, "exit") != 0 ? "ask" : "call";
}

/* Does this call have the name of a system call, and no function's?  In 1.x
 * that was how a system call was written. */
static int is_old_call(Program *prog, const Stmt *s)
{
    return !s->is_ask && find_func(prog, s->callee) == NULL
           && find_syscall(prog, s->callee) != NULL;
}

/* A system call without ask (docs/papers/ask.md).  IN_TEST: it stands in one. */
static void refuse_old_call(Ctx *ctx, const Stmt *s, int in_test)
{
    const char *before = "", *after = "";

    if (ctx->prog == upgrading)
        return;
    if (in_test) {
        before = "if ";
    } else if (s->has_dest && s->dest.kind == A_RESULT) {
        before = "return ";
    } else if (s->has_dest) {
        before = "mov ";
        after = ", x";
    }
    error_at(ctx->path, s->line, "%s is a system call, and call is for functions\n"
             "Write: %sask %s(...)%s.  jp10 upgrade %s changes every one in this file.",
             s->callee, before, s->callee, after, ctx->path);
}

/* The call of a test: its arguments, and that it has a result.  Its place is
 * the register it comes back in. */
static Place check_test_call(Ctx *ctx, Block *b)
{
    Stmt *s = &b->stmts[0];
    const char *shown = s->callee;
    const Decl *d;
    char *name = xmalloc(strlen(shown) + sizeof "the result of ");
    Place p;

    if (is_old_call(ctx->prog, s) && strcmp(shown, "exit") != 0)
        refuse_old_call(ctx, s, 1);
    s->in_test = 1;
    check_stmt(ctx, s);
    /* print's result is that of the print_end it ends with */
    d = s->kind == S_PRINT ? s->body.stmts[s->body.n - 1].decl : s->decl;
    if (d->never_returns)
        error_at(ctx->path, s->line, "%s never returns, so it has no result to compare\n"
                 "Write: %s %s(...)", shown, call_word(d), shown);
    if (!d->has_result)
        error_at(ctx->path, s->line, "%s has no result to compare\n"
                 "Write: call %s(...)", shown, shown);
    p = result_of(d);
    sprintf(name, "the result of %s", shown);
    p.name = name;
    if (s->result_as != NULL)
        apply_as(ctx, &p, s->result_as, s->line);
    return p;
}

static void check_test(Ctx *ctx, Cond *c, int *scratch, int *xscratch)
{
    Place *l = &c->pleft, *r = &c->pright;
    const Place *v;

    if (c->kind != C_TEST) {
        int i;

        for (i = 0; i < c->nkids; i++)
            check_test(ctx, c->kids[i], scratch, xscratch);
        return;
    }

    /* The call comes first, on whichever side it stands. */
    if (c->call[0] != NULL && c->call[1] != NULL) {
        const Stmt *a = &c->call[0]->stmts[0], *b = &c->call[1]->stmts[0];

        if (is_old_call(ctx->prog, a) && strcmp(a->callee, "exit") != 0)
            refuse_old_call(ctx, a, 1);
        if (is_old_call(ctx->prog, b) && strcmp(b->callee, "exit") != 0)
            refuse_old_call(ctx, b, 1);
        error_at(ctx->path, c->line, "a test can have a call on one side only, not %s%s(...) "
                 "and %s%s(...)\n"
                 "The first result would need a hidden place to wait.  Keep it: mov %s%s(...), x",
                 asked(a), a->callee, asked(b), b->callee, asked(a), a->callee);
    }
    if (c->call[0] != NULL)
        *l = check_test_call(ctx, c->call[0]);
    if (c->call[1] != NULL)
        *r = check_test_call(ctx, c->call[1]);
    if (c->call[0] == NULL)
        *l = resolve(ctx, &c->left, c->line);
    if (c->call[1] == NULL)
        *r = resolve(ctx, &c->right, c->line);
    if (l->kind == P_CONST && r->kind == P_CONST)
        error_at(ctx->path, c->line, "this test compares two constants\n"
                 "One of them must be a variable.");

    /* Decimals (stage 8): compared as C compares them, so every relation
     * is false when one side is not a number, except != */
    if (place_is_decimal(l) || place_is_decimal(r)) {
        Place *k = l->kind == P_CONST ? l : r->kind == P_CONST ? r : NULL;
        const Place *var = k == l ? r : l;
        /* ucomisd needs one side in a register: the left for > >= = !=,
         * the right for < <= */
        const Place *reg_side = (strcmp(c->rel, "<") == 0 || strcmp(c->rel, "<=") == 0) ? r : l;

        if (!place_is_decimal(l) || !place_is_decimal(r))
            error_at(ctx->path, c->line, "%s and %s cannot be compared: one is a decimal and "
                     "the other is not\n"
                     "Turn the whole number into a decimal with cvtsi2sd first.",
                     shown(l), shown(r));
        if (k == NULL && l->type->bits != r->type->bits)
            error_at(ctx->path, c->line, "%s is %s and %s is %s\n"
                     "Compare decimals of one size: convert with cvtss2sd or cvtsd2ss.",
                     l->name, type_name(l->type), r->name, type_name(r->type));
        if (k != NULL)
            round_constant(ctx, k, var->type->bits, c->line);
        c->is_decimal = 1;
        c->bits = var->type->bits;
        c->is_signed = 0;
        if (!in_xmm(reg_side))
            *xscratch = c->takes_xmm15 = 1;
        {
            /* Both addresses are made before either value is read, and
             * r11 is all there is, as for whole numbers below. */
            int addr = (l->kind == P_MEM ? l->addr.needs : 0)
                       + (r->kind == P_MEM ? r->addr.needs : 0);

            if (addr > 1)
                error_at(ctx->path, c->line, "this test needs two scratch registers, and if has "
                         "no via\n"
                         "Its addresses need them.  Put one of the values in an xmm register "
                         "first, with mov.");
            if (addr > 0)
                *scratch = c->takes_r11 = 1;
        }
        return;
    }
    if ((l->kind != P_CONST && is_aggregate(l->type)) || (r->kind != P_CONST && is_aggregate(r->type)))
        error_at(ctx->path, c->line, "a test compares numbers and pointers\n"
                 "Compare one field or item at a time.");
    {
        /* An address that needs a scratch register, and the compare's
         * own scratch work, share r11: if has no via. */
        int addr = (l->kind == P_MEM ? l->addr.needs : 0) + (r->kind == P_MEM ? r->addr.needs : 0);
        int own;

        if (l->kind == P_CONST || r->kind == P_CONST) {
            const Place *k = l->kind == P_CONST ? l : r;

            v = l->kind == P_CONST ? r : l;
            own = v->type->bits == 64 && !fits_imm32(k->negative, k->value);
        } else {
            own = l->type->bits != r->type->bits || (l->kind == P_MEM && r->kind == P_MEM);
        }
        if (addr + own > 1)
            error_at(ctx->path, c->line, "this test needs two scratch registers, and if has "
                     "no via\n"
                     "Compare with cmp and a jump, which can name one with via, or put a "
                     "value in a register first.");
        if (addr + own > 0)
            *scratch = c->takes_r11 = 1;
    }

    if (l->kind == P_CONST || r->kind == P_CONST) {
        const Place *k = l->kind == P_CONST ? l : r;

        v = l->kind == P_CONST ? r : l;
        if (!fits(k->negative, k->value, v->type))
            constant_too_big(ctx, c->line, k, v, ", so the test would always give the same answer");
        c->is_signed = is_signed(v->type);
        c->bits = v->type->bits;
        return;
    }
    if (is_pointer(l->type) != is_pointer(r->type)
        || (is_pointer(l->type) && !same_type(l->type->to, r->type->to)))
        error_at(ctx->path, c->line, "%s (%s) and %s (%s) cannot be compared\n"
                 "A pointer can only be compared with 0, or with another pointer to the "
                 "same type.", l->name, type_name(l->type), r->name, type_name(r->type));

    if (!holds(l->type, r->type) && !holds(r->type, l->type) && test_call(c) != NULL)
        error_at(ctx->path, c->line, "%s (%s) and %s (%s) cannot be compared\n"
                 "Neither type holds every value of the other.  Keep the result with mov, "
                 "and use fit to put one into a type that holds both.",
                 l->name, type_name(l->type), r->name, type_name(r->type));
    if (!holds(l->type, r->type) && !holds(r->type, l->type))
        error_at(ctx->path, c->line, "%s and %s cannot be compared\n%s\n"
                 "Neither type holds every value of the other.  "
                 "Use fit to put one into a type that holds both.",
                 l->name, r->name, two_declarations(ctx, l, r, c->line));
    v = holds(l->type, r->type) ? r : l;    /* the larger type */
    c->is_signed = is_signed(v->type);
    c->bits = v->type->bits;
}

/* The result of a call may not be in REG, which this if needs itself. */
static void result_clash(Ctx *ctx, const Cond *c, Reg reg)
{
    const Block *b = test_call(c);
    const Place *p = c->call[0] != NULL ? &c->pleft : &c->pright;

    if (b != NULL && p->reg == reg)
        error_at(ctx->path, c->line, "this if %s %s as its scratch register, but the result "
                 "of %s is in %s\n"
                 "Keep the result in another register first: mov %s%s(...), x",
                 reg == R11 ? "needs" : "uses", reg_names[reg], b->stmts[0].callee,
                 reg_names[reg], asked(&b->stmts[0]), b->stmts[0].callee);
}

/* No test of an if that uses xmm15 may compare a value in xmm15. */
static void check_test_xclash(Ctx *ctx, Cond *c)
{
    int i;

    if (c->kind != C_TEST) {
        for (i = 0; i < c->nkids; i++)
            check_test_xclash(ctx, c->kids[i]);
        return;
    }
    result_clash(ctx, c, XMM15);
    if ((c->pleft.kind == P_REG && c->pleft.reg == XMM15)
        || (c->pright.kind == P_REG && c->pright.reg == XMM15))
        error_at(ctx->path, c->line, "this if uses xmm15 as its scratch register, and compares "
                 "a value in it\n"
                 "Keep the value in another register, or compare with ucomisd and a jump.");
}

/* No test of an if that uses r11 as scratch may read a value in r11.
 * INSTEAD: what to write in place of the test that uses it. */
static void check_test_clash(Ctx *ctx, Cond *c, const char *instead)
{
    int i;

    if (c->kind != C_TEST) {
        for (i = 0; i < c->nkids; i++)
            check_test_clash(ctx, c->kids[i], instead);
        return;
    }
    result_clash(ctx, c, R11);
    scratch_clash(ctx, c->line, R11, &c->pleft, "this if", instead);
    scratch_clash(ctx, c->line, R11, &c->pright, "this if", instead);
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
    const char *list = "";
    int i;

    for (i = 0; i < d->nparams; i++)
        list = textf("%s%s%s", list, i == 0 ? "" : i == d->nparams - 1 ? " and " : ", ",
                       d->params[i].name);
    return list;
}

static void wrong_count(Program *prog, const Stmt *s, const Decl *d)
{
    const char *path = prog->src->path;
    int i;

    for (i = 0; i < d->nparams; i++)
        if (d->params[i].length_of >= 0)
            error_at(path, s->line, "%s takes %s, but %d argument%s given\n"
                     "Give all %d, or leave out %s when %s is a string, "
                     "as in: ask %s(1, \"Hello\\n\")",
                     d->name, param_list(d), s->nargs, s->nargs == 1 ? " was" : "s were",
                     d->nparams, d->params[i].name,
                     d->params[d->params[i].length_of].name, d->name);

    if (d->nparams == 0)
        error_at(path, s->line, "%s takes no arguments, but %d %s given\n"
                 "Write it as: %s %s()", d->name, s->nargs,
                 s->nargs == 1 ? "was" : "were", call_word(d), d->name);
    error_at(path, s->line, "%s takes %d argument%s (%s), but %d %s given\n"
             "Give exactly %d.", d->name, d->nparams, d->nparams == 1 ? "" : "s",
             param_list(d), s->nargs, s->nargs == 1 ? "was" : "were", d->nparams);
}

/* "price, argument 1 of add_tax" */
static const char *param_text(const Decl *d, int i)
{
    return textf("%s, argument %d of %s", d->params[i].name, i + 1, d->name);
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

    /* A callback, for a c parameter that takes one (stage 8), or a plain 0
     * for none (stage 11): only that, not a constant's name or a sum. */
    if (pa->type->letter == 'c') {
        Decl *f = a->kind == A_NAME && a->npath == 0 && !a->negative && a->as_type == NULL
                  ? find_func(prog, a->name) : NULL;

        if (a->kind == A_NUMBER && !a->negative && a->as_type == NULL
            && strcmp(a->text, "0") == 0) {
            v->kind = V_NUMBER;
            return;
        }
        if (f == NULL)
            error_at(path, s->line, "argument %d of %s, %s, takes a callback, but %s is not "
                     "a function\n"
                     "Pass the name of a function declared with callback in front, or 0 for none.",
                     argno, callee, pa->name,
                     a->kind == A_NAME ? a->name : "the argument");
        if (!f->is_callback)
            error_at(path, s->line, "%s is not declared as a callback, so C cannot call it\n"
                     "Put callback in front of its declaration: callback %s(...)",
                     f->name, f->name);
        v->kind = V_FUNC;
        v->func = f;
        return;
    }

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
        if (!s->decl->is_syscall && !s->decl->is_c && !pa->type->reads)
            error_at(path, s->line, "argument %d of %s, %s, is not a reads pointer, but a "
                     "string was given\n"
                     "A string cannot be changed.  Declare %s as reads *u8.",
                     argno, callee, pa->name, pa->name);
        if (a->kind == A_STRING) {
            v->kind = V_INLINE;
            v->arg = a;
        } else {
            v->kind = V_TEXT;
            v->text = e;
        }
        return;
    }

    /* A number, a variable, or an array passed as a pointer to its item. */
    v->place = resolve(ctx, a, s->line);
    if (v->place.kind == P_MEM && v->place.addr.needs > 0)
        error_at(path, s->line, "argument %d of %s is reached through a scratch register\n"
                 "Put it in a variable or register of its own first.", argno, callee);
    if (v->place.kind != P_CONST && v->place.type->letter == 'a' && is_pointer(pa->type)) {
        Type want;

        memset(&want, 0, sizeof want);
        want.letter = '*';
        want.bits = 64;
        want.to = v->place.type->to;
        want.reads = v->place.addr.reads;
        if (!holds(&want, pa->type) && is_pointer(want.to) && want.to->reads
            && is_pointer(pa->type->to) && !pa->type->to->reads)
            error_at(path, s->line, "%s holds reads pointers, so it is passed as %s, and "
                     "argument %d of %s, %s, is %s\nDeclare %s as %s in %s, so nothing can "
                     "change what they point to through it.", v->place.name, type_text(&want),
                     argno, callee, pa->name, type_text(pa->type), pa->name, type_text(&want),
                     callee);
        if (!holds(&want, pa->type))
            error_at(path, s->line, "%s is %s, and argument %d of %s, %s, is %s\n"
                     "An array is passed as a pointer to its items: %s.",
                     v->place.name, type_name(v->place.type), argno, callee, pa->name,
                     type_name(pa->type), type_name(&want));
        v->kind = V_ADDRESS;
        return;
    }
    if (v->place.kind != P_CONST && is_aggregate(v->place.type))
        error_at(path, s->line, "%s is %s, which cannot be passed whole\n"
                 "Pass a pointer to it: lea %s into a pointer first.", v->place.name,
                 type_name(v->place.type), v->place.name);
    if (is_pointer(pa->type) && v->place.kind == P_CONST && !fits(v->place.negative,
                                                                  v->place.value, pa->type))
        error_at(path, s->line, "argument %d of %s, %s, is a pointer (%s), but a number was "
                 "given\n"
                 "Pass a pointer, an array or a string.  The only number a pointer takes "
                 "is 0.", argno, callee, pa->name, type_name(pa->type));
    if (is_pointer(pa->type) && v->place.kind != P_CONST && !is_pointer(v->place.type))
        error_at(path, s->line, "argument %d of %s, %s, is a pointer (%s), but %s is a number (%s)\n"
                 "Pass a pointer, an array or a string.", argno, callee, pa->name,
                 type_name(pa->type), v->place.name, type_name(v->place.type));
    if (!is_pointer(pa->type) && v->place.kind != P_CONST && is_pointer(v->place.type))
        error_at(path, s->line, "argument %d of %s, %s, is a number (%s), but %s is a "
                 "pointer (%s)\n"
                 "To pass its bits as a number, write: %s as u64", argno, callee, pa->name,
                 type_name(pa->type), v->place.name, type_name(v->place.type),
                 v->place.name);

    /* Decimals (stage 8): a decimal constant, rounded to the parameter */
    if (v->place.kind == P_CONST && (v->place.is_decimal || is_decimal(pa->type))) {
        if (!v->place.is_decimal)
            error_at(path, s->line, "%s is a whole number, and argument %d of %s, %s, is %s\n"
                     "Write a decimal, such as %s.0.", shown(&v->place), argno, callee,
                     pa->name, type_name(pa->type), shown(&v->place));
        if (!is_decimal(pa->type))
            error_at(path, s->line, "%s is a decimal, and argument %d of %s, %s, is %s\n"
                     "To turn a decimal into a whole number, use fit.", shown(&v->place),
                     argno, callee, pa->name, type_name(pa->type));
        round_constant(ctx, &v->place, pa->type->bits, s->line);
        v->kind = V_DECIMAL;
        return;
    }
    if (v->place.kind != P_CONST && is_decimal(v->place.type) != is_decimal(pa->type))
        error_at(path, s->line, "%s is %s, and argument %d of %s, %s, is %s\n"
                 "%s", v->place.name, type_name(v->place.type), argno, callee, pa->name,
                 type_name(pa->type),
                 is_decimal(v->place.type) ? "To turn a decimal into a whole number, use fit."
                 : "To turn a whole number into a decimal, use cvtsi2sd.");
    if (v->place.kind != P_CONST && is_decimal(v->place.type)
        && v->place.type->bits != pa->type->bits)
        error_at(path, s->line, "%s is %s, and argument %d of %s, %s, is %s\n"
                 "Change the size with %s.", v->place.name, type_name(v->place.type), argno,
                 callee, pa->name, type_name(pa->type),
                 v->place.type->bits == 32 ? "cvtss2sd" : "cvtsd2ss");
    if (v->place.kind == P_CONST) {
        char low[64], high[64];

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
        if (is_pointer(v->place.type) && is_pointer(pa->type) && v->place.type->reads
            && !pa->type->reads)
            error_at(path, s->line, "%s is a reads pointer, and argument %d of %s, %s, is "
                     "not\n"
                     "Passing it on would let %s write through it.", v->place.name, argno,
                     callee, pa->name, callee);
        if (is_pointer(v->place.type) || is_pointer(pa->type))
            error_at(path, s->line, "%s (%s) does not fit in %s, which is %s\n"
                     "Use as to read it as another type of the same size.", v->place.name,
                     type_name(v->place.type), param_text(s->decl, i), type_name(pa->type));
        if (v->place.type->bits == pa->type->bits)
            error_at(path, s->line, "%s (%s) does not fit in %s, which is %s\n"
                     "To read the same bits as another type, write: %s as %s.  "
                     "Use fit to check the value first.", v->place.name,
                     type_name(v->place.type), param_text(s->decl, i), type_name(pa->type),
                     v->place.name, type_name(pa->type));
        error_at(path, s->line, "%s (%s) does not fit in %s, which is %s\n"
                 "Use fit to put it into a variable of type %s first.", v->place.name,
                 type_name(v->place.type), param_text(s->decl, i), type_name(pa->type),
                 type_name(pa->type));
    }
}

/* mov f(...), place: the result must fit where it goes. */
static void check_dest(Ctx *ctx, Stmt *s)
{
    /* print's own name, for the print_end it ends with */
    const char *shown = s->shown_as != NULL ? s->shown_as : s->decl->name;

    Decl *d = s->decl;
    Place *dst = &s->dest_place;
    Place *res = &s->result_place;

    if (s->dest.kind == A_RESULT && d->never_returns)
        error_at(ctx->path, s->line, "%s never returns, so it has no result to return\n"
                 "Write: %s %s(...)", shown, call_word(d), shown);
    if (s->dest.kind == A_RESULT && !d->has_result)
        error_at(ctx->path, s->line, "%s has no result to return\n"
                 "Write: call %s(...), and then return VALUE.", shown, shown);
    if (d->never_returns)
        error_at(ctx->path, s->line, "%s never returns, so it has no result to keep\n"
                 "Write: %s %s(...)", shown, call_word(d), shown);
    if (!d->has_result)
        error_at(ctx->path, s->line, "%s has no result to keep\n"
                 "Write: call %s(...)", shown, shown);

    *dst = resolve(ctx, &s->dest, s->line);
    if (dst->kind == P_CONST)
        error_at(ctx->path, s->line, "the result of %s must go into a variable, not a constant\n"
                 "Write it as: mov %s%s(...), x", shown, asked(s), shown);

    memset(res, 0, sizeof *res);
    res->kind = P_REG;
    res->reg = d->result_reg;
    res->type = d->result_type;
    res->name = d->result_name != NULL ? d->result_name : "the result";
    res->decl_line = d->result_line != 0 ? d->result_line : d->line;
    if (s->result_as != NULL)
        apply_as(ctx, res, s->result_as, s->line);
    if (is_aggregate(dst->type))
        error_at(ctx->path, s->line, "%s is %s, which cannot hold a result\n"
                 "Keep the result in a field or an item.", dst->name, type_name(dst->type));
    if (dst->kind == P_MEM && dst->addr.reads)
        error_at(ctx->path, s->line, "%s is reached through a reads pointer, so nothing can "
                 "be written there\nKeep the result somewhere else.", dst->name);

    if (!holds(res->type, dst->type)) {
        if (is_pointer(res->type) && is_pointer(dst->type) && reads_inside(res->type)
            && drops_inner_reads(res->type, dst->type))
            error_at(ctx->path, s->line, "the result of %s is %s, which points to reads "
                     "pointers, and %s is %s\nDeclare %s as %s, so nothing can change what "
                     "they point to through it.", shown, type_text(res->type), dst->name,
                     type_text(dst->type), dst->name, type_text(res->type));
        if (is_pointer(res->type) || is_pointer(dst->type))
            error_at(ctx->path, s->line, "the result of %s (%s) does not fit in %s (%s)\n"
                     "Use as to read it as another type of the same size.", shown,
                     type_name(res->type), dst->name, type_name(dst->type));
        if (res->type->bits == dst->type->bits)
            error_at(ctx->path, s->line, "the result of %s (%s) does not fit in %s (%s)\n"
                     "To read the same bits as another type, use as.  "
                     "Use fit to check the value.", shown,
                     type_name(res->type), dst->name, type_name(dst->type));
        error_at(ctx->path, s->line, "the result of %s (%s) does not fit in %s (%s)\n"
                 "Widen %s, or keep the result in a variable of type %s and use fit.", shown,
                 type_name(res->type), dst->name, type_name(dst->type), dst->name,
                 type_name(res->type));
    }

    /* Extending the result into memory goes through r11. */
    s->nscratch = 0;
    s->scratch[0] = s->scratch[1] = REG_NONE;
    s->xscratch = REG_NONE;
    if (dst->kind == P_MEM) {
        int n = dst->addr.needs + (res->type->bits != dst->type->bits);

        s->nown = res->type->bits != dst->type->bits;
        if (n > 1)
            error_at(ctx->path, s->line, "keeping this result needs two scratch registers\n"
                     "Keep it in a register first, then move it.");
        if (n == 1) {
            /* The address must not use the result's register. */
            if (place_uses_reg(dst, res->reg))
                error_at(ctx->path, s->line, "the address of %s uses %s, where the result "
                         "comes back\nKeep the pointer or index in another register.",
                         dst->name, reg_names[res->reg]);
            s->nscratch = 1;
            s->scratch[0] = R11;
        }
    }
}

static void check_stmt(Ctx *ctx, Stmt *s);

/* ------------------------------------------------------------------ */
/* print and eprint (chapter 5)                                       */
/* ------------------------------------------------------------------ */

static Type *unsigned_type(int bits)
{
    Type *t = xmalloc(sizeof *t);

    memset(t, 0, sizeof *t);
    t->letter = 'u';
    t->bits = bits;
    return t;
}

/* Would the calls of a print destroy this value before its turn?  They
 * change rax, rcx, rdx, rsi, rdi and r8-r11. */
static int print_destroys(const Place *p)
{
    /* (xmm0 takes each decimal print shows, stage 8) */
    static const Reg changed[] = { RAX, RCX, RDX, RSI, RDI, R8, R9, R10, R11, XMM0 };
    size_t i;

    for (i = 0; i < sizeof changed / sizeof changed[0]; i++)
        if (place_uses_reg(p, changed[i]))
            return 1;
    return 0;
}

static Stmt generated(StmtKind kind, int line)
{
    Stmt g;

    memset(&g, 0, sizeof g);
    g.kind = kind;
    g.line = line;
    g.via = REG_NONE;
    g.xscratch = REG_NONE;
    return g;
}

static void append(Block *b, Stmt g)
{
    b->stmts = grow_one(b->stmts, (size_t)b->n, sizeof *b->stmts);   /* as parse.c's add_stmt */
    b->stmts[b->n++] = g;
}

static Arg name_arg(const char *name, int line)
{
    Arg a;

    memset(&a, 0, sizeof a);
    a.kind = A_NAME;
    a.name = (char *)name;
    a.line = line;
    return a;
}

static Arg number_arg(int negative, unsigned long long value, int line)
{
    Arg a;

    memset(&a, 0, sizeof a);
    a.kind = A_NUMBER;
    a.negative = negative && value != 0;
    a.value = value;
    a.line = line;
    return a;
}

/*
 * print("count: ", count, "\n") becomes print_text("count: "),
 * print_i64(count), print_text("\n") and print_end().  Every argument is
 * read before anything is destroyed: one after the first that sits in a
 * register the calls change, or is reached through one, is first copied
 * to the function's stack, like a preserve copy.  The copies and the
 * calls become the body of the statement, and are checked like any
 * others.
 */
static void check_print(Ctx *ctx, Stmt *s)
{
    Program *prog = ctx->prog;
    const char *path = ctx->path, *pre = strcmp(s->callee, "eprint") == 0 ? "eprint" : "print";
    Block copies = { NULL, 0, 0 }, calls = { NULL, 0, 0 };
    Decl *text = find_func(prog, "print_text");
    char fn[40];
    int i;

    if (text == NULL || text->lib == NULL)
        error_at(path, s->line, "%s needs the print library\n"
                 "Add a line after the program line: use print", pre);
    if (s->nargs == 0)
        error_at(path, s->line, "%s needs something to print\n"
                 "Write it as: %s(\"count: \", count, \"\\n\")", pre, pre);

    for (i = 0; i < s->nargs; i++) {
        Arg value = s->args[i];
        char format = value.format;
        const char *kind = NULL;
        Stmt call = generated(S_CALL, s->line);

        call.args = xmalloc(2 * sizeof *call.args);
        memset(call.args, 0, 2 * sizeof *call.args);
        value.format = 0;
        value.cols = NULL;
        if (value.kind == A_STRING
            || (format == 0 && value.kind == A_NAME && value.npath == 0
                && value.as_type == NULL && find_text(prog, value.name) != NULL)) {
            kind = "text";
        } else {
            Place pl = resolve(ctx, &value, s->line);

            if (format == 'p' && !place_is_decimal(&pl))
                error_at(path, s->line, "places takes a decimal, and %s is %s\n"
                         "For a whole number, use width or print it as it is.", shown(&pl),
                         pl.kind == P_CONST ? "a whole number" : type_name(pl.type));
            if (place_is_decimal(&pl) && format != 0 && format != 'p')
                error_at(path, s->line, "%s takes a whole number, and %s is a decimal\n"
                         "For a decimal, use places(x, 4), or print it as it is.",
                         format == 'c' ? "char" : format == 'w' ? "width" : "hex", shown(&pl));
            if (pl.kind == P_CONST && pl.is_decimal) {
                /* a decimal constant prints as an f64 (stage 8) */
                kind = format == 'p' ? "f64_places" : "f64";
            } else if (pl.kind == P_CONST) {
                int big = !pl.negative && pl.value > 0x7FFFFFFFFFFFFFFFULL;

                if (format == 'c') {
                    kind = "char";
                    value = number_arg(0, (pl.negative ? 0 - pl.value : pl.value) & 0xFF,
                                       s->line);
                } else if (format == 'h') {
                    kind = "hex";
                    value = number_arg(0, pl.negative ? 0 - pl.value : pl.value, s->line);
                } else if (format == 'w') {
                    kind = big ? "u64_width" : "i64_width";
                } else {
                    kind = big ? "u64" : "i64";
                }
            } else {
                const Type *t = pl.type;

                if (is_aggregate(t))
                    error_at(path, s->line, "%s is %s, which %s cannot show\n"
                             "Print its fields or items one at a time.", pl.name,
                             type_name(t), pre);
                if (is_decimal(t)) {
                    kind = t->bits == 64 ? (format == 'p' ? "f64_places" : "f64")
                                         : (format == 'p' ? "f32_places" : "f32");
                } else if (is_pointer(t)) {
                    if (format != 0)
                        error_at(path, s->line, "%s takes a number, and %s is %s\n"
                                 "For the address, write %s(%s as u64).", format == 'c'
                                 ? "char" : format == 'w' ? "width" : "hex", pl.name,
                                 type_name(t), format == 'w' ? "width" : "hex", pl.name);
                    if (!(t->to->letter == 'u' && t->to->bits == 8))
                        error_at(path, s->line, "%s is %s, and %s shows only *u8 as text\n"
                                 "For the address, write hex(%s as u64).", pl.name,
                                 type_name(t), pre, pl.name);
                    kind = "text";
                } else if (format == 'c' || format == 'h') {
                    /* The bits of the value's own size (chapter 5). */
                    kind = format == 'c' ? "char" : "hex";
                    if (is_signed(t))
                        value.as_type = unsigned_type(t->bits);
                } else if (format == 'w') {
                    kind = is_signed(t) ? "i64_width" : "u64_width";
                } else {
                    kind = is_signed(t) ? "i64" : "u64";
                }

                /* Read now, before the calls destroy it. */
                if (i > 0 && print_destroys(&pl)) {
                    FuncDef *f = ctx->func;
                    BufEntry copy;
                    Stmt mov = generated(S_OP, s->line);
                    char name[40];

                    snprintf(name, sizeof name, "print copy %d", ++f->nprint_copies);
                    memset(&copy, 0, sizeof copy);
                    copy.name = xstrdup(name);
                    copy.line = s->line;
                    copy.type = pl.type;
                    copy.hidden = 1;
                    copy.size = type_size(pl.type);
                    copy.align = type_align(pl.type);
                    f->stack_size = (f->stack_size + copy.align - 1) / copy.align * copy.align;
                    copy.offset = f->stack_size;
                    f->stack_size += copy.size;
                    f->stack = xrealloc(f->stack, (size_t)(f->nstack + 1) * sizeof *f->stack);
                    f->stack[f->nstack++] = copy;

                    mov.op = "mov";
                    mov.nops = 2;
                    mov.ops[0] = value;
                    mov.ops[0].as_type = NULL;
                    mov.ops[1] = name_arg(copy.name, s->line);
                    append(&copies, mov);
                    {
                        Type *as = value.as_type;

                        value = name_arg(copy.name, s->line);
                        value.as_type = as;
                    }
                }
            }
        }

        snprintf(fn, sizeof fn, "%s_%s", pre, kind);
        call.callee = xstrdup(fn);
        call.args[0] = value;
        call.nargs = 1;
        if (format == 'w') {
            Num n = eval_expr(prog, s->args[i].cols, path);

            if (n.negative || n.value < 1 || n.value > 64)
                error_at(path, s->line, "width takes 1 to 64 columns, not %s\n"
                         "Write it as: width(count, 8)", number_text(n.negative, n.value));
            call.args[1] = number_arg(0, n.value, s->line);
            call.nargs = 2;
        }
        if (format == 'p') {
            Num n = eval_expr(prog, s->args[i].cols, path);

            if (n.negative || n.value > 17)
                error_at(path, s->line, "places takes 0 to 17 places, not %s\n"
                         "Write it as: places(average, 4)", number_text(n.negative, n.value));
            call.args[1] = number_arg(0, n.value, s->line);
            call.nargs = 2;
        }
        append(&calls, call);
    }

    /* print_end writes the line; mov print(...), x keeps its result. */
    {
        Stmt end = generated(S_CALL, s->line);

        snprintf(fn, sizeof fn, "%s_end", pre);
        end.callee = xstrdup(fn);
        end.shown_as = pre;
        end.has_dest = s->has_dest;
        end.dest = s->dest;
        end.result_as = s->result_as;
        append(&calls, end);
    }

    s->kind = S_PRINT;
    s->body = copies;
    for (i = 0; i < calls.n; i++)
        append(&s->body, calls.stmts[i]);
    for (i = 0; i < s->body.n; i++)
        check_stmt(ctx, &s->body.stmts[i]);
}

/*
 * A call to a C function that takes ...: a copy of its c line with one
 * parameter more for each argument after the fixed ones, of the type C
 * gives it (chapter 9).  A whole-number constant is an int (i32), or an
 * i64 if it does not fit; a decimal constant is a double (f64); a string
 * is a pointer; a variable keeps its type, except that C widens i8, u8,
 * i16 and u16 to int.  An f32 is refused: C would want it as a double.
 */
static Decl *varargs_decl(Ctx *ctx, Stmt *s, Decl *d)
{
    Decl *c = xmalloc(sizeof *c);
    int i;

    if (s->nargs < d->nparams)
        error_at(ctx->path, s->line, "%s takes at least %d argument%s (%s), but %d %s given\n"
                 "Give %s first, then as many more as it needs.", d->name, d->nparams,
                 d->nparams == 1 ? "" : "s", param_list(d), s->nargs,
                 s->nargs == 1 ? "was" : "were", param_list(d));
    *c = *d;
    c->c_of = d;
    for (i = d->nparams; i < s->nargs; i++) {
        Arg *a = &s->args[i];
        Param *pa = &c->params[i];
        Type *t = NULL;

        memset(pa, 0, sizeof *pa);
        pa->name = "...";
        pa->line = s->line;
        pa->length_of = -1;
        if (is_string_arg(ctx->prog, a)) {
            t = xmalloc(sizeof *t);
            memset(t, 0, sizeof *t);
            t->letter = '*';
            t->bits = 64;
            t->reads = 1;
            t->to = unsigned_type(8);
        } else if (a->kind == A_DECIMAL) {
            t = xmalloc(sizeof *t);
            memset(t, 0, sizeof *t);
            t->letter = 'f';
            t->bits = 64;
        } else {
            Place pl = resolve(ctx, a, s->line);

            if (pl.kind == P_CONST && pl.is_decimal) {
                t = xmalloc(sizeof *t);
                memset(t, 0, sizeof *t);
                t->letter = 'f';
                t->bits = 64;
            } else if (pl.kind == P_CONST) {
                t = xmalloc(sizeof *t);
                memset(t, 0, sizeof *t);
                t->letter = 'i';
                t->bits = fits_imm32(pl.negative, pl.value) ? 32 : 64;
                if (!pl.negative && pl.value > 0x7FFFFFFFFFFFFFFFULL)
                    t->letter = 'u';
            } else if (pl.type->letter == 'a') {
                t = xmalloc(sizeof *t);
                memset(t, 0, sizeof *t);
                t->letter = '*';
                t->bits = 64;
                t->to = pl.type->to;
                t->reads = pl.addr.reads;
            } else if (pl.type->letter == 'f' && pl.type->bits == 32) {
                error_at(ctx->path, s->line, "%s is an f32, and C passes a decimal after ... "
                         "as an f64\n"
                         "Convert it first, with cvtss2sd.", pl.name);
            } else if ((pl.type->letter == 'i' || pl.type->letter == 'u')
                       && pl.type->bits < 32) {
                t = xmalloc(sizeof *t);
                memset(t, 0, sizeof *t);
                t->letter = 'i';
                t->bits = 32;
            } else {
                t = pl.type;
            }
        }
        pa->type = t;
    }
    c->nparams = s->nargs;
    c_registers(c);
    return c;
}

/*
 * Arguments C takes on the stack are stored before the registers are
 * loaded, through r11 when they are not already in a register or a
 * small constant.  So no argument may be read from r11 then.
 */
static void check_c_stack_args(Ctx *ctx, Stmt *s)
{
    const Decl *d = s->decl;
    int i, j;

    for (i = 0; i < d->nparams; i++) {
        const Value *v = &s->values[i];
        int through_r11;

        if (d->params[i].reg != REG_NONE)
            continue;
        through_r11 = !(v->kind == V_PLACE && v->place.kind == P_REG)
                      && !(v->kind == V_NUMBER && fits_imm32(v->negative, v->value));
        if (!through_r11)
            continue;
        for (j = 0; j < d->nparams; j++) {
            const Value *w = &s->values[j];

            if ((w->kind == V_PLACE || w->kind == V_ADDRESS) && place_uses_reg(&w->place, R11))
                error_at(ctx->path, s->line, "argument %d of %s is read from r11, which the "
                         "arguments C takes on the stack go through\n"
                         "Keep it in another register.", j + 1, d->name);
        }
    }
}

/*
 * Loading the arguments (chapter 5): when the loads that wait read each
 * other's registers in a circle, lower.c turns it with xchg.  xchg cannot
 * join an xmm register and a whole-number one, so such a circle carries
 * one value through r11 instead.  This follows lower.c's order exactly,
 * on the registers alone, to find out whether that happens: then r11 is
 * part of the line's contract, and it must not hold an argument or be a
 * parameter of the call.
 */
#define CARRIER (-2)                /* r11, while it carries a value */

typedef struct {
    int is_reg;                     /* a register to a register */
    int src;                        /* is_reg: the register read */
    int reads[REG_COUNT];           /* otherwise: the registers its address reads */
    int carried;                    /* it reads the carried value */
    Reg dst;
} SimMove;

static int sim_reads(const SimMove *m, int r)
{
    if (r == CARRIER)
        return m->is_reg ? m->src == CARRIER : m->carried;
    if (m->is_reg)
        return m->src == r;
    return m->reads[r];
}

static void sim_rename(SimMove *m, int from, int to, int both_ways)
{
    if (m->is_reg) {
        if (m->src == from)
            m->src = to;
        else if (both_ways && m->src == to)
            m->src = from;
        return;
    }
    if (to == CARRIER) {
        if (m->reads[from]) {
            m->reads[from] = 0;
            m->carried = 1;
        }
        return;
    }
    {
        int a = m->reads[from], b = m->reads[to];

        m->reads[from] = both_ways ? b : 0;
        m->reads[to] = a || (both_ways ? 0 : b);
    }
}

static int needs_carrier(const Decl *d, const Stmt *s)
{
    SimMove moves[MAX_PARAMS];
    int n = 0, i, j, k, turns = 0;

    for (i = 0; i < d->nparams; i++) {
        const Value *v = &s->values[i];
        SimMove m;
        int r;

        if (d->params[i].reg == REG_NONE)
            continue;
        memset(&m, 0, sizeof m);
        m.dst = d->params[i].reg;
        if (v->kind == V_PLACE && v->place.kind == P_REG) {
            if (v->place.reg == m.dst)
                continue;
            m.is_reg = 1;
            m.src = v->place.reg;
        } else if ((v->kind == V_PLACE && v->place.kind == P_MEM) || v->kind == V_ADDRESS) {
            for (r = 0; r < REG_COUNT; r++)
                m.reads[r] = place_uses_reg(&v->place, (Reg)r);
        }
        moves[n++] = m;
    }

    while (n > 0) {
        int pick = -1, found = -1, q = -1;

        for (k = 0; k < 2 && pick < 0; k++)
            for (i = 0; i < n && pick < 0; i++) {
                int read = 0;

                if ((k == 0) != moves[i].is_reg)
                    continue;
                for (j = 0; j < n; j++)
                    if (j != i && sim_reads(&moves[j], moves[i].dst))
                        read = 1;
                if (!read)
                    pick = i;
            }
        if (pick >= 0) {
            if (moves[pick].is_reg) {
                moves[pick] = moves[--n];
            } else {
                memmove(&moves[pick], &moves[pick + 1], (size_t)(n - pick - 1) * sizeof *moves);
                n--;
            }
            continue;
        }
        if (++turns > REG_COUNT * REG_COUNT)
            return 0;                   /* lower.c gives its own error */
        for (k = 0; k < 2 && found < 0; k++)
            for (i = 0; i < n && found < 0; i++) {
                if ((k == 0) != moves[i].is_reg)
                    continue;
                for (j = 0; j < n && found < 0; j++)
                    if (j != i && sim_reads(&moves[i], moves[j].dst)) {
                        found = i;
                        q = moves[j].dst;
                    }
            }
        if (found < 0)
            return 0;
        {
            int own = moves[found].is_reg ? moves[found].src : moves[found].dst;
            int other = moves[found].is_reg ? moves[found].dst : q;

            if (IS_XMM(own) != IS_XMM(other))
                return 1;
            if (moves[found].is_reg) {
                SimMove m = moves[found];

                moves[found] = moves[--n];
                for (i = 0; i < n; i++)
                    sim_rename(&moves[i], m.src, m.dst, 1);
            } else {
                for (i = 0; i < n; i++)
                    sim_rename(&moves[i], q, moves[found].dst, 1);
            }
        }
        for (i = 0; i < n; ) {
            if (moves[i].is_reg && moves[i].src == (int)moves[i].dst)
                moves[i] = moves[--n];
            else
                i++;
        }
    }
    return 0;
}

static void check_carry(Ctx *ctx, Stmt *s)
{
    const Decl *d = s->decl;
    int i;

    s->carry_r11 = needs_carrier(d, s);
    if (!s->carry_r11)
        return;
    for (i = 0; i < d->nparams; i++) {
        const Value *v = &s->values[i];

        if (d->params[i].reg == R11)
            error_at(ctx->path, s->line, "loading the arguments of %s needs r11 to carry one "
                     "value, but %s takes %s in r11\n"
                     "An xmm register and a whole-number register read each other here.  "
                     "Put one of those arguments in another register first.",
                     d->name, d->name, d->params[i].name);
        if ((v->kind == V_PLACE || v->kind == V_ADDRESS)
            && ((v->kind == V_PLACE && v->place.kind == P_REG && v->place.reg == R11)
                || (v->place.kind == P_MEM && place_uses_reg(&v->place, R11))))
            error_at(ctx->path, s->line, "loading the arguments of %s needs r11 to carry one "
                     "value, but %s is in r11\n"
                     "An xmm register and a whole-number register read each other here.  "
                     "Keep %s in another register.", d->name, v->place.name, v->place.name);
    }
}

/* Does the file itself use C: a c line of its own, or a library that has one?
 * The program knows from main.c.  print is not looked at in a library: it has c
 * lines only when the program uses C (print_c.j10). */
static int file_uses_c(const Program *prog)
{
    int i;

    if (prog->uses_c)
        return 1;
    for (i = 0; i < prog->nuses && prog->is_library; i++)
        if (!(strcmp(prog->uses[i], "print") == 0 && is_builtin(prog->used[i]->src->path))
            && file_uses_c(prog->used[i]))
            return 1;
    return 0;
}

static void refuse_ask_exit(const char *path, int line)
{
    error_at(path, line, "ask exit would lose what C has not written out yet\n"
             "This program uses C.  Write: call exit(...), which is C's exit and flushes C's "
             "output first.");
}

static void check_call(Ctx *ctx, Stmt *s)
{
    Program *prog = ctx->prog;
    const char *path = ctx->path;
    Decl *d;
    Arg *from_arg[MAX_PARAMS];      /* the argument that filled each parameter */
    int leave_out = 0, i, argno;

    if (strcmp(s->callee, "print") == 0 || strcmp(s->callee, "eprint") == 0) {
        if (s->dropped)
            error_at(path, s->line, "_ is only for the result of an ask\n"
                     "Write: call %s(...)", s->callee);
        check_print(ctx, s);
        return;
    }
    d = find_func(prog, s->callee);

    if (d != NULL && strcmp(d->name, "start") == 0)
        error_at(path, s->line, "start cannot be called\n"
                 "start is where the program begins.  Put the work in a function of its own.");
    if (s->is_ask) {
        Decl *sys = find_syscall(prog, s->callee);

        if (sys == NULL && d != NULL)
            error_at(path, s->line, "%s is a function, not a system call\n"
                     "Write: call %s(...)", s->callee, s->callee);
        if (sys == NULL)
            error_at(path, s->line, "%s is not a system call JP10 knows\n"
                     "Check the spelling, or declare it in lib/syscalls.j10.  "
                     "The system calls are: %s.", s->callee, syscall_list(prog));
        d = sys;
        if (strcmp(d->name, "exit") == 0 && file_uses_c(prog))
            refuse_ask_exit(path, s->line);
    } else if (d == NULL && (d = find_syscall(prog, s->callee)) != NULL) {
        /* call exit(...) ends the program, whichever it is */
        if (strcmp(s->callee, "exit") != 0) {
            if (s->dropped)
                error_at(path, s->line, "_ is only for the result of an ask\n"
                         "Write: mov ask %s(...), _", s->callee);
            refuse_old_call(ctx, s, s->in_test);
            s->is_ask = s->was_call = 1;        /* jp10 upgrade */
        } else if (s->dropped) {
            error_at(path, s->line, "exit never returns, so it has no result to keep\n"
                     "Write: call exit(...)");
        }
    } else if (d != NULL) {
        s->took_over = prog == upgrading && find_syscall(prog, s->callee) != NULL;
    }
    if (d == NULL)
        error_at(path, s->line, "%s is not declared\n"
                 "Check the spelling, or declare it in the functions section.", s->callee);
    if (s->dropped && !s->is_ask)
        error_at(path, s->line, "_ is only for the result of an ask\n"
                 "Write: call %s(...)", s->callee);
    if (s->dropped && d->never_returns)
        error_at(path, s->line, "%s never returns, so it has no result to keep\n"
                 "Write: %s %s(...)", d->name, call_word(d), d->name);
    s->decl = d;
    if (d->varargs)
        d = s->decl = varargs_decl(ctx, s, d);
    s->values = xmalloc((size_t)(d->nparams + 1) * sizeof *s->values);
    memset(s->values, 0, (size_t)(d->nparams + 1) * sizeof *s->values);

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
    if (d->is_c)
        check_c_stack_args(ctx, s);
    check_carry(ctx, s);

    if (s->has_dest)
        check_dest(ctx, s);
    else
        s->nscratch = 0;
}

/* May this return stand here, with a value or without one?  Asked for
 * return f(...) before its call is looked at. */
static void check_return_form(Ctx *ctx, const Stmt *s, int has_value)
{
    Decl *d = ctx->decl;
    int is_call = s->kind == S_CALL;

    if (strcmp(d->name, "start") == 0)
        error_at(ctx->path, s->line, "start cannot return\n"
                 "start never returns: end the program with call exit(...).");
    if (d->never_returns)
        error_at(ctx->path, s->line, "%s cannot return\n"
                 "It is declared returns never: end it with a call that never returns, such "
                 "as call exit(1).", d->name);
    if (!d->has_result && is_call)
        error_at(ctx->path, s->line, "%s has no result, so return takes no value\n"
                 "Write: %s %s(...), and then return, or add a returns line to %s.",
                 d->name, s->is_ask ? "ask" : "call", s->callee, d->name);
    if (d->has_result && d->result_name != NULL && is_call)
        error_at(ctx->path, s->line, "%s has a named result, %s, so return takes no value\n"
                 "Write: mov %s%s(...), %s, and then return.", d->name, d->result_name,
                 asked(s), s->callee, d->result_name);
    if (!d->has_result && has_value)
        error_at(ctx->path, s->line, "%s has no result, so return takes no value\n"
                 "Write return on its own, or add a returns line to %s.", d->name, d->name);
    if (d->has_result && d->result_name == NULL && !has_value)
        error_at(ctx->path, s->line, "%s has an unnamed result, so return needs a value\n"
                 "Write it as: return VALUE", d->name);
    if (d->has_result && d->result_name != NULL && has_value)
        error_at(ctx->path, s->line, "%s has a named result, %s, so return takes no value\n"
                 "Write: mov VALUE, %s, and then return.", d->name, d->result_name,
                 d->result_name);
}

/* return, or return VALUE (chapter 5, "Naming a result"). */
static void check_return(Ctx *ctx, Stmt *s)
{
    Decl *d = ctx->decl;
    Place *v = &s->dest_place;
    Place *res = &s->result_place;

    check_return_form(ctx, s, s->has_value);
    if (!s->has_value)
        return;

    memset(res, 0, sizeof *res);
    res->kind = P_REG;
    res->reg = d->result_reg;
    res->type = d->result_type;
    res->name = "the result";
    res->decl_line = d->result_line;

    *v = resolve(ctx, &s->value, s->line);
    s->nscratch = s->nown = 0;
    s->scratch[0] = s->scratch[1] = REG_NONE;
    s->xscratch = REG_NONE;
    if (v->kind == P_MEM && v->addr.needs > 0) {
        /* The address is made in r11, so r11 counts as changed. */
        if (v->addr.needs > 1)
            error_at(ctx->path, s->line, "returning this place needs two scratch registers\n"
                     "Put the value in a register first, then return it.");
        scratch_clash(ctx, s->line, R11, v, "this return",
                      "put the value in a register first, with mov");
        s->nscratch = 1;
        s->scratch[0] = R11;
    }
    if (v->kind != P_CONST && is_aggregate(v->type))
        error_at(ctx->path, s->line, "%s is %s, which cannot be returned whole\n"
                 "Return a pointer to it, or one of its fields.", v->name, type_name(v->type));
    if (v->kind == P_CONST && (v->is_decimal || is_decimal(res->type))) {
        /* a decimal result takes a decimal constant (stage 8) */
        if (!v->is_decimal)
            error_at(ctx->path, s->line, "%s is a whole number, and the result of %s is %s\n"
                     "Write a decimal, such as %s.0.", shown(v), d->name,
                     type_name(res->type), shown(v));
        if (!is_decimal(res->type))
            error_at(ctx->path, s->line, "%s is a decimal, and the result of %s is %s\n"
                     "To turn a decimal into a whole number, use fit.", shown(v), d->name,
                     type_name(res->type));
        round_constant(ctx, v, res->type->bits, s->line);
        return;
    }
    if (v->kind != P_CONST && is_decimal(v->type) != is_decimal(res->type))
        error_at(ctx->path, s->line, "%s is %s, and the result of %s is %s\n"
                 "%s", v->name, type_name(v->type), d->name, type_name(res->type),
                 is_decimal(v->type) ? "To turn a decimal into a whole number, use fit."
                                     : "To turn a whole number into a decimal, use cvtsi2sd.");
    if (v->kind == P_CONST) {
        char low[64], high[64];

        if (!fits(v->negative, v->value, res->type)) {
            type_range(res->type, low, high, sizeof low);
            error_at(ctx->path, s->line, "%s does not fit in the result of %s, which is %s\n"
                     "%s holds %s to %s.", number_text(v->negative, v->value), d->name,
                     type_name(res->type), type_name(res->type), low, high);
        }
        return;
    }
    if (!holds(v->type, res->type)) {
        if (is_pointer(v->type) || is_pointer(res->type))
            error_at(ctx->path, s->line, "%s (%s) does not fit in the result of %s (%s)\n"
                     "%s", v->name, type_name(v->type), d->name, type_name(res->type),
                     is_pointer(v->type) && v->type->reads && is_pointer(res->type)
                     ? "A reads pointer cannot be returned as one without reads."
                     : "Use as to read it as another type of the same size.");
        if (v->type->bits == res->type->bits)
            error_at(ctx->path, s->line, "%s (%s) does not fit in the result of %s (%s)\n"
                     "To read the same bits as another type, use as.  "
                     "Use fit to check the value.", v->name, type_name(v->type),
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

static int asm_word_char(int c)
{
    return isalnum(c) || c == '_' || c == '.' || c == '$';
}

/* Is there an instruction in the block that asks the kernel: syscall, sysenter
 * or int $0x80?  Not in a string or a comment, nor as a label. */
int has_syscall(const Stmt *s)
{
    int in_comment = 0, i;

    for (i = 0; i < s->nraw; i++) {
        const char *p = s->raw[i];
        int first = 1;              /* a word here is an instruction */

        while (*p != '\0') {
            const char *word = p;
            size_t n;

            if (in_comment) {
                if (p[0] == '*' && p[1] == '/') {
                    in_comment = 0;
                    p++;
                }
                p++;
                continue;
            }
            if (p[0] == '/' && p[1] == '*') {
                in_comment = 1;
                p += 2;
                continue;
            }
            if (*p == '#')
                break;
            if (*p == '"') {
                for (p++; *p != '\0' && *p != '"'; p++)
                    if (*p == '\\' && p[1] != '\0')
                        p++;
                if (*p != '\0')
                    p++;
                continue;
            }
            if (!asm_word_char((unsigned char)*p)) {
                if (*p == ';')
                    first = 1;
                p++;
                continue;
            }
            while (asm_word_char((unsigned char)*p))
                p++;
            n = (size_t)(p - word);
            if (*p == ':' || !first)
                continue;
            first = 0;
            if ((n == 7 && strncmp(word, "syscall", n) == 0)
                || (n == 8 && strncmp(word, "sysenter", n) == 0))
                return 1;
            if (n == 3 && strncmp(word, "int", n) == 0) {
                const char *q = p + strspn(p, " \t");

                if (strncmp(q, "$0x80", 5) == 0 && !asm_word_char((unsigned char)q[5]))
                    return 1;
            }
        }
    }
    return 0;
}

/*
 * An asm block (chapter 5): its lists are checked like a function's.
 * The register in returns needs exactly one regs name, which holds the
 * value after the block.
 */
static void check_asm(Ctx *ctx, Stmt *s)
{
    Decl *d = s->asm_decl;
    int i, j;

    for (i = 0; i < d->nreads; i++) {
        if (d->reads[i] == RSP)
            error_at(ctx->path, s->line, "rsp cannot be in reads\n"
                     "It always holds the stack pointer, which the block may use as it is.");
        for (j = 0; j < i; j++)
            if (d->reads[j] == d->reads[i])
                error_at(ctx->path, s->line, "%s is listed twice in reads\n"
                         "List each register once.", reg_names[d->reads[i]]);
    }
    for (i = 0; i < d->nchanges; i++) {
        if (d->changes[i] == RSP)
            error_at(ctx->path, d->change_line[i], "rsp cannot be in changes\n"
                     "The block must leave rsp as it found it.");
        for (j = 0; j < i; j++)
            if (d->changes[j] == d->changes[i])
                error_at(ctx->path, d->change_line[i], "%s is listed twice in changes\n"
                         "List each register once.", reg_names[d->changes[i]]);
    }
    for (i = 0; i < d->nuses; i++)
        check_listed_var(ctx->prog, d, &d->uses[i], "uses");
    for (i = 0; i < d->nchange_vars; i++)
        check_listed_var(ctx->prog, d, &d->change_vars[i], "changes");
    check_asked_names(ctx->prog, d, 1);
    if (d->nasks == 0 && has_syscall(s) && strcmp(ctx->decl->name, "start") != 0
        && !ctx->decl->never_returns)
        warning_at(ctx->path, s->line, "this asm block has a syscall, but no asks\n"
                   "Say what it asks for, after changes: asks write");

    s->asm_result_name = NULL;
    if (d->has_result) {
        const char *found = NULL;

        if (d->result_reg == RSP)
            error_at(ctx->path, d->result_line, "an asm block cannot return in rsp\n"
                     "Name another register.");
        for (i = 0; i < ctx->nlocals; i++)
            if (ctx->locals[i].reg == d->result_reg) {
                if (found != NULL)
                    error_at(ctx->path, d->result_line, "%s has two names, %s and %s, so "
                             "the value it returns has no single name\n"
                             "Keep one name for %s in this function.",
                             reg_names[d->result_reg], found, ctx->locals[i].name,
                             reg_names[d->result_reg]);
                found = ctx->locals[i].name;
            }
        if (found == NULL)
            error_at(ctx->path, d->result_line, "%s has no name in this function, so the "
                     "value it returns cannot be used\n"
                     "Name it in regs, such as: regs %s n : i64", reg_names[d->result_reg],
                     reg_names[d->result_reg]);
        s->asm_result_name = found;
    }
}

/* How many branches a chain has before a table is the better answer. */
#define CHAIN_LONG 5

/* The if that is all there is in the else of an if, or NULL. */
static Stmt *chain_next(const Stmt *s)
{
    return s->has_else && s->other.n == 1 && s->other.stmts[0].kind == S_IF
           ? &s->other.stmts[0] : NULL;
}

/* Does this test only compare one register with constants, by = and ||?  The
 * register is *REG, which the first one sets (NULL before it). */
static int chain_test(const Cond *c, const Place **reg)
{
    const Place *v, *k;
    int i;

    if (c->kind == C_OR) {
        for (i = 0; i < c->nkids; i++)
            if (!chain_test(c->kids[i], reg))
                return 0;
        return 1;
    }
    if (c->kind != C_TEST || strcmp(c->rel, "=") != 0 || test_call(c) != NULL)
        return 0;
    v = c->pleft.kind == P_CONST ? &c->pright : &c->pleft;
    k = c->pleft.kind == P_CONST ? &c->pleft : &c->pright;
    if (v->kind != P_REG || k->kind != P_CONST || is_pointer(v->type) || is_decimal(v->type))
        return 0;
    if (*reg == NULL)
        *reg = v;
    return v->reg == (*reg)->reg;
}

/* Is this block one mov of a constant, to the place that all the others set?
 * That is *TO, which the first one sets (NULL before it).  A place in memory
 * has to be written the same way too (docs/papers/else-if.md). */
static int chain_block(const Block *b, const Place **to)
{
    const Stmt *s = b->stmts;

    if (b->n != 1 || !is_op(s, "mov") || s->places[0].kind != P_CONST)
        return 0;
    if (*to == NULL)
        *to = &s->places[1];
    if (s->places[1].kind == P_MEM && strcmp((*to)->name, s->places[1].name) != 0)
        return 0;
    return same_place(*to, &s->places[1]);
}

/* A chain of 5 branches or more that only turns one value into another gets a
 * warning: a table does that in one line.  S is its first if, and all of it has
 * been checked. */
static void check_chain(Ctx *ctx, const Stmt *s)
{
    const Place *reg = NULL, *to = NULL;
    const Stmt *one;
    int n = 0;

    for (one = s; one != NULL; one = chain_next(one)) {
        if (!chain_test(one->cond, &reg) || !chain_block(&one->body, &to))
            return;
        n++;
    }
    if (n >= CHAIN_LONG)
        warning_at(ctx->path, s->cond->line, "%d branches here compare %s with a constant, only "
                   "to set %s\n"
                   "A table in data does it in one line, as in: mov table[%s], %s",
                   n, reg->name, to->name, reg->name, to->name);
}

static void check_stmt(Ctx *ctx, Stmt *s)
{
    switch (s->kind) {
    case S_PRINT:
        break;      /* its body was checked when it was made */
    case S_ASM:
        check_asm(ctx, s);
        break;
    case S_CALL:
        if (s->has_dest && s->dest.kind == A_RESULT)
            check_return_form(ctx, s, 1);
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
        int scratch = 0, xs = 0;

        check_test(ctx, s->cond, &scratch, &xs);
        s->nscratch = scratch;
        if (scratch)
            check_test_clash(ctx, s->cond, first_borrower(s->cond)->is_decimal
                             ? "use ucomisd and a jump" : "use cmp and a jump");
        if (xs) {
            s->xscratch = XMM15;
            check_test_xclash(ctx, s->cond);
        }
        check_block(ctx, &s->body);
        if (chain_next(s) != NULL)
            chain_next(s)->in_chain = 1;
        if (s->has_else)
            check_block(ctx, &s->other);
        if (!s->in_chain)
            check_chain(ctx, s);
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
    case S_TRAP:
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
    int counts;             /* 0: only a list of its own group says so */
    const Decl *handed_to;  /* a callback's lists are being followed: the C
                               function it was handed to (stage 8) */
} VarWalk;

/* The function reads a data variable, on this line or through a call. */
static void var_read(VarWalk *vw, const char *name, int line, const Decl *via)
{
    Decl *d = vw->ctx->decl;
    int i;

    for (i = 0; i < d->nuses; i++)
        if (strcmp(d->uses[i].name, name) == 0)
            vw->ctx->func->read_uses[i] |= vw->counts;
    if (in_listed(d->uses, d->nuses, name) || in_listed(d->change_vars, d->nchange_vars, name))
        return;
    if (via != NULL && vw->handed_to != NULL)
        error_at(vw->ctx->path, line, "%s hands %s to %s, which may call it, and %s uses %s, "
                 "but %s is not in the uses or changes of %s\n"
                 "Add %s to the uses of %s: a callback counts as called where it is handed "
                 "to C.", d->name, via->name, vw->handed_to->name, via->name, name, name,
                 d->name, name, d->name);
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
            vw->ctx->func->wrote_changes[i] |= vw->counts;
            return;
        }
    if (via != NULL && vw->handed_to != NULL)
        error_at(vw->ctx->path, line, "%s hands %s to %s, which may call it, and %s changes "
                 "%s, but %s is not in the changes of %s\n"
                 "Add %s to the changes of %s: a callback counts as called where it is "
                 "handed to C.", d->name, via->name, vw->handed_to->name, via->name, name,
                 name, d->name, name, d->name);
    if (via != NULL)
        error_at(vw->ctx->path, line, "%s calls %s, which changes %s, but %s is not in the "
                 "changes of %s\n"
                 "Add %s to the changes of %s.", d->name, via->name, name, name, d->name,
                 name, d->name);
    error_at(vw->ctx->path, line, "%s writes %s, which is not in its changes\n"
             "Add %s to the changes of %s.", d->name, name, name, d->name);
}

/* The variables an address reads: an index, a pointer loaded from memory. */
static void var_read_place(VarWalk *vw, const Place *p, int line);

static void var_address(VarWalk *vw, const Place *p, int line)
{
    if (p->kind != P_MEM)
        return;
    if (p->addr.index != NULL)
        var_read_place(vw, p->addr.index, line);
    if (p->addr.base == AB_LOAD)
        var_read_place(vw, p->addr.load, line);
}

/* A place in data or buffers is named in uses or changes; stack names
 * belong to the function, and memory behind a pointer is the pointer's. */
static void var_read_place(VarWalk *vw, const Place *p, int line)
{
    var_address(vw, p, line);
    if (p->kind == P_MEM && p->addr.base == AB_SYM)
        var_read(vw, p->addr.sym, line, NULL);
}

static void var_write_place(VarWalk *vw, const Place *p, int line)
{
    var_address(vw, p, line);
    if (p->kind == P_MEM && p->addr.base == AB_SYM)
        var_write(vw, p->addr.sym, line, NULL);
}

/* Taking the address of a variable: into a reads pointer it is a use,
 * into any other pointer a change (chapter 5). */
static void var_address_taken(VarWalk *vw, const Place *p, int reads, int line)
{
    var_address(vw, p, line);
    if (p->kind == P_MEM && p->addr.base == AB_SYM && !p->is_text) {
        if (reads)
            var_read(vw, p->addr.sym, line, NULL);
        else
            var_write(vw, p->addr.sym, line, NULL);
    }
}

static void var_block(VarWalk *vw, const Block *b);

static void var_cond(VarWalk *vw, const Cond *c)
{
    int i;

    if (c->kind != C_TEST) {
        for (i = 0; i < c->nkids; i++)
            var_cond(vw, c->kids[i]);
        return;
    }
    if (test_call(c) != NULL)
        var_block(vw, test_call(c));
    var_read_place(vw, &c->pleft, c->line);
    var_read_place(vw, &c->pright, c->line);
}

/* What d's lists say comes next: inside the group, it does not count yet. */
static void in_group_call(VarWalk *vw, const Decl *d)
{
    FuncDef *f = vw->ctx->func;

    vw->counts = !in_group(f, d);
    if (!vw->counts)
        add_group_call(&f->var_calls, &f->nvar_calls, d->def);
}

static void var_block(VarWalk *vw, const Block *b)
{
    int i, j;

    for (i = 0; i < b->n; i++) {
        const Stmt *s = &b->stmts[i];

        switch (s->kind) {
        case S_OP:
            if (s->is_div) {
                var_read_place(vw, &s->places[0], s->line);
                var_read_place(vw, &s->places[1], s->line);
                for (j = 0; j < 2; j++)
                    if (s->has_answer[j])
                        var_write_place(vw, &s->answers[j], s->line);
            } else if (is_op(s, "lea")) {
                var_address_taken(vw, &s->places[0], s->places[1].type->reads, s->line);
                var_write_place(vw, &s->places[1], s->line);
            } else if (s->nops == 1) {
                var_read_place(vw, &s->places[0], s->line);
                var_write_place(vw, &s->places[0], s->line);
            } else {
                var_read_place(vw, &s->places[0], s->line);
                if (!is_op(s, "mov") && !is_op(s, "fit"))
                    var_read_place(vw, &s->places[1], s->line);
                if (!is_op(s, "cmp") && !is_op(s, "test") && strncmp(s->op, "ucomi", 5) != 0)
                    var_write_place(vw, &s->places[1], s->line);
            }
            break;
        case S_IF:
            var_cond(vw, s->cond);
            break;
        case S_CALL:
            for (j = 0; j < s->decl->nparams; j++) {
                if (s->values[j].kind == V_PLACE)
                    var_read_place(vw, &s->values[j].place, s->line);
                if (s->values[j].kind == V_ADDRESS)
                    var_address_taken(vw, &s->values[j].place,
                                      s->decl->params[j].type->reads, s->line);
            }
            /* What the function it calls uses and changes, unless it is
             * calling itself: that touches nothing new. */
            /* A function that never returns, and a library's own
             * variables, stay out of the caller's lists (chapter 5). */
            /* (A copy of another library's function lists only its public
             * variables.) */
            if (!s->decl->is_syscall && s->decl != vw->ctx->decl
                && !s->decl->never_returns) {
                in_group_call(vw, s->decl);
                for (j = 0; j < s->decl->nuses; j++)
                    var_read(vw, s->decl->uses[j].name, s->line, s->decl);
                for (j = 0; j < s->decl->nchange_vars; j++)
                    var_write(vw, s->decl->change_vars[j].name, s->line, s->decl);
                vw->counts = 1;
            }
            /* A callback handed to C counts as called here (chapter 9). */
            for (j = 0; j < s->decl->nparams; j++) {
                const Decl *cb = s->values[j].func;
                int k;

                if (s->values[j].kind != V_FUNC || cb == vw->ctx->decl || cb->never_returns)
                    continue;
                vw->handed_to = s->decl;
                in_group_call(vw, cb);
                for (k = 0; k < cb->nuses; k++)
                    var_read(vw, cb->uses[k].name, s->line, cb);
                for (k = 0; k < cb->nchange_vars; k++)
                    var_write(vw, cb->change_vars[k].name, s->line, cb);
                vw->handed_to = NULL;
                vw->counts = 1;
            }
            if (s->has_dest)
                var_write_place(vw, &s->dest_place, s->line);
            break;
        case S_RETURN:
            if (s->has_value)
                var_read_place(vw, &s->dest_place, s->line);
            break;
        case S_ASM:
            for (j = 0; j < s->asm_decl->nuses; j++)
                var_read(vw, s->asm_decl->uses[j].name, s->line, NULL);
            for (j = 0; j < s->asm_decl->nchange_vars; j++)
                var_write(vw, s->asm_decl->change_vars[j].name, s->line, NULL);
            break;
        default:
            break;
        }
        var_block(vw, &s->body);
        var_block(vw, &s->other);
    }
}

/* Every variable the function reads or writes is listed.  start, and a function declared returns never, may
 * read and write any variable. */
static void check_vars(Ctx *ctx)
{
    Decl *d = ctx->decl;
    VarWalk vw;
    FuncDef *f = ctx->func;

    if (strcmp(d->name, "start") == 0 || d->never_returns)
        return;
    vw.ctx = ctx;
    vw.handed_to = NULL;
    vw.counts = 1;
    f->read_uses = xmalloc((size_t)d->nuses * sizeof(int) + 1);
    f->wrote_changes = xmalloc((size_t)d->nchange_vars * sizeof(int) + 1);
    memset(f->read_uses, 0, (size_t)d->nuses * sizeof(int) + 1);
    memset(f->wrote_changes, 0, (size_t)d->nchange_vars * sizeof(int) + 1);
    var_block(&vw, &f->body);
}

/* ------------------------------------------------------------------ */
/* What a function asks the kernel for: asks (docs/papers/ask.md)     */
/* ------------------------------------------------------------------ */

/* jp10 upgrade: a list got longer, so those of its callers may have to. */
static int asks_grew;

/* The function asks for NAME, on this line or through a call. */
static void ask_one(VarWalk *vw, const char *name, int line, const Decl *via)
{
    Decl *d = vw->ctx->decl;
    FuncDef *f = vw->ctx->func;
    int i;

    for (i = 0; i < d->nasks; i++)
        if (strcmp(d->asks[i].name, name) == 0) {
            f->asked[i] |= vw->counts;
            return;
        }
    if (vw->ctx->prog == upgrading) {
        d->asks = xrealloc(d->asks, (size_t)(d->nasks + 1) * sizeof *d->asks);
        d->asks[d->nasks].name = (char *)name;
        d->asks[d->nasks++].line = 0;
        f->asked = xrealloc(f->asked, (size_t)d->nasks * sizeof *f->asked);
        f->asked[d->nasks - 1] = 1;
        asks_grew = 1;
        return;
    }
    {
        const char *add;
        int called_back = via != NULL && vw->handed_to != NULL;

        if (upgrading != NULL)      /* its own file's lists grow: this one is a library's */
            add = textf("Upgrade the library first: jp10 upgrade %s", vw->ctx->path);
        else if (d->nasks == 0)
            add = textf("Add a line to %s: asks %s%s", d->name, name,
                     called_back ? ".  A callback counts as called where it is handed to C." : "");
        else
            add = textf("Add %s to the asks of %s%s", name, d->name,
                     called_back ? ": a callback counts as called where it is handed to C." : ".");
        if (called_back)
            error_at(vw->ctx->path, line, "%s hands %s to %s, which may call it, and %s asks "
                     "for %s, but %s is not in the asks of %s\n%s", d->name, via->name,
                     vw->handed_to->name, via->name, name, name, d->name, add);
        if (via != NULL)
            error_at(vw->ctx->path, line, "%s calls %s, which asks for %s, but %s is not in the "
                     "asks of %s\n%s", d->name, via->name, name, name, d->name, add);
        error_at(vw->ctx->path, line, "%s asks for %s, which is not in its asks\n%s", d->name,
                 name, add);
    }
}

/* What the function D, which is called, has in its asks.  What one of JP10's
 * own libraries asks for goes no further than that library. */
static void ask_through(VarWalk *vw, const Decl *d, int line)
{
    int i;

    if (d == vw->ctx->decl || d->never_returns || (d->lib != NULL && is_builtin(d->file)))
        return;
    in_group_call(vw, d);
    for (i = 0; i < d->nasks; i++)
        ask_one(vw, d->asks[i].name, line, d);
    vw->counts = 1;
}

static void ask_block(VarWalk *vw, const Block *b);

static void ask_cond(VarWalk *vw, const Cond *c)
{
    int i;

    if (test_call(c) != NULL)
        ask_block(vw, test_call(c));
    for (i = 0; i < c->nkids; i++)
        ask_cond(vw, c->kids[i]);
}

static void ask_block(VarWalk *vw, const Block *b)
{
    int i, j;

    for (i = 0; i < b->n; i++) {
        const Stmt *s = &b->stmts[i];

        if (s->cond != NULL)
            ask_cond(vw, s->cond);
        if (s->kind == S_CALL && s->decl->is_syscall && !s->decl->never_returns)
            ask_one(vw, s->decl->name, s->line, NULL);
        if (s->kind == S_CALL && !s->decl->is_syscall) {
            ask_through(vw, s->decl, s->line);
            for (j = 0; j < s->decl->nparams; j++)
                if (s->values[j].kind == V_FUNC) {
                    vw->handed_to = s->decl;
                    ask_through(vw, s->values[j].func, s->line);
                    vw->handed_to = NULL;
                }
        }
        for (j = 0; s->kind == S_ASM && j < s->asm_decl->nasks; j++)
            if (!find_syscall(vw->ctx->prog, s->asm_decl->asks[j].name)->never_returns)
                ask_one(vw, s->asm_decl->asks[j].name, s->line, NULL);
        ask_block(vw, &s->body);
        ask_block(vw, &s->other);
    }
}

/* Every system call the function asks for is listed, like check_vars. */
static void check_asks(Ctx *ctx)
{
    Decl *d = ctx->decl;
    FuncDef *f = ctx->func;
    VarWalk vw;

    if (strcmp(d->name, "start") == 0 || d->never_returns)
        return;
    vw.ctx = ctx;
    vw.handed_to = NULL;
    vw.counts = 1;
    f->asked = xmalloc((size_t)d->nasks * sizeof(int) + 1);
    memset(f->asked, 0, (size_t)d->nasks * sizeof(int) + 1);
    ask_block(&vw, &f->body);
}

/* ------------------------------------------------------------------ */
/* What the lists do not need                                         */
/* ------------------------------------------------------------------ */

/*
 * A function that calls another changes what that one lists.  When the two
 * call each other, each list would so be the reason for the other, and
 * nothing in them could ever come off.  So the functions that call each
 * other in a circle are one group, and a call inside it counts only for
 * what the other one was found to change: from its own instructions and the
 * calls out of the group, on to those that call it, until nothing is added.
 * What is left can come off all the lists together.
 */
int in_group(const FuncDef *f, const Decl *d)
{
    /* (an imported function has an origin: a group is inside one file) */
    return d->origin == NULL && d->def != NULL && d->def->group == f->group;
}

void add_group_call(FuncDef ***list, int *n, FuncDef *f)
{
    int i;

    for (i = 0; i < *n; i++)
        if ((*list)[i] == f)
            return;
    *list = xrealloc(*list, (size_t)(*n + 1) * sizeof **list);
    (*list)[(*n)++] = f;
}

/* The functions of a program that each one calls, by their places in it. */
typedef struct {
    int *to;
    int n, room;
    int next;               /* the walk below: the next one to follow */
    int seen, low;          /* when it was come to, and the oldest it reaches */
    int open;               /* its group is not known yet */
    int group;              /* the first function of its group */
} Calls;

static void add_callee(Program *prog, Calls *c, const char *name)
{
    int i = decl_at(prog, name);
    FuncDef *f = i < 0 || prog->decls[i].origin != NULL ? NULL : prog->decls[i].def;

    if (f == NULL || prog->decls[i].never_returns)
        return;
    if (c->n == c->room) {
        c->room = c->room * 2 + 4;
        c->to = xrealloc(c->to, (size_t)c->room * sizeof *c->to);
    }
    c->to[c->n++] = (int)(f - prog->funcs);
}

static void find_calls(Program *prog, Calls *c, const Block *b);

static void find_calls_in_cond(Program *prog, Calls *c, const Cond *cond)
{
    int i;

    for (i = 0; i < cond->nkids; i++)
        find_calls_in_cond(prog, c, cond->kids[i]);
    for (i = 0; i < 2; i++)
        if (cond->call[i] != NULL)
            find_calls(prog, c, cond->call[i]);
}

static void find_calls(Program *prog, Calls *c, const Block *b)
{
    int i, j;

    for (i = 0; i < b->n; i++) {
        const Stmt *s = &b->stmts[i];

        if (s->kind == S_CALL) {
            add_callee(prog, c, s->callee);
            for (j = 0; j < s->nargs; j++)      /* a callback handed to C */
                if (s->args[j].kind == A_NAME)
                    add_callee(prog, c, s->args[j].name);
        }
        if (s->cond != NULL)
            find_calls_in_cond(prog, c, s->cond);
        find_calls(prog, c, &s->body);
        find_calls(prog, c, &s->other);
    }
}

/* Puts every function in its group: Tarjan's strongly connected components,
 * with a list in place of a function that calls itself, as a chain of calls
 * can be as long as the program. */
static void find_groups(Program *prog)
{
    int n = prog->nfuncs, i, count = 0, nopen = 0, depth = 0;
    Calls *all = xmalloc((size_t)n * sizeof *all + 1);
    int *open = xmalloc((size_t)n * sizeof *open + 1);
    int *path = xmalloc((size_t)n * sizeof *path + 1);

    memset(all, 0, (size_t)n * sizeof *all + 1);
    for (i = 0; i < n; i++)
        find_calls(prog, &all[i], &prog->funcs[i].body);
    for (i = 0; i < n; i++) {
        if (all[i].seen)
            continue;
        path[depth++] = i;
        while (depth > 0) {
            int at = path[depth - 1];
            Calls *c = &all[at];

            if (!c->seen) {
                c->seen = c->low = ++count;
                c->open = 1;
                open[nopen++] = at;
            }
            if (c->next < c->n) {
                Calls *to = &all[c->to[c->next]];

                if (!to->seen) {
                    path[depth++] = c->to[c->next];
                    continue;       /* and then this call once more */
                }
                c->next++;
                if (to->open && to->low < c->low)
                    c->low = to->low;
                continue;
            }
            depth--;
            if (c->low == c->seen) {
                int first = at, from = nopen, k;    /* a whole group is open */

                do {
                    from--;
                    if (open[from] < first)
                        first = open[from];
                } while (open[from] != at);
                for (k = from; k < nopen; k++) {
                    all[open[k]].open = 0;
                    all[open[k]].group = first;
                }
                nopen = from;
            }
        }
    }
    /* In the file's order, so that the messages are too. */
    for (i = n - 1; i >= 0; i--) {
        FuncDef *f = &prog->funcs[i], *g = &prog->funcs[all[i].group];

        f->group = g;
        if (f != g) {
            f->next = g->next;
            g->next = f;
        }
        g->left++;
        free(all[i].to);
    }
    free(all);
    free(open);
    free(path);
}

static int find_listed(const Listed *list, int n, const char *name)
{
    int i;

    for (i = 0; i < n; i++)
        if (strcmp(list[i].name, name) == 0)
            return i;
    return -1;
}

/* What g was found to touch is touched by f too, which calls it.  1 if
 * anything was new. */
static int add_touched(FuncDef *f, const FuncDef *g)
{
    const Decl *d = f->decl, *e = g->decl;
    int i, at, more = 0;

    for (i = 0; i < f->nreg_calls; i++) {
        if (f->reg_calls[i] != g)
            continue;
        for (at = 0; at < e->nchanges; at++)
            if (g->touched[e->changes[at]] && !f->touched[e->changes[at]])
                more = f->touched[e->changes[at]] = 1;
    }
    for (i = 0; i < f->nvar_calls; i++) {
        int k;

        if (f->var_calls[i] != g)
            continue;
        for (k = 0; k < e->nuses; k++) {
            at = find_listed(d->uses, d->nuses, e->uses[k].name);
            if (g->read_uses[k] && at >= 0 && !f->read_uses[at])
                more = f->read_uses[at] = 1;
        }
        for (k = 0; k < e->nchange_vars; k++) {
            at = find_listed(d->change_vars, d->nchange_vars, e->change_vars[k].name);
            if (g->wrote_changes[k] && at >= 0 && !f->wrote_changes[at])
                more = f->wrote_changes[at] = 1;
        }
        for (k = 0; k < e->nasks; k++) {
            at = find_listed(d->asks, d->nasks, e->asks[k].name);
            if (g->asked[k] && at >= 0 && !f->asked[at])
                more = f->asked[at] = 1;
        }
    }
    return more;
}

static void solve_group(FuncDef *group)
{
    FuncDef *f;
    int i, more;

    do {
        more = 0;
        for (f = group; f != NULL; f = f->next) {
            for (i = 0; i < f->nreg_calls; i++)
                more |= add_touched(f, f->reg_calls[i]);
            for (i = 0; i < f->nvar_calls; i++)
                more |= add_touched(f, f->var_calls[i]);
        }
    } while (more);
}

/* The functions of f's group that list something none of them needs: the
 * advice, as one of the lists alone would then be refused.  "" when it is
 * only f.  WHICH: 0 a register, 1 a changed variable, 2 a used one, 3 a
 * system call. */
static const char *work_out_lists(const FuncDef *f, int which, Reg r, const char *name)
{
    const char *text = " of ";
    const FuncDef *g;
    const char *names[4];
    int n = 0, i;

    for (g = f->group; g != NULL; g = g->next) {
        const Decl *d = g->decl;
        int found = 0;

        if (which == 0)
            for (i = 0; i < d->nchanges; i++)
                found |= d->changes[i] == r && !g->touched[r];
        else if (which == 1)
            found = (i = find_listed(d->change_vars, d->nchange_vars, name)) >= 0
                    && !g->wrote_changes[i];
        else if (which == 3)
            found = (i = find_listed(d->asks, d->nasks, name)) >= 0 && !g->asked[i];
        else
            found = (i = find_listed(d->uses, d->nuses, name)) >= 0 && !g->read_uses[i];
        if (found && n++ < 4)
            names[n - 1] = d->name;
    }
    if (n < 2)
        return "";
    for (i = 0; i < n && i < 4; i++)
        text = textf("%s%s%s", text, i == 0 ? "" : i == n - 1 ? " and " : ", ", names[i]);
    if (n > 4)
        text = textf("%s and %d more", text, n - 4);
    return textf("%s together, as they call each other", text);
}

/* It is the same for every function of the group, and a group may have thousands that list
 * the same thing: each answer is worked out once, and kept until the next group is solved. */
typedef struct Advice {
    int which;
    Reg r;
    const char *name, *text;
    struct Advice *next;
} Advice;

static Advice *advice;

static const char *all_lists(const FuncDef *f, int which, Reg r, const char *name)
{
    Advice *a;

    if (f->group->next == NULL)
        return "";
    for (a = advice; a != NULL; a = a->next)
        if (a->which == which && (which == 0 ? a->r == r : strcmp(a->name, name) == 0))
            return a->text;
    a = xmalloc(sizeof *a);
    a->which = which;
    a->r = r;
    a->name = name;
    a->text = work_out_lists(f, which, r, name);
    a->next = advice;
    advice = a;
    return a->text;
}

int uses_unneeded(const FuncDef *f, int i)
{
    const Decl *d = f->decl;

    return !f->read_uses[i] && !in_listed(d->change_vars, d->nchange_vars, d->uses[i].name);
}

static void warn_vars(const char *path, const FuncDef *f)
{
    const Decl *d = f->decl;
    int i;

    if (strcmp(d->name, "start") == 0 || d->never_returns)
        return;
    for (i = 0; i < d->nuses; i++)
        if (uses_unneeded(f, i)) {
            const char *all = all_lists(f, 2, REG_NONE, d->uses[i].name);

            warning_at(path, d->uses[i].line, "%s is in the uses of %s, but %s never "
                       "reads it\nRemove it from the list%s%s.", d->uses[i].name, d->name,
                       d->name, *all ? "s" : "", all);
        }
    for (i = 0; i < d->nchange_vars; i++)
        if (!f->wrote_changes[i]) {
            const char *all = all_lists(f, 1, REG_NONE, d->change_vars[i].name);

            warning_at(path, d->change_vars[i].line, "%s is in the changes of %s, but "
                       "%s never changes it\nRemove it from the list%s%s, or move it to uses "
                       "if %s only reads it.", d->change_vars[i].name, d->name, d->name,
                       *all ? "s" : "", all, d->name);
        }
    for (i = 0; i < d->nasks; i++)
        if (!f->asked[i]) {
            const char *all = all_lists(f, 3, REG_NONE, d->asks[i].name);

            warning_at(path, d->asks[i].line, "%s is in the asks of %s, but %s never asks for "
                       "it\nRemove it from the list%s%s.  What JP10's own libraries ask for is "
                       "not listed.", d->asks[i].name, d->name, d->name, *all ? "s" : "", all);
        }
}

/* The asks whose result nothing reads on any path (regcheck.c). */
static void warn_results(const char *path, const Block *b)
{
    int i;

    for (i = 0; i < b->n; i++) {
        const Stmt *s = &b->stmts[i];

        if (s->kind == S_CALL && s->is_ask && s->asked == 1)
            warning_at(path, s->line, "nothing checks the result of %s\n"
                       "Below 0 is an error.  Test it, or drop it on purpose: mov ask %s(...), _",
                       s->callee, s->callee);
        warn_results(path, &s->body);
        warn_results(path, &s->other);
    }
}

/* Registers listed in changes that did not need to be.  Inside a library, a
 * contract may list registers for later versions. */
static void warn_regs(const Program *prog, const FuncDef *f)
{
    const Decl *d = f->decl;
    int i;

    if (strcmp(d->name, "start") == 0 || d->never_returns || prog->is_library)
        return;
    for (i = 0; i < d->nchanges; i++) {
        Reg r = d->changes[i];

        if (!f->touched[r]) {
            const char *all = all_lists(f, 0, r, NULL);

            warning_at(prog->src->path, d->change_line[i], "%s is in the changes of %s, "
                       "but %s never changes it\nRemove it from the list%s%s.",
                       reg_names[r], d->name, d->name, *all ? "s" : "", all);
        } else if (f->put_back[r]) {
            warning_at(prog->src->path, d->change_line[i], "%s is in the changes of %s, "
                       "but preserve or restore puts it back at every way out\n"
                       "It can come off the list.", reg_names[r], d->name);
        }
    }
}

/* ------------------------------------------------------------------ */
/* The whole program                                                  */
/* ------------------------------------------------------------------ */

/* Check one function's body, then follow its paths for registers. */
static void check_body(Program *prog, FuncDef *f)
{
    Ctx ctx;

    memset(&ctx, 0, sizeof ctx);
    ctx.prog = prog;
    ctx.path = prog->src->path;
    ctx.func = f;
    ctx.decl = f->decl;
    collect_locals(&ctx);
    check_block(&ctx, &f->body);
    check_vars(&ctx);
    check_asks(&ctx);
    if (f->group->next == NULL)         /* alone: its lists are done */
        warn_vars(ctx.path, f);
    regcheck_function(prog, f);
    if (f->group->next == NULL) {
        warn_regs(prog, f);
    } else if (--f->group->left == 0) { /* the last one of its group */
        FuncDef *g;

        solve_group(f->group);
        advice = NULL;
        for (g = f->group; g != NULL; g = g->next) {
            char **held = hold_warnings(NULL);

            hold_warnings(held != NULL ? &g->warnings : NULL);
            warn_vars(ctx.path, g);
            warn_regs(prog, g);
            hold_warnings(held);
        }
    }
    warn_results(ctx.path, &f->body);
    free(ctx.loops);
}

/*
 * Where a name is declared in a program or library, own or another
 * library's: its file and line, and that library's name (NULL for its
 * own).  0 if it is not declared there.
 */
static int find_global(Program *prog, const char *name, const char **file, const char **lib)
{
    int i;

#define FOUND(f, l, from) do { *file = (f); *lib = (from); return (l); } while (0)
    if ((i = const_at(prog, name)) >= 0)
        FOUND(prog->consts[i].file, prog->consts[i].line, prog->consts[i].lib);
    if ((i = struct_at(prog, name)) >= 0)
        FOUND(prog->structs[i].file, prog->structs[i].line, prog->structs[i].lib);
    if ((i = data_at(prog, name)) >= 0)
        FOUND(prog->datas[i].file, prog->datas[i].line, prog->datas[i].lib);
    if ((i = buf_at(prog, name)) >= 0)
        FOUND(prog->bufs[i].path, prog->bufs[i].line, prog->bufs[i].lib);
    if ((i = text_at(prog, name)) >= 0)
        FOUND(prog->texts[i].file, prog->texts[i].line, prog->texts[i].lib);
    if ((i = decl_at(prog, name)) >= 0)
        FOUND(prog->decls[i].file, prog->decls[i].line, prog->decls[i].lib);
#undef FOUND
    return 0;
}

/*
 * A public name of LIB is about to join DST's names (stage 7).  It may
 * not match one of DST's own names, or another library's public name:
 * the error names both files.
 */
static void public_clash(Program *dst, Program *lib, const char *name, const char *file,
                         int line, int use_line)
{
    const char *other_file, *other_lib;
    int other = find_global(dst, name, &other_file, &other_lib);

    if (other == 0)
        return;
    if (other_lib == NULL)
        error_at(other_file, other, "%s is also a public name of the %s library, in %s "
                 "on line %d\n"
                 "Give yours another name.", name, lib->name, shown_path(file), line);
    error_at(dst->src->path, use_line, "%s is a public name of both the %s library (%s, "
             "line %d) and the %s library (%s, line %d)\n"
             "Rename one of them.  Public names of every library a program uses share one "
             "set of names.", name, other_lib, shown_path(other_file), other, lib->name,
             shown_path(file), line);
}

/* Is NAME a public variable in LIB: one of its own public ones, or one
 * it has from a library it uses? */
static int public_variable(const Program *lib, const char *name)
{
    int i;

    for (i = 0; i < lib->ndatas; i++)
        if (strcmp(lib->datas[i].name, name) == 0)
            return lib->datas[i].is_public || lib->datas[i].lib != NULL;
    for (i = 0; i < lib->nbufs; i++)
        if (strcmp(lib->bufs[i].name, name) == 0)
            return lib->bufs[i].is_public || lib->bufs[i].lib != NULL;
    return 0;
}

/* Keep only the public variables of a uses or changes list: a library's
 * private ones stay out of its callers' lists (chapter 5). */
static Listed *public_listed(const Program *lib, const Listed *list, int n, int *kept)
{
    Listed *out = xmalloc((size_t)n * sizeof *out + 1);
    int i;

    *kept = 0;
    for (i = 0; i < n; i++)
        if (public_variable(lib, list[i].name))
            out[(*kept)++] = list[i];
    return out;
}

/* Bring LIB's public names into DST, a program or another library that
 * uses it (stage 7).  Copies keep LIB's name in lib, so they are not
 * checked or written out again. */
static void import_library(Program *dst, Program *lib, int use_line)
{
    int i;

    for (i = 0; i < lib->nconsts; i++) {
        ConstEntry c = lib->consts[i];

        if (!c.is_public || c.lib != NULL)
            continue;
        public_clash(dst, lib, c.name, c.file, c.line, use_line);
        c.lib = lib->name;
        dst->consts = xrealloc(dst->consts, (size_t)(dst->nconsts + 1) * sizeof *dst->consts);
        dst->consts[dst->nconsts++] = c;
    }
    for (i = 0; i < lib->nstructs; i++) {
        StructDef st = lib->structs[i];

        if (!st.is_public || st.lib != NULL)
            continue;
        public_clash(dst, lib, st.name, st.file, st.line, use_line);
        st.lib = lib->name;
        st.origin = &lib->structs[i];
        dst->structs = xrealloc(dst->structs, (size_t)(dst->nstructs + 1) * sizeof *dst->structs);
        dst->structs[dst->nstructs++] = st;
    }
    for (i = 0; i < lib->ndatas; i++) {
        DataEntry d = lib->datas[i];

        if (!d.is_public || d.lib != NULL)
            continue;
        public_clash(dst, lib, d.name, d.file, d.line, use_line);
        d.lib = lib->name;
        dst->datas = xrealloc(dst->datas, (size_t)(dst->ndatas + 1) * sizeof *dst->datas);
        dst->datas[dst->ndatas++] = d;
    }
    for (i = 0; i < lib->nbufs; i++) {
        BufEntry b = lib->bufs[i];

        if (!b.is_public || b.lib != NULL)
            continue;
        public_clash(dst, lib, b.name, b.path, b.line, use_line);
        b.lib = lib->name;
        dst->bufs = xrealloc(dst->bufs, (size_t)(dst->nbufs + 1) * sizeof *dst->bufs);
        dst->bufs[dst->nbufs++] = b;
    }
    for (i = 0; i < lib->ntexts; i++) {
        TextEntry e = lib->texts[i];

        if (!e.is_public || e.lib != NULL)
            continue;
        public_clash(dst, lib, e.name, e.file, e.line, use_line);
        e.lib = lib->name;
        dst->texts = xrealloc(dst->texts, (size_t)(dst->ntexts + 1) * sizeof *dst->texts);
        dst->texts[dst->ntexts++] = e;
    }
    for (i = 0; i < lib->ndecls; i++) {
        Decl d = lib->decls[i];

        if (!d.is_public || d.lib != NULL)
            continue;
        public_clash(dst, lib, d.name, d.file, d.line, use_line);
        d.lib = lib->name;
        d.def = NULL;
        d.origin = &lib->decls[i];
        d.uses = public_listed(lib, d.uses, d.nuses, &d.nuses);
        d.change_vars = public_listed(lib, d.change_vars, d.nchange_vars, &d.nchange_vars);
        dst->decls = xrealloc(dst->decls, (size_t)(dst->ndecls + 1) * sizeof *dst->decls);
        dst->decls[dst->ndecls++] = d;
    }
}

/* The private struct a type uses, if any. */
static const StructDef *private_struct(const Type *t)
{
    for (; t != NULL; t = t->to)
        if (t->letter == 's' && t->sdef != NULL && !t->sdef->is_public)
            return t->sdef;
    return NULL;
}

/* A public declaration may only name public types (stage 7): the program
 * could not name a private one. */
static void check_public_types(Program *lib)
{
    const char *path = lib->src->path;
    const StructDef *s;
    int i, j;

#define PRIVATE(T, LINE, WHAT, NAME) \
    if ((s = private_struct(T)) != NULL) \
        error_at(path, LINE, "%s %s is public, but it uses the struct %s, which is private\n" \
                 "Make %s public, or keep %s private: a program could not name its type.", \
                 WHAT, NAME, s->name, s->name, NAME)
    for (i = 0; i < lib->ndecls; i++) {
        Decl *d = &lib->decls[i];

        if (!d->is_public || d->lib != NULL)
            continue;
        for (j = 0; j < d->nparams; j++)
            PRIVATE(d->params[j].type, d->params[j].line, "the function", d->name);
        if (d->has_result)
            PRIVATE(d->result_type, d->result_line, "the function", d->name);
    }
    for (i = 0; i < lib->ndatas; i++)
        if (lib->datas[i].is_public && lib->datas[i].lib == NULL)
            PRIVATE(lib->datas[i].type, lib->datas[i].line, "the variable", lib->datas[i].name);
    for (i = 0; i < lib->nbufs; i++)
        if (lib->bufs[i].is_public && lib->bufs[i].lib == NULL)
            PRIVATE(lib->bufs[i].type, lib->bufs[i].line, "the buffer", lib->bufs[i].name);
    for (i = 0; i < lib->nstructs; i++)
        if (lib->structs[i].is_public && lib->structs[i].lib == NULL)
            for (j = 0; j < lib->structs[i].nfields; j++)
                PRIVATE(lib->structs[i].fields[j].type, lib->structs[i].fields[j].line,
                        "the struct", lib->structs[i].name);
#undef PRIVATE
}

static void mark_reached(const Block *b);

static void mark_reached_in_cond(const Cond *c)
{
    int i;

    if (test_call(c) != NULL)
        mark_reached(test_call(c));
    for (i = 0; i < c->nkids; i++)
        mark_reached_in_cond(c->kids[i]);
}

/* Mark what a function calls in a library as reached, following copies
 * back to the library's own declaration. */
static void mark_reached(const Block *b)
{
    int i;

    for (i = 0; i < b->n; i++) {
        const Stmt *s = &b->stmts[i];

        if (s->kind == S_CALL && s->decl != NULL) {
            Decl *d = s->decl->origin != NULL ? s->decl->origin : s->decl;
            int j;

            d->reached = 1;
            /* a callback handed to C is reached too (stage 8) */
            for (j = 0; j < s->decl->nparams; j++)
                if (s->values[j].kind == V_FUNC)
                    (s->values[j].func->origin != NULL ? s->values[j].func->origin
                                                       : s->values[j].func)->reached = 1;
        }
        if (s->cond != NULL)
            mark_reached_in_cond(s->cond);
        mark_reached(&s->body);
        mark_reached(&s->other);
    }
}

/* A file's names, declarations and data, after the public names of the
 * libraries its own use lines name. */
static void check_names(Program *p)
{
    int i;

    for (i = 0; i < p->nuses; i++)
        import_library(p, p->used[i], p->use_lines[i]);
    check_global_names(p);
    check_functions(p);
    check_consts_and_data(p);
    if (p->is_library)
        check_public_types(p);
    find_groups(p);
    p->checked_names = 1;
}

/* A library that uses no C cannot know that its ask exit is in a program that
 * does: this is one the program reaches. */
static void find_ask_exit(const Program *lib, const Block *b)
{
    int i;

    for (i = 0; i < b->n; i++) {
        const Stmt *s = &b->stmts[i];

        if (s->kind == S_CALL && s->is_ask && strcmp(s->callee, "exit") == 0)
            refuse_ask_exit(lib->src->path, s->line);
        find_ask_exit(lib, &s->body);
        find_ask_exit(lib, &s->other);
    }
}

/* jp10 upgrade: check_program takes the old form in PROG, and then every asks
 * list has what it needs, at line 0 when it is not in the file.  Gives how many
 * lines only the programmer can change; each has its message. */
int check_upgrade(Program *prog)
{
    int i;

    upgrading = prog;
    check_program(prog);
    do {
        asks_grew = 0;
        for (i = 0; i < prog->nfuncs; i++) {
            Ctx ctx;

            memset(&ctx, 0, sizeof ctx);
            ctx.prog = prog;
            ctx.path = prog->src->path;
            ctx.func = &prog->funcs[i];
            ctx.decl = prog->funcs[i].decl;
            check_asks(&ctx);
        }
    } while (asks_grew);
    upgrading = NULL;
    return fits_to_judge;
}

void check_program(Program *prog)
{
    int i, k, more;

    /* Each library on its own, each after the libraries it uses: it sees
     * only itself, the system calls and the public names of those
     * (chapter 5). */
    for (k = 0; k < prog->nlibs; k++)
        check_names(prog->libs[k]);
    check_names(prog);

    /* The file asked about: every function, with its warnings. */
    for (i = 0; i < prog->nfuncs; i++) {
        check_body(prog, &prog->funcs[i]);
        prog->funcs[i].checked = 1;
        if (prog->is_library)
            prog->funcs[i].decl->reached = 1;   /* all of it goes out */
    }

    /* Every function of every library is checked (stage 7), so a mistake
     * shows even in one nothing calls yet.  Its warnings wait until it is
     * known whether the program reaches it. */
    for (k = 0; k < prog->nlibs; k++) {
        Program *lib = prog->libs[k];

        for (i = 0; i < lib->nfuncs; i++) {
            hold_warnings(&lib->funcs[i].warnings);
            check_body(lib, &lib->funcs[i]);
            hold_warnings(NULL);
            lib->funcs[i].checked = 1;
        }
    }

    /* What the program reaches, following calls through the libraries.
     * Only those functions go out, and only they give warnings. */
    for (i = 0; i < prog->nfuncs; i++)
        mark_reached(&prog->funcs[i].body);
    do {
        more = 0;
        for (k = 0; k < prog->nlibs; k++) {
            Program *lib = prog->libs[k];

            for (i = 0; i < lib->nfuncs; i++) {
                FuncDef *f = &lib->funcs[i];

                if (!f->decl->reached || f->checked == 2)
                    continue;
                f->checked = 2;     /* followed */
                mark_reached(&f->body);
                more = 1;
            }
        }
    } while (more);
    for (k = 0; k < prog->nlibs && prog->uses_c; k++)
        for (i = 0; i < prog->libs[k]->nfuncs; i++)
            if (prog->libs[k]->funcs[i].decl->reached)
                find_ask_exit(prog->libs[k], &prog->libs[k]->funcs[i].body);
    for (k = 0; k < prog->nlibs; k++)
        for (i = 0; i < prog->libs[k]->nfuncs; i++) {
            FuncDef *f = &prog->libs[k]->funcs[i];

            f->checked = 1;
            if (f->decl->reached && f->warnings != NULL)
                fputs(f->warnings, stderr);
        }
}

/* ------------------------------------------------------------------ */
/* jp10 names: every name the code uses that nothing declares         */
/* ------------------------------------------------------------------ */

/*
 * jp10 check stops at its first mistake, so the editor asks this for
 * every name that has no declaration (stage 6).  It looks only at the
 * parsed program: the program's own names, the public functions of the
 * libraries it uses, the system calls and their constants, and in each
 * function its arguments, result, regs and stack names.
 */
typedef struct {
    const Program *prog;
    const FuncDef *func;    /* NULL outside a function */
    FILE *out;
    char **seen;            /* "line name", each printed once */
    int nseen;
} Names;

static int is_global_name(const Program *prog, const char *name)
{
    int i, k;

    for (i = 0; i < prog->nconsts; i++)
        if (strcmp(prog->consts[i].name, name) == 0) return 1;
    for (i = 0; i < prog->nstructs; i++)
        if (strcmp(prog->structs[i].name, name) == 0) return 1;
    for (i = 0; i < prog->ndatas; i++)
        if (strcmp(prog->datas[i].name, name) == 0) return 1;
    for (i = 0; i < prog->nbufs; i++)
        if (strcmp(prog->bufs[i].name, name) == 0) return 1;
    for (i = 0; i < prog->ntexts; i++)
        if (strcmp(prog->texts[i].name, name) == 0) return 1;
    for (i = 0; i < prog->ndecls; i++)
        if (strcmp(prog->decls[i].name, name) == 0) return 1;
    for (i = 0; i < prog->nsys; i++)    /* call write(...): jp10 check says it */
        if (strcmp(prog->sys[i].name, name) == 0) return 1;
    for (k = 0; k < prog->nlibs; k++)
        for (i = 0; i < prog->libs[k]->ndecls; i++)
            if (prog->libs[k]->decls[i].is_public
                && strcmp(prog->libs[k]->decls[i].name, name) == 0)
                return 1;
    return 0;
}

static int is_local_name(const FuncDef *f, const char *name)
{
    const Decl *d;
    int i;

    if (f == NULL)
        return 0;
    d = f->decl;
    for (i = 0; i < f->nregs; i++)
        if (strcmp(f->regs[i].name, name) == 0) return 1;
    for (i = 0; i < f->nstack; i++)
        if (strcmp(f->stack[i].name, name) == 0) return 1;
    if (d == NULL)
        return 0;
    for (i = 0; i < d->nparams; i++)
        if (strcmp(d->params[i].name, name) == 0) return 1;
    return d->result_name != NULL && strcmp(d->result_name, name) == 0;
}

static void name_missing(Names *n, const char *name, int line)
{
    char *key = textf("%d %s", line, name);
    int i;

    for (i = 0; i < n->nseen; i++)
        if (strcmp(n->seen[i], key) == 0)
            return;
    n->seen = xrealloc(n->seen, (size_t)(n->nseen + 1) * sizeof *n->seen);
    n->seen[n->nseen++] = key;
    fprintf(n->out, "%s:%d: %s\n", n->prog->src->path, line, name);
}

static void name_used(Names *n, const char *name, int line)
{
    if (name == NULL || is_reserved_word(name) || reg_lookup(name) != REG_NONE)
        return;
    if (!is_local_name(n->func, name) && !is_global_name(n->prog, name))
        name_missing(n, name, line);
}

static void names_in_type(Names *n, const Type *t, int line);

static void names_in_expr(Names *n, const Expr *e, int line)
{
    if (e == NULL)
        return;
    if (e->kind == E_NAME || e->kind == E_LEN)
        name_used(n, e->name, e->line != 0 ? e->line : line);
    if (e->kind == E_SIZEOF)
        names_in_type(n, e->type, e->line != 0 ? e->line : line);
    if (e->kind == E_OFFSETOF)
        name_used(n, e->name, e->line != 0 ? e->line : line);
    names_in_expr(n, e->a, line);
    names_in_expr(n, e->b, line);
}

static void names_in_type(Names *n, const Type *t, int line)
{
    if (t == NULL)
        return;
    if (t->letter == 's')
        name_used(n, t->sname, t->line != 0 ? t->line : line);
    if (t->letter == 'a')
        names_in_expr(n, t->count_expr, line);
    if (t->to != NULL)
        names_in_type(n, t->to, line);
}

static void names_in_arg(Names *n, const Arg *a, int line)
{
    int i;

    if (a == NULL)
        return;
    if (a->line != 0)
        line = a->line;
    switch (a->kind) {
    case A_NAME:
    case A_LEN:
    case A_BYTES:
        name_used(n, a->name, line);
        break;
    default:
        break;
    }
    for (i = 0; i < a->npath; i++)
        if (a->path[i].is_index)
            names_in_arg(n, a->path[i].index, a->path[i].line);
    names_in_expr(n, a->expr, line);
    names_in_arg(n, a->index, line);
    names_in_type(n, a->as_type, line);
    names_in_expr(n, a->cols, line);
}

/* The starting values of a variable, and never the name of a field. */
static void names_in_value(Names *n, const DataValue *v)
{
    int i;

    if (!v->in_braces)
        names_in_arg(n, &v->arg, v->line);
    for (i = 0; i < v->nvalues; i++)
        names_in_value(n, &v->values[i]);
}

static void names_in_block(Names *n, const Block *b);

static void names_in_cond(Names *n, const Cond *c)
{
    int i;

    if (c == NULL)
        return;
    if (c->kind == C_TEST) {
        for (i = 0; i < 2; i++) {
            if (c->call[i] != NULL)
                names_in_block(n, c->call[i]);
            else
                names_in_arg(n, i == 0 ? &c->left : &c->right, c->line);
        }
    }
    for (i = 0; i < c->nkids; i++)
        names_in_cond(n, c->kids[i]);
}

static void names_in_block(Names *n, const Block *b)
{
    int i, j;

    for (i = 0; i < b->n; i++) {
        const Stmt *s = &b->stmts[i];

        switch (s->kind) {
        case S_CALL:
            if (s->is_ask && find_syscall((Program *)n->prog, s->callee) == NULL)
                name_missing(n, s->callee, s->line);
            else if (!s->is_ask && strcmp(s->callee, "print") != 0
                     && strcmp(s->callee, "eprint") != 0)
                name_used(n, s->callee, s->line);
            for (j = 0; j < s->nargs; j++)
                names_in_arg(n, &s->args[j], s->line);
            if (s->has_dest)
                names_in_arg(n, &s->dest, s->line);
            names_in_type(n, s->result_as, s->line);
            break;
        case S_OP:
            for (j = 0; j < s->nops; j++)
                names_in_arg(n, &s->ops[j], s->line);
            for (j = 0; j < 2; j++)
                if (s->has_answer[j])
                    names_in_arg(n, &s->answer[j], s->line);
            break;
        case S_IF:
            names_in_cond(n, s->cond);
            break;
        case S_RETURN:
            if (s->has_value)
                names_in_arg(n, &s->value, s->line);
            break;
        case S_ASM:
            for (j = 0; j < s->asm_decl->nuses; j++)
                name_used(n, s->asm_decl->uses[j].name, s->asm_decl->uses[j].line);
            for (j = 0; j < s->asm_decl->nchange_vars; j++)
                name_used(n, s->asm_decl->change_vars[j].name,
                          s->asm_decl->change_vars[j].line);
            break;
        default:
            break;
        }
        names_in_block(n, &s->body);
        names_in_block(n, &s->other);
    }
}

void names_report(const Program *prog, FILE *out)
{
    Names n;
    int i, j;

    memset(&n, 0, sizeof n);
    n.prog = prog;
    n.out = out;

    /* The top: types, sums, and the lists of each declaration. */
    for (i = 0; i < prog->nconsts; i++)
        if (prog->consts[i].file == NULL)
            names_in_arg(&n, &prog->consts[i].value, prog->consts[i].line);
    for (i = 0; i < prog->nstructs; i++)
        for (j = 0; j < prog->structs[i].nfields; j++)
            names_in_type(&n, prog->structs[i].fields[j].type, prog->structs[i].fields[j].line);
    for (i = 0; i < prog->ndatas; i++) {
        names_in_type(&n, prog->datas[i].type, prog->datas[i].line);
        names_in_value(&n, &prog->datas[i].value);
    }
    for (i = 0; i < prog->nbufs; i++)
        names_in_type(&n, prog->bufs[i].type, prog->bufs[i].line);
    for (i = 0; i < prog->ndecls; i++) {
        const Decl *d = &prog->decls[i];

        for (j = 0; j < d->nparams; j++)
            names_in_type(&n, d->params[j].type, d->params[j].line);
        if (d->has_result)
            names_in_type(&n, d->result_type, d->result_line);
        for (j = 0; j < d->nuses; j++)
            name_used(&n, d->uses[j].name, d->uses[j].line);
        for (j = 0; j < d->nchange_vars; j++)
            name_used(&n, d->change_vars[j].name, d->change_vars[j].line);
    }

    /* Each function: its declaration, its regs and stack, its body. */
    for (i = 0; i < prog->nfuncs; i++) {
        FuncDef *f = &prog->funcs[i];

        for (j = 0; j < prog->ndecls; j++)
            if (strcmp(prog->decls[j].name, f->name) == 0)
                f->decl = &prog->decls[j];
        if (f->decl == NULL)
            name_used(&n, f->name, f->line);
        n.func = f;
        for (j = 0; j < f->nregs; j++)
            names_in_type(&n, f->regs[j].type, f->regs[j].line);
        for (j = 0; j < f->nstack; j++)
            names_in_type(&n, f->stack[j].type, f->stack[j].line);
        names_in_block(&n, &f->body);
        n.func = NULL;
    }
}

/* ------------------------------------------------------------------ */
/* jp10 where: the declaration a name refers to                       */
/* ------------------------------------------------------------------ */

/*
 * For the editor's jump key (stage 6): the name NAME, used on LINE,
 * means what?  The names of the function holding LINE come first (its
 * arguments, result, regs and stack), then the program's own, then the
 * system calls and their constants, then the libraries' public
 * functions.  Prints "FILE:LINE", or "-" when nothing declares it.
 *
 * A second line, "free" and a list, gives the registers no name of the
 * function holding LINE uses, for the declare key's regs entries.
 */
static void where_found(const Program *prog, int line, const char *name, FILE *out);

void where_report(const Program *prog, int line, const char *name, FILE *out)
{
    int i, k, r;

    where_found(prog, line, name, out);
    for (i = 0; i < prog->nfuncs; i++) {
        const FuncDef *f = &prog->funcs[i];
        int used[REG_COUNT] = { 0 };

        if (line < f->line || line > f->end_line)
            continue;
        used[RSP] = 1;
        for (k = 0; k < f->nregs; k++)
            used[f->regs[k].reg] = 1;
        for (k = 0; k < prog->ndecls; k++) {
            const Decl *d = &prog->decls[k];
            int p;

            if (strcmp(d->name, f->name) != 0)
                continue;
            for (p = 0; p < d->nparams; p++)
                used[d->params[p].reg] = 1;
            if (d->has_result && d->result_name != NULL)
                used[d->result_reg] = 1;
        }
        fprintf(out, "free\t");
        for (r = 0, k = 0; r < REG_COUNT; r++)
            if (!used[r])
                fprintf(out, "%s%s", k++ ? " " : "", reg_names[r]);
        fprintf(out, "\n");
    }
}

static void where_found(const Program *prog, int line, const char *name, FILE *out)
{
    const char *path = prog->src->path;
    int i, k;

#define FOUND(file, at) do { fprintf(out, "%s:%d\n", (file), (at)); return; } while (0)
    for (i = 0; i < prog->nfuncs; i++) {
        const FuncDef *f = &prog->funcs[i];
        const Decl *d = NULL;

        if (line < f->line || line > f->end_line)
            continue;
        for (k = 0; k < prog->ndecls; k++)
            if (strcmp(prog->decls[k].name, f->name) == 0)
                d = &prog->decls[k];
        for (k = 0; k < f->nregs; k++)
            if (strcmp(f->regs[k].name, name) == 0) FOUND(path, f->regs[k].line);
        for (k = 0; k < f->nstack; k++)
            if (!f->stack[k].hidden && strcmp(f->stack[k].name, name) == 0)
                FOUND(path, f->stack[k].line);
        if (d != NULL) {
            for (k = 0; k < d->nparams; k++)
                if (strcmp(d->params[k].name, name) == 0) FOUND(path, d->params[k].line);
            if (d->result_name != NULL && strcmp(d->result_name, name) == 0)
                FOUND(path, d->result_line);
        }
    }
    for (i = 0; i < prog->nconsts; i++)
        if (strcmp(prog->consts[i].name, name) == 0)
            FOUND(prog->consts[i].file != NULL ? prog->consts[i].file : path,
                  prog->consts[i].line);
    for (i = 0; i < prog->nstructs; i++)
        if (strcmp(prog->structs[i].name, name) == 0) FOUND(path, prog->structs[i].line);
    for (i = 0; i < prog->ndatas; i++)
        if (strcmp(prog->datas[i].name, name) == 0) FOUND(path, prog->datas[i].line);
    for (i = 0; i < prog->nbufs; i++)
        if (strcmp(prog->bufs[i].name, name) == 0) FOUND(path, prog->bufs[i].line);
    for (i = 0; i < prog->ntexts; i++)
        if (strcmp(prog->texts[i].name, name) == 0) FOUND(path, prog->texts[i].line);
    for (i = 0; i < prog->ndecls; i++)
        if (prog->decls[i].lib == NULL && strcmp(prog->decls[i].name, name) == 0)
            FOUND(prog->decls[i].file != NULL ? prog->decls[i].file : path, prog->decls[i].line);
    for (i = 0; i < prog->nsys; i++)
        if (strcmp(prog->sys[i].name, name) == 0)
            FOUND(prog->sys[i].file, prog->sys[i].line);
    for (k = 0; k < prog->nlibs; k++)
        for (i = 0; i < prog->libs[k]->ndecls; i++)
            if (prog->libs[k]->decls[i].is_public
                && strcmp(prog->libs[k]->decls[i].name, name) == 0)
                FOUND(prog->libs[k]->decls[i].file, prog->libs[k]->decls[i].line);
#undef FOUND
    fprintf(out, "-\n");
}

/* ------------------------------------------------------------------ */
/* jp10 regs: where the debugger finds each function's numbers        */
/* ------------------------------------------------------------------ */

/*
 * Before the lines, jp10 regs gives, for each function of the program:
 *
 *   stackat FUNC NAME TYPE OFFSET   a stack number or pointer, OFFSET
 *                                   bytes from the frame's CFA (gdb's
 *                                   "frame at"): the stack pointer on entry
 *                                   is 8 below it, the frame lies under that
 *   data FUNC NAME TYPE SYMBOL      a number or pointer in data that the
 *                                   function uses or changes (start, and
 *                                   functions that never return: every one)
 *
 * Arrays and structs are left out: they are not one value.
 */
static int one_value(const Type *t)
{
    return t != NULL && (t->letter == 'i' || t->letter == 'u' || t->letter == '*');
}

void regs_places(const Program *prog, const Lowered *low, FILE *out)
{
    int i, k, j;

    for (i = 0; i < prog->nfuncs; i++) {
        const FuncDef *f = &prog->funcs[i];
        const LFunc *lf = NULL;
        const Decl *d = NULL;

        for (k = 0; k < low->nfuncs; k++) {
            /* a library's private functions are lib.name in the output */
            const char *n = low->funcs[k].name, *dot = strchr(n, '.');

            if (low->funcs[k].file == 1
                && (strcmp(n, f->name) == 0 || (dot != NULL && strcmp(dot + 1, f->name) == 0)))
                lf = &low->funcs[k];
        }
        for (k = 0; k < prog->ndecls; k++)
            if (strcmp(prog->decls[k].name, f->name) == 0)
                d = &prog->decls[k];
        if (lf == NULL || d == NULL)
            continue;
        for (k = 0; k < f->nstack; k++) {
            const BufEntry *b = &f->stack[k];

            if (b->hidden || !one_value(b->type))
                continue;
            fprintf(out, "stackat\t%s\t%s\t%s\t%lld\n", f->name, b->name, type_text(b->type),
                    -8 - (long long)lf->frame + lf->stack_base + b->offset);
        }
        for (k = 0; k < prog->ndatas; k++) {
            const DataEntry *v = &prog->datas[k];
            int used = d->never_returns || strcmp(f->name, "start") == 0;

            if (!one_value(v->type))
                continue;
            for (j = 0; j < d->nuses && !used; j++)
                used = strcmp(d->uses[j].name, v->name) == 0;
            for (j = 0; j < d->nchange_vars && !used; j++)
                used = strcmp(d->change_vars[j].name, v->name) == 0;
            /* a library's private data is lib.name in the output; public
             * names, and other libraries' public names, keep their own */
            if (used) {
                int plain = !prog->is_library || v->is_public || v->lib != NULL;

                fprintf(out, "data\t%s\t%s\t%s\t%s%s%s\n", f->name, v->name, type_text(v->type),
                        plain ? "" : prog->name, plain ? "" : ".", v->name);
            }
        }
    }
}

/* ------------------------------------------------------------------ */
/* jp10 public LIBRARY (stage 9)                                      */
/* ------------------------------------------------------------------ */

static void public_text(FILE *out, const char *bytes, int len)
{
    int i;

    fputc('"', out);
    for (i = 0; i < len; i++) {
        unsigned char c = (unsigned char)bytes[i];

        if (c == '"' || c == '\\')
            fprintf(out, "\\%c", c);
        else if (c == '\n')
            fputs("\\n", out);
        else if (c == '\t')
            fputs("\\t", out);
        else if (c < 32 || c >= 127)
            fprintf(out, "\\x%02x", c);
        else
            fputc(c, out);
    }
    fputc('"', out);
}

/* Is name a public variable (data or buffers) of this library itself? */
static int own_public_var(const Program *prog, const char *name)
{
    int i;

    for (i = 0; i < prog->ndatas; i++)
        if (strcmp(prog->datas[i].name, name) == 0)
            return prog->datas[i].is_public && prog->datas[i].lib == NULL;
    for (i = 0; i < prog->nbufs; i++)
        if (strcmp(prog->bufs[i].name, name) == 0)
            return prog->bufs[i].is_public && prog->bufs[i].lib == NULL;
    return 0;
}

/*
 * Every public declaration of a library, one to a line, in one form: the
 * same declaration always gives the same line, however it is laid out.
 * A function gives its registers and types, not its parameters' names;
 * the registers in its changes in register order; and of the variables
 * it uses and changes, only the library's public ones, since a caller
 * never lists the private ones (chapter 5).
 */
static int by_text(const void *a, const void *b)
{
    return strcmp(*(const char *const *)a, *(const char *const *)b);
}

/* asks, in the order of the alphabet */
static void public_asks(const Decl *d, FILE *out)
{
    const char **names = xmalloc((size_t)d->nasks * sizeof *names + 1);
    int i;

    for (i = 0; i < d->nasks; i++)
        names[i] = d->asks[i].name;
    if (d->nasks > 0)
        qsort(names, (size_t)d->nasks, sizeof *names, by_text);
    for (i = 0; i < d->nasks; i++)
        fprintf(out, "%s%s", i == 0 ? " asks " : ", ", names[i]);
    free(names);
}

void public_report(Program *prog, FILE *out)
{
    int i, j, r;

    for (i = 0; i < prog->nconsts; i++) {
        ConstEntry *c = &prog->consts[i];

        if (!c->is_public || c->lib != NULL)
            continue;
        if (c->is_decimal) {
            fprintf(out, "const %s = %s%s\n", c->name, c->negative ? "-" : "", c->dtext);
        } else {
            const_value(prog, c);
            fprintf(out, "const %s = %s%llu\n", c->name, c->negative ? "-" : "", c->number);
        }
    }
    for (i = 0; i < prog->nstructs; i++) {
        StructDef *s = &prog->structs[i];

        if (!s->is_public || s->lib != NULL)
            continue;
        if (s->opaque) {
            fprintf(out, "struct %s\n", s->name);
            continue;
        }
        layout_struct(prog, s);
        fprintf(out, "struct %s {", s->name);
        for (j = 0; j < s->nfields; j++)
            fprintf(out, "%s %s: %s", j ? "," : "", s->fields[j].name,
                    type_name(s->fields[j].type));
        fprintf(out, " }\n");
    }
    for (i = 0; i < prog->ndatas; i++)
        if (prog->datas[i].is_public && prog->datas[i].lib == NULL)
            fprintf(out, "data %s : %s\n", prog->datas[i].name, type_name(prog->datas[i].type));
    for (i = 0; i < prog->nbufs; i++)
        if (prog->bufs[i].is_public && prog->bufs[i].lib == NULL)
            fprintf(out, "buffers %s : %s\n", prog->bufs[i].name, type_name(prog->bufs[i].type));
    for (i = 0; i < prog->ntexts; i++) {
        TextEntry *t = &prog->texts[i];

        if (!t->is_public || t->lib != NULL)
            continue;
        fprintf(out, "text %s = ", t->name);
        public_text(out, t->bytes, t->len);
        fputc('\n', out);
    }
    for (i = 0; i < prog->ndecls; i++) {
        Decl *d = &prog->decls[i];
        int first = 1;

        if (!d->is_public || d->lib != NULL)
            continue;
        fprintf(out, "%s %s(", d->is_c ? "c" : d->is_callback ? "callback" : "function", d->name);
        for (j = 0; j < d->nparams; j++) {
            const Param *pa = &d->params[j];

            fprintf(out, "%s", j ? ", " : "");
            if (!d->is_c && pa->reg != REG_NONE)
                fprintf(out, "%s: ", reg_names[pa->reg]);
            fprintf(out, "%s", type_name(pa->type));
            if (pa->length_of >= 0)
                fprintf(out, " = %s.len", d->params[pa->length_of].name);
        }
        if (d->varargs)
            fprintf(out, "%s...", d->nparams ? ", " : "");
        fprintf(out, ")");
        if (d->never_returns)
            fprintf(out, " returns never");
        else if (d->has_result)
            fprintf(out, d->is_c ? " returns %s%s" : " returns %s: %s",
                    d->is_c ? "" : reg_names[d->result_reg], type_name(d->result_type));
        if (!d->is_c) {
            for (r = 0; r < REG_COUNT; r++)
                for (j = 0; j < d->nchanges; j++)
                    if (d->changes[j] == (Reg)r) {
                        fprintf(out, "%s%s", first ? " changes " : ", ", reg_names[r]);
                        first = 0;
                        break;
                    }
            for (j = 0; j < d->nchange_vars; j++)
                if (own_public_var(prog, d->change_vars[j].name)) {
                    fprintf(out, "%s%s", first ? " changes " : ", ", d->change_vars[j].name);
                    first = 0;
                }
            first = 1;
            for (j = 0; j < d->nuses; j++)
                if (own_public_var(prog, d->uses[j].name)) {
                    fprintf(out, "%s%s", first ? " uses " : ", ", d->uses[j].name);
                    first = 0;
                }
            public_asks(d, out);
        }
        fputc('\n', out);
    }
}

/*
 * parse.c - step 2: build the program as a tree.
 *
 * Stage 4 understands this much of a source file:
 *
 *   program NAME
 *
 *   const   NAME = 100                 (a sum of numbers, characters,
 *           SIZE = sizeof(Item) * 4     consts, NAME.len and sizeof)
 *   struct  Item { id: u32, flags: u32 }
 *   data    NAME : i64 = 0             (numbers, and pointers that start 0)
 *   buffers buf : u8[64]               (anything; starts as zeros)
 *   text    NAME = "string"
 *
 *   functions
 *       add_tax(rdi price: i64)        (arguments: register, name, type)
 *           returns rax result: i64    (with or without a name)
 *           uses    rate
 *           changes rdi, sales
 *       start()
 *
 *   code
 *   function add_tax { ... }
 *   function start {
 *       regs  r12 n : i64              (once, at the top; two names may
 *             r12 m : u8                share a register)
 *       stack digits : u8[24]          (once, at the top, before or after regs)
 *
 *       mov 1, n                       (an instruction, maybe with via REG)
 *       fit big, small
 *       je { ... } else { ... }        (a jump skips a block)
 *       jle loop outer { ... } jg      (a loop, with jumps before and after)
 *       je break outer                 (break and continue, with a jump or not)
 *       if a = 1 || (b < 2 && c > 3) { ... } else { ... }
 *       if a = 1 { ... } else if a = 2 { ... }     (exactly else { if })
 *       call NAME(argument, ...)
 *       mov NAME(argument, ...), place (keep the result)
 *       return  or  return VALUE
 *       preserve rcx, rdx  /  restore  /  restore except rax
 *       preserve rcx { ... }
 *       lea items[i].flags, p          (an address)
 *       mov p[2].size as i32, n        (places: fields, items; as)
 *       asm reads rdi returns rax changes rcx {
 *           raw GAS lines              (read.c keeps them as they are)
 *       }
 *   }
 *
 * Each section after the first entry continues on the lines below.
 * Words that belong to later stages are refused with "not supported yet".
 *
 * The same file also reads the declarations file of system calls, in the
 * form chapter 5 gives:
 *
 *   syscall 1 write(rdi fd: i32, rsi buf: reads *u8, rdx len: i64 = buf.len)
 *       returns rax i64
 *       changes rcx, r11
 *
 *   syscall 60 exit(rdi status: i32)
 *       returns never
 */
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "jp10.h"

typedef struct {
    const TokenList *toks;
    int pos;
    const char *path;
    int public_entry;   /* the entry being read was marked public (stage 7) */
    const Source *src;  /* the file's lines, for a link line; NULL for the
                           declarations file */
    int depth;          /* blocks, parentheses and signs that are open here */
} Parser;

/* Something is depth deep here: is that too much? */
static void check_depth(const Parser *p, int line, int depth)
{
    if (depth > MAX_DEPTH)
        error_at(p->path, line, "this is nested more than %d deep\n"
                 "Blocks, parentheses, signs and the operators of a sum count together.  Move "
                 "some of it to a function or a constant of its own.", MAX_DEPTH);
}

/* One more is open, until p->depth goes down again. */
static void deeper(Parser *p, int line)
{
    check_depth(p, line, ++p->depth);
}

/* ------------------------------------------------------------------ */
/* Looking at tokens                                                  */
/* ------------------------------------------------------------------ */

static Token *peek(Parser *p)
{
    return &p->toks->tok[p->pos];
}

static Token *peek_at(Parser *p, int ahead)
{
    int i = p->pos + ahead;

    if (i >= p->toks->count)
        i = p->toks->count - 1;     /* the T_EOF token */
    return &p->toks->tok[i];
}

static Token *next(Parser *p)
{
    Token *t = &p->toks->tok[p->pos];

    if (t->kind != T_EOF)
        p->pos++;
    return t;
}

static int is_word(const Token *t, const char *word)
{
    return t->kind == T_WORD && strcmp(t->text, word) == 0;
}

/* A one-character sign such as ( or =.  (Two-character signs such as
 * <= are not matched by their first character.) */
static int is_punct(const Token *t, char c);

/* ask NAME, and not something named ask, which is no word of the language.  A
 * word JP10 keeps, such as as or via, is no NAME. */
static int at_ask(Parser *p)
{
    return is_word(peek(p), "ask") && peek_at(p, 1)->kind == T_WORD
           && !is_reserved_word(peek_at(p, 1)->text);
}

/* An asks line, and not a function named asks */
static int at_asks(Parser *p)
{
    return is_word(peek(p), "asks") && !is_punct(peek_at(p, 1), '(');
}

static int is_punct(const Token *t, char c)
{
    return t->kind == T_PUNCT && t->text[0] == c && t->text[1] == '\0';
}

static int at_line_end(Parser *p)
{
    return peek(p)->kind == T_NEWLINE || peek(p)->kind == T_EOF;
}

static void skip_newlines(Parser *p)
{
    while (peek(p)->kind == T_NEWLINE)
        next(p);
}

/* How a token is named in an error message. */
static const char *describe(const Token *t)
{
    static char buf[300];

    switch (t->kind) {
    case T_NEWLINE: return "the end of the line";
    case T_EOF:     return "the end of the file";
    case T_STRING:  return "a string";
    case T_RAW:     return "a line of GAS";
    case T_NUMBER:  snprintf(buf, sizeof buf, "the number %s", t->text); return xstrdup(buf);
    case T_DECIMAL: snprintf(buf, sizeof buf, "the decimal %s", t->text); return xstrdup(buf);
    case T_PUNCT:   snprintf(buf, sizeof buf, "'%s'", t->text); return xstrdup(buf);
    case T_WORD:    snprintf(buf, sizeof buf, "'%s'", t->text); return xstrdup(buf);
    }
    return "something unexpected";
}

/* The line must end here.  'after' says what came before, for the message. */
static void expect_line_end(Parser *p, const char *after, const char *hint)
{
    Token *t = peek(p);

    if (!at_line_end(p))
        error_at(p->path, t->line, "expected the end of the line after %s, found %s\n%s",
                 after, describe(t), hint);
    next(p);
}

/* ------------------------------------------------------------------ */
/* Words JP10 knows                                                   */
/* ------------------------------------------------------------------ */

/* Defined with the declarations file, below. */
static Type *parse_type(Parser *p, int allow_reads);
static Type *new_type(char letter, int bits);
static Reg parse_reg(Parser *p, const char *what, const char *hint);
static int reg_range(Parser *p, Reg r, int line, Reg *list);
static const Reg syscall_arg_regs[MAX_SYSCALL_PARAMS];

/* A system call takes and returns numbers and pointers to numbers:
 * the declarations file has no structs. */
static void syscall_type(Parser *p, const Decl *d, const Type *ty)
{
    const Type *t = ty;

    if (!d->is_syscall)
        return;
    while (t->letter == '*')
        t = t->to;
    if (t->letter == 's')
        error_at(p->path, t->line, "expected a type, found '%s'\n"
                 "Types are i8 i16 i32 i64, u8 u16 u32 u64, or a pointer such as *u8.",
                 t->sname);
    if (t->letter == 'a')
        error_at(p->path, t->line, "a system call cannot take an array\n"
                 "Take a pointer to its items, such as *u8.");
    if (t->letter == 'f' && ty->letter == 'f')
        error_at(p->path, t->line, "a system call takes and gives whole numbers and pointers, "
                 "not f%d\n"
                 "Linux passes everything in whole-number registers.", t->bits);
}

static int in_list(const char *const *list, const char *word)
{
    int i;

    for (i = 0; list[i] != NULL; i++)
        if (strcmp(list[i], word) == 0)
            return 1;
    return 0;
}

/* The instructions of stage 2, and how many operands each takes. */
static const char *const one_operand_ops[] = { "inc", "dec", "neg", "not", NULL };
static const char *const two_operand_ops[] = {
    "mov", "add", "sub", "and", "or", "xor", "cmp", "test",
    "shl", "shr", "sar", "rol", "ror", "imul", "fit", "lea", "div", "idiv",
    /* decimals (stage 8) */
    "addsd", "subsd", "mulsd", "divsd", "sqrtsd", "ucomisd",
    "addss", "subss", "mulss", "divss", "sqrtss", "ucomiss",
    "cvtsi2sd", "cvtsi2ss", "cvtss2sd", "cvtsd2ss", NULL
};

/* Real instructions JP10 leaves out on purpose, and what to write. */
static const char *const instead_of[][2] = {
    { "cvttsd2si", "fit x, n: it drops the fraction, stores it only if it fits, and a je "
                   "or jne must follow.  Not a number never fits." },
    { "cvttss2si", "fit x, n: it drops the fraction, stores it only if it fits, and a je "
                   "or jne must follow.  Not a number never fits." },
    { "cvtsd2si", "fit x, n, which drops the fraction and checks the result." },
    { "cvtss2si", "fit x, n, which drops the fraction and checks the result." },
    { "ud2", "trap, which is that instruction." },
    { NULL, NULL }
};

/* The jumps of JP10 (chapter 4). */
static const char *const jump_words[] = {
    "je", "jne", "jz", "jnz", "jl", "jle", "jg", "jge",
    "jb", "jbe", "ja", "jae", "jo", "jno", "jp", "jnp", NULL
};

/* Processor jumps that are not part of JP10. */
static const char *const foreign_jumps[] = {
    "jmp", "js", "jns", "jc", "jnc", "jpe", "jpo", "jna", "jnae", "jnb", "jnbe",
    "jnl", "jnle", "jng", "jnge", "jecxz", "jrcxz", "jcxz", NULL
};

/* Instructions lib/bitops has a function for: what to do, and the call.  No
 * word here is reserved, so a program may use one as a name of its own. */
static const char *const bit_ops[][3] = {
    { "bt", "test a bit", "bit_test(x, bit), n" },
    { "bts", "set a bit", "bit_set(x, bit), x" },
    { "btr", "clear a bit", "bit_clear(x, bit), x" },
    { "btc", "flip a bit", "bit_flip(x, bit), x" },
    { "popcnt", "count the 1 bits", "count_bits(x), n" },
    { "lzcnt", "count the zeros above the highest 1", "leading_zeros(x), n" },
    { "tzcnt", "count the zeros below the lowest 1", "trailing_zeros(x), n" },
    { NULL, NULL, NULL }
};

const char *instead_text(const char *word)
{
    int i;

    for (i = 0; instead_of[i][0] != NULL; i++)
        if (strcmp(instead_of[i][0], word) == 0)
            return instead_of[i][1];
    return NULL;
}

/* Other words JP10 keeps for itself. */
static const char *const keywords[] = {
    "program", "const", "struct", "data", "buffers", "text", "functions", "code",
    "function", "regs", "call", "loop", "if", "else", "break", "continue", "via",
    "use", "returns", "uses", "changes", "never", "reads", "syscall", "except", "_",
    "sizeof", "as", "return", "preserve", "restore", "stack", "asm", "library", "public",
    "callback", "offsetof", "trap",
    "cvttsd2si", "cvttss2si", "cvtsd2si", "cvtss2si", "ud2", NULL
};

/* The lists above, for jp10 instructions. */
const char *const *word_list(WordList which)
{
    switch (which) {
    case W_ONE_OPERAND: return one_operand_ops;
    case W_TWO_OPERANDS: return two_operand_ops;
    case W_JUMPS: return jump_words;
    case W_FOREIGN_JUMPS: return foreign_jumps;
    case W_KEYWORDS: return keywords;
    }
    return NULL;
}

int is_reserved_word(const char *word)
{
    return in_list(keywords, word) || in_list(one_operand_ops, word)
        || in_list(two_operand_ops, word) || in_list(jump_words, word)
        || in_list(foreign_jumps, word)
        || reg_lookup(word) != REG_NONE;
}

/* Says which function of lib/bitops does what the word is for, if one does. */
static void no_bit_op(Parser *p, const Token *t)
{
    int i;

    for (i = 0; bit_ops[i][0] != NULL; i++)
        if (strcmp(bit_ops[i][0], t->text) == 0)
            error_at(p->path, t->line, "%s is not part of JP10\n"
                     "To %s of x, a u64, write use bitops after the first line, "
                     "and then mov %s.", t->text, bit_ops[i][1], bit_ops[i][2]);
}

static int is_jump_word(const Token *t)
{
    return t->kind == T_WORD && in_list(jump_words, t->text);
}

/* Words that start a new part of the file, and so end the one before. */
static int starts_new_part(const Token *t)
{
    if (t->kind != T_WORD)
        return 0;
    return is_word(t, "program") || is_word(t, "use") || is_word(t, "const")
        || is_word(t, "struct") || is_word(t, "buffers")
        || is_word(t, "data") || is_word(t, "text") || is_word(t, "functions")
        || is_word(t, "code") || is_word(t, "function");
}

/* ------------------------------------------------------------------ */
/* Operands                                                           */
/* ------------------------------------------------------------------ */

/* ------------------------------------------------------------------ */
/* Constant sums (chapter 3)                                          */
/* ------------------------------------------------------------------ */

static Expr *new_expr(ExprKind kind, int line)
{
    Expr *e = xmalloc(sizeof *e);

    memset(e, 0, sizeof *e);
    e->kind = kind;
    e->line = line;
    return e;
}

static Expr *parse_sum(Parser *p);

/* An operator or a sign, now that what it works on is read. */
static Expr *join(Parser *p, Expr *op, Expr *a, Expr *b)
{
    op->a = a;
    op->b = b;
    op->depth = a->depth + 1;
    if (b != NULL && b->depth >= op->depth)
        op->depth = b->depth + 1;
    check_depth(p, op->line, p->depth + op->depth);
    return op;
}

/* A number, a constant, name.len, sizeof(T), offsetof(S, f), -x, or ( sum ) */
static Expr *parse_term_expr(Parser *p)
{
    Token *t = next(p);
    Expr *e;

    if (is_punct(t, '-')) {
        deeper(p, t->line);
        e = parse_term_expr(p);
        p->depth--;
        return join(p, new_expr(E_NEG, t->line), e, NULL);
    }
    if (is_punct(t, '(')) {
        deeper(p, t->line);
        e = parse_sum(p);
        p->depth--;
        t = next(p);
        if (!is_punct(t, ')'))
            error_at(p->path, t->line, "expected ) to close the sum, found %s\n"
                     "Each ( needs a ).", describe(t));
        return e;
    }
    if (t->kind == T_NUMBER) {
        e = new_expr(E_NUM, t->line);
        e->value = t->value;
        e->text = t->text;
        return e;
    }
    if (t->kind == T_DECIMAL)
        error_at(p->path, t->line, "a decimal cannot be part of a sum\n"
                 "Write the value itself, such as 0.25.  Sums of decimal constants wait "
                 "until a program needs them.");
    if (is_word(t, "sizeof")) {
        Token *u = next(p);

        if (!is_punct(u, '('))
            error_at(p->path, u->line, "expected ( after sizeof, found %s\n"
                     "Write it as: sizeof(Item)", describe(u));
        e = new_expr(E_SIZEOF, t->line);
        deeper(p, t->line);
        e->type = parse_type(p, 0);
        p->depth--;
        if (e->type->count_expr != NULL)
            e->depth = e->type->count_expr->depth + 1;
        u = next(p);
        if (!is_punct(u, ')'))
            error_at(p->path, u->line, "expected ) after the type, found %s\n"
                     "sizeof takes a type, as in: sizeof(Item)", describe(u));
        return e;
    }
    if (is_word(t, "offsetof")) {
        Token *u = next(p);

        if (!is_punct(u, '('))
            error_at(p->path, u->line, "expected ( after offsetof, found %s\n"
                     "Write it as: offsetof(Item, size)", describe(u));
        e = new_expr(E_OFFSETOF, t->line);
        u = next(p);
        if (u->kind != T_WORD)
            error_at(p->path, u->line, "expected the name of a struct after offsetof(, found %s\n"
                     "offsetof takes a struct and one of its fields, as in: offsetof(Item, size)",
                     describe(u));
        e->name = u->text;
        u = next(p);
        if (!is_punct(u, ','))
            error_at(p->path, u->line, "expected , after the struct's name, found %s\n"
                     "offsetof takes a struct and one of its fields, as in: offsetof(Item, size)",
                     describe(u));
        u = next(p);
        if (u->kind != T_WORD)
            error_at(p->path, u->line, "expected the name of a field, found %s\n"
                     "offsetof takes a struct and one of its fields, as in: offsetof(Item, size)",
                     describe(u));
        e->field = u->text;
        u = next(p);
        if (!is_punct(u, ')'))
            error_at(p->path, u->line, "expected ) after the field, found %s\n"
                     "offsetof takes one field, as in: offsetof(Item, size)", describe(u));
        return e;
    }
    if (t->kind == T_WORD) {
        if (is_punct(peek(p), '.') && is_word(peek_at(p, 1), "len")) {
            next(p);
            next(p);
            e = new_expr(E_LEN, t->line);
            e->name = t->text;
            return e;
        }
        e = new_expr(E_NAME, t->line);
        e->name = t->text;
        return e;
    }
    error_at(p->path, t->line, "expected a number or a constant, found %s\n"
             "A sum is made of numbers, constants, name.len, sizeof(TYPE) and "
             "offsetof(STRUCT, field).",
             describe(t));
    return NULL;
}

static Expr *parse_product(Parser *p)
{
    Expr *e = parse_term_expr(p);

    while (is_punct(peek(p), '*') || is_punct(peek(p), '/')) {
        Token *t = next(p);
        Expr *op = new_expr(t->text[0] == '*' ? E_MUL : E_DIV, t->line);

        e = join(p, op, e, parse_term_expr(p));
    }
    return e;
}

static Expr *parse_sum(Parser *p)
{
    Expr *e = parse_product(p);

    while (is_punct(peek(p), '+') || is_punct(peek(p), '-')) {
        Token *t = next(p);
        Expr *op = new_expr(t->text[0] == '+' ? E_ADD : E_SUB, t->line);

        e = join(p, op, e, parse_product(p));
    }
    return e;
}

/* A sum that turned out to be a single number or name becomes an
 * ordinary argument; anything more stays a sum. */
static void arg_from_expr(Arg *a, Expr *e)
{
    a->line = e->line;
    if (e->kind == E_NUM) {
        a->kind = A_NUMBER;
        a->value = e->value;
        a->text = e->text;
    } else if (e->kind == E_NEG && e->a->kind == E_NUM) {
        a->kind = A_NUMBER;
        a->negative = e->a->value != 0;
        a->value = e->a->value;
        a->text = e->a->text;
        if (!a->negative) {             /* -0 is 0, but not a plain 0 */
            a->text = xmalloc(strlen(e->a->text) + 2);
            sprintf(a->text, "-%s", e->a->text);
        }
    } else if (e->kind == E_NAME) {
        a->kind = A_NAME;
        a->name = e->name;
    } else if (e->kind == E_NEG && e->a->kind == E_NAME) {
        a->kind = A_NAME;
        a->negative = 1;
        a->name = e->a->name;
    } else if (e->kind == E_LEN) {
        a->kind = A_LEN;
        a->name = e->name;
    } else {
        a->kind = A_EXPR;
        a->expr = e;
    }
}

static int is_operator(const Token *t)
{
    return is_punct(t, '+') || is_punct(t, '-') || is_punct(t, '*') || is_punct(t, '/');
}

/* ------------------------------------------------------------------ */
/* Operands                                                           */
/* ------------------------------------------------------------------ */

/*
 * One operand or argument: a number, a string, a constant sum, or a place:
 * a name followed by any number of .field and [index], as in items[i].id.
 * Any of them may end with "as TYPE".  'what' names it in messages, such
 * as "argument 2".
 */
static void parse_operand(Parser *p, Arg *a, const char *what)
{
    /* An argument of a call is named "argument N"; anything else is an
     * operand of an instruction or a value. */
    int in_call = strncmp(what, "argument", 8) == 0;
    Token *t = peek(p);

    memset(a, 0, sizeof *a);
    a->line = t->line;

    if (t->kind == T_STRING) {
        next(p);
        a->kind = A_STRING;
        a->bytes = t->bytes;
        a->len = t->len;
        return;
    }

    /* A decimal constant (stage 8), with a minus sign if it has one */
    if (t->kind == T_DECIMAL || (is_punct(t, '-') && peek_at(p, 1)->kind == T_DECIMAL)) {
        if (is_punct(t, '-')) {
            next(p);
            a->negative = 1;
        }
        t = next(p);
        a->kind = A_DECIMAL;
        a->text = t->text;
        if (is_operator(peek(p)))
            error_at(p->path, peek(p)->line, "sums of decimals are not supported\n"
                     "Write the value itself, such as 0.25.  Sums of decimal constants wait "
                     "until a program needs them.");
        if (is_word(peek(p), "as")) {
            next(p);
            a->as_type = parse_type(p, 1);
        }
        return;
    }

    if (is_punct(t, '*')) {
        next(p);
        error_at(p->path, t->line, "there is no *p in JP10\n"
                 "Write p[0] for what p points to, or p.field for one of its fields.");
    }

    if (t->kind == T_WORD && !is_word(t, "sizeof") && !is_word(t, "offsetof")) {
        Token *after = peek_at(p, 1);

        if (at_ask(p) && is_punct(peek_at(p, 2), '(')) {
            const char *name = after->text;

            if (in_call)
                error_at(p->path, t->line, "ask %s(...) cannot be used inside a call\n"
                         "Keep its result first: mov ask %s(...), x", name, name);
            error_at(p->path, t->line, "only mov can keep the result of an ask\n"
                     "Write: mov ask %s(...), x, and then use x.", name);
        }
        if (is_punct(after, '(') && in_call)
            error_at(p->path, t->line, "%s(...) cannot be used inside another call\n"
                     "Functions cannot be nested, because the inner result would need "
                     "a hidden place to wait.\n"
                     "Keep its result first: mov %s(...), x", t->text, t->text);
        if (is_punct(after, '('))
            error_at(p->path, t->line, "only mov can keep the result of a call\n"
                     "Write: mov %s(...), x, and then use x.", t->text);

        /* A place: name { .field | [index] } */
        if (is_punct(after, '[') || (is_punct(after, '.') && !is_word(peek_at(p, 2), "len"))) {
            next(p);
            a->kind = A_NAME;
            a->name = t->text;
            for (;;) {
                Access acc;
                Token *u = peek(p);

                memset(&acc, 0, sizeof acc);
                acc.line = u->line;
                if (is_punct(u, '.')) {
                    Token *f;

                    next(p);
                    f = next(p);
                    if (f->kind != T_WORD)
                        error_at(p->path, f->line, "expected a field name after ., found %s\n"
                                 "Write it as: p.flags", describe(f));
                    acc.field = f->text;
                } else if (is_punct(u, '[')) {
                    Token *close;

                    next(p);
                    acc.is_index = 1;
                    acc.index = xmalloc(sizeof *acc.index);
                    {
                        const Token *k = peek_at(p, 2);
                        int plus = peek(p)->kind == T_WORD
                                   && (is_punct(peek_at(p, 1), '+') || is_punct(peek_at(p, 1), '-'))
                                   && (k->kind == T_NUMBER || k->kind == T_WORD)
                                   && is_punct(peek_at(p, 3), ']');

                        deeper(p, u->line);
                        parse_operand(p, acc.index, "an index");
                        p->depth--;
                        acc.index->name_plus = plus;
                    }
                    if (acc.index->kind == A_STRING || acc.index->npath > 0
                        || acc.index->as_type != NULL)
                        error_at(p->path, u->line, "an index must be a number, a constant or "
                                 "a variable\n"
                                 "Put the value in a variable of its own first.");
                    close = next(p);
                    if (!is_punct(close, ']'))
                        error_at(p->path, close->line, "expected ] after the index, found %s\n"
                                 "Write it as: buf[i]", describe(close));
                } else {
                    break;
                }
                a->path = xrealloc(a->path, (size_t)(a->npath + 1) * sizeof *a->path);
                a->path[a->npath++] = acc;
            }
            if (is_operator(peek(p)))
                error_at(p->path, peek(p)->line, "a sum can only be made of constants\n"
                         "%s is a variable.  Use add or sub on a register instead.", a->name);
        } else {
            Expr *e = parse_sum(p);

            arg_from_expr(a, e);
        }
    } else {
        Expr *e;

        if (t->kind != T_NUMBER && !is_punct(t, '-') && !is_punct(t, '(')
            && !is_word(t, "sizeof") && !is_word(t, "offsetof"))
            error_at(p->path, t->line, "expected %s, found %s\n"
                     "It can be a number, a constant sum, a variable, a string in a call, "
                     "or a text name's .len.", what, describe(t));
        e = parse_sum(p);
        arg_from_expr(a, e);
    }

    /* X as TYPE */
    if (is_word(peek(p), "as")) {
        next(p);
        a->as_type = parse_type(p, 1);
    }
}

/* lea's byte form: p + n*S + K, or p + K.  The first word is the pointer.
 * A name without *S is taken as a constant; check.c says so if it is not. */
static void parse_lea_bytes(Parser *p, Arg *a)
{
    Token *base = next(p);
    Token *t;

    memset(a, 0, sizeof *a);
    a->kind = A_BYTES;
    a->line = base->line;
    a->name = base->text;
    next(p);    /* the + */

    t = peek(p);
    if (t->kind == T_WORD && is_punct(peek_at(p, 1), '*')) {
        Token *s;

        next(p);
        next(p);    /* the * */
        a->index = xmalloc(sizeof *a->index);
        memset(a->index, 0, sizeof *a->index);
        a->index->kind = A_NAME;
        a->index->name = t->text;
        a->index->line = t->line;
        s = next(p);
        if (s->kind != T_NUMBER || !(s->value == 1 || s->value == 2 || s->value == 4
                                     || s->value == 8))
            error_at(p->path, s->line, "the index of lea is counted in 1, 2, 4 or 8 bytes, "
                     "not %s\n"
                     "Write it as: lea p + n*8, q.  For other item sizes, use lea p[n], q.",
                     describe(s));
        a->scale = (int)s->value;
        if (!is_punct(peek(p), '+'))
            return;
        next(p);
    }
    a->expr = parse_sum(p);
}

/* The value of a const, or the starting value of a data variable. */
static void parse_value(Parser *p, Arg *a, const char *name)
{
    parse_operand(p, a, "a value");
    if (a->kind == A_STRING)
        error_at(p->path, a->line, "the value of %s must be a number, not a string\n"
                 "Strings go in the text section.", name);
}

/* ------------------------------------------------------------------ */
/* The const, struct, data, buffers and text sections                 */
/* ------------------------------------------------------------------ */

static void expect_value_end(Parser *p, const char *name)
{
    (void)name;
    expect_line_end(p, "the value", "Put each entry on a line of its own.");
}

/* Read the entries of a section, the first one possibly on the keyword's line. */
/* A link line, or a c line outside the functions section (stage 8):
 * it ends the section it is in, so the error can say where it goes. */
static int at_c_part(Parser *p)
{
    const Token *t = peek(p), *n = peek_at(p, 1);

    if (is_word(t, "link") && (is_word(n, "lib") || is_word(n, "pkg")))
        return 1;
    return is_word(t, "c") && n->kind == T_WORD && is_punct(peek_at(p, 2), '(');
}

static void parse_entries(Parser *p, Program *prog, const char *section,
                          void (*entry)(Parser *, Program *))
{
    Token *keyword = next(p);
    int count = 0;

    for (;;) {
        skip_newlines(p);
        if (peek(p)->kind == T_EOF || starts_new_part(peek(p)) || at_c_part(p))
            break;
        /* public in front of an entry (stage 7): only in a library */
        p->public_entry = 0;
        if (is_word(peek(p), "public")) {
            Token *t = next(p);

            if (!prog->is_library)
                error_at(p->path, t->line, "public is only for libraries\n"
                         "Everything in a program belongs to it already.  Remove public.");
            p->public_entry = 1;
        }
        entry(p, prog);
        p->public_entry = 0;
        count++;
    }
    if (count == 0)
        error_at(p->path, keyword->line, "the %s section is empty\n"
                 "Add an entry, or remove the line.", section);
}

static Token *entry_name(Parser *p, const char *example)
{
    Token *name = next(p);

    if (name->kind != T_WORD)
        error_at(p->path, name->line, "expected a name, found %s\n"
                 "Write each entry as: %s", describe(name), example);
    return name;
}

static void add_const(Parser *p, Program *prog, Token *name)
{
    Token *t = next(p);
    ConstEntry c;

    if (is_punct(t, ':'))
        error_at(p->path, t->line, "a constant has no type\n"
                 "Write it as: %s = 100.  It is checked wherever it is used.", name->text);
    if (!is_punct(t, '='))
        error_at(p->path, t->line, "expected = after %s, found %s\n"
                 "Write it as: %s = 100", name->text, describe(t), name->text);

    memset(&c, 0, sizeof c);
    c.name = name->text;
    c.line = name->line;
    c.file = p->path;
    c.is_public = p->public_entry;
    parse_value(p, &c.value, name->text);
    if (c.value.npath > 0 || c.value.as_type != NULL)
        error_at(p->path, c.line, "the value of %s must be a constant\n"
                 "A constant is made from numbers, characters, other constants and "
                 "sizeof.", name->text);
    expect_value_end(p, name->text);

    prog->consts = xrealloc(prog->consts, (prog->nconsts + 1) * sizeof *prog->consts);
    prog->consts[prog->nconsts++] = c;
}

static void parse_const_entry(Parser *p, Program *prog)
{
    add_const(p, prog, entry_name(p, "LAST = 100"));
}

/* struct Item { id: u32, flags: u32 }, on one line or several. */
static void parse_struct_entry(Parser *p, Program *prog)
{
    Token *name = entry_name(p, "Item { id: u32, flags: u32 }");
    Token *t = next(p);
    StructDef s;

    memset(&s, 0, sizeof s);
    s.name = name->text;
    s.line = name->line;
    s.is_public = p->public_entry;
    s.file = p->path;

    /* A struct with no braces (stage 8): C's own, such as SDL_Window,
     * whose contents JP10 never sees.  Only pointers to it are allowed. */
    if (t->kind == T_NEWLINE || t->kind == T_EOF) {
        if (t->kind == T_NEWLINE)
            p->pos--;           /* give the newline back */
        expect_line_end(p, s.name, "");
        s.opaque = 1;
        prog->structs = xrealloc(prog->structs,
                                 (size_t)(prog->nstructs + 1) * sizeof *prog->structs);
        prog->structs[prog->nstructs++] = s;
        return;
    }
    if (!is_punct(t, '{'))
        error_at(p->path, t->line, "expected { after %s, found %s\n"
                 "Write it as: %s { id: u32, flags: u32 }", name->text, describe(t),
                 name->text);
    for (;;) {
        Field f;
        Token *fn, *colon;

        skip_newlines(p);
        if (is_punct(peek(p), '}')) {
            next(p);
            break;
        }
        fn = next(p);
        if (fn->kind != T_WORD)
            error_at(p->path, fn->line, "expected a field name, found %s\n"
                     "Write each field as: name: type", describe(fn));
        colon = next(p);
        if (!is_punct(colon, ':'))
            error_at(p->path, colon->line, "expected : after %s, found %s\n"
                     "Write each field as: %s: u32", fn->text, describe(colon), fn->text);
        memset(&f, 0, sizeof f);
        f.name = fn->text;
        f.line = fn->line;
        f.type = parse_type(p, 1);         /* a field may be a reads pointer (after 1.0.1) */
        s.fields = xrealloc(s.fields, (size_t)(s.nfields + 1) * sizeof *s.fields);
        s.fields[s.nfields++] = f;
        skip_newlines(p);
        if (is_punct(peek(p), ',')) {
            next(p);
            continue;
        }
        if (!is_punct(peek(p), '}') && peek(p)->kind != T_WORD)
            error_at(p->path, peek(p)->line, "expected , or } after the field %s, found %s\n"
                     "Separate the fields with commas, or put each on a line of its own.",
                     f.name, describe(peek(p)));
    }
    if (s.nfields == 0)
        error_at(p->path, s.line, "the struct %s has no fields\n"
                 "Add at least one, as in: %s { id: u32 }", s.name, s.name);
    expect_line_end(p, "}", "Put each struct on a line of its own.");
    prog->structs = xrealloc(prog->structs, (size_t)(prog->nstructs + 1) * sizeof *prog->structs);
    prog->structs[prog->nstructs++] = s;
}

/*
 * The starting values of variable name in braces, from the {: { 1, 2, 3 } for
 * an array, { x = 1, y = 2 } for a struct, and braces inside braces.  They may
 * run over several lines after a { or a comma.  Which of the two the type
 * wants is for check.c: a word before a = is a field's name here, whatever it
 * is a value of.
 */
static void parse_braces(Parser *p, DataValue *v, const char *name, int may_be_empty)
{
    deeper(p, next(p)->line);
    v->in_braces = 1;
    for (;;) {
        DataValue *one;
        Token *t;

        skip_newlines(p);
        t = peek(p);
        if (is_punct(t, '}') && v->nvalues == 0) {
            if (!may_be_empty)
                error_at(p->path, t->line, "%s has no values between the braces\n"
                         "Give one value for each item, or put %s in buffers, where it "
                         "starts as zero.", name, name);
            next(p);
            break;
        }
        if (t->kind == T_WORD && is_punct(peek_at(p, 1), ':'))
            error_at(p->path, t->line, "expected = after the field %s of %s, found ':'\n"
                     "Write it as: %s = 1.  The type is in the struct already.",
                     t->text, name, t->text);

        v->values = grow_one(v->values, (size_t)v->nvalues, sizeof *v->values);
        one = &v->values[v->nvalues++];
        memset(one, 0, sizeof *one);
        one->line = t->line;
        if (t->kind == T_WORD && is_punct(peek_at(p, 1), '='))
            one->field = t->text;
        if (v->nvalues > 1 && one->field != NULL && one[-1].field == NULL)
            error_at(p->path, t->line, "a value of %s has a field name, but the one before it "
                     "has none\n"
                     "Name every field of a struct, as in: { x = 1, y = 2 }.  The values of "
                     "an array have no names.", name);
        /* (Where no value starts, that is what is wrong.) */
        if (v->nvalues > 1 && one->field == NULL && one[-1].field != NULL
            && !is_punct(t, '}') && !is_punct(t, ',') && t->kind != T_EOF)
            error_at(p->path, t->line, "a value of %s has no field name, but the one before it "
                     "has\n"
                     "Name every field of a struct, as in: { x = 1, y = 2 }.  The values of "
                     "an array have no names.", name);
        if (one->field != NULL) {
            next(p);
            next(p);
        }

        if (is_punct(peek(p), '{')) {
            parse_braces(p, one, name, 1);
        } else {
            const Arg *a = &one->arg;

            parse_operand(p, &one->arg, "a value");
            if (a->npath > 0 || a->as_type != NULL || a->kind == A_BYTES
                || (a->kind == A_LEN && one->field == NULL))
                error_at(p->path, a->line, "a starting value of %s must be a number, a "
                         "constant, a string or a name from text\n"
                         "The translator stores it as it is.", name);
        }

        t = next(p);
        if (is_punct(t, '}'))
            break;
        if (!is_punct(t, ','))
            error_at(p->path, t->line, "expected , or } after a value of %s, found %s\n"
                     "Separate the values with commas, and end them with }.",
                     name, describe(t));
    }
    p->depth--;
}

static void parse_data_entry(Parser *p, Program *prog)
{
    Token *name = entry_name(p, "total : i64 = 0");
    Token *t = next(p);
    DataEntry d;

    if (!is_punct(t, ':'))
        error_at(p->path, t->line, "expected : after %s, found %s\n"
                 "Write it as: %s : i64 = 0", name->text, describe(t), name->text);

    memset(&d, 0, sizeof d);
    d.name = name->text;
    d.line = name->line;
    d.is_public = p->public_entry;
    d.file = p->path;
    d.type = parse_type(p, 1);

    t = next(p);
    if (!is_punct(t, '='))
        error_at(p->path, t->line, "%s has no starting value\n"
                 "Write it as: %s : TYPE = 0.  Space without a starting value goes in "
                 "buffers.", name->text, name->text);
    d.value.line = peek(p)->line;
    if (is_punct(peek(p), '{'))
        parse_braces(p, &d.value, name->text, d.type->letter == 's');
    else if (is_reads_text(d.type))
        parse_operand(p, &d.value.arg, "a value");
    else
        parse_value(p, &d.value.arg, name->text);
    expect_value_end(p, name->text);

    prog->datas = xrealloc(prog->datas, (prog->ndatas + 1) * sizeof *prog->datas);
    prog->datas[prog->ndatas++] = d;
}

/* buffers buf : u8[64], and the entries of a function's stack */
static void parse_buf(Parser *p, BufEntry **list, int *n, const char *example,
                      int allow_reads)
{
    Token *name = entry_name(p, example);
    Token *t = next(p);
    BufEntry b;

    if (!is_punct(t, ':'))
        error_at(p->path, t->line, "expected : after %s, found %s\n"
                 "Write it as: %s", name->text, describe(t), example);
    memset(&b, 0, sizeof b);
    b.name = name->text;
    b.line = name->line;
    b.is_public = p->public_entry;
    b.path = p->path;
    b.type = parse_type(p, allow_reads);
    if (is_punct(peek(p), '='))
        error_at(p->path, peek(p)->line, "%s has a starting value, but %s starts as zero\n"
                 "Remove the = and the value, or put %s in data.", name->text,
                 strncmp(example, "buf ", 4) == 0 ? "a buffer" : "the stack", name->text);
    expect_line_end(p, "the type", "Put each entry on a line of its own.");
    *list = xrealloc(*list, (size_t)(*n + 1) * sizeof **list);
    (*list)[(*n)++] = b;
}

static void parse_buffers_entry(Parser *p, Program *prog)
{
    parse_buf(p, &prog->bufs, &prog->nbufs, "buf : u8[64]", 0);
}

static void parse_text_entry(Parser *p, Program *prog)
{
    Token *name = next(p);
    Token *t;
    TextEntry e;

    if (name->kind != T_WORD)
        error_at(p->path, name->line, "expected a name for a text entry, found %s\n"
                 "Write each entry as: name = \"text\"", describe(name));

    t = next(p);
    if (!is_punct(t, '='))
        error_at(p->path, t->line, "expected = after %s, found %s\n"
                 "Write the entry as: %s = \"text\"", name->text, describe(t), name->text);

    t = next(p);
    if (t->kind != T_STRING)
        error_at(p->path, t->line, "the value of %s must be a string, but it is %s\n"
                 "Write it as: %s = \"text\".  The text section holds only strings.",
                 name->text, describe(t), name->text);

    memset(&e, 0, sizeof e);
    e.name = name->text;
    e.line = name->line;
    e.bytes = t->bytes;
    e.len = t->len;
    e.is_public = p->public_entry;
    e.file = p->path;
    prog->texts = xrealloc(prog->texts, (prog->ntexts + 1) * sizeof *prog->texts);
    prog->texts[prog->ntexts++] = e;

    expect_line_end(p, "the string", "Put each text entry on a line of its own.");
}

/* ------------------------------------------------------------------ */
/* The functions section                                              */
/* ------------------------------------------------------------------ */

/* rdi price: i64 -- one parameter of a function or system call. */
static void parse_param(Parser *p, Decl *d, int number, const char *order_hint);

/* The system calls after asks, in a contract or in an asm block, whose list D
 * has: OWNER, for a message. */
static void parse_asks(Parser *p, Decl *d, const char *owner)
{
    int i;

    for (;;) {
        Token *w = next(p);
        Listed v;

        if (w->kind != T_WORD || is_reserved_word(w->text))
            error_at(p->path, w->line, "expected a system call in asks, found %s\n"
                     "List what the function asks the kernel for, such as: asks read, write",
                     describe(w));
        for (i = 0; i < d->nasks; i++)
            if (strcmp(d->asks[i].name, w->text) == 0)
                error_at(p->path, w->line, "%s is listed twice in the asks of %s\n"
                         "Remove one of them.", w->text, owner);
        v.name = w->text;
        v.line = w->line;
        d->asks = xrealloc(d->asks, (size_t)(d->nasks + 1) * sizeof *d->asks);
        d->asks[d->nasks++] = v;
        if (!is_punct(peek(p), ','))
            return;
        next(p);
    }
}

/* returns, uses, changes and asks lines, for a function or a system call. */
static void parse_contract_lines(Parser *p, Decl *d)
{
    for (;;) {
        Token *t;
        int i;

        skip_newlines(p);
        t = peek(p);
        if (is_word(t, "returns") || is_word(t, "changes") || is_word(t, "uses") || at_asks(p)) {
            d->last_line = t->line;
            d->nlines++;
        }

        if (is_word(t, "returns")) {
            next(p);
            if (d->has_result || d->never_returns)
                error_at(p->path, t->line, "%s already has a returns line\n"
                         "A %s has one result.  Remove one of the lines.", d->name,
                         d->is_syscall ? "system call" : "function");

            /* returns never: the call does not come back, as with exit. */
            if (is_word(peek(p), "never")) {
                next(p);
                d->never_returns = 1;
                expect_line_end(p, "returns never", "Write it as: returns never");
                continue;
            }

            d->result_line = t->line;
            if (d->is_syscall) {
                d->result_reg = parse_reg(p, "the result",
                                          "A system call returns its result in rax, "
                                          "or is marked: returns never");
                if (d->result_reg != RAX)
                    error_at(p->path, t->line, "a system call returns its result in rax, "
                             "not %s\nWrite it as: returns rax i64", reg_names[d->result_reg]);
            } else {
                d->result_reg = parse_reg(p, "the result",
                                          "Write it as: returns rax i64, or with a name: "
                                          "returns rax result: i64");
            }
            /* An optional name: returns rax result: i64 */
            if (peek(p)->kind == T_WORD && is_punct(peek_at(p, 1), ':')) {
                if (!d->is_syscall)
                    d->result_name = peek(p)->text;
                next(p);
                next(p);
            }
            d->result_type = parse_type(p, 1);
            syscall_type(p, d, d->result_type);
            d->has_result = 1;
            expect_line_end(p, "the result type", "Write it as: returns rax i64");
        } else if (is_word(t, "changes")) {
            next(p);
            for (;;) {
                Token *w = peek(p);
                Reg reg = w->kind == T_WORD ? reg_lookup(w->text) : REG_NONE;

                if (d->is_syscall || reg != REG_NONE) {
                    Reg range[REG_COUNT];
                    int n, k;

                    reg = parse_reg(p, "changes",
                                    d->is_syscall
                                    ? "List the registers it destroys, such as: changes rcx, r11"
                                    : "List registers and variables, such as: changes rcx, total");
                    n = reg_range(p, reg, w->line, range);
                    for (k = 0; k < n; k++) {
                        for (i = 0; i < d->nchanges; i++)
                            if (d->changes[i] == range[k])
                                error_at(p->path, t->line, "%s is listed twice in the changes "
                                         "of %s\n"
                                         "Remove one of them.", reg_names[range[k]], d->name);
                        d->change_line[d->nchanges] = w->line;
                        d->changes[d->nchanges++] = range[k];  /* no register twice */
                    }
                } else {
                    Listed v;

                    if (w->kind != T_WORD)
                        error_at(p->path, w->line, "expected a register or a variable in "
                                 "changes, found %s\n"
                                 "List registers and variables, such as: changes rcx, total",
                                 describe(w));
                    next(p);
                    for (i = 0; i < d->nchange_vars; i++)
                        if (strcmp(d->change_vars[i].name, w->text) == 0)
                            error_at(p->path, t->line, "%s is listed twice in the changes "
                                     "of %s\nRemove one of them.", w->text, d->name);
                    v.name = w->text;
                    v.line = w->line;
                    d->change_vars = xrealloc(d->change_vars,
                                              (d->nchange_vars + 1) * sizeof *d->change_vars);
                    d->change_vars[d->nchange_vars++] = v;
                }
                if (!is_punct(peek(p), ','))
                    break;
                next(p);
            }
            expect_line_end(p, d->is_syscall ? "the registers" : "the list",
                            d->is_syscall
                            ? "Separate the registers with commas, as in: changes rcx, r11"
                            : "Separate them with commas, as in: changes rcx, total");
        } else if (is_word(t, "uses") && !d->is_syscall) {
            next(p);
            for (;;) {
                Token *w = next(p);
                Listed v;

                if (w->kind != T_WORD || reg_lookup(w->text) != REG_NONE)
                    error_at(p->path, w->line, "expected a variable in uses, found %s\n"
                             "uses lists data variables a function only reads, such as: "
                             "uses rate", describe(w));
                for (i = 0; i < d->nuses; i++)
                    if (strcmp(d->uses[i].name, w->text) == 0)
                        error_at(p->path, t->line, "%s is listed twice in the uses of %s\n"
                                 "Remove one of them.", w->text, d->name);
                v.name = w->text;
                v.line = w->line;
                d->uses = xrealloc(d->uses, (d->nuses + 1) * sizeof *d->uses);
                d->uses[d->nuses++] = v;
                if (!is_punct(peek(p), ','))
                    break;
                next(p);
            }
            expect_line_end(p, "the list", "Separate the variables with commas, as in: "
                            "uses rate, total");
        } else if (at_asks(p) && !d->is_syscall) {
            next(p);
            d->asks_line = t->line;
            parse_asks(p, d, d->name);
            expect_line_end(p, "the list", "Separate them with commas, as in: asks read, write");
        } else {
            break;
        }
    }
}

/*
 * link pkg-config NAME, or link lib NAME (stage 8): the C libraries a
 * description file needs.  NAME is taken from the line as written, since
 * a pkg-config name such as gtk+-3.0 is not one JP10 word.
 */
static void parse_link(Parser *p, Program *prog)
{
    Token *t = next(p);         /* link */
    int line = t->line, is_pkg, i;
    const char *at, *end;
    char *what;

    if (!prog->is_library)
        error_at(p->path, line, "only a library may have link lines\n"
                 "Put the link and c lines in a small library in the program's folder, "
                 "and use it.");
    t = next(p);
    is_pkg = is_word(t, "pkg") && is_punct(peek(p), '-') && is_word(peek_at(p, 1), "config");
    if (!is_pkg && !is_word(t, "lib"))
        error_at(p->path, line, "expected pkg-config or lib after link, found %s\n"
                 "Write it as: link pkg-config sdl2, or link lib m", describe(t));

    /* The name: the rest of the line, up to a comment. */
    at = strstr(p->src->lines[line - 1], is_pkg ? "config" : "lib");
    at += is_pkg ? 6 : 3;
    while (*at == ' ' || *at == '\t')
        at++;
    end = at;
    while (*end != '\0' && *end != ' ' && *end != '\t' && *end != '#')
        end++;
    if (end == at)
        error_at(p->path, line, "expected a name after %s, found the end of the line\n"
                 "Write it as: %s", is_pkg ? "pkg-config" : "lib",
                 is_pkg ? "link pkg-config sdl2" : "link lib m");
    for (i = 0; at + i < end; i++)
        if (!isalnum((unsigned char)at[i]) && strchr("_.+-", at[i]) == NULL)
            error_at(p->path, line, "%.*s is not a library's name\n"
                     "A name holds letters, digits, and _ . + -", (int)(end - at), at);
    while (*end == ' ' || *end == '\t')
        end++;
    if (*end != '\0' && *end != '#')
        error_at(p->path, line, "expected the end of the line after the name, found %s\n"
                 "Put each library on a link line of its own.", end);
    what = xmalloc((size_t)(end - at) + 16);
    if (is_pkg)
        sprintf(what, "pkg-config %.*s", (int)(end - at), at);
    else
        sprintf(what, "-l%.*s", (int)(end - at), at);
    for (i = 0; i < prog->nlinks; i++)
        if (strcmp(prog->links[i], what) == 0)
            error_at(p->path, line, "%s is already linked, on line %d\n"
                     "Remove this line.", what, prog->link_lines[i]);

    /* Skip the tokens of the line, whatever the name made of them. */
    while (peek(p)->kind != T_NEWLINE && peek(p)->kind != T_EOF)
        next(p);
    next(p);
    prog->links = xrealloc(prog->links, (size_t)(prog->nlinks + 1) * sizeof *prog->links);
    prog->link_lines = xrealloc(prog->link_lines,
                                (size_t)(prog->nlinks + 1) * sizeof *prog->link_lines);
    prog->links[prog->nlinks] = what;
    prog->link_lines[prog->nlinks++] = line;
}

/*
 * c NAME(arg: TYPE, ...) returns TYPE  (stage 8, chapter 9): a C
 * function.  C fixes the registers, so none are written; check.c fills
 * them in.  ", ..." at the end takes more arguments, as printf does.
 */
static void parse_c_line(Parser *p, Program *prog, Token *c, int is_public)
{
    Token *t;
    Decl d;

    if (!prog->is_library)
        error_at(p->path, c->line, "only a library may have c lines\n"
                 "Put the link and c lines in a small library in the program's folder, "
                 "and use it.");
    prog->uses_c = 1;
    memset(&d, 0, sizeof d);
    d.file = p->path;
    d.line = c->line;
    d.is_c = 1;
    d.is_public = is_public;
    d.result_reg = REG_NONE;
    d.name = next(p)->text;
    next(p);    /* ( */

    if (is_punct(peek(p), ')')) {
        next(p);
    } else {
        for (;;) {
            Param *pa = &d.params[d.nparams];

            t = peek(p);
            if (is_punct(t, '.') && is_punct(peek_at(p, 1), '.') && is_punct(peek_at(p, 2), '.')) {
                next(p);
                next(p);
                next(p);
                d.varargs = 1;
                t = next(p);
                if (!is_punct(t, ')'))
                    error_at(p->path, t->line, "... must be last, found %s after it\n"
                             "Write it as: c printf(format: reads *u8, ...) returns i32",
                             describe(t));
                break;
            }
            if (d.nparams == MAX_ARGS)
                error_at(p->path, t->line, "%s has more than %d arguments\n"
                         "JP10 calls C functions with at most %d.", d.name, MAX_ARGS, MAX_ARGS);
            if (t->kind == T_WORD && reg_lookup(t->text) != REG_NONE
                && peek_at(p, 1)->kind == T_WORD)
                error_at(p->path, t->line, "a c line names no registers\n"
                         "C decides where each argument goes.  Write it as: %s: type",
                         peek_at(p, 1)->text);
            if (t->kind != T_WORD)
                error_at(p->path, t->line, "expected argument %d of %s, found %s\n"
                         "Write each argument as a name and a type: count: i32",
                         d.nparams + 1, d.name, describe(t));
            next(p);
            pa->name = t->text;
            pa->line = t->line;
            pa->reg = REG_NONE;
            pa->length_of = -1;
            t = next(p);
            if (!is_punct(t, ':'))
                error_at(p->path, t->line, "expected : after %s, found %s\n"
                         "Write each argument as a name and a type: %s: i32",
                         pa->name, describe(t), pa->name);
            pa->type = parse_type(p, 1);
            d.nparams++;
            t = next(p);
            if (is_punct(t, ')'))
                break;
            if (!is_punct(t, ','))
                error_at(p->path, t->line, "expected , or ) after argument %d of %s, found %s\n"
                         "Separate the arguments with commas and close the list with ).",
                         d.nparams, d.name, describe(t));
        }
    }

    /* returns TYPE or returns never, on the same line */
    if (is_word(peek(p), "returns")) {
        t = next(p);
        d.result_line = t->line;
        if (is_word(peek(p), "never")) {
            next(p);
            d.never_returns = 1;
        } else {
            if (peek(p)->kind == T_WORD && reg_lookup(peek(p)->text) != REG_NONE)
                error_at(p->path, t->line, "a c line names no registers\n"
                         "C decides where the result comes back.  Write it as: returns i32");
            d.result_type = parse_type(p, 1);
            d.has_result = 1;
        }
    }
    expect_line_end(p, d.has_result || d.never_returns ? "the result" : "the arguments",
                    "Write it on one line, as: c abs(n: i32) returns i32");
    skip_newlines(p);
    t = peek(p);
    if (is_word(t, "returns") || is_word(t, "uses") || is_word(t, "changes"))
        error_at(p->path, t->line, "a c line has no %s line below it\n"
                 "%s", t->text, is_word(t, "returns")
                 ? "Put the result on the c line itself: c abs(n: i32) returns i32"
                 : "C fixes what a C function changes (chapter 9).  Remove the line.");
    if (at_asks(p))
        error_at(p->path, t->line, "a c line has no asks line below it\n"
                 "JP10 cannot see what C asks the kernel for.  Remove the line.");

    prog->decls = xrealloc(prog->decls, (prog->ndecls + 1) * sizeof *prog->decls);
    prog->decls[prog->ndecls++] = d;
}

static void parse_functions_section(Parser *p, Program *prog)
{
    int is_public;

    next(p);    /* "functions" */
    expect_line_end(p, "functions", "Put each declaration on the lines below functions.");

    for (;;) {
        Token *name, *t;
        Decl d;

        skip_newlines(p);
        if (peek(p)->kind == T_EOF || starts_new_part(peek(p))
            || (at_c_part(p) && is_word(peek(p), "link")))
            break;

        if (at_asks(p))
            error_at(p->path, peek(p)->line, "an asks line must follow a function's declaration\n"
                     "Write the declaration first, as in: add_tax(rdi price: i64)");
        name = next(p);
        is_public = 0;
        if (is_word(name, "public")) {
            if (!prog->is_library)
                error_at(p->path, name->line, "public is only for libraries\n"
                         "Every function of a program can be called from it.  Remove public.");
            is_public = 1;
            name = next(p);
        }
        if (name->kind != T_WORD)
            error_at(p->path, name->line, "expected a function declaration, found %s\n"
                     "Write it as: name(rdi x: i64), or start()", describe(name));
        if (is_word(name, "returns") || is_word(name, "uses") || is_word(name, "changes"))
            error_at(p->path, name->line, "a %s line must follow a function's declaration\n"
                     "Write the declaration first, as in: add_tax(rdi price: i64)",
                     name->text);

        /* c NAME(...): a C function (stage 8) */
        if (is_word(name, "c") && peek(p)->kind == T_WORD && is_punct(peek_at(p, 1), '(')) {
            parse_c_line(p, prog, name, is_public);
            continue;
        }

        memset(&d, 0, sizeof d);
        d.file = p->path;
        d.result_reg = REG_NONE;
        d.is_public = is_public;

        /* callback NAME(...): a function C may call (stage 8) */
        if (is_word(name, "callback") && peek(p)->kind == T_WORD) {
            d.is_callback = 1;
            name = next(p);
            if (is_word(name, "start"))
                error_at(p->path, name->line, "start cannot be a callback\n"
                         "start is where the program begins.  Make a function of its own "
                         "for C to call.");
        }
        d.name = name->text;
        d.line = d.last_line = name->line;

        t = next(p);
        if (!is_punct(t, '('))
            error_at(p->path, t->line, "expected ( after %s, found %s\n"
                     "Declare it as: %s(), or with arguments: %s(rdi x: i64)",
                     name->text, describe(t), name->text, name->text);

        if (is_word(name, "start")) {
            /* Program arguments: start(r14 argc: i64, r15 argv: **u8) */
            if (!is_punct(peek(p), ')')) {
                for (;;) {
                    if (d.nparams == 2)
                        error_at(p->path, peek(p)->line, "start takes at most two arguments\n"
                                 "The count and the list: start(r14 argc: i64, r15 argv: **u8)");
                    parse_param(p, &d, d.nparams + 1,
                                "Write them as: start(r14 argc: i64, r15 argv: **u8)");
                    t = next(p);
                    if (is_punct(t, ')'))
                        break;
                    if (!is_punct(t, ','))
                        error_at(p->path, t->line, "expected , or ) after argument %d of start, "
                                 "found %s\n"
                                 "Write them as: start(r14 argc: i64, r15 argv: **u8)",
                                 d.nparams, describe(t));
                }
            } else {
                next(p);
            }
            expect_line_end(p, "start()", "Put each declaration on a line of its own.");

            /* start never returns, so it has no returns, uses or changes. */
            skip_newlines(p);
            t = peek(p);
            if (is_word(t, "returns") || is_word(t, "uses") || is_word(t, "changes"))
                error_at(p->path, t->line, "start has no %s line\n"
                         "start never returns, and may read and write any variable.  "
                         "Remove the line.", t->text);
            if (at_asks(p))
                error_at(p->path, t->line, "start has no asks line\n"
                         "start never returns, and may ask for anything.  Remove the line.");
        } else {
            if (!is_punct(peek(p), ')')) {
                for (;;) {
                    if (d.nparams == MAX_PARAMS)
                        error_at(p->path, peek(p)->line, "%s has more than %d arguments\n"
                                 "There is one register for each, except rsp.",
                                 d.name, MAX_PARAMS);
                    parse_param(p, &d, d.nparams + 1,
                                "Write each argument as a register, a name and a type: "
                                "rdi price: i64");
                    t = next(p);
                    if (is_punct(t, ')'))
                        break;
                    if (!is_punct(t, ','))
                        error_at(p->path, t->line, "expected , or ) after argument %d of %s, "
                                 "found %s\n"
                                 "Separate the arguments with commas and close the list with ).",
                                 d.nparams, d.name, describe(t));
                }
            } else {
                next(p);
            }
            expect_line_end(p, "the arguments", "Put returns, uses and changes on lines "
                            "of their own.");
            parse_contract_lines(p, &d);
        }

        prog->decls = xrealloc(prog->decls, (prog->ndecls + 1) * sizeof *prog->decls);
        prog->decls[prog->ndecls++] = d;
    }
}

/* ------------------------------------------------------------------ */
/* Statements                                                         */
/* ------------------------------------------------------------------ */

static void parse_block(Parser *p, Block *b, const char *owner, int open_line);

static void add_stmt(Block *b, const Stmt *s)
{
    b->stmts = grow_one(b->stmts, (size_t)b->n, sizeof *b->stmts);   /* as check.c's append */
    b->stmts[b->n++] = *s;
}

/* (A Stmt is 10 KB, and blocks may be deep in each other: so it is not on
 * jp10's own stack while what is in it is read.) */
static Stmt *new_stmt(StmtKind kind, int line)
{
    Stmt *s = xmalloc(sizeof *s);

    memset(s, 0, sizeof *s);
    s->kind = kind;
    s->line = line;
    s->via = REG_NONE;
    s->xscratch = REG_NONE;
    return s;
}

/* A statement ends at the end of its line, or just before a }. */
static void expect_stmt_end(Parser *p, const char *after)
{
    Token *t = peek(p);

    if (!at_line_end(p) && !is_punct(t, '}'))
        error_at(p->path, t->line, "expected the end of the line after %s, found %s\n"
                 "Put each statement on a line of its own.", after, describe(t));
}

/* Expect { and read the block it opens. */
static void open_block(Parser *p, Block *b, const char *owner, const char *example)
{
    Token *t = next(p);

    if (!is_punct(t, '{'))
        error_at(p->path, t->line, "expected { after %s, found %s\n"
                 "Write it as: %s", owner, describe(t), example);
    deeper(p, t->line);
    parse_block(p, b, owner, t->line);
    p->depth--;
}

static void parse_if(Parser *p, Stmt *s);

/* [else { ... }] or [else if TEST { ... }], after the } of an if or a jump's
 * block.  A else if B is read as A else { if B }: the { stands where the if
 * does, and the } where the chain ends.  After this nothing knows which of the
 * two was written. */
static void parse_else(Parser *p, Stmt *s)
{
    Token *t;

    if (!is_word(peek(p), "else"))
        return;
    s->has_else = 1;
    s->else_line = next(p)->line;
    t = peek(p);
    if (is_word(t, "if")) {
        Stmt *inner = new_stmt(S_IF, t->line);

        memset(&s->other, 0, sizeof s->other);
        deeper(p, t->line);
        parse_if(p, inner);
        p->depth--;
        s->other.close_line = inner->has_else ? inner->other.close_line
                                              : inner->body.close_line;
        add_stmt(&s->other, inner);
        free(inner);
        return;
    }
    if (!is_punct(t, '{'))
        error_at(p->path, t->line, "expected { or if after else, found %s\n"
                 "Write it as: } else { ... }, or: } else if a = 1 { ... }", describe(t));
    open_block(p, &s->other, "else", "} else { ... }");
}

static void parse_call(Parser *p, Stmt *s)
{
    Token *name = next(p);
    Token *t;

    if (!s->is_ask && is_word(name, "ask") && peek(p)->kind == T_WORD)
        error_at(p->path, name->line, "ask stands in the place of call\n"
                 "Write: ask %s(...)", peek(p)->text);
    if (name->kind != T_WORD)
        error_at(p->path, name->line, "expected a function name after call, found %s\n"
                 "Write it as: call exit(0)", describe(name));
    if (reg_lookup(name->text) != REG_NONE || is_reserved_word(name->text))
        error_at(p->path, name->line, "%s is not a function\n"
                 "Write it as: call exit(0)", name->text);
    s->callee = name->text;
    s->callee_at = name->at;

    t = next(p);
    if (!is_punct(t, '('))
        error_at(p->path, t->line, "expected ( after %s, found %s\n"
                 "Write it as: %s %s(...), even with no arguments.",
                 name->text, describe(t), s->is_ask ? "ask" : "call", name->text);

    s->nargs = 0;
    if (is_punct(peek(p), ')')) {
        next(p);
        return;
    }
    for (;;) {
        char what[32];
        int is_print = strcmp(name->text, "print") == 0 || strcmp(name->text, "eprint") == 0;
        Token *w = peek(p);

        if (s->nargs == MAX_ARGS)
            error_at(p->path, peek(p)->line, "this call has more than %d arguments\n"
                     "%s", MAX_ARGS, is_print ? "print takes at most 32.  Split it into "
                     "two prints." : "No function takes that many.  Check its declaration.");
        snprintf(what, sizeof what, "argument %d", s->nargs + 1);
        s->args = xrealloc(s->args, (size_t)(s->nargs + 1) * sizeof *s->args);
        memset(&s->args[s->nargs], 0, sizeof *s->args);

        /* Inside print: char(c), width(n, cols) and hex(n) (chapter 5). */
        if (is_print && w->kind == T_WORD && is_punct(peek_at(p, 1), '(')
            && (is_word(w, "char") || is_word(w, "width") || is_word(w, "hex")
                || is_word(w, "places"))) {
            Arg *a = &s->args[s->nargs];
            Token *inner, *close;

            next(p);
            next(p);    /* ( */
            inner = peek(p);
            if (inner->kind == T_WORD && is_punct(peek_at(p, 1), '(')
                && (is_word(inner, "char") || is_word(inner, "width") || is_word(inner, "hex")
                    || is_word(inner, "places")))
                error_at(p->path, inner->line, "%s cannot go inside %s\n"
                         "char, width, hex and places do not nest.", inner->text, w->text);
            parse_operand(p, a, what);
            if (a->kind == A_STRING)
                error_at(p->path, a->line, "%s takes a number, not a string\n"
                         "Write the string as an argument of its own.", w->text);
            a->format = w->text[0];
            if (is_word(w, "width") || is_word(w, "places")) {
                Token *comma = next(p);

                if (!is_punct(comma, ','))
                    error_at(p->path, comma->line, "%s needs a number of %s, found "
                             "%s\nWrite it as: %s", w->text,
                             is_word(w, "width") ? "columns" : "places", describe(comma),
                             is_word(w, "width") ? "width(count, 8)" : "places(average, 4)");
                a->cols = parse_sum(p);
            }
            close = next(p);
            if (!is_punct(close, ')'))
                error_at(p->path, close->line, "expected ) to close %s, found %s\n"
                         "Write it as: %s", w->text, describe(close),
                         is_word(w, "width") ? "width(count, 8)" : is_word(w, "hex")
                         ? "hex(n)" : is_word(w, "places") ? "places(average, 4)" : "char(c)");
        } else {
            parse_operand(p, &s->args[s->nargs], what);
        }
        s->nargs++;

        t = next(p);
        if (is_punct(t, ')'))
            break;
        if (!is_punct(t, ','))
            error_at(p->path, t->line, "expected , or ) after argument %d, found %s\n"
                     "Separate the arguments with commas and close the list with ).",
                     s->nargs, describe(t));
    }
}

/* ask NAME(...), a system call (docs/papers/ask.md) */
static void parse_ask(Parser *p, Stmt *s)
{
    Token *t;

    next(p);        /* ask */
    t = peek(p);
    if (is_punct(t, '('))
        error_at(p->path, t->line, "expected a system call after ask, found '('\n"
                 "Write it as: ask write(1, text, length), or for a function named ask: "
                 "call ask(...)");
    if (is_word(t, "mov") && peek_at(p, 1)->kind == T_WORD)
        error_at(p->path, t->line, "mov comes before ask\n"
                 "Write: mov ask %s(...), n", peek_at(p, 1)->text);
    if (t->kind != T_WORD || is_reserved_word(t->text))
        error_at(p->path, t->line, "expected a system call after ask, found %s\n"
                 "Write it as: ask write(1, text, length)", describe(t));
    if (is_word(t, "print") || is_word(t, "eprint"))
        error_at(p->path, t->line, "%s is a function, not a system call\n"
                 "Write: call %s(...)", t->text, t->text);
    s->is_ask = 1;
    parse_call(p, s);
}

/* Is there a call here, f(...) or ask f(...), whose result is wanted? */
static int at_result(Parser *p)
{
    const Token *t = peek(p);

    return at_ask(p) || (t->kind == T_WORD && !is_word(t, "sizeof") && !is_word(t, "offsetof")
                         && is_punct(peek_at(p, 1), '('));
}

/* That call, and the as T after it */
static void parse_result(Parser *p, Stmt *s)
{
    if (at_ask(p))
        parse_ask(p, s);
    else
        parse_call(p, s);
    if (is_word(peek(p), "as")) {
        next(p);
        s->result_as = parse_type(p, 1);
    }
}

/* An instruction: op a, b [via reg]   or   op a [via reg] */
static void parse_op(Parser *p, Stmt *s)
{
    Token *op = next(p);
    int want = in_list(one_operand_ops, op->text) ? 1 : 2;
    static const char *const example2 = "SOURCE, DESTINATION";

    s->op = op->text;
    s->nops = 0;

    /* mov f(...), place keeps the result of a call. */
    if (strcmp(op->text, "mov") == 0 && at_result(p)) {
        const char *ask;
        Token *t;

        s->kind = S_CALL;
        parse_result(p, s);
        ask = s->is_ask ? "ask " : "";
        t = next(p);
        if (!is_punct(t, ','))
            error_at(p->path, t->line, "expected , after the %s, found %s\n"
                     "Write it as: mov %s%s(...), x", s->is_ask ? "ask" : "call", describe(t),
                     ask, s->callee);
        if (is_word(peek(p), "_")) {
            t = next(p);
            if (s->is_ask && s->result_as != NULL)
                error_at(p->path, t->line, "a result that is dropped has no type\n"
                         "Write: mov ask %s(...), _", s->callee);
            s->dropped = 1;     /* (for an ask only: check.c) */
            expect_stmt_end(p, "the call");
            return;
        }
        parse_operand(p, &s->dest, "where the result goes");
        if (s->dest.kind == A_STRING)
            error_at(p->path, s->dest.line, "a result cannot go into a string\n"
                     "Write it as: mov %s%s(...), x", ask, s->callee);
        s->has_dest = 1;
        expect_stmt_end(p, "the call");
        return;
    }

    if (at_line_end(p) || is_punct(peek(p), '}'))
        error_at(p->path, op->line, "%s needs %s\n"
                 "Write it as: %s %s", op->text, want == 1 ? "an operand" : "two operands",
                 op->text, want == 1 ? "x" : example2);

    /* lea's byte form: lea p + n*8 + 4, q */
    if (strcmp(op->text, "lea") == 0 && peek(p)->kind == T_WORD && is_punct(peek_at(p, 1), '+')) {
        parse_lea_bytes(p, &s->ops[0]);
        s->nops = 1;
        if (!is_punct(peek(p), ','))
            error_at(p->path, peek(p)->line, "lea takes two operands\n"
                     "Write it as: lea p + n*8, q");
        next(p);
    }

    for (;;) {
        char what[40];

        if (s->nops == want)
            error_at(p->path, peek(p)->line, "%s takes %s\n"
                     "Write it as: %s %s", op->text,
                     want == 1 ? "one operand" : "two operands",
                     op->text, want == 1 ? "x" : example2);
        snprintf(what, sizeof what, "operand %d of %s", s->nops + 1, op->text);
        parse_operand(p, &s->ops[s->nops], what);
        if (s->ops[s->nops].kind == A_STRING)
            error_at(p->path, s->ops[s->nops].line, "a string cannot be an operand of %s\n"
                     "Instructions work on numbers.  Strings can be passed to calls.",
                     op->text);
        s->nops++;
        if (!is_punct(peek(p), ','))
            break;
        next(p);
    }
    if (s->nops != want)
        error_at(p->path, op->line, "%s takes %s\n"
                 "Write it as: %s %s", op->text, want == 1 ? "one operand" : "two operands",
                 op->text, want == 1 ? "x" : example2);

    /* Division names its answers: idiv 5, total -> answer, left_over */
    if (strcmp(op->text, "div") == 0 || strcmp(op->text, "idiv") == 0) {
        Token *t = peek(p);
        int i;

        s->is_div = 1;
        if (!(t->kind == T_PUNCT && strcmp(t->text, "->") == 0))
            error_at(p->path, t->line, "%s needs -> and the places for its answers\n"
                     "Write it as: %s 5, total -> answer, left_over", op->text, op->text);
        next(p);
        for (i = 0; i < 2; i++) {
            if (i == 1) {
                if (!is_punct(peek(p), ','))
                    break;
                next(p);
            }
            if (is_word(peek(p), "_")) {
                next(p);
                continue;
            }
            parse_operand(p, &s->answer[i], i == 0 ? "the place for the quotient"
                                                   : "the place for the remainder");
            if (s->answer[i].kind == A_STRING)
                error_at(p->path, s->answer[i].line, "an answer cannot go into a string\n"
                         "Write it as: %s 5, total -> answer, left_over", op->text);
            s->has_answer[i] = 1;
        }
        if (!s->has_answer[0] && !s->has_answer[1])
            error_at(p->path, op->line, "%s keeps neither answer\n"
                     "Name a place for the quotient, the remainder, or both.", op->text);
    }

    if (is_word(peek(p), "via")) {
        next(p);
        s->via = parse_reg(p, "via", "Write it as: via rax");
    }
    expect_stmt_end(p, "the instruction");
}

/* The name after loop, break or continue, if there is one. */
static char *optional_loop_name(Parser *p)
{
    Token *t = peek(p);

    if (t->kind == T_WORD && !is_jump_word(t)) {
        next(p);
        return t->text;
    }
    return NULL;
}

/* [J] loop [name] { ... } [J] */
static void parse_loop(Parser *p, Stmt *s)
{
    Token *t;

    next(p);    /* loop */
    s->kind = S_LOOP;
    s->loop_name = optional_loop_name(p);
    open_block(p, &s->body, "loop", "loop { ... }");

    t = peek(p);
    if (is_jump_word(t)) {
        s->bottom = next(p)->text;
    } else if (!at_line_end(p) && !is_punct(t, '}')) {
        error_at(p->path, t->line, "expected a jump or the end of the line after }, found %s\n"
                 "A jump after the } of a loop repeats it, as in: } jne", describe(t));
    }
    expect_stmt_end(p, "the loop");
}

/* [J] break [name]  or  [J] continue [name] */
static void parse_break(Parser *p, Stmt *s)
{
    Token *t = next(p);

    s->kind = is_word(t, "break") ? S_BREAK : S_CONTINUE;
    s->loop_name = optional_loop_name(p);
    expect_stmt_end(p, t->text);
}

/* J { ... } [else ...]   J loop ...   J break   J continue */
static void parse_jump(Parser *p, Stmt *s)
{
    Token *j = next(p);
    Token *t = peek(p);

    s->jump = j->text;

    if (is_word(t, "loop")) {
        parse_loop(p, s);
        return;
    }
    if (is_word(t, "break") || is_word(t, "continue")) {
        parse_break(p, s);
        return;
    }
    if (!is_punct(t, '{'))
        error_at(p->path, t->line, "expected {, loop, break or continue after %s, found %s\n"
                 "A jump goes past a block, as in: %s { ... }", j->text, describe(t), j->text);

    s->kind = S_JUMP;
    open_block(p, &s->body, j->text, "je { ... }");
    parse_else(p, s);
    expect_stmt_end(p, "}");
}

/* One side of a test: a value, or a call, whose result is compared.  The call
 * becomes a block of one statement in *CALL. */
static void parse_side(Parser *p, Arg *a, Block **call)
{
    Token *t = peek(p);
    Stmt *s;

    if (!at_result(p)) {
        parse_operand(p, a, "a value to compare");
        return;
    }
    memset(a, 0, sizeof *a);
    a->kind = A_CALL;
    a->line = t->line;
    s = new_stmt(S_CALL, t->line);
    parse_result(p, s);
    *call = xmalloc(sizeof **call);
    memset(*call, 0, sizeof **call);
    add_stmt(*call, s);
    free(s);
}

/* One test of an if: a = b, a != b, a < b ... */
static Cond *parse_test(Parser *p)
{
    Cond *c = xmalloc(sizeof *c);
    Token *t;

    memset(c, 0, sizeof *c);
    c->kind = C_TEST;
    c->line = peek(p)->line;
    parse_side(p, &c->left, &c->call[0]);

    t = next(p);
    if (t->kind != T_PUNCT || !(strcmp(t->text, "=") == 0 || strcmp(t->text, "!=") == 0
                                || strcmp(t->text, "<") == 0 || strcmp(t->text, "<=") == 0
                                || strcmp(t->text, ">") == 0 || strcmp(t->text, ">=") == 0))
        error_at(p->path, t->line, "expected =, !=, <, <=, > or >= in the test, found %s\n"
                 "Write a test as: c = 9", describe(t));
    c->rel = t->text;
    parse_side(p, &c->right, &c->call[1]);
    if (c->left.kind == A_STRING || c->right.kind == A_STRING)
        error_at(p->path, c->line, "a string cannot be compared\n"
                 "Tests compare numbers.");
    return c;
}

static Cond *parse_cond(Parser *p);

/* A test, or a group in parentheses. */
static Cond *parse_term(Parser *p)
{
    if (is_punct(peek(p), '(')) {
        Cond *c;
        Token *t;

        deeper(p, next(p)->line);
        c = parse_cond(p);
        p->depth--;
        t = next(p);
        if (!is_punct(t, ')'))
            error_at(p->path, t->line, "expected ) to close the group, found %s\n"
                     "Each ( needs a ).", describe(t));
        return c;
    }
    return parse_test(p);
}

static int is_sign(const Token *t, const char *sign)
{
    return t->kind == T_PUNCT && strcmp(t->text, sign) == 0;
}

/* Tests joined with && or ||; mixing the two needs parentheses. */
static Cond *parse_cond(Parser *p)
{
    Cond *first = parse_term(p);
    Cond *group;
    const char *joint;

    if (!is_sign(peek(p), "&&") && !is_sign(peek(p), "||"))
        return first;

    joint = peek(p)->text;
    group = xmalloc(sizeof *group);
    memset(group, 0, sizeof *group);
    group->kind = strcmp(joint, "&&") == 0 ? C_AND : C_OR;
    group->line = first->line;
    group->kids = xmalloc(sizeof *group->kids);
    group->kids[group->nkids++] = first;

    while (is_sign(peek(p), "&&") || is_sign(peek(p), "||")) {
        Token *t = next(p);

        if (strcmp(t->text, joint) != 0)
            error_at(p->path, t->line, "&& and || are mixed without parentheses\n"
                     "Put parentheses around the tests that belong together, "
                     "as in: a = 1 || (b = 2 && c = 3)");
        group->kids = xrealloc(group->kids, (group->nkids + 1) * sizeof *group->kids);
        group->kids[group->nkids++] = parse_term(p);
    }
    return group;
}

/* return  or  return VALUE  or  return f(...).  The last is two statements,
 * as if written mov f(...), RESULT and then return RESULT: the call goes
 * into B here, and S returns what it left. */
static void parse_return(Parser *p, Block *b, Stmt *s)
{
    next(p);    /* return */
    s->kind = S_RETURN;
    if (at_result(p)) {
        Stmt *call = new_stmt(S_CALL, s->line);

        parse_result(p, call);
        call->has_dest = 1;
        call->dest.kind = A_RESULT;
        call->dest.line = s->line;
        s->has_value = 1;
        s->value = call->dest;
        expect_stmt_end(p, "the call");
        add_stmt(b, call);
        free(call);
        return;
    }
    if (!at_line_end(p) && !is_punct(peek(p), '}')) {
        s->has_value = 1;
        parse_operand(p, &s->value, "the value to return");
        if (s->value.kind == A_STRING)
            error_at(p->path, s->value.line, "a string cannot be returned\n"
                     "Functions return numbers.");
    }
    expect_stmt_end(p, "return");
}

/*
 * After a register R has been read: "-" and another numbered register
 * make a range, both ends included (stage 8): r8-r11, xmm0-xmm15.  Puts
 * every register of it in LIST and returns how many.
 */
static int reg_range(Parser *p, Reg r, int line, Reg *list)
{
    Token *t;
    Reg last;
    int n = 0, i;

    if (!is_punct(peek(p), '-')) {
        list[0] = r;
        return 1;
    }
    next(p);
    t = next(p);
    last = t->kind == T_WORD ? reg_lookup(t->text) : REG_NONE;
    if (last == REG_NONE)
        error_at(p->path, t->line, "expected a register after %s-, found %s\n"
                 "A range names its first and last register, such as: r8-r11",
                 reg_names[r], describe(t));
    if (!((r >= R8 && r <= R15 && last >= R8 && last <= R15) || (IS_XMM(r) && IS_XMM(last))))
        error_at(p->path, line, "%s-%s is not a range of numbered registers\n"
                 "A range runs from r8 to r15, or from xmm0 to xmm15, such as r8-r11.  "
                 "Write the others one by one.", reg_names[r], reg_names[last]);
    if (last <= r)
        error_at(p->path, line, "%s-%s runs backwards\n"
                 "Write the lower register first, as in: %s-%s", reg_names[r], reg_names[last],
                 reg_names[last], reg_names[r]);
    for (i = r; i <= (int)last; i++)
        list[n++] = (Reg)i;
    return n;
}

/* A list of registers after preserve or restore: rcx, rdx */
static void parse_reg_list(Parser *p, Stmt *s, const char *word)
{
    for (;;) {
        Token *t = peek(p);
        Reg r = t->kind == T_WORD ? reg_lookup(t->text) : REG_NONE;
        int i;

        if (r == REG_NONE)
            error_at(p->path, t->line, "expected a register after %s, found %s\n"
                     "%s names registers, such as: %s rcx, rdx", word, describe(t),
                     word, word);
        next(p);
        if (r == RSP)
            error_at(p->path, t->line, "rsp cannot be preserved or restored\n"
                     "It holds the stack pointer, which every function gives back as it "
                     "found it.");
        {
            Reg range[REG_COUNT];
            int n = reg_range(p, r, t->line, range), k;

            for (k = 0; k < n; k++) {
                for (i = 0; i < s->nregs; i++)
                    if (s->regs[i] == range[k])
                        error_at(p->path, t->line, "%s is listed twice\n"
                                 "Remove one of them.", reg_names[range[k]]);
                s->regs[s->nregs++] = range[k];
            }
        }
        if (!is_punct(peek(p), ','))
            break;
        next(p);
    }
}

/* preserve [rcx, rdx]   or   preserve [rcx, rdx] { ... } */
static void parse_preserve(Parser *p, Stmt *s)
{
    next(p);    /* preserve */
    s->kind = S_PRESERVE;
    if (at_line_end(p) || is_punct(peek(p), '{') || is_punct(peek(p), '}'))
        s->all = 1;
    else
        parse_reg_list(p, s, "preserve");
    if (is_punct(peek(p), '{')) {
        s->has_block = 1;
        open_block(p, &s->body, "preserve", "preserve rcx { ... }");
    }
    expect_stmt_end(p, "preserve");
}

/* restore [rcx, rdx]   or   restore except rax */
static void parse_restore(Parser *p, Stmt *s)
{
    next(p);    /* restore */
    s->kind = S_RESTORE;
    if (is_word(peek(p), "except")) {
        Token *t = next(p);

        s->except = 1;
        if (at_line_end(p) || is_punct(peek(p), '}'))
            error_at(p->path, t->line, "expected a register after except\n"
                     "Write it as: restore except rax");
        parse_reg_list(p, s, "restore except");
    } else if (at_line_end(p) || is_punct(peek(p), '}')) {
        s->all = 1;
    } else {
        parse_reg_list(p, s, "restore");
    }
    expect_stmt_end(p, "restore");
}

/* A list of variable names after uses or changes, in an asm block. */
static void asm_vars(Parser *p, Listed **list, int *n, Decl *d, int allow_regs)
{
    for (;;) {
        Token *w = next(p);
        Reg reg = w->kind == T_WORD ? reg_lookup(w->text) : REG_NONE;

        if (w->kind != T_WORD)
            error_at(p->path, w->line, "expected a name, found %s\n"
                     "List names separated by commas.", describe(w));
        if (reg != REG_NONE) {
            Reg range[REG_COUNT];
            int nr, k;

            if (!allow_regs)
                error_at(p->path, w->line, "uses lists variables, not registers\n"
                         "Put %s in reads.", w->text);
            nr = reg_range(p, reg, w->line, range);
            for (k = 0; k < nr; k++) {
                if (d->nchanges >= REG_COUNT)
                    error_at(p->path, w->line, "a register is listed twice in changes\n"
                             "Remove one of them.");
                d->change_line[d->nchanges] = w->line;
                d->changes[d->nchanges++] = range[k];
            }
        } else {
            Listed v;

            v.name = w->text;
            v.line = w->line;
            *list = xrealloc(*list, (size_t)(*n + 1) * sizeof **list);
            (*list)[(*n)++] = v;
        }
        if (!is_punct(peek(p), ','))
            return;
        next(p);
    }
}

/* asm reads rdi returns rax uses rate changes rcx, total { raw lines } */
static void parse_asm(Parser *p, Stmt *s)
{
    static const char *const order[5] = { "reads", "returns", "uses", "changes", "asks" };
    Decl *d = xmalloc(sizeof *d);
    int last = -1, i;
    Token *t;

    next(p);    /* asm */
    s->kind = S_ASM;
    memset(d, 0, sizeof *d);
    d->name = "the asm block";
    d->line = s->line;
    d->file = p->path;
    d->result_reg = REG_NONE;
    s->asm_decl = d;

    for (;;) {
        int which = -1;

        t = peek(p);
        for (i = 0; i < 5; i++)
            if (is_word(t, order[i]))
                which = i;
        if (which < 0)
            break;
        if (which <= last)
            error_at(p->path, t->line, "%s is out of place in this asm block\n"
                     "Write the parts in this order, each once: reads, returns, uses, changes, asks.",
                     t->text);
        last = which;
        next(p);
        if (which == 0) {
            for (;;) {
                Reg r = parse_reg(p, "reads", "List the registers the block reads, such as: "
                                  "reads rdi, rsi");
                Reg range[REG_COUNT];
                int n = reg_range(p, r, t->line, range), k;

                for (k = 0; k < n; k++)
                    d->reads[d->nreads++ % REG_COUNT] = range[k];
                if (!is_punct(peek(p), ','))
                    break;
                next(p);
            }
        } else if (which == 1) {
            d->result_reg = parse_reg(p, "returns", "Write it as: returns rax");
            d->has_result = 1;
            d->result_line = t->line;
        } else if (which == 2) {
            asm_vars(p, &d->uses, &d->nuses, d, 0);
        } else if (which == 4) {
            parse_asks(p, d, "this asm block");
        } else {
            asm_vars(p, &d->change_vars, &d->nchange_vars, d, 1);
        }
    }

    t = next(p);
    if (!is_punct(t, '{'))
        error_at(p->path, t->line, "expected {, or reads, returns, uses, changes or asks, found %s\n"
                 "Write it as: asm reads rdi returns rax changes rcx {", describe(t));
    if (!at_line_end(p))
        error_at(p->path, peek(p)->line, "the lines of an asm block start on the line after {\n"
                 "Put each GAS line on a line of its own, and } alone on the last.");
    skip_newlines(p);
    while (peek(p)->kind == T_RAW) {
        Token *raw = next(p);

        s->raw = xrealloc(s->raw, (size_t)(s->nraw + 1) * sizeof *s->raw);
        s->raw_line = xrealloc(s->raw_line, (size_t)(s->nraw + 1) * sizeof *s->raw_line);
        s->raw[s->nraw] = raw->text;
        s->raw_line[s->nraw++] = raw->line;
        skip_newlines(p);
    }
    t = next(p);
    if (!is_punct(t, '}'))
        error_at(p->path, s->line, "the asm block on this line has no closing }\n"
                 "Put } alone on the line after its last GAS line.");
    if (s->nraw == 0)
        error_at(p->path, s->line, "this asm block has no lines\n"
                 "Put the GAS lines between { and }.");
    s->body.close_line = t->line;
    expect_stmt_end(p, "}");
}

/* if TEST { ... } [else { ... }], or else if TEST { ... } as often as wanted */
static void parse_if(Parser *p, Stmt *s)
{
    next(p);    /* if */
    s->kind = S_IF;
    s->cond = parse_cond(p);       /* one test, or several joined (stage 8) */
    open_block(p, &s->body, "the test", "if a = 1 || b = 2 { ... }");
    parse_else(p, s);
    expect_stmt_end(p, "}");
}

static void parse_statement(Parser *p, Block *b)
{
    Token *t = peek(p);
    Stmt *s = new_stmt(S_CALL, t->line);

    if (is_word(t, "call")) {
        next(p);
        parse_call(p, s);
        expect_stmt_end(p, "the call");
    } else if (is_word(t, "ask")) {
        parse_ask(p, s);
        expect_stmt_end(p, "the ask");
    } else if (t->kind == T_WORD && (in_list(one_operand_ops, t->text)
                                     || in_list(two_operand_ops, t->text))) {
        s->kind = S_OP;
        parse_op(p, s);
    } else if (is_jump_word(t)) {
        parse_jump(p, s);
    } else if (is_word(t, "loop")) {
        parse_loop(p, s);
    } else if (is_word(t, "break") || is_word(t, "continue")) {
        parse_break(p, s);
    } else if (is_word(t, "if")) {
        parse_if(p, s);
    } else if (is_word(t, "return")) {
        parse_return(p, b, s);
    } else if (is_word(t, "asm")) {
        parse_asm(p, s);
    } else if (is_word(t, "preserve")) {
        parse_preserve(p, s);
    } else if (is_word(t, "restore")) {
        parse_restore(p, s);
    } else if (is_word(t, "trap")) {
        next(p);
        s->kind = S_TRAP;
        expect_stmt_end(p, "trap");
    } else if (is_word(t, "else")) {
        error_at(p->path, t->line, "else must follow the } of a jump block or an if\n"
                 "Write it on the same line: } else {");
    } else if (is_word(t, "regs") || is_word(t, "stack")) {
        error_at(p->path, t->line, "%s must come once, at the top of the function\n"
                 "Move it above the first statement.", t->text);
    } else if (is_word(t, "js") || is_word(t, "jns")) {
        int below = is_word(t, "js");

        error_at(p->path, t->line, "%s is not part of JP10\n"
                 "To test for a number %s, write cmp 0, n and then %s, or if n %s 0.", t->text,
                 below ? "below 0" : "that is 0 or more", below ? "jl" : "jge",
                 below ? "<" : ">=");
    } else if (t->kind == T_WORD && in_list(foreign_jumps, t->text)) {
        error_at(p->path, t->line, "%s is not part of JP10\n"
                 "To leave a loop use break, and to go back to its first line use continue.",
                 t->text);
    } else if (t->kind == T_WORD && instead_text(t->text) != NULL) {
        error_at(p->path, t->line, "%s is not part of JP10\n"
                 "Use %s", t->text, instead_text(t->text));
    } else if (t->kind == T_WORD && is_punct(peek_at(p, 1), '(')) {
        error_at(p->path, t->line, "a call needs call or mov in front of it\n"
                 "Write call %s(...), or mov %s(...), x to keep the result.",
                 t->text, t->text);
    } else if (t->kind == T_WORD) {
        no_bit_op(p, t);
        error_at(p->path, t->line, "%s is not a statement JP10 knows\n"
                 "Check the spelling.", t->text);
    } else {
        error_at(p->path, t->line, "expected a statement, found %s\n"
                 "A statement is an instruction, a jump, a loop, an if, a call, return, "
                 "preserve or restore.", describe(t));
    }
    add_stmt(b, s);
    free(s);
}

/* The statements of a block, up to and including its closing }. */
static void parse_block(Parser *p, Block *b, const char *owner, int open_line)
{
    memset(b, 0, sizeof *b);
    for (;;) {
        Token *t;

        skip_newlines(p);
        t = peek(p);
        if (is_punct(t, '}'))
            break;
        if (t->kind == T_EOF || starts_new_part(t))
            error_at(p->path, open_line, "the { of %s on this line has no closing }\n"
                     "Add a } after its last statement.", owner);
        parse_statement(p, b);
    }
    b->close_line = next(p)->line;
}

/* regs REG NAME : TYPE, with more entries on the lines below. */
static void parse_regs(Parser *p, FuncDef *f)
{
    next(p);    /* regs */
    for (;;) {
        RegEntry r;
        Token *t;

        r.line = peek(p)->line;
        r.reg = parse_reg(p, "regs", "Write it as: regs r12 n : i64");
        t = next(p);
        if (t->kind != T_WORD)
            error_at(p->path, t->line, "expected a name after %s, found %s\n"
                     "Write it as: regs %s n : i64", reg_names[r.reg], describe(t),
                     reg_names[r.reg]);
        r.name = t->text;
        t = next(p);
        if (!is_punct(t, ':'))
            error_at(p->path, t->line, "expected : after %s, found %s\n"
                     "Write it as: regs %s %s : i64", r.name, describe(t),
                     reg_names[r.reg], r.name);
        r.type = parse_type(p, 1);
        expect_line_end(p, "the type", "Put each register on a line of its own.");

        f->regs = xrealloc(f->regs, (f->nregs + 1) * sizeof *f->regs);
        f->regs[f->nregs++] = r;

        /* Another entry starts with a register name. */
        skip_newlines(p);
        if (peek(p)->kind != T_WORD || reg_lookup(peek(p)->text) == REG_NONE)
            break;
    }
}

/* stack NAME : TYPE, with more entries on the lines below. */
static void parse_stack(Parser *p, FuncDef *f)
{
    next(p);    /* stack */
    for (;;) {
        /* a stack entry may be a reads pointer (after 1.0.1) */
        parse_buf(p, &f->stack, &f->nstack, "digits : u8[24]", 1);
        skip_newlines(p);
        if (peek(p)->kind != T_WORD || !is_punct(peek_at(p, 1), ':'))
            break;
    }
}

static void parse_function(Parser *p, Program *prog)
{
    Token *keyword = next(p);
    Token *name, *t;
    FuncDef f;

    if (!is_word(keyword, "function"))
        error_at(p->path, keyword->line, "expected function NAME {, found %s\n"
                 "Each function in the code section starts with: function NAME {",
                 describe(keyword));

    name = next(p);
    if (name->kind != T_WORD)
        error_at(p->path, name->line, "expected a name after function, found %s\n"
                 "Write it as: function start {", describe(name));
    t = next(p);
    if (!is_punct(t, '{'))
        error_at(p->path, t->line, "expected { after function %s, found %s\n"
                 "Write it as: function %s {", name->text, describe(t), name->text);

    memset(&f, 0, sizeof f);
    f.name = name->text;
    f.line = keyword->line;

    /* regs and stack, at the top, in either order, each once. */
    for (;;) {
        skip_newlines(p);
        if (is_word(peek(p), "regs")) {
            if (f.regs != NULL)
                error_at(p->path, peek(p)->line, "regs must come once, at the top of the "
                         "function\nPut all its entries in one regs.");
            parse_regs(p, &f);
        } else if (is_word(peek(p), "stack")) {
            if (f.stack != NULL)
                error_at(p->path, peek(p)->line, "stack must come once, at the top of the "
                         "function\nPut all its entries in one stack.");
            parse_stack(p, &f);
        } else {
            break;
        }
    }

    {
        char owner[300];

        snprintf(owner, sizeof owner, "function %s", f.name);
        parse_block(p, &f.body, xstrdup(owner), f.line);
    }
    f.end_line = f.body.close_line;
    expect_line_end(p, "}", "Put the closing } on a line of its own.");

    prog->funcs = xrealloc(prog->funcs, (prog->nfuncs + 1) * sizeof *prog->funcs);
    prog->funcs[prog->nfuncs++] = f;
}

static void parse_code_section(Parser *p, Program *prog)
{
    next(p);    /* "code" */
    expect_line_end(p, "code", "Start the functions on the lines below code.");

    for (;;) {
        skip_newlines(p);
        if (peek(p)->kind == T_EOF)
            break;
        if (starts_new_part(peek(p)) && !is_word(peek(p), "function"))
            break;
        parse_function(p, prog);
    }
}

/* ------------------------------------------------------------------ */
/* The whole program                                                  */
/* ------------------------------------------------------------------ */

/* The sections, in the order they must appear (chapter 3). */
#define NSECTIONS 7
static const char *const section_order[NSECTIONS] = {
    "const", "struct", "data", "buffers", "text", "functions", "code"
};

Program *parse_program(const Source *src, const TokenList *toks)
{
    Parser p;
    Program *prog = xmalloc(sizeof *prog);
    Token *t;
    int seen_line[NSECTIONS] = { 0 };   /* where each section started */
    int last = -1;                      /* the latest section so far */

    memset(prog, 0, sizeof *prog);
    prog->src = src;
    prog->toks = *toks;
    p.toks = toks;
    p.pos = 0;
    p.path = toks->path;
    p.public_entry = 0;
    p.depth = 0;
    p.src = src;

    /* program NAME, or library NAME (chapter 5) */
    skip_newlines(&p);
    t = next(&p);
    if (is_word(t, "library"))
        prog->is_library = 1;
    else if (!is_word(t, "program"))
        error_at(p.path, t->line, "the file must start with: program NAME\n"
                 "Add a first line such as: program hello");
    prog->line = t->line;
    t = next(&p);
    if (t->kind != T_WORD)
        error_at(p.path, t->line, "expected the %s's name after %s, found %s\n"
                 "Write it as: %s", prog->is_library ? "library" : "program",
                 prog->is_library ? "library" : "program", describe(t),
                 prog->is_library ? "library print" : "program hello");
    prog->name = t->text;
    expect_line_end(&p, prog->is_library ? "the library's name" : "the program's name",
                    prog->is_library ? "The first line is only: library NAME"
                                     : "The first line is only: program NAME");

    /* use NAME: one library on each line, straight after the first line */
    for (;;) {
        int i;

        skip_newlines(&p);
        t = peek(&p);
        if (!is_word(t, "use"))
            break;
        next(&p);
        /* (A library may use another library from stage 7.) */
        t = next(&p);
        if (t->kind != T_WORD)
            error_at(p.path, t->line, "expected a library's name after use, found %s\n"
                     "Write it as: use print", describe(t));
        for (i = 0; i < prog->nuses; i++)
            if (strcmp(prog->uses[i], t->text) == 0)
                error_at(p.path, t->line, "%s is already in use, on line %d\n"
                         "Remove this line.", t->text, prog->use_lines[i]);
        prog->uses = xrealloc(prog->uses, (size_t)(prog->nuses + 1) * sizeof *prog->uses);
        prog->use_lines = xrealloc(prog->use_lines,
                                   (size_t)(prog->nuses + 1) * sizeof *prog->use_lines);
        prog->uses[prog->nuses] = t->text;
        prog->use_lines[prog->nuses++] = t->line;
        expect_line_end(&p, "the library's name", "Put each library on a use line of its own.");
    }

    /* link lines (stage 8), straight after the use lines */
    for (;;) {
        skip_newlines(&p);
        if (!is_word(peek(&p), "link"))
            break;
        parse_link(&p, prog);
    }

    for (;;) {
        int which = -1, i;

        skip_newlines(&p);
        t = peek(&p);
        if (t->kind == T_EOF)
            break;

        for (i = 0; i < NSECTIONS; i++)
            if (is_word(t, section_order[i]))
                which = i;

        if (which < 0) {
            if (is_word(t, "use"))
                error_at(p.path, t->line, "use lines come straight after the first line\n"
                         "Move it up, before the sections.");
            if (is_word(t, "link"))
                error_at(p.path, t->line, "link lines come straight after the use lines\n"
                         "Move it up, before the sections.");
            if (is_word(t, "program") || is_word(t, "library"))
                error_at(p.path, t->line, "%s can only appear once, on the first line\n"
                         "Remove this line.", t->text);
            if (is_word(t, "function"))
                error_at(p.path, t->line, "a function body must be in the code section\n"
                         "Add a line with code above it.");
            /* A C function's line belongs in the functions section. */
            if (is_word(t, "c") && peek_at(&p, 1)->kind == T_WORD)
                error_at(p.path, t->line, "a c line belongs in the functions section\n"
                         "Move it below the line: functions");
            error_at(p.path, t->line, "expected a section name, found %s\n"
                     "Sections start with const, struct, data, buffers, text, functions "
                     "or code.", describe(t));
        }

        if (seen_line[which] != 0)
            error_at(p.path, t->line, "there is already a %s section, on line %d\n"
                     "Put everything for %s in one section.",
                     section_order[which], seen_line[which], section_order[which]);
        if (which < last)
            error_at(p.path, t->line, "the %s section must come before the %s section\n"
                     "Sections go in this order: const, struct, data, buffers, text, "
                     "functions, code.",
                     section_order[which], section_order[last]);
        seen_line[which] = t->line;
        last = which;

        if (is_word(t, "const"))
            parse_entries(&p, prog, "const", parse_const_entry);
        else if (is_word(t, "struct"))
            parse_entries(&p, prog, "struct", parse_struct_entry);
        else if (is_word(t, "buffers"))
            parse_entries(&p, prog, "buffers", parse_buffers_entry);
        else if (is_word(t, "data"))
            parse_entries(&p, prog, "data", parse_data_entry);
        else if (is_word(t, "text"))
            parse_entries(&p, prog, "text", parse_text_entry);
        else if (is_word(t, "functions"))
            parse_functions_section(&p, prog);
        else
            parse_code_section(&p, prog);
    }

    prog->functions_line = seen_line[5];
    prog->code_line = seen_line[6];
    return prog;
}

/* ------------------------------------------------------------------ */
/* The declarations file                                              */
/* ------------------------------------------------------------------ */

/* The registers that hold system call arguments, in order (chapter 5). */
static const Reg syscall_arg_regs[MAX_SYSCALL_PARAMS] = { RDI, RSI, RDX, R10, R8, R9 };

static Type *new_type(char letter, int bits)
{
    Type *ty = xmalloc(sizeof *ty);

    memset(ty, 0, sizeof *ty);      /* no struct, no length, no reads */
    ty->letter = letter;
    ty->bits = bits;
    return ty;
}

/*
 * A type: i8 ... u64, a pointer such as *u8 or reads *u8, a struct's name,
 * or any of these with an array length: u8[64], Item[COUNT].
 */
/*
 * A type without an array suffix: a number, a struct, or pointers to
 * one: i32, Item, *u8, **u8, reads *Item.
 */
static Type *parse_base_type(Parser *p, int allow_reads)
{
    Token *t = next(p);
    int reads = 0;
    Type *ty = NULL;

    if (allow_reads && is_word(t, "reads")) {
        reads = 1;
        t = next(p);
        if (!is_punct(t, '*'))
            error_at(p->path, t->line, "reads must be followed by a pointer type, found %s\n"
                     "Write it as: reads *u8", describe(t));
    }

    if (is_punct(t, '*')) {
        ty = new_type('*', 64);
        ty->reads = reads;
        /* what it points to may be a reads pointer: *reads *u8, a list of
         * texts that cannot be changed (after 1.0.1) */
        deeper(p, t->line);
        ty->to = parse_base_type(p, 1);
        p->depth--;
        ty->line = t->line;
        return ty;
    }

    if (t->kind == T_WORD) {
        const char *w = t->text;
        int bits = atoi(w + 1);

        if ((w[0] == 'i' || w[0] == 'u')
            && (strcmp(w + 1, "8") == 0 || strcmp(w + 1, "16") == 0
                || strcmp(w + 1, "32") == 0 || strcmp(w + 1, "64") == 0))
            ty = new_type(w[0], bits);
        else if (strcmp(w, "f32") == 0 || strcmp(w, "f64") == 0)
            ty = new_type('f', bits);       /* a decimal (stage 8) */
        else if (strcmp(w, "callback") == 0)
            ty = new_type('c', 64);         /* a function C calls (stage 8);
                                               check.c allows it only in c lines */
        else if (!is_reserved_word(w)) {
            /* a struct's name, found by check.c */
            ty = new_type('s', 0);
            ty->sname = t->text;
        }
    }
    if (ty == NULL)
        error_at(p->path, t->line, "expected a type, found %s\n"
                 "Types are i8 i16 i32 i64, u8 u16 u32 u64, a pointer such as *u8, a "
                 "struct's name, or an array such as u8[64].", describe(t));
    ty->line = t->line;
    return ty;
}

/*
 * A type, with an optional array suffix that applies to everything
 * before it: u8[64] is 64 bytes, and *u8[4] is an array of four
 * pointers.  A pointer to a whole array cannot be written: a pointer to
 * the item type does that job (chapter 3).
 */
static Type *parse_type(Parser *p, int allow_reads)
{
    Type *ty = parse_base_type(p, allow_reads);

    /* An array: TYPE[LENGTH] */
    if (is_punct(peek(p), '[')) {
        Type *arr = new_type('a', 0);
        Token *close;

        next(p);
        arr->to = ty;
        arr->line = ty->line;
        arr->count_expr = parse_sum(p);
        close = next(p);
        if (!is_punct(close, ']'))
            error_at(p->path, close->line, "expected ] after the length, found %s\n"
                     "Write it as: u8[64]", describe(close));
        if (is_punct(peek(p), '['))
            error_at(p->path, peek(p)->line, "an array has one length\n"
                     "For more, use an array of structs, as in: Row[8] with "
                     "struct Row { cells: u8[8] }");
        return arr;
    }
    return ty;
}

/* A register name, or an error that says which one is wanted. */
static Reg parse_reg(Parser *p, const char *what, const char *hint)
{
    Token *t = next(p);
    Reg r = (t->kind == T_WORD) ? reg_lookup(t->text) : REG_NONE;

    if (r == REG_NONE)
        error_at(p->path, t->line, "expected a register for %s, found %s\n%s",
                 what, describe(t), hint);
    return r;
}

/*
 * One parameter: rdi fd: i32.  A system call may also mark a length as
 * the .len of an earlier text pointer: rdx len: i64 = buf.len.
 */
static void parse_param(Parser *p, Decl *d, int number, const char *order_hint)
{
    Param *pa = &d->params[d->nparams];
    char what[80];
    Token *t;

    snprintf(what, sizeof what, "argument %d of %s", number, d->name);
    pa->line = peek(p)->line;
    pa->reg = parse_reg(p, what, order_hint);
    if (d->is_syscall && pa->reg != syscall_arg_regs[d->nparams])
        error_at(p->path, pa->line, "argument %d of %s must be in %s, not %s\n%s",
                 d->nparams + 1, d->name, reg_names[syscall_arg_regs[d->nparams]],
                 reg_names[pa->reg], order_hint);

    t = next(p);
    if (t->kind != T_WORD)
        error_at(p->path, t->line, "expected a name after %s, found %s\n"
                 "Write each argument as: rdi fd: i32",
                 reg_names[pa->reg], describe(t));
    pa->name = t->text;

    t = next(p);
    if (!is_punct(t, ':'))
        error_at(p->path, t->line, "expected : after %s, found %s\n"
                 "Write each argument as: rdi fd: i32", pa->name, describe(t));

    pa->type = parse_type(p, 1);
    syscall_type(p, d, pa->type);
    pa->length_of = -1;

    /* A length marked as the .len of an earlier text pointer:
     *     rdx len: i64 = buf.len */
    if (d->is_syscall && is_punct(peek(p), '=')) {
        Token *of;
        int j, found = -1;

        next(p);    /* the = */
        of = next(p);
        if (of->kind != T_WORD || !is_punct(peek(p), '.') || !is_word(peek_at(p, 1), "len"))
            error_at(p->path, of->line, "expected NAME.len after =, found %s\n"
                     "Mark a length as: rdx len: i64 = buf.len", describe(of));
        next(p);    /* the dot */
        next(p);    /* len */

        for (j = 0; j < d->nparams; j++)
            if (strcmp(d->params[j].name, of->text) == 0)
                found = j;
        if (found < 0)
            error_at(p->path, of->line, "%s is not an earlier argument of %s\n"
                     "A length can only be the .len of an argument before it.",
                     of->text, d->name);
        if (d->params[found].type->letter != '*'
            || d->params[found].type->to->letter != 'u'
            || d->params[found].type->to->bits != 8)
            error_at(p->path, of->line, "%s is not a *u8, so it has no .len\n"
                     "Only a text pointer (*u8) has a length.", of->text);
        if (pa->type->letter != 'i' && pa->type->letter != 'u')
            error_at(p->path, of->line, "%s is a pointer, so it cannot hold a length\n"
                     "Declare the length as a number, as in: rdx len: i64 = buf.len",
                     pa->name);
        for (j = 0; j < d->nparams; j++)
            if (d->params[j].length_of == found)
                error_at(p->path, of->line, "%s already has its length in %s\n"
                         "Remove one of the two marks.", of->text, d->params[j].name);
        pa->length_of = found;
    }
    d->nparams++;
}

static void parse_syscall_params(Parser *p, Decl *d)
{
    static const char order_hint[] =
        "System call arguments go in rdi, rsi, rdx, r10, r8 and r9, in that order.";
    Token *t;

    if (is_punct(peek(p), ')')) {
        next(p);
        return;
    }
    for (;;) {
        if (d->nparams == MAX_SYSCALL_PARAMS)
            error_at(p->path, peek(p)->line, "%s has more than %d arguments\n"
                     "A system call takes at most %d.", d->name, MAX_SYSCALL_PARAMS,
                     MAX_SYSCALL_PARAMS);
        parse_param(p, d, d->nparams + 1, order_hint);

        t = next(p);
        if (is_punct(t, ')'))
            break;
        if (!is_punct(t, ','))
            error_at(p->path, t->line, "expected , or ) after argument %d of %s, found %s\n"
                     "Separate the arguments with commas and close the list with ).",
                     d->nparams, d->name, describe(t));
    }
}

static void parse_syscall(Parser *p, Program *prog)
{
    Token *t = next(p);
    Decl d;
    int i;

    memset(&d, 0, sizeof d);
    d.file = p->path;
    d.is_syscall = 1;
    d.result_reg = REG_NONE;

    if (is_word(t, "const")) {
        add_const(p, prog, entry_name(p, "const O_RDONLY = 0"));
        return;
    }
    if (!is_word(t, "syscall"))
        error_at(p->path, t->line, "expected syscall or const, found %s\n"
                 "Each declaration in this file starts with: syscall NUMBER name(...), or "
                 "const NAME = value",
                 describe(t));
    d.line = t->line;

    t = next(p);
    if (t->kind != T_NUMBER)
        error_at(p->path, t->line, "expected the system call number after syscall, found %s\n"
                 "Write it as: syscall 1 write(...)", describe(t));
    d.number = t->value;

    t = next(p);
    if (t->kind != T_WORD)
        error_at(p->path, t->line, "expected a name after the system call number, found %s\n"
                 "Write it as: syscall 1 write(...)", describe(t));
    d.name = t->text;

    for (i = 0; i < prog->nsys; i++)
        if (strcmp(prog->sys[i].name, d.name) == 0)
            error_at(p->path, d.line, "%s is already declared, on line %d\n"
                     "Remove one of the two declarations.", d.name, prog->sys[i].line);

    t = next(p);
    if (!is_punct(t, '('))
        error_at(p->path, t->line, "expected ( after %s, found %s\n"
                 "Write it as: syscall %llu %s(rdi name: type, ...)",
                 d.name, describe(t), d.number, d.name);
    parse_syscall_params(p, &d);
    expect_line_end(p, "the arguments", "Put returns and changes on lines of their own.");

    /* Then any number of returns and changes lines. */
    parse_contract_lines(p, &d);

    prog->sys = xrealloc(prog->sys, (prog->nsys + 1) * sizeof *prog->sys);
    prog->sys[prog->nsys++] = d;
}

void parse_syscalls(Program *prog, const TokenList *toks)
{
    Parser p;

    p.toks = toks;
    p.pos = 0;
    p.path = toks->path;
    p.public_entry = 0;
    p.depth = 0;
    p.src = NULL;

    for (;;) {
        skip_newlines(&p);
        if (peek(&p)->kind == T_EOF)
            break;
        parse_syscall(&p, prog);
    }
}

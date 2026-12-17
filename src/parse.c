/*
 * parse.c - step 2: build the program as a tree.
 *
 * Stage 3 understands this much of a source file:
 *
 *   program NAME
 *
 *   const   NAME = 100                 (a number, a character or a const)
 *   data    NAME : i64 = 0             (i8 ... i64, u8 ... u64)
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
 *
 *       mov 1, n                       (an instruction, maybe with via REG)
 *       fit big, small
 *       je { ... } else { ... }        (a jump skips a block)
 *       jle loop outer { ... } jg      (a loop, with jumps before and after)
 *       je break outer                 (break and continue, with a jump or not)
 *       if a = 1 || (b < 2 && c > 3) { ... } else { ... }
 *       call NAME(argument, ...)
 *       mov NAME(argument, ...), place (keep the result)
 *       return  or  return VALUE
 *       preserve rcx, rdx  /  restore  /  restore except rax
 *       preserve rcx { ... }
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
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "jp10.h"

typedef struct {
    const TokenList *toks;
    int pos;
    const char *path;
} Parser;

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
    case T_NUMBER:  snprintf(buf, sizeof buf, "the number %s", t->text); return buf;
    case T_PUNCT:   snprintf(buf, sizeof buf, "'%s'", t->text); return buf;
    case T_WORD:    snprintf(buf, sizeof buf, "'%s'", t->text); return buf;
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
static Reg parse_reg(Parser *p, const char *what, const char *hint);
static const Reg syscall_arg_regs[MAX_SYSCALL_PARAMS];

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
    "shl", "shr", "sar", "imul", "fit", NULL
};

/* The jumps of JP10 (chapter 4). */
static const char *const jump_words[] = {
    "je", "jne", "jz", "jnz", "jl", "jle", "jg", "jge",
    "jb", "jbe", "ja", "jae", "jo", "jno", NULL
};

/* Processor jumps that are not part of JP10. */
static const char *const foreign_jumps[] = {
    "jmp", "js", "jns", "jc", "jnc", "jpe", "jpo", "jna", "jnae", "jnb", "jnbe",
    "jnl", "jnle", "jng", "jnge", "jecxz", "jrcxz", "jcxz", NULL
};

/* Sections that come in later stages. */
static const char *const later_sections[] = { "struct", "buffers", NULL };

/* Statements that come in later stages, and the stage of each (chapter 11). */
static const char *const later_statements[] = {
    "lea", "div", "idiv", "stack", "asm", "jp",
    "addsd", "subsd", "mulsd", "divsd", "addss", "subss", "mulss", "divss",
    "ucomisd", "ucomiss", "cvtsi2sd", "cvtsi2ss", "cvttsd2si", "cvttss2si",
    NULL
};
static const int later_stage[] = {
    4, 5, 5, 4, 4, 8,
    8, 8, 8, 8, 8, 8, 8, 8,
    8, 8, 8, 8, 8, 8
};

static int stage_of(const char *word)
{
    int i;

    for (i = 0; later_statements[i] != NULL; i++)
        if (strcmp(later_statements[i], word) == 0)
            return later_stage[i];
    return 0;
}

/* Other words JP10 keeps for itself. */
static const char *const keywords[] = {
    "program", "const", "struct", "data", "buffers", "text", "functions", "code",
    "function", "regs", "call", "loop", "if", "else", "break", "continue", "via",
    "use", "returns", "uses", "changes", "never", "reads", "syscall", "except",
    "sizeof", "as", "return", "preserve", "restore", NULL
};

int is_reserved_word(const char *word)
{
    return in_list(keywords, word) || in_list(one_operand_ops, word)
        || in_list(two_operand_ops, word) || in_list(jump_words, word)
        || in_list(foreign_jumps, word) || in_list(later_statements, word)
        || reg_lookup(word) != REG_NONE;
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
    return in_list(later_sections, t->text)
        || is_word(t, "program") || is_word(t, "use") || is_word(t, "const")
        || is_word(t, "data") || is_word(t, "text") || is_word(t, "functions")
        || is_word(t, "code") || is_word(t, "function");
}

/* ------------------------------------------------------------------ */
/* Operands                                                           */
/* ------------------------------------------------------------------ */

/*
 * One operand or argument: a number, a string, a name, name.len, or a
 * minus sign before a number or a name.  'what' names it in messages,
 * such as "argument 2".
 */
static void parse_operand(Parser *p, Arg *a, const char *what)
{
    /* An argument of a call is named "argument N"; anything else is an
     * operand of an instruction or a value. */
    int in_call = strncmp(what, "argument", 8) == 0;
    Token *t = next(p);

    memset(a, 0, sizeof *a);
    a->line = t->line;

    if (is_punct(t, '-')) {
        Token *n = next(p);

        if (n->kind == T_NUMBER) {
            a->kind = A_NUMBER;
            a->negative = (n->value != 0);
            a->value = n->value;
            a->text = n->text;
            return;
        }
        if (n->kind == T_WORD && !is_punct(peek(p), '(') && !is_punct(peek(p), '.')
            && !is_punct(peek(p), '[')) {
            a->kind = A_NAME;
            a->negative = 1;
            a->name = n->text;
            return;
        }
        error_at(p->path, n->line, "expected a number or a constant after -, found %s\n"
                 "Only a number or a constant can follow a minus sign, as in -1.",
                 describe(n));
    }

    if (t->kind == T_NUMBER) {
        a->kind = A_NUMBER;
        a->value = t->value;
        a->text = t->text;
        return;
    }

    if (t->kind == T_STRING) {
        a->kind = A_STRING;
        a->bytes = t->bytes;
        a->len = t->len;
        return;
    }

    if (is_punct(t, '*'))
        error_at(p->path, t->line, "pointers are not supported yet\n"
                 "They come in stage 4.");

    if (t->kind == T_WORD) {
        Token *after = peek(p);

        if (is_word(t, "sizeof"))
            error_at(p->path, t->line, "sizeof is not supported yet\n"
                     "It comes in stage 4, with structs.  Write the number itself for now.");
        if (is_punct(after, '(') && in_call)
            error_at(p->path, t->line, "%s(...) cannot be used inside another call\n"
                     "Functions cannot be nested, because the inner result would need "
                     "a hidden place to wait.\n"
                     "Keep its result first: mov %s(...), x", t->text, t->text);
        if (is_punct(after, '('))
            error_at(p->path, t->line, "only mov can keep the result of a call\n"
                     "Write: mov %s(...), x, and then use x.", t->text);
        if (is_punct(after, '['))
            error_at(p->path, t->line, "indexing such as %s[...] is not supported yet\n"
                     "Arrays come in stage 4.", t->text);
        if (is_word(after, "as"))
            error_at(p->path, t->line, "as is not supported yet\n"
                     "It comes in stage 4.  To check a value as it changes type, use fit.");
        if (is_punct(after, '.')) {
            Token *field;

            next(p);    /* the dot */
            field = next(p);
            if (!is_word(field, "len"))
                error_at(p->path, field->line, "only .len can follow %s, but found %s\n"
                         "Fields are not supported yet.  %s.len gives the length "
                         "of a text string.", t->text, describe(field), t->text);
            a->kind = A_LEN;
            a->name = t->text;
            return;
        }
        a->kind = A_NAME;
        a->name = t->text;
        return;
    }

    error_at(p->path, t->line, "expected %s, found %s\n"
             "It can be a number, a name, a string in a call, or a text name's .len.",
             what, describe(t));
}

/* A number type for data and regs: i8 ... u64.  Later kinds are refused. */
static Type *parse_number_type(Parser *p)
{
    Token *t = peek(p);
    Type *ty;

    if (is_punct(t, '*'))
        error_at(p->path, t->line, "pointers are not supported yet\n"
                 "They come in stage 4.  Use i8 ... i64 or u8 ... u64.");
    ty = parse_type(p, 0);
    if (is_punct(peek(p), '['))
        error_at(p->path, peek(p)->line, "arrays are not supported yet\n"
                 "They come in stage 4.");
    return ty;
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
/* The const, data and text sections                                  */
/* ------------------------------------------------------------------ */

/* After a value: the end of the line.  Sums come in stage 4. */
static void expect_value_end(Parser *p, const char *name)
{
    Token *t = peek(p);

    if (is_punct(t, '+') || is_punct(t, '-') || is_punct(t, '*') || is_punct(t, '/')
        || is_punct(t, '('))
        error_at(p->path, t->line, "sums of constants are not supported yet\n"
                 "They come in stage 4, with sizeof.  Write the value of %s as one "
                 "number for now.", name);
    expect_line_end(p, "the value", "Put each entry on a line of its own.");
}

/* Read the entries of a section, the first one possibly on the keyword's line. */
static void parse_entries(Parser *p, Program *prog, const char *section,
                          void (*entry)(Parser *, Program *))
{
    Token *keyword = next(p);
    int count = 0;

    for (;;) {
        skip_newlines(p);
        if (peek(p)->kind == T_EOF || starts_new_part(peek(p)))
            break;
        entry(p, prog);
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

static void parse_const_entry(Parser *p, Program *prog)
{
    Token *name = entry_name(p, "LAST = 100");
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
    parse_value(p, &c.value, name->text);
    expect_value_end(p, name->text);

    prog->consts = xrealloc(prog->consts, (prog->nconsts + 1) * sizeof *prog->consts);
    prog->consts[prog->nconsts++] = c;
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
    d.type = parse_number_type(p);

    t = next(p);
    if (!is_punct(t, '='))
        error_at(p->path, t->line, "%s has no starting value\n"
                 "Write it as: %s : %c%d = 0.  Space without a starting value goes in "
                 "buffers, which comes in stage 4.",
                 name->text, name->text, d.type->letter, d.type->bits);
    parse_value(p, &d.init, name->text);
    expect_value_end(p, name->text);

    prog->datas = xrealloc(prog->datas, (prog->ndatas + 1) * sizeof *prog->datas);
    prog->datas[prog->ndatas++] = d;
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

    e.name = name->text;
    e.line = name->line;
    e.bytes = t->bytes;
    e.len = t->len;
    prog->texts = xrealloc(prog->texts, (prog->ntexts + 1) * sizeof *prog->texts);
    prog->texts[prog->ntexts++] = e;

    expect_line_end(p, "the string", "Put each text entry on a line of its own.");
}

/* ------------------------------------------------------------------ */
/* The functions section                                              */
/* ------------------------------------------------------------------ */

/* rdi price: i64 -- one parameter of a function or system call. */
static void parse_param(Parser *p, Decl *d, int number, const char *order_hint);

/* returns, uses and changes lines, for a function or a system call. */
static void parse_contract_lines(Parser *p, Decl *d)
{
    for (;;) {
        Token *t;
        int i;

        skip_newlines(p);
        t = peek(p);

        if (is_word(t, "returns")) {
            next(p);
            if (d->has_result || d->never_returns)
                error_at(p->path, t->line, "%s already has a returns line\n"
                         "A %s has one result.  Remove one of the lines.", d->name,
                         d->is_syscall ? "system call" : "function");

            /* returns never: the call does not come back, as with exit. */
            if (is_word(peek(p), "never")) {
                next(p);
                if (!d->is_syscall)
                    error_at(p->path, t->line, "your own functions cannot be declared "
                             "returns never\n"
                             "Only system calls such as exit can.  End %s with a call "
                             "to exit instead.", d->name);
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
            if (!d->is_syscall && (is_punct(peek(p), '*') || is_word(peek(p), "reads")))
                error_at(p->path, peek(p)->line, "pointers are not supported yet\n"
                         "They come in stage 4.  For now functions return numbers.");
            d->result_type = parse_type(p, 0);
            d->has_result = 1;
            expect_line_end(p, "the result type", "Write it as: returns rax i64");
        } else if (is_word(t, "changes")) {
            next(p);
            for (;;) {
                Token *w = peek(p);
                Reg reg = w->kind == T_WORD ? reg_lookup(w->text) : REG_NONE;

                if (d->is_syscall || reg != REG_NONE) {
                    reg = parse_reg(p, "changes",
                                    d->is_syscall
                                    ? "List the registers it destroys, such as: changes rcx, r11"
                                    : "List registers and variables, such as: changes rcx, total");
                    for (i = 0; i < d->nchanges; i++)
                        if (d->changes[i] == reg)
                            error_at(p->path, t->line, "%s is listed twice in the changes of %s\n"
                                     "Remove one of them.", reg_names[reg], d->name);
                    d->change_line[d->nchanges] = w->line;
                    d->changes[d->nchanges++] = reg;   /* at most 16: no register twice */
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
        } else {
            break;
        }
    }
}

static void parse_functions_section(Parser *p, Program *prog)
{
    next(p);    /* "functions" */
    expect_line_end(p, "functions", "Put each declaration on the lines below functions.");

    for (;;) {
        Token *name, *t;
        Decl d;

        skip_newlines(p);
        if (peek(p)->kind == T_EOF || starts_new_part(peek(p)))
            break;

        name = next(p);
        if (name->kind != T_WORD)
            error_at(p->path, name->line, "expected a function declaration, found %s\n"
                     "Write it as: name(rdi x: i64), or start()", describe(name));
        if (is_word(name, "returns") || is_word(name, "uses") || is_word(name, "changes"))
            error_at(p->path, name->line, "a %s line must follow a function's declaration\n"
                     "Write the declaration first, as in: add_tax(rdi price: i64)",
                     name->text);

        memset(&d, 0, sizeof d);
        d.file = p->path;
        d.name = name->text;
        d.line = name->line;
        d.result_reg = REG_NONE;

        t = next(p);
        if (!is_punct(t, '('))
            error_at(p->path, t->line, "expected ( after %s, found %s\n"
                     "Declare it as: %s(), or with arguments: %s(rdi x: i64)",
                     name->text, describe(t), name->text, name->text);

        if (is_word(name, "start")) {
            t = next(p);
            if (!is_punct(t, ')'))
                error_at(p->path, t->line, "program arguments for start are not supported yet\n"
                         "They come in stage 4.  Declare it as start() for now.");
            expect_line_end(p, "start()", "Put each declaration on a line of its own.");

            /* start never returns, so it has no returns, uses or changes. */
            skip_newlines(p);
            t = peek(p);
            if (is_word(t, "returns") || is_word(t, "uses") || is_word(t, "changes"))
                error_at(p->path, t->line, "start has no %s line\n"
                         "start never returns, and may read and write any variable.  "
                         "Remove the line.", t->text);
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

static void add_stmt(Block *b, Stmt s)
{
    b->stmts = xrealloc(b->stmts, (b->n + 1) * sizeof *b->stmts);
    b->stmts[b->n++] = s;
}

static Stmt new_stmt(StmtKind kind, int line)
{
    Stmt s;

    memset(&s, 0, sizeof s);
    s.kind = kind;
    s.line = line;
    s.via = REG_NONE;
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
    parse_block(p, b, owner, t->line);
}

static void parse_call(Parser *p, Stmt *s)
{
    Token *name = next(p);
    Token *t;

    if (name->kind != T_WORD)
        error_at(p->path, name->line, "expected a function name after call, found %s\n"
                 "Write it as: call exit(0)", describe(name));
    if (reg_lookup(name->text) != REG_NONE || is_reserved_word(name->text))
        error_at(p->path, name->line, "%s is not a function\n"
                 "Write it as: call exit(0)", name->text);
    s->callee = name->text;

    t = next(p);
    if (!is_punct(t, '('))
        error_at(p->path, t->line, "expected ( after %s, found %s\n"
                 "Write it as: call %s(...), even with no arguments.",
                 name->text, describe(t), name->text);

    s->nargs = 0;
    if (is_punct(peek(p), ')')) {
        next(p);
        return;
    }
    for (;;) {
        char what[32];

        if (s->nargs == MAX_ARGS)
            error_at(p->path, peek(p)->line, "this call has more than %d arguments\n"
                     "No function takes that many.  Check the declaration of %s.",
                     MAX_ARGS, name->text);
        snprintf(what, sizeof what, "argument %d", s->nargs + 1);
        parse_operand(p, &s->args[s->nargs], what);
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

/* An instruction: op a, b [via reg]   or   op a [via reg] */
static void parse_op(Parser *p, Stmt *s)
{
    Token *op = next(p);
    int want = in_list(one_operand_ops, op->text) ? 1 : 2;
    static const char *const example2 = "SOURCE, DESTINATION";

    s->op = op->text;
    s->nops = 0;

    /* mov f(...), place keeps the result of a call. */
    if (strcmp(op->text, "mov") == 0 && peek(p)->kind == T_WORD
        && is_punct(peek_at(p, 1), '(')) {
        Token *t;

        s->kind = S_CALL;
        parse_call(p, s);
        t = next(p);
        if (!is_punct(t, ','))
            error_at(p->path, t->line, "expected , after the call, found %s\n"
                     "Write it as: mov %s(...), x", describe(t), s->callee);
        parse_operand(p, &s->dest, "where the result goes");
        if (s->dest.kind == A_STRING)
            error_at(p->path, s->dest.line, "a result cannot go into a string\n"
                     "Write it as: mov %s(...), x", s->callee);
        s->has_dest = 1;
        expect_stmt_end(p, "the call");
        return;
    }

    if (at_line_end(p) || is_punct(peek(p), '}'))
        error_at(p->path, op->line, "%s needs %s\n"
                 "Write it as: %s %s", op->text, want == 1 ? "an operand" : "two operands",
                 op->text, want == 1 ? "x" : example2);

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

/* J { ... } [else { ... }]   J loop ...   J break   J continue */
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
    if (is_word(peek(p), "else")) {
        s->has_else = 1;
        s->else_line = next(p)->line;
        open_block(p, &s->other, "else", "} else { ... }");
    }
    expect_stmt_end(p, "}");
}

/* One test of an if: a = b, a != b, a < b ... */
static Cond *parse_test(Parser *p)
{
    Cond *c = xmalloc(sizeof *c);
    Token *t;

    memset(c, 0, sizeof *c);
    c->kind = C_TEST;
    c->line = peek(p)->line;
    parse_operand(p, &c->left, "a value to compare");

    t = next(p);
    if (t->kind != T_PUNCT || !(strcmp(t->text, "=") == 0 || strcmp(t->text, "!=") == 0
                                || strcmp(t->text, "<") == 0 || strcmp(t->text, "<=") == 0
                                || strcmp(t->text, ">") == 0 || strcmp(t->text, ">=") == 0))
        error_at(p->path, t->line, "expected =, !=, <, <=, > or >= in the test, found %s\n"
                 "Write a test as: c = 9", describe(t));
    c->rel = t->text;
    parse_operand(p, &c->right, "a value to compare");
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

        next(p);
        c = parse_cond(p);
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

/* return  or  return VALUE */
static void parse_return(Parser *p, Stmt *s)
{
    next(p);    /* return */
    s->kind = S_RETURN;
    if (!at_line_end(p) && !is_punct(peek(p), '}')) {
        s->has_value = 1;
        parse_operand(p, &s->value, "the value to return");
        if (s->value.kind == A_STRING)
            error_at(p->path, s->value.line, "a string cannot be returned\n"
                     "Functions return numbers.");
    }
    expect_stmt_end(p, "return");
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
        for (i = 0; i < s->nregs; i++)
            if (s->regs[i] == r)
                error_at(p->path, t->line, "%s is listed twice\n"
                         "Remove one of them.", reg_names[r]);
        s->regs[s->nregs++] = r;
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

/* if TEST { ... } [else { ... }] */
static void parse_if(Parser *p, Stmt *s)
{
    next(p);    /* if */
    s->kind = S_IF;
    s->cond = parse_cond(p);
    if (s->cond->kind == C_TEST)
        error_at(p->path, s->line, "if is only for tests joined with && or ||\n"
                 "For one test, use cmp and a jump, as in:\n"
                 "cmp 0, n\n"
                 "jle { ... }");
    open_block(p, &s->body, "the test", "if a = 1 || b = 2 { ... }");
    if (is_word(peek(p), "else")) {
        s->has_else = 1;
        s->else_line = next(p)->line;
        open_block(p, &s->other, "else", "} else { ... }");
    }
    expect_stmt_end(p, "}");
}

static void parse_statement(Parser *p, Block *b)
{
    Token *t = peek(p);
    Stmt s = new_stmt(S_CALL, t->line);

    if (is_word(t, "call")) {
        next(p);
        parse_call(p, &s);
        expect_stmt_end(p, "the call");
    } else if (t->kind == T_WORD && (in_list(one_operand_ops, t->text)
                                     || in_list(two_operand_ops, t->text))) {
        s.kind = S_OP;
        parse_op(p, &s);
    } else if (is_jump_word(t)) {
        parse_jump(p, &s);
    } else if (is_word(t, "loop")) {
        parse_loop(p, &s);
    } else if (is_word(t, "break") || is_word(t, "continue")) {
        parse_break(p, &s);
    } else if (is_word(t, "if")) {
        parse_if(p, &s);
    } else if (is_word(t, "return")) {
        parse_return(p, &s);
    } else if (is_word(t, "preserve")) {
        parse_preserve(p, &s);
    } else if (is_word(t, "restore")) {
        parse_restore(p, &s);
    } else if (is_word(t, "else")) {
        error_at(p->path, t->line, "else must follow the } of a jump block or an if\n"
                 "Write it on the same line: } else {");
    } else if (is_word(t, "regs")) {
        error_at(p->path, t->line, "regs must come once, at the top of the function\n"
                 "Move it above the first statement.");
    } else if (t->kind == T_WORD && in_list(foreign_jumps, t->text)) {
        error_at(p->path, t->line, "%s is not part of JP10\n"
                 "To leave a loop use break, and to go back to its first line use continue.",
                 t->text);
    } else if (t->kind == T_WORD && in_list(later_statements, t->text)) {
        error_at(p->path, t->line, "%s is not supported yet\n"
                 "It comes in stage %d.", t->text, stage_of(t->text));
    } else if (t->kind == T_WORD && is_punct(peek_at(p, 1), '(')) {
        error_at(p->path, t->line, "a call needs call or mov in front of it\n"
                 "Write call %s(...), or mov %s(...), x to keep the result.",
                 t->text, t->text);
    } else if (t->kind == T_WORD) {
        error_at(p->path, t->line, "%s is not a statement JP10 knows\n"
                 "Check the spelling.", t->text);
    } else {
        error_at(p->path, t->line, "expected a statement, found %s\n"
                 "A statement is an instruction, a jump, a loop, an if, a call, return, "
                 "preserve or restore.", describe(t));
    }
    add_stmt(b, s);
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
        r.type = parse_number_type(p);
        expect_line_end(p, "the type", "Put each register on a line of its own.");

        f->regs = xrealloc(f->regs, (f->nregs + 1) * sizeof *f->regs);
        f->regs[f->nregs++] = r;

        /* Another entry starts with a register name. */
        skip_newlines(p);
        if (peek(p)->kind != T_WORD || reg_lookup(peek(p)->text) == REG_NONE)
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

    skip_newlines(p);
    if (is_word(peek(p), "regs"))
        parse_regs(p, &f);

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
    p.toks = toks;
    p.pos = 0;
    p.path = toks->path;

    /* program NAME */
    skip_newlines(&p);
    t = next(&p);
    if (!is_word(t, "program"))
        error_at(p.path, t->line, "the file must start with: program NAME\n"
                 "Add a first line such as: program hello");
    prog->line = t->line;
    t = next(&p);
    if (t->kind != T_WORD)
        error_at(p.path, t->line, "expected the program's name after program, found %s\n"
                 "Write it as: program hello", describe(t));
    prog->name = t->text;
    expect_line_end(&p, "the program's name", "The first line is only: program NAME");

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
                error_at(p.path, t->line, "use is not supported yet\n"
                         "Libraries come in stage 5.");
            if (is_word(t, "program"))
                error_at(p.path, t->line, "program can only appear once, on the first line\n"
                         "Remove this line.");
            if (is_word(t, "function"))
                error_at(p.path, t->line, "a function body must be in the code section\n"
                         "Add a line with code above it.");
            error_at(p.path, t->line, "expected a section name, found %s\n"
                     "Sections start with const, data, text, functions or code.",
                     describe(t));
        }
        if (in_list(later_sections, t->text))
            error_at(p.path, t->line, "the %s section is not supported yet\n"
                     "It comes in stage 4.", t->text);

        if (seen_line[which] != 0)
            error_at(p.path, t->line, "there is already a %s section, on line %d\n"
                     "Put everything for %s in one section.",
                     section_order[which], seen_line[which], section_order[which]);
        if (which < last)
            error_at(p.path, t->line, "the %s section must come before the %s section\n"
                     "Sections go in this order: const, data, text, functions, code.",
                     section_order[which], section_order[last]);
        seen_line[which] = t->line;
        last = which;

        if (is_word(t, "const"))
            parse_entries(&p, prog, "const", parse_const_entry);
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

    ty->letter = letter;
    ty->bits = bits;
    ty->reads = 0;
    ty->to = NULL;
    return ty;
}

/* A type: i8 ... u64, a pointer such as *u8, or reads *u8. */
static Type *parse_type(Parser *p, int allow_reads)
{
    Token *t = next(p);
    int reads = 0;

    if (allow_reads && is_word(t, "reads")) {
        reads = 1;
        t = next(p);
        if (!is_punct(t, '*'))
            error_at(p->path, t->line, "reads must be followed by a pointer type, found %s\n"
                     "Write it as: reads *u8", describe(t));
    }

    if (is_punct(t, '*')) {
        Type *ty = new_type('*', 64);

        ty->reads = reads;
        ty->to = parse_type(p, 0);
        return ty;
    }

    if (t->kind == T_WORD) {
        const char *w = t->text;
        int bits = atoi(w + 1);

        if ((w[0] == 'i' || w[0] == 'u')
            && (strcmp(w + 1, "8") == 0 || strcmp(w + 1, "16") == 0
                || strcmp(w + 1, "32") == 0 || strcmp(w + 1, "64") == 0))
            return new_type(w[0], bits);
        if (strcmp(w, "f32") == 0 || strcmp(w, "f64") == 0)
            error_at(p->path, t->line, "decimal types such as %s are not supported yet\n"
                     "Use a whole number type: i8 i16 i32 i64 u8 u16 u32 u64.", w);
    }

    error_at(p->path, t->line, "expected a type, found %s\n"
             "Types are i8 i16 i32 i64, u8 u16 u32 u64, or a pointer such as *u8.",
             describe(t));
    return NULL;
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
 * the .len of an earlier text pointer: rdx len: i64 = buf.len.  Your own
 * functions take numbers only, until pointers come in stage 4.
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

    if (!d->is_syscall && (is_punct(peek(p), '*') || is_word(peek(p), "reads")))
        error_at(p->path, peek(p)->line, "pointers are not supported yet\n"
                 "They come in stage 4.  For now functions take numbers.");
    pa->type = parse_type(p, d->is_syscall);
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

    if (!is_word(t, "syscall"))
        error_at(p->path, t->line, "expected syscall, found %s\n"
                 "Each declaration in this file starts with: syscall NUMBER name(...)",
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

    for (;;) {
        skip_newlines(&p);
        if (peek(&p)->kind == T_EOF)
            break;
        parse_syscall(&p, prog);
    }
}

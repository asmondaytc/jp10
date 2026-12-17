/*
 * parse.c - step 2: build the program as a tree.
 *
 * Stage 1 understands this much of a source file:
 *
 *   program NAME
 *
 *   text    NAME = "string"          (any number of entries)
 *           NAME = "string"
 *
 *   functions
 *       start()
 *
 *   code
 *   function start {
 *       call NAME(argument, ...)
 *   }
 *
 * An argument is a number, a string, a text name, or a text name's .len.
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

static int is_punct(const Token *t, char c)
{
    return t->kind == T_PUNCT && t->text[0] == c;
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
/* Words that belong to later stages                                  */
/* ------------------------------------------------------------------ */

/* Sections that come in later stages. */
static const char *const later_sections[] = {
    "const", "struct", "data", "buffers", NULL
};

/* Statements that come in later stages. */
static const char *const later_statements[] = {
    "mov", "lea", "add", "sub", "inc", "dec", "neg", "and", "or", "xor",
    "not", "shl", "shr", "sar", "imul", "div", "idiv", "cmp", "test", "fit",
    "loop", "if", "else", "break", "continue", "return",
    "regs", "stack", "preserve", "restore", "asm",
    "je", "jne", "jz", "jnz", "jl", "jle", "jg", "jge",
    "jb", "jbe", "ja", "jae", "jo", "jno", "jp",
    "addsd", "subsd", "mulsd", "divsd", "addss", "subss", "mulss", "divss",
    "ucomisd", "ucomiss", "cvtsi2sd", "cvtsi2ss", "cvttsd2si", "cvttss2si",
    NULL
};

static int in_list(const char *const *list, const char *word)
{
    int i;

    for (i = 0; list[i] != NULL; i++)
        if (strcmp(list[i], word) == 0)
            return 1;
    return 0;
}

/* Words that start a new part of the file, and so end the one before. */
static int starts_new_part(const Token *t)
{
    if (t->kind != T_WORD)
        return 0;
    return in_list(later_sections, t->text)
        || is_word(t, "program") || is_word(t, "use")
        || is_word(t, "text") || is_word(t, "functions")
        || is_word(t, "code") || is_word(t, "function");
}

/* ------------------------------------------------------------------ */
/* The text section                                                   */
/* ------------------------------------------------------------------ */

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

static void parse_text_section(Parser *p, Program *prog)
{
    Token *keyword = next(p);
    int before = prog->ntexts;

    /* The first entry may sit on the same line as "text". */
    for (;;) {
        skip_newlines(p);
        if (peek(p)->kind == T_EOF || starts_new_part(peek(p)))
            break;
        parse_text_entry(p, prog);
    }

    if (prog->ntexts == before)
        error_at(p->path, keyword->line, "the text section is empty\n"
                 "Add an entry such as: usage = \"usage: count FILE\", or remove the line.");
}

/* ------------------------------------------------------------------ */
/* The functions section                                              */
/* ------------------------------------------------------------------ */

static void parse_functions_section(Parser *p, Program *prog)
{
    next(p);    /* "functions" */
    expect_line_end(p, "functions", "Put each declaration on the lines below functions.");

    for (;;) {
        Token *name, *t;
        FuncDecl d;

        skip_newlines(p);
        if (peek(p)->kind == T_EOF || starts_new_part(peek(p)))
            break;

        name = next(p);
        if (name->kind != T_WORD)
            error_at(p->path, name->line, "expected a function declaration, found %s\n"
                     "In stage 1 the functions section holds one line: start()",
                     describe(name));
        if (is_word(name, "returns") || is_word(name, "uses") || is_word(name, "changes"))
            error_at(p->path, name->line, "%s lines are not supported yet\n"
                     "In stage 1 start is declared on its own, as start(), "
                     "and start never returns.", name->text);
        if (!is_word(name, "start"))
            error_at(p->path, name->line, "functions other than start are not supported yet\n"
                     "Stage 1 programs have one function, start.  Remove %s.",
                     name->text);

        t = next(p);
        if (!is_punct(t, '('))
            error_at(p->path, t->line, "expected ( after start, found %s\n"
                     "Declare it as: start()", describe(t));
        t = next(p);
        if (!is_punct(t, ')'))
            error_at(p->path, t->line, "program arguments for start are not supported yet\n"
                     "Declare it as start() for now.");

        d.name = name->text;
        d.line = name->line;
        prog->decls = xrealloc(prog->decls, (prog->ndecls + 1) * sizeof *prog->decls);
        prog->decls[prog->ndecls++] = d;

        expect_line_end(p, "start()", "Put each declaration on a line of its own.");
    }
}

/* ------------------------------------------------------------------ */
/* The code section                                                   */
/* ------------------------------------------------------------------ */

static void parse_arg(Parser *p, Arg *a, int number)
{
    Token *t = next(p);

    memset(a, 0, sizeof *a);

    if (is_punct(t, '-')) {
        Token *n = next(p);

        if (n->kind != T_NUMBER)
            error_at(p->path, n->line, "expected a number after -, found %s\n"
                     "Only a number can follow a minus sign, as in -1.", describe(n));
        a->kind = A_NUMBER;
        a->negative = (n->value != 0);
        a->value = n->value;
        return;
    }

    if (t->kind == T_NUMBER) {
        a->kind = A_NUMBER;
        a->value = t->value;
        return;
    }

    if (t->kind == T_STRING) {
        a->kind = A_STRING;
        a->bytes = t->bytes;
        a->len = t->len;
        return;
    }

    if (t->kind == T_WORD) {
        Token *after = peek(p);

        if (is_word(t, "sizeof"))
            error_at(p->path, t->line, "sizeof is not supported yet\n"
                     "Stage 1 has no structs.  Write the number itself for now.");
        if (is_punct(after, '('))
            error_at(p->path, t->line, "%s(...) cannot be used inside another call\n"
                     "Functions cannot be nested, because the inner result would need "
                     "a hidden place to wait.\n"
                     "Call %s on a line of its own.", t->text, t->text);
        if (is_punct(after, '['))
            error_at(p->path, t->line, "indexing such as %s[...] is not supported yet\n"
                     "Stage 1 arguments are numbers, strings, text names and name.len.",
                     t->text);
        if (is_word(after, "as"))
            error_at(p->path, t->line, "as is not supported yet\n"
                     "Stage 1 arguments are passed without conversions.");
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

    error_at(p->path, t->line, "expected argument %d, found %s\n"
             "An argument is a number, a string, a name from the text section, "
             "or that name's .len.", number, describe(t));
}

static void parse_call(Parser *p, Stmt *s)
{
    Token *name = next(p);
    Token *t;

    if (name->kind != T_WORD)
        error_at(p->path, name->line, "expected a function name after call, found %s\n"
                 "Write it as: call exit(0)", describe(name));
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
        if (s->nargs == MAX_ARGS)
            error_at(p->path, peek(p)->line, "this call has more than %d arguments\n"
                     "No function takes that many.  Check the declaration of %s.",
                     MAX_ARGS, name->text);
        parse_arg(p, &s->args[s->nargs], s->nargs + 1);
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

static void parse_statement(Parser *p, FuncDef *f)
{
    Token *t = peek(p);
    Stmt s;

    memset(&s, 0, sizeof s);
    s.line = t->line;

    if (is_word(t, "call")) {
        next(p);
        parse_call(p, &s);
    } else if (t->kind == T_WORD && in_list(later_statements, t->text)) {
        error_at(p->path, t->line, "%s is not supported yet\n"
                 "Stage 1 code can only use call, as in: call write(1, \"Hello\\n\")",
                 t->text);
    } else if (t->kind == T_WORD) {
        error_at(p->path, t->line, "%s is not a statement JP10 knows\n"
                 "Check the spelling.  Stage 1 code can only use call, "
                 "as in: call exit(0)", t->text);
    } else {
        error_at(p->path, t->line, "expected a statement, found %s\n"
                 "Stage 1 code can only use call, as in: call exit(0)",
                 describe(t));
    }

    /* A statement ends at the end of its line, or just before a }. */
    if (!at_line_end(p) && !is_punct(peek(p), '}'))
        error_at(p->path, peek(p)->line, "expected the end of the line after the call, found %s\n"
                 "Put each statement on a line of its own.", describe(peek(p)));

    f->stmts = xrealloc(f->stmts, (f->nstmts + 1) * sizeof *f->stmts);
    f->stmts[f->nstmts++] = s;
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
    if (!is_word(name, "start"))
        error_at(p->path, name->line, "functions other than start are not supported yet\n"
                 "Stage 1 programs have one function, start.  Remove %s.", name->text);

    t = next(p);
    if (!is_punct(t, '{'))
        error_at(p->path, t->line, "expected { after function %s, found %s\n"
                 "Write it as: function %s {", name->text, describe(t), name->text);

    memset(&f, 0, sizeof f);
    f.name = name->text;
    f.line = keyword->line;

    for (;;) {
        skip_newlines(p);
        t = peek(p);
        if (is_punct(t, '}'))
            break;
        if (t->kind == T_EOF || starts_new_part(t))
            error_at(p->path, f.line, "function %s has no closing }\n"
                     "Add a } on the line after its last statement.", f.name);
        parse_statement(p, &f);
    }
    f.end_line = next(p)->line;     /* the } */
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

/* The sections of stage 1, in the order they must appear. */
static const char *const section_order[] = { "text", "functions", "code" };

Program *parse_program(const Source *src, const TokenList *toks)
{
    Parser p;
    Program *prog = xmalloc(sizeof *prog);
    Token *t;
    int seen_line[3] = { 0, 0, 0 };   /* where each section started */
    int last = -1;                    /* the latest section so far */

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

        for (i = 0; i < 3; i++)
            if (is_word(t, section_order[i]))
                which = i;

        if (which < 0) {
            if (t->kind == T_WORD && in_list(later_sections, t->text))
                error_at(p.path, t->line, "the %s section is not supported yet\n"
                         "Stage 1 has only the text, functions and code sections.",
                         t->text);
            if (is_word(t, "use"))
                error_at(p.path, t->line, "use is not supported yet\n"
                         "Stage 1 programs cannot use libraries.");
            if (is_word(t, "program"))
                error_at(p.path, t->line, "program can only appear once, on the first line\n"
                         "Remove this line.");
            if (is_word(t, "function"))
                error_at(p.path, t->line, "a function body must be in the code section\n"
                         "Add a line with code above it.");
            error_at(p.path, t->line, "expected a section name, found %s\n"
                     "Sections start with text, functions or code.", describe(t));
        }

        if (seen_line[which] != 0)
            error_at(p.path, t->line, "there is already a %s section, on line %d\n"
                     "Put everything for %s in one section.",
                     section_order[which], seen_line[which], section_order[which]);
        if (which < last)
            error_at(p.path, t->line, "the %s section must come before the %s section\n"
                     "Sections go in this order: text, functions, code.",
                     section_order[which], section_order[last]);
        seen_line[which] = t->line;
        last = which;

        if (which == 0)
            parse_text_section(&p, prog);
        else if (which == 1)
            parse_functions_section(&p, prog);
        else
            parse_code_section(&p, prog);
    }

    prog->functions_line = seen_line[1];
    prog->code_line = seen_line[2];
    return prog;
}

/* ------------------------------------------------------------------ */
/* The declarations file                                              */
/* ------------------------------------------------------------------ */

/* The registers that hold system call arguments, in order (chapter 5). */
static const Reg syscall_arg_regs[MAX_PARAMS] = { RDI, RSI, RDX, R10, R8, R9 };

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

static void parse_syscall_params(Parser *p, SysDecl *d)
{
    static const char order_hint[] =
        "System call arguments go in rdi, rsi, rdx, r10, r8 and r9, in that order.";
    Token *t;

    if (is_punct(peek(p), ')')) {
        next(p);
        return;
    }
    for (;;) {
        Param *pa;
        char what[80];
        Reg want;

        if (d->nparams == MAX_PARAMS)
            error_at(p->path, peek(p)->line, "%s has more than %d arguments\n"
                     "A system call takes at most %d.", d->name, MAX_PARAMS, MAX_PARAMS);
        pa = &d->params[d->nparams];
        want = syscall_arg_regs[d->nparams];

        snprintf(what, sizeof what, "argument %d of %s", d->nparams + 1, d->name);
        pa->line = peek(p)->line;
        pa->reg = parse_reg(p, what, order_hint);
        if (pa->reg != want)
            error_at(p->path, pa->line, "argument %d of %s must be in %s, not %s\n%s",
                     d->nparams + 1, d->name, reg_names[want], reg_names[pa->reg],
                     order_hint);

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
        pa->length_of = -1;

        /* A length marked as the .len of an earlier text pointer:
         *     rdx len: i64 = buf.len */
        if (is_punct(peek(p), '=')) {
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
    SysDecl d;
    int i;

    memset(&d, 0, sizeof d);
    d.file = p->path;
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
    for (;;) {
        skip_newlines(p);
        t = peek(p);

        if (is_word(t, "returns")) {
            next(p);
            if (d.has_result || d.never_returns)
                error_at(p->path, t->line, "%s already has a returns line\n"
                         "A system call has one result.  Remove one of the lines.", d.name);

            /* returns never: the call does not come back, as with exit. */
            if (is_word(peek(p), "never")) {
                next(p);
                d.never_returns = 1;
                expect_line_end(p, "returns never", "Write it as: returns never");
                continue;
            }

            d.result_reg = parse_reg(p, "the result",
                                     "A system call returns its result in rax, "
                                     "or is marked: returns never");
            if (d.result_reg != RAX)
                error_at(p->path, t->line, "a system call returns its result in rax, not %s\n"
                         "Write it as: returns rax i64", reg_names[d.result_reg]);
            /* An optional name: returns rax result: i64 */
            if (peek(p)->kind == T_WORD && is_punct(peek_at(p, 1), ':')) {
                next(p);
                next(p);
            }
            d.result_type = parse_type(p, 0);
            d.has_result = 1;
            expect_line_end(p, "the result type", "Write it as: returns rax i64");
        } else if (is_word(t, "changes")) {
            next(p);
            for (;;) {
                Reg r = parse_reg(p, "changes",
                                  "List the registers it destroys, such as: changes rcx, r11");

                for (i = 0; i < d.nchanges; i++)
                    if (d.changes[i] == r)
                        error_at(p->path, t->line, "%s is listed twice in the changes of %s\n"
                                 "Remove one of them.", reg_names[r], d.name);
                d.changes[d.nchanges++] = r;   /* at most 16: no register twice */
                if (!is_punct(peek(p), ','))
                    break;
                next(p);
            }
            expect_line_end(p, "the registers",
                            "Separate the registers with commas, as in: changes rcx, r11");
        } else {
            break;
        }
    }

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

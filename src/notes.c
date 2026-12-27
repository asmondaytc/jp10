/*
 * notes.c - jp10 notes: what a program has and does not need
 * (docs/papers/notes.md)
 *
 * It runs after check_program, and works from what that found: which
 * function each call goes to, which entries of the uses and changes lists
 * nothing touches, and which instruction set the flags that a jump tests.
 * Nothing here changes the program, and none of it is a mistake.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <stddef.h>

#include "jp10.h"

/* In the order they have on one line. */
typedef enum {
    N_NEVER_CALLED, N_UNREACHED, N_USES, N_CHANGES, N_ASKS, N_DATA, N_NAME, N_LIBRARY
} NoteKind;

static const char *const kind_words[] = {
    "function never called", "library function unreached", "uses never read",
    "changes never written", "asks never asked", "data never read", "name never used", "library unneeded"
};

typedef struct {
    int line;
    NoteKind kind;
    int number;                 /* the how many-th it was found: as written */
    const char *name;
} Note;

typedef struct {
    const Program *prog;        /* the file asked about */
    Note *notes;                /* those of one file */
    int n;
    int total;
    FILE *out;                  /* NULL: only count them */
} Notes;

static void add_note(Notes *ns, NoteKind kind, int line, const char *name)
{
    Note *n;

    if ((ns->n & (ns->n - 1)) == 0)
        ns->notes = xrealloc(ns->notes, (size_t)(ns->n ? ns->n * 2 : 1) * sizeof *ns->notes);
    n = &ns->notes[ns->n];
    n->line = line;
    n->kind = kind;
    n->number = ns->n++;
    n->name = name;
}

static int by_line(const void *a, const void *b)
{
    const Note *x = a, *y = b;

    if (x->line != y->line)
        return x->line < y->line ? -1 : 1;
    if (x->kind != y->kind)
        return x->kind < y->kind ? -1 : 1;
    return x->number < y->number ? -1 : 1;
}

/* The notes of one file are complete. */
static void end_file(Notes *ns, const Program *p)
{
    int i;

    if (ns->n > 0)
        qsort(ns->notes, (size_t)ns->n, sizeof *ns->notes, by_line);
    for (i = 0; i < ns->n && ns->out != NULL; i++)
        fprintf(ns->out, "%s:%d: %s: %s\n", p->src->path, ns->notes[i].line,
                kind_words[ns->notes[i].kind], ns->notes[i].name);
    ns->total += ns->n;
    ns->n = 0;
}

/* File K of a program: -1 is its own, and then its libraries. */
static const Program *file_at(const Program *prog, int k)
{
    return k < 0 ? prog : prog->libs[k];
}

/* An asm block may make names that no line of it has: a macro (its arguments
 * are written \n), or a file it includes.  (lower.c, leave_out_texts) */
static int makes_names(const Stmt *s)
{
    int i;

    for (i = 0; i < s->nraw; i++)
        if (strchr(s->raw[i], '\\') != NULL || strstr(s->raw[i], ".include") != NULL)
            return 1;
    return 0;
}

static int raw_names(const Stmt *s, const char *name)
{
    int i;

    for (i = 0; i < s->nraw; i++)
        if (line_names(s->raw[i], name))
            return 1;
    return 0;
}

/* The lines of a block may name what is in another file: helper of the
 * library tools is tools.helper there.  Those of JP10's own libraries know
 * nothing of the program. */
static int asm_counts(const Program *prog, const Program *p)
{
    return p == prog || !is_builtin(p->src->path);
}

/* ------------------------------------------------------------------ */
/* Which functions are reached                                        */
/* ------------------------------------------------------------------ */

/* called is 1 until its own calls are followed, and then 2. */
static void call_one(Decl *d)
{
    if (d->origin != NULL)
        d = d->origin;
    if (!d->called)
        d->called = 1;
}

static void call_all(const Program *prog)
{
    int i, k;

    for (k = -1; k < prog->nlibs; k++)
        for (i = 0; i < file_at(prog, k)->ndecls; i++)
            call_one(&file_at(prog, k)->decls[i]);
}

static void calls_in_block(const Program *prog, const Program *p, const Block *b);

static void calls_in_cond(const Program *prog, const Program *p, const Cond *c)
{
    int i;

    for (i = 0; i < c->nkids; i++)
        calls_in_cond(prog, p, c->kids[i]);
    for (i = 0; i < 2; i++)
        if (c->call[i] != NULL)
            calls_in_block(prog, p, c->call[i]);
}

/* B is in a function of P, one of the files of PROG. */
static void calls_in_block(const Program *prog, const Program *p, const Block *b)
{
    int i, j, k;

    for (i = 0; i < b->n; i++) {
        const Stmt *s = &b->stmts[i];

        if (s->kind == S_CALL && s->decl != NULL) {
            call_one(s->decl);
            for (j = 0; j < s->decl->nparams; j++)
                if (s->values[j].kind == V_FUNC)    /* a callback handed to C */
                    call_one(s->values[j].func);
        }
        if (s->kind == S_ASM && !asm_counts(prog, p))
            continue;
        if (s->kind == S_ASM && makes_names(s))
            call_all(prog);
        else if (s->kind == S_ASM)
            for (k = -1; k < prog->nlibs; k++)
                for (j = 0; j < file_at(prog, k)->ndecls; j++)
                    if (raw_names(s, file_at(prog, k)->decls[j].name))
                        call_one(&file_at(prog, k)->decls[j]);
        if (s->cond != NULL)
            calls_in_cond(prog, p, s->cond);
        calls_in_block(prog, p, &s->body);
        calls_in_block(prog, p, &s->other);
    }
}

/* Marks what start reaches; in a library asked about by itself, what its
 * public functions reach, as those are called from outside. */
static void find_called(const Program *prog)
{
    int i, k, more;

    for (i = 0; i < prog->ndecls; i++)
        if (prog->is_library ? prog->decls[i].is_public && prog->decls[i].lib == NULL
                             : strcmp(prog->decls[i].name, "start") == 0)
            prog->decls[i].called = 1;
    do {
        more = 0;
        for (k = -1; k < prog->nlibs; k++)
            for (i = 0; i < file_at(prog, k)->nfuncs; i++) {
                const FuncDef *f = &file_at(prog, k)->funcs[i];

                if (f->decl->called != 1)
                    continue;
                f->decl->called = 2;    /* followed */
                calls_in_block(prog, file_at(prog, k), &f->body);
                more = 1;
            }
    } while (more);
}

static void functions_of(Notes *ns, const Program *p)
{
    int i;

    for (i = 0; i < p->nfuncs; i++)
        if (!p->funcs[i].decl->called)
            add_note(ns, p == ns->prog ? N_NEVER_CALLED : N_UNREACHED,
                     p->funcs[i].decl->line, p->funcs[i].name);
}

/* ------------------------------------------------------------------ */
/* What the lists have and nothing touches                            */
/* ------------------------------------------------------------------ */

/* What check.c warns about: warn_vars and warn_regs there say the same. */
static void lists_of(Notes *ns, const Program *p, const FuncDef *f)
{
    const Decl *d = f->decl;
    int i;

    if (strcmp(d->name, "start") == 0 || d->never_returns)
        return;
    for (i = 0; i < d->nuses; i++)
        if (uses_unneeded(f, i))
            add_note(ns, N_USES, d->uses[i].line, d->uses[i].name);
    for (i = 0; i < d->nchanges && !p->is_library; i++)
        if (!f->touched[d->changes[i]])
            add_note(ns, N_CHANGES, d->change_line[i], reg_names[d->changes[i]]);
    for (i = 0; i < d->nchange_vars; i++)
        if (!f->wrote_changes[i])
            add_note(ns, N_CHANGES, d->change_vars[i].line, d->change_vars[i].name);
    for (i = 0; i < d->nasks; i++)
        if (!f->asked[i])
            add_note(ns, N_ASKS, d->asks[i].line, d->asks[i].name);
}

/* ------------------------------------------------------------------ */
/* Data that nothing reads                                            */
/* ------------------------------------------------------------------ */

typedef struct {
    Program *prog;              /* (its tables of names are made when asked) */
    char *data, *bufs;          /* 1 for each entry that is read */
} Reads;

static void var_is_read(Reads *r, const char *name)
{
    Program *p = r->prog;
    int i;

    i = name_at(&p->data_names, p->datas, sizeof *p->datas, offsetof(DataEntry, name),
                p->ndatas, name);
    if (i >= 0)
        r->data[i] = 1;
    i = name_at(&p->buf_names, p->bufs, sizeof *p->bufs, offsetof(BufEntry, name), p->nbufs,
                name);
    if (i >= 0)
        r->bufs[i] = 1;
}

static void place_is_read(Reads *r, const Place *p);

/* What an address is made from is read, whatever is done there. */
static void address_is_read(Reads *r, const Place *p)
{
    if (p->kind != P_MEM)
        return;
    if (p->addr.index != NULL)
        place_is_read(r, p->addr.index);
    if (p->addr.base == AB_LOAD)
        place_is_read(r, p->addr.load);
}

static void place_is_read(Reads *r, const Place *p)
{
    address_is_read(r, p);
    if (p->kind == P_MEM && p->addr.base == AB_SYM && !p->is_text)
        var_is_read(r, p->addr.sym);
}

/* These set the flags by what they leave there. */
static int sets_flags(const Stmt *s)
{
    static const char *const ops[] = { "add", "sub", "inc", "dec", "neg", "and", "or", "xor",
                                       "imul" };
    size_t i;

    for (i = 0; i < sizeof ops / sizeof ops[0]; i++)
        if (strcmp(s->op, ops[i]) == 0)
            return 1;
    return 0;
}

static int op_is(const Stmt *s, const char *op)
{
    return strcmp(s->op, op) == 0;
}

static void reads_in_op(Reads *r, const Stmt *s)
{
    int last = s->nops - 1, i;

    if (s->is_div) {
        for (i = 0; i < 2; i++) {
            place_is_read(r, &s->places[i]);
            if (s->has_answer[i])
                address_is_read(r, &s->answers[i]);
        }
        return;
    }
    if (last == 1)                          /* (the source of lea is an address) */
        place_is_read(r, &s->places[0]);
    /* The place that is written, and often read just to write it again: that
     * is a use only when a jump looks at the flags it leaves. */
    if (op_is(s, "cmp") || op_is(s, "test") || strncmp(s->op, "ucomis", 6) == 0
        || (s->flags_tested && sets_flags(s)))
        place_is_read(r, &s->places[last]);
    else
        address_is_read(r, &s->places[last]);
}

static void reads_in_block(Reads *r, const Block *b);

static void reads_in_cond(Reads *r, const Cond *c)
{
    int i;

    for (i = 0; i < c->nkids; i++)
        reads_in_cond(r, c->kids[i]);
    if (c->kind != C_TEST)
        return;
    for (i = 0; i < 2; i++)
        if (c->call[i] != NULL)
            reads_in_block(r, c->call[i]);
        else
            place_is_read(r, i == 0 ? &c->pleft : &c->pright);
}

static void names_in_asm(Reads *r, const Stmt *s)
{
    int all = makes_names(s), i;

    for (i = 0; i < r->prog->ndatas; i++)
        if (all || raw_names(s, r->prog->datas[i].name))
            r->data[i] = 1;
    for (i = 0; i < r->prog->nbufs; i++)
        if (all || raw_names(s, r->prog->bufs[i].name))
            r->bufs[i] = 1;
}

/* The blocks of every file, for their lines. */
static void names_in_asms(Reads *r, const Block *b)
{
    int i;

    for (i = 0; i < b->n; i++) {
        if (b->stmts[i].kind == S_ASM)
            names_in_asm(r, &b->stmts[i]);
        names_in_asms(r, &b->stmts[i].body);
        names_in_asms(r, &b->stmts[i].other);
    }
}

static void lists_in_asm(Reads *r, const Stmt *s)
{
    const Decl *d = s->asm_decl;
    int i;

    for (i = 0; i < d->nuses; i++)
        var_is_read(r, d->uses[i].name);
    for (i = 0; i < d->nchange_vars; i++)
        var_is_read(r, d->change_vars[i].name);
}

static void reads_in_block(Reads *r, const Block *b)
{
    int i, j;

    for (i = 0; i < b->n; i++) {
        const Stmt *s = &b->stmts[i];

        switch (s->kind) {
        case S_OP:
            reads_in_op(r, s);
            break;
        case S_CALL:
            for (j = 0; j < s->decl->nparams; j++)
                if (s->values[j].kind == V_PLACE || s->values[j].kind == V_ADDRESS)
                    place_is_read(r, &s->values[j].place);
            if (s->has_dest)
                address_is_read(r, &s->dest_place);
            break;
        case S_RETURN:
            if (s->has_value)
                place_is_read(r, &s->dest_place);
            break;
        case S_IF:
            reads_in_cond(r, s->cond);
            break;
        case S_ASM:
            lists_in_asm(r, s);
            break;
        default:
            break;
        }
        reads_in_block(r, &s->body);
        reads_in_block(r, &s->other);
    }
}

static void data_of(Notes *ns, const Program *p)
{
    Reads r;
    int i, k;

    r.prog = (Program *)p;
    r.data = xmalloc((size_t)p->ndatas + 1);
    r.bufs = xmalloc((size_t)p->nbufs + 1);
    /* Another program may read what is public, and what is a copy of another
     * library's belongs there. */
    for (i = 0; i < p->ndatas; i++)
        r.data[i] = p->datas[i].is_public || p->datas[i].lib != NULL;
    for (i = 0; i < p->nbufs; i++)
        r.bufs[i] = p->bufs[i].is_public || p->bufs[i].lib != NULL;
    for (i = 0; i < p->nfuncs; i++)
        reads_in_block(&r, &p->funcs[i].body);
    for (k = -1; k < (ns->prog->is_library ? 0 : ns->prog->nlibs); k++)
        for (i = 0; i < file_at(ns->prog, k)->nfuncs
                    && asm_counts(ns->prog, file_at(ns->prog, k)); i++)
            names_in_asms(&r, &file_at(ns->prog, k)->funcs[i].body);
    for (i = 0; i < p->ndatas; i++)
        if (!r.data[i])
            add_note(ns, N_DATA, p->datas[i].line, p->datas[i].name);
    for (i = 0; i < p->nbufs; i++)
        if (!r.bufs[i])
            add_note(ns, N_DATA, p->bufs[i].line, p->bufs[i].name);
    free(r.data);
    free(r.bufs);
}

/* ------------------------------------------------------------------ */
/* Names in regs and stack that nothing uses                          */
/* ------------------------------------------------------------------ */

typedef struct {
    const FuncDef *func;
    char *regs, *stack;         /* 1 for each entry that is named */
} Named;

static void name_stands(Named *n, const char *name)
{
    int i;

    if (name == NULL)
        return;
    for (i = 0; i < n->func->nregs; i++)
        if (!n->regs[i] && strcmp(n->func->regs[i].name, name) == 0)
            n->regs[i] = 1;
    for (i = 0; i < n->func->nstack; i++)
        if (!n->stack[i] && strcmp(n->func->stack[i].name, name) == 0)
            n->stack[i] = 1;
}

static void names_of_expr(Named *n, const Expr *e)
{
    if (e == NULL)
        return;
    if (e->kind == E_NAME || e->kind == E_LEN)
        name_stands(n, e->name);
    names_of_expr(n, e->a);
    names_of_expr(n, e->b);
}

static void names_of_arg(Named *n, const Arg *a)
{
    int i;

    if (a == NULL)
        return;
    if (a->kind == A_NAME || a->kind == A_LEN || a->kind == A_BYTES)
        name_stands(n, a->name);
    for (i = 0; i < a->npath; i++)
        if (a->path[i].is_index)
            names_of_arg(n, a->path[i].index);
    names_of_expr(n, a->expr);
    names_of_expr(n, a->cols);
    names_of_arg(n, a->index);
}

static void names_of_block(Named *n, const Block *b);

static void names_of_cond(Named *n, const Cond *c)
{
    int i;

    for (i = 0; i < c->nkids; i++)
        names_of_cond(n, c->kids[i]);
    if (c->kind != C_TEST)
        return;
    names_of_arg(n, &c->left);
    names_of_arg(n, &c->right);
    for (i = 0; i < 2; i++)
        if (c->call[i] != NULL)
            names_of_block(n, c->call[i]);
}

static void names_of_asm(Named *n, const Stmt *s)
{
    int i;

    for (i = 0; i < n->func->nregs; i++)
        if (raw_names(s, n->func->regs[i].name))
            n->regs[i] = 1;
    for (i = 0; i < n->func->nstack; i++)
        if (raw_names(s, n->func->stack[i].name))
            n->stack[i] = 1;
    /* What the block returns has to have a name; its other registers, and
     * those of preserve, are no names. */
    name_stands(n, s->asm_result_name);
}

static void names_of_block(Named *n, const Block *b)
{
    int i, j;

    for (i = 0; i < b->n; i++) {
        const Stmt *s = &b->stmts[i];

        for (j = 0; j < s->nargs; j++)
            names_of_arg(n, &s->args[j]);
        if (s->has_dest)
            names_of_arg(n, &s->dest);
        if (s->has_value)
            names_of_arg(n, &s->value);
        for (j = 0; j < s->nops; j++)
            names_of_arg(n, &s->ops[j]);
        for (j = 0; j < 2; j++)
            if (s->has_answer[j])
                names_of_arg(n, &s->answer[j]);
        if (s->kind == S_ASM)
            names_of_asm(n, s);
        if (s->cond != NULL)
            names_of_cond(n, s->cond);
        names_of_block(n, &s->body);
        names_of_block(n, &s->other);
    }
}

static void names_of(Notes *ns, const FuncDef *f)
{
    Named n;
    int i;

    n.func = f;
    n.regs = xmalloc((size_t)f->nregs + 1);
    n.stack = xmalloc((size_t)f->nstack + 1);
    memset(n.regs, 0, (size_t)f->nregs + 1);
    for (i = 0; i < f->nstack; i++)
        n.stack[i] = (char)f->stack[i].hidden;      /* a copy that print made */
    names_of_block(&n, &f->body);
    for (i = 0; i < f->nregs; i++)
        if (!n.regs[i])
            add_note(ns, N_NAME, f->regs[i].line, f->regs[i].name);
    for (i = 0; i < f->nstack; i++)
        if (!n.stack[i])
            add_note(ns, N_NAME, f->stack[i].line, f->stack[i].name);
    free(n.regs);
    free(n.stack);
}

/* ------------------------------------------------------------------ */
/* Libraries that are not needed                                      */
/* ------------------------------------------------------------------ */

typedef struct {
    char **word;                /* each word of a file that may be such a name */
    int n;
} Words;

static void add_word(Words *w, char *word)
{
    if ((w->n & (w->n - 1)) == 0)
        w->word = xrealloc(w->word, (size_t)(w->n ? w->n * 2 : 1) * sizeof *w->word);
    w->word[w->n++] = word;
}

static int by_text(const void *a, const void *b)
{
    return strcmp(*(char *const *)a, *(char *const *)b);
}

static int has_word(const Words *w, const char *word)
{
    return w->n > 0
           && bsearch(&word, w->word, (size_t)w->n, sizeof *w->word, by_text) != NULL;
}

static int is_punct_at(const TokenList *t, int i, const char *p)
{
    return i >= 0 && i < t->count && t->tok[i].kind == T_PUNCT
           && strcmp(t->tok[i].text, p) == 0;
}

static int is_word_at(const TokenList *t, int i, const char *w)
{
    return i >= 0 && i < t->count && t->tok[i].kind == T_WORD
           && strcmp(t->tok[i].text, w) == 0;
}

/* The words of an asm block's line. */
static void words_of_line(Words *w, const char *s)
{
    while (*s != '\0') {
        size_t n = 0;

        while (isalnum((unsigned char)s[n]) || s[n] == '_')
            n++;
        if (n > 0) {
            char *word = xmalloc(n + 1);

            memcpy(word, s, n);
            word[n] = '\0';
            add_word(w, word);
        }
        s += n > 0 ? n : 1;
    }
}

/* The word at I is a system call's name in a list: asks read, write */
static int in_asks(const TokenList *t, int i)
{
    while (is_punct_at(t, i - 1, ",") && i >= 2 && t->tok[i - 2].kind == T_WORD)
        i -= 2;
    return is_word_at(t, i - 1, "asks");
}

/* Every word of a file that can be the name of something in a library.  The
 * name of a field is none: where a struct declares it, after a ".", in
 * offsetof, and before the = of a starting value.  Nor is that of a system
 * call, after ask and in asks. */
static Words words_of(const Program *p)
{
    static const char *const sections[] = { "use", "link", "const", "struct", "data",
                                            "buffers", "text", "functions", "code" };
    TokenList t = p->toks;      /* (reading them again takes 29 MB for a large program) */
    const char *section = "program";
    int depth = 0, i, k, start = 1;
    Words w = { NULL, 0 };

    for (i = 0; i < t.count; i++) {
        const Token *tok = &t.tok[i];
        int first = start;

        start = tok->kind == T_NEWLINE || (start && tok->kind != T_WORD);
        if (tok->kind == T_RAW)
            words_of_line(&w, tok->text);
        if (is_punct_at(&t, i, "{"))
            depth++;
        if (is_punct_at(&t, i, "}"))
            depth--;
        if (tok->kind != T_WORD)
            continue;
        for (k = 0; first && depth == 0 && k < (int)(sizeof sections / sizeof sections[0]); k++)
            if (strcmp(tok->text, sections[k]) == 0)
                section = sections[k];
        if (strcmp(section, "program") == 0 || strcmp(section, "use") == 0
            || strcmp(section, "link") == 0)
            continue;
        if (is_punct_at(&t, i - 1, "."))
            continue;
        if (depth > 0 && strcmp(section, "struct") == 0 && is_punct_at(&t, i + 1, ":"))
            continue;
        if (depth > 0 && strcmp(section, "data") == 0 && is_punct_at(&t, i + 1, "="))
            continue;
        if (is_punct_at(&t, i - 1, ",") && is_punct_at(&t, i - 3, "(")
            && is_word_at(&t, i - 4, "offsetof"))
            continue;
        if (is_word_at(&t, i - 1, "ask") && is_punct_at(&t, i + 1, "("))
            continue;
        if (in_asks(&t, i))
            continue;
        /* (print is a word of the language, and a call of the library) */
        if ((strcmp(tok->text, "print") == 0 || strcmp(tok->text, "eprint") == 0)
            && !is_punct_at(&t, i + 1, "("))
            continue;
        add_word(&w, tok->text);
    }
    if (w.n > 0)
        qsort(w.word, (size_t)w.n, sizeof *w.word, by_text);
    return w;
}

/* 1: one of its public names stands there; 0: none; -1: it has no public
 * name, and may be there for its link line. */
static int library_named(const Program *lib, const Words *w)
{
    int public_names = 0, i;

#define LOOK(list, count) \
    for (i = 0; i < lib->count; i++) \
        if (lib->list[i].is_public && lib->list[i].lib == NULL) { \
            public_names++; \
            if (has_word(w, lib->list[i].name)) \
                return 1; \
        }
    LOOK(consts, nconsts)
    LOOK(structs, nstructs)
    LOOK(datas, ndatas)
    LOOK(bufs, nbufs)
    LOOK(texts, ntexts)
    LOOK(decls, ndecls)
#undef LOOK
    if (strcmp(lib->name, "print") == 0 && (has_word(w, "print") || has_word(w, "eprint")))
        return 1;
    return public_names > 0 ? 0 : -1;
}

/* A program names every library it ends up with. */
static int library_uses_it(const Program *prog, const Program *lib)
{
    int i, k;

    for (k = 0; k < prog->nlibs; k++)
        for (i = 0; i < prog->libs[k]->nuses; i++)
            if (prog->libs[k]->used[i] == lib)
                return 1;
    return 0;
}

static void libraries_of(Notes *ns, const Program *p)
{
    Words w;
    int i;

    if (p->nuses == 0)
        return;
    w = words_of(p);
    for (i = 0; i < p->nuses; i++)
        if (library_named(p->used[i], &w) == 0
            && (p->is_library || !library_uses_it(p, p->used[i])))
            add_note(ns, N_LIBRARY, p->use_lines[i], p->uses[i]);
    free(w.word);
}

/* ------------------------------------------------------------------ */

int notes_report(const Program *prog, FILE *out)
{
    Notes ns;
    int i, k;

    memset(&ns, 0, sizeof ns);
    ns.prog = prog;
    ns.out = out;
    find_called(prog);
    for (k = -1; k < prog->nlibs; k++) {
        const Program *p = file_at(prog, k);

        if (k >= 0 && (prog->is_library || is_builtin(p->src->path)))
            continue;
        functions_of(&ns, p);
        for (i = 0; i < p->nfuncs; i++) {
            /* (what a program does not reach gives no warnings, either) */
            if (k >= 0 && !p->funcs[i].decl->reached)
                continue;
            lists_of(&ns, p, &p->funcs[i]);
            names_of(&ns, &p->funcs[i]);
        }
        data_of(&ns, p);
        libraries_of(&ns, p);
        end_file(&ns, p);
    }
    free(ns.notes);
    return ns.total;
}

/* ------------------------------------------------------------------ */
/* Asm blocks, which are deprecated                                   */
/* ------------------------------------------------------------------ */

#define PLACES_NAMED 20         /* then "and 60 more" */

typedef struct {
    int n;
    const char *places;         /* "rays.j10:41, rays.j10:88" */
} AsmBlocks;

static void asm_in_block(AsmBlocks *a, const Program *p, const Block *b)
{
    int i;

    for (i = 0; i < b->n; i++) {
        const Stmt *s = &b->stmts[i];

        if (s->kind == S_ASM && a->n++ < PLACES_NAMED)
            a->places = textf("%s%s%s:%d", a->places, a->n == 1 ? "" : ", ", p->src->path, s->line);
        asm_in_block(a, p, &s->body);
        asm_in_block(a, p, &s->other);
    }
}

static void asm_in_file(AsmBlocks *a, const Program *p)
{
    int i;

    if (from_jp10(p->src->path))
        return;
    for (i = 0; i < p->nfuncs; i++)
        asm_in_block(a, p, &p->funcs[i].body);
}

void asm_note(const Program *prog)
{
    AsmBlocks a = { 0, "" };
    int i, k;

    asm_in_file(&a, prog);
    for (i = 0; i < prog->nuses; i++)
        asm_in_file(&a, prog->used[i]);
    /* A library read on its own does not name those that its own use. */
    for (k = 0; k < prog->nlibs; k++) {
        for (i = 0; i < prog->nuses && prog->used[i] != prog->libs[k]; i++)
            ;
        if (i == prog->nuses)
            asm_in_file(&a, prog->libs[k]);
    }
    /* After what is printed, when both go to one place.  If that cannot be
     * written, jp10 ends with an error, and an error has no note. */
    if (a.n == 0 || fflush(stdout) != 0)
        return;
    if (a.n > PLACES_NAMED)
        a.places = textf("%s and %d more", a.places, a.n - PLACES_NAMED);
    fprintf(stderr, "jp10: note: %d asm block%s: %s\n"
            "    asm is deprecated and will be removed in a later release.  It is outside the "
            "compatibility promise: no upgrade or fix will come.\n",
            a.n, a.n == 1 ? "" : "s", a.places);
}

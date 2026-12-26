/*
 * dump.c - print the shape parse.c builds, one fact a line.
 *
 * parse.c keeps the tree and never prints it.  This file is the only
 * new C here.  parse.c, read.c, common.c and jp10.h are copies, left
 * as they are in src/.
 *
 * Only fields the parser fills are printed.  check.c's places, offsets
 * and resolved names are left out.  A flag is printed only when it is
 * set.  Indent is two spaces per level.  A string is its length, then
 * the bytes in lowercase hex with no spaces; length 0 has no hex.  A
 * u64 is printed with no sign.  Link text and raw GAS are the rest of
 * the line, because either can contain spaces, so the line number
 * comes first:
 *
 *     link LINE TEXT
 *     raw LINE TEXT
 *
 * Nothing is written to stdout until the parse has returned.  A broken
 * file makes parse.c stop first: the same error on stderr, and exit 1.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "jp10.h"

static void dump_expr(const Expr *e, int d);
static void dump_type(const Type *ty, int d);
static void dump_arg(const Arg *a, int d);
static void dump_stmt(const Stmt *s, int d);

static void usage(void)
{
    fputs("jp10: error: parse needs one file\n"
          "    Write it as: parse FILE\n", stderr);
    exit(1);
}

static void indent(int d)
{
    int i;

    for (i = 0; i < d; i++)
        fputs("  ", stdout);
}

static void put_hex(const char *bytes, int len)
{
    static const char hex[] = "0123456789abcdef";
    int i;

    for (i = 0; i < len; i++) {
        unsigned char c = (unsigned char)bytes[i];

        putchar(hex[c >> 4]);
        putchar(hex[c & 15]);
    }
}

static const char *reg_word(Reg r)
{
    if (r < 0 || r >= REG_COUNT)
        return "none";
    return reg_names[r];
}

static void dump_expr(const Expr *e, int d)
{
    indent(d);
    printf("expr %d ", e->line);
    if (e->kind == E_NUM) {
        printf("num %llu %s\n", e->value, e->text);
    } else if (e->kind == E_NAME) {
        printf("name %s\n", e->name);
    } else if (e->kind == E_LEN) {
        printf("len %s\n", e->name);
    } else if (e->kind == E_SIZEOF) {
        printf("sizeof\n");
        dump_type(e->type, d + 1);
    } else if (e->kind == E_OFFSETOF) {
        printf("offsetof %s %s\n", e->name, e->field);
    } else if (e->kind == E_NEG) {
        printf("neg\n");
        dump_expr(e->a, d + 1);
    } else if (e->kind == E_ADD || e->kind == E_SUB
               || e->kind == E_MUL || e->kind == E_DIV) {
        const char *op = "add";

        if (e->kind == E_SUB)
            op = "sub";
        else if (e->kind == E_MUL)
            op = "mul";
        else if (e->kind == E_DIV)
            op = "div";
        printf("%s\n", op);
        dump_expr(e->a, d + 1);
        dump_expr(e->b, d + 1);
    } else {
        printf("?\n");
    }
}

static void dump_type(const Type *ty, int d)
{
    indent(d);
    printf("type %d %c", ty->line, ty->letter);
    if (ty->letter == 'i' || ty->letter == 'u' || ty->letter == 'f')
        printf(" %d", ty->bits);
    else if (ty->letter == '*' && ty->reads)
        printf(" reads");
    else if (ty->letter == 's')
        printf(" %s", ty->sname);
    printf("\n");
    if (ty->letter == '*')
        dump_type(ty->to, d + 1);
    else if (ty->letter == 'a') {
        dump_expr(ty->count_expr, d + 1);
        dump_type(ty->to, d + 1);
    }
}

static void dump_access(const Access *ac, int d)
{
    if (ac->is_index) {
        indent(d);
        printf("index %d\n", ac->line);
        dump_arg(ac->index, d + 1);
    } else {
        indent(d);
        printf("field %d %s\n", ac->line, ac->field);
    }
}

/* name + K in an index, as TYPE, and print's char / width / hex / places. */
static void dump_arg_tail(const Arg *a, int d)
{
    if (a->name_plus) {
        indent(d);
        printf("name_plus\n");
    }
    if (a->as_type != NULL) {
        indent(d);
        printf("as\n");
        dump_type(a->as_type, d + 1);
    }
    if (a->format != 0) {
        indent(d);
        printf("format %c\n", a->format);
        if (a->cols != NULL)
            dump_expr(a->cols, d + 1);
    }
}

static void dump_arg(const Arg *a, int d)
{
    int i;

    indent(d);
    printf("arg %d ", a->line);
    if (a->kind == A_NUMBER) {
        printf("number ");
        if (a->negative)
            printf("neg ");
        printf("%llu %s\n", a->value, a->text);
    } else if (a->kind == A_STRING) {
        printf("string %d", a->len);
        if (a->len > 0) {
            putchar(' ');
            put_hex(a->bytes, a->len);
        }
        putchar('\n');
    } else if (a->kind == A_NAME) {
        printf("name %s", a->name);
        if (a->negative)
            printf(" neg");
        putchar('\n');
        for (i = 0; i < a->npath; i++)
            dump_access(&a->path[i], d + 1);
    } else if (a->kind == A_LEN) {
        printf("len %s\n", a->name);
    } else if (a->kind == A_EXPR) {
        printf("expr\n");
        dump_expr(a->expr, d + 1);
    } else if (a->kind == A_BYTES) {
        printf("bytes %s %d\n", a->name, a->scale);
        if (a->index != NULL) {
            indent(d + 1);
            printf("index\n");
            dump_arg(a->index, d + 2);
        } else {
            indent(d + 1);
            printf("index none\n");
        }
        if (a->expr != NULL) {
            indent(d + 1);
            printf("expr\n");
            dump_expr(a->expr, d + 2);
        } else {
            indent(d + 1);
            printf("expr none\n");
        }
    } else if (a->kind == A_RESULT) {
        printf("result\n");
    } else if (a->kind == A_DECIMAL) {
        printf("decimal ");
        if (a->negative)
            printf("neg ");
        printf("%s\n", a->text);
    } else {
        printf("?\n");
    }
    dump_arg_tail(a, d + 1);
}

/* A starting value in data, or those in its braces. */
static void dump_value(const DataValue *v, int d)
{
    int i;

    if (!v->in_braces) {
        dump_arg(&v->arg, d + 1);
        return;
    }
    for (i = 0; i < v->nvalues; i++) {
        const DataValue *one = &v->values[i];

        if (one->field != NULL) {
            indent(d);
            printf("field %s %d\n", one->field, one->line);
        }
        indent(d);
        if (!one->in_braces) {
            printf("item\n");
            dump_value(one, d);
            continue;
        }
        printf("open %d\n", one->line);
        dump_value(one, d + 1);
        indent(d);
        printf("close\n");
    }
}

static void dump_given(const Stmt *s, int d);

/* One side of a test */
static void dump_side(const Arg *a, const Stmt *call, int d)
{
    if (call == NULL) {
        dump_arg(a, d);
        return;
    }
    indent(d);
    printf("%s %d %s\n", call->is_ask ? "ask" : "call", call->line, call->callee);
    dump_given(call, d + 1);
}

static void dump_cond(const Cond *c, int d)
{
    int i;

    indent(d);
    if (c->kind == C_TEST) {
        printf("cond %d test %s\n", c->line, c->rel);
        dump_side(&c->left, c->call[0], d + 1);
        dump_side(&c->right, c->call[1], d + 1);
    } else {
        printf("cond %d %s\n", c->line, c->kind == C_AND ? "and" : "or");
        for (i = 0; i < c->nkids; i++)
            dump_cond(c->kids[i], d + 1);
    }
}

/* What a call is given, and the type its result is read as */
static void dump_given(const Stmt *s, int d)
{
    int i;

    if (s->result_as != NULL) {
        indent(d);
        printf("as\n");
        dump_type(s->result_as, d + 1);
    }
    for (i = 0; i < s->nargs; i++)
        dump_arg(&s->args[i], d);
}

static void dump_block(const Block *b, int d)
{
    int i;

    indent(d);
    printf("block\n");
    for (i = 0; i < b->n; i++)
        dump_stmt(&b->stmts[i], d + 1);
    indent(d + 1);
    printf("close %d\n", b->close_line);
}

/* Parameters, returns, uses, changes and asm reads. */
static void dump_decl_body(const Decl *decl, int d)
{
    int i;

    for (i = 0; i < decl->nparams; i++) {
        const Param *pa = &decl->params[i];

        indent(d);
        printf("param %s %s %d", reg_word(pa->reg), pa->name, pa->line);
        if (pa->length_of >= 0)
            printf(" len_of %d", pa->length_of);
        putchar('\n');
        dump_type(pa->type, d + 1);
    }
    if (decl->has_result) {
        indent(d);
        printf("returns %s", reg_word(decl->result_reg));
        if (decl->result_name != NULL)
            printf(" %s", decl->result_name);
        printf(" %d\n", decl->result_line);
        if (decl->result_type != NULL)
            dump_type(decl->result_type, d + 1);
    }
    for (i = 0; i < decl->nuses; i++) {
        indent(d);
        printf("uses %s %d\n", decl->uses[i].name, decl->uses[i].line);
    }
    for (i = 0; i < decl->nchanges; i++) {
        indent(d);
        printf("changes %s %d\n", reg_word(decl->changes[i]), decl->change_line[i]);
    }
    for (i = 0; i < decl->nchange_vars; i++) {
        indent(d);
        printf("changes_var %s %d\n", decl->change_vars[i].name, decl->change_vars[i].line);
    }
    for (i = 0; i < decl->nreads; i++) {
        indent(d);
        printf("reads %s\n", reg_word(decl->reads[i]));
    }
    for (i = 0; i < decl->nasks; i++) {
        indent(d);
        printf("asks %s %d\n", decl->asks[i].name, decl->asks[i].line);
    }
}

static void dump_decl(const char *kind, const Decl *decl, int with_number)
{
    printf("%s %s %d", kind, decl->name, decl->line);
    if (with_number)
        printf(" %llu", decl->number);
    if (decl->is_public)
        printf(" public");
    if (decl->is_c)
        printf(" c");
    if (decl->is_callback)
        printf(" callback");
    if (!with_number && decl->is_syscall)
        printf(" syscall %llu", decl->number);
    if (decl->varargs)
        printf(" varargs");
    if (decl->never_returns)
        printf(" never");
    putchar('\n');
    dump_decl_body(decl, 1);
}

static void dump_stmt(const Stmt *s, int d)
{
    int i;

    indent(d);
    printf("stmt %d ", s->line);
    if (s->kind == S_CALL) {
        printf("%s %s\n", s->is_ask ? "ask" : "call", s->callee);
        dump_given(s, d + 1);
        if (s->has_dest) {
            indent(d + 1);
            printf("dest\n");
            dump_arg(&s->dest, d + 2);
        }
        if (s->dropped) {
            indent(d + 1);
            printf("dest\n");
            indent(d + 2);
            printf("drop\n");
        }
    } else if (s->kind == S_OP) {
        printf("op %s", s->op);
        if (s->via != REG_NONE)
            printf(" via %s", reg_word(s->via));
        putchar('\n');
        for (i = 0; i < s->nops; i++)
            dump_arg(&s->ops[i], d + 1);
        if (s->is_div) {
            for (i = 0; i < 2; i++) {
                if (!s->has_answer[i])
                    continue;
                indent(d + 1);
                printf("answer %d\n", i);
                dump_arg(&s->answer[i], d + 2);
            }
        }
    } else if (s->kind == S_JUMP) {
        printf("jump %s\n", s->jump);
        dump_block(&s->body, d + 1);
        if (s->has_else) {
            indent(d + 1);
            printf("else %d\n", s->else_line);
            dump_block(&s->other, d + 2);
        }
    } else if (s->kind == S_LOOP) {
        printf("loop");
        if (s->jump != NULL)
            printf(" jump %s", s->jump);
        if (s->loop_name != NULL)
            printf(" name %s", s->loop_name);
        if (s->bottom != NULL)
            printf(" bottom %s", s->bottom);
        putchar('\n');
        dump_block(&s->body, d + 1);
    } else if (s->kind == S_IF) {
        printf("if\n");
        dump_cond(s->cond, d + 1);
        dump_block(&s->body, d + 1);
        if (s->has_else) {
            indent(d + 1);
            printf("else %d\n", s->else_line);
            dump_block(&s->other, d + 2);
        }
    } else if (s->kind == S_BREAK || s->kind == S_CONTINUE) {
        printf("%s", s->kind == S_BREAK ? "break" : "continue");
        if (s->jump != NULL)
            printf(" jump %s", s->jump);
        if (s->loop_name != NULL)
            printf(" name %s", s->loop_name);
        putchar('\n');
    } else if (s->kind == S_RETURN) {
        printf("return\n");
        if (s->has_value)
            dump_arg(&s->value, d + 1);
    } else if (s->kind == S_PRESERVE) {
        printf("preserve");
        if (s->all)
            printf(" all");
        putchar('\n');
        for (i = 0; i < s->nregs; i++) {
            indent(d + 1);
            printf("reg %s\n", reg_word(s->regs[i]));
        }
        if (s->has_block)
            dump_block(&s->body, d + 1);
    } else if (s->kind == S_TRAP) {
        printf("trap\n");
    } else if (s->kind == S_RESTORE) {
        printf("restore");
        if (s->all)
            printf(" all");
        if (s->except)
            printf(" except");
        putchar('\n');
        for (i = 0; i < s->nregs; i++) {
            indent(d + 1);
            printf("reg %s\n", reg_word(s->regs[i]));
        }
    } else if (s->kind == S_ASM) {
        printf("asm\n");
        dump_decl_body(s->asm_decl, d + 1);
        for (i = 0; i < s->nraw; i++) {
            indent(d + 1);
            printf("raw %d %s\n", s->raw_line[i], s->raw[i]);
        }
        dump_block(&s->body, d + 1);
    } else {
        printf("print\n");
    }
}

static void dump_buf(const char *word, const BufEntry *b)
{
    printf("%s %s %d", word, b->name, b->line);
    if (b->is_public)
        printf(" public");
    putchar('\n');
    dump_type(b->type, 1);
}

static void dump_func(const FuncDef *f)
{
    int i;

    printf("func %s %d %d\n", f->name, f->line, f->end_line);
    for (i = 0; i < f->nregs; i++) {
        const RegEntry *r = &f->regs[i];

        printf("  reg %s %s %d\n", reg_word(r->reg), r->name, r->line);
        dump_type(r->type, 2);
    }
    for (i = 0; i < f->nstack; i++) {
        const BufEntry *b = &f->stack[i];

        printf("  stack %s %d", b->name, b->line);
        if (b->is_public)
            printf(" public");
        putchar('\n');
        dump_type(b->type, 2);
    }
    dump_block(&f->body, 1);
}

static void dump_program(const Program *prog)
{
    int i;

    if (prog->name != NULL)
        printf("%s %s %d\n", prog->is_library ? "library" : "program",
               prog->name, prog->line);
    for (i = 0; i < prog->nuses; i++)
        printf("use %s %d\n", prog->uses[i], prog->use_lines[i]);
    for (i = 0; i < prog->nlinks; i++)
        printf("link %d %s\n", prog->link_lines[i], prog->links[i]);
    if (prog->functions_line != 0)
        printf("functions %d\n", prog->functions_line);
    if (prog->code_line != 0)
        printf("code %d\n", prog->code_line);
    if (prog->uses_c)
        printf("uses_c\n");
    for (i = 0; i < prog->nconsts; i++) {
        const ConstEntry *c = &prog->consts[i];

        printf("const %s %d", c->name, c->line);
        if (c->is_public)
            printf(" public");
        putchar('\n');
        dump_arg(&c->value, 1);
    }
    for (i = 0; i < prog->nstructs; i++) {
        const StructDef *s = &prog->structs[i];
        int k;

        printf("struct %s %d", s->name, s->line);
        if (s->is_public)
            printf(" public");
        if (s->opaque)
            printf(" opaque");
        putchar('\n');
        for (k = 0; k < s->nfields; k++) {
            printf("  field %s %d\n", s->fields[k].name, s->fields[k].line);
            dump_type(s->fields[k].type, 2);
        }
    }
    for (i = 0; i < prog->ndatas; i++) {
        const DataEntry *e = &prog->datas[i];

        printf("data %s %d", e->name, e->line);
        if (e->is_public)
            printf(" public");
        putchar('\n');
        dump_type(e->type, 1);
        if (!e->value.in_braces)
            printf("  init\n");
        dump_value(&e->value, 1);
    }
    for (i = 0; i < prog->nbufs; i++)
        dump_buf("buffer", &prog->bufs[i]);
    for (i = 0; i < prog->ntexts; i++) {
        const TextEntry *t = &prog->texts[i];

        printf("text %s %d", t->name, t->line);
        if (t->is_public)
            printf(" public");
        printf(" %d", t->len);
        if (t->len > 0) {
            putchar(' ');
            put_hex(t->bytes, t->len);
        }
        putchar('\n');
    }
    for (i = 0; i < prog->ndecls; i++)
        dump_decl("decl", &prog->decls[i], 0);
    for (i = 0; i < prog->nfuncs; i++)
        dump_func(&prog->funcs[i]);
    for (i = 0; i < prog->nsys; i++)
        dump_decl("syscall", &prog->sys[i], 1);
}

int main(int argc, char **argv)
{
    Source *src;
    TokenList toks;
    Program *prog;

    if (argc == 3 && strcmp(argv[1], "--syscalls") == 0) {
        Program zero;

        src = source_load(argv[2]);
        toks = read_tokens(src);
        memset(&zero, 0, sizeof zero);
        parse_syscalls(&zero, &toks);
        dump_program(&zero);
        return 0;
    }
    if (argc != 2)
        usage();
    src = source_load(argv[1]);
    toks = read_tokens(src);
    prog = parse_program(src, &toks);
    dump_program(prog);
    return 0;
}

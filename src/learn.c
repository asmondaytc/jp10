/*
 * learn.c - jp10 learn FILE.c [NAME]: each function of a C file as gcc
 * compiled it, in JP10, with the C beside it (docs/history.md, "jp10 learn").
 *
 * For reading and learning: it shows what gcc did.  It is not a C
 * compiler, and nothing it prints is used by the translator.  A function
 * it cannot write exactly gets no JP10: only the C line, gcc's instruction
 * and the reason.  What it writes is checked by jp10's own check before
 * it is printed; a function the check refuses is refused too.
 *
 * The steps, for each function:
 *
 *   1. blocks     gcc's instructions cut into blocks at the jumps
 *   2. values     each register's values tracked through the blocks: a
 *                 "web" is one value of one register, from the places that
 *                 write it to those that read it, joined where paths meet;
 *                 each web becomes one JP10 name, with the C's name where
 *                 the debugging information gives one
 *   3. types      each web's JP10 type, from the C's types and from how
 *                 gcc's instructions use it
 *   4. shape      gcc's jumps turned into loop, break, continue, blocks,
 *                 else and return; a shape JP10 cannot write is refused
 *   5. text       the JP10 lines, the C line beside the first instruction
 *                 that came from it, gcc's instruction where JP10 writes
 *                 something else
 *   6. contract   returns and changes from what the code does
 *
 * Then jp10 check runs on the whole file; a function it refuses is
 * refused, with its message, and so is every function that calls it.
 */
#define _POSIX_C_SOURCE 200809L
#include <ctype.h>
#include <setjmp.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>



#include "learn.h"

#define NR 32                   /* the registers followed: RAX ... R15, XMM0 ... XMM15 */
#define NG 16                   /* the general registers, RAX ... R15 */
#define EXIT_BLOCK (-2)         /* past the end: the function returns */

/* ------------------------------------------------------------------ */
/* Text                                                               */
/* ------------------------------------------------------------------ */

typedef struct {
    char *s;
    size_t n, cap;
} LBuf;

static void bput(LBuf *b, const char *fmt, ...)
{
    va_list ap;
    int need;

    va_start(ap, fmt);
    need = vsnprintf(NULL, 0, fmt, ap);
    va_end(ap);
    if (b->n + (size_t)need + 1 > b->cap) {
        b->cap = (b->n + (size_t)need + 1) * 2;
        b->s = xrealloc(b->s, b->cap);
    }
    va_start(ap, fmt);
    vsnprintf(b->s + b->n, (size_t)need + 1, fmt, ap);
    va_end(ap);
    b->n += (size_t)need;
}

static char *fmt(const char *f, ...)
{
    va_list ap;
    int need;
    char *s;

    va_start(ap, f);
    need = vsnprintf(NULL, 0, f, ap);
    va_end(ap);
    s = xmalloc((size_t)need + 1);
    va_start(ap, f);
    vsnprintf(s, (size_t)need + 1, f, ap);
    va_end(ap);
    return s;
}

/* ------------------------------------------------------------------ */
/* Refusing a function                                                */
/* ------------------------------------------------------------------ */

static jmp_buf refuse_jump;
static char *refuse_why;
static int refuse_at;           /* the instruction, or -1 */

static void refuse(int insn, const char *f, ...)
{
    va_list ap;
    int need;

    va_start(ap, f);
    need = vsnprintf(NULL, 0, f, ap);
    va_end(ap);
    refuse_why = xmalloc((size_t)need + 1);
    va_start(ap, f);
    vsnprintf(refuse_why, (size_t)need + 1, f, ap);
    va_end(ap);
    refuse_at = insn;
    longjmp(refuse_jump, 1);
}

/* ------------------------------------------------------------------ */
/* One function being translated                                      */
/* ------------------------------------------------------------------ */

enum { T_FALL, T_JCC, T_JMP, T_RET };

typedef struct {
    int start, end;             /* its instructions, [start, end) */
    int term;                   /* T_ */
    int taken, fall;            /* the blocks a jump goes to, or -1 */
    int npred;
    int *pred;
    int rpo;
    int idom;
    int loop;                   /* the innermost loop it is in, or -1 */
    int done;                   /* written already */
    int retchain;               /* a short way to a ret: written at each jump to it */
} LBlock;

typedef struct {
    int header;
    int follow;                 /* the block after it, or -1 */
    int parent;
    char *body;                 /* body[b]: block b is in it */
    char name[16];              /* for break NAME, or "" */
    int named;
} LLoop;

enum { D_ENTRY, D_INSN, D_CLOBBER };

typedef struct {
    int reg;
    int insn;                   /* -1 at the entry */
    int kind;
    int parent;                 /* union-find */
    char *cname;                /* the C's name for it, or NULL */
} LDef;

typedef struct {
    int root;
    int reg;
    char *cname;
    char *name;                 /* "" until it has one; whole, however long */
    char *type;                 /* the JP10 type, or "" */
    int bits;
    int is_ptr;
    CType *ctype;               /* the C type, when known */
    int sign;                   /* 1 signed, 0 unsigned, -1 not known */
    int is_param;
    int declared;               /* in regs */
    int used;
    int first;                  /* the first instruction that writes or reads it */
    int tclass;                 /* union-find over webs that share a type */
    int maxuse, minuse;         /* the widths it is read at */
    int whole_at;               /* 1 + the first instruction that reads all 64 bits, but for a mov */
    int maxdef;
    int copy_of_param;
    char *comment;
    int scaled_of;              /* an index gcc scaled itself: 1 + the web it scales */
    int scaled_at;              /* the mov that starts gcc's scaling */
    int lea_of;                 /* the add that ends a folded &base[index]: 1 + the base's web */
} LWeb;

typedef struct {
    int indent;
    char *code;
    char note[600];
    int insns[12];
    int ninsns;
    int kind;                   /* L_ below */
    char jump[24];              /* L_JBREAK and L_JCONT: the jump */
    int setter;                 /* the instruction whose flags the jump reads */
    int is_cmp_setter_line;     /* this line is the cmp/test that set them */
} LLine;

enum { L_STMT, L_OPEN, L_ELSE, L_CLOSE, L_BREAK, L_CONTINUE, L_JBREAK, L_JCONT, L_RETURN };

typedef struct LFn LFn;
struct LFn {
    CFile *file;
    CFunc *c;
    int index;
    int ninsns;
    CInsn *in;
    int *skip;                  /* 1: no line of its own (folded, a nop, the prologue) */
    char **fold;                /* the text a folded instruction gives its user */
    int nb;
    LBlock *b;
    int *block_of;
    int nloops;
    LLoop *loops;
    int ndefs;
    LDef *defs;
    int (*at)[NR];              /* at[i][r]: the def of r reaching instruction i */
    int (*dfn)[NR];             /* dfn[i][r]: the def instruction i makes of r, or -1 */
    unsigned *live_in;
    int nwebs;
    LWeb *webs;
    int *web_of;                /* def -> web */
    /* the prologue */
    int npushed;
    int pushed[8];
    int align;                  /* gcc's subq $8, %rsp */
    /* the result */
    int has_result;
    char *result_type;          /* "" for none */
    int result_reg;
    /* the output */
    LLine *lines;
    int nlines;
    int shown_line[4096];
    unsigned changes;           /* the registers it changes */
    unsigned own_changes;
    int ncallees;
    char **callees;
    int refused;
    char *why;
    int why_insn;
    char *text;                 /* the function's JP10, when written */
    char *decl;
    char *regs_text;
    char *param_note;
    int param_ok[6];
    int uses_r11;               /* a line JP10 writes with r11: an index into odd-sized items */
    struct CallInfo *ci;        /* per instruction, for calls: worked out once */
    char *ci_done;
    int uses_c;                 /* 1 use cstd, 2 use cmath */
    int uses_wide;              /* use wide: the top half of a multiply */
    unsigned wide_changes;      /* what its calls destroy that no preserve puts back */
};

static LFn *fns;
static int nfns;

static int is_jcc(const char *m)
{
    return m[0] == 'j' && strcmp(m, "jmp") != 0;
}

static const int arg_regs[6] = { RDI, RSI, RDX, RCX, R8, R9 };

/* lib/wide.j10: the top half of a multiply, unsigned and signed */
static const char *const wide_names[2] = { "mul_high_u64", "mul_high_i64" };

static int callee_saved(int r)
{
    return r == RBX || r == RBP || r == R12 || r == R13 || r == R14 || r == R15;
}

static LFn *find_fn(const char *name)
{
    int i;

    for (i = 0; i < nfns; i++)
        if (strcmp(fns[i].c->name, name) == 0)
            return &fns[i];
    return NULL;
}

/* ------------------------------------------------------------------ */
/* The C library: what use cstd and use cmath declare (decision 5)     */
/* ------------------------------------------------------------------ */

typedef struct {
    char *name;
    const char *lib;            /* "cstd" or "cmath" */
    int nparams;
    char *ptype[8];             /* JP10 types */
    char *pname[8];
    int variadic;
    char *result;               /* NULL: none */
} CDecl;

static CDecl *cdecls;
static int ncdecls, cdecls_read;

static char *trim(char *s)
{
    size_t n;

    while (*s == ' ' || *s == '\t')
        s++;
    n = strlen(s);
    while (n > 0 && (s[n - 1] == ' ' || s[n - 1] == '\t' || s[n - 1] == '\n'))
        s[--n] = '\0';
    return s;
}

/* The c lines of the description file lib/NAME.j10 */
static void read_cdecls(const char *lib)
{
    const char *decl = getenv("JP10_SYSCALLS");
    char path[1200], line[600];
    const char *slash;
    FILE *fp;

    if (decl == NULL || decl[0] == '\0')
        decl = JP10_SYSCALLS;
    slash = strrchr(decl, '/');
    snprintf(path, sizeof path, "%.*s%s.j10", slash != NULL ? (int)(slash - decl + 1) : 0, decl,
             lib);
    fp = fopen(path, "r");
    if (fp == NULL)
        return;
    while (fgets(line, sizeof line, fp) != NULL) {
        char *p = strstr(line, "public c "), *open, *close, *q;
        CDecl d;

        if (p == NULL || line[0] == '#')
            continue;
        memset(&d, 0, sizeof d);
        p += 9;
        open = strchr(p, '(');
        close = open != NULL ? strchr(open, ')') : NULL;
        if (open == NULL || close == NULL)
            continue;
        d.name = xstrndup(p, (size_t)(open - p));
        d.lib = lib;
        *close = '\0';
        for (q = open + 1; q != NULL && *trim(q) != '\0' && d.nparams < 8;) {
            char *comma = strchr(q, ','), *colon;

            if (comma != NULL)
                *comma = '\0';
            if (strcmp(trim(q), "...") == 0) {
                d.variadic = 1;
                break;
            }
            colon = strchr(q, ':');
            if (colon == NULL)
                break;
            *colon = '\0';
            d.pname[d.nparams] = xstrdup(trim(q));
            d.ptype[d.nparams++] = xstrdup(trim(colon + 1));
            q = comma != NULL ? comma + 1 : NULL;
        }
        p = strstr(close + 1, "returns ");
        if (p != NULL) {
            char *hash = strchr(p, '#');

            if (hash != NULL)
                *hash = '\0';
            d.result = xstrdup(trim(p + 8));
            if (strcmp(d.result, "never") == 0)
                d.result = NULL;
        }
        cdecls = grow_one(cdecls, (size_t)ncdecls, sizeof d);
        cdecls[ncdecls++] = d;
    }
    fclose(fp);
}

static CDecl *find_cdecl(const char *name)
{
    int k;

    if (!cdecls_read) {
        read_cdecls("cstd");
        read_cdecls("cmath");
        cdecls_read = 1;
    }
    for (k = 0; k < ncdecls && name != NULL; k++)
        if (strcmp(cdecls[k].name, name) == 0)
            return &cdecls[k];
    return NULL;
}

/* what C's call destroys: rax, rcx, rdx, rsi, rdi, r8-r11, every xmm */
static unsigned c_destroys(void)
{
    unsigned m = (1u << RAX) | (1u << RCX) | (1u << RDX) | (1u << RSI) | (1u << RDI)
                 | (1u << R8) | (1u << R9) | (1u << R10) | (1u << R11);
    int r;

    for (r = XMM0; r <= XMM15; r++)
        m |= 1u << r;
    return m;
}

/* ------------------------------------------------------------------ */
/* Types                                                              */
/* ------------------------------------------------------------------ */

/* The structs the functions use, declared at the top of the output */
static CType **lstructs;
static int nlstructs;

static CType *struct_named(const char *name)
{
    int k;

    for (k = 0; k < nlstructs; k++)
        if (strcmp(lstructs[k]->name, name) == 0)
            return lstructs[k];
    return NULL;
}

static char *jp10_type(CType *t, const char **why);

/* A struct a function uses: its fields must all have JP10 types */
static char *use_struct(CType *t, const char **why)
{
    int k, mine;

    if (t->name == NULL || t->name[0] == '\0') {
        *why = "a struct with no name";
        return NULL;
    }
    if (struct_named(t->name) != NULL)
        return xstrdup(t->name);
    if (is_reserved_word(t->name)) {
        *why = "a struct whose name is a JP10 word";
        return NULL;
    }
    if (t->nmembers == 0) {
        *why = "a struct whose fields the debugging information does not give";
        return NULL;
    }
    /* Listed before its fields are looked at: a struct may point to itself.
     * If a field is refused, it goes again, and so does every struct its
     * fields brought in after it: one of them may point back to it. */
    mine = nlstructs;
    lstructs = grow_one(lstructs, (size_t)nlstructs, sizeof *lstructs);
    lstructs[nlstructs++] = t;
    for (k = 0; k < t->nmembers; k++) {
        CType *m = learn_strip(t->members[k].type);
        char *ft;

        if (t->members[k].name == NULL || is_reserved_word(t->members[k].name)) {
            nlstructs = mine;
            *why = "a struct with a field whose name is a JP10 word, or that has none";
            return NULL;
        }
        if (m != NULL && m->kind == LT_ARRAY) {
            CType *it = learn_strip(m->target);

            ft = it != NULL && (it->kind == LT_INT || it->kind == LT_CHAR || it->kind == LT_FLOAT)
                 && m->count > 0 ? jp10_type(it, why) : NULL;
            if (ft == NULL)
                *why = "a struct with an array field JP10 has no form for";
        } else if (m != NULL && m->kind == LT_STRUCT) {
            ft = use_struct(m, why);
        } else {
            ft = jp10_type(m, why);
        }
        if (ft == NULL) {
            nlstructs = mine;
            return NULL;
        }
    }
    return xstrdup(t->name);
}

/* The JP10 type of a C type, or NULL with *why set */
static char *jp10_type(CType *t, const char **why)
{
    t = learn_strip(t);
    if (t == NULL) {
        *why = "a type the debugging information does not give";
        return NULL;
    }
    switch (t->kind) {
    case LT_INT:
        if (t->size != 1 && t->size != 2 && t->size != 4 && t->size != 8) {
            *why = "a whole number of a size JP10 does not have";
            return NULL;
        }
        return fmt("%c%ld", t->is_signed ? 'i' : 'u', t->size * 8);
    case LT_CHAR:
        /* text is u8 in JP10; only "signed char" is i8 */
        return xstrdup(t->name != NULL && strcmp(t->name, "signed char") == 0 ? "i8" : "u8");
    case LT_BOOL:
        return xstrdup("u8");
    case LT_POINTER: {
        CType *to = t->target;
        int ro = 0;
        char *inner;

        if (to == NULL)
            return xstrdup("*u8");          /* void * */
        to = learn_strip(to);
        if (to != NULL && to->kind == LT_CONST) {
            ro = 1;
            to = to->target;
            if (to == NULL)
                return xstrdup("reads *u8");  /* const void * */
        }
        to = learn_strip(to);
        if (to != NULL && to->kind == LT_STRUCT)
            inner = use_struct(to, why);
        else
            inner = jp10_type(to, why);
        if (inner == NULL)
            return NULL;
        return fmt("%s*%s", ro ? "reads " : "", inner);
    }
    case LT_FLOAT:
        if (t->size != 4 && t->size != 8) {
            *why = "a decimal of a size JP10 does not have (long double)";
            return NULL;
        }
        return fmt("f%ld", t->size * 8);
    case LT_STRUCT:
        *why = "a struct as a value (a JP10 function takes and gives a pointer to one)";
        return NULL;
    case LT_ARRAY:
        *why = "an array variable (it would be on the stack)";
        return NULL;
    case LT_CONST:
        return jp10_type(t->target, why);
    default:
        *why = "a C type JP10 has no match for (a union, an enum or a function)";
        return NULL;
    }
}

static int type_bits(const char *t)
{
    if (t[0] == '*' || strncmp(t, "reads", 5) == 0)
        return 64;
    return atoi(t + 1);
}

/* The size of what a pointer type points to */
static int pointee_size(const char *t)
{
    const char *p = strchr(t, '*');

    if (p == NULL)
        return 0;
    p++;
    if (*p == '*' || strncmp(p, "reads", 5) == 0)
        return 8;
    if (struct_named(p) != NULL)
        return (int)struct_named(p)->size;
    return atoi(p + 1) / 8;
}

/* The struct a pointer type points to, or NULL */
static CType *pointee_struct(const char *t)
{
    const char *p = strchr(t, '*');

    return p != NULL ? struct_named(p + 1) : NULL;
}

static char *pointee_type(const char *t)
{
    const char *p = strchr(t, '*');

    if (p == NULL)
        return NULL;
    return xstrdup(p + 1);
}

/* ------------------------------------------------------------------ */
/* 1. Blocks                                                          */
/* ------------------------------------------------------------------ */

static int insn_at(LFn *F, unsigned long addr)
{
    int i;

    for (i = 0; i < F->ninsns; i++)
        if (F->in[i].addr == addr)
            return i;
    return -1;
}

static int is_nop(const CInsn *in)
{
    return strncmp(in->mn, "nop", 3) == 0 || (strcmp(in->mn, "xchg") == 0 && in->nops == 2
           && in->op[0].kind == O_REG && in->op[1].kind == O_REG
           && in->op[0].reg == RAX && in->op[1].reg == RAX && in->op[0].bits == 16);
}

static void make_blocks(LFn *F)
{
    char *leader = xmalloc((size_t)F->ninsns + 1);
    int i, n = 0;

    memset(leader, 0, (size_t)F->ninsns + 1);
    leader[0] = 1;
    for (i = 0; i < F->ninsns; i++) {
        CInsn *in = &F->in[i];

        if (in->has_target || strcmp(in->mn, "jmp") == 0 || is_jcc(in->mn)) {
            int t = in->has_target ? insn_at(F, in->target) : -1;   /* jmp *%rax has none */

            if (t < 0)
                refuse(i, "a jump out of the function (gcc: %s), which JP10 has no form for",
                       in->text);
            leader[t] = 1;
            leader[i + 1] = 1;
        }
        if (strcmp(in->mn, "ret") == 0)
            leader[i + 1] = 1;
    }
    F->block_of = xmalloc(sizeof(int) * (size_t)F->ninsns);
    F->b = NULL;
    for (i = 0; i < F->ninsns; i++) {
        if (leader[i]) {
            F->b = grow_one(F->b, (size_t)n, sizeof *F->b);
            memset(&F->b[n], 0, sizeof F->b[n]);
            F->b[n].start = i;
            F->b[n].taken = F->b[n].fall = -1;
            F->b[n].loop = -1;
            n++;
        }
        F->block_of[i] = n - 1;
        F->b[n - 1].end = i + 1;
    }
    F->nb = n;
    for (i = 0; i < n; i++) {
        LBlock *b = &F->b[i];
        CInsn *last = &F->in[b->end - 1];

        if (strcmp(last->mn, "ret") == 0) {
            b->term = T_RET;
        } else if (strcmp(last->mn, "jmp") == 0) {
            b->term = T_JMP;
            b->taken = F->block_of[insn_at(F, last->target)];
        } else if (is_jcc(last->mn)) {
            b->term = T_JCC;
            b->taken = F->block_of[insn_at(F, last->target)];
            if (i + 1 >= n)
                refuse(b->end - 1, "a jump at the end of the function");
            b->fall = i + 1;
        } else {
            b->term = T_FALL;
            if (i + 1 >= n)
                refuse(b->end - 1, "the code runs past the end of the function");
            b->fall = i + 1;
        }
    }
    for (i = 0; i < n; i++) {
        int s[2] = { F->b[i].taken, F->b[i].fall }, k;

        for (k = 0; k < 2; k++)
            if (s[k] >= 0) {
                LBlock *t = &F->b[s[k]];

                t->pred = grow_one(t->pred, (size_t)t->npred, sizeof(int));
                t->pred[t->npred++] = i;
            }
    }
    free(leader);
}

static int succ_of(LFn *F, int b, int k)
{
    return k == 0 ? F->b[b].taken : F->b[b].fall;
}

/* reverse postorder and dominators */
static int *rpo_order;
static int nrpo;

static void dfs(LFn *F, int b, char *seen, int *post, int *np)
{
    int k;

    seen[b] = 1;
    for (k = 1; k >= 0; k--) {          /* the fall-through first, then the jump */
        int s = succ_of(F, b, k);

        if (s >= 0 && !seen[s])
            dfs(F, s, seen, post, np);
    }
    post[(*np)++] = b;
}

static void dominators(LFn *F)
{
    char *seen = xmalloc((size_t)F->nb);
    int *post = xmalloc(sizeof(int) * (size_t)F->nb);
    int np = 0, i, changed;

    memset(seen, 0, (size_t)F->nb);
    dfs(F, 0, seen, post, &np);
    rpo_order = xmalloc(sizeof(int) * (size_t)np);
    nrpo = np;
    for (i = 0; i < np; i++) {
        rpo_order[i] = post[np - 1 - i];
        F->b[rpo_order[i]].rpo = i;
    }
    for (i = 0; i < F->nb; i++) {
        if (!seen[i]) {
            /* a block nothing reaches: gcc leaves none at -Og */
            refuse(F->b[i].start, "a block of gcc's code that nothing reaches");
        }
        F->b[i].idom = -1;
    }
    F->b[0].idom = 0;
    do {
        changed = 0;
        for (i = 1; i < np; i++) {
            int b = rpo_order[i], k, nd = -1;

            for (k = 0; k < F->b[b].npred; k++) {
                int p = F->b[b].pred[k];

                if (F->b[p].idom < 0)
                    continue;
                if (nd < 0) {
                    nd = p;
                } else {
                    int x = p, y = nd;

                    while (x != y) {
                        while (F->b[x].rpo > F->b[y].rpo)
                            x = F->b[x].idom;
                        while (F->b[y].rpo > F->b[x].rpo)
                            y = F->b[y].idom;
                    }
                    nd = x;
                }
            }
            if (nd >= 0 && F->b[b].idom != nd) {
                F->b[b].idom = nd;
                changed = 1;
            }
        }
    } while (changed);
    free(seen);
    free(post);
}

static int dominates(LFn *F, int a, int b)
{
    while (b != a) {
        if (b == 0)
            return a == 0;
        b = F->b[b].idom;
    }
    return 1;
}

/* A short way to a ret: at most 3 instructions with a line, no jumps but
 * one jmp onwards, no calls. */
static int retchain_len(LFn *F, int b, int depth)
{
    LBlock *bl = &F->b[b];
    int i, n = 0;

    if (depth > 3)
        return 99;
    for (i = bl->start; i < bl->end; i++) {
        const char *m = F->in[i].mn;

        if (strcmp(m, "call") == 0 || is_jcc(m))
            return 99;
        if (!is_nop(&F->in[i]) && strcmp(m, "pop") != 0 && strcmp(m, "jmp") != 0
            && strcmp(m, "ret") != 0 && !(strcmp(m, "add") == 0 && F->in[i].nops == 2
                                          && F->in[i].op[1].kind == O_REG && F->in[i].op[1].reg == RSP))
            n++;
    }
    if (bl->term == T_RET)
        return n;
    if (bl->term == T_JMP || bl->term == T_FALL) {
        int next = bl->term == T_JMP ? bl->taken : bl->fall;

        if (F->b[next].npred > 1 && F->b[next].term != T_RET)
            return 99;
        return n + retchain_len(F, next, depth + 1);
    }
    return 99;
}

static void loops(LFn *F)
{
    int b, k;

    F->nloops = 0;
    F->loops = NULL;
    for (b = 0; b < F->nb; b++) {
        for (k = 0; k < 2; k++) {
            int h = succ_of(F, b, k), li;
            LLoop *L = NULL;
            int *stack, ns = 0;

            if (h < 0 || !dominates(F, h, b))
                continue;
            for (li = 0; li < F->nloops; li++)
                if (F->loops[li].header == h)
                    L = &F->loops[li];
            if (L == NULL) {
                F->loops = grow_one(F->loops, (size_t)F->nloops, sizeof *F->loops);
                L = &F->loops[F->nloops++];
                memset(L, 0, sizeof *L);
                L->header = h;
                L->follow = -1;
                L->parent = -1;
                L->body = xmalloc((size_t)F->nb);
                memset(L->body, 0, (size_t)F->nb);
                L->body[h] = 1;
            }
            stack = xmalloc(sizeof(int) * (size_t)F->nb * 2);
            if (!L->body[b]) {
                L->body[b] = 1;
                stack[ns++] = b;
            }
            while (ns > 0) {
                int x = stack[--ns], p;

                for (p = 0; p < F->b[x].npred; p++) {
                    int y = F->b[x].pred[p];

                    if (!L->body[y]) {
                        L->body[y] = 1;
                        stack[ns++] = y;
                    }
                }
            }
            free(stack);
        }
    }
    /* a back edge into a block that does not dominate it: a loop with two ways in */
    for (b = 0; b < F->nb; b++)
        for (k = 0; k < 2; k++) {
            int s = succ_of(F, b, k);

            if (s >= 0 && F->b[s].rpo <= F->b[b].rpo && !dominates(F, s, b))
                refuse(F->b[b].end - 1, "a loop that is entered in two places, which JP10 "
                       "cannot write without a label");
        }
    /* nesting, and the innermost loop of each block */
    {
        int i, j;

        for (i = 0; i < F->nloops; i++) {
            int best = -1, bestn = 1 << 30;

            for (j = 0; j < F->nloops; j++) {
                int n = 0, x;

                if (i == j || !F->loops[j].body[F->loops[i].header])
                    continue;
                for (x = 0; x < F->nb; x++)
                    n += F->loops[j].body[x];
                if (n < bestn) {
                    bestn = n;
                    best = j;
                }
            }
            F->loops[i].parent = best;
        }
        for (b = 0; b < F->nb; b++) {
            int best = -1, bestn = 1 << 30;

            for (i = 0; i < F->nloops; i++) {
                int n = 0, x;

                if (!F->loops[i].body[b])
                    continue;
                for (x = 0; x < F->nb; x++)
                    n += F->loops[i].body[x];
                if (n < bestn) {
                    bestn = n;
                    best = i;
                }
            }
            F->b[b].loop = best;
        }
    }
    /* the follow: where the loop is left to, other than a ret */
    {
        int i;

        for (i = 0; i < F->nloops; i++) {
            LLoop *L = &F->loops[i];
            int x, cand = -1, from_header = -1;

            for (x = 0; x < F->nb; x++) {
                if (!L->body[x])
                    continue;
                for (k = 0; k < 2; k++) {
                    int s = succ_of(F, x, k);

                    if (s < 0 || L->body[s])
                        continue;
                    if (x == L->header)
                        from_header = s;
                    if (cand < 0)
                        cand = s;
                }
            }
            L->follow = from_header >= 0 ? from_header : cand;
        }
    }
    for (b = 0; b < F->nb; b++)
        F->b[b].retchain = retchain_len(F, b, 0) <= 3;
}

/* ------------------------------------------------------------------ */
/* 2. Values                                                          */
/* ------------------------------------------------------------------ */

static int find(LFn *F, int d)
{
    while (F->defs[d].parent != d) {
        F->defs[d].parent = F->defs[F->defs[d].parent].parent;
        d = F->defs[d].parent;
    }
    return d;
}

static void unite(LFn *F, int a, int b)
{
    a = find(F, a);
    b = find(F, b);
    if (a == b)
        return;
    /* the earlier one stays the root: the entry, then the first write */
    if (a > b) {
        int t = a;

        a = b;
        b = t;
    }
    F->defs[b].parent = a;
}

static int new_def(LFn *F, int reg, int insn, int kind)
{
    LDef *d;

    F->defs = grow_one(F->defs, (size_t)F->ndefs, sizeof *F->defs);
    d = &F->defs[F->ndefs];
    d->reg = reg;
    d->insn = insn;
    d->kind = kind;
    d->parent = F->ndefs;
    d->cname = NULL;
    return F->ndefs++;
}

static unsigned bit(int r)
{
    return r >= 0 && r < NR ? 1u << r : 0;
}

static unsigned addr_regs(const COp *o)
{
    return o->kind == O_MEM ? bit(o->base) | bit(o->index) : 0;
}

static int is_mn(const CInsn *in, const char *m)
{
    return strcmp(in->mn, m) == 0;
}

static int starts(const CInsn *in, const char *m)
{
    return strncmp(in->mn, m, strlen(m)) == 0;
}

/* The base mnemonic, without a size suffix objdump may have added:
 * "addq" -> "add", "movzbl" stays "movzbl" */
static const char *base_mn(const CInsn *in, char *out)
{
    static const char *const plain[] = {
        "mov", "add", "sub", "and", "or", "xor", "cmp", "test", "inc", "dec", "neg", "not",
        "shl", "shr", "sar", "sal", "rol", "ror", "imul", "idiv", "div", "mul", "lea",
        "push", "pop", NULL };
    size_t len = strlen(in->mn);
    int k;

    for (k = 0; plain[k] != NULL; k++) {
        size_t pl = strlen(plain[k]);

        if (strcmp(in->mn, plain[k]) == 0
            || (len == pl + 1 && strncmp(in->mn, plain[k], pl) == 0
                && strchr("bwlq", in->mn[pl]) != NULL)) {
            strcpy(out, plain[k]);
            return out;
        }
    }
    strcpy(out, in->mn);
    return out;
}

/* The size of the operation, from its registers or its suffix */
static int op_bits(const CInsn *in)
{
    int i;
    size_t len = strlen(in->mn);
    char last = in->mn[len - 1];

    for (i = in->nops - 1; i >= 0; i--)
        if (in->op[i].kind == O_REG && in->op[i].bits <= 64)
            return in->op[i].bits;
    if (strchr("bwlq", last) != NULL && len > 2)
        return last == 'b' ? 8 : last == 'w' ? 16 : last == 'l' ? 32 : 64;
    return 64;
}

static int is_two_addr(const char *bm)
{
    static const char *const two[] = { "add", "sub", "and", "or", "xor", "inc", "dec", "neg",
                                       "not", "shl", "shr", "sar", "sal", "rol", "ror", "imul",
                                       "adc", "sbb", NULL };
    int k;

    for (k = 0; two[k] != NULL; k++)
        if (strcmp(bm, two[k]) == 0)
            return 1;
    return 0;
}

static int fn_returns_value(CFunc *c)
{
    CType *t = learn_strip(c->type);

    return t != NULL && t->kind != LT_VOID;
}

static int is_decimal_type(CType *t)
{
    t = learn_strip(t);
    while (t != NULL && t->kind == LT_CONST)
        t = learn_strip(t->target);
    return t != NULL && t->kind == LT_FLOAT;
}

/* The register a function's result comes back in */
static int result_reg_of(CFunc *c)
{
    return is_decimal_type(c->type) ? XMM0 : RAX;
}

/* The register parameter k comes in: whole numbers and pointers in rdi,
 * rsi ..., decimals in xmm0, xmm1 ...; REG_NONE past them */
static int param_reg(CFunc *c, int k)
{
    int j, ints = 0, decs = 0;

    for (j = 0; j < k; j++) {
        if (is_decimal_type(c->params[j].type))
            decs++;
        else
            ints++;
    }
    if (is_decimal_type(c->params[k].type))
        return decs < 8 ? XMM0 + decs : REG_NONE;
    return ints < 6 ? arg_regs[ints] : REG_NONE;
}

static unsigned xmm_all(void)
{
    unsigned m = 0;
    int r;

    for (r = XMM0; r <= XMM15; r++)
        m |= 1u << r;
    return m;
}

/* Decimal instructions: SSE's scalar ones gcc uses */
static int is_sse_arith(const char *m)
{
    static const char *const a[] = { "addsd", "subsd", "mulsd", "divsd", "addss", "subss",
                                     "mulss", "divss", "minsd", "maxsd", "minss", "maxss", NULL };
    int k;

    for (k = 0; a[k] != NULL; k++)
        if (strcmp(m, a[k]) == 0)
            return 1;
    return 0;
}

/* ---- a call: its arguments, in C's order ---- */

typedef struct CallInfo {
    LFn *g;                     /* a function of the file */
    CDecl *cd;                  /* or one use cstd or use cmath declares */
    int nargs;
    int reg[16];
    char *type[16];             /* the JP10 type it goes in as; "" after ... */
    int result_reg;             /* REG_NONE: none */
    char *result_type;          /* "" for none */
    int al;                     /* variadic: gcc's mov $N, %eax, or -1 */
    int nfixed;
} CallInfo;

/* A constant text gcc's code points to, as JP10 writes it: "n is %ld\n" */
static char *text_const(LFn *F, int i, const char *sym, long long off, char **raw)
{
    CFile *f = F->file;
    int k;

    for (k = 0; k < f->nsecs && sym != NULL; k++) {
        CSection *sc = &f->secs[k];
        LBuf b = { 0 };
        long at;

        if (strcmp(sc->name, sym) != 0)
            continue;
        if (off < 0 || off >= sc->size)
            break;
        bput(&b, "\"");
        for (at = off; at < sc->size && sc->bytes[at] != 0; at++) {
            unsigned char c = sc->bytes[at];

            if (c == '\n')
                bput(&b, "\\n");
            else if (c == '\t')
                bput(&b, "\\t");
            else if (c == '\r')
                bput(&b, "\\r");
            else if (c == '\\' || c == '"')
                bput(&b, "\\%c", c);
            else if (c < 0x20 || c == 0x7F)
                refuse(i, "a text with the byte %d in it, which JP10 has no escape for", c);
            else
                bput(&b, "%c", c);
        }
        if (at >= sc->size)
            break;
        bput(&b, "\"");
        if (raw != NULL)
            *raw = xstrndup((const char *)sc->bytes + off, (size_t)(at - off));
        return b.s;
    }
    refuse(i, "the address of %s, which is not a text in the file (globals come later)",
           sym != NULL ? sym : "a constant");
    return NULL;
}

/* The kinds of the arguments a printf format asks for: 'i' a whole number
 * or a pointer, 'f' a decimal; NULL for one it cannot read */
static char *format_args(const char *fm)
{
    LBuf b = { 0 };
    const char *p;

    bput(&b, "%s", "");
    for (p = fm; *p; p++) {
        if (*p != '%')
            continue;
        p++;
        if (*p == '%')
            continue;
        while (*p && strchr("-+ #0'", *p))
            p++;
        if (*p == '*') {
            bput(&b, "i");
            p++;
        }
        while (isdigit((unsigned char)*p))
            p++;
        if (*p == '.') {
            p++;
            if (*p == '*') {
                bput(&b, "i");
                p++;
            }
            while (isdigit((unsigned char)*p))
                p++;
        }
        while (*p && strchr("hlLqjzt", *p))
            p++;
        if (*p == '\0')
            return NULL;
        if (strchr("diouxXcspn", *p))
            bput(&b, "i");
        else if (strchr("fFeEgGaA", *p))
            bput(&b, "f");
        else
            return NULL;
    }
    return b.s;
}

/* The instruction that last wrote register r before instruction i, in its block */
static int writer_before(LFn *F, int i, int r)
{
    int j;

    for (j = i - 1; j >= 0 && F->block_of[j] == F->block_of[i]; j--) {
        CInsn *m = &F->in[j];
        COp *d = m->nops > 0 ? &m->op[m->nops - 1] : NULL;

        if (is_mn(m, "call"))
            return -1;
        if (d != NULL && d->kind == O_REG && d->reg == r && !starts(m, "cmp") && !starts(m, "test"))
            return j;
    }
    return -1;
}

static CallInfo *call_info(LFn *F, int i)
{
    CInsn *in = &F->in[i];
    CallInfo *ci;
    int k, ints = 0, decs = 0;

    if (F->ci == NULL) {
        F->ci = xmalloc(sizeof *F->ci * (size_t)F->ninsns);
        F->ci_done = xmalloc((size_t)F->ninsns);
        memset(F->ci_done, 0, (size_t)F->ninsns);
    }
    ci = &F->ci[i];
    if (F->ci_done[i])
        return ci->g != NULL || ci->cd != NULL ? ci : NULL;
    F->ci_done[i] = 1;
    memset(ci, 0, sizeof *ci);
    for (k = 0; k < 16; k++)
        ci->type[k] = "";
    ci->result_type = "";
    ci->al = -1;
    ci->result_reg = REG_NONE;
    ci->g = in->callee != NULL ? find_fn(in->callee) : NULL;
    if (ci->g != NULL) {
        CFunc *c = ci->g->c;

        for (k = 0; k < c->nparams && k < 16; k++) {
            const char *why;
            char *t = jp10_type(c->params[k].type, &why);

            ci->reg[k] = param_reg(c, k);
            ci->type[k] = t != NULL ? t : "";
        }
        ci->nargs = ci->nfixed = c->nparams < 16 ? c->nparams : 16;
        if (fn_returns_value(c)) {
            const char *why;
            char *t = jp10_type(c->type, &why);

            ci->result_reg = result_reg_of(c);
            ci->result_type = t != NULL ? t : "";
        }
        return ci;
    }
    ci->cd = find_cdecl(in->callee);
    if (ci->cd == NULL)
        return NULL;
    for (k = 0; k < ci->cd->nparams; k++) {
        const char *t = ci->cd->ptype[k];

        if (strcmp(t, "callback") == 0)
            refuse(i, "a call to %s, which takes a function C calls back; jp10 learn does not "
                   "write that yet", ci->cd->name);
        ci->reg[k] = t[0] == 'f' ? (decs < 8 ? XMM0 + decs++ : REG_NONE)
                                 : (ints < 6 ? arg_regs[ints++] : REG_NONE);
        if (ci->reg[k] == REG_NONE)
            refuse(i, "a call to %s with arguments on the stack", ci->cd->name);
        ci->type[k] = ci->cd->ptype[k];
    }
    ci->nargs = ci->nfixed = ci->cd->nparams;
    if (ci->cd->result != NULL) {
        ci->result_reg = ci->cd->result[0] == 'f' ? XMM0 : RAX;
        ci->result_type = ci->cd->result;
    }
    if (ci->cd->variadic) {
        /* the rest, from the format: a text in the file */
        int fk = -1, w, nf = 0;
        char *raw = NULL, *kinds;

        for (k = 0; k < ci->cd->nparams; k++)
            if (strcmp(ci->cd->pname[k], "format") == 0)
                fk = k;
        w = fk >= 0 ? writer_before(F, i, ci->reg[fk]) : -1;
        if (w < 0 || !starts(&F->in[w], "mov") || F->in[w].op[0].kind != O_IMM
            || F->in[w].op[0].sym == NULL)
            refuse(i, "a call to %s whose format is not a text written in the call, so what "
                   "follows it is not known", ci->cd->name);
        text_const(F, w, F->in[w].op[0].sym, F->in[w].op[0].symoff, &raw);
        kinds = format_args(raw);
        if (kinds == NULL)
            refuse(i, "a call to %s with a format jp10 learn cannot read", ci->cd->name);
        for (k = 0; kinds[k] != '\0'; k++) {
            if (ci->nargs >= 16)
                refuse(i, "a call to %s with too many arguments", ci->cd->name);
            ci->reg[ci->nargs] = kinds[k] == 'f' ? (decs < 8 ? XMM0 + decs++ : REG_NONE)
                                                 : (ints < 6 ? arg_regs[ints++] : REG_NONE);
            if (ci->reg[ci->nargs] == REG_NONE)
                refuse(i, "a call to %s with arguments on the stack", ci->cd->name);
            ci->type[ci->nargs++] = "";
            nf += kinds[k] == 'f';
        }
        /* al: how many decimals, which JP10 sets itself */
        ci->al = writer_before(F, i, RAX);
        if (ci->al < 0 || !starts(&F->in[ci->al], "mov") || F->in[ci->al].op[0].kind != O_IMM
            || F->in[ci->al].op[0].imm != nf)
            refuse(i, "gcc: %s without the count of decimal arguments in al that the format "
                   "says", in->text);
    }
    return ci;
}

/* What an instruction reads and writes, among the general registers.
 * *two: the registers it reads and writes as one value. */
static void effects(LFn *F, int i, unsigned *use, unsigned *def, unsigned *clob, unsigned *two)
{
    CInsn *in = &F->in[i];
    char bm[24];
    int n = in->nops, k;
    COp *d = n > 0 ? &in->op[n - 1] : NULL;

    *use = *def = *clob = *two = 0;
    base_mn(in, bm);
    if (F->skip[i] == 2)                    /* the prologue and epilogue */
        return;
    if (is_mn(in, "call")) {
        CallInfo *ci = call_info(F, i);

        if (ci != NULL) {
            for (k = 0; k < ci->nargs; k++)
                *use |= bit(ci->reg[k]);
            if (ci->al >= 0)
                *use |= bit(RAX);
        } else {
            for (k = 0; k < 6; k++)
                *use |= bit(arg_regs[k]);
        }
        *clob = bit(RAX) | bit(RCX) | bit(RDX) | bit(RSI) | bit(RDI) | bit(R8) | bit(R9)
                | bit(R10) | bit(R11) | xmm_all();
        *def = ci != NULL ? bit(ci->result_reg) : bit(RAX);
        return;
    }
    if (is_mn(in, "ret")) {
        if (fn_returns_value(F->c))
            *use = bit(result_reg_of(F->c));
        return;
    }
    /* decimals */
    if (d != NULL && n == 2 && (strcmp(bm, "pxor") == 0 || strcmp(bm, "xorpd") == 0
                                || strcmp(bm, "xorps") == 0)
        && in->op[0].kind == O_REG && d->kind == O_REG && in->op[0].reg == d->reg) {
        *def = bit(d->reg);                 /* a new zero */
        return;
    }
    if (d != NULL && n == 2 && (is_sse_arith(in->mn) || strncmp(in->mn, "cvt", 3) == 0
                                || strncmp(in->mn, "ucomis", 6) == 0
                                || strncmp(in->mn, "comis", 5) == 0
                                || is_mn(in, "movsd") || is_mn(in, "movss")
                                || is_mn(in, "movapd") || is_mn(in, "movaps")
                                || is_mn(in, "sqrtsd") || is_mn(in, "sqrtss"))) {
        COp *a = &in->op[0];

        *use = a->kind == O_REG ? bit(a->reg) : addr_regs(a);
        if (d->kind == O_MEM) {
            *use |= addr_regs(d);
            return;
        }
        if (strncmp(in->mn, "ucomis", 6) == 0 || strncmp(in->mn, "comis", 5) == 0) {
            *use |= bit(d->reg);
            return;
        }
        if (is_sse_arith(in->mn)) {
            *use |= bit(d->reg);
            *two = bit(d->reg);
        }
        /* cvtsi2sd keeps the top of the register, but gcc clears it first
         * (pxor) only to break a wait: the value written is new */
        *def = bit(d->reg);
        return;
    }
    if (in->has_target || is_nop(in))
        return;
    if (is_mn(in, "cqto") || is_mn(in, "cltd")) {
        *use = bit(RAX);
        *def = bit(RDX);
        return;
    }
    if (is_mn(in, "cltq")) {
        *use = bit(RAX);
        *def = bit(RAX);
        return;
    }
    if (strcmp(bm, "idiv") == 0 || strcmp(bm, "div") == 0) {
        *use = bit(RAX) | bit(RDX) | (d->kind == O_REG ? bit(d->reg) : addr_regs(d));
        *def = bit(RAX) | bit(RDX);
        return;
    }
    if ((strcmp(bm, "imul") == 0 || strcmp(bm, "mul") == 0) && n == 1) {
        *use = bit(RAX) | (d->kind == O_REG ? bit(d->reg) : addr_regs(d));
        *def = bit(RAX) | bit(RDX);
        return;
    }
    if (strncmp(in->mn, "set", 3) == 0) {
        *def = d->kind == O_REG ? bit(d->reg) : 0;
        *use = d->kind == O_MEM ? addr_regs(d) : 0;
        return;
    }
    for (k = 0; k < n - 1; k++)
        *use |= in->op[k].kind == O_REG ? bit(in->op[k].reg) : addr_regs(&in->op[k]);
    if (d == NULL)
        return;
    if (strcmp(bm, "cmp") == 0 || strcmp(bm, "test") == 0 || strcmp(bm, "push") == 0) {
        *use |= d->kind == O_REG ? bit(d->reg) : addr_regs(d);
        return;
    }
    if (d->kind == O_MEM) {
        *use |= addr_regs(d);
        return;
    }
    if (d->kind != O_REG)
        return;
    if (strcmp(bm, "xor") == 0 && n == 2 && in->op[0].kind == O_REG && in->op[0].reg == d->reg) {
        *use &= ~bit(d->reg);               /* xor %eax, %eax: a new zero */
        *def = bit(d->reg);
        return;
    }
    if (strcmp(bm, "lea") == 0 && n == 2 && in->op[0].kind == O_MEM && in->op[0].base == d->reg
        && in->op[0].index != d->reg) {
        *two = bit(d->reg);
    }
    if (is_two_addr(bm) && !(strcmp(bm, "imul") == 0 && n == 3)) {
        *use |= bit(d->reg);
        *two = bit(d->reg);
    }
    if ((strcmp(bm, "shl") == 0 || strcmp(bm, "shr") == 0 || strcmp(bm, "sar") == 0
         || strcmp(bm, "sal") == 0 || strcmp(bm, "rol") == 0 || strcmp(bm, "ror") == 0) && n == 2
        && in->op[0].kind == O_REG)
        *use |= bit(RCX);
    *def |= bit(d->reg);
}

static int at_place(const CVar *v, int r, unsigned long a)
{
    int k;

    if (v->whole_function && v->whole_reg == r)
        return 1;
    for (k = 0; k < v->nranges; k++)
        if (v->ranges[k].reg == r && v->ranges[k].lo <= a && a < v->ranges[k].hi)
            return 1;
    return 0;
}

/* Does C line n give name a value: "name = ...", "name += ...", "name++",
 * "long name = ..."? */
static int line_assigns(CFile *f, int n, const char *name)
{
    const char *s, *p;
    size_t len = strlen(name);

    if (n < 1 || n > f->nlines)
        return 0;
    s = f->lines[n - 1];
    for (p = s; (p = strstr(p, name)) != NULL; p += len) {
        const char *q = p + len;

        if ((p > s && (isalnum((unsigned char)p[-1]) || p[-1] == '_'))
            || isalnum((unsigned char)*q) || *q == '_')
            continue;
        if ((q[0] == '+' && q[1] == '+') || (q[0] == '-' && q[1] == '-'))
            return 1;
        if (p >= s + 2 && ((p[-1] == '+' && p[-2] == '+') || (p[-1] == '-' && p[-2] == '-')))
            return 1;
        while (*q == ' ')
            q++;
        if (q[0] == '=' && q[1] != '=')
            return 1;
        if (strchr("+-*/%&|^", q[0]) != NULL && q[0] != '\0' && q[1] == '=')
            return 1;
        if ((q[0] == '<' || q[0] == '>') && q[1] == q[0] && q[2] == '=')
            return 1;
    }
    return 0;
}

/* The C variable in register r just after address a.  When the register
 * has two names there, the one the writing C line (line, 0 if none) gives
 * a value to; else the one in no other register there; else the first. */
static char *cname_at_line(LFn *F, int r, unsigned long a, int line)
{
    int i, n = F->c->nvars + F->c->nparams;
    CVar *cand[16];
    int nc = 0;

    for (i = 0; i < n && nc < 16; i++) {
        CVar *v = i < F->c->nparams ? &F->c->params[i] : &F->c->vars[i - F->c->nparams];

        if (at_place(v, r, a))
            cand[nc++] = v;
    }
    if (nc == 0)
        return NULL;
    if (nc == 1)
        return cand[0]->name;
    for (i = 0; i < nc && line > 0; i++)
        if (line_assigns(F->file, line, cand[i]->name))
            return cand[i]->name;
    for (i = 0; i < nc; i++) {
        int other = 0, q;

        for (q = 0; q < NR && !other; q++)
            if (q != r && at_place(cand[i], q, a))
                other = 1;
        if (!other)
            return cand[i]->name;
    }
    return cand[0]->name;
}

static char *cname_at(LFn *F, int r, unsigned long a)
{
    return cname_at_line(F, r, a, 0);
}

static void liveness(LFn *F)
{
    unsigned *gen = xmalloc(sizeof(unsigned) * (size_t)F->nb);
    unsigned *kill = xmalloc(sizeof(unsigned) * (size_t)F->nb);
    int b, i, changed;

    F->live_in = xmalloc(sizeof(unsigned) * (size_t)F->nb);
    for (b = 0; b < F->nb; b++) {
        unsigned g = 0, k = 0;

        for (i = F->b[b].start; i < F->b[b].end; i++) {
            unsigned u, d, c, t;

            effects(F, i, &u, &d, &c, &t);
            g |= u & ~k;
            k |= d | c;
        }
        gen[b] = g;
        kill[b] = k;
        F->live_in[b] = g;
    }
    do {
        changed = 0;
        for (b = F->nb - 1; b >= 0; b--) {
            unsigned out = 0, in;
            int k;

            for (k = 0; k < 2; k++) {
                int s = succ_of(F, b, k);

                if (s >= 0)
                    out |= F->live_in[s];
            }
            in = gen[b] | (out & ~kill[b]);
            if (in != F->live_in[b]) {
                F->live_in[b] = in;
                changed = 1;
            }
        }
    } while (changed);
    free(gen);
    free(kill);
}

/* Is register r read after instruction i, before it is written again? */
static int live_after(LFn *F, int i, int r)
{
    int b = F->block_of[i], j, k;

    for (j = i + 1; j < F->b[b].end; j++) {
        unsigned u, d, c, t;

        effects(F, j, &u, &d, &c, &t);
        if (u & bit(r))
            return 1;
        if ((d | c) & bit(r))
            return 0;
    }
    for (k = 0; k < 2; k++) {
        int s = succ_of(F, b, k);

        if (s >= 0 && (F->live_in[s] & bit(r)))
            return 1;
    }
    return 0;
}

/* A decimal instruction that reads and writes one register, where the C's
 * variable it reads leaves that register with it (gcc's mulsd %xmm0, %xmm0
 * for x * x: x is no longer there), and the value written has no name: a
 * new value, not the variable's */
static int name_ends_here(LFn *F, int i, int r, const char *a, const char *o)
{
    int k, n = F->c->nvars + F->c->nparams;

    if (a != NULL || o == NULL || !IS_XMM(r))
        return 0;
    for (k = 0; k < n; k++) {
        CVar *v = k < F->c->nparams ? &F->c->params[k] : &F->c->vars[k - F->c->nparams];

        if (strcmp(v->name, o) == 0)
            return at_place(v, r, F->in[i].addr) && !at_place(v, r, F->in[i].next);
    }
    return 0;
}

static void values(LFn *F)
{
    int (*in)[NR];
    int r, b, i, changed, k, entry[NR];

    F->at = xmalloc(sizeof(int[NR]) * (size_t)F->ninsns);
    F->dfn = xmalloc(sizeof(int[NR]) * (size_t)F->ninsns);
    in = xmalloc(sizeof(int[NR]) * (size_t)F->nb);
    for (r = 0; r < NR; r++) {
        entry[r] = new_def(F, r, -1, D_ENTRY);
        F->defs[entry[r]].cname = NULL;
    }
    for (k = 0; k < F->c->nparams; k++)
        if (param_reg(F->c, k) != REG_NONE)
            F->defs[entry[param_reg(F->c, k)]].cname = F->c->params[k].name;
    for (b = 0; b < F->nb; b++)
        for (r = 0; r < NR; r++)
            in[b][r] = b == 0 ? entry[r] : -1;
    /* the defs each instruction makes, once */
    for (i = 0; i < F->ninsns; i++) {
        unsigned u, d, c, t;

        for (r = 0; r < NR; r++)
            F->dfn[i][r] = -1;
        effects(F, i, &u, &d, &c, &t);
        for (r = 0; r < NR; r++) {
            if (d & bit(r)) {
                F->dfn[i][r] = new_def(F, r, i, D_INSN);
                F->defs[F->dfn[i][r]].cname = cname_at_line(F, r, F->in[i].next, F->in[i].line);
            } else if (c & bit(r)) {
                F->dfn[i][r] = new_def(F, r, i, D_CLOBBER);
            }
        }
    }
    do {
        changed = 0;
        for (k = 0; k < nrpo; k++) {
            int cur[NR];

            b = rpo_order[k];
            for (r = 0; r < NR; r++)
                cur[r] = in[b][r];
            for (i = F->b[b].start; i < F->b[b].end; i++) {
                unsigned u, d, c, t;

                effects(F, i, &u, &d, &c, &t);
                for (r = 0; r < NR; r++)
                    F->at[i][r] = cur[r];
                for (r = 0; r < NR; r++) {
                    int nd = F->dfn[i][r];

                    if (nd < 0)
                        continue;
                    if ((t & bit(r)) && cur[r] >= 0) {
                        const char *a = F->defs[nd].cname, *o = F->defs[find(F, cur[r])].cname;

                        if ((a == NULL || o == NULL || strcmp(a, o) == 0)
                            && !name_ends_here(F, i, r, a, o)) {
                            if (find(F, nd) != find(F, cur[r])) {
                                unite(F, nd, cur[r]);
                                changed = 1;
                            }
                        }
                    }
                    cur[r] = nd;
                }
            }
            for (i = 0; i < 2; i++) {
                int s = succ_of(F, b, i);

                if (s < 0)
                    continue;
                for (r = 0; r < NR; r++) {
                    if (cur[r] < 0)
                        continue;
                    if (in[s][r] < 0) {
                        in[s][r] = cur[r];
                        changed = 1;
                    } else if ((F->live_in[s] & bit(r)) && find(F, in[s][r]) != find(F, cur[r])) {
                        unite(F, in[s][r], cur[r]);
                        changed = 1;
                    }
                }
            }
        }
    } while (changed);
    free(in);
}

/* ------------------------------------------------------------------ */
/* 3. Webs and their types                                            */
/* ------------------------------------------------------------------ */

static LWeb *web_def(LFn *F, int d)
{
    return &F->webs[F->web_of[find(F, d)]];
}

static LWeb *web_use(LFn *F, int i, int r)
{
    if (F->at[i][r] < 0)
        refuse(i, "a register read before anything gives it a value");
    return web_def(F, F->at[i][r]);
}

static LWeb *web_out(LFn *F, int i, int r)
{
    if (F->dfn[i][r] < 0)
        refuse(i, "internal: no value written");
    return web_def(F, F->dfn[i][r]);
}

static int tfind(LFn *F, int w)
{
    while (F->webs[w].tclass != w)
        w = F->webs[w].tclass = F->webs[F->webs[w].tclass].tclass;
    return w;
}

static void tunite(LFn *F, LWeb *a, LWeb *b)
{
    int x = tfind(F, (int)(a - F->webs)), y = tfind(F, (int)(b - F->webs));

    if (x != y)
        F->webs[y].tclass = x;
}

static void note_use(LFn *F, int i, LWeb *w, int bits)
{
    CInsn *in = &F->in[i];
    char bm[24];

    if (bits <= 0 || bits > 64)
        return;
    /* a plain mov between registers can say "as u32"; what else reads all 64 cannot */
    base_mn(in, bm);
    if (bits == 64 && w->whole_at == 0
        && !(strcmp(bm, "mov") == 0 && in->nops == 2 && in->op[0].kind == O_REG
             && in->op[1].kind == O_REG))
        w->whole_at = i + 1;
    if (bits > w->maxuse)
        w->maxuse = bits;
    if (w->minuse == 0 || bits < w->minuse)
        w->minuse = bits;
}

static void set_sign(LFn *F, LWeb *w, int s)
{
    LWeb *c = &F->webs[tfind(F, (int)(w - F->webs))];

    if (c->sign < 0)
        c->sign = s;
}

/* The signedness a jump says its compare was */
static int jump_sign(const char *j)
{
    if (!strcmp(j, "jl") || !strcmp(j, "jle") || !strcmp(j, "jg") || !strcmp(j, "jge")
        || !strcmp(j, "js") || !strcmp(j, "jns"))
        return 1;
    if (!strcmp(j, "jb") || !strcmp(j, "jbe") || !strcmp(j, "ja") || !strcmp(j, "jae"))
        return 0;
    return -1;
}

static void make_webs(LFn *F)
{
    int d, i, r, k;

    F->web_of = xmalloc(sizeof(int) * (size_t)F->ndefs);
    F->nwebs = 0;
    F->webs = NULL;
    for (d = 0; d < F->ndefs; d++)
        F->web_of[d] = -1;
    for (d = 0; d < F->ndefs; d++) {
        int root = find(F, d);

        if (F->web_of[root] < 0) {
            LWeb w;

            memset(&w, 0, sizeof w);
            w.name = w.type = "";
            w.root = root;
            w.reg = F->defs[root].reg;
            w.sign = -1;
            w.first = 1 << 30;
            w.tclass = F->nwebs;
            F->webs = grow_one(F->webs, (size_t)F->nwebs, sizeof w);
            F->webs[F->nwebs] = w;
            F->web_of[root] = F->nwebs++;
        }
        F->web_of[d] = F->web_of[root];
        {
            LWeb *w = &F->webs[F->web_of[d]];

            if (w->cname == NULL && F->defs[d].cname != NULL)
                w->cname = F->defs[d].cname;
            if (F->defs[d].insn >= 0 && F->defs[d].insn < w->first && F->defs[d].kind == D_INSN)
                w->first = F->defs[d].insn;
            if (F->defs[d].kind == D_ENTRY)
                w->first = -1;
        }
    }
    /* parameters */
    for (k = 0; k < F->c->nparams; k++) {
        int e;

        for (e = 0; e < F->ndefs; e++)
            if (F->defs[e].kind == D_ENTRY && F->defs[e].reg == param_reg(F->c, k)) {
                LWeb *pw = web_def(F, e);

                pw->is_param = k + 1;
                pw->cname = F->c->params[k].name;
            }
    }
    /* widths and uses */
    for (i = 0; i < F->ninsns; i++) {
        CInsn *in = &F->in[i];
        unsigned u, df, c, t;
        char bm[24];
        int bits = op_bits(in);

        if (F->skip[i] == 2)
            continue;
        effects(F, i, &u, &df, &c, &t);
        base_mn(in, bm);
        for (r = 0; r < NR; r++) {
            LWeb *w;

            if (!(u & bit(r)))
                continue;
            w = web_use(F, i, r);
            w->used = 1;
            if (w->cname == NULL)
                w->cname = cname_at(F, r, in->addr);
            if (i < w->first)
                w->first = i;
        }
        for (r = 0; r < NR; r++)
            if ((df & bit(r)) && F->dfn[i][r] >= 0) {
                LWeb *w = web_out(F, i, r);

                if (i < w->first)
                    w->first = i;
            }
        /* the widths each operand reads and writes */
        for (k = 0; k < in->nops; k++) {
            COp *o = &in->op[k];

            if (o->kind == O_MEM) {
                /* an address reads 64 bits; lea's arithmetic reads what it writes */
                int ab = strcmp(bm, "lea") == 0 && in->op[in->nops - 1].kind == O_REG
                         ? in->op[in->nops - 1].bits : 64;

                if (o->base >= 0 && o->base < NR)
                    note_use(F, i, web_use(F, i, o->base), ab);
                if (o->index >= 0 && o->index < NR)
                    note_use(F, i, web_use(F, i, o->index), ab);
            }
            if (o->kind != O_REG || o->reg >= NG)
                continue;
            if ((strcmp(bm, "shl") == 0 || strcmp(bm, "shr") == 0 || strcmp(bm, "sar") == 0
                 || strcmp(bm, "sal") == 0 || strcmp(bm, "rol") == 0 || strcmp(bm, "ror") == 0)
                && k == 0 && in->nops == 2)
                continue;               /* a count in cl: any whole number */
            if (k < in->nops - 1 || strcmp(bm, "cmp") == 0 || strcmp(bm, "test") == 0
                || (t & bit(o->reg)))
                note_use(F, i, web_use(F, i, o->reg), o->bits);
            if (k == in->nops - 1 && (df & bit(o->reg))) {
                LWeb *w = web_out(F, i, o->reg);

                if (o->bits > w->maxdef)
                    w->maxdef = o->bits;
            }
        }
        /* a division, or a multiply with one operand, reads that operand and rax
           at its own width: movl $10, %eax and then divq reads all 64 bits */
        if (in->nops == 1 && (strcmp(bm, "div") == 0 || strcmp(bm, "idiv") == 0
                              || strcmp(bm, "mul") == 0 || strcmp(bm, "imul") == 0)) {
            if (in->op[0].kind == O_REG && in->op[0].reg < NG)
                note_use(F, i, web_use(F, i, in->op[0].reg), in->op[0].bits);
            if (F->at[i][RAX] >= 0)
                note_use(F, i, web_use(F, i, RAX), in->op[0].bits);
        }
        if (is_mn(in, "ret") && (u & bit(RAX)))
            note_use(F, i, web_use(F, i, RAX), type_bits(F->result_type));
        if (is_mn(in, "call")) {
            CallInfo *ci = call_info(F, i);

            for (k = 0; ci != NULL && k < ci->nargs; k++) {
                const char *pt = ci->type[k];

                if (pt[0] != '\0' && pt[0] != 'f' && ci->reg[k] < NG)
                    note_use(F, i, web_use(F, i, ci->reg[k]), type_bits(pt));
            }
        }
        (void)bits;
    }
}

/* gcc copied register reg into register copy, and the copy is read at
 * instruction to.  May that line read reg itself instead?  Not when reg is
 * written on some way from the copying, which ends before instruction from,
 * to there: the names do not show that, as a value changed in place keeps its
 * name.  A way ends where copy gets another value. */
static int copy_outlives(LFn *F, int reg, int copy, int from, int to)
{
    char *seen = xmalloc((size_t)F->nb * 2);
    int *todo = xmalloc(sizeof(int) * (size_t)F->nb * 2);
    int ntodo = 0, found = 0, i = from, b = F->block_of[from], written = 0, k;

    memset(seen, 0, (size_t)F->nb * 2);
    for (;;) {
        for (; i < F->b[b].end; i++) {
            if (i == to && written) {
                found = 1;
                break;
            }
            if (F->dfn[i][copy] >= 0)
                break;
            if (F->dfn[i][reg] >= 0)
                written = 1;
        }
        if (found)
            break;
        for (k = 0; i == F->b[b].end && k < 2; k++) {
            int next = succ_of(F, b, k);

            if (next >= 0 && !seen[2 * next + written]) {
                seen[2 * next + written] = 1;
                todo[ntodo++] = 2 * next + written;
            }
        }
        if (ntodo == 0)
            break;
        ntodo--;
        b = todo[ntodo] / 2;
        written = todo[ntodo] % 2;
        i = F->b[b].start;
    }
    free(seen);
    free(todo);
    return found;
}

/* gcc's own scaling of an index into items of 16, 32 ... bytes, which no
 * address can scale by: movq %rdx, %rax / salq $4, %rax, then either addq
 * %rdi, %rax (the address of items[i]: lea items[i], p) or the result as an
 * index scaled by 1 (items[i].price).  The two steps are folded into the
 * line that uses them; JP10 scales with r11 itself. */
static void struct_index_folds(LFn *F)
{
    int j;

    for (j = 0; j + 2 < F->ninsns; j++) {
        CInsn *m = &F->in[j], *sh = &F->in[j + 1], *ad = &F->in[j + 2];
        char b1[24], b2[24], b3[24];
        LWeb *iw, *rw;
        int r, k, sz;

        base_mn(m, b1);
        base_mn(sh, b2);
        base_mn(ad, b3);
        if (F->skip[j] || F->skip[j + 1] || strcmp(b1, "mov") != 0 || m->nops != 2
            || m->op[0].kind != O_REG || m->op[1].kind != O_REG || m->op[0].bits != 64
            || m->op[1].bits != 64 || m->op[0].reg >= NG || m->op[1].reg >= NG
            || F->block_of[j + 1] != F->block_of[j]
            || (strcmp(b2, "shl") != 0 && strcmp(b2, "sal") != 0) || sh->nops != 2
            || sh->op[0].kind != O_IMM || sh->op[1].kind != O_REG
            || sh->op[1].reg != m->op[1].reg || sh->op[0].imm < 4 || sh->op[0].imm > 12)
            continue;
        r = m->op[1].reg;
        sz = 1 << sh->op[0].imm;
        iw = web_use(F, j, m->op[0].reg);
        rw = web_out(F, j + 1, r);
        if (iw->is_ptr)
            continue;
        /* &base[index] */
        if (F->block_of[j + 2] == F->block_of[j] && strcmp(b3, "add") == 0 && ad->nops == 2
            && ad->op[0].kind == O_REG && ad->op[0].reg < NG && ad->op[1].kind == O_REG
            && ad->op[1].reg == r && ad->op[1].bits == 64) {
            LWeb *bw = web_use(F, j + 2, ad->op[0].reg), *out = web_out(F, j + 2, r);

            if (bw->is_ptr && pointee_struct(bw->type) != NULL && pointee_size(bw->type) == sz) {
                F->skip[j] = F->skip[j + 1] = 6;
                out->lea_of = 1 + (int)(bw - F->webs);
                if (out->type[0] == '\0') {
                    out->type = bw->type;
                    out->is_ptr = 1;
                }
                continue;
            }
        }
        /* an index scaled by 1: every read of it must be one */
        {
            int ok = 1, any = 0;

            for (k = j + 2; k < F->ninsns && ok; k++) {
                CInsn *u = &F->in[k];
                unsigned use, df, cl, tw;
                int q;

                if (F->skip[k] == 2)
                    continue;
                effects(F, k, &use, &df, &cl, &tw);
                if (!(use & bit(r)) || F->at[k][r] < 0 || web_use(F, k, r) != rw)
                    continue;
                for (q = 0; q < u->nops; q++) {
                    COp *o = &u->op[q];

                    if (o->kind == O_REG && o->reg == r)
                        ok = 0;
                    if (o->kind == O_MEM && o->base == r)
                        ok = 0;
                    if (o->kind == O_MEM && o->index == r) {
                        LWeb *bw = o->base >= 0 && o->base < NG ? web_use(F, k, o->base) : NULL;

                        if (o->scale != 1 || bw == NULL || !bw->is_ptr
                            || pointee_struct(bw->type) == NULL || pointee_size(bw->type) != sz
                            || web_use(F, k, m->op[0].reg) != iw
                            || copy_outlives(F, m->op[0].reg, r, j + 2, k))
                            ok = 0;
                        any = 1;
                    }
                }
            }
            if (ok && any) {
                F->skip[j] = F->skip[j + 1] = 6;
                rw->scaled_of = 1 + (int)(iw - F->webs);
                rw->scaled_at = j;
            }
        }
    }
}

/* gcc's test of a mask against the low half of a register: with the mask's
 * top bit clear, testing the whole register sets the same flags (ZF from the
 * same bits, SF 0 both ways, CF and OF 0) */
static int narrow_test(const CInsn *in)
{
    char bm[24];

    base_mn(in, bm);
    return strcmp(bm, "test") == 0 && in->nops == 2 && in->op[0].kind == O_IMM
           && in->op[1].kind == O_REG && in->op[1].bits < 64 && in->op[1].bits >= 8
           && in->op[0].imm >= 0 && in->op[0].imm < (1LL << (in->op[1].bits - 1));
}

/* An instruction of 8 or 16 bits leaves the rest of the register as it was,
 * and one of 32 bits puts zeros there.  JP10 gives a name a whole new value,
 * so where more is read later than the instruction wrote, the line would say
 * something else: refused, unless what learn writes has the same zeros. */
static void part_written(LFn *F, int i)
{
    CInsn *in = &F->in[i];
    COp *o = in->nops > 0 ? &in->op[in->nops - 1] : NULL;
    int k, divides, reg;
    char bm[24];

    base_mn(in, bm);
    divides = in->nops == 1 && (strcmp(bm, "div") == 0 || strcmp(bm, "idiv") == 0);
    if (o == NULL || is_mn(in, "call") || (!divides && o->kind != O_REG))
        return;
    for (k = 0; k < (divides ? 2 : 1); k++) {
        LWeb *x;
        int read;

        reg = !divides ? o->reg : k == 0 ? RAX : RDX;
        if (reg < 0 || reg >= NG || F->dfn[i][reg] < 0)
            continue;
        x = web_out(F, i, reg);
        /* a 32-bit value read as 64 gets its zeros where it is read, by "as u32" */
        read = o->bits == 32 || x->bits > x->maxuse ? x->bits : x->maxuse;
        if (!x->used || x->is_ptr || o->bits <= 0 || read <= o->bits)
            continue;
        if (o->bits < 32)
            refuse(i, "gcc: %s changes only the low %d bits of %s and keeps the rest, and %d bits "
                   "are read after it: JP10 gives the whole register a new value", in->text,
                   o->bits, reg_names[reg], read);
        /* 32 bits: div leaves unsigned numbers, which JP10 widens with zeros */
        if (strcmp(bm, "div") == 0)
            continue;
        /* a plain mov or movz, lea (which has a rule of its own), and a new zero */
        if (strcmp(bm, "mov") == 0 || starts(in, "movz") || strcmp(bm, "lea") == 0
            || (strcmp(bm, "xor") == 0 && in->op[0].kind == O_REG && in->op[0].reg == reg)) {
            if (in->op[0].kind != O_IMM || in->op[0].imm >= 0)
                continue;
        }
        refuse(i, "gcc: %s writes the low 32 bits of %s and zeros above them, and %d bits are read "
               "after it: JP10 would fill them by the sign", in->text, reg_names[reg], read);
    }
}

/* A multiple of a quotient.  gcc works out p * (x / d), p = 2^k - 1, as q * 2^k - q, and the
 * first of the two may not fit in an i64 though the product does: |p * q| <= |x| when p <= d.
 * --check would stop there, so that one name is a u64.  What is not known here stays an i64. */

enum { Q_OTHER, Q_NUMBER, Q_HIGH, Q_SIGN, Q_QUOTIENT };

typedef struct {
    int kind;
    int id;                     /* the same for two registers that hold one value */
    unsigned long long m;       /* Q_NUMBER; Q_HIGH: the factor */
    int of;                     /* Q_HIGH, Q_SIGN: the id of x */
    int added, shift;           /* Q_HIGH: x was added; then shifted right by so many */
    long long d;                /* Q_QUOTIENT: x / d */
} LValue;

static long long magic_divisor(unsigned long long m, int shift, int is_signed);

static int whole_reg(const COp *o)
{
    return o->kind == O_REG && o->reg < NG && o->bits == 64;
}

/* The instruction of this block that gave register r the value instruction i finds, or -1 */
static int given_by(LFn *F, int i, int r)
{
    int j;

    for (j = i - 1; j >= 0 && F->block_of[j] == F->block_of[i]; j--)
        if (F->dfn[j][r] >= 0)
            return j;
    return -1;
}

/* What register r holds when instruction i starts, as far back as its block goes, and DEEP
 * instructions at most (a quotient takes 7, and one or two for copies) */
static LValue value_from(LFn *F, int i, int r, int deep)
{
    LValue v = { 0 }, a, b;
    int j = given_by(F, i, r), last;
    CInsn *in;
    char bm[24];

    v.id = F->at[i][r];
    if (j < 0 || deep == 0)
        return v;
    in = &F->in[j];
    last = in->nops - 1;
    base_mn(in, bm);
    if (strcmp(bm, "imul") == 0 && in->nops == 1 && r == RDX && whole_reg(&in->op[0])) {
        a = value_from(F, j, RAX, deep - 1);
        b = value_from(F, j, in->op[0].reg, deep - 1);
        if ((a.kind == Q_NUMBER) != (b.kind == Q_NUMBER)) {
            v.kind = Q_HIGH;
            v.m = a.kind == Q_NUMBER ? a.m : b.m;
            v.of = a.kind == Q_NUMBER ? b.id : a.id;
        }
        return v;
    }
    if (last < 0 || !whole_reg(&in->op[last]))
        return v;
    if (in->nops == 2 && in->op[0].kind == O_IMM && in->op[0].sym == NULL
        && (strcmp(bm, "mov") == 0 || strcmp(bm, "movabs") == 0)) {
        v.kind = Q_NUMBER;
        v.m = (unsigned long long)in->op[0].imm;
    } else if (strcmp(bm, "mov") == 0 && in->nops == 2 && whole_reg(&in->op[0])) {
        return value_from(F, j, in->op[0].reg, deep - 1);
    } else if ((strcmp(bm, "add") == 0 && in->nops == 2 && whole_reg(&in->op[0]))
               || (strcmp(bm, "lea") == 0 && in->nops == 2 && in->op[0].kind == O_MEM
                   && in->op[0].sym == NULL && in->op[0].disp == 0 && in->op[0].scale <= 1
                   && in->op[0].base >= 0 && in->op[0].base < NG
                   && in->op[0].index >= 0 && in->op[0].index < NG)) {
        int add = bm[0] == 'a';

        a = value_from(F, j, add ? r : in->op[0].base, deep - 1);
        b = value_from(F, j, add ? in->op[0].reg : in->op[0].index, deep - 1);
        if (a.kind != Q_HIGH) {
            LValue other = a;

            a = b;
            b = other;
        }
        if (a.kind == Q_HIGH && !a.added && a.shift == 0 && b.id == a.of) {
            a.id = v.id;
            a.added = 1;
            return a;
        }
    } else if (strcmp(bm, "sar") == 0 && (in->nops == 1 || in->op[0].kind == O_IMM)) {
        int by = in->nops == 1 ? 1 : (int)in->op[0].imm;

        a = value_from(F, j, r, deep - 1);
        if (by == 63) {
            v.kind = Q_SIGN;
            v.of = a.id;
        } else if (a.kind == Q_HIGH && a.shift == 0 && by > 0 && by < 63) {
            a.id = v.id;
            a.shift = by;
            return a;
        }
    } else if (strcmp(bm, "sub") == 0 && in->nops == 2 && whole_reg(&in->op[0])) {
        a = value_from(F, j, r, deep - 1);
        b = value_from(F, j, in->op[0].reg, deep - 1);
        /* (a factor over 2^63 counts as 2^64 less in a signed multiply: then x is added) */
        if (a.kind == Q_HIGH && b.kind == Q_SIGN && a.of == b.of && a.added == (int)(a.m >> 63)) {
            v.kind = Q_QUOTIENT;
            v.d = magic_divisor(a.m, a.shift, 1);       /* 0: not known */
        }
    }
    return v;
}

static LValue value_of(LFn *F, int i, int r)
{
    return value_from(F, i, r, 10);
}

/* Is the name of W written by these three instructions only (copy may be -1), and otherwise
 * only copied to another register, added to one or taken from one? */
static int only_a_multiple(LFn *F, LWeb *w, int copy, int shifted, int taken)
{
    int i, r;

    for (i = 0; i < F->ninsns; i++) {
        CInsn *in = &F->in[i];
        unsigned u, d, c, t;
        char bm[24];

        if (F->skip[i] == 2)
            continue;
        effects(F, i, &u, &d, &c, &t);
        base_mn(in, bm);
        for (r = 0; r < NG; r++) {
            if (F->dfn[i][r] >= 0 && web_def(F, F->dfn[i][r]) == w
                && i != copy && i != shifted && i != taken)
                return 0;
            if (!(u & bit(r)) || F->at[i][r] < 0 || web_def(F, F->at[i][r]) != w
                || i == shifted || i == taken)
                continue;
            if (in->nops != 2 || !whole_reg(&in->op[0]) || !whole_reg(&in->op[1])
                || (strcmp(bm, "mov") != 0 && strcmp(bm, "add") != 0 && strcmp(bm, "sub") != 0))
                return 0;
        }
    }
    return 1;
}

static void multiples_of_quotients(LFn *F)
{
    int i;

    for (i = 0; i < F->ninsns; i++) {
        CInsn *in = &F->in[i], *s;
        char bm[24];
        int j, k, r, copy = -1;
        LValue q;
        LWeb *w;

        if (F->skip[i] == 2 || in->nops != 2 || !whole_reg(&in->op[0]) || !whole_reg(&in->op[1]))
            continue;
        base_mn(in, bm);
        r = in->op[1].reg;
        if (strcmp(bm, "sub") != 0 || (j = given_by(F, i, r)) < 0)
            continue;
        q = value_of(F, i, in->op[0].reg);
        if (q.kind != Q_QUOTIENT)
            continue;
        /* q * 2^k: a lea, or a copy and a shl */
        s = &F->in[j];
        base_mn(s, bm);
        if (strcmp(bm, "lea") == 0 && s->nops == 2 && whole_reg(&s->op[1]) && s->op[0].kind == O_MEM
            && s->op[0].sym == NULL && s->op[0].disp == 0 && s->op[0].base < 0
            && s->op[0].index >= 0 && s->op[0].index < NG) {
            if (value_of(F, j, s->op[0].index).id != q.id)
                continue;
            k = s->op[0].scale == 8 ? 3 : s->op[0].scale == 4 ? 2 : s->op[0].scale == 2 ? 1 : 0;
        } else if ((strcmp(bm, "shl") == 0 || strcmp(bm, "sal") == 0) && whole_reg(&s->op[s->nops - 1])
                   && (s->nops == 1 || s->op[0].kind == O_IMM)) {
            if (value_of(F, j, r).id != q.id || (copy = given_by(F, j, r)) < 0)
                continue;
            k = s->nops == 1 ? 1 : (int)s->op[0].imm;
        } else {
            continue;
        }
        if (k < 1 || k > 62 || (1LL << k) - 1 > q.d)
            continue;
        w = web_out(F, i, r);
        if (w->cname != NULL || w->type[0] != '\0' || w->is_ptr || w->is_param
            || !only_a_multiple(F, w, copy, j, i))
            continue;
        w->type = "u64";
        w->sign = 0;
    }
}

/* The types: from the C's own, then from how the code uses each value */
static void assign_types(LFn *F)
{
    int i, w, k;

    /* named webs take their C type */
    for (w = 0; w < F->nwebs; w++) {
        LWeb *x = &F->webs[w];
        CType *ct = NULL;
        const char *why = NULL;
        char *t;

        if (x->cname == NULL)
            continue;
        for (k = 0; k < F->c->nparams; k++)
            if (strcmp(F->c->params[k].name, x->cname) == 0)
                ct = F->c->params[k].type;
        for (k = 0; k < F->c->nvars && ct == NULL; k++)
            if (strcmp(F->c->vars[k].name, x->cname) == 0)
                ct = F->c->vars[k].type;
        if (ct == NULL)
            continue;
        t = jp10_type(ct, &why);
        if (t == NULL) {
            if (x->used || x->is_param)
                refuse(x->first >= 0 ? x->first : 0, "%s is %s", x->cname, why);
            continue;
        }
        x->type = t;
        x->ctype = ct;
        x->is_ptr = t[0] == '*' || strncmp(t, "reads", 5) == 0;
        x->sign = t[0] == 'i';
        /* the C's variable, widened by gcc: read wider than its type */
        if (!x->is_ptr && x->maxuse > type_bits(t) && !x->is_param) {
            x->type = fmt("%c%d", t[0], x->maxuse);
            x->comment = fmt("%s, widened to %d bits", x->cname, x->maxuse);
        }
    }
    struct_index_folds(F);
    /* values that share a type: copies, the two sides of arithmetic and compares */
    for (i = 0; i < F->ninsns; i++) {
        CInsn *in = &F->in[i];
        char bm[24];

        if (F->skip[i] == 2 || in->nops != 2)
            continue;
        base_mn(in, bm);
        if (in->op[0].kind == O_REG && in->op[1].kind == O_REG && in->op[0].reg < NG
            && in->op[1].reg < NG && in->op[0].bits == in->op[1].bits
            && (strcmp(bm, "mov") == 0 || strcmp(bm, "add") == 0 || strcmp(bm, "sub") == 0
                || strcmp(bm, "cmp") == 0 || strcmp(bm, "and") == 0 || strcmp(bm, "or") == 0
                || strcmp(bm, "xor") == 0 || strcmp(bm, "imul") == 0)) {
            LWeb *a = web_use(F, i, in->op[0].reg);
            LWeb *b = strcmp(bm, "cmp") == 0 ? web_use(F, i, in->op[1].reg)
                                             : web_out(F, i, in->op[1].reg);

            if (!a->is_ptr && !b->is_ptr)
                tunite(F, a, b);
        }
        /* lea k(%a), %b on numbers: b is a's kind of number */
        if (strcmp(bm, "lea") == 0 && in->op[0].kind == O_MEM && in->op[0].base >= 0
            && in->op[0].base < NG && in->op[1].kind == O_REG && in->op[1].reg < NG) {
            LWeb *a = web_use(F, i, in->op[0].base), *b = web_out(F, i, in->op[1].reg);

            if (!a->is_ptr && !b->is_ptr)
                tunite(F, a, b);
        }
    }
    /* signs from how the code uses them */
    for (i = 0; i < F->ninsns; i++) {
        CInsn *in = &F->in[i];
        char bm[24];

        if (F->skip[i] == 2)
            continue;
        base_mn(in, bm);
        if ((strcmp(bm, "cmp") == 0 || strcmp(bm, "test") == 0) && i + 1 < F->ninsns
            && is_jcc(F->in[i + 1].mn)) {
            int s = jump_sign(F->in[i + 1].mn);

            for (k = 0; k < in->nops && s >= 0; k++)
                if (in->op[k].kind == O_REG && in->op[k].reg < NG)
                    set_sign(F, web_use(F, i, in->op[k].reg), s);
        }
        if (narrow_test(in) && in->op[1].reg < NG && F->at[i][in->op[1].reg] >= 0)
            set_sign(F, web_use(F, i, in->op[1].reg), 0);       /* bits tested by a mask */
        if ((strcmp(bm, "sar") == 0 || strcmp(bm, "shr") == 0) && in->op[in->nops - 1].kind == O_REG)
            set_sign(F, web_use(F, i, in->op[in->nops - 1].reg), strcmp(bm, "sar") == 0);
        if ((strcmp(bm, "idiv") == 0 || strcmp(bm, "div") == 0) && in->op[0].kind == O_REG) {
            set_sign(F, web_use(F, i, in->op[0].reg), strcmp(bm, "idiv") == 0);
            set_sign(F, web_use(F, i, RAX), strcmp(bm, "idiv") == 0);
            set_sign(F, web_out(F, i, RAX), strcmp(bm, "idiv") == 0);
            set_sign(F, web_out(F, i, RDX), strcmp(bm, "idiv") == 0);
        }
        if (strcmp(bm, "mul") == 0 && in->nops == 1) {
            set_sign(F, web_use(F, i, RAX), 0);
            set_sign(F, web_out(F, i, RDX), 0);
            if (in->op[0].kind == O_REG)
                set_sign(F, web_use(F, i, in->op[0].reg), 0);
        }
        if (strcmp(bm, "imul") == 0 && in->nops == 1) {
            set_sign(F, web_use(F, i, RAX), 1);
            set_sign(F, web_out(F, i, RDX), 1);
            if (in->op[0].kind == O_REG)
                set_sign(F, web_use(F, i, in->op[0].reg), 1);
        }
        if ((starts(in, "movs") || starts(in, "movz")) && in->op[0].kind == O_REG
            && in->op[0].reg < NG && !is_mn(in, "movsd") && !is_mn(in, "movss"))
            set_sign(F, web_use(F, i, in->op[0].reg), in->mn[3] == 's');
        if (is_mn(in, "call")) {
            CallInfo *ci = call_info(F, i);

            if (ci != NULL && ci->result_reg != REG_NONE && F->dfn[i][ci->result_reg] >= 0) {
                char *t = ci->result_type[0] != '\0' ? ci->result_type : NULL;
                LWeb *x = web_out(F, i, ci->result_reg);

                if (t != NULL && x->type[0] == '\0') {
                    x->type = t;
                    x->is_ptr = t[0] == '*' || strncmp(t, "reads", 5) == 0;
                    x->sign = t[0] == 'i';
                }
            }
        }
    }
    /* named members give their class its sign */
    for (w = 0; w < F->nwebs; w++) {
        LWeb *x = &F->webs[w];

        if (x->type[0] != '\0' && !x->is_ptr) {
            LWeb *c = &F->webs[tfind(F, w)];

            if (c->sign < 0)
                c->sign = x->type[0] == 'i';
        }
    }
    /* pointers made from pointers: lea, and copies */
    for (k = 0; k < 4; k++)
        for (i = 0; i < F->ninsns; i++) {
            CInsn *in = &F->in[i];
            char bm[24];
            COp *d = in->nops > 0 ? &in->op[in->nops - 1] : NULL;

            if (F->skip[i] == 2 || d == NULL || d->kind != O_REG || d->reg >= NG)
                continue;
            base_mn(in, bm);
            if (F->dfn[i][d->reg] < 0)
                continue;
            {
                LWeb *out = web_out(F, i, d->reg);
                LWeb *src = NULL;

                if (out->type[0] != '\0')
                    continue;
                if (strcmp(bm, "mov") == 0 && in->op[0].kind == O_REG && in->op[0].reg < NG)
                    src = web_use(F, i, in->op[0].reg);
                if (strcmp(bm, "lea") == 0 && in->op[0].base >= 0 && in->op[0].base < NG)
                    src = web_use(F, i, in->op[0].base);
                if (strcmp(bm, "lea") == 0 && src != NULL && !src->is_ptr) {
                    if (in->op[0].index >= 0 && in->op[0].index < NG
                        && web_use(F, i, in->op[0].index)->is_ptr)
                        src = web_use(F, i, in->op[0].index);
                }
                if (src != NULL && src->is_ptr) {
                    out->type = src->type;
                    out->is_ptr = 1;
                }
                /* a pointer loaded from a list of pointers */
                if (strcmp(bm, "mov") == 0 && in->op[0].kind == O_MEM && in->op[0].base >= 0
                    && in->op[0].base < NG) {
                    LWeb *bw = web_use(F, i, in->op[0].base);

                    if (bw->is_ptr && pointee_size(bw->type) == 8) {
                        char *pt = pointee_type(bw->type);

                        if (pt != NULL && (pt[0] == '*' || strncmp(pt, "reads", 5) == 0)) {
                            out->type = pt;
                            out->is_ptr = 1;
                        }
                    }
                }
            }
        }
    /* decimals with no name: their type from the instructions that write them */
    for (i = 0; i < F->ninsns; i++) {
        CInsn *in = &F->in[i];
        COp *d = in->nops > 0 ? &in->op[in->nops - 1] : NULL;
        size_t ml = strlen(in->mn);

        if (F->skip[i] == 2 || d == NULL || d->kind != O_REG || !IS_XMM(d->reg)
            || F->dfn[i][d->reg] < 0)
            continue;
        {
            LWeb *x = web_out(F, i, d->reg);

            if (x->type[0] != '\0')
                continue;
            x->type = (ml >= 2 && (strcmp(in->mn + ml - 2, "ss") == 0
                                   || strcmp(in->mn + ml - 2, "ps") == 0))
                      || strncmp(in->mn, "cvtsi2ss", 8) == 0 ? "f32" : "f64";
        }
    }
    /* what a division leaves has the division's sign, whatever the C does with it next */
    for (i = 0; i < F->ninsns; i++) {
        static const int left[2] = { RAX, RDX };        /* the quotient, the remainder */
        CInsn *in = &F->in[i];
        char bm[24];
        int k;

        if (F->skip[i] == 2 || in->nops != 1)
            continue;
        base_mn(in, bm);
        if (strcmp(bm, "div") != 0 && strcmp(bm, "idiv") != 0)
            continue;
        for (k = 0; k < 2; k++) {
            LWeb *x = F->dfn[i][left[k]] >= 0 ? web_out(F, i, left[k]) : NULL;

            if (x != NULL && x->used && x->type[0] == '\0') {
                x->sign = bm[0] == 'i';
                x->type = fmt("%c%d", x->sign ? 'i' : 'u',
                              x->maxuse != 0 ? x->maxuse : in->op[0].bits);
            }
        }
    }
    multiples_of_quotients(F);
    /* the rest: whole numbers, their width from how they are read */
    for (w = 0; w < F->nwebs; w++) {
        LWeb *x = &F->webs[w];
        LWeb *c = &F->webs[tfind(F, w)];
        int bits, s;

        if (x->type[0] != '\0' || (!x->used && x->first >= 1 << 29))
            continue;
        bits = x->maxuse != 0 ? x->maxuse : x->maxdef != 0 ? x->maxdef : 64;
        s = -1;
        {
            /* a member with the C's type decides; then how the code uses them */
            int j;

            for (j = 0; j < F->nwebs; j++)
                if (tfind(F, j) == tfind(F, w) && F->webs[j].cname != NULL
                    && F->webs[j].type[0] != '\0' && !F->webs[j].is_ptr) {
                    s = F->webs[j].type[0] == 'i';
                    break;
                }
        }
        if (s < 0)
            s = c->sign;
        if (s < 0)
            s = bits == 8 ? 0 : 1;      /* a byte is text; other numbers signed */
        x->type = fmt("%c%d", s ? 'i' : 'u', bits);
        x->sign = s;
    }
    for (w = 0; w < F->nwebs; w++) {
        LWeb *x = &F->webs[w];

        if (x->type[0] != '\0')
            x->bits = type_bits(x->type);
    }
    /* C's silent cut: a value written whole and read in part (decision 1) */
    for (i = 0; i < F->ninsns; i++) {
        CInsn *in = &F->in[i];
        int k2;

        if (F->skip[i] == 2)
            continue;
        for (k2 = 0; k2 < in->nops; k2++) {
            COp *o = &in->op[k2];
            LWeb *x;
            char bm[24];

            base_mn(in, bm);
            if (o->kind != O_REG || o->reg >= NG || F->at[i][o->reg] < 0)
                continue;
            if (k2 == 0 && in->nops == 2 && (strcmp(bm, "shl") == 0 || strcmp(bm, "shr") == 0
                || strcmp(bm, "sar") == 0 || strcmp(bm, "sal") == 0 || strcmp(bm, "rol") == 0
                || strcmp(bm, "ror") == 0))
                continue;
            if (k2 == in->nops - 1 && !(strcmp(bm, "cmp") == 0 || strcmp(bm, "test") == 0)
                && (!is_two_addr(bm) || (strcmp(bm, "imul") == 0 && in->nops == 3))
                && !(in->nops == 1 && (strcmp(bm, "div") == 0 || strcmp(bm, "idiv") == 0
                                       || strcmp(bm, "mul") == 0 || strcmp(bm, "imul") == 0
                                       || strcmp(bm, "not") == 0 || strcmp(bm, "neg") == 0
                                       || strcmp(bm, "inc") == 0 || strcmp(bm, "dec") == 0)))
                continue;           /* only written; div, mul, not and the like read theirs */
            x = web_use(F, i, o->reg);
            if (narrow_test(in))
                continue;           /* the same flags as the whole register's test */
            if (x->bits != 0 && o->bits < x->bits && !x->is_ptr)
                refuse(i, "gcc: %s reads the low %d bits of %s, last written as %d bits: C cuts "
                       "a value to a smaller type without a word here.  JP10 reads a smaller "
                       "part of a register only through fit, so this is refused (docs/history.md, "
                       "jp10 learn, decision 1)", in->text, o->bits, reg_names[o->reg], x->bits);
        }
        /* a division writes both its results whole; C may keep only a part */
        if ((starts(in, "div") || starts(in, "idiv")) && in->nops == 1) {
            char dm[24];

            base_mn(in, dm);
            for (k2 = 0; k2 < 2 && (strcmp(dm, "div") == 0 || strcmp(dm, "idiv") == 0); k2++) {
                int r = k2 == 0 ? RAX : RDX;
                LWeb *x = F->dfn[i][r] >= 0 ? web_out(F, i, r) : NULL;

                if (x != NULL && x->used && !x->is_ptr && x->bits != 0 && x->bits < in->op[0].bits)
                    refuse(i, "gcc: %s leaves a %s of %d bits, and only the low %d are used: C "
                           "cuts a value to a smaller type without a word here.  JP10 does that "
                           "only through fit, so this is refused (docs/history.md, jp10 learn, "
                           "decision 1)", in->text, k2 == 0 ? "quotient" : "remainder",
                           in->op[0].bits, x->bits);
            }
        }
        /* lea on numbers reads its registers at the width it writes */
        if (starts(in, "lea") && in->nops == 2 && in->op[0].kind == O_MEM
            && in->op[1].kind == O_REG && in->op[1].bits == 32) {
            int rr[2] = { in->op[0].base, in->op[0].index }, q;

            for (q = 0; q < 2; q++) {
                LWeb *x;

                if (rr[q] < 0 || rr[q] >= NG || F->at[i][rr[q]] < 0)
                    continue;
                x = web_use(F, i, rr[q]);
                if (x->bits > 32 && !x->is_ptr)
                    refuse(i, "gcc: %s reads the low 32 bits of %s, last written as %d bits: C "
                           "cuts a value to a smaller type without a word here.  JP10 reads a "
                           "smaller part of a register only through fit, so this is refused "
                           "(docs/history.md, jp10 learn, decision 1)", in->text, reg_names[rr[q]],
                           x->bits);
            }
        }
        /* a division or a multiply of one operand reads rax at its width too */
        if (in->nops == 1 && in->op[0].kind == O_REG && in->op[0].bits < 64
            && (starts(in, "div") || starts(in, "idiv") || starts(in, "mul") || starts(in, "imul"))
            && F->at[i][RAX] >= 0) {
            LWeb *x = web_use(F, i, RAX);

            if (x->bits != 0 && in->op[0].bits < x->bits && !x->is_ptr)
                refuse(i, "gcc: %s reads the low %d bits of rax, last written as %d bits: C cuts "
                       "a value to a smaller type without a word here.  JP10 reads a smaller "
                       "part of a register only through fit, so this is refused (docs/history.md, "
                       "jp10 learn, decision 1)", in->text, in->op[0].bits, x->bits);
        }
    }
    /* a value written in part and read whole */
    for (i = 0; i < F->ninsns; i++)
        if (F->skip[i] != 2)
            part_written(F, i);
    /* a signed 32-bit value read whole: gcc counts on the zeros above it */
    for (w = 0; w < F->nwebs; w++) {
        LWeb *x = &F->webs[w];

        if (x->whole_at > 0 && x->bits == 32 && x->type[0] == 'i')
            refuse(x->whole_at - 1, "gcc: %s reads 64 bits of %s, whose low 32 are a signed value "
                   "with zeros above it: JP10 would fill them by the sign",
                   F->in[x->whole_at - 1].text, reg_names[x->reg]);
    }
}

/* ------------------------------------------------------------------ */
/* Names                                                              */
/* ------------------------------------------------------------------ */

static int name_taken(LFn *F, const char *n, LWeb *self)
{
    int w, k;

    for (w = 0; w < F->nwebs; w++)
        if (&F->webs[w] != self && F->webs[w].name[0] != '\0' && strcmp(F->webs[w].name, n) == 0)
            return 1;
    for (k = 0; k < nfns; k++)
        if (strcmp(fns[k].c->name, n) == 0)
            return 1;
    return is_reserved_word(n) || strcmp(n, wide_names[0]) == 0 || strcmp(n, wide_names[1]) == 0;
}

/* Why a C variable is in this register too, when the code says it */
static char *why_here(LFn *F, LWeb *x)
{
    int i, calls = 0, live_calls = 0;
    const char *divname = NULL;

    for (i = 0; i < F->ninsns; i++) {
        CInsn *in = &F->in[i];
        char bm[24];

        if (F->skip[i] == 2)
            continue;
        base_mn(in, bm);
        if (strcmp(bm, "idiv") == 0 || strcmp(bm, "div") == 0) {
            divname = bm[0] == 'i' ? "idiv" : "div";
            if (F->at[i][RAX] >= 0 && web_use(F, i, RAX) == x)
                return fmt("%s, where %s wants it", x->cname, divname);
            if (F->dfn[i][RDX] >= 0 && web_out(F, i, RDX) == x)
                return fmt("%s, where %s leaves the remainder", x->cname, divname);
            if (F->dfn[i][RAX] >= 0 && web_out(F, i, RAX) == x)
                return fmt("%s, where %s leaves the quotient", x->cname, divname);
        }
        if ((strcmp(bm, "mul") == 0 || strcmp(bm, "imul") == 0) && in->nops == 1
            && F->dfn[i][RDX] >= 0 && web_out(F, i, RDX) == x)
            return fmt("%s, where %.*s leaves the top half", x->cname,
                       (int)strcspn(in->text, " "), in->text);
        if (is_mn(in, "call")) {
            calls++;
            if (F->at[i][x->reg] >= 0 && web_use(F, i, x->reg) == x)
                live_calls++;
        }
    }
    if (callee_saved(x->reg) && live_calls > 0)
        return fmt("%s, kept across the call%s", x->cname, live_calls > 1 || calls > 1 ? "s" : "");
    /* copied out of rax or rdx, which a division after it uses */
    if (divname != NULL && x->first >= 0 && x->first < F->ninsns) {
        CInsn *d = &F->in[x->first];

        if (starts(d, "mov") && d->nops == 2 && d->op[0].kind == O_REG
            && (d->op[0].reg == RDX || d->op[0].reg == RAX))
            return fmt("%s, out of %s, which %s uses", x->cname, reg_names[d->op[0].reg], divname);
    }
    return fmt("%s, here too", x->cname);
}

static void name_webs(LFn *F)
{
    int w, order, v = 1;
    int *idx = xmalloc(sizeof(int) * (size_t)F->nwebs);
    int n = 0, i, j;

    /* parameters first, in order, then by the first instruction */
    for (w = 0; w < F->nwebs; w++)
        idx[n++] = w;
    for (i = 0; i < n; i++)
        for (j = i + 1; j < n; j++) {
            LWeb *a = &F->webs[idx[i]], *b = &F->webs[idx[j]];
            int ka = a->is_param ? a->is_param - 100 : a->first;
            int kb = b->is_param ? b->is_param - 100 : b->first;

            if (kb < ka) {
                int t = idx[i];

                idx[i] = idx[j];
                idx[j] = t;
            }
        }
    for (order = 0; order < n; order++) {
        LWeb *x = &F->webs[idx[order]];

        if ((!x->used && !x->is_param) || x->scaled_of > 0)
            continue;
        if (x->cname != NULL) {
            char *cand = x->cname;      /* all of it: a name cut short can be another's */
            int k;

            if (is_reserved_word(cand) || find_fn(cand) != NULL) {
                cand = fmt("%s_", x->cname);
                x->comment = fmt("%s is a JP10 word, so %s_ here", x->cname, x->cname);
            }
            for (k = 2; name_taken(F, cand, x); k++)
                cand = fmt("%s%d", x->cname, k);
            if (k > 2 && x->comment == NULL)
                x->comment = why_here(F, x);
            x->name = cand;
        } else {
            do
                x->name = fmt("v%d", v++);
            while (name_taken(F, x->name, x));
            x->comment = xstrdup("no name in the C");
        }
    }
    free(idx);
}

/* ------------------------------------------------------------------ */
/* 5. Text                                                            */
/* ------------------------------------------------------------------ */

static LLine *add_line(LFn *F, int indent, int kind, const char *code)
{
    LLine *l;

    F->lines = grow_one(F->lines, (size_t)F->nlines, sizeof *F->lines);
    l = &F->lines[F->nlines++];
    memset(l, 0, sizeof *l);
    l->indent = indent;
    l->kind = kind;
    l->code = xstrdup(code);
    l->setter = -1;
    return l;
}

static void add_note(LLine *l, const char *f, ...)
{
    va_list ap;
    size_t n = strlen(l->note);

    if (n > 0 && n < sizeof l->note - 4) {
        strcat(l->note, "   ");
        n += 3;
    }
    va_start(ap, f);
    vsnprintf(l->note + n, sizeof l->note - n, f, ap);
    va_end(ap);
}

static void line_insn(LLine *l, int i)
{
    if (l->ninsns < 12)
        l->insns[l->ninsns++] = i;
}

/* A number as the type it goes into reads it */
static char *num_text(long long v, int bits, int is_signed)
{
    unsigned long long u = (unsigned long long)v;

    if (bits < 64)
        u &= (1ULL << bits) - 1;
    if (is_signed) {
        long long s = (long long)u;

        if (bits < 64 && (u >> (bits - 1)) & 1)
            s = (long long)(u | ~((1ULL << bits) - 1));
        return fmt("%lld", s);
    }
    if (u > 0xFFFFFFFFULL)
        return fmt("0x%llX", u);
    return fmt("%llu", u);
}

/* The field of struct st at byte off, as ".name", with its JP10 type */
static char *field_at(int i, CType *st, long off, int bits, char **ftype)
{
    int k;

    for (k = 0; k < st->nmembers; k++) {
        CMember *m = &st->members[k];
        CType *mt = learn_strip(m->type);
        const char *why;

        if (m->offset != off || mt == NULL)
            continue;
        if (mt->kind == LT_ARRAY || mt->kind == LT_STRUCT)
            refuse(i, "a field inside the field %s, which jp10 learn does not write yet", m->name);
        if (bits != 0 && mt->size * 8 != bits)
            refuse(i, "gcc reads %d bits of the field %s, of %ld", bits, m->name, mt->size * 8);
        if (ftype != NULL)
            *ftype = jp10_type(mt, &why);
        return fmt(".%s", m->name);
    }
    refuse(i, "an address inside a field of %s", st->name);
    return NULL;
}

/* The JP10 place for a memory operand */
static char *place_note;        /* gcc's steps folded into it, for the line */

static char *place(LFn *F, int i, const COp *o, int bits, char **ptype)
{
    LWeb *bw, *iw = NULL;
    int sz;
    char *pt;
    CType *st;

    if (o->sym != NULL || o->base == -2)
        refuse(i, "a global variable (jp10 learn does not write globals yet)");
    if (o->base == RSP || o->base == RBP)
        refuse(i, "a variable on the stack (jp10 learn does not write them yet)");
    if (o->base < 0)
        refuse(i, "an address with no register in it");
    bw = web_use(F, i, o->base);
    if (!bw->is_ptr)
        refuse(i, "an address made from %s, which is not a pointer", bw->name);
    sz = pointee_size(bw->type);
    pt = pointee_type(bw->type);
    st = pointee_struct(bw->type);
    if (st != NULL) {
        long item = 0, off = o->disp;
        char *at;

        if (o->index >= 0) {
            iw = web_use(F, i, o->index);
            if (iw->scaled_of > 0 && o->scale == 1) {
                place_note = fmt("gcc: %s; %s before it", F->in[iw->scaled_at].text,
                                 F->in[iw->scaled_at + 1].text);
                iw = &F->webs[iw->scaled_of - 1];
            } else if (o->scale != sz) {
                refuse(i, "an index scaled by %d for items of %d bytes", o->scale, sz);
            }
            if (iw->is_ptr)
                refuse(i, "an address made of two pointers");
            if (sz != 1 && sz != 2 && sz != 4 && sz != 8)
                F->uses_r11 = 1;
        }
        item = off >= 0 ? off / sz : -((-off + sz - 1) / sz);
        off -= item * sz;
        if (iw != NULL && item != 0)
            refuse(i, "an item a fixed number of places from an index (gcc: %s), which JP10 "
                   "has no form for", F->in[i].text);
        if (iw != NULL)
            at = fmt("%s[%s]", bw->name, iw->name);
        else if (item != 0)
            at = fmt("%s[%ld]", bw->name, item);
        else
            at = xstrdup(bw->name);
        return fmt("%s%s", at, field_at(i, st, off, bits, ptype));
    }
    if (ptype != NULL)
        *ptype = pt;
    if (bits != 0 && sz * 8 != bits)
        refuse(i, "gcc reads %d bits of an item of %d", bits, sz * 8);
    if (o->index >= 0) {
        iw = web_use(F, i, o->index);
        if (iw->is_ptr)
            refuse(i, "an address made of two pointers");
        if (o->disp != 0)
            refuse(i, "an item a fixed number of places from an index (gcc: %s), which JP10 "
                   "has no form for", F->in[i].text);
        if (o->scale != sz)
            refuse(i, "an index scaled by %d for items of %d bytes", o->scale, sz);
        return fmt("%s[%s]", bw->name, iw->name);
    }
    if (o->disp % sz != 0)
        refuse(i, "an address inside an item");
    return fmt("%s[%lld]", bw->name, o->disp / sz);
}

/* An operand read as a value of the given type */
static char *as_sign(char *src, const char *st, const char *want);
static char *as_type(char *src, const char *st, const char *want);

static char *operand(LFn *F, int i, const COp *o, const char *type, char **otype)
{
    int bits = type != NULL ? type_bits(type) : o->bits;
    int sg = type != NULL ? type[0] == 'i' : 1;

    if (otype != NULL)
        *otype = NULL;
    if (o->kind == O_IMM && o->sym != NULL)
        return text_const(F, i, o->sym, o->symoff, NULL);
    if (o->kind == O_IMM)
        return num_text(o->imm, bits ? bits : 64, sg);
    if (o->kind == O_REG) {
        LWeb *w;

        w = web_use(F, i, o->reg);
        if (otype != NULL)
            *otype = w->type;
        return xstrdup(w->name);
    }
    if (o->kind == O_MEM)
        return place(F, i, o, o->bits != 0 ? o->bits : bits, otype);
    refuse(i, "an operand jp10 learn does not read (gcc: %s)", F->in[i].text);
    return NULL;
}

static const char *opposite(const char *j)
{
    static const char *const pairs[][2] = {
        {"je", "jne"}, {"jz", "jnz"}, {"jl", "jge"}, {"jle", "jg"}, {"jb", "jae"},
        {"jbe", "ja"}, {"js", "jns"}, {"jo", "jno"}, {"jp", "jnp"} };
    size_t k;

    for (k = 0; k < sizeof pairs / sizeof pairs[0]; k++) {
        if (strcmp(pairs[k][0], j) == 0)
            return pairs[k][1];
        if (strcmp(pairs[k][1], j) == 0)
            return pairs[k][0];
    }
    return NULL;
}

/* jz and jnz read as je and jne after cmp */
static const char *jp10_jump(LFn *F, int i, const char *j)
{
    static const char *const ok[] = { "je", "jne", "jz", "jnz", "jl", "jle", "jg", "jge",
                                      "jb", "jbe", "ja", "jae", "jo", "jno", "jp", "jnp", NULL };
    int k;

    (void)F;
    for (k = 0; ok[k] != NULL; k++)
        if (strcmp(ok[k], j) == 0)
            return j;
    refuse(i, "the jump %s, which JP10 does not have", j);
    return NULL;
}

/* ---- the words for a jump at the top of a block ---- */

static const char *rel_words(const char *j)
{
    /* when the jump is taken: Y j X */
    if (!strcmp(j, "je") || !strcmp(j, "jz")) return "is";
    if (!strcmp(j, "jne") || !strcmp(j, "jnz")) return "is not";
    if (!strcmp(j, "jl") || !strcmp(j, "jb")) return "is below";
    if (!strcmp(j, "jle") || !strcmp(j, "jbe")) return "is at most";
    if (!strcmp(j, "jg") || !strcmp(j, "ja")) return "is above";
    if (!strcmp(j, "jge") || !strcmp(j, "jae")) return "is at least";
    return NULL;
}

/* gcc's switch as a bit test: mov $1, %rax; mov %edi, %ecx; shl %cl, %rax;
 * test $MASK, %eax.  The name of what is shifted (month), or NULL. */
static char *bit_test_of(LFn *F, int setter)
{
    int r = F->in[setter].op[1].reg, j, sh = -1, one = 0;
    char *name = NULL;

    for (j = setter - 1; j >= 0; j--) {
        CInsn *p = &F->in[j];
        char bm[24];

        base_mn(p, bm);
        if (p->nops == 2 && p->op[1].kind == O_REG && p->op[1].reg == r && sh < 0) {
            if ((strcmp(bm, "shl") == 0 || strcmp(bm, "sal") == 0) && p->op[0].kind == O_REG
                && p->op[0].reg == RCX)
                sh = j;
            else if (strcmp(bm, "test") != 0)
                return NULL;
            continue;
        }
        if (sh < 0)
            continue;
        if (strcmp(bm, "mov") == 0 && p->nops == 2 && p->op[1].kind == O_REG
            && p->op[1].reg == RCX && p->op[0].kind == O_REG && name == NULL)
            name = web_use(F, j, p->op[0].reg)->name;
        else if (strcmp(bm, "mov") == 0 && p->nops == 2 && p->op[1].kind == O_REG
                 && p->op[1].reg == r && p->op[0].kind == O_IMM && p->op[0].imm == 1)
            one = 1;
        if (name != NULL && one)
            break;
    }
    if (sh < 0 || name == NULL || !one)
        return NULL;
    /* the same value of rcx and of r at the shl as the moves gave */
    return name;
}

/* "only when n is not 2: skip this if it is" */
static char *jump_words(LFn *F, int setter, const char *jump)
{
    CInsn *s;
    char bm[24];
    const char *run = opposite(jump), *rw, *jw;
    char *lhs, *rhs;

    char *saved = place_note, *res;

    if (setter < 0 || run == NULL)
        return NULL;
    s = &F->in[setter];
    base_mn(s, bm);
    rw = rel_words(run);
    jw = rel_words(jump);
    if (rw == NULL)
        return NULL;
    if (strcmp(bm, "test") == 0 && s->op[0].kind == O_IMM && s->op[1].kind == O_REG
        && (!strcmp(jump, "je") || !strcmp(jump, "jne"))) {
        char *what = s->op[0].imm != 0 ? bit_test_of(F, setter) : NULL;

        if (what != NULL) {
            LBuf l = { 0 };
            int k, nb = 0, seen = 0, bits = s->op[1].bits;

            for (k = 0; k < bits; k++)
                nb += (s->op[0].imm >> k) & 1;
            for (k = 0; k < bits; k++)
                if ((s->op[0].imm >> k) & 1) {
                    seen++;
                    bput(&l, "%s%d", seen == 1 ? "" : seen == nb ? " or " : ", ", k);
                }
            place_note = saved;
            /* je skips the block when no bit is set: it runs for these */
            if (!strcmp(jump, "je"))
                return fmt("only when %s is %s: skip this for the others", what, l.s);
            return fmt("only when %s is not %s: skip this for those", what, l.s);
        }
    }
    if (strncmp(bm, "ucomis", 6) == 0 || strncmp(bm, "comis", 5) == 0) {
        lhs = operand(F, setter, &s->op[1], NULL, NULL);
        rhs = operand(F, setter, &s->op[0], NULL, NULL);
    } else if (strcmp(bm, "cmp") == 0) {
        lhs = operand(F, setter, &s->op[1], NULL, NULL);
        rhs = operand(F, setter, &s->op[0], s->op[1].kind == O_REG && s->op[1].reg < NG
                      ? web_use(F, setter, s->op[1].reg)->type : NULL, NULL);
    } else if (strcmp(bm, "test") == 0) {
        rhs = xstrdup("0");
        if (s->op[0].kind == O_REG && s->op[1].kind == O_REG && s->op[0].reg == s->op[1].reg)
            lhs = operand(F, setter, &s->op[1], NULL, NULL);
        else
            lhs = fmt("%s & %s", operand(F, setter, &s->op[1], NULL, NULL),
                      operand(F, setter, &s->op[0], s->op[1].kind == O_REG && s->op[1].reg < NG
                              ? web_use(F, setter, s->op[1].reg)->type : NULL, NULL));
    } else if (s->nops >= 1 && s->op[s->nops - 1].kind == O_REG) {
        lhs = xstrdup(web_out(F, setter, s->op[s->nops - 1].reg)->name);
        rhs = xstrdup("0");
        if (strcmp(run, "je") != 0 && strcmp(run, "jne") != 0 && strcmp(run, "jz") != 0
            && strcmp(run, "jnz") != 0)
            return NULL;
    } else {
        return NULL;
    }
    if ((!strcmp(jump, "je") || !strcmp(jump, "jne") || !strcmp(jump, "jz") || !strcmp(jump, "jnz")))
        res = fmt("only when %s %s %s: skip this if it %s", lhs, rw, rhs,
                  strstr(jw, "not") != NULL ? "is not" : "is");
    else
        res = fmt("only when %s %s %s: skip this if not", lhs, rw, rhs);
    place_note = saved;
    return res;
}

/* the relation an if uses when its block runs: the jump that skips it is j */
static const char *if_rel(const char *j)
{
    if (!strcmp(j, "jne") || !strcmp(j, "jnz")) return "=";
    if (!strcmp(j, "je") || !strcmp(j, "jz")) return "!=";
    if (!strcmp(j, "jl") || !strcmp(j, "jb")) return ">=";
    if (!strcmp(j, "jle") || !strcmp(j, "jbe")) return ">";
    if (!strcmp(j, "jg") || !strcmp(j, "ja")) return "<=";
    if (!strcmp(j, "jge") || !strcmp(j, "jae")) return "<";
    return NULL;
}

/* ---- the statements for one instruction ---- */

static int ninsn_lines;         /* lines written for the instruction being done */

static LLine *stmt(LFn *F, int indent, int i, const char *code)
{
    LLine *l = add_line(F, indent, L_STMT, code);

    line_insn(l, i);
    if (place_note != NULL) {
        add_note(l, "%s", place_note);
        place_note = NULL;
    }
    ninsn_lines++;
    return l;
}

/* The flags: which instruction set them last, in gcc's order and in the
 * JP10 written.  A jump must read the same in both. */
static int gcc_setter;          /* gcc's last flag-setting instruction */
static int jp10_setter;         /* the gcc instruction whose JP10 last set them, or -2 */

static void flags_read(LFn *F, int i)
{
    if (gcc_setter < 0 || jp10_setter != gcc_setter)
        refuse(i, "the flags this jump reads would be changed by the JP10 written for an "
               "instruction before it (gcc: %s)", F->in[i].text);
}

static void emit_insn(LFn *F, int indent, int i);

/* ------------------------------------------------------------------ */
/* 4. Shape                                                           */
/* ------------------------------------------------------------------ */

typedef struct {
    int loop;                   /* the loop being written, -1 at the top */
    int depth;                  /* loops open */
    int open[32];               /* the loops open, outermost first */
} LCtx;

static int *ipdom_cache;        /* per block, for the current region */

/* Post-dominators in the region of loop L (or the whole function): every
 * edge out of it, back to its header, or into a short way to a ret goes to
 * a virtual end. */
static void post_dominators(LFn *F, int L)
{
    int n = F->nb, b, k, changed;
    int *pd = xmalloc(sizeof(int) * (size_t)(n + 1));      /* n is the end */
    int *order = xmalloc(sizeof(int) * (size_t)(n + 1));
    int no = 0;

    for (b = 0; b <= n; b++)
        pd[b] = -1;
    pd[n] = n;
    /* an order from the end backwards: blocks by address, last first, is enough here */
    for (b = n - 1; b >= 0; b--)
        order[no++] = b;
    do {
        changed = 0;
        for (k = 0; k < no; k++) {
            int x = order[k], s, nd = -1;

            if (L >= 0 && !F->loops[L].body[x])
                continue;
            for (s = 0; s < 2; s++) {
                int y = succ_of(F, x, s), t;

                if (y < 0 && s == 1 && F->b[x].term == T_RET)
                    y = n;
                if (y < 0)
                    continue;
                if (y != n) {
                    if ((L >= 0 && (!F->loops[L].body[y] || y == F->loops[L].header))
                        || F->b[y].retchain)
                        y = n;
                }
                if (pd[y] < 0)
                    continue;
                if (nd < 0) {
                    nd = y;
                    continue;
                }
                /* the meet of nd and y, walking up the post-dominator tree */
                t = y;
                {
                    char *mark = xmalloc((size_t)n + 1);
                    int a = nd;

                    memset(mark, 0, (size_t)n + 1);
                    while (1) {
                        mark[a] = 1;
                        if (a == n)
                            break;
                        a = pd[a];
                        if (a < 0)
                            break;
                    }
                    while (t >= 0 && !mark[t])
                        t = t == n ? -1 : pd[t];
                    free(mark);
                }
                nd = t;
            }
            if (F->b[x].term == T_RET)
                nd = n;
            if (nd >= 0 && pd[x] != nd) {
                pd[x] = nd;
                changed = 1;
            }
        }
    } while (changed);
    for (b = 0; b < n; b++)
        ipdom_cache[b] = pd[b] == n ? EXIT_BLOCK : pd[b];
    free(pd);
    free(order);
}

static int ipdom(LFn *F, LCtx *c, int b)
{
    post_dominators(F, c->loop);
    return ipdom_cache[b];
}

static void emit_seq(LFn *F, LCtx *c, int b, int stop, int indent);
static int seq_first;           /* the next emit_seq starts at its stop: a loop's head */

/* A short way to a ret, written where a jump goes to it */
static void emit_retchain(LFn *F, int b, int indent)
{
    while (1) {
        LBlock *bl = &F->b[b];
        int i;

        for (i = bl->start; i < bl->end; i++)
            emit_insn(F, indent, i);
        if (bl->term == T_RET)
            return;
        b = bl->term == T_JMP ? bl->taken : bl->fall;
    }
}

/* Is block b where a loop open in c goes on, or is left to?  *what: 1
 * continue, 2 break; *which: the loop. */
static int control_target(LFn *F, LCtx *c, int b, int *what, int *which)
{
    int k;

    for (k = c->depth - 1; k >= 0; k--) {
        LLoop *L = &F->loops[c->open[k]];

        if (b == L->header) {
            *what = 1;
            *which = k;
            return 1;
        }
        if (b == L->follow) {
            *what = 2;
            *which = k;
            return 1;
        }
    }
    return 0;
}

static char *loop_word(LFn *F, LCtx *c, int what, int which)
{
    LLoop *L = &F->loops[c->open[which]];

    if (which == c->depth - 1)
        return xstrdup(what == 1 ? "continue" : "break");
    if (!L->named) {
        int k, n = 0;

        for (k = 0; k < F->nloops; k++)
            n += F->loops[k].named;
        snprintf(L->name, sizeof L->name, n == 0 ? "outer" : "outer%d", n + 1);
        L->named = 1;
    }
    return fmt("%s %s", what == 1 ? "continue" : "break", L->name);
}

static void emit_loop(LFn *F, LCtx *c, int L, int indent)
{
    LLoop *lp = &F->loops[L];
    int open_at, saved = c->loop;
    LLine *ol;

    if (c->depth >= 32)
        refuse(F->b[lp->header].start, "loops more than 32 deep");
    ol = add_line(F, indent, L_OPEN, "loop {");
    open_at = (int)(ol - F->lines);
    c->open[c->depth++] = L;
    c->loop = L;
    gcc_setter = jp10_setter = -1;
    seq_first = 1;
    emit_seq(F, c, lp->header, lp->header, indent + 1);
    c->depth--;
    c->loop = saved;
    /* loop { ...; J continue; break } is loop { ... } J */
    {
        int n = F->nlines;
        LLine *a = n >= 2 ? &F->lines[n - 2] : NULL, *z = n >= 1 ? &F->lines[n - 1] : NULL;

        if (a != NULL && n - 2 > open_at && a->kind == L_JCONT && a->indent == indent + 1
            && strcmp(a->code + strlen(a->jump), " continue") == 0 && z->kind == L_BREAK
            && z->indent == indent + 1 && strcmp(z->code, "break") == 0) {
            char *close = fmt("} %s", a->jump);
            LLine keep = *a;

            F->nlines -= 2;
            ol = add_line(F, indent, L_CLOSE, close);
            strcpy(ol->note, keep.note);
            memcpy(ol->insns, keep.insns, sizeof keep.insns);
            ol->ninsns = keep.ninsns;
            if (z->note[0] != '\0')
                add_note(ol, "%s", z->note);
            gcc_setter = jp10_setter = -1;
            return;
        }
    }
    /* loop { ...; J break } is loop { ... } J', the opposite of J */
    {
        int n = F->nlines;
        LLine *z = n >= 1 ? &F->lines[n - 1] : NULL;

        if (z != NULL && n - 1 > open_at && z->kind == L_JBREAK && z->indent == indent + 1
            && strcmp(z->code + strlen(z->jump), " break") == 0 && !lp->named
            && opposite(z->jump) != NULL) {
            LLine keep = *z;

            F->nlines--;
            ol = add_line(F, indent, L_CLOSE, fmt("} %s", opposite(keep.jump)));
            memcpy(ol->insns, keep.insns, sizeof keep.insns);
            ol->ninsns = keep.ninsns;
            /* the note said gcc's jump went back: now it is the same jump */
            gcc_setter = jp10_setter = -1;
            return;
        }
    }
    if (lp->named)
        snprintf(F->lines[open_at].code = xmalloc(40), 40, "loop %s {", lp->name);
    add_line(F, indent, L_CLOSE, "}");
    gcc_setter = jp10_setter = -1;
}

/* Turn "cmp X, Y" / "J {" into "if Y REL X {" where it gives gcc's own
 * instructions: the cmp is the line before, and JP10's if writes cmp X, Y
 * and J. */
static void try_if(LFn *F, int open_line, const char *jump, int setter, int to_it)
{
    LLine *cl, *ol = &F->lines[open_line];
    CInsn *s;
    char bm[24];
    const char *rel = if_rel(jump);
    char *x, *y, *yt = NULL, *xt = NULL;

    if (open_line == 0 || rel == NULL || setter < 0)
        return;
    cl = &F->lines[open_line - 1];
    if (!cl->is_cmp_setter_line || cl->ninsns != 1 || cl->insns[0] != setter)
        return;
    /* a second jump on the same compare (gcc's je then jg) needs its flags
       after the block: if compares inside itself, so the cmp line stays */
    if (setter + 2 < F->ninsns && is_jcc(F->in[setter + 1].mn) && is_jcc(F->in[setter + 2].mn))
        return;
    s = &F->in[setter];
    base_mn(s, bm);
    if (strcmp(bm, "test") == 0 && s->op[0].kind == O_REG && s->op[1].kind == O_REG
        && s->op[0].reg == s->op[1].reg && s->op[0].reg < NG
        && web_use(F, setter, s->op[0].reg)->is_ptr
        && (!strcmp(jump, "je") || !strcmp(jump, "jne"))) {
        /* a pointer: JP10 writes cmp 0, p for gcc's test, and so does if */
        y = operand(F, setter, &s->op[1], NULL, &yt);
        x = xstrdup("0");
    } else {
        if (strcmp(bm, "cmp") != 0 || s->op[1].kind == O_IMM)
            return;
        y = operand(F, setter, &s->op[1], NULL, &yt);
        x = operand(F, setter, &s->op[0], yt, &xt);
    }
    /* the signedness of the jump must be the type's: C's cast, with as */
    if (yt != NULL && jump_sign(jump) >= 0 && (yt[0] == 'i' || yt[0] == 'u')
        && (yt[0] == 'i') != jump_sign(jump)) {
        char *want = fmt("%c%d", jump_sign(jump) ? 'i' : 'u', type_bits(yt));

        y = as_sign(y, yt, want);
        x = as_sign(x, xt, want);
    } else if (xt != NULL) {
        x = as_sign(x, xt, yt);
    }
    {
        char *code = fmt("if %s %s %s {", y, rel, x);
        char note[600];

        snprintf(note, sizeof note, "%s", cl->note);
        cl->code = code;
        cl->kind = L_OPEN;
        line_insn(cl, -1);
        cl->ninsns--;
        /* the open line goes: the cmp line is now the if */
        {
            char *jn = to_it ? fmt("gcc: %s; %s to it", s->text, opposite(jump))
                             : fmt("gcc: %s; %s", s->text, jump);
            int k;

            for (k = 0; k < ol->ninsns; k++)
                line_insn(cl, ol->insns[k]);
            cl->note[0] = '\0';
            if (note[0] != '\0' && strcmp(note, fmt("gcc: %s", s->text)) != 0)
                add_note(cl, "%s", note);
            /* the words go: the if says it */
            add_note(cl, "%s", jn);
        }
        memmove(ol, ol + 1, sizeof *ol * (size_t)(F->nlines - open_line - 1));
        F->nlines--;
    }
}

/* A block of one line that goes straight on to stop: reached from two
 * places, it is written at each */
static int small_block(LFn *F, int b, int stop)
{
    LBlock *bl = &F->b[b];
    int i, n = 0, next;

    if (bl->term != T_FALL && bl->term != T_JMP)
        return 0;
    next = bl->term == T_JMP ? bl->taken : bl->fall;
    if (next != stop)
        return 0;
    for (i = bl->start; i < bl->end; i++)
        if (!F->skip[i] && !F->in[i].has_target)
            n++;
    return n <= 1;
}

/* After a decimal compare, jb, jbe and je are true when a value is not a
 * number, and JP10 has them only inside jp { }: gcc's jump skips the block
 * then too, so the jp { } around it does the same */
static int needs_jp(LFn *F, int setter, const char *w)
{
    char bm[24];

    if (setter < 0)
        return 0;
    base_mn(&F->in[setter], bm);
    if (strncmp(bm, "ucomis", 6) != 0 && strncmp(bm, "comis", 5) != 0)
        return 0;
    return !strcmp(w, "jb") || !strcmp(w, "jbe") || !strcmp(w, "je") || !strcmp(w, "jz");
}

static void open_jp(LFn *F, int indent, int jump_insn)
{
    LLine *l = add_line(F, indent, L_OPEN, "jp {");

    line_insn(l, jump_insn);
    add_note(l, "only when both are numbers: skip this if one is not,");
}

static void emit_seq(LFn *F, LCtx *c, int b, int stop, int indent)
{
    int first = seq_first;

    seq_first = 0;
    while ((b != stop || first) && b != EXIT_BLOCK && b >= 0) {
        int what, which;
        LBlock *bl;
        int i;

        if (!first && control_target(F, c, b, &what, &which)) {
            LLine *l = add_line(F, indent, what == 1 ? L_CONTINUE : L_BREAK,
                                loop_word(F, c, what, which));

            (void)l;
            return;
        }
        if (F->b[b].retchain && !F->b[b].done) {
            emit_retchain(F, b, indent);
            return;
        }
        if (F->b[b].retchain) {
            emit_retchain(F, b, indent);
            return;
        }
        if (!first) {
            int L;

            for (L = 0; L < F->nloops; L++)
                if (F->loops[L].header == b && (c->loop != L || c->depth == 0
                                                || c->open[c->depth - 1] != L)) {
                    int k, open = 0;

                    for (k = 0; k < c->depth; k++)
                        if (c->open[k] == L)
                            open = 1;
                    if (!open)
                        break;
                }
            if (L < F->nloops) {
                emit_loop(F, c, L, indent);
                b = F->loops[L].follow;
                if (b < 0)
                    return;
                continue;
            }
        }
        first = 0;
        if (F->b[b].done && !small_block(F, b, stop))
            refuse(F->b[b].start, "gcc's code reaches the same place in two ways JP10 cannot "
                   "write without a label");
        F->b[b].done = 1;
        bl = &F->b[b];
        for (i = bl->start; i < bl->end; i++)
            emit_insn(F, indent, i);
        if (bl->term == T_RET)
            return;
        if (bl->term == T_FALL || bl->term == T_JMP) {
            b = bl->term == T_JMP ? bl->taken : bl->fall;
            continue;
        }
        /* a conditional jump */
        {
            CInsn *ji = &F->in[bl->end - 1];
            const char *J = jp10_jump(F, bl->end - 1, ji->mn);
            const char *nJ = opposite(J);
            int T = bl->taken, Fa = bl->fall, j;
            int tw, tk, fw, fk;
            int tctl = control_target(F, c, T, &tw, &tk) && T != stop;
            int fctl = control_target(F, c, Fa, &fw, &fk) && Fa != stop;
            int setter = gcc_setter;

            flags_read(F, bl->end - 1);
            if (tctl) {
                char *w = loop_word(F, c, tw, tk);
                LLine *l;

                if (needs_jp(F, setter, J)) {
                    l = add_line(F, indent, tw == 1 ? L_STMT : L_STMT, fmt("jp %s", w));
                    line_insn(l, bl->end - 1);
                    add_note(l, "when a value is not a number, as gcc's %s does", J);
                }
                l = add_line(F, indent, tw == 1 ? L_JCONT : L_JBREAK, fmt("%s %s", J, w));

                snprintf(l->jump, sizeof l->jump, "%s", J);
                line_insn(l, bl->end - 1);
                if (fctl) {
                    char *w2 = loop_word(F, c, fw, fk);

                    add_line(F, indent, fw == 1 ? L_CONTINUE : L_BREAK, w2);
                    return;
                }
                b = Fa;
                continue;
            }
            if (fctl) {
                char *w = loop_word(F, c, fw, fk);
                LLine *l;

                if (needs_jp(F, setter, nJ)) {
                    l = add_line(F, indent, L_STMT, fmt("jp %s", w));
                    line_insn(l, bl->end - 1);
                    add_note(l, "when a value is not a number, which gcc's %s does not take", J);
                }
                l = add_line(F, indent, fw == 1 ? L_JCONT : L_JBREAK, fmt("%s %s", nJ, w));

                snprintf(l->jump, sizeof l->jump, "%s", nJ);
                line_insn(l, bl->end - 1);
                add_note(l, "gcc: %s %s", J, fw == 1 && fk == c->depth - 1 ? "on" : "back");
                if (fw == 2)
                    strcpy(l->note + strlen(l->note) - 4, "back");
                b = T;
                continue;
            }
            if ((F->b[T].retchain && T != stop) || (F->b[Fa].retchain && Fa != stop)) {
                if (needs_jp(F, setter, J) || needs_jp(F, setter, nJ))
                    refuse(bl->end - 1, "gcc: %s after a decimal compare, to a return: "
                           "jp10 learn does not write this yet", ji->text);
            }
            if (F->b[T].retchain && T != stop) {
                /* gcc jumps to a ret: here, the ret is written where the jump is */
                int open = F->nlines;
                LLine *ol = add_line(F, indent, L_OPEN, fmt("%s {", nJ));
                char *words = jump_words(F, setter, nJ);

                line_insn(ol, bl->end - 1);
                if (words != NULL)
                    add_note(ol, "%s", words);
                add_note(ol, "gcc: %s to it", J);
                emit_retchain(F, T, indent + 1);
                add_line(F, indent, L_CLOSE, "}");
                try_if(F, open, nJ, setter, 1);
                gcc_setter = setter;
                jp10_setter = setter;
                b = Fa;
                continue;
            }
            if (F->b[Fa].retchain && Fa != stop) {
                int open = F->nlines;
                LLine *ol = add_line(F, indent, L_OPEN, fmt("%s {", J));
                char *words = jump_words(F, setter, J);

                line_insn(ol, bl->end - 1);
                if (words != NULL)
                    add_note(ol, "%s", words);
                emit_retchain(F, Fa, indent + 1);
                add_line(F, indent, L_CLOSE, "}");
                try_if(F, open, J, setter, 0);
                gcc_setter = setter;
                jp10_setter = setter;
                b = T;
                continue;
            }
            j = ipdom(F, c, b);
            {
                int open = F->nlines;
                LLine *ol;

                if (T == j) {
                    char *words = jump_words(F, setter, J);
                    int jp = needs_jp(F, setter, J);

                    if (jp)
                        open_jp(F, indent++, bl->end - 1);
                    ol = add_line(F, indent, L_OPEN, fmt("%s {", J));
                    line_insn(ol, bl->end - 1);
                    if (jp)
                        add_note(ol, "  which gcc's %s skips too%s%s", J, words ? "; " : "",
                                 words ? words : "");
                    else if (words != NULL)
                        add_note(ol, "%s", words);
                    emit_seq(F, c, Fa, j, indent + 1);
                    add_line(F, indent, L_CLOSE, "}");
                    if (jp)
                        add_line(F, --indent, L_CLOSE, "}");
                    else
                        try_if(F, open, J, setter, 0);
                } else if (Fa == j) {
                    char *words = jump_words(F, setter, nJ);
                    int jp = needs_jp(F, setter, nJ);

                    if (jp)
                        open_jp(F, indent++, bl->end - 1);
                    ol = add_line(F, indent, L_OPEN, fmt("%s {", nJ));
                    line_insn(ol, bl->end - 1);
                    if (jp)
                        add_note(ol, "  which gcc's %s does not run either%s%s", J,
                                 words ? "; " : "", words ? words : "");
                    else if (words != NULL)
                        add_note(ol, "%s", words);
                    add_note(ol, "gcc: %s to it", J);
                    emit_seq(F, c, T, j, indent + 1);
                    add_line(F, indent, L_CLOSE, "}");
                    if (jp)
                        add_line(F, --indent, L_CLOSE, "}");
                    else
                        try_if(F, open, nJ, setter, 1);
                } else if (F->b[T].start < F->b[Fa].start) {
                    /* the block gcc jumps to comes first, as it does in gcc's code */
                    char *words = jump_words(F, setter, nJ);

                    if (needs_jp(F, setter, nJ))
                        refuse(bl->end - 1, "gcc: %s after a decimal compare, with an else: "
                               "jp10 learn does not write this yet", ji->text);
                    ol = add_line(F, indent, L_OPEN, fmt("%s {", nJ));
                    line_insn(ol, bl->end - 1);
                    if (words != NULL)
                        add_note(ol, "%s", words);
                    add_note(ol, "gcc: %s to it", J);
                    emit_seq(F, c, T, j, indent + 1);
                    add_line(F, indent, L_ELSE, "} else {");
                    gcc_setter = jp10_setter = setter;
                    emit_seq(F, c, Fa, j, indent + 1);
                    add_line(F, indent, L_CLOSE, "}");
                    try_if(F, open, nJ, setter, 1);
                } else {
                    if (needs_jp(F, setter, J))
                        refuse(bl->end - 1, "gcc: %s after a decimal compare, with an else: "
                               "jp10 learn does not write this yet", ji->text);
                    char *words = jump_words(F, setter, J);

                    ol = add_line(F, indent, L_OPEN, fmt("%s {", J));
                    line_insn(ol, bl->end - 1);
                    if (words != NULL)
                        add_note(ol, "%s", words);
                    emit_seq(F, c, Fa, j, indent + 1);
                    add_line(F, indent, L_ELSE, "} else {");
                    gcc_setter = jp10_setter = setter;
                    emit_seq(F, c, T, j, indent + 1);
                    add_line(F, indent, L_CLOSE, "}");
                    try_if(F, open, J, setter, 0);
                }
                /* where the two ways meet, the flags are not known */
                gcc_setter = jp10_setter = -1;
                b = j;
            }
        }
    }
}

/* ------------------------------------------------------------------ */
/* The instructions, one at a time                                    */
/* ------------------------------------------------------------------ */

/* Is web w read anywhere but at instruction i? */
static int read_elsewhere(LFn *F, LWeb *w, int i)
{
    int j, r;

    for (j = 0; j < F->ninsns; j++) {
        unsigned u, d, c, t;

        if (j == i || F->skip[j] == 2)
            continue;
        /* cqto reads rax for the division after it, which counts as that division */
        if ((is_mn(&F->in[j], "cqto") || is_mn(&F->in[j], "cltd")) && j + 1 == i)
            continue;
        effects(F, j, &u, &d, &c, &t);
        for (r = 0; r < NR; r++)
            if ((u & bit(r)) && F->at[j][r] >= 0 && web_def(F, F->at[j][r]) == w)
                return 1;
    }
    return 0;
}

/* The prologue and the epilogue: pushq/popq of the registers C keeps, and
 * subq/addq $8, %rsp to line up the stack */
static void prologue(LFn *F)
{
    int i;

    F->skip = xmalloc(sizeof(int) * (size_t)F->ninsns);
    F->fold = xmalloc(sizeof(char *) * (size_t)F->ninsns);
    for (i = 0; i < F->ninsns; i++) {
        F->skip[i] = is_nop(&F->in[i]) ? 2 : 0;
        F->fold[i] = NULL;
    }
    for (i = 0; i < F->ninsns && is_mn(&F->in[i], "push"); i++) {
        COp *o = &F->in[i].op[0];

        if (o->kind != O_REG || !callee_saved(o->reg))
            refuse(i, "a push of something other than a register C keeps");
        F->pushed[F->npushed++] = o->reg;
        F->skip[i] = 2;
    }
    if (i < F->ninsns && (is_mn(&F->in[i], "sub") || is_mn(&F->in[i], "subq"))
        && F->in[i].op[1].kind == O_REG && F->in[i].op[1].reg == RSP) {
        if (F->in[i].op[0].kind != O_IMM || F->in[i].op[0].imm != 8)
            refuse(i, "room on the stack for variables (jp10 learn does not write them yet)");
        F->align = 1;
        F->skip[i] = 2;
    }
    for (i = 0; i < F->ninsns; i++) {
        CInsn *in = &F->in[i];

        if (F->skip[i])
            continue;
        if (is_mn(in, "pop")) {
            if (in->op[0].kind != O_REG || !callee_saved(in->op[0].reg))
                refuse(i, "a pop of something other than a register C keeps");
            F->skip[i] = 2;
        } else if ((is_mn(in, "add") || is_mn(in, "addq")) && in->op[1].kind == O_REG
                   && in->op[1].reg == RSP) {
            if (!F->align || in->op[0].kind != O_IMM || in->op[0].imm != 8)
                refuse(i, "a change of the stack JP10 does itself");
            F->skip[i] = 2;
        } else if (is_mn(in, "push")) {
            refuse(i, "a push in the middle of the function");
        } else {
            int k;

            for (k = 0; k < in->nops; k++)
                if ((in->op[k].kind == O_REG && in->op[k].reg == RSP)
                    || (in->op[k].kind == O_MEM && (in->op[k].base == RSP || in->op[k].index == RSP)))
                    refuse(i, "a variable on the stack (jp10 learn does not write them yet)");
        }
    }
}

/* Mark what folds into another line: the arguments of a call, its result,
 * the value a ret gives, the steps of a division */
static void folds(LFn *F)
{
    int i, k;

    for (i = 0; i < F->ninsns; i++) {
        CInsn *in = &F->in[i];

        if (is_mn(in, "call")) {
            CallInfo *ci = call_info(F, i);
            int j;

            /* the moves into the argument registers just before */
            for (j = i - 1; j >= 0 && F->block_of[j] == F->block_of[i]; j--) {
                CInsn *m = &F->in[j];
                char bm[24];
                int isarg = 0;

                if (F->skip[j])
                    continue;
                base_mn(m, bm);
                if ((strcmp(bm, "mov") != 0 && !is_mn(m, "movapd") && !is_mn(m, "movsd"))
                    || m->nops != 2 || m->op[1].kind != O_REG)
                    break;
                for (k = 0; ci != NULL && k < ci->nargs; k++)
                    if (m->op[1].reg == ci->reg[k])
                        isarg = 1;
                if (ci != NULL && j == ci->al)
                    isarg = 1;
                if (!isarg || F->dfn[j][m->op[1].reg] < 0)
                    break;
                if (read_elsewhere(F, web_out(F, j, m->op[1].reg), i))
                    break;
                F->skip[j] = 1;
            }
            /* its result moved to where it is kept */
            if (i + 1 < F->ninsns && F->dfn[i][RAX] >= 0) {
                CInsn *m = &F->in[i + 1];
                char bm[24];

                base_mn(m, bm);
                if (!F->skip[i + 1] && strcmp(bm, "mov") == 0 && m->nops == 2
                    && m->op[0].kind == O_REG && m->op[0].reg == RAX && m->op[1].kind == O_REG
                    && m->op[1].reg != RAX && m->op[0].bits == 64
                    && !read_elsewhere(F, web_out(F, i, RAX), i + 1))
                    F->skip[i + 1] = 3;     /* the call writes there itself */
            }
        }
        if ((starts(in, "mul") || starts(in, "imul")) && in->nops == 1 && in->op[0].kind == O_REG
            && in->op[0].reg < NG) {
            LWeb *mw = web_use(F, i, in->op[0].reg);
            int j;

            for (j = i - 1; j >= 0 && F->block_of[j] == F->block_of[i]; j--) {
                CInsn *m = &F->in[j];

                if ((starts(m, "movabs") || starts(m, "mov")) && m->nops == 2
                    && m->op[0].kind == O_IMM && m->op[1].kind == O_REG
                    && m->op[1].reg == in->op[0].reg && F->dfn[j][m->op[1].reg] >= 0
                    && web_out(F, j, m->op[1].reg) == mw && !read_elsewhere(F, mw, i)) {
                    F->skip[j] = 5;         /* an argument of the call to wide */
                    break;
                }
            }
            /* and the other number, moved into rax just before */
            for (j = i - 1; j >= 0 && F->block_of[j] == F->block_of[i] && F->skip[j] == 5; j--)
                ;
            if (j >= 0 && F->block_of[j] == F->block_of[i] && !F->skip[j]) {
                CInsn *m = &F->in[j];
                char bm[24];

                base_mn(m, bm);
                if (strcmp(bm, "mov") == 0 && m->nops == 2 && m->op[0].kind == O_REG
                    && m->op[0].reg < NG && m->op[0].bits == 64 && m->op[1].kind == O_REG
                    && m->op[1].reg == RAX && F->at[i][RAX] >= 0 && in->op[0].reg != RAX
                    && web_out(F, j, RAX) == web_use(F, i, RAX)
                    && !read_elsewhere(F, web_out(F, j, RAX), i))
                    F->skip[j] = 5;
            }
        }
        if (starts(in, "div") && in->nops == 1 && F->at[i][RDX] >= 0) {
            /* gcc's 0 in rdx before an unsigned division: JP10's div puts it there */
            LWeb *zw = web_use(F, i, RDX);
            int j;

            for (j = i - 1; j >= 0 && F->block_of[j] == F->block_of[i]; j--) {
                CInsn *m = &F->in[j];

                if (F->dfn[j][RDX] < 0)
                    continue;
                if (web_out(F, j, RDX) == zw && m->nops == 2 && m->op[1].kind == O_REG
                    && m->op[1].reg == RDX && !read_elsewhere(F, zw, i)
                    && ((starts(m, "mov") && m->op[0].kind == O_IMM && m->op[0].imm == 0)
                        || (starts(m, "xor") && m->op[0].kind == O_REG && m->op[0].reg == RDX)))
                    F->skip[j] = 1;
                break;
            }
        }
        if (is_mn(in, "cqto") || is_mn(in, "cltd")) {
            /* a step of the division after it */
            if (i + 1 >= F->ninsns || !(starts(&F->in[i + 1], "idiv")))
                refuse(i, "gcc: %s with no division after it", in->text);
            F->skip[i] = 1;
        }
    }
}

static void emit_call(LFn *F, int indent, int i)
{
    CInsn *in = &F->in[i];
    CallInfo *ci = call_info(F, i);
    LBuf args = { 0 };
    int k, j, rr;
    LLine *l;
    char *code;
    const char *name;

    if (ci == NULL)
        refuse(i, "a call to %s, which is neither in this file nor declared by use cstd or use "
               "cmath", in->callee != NULL ? in->callee : "a pointer");
    name = ci->g != NULL ? ci->g->c->name : ci->cd->name;
    for (k = 0; k < ci->nargs; k++) {
        int r = ci->reg[k], found = -1;

        /* a folded move gives the argument; else the value in the register.
           Only back to the call before, or to a line that writes r: a move
           folded into an earlier call is that call's */
        for (j = i - 1; j >= 0 && F->block_of[j] == F->block_of[i] && !is_mn(&F->in[j], "call");
             j--) {
            if (F->skip[j] == 1 && F->in[j].nops == 2 && F->in[j].op[1].kind == O_REG
                && F->in[j].op[1].reg == r) {
                found = j;
                break;
            }
            if (F->dfn[j][r] >= 0)
                break;
        }
        if (found >= 0) {
            char *st = NULL;
            const char *pt = ci->type[k][0] ? ci->type[k] : NULL;
            char *a = operand(F, found, &F->in[found].op[0], pt, &st);

            bput(&args, "%s%s", k ? ", " : "", as_type(a, st, pt));
        } else {
            LWeb *aw = web_use(F, i, r);

            bput(&args, "%s%s", k ? ", " : "",
                 as_type(xstrdup(aw->name), aw->type, ci->type[k][0] ? ci->type[k] : NULL));
        }
    }
    rr = ci->result_reg;
    if (rr != REG_NONE && F->dfn[i][rr] >= 0 && web_out(F, i, rr)->used) {
        LWeb *to = i + 1 < F->ninsns && F->skip[i + 1] == 3
                       ? web_out(F, i + 1, F->in[i + 1].op[1].reg) : web_out(F, i, rr);

        code = fmt("%s(%s)", name, args.s != NULL ? args.s : "");
        if (to->is_ptr)
            code = as_type(code, ci->result_type, to->type);
        code = fmt("mov %s, %s", code, to->name);
    } else {
        code = fmt("call %s(%s)", name, args.s != NULL ? args.s : "");
    }
    l = stmt(F, indent, i, code);
    for (j = i - 1; j >= 0 && F->block_of[j] == F->block_of[i] && !is_mn(&F->in[j], "call"); j--)
        if (F->skip[j] == 1)
            line_insn(l, j);
    if (i + 1 < F->ninsns && F->skip[i + 1] == 3)
        line_insn(l, i + 1);
    if (ci->al >= 0)
        add_note(l, "gcc: %s, the count of decimal arguments, which JP10 puts in al itself",
                 F->in[ci->al].text);
    if (ci->g != NULL) {
        /* the callee's name for later: its changes join ours */
        F->callees = grow_one(F->callees, (size_t)F->ncallees, sizeof(char *));
        F->callees[F->ncallees++] = ci->g->c->name;
    } else {
        F->uses_c |= strcmp(ci->cd->lib, "cstd") == 0 ? 1 : 2;
    }
    jp10_setter = gcc_setter = -1;
}

/* the divisor gcc's multiply stands for, or 0 */
static long long magic_divisor(unsigned long long m, int shift, int is_signed)
{
    long double two = 1.0L;
    long long d;
    int k;

    for (k = 0; k < 64 + shift; k++)
        two *= 2.0L;
    d = (long long)(two / (long double)m + 0.5L);
    if (d < 2)
        return 0;
    /* check: m is 2^(64+shift) / d, rounded up */
    {
        long double back = two / (long double)d;
        unsigned long long mm = (unsigned long long)back + 1;

        if (mm != m && mm - 1 != m)
            return 0;
    }
    (void)is_signed;
    return d;
}

/* gcc's one-operand mul and imul leave the top half of the product in rdx:
 * a call to lib/wide.j10.  gcc's instruction destroys rax and rdx only, so
 * what the call destroys beside them is preserved where it is read later. */
static void emit_mul128(LFn *F, int indent, int i)
{
    static const int lost[4] = { RCX, RSI, RDI, R8 };
    CInsn *in = &F->in[i];
    COp *o = &in->op[0];
    char bm[24], *a = NULL, *b = NULL, *code;
    const char *type;
    LBuf keep = { 0 };
    LLine *l;
    int sg, k, j, in2 = indent, folded = 0;
    LWeb *hi, *lo;

    base_mn(in, bm);
    sg = strcmp(bm, "imul") == 0;
    type = sg ? "i64" : "u64";
    if (o->kind != O_REG)
        refuse(i, "gcc: %s from memory", in->text);
    if (o->bits != 64)
        refuse(i, "gcc: %s, the top half of a multiply of %d bits; jp10 learn writes one of 64 "
               "bits only", in->text, o->bits);
    hi = web_out(F, i, RDX);
    lo = web_out(F, i, RAX);
    if (lo->used && read_elsewhere(F, lo, -1))
        refuse(i, "gcc: %s, whose low half is used too", in->text);
    if (!hi->is_ptr && hi->bits != 0 && hi->bits < 64)
        refuse(i, "gcc: %s leaves a top half of 64 bits, and only the low %d are used: C cuts a "
               "value to a smaller type without a word here.  JP10 does that only through fit, "
               "so this is refused (docs/history.md, jp10 learn, decision 1)", in->text, hi->bits);
    if (strcmp(F->file->base, "wide") == 0)
        refuse(i, "gcc: %s is a call to JP10's library wide here, and the library made from "
               "wide.c would have the same name.  Give the C file another name", in->text);
    for (k = 0; k < 2; k++)
        if (find_fn(wide_names[k]) != NULL)
            refuse(i, "gcc: %s is a call to JP10's library wide here, which has a function "
                   "%s, and so has the C.  Give the C's another name", in->text, wide_names[k]);
    for (j = i - 1; j >= 0 && F->block_of[j] == F->block_of[i] && F->skip[j] == 5; j--)
        ;
    /* the two numbers: a move folded in here, or what is in the register */
    for (j++; j < i; j++) {
        COp *m = F->in[j].op;
        char *st = NULL, *t;

        folded |= m[0].kind == O_IMM;
        if (m[0].kind == O_IMM)
            t = sg && m[0].imm < 0 ? fmt("-0x%llX", 0ULL - (unsigned long long)m[0].imm)
                                   : fmt("0x%llX", (unsigned long long)m[0].imm);
        else {
            t = operand(F, j, &m[0], NULL, &st);    /* it sets st, for the next line */
            t = as_sign(t, st, type);
        }
        if (m[1].reg == RAX)
            a = t;
        else
            b = t;
    }
    if (a == NULL)
        a = as_sign(xstrdup(web_use(F, i, RAX)->name), web_use(F, i, RAX)->type, type);
    if (b == NULL)
        b = as_sign(xstrdup(web_use(F, i, o->reg)->name), web_use(F, i, o->reg)->type, type);
    for (k = 0; k < 4; k++)
        if (live_after(F, i, lost[k]))
            bput(&keep, "%s%s", keep.n ? ", " : "", reg_names[lost[k]]);
        else
            F->wide_changes |= bit(lost[k]);
    F->uses_wide = 1;
    if (keep.n) {
        add_line(F, indent, L_OPEN, fmt("preserve %s {", keep.s));
        in2++;
    }
    code = as_sign(fmt("%s(%s, %s)", wide_names[sg], a, b), type, hi->type);
    l = stmt(F, in2, i, fmt("mov %s, %s", code, hi->name));
    for (j = i - 1; j >= 0 && F->block_of[j] == F->block_of[i] && F->skip[j] == 5; j--)
        line_insn(l, j);
    add_note(l, "gcc: %s%s: the top half of a 128-bit multiply", folded ? "movabsq, " : "", in->text);
    if (keep.n)
        add_line(F, indent, L_CLOSE, "}");
    /* what it divides by: movabs M into the register, then a shift of rdx */
    {
        int j, mreg = o->reg, shift = -1, sh_at = -1;
        unsigned long long m = 0;
        int have = 0;
        int factor_seen = 0, rax_seen = 0;  /* the last write before the multiply was met */
        char *x = NULL;

        for (j = i - 1; j >= 0 && F->block_of[j] == F->block_of[i]; j--) {
            CInsn *p = &F->in[j];

            if ((starts(p, "movabs") || starts(p, "mov")) && p->nops == 2
                && p->op[1].kind == O_REG && p->op[1].reg == mreg && p->op[0].kind == O_IMM
                && !factor_seen) {
                m = (unsigned long long)p->op[0].imm;
                have = 1;
            }
            if (starts(p, "mov") && p->nops == 2 && p->op[1].kind == O_REG && p->op[1].reg == RAX
                && p->op[0].kind == O_REG && !rax_seen)
                x = xstrdup(web_use(F, j, p->op[0].reg)->name);
            factor_seen |= F->dfn[j][mreg] >= 0;
            rax_seen |= F->dfn[j][RAX] >= 0;
        }
        if (i + 1 < F->ninsns) {
            CInsn *n = &F->in[i + 1];
            char nb[24];

            base_mn(n, nb);
            if ((strcmp(nb, "shr") == 0 || strcmp(nb, "sar") == 0) && n->nops == 2
                && n->op[1].kind == O_REG && n->op[1].reg == RDX && n->op[0].kind == O_IMM) {
                shift = (int)n->op[0].imm;
                sh_at = i + 1;
            } else if ((strcmp(nb, "shr") == 0 || strcmp(nb, "sar") == 0) && n->nops == 1
                       && n->op[0].kind == O_REG && n->op[0].reg == RDX) {
                shift = 1;
                sh_at = i + 1;
            }
        }
        if (have && shift >= 0 && x != NULL) {
            long long d = magic_divisor(m, shift, sg);

            if (d != 0) {
                LLine *k = add_line(F, indent, L_STMT, "");

                (void)sh_at;
                add_note(k, "the top half of %s times 0x%llX, shifted right %d: %s / %lld%s",
                         x, m, shift, x, d, sg ? " plus 1 when it is negative" : "");
                k = add_line(F, indent, L_STMT, "");
                add_note(k, "as gcc does it, without dividing.  Written by hand: %s %lld, %s -> q.",
                         sg ? "idiv" : "div", d, x);
                k = add_line(F, indent, L_STMT, "");
                add_note(k, "gcc's one instruction is faster than %s, which is the one to use "
                         "unless you have measured.", sg ? "idiv" : "div");
            }
        }
    }
    jp10_setter = gcc_setter = -1;
}

/* lea for arithmetic: JP10 refuses it on numbers, so mov, shl and add */
static void emit_lea_number(LFn *F, int indent, int i)
{
    CInsn *in = &F->in[i];
    COp *a = &in->op[0], *d = &in->op[1];
    LWeb *out = web_out(F, i, d->reg);
    char *dn = out->name;
    int bits = d->bits, sc = a->scale, shift = sc == 1 ? 0 : sc == 2 ? 1 : sc == 4 ? 2 : 3;
    const char *base = a->base >= 0 ? as_sign(xstrdup(web_use(F, i, a->base)->name),
                                              web_use(F, i, a->base)->type, out->type) : NULL;
    const char *idx = a->index >= 0 ? as_sign(xstrdup(web_use(F, i, a->index)->name),
                                              web_use(F, i, a->index)->type, out->type) : NULL;
    /* the register lea writes, read as the base or the index: written in
     * place.  The name may change (rdx in as v4, out as x1), and then a mov
     * gives the register its new name first, as reading the old one after
     * it would read what the new one destroyed. */
    int rbase = a->base == d->reg, ridx = a->index == d->reg;
    int dbase = rbase && web_use(F, i, d->reg) == out;
    int didx = ridx && web_use(F, i, d->reg) == out;
    int first = -1;             /* its line's number: a line's place changes as more come */
    char *disp = a->disp != 0 ? num_text(a->disp < 0 ? -a->disp : a->disp, bits, 1) : NULL;
    const char *dop = a->disp < 0 ? "sub" : "add";

    if (out->bits > bits && !out->is_ptr)
        refuse(i, "gcc: %s adds at %d bits, and the sum is read as %d bits: JP10's steps on "
               "the %d-bit value would keep the carry that C's %d-bit sum loses, and jp10 learn "
               "does not write a %d-bit step first yet", in->text, bits, out->bits, out->bits,
               bits, bits);
#define S(code) do { stmt(F, indent, i, code); if (first < 0) first = F->nlines - 1; } while (0)
    if (idx == NULL) {
        if (!dbase)
            S(fmt("mov %s, %s", base, dn));
        if (disp != NULL)
            S(fmt("%s %s, %s", dop, disp, dn));
    } else if (base != NULL && a->base == a->index) {
        /* x * (scale + 1) */
        if (rbase) {
            if (!dbase)
                S(fmt("mov %s, %s", base, dn));
            S(fmt("imul %d, %s", sc + 1, dn));
        } else {
            S(fmt("mov %s, %s", base, dn));
            if (shift > 0)
                S(fmt("shl %d, %s", shift, dn));
            S(fmt("add %s, %s", base, dn));
        }
        if (disp != NULL)
            S(fmt("%s %s, %s", dop, disp, dn));
    } else {
        if (rbase) {
            if (shift != 0)
                refuse(i, "gcc: %s needs a second place to work in", in->text);
            if (!dbase)
                S(fmt("mov %s, %s", base, dn));
            S(fmt("add %s, %s", idx, dn));
        } else {
            if (!didx)
                S(fmt("mov %s, %s", idx, dn));
            if (shift > 0)
                S(fmt("shl %d, %s", shift, dn));
            if (base != NULL)
                S(fmt("add %s, %s", base, dn));
        }
        if (disp != NULL)
            S(fmt("%s %s, %s", dop, disp, dn));
    }
#undef S
    if (first < 0) {
        stmt(F, indent, i, fmt("mov %s, %s", base, dn));
        first = F->nlines - 1;
    }
    add_note(&F->lines[first], "gcc: %s", in->text);
    /* these change the flags, which lea leaves alone */
    jp10_setter = -2;
}

/* The width a widening move reads: movzbl 8, movslq 32; 0 for others */
static int ext_src_bits(const CInsn *in)
{
    char c;

    if (!(starts(in, "movz") || starts(in, "movs")) || strlen(in->mn) != 6)
        return 0;
    c = in->mn[4];
    return c == 'b' ? 8 : c == 'w' ? 16 : c == 'l' ? 32 : 0;
}

/* C's cast between signed and unsigned of one size: gcc writes nothing, as
 * the bits are the same; JP10 says it with as.  So is a decimal's bits in a
 * whole-number register (gcc's movq %xmm1, %r14 keeps it across a call). */
static int sign_cast(const char *st, const char *want)
{
    return st != NULL && want != NULL && (st[0] == 'i' || st[0] == 'u' || st[0] == 'f')
           && (want[0] == 'i' || want[0] == 'u' || want[0] == 'f') && st[0] != want[0]
           && st[1] >= '0' && st[1] <= '9' && want[1] >= '0' && want[1] <= '9'
           && type_bits(st) == type_bits(want);
}

static char *as_sign(char *src, const char *st, const char *want)
{
    return sign_cast(st, want) ? fmt("%s as %s", src, want) : src;
}

/* The same, and a pointer as another kind of pointer: C's cast, or no word at
 * all to and from void *, which is *u8 here.  Never from reads to one that may
 * be written through: jp10's own check refuses that. */
static char *as_type(char *src, const char *st, const char *want)
{
    int sr, wr;

    if (st == NULL || want == NULL)
        return src;
    sr = strncmp(st, "reads ", 6) == 0;
    wr = strncmp(want, "reads ", 6) == 0;
    if (st[sr ? 6 : 0] == '*' && want[wr ? 6 : 0] == '*' && (wr || !sr)
        && strcmp(st + (sr ? 6 : 0), want + (wr ? 6 : 0)) != 0)
        return fmt("%s as %s", src, want);
    return as_sign(src, st, want);
}

/* src, read the way gcc's move widens it: movs fills with the sign, movz
 * and a 32-bit movl with zeros.  JP10 widens by the type, so a value of
 * the other kind is read "as" the kind that widens the same way. */
static char *widen_as(const CInsn *in, char *src, const char *st, int out_bits)
{
    int sb;

    if (st == NULL || st[0] == '*' || strncmp(st, "reads", 5) == 0)
        return src;
    sb = type_bits(st);
    if (sb >= out_bits)
        return src;
    if (starts(in, "movs") && st[0] != 'i')
        return fmt("%s as i%d", src, sb);
    if ((starts(in, "movz") || (starts(in, "mov") && !starts(in, "movs") && sb == 32))
        && st[0] == 'i')
        return fmt("%s as u%d", src, sb);
    return src;
}

/* A second name in a register, for a step JP10 needs and gcc does not
 * write: a signed value widened into an unsigned type goes through a signed
 * one of the wider size, as JP10 widens by the type it moves into. */
static char *extra_name(LFn *F, int reg, const char *type, int at, char *comment)
{
    LWeb w;
    int k;

    memset(&w, 0, sizeof w);
    w.name = "wide";
    for (k = 2; name_taken(F, w.name, NULL); k++)
        w.name = fmt("wide%d", k);
    w.reg = reg;
    w.type = xstrdup(type);
    w.bits = type_bits(type);
    w.sign = type[0] == 'i';
    w.used = 1;
    w.first = at;
    w.root = -1;
    w.tclass = F->nwebs;
    w.comment = comment;
    F->webs = grow_one(F->webs, (size_t)F->nwebs, sizeof w);
    F->webs[F->nwebs++] = w;
    return xstrdup(w.name);
}

/* An instruction that reads and writes one register, where the value it
 * writes has another name than the one it reads: the JP10 copies first. */
static void takeover(LFn *F, int indent, int i, int reg)
{
    LWeb *a = web_use(F, i, reg), *b = web_out(F, i, reg);
    LLine *l;

    if (a == b)
        return;
    l = stmt(F, indent, i, fmt("mov %s, %s", as_sign(xstrdup(a->name), a->type, b->type),
                               b->name));
    add_note(l, "gcc: none; %s takes over %s's register", b->name, a->name);
}

/* The instructions on decimals; 0 if i is not one */
static int emit_decimal(LFn *F, int indent, int i)
{
    CInsn *in = &F->in[i];
    int n = in->nops;
    COp *s = n > 0 ? &in->op[0] : NULL, *d = n > 0 ? &in->op[n - 1] : NULL;
    LLine *l;

    if (n != 2)
        return 0;
    if ((is_mn(in, "pxor") || is_mn(in, "xorpd") || is_mn(in, "xorps")) && s->kind == O_REG
        && d->kind == O_REG && s->reg == d->reg && IS_XMM(d->reg)) {
        LWeb *out = web_out(F, i, d->reg);

        if (!out->used)
            return 1;                   /* only breaks a wait: said where it is written */
        l = stmt(F, indent, i, fmt("mov %s, %s", strcmp(out->type, "f32") == 0 ? "0.0" : "0.0",
                                   out->name));
        add_note(l, "gcc: %s", in->text);
        return 1;
    }
    if (strncmp(in->mn, "cvtsi2s", 7) == 0 && d->kind == O_REG) {
        LWeb *out = web_out(F, i, d->reg);
        char *st = NULL, *src;
        char m = in->mn[strlen(in->mn) - 1];
        int sb = m == 'l' ? 32 : m == 'q' ? 64 : 0;

        if (s->kind == O_MEM)
            src = place(F, i, s, sb, &st);
        else
            src = operand(F, i, s, NULL, &st);
        if (sb == 0 && s->kind == O_REG)
            sb = s->bits;
        if (st != NULL && type_bits(st) != sb)
            refuse(i, "gcc: %s reads %d bits of %s, a value of %d", in->text, sb, src,
                   type_bits(st));
        if (st != NULL && st[0] == 'u' && sb == 64)
            refuse(i, "gcc: %s on a u64, which cvtsi2sd reads as signed", in->text);
        if (st != NULL && st[0] == 'u')
            src = fmt("%s as i%d", src, sb);
        l = stmt(F, indent, i, fmt("cvtsi2s%c %s, %s", out->type[1] == '6' ? 'd' : 's', src,
                                   out->name));
        if (i > 0 && (is_mn(&F->in[i - 1], "pxor") || is_mn(&F->in[i - 1], "xorps"))
            && F->in[i - 1].op[1].kind == O_REG && F->in[i - 1].op[1].reg == d->reg
            && F->block_of[i - 1] == F->block_of[i] && F->dfn[i - 1][d->reg] >= 0
            && !web_out(F, i - 1, d->reg)->used) {
            line_insn(l, i - 1);
            add_note(l, "gcc: %s first", F->in[i - 1].text);
        }
        return 1;
    }
    if (is_sse_arith(in->mn) || is_mn(in, "sqrtsd") || is_mn(in, "sqrtss")) {
        LWeb *out;
        char *src;

        if (d->kind != O_REG)
            refuse(i, "gcc: %s into memory", in->text);
        out = web_out(F, i, d->reg);
        if (is_sse_arith(in->mn))
            takeover(F, indent, i, d->reg);
        if (s->kind == O_REG && s->reg == d->reg)
            src = xstrdup(out->name);       /* x * x: the copy JP10 just made */
        else
            src = operand(F, i, s, NULL, NULL);
        stmt(F, indent, i, fmt("%s %s, %s", in->mn, src, out->name));
        return 1;
    }
    if (is_mn(in, "movsd") || is_mn(in, "movss") || is_mn(in, "movapd") || is_mn(in, "movaps")) {
        if (d->kind == O_REG) {
            LWeb *out = web_out(F, i, d->reg);
            char *src;

            if (!out->used)
                return 1;
            if (s->kind == O_REG && web_use(F, i, s->reg) == out)
                return 1;
            src = operand(F, i, s, NULL, NULL);
            l = stmt(F, indent, i, fmt("mov %s, %s", src, out->name));
            if (is_mn(in, "movapd") || is_mn(in, "movaps"))
                add_note(l, "gcc: %s", in->text);
            return 1;
        }
        stmt(F, indent, i, fmt("mov %s, %s", operand(F, i, s, NULL, NULL),
                               place(F, i, d, 0, NULL)));
        return 1;
    }
    if ((strncmp(in->mn, "ucomis", 6) == 0 || strncmp(in->mn, "comis", 5) == 0)
        && d->kind == O_REG) {
        char *x = operand(F, i, s, NULL, NULL), *y = operand(F, i, d, NULL, NULL);
        const char *u = in->mn[0] == 'u' ? in->mn : fmt("u%s", in->mn);
        char *pn = place_note;

        place_note = NULL;
        l = stmt(F, indent, i, fmt("%s %s, %s", u, x, y));
        if (in->mn[0] == 'c')
            add_note(l, "gcc: %s, which sets the same flags", in->mn);
        if (pn != NULL)
            add_note(l, "%s", pn);
        gcc_setter = jp10_setter = i;
        return 1;
    }
    return 0;
}

static void emit_insn(LFn *F, int indent, int i)
{
    CInsn *in = &F->in[i];
    char bm[24];
    int n = in->nops;
    COp *s = n > 0 ? &in->op[0] : NULL, *d = n > 0 ? &in->op[n - 1] : NULL;
    LLine *l = NULL;

    if (F->skip[i] == 2 || F->skip[i] == 3 || F->skip[i] == 5 || F->skip[i] == 6)
        return;
    base_mn(in, bm);
    ninsn_lines = 0;
    if (F->skip[i] == 1) {
        /* folded into the line after it; a cqto keeps the flags */
        return;
    }
    if (emit_decimal(F, indent, i))
        return;
    if (in->has_target)
        return;                         /* the shape writes it */
    if (is_mn(in, "call")) {
        emit_call(F, indent, i);
        return;
    }
    if (is_mn(in, "ret")) {
        if (fn_returns_value(F->c)) {
            LWeb *rw;
            LLine *last = F->nlines > 0 ? &F->lines[F->nlines - 1] : NULL;
            int j = last != NULL && last->kind == L_STMT && last->ninsns == 1 ? last->insns[0] : -1;

            if (F->at[i][F->result_reg] < 0)
                refuse(i, "a ret with no value in %s", reg_names[F->result_reg]);
            rw = web_use(F, i, F->result_reg);
            /* gcc's pxor gave the result register a 0.0 that only this ret reads */
            if (j >= 0 && last->indent == indent && is_mn(&F->in[j], "pxor")
                && F->dfn[j][F->result_reg] >= 0 && web_out(F, j, F->result_reg) == rw
                && !read_elsewhere(F, rw, i)) {
                last->code = xstrdup("return 0.0");
                last->kind = L_RETURN;
                line_insn(last, i);
                return;
            }
            /* the line just written moved the value into rax, and only rets read it */
            if (j >= 0 && last->indent == indent && starts(&F->in[j], "mov") && F->in[j].nops == 2
                && F->in[j].op[1].kind == O_REG && F->in[j].op[1].reg == F->result_reg
                && F->dfn[j][F->result_reg] >= 0 && web_out(F, j, F->result_reg) == rw
                && (F->in[j].op[0].kind != O_REG || F->in[j].op[0].reg < NR)) {
                CInsn *m = &F->in[j];
                char *st = NULL;
                char *v;

                if (m->op[0].kind == O_MEM && ext_src_bits(m) != 0)
                    m->op[0].bits = ext_src_bits(m);
                v = operand(F, j, &m->op[0], F->result_type, &st);
                if (st != NULL && starts(m, "movs") && st[0] == 'i' && F->result_type[0] == 'u'
                    && type_bits(st) < type_bits(F->result_type)) {
                    /* C widens a signed value into an unsigned result: by its sign */
                    char *wn = extra_name(F, F->result_reg,
                                          fmt("i%d", type_bits(F->result_type)), j,
                                          fmt("%s, widened by its sign", v));

                    last->code = fmt("mov %s, %s", v, wn);
                    if (strstr(last->note, m->mn) == NULL)
                        add_note(last, "gcc: %s", m->mn);
                    l = stmt(F, indent, i, fmt("return %s as %s", wn, F->result_type));
                    add_note(l, "the same bits, as C's cast to %s reads them", F->result_type);
                    l->kind = L_RETURN;
                    return;
                }
                if (st != NULL && strcmp(st, F->result_type) != 0) {
                    if (type_bits(st) > type_bits(F->result_type))
                        refuse(j, "gcc: %s cuts %s to %d bits (C's silent cut: docs/history.md, jp10 "
                               "learn, decision 1)", m->text, v, type_bits(F->result_type));
                    v = widen_as(m, v, st, type_bits(F->result_type));
                    v = as_type(v, st, F->result_type);
                }
                if (v[0] == '"')
                    refuse(j, "the result is a text constant: a JP10 function returns numbers "
                           "and pointers, and a text's address needs a text section, which jp10 "
                           "learn does not write yet");
                last->code = fmt("return %s", v);
                last->kind = L_RETURN;
                line_insn(last, i);
                if ((starts(m, "movz") || starts(m, "movs")) && strstr(last->note, m->mn) == NULL)
                    add_note(last, "gcc: %s", m->mn);
                return;
            }
            if ((rw->type[0] == 'i' || rw->type[0] == 'u') && !rw->is_ptr
                && (F->result_type[0] == 'i' || F->result_type[0] == 'u')
                && type_bits(rw->type) > type_bits(F->result_type))
                refuse(i, "the function gives the low %d bits of %s, last written as %d bits: C "
                       "cuts a value to a smaller type without a word here.  JP10 reads a smaller "
                       "part of a register only through fit, so this is refused (docs/history.md, "
                       "jp10 learn, decision 1)", type_bits(F->result_type),
                       reg_names[F->result_reg], type_bits(rw->type));
            if (rw->type[0] != '\0' && strcmp(rw->type, F->result_type) != 0
                && (rw->type[0] == 'i' || rw->type[0] == 'u')
                && (F->result_type[0] == 'i' || F->result_type[0] == 'u')
                && type_bits(rw->type) == type_bits(F->result_type)) {
                /* C's cast between signed and unsigned of one size: the same bits */
                l = stmt(F, indent, i, fmt("return %s as %s", rw->name, F->result_type));
                add_note(l, "the same bits, read as C's cast to %s reads them", F->result_type);
            } else {
                l = stmt(F, indent, i, fmt("return %s", as_type(xstrdup(rw->name), rw->type,
                                                                F->result_type)));
            }
            l->kind = L_RETURN;
            return;
        }
        l = stmt(F, indent, i, "return");
        l->kind = L_RETURN;
        return;
    }
    if (starts(in, "set")) {
        const char *cond = in->mn + 3;
        char *jn = fmt("j%s", cond);
        const char *nj = opposite(jn);
        LWeb *w;
        char *words;

        if (d->kind != O_REG || nj == NULL)
            refuse(i, "gcc: %s", in->text);
        flags_read(F, i);
        w = web_out(F, i, d->reg);
        if (w->bits != 8)
            refuse(i, "gcc: %s writes one byte of a value that is read as %d bits", in->text,
                   w->bits);
        l = stmt(F, indent, i, fmt("mov 0, %s", w->name));
        add_note(l, "gcc: %s", in->text);
        {
            /* after a decimal compare, jb, jbe and je wait for a jp, as for
               jumps: not a number skips both, and gcc's set gives 0 then too */
            int dec = gcc_setter >= 0 && (starts(&F->in[gcc_setter], "ucomis")
                                          || starts(&F->in[gcc_setter], "comis"));
            int wrap = dec && (!strcmp(nj, "jb") || !strcmp(nj, "jbe") || !strcmp(nj, "je"));
            int in2 = indent + wrap;

            if (wrap) {
                l = add_line(F, indent, L_OPEN, "jp {");
                add_note(l, "not a number: %s stays 0, as gcc's %s leaves it", w->name, in->mn);
            }
            l = add_line(F, in2, L_OPEN, fmt("%s {", nj));
            line_insn(l, i);
            words = jump_words(F, gcc_setter, nj);
            if (words != NULL)
                add_note(l, "%s", words);
            l = add_line(F, in2 + 1, L_STMT, fmt("mov 1, %s", w->name));
            add_line(F, in2, L_CLOSE, "}");
            if (wrap)
                add_line(F, indent, L_CLOSE, "}");
        }
        /* mov leaves the flags: they are still the compare's */
        return;
    }
    if (strcmp(bm, "imul") == 0 && n == 1) {
        emit_mul128(F, indent, i);
        return;
    }
    if (strcmp(bm, "mul") == 0 && n == 1) {
        emit_mul128(F, indent, i);
        return;
    }
    if (strcmp(bm, "idiv") == 0 || strcmp(bm, "div") == 0) {
        /* cqto (or xor %edx) folded; the dividend is what is in rax */
        LWeb *dv = web_use(F, i, RAX), *q = web_out(F, i, RAX), *r = web_out(F, i, RDX);
        char *vt = NULL;
        char *divisor = operand(F, i, s, dv->type, &vt);
        char *dividend = xstrdup(dv->name);
        char *dt = fmt("%c%d", bm[0] == 'i' ? 'i' : 'u', type_bits(dv->type));
        const char *dvt = dv->type;
        const char *qn = q->used ? q->name : "_", *rn = r->used ? r->name : "_";
        int j = i - 1, k;
        char *rem_to = NULL;
        LBuf note = { 0 };

        /* the move into rax before it, in the same block, when nothing else reads it
           and what it copied is still in its register at the division */
        while (j >= 0 && F->block_of[j] == F->block_of[i]
               && !(F->dfn[j][RAX] >= 0 && web_out(F, j, RAX) == dv))
            j--;
        if (j >= 0 && F->block_of[j] == F->block_of[i] && !F->skip[j] && starts(&F->in[j], "mov")
            && F->in[j].nops == 2 && F->in[j].op[1].kind == O_REG && F->in[j].op[1].reg == RAX
            && F->in[j].op[0].kind == O_REG && F->in[j].op[0].reg < NG
            && F->in[j].op[0].bits == F->in[j].op[1].bits
            && !read_elsewhere(F, web_out(F, j, RAX), i)
            && !copy_outlives(F, F->in[j].op[0].reg, RAX, j + 1, i)) {
            dividend = xstrdup(web_use(F, j, F->in[j].op[0].reg)->name);
            dvt = web_use(F, j, F->in[j].op[0].reg)->type;
            /* take its line back */
            for (k = F->nlines - 1; k >= 0; k--)
                if (F->lines[k].ninsns == 1 && F->lines[k].insns[0] == j) {
                    memmove(&F->lines[k], &F->lines[k + 1],
                            sizeof F->lines[0] * (size_t)(F->nlines - k - 1));
                    F->nlines--;
                    break;
                }
            bput(&note, "gcc: %s; ", F->in[j].text);
        } else {
            j = -1;
        }
        /* the remainder stored straight away */
        if (r->used && i + 1 < F->ninsns && starts(&F->in[i + 1], "mov")
            && F->in[i + 1].nops == 2 && F->in[i + 1].op[0].kind == O_REG
            && F->in[i + 1].op[0].reg == RDX && F->in[i + 1].op[1].kind == O_MEM
            && !read_elsewhere(F, r, i + 1)) {
            rem_to = place(F, i + 1, &F->in[i + 1].op[1], F->in[i + 1].op[0].bits, NULL);
            F->skip[i + 1] = 3;
            rn = rem_to;
        }
        if (j < 0)
            bput(&note, "gcc: ");
        for (k = i - 1; k >= 0 && F->block_of[k] == F->block_of[i]; k--)
            if (F->skip[k] == 1 && (is_mn(&F->in[k], "cqto") || is_mn(&F->in[k], "cltd")
                                    || (F->in[k].nops == 2 && F->in[k].op[1].kind == O_REG
                                        && F->in[k].op[1].reg == RDX))) {
                bput(&note, "%s; ", F->in[k].text);
                break;
            }
        bput(&note, "%s", in->text);
        if (rem_to != NULL)
            bput(&note, "; %s", F->in[i + 1].text);
        /* idiv reads both as signed, div as unsigned: C's cast, if the types say otherwise */
        divisor = as_sign(divisor, vt, dt);
        dividend = as_sign(dividend, dvt, dt);
        l = stmt(F, indent, i, fmt("%s %s, %s -> %s, %s", bm, divisor, dividend, qn, rn));
        if (strcmp(rn, "_") == 0)
            l->code = fmt("%s %s, %s -> %s", bm, divisor, dividend, qn);
        if (j >= 0)
            line_insn(l, j);
        if (rem_to != NULL)
            line_insn(l, i + 1);
        add_note(l, "%s", note.s);
        jp10_setter = gcc_setter = -1;
        return;
    }
    if (strcmp(bm, "lea") == 0) {
        LWeb *bw = s->base >= 0 && s->base < NG ? web_use(F, i, s->base) : NULL;
        LWeb *out;

        if (d->kind != O_REG)
            refuse(i, "gcc: %s", in->text);
        out = web_out(F, i, d->reg);
        if (s->sym != NULL || s->base == -2)
            refuse(i, "the address of a global (jp10 learn does not write globals yet)");
        if (bw != NULL && bw->is_ptr) {
            int sz = pointee_size(bw->type);
            const char *iname = s->index >= 0 ? web_use(F, i, s->index)->name : NULL;

            if (iname != NULL && s->scale == sz && s->disp == 0)
                l = stmt(F, indent, i, fmt("lea %s[%s], %s", bw->name, iname, out->name));
            else if (iname != NULL)
                l = stmt(F, indent, i, fmt("lea %s + %s*%d%s, %s", bw->name, iname, s->scale,
                                           s->disp ? fmt(" + %lld", s->disp) : "", out->name));
            else
                l = stmt(F, indent, i, fmt("lea %s + %lld, %s", bw->name, s->disp, out->name));
            return;
        }
        emit_lea_number(F, indent, i);
        return;
    }
    if (is_mn(in, "cltq")) {
        l = stmt(F, indent, i, fmt("mov %s, %s", web_use(F, i, RAX)->name, web_out(F, i, RAX)->name));
        add_note(l, "gcc: cltq");
        return;
    }
    if (n == 2 && (strcmp(bm, "mov") == 0 || starts(in, "movz") || starts(in, "movs")
                   || starts(in, "movabs"))) {
        if (d->kind == O_REG) {
            LWeb *out = web_out(F, i, d->reg);
            char *st = NULL;
            char *src;

            if (s->kind == O_MEM && ext_src_bits(in) != 0)
                s->bits = ext_src_bits(in);
            src = operand(F, i, s, out->type, &st);
            if (!out->used && !out->is_param)
                return;                 /* nothing reads it */
            if (s->kind == O_REG && s->reg < NR && web_use(F, i, s->reg) == out)
                return;                 /* the same value */
            /* widenings must go the same way as gcc's */
            if (st != NULL && strcmp(st, out->type) != 0 && type_bits(st) < out->bits)
                src = widen_as(in, src, st, out->bits);
            src = as_sign(src, st, out->type);
            if (st != NULL && type_bits(st) > out->bits && !(s->kind == O_MEM))
                refuse(i, "gcc: %s cuts %s to %d bits (C's silent cut: see docs/history.md, jp10 "
                       "learn, decision 1)", in->text, src, out->bits);
            if (st != NULL && starts(in, "movs") && st[0] == 'i' && out->type[0] == 'u'
                && type_bits(st) < out->bits) {
                /* C widens a signed value into an unsigned type: by its sign */
                char *on = xstrdup(out->name), *ot = xstrdup(out->type);
                char *wn = extra_name(F, out->reg, fmt("i%d", out->bits), i,
                                      fmt("%s, widened by its sign", src));

                l = stmt(F, indent, i, fmt("mov %s, %s", src, wn));
                add_note(l, "gcc: %s", in->mn);
                l = stmt(F, indent, i, fmt("mov %s as %s, %s", wn, ot, on));
                add_note(l, "gcc: none; the same bits, as C's cast to %s reads them", ot);
                return;
            }
            l = stmt(F, indent, i, fmt("mov %s, %s", src, out->name));
            if ((starts(in, "movz") || starts(in, "movs")) && st != NULL
                && (type_bits(st) == out->bits || s->kind == O_MEM))
                add_note(l, "gcc: %s", in->mn);
            return;
        }
        if (d->kind == O_MEM) {
            char *pt = NULL;
            char *dst = place(F, i, d, d->bits ? d->bits : s->bits, &pt);
            char *st = NULL;
            char *src = operand(F, i, s, pt, &st);

            src = as_sign(src, st, pt);

            stmt(F, indent, i, fmt("mov %s, %s", src, dst));
            return;
        }
    }
    if (n == 2 && (strcmp(bm, "cmp") == 0 || strcmp(bm, "test") == 0)) {
        char *yt = NULL, *xt = NULL;
        char *y = operand(F, i, d, NULL, &yt);
        char *x = operand(F, i, s, yt, &xt);
        int js = -1, after;

        /* one compare may have more jumps, je and then jg: the first with a sign decides */
        for (after = i + 1; js < 0 && after < F->ninsns && is_jcc(F->in[after].mn); after++)
            js = jump_sign(F->in[after].mn);
        if (i + 1 < F->ninsns && starts(&F->in[i + 1], "set")) {
            /* setbe and the like read the flags as their jump would */
            char *jn = fmt("j%s", F->in[i + 1].mn + 3);

            js = jump_sign(jn);
        }

        if (js >= 0 && yt != NULL && (yt[0] == 'i' || yt[0] == 'u') && (yt[0] == 'i') != js) {
            /* a signed jump on an unsigned value, or the other way: C's cast */
            char *want = fmt("%c%d", js ? 'i' : 'u', type_bits(yt));

            y = as_sign(y, yt, want);
            x = as_sign(x, xt, want);
        } else {
            x = as_sign(x, xt, yt);
        }
        int ptr = yt != NULL && (yt[0] == '*' || strncmp(yt, "reads", 5) == 0);

        if (strcmp(bm, "test") == 0 && ptr && s->kind == O_REG && d->kind == O_REG
            && s->reg == d->reg) {
            l = stmt(F, indent, i, fmt("cmp 0, %s", y));
            add_note(l, "gcc: %s", in->text);
        } else {
            l = stmt(F, indent, i, fmt("%s %s, %s", bm, x, y));
            if (narrow_test(in) && yt != NULL && type_bits(yt) > d->bits)
                add_note(l, "gcc: %.*s, on the low %d bits: the same flags", (int)strcspn(in->text, " "),
                         in->text, d->bits);
        }
        l->is_cmp_setter_line = 1;
        gcc_setter = jp10_setter = i;
        return;
    }
    if (n == 2 && d->kind == O_REG && strcmp(bm, "xor") == 0 && s->kind == O_REG
        && s->reg == d->reg) {
        LWeb *out = web_out(F, i, d->reg);

        l = stmt(F, indent, i, fmt("mov 0, %s", out->name));
        add_note(l, "gcc: %s", in->text);
        gcc_setter = i;
        jp10_setter = -2;               /* mov 0 leaves them; xor sets them */
        return;
    }
    if ((n == 2 || n == 1) && (strcmp(bm, "shl") == 0 || strcmp(bm, "sal") == 0
                               || strcmp(bm, "shr") == 0 || strcmp(bm, "sar") == 0
                               || strcmp(bm, "rol") == 0 || strcmp(bm, "ror") == 0)) {
        LWeb *w;
        char *count;
        const char *op = strcmp(bm, "sal") == 0 ? "shl" : bm;

        if (d->kind != O_REG)
            refuse(i, "gcc: %s on memory", in->text);
        w = web_out(F, i, d->reg);
        takeover(F, indent, i, d->reg);
        if (n == 1)
            count = xstrdup("1");
        else if (s->kind == O_IMM)
            count = fmt("%lld", s->imm);
        else {
            LWeb *cw = web_use(F, i, RCX);

            count = xstrdup(cw->name);
            if (strcmp(op, "rol") == 0 || strcmp(op, "ror") == 0) {
                /* the processor keeps the low bits of the count itself; JP10's
                 * --check wants it said */
                if (live_after(F, i, RCX))
                    refuse(i, "gcc: %s rotates by a count it keeps, which --check would stop "
                           "on", in->text);
                l = stmt(F, indent, i, fmt("and %d, %s", w->bits - 1, cw->name));
                add_note(l, "gcc: none; the processor keeps the low %d bits of the count "
                         "itself, and --check wants it said", w->bits == 64 ? 6 : 5);
            }
        }
        if (strcmp(op, "shr") == 0 && w->type[0] == 'i')
            refuse(i, "gcc: %s shifts %s, a signed value, as unsigned", in->text, w->name);
        if (strcmp(op, "sar") == 0 && w->type[0] == 'u')
            refuse(i, "gcc: %s shifts %s, an unsigned value, as signed", in->text, w->name);
        l = stmt(F, indent, i, fmt("%s %s, %s", op, count, w->name));
        if (l != NULL && n == 2 && s->kind == O_REG)
            add_note(l, "gcc: %s", in->text);
        gcc_setter = i;
        jp10_setter = -2;               /* JP10 counts them as destroyed */
        return;
    }
    if (n == 1 && (strcmp(bm, "inc") == 0 || strcmp(bm, "dec") == 0 || strcmp(bm, "neg") == 0
                   || strcmp(bm, "not") == 0)) {
        if (d->kind == O_REG) {
            takeover(F, indent, i, d->reg);
            l = stmt(F, indent, i, fmt("%s %s", bm, web_out(F, i, d->reg)->name));
        }
        else
            l = stmt(F, indent, i, fmt("%s %s", bm, place(F, i, d, d->bits, NULL)));
        if (strcmp(bm, "not") != 0)
            gcc_setter = jp10_setter = i;
        return;
    }
    if ((n == 2 || n == 3) && (strcmp(bm, "add") == 0 || strcmp(bm, "sub") == 0
                               || strcmp(bm, "and") == 0 || strcmp(bm, "or") == 0
                               || strcmp(bm, "xor") == 0 || strcmp(bm, "imul") == 0)) {
        char *dt = NULL, *dst;
        char *src;

        if (n == 3) {
            /* imul $k, a, b: b = a * k */
            LWeb *out = web_out(F, i, d->reg);
            char *at = NULL;
            char *a = operand(F, i, &in->op[1], out->type, &at);

            a = as_sign(a, at, out->type);
            l = stmt(F, indent, i, fmt("mov %s, %s", a, out->name));
            add_note(l, "gcc: %s", in->text);
            stmt(F, indent, i, fmt("imul %s, %s", operand(F, i, s, out->type, NULL), out->name));
            gcc_setter = jp10_setter = i;
            return;
        }
        if (d->kind == O_REG && strcmp(bm, "add") == 0 && web_out(F, i, d->reg)->lea_of > 0
            && i >= 2 && F->skip[i - 1] == 6 && F->skip[i - 2] == 6) {
            /* &base[index], with gcc's own scaling folded in */
            LWeb *out = web_out(F, i, d->reg), *bw = web_use(F, i, s->reg);
            LWeb *iw = web_use(F, i - 2, F->in[i - 2].op[0].reg);
            int sz = pointee_size(bw->type);

            l = stmt(F, indent, i, fmt("lea %s[%s], %s", bw->name, iw->name, out->name));
            line_insn(l, i - 2);
            line_insn(l, i - 1);
            add_note(l, "gcc: %s; %s; %s", F->in[i - 2].text, F->in[i - 1].text, in->text);
            if (sz != 1 && sz != 2 && sz != 4 && sz != 8)
                F->uses_r11 = 1;
            gcc_setter = i;
            jp10_setter = -2;           /* lea leaves the flags that add sets */
            return;
        }
        if (d->kind == O_REG) {
            LWeb *out = web_out(F, i, d->reg);

            takeover(F, indent, i, d->reg);
            dst = xstrdup(out->name);
            dt = out->type;
        } else {
            dst = place(F, i, d, d->bits ? d->bits : s->bits, &dt);
        }
        {
            char *st = NULL;

            src = operand(F, i, s, dt, &st);
            if (s->kind == O_REG && d->kind == O_REG && s->reg == d->reg) {
                src = xstrdup(dst);     /* add %rdi, %rdi: it has its new name by now */
                st = xstrdup(dt);
            }
            src = as_sign(src, st, dt);
            if (strcmp(bm, "sub") == 0 && st != NULL && dt != NULL
                && (st[0] == '*' || strncmp(st, "reads", 5) == 0)
                && (dt[0] == '*' || strncmp(dt, "reads", 5) == 0))
                refuse(i, "gcc: %s takes one pointer from another, which JP10 refuses for now: "
                       "it keeps a count in a number", in->text);
        }
        if (s->kind == O_IMM && dt != NULL && strcmp(dt, "u64") == 0 && s->imm < 0)
            F->uses_r11 = 1;            /* over 32 bits as a u64: JP10 puts it in r11 first */
        l = stmt(F, indent, i, fmt("%s %s, %s", bm, src, dst));
        gcc_setter = jp10_setter = i;
        return;
    }
    if (starts(in, "cmov"))
        refuse(i, "gcc: %s, a move that depends on the flags; JP10 has none", in->text);
    refuse(i, "gcc: %s, which jp10 learn does not know", in->text);
}

/* ------------------------------------------------------------------ */
/* The whole function                                                 */
/* ------------------------------------------------------------------ */

static const char *c_line(CFile *f, int n)
{
    static char buf[300];
    const char *s;
    size_t len;

    if (n < 1 || n > f->nlines)
        return NULL;
    {
        int lead = 0;

        s = f->lines[n - 1];
        while (*s == ' ' || *s == '\t') {
            lead += *s == '\t' ? 4 : 1;
            s++;
        }
        len = strlen(s);
        while (len > 0 && (s[len - 1] == ' ' || s[len - 1] == '\t' || s[len - 1] == '\r'))
            len--;
        if (len == 0 || (len == 1 && (s[0] == '{' || s[0] == '}')))
            return NULL;
        lead = lead > 4 ? lead - 4 : 0;
        snprintf(buf, sizeof buf, "%*s%.*s", lead, "", (int)len, s);
    }
    return buf;
}

static void translate(LFn *F)
{
    const char *why;
    int k;
    LCtx c;

    place_note = NULL;          /* a refused function may have left one */
    /* gcc's padding (nopw and friends) is no instruction of the C's */
    {
        int i, n = 0;

        F->in = xmalloc(sizeof *F->in * (size_t)(F->c->ninsns + 1));
        for (i = 0; i < F->c->ninsns; i++)
            if (!is_nop(&F->c->insns[i]))
                F->in[n++] = F->c->insns[i];
        F->ninsns = n;
    }
    if (F->ninsns == 0)
        refuse(-1, "no instructions");
    /* the result */
    F->has_result = fn_returns_value(F->c);
    if (F->has_result) {
        char *t = jp10_type(F->c->type, &why);

        if (t == NULL)
            refuse(-1, "the function gives %s", why);
        F->result_type = t;
        F->result_reg = result_reg_of(F->c);
    }
    if (F->c->nparams > 6)
        refuse(-1, "more than six parameters");
    for (k = 0; k < F->c->nparams; k++) {
        if (F->c->params[k].name == NULL)
            refuse(-1, "parameter %d has no name", k + 1);
        if (jp10_type(F->c->params[k].type, &why) == NULL)
            refuse(-1, "the parameter %s is %s", F->c->params[k].name, why);
    }
    for (k = 1; k <= F->c->nvars; k++) {
        const char *w2;

        if (F->c->vars[k - 1].type != NULL && jp10_type(F->c->vars[k - 1].type, &w2) == NULL)
            refuse(-1, "the variable %s is %s", F->c->vars[k - 1].name, w2);
    }
    prologue(F);
    make_blocks(F);
    dominators(F);
    loops(F);
    liveness(F);
    values(F);
    make_webs(F);
    assign_types(F);
    name_webs(F);
    folds(F);
    ipdom_cache = xmalloc(sizeof(int) * (size_t)F->nb);
    memset(&c, 0, sizeof c);
    c.loop = -1;
    gcc_setter = jp10_setter = -1;
    emit_seq(F, &c, 0, EXIT_BLOCK, F->npushed > 0 ? 2 : 1);
    /* the return at the very end of a function with no result says nothing */
    if (!F->has_result && F->nlines > 0 && F->lines[F->nlines - 1].kind == L_RETURN
        && F->lines[F->nlines - 1].indent == (F->npushed > 0 ? 2 : 1)
        && strcmp(F->lines[F->nlines - 1].code, "return") == 0)
        F->nlines--;
}

/* registers each line writes, for changes */
static unsigned written_regs(LFn *F)
{
    unsigned m = 0;
    int i, r;

    for (i = 0; i < F->ninsns; i++) {
        unsigned u, d, c, t;

        if (F->skip[i] == 2)
            continue;
        effects(F, i, &u, &d, &c, &t);
        if (F->skip[i] == 1 && !is_mn(&F->in[i], "cqto") && !is_mn(&F->in[i], "cltd"))
            continue;               /* a folded argument: the call loads it */
        if (F->skip[i] == 6)
            continue;               /* gcc's scaling of an index: JP10 does it in r11 */
        if (F->skip[i] == 5)
            continue;               /* an argument of a call to wide, which loads it */
        for (r = 0; r < NR; r++)
            if ((d & bit(r)) && F->dfn[i][r] >= 0) {
                LWeb *w = web_out(F, i, r);

                if (w->used || is_mn(&F->in[i], "call") || starts(&F->in[i], "idiv")
                    || starts(&F->in[i], "div") || starts(&F->in[i], "mul")
                    || (starts(&F->in[i], "imul") && F->in[i].nops == 1) || F->skip[i] == 3)
                    m |= bit(r);
            }
        if (is_mn(&F->in[i], "call")) {
            /* an argument register changes only where the call loads it: a move
             * folded into the call; a value already there stays */
            int j;

            for (j = i - 1; j >= 0 && F->block_of[j] == F->block_of[i]; j--)
                if (F->skip[j] == 1 && F->in[j].nops == 2 && F->in[j].op[1].kind == O_REG)
                    m |= bit(F->in[j].op[1].reg);
        }
        if (starts(&F->in[i], "idiv") || starts(&F->in[i], "div"))
            m |= bit(RAX) | bit(RDX);
        if (F->skip[i] == 3 && F->in[i].op[1].kind == O_REG)
            m |= bit(F->in[i].op[1].reg);
    }
    return m;
}

/* ------------------------------------------------------------------ */
/* Writing it all                                                     */
/* ------------------------------------------------------------------ */

static void put_line(LBuf *b, int indent, const char *code, const char *comment)
{
    LBuf row = { 0 };

    bput(&row, "%*s%s", indent * 4, "", code);
    if (comment != NULL && comment[0] != '\0' && code[0] == '\0') {
        bput(&row, "# %s", comment);
    } else if (comment != NULL && comment[0] != '\0') {
        if (row.n < 40)
            bput(&row, "%*s# %s", 40 - (int)row.n, "", comment);
        else
            bput(&row, "  # %s", comment);
    }
    /* no spaces at the end */
    while (row.n > 0 && row.s[row.n - 1] == ' ')
        row.s[--row.n] = '\0';
    bput(b, "%s\n", row.s);
    free(row.s);
}

static char *reg_list(unsigned m)
{
    LBuf b = { 0 };
    int r;

    for (r = 0; r < NR; r++)
        if (m & bit(r))
            bput(&b, "%s%s", b.n ? ", " : "", reg_names[r]);
    return b.s;
}

/* Does a line of the function's code use this name? */
static int name_written(LFn *F, const char *name)
{
    int i;
    size_t n = strlen(name);

    for (i = 0; i < F->nlines; i++) {
        const char *p = F->lines[i].code;

        while ((p = strstr(p, name)) != NULL) {
            int before = p > F->lines[i].code && (isalnum((unsigned char)p[-1]) || p[-1] == '_');
            int after = isalnum((unsigned char)p[n]) || p[n] == '_';

            if (!before && !after)
                return 1;
            p += n;
        }
    }
    return 0;
}

static void write_function(LFn *F)
{
    LBuf b = { 0 };
    int k, w;

    /* the declaration */
    {
        LBuf d = { 0 };

        bput(&d, "    public %s(", F->c->name);
        for (k = 0; k < F->c->nparams; k++) {
            const char *why;
            LWeb *pw = NULL;

            for (w = 0; w < F->nwebs; w++)
                if (F->webs[w].is_param == k + 1)
                    pw = &F->webs[w];
            bput(&d, "%s%s %s: %s", k ? ", " : "", reg_names[param_reg(F->c, k)],
                 pw != NULL ? pw->name : F->c->params[k].name,
                 jp10_type(F->c->params[k].type, &why));
        }
        bput(&d, ")");
        {
            /* a C name JP10 keeps for itself, said once */
            LBuf why = { 0 };

            for (k = 0; k < F->c->nparams; k++)
                for (w = 0; w < F->nwebs; w++)
                    if (F->webs[w].is_param == k + 1 && F->webs[w].comment != NULL
                        && strstr(F->webs[w].comment, "JP10 word") != NULL)
                        bput(&why, "%s%s", why.n ? "; " : "", F->webs[w].comment);
            if (why.n)
                bput(&d, "    # %s", why.s);
        }
        bput(&d, "\n");
        if (F->has_result)
            bput(&d, "        returns %s %s\n", reg_names[F->result_reg], F->result_type);
        if (F->changes != 0)
            bput(&d, "        changes %s\n", reg_list(F->changes));
        F->decl = d.s;
    }
    bput(&b, "function %s {\n", F->c->name);
    /* regs: every web read, but the parameters */
    {
        int first = 1;
        int *idx = xmalloc(sizeof(int) * (size_t)F->nwebs), n = 0, i, j;

        for (w = 0; w < F->nwebs; w++) {
            LWeb *x = &F->webs[w];

            if (x->is_param || !x->used || x->name[0] == '\0' || !name_written(F, x->name))
                continue;
            idx[n++] = w;
        }
        for (i = 0; i < n; i++)
            for (j = i + 1; j < n; j++)
                if (F->webs[idx[j]].first < F->webs[idx[i]].first) {
                    int t = idx[i];

                    idx[i] = idx[j];
                    idx[j] = t;
                }
        {
            int wn = 0, wt = 0;

            /* the colons in a line: a register's name and the value's together */
            for (i = 0; i < n; i++) {
                LWeb *x = &F->webs[idx[i]];
                int rl = (int)strlen(reg_names[x->reg]);

                if ((rl < 3 ? 3 : rl) + 1 + (int)strlen(x->name) > wn)
                    wn = (rl < 3 ? 3 : rl) + 1 + (int)strlen(x->name);
                (void)wt;
            }
            for (i = 0; i < n; i++) {
                LWeb *x = &F->webs[idx[i]];
                char *code;
                int rl = (int)strlen(reg_names[x->reg]);

                code = fmt("%s %-3s %-*s : %s", first ? "regs " : "     ",
                           reg_names[x->reg], wn - (rl < 3 ? 3 : rl) - 1, x->name, x->type);
                put_line(&b, 1, code, x->comment);
                free(code);
                first = 0;
            }
        }
        if (n > 0)
            bput(&b, "\n");
        free(idx);
    }
    /* the body */
    {
        int i;
        CFile *f = F->file;

        memset(F->shown_line, 0, sizeof F->shown_line);
        if (F->npushed > 0) {
            LBuf p = { 0 }, g = { 0 };

            for (k = 0; k < F->npushed; k++)
                bput(&p, "%s%s", k ? ", " : "", reg_names[F->pushed[k]]);
            for (k = 0; k < F->npushed; k++)
                bput(&g, "%spushq %%%s", k ? ", " : "", reg_names[F->pushed[k]]);
            if (F->align)
                bput(&g, "; and subq $8, %%rsp, to line up the stack, which JP10 does itself");
            {
                char *c = fmt("preserve %s {", p.s);
                char *note = fmt("gcc: %s", g.s);

                put_line(&b, 1, c, note);
            }
        }
        if (F->align && F->npushed == 0)
            put_line(&b, 1, "", "gcc: subq $8, %rsp and addq $8, %rsp, to line up the stack "
                     "for a call, which JP10 does itself");
        /* a block of one short line is written on one line: J { line } */
        for (i = 0; i + 2 < F->nlines; i++) {
            LLine *o = &F->lines[i], *m = &F->lines[i + 1], *z = &F->lines[i + 2];
            size_t ol = strlen(o->code);

            if (o->kind == L_OPEN && ol > 0 && o->code[ol - 1] == '{'
                && strncmp(o->code, "loop", 4) != 0
                && m->indent == o->indent + 1 && m->kind != L_OPEN && m->kind != L_CLOSE
                && m->kind != L_ELSE && m->code[0] != '\0'
                && z->kind == L_CLOSE && z->indent == o->indent && strcmp(z->code, "}") == 0
                && strlen(o->code) + strlen(m->code) + 3 <= 40) {
                int q;

                o->code = fmt("%s %s }", o->code, m->code);
                for (q = 0; q < m->ninsns; q++)
                    line_insn(o, m->insns[q]);
                if (m->note[0] != '\0')
                    add_note(o, "%s", m->note);
                memmove(m, z + 1, sizeof *m * (size_t)(F->nlines - i - 3));
                F->nlines -= 2;
            }
        }
        for (i = 0; i < F->nlines; i++) {
            LLine *l = &F->lines[i];
            LBuf cm = { 0 };
            int q;

            for (q = 0; q < l->ninsns; q++) {
                int ins = l->insns[q], ln;
                const char *txt;

                if (ins < 0)
                    continue;
                ln = F->in[ins].line;
                if (ln <= 0 || ln >= 4096 || F->shown_line[ln])
                    continue;
                txt = c_line(f, ln);
                F->shown_line[ln] = 1;
                if (txt != NULL) {
                    if (cm.n)
                        while (*txt == ' ')
                            txt++;
                    bput(&cm, "%s%s", cm.n ? " " : "", txt);
                }
            }
            /* gcc gave it the line of a brace: the line that declares what it writes */
            if (cm.n == 0 && l->kind == L_STMT && strncmp(l->code, "mov ", 4) == 0) {
                const char *to = strrchr(l->code, ' ') + 1;
                int v;

                for (v = 0; v < F->c->nvars; v++) {
                    int dl = F->c->vars[v].decl_line, q2, first = 0, wq;

                    /* only where the variable is first given a value */
                    for (q2 = 0; q2 < l->ninsns; q2++)
                        for (wq = 0; wq < F->nwebs; wq++)
                            if (l->insns[q2] >= 0 && F->webs[wq].first == l->insns[q2]
                                && strcmp(F->webs[wq].name, to) == 0)
                                first = 1;
                    if (first && strcmp(F->c->vars[v].name, to) == 0 && dl > 0 && dl < 4096
                        && !F->shown_line[dl] && c_line(f, dl) != NULL) {
                        bput(&cm, "%s", c_line(f, dl));
                        F->shown_line[dl] = 1;
                    }
                }
            }
            if (l->note[0] != '\0')
                bput(&cm, "%s%s", cm.n ? "    " : "", l->note);
            put_line(&b, l->indent, l->code, cm.s);
        }
        if (F->npushed > 0)
            bput(&b, "    }\n");
    }
    bput(&b, "}\n");
    F->text = b.s;
}

/* ------------------------------------------------------------------ */
/* Checking with jp10 itself                                          */
/* ------------------------------------------------------------------ */

static const char *tmpdir;       /* own_folder */
static char self_path[4097];     /* no path of Linux has more than 4,096, with its 0 */

typedef struct {
    int fn;                     /* which function a line of the file belongs to, or -1 */
} LineOwner;

/* A struct's declaration, with C's padding said as fields */
static char *struct_text(CType *t, int first)
{
    LBuf b = { 0 };
    int k, w = 0, npad = 0;
    long at = 0, align = 1;
    char **names = NULL, **types = NULL;
    int n = 0;

    for (k = 0; k < t->nmembers; k++) {
        CMember *m = &t->members[k];
        CType *mt = learn_strip(m->type);
        const char *why;
        char *ft;
        long a;

        if (m->offset > at) {
            names = grow_one(names, (size_t)n, sizeof *names);
            types = grow_one(types, (size_t)n, sizeof *types);
            names[n] = npad == 0 ? xstrdup("_pad") : fmt("_pad%d", npad + 1);
            types[n++] = fmt("u8[%ld]", m->offset - at);
            npad++;
        }
        if (mt->kind == LT_ARRAY) {
            ft = fmt("%s[%ld]", jp10_type(mt->target, &why), mt->count);
            a = learn_strip(mt->target)->size;
        } else if (mt->kind == LT_STRUCT) {
            ft = xstrdup(mt->name);
            a = 8;
        } else {
            ft = jp10_type(mt, &why);
            a = mt->size;
        }
        if (a > align)
            align = a;
        names = grow_one(names, (size_t)n, sizeof *names);
        types = grow_one(types, (size_t)n, sizeof *types);
        names[n] = xstrdup(m->name);
        types[n++] = ft;
        at = m->offset + mt->size;
    }
    if (t->size > at) {
        names = grow_one(names, (size_t)n, sizeof *names);
        types = grow_one(types, (size_t)n, sizeof *types);
        names[n] = npad == 0 ? xstrdup("_pad") : fmt("_pad%d", npad + 1);
        types[n++] = fmt("u8[%ld]", t->size - at);
    }
    (void)align;
    for (k = 0; k < n; k++)
        if ((int)strlen(names[k]) + 1 > w)
            w = (int)strlen(names[k]) + 1;
    /* one struct section: the word struct only before the first */
    bput(&b, "%spublic %s {\n", first ? "struct  " : "        ", t->name);
    for (k = 0; k < n; k++) {
        char *nm = fmt("%s:", names[k]);

        bput(&b, "            %-*s %s\n", w, nm, types[k]);
    }
    bput(&b, "        }\n");
    return b.s;
}

static const char *user_options_shown;   /* " -DX -std=c99", for the header */

static char *assemble(CFile *f, LineOwner **owner, int *nowner, const char *only)
{
    LBuf b = { 0 };
    int k, line = 1;
    LineOwner *own = NULL;
    int nown = 0;

#define LINE_OWN(fn_) do { \
        own = grow_one(own, (size_t)nown, sizeof *own); own[nown++].fn = (fn_); line++; } while (0)
    bput(&b, "######################################################################\n");
    LINE_OWN(-1);
    bput(&b, "##  %s.c, as gcc compiled it, in JP10: for reading\n", f->base);
    LINE_OWN(-1);
    bput(&b, "##  Made by: jp10 learn %s.c%s%s%s%s, from gcc's -Og code\n", f->base,
         only ? " " : "", only ? only : "", user_options_shown != NULL ? " --" : "",
         user_options_shown != NULL ? user_options_shown : "");
    LINE_OWN(-1);
    bput(&b, "######################################################################\n");
    LINE_OWN(-1);
    bput(&b, "library %s\n", f->base);
    LINE_OWN(-1);
    {
        int uses = 0, wide = 0;

        for (k = 0; k < nfns; k++)
            if (!fns[k].refused && (only == NULL || strcmp(only, fns[k].c->name) == 0)) {
                uses |= fns[k].uses_c;
                wide |= fns[k].uses_wide;
            }
        if (uses & 2) {
            bput(&b, "use cmath\n");
            LINE_OWN(-1);
        }
        if (uses & 1) {
            bput(&b, "use cstd\n");
            LINE_OWN(-1);
        }
        if (wide) {
            bput(&b, "use wide\n");
            LINE_OWN(-1);
        }
    }
    bput(&b, "\n");
    LINE_OWN(-1);
    for (k = 0; k < nlstructs; k++) {
        char *st = struct_text(lstructs[k], k == 0);
        const char *p;

        for (p = st; *p; p++)
            if (*p == '\n')
                LINE_OWN(-1);
        bput(&b, "%s", st);
    }
    if (nlstructs > 0) {
        bput(&b, "\n");
        LINE_OWN(-1);
    }
    bput(&b, "functions\n");
    LINE_OWN(-1);
    for (k = 0; k < nfns; k++) {
        const char *p;

        if (fns[k].refused || (only != NULL && strcmp(only, fns[k].c->name) != 0))
            continue;
        for (p = fns[k].decl; *p; p++)
            if (*p == '\n')
                LINE_OWN(k);
        bput(&b, "%s", fns[k].decl);
    }
    bput(&b, "\ncode\n");
    LINE_OWN(-1);
    LINE_OWN(-1);
    {
        /* no blank line straight after code */
        int first = 1;

        (void)first;
    }
    for (k = 0; k < nfns; k++) {
        const char *p;

        if (only != NULL && strcmp(only, fns[k].c->name) != 0)
            continue;
        if (fns[k].refused) {
            LFn *F = &fns[k];
            int ln = F->why_insn >= 0 && F->why_insn < F->ninsns ? F->in[F->why_insn].line : 0;
            const char *txt = ln > 0 ? c_line(f, ln) : NULL;
            char *t = fmt("# %s: not written in JP10\n%s%s%s"
                          "#   why:  %s\n\n",
                          F->c->name,
                          txt != NULL ? fmt("#   %s.c:%d:  %s\n", f->base, ln, txt) : "",
                          F->why_insn >= 0 && F->why_insn < F->ninsns
                              ? fmt("#   gcc:  %s\n", F->in[F->why_insn].text) : "",
                          "", F->why);
            if (b.n > 1 && b.s[b.n - 2] != '\n' && strcmp(b.s + b.n - 5, "code\n") != 0) {
                bput(&b, "\n");
                LINE_OWN(-1);
            }
            t[strlen(t) - 1] = '\0';           /* the blank line after it */
            for (p = t; *p; p++)
                if (*p == '\n')
                    LINE_OWN(k);
            bput(&b, "%s", t);
            continue;
        }
        if (b.n > 0 && b.s[b.n - 1] == '\n' && !(b.n > 1 && b.s[b.n - 2] == '\n')
            && !(b.n >= 5 && strcmp(b.s + b.n - 5, "code\n") == 0)) {
            bput(&b, "\n");
            LINE_OWN(-1);
        }
        for (p = fns[k].text; *p; p++)
            if (*p == '\n')
                LINE_OWN(k);
        bput(&b, "%s", fns[k].text);
    }
#undef LINE_OWN
    (void)line;
    *owner = own;
    *nowner = nown;
    return b.s;
}

/* Run jp10 check on the text; the first function it complains of, or -1 */
static int check_text(CFile *f, const char *text, LineOwner *own, int nown, char **msg)
{
    char *path = textf("%s/%s.j10", tmpdir, f->base);
    char *out = textf("%s/check.txt", tmpdir);
    char *cmd = textf("cd '%s' && exec '%s' check '%s.j10' > '%s' 2>&1", tmpdir, self_path,
                      f->base, out);
    FILE *fp;
    char *res;
    int status, ln;

    if (getenv("JP10_LEARN_DEBUG") != NULL)
        fprintf(stderr, "---- jp10 learn, before the check:\n%s", text);
    fp = fopen(path, "w");
    if (fp == NULL || fputs(text, fp) < 0 || fclose(fp) != 0)
        error_plain("cannot write %s\nCheck that there is room in %s.", path, tmpdir);
    free(path);
    status = run_stoppable(cmd);
    free(cmd);
    if (status == -1)
        learn_not_started("jp10 check");
    {
        FILE *rf = fopen(out, "rb");
        long n;

        free(out);

        if (rf == NULL)
            return -1;
        fseek(rf, 0, SEEK_END);
        n = ftell(rf);
        fseek(rf, 0, SEEK_SET);
        res = xmalloc((size_t)n + 1);
        if (n > 0 && fread(res, 1, (size_t)n, rf) != (size_t)n)
            n = 0;
        res[n] = '\0';
        fclose(rf);
    }
    if (status == 0 && res[0] == '\0')
        return -1;
    /* "NAME.j10:LINE: error: ..." */
    {
        char *p = strstr(res, ".j10:");

        if (p == NULL) {
            *msg = res;
            return -2;
        }
        ln = atoi(p + 5);
        *msg = xstrdup(strchr(p + 5, ':') != NULL ? strchr(p + 5, ':') + 2 : p);
        {
            /* the message and the line under it, without the file's name */
            char *nl = strchr(*msg, '\n');

            if (nl != NULL && nl[1] == ' ') {
                char *nl2 = strchr(nl + 1, '\n');

                if (nl2 != NULL)
                    *nl2 = '\0';
            } else if (nl != NULL) {
                *nl = '\0';
            }
            for (nl = *msg; *nl; nl++)
                if (*nl == '\n')
                    *nl = ' ';
        }
        if (ln >= 1 && ln <= nown)
            return own[ln - 1].fn >= 0 ? own[ln - 1].fn : -2;
        return -2;
    }
}

static void refuse_callers(void)
{
    int changed, k, j;

    do {
        changed = 0;
        for (k = 0; k < nfns; k++) {
            if (fns[k].refused)
                continue;
            for (j = 0; j < fns[k].ncallees; j++) {
                LFn *g = find_fn(fns[k].callees[j]);

                if (g != NULL && g->refused) {
                    fns[k].refused = 1;
                    fns[k].why = fmt("it calls %s, which is not written in JP10", g->c->name);
                    fns[k].why_insn = -1;
                    changed = 1;
                    break;
                }
            }
        }
    } while (changed);
}

/* What F's changes line says, from the registers it and its callees write:
 * r11 for JP10's own steps, all C destroys after a call to C, less the
 * result and what preserve puts back */
static unsigned contract_of(LFn *F, unsigned m)
{
    int j;

    if (F->has_result)
        m &= ~bit(F->result_reg);
    if (F->uses_r11)
        m |= bit(R11);
    m |= F->wide_changes;
    if (F->uses_c) {
        m |= c_destroys();
        if (F->has_result)
            m &= ~bit(F->result_reg);
    }
    for (j = 0; j < F->npushed; j++)
        m &= ~bit(F->pushed[j]);
    return m & ~bit(RSP);
}

static void contracts(void)
{
    int k, j, changed;

    for (k = 0; k < nfns; k++) {
        LFn *F = &fns[k];

        if (F->refused)
            continue;
        F->own_changes = written_regs(F);
        F->changes = F->own_changes;
    }
    do {
        changed = 0;
        for (k = 0; k < nfns; k++) {
            LFn *F = &fns[k];
            unsigned m = F->changes;

            if (F->refused)
                continue;
            for (j = 0; j < F->ncallees; j++) {
                LFn *g = find_fn(F->callees[j]);

                /* the callee's contract, not the registers it writes and puts back */
                if (g != NULL && g != F && !g->refused)
                    m |= contract_of(g, g->changes)
                         | (fn_returns_value(g->c) ? bit(result_reg_of(g->c)) : 0);
            }
            if (m != F->changes) {
                F->changes = m;
                changed = 1;
            }
        }
    } while (changed);
    for (k = 0; k < nfns; k++) {
        LFn *F = &fns[k];

        if (F->refused)
            continue;
        F->changes = contract_of(F, F->changes);
    }
}

static void try_translate(LFn *F)
{
    if (setjmp(refuse_jump) == 0) {
        translate(F);
    } else {
        F->refused = 1;
        F->why = refuse_why;
        F->why_insn = refuse_at;
    }
}

int learn_main(int argc, char **argv)
{
    const char *cpath, *only = NULL;
    CFile *f;
    int k, refused = 0;
    char *text = NULL;
    LineOwner *own;
    int nown, rounds;

    {
        /* jp10 learn FILE.c [NAME] [-- OPTIONS]: everything after -- goes to gcc */
        int dd, k2;
        LBuf o = { 0 }, shown = { 0 };

        for (dd = 2; dd < argc && strcmp(argv[dd], "--") != 0; dd++)
            ;
        if (dd < 3 || dd > 4)
            error_plain("usage: jp10 learn FILE.c [NAME] [-- OPTIONS]\nIt shows each function of "
                        "FILE.c as gcc compiled it, in JP10; with NAME, only that one.  OPTIONS, "
                        "such as -DNAME=1 or -std=c99, go to gcc.");
        for (k2 = dd + 1; k2 < argc; k2++) {
            if (strchr(argv[k2], '\'') != NULL)
                error_plain("a ' in the gcc option %s\nGive it without one.", argv[k2]);
            bput(&o, "%s'%s'", o.s != NULL ? " " : "", argv[k2]);
            bput(&shown, " %s", argv[k2]);
        }
        learn_user_options = o.s;
        user_options_shown = shown.s;
        argc = dd;
    }
    cpath = argv[2];
    if (argc == 4)
        only = argv[3];
    if (strlen(cpath) < 3 || strcmp(cpath + strlen(cpath) - 2, ".c") != 0)
        error_plain("%s is not a C file\njp10 learn reads a file whose name ends in .c.", cpath);
    {
        ssize_t n = readlink("/proc/self/exe", self_path, sizeof self_path - 1);

        if (n <= 0)
            error_plain("jp10 learn cannot find its own program (/proc/self/exe)\n"
                        "It runs jp10 check on what it writes.");
        self_path[n] = '\0';
    }
    tmpdir = own_folder("learn");
    f = learn_read(cpath, tmpdir);
    {
        size_t i;

        for (i = 0; f->base[i]; i++)
            if (!(isalnum((unsigned char)f->base[i]) || f->base[i] == '_')
                || isdigit((unsigned char)f->base[0])) {
                error_plain("%s.c: a library's name is the file's, and %s is not a JP10 name\n"
                            "Name the file with letters, digits and _, starting with a letter.",
                            f->base, f->base);
            }
        if (is_reserved_word(f->base)) {
            error_plain("%s is a JP10 word, so it cannot be the library's name\n"
                        "Give the C file another name.", f->base);
        }
    }
    fns = NULL;
    nfns = 0;
    for (k = 0; k < f->nfuncs; k++) {
        LFn F;

        if (!f->funcs[k].defined)
            continue;
        memset(&F, 0, sizeof F);
        F.result_type = "";
        F.file = f;
        F.c = &f->funcs[k];
        F.index = nfns;
        F.why_insn = -1;
        fns = grow_one(fns, (size_t)nfns, sizeof F);
        fns[nfns++] = F;
    }
    /* in the C file's order */
    {
        int i, j;

        for (i = 0; i < nfns; i++)
            for (j = i + 1; j < nfns; j++)
                if (fns[j].c->lo < fns[i].c->lo) {
                    LFn t = fns[i];

                    fns[i] = fns[j];
                    fns[j] = t;
                }
        for (i = 0; i < nfns; i++)
            fns[i].index = i;
    }
    if (only != NULL && find_fn(only) == NULL) {
        error_plain("%s has no function %s\nThe functions are named as in the C.", cpath, only);
    }
    for (k = 0; k < nfns; k++) {
        LFn *F = &fns[k];

        if (strcmp(F->c->name, "main") == 0) {
            F->refused = 1;
            F->why = xstrdup("main (jp10 learn does not write it as start yet: "
                             "docs/history.md, jp10 learn, decision 4)");
            continue;
        }
        try_translate(F);
    }
    for (rounds = 0; rounds <= nfns; rounds++) {
        char *msg = NULL;
        int bad;

        refuse_callers();
        contracts();
        for (k = 0; k < nfns; k++)
            if (!fns[k].refused)
                write_function(&fns[k]);
        text = assemble(f, &own, &nown, NULL);
        bad = check_text(f, text, own, nown, &msg);
        if (bad == -1)
            break;
        if (bad == -2) {
            fputs(text, stdout);
            error_plain("jp10 learn: jp10 check refused what it wrote, outside any function:\n"
                        "    %s\nThis is a bug in jp10 learn.", msg != NULL ? msg : "");
        }
        fns[bad].refused = 1;
        fns[bad].why = fmt("jp10's own check: %s", msg);
        fns[bad].why_insn = -1;
    }
    if (only != NULL)
        text = assemble(f, &own, &nown, only);
    fputs(text, stdout);
    for (k = 0; k < nfns; k++)
        if (fns[k].refused && (only == NULL || strcmp(only, fns[k].c->name) == 0))
            refused++;
    if (refused > 0) {
        fprintf(stderr, "jp10 learn: %d of %d function%s not written in JP10:", refused,
                only != NULL ? 1 : nfns, (only != NULL ? 1 : nfns) == 1 ? "" : "s");
        for (k = 0; k < nfns; k++)
            if (fns[k].refused && (only == NULL || strcmp(only, fns[k].c->name) == 0))
                fprintf(stderr, " %s", fns[k].c->name);
        fprintf(stderr, "\nThe reason for each is in the output, where it would be.\n");
        return 1;
    }
    return 0;
}

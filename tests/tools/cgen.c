/*
 * cgen.c - random C functions for jp10 learn (part 4)
 *
 *   cgen DIR [COUNT [SEED [copies]]]
 *
 * Writes COUNT (500 if not given) small random C functions, from a fixed
 * seed, using what the lessons use: whole numbers of each size, signed and
 * not, a char, decimals, if and else, loops, break and continue, a switch,
 * an array of int, text, an array of struct item, a linked list, calls
 * between the functions and calls to the C library (abs, labs, strlen,
 * sqrt, fabs, floor).  Two files:
 *
 *   DIR/rnd.c       the functions, for jp10 learn
 *   DIR/rnd_wrap.c  for learnagree built with -DLEARN_RANDOM: rnd.c, then a
 *                   twin of each function that does the same steps but
 *                   sets cg_ub where C has no defined answer (a signed
 *                   overflow, a division by 0, a decimal too large for a
 *                   whole number), a function that calls each with an
 *                   Input, and the table of their arguments
 *
 * With "copies", each function copies a variable, changes the variable, and
 * then uses the copy: to divide it, to call with it, as the index of an item,
 * or widened with zeros above it.
 * gcc keeps such a copy in a register of its own, and learn may read the
 * variable in its place only where it has not changed yet.  The functions
 * without "copies" hardly ever do this.
 *
 * Every loop ends whatever the numbers are (a count of at most 64, the
 * text's end, the list's end, a number that shrinks), so a function that
 * overflows on the way is only left out by its twin, never stuck.
 */
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint64_t seed = 0x4A50313020343131ULL;      /* "JP10 411" */

static uint64_t rnd(void)
{
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}

static int pick(int n) { return (int)(rnd() % (uint64_t)n); }
static int chance(int percent) { return pick(100) < percent; }

/* ---- text that grows ---- */

typedef struct { char *s; size_t len, cap; } Buf;

static void addv(Buf *b, const char *fmt, va_list ap)
{
    va_list aq;
    int n;

    va_copy(aq, ap);
    n = vsnprintf(NULL, 0, fmt, aq);
    va_end(aq);
    if (b->len + (size_t)n + 1 > b->cap) {
        b->cap = (b->len + (size_t)n + 1) * 2;
        b->s = realloc(b->s, b->cap);
        if (b->s == NULL)
            exit(2);
    }
    vsnprintf(b->s + b->len, (size_t)n + 1, fmt, ap);
    b->len += (size_t)n;
}

static void add(Buf *b, const char *fmt, ...)
{
    va_list ap;

    va_start(ap, fmt);
    addv(b, fmt, ap);
    va_end(ap);
}

static char *fmt(const char *f, ...)
{
    Buf b = { 0 };
    va_list ap;

    va_start(ap, f);
    addv(&b, f, ap);
    va_end(ap);
    return b.s;
}

/* ---- types ---- */

/* The type of an expression; a char is read as an int, as C reads it */
enum { TL, TI, TUL, TU, TD, NT };
static const char *cty[] = { "long", "int", "unsigned long", "unsigned", "double" };
static const char *ckname[] = { "l", "i", "", "", "" };
static int is_signed(int t) { return t == TL || t == TI; }

/* Argument kinds: the same numbers as learnagree's A_ */
enum { A_NONE, A_I32, A_I64, A_U32, A_U64, A_U8, A_I8, A_TEXT, A_BUF, A_ARR, A_OUT, A_ITEMS,
       A_LIST, A_F64, A_N64, A_N16 };
enum { R_NONE, R_I32, R_I64, R_U32, R_U64, R_PTR_BUF, R_F64, R_ITEM };

typedef struct {
    char name[16];
    int ty;             /* as an expression */
    int set;            /* may be assigned to */
} Var;

/* What the function being written has */
static Var vars[64];
static int nvars;
static const char *arr, *arrn, *text, *items, *itemsn, *list;
static int arr_rw, items_rw;
static int loops, depth, nlocals, budget;
static const char *walk_i, *walk_q;     /* the index of the loop over a, s or it; the node */
static int retty;               /* NT for void */
static int mt;                  /* the function's main type: most of its values are this */

/* A type for a new value: mostly the main one */
static int some_type(void) { return chance(75) ? mt : pick(NT); }

/* The functions written so far, for calls: only those with numbers alone */
typedef struct {
    int ret;
    int nargs, args[4];
} Fn;
static Fn fns[2000];
static int scalar_fn[2000];

/* ---- expressions: each written twice, plain and checked ---- */

typedef struct { char *p, *k; } E;

static E e2(char *p, char *k) { E e = { p, k }; return e; }
static char *dup(const char *s) { return fmt("%s", s); }
static E e1(char *p) { return e2(p, dup(p)); }

static E expr(int t, int d);
static E cond(int d);

static const char *konst(int t)
{
    static const char *l[] = { "0L", "1L", "2L", "3L", "7L", "10L", "100L", "-1L", "-5L", "1000L",
                               "123456789L", "4000000000L", "-77L" };
    static const char *i[] = { "0", "1", "2", "3", "7", "10", "100", "-1", "-5", "1000",
                               "65535", "-77" };
    static const char *ul[] = { "0UL", "1UL", "2UL", "10UL", "255UL", "4096UL",
                                "18446744073709551615UL", "12345678901UL" };
    static const char *u[] = { "0U", "1U", "3U", "10U", "255U", "65536U", "4294967295U" };
    /* a decimal constant other than 0 is a global in gcc's code: now and then */
    static const char *dd[] = { "0.0", "0.0", "0.0", "0.0", "0.0", "0.0", "1.5" };

    switch (t) {
    case TL: return l[pick(13)];
    case TI: return i[pick(12)];
    case TUL: return ul[pick(8)];
    case TU: return u[pick(7)];
    }
    return dd[pick(7)];
}

/* An index that is always in the array: a loop's own, or a number masked */
static E index_of(int size)
{
    E e;

    if (walk_i != NULL && chance(70) && size == 64 && arrn != NULL)
        return e1(dup(walk_i));
    e = expr(pick(2) ? TI : TL, 2);
    return e2(fmt("(%s & %d)", e.p, size - 1), fmt("(%s & %d)", e.k, size - 1));
}

static E leaf(int t)
{
    int tries;

    for (tries = 0; tries < 6; tries++) {
        int w = pick(10);

        if (w < 5 && nvars > 0) {
            Var *v = &vars[pick(nvars)];

            if (v->ty == t)
                return e1(dup(v->name));
            if ((t == TD || v->ty != TD) && chance(15))
                return e1(fmt("(%s)%s", cty[t], v->name));
            if (v->ty == TD && (t == TL || t == TI) && chance(10))
                return e2(fmt("(%s)%s", cty[t], v->name), fmt("ck_d2%s(%s)", ckname[t], v->name));
        } else if (w == 5 && arr != NULL && t != TD) {
            E i = index_of(64);

            return e2(fmt("%s%s[%s]", t == TI ? "" : t == TL ? "(long)" : t == TU ? "(unsigned)"
                                                   : "(unsigned long)", arr, i.p),
                      fmt("%s%s[%s]", t == TI ? "" : t == TL ? "(long)" : t == TU ? "(unsigned)"
                                                   : "(unsigned long)", arr, i.k));
        } else if (w == 6 && text != NULL && (t == TI || t == TL) && walk_i != NULL) {
            /* the text loop's own index */
            return e1(fmt("%s%s[%s]", t == TL ? "(long)" : "", text, walk_i));
        } else if (w == 6 && text != NULL && t == TU) {
            E i = index_of(64);

            return e2(fmt("(unsigned)(unsigned char)%s[%s]", text, i.p),
                      fmt("(unsigned)(unsigned char)%s[%s]", text, i.k));
        } else if (w == 7 && items != NULL) {
            E i = index_of(16);
            const char *f = t == TD ? "price" : pick(2) ? "count" : "id";

            if (walk_i != NULL && chance(70))
                i = e1(dup(walk_i));
            if (t == TD || t == TI)
                return e2(fmt("%s[%s].%s", items, i.p, f), fmt("%s[%s].%s", items, i.k, f));
            return e2(fmt("(%s)%s[%s].%s", cty[t], items, i.p, f),
                      fmt("(%s)%s[%s].%s", cty[t], items, i.k, f));
        } else if (w == 8 && walk_q != NULL && t != TD) {
            if (t == TL)
                return e1(fmt("%s->value", walk_q));
            return e1(fmt("(%s)%s->value", cty[t], walk_q));
        }
    }
    return e1(dup(konst(t)));
}

static E bin(const char *op, const char *ck, int t, E a, E b)
{
    if (ck != NULL && is_signed(t))
        return e2(fmt("(%s %s %s)", a.p, op, b.p), fmt("ck_%s_%s(%s, %s)", ck, ckname[t], a.k, b.k));
    return e2(fmt("(%s %s %s)", a.p, op, b.p), fmt("(%s %s %s)", a.k, op, b.k));
}

/* A call to one of the functions written before, with numbers alone */
static int callee(int t)
{
    int k, n = 0, c[2000];

    for (k = 0; scalar_fn[k] != 0; k++)
        if (fns[scalar_fn[k] - 1].ret == t)
            c[n++] = scalar_fn[k] - 1;
    return n == 0 ? -1 : c[pick(n)];
}

static int arg_ty(int kind)
{
    switch (kind) {
    case A_I64: case A_N64: case A_N16: return TL;
    case A_U64: return TUL;
    case A_U32: return TU;
    case A_F64: return TD;
    }
    return TI;                          /* int, and a char given an int */
}

static E expr(int t, int d)
{
    int w = d <= 0 ? 0 : pick(20);
    E a, b;

    if (w < 6)
        return leaf(t);
    if (t == TD) {
        a = expr(TD, d - 1);
        if (w < 13) {
            static const char *ops[] = { "+", "-", "*", "/" };

            b = expr(TD, d - 1);
            return bin(ops[pick(4)], NULL, t, a, b);
        }
        if (w < 16) {
            static const char *f[] = { "sqrt", "fabs", "floor" };
            const char *g = f[pick(3)];

            return e2(fmt("%s(%s)", g, a.p), fmt("%s(%s)", g, a.k));
        }
        if (w < 17)
            return e2(fmt("-(%s)", a.p), fmt("-(%s)", a.k));
    } else {
        if (w < 9) {
            static const char *ops[] = { "+", "-", "*" };
            static const char *ck[] = { "add", "sub", "mul" };
            int o = pick(3);

            return bin(ops[o], ck[o], t, expr(t, d - 1), expr(t, d - 1));
        }
        if (w < 11) {
            static const char *ops[] = { "&", "|", "^" };

            return bin(ops[pick(3)], NULL, t, expr(t, d - 1), expr(t, d - 1));
        }
        if (w < 12) {
            /* by a constant that is not 0 or -1: always defined */
            static const char *c[] = { "2", "3", "5", "7", "10", "16", "1000", "-3" };
            const char *k = c[pick(is_signed(t) ? 8 : 7)];

            if (t == TL)
                k = fmt("%sL", k);
            const char *op = pick(2) ? "/" : "%";

            a = expr(t, d - 1);
            if (t == TUL || t == TU)
                k = fmt("%s%s", k, t == TUL ? "UL" : "U");
            return e2(fmt("(%s %s %s)", a.p, op, k), fmt("(%s %s %s)", a.k, op, k));
        }
        if (w < 13) {
            /* by a number: idiv, or div */
            const char *op = pick(2) ? "/" : "%";

            a = expr(t, d - 1);
            b = expr(t, d - 1);
            return e2(fmt("(%s %s %s)", a.p, op, b.p),
                      fmt("ck_%s_%s(%s, %s)", *op == '/' ? "div" : "mod",
                          is_signed(t) ? ckname[t] : t == TU ? "u" : "ul", a.k, b.k));
        }
        if (w < 15) {
            int bits = t == TL || t == TUL ? 64 : 32;
            int k = pick(bits);

            a = expr(t, d - 1);
            if (pick(2))
                return e2(fmt("(%s >> %d)", a.p, k), fmt("(%s >> %d)", a.k, k));
            if (is_signed(t))
                return e2(fmt("(%s << %d)", a.p, k), fmt("ck_shl_%s(%s, %d)", ckname[t], a.k, k));
            return e2(fmt("(%s << %d)", a.p, k), fmt("(%s << %d)", a.k, k));
        }
        if (w < 16) {
            a = expr(t, d - 1);
            if (pick(2))
                return e2(fmt("~(%s)", a.p), fmt("~(%s)", a.k));
            if (is_signed(t))
                return e2(fmt("-(%s)", a.p), fmt("ck_neg_%s(%s)", ckname[t], a.k));
            return e2(fmt("-(%s)", a.p), fmt("-(%s)", a.k));
        }
        if (w < 17 && t == TI) {
            /* a compare, as a number */
            E c = cond(d - 1);

            return e2(fmt("(%s)", c.p), fmt("(%s)", c.k));
        }
        if (w < 18 && is_signed(t)) {
            const char *f = t == TL ? "labs" : "abs";

            a = expr(t, d - 1);
            return e2(fmt("%s(%s)", f, a.p), fmt("ck_%s(%s)", f, a.k));
        }
        if (w < 18 && t == TUL && text != NULL)
            return e1(fmt("strlen(%s)", text));
    }
    if (w < 19 || chance(50)) {
        E c = cond(d - 1);

        a = expr(t, d - 1);
        b = expr(t, d - 1);
        return e2(fmt("(%s ? %s : %s)", c.p, a.p, b.p), fmt("(%s ? %s : %s)", c.k, a.k, b.k));
    }
    {
        int f = callee(t), j;
        Buf p = { 0 }, k = { 0 };

        if (f < 0)
            return leaf(t);
        add(&p, "r%03d(", f + 1);
        add(&k, "r%03d_ck(", f + 1);
        for (j = 0; j < fns[f].nargs; j++) {
            int at = arg_ty(fns[f].args[j]);
            E x = expr(at, d - 2);

            if (fns[f].args[j] == A_U8 || fns[f].args[j] == A_I8) {
                const char *ct = fns[f].args[j] == A_U8 ? "unsigned char" : "signed char";

                x = e2(fmt("(%s)%s", ct, x.p), fmt("(%s)%s", ct, x.k));
            }
            add(&p, "%s%s", j ? ", " : "", x.p);
            add(&k, "%s%s", j ? ", " : "", x.k);
        }
        add(&p, ")");
        add(&k, ")");
        return e2(p.s, k.s);
    }
}

static E cond(int d)
{
    int w = d <= 0 ? pick(6) : pick(10), t = some_type();
    E a, b;

    if (t == TD && pick(2))
        t = TL;
    if (w < 6) {
        static const char *ops[] = { "<", "<=", ">", ">=", "==", "!=" };
        const char *op = ops[pick(6)];

        a = expr(t, d - 1);
        b = chance(40) ? e1(dup(t == TD ? "0.0" : t == TL ? "0L" : t == TUL ? "0UL" : t == TU ? "0U" : "0")) : expr(t, d - 1);
        return e2(fmt("%s %s %s", a.p, op, b.p), fmt("%s %s %s", a.k, op, b.k));
    }
    if (w < 7 && t != TD) {
        int m = 1 << pick(5);

        a = expr(t, d - 1);
        return e2(fmt("(%s & %d)", a.p, m), fmt("(%s & %d)", a.k, m));
    }
    if (w < 9) {
        const char *op = pick(2) ? "&&" : "||";

        a = cond(d - 1);
        b = cond(d - 1);
        return e2(fmt("(%s) %s (%s)", a.p, op, b.p), fmt("(%s) %s (%s)", a.k, op, b.k));
    }
    a = cond(d - 1);
    return e2(fmt("!(%s)", a.p), fmt("!(%s)", a.k));
}

/* ---- statements, written to both bodies ---- */

static Buf P, K;

static void ind(void)
{
    add(&P, "%*s", 4 * depth, "");
    add(&K, "%*s", 4 * depth, "");
}

static void line(E e, const char *before, const char *after)
{
    ind();
    add(&P, "%s%s%s\n", before, e.p, after);
    add(&K, "%s%s%s\n", before, e.k, after);
}

static void plain(const char *s)
{
    ind();
    add(&P, "%s\n", s);
    add(&K, "%s\n", s);
}

static void stmts(int n);

static Var *assignable(void)
{
    int k, c[64], n = 0;

    for (k = 0; k < nvars; k++)
        if (vars[k].set)
            c[n++] = k;
    return n == 0 ? NULL : &vars[c[pick(n)]];
}

static void block(int n)
{
    int keep = nvars;

    depth++;
    stmts(n);
    depth--;
    nvars = keep;
}

static void stmt(void)
{
    int simple = budget <= 0 || depth > 4;
    int w = pick(simple ? 7 : 20);
    Var *v;

    budget--;
    if ((simple || w < 3) && assignable() == NULL) {
        /* nothing to assign to: a variable of the function's own */
        int t = some_type(), keep = depth;

        v = &vars[nvars++];
        snprintf(v->name, sizeof v->name, "x%d", ++nlocals);
        v->ty = t;
        v->set = 1;
        line(expr(t, 2), fmt("%s %s = ", cty[t], v->name), ";");
        (void)keep;
        return;
    }
    if (w < 3 && depth == 1 && nlocals < 4) {
        int t = some_type();
        E e = expr(t, 2);

        v = &vars[nvars++];
        snprintf(v->name, sizeof v->name, "x%d", ++nlocals);
        v->ty = t;
        v->set = 1;
        line(e, fmt("%s %s = ", cty[t], v->name), ";");
        return;
    }
    if (w < 7 && (v = assignable()) != NULL) {
        int op = pick(4);
        E e = expr(v->ty, 2);

        if (op == 0 || v->ty == TD)
            line(e, fmt("%s %s ", v->name, op == 0 ? "=" : op == 1 ? "+=" : op == 2 ? "-=" : "*="),
                 ";");
        else if (!is_signed(v->ty))
            line(e, fmt("%s %s ", v->name, op == 1 ? "+=" : op == 2 ? "^=" : "|="), ";");
        else {
            const char *ck = op == 1 ? "add" : op == 2 ? "sub" : "mul";

            ind();
            add(&P, "%s %s= %s;\n", v->name, op == 1 ? "+" : op == 2 ? "-" : "*", e.p);
            add(&K, "%s = ck_%s_%s(%s, %s);\n", v->name, ck, ckname[v->ty], v->name, e.k);
        }
        return;
    }
    if (w < 8 && arr != NULL && arr_rw) {
        E i = index_of(64), e = expr(TI, 2);

        ind();
        add(&P, "%s[%s] = %s;\n", arr, i.p, e.p);
        add(&K, "%s[%s] = %s;\n", arr, i.k, e.k);
        return;
    }
    if (w < 8 && items != NULL && items_rw) {
        E i = index_of(16), e = expr(TI, 2);

        ind();
        add(&P, "%s[%s].count = %s;\n", items, i.p, e.p);
        add(&K, "%s[%s].count = %s;\n", items, i.k, e.k);
        return;
    }
    if (w < 12) {
        E c = cond(2);

        line(c, "if (", ") {");
        block(1 + pick(2));
        if (chance(40)) {
            plain("} else {");
            block(1 + pick(2));
        }
        plain("}");
        return;
    }
    if (w < 13 && retty != NT) {
        E c = cond(2), e = expr(retty, 2);

        line(c, "if (", ")");
        depth++;
        line(e, "return ", ";");
        depth--;
        return;
    }
    if (w < 16 && loops < 2) {
        int kind = pick(5), l = ++loops, keep = nvars;
        int was_rw = arr_rw;

        if (kind == 0 && arrn != NULL && loops == 1) {
            plain(fmt("for (long i%d = 0; i%d < %s; i%d++) {", l, l, arrn, l));
            walk_i = "i1";
        } else if (kind == 1 && text != NULL && loops == 1) {
            plain(fmt("for (long i%d = 0; %s[i%d] != 0; i%d++) {", l, text, l, l));
            walk_i = "i1";
        } else if (kind == 2 && list != NULL && loops == 1) {
            plain(fmt("for (const struct node *q%d = %s; q%d != 0; q%d = q%d->next) {", l, list, l,
                      l, l));
            walk_q = "q1";
        } else if (kind == 3 && itemsn != NULL && loops == 1) {
            plain(fmt("for (long i%d = 0; i%d < %s; i%d++) {", l, l, itemsn, l));
            walk_i = "i1";
        } else if (kind == 4) {
            /* a number that shrinks */
            E e = expr(TUL, 2);
            int u = ++nlocals;

            line(e, fmt("unsigned long u%d = ", u), ";");
            plain(fmt("while (u%d != 0) {", u));
            v = &vars[nvars++];
            snprintf(v->name, sizeof v->name, "u%d", u);
            v->ty = TUL;
            v->set = 0;
            depth++;
            stmts(1 + pick(2));
            plain(fmt("u%d %s;", u, pick(2) ? ">>= 1" : pick(2) ? "/= 10" : ">>= 3"));
            depth--;
            plain("}");
            nvars = keep;
            loops--;
            return;
        } else {
            plain(fmt("for (int i%d = 0; i%d < %d; i%d++) {", l, l, 1 + pick(12), l));
            v = &vars[nvars++];
            snprintf(v->name, sizeof v->name, "i%d", l);
            v->ty = TI;
            v->set = 0;
        }
        if (kind == 0 || kind == 1 || kind == 3) {
            v = &vars[nvars++];
            snprintf(v->name, sizeof v->name, "i%d", l);
            v->ty = TL;
            v->set = 0;
        }
        block(1 + pick(3));
        if (chance(30)) {
            E c = cond(1);

            depth++;
            line(c, "if (", pick(2) ? ") break;" : ") continue;");
            depth--;
        }
        plain("}");
        nvars = keep;
        arr_rw = was_rw;
        if (loops == 1)
            walk_i = walk_q = NULL;
        loops--;
        return;
    }
    if (w < 18) {
        int c, ncase = 1 + pick(4), used[16] = { 0 };
        E e = expr(TI, 2);

        if (pick(2))
            line(e, "switch (", " & 7) {");
        else
            line(e, "switch (", ") {");
        for (c = 0; c < ncase; c++) {
            int k;

            do
                k = pick(12) - 2;
            while (used[k + 2]);
            used[k + 2] = 1;
            if (chance(80) || c == ncase - 1) {
                plain(fmt("case %d: {", k));
                block(1);
                if (chance(80))
                    plain("    break;");
                plain("}");
            } else {
                plain(fmt("case %d:", k));
            }
        }
        if (chance(60)) {
            plain("default: {");
            block(1);
            plain("}");
        }
        plain("}");
        return;
    }
    stmt();
}

static void stmts(int n)
{
    while (n-- > 0)
        stmt();
}

/* ---- a copy, a change of what was copied, and a use of the copy ---- */

static int copies;              /* the word on the command line */

static Var *new_var(int t)
{
    Var *v = &vars[nvars++];

    snprintf(v->name, sizeof v->name, "x%d", ++nlocals);
    v->ty = t;
    v->set = 1;
    return v;
}

/* v changes, by one step or two that gcc does in place */
static void change(Var *v)
{
    int steps = 1 + pick(2);

    while (steps-- > 0) {
        static const char *masks[] = { "~255", "~65535", "~240", "255", "65535" };
        int op = pick(8);
        E e = e1(dup(konst(v->ty)));

        if (chance(50)) {
            Var *o = &vars[pick(nvars)];

            if (o->ty == v->ty)
                e = e1(dup(o->name));
        }
        if (op == 0)
            line(e1(fmt("%d", 1 + pick(5))), fmt("%s >>= ", v->name), ";");
        else if (op == 1)
            line(e, fmt("%s ^= ", v->name), ";");
        else if (op == 2)
            line(e1(dup(v->name)), fmt("%s = ~", v->name), ";");
        else if (op == 6)               /* gcc writes only a part of the register */
            line(e1(dup(masks[pick(5)])), fmt("%s &= ", v->name), ";");
        else if (op == 7 && !is_signed(v->ty))
            line(e1(fmt("%d", 1 + pick(24))), fmt("%s <<= ", v->name), ";");
        else if (!is_signed(v->ty))
            line(e, fmt("%s %s ", v->name, op == 3 ? "+=" : op == 4 ? "-=" : "*="), ";");
        else {
            const char *ck = op == 3 ? "add" : op == 4 ? "sub" : "mul";

            ind();
            add(&P, "%s %s= %s;\n", v->name, op == 3 ? "+" : op == 4 ? "-" : "*", e.p);
            add(&K, "%s = ck_%s_%s(%s, %s);\n", v->name, ck, ckname[v->ty], v->name, e.k);
        }
    }
}

static void copied(void)
{
    Var *v = assignable(), *copy;
    const char *was;
    int t, index;
    E use;

    if (v == NULL || v->ty == TD || nlocals > 8)
        return;
    t = v->ty;
    index = items != NULL && t == TL && chance(80);
    if (index)
        plain(fmt("%s &= 15;", v->name));
    was = dup(v->name);
    copy = new_var(t);
    line(e1(dup(was)), fmt("%s %s = ", cty[t], copy->name), ";");
    if (index && pick(2)) {             /* read before the change too */
        Var *x = new_var(TD);

        line(e1(fmt("%s[%s].price", items, copy->name)), fmt("double %s = ", x->name), ";");
    }
    change(v);
    if (index) {
        const char *field = pick(2) ? "price" : pick(2) ? "count" : "id";
        int ft = *field == 'p' ? TD : TI;

        use = e1(fmt("%s[%s].%s", items, copy->name, field));
        t = ft;
    } else if (t == TI && chance(40)) { /* zeros above a signed number, not its sign */
        static const char *ops[] = { "^", "&", "|" };
        E wide = e1(fmt("(long)(unsigned)%s", pick(2) ? copy->name : was));

        t = TL;
        use = bin(ops[pick(3)], NULL, t, wide, leaf(t));
        if (chance(30))
            use = e1(dup(wide.p));
    } else if (chance(25) && is_signed(t)) {
        const char *f = t == TL ? "labs" : "abs";

        use = e2(fmt("%s(%s)", f, copy->name), fmt("ck_%s(%s)", f, copy->name));
    } else {
        const char *op = pick(2) ? "/" : "%";
        E by = chance(60) ? leaf(t) : e1(dup(konst(t)));

        use = e2(fmt("(%s %s %s)", copy->name, op, by.p),
                 fmt("ck_%s_%s(%s, %s)", *op == '/' ? "div" : "mod",
                     is_signed(t) ? ckname[t] : t == TU ? "u" : "ul", copy->name, by.k));
    }
    if (t != TD)                        /* and what it was copied from */
        use = e2(fmt("%s ^ (%s)%s", use.p, cty[t], was), fmt("%s ^ (%s)%s", use.k, cty[t], was));
    v = new_var(t);
    line(use, fmt("%s %s = ", cty[t], v->name), ";");
}

/* one such copy or two, or one in a loop, whose results leave it by a variable */
static void copied_some(void)
{
    if (chance(30) && assignable() != NULL) {
        Var *v = assignable();
        int keep = nvars, l = ++loops;

        plain(fmt("for (int i%d = 0; i%d < %d; i%d++) {", l, l, 1 + pick(6), l));
        depth++;
        copied();
        if (nvars > keep && v->ty != TD && vars[nvars - 1].ty != TD)
            line(e1(fmt("(%s)%s", cty[v->ty], vars[nvars - 1].name)), fmt("%s ^= ", v->name), ";");
        depth--;
        plain("}");
        nvars = keep;
        loops--;
    } else {
        copied();
        if (pick(2))
            copied();
    }
}

/* ---- a whole function ---- */

static const char *ckind_c(int kind)
{
    switch (kind) {
    case A_I32: return "int";
    case A_I64: case A_N64: case A_N16: return "long";
    case A_U32: return "unsigned";
    case A_U64: return "unsigned long";
    case A_U8: return "unsigned char";
    case A_I8: return "signed char";
    case A_F64: return "double";
    }
    return "?";
}

static int scalar_kind(void)
{
    static const int k[] = { A_I64, A_I64, A_I32, A_I32, A_U64, A_U32, A_U8, A_I8, A_F64 };

    return k[pick(9)];
}

static void function(int no, FILE *c, Buf *twins, Buf *wraps, Buf *table)
{
    static const int rets[] = { TL, TL, TI, TI, TUL, TU, TD, NT };
    int shape = pick(20), args[4], nargs = 0, j;
    const char *names[4];
    char *sig, *sigk;
    Buf s = { 0 }, call = { 0 };

    nvars = nlocals = loops = 0;
    depth = 1;
    arr = arrn = text = items = itemsn = list = walk_i = walk_q = NULL;
    arr_rw = items_rw = 0;
    retty = rets[pick(8)];
    mt = retty != NT && chance(60) ? retty : pick(NT);
    budget = 1 + pick(4);
    P.len = K.len = 0;
    if (P.s != NULL)
        P.s[0] = K.s[0] = '\0';

    if (shape < 4) {
        arr = "a";
        arrn = "n";
        arr_rw = pick(3) != 0;
        args[nargs] = A_ARR, names[nargs++] = "a";
        args[nargs] = A_N64, names[nargs++] = "n";
    } else if (shape < 6) {
        text = "s";
        args[nargs] = A_TEXT, names[nargs++] = "s";
    } else if (shape < 8) {
        items = "it";
        itemsn = "n";
        items_rw = pick(2);
        args[nargs] = A_ITEMS, names[nargs++] = "it";
        args[nargs] = A_N16, names[nargs++] = "n";
    } else if (shape < 10) {
        list = "p";
        args[nargs] = A_LIST, names[nargs++] = "p";
    }
    {
        static const char *sn[] = { "b", "c", "d" };
        int extra = (nargs > 0 ? pick(2) : 1 + pick(3)), x;

        for (x = 0; x < extra; x++) {
            static const int of[] = { A_I64, A_I32, A_U64, A_U32, A_F64 };
            int kind = chance(60) ? of[mt] : scalar_kind();

            if (kind == A_I32 && chance(20))
                kind = pick(2) ? A_U8 : A_I8;

            args[nargs] = kind, names[nargs++] = sn[x];
        }
    }
    /* the parameters are variables too */
    for (j = 0; j < nargs; j++) {
        int kind = args[j];
        Var *v;

        if (kind == A_ARR || kind == A_TEXT || kind == A_ITEMS || kind == A_LIST)
            continue;
        v = &vars[nvars++];
        snprintf(v->name, sizeof v->name, "%s", names[j]);
        v->ty = arg_ty(kind);
        v->set = kind != A_U8 && kind != A_I8 && kind != A_N64 && kind != A_N16;
    }
    {
        int x, nx = 1 + pick(2);

        for (x = 0; x < nx; x++) {
            int t = some_type();
            Var *v;
            E e = expr(t, 2);

            v = &vars[nvars++];
            snprintf(v->name, sizeof v->name, "x%d", ++nlocals);
            v->ty = t;
            v->set = 1;
            line(e, fmt("%s %s = ", cty[t], v->name), ";");
        }
    }
    if (copies)
        copied_some();
    if (!copies || chance(30))
        stmts(1 + pick(2));
    if (retty != NT) {
        /* the answer reads every variable of the function's own */
        E e = expr(retty, 2);
        int k;

        for (k = 0; k < nvars; k++) {
            Var *v = &vars[k];
            const char *op = retty == TD ? "+" : "^";

            if (v->name[0] != 'x')
                continue;
            if (v->ty == retty)
                e = e2(fmt("%s %s %s", e.p, op, v->name), fmt("%s %s %s", e.k, op, v->name));
            else if (v->ty == TD)
                e = e2(fmt("%s %s (%s)(%s > 0.0)", e.p, op, cty[retty], v->name),
                       fmt("%s %s (%s)(%s > 0.0)", e.k, op, cty[retty], v->name));
            else
                e = e2(fmt("%s %s (%s)%s", e.p, op, cty[retty], v->name),
                       fmt("%s %s (%s)%s", e.k, op, cty[retty], v->name));
        }
        line(e, "return ", ";");
    }

    for (j = 0; j < nargs; j++) {
        int kind = args[j];
        const char *t = kind == A_ARR ? (arr_rw ? "int *" : "const int *")
                      : kind == A_TEXT ? "const char *"
                      : kind == A_ITEMS ? (items_rw ? "struct item *" : "const struct item *")
                      : kind == A_LIST ? "const struct node *" : NULL;

        if (t != NULL)
            add(&s, "%s%s%s", j ? ", " : "", t, names[j]);
        else
            add(&s, "%s%s %s", j ? ", " : "", ckind_c(kind), names[j]);
    }
    sig = fmt("%s r%03d(%s)", retty == NT ? "void" : cty[retty], no, s.s);
    sigk = fmt("static %s r%03d_ck(%s)", retty == NT ? "void" : cty[retty], no, s.s);
    fprintf(c, "\n%s\n{\n%s}\n", sig, P.s);
    add(twins, "\n%s\n{\n%s}\n", sigk, K.s);

    /* the call from an Input */
    for (j = 0; j < nargs; j++) {
        int kind = args[j];
        const char *x = kind == A_ARR ? fmt("in->arr[%d]", j)
                      : kind == A_TEXT ? fmt("in->text[%d]", j)
                      : kind == A_ITEMS ? fmt("(struct item *)in->arr[%d]", j)
                      : kind == A_LIST ? fmt("list_arg(in, %d)", j)
                      : kind == A_F64 ? fmt("num_d(in, %d)", j)
                      : fmt("(%s)in->num[%d]", ckind_c(kind), j);

        add(&call, "%s%s", j ? ", " : "", x);
    }
    add(wraps, "\nstatic void w%03d(Input *in, int ck, long *r, unsigned long *ur)\n{\n", no);
    if (retty == NT)
        add(wraps, "    (void)r, (void)ur;\n    if (ck) r%03d_ck(%s); else r%03d(%s);\n", no,
            call.s, no, call.s);
    else if (retty == TD)
        add(wraps, "    double d = ck ? r%03d_ck(%s) : r%03d(%s);\n\n    (void)r;\n"
                   "    memcpy(ur, &d, 8);\n", no, call.s, no, call.s);
    else if (is_signed(retty))
        add(wraps, "    (void)ur;\n    *r = ck ? r%03d_ck(%s) : r%03d(%s);\n", no, call.s, no, call.s);
    else
        add(wraps, "    (void)r;\n    *ur = ck ? r%03d_ck(%s) : r%03d(%s);\n", no, call.s, no, call.s);
    add(wraps, "}\n");
    add(table, "    { \"rnd\", \"r%03d\", %s, {", no,
        retty == TL ? "R_I64" : retty == TI ? "R_I32" : retty == TUL ? "R_U64"
        : retty == TU ? "R_U32" : retty == TD ? "R_F64" : "R_NONE");
    for (j = 0; j < nargs; j++) {
        static const char *an[] = { "A_NONE", "A_I32", "A_I64", "A_U32", "A_U64", "A_U8", "A_I8",
                                    "A_TEXT", "A_BUF", "A_ARR", "A_OUT", "A_ITEMS", "A_LIST",
                                    "A_F64", "A_N64", "A_N16" };

        add(table, "%s %s", j ? "," : "", an[args[j]]);
    }
    add(table, " }, w%03d },\n", no);

    fns[no - 1].ret = retty;
    fns[no - 1].nargs = nargs;
    memcpy(fns[no - 1].args, args, sizeof args);
    {
        int only = 1, k;

        for (j = 0; j < nargs; j++)
            only &= args[j] != A_ARR && args[j] != A_TEXT && args[j] != A_ITEMS && args[j] != A_LIST
                    && args[j] != A_N64 && args[j] != A_N16;
        if (only && retty != NT) {
            for (k = 0; scalar_fn[k] != 0; k++)
                ;
            scalar_fn[k] = no;
        }
    }
    free(sig);
    free(sigk);
}

static const char checks[] =
    "/* the twins' steps: each sets cg_ub where C has no defined answer */\n"
    "static int cg_ub;\n\n"
    "static long ck_add_l(long a, long b) { long r; if (__builtin_add_overflow(a, b, &r)) cg_ub = 1; return r; }\n"
    "static long ck_sub_l(long a, long b) { long r; if (__builtin_sub_overflow(a, b, &r)) cg_ub = 1; return r; }\n"
    "static long ck_mul_l(long a, long b) { long r; if (__builtin_mul_overflow(a, b, &r)) cg_ub = 1; return r; }\n"
    "static int ck_add_i(int a, int b) { int r; if (__builtin_add_overflow(a, b, &r)) cg_ub = 1; return r; }\n"
    "static int ck_sub_i(int a, int b) { int r; if (__builtin_sub_overflow(a, b, &r)) cg_ub = 1; return r; }\n"
    "static int ck_mul_i(int a, int b) { int r; if (__builtin_mul_overflow(a, b, &r)) cg_ub = 1; return r; }\n"
    "static long ck_neg_l(long a) { if (a == LONG_MIN) { cg_ub = 1; return a; } return -a; }\n"
    "static int ck_neg_i(int a) { if (a == INT_MIN) { cg_ub = 1; return a; } return -a; }\n"
    "static long ck_labs(long a) { return a < 0 ? ck_neg_l(a) : a; }\n"
    "static int ck_abs(int a) { return a < 0 ? ck_neg_i(a) : a; }\n"
    "static long ck_shl_l(long a, int k) { if (a < 0 || (k > 0 && (unsigned long)a >> (63 - k) != 0)) { cg_ub = 1; return 0; } return a << k; }\n"
    "static int ck_shl_i(int a, int k) { if (a < 0 || (k > 0 && (unsigned)a >> (31 - k) != 0)) { cg_ub = 1; return 0; } return a << k; }\n"
    "static long ck_div_l(long a, long b) { if (b == 0 || (a == LONG_MIN && b == -1)) { cg_ub = 1; return 0; } return a / b; }\n"
    "static long ck_mod_l(long a, long b) { if (b == 0 || (a == LONG_MIN && b == -1)) { cg_ub = 1; return 0; } return a % b; }\n"
    "static int ck_div_i(int a, int b) { if (b == 0 || (a == INT_MIN && b == -1)) { cg_ub = 1; return 0; } return a / b; }\n"
    "static int ck_mod_i(int a, int b) { if (b == 0 || (a == INT_MIN && b == -1)) { cg_ub = 1; return 0; } return a % b; }\n"
    "static unsigned long ck_div_ul(unsigned long a, unsigned long b) { if (b == 0) { cg_ub = 1; return 0; } return a / b; }\n"
    "static unsigned long ck_mod_ul(unsigned long a, unsigned long b) { if (b == 0) { cg_ub = 1; return 0; } return a % b; }\n"
    "static unsigned ck_div_u(unsigned a, unsigned b) { if (b == 0) { cg_ub = 1; return 0; } return a / b; }\n"
    "static unsigned ck_mod_u(unsigned a, unsigned b) { if (b == 0) { cg_ub = 1; return 0; } return a % b; }\n"
    "/* a decimal into a whole number: only one that fits */\n"
    "static long ck_d2l(double d) { if (!(d > -9223372036854775808.0 && d < 9223372036854775808.0)) { cg_ub = 1; return 0; } return (long)d; }\n"
    "static int ck_d2i(double d) { if (!(d > -2147483649.0 && d < 2147483648.0)) { cg_ub = 1; return 0; } return (int)d; }\n";

int main(int argc, char **argv)
{
    const char *dir;
    int count = 500, no;
    char path[1000];
    FILE *c, *w;
    Buf twins = { 0 }, wraps = { 0 }, table = { 0 };

    if (argc < 2) {
        fprintf(stderr, "usage: cgen DIR [COUNT [SEED [copies]]]\n");
        return 2;
    }
    dir = argv[1];
    if (argc > 2)
        count = atoi(argv[2]);
    if (argc > 3)
        seed = strtoull(argv[3], NULL, 0);
    copies = argc > 4 && strcmp(argv[4], "copies") == 0;
    if (argc > 4 && !copies) {
        fprintf(stderr, "cgen: %s is not \"copies\"\n", argv[4]);
        return 2;
    }
    if (count < 1 || count > 1999 || seed == 0) {
        fprintf(stderr, "cgen: COUNT from 1 to 1999, and a SEED that is not 0\n");
        return 2;
    }
    snprintf(path, sizeof path, "%s/rnd.c", dir);
    c = fopen(path, "w");
    snprintf(path, sizeof path, "%s/rnd_wrap.c", dir);
    w = fopen(path, "w");
    if (c == NULL || w == NULL) {
        fprintf(stderr, "cgen: cannot write in %s\n", dir);
        return 2;
    }
    fprintf(c, "/* %d random functions for jp10 learn, written by tests/tools/cgen */\n"
               "#include <math.h>\n#include <stdlib.h>\n#include <string.h>\n\n"
               "struct item {\n    int id;\n    int count;\n    double price;\n};\n\n"
               "struct node {\n    long value;\n    struct node *next;\n};\n", count);
    add(&P, "");
    add(&K, "");
    for (no = 1; no <= count; no++)
        function(no, c, &twins, &wraps, &table);
    fprintf(w, "/* rnd.c's functions, their twins and their table: written by tests/tools/cgen */\n"
               "#include <limits.h>\n#include \"rnd.c\"\n\n%s%s\n"
               "static double num_d(Input *in, int a)\n{\n    double d;\n\n"
               "    memcpy(&d, &in->num[a], 8);\n    return d;\n}\n\n"
               "/* the list in its slot: each next the number of a node, made a pointer */\n"
               "static struct node *list_arg(Input *in, int a)\n{\n"
               "    struct node *nd = (struct node *)in->arr[a];\n"
               "    int64_t *q = (int64_t *)in->arr[a];\n    int j;\n\n"
               "    for (j = 0; j < 16; j++)\n"
               "        nd[j].next = q[2 * j + 1] < 0 ? NULL : &nd[q[2 * j + 1]];\n"
               "    return in->num[a] < 0 ? NULL : &nd[in->num[a]];\n}\n%s\n"
               "static const Spec rand_specs[] = {\n%s};\n",
            checks, twins.s, wraps.s, table.s);
    fclose(c);
    fclose(w);
    return 0;
}

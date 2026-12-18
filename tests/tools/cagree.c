/*
 * cagree.c - calls between JP10 and C get the right values (stage 8).
 *
 *   cagree DIR
 *
 * writes, for N = 1, 2 ..., three files that belong together and prints
 * how many sets it wrote:
 *
 *   DIR/cagreeN.j10   a program; it exits with the number of the first
 *                     case that went wrong, or 0
 *   DIR/cN.j10        its description file: library cN, link lib cN, and
 *                     a c line for each C function
 *   DIR/cN.c          the C functions, which the tests compile into
 *                     DIR/libcN.so
 *   DIR/cagreeN.cases one line per case, for the message
 *
 * The cases:
 *
 *   - JP10 calls a C function with 1 to 12 arguments of random types
 *     (i8 ... u64, f32, f64 and a text), so some go on the stack.  Each
 *     argument comes from a constant, a register, a stack name or a data
 *     variable.  The C function compares every argument with the value it
 *     should be, and gives back a result of a random type: the right one,
 *     or a wrong one if anything differed.  JP10 compares the result.
 *   - C calls a JP10 callback with 1 to 12 arguments in registers (up to
 *     six whole numbers or pointers and six decimals), and compares its
 *     result.  The callback compares each argument, and calls C again.
 *   - JP10 calls a C function that takes ..., with whole numbers of every
 *     size (C widens the small ones), decimals and texts, from constants
 *     and variables; C reads them with va_arg.
 *
 * Every C function also checks that the stack was lined up to 16 bytes
 * when it was called (chapter 9).  Values come from a fixed seed, with
 * the edge values of each type often.
 */
#define _POSIX_C_SOURCE 200809L    /* open_memstream */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define PROGRAMS 12
#define CASES 18

static uint64_t seed = 0x9E3779B97F4A7C15ULL;

static uint64_t rnd64(void)
{
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}

static unsigned rnd(unsigned n)
{
    return (unsigned)(rnd64() % n);
}

/* The types: JP10's name, C's, the size, and i, u, f or p (a text). */
typedef struct {
    const char *jp, *c;
    int bits;
    char kind;
} Ty;

static const Ty types[] = {
    { "i8", "int8_t", 8, 'i' },     { "i16", "int16_t", 16, 'i' },
    { "i32", "int32_t", 32, 'i' },  { "i64", "int64_t", 64, 'i' },
    { "u8", "uint8_t", 8, 'u' },    { "u16", "uint16_t", 16, 'u' },
    { "u32", "uint32_t", 32, 'u' }, { "u64", "uint64_t", 64, 'u' },
    { "f32", "float", 32, 'f' },    { "f64", "double", 64, 'f' },
    { "reads *u8", "const char *", 64, 'p' },
};
#define NTYPES ((int)(sizeof types / sizeof types[0]))
#define T_F32 8
#define T_F64 9
#define T_TEXT 10

/* A value: its bits, as the type holds them (sign-extended for i). */
typedef struct {
    int type;
    uint64_t bits;
    char text[32];      /* a text argument: its contents */
} Val;

static uint64_t whole_value(const Ty *t)
{
    uint64_t v;
    int k = (int)rnd(8);

    if (t->kind == 'i') {
        int64_t lo = t->bits == 64 ? INT64_MIN : -((int64_t)1 << (t->bits - 1));
        int64_t hi = t->bits == 64 ? INT64_MAX : ((int64_t)1 << (t->bits - 1)) - 1;

        if (k == 0) return (uint64_t)lo;
        if (k == 1) return (uint64_t)hi;
        if (k == 2) return (uint64_t)(int64_t)-1;
        if (k == 3) return 0;
        v = rnd64();
        if (t->bits < 64) {
            v &= ((uint64_t)1 << t->bits) - 1;
            if (v >> (t->bits - 1))
                v |= ~(((uint64_t)1 << t->bits) - 1);     /* sign-extend */
        }
        return v;
    }
    if (k == 0) return 0;
    if (k == 1) return t->bits == 64 ? UINT64_MAX : ((uint64_t)1 << t->bits) - 1;
    if (k == 2) return t->bits == 64 ? (uint64_t)1 << 63 : (uint64_t)1 << (t->bits - 1);
    v = rnd64();
    if (t->bits < 64)
        v &= ((uint64_t)1 << t->bits) - 1;
    return v;
}

/* A finite decimal, as bits: often a short one, sometimes any. */
static uint64_t decimal_value(int bits)
{
    static const double nice[] = { 0.0, -0.0, 1.0, -1.0, 0.5, 1.5, -2.25, 3.0e10, 1.0e-30,
                                   123.125, -0.0078125 };
    int k = (int)rnd(3);

    if (bits == 64) {
        uint64_t u;
        double d;

        if (k == 0) {
            d = nice[rnd((unsigned)(sizeof nice / sizeof nice[0]))];
            memcpy(&u, &d, 8);
            return u;
        }
        do
            u = rnd64();
        while (((u >> 52) & 0x7FF) == 0x7FF);
        return u;
    } else {
        uint32_t u;
        float f;

        if (k == 0) {
            f = (float)nice[rnd((unsigned)(sizeof nice / sizeof nice[0]))];
            memcpy(&u, &f, 4);
            return u;
        }
        do
            u = (uint32_t)rnd64();
        while (((u >> 23) & 0xFF) == 0xFF);
        return u;
    }
}

static Val random_value(int type, int n, int k)
{
    Val v;

    memset(&v, 0, sizeof v);
    v.type = type;
    if (types[type].kind == 'f')
        v.bits = decimal_value(types[type].bits);
    else if (types[type].kind == 'p' && rnd(5) != 0)
        snprintf(v.text, sizeof v.text, "t%d_%d", n, k);    /* else "": 0, a null pointer */
    else
        v.bits = whole_value(&types[type]);
    return v;
}

/* The value as JP10 writes a constant of its type. */
static const char *jp_const(const Val *v)
{
    static char buf[4][64];
    static int which;
    char *b = buf[which++ % 4];
    const Ty *t = &types[v->type];

    if (t->kind == 'f' && t->bits == 64) {
        double d;

        memcpy(&d, &v->bits, 8);
        snprintf(b, 64, "%.17e", d);
    } else if (t->kind == 'f') {
        float f;
        uint32_t u = (uint32_t)v->bits;

        memcpy(&f, &u, 4);
        snprintf(b, 64, "%.9e", (double)f);
    } else if (t->kind == 'p') {
        snprintf(b, 64, v->text[0] ? "\"%s\"" : "0", v->text);
    } else if (t->kind == 'i') {
        snprintf(b, 64, "%lld", (long long)v->bits);
    } else {
        snprintf(b, 64, "%llu", (unsigned long long)v->bits);
    }
    return b;
}

/* The value as C writes it, to compare with. */
static const char *c_const(const Val *v)
{
    static char buf[4][80];
    static int which;
    char *b = buf[which++ % 4];
    const Ty *t = &types[v->type];

    if (t->kind == 'f' && t->bits == 64)
        snprintf(b, 80, "0x%016llxULL", (unsigned long long)v->bits);
    else if (t->kind == 'f')
        snprintf(b, 80, "0x%08llxU", (unsigned long long)v->bits);
    else if (t->kind == 'p')
        snprintf(b, 80, v->text[0] ? "\"%s\"" : "NULL", v->text);
    else if (t->kind == 'i' && v->bits == (uint64_t)INT64_MIN)
        snprintf(b, 80, "(-9223372036854775807LL - 1)");
    else if (t->kind == 'i')
        snprintf(b, 80, "%lldLL", (long long)v->bits);
    else
        snprintf(b, 80, "%lluULL", (unsigned long long)v->bits);
    return b;
}

/* C: "name == value", bit for bit for decimals. */
static void c_same(FILE *c, const char *name, const Val *v)
{
    const Ty *t = &types[v->type];

    if (t->kind == 'f' && t->bits == 64)
        fprintf(c, "bits64(%s) == %s", name, c_const(v));
    else if (t->kind == 'f')
        fprintf(c, "bits32(%s) == %s", name, c_const(v));
    else if (t->kind == 'p' && !v->text[0])
        fprintf(c, "%s == NULL", name);
    else if (t->kind == 'p')
        fprintf(c, "%s != NULL && strcmp(%s, %s) == 0", name, name, c_const(v));
    else
        fprintf(c, "%s == (%s)%s", name, t->c, c_const(v));
}

/* A result type: any but a text. */
static int result_type(void)
{
    return (int)rnd(T_TEXT);
}

/* The registers a case's own names may use, besides r11 (the scratch
 * register for stack arguments) and xmm15 (the decimal scratch). */
static const char *const whole_regs[] = {
    "rbx", "rbp", "r12", "r13", "r14", "r15", "rdi", "rsi", "rdx", "rcx", "r8", "r9",
    "r10", "rax"
};
#define NWHOLE 14
static const char *const xmm_regs[] = {
    "xmm0", "xmm1", "xmm2", "xmm3", "xmm4", "xmm5", "xmm6", "xmm7", "xmm8", "xmm9",
    "xmm10", "xmm11", "xmm12", "xmm13", "xmm14"
};
#define NXMM 15

static int is_kept(const char *r)
{
    return strcmp(r, "rbx") == 0 || strcmp(r, "rbp") == 0 || strcmp(r, "r12") == 0
        || strcmp(r, "r13") == 0 || strcmp(r, "r14") == 0 || strcmp(r, "r15") == 0;
}

/* Pick an unused register from a list; NULL when none is left. */
static const char *pick_reg(const char *const *list, int n, int *used)
{
    int tries;

    for (tries = 0; tries < 50; tries++) {
        int k = (int)rnd((unsigned)n);

        if (!used[k]) {
            used[k] = 1;
            return list[k];
        }
    }
    return NULL;
}

/* The things a case writes into its function's header and body. */
typedef struct {
    char regs[2048], stack[1024], body[8192], uses[512], kept[64];
} Parts;

static void add(char *to, size_t size, const char *fmt, const char *a, const char *b,
                const char *c)
{
    size_t n = strlen(to);

    snprintf(to + n, size - n, fmt, a, b, c);
}

/*
 * One argument's source, made ready before the call: a constant, a
 * register, a stack name or a data variable.  Writes its name (or the
 * constant) into arg.
 */
static void source(FILE *data, Parts *p, int n, int k, int j, const Val *v, int *wused,
                   int *xused, char *arg, size_t size)
{
    (void)n;
    const Ty *t = &types[v->type];
    int how = (int)rnd(4);
    char name[32];

    snprintf(name, sizeof name, "a%d_%d", k, j);
    if (t->kind == 'p') {
        snprintf(arg, size, "%s", jp_const(v));
        return;
    }
    if (how == 1) {
        const char *r = t->kind == 'f' ? pick_reg(xmm_regs, NXMM, xused)
                                       : pick_reg(whole_regs, NWHOLE, wused);

        if (r == NULL) {
            how = 2;
        } else {
            add(p->regs, sizeof p->regs, "          %s %s : %s\n", r, name, t->jp);
            add(p->body, sizeof p->body, "    mov %s, %s\n", jp_const(v), name, "");
            if (is_kept(r) && strstr(p->kept, r) == NULL)
                add(p->kept, sizeof p->kept, ", %s", r, "", "");
            snprintf(arg, size, "%s", name);
            return;
        }
    }
    if (how == 2) {
        add(p->stack, sizeof p->stack, "          %s : %s\n", name, t->jp, "");
        add(p->body, sizeof p->body, "    mov %s, %s\n", jp_const(v), name, "");
        snprintf(arg, size, "%s", name);
        return;
    }
    if (how == 3) {
        snprintf(name, sizeof name, "d%d_%d", k, j);
        fprintf(data, "        %s : %s = %s\n", name, t->jp, jp_const(v));
        add(p->uses, sizeof p->uses, "%s%s", p->uses[0] ? ", " : "", name, "");
        snprintf(arg, size, "%s", name);
        return;
    }
    snprintf(arg, size, "%s", jp_const(v));
}

/* The JP10 test of a result: "if X != VALUE", bit for bit for decimals. */
static void jp_check(Parts *p, const char *name, const Val *v, int k)
{
    const Ty *t = &types[v->type];
    char line[256];

    if (t->kind == 'f') {
        snprintf(line, sizeof line, "    mov %s as u%d, bits%d\n", name, t->bits, k);
        add(p->body, sizeof p->body, "%s", line, "", "");
        snprintf(line, sizeof line, "    if bits%d != %llu { call exit(%d) }\n", k,
                 (unsigned long long)v->bits, k);
        add(p->body, sizeof p->body, "%s", line, "", "");
        snprintf(line, sizeof line, "          bits%d : u%d\n", k, t->bits);
        add(p->stack, sizeof p->stack, "%s", line, "", "");
        return;
    }
    snprintf(line, sizeof line, "    if %s != %s { call exit(%d) }\n", name, jp_const(v), k);
    add(p->body, sizeof p->body, "%s", line, "", "");
}

/* The C function's header lines, shared by every C file. */
static void c_start(FILE *c)
{
    fprintf(c, "#include <stdarg.h>\n#include <stdint.h>\n#include <string.h>\n\n"
            "static uint64_t bits64(double d) { uint64_t u; memcpy(&u, &d, 8); return u; }\n"
            "static uint32_t bits32(float f) { uint32_t u; memcpy(&u, &f, 4); return u; }\n"
            "static double d_of(uint64_t u) { double d; memcpy(&d, &u, 8); return d; }\n"
            "static float f_of(uint32_t u) { float f; memcpy(&f, &u, 4); return f; }\n\n"
            "/* Was the stack lined up to 16 bytes at the call?  At -O0 the frame\n"
            " * address is rsp after the call and push rbp: a multiple of 16. */\n"
            "#define LINED_UP (((uintptr_t)__builtin_frame_address(0) & 15) == 0)\n\n"
            "__attribute__((noinline)) int is_lined_up(void) { return LINED_UP; }\n\n");
}

/* A C expression for the value: the right one, or a wrong one. */
static void c_value(FILE *c, const Val *v, int wrong)
{
    const Ty *t = &types[v->type];

    if (t->kind == 'f' && t->bits == 64)
        fprintf(c, "d_of(%s ^ %d)", c_const(v), wrong);
    else if (t->kind == 'f')
        fprintf(c, "f_of(%s ^ %d)", c_const(v), wrong);
    else
        fprintf(c, "(%s)(%s ^ %d)", t->c, c_const(v), wrong);
}

/* Case: JP10 calls C. */
static void case_call(FILE *j, FILE *desc, FILE *c, FILE *data, FILE *cases, FILE *fns,
                      int n, int k)
{
    int nargs = 1 + (int)rnd(12), i, wused[NWHOLE] = { 0 }, xused[NXMM] = { 0 };
    int heavy = (int)rnd(4);
    Val args[12], res;
    Parts p;
    char arg[12][64], dest[32];

    memset(&p, 0, sizeof p);
    for (i = 0; i < nargs; i++) {
        int t = (int)rnd(NTYPES);

        /* sometimes all decimals or all whole numbers, to fill the stack */
        if (heavy == 0)
            t = rnd(2) ? T_F32 : T_F64;
        if (heavy == 1)
            t = (int)rnd(8);
        args[i] = random_value(t, n, k * 100 + i);
    }
    res = random_value(result_type(), n, 0);

    /* The description and the C function */
    fprintf(desc, "    public c f%d(", k);
    fprintf(c, "%s f%d(", types[res.type].c, k);
    for (i = 0; i < nargs; i++) {
        fprintf(desc, "%sa%d: %s", i ? ", " : "", i, types[args[i].type].jp);
        fprintf(c, "%s%s a%d", i ? ", " : "", types[args[i].type].c, i);
    }
    fprintf(desc, ") returns %s\n", types[res.type].jp);
    fprintf(c, ")\n{\n    int ok = LINED_UP;\n\n");
    for (i = 0; i < nargs; i++) {
        char name[16];

        snprintf(name, sizeof name, "a%d", i);
        fprintf(c, "    ok = ok && ");
        c_same(c, name, &args[i]);
        fprintf(c, ";\n");
    }
    fprintf(c, "    return ok ? ");
    c_value(c, &res, 0);
    fprintf(c, " : ");
    c_value(c, &res, 1);
    fprintf(c, ";\n}\n\n");

    /* The JP10 function: sources, the call, the result */
    for (i = 0; i < nargs; i++)
        source(data, &p, n, k, i, &args[i], wused, xused, arg[i], sizeof arg[i]);
    {
        const char *r = types[res.type].kind == 'f' ? pick_reg(xmm_regs, NXMM, xused)
                                                    : pick_reg(whole_regs, NWHOLE, wused);

        snprintf(dest, sizeof dest, "res%d", k);
        if (r != NULL && rnd(3) != 0) {
            add(p.regs, sizeof p.regs, "          %s %s : %s\n", r, dest, types[res.type].jp);
            if (is_kept(r) && strstr(p.kept, r) == NULL)
                add(p.kept, sizeof p.kept, ", %s", r, "", "");
        } else {
            add(p.stack, sizeof p.stack, "          %s : %s\n", dest, types[res.type].jp, "");
        }
    }
    {
        char head[32];

        snprintf(head, sizeof head, "    mov f%d(", k);
        add(p.body, sizeof p.body, "%s", head, "", "");
    }
    for (i = 0; i < nargs; i++)
        add(p.body, sizeof p.body, "%s%s", i ? ", " : "", arg[i], "");
    add(p.body, sizeof p.body, "), %s\n", dest, "", "");
    jp_check(&p, dest, &res, k);

    fprintf(fns, "    t%d()\n        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15%s\n",
            k, p.kept);
    if (p.uses[0])
        fprintf(fns, "        uses    %s\n", p.uses);
    fprintf(j, "function t%d {\n", k);
    if (p.regs[0])
        fprintf(j, "    regs%s", p.regs + 4);
    if (p.stack[0])
        fprintf(j, "    stack%s", p.stack + 5);
    fprintf(j, "\n%s}\n\n", p.body);
    fprintf(cases, "call f%d with %d argument%s, result %s\n", k, nargs, nargs == 1 ? "" : "s",
            types[res.type].jp);
}

/* Case: C calls a JP10 callback. */
static void case_callback(FILE *j, FILE *desc, FILE *c, FILE *cases, FILE *fns, int n, int k)
{
    static const char *const int_regs[] = { "rdi", "rsi", "rdx", "rcx", "r8", "r9" };
    int nint = 0, ndec = 0, nargs = 1 + (int)rnd(12), i;
    Val args[12], res;
    const char *reg[12];

    for (i = 0; i < nargs; i++) {
        int t = (int)rnd(NTYPES);

        if (types[t].kind == 'f' ? ndec == 6 : nint == 6)
            t = types[t].kind == 'f' ? (int)rnd(8) : (rnd(2) ? T_F32 : T_F64);
        if (types[t].kind == 'f' ? ndec == 6 : nint == 6)
            break;
        args[i] = random_value(t, n, k * 100 + i);
        if (types[t].kind == 'f') {
            static const char *const xs[] = { "xmm0", "xmm1", "xmm2", "xmm3", "xmm4", "xmm5" };

            reg[i] = xs[ndec++];
        } else {
            reg[i] = int_regs[nint++];
        }
    }
    nargs = i;
    res = random_value(result_type(), n, 0);

    /* C: the type of the callback, and the function that calls it */
    fprintf(c, "typedef %s (*cb%d_t)(", types[res.type].c, k);
    for (i = 0; i < nargs; i++)
        fprintf(c, "%s%s", i ? ", " : "", types[args[i].type].c);
    fprintf(c, ");\n\nint call%d(cb%d_t f)\n{\n    int ok = LINED_UP;\n    %s r = f(",
            k, k, types[res.type].c);
    for (i = 0; i < nargs; i++) {
        fprintf(c, "%s", i ? ", " : "");
        if (types[args[i].type].kind == 'p')
            fprintf(c, "%s", c_const(&args[i]));
        else
            c_value(c, &args[i], 0);
    }
    fprintf(c, ");\n\n    return ok && ");
    c_same(c, "r", &res);
    fprintf(c, " ? 0 : 1;\n}\n\n");
    fprintf(desc, "    public c call%d(f: callback) returns i32\n", k);

    /* JP10: the callback, which compares each argument and calls C */
    fprintf(fns, "    callback cb%d(", k);
    for (i = 0; i < nargs; i++)
        fprintf(fns, "%s%s a%d: %s", i ? ", " : "", reg[i], i, types[args[i].type].jp);
    fprintf(fns, ")\n        returns %s r: %s\n", types[res.type].kind == 'f' ? "xmm0" : "rax",
            types[res.type].jp);
    fprintf(fns, "        changes %srcx, rdx, rsi, rdi, r8-r11, %s\n",
            types[res.type].kind == 'f' ? "rax, " : "",
            types[res.type].kind == 'f' ? "xmm1-xmm15" : "xmm0-xmm15");
    fprintf(j, "function cb%d {\n    stack bad : i64\n          ok  : i32\n", k);
    for (i = 0; i < nargs; i++)
        if (types[args[i].type].kind == 'f')
            fprintf(j, "          b%d  : u%d\n", i, types[args[i].type].bits);
    fprintf(j, "\n    mov 0, bad\n");
    for (i = 0; i < nargs; i++) {
        const Ty *t = &types[args[i].type];

        if (t->kind == 'f') {
            fprintf(j, "    mov a%d as u%d, b%d\n", i, t->bits, i);
            fprintf(j, "    if b%d != %llu { inc bad }\n", i, (unsigned long long)args[i].bits);
        } else if (t->kind == 'p') {
            /* C passed a text, or 0 */
            fprintf(j, "    if a%d %s 0 { inc bad }\n", i, args[i].text[0] ? "=" : "!=");
        } else {
            fprintf(j, "    if a%d != %s { inc bad }\n", i, jp_const(&args[i]));
        }
    }
    fprintf(j, "    mov is_lined_up(), ok\n    if ok != 1 { inc bad }\n");
    fprintf(j, "    mov %s, r\n", jp_const(&res));
    {
        /* The lowest bit flipped: still a value of the type, and for a
         * decimal still finite. */
        Val wrong = res;

        wrong.bits ^= 1;
        fprintf(j, "    if bad != 0 { mov %s, r }\n}\n\n", jp_const(&wrong));
    }
    fprintf(cases, "C calls cb%d with %d argument%s, result %s\n", k, nargs,
            nargs == 1 ? "" : "s", types[res.type].jp);
}

/* Case: JP10 calls a C function that takes ... */
static void case_varargs(FILE *j, FILE *desc, FILE *c, FILE *data, FILE *cases, FILE *fns,
                         int n, int k)
{
    int nargs = 1 + (int)rnd(11), i, wused[NWHOLE] = { 0 }, xused[NXMM] = { 0 };
    Parts p;
    char arg[12][64];

    memset(&p, 0, sizeof p);
    fprintf(desc, "    public c v%d(count: i32, ...) returns i32\n", k);
    fprintf(c, "int v%d(int count, ...)\n{\n    va_list ap;\n    int ok = LINED_UP && count == %d;\n\n"
            "    va_start(ap, count);\n", k, nargs);
    for (i = 0; i < nargs; i++) {
        int t = (int)rnd(NTYPES);
        Val v;

        if (t == T_F32)
            t = T_F64;      /* C wants a double: an f32 is refused */
        v = random_value(t, n, k * 100 + i);
        if (types[t].kind == 'p' && !v.text[0])
            snprintf(v.text, sizeof v.text, "t%d_%d", n, k * 100 + i);  /* after ..., 0 is an int */
        if (types[t].kind == 'p') {
            snprintf(arg[i], sizeof arg[i], "%s", jp_const(&v));
            fprintf(c, "    ok = ok && strcmp(va_arg(ap, const char *), %s) == 0;\n",
                    c_const(&v));
        } else if (rnd(2) == 0 && types[t].kind != 'f') {
            /* a constant: an int if it fits, else a long */
            int64_t s = (int64_t)v.bits;
            int is_int = types[t].kind == 'i' ? (s >= INT32_MIN && s <= INT32_MAX)
                                              : v.bits <= INT32_MAX;

            snprintf(arg[i], sizeof arg[i], "%s", jp_const(&v));
            if (is_int)
                fprintf(c, "    ok = ok && va_arg(ap, int) == (int)%s;\n", c_const(&v));
            else if (types[t].kind == 'u' && v.bits > INT64_MAX)
                fprintf(c, "    ok = ok && va_arg(ap, uint64_t) == %s;\n", c_const(&v));
            else
                fprintf(c, "    ok = ok && va_arg(ap, int64_t) == %s;\n", c_const(&v));
        } else {
            source(data, &p, n, k, i, &v, wused, xused, arg[i], sizeof arg[i]);
            if (types[t].kind == 'f')
                fprintf(c, "    ok = ok && bits64(va_arg(ap, double)) == %s;\n", c_const(&v));
            else if (types[t].bits < 32)
                fprintf(c, "    ok = ok && va_arg(ap, int) == (int)(%s)%s;\n", types[t].c,
                        c_const(&v));
            else if (types[t].bits == 32)
                fprintf(c, "    ok = ok && va_arg(ap, %s) == (%s)%s;\n", types[t].c,
                        types[t].c, c_const(&v));
            else
                fprintf(c, "    ok = ok && va_arg(ap, %s) == %s;\n", types[t].c, c_const(&v));
        }
    }
    fprintf(c, "    va_end(ap);\n    return ok ? 0 : 1;\n}\n\n");
    {
        char head[32];

        snprintf(head, sizeof head, "    mov v%d(%d", k, nargs);
        add(p.body, sizeof p.body, "%s", head, "", "");
    }
    for (i = 0; i < nargs; i++)
        add(p.body, sizeof p.body, ", %s", arg[i], "", "");
    {
        char line[64];

        snprintf(line, sizeof line, "), st%d\n    if st%d != 0 { call exit(%d) }\n", k, k, k);
        add(p.body, sizeof p.body, "%s", line, "", "");
        snprintf(line, sizeof line, "          st%d : i32\n", k);
        add(p.stack, sizeof p.stack, "%s", line, "", "");
    }
    fprintf(fns, "    t%d()\n        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15%s\n",
            k, p.kept);
    if (p.uses[0])
        fprintf(fns, "        uses    %s\n", p.uses);
    fprintf(j, "function t%d {\n", k);
    if (p.regs[0])
        fprintf(j, "    regs%s", p.regs + 4);
    if (p.stack[0])
        fprintf(j, "    stack%s", p.stack + 5);
    fprintf(j, "\n%s}\n\n", p.body);
    fprintf(cases, "call v%d with %d argument%s after the count\n", k, nargs,
            nargs == 1 ? "" : "s");
}

int main(int argc, char **argv)
{
    int n;

    if (argc != 2) {
        fprintf(stderr, "usage: cagree DIR\n");
        return 2;
    }
    for (n = 1; n <= PROGRAMS; n++) {
        char path[512];
        FILE *j, *desc, *c, *data, *cases, *fns, *body;
        int k, kind[CASES + 1];
        char *dtext, *ftext, *btext;
        size_t dsize, fsize, bsize;

        /* the data, the declarations and the bodies are collected apart
         * and joined at the end, in the order of the sections */
        data = open_memstream(&dtext, &dsize);
        fns = open_memstream(&ftext, &fsize);
        body = open_memstream(&btext, &bsize);
        snprintf(path, sizeof path, "%s/c%d.j10", argv[1], n);
        desc = fopen(path, "w");
        snprintf(path, sizeof path, "%s/c%d.c", argv[1], n);
        c = fopen(path, "w");
        snprintf(path, sizeof path, "%s/cagree%d.cases", argv[1], n);
        cases = fopen(path, "w");
        snprintf(path, sizeof path, "%s/cagree%d.j10", argv[1], n);
        j = fopen(path, "w");
        if (data == NULL || fns == NULL || body == NULL || desc == NULL || c == NULL
            || cases == NULL || j == NULL) {
            fprintf(stderr, "cagree: cannot write in %s\n", argv[1]);
            return 1;
        }
        fprintf(desc, "library c%d\nlink lib c%d\n\nfunctions\n"
                "    public c is_lined_up() returns i32\n", n, n);
        c_start(c);
        for (k = 1; k <= CASES; k++) {
            int r = (int)rnd(10);

            kind[k] = r < 5 ? 0 : r < 8 ? 1 : 2;
            if (kind[k] == 0)
                case_call(body, desc, c, data, cases, fns, n, k);
            else if (kind[k] == 1)
                case_callback(body, desc, c, cases, fns, n, k);
            else
                case_varargs(body, desc, c, data, cases, fns, n, k);
        }
        fclose(data);
        fclose(fns);
        fclose(body);

        fprintf(j, "# Written by tests/tools/cagree: calls between JP10 and C.\n"
                "program cagree%d\nuse c%d\n\n", n, n);
        if (dsize > 0)
            fprintf(j, "data%s", dtext + 4);
        fprintf(j, "\nfunctions\n%s    start()\n\ncode\n%s", ftext, btext);
        fprintf(j, "function start {\n    regs  rax st : i32\n\n");
        for (k = 1; k <= CASES; k++) {
            if (kind[k] == 1)
                fprintf(j, "    mov call%d(cb%d), st\n    if st != 0 { call exit(%d) }\n",
                        k, k, k);
            else
                fprintf(j, "    call t%d()\n", k);
        }
        fprintf(j, "    call exit(0)\n}\n");
        fclose(j);
        fclose(desc);
        fclose(c);
        fclose(cases);
        free(dtext);
        free(ftext);
        free(btext);
    }
    printf("%d\n", PROGRAMS);
    return 0;
}

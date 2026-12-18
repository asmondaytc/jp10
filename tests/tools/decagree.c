/*
 * decagree.c - decimals against C, bit for bit (stage 8).
 *
 *   decagree DIR
 *
 * writes DIR/dec1.j10, DIR/dec2.j10 ... and for each a .cases file with
 * one line per case, and prints how many programs it wrote.  Each program
 * loads values by their exact bits, runs one instruction, and compares the
 * answer's bits with the ones worked out here.  The first wrong answer
 * exits with the number of its case; a program that agrees exits with 0.
 *
 * The answers come from this file: C, with volatile operands so the
 * processor works them out at run time, as JP10's code does, never the
 * compiler.  Values are random, from a fixed seed, plus the edge values:
 * zeros of both signs, the smallest and largest of each kind, infinities,
 * not a number with and without payloads, and the bounds of every whole
 * type.  It covers:
 *
 *   - addsd, subsd, mulsd, divsd, sqrtsd and the ss forms, with the source
 *     a constant, a register or memory and the destination a register or
 *     memory (through xmm15), and mulsd -1.0 for the sign
 *   - cvtsi2sd and cvtsi2ss from every whole type but u64, cvtss2sd and
 *     cvtsd2ss
 *   - fit from f64 and f32 into every whole type but u64, fitting and not
 *   - ucomisd and ucomiss with every jump that may follow, taken and not:
 *     ja, jae, jp, jnp, and je, jne, jb, jbe past a jp
 *   - if with each relation, as C compares, not a number included
 *   - decimal constants into registers and memory
 *
 * At the end it checks that every jump was seen taken and not taken.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define PER_PROGRAM 200

static uint64_t seed = 0x2545F4914F6CDD1DULL;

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

static double d_of(uint64_t u) { double d; memcpy(&d, &u, 8); return d; }
static uint64_t bits_d(double d) { uint64_t u; memcpy(&u, &d, 8); return u; }
static float f_of(uint32_t u) { float f; memcpy(&f, &u, 4); return f; }
static uint32_t bits_f(float f) { uint32_t u; memcpy(&u, &f, 4); return u; }

static const uint64_t edge64[] = {
    0x0000000000000000ULL, 0x8000000000000000ULL,   /* +0, -0 */
    0x3FF0000000000000ULL, 0xBFF0000000000000ULL,   /* 1, -1 */
    0x3FE0000000000000ULL, 0x3FF8000000000000ULL,   /* 0.5, 1.5 */
    0x4004000000000000ULL, 0xC004000000000000ULL,   /* 2.5, -2.5 */
    0x0000000000000001ULL, 0x8000000000000001ULL,   /* smallest subnormals */
    0x000FFFFFFFFFFFFFULL, 0x0010000000000000ULL,   /* largest subnormal, smallest normal */
    0x7FEFFFFFFFFFFFFFULL, 0xFFEFFFFFFFFFFFFFULL,   /* largest */
    0x7FF0000000000000ULL, 0xFFF0000000000000ULL,   /* infinities */
    0x7FF8000000000000ULL, 0xFFF8000000000000ULL,   /* not a number */
    0x7FF8000000000123ULL, 0x7FF4000000000000ULL,   /* with a payload, signalling */
    0x41DFFFFFFFC00000ULL, 0x41E0000000000000ULL,   /* 2^31 - 1, 2^31 */
    0xC1E0000000000000ULL, 0xC1E0000000200000ULL,   /* -2^31, -2^31 - 1 */
    0x43E0000000000000ULL, 0xC3E0000000000000ULL,   /* 2^63, -2^63 */
    0x41EFFFFFFFE00000ULL, 0x41F0000000000000ULL,   /* 2^32 - 1, 2^32 */
    0x405FFFFFFFFFFFFFULL, 0x4060000000000000ULL,   /* just below 128, 128 */
    0xC060200000000000ULL, 0xC060000000000000ULL,   /* -129, -128 */
    0x4340000000000001ULL, 0x433FFFFFFFFFFFFFULL,   /* near 2^53 */
};
#define NEDGE64 ((int)(sizeof edge64 / sizeof edge64[0]))

static const uint32_t edge32[] = {
    0x00000000, 0x80000000, 0x3F800000, 0xBF800000, 0x3F000000, 0x3FC00000,
    0x40200000, 0xC0200000, 0x00000001, 0x80000001, 0x007FFFFF, 0x00800000,
    0x7F7FFFFF, 0xFF7FFFFF, 0x7F800000, 0xFF800000, 0x7FC00000, 0xFFC00000,
    0x7FC00123, 0x7FA00000, 0x4F000000, 0xCF000000, 0x4EFFFFFF, 0x5F000000,
    0xDF000000, 0x42FFFFFF, 0x43000000, 0xC3010000, 0xC3000000, 0x4F7FFFFF,
};
#define NEDGE32 ((int)(sizeof edge32 / sizeof edge32[0]))

static uint64_t some64(void)
{
    switch (rnd(4)) {
    case 0: return edge64[rnd(NEDGE64)];
    case 1: return rnd64();                                 /* any bits */
    case 2: return bits_d((double)(int)(rnd(2000)) / 8.0 - 100.0); /* small, exact */
    default: {
        double d = (double)(int64_t)rnd64() / (double)(1ULL << rnd(60));
        return bits_d(d);
    }
    }
}

static uint32_t some32(void)
{
    switch (rnd(4)) {
    case 0: return edge32[rnd(NEDGE32)];
    case 1: return (uint32_t)rnd64();
    case 2: return bits_f((float)(int)(rnd(2000)) / 8.0f - 100.0f);
    default: return bits_f((float)(int32_t)rnd64() / (float)(1U << rnd(30)));
    }
}

/* Is it a number JP10 can write as a constant (not infinite or not a number)? */
static int finite64(uint64_t u) { return ((u >> 52) & 0x7FF) != 0x7FF; }
static int finite32(uint32_t u) { return ((u >> 23) & 0xFF) != 0xFF; }

static void const64(char *buf, size_t n, uint64_t u)
{
    snprintf(buf, n, "%.17e", d_of(u));
}

static void const32(char *buf, size_t n, uint32_t u)
{
    snprintf(buf, n, "%.9e", (double)f_of(u));
}

/* ------------------------------------------------------------------ */

static FILE *out, *cases;
static int ncase, nprog;
static const char *dir;
static int seen[8][2];          /* jumps: ja jae jp jnp je jne jb jbe, not taken and taken */
static const char *const jname[8] = { "ja", "jae", "jp", "jnp", "je", "jne", "jb", "jbe" };

static void start_program(void)
{
    char path[512];

    nprog++;
    ncase = 0;
    snprintf(path, sizeof path, "%s/dec%d.j10", dir, nprog);
    out = fopen(path, "w");
    snprintf(path, sizeof path, "%s/dec%d.cases", dir, nprog);
    cases = fopen(path, "w");
    if (out == NULL || cases == NULL) {
        perror(path);
        exit(2);
    }
    fprintf(out,
        "program dec%d\n\n"
        "data    m64a : f64 = 0.0\n"
        "        m64b : f64 = 0.0\n"
        "        m32a : f32 = 0.0\n"
        "        m32b : f32 = 0.0\n"
        "        mi8  : i8  = 0\n"
        "        mi16 : i16 = 0\n"
        "        mi32 : i32 = 0\n"
        "        mi64 : i64 = 0\n"
        "        mu8  : u8  = 0\n"
        "        mu16 : u16 = 0\n"
        "        mu32 : u32 = 0\n\n"
        "functions\n"
        "    start()\n\n"
        "code\n"
        "function start {\n"
        "    regs  xmm1 a : f64\n"
        "          xmm2 b : f64\n"
        "          xmm3 h : f32\n"
        "          xmm4 g : f32\n"
        "          rbx bits : u64\n"
        "          rbx b32  : u32\n"
        "          r12 want : u64\n"
        "          r12 w32  : u32\n"
        "          r13 t    : i64\n"
        "          r14 i8n  : i8\n"
        "          r14 i16n : i16\n"
        "          r14 i32n : i32\n"
        "          r14 i64n : i64\n"
        "          r14 u8n  : u8\n"
        "          r14 u16n : u16\n"
        "          r14 u32n : u32\n\n", nprog);
}

static void end_program(void)
{
    fprintf(out, "    call exit(0)\n}\n");
    fclose(out);
    fclose(cases);
    out = NULL;
}

static int new_case(const char *what)
{
    if (out != NULL && ncase == PER_PROGRAM)
        end_program();
    if (out == NULL)
        start_program();
    ncase++;
    fprintf(cases, "%s\n", what);
    fprintf(out, "    # case %d: %s\n", ncase, what);
    return ncase;
}

/* Put an f64 with these bits into a register name (a or b) or memory
 * (m64a or m64b). */
static void load64(const char *place, uint64_t u)
{
    fprintf(out, "    mov 0x%llx, bits\n    mov bits as f64, %s\n", (unsigned long long)u, place);
}

static void load32(const char *place, uint32_t u)
{
    fprintf(out, "    mov 0x%x, b32\n    mov b32 as f32, %s\n", u, place);
}

static void expect64(const char *place, uint64_t u, int k)
{
    fprintf(out, "    mov %s as u64, bits\n    mov 0x%llx, want\n    cmp want, bits\n"
                 "    je { call exit(%d) }\n", place, (unsigned long long)u, k);
}

static void expect32(const char *place, uint32_t u, int k)
{
    fprintf(out, "    mov %s as u32, b32\n    mov 0x%x, w32\n    cmp w32, b32\n"
                 "    je { call exit(%d) }\n", place, u, k);
}

/* ---- arithmetic -------------------------------------------------- */

static uint64_t arith64(int op, uint64_t a, uint64_t b)
{
    volatile double x = d_of(a), y = d_of(b), r;

    switch (op) {
    case 0: r = y + x; break;
    case 1: r = y - x; break;
    case 2: r = y * x; break;
    case 3: r = y / x; break;
    default: { double s, v = x; __asm__("sqrtsd %1, %0" : "=x"(s) : "x"(v)); r = s; }
    }
    return bits_d(r);
}

static uint32_t arith32(int op, uint32_t a, uint32_t b)
{
    volatile float x = f_of(a), y = f_of(b), r;

    switch (op) {
    case 0: r = y + x; break;
    case 1: r = y - x; break;
    case 2: r = y * x; break;
    case 3: r = y / x; break;
    default: { float s, v = x; __asm__("sqrtss %1, %0" : "=x"(s) : "x"(v)); r = s; }
    }
    return bits_f(r);
}

static void case_arith(int size)
{
    static const char *const ops64[] = { "addsd", "subsd", "mulsd", "divsd", "sqrtsd" };
    static const char *const ops32[] = { "addss", "subss", "mulss", "divss", "sqrtss" };
    int op = (int)rnd(5), src = (int)rnd(3), dst = (int)rnd(2), k;
    char what[200], c[64];
    const char *s, *d;

    if (size == 64) {
        uint64_t a = some64(), b = some64(), r;

        if (src == 0 && !finite64(a))
            src = 1;
        r = arith64(op, a, b);
        if (op == 4 && dst == 1)
            r = arith64(op, a, b);
        snprintf(what, sizeof what, "%s %llx, %llx", ops64[op], (unsigned long long)a,
                 (unsigned long long)b);
        k = new_case(what);
        s = src == 0 ? (const64(c, sizeof c, a), c) : src == 1 ? "a" : "m64a";
        d = dst == 0 ? "b" : "m64b";
        if (src != 0)
            load64(s, a);
        load64(d, b);
        fprintf(out, "    %s %s, %s\n", ops64[op], s, d);
        expect64(d, r, k);
    } else {
        uint32_t a = some32(), b = some32(), r;

        if (src == 0 && !finite32(a))
            src = 1;
        r = arith32(op, a, b);
        snprintf(what, sizeof what, "%s %x, %x", ops32[op], a, b);
        k = new_case(what);
        s = src == 0 ? (const32(c, sizeof c, a), c) : src == 1 ? "h" : "m32a";
        d = dst == 0 ? "g" : "m32b";
        if (src != 0)
            load32(s, a);
        load32(d, b);
        fprintf(out, "    %s %s, %s\n", ops32[op], s, d);
        expect32(d, r, k);
    }
}

static void case_negate(void)
{
    uint64_t a = some64();
    volatile double x = d_of(a), m = -1.0, r = x * m;
    char what[100];
    int k;

    snprintf(what, sizeof what, "mulsd -1.0, %llx", (unsigned long long)a);
    k = new_case(what);
    load64("a", a);
    fprintf(out, "    mulsd -1.0, a\n");
    expect64("a", bits_d(r), k);
}

static void case_constant(void)
{
    char what[100], c[64];
    int k;

    if (rnd(2)) {
        uint64_t a = some64();

        if (!finite64(a))
            return;
        const64(c, sizeof c, a);
        snprintf(what, sizeof what, "mov %s", c);
        k = new_case(what);
        fprintf(out, "    mov %s, a\n", c);
        expect64("a", a, k);
        fprintf(out, "    mov %s, m64b\n", c);
        expect64("m64b", a, k);
    } else {
        uint32_t a = some32();

        if (!finite32(a))
            return;
        const32(c, sizeof c, a);
        snprintf(what, sizeof what, "mov %s (f32)", c);
        k = new_case(what);
        fprintf(out, "    mov %s, h\n", c);
        expect32("h", a, k);
        fprintf(out, "    mov %s, m32b\n", c);
        expect32("m32b", a, k);
    }
}

/* ---- conversions ------------------------------------------------- */

static const struct { const char *name, *reg, *mem; int bits, sign; } wtypes[] = {
    { "i8", "i8n", "mi8", 8, 1 }, { "i16", "i16n", "mi16", 16, 1 },
    { "i32", "i32n", "mi32", 32, 1 }, { "i64", "i64n", "mi64", 64, 1 },
    { "u8", "u8n", "mu8", 8, 0 }, { "u16", "u16n", "mu16", 16, 0 },
    { "u32", "u32n", "mu32", 32, 0 },
};
#define NW 7

static int64_t some_whole(int w)
{
    int bits = wtypes[w].bits;
    uint64_t v = rnd64();

    if (rnd(3) == 0) {              /* an edge: the smallest or largest */
        if (wtypes[w].sign)
            return rnd(2) ? -(int64_t)(bits == 64 ? 0 : 0) - (bits == 64 ? INT64_MAX : (1LL << (bits - 1)) - 1) - 1
                          : (bits == 64 ? INT64_MAX : (1LL << (bits - 1)) - 1);
        return rnd(2) ? 0 : (int64_t)((1ULL << bits) - 1);
    }
    if (bits < 64)
        v &= (1ULL << bits) - 1;
    if (wtypes[w].sign && bits < 64 && (v >> (bits - 1)))
        return (int64_t)v - (int64_t)(1ULL << bits);
    return (int64_t)v;
}

static void case_cvtsi(void)
{
    int w = (int)rnd(NW), size = rnd(2) ? 64 : 32, src = (int)rnd(3), dst = (int)rnd(2), k;
    int64_t v = some_whole(w);
    char what[100];
    const char *op = size == 64 ? "cvtsi2sd" : "cvtsi2ss";

    snprintf(what, sizeof what, "%s %s %lld", op, wtypes[w].name, (long long)v);
    k = new_case(what);
    if (src == 0 && !(v >= INT32_MIN && v <= INT32_MAX))
        src = 1;
    if (src == 1)
        fprintf(out, "    mov %lld, %s\n", (long long)v, wtypes[w].reg);
    else if (src == 2)
        fprintf(out, "    mov %lld, %s\n", (long long)v, wtypes[w].mem);
    if (src == 0)
        fprintf(out, "    %s %lld, %s\n", op, (long long)v,
                size == 64 ? (dst ? "m64b" : "b") : (dst ? "m32b" : "g"));
    else
        fprintf(out, "    %s %s, %s\n", op, src == 1 ? wtypes[w].reg : wtypes[w].mem,
                size == 64 ? (dst ? "m64b" : "b") : (dst ? "m32b" : "g"));
    if (size == 64) {
        volatile int64_t x = v;
        volatile double r = (double)x;

        if (!wtypes[w].sign) {
            volatile uint64_t ux = (uint64_t)v;

            r = (double)(int64_t)ux;
        }
        expect64(dst ? "m64b" : "b", bits_d(r), k);
    } else {
        volatile int64_t x = v;
        volatile float r = (float)x;

        expect32(dst ? "m32b" : "g", bits_f(r), k);
    }
}

static void case_size(void)
{
    char what[100];
    int k;

    if (rnd(2)) {
        uint32_t a = some32();
        volatile float x = f_of(a);
        volatile double r = (double)x;
        int mem = (int)rnd(2);

        snprintf(what, sizeof what, "cvtss2sd %x", a);
        k = new_case(what);
        load32(mem ? "m32a" : "h", a);
        fprintf(out, "    cvtss2sd %s, %s\n", mem ? "m32a" : "h", mem ? "m64b" : "b");
        expect64(mem ? "m64b" : "b", bits_d(r), k);
    } else {
        uint64_t a = some64();
        volatile double x = d_of(a);
        volatile float r = (float)x;
        int mem = (int)rnd(2);

        snprintf(what, sizeof what, "cvtsd2ss %llx", (unsigned long long)a);
        k = new_case(what);
        load64(mem ? "m64a" : "a", a);
        fprintf(out, "    cvtsd2ss %s, %s\n", mem ? "m64a" : "a", mem ? "m32b" : "g");
        expect32(mem ? "m32b" : "g", bits_f(r), k);
    }
}

/* fit from a decimal: cut toward zero; it fits if it is a number from the
 * smallest to the largest of the type. */
static void case_fit(void)
{
    int w = (int)rnd(NW), size = rnd(2) ? 64 : 32, mem = (int)rnd(2), k;
    int bits = wtypes[w].bits, fits;
    long double v, lo, hi;
    int64_t got = 0;
    char what[120];
    const char *src = size == 64 ? (mem ? "m64a" : "a") : (mem ? "m32a" : "h");
    const char *dst = rnd(2) ? wtypes[w].reg : wtypes[w].mem;
    uint64_t a64 = 0;
    uint32_t a32 = 0;

    if (size == 64) {
        a64 = some64();
        if (rnd(2)) {                   /* near the type's bounds */
            double edges[] = { 127.9, 128.0, -128.9, -129.0, 32767.5, 32768.0, -32769.0,
                               2147483647.9, 2147483648.0, -2147483648.9, -2147483649.0,
                               9223372036854775807.0, -9223372036854775808.0, 255.9, 256.0,
                               65535.9, 65536.0, 4294967295.9, 4294967296.0, -0.9, -1.0 };
            a64 = bits_d(edges[rnd(sizeof edges / sizeof edges[0])]);
        }
        v = d_of(a64);
    } else {
        a32 = some32();
        v = f_of(a32);
    }
    if (wtypes[w].sign) {
        lo = -1.0L;
        for (k = 1; k < bits; k++)
            lo *= 2.0L;
        hi = -lo - 1.0L;
    } else {
        lo = 0.0L;
        hi = 1.0L;
        for (k = 0; k < bits; k++)
            hi *= 2.0L;
        hi -= 1.0L;
    }
    fits = v == v && v > lo - 1.0L && v < hi + 1.0L;
    if (fits)
        got = (int64_t)v;
    snprintf(what, sizeof what, "fit f%d %llx into %s", size,
             size == 64 ? (unsigned long long)a64 : (unsigned long long)a32, wtypes[w].name);
    k = new_case(what);
    if (size == 64)
        load64(src, a64);
    else
        load32(src, a32);
    fprintf(out, "    mov 7, %s\n", dst);              /* stays 7 if it does not fit */
    fprintf(out, "    mov 0, t\n    fit %s, %s\n    jne { mov 1, t }\n", src, dst);
    fprintf(out, "    cmp %d, t\n    je { call exit(%d) }\n", fits, k);
    fprintf(out, "    cmp %lld, %s\n    je { call exit(%d) }\n",
            fits ? (long long)got : 7LL, dst, k);
}

/* ---- compares ---------------------------------------------------- */

static void case_jump(void)
{
    int size = rnd(2) ? 64 : 32, j = (int)rnd(8), k, unordered, taken = 0, mem = (int)rnd(3);
    long double x, y;
    char what[160], c[64];
    const char *ucomi = size == 64 ? "ucomisd" : "ucomiss";
    const char *A, *B;
    uint64_t a64 = 0, b64 = 0;
    uint32_t a32 = 0, b32v = 0;

    if (size == 64) {
        a64 = some64();
        b64 = rnd(4) ? some64() : a64;
        x = d_of(a64);
        y = d_of(b64);
    } else {
        a32 = some32();
        b32v = rnd(4) ? some32() : a32;
        x = f_of(a32);
        y = f_of(b32v);
    }
    /* ucomisd A, B compares B with A */
    unordered = x != x || y != y;
    switch (j) {
    case 0: taken = !unordered && y > x; break;          /* ja */
    case 1: taken = !unordered && y >= x; break;         /* jae */
    case 2: taken = unordered; break;                    /* jp */
    case 3: taken = !unordered; break;                   /* jnp */
    case 4: taken = !unordered && y == x; break;         /* je, past jp */
    case 5: taken = !unordered && y != x; break;
    case 6: taken = !unordered && y < x; break;
    case 7: taken = !unordered && y <= x; break;
    }
    seen[j][unordered && j >= 4 ? 0 : taken] = 1;
    snprintf(what, sizeof what, "%s %llx, %llx then %s", ucomi,
             size == 64 ? (unsigned long long)a64 : (unsigned long long)a32,
             size == 64 ? (unsigned long long)b64 : (unsigned long long)b32v, jname[j]);
    k = new_case(what);
    if (size == 64) {
        A = mem == 0 ? "a" : mem == 1 ? "m64a" : (finite64(a64) ? (const64(c, sizeof c, a64), c) : "a");
        B = rnd(2) ? "b" : "m64b";
        if (A[0] == 'a' || A[0] == 'm')
            load64(A, a64);
        load64(B, b64);
    } else {
        A = mem == 0 ? "h" : mem == 1 ? "m32a" : (finite32(a32) ? (const32(c, sizeof c, a32), c) : "h");
        B = rnd(2) ? "g" : "m32b";
        if (A[0] == 'h' || A[0] == 'm')
            load32(A, a32);
        load32(B, b32v);
    }
    /* t: 1 when the block after the jump ran (not taken), 0 when skipped,
     * 2 when the values were not both numbers (je ... past jp) */
    fprintf(out, "    mov 2, t\n    %s %s, %s\n", ucomi, A, B);
    if (j < 4) {
        fprintf(out, "    mov 0, t\n    %s { mov 1, t }\n", jname[j]);
        fprintf(out, "    cmp %d, t\n    je { call exit(%d) }\n", taken ? 0 : 1, k);
    } else {
        fprintf(out, "    jp {\n        mov 0, t\n        %s { mov 1, t }\n    }\n", jname[j]);
        fprintf(out, "    cmp %d, t\n    je { call exit(%d) }\n", unordered ? 2 : taken ? 0 : 1, k);
    }
}

static void case_if(void)
{
    static const char *const rels[] = { "<", "<=", ">", ">=", "=", "!=" };
    int size = rnd(2) ? 64 : 32, r = (int)rnd(6), k, truth = 0;
    long double x, y;
    char what[160], c[64];
    const char *L, *R;
    uint64_t a64 = 0, b64 = 0;
    uint32_t a32 = 0, b32v = 0;
    int constant = (int)rnd(3);

    if (size == 64) {
        a64 = some64();
        b64 = rnd(4) ? some64() : a64;
        x = d_of(a64);
        y = d_of(b64);
    } else {
        a32 = some32();
        b32v = rnd(4) ? some32() : a32;
        x = f_of(a32);
        y = f_of(b32v);
    }
    switch (r) {
    case 0: truth = x < y; break;
    case 1: truth = x <= y; break;
    case 2: truth = x > y; break;
    case 3: truth = x >= y; break;
    case 4: truth = x == y; break;
    case 5: truth = x != y; break;
    }
    snprintf(what, sizeof what, "if %llx %s %llx (f%d)",
             size == 64 ? (unsigned long long)a64 : (unsigned long long)a32, rels[r],
             size == 64 ? (unsigned long long)b64 : (unsigned long long)b32v, size);
    k = new_case(what);
    if (size == 64) {
        L = rnd(2) ? "a" : "m64a";
        R = rnd(2) ? "b" : "m64b";
        load64(L, a64);
        if (constant == 0 && finite64(b64))
            R = (const64(c, sizeof c, b64), c);
        else
            load64(R, b64);
    } else {
        L = rnd(2) ? "h" : "m32a";
        R = rnd(2) ? "g" : "m32b";
        load32(L, a32);
        if (constant == 0 && finite32(b32v))
            R = (const32(c, sizeof c, b32v), c);
        else
            load32(R, b32v);
    }
    fprintf(out, "    mov 0, t\n    if %s %s %s {\n        mov 1, t\n    }\n", L, rels[r], R);
    fprintf(out, "    cmp %d, t\n    je { call exit(%d) }\n", truth, k);
}

int main(int argc, char **argv)
{
    int i, j;

    if (argc != 2) {
        fprintf(stderr, "usage: decagree DIR\n");
        return 2;
    }
    dir = argv[1];
    for (i = 0; i < 5000; i++) {
        switch (rnd(10)) {
        case 0: case 1: case_arith(64); break;
        case 2: case_arith(32); break;
        case 3: case_cvtsi(); break;
        case 4: case_size(); break;
        case 5: case_fit(); break;
        case 6: case 7: case_jump(); break;
        case 8: case_if(); break;
        default: if (rnd(2)) case_negate(); else case_constant(); break;
        }
    }
    if (out != NULL)
        end_program();
    for (i = 0; i < 8; i++)
        for (j = 0; j < 2; j++)
            if (!seen[i][j]) {
                fprintf(stderr, "decagree: %s was never %s\n", jname[i], j ? "taken" : "not taken");
                return 1;
            }
    printf("%d\n", nprog);
    return 0;
}

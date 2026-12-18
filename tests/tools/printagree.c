/*
 * printagree.c - check print and eprint against printf (chapter 5).  It
 * shares no code with jp10.
 *
 *   printagree DIR COUNT
 *
 * writes DIR/printN.j10, DIR/printN.out and DIR/printN.err for N = 1 ...
 * COUNT.  Each program prints random and edge values of every integer
 * type, plain, with width, hex and char, with strings, text names and *u8
 * pointers, using print and eprint.  The values sit in every register
 * (rax, rcx, rdx, rsi, rdi and r8-r11 among them, which print destroys),
 * in data, on the stack, behind a pointer, and as constants.  Some lines
 * are longer than print's buffer.  printN.out and printN.err hold what
 * printf gives for the same values; the program's output must match them
 * byte for byte.  It prints how many values it wrote.
 *
 *   printagree --decimals DIR COUNT VALUES
 *
 * (stage 8) writes DIR/decN.j10, .out and .err for N = 1 ... COUNT, with
 * VALUES decimals in all, f64 and f32, random and edge, held as their bits
 * in data arrays.  Each is printed plainly and with places(x, k) for a k
 * from 0 to 17 (the edge values with every k), by print for f64 and eprint
 * for f32.  The expected text comes from printf: the plain form is the
 * fewest digits %.*e needs to read back as the same bits through strtod
 * (strtof for an f32), set out as chapter 5 says; places is %.*f.
 */
#include <inttypes.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint64_t seed = 0xA5A5F00D12345ULL;

static unsigned rnd(unsigned n)
{
    seed ^= seed >> 12;
    seed ^= seed << 25;
    seed ^= seed >> 27;
    return (unsigned)((seed * 2685821657736338717ULL) >> 33) % n;
}

static uint64_t rnd64(void)
{
    return ((uint64_t)rnd(0x10000) << 48) ^ ((uint64_t)rnd(0x10000) << 32)
         ^ ((uint64_t)rnd(0x10000) << 16) ^ rnd(0x10000);
}

static const char *const types[] = { "i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64" };
static const int type_bits[] = { 8, 16, 32, 64, 8, 16, 32, 64 };
static const char *const regs[] = {
    "rax", "rbx", "rcx", "rdx", "rsi", "rdi", "rbp", "r8", "r9", "r10", "r11",
    "r12", "r13", "r14", "r15"
};
#define NREGS 15

static FILE *f, *out, *err;
static int nvalues;

/* A value of a type, as its bits and as signed. */
static void pick(int t, uint64_t *bits, int64_t *sv)
{
    int b = type_bits[t];
    uint64_t v;

    switch (rnd(8)) {
    case 0: v = 0; break;
    case 1: v = (uint64_t)-1; break;
    case 2: v = 1ULL << (b - 1); break;              /* the lowest signed */
    case 3: v = (1ULL << (b - 1)) - 1; break;        /* the highest signed */
    case 4: v = rnd(100); break;
    default: v = rnd64(); break;
    }
    if (b < 64)
        v &= (1ULL << b) - 1;
    *bits = v;
    if (t < 4 && b < 64 && (v >> (b - 1) & 1))
        *sv = (int64_t)(v | ~((1ULL << b) - 1));
    else
        *sv = (int64_t)v;
}

/* A value as a JP10 constant of its type. */
static const char *constant(int t, uint64_t bits, int64_t sv)
{
    static char buf[4][32];
    static int which;
    char *b = buf[which++ % 4];

    if (t < 4)
        snprintf(b, 32, "%" PRId64, sv);
    else
        snprintf(b, 32, "%" PRIu64, bits);
    return b;
}

/* What printf shows.  A variable shows as its type: signed or not, and
 * hex and char use the bits of its own size.  A constant has no type: it
 * prints as an i64, or a u64 when larger, and hex and char use its 64
 * bits. */
static void expect(FILE *to, int t, uint64_t bits, int64_t sv, char format, int cols,
                   int is_const)
{
    uint64_t v = bits;
    int sign = t < 4;

    if (is_const) {
        v = t < 4 ? (uint64_t)sv : bits;
        sign = t < 4 || bits <= INT64_MAX;
        sv = (int64_t)v;
    }
    if (format == 'c')
        fputc((int)(v & 0xFF), to);
    else if (format == 'h')
        fprintf(to, "%" PRIx64, v);
    else if (format == 'w')
        sign ? fprintf(to, "%*" PRId64, cols, sv) : fprintf(to, "%*" PRIu64, cols, v);
    else
        sign ? fprintf(to, "%" PRId64, sv) : fprintf(to, "%" PRIu64, v);
}

static void one_print(int k)
{
    int is_err = rnd(4) == 0, n = 1 + (int)rnd(12), i, used[NREGS] = { 0 };
    int stack_used[8][4] = { { 0 } };
    char args[33][80];
    char setup[33][120];
    int nsetup = 0;
    FILE *to = is_err ? err : out;

    for (i = 0; i < n; i++) {
        int t = (int)rnd(8), where = (int)rnd(6), cols = 1 + (int)rnd(30), r;
        char format = "    pcwh"[rnd(8)];
        uint64_t bits;
        int64_t sv;
        char place[40];

        if (format == ' ')
            format = 0;
        pick(t, &bits, &sv);

        if (format == 'p') {
            /* text: a string, a text name, or a *u8 in a register */
            int which = (int)rnd(3);

            if (which == 0) {
                snprintf(args[i], 80, "\"s%d-%d\\t\"", k, i);
                fprintf(to, "s%d-%d\t", k, i);
            } else if (which == 1) {
                snprintf(args[i], 80, "words");
                fputs("some words", to);
            } else {
                do {
                    r = (int)rnd(NREGS);
                } while (used[r]);
                used[r] = 1;
                snprintf(setup[nsetup++], 120, "    lea some, %s_ptr\n", regs[r]);
                snprintf(args[i], 80, "%s_ptr", regs[r]);
                fputs("from a pointer", to);
            }
            continue;
        }
        if (where == 5) {
            int j;

            for (j = 0; j < 4 && stack_used[t][j]; j++)
                ;
            if (j == 4)
                where = 4;
            else {
                stack_used[t][j] = 1;
                snprintf(place, sizeof place, "s_%s_%d", types[t], j);
            }
        }
        if (where == 0) {
            snprintf(place, sizeof place, "%s", constant(t, bits, sv));
        } else if (where <= 3) {
            do {
                r = (int)rnd(NREGS);
            } while (used[r]);
            used[r] = 1;
            snprintf(place, sizeof place, "%s_%s", regs[r], types[t]);
        } else if (where == 4) {
            snprintf(place, sizeof place, "d_%s_%d", types[t], i);
        }
        /* Registers are set after memory, whose 64-bit constants go
         * through r11. */
        if (where != 0)
            snprintf(setup[nsetup++], 120, "    mov %s, %s\n", constant(t, bits, sv), place);
        if (where >= 4)
            fputs(setup[--nsetup], f);
        if (format == 'c')
            snprintf(args[i], 80, "char(%s)", place);
        else if (format == 'h')
            snprintf(args[i], 80, "hex(%s)", place);
        else if (format == 'w')
            snprintf(args[i], 80, "width(%s, %d)", place, cols);
        else
            snprintf(args[i], 80, "%s", place);
        expect(to, t, bits, sv, format, cols, where == 0);
        nvalues++;
    }
    for (i = 0; i < nsetup; i++)
        fputs(setup[i], f);
    /* Now and then, a line longer than the buffer. */
    if (rnd(8) == 0) {
        snprintf(args[n++], 80, "long_text");
        for (i = 0; i < 300; i++)
            fputs("0123456789abcdef", to);
    }
    fprintf(f, "    call %s(", is_err ? "eprint" : "print");
    for (i = 0; i < n; i++)
        fprintf(f, "%s%s", i ? ", " : "", args[i]);
    fprintf(f, ")\n");
}

/* ---- decimals (stage 8) -------------------------------------------- */

static uint64_t dseed = 0x5EED0F64DEC1A1ULL;

static uint64_t drnd(void)
{
    dseed ^= dseed << 13;
    dseed ^= dseed >> 7;
    dseed ^= dseed << 17;
    return dseed;
}

static double dbl(uint64_t u) { double d; memcpy(&d, &u, 8); return d; }
static uint64_t dbits(double d) { uint64_t u; memcpy(&u, &d, 8); return u; }
static float flt(uint32_t u) { float f; memcpy(&f, &u, 4); return f; }
static uint32_t fbits(float f) { uint32_t u; memcpy(&u, &f, 4); return u; }

/* The plain form: DIGITS (no point) times 10^E10, laid out as chapter 5
 * says: plain from 1e-6 up to 1e21, otherwise d.ddde+NN. */
static void lay_out(char *out, int neg, const char *digits, int e10)
{
    int n = (int)strlen(digits), i, o = 0;

    if (neg)
        out[o++] = '-';
    if (e10 < -6 || e10 >= 21) {
        out[o++] = digits[0];
        if (n > 1) {
            out[o++] = '.';
            for (i = 1; i < n; i++)
                out[o++] = digits[i];
        }
        o += sprintf(out + o, "e%c%02d", e10 < 0 ? '-' : '+', e10 < 0 ? -e10 : e10);
        return;
    }
    if (e10 < 0) {
        out[o++] = '0';
        out[o++] = '.';
        for (i = -1; i > e10; i--)
            out[o++] = '0';
        for (i = 0; i < n; i++)
            out[o++] = digits[i];
    } else {
        for (i = 0; i <= e10; i++)
            out[o++] = i < n ? digits[i] : '0';
        out[o++] = '.';
        if (n > e10 + 1)
            for (i = e10 + 1; i < n; i++)
                out[o++] = digits[i];
        else
            out[o++] = '0';
    }
    out[o] = '\0';
}

/* The shortest text of a value: SIZE is 64 or 32. */
static void shortest(char *out, double v, int size)
{
    char buf[64], digits[32];
    int p, i, n, e10;

    if (v != v) {
        strcpy(out, "nan");
        return;
    }
    if (v == 1.0 / 0.0 || v == -1.0 / 0.0) {
        strcpy(out, v < 0 ? "-inf" : "inf");
        return;
    }
    if (v == 0) {
        strcpy(out, signbit(v) ? "-0.0" : "0.0");
        return;
    }
    for (p = 1; p <= 17; p++) {
        snprintf(buf, sizeof buf, "%.*e", p - 1, v);
        if (size == 64 ? strtod(buf, NULL) == v : strtof(buf, NULL) == (float)v)
            break;
    }
    /* buf is [-]d.ddde[+-]NN */
    n = 0;
    for (i = buf[0] == '-'; buf[i] != 'e'; i++)
        if (buf[i] != '.')
            digits[n++] = buf[i];
    while (n > 1 && digits[n - 1] == '0')
        n--;
    digits[n] = '\0';
    e10 = atoi(buf + i + 1);
    lay_out(out, v < 0, digits, e10);
}

static void places_text(char *out, size_t size, double v, int k)
{
    if (v != v)
        snprintf(out, size, "nan");
    else
        snprintf(out, size, "%.*f", k, v);
}

static const uint64_t edges64[] = {
    0, 0x8000000000000000ULL, 1, 0x8000000000000001ULL, 0x000FFFFFFFFFFFFFULL,
    0x0010000000000000ULL, 0x7FEFFFFFFFFFFFFFULL, 0xFFEFFFFFFFFFFFFFULL,
    0x7FF0000000000000ULL, 0xFFF0000000000000ULL, 0x7FF8000000000000ULL,
    0xFFF8000000000000ULL, 0x7FF0000000000001ULL,
    0x3FB999999999999AULL,                      /* 0.1 */
    0x3FC0000000000000ULL, 0x3FD8000000000000ULL, /* 0.125, 0.375: ties */
    0x4004000000000000ULL, 0x400C000000000000ULL, /* 2.5, 3.5 */
    0x3EB0C6F7A0B5ED8DULL, 0x3EB0C6F7A0B5ED8CULL, /* 1e-6 and just below */
    0x444B1AE4D6E2EF50ULL, 0x444B1AE4D6E2EF4FULL, /* 1e21 and just below */
    0x4340000000000000ULL, 0x433FFFFFFFFFFFFFULL, /* 2^53 and just below */
};
#define NEDGES64 ((int)(sizeof edges64 / sizeof edges64[0]))

static const uint32_t edges32[] = {
    0, 0x80000000, 1, 0x80000001, 0x007FFFFF, 0x00800000, 0x7F7FFFFF, 0xFF7FFFFF,
    0x7F800000, 0xFF800000, 0x7FC00000, 0xFFC00000, 0x3DCCCCCD, 0x3E000000, 0x40200000,
};
#define NEDGES32 ((int)(sizeof edges32 / sizeof edges32[0]))

static uint64_t some_double(void)
{
    static const uint64_t edges[] = {
        0, 0x8000000000000000ULL, 1, 0x8000000000000001ULL, 0x000FFFFFFFFFFFFFULL,
        0x0010000000000000ULL, 0x7FEFFFFFFFFFFFFFULL, 0xFFEFFFFFFFFFFFFFULL,
        0x7FF0000000000000ULL, 0xFFF0000000000000ULL, 0x7FF8000000000000ULL,
        0xFFF8000000000000ULL, 0x7FF0000000000001ULL,
    };
    static const double nice[] = {
        0.1, 0.2, 0.3, 1.0 / 3, 2.0 / 3, 0.5, 1.5, 2.5, 0.125, 0.375, 1e-6, 9.999999e-7,
        1e21, 9.999999999999999e20, 1e22, 123456789012345678.0, 5e-324, 1e-5, 0.0001,
        100, 1e15, 1e16, 1e17, 4.35, 0.045, 2.675, 1.005, 1e23, 8.41e21, 5.5, 6.5,
        0.05, 0.15, 0.25, 0.35, 1.25, 1e100, 1e-100, 2.2250738585072014e-308,
    };
    double d;

    switch (drnd() % 8) {
    case 0: return edges[drnd() % (sizeof edges / sizeof edges[0])];
    case 1: d = nice[drnd() % (sizeof nice / sizeof nice[0])]; return dbits(drnd() % 2 ? -d : d);
    case 2: case 3: return drnd();                                       /* any bits */
    case 4: return dbits((double)(int64_t)(drnd() % 2000001 - 1000000) / 1000.0);
    case 5: return dbits((double)(int64_t)(drnd() % 100000) / (double)(1ULL << (drnd() % 20)));
    case 6: return dbits((double)(int64_t)drnd() * 1e-10);
    default: return dbits((double)(drnd() % 1000000000000ULL));
    }
}

static uint32_t some_float(void)
{
    static const uint32_t edges[] = {
        0, 0x80000000, 1, 0x80000001, 0x007FFFFF, 0x00800000, 0x7F7FFFFF, 0xFF7FFFFF,
        0x7F800000, 0xFF800000, 0x7FC00000, 0xFFC00000,
    };
    float f;

    switch (drnd() % 6) {
    case 0: return edges[drnd() % (sizeof edges / sizeof edges[0])];
    case 1: case 2: return (uint32_t)drnd();
    case 3: f = (float)((double)(int64_t)(drnd() % 2000001 - 1000000) / 1000.0); return fbits(f);
    case 4: f = (float)(drnd() % 100000) / (float)(1U << (drnd() % 16)); return fbits(f);
    default: f = flt((uint32_t)drnd()) ; return fbits(f);
    }
}

/* A loop over the values in array NAME, printing each with FN (print or
 * eprint) plainly and at K places, k going round 0 ... 17; X is the
 * register they pass through. */
static void print_loop(FILE *g, const char *name, int n, const char *fn, const char *x,
                       const char *kind)
{
    int k;

    fprintf(g, "    mov 0, i\n    mov 0, k\n    loop {\n        cmp %d, i\n        jge break\n"
               "        mov %s[i], %s\n        mov %s as %s, %s\n"
               "        call %s(%s, \" \")\n", n, name, kind[1] == '6' ? "b" : "b32",
            kind[1] == '6' ? "b" : "b32", kind, x, fn, x);
    for (k = 0; k < 18; k++)
        fprintf(g, "        if k = %d {\n            call %s(places(%s, %d), \"\\n\")\n"
                   "        }\n", k, fn, x, k);
    fprintf(g, "        inc i\n        inc k\n        if k = 18 {\n            mov 0, k\n"
               "        }\n    }\n");
}

static int decimals(const char *dir, int count, int values)
{
    int prog, per = values / count, i, k, n64, n32;
    char path[512], text[2048];
    FILE *g, *o, *e;

    for (prog = 1; prog <= count; prog++) {
        uint64_t *v64;
        uint32_t *v32;

        n64 = per * 4 / 5;
        n32 = per - n64;
        v64 = malloc(sizeof *v64 * (size_t)n64);
        v32 = malloc(sizeof *v32 * (size_t)n32);
        snprintf(path, sizeof path, "%s/dec%d.j10", dir, prog);
        g = fopen(path, "w");
        snprintf(path, sizeof path, "%s/dec%d.out", dir, prog);
        o = fopen(path, "w");
        snprintf(path, sizeof path, "%s/dec%d.err", dir, prog);
        e = fopen(path, "w");
        if (g == NULL || o == NULL || e == NULL || v64 == NULL || v32 == NULL) {
            fprintf(stderr, "printagree: cannot write in %s\n", dir);
            return 2;
        }
        for (i = 0; i < n64; i++)
            v64[i] = some_double();
        for (i = 0; i < n32; i++)
            v32[i] = some_float();
        /* The first program starts with every edge value at every place
         * count: each 18 times in a row, as k goes round 0 ... 17. */
        if (prog == 1) {
            for (i = 0; i < NEDGES64 * 18 && i < n64; i++)
                v64[i] = edges64[i / 18];
            for (i = 0; i < NEDGES32 * 18 && i < n32; i++)
                v32[i] = edges32[i / 18];
        }
        fprintf(g, "program dec%d\nuse print\n\ndata    v64 : u64[%d] = {\n", prog, n64);
        for (i = 0; i < n64; i++)
            fprintf(g, "            0x%llx%s\n", (unsigned long long)v64[i],
                    i + 1 < n64 ? "," : " }");
        fprintf(g, "        v32 : u32[%d] = {\n", n32);
        for (i = 0; i < n32; i++)
            fprintf(g, "            0x%x%s\n", v32[i], i + 1 < n32 ? "," : " }");
        fprintf(g, "\nfunctions\n    start()\n\ncode\nfunction start {\n"
                   "    regs  rbx i : i64\n          r12 k : i64\n          r13 b : u64\n"
                   "          r13 b32 : u32\n          xmm1 x : f64\n          xmm2 h : f32\n\n");
        print_loop(g, "v64", n64, "print", "x", "f64");
        print_loop(g, "v32", n32, "eprint", "h", "f32");
        fprintf(g, "    call exit(0)\n}\n");
        for (i = 0, k = 0; i < n64; i++, k = (k + 1) % 18) {
            shortest(text, dbl(v64[i]), 64);
            fprintf(o, "%s ", text);
            places_text(text, sizeof text, dbl(v64[i]), k);
            fprintf(o, "%s\n", text);
        }
        for (i = 0, k = 0; i < n32; i++, k = (k + 1) % 18) {
            shortest(text, flt(v32[i]), 32);
            fprintf(e, "%s ", text);
            places_text(text, sizeof text, flt(v32[i]), k);
            fprintf(e, "%s\n", text);
        }
        fclose(g);
        fclose(o);
        fclose(e);
        free(v64);
        free(v32);
    }
    printf("%d\n", per * count);
    return 0;
}

int main(int argc, char **argv)
{
    int count, n, i, r, k;
    char path[512];

    if (argc == 5 && strcmp(argv[1], "--decimals") == 0)
        return decimals(argv[2], atoi(argv[3]), atoi(argv[4]));
    if (argc != 3) {
        fprintf(stderr, "usage: printagree DIR COUNT\n");
        return 2;
    }
    count = atoi(argv[2]);
    for (n = 1; n <= count; n++) {
        snprintf(path, sizeof path, "%s/print%d.j10", argv[1], n);
        f = fopen(path, "w");
        snprintf(path, sizeof path, "%s/print%d.out", argv[1], n);
        out = fopen(path, "w");
        snprintf(path, sizeof path, "%s/print%d.err", argv[1], n);
        err = fopen(path, "w");
        if (f == NULL || out == NULL || err == NULL) {
            fprintf(stderr, "printagree: cannot write in %s\n", argv[1]);
            return 2;
        }
        fprintf(f, "program print%d\nuse print\n\ndata", n);
        for (k = 0; k < 8; k++)
            for (i = 0; i < 32; i++)
                fprintf(f, "%s d_%s_%d : %s = 0\n", k == 0 && i == 0 ? "   " : "       ",
                        types[k], i, types[k]);
        fprintf(f, "\nbuffers some : u8[16]\n\ntext    words = \"some words\"\n"
                   "        long_text = \"");
        for (i = 0; i < 300; i++)
            fputs("0123456789abcdef", f);
        fprintf(f, "\"\n\n");
        fprintf(f, "functions\n    start()\n\ncode\nfunction start {\n    regs");
        for (r = 0; r < NREGS; r++)
            for (k = 0; k < 8; k++)
                fprintf(f, "%s%s %s_%s : %s\n", r == 0 && k == 0 ? "  " : "          ",
                        regs[r], regs[r], types[k], types[k]);
        for (r = 0; r < NREGS; r++)
            fprintf(f, "          %s %s_ptr : *u8\n", regs[r], regs[r]);
        fprintf(f, "    stack");
        for (k = 0; k < 8; k++)
            for (i = 0; i < 4; i++)
                fprintf(f, "%s s_%s_%d : %s\n", k == 0 && i == 0 ? "" : "         ", types[k],
                        i, types[k]);
        fprintf(f, "\n");
        /* The text behind the pointers: "from a pointer" and a zero. */
        {
            const char *text = "from a pointer";

            for (i = 0; text[i] != '\0'; i++)
                fprintf(f, "    mov '%c', some[%d]\n", text[i], i);
        }
        for (k = 0; k < 40; k++)
            one_print(k);
        fprintf(f, "    call exit(0)\n}\n");
        fclose(f);
        fclose(out);
        fclose(err);
    }
    printf("%d\n", nvalues);
    return 0;
}

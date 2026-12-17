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
 */
#include <inttypes.h>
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

int main(int argc, char **argv)
{
    int count, n, i, r, k;
    char path[512];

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

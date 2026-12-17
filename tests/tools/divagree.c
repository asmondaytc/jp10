/*
 * divagree.c - check div and idiv against C (chapter 4).  It shares no
 * code with jp10.
 *
 *   divagree DIR COUNT [nowrap]
 *
 * writes DIR/divN.j10 and DIR/divN.cases for N = 1 ... COUNT, and prints
 * how many cases it wrote.  Each case divides one value by another:
 *
 *   - signed and unsigned, every size for each value, mixed;
 *   - random values and edge ones: 0, 1, -1, the lowest and the highest;
 *     for i8 and i16 the lowest divided by -1 too, which wraps;
 *   - each value a constant, in a register (rax and rdx among them), in
 *     data or on the stack;
 *   - the quotient, the remainder, or both, each kept in a register (rax,
 *     rdx and r11 among them, so the answers sometimes swap places) or in
 *     memory, in the answer's own type or a wider one.
 *
 * Then each answer is compared with what C works out.  With "nowrap",
 * the i8 and i16 cases that wrap are left out, so the programs also run
 * with --check, which stops on them.  A program exits
 * with 0, or the number of the first case that disagrees; line N of
 * divN.cases says what case N was.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint64_t seed = 0x5DEECE66DULL;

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

static const int sizes[] = { 8, 16, 32, 64 };

/* Registers values may live in, and those answers may go to. */
static const char *const value_regs[] = { "rax", "rdx", "rbx", "rcx", "rsi" };
static const char *const answer_regs[] = { "rax", "rdx", "r11", "rdi", "r8" };

static FILE *f, *cases;
static int ncases, total;    /* cases in this program, and in all */
static int no_wrap;     /* leave out i8 and i16 lowest / -1, for --check */

/* A value of the type, as a signed or unsigned number in 64 bits. */
static int64_t cut_signed(int64_t v, int bits)
{
    if (bits == 64)
        return v;
    v &= (int64_t)((1ULL << bits) - 1);
    if (v >> (bits - 1) & 1)
        v -= (int64_t)(1ULL << bits);
    return v;
}

static uint64_t cut_unsigned(uint64_t v, int bits)
{
    return bits == 64 ? v : v & ((1ULL << bits) - 1);
}

static const char *num_text(int64_t sv, uint64_t uv, int is_signed)
{
    static char buf[4][32];
    static int which;
    char *b = buf[which++ % 4];

    if (is_signed)
        snprintf(b, 32, "%lld", (long long)sv);
    else
        snprintf(b, 32, "%llu", (unsigned long long)uv);
    return b;
}

/* A random value of the type, often an edge one. */
static void pick(int bits, int is_signed, int64_t *sv, uint64_t *uv)
{
    unsigned k = rnd(10);
    uint64_t v = rnd64();

    if (k == 0)
        v = 0;
    else if (k == 1)
        v = 1;
    else if (k == 2)
        v = (uint64_t)-1;
    else if (k == 3)
        v = is_signed ? 1ULL << (bits - 1) : (uint64_t)-1;     /* lowest, or highest */
    else if (k == 4)
        v = is_signed ? (1ULL << (bits - 1)) - 1 : 0;           /* highest */
    else if (k == 5)
        v = rnd(20);
    *sv = cut_signed((int64_t)v, bits);
    *uv = cut_unsigned(v, bits);
}

/* Put a value somewhere: returns the text of the place, or the constant. */
static const char *place_value(int role, int where, int bits, int is_signed, int64_t sv,
                               uint64_t uv, int *in_reg, const char *avoid)
{
    static char buf[2][40];
    char *b = buf[role];
    char t[8];

    snprintf(t, sizeof t, "%c%d", is_signed ? 'i' : 'u', bits);
    *in_reg = -1;
    if (where == 0) {
        snprintf(b, 40, "%s", num_text(sv, uv, is_signed));
        return b;
    }
    if (where == 1) {
        int r;

        do {
            r = (int)rnd(5);
        } while (avoid != NULL && strcmp(value_regs[r], avoid) == 0);
        *in_reg = r;
        snprintf(b, 40, "v%d_%s_%s", role, value_regs[r], t);
    } else if (where == 2) {
        snprintf(b, 40, "d%d_%s", role, t);
    } else {
        snprintf(b, 40, "s%d_%s", role, t);
    }
    fprintf(f, "    mov %s, %s\n", num_text(sv, uv, is_signed), b);
    return b;
}

/* Does comparing with this constant need a scratch register?  A 64-bit
 * constant beyond 32 bits with its sign does.  Then the compare names rcx,
 * which holds no answer, so r11 keeps any answer in it. */
static const char *via_for(int64_t sv, uint64_t uv, int is_signed, const char *place)
{
    int bits64 = strstr(place, "64") != NULL;
    int big = is_signed ? (sv < -2147483648LL || sv > 2147483647LL) : uv > 2147483647ULL;

    return bits64 && big ? " via rcx" : "";
}

static void one_case(void)
{
    int is_signed = (int)rnd(2);
    int abits = sizes[rnd(4)], bbits = sizes[rnd(4)];
    int awhere = (int)rnd(4), bwhere = (int)rnd(4);     /* 0: a constant */
    int W;
    int64_t as, bs, q_s = 0, r_s = 0;
    uint64_t au, bu, q_u = 0, r_u = 0;
    int areg, breg, form = (int)rnd(3), i;
    const char *at, *bt;
    char atext[40], btext[40], ans[2][40];
    int rbits, qbits;

    /* Two constants are refused; a constant takes the other value's type. */
    if (awhere == 0 && bwhere == 0)
        bwhere = 2;
    if (awhere == 0)
        abits = bbits;
    if (bwhere == 0)
        bbits = abits;
    rbits = abits < bbits ? abits : bbits;
    qbits = bbits;
    W = abits > bbits ? abits : bbits;
    if (W < 32)
        W = 32;
    for (;;) {
        pick(abits, is_signed, &as, &au);
        pick(bbits, is_signed, &bs, &bu);
        if ((is_signed ? as : (int64_t)au) == 0)
            continue;
        /* The lowest divided by -1 stops the program at 32 and 64 bits,
         * and in a --check build at every size. */
        if (is_signed && as == -1 && (bbits >= 32 || no_wrap)
            && bs == cut_signed((int64_t)(1ULL << (bbits - 1)), bbits))
            continue;
        break;
    }
    if (is_signed) {
        /* Done at W bits, then cut to the answers' types: C does the same
         * for the sizes where nothing traps. */
        q_s = cut_signed(bs / as, qbits);
        r_s = cut_signed(bs % as, rbits);
    } else {
        q_u = cut_unsigned(bu / au, qbits);
        r_u = cut_unsigned(bu % au, rbits);
    }

    at = place_value(0, awhere, abits, is_signed, as, au, &areg, NULL);
    snprintf(atext, sizeof atext, "%s", at);
    bt = place_value(1, bwhere, bbits, is_signed, bs, bu, &breg,
                     areg >= 0 ? value_regs[areg] : "");
    snprintf(btext, sizeof btext, "%s", bt);

    /* The answers: quotient, remainder, or both (form 0, 1, 2), each in a
     * register or in memory, in its own type or a wider one. */
    {
        int reg_of[2] = { -1, -1 };
        char desc[160];

        for (i = 0; i < 2; i++) {
            int bits = i == 0 ? qbits : rbits;
            int dbits = rnd(3) == 0 ? 64 : bits;
            char t[8];

            snprintf(t, sizeof t, "%c%d", is_signed ? 'i' : 'u', dbits);
            if (rnd(2)) {
                do {
                    reg_of[i] = (int)rnd(5);
                } while (i == 1 && reg_of[1] == reg_of[0]);
                snprintf(ans[i], 40, "a%d_%s_%s", i, answer_regs[reg_of[i]], t);
            } else {
                snprintf(ans[i], 40, "m%d_%s", i, t);
            }
        }
        fprintf(f, "    %s %s, %s -> %s%s%s\n", is_signed ? "idiv" : "div", atext, btext,
                form == 1 ? "_" : ans[0], form == 0 ? "" : ", ", form == 0 ? "" : ans[1]);
        snprintf(desc, sizeof desc, "%s %s, %s with %s and %s", is_signed ? "idiv" : "div",
                 atext, btext, num_text(as, au, is_signed), num_text(bs, bu, is_signed));
        if (form != 1) {
            fprintf(f, "    cmp %s, %s%s\n    je { call exit(%d) }\n",
                    num_text(q_s, q_u, is_signed), ans[0],
                    via_for(q_s, q_u, is_signed, ans[0]), ++ncases);
            fprintf(cases, "%s: the quotient should be %s\n", desc,
                    num_text(q_s, q_u, is_signed));
        }
        if (form != 0) {
            fprintf(f, "    cmp %s, %s%s\n    je { call exit(%d) }\n",
                    num_text(r_s, r_u, is_signed), ans[1],
                    via_for(r_s, r_u, is_signed, ans[1]), ++ncases);
            fprintf(cases, "%s: the remainder should be %s\n", desc,
                    num_text(r_s, r_u, is_signed));
        }
    }
}

int main(int argc, char **argv)
{
    static const char *const types[] = { "i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64" };
    int count, n, i, k, r;
    char path[512];

    if (argc != 3 && argc != 4) {
        fprintf(stderr, "usage: divagree DIR COUNT [nowrap]\n");
        return 2;
    }
    no_wrap = argc == 4;
    count = atoi(argv[2]);
    for (n = 1; n <= count; n++) {
        snprintf(path, sizeof path, "%s/div%d.j10", argv[1], n);
        f = fopen(path, "w");
        snprintf(path, sizeof path, "%s/div%d.cases", argv[1], n);
        cases = fopen(path, "w");
        if (f == NULL || cases == NULL) {
            fprintf(stderr, "divagree: cannot write in %s\n", argv[1]);
            return 2;
        }
        fprintf(f, "program div%d\n\ndata", n);
        for (k = 0; k < 2; k++)
            for (i = 0; i < 8; i++)
                fprintf(f, "%s d%d_%s : %s = 0\n", k == 0 && i == 0 ? "   " : "       ", k,
                        types[i], types[i]);
        for (k = 0; k < 2; k++)
            for (i = 0; i < 8; i++)
                fprintf(f, "        m%d_%s : %s = 0\n", k, types[i], types[i]);
        fprintf(f, "\nfunctions\n    start()\n\ncode\nfunction start {\n    regs");
        {
            int first = 1;

            for (k = 0; k < 2; k++)
                for (r = 0; r < 5; r++)
                    for (i = 0; i < 8; i++) {
                        fprintf(f, "%s%s v%d_%s_%s : %s\n", first ? "  " : "          ",
                                value_regs[r], k, value_regs[r], types[i], types[i]);
                        first = 0;
                    }
            for (k = 0; k < 2; k++)
                for (r = 0; r < 5; r++)
                    for (i = 0; i < 8; i++)
                        fprintf(f, "          %s a%d_%s_%s : %s\n", answer_regs[r], k,
                                answer_regs[r], types[i], types[i]);
        }
        fprintf(f, "    stack");
        for (k = 0; k < 2; k++)
            for (i = 0; i < 8; i++)
                fprintf(f, "%s s%d_%s : %s\n", k == 0 && i == 0 ? "" : "         ", k,
                        types[i], types[i]);
        fprintf(f, "\n");
        /* A program exits with an 8-bit status: below 256 cases. */
        ncases = 0;
        for (k = 0; k < 60 && ncases < 250; k++)
            one_case();
        total += ncases;
        fprintf(f, "    call exit(0)\n}\n");
        fclose(f);
        fclose(cases);
    }
    printf("%d\n", total);
    return 0;
}

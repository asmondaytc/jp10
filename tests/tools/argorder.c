/*
 * argorder.c - check that arguments are loaded in a safe order
 * (chapter 5, "Arguments").
 *
 *   argorder DIR
 *
 * writes DIR/argorderN.j10 and DIR/argorderN.cases.  Every case calls a
 * function whose arguments are in rdi, rsi, rdx and rcx, passing
 * variables that already sit in those same registers, in some order:
 * every order of 1, 2, 3 and 4 arguments (swaps and longer circles
 * included), then random calls that also repeat a variable, pass
 * constants and variables in memory, and mix sizes.  The function stores
 * each argument in a variable; start compares each with the value worked
 * out here, in C, and exits with the case number if one is wrong.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint64_t seed = 0xA5A5F00D12345ULL;

static uint64_t rnd64(void)
{
    seed ^= seed >> 12;
    seed ^= seed << 25;
    seed ^= seed >> 27;
    return seed * 2685821657736338717ULL;
}

static unsigned rnd(unsigned n)
{
    return (unsigned)(rnd64() >> 33) % n;
}

typedef struct {
    char letter;
    int bits;
} Ty;

static const Ty types[8] = {
    { 'i', 8 }, { 'i', 16 }, { 'i', 32 }, { 'i', 64 },
    { 'u', 8 }, { 'u', 16 }, { 'u', 32 }, { 'u', 64 }
};

static uint64_t mask(int bits)
{
    return bits == 64 ? ~0ULL : (1ULL << bits) - 1;
}

/* The bits of v made wider, as the processor extends type t. */
static uint64_t widen(uint64_t v, Ty t)
{
    v &= mask(t.bits);
    if (t.letter == 'i' && t.bits < 64 && ((v >> (t.bits - 1)) & 1))
        v |= ~mask(t.bits);
    return v;
}

static int holds(Ty a, Ty b)
{
    if (a.letter == b.letter)
        return a.bits <= b.bits;
    return a.letter == 'u' && b.letter == 'i' && a.bits < b.bits;
}

static const char *tname(Ty t)
{
    static char buf[8][8];
    static int which = 0;
    char *b = buf[which++ % 8];

    snprintf(b, 8, "%c%d", t.letter, t.bits);
    return b;
}

static const char *literal(uint64_t v, Ty t)
{
    static char buf[8][32];
    static int which = 0;
    char *b = buf[which++ % 8];

    v &= mask(t.bits);
    if (t.letter == 'i')
        snprintf(b, 32, "%lld", (long long)widen(v, t));
    else
        snprintf(b, 32, "%llu", (unsigned long long)v);
    return b;
}

/* The four registers, and start's names for them: one name per register
 * and type, so a case can choose the type (two names for one register). */
static const char *const regs[4] = { "rdi", "rsi", "rdx", "rcx" };

#define MAX_CASES 60

/* The program being written: its declarations, bodies and start. */
static char decl_text[100000], body_text[100000], start_text[300000];
static size_t dlen, blen, slen;
static FILE *cases;
static int file_no, ncases;
static const char *dir;

#define APPEND(buf, len, ...) \
    ((len) += (size_t)snprintf((buf) + (len), sizeof (buf) - (len), __VA_ARGS__))

static void flush_program(void)
{
    char path[512];
    FILE *out;
    int r, t, o;

    if (ncases == 0)
        return;
    snprintf(path, sizeof path, "%s/argorder%d.j10", dir, file_no);
    out = fopen(path, "w");
    if (out == NULL) {
        fprintf(stderr, "argorder: cannot write %s\n", path);
        exit(2);
    }
    fprintf(out, "program argorder\n\ndata");
    /* Where each function stores its arguments, one per place and type,
     * and a variable of each type to pass from memory. */
    for (o = 0; o < 4; o++)
        for (t = 0; t < 8; t++)
            fprintf(out, "%s o%d_%s : %s = 0\n", o + t ? "       " : "   ", o,
                    tname(types[t]), tname(types[t]));
    for (t = 0; t < 8; t++)
        fprintf(out, "        m_%s : %s = 0\n", tname(types[t]), tname(types[t]));
    fprintf(out, "\nfunctions\n%s    start()\n\ncode\n%s", decl_text, body_text);
    fprintf(out, "function start {\n");
    for (r = 0; r < 4; r++)
        for (t = 0; t < 8; t++)
            fprintf(out, "%s%s %s_%s : %s\n", r + t ? "          " : "    regs  ", regs[r],
                    regs[r] + 1, tname(types[t]), tname(types[t]));
    fprintf(out, "%s    call exit(0)\n}\n", start_text);
    fclose(out);
    fclose(cases);
    cases = NULL;
    dlen = blen = slen = 0;
    ncases = 0;
}

static int type_index(Ty t)
{
    int i;

    for (i = 0; i < 8; i++)
        if (types[i].letter == t.letter && types[i].bits == t.bits)
            return i;
    return 0;
}

/*
 * One call.  k parameters in rdi, rsi, rdx, rcx (in that order), of types
 * ptype.  Argument i comes from: 'r' register src[i] with type atype[i],
 * 'm' a variable in memory of type atype[i], or 'k' a constant.
 */
static void one_case(int k, const Ty *ptype, const char *kind, const int *src,
                     const Ty *atype, const char *desc)
{
    uint64_t value[4] = { 0, 0, 0, 0 };     /* by register */
    uint64_t mem[8] = { 0 };                /* by type */
    uint64_t konst[4] = { 0, 0, 0, 0 };
    int i, n;
    char path[512];

    if (ncases == MAX_CASES)
        flush_program();
    if (cases == NULL) {
        file_no++;
        snprintf(path, sizeof path, "%s/argorder%d.cases", dir, file_no);
        cases = fopen(path, "w");
        if (cases == NULL)
            exit(2);
    }
    n = ++ncases;
    fprintf(cases, "%s\n", desc);

    /* The function: it stores each argument where start can see it. */
    APPEND(decl_text, dlen, "    g%d(", n);
    for (i = 0; i < k; i++)
        APPEND(decl_text, dlen, "%s%s a%d: %s", i ? ", " : "", regs[i], i, tname(ptype[i]));
    APPEND(decl_text, dlen, ")\n        changes");
    for (i = 0; i < k; i++)
        APPEND(decl_text, dlen, "%s o%d_%s", i ? "," : "", i, tname(ptype[i]));
    APPEND(decl_text, dlen, "\n\n");
    APPEND(body_text, blen, "function g%d {\n", n);
    for (i = 0; i < k; i++)
        APPEND(body_text, blen, "    mov a%d, o%d_%s\n", i, i, tname(ptype[i]));
    APPEND(body_text, blen, "}\n\n");

    /* The values, the call, and the checks. */
    APPEND(start_text, slen, "\n    # case %d: %s\n", n, desc);
    for (i = 0; i < k; i++) {
        if (kind[i] == 'r') {
            value[src[i]] = rnd64();
            APPEND(start_text, slen, "    mov %s, %s_%s\n", literal(value[src[i]], atype[i]),
                   regs[src[i]] + 1, tname(atype[i]));
        } else if (kind[i] == 'm') {
            mem[type_index(atype[i])] = rnd64();
            APPEND(start_text, slen, "    mov %s, m_%s\n",
                   literal(mem[type_index(atype[i])], atype[i]), tname(atype[i]));
        } else {
            konst[i] = widen(rnd64(), ptype[i]) & mask(ptype[i].bits);
        }
    }
    APPEND(start_text, slen, "    call g%d(", n);
    for (i = 0; i < k; i++) {
        APPEND(start_text, slen, "%s", i ? ", " : "");
        if (kind[i] == 'r')
            APPEND(start_text, slen, "%s_%s", regs[src[i]] + 1, tname(atype[i]));
        else if (kind[i] == 'm')
            APPEND(start_text, slen, "m_%s", tname(atype[i]));
        else
            APPEND(start_text, slen, "%s", literal(konst[i], ptype[i]));
    }
    APPEND(start_text, slen, ")\n");
    for (i = 0; i < k; i++) {
        uint64_t want;

        if (kind[i] == 'r')
            want = widen(value[src[i]], atype[i]);
        else if (kind[i] == 'm')
            want = widen(mem[type_index(atype[i])], atype[i]);
        else
            want = konst[i];
        APPEND(start_text, slen, "    cmp %s, o%d_%s\n    je { call exit(%d) }\n",
               literal(want, ptype[i]), i, tname(ptype[i]), n);
    }
}

/* A type that a parameter of type p can take from: p itself, or smaller. */
static Ty smaller_or_same(Ty p)
{
    int tries;

    for (tries = 0; tries < 50; tries++) {
        Ty t = types[rnd(8)];

        if (holds(t, p))
            return t;
    }
    return p;
}

/* Every order of k variables, already in the k parameter registers. */
static void permutations(int k)
{
    int perm[4] = { 0, 1, 2, 3 };
    int c[4] = { 0, 0, 0, 0 }, i = 0;

    /* Heap's algorithm: each order once. */
    for (;;) {
        Ty ptype[4], atype[4];
        char kind[4];
        int j, src[4], len;
        char desc[200];

        for (j = 0; j < k; j++) {
            ptype[j] = types[rnd(8)];
            atype[j] = rnd(2) ? ptype[j] : smaller_or_same(ptype[j]);
            kind[j] = 'r';
            src[j] = perm[j];
        }
        len = snprintf(desc, sizeof desc, "%d arguments, from", k);
        for (j = 0; j < k; j++)
            len += snprintf(desc + len, sizeof desc - (size_t)len, " %s", regs[perm[j]]);
        one_case(k, ptype, kind, src, atype, desc);

        while (i < k && c[i] >= i) {
            c[i] = 0;
            i++;
        }
        if (i >= k)
            break;
        {
            int a = (i % 2 == 0) ? 0 : c[i], t = perm[a];

            perm[a] = perm[i];
            perm[i] = t;
        }
        c[i]++;
        i = 0;
    }
}

int main(int argc, char **argv)
{
    int k, n;

    if (argc != 2) {
        fprintf(stderr, "usage: argorder DIR\n");
        return 2;
    }
    dir = argv[1];

    for (k = 1; k <= 4; k++)
        permutations(k);

    /* Random calls: repeated variables, memory, constants, mixed sizes. */
    for (n = 0; n < 120; n++) {
        Ty ptype[4], atype[4], rtype[4];
        char kind[4];
        int src[4] = { 0, 0, 0, 0 }, j, have[4] = { 0, 0, 0, 0 }, mem_used[8] = { 0 };

        k = 1 + (int)rnd(4);
        for (j = 0; j < k; j++) {
            unsigned w = rnd(10);

            ptype[j] = types[rnd(8)];
            if (w < 6) {
                /* A register, maybe one already passed: one type for it. */
                kind[j] = 'r';
                src[j] = (int)rnd(4);
                if (!have[src[j]]) {
                    rtype[src[j]] = smaller_or_same(ptype[j]);
                    have[src[j]] = 1;
                }
                atype[j] = rtype[src[j]];
                if (!holds(atype[j], ptype[j]))
                    ptype[j] = atype[j];
            } else if (w < 8) {
                kind[j] = 'm';
                atype[j] = smaller_or_same(ptype[j]);
                if (mem_used[type_index(atype[j])]) {
                    kind[j] = 'k';          /* one value per memory variable */
                    atype[j] = ptype[j];
                } else {
                    mem_used[type_index(atype[j])] = 1;
                }
            } else {
                kind[j] = 'k';
                atype[j] = ptype[j];
            }
        }
        /* A register passed twice is set twice in start; the second value
         * is the one both arguments carry, and one_case expects that. */
        one_case(k, ptype, kind, src, atype, "random mix");
    }
    flush_program();
    printf("%d\n", file_no);
    return 0;
}

/*
 * agree.c - write JP10 programs that check jp10 against C (chapter 10,
 * "Agrees with C").
 *
 *   agree DIR
 *
 * writes DIR/agree1.j10, DIR/agree2.j10 ... and for each one a .cases
 * file with one line per case.  Each program sets up values, runs one
 * instruction, and compares the answer with the one worked out here, in
 * C.  A guard variable after the destination catches a store that is too
 * wide.  The first wrong answer exits with the number of its case; a program
 * that agrees on everything exits with 0.
 *
 * The answers always come from this file, never from jp10.  Values are
 * random, from a fixed seed so that a failure can be repeated, plus the
 * edge values of every type.  It covers:
 *
 *   - mov, add, sub, and, or, xor and imul, for every pair of sizes that
 *     is allowed, with the source a constant, a register or memory, and
 *     the destination a register or memory, and via for scratch work
 *   - cmp and test for every pair that can be compared
 *   - inc, dec, neg, not, shl, shr, sar, rol and ror on every type,
 *     including variable counts of the type's size or more
 *   - fit for every pair that needs it, both fitting and not
 *   - every jump, taken and not taken, after each kind of instruction
 *     whose flags it can use, including jo and jno
 *   - if with && and ||
 *
 * At the end it checks that every jump was tested both taken and not
 * taken, and stops with an error if one was not.
 */
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* A wider number type, for comparing values of any two types. */
__extension__ typedef __int128 wide;

/* ------------------------------------------------------------------ */
/* Types and values                                                   */
/* ------------------------------------------------------------------ */

typedef struct {
    char letter;    /* 'i' or 'u' */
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

/* A value is kept as its bits, in the low 'bits' bits of a uint64_t. */
static uint64_t cut(uint64_t v, int bits)
{
    return v & mask(bits);
}

/* The bits read as a signed number of that size. */
static int64_t as_signed(uint64_t v, int bits)
{
    v = cut(v, bits);
    if (bits < 64 && ((v >> (bits - 1)) & 1))
        v |= ~mask(bits);
    return (int64_t)v;
}

/* The number the bits stand for in type t. */
static wide number(uint64_t v, Ty t)
{
    return t.letter == 'i' ? (wide)as_signed(v, t.bits) : (wide)cut(v, t.bits);
}

/* The bits of value v made wider, as the processor extends type t. */
static uint64_t widen(uint64_t v, Ty t)
{
    return t.letter == 'i' ? (uint64_t)as_signed(v, t.bits) : cut(v, t.bits);
}

static wide lowest(Ty t)
{
    return t.letter == 'u' ? 0 : -((wide)1 << (t.bits - 1));
}

static wide highest(Ty t)
{
    return t.letter == 'u' ? (wide)mask(t.bits) : ((wide)1 << (t.bits - 1)) - 1;
}

/* Does type b hold every value of type a?  (The rule of chapter 3.) */
static int holds(Ty a, Ty b)
{
    if (a.letter == b.letter)
        return a.bits <= b.bits;
    return a.letter == 'u' && b.letter == 'i' && a.bits < b.bits;
}

static int same(Ty a, Ty b)
{
    return a.letter == b.letter && a.bits == b.bits;
}

static const char *tname(Ty t)
{
    static char buf[8][8];      /* several can be in one printf */
    static int which = 0;
    char *b = buf[which++ % 8];

    snprintf(b, 8, "%c%d", t.letter, t.bits);
    return b;
}

/* A value as JP10 source: decimal, sometimes hex for unsigned types. */
static const char *literal(uint64_t v, Ty t, int hex)
{
    static char buf[8][40];
    static int which = 0;
    char *b = buf[which++ % 8];

    if (t.letter == 'i')
        snprintf(b, 40, "%lld", (long long)as_signed(v, t.bits));
    else if (hex)
        snprintf(b, 40, "0x%llX", (unsigned long long)cut(v, t.bits));
    else
        snprintf(b, 40, "%llu", (unsigned long long)cut(v, t.bits));
    return b;
}

/* xorshift64*: the same numbers on every run and every machine. */
static uint64_t seed = 0x2545F4914F6CDD1DULL;

static uint64_t rnd(void)
{
    seed ^= seed >> 12;
    seed ^= seed << 25;
    seed ^= seed >> 27;
    return seed * 2685821657736338717ULL;
}

/* A random value of type t: sometimes small, sometimes any size. */
static uint64_t random_value(Ty t)
{
    uint64_t r = rnd();

    switch (rnd() % 4) {
    case 0: r %= 16; if (t.letter == 'i' && (rnd() & 1)) r = (uint64_t)-(int64_t)r; break;
    case 1: r %= 1000; break;
    default: break;
    }
    return cut(r, t.bits);
}

#define NEDGES 7

/* The edge values of a type, as bits. */
static uint64_t edge(Ty t, int i)
{
    uint64_t m = mask(t.bits);

    if (t.letter == 'i') {
        uint64_t min = 1ULL << (t.bits - 1), max = min - 1;
        uint64_t e[NEDGES] = { min, min + 1, m, 0, 1, max - 1, max };

        return cut(e[i], t.bits);
    } else {
        uint64_t e[NEDGES] = { 0, 1, 2, m >> 1, (m >> 1) + 1, m - 1, m };

        return e[i];
    }
}

/* ------------------------------------------------------------------ */
/* Flags, as the processor sets them                                  */
/* ------------------------------------------------------------------ */

typedef struct {
    int zf, sf, cf, of;
} Fl;

static Fl logic_flags(uint64_t r, int bits)
{
    Fl f;

    r = cut(r, bits);
    f.zf = r == 0;
    f.sf = (int)((r >> (bits - 1)) & 1);
    f.cf = 0;
    f.of = 0;
    return f;
}

/* dst + src, or dst - src, at the given size. */
static Fl add_flags(uint64_t dst, uint64_t src, int bits, int subtract)
{
    uint64_t a = cut(dst, bits), b = cut(src, bits);
    uint64_t r = cut(subtract ? a - b : a + b, bits);
    int sa = (int)((a >> (bits - 1)) & 1), sb = (int)((b >> (bits - 1)) & 1);
    int sr = (int)((r >> (bits - 1)) & 1);
    Fl f = logic_flags(r, bits);

    if (subtract) {
        f.cf = a < b;
        f.of = sa != sb && sr != sa;
    } else {
        f.cf = r < a;
        f.of = sa == sb && sr != sa;
    }
    return f;
}

/* The jumps, and whether each one is taken with these flags. */
static const char *const jump_names[14] = {
    "je", "jne", "jz", "jnz", "jl", "jle", "jg", "jge",
    "jb", "jbe", "ja", "jae", "jo", "jno"
};

static int taken_by_flags(int j, Fl f)
{
    switch (j) {
    case 0: case 2: return f.zf;
    case 1: case 3: return !f.zf;
    case 4:  return f.sf != f.of;
    case 5:  return f.zf || f.sf != f.of;
    case 6:  return !f.zf && f.sf == f.of;
    case 7:  return f.sf == f.of;
    case 8:  return f.cf;
    case 9:  return f.cf || f.zf;
    case 10: return !f.cf && !f.zf;
    case 11: return !f.cf;
    case 12: return f.of;
    default: return !f.of;
    }
}

/* After a compare of d against s, as numbers (not as flags). */
static int taken_by_compare(int j, wide d, wide s)
{
    switch (j) {
    case 0: case 2: return d == s;
    case 1: case 3: return d != s;
    case 4: case 8:  return d < s;
    case 5: case 9:  return d <= s;
    case 6: case 10: return d > s;
    default:         return d >= s;
    }
}

/* Which jumps can follow which instruction (chapter 4), as a bit mask. */
#define J_EQUAL     0x000Fu
#define J_SIGNED    0x00F0u
#define J_UNSIGNED  0x0F00u
#define J_OVERFLOW  0x3000u

/* How often each jump was tested taken, and not taken. */
static int seen_taken[14], seen_not[14];

/* ------------------------------------------------------------------ */
/* Writing programs                                                   */
/* ------------------------------------------------------------------ */

#define MAX_CASES 250   /* the case number is the exit status */

typedef struct {
    const char *dir;
    int file;           /* the number of the current program */
    FILE *out;
    FILE *cases;
    int ncases;
    char header[4096];  /* the start of every program of this kind */
} Writer;

static Writer W;

static void close_program(void)
{
    if (W.out == NULL)
        return;
    fprintf(W.out, "    call exit(0)\n}\n");
    fclose(W.out);
    fclose(W.cases);
    W.out = NULL;
}

static void open_program(void)
{
    char path[512];

    close_program();
    W.file++;
    snprintf(path, sizeof path, "%s/agree%d.j10", W.dir, W.file);
    W.out = fopen(path, "w");
    snprintf(path, sizeof path, "%s/agree%d.cases", W.dir, W.file);
    W.cases = fopen(path, "w");
    if (W.out == NULL || W.cases == NULL) {
        fprintf(stderr, "agree: cannot write in %s\n", W.dir);
        exit(1);
    }
    fprintf(W.out, "%s", W.header);
    W.ncases = 0;
}

/* Start a new kind of program, with its own variables. */
static void start_kind(const char *header)
{
    close_program();
    snprintf(W.header, sizeof W.header, "%s", header);
}

/* Start a case: returns its number, which is also its exit status. */
static int begin_case(const char *fmt, ...)
{
    char desc[300];
    va_list ap;

    if (W.out == NULL || W.ncases == MAX_CASES)
        open_program();
    va_start(ap, fmt);
    vsnprintf(desc, sizeof desc, fmt, ap);
    va_end(ap);
    W.ncases++;
    fprintf(W.cases, "%s\n", desc);
    fprintf(W.out, "\n    # case %d: %s\n", W.ncases, desc);
    return W.ncases;
}

/* Exit with the case number unless var holds the expected value. */
static void expect(int k, const char *var, uint64_t value, Ty t)
{
    fprintf(W.out, "    cmp %s, %s\n", literal(value, t, 0), var);
    fprintf(W.out, "    je { call exit(%d) }\n", k);
}

/*
 * gb sits straight after mb in memory and has the same size, so a store
 * into mb that is too wide changes it.  Its value never changes.
 */
static uint64_t guard_value(Ty t)
{
    return cut(0x5AA5C33C96699669ULL, t.bits);
}

/* After a case that wrote to mb: gb must be untouched. */
static void expect_guard(int k, Ty t)
{
    expect(k, "gb", guard_value(t), t);
}

/* The header of a program for a pair of types. */
static void pair_header(Ty a, Ty b)
{
    char h[1024];

    snprintf(h, sizeof h,
             "program agree\n\n"
             "data    ma : %s = 0\n"
             "        mb : %s = 0\n"
             "        gb : %s = %s\n"
             "        fl : u8 = 0\n\n"
             "functions\n    start()\n\n"
             "code\n"
             "function start {\n"
             "    regs  rbx ra : %s\n"
             "          r12 rb : %s\n",
             tname(a), tname(b), tname(b), literal(guard_value(b), b, 0),
             tname(a), tname(b));
    start_kind(h);
}

/* Operand names: the source is a constant, ra or ma; the destination rb or mb. */
static const char *src_name(int form, uint64_t v, Ty t)
{
    return form == 0 ? literal(v, t, rnd() % 3 == 0) : form == 1 ? "ra" : "ma";
}

static const char *dst_name(int form)
{
    return form == 0 ? "rb" : "mb";
}

static const char *form_name(int form)
{
    return form == 0 ? "constant" : form == 1 ? "register" : "memory";
}

/* Put the starting values in place. */
static void set_up(int sform, uint64_t a, Ty ta, int dform, uint64_t b, Ty tb)
{
    if (sform != 0)
        fprintf(W.out, "    mov %s, %s\n", literal(a, ta, 0), sform == 1 ? "ra" : "ma");
    fprintf(W.out, "    mov %s, %s\n", literal(b, tb, 0), dst_name(dform));
}

/* ------------------------------------------------------------------ */
/* mov, add, sub, and, or, xor, imul                                  */
/* ------------------------------------------------------------------ */

static const char *const arith_ops[] = { "mov", "add", "sub", "and", "or", "xor", "imul" };

/* The answer of 'op src, dst' at the destination's size. */
static uint64_t arith(int op, uint64_t src, Ty ta, uint64_t dst, Ty tb)
{
    uint64_t s = cut(widen(src, ta), tb.bits), d = cut(dst, tb.bits);

    switch (op) {
    case 0: return s;
    case 1: return cut(d + s, tb.bits);
    case 2: return cut(d - s, tb.bits);
    case 3: return d & s;
    case 4: return d | s;
    case 5: return d ^ s;
    default: return cut(d * s, tb.bits);
    }
}

/* The flags after 'op src, dst', for the jump cases. */
static Fl arith_flags(int op, uint64_t src, Ty ta, uint64_t dst, Ty tb)
{
    uint64_t s = cut(widen(src, ta), tb.bits);
    uint64_t r = arith(op, src, ta, dst, tb);
    Fl f;

    if (op == 1)
        return add_flags(dst, s, tb.bits, 0);
    if (op == 2)
        return add_flags(dst, s, tb.bits, 1);
    if (op == 6) {
        /* imul: overflow when the signed answer does not fit. */
        wide full = (wide)as_signed(dst, tb.bits) * (wide)as_signed(s, tb.bits);

        f = logic_flags(r, tb.bits);
        f.of = f.cf = full != (wide)as_signed(r, tb.bits);
        return f;
    }
    return logic_flags(r, tb.bits);
}

/* The jumps that may follow op on the destination's type. */
static unsigned arith_jumps(int op, Ty tb)
{
    int sig = tb.letter == 'i';

    if (op == 0)
        return 0;                       /* mov leaves the flags alone */
    if (op == 6)
        return sig && tb.bits > 8 ? J_OVERFLOW : 0;
    if (op == 1 || op == 2)
        return J_EQUAL | (sig ? J_SIGNED | J_OVERFLOW : J_UNSIGNED);
    return J_EQUAL | (sig ? J_SIGNED : J_UNSIGNED);
}

/* A jump case: mov 0, fl; the instruction; J { mov 1, fl }. */
static void jump_case(int k, const char *line, int j, int taken)
{
    fprintf(W.out, "    mov 0, fl\n");
    fprintf(W.out, "%s", line);
    fprintf(W.out, "    %s { mov 1, fl }\n", jump_names[j]);
    expect(k, "fl", taken ? 0 : 1, types[4]);
    if (taken) seen_taken[j]++; else seen_not[j]++;
}

/*
 * For each jump, find values that take it and values that do not, and
 * write a case for each.
 */
static void arith_jump_cases(int op, Ty ta, Ty tb)
{
    unsigned allowed = arith_jumps(op, tb);
    int j, want, tries;

    for (j = 0; j < 14; j++) {
        if (!(allowed & (1u << j)))
            continue;
        for (want = 0; want < 2; want++) {
            for (tries = 0; tries < 400; tries++) {
                uint64_t a = tries < 49 ? edge(ta, tries % NEDGES) : random_value(ta);
                uint64_t b = tries < 49 ? edge(tb, tries / NEDGES) : random_value(tb);
                int sform = (int)(rnd() % 3), dform = (int)(rnd() % 2), k;
                char line[200];
                Fl f = arith_flags(op, a, ta, b, tb);

                if (taken_by_flags(j, f) != want)
                    continue;
                if (op == 6 && tb.bits == 8 && sform == 2 && dform == 1)
                    sform = 1;      /* that one needs via: tested elsewhere */
                k = begin_case("%s %s %s -> %s %s, then %s %s", arith_ops[op],
                               form_name(sform), tname(ta), form_name(dform + 1), tname(tb),
                               jump_names[j], want ? "taken" : "not taken");
                set_up(sform, a, ta, dform, b, tb);
                snprintf(line, sizeof line, "    %s %s, %s\n", arith_ops[op],
                         src_name(sform, a, ta), dst_name(dform));
                jump_case(k, line, j, want);
                break;
            }
        }
    }
}

static void arith_cases(Ty ta, Ty tb)
{
    int op, sform, dform, i;

    for (op = 0; op < 7; op++) {
        for (sform = 0; sform < 3; sform++) {
            for (dform = 0; dform < 2; dform++) {
                for (i = 0; i <= NEDGES; i++) {
                    uint64_t a = i < NEDGES ? edge(ta, i) : random_value(ta);
                    uint64_t b = i < NEDGES ? edge(tb, (i * 3 + 1) % NEDGES) : random_value(tb);
                    int need_via = op == 6 && tb.bits == 8 && sform == 2 && dform == 1;
                    int k = begin_case("%s %s %s -> %s %s%s", arith_ops[op], form_name(sform),
                                       tname(ta), form_name(dform + 1), tname(tb),
                                       need_via ? " via rdx" : "");

                    set_up(sform, a, ta, dform, b, tb);
                    fprintf(W.out, "    %s %s, %s%s\n", arith_ops[op], src_name(sform, a, ta),
                            dst_name(dform), need_via ? " via rdx" : "");
                    expect(k, dst_name(dform), arith(op, a, ta, b, tb), tb);
                    if (dform == 1)
                        expect_guard(k, tb);
                }
            }
        }

        /* Memory to memory with via, where the line needs a scratch register. */
        if (!(op == 6 && tb.bits == 8)) {
            uint64_t a = random_value(ta), b = random_value(tb);
            int k = begin_case("%s memory %s -> memory %s via rdx", arith_ops[op],
                               tname(ta), tname(tb));

            set_up(2, a, ta, 1, b, tb);
            fprintf(W.out, "    %s ma, mb via rdx\n", arith_ops[op]);
            expect(k, "mb", arith(op, a, ta, b, tb), tb);
            expect_guard(k, tb);
        }

        arith_jump_cases(op, ta, tb);
    }
}

/* ------------------------------------------------------------------ */
/* cmp and test                                                       */
/* ------------------------------------------------------------------ */

static void compare_cases(Ty ta, Ty tb)
{
    int test, j, want, tries;
    Ty big = holds(ta, tb) ? tb : ta;           /* the larger type */
    int sig = big.letter == 'i';
    unsigned allowed = J_EQUAL | (sig ? J_SIGNED : J_UNSIGNED);

    for (test = 0; test < 2; test++) {
        for (j = 0; j < 14; j++) {
            if (!(allowed & (1u << j)))
                continue;
            for (want = 0; want < 2; want++) {
                for (tries = 0; tries < 400; tries++) {
                    int sform = (int)(rnd() % 3), dform = (int)(rnd() % 2), k, t;
                    uint64_t a, b;
                    char line[200];
                    Ty tsrc = ta;

                    if (tries < 49) {
                        a = edge(ta, tries % NEDGES);
                        b = edge(tb, tries / NEDGES);
                    } else {
                        a = random_value(ta);
                        b = rnd() % 4 == 0 ? cut(widen(a, ta), tb.bits) : random_value(tb);
                    }
                    /* With a constant, the variable's type alone decides
                     * between signed and unsigned jumps. */
                    if (sform == 0 && (tb.letter == 'i') != sig)
                        sform = 1 + (int)(rnd() % 2);
                    if (sform == 0) {
                        /* A constant must fit the variable's type. */
                        if (number(a, ta) < lowest(tb) || number(a, ta) > highest(tb))
                            continue;
                        a = cut((uint64_t)number(a, ta), tb.bits);
                        tsrc = tb;
                    }

                    if (test) {
                        int w = tsrc.bits > tb.bits ? tsrc.bits : tb.bits;
                        Fl f = logic_flags(widen(a, tsrc) & widen(b, tb), w);

                        t = taken_by_flags(j, f);
                    } else {
                        t = taken_by_compare(j, number(b, tb), number(a, tsrc));
                    }
                    if (t != want)
                        continue;

                    k = begin_case("%s %s %s with %s %s, then %s %s", test ? "test" : "cmp",
                                   form_name(sform), tname(tsrc), form_name(dform + 1),
                                   tname(tb), jump_names[j], want ? "taken" : "not taken");
                    set_up(sform, a, tsrc, dform, b, tb);
                    snprintf(line, sizeof line, "    %s %s, %s\n", test ? "test" : "cmp",
                             src_name(sform, a, tsrc), dst_name(dform));
                    jump_case(k, line, j, want);
                    break;
                }
            }
        }
    }
}

/* ------------------------------------------------------------------ */
/* inc, dec, neg, not and the shifts, on one type                     */
/* ------------------------------------------------------------------ */

static const char *const unary_ops[] = { "inc", "dec", "neg", "not" };

static uint64_t unary(int op, uint64_t v, int bits)
{
    switch (op) {
    case 0: return cut(v + 1, bits);
    case 1: return cut(v - 1, bits);
    case 2: return cut(0 - v, bits);
    default: return cut(~v, bits);
    }
}

static Fl unary_flags(int op, uint64_t v, int bits)
{
    if (op == 0) return add_flags(v, 1, bits, 0);
    if (op == 1) return add_flags(v, 1, bits, 1);
    return add_flags(0, v, bits, 1);        /* neg is 0 - v */
}

static unsigned unary_jumps(int op, Ty t)
{
    int sig = t.letter == 'i';

    if (op == 3)
        return 0;                           /* not leaves the flags alone */
    if (op == 2)
        return J_EQUAL | (sig ? J_SIGNED | J_OVERFLOW : J_UNSIGNED);
    return J_EQUAL | (sig ? J_SIGNED | J_OVERFLOW : 0);   /* inc, dec: no carry */
}

static void unary_cases(Ty t)
{
    int op, form, i, j, want, tries;

    for (op = 0; op < 4; op++) {
        for (form = 0; form < 2; form++) {
            for (i = 0; i <= NEDGES; i++) {
                uint64_t v = i < NEDGES ? edge(t, i) : random_value(t);
                int k = begin_case("%s %s %s", unary_ops[op], form_name(form + 1), tname(t));

                fprintf(W.out, "    mov %s, %s\n", literal(v, t, 0), dst_name(form));
                fprintf(W.out, "    %s %s\n", unary_ops[op], dst_name(form));
                expect(k, dst_name(form), unary(op, v, t.bits), t);
                if (form == 1)
                    expect_guard(k, t);
            }
        }
        for (j = 0; j < 14; j++) {
            if (!(unary_jumps(op, t) & (1u << j)))
                continue;
            for (want = 0; want < 2; want++) {
                for (tries = 0; tries < 200; tries++) {
                    uint64_t v = tries < NEDGES ? edge(t, tries) : random_value(t);
                    int form = (int)(rnd() % 2), k;
                    char line[100];

                    if (taken_by_flags(j, unary_flags(op, v, t.bits)) != want)
                        continue;
                    k = begin_case("%s %s %s, then %s %s", unary_ops[op], form_name(form + 1),
                                   tname(t), jump_names[j], want ? "taken" : "not taken");
                    fprintf(W.out, "    mov %s, %s\n", literal(v, t, 0), dst_name(form));
                    snprintf(line, sizeof line, "    %s %s\n", unary_ops[op], dst_name(form));
                    jump_case(k, line, j, want);
                    break;
                }
            }
        }
    }
}

static uint64_t shift(const char *op, uint64_t v, int count, Ty t)
{
    uint64_t x = cut(v, t.bits);

    if (strcmp(op, "shl") == 0)
        return cut(x << count, t.bits);
    if (strcmp(op, "shr") == 0)
        return x >> count;
    /* rol and ror: an 8- or 16-bit value turns by the count left after
     * the processor's mask, modulo its size */
    if (strcmp(op, "rol") == 0 || strcmp(op, "ror") == 0) {
        int c = count % t.bits;

        if (c == 0)
            return x;
        if (strcmp(op, "ror") == 0)
            c = t.bits - c;
        return cut((x << c) | (x >> (t.bits - c)), t.bits);
    }
    /* sar: shift the signed value, filling with its sign */
    {
        int64_t s = as_signed(x, t.bits);

        return cut((uint64_t)(s < 0 ? ~(~s >> count) : s >> count), t.bits);
    }
}

static void shift_cases(Ty t)
{
    const char *ops[4] = { "shl", t.letter == 'i' ? "sar" : "shr", "rol", "ror" };
    int o, cform, dform, i;

    for (o = 0; o < 4; o++) {
        for (cform = 0; cform < 3; cform++) {
            for (dform = 0; dform < 2; dform++) {
                for (i = 0; i < 6; i++) {
                    int counts[6] = { 0, 1, t.bits / 2, t.bits - 1,
                                      (int)(rnd() % (uint64_t)t.bits),
                                      (int)(rnd() % (uint64_t)t.bits) };
                    int c = counts[i];
                    uint64_t v = i < 4 ? edge(t, (int)(rnd() % NEDGES)) : random_value(t);
                    int k = begin_case("%s by %s %d, %s %s", ops[o], form_name(cform), c,
                                       form_name(dform + 1), tname(t));

                    if (cform != 0)
                        fprintf(W.out, "    mov %d, %s\n", c, cform == 1 ? "ra" : "ma");
                    fprintf(W.out, "    mov %s, %s\n", literal(v, t, 0), dst_name(dform));
                    if (cform == 0)
                        fprintf(W.out, "    %s %d, %s\n", ops[o], c, dst_name(dform));
                    else
                        fprintf(W.out, "    %s %s, %s\n", ops[o], cform == 1 ? "ra" : "ma",
                                dst_name(dform));
                    expect(k, dst_name(dform), shift(ops[o], v, c, t), t);
                    if (dform == 1)
                        expect_guard(k, t);
                }
            }
        }

        /*
         * A variable count of the type's size or more follows the
         * processor's rule (chapter 4): only the low 5 bits of the count
         * are used, or the low 6 for a 64-bit value.
         */
        for (cform = 1; cform < 3; cform++) {
            for (i = 0; i < 16; i++) {
                uint64_t counts[10] = { (uint64_t)t.bits, (uint64_t)t.bits + 1, 31, 32, 33,
                                        63, 64, 65, 127, 255 };
                uint64_t raw = i < 10 ? counts[i] : i < 14 ? edge(t, (int)(rnd() % NEDGES))
                                                            : random_value(t);
                uint64_t v = random_value(t);
                int dform = (int)(rnd() % 2), used, k;

                /* The count is a value of type t, so it must fit there. */
                if (number(raw, t) != (wide)raw && i < 10)
                    continue;
                if (i < 10 && (wide)raw > highest(t))
                    continue;
                raw = cut(raw, t.bits);
                used = (int)(raw & (t.bits == 64 ? 63 : 31));
                k = begin_case("%s by %s %s (uses %d), %s %s", ops[o], form_name(cform),
                               literal(raw, t, 0), used, form_name(dform + 1), tname(t));
                fprintf(W.out, "    mov %s, %s\n", literal(raw, t, 0), cform == 1 ? "ra" : "ma");
                fprintf(W.out, "    mov %s, %s\n", literal(v, t, 0), dst_name(dform));
                fprintf(W.out, "    %s %s, %s\n", ops[o], cform == 1 ? "ra" : "ma",
                        dst_name(dform));
                expect(k, dst_name(dform), shift(ops[o], v, used, t), t);
                if (dform == 1)
                    expect_guard(k, t);
            }
        }
    }
}

/* ------------------------------------------------------------------ */
/* fit                                                                */
/* ------------------------------------------------------------------ */

static void fit_cases(Ty ta, Ty tb)
{
    wide candidates[32];
    int n = 0, i, sform, dform;

    /* The edges of the source, the edges of the destination and the
     * values just past them, and the troublesome patterns such as u16
     * 65408 into i8: low bits that look like a negative number. */
    for (i = 0; i < NEDGES; i++)
        candidates[n++] = number(edge(ta, i), ta);
    candidates[n++] = lowest(tb);
    candidates[n++] = lowest(tb) - 1;
    candidates[n++] = highest(tb);
    candidates[n++] = highest(tb) + 1;
    candidates[n++] = (wide)(mask(ta.bits) & ~(mask(tb.bits) >> 1));
    candidates[n++] = (wide)(mask(ta.bits) & ~mask(tb.bits));
    candidates[n++] = number(random_value(ta), ta);
    candidates[n++] = number(random_value(ta), ta);

    for (sform = 1; sform < 3; sform++) {
        for (dform = 0; dform < 2; dform++) {
            for (i = 0; i < n; i++) {
                wide v = candidates[i];
                uint64_t a, before = random_value(tb);
                int fitted, k, use_je = (int)(rnd() % 2);

                if (v < lowest(ta) || v > highest(ta))
                    continue;
                a = cut((uint64_t)v, ta.bits);
                fitted = v >= lowest(tb) && v <= highest(tb);

                k = begin_case("fit %s %s %s -> %s %s, %s", form_name(sform), tname(ta),
                               literal(a, ta, 0), form_name(dform + 1), tname(tb),
                               fitted ? "fits" : "does not fit");
                set_up(sform, a, ta, dform, before, tb);
                fprintf(W.out, "    mov 0, fl\n");
                fprintf(W.out, "    fit %s, %s\n", sform == 1 ? "ra" : "ma", dst_name(dform));
                /* je is taken when it fitted, jne when it did not. */
                fprintf(W.out, "    %s { mov 1, fl }\n", use_je ? "je" : "jne");
                expect(k, "fl", (use_je ? fitted : !fitted) ? 0 : 1, types[4]);
                if (use_je) { if (fitted) seen_taken[0]++; else seen_not[0]++; }
                else { if (!fitted) seen_taken[1]++; else seen_not[1]++; }
                /* Nothing is written when it does not fit. */
                expect(k, dst_name(dform), fitted ? cut((uint64_t)v, tb.bits) : before, tb);
                if (dform == 1)
                    expect_guard(k, tb);
            }
        }
    }
}

/* ------------------------------------------------------------------ */
/* if                                                                 */
/* ------------------------------------------------------------------ */

/* The variables of the if programs: one in memory for every type, and
 * three in registers. */
static const char *const if_names[11] = {
    "vi8", "vi16", "vi32", "vi64", "vu8", "vu16", "vu32", "vu64", "x64", "y32", "c8"
};
static const int if_type[11] = { 0, 1, 2, 3, 4, 5, 6, 7, 3, 6, 4 };

static uint64_t if_value[11];

typedef struct {
    char text[400];
    int value;
} CondText;

static const char *const rels[6] = { "=", "!=", "<", "<=", ">", ">=" };

static int compare_rel(int r, wide x, wide y)
{
    switch (r) {
    case 0: return x == y;
    case 1: return x != y;
    case 2: return x < y;
    case 3: return x <= y;
    case 4: return x > y;
    default: return x >= y;
    }
}

/* One test between two variables that can be compared, or a variable
 * and a constant, on either side. */
static CondText if_test(void)
{
    CondText c;

    for (;;) {
        int x = (int)(rnd() % 11), y = (int)(rnd() % 12), r = (int)(rnd() % 6);
        Ty tx = types[if_type[x]];
        wide vx = number(if_value[x], tx), vy;
        const char *ytext;
        char cbuf[40];

        if (y == 11) {
            /* A constant of x's type, sometimes equal to x. */
            uint64_t k = rnd() % 3 == 0 ? if_value[x] : random_value(tx);

            vy = number(k, tx);
            snprintf(cbuf, sizeof cbuf, "%s", literal(k, tx, 0));
            ytext = cbuf;
        } else {
            Ty ty = types[if_type[y]];

            if (y == x || (!holds(tx, ty) && !holds(ty, tx)))
                continue;
            vy = number(if_value[y], ty);
            ytext = if_names[y];
        }
        if (y == 11 && rnd() % 2) {
            snprintf(c.text, sizeof c.text, "%s %s %s", ytext, rels[r], if_names[x]);
            c.value = compare_rel(r, vy, vx);
        } else {
            snprintf(c.text, sizeof c.text, "%s %s %s", if_names[x], rels[r], ytext);
            c.value = compare_rel(r, vx, vy);
        }
        return c;
    }
}

/* Tests joined with && or ||, with a group in parentheses sometimes. */
static CondText if_cond(int depth)
{
    CondText c, part;
    int n = 2 + (int)(rnd() % 2), i, is_and = (int)(rnd() % 2);

    c.text[0] = '\0';
    c.value = is_and;
    for (i = 0; i < n; i++) {
        if (depth == 0 && rnd() % 3 == 0) {
            part = if_cond(1);
            {
                char tmp[sizeof part.text + 2];

                snprintf(tmp, sizeof tmp, "(%s)", part.text);
                snprintf(part.text, sizeof part.text, "%.*s", (int)sizeof part.text - 1, tmp);
            }
        } else {
            part = if_test();
        }
        if (i > 0)
            strncat(c.text, is_and ? " && " : " || ", sizeof c.text - strlen(c.text) - 1);
        strncat(c.text, part.text, sizeof c.text - strlen(c.text) - 1);
        c.value = is_and ? (c.value && part.value) : (c.value || part.value);
    }
    return c;
}

static void if_cases(int count)
{
    int i, v;

    start_kind("program agree\n\n"
               "data    vi8 : i8 = 0\n"
               "        vi16 : i16 = 0\n"
               "        vi32 : i32 = 0\n"
               "        vi64 : i64 = 0\n"
               "        vu8 : u8 = 0\n"
               "        vu16 : u16 = 0\n"
               "        vu32 : u32 = 0\n"
               "        vu64 : u64 = 0\n"
               "        fl : u8 = 0\n\n"
               "functions\n    start()\n\n"
               "code\n"
               "function start {\n"
               "    regs  rbx x64 : i64\n"
               "          r12 y32 : u32\n"
               "          r13 c8 : u8\n");

    for (i = 0; i < count; i++) {
        CondText c;
        int has_else = (int)(rnd() % 2), k;

        for (v = 0; v < 11; v++) {
            Ty t = types[if_type[v]];

            if_value[v] = rnd() % 3 == 0 ? edge(t, (int)(rnd() % NEDGES)) : random_value(t);
            /* Equal values now and then, so = and <= are true sometimes. */
            if (v > 0 && rnd() % 4 == 0 && if_type[v] == if_type[v - 1])
                if_value[v] = if_value[v - 1];
        }
        c = if_cond(0);
        k = begin_case("if %s", c.text);
        for (v = 0; v < 11; v++)
            fprintf(W.out, "    mov %s, %s\n", literal(if_value[v], types[if_type[v]], 0),
                    if_names[v]);
        fprintf(W.out, "    mov 0, fl\n");
        fprintf(W.out, "    if %s { mov 1, fl }%s\n", c.text, has_else ? " else { mov 2, fl }" : "");
        expect(k, "fl", c.value ? 1 : (has_else ? 2 : 0), types[4]);
    }
}

/* ------------------------------------------------------------------ */

int main(int argc, char **argv)
{
    int a, b, j, bad = 0;

    if (argc != 2) {
        fprintf(stderr, "usage: agree DIR\n");
        return 2;
    }
    W.dir = argv[1];

    for (a = 0; a < 8; a++) {
        for (b = 0; b < 8; b++) {
            Ty ta = types[a], tb = types[b];

            pair_header(ta, tb);
            if (holds(ta, tb))
                arith_cases(ta, tb);
            if (holds(ta, tb) || holds(tb, ta))
                compare_cases(ta, tb);
            if (!holds(ta, tb))
                fit_cases(ta, tb);
            if (same(ta, tb)) {
                unary_cases(tb);
                shift_cases(tb);
            }
        }
    }
    if_cases(500);
    close_program();

    /* Every jump, taken and not taken. */
    for (j = 0; j < 14; j++) {
        if (seen_taken[j] == 0 || seen_not[j] == 0) {
            fprintf(stderr, "agree: %s was not tested both taken and not taken\n",
                    jump_names[j]);
            bad = 1;
        }
    }
    printf("%d\n", W.file);
    return bad;
}

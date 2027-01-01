/*
 * learnagree.c - the lessons' functions against their C (jp10 learn)
 *
 *   learnagree LESSON DIR [COUNT]
 *
 * For each function of learn/LESSON.c that DIR/LESSON.j10 (what jp10 learn
 * wrote) declares, COUNT random inputs (10,000 if not given) and the
 * difficult ones: 0, -1, the largest and smallest numbers, empty text, an
 * empty array.  It writes
 *
 *   DIR/LESSON.in        the inputs, one record each
 *   DIR/LESSON.want      what the C functions give for them, and the memory
 *                        they leave behind, one line each
 *   DIR/drive_LESSON.j10 a JP10 program that reads LESSON.in, calls the
 *                        JP10 functions and prints the same lines
 *
 * and prints how many inputs each function got.  Inputs where C itself
 * gives no defined answer (an overflow, a division by 0) are left out, and
 * so are inputs that would take too long (fib(60)).
 *
 * A record: the function's number (8 bytes), then each argument in a slot:
 * a number 8 bytes, little-endian, read at the parameter's own size; text
 * and a buffer 64 bytes; an array 256 bytes (64 int, or 16 struct item);
 * a place for an answer 8 bytes; a linked list 16 nodes of 16 bytes, each
 * next the number of the node it points to (-1 for none), then the number
 * of the first node (-1 for an empty list).  A decimal result is compared bit for
 * bit, but for NaN: C does not say which sign it has, and gcc -O1, which compiles
 * this, and -Og, which jp10 learn reads, may give two.  So any NaN is written as
 * nan.  A pointer into an array of items is the item's number.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef LEARN_RANDOM
#include "../../learn/count.c"
#include "../../learn/length.c"
#include "../../learn/reverse.c"
#include "../../learn/pairs.c"
#include "../../learn/fib.c"
#include "../../learn/divide.c"
#include "../../learn/bits.c"
#include "../../learn/primes.c"
#include "../learn/widen.c"
#include "../learn/inplace.c"
#include "../learn/clib.c"
#include "../learn/casts.c"
#include "../learn/tophalf.c"
#include "../learn/faults.c"
#include "../learn/moved.c"
#include "../../learn/items.c"
#include "../../learn/largest.c"
#include "../../learn/list.c"
#include "../../learn/months.c"
#endif

/* A_N64 and A_N16: a count for the array before it, from 0 to 64 or 16 */
enum { A_NONE, A_I32, A_I64, A_U32, A_U64, A_U8, A_I8, A_TEXT, A_BUF, A_ARR, A_OUT, A_ITEMS, A_LIST,
       A_F64, A_N64, A_N16 };
enum { R_NONE, R_I32, R_I64, R_U32, R_U64, R_PTR_BUF, R_F64, R_ITEM };

struct Input;

typedef struct {
    const char *lesson, *name;
    int result;
    int args[4];
    /* a random function (cgen): runs it, or with ck its twin, which sets
       cg_ub where C has no defined answer */
    void (*call)(struct Input *in, int ck, long *r, unsigned long *ur);
} Spec;

typedef struct Input {
    int64_t num[4];
    char text[4][64];
    int32_t arr[4][64];
} Input;

#ifdef LEARN_RANDOM
/* tests/tools/cgen's functions: built with -DLEARN_RANDOM -IDIR */
#include "rnd_wrap.c"
#define specs rand_specs
#else
static int cg_ub;

/* faults.c and moved.c: each called with its numbers, or with ck only asked
 * whether C has an answer for them */
#define FITS(n) ((n) > -(1L << 60) && (n) < 1L << 60)
#define DIVIDES(n, by) ((by) != 0 && !((n) == INT64_MIN && (by) == -1))
#define CALLS(name, defined, result) \
    static void call_##name(Input *in, int ck, long *r, unsigned long *ur) \
    { \
        int64_t *num = in->num; \
        (void)num, (void)r, (void)ur; \
        if (ck) \
            cg_ub = !(defined); \
        else \
            result; \
    }
CALLS(small_divisor, 1, *ur = small_divisor((unsigned long)num[0], (unsigned long)num[1]))
CALLS(large_constant, 1, *ur = large_constant((unsigned long)num[0], (unsigned long)num[1]))
CALLS(signed_rest, num[0] != 0 && num[0] != INT64_MIN, *r = signed_rest(num[0], (unsigned)num[1]))
CALLS(letter_group, 1, *ur = letter_group((char)num[0]))
CALLS(doubled, FITS(num[0]), *r = doubled(num[0], num[1]))
CALLS(other_sign, 1, *ur = other_sign(num[0], (unsigned long)num[1]))
CALLS(zeros_kept, 1, *r = zeros_kept((int)num[0], num[1]))
CALLS(zeros_divided, (unsigned)num[1] != 0,
      *ur = zeros_divided((unsigned)num[0], (unsigned)num[1], (unsigned long)num[2]))
CALLS(shifted, (unsigned)num[1] != 0, *ur = shifted((unsigned)num[0], (unsigned)num[1]))
CALLS(added, (unsigned)num[1] != 0, *ur = added((unsigned)num[0], (unsigned)num[1]))
CALLS(renamed, (unsigned)num[0] * (unsigned)num[0] != 0, *ur = renamed((unsigned)num[0]))
CALLS(unchanged, DIVIDES(num[0], num[1]), *r = unchanged(num[0], num[1]))
CALLS(half, DIVIDES(num[0], num[1]), *r = half(num[0], num[1]))
CALLS(called, FITS(num[0]) && num[1] != 0, *r = called(num[0], num[1]))

static const Spec specs[] = {
    { "count", "count_char", R_I64, { A_TEXT, A_U8 }, NULL },
    { "length", "length", R_I64, { A_TEXT }, NULL },
    { "length", "copy", R_PTR_BUF, { A_BUF, A_TEXT }, NULL },
    { "reverse", "reverse", R_NONE, { A_ARR, A_I64 }, NULL },
    { "pairs", "find_pair", R_I64, { A_ARR, A_I64, A_I32 }, NULL },
    { "fib", "fib", R_I64, { A_I32 }, NULL },
    { "divide", "divide", R_I64, { A_I64, A_I64, A_OUT }, NULL },
    { "divide", "digits", R_I32, { A_U64 }, NULL },
    { "divide", "digit_sum", R_I64, { A_I64 }, NULL },
    { "bits", "count_bits", R_I32, { A_U64 }, NULL },
    { "bits", "parity", R_I32, { A_U64 }, NULL },
    { "bits", "rotate_left", R_U64, { A_U64, A_I32 }, NULL },
    { "bits", "set_bits", R_U32, { A_U32, A_U32, A_U32 }, NULL },
    { "primes", "gcd", R_I64, { A_I64, A_I64 }, NULL },
    { "primes", "lcm", R_I64, { A_I64, A_I64 }, NULL },
    { "primes", "is_prime", R_I32, { A_I64 }, NULL },
    { "primes", "next_prime", R_I64, { A_I64 }, NULL },
    { "primes", "sum_primes", R_I64, { A_I64 }, NULL },
    { "primes", "lcm_of_primes", R_I64, { A_I64 }, NULL },
    { "widen", "low_byte", R_I64, { A_I8 }, NULL },
    { "widen", "pick", R_I64, { A_ARR, A_I32 }, NULL },
    { "widen", "wide", R_U64, { A_I32 }, NULL },
    { "inplace", "times25", R_U64, { A_U64 }, NULL },
    { "inplace", "plus9", R_U64, { A_U64, A_U64 }, NULL },
    { "largest", "largest", R_I32, { A_ARR, A_I64 }, NULL },
    { "largest", "average", R_F64, { A_ARR, A_I64 }, NULL },
    { "months", "days_in_month", R_I32, { A_I32, A_I32 }, NULL },
    { "clib", "distance", R_F64, { A_F64, A_F64 }, NULL },
    { "clib", "text_length", R_I64, { A_TEXT }, NULL },
    { "clib", "same_text", R_I32, { A_TEXT, A_TEXT }, NULL },
    { "clib", "show", R_NONE, { A_I64, A_F64 }, NULL },
    { "casts", "wipe", R_NONE, { A_ARR, A_N64 }, NULL },
    { "casts", "alike", R_I32, { A_ARR, A_ARR }, NULL },
    { "casts", "sum_two", R_I64, { A_ARR }, NULL },
    { "casts", "both", R_I32, { A_I32, A_I32 }, NULL },
    { "tophalf", "top", R_U64, { A_U64, A_U64 }, NULL },
    { "tophalf", "kept_signed", R_I64, { A_I64, A_I64, A_I64, A_I64 }, NULL },
    { "tophalf", "kept_unsigned", R_U64, { A_U64, A_U64, A_U64, A_U64 }, NULL },
    { "tophalf", "digits_into", R_I64, { A_U64, A_I32, A_OUT }, NULL },
    { "faults", "small_divisor", R_U64, { A_U64, A_U64 }, call_small_divisor },
    { "faults", "large_constant", R_U64, { A_U64, A_U64 }, call_large_constant },
    { "faults", "signed_rest", R_I64, { A_I64, A_U32 }, call_signed_rest },
    { "faults", "letter_group", R_U32, { A_U8 }, call_letter_group },
    { "faults", "doubled", R_I64, { A_I64, A_I64 }, call_doubled },
    { "faults", "other_sign", R_U64, { A_I64, A_U64 }, call_other_sign },
    { "faults", "zeros_kept", R_I64, { A_I32, A_I64 }, call_zeros_kept },
    { "faults", "zeros_divided", R_U64, { A_U32, A_U32, A_U64 }, call_zeros_divided },
    { "moved", "shifted", R_U32, { A_U32, A_U32 }, call_shifted },
    { "moved", "added", R_U32, { A_U32, A_U32 }, call_added },
    { "moved", "renamed", R_U32, { A_U32 }, call_renamed },
    { "moved", "unchanged", R_I64, { A_I64, A_I64 }, call_unchanged },
    { "moved", "half", R_I64, { A_I64, A_I64 }, call_half },
    { "moved", "called", R_I64, { A_I64, A_I64 }, call_called },
    { "list", "list_length", R_I64, { A_LIST }, NULL },
    { "list", "list_sum", R_I64, { A_LIST }, NULL },
    { "list", "list_last", R_ITEM, { A_LIST }, NULL },
    { "items", "stock_value", R_F64, { A_ITEMS, A_I64 }, NULL },
    { "items", "cheapest", R_ITEM, { A_ITEMS, A_I64 }, NULL },
    { "items", "restock", R_NONE, { A_ITEMS, A_I32 }, NULL },
};
#endif
#define NSPECS ((int)(sizeof specs / sizeof specs[0]))

/* twice the bits of a decimal, so without its sign: infinity; what is above is NaN */
#define TWICE_INF "0xFFE0000000000000"

static uint64_t seed = 0x9E3779B97F4A7C15ULL;

static uint64_t rnd(void)
{
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return seed;
}

static int64_t between(int64_t lo, int64_t hi)
{
    return lo + (int64_t)(rnd() % (uint64_t)(hi - lo + 1));
}

/* A number of the kind, with the difficult ones now and then */
static int64_t number(int kind, int k)
{
    static const int64_t i64e[] = { 0, -1, 1, INT64_MAX, INT64_MIN };
    static const int64_t i32e[] = { 0, -1, 1, INT32_MAX, INT32_MIN };
    static const uint64_t u64e[] = { 0, 1, UINT64_MAX, 10, 9 };
    int which = (int)(rnd() % 4);

    if (k < 5) {
        switch (kind) {
        case A_I64: return i64e[k];
        case A_I32: return i32e[k];
        case A_U64: return (int64_t)u64e[k];
        case A_U32: return (int64_t)(uint32_t)(k == 2 ? UINT32_MAX : (uint64_t)k);
        case A_U8: return k == 2 ? 255 : k;
        case A_I8: return k == 2 ? 127 : k == 3 ? -128 : k == 1 ? -1 : k;
        }
    }
    switch (kind) {
    case A_I64: return which == 0 ? between(-100, 100) : which == 1 ? (int64_t)rnd() >> (rnd() % 64)
                                                                  : (int64_t)rnd();
    case A_I32: return which == 0 ? between(-100, 100) : (int32_t)rnd();
    case A_U64: return which == 0 ? between(0, 100) : (int64_t)(rnd() >> (rnd() % 64));
    case A_U32: return (int64_t)(uint32_t)rnd();
    case A_U8: return (int64_t)"abcxyz\x80\xff"[rnd() % 8];
    case A_I8: return (int8_t)rnd();
    }
    return 0;
}

/* Make an input for spec s; 0 if C has no defined answer for it */
static int make_input(const Spec *s, Input *in, int k)
{
    int a;

    memset(in, 0, sizeof *in);
    for (a = 0; a < 4 && s->args[a] != A_NONE; a++) {
        int kind = s->args[a];

        if (kind == A_TEXT) {
            int len = k == 0 ? 0 : (int)(rnd() % 60), j;

            for (j = 0; j < len; j++)
                in->text[a][j] = "abcab xyz\x80\xff"[rnd() % 11];
        } else if (kind == A_BUF) {
            int j;

            for (j = 0; j < 64; j++)
                in->text[a][j] = (char)(0xA0 + j);       /* what was there before */
        } else if (kind == A_ARR) {
            int j;

            for (j = 0; j < 64; j++)
                in->arr[a][j] = (int32_t)(rnd() % 2 ? between(-50, 50) : (int32_t)rnd());
        } else if (kind == A_ITEMS) {
            struct item *it = (struct item *)in->arr[a];
            static const double odd[] = { 0.0, -0.0, 1.0 / 0.0, -1.0 / 0.0, 0.0 / 0.0, 1e308,
                                          -1e308, 5e-324 };
            int j;

            for (j = 0; j < 16; j++) {
                uint64_t r = rnd();

                it[j].id = (int)rnd();
                it[j].count = rnd() % 3 ? (int)between(-1000, 1000) : (int)rnd();
                it[j].price = r % 8 == 0 ? odd[rnd() % 8]
                            : (double)between(-100000, 100000) / (double)between(1, 1000);
            }
        } else if (kind == A_LIST) {
            int64_t *q = (int64_t *)in->arr[a];
            int order[16], len = k == 0 ? 0 : (int)between(0, 16), j;

            for (j = 0; j < 16; j++) {
                order[j] = j;
                q[2 * j] = k < 5 ? number(A_I64, k) % 1000 : between(-1000000000000, 1000000000000);
                q[2 * j + 1] = -1;
            }
            for (j = 15; j > 0; j--) {
                int x = (int)between(0, j), t = order[j];

                order[j] = order[x];
                order[x] = t;
            }
            for (j = 0; j + 1 < len; j++)
                q[2 * order[j] + 1] = order[j + 1];
            in->num[a] = len == 0 ? -1 : order[0];
        } else if (kind == A_F64) {
            static const double odd[] = { 0.0, -0.0, 1.0 / 0.0, -1.0 / 0.0, 0.0 / 0.0, 1e308,
                                          -1e308, 5e-324, 1e154, 1.5 };
            double d = k < 10 ? odd[k] : rnd() % 8 == 0 ? odd[rnd() % 10]
                     : (double)between(-1000000, 1000000) / (double)between(1, 1000);

            memcpy(&in->num[a], &d, 8);
        } else if (kind == A_N64 || kind == A_N16) {
            in->num[a] = k == 0 ? 0 : between(0, kind == A_N64 ? 64 : 16);
        } else if (kind != A_OUT) {
            in->num[a] = number(kind, k);
        }
    }
    if (s->call != NULL) {
        /* the twin, on a copy: C must have an answer for these inputs */
        Input copy = *in;
        long r;
        unsigned long ur;

        cg_ub = 0;
        s->call(&copy, 1, &r, &ur);
        return !cg_ub;
    }
    if (!strcmp(s->name, "alike") && rnd() % 2 == 0)
        memcpy(in->arr[1], in->arr[0], 16);
    if (!strcmp(s->name, "same_text") && rnd() % 3 == 0)
        memcpy(in->text[1], in->text[0], 64);
    if (!strcmp(s->name, "days_in_month")) {
        /* months near 1 to 12 most of the time, and leap 0, 1 or any */
        if (k >= 5 && rnd() % 4 != 0)
            in->num[0] = between(-3, 16);
        if (rnd() % 2)
            in->num[1] = between(0, 1);
    }
    if (!strcmp(s->name, "largest") || !strcmp(s->name, "average"))
        in->num[1] = k == 0 ? 0 : between(0, 64);
    if (!strcmp(s->name, "stock_value") || !strcmp(s->name, "cheapest"))
        in->num[1] = k == 0 ? 0 : between(0, 16);
    if (!strcmp(s->name, "restock")) {
        int c = ((struct item *)in->arr[0])->count;

        /* it->count += more must not overflow */
        if ((int64_t)c + in->num[1] > INT32_MAX || (int64_t)c + in->num[1] < INT32_MIN)
            return 0;
    }
    /* what each function can take */
    if (!strcmp(s->name, "reverse") || !strcmp(s->name, "find_pair")) {
        in->num[1] = k == 0 ? 0 : between(0, 64);
        if (!strcmp(s->name, "find_pair")) {
            int j;

            /* a[i] + a[j] must not overflow */
            for (j = 0; j < 64; j++)
                in->arr[0][j] = (int32_t)between(-50, 50);
            in->num[2] = between(-100, 100);
        }
    }
    if (!strcmp(s->name, "pick"))
        in->num[1] = between(0, 63);
    if (!strcmp(s->name, "fib"))
        in->num[0] = k < 5 ? (int64_t)(k == 1 ? -1 : k) : between(-5, 25);
    if (!strcmp(s->name, "divide")) {
        if (in->num[1] == 0 || (in->num[0] == INT64_MIN && in->num[1] == -1))
            return 0;
    }
    if (!strcmp(s->name, "rotate_left")) {
        /* -k & 63 is fine for every k but INT_MIN, where -k overflows */
        if (in->num[1] == INT32_MIN)
            return 0;
    }
    if (!strcmp(s->name, "gcd")) {
        if (in->num[0] == INT64_MIN || in->num[1] == INT64_MIN)
            return 0;               /* % overflows on the way */
    }
    if (!strcmp(s->name, "lcm")) {
        in->num[0] = k < 5 ? number(A_I64, k) % 1000000 : between(-1000000, 1000000);
        in->num[1] = between(-1000000, 1000000);
    }
    if (!strcmp(s->name, "is_prime"))
        in->num[0] = k < 5 ? (k == 3 ? 2147483647 : number(A_I64, k) % 100000) : between(-10, 2000000);
    if (!strcmp(s->name, "next_prime"))
        in->num[0] = between(-10, 100000);
    if (!strcmp(s->name, "sum_primes"))
        in->num[0] = between(-10, 300);
    if (!strcmp(s->name, "lcm_of_primes"))
        in->num[0] = between(-10, 40);
    return 1;
}

/* What the C gives, as one line */
static void run_c(const Spec *s, Input *in, FILE *out)
{
    long r = 0;
    unsigned long ur = 0;
    char *pr = NULL;
    int j;

#define T(a) (in->text[a])
#define N(a) (in->num[a])
    if (s->call != NULL) s->call(in, 0, &r, &ur);
#ifndef LEARN_RANDOM
    else if (!strcmp(s->name, "count_char")) r = count_char(T(0), (char)N(1));
    else if (!strcmp(s->name, "length")) r = length(T(0));
    else if (!strcmp(s->name, "copy")) pr = copy(T(0), T(1));
    else if (!strcmp(s->name, "reverse")) reverse(in->arr[0], N(1));
    else if (!strcmp(s->name, "find_pair")) r = find_pair(in->arr[0], N(1), (int)N(2));
    else if (!strcmp(s->name, "fib")) r = fib((int)N(0));
    else if (!strcmp(s->name, "divide")) r = divide(N(0), N(1), (long *)&in->num[2]);
    else if (!strcmp(s->name, "digits")) r = digits((unsigned long)N(0));
    else if (!strcmp(s->name, "digit_sum")) r = digit_sum(N(0));
    else if (!strcmp(s->name, "count_bits")) r = count_bits((unsigned long)N(0));
    else if (!strcmp(s->name, "parity")) r = parity((unsigned long)N(0));
    else if (!strcmp(s->name, "rotate_left")) ur = rotate_left((unsigned long)N(0), (int)N(1));
    else if (!strcmp(s->name, "set_bits")) ur = set_bits((unsigned)N(0), (unsigned)N(1), (unsigned)N(2));
    else if (!strcmp(s->name, "gcd")) r = gcd(N(0), N(1));
    else if (!strcmp(s->name, "lcm")) r = lcm(N(0), N(1));
    else if (!strcmp(s->name, "is_prime")) r = is_prime(N(0));
    else if (!strcmp(s->name, "next_prime")) r = next_prime(N(0));
    else if (!strcmp(s->name, "sum_primes")) r = sum_primes(N(0));
    else if (!strcmp(s->name, "lcm_of_primes")) r = lcm_of_primes(N(0));
    else if (!strcmp(s->name, "low_byte")) r = low_byte((signed char)N(0));
    else if (!strcmp(s->name, "pick")) r = pick(in->arr[0], (int)N(1));
    else if (!strcmp(s->name, "wide")) ur = wide((int)N(0));
    else if (!strcmp(s->name, "times25")) ur = times25((unsigned long)N(0));
    else if (!strcmp(s->name, "plus9")) ur = plus9((unsigned long)N(0), (unsigned long)N(1));
    else if (!strcmp(s->name, "days_in_month")) r = days_in_month((int)N(0), (int)N(1));
    else if (!strcmp(s->name, "distance")) {
        double x, y, d;

        memcpy(&x, &in->num[0], 8);
        memcpy(&y, &in->num[1], 8);
        d = distance(x, y);
        memcpy(&ur, &d, 8);
    } else if (!strcmp(s->name, "text_length")) r = text_length(T(0));
    else if (!strcmp(s->name, "same_text")) r = same_text(T(0), T(1));
    else if (!strcmp(s->name, "wipe")) wipe(in->arr[0], N(1));
    else if (!strcmp(s->name, "alike")) r = alike(in->arr[0], in->arr[1]);
    else if (!strcmp(s->name, "sum_two")) r = sum_two(in->arr[0]);
    else if (!strcmp(s->name, "both")) r = both((int)N(0), (int)N(1));
    else if (!strcmp(s->name, "top")) ur = top((unsigned long)N(0), (unsigned long)N(1));
    else if (!strcmp(s->name, "kept_signed")) r = kept_signed(N(0), N(1), N(2), N(3));
    else if (!strcmp(s->name, "kept_unsigned"))
        ur = kept_unsigned((unsigned long)N(0), (unsigned long)N(1), (unsigned long)N(2), (unsigned long)N(3));
    else if (!strcmp(s->name, "digits_into")) r = digits_into((unsigned long)N(0), N(1), (long *)&in->num[2]);
    else if (!strcmp(s->name, "show")) {
        double d;

        /* what show prints, through C's printf, comes before its own line */
        memcpy(&d, &in->num[1], 8);
        fprintf(out, "n is %ld, d is %f\n", (long)N(0), d);
    }
    else if (!strcmp(s->name, "largest")) r = largest(in->arr[0], N(1));
    else if (!strcmp(s->name, "average")) {
        double d = average(in->arr[0], N(1));

        memcpy(&ur, &d, 8);
    } else if (!strcmp(s->name, "list_length") || !strcmp(s->name, "list_sum")
               || !strcmp(s->name, "list_last")) {
        struct node *nd = (struct node *)in->arr[0], *head;
        int64_t *q = (int64_t *)in->arr[0];

        for (j = 0; j < 16; j++)
            nd[j].next = q[2 * j + 1] < 0 ? NULL : &nd[q[2 * j + 1]];
        head = in->num[0] < 0 ? NULL : &nd[in->num[0]];
        if (!strcmp(s->name, "list_length")) r = list_length(head);
        else if (!strcmp(s->name, "list_sum")) r = list_sum(head);
        else {
            struct node *b = list_last(head);

            r = b == NULL ? -1 : b - nd;
        }
    } else if (!strcmp(s->name, "stock_value")) {
        double d = stock_value((const struct item *)in->arr[0], N(1));

        memcpy(&ur, &d, 8);
    } else if (!strcmp(s->name, "cheapest")) {
        struct item *b = cheapest((struct item *)in->arr[0], N(1));

        r = b == NULL ? -1 : b - (struct item *)in->arr[0];
    } else if (!strcmp(s->name, "restock")) restock((struct item *)in->arr[0], (int)N(1));
#endif
    (void)j;
    (void)pr;
#undef T
#undef N
    fprintf(out, "%s", s->name);
    switch (s->result) {
    case R_I32: case R_I64: case R_ITEM: fprintf(out, " %ld", r); break;
    case R_U32: case R_U64: fprintf(out, " %lu", ur); break;
    case R_F64:
        if (ur << 1 > strtoul(TWICE_INF, NULL, 16))
            fprintf(out, " nan");
        else
            fprintf(out, " %lu", ur);
        break;
    case R_PTR_BUF: fprintf(out, " %s", pr == in->text[0] ? "the buffer" : "elsewhere"); break;
    }
    /* the memory it leaves behind */
    for (j = 0; j < 4 && s->args[j] != A_NONE; j++) {
        int q;

        if (s->args[j] == A_BUF)
            for (q = 0; q < 64; q++)
                fprintf(out, " %x", (unsigned char)in->text[j][q]);
        if (s->args[j] == A_ARR)
            for (q = 0; q < 64; q++)
                fprintf(out, " %d", in->arr[j][q]);
        if (s->args[j] == A_OUT)
            fprintf(out, " %ld", (long)in->num[j]);
        if (s->args[j] == A_ITEMS)
            for (q = 0; q < 32; q++) {
                uint64_t w;

                memcpy(&w, (char *)in->arr[j] + q * 8, 8);
                fprintf(out, " %lu", (unsigned long)w);
            }
    }
    fputc('\n', out);
}

static void write_record(const Spec *s, int id, const Input *in, FILE *f)
{
    int64_t v = id;
    int a;

    fwrite(&v, 8, 1, f);
    for (a = 0; a < 4 && s->args[a] != A_NONE; a++) {
        switch (s->args[a]) {
        case A_TEXT: case A_BUF: fwrite(in->text[a], 64, 1, f); break;
        case A_ARR: case A_ITEMS: fwrite(in->arr[a], 256, 1, f); break;
        case A_LIST: fwrite(in->arr[a], 256, 1, f); fwrite(&in->num[a], 8, 1, f); break;
        case A_OUT: v = 0; fwrite(&v, 8, 1, f); break;
        default: fwrite(&in->num[a], 8, 1, f); break;
        }
    }
}

static const char *jtype(int kind)
{
    switch (kind) {
    case A_I32: return "i32";
    case A_I64: case A_N64: case A_N16: return "i64";
    case A_U32: return "u32";
    case A_U64: return "u64";
    case A_U8: return "u8";
    case A_I8: return "i8";
    case A_F64: return "f64";
    }
    return "?";
}

/* The JP10 driver: the same records, the same lines */
static void write_driver(FILE *f, const char *lesson, int *have, const char *jt)
{
    int k, a, items = 0, lists = 0, seen[16][4] = { { 0 } };

    for (k = 0; k < NSPECS; k++)
        for (a = 0; a < 4 && have[k]; a++) {
            items |= specs[k].args[a] == A_ITEMS;
            lists |= specs[k].args[a] == A_LIST;
        }

    fprintf(f, "# drive_%s: the functions jp10 learn wrote for learn/%s.c, on the\n"
               "# inputs learnagree wrote; prints what learnagree's C printed\n"
               "program drive_%s\nuse print\nuse heap\nuse files\n%s%s%suse %s\n\n",
            lesson, lesson, lesson, strstr(jt, "\nuse cmath\n") != NULL ? "use cmath\n" : "",
            strstr(jt, "\nuse cstd\n") != NULL ? "use cstd\n" : "",
            strstr(jt, "\nuse wide\n") != NULL ? "use wide\n" : "", lesson);
    fprintf(f, "functions\n    start(r14 argc: i64, r15 argv: **u8)\n\ncode\n"
               "function start {\n"
               "    stack bytes : *u8\n          size  : i64\n");
    for (k = 0; k < NSPECS; k++) {
        if (!have[k])
            continue;
        for (a = 0; a < 4 && specs[k].args[a] != A_NONE; a++) {
            int kind = specs[k].args[a];

            /* one variable for each kind of argument in each place, shared */
            if (seen[kind][a])
                continue;
            seen[kind][a] = 1;

            if (kind == A_TEXT)
                fprintf(f, "          f%d_%d : reads *u8\n", kind, a);
            else if (kind == A_BUF)
                fprintf(f, "          f%d_%d : *u8\n", kind, a);
            else if (kind == A_ARR)
                fprintf(f, "          f%d_%d : *i32\n", kind, a);
            else if (kind == A_OUT)
                fprintf(f, "          f%d_%d : *i64\n", kind, a);
            else if (kind == A_ITEMS)
                fprintf(f, "          f%d_%d : *item\n          f%d_%dr : *u64\n", kind, a, kind, a);
            else if (kind == A_LIST)
                fprintf(f, "          f%d_%d : *node\n          f%d_%db : *node\n", kind, a, kind, a);
            else
                fprintf(f, "          f%d_%d : %s\n", kind, a, jtype(kind));
        }
    }
    fprintf(f, "    regs  rbx p    : *u8\n"
               "          r12 end  : *u8\n"
               "          r13 id   : i64\n"
               "          r15 k    : i64\n"
               "          rax s    : i64\n"
               "          rax r32  : i32\n"
               "          rax r64  : i64\n"
               "          rax ru32 : u32\n"
               "          rax ru64 : u64\n"
               "          rax rp   : *u8\n"
               "          rcx w    : *i64\n"
               "          rcx w32  : *i32\n"
               "          rcx wu8  : *u8\n"
               "          rcx wi8  : *i8\n"
               "          rcx wu32 : *u32\n"
               "          rcx wu64 : *u64\n"
               "          rcx wf   : *f64\n"
               "          rdx bp   : **u8\n"
               "          rsi sp   : *i64\n"
               
               "          rbp t    : *u8\n"
               "          r8  v    : i64\n"
               "          r8  vu   : u64\n"
               "          xmm0 rf  : f64\n");
    if (items)
        fprintf(f, "          rcx wit  : *item\n"
                   "          rax rit  : *item\n"
                   "          rdi t3   : *item\n");
    if (lists)
        fprintf(f, "          rax rln  : *node\n"
                   "          rdi t4   : *node\n"
                   "          r9  j    : i64\n"
                   "          r10 x    : *node\n");
    fprintf(f, "\n");
    fprintf(f, "    lea bytes, bp\n    lea size, sp\n"
               "    mov file_read_all(argv[1], bp, sp), s\n"
               "    if s < 0 {\n        call eprint(\"drive: cannot read \", argv[1], \"\\n\")\n"
               "        call exit(2)\n    }\n"
               "    mov bytes, p\n    mov bytes, end\n    mov size, s\n    add s, end\n"
               "    loop {\n        cmp end, p\n        jae break\n"
               "        mov p as *i64, w\n        mov w[0], id\n        add 8, p\n");
    for (k = 0; k < NSPECS; k++) {
        const Spec *s = &specs[k];
        int na = 0;

        if (!have[k])
            continue;
        fprintf(f, "        if id = %d {\n", k);
        for (a = 0; a < 4 && s->args[a] != A_NONE; a++, na++) {
            int kind = s->args[a];

            switch (kind) {
            case A_TEXT:
            case A_BUF:
                fprintf(f, "            mov p, f%d_%d\n            add 64, p\n", kind, a);
                break;
            case A_ARR:
                fprintf(f, "            mov p as *i32, w32\n            mov w32, f%d_%d\n"
                           "            add 256, p\n", kind, a);
                break;
            case A_OUT:
                fprintf(f, "            mov p as *i64, w\n            mov w, f%d_%d\n"
                           "            add 8, p\n", kind, a);
                break;
            case A_LIST:
                fprintf(f, "            mov p as *node, t4\n            mov t4, f%d_%db\n"
                           "            mov 0, k\n            loop {\n"
                           "                cmp 16, k\n                jge break\n"
                           "                mov p as *i64, w\n"
                           "                mov k, j\n                add k, j\n                add 1, j\n"
                           "                mov w[j], v\n                mov f%d_%db, t4\n"
                           "                if v < 0 {\n                    mov 0, t4[k].next\n"
                           "                } else {\n                    lea t4[v], x\n"
                           "                    mov x, t4[k].next\n                }\n"
                           "                inc k\n            }\n"
                           "            add 256, p\n            mov p as *i64, w\n            mov w[0], v\n"
                           "            mov 0, f%d_%d\n"
                           "            if v >= 0 {\n                mov f%d_%db, t4\n"
                           "                lea t4[v], x\n                mov x, f%d_%d\n            }\n"
                           "            add 8, p\n", kind, a, kind, a, kind, a, kind, a, kind, a);
                break;
            case A_ITEMS:
                fprintf(f, "            mov p as *item, wit\n            mov wit, f%d_%d\n"
                           "            mov p as *u64, wu64\n            mov wu64, f%d_%dr\n"
                           "            add 256, p\n", kind, a, kind, a);
                break;
            case A_I32:
                fprintf(f, "            mov p as *i32, w32\n            mov w32[0], f%d_%d\n"
                           "            add 8, p\n", kind, a);
                break;
            case A_I64:
            case A_N64:
            case A_N16:
                fprintf(f, "            mov p as *i64, w\n            mov w[0], f%d_%d\n"
                           "            add 8, p\n", kind, a);
                break;
            case A_U32:
                fprintf(f, "            mov p as *u32, wu32\n            mov wu32[0], f%d_%d\n"
                           "            add 8, p\n", kind, a);
                break;
            case A_U64:
                fprintf(f, "            mov p as *u64, wu64\n            mov wu64[0], f%d_%d\n"
                           "            add 8, p\n", kind, a);
                break;
            case A_U8:
                fprintf(f, "            mov p as *u8, wu8\n            mov wu8[0], f%d_%d\n"
                           "            add 8, p\n", kind, a);
                break;
            case A_I8:
                fprintf(f, "            mov p as *i8, wi8\n            mov wi8[0], f%d_%d\n"
                           "            add 8, p\n", kind, a);
                break;
            case A_F64:
                fprintf(f, "            mov p as *f64, wf\n            mov wf[0], f%d_%d\n"
                           "            add 8, p\n", kind, a);
                break;
            }
        }
        {
            const char *rv = s->result == R_I32 ? "r32" : s->result == R_I64 ? "r64"
                           : s->result == R_U32 ? "ru32" : s->result == R_U64 ? "ru64"
                           : s->result == R_PTR_BUF ? "rp" : s->result == R_F64 ? "rf"
                           : s->result == R_ITEM ? (s->args[0] == A_LIST ? "rln" : "rit") : NULL;

            fprintf(f, "            ");
            if (rv != NULL)
                fprintf(f, "mov %s(", s->name);
            else
                fprintf(f, "call %s(", s->name);
            for (a = 0; a < na; a++)
                fprintf(f, "%sf%d_%d", a ? ", " : "", s->args[a], a);
            fprintf(f, ")%s%s\n", rv != NULL ? ", " : "", rv != NULL ? rv : "");
            if (s->result == R_PTR_BUF) {
                fprintf(f, "            mov f%d_0, t\n"
                           "            if rp = t {\n                call print(\"%s the buffer\")\n"
                           "            } else {\n                call print(\"%s elsewhere\")\n            }\n",
                        s->args[0], s->name, s->name);
            } else if (s->result == R_F64) {
                fprintf(f, "            mov rf as u64, ru64\n            shl 1, ru64\n"
                           "            if ru64 > " TWICE_INF " {\n"
                           "                call print(\"%s nan\")\n            } else {\n"
                           "                mov rf as u64, ru64\n"
                           "                call print(\"%s \", ru64)\n            }\n",
                        s->name, s->name);
            } else if (s->result == R_ITEM) {
                const char *t = s->args[0] == A_LIST ? "t4" : "t3";

                fprintf(f, "            mov -1, v\n            mov 0, k\n            loop {\n"
                           "                cmp 16, k\n                jge break\n"
                           "                mov f%d_0%s, %s\n                lea %s[k], %s\n"
                           "                if %s = %s { mov k, v }\n                inc k\n"
                           "            }\n            call print(\"%s \", v)\n", s->args[0],
                        s->args[0] == A_LIST ? "b" : "", t, t, t, rv, t, s->name);
            } else if (rv != NULL) {
                fprintf(f, "            call print(\"%s \", %s)\n", s->name, rv);
            } else {
                fprintf(f, "            call print(\"%s\")\n", s->name);
            }
        }
        for (a = 0; a < na; a++) {
            int kind = s->args[a];

            if (kind == A_BUF)
                fprintf(f, "            mov f%d_%d, t\n            mov 0, k\n            loop {\n"
                           "                cmp 64, k\n                jge break\n"
                           "                mov t[k], v\n"
                           "                call print(\" \", hex(v))\n                inc k\n"
                           "            }\n", kind, a);
            if (kind == A_ARR)
                fprintf(f, "            mov f%d_%d, w32\n            mov 0, k\n            loop {\n"
                           "                cmp 64, k\n                jge break\n"
                           "                mov f%d_%d, w32\n                mov w32[k], v\n"
                           "                call print(\" \", v)\n                inc k\n"
                           "            }\n", kind, a, kind, a);
            if (kind == A_OUT)
                fprintf(f, "            mov f%d_%d, w\n            mov w[0], v\n"
                           "            call print(\" \", v)\n", kind, a);
            if (kind == A_ITEMS)
                fprintf(f, "            mov 0, k\n            loop {\n"
                           "                cmp 32, k\n                jge break\n"
                           "                mov f%d_%dr, wu64\n                mov wu64[k], vu\n"
                           "                call print(\" \", vu)\n                inc k\n"
                           "            }\n", kind, a);
        }
        fprintf(f, "            call print(\"\\n\")\n            continue\n        }\n");
    }
    fprintf(f, "        call eprint(\"drive: a record for no function\\n\")\n"
               "        call exit(2)\n    }\n    call exit(0)\n}\n");
}

int main(int argc, char **argv)
{
    const char *lesson, *dir;
    char path[1000];
    int count = 10000, k, *have = calloc(NSPECS, sizeof *have), any = 0;
    FILE *fin, *fwant, *fdrv, *fj;
    char *jt = NULL;
    long n = 0;

    if (argc < 3) {
        fprintf(stderr, "usage: learnagree LESSON DIR [COUNT]\n");
        return 2;
    }
    lesson = argv[1];
    dir = argv[2];
    if (argc > 3)
        count = atoi(argv[3]);
    /* the functions jp10 learn wrote */
    snprintf(path, sizeof path, "%s/%s.j10", dir, lesson);
    fj = fopen(path, "rb");
    if (fj == NULL) {
        fprintf(stderr, "learnagree: no %s\n", path);
        return 2;
    }
    fseek(fj, 0, SEEK_END);
    n = ftell(fj);
    fseek(fj, 0, SEEK_SET);
    jt = malloc((size_t)n + 1);
    if (jt == NULL || fread(jt, 1, (size_t)n, fj) != (size_t)n)
        return 2;
    jt[n] = '\0';
    fclose(fj);
    for (k = 0; k < NSPECS; k++) {
        char decl[200];

        if (strcmp(specs[k].lesson, lesson) != 0)
            continue;
        snprintf(decl, sizeof decl, "public %s(", specs[k].name);
        have[k] = strstr(jt, decl) != NULL;
        any |= have[k];
    }
    if (!any) {
        fprintf(stderr, "learnagree: %s has no function of lesson %s\n", path, lesson);
        return 2;
    }
    snprintf(path, sizeof path, "%s/%s.in", dir, lesson);
    fin = fopen(path, "wb");
    snprintf(path, sizeof path, "%s/%s.want", dir, lesson);
    fwant = fopen(path, "w");
    snprintf(path, sizeof path, "%s/drive_%s.j10", dir, lesson);
    fdrv = fopen(path, "w");
    if (fin == NULL || fwant == NULL || fdrv == NULL) {
        fprintf(stderr, "learnagree: cannot write in %s\n", dir);
        return 2;
    }
    for (k = 0; k < NSPECS; k++) {
        int made = 0, tries = 0;

        if (strcmp(specs[k].lesson, lesson) != 0)
            continue;
        if (!have[k]) {
            printf("%s: not written by jp10 learn, so not run\n", specs[k].name);
            continue;
        }
        while (made < count && tries < count * 20) {
            Input in;

            tries++;
            if (!make_input(&specs[k], &in, tries - 1))
                continue;
            write_record(&specs[k], k, &in, fin);
            run_c(&specs[k], &in, fwant);
            made++;
        }
        printf("%s: %d inputs\n", specs[k].name, made);
    }
    write_driver(fdrv, lesson, have, jt);
    fclose(fin);
    fclose(fwant);
    fclose(fdrv);
    return 0;
}

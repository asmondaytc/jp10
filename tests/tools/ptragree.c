/*
 * ptragree.c - check pointer arithmetic and pointer compares against C
 * (chapter 4).  It shares no code with jp10.
 *
 *   ptragree DIR COUNT
 *
 * writes DIR/ptrN.j10 and DIR/ptrN.cases for N = 1 ... COUNT, and prints
 * how many cases it wrote.  Each program has a buffer, mem, and pointers
 * into it.  Its cases:
 *
 *   - lea p + n*S + K, q, and lea p + K, q, with S each of 1, 2, 4 and 8,
 *     n of every integer type, negative or not, kept in a register, in
 *     data or on the stack, and p in a register or in data.  The pointer
 *     made must equal the address of mem[the offset C works out].
 *   - cmp q, p followed by each unsigned jump (jb jbe ja jae je jne), and
 *     if with each relation (= != < <= > >=), on pointers to random
 *     offsets, equal ones, and 0.
 *
 * A program exits with 0, or with the number of the first case that
 * disagrees; line N of ptrN.cases says what case N was.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static uint64_t seed = 0x8BADF00DCAFEULL;

static unsigned rnd(unsigned n)
{
    seed ^= seed >> 12;
    seed ^= seed << 25;
    seed ^= seed >> 27;
    return (unsigned)((seed * 2685821657736338717ULL) >> 33) % n;
}

static const char *const types[] = { "i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64" };
static const char *const jumps[] = { "jb", "jbe", "ja", "jae", "je", "jne" };
static const char *const rels[] = { "=", "!=", "<", "<=", ">", ">=" };

static FILE *f, *cases;
static int ncases, total;    /* cases in this program, and in all */

#define BASE 4096       /* where p points, in the middle of mem */

/* Does the unsigned relation hold between offsets a and b?
 * 0 = 1 != 2 < 3 <= 4 > 5 >=, and the jumps in the same order:
 * jb is <, jbe <=, ja >, jae >=, je =, jne !=. */
static int holds_rel(int rel, long a, long b)
{
    unsigned long x = (unsigned long)a, y = (unsigned long)b;

    switch (rel) {
    case 0: return x == y;
    case 1: return x != y;
    case 2: return x < y;
    case 3: return x <= y;
    case 4: return x > y;
    default: return x >= y;
    }
}

static int jump_rel(int j)
{
    static const int rel_of[] = { 2, 3, 4, 5, 0, 1 };

    return rel_of[j];
}

/* Make 'name' point at mem[off], or hold 0 when off < 0. */
static void point(const char *name, long off)
{
    if (off < 0)
        fprintf(f, "    mov 0, %s\n", name);
    else
        fprintf(f, "    lea mem[%ld], %s\n", off, name);
}

static void lea_case(void)
{
    static const int scales[] = { 1, 2, 4, 8 };
    int t = (int)rnd(8), where = (int)rnd(3), scale = scales[rnd(4)];
    int is_signed = types[t][0] == 'i';
    long n = (long)rnd(is_signed ? 201 : 101) - (is_signed ? 100 : 0);
    long k = (long)rnd(300), off;
    int with_index = rnd(4) != 0, base_in_data = rnd(3) == 0;
    char index[16];
    const char *base = base_in_data ? "dp" : "p";

    snprintf(index, sizeof index, "%s_%s", where == 0 ? "r" : where == 1 ? "d" : "s", types[t]);
    off = BASE + (with_index ? n * scale : 0) + k;

    point(base, BASE);
    if (with_index) {
        fprintf(f, "    mov %ld, %s\n", n, index);
        if (base_in_data)
            fprintf(f, "    mov dp, p\n");      /* lea's base is a register */
        fprintf(f, "    lea p + %s*%d + %ld, q\n", index, scale, k);
        fprintf(cases, "lea p + %s*%d + %ld with %s = %ld\n", index, scale, k, index, n);
    } else {
        if (base_in_data)
            fprintf(f, "    mov dp, p\n");
        fprintf(f, "    lea p + %ld, q\n", k);
        fprintf(cases, "lea p + %ld\n", k);
    }
    point("r", off);
    fprintf(f, "    cmp r, q\n    je { call exit(%d) }\n", ++ncases);
}

static void compare_case(void)
{
    long a = (long)rnd(8) * 100 - 100, b;   /* -100 means 0 */
    int pick = (int)rnd(3);

    if (pick == 0)
        b = a;
    else if (pick == 1)
        b = (long)rnd(8) * 100 - 100;
    else
        b = a + (long)rnd(3) - 1;
    if (a < 0)
        a = -1;
    if (b < -1)
        b = -1;
    point("p", a < 0 ? -1 : a);
    point("q", b < 0 ? -1 : b);
    if (a < 0)
        a = -(long)BASE * 4;   /* 0 compares below every address */
    if (b < 0)
        b = -(long)BASE * 4;

    if (rnd(2)) {
        int j = (int)rnd(6);
        /* cmp q, p is p - q: the jump is taken when p REL q. */
        int taken = holds_rel(jump_rel(j), a + BASE * 4, b + BASE * 4);

        fprintf(f, "    mov 0, hit\n    cmp q, p\n    %s { mov 1, hit }\n", jumps[j]);
        fprintf(f, "    cmp %d, hit\n    je { call exit(%d) }\n", taken ? 0 : 1, ++ncases);
        fprintf(cases, "cmp q, p then %s, p at %ld and q at %ld\n", jumps[j], a, b);
    } else {
        int rel = (int)rnd(6);
        int yes = holds_rel(rel, a + BASE * 4, b + BASE * 4);

        fprintf(f, "    mov 0, hit\n    if p %s q || hit = 5 { mov 1, hit }\n", rels[rel]);
        fprintf(f, "    cmp %d, hit\n    je { call exit(%d) }\n", yes ? 1 : 0, ++ncases);
        fprintf(cases, "if p %s q, p at %ld and q at %ld\n", rels[rel], a, b);
    }
}

int main(int argc, char **argv)
{
    int count, n, i, k;
    char path[512];

    if (argc != 3) {
        fprintf(stderr, "usage: ptragree DIR COUNT\n");
        return 2;
    }
    count = atoi(argv[2]);
    for (n = 1; n <= count; n++) {
        snprintf(path, sizeof path, "%s/ptr%d.j10", argv[1], n);
        f = fopen(path, "w");
        snprintf(path, sizeof path, "%s/ptr%d.cases", argv[1], n);
        cases = fopen(path, "w");
        if (f == NULL || cases == NULL) {
            fprintf(stderr, "ptragree: cannot write in %s\n", argv[1]);
            return 2;
        }
        fprintf(f, "program ptr%d\n\ndata    dp : *u8 = 0\n", n);
        for (i = 0; i < 8; i++)
            fprintf(f, "        d_%s : %s = 0\n", types[i], types[i]);
        fprintf(f, "\nbuffers mem : u8[%d]\n\nfunctions\n    start()\n\ncode\n", BASE * 2);
        fprintf(f, "function start {\n    regs  rbx p : *u8\n          r12 q : *u8\n"
                   "          r13 r : *u8\n          r14 hit : i64\n");
        for (i = 0; i < 8; i++)
            fprintf(f, "          r15 r_%s : %s\n", types[i], types[i]);
        fprintf(f, "    stack");
        for (i = 0; i < 8; i++)
            fprintf(f, "%s s_%s : %s\n", i ? "         " : "", types[i], types[i]);
        fprintf(f, "\n");
        /* A program exits with an 8-bit status: below 256 cases. */
        ncases = 0;
        for (k = 0; k < 60 && ncases < 250; k++) {
            if (rnd(2))
                lea_case();
            else
                compare_case();
        }
        total += ncases;
        fprintf(f, "    call exit(0)\n}\n");
        fclose(f);
        fclose(cases);
    }
    printf("%d\n", total);
    return 0;
}

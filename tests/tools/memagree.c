/*
 * memagree.c - check reads and writes of arrays, items, fields and
 * pointers against a model worked out here in C (chapter 10).  It shares
 * no code with jp10.
 *
 *   memagree DIR COUNT
 *
 * writes DIR/memN.j10 and DIR/memN.cases for N = 1 ... COUNT, and prints
 * how many cases it wrote.  Each program has one struct, It, of a size
 * from 1 to 16, 24 or 40 bytes, made of number fields with no padding,
 * and two arrays of it: one in buffers and one on the stack, each with
 * guard bytes on both sides.  It then makes random moves:
 *
 *   - a constant or a register into a field of an item, and one field
 *     into another (through r11 or via);
 *   - add on an unsigned field;
 *   - each reached through the array's name, a pointer in a register, or
 *     a pointer kept in data, with a constant index or an index variable
 *     of every type (i8 ... u64) kept in a register, in data or on the
 *     stack (a narrow one in a register often has all ones above it);
 *
 * and reads fields back, comparing each with the value the model works
 * out.  At the end every guard byte must be as it was.  A program exits
 * with 0, or with the number of the first case that disagrees; line N
 * of memN.cases says what case N was.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint64_t seed = 0xD1B54A32D192ED03ULL;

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

/* ------------------------------------------------------------------ */
/* The item type                                                      */
/* ------------------------------------------------------------------ */

static const int sizes[] = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 24, 40 };

typedef struct {
    int bytes;          /* 1, 2, 4 or 8 */
    int is_signed;
    int offset;
} Field;

static Field fields[64];
static int nfields, item_size, length;

/* Fields with no padding: the struct is aligned to the largest power of
 * two (up to 8) that divides its size, and is made of chunks of that
 * size, some split into smaller aligned fields. */
static void make_item(void)
{
    int align = 1, at = 0;

    item_size = sizes[rnd(sizeof sizes / sizeof sizes[0])];
    while (align < 8 && item_size % (align * 2) == 0)
        align *= 2;
    nfields = 0;
    while (at < item_size) {
        int chunk_end = at + align;

        while (at < chunk_end) {
            int b = 1 << rnd(4);

            /* A field of b bytes fits here if it stays in the chunk and
             * is aligned; the first field of the first chunk is always
             * the full chunk, so the struct's alignment is align. */
            if (at == 0)
                b = align;
            while (b > chunk_end - at || at % b != 0)
                b /= 2;
            fields[nfields].bytes = b;
            fields[nfields].is_signed = (int)rnd(2);
            fields[nfields].offset = at;
            nfields++;
            at += b;
        }
    }
}

/* ------------------------------------------------------------------ */
/* The model: the bytes of both arrays                                */
/* ------------------------------------------------------------------ */

static unsigned char mem[2][16 * 40];     /* 0: buffers array, 1: stack array */

static uint64_t load(int where, int item, const Field *f)
{
    uint64_t v = 0;
    int i;

    for (i = f->bytes - 1; i >= 0; i--)
        v = v << 8 | mem[where][item * item_size + f->offset + i];
    return v;
}

static void store(int where, int item, const Field *f, uint64_t v)
{
    int i;

    for (i = 0; i < f->bytes; i++)
        mem[where][item * item_size + f->offset + i] = (unsigned char)(v >> (8 * i));
}

static const char *type_of(int bytes, int is_signed)
{
    static char buf[4][8];
    static int which;
    char *b = buf[which++ % 4];

    snprintf(b, 8, "%c%d", is_signed ? 'i' : 'u', (bytes & 15) * 8);
    return b;
}

/* A field's value as a JP10 constant of its type. */
static const char *value_text(uint64_t v, int bytes, int is_signed)
{
    static char buf[4][32];
    static int which;
    char *b = buf[which++ % 4];
    uint64_t mask = bytes == 8 ? ~0ULL : (1ULL << (8 * bytes)) - 1;

    v &= mask;
    if (is_signed && (v >> (8 * bytes - 1)) & 1)
        snprintf(b, 32, "-%llu", (unsigned long long)((~v + 1) & mask));
    else
        snprintf(b, 32, "%llu", (unsigned long long)v);
    return b;
}

/* ------------------------------------------------------------------ */
/* Places                                                             */
/* ------------------------------------------------------------------ */

static const char *const index_types[] = { "i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64" };

/* The index variable of the first place of a line, which the second
 * place must not write again. */
static char first_index[48];

/* The text of a place: an item's field, reached one of several ways.
 * 'needs' is how many scratch registers its address takes. */
static void make_place(FILE *f, char *text, size_t size, int where, int item, int field,
                       int *needs, int second)
{
    int way = (int)rnd(where == 0 ? 3 : 2);     /* the stack array has no data pointer */
    int kind = (int)rnd(4);                      /* constant, register, data, stack index */

    /* The second place of a line keeps its index out of the register the
     * first one may use. */
    if (second && kind == 1)
        kind = 2;
    int t = (int)rnd(8);
    const char *base;
    char index[48];
    size_t n;
    int odd = !(item_size == 1 || item_size == 2 || item_size == 4 || item_size == 8);

    *needs = 0;
    if (!second)
        first_index[0] = '\0';
    if (way == 0) {
        base = where == 0 ? "arr" : "sarr";
    } else if (way == 1) {
        base = where == 0 ? "pa" : "ps";
    } else {
        base = "dp";
        *needs = 1;
    }

    if (kind == 0) {
        snprintf(index, sizeof index, "%d", item);
    } else {
        const char *store_in = kind == 1 ? "ix" : kind == 2 ? "di" : "si";

        snprintf(index, sizeof index, "%s_%s", store_in, index_types[t]);
        if (second && strcmp(index, first_index) == 0) {
            snprintf(index, sizeof index, "%d", item);
            snprintf(text, size, "%s[%s].f%d", base, index, field);
            return;
        }
        if (!second)
            snprintf(first_index, sizeof first_index, "%s", index);
        /* A narrow index in a register whose top bits are all ones: only
         * an extended index finds the right item. */
        if (kind == 1 && t != 3 && t != 7 && rnd(2))
            fprintf(f, "    mov -1, ix_i64\n");
        /* Half of the time a constant goes with the index (stage 10):
         * index + k or index - k, where the variable holds the rest.  An
         * unsigned index starts at 0; i8 ends at 127. */
        if (rnd(2)) {
            int k = 1 + (int)rnd(5), add = (int)rnd(2);

            if (add && t >= 4 && k > item)
                add = 0;
            fprintf(f, "    mov %d, %s\n", add ? item - k : item + k, index);
            n = strlen(index);
            snprintf(index + n, sizeof index - n, " %c %d", add ? '+' : '-', k);
        } else {
            fprintf(f, "    mov %d, %s\n", item, index);
        }
        if (!(kind == 1 && (t == 3 || t == 7) && !odd))
            (*needs)++;
    }
    snprintf(text, size, "%s[%s].f%d", base, index, field);
}

/* ------------------------------------------------------------------ */
/* One program                                                        */
/* ------------------------------------------------------------------ */

static int ncases;
static FILE *cases;

/* Read a field into its value register and compare it with the model. */
static void check_field(FILE *f, int where, int item, int field)
{
    const Field *x = &fields[field];
    char place[96];
    int needs;
    uint64_t want = load(where, item, x);

    make_place(f, place, sizeof place, where, item, field, &needs, 0);
    fprintf(f, "    mov %s, v_%s%s\n", place, type_of(x->bytes, x->is_signed),
            needs == 2 ? " via rax" : "");
    fprintf(f, "    cmp %s, v_%s\n", value_text(want, x->bytes, x->is_signed),
            type_of(x->bytes, x->is_signed));
    fprintf(f, "    je { call exit(%d) }\n", ++ncases);
    fprintf(cases, "%s should be %s\n", place, value_text(want, x->bytes, x->is_signed));
}

static void write_program(FILE *f, int n)
{
    int ops = 20 + (int)rnd(30), i, k, w, it;

    make_item();
    length = 2 + (int)rnd(15);
    if (length * item_size > (int)sizeof mem[0])
        length = (int)sizeof mem[0] / item_size;
    memset(mem, 0, sizeof mem);

    fprintf(f, "# Item size %d, %d items.\nprogram mem%d\n\n", item_size, length, n);
    fprintf(f, "struct  It {");
    for (i = 0; i < nfields; i++)
        fprintf(f, "%s f%d: %s", i ? "," : "", i, type_of(fields[i].bytes, fields[i].is_signed));
    fprintf(f, " }\n\n");
    fprintf(f, "data    dp : *It = 0\n");
    for (i = 0; i < 8; i++)
        fprintf(f, "        di_%s : %s = 0\n", index_types[i], index_types[i]);
    fprintf(f, "\nbuffers ga  : u8[16]\n        arr : It[%d]\n        gb  : u8[16]\n\n", length);
    fprintf(f, "functions\n    start()\n\ncode\nfunction start {\n");
    fprintf(f, "    regs  r12 pa : *It\n          r13 ps : *It\n");
    for (i = 0; i < 8; i++)
        fprintf(f, "          r14 ix_%s : %s\n", index_types[i], index_types[i]);
    for (i = 0; i < 8; i++)
        fprintf(f, "          rbx v_%s : %s\n", index_types[i], index_types[i]);
    fprintf(f, "    stack sa : u8[16]\n          sarr : It[%d]\n          sb : u8[16]\n", length);
    for (i = 0; i < 8; i++)
        fprintf(f, "          si_%s : %s\n", index_types[i], index_types[i]);
    fprintf(f, "\n");

    /* The stack starts empty: zero the stack array, and mark its guards. */
    for (k = 0; k < length; k++)
        for (i = 0; i < nfields; i++)
            fprintf(f, "    mov 0, sarr[%d].f%d\n", k, i);
    for (k = 0; k < 16; k++)
        fprintf(f, "    mov 90, sa[%d]\n    mov 90, sb[%d]\n", k, k);
    fprintf(f, "    lea arr, pa\n    lea sarr, ps\n    lea arr, dp\n");

    /* A program exits with an 8-bit status: below 256 cases, with room
     * for the read-back and the 64 guard bytes. */
    for (k = 0; k < ops && ncases < 120; k++) {
        int field = (int)rnd((unsigned)nfields);
        const Field *x = &fields[field];
        const char *vt = type_of(x->bytes, x->is_signed);
        char place[96], place2[96];
        int needs, needs2;

        w = (int)rnd(2);
        it = (int)rnd((unsigned)length);
        switch (rnd(5)) {
        case 0: {       /* a constant into a field */
            uint64_t v = rnd64();
            int own;

            if (x->bytes < 8)
                v &= (1ULL << (8 * x->bytes)) - 1;
            /* A 64-bit constant beyond 32 bits goes through a register. */
            own = x->bytes == 8 && (x->is_signed ? !(v < 0x80000000ULL
                                                     || v >= 0xFFFFFFFF80000000ULL)
                                                 : v > 0x7FFFFFFFULL);
            make_place(f, place, sizeof place, w, it, field, &needs, 0);
            if (needs + own > 2) {
                fprintf(f, "    mov %s, v_%s\n", value_text(v, x->bytes, x->is_signed), vt);
                fprintf(f, "    mov v_%s, %s%s\n", vt, place, needs == 2 ? " via rax" : "");
            } else {
                fprintf(f, "    mov %s, %s%s\n", value_text(v, x->bytes, x->is_signed), place,
                        needs + own == 2 ? " via rax" : "");
            }
            store(w, it, x, v);
            break;
        }
        case 1: {       /* a register into a field */
            uint64_t v = rnd64();

            make_place(f, place, sizeof place, w, it, field, &needs, 0);
            fprintf(f, "    mov %s, v_%s\n", value_text(v, x->bytes, x->is_signed), vt);
            fprintf(f, "    mov v_%s, %s%s\n", vt, place, needs == 2 ? " via rax" : "");
            store(w, it, x, v);
            break;
        }
        case 2: {       /* a field into another of the same type */
            int other = -1, j, w2 = (int)rnd(2), it2 = (int)rnd((unsigned)length);

            for (j = 0; j < nfields; j++)
                if (fields[j].bytes == x->bytes && fields[j].is_signed == x->is_signed
                    && rnd(2))
                    other = j;
            if (other < 0)
                other = field;
            make_place(f, place, sizeof place, w, it, field, &needs, 0);
            make_place(f, place2, sizeof place2, w2, it2, other, &needs2, 1);
            if (needs + needs2 + 1 > 2) {
                /* Too many scratch registers: go through the value register. */
                fprintf(f, "    mov %s, v_%s%s\n", place, vt, needs == 2 ? " via rax" : "");
                fprintf(f, "    mov v_%s, %s%s\n", vt, place2, needs2 == 2 ? " via rax" : "");
            } else {
                fprintf(f, "    mov %s, %s%s\n", place, place2,
                        needs + needs2 + 1 == 2 ? " via rax" : "");
            }
            store(w2, it2, &fields[other], load(w, it, x));
            break;
        }
        case 3:         /* add on an unsigned field */
            if (x->is_signed) {
                check_field(f, w, it, field);
                break;
            }
            {
                uint64_t v = rnd(100000);

                make_place(f, place, sizeof place, w, it, field, &needs, 0);
                if (x->bytes < 4)
                    v &= (1ULL << (8 * x->bytes)) - 1;
                fprintf(f, "    add %llu, %s%s\n", (unsigned long long)v, place,
                        needs == 2 ? " via rax" : "");
                store(w, it, x, load(w, it, x) + v);
            }
            break;
        default:
            check_field(f, w, it, field);
            break;
        }
    }

    /* Read back every field of every item. */
    for (w = 0; w < 2; w++)
        for (it = 0; it < length; it++)
            for (i = 0; i < nfields; i++)
                if (rnd(3) == 0 && ncases < 185)
                    check_field(f, w, it, i);

    /* The guards. */
    for (k = 0; k < 16; k++) {
        fprintf(f, "    cmp 0, ga[%d]\n    je { call exit(%d) }\n", k, ++ncases);
        fprintf(cases, "ga[%d] should still be 0\n", k);
        fprintf(f, "    cmp 0, gb[%d]\n    je { call exit(%d) }\n", k, ++ncases);
        fprintf(cases, "gb[%d] should still be 0\n", k);
        fprintf(f, "    cmp 90, sa[%d]\n    je { call exit(%d) }\n", k, ++ncases);
        fprintf(cases, "sa[%d] should still be 90\n", k);
        fprintf(f, "    cmp 90, sb[%d]\n    je { call exit(%d) }\n", k, ++ncases);
        fprintf(cases, "sb[%d] should still be 90\n", k);
    }
    fprintf(f, "    call exit(0)\n}\n");
}

int main(int argc, char **argv)
{
    int count, n, total = 0;
    char path[512];

    if (argc != 3) {
        fprintf(stderr, "usage: memagree DIR COUNT\n");
        return 2;
    }
    count = atoi(argv[2]);
    for (n = 1; n <= count; n++) {
        FILE *f;

        snprintf(path, sizeof path, "%s/mem%d.j10", argv[1], n);
        f = fopen(path, "w");
        snprintf(path, sizeof path, "%s/mem%d.cases", argv[1], n);
        cases = fopen(path, "w");
        if (f == NULL || cases == NULL) {
            fprintf(stderr, "memagree: cannot write in %s\n", argv[1]);
            return 2;
        }
        ncases = 0;
        write_program(f, n);
        total += ncases;
        fclose(f);
        fclose(cases);
    }
    printf("%d\n", total);
    return 0;
}

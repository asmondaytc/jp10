/*
 * layout.c - check that structs are laid out as C lays them out
 * (chapter 3).  It shares no code with jp10.
 *
 *   layout DIR COUNT
 *
 * writes DIR/layoutN.j10 and DIR/layoutN.c for N = 1 ... COUNT.  Each
 * pair declares the same random structs: numbers of every size,
 * pointers, arrays of numbers and of structs, and earlier structs as
 * fields.  Padding fields are put in wherever a field would not be
 * aligned and at the end, so jp10 gives no warning, and then the layout
 * must match C's.
 *
 * Both programs set every number in the item at index 1 of a two-item
 * array of each struct to its own value, and then write the two items,
 * the struct's size and offsetof of each of its fields (JP10 after 1.0.1),
 * as raw bytes, to standard output.  Any field at the wrong offset, or a
 * wrong size, makes the outputs differ.
 *
 * It prints the number of fields it made.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint64_t seed = 0x2545F4914F6CDD1DULL;

static unsigned rnd(unsigned n)
{
    seed ^= seed >> 12;
    seed ^= seed << 25;
    seed ^= seed >> 27;
    return (unsigned)((seed * 2685821657736338717ULL) >> 33) % n;
}

/* ------------------------------------------------------------------ */
/* Structs                                                            */
/* ------------------------------------------------------------------ */

enum { K_NUM, K_PTR, K_NUMARR, K_STRUCT, K_STRUCTARR, K_PAD };

typedef struct {
    int kind;
    int bits;           /* K_NUM, K_NUMARR */
    int is_signed;
    int count;          /* arrays */
    int sub;            /* K_STRUCT, K_STRUCTARR: which struct */
    int pad;            /* K_PAD: bytes */
} Field;

#define MAX_STRUCTS 6
#define MAX_FIELDS 24

typedef struct {
    Field f[MAX_FIELDS];
    int n;
    long size, align;
} Struct;

static Struct structs[MAX_STRUCTS];
static int nstructs;
static int pads;

static long field_size(const Field *f, long *align)
{
    switch (f->kind) {
    case K_NUM:       *align = f->bits / 8; return f->bits / 8;
    case K_PTR:       *align = 8; return 8;
    case K_NUMARR:    *align = f->bits / 8; return (long)f->count * (f->bits / 8);
    case K_STRUCT:    *align = structs[f->sub].align; return structs[f->sub].size;
    case K_STRUCTARR: *align = structs[f->sub].align; return f->count * structs[f->sub].size;
    default:          *align = 1; return f->pad;
    }
}

/* A struct of random fields, padded so every field is aligned. */
static void make_struct(int k)
{
    Struct *s = &structs[k];
    int want = 1 + (int)rnd(7), i;
    long offset = 0, align = 1, a, size;

    s->n = 0;
    for (i = 0; i < want; i++) {
        Field f;
        int pick = (int)rnd(k > 0 ? 6 : 4);

        memset(&f, 0, sizeof f);
        f.bits = 8 << rnd(4);
        f.is_signed = (int)rnd(2);
        if (pick <= 1) {
            f.kind = K_NUM;
        } else if (pick == 2) {
            f.kind = K_PTR;
        } else if (pick == 3) {
            f.kind = K_NUMARR;
            f.count = 1 + (int)rnd(5);
        } else if (pick == 4) {
            f.kind = K_STRUCT;
            f.sub = (int)rnd((unsigned)k);
        } else {
            f.kind = K_STRUCTARR;
            f.sub = (int)rnd((unsigned)k);
            f.count = 1 + (int)rnd(3);
        }
        size = field_size(&f, &a);
        if (offset % a != 0) {
            Field p;

            memset(&p, 0, sizeof p);
            p.kind = K_PAD;
            p.pad = (int)(a - offset % a);
            s->f[s->n++] = p;
            offset += p.pad;
        }
        s->f[s->n++] = f;
        offset += size;
        if (a > align)
            align = a;
    }
    if (offset % align != 0) {
        Field p;

        memset(&p, 0, sizeof p);
        p.kind = K_PAD;
        p.pad = (int)(align - offset % align);
        s->f[s->n++] = p;
        offset += p.pad;
    }
    s->size = offset;
    s->align = align;
}

/* ------------------------------------------------------------------ */
/* Writing the two programs                                           */
/* ------------------------------------------------------------------ */

static void jp10_type(FILE *f, const Field *x)
{
    switch (x->kind) {
    case K_NUM:       fprintf(f, "%c%d", x->is_signed ? 'i' : 'u', x->bits); break;
    case K_PTR:       fprintf(f, "*u%d", x->bits); break;
    case K_NUMARR:    fprintf(f, "%c%d[%d]", x->is_signed ? 'i' : 'u', x->bits, x->count); break;
    case K_STRUCT:    fprintf(f, "S%d", x->sub); break;
    case K_STRUCTARR: fprintf(f, "S%d[%d]", x->sub, x->count); break;
    default:          fprintf(f, "u8[%d]", x->pad); break;
    }
}

static const char *c_number(int bits, int is_signed)
{
    static char buf[16];

    snprintf(buf, sizeof buf, "%sint%d_t", is_signed ? "" : "u", bits);
    return buf;
}

static void c_field(FILE *f, const Field *x, int i)
{
    switch (x->kind) {
    case K_NUM:       fprintf(f, "    %s f%d;\n", c_number(x->bits, x->is_signed), i); break;
    case K_PTR:       fprintf(f, "    %s *f%d;\n", c_number(x->bits, 0), i); break;
    case K_NUMARR:    fprintf(f, "    %s f%d[%d];\n", c_number(x->bits, x->is_signed), i, x->count); break;
    case K_STRUCT:    fprintf(f, "    struct S%d f%d;\n", x->sub, i); break;
    case K_STRUCTARR: fprintf(f, "    struct S%d f%d[%d];\n", x->sub, i, x->count); break;
    default:          fprintf(f, "    uint8_t pad%d[%d];\n", ++pads, x->pad); break;
    }
}

static int nvalues;

/* A value for a number of this size, its own for each field, that fits
 * any type of that size. */
static unsigned long long next_value(int bits)
{
    unsigned long long v = (unsigned long long)(++nvalues) * 37 + 11;

    if (bits == 8)
        return v % 120 + 1;
    if (bits == 16)
        return v % 30000 + 1;
    return v * 1000003ULL % 2000000000ULL + 1;
}

/* Set every number inside one struct, reached by 'path', in both. */
static void set_numbers(FILE *j, FILE *c, int k, const char *path)
{
    const Struct *s = &structs[k];
    char sub[512];
    int i, e;

    for (i = 0; i < s->n; i++) {
        const Field *x = &s->f[i];

        switch (x->kind) {
        case K_NUM: {
            unsigned long long v = next_value(x->bits);

            fprintf(j, "    mov %llu, %s.f%d\n", v, path, i);
            fprintf(c, "    %s.f%d = %lluULL;\n", path, i, v);
            break;
        }
        case K_NUMARR:
            for (e = 0; e < x->count; e++) {
                unsigned long long v = next_value(x->bits);

                fprintf(j, "    mov %llu, %s.f%d[%d]\n", v, path, i, e);
                fprintf(c, "    %s.f%d[%d] = %lluULL;\n", path, i, e, v);
            }
            break;
        case K_STRUCT:
            snprintf(sub, sizeof sub, "%s.f%d", path, i);
            set_numbers(j, c, x->sub, sub);
            break;
        case K_STRUCTARR:
            for (e = 0; e < x->count; e++) {
                snprintf(sub, sizeof sub, "%s.f%d[%d]", path, i, e);
                set_numbers(j, c, x->sub, sub);
            }
            break;
        default:
            break;
        }
    }
}

int main(int argc, char **argv)
{
    int count, n, k, i;
    char path[512];

    if (argc != 3) {
        fprintf(stderr, "usage: layout DIR COUNT\n");
        return 2;
    }
    count = atoi(argv[2]);
    for (n = 1; n <= count; n++) {
        FILE *j, *c;

        nstructs = 1 + (int)rnd(MAX_STRUCTS);
        for (k = 0; k < nstructs; k++)
            make_struct(k);

        snprintf(path, sizeof path, "%s/layout%d.j10", argv[1], n);
        j = fopen(path, "w");
        snprintf(path, sizeof path, "%s/layout%d.c", argv[1], n);
        c = fopen(path, "w");
        if (j == NULL || c == NULL) {
            fprintf(stderr, "layout: cannot write in %s\n", argv[1]);
            return 2;
        }

        /* The JP10 program. */
        fprintf(j, "program layout%d\n\n", n);
        for (k = 0; k < nstructs; k++) {
            const Struct *s = &structs[k];

            fprintf(j, "%s S%d {\n", k == 0 ? "struct " : "       ", k);
            for (i = 0; i < s->n; i++) {
                fprintf(j, "            f%d: ", i);
                jp10_type(j, &s->f[i]);
                fprintf(j, "%s\n", i + 1 < s->n ? "," : "");
            }
            fprintf(j, "        }\n");
        }
        fprintf(j, "\ndata    size : u64 = 0\n\n");
        for (k = 0; k < nstructs; k++)
            fprintf(j, "%s v%d : S%d[2]\n", k == 0 ? "buffers" : "       ", k, k);
        fprintf(j, "\nfunctions\n    start()\n\ncode\nfunction start {\n");
        /* One register, a name for each pointer type it holds. */
        fprintf(j, "    regs  rbx size_at : *u64\n");
        for (k = 0; k < nstructs; k++)
            fprintf(j, "          rbx p%d : *S%d\n", k, k);
        fprintf(j, "\n");

        /* The C program. */
        fprintf(c, "#include <stddef.h>\n#include <stdint.h>\n#include <stdio.h>\n\n");
        pads = 0;
        for (k = 0; k < nstructs; k++) {
            const Struct *s = &structs[k];

            fprintf(c, "struct S%d {\n", k);
            for (i = 0; i < s->n; i++)
                c_field(c, &s->f[i], i);
            fprintf(c, "};\n");
        }
        for (k = 0; k < nstructs; k++)
            fprintf(c, "static struct S%d v%d[2];\n", k, k);
        fprintf(c, "\nint main(void)\n{\n    uint64_t size;\n\n");

        nvalues = 0;
        for (k = 0; k < nstructs; k++) {
            char jpath[32];

            /* The same path is a place in JP10 and in C: v0[1].f2[0] */
            snprintf(jpath, sizeof jpath, "v%d[1]", k);
            set_numbers(j, c, k, jpath);
            fprintf(j, "    lea v%d, p%d\n", k, k);
            fprintf(j, "    mov ask write(1, p%d as *u8, sizeof(S%d) * 2), _\n", k, k);
            fprintf(j, "    mov sizeof(S%d), size\n", k);
            fprintf(j, "    lea size, size_at\n");
            fprintf(j, "    mov ask write(1, size_at as *u8, 8), _\n");
            fprintf(c, "    fwrite(v%d, sizeof v%d, 1, stdout);\n", k, k);
            fprintf(c, "    size = sizeof(struct S%d);\n", k);
            fprintf(c, "    fwrite(&size, 8, 1, stdout);\n");
            for (i = 0; i < structs[k].n; i++) {
                if (structs[k].f[i].kind == K_PAD)
                    continue;           /* named padN in C */
                fprintf(j, "    mov offsetof(S%d, f%d), size\n", k, i);
                fprintf(j, "    lea size, size_at\n");
                fprintf(j, "    mov ask write(1, size_at as *u8, 8), _\n");
                fprintf(c, "    size = offsetof(struct S%d, f%d);\n", k, i);
                fprintf(c, "    fwrite(&size, 8, 1, stdout);\n");
            }
        }
        fprintf(j, "    call exit(0)\n}\n");
        fprintf(c, "    return 0;\n}\n");
        fclose(j);
        fclose(c);
    }
    printf("%d\n", count);
    return 0;
}

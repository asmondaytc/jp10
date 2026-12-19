/*
 * jumpagree.c - every conditional jump with break, break NAME and continue,
 * inside and outside preserve, taken and not taken.  It shares no code
 * with jp10.
 *
 *   jumpagree DIR
 *
 * writes DIR/jumps.j10, a program with one function per case, and
 * DIR/jumps.want: what it must print, one line per case, "N 0" when the
 * jump is taken and "N 1" when it is not.  Whether it is taken is worked
 * out here, from the values the case compares.
 *
 * A conditional break, break NAME or continue that leaves a preserve block
 * is made by jp10 as the opposite jump over the putting back of the
 * registers; every jump must therefore have its opposite (1.0.1 had none
 * for jp and jnp, and jumped the wrong way).
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static FILE *prog, *want;
static int cases;
static char changes[1024][32];          /* each case's changes line */

enum family { SIGNED, UNSIGNED, TEST, OVERFLOW, PARITY, DECIMAL };

/* the lines that set the flags, and whether the jump is then taken */
static int setup(enum family f, const char *j, long long a, long long b, char *out)
{
    unsigned long long ua = (unsigned long long)a, ub = (unsigned long long)b;
    int t = 0;

    switch (f) {
    case SIGNED:
        sprintf(out, "        mov %lld, s\n        cmp %lld, s\n", a, b);
        if (!strcmp(j, "je")) t = a == b;
        if (!strcmp(j, "jne")) t = a != b;
        if (!strcmp(j, "jl")) t = a < b;
        if (!strcmp(j, "jle")) t = a <= b;
        if (!strcmp(j, "jg")) t = a > b;
        if (!strcmp(j, "jge")) t = a >= b;
        break;
    case UNSIGNED:
        sprintf(out, "        mov %llu, u\n        cmp %llu, u\n", ua, ub);
        if (!strcmp(j, "je")) t = ua == ub;
        if (!strcmp(j, "jne")) t = ua != ub;
        if (!strcmp(j, "jb")) t = ua < ub;
        if (!strcmp(j, "jbe")) t = ua <= ub;
        if (!strcmp(j, "ja")) t = ua > ub;
        if (!strcmp(j, "jae")) t = ua >= ub;
        break;
    case TEST:
        sprintf(out, "        mov %lld, s\n        test s, s\n", a);
        t = !strcmp(j, "jz") ? a == 0 : a != 0;
        break;
    case OVERFLOW:                      /* a + 1 overflows only for the largest */
        sprintf(out, "        mov %lld, s\n        add 1, s\n", a);
        t = !strcmp(j, "jo") ? a == 0x7FFFFFFFFFFFFFFFLL : a != 0x7FFFFFFFFFFFFFFFLL;
        break;
    case PARITY:                        /* a = 1: not a number */
        sprintf(out, "        mov %s, x\n        divsd x, x\n        ucomisd x, x\n",
                a ? "0.0" : "2.0");
        t = !strcmp(j, "jp") ? a == 1 : a == 0;
        break;
    case DECIMAL: {                     /* x against y; 99 stands for not a number */
        double x = (double)a, y = (double)b;
        int nan = a == 99 || b == 99;
        sprintf(out, "        mov %s, x\n        divsd %s, x\n        mov %s, y\n        divsd %s, y\n"
                     "        ucomisd y, x\n",
                a == 99 ? "0.0" : "1.0", a == 99 ? "x" : "1.0",
                b == 99 ? "0.0" : "1.0", b == 99 ? "y" : "1.0");
        if (a != 99)
            sprintf(out, "        mov %lld.0, x\n        mov %s, y\n        divsd %s, y\n"
                         "        ucomisd y, x\n", a, b == 99 ? "0.0" : "1.0", b == 99 ? "y" : "1.0");
        if (a != 99 && b != 99)
            sprintf(out, "        mov %lld.0, x\n        mov %lld.0, y\n        ucomisd y, x\n", a, b);
        if (!strcmp(j, "ja")) t = !nan && x > y;
        if (!strcmp(j, "jae")) t = !nan && x >= y;
        break;
    }
    }
    return t;
}

static void one(enum family f, const char *j, long long a, long long b)
{
    static const char *const forms[] = { "break", "break NAME", "continue" };
    char set[512];
    int form, inside, t = setup(f, j, a, b, set);

    for (form = 0; form < 3; form++)
        for (inside = 0; inside < 2; inside++) {
            const char *open = inside ? "        preserve rbx {\n    " : "";
            const char *close = inside ? "        }\n" : "";
            int n = ++cases;

            snprintf(changes[n], sizeof changes[n], "%s%s",
                     f == UNSIGNED ? "r9" : f == PARITY ? "xmm0" : f == DECIMAL ? "xmm0, xmm1" : "r8",
                     form == 2 ? ", r10" : "");

            fprintf(prog, "function c%d {             # %s %s, %s preserve\n", n, j,
                    forms[form], inside ? "inside" : "outside");
            fprintf(prog, "    regs  r8 s : i64\n          r9 u : u64\n          r10 k : i64\n"
                          "          xmm0 x : f64\n          xmm1 y : f64\n\n");
            fprintf(prog, "    mov 0, r\n");
            if (form == 0) {
                fprintf(prog, "    loop {\n%s%s        %s break\n%s        mov 1, r\n        break\n    }\n}\n\n",
                        set, open, j, close);
            } else if (form == 1) {
                fprintf(prog, "    loop outer {\n    loop {\n%s%s        %s break outer\n%s"
                              "        mov 1, r\n        break outer\n    }\n    }\n}\n\n",
                        set, open, j, close);
            } else {
                fprintf(prog, "    mov 0, k\n    loop {\n        inc k\n        if k > 1 { break }"
                              "      # back here: the jump was taken\n%s%s        %s continue\n%s"
                              "        mov 1, r\n        break\n    }\n}\n\n",
                        set, open, j, close);
            }
            fprintf(want, "%d %d\n", n, t ? 0 : 1);
        }
}

int main(int argc, char **argv)
{
    static const char *const sj[] = { "je", "jne", "jl", "jle", "jg", "jge" };
    static const char *const uj[] = { "je", "jne", "jb", "jbe", "ja", "jae" };
    static const long long sv[][2] = { { 1, 2 }, { 2, 2 }, { 3, 2 }, { -5, 2 }, { 2, -5 } };
    static const long long uv[][2] = { { 1, 2 }, { 2, 2 }, { 3, 2 }, { -1, 2 } };
    static const long long dv[][2] = { { 1, 2 }, { 2, 2 }, { 3, 2 }, { 99, 2 }, { 2, 99 } };
    char path[1024];
    FILE *body;
    size_t i, k;
    int n;

    if (argc != 2) {
        fprintf(stderr, "usage: jumpagree DIR\n");
        return 2;
    }
    snprintf(path, sizeof path, "%s/jumps.body", argv[1]);
    prog = fopen(path, "w+");
    snprintf(path, sizeof path, "%s/jumps.want", argv[1]);
    want = fopen(path, "w");
    if (prog == NULL || want == NULL)
        return 1;
    for (i = 0; i < 6; i++)
        for (k = 0; k < 5; k++)
            one(SIGNED, sj[i], sv[k][0], sv[k][1]);
    for (i = 0; i < 6; i++)
        for (k = 0; k < 4; k++)
            one(UNSIGNED, uj[i], uv[k][0], uv[k][1]);
    for (k = 0; k < 2; k++) {
        one(TEST, "jz", k ? 5 : 0, 0);
        one(TEST, "jnz", k ? 5 : 0, 0);
        one(OVERFLOW, "jo", k ? 1 : 0x7FFFFFFFFFFFFFFFLL, 0);
        one(OVERFLOW, "jno", k ? 1 : 0x7FFFFFFFFFFFFFFFLL, 0);
        one(PARITY, "jp", (long long)k, 0);
        one(PARITY, "jnp", (long long)k, 0);
    }
    for (k = 0; k < 5; k++) {
        one(DECIMAL, "ja", dv[k][0], dv[k][1]);
        one(DECIMAL, "jae", dv[k][0], dv[k][1]);
    }

    /* the program: the declarations, then the functions */
    snprintf(path, sizeof path, "%s/jumps.j10", argv[1]);
    body = fopen(path, "w");
    if (body == NULL)
        return 1;
    fprintf(body, "# Written by tests/tools/jumpagree: every jump leaving loops, inside and\n"
                  "# outside preserve\nprogram jumps\nuse print\n\nfunctions\n");
    for (n = 1; n <= cases; n++)
        fprintf(body, "    c%d()\n        returns rax r: i64\n        changes %s\n", n, changes[n]);
    fprintf(body, "    start()\n\ncode\n");
    rewind(prog);
    {
        int c;
        while ((c = fgetc(prog)) != EOF)
            fputc(c, body);
    }
    fprintf(body, "function start {\n    regs  rax r : i64\n\n");
    for (n = 1; n <= cases; n++)
        fprintf(body, "    mov c%d(), r\n    call print(%d, \" \", r, \"\\n\")\n", n, n);
    fprintf(body, "    call exit(0)\n}\n");
    fclose(body);
    fclose(prog);
    fclose(want);
    snprintf(path, sizeof path, "%s/jumps.body", argv[1]);
    remove(path);
    return 0;
}

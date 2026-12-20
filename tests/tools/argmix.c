/*
 * argmix.c - random calls whose arguments read each other's registers,
 * mixing whole numbers and decimals (after stage 9).  It shares no code
 * with jp10.
 *
 *   argmix DIR COUNT SEED
 *
 * writes DIR/argmix.j10, with COUNT cases.  Case N is two functions:
 * fN, whose parameters sit in random registers, whole-number ones and xmm
 * ones, and which stores the bits of each into got; and caseN, which
 * fills registers, always including those fN takes its parameters in, and
 * calls fN with arguments taken from them: as they are, with "as u64",
 * "as i64" or "as f64" across the two kinds, through a pointer held in one
 * of them (p[0]), widened from an i32, or constants.  start runs every
 * case and compares got with what this tool worked out: it prints "case
 * N, parameter I: got X, want Y" for each difference and exits with 1 if
 * there was one, else 0.  The loads read each other's registers in
 * circles: jp10 turns them with xchg, or through r11 when an xmm register
 * and a whole-number one read each other.
 */
#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint64_t seed;
static char **text_at;
static size_t *ntext_at;

static uint64_t rnd(void)
{
    seed ^= seed >> 12;
    seed ^= seed << 25;
    seed ^= seed >> 27;
    return seed * 2685821657736338717ULL;
}

static int pick(int n) { return (int)(rnd() % (uint64_t)n); }

#define NGP 9
#define NXMM 5
#define NREGS (NGP + NXMM)
#define NCELLS 16
#define MAXCASES 2000

static const char *const names[NREGS] = {
    "rdi", "rsi", "rdx", "rcx", "r8", "r9", "r10", "rbx", "r12",
    "xmm0", "xmm1", "xmm2", "xmm3", "xmm4"
};

static uint64_t ucell[NCELLS];
static double fcell[NCELLS];

static uint64_t bits_of(double d)
{
    uint64_t u;
    memcpy(&u, &d, 8);
    return u;
}

/* What caseN puts in a register. */
enum held { NONE, U64, I32, F64, PTR_U, PTR_F };

typedef struct {
    enum held held;
    uint64_t u;                 /* U64 */
    int32_t i;                  /* I32 */
    double d;                   /* F64 */
    int cell;                   /* PTR_U, PTR_F: which cell it points to */
} Slot;

typedef struct {
    int np;
    int preg[4];                /* each parameter's register */
    const char *ptype[4];       /* u64, i64 or f64 */
    uint64_t want[4];
} Case;

static Case cases[MAXCASES + 1];
static char changes[MAXCASES + 1][160];   /* caseN's changes line, worked out with its code */

int main(int argc, char **argv)
{
    char path[1024];
    FILE *out;
    int count, c, i, r, first;

    if (argc != 4) {
        fprintf(stderr, "usage: argmix DIR COUNT SEED\n");
        return 2;
    }
    count = atoi(argv[2]);
    if (count < 1 || count > MAXCASES)
        return 2;
    seed = 0x9E3779B97F4A7C15ULL ^ ((uint64_t)atol(argv[3]) * 0x100000001B3ULL);
    snprintf(path, sizeof path, "%s/argmix.j10", argv[1]);
    {
        static char *text;
        static size_t ntext;
        out = open_memstream(&text, &ntext);
        text_at = &text;
        ntext_at = &ntext;
    }
    if (out == NULL)
        return 1;

    for (i = 0; i < NCELLS; i++) {
        ucell[i] = rnd();
        fcell[i] = (double)(int64_t)(rnd() % 2000001) / 8.0 - 125000.0;  /* exact in %.3f */
    }
    fprintf(out, "# Written by tests/tools/argmix (seed %s): calls whose arguments read\n"
                 "# each other's registers, whole numbers and decimals mixed\n"
                 "program argmix\nuse print\n\n", argv[3]);
    fprintf(out, "data    ucell : u64[%d] = {", NCELLS);
    for (i = 0; i < NCELLS; i++)
        fprintf(out, "%s%llu", i ? ", " : " ", (unsigned long long)ucell[i]);
    fprintf(out, " }\n        fcell : f64[%d] = {", NCELLS);
    for (i = 0; i < NCELLS; i++)
        fprintf(out, "%s%.3f", i ? ", " : " ", fcell[i]);
    fprintf(out, " }\nbuffers got : u64[4]\n\nfunctions\n");

    /* the declarations */
    for (c = 1; c <= count; c++) {
        Case *k = &cases[c];
        int used[NREGS] = { 0 };

        k->np = 1 + pick(4);
        for (i = 0; i < k->np; i++) {
            do
                k->preg[i] = pick(3) == 0 ? NGP + pick(NXMM) : pick(NGP);
            while (used[k->preg[i]]);
            used[k->preg[i]] = 1;
            k->ptype[i] = k->preg[i] >= NGP ? "f64" : (pick(4) == 0 ? "i64" : "u64");
        }
        fprintf(out, "    f%d(", c);
        for (i = 0; i < k->np; i++)
            fprintf(out, "%s%s a%d: %s", i ? ", " : "", names[k->preg[i]], i, k->ptype[i]);
        fprintf(out, ")\n        changes got\n");
        fprintf(out, "    case%d()\n        changes CHANGES%d\n", c, c);
    }
    fprintf(out, "    start()\n\ncode\n");

    /* the code: fN stores its parameters; caseN fills registers and calls */
    for (c = 1; c <= count; c++) {
        Case *k = &cases[c];
        Slot slot[NREGS];
        int used[NREGS] = { 0 };

        fprintf(out, "function f%d {\n", c);
        for (i = 0; i < k->np; i++)
            fprintf(out, "    mov a%d%s, got[%d]\n", i,
                    strcmp(k->ptype[i], "u64") == 0 ? "" : " as u64", i);
        fprintf(out, "}\n\n");

        for (i = 0; i < k->np; i++)
            used[k->preg[i]] = 1;
        memset(slot, 0, sizeof slot);
        first = 1;
        fprintf(out, "function case%d {\n", c);
        for (r = 0; r < NREGS; r++) {
            if (!used[r] && pick(3) != 0)
                continue;
            if (r >= NGP) {
                slot[r].held = F64;
                slot[r].d = fcell[pick(NCELLS)];
            } else {
                int w = pick(5);
                slot[r].held = w <= 1 ? U64 : w == 2 ? I32 : w == 3 ? PTR_U : PTR_F;
                slot[r].u = rnd();
                slot[r].i = (int32_t)(uint32_t)rnd();
                slot[r].cell = pick(NCELLS);
            }
            fprintf(out, "%s%-4s v%d : %s\n", first ? "    regs  " : "          ", names[r], r,
                    slot[r].held == U64 ? "u64" : slot[r].held == I32 ? "i32"
                    : slot[r].held == F64 ? "f64" : slot[r].held == PTR_U ? "*u64" : "*f64");
            first = 0;
        }
        fprintf(out, "\n");
        {
            int pu = 0, pf = 0;

            changes[c][0] = 0;
            for (r = 0; r < NREGS; r++) {
                if (slot[r].held == NONE)
                    continue;
                pu |= slot[r].held == PTR_U;
                pf |= slot[r].held == PTR_F;
                strcat(changes[c], names[r]);
                strcat(changes[c], ", ");
            }
            /* r11 too: a circle between an xmm and a whole-number register
             * carries a value through it */
            strcat(changes[c], "r11, got");
            if (pu)
                strcat(changes[c], ", ucell");
            if (pf)
                strcat(changes[c], ", fcell");
        }
        for (r = 0; r < NREGS; r++) {
            switch (slot[r].held) {
            case U64: fprintf(out, "    mov %llu, v%d\n", (unsigned long long)slot[r].u, r); break;
            case I32: fprintf(out, "    mov %d, v%d\n", slot[r].i, r); break;
            case F64: fprintf(out, "    mov %.3f, v%d\n", slot[r].d, r); break;
            case PTR_U: fprintf(out, "    lea ucell[%d], v%d\n", slot[r].cell, r); break;
            case PTR_F: fprintf(out, "    lea fcell[%d], v%d\n", slot[r].cell, r); break;
            default: break;
            }
        }
        fprintf(out, "    call f%d(", c);
        for (i = 0; i < k->np; i++) {
            const char *t = k->ptype[i];
            int tries;
            char arg[64] = "";

            /* a source that fits this parameter, from a random register */
            for (tries = 0; tries < 40 && arg[0] == 0; tries++) {
                Slot *s;
                r = pick(NREGS);
                s = &slot[r];
                if (strcmp(t, "f64") == 0) {
                    if (s->held == F64) {
                        snprintf(arg, sizeof arg, "v%d", r); k->want[i] = bits_of(s->d);
                    } else if (s->held == U64) {
                        snprintf(arg, sizeof arg, "v%d as f64", r); k->want[i] = s->u;
                    } else if (s->held == PTR_F) {
                        snprintf(arg, sizeof arg, "v%d[0]", r); k->want[i] = bits_of(fcell[s->cell]);
                    } else if (s->held == PTR_U) {
                        snprintf(arg, sizeof arg, "v%d[0] as f64", r); k->want[i] = ucell[s->cell];
                    }
                } else {
                    int sg = strcmp(t, "i64") == 0;
                    if (s->held == U64) {
                        snprintf(arg, sizeof arg, "v%d%s", r, sg ? " as i64" : ""); k->want[i] = s->u;
                    } else if (s->held == I32 && sg) {
                        snprintf(arg, sizeof arg, "v%d", r); k->want[i] = (uint64_t)(int64_t)s->i;
                    } else if (s->held == F64) {
                        snprintf(arg, sizeof arg, "v%d as %s", r, t); k->want[i] = bits_of(s->d);
                    } else if (s->held == PTR_U) {
                        snprintf(arg, sizeof arg, "v%d[0]%s", r, sg ? " as i64" : ""); k->want[i] = ucell[s->cell];
                    } else if (s->held == PTR_F) {
                        snprintf(arg, sizeof arg, "v%d[0] as %s", r, t); k->want[i] = bits_of(fcell[s->cell]);
                    }
                }
            }
            if (arg[0] == 0 || pick(8) == 0) {          /* a constant */
                if (strcmp(t, "f64") == 0) {
                    double d = fcell[pick(NCELLS)];
                    snprintf(arg, sizeof arg, "%.3f", d); k->want[i] = bits_of(d);
                } else if (strcmp(t, "i64") == 0) {
                    int64_t v = (int64_t)rnd() >> pick(60);
                    snprintf(arg, sizeof arg, "%lld", (long long)v); k->want[i] = (uint64_t)v;
                } else {
                    uint64_t v = rnd() >> pick(60);
                    snprintf(arg, sizeof arg, "%llu", (unsigned long long)v); k->want[i] = v;
                }
            }
            fprintf(out, "%s%s", i ? ", " : "", arg);
        }
        fprintf(out, ")\n}\n\n");
    }

    fprintf(out, "function start {\n    regs  rbx t   : u64\n          r12 w   : u64\n"
                 "          r13 bad : i32\n\n    mov 0, bad\n");
    for (c = 1; c <= count; c++) {
        fprintf(out, "    call case%d()\n", c);
        for (i = 0; i < cases[c].np; i++)
            fprintf(out, "    mov got[%d], t\n    mov %llu, w\n    cmp w, t\n"
                         "    je {                           # the same: skip\n"
                         "        call print(\"case %d, parameter %d: got \", hex(t), \", want \", hex(w), \"\\n\")\n"
                         "        mov 1, bad\n    }\n",
                    i, (unsigned long long)cases[c].want[i], c, i);
    }
    fprintf(out, "    call exit(bad)\n}\n");
    fclose(out);
    {
        /* the declarations named CHANGESn before caseN's code worked them out */
        FILE *f = fopen(path, "w");
        const char *at = *text_at;

        if (f == NULL)
            return 1;
        while (*at) {
            if (strncmp(at, "CHANGES", 7) == 0) {
                char *end;
                long n = strtol(at + 7, &end, 10);
                fputs(changes[n], f);
                at = end;
            } else {
                fputc(*at++, f);
            }
        }
        fclose(f);
    }
    return 0;
}

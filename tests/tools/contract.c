/*
 * contract.c - check that functions keep their contracts when they run
 * (chapter 10).
 *
 *   contract DIR COUNT
 *
 * writes DIR/contractN.j10 for N = 1 ... COUNT.  Each program has a
 * function f with a random contract: random registers and variables in
 * its changes, maybe arguments and a result.  Its body stays inside the
 * contract the way a careful writer would: it changes listed registers
 * freely, and changes other registers only inside preserve blocks or
 * between a preserve and its restore.  It calls helpers, loops, and
 * returns early from inside preserve blocks.
 *
 * f stores register values in the variables it changes and in its
 * result, so what it gives back depends on what it reads.  It also keeps
 * values in a number on its stack, and through pointers (a second name,
 * q_REG, for each register it lists) into an array on its stack and a
 * buffer, and reads them back.
 *
 * start runs f twice.  Each time it first fills every register with a
 * value, different junk each time, and sets every variable.  After each
 * run it checks every register and variable f does not list: each must be
 * as it was.  After the second run, f's variables and result must be the
 * same as after the first: a function that wrongly read a register it
 * must keep would have read different junk.  A wrong one exits with its
 * own number.  The test build adds its own junk and checks rsp and the
 * kept registers around every call; it stops with 99 if one is broken.
 *
 * One program in five also reads a register f must keep and never wrote,
 * into what it gives back.  jp10 must refuse those (DIR/contractN.want
 * says "refuse").  A broken check that accepted one would be caught by
 * the second run, which reads different junk.
 *
 * Stage 8: four xmm registers, xmm1, xmm2, xmm8 and xmm14, are in the
 * contracts too, holding f64s.  f changes the listed ones with mov and
 * addsd, puts their bits into the variables it gives back, and changes
 * the others only inside preserve, one, two or a range of them at a time
 * (preserve xmm1-xmm2).  start fills them with junk too, tiny numbers
 * whose bits fit in 32 bits, and checks the kept ones after each run.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint64_t seed = 0xC0FFEE1234567ULL;

static unsigned rnd(unsigned n)
{
    seed ^= seed >> 12;
    seed ^= seed << 25;
    seed ^= seed >> 27;
    return (unsigned)((seed * 2685821657736338717ULL) >> 33) % n;
}

/* Every register but rsp, and four xmm registers (stage 8). */
#define NREGS 19
#define NWHOLE 15       /* the first 15 hold whole numbers */
static const char *const regs[NREGS] = {
    "rax", "rbx", "rcx", "rdx", "rsi", "rdi", "rbp",
    "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15",
    "xmm1", "xmm2", "xmm8", "xmm14"
};
enum { RAX, RBX, RCX, RDX, RSI, RDI, RBP, R8, R9, R10, R11, R12, R13, R14, R15,
       XMM1, XMM2, XMM8, XMM14 };

/* An xmm register, holding an f64. */
static int is_x(int r)
{
    return r >= NWHOLE;
}

/* A value for register r: a whole number, or a decimal. */
static const char *value_for(int r, unsigned v)
{
    static char buf[4][32];
    static int which = 0;
    char *b = buf[which++ % 4];

    snprintf(b, 32, is_x(r) ? "%u.5" : "%u", v);
    return b;
}

#define NVARS 4

/* The contract of f in one program. */
static int changes[NREGS];      /* f lists this register in changes */
static int var_changes[NVARS];  /* f lists this variable in changes */
static int nparams, param_reg[2];
static int has_result, result_reg;
static int helper_changes[2][NREGS];

static int is_param(int r)
{
    int i;

    for (i = 0; i < nparams; i++)
        if (param_reg[i] == r)
            return 1;
    return 0;
}

/* f's name for a register: t_rax ... */
static const char *name(int r)
{
    static char buf[8][16];
    static int which = 0;
    char *b = buf[which++ % 8];

    if (is_param(r))
        snprintf(b, 16, "p_%s", regs[r]);
    else if (has_result && r == result_reg)
        snprintf(b, 16, "result");
    else
        snprintf(b, 16, "t_%s", regs[r]);
    return b;
}

static FILE *out;

static void indent(int d)
{
    while (d-- > 0)
        fputs("    ", out);
}

/* A register f may change freely: listed, or the result. */
static int free_reg(int r)
{
    return changes[r] || (has_result && r == result_reg);
}

/* Write a fresh value into every register f may change freely, so that
 * whatever is read next has a value. */
static void refill(int d)
{
    int r;

    for (r = 0; r < NREGS; r++)
        if (free_reg(r)) {
            indent(d);
            fprintf(out, "mov %s, %s\n", value_for(r, rnd(1000)), name(r));
        }
}

static int pick_free(void)
{
    int tries;

    for (tries = 0; tries < 100; tries++) {
        int r = (int)rnd(NREGS);

        if (free_reg(r))
            return r;
    }
    return -1;
}

static int pick_kept(void)
{
    int tries;

    for (tries = 0; tries < 100; tries++) {
        int r = (int)rnd(NREGS);

        if (!free_reg(r) && !is_param(r))
            return r;
    }
    return -1;
}

/*
 * A random list of lines for f's body.  'in_pair' forbids leaving early
 * (a pair's restore must run before every way out).  Every free register
 * holds a value at the start of the list, and still does at its end.
 */
static void body(int d, int depth, int in_pair)
{
    int count = 1 + (int)rnd(4), i;

    for (i = 0; i < count; i++) {
        unsigned k = rnd(depth >= 2 ? 6 : 13);
        int a = pick_free(), b = pick_free(), v = (int)rnd(NVARS), r;

        switch (k) {
        case 0:
            if (a >= 0 && b >= 0 && is_x(a) == is_x(b)) {
                indent(d);
                fprintf(out, "%s %s, %s\n", is_x(a) ? "addsd" : "add", name(a), name(b));
            }
            break;
        case 1:
            /* What f gives back depends on its registers: an xmm
             * register's bits too. */
            if (var_changes[v] && a >= 0 && is_x(a)) {
                indent(d);
                fprintf(out, "mov %s as u64, v%d\n", name(a), v);
            } else if (var_changes[v] && a >= 0) {
                indent(d);
                fprintf(out, rnd(2) ? "mov %s, v%d\n" : "add %s, v%d\n", name(a), v);
            } else if (var_changes[v]) {
                indent(d);
                fprintf(out, "add 1, v%d\n", v);
            }
            break;
        case 2:
            /* memory to memory through r11, only if f may change r11 */
            if (changes[R11] && var_changes[v]) {
                indent(d);
                fprintf(out, "mov v%d, v%d\n", (v + 1) % NVARS, v);
                indent(d);      /* r11 was destroyed: give it a value again */
                fprintf(out, "mov %u, %s\n", rnd(1000), name(R11));
            }
            break;
        case 3: {
            /* a helper whose changes f lists too */
            int h = (int)rnd(2), ok = 1;

            for (r = 0; r < NREGS; r++)
                if (helper_changes[h][r] && !changes[r])
                    ok = 0;
            if (ok) {
                indent(d);
                fprintf(out, "call h%d()\n", h + 1);
                refill(d);
            }
            break;
        }
        case 4:
            /* change a kept register inside a preserve block */
            r = pick_kept();
            if (r >= 0) {
                indent(d);
                fprintf(out, "preserve %s {\n", regs[r]);
                indent(d + 1);
                fprintf(out, "mov %s, %s\n", value_for(r, rnd(1000)), name(r));
                if (!in_pair && rnd(3) == 0 && a >= 0 && !is_x(a)) {
                    indent(d + 1);
                    fprintf(out, "cmp %u, %s\n", rnd(1000), name(a));
                    indent(d + 1);
                    fprintf(out, "je { return }\n");
                }
                if (depth < 2)
                    body(d + 1, depth + 1, in_pair);
                indent(d);
                fprintf(out, "}\n");
            }
            break;
        case 5:
            /* change a kept register between a preserve and its restore;
             * never inside another pair, whose restore would then find
             * this copy as the latest one */
            r = pick_kept();
            if (r >= 0 && !in_pair) {
                int r2 = pick_kept(), bare = rnd(2);

                /* Sometimes two registers in one preserve, each in its own
                 * slot, put back by name or by a bare restore.  Two xmm
                 * registers next to each other are written as a range. */
                if (r2 == r || rnd(2))
                    r2 = -1;
                indent(d);
                if (r2 >= 0 && ((r == XMM1 && r2 == XMM2) || (r == XMM2 && r2 == XMM1)))
                    fprintf(out, "preserve xmm1-xmm2\n");
                else if (r2 >= 0)
                    fprintf(out, "preserve %s, %s\n", regs[r], regs[r2]);
                else
                    fprintf(out, "preserve %s\n", regs[r]);
                indent(d);
                fprintf(out, "mov %s, %s\n", value_for(r, rnd(1000)), name(r));
                if (r2 >= 0) {
                    indent(d);
                    fprintf(out, "mov %s, %s\n", value_for(r2, rnd(1000)), name(r2));
                }
                if (depth < 2)
                    body(d, depth + 1, 1);
                indent(d);
                if (bare)
                    fprintf(out, "restore\n");
                else if (r2 >= 0)
                    fprintf(out, "restore %s, %s\n", regs[r2], regs[r]);
                else
                    fprintf(out, "restore %s\n", regs[r]);
            }
            break;
        case 6:
            if (a >= 0) {
                indent(d);
                if (is_x(a))
                    fprintf(out, "ucomisd %u.5, %s\n", rnd(1000), name(a));
                else
                    fprintf(out, "cmp %u, %s\n", rnd(1000), name(a));
                indent(d);
                fprintf(out, is_x(a) ? "ja {\n" : "jg {\n");
                body(d + 1, depth + 1, in_pair);
                indent(d);
                if (rnd(2)) {
                    fprintf(out, is_x(a) ? "} else if %s > %u.5 {\n" : "} else if %s = %u {\n",
                            name(a), rnd(1000));
                    body(d + 1, depth + 1, in_pair);
                    indent(d);
                }
                fprintf(out, "} else {\n");
                body(d + 1, depth + 1, in_pair);
                indent(d);
                fprintf(out, "}\n");
            }
            break;
        case 12:
            /* a call in a test, which may be skipped: what it changes is
             * given a value again on both ways */
            if (a >= 0 && !is_x(a) && changes[RAX]) {
                indent(d);
                fprintf(out, "if %s > %u %s seven() %s 7 {\n", name(a), rnd(1000),
                        rnd(2) ? "&&" : "||", rnd(2) ? "=" : "<");
                refill(d + 1);
                body(d + 1, depth + 1, in_pair);
                indent(d);
                fprintf(out, "}\n");
                refill(d);
            }
            break;
        case 7:
            /* a counted loop */
            if (a >= 0 && !is_x(a)) {
                indent(d);
                fprintf(out, "mov %u, %s\n", 1 + rnd(4), name(a));
                indent(d);
                fprintf(out, "loop {\n");
                indent(d + 1);
                fprintf(out, "preserve %s {\n", regs[a]);
                body(d + 2, depth + 1, 1);
                indent(d + 1);
                fprintf(out, "}\n");
                /* A break out of a preserve block puts the register back. */
                r = pick_kept();
                if (r >= 0 && rnd(2)) {
                    indent(d + 1);
                    fprintf(out, "preserve %s {\n", regs[r]);
                    indent(d + 2);
                    fprintf(out, "mov %s, %s\n", value_for(r, rnd(1000)), name(r));
                    indent(d + 2);
                    fprintf(out, "cmp %u, %s\n", 1 + rnd(3), name(a));
                    indent(d + 2);
                    fprintf(out, "je break\n");
                    indent(d + 1);
                    fprintf(out, "}\n");
                }
                indent(d + 1);
                fprintf(out, "dec %s\n", name(a));
                indent(d);
                fprintf(out, "} jnz\n");
            }
            break;
        case 9:
            /* a number on the stack, written and read back */
            if (a >= 0 && b >= 0 && !is_x(a) && !is_x(b)) {
                indent(d);
                fprintf(out, "mov %s, s0\n", name(a));
                indent(d);
                fprintf(out, "add s0, %s\n", name(b));
            }
            break;
        case 10: {
            /* a pointer into the stack array or the buffer, in a register
             * f lists: write through it, read back, and give the register
             * its number name again */
            int p = -1, tries, k2 = (int)rnd(3);

            for (tries = 0; tries < 100 && p < 0; tries++) {
                r = (int)rnd(NWHOLE);
                if (changes[r])
                    p = r;
            }
            if (p < 0 || b < 0 || b == p || is_x(b))
                break;
            indent(d);
            fprintf(out, "lea %s, q_%s\n", rnd(2) ? "sarr" : "bz", regs[p]);
            if (rnd(2)) {
                indent(d);
                fprintf(out, "lea q_%s + 8, q_%s\n", regs[p], regs[p]);
            }
            indent(d);
            fprintf(out, "mov %s, q_%s[%d]\n", name(b), regs[p], k2);
            indent(d);
            fprintf(out, "add q_%s[%d], %s\n", regs[p], k2, name(b));
            indent(d);
            fprintf(out, "mov %u, %s\n", rnd(1000), name(p));
            break;
        }
        case 8:
            if (!in_pair && a >= 0 && !is_x(a)) {
                indent(d);
                fprintf(out, "cmp %u, %s\n", rnd(1000), name(a));
                indent(d);
                fprintf(out, "jl { return }\n");
            }
            break;
        default:
            if (a >= 0) {
                indent(d);
                fprintf(out, "mov %s, %s\n", value_for(a, rnd(1000)), name(a));
            }
            break;
        }
    }
}

static void program(int k, const char *dir)
{
    char path[512];
    int r, v, h, i;
    int bad_read = rnd(5) == 0;
    FILE *want;

    /* The contract. */
    memset(changes, 0, sizeof changes);
    for (r = 0; r < NREGS; r++)
        changes[r] = rnd(3) == 0;
    for (v = 0; v < NVARS; v++)
        var_changes[v] = rnd(2);
    nparams = (int)rnd(3);
    for (i = 0; i < nparams; i++) {
        do {
            param_reg[i] = (int)rnd(NWHOLE);
        } while (i == 1 && param_reg[1] == param_reg[0]);
    }
    has_result = rnd(2);
    do {
        result_reg = (int)rnd(NWHOLE);
    } while (has_result && is_param(result_reg));
    if (has_result)
        changes[result_reg] = 0;
    for (h = 0; h < 2; h++)
        for (r = 0; r < NREGS; r++)
            helper_changes[h][r] = rnd(5) == 0;

    snprintf(path, sizeof path, "%s/contract%d.j10", dir, k);
    out = fopen(path, "w");
    if (out == NULL) {
        fprintf(stderr, "contract: cannot write %s\n", path);
        exit(2);
    }

    fprintf(out, "program contract\n\ndata");
    for (v = 0; v < NVARS; v++)
        fprintf(out, "%s v%d : i64 = %d\n", v ? "       " : "   ", v, 100 + v);
    for (v = 0; v < NVARS; v++)
        fprintf(out, "        saved%d : i64 = 0\n", v);
    fprintf(out, "        saved_result : i64 = 0\n");
    fprintf(out, "\nbuffers bz : i64[4]\n");
    fprintf(out, "\nfunctions\n");
    fprintf(out, "    save()\n        changes r11");
    for (v = 0; v < NVARS; v++)
        fprintf(out, ", saved%d", v);
    fprintf(out, "\n        uses v0");
    for (v = 1; v < NVARS; v++)
        fprintf(out, ", v%d", v);
    fprintf(out, "\n\n");
    for (h = 0; h < 2; h++) {
        int first = 1;

        fprintf(out, "    h%d()\n", h + 1);
        for (r = 0; r < NREGS; r++)
            if (helper_changes[h][r]) {
                fprintf(out, "%s%s", first ? "        changes " : ", ", regs[r]);
                first = 0;
            }
        fprintf(out, "\n\n");
    }
    fprintf(out, "    seven()\n        returns rax i64\n\n");
    fprintf(out, "    f(");
    for (i = 0; i < nparams; i++)
        fprintf(out, "%s%s %s: i64", i ? ", " : "", regs[param_reg[i]], name(param_reg[i]));
    fprintf(out, ")\n");
    if (has_result)
        fprintf(out, "        returns %s result: i64\n", regs[result_reg]);
    {
        int first = 1;

        for (r = 0; r < NREGS; r++)
            if (changes[r]) {
                fprintf(out, "%s%s", first ? "        changes " : ", ", regs[r]);
                first = 0;
            }
        for (v = 0; v < NVARS; v++)
            if (var_changes[v]) {
                fprintf(out, "%sv%d", first ? "        changes " : ", ", v);
                first = 0;
            }
        fprintf(out, "%sbz\n", first ? "        changes " : ", ");
        first = 1;
        for (v = 0; v < NVARS; v++)
            if (!var_changes[v]) {
                fprintf(out, "%sv%d", first ? "        uses " : ", ", v);
                first = 0;
            }
        if (!first)
            fprintf(out, "\n");
    }
    fprintf(out, "\n    start()\n\ncode\n");

    fprintf(out, "function save {\n");
    for (v = 0; v < NVARS; v++)
        fprintf(out, "    mov v%d, saved%d\n", v, v);
    fprintf(out, "}\n\n");

    for (h = 0; h < 2; h++) {
        int first = 1;

        fprintf(out, "function h%d {\n", h + 1);
        for (r = 0; r < NREGS; r++)
            if (helper_changes[h][r]) {
                fprintf(out, "%s%s x_%s : %s\n", first ? "    regs  " : "          ",
                        regs[r], regs[r], is_x(r) ? "f64" : "i64");
                first = 0;
            }
        for (r = 0; r < NREGS; r++)
            if (helper_changes[h][r])
                fprintf(out, "    mov %s, x_%s\n", value_for(r, rnd(1000)), regs[r]);
        fprintf(out, "    return\n}\n\n");
    }

    fprintf(out, "function seven {\n    return 7\n}\n\n");

    /* f: a name for every register it has no other name for. */
    fprintf(out, "function f {\n");
    {
        int first = 1;

        for (r = 0; r < NREGS; r++) {
            if (is_param(r) || (has_result && r == result_reg))
                continue;
            fprintf(out, "%s%s %s : %s\n", first ? "    regs  " : "          ", regs[r],
                    name(r), is_x(r) ? "f64" : "i64");
            first = 0;
        }
        /* A pointer name for every whole register f lists, parameters too. */
        for (r = 0; r < NWHOLE; r++)
            if (changes[r]) {
                fprintf(out, "%s%s q_%s : *i64\n", first ? "    regs  " : "          ",
                        regs[r], regs[r]);
                first = 0;
            }
    }
    fprintf(out, "    stack s0   : i64\n          sarr : i64[4]\n");
    refill(1);
    body(1, 0, 0);
    if (bad_read) {
        /* Read a register f must keep and never wrote: its value is the
         * caller's junk. */
        int kr = pick_kept();

        for (v = 0; v < NVARS && !var_changes[v]; v++)
            ;
        if (kr >= 0 && v < NVARS && is_x(kr))
            fprintf(out, "    mov %s as u64, v%d\n", name(kr), v);
        else if (kr >= 0 && v < NVARS)
            fprintf(out, "    add %s, v%d\n", name(kr), v);
        else if (kr >= 0 && has_result && !is_x(kr))
            fprintf(out, "    add %s, result\n", name(kr));
        else
            bad_read = 0;
    }
    fprintf(out, "}\n\n");

    /* start: run f twice, with different junk in every register. */
    fprintf(out, "function start {\n");
    for (r = 0; r < NREGS; r++)
        fprintf(out, "%s%s k_%s : %s\n", r ? "          " : "    regs  ", regs[r], regs[r],
                is_x(r) ? "f64" : "i64");
    {
        long long junk[2][NREGS];
        int run;

        for (run = 0; run < 2; run++)
            for (r = 0; r < NREGS; r++)
                /* Within 32 bits with their sign, so that comparing them
                 * needs no scratch register: start names r11 too.  An xmm
                 * register's junk is a tiny decimal whose bits are such a
                 * number. */
                junk[run][r] = is_x(r) ? (long long)rnd(1u << 30) + 1
                                       : (long long)rnd(1u << 31) * (rnd(2) ? 1 : -1) + r;

        for (run = 0; run < 2; run++) {
            fprintf(out, "\n    # run %d\n", run + 1);
            for (r = 0; r < NREGS; r++) {
                if (is_x(r)) {
                    double dv;
                    unsigned long long bits = (unsigned long long)junk[run][r];

                    memcpy(&dv, &bits, 8);
                    fprintf(out, "    mov %.17e, k_%s\n", dv, regs[r]);
                } else {
                    fprintf(out, "    mov %lld, k_%s\n", junk[run][r], regs[r]);
                }
            }
            for (v = 0; v < NVARS; v++)
                fprintf(out, "    mov %d, v%d\n", 100 + v, v);
            if (has_result)
                fprintf(out, "    mov f(");
            else
                fprintf(out, "    call f(");
            for (i = 0; i < nparams; i++)
                fprintf(out, "%s%d", i ? ", " : "", 5 + i);
            if (has_result)
                fprintf(out, "), k_%s\n", regs[result_reg]);
            else
                fprintf(out, ")\n");

            /* Everything f keeps is as it was (the xmm registers last). */
            for (r = 0; r < NWHOLE; r++) {
                if (changes[r] || is_param(r) || (has_result && r == result_reg))
                    continue;
                fprintf(out, "    cmp %lld, k_%s\n    je { call exit(%d) }\n",
                        junk[run][r], regs[r], 1 + r);
            }
            for (v = 0; v < NVARS; v++) {
                if (var_changes[v])
                    continue;
                fprintf(out, "    cmp %d, v%d\n    je { call exit(%d) }\n", 100 + v, v, 20 + v);
            }

            if (run == 0) {
                /* Keep what the first run gave back. */
                if (has_result)
                    fprintf(out, "    mov k_%s, saved_result\n", regs[result_reg]);
                fprintf(out, "    call save()\n");
            } else {
                /* The second run, with other junk, gives back the same. */
                if (has_result)
                    fprintf(out, "    cmp saved_result, k_%s\n    je { call exit(30) }\n",
                            regs[result_reg]);
                for (v = 0; v < NVARS; v++)
                    if (var_changes[v])
                        fprintf(out, "    cmp saved%d, v%d\n    je { call exit(%d) }\n",
                                v, v, 31 + v);
            }

            /* The kept xmm registers: their bits, through k_rax, whose
             * own check is done. */
            for (r = NWHOLE; r < NREGS; r++) {
                if (changes[r])
                    continue;
                fprintf(out, "    mov k_%s as u64, k_rax\n    cmp %lld, k_rax\n"
                        "    je { call exit(%d) }\n", regs[r], junk[run][r], 40 + r);
            }
        }
    }
    fprintf(out, "    call exit(0)\n}\n");
    fclose(out);

    snprintf(path, sizeof path, "%s/contract%d.want", dir, k);
    want = fopen(path, "w");
    if (want == NULL)
        exit(2);
    fprintf(want, "%s\n", bad_read ? "refuse" : "accept");
    fclose(want);
}

int main(int argc, char **argv)
{
    int count, k;

    if (argc != 3) {
        fprintf(stderr, "usage: contract DIR COUNT\n");
        return 2;
    }
    count = atoi(argv[2]);
    for (k = 1; k <= count; k++)
        program(k, argv[1]);
    return 0;
}

/*
 * pathcheck.c - check jp10's register check in both directions
 * (chapter 10).  It shares no code with jp10.
 *
 *   pathcheck DIR COUNT
 *
 * writes DIR/pathN.j10 for N = 1 ... COUNT, and DIR/pathN.want holding
 * "accept" or "refuse".  Each program has one function, f, made of random
 * lines: moves, adds, compares, shifts, calls, memory to memory moves
 * through r11 and via, two names for one register, jumps on blocks, else,
 * loops, break, continue, return, preserve blocks and preserve/restore
 * pairs.
 *
 * The answer is worked out here, its own way: the function becomes a
 * graph of small steps, and every path through it is walked, going round
 * each loop up to four times.  A program must be refused when some path
 * reads a name whose register is empty, destroyed, or holding another
 * name, or reaches a jump with flags that some path destroyed or that
 * different paths set on different lines (chapter 4).  Otherwise it must
 * be accepted.
 *
 * Everything else about the programs is kept valid: f lists every
 * register and variable in its changes, so no contract can fail, and a
 * restore always follows its own preserve in the same block.
 */
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ------------------------------------------------------------------ */
/* Random numbers, from a fixed seed                                  */
/* ------------------------------------------------------------------ */

static uint64_t seed = 0x9E3779B97F4A7C15ULL;

static unsigned rnd(unsigned n)
{
    seed ^= seed >> 12;
    seed ^= seed << 25;
    seed ^= seed >> 27;
    return (unsigned)((seed * 2685821657736338717ULL) >> 33) % n;
}

/* ------------------------------------------------------------------ */
/* The registers and names of f                                       */
/* ------------------------------------------------------------------ */

/* Registers, numbered here, with their JP10 names. */
enum { RAX, RBX, RCX, RDX, RSI, RDI, R11, R12, NREGS };
static const char *const reg_text[NREGS] = {
    "rax", "rbx", "rcx", "rdx", "rsi", "rdi", "r11", "r12"
};

/* The names f uses: two parameters, and regs.  x and y share rbx. */
typedef struct {
    const char *name;
    int reg;
    int is_param;
} Name;

static const Name names[] = {
    { "p", RDI, 1 }, { "q", RSI, 1 },
    { "x", RBX, 0 }, { "y", RBX, 0 }, { "z", R12, 0 }, { "w", RCX, 0 },
    { "s", R11, 0 }, { "v", RAX, 0 }
};
#define NNAMES 8

/* The helper functions f can call, and the registers each changes. */
static const struct {
    const char *name;
    int changes[3];
    int n;
} helpers[] = {
    { "g1", { RBX, RCX }, 2 },
    { "g2", { R12 }, 1 },
    { "g3", { RAX, RDX, R11 }, 3 }
};
#define NHELPERS 3

/* ------------------------------------------------------------------ */
/* The program, as a tree                                             */
/* ------------------------------------------------------------------ */

typedef enum {
    K_MOVK,         /* mov 5, a           writes a */
    K_MOV,          /* mov a, b           reads a, writes b */
    K_ADD,          /* add a, b           reads a and b, writes b; sets flags */
    K_INC,          /* inc a              reads and writes a; sets flags */
    K_CMP,          /* cmp 5, a           reads a; sets flags */
    K_SHL,          /* shl 1, a           reads and writes a; destroys flags */
    K_MEM,          /* mov ma, mb         destroys r11 */
    K_VIA,          /* mov ma, mb via rdx destroys rdx */
    K_CALL,         /* call gN()          destroys its changes and the flags */
    K_GETPID,       /* call getpid()      destroys rax, rcx, r11 and the flags */
    K_JUMP,         /* J { A }  or  J { A } else { B } */
    K_LOOP,         /* [J] loop { A } [J] */
    K_BREAK,        /* [J] break */
    K_CONTINUE,     /* [J] continue */
    K_RETURN,       /* return */
    K_PBLOCK,       /* preserve REG { A } */
    K_PAIR          /* preserve REG / A / restore REG, all in one block */
} Kind;

typedef struct Node Node;

typedef struct {
    Node **items;
    int n;
} List;

struct Node {
    Kind kind;
    int a, b;           /* names, or a helper, or a register */
    int jump;           /* the jump before a block, or -1 */
    int bottom;         /* a loop's jump after its }, or -1 */
    int has_else;
    List body, other;
};

static const char *const jump_text[4] = { "je", "jne", "jl", "jg" };

static Node *new_node(Kind k)
{
    Node *n = calloc(1, sizeof *n);

    if (n == NULL)
        exit(2);
    n->kind = k;
    n->jump = -1;
    n->bottom = -1;
    return n;
}

static void add(List *l, Node *n)
{
    l->items = realloc(l->items, (size_t)(l->n + 1) * sizeof *l->items);
    if (l->items == NULL)
        exit(2);
    l->items[l->n++] = n;
}

/* A random list of lines.  'loops' says how many loops are around it. */
static void gen_list(List *l, int depth, int loops);

/* Turn every preserve/restore pair inside a list into a preserve block. */
static void no_pairs(List *l)
{
    int i;

    for (i = 0; i < l->n; i++) {
        if (l->items[i]->kind == K_PAIR)
            l->items[i]->kind = K_PBLOCK;
        no_pairs(&l->items[i]->body);
        no_pairs(&l->items[i]->other);
    }
}

static Node *gen_node(int depth, int loops)
{
    unsigned r = rnd(100);
    Node *n;

    if (depth >= 3)
        r = rnd(60);    /* no more blocks */

    if (r < 10) { n = new_node(K_MOVK); n->a = (int)rnd(NNAMES); return n; }
    if (r < 20) { n = new_node(K_MOV); n->a = (int)rnd(NNAMES); n->b = (int)rnd(NNAMES); return n; }
    if (r < 27) { n = new_node(K_ADD); n->a = (int)rnd(NNAMES); n->b = (int)rnd(NNAMES); return n; }
    if (r < 32) { n = new_node(K_INC); n->a = (int)rnd(NNAMES); return n; }
    if (r < 42) { n = new_node(K_CMP); n->a = (int)rnd(NNAMES); return n; }
    if (r < 45) { n = new_node(K_SHL); n->a = (int)rnd(NNAMES); return n; }
    if (r < 48) return new_node(K_MEM);
    if (r < 50) return new_node(K_VIA);
    if (r < 55) { n = new_node(K_CALL); n->a = (int)rnd(NHELPERS); return n; }
    if (r < 57) return new_node(K_GETPID);
    if (r < 60) {
        if (loops > 0 && rnd(4) != 0) {
            n = new_node(rnd(2) ? K_BREAK : K_CONTINUE);
            if (rnd(2))
                n->jump = (int)rnd(4);
            return n;
        }
        n = new_node(K_RETURN);
        return n;
    }
    if (r < 75) {
        n = new_node(K_JUMP);
        n->jump = (int)rnd(4);
        n->has_else = rnd(3) == 0;
        gen_list(&n->body, depth + 1, loops);
        if (n->has_else)
            gen_list(&n->other, depth + 1, loops);
        return n;
    }
    if (r < 87) {
        n = new_node(K_LOOP);
        if (rnd(3) == 0)
            n->jump = (int)rnd(4);
        if (rnd(2))
            n->bottom = (int)rnd(4);
        gen_list(&n->body, depth + 1, loops + 1);
        /* Most loops need a way out. */
        if (n->bottom < 0 && rnd(4) != 0) {
            Node *b = new_node(K_BREAK);

            b->jump = (int)rnd(4);
            add(&n->body, b);
        }
        return n;
    }
    if (r < 94) {
        n = new_node(K_PBLOCK);
        n->a = (int)rnd(NREGS);
        gen_list(&n->body, depth + 1, loops);
        return n;
    }
    n = new_node(K_PAIR);
    n->a = (int)rnd(NREGS);
    gen_list(&n->body, depth + 1, loops);
    /* No plain preserve anywhere inside a pair: its restore must find its
     * own copy on every path. */
    no_pairs(&n->body);
    return n;
}

static void gen_list(List *l, int depth, int loops)
{
    int count = 1 + (int)rnd(depth == 0 ? 6 : 3), i;

    for (i = 0; i < count; i++)
        add(l, gen_node(depth, loops));
}

/* ------------------------------------------------------------------ */
/* Writing the program                                                */
/* ------------------------------------------------------------------ */

static void indent(FILE *f, int d)
{
    while (d-- > 0)
        fputs("    ", f);
}

static void write_list(FILE *f, const List *l, int d);

static void write_node(FILE *f, const Node *n, int d)
{
    indent(f, d);
    switch (n->kind) {
    case K_MOVK:   fprintf(f, "mov %u, %s\n", rnd(9), names[n->a].name); break;
    case K_MOV:    fprintf(f, "mov %s, %s\n", names[n->a].name, names[n->b].name); break;
    case K_ADD:    fprintf(f, "add %s, %s\n", names[n->a].name, names[n->b].name); break;
    case K_INC:    fprintf(f, "inc %s\n", names[n->a].name); break;
    case K_CMP:    fprintf(f, "cmp %u, %s\n", rnd(9), names[n->a].name); break;
    case K_SHL:    fprintf(f, "shl 1, %s\n", names[n->a].name); break;
    case K_MEM:    fprintf(f, "mov ma, mb\n"); break;
    case K_VIA:    fprintf(f, "mov ma, mb via rdx\n"); break;
    case K_CALL:   fprintf(f, "call %s()\n", helpers[n->a].name); break;
    case K_GETPID: fprintf(f, "call getpid()\n"); break;
    case K_RETURN: fprintf(f, "return\n"); break;
    case K_BREAK:
    case K_CONTINUE:
        if (n->jump >= 0)
            fprintf(f, "%s ", jump_text[n->jump]);
        fprintf(f, "%s\n", n->kind == K_BREAK ? "break" : "continue");
        break;
    case K_JUMP:
        fprintf(f, "%s {\n", jump_text[n->jump]);
        write_list(f, &n->body, d + 1);
        indent(f, d);
        if (n->has_else) {
            fprintf(f, "} else {\n");
            write_list(f, &n->other, d + 1);
            indent(f, d);
        }
        fprintf(f, "}\n");
        break;
    case K_LOOP:
        if (n->jump >= 0)
            fprintf(f, "%s ", jump_text[n->jump]);
        fprintf(f, "loop {\n");
        write_list(f, &n->body, d + 1);
        indent(f, d);
        if (n->bottom >= 0)
            fprintf(f, "} %s\n", jump_text[n->bottom]);
        else
            fprintf(f, "}\n");
        break;
    case K_PBLOCK:
        fprintf(f, "preserve %s {\n", reg_text[n->a]);
        write_list(f, &n->body, d + 1);
        indent(f, d);
        fprintf(f, "}\n");
        break;
    case K_PAIR:
        fprintf(f, "preserve %s\n", reg_text[n->a]);
        write_list(f, &n->body, d);
        indent(f, d);
        fprintf(f, "restore %s\n", reg_text[n->a]);
        break;
    }
}

static void write_list(FILE *f, const List *l, int d)
{
    int i;

    for (i = 0; i < l->n; i++)
        write_node(f, l->items[i], d);
}

static void write_program(FILE *f, const List *body)
{
    int i, j;

    fprintf(f, "program pathcheck\n\n"
               "data    ma : i64 = 1\n"
               "        mb : i64 = 2\n\n"
               "functions\n");
    for (i = 0; i < NHELPERS; i++) {
        fprintf(f, "    %s()\n        changes", helpers[i].name);
        for (j = 0; j < helpers[i].n; j++)
            fprintf(f, "%s %s", j ? "," : "", reg_text[helpers[i].changes[j]]);
        fprintf(f, "\n\n");
    }
    fprintf(f, "    f(rdi p: i64, rsi q: i64)\n"
               "        changes rax, rbx, rcx, rdx, rsi, rdi, r11, r12, mb\n"
               "        uses ma\n\n"
               "    start()\n\n"
               "code\n");
    for (i = 0; i < NHELPERS; i++) {
        fprintf(f, "function %s {\n    regs", helpers[i].name);
        for (j = 0; j < helpers[i].n; j++)
            fprintf(f, "%s %s t%d : i64\n", j ? "         " : " ",
                    reg_text[helpers[i].changes[j]], j);
        for (j = 0; j < helpers[i].n; j++)
            fprintf(f, "    mov 1, t%d\n", j);
        fprintf(f, "}\n\n");
    }
    fprintf(f, "function f {\n"
               "    regs  rbx x : i64\n"
               "          rbx y : i64\n"
               "          r12 z : i64\n"
               "          rcx w : i64\n"
               "          r11 s : i64\n"
               "          rax v : i64\n\n");
    write_list(f, body, 1);
    fprintf(f, "}\n\n"
               "function start {\n"
               "    call f(1, 2)\n"
               "    call exit(0)\n"
               "}\n");
}

/* ------------------------------------------------------------------ */
/* The graph of steps                                                 */
/* ------------------------------------------------------------------ */

typedef enum {
    G_READ,         /* read a name: its register must hold it */
    G_WRITE,        /* a name is written */
    G_LOSE,         /* a register is destroyed */
    G_FLAGS_SET,    /* the flags are set by this step's line */
    G_FLAGS_LOSE,   /* the flags are destroyed */
    G_JUMP,         /* needs the flags; two ways on */
    G_GOTO,         /* one way on */
    G_SAVE_PAIR,    /* preserve REG: the copy for its restore */
    G_LOAD_PAIR,    /* restore REG */
    G_SAVE_BLOCK,   /* a preserve block begins: its own copy */
    G_LOAD_BLOCK,   /* the block's copy is put back */
    G_LOOP_ENTER,   /* a loop is entered from before it: no times round yet */
    G_LOOP_TOP,     /* the first line of a loop: counts the times round */
    G_END           /* a way out of f */
} GKind;

typedef struct {
    GKind kind;
    int arg;        /* a name, a register, a copy number or a loop number */
    int next;       /* the next step */
    int other;      /* G_JUMP: where it goes when taken */
    int setter;     /* G_FLAGS_SET: which line */
} GStep;

static GStep *steps;
static int nsteps, ncopies, nloops, nsetters;

static int new_step(GKind k, int arg)
{
    steps = realloc(steps, (size_t)(nsteps + 1) * sizeof *steps);
    if (steps == NULL)
        exit(2);
    steps[nsteps].kind = k;
    steps[nsteps].arg = arg;
    steps[nsteps].next = -1;
    steps[nsteps].other = -1;
    steps[nsteps].setter = 0;
    return nsteps++;
}

/*
 * Building the graph.  Each piece of code is built with a "tail": the
 * step whose next is still to be filled in, or -1 when the code always
 * leaves (break, continue, return).
 */
typedef struct {
    int top;        /* the loop's first step */
    int *breaks;    /* steps waiting to go to the loop's end */
    int nbreaks;
    int blocks;     /* preserve blocks open when the loop began */
} GLoop;

static GLoop gloops[16];
static int ngloops;
static int open_blocks[16];     /* copy numbers of open preserve blocks */
static int nopen;
static int ends[256];           /* steps waiting to go to the end of f */
static int nends;

/* Link the tail to a new step and make it the tail. */
static int chain(int tail, int step)
{
    if (tail >= 0)
        steps[tail].next = step;
    return step;
}

/* Put back preserve blocks from the innermost down to number 'down_to'. */
static int leave_blocks(int tail, int down_to)
{
    int i;

    for (i = nopen - 1; i >= down_to; i--)
        tail = chain(tail, new_step(G_LOAD_BLOCK, open_blocks[i]));
    return tail;
}

static int build_list(const List *l, int tail);

static int build_jump(int tail, int jump_kind_unused, int *taken)
{
    int j = chain(tail, new_step(G_JUMP, jump_kind_unused));

    *taken = j;
    return j;
}

static int build_node(const Node *n, int tail)
{
    int i, j, t;

    if (tail < 0)
        return -1;      /* the line cannot be reached */

    switch (n->kind) {
    case K_MOVK:
        return chain(tail, new_step(G_WRITE, n->a));
    case K_MOV:
        tail = chain(tail, new_step(G_READ, n->a));
        return chain(tail, new_step(G_WRITE, n->b));
    case K_ADD:
        tail = chain(tail, new_step(G_READ, n->a));
        tail = chain(tail, new_step(G_READ, n->b));
        tail = chain(tail, new_step(G_WRITE, n->b));
        t = chain(tail, new_step(G_FLAGS_SET, 0));
        steps[t].setter = ++nsetters;
        return t;
    case K_INC:
        tail = chain(tail, new_step(G_READ, n->a));
        tail = chain(tail, new_step(G_WRITE, n->a));
        t = chain(tail, new_step(G_FLAGS_SET, 0));
        steps[t].setter = ++nsetters;
        return t;
    case K_CMP:
        tail = chain(tail, new_step(G_READ, n->a));
        t = chain(tail, new_step(G_FLAGS_SET, 0));
        steps[t].setter = ++nsetters;
        return t;
    case K_SHL:
        tail = chain(tail, new_step(G_READ, n->a));
        tail = chain(tail, new_step(G_WRITE, n->a));
        return chain(tail, new_step(G_FLAGS_LOSE, 0));
    case K_MEM:
        return chain(tail, new_step(G_LOSE, R11));
    case K_VIA:
        return chain(tail, new_step(G_LOSE, RDX));
    case K_CALL:
        for (i = 0; i < helpers[n->a].n; i++)
            tail = chain(tail, new_step(G_LOSE, helpers[n->a].changes[i]));
        return chain(tail, new_step(G_FLAGS_LOSE, 0));
    case K_GETPID:
        tail = chain(tail, new_step(G_LOSE, RAX));
        tail = chain(tail, new_step(G_LOSE, RCX));
        tail = chain(tail, new_step(G_LOSE, R11));
        return chain(tail, new_step(G_FLAGS_LOSE, 0));
    case K_RETURN:
        tail = leave_blocks(tail, 0);
        ends[nends++] = tail;
        return -1;
    case K_BREAK:
    case K_CONTINUE: {
        GLoop *lp = &gloops[ngloops - 1];
        int fall = -1, edge;

        if (n->jump >= 0) {
            build_jump(tail, n->jump, &j);
            fall = j;       /* not taken: carries on */
            edge = new_step(G_GOTO, 0);
            steps[j].other = edge;
        } else {
            edge = tail;
        }
        edge = leave_blocks(edge, lp->blocks);
        if (n->kind == K_BREAK) {
            lp->breaks = realloc(lp->breaks, (size_t)(lp->nbreaks + 1) * sizeof(int));
            lp->breaks[lp->nbreaks++] = edge;
        } else {
            steps[edge].next = lp->top;
        }
        return fall;
    }
    case K_JUMP: {
        int body_end, other_end, join;

        build_jump(tail, n->jump, &j);
        body_end = build_list(&n->body, j);         /* not taken: the block */
        if (n->has_else) {
            int start = new_step(G_GOTO, 0);

            steps[j].other = start;                 /* taken: the else block */
            other_end = build_list(&n->other, start);
        } else {
            other_end = new_step(G_GOTO, 0);        /* taken: past the block */
            steps[j].other = other_end;
        }
        join = new_step(G_GOTO, 0);
        if (body_end >= 0)
            steps[body_end].next = join;
        if (other_end >= 0)
            steps[other_end].next = join;
        return (body_end >= 0 || other_end >= 0) ? join : -1;
    }
    case K_LOOP: {
        GLoop *lp;
        int top, body_end, out, skip = -1;

        if (n->jump >= 0) {
            build_jump(tail, n->jump, &j);
            skip = new_step(G_GOTO, 0);             /* taken: past the loop */
            steps[j].other = skip;
            tail = j;
        }
        if (nloops >= 16) {
            fprintf(stderr, "pathcheck: too many loops\n");
            exit(2);
        }
        tail = chain(tail, new_step(G_LOOP_ENTER, nloops));
        top = chain(tail, new_step(G_LOOP_TOP, nloops++));
        lp = &gloops[ngloops++];
        lp->top = top;
        lp->breaks = NULL;
        lp->nbreaks = 0;
        lp->blocks = nopen;
        body_end = build_list(&n->body, top);
        out = new_step(G_GOTO, 0);
        if (body_end >= 0) {
            if (n->bottom >= 0) {
                build_jump(body_end, n->bottom, &j);
                steps[j].other = top;               /* taken: round again */
                steps[j].next = out;
            } else {
                steps[body_end].next = top;
            }
        }
        for (i = 0; i < lp->nbreaks; i++)
            steps[lp->breaks[i]].next = out;
        if (skip >= 0)
            steps[skip].next = out;
        t = (lp->nbreaks > 0 || skip >= 0 || (body_end >= 0 && n->bottom >= 0)) ? out : -1;
        free(lp->breaks);
        ngloops--;
        return t;
    }
    case K_PBLOCK: {
        int copy = ncopies++, end;

        if (copy >= 16) {
            fprintf(stderr, "pathcheck: too many preserve blocks\n");
            exit(2);
        }

        tail = chain(tail, new_step(G_SAVE_BLOCK, copy));
        steps[tail].other = n->a;                   /* the register */
        open_blocks[nopen++] = copy;
        end = build_list(&n->body, tail);
        nopen--;
        if (end < 0)
            return -1;
        return chain(end, new_step(G_LOAD_BLOCK, copy));
    }
    case K_PAIR:
        tail = chain(tail, new_step(G_SAVE_PAIR, n->a));
        tail = build_list(&n->body, tail);
        if (tail < 0)
            return -1;
        return chain(tail, new_step(G_LOAD_PAIR, n->a));
    }
    return tail;
}

static int build_list(const List *l, int tail)
{
    int i;

    for (i = 0; i < l->n; i++)
        tail = build_node(l->items[i], tail);
    return tail;
}

/* ------------------------------------------------------------------ */
/* Walking every path                                                 */
/* ------------------------------------------------------------------ */

/* What a register holds on one path. */
enum { EMPTY = -1, LOST = -2 };     /* otherwise: the number of a name */

typedef struct {
    signed char reg[NREGS];
    signed char pair[NREGS];        /* copies made by preserve REG */
    signed char block[16][NREGS];   /* copies made by preserve blocks */
    signed char block_reg[16];
    int flags;                      /* the setter, or 0 for none */
    unsigned char rounds[16];       /* times round each loop */
} PathState;

/*
 * Paths that reach the same step with exactly the same state go on the
 * same way, so each (step, state) is walked once.  This keeps nested
 * loops and branches from taking forever, without leaving any path out.
 */
#define SEEN_SIZE (1 << 20)
static struct { int at; unsigned long long hash; PathState st; } *seen;
static unsigned char *seen_used;

static unsigned long long hash_state(int at, const PathState *st)
{
    const unsigned char *p = (const unsigned char *)st;
    unsigned long long h = 1469598103934665603ULL ^ (unsigned long long)at;
    size_t i;

    for (i = 0; i < sizeof *st; i++)
        h = (h ^ p[i]) * 1099511628211ULL;
    return h;
}

/* 1 if this (step, state) was walked before; otherwise remember it. */
static int seen_before(int at, const PathState *st)
{
    unsigned long long h = hash_state(at, st);
    size_t i = (size_t)(h & (SEEN_SIZE - 1));

    while (seen_used[i]) {
        if (seen[i].at == at && seen[i].hash == h && memcmp(&seen[i].st, st, sizeof *st) == 0)
            return 1;
        i = (i + 1) & (SEEN_SIZE - 1);
    }
    seen_used[i] = 1;
    seen[i].at = at;
    seen[i].hash = h;
    seen[i].st = *st;
    return 0;
}

#define ROUNDS 4

static int bad;                     /* some path read or jumped wrongly */
static long walked;
static int jump_setter[4096];       /* the flags each jump found: a setter,
                                       0 when not yet reached, -1 for "two
                                       different" or "none" */

static void walk(int at, PathState st)
{
    while (at >= 0 && !bad) {
        GStep *s = &steps[at];

        if (seen_before(at, &st))
            return;
        if (++walked > 4000000) {
            fprintf(stderr, "pathcheck: too many paths\n");
            exit(2);
        }
        switch (s->kind) {
        case G_READ:
            if (st.reg[names[s->arg].reg] != s->arg) {
                bad = 1;
                return;
            }
            break;
        case G_WRITE:
            st.reg[names[s->arg].reg] = (signed char)s->arg;
            break;
        case G_LOSE:
            st.reg[s->arg] = LOST;
            break;
        case G_FLAGS_SET:
            st.flags = s->setter;
            break;
        case G_FLAGS_LOSE:
            st.flags = 0;
            break;
        case G_JUMP: {
            /* Every path to a jump must bring flags set by the same line. */
            int *seen = &jump_setter[at];

            if (st.flags == 0 || (*seen != 0 && *seen != st.flags)) {
                bad = 1;
                return;
            }
            *seen = st.flags;
            walk(s->other, st);     /* taken */
            break;                  /* not taken: carry on with next */
        }
        case G_GOTO:
            break;
        case G_SAVE_PAIR:
            st.pair[s->arg] = st.reg[s->arg];
            break;
        case G_LOAD_PAIR:
            st.reg[s->arg] = st.pair[s->arg];
            break;
        case G_SAVE_BLOCK:
            st.block_reg[s->arg] = (signed char)s->other;
            st.block[s->arg][s->other] = st.reg[s->other];
            break;
        case G_LOAD_BLOCK:
            st.reg[st.block_reg[s->arg]] = st.block[s->arg][st.block_reg[s->arg]];
            break;
        case G_LOOP_ENTER:
            st.rounds[s->arg] = 0;
            break;
        case G_LOOP_TOP:
            if (st.rounds[s->arg] >= ROUNDS)
                return;
            st.rounds[s->arg]++;
            break;
        case G_END:
            return;
        }
        at = s->next;
    }
}

int main(int argc, char **argv)
{
    int count, k, i;
    int refuse = 0;

    if (argc != 3) {
        fprintf(stderr, "usage: pathcheck DIR COUNT\n");
        return 2;
    }
    count = atoi(argv[2]);

    for (k = 1; k <= count; k++) {
        List body = { NULL, 0 };
        PathState st;
        char path[512];
        FILE *f;
        int start, tail, end;

        /* Most of the time every name starts with a value, so that more
         * programs get far enough to fail late, or not at all. */
        if (rnd(5) != 0) {
            static const int first[] = { 2, 4, 5, 6, 7 };   /* x z w s v */

            for (i = 0; i < 5; i++) {
                Node *n = new_node(K_MOVK);

                n->a = first[i];
                add(&body, n);
            }
            if (rnd(4) != 0) {
                Node *n = new_node(K_CMP);

                n->a = 0;
                add(&body, n);
            }
        }
        gen_list(&body, 0, 0);

        /* The graph. */
        nsteps = ncopies = nloops = nsetters = nends = nopen = ngloops = 0;
        steps = NULL;
        start = new_step(G_GOTO, 0);
        tail = build_list(&body, start);
        end = new_step(G_END, 0);
        if (tail >= 0)
            steps[tail].next = end;
        for (i = 0; i < nends; i++)
            steps[ends[i]].next = end;

        /* Walk it. */
        memset(&st, 0, sizeof st);
        for (i = 0; i < NREGS; i++)
            st.reg[i] = EMPTY;
        st.reg[RDI] = 0;        /* p */
        st.reg[RSI] = 1;        /* q */
        st.flags = 0;
        bad = 0;
        walked = 0;
        memset(jump_setter, 0, sizeof jump_setter);
        if (seen == NULL) {
            seen = malloc((size_t)SEEN_SIZE * sizeof *seen);
            seen_used = malloc(SEEN_SIZE);
            if (seen == NULL || seen_used == NULL)
                return 2;
        }
        memset(seen_used, 0, SEEN_SIZE);
        if (nsteps > 4000) {
            fprintf(stderr, "pathcheck: program %d is too big\n", k);
            return 2;
        }
        walk(start, st);
        refuse += bad;

        snprintf(path, sizeof path, "%s/path%d.j10", argv[1], k);
        f = fopen(path, "w");
        if (f == NULL) {
            fprintf(stderr, "pathcheck: cannot write %s\n", path);
            return 2;
        }
        write_program(f, &body);
        fclose(f);
        snprintf(path, sizeof path, "%s/path%d.want", argv[1], k);
        f = fopen(path, "w");
        fprintf(f, "%s\n", bad ? "refuse" : "accept");
        fclose(f);
        free(steps);
    }
    printf("%d %d\n", count - refuse, refuse);
    return 0;
}

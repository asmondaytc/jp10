/*
 * pathcheck.c - check jp10's register check in both directions
 * (chapter 10).  It shares no code with jp10.
 *
 *   pathcheck DIR COUNT
 *
 * writes DIR/pathN.j10 for N = 1 ... COUNT, and DIR/pathN.want holding
 * "accept" or "refuse".  Each program has one function, f, made of random
 * lines: moves, adds, compares, inc, shifts, calls (some keeping their
 * result), memory to memory moves through r11 and via, fit with je or
 * jne, two names for one register, jumps on blocks, else, if with && and
 * || and calls in the tests, loops with and without names, break, continue, return, preserve
 * blocks and preserve/restore pairs, of one or more registers or of every
 * named register, with restore by name, bare, or with except.  Stage 4
 * adds pointers made with lea, items of an odd size (3 bytes) reached
 * with a variable index, an array of i64, a number on the stack (read,
 * written, its address taken into a pointer or a reads pointer), and
 * asm blocks that read, return and change registers.  Stage 8 adds
 * decimals: d, e and k, f64s in xmm1, xmm2 and xmm15, with mov, addsd,
 * cvtsi2sd, addsd into memory (through xmm15, the scratch register for
 * decimals), mov between decimals in memory (through r11), ucomisd with
 * ja, jae, jp and jnp, je and jne only where every path came past a jp
 * that was not taken, fit from a decimal, and a function that changes
 * xmm2; and h, an f32 in xmm3, with addss, subss and mulss, cvtsi2ss,
 * cvtsd2ss and cvtss2sd to and from the f64s, ucomiss, and fit from it.
 *
 * The answer is worked out here, its own way: the function becomes a
 * graph of small steps, and every path through it is walked, going round
 * each loop up to four times.  A program must be refused when some path
 *
 *   - reads a name whose register is empty, destroyed, or holding another
 *     name,
 *   - reaches a jump whose flags it cannot use: none, ones different paths
 *     set on different lines, or ones of the wrong kind (after fit only je
 *     and jne; after an unsigned compare or inc, no jl or jg), or
 *
 * or when, at some restore, every path reaching it would throw away a
 * call's result that was stored in the same register after the copy was
 * made, and that nothing has read (chapter 5).
 *
 * Otherwise it must be accepted.  Everything else about the programs is
 * kept valid: f lists every register and variable in its changes, types
 * always fit, and each restore follows its own preserve in the same block.
 *
 *   pathcheck --regs DIR COUNT
 *
 * (stage 6) writes COUNT programs it accepts, and for each DIR/pathN.regs:
 * for every line of f that starts a statement, what every path brings to
 * it, in its own words, for jp10 regs to be compared with:
 *
 *   LINE never              no path reaches it
 *   LINE NAME good          every path brings NAME's value in its register
 *   LINE NAME not           some path does not
 *   LINE flags none         some path brings no flags, or two paths bring
 *                           flags set by different lines
 *   LINE flags SET MASK     every path brings the flags line SET made; MASK
 *                           is the jumps they suit, as bits: je jne jl jg
 */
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

/* STK is not a register: it is the note of the stack name st. */
enum { RAX, RBX, RCX, RDX, RSI, RDI, R11, R12, R13, XM1, XM2, XM15, XM3, STK, NREGS };
static const char *const reg_text[NREGS] = {
    "rax", "rbx", "rcx", "rdx", "rsi", "rdi", "r11", "r12", "r13", "xmm1", "xmm2", "xmm15",
    "xmm3", "st"
};

typedef struct {
    const char *name;
    int reg;
} Name;

/* x and y share rbx.  All are i64 except c, a u8 for fit. */
static const Name names[] = {
    { "p", RDI }, { "q", RSI }, { "x", RBX }, { "y", RBX }, { "z", R12 },
    { "w", RCX }, { "s", R11 }, { "v", RAX }, { "c", R13 },
    { "pt", RDX }, { "sp", RDX }, { "sr", RDX }, { "st", STK },
    { "d", XM1 }, { "e", XM2 }, { "k", XM15 }, { "h", XM3 }
};
#define NNAMES 9        /* the names lines pick at random */
#define NWIDE 8         /* names 0 ... 7 are i64 */
#define C 8             /* the u8 */
#define S 6             /* the name in r11 */
#define Z 4             /* the index, in r12 */
#define PT 9            /* *Odd, in rdx */
#define SP 10           /* *i64, in rdx */
#define SR 11           /* reads *i64, in rdx */
#define ST 12           /* i64 on the stack */
#define D 13            /* the decimals: d, e and k (stage 8) */
#define E 14
#define K 15
#define H 16            /* the f32, in xmm3 */

/* The registers named in f: what a bare preserve saves. */
static const int named_regs[] = { RDI, RSI, RBX, R12, RCX, R11, RAX, R13, RDX, XM1, XM2, XM15,
                                  XM3 };
#define NNAMED 13

/* The functions f can call, and the registers each changes. */
static const struct {
    const char *name;
    int changes[3];
    int n;
    int has_result;     /* returns rax */
} helpers[] = {
    { "g1", { RBX, RCX }, 2, 0 },
    { "g2", { R12 }, 1, 0 },
    { "g3", { RAX, RDX, R11 }, 3, 0 },
    { "g4", { RCX }, 1, 1 },
    { "g5", { XM2 }, 1, 0 },
    { "getpid", { RCX, R11 }, 2, 1 }
};
#define NHELPERS 6
#define G4 3
#define GETPID 5

/* ------------------------------------------------------------------ */
/* The program, as a tree                                             */
/* ------------------------------------------------------------------ */

typedef enum {
    K_MOVK,         /* mov 5, a */
    K_MOV,          /* mov a, b */
    K_ADD,          /* add a, b */
    K_INC,          /* inc a */
    K_CMP,          /* cmp 5, a */
    K_SHL,          /* shl 1, a */
    K_MEM,          /* mov ma, mb */
    K_VIA,          /* mov ma, mb via rdx */
    K_CALL,         /* call g() */
    K_KEEP,         /* mov g(), b: keeps the result */
    K_FIT,          /* fit mbig, c, then je or jne { A } [else { B }] */
    K_JUMP,         /* J { A } [else { B }] */
    K_IF,           /* if TESTS { A } [else { B }] */
    K_LOOP,         /* [J] loop [name] { A } [J] */
    K_BREAK,        /* [J] break [name] */
    K_CONTINUE,     /* [J] continue [name] */
    K_RETURN,       /* return */
    K_PBLOCK,       /* preserve LIST { A } */
    K_PAIR,         /* preserve LIST / A / restore ..., in one block */
    K_LEA_ARR,      /* lea odds, pt */
    K_PTR_READ,     /* mov pt[z].b, c: an odd size, so r11 and the flags go */
    K_ARR_WRITE,    /* mov c, odds[z].a */
    K_NUMS,         /* mov a, nums[z]: 8 bytes, nothing destroyed */
    K_STK_W,        /* mov a, st */
    K_STK_R,        /* mov st, b */
    K_LEA_STK,      /* lea st, sp: st counts as written */
    K_LEA_STKR,     /* lea st, sr: st must have a value */
    K_SR_READ,      /* mov sr[0], b */
    K_ASM,          /* asm reads R... returns N changes R... { nop } */
    K_DIV,          /* idiv 3, a -> b [, d]: rax, rdx and r11 go, so do the flags */
    K_DMOVK,        /* mov 1.5, d (stage 8) */
    K_DMOV,         /* mov d, e */
    K_DADD,         /* addsd d, e: the flags stay */
    K_DMEM,         /* addsd d, md: through xmm15 */
    K_DMM,          /* mov md, me: through r11 */
    K_CVT,          /* cvtsi2sd x, d */
    K_UCOMI,        /* ucomisd d, e, or ucomisd 1.5, e */
    K_SADD,         /* addss h, h, or addss 1.5, h: the flags stay */
    K_SCVT,         /* cvtsd2ss d, h, or cvtss2sd h, e */
    K_SCVTI,        /* cvtsi2ss x, h */
    K_SUCOMI        /* ucomiss h, h, or ucomiss 1.5, h */
} Kind;

typedef struct Node Node;

typedef struct {
    Node **items;
    int n;
} List;

/* One test of an if: a REL b, each a name, or a constant when -1. */
typedef struct {
    int a, b, rel, ka, kb;
    int call, right;        /* a helper called on one side, or 0; is it the right one? */
} Test;

struct Node {
    Kind kind;
    int a, b;               /* names; or a helper and a name */
    int k;                  /* a constant */
    int jump;               /* the jump before a block, or -1 */
    int bottom;             /* a loop's jump after its }, or -1 */
    int has_else;
    List body, other;
    int name;               /* a loop's name number, or 0 */
    Node *target;           /* break, continue: the loop */
    int write_name;         /* break, continue: write the loop's name */
    int mask;               /* preserve: the registers, as bits */
    int all;                /* preserve with no list */
    int restore_kind;       /* pair: 0 by name, 1 bare, 2 except */
    int restore_mask;       /* pair: what the restore puts back */
    Test tests[4];          /* if */
    int ntests;
    int joint;              /* if: 0 &&, 1 || */
    int group;              /* if: tests from here on are in ( ) with the other joint */
    int reads, changes;     /* asm: registers, as bits */
    int returns;            /* asm: a name, or -1 */
    int id;                 /* its number, for --regs */
    long offset;            /* where it starts in the file, for --regs */
};

/* --regs: every node, by number. */
static Node **all_nodes;
static int nall_nodes;

static const char *const jump_text[8] = { "je", "jne", "jl", "jg", "ja", "jae", "jp", "jnp" };

/* A jump: mostly the four of the whole numbers, sometimes the four that
 * suit a decimal compare. */
static int some_jump(void)
{
    return rnd(3) == 0 ? 4 + (int)rnd(4) : (int)rnd(4);
}

static int some_decimal(void)
{
    return D + (int)rnd(3);
}
static const char *const rel_text[6] = { "=", "!=", "<", "<=", ">", ">=" };

static Node *new_node(Kind k)
{
    Node *n = calloc(1, sizeof *n);

    if (n == NULL)
        exit(2);
    n->kind = k;
    n->jump = -1;
    n->bottom = -1;
    n->id = nall_nodes;
    all_nodes = realloc(all_nodes, (size_t)(nall_nodes + 1) * sizeof *all_nodes);
    if (all_nodes == NULL)
        exit(2);
    all_nodes[nall_nodes++] = n;
    return n;
}

static void add(List *l, Node *n)
{
    l->items = realloc(l->items, (size_t)(l->n + 1) * sizeof *l->items);
    if (l->items == NULL)
        exit(2);
    l->items[l->n++] = n;
}

/* The loops around the line being made, innermost last. */
static Node *loop_stack[16];
static int nloop_stack;
static int loop_names;

static void gen_list(List *l, int depth);

/* Turn every preserve/restore pair inside a list into a preserve block:
 * an enclosing pair's restore must find its own copy on every path. */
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

/* One to three of f's named registers, as bits. */
static int some_registers(void)
{
    int mask = 0, n = 1 + (int)rnd(3), i;

    for (i = 0; i < n; i++)
        mask |= 1 << named_regs[rnd(NNAMED)];
    return mask;
}

static int all_named(void)
{
    int mask = 0, i;

    for (i = 0; i < NNAMED; i++)
        mask |= 1 << named_regs[i];
    return mask;
}

static int wide(void)
{
    return (int)rnd(NWIDE);
}

/* The lines of stage 4: pointers, arrays, the stack name, asm. */
static Node *gen_data_node(void)
{
    static const Kind kinds[] = {
        K_LEA_ARR, K_PTR_READ, K_ARR_WRITE, K_NUMS, K_STK_W, K_STK_R, K_LEA_STK,
        K_LEA_STKR, K_SR_READ, K_ASM, K_DIV, K_DIV
    };
    Node *n = new_node(kinds[rnd(sizeof kinds / sizeof kinds[0])]);

    n->a = wide();
    n->b = wide();
    if (n->kind == K_DIV) {
        /* the number divided is not in r11, the scratch register for 3;
         * a remainder goes to a register other than the quotient's */
        while (n->a == S)
            n->a = wide();
        n->k = -1;
        if (rnd(2)) {
            do {
                n->k = wide();
            } while (names[n->k].reg == names[n->b].reg);
        }
    }
    if (n->kind == K_ASM) {
        static const int returnable[] = { Z, 5, 7 };    /* z, w, v: one name each */
        int i;

        n->returns = rnd(2) ? returnable[rnd(3)] : -1;
        for (i = 0; i < 2; i++)
            if (rnd(2))
                n->reads |= 1 << named_regs[rnd(NNAMED)];
        for (i = 0; i < 2; i++)
            if (rnd(2))
                n->changes |= 1 << named_regs[rnd(NNAMED)];
        if (n->returns >= 0)
            n->changes &= ~(1 << names[n->returns].reg);
    }
    return n;
}

/* The lines of stage 8: decimals. */
static Node *gen_decimal_node(void)
{
    static const Kind kinds[] = {
        K_DMOVK, K_DMOV, K_DADD, K_DADD, K_DMEM, K_DMM, K_CVT, K_UCOMI, K_UCOMI, K_UCOMI,
        K_DMOVK, K_SADD, K_SCVT, K_SCVT, K_SCVTI, K_SUCOMI
    };
    Node *n = new_node(kinds[rnd(sizeof kinds / sizeof kinds[0])]);

    n->a = some_decimal();
    n->b = some_decimal();
    n->k = (int)rnd(3);                 /* addsd, subsd or mulsd; or a constant */
    if (n->kind == K_DMEM)
        n->a = D + (int)rnd(2);         /* not k: the line needs xmm15 */
    if (n->kind == K_CVT || n->kind == K_SCVTI)
        n->a = wide();
    if (n->kind == K_DMOVK && rnd(4) == 0)
        n->a = H;                       /* the f32 */
    if (n->kind == K_SCVT)
        n->k = (int)rnd(2);             /* to the f32, or from it */
    return n;
}

static Node *gen_if(int depth);

static Node *gen_node(int depth)
{
    unsigned r = rnd(100);
    Node *n;

    if (rnd(100) < 18)
        return gen_data_node();
    if (rnd(100) < 14)
        return gen_decimal_node();

    if (depth >= 3)
        r = rnd(55);    /* no more blocks */

    if (r < 8) { n = new_node(K_MOVK); n->a = (int)rnd(NNAMES); n->k = (int)rnd(9); return n; }
    if (r < 16) {
        n = new_node(K_MOV);
        n->a = (int)rnd(NNAMES);
        n->b = n->a == C ? (rnd(2) ? C : wide()) : wide();  /* only c goes into c */
        return n;
    }
    if (r < 22) {
        n = new_node(K_ADD);
        n->a = (int)rnd(NNAMES);
        n->b = n->a == C ? (rnd(3) == 0 ? C : wide()) : wide();
        if (n->a == C && n->b == S)
            n->b = 2;       /* add c, s would need r11 while s is in it */
        return n;
    }
    if (r < 26) { n = new_node(K_INC); n->a = (int)rnd(NNAMES); return n; }
    if (r < 34) { n = new_node(K_CMP); n->a = (int)rnd(NNAMES); n->k = (int)rnd(9); return n; }
    if (r < 36) { n = new_node(K_SHL); n->a = (int)rnd(NNAMES); return n; }
    if (r < 38) return new_node(K_MEM);
    if (r < 40) return new_node(K_VIA);
    if (r < 44) { n = new_node(K_CALL); n->a = (int)rnd(NHELPERS); return n; }
    if (r < 48) {
        n = new_node(K_KEEP);
        n->a = rnd(2) ? G4 : GETPID;
        n->b = wide();
        return n;
    }
    if (r < 52) {
        if (nloop_stack > 0 && rnd(4) != 0) {
            n = new_node(rnd(2) ? K_BREAK : K_CONTINUE);
            if (rnd(2))
                n->jump = some_jump();
            /* The innermost loop, or a named one further out. */
            n->target = loop_stack[nloop_stack - 1];
            if (rnd(3) == 0) {
                Node *t = loop_stack[rnd((unsigned)nloop_stack)];

                if (t->name != 0)
                    n->target = t;
            }
            n->write_name = n->target->name != 0
                            && (n->target != loop_stack[nloop_stack - 1] || rnd(2));
            return n;
        }
        return new_node(K_RETURN);
    }
    if (r < 55) {
        n = new_node(K_FIT);
        n->jump = (int)rnd(2);      /* je or jne */
        n->a = rnd(3) == 0 ? (rnd(3) == 0 ? H : D) : -1;  /* fit d or h, or fit mbig, c */
        n->has_else = rnd(3) == 0;
        gen_list(&n->body, depth + 1);
        if (n->has_else)
            gen_list(&n->other, depth + 1);
        return n;
    }
    if (r < 66) {
        n = new_node(K_JUMP);
        n->jump = some_jump();
        n->has_else = rnd(3) == 0;
        gen_list(&n->body, depth + 1);
        if (n->has_else)
            gen_list(&n->other, depth + 1);
        return n;
    }
    if (r < 72)
        return gen_if(depth);
    if (r < 84) {
        n = new_node(K_LOOP);
        if (rnd(3) == 0)
            n->jump = some_jump();
        if (rnd(2))
            n->bottom = some_jump();
        if (rnd(2))
            n->name = ++loop_names;
        loop_stack[nloop_stack++] = n;
        gen_list(&n->body, depth + 1);
        nloop_stack--;
        /* Most loops need a way out. */
        if (n->bottom < 0 && rnd(4) != 0) {
            Node *b = new_node(K_BREAK);

            b->jump = some_jump();
            b->target = n;
            add(&n->body, b);
        }
        return n;
    }
    if (r < 92) {
        n = new_node(K_PBLOCK);
        n->all = rnd(5) == 0;
        n->mask = n->all ? all_named() : some_registers();
        gen_list(&n->body, depth + 1);
        return n;
    }
    n = new_node(K_PAIR);
    n->all = rnd(5) == 0;
    n->mask = n->all ? all_named() : some_registers();
    n->restore_kind = (int)rnd(3);
    n->restore_mask = n->mask;
    if (n->restore_kind == 2) {
        /* except: leave out one register the preserve saved, if it saved
         * more than one. */
        int r2, saved = 0;

        for (r2 = 0; r2 < NREGS; r2++)
            if (n->mask & (1 << r2))
                saved++;
        if (saved < 2) {
            n->restore_kind = 0;
        } else {
            do {
                r2 = (int)rnd(NREGS);
            } while (!(n->mask & (1 << r2)));
            n->restore_mask = n->mask & ~(1 << r2);
        }
    }
    gen_list(&n->body, depth + 1);
    no_pairs(&n->body);
    return n;
}

static Node *gen_if(int depth)
{
    int i;
    Node *n;

    n = new_node(K_IF);
    n->ntests = 2 + (int)rnd(3);
    n->joint = (int)rnd(2);
    n->group = n->ntests >= 3 && rnd(2) ? n->ntests - 2 : n->ntests;
    for (i = 0; i < n->ntests; i++) {
        Test *t = &n->tests[i];

        t->rel = (int)rnd(6);
        t->a = wide();
        t->b = rnd(3) == 0 ? -1 : wide();
        t->kb = (int)rnd(9);
        if (rnd(4) == 0 && t->b >= 0) {     /* a constant on the left */
            t->ka = (int)rnd(9);
            t->a = -1;
        }
        t->call = rnd(4) != 0 ? 0 : rnd(3) == 0 ? GETPID : G4;     /* on one side */
        t->right = t->call && rnd(2);
        if (t->call == GETPID && t->right)
            t->a = -1;              /* an i32, with a constant: no r11 */
        else if (t->call == GETPID)
            t->b = -1;
    }
    n->has_else = (int)rnd(2);
    gen_list(&n->body, depth + 1);
    if (n->has_else && depth < 3 && rnd(3) == 0)        /* another if alone */
        add(&n->other, gen_if(depth + 1));
    else if (n->has_else)
        gen_list(&n->other, depth + 1);
    return n;
}

static void gen_list(List *l, int depth)
{
    int count = 1 + (int)rnd(depth == 0 ? 6 : 3), i;

    for (i = 0; i < count; i++)
        add(l, gen_node(depth));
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

static void write_regs(FILE *f, int mask)
{
    int r, first = 1;

    for (r = 0; r < NREGS; r++)
        if (mask & (1 << r)) {
            fprintf(f, "%s%s", first ? " " : ", ", reg_text[r]);
            first = 0;
        }
}

static void write_operand(FILE *f, int name, int k)
{
    if (name < 0)
        fprintf(f, "%d", k);
    else
        fprintf(f, "%s", names[name].name);
}

/* The blocks of a jump, fit or if: { A } [else { B }].  An if that is all there
 * is in B is an else if every other time, which is the same. */
static int no_indent;           /* the next node goes on in this line */

static void write_node(FILE *f, Node *n, int d);

static void write_blocks(FILE *f, const Node *n, int d)
{
    write_list(f, &n->body, d + 1);
    indent(f, d);
    if (n->has_else && n->other.n == 1 && n->other.items[0]->kind == K_IF) {
        static int turn;

        if (turn++ % 2 == 0) {
            fprintf(f, "} else ");
            no_indent = 1;
            write_node(f, n->other.items[0], d);        /* its } closes both */
            return;
        }
    }
    if (n->has_else) {
        fprintf(f, "} else {\n");
        write_list(f, &n->other, d + 1);
        indent(f, d);
    }
    fprintf(f, "}\n");
}

static void write_node(FILE *f, Node *n, int d)
{
    int i;

    n->offset = ftell(f);
    if (!no_indent)
        indent(f, d);
    no_indent = 0;
    switch (n->kind) {
    case K_MOVK: fprintf(f, "mov %d, %s\n", n->k, names[n->a].name); break;
    case K_MOV:  fprintf(f, "mov %s, %s\n", names[n->a].name, names[n->b].name); break;
    case K_ADD:  fprintf(f, "add %s, %s\n", names[n->a].name, names[n->b].name); break;
    case K_INC:  fprintf(f, "inc %s\n", names[n->a].name); break;
    case K_CMP:  fprintf(f, "cmp %d, %s\n", n->k, names[n->a].name); break;
    case K_SHL:  fprintf(f, "shl 1, %s\n", names[n->a].name); break;
    case K_MEM:  fprintf(f, "mov ma, mb\n"); break;
    case K_VIA:  fprintf(f, "mov ma, mb via rdx\n"); break;
    case K_CALL: fprintf(f, "%s %s()\n", n->a == GETPID ? "ask" : "call", helpers[n->a].name); break;
    case K_KEEP: fprintf(f, "mov %s%s(), %s\n", n->a == GETPID ? "ask " : "", helpers[n->a].name, names[n->b].name); break;
    case K_RETURN: fprintf(f, "return\n"); break;
    case K_DMOVK: fprintf(f, "mov %d.5, %s\n", n->k, names[n->a].name); break;
    case K_DMOV:  fprintf(f, "mov %s, %s\n", names[n->a].name, names[n->b].name); break;
    case K_DADD:
        fprintf(f, "%s %s, %s\n", n->k == 0 ? "addsd" : n->k == 1 ? "subsd" : "mulsd",
                names[n->a].name, names[n->b].name);
        break;
    case K_DMEM:  fprintf(f, "addsd %s, md\n", names[n->a].name); break;
    case K_DMM:   fprintf(f, "mov md, me\n"); break;
    case K_CVT:   fprintf(f, "cvtsi2sd %s, %s\n", names[n->a].name, names[n->b].name); break;
    case K_UCOMI:
        if (n->k == 0)
            fprintf(f, "ucomisd 1.5, %s\n", names[n->b].name);
        else
            fprintf(f, "ucomisd %s, %s\n", names[n->a].name, names[n->b].name);
        break;
    case K_SADD:
        if (n->k == 0)
            fprintf(f, "addss 1.5, h\n");
        else
            fprintf(f, "%s h, h\n", n->k == 1 ? "subss" : "mulss");
        break;
    case K_SCVT:
        if (n->k == 0)
            fprintf(f, "cvtsd2ss %s, h\n", names[n->a].name);
        else
            fprintf(f, "cvtss2sd h, %s\n", names[n->b].name);
        break;
    case K_SCVTI: fprintf(f, "cvtsi2ss %s, h\n", names[n->a].name); break;
    case K_SUCOMI:
        fprintf(f, n->k == 0 ? "ucomiss 1.5, h\n" : "ucomiss h, h\n");
        break;
    case K_LEA_ARR:   fprintf(f, "lea odds, pt\n"); break;
    case K_PTR_READ:  fprintf(f, "mov pt[z].b, c\n"); break;
    case K_ARR_WRITE: fprintf(f, "mov c, odds[z].a\n"); break;
    case K_NUMS:      fprintf(f, "mov %s, nums[z]\n", names[n->a].name); break;
    case K_STK_W:     fprintf(f, "mov %s, st\n", names[n->a].name); break;
    case K_STK_R:     fprintf(f, "mov st, %s\n", names[n->b].name); break;
    case K_LEA_STK:   fprintf(f, "lea st, sp\n"); break;
    case K_LEA_STKR:  fprintf(f, "lea st, sr\n"); break;
    case K_SR_READ:   fprintf(f, "mov sr[0], %s\n", names[n->b].name); break;
    case K_DIV:
        fprintf(f, "idiv 3, %s -> %s", names[n->a].name, names[n->b].name);
        if (n->k >= 0)
            fprintf(f, ", %s", names[n->k].name);
        fprintf(f, "\n");
        break;
    case K_ASM:
        fprintf(f, "asm");
        if (n->reads) {
            fprintf(f, " reads");
            write_regs(f, n->reads);
        }
        if (n->returns >= 0)
            fprintf(f, " returns %s", reg_text[names[n->returns].reg]);
        if (n->changes) {
            fprintf(f, " changes");
            write_regs(f, n->changes);
        }
        fprintf(f, " {\n");
        indent(f, d + 1);
        fprintf(f, "nop\n");
        indent(f, d);
        fprintf(f, "}\n");
        break;
    case K_BREAK:
    case K_CONTINUE:
        if (n->jump >= 0)
            fprintf(f, "%s ", jump_text[n->jump]);
        fprintf(f, "%s", n->kind == K_BREAK ? "break" : "continue");
        if (n->write_name)
            fprintf(f, " L%d", n->target->name);
        fprintf(f, "\n");
        break;
    case K_FIT:
        fprintf(f, "fit %s, c\n", n->a == D ? "d" : n->a == H ? "h" : "mbig");
        indent(f, d);
        fprintf(f, "%s {\n", jump_text[n->jump]);
        write_blocks(f, n, d);
        break;
    case K_JUMP:
        fprintf(f, "%s {\n", jump_text[n->jump]);
        write_blocks(f, n, d);
        break;
    case K_IF:
        /* Tests before 'group' are joined by one joint; the rest are in
         * parentheses, joined by the other. */
        fprintf(f, "if ");
        for (i = 0; i < n->ntests; i++) {
            const Test *t = &n->tests[i];

            if (i > 0)
                fprintf(f, " %s ", (i > n->group ? !n->joint : n->joint) ? "||" : "&&");
            if (i == n->group)
                fprintf(f, "(");
            if (t->call && !t->right)
                fprintf(f, "%s%s()", t->call == GETPID ? "ask " : "", helpers[t->call].name);
            else
                write_operand(f, t->a, t->ka);
            fprintf(f, " %s ", rel_text[t->rel]);
            if (t->call && t->right)
                fprintf(f, "%s%s()", t->call == GETPID ? "ask " : "", helpers[t->call].name);
            else
                write_operand(f, t->b, t->kb);
        }
        if (n->group < n->ntests)
            fprintf(f, ")");
        fprintf(f, " {\n");
        write_blocks(f, n, d);
        break;
    case K_LOOP:
        if (n->jump >= 0)
            fprintf(f, "%s ", jump_text[n->jump]);
        if (n->name != 0)
            fprintf(f, "loop L%d {\n", n->name);
        else
            fprintf(f, "loop {\n");
        write_list(f, &n->body, d + 1);
        indent(f, d);
        if (n->bottom >= 0)
            fprintf(f, "} %s\n", jump_text[n->bottom]);
        else
            fprintf(f, "}\n");
        break;
    case K_PBLOCK:
        fprintf(f, "preserve");
        if (!n->all)
            write_regs(f, n->mask);
        fprintf(f, " {\n");
        write_list(f, &n->body, d + 1);
        indent(f, d);
        fprintf(f, "}\n");
        break;
    case K_PAIR:
        fprintf(f, "preserve");
        if (!n->all)
            write_regs(f, n->mask);
        fprintf(f, "\n");
        write_list(f, &n->body, d);
        indent(f, d);
        if (n->restore_kind == 1) {
            fprintf(f, "restore\n");
        } else if (n->restore_kind == 2) {
            fprintf(f, "restore except");
            write_regs(f, n->mask & ~n->restore_mask);
            fprintf(f, "\n");
        } else {
            fprintf(f, "restore");
            write_regs(f, n->restore_mask);
            fprintf(f, "\n");
        }
        break;
    }
}

static void write_list(FILE *f, const List *l, int d)
{
    int i;

    for (i = 0; i < l->n; i++)
        write_node(f, l->items[i], d);
}

/*
 * Stage 7: g1 lives in a library, pclib, which uses another library,
 * pcshared, and changes its public variable pc_count; so f, which may
 * call g1, lists pc_count in its changes.  Both go in DIR, beside the
 * programs, where use finds them.
 */
static void write_libraries(const char *dir)
{
    char path[512];
    FILE *f;

    snprintf(path, sizeof path, "%s/pcshared.j10", dir);
    f = fopen(path, "w");
    if (f == NULL) {
        fprintf(stderr, "pathcheck: cannot write %s\n", path);
        exit(2);
    }
    fprintf(f, "library pcshared\n\n"
               "data    public pc_count : i64 = 0\n");
    fclose(f);
    snprintf(path, sizeof path, "%s/pclib.j10", dir);
    f = fopen(path, "w");
    if (f == NULL) {
        fprintf(stderr, "pathcheck: cannot write %s\n", path);
        exit(2);
    }
    fprintf(f, "library pclib\n"
               "use pcshared\n\n"
               "functions\n"
               "    public g1()\n"
               "        changes rbx, rcx\n"
               "        changes pc_count\n\n"
               "code\n"
               "function g1 {\n"
               "    regs  rbx t0 : i64\n"
               "          rcx t1 : i64\n"
               "    mov 1, t0\n"
               "    mov 1, t1\n"
               "    add 1, pc_count\n"
               "}\n");
    fclose(f);
}

static void write_program(FILE *f, const List *body)
{
    int i, j;

    fprintf(f, "program pathcheck\n"
               "use pcshared\n"
               "use pclib\n\n"
               "struct  Odd { a: u8, b: u8, c: u8 }\n\n"
               "data    ma   : i64 = 1\n"
               "        mb   : i64 = 2\n"
               "        mbig : i64 = 300\n"
               "        md   : f64 = 0.5\n"
               "        me   : f64 = 0.25\n\n"
               "buffers odds : Odd[4]\n"
               "        nums : i64[4]\n\n"
               "functions\n");
    /* getpid is a system call, and g1 is in a library (stage 7) */
    for (i = 1; i < NHELPERS - 1; i++) {
        fprintf(f, "    %s()\n", helpers[i].name);
        if (helpers[i].has_result)
            fprintf(f, "        returns rax i64\n");
        fprintf(f, "        changes");
        for (j = 0; j < helpers[i].n; j++)
            fprintf(f, "%s %s", j ? "," : "", reg_text[helpers[i].changes[j]]);
        fprintf(f, "\n\n");
    }
    fprintf(f, "    f(rdi p: i64, rsi q: i64)\n"
               "        changes rax, rbx, rcx, rdx, rsi, rdi, r11, r12, r13, mb, odds, nums\n"
               "        changes xmm1, xmm2, xmm3, xmm15, md, me, pc_count\n"
               "        uses ma, mbig\n"
               "        asks getpid\n\n"
               "    start()\n\n"
               "code\n");
    for (i = 1; i < NHELPERS - 1; i++) {
        fprintf(f, "function %s {\n    regs", helpers[i].name);
        for (j = 0; j < helpers[i].n; j++)
            fprintf(f, "%s %s t%d : %s\n", j ? "         " : " ",
                    reg_text[helpers[i].changes[j]], j,
                    helpers[i].changes[j] >= XM1 ? "f64" : "i64");
        for (j = 0; j < helpers[i].n; j++)
            fprintf(f, "    mov %s, t%d\n", helpers[i].changes[j] >= XM1 ? "1.0" : "1", j);
        if (helpers[i].has_result)
            fprintf(f, "    return 7\n");
        fprintf(f, "}\n\n");
    }
    fprintf(f, "function f {\n"
               "    regs  rbx x : i64\n"
               "          rbx y : i64\n"
               "          r12 z : i64\n"
               "          rcx w : i64\n"
               "          r11 s : i64\n"
               "          rax v : i64\n"
               "          r13 c : u8\n"
               "          rdx pt : *Odd\n"
               "          rdx sp : *i64\n"
               "          rdx sr : reads *i64\n"
               "          xmm1 d : f64\n"
               "          xmm2 e : f64\n"
               "          xmm15 k : f64\n"
               "          xmm3 h : f32\n"
               "    stack st : i64\n\n");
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
    G_KEEP,         /* a name is written with a call's result */
    G_LOSE,         /* a register is destroyed */
    G_FLAGS_SET,    /* the flags are set; mask: the jumps they suit */
    G_FLAGS_LOSE,   /* the flags are destroyed */
    G_JUMP,         /* needs the flags; two ways on */
    G_FORK,         /* two ways on, without the flags (an if) */
    G_GOTO,         /* one way on */
    G_SAVE,         /* preserve: copy registers (mask) into copy number arg */
    G_LOAD,         /* restore: put registers (mask) back from copy arg */
    G_LOOP_ENTER,   /* a loop is entered from before it */
    G_LOOP_TOP,     /* the first line of a loop: counts the times round */
    G_END,          /* a way out of f */
    G_READ_REG,     /* an asm block reads a register: any name will do */
    G_LINE          /* --regs: a statement starts here (arg: its node) */
} GKind;

/* The jumps, as bits: je jne jl jg ja jae jp jnp. */
#define ALL_JUMPS 0xF           /* a signed result: je jne jl jg */
#define EQ_JUMPS 0x3
#define UNS_JUMPS 0x33          /* an unsigned compare or sum: je jne ja jae */
#define DEC_JUMPS 0xF0          /* a decimal compare: ja jae jp jnp */
#define ORD_JUMPS 0x03          /* and past a jp not taken: je jne too */
#define JP 6
#define JNP 7

typedef struct {
    GKind kind;
    int arg;        /* a name, a register, a copy or a loop */
    int mask;       /* G_SAVE, G_LOAD: registers; G_FLAGS_SET: jumps */
    int next;
    int other;      /* G_JUMP, G_FORK: the other way */
    int setter;     /* G_FLAGS_SET: which line */
    int jump;       /* G_JUMP: which jump */
} GStep;

static GStep *steps;
static int nsteps, ncopies, nloops, nsetters;

/* --regs: the node being built, the node each setter is in, and what the
 * walk found at the start of each node. */
static int building;
static int setter_node[4096];
#define MAX_NODES 4096
static unsigned char line_seen[MAX_NODES];
static unsigned long line_bad[MAX_NODES];     /* names, as bits: not good */
static int line_flags[MAX_NODES];              /* the setter, 0 none, -1 two */
static int line_allowed[MAX_NODES];            /* the jumps every path allows */

static int new_step(GKind k, int arg)
{
    steps = realloc(steps, (size_t)(nsteps + 1) * sizeof *steps);
    if (steps == NULL)
        exit(2);
    memset(&steps[nsteps], 0, sizeof steps[nsteps]);
    steps[nsteps].kind = k;
    steps[nsteps].arg = arg;
    steps[nsteps].next = -1;
    steps[nsteps].other = -1;
    return nsteps++;
}

typedef struct {
    const Node *loop;
    int top;
    int *breaks;
    int nbreaks;
    int blocks;     /* preserve blocks open when the loop began */
} GLoop;

static GLoop gloops[16];
static int ngloops;
static int open_blocks[16];     /* copy numbers of open preserve blocks */
static int open_masks[16];
static int nopen;
static int ends[256];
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

    for (i = nopen - 1; i >= down_to; i--) {
        tail = chain(tail, new_step(G_LOAD, open_blocks[i]));
        steps[tail].mask = open_masks[i];
    }
    return tail;
}

static int set_flags(int tail, int allowed)
{
    int t = chain(tail, new_step(G_FLAGS_SET, 0));

    steps[t].setter = ++nsetters;
    steps[t].mask = allowed;
    setter_node[nsetters] = building;
    return t;
}

static int build_list(const List *l, int tail);

/* A block and an else block (or the way past), and where they meet.
 * 'into' leads into the first block, 'other' into the else or past. */
static int build_two(const Node *n, int into, int other)
{
    int body_end = build_list(&n->body, into), other_end, join;

    if (n->has_else)
        other_end = build_list(&n->other, other);
    else
        other_end = other;
    join = new_step(G_GOTO, 0);
    if (body_end >= 0)
        steps[body_end].next = join;
    if (other_end >= 0)
        steps[other_end].next = join;
    return (body_end >= 0 || other_end >= 0) ? join : -1;
}

static int build_node(const Node *n, int tail)
{
    int i, j;

    if (tail < 0)
        return -1;      /* the line cannot be reached */
    building = n->id;
    tail = chain(tail, new_step(G_LINE, n->id));

    switch (n->kind) {
    case K_MOVK:
        return chain(tail, new_step(G_WRITE, n->a));
    case K_MOV:
        tail = chain(tail, new_step(G_READ, n->a));
        return chain(tail, new_step(G_WRITE, n->b));
    case K_ADD:
        tail = chain(tail, new_step(G_READ, n->a));
        tail = chain(tail, new_step(G_READ, n->b));
        if (n->a == C && n->b != C)
            tail = chain(tail, new_step(G_LOSE, R11));      /* c is extended in r11 */
        tail = chain(tail, new_step(G_WRITE, n->b));
        return set_flags(tail, n->b == C ? UNS_JUMPS : ALL_JUMPS);
    case K_INC:
        tail = chain(tail, new_step(G_READ, n->a));
        tail = chain(tail, new_step(G_WRITE, n->a));
        return set_flags(tail, n->a == C ? EQ_JUMPS : ALL_JUMPS);   /* unsigned: no jl, jg */
    case K_CMP:
        tail = chain(tail, new_step(G_READ, n->a));
        return set_flags(tail, n->a == C ? UNS_JUMPS : ALL_JUMPS);
    case K_DMOVK:
        return chain(tail, new_step(G_WRITE, n->a));
    case K_DMOV:
        tail = chain(tail, new_step(G_READ, n->a));
        return chain(tail, new_step(G_WRITE, n->b));
    case K_DADD:                                        /* the flags stay */
        tail = chain(tail, new_step(G_READ, n->a));
        tail = chain(tail, new_step(G_READ, n->b));
        return chain(tail, new_step(G_WRITE, n->b));
    case K_DMEM:
        tail = chain(tail, new_step(G_READ, n->a));
        return chain(tail, new_step(G_LOSE, XM15));     /* md is worked on in xmm15 */
    case K_DMM:
        return chain(tail, new_step(G_LOSE, R11));      /* the bits go through r11 */
    case K_CVT:
        tail = chain(tail, new_step(G_READ, n->a));
        return chain(tail, new_step(G_WRITE, n->b));
    case K_UCOMI:
        if (n->k != 0)
            tail = chain(tail, new_step(G_READ, n->a));
        tail = chain(tail, new_step(G_READ, n->b));
        return set_flags(tail, DEC_JUMPS);
    case K_SADD:                                        /* the flags stay */
        tail = chain(tail, new_step(G_READ, H));
        return chain(tail, new_step(G_WRITE, H));
    case K_SCVT:
        if (n->k == 0) {
            tail = chain(tail, new_step(G_READ, n->a));
            return chain(tail, new_step(G_WRITE, H));
        }
        tail = chain(tail, new_step(G_READ, H));
        return chain(tail, new_step(G_WRITE, n->b));
    case K_SCVTI:
        tail = chain(tail, new_step(G_READ, n->a));
        return chain(tail, new_step(G_WRITE, H));
    case K_SUCOMI:
        tail = chain(tail, new_step(G_READ, H));
        return set_flags(tail, DEC_JUMPS);
    case K_SHL:
        tail = chain(tail, new_step(G_READ, n->a));
        tail = chain(tail, new_step(G_WRITE, n->a));
        return chain(tail, new_step(G_FLAGS_LOSE, 0));
    case K_MEM:
        return chain(tail, new_step(G_LOSE, R11));
    case K_VIA:
        return chain(tail, new_step(G_LOSE, RDX));
    case K_CALL:
    case K_KEEP:
        for (i = 0; i < helpers[n->a].n; i++)
            tail = chain(tail, new_step(G_LOSE, helpers[n->a].changes[i]));
        if (n->a == GETPID || helpers[n->a].has_result)
            tail = chain(tail, new_step(G_LOSE, RAX));  /* the number, or the result */
        if (n->kind == K_KEEP)
            tail = chain(tail, new_step(G_KEEP, n->b));
        return chain(tail, new_step(G_FLAGS_LOSE, 0));
    case K_RETURN:
        tail = leave_blocks(tail, 0);
        ends[nends++] = tail;
        return -1;
    case K_LEA_ARR:
        return chain(tail, new_step(G_WRITE, PT));
    case K_PTR_READ:
        tail = chain(tail, new_step(G_READ, PT));
        tail = chain(tail, new_step(G_READ, Z));
        tail = chain(tail, new_step(G_LOSE, R11));      /* the index times 3 */
        tail = chain(tail, new_step(G_WRITE, C));
        return chain(tail, new_step(G_FLAGS_LOSE, 0));  /* imul */
    case K_ARR_WRITE:
        tail = chain(tail, new_step(G_READ, C));
        tail = chain(tail, new_step(G_READ, Z));
        tail = chain(tail, new_step(G_LOSE, R11));
        return chain(tail, new_step(G_FLAGS_LOSE, 0));
    case K_NUMS:
        tail = chain(tail, new_step(G_READ, n->a));
        return chain(tail, new_step(G_READ, Z));
    case K_STK_W:
        tail = chain(tail, new_step(G_READ, n->a));
        return chain(tail, new_step(G_WRITE, ST));
    case K_STK_R:
        tail = chain(tail, new_step(G_READ, ST));
        return chain(tail, new_step(G_WRITE, n->b));
    case K_LEA_STK:
        tail = chain(tail, new_step(G_WRITE, ST));      /* others may fill it in */
        return chain(tail, new_step(G_WRITE, SP));
    case K_LEA_STKR:
        tail = chain(tail, new_step(G_READ, ST));
        return chain(tail, new_step(G_WRITE, SR));
    case K_SR_READ:
        tail = chain(tail, new_step(G_READ, SR));
        return chain(tail, new_step(G_WRITE, n->b));
    case K_DIV:
        tail = chain(tail, new_step(G_READ, n->a));
        tail = chain(tail, new_step(G_LOSE, R11));
        tail = chain(tail, new_step(G_LOSE, RAX));
        tail = chain(tail, new_step(G_LOSE, RDX));
        tail = chain(tail, new_step(G_WRITE, n->b));
        if (n->k >= 0)
            tail = chain(tail, new_step(G_WRITE, n->k));
        return chain(tail, new_step(G_FLAGS_LOSE, 0));
    case K_ASM:
        for (i = 0; i < NREGS; i++)
            if (n->reads & (1 << i))
                tail = chain(tail, new_step(G_READ_REG, i));
        for (i = 0; i < NREGS; i++)
            if (n->changes & (1 << i))
                tail = chain(tail, new_step(G_LOSE, i));
        if (n->returns >= 0)
            tail = chain(tail, new_step(G_WRITE, n->returns));
        return chain(tail, new_step(G_FLAGS_LOSE, 0));
    case K_BREAK:
    case K_CONTINUE: {
        GLoop *lp = NULL;
        int fall = -1, edge;

        for (i = ngloops - 1; i >= 0; i--)
            if (gloops[i].loop == n->target) {
                lp = &gloops[i];
                break;
            }
        if (n->jump >= 0) {
            j = chain(tail, new_step(G_JUMP, 0));
            steps[j].jump = n->jump;
            fall = j;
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
    case K_FIT: {
        /* fit mbig, c: r11 is destroyed and the flags are fit's.  The way
         * where the value fitted has c written: je taken, or jne not. */
        int written, plain;

        if (n->a == D || n->a == H)
            tail = chain(tail, new_step(G_READ, n->a)); /* fit d, c or fit h, c */
        tail = chain(tail, new_step(G_LOSE, R11));
        tail = set_flags(tail, EQ_JUMPS);
        j = chain(tail, new_step(G_JUMP, 0));
        steps[j].jump = n->jump;
        written = new_step(G_WRITE, C);
        plain = new_step(G_GOTO, 0);
        if (n->jump == 0) {             /* je: taken when it fitted */
            steps[j].other = written;
            steps[j].next = plain;
            return build_two(n, plain, written);
        }
        steps[j].other = plain;         /* jne: taken when it did not */
        steps[j].next = written;
        return build_two(n, written, plain);
    }
    case K_JUMP: {
        int other = new_step(G_GOTO, 0);

        j = chain(tail, new_step(G_JUMP, 0));
        steps[j].jump = n->jump;
        steps[j].other = other;         /* taken: the else block, or past */
        return build_two(n, j, other);
    }
    case K_IF: {
        int other = new_step(G_GOTO, 0);

        /* Every operand of every test is read; the flags are destroyed.  A call
         * comes before the other side is read, and counts on every path, also
         * where && or || skips it. */
        for (i = 0; i < n->ntests; i++) {
            const Test *t = &n->tests[i];
            int k;

            if (t->call) {
                for (k = 0; k < helpers[t->call].n; k++)
                    tail = chain(tail, new_step(G_LOSE, helpers[t->call].changes[k]));
                tail = chain(tail, new_step(G_LOSE, RAX));
            }
            if (t->a >= 0 && !(t->call && !t->right))
                tail = chain(tail, new_step(G_READ, t->a));
            if (t->b >= 0 && !(t->call && t->right))
                tail = chain(tail, new_step(G_READ, t->b));
        }
        tail = chain(tail, new_step(G_FLAGS_LOSE, 0));
        j = chain(tail, new_step(G_FORK, 0));
        steps[j].other = other;
        return build_two(n, j, other);
    }
    case K_LOOP: {
        GLoop *lp;
        int top, body_end, out, skip = -1, t;

        if (nloops >= 16) {
            fprintf(stderr, "pathcheck: too many loops\n");
            exit(2);
        }
        if (n->jump >= 0) {
            j = chain(tail, new_step(G_JUMP, 0));
            steps[j].jump = n->jump;
            skip = new_step(G_GOTO, 0);
            steps[j].other = skip;
            tail = j;
        }
        tail = chain(tail, new_step(G_LOOP_ENTER, nloops));
        top = chain(tail, new_step(G_LOOP_TOP, nloops++));
        lp = &gloops[ngloops++];
        lp->loop = n;
        lp->top = top;
        lp->breaks = NULL;
        lp->nbreaks = 0;
        lp->blocks = nopen;
        body_end = build_list(&n->body, top);
        out = new_step(G_GOTO, 0);
        if (body_end >= 0) {
            if (n->bottom >= 0) {
                j = chain(body_end, new_step(G_JUMP, 0));
                steps[j].jump = n->bottom;
                steps[j].other = top;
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
            fprintf(stderr, "pathcheck: too many preserves\n");
            exit(2);
        }
        tail = chain(tail, new_step(G_SAVE, copy));
        steps[tail].mask = n->mask;
        open_blocks[nopen] = copy;
        open_masks[nopen++] = n->mask;
        end = build_list(&n->body, tail);
        nopen--;
        if (end < 0)
            return -1;
        tail = chain(end, new_step(G_LOAD, copy));
        steps[tail].mask = n->mask;
        return tail;
    }
    case K_PAIR: {
        int copy = ncopies++;

        if (copy >= 16) {
            fprintf(stderr, "pathcheck: too many preserves\n");
            exit(2);
        }
        tail = chain(tail, new_step(G_SAVE, copy));
        steps[tail].mask = n->mask;
        tail = build_list(&n->body, tail);
        if (tail < 0)
            return -1;
        tail = chain(tail, new_step(G_LOAD, copy));
        steps[tail].mask = n->restore_mask;
        return tail;
    }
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

enum { EMPTY = -1, LOST = -2 };     /* otherwise: the number of a name */

typedef struct {
    signed char reg[NREGS];         /* what each register holds */
    short result[NREGS];            /* a call's result nothing has read:
                                       the step that stored it, or 0 */
    signed char copy[16][NREGS];    /* the copies preserve made */
    short copy_result[16][NREGS];
    unsigned short fresh[NREGS];    /* for each copy (a bit each): the
                                       register's unread result was stored
                                       after that copy was made */
    unsigned short copy_fresh[16][NREGS];
    int flags;                      /* the setter, or 0 for none */
    int allowed;                    /* the jumps those flags suit */
    unsigned char rounds[16];       /* times round each loop */
} PathState;

#define ROUNDS 4

static int bad;
static long walked;

/* At each restore, for each register: did some path throw away a result
 * there, and did some path not? */
static unsigned char loses[16384][NREGS], keeps[16384][NREGS];
static int jump_setter[16384];      /* the setter each jump found first */

/*
 * Paths that reach the same step with exactly the same state go on the
 * same way, so each (step, state) is walked once.  This keeps nested
 * loops and branches from taking forever, without leaving any path out.
 */
#define SEEN_SIZE (1 << 21)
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

static void walk(int at, PathState st)
{
    int r;

    while (at >= 0 && !bad) {
        GStep *s = &steps[at];

        if (seen_before(at, &st))
            return;
        if (++walked > 8000000) {
            fprintf(stderr, "pathcheck: too many paths\n");
            exit(2);
        }
        switch (s->kind) {
        case G_READ:
            r = names[s->arg].reg;
            if (st.reg[r] != s->arg) {
                bad = 1;
                return;
            }
            st.result[r] = 0;       /* the result has been read */
            break;
        case G_READ_REG:
            if (st.reg[s->arg] < 0) {
                bad = 1;
                return;
            }
            st.result[s->arg] = 0;  /* the result has been read */
            break;
        case G_WRITE:
            r = names[s->arg].reg;
            st.reg[r] = (signed char)s->arg;
            st.result[r] = 0;
            break;
        case G_KEEP:
            r = names[s->arg].reg;
            st.reg[r] = (signed char)s->arg;
            st.result[r] = (short)at;
            st.fresh[r] = 0xFFFF;   /* after every copy made so far */
            break;
        case G_LOSE:
            st.reg[s->arg] = LOST;
            st.result[s->arg] = 0;
            break;
        case G_FLAGS_SET:
            st.flags = s->setter;
            st.allowed = s->mask;
            break;
        case G_FLAGS_LOSE:
            st.flags = 0;
            st.allowed = 0;
            break;
        case G_JUMP: {
            int *first = &jump_setter[at];

            /* Every path must bring flags set by the same line, of a kind
             * this jump can use. */
            if (st.flags == 0 || (*first != 0 && *first != st.flags)
                || !(st.allowed & (1 << s->jump))) {
                bad = 1;
                return;
            }
            *first = st.flags;
            /* After a decimal compare, the side where jp was not taken (or
             * jnp was) knows both were numbers: je and jne may follow. */
            if (st.allowed & (1 << JP)) {
                PathState taken = st;

                if (s->jump == JP)
                    st.allowed |= ORD_JUMPS;
                if (s->jump == JNP)
                    taken.allowed |= ORD_JUMPS;
                walk(s->other, taken);
                break;
            }
            walk(s->other, st);
            break;
        }
        case G_FORK:
            walk(s->other, st);
            break;
        case G_GOTO:
            break;
        case G_SAVE:
            for (r = 0; r < NREGS; r++)
                if (s->mask & (1 << r)) {
                    st.copy[s->arg][r] = st.reg[r];
                    st.copy_result[s->arg][r] = st.result[r];
                    st.copy_fresh[s->arg][r] = st.fresh[r];
                    st.fresh[r] &= (unsigned short)~(1u << s->arg);
                }
            break;
        case G_LOAD:
            for (r = 0; r < NREGS; r++)
                if (s->mask & (1 << r)) {
                    /* Throwing away a result nothing has read, stored
                     * after the copy: noted, and judged once every path
                     * has been walked. */
                    if (st.result[r] != 0 && (st.fresh[r] >> s->arg & 1))
                        loses[at][r] = 1;
                    else
                        keeps[at][r] = 1;
                    st.reg[r] = st.copy[s->arg][r];
                    st.result[r] = st.copy_result[s->arg][r];
                    st.fresh[r] = st.copy_fresh[s->arg][r]
                                  & (unsigned short)~(1u << s->arg);
                }
            break;
        case G_LOOP_ENTER:
            st.rounds[s->arg] = 0;
            break;
        case G_LOOP_TOP:
            if (st.rounds[s->arg] >= ROUNDS)
                return;
            st.rounds[s->arg]++;
            break;
        case G_LINE: {
            int nm;

            for (nm = 0; nm < (int)(sizeof names / sizeof names[0]); nm++)
                if (st.reg[names[nm].reg] != nm)
                    line_bad[s->arg] |= 1ul << nm;
            if (!line_seen[s->arg]) {
                line_flags[s->arg] = st.flags;
                line_allowed[s->arg] = st.allowed;
            } else if (line_flags[s->arg] != st.flags) {
                line_flags[s->arg] = -1;
            }
            line_allowed[s->arg] &= st.allowed;
            line_seen[s->arg] = 1;
            break;
        }
        case G_END:
            return;
        }
        at = s->next;
    }
}

/* --regs: the line each node starts on, from where it starts in the file. */
static void node_lines(const char *path, int *line_of)
{
    FILE *f = fopen(path, "r");
    long pos = 0;
    int line = 1, c, i;

    for (i = 0; i < nall_nodes; i++)
        line_of[i] = 0;
    if (f == NULL)
        exit(2);
    /* The nodes were written in no particular order of number, so for each
     * byte, look for nodes starting there; files are small. */
    for (;;) {
        for (i = 0; i < nall_nodes; i++)
            if (all_nodes[i]->offset == pos && line_of[i] == 0)
                line_of[i] = line;
        c = fgetc(f);
        if (c == EOF)
            break;
        if (c == '\n')
            line++;
        pos++;
    }
    fclose(f);
}

/* --regs: what the walk found, in its own words (see the top). */
static void write_regs_file(const char *path, const char *program)
{
    static int line_of[MAX_NODES];
    FILE *f;
    int i, nm;

    node_lines(program, line_of);
    f = fopen(path, "w");
    if (f == NULL)
        exit(2);
    for (i = 0; i < nall_nodes; i++) {
        if (line_of[i] == 0)
            continue;       /* made, but not written: not in f */
        if (!line_seen[i]) {
            fprintf(f, "%d never\n", line_of[i]);
            continue;
        }
        for (nm = 0; nm < (int)(sizeof names / sizeof names[0]); nm++)
            fprintf(f, "%d %s %s\n", line_of[i], names[nm].name,
                    line_bad[i] >> nm & 1 ? "not" : "good");
        if (line_flags[i] <= 0)
            fprintf(f, "%d flags none\n", line_of[i]);
        else
            fprintf(f, "%d flags %d %d\n", line_of[i],
                    line_of[setter_node[line_flags[i]]], line_allowed[i]);
    }
    fclose(f);
}

int main(int argc, char **argv)
{
    int count, k, i;
    int refuse = 0, regs_mode = 0, written = 0;

    if (argc == 4 && strcmp(argv[1], "--regs") == 0) {
        regs_mode = 1;
        argv++;
        argc--;
    }
    if (argc != 3) {
        fprintf(stderr, "usage: pathcheck [--regs] DIR COUNT\n");
        return 2;
    }
    count = atoi(argv[2]);
    write_libraries(argv[1]);
    seen = malloc((size_t)SEEN_SIZE * sizeof *seen);
    seen_used = malloc(SEEN_SIZE);
    if (seen == NULL || seen_used == NULL)
        return 2;

    for (k = 1; regs_mode ? written < count : k <= count; k++) {
        List body = { NULL, 0 };
        PathState st;
        char path[512];
        FILE *f;
        int start, tail, end;

        loop_names = 0;
        nloop_stack = 0;
        nall_nodes = 0;
        memset(line_seen, 0, sizeof line_seen);
        memset(line_bad, 0, sizeof line_bad);
        memset(line_flags, 0, sizeof line_flags);
        memset(line_allowed, 0, sizeof line_allowed);

        /* Most of the time every name starts with a value, so that more
         * programs get far enough to fail late, or not at all. */
        if (rnd(5) != 0) {
            static const int first[] = { 2, 4, 5, 6, 7, 8 };    /* x z w s v c */

            for (i = 0; i < 6; i++) {
                Node *n = new_node(K_MOVK);

                n->a = first[i];
                n->k = (int)rnd(9);
                add(&body, n);
            }
            for (i = D; i <= H; i++) {
                Node *n = new_node(K_DMOVK);

                n->a = i;
                n->k = (int)rnd(9);
                add(&body, n);
            }
            if (rnd(4) != 0) {
                Node *n = new_node(rnd(3) == 0 ? K_UCOMI : K_CMP);

                n->a = n->kind == K_UCOMI ? D : 0;      /* ucomisd d, e, or cmp 0, p */
                n->b = E;
                n->k = n->kind == K_UCOMI ? 1 : 0;
                add(&body, n);
            }
        }
        gen_list(&body, 0);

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
        if (nsteps > 16000) {
            fprintf(stderr, "pathcheck: program %d is too big\n", k);
            return 2;
        }

        /* Walk it. */
        memset(&st, 0, sizeof st);
        for (i = 0; i < NREGS; i++)
            st.reg[i] = EMPTY;
        st.reg[RDI] = 0;        /* p */
        st.reg[RSI] = 1;        /* q */
        bad = 0;
        walked = 0;
        memset(jump_setter, 0, sizeof jump_setter);
        memset(seen_used, 0, SEEN_SIZE);
        memset(loses, 0, sizeof loses);
        memset(keeps, 0, sizeof keeps);
        walk(start, st);
        /* A restore where every path throws a result away. */
        for (i = 0; i < nsteps && !bad; i++) {
            int r;

            for (r = 0; r < NREGS; r++)
                if (loses[i][r] && !keeps[i][r])
                    bad = 1;
        }
        refuse += bad;
        if (nall_nodes > MAX_NODES || nsetters >= 4096) {
            fprintf(stderr, "pathcheck: program %d is too big\n", k);
            return 2;
        }
        if (regs_mode) {
            if (bad) {
                free(steps);
                continue;
            }
            written++;
            snprintf(path, sizeof path, "%s/path%d.j10", argv[1], written);
            f = fopen(path, "w");
            if (f == NULL) {
                fprintf(stderr, "pathcheck: cannot write %s\n", path);
                return 2;
            }
            write_program(f, &body);
            fclose(f);
            {
                char rpath[512];

                snprintf(rpath, sizeof rpath, "%s/path%d.regs", argv[1], written);
                write_regs_file(rpath, path);
            }
            free(steps);
            continue;
        }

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
    if (regs_mode)
        printf("%d %d\n", written, refuse);     /* written, and left out */
    else
        printf("%d %d\n", count - refuse, refuse);
    return 0;
}

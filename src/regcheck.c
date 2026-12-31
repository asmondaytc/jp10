/*
 * regcheck.c - step 3, second part: follow every path through a function
 * for registers and flags (chapter 5, "How the check works").
 *
 * check.c has already checked names, types and sizes, and worked out
 * where every operand lives.  This file walks the function the way the
 * processor could run it, keeping a note for each register:
 *
 *   empty       nothing has written it yet
 *   good        it holds the value of one name, written on some line
 *   lost        something destroyed it: a call, the scratch work of r11
 *               or via, a shift putting its count in cl, loading an
 *               argument, or a write through another name
 *
 * plus whether it still holds the value it had when the function began,
 * and whether it holds the result of a call that nothing has read yet.
 *
 * Every line first checks what it reads, then updates what it writes or
 * destroys.  A path is any way through the code, taking every jump
 * either way whatever the values, and going round every loop any number
 * of times.  Where two paths meet, a register is good only if it is good
 * under the same name on both.  A loop is walked until the notes at its
 * first line stop changing, and then once more to report errors.  The
 * flags are tracked in the same walk, with the rules of chapter 4.
 *
 * preserve keeps a copy of the notes, and restore brings them back.  At
 * every way out of the function, each register that is not the result
 * and not in changes must hold its starting value again.
 *
 * Numbers and pointers on the stack get notes too, kept after the
 * registers: they start empty, and nothing but their own name writes
 * them.  The walk also follows which registers hold an address on the
 * function's own stack, so that no such address is returned or stored
 * outside the stack.
 */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "jp10.h"

/* ------------------------------------------------------------------ */
/* Notes on registers and flags                                       */
/* ------------------------------------------------------------------ */

typedef enum { R_EMPTY, R_GOOD, R_LOST } RegKind;

/* The notes: one for each register, then one for each stack number or
 * pointer.  check.c refuses a function with more than MAX_STACK_NOTES of
 * them, so none is ever left out. */

/* Some asks of the function, each once, in the order of their addresses. */
typedef struct {
    int n;
    Stmt *ask[1];           /* n of them */
} AskSet;

/* What destroyed a register. */
typedef enum {
    BY_CALL,        /* a call or system call that changes it */
    BY_ARGS,        /* loading the arguments of a call */
    BY_SCRATCH,     /* the scratch work of r11 */
    BY_TEST,        /* the same in an if, which has no via */
    BY_DECIMAL_TEST, /* ... that compares decimals */
    BY_RESULT,      /* the same for a call's result, kept in memory */
    BY_VIA,         /* the via register */
    BY_SHIFT,       /* a shift by a variable puts its count in cl */
    BY_NAME,        /* a write through another name for the register */
    BY_ASM,         /* an asm block that lists it in changes */
    BY_DIV,         /* a division: rax and rdx */
    BY_CARRY        /* r11, carrying an argument across a circle of an
                       xmm and a whole-number register */
} LostBy;

/* The way to a line on which nothing writes an empty register: kept only in the
 * walk that a mistake asks for (Walk.records), so a right program pays nothing. */
typedef enum {
    WAY_UNSAID,             /* the way cannot be named: the message stays general */
    WAY_BODY,               /* into the block of an if or a jump, which does not write it */
    WAY_OTHER,              /* past that block, or into its else */
    WAY_FIT,                /* the value did not fit */
    WAY_NO_ROUNDS,          /* the jump at a loop's top skips the loop */
    WAY_BREAK,
    WAY_ROUND               /* no round of the loop has written it yet */
} WayKind;

typedef enum {
    WAY_CANDIDATE,          /* a way out of a loop, and no write is known yet */
    WAY_WEAK,               /* any if, jump or break after it is nearer the mistake */
    WAY_STRONG
} WayStrength;

typedef struct Way {
    WayKind kind;
    WayStrength strength;
    const Stmt *at;         /* the if, jump, loop, break or fit */
    const Stmt *jump;       /* WAY_FIT: the line with the jump after it */
    const char *name;       /* the name that another way writes, on */
    int write;              /* this line */
    const Stmt *outer;      /* only a write before this if, jump or loop helps, and spares
                               what another round wrote: the outermost, or NULL */
    const struct Way *before;   /* WAY_CANDIDATE: what to go back to, or NULL */
} Way;

typedef struct {
    RegKind kind;
    const char *name;       /* R_GOOD: the name it holds; R_LOST BY_NAME: the
                               name written on the other path */
    const char *name2;      /* R_LOST BY_NAME after a merge: the other name */
    int line;               /* R_GOOD: where it was written (0: on entry);
                               R_LOST: where it was destroyed */
    int line2;              /* R_LOST BY_NAME after a merge: where name2 was */
    LostBy by;
    const Decl *callee;     /* BY_CALL and BY_ARGS */
    int original;           /* it holds its starting value */
    int changed_line;       /* where this path first changed it, or 0 */
    const char *why;        /* what of that line borrowed r11, when it did */
    int result_line;        /* it holds a call's result nothing has read: the
                               line of the call, or 0 */
    const char *result_of;  /* the function that result came from */
    long result_stamp;      /* when that result was stored (see Walk.stamp) */
    int stack_addr;         /* it holds an address on this function's stack:
                               the line that made it, or 0 */
    const AskSet *asks;     /* the asks whose result it may hold, which nothing
                               has read since */
    int valued;             /* it holds some name's value on every path,
                               though perhaps not the same name's: an asm
                               block may read it */
    const Way *way;         /* R_EMPTY: how it came here without a value, or NULL */
} RegInfo;

/* The flags, as the walk sees them. */
typedef struct {
    const Stmt *setter;     /* the line that set the flags, or NULL */
    unsigned allowed;       /* the jumps those flags are good for */
    int is_signed;          /* the setter's values were signed */
    int lost_line;          /* the line that destroyed them, or 0 */
    const char *lost_by;
    int mixed;              /* different paths brought different flags */
} Flags;

/* Everything known at one point of the function. */
typedef struct {
    int reachable;
    RegInfo r[SLOTS];
    Flags flags;
    const Stmt *saved_by[REG_COUNT];    /* the latest plain preserve that saved
                                           each register, NULL or MIXED */
    RegInfo saved[REG_COUNT];           /* its copy */
    long saved_stamp[REG_COUNT];        /* when the copy was made */
    const Stmt *last_plain;             /* the latest plain preserve line */
} State;

/* "Different on different paths". */
static const Stmt mixed_marker;
#define MIXED (&mixed_marker)

/* A loop the walk is inside, collecting where break and continue go. */
typedef struct {
    const Stmt *loop;
    State breaks;
    State continues;
    int nblocks;            /* preserve blocks already open when it began */
} LoopState;

/* A loop inside another: what it was entered with once, and the notes at its
 * first line that came of that.  One takes 24 KB, and 18 loops in each other need
 * 17 to 170 of them; past the most there may be, the oldest makes room. */
#define MAX_SETTLED 4096
typedef struct {
    const Stmt *loop;
    State entry;
    State top;
} Settled;

/* A preserve block the walk is inside, with its copies. */
typedef struct {
    const Stmt *stmt;
    RegInfo copy[REG_COUNT];
    long stamp;             /* when the copies were made */
} OpenBlock;

typedef struct {
    Program *prog;
    const char *path;
    FuncDef *func;
    Decl *decl;

    LoopState *loops;
    int nloops;
    OpenBlock *blocks;
    int nblocks;
    int quiet;              /* above 0 while finding a loop's notes */
    Settled **settled;      /* loops inside others, as they were entered */
    int nsettled;
    int oldest;             /* the one to go next, when there are MAX_SETTLED */

    int exits;              /* ways out seen */
    int all_original[REG_COUNT];   /* held its starting value at every way out */

    /* After fit: the notes as they were before it wrote its destination. */
    int fit_pending;
    State fit_old;

    /* A count that goes up at every copy and every result stored, so a
     * restore can tell whether a result came after its copy. */
    long stamp;
    int *slot_of;           /* each stack name's note, or -1 */
    int records;            /* the second walk, which finds the way to a mistake */
} Walk;

/* ------------------------------------------------------------------ */
/* Small helpers                                                      */
/* ------------------------------------------------------------------ */

static int is_op(const Stmt *s, const char *op)
{
    return s->kind == S_OP && strcmp(s->op, op) == 0;
}

/* the shifts, and the rotates rol and ror */
static int is_shift(const Stmt *s)
{
    return is_op(s, "shl") || is_op(s, "shr") || is_op(s, "sar")
        || is_op(s, "rol") || is_op(s, "ror");
}

/* Decimal instructions (stage 8): a compare, and those that write their
 * second operand without reading it. */
static int is_ucomi(const Stmt *s)
{
    return is_op(s, "ucomisd") || is_op(s, "ucomiss");
}

static int writes_only(const Stmt *s)
{
    return is_op(s, "sqrtsd") || is_op(s, "sqrtss") || is_op(s, "cvtsi2sd")
        || is_op(s, "cvtsi2ss") || is_op(s, "cvtss2sd") || is_op(s, "cvtsd2ss");
}

/* The compares: both operands are read, and none is written. */
static int only_reads(const Stmt *s)
{
    return is_op(s, "cmp") || is_op(s, "test") || is_ucomi(s);
}

/* Decimal arithmetic leaves the flags alone (chapter 4). */
static int keeps_flags(const Stmt *s)
{
    return writes_only(s) || is_op(s, "addsd") || is_op(s, "subsd") || is_op(s, "mulsd")
        || is_op(s, "divsd") || is_op(s, "addss") || is_op(s, "subss") || is_op(s, "mulss")
        || is_op(s, "divss");
}

static int is_signed(const Type *t)
{
    return t->letter == 'i';
}

static int holds(const Type *a, const Type *b)
{
    if (a->letter == b->letter)
        return a->bits <= b->bits;
    if (a->letter == 'u' && b->letter == 'i')
        return a->bits < b->bits;
    return 0;
}

int decl_changes_reg(const Decl *d, Reg r)
{
    int i;

    for (i = 0; i < d->nchanges; i++)
        if (d->changes[i] == r)
            return 1;
    return 0;
}

/* ------------------------------------------------------------------ */
/* Changing the notes                                                 */
/* ------------------------------------------------------------------ */

static AskSet *new_asks(int n)
{
    AskSet *set = xmalloc(sizeof *set + (size_t)n * sizeof set->ask[0]);

    set->n = 0;
    return set;
}

/* Those of A and of B.  Sets are never changed, so one can stand for both. */
static const AskSet *all_asks(const AskSet *a, const AskSet *b)
{
    AskSet *all;
    int i = 0, k = 0;

    if (a == b || b == NULL)
        return a;
    if (a == NULL)
        return b;
    all = new_asks(a->n + b->n);
    while (i < a->n || k < b->n) {
        if (k == b->n || (i < a->n && a->ask[i] < b->ask[k])) {
            all->ask[all->n++] = a->ask[i++];
        } else {
            if (i < a->n && a->ask[i] == b->ask[k])
                i++;
            all->ask[all->n++] = b->ask[k++];
        }
    }
    if (all->n == a->n || all->n == b->n) {
        i = all->n == a->n;
        free(all);
        return i ? a : b;
    }
    return all;
}

static int same_asks(const AskSet *a, const AskSet *b)
{
    int i;

    if (a == b)
        return 1;
    if (a == NULL || b == NULL || a->n != b->n)
        return 0;
    for (i = 0; i < a->n; i++)
        if (a->ask[i] != b->ask[i])
            return 0;
    return 1;
}

/* Something reads the register: on this path the results are looked at. */
static void see_asks(RegInfo *ri)
{
    int i;

    for (i = 0; ri->asks != NULL && i < ri->asks->n; i++)
        ri->asks->ask[i]->asked = 2;
    ri->asks = NULL;
}

static void mark_changed(Walk *w, State *st, Reg r, int line, int counts)
{
    RegInfo *ri = &st->r[r];

    ri->original = 0;
    if (ri->changed_line == 0) {
        ri->changed_line = line;
        ri->why = NULL;
    }
    if (counts && (int)r < REG_COUNT)
        w->func->touched[r] = 1;
}

/* A name is written: its register now holds that name's value. */
static void write_reg(Walk *w, State *st, Reg r, const char *name, int line, int counts)
{
    mark_changed(w, st, r, line, counts);
    st->r[r].kind = R_GOOD;
    st->r[r].name = name;
    st->r[r].line = line;
    st->r[r].result_line = 0;
    st->r[r].asks = NULL;
    st->r[r].stack_addr = 0;
    st->r[r].valued = 1;
}

/* Something destroys a register. */
static void lose_reg(Walk *w, State *st, Reg r, int line, LostBy by, const Decl *callee,
                     int counts)
{
    RegInfo *ri;

    if (r == RSP || r == REG_NONE)
        return;     /* (REG_NONE: an argument C takes on the stack) */
    ri = &st->r[r];
    mark_changed(w, st, r, line, counts);
    ri->kind = R_LOST;
    ri->line = line;
    ri->by = by;
    ri->callee = callee;
    ri->name = NULL;
    ri->name2 = NULL;
    ri->result_line = 0;
    ri->asks = NULL;
    ri->stack_addr = 0;
    ri->valued = 0;
}

/* A line borrows R as a scratch register.  WHY, for r11: what of it does.
 * When the call on the line destroys R too, the call stays the reason: no
 * other scratch register would save what R held. */
static void borrow_reg(Walk *w, State *st, Reg r, int line, LostBy by, const Decl *callee,
                       const char *why)
{
    const RegInfo *ri = &st->r[r];
    int first = ri->changed_line == 0;

    if (ri->kind == R_LOST && ri->line == line
        && (ri->by == BY_CALL || ri->by == BY_ARGS || ri->by == BY_CARRY)) {
        mark_changed(w, st, r, line, 1);
        return;
    }
    lose_reg(w, st, r, line, by, callee, 1);
    if (first && r == R11)
        st->r[r].why = why;
}

/* The registers a destroying call keeps, for the advice in a message. */
static const char *kept_by(const Decl *d)
{
    static const Reg order[] = { RBX, RBP, R12, R13, R14, R15, R8, R9, R10,
                                 RSI, RDI, RDX, RCX, RAX, R11 };
    static char buf[64];
    int i, j;

    for (i = 0; i < (int)(sizeof order / sizeof order[0]); i++) {
        Reg r = order[i];
        int used = decl_changes_reg(d, r) || (d->has_result && d->result_reg == r)
                   || (d->is_syscall && r == RAX);

        for (j = 0; j < d->nparams; j++)
            if (d->params[j].reg == r)
                used = 1;
        if (!used) {
            snprintf(buf, sizeof buf, "%s", reg_names[r]);
            return xstrdup(buf);
        }
    }
    return NULL;
}

/* ------------------------------------------------------------------ */
/* The way on which nothing writes a name                             */
/* ------------------------------------------------------------------ */

static void walk_function(Program *prog, FuncDef *f, int records);

/* What to write before, for a write that helps: nothing goes before an else if. */
static const Stmt *first_of_chain(const Stmt *s)
{
    return s->chain != NULL ? s->chain : s;
}

/* Is there an else if after the block of S?  Then its else is no one block. */
static int goes_on(const Stmt *s)
{
    return s->has_else && s->other.n == 1 && s->other.stmts[0].chain != NULL;
}

static const char *block_word(const Stmt *s)
{
    return s->kind == S_LOOP ? "loop" : s->kind == S_IF ? "if" : "jump";
}

/* "the if on line 12 is false": what follows "NAME has no value here when" */
static char *way_text(const Way *way)
{
    const Stmt *s = way->at;
    int other = way->kind == WAY_OTHER;

    switch (way->kind) {
    case WAY_FIT:
        return textf("the value does not fit, on line %d", s->line);
    case WAY_NO_ROUNDS:
        return textf("the loop on line %d runs no times", s->line);
    case WAY_BREAK:
        return textf("the break on line %d leaves the loop", s->line);
    case WAY_ROUND:
        return textf("no round of the loop on line %d has written it yet", s->line);
    default:
        break;
    }
    if (s->kind == S_IF)
        return textf("the %s on line %d is %s", s->chain != NULL ? "else if" : "if", s->line,
                     other ? "false" : "true");
    return textf("the %s on line %d %s", s->jump, s->line,
                 !other ? "does not skip its block" : s->has_else ? "goes to its else"
                 : "skips its block");
}

/* What to write, and where */
static char *way_advice(const Way *way, const char *name)
{
    const Stmt *s = way->at, *first;
    const char *word, *where;

    if (way->kind == WAY_FIT) {
        int block = way->jump->kind == S_JUMP && !way->jump->has_else;

        if (block && strcmp(way->jump->jump, "jne") == 0)
            return textf("The block of the jne on line %d runs when it does.  Make the block "
                         "the case where it does not: write je, end the block in exit, return "
                         "or trap, and put what needs %s after the block.",
                         way->jump->line, name);
        if (way->outer == NULL)
            return textf("Write %s before the fit%s.", name,
                         block ? ", or in the block of the je too" : "");
    }
    if (way->outer == NULL && way->kind != WAY_BODY && way->kind != WAY_OTHER)
        return textf("Write %s before the loop%s.", name,
                     way->kind == WAY_BREAK ? ", or before the break" : "");
    first = first_of_chain(way->outer != NULL ? way->outer : s);
    where = first->line != s->line ? textf(" on line %d", first->line) : "";
    word = way->outer != NULL ? "" : way->kind == WAY_BODY ? ", or in its block too"
           : !s->has_else ? ", or in an else" : goes_on(s) ? "" : ", or in the else too";
    return textf("Write %s before the %s%s%s.", name, block_word(first), where, word);
}

/* NAME is read, and nothing has written its register R.  The walk that finds
 * this knows no ways: a second one does, and comes to the same line. */
static void no_value(Walk *w, const State *st, Reg r, const char *name, int line)
{
    const Way *way = st->r[r].way;

    if (!w->records)
        walk_function(w->prog, w->func, 1);
    if (w->records && way == NULL)
        error_at(w->path, line, "%s has no value here\nNothing writes %s before this line.",
                 name, name);
    if (!w->records || way->kind == WAY_UNSAID || way->name == NULL
        || strcmp(way->name, name) != 0)
        error_at(w->path, line, "%s has no value here\n"
                 "Nothing writes %s before this line on at least one path to it.",
                 name, name);
    if (way->kind == WAY_FIT)
        error_at(w->path, line, "%s has no value here when %s\n"
                 "fit writes %s only when the value fits.  %s",
                 name, way_text(way), name, way_advice(way, name));
    error_at(w->path, line, "%s has no value here when %s\n"
             "Nothing writes %s on that path.  A test of another variable does not prove "
             "that the write on line %d ran.  %s",
             name, way_text(way), name, way->write, way_advice(way, name));
}

/* A name is read: its register must hold that name's value. */
static void read_name(Walk *w, State *st, Reg r, const char *name, int line)
{
    RegInfo *ri = &st->r[r];
    const char *reg = (int)r < REG_COUNT ? reg_names[r] : "its stack place";

    if (ri->kind == R_GOOD && strcmp(ri->name, name) == 0) {
        ri->result_line = 0;        /* the result has been read */
        see_asks(ri);
        return;
    }
    if (w->quiet > 0)
        return;

    if (ri->kind == R_EMPTY)
        no_value(w, st, r, name, line);

    if (ri->kind == R_GOOD) {
        if (ri->line == 0)
            error_at(w->path, line, "%s has no value here: %s holds %s\n"
                     "%s and %s are two names for %s.  It came in holding %s.",
                     name, reg, ri->name, name, ri->name, reg, ri->name);
        error_at(w->path, line, "%s was destroyed by %s on line %d\n"
                 "%s and %s are two names for %s; writing one destroys the other.",
                 name, ri->name, ri->line, name, ri->name, reg);
    }

    switch (ri->by) {
    case BY_NAME: {
        const char *other = ri->name, *other2 = ri->name2;
        int other_line = ri->line;

        if (other != NULL && strcmp(other, name) == 0) {
            other = other2;
            other_line = ri->line2;
        }
        if (other != NULL && other_line == 0)
            error_at(w->path, line, "%s has no value here on at least one path: there "
                     "%s still holds %s, which it came in with\n"
                     "%s and %s are two names for %s; writing one destroys the other.",
                     name, reg, other, name, other, reg);
        if (other == NULL)
            error_at(w->path, line, "%s has no value here on at least one path: "
                     "%s may hold another name\n"
                     "On some path to this line another name for %s was written.",
                     name, reg, reg);
        error_at(w->path, line, "%s was destroyed by %s on line %d\n"
                 "%s and %s are two names for %s; writing one destroys the other.",
                 name, other, other_line, name, other, reg);
        break;
    }
    case BY_CALL: {
        const char *keep = kept_by(ri->callee);

        if (keep != NULL)
            error_at(w->path, line, "%s is in %s, which %s on line %d destroys\n"
                     "Put it in a register %s keeps, such as %s, or preserve it first.",
                     name, reg, ri->callee->name, ri->line, ri->callee->name, keep);
        error_at(w->path, line, "%s is in %s, which %s on line %d destroys\n"
                 "Preserve it first.", name, reg, ri->callee->name, ri->line);
        break;
    }
    case BY_ARGS:
        error_at(w->path, line, "%s is in %s, which loading the arguments of %s on line %d "
                 "destroys\n"
                 "%s is where %s takes an argument.  Keep %s in another register, or "
                 "preserve it first.", name, reg, ri->callee->name, ri->line, reg,
                 ri->callee->name, name);
        break;
    case BY_SCRATCH:
        error_at(w->path, line, "%s is in %s, which the scratch work on line %d destroys\n"
                 "Name another scratch register with via on that line, or keep %s in "
                 "another register.", name, reg, ri->line, name);
        break;
    case BY_TEST:
    case BY_DECIMAL_TEST:
        error_at(w->path, line, "%s is in %s, which the scratch work on line %d destroys\n"
                 "Keep %s in another register, or use %s and a jump on line %d, which can name "
                 "another scratch register with via.", name, reg, ri->line, name,
                 ri->by == BY_TEST ? "cmp" : "ucomisd", ri->line);
        break;
    case BY_RESULT:
        error_at(w->path, line, "%s is in %s, which the scratch work on line %d destroys\n"
                 "Keep %s in another register, or keep the result of %s in a register first and "
                 "then move it: that mov can name another with via.", name, reg, ri->line, name,
                 ri->callee->name);
        break;
    case BY_CARRY:
        error_at(w->path, line, "%s is in %s, which loading the arguments of %s on line %d "
                 "uses to carry a value\n"
                 "An xmm register and a whole-number register read each other there.  "
                 "Keep %s in another register.", name, reg, ri->callee->name, ri->line, name);
        break;
    case BY_VIA:
        error_at(w->path, line, "%s is in %s, which via %s on line %d destroys\n"
                 "Name a different register with via, or keep %s in another register.",
                 name, reg, reg, ri->line, name);
        break;
    case BY_SHIFT:
        error_at(w->path, line, "%s is in %s, which the shift on line %d destroys\n"
                 "A shift by a variable puts its count in cl.  Keep %s in another "
                 "register, or keep the count in rcx.", name, reg, ri->line, name);
        break;
    case BY_DIV:
        error_at(w->path, line, "%s is in %s, which the division on line %d destroys\n"
                 "Division uses rax and rdx.  Keep %s in another register, or preserve it "
                 "first.", name, reg, ri->line, name);
        break;
    case BY_ASM:
        error_at(w->path, line, "%s is in %s, which the asm block on line %d destroys\n"
                 "The block lists %s in changes.  Keep %s in another register, or "
                 "preserve it first.", name, reg, ri->line, reg, name);
        break;
    }
}

/* The note of a stack number or pointer, or -1 when it has none. */
static int stack_slot(const Walk *w, const Place *p)
{
    if (p->kind != P_MEM || p->addr.base != AB_STACK || !p->whole)
        return -1;
    if (p->type->letter == 'a' || p->type->letter == 's')
        return -1;
    return w->slot_of[p->addr.stack];
}

static void read_place(Walk *w, State *st, const Place *p, int line);

/* An address reads the registers it is made from: the pointer, the
 * index, and whatever reaches a pointer loaded from memory. */
static void read_address(Walk *w, State *st, const Place *p, int line)
{
    if (p->kind != P_MEM)
        return;
    if (p->addr.base == AB_REG)
        read_name(w, st, p->addr.reg, p->addr.reg_name, line);
    if (p->addr.base == AB_LOAD)
        read_place(w, st, p->addr.load, line);
    if (p->addr.index != NULL)
        read_place(w, st, p->addr.index, line);
}

static void read_place(Walk *w, State *st, const Place *p, int line)
{
    int slot = stack_slot(w, p);

    if (p->kind == P_REG)
        read_name(w, st, p->reg, p->name, line);
    read_address(w, st, p, line);
    if (slot >= 0)
        read_name(w, st, (Reg)slot, p->name, line);
}

/* The registers an instruction names in a place's own address: its base,
 * and its index when that is a 64-bit register of an item of 1, 2, 4 or 8
 * bytes.  Every other index is copied into a scratch register before the
 * line's own work (lower.c, prepare_place), so it is read then. */
static void read_direct_address(Walk *w, State *st, const Place *p, int line)
{
    const Place *idx;

    if (p->kind != P_MEM)
        return;
    if (p->addr.base == AB_REG)
        read_name(w, st, p->addr.reg, p->addr.reg_name, line);
    idx = p->addr.index;
    if (idx != NULL && idx->kind == P_REG && idx->type->bits == 64 && !p->addr.odd)
        read_name(w, st, idx->reg, idx->name, line);
}

/* Writing a place.  Its address was read before the line's own work. */
static void write_place(Walk *w, State *st, const Place *p, int line)
{
    int slot = stack_slot(w, p);

    if (p->kind == P_REG)
        write_reg(w, st, p->reg, p->name, line, 1);
    if (slot >= 0)
        write_reg(w, st, (Reg)slot, p->name, line, 0);
}

/* The line that made the stack address a place holds, or 0. */
static int stack_addr_of(const Walk *w, const State *st, const Place *p)
{
    int slot = stack_slot(w, p);

    if (p->kind == P_REG)
        return st->r[p->reg].stack_addr;
    if (slot >= 0)
        return st->r[slot].stack_addr;
    return 0;
}

/* Copying a value from one place to another carries its stack address;
 * a stack address may only be stored on the stack itself (chapter 4). */
static void carry_stack_addr(Walk *w, State *st, const Place *dst, int made, int line)
{
    int slot = stack_slot(w, dst);

    if (made == 0)
        return;
    if (dst->kind == P_MEM && dst->addr.base != AB_STACK) {
        if (w->quiet == 0)
            error_at(w->path, line, "this stores an address on the stack of %s, made on "
                     "line %d, outside the stack\n"
                     "The stack is given back when %s returns, so the address would "
                     "point to nothing.  Keep it in a register or on the stack.",
                     w->decl->name, made, w->decl->name);
        return;
    }
    if (dst->kind == P_REG)
        st->r[dst->reg].stack_addr = made;
    else if (slot >= 0)
        st->r[slot].stack_addr = made;
}

/* ------------------------------------------------------------------ */
/* Where paths meet                                                   */
/* ------------------------------------------------------------------ */

static void unreachable(State *st)
{
    memset(st, 0, sizeof *st);
}

/* Where two paths meet, for the walk that keeps ways. */
typedef enum {
    MEET_SIDES,             /* past an if or a jump: a went through its block */
    MEET_TOP,               /* at a loop's top: a comes in, b comes back */
    MEET_BACK,              /* ways back to a loop's top */
    MEET_END                /* ways out of a loop */
} MeetKind;

typedef struct {
    MeetKind kind;
    const Stmt *at;
} Meeting;

static const Way way_unsaid = { WAY_UNSAID, WAY_STRONG, NULL, NULL, NULL, 0, NULL, NULL };

static int is_strong(const Way *way)
{
    return way != NULL && way->strength == WAY_STRONG;
}

static int same_way(const Way *a, const Way *b)
{
    if (a == b)
        return 1;
    return a != NULL && b != NULL && a->kind == b->kind && a->strength == b->strength
        && a->at == b->at && a->jump == b->jump && a->write == b->write && a->outer == b->outer
        && same_way(a->before, b->before)
        && (a->name == b->name
            || (a->name != NULL && b->name != NULL && strcmp(a->name, b->name) == 0));
}

static Way *new_way(WayKind kind, WayStrength strength, const Stmt *at, const char *name,
                          int write)
{
    Way *way = xmalloc(sizeof *way);

    memset(way, 0, sizeof *way);
    way->kind = kind;
    way->strength = strength;
    way->at = at;
    way->name = name;
    way->write = write;
    return way;
}

/* The one that begins first, which is around the other; NULL is none */
static const Stmt *outermost(const Stmt *a, const Stmt *b)
{
    if (a == NULL || b == NULL)
        return a != NULL ? a : b;
    a = first_of_chain(a);
    b = first_of_chain(b);
    return b->line < a->line ? b : a;
}

/* The outermost loop whose rounds may bring a value along WAY: a write in it would
 * go over that value. */
static const Stmt *carried_by(const Way *way)
{
    if (way != NULL && way->strength == WAY_CANDIDATE)
        way = way->before;
    return way != NULL && way->strength == WAY_WEAK ? outermost(way->outer, way->at) : NULL;
}

static const Way *with_outer(const Way *way, const Stmt *outer)
{
    Way *copy;

    if (way->kind == WAY_UNSAID)
        return way;
    copy = xmalloc(sizeof *copy);
    *copy = *way;
    copy->outer = outermost(way->outer, outer);
    return copy;
}

/* The way of the side that has no value, and none or a weak way so far (WAY),
 * where it meets one that NAME was written on, on line WRITE.  IS_A: it is the
 * side a of the meeting. */
static const Way *way_here(const Way *way, const Meeting *m, int is_a, const char *name,
                           int write)
{
    Way *own;

    if (m->kind == MEET_SIDES)
        own = new_way(is_a ? WAY_BODY : WAY_OTHER, WAY_STRONG, m->at, name, write);
    else if (m->kind != MEET_END || way == NULL)
        own = new_way(WAY_ROUND, WAY_WEAK, m->at, name, write);
    else
        own = new_way(way->kind, WAY_STRONG, way->at, name, write);
    own->outer = outermost(carried_by(way), m->kind == MEET_END && way != NULL ? way->outer : NULL);
    return own;
}

static int way_line(const Way *way)
{
    return way->at != NULL ? way->at->line : 0;
}

/* Of two different ways to the same place, neither with a value */
static const Way *merge_ways(const Way *a, const Way *b, const Meeting *m)
{
    const Way *known, *first;
    Way *both;

    if (same_way(a, b))
        return a;
    if (m->kind == MEET_TOP) {
        if (is_strong(a) || b == NULL)
            return a;
        if (b->kind == WAY_UNSAID)
            return b;
        return way_here(a, m, 1, b->name, b->write);
    }
    first = a == NULL || (b != NULL && way_line(b) < way_line(a)) ? b : a;
    if (is_strong(a) && is_strong(b))
        return m->kind == MEET_BACK ? first
               : with_outer(with_outer(first, m->at), first == a ? b->outer : a->outer);
    if (m->kind == MEET_BACK && (is_strong(a) || is_strong(b)))
        return is_strong(a) ? a : b;        /* only its write counts, at the top */
    if (is_strong(a) || is_strong(b)) {
        known = is_strong(a) ? a : b;
        if (known->kind == WAY_UNSAID)
            return known;
        first = way_here(known == a ? b : a, m, known == b, known->name, known->write);
        return with_outer(with_outer(first, m->at), known->outer);
    }
    if (a == NULL || b == NULL)
        return a != NULL ? a : b;
    if (a->strength != b->strength)
        return a->strength == WAY_WEAK ? a : b;
    if (a->strength == WAY_WEAK)
        return first;
    both = new_way(first->kind, WAY_CANDIDATE, first->at, NULL, 0);
    both->outer = m->at;
    both->before = a->before;
    return both;
}

/* The way of a register that is empty where A and B meet */
static const Way *meet(const RegInfo *a, const RegInfo *b, const Meeting *m)
{
    const RegInfo *empty = a->kind == R_EMPTY ? a : b, *good = empty == a ? b : a;

    if (good->kind == R_EMPTY)
        return merge_ways(a->way, b->way, m);
    if (good->kind == R_LOST)
        return &way_unsaid;
    if (is_strong(empty->way))
        return empty->way;
    if (m->kind == MEET_TOP && empty == b)
        return &way_unsaid;
    return way_here(empty->way, m, empty == a, good->name, good->line);
}

/* Is LOOP one of the first COUNT that the walk is inside? */
static int is_around(const Walk *w, const Stmt *loop, int count)
{
    int i;

    for (i = 0; i < count; i++)
        if (w->loops[i].loop == loop)
            return 1;
    return 0;
}

/* ST leaves loop number IDX, by the line BY: a break, the jump that skips the
 * loop, or the loop itself at its bottom. */
static void way_out(const Walk *w, State *st, int idx, WayKind kind, const Stmt *by)
{
    int i;

    for (i = 0; w->records && st->reachable && i < SLOTS; i++) {
        const Way *way = st->r[i].way;
        Way *out;

        if (st->r[i].kind != R_EMPTY || is_strong(way))
            continue;
        if (way != NULL && way->strength == WAY_WEAK && !is_around(w, way->at, idx)
            && kind != WAY_NO_ROUNDS) {
            if (kind == WAY_BREAK) {        /* of a loop that the break leaves */
                out = new_way(kind, WAY_STRONG, by, way->name, way->write);
                out->outer = carried_by(way);
                st->r[i].way = out;
            }
            continue;
        }
        out = new_way(kind, WAY_CANDIDATE, by, NULL, 0);
        out->before = way != NULL && way->strength == WAY_CANDIDATE ? way->before : way;
        st->r[i].way = out;
    }
}

/* After a loop: a way out that met no write says no more than before it. */
static void drop_candidates(const Walk *w, State *st)
{
    int i;

    for (i = 0; w->records && i < SLOTS; i++)
        if (st->r[i].way != NULL && st->r[i].way->strength == WAY_CANDIDATE)
            st->r[i].way = st->r[i].way->before;
}

static RegInfo merge_reg(RegInfo a, RegInfo b, const Meeting *m)
{
    RegInfo out;

    if (a.kind == R_GOOD && b.kind == R_GOOD) {
        if (strcmp(a.name, b.name) == 0) {
            out = a;
        } else {
            /* Each name was destroyed by the other on one of the paths. */
            out = a;
            out.kind = R_LOST;
            out.by = BY_NAME;
            out.name = b.name;
            out.line = b.line;
            out.name2 = a.name;
            out.line2 = a.line;
        }
    } else if (a.kind != R_GOOD) {
        out = a;            /* the path that lost it explains why */
    } else {
        out = b;
    }
    out.way = m != NULL && out.kind == R_EMPTY ? meet(&a, &b, m) : NULL;
    out.original = a.original && b.original;
    out.changed_line = a.changed_line != 0 ? a.changed_line : b.changed_line;
    out.why = a.changed_line != 0 ? a.why : b.why;      /* it goes with its line */
    /* An unread result counts only when every path has one: a restore is
     * an error only when every path to it would lose a result.  The
     * earliest of the two decides whether it came after a copy. */
    if (a.result_line != 0 && b.result_line != 0) {
        out.result_line = a.result_line;
        out.result_of = a.result_of;
        out.result_stamp = a.result_stamp < b.result_stamp ? a.result_stamp : b.result_stamp;
    } else {
        out.result_line = 0;
        out.result_of = NULL;
        out.result_stamp = 0;
    }
    out.stack_addr = a.stack_addr != 0 ? a.stack_addr : b.stack_addr;
    out.valued = a.valued && b.valued;
    out.asks = all_asks(a.asks, b.asks);
    return out;
}

static Flags merge_flags(Flags a, Flags b)
{
    if (a.setter != NULL && a.setter == b.setter) {
        a.allowed &= b.allowed;         /* jp may have widened one side */
        return a;
    }
    if (a.setter == NULL && b.setter != NULL)
        return a;
    if (b.setter == NULL && a.setter != NULL)
        return b;
    if (a.setter == NULL && b.setter == NULL) {
        a.mixed = a.mixed || b.mixed;
        return a;
    }
    a.setter = NULL;
    a.allowed = 0;
    a.lost_line = 0;
    a.mixed = 1;
    return a;
}

/* A copy of st, or one no path reaches.  What a block holds while the blocks
 * in it are walked is not on jp10's own stack: a State is 12 KB, and blocks may
 * be deep in each other. */
static State *new_state(const State *st)
{
    State *copy = xmalloc(sizeof *copy);

    if (st != NULL)
        *copy = *st;
    else
        unreachable(copy);
    return copy;
}

/* B joins A.  KIND and AT, where they meet, are for the walk that keeps ways. */
static void merge(const Walk *w, State *a, const State *b, MeetKind kind, const Stmt *at)
{
    Meeting meeting;
    int i;

    meeting.kind = kind;
    meeting.at = at;

    if (!b->reachable)
        return;
    if (!a->reachable) {
        *a = *b;
        return;
    }
    /* A copy that one path lacks is no copy at all (NULL); copies from
     * different preserve lines are MIXED. */
    for (i = 0; i < SLOTS; i++)
        a->r[i] = merge_reg(a->r[i], b->r[i], w->records ? &meeting : NULL);
    for (i = 0; i < REG_COUNT; i++) {
        if (a->saved_by[i] == NULL || b->saved_by[i] == NULL)
            a->saved_by[i] = NULL;
        else if (a->saved_by[i] != b->saved_by[i])
            a->saved_by[i] = MIXED;
        else if (a->saved_by[i] != MIXED) {
            a->saved[i] = merge_reg(a->saved[i], b->saved[i], NULL);
            if (b->saved_stamp[i] > a->saved_stamp[i])
                a->saved_stamp[i] = b->saved_stamp[i];
        }
    }
    if (a->last_plain == NULL || b->last_plain == NULL)
        a->last_plain = NULL;
    else if (a->last_plain != b->last_plain)
        a->last_plain = MIXED;
    a->flags = merge_flags(a->flags, b->flags);
}

static int same_reg(RegInfo a, RegInfo b)
{
    if (a.kind != b.kind || a.original != b.original || a.valued != b.valued
        || (a.result_line != 0) != (b.result_line != 0)
        || (a.stack_addr != 0) != (b.stack_addr != 0) || !same_asks(a.asks, b.asks))
        return 0;
    if (a.kind == R_GOOD)
        return strcmp(a.name, b.name) == 0;
    return 1;
}

static int same_ways(const State *a, const State *b)
{
    int i;

    for (i = 0; i < SLOTS; i++)
        if (a->r[i].kind == R_EMPTY && !same_way(a->r[i].way, b->r[i].way))
            return 0;
    return 1;
}

static int same_state(const State *a, const State *b)
{
    int i;

    if (a->reachable != b->reachable)
        return 0;
    if (!a->reachable)
        return 1;
    for (i = REG_COUNT; i < SLOTS; i++)
        if (!same_reg(a->r[i], b->r[i]))
            return 0;
    for (i = 0; i < REG_COUNT; i++) {
        if (!same_reg(a->r[i], b->r[i]) || a->saved_by[i] != b->saved_by[i])
            return 0;
        if (a->saved_by[i] != NULL && a->saved_by[i] != MIXED
            && !same_reg(a->saved[i], b->saved[i]))
            return 0;
    }
    return a->last_plain == b->last_plain && a->flags.setter == b->flags.setter
        && a->flags.mixed == b->flags.mixed && a->flags.allowed == b->flags.allowed;
}

/* ------------------------------------------------------------------ */
/* Flags (chapter 4)                                                  */
/* ------------------------------------------------------------------ */

static const char *const jump_names[] = {
    "je", "jne", "jz", "jnz", "jl", "jle", "jg", "jge",
    "jb", "jbe", "ja", "jae", "jo", "jno", "jp", "jnp"
};
#define NJUMPS ((int)(sizeof jump_names / sizeof jump_names[0]))
#define J_EQUAL     0x000Fu     /* je jne jz jnz */
#define J_SIGNED    0x00F0u     /* jl jle jg jge */
#define J_UNSIGNED  0x0F00u     /* jb jbe ja jae */
#define J_OVERFLOW  0x3000u     /* jo jno */
#define J_FIT       0x0003u     /* je jne */
#define J_PARITY    0xC000u     /* jp jnp: not a number (stage 8) */
#define J_ABOVE     0x0C00u     /* ja jae: safe after a decimal compare */
#define J_ORDERED   0x030Fu     /* je jne jz jnz jb jbe: safe once jp has dealt
                                   with not a number */

static unsigned jump_bit(const char *jump)
{
    int i;

    for (i = 0; i < NJUMPS; i++)
        if (strcmp(jump_names[i], jump) == 0)
            return 1u << i;
    error_plain("internal error: the register check does not know the jump %s\n"
                "This is a bug in jp10.", jump);
    return 0;
}

/* The signed jump for an unsigned one, and back: jl <-> jb ... */
static const char *other_kind(const char *jump)
{
    static const char *const pairs[][2] = {
        { "jl", "jb" }, { "jle", "jbe" }, { "jg", "ja" }, { "jge", "jae" }
    };

    size_t i;

    for (i = 0; i < sizeof pairs / sizeof pairs[0]; i++) {
        if (strcmp(pairs[i][0], jump) == 0) return pairs[i][1];
        if (strcmp(pairs[i][1], jump) == 0) return pairs[i][0];
    }
    error_plain("internal error: no signed or unsigned twin for %s\n"
                "This is a bug in jp10.", jump);
    return jump;
}

static Flags no_flags(int line, const char *by)
{
    Flags f;

    memset(&f, 0, sizeof f);
    f.lost_line = line;
    f.lost_by = by;
    return f;
}

static Flags set_by(const Stmt *s, unsigned allowed, int is_signed_value)
{
    Flags f;

    memset(&f, 0, sizeof f);
    f.setter = s;
    f.allowed = allowed;
    f.is_signed = is_signed_value;
    return f;
}

/* The flags after an instruction (chapter 4's table). */
static Flags flags_after_op(const Stmt *s, Flags in)
{
    const char *op = s->op;
    const Place *dst = &s->places[s->nops - 1];
    int sig;

    if (is_op(s, "mov") || is_op(s, "not") || is_op(s, "lea") || keeps_flags(s))
        return in;
    if (is_ucomi(s))
        return set_by(s, J_ABOVE | J_PARITY, 0);
    if (is_shift(s))
        return no_flags(s->line, op);
    if (is_op(s, "fit"))
        return set_by(s, J_FIT, 0);

    if (is_op(s, "cmp") || is_op(s, "test")) {
        const Place *a = &s->places[0], *b = &s->places[1];

        if (a->kind == P_CONST)
            sig = is_signed(b->type);
        else
            sig = is_signed(holds(a->type, b->type) ? b->type : a->type);
        return set_by(s, J_EQUAL | (sig ? J_SIGNED : J_UNSIGNED), sig);
    }

    sig = is_signed(dst->type);
    if (is_op(s, "imul")) {
        if (!sig || dst->type->bits == 8)
            return no_flags(s->line, op);
        return set_by(s, J_OVERFLOW, 1);
    }
    if (is_op(s, "inc") || is_op(s, "dec"))
        return set_by(s, J_EQUAL | (sig ? J_SIGNED | J_OVERFLOW : 0), sig);
    if (is_op(s, "add") || is_op(s, "sub") || is_op(s, "neg"))
        return set_by(s, J_EQUAL | (sig ? J_SIGNED | J_OVERFLOW : J_UNSIGNED), sig);
    if (is_op(s, "and") || is_op(s, "or") || is_op(s, "xor"))
        return set_by(s, J_EQUAL | (sig ? J_SIGNED : J_UNSIGNED), sig);
    error_plain("internal error: no flags known after %s on line %d\n"
                "This is a bug in jp10.", op, s->line);
    return in;
}

/* The flags after OP on signed or on unsigned values, and what it does with its
 * last operand, for jp10 instructions. */
void op_effects(const char *op, int nops, int is_signed_value, OpEffects *e)
{
    Type type;
    Stmt s;
    Flags in, out;

    memset(&type, 0, sizeof type);
    type.letter = is_signed_value ? 'i' : 'u';
    type.bits = 64;
    memset(&s, 0, sizeof s);
    s.kind = S_OP;
    s.op = (char *)op;
    s.nops = nops;
    s.is_div = strcmp(op, "div") == 0 || strcmp(op, "idiv") == 0;
    s.places[0].kind = s.places[1].kind = P_REG;
    s.places[0].type = s.places[1].type = &type;

    /* walk_op has the same: a division reads both and has its answers beside
     * them, and mov, lea and fit write without reading */
    e->reads = only_reads(&s) || s.is_div
        || !(writes_only(&s) || is_op(&s, "mov") || is_op(&s, "lea") || is_op(&s, "fit"));
    e->writes = !only_reads(&s) && !s.is_div;

    in = no_flags(-1, "nothing");
    out = s.is_div ? no_flags(0, op) : flags_after_op(&s, in);
    e->keeps = out.setter == NULL && out.lost_line == -1;
    e->sets = out.setter != NULL;
    e->jumps = out.setter != NULL ? out.allowed : 0;
}

/* A jump's place in jump_names, its group there, and its twin for the other
 * sign or NULL, for jp10 instructions. */
int jump_place(const char *jump)
{
    unsigned bit = jump_bit(jump);
    int i = 0;

    while ((bit >>= 1) != 0)
        i++;
    return i;
}

unsigned jump_group(char letter)
{
    static const char letters[] = "ESUOP";
    static const unsigned groups[] = { J_EQUAL, J_SIGNED, J_UNSIGNED, J_OVERFLOW, J_PARITY };
    int i = 0;

    while (letters[i] != letter)
        i++;
    return groups[i];
}

const char *jump_twin(const char *jump)
{
    return jump_bit(jump) & (J_SIGNED | J_UNSIGNED) ? other_kind(jump) : NULL;
}

/* Can this jump use the flags it finds?  If not, say why. */
static void check_jump(Walk *w, const char *jump, int line, const State *st)
{
    unsigned bit = jump_bit(jump);
    Flags f = st->flags;
    const Stmt *setter = f.setter;

    if (w->quiet > 0 || !st->reachable)
        return;

    if (setter == NULL) {
        if (f.mixed)
            error_at(w->path, line, "%s needs the flags, but different paths reach it "
                     "with different flags\n"
                     "Put a cmp or test right before the jump.", jump);
        if (f.lost_line != 0)
            error_at(w->path, line, "%s needs the flags, but %s on line %d destroyed them\n"
                     "Shifts and rotates, calls, division, 8-bit and unsigned imul, and if all destroy the "
                     "flags.  "
                     "Put a cmp or test right before the jump.", jump, f.lost_by, f.lost_line);
        error_at(w->path, line, "%s needs the flags, but nothing before it sets them\n"
                 "Put a cmp or test before the jump.", jump);
    }

    if (f.allowed & bit) {
        ((Stmt *)setter)->flags_tested = 1;     /* what it left there is used (notes.c) */
        /* --check leaves out its own overflow test where the program
         * tests overflow itself (chapter 6). */
        if (bit & J_OVERFLOW)
            ((Stmt *)setter)->overflow_used = 1;
        return;
    }

    if (is_ucomi(setter)) {
        if (bit & J_ORDERED)
            error_at(w->path, line, "%s after %s needs a jp first\n"
                     "When one of the values is not a number, %s jumps as if %s.  Put it "
                     "inside jp { ... }, or swap the two values and use ja or jae.", jump,
                     setter->op, jump, strcmp(jump, "jne") == 0 || strcmp(jump, "jnz") == 0
                     ? "they were different" : strcmp(jump, "jb") == 0 ? "it were below"
                     : strcmp(jump, "jbe") == 0 ? "it were below or the same"
                     : "they were the same");
        error_at(w->path, line, "%s cannot follow %s\n"
                 "After a decimal compare use ja or jae, which never jump when a value is "
                 "not a number; jb, jbe, je and jne after jp; and jp or jnp.", jump, setter->op);
    }
    if (bit & J_PARITY)
        error_at(w->path, line, "%s can only follow ucomisd or ucomiss\n"
                 "It says whether one of two decimals was not a number.", jump);
    if (is_op(setter, "fit"))
        error_at(w->path, line, "only je or jne can follow fit\n"
                 "je is taken when the value fitted, jne when it did not.");
    if (is_op(setter, "imul"))
        error_at(w->path, line, "only jo or jno can follow imul\n"
                 "imul sets the flags for overflow only.  Use cmp for other tests.");
    if (bit & J_OVERFLOW) {
        if ((is_op(setter, "add") || is_op(setter, "sub") || is_op(setter, "neg")
             || is_op(setter, "inc") || is_op(setter, "dec")) && !f.is_signed)
            error_at(w->path, line, "%s must follow signed arithmetic, but the %s on line %d "
                     "is on an unsigned value\n"
                     "Unsigned arithmetic wraps without overflow.  Use jb or jae for a carry "
                     "after add or sub.", jump, setter->op, setter->line);
        error_at(w->path, line, "%s must follow a signed add, sub, neg, inc, dec or imul\n"
                 "The flags here come from the %s on line %d.", jump, setter->op, setter->line);
    }
    if ((bit & J_UNSIGNED) && (is_op(setter, "inc") || is_op(setter, "dec")))
        error_at(w->path, line, "%s does not set the carry flag, so %s cannot follow it\n"
                 "Use cmp before the jump.", setter->op, jump);
    if ((is_op(setter, "inc") || is_op(setter, "dec")) && !f.is_signed)
        error_at(w->path, line, "%s after %s on an unsigned value cannot be used\n"
                 "After inc and dec on an unsigned value, only je, jne, jz and jnz "
                 "work.  Use cmp before the jump.", jump, setter->op);
    if (bit & J_UNSIGNED)
        error_at(w->path, line, "%s after %s signed values: use %s\n"
                 "%s is for unsigned values.  The flags come from the %s on line %d.",
                 jump, is_op(setter, "cmp") || is_op(setter, "test") ? "comparing" : "working on",
                 other_kind(jump), jump, setter->op, setter->line);
    error_at(w->path, line, "%s after %s unsigned values: use %s\n"
             "%s is for signed values.  The flags come from the %s on line %d.",
             jump, is_op(setter, "cmp") || is_op(setter, "test") ? "comparing" : "working on",
             other_kind(jump), jump, setter->op, setter->line);
}

/* ------------------------------------------------------------------ */
/* preserve and restore                                               */
/* ------------------------------------------------------------------ */

/* Put a register back from the copy that BY made, unless that throws away a result
 * stored after the copy was made, which nothing has read since. */
static void put_back(Walk *w, State *st, Reg r, RegInfo copy, long copy_stamp, const Stmt *by,
                     int line)
{
    RegInfo *ri = &st->r[r];

    if (ri->result_line != 0 && ri->result_stamp > copy_stamp && w->quiet == 0)
        error_at(w->path, line, "restoring %s here would throw away the result of %s "
                 "from line %d, which nothing has read\n"
                 "Read the result first, or keep it in a register this restore leaves "
                 "alone.", reg_names[r], ri->result_of, ri->result_line);
    if (w->records && copy.kind == R_EMPTY)
        copy.way = ri->kind != R_EMPTY || (ri->way != NULL && way_line(ri->way) >= by->line)
                   ? &way_unsaid : ri->way;     /* (a write after BY is undone too) */
    *ri = copy;
}

/* A preserve block's closing: put back everything it saved. */
static void close_block(Walk *w, State *st, const OpenBlock *b, int line)
{
    int i;

    for (i = 0; i < b->stmt->nsaved; i++)
        put_back(w, st, b->stmt->saved[i], b->copy[b->stmt->saved[i]], b->stamp, b->stmt,
                 line);
}

/* Leaving blocks on the way out: close every block from the innermost
 * one down to (but not including) number 'down_to'. */
static void close_blocks(Walk *w, State *st, int down_to, int line)
{
    int i;

    for (i = w->nblocks - 1; i >= down_to; i--)
        close_block(w, st, &w->blocks[i], line);
}

static void do_restore(Walk *w, State *st, Stmt *s)
{
    Reg list[REG_COUNT];
    int n = 0, i, j;
    const Stmt *from = st->last_plain;

    if (s->all || s->except) {
        if (from == NULL && w->quiet == 0)
            error_at(w->path, s->line, "there is no plain preserve line before this restore\n"
                     "restore puts back what a preserve line saved.  A preserve block "
                     "restores itself.");
        if (from == MIXED && w->quiet == 0)
            error_at(w->path, s->line, "different paths reach this restore from different "
                     "preserve lines\n"
                     "Every path must arrive with the same preserve as the latest one.  "
                     "Name the registers to restore, or move the preserve.");
        if (from == NULL || from == MIXED)
            return;
        for (i = 0; i < from->nsaved; i++) {
            int skip = 0;

            for (j = 0; j < s->nregs; j++)
                if (s->regs[j] == from->saved[i])
                    skip = 1;
            if (!skip)
                list[n++] = from->saved[i];
        }
        if (s->except && w->quiet == 0)
            for (j = 0; j < s->nregs; j++) {
                for (i = 0; i < from->nsaved; i++)
                    if (from->saved[i] == s->regs[j])
                        break;
                if (i == from->nsaved)
                    error_at(w->path, s->line, "%s was not saved by the preserve on line %d\n"
                             "restore except only leaves out registers that preserve saved.",
                             reg_names[s->regs[j]], from->line);
            }
    } else {
        for (i = 0; i < s->nregs; i++)
            list[n++] = s->regs[i];
    }

    for (i = 0; i < n; i++) {
        Reg r = list[i];
        const Stmt *by = st->saved_by[r];

        if (by == NULL || by == MIXED) {
            if (w->quiet > 0)
                continue;
            if (by == NULL)
                error_at(w->path, s->line, "%s was not preserved on every path to this line\n"
                         "Preserve it with a plain preserve line on every path first.  "
                         "A preserve block's copy cannot be restored: the block restores "
                         "itself.", reg_names[r]);
            error_at(w->path, s->line, "%s was preserved by different preserve lines on "
                     "different paths to this line\n"
                     "Every path must reach this restore from the same preserve.",
                     reg_names[r]);
        }
        s->from[r] = (Stmt *)by;
        put_back(w, st, r, st->saved[r], st->saved_stamp[r], by, s->line);
    }
}

/* ------------------------------------------------------------------ */
/* Ways out of the function                                           */
/* ------------------------------------------------------------------ */

/* At a way out: the result has a value, and every register that is not
 * in changes holds its starting value again. */
static void check_exit(Walk *w, State *st, int line, const char *where)
{
    Decl *d = w->decl;
    int i;

    if (!st->reachable)
        return;
    w->exits++;
    for (i = 0; i < REG_COUNT; i++)
        if (!st->r[i].original)
            w->all_original[i] = 0;

    if (w->quiet > 0)
        return;

    if (d->has_result && d->result_name != NULL)
        read_name(w, st, d->result_reg, d->result_name, line);
    if (d->has_result && st->r[d->result_reg].stack_addr != 0)
        error_at(w->path, line, "%s returns an address on its own stack, made on line %d\n"
                 "The stack is given back when %s returns, so the address would point "
                 "to nothing.  Put what it points to in data or buffers, or let the "
                 "caller pass a pointer.", d->name, st->r[d->result_reg].stack_addr,
                 d->name);

    for (i = 0; i < REG_COUNT; i++) {
        Reg r = (Reg)i;
        const RegInfo *ri = &st->r[i];

        if (r == RSP || ri->original || decl_changes_reg(d, r))
            continue;
        if (d->has_result && d->result_reg == r)
            continue;
        /* Only preserve and restore put a register back as far as jp10 can
         * tell: mov n, n, or a copy moved back, does not. */
        error_at(w->path, ri->changed_line, "line %d changes %s, which is not in the "
                 "changes of %s, and nothing puts %s back before %s on line %d\n"
                 "%s%sList %s in changes, or preserve it and restore it before every way out.",
                 ri->changed_line, reg_names[r], d->name, reg_names[r], where, line,
                 ri->why != NULL ? ri->why : "", ri->why != NULL ? " uses r11 as scratch.  " : "",
                 reg_names[r]);
    }
}

/* ------------------------------------------------------------------ */
/* Lines                                                              */
/* ------------------------------------------------------------------ */

static void walk_block(Walk *w, Block *b, State *st);

/* ------------------------------------------------------------------ */
/* jp10 regs: the state just before a line runs (stage 6)             */
/* ------------------------------------------------------------------ */

/*
 * While the reporting walk runs, the state just before each line is
 * written out as text and kept: jp10 regs then prints the text for the
 * line asked about, or for every line.  A line no path reaches "never
 * runs".  regs_line is -1 when nothing was asked (the usual case), 0 for
 * every line.
 */
typedef struct {
    int line;               /* the line the state is from */
    const FuncDef *func;    /* the function it is in */
    char *text;             /* what jp10 regs prints for it */
} Noted;

static int regs_line = -1;
static const Program *regs_top;     /* the program (or library) asked about */
static Noted *noted;
static int nnoted;

void regs_request(int line)
{
    regs_line = line;
}

void regs_set_top(const Program *prog)
{
    regs_top = prog;
}

static char *state_text(const Walk *w, const State *st);

/* Text that grows as it is written to, for state_text. */
typedef struct {
    char *s;
    size_t len, cap;
} Text;

static void tprintf(Text *t, const char *fmt, ...)
{
    va_list ap;
    int n;

    va_start(ap, fmt);
    n = vsnprintf(NULL, 0, fmt, ap);
    va_end(ap);
    if (t->len + (size_t)n + 1 > t->cap) {
        t->cap = (t->len + (size_t)n + 1) * 2;
        t->s = xrealloc(t->s, t->cap);
    }
    va_start(ap, fmt);
    vsnprintf(t->s + t->len, (size_t)n + 1, fmt, ap);
    va_end(ap);
    t->len += (size_t)n;
}

static void note_state(Walk *w, int line, const State *st)
{
    int i;

    /* the file asked about: the program, or a library read on its own */
    if (regs_line < 0 || w->quiet > 0 || w->prog != regs_top || line <= 0)
        return;
    for (i = 0; i < nnoted; i++)
        if (noted[i].line == line && noted[i].func == w->func)
            return;         /* the first state wins */
    noted = xrealloc(noted, (size_t)(nnoted + 1) * sizeof *noted);
    noted[nnoted].line = line;
    noted[nnoted].func = w->func;
    noted[nnoted].text = st->reachable ? state_text(w, st) : xstrdup("never\n");
    nnoted++;
}

/* ------------------------------------------------------------------ */
/* What a jump will do, in words (jp10 regs, for the editor)           */
/* ------------------------------------------------------------------ */

/*
 * The operands of the instruction on LINE, as they are written there:
 * "cmp COUNT - 1, at" gives "COUNT - 1" and "at".  A comment, and a via
 * at the end, are left out.  The words come from the compare itself,
 * never from a comment.
 */
static void written_operands(const Program *prog, int line, char *a, char *b, size_t size)
{
    const char *t = prog->src->lines[line - 1];
    char buf[1024];
    size_t n = 0;
    int depth = 0, quote = 0, comma = -1;
    size_t i;

    a[0] = b[0] = '\0';
    while (*t == ' ' || *t == '\t')
        t++;
    while (*t != '\0' && *t != ' ' && *t != '\t')
        t++;                            /* the instruction's name */
    while (*t == ' ' || *t == '\t')
        t++;
    for (; *t != '\0' && n + 1 < sizeof buf; t++) {
        if (quote != 0) {
            if (*t == '\\' && t[1] != '\0')
                buf[n++] = *t++;
            else if (*t == quote)
                quote = 0;
        } else if (*t == '\'' || *t == '"') {
            quote = *t;
        } else if (*t == '#') {
            break;
        } else if (*t == '(' || *t == '[') {
            depth++;
        } else if (*t == ')' || *t == ']') {
            depth--;
        } else if (*t == ',' && depth == 0 && comma < 0) {
            comma = (int)n;
        }
        buf[n++] = *t;
    }
    buf[n] = '\0';
    /* " via r8" at the end is not an operand */
    for (i = 0; i + 5 <= n; i++)
        if (strncmp(buf + i, " via ", 5) == 0 && (comma < 0 || (int)i > comma))
            buf[i] = '\0';
    if (comma < 0) {
        snprintf(a, size, "%s", buf);
    } else {
        buf[comma] = '\0';
        snprintf(a, size, "%s", buf);
        snprintf(b, size, "%s", buf + comma + 1);
    }
    /* trim both */
    {
        char *pp[2];
        int k;

        pp[0] = a;
        pp[1] = b;
        for (k = 0; k < 2; k++) {
            char *s0 = pp[k], *e;

            while (*s0 == ' ' || *s0 == '\t')
                memmove(s0, s0 + 1, strlen(s0));
            e = s0 + strlen(s0);
            while (e > s0 && (e[-1] == ' ' || e[-1] == '\t'))
                *--e = '\0';
        }
    }
}

static int jump_is(const char *jump, const char *a, const char *b)
{
    return strcmp(jump, a) == 0 || (b != NULL && strcmp(jump, b) == 0);
}

/* When JUMP is taken, after the flags SETTER made: "fd is 0 or more". */
static void jump_condition(const Program *prog, const Stmt *setter, const char *jump,
                           char *out, size_t size)
{
    char a[1024], b[1024];
    const char *op = setter->op;
    const char *subject;

    written_operands(prog, setter->line, a, b, sizeof a);
    subject = b[0] != '\0' ? b : a;     /* what the flags are about */

    if (jump_is(jump, "jo", NULL) || jump_is(jump, "jno", NULL)) {
        snprintf(out, size, "the %s on line %d %s", op, setter->line,
                 jump[1] == 'o' ? "overflowed" : "did not overflow");
        return;
    }
    if (strcmp(op, "fit") == 0) {
        snprintf(out, size, "%s %s in %s", a, jump_is(jump, "je", NULL) ? "fitted" : "did not fit",
                 b);
        return;
    }
    if (jump_is(jump, "jp", NULL) || jump_is(jump, "jnp", NULL)) {
        if (strcmp(a, b) == 0)          /* ucomisd v, v: is v a number? */
            snprintf(out, size, jump[1] == 'p' ? "%s is not a number" : "%s is a number", a);
        else
            snprintf(out, size, jump[1] == 'p' ? "%s or %s is not a number"
                     : "%s and %s are both numbers", b, a);
        return;
    }
    if (strcmp(op, "cmp") == 0 || strcmp(op, "ucomisd") == 0 || strcmp(op, "ucomiss") == 0) {
        /* cmp A, B: B compared with A */
        if (jump_is(jump, "je", "jz"))        snprintf(out, size, "%s is %s", b, a);
        else if (jump_is(jump, "jne", "jnz")) snprintf(out, size, "%s is not %s", b, a);
        else if (jump_is(jump, "jl", NULL))   snprintf(out, size, "%s is less than %s", b, a);
        else if (jump_is(jump, "jle", NULL))  snprintf(out, size, "%s is %s or less", b, a);
        else if (jump_is(jump, "jg", NULL))   snprintf(out, size, "%s is more than %s", b, a);
        else if (jump_is(jump, "jge", NULL))  snprintf(out, size, "%s is %s or more", b, a);
        else if (jump_is(jump, "jb", NULL))   snprintf(out, size, "%s is below %s", b, a);
        else if (jump_is(jump, "jbe", NULL))  snprintf(out, size, "%s is %s or below", b, a);
        else if (jump_is(jump, "ja", NULL))   snprintf(out, size, "%s is above %s", b, a);
        else                                  snprintf(out, size, "%s is %s or above", b, a);
        return;
    }
    if (strcmp(op, "test") == 0) {
        if (jump_is(jump, "je", "jz"))
            snprintf(out, size, "%s has none of the bits of %s", b, a);
        else if (jump_is(jump, "jne", "jnz"))
            snprintf(out, size, "%s has some of the bits of %s", b, a);
        else if (jump_is(jump, "jl", NULL) || jump_is(jump, "jge", NULL)
                 || jump_is(jump, "jg", NULL) || jump_is(jump, "jle", NULL)) {
            const char *rel = jump_is(jump, "jl", NULL) ? "is less than 0"
                            : jump_is(jump, "jge", NULL) ? "is 0 or more"
                            : jump_is(jump, "jg", NULL) ? "is more than 0" : "is 0 or less";
            snprintf(out, size, "%s, keeping only the bits of %s, %s", b, a, rel);
        } else if (jump_is(jump, "ja", NULL) || jump_is(jump, "jbe", NULL)) {
            snprintf(out, size, "%s has %s of the bits of %s", b,
                     jump_is(jump, "ja", NULL) ? "some" : "none", a);
        } else {
            snprintf(out, size, "%s", jump_is(jump, "jae", NULL) ? "always" : "never");
        }
        return;
    }
    /* sub A, B and add A, B: below and above are about the carry */
    if ((strcmp(op, "sub") == 0 || strcmp(op, "add") == 0)
        && (jump_is(jump, "jb", NULL) || jump_is(jump, "jae", NULL)
            || jump_is(jump, "ja", NULL) || jump_is(jump, "jbe", NULL))) {
        if (strcmp(op, "sub") == 0) {
            const char *rel = jump_is(jump, "jb", NULL) ? "below" : jump_is(jump, "jae", NULL)
                              ? "the same or above" : jump_is(jump, "ja", NULL) ? "above"
                              : "the same or below";
            snprintf(out, size, "%s was %s %s before line %d took it away", b, rel, a,
                     setter->line);
        } else {
            snprintf(out, size, "the add on line %d %s", setter->line,
                     jump_is(jump, "jb", NULL) ? "went past the top and wrapped round"
                     : jump_is(jump, "jae", NULL) ? "did not go past the top"
                     : jump_is(jump, "ja", NULL) ? "did not wrap round, and gave more than 0"
                     : "wrapped round, or gave 0");
        }
        return;
    }
    /* and, or, xor: no carry */
    if ((strcmp(op, "and") == 0 || strcmp(op, "or") == 0 || strcmp(op, "xor") == 0)
        && (jump_is(jump, "jb", NULL) || jump_is(jump, "jae", NULL))) {
        snprintf(out, size, "%s", jump_is(jump, "jae", NULL) ? "always" : "never");
        return;
    }
    /* Everything else is about the result it left: add, sub, and, or,
     * xor, neg, inc, dec. */
    if (jump_is(jump, "je", "jz"))        snprintf(out, size, "%s is 0", subject);
    else if (jump_is(jump, "jne", "jnz")) snprintf(out, size, "%s is not 0", subject);
    else if (jump_is(jump, "jl", NULL))   snprintf(out, size, "%s is less than 0", subject);
    else if (jump_is(jump, "jle", NULL))  snprintf(out, size, "%s is 0 or less", subject);
    else if (jump_is(jump, "jg", NULL))   snprintf(out, size, "%s is more than 0", subject);
    else if (jump_is(jump, "jge", NULL))  snprintf(out, size, "%s is 0 or more", subject);
    else if (jump_is(jump, "ja", NULL))   snprintf(out, size, "%s is not 0", subject);
    else                                  snprintf(out, size, "%s is 0", subject);
}

/* Lines FROM to TO in words: "line 41" or "lines 41-44". */
static void lines_text(int from, int to, char *out, size_t size)
{
    if (to <= from)
        snprintf(out, size, "line %d", from);
    else
        snprintf(out, size, "lines %d-%d", from, to);
}

/* The lines a block's own statements are on: from its first to the line
 * before its }, or its own line when it is all on one. */
static void block_lines(const Block *b, int open_line, char *out, size_t size)
{
    int first = b->n > 0 ? b->stmts[0].line : open_line;
    int last = b->close_line > first ? b->close_line - 1 : first;

    if (b->close_line == open_line) {
        snprintf(out, size, "the rest of line %d", open_line);
        return;
    }
    lines_text(first, last, out, size);
}

/*
 * Add what the jump on LINE will do to the note jp10 regs prints there:
 * "jump\tjge: skips lines 41-44 when fd is 0 or more".  WHERE says what
 * the taken jump does, such as "skips lines 41-44".  Only when the flags
 * are set by one line on every path; otherwise the check refuses the
 * jump anyway.
 */
static void note_jump(Walk *w, int line, const State *st, const char *jump, const char *where)
{
    char cond[2400];
    int i;

    if (regs_line < 0 || w->quiet > 0 || w->prog != regs_top || !st->reachable)
        return;
    if (st->flags.setter == NULL || st->flags.mixed)
        return;
    for (i = 0; i < nnoted; i++) {
        Noted *n = &noted[i];
        Text t = { NULL, 0, 0 };

        if (n->line != line || n->func != w->func)
            continue;
        if (strstr(n->text, "jump\t") != NULL)
            return;             /* the first one wins */
        jump_condition(w->prog, st->flags.setter, jump, cond, sizeof cond);
        tprintf(&t, "%sjump\t%s: %s when %s\n", n->text, jump, where, cond);
        n->text = t.s;
        return;
    }
}

/* Why a register was destroyed, in words. */
static const char *lost_reason(const RegInfo *ri)
{
    static char buf[200];

    switch (ri->by) {
    case BY_CALL:
        snprintf(buf, sizeof buf, "%s", ri->callee != NULL ? ri->callee->name : "a call");
        break;
    case BY_ARGS:
        snprintf(buf, sizeof buf, "the arguments of %s", ri->callee->name);
        break;
    case BY_SCRATCH:
    case BY_TEST:
    case BY_DECIMAL_TEST:
    case BY_RESULT:  snprintf(buf, sizeof buf, "the scratch work"); break;
    case BY_VIA:     snprintf(buf, sizeof buf, "via"); break;
    case BY_SHIFT:   snprintf(buf, sizeof buf, "a shift by a variable"); break;
    case BY_ASM:     snprintf(buf, sizeof buf, "the asm block"); break;
    case BY_DIV:     snprintf(buf, sizeof buf, "the division"); break;
    case BY_CARRY:
        snprintf(buf, sizeof buf, "carrying an argument of %s", ri->callee->name);
        break;
    case BY_NAME:
        if (ri->name2 != NULL)
            snprintf(buf, sizeof buf, "%s or %s, on some paths", ri->name, ri->name2);
        else
            snprintf(buf, sizeof buf, "%s", ri->name != NULL ? ri->name : "another name");
        break;
    }
    return xstrdup(buf);
}

/* One note: its state, the line, and why. */
static void print_note(Text *out, const RegInfo *ri)
{
    if (ri->kind == R_GOOD)
        tprintf(out, "\tgood\t%d\t%s", ri->line, ri->line == 0 ? "argument" : "");
    else if (ri->kind == R_EMPTY)
        tprintf(out, "\tempty\t0\t");
    else
        tprintf(out, "\tdestroyed\t%d\t%s", ri->line, lost_reason(ri));
}

/* The names a register has in the function, and the type of the one
 * that holds its value (or of the first, when none does). */
static void reg_names_of(const FuncDef *f, Reg r, const RegInfo *ri, char *names, size_t size,
                         const char **type)
{
    const Decl *d = f->decl;
    int i;

    names[0] = '\0';
    *type = NULL;
#define ADD_NAME(n, t) do {                                                     \
        size_t len = strlen(names);                                          \
        if (ri->kind == R_GOOD && ri->name != NULL && strcmp(ri->name, n) == 0)  \
            *type = type_text(t);                                              \
        if (*type == NULL && names[0] == '\0')                                  \
            *type = type_text(t);                                              \
        snprintf(names + len, size - len, "%s%s", len ? "/" : "", n);          \
    } while (0)
    for (i = 0; i < d->nparams; i++)
        if (d->params[i].reg == r)
            ADD_NAME(d->params[i].name, d->params[i].type);
    if (d->has_result && d->result_name != NULL && d->result_reg == r)
        ADD_NAME(d->result_name, d->result_type);
    for (i = 0; i < f->nregs; i++)
        if (f->regs[i].reg == r)
            ADD_NAME(f->regs[i].name, f->regs[i].type);
#undef ADD_NAME
    if (names[0] == '\0')
        snprintf(names, size, "-");
}

/* A statement no path reaches, and everything inside it. */
static void note_never(Walk *w, const Stmt *s)
{
    static State none;
    int i;

    note_state(w, s->line, &none);
    for (i = 0; i < s->body.n; i++)
        note_never(w, &s->body.stmts[i]);
    for (i = 0; i < s->other.n; i++)
        note_never(w, &s->other.stmts[i]);
    if (s->body.close_line > 0)
        note_state(w, s->body.close_line, &none);
    if (s->other.close_line > 0)
        note_state(w, s->other.close_line, &none);
}

/* A block, and the state at its closing }. */
static void walk_body(Walk *w, Block *b, State *st)
{
    walk_block(w, b, st);
    if (b->close_line > 0)
        note_state(w, b->close_line, st);
}

static void lose_scratch(Walk *w, State *st, const Stmt *s)
{
    int i;

    for (i = 0; i < s->nscratch; i++)
        if (s->scratch[i] != REG_NONE)
            borrow_reg(w, st, s->scratch[i], s->line,
                       s->kind == S_CALL ? BY_RESULT : s->scratch[i] == s->via ? BY_VIA
                       : BY_SCRATCH, s->kind == S_CALL ? s->decl : NULL,
                       s->scratch[i] == R11 ? why_r11(s) : NULL);
    if (s->xscratch != REG_NONE)        /* xmm15, or via xmm3 (stage 8) */
        lose_reg(w, st, s->xscratch, s->line,
                 s->xscratch == s->via ? BY_VIA : BY_SCRATCH, NULL, 1);
}

/* Does reaching this place count items of an odd size?  The imul that
 * finds the bytes destroys the flags (chapter 4). */
static int place_odd(const Place *p)
{
    if (p->kind != P_MEM)
        return 0;
    if (p->addr.index != NULL && p->addr.odd)
        return 1;
    return p->addr.base == AB_LOAD && place_odd(p->addr.load);
}

static int stmt_odd(const Stmt *s)
{
    int i;

    for (i = 0; i < s->nops; i++)
        if (place_odd(&s->places[i]))
            return 1;
    return 0;
}

/* lea PLACE, p: reads only the registers of the address. */
static void walk_lea(Walk *w, State *st, Stmt *s)
{
    Place *a = &s->places[0], *b = &s->places[1];
    int slot = stack_slot(w, a), made = 0;

    read_address(w, st, a, s->line);
    if (slot >= 0) {
        /* Taking the address of a stack number or pointer (chapter 5):
         * into a reads pointer it must have a value; into any other
         * pointer, other code may fill it in, so it counts as holding
         * one from here on. */
        if (b->type->reads)
            read_name(w, st, (Reg)slot, a->name, s->line);
        else if (st->r[slot].kind != R_GOOD)
            write_reg(w, st, (Reg)slot, a->name, s->line, 0);
    }
    if (a->addr.base == AB_STACK)
        made = s->line;
    else if (a->addr.base == AB_REG)
        made = st->r[a->addr.reg].stack_addr;
    if (b->kind == P_MEM)
        read_address(w, st, b, s->line);
    lose_scratch(w, st, s);
    write_place(w, st, b, s->line);
    carry_stack_addr(w, st, b, made, s->line);
}

/* div and idiv: they read both values, destroy rax, rdx and the scratch
 * registers, and write the answers they keep (chapter 4). */
static void walk_div(Walk *w, State *st, Stmt *s)
{
    int i;

    read_place(w, st, &s->places[0], s->line);
    read_place(w, st, &s->places[1], s->line);
    lose_scratch(w, st, s);
    lose_reg(w, st, RAX, s->line, BY_DIV, NULL, 1);
    lose_reg(w, st, RDX, s->line, BY_DIV, NULL, 1);
    for (i = 0; i < 2; i++)
        if (s->has_answer[i])
            read_address(w, st, &s->answers[i], s->line);
    for (i = 0; i < 2; i++)
        if (s->has_answer[i])
            write_place(w, st, &s->answers[i], s->line);
    st->flags = no_flags(s->line, s->op);
}

static void walk_op(Walk *w, State *st, Stmt *s)
{
    Place *a = &s->places[0], *b = &s->places[1];
    int line = s->line;

    if (s->is_div) {
        walk_div(w, st, s);
        return;
    }
    if (is_op(s, "lea")) {
        walk_lea(w, st, s);
    } else if (s->nops == 1) {
        if (!is_op(s, "inc") && !is_op(s, "dec") && !is_op(s, "neg") && !is_op(s, "not"))
            error_plain("internal error: %s on line %d has one operand, and the register "
                        "check does not know it\nThis is a bug in jp10.", s->op, line);
        read_place(w, st, a, line);
        lose_scratch(w, st, s);
        write_place(w, st, a, line);
    } else if (is_op(s, "mov")) {
        int made;

        read_place(w, st, a, line);
        made = a->kind == P_CONST ? 0 : stack_addr_of(w, st, a);
        read_address(w, st, b, line);
        lose_scratch(w, st, s);
        write_place(w, st, b, line);
        carry_stack_addr(w, st, b, made, line);
    } else if (only_reads(s)) {
        read_place(w, st, a, line);
        read_place(w, st, b, line);
        lose_scratch(w, st, s);
    } else if (writes_only(s)) {
        /* sqrtsd and the conversions: b is only written */
        read_place(w, st, a, line);
        read_address(w, st, b, line);
        lose_scratch(w, st, s);
        write_place(w, st, b, line);
    } else if (is_shift(s)) {
        /* The address is worked out before a variable count goes in cl,
         * and rcx is lost after the line as for any instruction that
         * destroys a register; only a register the shift itself names in
         * its address is read after cl is written. */
        read_place(w, st, a, line);
        read_place(w, st, b, line);
        if (a->kind != P_CONST && !(a->kind == P_REG && a->reg == RCX)) {
            lose_reg(w, st, RCX, line, BY_SHIFT, NULL, 1);
            read_direct_address(w, st, b, line);
        }
        lose_scratch(w, st, s);
        write_place(w, st, b, line);
    } else if (is_op(s, "fit")) {
        read_place(w, st, a, line);
        read_address(w, st, b, line);
        lose_scratch(w, st, s);
        /* The destination is written only when the value fits: the jump
         * that must follow decides which path that is. */
        w->fit_pending = 1;
        w->fit_old = *st;
        write_place(w, st, b, line);
    } else {
        /* add, sub, and, or, xor, imul, and decimal arithmetic: b is read
         * and written */
        int made;

        if (!is_op(s, "add") && !is_op(s, "sub") && !is_op(s, "and") && !is_op(s, "or")
            && !is_op(s, "xor") && !is_op(s, "imul") && !keeps_flags(s))
            error_plain("internal error: the register check does not know %s on line %d\n"
                        "This is a bug in jp10.", s->op, line);

        read_place(w, st, a, line);
        read_place(w, st, b, line);
        made = stack_addr_of(w, st, b);     /* stepping a pointer keeps it */
        lose_scratch(w, st, s);
        /* An 8-bit imul widens a source register in place: the value
         * stays, but the register no longer holds its starting bits. */
        if (is_op(s, "imul") && b->type->bits == 8 && a->kind == P_REG)
            mark_changed(w, st, a->reg, line, 1);
        write_place(w, st, b, line);
        carry_stack_addr(w, st, b, made, line);
    }
    if (stmt_odd(s))
        st->flags = no_flags(line, "the index of an odd-sized item");
    st->flags = flags_after_op(s, st->flags);
}

/* An asm block (chapter 5): what it reads must hold values; what it
 * changes is destroyed; the register in returns holds its one name. */
static void walk_asm(Walk *w, State *st, Stmt *s)
{
    const Decl *d = s->asm_decl;
    int i;

    for (i = 0; i < d->nreads; i++) {
        RegInfo *ri = &st->r[d->reads[i]];

        if (ri->valued) {
            ri->result_line = 0;
            see_asks(ri);
            continue;
        }
        if (w->quiet > 0)
            continue;
        if (ri->kind == R_EMPTY || ri->by == BY_NAME)
            error_at(w->path, s->line, "the asm block reads %s, which has no value here\n"
                     "Nothing writes %s before this line on at least one path to it.",
                     reg_names[d->reads[i]], reg_names[d->reads[i]]);
        error_at(w->path, s->line, "the asm block reads %s, which has no value here: "
                 "line %d destroyed it\n"
                 "Write %s again before the block.", reg_names[d->reads[i]], ri->line,
                 reg_names[d->reads[i]]);
    }
    for (i = 0; i < d->nchanges; i++)
        lose_reg(w, st, d->changes[i], s->line, BY_ASM, NULL, 1);
    if (d->has_result)
        write_reg(w, st, d->result_reg, s->asm_result_name, s->line, 1);
    st->flags = no_flags(s->line, "the asm block");
}

static void walk_test(Walk *w, State *st, Cond *c)
{
    int i;

    if (c->kind != C_TEST) {
        for (i = 0; i < c->nkids; i++)
            walk_test(w, st, c->kids[i]);
        return;
    }
    /* First the call: it may destroy what the other side needs.  Its own
     * result has no name, and nothing comes between it and the compare. */
    for (i = 0; i < 2; i++)
        if (c->call[i] != NULL) {
            walk_block(w, c->call[i], st);
            c->call[i]->stmts[0].asked = 2;
        }
    if (c->call[0] == NULL)
        read_place(w, st, &c->pleft, c->line);
    if (c->call[1] == NULL)
        read_place(w, st, &c->pright, c->line);
    /* A call in a later test may take an argument from them. */
    if (c->takes_r11)
        borrow_reg(w, st, R11, c->line, c->is_decimal ? BY_DECIMAL_TEST : BY_TEST, NULL,
                   why_test_r11(c));
    if (c->takes_xmm15)
        borrow_reg(w, st, XMM15, c->line, BY_DECIMAL_TEST, NULL, NULL);
}

static void walk_call(Walk *w, State *st, Stmt *s)
{
    const Decl *d = s->decl;
    int line = s->line, i;
    /* In a call inside its group, the changes list alone says nothing about
     * what is changed.  Loading the arguments is work of its own. */
    int counts = !in_group(w->func, d);
    Reg dest_reg = (s->has_dest && s->dest_place.kind == P_REG) ? s->dest_place.reg : REG_NONE;

    /* Every argument is read before any parameter register is written. */
    for (i = 0; i < d->nparams; i++) {
        if (s->values[i].kind == V_PLACE)
            read_place(w, st, &s->values[i].place, line);
        if (s->values[i].kind == V_ADDRESS)
            read_address(w, st, &s->values[i].place, line);
    }

    /* A circle between an xmm and a whole-number register carries one
     * value through r11. */
    if (s->carry_r11)
        borrow_reg(w, st, R11, line, BY_CARRY, d,
                   "Loading arguments that read each other in a circle");

    /* Loading the parameter registers. */
    for (i = 0; i < d->nparams; i++) {
        const Value *v = &s->values[i];
        Reg p = d->params[i].reg;

        if (v->kind == V_PLACE && v->place.kind == P_REG && v->place.reg == p) {
            /* The argument is already there, under the caller's own name.
             * Extending it in place still changes the register. */
            if (v->place.type->bits < d->params[i].type->bits)
                mark_changed(w, st, p, line, 1);
            continue;
        }
        lose_reg(w, st, p, line, BY_ARGS, d, 1);
    }
    if (d->is_syscall)
        lose_reg(w, st, RAX, line, BY_CALL, d, 1);    /* the number, last */

    if (d->never_returns) {
        unreachable(st);
        return;
    }

    /* What the call changes. */
    if (!counts)
        add_group_call(&w->func->reg_calls, &w->func->nreg_calls, d->def);
    for (i = 0; i < d->nchanges; i++)
        lose_reg(w, st, d->changes[i], line, BY_CALL, d, counts);
    if (d->has_result) {
        if (dest_reg == d->result_reg) {
            write_reg(w, st, dest_reg, s->dest_place.name, line, 1);
        } else {
            lose_reg(w, st, d->result_reg, line, BY_CALL, d, 1);
            /* The address it goes to is made after the call. */
            if (s->has_dest)
                read_address(w, st, &s->dest_place, line);
            /* Moving the result where it goes may need r11. */
            lose_scratch(w, st, s);
            if (s->has_dest)
                write_place(w, st, &s->dest_place, line);
        }
        if (dest_reg != REG_NONE) {
            st->r[dest_reg].result_line = line;
            st->r[dest_reg].result_of = d->name;
            st->r[dest_reg].result_stamp = ++w->stamp;
        }
    }
    /* Is the result of an ask looked at?  In memory nothing follows it, and
     * a return hands it on. */
    if (s->is_ask && s->asked == 0)
        s->asked = s->dropped || (s->has_dest && (dest_reg == REG_NONE
                                                  || s->dest.kind == A_RESULT)) ? 2 : 1;
    if (s->is_ask && s->asked == 1 && dest_reg != REG_NONE) {
        AskSet *one = new_asks(1);

        one->ask[one->n++] = s;
        st->r[dest_reg].asks = one;
    }
    st->flags = no_flags(line, "the call");
}

static LoopState *loop_state(Walk *w, const Stmt *loop)
{
    int i;

    for (i = w->nloops - 1; i >= 0; i--)
        if (w->loops[i].loop == loop)
            return &w->loops[i];
    return NULL;
}

/* What the fit SETTER writes has no value where the value did not fit. */
static void did_not_fit(Walk *w, const Stmt *setter, const Stmt *by)
{
    const Place *dst = &setter->places[1];
    int slot = dst->kind == P_REG ? (int)dst->reg : stack_slot(w, dst);
    RegInfo *ri;
    Way *way;

    if (slot < 0)
        return;
    ri = &w->fit_old.r[slot];
    if (ri->kind != R_EMPTY || is_strong(ri->way))
        return;
    way = new_way(WAY_FIT, WAY_STRONG, setter, dst->name, setter->line);
    way->jump = by;
    way->outer = carried_by(ri->way);
    ri->way = way;
}

/*
 * The notes on the two sides of a jump.  Usually both are the same, but
 * straight after fit the path where the value fitted has the destination
 * written and the other does not.  BY is the line of the jump.
 */
static void jump_sides(Walk *w, const Stmt *by, State *fall, State *taken)
{
    const Stmt *setter = fall->flags.setter;
    const char *jump = by->jump;

    *taken = *fall;
    /* After a decimal compare, the side where both values are numbers may
     * use je, jne, jb and jbe too (stage 8). */
    if (setter != NULL && is_ucomi(setter)) {
        if (strcmp(jump, "jp") == 0)
            fall->flags.allowed |= J_ORDERED;
        else if (strcmp(jump, "jnp") == 0)
            taken->flags.allowed |= J_ORDERED;
    }
    if (w->fit_pending) {
        Flags flags = fall->flags;

        w->fit_pending = 0;
        if (w->records)
            did_not_fit(w, setter, by);
        if (strcmp(jump, "je") == 0)
            *fall = w->fit_old;         /* je is taken when it fitted */
        else
            *taken = w->fit_old;        /* jne is taken when it did not */
        fall->flags = flags;
        taken->flags = flags;
    }
}

/*
 * A loop inside another is walked again for each pass over the outer one, and a
 * loop inside that one for each of those: every level would double the work.  So
 * a loop entered as it was before starts from the notes it ended with then, and
 * one pass is enough.  Everything a message can say has to be equal.
 */
static int same_text(const char *a, const char *b)
{
    return a == b || (a != NULL && b != NULL && strcmp(a, b) == 0);
}

static int equal_reg(const RegInfo *a, const RegInfo *b)
{
    return a->kind == b->kind && same_text(a->name, b->name) && same_text(a->name2, b->name2)
        && a->line == b->line && a->line2 == b->line2 && a->by == b->by
        && a->callee == b->callee && a->original == b->original
        && a->changed_line == b->changed_line && same_text(a->why, b->why)
        && a->result_line == b->result_line
        && same_text(a->result_of, b->result_of) && a->stack_addr == b->stack_addr
        && a->valued == b->valued && (a->kind != R_EMPTY || same_way(a->way, b->way))
        && same_asks(a->asks, b->asks);      /* (the stamps: see start_settled) */
}

static int equal_state(const State *a, const State *b)
{
    int i;

    if (a->reachable != b->reachable || a->last_plain != b->last_plain
        || a->flags.setter != b->flags.setter || a->flags.allowed != b->flags.allowed
        || a->flags.is_signed != b->flags.is_signed || a->flags.mixed != b->flags.mixed
        || a->flags.lost_line != b->flags.lost_line
        || !same_text(a->flags.lost_by, b->flags.lost_by))
        return 0;
    for (i = 0; i < SLOTS; i++)
        if (!equal_reg(&a->r[i], &b->r[i]))
            return 0;
    for (i = 0; i < REG_COUNT; i++)
        if (a->saved_by[i] != b->saved_by[i] || !equal_reg(&a->saved[i], &b->saved[i]))
            return 0;
    return 1;
}

/* The notes S ended with when it was entered as ENTRY says, into TOP.  0 if it
 * was not.  The stamps are of that time: a result or copy that came in with
 * ENTRY has the stamp it came with now, and a copy made in the loop a new one. */
static int start_settled(Walk *w, const Stmt *s, const State *entry, State *top)
{
    const Settled *was = NULL;
    int i;

    for (i = 0; i < w->nsettled && was == NULL; i++)
        if (w->settled[i]->loop == s && equal_state(&w->settled[i]->entry, entry))
            was = w->settled[i];
    if (was == NULL)
        return 0;
    *top = was->top;
    for (i = 0; i < SLOTS; i++)
        top->r[i].result_stamp = entry->r[i].result_stamp;
    for (i = 0; i < REG_COUNT; i++) {
        top->saved[i].result_stamp = entry->saved[i].result_stamp;
        if (was->top.saved_stamp[i] == was->entry.saved_stamp[i])
            top->saved_stamp[i] = entry->saved_stamp[i];
        else
            top->saved_stamp[i] = ++w->stamp;
    }
    return 1;
}

static void keep_settled(Walk *w, const Stmt *s, const State *entry, const State *top)
{
    Settled *one;

    if (w->nsettled < MAX_SETTLED) {
        w->settled = grow_one(w->settled, (size_t)w->nsettled, sizeof *w->settled);
        one = w->settled[w->nsettled++] = xmalloc(sizeof *one);
    } else {
        one = w->settled[w->oldest];
        w->oldest = (w->oldest + 1) % MAX_SETTLED;
    }
    one->loop = s;
    one->entry = *entry;
    one->top = *top;
}

/* Passes over a loop whose notes have settled, for its ways to settle too */
#define MOST_EXTRA 10

static void walk_loop(Walk *w, Stmt *s, State *st)
{
    State *taken = new_state(NULL), *fall = new_state(st), *end = new_state(NULL);
    State *last = new_state(NULL), *top;
    int idx, known, extra = 0;

    if (s->jump != NULL) {
        char where[200], lines[100];

        block_lines(&s->body, s->line, lines, sizeof lines);
        snprintf(where, sizeof where, "skips the loop, %s,", lines);
        note_jump(w, s->line, st, s->jump, where);
        check_jump(w, s->jump, s->line, st);
        jump_sides(w, s, fall, taken);
    }

    w->loops = xrealloc(w->loops, (w->nloops + 1) * sizeof *w->loops);
    idx = w->nloops++;
    w->loops[idx].loop = s;
    w->loops[idx].nblocks = w->nblocks;

    /* Walk the loop until the notes at its first line stop changing.  Those of a
     * loop that is known have stopped: only the pass that reports is left then,
     * or in the notes of a loop around this one a single pass, for what it leaves. */
    top = new_state(fall);
    known = idx > 0 && start_settled(w, s, fall, top);
    w->quiet++;
    while (!known || w->quiet > 1) {
        unreachable(&w->loops[idx].breaks);
        unreachable(&w->loops[idx].continues);
        *st = *top;
        walk_block(w, &s->body, st);
        *last = *st;
        merge(w, st, &w->loops[idx].continues, MEET_BACK, s);
        *end = *st;
        *st = *fall;
        merge(w, st, end, MEET_TOP, s);
        if (same_state(st, top) && (!w->records || same_ways(st, top) || ++extra > MOST_EXTRA))
            break;
        *top = *st;
    }
    w->quiet--;
    if (idx > 0 && !known)
        keep_settled(w, s, fall, top);

    /* Once more, reporting what it finds.  In the notes of a loop around this
     * one there is nothing to report, and the last pass had the same answer. */
    *st = *last;
    if (w->quiet == 0) {
        unreachable(&w->loops[idx].breaks);
        unreachable(&w->loops[idx].continues);
        *st = *top;
        walk_body(w, &s->body, st);
    }
    if (s->bottom != NULL) {
        char where[100];

        snprintf(where, sizeof where, "goes back to line %d",
                 s->body.n > 0 ? s->body.stmts[0].line : s->line);
        note_jump(w, s->body.close_line, st, s->bottom, where);
        check_jump(w, s->bottom, s->body.close_line, st);
    }

    *end = *st;
    *st = w->loops[idx].breaks;
    way_out(w, taken, idx, WAY_NO_ROUNDS, s);
    merge(w, st, taken, MEET_END, s);   /* the jump at the top skipped it */
    if (s->bottom != NULL) {
        way_out(w, end, idx, WAY_ROUND, s);
        merge(w, st, end, MEET_END, s); /* the jump at the bottom was not taken */
    }
    drop_candidates(w, st);
    w->nloops--;
    free(taken);
    free(fall);
    free(end);
    free(last);
    free(top);
}

/* The body of a jump or an if, and its else, or what goes past: from taken,
 * which it frees.  The else goes first: of two mistakes, its is the one shown,
 * and self/check does the same. */
static void walk_sides(Walk *w, Stmt *s, State *st, State *taken)
{
    if (s->has_else) {
        Stmt *inner = s->other.n == 1 ? &s->other.stmts[0] : NULL;

        if (inner != NULL && inner->kind == S_IF && inner->line == s->else_line)
            inner->chain = first_of_chain(s);
        walk_body(w, &s->other, taken);
    }
    walk_body(w, &s->body, st);
    merge(w, st, taken, MEET_SIDES, s);
    free(taken);
}

static void walk_stmt(Walk *w, Stmt *s, State *st)
{
    int i;

    note_state(w, s->line, st);

    switch (s->kind) {
    case S_CALL:
        walk_call(w, st, s);
        return;

    case S_OP:
        walk_op(w, st, s);
        return;

    case S_ASM:
        walk_asm(w, st, s);
        return;

    case S_PRINT:
        walk_block(w, &s->body, st);
        return;

    case S_JUMP: {
        State *taken = new_state(NULL);
        char where[200], lines[100];

        if (s->has_else) {
            int first = s->other.n > 0 ? s->other.stmts[0].line : s->else_line;

            snprintf(where, sizeof where, "goes to the else, line %d,", first);
        } else {
            block_lines(&s->body, s->line, lines, sizeof lines);
            snprintf(where, sizeof where, "skips %s", lines);
        }
        note_jump(w, s->line, st, s->jump, where);
        check_jump(w, s->jump, s->line, st);
        jump_sides(w, s, st, taken);
        walk_sides(w, s, st, taken);
        return;
    }

    case S_LOOP:
        walk_loop(w, s, st);
        return;

    case S_BREAK:
    case S_CONTINUE: {
        LoopState *ls = loop_state(w, s->target);
        State *edge = new_state(st);

        if (s->jump != NULL) {
            const Stmt *lp = s->target;
            char where[100];

            if (s->kind == S_BREAK)
                snprintf(where, sizeof where, "leaves the loop");
            else
                snprintf(where, sizeof where, "goes back to line %d",
                         lp != NULL && lp->body.n > 0 ? lp->body.stmts[0].line : s->line);
            note_jump(w, s->line, st, s->jump, where);
            check_jump(w, s->jump, s->line, st);
            jump_sides(w, s, st, edge);
        } else {
            unreachable(st);
        }
        /* Leaving preserve blocks inside the loop puts their registers back. */
        if (ls != NULL && edge->reachable) {
            close_blocks(w, edge, ls->nblocks, s->line);
            if (s->kind == S_BREAK) {
                way_out(w, edge, (int)(ls - w->loops), WAY_BREAK, s);
                merge(w, &ls->breaks, edge, MEET_END, ls->loop);
            } else {
                merge(w, &ls->continues, edge, MEET_BACK, ls->loop);
            }
        }
        free(edge);
        return;
    }

    case S_IF:
        walk_test(w, st, s->cond);
        if (s->nscratch) {
            const Cond *test = first_borrower(s->cond);

            borrow_reg(w, st, R11, s->line, test->is_decimal ? BY_DECIMAL_TEST : BY_TEST, NULL,
                       why_test_r11(test));
        }
        if (s->xscratch != REG_NONE)
            borrow_reg(w, st, s->xscratch, s->line, BY_DECIMAL_TEST, NULL, NULL);
        st->flags = no_flags(s->line, "the if");
        walk_sides(w, s, st, new_state(st));
        return;

    case S_RETURN: {
        Decl *d = w->decl;

        if (s->has_value) {
            int made;

            read_place(w, st, &s->dest_place, s->line);
            made = s->dest_place.kind == P_CONST ? 0 : stack_addr_of(w, st, &s->dest_place);
            lose_scratch(w, st, s);
            /* Moving the value into the result register. */
            write_reg(w, st, d->result_reg, "the value being returned", s->line, 1);
            st->r[d->result_reg].stack_addr = made;
        }
        for (i = 0; i < w->nblocks && w->quiet == 0; i++) {
            const Stmt *b = w->blocks[i].stmt;
            int j;

            for (j = 0; j < b->nsaved; j++)
                if (d->has_result && b->saved[j] == d->result_reg)
                    error_at(w->path, s->line, "this return is inside the preserve block "
                             "on line %d, which saves %s, the result register of %s\n"
                             "Leaving the block would put %s back over the value being "
                             "returned.  Move the return out of the block.",
                             b->line, reg_names[d->result_reg], d->name,
                             reg_names[d->result_reg]);
        }
        close_blocks(w, st, 0, s->line);
        if (s->has_value)
            st->r[d->result_reg].name = d->result_name != NULL ? d->result_name
                                                               : "the value being returned";
        check_exit(w, st, s->line, "the return");
        unreachable(st);
        return;
    }

    case S_PRESERVE:
        if (!s->has_block) {
            long stamp = ++w->stamp;

            for (i = 0; i < s->nsaved; i++) {
                st->saved_by[s->saved[i]] = s;
                st->saved[s->saved[i]] = st->r[s->saved[i]];
                st->saved[s->saved[i]].way = NULL;
                st->saved_stamp[s->saved[i]] = stamp;
            }
            st->last_plain = s;
            return;
        } else {
            OpenBlock *ob;
            int idx = w->nblocks++;

            w->blocks = xrealloc(w->blocks, w->nblocks * sizeof *w->blocks);
            ob = &w->blocks[idx];
            ob->stmt = s;
            ob->stamp = ++w->stamp;
            for (i = 0; i < REG_COUNT; i++)
                ob->copy[i] = st->r[i];
            walk_body(w, &s->body, st);
            if (st->reachable)
                close_block(w, st, &w->blocks[idx], s->body.close_line);
            w->nblocks--;
            return;
        }

    case S_RESTORE:
        do_restore(w, st, s);
        return;

    case S_TRAP:
        unreachable(st);        /* the ud2 is always there */
        return;
    }
}

static void walk_block(Walk *w, Block *b, State *st)
{
    int i, warned = 0;

    for (i = 0; i < b->n; i++) {
        if (!st->reachable) {
            note_never(w, &b->stmts[i]);
            if (!warned && w->quiet == 0 && !w->records)
                warning_at(w->path, b->stmts[i].line, "this line can never run\n"
                           "The lines before it always leave the block: a break, a "
                           "continue, a return, an exit, a trap or a loop that never ends.");
            warned = 1;
            continue;
        }
        walk_stmt(w, &b->stmts[i], st);
        /* fit's two sides only matter to the jump straight after it. */
        if (b->stmts[i].kind != S_OP || !is_op(&b->stmts[i], "fit"))
            w->fit_pending = 0;
    }
}

/* ------------------------------------------------------------------ */
/* The whole function                                                 */
/* ------------------------------------------------------------------ */

/* The state as text: a line for each register, each stack name, and
 * the flags. */
static char *state_text(const Walk *w, const State *st)
{
    const FuncDef *f = w->func;
    Text text = { NULL, 0, 0 }, *out = &text;
    int i;

    for (i = 0; i < REG_COUNT; i++) {
        char names[200];
        const char *type;

        if (i == RSP)
            continue;
        reg_names_of(f, (Reg)i, &st->r[i], names, sizeof names, &type);
        /* the register, its names, the one that holds its value, its type */
        tprintf(out, "reg\t%s\t%s\t%s\t%s", reg_names[i], names,
                st->r[i].kind == R_GOOD && st->r[i].name != NULL ? st->r[i].name : "-",
                type != NULL ? type : "-");
        print_note(out, &st->r[i]);
        tprintf(out, "\n");
    }
    for (i = 0; i < f->nstack; i++) {
        const BufEntry *b = &f->stack[i];

        if (b->hidden || w->slot_of[i] < 0)
            continue;
        tprintf(out, "stack\t%s\t%s", b->name, type_text(b->type));
        print_note(out, &st->r[w->slot_of[i]]);
        tprintf(out, "\n");
    }
    if (st->flags.setter != NULL && st->flags.setter != &mixed_marker) {
        int j, first = 1;

        tprintf(out, "flags\tset\t%d\t%s\t", st->flags.setter->line,
                st->flags.setter->kind == S_OP ? st->flags.setter->op : "");
        for (j = 0; j < NJUMPS; j++)
            if (st->flags.allowed & (1u << j)) {
                tprintf(out, "%s%s", first ? "" : " ", jump_names[j]);
                first = 0;
            }
        tprintf(out, "\n");
    } else if (st->flags.mixed || st->flags.setter == &mixed_marker) {
        tprintf(out, "flags\tmixed\t0\t\t\n");
    } else if (st->flags.lost_line != 0) {
        tprintf(out, "flags\tdestroyed\t%d\t%s\t\n", st->flags.lost_line,
                st->flags.lost_by != NULL ? st->flags.lost_by : "");
    } else {
        tprintf(out, "flags\tnone\t0\t\t\n");
    }
    return text.s;
}

/* One line: the state at the first statement at or after it, in the
 * function that holds it.  Returns 0 for a line outside every function. */
static int report_line(const Program *prog, int line, FILE *out)
{
    const FuncDef *f = NULL;
    const Noted *best = NULL;
    int i;

    for (i = 0; i < prog->nfuncs; i++)
        if (prog->funcs[i].line <= line && line <= prog->funcs[i].end_line)
            f = &prog->funcs[i];
    if (f == NULL)
        return 0;
    for (i = 0; i < nnoted; i++)
        if (noted[i].func == f && noted[i].line >= line
            && (best == NULL || noted[i].line < best->line))
            best = &noted[i];
    if (best == NULL)
        return 0;
    /* the line asked, the function, the line the state is from, and the
     * line the function starts on */
    fprintf(out, "at\t%d\t%s\t%d\t%d\n", line, f->name, best->line, f->line);
    fputs(best->text, out);
    return 1;
}

/* What the register check found just before the line asked about, or
 * before every line. */
void regs_report(const Program *prog, FILE *out)
{
    int line;

    if (regs_line > 0) {
        if (!report_line(prog, regs_line, out))
            fprintf(out, "outside\t%d\n", regs_line);
        return;
    }
    for (line = 1; line <= prog->src->nlines; line++)
        report_line(prog, line, out);
}

/* RECORDS: a name was read that has no value on some way.  This walk comes to
 * the same line, and can say which way. */
static void walk_function(Program *prog, FuncDef *f, int records)
{
    Walk w;
    State st;
    Decl *d = f->decl;
    int is_start = strcmp(f->name, "start") == 0, i;
    int never = is_start || d->never_returns;  /* no path may reach its } */

    memset(&w, 0, sizeof w);
    w.prog = prog;
    w.path = prog->src->path;
    w.func = f;
    w.decl = d;
    w.records = records;
    for (i = 0; i < REG_COUNT; i++)
        w.all_original[i] = 1;

    /* On entry: every register holds its starting value; the parameters
     * hold their names, and everything else is empty. */
    unreachable(&st);
    st.reachable = 1;
    for (i = 0; i < REG_COUNT; i++) {
        st.r[i].kind = R_EMPTY;
        st.r[i].original = 1;
    }
    for (i = 0; i < d->nparams; i++) {
        st.r[d->params[i].reg].kind = R_GOOD;
        st.r[d->params[i].reg].name = d->params[i].name;
        st.r[d->params[i].reg].line = 0;
        st.r[d->params[i].reg].valued = 1;
    }
    /* Stack numbers and pointers start empty, like registers.  Arrays and
     * structs on the stack have no note (chapter 2, known weak areas). */
    {
        int n = 0;

        w.slot_of = xmalloc((size_t)f->nstack * sizeof *w.slot_of + 1);
        for (i = 0; i < f->nstack; i++) {
            const Type *t = f->stack[i].type;

            /* print's copies are written and read on one line: no note. */
            w.slot_of[i] = (t->letter == 'a' || t->letter == 's' || f->stack[i].hidden)
                           ? -1 : REG_COUNT + n++;
        }
    }
    for (i = REG_COUNT; i < SLOTS; i++)
        st.r[i].kind = R_EMPTY;
    st.flags = no_flags(0, NULL);

    note_state(&w, f->line, &st);
    walk_block(&w, &f->body, &st);
    note_state(&w, f->end_line, &st);

    /* Reaching the closing }. */
    if (st.reachable) {
        if (is_start)
            error_at(w.path, f->end_line, "start can reach its closing }\n"
                     "start never returns: every path must end in trap, or in a call "
                     "declared returns never, such as: call exit(0)");
        if (never)
            error_at(w.path, f->end_line, "%s can reach its closing }\n"
                     "%s is declared returns never: every path must end in trap, or in a "
                     "call declared returns never, such as: call exit(1)", d->name, d->name);
        if (d->has_result && d->result_name == NULL)
            error_at(w.path, f->end_line, "%s can reach its closing } without a return\n"
                     "%s has an unnamed result, so every way out needs return VALUE.",
                     d->name, d->name);
        check_exit(&w, &st, f->end_line, "the closing }");
    }

    for (i = 0; i < REG_COUNT; i++)
        f->put_back[i] = w.exits > 0 && w.all_original[i];

    for (i = 0; i < w.nsettled; i++)
        free(w.settled[i]);
    free(w.settled);
    free(w.loops);
    free(w.blocks);
    free(w.slot_of);
}

void regcheck_function(Program *prog, FuncDef *f)
{
    walk_function(prog, f, 0);
}

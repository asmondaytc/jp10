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
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "jp10.h"

/* ------------------------------------------------------------------ */
/* Notes on registers and flags                                       */
/* ------------------------------------------------------------------ */

typedef enum { R_EMPTY, R_GOOD, R_LOST } RegKind;

/* What destroyed a register. */
typedef enum {
    BY_CALL,        /* a call or system call that changes it */
    BY_ARGS,        /* loading the arguments of a call */
    BY_SCRATCH,     /* the scratch work of r11 */
    BY_VIA,         /* the via register */
    BY_SHIFT,       /* a shift by a variable puts its count in cl */
    BY_NAME         /* a write through another name for the register */
} LostBy;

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
    int result_line;        /* it holds a call's result nothing has read: the
                               line of the call, or 0 */
    const char *result_of;  /* the function that result came from */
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
    RegInfo r[REG_COUNT];
    Flags flags;
    const Stmt *saved_by[REG_COUNT];    /* the latest plain preserve that saved
                                           each register, NULL or MIXED */
    RegInfo saved[REG_COUNT];           /* its copy */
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

/* A preserve block the walk is inside, with its copies. */
typedef struct {
    const Stmt *stmt;
    RegInfo copy[REG_COUNT];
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

    int touched[REG_COUNT]; /* changed somewhere, not counting calls to itself */
    int exits;              /* ways out seen */
    int all_original[REG_COUNT];   /* held its starting value at every way out */

    /* After fit: the notes as they were before it wrote its destination. */
    int fit_pending;
    State fit_old;
} Walk;

/* ------------------------------------------------------------------ */
/* Small helpers                                                      */
/* ------------------------------------------------------------------ */

static int is_op(const Stmt *s, const char *op)
{
    return s->kind == S_OP && strcmp(s->op, op) == 0;
}

static int is_shift(const Stmt *s)
{
    return is_op(s, "shl") || is_op(s, "shr") || is_op(s, "sar");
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

static int is_self_call(const Walk *w, const Stmt *s)
{
    return s->kind == S_CALL && s->decl == w->decl;
}

/* ------------------------------------------------------------------ */
/* Changing the notes                                                 */
/* ------------------------------------------------------------------ */

static void mark_changed(Walk *w, State *st, Reg r, int line, int counts)
{
    RegInfo *ri = &st->r[r];

    ri->original = 0;
    if (ri->changed_line == 0)
        ri->changed_line = line;
    if (counts)
        w->touched[r] = 1;
}

/* A name is written: its register now holds that name's value. */
static void write_reg(Walk *w, State *st, Reg r, const char *name, int line, int counts)
{
    mark_changed(w, st, r, line, counts);
    st->r[r].kind = R_GOOD;
    st->r[r].name = name;
    st->r[r].line = line;
    st->r[r].result_line = 0;
}

/* Something destroys a register. */
static void lose_reg(Walk *w, State *st, Reg r, int line, LostBy by, const Decl *callee,
                     int counts)
{
    RegInfo *ri = &st->r[r];

    if (r == RSP || r == REG_NONE)
        return;
    mark_changed(w, st, r, line, counts);
    ri->kind = R_LOST;
    ri->line = line;
    ri->by = by;
    ri->callee = callee;
    ri->name = NULL;
    ri->name2 = NULL;
    ri->result_line = 0;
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
            return buf;
        }
    }
    return NULL;
}

/* A name is read: its register must hold that name's value. */
static void read_name(Walk *w, State *st, Reg r, const char *name, int line)
{
    RegInfo *ri = &st->r[r];
    const char *reg = reg_names[r];

    if (ri->kind == R_GOOD && strcmp(ri->name, name) == 0) {
        ri->result_line = 0;        /* the result has been read */
        return;
    }
    if (w->quiet > 0)
        return;

    if (ri->kind == R_EMPTY)
        error_at(w->path, line, "%s has no value here\n"
                 "Nothing writes %s before this line on at least one path to it.",
                 name, name);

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
    }
}

static void read_place(Walk *w, State *st, const Place *p, int line)
{
    if (p->kind == P_REG)
        read_name(w, st, p->reg, p->name, line);
}

static void write_place(Walk *w, State *st, const Place *p, int line)
{
    if (p->kind == P_REG)
        write_reg(w, st, p->reg, p->name, line, 1);
}

/* ------------------------------------------------------------------ */
/* Where paths meet                                                   */
/* ------------------------------------------------------------------ */

static State unreachable(void)
{
    State s;

    memset(&s, 0, sizeof s);
    return s;
}

static RegInfo merge_reg(RegInfo a, RegInfo b)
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
    out.original = a.original && b.original;
    out.changed_line = a.changed_line != 0 ? a.changed_line : b.changed_line;
    if (a.result_line != 0) {
        out.result_line = a.result_line;
        out.result_of = a.result_of;
    } else {
        out.result_line = b.result_line;
        out.result_of = b.result_of;
    }
    return out;
}

static Flags merge_flags(Flags a, Flags b)
{
    if (a.setter != NULL && a.setter == b.setter)
        return a;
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

static State merge(State a, State b)
{
    int i;

    if (!a.reachable)
        return b;
    if (!b.reachable)
        return a;
    /* A copy that one path lacks is no copy at all (NULL); copies from
     * different preserve lines are MIXED. */
    for (i = 0; i < REG_COUNT; i++) {
        a.r[i] = merge_reg(a.r[i], b.r[i]);
        if (a.saved_by[i] == NULL || b.saved_by[i] == NULL)
            a.saved_by[i] = NULL;
        else if (a.saved_by[i] != b.saved_by[i])
            a.saved_by[i] = MIXED;
        else if (a.saved_by[i] != MIXED)
            a.saved[i] = merge_reg(a.saved[i], b.saved[i]);
    }
    if (a.last_plain == NULL || b.last_plain == NULL)
        a.last_plain = NULL;
    else if (a.last_plain != b.last_plain)
        a.last_plain = MIXED;
    a.flags = merge_flags(a.flags, b.flags);
    return a;
}

static int same_reg(RegInfo a, RegInfo b)
{
    if (a.kind != b.kind || a.original != b.original
        || (a.result_line != 0) != (b.result_line != 0))
        return 0;
    if (a.kind == R_GOOD)
        return strcmp(a.name, b.name) == 0;
    return 1;
}

static int same_state(const State *a, const State *b)
{
    int i;

    if (a->reachable != b->reachable)
        return 0;
    if (!a->reachable)
        return 1;
    for (i = 0; i < REG_COUNT; i++) {
        if (!same_reg(a->r[i], b->r[i]) || a->saved_by[i] != b->saved_by[i])
            return 0;
        if (a->saved_by[i] != NULL && a->saved_by[i] != MIXED
            && !same_reg(a->saved[i], b->saved[i]))
            return 0;
    }
    return a->last_plain == b->last_plain && a->flags.setter == b->flags.setter
        && a->flags.mixed == b->flags.mixed;
}

/* ------------------------------------------------------------------ */
/* Flags (chapter 4)                                                  */
/* ------------------------------------------------------------------ */

static const char *const jump_names[] = {
    "je", "jne", "jz", "jnz", "jl", "jle", "jg", "jge",
    "jb", "jbe", "ja", "jae", "jo", "jno"
};
#define NJUMPS 14
#define J_EQUAL     0x000Fu     /* je jne jz jnz */
#define J_SIGNED    0x00F0u     /* jl jle jg jge */
#define J_UNSIGNED  0x0F00u     /* jb jbe ja jae */
#define J_OVERFLOW  0x3000u     /* jo jno */
#define J_FIT       0x0003u     /* je jne */

static unsigned jump_bit(const char *jump)
{
    int i;

    for (i = 0; i < NJUMPS; i++)
        if (strcmp(jump_names[i], jump) == 0)
            return 1u << i;
    return 0;
}

/* The signed jump for an unsigned one, and back: jl <-> jb ... */
static const char *other_kind(const char *jump)
{
    static const char *const pairs[][2] = {
        { "jl", "jb" }, { "jle", "jbe" }, { "jg", "ja" }, { "jge", "jae" }
    };
    int i;

    for (i = 0; i < 4; i++) {
        if (strcmp(pairs[i][0], jump) == 0) return pairs[i][1];
        if (strcmp(pairs[i][1], jump) == 0) return pairs[i][0];
    }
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

    if (is_op(s, "mov") || is_op(s, "not"))
        return in;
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
    /* and, or, xor */
    return set_by(s, J_EQUAL | (sig ? J_SIGNED : J_UNSIGNED), sig);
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
                     "Shifts, calls, 8-bit and unsigned imul, and if all destroy the flags.  "
                     "Put a cmp or test right before the jump.", jump, f.lost_by, f.lost_line);
        error_at(w->path, line, "%s needs the flags, but nothing before it sets them\n"
                 "Put a cmp or test before the jump.", jump);
    }

    if (f.allowed & bit)
        return;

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

/* Put a register back from a copy, unless that throws away a result. */
static void put_back(Walk *w, State *st, Reg r, RegInfo copy, int line)
{
    RegInfo *ri = &st->r[r];

    if (ri->result_line != 0 && w->quiet == 0)
        error_at(w->path, line, "restoring %s here would throw away the result of %s "
                 "from line %d, which nothing has read\n"
                 "Read the result first, or keep it in a register this restore leaves "
                 "alone.", reg_names[r], ri->result_of, ri->result_line);
    *ri = copy;
}

/* A preserve block's closing: put back everything it saved. */
static void close_block(Walk *w, State *st, const OpenBlock *b, int line)
{
    int i;

    for (i = 0; i < b->stmt->nsaved; i++)
        put_back(w, st, b->stmt->saved[i], b->copy[b->stmt->saved[i]], line);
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
        put_back(w, st, r, st->saved[r], s->line);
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

    for (i = 0; i < REG_COUNT; i++) {
        Reg r = (Reg)i;
        const RegInfo *ri = &st->r[i];

        if (r == RSP || ri->original || decl_changes_reg(d, r))
            continue;
        if (d->has_result && d->result_reg == r)
            continue;
        error_at(w->path, ri->changed_line, "line %d changes %s, which is not in the "
                 "changes of %s, and at %s on line %d %s does not hold its starting "
                 "value\n"
                 "List %s in changes, or preserve it and restore it before every way out.",
                 ri->changed_line, reg_names[r], d->name, where, line, reg_names[r],
                 reg_names[r]);
    }
}

/* ------------------------------------------------------------------ */
/* Lines                                                              */
/* ------------------------------------------------------------------ */

static State walk_block(Walk *w, Block *b, State in);

static void lose_scratch(Walk *w, State *st, const Stmt *s)
{
    int i;

    for (i = 0; i < s->nscratch; i++)
        if (s->scratch[i] != REG_NONE)
            lose_reg(w, st, s->scratch[i], s->line,
                     s->scratch[i] == s->via ? BY_VIA : BY_SCRATCH, NULL, 1);
}

static void walk_op(Walk *w, State *st, Stmt *s)
{
    Place *a = &s->places[0], *b = &s->places[1];
    int line = s->line;

    if (s->nops == 1) {
        read_place(w, st, a, line);
        write_place(w, st, a, line);
    } else if (is_op(s, "mov")) {
        read_place(w, st, a, line);
        lose_scratch(w, st, s);
        write_place(w, st, b, line);
    } else if (is_op(s, "cmp") || is_op(s, "test")) {
        read_place(w, st, a, line);
        read_place(w, st, b, line);
        lose_scratch(w, st, s);
    } else if (is_shift(s)) {
        read_place(w, st, a, line);
        if (a->kind != P_CONST && !(a->kind == P_REG && a->reg == RCX))
            lose_reg(w, st, RCX, line, BY_SHIFT, NULL, 1);
        read_place(w, st, b, line);
        write_place(w, st, b, line);
    } else if (is_op(s, "fit")) {
        read_place(w, st, a, line);
        lose_scratch(w, st, s);
        /* The destination is written only when the value fits: the jump
         * that must follow decides which path that is. */
        w->fit_pending = 1;
        w->fit_old = *st;
        write_place(w, st, b, line);
    } else {
        /* add, sub, and, or, xor, imul */
        read_place(w, st, a, line);
        read_place(w, st, b, line);
        lose_scratch(w, st, s);
        /* An 8-bit imul widens a source register in place: the value
         * stays, but the register no longer holds its starting bits. */
        if (is_op(s, "imul") && b->type->bits == 8 && a->kind == P_REG)
            mark_changed(w, st, a->reg, line, 1);
        write_place(w, st, b, line);
    }
    st->flags = flags_after_op(s, st->flags);
}

static void walk_test(Walk *w, State *st, Cond *c)
{
    int i;

    if (c->kind != C_TEST) {
        for (i = 0; i < c->nkids; i++)
            walk_test(w, st, c->kids[i]);
        return;
    }
    read_place(w, st, &c->pleft, c->line);
    read_place(w, st, &c->pright, c->line);
}

static void walk_call(Walk *w, State *st, Stmt *s)
{
    const Decl *d = s->decl;
    int line = s->line, i, counts = !is_self_call(w, s);
    Reg dest_reg = (s->has_dest && s->dest_place.kind == P_REG) ? s->dest_place.reg : REG_NONE;

    /* Every argument is read before any parameter register is written. */
    for (i = 0; i < d->nparams; i++)
        if (s->values[i].kind == V_PLACE)
            read_place(w, st, &s->values[i].place, line);

    /* Loading the parameter registers. */
    for (i = 0; i < d->nparams; i++) {
        const Value *v = &s->values[i];
        Reg p = d->params[i].reg;

        if (v->kind == V_PLACE && v->place.kind == P_REG && v->place.reg == p) {
            /* The argument is already there, under the caller's own name.
             * Extending it in place still changes the register. */
            if (v->place.type->bits < d->params[i].type->bits)
                mark_changed(w, st, p, line, counts);
            continue;
        }
        lose_reg(w, st, p, line, BY_ARGS, d, counts);
    }
    if (d->is_syscall)
        lose_reg(w, st, RAX, line, BY_CALL, d, counts);    /* the number, last */

    if (d->never_returns) {
        *st = unreachable();
        return;
    }

    /* What the call changes. */
    for (i = 0; i < d->nchanges; i++)
        lose_reg(w, st, d->changes[i], line, BY_CALL, d, counts);
    if (d->has_result) {
        if (dest_reg == d->result_reg) {
            write_reg(w, st, dest_reg, s->dest_place.name, line, counts);
        } else {
            lose_reg(w, st, d->result_reg, line, BY_CALL, d, counts);
            /* Moving the result where it goes may need r11. */
            lose_scratch(w, st, s);
            if (s->has_dest)
                write_place(w, st, &s->dest_place, line);
        }
        if (dest_reg != REG_NONE) {
            st->r[dest_reg].result_line = line;
            st->r[dest_reg].result_of = d->name;
        }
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

/*
 * The notes on the two sides of a jump.  Usually both are the same, but
 * straight after fit the path where the value fitted has the destination
 * written and the other does not.
 */
static void jump_sides(Walk *w, const char *jump, State in, State *taken, State *fall)
{
    *taken = in;
    *fall = in;
    if (w->fit_pending) {
        w->fit_pending = 0;
        if (strcmp(jump, "je") == 0)
            *fall = w->fit_old;         /* je is taken when it fitted */
        else
            *taken = w->fit_old;        /* jne is taken when it did not */
        fall->flags = in.flags;
        taken->flags = in.flags;
    }
}

static State walk_loop(Walk *w, Stmt *s, State in)
{
    State top, end, out, taken, fall;
    int idx;

    if (s->jump != NULL) {
        check_jump(w, s->jump, s->line, &in);
        jump_sides(w, s->jump, in, &taken, &fall);
    } else {
        taken = unreachable();
        fall = in;
    }

    w->loops = xrealloc(w->loops, (w->nloops + 1) * sizeof *w->loops);
    idx = w->nloops++;
    w->loops[idx].loop = s;
    w->loops[idx].nblocks = w->nblocks;

    /* Walk the loop until the notes at its first line stop changing. */
    top = fall;
    w->quiet++;
    for (;;) {
        State next_top;

        w->loops[idx].breaks = unreachable();
        w->loops[idx].continues = unreachable();
        end = walk_block(w, &s->body, top);
        next_top = merge(fall, merge(end, w->loops[idx].continues));
        if (same_state(&next_top, &top))
            break;
        top = next_top;
    }
    w->quiet--;

    /* Once more, reporting what it finds. */
    w->loops[idx].breaks = unreachable();
    w->loops[idx].continues = unreachable();
    end = walk_block(w, &s->body, top);
    if (s->bottom != NULL)
        check_jump(w, s->bottom, s->body.close_line, &end);

    out = w->loops[idx].breaks;
    out = merge(out, taken);                /* the jump at the top skipped it */
    if (s->bottom != NULL)
        out = merge(out, end);              /* the jump at the bottom was not taken */
    w->nloops--;
    return out;
}

static State walk_stmt(Walk *w, Stmt *s, State in)
{
    State st = in, taken, fall;
    int i;

    switch (s->kind) {
    case S_CALL:
        walk_call(w, &st, s);
        return st;

    case S_OP:
        walk_op(w, &st, s);
        return st;

    case S_JUMP:
        check_jump(w, s->jump, s->line, &in);
        jump_sides(w, s->jump, in, &taken, &fall);
        if (s->has_else)
            return merge(walk_block(w, &s->body, fall), walk_block(w, &s->other, taken));
        return merge(walk_block(w, &s->body, fall), taken);

    case S_LOOP:
        return walk_loop(w, s, in);

    case S_BREAK:
    case S_CONTINUE: {
        LoopState *ls = loop_state(w, s->target);
        State edge;

        if (s->jump != NULL) {
            check_jump(w, s->jump, s->line, &in);
            jump_sides(w, s->jump, in, &taken, &fall);
        } else {
            taken = in;
            fall = unreachable();
        }
        /* Leaving preserve blocks inside the loop puts their registers back. */
        edge = taken;
        if (ls != NULL && edge.reachable) {
            close_blocks(w, &edge, ls->nblocks, s->line);
            if (s->kind == S_BREAK)
                ls->breaks = merge(ls->breaks, edge);
            else
                ls->continues = merge(ls->continues, edge);
        }
        return fall;
    }

    case S_IF: {
        State lost;

        walk_test(w, &st, s->cond);
        if (s->nscratch)
            lose_reg(w, &st, R11, s->line, BY_SCRATCH, NULL, 1);
        st.flags = no_flags(s->line, "the if");
        lost = st;
        if (s->has_else)
            return merge(walk_block(w, &s->body, lost), walk_block(w, &s->other, lost));
        return merge(walk_block(w, &s->body, lost), lost);
    }

    case S_RETURN: {
        Decl *d = w->decl;

        if (s->has_value) {
            read_place(w, &st, &s->dest_place, s->line);
            /* Moving the value into the result register. */
            write_reg(w, &st, d->result_reg, "the value being returned", s->line, 1);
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
        close_blocks(w, &st, 0, s->line);
        if (s->has_value)
            st.r[d->result_reg].name = d->result_name != NULL ? d->result_name
                                                               : "the value being returned";
        check_exit(w, &st, s->line, "the return");
        return unreachable();
    }

    case S_PRESERVE:
        if (!s->has_block) {
            for (i = 0; i < s->nsaved; i++) {
                st.saved_by[s->saved[i]] = s;
                st.saved[s->saved[i]] = st.r[s->saved[i]];
            }
            st.last_plain = s;
            return st;
        } else {
            OpenBlock ob;
            int idx;

            ob.stmt = s;
            for (i = 0; i < REG_COUNT; i++)
                ob.copy[i] = st.r[i];
            w->blocks = xrealloc(w->blocks, (w->nblocks + 1) * sizeof *w->blocks);
            idx = w->nblocks++;
            w->blocks[idx] = ob;
            st = walk_block(w, &s->body, st);
            if (st.reachable)
                close_block(w, &st, &w->blocks[idx], s->body.close_line);
            w->nblocks--;
            return st;
        }

    case S_RESTORE:
        do_restore(w, &st, s);
        return st;
    }
    return st;
}

static State walk_block(Walk *w, Block *b, State in)
{
    int i, warned = 0;

    for (i = 0; i < b->n; i++) {
        if (!in.reachable) {
            if (!warned && w->quiet == 0)
                warning_at(w->path, b->stmts[i].line, "this line can never run\n"
                           "The lines before it always leave the block: a break, a "
                           "continue, a return, an exit or a loop that never ends.");
            warned = 1;
            continue;
        }
        in = walk_stmt(w, &b->stmts[i], in);
        /* fit's two sides only matter to the jump straight after it. */
        if (b->stmts[i].kind != S_OP || !is_op(&b->stmts[i], "fit"))
            w->fit_pending = 0;
    }
    return in;
}

/* ------------------------------------------------------------------ */
/* The whole function                                                 */
/* ------------------------------------------------------------------ */

void regcheck_function(Program *prog, FuncDef *f)
{
    Walk w;
    State st;
    Decl *d = f->decl;
    int is_start = strcmp(f->name, "start") == 0, i;

    memset(&w, 0, sizeof w);
    w.prog = prog;
    w.path = prog->src->path;
    w.func = f;
    w.decl = d;
    for (i = 0; i < REG_COUNT; i++)
        w.all_original[i] = 1;

    /* On entry: every register holds its starting value; the parameters
     * hold their names, and everything else is empty. */
    st = unreachable();
    st.reachable = 1;
    for (i = 0; i < REG_COUNT; i++) {
        st.r[i].kind = R_EMPTY;
        st.r[i].original = 1;
    }
    for (i = 0; i < d->nparams; i++) {
        st.r[d->params[i].reg].kind = R_GOOD;
        st.r[d->params[i].reg].name = d->params[i].name;
        st.r[d->params[i].reg].line = 0;
    }
    st.flags = no_flags(0, NULL);

    st = walk_block(&w, &f->body, st);

    /* Reaching the closing }. */
    if (st.reachable) {
        if (is_start)
            error_at(w.path, f->end_line, "start can reach its closing }\n"
                     "start never returns: every path must end in a call declared "
                     "returns never, such as: call exit(0)");
        if (d->has_result && d->result_name == NULL)
            error_at(w.path, f->end_line, "%s can reach its closing } without a return\n"
                     "%s has an unnamed result, so every way out needs return VALUE.",
                     d->name, d->name);
        check_exit(&w, &st, f->end_line, "the closing }");
    }

    /* Registers listed in changes that did not need to be. */
    if (!is_start) {
        for (i = 0; i < d->nchanges; i++) {
            Reg r = d->changes[i];

            if (!w.touched[r])
                warning_at(w.path, d->change_line[i], "%s is in the changes of %s, but %s "
                           "never changes it\n"
                           "Remove it from the list.", reg_names[r], d->name, d->name);
            else if (w.exits > 0 && w.all_original[r])
                warning_at(w.path, d->change_line[i], "%s is in the changes of %s, but it "
                           "holds its starting value again at every way out\n"
                           "It can come off the list.", reg_names[r], d->name);
        }
    }

    free(w.loops);
    free(w.blocks);
}

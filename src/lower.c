/*
 * lower.c - step 4: turn each statement into simple steps.
 *
 * A step is one instruction, a jump or a label, with its operands already
 * decided: which register, which size, and which scratch register for
 * the work the processor cannot do in one instruction (chapter 4).
 *
 *   - Memory to memory, and mixed sizes, go through the scratch register
 *     check.c chose: r11, or the via register.
 *   - Blocks, loops and if become jumps to numbered labels, such as
 *     start_loop1.  write.c adds the .L that keeps them out of the
 *     symbol table.
 *   - A system call loads each argument into the register its declaration
 *     names, puts the call's number in rax, and makes the call.
 *
 * This file knows registers and sizes, but not how GAS spells anything.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "jp10.h"

typedef struct {
    Lowered *low;
    LFunc *f;
    const Program *prog;
    const int *text_index;      /* the data item of each text entry */
    int inline_count;           /* strings written in calls, numbered from 1 */
    int loops, jumps, ifs, fits;    /* label numbers, per function */
} Lower;

/* ------------------------------------------------------------------ */
/* Making steps                                                       */
/* ------------------------------------------------------------------ */

static void add_step(Lower *L, Step s)
{
    LFunc *f = L->f;

    f->steps = xrealloc(f->steps, (f->nsteps + 1) * sizeof *f->steps);
    f->steps[f->nsteps++] = s;
}

static Step new_step(StepKind kind, int line, int bits)
{
    Step s;

    memset(&s, 0, sizeof s);
    s.kind = kind;
    s.line = line;
    s.bits = bits;
    return s;
}

static LOperand reg_op(Reg r, int bits)
{
    LOperand o;

    memset(&o, 0, sizeof o);
    o.kind = LO_REG;
    o.reg = r;
    o.bits = bits;
    return o;
}

static LOperand imm_op(int negative, unsigned long long value, int bits)
{
    LOperand o;

    memset(&o, 0, sizeof o);
    o.kind = LO_IMM;
    o.negative = negative;
    o.value = value;
    o.bits = bits;
    return o;
}

/* An operand where check.c found it, used at the given size. */
static LOperand place_op(const Place *p, int bits)
{
    LOperand o;

    memset(&o, 0, sizeof o);
    o.bits = bits;
    switch (p->kind) {
    case P_CONST:
        o.kind = LO_IMM;
        o.negative = p->negative;
        o.value = p->value;
        break;
    case P_REG:
        o.kind = LO_REG;
        o.reg = p->reg;
        break;
    case P_MEM:
        o.kind = LO_MEM;
        o.name = p->name;
        break;
    }
    return o;
}

/* An instruction with a source and a destination. */
static void op2(Lower *L, StepKind kind, int line, int bits, LOperand src, LOperand dst)
{
    Step s = new_step(kind, line, bits);

    s.src = src;
    s.dst = dst;
    add_step(L, s);
}

static void op1(Lower *L, StepKind kind, int line, int bits, LOperand dst)
{
    Step s = new_step(kind, line, bits);

    s.dst = dst;
    add_step(L, s);
}

/*
 * Copy src (from_bits) into dst (to_bits), extending the sign of a signed
 * value or filling with zeros for an unsigned one.
 */
static void extend(Lower *L, int line, int is_signed, int from_bits, LOperand src,
                   int to_bits, LOperand dst)
{
    Step s;

    src.bits = from_bits;
    dst.bits = to_bits;
    if (from_bits == to_bits) {
        op2(L, L_MOV, line, to_bits, src, dst);
        return;
    }
    if (!is_signed && from_bits == 32) {
        /* Writing a 32-bit register clears its top half. */
        dst.bits = 32;
        op2(L, L_MOV, line, 32, src, dst);
        return;
    }
    s = new_step(is_signed ? L_MOVSX : L_MOVZX, line, to_bits);
    s.from_bits = from_bits;
    s.src = src;
    s.dst = dst;
    add_step(L, s);
}

static void jump(Lower *L, int line, const char *cond, const char *label)
{
    Step s = new_step(L_JUMP, line, 0);

    s.cond = cond;
    s.label = xstrdup(label);
    add_step(L, s);
}

static void label(Lower *L, int line, const char *name)
{
    Step s = new_step(L_LABEL, line, 0);

    s.label = xstrdup(name);
    add_step(L, s);
}

/* A label name such as start_loop1 or start_loop1_end. */
static char *label_name(Lower *L, const char *kind, int number, const char *suffix)
{
    char buf[256];

    snprintf(buf, sizeof buf, "%s_%s%d%s", L->f->name, kind, number, suffix);
    return xstrdup(buf);
}

/* The scratch register check.c chose; stop if it chose none. */
static Reg scratch(const Stmt *s, int which)
{
    if (which >= s->nscratch || s->scratch[which] == REG_NONE)
        error_plain("internal error: line %d needs a scratch register that check.c "
                    "did not give it\nThis is a bug in jp10.", s->line);
    return s->scratch[which];
}

static int fits_imm32(int negative, unsigned long long value)
{
    return negative ? value <= 0x80000000ULL : value <= 0x7FFFFFFFULL;
}

static int type_signed(const Place *p)
{
    return p->type->letter == 'i';
}

/* ------------------------------------------------------------------ */
/* Instructions                                                       */
/* ------------------------------------------------------------------ */

static StepKind step_kind(const char *op)
{
    if (strcmp(op, "add") == 0) return L_ADD;
    if (strcmp(op, "sub") == 0) return L_SUB;
    if (strcmp(op, "and") == 0) return L_AND;
    if (strcmp(op, "or") == 0)  return L_OR;
    if (strcmp(op, "xor") == 0) return L_XOR;
    if (strcmp(op, "cmp") == 0) return L_CMP;
    if (strcmp(op, "test") == 0) return L_TEST;
    if (strcmp(op, "inc") == 0) return L_INC;
    if (strcmp(op, "dec") == 0) return L_DEC;
    if (strcmp(op, "neg") == 0) return L_NEG;
    if (strcmp(op, "not") == 0) return L_NOT;
    if (strcmp(op, "shl") == 0) return L_SHL;
    if (strcmp(op, "shr") == 0) return L_SHR;
    if (strcmp(op, "sar") == 0) return L_SAR;
    return L_MOV;
}

static void lower_mov(Lower *L, const Stmt *s)
{
    const Place *a = &s->places[0], *b = &s->places[1];
    int bits = b->type->bits, line = s->line;

    if (a->kind == P_CONST) {
        if (s->nscratch == 1) {
            /* A 64-bit constant cannot go straight to memory. */
            Reg r = scratch(s, 0);

            op2(L, L_MOV, line, 64, place_op(a, 64), reg_op(r, 64));
            op2(L, L_MOV, line, 64, reg_op(r, 64), place_op(b, 64));
        } else {
            op2(L, L_MOV, line, bits, place_op(a, bits), place_op(b, bits));
        }
        return;
    }

    if (a->type->bits == bits) {
        if (s->nscratch == 1) {
            Reg r = scratch(s, 0);

            op2(L, L_MOV, line, bits, place_op(a, bits), reg_op(r, bits));
            op2(L, L_MOV, line, bits, reg_op(r, bits), place_op(b, bits));
        } else {
            op2(L, L_MOV, line, bits, place_op(a, bits), place_op(b, bits));
        }
        return;
    }

    /* A smaller value: extend it straight into a register, or via scratch. */
    if (b->kind == P_REG) {
        extend(L, line, type_signed(a), a->type->bits, place_op(a, 0), bits, place_op(b, bits));
    } else {
        Reg r = scratch(s, 0);

        extend(L, line, type_signed(a), a->type->bits, place_op(a, 0), bits, reg_op(r, bits));
        op2(L, L_MOV, line, bits, reg_op(r, bits), place_op(b, bits));
    }
}

/* add, sub, and, or, xor: the answer goes into b. */
static void lower_arith(Lower *L, const Stmt *s)
{
    const Place *a = &s->places[0], *b = &s->places[1];
    int bits = b->type->bits, line = s->line;
    StepKind k = step_kind(s->op);

    if (a->kind == P_CONST) {
        if (s->nscratch == 1) {
            Reg r = scratch(s, 0);

            op2(L, L_MOV, line, 64, place_op(a, 64), reg_op(r, 64));
            op2(L, k, line, 64, reg_op(r, 64), place_op(b, 64));
        } else {
            op2(L, k, line, bits, place_op(a, bits), place_op(b, bits));
        }
        return;
    }
    if (a->type->bits != bits) {
        Reg r = scratch(s, 0);

        extend(L, line, type_signed(a), a->type->bits, place_op(a, 0), bits, reg_op(r, bits));
        op2(L, k, line, bits, reg_op(r, bits), place_op(b, bits));
        return;
    }
    if (s->nscratch == 1) {
        Reg r = scratch(s, 0);

        op2(L, L_MOV, line, bits, place_op(a, bits), reg_op(r, bits));
        op2(L, k, line, bits, reg_op(r, bits), place_op(b, bits));
        return;
    }
    op2(L, k, line, bits, place_op(a, bits), place_op(b, bits));
}

/*
 * A compare of b against a: the flags are those of b - a.  Used by cmp,
 * test and the tests of if.  'r' is the scratch register, if one is needed.
 */
static void lower_compare(Lower *L, StepKind k, int line, const Place *a, const Place *b,
                          int need_scratch, Reg r)
{
    if (a->kind == P_CONST) {
        int bits = b->type->bits;

        if (need_scratch) {
            op2(L, L_MOV, line, 64, place_op(a, 64), reg_op(r, 64));
            op2(L, k, line, 64, reg_op(r, 64), place_op(b, 64));
        } else {
            op2(L, k, line, bits, place_op(a, bits), place_op(b, bits));
        }
        return;
    }
    if (b->kind == P_CONST) {
        /* Only from if: the constant is on the right.  b - a needs the
         * variable second, so the caller has already swapped them. */
        error_plain("internal error: a constant second in a compare on line %d\n"
                    "This is a bug in jp10.", line);
    }
    if (a->type->bits < b->type->bits) {
        int bits = b->type->bits;

        extend(L, line, type_signed(a), a->type->bits, place_op(a, 0), bits, reg_op(r, bits));
        op2(L, k, line, bits, reg_op(r, bits), place_op(b, bits));
        return;
    }
    if (b->type->bits < a->type->bits) {
        int bits = a->type->bits;

        extend(L, line, type_signed(b), b->type->bits, place_op(b, 0), bits, reg_op(r, bits));
        op2(L, k, line, bits, place_op(a, bits), reg_op(r, bits));
        return;
    }
    if (a->kind == P_MEM && b->kind == P_MEM) {
        int bits = a->type->bits;

        op2(L, L_MOV, line, bits, place_op(a, bits), reg_op(r, bits));
        op2(L, k, line, bits, reg_op(r, bits), place_op(b, bits));
        return;
    }
    op2(L, k, line, a->type->bits, place_op(a, a->type->bits), place_op(b, b->type->bits));
}

static void lower_shift(Lower *L, const Stmt *s)
{
    const Place *a = &s->places[0], *b = &s->places[1];
    int bits = b->type->bits;
    StepKind k = step_kind(s->op);

    if (a->kind == P_CONST) {
        op2(L, k, s->line, bits, place_op(a, 8), place_op(b, bits));
        return;
    }
    /* A variable count goes in cl, unless it is already there. */
    if (!(a->kind == P_REG && a->reg == RCX))
        op2(L, L_MOV, s->line, 8, place_op(a, 8), reg_op(RCX, 8));
    op2(L, k, s->line, bits, reg_op(RCX, 8), place_op(b, bits));
}

/* imul on 8-bit values: done in 32 bits, keeping the low byte. */
static void lower_imul8(Lower *L, const Stmt *s)
{
    const Place *a = &s->places[0], *b = &s->places[1];
    int sig = type_signed(b), line = s->line;
    LOperand acc;       /* where the 32-bit answer is made */

    if (b->kind == P_REG) {
        /* Widen the destination in place: it gets the answer anyway. */
        acc = reg_op(b->reg, 32);
        extend(L, line, sig, 8, place_op(b, 8), 32, acc);
    } else {
        acc = reg_op(scratch(s, 0), 32);
        extend(L, line, sig, 8, place_op(b, 8), 32, acc);
    }

    if (a->kind == P_CONST) {
        Step st = new_step(L_IMUL3, line, 32);

        st.src = place_op(a, 32);
        st.src2 = acc;
        st.dst = acc;
        add_step(L, st);
    } else if (a->kind == P_REG) {
        /* Widening the source register keeps its 8-bit value. */
        if (!(b->kind == P_REG && b->reg == a->reg))
            extend(L, line, sig, 8, place_op(a, 8), 32, reg_op(a->reg, 32));
        op2(L, L_IMUL, line, 32, reg_op(a->reg, 32), acc);
    } else {
        /* The source in memory: into the scratch register not used yet. */
        Reg r = scratch(s, b->kind == P_MEM ? 1 : 0);

        extend(L, line, sig, 8, place_op(a, 8), 32, reg_op(r, 32));
        op2(L, L_IMUL, line, 32, reg_op(r, 32), acc);
    }

    if (b->kind == P_MEM) {
        acc.bits = 8;
        op2(L, L_MOV, line, 8, acc, place_op(b, 8));
    }
}

static void lower_imul(Lower *L, const Stmt *s)
{
    const Place *a = &s->places[0], *b = &s->places[1];
    int bits = b->type->bits, line = s->line;

    if (bits == 8) {
        lower_imul8(L, s);
        return;
    }

    if (b->kind == P_REG) {
        if (a->kind == P_CONST) {
            if (s->nscratch == 1) {
                Reg r = scratch(s, 0);

                op2(L, L_MOV, line, 64, place_op(a, 64), reg_op(r, 64));
                op2(L, L_IMUL, line, 64, reg_op(r, 64), place_op(b, 64));
            } else {
                Step st = new_step(L_IMUL3, line, bits);

                st.src = place_op(a, bits);
                st.src2 = place_op(b, bits);
                st.dst = place_op(b, bits);
                add_step(L, st);
            }
        } else if (a->type->bits != bits) {
            Reg r = scratch(s, 0);

            extend(L, line, type_signed(a), a->type->bits, place_op(a, 0), bits, reg_op(r, bits));
            op2(L, L_IMUL, line, bits, reg_op(r, bits), place_op(b, bits));
        } else {
            op2(L, L_IMUL, line, bits, place_op(a, bits), place_op(b, bits));
        }
        return;
    }

    /* Into memory: the source goes into the scratch register, which is
     * multiplied by the destination and then stored. */
    {
        Reg r = scratch(s, 0);

        if (a->kind == P_CONST && (bits < 64 || fits_imm32(a->negative, a->value))) {
            Step st = new_step(L_IMUL3, line, bits);

            st.src = place_op(a, bits);
            st.src2 = place_op(b, bits);
            st.dst = reg_op(r, bits);
            add_step(L, st);
        } else {
            if (a->kind == P_CONST)
                op2(L, L_MOV, line, 64, place_op(a, 64), reg_op(r, 64));
            else
                extend(L, line, type_signed(a), a->type->bits, place_op(a, 0), bits,
                       reg_op(r, bits));
            op2(L, L_IMUL, line, bits, place_op(b, bits), reg_op(r, bits));
        }
        op2(L, L_MOV, line, bits, reg_op(r, bits), place_op(b, bits));
    }
}

/*
 * fit a, b: store a in the smaller place b only if it fits.  The flags
 * end up equal (je) when it fitted and not equal (jne) when it did not,
 * and then nothing has been written.
 */
static void lower_fit(Lower *L, const Stmt *s)
{
    const Place *a = &s->places[0], *b = &s->places[1];
    int A = a->type->bits, B = b->type->bits, line = s->line;
    int sa = type_signed(a), sb = type_signed(b);
    Reg r = scratch(s, 0);
    char *skip = label_name(L, "fit", ++L->fits, "");

    if (sa == sb) {
        /* The low part, extended back to full size: still the same number? */
        extend(L, line, sa, B, place_op(a, 0), A, reg_op(r, A));
        op2(L, L_CMP, line, A, reg_op(r, A), place_op(a, A));
        jump(L, line, "jne", skip);
        op2(L, L_MOV, line, B, reg_op(r, B), place_op(b, B));
    } else {
        /*
         * The sign changes: shift a copy right and see if anything is
         * left.  Unsigned to signed: by B - 1.  Signed to unsigned: by B,
         * or by A - 1 when that is smaller (a negative value has its top
         * bit set).
         */
        int W = A < 32 ? 32 : A;
        int k = sb ? B - 1 : (B < A - 1 ? B : A - 1);

        extend(L, line, 0, A, place_op(a, 0), W, reg_op(r, W));
        op2(L, L_SHR, line, W, imm_op(0, (unsigned long long)k, 8), reg_op(r, W));
        jump(L, line, "jne", skip);

        /* It fits: store it.  A value that fits here is never negative. */
        if (B <= A) {
            if (a->kind == P_MEM && b->kind == P_MEM) {
                op2(L, L_MOV, line, B, place_op(a, B), reg_op(r, B));
                op2(L, L_MOV, line, B, reg_op(r, B), place_op(b, B));
            } else {
                op2(L, L_MOV, line, B, place_op(a, B), place_op(b, B));
            }
        } else if (b->kind == P_REG) {
            extend(L, line, 0, A, place_op(a, 0), B, place_op(b, B));
        } else {
            extend(L, line, 0, A, place_op(a, 0), B, reg_op(r, B));
            op2(L, L_MOV, line, B, reg_op(r, B), place_op(b, B));
        }
    }
    label(L, line, skip);
    free(skip);
}

static void lower_op(Lower *L, const Stmt *s)
{
    const char *op = s->op;

    if (strcmp(op, "mov") == 0)
        lower_mov(L, s);
    else if (strcmp(op, "fit") == 0)
        lower_fit(L, s);
    else if (strcmp(op, "imul") == 0)
        lower_imul(L, s);
    else if (strcmp(op, "cmp") == 0 || strcmp(op, "test") == 0)
        lower_compare(L, step_kind(op), s->line, &s->places[0], &s->places[1],
                      s->nscratch, s->nscratch ? scratch(s, 0) : REG_NONE);
    else if (strcmp(op, "shl") == 0 || strcmp(op, "shr") == 0 || strcmp(op, "sar") == 0)
        lower_shift(L, s);
    else if (s->nops == 1)
        op1(L, step_kind(op), s->line, s->places[0].type->bits, place_op(&s->places[0],
                                                                       s->places[0].type->bits));
    else
        lower_arith(L, s);
}

/* ------------------------------------------------------------------ */
/* Calls                                                              */
/* ------------------------------------------------------------------ */

static int add_data(Lowered *low, DataItem d)
{
    low->data = xrealloc(low->data, (low->ndata + 1) * sizeof *low->data);
    low->data[low->ndata] = d;
    return low->ndata++;
}

static void lower_call(Lower *L, const Stmt *s)
{
    const SysDecl *d = s->decl;
    int i;

    /*
     * The order of the loads.  Every value is still a constant or an
     * address, so no load can overwrite a value another one needs, and
     * they can go in parameter order.  Stage 3 must order them safely
     * once values come from registers (chapter 5).
     */
    for (i = 0; i < d->nparams; i++) {
        const Param *pa = &d->params[i];
        const Value *v = &s->values[i];
        Step st;

        if (v->kind == V_NUMBER) {
            /* The whole register is loaded: 32 bits clear the top half. */
            int bits = pa->type->bits <= 32 ? 32 : 64;

            op2(L, L_MOV, s->line, bits, imm_op(v->negative, v->value, bits),
                reg_op(pa->reg, bits));
            continue;
        }

        st = new_step(L_LOAD_ADDRESS, s->line, 64);
        st.dst = reg_op(pa->reg, 64);
        if (v->kind == V_TEXT) {
            st.data = L->text_index[v->text - L->prog->texts];
        } else {
            DataItem item;

            item.name = NULL;
            item.number = ++L->inline_count;
            item.line = s->line;
            item.bytes = v->arg->bytes;
            item.len = v->arg->len;
            st.data = add_data(L->low, item);
        }
        add_step(L, st);
    }

    /* The call number goes in rax; it fits in 32 bits. */
    op2(L, L_MOV, s->line, 32, imm_op(0, d->number, 32), reg_op(RAX, 32));
    add_step(L, new_step(L_SYSCALL, s->line, 0));
}

/* ------------------------------------------------------------------ */
/* if                                                                 */
/* ------------------------------------------------------------------ */

/* The jump for a test that is true, by its sign. */
static const char *rel_jump(const char *rel, int is_signed)
{
    if (strcmp(rel, "=") == 0)  return "je";
    if (strcmp(rel, "!=") == 0) return "jne";
    if (strcmp(rel, "<") == 0)  return is_signed ? "jl" : "jb";
    if (strcmp(rel, "<=") == 0) return is_signed ? "jle" : "jbe";
    if (strcmp(rel, ">") == 0)  return is_signed ? "jg" : "ja";
    return is_signed ? "jge" : "jae";
}

/* The test that is true when rel is false. */
static const char *rel_not(const char *rel)
{
    if (strcmp(rel, "=") == 0)  return "!=";
    if (strcmp(rel, "!=") == 0) return "=";
    if (strcmp(rel, "<") == 0)  return ">=";
    if (strcmp(rel, "<=") == 0) return ">";
    if (strcmp(rel, ">") == 0)  return "<=";
    return "<";
}

/* The same test with its two sides swapped: a < b is b > a. */
static const char *rel_swap(const char *rel)
{
    if (strcmp(rel, "<") == 0)  return ">";
    if (strcmp(rel, "<=") == 0) return ">=";
    if (strcmp(rel, ">") == 0)  return "<";
    if (strcmp(rel, ">=") == 0) return "<=";
    return rel;
}

typedef struct {
    const Stmt *s;      /* the if */
    int number;
    int parts;          /* labels made inside the test */
} IfState;

/*
 * Lower a test so that control goes to t when it is true and to f when it
 * is false.  A NULL label means "carry on with the next step".  At most
 * one of t and f is NULL.
 */
static void lower_cond(Lower *L, IfState *st, const Cond *c, const char *t, const char *f)
{
    int i;

    if (c->kind == C_TEST) {
        const Place *x = &c->pleft, *y = &c->pright;
        const char *rel = c->rel;
        Reg r = st->s->nscratch ? R11 : REG_NONE;

        /* x REL y is the flags of x - y, which is "cmp y, x".  A constant
         * must come first, so swap the sides if it is on the left. */
        if (x->kind == P_CONST) {
            const Place *tmp = x;

            x = y;
            y = tmp;
            rel = rel_swap(rel);
        }
        lower_compare(L, L_CMP, c->line, y, x,
                      (y->kind == P_CONST && x->type->bits == 64
                       && !fits_imm32(y->negative, y->value))
                      || (y->kind != P_CONST && (y->type->bits != x->type->bits
                                                 || (y->kind == P_MEM && x->kind == P_MEM))),
                      r);
        if (t == NULL) {
            jump(L, c->line, rel_jump(rel_not(rel), c->is_signed), f);
        } else {
            jump(L, c->line, rel_jump(rel, c->is_signed), t);
            if (f != NULL)
                jump(L, c->line, "jmp", f);
        }
        return;
    }

    if (c->kind == C_AND) {
        /* Every test must be true: any false one goes to f. */
        char *made = NULL;
        const char *fail = f;

        if (fail == NULL) {
            char buf[256];

            snprintf(buf, sizeof buf, "%s_if%d_part%d", L->f->name, st->number, ++st->parts);
            made = xstrdup(buf);
            fail = made;
        }
        for (i = 0; i < c->nkids - 1; i++)
            lower_cond(L, st, c->kids[i], NULL, fail);
        lower_cond(L, st, c->kids[c->nkids - 1], t, f);
        if (made != NULL) {
            label(L, c->line, made);
            free(made);
        }
        return;
    }

    /* C_OR: any true test goes to t. */
    {
        char *made = NULL;
        const char *pass = t;

        if (pass == NULL) {
            char buf[256];

            if (st->parts == 0 && c == st->s->cond)
                snprintf(buf, sizeof buf, "%s_if%d_then", L->f->name, st->number);
            else
                snprintf(buf, sizeof buf, "%s_if%d_part%d", L->f->name, st->number, ++st->parts);
            made = xstrdup(buf);
            pass = made;
        }
        for (i = 0; i < c->nkids - 1; i++)
            lower_cond(L, st, c->kids[i], pass, NULL);
        lower_cond(L, st, c->kids[c->nkids - 1], t, f);
        if (made != NULL) {
            label(L, c->line, made);
            free(made);
        }
    }
}

/* ------------------------------------------------------------------ */
/* Blocks                                                             */
/* ------------------------------------------------------------------ */

static void lower_block(Lower *L, const Block *b);

/* Does the block always leave by break, continue or a call that never
 * returns?  Then no jump is needed after it. */
static int always_leaves(const Block *b)
{
    const Stmt *last;

    if (b->n == 0)
        return 0;
    last = &b->stmts[b->n - 1];
    if ((last->kind == S_BREAK || last->kind == S_CONTINUE) && last->jump == NULL)
        return 1;
    return last->kind == S_CALL && last->decl->never_returns;
}

static void lower_stmt(Lower *L, Stmt *s)
{
    switch (s->kind) {
    case S_CALL:
        lower_call(L, s);
        break;

    case S_OP:
        lower_op(L, s);
        break;

    case S_JUMP: {
        /* J { body }: the jump goes past the body.
         * J { body } else { other }: the jump goes to the else block. */
        int n = ++L->jumps;
        char *skip = label_name(L, "skip", n, "");

        s->number = n;
        if (s->has_else) {
            char *other = label_name(L, "else", n, "");

            jump(L, s->line, s->jump, other);
            lower_block(L, &s->body);
            if (!always_leaves(&s->body))
                jump(L, s->else_line, "jmp", skip);
            label(L, s->else_line, other);
            lower_block(L, &s->other);
            label(L, s->other.close_line, skip);
            free(other);
        } else {
            jump(L, s->line, s->jump, skip);
            lower_block(L, &s->body);
            label(L, s->body.close_line, skip);
        }
        free(skip);
        break;
    }

    case S_LOOP: {
        /* [J] loop { body } [J]: a jump at the top skips the loop, and
         * one at the bottom repeats it.  Without one, it always repeats. */
        int n = ++L->loops;
        char *top = label_name(L, "loop", n, "");
        char *end = label_name(L, "loop", n, "_end");

        s->number = n;
        if (s->jump != NULL)
            jump(L, s->line, s->jump, end);
        label(L, s->line, top);
        lower_block(L, &s->body);
        if (!always_leaves(&s->body) || s->bottom != NULL)
            jump(L, s->body.close_line, s->bottom != NULL ? s->bottom : "jmp", top);
        label(L, s->body.close_line, end);
        free(top);
        free(end);
        break;
    }

    case S_BREAK:
    case S_CONTINUE: {
        char *to = label_name(L, "loop", s->target->number,
                              s->kind == S_BREAK ? "_end" : "");

        jump(L, s->line, s->jump != NULL ? s->jump : "jmp", to);
        free(to);
        break;
    }

    case S_IF: {
        IfState st;
        char *other = NULL;
        char *end;

        st.s = s;
        st.number = s->number = ++L->ifs;
        st.parts = 0;
        end = label_name(L, "if", st.number, "_end");
        if (s->has_else)
            other = label_name(L, "if", st.number, "_else");

        lower_cond(L, &st, s->cond, NULL, s->has_else ? other : end);
        lower_block(L, &s->body);
        if (s->has_else) {
            if (!always_leaves(&s->body))
                jump(L, s->else_line, "jmp", end);
            label(L, s->else_line, other);
            lower_block(L, &s->other);
            free(other);
        }
        label(L, s->has_else ? s->other.close_line : s->body.close_line, end);
        free(end);
        break;
    }
    }
}

static void lower_block(Lower *L, const Block *b)
{
    int i;

    for (i = 0; i < b->n; i++)
        lower_stmt(L, &b->stmts[i]);
}

/* ------------------------------------------------------------------ */
/* The whole program                                                  */
/* ------------------------------------------------------------------ */

Lowered *lower_program(const Program *prog)
{
    Lowered *low = xmalloc(sizeof *low);
    int *text_index = xmalloc((size_t)prog->ntexts * sizeof *text_index + 1);
    int i;

    memset(low, 0, sizeof *low);
    low->path = prog->src->path;

    /* The text section, in the order it was written. */
    for (i = 0; i < prog->ntexts; i++) {
        DataItem item;

        item.name = prog->texts[i].name;
        item.number = 0;
        item.line = prog->texts[i].line;
        item.bytes = prog->texts[i].bytes;
        item.len = prog->texts[i].len;
        text_index[i] = add_data(low, item);
    }

    /* The data section. */
    for (i = 0; i < prog->ndatas; i++) {
        const DataEntry *d = &prog->datas[i];
        DataVar v;

        v.name = d->name;
        v.line = d->line;
        v.bits = d->type->bits;
        v.negative = d->negative;
        v.value = d->number;
        low->vars = xrealloc(low->vars, (low->nvars + 1) * sizeof *low->vars);
        low->vars[low->nvars++] = v;
    }

    for (i = 0; i < prog->nfuncs; i++) {
        const FuncDef *fd = &prog->funcs[i];
        Lower L;
        LFunc f;

        memset(&f, 0, sizeof f);
        f.name = fd->name;
        f.line = fd->line;
        f.end_line = fd->end_line;
        f.is_entry = (strcmp(fd->name, "start") == 0);

        memset(&L, 0, sizeof L);
        L.low = low;
        L.f = &f;
        L.prog = prog;
        L.text_index = text_index;
        L.inline_count = 0;
        lower_block(&L, &fd->body);

        low->funcs = xrealloc(low->funcs, (low->nfuncs + 1) * sizeof *low->funcs);
        low->funcs[low->nfuncs++] = f;
    }

    free(text_index);
    return low;
}

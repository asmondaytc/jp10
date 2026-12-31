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
 *   - A place in memory gets its address ready first: a pointer loaded
 *     from memory, and an index extended to 64 bits (and multiplied, for
 *     items of an odd size), each in a scratch register.
 *   - --check adds tests of array limits, overflow and shift counts that
 *     change no register and no flag (chapter 6).
 *
 * This file knows registers and sizes, but not how GAS spells anything.
 */
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "jp10.h"

/* A preserve block being lowered, and how many loops were open at its start. */
typedef struct {
    const Stmt *stmt;
    int nloops;
} OpenBlock;

typedef struct {
    Lowered *low;
    LFunc *f;
    const Program *prog;
    const FuncDef *def;
    const int *text_index;      /* the data item of each text entry */
    int loops, jumps, ifs, fits, divs;  /* label numbers, per function */

    OpenBlock *blocks;          /* the preserve blocks around this line */
    int nblocks;
    const Stmt **open_loops;    /* the loops around this line */
    int nloops;

    int test_slots;             /* test build: the first of 16 slots for a
                                   copy of the registers around a call */
    unsigned junk;              /* test build: counts junk values */

    long long stack_base;       /* bytes from rsp to the first stack name */
    int pushed;                 /* --check: bytes pushed for now, which move
                                   every rsp-based address */
    Step *fails;                /* --check: the failure exits, put after the
                                   function */
    char **fail_labels;
    int nfails;
} Lower;

/* The test-only build (chapter 10): junk in registers, and contract checks. */
static int test_build = 0;

void lower_set_test_build(int on)
{
    test_build = on;
}

/* --check (chapter 6). */
static int check_build = 0;

void lower_set_check(int on)
{
    check_build = on;
}

/* ------------------------------------------------------------------ */
/* Making steps                                                       */
/* ------------------------------------------------------------------ */

static void add_step(Lower *L, Step s)
{
    LFunc *f = L->f;

    f->steps = grow_one(f->steps, (size_t)f->nsteps, sizeof *f->steps);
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

/* Bytes at the bottom of the frame for the arguments C takes on the
 * stack (stage 8); the preserve slots and stack names come above them. */
static int current_out;

static LOperand stack_op(int slot, int bits)
{
    LOperand o;

    memset(&o, 0, sizeof o);
    o.kind = LO_STACK;
    o.offset = current_out + slot * 8;
    o.bits = bits;
    return o;
}

/* Stack slot K of the arguments C takes on the stack: K*8 above rsp. */
static LOperand out_op(int k, int bits)
{
    LOperand o;

    memset(&o, 0, sizeof o);
    o.kind = LO_STACK;
    o.offset = k * 8;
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

/* Where each stack name of the function being lowered starts, above the
 * stack pointer.  Set by lower_function. */
static const FuncDef *current_def;
static long long current_stack_base;

/* A library's private names carry its name in front, such as print.buf,
 * so they never meet a name of the program (chapter 5).  NULL while the
 * program itself is lowered. */
static const char *current_lib;
static const Program *current_prog;

/*
 * A program that uses C (stage 8): its start is C's main, exit is C's
 * exit, and every name a c line gives C is C's own.  The program's own
 * names stay local, so they never reach C; but in the one .s file a
 * local name would catch a call meant for C, so a name of the program's
 * that is also a C function's goes out as program.NAME, and a library's
 * as LIB.NAME.
 */
static int uses_c;
static const char **c_names;
static int nc_names;
static NameTable c_name_table;

/* In a program that uses C, a call to exit is C's exit (chapter 9). */
static int c_exit(const Decl *d)
{
    return uses_c && d->is_syscall && strcmp(d->name, "exit") == 0;
}

static int is_c_name(const char *name)
{
    return name_at(&c_name_table, c_names, sizeof *c_names, 0, nc_names, name) >= 0;
}

/* NAME as program.NAME or LIB.NAME: OWNER is the library it belongs to,
 * or NULL for the file being lowered. */
static const char *renamed(const char *owner, const char *name)
{
    char *s;

    if (owner == NULL)
        owner = current_lib != NULL ? current_lib : "program";
    s = xmalloc(strlen(owner) + strlen(name) + 2);
    sprintf(s, "%s.%s", owner, name);
    return s;
}

/* The library another library's public entry comes from, or NULL. */
static const char *owner_of(const char *name)
{
    const Program *p = current_prog;
    int i;

    for (i = 0; i < p->ndatas; i++)
        if (strcmp(p->datas[i].name, name) == 0)
            return p->datas[i].lib;
    for (i = 0; i < p->nbufs; i++)
        if (strcmp(p->bufs[i].name, name) == 0)
            return p->bufs[i].lib;
    for (i = 0; i < p->ntexts; i++)
        if (strcmp(p->texts[i].name, name) == 0)
            return p->texts[i].lib;
    return NULL;
}

/* A name that keeps its own symbol inside a library: one of its public
 * entries, or another library's public entry it uses (stage 7). */
static int plain_symbol(const char *name)
{
    const Program *p = current_prog;
    int i;

    for (i = 0; i < p->ndatas; i++)
        if (strcmp(p->datas[i].name, name) == 0)
            return p->datas[i].is_public || p->datas[i].lib != NULL;
    for (i = 0; i < p->nbufs; i++)
        if (strcmp(p->bufs[i].name, name) == 0)
            return p->bufs[i].is_public || p->bufs[i].lib != NULL;
    for (i = 0; i < p->ntexts; i++)
        if (strcmp(p->texts[i].name, name) == 0)
            return p->texts[i].is_public || p->texts[i].lib != NULL;
    return 0;
}

static const char *symbol(const char *name)
{
    char *s;

    if (name != NULL && is_c_name(name))
        return renamed(owner_of(name), name);
    if (current_lib == NULL || name == NULL || plain_symbol(name))
        return name;
    s = xmalloc(strlen(current_lib) + strlen(name) + 2);
    sprintf(s, "%s.%s", current_lib, name);
    return s;
}

/* What a call jumps to: a library's public function keeps its own name. */
static const char *callee_symbol(const Decl *d)
{
    if (d->is_c)
        return d->name;         /* C's own name */
    if (is_c_name(d->name))
        return renamed(d->lib, d->name);
    if (d->lib != NULL || d->is_public)
        return d->name;
    return symbol(d->name);
}

static long long stack_name_offset(int i)
{
    return current_stack_base + current_def->stack[i].offset;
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
        o.base = REG_NONE;
        o.index = REG_NONE;
        o.scale = 1;
        o.disp = p->addr.disp;
        switch (p->addr.base) {
        case AB_SYM:
            o.name = symbol(p->addr.sym);
            break;
        case AB_STACK:
            o.base = RSP;
            o.disp += stack_name_offset(p->addr.stack);
            break;
        case AB_REG:
            o.base = p->addr.reg;
            break;
        case AB_LOAD:
            o.base = p->base_reg;      /* loaded by prepare_place */
            break;
        }
        if (p->addr.index != NULL) {
            if (p->ready) {
                o.index = p->index_reg;
                o.scale = p->index_scale;
            } else {
                /* A 64-bit register needs no preparing. */
                o.index = p->addr.index->reg;
                o.scale = (int)p->addr.scale;
            }
        }
        break;
    }
    return o;
}

/* An operand moved by what --check has pushed. */
static LOperand pushed_op(const Lower *L, LOperand o)
{
    if (o.kind == LO_MEM && o.base == RSP)
        o.disp += L->pushed;
    if (o.kind == LO_STACK)
        o.offset += L->pushed;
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

/* A step's third operand. */
static LOperand *kept_op(LOperand o)
{
    LOperand *kept = xmalloc(sizeof *kept);

    *kept = o;
    return kept;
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
    /* A decimal's bits read as a whole number (f as i32): movsx and movzx
     * take no xmm register, so the bits go into the whole-number register
     * first (movd also clears its top half), and are widened there. */
    if (src.kind == LO_REG && IS_XMM(src.reg)) {
        LOperand narrow = dst;

        if (dst.kind != LO_REG || IS_XMM(dst.reg))
            error_plain("internal error: line %d widens a value in %s into a place that is "
                        "not a whole-number register\nThis is a bug in jp10.", line,
                        reg_names[src.reg]);
        narrow.bits = from_bits;
        op2(L, L_MOV, line, from_bits, src, narrow);
        if (is_signed || from_bits != 32)
            extend(L, line, is_signed, from_bits, narrow, to_bits, dst);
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

/* The jump that ends a block before an else.  It has the line of the instruction
 * before it, so that the line of the else begins at what the else does: gdb sees
 * only where a line begins (docs/papers/else-if.md). */
static void jump_out(Lower *L, const char *to)
{
    int i = L->f->nsteps - 1;

    while (i > 0 && L->f->steps[i].kind == L_LABEL)
        i--;
    jump(L, L->f->steps[i].line, "jmp", to);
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
/* --check (chapter 6)                                                */
/* ------------------------------------------------------------------ */

static int add_data(Lowered *low, DataItem d);

/* A message of a failure exit, kept with the strings of its line. */
static int check_message(Lower *L, int line, const char *text)
{
    DataItem item;

    memset(&item, 0, sizeof item);
    item.name = NULL;
    item.number = ++L->low->nstrings;
    item.line = line;
    item.file = L->f->file;
    item.bytes = xstrdup(text);
    item.len = (int)strlen(text);
    return add_data(L->low, item);
}

/*
 * A failure exit, written after the function: it prints the message
 * before, the value (if it has one), the message after, and stops with
 * status 101.  The value is read where it is when the test fails.
 */
static char *check_fail(Lower *L, int line, const char *before, const char *after,
                        LOperand value, int from_bits, int is_signed)
{
    Step st = new_step(L_CHECK_FAIL, line, value.kind == LO_NONE ? 2 : is_signed);
    char *name = label_name(L, "check", L->nfails + 1, "");

    st.src = value;
    st.from_bits = from_bits;
    st.data = check_message(L, line, before);
    st.data2 = after != NULL ? check_message(L, line, after) : -1;
    L->fails = xrealloc(L->fails, (L->nfails + 1) * sizeof *L->fails);
    L->fail_labels = xrealloc(L->fail_labels, (L->nfails + 1) * sizeof *L->fail_labels);
    L->fails[L->nfails] = st;
    L->fail_labels[L->nfails++] = xstrdup(name);
    L->low->checks = 1;
    return name;
}

static void push_flags(Lower *L, int line)
{
    add_step(L, new_step(L_PUSHF, line, 64));
    L->pushed += 8;
}

static void pop_flags(Lower *L, int line)
{
    add_step(L, new_step(L_POPF, line, 64));
    L->pushed -= 8;
}

/* The beginning of every --check message: count.j10:14: check: */
static void check_prefix(Lower *L, char *buf, size_t size, int line, const char *rest)
{
    snprintf(buf, size, "%s:%d: check: %s", L->prog->src->path, line, rest);
}

/*
 * The index, now 64 bits in r, must be 0 to the array's length - 1.
 * Compared unsigned, a negative index is a very large one.  With a
 * constant K added (buf[n + 2]), r is n, which must be -K to length-1-K:
 * n itself is never changed, as the line still needs it.
 */
static void check_index(Lower *L, int line, const Place *p, Reg r)
{
    const Addr *a = &p->addr;
    char before[600], after[600], plus[40] = "";
    long long k = a->index_plus;
    int sign = type_signed(a->index);
    char *fail;

    if (!check_build || a->index_length < 0)
        return;
    if (k != 0)
        snprintf(plus, sizeof plus, " %c %lld", k < 0 ? '-' : '+', k < 0 ? -k : k);
    check_prefix(L, before, sizeof before, line, "index ");
    snprintf(after, sizeof after, "%s is outside %s, which has %lld items\n", plus,
             a->index_array != NULL ? a->index_array : p->name, a->index_length);
    push_flags(L, line);
    /* Every length fits in the instruction: check.c keeps arrays to 1 GiB,
     * and K below that. */
    fail = check_fail(L, line, before, after, reg_op(r, 64), 64, sign);
    if (k != 0 && (sign || k < 0)) {
        op2(L, L_CMP, line, 64, imm_op(k > 0, (unsigned long long)(k < 0 ? -k : k), 64),
            reg_op(r, 64));
        jump(L, line, sign ? "jl" : "jb", fail);
    }
    k = a->index_length - k;
    op2(L, L_CMP, line, 64, imm_op(k < 0, (unsigned long long)(k < 0 ? -k : k), 64), reg_op(r, 64));
    /* an unsigned index and K past the end: every one is outside */
    jump(L, line, a->index_plus == 0 ? "jae" : sign ? "jge" : k <= 0 ? "jmp" : "jae", fail);
    free(fail);
    pop_flags(L, line);
}

/* A signed add, sub, neg, inc, dec or imul must not overflow, unless the
 * program tests that itself with jo or jno. */
static void check_overflow(Lower *L, const Stmt *s)
{
    const Place *b = &s->places[s->nops - 1];
    const char *op = s->op;
    char msg[600], rest[100];
    char *fail;

    if (!check_build || s->overflow_used || !type_signed(b))
        return;
    if (b->type->bits == 8 && strcmp(op, "imul") == 0)
        return;         /* lower_imul8 tests it */
    if (strcmp(op, "add") != 0 && strcmp(op, "sub") != 0 && strcmp(op, "neg") != 0
        && strcmp(op, "inc") != 0 && strcmp(op, "dec") != 0 && strcmp(op, "imul") != 0)
        return;
    snprintf(rest, sizeof rest, "%s overflows an i%d\n", op, b->type->bits);
    check_prefix(L, msg, sizeof msg, s->line, rest);
    fail = check_fail(L, s->line, msg, NULL, imm_op(0, 0, 64), 64, 0);
    L->fails[L->nfails - 1].bits = 2;       /* no value to print */
    jump(L, s->line, "jo", fail);
    free(fail);
}

/* ------------------------------------------------------------------ */
/* Addresses                                                          */
/* ------------------------------------------------------------------ */

/*
 * Make a place's address ready, in the scratch registers of 'pool':
 * load a pointer kept in memory, and extend an index to 64 bits,
 * multiplying it for items of an odd size (chapter 4).
 */
static void prepare_place(Lower *L, int line, Place *p, const Reg *pool, int npool, int *next)
{
    Addr *a = &p->addr;

    if (p->kind != P_MEM || p->ready)
        return;
    if (a->base == AB_LOAD) {
        Reg A;
        int sub = 0;

        if (*next >= npool)
            error_plain("internal error: line %d has too few scratch registers for its "
                        "addresses\nThis is a bug in jp10.", line);
        A = pool[(*next)++];
        /* The pointer's own address may need a register: the same one. */
        prepare_place(L, line, a->load, &A, 1, &sub);
        op2(L, L_MOV, line, 64, place_op(a->load, 64), reg_op(A, 64));
        p->base_reg = A;
    }
    if (a->index != NULL) {
        const Place *idx = a->index;

        if (idx->kind == P_REG && idx->type->bits == 64 && !a->odd) {
            p->index_reg = idx->reg;
            p->index_scale = (int)a->scale;
            check_index(L, line, p, idx->reg);
        } else {
            Reg B;

            if (*next >= npool)
                error_plain("internal error: line %d has too few scratch registers for its "
                            "addresses\nThis is a bug in jp10.", line);
            B = pool[(*next)++];
            if (a->odd && idx->kind == P_REG && idx->type->bits == 64) {
                /* A 64-bit register needs no extending: imul reads it
                 * straight into the scratch register. */
                Step st = new_step(L_IMUL3, line, 64);

                check_index(L, line, p, idx->reg);
                st.src = imm_op(0, (unsigned long long)a->scale, 64);
                st.src2 = kept_op(reg_op(idx->reg, 64));
                st.dst = reg_op(B, 64);
                add_step(L, st);
                p->index_reg = B;
                p->index_scale = 1;
                p->ready = 1;
                return;
            }
            extend(L, line, type_signed(idx), idx->type->bits, place_op(idx, 0), 64,
                   reg_op(B, 64));
            check_index(L, line, p, B);
            if (a->odd) {
                /* imul finds the bytes: it destroys the flags. */
                Step st = new_step(L_IMUL3, line, 64);

                st.src = imm_op(0, (unsigned long long)a->scale, 64);
                st.src2 = kept_op(reg_op(B, 64));
                st.dst = reg_op(B, 64);
                add_step(L, st);
                p->index_scale = 1;
            } else {
                p->index_scale = (int)a->scale;
            }
            p->index_reg = B;
        }
    }
    p->ready = 1;
}

/* Every address of an instruction, in the scratch registers after those
 * its own work uses. */
static void prepare_stmt(Lower *L, Stmt *s)
{
    int next = 0, i;

    for (i = 0; i < s->nops; i++)
        prepare_place(L, s->line, &s->places[i], &s->scratch[s->nown],
                      s->nscratch - s->nown, &next);
}

/* ------------------------------------------------------------------ */
/* Instructions                                                       */
/* ------------------------------------------------------------------ */

/* The step for an instruction.  Every instruction that reaches here must
 * be in the list: one that is missing stops jp10, because writing it as
 * something else would give a program that looks right and is not. */
static StepKind step_kind(const char *op, int line)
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
    if (strcmp(op, "rol") == 0) return L_ROL;
    if (strcmp(op, "ror") == 0) return L_ROR;
    error_plain("internal error: no step for the instruction %s on line %d\n"
                "This is a bug in jp10.", op, line);
    return L_MOV;
}

static void lower_mov(Lower *L, const Stmt *s)
{
    const Place *a = &s->places[0], *b = &s->places[1];
    int bits = b->type->bits, line = s->line;

    if (a->kind == P_CONST) {
        if (s->nown == 1) {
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
        if (s->nown == 1) {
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
    StepKind k = step_kind(s->op, s->line);

    if (a->kind == P_CONST) {
        if (s->nown == 1) {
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
    if (s->nown == 1) {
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

/* shl, shr, sar, and the rotates rol and ror: the same rules for the count */
static int is_shift_op(const char *op)
{
    return strcmp(op, "shl") == 0 || strcmp(op, "shr") == 0 || strcmp(op, "sar") == 0
        || strcmp(op, "rol") == 0 || strcmp(op, "ror") == 0;
}

static void lower_shift(Lower *L, const Stmt *s)
{
    const Place *a = &s->places[0], *b = &s->places[1];
    int bits = b->type->bits;
    StepKind k = step_kind(s->op, s->line);

    if (a->kind == P_CONST) {
        op2(L, k, s->line, bits, place_op(a, 8), place_op(b, bits));
        return;
    }
    /* --check: the whole count, compared unsigned, must be below the
     * number of bits; a negative count is a very large one. */
    if (check_build) {
        char before[600], after[100];
        char *fail;

        check_prefix(L, before, sizeof before, s->line,
                     k == L_ROL || k == L_ROR ? "rotate count " : "shift count ");
        snprintf(after, sizeof after, " is too large for an i%d\n", bits);
        if (b->type->letter == 'u')
            snprintf(after, sizeof after, " is too large for a u%d\n", bits);
        push_flags(L, s->line);
        op2(L, L_CMP, s->line, a->type->bits, imm_op(0, (unsigned long long)bits, a->type->bits),
            pushed_op(L, place_op(a, a->type->bits)));
        fail = check_fail(L, s->line, before, after, pushed_op(L, place_op(a, a->type->bits)),
                          a->type->bits, type_signed(a));
        jump(L, s->line, "jae", fail);
        free(fail);
        pop_flags(L, s->line);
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
        st.src2 = kept_op(acc);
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

    /* --check: the 32-bit answer must fit in an i8.  An 8-bit imul
     * destroys the flags anyway. */
    if (check_build && sig) {
        char msg[600];
        char *fail;

        check_prefix(L, msg, sizeof msg, line, "imul overflows an i8\n");
        fail = check_fail(L, line, msg, NULL, imm_op(0, 0, 64), 64, 0);
        L->fails[L->nfails - 1].bits = 2;
        op2(L, L_CMP, line, 32, imm_op(0, 127, 32), acc);
        jump(L, line, "jg", fail);
        op2(L, L_CMP, line, 32, imm_op(1, 128, 32), acc);
        jump(L, line, "jl", fail);
        free(fail);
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
            if (s->nown == 1) {
                Reg r = scratch(s, 0);

                op2(L, L_MOV, line, 64, place_op(a, 64), reg_op(r, 64));
                op2(L, L_IMUL, line, 64, reg_op(r, 64), place_op(b, 64));
            } else {
                Step st = new_step(L_IMUL3, line, bits);

                st.src = place_op(a, bits);
                st.src2 = kept_op(place_op(b, bits));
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
            st.src2 = kept_op(place_op(b, bits));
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

static void lower_op_steps(Lower *L, const Stmt *s);
static void junk(Lower *L, int line, Reg r);
static void junk_scratch(Lower *L, const Stmt *s);

/* lea PLACE, p: the address, straight into a register or through the
 * scratch register into memory. */
static void lower_lea(Lower *L, const Stmt *s)
{
    const Place *a = &s->places[0], *b = &s->places[1];
    Step st = new_step(L_LEA, s->line, 64);

    st.src = place_op(a, 64);
    if (b->kind == P_REG) {
        st.dst = reg_op(b->reg, 64);
        add_step(L, st);
        return;
    }
    st.dst = reg_op(scratch(s, 0), 64);
    add_step(L, st);
    op2(L, L_MOV, s->line, 64, reg_op(scratch(s, 0), 64), place_op(b, 64));
}

static void move_value(Lower *L, int line, const Place *from, const Place *to, Reg r);

/* A register place holding one of the answers of a division. */
static Place answer_reg(Reg r, Type *t)
{
    Place p;

    memset(&p, 0, sizeof p);
    p.kind = P_REG;
    p.reg = r;
    p.type = t;
    return p;
}

/* Is answer i kept in register r? */
static int answer_in(const Stmt *s, int i, Reg r)
{
    return s->has_answer[i] && s->answers[i].kind == P_REG && s->answers[i].reg == r;
}

/* Store answer i (in rax or rdx) where it goes; it may extend through
 * scratch[0], with the address made in the scratch registers after it. */
static void store_answer(Lower *L, Stmt *s, int i, Reg from)
{
    Place v = answer_reg(from, s->answer_type[i]);
    Place *d = &s->answers[i];
    int ext = d->kind == P_MEM && d->type->bits != s->answer_type[i]->bits, next = 0;

    if (d->kind == P_MEM)
        prepare_place(L, s->line, d, &s->scratch[ext], s->nscratch - ext, &next);
    move_value(L, s->line, &v, d, ext ? s->scratch[0] : REG_NONE);
}

/*
 * div and idiv (chapter 4): the divisor into the scratch register if it
 * needs one, the number divided into rax, rdx prepared, the division,
 * and the answers stored in an order that keeps both.
 */
static void lower_div(Lower *L, Stmt *s)
{
    Place *a = &s->places[0], *b = &s->places[1];
    int W = s->div_bits, line = s->line, sig = strcmp(s->op, "idiv") == 0, i, next = 0;
    LOperand divisor;
    Step st;

    /* The addresses of both values, in the scratch registers after the
     * divisor's own. */
    for (i = 0; i < 2; i++)
        prepare_place(L, line, &s->places[i], &s->scratch[s->nown], s->nscratch - s->nown,
                      &next);
    if (s->divisor_scratch) {
        Reg r = s->scratch[0];

        if (a->kind == P_CONST)
            op2(L, L_MOV, line, W, imm_op(a->negative, a->value, W), reg_op(r, W));
        else
            extend(L, line, sig, a->type->bits, place_op(a, 0), W, reg_op(r, W));
        divisor = reg_op(r, W);
    } else {
        divisor = place_op(a, W);
    }
    if (b->kind == P_CONST)
        op2(L, L_MOV, line, W, imm_op(b->negative, b->value, W), reg_op(RAX, W));
    else if (!(b->kind == P_REG && b->reg == RAX && b->type->bits == W))
        extend(L, line, sig, b->type->bits, place_op(b, 0), W, reg_op(RAX, W));

    /* --check: dividing by 0, and the lowest number by -1.  The division
     * destroys the flags anyway, so these tests may use them. */
    if (check_build) {
        char msg[600], rest[100];
        char *fail, *ok = label_name(L, "div", ++L->divs, "_ok");
        int bits = s->answer_type[0]->bits;

        if (a->kind != P_CONST) {
            check_prefix(L, msg, sizeof msg, line, "division by 0\n");
            fail = check_fail(L, line, msg, NULL, imm_op(0, 0, 64), 64, 0);
            L->fails[L->nfails - 1].bits = 2;
            op2(L, L_CMP, line, W, imm_op(0, 0, W), divisor);
            jump(L, line, "je", fail);
            free(fail);
        }
        if (sig && (a->kind != P_CONST || (a->negative && a->value == 1))) {
            snprintf(rest, sizeof rest, "idiv overflows an i%d\n", bits);
            check_prefix(L, msg, sizeof msg, line, rest);
            fail = check_fail(L, line, msg, NULL, imm_op(0, 0, 64), 64, 0);
            L->fails[L->nfails - 1].bits = 2;
            if (a->kind != P_CONST) {
                op2(L, L_CMP, line, W, imm_op(1, 1, W), divisor);
                jump(L, line, "jne", ok);
            }
            if (bits == W) {
                /* rax - 1 overflows only for the lowest number */
                op2(L, L_CMP, line, W, imm_op(0, 1, W), reg_op(RAX, W));
                jump(L, line, "jo", fail);
            } else {
                op2(L, L_CMP, line, W, imm_op(1, 1ULL << (bits - 1), W), reg_op(RAX, W));
                jump(L, line, "je", fail);
            }
            free(fail);
        }
        label(L, line, ok);
        free(ok);
    }

    /* rdx: the sign of rax for idiv, zero for div. */
    if (sig) {
        add_step(L, new_step(L_CQO, line, W));
    } else {
        op2(L, L_XOR, line, 32, reg_op(RDX, 32), reg_op(RDX, 32));
    }
    st = new_step(sig ? L_IDIV : L_DIV, line, W);
    st.dst = divisor;
    add_step(L, st);

    /* The answers: those in memory first, while rax and rdx hold both,
     * then those in registers, so neither overwrites the other. */
    for (i = 0; i < 2; i++)
        if (s->has_answer[i] && s->answers[i].kind == P_MEM)
            store_answer(L, s, i, i == 0 ? RAX : RDX);
    if (answer_in(s, 0, RDX) && answer_in(s, 1, RAX)) {
        op2(L, L_XCHG, line, 64, reg_op(RAX, 64), reg_op(RDX, 64));
        store_answer(L, s, 0, RDX);
        store_answer(L, s, 1, RAX);
    } else if (answer_in(s, 0, RDX)) {
        if (s->has_answer[1] && s->answers[1].kind == P_REG)
            store_answer(L, s, 1, RDX);
        store_answer(L, s, 0, RAX);
    } else {
        if (s->has_answer[0] && s->answers[0].kind == P_REG)
            store_answer(L, s, 0, RAX);
        if (s->has_answer[1] && s->answers[1].kind == P_REG)
            store_answer(L, s, 1, RDX);
    }

    /* Test build: junk in what the division destroyed and kept no answer. */
    if (!answer_in(s, 0, RAX) && !answer_in(s, 1, RAX))
        junk(L, line, RAX);
    if (!answer_in(s, 0, RDX) && !answer_in(s, 1, RDX))
        junk(L, line, RDX);
    for (i = 0; i < s->nscratch; i++)
        if (!answer_in(s, 0, s->scratch[i]) && !answer_in(s, 1, s->scratch[i]))
            junk(L, line, s->scratch[i]);
}


/* ------------------------------------------------------------------ */
/* Decimals (stage 8)                                                 */
/* ------------------------------------------------------------------ */

/* A decimal constant in read-only memory: .LfN, which an instruction
 * reads from there. */
static LOperand dec_const(Lower *L, int line, unsigned long long bits, int size)
{
    DataItem item;
    LOperand o;

    memset(&item, 0, sizeof item);
    item.is_bits = 1;
    item.number = ++L->low->nfloats;
    item.line = line;
    item.file = L->f->file;
    item.size = size / 8;
    item.bits = bits;
    add_data(L->low, item);

    memset(&o, 0, sizeof o);
    o.kind = LO_MEM;
    o.bits = size;
    o.base = REG_NONE;
    o.index = REG_NONE;
    o.scale = 1;
    o.name = xstrdup("");
    {
        char buf[32];

        snprintf(buf, sizeof buf, ".Lf%d", item.number);
        o.name = xstrdup(buf);
    }
    return o;
}

/* A decimal operand: a constant from read-only memory, or the place. */
static LOperand dec_op(Lower *L, int line, const Place *p, int bits)
{
    if (p->kind == P_CONST)
        return dec_const(L, line, p->dbits, bits);
    return place_op(p, bits);
}

static void sse(Lower *L, int line, const char *name, LOperand src, LOperand dst)
{
    Step st = new_step(L_SSE, line, dst.bits);

    st.text = name;
    st.src = src;
    st.dst = dst;
    add_step(L, st);
}

static int in_xmm_reg(const Place *p)
{
    return p->kind == P_REG && IS_XMM(p->reg);
}

/* The decimal bits of the smallest float above V (up) or largest below
 * it, as an f64 or f32, from the bits of the nearest: one step in the bit
 * pattern moves to the next float of the same sign. */
static unsigned long long float_bits(long double v, int size)
{
    unsigned long long u = 0;

    if (size == 64) {
        double d = (double)v;

        memcpy(&u, &d, sizeof d);
    } else {
        float f = (float)v;
        unsigned int w;

        memcpy(&w, &f, sizeof w);
        u = w;
    }
    return u;
}

static long double bits_value(unsigned long long u, int size)
{
    if (size == 64) {
        double d;

        memcpy(&d, &u, sizeof d);
        return d;
    } else {
        float f;
        unsigned int w = (unsigned int)u;

        memcpy(&f, &w, sizeof f);
        return f;
    }
}

/* The next float up (+1) or down (-1) from the one with bits U. */
static unsigned long long float_step(unsigned long long u, int size, int dir)
{
    unsigned long long sign = size == 64 ? 1ULL << 63 : 1ULL << 31;
    int negative = (u & sign) != 0;

    if ((u & ~sign) == 0)                       /* zero: to the smallest of the side */
        return dir > 0 ? 1 : sign | 1;
    if ((dir > 0) != negative)
        return u + 1;
    return u - 1;
}

/* The bounds of fit from a decimal (chapter 4): a value fits the whole
 * type of B bits when, cut toward zero, it is from MIN to MAX, that is
 * when it is above MIN - 1 and below MAX + 1.  As floats of SIZE bits:
 * the smallest float above MIN - 1, and the largest below MAX + 1. */
static void fit_bounds(int B, int is_signed, int size, unsigned long long *lo,
                       unsigned long long *hi)
{
    long double half = 1.0L, whole;
    long double min, max;
    int i;

    for (i = 1; i < B; i++)
        half *= 2.0L;                           /* 2 to the B - 1, exactly */
    whole = half * 2.0L;
    min = is_signed ? -half : 0.0L;
    max = is_signed ? half - 1.0L : whole - 1.0L;
    long double below, above;

    below = min - 1.0L;
    above = max + 1.0L;

    *lo = float_bits(below, size);
    if (bits_value(*lo, size) <= below)
        *lo = float_step(*lo, size, 1);
    *hi = float_bits(above, size);
    if (bits_value(*hi, size) >= above)
        *hi = float_step(*hi, size, -1);
}

/*
 * fit x, n from a decimal (chapter 4): drop the fraction, store it only if
 * it fits, and leave the flags so that je is taken when it did.  Not a
 * number fails the first compare, as an unordered compare sets the carry.
 */
static void lower_fit_decimal(Lower *L, const Stmt *s)
{
    const Place *a = &s->places[0], *b = &s->places[1];
    int size = a->type->bits, B = b->type->bits, line = s->line;
    const char *ucomi = size == 64 ? "ucomisd" : "ucomiss";
    Reg r = scratch(s, 0), x = in_xmm_reg(a) ? a->reg : s->xscratch;
    unsigned long long lo, hi;
    int n = ++L->fits;
    char *no = label_name(L, "fit", n, "_no"), *end = label_name(L, "fit", n, "");

    if (!in_xmm_reg(a))
        op2(L, L_MOV, line, size, place_op(a, size), reg_op(x, size));
    fit_bounds(B, type_signed(b), size, &lo, &hi);
    sse(L, line, ucomi, dec_const(L, line, lo, size), reg_op(x, size));
    jump(L, line, "jb", no);                   /* below, or not a number */
    sse(L, line, ucomi, dec_const(L, line, hi, size), reg_op(x, size));
    jump(L, line, "ja", no);
    sse(L, line, size == 64 ? "cvttsd2siq" : "cvttss2siq", reg_op(x, size), reg_op(r, 64));
    op2(L, L_MOV, line, B, reg_op(r, B), place_op(b, B));
    op2(L, L_CMP, line, 64, reg_op(r, 64), reg_op(r, 64));     /* it fitted: equal */
    jump(L, line, "jmp", end);
    label(L, line, no);
    op2(L, L_TEST, line, 64, reg_op(RSP, 64), reg_op(RSP, 64)); /* it did not: not equal */
    label(L, line, end);
    free(no);
    free(end);
}

/* An instruction on decimals: mov, arithmetic, sqrt, compare, conversions,
 * and fit from a decimal. */
static int lower_decimal(Lower *L, const Stmt *s)
{
    const Place *a = &s->places[0], *b = &s->places[1];
    const char *op = s->op;
    int line = s->line;

    if (strcmp(op, "fit") == 0) {
        if (a->type == NULL || a->type->letter != 'f')
            return 0;
        lower_fit_decimal(L, s);
        return 1;
    }
    if (strcmp(op, "mov") == 0) {
        int bits = b->type->bits;

        if (!(a->kind == P_CONST ? a->is_decimal
              : (a->type->letter == 'f' || b->type->letter == 'f' || in_xmm_reg(a)
                 || in_xmm_reg(b))))
            return 0;
        if (a->kind == P_CONST) {
            if (b->kind == P_REG) {
                op2(L, L_MOV, line, bits, dec_const(L, line, a->dbits, bits), place_op(b, bits));
            } else if (bits == 32) {
                op2(L, L_MOV, line, 32, imm_op(0, a->dbits, 32), place_op(b, 32));
            } else {
                Reg r = scratch(s, 0);

                op2(L, L_MOV, line, 64, imm_op(0, a->dbits, 64), reg_op(r, 64));
                op2(L, L_MOV, line, 64, reg_op(r, 64), place_op(b, 64));
            }
        } else if (a->kind == P_MEM && b->kind == P_MEM) {
            Reg r = scratch(s, 0);

            op2(L, L_MOV, line, bits, place_op(a, bits), reg_op(r, bits));
            op2(L, L_MOV, line, bits, reg_op(r, bits), place_op(b, bits));
        } else if (!(a->kind == P_REG && b->kind == P_REG && a->reg == b->reg)) {
            op2(L, L_MOV, line, bits, place_op(a, bits), place_op(b, bits));
        }
        return 1;
    }

    if (strncmp(op, "ucomi", 5) == 0) {
        int size = op[6] == 'd' ? 64 : 32;
        Reg x = in_xmm_reg(b) ? b->reg : s->xscratch;

        if (!in_xmm_reg(b))
            op2(L, L_MOV, line, size, place_op(b, size), reg_op(x, size));
        sse(L, line, op, dec_op(L, line, a, size), reg_op(x, size));
        return 1;
    }

    if (strncmp(op, "cvtsi2s", 7) == 0) {
        int size = op[7] == 'd' ? 64 : 32;
        Reg x = in_xmm_reg(b) ? b->reg : s->xscratch;
        char name[16];

        if (a->kind == P_CONST) {
            Reg r = scratch(s, 0);

            op2(L, L_MOV, line, 64, imm_op(a->negative, a->value, 64), reg_op(r, 64));
            snprintf(name, sizeof name, "%sq", op);
            sse(L, line, xstrdup(name), reg_op(r, 64), reg_op(x, size));
        } else if (a->type->letter == 'i' && a->type->bits >= 32) {
            snprintf(name, sizeof name, "%s%c", op, a->type->bits == 64 ? 'q' : 'l');
            sse(L, line, xstrdup(name), place_op(a, a->type->bits), reg_op(x, size));
        } else {
            /* smaller, or unsigned: extended to 64 bits in the scratch
             * register first (a u32 by zero) */
            Reg r = scratch(s, 0);

            extend(L, line, type_signed(a), a->type->bits, place_op(a, 0), 64, reg_op(r, 64));
            snprintf(name, sizeof name, "%sq", op);
            sse(L, line, xstrdup(name), reg_op(r, 64), reg_op(x, size));
        }
        if (!in_xmm_reg(b))
            op2(L, L_MOV, line, size, reg_op(x, size), place_op(b, size));
        return 1;
    }

    /* arithmetic, sqrt and the changes of size: the answer in b */
    if (!(strcmp(op, "cvtss2sd") == 0 || strcmp(op, "cvtsd2ss") == 0
          || strncmp(op, "add", 3) == 0 || strncmp(op, "sub", 3) == 0
          || strncmp(op, "mul", 3) == 0 || strncmp(op, "div", 3) == 0
          || strncmp(op, "sqrt", 4) == 0)
        || !(op[strlen(op) - 1] == 'd' || op[strlen(op) - 1] == 's')
        || strlen(op) < 5)
        return 0;
    {
        int from = strcmp(op, "cvtss2sd") == 0 ? 32 : strcmp(op, "cvtsd2ss") == 0 ? 64
                   : (op[strlen(op) - 1] == 'd' ? 64 : 32);
        int to = strcmp(op, "cvtss2sd") == 0 ? 64 : strcmp(op, "cvtsd2ss") == 0 ? 32 : from;
        int reads_b = strncmp(op, "sqrt", 4) != 0 && strncmp(op, "cvt", 3) != 0;
        Reg x = in_xmm_reg(b) ? b->reg : s->xscratch;

        if (!in_xmm_reg(b) && reads_b)
            op2(L, L_MOV, line, to, place_op(b, to), reg_op(x, to));
        sse(L, line, op, dec_op(L, line, a, from), reg_op(x, to));
        if (!in_xmm_reg(b))
            op2(L, L_MOV, line, to, reg_op(x, to), place_op(b, to));
    }
    return 1;
}

static void lower_op(Lower *L, const Stmt *s)
{
    if (s->is_div) {
        lower_div(L, (Stmt *)s);
        return;
    }
    prepare_stmt(L, (Stmt *)s);
    if (lower_decimal(L, s)) {
        junk_scratch(L, s);
        return;
    }
    lower_op_steps(L, s);
    check_overflow(L, s);
    junk_scratch(L, s);
    /* A shift by a count elsewhere put it in cl: rcx is changed. */
    if (is_shift_op(s->op)
        && s->places[0].kind != P_CONST
        && !(s->places[0].kind == P_REG && s->places[0].reg == RCX))
        junk(L, s->line, RCX);
}

static void lower_op_steps(Lower *L, const Stmt *s)
{
    const char *op = s->op;

    if (strcmp(op, "mov") == 0)
        lower_mov(L, s);
    else if (strcmp(op, "lea") == 0)
        lower_lea(L, s);
    else if (strcmp(op, "fit") == 0)
        lower_fit(L, s);
    else if (strcmp(op, "imul") == 0)
        lower_imul(L, s);
    else if (strcmp(op, "cmp") == 0 || strcmp(op, "test") == 0)
        lower_compare(L, step_kind(op, s->line), s->line, &s->places[0], &s->places[1],
                      s->nown, s->nown ? scratch(s, 0) : REG_NONE);
    else if (is_shift_op(op))
        lower_shift(L, s);
    else if (s->nops == 1)
        op1(L, step_kind(op, s->line), s->line, s->places[0].type->bits, place_op(&s->places[0],
                                                                       s->places[0].type->bits));
    else
        lower_arith(L, s);
}

/* ------------------------------------------------------------------ */
/* Calls                                                              */
/* ------------------------------------------------------------------ */

static int add_data(Lowered *low, DataItem d)
{
    low->data = grow_one(low->data, (size_t)low->ndata, sizeof *low->data);
    low->data[low->ndata] = d;
    return low->ndata++;
}

/* Test build: fill a register with a junk value nobody could rely on. */
static void junk(Lower *L, int line, Reg r)
{
    unsigned long long v = 0xBADC0FFEE0000000ULL + ((unsigned long long)r << 16) + (++L->junk);

    if (!test_build || r == RSP || r == REG_NONE)
        return;
    if (IS_XMM(r)) {
        /* every bit set: not a number, which no decimal can be mistaken for */
        Step st = new_step(L_SSE, line, 128);

        st.text = "pcmpeqd";
        st.src = reg_op(r, 64);
        st.dst = reg_op(r, 64);
        add_step(L, st);
        return;
    }
    op2(L, L_MOV, line, 64, imm_op(0, v, 64), reg_op(r, 64));
}

/* Test build: junk in the scratch registers a line used. */
static void junk_scratch(Lower *L, const Stmt *s)
{
    int i;

    for (i = 0; i < s->nscratch; i++)
        junk(L, s->line, s->scratch[i]);
    junk(L, s->line, s->xscratch);
}

/* Copy a value of type 'from' into a register or memory of type 'to',
 * with the size rules of mov.  'r' is the scratch register if one is
 * needed (extending into memory). */
static void move_value(Lower *L, int line, const Place *from, const Place *to, Reg r)
{
    int bits = to->type->bits;

    if (from->kind == P_REG && to->kind == P_REG && from->reg == to->reg
        && from->type->bits == bits)
        return;
    if (from->kind == P_CONST && from->is_decimal) {
        /* a decimal constant: from read-only memory, into an xmm register */
        if (to->kind == P_REG)
            op2(L, L_MOV, line, bits, dec_const(L, line, from->dbits, bits), place_op(to, bits));
        else
            op2(L, L_MOV, line, bits, imm_op(0, from->dbits, bits), place_op(to, bits));
        return;
    }
    if (from->kind == P_CONST) {
        op2(L, L_MOV, line, bits, place_op(from, bits), place_op(to, bits));
        return;
    }
    if (from->type->bits == bits) {
        op2(L, L_MOV, line, bits, place_op(from, bits), place_op(to, bits));
        return;
    }
    if (to->kind == P_REG) {
        extend(L, line, type_signed(from), from->type->bits, place_op(from, 0), bits,
               place_op(to, bits));
    } else {
        extend(L, line, type_signed(from), from->type->bits, place_op(from, 0), bits,
               reg_op(r, bits));
        op2(L, L_MOV, line, bits, reg_op(r, bits), place_op(to, bits));
    }
}

/* One argument, waiting to be loaded into its parameter register. */
typedef enum { M_REG, M_MEM, M_ADDR, M_NUMBER, M_STRING, M_DECIMAL } MoveKind;

typedef struct {
    MoveKind kind;
    Reg dst;
    int dst_bits;
    Reg src;                /* M_REG */
    int src_bits, is_signed;
    LOperand mem;           /* M_MEM, M_ADDR: the place, renamed by swaps */
    const Value *v;         /* M_NUMBER, M_STRING */
} ArgMove;

/* Does the move read register r (to find its value or its address)? */
static int move_reads(const ArgMove *m, Reg r)
{
    switch (m->kind) {
    case M_REG:
        return m->src == r;
    case M_MEM:
    case M_ADDR:
        return m->mem.base == r || m->mem.index == r;
    default:
        return 0;
    }
}

/* After xchg a, b: whatever read one register now finds it in the other. */
static Reg after_swap(Reg r, Reg a, Reg b)
{
    return r == a ? b : r == b ? a : r;
}

static void swap_in_moves(ArgMove *moves, int n, Reg a, Reg b)
{
    int i;

    for (i = 0; i < n; i++) {
        if (moves[i].kind == M_REG)
            moves[i].src = after_swap(moves[i].src, a, b);
        if (moves[i].kind == M_MEM || moves[i].kind == M_ADDR) {
            moves[i].mem.base = after_swap(moves[i].mem.base, a, b);
            moves[i].mem.index = after_swap(moves[i].mem.index, a, b);
        }
    }
}

/* After copying a to b: whatever read a reads b instead. */
static void carry_in_moves(ArgMove *moves, int n, Reg a, Reg b)
{
    int i;

    for (i = 0; i < n; i++) {
        if (moves[i].kind == M_REG && moves[i].src == a)
            moves[i].src = b;
        if (moves[i].kind == M_MEM || moves[i].kind == M_ADDR) {
            if (moves[i].mem.base == a)
                moves[i].mem.base = b;
            if (moves[i].mem.index == a)
                moves[i].mem.index = b;
        }
    }
}

static void make_move(Lower *L, const Stmt *s, const ArgMove *m)
{
    Step st;

    switch (m->kind) {
    case M_REG:
        if (m->src_bits < m->dst_bits)
            extend(L, s->line, m->is_signed, m->src_bits, reg_op(m->src, 0), m->dst_bits,
                   reg_op(m->dst, m->dst_bits));
        else
            op2(L, L_MOV, s->line, 64, reg_op(m->src, 64), reg_op(m->dst, 64));
        break;
    case M_MEM:
        if (m->src_bits < m->dst_bits)
            extend(L, s->line, m->is_signed, m->src_bits, m->mem, m->dst_bits,
                   reg_op(m->dst, m->dst_bits));
        else
            op2(L, L_MOV, s->line, m->dst_bits, m->mem, reg_op(m->dst, m->dst_bits));
        break;
    case M_ADDR:
        st = new_step(L_LEA, s->line, 64);
        st.src = m->mem;
        st.dst = reg_op(m->dst, 64);
        add_step(L, st);
        break;
    case M_NUMBER: {
        /* The whole register is loaded: 32 bits clear the top half. */
        int bits = m->dst_bits <= 32 ? 32 : 64;

        op2(L, L_MOV, s->line, bits, imm_op(m->v->negative, m->v->value, bits),
            reg_op(m->dst, bits));
        break;
    }
    case M_DECIMAL:
        op2(L, L_MOV, s->line, m->dst_bits,
            dec_const(L, s->line, m->v->place.dbits, m->dst_bits), reg_op(m->dst, m->dst_bits));
        break;
    case M_STRING:
        st = new_step(L_LOAD_ADDRESS, s->line, 64);
        st.dst = reg_op(m->dst, 64);
        if (m->v->kind == V_TEXT) {
            st.data = L->text_index[m->v->text - L->prog->texts];
        } else {
            DataItem item;

            memset(&item, 0, sizeof item);
            item.name = NULL;
            item.number = ++L->low->nstrings;
            item.line = s->line;
            item.file = L->f->file;
            item.bytes = m->v->arg->bytes;
            item.len = m->v->arg->len;
            st.data = add_data(L->low, item);
        }
        add_step(L, st);
        break;
    }
}

/*
 * Load the parameter registers (chapter 5, "Arguments").  Every argument
 * is read before any parameter register is written:
 *
 *   1. Each load waits until no other waiting load still reads its
 *      register: as a value, or to find an address.
 *   2. When every waiting load is blocked, they read each other's
 *      registers in a circle.  xchg turns it, needing no other register:
 *      a register-to-register move is then done, and a load from memory
 *      finds its address in the other register.
 *   3. Arguments that must be extended and are already in their parameter
 *      register (including after an xchg) are extended in place, last.
 *   4. For a system call, its number goes into rax last.
 */
static void load_arguments(Lower *L, const Stmt *s)
{
    const Decl *d = s->decl;
    ArgMove moves[MAX_PARAMS], in_place[MAX_PARAMS];
    int nmoves = 0, ninplace = 0, swaps = 0, i, j;

    for (i = 0; i < d->nparams; i++) {
        const Value *v = &s->values[i];
        ArgMove m;

        if (d->params[i].reg == REG_NONE)
            continue;           /* C takes it on the stack: stored already */
        memset(&m, 0, sizeof m);
        m.dst = d->params[i].reg;
        m.dst_bits = d->params[i].type->bits;
        /* C wants a whole number below 32 bits widened to 32 (stage 8) */
        if (d->is_c && m.dst_bits < 32 && !IS_XMM(m.dst))
            m.dst_bits = 32;
        m.v = v;
        if (v->kind == V_PLACE && v->place.kind == P_REG) {
            m.kind = M_REG;
            m.src = v->place.reg;
            m.src_bits = v->place.type->bits;
            m.is_signed = type_signed(&v->place);
            if (m.src == m.dst) {
                if (m.src_bits < m.dst_bits)
                    in_place[ninplace++] = m;
                continue;
            }
        } else if (v->kind == V_PLACE && v->place.kind == P_MEM) {
            m.kind = M_MEM;
            m.mem = place_op(&v->place, v->place.type->bits);
            m.src_bits = v->place.type->bits;
            m.is_signed = type_signed(&v->place);
        } else if (v->kind == V_ADDRESS) {
            m.kind = M_ADDR;
            m.mem = place_op(&v->place, 64);
        } else if (v->kind == V_NUMBER) {
            m.kind = M_NUMBER;
        } else if (v->kind == V_DECIMAL) {
            m.kind = M_DECIMAL;
        } else if (v->kind == V_FUNC) {
            /* a callback's address (stage 8): lea NAME(%rip) */
            m.kind = M_ADDR;
            memset(&m.mem, 0, sizeof m.mem);
            m.mem.kind = LO_MEM;
            m.mem.bits = 64;
            m.mem.base = REG_NONE;
            m.mem.index = REG_NONE;
            m.mem.scale = 1;
            m.mem.name = callee_symbol(v->func);
        } else {
            m.kind = M_STRING;
        }
        moves[nmoves++] = m;
    }

    while (nmoves > 0) {
        int pick = -1, k;

        /* A load whose register no other waiting load still reads:
         * register moves first, then the rest in the order written. */
        for (k = 0; k < 2 && pick < 0; k++)
            for (i = 0; i < nmoves && pick < 0; i++) {
                int read = 0;

                if ((k == 0) != (moves[i].kind == M_REG))
                    continue;
                for (j = 0; j < nmoves; j++)
                    if (j != i && move_reads(&moves[j], moves[i].dst))
                        read = 1;
                if (!read)
                    pick = i;
            }

        if (pick >= 0) {
            make_move(L, s, &moves[pick]);
            if (moves[pick].kind == M_REG) {
                moves[pick] = moves[--nmoves];
            } else {
                memmove(&moves[pick], &moves[pick + 1],
                        (size_t)(nmoves - pick - 1) * sizeof *moves);
                nmoves--;
            }
            continue;
        }

        /* Only circles are left.  Turn one with xchg: a register move if
         * there is one, or else a load and a register its address reads. */
        if (++swaps > REG_COUNT * REG_COUNT)
            error_at(L->prog->src->path, s->line, "jp10 cannot find an order to load the "
                     "arguments of %s\n"
                     "Put an argument that is read through a pointer in a register of its "
                     "own first.", d->name);
        {
            /* A load that reads the register of another waiting load:
             * such a pair is in every circle.  Register moves first. */
            int found = -1, k;
            Reg q = REG_NONE;

            for (k = 0; k < 2 && found < 0; k++)
                for (i = 0; i < nmoves && found < 0; i++) {
                    if ((k == 0) != (moves[i].kind == M_REG))
                        continue;
                    for (j = 0; j < nmoves && found < 0; j++)
                        if (j != i && move_reads(&moves[i], moves[j].dst)) {
                            found = i;
                            q = moves[j].dst;
                        }
                }
            if (found < 0)
                error_plain("internal error: no circle among the arguments of %s on line %d\n"
                            "This is a bug in jp10.", d->name, s->line);
            {
                /* xchg cannot join an xmm register and a whole-number one:
                 * carry the value read through r11 instead, which check.c
                 * set aside for this line, and read it from there. */
                Reg from = moves[found].kind == M_REG ? moves[found].src : q;
                Reg to = moves[found].dst;

                if (IS_XMM(from) != IS_XMM(to)) {
                    if (!s->carry_r11)
                        error_plain("internal error: the arguments of %s on line %d need r11 "
                                    "to carry a value, and check.c did not set it aside\n"
                                    "This is a bug in jp10.", d->name, s->line);
                    op2(L, L_MOV, s->line, 64, reg_op(from, 64), reg_op(R11, 64));
                    carry_in_moves(moves, nmoves, from, R11);
                    continue;
                }
            }
            if (moves[found].kind == M_REG) {
                ArgMove m = moves[found];

                op2(L, L_XCHG, s->line, 64, reg_op(m.src, 64), reg_op(m.dst, 64));
                if (m.src_bits < m.dst_bits)
                    in_place[ninplace++] = m;
                moves[found] = moves[--nmoves];
                swap_in_moves(moves, nmoves, m.src, m.dst);
            } else {
                Reg own = moves[found].dst;

                op2(L, L_XCHG, s->line, 64, reg_op(q, 64), reg_op(own, 64));
                swap_in_moves(moves, nmoves, q, own);
            }
        }
        /* A register move whose value a swap already put in place is done,
         * except for extending it. */
        for (i = 0; i < nmoves; ) {
            if (moves[i].kind == M_REG && moves[i].src == moves[i].dst) {
                if (moves[i].src_bits < moves[i].dst_bits)
                    in_place[ninplace++] = moves[i];
                moves[i] = moves[--nmoves];
            } else {
                i++;
            }
        }
    }

    for (i = 0; i < ninplace; i++)
        extend(L, s->line, in_place[i].is_signed, in_place[i].src_bits,
               reg_op(in_place[i].dst, 0), in_place[i].dst_bits,
               reg_op(in_place[i].dst, in_place[i].dst_bits));

    /* The system call number goes in rax last; it fits in 32 bits.  In a
     * program that uses C, exit is C's exit, which needs none. */
    if (d->is_syscall && !c_exit(d))
        op2(L, L_MOV, s->line, 32, imm_op(0, d->number, 32), reg_op(RAX, 32));
    /* A C function that takes ... wants in al how many xmm registers
     * hold arguments (stage 8). */
    if (d->is_c && d->varargs)
        op2(L, L_MOV, s->line, 32, imm_op(0, (unsigned long long)d->nxmm, 32),
            reg_op(RAX, 32));
}

/*
 * The arguments C takes on the stack (stage 8): each into its 8-byte
 * slot at the bottom of the frame, before any register is loaded.  A
 * value not already in a register, and not a small constant, goes
 * through r11, which the call destroys anyway.  A whole number below 32
 * bits is widened to 32 first, as C wants.
 */
static void store_stack_arguments(Lower *L, const Stmt *s)
{
    const Decl *d = s->decl;
    int i;

    for (i = 0; i < d->nparams; i++) {
        const Param *pa = &d->params[i];
        const Value *v = &s->values[i];
        LOperand slot;
        int bits = pa->type->bits;

        if (pa->reg != REG_NONE)
            continue;
        if (pa->type->letter != 'f' && bits < 32)
            bits = 32;
        if (pa->type->letter == '*' || pa->type->letter == 'c')
            bits = 64;
        slot = out_op(pa->stack_slot, bits);
        switch (v->kind) {
        case V_PLACE:
            if (v->place.kind == P_REG && v->place.type->bits >= bits) {
                op2(L, L_MOV, s->line, bits, reg_op(v->place.reg, bits), slot);
                break;
            }
            if (v->place.type->bits < bits)
                extend(L, s->line, type_signed(&v->place), v->place.type->bits,
                       place_op(&v->place, 0), bits, reg_op(R11, bits));
            else
                op2(L, L_MOV, s->line, bits, place_op(&v->place, bits), reg_op(R11, bits));
            op2(L, L_MOV, s->line, bits, reg_op(R11, bits), slot);
            break;
        case V_NUMBER:
            if (fits_imm32(v->negative, v->value)) {
                op2(L, L_MOV, s->line, 64, imm_op(v->negative, v->value, 64), out_op(pa->stack_slot, 64));
            } else {
                op2(L, L_MOV, s->line, 64, imm_op(v->negative, v->value, 64), reg_op(R11, 64));
                op2(L, L_MOV, s->line, 64, reg_op(R11, 64), out_op(pa->stack_slot, 64));
            }
            break;
        case V_DECIMAL:
            op2(L, L_MOV, s->line, 64, imm_op(0, v->place.dbits, 64), reg_op(R11, 64));
            op2(L, L_MOV, s->line, bits, reg_op(R11, bits), slot);
            break;
        default: {
            /* an address: of a string, an array or a callback */
            ArgMove m;

            memset(&m, 0, sizeof m);
            m.dst = R11;
            m.dst_bits = 64;
            m.v = v;
            if (v->kind == V_ADDRESS) {
                m.kind = M_ADDR;
                m.mem = place_op(&v->place, 64);
            } else if (v->kind == V_FUNC) {
                m.kind = M_ADDR;
                m.mem.kind = LO_MEM;
                m.mem.bits = 64;
                m.mem.base = REG_NONE;
                m.mem.index = REG_NONE;
                m.mem.scale = 1;
                m.mem.name = callee_symbol(v->func);
            } else {
                m.kind = M_STRING;
            }
            make_move(L, s, &m);
            op2(L, L_MOV, s->line, 64, reg_op(R11, 64), out_op(pa->stack_slot, 64));
            break;
        }
        }
    }
}

/*
 * Test build: a C result below 64 bits leaves junk in the rest of its
 * register, and JP10 reads only its own size (chapter 9).  Put junk
 * there, through r11, which the call destroyed anyway.
 */
static void junk_result_top(Lower *L, const Stmt *s)
{
    const Decl *d = s->decl;
    int bits = d->result_type->bits;
    unsigned long long mask;
    Reg r = d->result_reg;
    Step st;

    if (bits >= 64 || d->result_type->letter == '*')
        return;
    mask = (1ULL << bits) - 1;
    if (IS_XMM(r)) {
        st = new_step(L_SSE, s->line, 64);
        st.text = "movq";
        st.src = reg_op(r, 64);
        st.dst = reg_op(R11, 64);
        add_step(L, st);
    } else {
        op2(L, L_MOV, s->line, 64, reg_op(r, 64), reg_op(R11, 64));
    }
    op2(L, L_MOV, s->line, 64, imm_op(0, mask, 64), reg_op(RCX, 64));
    op2(L, L_AND, s->line, 64, reg_op(RCX, 64), reg_op(R11, 64));
    op2(L, L_MOV, s->line, 64, imm_op(0, 0xBADC0FFEE0DDF00DULL & ~mask, 64), reg_op(RCX, 64));
    op2(L, L_OR, s->line, 64, reg_op(RCX, 64), reg_op(R11, 64));
    if (IS_XMM(r)) {
        st = new_step(L_SSE, s->line, 64);
        st.text = "movq";
        st.src = reg_op(R11, 64);
        st.dst = reg_op(r, 64);
        add_step(L, st);
    } else {
        op2(L, L_MOV, s->line, 64, reg_op(R11, 64), reg_op(r, 64));
    }
}

/* The registers a call keeps: all but rsp, those in its changes and its
 * result register. */
static int call_keeps(const Decl *d, Reg r)
{
    if (r == RSP || decl_changes_reg(d, r))
        return 0;
    if (d->has_result && d->result_reg == r)
        return 0;
    if (d->is_syscall && r == RAX)
        return 0;
    return 1;
}

/* The way out of a function, where every return goes: fact_exit */
static char *exit_label(Lower *L)
{
    char buf[256];

    snprintf(buf, sizeof buf, "%s_exit", L->f->name);
    return xstrdup(buf);
}

static char *fail_label(Lower *L)
{
    char buf[256];

    snprintf(buf, sizeof buf, "%s_testfail", L->f->name);
    return xstrdup(buf);
}

/* The index of each argument is tested before any argument is stored or
 * loaded.  It is in a register of 64 bits: check.c refuses an argument that
 * needs a scratch register. */
static void check_arguments(Lower *L, const Stmt *s)
{
    int i;

    for (i = 0; i < s->decl->nparams; i++) {
        const Value *v = &s->values[i];

        if ((v->kind == V_ADDRESS || (v->kind == V_PLACE && v->place.kind == P_MEM))
            && v->place.addr.index != NULL)
            check_index(L, s->line, &v->place, v->place.addr.index->reg);
    }
}

static void lower_call(Lower *L, const Stmt *s)
{
    const Decl *d = s->decl;
    int i;

    check_arguments(L, s);
    if (d->is_c)
        store_stack_arguments(L, s);
    load_arguments(L, s);

    /* Test build: copy every register the call keeps, and rsp. */
    if (test_build && !d->is_syscall) {
        for (i = 0; i < REG_COUNT; i++)
            if (call_keeps(d, (Reg)i))
                op2(L, L_MOV, s->line, 64, reg_op((Reg)i, 64),
                    stack_op(L->test_slots + i, 64));
        op2(L, L_MOV, s->line, 64, reg_op(RSP, 64), stack_op(L->test_slots + RSP, 64));
    }

    if (d->is_syscall && !c_exit(d)) {
        add_step(L, new_step(L_SYSCALL, s->line, 0));
    } else if (c_exit(d)) {
        Step st = new_step(L_CALL, s->line, 0);

        st.label = "exit";      /* C's exit: C's buffers are written first */
        add_step(L, st);
    } else {
        Step st = new_step(L_CALL, s->line, 0);

        st.label = (char *)callee_symbol(d);
        add_step(L, st);
    }
    if (d->never_returns)
        return;

    /* Test build: the call must have kept its contract. */
    if (test_build && !d->is_syscall) {
        char *fail = fail_label(L);

        op2(L, L_CMP, s->line, 64, stack_op(L->test_slots + RSP, 64), reg_op(RSP, 64));
        jump(L, s->line, "jne", fail);
        for (i = 0; i < REG_COUNT; i++)
            if (call_keeps(d, (Reg)i) && !IS_XMM(i)) {
                op2(L, L_CMP, s->line, 64, stack_op(L->test_slots + i, 64), reg_op((Reg)i, 64));
                jump(L, s->line, "jne", fail);
            } else if (call_keeps(d, (Reg)i)) {
                /* an xmm register: its bits through rax, which is put back
                 * (mov leaves the flags alone) */
                op2(L, L_MOV, s->line, 64, reg_op(RAX, 64), stack_op(L->test_slots + REG_COUNT, 64));
                op2(L, L_MOV, s->line, 64, reg_op((Reg)i, 64), reg_op(RAX, 64));
                op2(L, L_CMP, s->line, 64, stack_op(L->test_slots + i, 64), reg_op(RAX, 64));
                op2(L, L_MOV, s->line, 64, stack_op(L->test_slots + REG_COUNT, 64), reg_op(RAX, 64));
                jump(L, s->line, "jne", fail);
            }
        free(fail);
    }

    /* Test build: junk in everything the call may change, but its result. */
    for (i = 0; i < d->nchanges; i++)
        if (!(d->has_result && d->changes[i] == d->result_reg))
            junk(L, s->line, d->changes[i]);
    if (test_build && d->is_c && d->has_result)
        junk_result_top(L, s);

    if (s->has_dest) {
        /* The address is made after the call, in the scratch register
         * when the result needs none to be extended. */
        int next = 0;

        prepare_place(L, s->line, (Place *)&s->dest_place, &s->scratch[s->nown],
                      s->nscratch - s->nown, &next);
        move_value(L, s->line, &s->result_place, &s->dest_place,
                   s->nown ? s->scratch[0] : REG_NONE);
        junk_scratch(L, s);
    }
}

/* ------------------------------------------------------------------ */
/* if                                                                 */
/* ------------------------------------------------------------------ */

/* An if compares with one of six relations, and the parser allows no other.
 * A new one must be added here too: until then it stops jp10, rather than
 * becoming some other test. */

/* The jump for a test that is true, by its sign. */
static const char *rel_jump(const char *rel, int is_signed)
{
    if (strcmp(rel, "=") == 0)  return "je";
    if (strcmp(rel, "!=") == 0) return "jne";
    if (strcmp(rel, "<") == 0)  return is_signed ? "jl" : "jb";
    if (strcmp(rel, "<=") == 0) return is_signed ? "jle" : "jbe";
    if (strcmp(rel, ">") == 0)  return is_signed ? "jg" : "ja";
    if (strcmp(rel, ">=") == 0) return is_signed ? "jge" : "jae";
    error_plain("internal error: an if with the relation %s", rel);
    return NULL;
}

/* The test that is true when rel is false. */
static const char *rel_not(const char *rel)
{
    if (strcmp(rel, "=") == 0)  return "!=";
    if (strcmp(rel, "!=") == 0) return "=";
    if (strcmp(rel, "<") == 0)  return ">=";
    if (strcmp(rel, "<=") == 0) return ">";
    if (strcmp(rel, ">") == 0)  return "<=";
    if (strcmp(rel, ">=") == 0) return "<";
    error_plain("internal error: an if with the relation %s", rel);
    return NULL;
}

/* The same test with its two sides swapped: a < b is b > a. */
static const char *rel_swap(const char *rel)
{
    if (strcmp(rel, "<") == 0)  return ">";
    if (strcmp(rel, "<=") == 0) return ">=";
    if (strcmp(rel, ">") == 0)  return "<";
    if (strcmp(rel, ">=") == 0) return "<=";
    if (strcmp(rel, "=") == 0 || strcmp(rel, "!=") == 0) return rel;
    error_plain("internal error: an if with the relation %s", rel);
    return NULL;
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

/*
 * One test of an if on decimals (stage 8), as C compares them: every
 * relation is false when a value is not a number, except !=.  ucomisd
 * leaves the carry and zero flags set, and the parity flag, when a value
 * is not a number, so > and >= become ja and jae, < and <= the same with
 * the sides turned round, and = and != look at the parity flag first.
 */
static void lower_dec_test(Lower *L, IfState *st, const Cond *c, const char *t, const char *f)
{
    const Place *x = &c->pleft, *y = &c->pright;
    const char *rel = c->rel;
    int size = c->bits, line = c->line;
    const char *ucomi = size == 64 ? "ucomisd" : "ucomiss";
    const Place *reg_side, *other;
    Reg xr;
    int next = 0;               /* 1: an address is in r11, until the compare */
    char buf[256];

    if (strcmp(rel, "=") != 0 && strcmp(rel, "!=") != 0 && strcmp(rel, "<") != 0
        && strcmp(rel, "<=") != 0 && strcmp(rel, ">") != 0 && strcmp(rel, ">=") != 0)
        error_plain("internal error: an if with the relation %s", rel);
    {
        Reg pool[1] = { R11 };

        prepare_place(L, line, (Place *)x, pool, 1, &next);
        prepare_place(L, line, (Place *)y, pool, 1, &next);
    }
    if (strcmp(rel, "<") == 0 || strcmp(rel, "<=") == 0) {
        reg_side = y;           /* y > x, y >= x */
        other = x;
        rel = strcmp(rel, "<") == 0 ? ">" : ">=";
    } else {
        reg_side = x;
        other = y;
    }
    xr = in_xmm_reg(reg_side) ? reg_side->reg : st->s->xscratch;
    if (!in_xmm_reg(reg_side))
        op2(L, L_MOV, line, size, dec_op(L, line, reg_side, size), reg_op(xr, size));
    sse(L, line, ucomi, dec_op(L, line, other, size), reg_op(xr, size));
    if (next > 0)
        junk(L, line, R11);         /* a mov: the flags stay */

    if (strcmp(rel, ">") == 0 || strcmp(rel, ">=") == 0) {
        const char *yes = rel[1] == '=' ? "jae" : "ja", *no = rel[1] == '=' ? "jb" : "jbe";

        if (t == NULL) {
            jump(L, line, no, f);
        } else {
            jump(L, line, yes, t);
            if (f != NULL)
                jump(L, line, "jmp", f);
        }
        return;
    }
    /* = and != : the parity flag says a value was not a number */
    snprintf(buf, sizeof buf, "%s_if%d_part%d", L->f->name, st->number, ++st->parts);
    if (strcmp(rel, "=") == 0) {
        if (t == NULL) {
            jump(L, line, "jp", f);
            jump(L, line, "jne", f);
        } else {
            jump(L, line, "jp", buf);
            jump(L, line, "je", t);
            label(L, line, buf);
            if (f != NULL)
                jump(L, line, "jmp", f);
        }
    } else {
        if (t == NULL) {
            jump(L, line, "jp", buf);
            jump(L, line, "je", f);
            label(L, line, buf);
        } else {
            jump(L, line, "jp", t);
            jump(L, line, "jne", t);
            if (f != NULL)
                jump(L, line, "jmp", f);
        }
    }
}

static void lower_block(Lower *L, const Block *b);

static void lower_cond(Lower *L, IfState *st, const Cond *c, const char *t, const char *f)
{
    int i;

    /* The call first: the other side is read after it. */
    for (i = 0; i < 2; i++)
        if (c->call[i] != NULL)
            lower_block(L, c->call[i]);
    if (c->kind == C_TEST && c->is_decimal) {
        lower_dec_test(L, st, c, t, f);
        return;
    }
    if (c->kind == C_TEST) {
        const Place *x = &c->pleft, *y = &c->pright;
        const char *rel = c->rel;
        Reg r = st->s->nscratch ? R11 : REG_NONE;
        int next = 0;           /* 1: an address is in r11, until the compare */

        /* x REL y is the flags of x - y, which is "cmp y, x".  A constant
         * must come first, so swap the sides if it is on the left. */
        if (x->kind == P_CONST) {
            const Place *tmp = x;

            x = y;
            y = tmp;
            rel = rel_swap(rel);
        }
        {
            /* An address that needs a register gets r11: check.c made
             * sure the compare itself then needs none. */
            Reg pool[1] = { R11 };

            prepare_place(L, c->line, (Place *)x, pool, 1, &next);
            prepare_place(L, c->line, (Place *)y, pool, 1, &next);
        }
        {
            int need = (y->kind == P_CONST && x->type->bits == 64
                        && !fits_imm32(y->negative, y->value))
                       || (y->kind != P_CONST && (y->type->bits != x->type->bits
                                                  || (y->kind == P_MEM && x->kind == P_MEM)));

            lower_compare(L, L_CMP, c->line, y, x, need, r);
            if (need)
                junk(L, c->line, r);    /* a mov: the flags stay */
            else if (next > 0)
                junk(L, c->line, R11);
        }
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

/* Does the block always leave by break, continue, return, trap or a call
 * that never returns?  Then no jump is needed after it. */
static int always_leaves(const Block *b)
{
    const Stmt *last;

    if (b->n == 0)
        return 0;
    last = &b->stmts[b->n - 1];
    if ((last->kind == S_BREAK || last->kind == S_CONTINUE) && last->jump == NULL)
        return 1;
    if (last->kind == S_RETURN || last->kind == S_TRAP)
        return 1;
    return last->kind == S_CALL && last->decl->never_returns;
}

/* Put back the registers a preserve block saved. */
static void restore_one(Lower *L, int line, const Stmt *block)
{
    int i;

    for (i = 0; i < block->nsaved; i++)
        op2(L, L_MOV, line, 64, stack_op(block->slot + i, 64), reg_op(block->saved[i], 64));
}

/* Leaving preserve blocks: restore from the innermost one down to number
 * 'down_to'. */
static void restore_blocks(Lower *L, int line, int down_to)
{
    int i;

    for (i = L->nblocks - 1; i >= down_to; i--)
        restore_one(L, line, L->blocks[i].stmt);
}

/* The first preserve block opened inside this loop: break and continue
 * leave it and every block after it. */
static int blocks_inside(Lower *L, const Stmt *loop)
{
    int i, depth = -1;

    for (i = 0; i < L->nloops; i++)
        if (L->open_loops[i] == loop)
            depth = i + 1;
    for (i = 0; i < L->nblocks; i++)
        if (L->blocks[i].nloops >= depth)
            return i;
    return L->nblocks;
}

/* The jump taken exactly when this one is not.  Every conditional jump
 * JP10 has must be in the table: one that is missing stops jp10, because
 * using the jump itself would send the program the wrong way. */
const char *opposite_jump(const char *j, int line)
{
    static const char *const pairs[][2] = {
        { "je", "jne" }, { "jz", "jnz" }, { "jl", "jge" }, { "jle", "jg" },
        { "jb", "jae" }, { "jbe", "ja" }, { "jo", "jno" }, { "jp", "jnp" }
    };
    size_t i;

    for (i = 0; i < sizeof pairs / sizeof pairs[0]; i++) {
        if (strcmp(pairs[i][0], j) == 0) return pairs[i][1];
        if (strcmp(pairs[i][1], j) == 0) return pairs[i][0];
    }
    error_plain("internal error: no opposite for %s on line %d\n"
                "This is a bug in jp10.", j, line);
    return NULL;
}

/* A statement without a block in it. */
static OWN_FRAME void lower_simple(Lower *L, Stmt *s)
{
    switch (s->kind) {
    case S_CALL:
        lower_call(L, s);
        break;

    case S_OP:
        lower_op(L, s);
        break;

    case S_BREAK:
    case S_CONTINUE: {
        char *to = label_name(L, "loop", s->target->number,
                              s->kind == S_BREAK ? "_end" : "");
        int from = blocks_inside(L, s->target);

        if (from == L->nblocks) {
            jump(L, s->line, s->jump != NULL ? s->jump : "jmp", to);
        } else {
            /* Leaving preserve blocks: put their registers back first.
             * With a jump, the putting back happens only if it is taken. */
            char *stay = NULL;

            if (s->jump != NULL) {
                stay = label_name(L, "skip", ++L->jumps, "");
                jump(L, s->line, opposite_jump(s->jump, s->line), stay);
            }
            restore_blocks(L, s->line, from);
            jump(L, s->line, "jmp", to);
            if (stay != NULL) {
                label(L, s->line, stay);
                free(stay);
            }
        }
        free(to);
        break;
    }

    case S_ASM: {
        int i;

        for (i = 0; i < s->nraw; i++) {
            Step st = new_step(L_RAW, s->raw_line[i], 0);

            st.text = s->raw[i];
            st.amount = s->line;
            add_step(L, st);
        }
        /* Test build: junk in what the block changes, but its result. */
        for (i = 0; i < s->asm_decl->nchanges; i++)
            if (!(s->asm_decl->has_result && s->asm_decl->changes[i] == s->asm_decl->result_reg))
                junk(L, s->body.close_line, s->asm_decl->changes[i]);
        break;
    }

    case S_RETURN: {
        char *out = exit_label(L);

        if (s->has_value) {
            int next = 0;

            prepare_place(L, s->line, &s->dest_place, s->scratch, s->nscratch, &next);
            move_value(L, s->line, &s->dest_place, &s->result_place, REG_NONE);
        }
        restore_blocks(L, s->line, 0);
        jump(L, s->line, "jmp", out);
        free(out);
        break;
    }

    case S_TRAP:
        add_step(L, new_step(L_UD2, s->line, 0));
        break;

    case S_RESTORE: {
        int r;

        for (r = 0; r < REG_COUNT; r++) {
            const Stmt *from = s->from[r];
            int i;

            if (from == NULL)
                continue;
            for (i = 0; i < from->nsaved; i++)
                if (from->saved[i] == (Reg)r)
                    op2(L, L_MOV, s->line, 64, stack_op(from->slot + i, 64),
                        reg_op((Reg)r, 64));
        }
        break;
    }

    default:
        break;                          /* lower_stmt's */
    }
}

static OWN_FRAME void save_regs(Lower *L, const Stmt *s)
{
    int i;

    for (i = 0; i < s->nsaved; i++)
        op2(L, L_MOV, s->line, 64, reg_op(s->saved[i], 64), stack_op(s->slot + i, 64));
}

static void lower_stmt(Lower *L, Stmt *s)
{
    switch (s->kind) {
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
                jump_out(L, skip);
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
        {
            MapLoop *all = grow_one(L->f->loops, (size_t)L->f->nloops, sizeof *all);
            MapLoop *one = &all[L->f->nloops++];

            L->f->loops = all;
            one->label = xstrdup(top);
            one->name = s->loop_name;
            one->line = s->line;
            one->end_line = s->body.close_line;
            one->left_out = 0;
        }
        L->open_loops = xrealloc(L->open_loops, (L->nloops + 1) * sizeof *L->open_loops);
        L->open_loops[L->nloops++] = s;
        lower_block(L, &s->body);
        L->nloops--;
        if (!always_leaves(&s->body) || s->bottom != NULL)
            jump(L, s->body.close_line, s->bottom != NULL ? s->bottom : "jmp", top);
        label(L, s->body.close_line, end);
        free(top);
        free(end);
        break;
    }

    case S_PRINT:
        lower_block(L, &s->body);
        break;

    case S_PRESERVE:
        save_regs(L, s);
        if (s->has_block) {
            L->blocks = xrealloc(L->blocks, (L->nblocks + 1) * sizeof *L->blocks);
            L->blocks[L->nblocks].stmt = s;
            L->blocks[L->nblocks].nloops = L->nloops;
            L->nblocks++;
            lower_block(L, &s->body);
            L->nblocks--;
            if (!always_leaves(&s->body))
                restore_one(L, s->body.close_line, s);
        }
        break;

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
        junk(L, s->line, s->xscratch);      /* the test build: xmm15 after use */
        lower_block(L, &s->body);
        if (s->has_else) {
            if (!always_leaves(&s->body))
                jump_out(L, end);
            label(L, s->else_line, other);
            junk(L, s->else_line, s->xscratch);
            lower_block(L, &s->other);
            free(other);
        }
        label(L, s->has_else ? s->other.close_line : s->body.close_line, end);
        free(end);
        break;
    }

    default:
        lower_simple(L, s);
        break;
    }
}

static void lower_block(Lower *L, const Block *b)
{
    int i;

    for (i = 0; i < b->n; i++)
        lower_stmt(L, &b->stmts[i]);
}

/* ------------------------------------------------------------------ */
/* Functions                                                          */
/* ------------------------------------------------------------------ */

/* Give each preserve its stack slots, one for each register it saves. */
static int assign_slots(Block *b, int next)
{
    int i;

    for (i = 0; i < b->n; i++) {
        Stmt *s = &b->stmts[i];

        if (s->kind == S_PRESERVE) {
            s->slot = next;
            next += s->nsaved;
        }
        next = assign_slots(&s->body, next);
        next = assign_slots(&s->other, next);
    }
    return next;
}

/*
 * A return at the very end jumps to the way out, which comes next anyway:
 * leave that jump out.  Only labels may lie between them, since a label
 * is no instruction.
 */
static void drop_jump_to(Lower *L, const char *label_text)
{
    LFunc *f = L->f;
    int i = f->nsteps - 1;

    while (i >= 0 && f->steps[i].kind == L_LABEL)
        i--;
    if (i >= 0 && f->steps[i].kind == L_JUMP && strcmp(f->steps[i].cond, "jmp") == 0
        && strcmp(f->steps[i].label, label_text) == 0) {
        free(f->steps[i].label);
        memmove(&f->steps[i], &f->steps[i + 1], (size_t)(f->nsteps - i - 1) * sizeof *f->steps);
        f->nsteps--;
    }
}

/* Is this register empty on entry to the function (chapter 5)? */
static int out_slots(const Block *b);

static int out_slots_in_cond(const Cond *c)
{
    int most = 0, i, n;

    for (i = 0; i < 2; i++)
        if (c->call[i] != NULL)
            most = out_slots(c->call[i]);
    for (i = 0; i < c->nkids; i++)
        if ((n = out_slots_in_cond(c->kids[i])) > most)
            most = n;
    return most;
}

/* The most 8-byte stack slots a C call in this block takes (stage 8). */
static int out_slots(const Block *b)
{
    int most = 0, i, n;

    for (i = 0; i < b->n; i++) {
        const Stmt *s = &b->stmts[i];

        if (s->kind == S_CALL && s->decl != NULL && s->decl->is_c && s->decl->nstack > most)
            most = s->decl->nstack;
        if (s->cond != NULL && (n = out_slots_in_cond(s->cond)) > most)
            most = n;
        if ((n = out_slots(&s->body)) > most)
            most = n;
        if ((n = out_slots(&s->other)) > most)
            most = n;
    }
    return most;
}

static int empty_on_entry(const Decl *d, Reg r)
{
    int i;

    for (i = 0; i < d->nparams; i++)
        if (d->params[i].reg == r)
            return 0;
    return 1;
}

/*
 * A function: reserve its stack space, run its body, and leave through
 * one closing step that gives the space back.  start never leaves.
 */
static void lower_function(Lower *L, const FuncDef *fd)
{
    const Decl *d = fd->decl;
    int slots = assign_slots((Block *)&fd->body, 0), frame, i;
    long long stack_bytes;
    char *out;

    if (test_build) {
        L->test_slots = slots;
        slots += REG_COUNT + 1;         /* and one to keep rax in */
    }
    /* The frame: the arguments C takes on the stack (stage 8), preserve
     * slots, the test build's slots, then the stack names, rounded up to
     * whole 8-byte slots. */
    current_out = uses_c ? out_slots(&fd->body) * 8 : 0;
    L->stack_base = current_out + (long long)slots * 8;
    current_def = fd;
    current_stack_base = L->stack_base;
    stack_bytes = (fd->stack_size + 7) / 8 * 8;
    if (L->stack_base + stack_bytes > 0x7FFFFFFFLL)
        error_at(L->prog->src->path, fd->line, "the stack names of %s take %lld bytes, which is "
                 "too many\nPut large arrays in buffers.", fd->name, stack_bytes);
    frame = (int)(L->stack_base + stack_bytes);
    /* With C, rsp is a multiple of 16 at every call (chapter 9): each
     * function is entered by a call, 8 bytes past one, so the frame
     * brings it back. */
    if (uses_c && frame % 16 != 8)
        frame += 8;
    L->f->frame = frame;
    L->f->stack_base = L->stack_base;

    /* start's program arguments (chapter 5): Linux leaves the count at
     * the stack pointer and the list of pointers straight after it. */
    if (L->f->is_entry && uses_c) {
        /* start as C's main: the count (an int) in edi, the list in rsi */
        Reg rc = d->nparams > 0 ? d->params[0].reg : REG_NONE;
        Reg rv = d->nparams > 1 ? d->params[1].reg : REG_NONE;

        if (rc == RSI && rv == RDI) {
            op2(L, L_XCHG, fd->line, 64, reg_op(RSI, 64), reg_op(RDI, 64));
            extend(L, fd->line, 1, 32, reg_op(RSI, 0), 64, reg_op(RSI, 64));
        } else if (rc == RSI) {
            if (rv != REG_NONE)
                op2(L, L_MOV, fd->line, 64, reg_op(RSI, 64), reg_op(rv, 64));
            extend(L, fd->line, 1, 32, reg_op(RDI, 0), 64, reg_op(rc, 64));
        } else {
            if (rc != REG_NONE)
                extend(L, fd->line, 1, 32, reg_op(RDI, 0), 64, reg_op(rc, 64));
            if (rv != REG_NONE && rv != RSI)
                op2(L, L_MOV, fd->line, 64, reg_op(RSI, 64), reg_op(rv, 64));
        }
    } else if (L->f->is_entry) {
        for (i = 0; i < d->nparams; i++) {
            LOperand at = stack_op(0, 64);

            if (i == 0) {
                op2(L, L_MOV, fd->line, 64, at, reg_op(d->params[i].reg, 64));
            } else {
                Step st = new_step(L_LEA, fd->line, 64);

                at.kind = LO_MEM;
                at.base = RSP;
                at.index = REG_NONE;
                at.scale = 1;
                at.disp = 8;
                st.src = at;
                st.dst = reg_op(d->params[i].reg, 64);
                add_step(L, st);
            }
        }
    }

    if (frame > 0) {
        Step st = new_step(L_STACK, fd->line, 64);

        st.amount = frame;
        add_step(L, st);
    }

    /* Test build: junk on the stack names, which start empty. */
    if (test_build) {
        long long at;

        for (at = 0; at < stack_bytes; at += 8) {
            LOperand o = stack_op(0, 64);

            o.offset = (int)(L->stack_base + at);
            op2(L, L_MOV, fd->line, 64, imm_op(0, 0x5BADF00DULL + (unsigned long long)at, 64), o);
        }
    }

    /* Test build: junk in the registers that start out empty and that
     * the function may change. */
    for (i = 0; i < REG_COUNT && test_build; i++) {
        Reg r = (Reg)i;

        if (r == RSP || !empty_on_entry(d, r))
            continue;
        if (L->f->is_entry || d->never_returns || decl_changes_reg(d, r)
            || (d->has_result && d->result_reg == r))
            junk(L, fd->line, r);
    }

    lower_block(L, &fd->body);

    /* The way out: every return jumps here.  start never leaves. */
    if (!L->f->is_entry && !d->never_returns) {
        out = exit_label(L);
        drop_jump_to(L, out);
        label(L, fd->end_line, out);
        free(out);
        if (frame > 0) {
            Step st = new_step(L_STACK, fd->end_line, 64);

            st.amount = -frame;
            add_step(L, st);
        }
        add_step(L, new_step(L_RET, fd->end_line, 0));
    }

    /* Test build: a broken contract stops the program with status 99. */
    if (test_build) {
        char *fail = fail_label(L);

        label(L, fd->end_line, fail);
        op2(L, L_MOV, fd->end_line, 32, imm_op(0, 99, 32), reg_op(RDI, 32));
        op2(L, L_MOV, fd->end_line, 32, imm_op(0, 60, 32), reg_op(RAX, 32));
        add_step(L, new_step(L_SYSCALL, fd->end_line, 0));
        free(fail);
    }

    /* --check: the failure exits.  Each takes its value into rsi before
     * the shared routine writes the message. */
    for (i = 0; i < L->nfails; i++) {
        Step *st = &L->fails[i];

        label(L, st->line, L->fail_labels[i]);
        if (st->bits != 2)
            extend(L, st->line, st->bits, st->from_bits, st->src, 64, reg_op(RSI, 64));
        add_step(L, *st);
        free(L->fail_labels[i]);
    }
    free(L->fails);
    free(L->fail_labels);
}

/* ------------------------------------------------------------------ */
/* The whole program                                                  */
/* ------------------------------------------------------------------ */

static DataLine *add_line(DataVar *v, int size)
{
    DataLine *l;

    v->lines = grow_one(v->lines, (size_t)v->nlines, sizeof *v->lines);
    l = &v->lines[v->nlines++];
    memset(l, 0, sizeof *l);
    l->size = size;
    return l;
}

/* The lines of one starting value, in the order of its type and not of the
 * values: a field that is not given is zeros, on a line of its own.  A string
 * written in data is stored in .rodata with the text, under the next number. */
static void lower_value(Lowered *low, DataVar *v, const DataValue *val, const Type *type)
{
    DataLine *l;
    int i, j;

    if (type->letter == 's') {
        for (i = 0; i < type->sdef->nfields; i++) {
            const Field *f = &type->sdef->fields[i];

            for (j = 0; j < val->nvalues && val->values[j].place != i; j++)
                ;
            if (j < val->nvalues)
                lower_value(low, v, &val->values[j], f->type);
            else
                add_line(v, 0)->value = (unsigned long long)f->size;
        }
        return;
    }
    if (type->letter == 'a') {
        for (i = 0; i < val->nvalues; i++)
            lower_value(low, v, &val->values[i], type->to);
        return;
    }

    l = add_line(v, type->letter == '*' ? 8 : type->bits / 8);
    l->negative = val->negative;
    l->value = val->number;
    if (val->text != NULL && val->text->name != NULL) {
        l->label = (char *)symbol(val->text->name);
        l->is_text = 1;
    } else if (val->text != NULL) {
        DataItem item;

        memset(&item, 0, sizeof item);
        item.number = ++low->nstrings;
        item.line = v->line;
        item.bytes = val->text->bytes;
        item.len = val->text->len;
        item.file = v->file;
        item.in_data = 1;
        add_data(low, item);
        l->label = xmalloc(32);
        sprintf(l->label, ".Lstr%d", item.number);
    }
}

/* One program or library: its text, data, buffers and functions.  A
 * library gives only the functions a program reaches; leave_out_texts
 * then drops the text entries nothing uses. */
static void lower_one(Lowered *low, const Program *prog, int file)
{
    int *text_index = xmalloc((size_t)prog->ntexts * sizeof *text_index + 1);
    int i;

    current_lib = prog->is_library ? prog->name : NULL;
    current_prog = prog;

    /* The text section, in the order it was written.  Another library's
     * public entry is only a name here: that library writes it out. */
    for (i = 0; i < prog->ntexts; i++) {
        DataItem item;

        memset(&item, 0, sizeof item);
        item.name = (char *)symbol(prog->texts[i].name);
        item.number = 0;
        item.line = prog->texts[i].line;
        item.bytes = prog->texts[i].bytes;
        item.len = prog->texts[i].len;
        item.file = file;
        item.elsewhere = prog->texts[i].lib != NULL;
        text_index[i] = add_data(low, item);
    }

    /* The data section. */
    for (i = 0; i < prog->ndatas; i++) {
        const DataEntry *d = &prog->datas[i];
        DataVar v;

        if (d->lib != NULL)
            continue;   /* another library's: written out there */
        memset(&v, 0, sizeof v);
        v.name = (char *)symbol(d->name);
        v.line = d->line;
        v.file = file;
        v.align = d->align;
        v.size = d->size;
        lower_value(low, &v, &d->value, d->type);
        low->vars = xrealloc(low->vars, (low->nvars + 1) * sizeof *low->vars);
        low->vars[low->nvars++] = v;
    }

    /* The buffers section. */
    for (i = 0; i < prog->nbufs; i++) {
        BufEntry b = prog->bufs[i];

        if (b.lib != NULL)
            continue;
        b.name = (char *)symbol(b.name);
        b.file = file;
        low->bufs = xrealloc(low->bufs, (low->nbufs + 1) * sizeof *low->bufs);
        low->bufs[low->nbufs++] = b;
    }

    for (i = 0; i < prog->nfuncs; i++) {
        const FuncDef *fd = &prog->funcs[i];
        Lower L;
        LFunc f;

        if (prog->is_library && !fd->decl->reached)
            continue;   /* nothing reaches it: left out */
        memset(&f, 0, sizeof f);
        f.name = (char *)(prog->is_library && !fd->decl->is_public ? symbol(fd->name)
                                                                    : fd->name);
        if (is_c_name(fd->name))
            f.name = (char *)renamed(NULL, fd->name);
        f.line = fd->line;
        f.end_line = fd->end_line;
        f.is_entry = !prog->is_library && strcmp(fd->name, "start") == 0;
        if (f.is_entry && uses_c)
            f.name = "main";        /* C starts first, and calls start as main */
        f.uses_c = uses_c;
        f.file = file;

        memset(&L, 0, sizeof L);
        L.low = low;
        L.f = &f;
        L.prog = prog;
        L.def = fd;
        L.text_index = text_index;
        lower_function(&L, fd);

        low->funcs = xrealloc(low->funcs, (low->nfuncs + 1) * sizeof *low->funcs);
        low->funcs[low->nfuncs++] = f;
    }
    current_lib = NULL;
    current_prog = NULL;
    free(text_index);
}

/* Does a line of an asm block, or a comment on it, have this name? */
int line_names(const char *line, const char *name)
{
    size_t n = strlen(name);
    const char *at;

    for (at = line; (at = strstr(at, name)) != NULL; at++)
        if ((at == line || !(isalnum((unsigned char)at[-1]) || at[-1] == '_'))
            && !(isalnum((unsigned char)at[n]) || at[n] == '_'))
            return 1;
    return 0;
}

/* The text entry of this name is used, in the file that names it and in
 * the library it is in. */
static void use_text(Lowered *low, const char *name)
{
    int i;

    for (i = 0; name != NULL && i < low->ndata; i++)
        if (low->data[i].unused && strcmp(low->data[i].name, name) == 0)
            low->data[i].unused = 0;
}

/*
 * Only the text entries a program uses go into it, as only the functions
 * it reaches do: a description file such as sdl2 has hundreds.  An entry
 * is used when the code that goes out has its address, when a variable in
 * data holds it, or when an asm block names it; NAME.len is a number by
 * now and needs no text.  An asm block may also make names no line of it
 * has: a macro (its arguments are written \n) or a file it includes; then
 * every text stays.  A library shown on its own keeps all of its
 * entries: whoever uses it may name any of them.
 */
static void leave_out_texts(Lowered *low, int is_library)
{
    int i, j, k, all = 0;

    for (i = 0; i < low->nfuncs && !all; i++)
        for (j = 0; j < low->funcs[i].nsteps; j++) {
            const Step *s = &low->funcs[i].steps[j];

            if (s->kind == L_RAW && (strchr(s->text, '\\') != NULL
                                     || strstr(s->text, ".include") != NULL))
                all = 1;
        }
    if (all)
        return;                 /* unused is 0 from the start */

    for (i = 0; i < low->ndata; i++)
        low->data[i].unused = low->data[i].name != NULL && !(is_library && low->data[i].file == 1);
    for (i = 0; i < low->nfuncs; i++)
        for (j = 0; j < low->funcs[i].nsteps; j++) {
            const Step *s = &low->funcs[i].steps[j];

            if (s->kind == L_LOAD_ADDRESS)
                use_text(low, low->data[s->data].name);
            if (s->kind == L_RAW)
                for (k = 0; k < low->ndata; k++)
                    if (low->data[k].unused && line_names(s->text, low->data[k].name))
                        use_text(low, low->data[k].name);
            use_text(low, s->src.name);
            if (s->src2 != NULL)
                use_text(low, s->src2->name);
            use_text(low, s->dst.name);
        }
    for (i = 0; i < low->nvars; i++)
        for (j = 0; j < low->vars[i].nlines; j++)
            if (low->vars[i].lines[j].is_text)
                use_text(low, low->vars[i].lines[j].label);
}

Lowered *lower_program(const Program *prog)
{
    Lowered *low = xmalloc(sizeof *low);
    int k;

    memset(low, 0, sizeof *low);
    low->path = prog->src->path;
    low->nfiles = 1 + prog->nlibs;
    low->files = xmalloc((size_t)low->nfiles * sizeof *low->files);
    low->srcs = xmalloc((size_t)low->nfiles * sizeof *low->srcs);
    for (k = 0; k < low->nfiles; k++) {
        low->srcs[k] = k == 0 ? prog->src : prog->libs[k - 1]->src;
        low->files[k] = low->srcs[k]->path;
    }

    /* The names C owns, in a program that uses C (stage 8). */
    uses_c = prog->uses_c;
    nc_names = 0;
    free(c_name_table.slots);
    memset(&c_name_table, 0, sizeof c_name_table);
    low->uses_c = uses_c;
    if (uses_c) {
        int i;

        c_names = xmalloc(sizeof *c_names * 2);
        c_names[nc_names++] = "main";
        c_names[nc_names++] = "exit";
        for (k = -1; k < prog->nlibs; k++) {
            const Program *p = k < 0 ? prog : prog->libs[k];

            for (i = 0; i < p->ndecls; i++)
                if (p->decls[i].is_c && p->decls[i].lib == NULL && !is_c_name(p->decls[i].name)) {
                    c_names = xrealloc(c_names, (size_t)(nc_names + 1) * sizeof *c_names);
                    c_names[nc_names++] = p->decls[i].name;
                }
        }
        for (k = 0; k < prog->nlibs; k++)
            for (i = 0; i < prog->libs[k]->nlinks; i++) {
                low->links = xrealloc(low->links, (size_t)(low->nlinks + 1) * sizeof *low->links);
                low->links[low->nlinks++] = prog->libs[k]->links[i];
            }
    }

    lower_one(low, prog, 1);
    for (k = 0; k < prog->nlibs; k++)
        lower_one(low, prog->libs[k], k + 2);
    leave_out_texts(low, prog->is_library);
    return low;
}

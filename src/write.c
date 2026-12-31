/*
 * write.c - step 5: print the lowered program as GAS, in AT&T format.
 *
 * This is the only file that knows how GAS spells things: register
 * names such as %edi, instruction names such as movl, labels, and the
 * directives gdb needs:
 *
 *   .file / .loc        which source line each instruction came from
 *   .section / .text    which part of the program each line goes in
 *   .data               the variables of the data section
 *   .bss                the buffers, which start as zeros
 *   .type / .size       where each function starts and ends
 *   .cfi_startproc /
 *   .cfi_endproc        so gdb can show the call stack
 *
 * and, at each .loc, a label for the line map (map.c), with a table of them
 * all at the end.
 *
 * The output is first collected as a list of lines, each tagged with the
 * source line it belongs to.  write_gas prints them all, in order, as
 * the .s file.  write_listing prints each source line followed by the
 * lines tagged with it, for "jp10 asm".
 */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "jp10.h"

/* ------------------------------------------------------------------ */
/* Collecting the output                                              */
/* ------------------------------------------------------------------ */

typedef struct {
    int tag;        /* the source line it belongs to, or 0 */
    int file;       /* the source file of that line: 1 the program, then
                       each library */
    int hidden;     /* left out of the listing: .file, .loc and the line map's */
    int asm_line;   /* a line of an asm block: the block's own line, or 0 */
    int is_label;   /* "name:" rather than an instruction or directive */
    char *op;       /* the label, or the instruction or directive name */
    char *args;     /* what follows the name; may be empty */
} OutLine;

typedef struct {
    OutLine *lines;
    int count;
    int passing;    /* only the last line is kept: each is written to TO, or left
                       out if that is NULL, when the next one comes */
    FILE *to;
} Output;

static OutLine *newest(const Output *out)
{
    return &out->lines[out->passing ? 0 : out->count - 1];
}

/* When only the last line is kept: it is done. */
static void pass_line(Output *out)
{
    OutLine *l = out->lines;

    if (out->count == 0)
        return;
    if (out->to != NULL) {
        if (l->is_label)
            fprintf(out->to, "%s:\n", l->op);
        else if (l->args[0] == '\0')
            fprintf(out->to, "\t%s\n", l->op);
        else
            fprintf(out->to, "\t%s\t%s\n", l->op, l->args);
    }
    free(l->op);
    free(l->args);
}

/* The source file the lines emitted now belong to. */
static int cur_file = 1;

static void emit(Output *out, int tag, int hidden, const char *op, const char *fmt, ...)
{
    char *args;
    va_list ap;
    OutLine *l;
    int n;

    /* As long as it needs to be: a long string is one line. */
    va_start(ap, fmt);
    n = vsnprintf(NULL, 0, fmt, ap);
    va_end(ap);
    args = xmalloc((size_t)n + 1);
    va_start(ap, fmt);
    vsnprintf(args, (size_t)n + 1, fmt, ap);
    va_end(ap);

    if (out->passing)
        pass_line(out);
    if (!out->passing || out->count == 0)
        out->lines = grow_one(out->lines, (size_t)out->count, sizeof *out->lines);
    out->count++;
    l = newest(out);
    l->tag = tag;
    l->file = cur_file;
    l->hidden = hidden;
    l->asm_line = 0;
    l->is_label = 0;
    l->op = xstrdup(op);
    l->args = args;
}

static void emit_label(Output *out, int tag, const char *name)
{
    emit(out, tag, 0, name, "");
    newest(out)->is_label = 1;
}

/* ------------------------------------------------------------------ */
/* GAS spelling                                                       */
/* ------------------------------------------------------------------ */

/* Register names for each size, in the order of Reg. */
static const char *const gas_reg64[REG_COUNT] = {
    "%rax", "%rbx", "%rcx", "%rdx", "%rsi", "%rdi", "%rbp", "%rsp",
    "%r8", "%r9", "%r10", "%r11", "%r12", "%r13", "%r14", "%r15"
};
static const char *const gas_reg32[REG_COUNT] = {
    "%eax", "%ebx", "%ecx", "%edx", "%esi", "%edi", "%ebp", "%esp",
    "%r8d", "%r9d", "%r10d", "%r11d", "%r12d", "%r13d", "%r14d", "%r15d"
};
static const char *const gas_reg16[REG_COUNT] = {
    "%ax", "%bx", "%cx", "%dx", "%si", "%di", "%bp", "%sp",
    "%r8w", "%r9w", "%r10w", "%r11w", "%r12w", "%r13w", "%r14w", "%r15w"
};
static const char *const gas_reg8[REG_COUNT] = {
    "%al", "%bl", "%cl", "%dl", "%sil", "%dil", "%bpl", "%spl",
    "%r8b", "%r9b", "%r10b", "%r11b", "%r12b", "%r13b", "%r14b", "%r15b"
};

static const char *const gas_xmm[16] = {
    "%xmm0", "%xmm1", "%xmm2", "%xmm3", "%xmm4", "%xmm5", "%xmm6", "%xmm7",
    "%xmm8", "%xmm9", "%xmm10", "%xmm11", "%xmm12", "%xmm13", "%xmm14", "%xmm15"
};

static const char *reg_name(Reg r, int bits)
{
    if (IS_XMM(r))
        return gas_xmm[r - XMM0];     /* every size: the same name */
    switch (bits) {
    case 8:  return gas_reg8[r];
    case 16: return gas_reg16[r];
    case 32: return gas_reg32[r];
    default: return gas_reg64[r];
    }
}

/* The size letter GAS puts after an instruction name: movb, movw ... */
static char suffix(int bits)
{
    switch (bits) {
    case 8:  return 'b';
    case 16: return 'w';
    case 32: return 'l';
    default: return 'q';
    }
}

/* A name may have any length, so the room for a text with one grows. */
static void make_room(char **buf, size_t *size, size_t need)
{
    if (need > *size) {
        *size = need + 300;
        *buf = xrealloc(*buf, *size);
    }
}

/* A generated label: start_loop1 becomes .Lstart_loop1, so it never
 * matches a name of the program's and stays out of the symbol table. */
static const char *label_text(const char *name)
{
    static char *buf;
    static size_t size;

    make_room(&buf, &size, strlen(name) + 3);
    sprintf(buf, ".L%s", name);
    return buf;
}

/* The label of a data item: its text name, or .LstrN for a string
 * written in the code.  .L labels stay out of the symbol table. */
static const char *data_label(const DataItem *d)
{
    static char buf[300];

    if (d->name != NULL)
        return d->name;
    if (d->is_bits)
        snprintf(buf, sizeof buf, ".Lf%d", d->number);
    else
        snprintf(buf, sizeof buf, ".Lstr%d", d->number);
    return buf;
}

/* Bytes as a GAS string, with the quotes: "Hello World\n" */
static char *quote_bytes(const char *bytes, int len)
{
    char *s = xmalloc((size_t)len * 4 + 3);
    char *p = s;
    int i;

    *p++ = '"';
    for (i = 0; i < len; i++) {
        unsigned char c = (unsigned char)bytes[i];

        if (c == '\n')      { *p++ = '\\'; *p++ = 'n'; }
        else if (c == '\t') { *p++ = '\\'; *p++ = 't'; }
        else if (c == '"')  { *p++ = '\\'; *p++ = '"'; }
        else if (c == '\\') { *p++ = '\\'; *p++ = '\\'; }
        else if (c >= 32 && c < 127) *p++ = (char)c;
        else {
            /* Always three octal digits, so a digit after it is not
             * read as part of the escape. */
            sprintf(p, "\\%03o", c);
            p += 4;
        }
    }
    *p++ = '"';
    *p = '\0';
    return s;
}

/* Does the value fit in a sign-extended 32-bit constant? */
static int fits_imm32(int negative, unsigned long long value)
{
    return negative ? value <= 0x80000000ULL : value <= 0x7FFFFFFFULL;
}

/* An address: total(%rip), items+4(,%r11,4), 8(%rsp), -2(%rbx,%rcx,8) */
static void address(char *b, size_t size, const LOperand *o)
{
    char disp[64] = "";

    if (o->name != NULL) {
        if (o->disp > 0)
            snprintf(disp, sizeof disp, "+%lld", o->disp);
        else if (o->disp < 0)
            snprintf(disp, sizeof disp, "%lld", o->disp);
        if (o->index == REG_NONE)
            snprintf(b, size, "%s%s(%%rip)", o->name, disp);
        else
            /* With an index, the absolute address: the program is linked
             * at a fixed low address (chapter 6). */
            snprintf(b, size, "%s%s(,%s,%d)", o->name, disp, gas_reg64[o->index], o->scale);
        return;
    }
    if (o->disp != 0)
        snprintf(disp, sizeof disp, "%lld", o->disp);
    if (o->index == REG_NONE)
        snprintf(b, size, "%s(%s)", disp, gas_reg64[o->base]);
    else
        snprintf(b, size, "%s(%s,%s,%d)", disp, gas_reg64[o->base], gas_reg64[o->index],
                 o->scale);
}

/* One operand as GAS writes it: $5, %r12d, total(%rip) */
static const char *operand(const LOperand *o)
{
    static char *buf[4];
    static size_t sizes[4];
    static int which = 0;
    int turn = which++ % 4;
    size_t size;
    char *b;

    /* besides the name: a number, registers and signs, far below 100 bytes */
    make_room(&buf[turn], &sizes[turn], (o->name != NULL ? strlen(o->name) : 0) + 100);
    b = buf[turn];
    size = sizes[turn];
    switch (o->kind) {
    case LO_IMM:
        snprintf(b, size, "$%s%llu", o->negative ? "-" : "", o->value);
        break;
    case LO_REG:
        snprintf(b, size, "%s", reg_name(o->reg, o->bits));
        break;
    case LO_MEM:
        address(b, size, o);
        break;
    case LO_STACK:
        snprintf(b, size, "%d(%%rsp)", o->offset);
        break;
    default:
        b[0] = '\0';
    }
    return b;
}

/* An instruction name with its size letter: "add" and 32 give "addl". */
static const char *sized(const char *name, int bits)
{
    static char buf[2][16];
    static int which = 0;
    char *b = buf[which++ % 2];

    snprintf(b, 16, "%s%c", name, suffix(bits));
    return b;
}

static int is_xmm_op(const LOperand *o)
{
    return o->kind == LO_REG && IS_XMM(o->reg);
}

static void emit_mov(Output *out, const Step *s)
{
    const LOperand *src = &s->src, *dst = &s->dst;

    /* A decimal (stage 8): movsd or movss between xmm registers and
     * memory; movq or movd between an xmm register and a whole-number
     * register, the same bits. */
    if (is_xmm_op(src) || is_xmm_op(dst)) {
        int gpr = (src->kind == LO_REG && !is_xmm_op(src))
                  || (dst->kind == LO_REG && !is_xmm_op(dst));
        const char *op = gpr ? (s->bits == 32 ? "movd" : "movq")
                             : (s->bits == 32 ? "movss" : "movsd");

        emit(out, s->line, 0, op, "%s, %s", operand(src), operand(dst));
        return;
    }

    if (src->kind == LO_IMM && dst->kind == LO_REG && s->bits == 64) {
        LOperand d32 = *dst;

        /* 0 to 4294967295: writing the 32-bit half clears the top half
         * (chapter 4).  Other values that fit in 32 bits with their sign:
         * movq.  Anything larger: movabsq. */
        d32.bits = 32;
        if (!src->negative && src->value <= 0xFFFFFFFFULL)
            emit(out, s->line, 0, "movl", "%s, %s", operand(src), operand(&d32));
        else if (fits_imm32(src->negative, src->value))
            emit(out, s->line, 0, "movq", "%s, %s", operand(src), operand(dst));
        else
            emit(out, s->line, 0, "movabsq", "%s, %s", operand(src), operand(dst));
        return;
    }
    emit(out, s->line, 0, sized("mov", s->bits), "%s, %s", operand(src), operand(dst));
}

static void emit_step(Output *out, const Lowered *low, const Step *s)
{
    static const char *const names[] = {
        [L_ADD] = "add", [L_SUB] = "sub", [L_AND] = "and", [L_OR] = "or",
        [L_XOR] = "xor", [L_CMP] = "cmp", [L_TEST] = "test",
        [L_INC] = "inc", [L_DEC] = "dec", [L_NEG] = "neg", [L_NOT] = "not",
        [L_SHL] = "shl", [L_SHR] = "shr", [L_SAR] = "sar", [L_ROL] = "rol",
        [L_ROR] = "ror", [L_IMUL] = "imul"
    };
    char ext[16];

    switch (s->kind) {
    case L_MOV:
        emit_mov(out, s);
        break;
    case L_MOVSX:
    case L_MOVZX:
        /* movsbl, movzwq, movslq ...: the source size, then the result size */
        snprintf(ext, sizeof ext, "mov%c%c%c", s->kind == L_MOVSX ? 's' : 'z',
                 suffix(s->from_bits), suffix(s->bits));
        emit(out, s->line, 0, ext, "%s, %s", operand(&s->src), operand(&s->dst));
        break;
    case L_ADD: case L_SUB: case L_AND: case L_OR: case L_XOR:
    case L_CMP: case L_TEST: case L_IMUL:
    case L_SHL: case L_SHR: case L_SAR: case L_ROL: case L_ROR:
        emit(out, s->line, 0, sized(names[s->kind], s->bits), "%s, %s",
             operand(&s->src), operand(&s->dst));
        break;
    case L_IMUL3:
        emit(out, s->line, 0, sized("imul", s->bits), "%s, %s, %s",
             operand(&s->src), operand(s->src2), operand(&s->dst));
        break;
    case L_INC: case L_DEC: case L_NEG: case L_NOT:
        emit(out, s->line, 0, sized(names[s->kind], s->bits), "%s", operand(&s->dst));
        break;
    case L_LOAD_ADDRESS:
        emit(out, s->line, 0, "leaq", "%s(%%rip), %s",
             data_label(&low->data[s->data]), operand(&s->dst));
        break;
    case L_SYSCALL:
        emit(out, s->line, 0, "syscall", "");
        break;
    case L_XCHG:
        if (is_xmm_op(&s->src) && is_xmm_op(&s->dst)) {
            /* No xchg for xmm registers: three xorpd swap them, needing no
             * other register (stage 8). */
            emit(out, s->line, 0, "xorpd", "%s, %s", operand(&s->src), operand(&s->dst));
            emit(out, s->line, 0, "xorpd", "%s, %s", operand(&s->dst), operand(&s->src));
            emit(out, s->line, 0, "xorpd", "%s, %s", operand(&s->src), operand(&s->dst));
        } else if (is_xmm_op(&s->src) || is_xmm_op(&s->dst)) {
            /* lower.c carries such a value through r11 instead */
            error_plain("internal error: an xchg between an xmm register and a whole-number "
                        "one, on line %d\nThis is a bug in jp10.", s->line);
        } else {
            emit(out, s->line, 0, "xchgq", "%s, %s", operand(&s->src), operand(&s->dst));
        }
        break;
    case L_SSE:
        if (s->src.kind == LO_NONE)
            emit(out, s->line, 0, s->text, "%s", operand(&s->dst));
        else
            emit(out, s->line, 0, s->text, "%s, %s", operand(&s->src), operand(&s->dst));
        break;
    case L_JUMP:
        emit(out, s->line, 0, s->cond, "%s", label_text(s->label));
        break;
    case L_CALL:
        emit(out, s->line, 0, "call", "%s", s->label);
        break;
    case L_RET:
        emit(out, s->line, 0, "ret", "");
        break;
    case L_UD2:
        emit(out, s->line, 0, "ud2", "");
        break;
    case L_STACK:
        /* gdb follows the stack pointer through .cfi_adjust_cfa_offset. */
        if (s->amount > 0) {
            emit(out, s->line, 0, "subq", "$%d, %%rsp", s->amount);
            emit(out, s->line, 0, ".cfi_adjust_cfa_offset", "%d", s->amount);
        } else {
            emit(out, s->line, 0, "addq", "$%d, %%rsp", -s->amount);
            emit(out, s->line, 0, ".cfi_adjust_cfa_offset", "%d", s->amount);
        }
        break;
    case L_LABEL:
        emit_label(out, s->line, label_text(s->label));
        break;
    case L_LEA:
        emit(out, s->line, 0, "leaq", "%s, %s", operand(&s->src), operand(&s->dst));
        break;
    case L_DIV:
    case L_IDIV:
        emit(out, s->line, 0, sized(s->kind == L_DIV ? "div" : "idiv", s->bits), "%s",
             operand(&s->dst));
        break;
    case L_CQO:
        /* cltd for 32 bits, cqto for 64: the sign of eax or rax into edx or rdx */
        emit(out, s->line, 0, s->bits == 64 ? "cqto" : "cltd", "");
        break;
    case L_RAW: {
        /* A line of an asm block, as written, comments removed and its
         * indent left to the listing. */
        const char *text = s->text;

        while (*text == ' ' || *text == '\t')
            text++;
        emit(out, s->line, 0, text, "");
        newest(out)->asm_line = s->amount;
        break;
    }
    case L_PUSHF:
        emit(out, s->line, 0, "pushfq", "");
        emit(out, s->line, 0, ".cfi_adjust_cfa_offset", "8");
        break;
    case L_POPF:
        emit(out, s->line, 0, "popfq", "");
        emit(out, s->line, 0, ".cfi_adjust_cfa_offset", "-8");
        break;
    case L_CHECK_FAIL:
        /* The value is already in rsi.  The messages, and how to print
         * the value, go in rdi, rdx and ecx. */
        emit(out, s->line, 0, "leaq", "%s(%%rip), %%rdi", data_label(&low->data[s->data]));
        if (s->data2 >= 0)
            emit(out, s->line, 0, "leaq", "%s(%%rip), %%rdx", data_label(&low->data[s->data2]));
        else
            emit(out, s->line, 0, "xorl", "%%edx, %%edx");
        emit(out, s->line, 0, "movl", "$%d, %%ecx", s->bits);
        emit(out, s->line, 0, "jmp", ".Ljp10_check_fail");
        break;
    }
}

/*
 * --check's failure routine, shared by every test (chapter 6):
 *   rdi  the message before the value, ending in a zero byte
 *   rsi  the value
 *   rdx  the message after it, or 0
 *   ecx  0: print the value unsigned, 1: signed, 2: no value
 * It writes them to standard error and stops with status 101.
 */
static void emit_check_routine(Output *out)
{
    static const char *const lines[] = {
        "movq %rsi, %r12",
        "movq %rdx, %r13",
        "movl %ecx, %r14d",
        "call .Ljp10_check_puts",
        "cmpl $2, %r14d",
        "je .Ljp10_check_after",
        /* The digits, made from the right in 32 bytes of stack. */
        "subq $32, %rsp",
        "leaq 32(%rsp), %rsi",
        "movq %r12, %rax",
        "xorl %r15d, %r15d",
        "cmpl $1, %r14d",
        "jne .Ljp10_check_digits",
        "testq %rax, %rax",
        "jns .Ljp10_check_digits",
        "negq %rax",
        "movl $1, %r15d",
        ".Ljp10_check_digits:",
        "movl $10, %ecx",
        ".Ljp10_check_digit:",
        "xorl %edx, %edx",
        "divq %rcx",
        "addb $48, %dl",
        "decq %rsi",
        "movb %dl, (%rsi)",
        "testq %rax, %rax",
        "jnz .Ljp10_check_digit",
        "testl %r15d, %r15d",
        "jz .Ljp10_check_number",
        "decq %rsi",
        "movb $45, (%rsi)",
        ".Ljp10_check_number:",
        "leaq 32(%rsp), %rdx",
        "subq %rsi, %rdx",
        "movl $2, %edi",
        "movl $1, %eax",
        "syscall",
        ".Ljp10_check_after:",
        "testq %r13, %r13",
        "jz .Ljp10_check_stop",
        "movq %r13, %rdi",
        "call .Ljp10_check_puts",
        ".Ljp10_check_stop:",
        "movl $101, %edi",
        "movl $60, %eax",
        "syscall",
        /* Write the string at rdi, up to its zero byte, to standard error. */
        ".Ljp10_check_puts:",
        "movq %rdi, %rsi",
        "xorl %edx, %edx",
        ".Ljp10_check_length:",
        "cmpb $0, (%rsi,%rdx)",
        "je .Ljp10_check_write",
        "incq %rdx",
        "jmp .Ljp10_check_length",
        ".Ljp10_check_write:",
        "movl $2, %edi",
        "movl $1, %eax",
        "syscall",
        "ret",
        NULL
    };
    int i;

    emit(out, 0, 0, ".text", "");
    emit_label(out, 0, ".Ljp10_check_fail");
    for (i = 0; lines[i] != NULL; i++) {
        size_t n = strlen(lines[i]);

        if (lines[i][n - 1] == ':') {
            char name[64];

            snprintf(name, sizeof name, "%.*s", (int)n - 1, lines[i]);
            emit_label(out, 0, name);
        } else {
            char op[16];
            const char *space = strchr(lines[i], ' ');

            if (space == NULL) {
                emit(out, 0, 0, lines[i], "");
            } else {
                snprintf(op, sizeof op, "%.*s", (int)(space - lines[i]), lines[i]);
                emit(out, 0, 0, op, "%s", space + 1);
            }
        }
    }
}

/* One string in read-only memory: its label and its bytes.  A decimal
 * constant (stage 8): its bits, aligned to their size. */
static void emit_data(Output *out, const DataItem *d)
{
    char *q;

    if (d->is_bits) {
        emit(out, d->line, 0, ".balign", "%d", d->size);
        emit_label(out, d->line, data_label(d));
        emit(out, d->line, 0, d->size == 8 ? ".quad" : ".long", "0x%llx", d->bits);
        return;
    }
    q = quote_bytes(d->bytes, d->len);
    if (d->name != NULL) {
        emit(out, d->line, 0, ".type", "%s, @object", d->name);
        emit(out, d->line, 0, ".size", "%s, %d", d->name, d->len + 1);
    }
    emit_label(out, d->line, data_label(d));
    /* .asciz stores the zero byte after the string. */
    emit(out, d->line, 0, ".asciz", "%s", q);
    free(q);
}

/*
 * The strings written on one source line go straight after that line's
 * instructions, in the read-only section, and then the code goes on in
 * .text.  So the .s file and "jp10 asm" both show where each one lives.
 * Returns whether there was one.
 */
static int emit_line_strings(Output *out, const Lowered *low, int line, char *done)
{
    int i, first = 1;

    for (i = 0; i < low->ndata; i++) {
        const DataItem *d = &low->data[i];

        if (d->name != NULL || d->in_data || d->is_bits || d->line != line || d->file != cur_file
            || done[i])
            continue;
        done[i] = 1;
        if (first)
            emit(out, line, 0, ".section", ".rodata");
        first = 0;
        emit_data(out, d);
    }
    if (!first)
        emit(out, line, 0, ".text", "");
    return !first;
}

/* ------------------------------------------------------------------ */
/* The line map's labels                                              */
/* ------------------------------------------------------------------ */

/* Directives that put bytes where they stand, or none, and change nothing
 * for what comes after them.  So do those that begin with .cfi_. */
static const char *const harmless[] = {
    ".byte", ".2byte", ".4byte", ".8byte", ".short", ".word", ".hword", ".value", ".int",
    ".long", ".quad", ".octa", ".float", ".single", ".double", ".ascii", ".asciz", ".string",
    ".zero", ".skip", ".space", ".align", ".balign", ".p2align", ".globl", ".global", ".local",
    ".weak", ".hidden", ".type", ".size", NULL
};

static int is_gas_word(int c)
{
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')
           || c == '_' || c == '.' || c == '$' || c == '@';
}

/* What asm blocks have opened and not closed: code after such a block may be
 * in another section, or read by as another time or not at all. */
typedef struct {
    int away;                   /* in another section than .text */
    int was_away;               /* the same of the one before, for .previous */
    unsigned long long pushed;  /* by .pushsection: away for each, the last lowest */
    unsigned long long was_pushed;
    int skips;                  /* .if without its .endif */
    int repeats;                /* .rept, .irp or .macro without its end */
    int comment;                /* a comment that goes on */
} AsmOpen;

static int is_open(const AsmOpen *o)
{
    return o->away || o->skips > 0 || o->repeats > 0 || o->comment;
}

/* Is the word at p, n long, this one? */
static int is_word(const char *p, size_t n, const char *word)
{
    return strlen(word) == n && strncmp(p, word, n) == 0;
}

/* One directive, and what follows it: does it change what is open? */
static void follow_directive(AsmOpen *o, const char *word, size_t n, const char *rest)
{
    size_t arg = 0;
    int text;                   /* what follows names .text itself */
    int to = -1;                /* the section from now on: away, or not */

    if (*rest == '"')
        rest++;
    while (is_gas_word((unsigned char)rest[arg]))
        arg++;
    text = is_word(rest, arg, ".text");
    if (is_word(word, n, ".macro") || is_word(word, n, ".rept") || is_word(word, n, ".irp")
        || is_word(word, n, ".irpc")) {
        o->repeats++;
    } else if (is_word(word, n, ".endm") || is_word(word, n, ".endr")) {
        if (o->repeats > 0)
            o->repeats--;
    } else if (strncmp(word, ".if", 3) == 0) {
        o->skips++;
    } else if (is_word(word, n, ".endif")) {
        if (o->skips > 0)
            o->skips--;
    } else if (o->repeats > 0) {
        return;                 /* it comes and goes with what repeats it */
    } else if (is_word(word, n, ".popsection")) {
        o->away = (int)(o->pushed & 1);
        o->was_away = (int)(o->was_pushed & 1);
        o->pushed >>= 1;
        o->was_pushed >>= 1;
    } else if (is_word(word, n, ".pushsection")) {
        o->pushed = o->pushed << 1 | (unsigned)o->away;
        o->was_pushed = o->was_pushed << 1 | (unsigned)o->was_away;
        to = !text;
    } else if (is_word(word, n, ".section")) {
        to = !text;
    } else if (is_word(word, n, ".text") || is_word(word, n, ".subsection")) {
        to = arg > 0 && !is_word(rest, arg, "0");   /* .text 1 is not where .text is */
    } else if (is_word(word, n, ".previous")) {
        to = o->was_away;
    } else if (is_word(word, n, ".data") || is_word(word, n, ".bss")) {
        to = 1;
    }
    if (to >= 0) {
        o->was_away = o->away;
        o->away = to;
    }
}

/* jp10 has put a text in .rodata, and then written .text: as goes there too,
 * but where it skips lines or keeps them for later. */
static void follow_own_text(AsmOpen *o)
{
    if (o->skips > 0 || o->repeats > 0 || o->comment)
        return;
    o->away = 0;
    o->was_away = 1;
}

/* May a label stand before each line of this text, from an asm block?  Not
 * when one of its directives may change the section, or skip or repeat lines,
 * nor when a comment or a string goes on in the next line.  o follows what it
 * leaves open. */
static int takes_labels(const char *p, AsmOpen *o)
{
    int yes = 1;

    while (*p != '\0') {
        const char *word;
        size_t n;
        int i;

        if (o->comment) {
            const char *end = strstr(p, "*/");

            yes = 0;
            if (end == NULL)
                return yes;
            o->comment = 0;
            p = end + 2;
        }
        /* the start of a statement, after its labels */
        for (;;) {
            p += strspn(p, " \t;\n");
            for (word = p; is_gas_word((unsigned char)*p); p++)
                ;
            n = (size_t)(p - word);
            p += strspn(p, " \t");
            if (n == 0 || *p != ':')
                break;
            p++;
        }
        if (n == 0 && *p == '"')
            yes = 0;
        if (n > 0 && *word == '.' && strncmp(word, ".cfi_", 5) != 0) {
            for (i = 0; harmless[i] != NULL; i++)
                if (is_word(word, n, harmless[i]))
                    break;
            if (harmless[i] == NULL) {
                yes = 0;
                follow_directive(o, word, n, p);
            }
        }
        /* the rest of it */
        for (; *p != '\0' && *p != ';' && *p != '\n' && !o->comment; p++) {
            if (*p == '/' && p[1] == '*') {
                o->comment = 1;
                p++;
            } else if (*p == '\'' && p[1] != '\0' && p[1] != '\n') {
                p++;                    /* a character: '; or '\; */
                if (*p == '\\' && p[1] != '\0' && p[1] != '\n')
                    p++;
            } else if (*p == '"') {
                for (p++; *p != '"' && *p != '\0'; p++) {
                    if (*p == '\\' && p[1] != '\0')
                        p++;
                    if (*p == '\n')
                        yes = 0;
                }
                if (*p == '\0')
                    return 0;
            }
        }
    }
    return yes;
}

/* The same of the asm block whose first line is step j. */
static int block_takes_labels(const LFunc *f, int j, AsmOpen *o)
{
    size_t size = 1;
    char *all;
    int i, yes;

    for (i = j; i < f->nsteps && f->steps[i].kind == L_RAW && f->steps[i].amount == f->steps[j].amount; i++)
        size += strlen(f->steps[i].text) + 1;
    all = xmalloc(size);
    all[0] = '\0';
    size = 0;
    for (; j < i; j++)
        size += (size_t)sprintf(all + size, "%s\n", f->steps[j].text);
    yes = takes_labels(all, o);
    free(all);
    return yes;
}

/* The label of a loop's start or end stands where the table cannot say how
 * far it is: that loop is not in the map. */
static void leave_out_loop(const LFunc *f, const char *label)
{
    int k;

    for (k = 0; k < f->nloops; k++) {
        size_t n = strlen(f->loops[k].label);

        if (strncmp(label, f->loops[k].label, n) == 0
            && (label[n] == '\0' || strcmp(label + n, "_end") == 0))
            f->loops[k].left_out = 1;
    }
}

static MapMarks marks;          /* those of the output built last */
static int nmap_labels;

static const char *map_label(int number)
{
    static char buf[40];

    snprintf(buf, sizeof buf, ".Ljp10_map%d", number);
    return buf;
}

/* The next label of the line map, which jp10 asm does not show. */
static int emit_map_label(Output *out, int tag)
{
    emit(out, tag, 1, map_label(++nmap_labels), "");
    newest(out)->is_label = 1;
    return nmap_labels;
}

/* How far a label is from the first function. */
static void emit_distance(Output *out, const Lowered *low, const char *label)
{
    emit(out, 0, 1, ".long", "%s-%s", label, low->funcs[0].name);
}

/* The table (see MapMarks).  ld leaves out a section marked e. */
static void emit_map_table(Output *out, const Lowered *low, const int *func_end,
                           const int *mark_label)
{
    int i, k;

    if (low->nfuncs == 0)
        return;                 /* a library, for jp10 asm */
    emit(out, 0, 1, ".section", ".jplmap,\"e\"");
    for (i = 0; i < low->nfuncs; i++) {
        emit_distance(out, low, low->funcs[i].name);
        emit_distance(out, low, map_label(func_end[i]));
    }
    if (low->checks) {
        emit_distance(out, low, ".Ljp10_check_fail");
        emit_distance(out, low, map_label(func_end[i]));
    }
    for (i = 0; i < low->nfuncs; i++)
        for (k = 0; k < low->funcs[i].nloops; k++) {
            const char *label = low->funcs[i].loops[k].label;

            if (low->funcs[i].loops[k].left_out)
                continue;
            emit_distance(out, low, label_text(label));
            emit(out, 0, 1, ".long", "%s_end-%s", label_text(label), low->funcs[0].name);
        }
    for (i = 0; i < marks.count; i++)
        emit_distance(out, low, map_label(mark_label[i]));
}

/* Build the whole output: a list of lines or, when PASSING, each written to TO
 * and let go. */
static Output build_output(const Lowered *low, int passing, FILE *to)
{
    int *func_end = xmalloc((size_t)(low->nfuncs + 1) * sizeof *func_end);
    int *mark_label = NULL;
    Output out;
    char *path = quote_bytes(low->path, (int)strlen(low->path));
    char *done = xmalloc((size_t)low->ndata + 1);   /* strings already written */
    int i, j, first;

    out.lines = NULL;
    out.count = 0;
    out.passing = passing;
    out.to = to;
    memset(done, 0, (size_t)low->ndata + 1);
    marks.mark = NULL;
    marks.count = 0;
    nmap_labels = 0;

    cur_file = 1;
    emit(&out, 0, 1, ".file", "%s", path);
    emit(&out, 0, 1, ".file", "1 %s", path);
    free(path);
    /* Each library's own file, so gdb shows its source lines too. */
    for (i = 1; i < low->nfiles; i++) {
        char *q = quote_bytes(low->files[i], (int)strlen(low->files[i]));

        emit(&out, 0, 1, ".file", "%d %s", i + 1, q);
        free(q);
    }

    /* The data section, each variable aligned as its type is. */
    for (i = 0; i < low->nvars; i++) {
        const DataVar *v = &low->vars[i];

        cur_file = v->file;
        if (i == 0)
            emit(&out, v->line, 0, ".data", "");
        emit(&out, v->line, 0, ".balign", "%d", v->align);
        emit(&out, v->line, 0, ".type", "%s, @object", v->name);
        emit(&out, v->line, 0, ".size", "%s, %lld", v->name, v->size);
        emit_label(&out, v->line, v->name);
        /* One line for each number, address or field that is not given */
        for (j = 0; j < v->nlines; j++) {
            const DataLine *l = &v->lines[j];

            if (l->label != NULL)
                emit(&out, v->line, 0, ".quad", "%s", l->label);
            else
                emit(&out, v->line, 0,
                     l->size == 0 ? ".zero" : l->size == 1 ? ".byte" : l->size == 2 ? ".short"
                     : l->size == 4 ? ".long" : ".quad",
                     "%s%llu", l->negative ? "-" : "", l->value);
        }
    }

    /* The buffers: zeros, so they take no room in the file. */
    for (i = 0; i < low->nbufs; i++) {
        const BufEntry *b = &low->bufs[i];

        cur_file = b->file;
        if (i == 0)
            emit(&out, b->line, 0, ".bss", "");
        emit(&out, b->line, 0, ".balign", "%d", b->align);
        emit(&out, b->line, 0, ".type", "%s, @object", b->name);
        emit(&out, b->line, 0, ".size", "%s, %lld", b->name, b->size);
        emit_label(&out, b->line, b->name);
        emit(&out, b->line, 0, ".zero", "%lld", b->size);
    }

    /* The text section, each entry under its own line. */
    first = 1;
    for (i = 0; i < low->ndata; i++) {
        const DataItem *d = &low->data[i];

        if ((d->name == NULL && !d->in_data && !d->is_bits) || d->elsewhere || d->unused)
            continue;
        cur_file = d->file;
        if (first)
            emit(&out, d->line, 0, ".section", ".rodata");
        first = 0;
        emit_data(&out, d);
    }

    for (i = 0; i < low->nfuncs; i++) {
        const LFunc *f = &low->funcs[i];
        int last_line = 0;
        AsmOpen open;           /* what its asm blocks have left open */
        int labels = 1;         /* does the code here have labels for the map? */

        memset(&open, 0, sizeof open);
        open.was_away = i == 0;         /* before the first one is the data */

        cur_file = f->file;
        emit(&out, f->line, 0, ".text", "");
        if (f->is_entry)
            emit(&out, f->line, 0, ".globl", "%s", f->name);
        emit(&out, f->line, 0, ".type", "%s, @function", f->name);
        emit_label(&out, f->line, f->name);
        emit(&out, f->line, 0, ".cfi_startproc", "");
        if (f->is_entry && !f->uses_c)
            /* Nothing called start, so gdb's call stack ends here.  (In a
             * program that uses C, C calls it as main.) */
            emit(&out, f->line, 0, ".cfi_undefined", "%%rip");

        for (j = 0; j < f->nsteps; j++) {
            const Step *s = &f->steps[j];

            /* The line map has no label where as could not give its distance
             * from the first function: from the start of an asm block that may
             * change the section, or skip lines, to its end, or to the end of
             * the later one that closes what it opened.  All of that counts as
             * the first line of it. */
            int block = s->kind == L_RAW
                        && (j == 0 || s[-1].kind != L_RAW || s[-1].amount != s->amount);
            int was_open = is_open(&open), one = block && !block_takes_labels(f, j, &open);

            if (block || s->kind != L_RAW)
                labels = !was_open;
            if (!labels && s->kind == L_LABEL)
                leave_out_loop(f, s->label);

            /* .loc says which line the next instruction comes from; a
             * label is not an instruction. */
            if (s->kind != L_LABEL && s->line != last_line) {
                emit(&out, s->line, 1, ".loc", "%d %d 0", f->file, s->line);
                last_line = s->line;
                if (labels) {
                    MapMark m;

                    m.func = i;
                    m.line = s->line;
                    marks.mark = grow_one(marks.mark, (size_t)marks.count, sizeof *marks.mark);
                    mark_label = grow_one(mark_label, (size_t)marks.count, sizeof *mark_label);
                    mark_label[marks.count] = emit_map_label(&out, s->line);
                    marks.mark[marks.count++] = m;
                }
            }
            if (one)
                labels = 0;             /* for the rest of the block */
            /* After the closing step gives back the stack space, code that
             * follows (the test build's failure exit) still has the frame:
             * remember the frame state before it and bring it back after. */
            if (s->kind == L_STACK && s->amount < 0)
                emit(&out, s->line, 0, ".cfi_remember_state", "");
            emit_step(&out, low, s);
            if (s->kind == L_RET && f->frame > 0)
                emit(&out, s->line, 0, ".cfi_restore_state", "");

            /* After the last step of a line, the strings it uses. */
            if ((j + 1 == f->nsteps || f->steps[j + 1].line != s->line)
                && emit_line_strings(&out, low, s->line, done))
                follow_own_text(&open);
        }

        func_end[i] = emit_map_label(&out, f->end_line);
        emit(&out, f->end_line, 0, ".cfi_endproc", "");
        emit(&out, f->end_line, 0, ".size", "%s, .-%s", f->name, f->name);
    }

    cur_file = 1;
    if (low->checks) {
        emit_check_routine(&out);
        func_end[low->nfuncs] = emit_map_label(&out, 0);
    }
    emit_map_table(&out, low, func_end, mark_label);
    free(func_end);
    free(mark_label);

    /* The stack does not need to be executable.  This belongs to no
     * source line, so "jp10 asm" shows it at the end. */
    emit(&out, 0, 0, ".section", ".note.GNU-stack,\"\",@progbits");
    free(done);
    if (out.passing)
        pass_line(&out);
    return out;
}

/* ------------------------------------------------------------------ */
/* Printing                                                           */
/* ------------------------------------------------------------------ */

void write_gas(FILE *f, const Lowered *low)
{
    free(build_output(low, 1, f).lines);
}

MapMarks map_marks(const Lowered *low)
{
    free(build_output(low, 1, NULL).lines);
    return marks;
}

GasPlace gas_place(const Lowered *low, int n)
{
    Output out = build_output(low, 0, NULL);     /* each of its lines is one of the file */
    GasPlace at = { NULL, 0, 0, NULL };
    int first = n - 1, last = n - 1, i, k;
    size_t size;

    if (n < 1 || n > out.count)
        return at;
    if (out.lines[n - 1].tag > 0) {
        at.path = low->files[out.lines[n - 1].file - 1];
        at.line = out.lines[n - 1].tag;
        at.asm_line = out.lines[n - 1].asm_line;
    }

    /* Two lines before it and two after; .file and .loc do not count. */
    for (k = 0, i = first - 1; i >= 0 && k < 2; i--)
        if (!out.lines[i].hidden) {
            first = i;
            k++;
        }
    for (k = 0, i = last + 1; i < out.count && k < 2; i++)
        if (!out.lines[i].hidden) {
            last = i;
            k++;
        }
    size = (size_t)(last - first + 1) * 140 + 1;
    at.around = xmalloc(size);
    at.around[0] = '\0';
    for (i = first; i <= last; i++) {
        const OutLine *l = &out.lines[i];
        size_t used = strlen(at.around);
        char text[121];

        if (l->hidden && i != n - 1)
            continue;
        if (l->is_label)
            snprintf(text, sizeof text, "%s:", l->op);
        else if (l->args[0] == '\0')
            snprintf(text, sizeof text, "    %s", l->op);
        else
            snprintf(text, sizeof text, "    %-8s %s", l->op, l->args);
        snprintf(at.around + used, size - used, "%s%s%s", used > 0 ? "\n" : "",
                 i == n - 1 ? "  > " : "    ", text);
    }
    return at;
}

static void list_line(FILE *f, const OutLine *l)
{
    if (l->is_label)
        fprintf(f, "            %s:\n", l->op);
    else if (l->args[0] == '\0')
        fprintf(f, "                %s\n", l->op);
    else
        fprintf(f, "                %-8s %s\n", l->op, l->args);
}

void write_listing(FILE *f, const Lowered *low, const Source *src)
{
    Output out = build_output(low, 0, NULL);
    /* The assembly of each source line, in its order: the first that belongs to
     * line L is first[L], the one after I is next[I], and -1 ends it.  So every
     * line is looked at once, and not once for each source line. */
    int *first = xmalloc((size_t)(src->nlines + 1) * sizeof *first);
    int *next = xmalloc((size_t)(out.count + 1) * sizeof *next);
    int line, i;

    for (line = 0; line <= src->nlines; line++)
        first[line] = -1;
    for (i = out.count - 1; i >= 0; i--) {
        const OutLine *l = &out.lines[i];

        /* The program's own lines: a library's are not listed. */
        if (l->tag < 1 || l->tag > src->nlines || l->file != 1 || l->hidden)
            continue;
        next[i] = first[l->tag];
        first[l->tag] = i;
    }

    for (line = 1; line <= src->nlines; line++) {
        fprintf(f, "%4d  %s\n", line, src->lines[line - 1]);

        for (i = first[line]; i >= 0; i = next[i])
            list_line(f, &out.lines[i]);
    }

    free(first);
    free(next);

    /* Lines that belong to no source line. */
    for (i = 0; i < out.count; i++) {
        const OutLine *l = &out.lines[i];

        if (l->tag == 0 && !l->hidden)
            list_line(f, l);
    }
}

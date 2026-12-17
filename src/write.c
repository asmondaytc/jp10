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
 *   .type / .size       where each function starts and ends
 *   .cfi_startproc /
 *   .cfi_endproc        so gdb can show the call stack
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
    int hidden;     /* left out of the listing: .file and .loc */
    int is_label;   /* "name:" rather than an instruction or directive */
    char *op;       /* the label, or the instruction or directive name */
    char *args;     /* what follows the name; may be empty */
} OutLine;

typedef struct {
    OutLine *lines;
    int count;
} Output;

static void emit(Output *out, int tag, int hidden, const char *op, const char *fmt, ...)
{
    char args[1024];
    va_list ap;
    OutLine *l;

    va_start(ap, fmt);
    vsnprintf(args, sizeof args, fmt, ap);
    va_end(ap);

    out->lines = xrealloc(out->lines, (out->count + 1) * sizeof *out->lines);
    l = &out->lines[out->count++];
    l->tag = tag;
    l->hidden = hidden;
    l->is_label = 0;
    l->op = xstrdup(op);
    l->args = xstrdup(args);
}

static void emit_label(Output *out, int tag, const char *name)
{
    emit(out, tag, 0, name, "");
    out->lines[out->count - 1].is_label = 1;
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

static const char *reg_name(Reg r, int bits)
{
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

/* A generated label: start_loop1 becomes .Lstart_loop1, so it never
 * matches a name of the program's and stays out of the symbol table. */
static const char *label_text(const char *name)
{
    static char buf[300];

    snprintf(buf, sizeof buf, ".L%s", name);
    return buf;
}

/* The label of a data item: its text name, or .LstrN for a string
 * written in the code.  .L labels stay out of the symbol table. */
static const char *data_label(const DataItem *d)
{
    static char buf[300];

    if (d->name != NULL)
        return d->name;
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

/* One operand as GAS writes it: $5, %r12d, total(%rip) */
static const char *operand(const LOperand *o)
{
    static char buf[4][300];
    static int which = 0;
    char *b = buf[which++ % 4];

    switch (o->kind) {
    case LO_IMM:
        snprintf(b, 300, "$%s%llu", o->negative ? "-" : "", o->value);
        break;
    case LO_REG:
        snprintf(b, 300, "%s", reg_name(o->reg, o->bits));
        break;
    case LO_MEM:
        snprintf(b, 300, "%s(%%rip)", o->name);
        break;
    case LO_STACK:
        snprintf(b, 300, "%d(%%rsp)", o->offset);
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

static void emit_mov(Output *out, const Step *s)
{
    const LOperand *src = &s->src, *dst = &s->dst;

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
        [L_SHL] = "shl", [L_SHR] = "shr", [L_SAR] = "sar", [L_IMUL] = "imul"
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
    case L_SHL: case L_SHR: case L_SAR:
        emit(out, s->line, 0, sized(names[s->kind], s->bits), "%s, %s",
             operand(&s->src), operand(&s->dst));
        break;
    case L_IMUL3:
        emit(out, s->line, 0, sized("imul", s->bits), "%s, %s, %s",
             operand(&s->src), operand(&s->src2), operand(&s->dst));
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
    case L_JUMP:
        emit(out, s->line, 0, s->cond, "%s", label_text(s->label));
        break;
    case L_CALL:
        emit(out, s->line, 0, "call", "%s", s->label);
        break;
    case L_RET:
        emit(out, s->line, 0, "ret", "");
        break;
    case L_XCHG:
        emit(out, s->line, 0, "xchgq", "%s, %s", operand(&s->src), operand(&s->dst));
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
    }
}

/* One string in read-only memory: its label and its bytes. */
static void emit_data(Output *out, const DataItem *d)
{
    char *q = quote_bytes(d->bytes, d->len);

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
 */
static void emit_line_strings(Output *out, const Lowered *low, int line, char *done)
{
    int i, first = 1;

    for (i = 0; i < low->ndata; i++) {
        const DataItem *d = &low->data[i];

        if (d->name != NULL || d->line != line || done[i])
            continue;
        done[i] = 1;
        if (first)
            emit(out, line, 0, ".section", ".rodata");
        first = 0;
        emit_data(out, d);
    }
    if (!first)
        emit(out, line, 0, ".text", "");
}

/* Build the whole output as a list of lines. */
static Output build_output(const Lowered *low)
{
    Output out = { NULL, 0 };
    char *path = quote_bytes(low->path, (int)strlen(low->path));
    char *done = xmalloc((size_t)low->ndata + 1);   /* strings already written */
    int i, j, first;

    memset(done, 0, (size_t)low->ndata + 1);

    emit(&out, 0, 1, ".file", "%s", path);
    emit(&out, 0, 1, ".file", "1 %s", path);
    free(path);

    /* The data section, each variable aligned to its size. */
    for (i = 0; i < low->nvars; i++) {
        const DataVar *v = &low->vars[i];
        static const char *const sizes[] = { ".byte", ".short", ".long", ".quad" };
        int k = v->bits == 8 ? 0 : v->bits == 16 ? 1 : v->bits == 32 ? 2 : 3;

        if (i == 0)
            emit(&out, v->line, 0, ".data", "");
        emit(&out, v->line, 0, ".balign", "%d", v->bits / 8);
        emit(&out, v->line, 0, ".type", "%s, @object", v->name);
        emit(&out, v->line, 0, ".size", "%s, %d", v->name, v->bits / 8);
        emit_label(&out, v->line, v->name);
        emit(&out, v->line, 0, sizes[k], "%s%llu", v->negative ? "-" : "", v->value);
    }

    /* The text section, each entry under its own line. */
    first = 1;
    for (i = 0; i < low->ndata; i++) {
        const DataItem *d = &low->data[i];

        if (d->name == NULL)
            continue;
        if (first)
            emit(&out, d->line, 0, ".section", ".rodata");
        first = 0;
        emit_data(&out, d);
    }

    for (i = 0; i < low->nfuncs; i++) {
        const LFunc *f = &low->funcs[i];
        int last_line = 0;

        emit(&out, f->line, 0, ".text", "");
        if (f->is_entry)
            emit(&out, f->line, 0, ".globl", "%s", f->name);
        emit(&out, f->line, 0, ".type", "%s, @function", f->name);
        emit_label(&out, f->line, f->name);
        emit(&out, f->line, 0, ".cfi_startproc", "");
        if (f->is_entry)
            /* Nothing called start, so gdb's call stack ends here. */
            emit(&out, f->line, 0, ".cfi_undefined", "%%rip");

        for (j = 0; j < f->nsteps; j++) {
            const Step *s = &f->steps[j];

            /* .loc says which line the next instruction comes from; a
             * label is not an instruction. */
            if (s->kind != L_LABEL && s->line != last_line) {
                emit(&out, s->line, 1, ".loc", "1 %d 0", s->line);
                last_line = s->line;
            }
            /* After the closing step gives back the stack space, code that
             * follows (the test build's failure exit) still has the frame:
             * remember the frame state before it and bring it back after. */
            if (s->kind == L_STACK && s->amount < 0)
                emit(&out, s->line, 0, ".cfi_remember_state", "");
            emit_step(&out, low, s);
            if (s->kind == L_RET && f->frame > 0)
                emit(&out, s->line, 0, ".cfi_restore_state", "");

            /* After the last step of a line, the strings it uses. */
            if (j + 1 == f->nsteps || f->steps[j + 1].line != s->line)
                emit_line_strings(&out, low, s->line, done);
        }

        emit(&out, f->end_line, 0, ".cfi_endproc", "");
        emit(&out, f->end_line, 0, ".size", "%s, .-%s", f->name, f->name);
    }

    /* The stack does not need to be executable.  This belongs to no
     * source line, so "jp10 asm" shows it at the end. */
    emit(&out, 0, 0, ".section", ".note.GNU-stack,\"\",@progbits");
    free(done);
    return out;
}

/* ------------------------------------------------------------------ */
/* Printing                                                           */
/* ------------------------------------------------------------------ */

void write_gas(FILE *f, const Lowered *low)
{
    Output out = build_output(low);
    int i;

    for (i = 0; i < out.count; i++) {
        const OutLine *l = &out.lines[i];

        if (l->is_label)
            fprintf(f, "%s:\n", l->op);
        else if (l->args[0] == '\0')
            fprintf(f, "\t%s\n", l->op);
        else
            fprintf(f, "\t%s\t%s\n", l->op, l->args);
    }
}

void write_listing(FILE *f, const Lowered *low, const Source *src)
{
    Output out = build_output(low);
    int line, i;

    for (line = 1; line <= src->nlines; line++) {
        fprintf(f, "%4d  %s\n", line, src->lines[line - 1]);

        for (i = 0; i < out.count; i++) {
            const OutLine *l = &out.lines[i];

            if (l->tag != line || l->hidden)
                continue;
            if (l->is_label)
                fprintf(f, "            %s:\n", l->op);
            else if (l->args[0] == '\0')
                fprintf(f, "                %s\n", l->op);
            else
                fprintf(f, "                %-8s %s\n", l->op, l->args);
        }
    }

    /* Lines that belong to no source line. */
    for (i = 0; i < out.count; i++) {
        const OutLine *l = &out.lines[i];

        if (l->tag == 0 && !l->hidden)
            fprintf(f, "                %-8s %s\n", l->op, l->args);
    }
}

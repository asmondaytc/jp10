/*
 * write.c - step 5: print the lowered program as GAS, in AT&T format.
 *
 * This is the only file that knows how GAS spells things: register
 * names such as %edi, instruction names such as movl, labels, and the
 * directives gdb needs:
 *
 *   .file / .loc        which source line each instruction came from
 *   .section / .text    which part of the program each line goes in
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

/* Register names for 64-bit and 32-bit values, in the order of Reg. */
static const char *const gas_reg64[REG_COUNT] = {
    "%rax", "%rbx", "%rcx", "%rdx", "%rsi", "%rdi", "%rbp", "%rsp",
    "%r8", "%r9", "%r10", "%r11", "%r12", "%r13", "%r14", "%r15"
};
static const char *const gas_reg32[REG_COUNT] = {
    "%eax", "%ebx", "%ecx", "%edx", "%esi", "%edi", "%ebp", "%esp",
    "%r8d", "%r9d", "%r10d", "%r11d", "%r12d", "%r13d", "%r14d", "%r15d"
};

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

static void emit_step(Output *out, const Lowered *low, const Step *s)
{
    char value[32];

    switch (s->kind) {
    case L_LOAD_NUMBER:
        snprintf(value, sizeof value, "%s%llu", s->negative ? "-" : "", s->value);
        if (s->bits <= 32)
            /* Writing a 32-bit register clears the top half as well. */
            emit(out, s->line, 0, "movl", "$%s, %s", value, gas_reg32[s->reg]);
        else if (fits_imm32(s->negative, s->value))
            emit(out, s->line, 0, "movq", "$%s, %s", value, gas_reg64[s->reg]);
        else
            emit(out, s->line, 0, "movabsq", "$%s, %s", value, gas_reg64[s->reg]);
        break;
    case L_LOAD_ADDRESS:
        emit(out, s->line, 0, "leaq", "%s(%%rip), %s",
             data_label(&low->data[s->data]), gas_reg64[s->reg]);
        break;
    case L_SYSCALL:
        emit(out, s->line, 0, "syscall", "");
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
static void emit_line_strings(Output *out, const Lowered *low, int line)
{
    int i, first = 1;

    for (i = 0; i < low->ndata; i++) {
        const DataItem *d = &low->data[i];

        if (d->name != NULL || d->line != line)
            continue;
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
    int i, j, first;

    emit(&out, 0, 1, ".file", "%s", path);
    emit(&out, 0, 1, ".file", "1 %s", path);
    free(path);

    /* The text section first, each entry under its own line. */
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
        emit(&out, f->line, 0, ".globl", "%s", f->name);
        emit(&out, f->line, 0, ".type", "%s, @function", f->name);
        emit_label(&out, f->line, f->name);
        emit(&out, f->line, 0, ".cfi_startproc", "");
        if (f->is_entry)
            /* Nothing called start, so gdb's call stack ends here. */
            emit(&out, f->line, 0, ".cfi_undefined", "%%rip");

        for (j = 0; j < f->nsteps; j++) {
            const Step *s = &f->steps[j];

            if (s->line != last_line) {
                emit(&out, s->line, 1, ".loc", "1 %d 0", s->line);
                last_line = s->line;
            }
            emit_step(&out, low, s);

            /* After the last step of a line, the strings it uses. */
            if (j + 1 == f->nsteps || f->steps[j + 1].line != s->line)
                emit_line_strings(&out, low, s->line);
        }

        emit(&out, f->end_line, 0, ".cfi_endproc", "");
        emit(&out, f->end_line, 0, ".size", "%s, .-%s", f->name, f->name);
    }

    /* The stack does not need to be executable.  This belongs to no
     * source line, so "jp10 asm" shows it at the end. */
    emit(&out, 0, 0, ".section", ".note.GNU-stack,\"\",@progbits");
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

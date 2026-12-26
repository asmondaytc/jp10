/*
 * instr.c - jp10 instructions: what jp10 knows of its words, for programs to
 * read (docs/papers/instructions.md has the format, and what its number means).
 *
 * There is no table here.  The words are the lists of parse.c, and what is said
 * of each is what the functions of the checks answer.  Only the texts for people,
 * what an instruction does and what a jump tests, are written here.
 */
#include <stdio.h>
#include <string.h>

#include "jp10.h"

/* a is the first operand and b the last.  No tab, no | and at most 60
 * characters. */
static const char *const does[][2] = {
    { "inc", "b = b + 1" },
    { "dec", "b = b - 1" },
    { "neg", "b = -b" },
    { "not", "every bit of b the other way" },
    { "mov", "b = a" },
    { "add", "b = b + a" },
    { "sub", "b = b - a" },
    { "and", "b = b and a, bit by bit" },
    { "or", "b = b or a, bit by bit" },
    { "xor", "b = b xor a, bit by bit" },
    { "cmp", "compares b with a, for the jump after it" },
    { "test", "looks at b and a, bit by bit, for the jump after it" },
    { "shl", "moves the bits of b left by a" },
    { "shr", "moves the bits of b right by a, zeros in" },
    { "sar", "moves the bits of b right by a, the sign stays" },
    { "rol", "turns the bits of b left by a" },
    { "ror", "turns the bits of b right by a" },
    { "imul", "b = b * a" },
    { "fit", "b = a, if a fits in b; the jump after it asks" },
    { "lea", "b = the address of a" },
    { "div", "b / a -> quotient, remainder: unsigned" },
    { "idiv", "b / a -> quotient, remainder: signed" },
    { "addsd", "b = b + a, f64" },
    { "subsd", "b = b - a, f64" },
    { "mulsd", "b = b * a, f64" },
    { "divsd", "b = b / a, f64" },
    { "sqrtsd", "b = the square root of a, f64" },
    { "ucomisd", "compares b with a, f64, for the jump after it" },
    { "addss", "b = b + a, f32" },
    { "subss", "b = b - a, f32" },
    { "mulss", "b = b * a, f32" },
    { "divss", "b = b / a, f32" },
    { "sqrtss", "b = the square root of a, f32" },
    { "ucomiss", "compares b with a, f32, for the jump after it" },
    { "cvtsi2sd", "b = a, from a whole number to f64, rounded" },
    { "cvtsi2ss", "b = a, from a whole number to f32, rounded" },
    { "cvtss2sd", "b = a, from f32 to f64" },
    { "cvtsd2ss", "b = a, from f64 to f32, rounded" },
    /* the jumps */
    { "je", "b equal to a" },
    { "jne", "b not equal to a" },
    { "jz", "the answer is zero" },
    { "jnz", "the answer is not zero" },
    { "jl", "b less than a, signed" },
    { "jle", "b less than or equal to a, signed" },
    { "jg", "b greater than a, signed" },
    { "jge", "b greater than or equal to a, signed" },
    { "jb", "b less than a, unsigned" },
    { "jbe", "b less than or equal to a, unsigned" },
    { "ja", "b greater than a, unsigned" },
    { "jae", "b greater than or equal to a, unsigned" },
    { "jo", "the signed answer did not fit" },
    { "jno", "the signed answer fitted" },
    { "jp", "a or b is not a number" },
    { "jnp", "a and b are both numbers" }
};

static const char *text_of(const char *word)
{
    size_t i;

    for (i = 0; i < sizeof does / sizeof does[0]; i++)
        if (strcmp(does[i][0], word) == 0)
            return does[i][1];
    error_plain("internal error: jp10 instructions has no text for %s\n"
                "This is a bug in jp10.", word);
    return NULL;
}

/* Which part of the translator does it. */
static const char *kind_of(const char *op, int nops, const OpTypes *t)
{
    static const char *const own[][2] = {
        { "mov", "move" }, { "lea", "address" }, { "fit", "fit" }, { "cmp", "compare" },
        { "test", "compare" }, { "imul", "multiply" }, { "div", "divide" }, { "idiv", "divide" }
    };
    size_t i;

    if (nops == 1) return "one";
    if (t->shifts) return "shift";
    if (t->converts) return "convert";
    if (t->from != 0) return "decimal";
    for (i = 0; i < sizeof own / sizeof own[0]; i++)
        if (strcmp(own[i][0], op) == 0)
            return own[i][1];
    return "arith";
}

/* The jumps that may follow: the letters of their groups, or their names when
 * only a part of a group may. */
static void print_jumps(FILE *out, const OpEffects *e, int sets)
{
    static const char letters[] = "ESUOP";
    const char *const *jumps = word_list(W_JUMPS), *comma = "";
    int i, whole = 1;

    if (e->jumps == 0) {
        fputs(sets ? "\tnone" : "\t-", out);
        return;
    }
    for (i = 0; letters[i] != '\0'; i++) {
        unsigned group = jump_group(letters[i]);

        if ((e->jumps & group) != 0 && (e->jumps & group) != group)
            whole = 0;
    }
    putc('\t', out);
    for (i = 0; whole && letters[i] != '\0'; i++)
        if (e->jumps & jump_group(letters[i])) {
            fprintf(out, "%s%c", comma, letters[i]);
            comma = ",";
        }
    for (i = 0; !whole && jumps[i] != NULL; i++)
        if (e->jumps & 1u << jump_place(jumps[i])) {
            fprintf(out, "%s%s", comma, jumps[i]);
            comma = ",";
        }
}

static void print_instruction(FILE *out, const char *op, int nops)
{
    OpTypes t;
    OpEffects is_signed, is_not;
    int sets;

    op_types(op, &t);
    op_effects(op, nops, 1, &is_signed);
    op_effects(op, nops, 0, &is_not);
    sets = is_signed.sets || is_not.sets;
    fprintf(out, "instruction\t%s\t%s\t%d\t%s\t%s\t%s\t%d\t%d\t%s", op, kind_of(op, nops, &t),
            nops, is_not.reads && is_not.writes ? "both" : is_not.writes ? "write" : "read",
            t.sign == 'i' ? "signed" : t.sign == 'u' ? "unsigned" : "any",
            t.pointers ? "pointer" : "-", t.from, t.to,
            sets ? "set" : is_not.keeps ? "keep" : "lose");
    print_jumps(out, &is_signed, sets);
    print_jumps(out, &is_not, sets);
    fprintf(out, "\t%s\n", text_of(op));
}

static void print_jump(FILE *out, const char *jump)
{
    static const char letters[] = "ESUOP";
    const char *twin = jump_twin(jump);
    const char *same = strcmp(jump, "jz") == 0 ? "je" : strcmp(jump, "jnz") == 0 ? "jne" : jump;
    int i = 0;

    while (!(jump_group(letters[i]) & 1u << jump_place(jump)))
        i++;
    fprintf(out, "jump\t%s\t%s\t%s\t%s\t%c\t%s\n", jump, opposite_jump(jump, 0),
            twin != NULL ? twin : "-", same, letters[i], text_of(jump));
}

void instructions_report(FILE *out)
{
    static const char *const types[] = {
        "i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64", "f32", "f64"
    };
    const char *const *w;
    int i;

    fputs("jp10-instructions\t1\n", out);
    for (w = word_list(W_ONE_OPERAND); *w != NULL; w++)
        print_instruction(out, *w, 1);
    for (w = word_list(W_TWO_OPERANDS); *w != NULL; w++)
        print_instruction(out, *w, 2);
    for (w = word_list(W_JUMPS); *w != NULL; w++)
        print_jump(out, *w);
    for (w = word_list(W_KEYWORDS); *w != NULL; w++)
        if (instead_text(*w) != NULL)
            fprintf(out, "instead\t%s\t%s\n", *w, instead_text(*w));
    for (w = word_list(W_FOREIGN_JUMPS); *w != NULL; w++)
        fprintf(out, "foreign\t%s\n", *w);
    for (w = word_list(W_KEYWORDS); *w != NULL; w++)
        if (instead_text(*w) == NULL)
            fprintf(out, "keyword\t%s\n", *w);
    fputs("statement\task\nstatement\tasks\n", out);
    for (i = 0; i < (int)(sizeof types / sizeof types[0]); i++)
        fprintf(out, "type\t%s\n", types[i]);
    for (i = 0; i < REG_COUNT; i++)
        fprintf(out, "register\t%s\n", reg_names[i]);
}

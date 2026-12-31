/*
 * learn_read.c - jp10 learn: what gcc made of a C file.
 *
 * gcc compiles the file to an object file, with the options below; it is
 * never run.  objdump then gives three things, read here as text:
 *
 *   objdump -d -r --no-show-raw-insn -w   the instructions, in AT&T form,
 *                                         with the relocation that names
 *                                         what each call goes to
 *   objdump --dwarf=info,loc              the functions, their parameters
 *                                         and variables, their types, and
 *                                         where each one lives over which
 *                                         addresses
 *   objdump --dwarf=decodedline           the C line of each address
 *
 * Text objdump writes in a form not expected here stops jp10 learn with a
 * message; nothing is guessed.
 */
#include <ctype.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>

#include "learn.h"

const char *learn_user_options = NULL;

const char *const learn_gcc_options =
    "-Og -g -fno-jump-tables -fcf-protection=none -fno-stack-protector "
    "-fno-if-conversion -fno-if-conversion2 -fno-optimize-sibling-calls "
    "-mno-red-zone -ffixed-r11 -ffixed-xmm15 -fno-pie -fno-builtin -fno-inline "
    "-fno-shrink-wrap -fno-stack-clash-protection -U_FORTIFY_SOURCE";

/* ------------------------------------------------------------------ */
/* Small helpers                                                      */
/* ------------------------------------------------------------------ */

static char *read_file(const char *path)
{
    FILE *f = fopen(path, "rb");
    char *text;
    long n;

    if (f == NULL)
        return NULL;
    /* Linux opens a folder too, but reads nothing from it */
    if (fgetc(f) == EOF && ferror(f)) {
        fclose(f);
        return NULL;
    }
    fseek(f, 0, SEEK_END);
    n = ftell(f);
    fseek(f, 0, SEEK_SET);
    text = xmalloc((size_t)n + 1);
    if (n > 0 && fread(text, 1, (size_t)n, f) != (size_t)n)
        n = 0;
    text[n] = '\0';
    fclose(f);
    return text;
}

/* Split text into lines, in place. */
static char **split_lines(char *text, int *count)
{
    char **lines = NULL;
    int n = 0;
    char *p = text;

    while (*p != '\0') {
        char *end = strchr(p, '\n');

        lines = grow_one(lines, (size_t)n, sizeof *lines);
        lines[n++] = p;
        if (end == NULL)
            break;
        *end = '\0';
        p = end + 1;
    }
    *count = n;
    return lines;
}

/* Is C line n only a brace, or empty? */
static int brace_only(CFile *f, int n)
{
    const char *s;

    if (n < 1 || n > f->nlines)
        return 1;
    for (s = f->lines[n - 1]; *s; s++)
        if (*s != ' ' && *s != '\t' && *s != '{' && *s != '}' && *s != '\r')
            return 0;
    return 1;
}

static void bad_objdump(const char *what, const char *line)
{
    error_plain("jp10 learn: objdump wrote something it does not expect, in %s:\n"
                "    %s\n"
                "    This objdump is not one jp10 learn knows (it was made with binutils "
                "2.47).", what, line);
}

/* DWARF's numbers for the registers: 0 rax, 1 rdx, 2 rcx, 3 rbx ... */
static int dwarf_reg(int n)
{
    static const int map[17] = { RAX, RDX, RCX, RBX, RSI, RDI, RBP, RSP,
                                 R8, R9, R10, R11, R12, R13, R14, R15, REG_NONE };

    if (n >= 0 && n <= 15)
        return map[n];
    if (n >= 17 && n <= 32)
        return XMM0 + (n - 17);
    return REG_NONE;
}

/* The register a location expression names: "(DW_OP_reg5 (rdi))" */
static int location_reg(const char *s)
{
    const char *p = strstr(s, "DW_OP_reg");
    int n;

    if (p == NULL || strncmp(p, "DW_OP_regx", 10) == 0)
        return REG_NONE;
    /* only a plain register: not one register among others, not a value */
    if (strstr(s, "DW_OP_stack_value") != NULL || strstr(s, "DW_OP_piece") != NULL
        || strstr(s, "DW_OP_entry_value") != NULL)
        return REG_NONE;
    n = atoi(p + 9);
    return dwarf_reg(n);
}

/* ------------------------------------------------------------------ */
/* The debugging information                                          */
/* ------------------------------------------------------------------ */

typedef struct {
    long off;
    int depth;
    char tag[48];
    char *name;
    long type;
    long origin;            /* DW_AT_abstract_origin: the entry that has the name; 0 for none */
    long byte_size;
    int encoding;           /* DW_ATE */
    int has_low;
    unsigned long low, high;
    int high_is_size;
    int external;
    int declaration;
    char *location;         /* the text after "DW_AT_location    : " */
    long member_off;
    long upper;
    int has_upper;
    int decl_line;
} Die;

typedef struct {
    long off;               /* the list's offset */
    CRange *r;
    int n;
} LocList;

static long hex_ref(const char *s)
{
    const char *p = strstr(s, "<0x");

    return p == NULL ? 0 : strtol(p + 3, NULL, 16);
}

/* The value of an attribute line: after the colon */
static const char *attr_value(const char *line)
{
    const char *p = strchr(line, ':');

    if (p == NULL)
        return "";
    p++;
    while (*p == ' ')
        p++;
    return p;
}

static char *attr_name(const char *v)
{
    /* "(indirect string, offset: 0x158): long int" or "fib" */
    if (v[0] == '(') {
        const char *p = strstr(v, "): ");

        if (p != NULL)
            return xstrdup(p + 3);
    }
    return xstrdup(v);
}

static Die *read_dies(char **lines, int n, int *count)
{
    Die *dies = NULL;
    int nd = 0, i;

    for (i = 0; i < n; i++) {
        const char *l = lines[i];
        const char *p;
        int depth;
        unsigned long off;

        if (sscanf(l, " <%d><%lx>: Abbrev Number:", &depth, &off) == 2) {
            Die d;

            memset(&d, 0, sizeof d);
            d.off = (long)off;
            d.depth = depth;
            p = strstr(l, "(DW_TAG_");
            if (p == NULL)
                continue;               /* Abbrev Number: 0, the end of children */
            sscanf(p + 1, "%47[A-Za-z_]", d.tag);
            dies = grow_one(dies, (size_t)nd, sizeof *dies);
            dies[nd++] = d;
            continue;
        }
        if (nd == 0 || strstr(l, "DW_AT_") == NULL)
            continue;
        {
            Die *d = &dies[nd - 1];
            const char *v = attr_value(strstr(l, "DW_AT_"));

            if (strstr(l, "DW_AT_name ") != NULL)
                d->name = attr_name(v);
            else if (strstr(l, "DW_AT_type ") != NULL)
                d->type = hex_ref(v);
            else if (strstr(l, "DW_AT_abstract_origin") != NULL)
                d->origin = hex_ref(v);
            else if (strstr(l, "DW_AT_byte_size ") != NULL)
                d->byte_size = strtol(v, NULL, 0);
            else if (strstr(l, "DW_AT_encoding ") != NULL)
                d->encoding = atoi(v);
            else if (strstr(l, "DW_AT_low_pc ") != NULL) {
                d->has_low = 1;
                d->low = strtoul(v, NULL, 16);
            } else if (strstr(l, "DW_AT_high_pc ") != NULL) {
                d->high = strtoul(v, NULL, 16);
                d->high_is_size = 1;    /* DWARF 4 and 5: a size, from low_pc */
            } else if (strstr(l, "DW_AT_external ") != NULL)
                d->external = 1;
            else if (strstr(l, "DW_AT_declaration ") != NULL)
                d->declaration = 1;
            else if (strstr(l, "DW_AT_location ") != NULL)
                d->location = xstrdup(v);
            else if (strstr(l, "DW_AT_data_member_location") != NULL)
                d->member_off = strtol(v, NULL, 0);
            else if (strstr(l, "DW_AT_decl_line ") != NULL)
                d->decl_line = atoi(v);
            else if (strstr(l, "DW_AT_upper_bound ") != NULL) {
                d->upper = strtol(v, NULL, 0);
                d->has_upper = 1;
            }
        }
    }
    *count = nd;
    return dies;
}

/*
 * The code of an inline function that is also a function of its own has an
 * entry without a name or type.  It points to the entry that has them, and so
 * does each of its parameters and variables.
 */
static void take_origin(Die *d, const Die *dies, int nd)
{
    int k;

    for (k = 0; d->origin != 0 && k < nd; k++)
        if (dies[k].off == d->origin) {
            d->name = dies[k].name;
            d->type = dies[k].type;
            d->external = dies[k].external;
            d->decl_line = dies[k].decl_line;
            return;
        }
}

/*
 * The location lists, as objdump writes them for DWARF 5:
 *
 *     00000014 v000000000000000 v000000000000000 views at 0000000c for:
 *              0000000000000000 0000000000000011 (DW_OP_reg5 (rdi))
 *     00000019 v000000000000000 v000000000000000 views at 0000000e for:
 *              0000000000000011 000000000000002c (DW_OP_reg3 (rbx))
 *     0000002b <End of list>
 *
 * A list starts at the offset of its first entry and runs to <End of
 * list>.  The "location view pair" lines before them are skipped.
 */
static LocList *read_loclists(char **lines, int n, int *count)
{
    LocList *lists = NULL;
    int nl = 0, i;
    int open = 0;

    for (i = 0; i < n; i++) {
        const char *l = lines[i];
        unsigned long lo, hi, off;
        char expr[200];
        const char *p;

        if (strstr(l, "location view pair") != NULL)
            continue;
        if (sscanf(l, "    %8lx", &off) == 1 && strlen(l) > 12 && isxdigit((unsigned char)l[4])
            && l[12] == ' ') {
            if (strstr(l, "<End of list>") != NULL) {
                open = 0;
                continue;
            }
            if (!open) {
                lists = grow_one(lists, (size_t)nl, sizeof *lists);
                memset(&lists[nl], 0, sizeof lists[nl]);
                lists[nl++].off = (long)off;
                open = 1;
            }
            p = l + 12;
            /* DWARF 4: the range on the same line */
            if (sscanf(p, " %16lx %16lx (%199[^\n]", &lo, &hi, expr) != 3)
                continue;
        } else if (!open || sscanf(l, " %16lx %16lx (%199[^\n]", &lo, &hi, expr) != 3) {
            continue;
        }
        {
            LocList *cur = &lists[nl - 1];

            cur->r = grow_one(cur->r, (size_t)cur->n, sizeof *cur->r);
            cur->r[cur->n].lo = lo;
            cur->r[cur->n].hi = hi;
            cur->r[cur->n].reg = location_reg(expr);
            cur->n++;
        }
    }
    *count = nl;
    return lists;
}

CType *learn_type(CFile *f, long die)
{
    int i;

    for (i = 0; i < f->ntypes; i++)
        if (f->types[i]->die == die)
            return f->types[i];
    return NULL;
}

CType *learn_strip(CType *t)
{
    while (t != NULL && t->kind == LT_TYPEDEF)
        t = t->target;
    return t;
}

static void build_types(CFile *f, Die *dies, int nd)
{
    int i, j;

    for (i = 0; i < nd; i++) {
        Die *d = &dies[i];
        CType *t;
        CTKind k;

        if (strcmp(d->tag, "DW_TAG_base_type") == 0) {
            /* DW_ATE: 2 boolean, 4 float, 5 signed, 6 signed char, 7 unsigned, 8 unsigned char */
            switch (d->encoding) {
            case 2: k = LT_BOOL; break;
            case 4: k = LT_FLOAT; break;
            case 5: case 7: k = LT_INT; break;
            case 6: case 8: k = LT_CHAR; break;
            default: k = LT_OTHER; break;
            }
        } else if (strcmp(d->tag, "DW_TAG_pointer_type") == 0) {
            k = LT_POINTER;
        } else if (strcmp(d->tag, "DW_TAG_const_type") == 0
                   || strcmp(d->tag, "DW_TAG_volatile_type") == 0) {
            k = strcmp(d->tag, "DW_TAG_const_type") == 0 ? LT_CONST : LT_OTHER;
        } else if (strcmp(d->tag, "DW_TAG_structure_type") == 0) {
            k = LT_STRUCT;
        } else if (strcmp(d->tag, "DW_TAG_array_type") == 0) {
            k = LT_ARRAY;
        } else if (strcmp(d->tag, "DW_TAG_typedef") == 0) {
            k = LT_TYPEDEF;
        } else if (strcmp(d->tag, "DW_TAG_union_type") == 0
                   || strcmp(d->tag, "DW_TAG_enumeration_type") == 0
                   || strcmp(d->tag, "DW_TAG_subroutine_type") == 0) {
            k = LT_OTHER;
        } else {
            continue;
        }
        t = xmalloc(sizeof *t);
        memset(t, 0, sizeof *t);
        t->kind = k;
        t->die = d->off;
        t->name = d->name;
        t->size = d->byte_size;
        t->is_signed = d->encoding == 5 || d->encoding == 6;
        t->target_die = d->type;
        t->count = -1;
        if (k == LT_POINTER)
            t->size = 8;
        if (k == LT_STRUCT || k == LT_ARRAY) {
            for (j = i + 1; j < nd && dies[j].depth > d->depth; j++) {
                if (dies[j].depth != d->depth + 1)
                    continue;
                if (k == LT_STRUCT && strcmp(dies[j].tag, "DW_TAG_member") == 0) {
                    t->members = grow_one(t->members, (size_t)t->nmembers, sizeof *t->members);
                    t->members[t->nmembers].name = dies[j].name;
                    t->members[t->nmembers].offset = dies[j].member_off;
                    t->members[t->nmembers].type = (CType *)(size_t)dies[j].type;
                    t->nmembers++;
                }
                if (k == LT_ARRAY && strcmp(dies[j].tag, "DW_TAG_subrange_type") == 0)
                    t->count = dies[j].has_upper ? dies[j].upper + 1 : -1;
            }
        }
        f->types = grow_one(f->types, (size_t)f->ntypes, sizeof *f->types);
        f->types[f->ntypes++] = t;
    }
    /* the links, now that every type is there */
    for (i = 0; i < f->ntypes; i++) {
        CType *t = f->types[i];

        if (t->target_die != 0)
            t->target = learn_type(f, t->target_die);
        for (j = 0; j < t->nmembers; j++)
            t->members[j].type = learn_type(f, (long)(size_t)t->members[j].type);
        if (t->kind == LT_TYPEDEF || t->kind == LT_CONST) {
            CType *u = learn_strip(t->target);

            if (u != NULL && t->size == 0)
                t->size = u->size;
        }
        if (t->kind == LT_ARRAY && t->target != NULL && t->count >= 0)
            t->size = t->count * learn_strip(t->target)->size;
    }
}

static void fill_var(CVar *v, Die *d, LocList *lists, int nl)
{
    int k;

    v->name = d->name;
    v->type_die = d->type;
    v->decl_line = d->decl_line;
    if (d->location == NULL)
        return;
    if (strstr(d->location, "(location list)") != NULL) {
        long off = strtol(d->location, NULL, 16);

        for (k = 0; k < nl; k++)
            if (lists[k].off == off) {
                v->ranges = lists[k].r;
                v->nranges = lists[k].n;
            }
        return;
    }
    v->whole_function = 1;
    v->whole_reg = location_reg(d->location);
}

/* ------------------------------------------------------------------ */
/* The instructions                                                   */
/* ------------------------------------------------------------------ */

static int reg_by_gas(const char *name, int *bits)
{
    static const struct { const char *n; int r, b; } table[] = {
        {"rax", RAX, 64}, {"eax", RAX, 32}, {"ax", RAX, 16}, {"al", RAX, 8},
        {"rbx", RBX, 64}, {"ebx", RBX, 32}, {"bx", RBX, 16}, {"bl", RBX, 8},
        {"rcx", RCX, 64}, {"ecx", RCX, 32}, {"cx", RCX, 16}, {"cl", RCX, 8},
        {"rdx", RDX, 64}, {"edx", RDX, 32}, {"dx", RDX, 16}, {"dl", RDX, 8},
        {"rsi", RSI, 64}, {"esi", RSI, 32}, {"si", RSI, 16}, {"sil", RSI, 8},
        {"rdi", RDI, 64}, {"edi", RDI, 32}, {"di", RDI, 16}, {"dil", RDI, 8},
        {"rbp", RBP, 64}, {"ebp", RBP, 32}, {"bp", RBP, 16}, {"bpl", RBP, 8},
        {"rsp", RSP, 64}, {"esp", RSP, 32}, {"sp", RSP, 16}, {"spl", RSP, 8},
        {"rip", -2, 64},
    };
    size_t i;

    for (i = 0; i < sizeof table / sizeof table[0]; i++)
        if (strcmp(name, table[i].n) == 0) {
            *bits = table[i].b;
            return table[i].r;
        }
    if (name[0] == 'r' && isdigit((unsigned char)name[1])) {
        int n = atoi(name + 1);
        const char *s = name + 1;

        while (isdigit((unsigned char)*s))
            s++;
        if (n < 8 || n > 15)
            return REG_NONE;
        *bits = *s == '\0' ? 64 : *s == 'd' ? 32 : *s == 'w' ? 16 : *s == 'b' ? 8 : 0;
        if (*bits == 0)
            return REG_NONE;
        return R8 + (n - 8);
    }
    if (strncmp(name, "xmm", 3) == 0) {
        int n = atoi(name + 3);

        *bits = 128;
        if (n >= 0 && n <= 15)
            return XMM0 + n;
    }
    return REG_NONE;
}

/* One operand in AT&T form; 0 if it is not one this reads */
static int parse_operand(const char *s, COp *o)
{
    memset(o, 0, sizeof *o);
    o->base = o->index = REG_NONE;
    while (*s == ' ')
        s++;
    if (*s == '%') {
        o->kind = O_REG;
        o->reg = reg_by_gas(s + 1, &o->bits);
        return o->reg != REG_NONE && o->reg != -2;
    }
    if (*s == '$') {
        o->kind = O_IMM;
        o->imm = (long long)strtoull(s + 1, NULL, 0);
        return 1;
    }
    /* memory: [disp](base,index,scale) */
    o->kind = O_MEM;
    o->scale = 1;
    if (*s != '(') {
        char *end;

        o->disp = strtoll(s, &end, 0);
        if (end == s)
            return 0;
        s = end;
    }
    if (*s == '(') {
        char b[16] = "", x[16] = "";
        int scale = 1, bits;

        s++;
        if (*s == '%') {
            sscanf(s + 1, "%15[a-z0-9]", b);
            o->base = reg_by_gas(b, &bits);
            if (o->base == REG_NONE)
                return 0;
        }
        s = strchr(s, ',') != NULL && strchr(s, ',') < strchr(s, ')') ? strchr(s, ',') : strchr(s, ')');
        if (s != NULL && *s == ',') {
            s++;
            if (*s == '%') {
                sscanf(s + 1, "%15[a-z0-9]", x);
                o->index = reg_by_gas(x, &bits);
                if (o->index == REG_NONE)
                    return 0;
            }
            s = strchr(s, ',');
            if (s != NULL)
                scale = atoi(s + 1);
        }
        o->scale = scale;
        return 1;
    }
    return *s == '\0' || *s == ' ';
}

/* Split "a,b(c,d),e" at the commas outside parentheses, each part whole */
static int split_operands(const char *s, char *parts[3])
{
    const char *start = s;
    int n = 0, depth = 0;

    for (; *s != '\0'; s++) {
        if (*s == '(')
            depth++;
        if (*s == ')')
            depth--;
        if (*s == ',' && depth == 0) {
            parts[n] = xstrndup(start, (size_t)(s - start));
            if (++n == 3)
                return -1;
            start = s + 1;
        }
    }
    parts[n] = xstrndup(start, (size_t)(s - start));
    return s == start && n == 0 ? 0 : n + 1;
}

static char suffix_of(int bits)
{
    return bits == 8 ? 'b' : bits == 16 ? 'w' : bits == 32 ? 'l' : 'q';
}

/* gcc's own spelling, for the comments: "movzbl (%rdi), %eax" */
static void spell(CInsn *in, const char *mn, const char *opsrc)
{
    char m[32];
    char *parts[3];
    int n = split_operands(opsrc, parts), i, bits = 0;
    size_t len = strlen(mn);

    snprintf(m, sizeof m, "%s", mn);
    for (i = 0; i < in->nops; i++)
        if (in->op[i].kind == O_REG && in->op[i].bits <= 64)
            bits = in->op[i].bits;
    /* the size suffix objdump leaves out when the registers say it */
    if (bits != 0 && len < sizeof m - 1 && !in->has_target && in->callee == NULL) {
        static const char *const plain[] = {
            "mov", "add", "sub", "and", "or", "xor", "cmp", "test", "inc", "dec", "neg",
            "not", "shl", "shr", "sar", "sal", "rol", "ror", "imul", "idiv", "div", "mul",
            "lea", "push", "pop", NULL };
        int k;

        for (k = 0; plain[k] != NULL; k++)
            if (strcmp(mn, plain[k]) == 0) {
                m[len] = suffix_of(strcmp(mn, "push") == 0 || strcmp(mn, "pop") == 0 ? 64 : bits);
                m[len + 1] = '\0';
            }
    }
    in->text = xstrdup(m);
    for (i = 0; i < n; i++) {
        const char *p = parts[i];
        char *op;

        while (*p == ' ')
            p++;
        if (*p == '$') {
            long long v = (long long)strtoull(p + 1, NULL, 0);
            int b = bits != 0 ? bits : 64;

            if (b < 64 && (v >> (b - 1)) & 1)
                v -= 1LL << b;      /* as gcc writes it: signed */
            op = textf("$%lld", v);
        } else if (in->has_target) {
            op = "";
        } else {
            /* 0x10(%rdi) -> 16(%rdi) */
            char *end;
            long long d = strtoll(p, &end, 0);

            if (end != p && *end == '(')
                op = textf("%lld%s", d, end);
            else
                op = xstrdup(p);
        }
        if (op[0] == '\0')
            continue;
        in->text = textf("%s%s%s", in->text, i == 0 ? "\t" : ", ", op);
    }
    /* a tab after the mnemonic reads as one space in a comment */
    {
        char *t = strchr(in->text, '\t');

        if (t != NULL)
            *t = ' ';
    }
}

/* The symbol at S, whole: objdump writes "name", "name-0x4" and "name+0x10>".
 * A name cut short, by its length or at a $, can be the name of another function. */
static char *symbol_name(const char *s)
{
    return xstrndup(s, strcspn(s, "+-> \t"));
}

static void parse_insn(CInsn *in, unsigned long addr, const char *body)
{
    char mn[24] = "", *rest;
    char *parts[3];
    const char *p = body;
    int n, i;

    memset(in, 0, sizeof *in);
    in->addr = addr;
    /* prefixes objdump writes before a nop: "cs nopw", "data16 cs nopw" */
    while (strncmp(p, "cs ", 3) == 0 || strncmp(p, "ds ", 3) == 0
           || strncmp(p, "data16 ", 7) == 0)
        p = strchr(p, ' ') + 1;
    sscanf(p, "%23s", mn);
    p += strlen(mn);
    while (*p == ' ' || *p == '\t')
        p++;
    rest = xstrdup(p);
    /* a relocation on the same line, after a tab */
    {
        char *t = strchr(rest, '\t');

        if (t != NULL) {
            char *r = strstr(t, "R_X86_64_");

            *t = '\0';
            if (r != NULL) {
                const char *nm = strchr(r, '\t') != NULL ? strchr(r, '\t') + 1 : r;

                in->callee = symbol_name(nm);
                nm += strlen(in->callee);
                if (*nm == '+' || *nm == '-')
                    in->symoff = strtoll(nm, NULL, 16);
            }
        }
    }
    snprintf(in->mn, sizeof in->mn, "%s", mn);
    if (mn[0] == 'j' || strcmp(mn, "call") == 0) {
        /* "jmp    14 <count_char+0x14>" */
        if (isxdigit((unsigned char)rest[0])) {
            in->has_target = mn[0] == 'j';
            in->target = strtoul(rest, NULL, 16);
        }
        if (strcmp(mn, "call") == 0 && in->callee == NULL) {
            const char *lt = strchr(rest, '<');

            if (lt != NULL)
                in->callee = symbol_name(lt + 1);
        }
        if (strcmp(mn, "call") == 0)
            in->has_target = 0;
        spell(in, mn, "");
        if (in->has_target)
            in->text = xstrdup(mn);
        else if (in->callee != NULL)
            in->text = textf("call %s", in->callee);
        return;
    }
    n = split_operands(rest, parts);
    if (n < 0)
        n = 0;
    for (i = 0; i < n; i++)
        if (!parse_operand(parts[i], &in->op[i]))
            in->op[i].kind = O_NONE;
    in->nops = n;
    /* a global's name, from a relocation on a memory operand */
    if (in->callee != NULL) {
        for (i = 0; i < n; i++)
            if ((in->op[i].kind == O_MEM || in->op[i].kind == O_IMM) && in->op[i].sym == NULL) {
                in->op[i].sym = in->callee;
                in->op[i].symoff = in->symoff;
            }
        in->callee = NULL;
    }
    spell(in, mn, rest);
}

/* ------------------------------------------------------------------ */
/* Running gcc and objdump                                            */
/* ------------------------------------------------------------------ */

/* Linux takes no word of a command longer than this, and all of ours is one
 * word: what sh gets after -c.  (MAX_ARG_STRLEN, with the 0 at its end) */
#define LONGEST_COMMAND (128 * 1024 - 1)

void learn_not_started(const char *tool)
{
    error_plain("jp10 learn: %s could not be started\n"
                "Linux refused to start a process. Try it again.", tool);
}

/* Runs TOOL with WORDS, and gives what it wrote.  exec: sh is then the tool,
 * and has no process of its own to start. */
static char *run_capture(const char *tool, const char *words, const char *out, int *status)
{
    char *cmd = textf("exec %s %s > '%s' 2>&1", tool, words, out);

    if (strlen(cmd) > LONGEST_COMMAND)
        error_plain("jp10 learn: the gcc options are too long\nGive fewer, or shorter ones.");
    *status = run_stoppable(cmd);
    free(cmd);
    if (*status == -1)
        learn_not_started(tool);
    return read_file(out);
}

/* What objdump writes of OBJ with OPTIONS */
static char *run_objdump(const char *options, const char *obj, const char *out, int *status)
{
    char *words = textf("%s '%s'", options, obj), *text;

    text = run_capture("objdump", words, out, status);
    free(words);
    return text;
}

CFile *learn_read(const char *cpath, const char *tmpdir)
{
    CFile *f = xmalloc(sizeof *f);
    char *words, *path, *obj;
    char *text, **lines, *src;
    int n, status, i, j, nd, nl;
    Die *dies;
    LocList *lists;
    const char *slash;

    memset(f, 0, sizeof f[0]);
    f->path = cpath;
    slash = strrchr(cpath, '/');
    f->base = xstrdup(slash != NULL ? slash + 1 : cpath);
    if (strlen(f->base) > 2 && strcmp(f->base + strlen(f->base) - 2, ".c") == 0)
        f->base[strlen(f->base) - 2] = '\0';
    src = read_file(cpath);
    if (src == NULL)
        error_plain("cannot open %s\nCheck the file name and that you can read it.", cpath);
    f->lines = split_lines(src, &f->nlines);

    if (strchr(cpath, '\'') != NULL)
        error_plain("a ' in the file name\nGive the file a name without one.");
    obj = textf("%s/learn.o", tmpdir);
    path = textf("%s/gcc.txt", tmpdir);
    /* the user's options first: where one says otherwise (-O2), learn's own win */
    words = textf("-c %s%s%s -o '%s' '%s'", learn_user_options != NULL ? learn_user_options : "",
                  learn_user_options != NULL ? " " : "", learn_gcc_options, obj, cpath);
    text = run_capture("gcc", words, path, &status);
    free(words);
    if (status == 126 || status == 127)     /* sh found none, or none it may run */
        error_plain("jp10 learn: gcc could not be started\nIs gcc installed?");
    if (status != 0) {
        fputs(text != NULL ? text : "", stderr);
        error_plain("jp10 learn: gcc could not compile %s\nThe messages above are gcc's own.",
                    cpath);
    }
    /* the debugging information */
    text = run_objdump("--dwarf=info", obj, path, &status);
    if (status != 0 || text == NULL)
        error_plain("jp10 learn: objdump --dwarf=info failed\nIs objdump (binutils) installed?");
    lines = split_lines(text, &n);
    dies = read_dies(lines, n, &nd);
    text = run_objdump("--dwarf=loc", obj, path, &status);
    lines = split_lines(text != NULL ? text : xstrdup(""), &n);
    lists = read_loclists(lines, n, &nl);
    build_types(f, dies, nd);

    /* the functions, their parameters and variables */
    for (i = 0; i < nd; i++) {
        Die *d = &dies[i];
        CFunc fn;
        int inlined = 0;        /* how deep the code of another function starts, or 0 */

        if (strcmp(d->tag, "DW_TAG_subprogram") != 0 || d->depth != 1)
            continue;
        take_origin(d, dies, nd);
        if (d->name == NULL && d->has_low && !d->declaration)
            bad_objdump("the debugging information", "a function without a name");
        memset(&fn, 0, sizeof fn);
        fn.name = d->name;
        fn.external = d->external;
        fn.type_die = d->type;
        fn.type = d->type != 0 ? learn_type(f, d->type) : NULL;
        if (d->has_low && !d->declaration) {
            fn.defined = 1;
            fn.lo = d->low;
            fn.hi = d->high_is_size ? d->low + d->high : d->high;
        }
        for (j = i + 1; j < nd && dies[j].depth > d->depth; j++) {
            Die *c = &dies[j];
            CVar v;

            if (inlined != 0 && c->depth <= inlined)
                inlined = 0;
            if (inlined == 0 && strcmp(c->tag, "DW_TAG_inlined_subroutine") == 0)
                inlined = c->depth;
            if (inlined == 0 && d->origin != 0)
                take_origin(c, dies, nd);
            memset(&v, 0, sizeof v);
            if (strcmp(c->tag, "DW_TAG_formal_parameter") == 0 && c->depth == d->depth + 1) {
                fill_var(&v, c, lists, nl);
                v.is_param = 1;
                v.type = learn_type(f, v.type_die);
                fn.params = grow_one(fn.params, (size_t)fn.nparams, sizeof *fn.params);
                fn.params[fn.nparams++] = v;
            } else if (strcmp(c->tag, "DW_TAG_variable") == 0 && c->name != NULL) {
                fill_var(&v, c, lists, nl);
                v.type = learn_type(f, v.type_die);
                fn.vars = grow_one(fn.vars, (size_t)fn.nvars, sizeof *fn.vars);
                fn.vars[fn.nvars++] = v;
            }
        }
        f->funcs = grow_one(f->funcs, (size_t)f->nfuncs, sizeof *f->funcs);
        f->funcs[f->nfuncs++] = fn;
    }

    /* the instructions */
    text = run_objdump("-d -r --no-show-raw-insn -w", obj, path, &status);
    if (status != 0 || text == NULL)
        error_plain("jp10 learn: objdump -d failed\nIs objdump (binutils) installed?");
    lines = split_lines(text, &n);
    {
        CFunc *cur = NULL;

        for (i = 0; i < n; i++) {
            const char *l = lines[i];
            unsigned long addr;
            int at = 0;             /* where the name in "0000 <name>:" starts */

            if (sscanf(l, "%lx <%n", &addr, &at) == 1 && at > 0 && l[at] != '\0' && l[at] != '>') {
                char *name = xstrndup(l + at, strcspn(l + at, ">"));

                cur = NULL;
                /* the address too: a clone of gcc's has the name of its function */
                for (j = 0; j < f->nfuncs; j++)
                    if (f->funcs[j].defined && f->funcs[j].lo == addr
                        && strcmp(f->funcs[j].name, name) == 0)
                        cur = &f->funcs[j];
                free(name);
                continue;
            }
            if (cur == NULL)
                continue;
            if (sscanf(l, " %lx:", &addr) == 1 && strchr(l, ':') != NULL && l[0] == ' ') {
                const char *body = strchr(l, ':') + 1;

                while (*body == '\t' || *body == ' ')
                    body++;
                if (*body == '\0')
                    continue;
                if (strncmp(body, "R_X86_64_", 9) == 0)
                    bad_objdump("the instructions", l);     /* -w keeps them on the line */
                cur->insns = grow_one(cur->insns, (size_t)cur->ninsns, sizeof *cur->insns);
                parse_insn(&cur->insns[cur->ninsns], addr, body);
                cur->ninsns++;
            }
        }
        for (j = 0; j < f->nfuncs; j++) {
            CFunc *fn = &f->funcs[j];
            int k;

            for (k = 0; k < fn->ninsns; k++)
                fn->insns[k].next = k + 1 < fn->ninsns ? fn->insns[k + 1].addr : fn->hi;
        }
    }

    /* the constants: text the code points to */
    text = run_objdump("-s", obj, path, &status);
    lines = split_lines(text != NULL ? text : xstrdup(""), &n);
    {
        CSection *cur = NULL;

        for (i = 0; i < n; i++) {
            const char *l = lines[i];
            int at = 0;

            sscanf(l, "Contents of section %n", &at);
            if (at > 0 && l[at] != '\0' && l[at] != ':') {
                char *name = xstrndup(l + at, strcspn(l + at, ":"));

                cur = NULL;
                if (strncmp(name, ".rodata", 7) == 0) {
                    f->secs = grow_one(f->secs, (size_t)f->nsecs, sizeof *f->secs);
                    cur = &f->secs[f->nsecs++];
                    memset(cur, 0, sizeof *cur);
                    cur->name = xstrdup(name);
                }
                continue;
            }
            if (cur != NULL && l[0] == ' ') {
                /* " 0000 6e206973 20256c64 ...  n is %ld" */
                const char *p = l + 1;
                long at = strtol(p, NULL, 16);
                int g, k;

                p = strchr(p, ' ');
                for (g = 0; g < 4 && p != NULL; g++) {
                    while (*p == ' ')
                        p++;
                    for (k = 0; k < 4 && isxdigit((unsigned char)p[0])
                                && isxdigit((unsigned char)p[1]); k++, p += 2) {
                        char hx[3] = { p[0], p[1], 0 };

                        if (at + 1 > cur->size) {
                            cur->bytes = xrealloc(cur->bytes, (size_t)at + 1);
                            cur->size = at + 1;
                        }
                        cur->bytes[at++] = (unsigned char)strtol(hx, NULL, 16);
                    }
                    if (*p != ' ')
                        break;
                }
            }
        }
    }

    /* the C line of each address */
    text = run_objdump("--dwarf=decodedline", obj, path, &status);
    lines = split_lines(text != NULL ? text : xstrdup(""), &n);
    {
        const char *bn = strrchr(cpath, '/') != NULL ? strrchr(cpath, '/') + 1 : cpath;

        for (i = 0; i < n; i++) {
            char file[300];
            char lnum[32];
            unsigned long addr;

            if (sscanf(lines[i], "%299s %31s %lx", file, lnum, &addr) != 3)
                continue;
            if (strcmp(file, bn) != 0 || !isdigit((unsigned char)lnum[0]))
                continue;
            for (j = 0; j < f->nfuncs; j++) {
                CFunc *fn = &f->funcs[j];
                int k, ln = atoi(lnum);

                /* the last row for it wins, but a line that is only a brace
                 * does not take the place of one with words */
                for (k = 0; k < fn->ninsns; k++)
                    if (fn->insns[k].addr == addr) {
                        int old = fn->insns[k].line;

                        if (old == 0 || !brace_only(f, ln) || brace_only(f, old))
                            fn->insns[k].line = ln;
                    }
            }
        }
        /* an instruction with no row of its own belongs to the line before */
        for (j = 0; j < f->nfuncs; j++) {
            CFunc *fn = &f->funcs[j];
            int k, last = 0;

            for (k = 0; k < fn->ninsns; k++) {
                if (fn->insns[k].line == 0)
                    fn->insns[k].line = last;
                last = fn->insns[k].line;
            }
        }
    }
    return f;
}

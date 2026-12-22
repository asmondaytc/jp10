/*
 * hdrcheck.c - check a description file jp10 header wrote against the real
 * header, by compiling C files (stage 8).  It shares no code with jp10.
 *
 *   hdrcheck FILE.j10 HEADER DIR [CFLAGS]
 *
 * For every function: each argument's type, the result's type and the
 * number of arguments.  gcc names them itself: the check calls each
 * function with an argument of a struct type it cannot take, and gcc's
 * error gives the type each argument should have, and the type of the
 * result.  The compiler is then asked what each of those types is (whole
 * number, decimal or pointer, its size, and its sign), and that must be
 * what the JP10 type says.  What a pointer points to is asked too: another
 * pointer (**u8), a number of the same size, or a struct or union.
 *
 * For every struct with fields: its size, and each field's place and size,
 * worked out from the JP10 types by C's rules (which tests/tools/layout
 * checks jp10 follows), against offsetof and sizeof.
 *
 * A union is a struct with one field, bytes: the compiler must say it is a
 * union, of that size and alignment.
 *
 * For every constant: its value, against the compiler's; SIZEOF_NAME
 * against sizeof.
 *
 * For every text: that C's macro is a string written out, of that length,
 * with those bytes.
 *
 * The C files go in DIR.  Prints one line per difference, then a line of
 * totals; exit status 1 if anything differs.
 */
#define _POSIX_C_SOURCE 200809L
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void *xmalloc(size_t n)
{
    void *p = malloc(n ? n : 1);

    if (p == NULL) {
        fprintf(stderr, "hdrcheck: out of memory\n");
        exit(2);
    }
    return p;
}

static char *xstrdup(const char *s)
{
    char *p = xmalloc(strlen(s) + 1);

    strcpy(p, s);
    return p;
}

static char *read_whole(const char *path)
{
    FILE *f = fopen(path, "rb");
    char *buf;
    long n;

    if (f == NULL)
        return NULL;
    fseek(f, 0, SEEK_END);
    n = ftell(f);
    fseek(f, 0, SEEK_SET);
    buf = xmalloc((size_t)n + 1);
    n = (long)fread(buf, 1, (size_t)n, f);
    buf[n] = '\0';
    fclose(f);
    return buf;
}

static char *trim(char *s)
{
    char *e;

    while (isspace((unsigned char)*s))
        s++;
    e = s + strlen(s);
    while (e > s && isspace((unsigned char)e[-1]))
        *--e = '\0';
    return s;
}

/* ---- what the description file says ----------------------------------- */

#define MAXP 32
typedef struct {
    char *name;
    int nparams, varargs;
    char *ptype[MAXP];
    char *ret;          /* NULL: no result */
    int line;           /* its line in the C file of calls */
} Func;

typedef struct {
    char *name;
    int nfields;
    char *fname[300], *ftype[300];
    int foff[300], fsize[300];
    int size, align, done;
} Struct;

typedef struct {
    char *name;
    long long value;
} Const;

static Func funcs[20000];
static int nfuncs;
static Struct structs[4000];
static int nstructs;
static Const consts[20000];
static int nconsts;

typedef struct {
    char *name;
    unsigned char *bytes;
    int len;
} Text;

static Text texts[20000];
static int ntexts;

/* NAME = "...", from a text section: the string's bytes. */
static void read_text(char *s)
{
    char *eq = strchr(s, '='), *p;
    Text *t = &texts[ntexts];

    if (eq == NULL)
        return;
    *eq = '\0';
    t->name = xstrdup(trim(s));
    p = trim(eq + 1);
    t->bytes = xmalloc(strlen(p) + 1);
    t->len = 0;
    if (*p == '"')
        for (p++; *p && *p != '"'; p++) {
            int c = (unsigned char)*p;

            if (c == '\\') {
                c = (unsigned char)*++p;
                c = c == 'n' ? '\n' : c == 't' ? '\t' : c == 'r' ? '\r' : c == '0' ? 0 : c;
            }
            t->bytes[t->len++] = (unsigned char)c;
        }
    ntexts++;
}

static Struct *struct_named(const char *name)
{
    int i;

    for (i = 0; i < nstructs; i++)
        if (strcmp(structs[i].name, name) == 0)
            return &structs[i];
    return NULL;
}

static void read_file(const char *path)
{
    char *text = read_whole(path), *line, *next;
    int section = 0;            /* 1 const, 2 struct, 3 functions, 4 text */
    Struct *open = NULL;

    if (text == NULL) {
        fprintf(stderr, "hdrcheck: cannot read %s\n", path);
        exit(2);
    }
    for (line = text; line != NULL && *line; line = next) {
        char *s, *hash;

        next = strchr(line, '\n');
        if (next != NULL)
            *next++ = '\0';
        if (line[0] == '#')
            continue;
        s = trim(line);
        if (strncmp(s, "text ", 5) == 0) {
            section = 4;
            s = trim(s + 5);
        }
        if (section == 4 && strncmp(s, "public ", 7) == 0) {
            read_text(s + 7);           /* a # may be in the string */
            continue;
        }
        hash = strstr(line, "  #");
        if (hash != NULL)
            *hash = '\0';
        s = trim(line);
        if (strncmp(s, "const ", 6) == 0) {
            section = 1;
            s = trim(s + 6);
        } else if (strncmp(s, "struct ", 7) == 0) {
            section = 2;
            s = trim(s + 7);
        } else if (strcmp(s, "functions") == 0) {
            section = 3;
            continue;
        }
        if (*s == '\0')
            continue;
        if (section == 1 && strncmp(s, "public ", 7) == 0) {
            char *eq = strchr(s, '=');

            if (eq == NULL)
                continue;
            *eq = '\0';
            consts[nconsts].name = xstrdup(trim(s + 7));
            /* as 64 bits: 18446744073709551615 is -1 to (long long) */
            {
                const char *v = trim(eq + 1);

                if (v[0] == '-')
                    consts[nconsts].value = (long long)(0ULL - strtoull(v + 1, NULL, 0));
                else
                    consts[nconsts].value = (long long)strtoull(v, NULL, 0);
            }
            nconsts++;
        } else if (section == 2) {
            if (open != NULL) {
                char *colon;

                if (strcmp(s, "}") == 0) {
                    open = NULL;
                    continue;
                }
                colon = strchr(s, ':');
                if (colon == NULL)
                    continue;
                *colon = '\0';
                {
                    char *t = trim(colon + 1);
                    size_t n = strlen(t);

                    if (n > 0 && t[n - 1] == ',')
                        t[n - 1] = '\0';
                    open->fname[open->nfields] = xstrdup(trim(s));
                    open->ftype[open->nfields] = xstrdup(trim(t));
                    open->nfields++;
                }
            } else if (strncmp(s, "public ", 7) == 0) {
                char *name = trim(s + 7), *brace = strchr(name, '{');

                if (brace == NULL)
                    continue;           /* opaque */
                *brace = '\0';
                open = &structs[nstructs++];
                memset(open, 0, sizeof *open);
                open->name = xstrdup(trim(name));
            }
        } else if (section == 3 && strncmp(s, "public c ", 9) == 0) {
            Func *f = &funcs[nfuncs++];
            char *open_p = strchr(s, '('), *close_p = strrchr(s, ')'), *p, *ret;

            memset(f, 0, sizeof *f);
            *open_p = '\0';
            f->name = xstrdup(trim(s + 9));
            *close_p = '\0';
            ret = strstr(close_p + 1, "returns ");
            if (ret != NULL && strcmp(trim(ret + 8), "never") != 0)
                f->ret = xstrdup(trim(ret + 8));        /* returns never: no result */
            for (p = strtok(open_p + 1, ","); p != NULL; p = strtok(NULL, ",")) {
                char *colon;

                p = trim(p);
                if (strcmp(p, "...") == 0) {
                    f->varargs = 1;
                    continue;
                }
                colon = strchr(p, ':');
                if (colon != NULL && f->nparams < MAXP)
                    f->ptype[f->nparams++] = xstrdup(trim(colon + 1));
            }
        }
    }
}

/* ---- JP10 types: size and alignment by C's rules ------------------------- */

static int layout(Struct *s);

/* The size and alignment of JP10 type T; 0 if unknown. */
static int type_size(const char *t, int *align)
{
    char base[300];
    const char *br;
    int n = 1, size;

    if (strncmp(t, "reads ", 6) == 0)
        t += 6;
    br = strchr(t, '[');
    snprintf(base, sizeof base, "%.*s", br ? (int)(br - t) : (int)strlen(t), t);
    if (br != NULL)
        n = atoi(br + 1);
    if (base[0] == '*' || strcmp(base, "callback") == 0)
        size = 8;
    else if (strcmp(base, "i8") == 0 || strcmp(base, "u8") == 0)
        size = 1;
    else if (strcmp(base, "i16") == 0 || strcmp(base, "u16") == 0)
        size = 2;
    else if (strcmp(base, "i32") == 0 || strcmp(base, "u32") == 0 || strcmp(base, "f32") == 0)
        size = 4;
    else if (strcmp(base, "i64") == 0 || strcmp(base, "u64") == 0 || strcmp(base, "f64") == 0)
        size = 8;
    else {
        Struct *in = struct_named(base);

        if (in == NULL || !layout(in))
            return 0;
        *align = in->align;
        return in->size * n;
    }
    *align = size;
    return size * n;
}

static int layout(Struct *s)
{
    int i, at = 0, most = 1;

    if (s->done)
        return s->done > 0;
    s->done = -1;
    for (i = 0; i < s->nfields; i++) {
        int al = 1, sz = type_size(s->ftype[i], &al);

        if (sz == 0)
            return 0;
        at = (at + al - 1) / al * al;
        s->foff[i] = at;
        s->fsize[i] = sz;
        at += sz;
        if (al > most)
            most = al;
    }
    s->size = (at + most - 1) / most * most;
    s->align = most;
    s->done = 1;
    return 1;
}

/* ---- running the compiler ---------------------------------------------- */

static const char *dir, *header, *cflags;
static int problems;

static void problem(const char *fmt, const char *a, const char *b, const char *c)
{
    printf(fmt, a, b, c);
    printf("\n");
    problems++;
}

static int run(const char *cmd)
{
    int r = system(cmd);

    return r == 0 ? 0 : 1;
}

/* Compile and run probe lines, one statement each, dropping each line gcc
 * refuses; the program's output. */
static char *run_probes(char **lines, int n, int *dropped)
{
    char path[1100], cmd[9000];
    int round, i;

    for (round = 0; round < 60; round++) {
        FILE *f;
        char *errs, *at;
        int any = 0;

        snprintf(path, sizeof path, "%s/probe.c", dir);
        f = fopen(path, "w");
        fprintf(f, "#include <%s>\n#include <stdio.h>\n#include <stddef.h>\n#include <string.h>\n"
                   "int main(void)\n{\n", header);
        /* each in a block of its own: a wrong guess such as struct NAME
           for a union declares a tag that would spoil the next line */
        for (i = 0; i < n; i++)
            fprintf(f, "%s%s%s\n", dropped[i] ? "" : "{ ", dropped[i] ? "" : lines[i],
                    dropped[i] ? "" : " }");
        fprintf(f, "return 0;\n}\n");
        fclose(f);
        snprintf(cmd, sizeof cmd, "gcc -w %s -o '%s/probe' '%s' 2> '%s/probe.err'", cflags,
                 dir, path, dir);
        if (run(cmd) == 0) {
            snprintf(cmd, sizeof cmd, "'%s/probe' > '%s/probe.out'", dir, dir);
            if (run(cmd) != 0)
                return NULL;
            snprintf(path, sizeof path, "%s/probe.out", dir);
            return read_whole(path);
        }
        snprintf(path, sizeof path, "%s/probe.err", dir);
        errs = read_whole(path);
        for (at = errs; at != NULL && (at = strstr(at, "probe.c:")) != NULL; at++) {
            int line = atoi(at + 8) - 7;        /* the probes start on line 7 */

            if (line >= 0 && line < n && !dropped[line]) {
                dropped[line] = 1;
                any = 1;
            }
        }
        free(errs);
        if (!any)
            return NULL;
    }
    return NULL;
}

/* ---- the functions: types from gcc's own errors -------------------------- */

typedef struct {
    char *ctext;                /* the C type as gcc wrote it */
    int cls, size, sgn, pointee_fn, known;
    int pointee_known;          /* the probe of what a pointer points to ran */
    int target_known, target_cls, target_size;  /* the class and size of what it points to */
} CType;

static CType ctypes[40000];
static int nctypes;

static int ctype_of(const char *text)
{
    int i;

    for (i = 0; i < nctypes; i++)
        if (strcmp(ctypes[i].ctext, text) == 0)
            return i;
    memset(&ctypes[nctypes], 0, sizeof ctypes[nctypes]);
    ctypes[nctypes].ctext = xstrdup(text);
    return nctypes++;
}

static int *argtype[20000];     /* per function: the ctype of each argument, -1 unknown */
static int rettype[20000];      /* -1 unknown, -2 void */
static int count_wrong[20000];  /* gcc said too many or too few arguments */
static int not_declared[20000];

/* The first '...' after AT, copied to OUT. */
static int quoted(const char *at, char *out, size_t n)
{
    const char *a = strchr(at, '\''), *b;

    if (a == NULL)
        return 0;
    b = strchr(a + 1, '\'');
    if (b == NULL)
        return 0;
    snprintf(out, n, "%.*s", (int)(b - a - 1), a + 1);
    return 1;
}

static void find_function_types(void)
{
    char path[1100], cmd[9000];
    char *errs, *line, *next;
    FILE *f;
    int i, j, cur = -1, arg = -1;

    snprintf(path, sizeof path, "%s/calls.c", dir);
    f = fopen(path, "w");
    fprintf(f, "#include <%s>\nstruct jp10_wrong { int x; };\nvoid jp10_calls(void)\n{\n"
               "    struct jp10_wrong w = { 0 };\n", header);
    for (i = 0; i < nfuncs; i++) {
        funcs[i].line = 6 + i;
        fprintf(f, "    { struct jp10_wrong r = (%s)(", funcs[i].name);
        for (j = 0; j < funcs[i].nparams; j++)
            fprintf(f, "%sw", j ? ", " : "");
        fprintf(f, "); (void)r; }\n");
        argtype[i] = xmalloc(sizeof(int) * MAXP);
        for (j = 0; j < MAXP; j++)
            argtype[i][j] = -1;
        rettype[i] = -1;
    }
    fprintf(f, "    (void)w;\n}\n");
    fclose(f);
    snprintf(cmd, sizeof cmd, "LC_ALL=C gcc -fsyntax-only -fmax-errors=0 -fno-diagnostics-show-caret "
             "-fdiagnostics-plain-output %s '%s' 2> '%s/calls.err'", cflags, path, dir);
    run(cmd);
    snprintf(path, sizeof path, "%s/calls.err", dir);
    errs = read_whole(path);
    for (line = errs; line != NULL && *line; line = next) {
        char *c, text[1000];
        int ln;

        next = strchr(line, '\n');
        if (next != NULL)
            *next++ = '\0';
        /* the note giving an argument's type may name the header's file */
        if (cur >= 0 && arg >= 0 && arg < MAXP && strstr(line, "note: expected ") != NULL
            && quoted(strstr(line, "note: expected "), text, sizeof text)) {
            argtype[cur][arg] = ctype_of(text);
            arg = -1;
            continue;
        }
        c = strstr(line, "/calls.c:");
        if (c == NULL)
            continue;
        ln = atoi(c + 9);
        if (ln >= 6 && ln < 6 + nfuncs && strstr(line, ": error: ") != NULL) {
            cur = ln - 6;
            arg = -1;
            if (strstr(line, "incompatible type for argument ") != NULL)
                arg = atoi(strstr(line, "argument ") + 9) - 1;
            else if (strstr(line, "too many arguments") != NULL
                     || strstr(line, "too few arguments") != NULL)
                count_wrong[cur] = 1;
            else if (strstr(line, "implicit declaration") != NULL)
                not_declared[cur] = 1;
            else if (strstr(line, "void value not ignored") != NULL)
                rettype[cur] = -2;
            else if (strstr(line, "using type ") != NULL
                     && quoted(strstr(line, "using type "), text, sizeof text))
                rettype[cur] = ctype_of(text);
        }
    }
    free(errs);

    /* The result: a second file calls each function with arguments of
       the right types, and gcc says what it cannot put in the struct. */
    snprintf(path, sizeof path, "%s/results.c", dir);
    f = fopen(path, "w");
    fprintf(f, "#include <%s>\nstruct jp10_wrong { int x; };\nvoid jp10_calls(void)\n{\n"
               "    int jp10_line_5;\n", header);
    for (i = 0; i < nfuncs; i++) {
        fprintf(f, "    { struct jp10_wrong r; r = (%s)(", funcs[i].name);
        for (j = 0; j < funcs[i].nparams; j++) {
            if (argtype[i][j] >= 0)
                fprintf(f, "%s*(__typeof__(%s) *)0", j ? ", " : "", ctypes[argtype[i][j]].ctext);
            else
                fprintf(f, "%s0", j ? ", " : "");
        }
        fprintf(f, "); (void)r; }\n");
    }
    fprintf(f, "    (void)jp10_line_5;\n}\n");
    fclose(f);
    snprintf(cmd, sizeof cmd, "LC_ALL=C gcc -fsyntax-only -fmax-errors=0 -fno-diagnostics-show-caret "
             "-fdiagnostics-plain-output %s '%s' 2> '%s/results.err'", cflags, path, dir);
    run(cmd);
    snprintf(path, sizeof path, "%s/results.err", dir);
    errs = read_whole(path);
    for (line = errs; line != NULL && *line; line = next) {
        char *c, text[1000];
        int ln;

        next = strchr(line, '\n');
        if (next != NULL)
            *next++ = '\0';
        c = strstr(line, "/results.c:");
        if (c == NULL || strstr(line, ": error: ") == NULL)
            continue;
        ln = atoi(c + 11) - 6;
        if (ln < 0 || ln >= nfuncs)
            continue;
        if (strstr(line, "void value not ignored") != NULL
            || strstr(line, "invalid use of void expression") != NULL)
            rettype[ln] = -2;
        else if (strstr(line, "from type ") != NULL
                 && quoted(strstr(line, "from type "), text, sizeof text))
            rettype[ln] = ctype_of(text);
    }
    free(errs);

    /* what each C type is: its class, size and sign, and for a pointer
       whether it points to a function */
    {
        char **lines = xmalloc(sizeof(char *) * (size_t)(4 * nctypes + 1));
        int *dropped = calloc((size_t)(4 * nctypes + 1), sizeof(int));
        char buf[3000], *out;
        int n = 0;

        for (i = 0; i < nctypes; i++) {
            const char *t = ctypes[i].ctext;

            snprintf(buf, sizeof buf, "{ __typeof__(%s) *p = 0; printf(\"k %d %%d %%d\\n\", "
                     "__builtin_classify_type(*p), (int)sizeof(*p)); }", t, i);
            lines[n++] = xstrdup(buf);
            snprintf(buf, sizeof buf, "printf(\"s %d %%d\\n\", (int)((__typeof__(%s))-1 < "
                     "(__typeof__(%s))0));", i, t, t);
            lines[n++] = xstrdup(buf);
            /* a pointer to a function?  (_Generic works on every gcc;
               __builtin_classify_type takes no type before gcc 14) */
            snprintf(buf, sizeof buf, "printf(\"f %d %%d\\n\", _Generic(*(__typeof__(%s))0, "
                     "__typeof__(*(__typeof__(%s))0) *: 1, default: 0));", i, t, t);
            lines[n++] = xstrdup(buf);
            /* what it points to (void, and a struct C does not show, do not compile) */
            snprintf(buf, sizeof buf, "{ __typeof__(*(__typeof__(%s))0) *p = 0; printf(\"t %d %%d "
                     "%%d\\n\", __builtin_classify_type(*p), (int)sizeof(*p)); }", t, i);
            lines[n++] = xstrdup(buf);
        }
        out = run_probes(lines, n, dropped);
        for (line = out; line != NULL && *line; line = next) {
            char kind;
            int id, a, b = 0;

            next = strchr(line, '\n');
            if (next != NULL)
                *next++ = '\0';
            if (sscanf(line, "%c %d %d %d", &kind, &id, &a, &b) < 3 || id < 0 || id >= nctypes)
                continue;
            if (kind == 'k') {
                ctypes[id].known = 1;
                ctypes[id].cls = a;
                ctypes[id].size = b;
            } else if (kind == 's') {
                ctypes[id].sgn = a;
            } else if (kind == 'f') {
                ctypes[id].pointee_fn = a;
                ctypes[id].pointee_known = 1;
            } else if (kind == 't') {
                ctypes[id].target_known = 1;
                ctypes[id].target_cls = a;
                ctypes[id].target_size = b;
            }
        }
        free(out);
        free(dropped);
        free(lines);
    }
}

/* Does JP10 type J fit C type C?  NULL, or why not. */
static const char *fits(const char *j, const CType *c)
{
    static char why[200];
    int bits;

    if (!c->known)
        return "the compiler could not say what the C type is";
    if (strncmp(j, "reads ", 6) == 0)
        j += 6;
    if (j[0] == '*') {
        if (c->cls != 5)
            return "JP10 has a pointer, C does not";
        if (c->pointee_fn && j[1] != '*')       /* a function given back is *u8 */
            return NULL;
        if (!c->target_known)
            return j[1] == '*' ? "JP10 has a pointer to a pointer, C does not" : NULL;
        if ((j[1] == '*') != (c->target_cls == 5))
            return j[1] == '*' ? "JP10 has a pointer to a pointer, C does not"
                               : "C has a pointer to a pointer, JP10 does not";
        if (j[1] == '*' || strcmp(j, "*u8") == 0)       /* *u8: any bytes */
            return NULL;
        if (j[1] == 'f' ? c->target_cls != 8 || c->target_size * 8 != atoi(j + 2)
            : (j[1] == 'i' || j[1] == 'u') && isdigit((unsigned char)j[2])
                ? c->target_cls < 1 || c->target_cls > 4 || c->target_size * 8 != atoi(j + 2)
                : c->target_cls != 12 && c->target_cls != 13) {
            snprintf(why, sizeof why, "JP10 has %.80s, C points to a class %d of %d bytes", j,
                     c->target_cls, c->target_size);
            return why;
        }
        return NULL;
    }
    if (strcmp(j, "callback") == 0) {
        if (c->cls == 5 && !c->pointee_known)
            return "the compiler could not say whether C's pointer points to a function";
        if (c->cls != 5 || !c->pointee_fn)
            return "JP10 has a callback, C has no function pointer";
        return NULL;
    }
    if (j[0] == 'f') {
        bits = atoi(j + 1);
        if (c->cls != 8 || c->size * 8 != bits) {
            snprintf(why, sizeof why, "JP10 has %s, C has a %s of %d bytes", j,
                     c->cls == 8 ? "decimal" : "non-decimal", c->size);
            return why;
        }
        return NULL;
    }
    if (j[0] == 'i' || j[0] == 'u') {
        bits = atoi(j + 1);
        if (c->cls != 1 && c->cls != 2 && c->cls != 3 && c->cls != 4) {
            snprintf(why, sizeof why, "JP10 has %s, C has no whole number (class %d)", j, c->cls);
            return why;
        }
        if (c->size * 8 != bits) {
            snprintf(why, sizeof why, "JP10 has %s, C's is %d bits", j, c->size * 8);
            return why;
        }
        if ((j[0] == 'i') != (c->sgn == 1)) {
            snprintf(why, sizeof why, "JP10 has %s, C's is %s", j,
                     c->sgn == 1 ? "signed" : "unsigned");
            return why;
        }
        return NULL;
    }
    return "an unknown JP10 type";
}

static void check_functions(void)
{
    int i, j;

    for (i = 0; i < nfuncs; i++) {
        Func *f = &funcs[i];
        char what[300];

        if (not_declared[i]) {
            problem("%s: C declares no such function%s%s", f->name, "", "");
            continue;
        }
        if (count_wrong[i]) {
            problem("%s: C takes a different number of arguments%s%s", f->name, "", "");
            continue;
        }
        for (j = 0; j < f->nparams; j++) {
            const char *why;

            if (argtype[i][j] < 0) {
                snprintf(what, sizeof what, "argument %d", j + 1);
                problem("%s: %s: gcc did not say its type%s", f->name, what, "");
                continue;
            }
            why = fits(f->ptype[j], &ctypes[argtype[i][j]]);
            if (why != NULL) {
                snprintf(what, sizeof what, "argument %d (C: %s)", j + 1,
                         ctypes[argtype[i][j]].ctext);
                problem("%s: %s: %s", f->name, what, why);
            }
        }
        if (rettype[i] == -1) {
            problem("%s: gcc did not say the result's type%s%s", f->name, "", "");
        } else if (rettype[i] == -2) {
            if (f->ret != NULL)
                problem("%s: JP10 has a result, C has none%s%s", f->name, "", "");
        } else if (f->ret == NULL) {
            problem("%s: C has a result, JP10 has none (C: %s)%s", f->name,
                    ctypes[rettype[i]].ctext, "");
        } else {
            const char *why = fits(f->ret, &ctypes[rettype[i]]);

            if (why != NULL) {
                snprintf(what, sizeof what, "the result (C: %s)", ctypes[rettype[i]].ctext);
                problem("%s: %s: %s", f->name, what, why);
            }
        }
    }
}

/* ---- structs and constants ----------------------------------------------- */

static int nfields_checked;

static void check_structs_and_consts(void)
{
    char **lines;
    int *dropped, n = 0, i, j, k;
    char buf[3000], *out, *line, *next;
    /* per struct and field: did a probe run, and was it right */
    static int seen_size[4000], seen_field[4000][300], seen_union[4000];
    static int seen_const[20000], seen_text[20000];

    lines = xmalloc(sizeof(char *) * (size_t)(nstructs * 3 * 303 + nconsts * 4 + ntexts + 10));
    for (i = 0; i < nstructs; i++) {
        Struct *s = &structs[i];

        if (!layout(s)) {
            problem("struct %s: its JP10 layout could not be worked out%s%s", s->name, "", "");
            continue;
        }
        /* the typedef's name, or the tag: one of these compiles */
        for (k = 0; k < 3; k++) {
            const char *ct = k == 0 ? "" : k == 1 ? "struct " : "union ";

            if (s->nfields == 1 && strcmp(s->fname[0], "bytes") == 0) {
                snprintf(buf, sizeof buf, "printf(\"S %d -2 %%d %%d\\n\", "
                         "__builtin_classify_type(*(%s%s *)0), (int)_Alignof(%s%s));", i, ct,
                         s->name, ct, s->name);
                lines[n++] = xstrdup(buf);
            }

            snprintf(buf, sizeof buf, "printf(\"S %d -1 %%d %%d\\n\", (int)sizeof(%s%s), 0);",
                     i, ct, s->name);
            lines[n++] = xstrdup(buf);
            for (j = 0; j < s->nfields; j++) {
                char cname[300];
                size_t len;

                if (strncmp(s->fname[j], "_pad", 4) == 0)
                    continue;
                /* name_ is C's name, a JP10 word: both are tried */
                snprintf(cname, sizeof cname, "%s", s->fname[j]);
                len = strlen(cname);
                snprintf(buf, sizeof buf, "printf(\"S %d %d %%d %%d\\n\", (int)offsetof(%s%s, %s), "
                         "(int)sizeof(((%s%s *)0)->%s));", i, j, ct, s->name, cname, ct, s->name,
                         cname);
                lines[n++] = xstrdup(buf);
                if (len > 1 && cname[len - 1] == '_') {
                    cname[len - 1] = '\0';
                    snprintf(buf, sizeof buf, "printf(\"S %d %d %%d %%d\\n\", (int)offsetof(%s%s, "
                             "%s), (int)sizeof(((%s%s *)0)->%s));", i, j, ct, s->name, cname, ct,
                             s->name, cname);
                    lines[n++] = xstrdup(buf);
                }
            }
        }
    }
    for (i = 0; i < nconsts; i++) {
        if (strncmp(consts[i].name, "SIZEOF_", 7) == 0) {
            const char *t = consts[i].name + 7;

            for (k = 0; k < 3; k++) {
                snprintf(buf, sizeof buf, "printf(\"C %d %%lld\\n\", (long long)sizeof(%s%s));", i,
                         k == 0 ? "" : k == 1 ? "struct " : "union ", t);
                lines[n++] = xstrdup(buf);
            }
        }
        {       /* also a header's own SIZEOF_ macro, which is no type's size */
            snprintf(buf, sizeof buf, "printf(\"C %d %%lld\\n\", (long long)(%s));", i,
                     consts[i].name);
            lines[n++] = xstrdup(buf);
        }
    }
    for (i = 0; i < ntexts; i++) {      /* as an array's start: only a string written out */
        char *probe = xmalloc((size_t)texts[i].len * 4 + 3 * strlen(texts[i].name) + 200);
        int at = sprintf(probe, "static const char t_[] = %s; printf(\"T %d %%d %%d\\n\", "
                         "(int)sizeof t_ - 1, memcmp(t_, \"", texts[i].name, i);

        for (j = 0; j < texts[i].len; j++)
            at += sprintf(probe + at, "\\%03o", texts[i].bytes[j]);
        sprintf(probe + at, "\", sizeof t_) == 0);");
        lines[n++] = probe;
    }
    dropped = calloc((size_t)n + 1, sizeof(int));
    out = run_probes(lines, n, dropped);
    if (out == NULL) {
        problem("the C file of structs and constants did not compile or run%s%s%s", "", "", "");
        return;
    }
    for (line = out; line != NULL && *line; line = next) {
        char kind;
        int si, fi;
        long long a, b;

        next = strchr(line, '\n');
        if (next != NULL)
            *next++ = '\0';
        if (line[0] == 'T' && sscanf(line, "%c %d %lld %lld", &kind, &si, &a, &b) == 4
            && si >= 0 && si < ntexts) {
            char what[200];

            seen_text[si] = 1;
            if (a != texts[si].len || !b) {
                snprintf(what, sizeof what, "C's has %lld bytes, JP10's %d%s", a, texts[si].len,
                         a == texts[si].len ? ", not the same ones" : "");
                problem("text %s: %s%s", texts[si].name, what, "");
            }
        } else if (line[0] == 'S' && sscanf(line, "%c %d %d %lld %lld", &kind, &si, &fi, &a, &b) == 5
            && si >= 0 && si < nstructs) {
            Struct *s = &structs[si];
            char what[400];

            if (fi == -2) {
                if (a == 13)
                    seen_union[si] = 1;
                if (a == 13 && b != s->align) {
                    snprintf(what, sizeof what, "C's alignment is %lld, JP10's %d", b, s->align);
                    problem("union %s: %s%s", s->name, what, "");
                }
            } else if (fi < 0) {
                seen_size[si] = 1;
                if (a != s->size) {
                    snprintf(what, sizeof what, "C's size is %lld, JP10's %d", a, s->size);
                    problem("struct %s: %s%s", s->name, what, "");
                }
            } else if (fi < s->nfields && !seen_field[si][fi]) {
                seen_field[si][fi] = 1;
                nfields_checked++;
                if (a != s->foff[fi] || b != s->fsize[fi]) {
                    snprintf(what, sizeof what, "C has it at %lld, %lld bytes; JP10 at %d, %d bytes",
                             a, b, s->foff[fi], s->fsize[fi]);
                    problem("struct %s: field %s: %s", s->name, s->fname[fi], what);
                }
            }
        } else if (line[0] == 'C' && sscanf(line, "%c %d %lld", &kind, &si, &a) == 3 && si >= 0
                   && si < nconsts && !seen_const[si]) {
            char what[200];

            seen_const[si] = 1;
            if (a != consts[si].value) {
                snprintf(what, sizeof what, "C's value is %lld, JP10's %lld", a, consts[si].value);
                problem("const %s: %s%s", consts[si].name, what, "");
            }
        }
    }
    for (i = 0; i < nstructs; i++) {
        if (!seen_size[i] && structs[i].done > 0)
            problem("struct %s: C has no struct of that name%s%s", structs[i].name, "", "");
        for (j = 0; j < structs[i].nfields; j++)
            if (structs[i].done > 0 && seen_size[i] && !seen_field[i][j] && !seen_union[i]
                && strncmp(structs[i].fname[j], "_pad", 4) != 0)
                problem("struct %s: C has no field %s%s", structs[i].name, structs[i].fname[j], "");
    }
    for (i = 0; i < nconsts; i++)
        if (!seen_const[i])
            problem("const %s: C has no such constant%s%s", consts[i].name, "", "");
    for (i = 0; i < ntexts; i++)
        if (!seen_text[i])
            problem("text %s: C has no such text%s%s", texts[i].name, "", "");
    free(out);
}

int main(int argc, char **argv)
{
    if (argc != 4 && argc != 5) {
        fprintf(stderr, "usage: hdrcheck FILE.j10 HEADER DIR [CFLAGS]\n");
        return 2;
    }
    header = argv[2];
    dir = argv[3];
    cflags = argc == 5 ? argv[4] : "";
    read_file(argv[1]);
    find_function_types();
    check_functions();
    check_structs_and_consts();
    printf("%d functions, %d structs with %d fields, %d constants, %d texts: %d differences\n",
           nfuncs, nstructs, nfields_checked, nconsts, ntexts, problems);
    return problems > 0;
}

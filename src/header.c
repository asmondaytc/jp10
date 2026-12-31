/*
 * header.c - jp10 header NAME HEADER [PKG] (stage 8, chapter 9).
 *
 * Writes a description file for a C library to standard output: the
 * library line, a link line, a public const for each #define whose value
 * is a whole number, a public struct for each struct whose fields all
 * have JP10 types (an opaque one for the others) and for each union (its
 * size and alignment, no fields), and a public c line for each function.  At the end it lists what it could not turn into lines,
 * with the reason, for a person to write by hand.
 *
 * Only what belongs to the library itself comes out: what HEADER itself
 * declares, or a file under HEADER's folder or under one of PKG's
 * include folders, as long as that folder is not one the C compiler
 * searches on its own (such as /usr/include).
 *
 * Nothing is guessed.  The C compiler is asked:
 *
 *   gcc -M            where HEADER is, and the system's include folders
 *                     come from gcc -v
 *   gcc -aux-info     every function declared, with its file and line
 *   gcc -E -dD        every #define, with its file, and every struct
 *   small programs    the class, size and sign of each type, each struct
 *                     field's place (offsetof), and the value of each
 *                     #define that is not a plain number, compiled and run;
 *                     a probe that does not compile names a type whose
 *                     contents C does not show (an opaque struct)
 *
 * The parameter names come from the header's own text at the line
 * aux-info gives; if they cannot be found there, they are a1, a2 ...
 *
 * Like the rest of jp10, this is standard C.  It runs gcc and pkg-config
 * through sh (run_tool), as main.c runs as and ld.
 */
#include <ctype.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "jp10.h"

/* ------------------------------------------------------------------ */
/* Small helpers                                                      */
/* ------------------------------------------------------------------ */

static const char *tmpdir;       /* own_folder */

static char *read_whole(const char *path)
{
    FILE *f = fopen(path, "rb");
    char *text;
    long n;

    if (f == NULL)
        return NULL;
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

static void write_whole(const char *path, const char *text)
{
    FILE *f = fopen(path, "w");

    if (f == NULL || fputs(text, f) < 0 || fclose(f) != 0)
        error_plain("cannot write %s\nCheck that there is room in %s.", path, tmpdir);
}

/*
 * The version of a C library as installed here, such as "zlib 1.3.1":
 * pkg-config's, for a library with a pkg-config name, or the C library's
 * own ("glibc 2.41", from getconf) for a header that has none.  NULL if
 * neither says.  SCRATCH is a file it may write and removes; COMMAND is for run_tool.
 */
char *jp10_library_version(const char *command, const char *pkg, const char *scratch)
{
    char cmd[1200], line[200], *out;
    FILE *f;
    size_t n;

    if (pkg != NULL)
        snprintf(cmd, sizeof cmd, "exec pkg-config --modversion '%s' > '%s' 2> /dev/null", pkg,
                 scratch);
    else
        snprintf(cmd, sizeof cmd, "exec getconf GNU_LIBC_VERSION > '%s' 2> /dev/null", scratch);
    if (run_tool(command, pkg != NULL ? "pkg-config" : "getconf", cmd) != 0) {
        remove(scratch);
        return NULL;
    }
    f = fopen(scratch, "r");
    if (f == NULL || fgets(line, sizeof line, f) == NULL) {
        if (f != NULL)
            fclose(f);
        remove(scratch);
        return NULL;
    }
    fclose(f);
    remove(scratch);
    n = strlen(line);
    while (n > 0 && (line[n - 1] == '\n' || line[n - 1] == ' '))
        line[--n] = '\0';
    if (n == 0)
        return NULL;
    out = xmalloc(strlen(line) + (pkg != NULL ? strlen(pkg) : 0) + 2);
    if (pkg != NULL)
        sprintf(out, "%s %s", pkg, line);
    else
        strcpy(out, line);
    return out;
}

/* A file in the work folder. */
static const char *in_tmp(const char *name)
{
    static char buf[4][700];
    static int which;
    char *b = buf[which++ % 4];

    snprintf(b, 700, "%s/%s", tmpdir, name);
    return b;
}

/* A growing text. */
typedef struct {
    char *s;
    size_t n, room;
} Text;

static void put(Text *t, const char *fmt, ...)
{
    va_list ap;
    int need;

    if (t->s == NULL) {
        t->room = 1024;
        t->s = xmalloc(t->room);
        t->s[0] = '\0';
        t->n = 0;
    }
    for (;;) {
        va_start(ap, fmt);
        need = vsnprintf(t->s + t->n, t->room - t->n, fmt, ap);
        va_end(ap);
        if (need >= 0 && (size_t)need < t->room - t->n) {
            t->n += (size_t)need;
            return;
        }
        t->room = t->room * 2 + (size_t)need;
        t->s = xrealloc(t->s, t->room);
    }
}

/* A list of strings. */
typedef struct {
    char **s;
    int n;
} List;

static void add_to(List *l, const char *s)
{
    l->s = grow_one(l->s, (size_t)l->n, sizeof *l->s);
    l->s[l->n++] = xstrdup(s);
}

static int in(const List *l, const char *s)
{
    int i;

    for (i = 0; i < l->n; i++)
        if (strcmp(l->s[i], s) == 0)
            return 1;
    return 0;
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

static int is_ident_start(int c) { return isalpha(c) || c == '_'; }
static int is_ident(int c) { return isalnum(c) || c == '_'; }

/* ------------------------------------------------------------------ */
/* Which files belong to the library                                  */
/* ------------------------------------------------------------------ */

static char cflags[4096];       /* from pkg-config --cflags, or empty */
static List own_dirs;           /* HEADER's folder and PKG's include folders */
static List system_dirs;        /* the folders gcc searches on its own */
static char header_path[1024];  /* HEADER, found */
static List own_files;          /* for a HEADER in a system folder: the bits/ files it includes */
static const char *header_arg;  /* HEADER, as given: the probes include it */

static int under(const char *path, const char *dir)
{
    size_t n = strlen(dir);

    while (n > 1 && dir[n - 1] == '/')
        n--;
    return strncmp(path, dir, n) == 0 && path[n] == '/';
}

static int belongs(const char *path)
{
    int i, j;

    if (strcmp(path, header_path) == 0 || in(&own_files, path))
        return 1;
    for (i = 0; i < own_dirs.n; i++) {
        int is_system = 0;

        for (j = 0; j < system_dirs.n; j++) {
            const char *a = own_dirs.s[i], *b = system_dirs.s[j];
            size_t na = strlen(a), nb = strlen(b);

            while (na > 1 && a[na - 1] == '/')
                na--;
            while (nb > 1 && b[nb - 1] == '/')
                nb--;
            if (na == nb && strncmp(a, b, na) == 0)
                is_system = 1;
        }
        if (!is_system && under(path, own_dirs.s[i]))
            return 1;
    }
    return 0;
}

/* The folders gcc searches on its own, from gcc -v. */
static void find_system_dirs(void)
{
    char cmd[1200], *text, *line, *next;
    int on = 0;

    snprintf(cmd, sizeof cmd, "exec gcc -xc -E -v /dev/null > /dev/null 2> '%s'", in_tmp("v.txt"));
    if (run_tool("jp10 header", "gcc", cmd) != 0)
        error_plain("gcc did not run\njp10 header asks gcc about the header.  Check that gcc "
                    "is installed.");
    text = read_whole(in_tmp("v.txt"));
    for (line = text; line != NULL && *line; line = next) {
        next = strchr(line, '\n');
        if (next != NULL)
            *next++ = '\0';
        if (strstr(line, "search starts here") != NULL) {
            on = 1;
            continue;
        }
        if (strstr(line, "End of search list") != NULL)
            break;
        if (on && line[0] == ' ')
            add_to(&system_dirs, trim(line));
    }
}

/*
 * A header in a system folder, such as math.h, declares much of itself
 * in glibc's bits/ files: math.h's functions are in bits/mathcalls.h.
 * Those belong too: every file in a bits/ folder that HEADER includes,
 * itself or through such files, but not through another header such as
 * stdlib.h.  gcc -H gives the tree: one dot for each level.
 */
static void find_own_bits(void)
{
    char cmd[6000], *text, *line, *next;
    char *stack[64];
    int keep[64], i, in_system = 0;

    for (i = 0; i < system_dirs.n; i++)
        if (under(header_path, system_dirs.s[i]))
            in_system = 1;
    if (!in_system)
        return;
    snprintf(cmd, sizeof cmd, "exec gcc -w %s -H -fsyntax-only '%s' 2> '%s'", cflags, in_tmp("h.c"),
             in_tmp("tree.txt"));
    if (run_tool("jp10 header", "gcc", cmd) != 0)
        return;
    text = read_whole(in_tmp("tree.txt"));
    for (line = text; line != NULL && *line; line = next) {
        int depth = 0;
        const char *path;

        next = strchr(line, '\n');
        if (next != NULL)
            *next++ = '\0';
        while (line[depth] == '.')
            depth++;
        if (depth == 0 || depth >= 64 || line[depth] != ' ')
            continue;
        path = line + depth + 1;
        stack[depth] = (char *)path;
        if (depth == 1)
            keep[depth] = strcmp(path, header_path) == 0;
        else
            keep[depth] = keep[depth - 1] && strstr(path, "/bits/") != NULL;
        if (depth > 1 && keep[depth] && !in(&own_files, path))
            add_to(&own_files, path);
    }
    (void)stack;
}

/* A name the C implementation keeps for itself: __x, or _X. */
static int implementation_name(const char *name)
{
    return name[0] == '_' && (name[1] == '_' || isupper((unsigned char)name[1]));
}

/* ------------------------------------------------------------------ */
/* Types: asked of the compiler                                       */
/* ------------------------------------------------------------------ */

/* GCC's __builtin_classify_type */
enum { K_INT = 1, K_CHAR = 2, K_ENUM = 3, K_BOOL = 4, K_POINTER = 5, K_REAL = 8,
       K_COMPLEX = 9, K_FUNCTION = 10, K_RECORD = 12, K_UNION = 13, K_ARRAY = 14 };

/* What the probes found about one type, named as C writes it. */
typedef struct {
    char *name;
    int asked;          /* the first round has been run */
    int complete;       /* it compiled: the type is complete */
    int cls, size, sgn;
    int pointee;        /* a pointer: K_FUNCTION if it points to a function, -1 if
                           to anything else, 0 if the compiler could not say */
} Probe;

static Probe *probes;
static int nprobes;

static Probe *probe_of(const char *name)
{
    int i;

    for (i = 0; i < nprobes; i++)
        if (strcmp(probes[i].name, name) == 0)
            return &probes[i];
    probes = grow_one(probes, (size_t)nprobes, sizeof *probes);
    memset(&probes[nprobes], 0, sizeof probes[nprobes]);
    probes[nprobes].name = xstrdup(name);
    return &probes[nprobes++];
}

/*
 * Compile and run a program of probes, one per line after the first
 * lines.  A probe whose line does not compile is dropped, and the rest
 * compiled again.  RESULTS gets one line of output per probe that ran.
 */
static char *run_probes(const char *head, List *lines, int *dropped)
{
    char cmd[6000];
    int round, i;

    memset(dropped, 0, sizeof(int) * (size_t)lines->n);
    for (round = 0; round < 50; round++) {
        Text src = { 0 };
        char *errs, *at;
        int first_line, any = 0;

        put(&src, "%s", head);
        put(&src, "int main(void)\n{\n");
        first_line = 1;
        for (at = src.s; *at; at++)
            if (*at == '\n')
                first_line++;
        for (i = 0; i < lines->n; i++)
            put(&src, "%s\n", dropped[i] ? "" : lines->s[i]);
        put(&src, "return 0;\n}\n");
        write_whole(in_tmp("probe.c"), src.s);
        free(src.s);
        snprintf(cmd, sizeof cmd, "exec gcc -w %s -o '%s' '%s' 2> '%s'", cflags, in_tmp("probe"),
                 in_tmp("probe.c"), in_tmp("probe.err"));
        if (run_tool("jp10 header", "gcc", cmd) == 0) {
            snprintf(cmd, sizeof cmd, "exec '%s' > '%s'", in_tmp("probe"), in_tmp("probe.out"));
            if (run_tool("jp10 header", "its probe", cmd) != 0) {
                keep_own_folder();
                error_plain("a probe of the header did not run\nThis is a bug in jp10 header.  "
                            "The files are in %s.", tmpdir);
            }
            return read_whole(in_tmp("probe.out"));
        }
        /* drop each probe an error names */
        errs = read_whole(in_tmp("probe.err"));
        for (at = errs; at != NULL && (at = strstr(at, "probe.c:")) != NULL; at++) {
            int line = atoi(at + 8);

            if (line >= first_line && line < first_line + lines->n && !dropped[line - first_line]) {
                dropped[line - first_line] = 1;
                any = 1;
            }
        }
        if (!any) {
            keep_own_folder();
            error_plain("the probes of the header do not compile\n%s\nCheck HEADER and PKG.  The "
                        "files are in %s.", errs == NULL ? "" : errs, tmpdir);
        }
        free(errs);
    }
    keep_own_folder();
    error_plain("the probes of the header do not compile\nThe files are in %s.", tmpdir);
    return NULL;
}

/* Every probe not yet asked: class, size and sign; and for a pointer,
 * the class of its target. */
static void ask_probes(void)
{
    char head[1200];
    List lines = { 0 };
    int *dropped, *which, i, n = 0;
    char *out, *line;

    snprintf(head, sizeof head, "#include <%s>\n#include <stdio.h>\n#include <stddef.h>\n",
             header_arg);
    which = xmalloc(sizeof(int) * (size_t)(nprobes + 1));

    /* round 1: class and size */
    for (i = 0; i < nprobes; i++) {
        char buf[2048];

        if (probes[i].asked)
            continue;
        snprintf(buf, sizeof buf, "{ __typeof__(%s) *p = 0; printf(\"%d %%d %%d\\n\", "
                 "__builtin_classify_type(*p), (int)sizeof(*p)); }", probes[i].name, i);
        add_to(&lines, buf);
        which[n++] = i;
    }
    if (n == 0) {
        free(which);
        return;
    }
    dropped = xmalloc(sizeof(int) * (size_t)n);
    out = run_probes(head, &lines, dropped);
    for (line = out; line != NULL && *line; ) {
        int id, cls, size;

        if (sscanf(line, "%d %d %d", &id, &cls, &size) == 3 && id >= 0 && id < nprobes) {
            probes[id].complete = 1;
            probes[id].cls = cls;
            probes[id].size = size;
        }
        line = strchr(line, '\n');
        if (line != NULL)
            line++;
    }
    for (i = 0; i < n; i++)
        probes[which[i]].asked = 1;
    free(out);
    free(dropped);

    /* round 2: the sign of whole numbers, and whether they are C's char (its
     * class is that of any whole number, so gchar and the like are asked by
     * type), and what pointers point to */
    lines.n = 0;
    n = 0;
    for (i = 0; i < nprobes; i++) {
        char buf[2048];
        int c = probes[i].cls;

        if (!probes[i].complete || probes[i].sgn != 0 || probes[i].pointee != 0)
            continue;
        if (c == K_INT || c == K_CHAR || c == K_ENUM || c == K_BOOL)
            snprintf(buf, sizeof buf, "printf(\"%d %%c %%d\\n\", _Generic((__typeof__(%s))0, "
                     "char: 'c', default: 's'), (int)((__typeof__(%s))-1 < (__typeof__(%s))0));",
                     i, probes[i].name, probes[i].name, probes[i].name);
        else if (c == K_POINTER)
            /* Does it point to a function?  A function designator becomes a
             * pointer to itself in _Generic's first operand; anything else
             * stays what it is.  (__builtin_classify_type takes no type
             * before gcc 14, so it is not asked.) */
            snprintf(buf, sizeof buf, "printf(\"%d p %%d\\n\", _Generic(*(__typeof__(%s))0, "
                     "__typeof__(*(__typeof__(%s))0) *: 1, default: 0));", i, probes[i].name,
                     probes[i].name);
        else
            continue;
        add_to(&lines, buf);
        which[n++] = i;
    }
    if (n > 0) {
        dropped = xmalloc(sizeof(int) * (size_t)n);
        out = run_probes(head, &lines, dropped);
        for (line = out; line != NULL && *line; ) {
            int id, v;
            char what;

            if (sscanf(line, "%d %c %d", &id, &what, &v) == 3 && id >= 0 && id < nprobes) {
                if (what == 'c')
                    probes[id].cls = K_CHAR;
                if (what == 's' || what == 'c')
                    probes[id].sgn = v ? 1 : 2;     /* 1 signed, 2 unsigned */
                else
                    probes[id].pointee = v ? K_FUNCTION : -1;
            }
            line = strchr(line, '\n');
            if (line != NULL)
                line++;
        }
        free(out);
        free(dropped);
    }
    free(which);
}

/* ------------------------------------------------------------------ */
/* From a C type to a JP10 type                                       */
/* ------------------------------------------------------------------ */

static List structs_named;      /* structs a type points to, to write out */

/*
 * What the preprocessed text says about names, from typedefs and struct
 * definitions at file level:
 *   typedef struct TAG NAME;   struct TAG is written NAME
 *   typedef X *NAME;           NAME is "X *", so a pointer to X
 * and the file each was declared in.
 */
static List alias_tag, alias_name;
static List ptr_name, ptr_text;
static List decl_name, decl_file;

static const char *lookup(const List *keys, const List *values, const char *key)
{
    int i;

    for (i = 0; i < keys->n; i++)
        if (strcmp(keys->s[i], key) == 0)
            return values->s[i];
    return NULL;
}

/* A struct a program may name: declared in the library's own files, or
 * declared nowhere that can be seen (only pointers to it). */
static int own_struct(const char *name)
{
    const char *file = lookup(&decl_name, &decl_file, name);

    return file == NULL || belongs(file);
}

/* Remove a word from a type's text: const, volatile, restrict ... */
static void drop_word(char *s, const char *word)
{
    size_t n = strlen(word);
    char *at = s;

    while ((at = strstr(at, word)) != NULL) {
        int before = at == s || !is_ident((unsigned char)at[-1]);
        int after = !is_ident((unsigned char)at[n]);

        if (before && after)
            memmove(at, at + n, strlen(at + n) + 1);
        else
            at += n;
    }
}

/*
 * The JP10 type of a C type as aux-info or a header writes it, such as
 * "const char *", "Uint32", "struct SDL_Window *" or "void (*)(void *)".
 * NULL if there is none, with the reason in *why.  A struct a pointer
 * points to is added to structs_named.  ASK: probe what is not known yet
 * (the first pass only collects names).
 */
static const char *jp_type(const char *ctext, const char **why, int ask)
{
    static char out[8][600];
    static int which;
    char *o = out[which++ % 8];
    char base[512];
    int stars = 0, is_const = 0, i;
    size_t n;
    Probe *pr;

    *why = NULL;
    if (strlen(ctext) >= sizeof base) {
        *why = "a type too long to read";
        return NULL;
    }
    if (strstr(ctext, "va_list") != NULL) {
        *why = "it takes a va_list";
        return NULL;
    }
    if (strchr(ctext, '(') != NULL) {
        /* a function pointer: one star inside the parentheses */
        const char *p = strchr(ctext, '(');

        if (p[1] == '*' && p[2] == ')')
            return "callback";
        *why = "a pointer to a function pointer";
        return NULL;
    }
    if (strchr(ctext, '[') != NULL) {
        *why = "an array";
        return NULL;
    }
    strcpy(base, ctext);
    /* const before the first star means the target is only read */
    {
        char *star = strchr(base, '*');
        char *c = strstr(base, "const");

        if (star != NULL && c != NULL && c < star)
            is_const = 1;
    }
    drop_word(base, "const");
    drop_word(base, "volatile");
    drop_word(base, "restrict");
    drop_word(base, "__restrict");
    drop_word(base, "__restrict__");
    drop_word(base, "__extension__");
    for (i = 0; base[i]; i++)
        if (base[i] == '*') {
            stars++;
            base[i] = ' ';
        }
    {
        char *t = trim(base);

        memmove(base, t, strlen(t) + 1);
    }
    /* "long unsigned int" and the like: one space between words */
    {
        char tight[512];
        int j = 0, space = 0;

        for (i = 0; base[i]; i++) {
            if (isspace((unsigned char)base[i])) {
                space = 1;
                continue;
            }
            if (space && j > 0)
                tight[j++] = ' ';
            space = 0;
            tight[j++] = base[i];
        }
        tight[j] = '\0';
        strcpy(base, tight);
    }
    n = strlen(base);
    if (n == 0) {
        *why = "a type with no name";
        return NULL;
    }

    if (strcmp(base, "void") == 0) {
        if (stars == 0) {
            *why = "void";
            return NULL;
        }
        snprintf(o, 600, "%s%.*s*u8", is_const && stars == 1 ? "reads " : "", stars - 1,
                 "***************");
        return o;
    }
    /* a typedef of a pointer: read as what it stands for */
    {
        const char *t = lookup(&ptr_name, &ptr_text, base);

        if (t != NULL) {
            char again[700];

            snprintf(again, sizeof again, "%s%s%.*s", is_const ? "const " : "", t, stars,
                     "***************");
            return jp_type(again, why, ask);
        }
    }
    /* a char pointer is a text: *u8 */
    if (stars > 0 && (strcmp(base, "char") == 0 || strcmp(base, "signed char") == 0
                      || strcmp(base, "unsigned char") == 0)) {
        snprintf(o, 600, "%s%.*su8", is_const && stars == 1 ? "reads " : "", stars,
                 "***************");
        return o;
    }
    if (strcmp(base, "char") == 0)
        return "i8";
    if (strncmp(base, "struct ", 7) == 0 || strncmp(base, "union ", 6) == 0) {
        int is_union = base[0] == 'u';
        const char *tag = strchr(base, ' ') + 1;
        const char *alias = lookup(&alias_tag, &alias_name, tag);   /* one set of tags in C */

        if (alias != NULL)
            tag = alias;
        if (stars > 0 && !own_struct(tag)) {
            snprintf(o, 600, "%s%.*s*u8", is_const && stars == 1 ? "reads " : "", stars - 1,
                     "***************");
            return o;
        }

        if (stars == 0) {
            *why = is_union ? "a union passed whole" : "a struct passed whole";
            return NULL;
        }
        if (!in(&structs_named, tag))
            add_to(&structs_named, tag);
        snprintf(o, 600, "%s%.*s%s", is_const && stars == 1 ? "reads " : "", stars,
                 "***************", tag);
        return o;
    }
    if (strncmp(base, "enum ", 5) == 0) {
        snprintf(o, 600, "%s%.*si32", is_const && stars == 1 ? "reads " : "", stars,
                 "***************");
        return o;
    }

    /* A plain C name or a typedef: ask the compiler. */
    pr = probe_of(base);
    if (!ask)
        return "?";
    if (!pr->complete) {
        /* contents unknown: an opaque struct, reached through pointers */
        if (stars == 0) {
            *why = "a type whose contents C does not show";
            return NULL;
        }
        if (!own_struct(base)) {
            snprintf(o, 600, "%s%.*s*u8", is_const && stars == 1 ? "reads " : "", stars - 1,
                     "***************");
            return o;
        }
        if (!in(&structs_named, base))
            add_to(&structs_named, base);
        snprintf(o, 600, "%s%.*s%s", is_const && stars == 1 ? "reads " : "", stars,
                 "***************", base);
        return o;
    }
    switch (pr->cls) {
    case K_INT:
    case K_CHAR:
    case K_ENUM:
    case K_BOOL: {
        int bits = pr->size * 8;
        char letter = pr->sgn == 1 ? 'i' : 'u';

        if (bits != 8 && bits != 16 && bits != 32 && bits != 64) {
            *why = "a whole number of 128 bits";
            return NULL;
        }
        if (pr->cls == K_BOOL || (pr->cls == K_CHAR && stars > 0))
            letter = 'u';               /* _Bool is u8; a char * is a text, *u8 */
        if (pr->cls == K_ENUM)
            letter = 'i', bits = 32;
        snprintf(o, 600, "%s%.*s%c%d", is_const && stars == 1 ? "reads " : "", stars,
                 "***************", letter, bits);
        return o;
    }
    case K_REAL:
        if (pr->size != 4 && pr->size != 8) {
            *why = "long double";
            return NULL;
        }
        snprintf(o, 600, "%s%.*sf%d", is_const && stars == 1 ? "reads " : "", stars,
                 "***************", pr->size * 8);
        return o;
    case K_POINTER:
        if (pr->pointee == 0) {
            /* never guessed: the function is listed instead */
            *why = "the compiler could not say whether a pointer type points to a function";
            return NULL;
        }
        if (pr->pointee == K_FUNCTION && stars == 0)
            return "callback";
        snprintf(o, 600, "%.*s*u8", stars, "***************");
        return o;
    case K_RECORD:
    case K_UNION:
        if (stars == 0) {
            *why = pr->cls == K_UNION ? "a union passed whole"
                                      : "a struct passed whole";
            return NULL;
        }
        if (!own_struct(base)) {
            snprintf(o, 600, "%s%.*s*u8", is_const && stars == 1 ? "reads " : "", stars - 1,
                     "***************");
            return o;
        }
        if (!in(&structs_named, base))
            add_to(&structs_named, base);
        snprintf(o, 600, "%s%.*s%s", is_const && stars == 1 ? "reads " : "", stars,
                 "***************", base);
        return o;
    case K_COMPLEX:
        *why = "a complex number";
        return NULL;
    default:
        *why = "a type JP10 has no match for";
        return NULL;
    }
}

/* ------------------------------------------------------------------ */
/* Functions: from gcc -aux-info                                      */
/* ------------------------------------------------------------------ */

typedef struct {
    char *name, *file, *ret;
    int line;
    char *params[MAX_ARGS + 1];
    int nparams, varargs;
    char *names[MAX_ARGS + 1];  /* from the header's text, or NULL */
    const char *why;            /* why it is left out, or NULL */
} Func;

static Func *funcs;
static int nfuncs;
static List inline_functions;   /* no symbol to call: listed */

/* Split "a, b (c, d), e" at the commas outside parentheses. */
static int split_commas(char *s, char **parts, int most)
{
    int depth = 0, n = 0;
    char *start = s;

    for (; ; s++) {
        if (*s == '(' || *s == '[')
            depth++;
        else if (*s == ')' || *s == ']')
            depth--;
        else if ((*s == ',' && depth == 0) || *s == '\0') {
            int end = *s == '\0';

            if (n == most)
                return -1;
            *s = '\0';
            parts[n++] = trim(start);
            if (end)
                break;
            start = s + 1;
        }
    }
    return n;
}

/*
 * One aux-info line:  / * FILE:LINE:NC * / extern RET NAME (PARAMS);
 * Definitions (an F in place of the C) are static inline functions with
 * no symbol in the library: only their names are kept, to list.
 */
static void read_aux_line(char *line)
{
    char *end, *file, *decl, *open, *close, *name_end, *name_start, *colon;
    int lineno, depth, defined;
    Func f;

    if (strncmp(line, "/* ", 3) != 0)
        return;
    end = strstr(line, " */");
    if (end == NULL)
        return;
    *end = '\0';
    file = line + 3;
    colon = strrchr(file, ':');             /* :NC */
    if (colon == NULL || colon[1] == '\0' || (colon[2] != 'C' && colon[2] != 'F'))
        return;
    defined = colon[2] == 'F';
    *colon = '\0';
    colon = strrchr(file, ':');
    if (colon == NULL)
        return;
    *colon = '\0';
    lineno = atoi(colon + 1);
    if (!belongs(file))
        return;
    decl = trim(end + 3);
    if (strncmp(decl, "static ", 7) == 0)
        defined = 1;
    if (defined && (end = strstr(decl, "/*")) != NULL)
        *end = '\0';            /* a definition's line ends with its arguments in a comment */
    if (strncmp(decl, "extern ", 7) == 0)
        decl += 7;

    memset(&f, 0, sizeof f);
    f.file = xstrdup(file);
    f.line = lineno;

    /* The parameters: the last parenthesis pair, which must end the line. */
    close = decl + strlen(decl);
    while (close > decl && (close[-1] == ';' || isspace((unsigned char)close[-1])))
        close--;
    if (close == decl || close[-1] != ')')
        return;
    close--;
    depth = 0;
    for (open = close; open > decl; open--) {
        if (*open == ')')
            depth++;
        else if (*open == '(' && --depth == 0)
            break;
    }
    name_end = open;
    while (name_end > decl && isspace((unsigned char)name_end[-1]))
        name_end--;
    name_start = name_end;
    while (name_start > decl && is_ident((unsigned char)name_start[-1]))
        name_start--;
    if (name_start == name_end)
        return;
    f.name = xstrndup(name_start, (size_t)(name_end - name_start));
    if (defined) {              /* inline: no symbol in the library */
        if (!in(&inline_functions, f.name))
            add_to(&inline_functions, f.name);
        return;
    }
    f.ret = trim(xstrndup(decl, (size_t)(name_start - decl)));
    if (strchr(f.ret, '(') != NULL || strchr(f.ret, ')') != NULL) {
        f.why = "it returns a function pointer";
        f.ret = "";
    }
    *close = '\0';
    {
        char *list = xstrdup(open + 1), *trimmed = trim(list);
        int k, np;

        if (strcmp(trimmed, "void") == 0 || trimmed[0] == '\0') {
            f.nparams = 0;
        } else {
            np = split_commas(trimmed, f.params, MAX_ARGS + 1);
            if (np < 0) {
                f.why = "it takes more than 32 arguments";
                np = 0;
            }
            for (k = 0; k < np; k++)
                f.params[k] = xstrdup(f.params[k]);
            if (np > 0 && strcmp(f.params[np - 1], "...") == 0) {
                f.varargs = 1;
                np--;
            }
            if (np > MAX_ARGS)
                f.why = "it takes more than 32 arguments";
            f.nparams = np;
        }
    }
    {
        int i;

        for (i = 0; i < nfuncs; i++)
            if (strcmp(funcs[i].name, f.name) == 0)
                return;     /* declared again: the first counts */
    }
    funcs = grow_one(funcs, (size_t)nfuncs, sizeof *funcs);
    funcs[nfuncs++] = f;
}

/*
 * The parameter names, from the header's own text: the declaration at
 * the line aux-info gave, NAME ( ... ).  Each parameter's name is its
 * last word, or for a function pointer the word after (*.
 */
static void find_names(Func *f)
{
    static char *last_path;
    static char *last_text;
    char *text, *at, *p, *list, *parts[MAX_ARGS + 2];
    int line = 1, depth, n, i;
    size_t len = strlen(f->name);

    if (last_path == NULL || strcmp(last_path, f->file) != 0) {
        free(last_text);
        last_text = read_whole(f->file);
        last_path = f->file;
    }
    text = last_text;
    if (text == NULL)
        return;
    for (at = text; *at && line < f->line; at++)
        if (*at == '\n')
            line++;
    /* NAME followed by ( on this line or the next few */
    for (p = at; *p; p++) {
        if (p - at > 4000)
            return;
        if (strncmp(p, f->name, len) == 0 && (p == text || !is_ident((unsigned char)p[-1]))
            && !is_ident((unsigned char)p[len])) {
            char *q = p + len;

            while (isspace((unsigned char)*q))
                q++;
            if (*q == '(') {
                p = q;
                break;
            }
        }
    }
    if (*p != '(')
        return;
    depth = 0;
    for (at = p; *at; at++) {
        if (*at == '(')
            depth++;
        else if (*at == ')' && --depth == 0)
            break;
    }
    if (*at != ')')
        return;
    list = xstrndup(p + 1, (size_t)(at - p - 1));
    n = split_commas(list, parts, MAX_ARGS + 2);
    if (n < 0)
        return;
    if (n > 0 && strcmp(parts[n - 1], "...") == 0)
        n--;
    if (n == 1 && strcmp(parts[0], "void") == 0)
        n = 0;
    if (n != f->nparams)
        return;
    for (i = 0; i < n; i++) {
        char *s = parts[i], *name = NULL, *w;

        if ((w = strstr(s, "(*")) != NULL) {
            w += 2;
            while (isspace((unsigned char)*w))
                w++;
            if (is_ident_start((unsigned char)*w)) {
                char *e = w;

                while (is_ident((unsigned char)*e))
                    e++;
                name = xstrndup(w, (size_t)(e - w));
            }
        } else {
            /* the last word outside brackets, if there are two or more */
            char *e = s + strlen(s), *b;
            int words = 0;

            for (b = s; *b; ) {
                if (is_ident_start((unsigned char)*b)) {
                    while (is_ident((unsigned char)*b))
                        b++;
                    words++;
                } else {
                    b++;
                }
            }
            if ((b = strchr(s, '[')) != NULL)
                e = b;
            while (e > s && !is_ident((unsigned char)e[-1]))
                e--;
            b = e;
            while (b > s && is_ident((unsigned char)b[-1]))
                b--;
            if (words >= 2 && b < e && is_ident_start((unsigned char)*b)) {
                name = xstrndup(b, (size_t)(e - b));
                /* a type word is not a name: "unsigned int", "const char" */
                if (strcmp(name, "int") == 0 || strcmp(name, "char") == 0
                    || strcmp(name, "long") == 0 || strcmp(name, "short") == 0
                    || strcmp(name, "double") == 0 || strcmp(name, "float") == 0
                    || strcmp(name, "unsigned") == 0 || strcmp(name, "signed") == 0
                    || strcmp(name, "void") == 0 || strcmp(name, "const") == 0)
                    name = NULL;
            }
        }
        f->names[i] = name;
    }
}

/* ------------------------------------------------------------------ */
/* Constants and structs: from gcc -E -dD                             */
/* ------------------------------------------------------------------ */

typedef struct {
    char *name;
    char *value;        /* as JP10 writes it, or NULL: not a whole number, or not yet known */
    char *text;         /* a #define's own text, when it is not a plain number; else NULL */
    int kind;           /* what the compiler says that text is: MAC_... */
    char *string;       /* a text's own bytes, as JP10 writes a string; else NULL */
} Const;

enum { MAC_UNKNOWN = 0,   /* it does not compile as a value: a keyword, a type, an attribute */
       MAC_WHOLE = 1, MAC_DECIMAL = 2, MAC_TEXT = 3, MAC_OTHER = 4,
       MAC_MOVES = 5,    /* a whole number, not the same on every line: __LINE__ */
       MAC_PLACE = 6,    /* a text, not the same in every file: __FILE__ */
       MAC_BYTES = 7 };  /* a text with a byte JP10 has no escape for */

static Const *consts;
static int nconsts;
static List macro_functions;    /* macros that look like functions */

/* A plain whole number as JP10 writes it, or NULL: 32, 0x20, (-1), 0755,
 * 1u, 0x10UL. */
static char *whole_number(const char *v)
{
    char buf[128], *s, *e;
    int neg = 0;
    unsigned long long x;
    char *out;

    if (strlen(v) >= sizeof buf)
        return NULL;
    strcpy(buf, v);
    s = trim(buf);
    if (*s == '(') {
        e = s + strlen(s);
        if (e[-1] != ')')
            return NULL;
        e[-1] = '\0';
        s = trim(s + 1);
    }
    if (*s == '-') {
        neg = 1;
        s = trim(s + 1);
    }
    if (!isdigit((unsigned char)*s))
        return NULL;
    x = strtoull(s, &e, 0);
    while (*e == 'u' || *e == 'U' || *e == 'l' || *e == 'L')
        e++;
    if (*trim(e) != '\0')
        return NULL;
    if (neg && x > 0x8000000000000000ULL)
        return NULL;
    out = xmalloc(40);
    if (s[0] == '0' && (s[1] == 'x' || s[1] == 'X'))
        sprintf(out, "%s0x%llX", neg ? "-" : "", x);
    else
        sprintf(out, "%s%llu", neg ? "-" : "", x);
    return out;
}

/* A name #defined again, or #undef'd: what was kept of it goes. */
static void forget_macro(const char *name)
{
    int i, k;

    for (i = 0; i < nconsts; i++)
        if (strcmp(consts[i].name, name) == 0) {
            for (k = i + 1; k < nconsts; k++)
                consts[k - 1] = consts[k];
            nconsts--;
            break;
        }
    for (i = 0; i < macro_functions.n; i++)
        if (strcmp(macro_functions.s[i], name) == 0) {
            for (k = i + 1; k < macro_functions.n; k++)
                macro_functions.s[k - 1] = macro_functions.s[k];
            macro_functions.n--;
            break;
        }
}

/* A token of the preprocessed text, and the file it came from. */
typedef struct {
    char *text;
    const char *file;
} Tok;

static Tok *toks;
static int ntoks;

static void add_tok(const char *s, size_t n, const char *file)
{
    toks = grow_one(toks, (size_t)ntoks, sizeof *toks);
    toks[ntoks].text = xstrndup(s, n);
    toks[ntoks].file = file;
    ntoks++;
}

/*
 * Read the preprocessed text: line markers say which file each part
 * comes from, #define lines (from -dD) give the constants and the macros
 * that look like functions, and the rest becomes tokens.
 */
static void read_preprocessed(const char *text)
{
    const char *p = text, *file = "";

    while (*p) {
        const char *eol = strchr(p, '\n');
        size_t n = eol != NULL ? (size_t)(eol - p) : strlen(p);
        const char *q = p, *end = p + n;

        if (p[0] == '#') {
            if (p[1] == ' ' && isdigit((unsigned char)p[2])) {
                const char *a = strchr(p, '"'), *b;

                if (a != NULL && a < end && (b = strchr(a + 1, '"')) != NULL)
                    file = xstrndup(a + 1, (size_t)(b - a - 1));
            } else if (strncmp(p, "#define ", 8) == 0 && belongs(file)) {
                const char *name = p + 8, *ne = name;
                char *nm, *v;

                while (ne < end && is_ident((unsigned char)*ne))
                    ne++;
                nm = xstrndup(name, (size_t)(ne - name));
                forget_macro(nm);
                if (ne < end && *ne == '(') {
                    add_to(&macro_functions, nm);
                } else {
                    v = whole_number(xstrndup(ne, (size_t)(end - ne)));
                    consts = grow_one(consts, (size_t)nconsts, sizeof *consts);
                    memset(&consts[nconsts], 0, sizeof *consts);
                    consts[nconsts].name = nm;
                    consts[nconsts].value = v;
                    if (v == NULL)
                        consts[nconsts].text = xstrdup(trim(xstrndup(ne, (size_t)(end - ne))));
                    nconsts++;
                }
            } else if (strncmp(p, "#undef ", 7) == 0) {
                const char *name = p + 7, *ne = name;

                while (ne < end && is_ident((unsigned char)*ne))
                    ne++;
                forget_macro(xstrndup(name, (size_t)(ne - name)));
            }
            p = end + (eol != NULL);
            continue;
        }
        while (q < end) {
            if (isspace((unsigned char)*q)) {
                q++;
            } else if (is_ident_start((unsigned char)*q)) {
                const char *s = q;

                while (q < end && is_ident((unsigned char)*q))
                    q++;
                add_tok(s, (size_t)(q - s), file);
            } else if (isdigit((unsigned char)*q)) {
                const char *s = q;

                while (q < end && (is_ident((unsigned char)*q) || *q == '.'))
                    q++;
                add_tok(s, (size_t)(q - s), file);
            } else if (*q == '"' || *q == '\'') {
                const char *s = q;
                char c = *q++;

                while (q < end && *q != c) {
                    if (*q == '\\')
                        q++;
                    q++;
                }
                q++;
                add_tok(s, (size_t)(q - s), file);
            } else {
                add_tok(q, 1, file);
                q++;
            }
        }
        p = end + (eol != NULL);
    }
}

typedef struct {
    char *name;         /* as programs write it: the typedef or the tag */
    char *ctype;        /* as C writes it: "Name" or "struct Tag" */
    char *body;         /* the members, as text */
    const char *why;    /* why it stays opaque, or NULL */
    int nfields;
    char *fname[256], *fdecl[256];
    int fprobe[256];    /* which probe line asks about it */
    int foffset[256], fsize[256], fitem[256], falign[256];
    int size, has_layout;
    int complete;       /* its contents are known */
    int is_union;       /* written as numbers of its alignment that fill its size */
    int align;          /* a union's */
    int holds_union;    /* laid out only since unions are: keeps its SIZEOF_ constant */
} Struct;

static Struct *structs;
static int nstructs;
static List unions;             /* unions the library defines, each also in structs */
static List union_ctype;        /* each one as C writes it: "union TAG" or its typedef */
static List enum_names;         /* the values of the library's enums */

static Struct *find_struct_named(const char *name)
{
    int i;

    for (i = 0; i < nstructs; i++)
        if (strcmp(structs[i].name, name) == 0)
            return &structs[i];
    return NULL;
}

static Struct *new_struct(const char *name, const char *ctype)
{
    Struct *s = find_struct_named(name);

    if (s != NULL)
        return s;
    structs = grow_one(structs, (size_t)nstructs, sizeof *structs);
    s = &structs[nstructs++];
    memset(s, 0, sizeof *s);
    s->name = xstrdup(name);
    s->ctype = xstrdup(ctype);
    return s;
}

/* The text of tokens a to b, with a space between each. */
static char *tok_text(int a, int b)
{
    Text t = { 0 };
    int i;

    put(&t, "%s", "");
    for (i = a; i < b; i++)
        put(&t, "%s%s", i > a ? " " : "", toks[i].text);
    return t.s;
}

/* The struct definitions at file level in the library's own files:
 *   struct TAG { ... };   typedef struct [TAG] { ... } NAME;   */
static void find_typedefs(void)
{
    int i, depth = 0;

    for (i = 0; i < ntoks; i++) {
        const char *t = toks[i].text;
        int k, e;

        if (strcmp(t, "{") == 0 || strcmp(t, "(") == 0)
            depth++;
        else if (strcmp(t, "}") == 0 || strcmp(t, ")") == 0)
            depth--;
        if (depth != 0)
            continue;
        /* struct TAG {: where TAG is declared */
        if ((strcmp(t, "struct") == 0 || strcmp(t, "union") == 0) && i + 2 < ntoks
            && strcmp(toks[i + 2].text, "{") == 0
            && lookup(&decl_name, &decl_file, toks[i + 1].text) == NULL) {
            add_to(&decl_name, toks[i + 1].text);
            add_to(&decl_file, toks[i].file);
        }
        if (strcmp(t, "typedef") != 0)
            continue;
        /* the typedef's end: its ; at this depth */
        for (e = i + 1, k = 0; e < ntoks; e++) {
            if (strcmp(toks[e].text, "{") == 0 || strcmp(toks[e].text, "(") == 0)
                k++;
            else if (strcmp(toks[e].text, "}") == 0 || strcmp(toks[e].text, ")") == 0)
                k--;
            else if (k == 0 && strcmp(toks[e].text, ";") == 0)
                break;
        }
        if (e >= ntoks)
            break;
        {
            const char *name = toks[e - 1].text;

            if (!is_ident_start((unsigned char)name[0]))
                continue;
            if (lookup(&decl_name, &decl_file, name) == NULL) {
                add_to(&decl_name, name);
                add_to(&decl_file, toks[i].file);
            }
            /* typedef struct TAG NAME;  typedef struct TAG { ... } NAME; */
            if ((strcmp(toks[i + 1].text, "struct") == 0 || strcmp(toks[i + 1].text, "union") == 0)
                && i + 2 < e
                && is_ident_start((unsigned char)toks[i + 2].text[0])
                && (i + 4 == e || strcmp(toks[i + 3].text, "{") == 0)
                && strcmp(toks[e - 2].text, "*") != 0) {
                if (lookup(&alias_tag, &alias_name, toks[i + 2].text) == NULL) {
                    add_to(&alias_tag, toks[i + 2].text);
                    add_to(&alias_name, name);
                }
                continue;
            }
            /* typedef [const] [struct] X * ... * NAME; */
            if (strcmp(toks[e - 2].text, "*") == 0) {
                Text t2 = { 0 };
                int j;

                put(&t2, "%s", "");
                for (j = i + 1; j < e - 1; j++) {
                    if (strcmp(toks[j].text, "(") == 0 || strcmp(toks[j].text, "{") == 0) {
                        free(t2.s);
                        t2.s = NULL;
                        break;
                    }
                    put(&t2, "%s%s", j > i + 1 ? " " : "", toks[j].text);
                }
                if (t2.s != NULL && lookup(&ptr_name, &ptr_text, name) == NULL) {
                    add_to(&ptr_name, name);
                    add_to(&ptr_text, t2.s);
                }
            }
        }
        i = e;
    }
}

static void find_structs(void)
{
    int i, depth = 0;

    for (i = 0; i < ntoks; i++) {
        const char *t = toks[i].text;
        int open, close, d, k, is_typedef;
        const char *tag = NULL;

        if (strcmp(t, "{") == 0 || strcmp(t, "(") == 0)
            depth++;
        else if (strcmp(t, "}") == 0 || strcmp(t, ")") == 0)
            depth--;
        if (depth == 0 && strcmp(t, "union") == 0 && belongs(toks[i].file)) {
            /* union TAG { ... }  or  typedef union [TAG] { ... } NAME; */
            int u = i + 1, d2, uc;
            const char *utag = NULL;

            if (u < ntoks && is_ident_start((unsigned char)toks[u].text[0]))
                utag = toks[u++].text;
            if (u < ntoks && strcmp(toks[u].text, "{") == 0) {
                for (d2 = 0, uc = u; uc < ntoks; uc++) {
                    if (strcmp(toks[uc].text, "{") == 0)
                        d2++;
                    else if (strcmp(toks[uc].text, "}") == 0 && --d2 == 0)
                        break;
                }
                if (i > 0 && strcmp(toks[i - 1].text, "typedef") == 0 && uc + 2 < ntoks
                    && is_ident_start((unsigned char)toks[uc + 1].text[0])
                    && strcmp(toks[uc + 2].text, ";") == 0) {
                    if (!in(&unions, toks[uc + 1].text)) {
                        add_to(&unions, toks[uc + 1].text);
                        add_to(&union_ctype, toks[uc + 1].text);
                        new_struct(toks[uc + 1].text, toks[uc + 1].text)->is_union = 1;
                    }
                } else if (utag != NULL) {
                    char ct[300];
                    const char *alias = lookup(&alias_tag, &alias_name, utag);

                    snprintf(ct, sizeof ct, "union %s", utag);
                    if (alias == NULL)
                        alias = utag;
                    if (!in(&unions, alias)) {
                        add_to(&unions, alias);
                        add_to(&union_ctype, ct);
                        new_struct(alias, ct)->is_union = 1;
                    }
                }
            }
        }
        /* enum [TAG] { A, B = 2, ... }: the names, for the compiler to give values */
        if (strcmp(t, "enum") == 0 && belongs(toks[i].file)) {
            int u = i + 1, d2;

            if (u < ntoks && is_ident_start((unsigned char)toks[u].text[0]))
                u++;
            if (u < ntoks && strcmp(toks[u].text, "{") == 0) {
                int expect = 1;

                for (d2 = 0; u < ntoks; u++) {
                    const char *x = toks[u].text;

                    if (strcmp(x, "{") == 0 || strcmp(x, "(") == 0) {
                        d2++;
                        continue;
                    }
                    if (strcmp(x, "}") == 0 || strcmp(x, ")") == 0) {
                        if (--d2 == 0)
                            break;
                        continue;
                    }
                    if (d2 == 1 && strcmp(x, ",") == 0) {
                        expect = 1;
                        continue;
                    }
                    if (d2 == 1 && expect && is_ident_start((unsigned char)x[0])) {
                        if (!in(&enum_names, x))
                            add_to(&enum_names, x);
                        expect = 0;
                    }
                }
            }
        }
        if (depth != 0 || strcmp(t, "struct") != 0 || !belongs(toks[i].file))
            continue;
        is_typedef = i > 0 && strcmp(toks[i - 1].text, "typedef") == 0;
        k = i + 1;
        if (k < ntoks && is_ident_start((unsigned char)toks[k].text[0])
            && strcmp(toks[k].text, "__attribute__") != 0)
            tag = toks[k++].text;
        if (k >= ntoks || strcmp(toks[k].text, "{") != 0)
            continue;
        open = k;
        for (d = 0, close = open; close < ntoks; close++) {
            if (strcmp(toks[close].text, "{") == 0)
                d++;
            else if (strcmp(toks[close].text, "}") == 0 && --d == 0)
                break;
        }
        if (close >= ntoks)
            break;
        if (is_typedef && close + 2 < ntoks && is_ident_start((unsigned char)toks[close + 1].text[0])
            && strcmp(toks[close + 2].text, ";") == 0) {
            Struct *s = new_struct(toks[close + 1].text, toks[close + 1].text);

            s->body = tok_text(open + 1, close);
        } else if (tag != NULL) {
            /* named by its typedef, if it has one */
            const char *alias = lookup(&alias_tag, &alias_name, tag);
            char ct[300];
            Struct *s;

            snprintf(ct, sizeof ct, "struct %s", tag);
            s = new_struct(alias != NULL ? alias : tag, ct);
            s->body = tok_text(open + 1, close);
        }
        i = close;      /* depth stays 0 */
    }
}

/*
 * The members of a struct: "TYPE a, *b, c[4];" ...  Each declarator
 * becomes a field, its C type written so that jp_type can read it.  A
 * member with braces (a nested struct or union), a bitfield, or a
 * function pointer that is not plain leaves the struct opaque.
 */
static void read_members(Struct *s)
{
    char *body = xstrdup(s->body), *m, *next;

    for (m = body; m != NULL && *m; m = next) {
        char *semi = strchr(m, ';'), *parts[64], *base_end, *first;
        char base[512];
        int n, k;

        if (semi == NULL)
            break;
        *semi = '\0';
        next = semi + 1;
        m = trim(m);
        if (*m == '\0')
            continue;
        if (strchr(m, '{') != NULL) {
            s->why = "it holds a struct or union written inside it";
            return;
        }
        if (strstr(m, "__attribute__") != NULL) {
            s->why = "a field has an __attribute__";
            return;
        }
        n = split_commas(m, parts, 64);
        if (n <= 0) {
            s->why = "a field could not be read";
            return;
        }
        /* the base type: the first part up to its declarator */
        first = parts[0];
        if (strchr(first, ':') != NULL) {
            s->why = "it has a bitfield";
            return;
        }
        if (strchr(first, '(') != NULL) {
            /* a function pointer: TYPE ( * name ) ( ... ) */
            char *st = strstr(first, "( *");
            char *e;

            if (n != 1 || st == NULL) {
                s->why = "a field could not be read";
                return;
            }
            st += 3;
            while (*st == ' ')
                st++;
            e = st;
            while (is_ident((unsigned char)*e))
                e++;
            if (s->nfields == 256) {
                s->why = "it has more than 256 fields";
                return;
            }
            s->fname[s->nfields] = xstrndup(st, (size_t)(e - st));
            s->fdecl[s->nfields] = xstrdup("void *");      /* a pointer, to JP10 */
            s->nfields++;
            continue;
        }
        base_end = first + strlen(first);
        if (strchr(first, '[') != NULL)
            base_end = strchr(first, '[');
        while (base_end > first && base_end[-1] == ' ')
            base_end--;
        while (base_end > first && is_ident((unsigned char)base_end[-1]))
            base_end--;
        while (base_end > first && (base_end[-1] == ' ' || base_end[-1] == '*'))
            base_end--;
        if (base_end == first) {
            s->why = "a field could not be read";
            return;
        }
        snprintf(base, sizeof base, "%.*s", (int)(base_end - first), first);
        parts[0] = base_end;
        for (k = 0; k < n; k++) {
            char *d = trim(parts[k]), *e, *nm;
            int stars = 0;
            char decl[700];

            while (*d == '*' || *d == ' ') {
                if (*d == '*')
                    stars++;
                d++;
            }
            e = d;
            while (is_ident((unsigned char)*e))
                e++;
            if (e == d) {
                s->why = "a field could not be read";
                return;
            }
            nm = xstrndup(d, (size_t)(e - d));
            while (*e == ' ')
                e++;
            if (*e == '[' && strchr(e + 1, '[') != NULL) {
                s->why = "a field is an array of arrays";
                return;
            }
            snprintf(decl, sizeof decl, "%s %.*s", base, stars, "***************");
            if (s->nfields == 256) {
                s->why = "it has more than 256 fields";
                return;
            }
            s->fname[s->nfields] = nm;
            s->fdecl[s->nfields] = xstrdup(trim(decl));
            s->fitem[s->nfields] = *e == '[';      /* an array: probed for its length */
            s->nfields++;
        }
    }
}

/* Each struct's size, and each field's offset, size and item size. */
static void probe_structs(void)
{
    char head[1200];
    List lines = { 0 };
    int *dropped, i, j, n = 0;
    char *out, *line;

    snprintf(head, sizeof head, "#include <%s>\n#include <stdio.h>\n#include <stddef.h>\n",
             header_arg);
    for (i = 0; i < nstructs; i++) {
        Struct *s = &structs[i];
        char buf[2048];

        if (s->is_union) {
            snprintf(buf, sizeof buf, "printf(\"%d -2 %%d %%d 0 0\\n\", (int)sizeof(%s), "
                     "(int)_Alignof(%s));", i, s->ctype, s->ctype);
            add_to(&lines, buf);
            n++;
            continue;
        }
        if (s->body == NULL || s->why != NULL)
            continue;
        snprintf(buf, sizeof buf, "printf(\"%d -1 %%d 0 0 0\\n\", (int)sizeof(%s));", i, s->ctype);
        add_to(&lines, buf);
        for (j = 0; j < s->nfields; j++) {
            /* the place, the size, an array's item size, and the alignment
             * of the field's type, which a packed struct does not keep */
            snprintf(buf, sizeof buf, "printf(\"%d %d %%d %%d %%d %%d\\n\", (int)offsetof(%s, %s), "
                     "(int)sizeof(((%s *)0)->%s), %s, (int)_Alignof(__typeof__(((%s *)0)->%s)));",
                     i, j, s->ctype, s->fname[j], s->ctype, s->fname[j], "0", s->ctype,
                     s->fname[j]);
            if (s->fitem[j])
                snprintf(buf, sizeof buf, "printf(\"%d %d %%d %%d %%d %%d\\n\", (int)offsetof(%s, %s), "
                         "(int)sizeof(((%s *)0)->%s), (int)sizeof(((%s *)0)->%s[0]), "
                         "(int)_Alignof(__typeof__(((%s *)0)->%s)));", i, j,
                         s->ctype, s->fname[j], s->ctype, s->fname[j], s->ctype, s->fname[j],
                         s->ctype, s->fname[j]);
            add_to(&lines, buf);
        }
        n++;
    }
    if (n == 0)
        return;
    dropped = xmalloc(sizeof(int) * (size_t)lines.n);
    out = run_probes(head, &lines, dropped);
    for (i = 0; i < nstructs; i++)
        structs[i].size = -1;
    for (line = out; line != NULL && *line; ) {
        int si, fi, a, b, c, al;

        if (sscanf(line, "%d %d %d %d %d %d", &si, &fi, &a, &b, &c, &al) == 6 && si >= 0
            && si < nstructs) {
            Struct *s = &structs[si];

            if (fi == -2) {
                s->size = a;
                s->align = b;
            } else if (fi < 0) {
                s->size = a;
            } else if (fi < s->nfields) {
                s->foffset[fi] = a;
                s->fsize[fi] = b;
                if (s->fitem[fi])
                    s->fitem[fi] = c;
                s->falign[fi] = al;
                s->fprobe[fi] = 1;
            }
        }
        line = strchr(line, '\n');
        if (line != NULL)
            line++;
    }
    for (i = 0; i < nstructs; i++) {
        Struct *s = &structs[i];

        if (s->is_union && (s->size <= 0 || s->align > 8))
            s->why = s->size <= 0 ? "its size could not be found"
                                  : "it is lined up to more than 8 bytes";
        if (s->body == NULL || s->why != NULL)
            continue;
        if (s->size < 0)
            s->why = "its size could not be found";
        for (j = 0; j < s->nfields && s->why == NULL; j++) {
            if (!s->fprobe[j])
                s->why = "a field's place could not be found";
            else if (s->falign[j] > 0 && s->foffset[j] % s->falign[j] != 0)
                s->why = "it is packed: a field is not lined up to its size";
        }
    }
    free(out);
    free(dropped);
}

/* A constant to write: its name and value, unless a #define already
 * gave the name one.  (Some headers have #define X X beside an enum's X.) */
static void add_const(const char *name, const char *value)
{
    int i;

    for (i = 0; i < nconsts; i++)
        if (strcmp(consts[i].name, name) == 0) {
            if (consts[i].value == NULL)
                consts[i].value = xstrdup(value);
            return;
        }
    consts = grow_one(consts, (size_t)nconsts, sizeof *consts);
    memset(&consts[nconsts], 0, sizeof *consts);
    consts[nconsts].name = xstrdup(name);
    consts[nconsts].value = xstrdup(value);
    nconsts++;
}

/* Can a macro's text stand in a probe?  Not one that is empty, or holds
 * half of a pair, a brace, a ; or a comment: it would spoil the lines
 * after it. */
static int can_probe(const char *text)
{
    int round = 0, square = 0;
    const char *p;

    for (p = text; *p; p++) {
        if (*p == '"' || *p == '\'') {
            char c = *p++;

            while (*p && *p != c)
                p += *p == '\\' && p[1] != '\0' ? 2 : 1;
            if (*p == '\0')
                return 0;
        } else if (*p == '(' || *p == ')') {
            round += *p == '(' ? 1 : -1;
        } else if (*p == '[' || *p == ']') {
            square += *p == '[' ? 1 : -1;
        } else if (*p == '{' || *p == '}' || *p == ';' || *p == '#') {
            return 0;
        }
        if (round < 0 || square < 0)
            return 0;
    }
    return p != text && round == 0 && square == 0;
}

/* Bytes in hex, up to a -, as a JP10 string with its quotes; NULL if one
 * has no escape in JP10.  Bytes above 127, such as UTF-8, go as they are. */
static char *jp10_string(const char *hex)
{
    char *s = xmalloc(strlen(hex) + 3), *o = s;

    *o++ = '"';
    for (; isxdigit((unsigned char)hex[0]) && isxdigit((unsigned char)hex[1]); hex += 2) {
        char two[3];
        int c;

        two[0] = hex[0];
        two[1] = hex[1];
        two[2] = '\0';
        c = (int)strtol(two, NULL, 16);
        if (c == 0) {
            *o++ = '\\';
            *o++ = '0';
        } else if (c == '\n' || c == '\t' || c == '\r' || c == '\\' || c == '"') {
            *o++ = '\\';
            *o++ = c == '\n' ? 'n' : c == '\t' ? 't' : c == '\r' ? 'r' : (char)c;
        } else if (c < 32 || c == 127) {
            free(s);
            return NULL;
        } else {
            *o++ = (char)c;
        }
    }
    *o++ = '"';
    *o = '\0';
    return s;
}

/*
 * One question about each #define still ASKED, in one program: KIND 'k',
 * what it is; 'v', the value of a whole number that is a constant (what
 * a case label takes, so not an address, a variable or a call); 'w', the
 * value again on lines far from the first, as __LINE__ is no constant for JP10.
 * For a text: 't', its bytes, in hex with a - at the end, which only a string
 * written out has (what an array of char can start as, so not a variable, a
 * call or __func__); 'f', the same in a file of another name, as __FILE__
 * is no constant either.  Returns how many it answered.
 */
static int ask_macros(char kind, int *asked)
{
    char head[1200], *out, *line;
    List lines = { 0 };
    int *dropped, i, answers = 0;

    snprintf(head, sizeof head, "#include <%s>\n#include <stdio.h>\n#include <stddef.h>\n%s",
             header_arg, kind == 'w' ? "#line 1000000\n"
                         : kind == 'f' ? "#line 1000000 \"another_file.h\"\n" : "");
    for (i = 0; i < nconsts; i++) {
        const char *c = consts[i].name;
        char buf[2048];

        if (!asked[i])
            continue;
        if (kind == 'k')
            snprintf(buf, sizeof buf, "printf(\"%d %%d\\n\", _Generic((%s), _Bool: 1, char: 1, "
                     "signed char: 1, unsigned char: 1, short: 1, unsigned short: 1, int: 1, "
                     "unsigned: 1, long: 1, unsigned long: 1, long long: 1, unsigned long long: 1, "
                     "float: 2, double: 2, long double: 2, char *: 3, const char *: 3, "
                     "default: 4));", i, c);
        else if (kind == 't' || kind == 'f')
            snprintf(buf, sizeof buf, "{ static const char t_[] = %s; size_t k_; printf(\"%d \"); "
                     "for (k_ = 0; k_ + 1 < sizeof t_; k_++) printf(\"%%02x\", (unsigned char)t_[k_]); "
                     "printf(\"-\\n\"); }", c, i);
        else
            snprintf(buf, sizeof buf, "{ switch (%s) { case (%s): ; } printf((%s) < 0 ? "
                     "\"%d %%lld\\n\" : \"%d %%llu\\n\", (unsigned long long)(%s)); }", c, c, c, i,
                     i, c);
        add_to(&lines, buf);
    }
    if (lines.n == 0)
        return 0;
    dropped = xmalloc(sizeof(int) * (size_t)lines.n);
    out = run_probes(head, &lines, dropped);
    for (line = out; line != NULL && *line; ) {
        char v[40];
        int id;

        if (sscanf(line, "%d %39s", &id, v) == 2 && id >= 0 && id < nconsts && asked[id]) {
            if (kind == 't' || kind == 'f') {
                const char *hex = strchr(line, ' ') + 1;
                char *string = jp10_string(hex);

                if (string == NULL) {
                    consts[id].kind = MAC_BYTES;
                } else if (kind == 't') {
                    consts[id].string = string;
                } else if (strcmp(consts[id].string, string) != 0) {
                    consts[id].string = NULL;
                    consts[id].kind = MAC_PLACE;
                }
            } else if (kind == 'k')
                consts[id].kind = atoi(v);
            else if (kind == 'v')
                consts[id].value = xstrdup(v);
            else if (strcmp(consts[id].value, v) != 0) {
                consts[id].value = NULL;
                consts[id].kind = MAC_MOVES;
            }
            asked[id] = 0;
            answers++;
        }
        line = strchr(line, '\n');
        if (line != NULL)
            line++;
    }
    free(out);
    free(dropped);
    return answers;
}

/*
 * The #defines that are not a plain number: another name, a sum, a cast,
 * a macro called.  The compiler says what each is, and the value of each
 * whole number.  One that does not compile can spoil the lines after it,
 * so those not answered are asked again, as long as that answers any.
 */
static void probe_macros(void)
{
    int *asked = xmalloc(sizeof(int) * (size_t)(nconsts + 1)), i;

    for (i = 0; i < nconsts; i++)
        asked[i] = consts[i].value == NULL && !implementation_name(consts[i].name)
                   && strlen(consts[i].name) < 200 && can_probe(consts[i].text);
    while (ask_macros('k', asked) > 0)
        ;
    for (i = 0; i < nconsts; i++)
        asked[i] = consts[i].value == NULL && consts[i].kind == MAC_WHOLE;
    while (ask_macros('v', asked) > 0)
        ;
    for (i = 0; i < nconsts; i++)
        asked[i] = consts[i].value != NULL && consts[i].kind == MAC_WHOLE;
    ask_macros('w', asked);
    for (i = 0; i < nconsts; i++)
        asked[i] = consts[i].value == NULL && consts[i].kind == MAC_TEXT;
    while (ask_macros('t', asked) > 0)
        ;
    for (i = 0; i < nconsts; i++)
        asked[i] = consts[i].string != NULL;
    ask_macros('f', asked);
    free(asked);
}

/* Why a #define gives no constant and no text, with its own text, for the list. */
static void put_macro(Text *t, const Const *c)
{
    const char *why = c->text[0] == '\0' ? "a macro with no value"
                      : c->kind == MAC_DECIMAL ? "a decimal"
                      : c->kind == MAC_TEXT ? "a pointer to a text, not a text written out"
                      : c->kind == MAC_PLACE ? "a text that depends on the file it is in"
                      : c->kind == MAC_BYTES ? "a text with a byte JP10 has no escape for"
                      : c->kind == MAC_WHOLE ? "a whole number known only when the program runs"
                      : c->kind == MAC_MOVES ? "a number that depends on the line it is on"
                      : "a macro that is not a number";

    put(t, "#   %s: %s", c->name, why);
    if (c->text[0] != '\0')
        put(t, ": %.70s%s", c->text, strlen(c->text) > 70 ? " ..." : "");
    put(t, "\n");
}

/*
 * Values only the compiler knows: each enum value, and the size of each
 * union and of each struct that cannot be laid out, written as the
 * constant SIZEOF_NAME so that a program can set aside room for one.
 */
static void probe_values(void)
{
    char head[1200], buf[2048];
    List lines = { 0 };
    int *dropped, i;
    char *out, *line;

    snprintf(head, sizeof head, "#include <%s>\n#include <stdio.h>\n#include <stddef.h>\n",
             header_arg);
    for (i = 0; i < enum_names.n; i++) {
        snprintf(buf, sizeof buf, "printf(\"e %d %%lld\\n\", (long long)(%s));", i,
                 enum_names.s[i]);
        add_to(&lines, buf);
    }
    for (i = 0; i < unions.n; i++) {
        snprintf(buf, sizeof buf, "printf(\"u %d %%lld\\n\", (long long)sizeof(%s));", i,
                 union_ctype.s[i]);
        add_to(&lines, buf);
    }
    for (i = 0; i < nstructs; i++) {
        if (structs[i].body == NULL || (structs[i].has_layout && !structs[i].holds_union))
            continue;
        snprintf(buf, sizeof buf, "printf(\"s %d %%lld\\n\", (long long)sizeof(%s));", i,
                 structs[i].ctype);
        add_to(&lines, buf);
    }
    if (lines.n == 0)
        return;
    dropped = xmalloc(sizeof(int) * (size_t)lines.n);
    out = run_probes(head, &lines, dropped);
    for (line = out; line != NULL && *line; ) {
        char kind, v[40], nm[600];
        int id;
        long long x;

        if (sscanf(line, "%c %d %lld", &kind, &id, &x) == 3 && id >= 0) {
            snprintf(v, sizeof v, "%lld", x);
            if (kind == 'e' && id < enum_names.n) {
                add_const(enum_names.s[id], v);
            } else if (kind == 'u' && id < unions.n) {
                snprintf(nm, sizeof nm, "SIZEOF_%s", unions.s[id]);
                add_const(nm, v);
            } else if (kind == 's' && id < nstructs) {
                snprintf(nm, sizeof nm, "SIZEOF_%s", structs[id].name);
                add_const(nm, v);
                structs[id].size = (int)x;
            }
        }
        line = strchr(line, '\n');
        if (line != NULL)
            line++;
    }
    free(out);
    free(dropped);
}

/* ------------------------------------------------------------------ */
/* Names                                                              */
/* ------------------------------------------------------------------ */

static Program *syscalls;      /* the declarations file: its names are taken */

/* Why a C name cannot be a JP10 name, or NULL. */
static const char *bad_name(const char *name)
{
    int i;

    if (is_reserved_word(name))
        return "a word JP10 keeps for itself (an instruction, keyword or section name)";
    for (i = 0; i < syscalls->nsys; i++)
        if (strcmp(syscalls->sys[i].name, name) == 0)
            return "the name of a system call";
    for (i = 0; i < syscalls->nconsts; i++)
        if (strcmp(syscalls->consts[i].name, name) == 0)
            return "the name of a constant every program has";
    if (strcmp(name, "start") == 0 || strcmp(name, "main") == 0)
        return "start and main belong to the program";
    if (strcmp(name, "print") == 0 || strcmp(name, "eprint") == 0)
        return "the name of JP10's print";
    return NULL;
}

/* A parameter or field name JP10 can use: the name, or name_. */
static const char *safe_name(const char *name)
{
    char *s;

    if (!is_reserved_word(name))
        return name;
    s = xmalloc(strlen(name) + 2);
    sprintf(s, "%s_", name);
    return s;
}

/* ------------------------------------------------------------------ */
/* jp10 header                                                        */
/* ------------------------------------------------------------------ */

void jp10_header(const char *name, const char *header, const char *pkg, const char *decl_path)
{
    char cmd[6000], *text, *at;
    Text left = { 0 }, made = { 0 };    /* what is left out, and the whole file */
    List used = { 0 };          /* names written so far */
    int i, j, pass, kept_by_c = 0;

    if (strchr(name, '\'') != NULL || strchr(header, '\'') != NULL
        || (pkg != NULL && strchr(pkg, '\'') != NULL))
        error_plain("a ' in the arguments\nGive the names without it.");
    for (i = 0; name[i]; i++)
        if (!is_ident((unsigned char)name[i]) || isdigit((unsigned char)name[0]))
            error_plain("%s is not a library name\nA library's name is a JP10 name, such as "
                        "sdl2.", name);
    if (is_reserved_word(name))
        error_plain("%s is a word JP10 keeps for itself\nChoose another library name.", name);
    {
        Source *src = source_load(decl_path);
        TokenList dt = read_tokens(src);

        syscalls = xmalloc(sizeof *syscalls);
        memset(syscalls, 0, sizeof *syscalls);
        parse_syscalls(syscalls, &dt);
    }

    header_arg = header;
    tmpdir = own_folder("header");
    put(&left, "%s", "");

    /* PKG's flags and include folders */
    if (pkg != NULL && run_tool("jp10 header", "pkg-config",
                                "exec pkg-config --version > /dev/null 2>&1") != 0) {
        error_plain("pkg-config is not installed\njp10 header asks it where %s's headers are.  "
                    "Install pkg-config, or leave PKG out for a header gcc finds on its own.", pkg);
    }
    if (pkg != NULL) {
        snprintf(cmd, sizeof cmd, "exec pkg-config --cflags '%s' > '%s' 2> /dev/null", pkg,
                 in_tmp("cflags.txt"));
        if (run_tool("jp10 header", "pkg-config", cmd) != 0) {
            error_plain("pkg-config does not know %s\nInstall its development package, or "
                        "check the name with: pkg-config --list-all", pkg);
        }
        text = read_whole(in_tmp("cflags.txt"));
        snprintf(cflags, sizeof cflags, "%s", trim(text));
        for (at = strtok(text, " \t\n"); at != NULL; at = strtok(NULL, " \t\n"))
            if (strncmp(at, "-I", 2) == 0 && at[2] != '\0')
                add_to(&own_dirs, at + 2);
    }
    find_system_dirs();

    /* where HEADER is: the first file gcc -M names after the probe itself */
    snprintf(cmd, sizeof cmd, "#include <%s>\n", header);
    write_whole(in_tmp("h.c"), cmd);
    snprintf(cmd, sizeof cmd, "exec gcc -M %s '%s' > '%s' 2> '%s'", cflags, in_tmp("h.c"),
             in_tmp("h.d"), in_tmp("h.err"));
    if (run_tool("jp10 header", "gcc", cmd) != 0) {
        error_plain("gcc cannot find %s\nGive it as you would #include it, such as SDL2/SDL.h, "
                    "and the pkg-config name if it has one.", header);
    }
    /* the first file the probe includes: after the probe itself, and
     * skipping stdc-predef.h, which gcc includes on its own.  (It is the
     * real file: for ncurses.h, a link, it is curses.h.) */
    text = read_whole(in_tmp("h.d"));
    header_path[0] = '\0';
    {
        int n = 0;

        for (at = strtok(text, " \\\n"); at != NULL; at = strtok(NULL, " \\\n")) {
            size_t na = strlen(at);

            if (n++ < 2 || (na >= 14 && strcmp(at + na - 14, "/stdc-predef.h") == 0))
                continue;       /* "h.o:", the probe, stdc-predef.h */
            snprintf(header_path, sizeof header_path, "%s", at);
            break;
        }
    }
    if (header_path[0] == '\0') {
        error_plain("gcc did not say where %s is\nGive it as you would #include it, such as "
                    "SDL2/SDL.h.", header);
    }
    {
        char *slash = strrchr(header_path, '/');

        if (slash != NULL) {
            char dir[1024];

            snprintf(dir, sizeof dir, "%.*s", (int)(slash - header_path), header_path);
            add_to(&own_dirs, dir);
        }
    }

    find_own_bits();

    /* the functions */
    snprintf(cmd, sizeof cmd, "exec gcc -w %s -aux-info '%s' -fsyntax-only '%s' 2> '%s'", cflags,
             in_tmp("aux.txt"), in_tmp("h.c"), in_tmp("aux.err"));
    if (run_tool("jp10 header", "gcc", cmd) != 0) {
        error_plain("gcc -aux-info failed on %s\nCheck the header and the pkg-config name.",
                    header);
    }
    text = read_whole(in_tmp("aux.txt"));
    for (at = text; at != NULL && *at; ) {
        char *e = strchr(at, '\n');

        if (e != NULL)
            *e = '\0';
        read_aux_line(at);
        at = e != NULL ? e + 1 : NULL;
    }
    for (i = 0; i < nfuncs; i++)
        find_names(&funcs[i]);

    /* the constants and structs */
    snprintf(cmd, sizeof cmd, "exec gcc -w %s -E -dD '%s' > '%s' 2> /dev/null", cflags,
             in_tmp("h.c"), in_tmp("pp.txt"));
    if (run_tool("jp10 header", "gcc", cmd) != 0) {
        error_plain("gcc -E failed on %s\nCheck the header and the pkg-config name.", header);
    }
    read_preprocessed(read_whole(in_tmp("pp.txt")));
    find_typedefs();
    find_structs();
    for (i = 0; i < nstructs; i++)
        if (structs[i].body != NULL)
            read_members(&structs[i]);

    /* Every C type, asked of the compiler: a first pass names them,
     * the probes run, a second pass maps them. */
    for (pass = 0; pass < 2; pass++) {
        const char *why;

        for (i = 0; i < nfuncs; i++) {
            for (j = 0; j < funcs[i].nparams; j++)
                jp_type(funcs[i].params[j], &why, pass);
            if (strcmp(funcs[i].ret, "void") != 0 && funcs[i].ret[0] != '\0')
                jp_type(funcs[i].ret, &why, pass);
        }
        for (i = 0; i < nstructs; i++)
            for (j = 0; j < structs[i].nfields; j++)
                jp_type(structs[i].fdecl[j], &why, pass);
        if (pass == 0)
            ask_probes();
    }
    probe_structs();
    probe_macros();

    /* A struct a pointer names, with no definition here: opaque. */
    for (i = 0; i < structs_named.n; i++)
        if (find_struct_named(structs_named.s[i]) == NULL)
            new_struct(structs_named.s[i], structs_named.s[i]);

    /* Which structs can be laid out: every field has a JP10 type of the
     * same size, a struct field only of a struct laid out itself. */
    for (i = 0; i < nstructs; i++)
        structs[i].has_layout = structs[i].why == NULL
                                && (structs[i].is_union
                                    || (structs[i].body != NULL && structs[i].nfields > 0));
    for (pass = 0; pass < 2 * nstructs + 1; pass++) {
        int changed = 0;

        for (i = 0; i < nstructs; i++) {
            Struct *s = &structs[i];

            if (!s->has_layout)
                continue;
            for (j = 0; j < s->nfields; j++) {
                const char *why;
                const char *t = jp_type(s->fdecl[j], &why, 1);
                Struct *inner = NULL;

                if (t == NULL) {
                    /* a struct held whole: only if that one is laid out */
                    char base[512];

                    snprintf(base, sizeof base, "%s", s->fdecl[j]);
                    drop_word(base, "const");
                    drop_word(base, "struct");
                    drop_word(base, "union");
                    inner = find_struct_named(trim(base));
                    if (inner == NULL || !inner->has_layout) {
                        s->has_layout = 0;
                        if (s->why == NULL)
                            s->why = why != NULL ? why : "a field has no JP10 type";
                        changed = 1;
                        break;
                    }
                    if (inner->is_union || inner->holds_union)
                        s->holds_union = 1;
                }
            }
        }
        if (!changed)
            break;
    }

    probe_values();

    /* ---- Write the file ---- */
    {
        char *version = jp10_library_version("jp10 header", pkg, in_tmp("version.txt"));

        put(&made, "#############################################################\n"
                   "##  %s.j10: written by jp10 header from %s\n"
                   "#############################################################\n"
                   "# Made from: %s\n"
                   "# Made by: jp10 header %s %s%s%s\n"
                   "# Do not change this file: jp10 header --again FILE makes it again,\n"
                   "# for the version installed.  Lines written by hand go in a second\n"
                   "# library that uses this one (chapter 9).  The list at the end says\n"
                   "# what was left out, and why.\n"
                   "library %s\n", name, header, version != NULL ? version : "a version no one knows",
               name, header, pkg != NULL ? " " : "", pkg != NULL ? pkg : "", name);
    }
    if (pkg != NULL)
        put(&made, "link pkg-config %s\n", pkg);

    /* names taken first by functions, then structs, then constants */
    for (i = 0; i < nfuncs; i++) {
        const char *why = bad_name(funcs[i].name);

        if (why != NULL && funcs[i].why == NULL)
            funcs[i].why = why;
    }

    {
        int first = 1;

        for (i = 0; i < nconsts; i++) {
            const char *why = bad_name(consts[i].name);
            int k, clash = 0;

            if (implementation_name(consts[i].name)) {
                kept_by_c++;
                continue;
            }
            if (consts[i].value == NULL) {
                if (consts[i].string != NULL)
                    continue;       /* in the text section, below */
                put_macro(&left, &consts[i]);
                continue;
            }
            for (k = 0; k < nfuncs; k++)
                if (strcmp(funcs[k].name, consts[i].name) == 0)
                    clash = 1;
            if (find_struct_named(consts[i].name) != NULL)
                clash = 1;
            if (why == NULL && clash)
                why = "a function or struct has the same name";
            if (why != NULL) {
                put(&left, "#   const %s: %s\n", consts[i].name, why);
                continue;
            }
            put(&made, "%s public %s = %s\n", first ? "\nconst  " : "       ", consts[i].name,
                   consts[i].value);
            add_to(&used, consts[i].name);
            first = 0;
        }
    }

    {
        int first = 1;

        for (i = 0; i < nstructs; i++) {
            Struct *s = &structs[i];
            const char *why = bad_name(s->name);
            int at_off = 0, npad = 0;

            if (why != NULL) {
                put(&left, "#   struct %s: %s\n", s->name, why);
                continue;
            }
            add_to(&used, s->name);
            put(&made, "%s public %s", first ? "\nstruct " : "       ", s->name);
            first = 0;
            if (!s->has_layout) {
                if ((s->body != NULL || s->is_union) && s->size > 0)
                    put(&made, "%*s# contents unknown: only pointers to it; SIZEOF_%s bytes\n",
                           (int)(strlen(s->name) < 30 ? 31 - strlen(s->name) : 1), "", s->name);
                else
                    put(&made, "%*s# contents unknown: only pointers to it\n",
                           (int)(strlen(s->name) < 30 ? 31 - strlen(s->name) : 1), "");
                if ((s->body != NULL || s->is_union) && s->why != NULL)
                    put(&left, s->is_union ? "#   union %s: opaque, because %s\n"
                                           : "#   struct %s: opaque, because %s\n",
                        s->name, s->why);
                continue;
            }
            if (s->is_union) {
                put(&made, " {  # a C union: read what it holds with as\n"
                       "               bytes: u%d[%d]\n           }\n", 8 * s->align,
                       s->size / s->align);
                continue;
            }
            put(&made, " {\n");
            for (j = 0; j < s->nfields; j++) {
                const char *why2;
                const char *t = jp_type(s->fdecl[j], &why2, 1);
                char tbuf[700], base[512];

                if (t == NULL) {
                    snprintf(base, sizeof base, "%s", s->fdecl[j]);
                    drop_word(base, "const");
                    drop_word(base, "struct");
                    drop_word(base, "union");
                    t = trim(base);
                }
                if (strcmp(t, "callback") == 0)
                    t = "*u8";
                if (strncmp(t, "reads ", 6) == 0)
                    t += 6;         /* a field is never marked reads */
                if (s->foffset[j] > at_off) {
                    put(&made, "               _pad%d: u8[%d],\n", npad++, s->foffset[j] - at_off);
                    at_off = s->foffset[j];
                }
                if (s->fitem[j] > 0)
                    snprintf(tbuf, sizeof tbuf, "%s[%d]", t, s->fsize[j] / s->fitem[j]);
                else
                    snprintf(tbuf, sizeof tbuf, "%s", t);
                put(&made, "               %s: %s%s\n", safe_name(s->fname[j]), tbuf,
                       j + 1 < s->nfields || s->size > s->foffset[j] + s->fsize[j] ? "," : "");
                at_off = s->foffset[j] + s->fsize[j];
            }
            if (s->size > at_off)
                put(&made, "               _pad%d: u8[%d]\n", npad, s->size - at_off);
            put(&made, "           }\n");
        }
    }

    {       /* the #defines that are a text */
        int first = 1;

        for (i = 0; i < nconsts; i++) {
            const char *why = bad_name(consts[i].name);
            int k;

            if (consts[i].value != NULL || consts[i].string == NULL)
                continue;
            for (k = 0; k < nfuncs; k++)
                if (strcmp(funcs[k].name, consts[i].name) == 0 && why == NULL)
                    why = "a function or struct has the same name";
            if (find_struct_named(consts[i].name) != NULL && why == NULL)
                why = "a function or struct has the same name";
            if (why != NULL) {
                put(&left, "#   text %s: %s\n", consts[i].name, why);
                continue;
            }
            put(&made, "%s public %s = %s\n", first ? "\ntext   " : "       ", consts[i].name,
                   consts[i].string);
            add_to(&used, consts[i].name);
            first = 0;
        }
    }

    put(&made, "\nfunctions\n");
    for (i = 0; i < nfuncs; i++) {
        Func *f = &funcs[i];
        const char *types[MAX_ARGS], *rt = NULL, *why = f->why;
        List pnames = { 0 };

        if (implementation_name(f->name)) {
            kept_by_c++;
            continue;
        }
        for (j = 0; j < f->nparams && why == NULL; j++) {
            const char *w;

            types[j] = jp_type(f->params[j], &w, 1);
            if (types[j] == NULL)
                why = w;
            else
                types[j] = xstrdup(types[j]);
        }
        if (why == NULL && strcmp(f->ret, "void") != 0) {
            const char *w;

            rt = jp_type(f->ret, &w, 1);
            if (rt == NULL)
                why = w;
            else if (strcmp(rt, "callback") == 0)
                rt = "*u8";             /* a function pointer given back */
            else if (strncmp(rt, "reads ", 6) == 0)
                rt += 6;
        }
        if (why == NULL && in(&used, f->name))
            why = "a constant or struct has the same name";
        if (why != NULL) {
            put(&left, "#   %s: %s\n", f->name, why);
            continue;
        }
        add_to(&used, f->name);
        put(&made, "    public c %s(", f->name);
        for (j = 0; j < f->nparams; j++) {
            char nm[64];

            const char *pn = f->names[j];

            /* __dest becomes dest: a parameter's name is only a name */
            while (pn != NULL && pn[0] == '_' && is_ident_start((unsigned char)pn[1]))
                pn++;
            if (pn != NULL && !in(&pnames, safe_name(pn)))
                snprintf(nm, sizeof nm, "%s", safe_name(pn));
            else
                snprintf(nm, sizeof nm, "a%d", j + 1);
            add_to(&pnames, nm);
            put(&made, "%s%s: %s", j ? ", " : "", nm, types[j]);
        }
        if (f->varargs)
            put(&made, "%s...", f->nparams ? ", " : "");
        put(&made, ")");
        if (rt != NULL)
            put(&made, " returns %s", rt);
        put(&made, "\n");
    }

    for (i = 0; i < inline_functions.n; i++)
        if (implementation_name(inline_functions.s[i]))
            kept_by_c++;
        else
            put(&left, "#   %s: an inline function, which the library has no code to call for\n",
                inline_functions.s[i]);
    for (i = 0; i < macro_functions.n; i++)
        if (implementation_name(macro_functions.s[i]))
            kept_by_c++;
        else
            put(&left, "#   %s: a macro that looks like a function\n", macro_functions.s[i]);
    if (kept_by_c > 0)
        put(&left, "#   %d names the C implementation keeps for itself (__x and _X)\n", kept_by_c);
    if (left.n > 0)
        put(&made, "\n# Left out, for a person to write by hand:\n%s", left.s);

    /* a library with nothing in it helps nobody, and hides that something is wrong:
     * gcc names a file of the folder . in two ways, so belongs does not know it */
    if (used.n == 0) {
        if (header_path[0] != '/')
            error_plain("jp10 header found nothing to write in %s\ngcc found it through a folder "
                        "without its whole name.  Give that folder with a name that starts with "
                        "/, in CPATH or in pkg-config's -I.", header);
        /* (the list may be longer than a message has room for) */
        fprintf(stderr, "jp10: error: jp10 header found nothing to write in %s\n"
                "    It declares no function, constant or struct that JP10 can use.  Give the "
                "header that does.\n", header);
        if (left.n > 0)
            fputs("    What it has, and why each is left out:\n", stderr);
        for (at = left.s; *at != '\0'; at = strchr(at, '\n') + 1)
            fprintf(stderr, "    %.*s\n", (int)strcspn(at + 1, "\n"), at + 1);     /* without its # */
        exit(1);
    }
    fputs(made.s, stdout);
}

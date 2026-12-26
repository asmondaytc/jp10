/*
 * users.c - jp10 users NAME [FOLDER ...] and the Changes notes (stage 9)
 *
 * jp10 users finds where a library declares a public name, and every
 * line of every .j10 file below the folders named (the current folder if
 * none) that uses it: files whose use lines bring in that very library,
 * which is the library's file in their own folder, or else the one that
 * comes with JP10.  A use is the name as a word of the code: not in a
 * comment or a string, not after a dot (a field), not the name being
 * declared before a colon, not the field of an offsetof, and not a field
 * that gets a starting value.  Two libraries that declare the same name
 * each get their own list.  A file or folder it cannot read is reported,
 * never left out in silence.  It never edits anything.
 *
 * With --check it also runs jp10 check on each file that uses the name,
 * and when the error is on a line that uses it, or its message names
 * such a line, it shows the library's Changes notes for the name beside
 * it.
 *
 * Folders are listed with find, run through sh (run_stoppable), as jp10 runs as
 * and ld: jp10 itself stays standard C.
 */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "jp10.h"

/* ------------------------------------------------------------------ */
/* Reading files                                                      */
/* ------------------------------------------------------------------ */

/* The whole file, with a zero byte after it; NULL with errno set. */
static char *slurp(const char *path, long *size)
{
    FILE *f = fopen(path, "rb");
    char *buf = NULL;
    long n = 0, room = 0;
    int c;

    if (f == NULL)
        return NULL;
    while ((c = fgetc(f)) != EOF) {
        if (n + 1 >= room) {
            room = room ? 2 * room : 4096;
            buf = xrealloc(buf, (size_t)room);
        }
        buf[n++] = (char)c;
    }
    if (ferror(f)) {
        int e = errno;
        fclose(f);
        free(buf);
        errno = e ? e : EIO;
        return NULL;
    }
    fclose(f);
    if (buf == NULL)
        buf = xmalloc(1);
    buf[n] = '\0';
    if (size != NULL)
        *size = n;
    return buf;
}

/* For the shell, inside single quotes. */
static char *quoted(const char *s)
{
    size_t n = strlen(s), i, k = 0;
    char *q = xmalloc(4 * n + 3);

    q[k++] = '\'';
    for (i = 0; i < n; i++) {
        if (s[i] == '\'') {
            memcpy(q + k, "'\\''", 4);
            k += 4;
        } else {
            q[k++] = s[i];
        }
    }
    q[k++] = '\'';
    q[k] = '\0';
    return q;
}

/* ------------------------------------------------------------------ */
/* The words of a file                                                */
/* ------------------------------------------------------------------ */

typedef struct {
    const char *text;           /* points into the file */
    int len;
    int line;
    char before;                /* the character before it, spaces skipped */
    char after;                 /* the one after it, spaces skipped */
} Word;

typedef struct {
    Word *w;
    int n, room;
} Words;

static int word_start(int c) { return c == '_' || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'); }
static int word_char(int c) { return word_start(c) || (c >= '0' && c <= '9'); }

/* Every word of the code, with what stands before and after it.  Comments
 * (# to the end of the line), strings and character constants are
 * skipped, with their escapes, so a name in them is not a use. */
static void words_of(const char *s, Words *out)
{
    int line = 1;
    char last = '\n';           /* the last character that is not a space */
    const char *p = s;

    out->n = 0;
    while (*p) {
        char c = *p;

        if (c == '\n') {
            line++;
            last = '\n';
            p++;
        } else if (c == ' ' || c == '\t' || c == '\r') {
            p++;
        } else if (c == '#') {
            while (*p && *p != '\n')
                p++;
        } else if (c == '"' || c == '\'') {
            p++;
            while (*p && *p != c && *p != '\n') {
                if (*p == '\\' && p[1] != '\0' && p[1] != '\n')
                    p++;
                p++;
            }
            if (*p == c)
                p++;
            last = c;
        } else if (word_start((unsigned char)c)) {
            const char *start = p, *q;
            Word w;

            while (word_char((unsigned char)*p))
                p++;
            w.text = start;
            w.len = (int)(p - start);
            w.line = line;
            w.before = last;
            for (q = p; *q == ' ' || *q == '\t'; q++)
                ;
            w.after = *q;
            if (out->n == out->room) {
                out->room = out->room ? 2 * out->room : 256;
                out->w = xrealloc(out->w, (size_t)out->room * sizeof *out->w);
            }
            out->w[out->n++] = w;
            last = 'a';
        } else if (c >= '0' && c <= '9') {
            while (word_char((unsigned char)*p) || *p == '.')
                p++;
            last = '0';
        } else {
            last = c;
            p++;
        }
    }
}

static int is(const Word *w, const char *name);

/* Is word I a system call's name, which is no use of a function: after ask, or
 * in an asks line or an asm block's asks? */
static int system_call(const Words *ws, int i)
{
    const Word *w = &ws->w[i];
    int k;

    if (i > 0 && w->before == 'a' && is(&ws->w[i - 1], "ask") && w->after == '(')
        return 1;
    for (k = i - 1; k >= 0 && ws->w[k].line == w->line; k--)
        if (is(&ws->w[k], "asks") && word_start((unsigned char)ws->w[k].after))
            return 1;
    return 0;
}

static int is(const Word *w, const char *name)
{
    return (int)strlen(name) == w->len && memcmp(w->text, name, (size_t)w->len) == 0;
}

/* The text of line n, without its indent, in a buffer of its own. */
static char *line_text(const char *s, int n)
{
    const char *p = s, *end;
    int line = 1;
    char *out;

    while (*p && line < n) {
        if (*p == '\n')
            line++;
        p++;
    }
    while (*p == ' ' || *p == '\t')
        p++;
    for (end = p; *end && *end != '\n'; end++)
        ;
    out = xmalloc((size_t)(end - p) + 1);
    memcpy(out, p, (size_t)(end - p));
    out[end - p] = '\0';
    return out;
}

/* ------------------------------------------------------------------ */
/* Files and folders                                                  */
/* ------------------------------------------------------------------ */

typedef struct {
    char *path;
    char *text;                 /* NULL: it could not be read */
    int err;                    /* then: errno */
    char *library;              /* its library line's name, or NULL */
    char **uses;                /* its use lines */
    int nuses;
    Words words;
} File;

typedef struct {
    File *f;
    int n;
    char **problems;            /* what find could not read */
    int nproblems;
} Files;

static void read_file(File *f)
{
    long size;
    int i;

    f->text = slurp(f->path, &size);
    if (f->text == NULL) {
        f->err = errno;
        return;
    }
    memset(&f->words, 0, sizeof f->words);
    words_of(f->text, &f->words);
    /* "library NAME" first, then the use lines */
    for (i = 0; i + 1 < f->words.n; i++) {
        Word *w = &f->words.w[i];

        if (i == 0 && is(w, "library") && w->before == '\n') {
            f->library = xmalloc((size_t)f->words.w[1].len + 1);
            memcpy(f->library, f->words.w[1].text, (size_t)f->words.w[1].len);
            f->library[f->words.w[1].len] = '\0';
            continue;
        }
        if (is(w, "use") && w->before == '\n' && f->words.w[i + 1].line == w->line) {
            Word *u = &f->words.w[i + 1];
            char *name = xmalloc((size_t)u->len + 1);

            memcpy(name, u->text, (size_t)u->len);
            name[u->len] = '\0';
            f->uses = xrealloc(f->uses, (size_t)(f->nuses + 1) * sizeof *f->uses);
            f->uses[f->nuses++] = name;
        }
    }
}

static int by_path(const void *a, const void *b)
{
    return strcmp(((const File *)a)->path, ((const File *)b)->path);
}

/* Every .j10 file below the folders, through find; what find cannot read
 * is kept, to be reported. */
static void find_files(Files *fs, char **folders, int nfolders, const char *tmp)
{
    char *cmd, *list, *errs, *p;
    size_t room = 200;
    int i;

    for (i = 0; i < nfolders; i++)
        room += 4 * strlen(folders[i]) + 4;
    room += 2 * strlen(tmp) + 20;
    cmd = xmalloc(room);
    strcpy(cmd, "LC_ALL=C find");
    for (i = 0; i < nfolders; i++) {
        char *q = quoted(folders[i]);
        strcat(cmd, " ");
        strcat(cmd, q);
        free(q);
    }
    strcat(cmd, " -name '*.j10' -type f -print0 > ");
    strcat(cmd, tmp);
    strcat(cmd, "/list 2> ");
    strcat(cmd, tmp);
    strcat(cmd, "/err");
    if (run_stoppable(cmd) == -1)
        error_plain("jp10 users could not run find\nIt lists the folders with find.");
    sprintf(cmd, "%s/list", tmp);
    list = slurp(cmd, NULL);
    remove(cmd);
    sprintf(cmd, "%s/err", tmp);
    errs = slurp(cmd, NULL);
    remove(cmd);
    free(cmd);
    if (list == NULL)
        error_plain("jp10 users could not read what find wrote\nCheck that you can write to %s.",
                    tmp);
    for (p = list; *p; p += strlen(p) + 1) {
        fs->f = xrealloc(fs->f, (size_t)(fs->n + 1) * sizeof *fs->f);
        memset(&fs->f[fs->n], 0, sizeof fs->f[fs->n]);
        fs->f[fs->n].path = xstrdup(p);
        read_file(&fs->f[fs->n]);
        fs->n++;
    }
    /* in byte order, the same on every file system */
    qsort(fs->f, (size_t)fs->n, sizeof *fs->f, by_path);
    if (errs != NULL)
        for (p = strtok(errs, "\n"); p != NULL; p = strtok(NULL, "\n")) {
            fs->problems = xrealloc(fs->problems, (size_t)(fs->nproblems + 1) * sizeof(char *));
            fs->problems[fs->nproblems++] = xstrdup(p);
        }
}

/* Is library name L, as file f uses it, the library in file lib?  It is
 * L.j10 in f's own folder if there is one, else the one that comes with
 * JP10; two files with the same text count as one (chapter 5). */
static int uses_library(const File *f, const char *lname, const File *lib, const char *builtin)
{
    char *dir = xstrdup(f->path), *slash = strrchr(dir, '/'), *path, *text;
    int same;

    if (slash != NULL)
        slash[1] = '\0';
    else
        dir[0] = '\0';
    path = xmalloc(strlen(dir) + strlen(builtin) + strlen(lname) + 8);
    sprintf(path, "%s%s.j10", dir, lname);
    text = slurp(path, NULL);
    if (text == NULL) {
        sprintf(path, "%s%s.j10", builtin, lname);
        text = slurp(path, NULL);
    }
    same = text != NULL && lib->text != NULL && strcmp(text, lib->text) == 0;
    free(text);
    free(path);
    free(dir);
    return same;
}

/* ------------------------------------------------------------------ */
/* Declarations                                                       */
/* ------------------------------------------------------------------ */

static const char *const sections[] = { "const", "struct", "data", "buffers", "text",
                                        "functions", "code", NULL };

/* Where file f declares name public, and what it is; 0 if it does not. */
static int declares(const File *f, const char *name, int *line, const char **kind)
{
    const char *section = NULL;
    int i, k;

    for (i = 0; i < f->words.n; i++) {
        const Word *w = &f->words.w[i];

        if (w->before == '\n')
            for (k = 0; sections[k] != NULL; k++)
                if (is(w, sections[k]))
                    section = sections[k];
        if (!is(w, "public") || i + 1 >= f->words.n || section == NULL)
            continue;
        {
            const Word *n = &f->words.w[i + 1];

            if (is(n, "c") && i + 2 < f->words.n && n->after != '(')
                n = &f->words.w[i + 2];         /* public c NAME(...) */
            if (n->line != w->line || !is(n, name))
                continue;
            *line = n->line;
            *kind = strcmp(section, "const") == 0 ? "constant"
                    : strcmp(section, "struct") == 0 ? "struct"
                    : strcmp(section, "data") == 0 ? "variable in data"
                    : strcmp(section, "buffers") == 0 ? "variable in buffers"
                    : strcmp(section, "text") == 0 ? "text"
                    : "function";
            return 1;
        }
    }
    return 0;
}

/* The lines of f that use name: a list of line numbers, each once. */
static int *uses_in(const File *f, const char *name, int *n)
{
    int *lines = NULL, i, k, in_offsetof = 0, in_data = 0;

    *n = 0;
    for (i = 0; i < f->words.n; i++) {
        const Word *w = &f->words.w[i];

        if (w->before == '\n')
            for (k = 0; sections[k] != NULL; k++)
                if (is(w, sections[k]))
                    in_data = strcmp(sections[k], "data") == 0;
        /* { field = 1 }: nor is this one, but the TYPE in NAME : TYPE = is,
         * and in NAME : *TYPE = */
        if (in_data && w->after == '=' && w->before != ':' && w->before != '*')
            continue;
        /* offsetof(STRUCT, field): the field is not a use */
        if (is(w, "offsetof") && w->after == '(') {
            in_offsetof = 2;
            continue;
        }
        if (in_offsetof > 0) {
            in_offsetof--;
            if (in_offsetof == 0 && w->before == ',')
                continue;
        }
        if (!is(w, name) || w->before == '.' || w->after == ':' || system_call(&f->words, i))
            continue;
        if (*n > 0 && lines[*n - 1] == w->line)
            continue;
        lines = xrealloc(lines, (size_t)(*n + 1) * sizeof *lines);
        lines[(*n)++] = w->line;
    }
    return lines;
}

/* ------------------------------------------------------------------ */
/* Changes notes                                                      */
/* ------------------------------------------------------------------ */

/*
 * The Changes banner at the top of a library (chapter 5):
 *
 *     ##  Changes, newest first
 *     ##  2026-12-20  NAME
 *     ##      was: ...  now: ...  fix: ...  why: ...
 *
 * With only NULL, a line "note DATE NAME" for each note; else the notes
 * for that name, as written, without the ## in front.  Returns how many.
 */
int change_notes(const char *path, const char *only, FILE *out)
{
    char *text = slurp(path, NULL), *line, *next;
    int in_banner = 0, in_note = 0, count = 0;

    if (text == NULL)
        return 0;
    for (line = text; *line; line = next) {
        char *end = strchr(line, '\n');

        next = end != NULL ? end + 1 : line + strlen(line);
        if (end != NULL)
            *end = '\0';
        if (line[0] != '#') {
            if (line[0] == '\0')
                continue;
            break;                      /* the banners are at the top */
        }
        if (strncmp(line, "##  Changes", 11) == 0) {
            in_banner = 1;
            continue;
        }
        if (!in_banner)
            continue;
        if (strncmp(line, "##  ", 4) == 0 && line[4] >= '0' && line[4] <= '9') {
            char date[16], name[200];

            in_note = 0;
            if (sscanf(line + 4, "%15s %199s", date, name) != 2)
                continue;
            if (only == NULL) {
                fprintf(out, "note %s %s\n", date, name);
                count++;
            } else if (strcmp(name, only) == 0) {
                fprintf(out, "      %s  %s\n", date, name);
                in_note = 1;
                count++;
            }
        } else if (strncmp(line, "##      ", 8) == 0) {
            if (in_note)
                fprintf(out, "          %s\n", line + 8);
        } else {
            in_note = 0;
            if (strncmp(line, "####", 4) == 0)
                in_banner = 0;
        }
    }
    free(text);
    return count;
}

/* ------------------------------------------------------------------ */
/* jp10 users                                                         */
/* ------------------------------------------------------------------ */

/* The line numbers a message names: its own, and "line 12", "lines 9
 * and 22" in its text. */
static int named_lines(const char *msg, int *lines, int max)
{
    int n = 0;
    const char *p = msg;

    while ((p = strstr(p, "line")) != NULL && n < max) {
        p += 4;
        if (*p == 's')
            p++;
        while (*p == ' ') {
            while (*p == ' ')
                p++;
            if (*p < '0' || *p > '9')
                break;
            lines[n++] = atoi(p);
            while (*p >= '0' && *p <= '9')
                p++;
            if (*p == ',')
                p++;
            if (strncmp(p, " and", 4) == 0)
                p += 4;
            if (n == max)
                break;
        }
    }
    return n;
}

/* jp10 check FILE, through sh (run_stoppable): its error, if any, in one block. */
static void check_one(const char *self, const File *f, const File *lib, const char *name,
                      const int *uses, int nuses, const char *tmp)
{
    char *q = quoted(f->path), *qs = quoted(self);
    char *cmd = xmalloc(strlen(q) + strlen(qs) + 2 * strlen(tmp) + 40);
    char *out, *err, *nl;
    int status, i, j, named[16], nnamed, is_use = 0;
    size_t plen = strlen(f->path);

    sprintf(cmd, "%s check %s > %s/out 2>&1", qs, q, tmp);
    status = run_stoppable(cmd);
    sprintf(cmd, "%s/out", tmp);
    out = slurp(cmd, NULL);
    remove(cmd);
    free(cmd);
    free(q);
    free(qs);
    if (out == NULL)
        out = xstrdup("");
    err = strstr(out, ": error: ");
    if (status == 0 || err == NULL) {
        printf("    %s: checks without error\n", f->path);
        free(out);
        return;
    }
    /* back to the start of the error's line, and its two lines */
    while (err > out && err[-1] != '\n')
        err--;
    nl = strchr(err, '\n');
    if (nl != NULL && nl[1] != '\0') {
        char *nl2 = strchr(nl + 1, '\n');
        if (nl2 != NULL)
            nl2[0] = '\0';
    }
    printf("    %s\n", err);
    /* is it on a line that uses the name, or does it name one? */
    nnamed = 0;
    if (strncmp(err, f->path, plen) == 0 && err[plen] == ':')
        named[nnamed++] = atoi(err + plen + 1);
    nnamed += named_lines(strstr(err, ": error: "), named + nnamed, 16 - nnamed);
    if (strncmp(err, f->path, plen) != 0 || err[plen] != ':')
        nnamed = 0;                     /* the error is in another file */
    for (i = 0; i < nnamed && !is_use; i++)
        for (j = 0; j < nuses; j++)
            if (uses[j] == named[i])
                is_use = 1;
    if (is_use) {
        printf("      It is on a line that uses %s, or names one.  The notes in %s:\n", name,
               shown_path(lib->path));
        if (change_notes(lib->path, name, stdout) == 0)
            printf("      (none for %s: a change to it needs one, in the Changes banner at "
                   "the top)\n", name);
    }
    free(out);
}

void jp10_users(int argc, char **argv, const char *self, const char *builtin)
{
    const char *name;
    char **folders, *builtin_folder;
    int nfolders, check = 0, at = 2, i, k, found = 0, unread = 0;
    Files fs, libs;
    const char *tmp;

    if (argc > at && strcmp(argv[at], "--check") == 0) {
        check = 1;
        at++;
    }
    if (argc <= at)
        error_plain("jp10 users needs a name\nWrite it as: jp10 users [--check] NAME [FOLDER ...]");
    name = argv[at++];
    if (argc > at) {
        folders = argv + at;
        nfolders = argc - at;
    } else {
        static char *here[] = { "." };
        folders = here;
        nfolders = 1;
    }
    tmp = own_folder("users");
    memset(&fs, 0, sizeof fs);
    memset(&libs, 0, sizeof libs);
    find_files(&fs, folders, nfolders, tmp);
    builtin_folder = xstrdup(builtin);
    if (strlen(builtin_folder) > 1 && builtin_folder[strlen(builtin_folder) - 1] == '/')
        builtin_folder[strlen(builtin_folder) - 1] = '\0';
    find_files(&libs, &builtin_folder, 1, tmp);

    /* what could not be read: never left out in silence */
    for (i = 0; i < fs.nproblems; i++)
        printf("cannot read: %s\n", fs.problems[i]);
    for (i = 0; i < fs.n; i++)
        if (fs.f[i].text == NULL) {
            printf("cannot read %s: %s\n", fs.f[i].path, strerror(fs.f[i].err));
            unread++;
        }

    /* each library that declares the name, in the folders or with JP10 */
    for (k = 0; k < 2; k++) {
        Files *in = k == 0 ? &libs : &fs;

        for (i = 0; i < in->n; i++) {
            File *lib = &in->f[i];
            int line, j, nfiles = 0, nlines = 0, dup = 0;
            const char *kind;

            if (lib->text == NULL || lib->library == NULL || !declares(lib, name, &line, &kind))
                continue;
            /* the same library found twice (the folders hold lib/): once */
            if (k == 1)
                for (j = 0; j < libs.n; j++)
                    if (libs.f[j].text != NULL && strcmp(libs.f[j].text, lib->text) == 0)
                        dup = 1;
            if (dup)
                continue;
            found++;
            /* NAME_check.j10 is the library's --check build (chapter 6):
             * read in its place, by the same programs */
            {
                size_t pl = strlen(lib->path);

                if (pl > 10 && strcmp(lib->path + pl - 10, "_check.j10") == 0) {
                    printf("%s: a public %s of the %s library, %s line %d, which --check builds "
                           "read in place of %s.j10: the same uses\n", name, kind, lib->library,
                           shown_path(lib->path), line, lib->library);
                    continue;
                }
            }
            printf("%s: a public %s of the %s library, %s line %d\n", name, kind, lib->library,
                   shown_path(lib->path), line);
            for (j = 0; j < fs.n; j++) {
                File *f = &fs.f[j];
                int u, n, *lines, l;

                if (f->text == NULL || strcmp(f->text, lib->text) == 0)
                    continue;
                for (u = 0; u < f->nuses; u++)
                    if (strcmp(f->uses[u], lib->library) == 0
                        && uses_library(f, lib->library, lib, builtin))
                        break;
                if (u == f->nuses)
                    continue;
                lines = uses_in(f, name, &n);
                if (n == 0 && !check) {
                    free(lines);
                    continue;
                }
                if (n > 0)
                    nfiles++;
                for (l = 0; l < n; l++) {
                    char *t = line_text(f->text, lines[l]);
                    printf("  %s:%d:  %s\n", f->path, lines[l], t);
                    free(t);
                }
                nlines += n;
                if (check && n > 0)
                    check_one(self, f, lib, name, lines, n, tmp);
                free(lines);
            }
            printf("  %d line%s in %d file%s\n", nlines, nlines == 1 ? "" : "s", nfiles,
                   nfiles == 1 ? "" : "s");
        }
    }
    if (found == 0)
        error_plain("no library declares a public %s\n"
                    "jp10 users looks in the libraries that come with JP10 and in the folders "
                    "named.", name);
    exit(fs.nproblems > 0 || unread > 0 ? 1 : 0);
}

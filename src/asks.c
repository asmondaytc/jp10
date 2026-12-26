/*
 * asks.c - jp10 upgrade and jp10 asks (docs/papers/ask.md)
 *
 * jp10 upgrade FILE writes ask for the system calls in FILE, and the asks
 * lines its functions then need.  It is the one command that changes a file
 * somebody wrote, so nothing is written before the new text passed the
 * check, and the file is replaced whole or not at all.
 *
 * jp10 asks FILE shows everything a program may ask the kernel for.
 */
#define _XOPEN_SOURCE 700   /* realpath, fchown, fsync, fork */
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

#include "jp10.h"

/* ------------------------------------------------------------------ */
/* Text that grows                                                    */
/* ------------------------------------------------------------------ */

typedef struct {
    char *s;
    size_t n, room;
} Text;

static void add_bytes(Text *t, const char *p, size_t n)
{
    if (t->n + n + 1 > t->room) {
        t->room = (t->n + n + 1) * 2;
        t->s = xrealloc(t->s, t->room);
    }
    memcpy(t->s + t->n, p, n);
    t->n += n;
    t->s[t->n] = '\0';
}

static void add_text(Text *t, const char *p)
{
    add_bytes(t, p, strlen(p));
}

/* ------------------------------------------------------------------ */
/* jp10 upgrade: what changes                                         */
/* ------------------------------------------------------------------ */

/* A change, or a call that stays though it has a system call's name. */
typedef struct {
    size_t at;              /* where in the old text: a call's name, or a new line */
    const Stmt *call;       /* NULL for a new line */
    char *line;             /* the new line, without its end */
    int number;             /* the how many-th: two at one place keep their order */
} Change;

typedef struct {
    const Source *src;
    Change *list;
    int n;
} Changes;

static Change *new_change(Changes *c, size_t at)
{
    Change *one;

    c->list = xrealloc(c->list, (size_t)(c->n + 1) * sizeof *c->list);
    one = &c->list[c->n];
    memset(one, 0, sizeof *one);
    one->at = at;
    one->number = c->n++;
    return one;
}

static int by_place(const void *a, const void *b)
{
    const Change *x = a, *y = b;

    if (x->at != y->at)
        return x->at < y->at ? -1 : 1;
    return x->number < y->number ? -1 : 1;
}

static void find_calls(Changes *c, const Block *b);

static void find_calls_in_cond(Changes *c, const Cond *cond)
{
    int i;

    for (i = 0; i < 2; i++)
        if (cond->call[i] != NULL)
            find_calls(c, cond->call[i]);
    for (i = 0; i < cond->nkids; i++)
        find_calls_in_cond(c, cond->kids[i]);
}

static void find_calls(Changes *c, const Block *b)
{
    int i;

    for (i = 0; i < b->n; i++) {
        const Stmt *s = &b->stmts[i];

        if (s->kind == S_CALL && (s->was_call || s->took_over))
            new_change(c, s->callee_at)->call = s;
        if (s->cond != NULL)
            find_calls_in_cond(c, s->cond);
        find_calls(c, &s->body);
        find_calls(c, &s->other);
    }
}

static int by_name(const void *a, const void *b)
{
    return strcmp(*(const char *const *)a, *(const char *const *)b);
}

/* Where line LINE starts in the text; the first is 1. */
static size_t line_start(const Source *src, int line)
{
    size_t at = 0;

    while (line > 1 && at < src->size)
        if (src->text[at++] == '\n')
            line--;
    return at;
}

#define LINE_MOST 100       /* characters in an asks line */

/* The new asks lines of a function: below its last one, or below its
 * contract, and as far in.  1 when it gets one. */
static int new_lists(Changes *c, const Decl *d)
{
    int above = d->asks_line != 0 ? d->asks_line : d->last_line, n = 0, i;
    size_t from = line_start(c->src, above), at = line_start(c->src, above + 1);
    const char **names = xmalloc((size_t)d->nasks * sizeof *names + 1);
    Text t = { NULL, 0, 0 };
    size_t start;

    for (i = 0; i < d->nasks; i++)
        if (d->asks[i].line == 0)
            names[n++] = d->asks[i].name;
    if (n == 0) {
        free(names);
        return 0;
    }
    qsort(names, (size_t)n, sizeof *names, by_name);
    add_bytes(&t, c->src->text + from, strspn(c->src->text + from, " \t"));
    if (d->nlines == 0)
        add_text(&t, "    ");
    add_text(&t, "asks    ");
    start = t.n;
    for (i = 0; i < n; i++) {
        if (t.n > start && t.n + 2 + strlen(names[i]) > LINE_MOST) {
            new_change(c, at)->line = xstrdup(t.s);
            t.n = start;
        }
        if (t.n > start)
            add_text(&t, ", ");
        add_text(&t, names[i]);
    }
    new_change(c, at)->line = t.s;
    free(names);
    return 1;
}

/* ------------------------------------------------------------------ */
/* jp10 upgrade: the new text                                         */
/* ------------------------------------------------------------------ */

static void copy_part(Text *out, const Source *src, size_t from, size_t to, int *line)
{
    size_t i;

    for (i = from; i < to; i++)
        *line += src->text[i] == '\n';
    add_bytes(out, src->text + from, to - from);
}

/* The new text into OUT, and into SAID a line for each change, with its line
 * in the new text. */
static void change_text(const Changes *c, Text *out, Text *said)
{
    const Source *src = c->src;
    size_t done = 0;
    int line = 1, i;

    for (i = 0; i < c->n; i++) {
        const Change *one = &c->list[i];
        const Stmt *s = one->call;
        const char *word, *ask = "ask ";
        char where[40];
        size_t at = one->at;

        if (s == NULL) {
            copy_part(out, src, done, at, &line);
            done = at;
            add_text(out, one->line);
            add_text(out, at >= 2 && src->text[at - 2] == '\r' ? "\r\n" : "\n");
            snprintf(where, sizeof where, ":%d: new line: ", line++);
            add_text(said, src->path);
            add_text(said, where);
            add_text(said, one->line + strspn(one->line, " \t"));
            add_text(said, "\n");
            continue;
        }
        word = s->in_test ? "if " : !s->has_dest ? "call "
               : s->dest.kind == A_RESULT ? "return " : "mov ";
        if (s->was_call && word[0] == 'c') {
            /* the word call itself becomes ask */
            while (at > 0 && (src->text[at - 1] == ' ' || src->text[at - 1] == '\t'))
                at--;
            copy_part(out, src, done, at - 4, &line);
            add_text(out, "ask");
            done = at;
        }
        copy_part(out, src, done, one->at, &line);
        done = one->at;
        if (s->was_call && word[0] != 'c')
            add_text(out, ask);
        snprintf(where, sizeof where, ":%d: ", line);
        add_text(said, src->path);
        add_text(said, where);
        add_text(said, word);
        add_text(said, s->callee);
        if (s->took_over) {
            add_text(said, "(...) stays: ");
            add_text(said, s->callee);
            add_text(said, " is a function here\n");
            continue;
        }
        add_text(said, "(...) is now ");
        if (word[0] != 'c')
            add_text(said, word);
        add_text(said, ask);
        add_text(said, s->callee);
        add_text(said, "(...)\n");
    }
    copy_part(out, src, done, src->size, &line);
}

/* ------------------------------------------------------------------ */
/* jp10 upgrade: the check, and the file                              */
/* ------------------------------------------------------------------ */

static void cannot_check(void)
{
    error_plain("cannot start the check of the new text\nTry it again.");
}

/* The new text is checked by a copy of jp10 that has read nothing yet: it
 * waits for the text on a pipe, and ends with 0 when that passes. */
static pid_t start_checker(const char *path, int *to)
{
    Text t = { NULL, 0, 0 };
    char room[4096];
    ssize_t n;
    pid_t pid = -1;
    int ends[2], null;

    fflush(stdout);
    if (pipe(ends) == 0)
        pid = fork();
    if (pid < 0)
        cannot_check();
    if (pid > 0) {
        close(ends[0]);
        *to = ends[1];
        return pid;
    }
    close(ends[1]);
    while ((n = read(ends[0], room, sizeof room)) > 0)
        add_bytes(&t, room, (size_t)n);
    if (n < 0)
        _exit(1);
    if (t.n == 0)
        _exit(0);
    /* What it says is about lines that no file has. */
    null = open("/dev/null", O_WRONLY);
    if (null < 0 || dup2(null, 1) < 0 || dup2(null, 2) < 0)
        _exit(1);
    source_use_text(path, t.s);
    {
        Program *prog = read_program(path, NULL);

        check_program(prog);
        lower_program(prog);
    }
    _exit(0);
}

static int passes(pid_t pid, int to, const Text *t)
{
    void (*before)(int) = signal(SIGPIPE, SIG_IGN);
    size_t done = 0;
    int status;

    while (done < t->n) {
        ssize_t n = write(to, t->s + done, t->n - done);

        if (n < 0 && errno == EINTR)
            continue;
        if (n <= 0)
            break;
        done += (size_t)n;
    }
    close(to);
    signal(SIGPIPE, before);
    while (waitpid(pid, &status, 0) < 0)
        if (errno != EINTR)
            cannot_check();
    return done == t->n && status == 0;
}

/* The same permissions and owner as the old file, or fewer permissions when
 * the owner cannot be the same: as file_replace of lib/files.j10. */
static int same_access(int fd, const struct stat *st)
{
    mode_t mode = st->st_mode & 0xFFF;

    if (fchown(fd, st->st_uid, st->st_gid) != 0) {
        mode &= 0x1C7;                  /* rwx---rwx, and no set-user-id */
        mode |= (mode & 7) << 3;
    }
    return fchmod(fd, mode) == 0;
}

/* The steps of file_replace: a new file beside the old one, fsync, the
 * rename, and fsync of the folder.  0 when it cannot. */
static int replace_file(const char *path, const Text *t)
{
    char *target = realpath(path, NULL), *folder, *made, *slash;
    size_t done = 0;
    struct stat st;
    int fd, i, ok;

    if (target == NULL || stat(target, &st) != 0 || !S_ISREG(st.st_mode))
        return 0;
    /* a rename asks only for the folder: may the file be written? */
    fd = open(target, O_WRONLY);
    if (fd < 0)
        return 0;
    close(fd);
    folder = xstrdup(target);
    slash = strrchr(folder, '/');       /* realpath gives one */
    slash[1] = '\0';
    made = xmalloc(strlen(folder) + 40);
    catch_stops(NULL);
    for (i = 0, fd = -1; fd < 0 && i < 1000; i++) {
        sprintf(made, "%s.jp10-%019ld", folder, (long)getpid() * 1000 + i);
        hold_stop_signals(1);
        fd = open(made, O_WRONLY | O_CREAT | O_EXCL, 0600);
        if (fd >= 0)
            half_written(made);
        hold_stop_signals(0);
        if (fd < 0 && errno != EEXIST)
            return 0;
    }
    if (fd < 0)
        return 0;
    ok = same_access(fd, &st);
    while (ok && done < t->n) {
        ssize_t n = write(fd, t->s + done, t->n - done);

        if (n < 0 && errno == EINTR)
            continue;
        if (n <= 0)
            ok = 0;
        else
            done += (size_t)n;
    }
    if (ok && fsync(fd) != 0 && errno != EINVAL)    /* a file system that has none */
        ok = 0;
    if (close(fd) != 0)
        ok = 0;
    if (ok && rename(made, target) != 0)
        ok = 0;
    if (!ok)
        unlink(made);
    half_written(NULL);
    if (!ok)
        return 0;
    /* the folder too, so that the new name lasts; the file is whole either way */
    fd = open(folder, O_RDONLY);
    if (fd >= 0) {
        if (fsync(fd) != 0)
            errno = 0;
        close(fd);
    }
    return 1;
}

/* jp10 upgrade FILE */
void upgrade_file(const char *path)
{
    Changes c = { NULL, NULL, 0 };
    Text out = { NULL, 0, 0 }, said = { NULL, 0, 0 };
    int calls = 0, lines = 0, told = 0, to, i;
    pid_t pid = start_checker(path, &to);
    Program *prog = read_program(path, NULL);

    quiet_warnings();
    check_upgrade(prog);
    lower_program(prog);        /* what jp10 check finds there stops it too */

    c.src = prog->src;
    for (i = 0; i < prog->nfuncs; i++)
        find_calls(&c, &prog->funcs[i].body);
    for (i = 0; i < c.n; i++)
        calls += c.list[i].call->was_call;
    for (i = 0; i < prog->ndecls; i++) {
        const Decl *d = &prog->decls[i];

        if (d->lib != NULL || d->is_c || !new_lists(&c, d))
            continue;
        lines++;
        told |= prog->is_library && d->is_public;
    }
    if (c.n > 0)
        qsort(c.list, (size_t)c.n, sizeof *c.list, by_place);
    add_text(&out, "");
    add_text(&said, "");
    change_text(&c, &out, &said);
    if (calls + lines > 0) {
        if (!passes(pid, to, &out))
            error_plain("%s would not pass the check any more, so it was not changed\n"
                        "This is a bug in jp10.", path);
        if (!replace_file(path, &out))
            error_plain("cannot write %s\nCheck that you can write to that folder.", path);
        output_after(path);
    }
    fputs(said.s, stdout);
    printf("%s: ", path);
    if (calls + lines == 0)
        printf("nothing to change");
    if (calls > 0)
        printf("%d call%s ask now", calls, calls == 1 ? " is" : "s are");
    if (calls > 0 && lines > 0)
        printf(", and ");
    if (lines > 0)
        printf("%d function%s a new asks line", lines, lines == 1 ? " has" : "s have");
    putchar('\n');
    if (told)
        puts("    Programs that use it may need asks lines too: run jp10 upgrade on them.");
}

/* ------------------------------------------------------------------ */
/* jp10 asks                                                          */
/* ------------------------------------------------------------------ */

typedef struct {
    const Decl *call;           /* the system call */
    int *counts;                /* for each file: its places */
    int by_check;               /* what the tests of --check ask for */
} Count;

typedef struct {
    const Program *prog;
    const Program **files;      /* the program, and then its libraries */
    int nfiles;
    Count *list;
    int n;
    Text blind;                 /* the asm blocks it cannot see into */
} Counts;

static const Decl *system_call(const Program *p, const char *name)
{
    int i;

    for (i = 0; i < p->nsys; i++)
        if (strcmp(p->sys[i].name, name) == 0)
            return &p->sys[i];
    error_plain("internal error: jp10 asks met %s, which is no system call\n"
                "This is a bug in jp10.", name);
    return NULL;
}

static Count *count_of(Counts *c, const char *name)
{
    int i;

    for (i = 0; i < c->n; i++)
        if (strcmp(c->list[i].call->name, name) == 0)
            return &c->list[i];
    c->list = xrealloc(c->list, (size_t)(c->n + 1) * sizeof *c->list);
    c->list[c->n].call = system_call(c->prog, name);
    c->list[c->n].by_check = 0;
    c->list[c->n].counts = xmalloc((size_t)c->nfiles * sizeof(int));
    memset(c->list[c->n].counts, 0, (size_t)c->nfiles * sizeof(int));
    return &c->list[c->n++];
}

/* A file as a warning has it, but lib/print.j10 for one of lib/ */
static const char *file_shown(const Program *p)
{
    return is_builtin(p->src->path) ? shown_path(p->src->path) : p->src->path;
}

static void count_block(Counts *c, int file, const Block *b);

static void count_cond(Counts *c, int file, const Cond *cond)
{
    int i;

    for (i = 0; i < 2; i++)
        if (cond->call[i] != NULL)
            count_block(c, file, cond->call[i]);
    for (i = 0; i < cond->nkids; i++)
        count_cond(c, file, cond->kids[i]);
}

static int any_c(const Counts *c)
{
    int i;

    for (i = 0; i < c->nfiles; i++)
        if (c->files[i]->uses_c)
            return 1;
    return 0;
}

static void count_block(Counts *c, int file, const Block *b)
{
    int i, j;

    for (i = 0; i < b->n; i++) {
        const Stmt *s = &b->stmts[i];

        /* call exit is C's own where C is */
        if (s->kind == S_CALL && s->decl->is_syscall && (s->is_ask || !any_c(c)))
            count_of(c, s->decl->name)->counts[file]++;
        if (s->kind == S_ASM) {
            for (j = 0; j < s->asm_decl->nasks; j++)
                count_of(c, s->asm_decl->asks[j].name)->counts[file]++;
            if (s->asm_decl->nasks == 0 && has_syscall(s)) {
                char line[60];

                snprintf(line, sizeof line, ":%d, which has a syscall and no asks\n", s->line);
                add_text(&c->blind, "not seen: the asm block in ");
                add_text(&c->blind, file_shown(c->files[file]));
                add_text(&c->blind, line);
            }
        }
        if (s->cond != NULL)
            count_cond(c, file, s->cond);
        count_block(c, file, &s->body);
        count_block(c, file, &s->other);
    }
}

static int by_call(const void *a, const void *b)
{
    return strcmp(((const Count *)a)->call->name, ((const Count *)b)->call->name);
}

/* jp10 asks FILE: LOW is the program as it would be built */
void asks_report(const Program *prog, const Lowered *low, FILE *out)
{
    Counts c;
    int i, k, left = 0, first = 1;

    memset(&c, 0, sizeof c);
    c.prog = prog;
    c.nfiles = prog->nlibs + 1;
    c.files = xmalloc((size_t)c.nfiles * sizeof *c.files);
    c.files[0] = prog;
    for (k = 0; k < prog->nlibs; k++)
        c.files[k + 1] = prog->libs[k];
    for (k = 0; k < c.nfiles; k++)
        for (i = 0; i < c.files[k]->nfuncs; i++)
            if (k == 0 || c.files[k]->funcs[i].decl->reached)
                count_block(&c, k, &c.files[k]->funcs[i].body);
    if (low->checks) {          /* the message, in two parts, and the end */
        count_of(&c, "write")->by_check = 2;
        count_of(&c, "exit")->by_check = 1;
    }
    if (c.n > 0)
        qsort(c.list, (size_t)c.n, sizeof *c.list, by_call);
    for (i = 0; i < c.n; i++) {
        const char *between = "";

        fprintf(out, "%s %llu: ", c.list[i].call->name, c.list[i].call->number);
        for (k = 0; k < c.nfiles; k++)
            if (c.list[i].counts[k] > 0) {
                fprintf(out, "%s%d in %s", between, c.list[i].counts[k],
                        file_shown(c.files[k]));
                between = ", ";
            }
        if (c.list[i].by_check > 0)
            fprintf(out, "%s%d in --check", between, c.list[i].by_check);
        fputc('\n', out);
    }

    /* What it cannot see */
    for (k = 0; k < c.nfiles; k++)
        left += c.files[k]->is_library && c.files[k]->uses_c;
    if (left > 0) {
        fputs("not seen: what C asks for, in ", out);
        for (k = 0; k < c.nfiles; k++)
            if (c.files[k]->is_library && c.files[k]->uses_c) {
                left--;
                fprintf(out, "%s%s", first ? "" : left == 0 ? " and " : ", ", c.files[k]->name);
                first = 0;
            }
        fputs("\nnot seen: what C asks for before start and in exit\n", out);
    }
    if (c.blind.s != NULL)
        fputs(c.blind.s, out);
}

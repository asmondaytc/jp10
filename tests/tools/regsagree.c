/*
 * regsagree.c - check that jp10 regs agrees with the register check
 * (chapter 10).
 *
 *   regsagree [--every N] [--start S] [--alone N] [--part K N] JP10 OUT FILE...
 *
 * For every line of every FILE that jp10 regs says runs (a line holding
 * a statement or a closing }, inside a function), it makes a copy of the
 * program with one line put in before that line, and has jp10 check it
 * ("JP10 regs COPY 1", which checks as jp10 check does and also takes a
 * library file):
 *
 *   cmp 0, NAME      (ucomisd NAME, NAME for a decimal in a register, and
 *                    cmp 0, NAME as i64 for one on the stack) for every name of
 *                    every register, and every stack number: the check
 *                    must refuse it on that line exactly when jp10 regs
 *                    says NAME has no value there;
 *   je { }           (or the first jump regs lists): the check must
 *                    accept it exactly when regs says the flags are set
 *                    for that jump.
 *
 * Lines straight after fit are left out, because fit must be followed
 * by its jump, and those that begin with } else and go on after it, as in
 * } else if n = 1 {: what is put in before one stands in the branch above
 * (--paths, below, has them).  It prints how many it compared, or each disagreement, and
 * exits 1 if there was one.
 *
 * For speed, jp10 regs answers for every line of FILE in one run ("JP10
 * regs FILE"), and the copies are checked in one run too ("JP10 regs
 * --probes FILE", which reads FILE and its libraries once).  Every 50th
 * line is also asked on its own ("JP10 regs FILE LINE", as the editor
 * does), and its copies checked one run each, as a copy in a file of its
 * own: the two ways must agree.
 *
 * With --every N, only every Nth line that holds a statement, from the Sth
 * on (--start S, 1 if not given), and every 50th line (the quick run, make
 * check).  With --alone N, every Nth line is asked on its own and not every
 * 50th: in a very large file that costs more than all the rest.  --start
 * moves those lines too.  All N starts together are every statement.
 *
 * With --part K N, only the lines of part K of N, 1 to N: the parts
 * together are every line, each in one part.  A large file is compared in
 * parts at once that way.
 *
 * A file, a line and an answer may be of any length.  For each file it also
 * prints "file FILE COUNT LINES": what it compared there, and how many lines
 * it read, for whoever calls it to compare with the file.
 *
 *   regsagree --paths JP10 DIR COUNT
 *
 * compares "JP10 regs" with what tests/tools/pathcheck --regs worked out
 * its own way for DIR/path1.j10 ... pathCOUNT.j10, in DIR/pathN.regs: for
 * each line that starts a statement, whether it runs, whether each name
 * holds its value there, and which line's flags reach it, good for which
 * of je, jne, jl and jg.
 */
#define _POSIX_C_SOURCE 200809L    /* popen, strtok_r, getline */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static char **lines;
static int nlines, clines;
static const char *jp10, *out_dir;
static long compared, refusals, wrong;
static int every = 1;           /* --every N: only every Nth line (the quick run) */
static int start = 1;           /* --start S: and from which one on */
static int alone = 50;          /* --alone N: every Nth line on its own too */

static int part = 1, parts = 1;  /* --part K N */

/* Is LINE in this part?  Every 50th line costs more (see below), so those
 * are shared out as the others are, whatever N is. */
static int in_part(int line)
{
    return ((unsigned)line * 2654435761u >> 16) % (unsigned)parts == (unsigned)part - 1;
}

/* Is LINE asked on its own, and its copies checked one by one, too? */
static int is_alone(int line)
{
    return (line + start - 1) % alone == 0;
}

static char *dup(const char *s)
{
    char *d = malloc(strlen(s) + 1);

    if (d == NULL)
        exit(2);
    strcpy(d, s);
    return d;
}

/* A number of an option, from 1 to MOST */
static int number_of(const char *option, const char *text, int most)
{
    char *end;
    long n = strtol(text, &end, 10);

    if (*text == '\0' || *end != '\0' || n < 1 || n > most) {
        fprintf(stderr, "regsagree: %s takes a number from 1 to %d, not %s\n", option, most, text);
        exit(2);
    }
    return (int)n;
}

/* Run a command and keep what it prints; returns its exit status. */
static int capture(const char *cmd, char *buf, size_t size)
{
    FILE *p = popen(cmd, "r");
    size_t n = 0, got;
    int status;

    if (p == NULL)
        return -1;
    while (n + 1 < size && (got = fread(buf + n, 1, size - n - 1, p)) > 0)
        n += got;
    buf[n] = '\0';
    status = pclose(p);
    return status == -1 ? -1 : (status >> 8) & 0xFF;
}

/* Run a command and keep all it prints, however long */
static char *capture_all(const char *cmd, int *status)
{
    FILE *p = popen(cmd, "r");
    size_t n = 0, cap = 1 << 16, got;
    char *buf = malloc(cap);
    int st;

    if (p == NULL || buf == NULL)
        exit(2);
    while ((got = fread(buf + n, 1, cap - n - 1, p)) > 0) {
        n += got;
        if (n + 1 >= cap) {
            cap *= 2;
            buf = realloc(buf, cap);
            if (buf == NULL)
                exit(2);
        }
    }
    buf[n] = '\0';
    st = pclose(p);
    *status = st == -1 ? -1 : (st >> 8) & 0xFF;
    return buf;
}

/* The file being compared, and where its copy goes: in a folder of its
 * own under OUT, with a copy of every .j10 file of the file's folder, so
 * that a program finds the libraries of its own folder (stage 7).  Never
 * beside the file itself: a test stopped half way would leave the copy
 * there, in lib/ for a library. */
static const char *cur_file;
static char copy_path[1100];
static int ncopies;

static void set_copy_path(const char *file)
{
    const char *slash = strrchr(file, '/');
    int dir = slash != NULL ? (int)(slash - file + 1) : 0;
    char folder[1024], cmd[3000];

    cur_file = file;
    snprintf(folder, sizeof folder, "%s/copies/%d", out_dir, ++ncopies);
    snprintf(cmd, sizeof cmd, "mkdir -p '%s' && cp '%.*s'*.j10 '%s/'", folder, dir,
             dir > 0 ? file : "./", folder);
    if (dir == 0)
        snprintf(cmd, sizeof cmd, "mkdir -p '%s' && cp ./*.j10 '%s/'", folder, folder);
    if (system(cmd) != 0) {
        fprintf(stderr, "regsagree: cannot copy %s's folder into %s\n", file, folder);
        exit(2);
    }
    snprintf(copy_path, sizeof copy_path, "%s/regsagree-copy.j10", folder);
}

/* The copy with TEXT put in before line AT; does the check refuse that
 * line?  (Only an error on that very line counts.) */
static int refused_at(const char *text, int at)
{
    char path[1100], cmd[2400], out[8192], want[1200];
    FILE *f;
    int i;

    snprintf(path, sizeof path, "%s", copy_path);
    f = fopen(path, "w");
    if (f == NULL) {
        fprintf(stderr, "regsagree: cannot write %s\n", path);
        exit(2);
    }
    for (i = 0; i < nlines; i++) {
        if (i + 1 == at)
            fprintf(f, "%s\n", text);
        fputs(lines[i], f);
    }
    fclose(f);
    /* jp10 regs checks as jp10 check does, and reads a library too */
    snprintf(cmd, sizeof cmd, "%s regs '%s' 1 2>&1 >/dev/null", jp10, path);
    capture(cmd, out, sizeof out);
    snprintf(want, sizeof want, "%s:%d: error:", path, at);
    return strstr(out, want) != NULL;
}

/* The copies of one file, checked together by jp10 regs --probes */
typedef struct {
    int line, expect_refused;
    char *text, *what;
} Probe;

static Probe *probes;
static int nprobes, cprobes;

static void compare(const char *file, int line, const char *what, int expect_refused,
                    const char *text)
{
    (void)file;
    if (nprobes == cprobes) {
        cprobes = cprobes ? cprobes * 2 : 1024;
        probes = realloc(probes, sizeof *probes * (size_t)cprobes);
        if (probes == NULL)
            exit(2);
    }
    probes[nprobes].line = line;
    probes[nprobes].expect_refused = expect_refused;
    probes[nprobes].text = dup(text);
    probes[nprobes].what = dup(what);
    nprobes++;
}

/* Check every copy of the file at once, and every 50th line's copies one
 * by one as well */
static void run_probes(const char *file)
{
    char path[1200], cmd[3200], *out, *p;
    FILE *f;
    int k, status;

    snprintf(path, sizeof path, "%s.probes", copy_path);
    f = fopen(path, "w");
    if (f == NULL) {
        fprintf(stderr, "regsagree: cannot write %s\n", path);
        exit(2);
    }
    for (k = 0; k < nprobes; k++)
        fprintf(f, "%d\t%s\n", probes[k].line, probes[k].text);
    fclose(f);
    /* warnings go to standard error, and only the answers come out */
    snprintf(cmd, sizeof cmd, "%s regs --probes '%s' < '%s' 2> '%s.err'", jp10, file, path, path);
    out = capture_all(cmd, &status);
    p = out;
    for (k = 0; k < nprobes; k++) {
        Probe *q = &probes[k];
        int line, refused;
        char word[16];

        if (status != 0 || sscanf(p, "%d\t%15s", &line, word) != 2 || line != q->line) {
            wrong++;
            printf("%s: jp10 regs --probes did not answer for every copy:\n%.400s\n", file, out);
            break;
        }
        refused = strcmp(word, "refused") == 0;
        compared++;
        refusals += q->expect_refused;
        if (refused != q->expect_refused) {
            wrong++;
            printf("%s:%d: jp10 regs says %s, but the check %s \"%s\" there\n", file, q->line,
                   q->what, refused ? "refuses" : "accepts", q->text);
        }
        if (is_alone(q->line) && refused_at(q->text, q->line) != refused) {
            wrong++;
            printf("%s:%d: \"%s\" is %s by jp10 regs --probes, but not in a copy of its own\n",
                   file, q->line, q->text, refused ? "refused" : "accepted");
        }
        p = strchr(p, '\n');
        if (p == NULL)
            break;
        p++;
    }
    for (k = 0; k < nprobes; k++) {
        free(probes[k].text);
        free(probes[k].what);
    }
    nprobes = 0;
    free(out);
    remove(path);
    snprintf(cmd, sizeof cmd, "%s.err", path);
    remove(cmd);
}

/* What jp10 regs says before one line, from its "at" line to the next:
 * in the answer for every line, or the answer for one; NULL if none */
static char *block_of(const char *out, int line)
{
    char want[32];
    const char *at, *end;

    snprintf(want, sizeof want, "at\t%d\t", line);
    at = strncmp(out, want, strlen(want)) == 0 ? out : strstr(out, want);
    while (at != NULL && at != out && at[-1] != '\n')
        at = strstr(at + 1, want);
    if (at == NULL)
        return NULL;
    end = strstr(at + 1, "\nat\t");
    end = end != NULL ? end + 1 : at + strlen(at);
    {
        char *b = malloc((size_t)(end - at) + 1);

        if (b == NULL)
            exit(2);
        memcpy(b, at, (size_t)(end - at));
        b[end - at] = '\0';
        return b;
    }
}

/* A line that reads NAME and changes nothing but the flags.  One that took a
 * scratch register too (r11 or xmm15, for two places in memory) would be refused
 * for that one, in a function that doesn't list it. */
static void probe(char *text, size_t size, const char *name, const char *type, int on_stack)
{
    if (strcmp(type, "f64") == 0 && on_stack)
        snprintf(text, size, "cmp 0, %s as i64", name);
    else if (strcmp(type, "f32") == 0 && on_stack)
        snprintf(text, size, "cmp 0, %s as i32", name);
    else if (strcmp(type, "f64") == 0)
        snprintf(text, size, "ucomisd %s, %s", name, name);    /* a decimal (stage 8) */
    else if (strcmp(type, "f32") == 0)
        snprintf(text, size, "ucomiss %s, %s", name, name);
    else
        snprintf(text, size, "cmp 0, %s", name);
}

/* Where each line's "at" line begins in OUT, the answer for every line, found
 * in one pass: looking for each line from the beginning took two minutes for
 * a file of 44,000 lines.  NULL for a line it says nothing about. */
static const char **at_lines(const char *out)
{
    const char **where = calloc((size_t)nlines + 2, sizeof *where), *p = out;

    if (where == NULL)
        exit(2);
    while (p != NULL && *p != '\0') {
        if (strncmp(p, "at\t", 3) == 0) {
            long line = strtol(p + 3, NULL, 10);

            if (line >= 1 && line <= nlines && where[line] == NULL)
                where[line] = p;
        }
        p = strchr(p, '\n');
        if (p != NULL)
            p++;
    }
    return where;
}

static void one_file(const char *file)
{
    long before = compared;
    char *whole, *out = NULL, *buf = NULL;
    const char **where;
    size_t room = 0;
    int nstmt = 0;

    FILE *f = fopen(file, "r");
    int line;

    if (f == NULL) {
        fprintf(stderr, "regsagree: cannot read %s\n", file);
        exit(2);
    }
    while (nlines > 0)
        free(lines[--nlines]);
    while (getline(&buf, &room, f) > 0) {
        if (nlines == clines) {
            clines = clines ? clines * 2 : 4096;
            lines = realloc(lines, sizeof *lines * (size_t)clines);
            if (lines == NULL)
                exit(2);
        }
        lines[nlines++] = dup(buf);
    }
    if (ferror(f) || !feof(f)) {
        fprintf(stderr, "regsagree: cannot read all of %s\n", file);
        exit(2);
    }
    free(buf);
    fclose(f);
    set_copy_path(file);
    {
        char cmd[2048];
        int st;

        snprintf(cmd, sizeof cmd, "%s regs '%s' 2>/dev/null", jp10, file);
        whole = capture_all(cmd, &st);
        if (st != 0) {
            wrong++;
            printf("%s: jp10 regs for every line failed\n", file);
        }
    }

    where = at_lines(whole);
    for (line = 1; line <= nlines; line++) {
        char *p, *save, *blk;
        int at, found, fline;
        char func[256];

        blk = where[line] != NULL ? block_of(where[line], line) : NULL;
        if (is_alone(line) && in_part(line)) {
            /* asked on its own, as the editor does: the same answer */
            char cmd[2048], *one, *b1;
            int st;

            snprintf(cmd, sizeof cmd, "%s regs '%s' %d 2>/dev/null", jp10, file, line);
            one = capture_all(cmd, &st);
            b1 = block_of(one, line);
            free(one);
            if (st != 0 || (b1 == NULL) != (blk == NULL) || (b1 != NULL && strcmp(b1, blk) != 0)) {
                wrong++;
                printf("%s:%d: jp10 regs answers for this line on its own otherwise than for "
                       "every line\n", file, line);
            }
            free(b1);
        }
        if (blk == NULL)
            continue;       /* outside a function */
        free(out);
        out = blk;
        /* the "at" line, after the stackat and data lines */
        {
            const char *a = strncmp(out, "at\t", 3) == 0 ? out : strstr(out, "\nat\t");

            if (a == NULL)
                continue;   /* outside a function */
            if (*a == '\n')
                a++;
            if (sscanf(a, "at\t%d\t%255s\t%d\t%d", &at, func, &found, &fline) != 4)
                continue;
        }
        if (found != line || line == fline || strstr(out, "\nnever") != NULL)
            continue;       /* no statement here, or the function's first line */
        if (strstr(out, "\tfit\t") != NULL)
            continue;       /* straight after fit */
        {
            const char *s = lines[line - 1] + strspn(lines[line - 1], " \t");

            if (strncmp(s, "} else if ", 10) == 0
                || (strncmp(s, "} else { ", 9) == 0 && strchr("#\n", s[9 + strspn(s + 9, " \t")]) == NULL))
                continue;
        }
        if (nstmt++ % every != start - 1 && !is_alone(line))
            continue;       /* --every: the Sth statement, then every Nth */
        if (!in_part(line))
            continue;

        for (p = strtok_r(out, "\n", &save); p != NULL; p = strtok_r(NULL, "\n", &save)) {
            char kind[16], f1[256], f2[8192], f3[256], f4[256], f5[64];
            char text[600], what[700];
            int n = sscanf(p, "%15[^\t]\t%255[^\t]\t%8191[^\t]\t%255[^\t]\t%255[^\t]\t%63[^\t]",
                           kind, f1, f2, f3, f4, f5);

            if (n < 2)
                continue;
            if (strcmp(kind, "reg") == 0 && n < 6) {
                wrong++;
                printf("%s:%d: this line of jp10 regs cannot be read: %.200s\n", file, line, p);
                continue;
            }
            if (strcmp(kind, "reg") == 0) {
                /* reg REGISTER NAMES HOLDER TYPE STATE ... */
                char names[sizeof f2], *name, *s2;

                if (strcmp(f2, "-") == 0)
                    continue;
                snprintf(names, sizeof names, "%s", f2);
                for (name = strtok_r(names, "/", &s2); name != NULL;
                     name = strtok_r(NULL, "/", &s2)) {
                    int good = strcmp(f5, "good") == 0 && strcmp(f3, name) == 0;

                    probe(text, sizeof text, name, f4, 0);
                    snprintf(what, sizeof what, "%s (%s) is %s", name, f1,
                             good ? "good" : "not good");
                    compare(file, line, what, !good, text);
                }
            } else if (strcmp(kind, "stack") == 0) {
                /* stack NAME TYPE STATE ... */
                int good = strcmp(f3, "good") == 0;

                if (strchr(f2, '[') != NULL || (f2[0] >= 'A' && f2[0] <= 'Z'))
                    continue;   /* an array or a struct: not one value */
                probe(text, sizeof text, f1, f2, 1);
                snprintf(what, sizeof what, "%s on the stack is %s", f1, good ? "good" : "not good");
                compare(file, line, what, !good, text);
            } else if (strcmp(kind, "flags") == 0) {
                /* flags set LINE OP JUMPS, or flags none/destroyed/mixed */
                char jump[16] = "je";
                int set = strcmp(f1, "set") == 0;

                if (set) {
                    char *last = strrchr(p, '\t');

                    if (last != NULL && sscanf(last + 1, "%15s", jump) != 1)
                        strcpy(jump, "je");
                }
                snprintf(text, sizeof text, "%s { }", jump);
                snprintf(what, sizeof what, "the flags are %s", set ? "set for it" : f1);
                compare(file, line, what, !set, text);
            }
        }
    }
    run_probes(file);
    free(out);
    free(where);
    free(whole);
    /* a file with statements but nothing compared means the test went
     * blind, as it once did when jp10 regs added lines before "at" */
    remove(copy_path);
    printf("file %s %ld %d\n", file, compared - before, nlines);
    if (compared == before && parts == 1) {     /* (parts: whoever adds them up) */
        wrong++;
        printf("%s: nothing was compared\n", file);
    }
}

/* What jp10 regs says about one line, in pathcheck's words. */
static int regs_says(const char *out, int line, const char *name, char *says, size_t size)
{
    char want[32], *p, *copy, *save;
    const char *at;
    int found = 0;

    snprintf(want, sizeof want, "at\t%d\t", line);
    at = strstr(out, want);
    if (at == NULL || (at != out && at[-1] != '\n'))
        return 0;
    copy = dup(at);
    strtok_r(copy, "\n", &save);   /* the at line */
    snprintf(says, size, "not");
    for (p = strtok_r(NULL, "\n", &save); p != NULL && strncmp(p, "at\t", 3) != 0;
         p = strtok_r(NULL, "\n", &save)) {
        char kind[16], f1[64], f2[256], f3[64], f4[64], f5[64];
        int n = sscanf(p, "%15[^\t]\t%63[^\t]\t%255[^\t]\t%63[^\t]\t%63[^\t]\t%63[^\t]",
                       kind, f1, f2, f3, f4, f5);

        found = 1;
        if (strcmp(kind, "never") == 0) {
            snprintf(says, size, "never");
            break;
        }
        if (strcmp(name, "flags") == 0 && strcmp(kind, "flags") == 0) {
            static const char *const jumps[8] = { "je", "jne", "jl", "jg",
                                                  "ja", "jae", "jp", "jnp" };   /* as pathcheck */
            int mask = 0, j;
            char *tab = strrchr(p, '\t');

            if (strcmp(f1, "set") != 0) {
                snprintf(says, size, "none");
                break;
            }
            for (j = 0; j < 8; j++) {
                char *w, list[256], *s2;

                snprintf(list, sizeof list, "%s", tab + 1);
                for (w = strtok_r(list, " ", &s2); w != NULL; w = strtok_r(NULL, " ", &s2))
                    if (strcmp(w, jumps[j]) == 0)
                        mask |= 1 << j;
            }
            snprintf(says, size, "%s %d", f2, mask);
            break;
        }
        if (strcmp(kind, "reg") == 0 && n >= 6 && strcmp(f3, name) == 0
            && strcmp(f5, "good") == 0)
            snprintf(says, size, "good");
        if (strcmp(kind, "stack") == 0 && n >= 4 && strcmp(f1, name) == 0
            && strcmp(f3, "good") == 0)
            snprintf(says, size, "good");
    }
    free(copy);
    return found;
}

static int paths(int argc, char **argv)
{
    int count, k;

    if (argc != 5) {
        fprintf(stderr, "usage: regsagree --paths JP10 DIR COUNT\n");
        return 2;
    }
    jp10 = argv[2];
    count = atoi(argv[4]);
    for (k = 1; k <= count; k++) {
        static char out[1 << 21];
        char cmd[2048], path[1024], rline[512];
        FILE *want;

        snprintf(path, sizeof path, "%s/path%d.j10", argv[3], k);
        snprintf(cmd, sizeof cmd, "%s regs '%s' 2>&1", jp10, path);
        if (capture(cmd, out, sizeof out) != 0) {
            printf("%s: jp10 regs failed:\n%s", path, out);
            wrong++;
            continue;
        }
        snprintf(cmd, sizeof cmd, "%s/path%d.regs", argv[3], k);
        want = fopen(cmd, "r");
        if (want == NULL) {
            fprintf(stderr, "regsagree: cannot read %s\n", cmd);
            return 2;
        }
        while (fgets(rline, sizeof rline, want) != NULL) {
            char name[64], rest[128], says[300], expect[200];
            int line;

            if (sscanf(rline, "%d %63s %127[^\n]", &line, name, rest) < 2)
                continue;
            if (strcmp(name, "never") == 0) {
                snprintf(expect, sizeof expect, "never");
                snprintf(name, sizeof name, "-");
            } else {
                snprintf(expect, sizeof expect, "%s", rest);
            }
            compared++;
            if (!regs_says(out, line, name, says, sizeof says)) {
                snprintf(says, sizeof says, "nothing");
            }
            if (strcmp(expect, "never") == 0 ? strcmp(says, "never") != 0
                                             : strcmp(says, expect) != 0) {
                wrong++;
                if (wrong <= 40)
                    printf("%s:%d: %s: the paths say \"%s\", jp10 regs says \"%s\"\n",
                           path, line, name, expect, says);
            }
        }
        fclose(want);
    }
    printf("compared %ld, disagreed %ld\n", compared, wrong);
    return wrong > 0;
}

int main(int argc, char **argv)
{
    int i;

    if (argc >= 2 && strcmp(argv[1], "--paths") == 0)
        return paths(argc, argv);

    for (;;) {
        if (argc >= 3 && strcmp(argv[1], "--every") == 0) {
            every = number_of(argv[1], argv[2], 1000000);
        } else if (argc >= 3 && strcmp(argv[1], "--start") == 0) {
            start = number_of(argv[1], argv[2], 1000000);
        } else if (argc >= 3 && strcmp(argv[1], "--alone") == 0) {
            alone = number_of(argv[1], argv[2], 1000000);
        } else if (argc >= 4 && strcmp(argv[1], "--part") == 0) {
            parts = number_of(argv[1], argv[3], 1000000);
            part = number_of(argv[1], argv[2], parts);
            argc--;
            argv++;
        } else {
            break;
        }
        argc -= 2;
        argv += 2;
    }
    if (start > every) {
        fprintf(stderr, "regsagree: --start %d is above --every %d\n", start, every);
        return 2;
    }
    if (argc < 4) {
        fprintf(stderr, "usage: regsagree [--every N] [--start S] [--alone N] [--part K N] "
                        "JP10 OUT FILE...\n");
        return 2;
    }
    jp10 = argv[1];
    out_dir = argv[2];
    for (i = 3; i < argc; i++)
        one_file(argv[i]);
    printf("compared %ld (%ld where it has no value or the flags are not set), "
           "disagreed %ld\n", compared, refusals, wrong);
    return wrong > 0;
}

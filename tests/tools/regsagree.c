/*
 * regsagree.c - check that jp10 regs agrees with the register check
 * (chapter 10).
 *
 *   regsagree JP10 OUT FILE...
 *
 * For every line of every FILE that jp10 regs says runs (a line holding
 * a statement or a closing }, inside a function), it makes a copy of the
 * program with one line put in before that line, and has jp10 check it
 * ("JP10 regs COPY 1", which checks as jp10 check does and also takes a
 * library file):
 *
 *   cmp 0, NAME      (cmp NAME, NAME for a pointer, ucomisd NAME, NAME for
 *                    a decimal) for every name of
 *                    every register, and every stack number: the check
 *                    must refuse it on that line exactly when jp10 regs
 *                    says NAME has no value there;
 *   je { }           (or the first jump regs lists): the check must
 *                    accept it exactly when regs says the flags are set
 *                    for that jump.
 *
 * Lines straight after fit are left out, because fit must be followed
 * by its jump.  It prints how many it compared, or each disagreement, and
 * exits 1 if there was one.
 *
 *   regsagree --paths JP10 DIR COUNT
 *
 * compares "JP10 regs" with what tests/tools/pathcheck --regs worked out
 * its own way for DIR/path1.j10 ... pathCOUNT.j10, in DIR/pathN.regs: for
 * each line that starts a statement, whether it runs, whether each name
 * holds its value there, and which line's flags reach it, good for which
 * of je, jne, jl and jg.
 */
#define _POSIX_C_SOURCE 200809L    /* popen, strtok_r */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MAX_LINES 5000

static char *lines[MAX_LINES];
static int nlines;
static const char *jp10, *out_dir;
static long compared, refusals, wrong;

static char *dup(const char *s)
{
    char *d = malloc(strlen(s) + 1);

    if (d == NULL)
        exit(2);
    strcpy(d, s);
    return d;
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

static void compare(const char *file, int line, const char *what, int expect_refused,
                    const char *text)
{
    int refused = refused_at(text, line);

    compared++;
    refusals += expect_refused;
    if (refused != expect_refused) {
        wrong++;
        printf("%s:%d: jp10 regs says %s, but the check %s \"%s\" there\n", file, line, what,
               refused ? "refuses" : "accepts", text);
    }
}

/* A line that reads NAME and changes nothing but the flags. */
static void probe(char *text, size_t size, const char *name, const char *type)
{
    if (strchr(type, '*') != NULL)
        snprintf(text, size, "cmp %s, %s", name, name);
    else if (strcmp(type, "f64") == 0)
        snprintf(text, size, "ucomisd %s, %s", name, name);    /* a decimal (stage 8) */
    else if (strcmp(type, "f32") == 0)
        snprintf(text, size, "ucomiss %s, %s", name, name);
    else
        snprintf(text, size, "cmp 0, %s", name);
}

static void one_file(const char *file)
{
    long before = compared;

    FILE *f = fopen(file, "r");
    char buf[4096];
    int line;

    if (f == NULL) {
        fprintf(stderr, "regsagree: cannot read %s\n", file);
        exit(2);
    }
    nlines = 0;
    while (fgets(buf, sizeof buf, f) != NULL && nlines < MAX_LINES)
        lines[nlines++] = dup(buf);
    fclose(f);
    set_copy_path(file);

    for (line = 1; line <= nlines; line++) {
        char cmd[2048], out[16384], *p, *save;
        int at, found, fline;
        char func[256];

        snprintf(cmd, sizeof cmd, "%s regs '%s' %d 2>/dev/null", jp10, file, line);
        if (capture(cmd, out, sizeof out) != 0)
            continue;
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

        for (p = strtok_r(out, "\n", &save); p != NULL; p = strtok_r(NULL, "\n", &save)) {
            char kind[16], f1[256], f2[512], f3[256], f4[256], f5[64];
            char text[600], what[700];

            if (sscanf(p, "%15[^\t]\t%255[^\t]\t%511[^\t]\t%255[^\t]\t%255[^\t]\t%63[^\t]",
                       kind, f1, f2, f3, f4, f5) < 2)
                continue;
            if (strcmp(kind, "reg") == 0) {
                /* reg REGISTER NAMES HOLDER TYPE STATE ... */
                char names[512], *name, *s2;

                if (strcmp(f2, "-") == 0)
                    continue;
                snprintf(names, sizeof names, "%s", f2);
                for (name = strtok_r(names, "/", &s2); name != NULL;
                     name = strtok_r(NULL, "/", &s2)) {
                    int good = strcmp(f5, "good") == 0 && strcmp(f3, name) == 0;

                    probe(text, sizeof text, name, f4);
                    snprintf(what, sizeof what, "%s (%s) is %s", name, f1,
                             good ? "good" : "not good");
                    compare(file, line, what, !good, text);
                }
            } else if (strcmp(kind, "stack") == 0) {
                /* stack NAME TYPE STATE ... */
                int good = strcmp(f3, "good") == 0;

                if (strchr(f2, '[') != NULL || (f2[0] >= 'A' && f2[0] <= 'Z'))
                    continue;   /* an array or a struct: not one value */
                probe(text, sizeof text, f1, f2);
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
    /* a file with statements but nothing compared means the test went
     * blind, as it once did when jp10 regs added lines before "at" */
    remove(copy_path);
    if (compared == before) {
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

    if (argc < 4) {
        fprintf(stderr, "usage: regsagree JP10 OUT FILE...\n");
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

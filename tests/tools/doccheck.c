/*
 * doccheck.c - check the code in docs/ against programs that build
 * (chapter 10).
 *
 *   doccheck DOCS EXAMPLES OUT
 *
 * reads every fenced code block of the DOCS .md files (a fence that names
 * another language, such as ```text, is listed as "other" and not checked),
 * in the order of the names
 * given on standard input (one .md path to a line), and sorts each one:
 *
 *   skip      checked first: a block that only shows a form, holding "..."
 *             or a word in capitals that no program in EXAMPLES uses, such
 *             as NAME or TYPE.  Prints "skip DOC:LINE".
 *   program   a whole program, starting with "program NAME": written to
 *             OUT/NAME.j10, for the tests to build and run.  Prints
 *             "program DOC:LINE NAME".
 *   library   a whole library, starting with "library NAME" (stage 7):
 *             written to OUT/NAME.j10 too, where the programs that use it
 *             find it.  Prints "library DOC:LINE NAME".
 *   piece     anything else: every one of its lines must appear, in the
 *             same order and next to each other, in one of the programs
 *             EXAMPLES (their .j10 paths follow a line "--" on standard input),
 *             ignoring spaces at the start and end of each line.  Prints
 *             "piece DOC:LINE EXAMPLE", or "missing DOC:LINE" and exits 1
 *             at the end.
 *   wrong     a fence "```j10 wrong NAME" (docs/ai-start.md): lines that do
 *             not work, which must appear in the same way in the example
 *             .../wrong/NAME.j10 and in no other.  Prints "wrong DOC:LINE
 *             PATH", for the tests to see that it goes wrong as it says.
 *             Nothing else is ever looked for in those files.
 */
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MAX_LINES 4000
#define MAX_FILES 128

typedef struct {
    char *path;
    char *lines[MAX_LINES];
    int n;
} File;

static File examples[MAX_FILES];
static int nexamples;

static char *trim(char *s)
{
    char *e;

    while (*s == ' ' || *s == '\t')
        s++;
    e = s + strlen(s);
    while (e > s && (e[-1] == ' ' || e[-1] == '\t' || e[-1] == '\n' || e[-1] == '\r'))
        *--e = '\0';
    return s;
}

static char *dup(const char *s)
{
    char *d = malloc(strlen(s) + 1);

    if (d == NULL)
        exit(2);
    strcpy(d, s);
    return d;
}

static void load(File *f, const char *path)
{
    FILE *in = fopen(path, "r");
    char buf[4096];

    if (in == NULL) {
        fprintf(stderr, "doccheck: cannot read %s\n", path);
        exit(2);
    }
    f->path = dup(path);
    f->n = 0;
    while (fgets(buf, sizeof buf, in) != NULL && f->n < MAX_LINES)
        f->lines[f->n++] = dup(buf);
    fclose(in);
}

/* An example without its blank lines, which pieces leave out too. */
static void drop_blank_lines(File *f)
{
    int i, k = 0;

    for (i = 0; i < f->n; i++) {
        char copy[4096];

        snprintf(copy, sizeof copy, "%s", f->lines[i]);
        if (*trim(copy) != '\0')
            f->lines[k++] = f->lines[i];
    }
    f->n = k;
}

static int is_wrong(const File *e) { return strstr(e->path, "/wrong/") != NULL; }

/* Does the word appear as a whole word in any example? */
static int known_word(const char *w)
{
    int i, j;
    size_t n = strlen(w);

    for (i = 0; i < nexamples; i++)
        for (j = 0; j < examples[i].n; j++) {
            const char *p = is_wrong(&examples[i]) ? "" : examples[i].lines[j];

            while ((p = strstr(p, w)) != NULL) {
                int before = p > examples[i].lines[j] && (isalnum((unsigned char)p[-1]) || p[-1] == '_');
                int after = isalnum((unsigned char)p[n]) || p[n] == '_';

                if (!before && !after)
                    return 1;
                p += n;
            }
        }
    return 0;
}

/* The block being sorted: a capitals word it defines itself, as in
 * "const LAST = 100", is no placeholder. */
static char **cur_block;
static int cur_n;

static int defined_in_block(const char *w)
{
    int i;

    for (i = 0; i < cur_n; i++) {
        const char *at = strstr(cur_block[i], w);

        if (at == NULL)
            continue;
        at += strlen(w);
        while (*at == ' ')              /* names in a column */
            at++;
        if (*at == '=')
            return 1;
    }
    return 0;
}

/* Does a line show a form: "...", or a capitals word no example uses?
 * Words inside strings, characters and comments do not count. */
static int shows_form(const char *line)
{
    const char *p = line;

    if (strstr(line, "...") != NULL || strstr(line, "\xe2\x80\xa6") != NULL)
        return 1;
    while (*p != '\0') {
        if (*p == '#')
            return 0;
        if (*p == '"' || *p == '\'') {
            char q = *p++;

            while (*p != '\0' && *p != q) {
                if (*p == '\\' && p[1] != '\0')
                    p++;
                p++;
            }
            if (*p != '\0')
                p++;
            continue;
        }
        if (isalpha((unsigned char)*p) || *p == '_') {
            char word[128];
            int n = 0, caps = 1, letters = 0;

            while ((isalnum((unsigned char)*p) || *p == '_') && n < 127) {
                if (islower((unsigned char)*p))
                    caps = 0;
                if (isalpha((unsigned char)*p))
                    letters++;
                word[n++] = *p++;
            }
            word[n] = '\0';
            if (caps && letters > 0 && !known_word(word) && !defined_in_block(word))
                return 1;
            continue;
        }
        p++;
    }
    return 0;
}

/* Is the block, line by line, in example e? */
static int found_in(char **block, int n, const File *e)
{
    int start, k;

    for (start = 0; start + n <= e->n; start++) {
        for (k = 0; k < n; k++) {
            char a[4096], b[4096];

            snprintf(a, sizeof a, "%s", block[k]);
            snprintf(b, sizeof b, "%s", e->lines[start + k]);
            if (strcmp(trim(a), trim(b)) != 0)
                break;
        }
        if (k == n)
            return 1;
    }
    return 0;
}

int main(int argc, char **argv)
{
    char line[4096];
    char *docs[MAX_FILES];
    int ndocs = 0, missing = 0, d, i, in_examples = 0;

    if (argc != 4) {
        fprintf(stderr, "usage: doccheck DOCS EXAMPLES OUT  (file names on standard input)\n");
        return 2;
    }
    while (fgets(line, sizeof line, stdin) != NULL) {
        char *t = trim(line);

        if (strcmp(t, "--") == 0) {
            in_examples = 1;
            continue;
        }
        if (*t == '\0')
            continue;
        if (in_examples) {
            if (nexamples == MAX_FILES) {
                fprintf(stderr, "doccheck: more than %d examples\n", MAX_FILES);
                return 2;
            }
            load(&examples[nexamples], t);
            drop_blank_lines(&examples[nexamples++]);
        } else if (ndocs < MAX_FILES) {
            docs[ndocs++] = dup(t);
        }
    }

    for (d = 0; d < ndocs; d++) {
        static File doc;
        int l = 0;

        load(&doc, docs[d]);
        while (l < doc.n) {
            static char *block[MAX_LINES];
            char wrong[200] = "";
            int n = 0, first, form = 0, is_program = 0, is_library = 0;

            if (strncmp(doc.lines[l], "```", 3) != 0) {
                l++;
                continue;
            }
            /* A fence that names a language other than JP10 ("```text",
             * "```sh") is not JP10: listed, not checked. */
            {
                const char *lang = doc.lines[l] + 3;

                while (*lang == ' ')
                    lang++;
                if (*lang != '\0' && *lang != '\n' && strncmp(lang, "j10", 3) != 0) {
                    printf("other %s:%d\n", docs[d], l + 2);
                    for (l++; l < doc.n && strncmp(doc.lines[l], "```", 3) != 0; l++)
                        ;
                    l++;
                    continue;
                }
                {
                    char name[128];

                    if (sscanf(lang, "j10 wrong %127s", name) == 1)
                        snprintf(wrong, sizeof wrong, "/wrong/%s.j10", name);
                }
            }
            first = ++l + 1;        /* the block's first line, counted from 1 */
            while (l < doc.n && strncmp(doc.lines[l], "```", 3) != 0) {
                char copy[4096];
                char *t;

                snprintf(copy, sizeof copy, "%s", doc.lines[l]);
                t = trim(copy);
                if (*t != '\0') {
                    block[n++] = doc.lines[l];
                    if (n == 1 && strncmp(t, "program ", 8) == 0)
                        is_program = 1;
                    if (n == 1 && strncmp(t, "library ", 8) == 0)
                        is_library = 1;
                }
                l++;
            }
            l++;    /* the closing ``` */
            cur_block = block;
            cur_n = n;
            for (i = 0; i < n; i++)
                if (shows_form(block[i]))
                    form = 1;
            if (n == 0)
                continue;
            if (form && *wrong == '\0') {
                printf("skip %s:%d\n", docs[d], first);
            } else if (is_program || is_library) {
                char name[128], path[1024];
                FILE *out;
                int k;

                sscanf(trim(dup(block[0])) + 8, "%127s", name);
                snprintf(path, sizeof path, "%s/%s.j10", argv[3], name);
                out = fopen(path, "w");
                if (out == NULL) {
                    fprintf(stderr, "doccheck: cannot write %s\n", path);
                    return 2;
                }
                /* Every line of the block, blank ones too. */
                for (k = first - 1; k < doc.n && strncmp(doc.lines[k], "```", 3) != 0; k++)
                    fputs(doc.lines[k], out);
                fclose(out);
                printf("%s %s:%d %s\n", is_program ? "program" : "library", docs[d], first,
                       name);
            } else {
                for (i = 0; i < nexamples; i++)
                    if ((*wrong != '\0' ? strstr(examples[i].path, wrong) != NULL : !is_wrong(&examples[i]))
                        && found_in(block, n, &examples[i]))
                        break;
                if (i < nexamples) {
                    printf("%s %s:%d %s\n", *wrong != '\0' ? "wrong" : "piece", docs[d], first, examples[i].path);
                } else {
                    printf("missing %s:%d\n", docs[d], first);
                    missing++;
                }
            }
        }
    }
    (void)argv[1];
    (void)argv[2];
    return missing > 0;
}

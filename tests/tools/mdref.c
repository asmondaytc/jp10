/*
 * mdref.c - a referee for mdshow: tables, math, code and backslashes (stage 11).
 *
 *   mdref FILE                         the file as HTML, as mdshow --html
 *   mdref --random MDSHOW OUT COUNT SEED
 *                                      COUNT random documents, both ways
 *
 * cmark knows no tables and no math, so these are read a second time here, by
 * the rules in docs/gtk.md and not by markdown.j10's way of doing it: whole
 * strings are cut and copied, and no place is ever counted.  It knows
 * paragraphs, tables, math, code between backticks, and backslashes; a random
 * document has nothing else in it.
 */
#define _POSIX_C_SOURCE 200809L

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>

#define MOST 65536

static char out[MOST * 8];
static size_t outn;

static void put(const char *s)
{
    size_t n = strlen(s);

    if (outn + n >= sizeof out)
        exit(3);
    memcpy(out + outn, s, n + 1);
    outn += n;
}

static void put_char(char c)
{
    char one[2];

    one[0] = c;
    one[1] = '\0';
    put(c == '&' ? "&amp;" : c == '<' ? "&lt;" : c == '>' ? "&gt;" : c == '"' ? "&quot;" : one);
}

static int is_space(char c)
{
    return c == ' ' || c == '\t' || c == '\n';
}

/* A copy of n bytes without the spaces around them */
static char *trimmed(const char *s, size_t n)
{
    char *t;

    while (n > 0 && is_space(s[0]))
        s++, n--;
    while (n > 0 && is_space(s[n - 1]))
        n--;
    t = malloc(n + 1);
    if (t == NULL)
        exit(3);
    memcpy(t, s, n);
    t[n] = '\0';
    return t;
}

/* The next MARK in s that has no backslash before it, or NULL */
static char *find_plain(char *s, const char *mark)
{
    while (*s != '\0') {
        if (strncmp(s, mark, strlen(mark)) == 0)
            return s;
        s += s[0] == '\\' && s[1] != '\0' ? 2 : 1;
    }
    return NULL;
}

/* The backticks at s start code when as many stand by themselves further on:
 * what follows the code, or NULL. */
static char *after_code(char *s)
{
    size_t n = strspn(s, "`"), k;

    for (s += n; (s = strchr(s, '`')) != NULL; s += k) {
        k = strspn(s, "`");
        if (k == n)
            return s + n;
    }
    return NULL;
}

/* The next $ or $$ that has no backslash before it and is not in code */
static char *find_dollar(char *s, const char *mark)
{
    while (*s != '\0') {
        if (*s == '`') {
            char *past = after_code(s);

            s = past != NULL ? past : s + strspn(s, "`");
            continue;
        }
        if (strncmp(s, mark, strlen(mark)) == 0)
            return s;
        s += s[0] == '\\' && s[1] != '\0' ? 2 : 1;
    }
    return NULL;
}

/* ---- the text of a paragraph or a cell ---- */

static void math(char *from, char *upto, int in_cell)
{
    put("<span class=\"math\">");
    for (; from < upto; from++)
        if (!(in_cell && from[0] == '\\' && from[1] == '|'))
            put_char(*from);
    put("</span>");
}

static void text(char *s, int in_cell)
{
    while (*s != '\0') {
        if (*s == '\\' && s[1] != '\0' && strchr("!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~", s[1])) {
            put_char(s[1]);
            s += 2;
        } else if (*s == '`') {
            size_t n = strspn(s, "`");
            char *p = after_code(s), *end = p == NULL ? NULL : p - n;

            if (end == NULL) {
                while (n-- > 0)
                    put_char(*s++);
                continue;
            }
            p = s + n;
            s = end + n;
            if (is_space(p[0]) && is_space(end[-1]) && p[0] != '\t' && end[-1] != '\t'
                && strspn(p, " \n") < (size_t)(end - p))
                p++, end--;
            put("<code>");
            for (; p < end; p++)
                if (!(in_cell && p[0] == '\\' && p[1] == '|'))
                    put_char(*p == '\n' ? ' ' : *p);
            put("</code>");
        } else if (s[0] == '$' && s[1] == '$') {
            char *end = find_dollar(s + 2, "$$");

            if (end == NULL || strspn(s + 2, " \t\n") >= (size_t)(end - s - 2)) {
                put("$$");
                s += 2;
            } else {
                math(s + 2, end, in_cell);
                s = end + 2;
            }
        } else if (s[0] == '$') {
            char *end = find_dollar(s + 1, "$");

            if (end == NULL || is_space(s[1]) || is_space(end[-1])
                || (end[1] >= '0' && end[1] <= '9')) {
                put("$");
                s++;
            } else {
                math(s + 1, end, in_cell);
                s = end + 1;
            }
        } else if (is_space(*s)) {          /* none is shown before a line's end */
            size_t n = strspn(s, " \t");

            if (s[n] == '\n')
                s += n;
            put_char(*s++);
        } else {
            put_char(*s++);
        }
    }
}

/* ---- tables ---- */

struct row {
    int n;
    char *cell[256];
};

static struct row cut(const char *line)
{
    struct row r;
    char *whole = trimmed(line, strlen(line)), *s = whole, *bar;

    r.n = 0;
    if (*s == '|')
        s++;
    while (r.n < 255 && (bar = find_plain(s, "|")) != NULL) {
        r.cell[r.n++] = trimmed(s, (size_t)(bar - s));
        s = bar + 1;
        if (*s == '\0') {                   /* the outer bar at the end */
            free(whole);
            return r;
        }
    }
    r.cell[r.n++] = trimmed(s, strlen(s));
    free(whole);
    return r;
}

static void drop(struct row *r)
{
    while (r->n > 0)
        free(r->cell[--r->n]);
}

/* What stands on a line of dashes: 0 nothing, 1 left, 2 right, 3 both; -1: no such line */
static int side_of(const char *cell)
{
    size_t n = strlen(cell), dashes;
    int left = cell[0] == ':', right;

    dashes = strspn(cell + left, "-");
    right = cell[left + dashes] == ':';
    return dashes > 0 && left + dashes + right == n ? left + 2 * right : -1;
}

static void put_row(struct row *r, int cols, const int *side, const char *kind)
{
    static const char *const names[] = {
        "", " align=\"left\"", " align=\"right\"", " align=\"center\""
    };
    int i;

    put("<tr>");
    for (i = 0; i < r->n && i < cols; i++) {
        put("<"), put(kind), put(names[side[i]]), put(">");
        text(r->cell[i], 1);
        put("</"), put(kind), put(">");
    }
    put("</tr>\n");
}

/* ---- the lines ---- */

static char para[MOST];                     /* the paragraph so far, its lines joined */

static void end_paragraph(void)
{
    char *t = trimmed(para, strlen(para));

    if (*t != '\0') {
        put("<p>");
        text(t, 0);
        put("</p>\n");
    }
    para[0] = '\0';
    free(t);
}

/* $$ at the start of a line: math, when the next $$ ends its line, comes
 * before a blank line and has something in front of it; and when no code of
 * the paragraph above goes on in it.  What follows it, or NULL. */
static char *math_block(char *s)
{
    char *part, *end, *line, *p = s + strspn(s, " \t");
    size_t n = 0;

    if (p[0] != '$' || p[1] != '$')
        return NULL;
    while (p[n] != '\0') {                  /* as far as a blank line */
        size_t k = strcspn(p + n, "\n");

        if (strspn(p + n, " \t") == k)
            break;
        n += k + (p[n + k] == '\n');
    }
    part = malloc(n + 1);
    if (part == NULL)
        exit(3);
    memcpy(part, p, n);
    part[n] = '\0';
    if (para[0] != '\0') {
        static char both[2 * MOST];
        size_t above = strlen(para) + 1;
        char *q = both;

        sprintf(both, "%s\n%s", para, part);
        while (q < both + above)
            if (*q == '`')
                q = after_code(q) != NULL ? after_code(q) : q + strspn(q, "`");
            else
                q += *q == '\\' ? 2 : 1;
        if (q > both + above) {
            free(part);
            return NULL;
        }
    }
    end = find_dollar(part + 2, "$$");
    if (end == NULL || strspn(part + 2, " \t\n") >= (size_t)(end - part - 2)
        || (end[2 + strspn(end + 2, " \t")] != '\n' && end[2 + strspn(end + 2, " \t")] != '\0')) {
        free(part);
        return NULL;
    }
    end_paragraph();
    p += (end - part) + 2;
    p += strcspn(p, "\n");
    *end = '\0';
    put("<div class=\"math\">");
    for (line = strtok(part + 2, "\n"); line != NULL; line = strtok(NULL, "\n"))
        if (line[strspn(line, " \t")] != '\0') {
            for (; *line != '\0'; line++)
                put_char(*line);
            put("\n");
        }
    put("</div>\n");
    free(part);
    return *p == '\n' ? p + 1 : p;
}

static void read_all(char *s)
{
    int cols = 0, side[256], i;             /* cols: above 0 in a table */

    outn = 0;
    out[0] = para[0] = '\0';
    while (*s != '\0') {
        size_t n = strcspn(s, "\n");
        char line[MOST], *after = s + n + (s[n] == '\n'), *past, *last;
        struct row r;

        memcpy(line, s, n);
        line[n] = '\0';
        s = after;
        if (line[strspn(line, " \t")] == '\0') {
            end_paragraph();
            if (cols > 0)
                put("</table>\n");
            cols = 0;
            continue;
        }
        if (line[strspn(line, " ")] == '$') {
            size_t keep = outn;

            /* a table ends before the math, if it is math */
            if (cols > 0)
                put("</table>\n");
            past = math_block(after - n - (after[-1] == '\n'));
            if (past != NULL) {
                cols = 0;
                s = past;
                continue;
            }
            outn = keep;
            out[outn] = '\0';
        }
        r = cut(line);
        if (cols > 0) {
            put_row(&r, cols, side, "td");
            drop(&r);
            continue;
        }
        /* dashes under the last line of a paragraph, as many as its cells */
        last = strrchr(para, '\n');
        last = last == NULL ? para : last + 1;
        for (i = 0; i < r.n && (side[i] = side_of(r.cell[i])) >= 0; i++)
            ;
        if (para[0] != '\0' && i == r.n && strpbrk(line, "|:") != NULL) {
            struct row top = cut(last);

            if (top.n == r.n) {
                *last = '\0';
                end_paragraph();
                cols = r.n;
                put("<table>\n");
                put_row(&top, cols, side, "th");
            }
            drop(&top);
        }
        drop(&r);
        if (cols == 0) {
            if (para[0] != '\0')
                strcat(para, "\n");
            strcat(para, line + strspn(line, " \t"));
        }
    }
    end_paragraph();
    if (cols > 0)
        put("</table>\n");
}

/* ---- random documents ---- */

static unsigned long long state;
static char doc[MOST];

static unsigned rnd(unsigned n)
{
    state ^= state << 13;
    state ^= state >> 7;
    state ^= state << 17;
    return (unsigned)((state >> 11) % n);
}

static const char *word(void)
{
    static const char *const words[] = {
        "a", "b", "x y", "1", "5", " ", " ", "$", "$", "$", "$$", "`", "`", "``", "|", "\\|",
        "\\$", "\\\\", "\\`", "\\", "é", "<", "&", "x^2", "-", ":", "  ", "\\a", "$$$", ".", "\""
    };

    return words[rnd(sizeof words / sizeof words[0])];
}

static void words(int most)
{
    int k;

    for (k = (int)rnd((unsigned)most); k > 0; k--)
        strcat(doc, word());
}

static void make(void)
{
    int blocks = 1 + (int)rnd(4), i, k, cols;

    doc[0] = '\0';
    for (i = 0; i < blocks; i++) {
        switch (rnd(3)) {
        case 0:
            for (k = 1 + (int)rnd(3); k > 0; k--) {
                words(9);
                strcat(doc, "\n");
            }
            break;
        case 1:
            cols = 1 + (int)rnd(3);
            if (rnd(5) == 0)
                strcat(doc, "over it\n");
            if (rnd(2))
                strcat(doc, "|");
            for (k = 0; k < cols; k++)
                strcat(doc, k > 0 ? "|" : ""), strcat(doc, rnd(3) ? " a " : word());
            strcat(doc, rnd(2) ? "|\n" : "\n");
            strcat(doc, rnd(3) ? "|" : "");
            for (k = rnd(9) ? 0 : 1; k < cols; k++)
                strcat(doc, rnd(2) ? ":" : ""), strcat(doc, rnd(2) ? "-" : "---"),
                    strcat(doc, rnd(2) ? ":" : ""), strcat(doc, rnd(2) ? "|" : " | ");
            strcat(doc, "\n");
            for (k = (int)rnd(4); k > 0; k--) {
                strcat(doc, rnd(2) ? "|" : "");
                words(10);
                strcat(doc, "\n");
            }
            break;
        default:
            strcat(doc, rnd(4) ? "$$" : "  $$");
            strcat(doc, rnd(2) ? "\n" : "");
            for (k = (int)rnd(3); k > 0; k--) {
                words(6);
                strcat(doc, "\n");
            }
            strcat(doc, rnd(5) ? "$$" : "a$$ ");
            strcat(doc, rnd(6) ? "\n" : " b\n");
        }
        if (rnd(3))
            strcat(doc, "\n");
    }
    if (rnd(3) == 0)
        doc[strlen(doc) - 1] = '\0';
}

/* 1. and a space or the end of the line: the start of a list */
static int number_mark(const char *s)
{
    size_t n = strspn(s, "0123456789");

    return n > 0 && s[n] == '.' && (s[n + 1] == '\0' || is_space(s[n + 1]));
}

/* Has it a line that starts something else: a list, a rule, code? */
static int something_else(const char *s)
{
    while (*s != '\0') {
        size_t n = strcspn(s, "\n"), sp = strspn(s, " ");

        if (sp >= 4 || strncmp(s + sp, "```", 3) == 0 || strncmp(s + sp, "- ", 2) == 0
            || strncmp(s + sp, "-\n", 2) == 0 || strcmp(s + sp, "-") == 0
            || number_mark(s + sp)
            || (n > 0 && strspn(s, "- ") >= n && strchr(s, '-') < s + n))
            return 1;
        s += n + (s[n] == '\n');
    }
    return 0;
}

static int random_ones(char **argv)
{
    long want = atol(argv[4]), i, agreed = 0, tables = 0, maths = 0, differ = 0;

    state = strtoull(argv[5], NULL, 10) * 0x9E3779B97F4A7C15ull + 88172645463325252ull;
    for (i = 0; agreed + differ < want && differ < 5; i++) {
        static char ours[sizeof out];
        char file[600], cmd[1400];
        size_t n;
        int st;
        FILE *f;

        do
            make();
        while (something_else(doc));
        snprintf(file, sizeof file, "%s/ref%ld.md", argv[3], i);
        f = fopen(file, "wb");
        if (f == NULL || fputs(doc, f) == EOF || fclose(f) != 0) {
            fprintf(stderr, "mdref: cannot write %s\n", file);
            return 2;
        }
        snprintf(cmd, sizeof cmd, "exec '%s' --html '%s'", argv[2], file);
        f = popen(cmd, "r");
        if (f == NULL)
            return 2;
        n = fread(ours, 1, sizeof ours - 1, f);
        ours[n] = '\0';
        st = pclose(f);
        read_all(doc);
        if (st != 0 || strcmp(ours, out) != 0) {
            differ++;
            printf("%s: ", file);
            if (st != 0)
                printf("mdshow's status is %d\n", WIFEXITED(st) ? WEXITSTATUS(st) : -WTERMSIG(st));
            else
                printf("differs\n");
        } else {
            agreed++;
            tables += strstr(out, "<table>") != NULL;
            maths += strstr(out, "\"math\"") != NULL;
            remove(file);
        }
    }
    printf("%ld documents agree, %ld with a table and %ld with math; %ld differ\n", agreed, tables,
           maths, differ);
    return differ > 0;
}

int main(int argc, char **argv)
{
    FILE *f;
    size_t n;

    if (argc == 6 && strcmp(argv[1], "--random") == 0)
        return random_ones(argv);
    if (argc != 2 || (f = fopen(argv[1], "rb")) == NULL) {
        fprintf(stderr, "usage: mdref FILE | mdref --random MDSHOW OUT COUNT SEED\n");
        return 2;
    }
    n = fread(doc, 1, sizeof doc - 1, f);
    doc[n] = '\0';
    fclose(f);
    read_all(doc);
    fputs(out, stdout);
    return 0;
}

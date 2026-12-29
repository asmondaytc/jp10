/*
 * mdagree.c - random markdown, read by mdshow and by cmark (stage 11).
 *
 *   mdagree MDSHOW OUT COUNT SEED
 *
 * Makes COUNT documents and compares mdshow --html with cmark's HTML, byte
 * for byte.  Lines are made of block marks and inline marks put together
 * with no plan, so most documents are ones no person would write.  mdshow
 * leaves some of CommonMark as plain text (docs/history.md, stage 11): a document in which
 * cmark finds one of those (its XML says so) is left out, and another is
 * made in its place.  cmark 0.30.2 is wrong now and then: it pairs some runs
 * of * and _ as it should not, and keeps spaces at the start of a line that
 * goes on without its >.  So where the two differ, pandoc's own reader of
 * CommonMark is asked, and mdshow must agree with it.  Prints how many agreed and how many were left out;
 * the files of a document that differs stay in OUT.
 */
#define _POSIX_C_SOURCE 200809L

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>

static unsigned long long state;
static char doc[1 << 16];
static size_t len;

static unsigned rnd(unsigned n)
{
    state ^= state << 13;
    state ^= state >> 7;
    state ^= state << 17;
    return (unsigned)((state >> 11) % n);
}

static void add(const char *s)
{
    size_t n = strlen(s);

    if (len + n + 1 < sizeof doc) {
        memcpy(doc + len, s, n);
        len += n;
    }
}

#define PICK(list) list[rnd(sizeof list / sizeof list[0])]

static const char *const block_marks[] = {
    "> ", ">", "- ", "- ", "* ", "+ ", "-", "1. ", "2. ", "1) ", "10. ", "123456789. ", "1.",
    " ", "  ", "  ", "   ", "    ", "      ", "\t", "# ", "## ", "###### ", "#", "####### ",
    "```", "~~~", "````", "``` c", "~~~ a b", "***", "- - -", "---", "___", "* * *", "-  ",
    "-     ", "1.  "
};
static const char *const inline_marks[] = {
    "a", "b", "word", "two words", " ", " ", " ", "1", ".", ",", "*", "*", "*", "**", "**",
    "***", "_", "_", "__", "___", "****", "`", "`", "``", "```", "[", "[", "]", "](", "](u)",
    "](/a_b*c)", "](a b)", "](a(b)c)", "](a\\)b)", "]( u )", "]()", ")", "(", "\\*", "\\_",
    "\\[", "\\]", "\\\\", "\\`", "\\a", "\\", "é", "“", "”", "。", "中", "\xc2\xa0", "-", "+",
    "#", " #", "~", "'", ":", "x*y", "x_y", ">", "=", "\\#", "%", "{", "}"
};

static void make(void)
{
    unsigned lines = 1 + rnd(9), i, k;
    int only_inline = rnd(4) == 0;

    len = 0;
    for (i = 0; i < lines; i++) {
        size_t from = len;

        if (rnd(5) == 0) {
            add(rnd(8) ? "\n" : "  \n");
            continue;
        }
        if (!only_inline)
            for (k = rnd(4); k > 0; k--)
                add(PICK(block_marks));
        for (k = rnd(only_inline ? 14 : 6); k > 0; k--)
            add(PICK(inline_marks));
        /* two spaces or a \ at the end break the line: not known to mdshow */
        while (len > from && (doc[len - 1] == ' ' || doc[len - 1] == '\\' || doc[len - 1] == '\t'))
            len--;
        if (rnd(12) == 0)
            add(" ");
        if (i + 1 < lines || rnd(4))
            add(rnd(40) ? "\n" : "\r\n");
    }
    doc[len] = '\0';
}

static char *output_of(const char *cmd, int *status)
{
    FILE *f = popen(cmd, "r");
    char *buf = NULL;
    size_t n = 0, room = 0, got;

    if (f == NULL)
        return NULL;
    do {
        if (room - n < 65536) {
            room = room * 2 + 131072;
            buf = realloc(buf, room);
            if (buf == NULL)
                exit(2);
        }
        got = fread(buf + n, 1, room - n - 1, f);
        n += got;
    } while (got > 0);
    buf[n] = '\0';
    *status = pclose(f);
    return buf;
}

/* The byte of the document at LINE:COLUMN, from 1 */
static char byte_at(int line, int column)
{
    const char *p = doc;

    while (--line > 0 && (p = strchr(p, '\n')) != NULL)
        p++;
    return p == NULL ? 0 : p[column - 1];
}

/* What pandoc makes of the HTML of a command: written its way */
static char *by_pandoc(const char *command)
{
    char cmd[2600];
    int st;

    snprintf(cmd, sizeof cmd, "%s | pandoc -p -f html-auto_identifiers -t html --wrap=preserve",
             command);
    return output_of(cmd, &st);
}

/* Does pandoc read FILE as mdshow does? */
static int same_as_pandoc(const char *mdshow, const char *file)
{
    char cmd[2000];
    char *theirs, *ours;
    int same;

    snprintf(cmd, sizeof cmd, "pandoc -p -f commonmark -t html --no-highlight --wrap=preserve '%s' "
             "2> /dev/null | sed 's/ type=\"1\"//'", file);
    theirs = by_pandoc(cmd);
    snprintf(cmd, sizeof cmd, "'%s' --html '%s'", mdshow, file);
    ours = by_pandoc(cmd);
    same = theirs[0] != '\0' && strcmp(theirs, ours) == 0;
    free(theirs);
    free(ours);
    return same;
}

/* cmark and mdshow differ: does pandoc read the document as mdshow does?
 * pandoc does not take ( u ) as an address, and takes a line of ``` with a \`
 * in it as the start of code.  So if it does not, all three get a copy with
 * (u) there, one with x`, and one with both.  If cmark and mdshow agree about
 * a copy, what they do not agree about may be the very thing that was changed,
 * and that copy says nothing. */
static int pandoc_agrees(const char *mdshow, const char *file)
{
    static const char *const changes[] = {
        "-e 's/( u )/(u)/g'", "-e 's/\\\\`/x`/g'", "-e 's/( u )/(u)/g' -e 's/\\\\`/x`/g'"
    };
    char cmd[2000], copy[640];
    int k, st, st2, same = same_as_pandoc(mdshow, file);

    snprintf(copy, sizeof copy, "%s.copy", file);
    for (k = 0; k < 3 && !same; k++) {
        char *ours, *of_cmark;

        snprintf(cmd, sizeof cmd, "sed %s '%s' > '%s' && cmark --unsafe '%s'", changes[k], file,
                 copy, copy);
        of_cmark = output_of(cmd, &st);
        snprintf(cmd, sizeof cmd, "'%s' --html '%s'", mdshow, copy);
        ours = output_of(cmd, &st2);
        same = st == 0 && st2 == 0 && strcmp(ours, of_cmark) != 0 && same_as_pandoc(mdshow, copy);
        free(ours);
        free(of_cmark);
        remove(copy);
    }
    return same;
}

/* A heading by its #s, and not by a line under it. */
static int by_marks(int line, int column)
{
    int k = 0;

    while (byte_at(line, column + k) == '#')
        k++;
    return k >= 1 && k <= 6 && strchr(" \t\r\n", byte_at(line, column + k)) != NULL;
}

/* Code by its spaces and not by a fence: four columns of them before it, or
 * no fence there at all. */
static int by_spaces(int line, int column)
{
    int k = column, spaces = 0;
    char c = byte_at(line, column);

    if (c != '`' && c != '~')
        return 1;
    while (--k > 0 && ((c = byte_at(line, k)) == ' ' || c == '\t'))
        spaces += c == '\t' ? 4 : 1;
    return spaces >= 4;
}

/* Does cmark find something in it that mdshow keeps as text? */
static int left_out(const char *xml)
{
    const char *p;
    int depth = 0, lists = 0;

    if (strstr(doc, "]:") != NULL)      /* a link's address, given elsewhere */
        return 1;
    if (strstr(xml, "<html_") || strstr(xml, "<image") || strstr(xml, "<linebreak"))
        return 1;
    for (p = strchr(xml, '<'); p != NULL; p = strchr(p + 1, '<')) {
        int line, column;
        const char *at = strstr(p, "sourcepos=\"");

        if (strncmp(p, "</list>", 7) == 0)
            lists--;
        if (strncmp(p, "</list>", 7) == 0 || strncmp(p, "</block_quote>", 14) == 0
            || strncmp(p, "</item>", 7) == 0)
            depth--;
        if (at == NULL || sscanf(at, "sourcepos=\"%d:%d", &line, &column) != 2)
            continue;
        if (strncmp(p, "<list ", 6) == 0 && ++lists > 2)
            return 1;
        if (strncmp(p, "<block_quote", 12) == 0 && depth > 0)
            return 1;
        if (strncmp(p, "<list ", 6) == 0 || strncmp(p, "<block_quote", 12) == 0
            || strncmp(p, "<item", 5) == 0)
            if (strchr(p, '>')[-1] != '/')
                depth++;
        if (strncmp(p, "<list ", 6) == 0 && strchr(p, '>')[-1] == '/')
            lists--;
        if (strncmp(p, "<heading", 8) == 0 && !by_marks(line, column))
            return 1;
        /* half a tab before a line of code: mdshow keeps all of it */
        if (strncmp(p, "<code_block", 11) == 0 && strchr(doc, '\t') != NULL)
            return 1;
        if (strncmp(p, "<code_block", 11) == 0 && by_spaces(line, column))
            return 1;
    }
    return 0;
}

int main(int argc, char **argv)
{
    char file[600], cmd[1400];
    long want, i, agreed = 0, out = 0, differ = 0, alone = 0;

    if (argc != 5) {
        fprintf(stderr, "usage: mdagree MDSHOW OUT COUNT SEED\n");
        return 2;
    }
    want = atol(argv[3]);
    state = strtoull(argv[4], NULL, 10) * 0x9E3779B97F4A7C15ull + 88172645463325252ull;
    for (i = 0; agreed + alone + differ < want && differ < 5; i++) {
        char *xml, *theirs, *ours;
        int st;
        FILE *f;

        make();
        snprintf(file, sizeof file, "%s/doc%ld.md", argv[2], i);
        f = fopen(file, "wb");
        if (f == NULL || fwrite(doc, 1, len, f) != len || fclose(f) != 0) {
            fprintf(stderr, "mdagree: cannot write %s\n", file);
            return 2;
        }
        snprintf(cmd, sizeof cmd, "exec cmark -t xml --sourcepos '%s'", file);
        xml = output_of(cmd, &st);
        if (st != 0 || xml == NULL) {
            fprintf(stderr, "mdagree: cmark failed\n");
            return 2;
        }
        if (left_out(xml)) {
            out++;
            free(xml);
            remove(file);
            continue;
        }
        free(xml);
        snprintf(cmd, sizeof cmd, "exec cmark --unsafe '%s'", file);
        theirs = output_of(cmd, &st);
        snprintf(cmd, sizeof cmd, "exec '%s' --html '%s'", argv[1], file);
        ours = output_of(cmd, &st);
        if (st == 0 && strstr(ours, "<table>") != NULL) {
            out++;                      /* a line such as -: made a table */
            free(ours);
            free(theirs);
            remove(file);
            continue;
        }
        if (st == 0 && strcmp(ours, theirs) != 0 && pandoc_agrees(argv[1], file)) {
            alone++;
            remove(file);
        } else if (st != 0 || strcmp(ours, theirs) != 0) {
            differ++;
            printf("%s: ", file);
            if (st != 0)
                printf("mdshow's status is %d\n", WIFEXITED(st) ? WEXITSTATUS(st) : -WTERMSIG(st));
            else
                printf("differs\n");
        } else {
            agreed++;
            remove(file);
        }
        free(ours);
        free(theirs);
    }
    printf("%ld documents agree, %ld more with pandoc and not with cmark, %ld differ, "
           "%ld left out\n", agreed, alone, differ, out);
    return differ > 0;
}

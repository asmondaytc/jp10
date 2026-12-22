/*
 * mdpress.c - every toolbar button on every kind of selection (stage 11).
 *
 *   mdpress write CASES SEED COUNT     COUNT random cases, for tests/mdedit/
 *                                      toolrun.j10
 *   mdpress check CASES RESULTS        are toolrun's answers right?
 *   mdpress hand FILE CASES            the cases of a file written by hand
 *                                      (tests/mdedit/buttons.txt)
 *   mdpress answers FILE RESULTS       are they as the file says?
 *
 * It does not read markdown.  toolrun says what every byte is, by md_read,
 * which has tests of its own: four digits of hex for each byte:
 *
 *   7 the heading's level       8 bold   10 italic   20 code   40 link
 *   80 math   100 in a bullet list   200 in a numbered one (the innermost)
 *   400 in a quote   800 code block   1000 table   2000 text   4000 $$ math
 *
 * A button is about one of these.  Pressed where every letter selected has it,
 * it takes it off all of them; else it gives it to all of them.  No letter
 * may gain or lose anything else, or be lost.  Half of the cases, the wild
 * ones, are random marks: there only the text, the places and the order of
 * the letters are held.
 */
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { H1, H2, H3, BOLD, ITALIC, CODE, BLOCK, BULLETS, NUMBERS, QUOTE, LINK, RULE, TABLE, TOOLS };
static const char *const names[TOOLS] = { "heading 1", "heading 2", "heading 3", "bold", "italic", "code",
    "code block", "bullets", "numbers", "quote", "link", "rule", "table" };
#define MAXTEXT 6000

static unsigned long long state;
static int rnd(int n)
{
    state ^= state << 13;
    state ^= state >> 7;
    state ^= state << 17;
    return (int)((state >> 11) % (unsigned long long)n);
}

static char doc[MAXTEXT];
static int len;
static void add(const char *s)
{
    int n = (int)strlen(s);

    if (len + n < MAXTEXT) {
        memcpy(doc + len, s, (size_t)n + 1);
        len += n;
    }
}

static void word(void)
{
    char w[8];
    int k, n = 1 + rnd(5);

    if (rnd(12) == 0) {
        add("\xc3\xa9t\xc3\xa9");
        return;
    }
    for (k = 0; k < n; k++)
        w[k] = (char)('a' + rnd(26));
    w[n] = '\0';
    add(w);
}

static void words(int most)
{
    int k, n = 1 + rnd(most);

    for (k = 0; k < n; k++) {
        if (k > 0)
            add(" ");
        word();
    }
}

/* text of one line: words, and spans with a space around them */
static void inline_text(void)
{
    int k, n = 1 + rnd(4);

    for (k = 0; k < n; k++) {
        if (k > 0)
            add(" ");
        switch (rnd(9)) {
        case 0: add("**"); words(3); add("**"); break;
        case 1: add("*"); words(3); add("*"); break;
        case 2: add("`"); words(2); add("`"); break;
        case 3: add("["); words(2); add("](http://a/b)"); break;
        case 4: add("**"); word(); add(" *"); word(); add("* "); word(); add("**"); break;
        default: words(3);
        }
    }
}

static void lines_of(const char *first, const char *rest, int most)
{
    int k, n = 1 + rnd(most);

    for (k = 0; k < n; k++) {
        add(k == 0 ? first : rest);
        inline_text();
        add("\n");
    }
}

static void tame_block(void)
{
    int k, n;
    char mark[16];

    switch (rnd(9)) {
    case 0:
        add(rnd(2) ? "# " : rnd(2) ? "## " : "### ");
        inline_text();
        add("\n");
        break;
    case 1:
        n = 1 + rnd(4);
        for (k = 0; k < n; k++) {
            lines_of("- ", "  ", 2);
            if (rnd(4) == 0)
                lines_of("  - ", "    ", 1);
            if (rnd(6) == 0)
                lines_of("  1. ", "     ", 1);
        }
        break;
    case 2:
        n = 1 + rnd(4);
        for (k = 0; k < n; k++) {
            snprintf(mark, sizeof mark, "%d. ", k + 1);
            lines_of(mark, "   ", 2);
            if (rnd(4) == 0)
                lines_of("   - ", "     ", 1);
        }
        break;
    case 3:
        lines_of("> ", "> ", 3);
        break;
    case 4:
        add("```\n");
        lines_of("", "", 3);
        add("```\n");
        break;
    case 5:
        add("| ");
        word();
        add(" | ");
        word();
        add(" |\n| --- | --- |\n| ");
        inline_text();
        add(" | ");
        word();
        add(" |\n");
        break;
    default:
        lines_of("", "", 3);
    }
}

static void wild(void)
{
    static const char *const bits[] = { "*", "**", "_", "`", "``", "```\n", "[", "](", ")", "# ", "- ", "1. ",
        "> ", "\n", "\n\n", "  ", "    ", " ", "\\", "$", "$$\n", "|", "| --- |\n", "---\n", "\t", "a", "b c",
        "\xc3\xa9", "\r\n", "10. ", "~~~\n", "http://x", "!" };
    int k, n = rnd(40);

    for (k = 0; k < n; k++)
        add(bits[rnd((int)(sizeof bits / sizeof *bits))]);
}

/* one place in the document: anywhere, or where a word or a line starts or ends */
static int place(void)
{
    int k = rnd(len + 1), how = rnd(4), up = rnd(2);

    if (how == 0)
        while (k > 0 && k < len && doc[k - 1] != '\n')
            k += up ? 1 : -1;
    else if (how < 3)
        while (k > 0 && k < len && isspace((unsigned char)doc[k - 1]) == isspace((unsigned char)doc[k]))
            k += up ? 1 : -1;
    while (k > 0 && k < len && ((unsigned char)doc[k] & 0xC0) == 0x80)
        k--;                            /* never inside a character */
    return k;
}

static int write_cases(const char *path, unsigned long long seed, long count)
{
    FILE *f = fopen(path, "wb");
    long c;
    int k, n, a, b, t;

    if (f == NULL)
        return 1;
    state = seed * 0x9E3779B97F4A7C15ull + 88172645463325252ull;
    for (c = 0; c < count; c++) {
        len = 0;
        doc[0] = '\0';
        if (c % 2 == 0) {
            n = 1 + rnd(4);
            for (k = 0; k < n; k++) {
                if (k > 0)
                    add("\n");
                tame_block();
            }
            if (rnd(4) == 0 && len > 0)
                doc[--len] = '\0';      /* no new line at the end */
        } else {
            wild();
        }
        a = place();
        b = rnd(5) == 0 ? a : place();
        if (b < a) {
            t = a;
            a = b;
            b = t;
        }
        fprintf(f, "%d %d %d %d\n", rnd(TOOLS), a, b, len);
        fwrite(doc, 1, (size_t)len, f);
        fputc('\n', f);
    }
    return fclose(f) != 0;
}

/* ---- the answers ---- */

static char old[MAXTEXT], new[MAXTEXT + 1000];
static int was[MAXTEXT], is[MAXTEXT + 1000];
static long number;
static int tool, from, upto, nold;

static void show(const char *what)
{
    printf("case %ld, %s, %d to %d: %s\n--- before\n%.*s[%.*s]%s\n--- after\n%s\n---\n", number, names[tool],
           from, upto, what, from, old, upto - from, old + from, old + upto, new);
}

static int read_kinds(FILE *f, int *to, int n)
{
    int k;
    unsigned v;

    for (k = 0; k < n; k++) {
        if (fscanf(f, "%4x", &v) != 1)
            return 0;
        to[k] = (int)v;
    }
    return fgetc(f) == '\n';
}

static int letter(int c)
{
    return isalpha(c) || c >= 0x80;
}

/* What the button is about, of what a byte is. */
static int about(int kinds)
{
    switch (tool) {
    case H1: case H2: case H3: return (kinds & 7) == tool + 1;
    case BOLD: return (kinds & 8) != 0;
    case ITALIC: return (kinds & 0x10) != 0;
    case CODE: return (kinds & 0x20) != 0;
    case LINK: return (kinds & 0x40) != 0;
    case BLOCK: return (kinds & 0x800) != 0;
    case BULLETS: return (kinds & 0x100) != 0;
    case NUMBERS: return (kinds & 0x200) != 0;
    case QUOTE: return (kinds & 0x400) != 0;
    default: return 0;
    }
}

/* The rest of it: what no letter may gain or lose. */
static int others(int kinds)
{
    switch (tool) {
    case H1: case H2: case H3: return kinds & ~7;
    case BOLD: return kinds & ~8;
    case ITALIC: return kinds & ~0x10;
    case CODE: return kinds & ~0x78;            /* nothing is read inside code */
    case LINK: return kinds & ~0x40;
    case BLOCK: return 0;
    case BULLETS: case NUMBERS: return kinds & ~0x300;
    case QUOTE: return kinds & ~0x400;
    default: return kinds;
    }
}

static int can(int kinds)       /* may the button do something to this letter? */
{
    if (tool >= BOLD && tool <= CODE)
        return (kinds & 0x2000) != 0 && (kinds & 0xC0) != 0x80;
    if (tool == LINK)
        return (kinds & 0x2000) != 0;
    if (tool <= H3)
        return (kinds & 0x3000) == 0x2000;
    if (tool == BULLETS || tool == NUMBERS)
        return (kinds & 0x5800) == 0;
    return 1;
}

static int address(int k)       /* is it in the address of a link? */
{
    int s;

    for (s = k > 12 ? k - 12 : 0; s <= k; s++)
        if (strncmp(old + s, "](http://a/b)", 13) == 0)
            return 1;
    return 0;
}

static int marker(int k)         /* does the line at k start an item? */
{
    while (old[k] == ' ')
        k++;
    return (old[k] == '-' && old[k + 1] == ' ') || (isdigit((unsigned char)old[k]) && old[k + 1] == '.');
}

static int nested(int k)         /* is it in an item in an item?  Its list goes, and the other stays */
{
    if (tool != BULLETS && tool != NUMBERS)
        return 0;
    for (;;) {
        while (k > 0 && old[k - 1] != '\n')
            k--;
        if (k == 0 || marker(k))
            return old[k] == ' ';
        k--;
    }
}

/* ---- a file written by hand ----
 * "= BUTTON", the text before, "=>", and the text after; [[ and ]] are around
 * what is selected, and || is the cursor.  Lines before the first = are words. */
static char line[2000], before[MAXTEXT], after[MAXTEXT];

static int places(char *s, int *a, int *b)      /* and takes them out */
{
    char *p = strstr(s, "||"), *q = p;

    if (p == NULL) {
        p = strstr(s, "[[");
        q = strstr(s, "]]");
        if (p == NULL || q == NULL)
            return 0;
        p += p[2] == '[';               /* [[[text]]](address) */
        memmove(q, q + 2, strlen(q + 2) + 1);
        q -= 2;
    }
    memmove(p, p + 2, strlen(p + 2) + 1);
    *a = (int)(p - s);
    *b = (int)(q - s);
    return 1;
}

static int by_hand(const char *file, const char *cases, const char *results)
{
    FILE *f = fopen(file, "r"), *g = fopen(cases != NULL ? cases : results, cases != NULL ? "wb" : "rb");
    char *into = NULL;
    int a, b, c, d, status, at, gone, sel, selto, n, count = 0, bad = 0, more = 1;
    char press[40] = "";

    if (f == NULL || g == NULL)
        return 2;
    while (more) {
        more = fgets(line, sizeof line, f) != NULL;
        if (more && strcmp(line, "=>\n") == 0) {
            into = after;
            continue;
        }
        if (more && strncmp(line, "= ", 2) != 0) {
            if (into != NULL && strlen(into) + strlen(line) < MAXTEXT)
                strcat(into, line);
            continue;
        }
        if (into != NULL) {
            for (tool = 0; tool < TOOLS && strcmp(names[tool], press) != 0; tool++)
                ;
            /* the last new line belongs to the file */
            before[strlen(before) - 1] = '\0';
            if (*after != '\0')
                after[strlen(after) - 1] = '\0';
            if (tool == TOOLS || !places(before, &a, &b) || !places(after, &c, &d)) {
                printf("%s: a case that makes no sense: %s\n%s\n", file, press, before);
                return 2;
            }
            if (cases != NULL) {
                fprintf(g, "%d %d %d %d\n%s\n", tool, a, b, (int)strlen(before), before);
            } else {
                if (fscanf(g, "%d %d %d %d %d %d", &status, &at, &gone, &sel, &selto, &n) != 6 || n >= MAXTEXT)
                    return 2;
                fgetc(g);
                if (fread(new, 1, (size_t)n, g) != (size_t)n)
                    return 2;
                new[n] = '\0';
                fgetc(g);
                for (n = 0; n < 2; n++)
                    while ((status = fgetc(g)) != '\n' && status != EOF)
                        ;
                if (strcmp(new, after) != 0 || sel != c || selto != d) {
                    printf("%s, on:\n%s\n--- wanted, %d to %d selected:\n%s\n--- got, %d to %d:\n%s\n---\n", press,
                           before, c, d, after, sel, selto, new);
                    bad++;
                }
            }
            count++;
        }
        snprintf(press, sizeof press, "%.*s", (int)strcspn(line + 2, "\n"), line + 2);
        *before = *after = '\0';
        into = before;
    }
    if (cases == NULL)
        printf("%d cases by hand, %d wrong\n", count, bad);
    return fclose(g) != 0 || bad != 0 || count == 0;
}

int main(int argc, char **argv)
{
    FILE *f, *g;
    long bad = 0, ons = 0, offs = 0, wilds = 0, examples = 0;

    if (argc == 5 && strcmp(argv[1], "write") == 0)
        return write_cases(argv[2], strtoull(argv[3], NULL, 10), atol(argv[4]));
    if (argc == 4 && strcmp(argv[1], "hand") == 0)
        return by_hand(argv[2], argv[3], NULL);
    if (argc == 4 && strcmp(argv[1], "answers") == 0)
        return by_hand(argv[2], NULL, argv[3]);
    if (argc != 4 || strcmp(argv[1], "check") != 0) {
        fprintf(stderr, "usage: mdpress write CASES SEED COUNT | check CASES RESULTS\n");
        return 2;
    }
    f = fopen(argv[2], "rb");
    g = fopen(argv[3], "rb");
    if (f == NULL || g == NULL)
        return 2;
    for (number = 0; fscanf(f, "%d %d %d %d", &tool, &from, &upto, &nold) == 4; number++) {
        int status, at, gone, sel, selto, nnew, i, j, lo, hi, on, example, seen, fine = 1;
        const char *word = tool == LINK ? "address" : tool == TABLE ? "Column 1" : "text";
        const char *why = "";

        if (fgetc(f) != '\n' || nold >= MAXTEXT || fread(old, 1, (size_t)nold, f) != (size_t)nold)
            return 2;
        old[nold] = '\0';
        fgetc(f);
        if (fscanf(g, "%d %d %d %d %d %d", &status, &at, &gone, &sel, &selto, &nnew) != 6
            || nnew < 0 || nnew >= MAXTEXT + 1000) {
            printf("case %ld: the answers end, or make no sense\n", number);
            return 1;
        }
        fgetc(g);
        if (fread(new, 1, (size_t)nnew, g) != (size_t)nnew)
            return 1;
        new[nnew] = '\0';
        fgetc(g);
        if (!read_kinds(g, was, nold) || !read_kinds(g, is, nnew)) {
            printf("case %ld: the kinds do not fit the text\n", number);
            return 1;
        }
        if (status != 0 || at < 0 || gone < 0 || at + gone > nold || sel < 0 || sel > selto || selto > nnew) {
            show("a place outside the text");
            bad++;
            continue;
        }
        example = selto - sel == (int)strlen(word) && memcmp(new + sel, word, strlen(word)) == 0
                  && !(sel == from && nold == nnew);
        if (!example && tool == LINK) {
            word = "text";
            example = selto - sel == 4 && memcmp(new + sel, "text", 4) == 0;
        }
        if (tool == TABLE && !example) {
            show("no table");
            bad++;
            continue;
        }
        examples += example;
        /* where the letters are: the old ones, in order, but for an example */
        lo = from;
        hi = upto;
        if (tool < BOLD || (tool > CODE && tool != LINK)) {
            if (hi > lo && old[hi - 1] == '\n')
                hi--;
            while (lo > 0 && old[lo - 1] != '\n')
                lo--;
            while (hi < nold && old[hi] != '\n')
                hi++;
        }
        if (tool == QUOTE)              /* and so does all of a block it cuts */
            for (i = 0; i < 2; i++) {
                while (lo > 0 && lo < nold && (was[lo] & 0x5800) && (was[lo - 1] & 0x5800))
                    lo--;
                while (hi > 0 && hi < nold && (was[hi] & 0x5800) && (was[hi - 1] & 0x5800))
                    hi++;
            }
        if (tool == BULLETS || tool == NUMBERS) {       /* all of an item, but for the ones in it */
            while (lo > 0 && (was[lo] & 0x300) && old[lo] == ' ' && !marker(lo))
                for (lo--; lo > 0 && old[lo - 1] != '\n'; )
                    lo--;
            while (hi + 1 < nold && (was[hi + 1] & 0x300) && !marker(hi + 1))
                for (hi++; hi < nold && old[hi] != '\n'; )
                    hi++;
        }
        on = 0;
        seen = 0;
        for (i = lo; i < hi; i++)
            if (letter((unsigned char)old[i]) && can(was[i]) && !address(i)) {
                seen = 1;
                if (!about(was[i]))
                    on = 1;
            }
        if (tool == BLOCK)              /* the block it is in, or touches, goes */
            for (on = 1, i = lo; i < hi; i++)
                if (was[i] & 0x800)
                    on = 0;
        if (tool == QUOTE) {            /* and of an item */
            while (lo > 0 && (was[lo] & 0x300) && old[lo] == ' ')
                for (lo--; lo > 0 && old[lo - 1] != '\n'; )
                    lo--;
            while (hi + 1 < nold && (was[hi + 1] & 0x300) && old[hi + 1] == ' ')
                for (hi++; hi < nold && old[hi] != '\n'; )
                    hi++;
        }
        for (i = 0, j = 0; ; ) {
            while (i < nold && !letter((unsigned char)old[i]))
                i += tool == LINK && strncmp(old + i, "](http://a/b)", 13) == 0 ? 13 : 1;
            for (;;) {
                if (tool == LINK && strncmp(new + j, "](address)", 10) == 0) {
                    j += 10;
                } else if (tool == LINK && strncmp(new + j, "](http://a/b)", 13) == 0) {
                    j += 13;
                } else if (example && j == sel) {
                    j = selto;
                    if (tool == TABLE)
                        j = (int)(strstr(new + j, "| text | text |") + 15 - new);
                } else if (j < nnew && !letter((unsigned char)new[j])) {
                    j++;
                } else {
                    break;
                }
            }
            if (i == nold || j >= nnew)
                break;
            if (old[i] != new[j]) {
                fine = 0;
                why = "the letters are not the same";
                break;
            }
            if (number % 2 == 0) {
                int inside = i >= lo && i < hi && can(was[i]) && !address(i);

                if (others(was[i]) != others(is[j]) && !(tool == BLOCK && !inside)) {
                    fine = 0;
                    why = "a letter gained or lost something else";
                }
                if (seen && inside && tool < RULE && tool != BLOCK && about(is[j]) != on
                    && !(!on && nested(i))) {
                    fine = 0;
                    why = on ? "a letter that was selected does not have it" : "a letter that was selected has it still";
                }
                if (tool == BLOCK && inside && on && !about(is[j])) {
                    fine = 0;
                    why = "a letter that was selected is not in the code block";
                }
                if (!inside && !address(i) && about(was[i]) != about(is[j]) && tool != BLOCK) {
                    /* off takes a whole span; on goes around whole spans */
                    if (!(tool >= BOLD && (tool <= CODE || tool == LINK)) && can(was[i])) {
                        fine = 0;
                        why = "a letter that was not selected changed";
                    }
                }
                if (!fine) {
                    char *more = malloc(300);

                    snprintf(more, 300, "%s: byte %d, %04x, now %04x", why, i, (unsigned)was[i], (unsigned)is[j]);
                    why = more;
                    break;
                }
            }
            i++;
            j++;
        }
        if (!fine && number % 2 == 1 && tool == LINK
            && (strstr(new, "[text](http:") != NULL || strstr(old, "](") != NULL))
            fine = 1;                   /* the address of a page gets a text; an old one moves */
        else if (number % 2 == 1 && tool == BLOCK && gone > 0)
            fine = 1;                   /* the words after a ``` go with it */
        else if (fine && (i < nold || j < nnew)) {
            fine = 0;
            why = "letters are lost, or new";
        }
        if (!fine) {
            show(why);
            if (++bad >= 5)
                break;
        }
        if (number % 2 == 1)
            wilds++;
        else if (seen && on)
            ons++;
        else if (seen)
            offs++;
    }
    printf("%ld cases: %ld put on, %ld taken off, %ld examples, %ld wild; %ld wrong\n", number, ons, offs,
           examples, wilds, bad);
    return bad != 0;
}

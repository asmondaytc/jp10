/*
 * mdlooks.c - do the text and the preview look as they should? (stage 11)
 *
 *   mdlooks MDSHOW LOOKRUN FILE                one file
 *   mdlooks MDSHOW LOOKRUN OUT COUNT SEED      COUNT random ones, each in OUT
 *
 * What mdlook.j10 makes (tests/mdedit/lookrun.j10 prints it) against a model
 * that knows only the list of blocks and spans mdshow prints, and asks for
 * one byte at a time what lies around it.  The rules:
 *
 *   the text      A byte in a block and in no piece of text is a mark, but
 *                 for a line across and the dollars around math.  So are the
 *                 marks of a span.  What is in a span has its style, but not
 *                 the marks of a block inside it, and of a link only the words.
 *   the preview   The pieces without the marks of spans; math with its
 *                 dollars.  A new line in a paragraph is a space.  An empty
 *                 line between blocks, but not in a list whose paragraphs
 *                 do not stand apart.  Columns as wide as their widest cell,
 *                 up to 60 letters.
 */
#define _POSIX_C_SOURCE 200809L

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { QUOTE = 6, TABLE, TOP, BLOCK, ITEM, BOLD, ITALIC, LINK, CODE, MATH, RULE, MARK, IN, LONG = 22, STYLES };
#define BIT(k) (1u << (k))
#define MOST 20000

static const char *const names[STYLES] = {
    "heading1", "heading2", "heading3", "heading4", "heading5", "heading6", "quote", "table", "top",
    "block", "item", "bold", "italic", "link", "code", "math", "rule", "mark", "in1", "in2", "in3",
    "in4", "long"
};
static struct block {
    char kind[12];
    int parent, after, from, upto, inner, inner_upto, info, info_upto, number, flags, piece, pieces;
} b[MOST];
static struct { int from, upto, at; } pc[MOST];
static struct { char kind[8]; int block, from, upto, inner, inner_upto, to, to_upto; } sp[MOST];
static int nb, np, ns, n;
static char t[MOST];

static struct look { char t[MOST * 20]; unsigned m[MOST * 20]; int n; } text, shown;

static int is(int k, const char *kind) { return k >= 0 && strcmp(b[k].kind, kind) == 0; }
static int span_is(int k, const char *kind) { return strcmp(sp[k].kind, kind) == 0; }

static unsigned span_look(int k)
{
    return span_is(k, "bold") ? BIT(BOLD) : span_is(k, "italic") ? BIT(ITALIC)
         : span_is(k, "link") ? BIT(LINK) : span_is(k, "code") ? BIT(CODE)
         : span_is(k, "math") ? BIT(MATH) : 0;
}

static int span_mark(int k, int i)      /* is byte i one of its marks? */
{
    return !span_is(k, "math") && ((i >= sp[k].from && i < sp[k].inner) || (i >= sp[k].inner_upto && i < sp[k].upto));
}

static int is_start(char c) { return (c & 0xC0) != 0x80; }

/* ---- the text ---- */

static unsigned text_look(int i)
{
    unsigned m = 0;
    int k, in = 0, words = 0;

    for (k = 0; k < nb; k++) {
        if (i < b[k].from || i >= b[k].upto)
            continue;
        in = 1;
        if (is(k, "heading")) m |= BIT(b[k].number - 1);
        if (is(k, "quote")) m |= BIT(QUOTE);
        if (is(k, "table")) m |= BIT(TABLE);
        if (is(k, "row") && b[k].number == 0) m |= BIT(TOP);
        if (is(k, "code")) m |= BIT(BLOCK);
        if (is(k, "item") && i < b[k].inner) m |= BIT(ITEM);
        if (is(k, "rule")) { m |= BIT(RULE); words = 1; }
        if (is(k, "math")) {
            m |= BIT(MATH);
            if (i < b[k].from + 2 || i >= b[k].upto - 2) words = 1;
        }
    }
    for (k = 0; k < np && !words; k++)
        words = i >= pc[k].from && i < pc[k].upto;
    if (in && !words)
        m |= BIT(MARK);
    for (k = 0; k < ns; k++) {
        int from = span_is(k, "link") ? sp[k].inner : sp[k].from;
        int upto = span_is(k, "link") ? sp[k].inner_upto : sp[k].upto;

        if (i >= from && i < upto && (words || !in))
            m |= span_look(k);
    }
    for (k = 0; k < ns; k++)
        if (span_mark(k, i))
            m |= BIT(MARK);
    return m;
}

/* ---- the preview ---- */

static void add(struct look *l, const char *s, int len, unsigned m)
{
    while (len-- > 0) {
        l->t[l->n] = *s++;
        l->m[l->n++] = m;
    }
}

static void say(struct look *l, const char *s, unsigned m) { add(l, s, (int)strlen(s), m); }

/* One space at each end of code goes, unless it is all spaces; a line's end is
 * one.  Is byte i one of the two?  Only what is in the pieces counts: not the
 * spaces a line starts with. */
static int code_edge(int j, int i)
{
    const struct block *x = &b[sp[j].block];
    int p, q, first = -1, last = -1, other = 0;

    for (p = x->piece; p < x->piece + x->pieces; p++)
        for (q = pc[p].from; q < pc[p].upto + (p < x->piece + x->pieces - 1); q++)
            if (q >= sp[j].inner && q < sp[j].inner_upto) {
                if (first < 0) first = q;
                last = q;
                other |= q < pc[p].upto && t[q] != ' ';
            }
    if (!other || first == last || (i != first && i != last))
        return 0;
    for (p = x->piece; p < x->piece + x->pieces; p++) {     /* a space, or a line's end? */
        if (first >= pc[p].from && first < pc[p].upto && t[first] != ' ') return 0;
        if (last >= pc[p].from && last < pc[p].upto && t[last] != ' ') return 0;
    }
    return 1;
}

static void leaf(struct look *l, int k, unsigned base)
{
    int first = l->n, p, i, j;

    for (p = b[k].piece; p < b[k].piece + b[k].pieces; p++) {
        int last = p == b[k].piece + b[k].pieces - 1;

        for (i = pc[p].from; i < pc[p].upto + !last; i++) {
            unsigned m = base;
            int hidden = 0, in_code = 0, in_math = 0;

            for (j = 0; j < ns; j++) {
                if (sp[j].block != k || i < sp[j].from || i >= sp[j].upto)
                    continue;
                hidden |= span_mark(j, i);
                m |= span_look(j);
                in_code |= span_is(j, "code");
                in_math |= span_is(j, "math");
                hidden |= span_is(j, "code") && code_edge(j, i);
            }
            if (i == pc[p].upto && !in_code && !in_math && !hidden)
                while (l->n > first && l->t[l->n - 1] == ' ' && !(l->m[l->n - 1] & (BIT(CODE) | BIT(MATH))))
                    l->n--;
            if (!hidden)
                add(l, i < pc[p].upto ? &t[i] : in_math ? "\n" : " ", 1, m);
        }
    }
}

static unsigned around(int k)
{
    unsigned m = 0;
    int deep = 0;

    for (k = b[k].parent; k >= 0; k = b[k].parent) {
        if (is(k, "quote")) m |= BIT(QUOTE);
        deep += is(k, "quote") || is(k, "list");
    }
    return deep > 0 ? m | BIT(IN + (deep > 4 ? 4 : deep) - 1) : m;
}

static int inside(int k, int of)        /* is block k in of, or of itself? */
{
    return k >= of && k < b[of].after;
}

static int wide(int cell)
{
    static struct look l;
    int i, w = 0;

    l.n = 0;
    leaf(&l, cell, 0);
    for (i = 0; i < l.n; i++)
        w += is_start(l.t[i]);
    return w;
}

static void table(int k, unsigned m)
{
    static int widths[MOST];
    int r, c, i, w, left, before;

    m |= BIT(TABLE) | BIT(LONG);
    for (i = 0; i <= b[k].number; i++)
        widths[i] = 0;
    for (c = k; c < b[k].after; c++)
        if (is(c, "cell")) {
            w = wide(c) > 60 ? 60 : wide(c);
            if (w > widths[b[c].number]) widths[b[c].number] = w;
        }
    for (r = k + 1; r < b[k].after; r = b[r].after) {
        unsigned row = b[r].number == 0 ? m | BIT(TOP) : m;

        for (c = r + 1; c < b[r].after; c++) {
            if (b[c].number > 0) say(&shown, " \xE2\x94\x82 ", row | BIT(MARK));
            left = widths[b[c].number] - wide(c);
            if (left < 0) left = 0;
            before = b[c].flags == 2 ? left : b[c].flags == 3 ? left / 2 : 0;
            for (i = 0; i < before; i++) say(&shown, " ", row);
            leaf(&shown, c, row);
            for (i = before; i < left; i++) say(&shown, " ", row);
        }
        say(&shown, "\n", row);
        if (b[r].number == 0) {
            for (c = 0; c < b[k].number; c++) {
                if (c > 0) say(&shown, "\xE2\x94\x80\xE2\x94\xBC\xE2\x94\x80", m | BIT(MARK));
                for (i = 0; i < widths[c]; i++) say(&shown, "\xE2\x94\x80", m | BIT(MARK));
            }
            say(&shown, "\n", m | BIT(MARK));
        }
    }
}

static void preview(void)
{
    int k, i, p, prev = -1;

    shown.n = 0;
    for (k = 0; k < nb; k = is(k, "table") ? b[k].after : k + 1) {
        unsigned m = around(k);
        int chain[20], deep = 0, common = -1;

        if (is(k, "list") || is(k, "quote") || (is(k, "item") && b[k].after > k + 1))
            continue;
        for (i = 0; i <= k; i++)
            if (inside(k, i)) {
                if (prev >= 0 && inside(prev, i)) common = i;
                else if (is(i, "item")) chain[deep++] = i;
            }
        if (is(common, "item")) common = b[common].parent;
        if (prev >= 0 && !(is(common, "list") && !(b[common].flags & 1)))
            say(&shown, "\n", 0);
        for (i = 0; i < deep; i++) {
            int list = b[chain[i]].parent;
            unsigned im = around(chain[i]) | BIT(ITEM);
            char word[40];

            if (b[list].number >= 0) sprintf(word, "%d. ", b[list].number + b[chain[i]].number);
            else {
                int up, lists = 0;

                for (up = b[list].parent; up >= 0; up = b[up].parent) lists += is(up, "list");
                strcpy(word, lists == 0 ? "\xE2\x80\xA2 " : "\xE2\x97\xA6 ");
            }
            say(&shown, word, im);
        }
        if (is(k, "paragraph") || is(k, "heading")) {
            if (is(k, "heading")) m |= BIT(b[k].number - 1);
            leaf(&shown, k, m);
            say(&shown, "\n", m);
        } else if (is(k, "item")) {
            say(&shown, "\n", m);
        } else if (is(k, "rule")) {
            for (i = 0; i < 40; i++) say(&shown, "\xE2\x94\x80", m | BIT(RULE));
            say(&shown, "\n", m | BIT(RULE));
        } else if (is(k, "code")) {
            for (p = b[k].piece; p < b[k].piece + b[k].pieces; p++) {
                add(&shown, t + pc[p].from, pc[p].upto - pc[p].from, m | BIT(BLOCK) | BIT(LONG));
                say(&shown, "\n", m | BIT(BLOCK) | BIT(LONG));
            }
        } else if (is(k, "math")) {
            int at = b[k].from + 2;

            m |= BIT(MATH);
            say(&shown, "$$", m);
            for (p = b[k].piece; p < b[k].piece + b[k].pieces; p++) {
                if (t[at] == '\n' && pc[p].from > at) say(&shown, "\n", m);
                add(&shown, t + pc[p].from, pc[p].upto - pc[p].from, m);
                at = pc[p].upto;
            }
            if (t[at] == '\n' || t[at] == '\r') say(&shown, "\n", m);
            say(&shown, "$$\n", m);
        } else if (is(k, "table")) {
            table(k, m);
        }
        prev = is(k, "table") ? b[k].after - 1 : k;
    }
}

/* ---- the comparison ---- */

static void print(FILE *f, const char *what, const struct look *l)
{
    int k, i;

    fprintf(f, "%s\n", what);
    for (k = 0; k < STYLES; k++) {
        int since = -1, chars = 0;

        for (i = 0; i <= l->n; i++) {
            int on = i < l->n && (l->m[i] & BIT(k)) != 0;

            if (on && since < 0) since = chars;
            if (!on && since >= 0) {
                fprintf(f, "style %s %d %d\n", names[k], since, chars);
                since = -1;
            }
            chars += i < l->n && is_start(l->t[i]);
        }
    }
    fprintf(f, "line ");
    for (i = 0; i < l->n; i++) {
        fputc(l->t[i], f);
        if (l->t[i] == '\n') fprintf(f, "line ");
    }
    fputc('\n', f);
}

static int read_list(const char *mdshow, const char *file)
{
    char command[3000], line[400];
    FILE *f;
    int k;

    nb = np = ns = 0;
    snprintf(command, sizeof command, "'%s' '%s'", mdshow, file);
    f = popen(command, "r");
    while (f != NULL && fgets(line, sizeof line, f) != NULL) {
        if (sscanf(line, "block %d %11s in %d to %d at %d %d %d %d info %d %d number %d flags %d pieces %d %d",
                   &k, b[nb].kind, &b[nb].parent, &b[nb].after, &b[nb].from, &b[nb].upto, &b[nb].inner,
                   &b[nb].inner_upto, &b[nb].info, &b[nb].info_upto, &b[nb].number, &b[nb].flags,
                   &b[nb].piece, &b[nb].pieces) == 14)
            nb++;
        else if (sscanf(line, "piece %d %d %d %d", &k, &pc[np].from, &pc[np].upto, &pc[np].at) == 4)
            np++;
        else if (sscanf(line, "span %d %7s in %d at %d %d %d %d to %d %d", &k, sp[ns].kind, &sp[ns].block,
                        &sp[ns].from, &sp[ns].upto, &sp[ns].inner, &sp[ns].inner_upto, &sp[ns].to,
                        &sp[ns].to_upto) == 9)
            ns++;
        else {
            printf("mdshow said: %s", line);
            pclose(f);
            return 0;
        }
        if (nb >= MOST || np >= MOST || ns >= MOST) break;
    }
    return f != NULL && pclose(f) == 0;
}

static int right(const char *mdshow, const char *lookrun, const char *file)
{
    static char want[MOST * 60], got[MOST * 60];
    char command[3000];
    FILE *f = fopen(file, "rb");
    size_t len, other;
    int i;

    if (f == NULL) { printf("cannot read %s\n", file); return 0; }
    n = (int)fread(t, 1, MOST - 1, f);
    t[n] = '\0';
    fclose(f);
    if (!read_list(mdshow, file)) { printf("%s: mdshow failed\n", file); return 0; }
    text.n = 0;
    for (i = 0; i < n; i++)
        add(&text, &t[i], 1, text_look(i));
    preview();
    f = fmemopen(want, sizeof want, "w");
    print(f, "text", &text);
    print(f, "preview", &shown);
    len = (size_t)ftell(f);
    fclose(f);
    snprintf(command, sizeof command, "'%s' --seen '%s'", lookrun, file);
    f = popen(command, "r");
    if (f == NULL) return 0;
    other = fread(got, 1, sizeof got, f);
    if (pclose(f) != 0) { printf("%s: lookrun failed\n", file); return 0; }
    if (len == other && memcmp(want, got, len) == 0)
        return 1;
    for (i = 0; (size_t)i < len && (size_t)i < other && want[i] == got[i]; i++)
        ;
    while (i > 0 && want[i - 1] != '\n') i--;
    printf("%s: the model says '%.*s', mdlook '%.*s'\n", file, (int)strcspn(want + i, "\n"), want + i,
           (int)strcspn(got + i, "\n"), got + i);
    return 0;
}

/* ---- random documents ---- */

static unsigned long long state;

static int rnd(int most)
{
    state = state * 6364136223846793005ULL + 1442695040888963407ULL;
    return (int)((state >> 33) % (unsigned)most);
}

static void make(const char *file)
{
    static const char *const bits[] = {
        "*", "**", "_", "`", "``", "$", "$$", "\\", "[", "](u\\_v)", "[one](two)", "a", "b c", " ", "  ", "\xC3\xA9",
        "word", "5", "|", "\\|", "*it*", "**bo ld**", "` c `", "$x*y$", "\n", "\n", "\n", "  \n", "\n\n", "\n\n"
    };
    static const char *const starts[] = {
        "", "", "", "# ", "### ", "- ", "- ", "  - ", "1. ", "7) ", "  ", "    ", "> ", "> ", "> - ", "> $$\n> ",
        "```\n", "~~~ c\n", "---\n", "$$\n", "$$", "| a | b |\n|:-:|--:|\n| ", "a|b\n-|-\n", "| ", "- | a |\n  |---|\n  | "
    };
    FILE *f = fopen(file, "wb");
    int lines = 1 + rnd(9), k;

    while (lines-- > 0) {
        fputs(starts[rnd((int)(sizeof starts / sizeof *starts))], f);
        for (k = rnd(8); k > 0; k--)
            fputs(bits[rnd((int)(sizeof bits / sizeof *bits))], f);
        if (lines > 0 || rnd(3) > 0)
            fputs(rnd(12) == 0 ? "\r\n" : "\n", f);
    }
    fclose(f);
}

int main(int argc, char **argv)
{
    char file[2000];
    int k, count, wrong = 0;

    if (argc == 4) {
        if (!right(argv[1], argv[2], argv[3]))
            return 1;
        printf("1 document, 0 wrong\n");
        return 0;
    }
    if (argc != 6) {
        fprintf(stderr, "usage: mdlooks MDSHOW LOOKRUN FILE, or MDSHOW LOOKRUN OUT COUNT SEED\n");
        return 2;
    }
    count = atoi(argv[4]);
    state = strtoull(argv[5], NULL, 10) * 7919 + 1;
    for (k = 0; k < count && wrong < 4; k++) {
        snprintf(file, sizeof file, "%s/look%d.md", argv[3], wrong);
        make(file);
        wrong += !right(argv[1], argv[2], file);
    }
    printf("%d documents, %d wrong\n", k, wrong);
    return wrong > 0;
}

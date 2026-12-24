/* selagree.c - what is selected of a screen, against rules of its own
 *
 *   selagree check JPTEXT SEED COUNT   COUNT screens, each with places to select
 *           between: does JPTEXT (tests/jpterm/jptext.j10) give the same text?
 *   selagree bytes SEED COLS           lines of every length for a screen COLS wide
 *
 * It keeps the lines as they were written, and where each character of them
 * went.  A part of the screen is then the characters that have a cell in it,
 * and the ends of lines that it goes past.  Of a wide one the last cell counts.
 */
#define _DEFAULT_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { MOST = 4000, OFF = 100 };
/* The kind: 1 for what words are made of, OFF for that too, but left off where
 * a word ends, 2 for a space, and one of its own for each other. */
static const struct { const char *bytes; int wide; int kind; } letters[] = {
    { "a", 1, 1 }, { "b", 1, 1 }, { "Z", 1, 1 }, { "w", 1, 1 }, { "7", 1, 1 }, { "_", 1, 1 }, { " ", 1, 2 }, { " ", 1, 2 }, { " ", 1, 2 },
    { "-", 1, 1 }, { "=", 1, 1 }, { "/", 1, 1 }, { ".", 1, OFF }, { ".", 1, OFF }, { ":", 1, OFF }, { "?", 1, OFF }, { ",", 1, 3 }, { "(", 1, 4 }, { "(", 1, 4 }, { ")", 1, 9 }, { ")", 1, 9 }, { "[", 1, 10 }, { "]", 1, 11 }, { "\303\251", 1, 1 }, { "\303\267", 1, 6 }, { "\302\265", 1, 7 },
    { "\316\261", 1, 1 }, { "\342\224\200", 1, 8 }, { "\344\270\255", 2, 1 }, { "\360\237\230\200", 2, 1 } };
enum { LETTERS = sizeof letters / sizeof *letters };
struct put { int letter, line, x, y; };                 /* one character; a line's end has letter -1 */
static struct put puts_[MOST];
static int n, cols, rows, lines, top;                   /* the first row there is: below 0 when lines are kept */

static unsigned long long state;
static int any(int k)
{
    state = state * 6364136223846793005ULL + 1442695040888963407ULL;
    return (int) ((state >> 33) % (unsigned) k);
}

/* some lines, laid out; the bytes go to f */
static void screen(FILE *f)
{
    int y = 0, k, last;
    n = 0;
    lines = 1 + any(rows + 3);
    for (k = 0; k < lines; k++) {
        const char *more = "";                          /* what addresses have, more often than by chance */
        int x = 0, long_ = any(4) ? any(cols + 2) : any(cols * 3), full = any(4) == 0;
        if (n + long_ + 2 * cols + 40 > MOST) long_ = 0;
        while (long_-- > 0 || (full && x < cols)) {     /* full: it ends in the last column */
            int c = any(LETTERS);
            if (!*more && any(12) == 0) more = any(3) ? "://" : "www.a";
            if (*more) for (c = 0; strncmp(letters[c].bytes, more, 1) != 0 || letters[c].bytes[1]; c++) ;
            if (*more) more++;
            if (long_ < 0 && x + letters[c].wide > cols) break;
            if (x + letters[c].wide > cols) { x = 0; y++; }
            puts_[n].letter = c;
            puts_[n].line = k;
            puts_[n].x = x;
            puts_[n++].y = y;
            x += letters[c].wide;
            fputs(letters[c].bytes, f);
        }
        puts_[n].letter = -1;
        puts_[n].line = k;
        puts_[n].x = x;
        puts_[n++].y = y;
        if (k + 1 < lines) { fputs("\r\n", f); y++; }
    }
    for (last = y + 1; last < rows; last++) {           /* rows nothing was written in are empty lines */
        puts_[n].letter = -1;
        puts_[n].line = k++;
        puts_[n].x = 0;
        puts_[n++].y = last;
    }
    last = y - rows + 1;                                /* the first rows have gone off the top */
    if (last > 0) for (k = 0; k < n; k++) puts_[k].y -= last;
}
static int kind(int k) { return puts_[k].letter < 0 ? -1 : letters[puts_[k].letter].kind; }
static char sign(int k) { return puts_[k].letter < 0 ? 0 : letters[puts_[k].letter].bytes[0]; }
static int in_word(int k) { return kind(k) == 1 || kind(k) == OFF || (sign(k) && strchr("()[]", sign(k))); }
static int bracket(int k) { return sign(k) && strchr("()[]", sign(k)); }
/* the characters from a to b: is each closing bracket after the opening one it
 * closes, and none left open? */
static int pairs(int a, int b)
{
    int round = 0, square = 0;
    for (; a <= b && round >= 0 && square >= 0; a++) {
        round += (sign(a) == '(') - (sign(a) == ')');
        square += (sign(a) == '[') - (sign(a) == ']');
    }
    return round == 0 && square == 0;
}
static int address(int a, int b)                        /* are they one, without a bracket in them? */
{
    int k;
    for (k = a; k + 2 <= b; k++) if (sign(k) == ':' && sign(k + 1) == '/' && sign(k + 2) == '/') return 1;
    return b - a >= 4 && sign(a) == 'w' && sign(a + 1) == 'w' && sign(a + 2) == 'w' && sign(a + 3) == '.';
}
/* The word at c: from *a to *b.  First the plain way: up to a bracket, without
 * what is left off.  If that is an address, it is the longest that starts there
 * and has only pairs.  If c went with what is left off, or is in no word, it is
 * c and its equals, but for a last one that a word before it has. */
static void word(int c, int *a, int *b)
{
    int line = puts_[c].line, first = c, upto = c, from, stop, end, far, low = -1;
    if (in_word(c)) {
        while (first > 0 && puts_[first - 1].line == line && puts_[first - 1].y >= top && in_word(first - 1)) first--;
        while (upto + 1 < n && puts_[upto + 1].line == line && in_word(upto + 1)) upto++;
        for (from = first; from <= c; from = (end >= from ? end : stop) + 1) {
            for (stop = from; stop <= upto && !bracket(stop); stop++) ;
            for (end = stop - 1; end >= from && kind(end) == OFF; end--) ;
            if (address(from, end))
                for (far = upto; far > end; far--)
                    if (kind(far) != OFF && pairs(from, far)) { end = far; break; }
            if (from <= c && c <= end) { *a = from; *b = end; return; }
            if (end >= from && end < c) low = end;
        }
    }
    *a = *b = c;
#define SAME(k) (puts_[k].letter >= 0 && !strcmp(letters[puts_[k].letter].bytes, letters[puts_[c].letter].bytes))
    while (*a - 1 > low && *a > 0 && puts_[*a - 1].line == line && puts_[*a - 1].y >= top && SAME(*a - 1)) --*a;
    while (*b + 1 < n && puts_[*b + 1].line == line && SAME(*b + 1)) ++*b;
}
/* Spaces at the very end, in the row where the line ends, do not count: is
 * character k one of them? */
static int blank(int k)
{
    int j = k;
    while (kind(j) == 2 && puts_[j].line == puts_[k].line) j++;
    return puts_[j].letter < 0 && puts_[j].y == puts_[k].y;
}
/* the text of the characters with a cell between the two, and of line ends */
static int expected(int x0, int y0, int x1, int y1, char *to)
{
    long from = (long) y0 * cols + x0, upto = (long) y1 * cols + (x1 > cols ? cols : x1);
    int k, at = 0;
    for (k = 0; k < n; k++) {
        long p = (long) puts_[k].y * cols + puts_[k].x;
        if (puts_[k].y < top) continue;
        if (puts_[k].letter < 0) {
            int e = k, last_x;                          /* where the text of its row ends */
            while (e > 0 && puts_[e - 1].line == puts_[k].line && puts_[e - 1].y == puts_[k].y && blank(e - 1)) e--;
            last_x = puts_[e].x;
            if (puts_[k].y >= y0 && (puts_[k].y < y1 || (puts_[k].y == y1 && x1 > last_x)) && (puts_[k].y > y0 || x0 <= last_x)) to[at++] = '\n';
            continue;
        }
        if (blank(k) || p + letters[puts_[k].letter].wide <= from || p + letters[puts_[k].letter].wide > upto) continue;
        strcpy(to + at, letters[puts_[k].letter].bytes);
        at += (int) strlen(to + at);
    }
    return at;
}
static int run(const char *program, const char *file, int x0, int y0, int x1, int y1, int by, char *to)
{
    char command[1000];
    int k = 0, r;
    FILE *p;
    snprintf(command, sizeof command, "'%s' %d %d %d %d %d %d %d %s < '%s'", program, cols, rows, x0, y0, x1, y1, by, top < 0 ? "1000000" : "", file);
    p = popen(command, "r");
    if (!p) return -1;
    while ((r = (int) fread(to + k, 1, (size_t) (MOST * 4 - k), p)) > 0) k += r;
    return pclose(p) ? -1 : k;
}
int main(int argc, char **argv)
{
    static char want[MOST * 5], got[MOST * 5], file[4096];
    int count, k, j, wrong = 0, tried = 0;
    if (argc == 4 && !strcmp(argv[1], "bytes")) {
        state = strtoull(argv[2], NULL, 0);
        cols = atoi(argv[3]);
        rows = 20;
        screen(stdout);
        return 0;
    }
    if (argc != 5 || strcmp(argv[1], "check")) { fprintf(stderr, "usage: selagree check JPTEXT SEED COUNT\n"); return 2; }
    state = strtoull(argv[3], NULL, 0);
    count = atoi(argv[4]);
    snprintf(file, sizeof file, "%s.%s.bytes", argv[2], argv[3]);
    for (k = 0; k < count && wrong < 5; k++) {
        FILE *f = fopen(file, "wb");
        if (!f) return 2;
        cols = 2 + any(25);
        rows = 2 + any(9);
        screen(f);
        fclose(f);
        top = any(3) ? puts_[0].y : 0;                  /* two of three with the lines above */
        if (top > 0) top = 0;
        for (j = 0; j < 6; j++) {
            int x0 = any(cols + 1), y0 = top + any(rows - top), x1 = any(cols + 1), y1 = top + any(rows - top), by = 1 + j / 2, w, g;
            if (by == 1) {
                if (y1 < y0 || (y1 == y0 && x1 < x0)) w = expected(x1, y1, x0, y0, want);
                else if (x0 == x1 && y0 == y1) continue;
                else w = expected(x0, y0, x1, y1, want);
            } else {                                    /* a click on a character */
                int c = any(n), a, b;
                if (puts_[c].letter < 0 || puts_[c].y < top || blank(c)) continue;
                x0 = x1 = puts_[c].x + any(letters[puts_[c].letter].wide);
                y0 = y1 = puts_[c].y;
                a = b = c;
                if (by == 2) word(c, &a, &b);
                while (by == 3 && a > 0 && puts_[a - 1].line == puts_[c].line && puts_[a - 1].y >= top) a--;
                while (by == 3 && b + 1 < n && puts_[b + 1].line == puts_[c].line && puts_[b + 1].letter >= 0) b++;
                w = expected(puts_[a].x, puts_[a].y, by == 3 ? cols + 1 : puts_[b].x + letters[puts_[b].letter].wide, puts_[b].y, want);
            }
            g = run(argv[2], file, x0, y0, x1, y1, by, got);
            tried++;
            if (g != w || memcmp(got, want, (size_t) w)) {
                want[w] = 0;
                got[g < 0 ? 0 : g] = 0;
                printf("seed %s, screen %d, %d by %d, from %d %d to %d %d by %d: \"%s\", and not \"%s\"\n", argv[3], k, cols, rows, x0, y0, x1, y1, by, got, want);
                wrong++;
                break;
            }
        }
    }
    printf("%d parts, %d wrong\n", tried, wrong);
    return wrong != 0;
}

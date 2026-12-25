/* wrapagree.c - random lines, and the rows they make at another width
 *
 *   wrapagree text SEED KIND            the bytes for a terminal of 40 columns
 *   wrapagree rows SEED KIND WIDTH...   its rows, as they are to be when it has
 *           had each of these widths, one after the other
 *   wrapagree sizes SEED                three sizes, COLUMNS ROWS each
 *
 * KIND is plain, for characters of one column only; wide, with others too; or
 * cursor: the same, and the cursor stays behind a last line, which is not
 * wrapped again but cut.  This is the model: a line is wrapped from its start,
 * whatever it was before.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { LINES = 60, LONGEST = 420, FIRST = 40 };
static unsigned long long state;
static int any(int k)
{
    state = state * 6364136223846793005ULL + 1442695040888963407ULL;
    return (int) ((state >> 33) % (unsigned) k);
}

static const char *const some[] = { "\303\251", "\342\202\254", "\303\266", "\346\274\242", "\345\255\227", "\350\252\236" };
typedef struct { char is[4]; int wide; } One;
static One line[LONGEST];

/* one line: how many characters */
static int make(int number, const char *kind)
{
    int most = strcmp(kind, "plain") == 0 ? 3 : 6, n, len, k;
    char head[16];
    if (number == LINES) len = 45 + any(60);            /* the cursor's: two or three rows */
    else if (any(10) == 0) len = 37;                    /* about one row */
    else len = any(4) != 0 ? any(30) : any(400);
    snprintf(head, sizeof head, "%d:", number);
    for (n = 0; head[n] != 0; n++) { line[n].is[0] = head[n]; line[n].is[1] = 0; line[n].wide = 1; }
    for (k = 0; k < len; k++, n++) {
        int r = any(100);
        line[n].wide = 1;
        if (r < 10) {
            int w = any(most);
            strcpy(line[n].is, some[w]);
            line[n].wide = w >= 3 ? 2 : 1;
        } else {
            line[n].is[0] = (char) (r < 20 && k < len - 1 ? ' ' : 'a' + any(26));
            line[n].is[1] = 0;
        }
    }
    return n;
}

/* the row from character `from` on in `wide` columns: where the next begins */
static int row(int from, int n, int wide)
{
    int used = 0;
    while (from < n && used + line[from].wide <= wide) used += line[from++].wide;
    return from;
}

static void put(int from, int to)
{
    while (to > from && line[to - 1].is[0] == ' ') to--;
    for (; from < to; from++) fputs(line[from].is, stdout);
    putchar('\n');
}

int main(int argc, char **argv)
{
    int k, i;
    if (argc < 3) return 2;
    state = strtoull(argv[2], NULL, 10) * 977 + 5;
    if (strcmp(argv[1], "sizes") == 0) {
        for (i = 0; i < 3; i++) {
            int wide = any(8) == 0 ? 2 + any(5) : 7 + any(70);
            printf("%d %d ", wide, 4 + any(20));
        }
        return 0;
    }
    if (argc < 4) return 2;
    int behind = strcmp(argv[3], "cursor") == 0;
    for (k = 1; k <= LINES; k++) {
        int n = make(k, argv[3]), from = 0, stays = behind && k == LINES;
        if (strcmp(argv[1], "text") == 0) {
            for (i = 0; i < n; i++) {
                if (any(25) == 0) printf("\033[%dm", 30 + any(8));
                fputs(line[i].is, stdout);
            }
            fputs(stays ? "\033[m" : "\033[m\r\n", stdout);
            continue;
        }
        for (i = 0; i < n; i++) if (any(25) == 0) any(8);              /* as above */
        do {
            int to = row(from, n, stays ? FIRST : atoi(argv[argc - 1])), end = to;
            if (stays) for (i = 4; i < argc; i++) {
                int cut = row(from, end, atoi(argv[i]));
                end = cut;
            }
            put(from, end);
            from = to;
        } while (from < n);
    }
    return 0;
}

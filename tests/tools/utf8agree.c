/*
 * utf8agree.c - records of 4 bytes, and which are UTF-8 (stage 11).
 *
 *   utf8agree write RECORDS ANSWERS
 *
 * Every way to put four of the bytes at an edge of Unicode's table 3-7
 * (well-formed UTF-8 byte sequences) in a row.  ANSWERS has a 1 for a record
 * that is well formed and has no zero byte, else a 0.  The answers come from
 * the table, row by row; the editor's text_good works the number out instead.
 */
#include <stdio.h>
#include <string.h>

static const unsigned char table[][8] = {       /* from and to of each byte */
    { 0x01, 0x7F }, { 0xC2, 0xDF, 0x80, 0xBF }, { 0xE0, 0xE0, 0xA0, 0xBF, 0x80, 0xBF },
    { 0xE1, 0xEC, 0x80, 0xBF, 0x80, 0xBF }, { 0xED, 0xED, 0x80, 0x9F, 0x80, 0xBF },
    { 0xEE, 0xEF, 0x80, 0xBF, 0x80, 0xBF }, { 0xF0, 0xF0, 0x90, 0xBF, 0x80, 0xBF, 0x80, 0xBF },
    { 0xF1, 0xF3, 0x80, 0xBF, 0x80, 0xBF, 0x80, 0xBF }, { 0xF4, 0xF4, 0x80, 0x8F, 0x80, 0xBF, 0x80, 0xBF }
};

static int good(const unsigned char *p, int n)
{
    while (n > 0) {
        int row, k, rows = (int)(sizeof table / sizeof *table);

        for (row = 0; row < rows; row++) {
            for (k = 0; k < 4 && table[row][2 * k + 1] != 0; k++)
                if (k >= n || p[k] < table[row][2 * k] || p[k] > table[row][2 * k + 1])
                    break;
            if (k == 4 || table[row][2 * k + 1] == 0)
                break;
        }
        if (row == rows)
            return 0;
        p += k;
        n -= k;
    }
    return 1;
}

int main(int argc, char **argv)
{
    static const unsigned char edge[] = { 0x00, 0x01, 'a', 0x7F, 0x80, 0x8F, 0x90, 0x9F, 0xA0, 0xBF, 0xC0, 0xC1,
        0xC2, 0xDF, 0xE0, 0xE1, 0xEC, 0xED, 0xEE, 0xEF, 0xF0, 0xF1, 0xF3, 0xF4, 0xF5, 0xF8, 0xFF };
    int a, b, c, d, n = (int)sizeof edge;
    FILE *f, *g;

    if (argc != 4 || strcmp(argv[1], "write") != 0 || (f = fopen(argv[2], "wb")) == NULL
        || (g = fopen(argv[3], "w")) == NULL) {
        fprintf(stderr, "usage: utf8agree write RECORDS ANSWERS\n");
        return 2;
    }
    for (a = 0; a < n; a++)
        for (b = 0; b < n; b++)
            for (c = 0; c < n; c++)
                for (d = 0; d < n; d++) {
                    unsigned char r[4];

                    r[0] = edge[a];
                    r[1] = edge[b];
                    r[2] = edge[c];
                    r[3] = edge[d];
                    fwrite(r, 1, 4, f);
                    fputc('0' + good(r, 4), g);
                }
    fputc('\n', g);
    return fclose(f) != 0 || fclose(g) != 0;
}

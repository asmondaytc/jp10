/* wholepictures.c - does each picture that jpterm sent show one state of its program?
 *
 *   wholepictures FILE ROWS
 *
 * FILE is what jpterm sent to the X server (tests/tools/xfake, raw).  Its program gives every
 * row the same background, another in each picture (tests/jpterm/flagdrive.j10), so a
 * picture with two of them shows the half of one and the half of the next.  jpterm draws the
 * rows from the top, and a piece that is not further down begins another picture.
 * Prints how many pictures there were, and how many of them were mixed. */
#include <stdio.h>
#include <stdlib.h>

enum { HIGH = 18, MOST = 200, GCS = 64 };
static unsigned char all[64 << 20];
static unsigned gc_id[GCS], gc_back[GCS], row[MOST];
static int seen[MOST];

static unsigned four(const unsigned char *p) { return p[0] | p[1] << 8 | p[2] << 16 | (unsigned) p[3] << 24; }
static int two(const unsigned char *p) { return p[0] | p[1] << 8; }

static unsigned *back_of(unsigned gc)
{
    int k;
    for (k = 0; k < GCS - 1 && gc_id[k] && gc_id[k] != gc; k++) ;
    gc_id[k] = gc;
    return &gc_back[k];
}

int main(int argc, char **argv)
{
    FILE *f = argc == 3 ? fopen(argv[1], "rb") : NULL;
    long size, at;
    int rows = argc == 3 ? atoi(argv[2]) : 0, pictures = 0, mixed = 0, last_x = 1 << 20, last_y = 1 << 20, begun = 0, y, k;
    if (!f || rows < 1 || rows > MOST) { fprintf(stderr, "usage: wholepictures FILE ROWS\n"); return 2; }
    size = (long) fread(all, 1, sizeof all, f);
    if (size < 12 || size == sizeof all) { fprintf(stderr, "wholepictures: %ld bytes\n", size); return 2; }
    at = 12 + (two(all + 6) + 3) / 4 * 4 + (two(all + 8) + 3) / 4 * 4;
    for (;;) {
        const unsigned char *r = all + at, *v;
        long bytes = at + 8 <= size ? 4L * two(r + 2) : 0;
        long head = bytes ? 4 : 8;
        int x, end;
        if (at + 8 <= size && !bytes) bytes = 4L * four(r + 4);     /* a long one */
        end = !bytes || at + bytes > size;
        if (!end && (r[0] == 55 || r[0] == 56)) {                   /* a GC is made, or changed */
            unsigned mask;
            v = r + head + (r[0] == 55 ? 8 : 4);
            mask = four(v);
            for (k = 0, v += 4; k < 4; k++)
                if (mask & 1u << k) { if (k == 3) *back_of(four(r + head)) = four(v); v += 4; }
        }
        if (end || r[0] == 72) {
            x = end ? 0 : (short) two(r + head + 12);
            y = end ? 0 : (short) two(r + head + 14);
            if (begun && (end || y < last_y || (y == last_y && x <= last_x))) {
                int whole = 1, all_there = 1;
                for (k = 0; k < rows; k++) { all_there &= seen[k]; whole &= row[k] == row[0]; }
                if (all_there) { pictures++; mixed += !whole; }
            }
            if (end) break;
            begun = 1;
            last_x = x;
            last_y = y;
            if (x == 0 && y >= 0 && y / HIGH < rows) { row[y / HIGH] = *back_of(four(r + head + 4)); seen[y / HIGH] = 1; }
        }
        at += bytes;
    }
    printf("%d pictures, %d mixed\n", pictures, mixed);
    return 0;
}

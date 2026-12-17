/*
 * bytes.c - write test files for cat (chapter 10).
 *
 *   bytes FILE COUNT SEED
 *
 * writes COUNT bytes, made from SEED, to FILE, or to standard output when
 * FILE is "-".  The same COUNT and SEED always give the same bytes, and
 * every value from 0 to 255 turns up, so a copy that changes any byte,
 * drops one or adds one is caught by cmp.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv)
{
    unsigned long long state, count, i;
    FILE *f;

    if (argc != 4) {
        fprintf(stderr, "usage: bytes FILE COUNT SEED\n");
        return 2;
    }
    count = strtoull(argv[2], NULL, 10);
    state = strtoull(argv[3], NULL, 10) * 2654435761ULL + 1;
    f = strcmp(argv[1], "-") == 0 ? stdout : fopen(argv[1], "wb");
    if (f == NULL) {
        fprintf(stderr, "bytes: cannot write %s\n", argv[1]);
        return 2;
    }
    for (i = 0; i < count; i++) {
        state ^= state >> 12;
        state ^= state << 25;
        state ^= state >> 27;
        putc((int)((state * 2685821657736338717ULL) >> 56), f);
    }
    if (fclose(f) != 0) {
        fprintf(stderr, "bytes: cannot finish %s\n", argv[1]);
        return 2;
    }
    return 0;
}

/*
 * globagree.c - random patterns and names, and what fnmatch says of
 * them, for checking the files library's path_match (stage 9).  It
 * shares no code with jp10.
 *
 *   globagree DIR COUNT
 *
 * writes DIR/glob.in: COUNT pairs, each a pattern and a name ending in a
 * zero byte; and DIR/glob.want: one line each, 1 if fnmatch(pattern, name,
 * 0) matches, else 0.  The bytes are few, so that patterns often match:
 * letters, a dot, *, ?, [, ], !, ^, - and a backslash.
 */
#include <fnmatch.h>
#include <stdio.h>
#include <stdlib.h>

static unsigned long long seed = 0x9E3779B97F4A7C15ULL;

static unsigned rnd(unsigned n)
{
    seed ^= seed >> 12;
    seed ^= seed << 25;
    seed ^= seed >> 27;
    return (unsigned)((seed * 2685821657736338717ULL) >> 33) % n;
}

int main(int argc, char **argv)
{
    static const char pat_bytes[] = "abcab.*?[]!^-\\";
    static const char name_bytes[] = "abc.-]![^*?\\";
    char path[1024], pat[16], name[16];
    FILE *in, *want;
    int count, i, k, n;

    if (argc != 3) {
        fprintf(stderr, "usage: globagree DIR COUNT\n");
        return 2;
    }
    count = atoi(argv[2]);
    snprintf(path, sizeof path, "%s/glob.in", argv[1]);
    in = fopen(path, "wb");
    snprintf(path, sizeof path, "%s/glob.want", argv[1]);
    want = fopen(path, "w");
    if (in == NULL || want == NULL) {
        fprintf(stderr, "globagree: cannot write in %s\n", argv[1]);
        return 1;
    }
    for (i = 0; i < count; i++) {
        n = (int)rnd(7);
        for (k = 0; k < n; k++)
            pat[k] = pat_bytes[rnd(sizeof pat_bytes - 1)];
        pat[n] = '\0';
        n = (int)rnd(6);
        for (k = 0; k < n; k++)
            name[k] = name_bytes[rnd(sizeof name_bytes - 1)];
        name[n] = '\0';
        fputs(pat, in);
        fputc('\0', in);
        fputs(name, in);
        fputc('\0', in);
        fprintf(want, "%d\n", fnmatch(pat, name, 0) == 0);
    }
    fclose(in);
    fclose(want);
    return 0;
}

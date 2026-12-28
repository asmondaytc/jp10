/*
 * bitopsagree.c - bits counted and changed by gcc's builtins and plain C, for
 * checking the bitops library.  It shares no code with jp10 or lib/.
 *
 *   bitopsagree DIR COUNT SEED   writes DIR/bitops.data, a number and the number
 *                                of a bit, and DIR/bitops.want, a line for each:
 *                                the two, how many bits are 1, leading zeros,
 *                                trailing zeros, the bit, and the number with it
 *                                set, cleared and flipped.  First 0, all ones and
 *                                every single bit, each with every bit; then COUNT
 *                                random numbers, every other one cut at a random
 *                                place on both sides, each with a random bit.
 *
 * Its last line on standard output is how many lines there are.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static FILE *data, *want;
static long lines;

static void one(uint64_t x, int bit)
{
    uint64_t both[2], m = (uint64_t)1 << bit;

    both[0] = x;
    both[1] = (uint64_t)bit;
    fwrite(both, sizeof both, 1, data);
    /* (C gives no answer for 0; lzcnt and tzcnt say 64) */
    fprintf(want, "%llu %d %d %d %d %d %llu %llu %llu\n", (unsigned long long)x, bit,
            __builtin_popcountll(x), x == 0 ? 64 : __builtin_clzll(x),
            x == 0 ? 64 : __builtin_ctzll(x), (x & m) != 0, (unsigned long long)(x | m),
            (unsigned long long)(x & ~m), (unsigned long long)(x ^ m));
    lines++;
}

static uint64_t state;

static uint64_t rnd(void)               /* splitmix64 */
{
    uint64_t z = state += 0x9E3779B97F4A7C15ULL;

    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
    return z ^ (z >> 31);
}

int main(int argc, char **argv)
{
    char path[4096];
    long k, count;
    int i, j;

    if (argc != 4) {
        fprintf(stderr, "usage: bitopsagree DIR COUNT SEED\n");
        return 2;
    }
    count = atol(argv[2]);
    state = strtoull(argv[3], NULL, 10);
    snprintf(path, sizeof path, "%s/bitops.data", argv[1]);
    data = fopen(path, "wb");
    snprintf(path, sizeof path, "%s/bitops.want", argv[1]);
    want = fopen(path, "w");
    if (data == NULL || want == NULL) {
        perror("bitopsagree");
        return 1;
    }
    for (j = 0; j < 64; j++) {
        one(0, j);
        one(~(uint64_t)0, j);
        for (i = 0; i < 64; i++)
            one((uint64_t)1 << i, j);
    }
    for (k = 0; k < count; k++) {
        uint64_t x = rnd(), cut = rnd();

        if (k % 2 == 1)
            x = x >> (cut & 63) << (cut >> 6 & 63);
        one(x, (int)(cut >> 12 & 63));
    }
    if (fclose(data) != 0 || fclose(want) != 0) {
        perror("bitopsagree");
        return 1;
    }
    printf("%ld\n", lines);
    return 0;
}

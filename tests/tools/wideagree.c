/*
 * wideagree.c - the high half of a 64 by 64 bit multiply, from C's __int128,
 * for checking the wide library.  It shares no code with jp10 or lib/.
 *
 *   wideagree DIR COUNT SEED   writes DIR/wide.data, pairs of 64-bit numbers,
 *                              and DIR/wide.want, a line for each pair: a, b,
 *                              the high half unsigned, the high half signed.
 *                              First every edge with every edge (0, the powers
 *                              of 2, one less and one more than each, so -1
 *                              and the largest and smallest signed too, and
 *                              all of these negated), then COUNT random pairs.
 *
 * Its last line on standard output is how many pairs there are.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static FILE *data, *want;
static long pairs;

static void pair(uint64_t a, uint64_t b)
{
    uint64_t both[2];
    unsigned __int128 u = (unsigned __int128)a * b;
    __int128 s = (__int128)(int64_t)a * (int64_t)b;

    both[0] = a;
    both[1] = b;
    fwrite(both, sizeof both, 1, data);
    fprintf(want, "%llu %llu %llu %lld\n", (unsigned long long)a, (unsigned long long)b,
            (unsigned long long)(u >> 64), (long long)(s >> 64));
    pairs++;
}

static uint64_t state;

static uint64_t rnd(void)               /* splitmix64 */
{
    uint64_t z = state += 0x9E3779B97F4A7C15ULL;

    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
    return z ^ (z >> 31);
}

static uint64_t edges[600];
static int nedges;

static void edge(uint64_t v)
{
    int i;

    for (i = 0; i < nedges; i++)
        if (edges[i] == v)
            return;
    edges[nedges++] = v;
}

int main(int argc, char **argv)
{
    char path[4096];
    long k, count;
    int i, j;

    if (argc != 4) {
        fprintf(stderr, "usage: wideagree DIR COUNT SEED\n");
        return 2;
    }
    count = atol(argv[2]);
    state = strtoull(argv[3], NULL, 10);
    snprintf(path, sizeof path, "%s/wide.data", argv[1]);
    data = fopen(path, "wb");
    snprintf(path, sizeof path, "%s/wide.want", argv[1]);
    want = fopen(path, "w");
    if (data == NULL || want == NULL) {
        perror("wideagree");
        return 1;
    }
    edge(0);
    for (i = 0; i < 64; i++)
        for (j = -1; j <= 1; j++) {
            edge(((uint64_t)1 << i) + (uint64_t)(int64_t)j);
            edge(-(((uint64_t)1 << i) + (uint64_t)(int64_t)j));
        }
    for (i = 0; i < nedges; i++)
        for (j = 0; j < nedges; j++)
            pair(edges[i], edges[j]);
    for (k = 0; k < count; k++) {
        uint64_t a = rnd();

        pair(a, rnd());
    }
    if (fclose(data) != 0 || fclose(want) != 0) {
        perror("wideagree");
        return 1;
    }
    printf("%ld\n", pairs);
    return 0;
}

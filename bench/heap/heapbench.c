/* heapbench.c - what heapbench.j10 does, with C's malloc and free */
#include <stdio.h>
#include <stdlib.h>

#define MOST 2000000

static unsigned char *ptrs[MOST];
static long seed = 12345;

static long pick(long upto)
{
    seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
    return (seed >> 8) % upto;
}

static unsigned char *make(long size, unsigned char mark)
{
    unsigned char *p = malloc((size_t)(pick(size) + 1));

    if (p == NULL)
        exit(1);
    p[0] = mark;
    return p;
}

int main(int argc, char **argv)
{
    long count, size, sum = 0;

    if (argc != 3)
        return 2;
    count = atol(argv[1]);
    size = atol(argv[2]);
    if (count < 1 || count > MOST || size < 1)
        return 2;
    for (long k = 0; k < count; k++)
        ptrs[k] = make(size, 1);
    for (long k = 0; k < 2 * count; k++) {
        long at = pick(count);

        sum += ptrs[at][0];
        free(ptrs[at]);
        ptrs[at] = make(size, 2);
    }
    for (long k = 0; k < count; k++) {
        sum += ptrs[k][0];
        free(ptrs[k]);
    }
    printf("%ld\n", sum);
    return 0;
}

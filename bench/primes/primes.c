/* primes: how many primes there are below N, by a table and two loops
 * (the sieve of Eratosthenes).  The same plain program as primes.j10 and
 * primes.py, for the benchmark.
 *
 *   primes N
 */
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv)
{
    long n, i, j, count;
    unsigned char *table;

    if (argc != 2) {
        fprintf(stderr, "usage: primes N\n");
        return 2;
    }
    n = atol(argv[1]);
    if (n < 2) {
        fprintf(stderr, "primes: N must be a number of 2 or more\n");
        return 2;
    }
    table = malloc((size_t)n);
    if (table == NULL) {
        fprintf(stderr, "primes: no memory\n");
        return 1;
    }
    for (j = 0; j < n; j++)             /* every number starts as a prime */
        table[j] = 0;
    for (i = 2; i * i < n; i++)         /* the multiples of each prime are not */
        if (table[i] == 0)
            for (j = i * i; j < n; j += i)
                table[j] = 1;
    count = 0;                          /* and the rest are counted */
    for (j = 2; j < n; j++)
        if (table[j] == 0)
            count++;
    printf("%ld\n", count);
    free(table);
    return 0;
}

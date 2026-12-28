/* bitsbench.c - the work of bitsbench.j10 with the processor's own instruction for
 * each, in asm so that it is that one, whatever gcc would choose.
 *
 *   bitsbench_c count|lead|trail|test|set|clear|flip COUNT, or 4count and so on */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MIX 0x9E3779B97F4A7C15ULL

#define FROM(name, ins) static inline uint64_t name(uint64_t x, long n) \
    { uint64_t r; (void)n; __asm__(ins " %1, %0" : "=r"(r) : "r"(x) : "cc"); return r; }
#define IN(name, ins) static inline uint64_t name(uint64_t x, long n) \
    { __asm__(ins " %1, %0" : "+r"(x) : "r"(n) : "cc"); return x; }
FROM(count, "popcntq")
FROM(lead, "lzcntq")
FROM(trail, "tzcntq")
IN(set, "btsq")
IN(clear, "btrq")
IN(flip, "btcq")
/* bt leaves the bit in the carry flag */
static inline uint64_t test(uint64_t x, long n)
{
    uint32_t r = 0;

    __asm__("btq %2, %1\n\tsetc %b0" : "+r"(r) : "r"(x), "r"(n) : "cc");
    return r;
}

#define CHAIN(f) do { x = f(x, n); x ^= MIX; } while (--n != 0)
#define ONE(f) sum += f(x, n); x += MIX;
#define FOUR(f) do { ONE(f) ONE(f) ONE(f) ONE(f) } while (--n != 0)
#define BOTH(f) if (strcmp(what, #f) == 0) CHAIN(f); else if (strcmp(what, "4" #f) == 0) FOUR(f); else

/* not in main, which gcc makes small and not fast */
static __attribute__((noinline)) int work(const char *what, long n)
{
    uint64_t x = MIX, sum = 0;

    BOTH(count) BOTH(lead) BOTH(trail) BOTH(test) BOTH(set) BOTH(clear) BOTH(flip)
        return 2;
    printf("%llu %llu\n", (unsigned long long)x, (unsigned long long)sum);
    return 0;
}

int main(int argc, char **argv)
{
    long n;

    if (argc != 3 || (n = atol(argv[2])) < 1)
        return 2;
    return work(argv[1], n);
}

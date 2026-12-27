/* widebench.c - the work of widebench.j10 that C has an instruction for:
 * gcc makes one mulq or imulq of each high half (run.sh checks that).
 *
 *   widebench_c high_u|high_i|ten|4high_u|4high_i|4ten COUNT */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define K 0xC2B2AE3D27D4EB4FULL
#define MIX 0x9E3779B97F4A7C15ULL

static uint64_t high_u(uint64_t a, uint64_t b) { return (uint64_t)((unsigned __int128)a * b >> 64); }
static uint64_t high_i(uint64_t a, uint64_t b)
{
    return (uint64_t)((__int128)(int64_t)a * (int64_t)b >> 64);
}
/* a / 10, as gcc mostly writes it; for "/ 10" itself it took div in one of the loops */
static uint64_t ten(uint64_t a, uint64_t b) { (void)b; return high_u(a, 0xCCCCCCCCCCCCCCCDULL) >> 3; }

#define CHAIN(f) do { x = f(x, K); x ^= MIX; } while (--n != 0)
#define ONE(f) sum += f(x, K); x += MIX;
#define FOUR(f) do { ONE(f) ONE(f) ONE(f) ONE(f) } while (--n != 0)

/* not in main, which gcc makes small and not fast */
static __attribute__((noinline)) int work(const char *what, long n)
{
    uint64_t x = MIX, sum = 0;

    if (strcmp(what, "high_u") == 0) CHAIN(high_u);
    else if (strcmp(what, "high_i") == 0) CHAIN(high_i);
    else if (strcmp(what, "ten") == 0) CHAIN(ten);
    else if (strcmp(what, "4high_u") == 0) FOUR(high_u);
    else if (strcmp(what, "4high_i") == 0) FOUR(high_i);
    else if (strcmp(what, "4ten") == 0) FOUR(ten);
    else return 2;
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

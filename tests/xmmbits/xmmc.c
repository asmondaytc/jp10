/* The C side of xmmbits: each function gives back one argument. */
#include <stdint.h>

int64_t first_i(int64_t a) { return a; }
uint64_t first_u(uint64_t a) { return a; }
int64_t seventh_i(int64_t a, int64_t b, int64_t c, int64_t d, int64_t e, int64_t f, int64_t g)
{
    (void)a; (void)b; (void)c; (void)d; (void)e; (void)f;
    return g;
}
uint64_t seventh_u(int64_t a, int64_t b, int64_t c, int64_t d, int64_t e, int64_t f, uint64_t g)
{
    (void)a; (void)b; (void)c; (void)d; (void)e; (void)f;
    return g;
}

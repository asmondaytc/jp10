/* given.c - C functions that take callbacks which may be NULL (stage 11). */
typedef int (*asked)(int);

/* 1 for each callback called, 0 for each that is NULL, as digits */
int two(asked f, int n, asked g)
{
    return (f != 0 ? f(n) : 0) * 10 + (g != 0 ? g(n) : 0);
}

/* the same, with both on the stack */
int last(long a, long b, long c, long d, long e, long n, asked f, asked g)
{
    return two(f, (int)(a + b + c + d + e + n), g);
}

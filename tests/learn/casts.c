/* casts.c: pointers C passes as another kind without a word, and divisions
 * whose answer C cuts, for jp10 learn's tests */
#include <stdlib.h>
#include <string.h>

struct two {
    int a, b;
};

/* int * to void * */
void wipe(int *a, long n)
{
    memset(a, 0, (size_t)n * sizeof *a);
}

/* const int * to const void * */
int alike(const int *a, const int *b)
{
    return memcmp(a, b, 16) == 0;
}

/* a void * result, returned as a struct's */
struct two *room(void)
{
    return malloc(sizeof(struct two));
}

/* a void * result into a struct's, and a struct's to memcpy and free */
long sum_two(const int *a)
{
    struct two *t = malloc(sizeof *t);
    long sum = 0;

    if (t != NULL) {
        memcpy(t, a, sizeof *t);
        sum = (long)t->a + t->b;
        free(t);
    }
    return sum;
}

/* a division whose whole answer is used is written */
int both(int x, int y)
{
    if (y < 1)
        return 0;
    return x / y + x % y;
}

/* and one C cuts to a smaller type is refused (decision 1) */
int cut_quotient(unsigned long x, unsigned long y)
{
    return (int)(x / y);
}

int cut_remainder(long x, long y)
{
    return (int)(x % y);
}

signed char cut_int(int x, int y)
{
    return (signed char)(x / y);
}

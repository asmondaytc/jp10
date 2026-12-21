/* Calls to the C library, through use cstd and use cmath (jp10 learn, part 3) */
#include <math.h>
#include <stdio.h>
#include <string.h>

double distance(double x, double y)
{
    return sqrt(x * x + y * y);
}

long text_length(const char *s)
{
    return (long)strlen(s);
}

int same_text(const char *a, const char *b)
{
    return strcmp(a, b) == 0;
}

void show(long n, double d)
{
    printf("n is %ld, d is %f\n", n, d);
}

/* perror is in C's library, but not in what use cstd declares: refused */
void complain(const char *what)
{
    perror(what);
}

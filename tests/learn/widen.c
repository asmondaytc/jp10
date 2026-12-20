/* widen.c: values gcc widens, for jp10 learn's tests */
long low_byte(signed char c)
{
    return (unsigned char)c;
}

long pick(const int *a, int i)
{
    return a[i];
}

unsigned long wide(int x)
{
    return (unsigned)x;
}

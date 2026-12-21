/* inplace.c: a lea gcc writes in place, for jp10 learn's tests.  The
 * register goes in under one name and comes out under another. */
unsigned long times25(unsigned long a)
{
    unsigned long five = a * 5;
    unsigned long t25 = five * 5;
    return t25;
}

unsigned long plus9(unsigned long a, unsigned long b)
{
    unsigned long nine = a * 9;
    unsigned long more = nine + b * 4;
    return more ^ b;
}

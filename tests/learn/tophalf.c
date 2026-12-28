/* tophalf.c: gcc's one-operand multiplies, whose top half is a call to JP10's
 * library wide, for jp10 learn's tests.  The call destroys rcx, rsi, rdi and
 * r8, which gcc's instruction leaves alone: here values live on in each. */
unsigned long top(unsigned long a, unsigned long b)
{
    return (unsigned long)((unsigned __int128)a * b >> 64);
}

long kept_signed(long a, long b, long c, long d)
{
    return (a / 10) ^ (b / 7) ^ c ^ (d % 1000);
}

unsigned long kept_unsigned(unsigned long a, unsigned long b, unsigned long c, unsigned long d)
{
    return (a / 10) ^ (b / 100) ^ c ^ (d % 1000);
}

/* rdx holds a pointer first, and then the top half */
long digits_into(unsigned long n, long start, long *last)
{
    long count = start;

    while (n != 0) {
        n /= 10;
        count++;
    }
    *last = count;
    return count;
}

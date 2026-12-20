/* 12. One file with five functions that call each other */
long gcd(long a, long b)
{
    while (b != 0) {
        long t = a % b;
        a = b;
        b = t;
    }
    return a;
}

long lcm(long a, long b)
{
    if (a == 0 || b == 0)
        return 0;
    return a / gcd(a, b) * b;
}

int is_prime(long n)
{
    if (n < 2)
        return 0;
    for (long d = 2; d * d <= n; d++)
        if (n % d == 0)
            return 0;
    return 1;
}

long next_prime(long n)
{
    do
        n++;
    while (!is_prime(n));
    return n;
}

long sum_primes(long below)
{
    long sum = 0;

    for (long p = next_prime(1); p < below; p = next_prime(p))
        sum += p;
    return sum;
}

long lcm_of_primes(long below)
{
    long l = 1;

    for (long p = 2; p < below; p = next_prime(p))
        l = lcm(l, p);
    return l;
}

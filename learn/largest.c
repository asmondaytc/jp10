/* 3. The largest number in an array, and its average as a decimal */
int largest(const int *a, long n)
{
    int best = a[0];

    for (long i = 1; i < n; i++)
        if (a[i] > best)
            best = a[i];
    return best;
}

double average(const int *a, long n)
{
    long sum = 0;

    if (n == 0)
        return 0.0;
    for (long i = 0; i < n; i++)
        sum += a[i];
    return (double)sum / n;
}

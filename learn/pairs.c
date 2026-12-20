/* 5. A loop inside a loop, leaving both at once: the first two numbers
   that add up to sum, as i * 1000 + j, or -1 */
long find_pair(const int *a, long n, int sum)
{
    long i, j;

    for (i = 0; i < n; i++)
        for (j = i + 1; j < n; j++)
            if (a[i] + a[j] == sum)
                goto found;
    return -1;
found:
    return i * 1000 + j;
}

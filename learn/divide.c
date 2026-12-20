/* 10. Division and remainder, by a variable and by 10 */
long divide(long a, long b, long *rest)
{
    *rest = a % b;
    return a / b;
}

int digits(unsigned long n)
{
    int count = 1;

    while (n >= 10) {
        n /= 10;
        count++;
    }
    return count;
}

long digit_sum(long n)
{
    long sum = 0;

    while (n != 0) {
        sum += n % 10;
        n /= 10;
    }
    return sum;
}

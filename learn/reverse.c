/* 4. Reverse an array in place */
void reverse(int *data, long n)
{
    long i = 0, j = n - 1;

    while (i < j) {
        int t = data[i];
        data[i] = data[j];
        data[j] = t;
        i++;
        j--;
    }
}

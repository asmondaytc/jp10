/* 11. and, or, xor and shifts: counting the bits that are set */
int count_bits(unsigned long x)
{
    int n = 0;

    while (x != 0) {
        x &= x - 1;
        n++;
    }
    return n;
}

int parity(unsigned long x)
{
    x ^= x >> 32;
    x ^= x >> 16;
    x ^= x >> 8;
    x ^= x >> 4;
    x ^= x >> 2;
    x ^= x >> 1;
    return x & 1;
}

unsigned long rotate_left(unsigned long x, int k)
{
    return (x << (k & 63)) | (x >> (-k & 63));
}

unsigned set_bits(unsigned flags, unsigned on, unsigned off)
{
    return (flags | on) & ~off;
}

/* 1. Count a letter in some text */
long count_char(const char *s, char c)
{
    long n = 0;

    while (*s != 0) {
        if (*s == c)
            n++;
        s++;
    }
    return n;
}

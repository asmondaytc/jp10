/* 2. The length of a text, and copying one */
long length(const char *s)
{
    long n = 0;

    while (s[n] != 0)
        n++;
    return n;
}

char *copy(char *to, const char *from)
{
    char *start = to;

    while ((*to = *from) != 0) {
        to++;
        from++;
    }
    return start;
}

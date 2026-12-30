#include <stdio.h>
#include <string.h>
typedef struct item { long key; int price; char name[12]; struct item *next; } item;
typedef const unsigned char *Text;
long counter;
static const double table[4] = { 1.5, 2.5, 3.5, 4.5 };
long sum(item *it, long n) { long s = 0; for (long i = 0; i < n; i++) { s += it[i].price * 3 + it->key; } return s; }
int say(Text s, int n)
{
    if (n > 3) { printf("n is %d\n", n); counter += strlen((const char *)s); }
    return s[n] & 0x7F;
}
double pick(int k, double x) { return table[k & 3] * x + (unsigned)k / 7; }
long hash(unsigned char *p, unsigned long b, short c) { p[3] = (unsigned char)c; return (long)(b & 0xFFFFFFFFFFFFFF00ul) ^ -5; }
#ifdef MORE
int more(int a) { return a + MORE; }
#endif

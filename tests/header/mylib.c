/* mylib.c - mylib's functions, built into tests/out/header/libmylib.so. */
#include <stdlib.h>
#include <string.h>
#include "mylib/mylib.h"

struct my_thing { int flags; };

my_thing *my_open(const char *name, int flags)
{
    my_thing *t = malloc(sizeof *t);

    (void)name;
    t->flags = flags;
    return t;
}

int my_close(my_handle h)
{
    int f = h->flags;

    free(h);
    return f;
}

double my_scale(double x, float f, long n, unsigned char c, _Bool b)
{
    return x * f + (double)n + c + (b ? 1000.0 : 0.0);
}

void my_sort(void *base, size_t count, size_t size, my_compare compare)
{
    qsort(base, count, size, compare);
}

int my_printf(const char *format, ...)
{
    va_list ap;
    int n;

    va_start(ap, format);
    n = vprintf(format, ap);
    va_end(ap);
    return n;
}

int my_vprintf(const char *format, va_list ap) { return vprintf(format, ap); }
my_point my_whole(my_point p) { return p; }
long double my_long(long double x) { return x; }
int call(int text) { return text; }
int write(int fd) { return fd; }
int my_text(const char *text) { return (int)strlen(text); }

void my_fill(struct my_nested *n, my_padded *p)
{
    n->a.x = 1;
    n->a.y = -2;
    n->b[3] = 1234567890123LL;
    n->name = "nested";
    n->code = 99;
    p->tag = 'T';
    p->value = 2.5;
    p->n = -7;
}

FILE *my_file(void) { return stdout; }
int my_event(my_value *v) { v->d = 2.5; return ((unsigned long)v & 7) == 0; }
int my_tag(const my_tagged *t, my_tagged **out) { *out = (my_tagged *)t; return t->s[0]; }
void my_hold(struct my_holder *h) { h->kind = 4; h->v.l = 1234567890123L; }
const char *my_name = "mylib";
int my_say(const my_char *text, my_letter end) { return printf("%s%c", text, end); }
my_letter *my_word(my_char **words, const my_int8 *lengths) { return words[0] + lengths[0]; }
int my_more(void) { return MORE_VALUE; }

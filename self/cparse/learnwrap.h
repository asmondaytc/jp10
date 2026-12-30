/*
 * learnwrap.h - a function that learnshow.c and learnwork.c put in place of the
 * C library's own (-Wl,--wrap=realloc).
 */

/*
 * A section whose lines leave out some addresses has bytes that learn_read.c
 * never sets.  Here they are 0, as in learnread.j10.
 */
void *__real_realloc(void *p, size_t size);
void *__wrap_realloc(void *p, size_t size);

void *__wrap_realloc(void *p, size_t size)
{
    size_t old = p != NULL ? malloc_usable_size(p) : 0;
    char *made = __real_realloc(p, size);

    if (made != NULL && malloc_usable_size(made) > old)
        memset(made + old, 0, malloc_usable_size(made) - old);
    return made;
}

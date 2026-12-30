/*
 * learnwrap.h - two functions of the C library that learnshow.c and learnwork.c
 * put in place of its own (-Wl,--wrap=realloc,--wrap=strcmp).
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

/*
 * learn_read.c compares the name of a function also when it has none, and
 * crashes.  gcc writes such functions: the one it makes of an inline function
 * points to another entry for its name.  Status 3 says that the C has no answer
 * here, and the line why; self/learntest.sh counts and prints it.
 */
int __real_strcmp(const char *a, const char *b);
int __wrap_strcmp(const char *a, const char *b);

int __wrap_strcmp(const char *a, const char *b)
{
    if (a == NULL || b == NULL) {
        fflush(NULL);
        fprintf(stderr, "no answer in C: it crashes on a function or a variable that has no name\n");
        exit(3);
    }
    return __real_strcmp(a, b);
}

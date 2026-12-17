/*
 * common.c - helpers used by every step: errors and warnings, memory and
 * the table of register names.
 */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "jp10.h"

/*
 * Print the text made from fmt.  The first line follows "error: ", and
 * every later line (what to do next) is indented by four spaces.
 */
static void print_message(const char *fmt, va_list ap)
{
    char text[2048];
    const char *p;

    vsnprintf(text, sizeof text, fmt, ap);

    for (p = text; *p != '\0'; p++) {
        fputc(*p, stderr);
        if (*p == '\n' && p[1] != '\0')
            fputs("    ", stderr);
    }
    if (p == text || p[-1] != '\n')
        fputc('\n', stderr);
}

void error_at(const char *file, int line, const char *fmt, ...)
{
    va_list ap;

    fprintf(stderr, "%s:%d: error: ", file, line);
    va_start(ap, fmt);
    print_message(fmt, ap);
    va_end(ap);
    exit(1);
}

void warning_at(const char *file, int line, const char *fmt, ...)
{
    va_list ap;

    fprintf(stderr, "%s:%d: warning: ", file, line);
    va_start(ap, fmt);
    print_message(fmt, ap);
    va_end(ap);
}

void error_plain(const char *fmt, ...)
{
    va_list ap;

    fputs("jp10: error: ", stderr);
    va_start(ap, fmt);
    print_message(fmt, ap);
    va_end(ap);
    exit(1);
}

void *xmalloc(size_t size)
{
    void *p = malloc(size == 0 ? 1 : size);

    if (p == NULL)
        error_plain("out of memory\nClose other programs and try again.");
    return p;
}

void *xrealloc(void *old, size_t size)
{
    void *p = realloc(old, size == 0 ? 1 : size);

    if (p == NULL)
        error_plain("out of memory\nClose other programs and try again.");
    return p;
}

char *xstrndup(const char *s, size_t n)
{
    char *p = xmalloc(n + 1);

    memcpy(p, s, n);
    p[n] = '\0';
    return p;
}

char *xstrdup(const char *s)
{
    return xstrndup(s, strlen(s));
}

/* In the same order as the Reg enum in jp10.h. */
const char *const reg_names[REG_COUNT] = {
    "rax", "rbx", "rcx", "rdx", "rsi", "rdi", "rbp", "rsp",
    "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15"
};

Reg reg_lookup(const char *name)
{
    int i;

    for (i = 0; i < REG_COUNT; i++)
        if (strcmp(reg_names[i], name) == 0)
            return (Reg)i;
    return REG_NONE;
}

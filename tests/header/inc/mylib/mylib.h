/* mylib.h - a small C library for the tests of jp10 header (stage 8).
 * It has one of each thing jp10 header turns into a line, or lists. */
#ifndef MYLIB_H
#define MYLIB_H

#include <stdarg.h>
#include <stddef.h>
#include <stdio.h>
#include "more.h"

#define MY_ONE  1
#define MY_HEX  0x20u
#define MY_NEG  (-5)
#define MY_OCT  0755
#define MY_BIG  18446744073709551615ULL
#define MY_TEXT "hello"
#define MY_MAX(a, b) ((a) > (b) ? (a) : (b))
#define loop    7

typedef struct my_point { int x; int y; } my_point;
typedef struct my_thing my_thing;
typedef struct { char tag; double value; short n; } my_padded;
struct my_nested { my_point a; long b[4]; const char *name; int code; };
struct my_bits { unsigned a : 3; };
union my_union { int i; float f; };
/* enum values, given, counted on and worked out; a union with only a typedef */
enum my_colour { MY_RED, MY_GREEN = 5, MY_BLUE, MY_DARK = -1, MY_MASK = 1 << 4 };
typedef union { long l; double d; char c[12]; } my_value;
typedef int (*my_compare)(const void *, const void *);
typedef my_thing *my_handle;

my_thing *my_open(const char *name, int flags);
int my_close(my_handle h);
double my_scale(double x, float f, long n, unsigned char c, _Bool b);
void my_sort(void *base, size_t count, size_t size, my_compare compare);
int my_printf(const char *format, ...);
int my_vprintf(const char *format, va_list ap);
my_point my_whole(my_point p);
long double my_long(long double x);
int call(int text);
int write(int fd);
int my_text(const char *text);
void my_fill(struct my_nested *n, my_padded *p);
FILE *my_file(void);
static inline int my_inline(int x) { return x; }

#endif

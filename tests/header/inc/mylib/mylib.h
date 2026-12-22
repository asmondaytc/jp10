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
/* values that are not a plain number: another name, a sum, a macro called */
#define MY_AT(x)   (0x1000u | (x))
#define MY_AGAIN   MY_ONE
#define MY_SUM     (MY_HEX | MY_GREEN)
#define MY_CENTER  MY_AT(2)
#define MY_LAST    (~0ULL - 1)
#define MY_LOW     (-MY_ONE - 1)
#define SIZEOF_MY_WORD ((int)sizeof(long))
/* texts: with every escape JP10 has, joined, another name, empty, with a
 * comment sign and bytes above 127 */
#define MY_ESCAPES "tab\t line\n return\r back\\ quote\" zero\0 'end'"
#define MY_JOINED  "one " MY_TEXT " \x74wo"
#define MY_TITLE   (MY_JOINED)
#define MY_NOTHING ""
#define MY_HASH    "a  # b = c"
#define MY_ACCENT  "caf\303\251"
/* and those that give no constant: each is listed, with the reason */
#define MY_BELL    "ring\a"
#define MY_FILE    __FILE__
#define MY_WHERE   __func__
#define MY_NAME    my_name
#define MY_EMPTY
#define MY_PI      3.25
#define MY_NOW     my_more()
#define MY_LINE    __LINE__
#define MY_ALIAS   my_more
#define MY_INLINE  static inline
#define MY_HALF    (1 +
#define MY_GONE    5
#undef MY_GONE

typedef struct my_point { int x; int y; } my_point;
typedef struct my_thing my_thing;
typedef struct { char tag; double value; short n; } my_padded;
struct my_nested { my_point a; long b[4]; const char *name; int code; };
struct my_bits { unsigned a : 3; };
union my_union { int i; float f; };
/* enum values, given, counted on and worked out; a union with only a typedef */
enum my_colour { MY_RED, MY_GREEN = 5, MY_BLUE, MY_DARK = -1, MY_MASK = 1 << 4 };
typedef union { long l; double d; char c[12]; } my_value;
typedef union my_tagged { int i; short s[3]; } my_tagged;
struct my_holder { int kind; my_value v; };
typedef int (*my_compare)(const void *, const void *);
typedef my_thing *my_handle;
/* names for char, as GTK's gchar: a pointer to one is a text; and a number of
 * 8 bits that is not char, a pointer to which is none */
typedef char my_char;
typedef my_char my_letter;
typedef signed char my_int8;

extern const char *my_name;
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
int my_event(my_value *v);
int my_tag(const my_tagged *t, my_tagged **out);
void my_hold(struct my_holder *h);
int my_say(const my_char *text, my_letter end);
my_letter *my_word(my_char **words, const my_int8 *lengths);
static inline int my_inline(int x) { return x; }

#endif

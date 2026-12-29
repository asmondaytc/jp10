#!/bin/sh
# self/htest.sh - jp10 header of self/check against ./jp10-seed's.
#
#   sh self/htest.sh [TRANSLATOR]
#
# Each header is given to both: the status, the file written, the messages
# and what is left in TMPDIR have to be the same.  The headers are the
# tests' own (tests/header), one here with a case of each thing header.c
# decides, and some of the system's.  Then main's tests/emptycheck.sh.
# self/broken.sh gives a TRANSLATOR to try, and then it stops at the first
# difference.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
ROOT=$PWD
C=$PWD/jp10-seed
J=$PWD/${1:-self/check}
if [ -z "${JP10_BUILT:-}" ] && [ $# = 0 ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
d=$(TMPDIR="${TMPDIR:-self/scratch}" mktemp -d)
trap 'chmod -R u+rwx "$d"; rm -rf "$d"' EXIT
D=$(cd "$d" && pwd)
mkdir "$D/inc" "$D/bin" "$D/pc" "$D/tmp"
export TMPDIR="$D/tmp" PKG_CONFIG_PATH="$ROOT/tests/header:$D/pc"

cases=0
fail=0
. self/skip.sh
. self/allowed.sh
P=$PATH
# same WHAT ARGUMENTS...: a folder's six random letters are not compared
same() {
    what=$1
    shift
    for t in "$C" "$J"; do
        n=${t##*/}
        (cd "$D/inc" && PATH=$P exec "$t" "$@") > "$D/$n.out" 2> "$D/$n.err"
        echo "status $?" >> "$D/$n.out"
        (cd "$TMPDIR" && ls -A ./* 2> /dev/null; rm -rf "$TMPDIR"/jp10-*) >> "$D/$n.out"
        for f in out err; do
            sed 's/jp10-header-[A-Za-z0-9]*/jp10-header-X/g' "$D/$n.$f" > "$D/$n.$f.x"
        done
    done
    # (but for what self/allowed.list has)
    sed "$allowed" "$D/check.err.x" > "$D/check.err" && cp "$D/check.err" "$D/check.err.x"
    cases=$((cases + 1))
    if ! cmp -s "$D/jp10-seed.out.x" "$D/check.out.x" || ! cmp -s "$D/jp10-seed.err.x" "$D/check.err.x"; then
        fail=$((fail + 1))
        echo "FAIL $what"
        diff "$D/jp10-seed.err.x" "$D/check.err.x" | head -n 10
        diff "$D/jp10-seed.out.x" "$D/check.out.x" | head -n 10
        [ "$J" = "$ROOT/self/check" ] || exit 1
    fi
}

cat > "$D/pc/made.pc" << END
Name: made
Description: a header made for these tests
Version: 1.2
Cflags: -I$D/inc -DMADE=1
END
cat > "$D/pc/plain.pc" << 'END'
Name: plain
Description: no flags
Version: 7
END
mkdir "$D/inc/sub"
cat > "$D/inc/sub/part.h" << 'END'
struct part { int here; };
int in_part(struct part *p, FILE *f, struct tm *t);
#define PART 3
END
cat > "$D/inc/made.h" << 'END'
#ifndef MADE_H
#define MADE_H
#include <stdio.h>
#include <stdarg.h>
#include <stdint.h>
#include <time.h>
#include "sub/part.h"

/* numbers as they are written */
#define N_TEN 10
#define N_HEX 0XfFu
#define N_HEXL 0x1fUL
#define N_OCT 0755
#define N_BAD_OCT 089
#define N_MINUS -7
#define N_ROUND (12)
#define N_ROUND_MINUS ( - 12L )
#define N_MOST 18446744073709551615u
#define N_MORE 18446744073709551616
#define N_LEAST -9223372036854775808
#define N_LESS -9223372036854775809
#define N_HEX_MOST 0xFFFFFFFFFFFFFFFF
#define N_OCT_MOST 01777777777777777777777
#define N_X 0x
#define N_BIN 0b101
#define N_SUM (N_TEN + 1)
#define N_HALF (N_TEN +
#define N_BRACE { 1, 2 }
#define N_SEMI 1;
#define N_SQUARE ("abc"[1])
#define N_BACK )(
#define N_CHAR 'a'
#define N_QUOTE '\''
#define N_CAST ((unsigned char)300)
#define N_FLOAT 1.5f
#define N_EXP 1e3
#define N_LONG_TEXT "0123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789"[2] + zzz
#define N_LONG_TEXT_70 zzz4567890123456789012345678901234567890123456789012345678901234567890
#define N_LINE __LINE__
#define N_LINE2 (__LINE__ + 1)
#define N_VAR a_variable
#define N_CALL f_int()
#define N_ADDRESS (&a_variable)
#define N_SIZEOF sizeof(struct s_plain)
#define N_NEG_ENUM (E_MINUS - 1)
#define N_KEYWORD static
#define N_TYPE unsigned int
#define N_EMPTY
#define N_COUNTER __COUNTER__
#define T_ONE "one"
#define T_JOINED T_ONE "\ttwo\n" "\x41\\\"\r\0z"
#define T_BELL "\a"
#define T_DEL "\177"
#define T_HIGH "\303\251"
#define T_FILE __FILE__
#define T_FUNC __func__
#define T_WIDE L"wide"
#define T_NONE ""
#define T_HASH "a # b ; { ( ["
#define AGAIN 1
#define AGAIN 2
#undef AGAIN
#define AGAIN 3
#define GONE 1
#undef GONE
#define GONE_FUNC(x) x
#undef GONE_FUNC
#define FUNC_THEN(x) x
#undef FUNC_THEN
#define FUNC_THEN 5
#define M_FUNC(x) (x)
#define M_SPACE (4)
#define __KEPT 1
#define _Kept 2
#define _not_kept 3
#define __kept_func(x) x
#define s_plain_too 6
#define s_plain_text "7"

enum { E_ZERO, E_ONE, E_FIVE = 5, E_SIX, E_MINUS = -3, E_SHIFT = (1 << 4) + (2), E_SEVEN = E_SIX + 1 };
enum tagged { E_TAG_A = 10, E_TAG_B, };
typedef enum { E_T_A = 0x7fffffff } e_typedef;
#define E_ONE E_ONE
enum { E_SAME = 8 };
#define E_SAME 0x8
extern int a_variable_2;
enum { E_USES = sizeof a_variable_2, E_USES_2 };
enum outer { E_BIG = 4000000000u, E_LOW = -1 };

typedef int t_int;
typedef unsigned char t_byte;
typedef char t_char;
typedef signed char t_signed;
typedef t_char t_char_again;
typedef long double t_long_double;
typedef float t_float;
typedef double t_double;
typedef _Bool t_bool;
typedef __int128 t_128;
typedef _Complex double t_complex;
typedef void t_void;
typedef struct s_hidden t_hidden;
typedef struct s_hidden *t_hidden_ptr;
typedef const struct s_hidden *t_hidden_const;
typedef struct s_plain { int a; char b; short c; long d; } t_plain;
typedef struct s_plain t_plain_too;
typedef struct { int only; } t_untagged, *t_untagged_ptr;
typedef int (*t_callback)(void *, int);
typedef int t_function(void *);
typedef int t_array[4];
typedef void *t_void_ptr;
typedef char *t_text;
typedef int **t_int_ptr_ptr;
typedef volatile int *t_volatile;
typedef enum tagged t_tagged;
typedef union { int i; double d; } t_union;
typedef union u_tagged { char c[3]; } t_union_tagged;
union u_bare { short s[5]; };
typedef union u_later t_later;
union u_later { int i; };
typedef struct lonely *lonely_ptr;

struct s_bits { unsigned a : 3; int b; };
struct s_nested { struct { int x; } in; };
struct s_nested_union { union { int x; } in; };
struct s_packed { char a; int b; } __attribute__((packed));
struct s_lined { char a; int b __attribute__((aligned(16))); };
struct s_arrays { int a[2][3]; };
struct s_array { int a[7]; char text[E_FIVE + 3]; t_plain two[2]; void *p[2]; };
struct s_holds { t_plain a; struct s_array b; int last; };
struct s_holds_union { int kind; t_union u; };
struct s_holds_holder { struct s_holds_union h; char c; };
struct s_holds_hidden_late { struct s_late *p; };
struct s_late { struct s_bits b; };
struct s_holds_late { struct s_late l; int x; };
struct s_function { int (*call)(int, void *); void (*other)(void); t_callback third; };
struct s_function_two { int *(*call)(int), *other; };
struct s_many { int a, *b, **c, d[3]; const char *e, *const f; unsigned long int g; };
struct s_words { int add; char *text; long mov, reads; };
struct s_empty { };
struct s_flexible { int n; char rest[]; };
struct s_long_double { long double x; };
struct s_self { struct s_self *next, *prev; const struct s_self *const *all; };
struct s_const { const int a; volatile int *b; struct s_plain *restrict c; };
struct s_volatile_inside { volatile t_plain p; };
struct { int no_name; } a_struct;
struct __attribute__((aligned(8))) s_attribute { int a; };
typedef struct s_twice { int a; } t_twice_a, t_twice_b;
typedef struct a_name { int a; } shl;
struct rbx { int a; };
struct s_file { FILE *f; struct tm t; struct tm *tp; time_t when; };
union u_lined { long double x; };
struct both { int a; };
int both(struct both *b);
#define a_function_too 1
int a_function_too_2(void);

extern int a_variable;
int f_int(void);
int f_old();
int f_pre_more(int wrong); int f_pre(int right);
void f_unnamed(t_plain *, t_int, const t_text, t_callback *);
void f_const_text(const t_text one, t_callback *two);
void f_nothing(int);
void f_names(int one, const char *two, unsigned int, struct s_plain *four, char five[], int six[3]);
void f_macro_name(int M_SPACE_, int rax, int mov, int __hidden, int ___x, int _9);
void f_same(int a, int __a, int _a);
void f_long_name(int a123456789012345678901234567890123456789012345678901234567890123456789);
void f_lines(int first,   /* a comment, with a comma */
             int second,
             int third);
void
f_below
    (int below);
int f_callback(int (*compare)(const void *, const void *), t_callback back, t_function *fp, t_function f);
void (*f_returns_function(int x))(int);
t_callback f_returns_callback(void);
int (*f_returns_array(void))[4];
void f_pointer_pointer(int **a, const int **b, int *const *c, void **d, const void *e, const void *const *f, char ****g);
void f_function_pointer_pointer(int (**p)(int));
void f_va(const char *format, ...);
void f_va_list(va_list ap);
void f_whole(t_plain p);
void f_whole_union(t_union u);
t_plain f_returns_whole(void);
const char *f_returns_const(void);
t_hidden *f_hidden(t_hidden_ptr a, t_hidden_const b, const t_hidden *c, struct s_hidden **d);
void f_hidden_tag(struct s_nowhere *a, const struct s_nowhere *b);
void f_types(t_int a, t_byte b, t_char c, t_signed d, t_float e, t_double f, t_bool g, long long h, short i);
void f_pointers(t_int *a, t_byte *b, t_char *c, const t_signed *d, t_float *e, const t_double *f, t_bool *g, t_char_again **h, const t_char *i);
void f_chars(char *a, const char *b, signed char *c, unsigned char **d, char e, signed char f, unsigned char g);
void f_128(t_128 x);
void f_long_double(t_long_double x);
void f_long_double_ptr(t_long_double *x);
void f_complex(t_complex x);
void f_void_ptr(t_void_ptr a, const t_void_ptr b, t_void_ptr *c, t_void *d, t_text e, const t_text *f, t_int_ptr_ptr g, t_volatile h);
void f_array(t_array a, t_array *b);
void f_enum(enum tagged a, enum tagged *b, t_tagged c, const t_tagged *d, e_typedef e, enum outer f);
void f_union(union u_bare *a, t_union *b, const t_union_tagged *c, union u_tagged *d, union u_bare e);
void f_others(FILE *a, const struct tm *b, struct tm **c, time_t d, size_t e, uint8_t f, int64_t g);
void f_lonely(lonely_ptr a, struct lonely *b);
void f_restrict(char *restrict a, const int *restrict b, int *volatile c);
void f_32(int a1, int a2, int a3, int a4, int a5, int a6, int a7, int a8, int a9, int a10, int a11, int a12, int a13, int a14, int a15, int a16, int a17, int a18, int a19, int a20, int a21, int a22, int a23, int a24, int a25, int a26, int a27, int a28, int a29, int a30, int a31, int a32, ...);
void f_33(int a1, int a2, int a3, int a4, int a5, int a6, int a7, int a8, int a9, int a10, int a11, int a12, int a13, int a14, int a15, int a16, int a17, int a18, int a19, int a20, int a21, int a22, int a23, int a24, int a25, int a26, int a27, int a28, int a29, int a30, int a31, int a32, int a33);
void f_34(int a1, int a2, int a3, int a4, int a5, int a6, int a7, int a8, int a9, int a10, int a11, int a12, int a13, int a14, int a15, int a16, int a17, int a18, int a19, int a20, int a21, int a22, int a23, int a24, int a25, int a26, int a27, int a28, int a29, int a30, int a31, int a32, int a33, int a34);
int f_int(void);
int s_plain_too_2(void); int f_same_line(int x); int f_same_line_2(int y);
int __kept_function(int x);
int _Kept_function(int x);
int add(int x);
int read(int fd);
int eprint_2(int x);
int O_WRONLY_2(void);
int SEEK_SET_(void);
void s_plain(void);
void E_SIX_f(int E);
static inline int i_one(int x) { return x; }
static int i_two(int x) { return x; }
static inline int __i_kept(int x) { return x; }
extern inline int i_three(int x) { return x; }
int with_attribute(int x) __attribute__((const));
int (in_round)(int x);
/* names JP10 has, at the end: they would spoil the lines above */
#define mov 1
#define write 2
#define O_RDONLY 77
#define start 3
#define print 5
#define eprint "x"
#define rax "y"
#define f_old 9
#define s_plain "a name that is taken"
#endif
END
awk 'BEGIN { print "struct few {"; for (i = 0; i < 256; i++) print "int a" i ";"; print "};\nstruct many {"
             for (i = 0; i < 257; i++) print "int a" i ";"; print "};\nvoid f(struct few *a, struct many *b);"
             printf "struct parts { int a0"; for (i = 1; i < 64; i++) printf ", a%d", i; print "; };"
             printf "struct parts2 { int a0"; for (i = 1; i < 65; i++) printf ", a%d", i; print "; };" }' > "$D/inc/many.h"
printf '#define ONE 1\nint one(int x);' > "$D/inc/no_end.h"
: > "$D/inc/empty.h"
printf 'int f(int x);\n#error no\n' > "$D/inc/error.h"
printf 'int f(int x;\n' > "$D/inc/wrong.h"
printf '#define TWICE(x) ((x) * 2)\n#define mov 1\nvoid f(long double x);\n' > "$D/inc/left.h"

same "header: made.h" header made made.h made
same "header: its second file" header part sub/part.h made
same "header: 256 fields and more" header many many.h made
same "header: no newline at the end" header no_end no_end.h made
same "header: an empty file" header empty empty.h made
same "header: a file with nothing JP10 can use" header left left.h made
CPATH=. same "header: a file found through the folder ." header no_end no_end.h
same "header: an #error" header error error.h made
same "header: a mistake in the header" header wrong wrong.h made
same "header: mylib" header mylib mylib/mylib.h mylib
same "header: a PKG with no flags" header plain math.h plain
same "header: not found" header made made.h
same "header: a PKG there is not" header made made.h nopkg
same "header: a header there is not" header made nothing.h made
same "header: a name with a '" header "it's" made.h made
same "header: a header with a '" header made "it's.h" made
same "header: a PKG with a '" header made made.h "it's"
same "header: a name that is none" header a-b made.h made
same "header: a name that starts with a digit" header 9a made.h made
same "header: a name JP10 keeps" header mov made.h made
same "header: an empty name" header "" made.h made
same "header: one argument" header made
same "header: four arguments" header made made.h made 4
# Without it both say that it is missing, and nothing more is compared.
has pkg-config "header: the cases with a header from pkg-config, which now only compare what is said without it" || :
same "header: nothing" header
same "header: declarations that are not there" header --again
JP10_SYSCALLS=$D/none same "header: no declarations" header made made.h made
JP10_SYSCALLS="" same "header: an empty JP10_SYSCALLS" header made no_end.h made
printf 'const ONE = 1\n' > "$D/calls"
JP10_SYSCALLS=$D/calls same "header: other declarations" header made no_end.h made

# ---- the tools missing, or stopped
P=$D/bin
for t in sh getconf rm; do ln -s "$(command -v $t)" "$D/bin/$t"; done
same "header: no gcc" header lib ctype.h
same "header: no pkg-config" header lib made.h made
ln -s "$(command -v pkg-config || echo nowhere)" "$D/bin/pkg-config"
cat > "$D/bin/gcc" << 'END'
#!/bin/sh
for a in "$@"; do
    case "$a $FAIL_AT" in
        "-aux-info aux" | "-dD pp" | "-H tree" | "-M find" | "-o probe") exit 1 ;;
        "-o silent") echo "nothing of use" >&2; exit 1 ;;
        "-o run") printf '#!/bin/sh\nexit 3\n' > "$TO"; ;;
        "-M empty") exit 0 ;;
    esac
done
exec /usr/bin/gcc "$@"
END
chmod +x "$D/bin/gcc"
for t in as ld collect2; do ln -s "/usr/bin/$t" "$D/bin/$t" 2> /dev/null; done
for f in aux pp tree find probe silent empty; do
    export FAIL_AT=$f
    same "header: gcc fails, $f" header lib math.h
done
unset FAIL_AT
printf '#!/bin/sh\ncase "$*" in *"-o "*) for a; do [ "$b" = -o ] && o=$a; b=$a; done\nprintf "#!/bin/sh\\nexit 3\\n" > "$o"; chmod +x "$o"; exit 0 ;; esac\nexec /usr/bin/gcc "$@"\n' > "$D/bin/gcc"
same "header: a probe that fails" header lib math.h
rm "$D/bin/gcc" "$D/bin/getconf"
ln -s /usr/bin/gcc "$D/bin/gcc"
same "header: no getconf" header lib ctype.h
P=$PATH

# ---- --again
again() {
    what=$1
    for t in "$C" "$J"; do
        n=${t##*/}
        rm -rf "$D/again"
        mkdir "$D/again"
        [ -z "$2" ] || printf '%b' "$2" > "$D/again/f.j10"
        [ -z "$3" ] || (cd "$D/again" && eval "$3")
        (cd "$D/inc" && exec "$t" header --again "$D/again/f.j10") > "$D/$n.out" 2> "$D/$n.err"
        echo "status $?" >> "$D/$n.out"
        chmod 700 "$D/again"
        (cd "$D/again" && for f in *; do echo "$f"; cat "$f"; done; ls -A "$TMPDIR") >> "$D/$n.out" 2>&1
    done
    cases=$((cases + 1))
    if ! cmp "$D/jp10-seed.out" "$D/check.out" || ! cmp "$D/jp10-seed.err" "$D/check.err"; then
        fail=$((fail + 1))
        echo "FAIL $what"
        diff "$D/jp10-seed.err" "$D/check.err" | head -n 10
        diff "$D/jp10-seed.out" "$D/check.out" | head -n 10
        [ "$J" = "$ROOT/self/check" ] || exit 1
    fi
}
again "--again" '# Made by: jp10 header made made.h made\n'
again "--again, no PKG" '\n\n\n# Made by: jp10 header  lib \t ctype.h \r\nlibrary lib\n'
again "--again, one word" '# Made by: jp10 header made\n'
again "--again, four words" '# Made by: jp10 header made made.h made more\n'
again "--again, the twelfth line" '\n\n\n\n\n\n\n\n\n\n\n# Made by: jp10 header no_end no_end.h made'
again "--again, the thirteenth" '\n\n\n\n\n\n\n\n\n\n\n\n# Made by: jp10 header no_end no_end.h made'
again "--again, no such line" 'program x\n'
again "--again, an empty file" '' ': > f.j10'
again "--again, no file" ''
again "--again, a header with nothing JP10 can use" '# Made by: jp10 header made left.h made\n'
again "--again, a header there is not" '# Made by: jp10 header made nothing.h made\n'
if not_root "header: --again in a folder and with a file that are shut"; then
    again "--again, a folder it cannot write in" '# Made by: jp10 header made no_end.h made\n' 'chmod 500 .'
    again "--again, a file it cannot read" '# Made by: jp10 header made no_end.h made\n' 'chmod 000 f.j10'
fi
again "--again, FILE.new is a folder" '# Made by: jp10 header made no_end.h made\n' 'mkdir f.j10.new'

# ---- the system's own
for h in ctype.h math.h stdio.h stdlib.h string.h time.h pthread.h sys/socket.h netdb.h elf.h; do
    same "header: $h" header lib $h
done

# ---- a message is whole, however long: at its end stands what to do
long=$(printf '%0200d' 0 | tr 0 h)
path=x.h
for i in 1 2 3 4 5 6 7 8 9 10 11 12; do path=$long/$path; done
same "a header that is not there, with a path of 2,400 bytes" header made "$path"
size=$(wc -c < "$D/jp10-seed.err")
[ "$size" -gt 2100 ] || {
    fail=$((fail + 1))
    echo "FAIL the message with a path of 2,400 bytes has $size"
}

# ---- a header there is nothing to take from: main's own test, which knows what is said
said=$(sh "$ROOT/tests/emptycheck.sh" "$J" "$D/empty" 2>&1) || {
    fail=$((fail + 1))
    echo "FAIL tests/emptycheck.sh: $said"
}

echo "header-cases $cases"
echo "skipped $skipped"
echo "header-fail $fail"
[ "$fail" -eq 0 ]

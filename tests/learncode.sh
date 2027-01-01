#!/bin/sh
# C that jp10 learn once crashed on or refused without need, for sections 12 and 24
# of tests/run_tests.sh.
#
#   sh tests/learncode.sh JP10 FOLDER PART
#
# JP10 is the jp10-seed to test, with its whole path, and FOLDER a scratch folder.
# Nothing is printed and the status is 0 when PART is right; else what is wrong.
#
#   inline    an inline function that has code of its own too: its entry has no name
#             and points to the one that has it
#   clone     a function and gcc's clone of it have one name, and only the first is
#             written
#   nameless  a function that gets a name from nowhere stops it
#   jump      goto *p has no target, and is refused
#   multiply  a multiply with three operands only writes its last
#   unnamed   a function with a parameter that has no name is refused, and no other for it
#   longcall  a call goes to the function it names, whatever its length and letters
#   second    a long variable name that needs a second one gets it
#   twonames  two variables that differ only after many letters keep their names
#   keptnote  gcc's instruction stands beside its line, however many lines there are
#   ownnote   what is said of a refused function does not turn up in the next one
#   longtype  two structs that differ only after many letters stay two
#   bits      the numbers a test of bits is for: none, and up to the last bit
#   widecast  a number of the other sign goes into a wide multiply with its as
#   divisor   what a wide multiply divides by, and what, is said only when both numbers
#             are still those of the last write before it
#   multiple  7 * (x / 7), which gcc works out as 8 * q - q, does not stop --check in the
#             middle, and what may really overflow still stops it
#   folder    a folder with the name of a C file cannot be opened
[ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ] || { echo "usage: sh tests/learncode.sh JP10 FOLDER PART" >&2; exit 2; }
export SHELL=/bin/sh LC_ALL=C
jp10=$1 part=$3
rm -rf "$2"
mkdir -p "$2/tmp" || exit 2
out=$(cd "$2" && pwd)
export TMPDIR="$out/tmp"

wrong() { echo "$*"; exit 1; }

# learns NAME STATUS OPTION...: $out/NAME.c in JP10, in $out/NAME.j10
learns() {
    name=$1 want=$2
    shift 2
    "$jp10" learn "$out/$name.c" "$@" > "$out/$name.j10" 2> "$out/$name.err"
    status=$?
    [ $status = "$want" ] || wrong "$name.c: status $status, $(head -2 "$out/$name.err" | tr '\n' ' ')"
}

# code NAME FUNCTION: its declaration and code in NAME.j10, without the comments
code() {
    sed 's/ *#.*//' "$out/$1.j10" | awk -v name="$2" '
        /^    public / { on = index($0, "public " name "(") > 0 }
        /^code/ { on = 0 }
        $0 == "function " name " {" { on = 1 }
        on { print }
        /^}/ { on = 0 }'
}

# same FUNCTION NAME OTHER: the same code in both, and not empty
same() {
    code "$2" "$1" > "$out/one"
    code "$3" "$1" > "$out/other"
    grep -q "^function $1 {" "$out/one" || wrong "$2.c: $1 is not written"
    cmp -s "$out/one" "$out/other" || wrong "$1 differs: $(diff "$out/one" "$out/other" | head -4 | tr '\n' ' ')"
}

inline() {
    cat > "$out/both.c" << 'END'
#define INLINE inline __attribute__((always_inline))
#define OUTER INLINE
extern long steep(long start);
extern long outer(long first);
INLINE long steep(long start) { long high = start * 3; if (start > 4) { long more = high + start; high = more * more; } return high; }
OUTER long outer(long first) { return steep(first) + first; }
long third(long at) { return outer(at) * 2; }
END
    # third uses outer: only a function that is inlined somewhere loses its name
    # The same with a function that is not inline: it has a name of its own
    sed 's/^#define INLINE .*/#define INLINE/' "$out/both.c" > "$out/steep.c"
    sed 's/^#define OUTER .*/#define OUTER/' "$out/both.c" > "$out/outer.c"
    learns both 0
    learns steep 0
    learns outer 0
    same steep both steep
    same outer both outer
}

clone() {
    cat > "$out/clone.c" << 'END'
static __attribute__((noinline)) long walk(long *p, long n) { if (p == 0) return 0; long s = 0; for (long i = 0; i < n; i++) { s += p[i] * i; if (s > 1000) s = s / 3; if (s == 77) s = p[0] / (n + 1); } return s; }
long five(long *p) { return walk(p, 5) + 1; }
long any(long *p, long n) { return walk(p, n) * 2; }
END
    cp "$out/clone.c" "$out/plain.c"
    learns clone 1 -- -fipa-cp -fipa-cp-clone
    grep -q 'call walk\.constprop' "$out/clone.j10" || wrong "gcc made no clone of walk"
    learns plain 0
    same walk clone plain
    same any clone plain
}

nameless() {
    echo 'long once(long a) { return a + 1; }' > "$out/nameless.c"
    mkdir "$out/bin"
    printf '#!/bin/sh\n%s "$@" | sed "/DW_AT_name .*once/d"\n' "$(command -v objdump)" > "$out/bin/objdump"
    chmod +x "$out/bin/objdump"
    PATH=$out/bin:$PATH
    learns nameless 1
    [ ! -s "$out/nameless.j10" ] || wrong "it printed $(head -1 "$out/nameless.j10")"
    grep -q '^ *a function without a name$' "$out/nameless.err" || wrong "it said $(head -2 "$out/nameless.err" | tr '\n' ' ')"
}

jump() {
    echo 'long leave(long a, void *p) { if (a > 5) return 7; goto *p; }' > "$out/jump.c"
    learns jump 1
    grep -q '^#   why:  a jump out of the function (gcc: jmp' "$out/jump.j10" || wrong "$(grep 'why:' "$out/jump.j10")"
}

multiply() {
    cat > "$out/multiply.c" << 'END'
int times(int c) { return c * 100; }
unsigned scale(unsigned c) { return c * 100; }
int cut(long c) { int low = c; return low * low; }
END
    learns multiply 1
    for name in times scale; do
        code multiply $name > "$out/one"
        grep -q "^    imul 100, " "$out/one" || wrong "$name: $(grep 'why:' "$out/multiply.j10")"
    done
    # A multiply with two operands reads the one it writes, and this one was a long
    grep -q "^#   why: .*imull .* reads the low 32 bits" "$out/multiply.j10" || wrong "cut is not refused for its multiply"
}

# tests/learn/unnamed has a C file, and what objdump said of it with a few places damaged:
# the name of hash's first parameter is gone.  (Seed 76 of self/learntest.sh found it.)
unnamed() {
    cp tests/learn/unnamed/unnamed.c "$out/unnamed.c"
    mkdir "$out/bin"
    cat > "$out/bin/objdump" << END
#!/bin/sh
case \$1 in --dwarf=info) said=info ;; --dwarf=loc) said=loc ;; -d) said=code ;; -s) said=data ;; *) said=lines ;; esac
cat "$PWD/tests/learn/unnamed/\$said"
END
    chmod +x "$out/bin/objdump"
    PATH=$out/bin:$PATH
    learns unnamed 1
    sed -n '/^# hash: not written/,/why:/p' "$out/unnamed.j10" | grep -q '^#   why:  parameter 1 has no name$' \
        || wrong "hash: $(sed -n '/^# hash:/,/why:/p' "$out/unnamed.j10" | tail -1)"
    # (the others are refused as well, each for a reason of its own: the type of k is gone too)
    for each in "sum an index scaled by 1" "say a variable on the stack" "pick the parameter k is a type"; do
        sed -n "/^# ${each%% *}: not written/,/why:/p" "$out/unnamed.j10" | grep -q "^#   why:  ${each#* }" \
            || wrong "${each%% *} has another reason: $(sed -n "/^# ${each%% *}:/,/why:/p" "$out/unnamed.j10" | tail -1)"
    done
    # C23 allows it, and gcc from 11 on: an older one has only the damaged text above
    PATH=${PATH#*:}
    echo 'long second(long, long b) { long c = b * 3; return c + b; } long third(long a) { return a + 3; }' > "$out/c23.c"
    if gcc -c -o "$out/c23.o" "$out/c23.c" 2> /dev/null; then
        learns c23 1
        grep -q '^#   why:  parameter 1 has no name$' "$out/c23.j10" || wrong "second: $(grep 'why:' "$out/c23.j10")"
        grep -q '^function third {' "$out/c23.j10" || wrong "third is not written"
    fi
}

# letters LETTER COUNT: a name of COUNT letters
letters() { printf "%0$2d" 0 | tr 0 "$1"; }

# learns_soon NAME: learns, for names on which it once never ended.  They take far less than
# a second; a copy that goes on is stopped, and its memory has a limit.  AddressSanitizer
# (make sanitize) reserves more addresses than any ulimit -v, so there the limit is on the
# memory it really uses.  Which build it is, jp10 says by itself: without the options, which
# send its message to a file, and without the library that keptnote puts before the others,
# which gets another message.
most=1000           # MB
learns_soon() {
    (
        case $( (ulimit -v 4000000; LD_PRELOAD= ASAN_OPTIONS= "$jp10") 2>&1) in
            *AddressSanitizer*) export ASAN_OPTIONS="${ASAN_OPTIONS:+$ASAN_OPTIONS:}hard_rss_limit_mb=$most" ;;
            *) ulimit -v 4000000 ;;
        esac
        ulimit -f 40000
        exec timeout -k 1 10 "$jp10" learn "$out/$1.c"
    ) > "$out/$1.j10" 2> "$out/$1.err"
    status=$?
    [ $status != 124 ] || wrong "$1.c: it did not end in 10 seconds"
    [ $status = 0 ] || wrong "$1.c: status $status, $(head -2 "$out/$1.err" | tr '\n' ' ' | cut -c1-300)"
}

# has NAME FUNCTION LINE: FUNCTION in NAME.j10 has LINE, but for its indent
has() {
    code "$1" "$2" | sed 's/^ *//' | grep -qxF -- "$3" || wrong "$2 has no line: $3"
}

longcall() {
    near=$(letters f 99) far=$(letters g 210) caller=$(letters h 190)
    cat > "$out/longcall.c" << END
long $near(long a) { return a + 1; }
long ${near}x(long a) { return a * 7; }
long $far(long a) { return a + 2; }
long first(long a) { return $near(a); }
long next(long a) { return ${near}x(a); }
long last(long a) { return $far(a); }
long $caller(long a) { return ${near}x(a); }
END
    learns_soon longcall
    has longcall first "mov $near(a), v1"
    has longcall next "mov ${near}x(a), v1"
    has longcall last "mov $far(a), v1"
    has longcall $caller "mov ${near}x(a), v1"
    code longcall $far | grep -q '^    add 2, ' || wrong "the function of 210 letters is not written"
    # gcc lets a name have a $ or a letter such as an accented e, where it was cut as well.
    # JP10 has no such names: each function that calls one is refused, and calls no other
    for odd in 'go$far' "$(printf 'go\303\251')"; do
        cat > "$out/odd.c" << END
long go(long a) { return a + 1; }
long $odd(long a) { return a * 7; }
long next(long a) { return $odd(a); }
long near(long a) { return go(a); }
END
        learns odd 1
        grep -q '^function next {' "$out/odd.j10" && wrong "next, which calls $odd, is written: $(code odd next | grep go)"
        grep -qF "#   why:  it calls $odd, which is not written in JP10" "$out/odd.j10" || wrong "next is refused for something else: $(grep 'why:' "$out/odd.j10" | tail -1)"
        has odd near "mov go(a), v1"
    done
}

second() {
    for count in 71 72 75 250; do
        long=$(letters n $count)
        cat > "$out/second.c" << END
long next(long a) { return a + 1; }
long keeps(long $long) { return next($long) + $long; }
END
        learns_soon second
        code second keeps > "$out/one"
        grep -q "(rdi $long: i64)" "$out/one" || wrong "$count letters: the parameter has another name"
        grep -q "^ *mov $long, ${long}2\$" "$out/one" || wrong "$count letters: the second name is not the first and 2"
        grep -q "^ *regs .* ${long}2 *: i64\$" "$out/one" || wrong "$count letters: regs has no second name"
    done
}

twonames() {
    long=$(letters n 71)
    echo "long two(long ${long}a, long ${long}b) { return ${long}a - ${long}b; }" > "$out/twonames.c"
    learns_soon twonames
    grep -q "(rdi ${long}a: i64, rsi ${long}b: i64)" "$out/twonames.j10" || wrong "the two parameters: $(grep 'public two' "$out/twonames.j10")"
    code twonames two | grep -q "^    sub ${long}b, " || wrong "it does not take the second from the first"
}

longtype() {
    long=$(letters S 100)
    cat > "$out/longtype.c" << END
struct ${long}a { long one; long two; };
struct ${long}b { int four; int five; long six; };
long six(struct ${long}a *p, struct ${long}b *q) { return p->two + q->six; }
END
    learns_soon longtype
    grep -q "(rdi p: \(reads \)*\*${long}a, rsi q: \(reads \)*\*${long}b)" "$out/longtype.j10" || wrong "the two types: $(grep 'public six' "$out/longtype.j10")"
    code longtype six | grep -q 'p\.two' || wrong "p.two is not read"
    code longtype six | grep -q 'q\.six' || wrong "q.six is not read"
}

# The lines are in a table that moves as it grows.  Whether it moves is up to realloc, so
# this one always does, and blanks the old place, which nothing else gets: what is written
# there is lost every time, on every machine
always_moves() {
    cat > "$out/moves.c" << 'END'
#include <malloc.h>
#include <stdlib.h>
#include <string.h>
void *realloc(void *old, size_t size)
{
    char *new = malloc(size);
    size_t had = old != NULL ? malloc_usable_size(old) : 0;

    if (new == NULL || old == NULL)
        return new;
    memcpy(new, old, had < size ? had : size);
    memset(old, 0, had);
    return new;
}
END
    gcc -shared -fPIC -O1 -fno-builtin -o "$out/moves.so" "$out/moves.c" || wrong "moves.c does not build"
}

keptnote() {
    always_moves
    : > "$out/keptnote.c"
    # The lines are kept in a table that moves as it grows: one of these is at its end
    steps=
    for count in $(seq 34); do
        steps="$steps b $([ $((count % 2)) = 1 ] && echo '*=' || echo '^=') a;"
        echo "long f$count(long a, long b) {$steps return b * 4 + a + 9; }" >> "$out/keptnote.c"
    done
    # (the last: with AddressSanitizer, make sanitize, its own library need not come first)
    export LD_PRELOAD="$out/moves.so" ASAN_OPTIONS="${ASAN_OPTIONS:+$ASAN_OPTIONS:}verify_asan_link_order=0"
    learns_soon keptnote
    unset LD_PRELOAD
    for count in $(seq 34); do
        sed -n "/^function f$count {/,/^}/p" "$out/keptnote.j10" | grep -q '^    mov b2*, v1 .*gcc: leaq 9(' || wrong "f$count has no note on its leaq, or beside another line"
    done
}

ownnote() {
    cat > "$out/ownnote.c" << 'END'
struct in { long x, y; };
struct out { struct in first; long a, b; };
long refused(struct out *p, long i) { return p[i].first.x + i; }
long after(long a) { return a * 3 + 1; }
END
    learns ownnote 1
    grep -q '^# refused: not written' "$out/ownnote.j10" || wrong "refused is written, so this shows nothing"
    sed -n '/^function after {/,/^}/p' "$out/ownnote.j10" > "$out/one"
    grep -q '^    ' "$out/one" || wrong "after is not written"
    ! grep -q 'before it' "$out/one" || wrong "after has a note of refused: $(grep 'before it' "$out/one")"
}

# gcc writes such a test for a switch, with numbers of its own: objdump gives others here
bits() {
    cp learn/months.c "$out/months.c"
    mkdir "$out/bin"
    cat > "$out/bin/objdump" << END
#!/bin/sh
[ "\$1" = -d ] || exec $(command -v objdump) "\$@"
$(command -v objdump) "\$@" | sed -f "$out/change"
END
    chmod +x "$out/bin/objdump"
    PATH=$out/bin:$PATH
    : > "$out/change"
    learns months 0
    # (another gcc may write the switch another way: then there is nothing to change)
    grep -q 'only when month is 1, 3, 5, 7, 8, 10 or 12: ' "$out/months.j10" || return 0
    echo 's/\$0x15aa,%eax/$0x0,%eax/' > "$out/change"
    learns months 0
    grep -q '^    test 0, v1 ' "$out/months.j10" || wrong "no test of 0 to look at"
    ! grep -q 'only when month is [^4]' "$out/months.j10" || wrong "a test of 0: $(grep -o 'only when month is [^4].*' "$out/months.j10")"
    printf '%s\n' 's/\$0x15aa,%eax/$0xffffffff80000001,%rax/' 's/\$0xa50,%eax/$0xa50,%rax/' > "$out/change"
    learns months 0
    grep -q 'only when month is 0, 31, 32, .*, 61, 62 or 63: ' "$out/months.j10" || wrong "up to 63: $(grep -o 'only when month is [^4].*' "$out/months.j10")"
}

widecast() {
    cat > "$out/widecast.c" << 'END'
unsigned long mixed(long a, long b) { return (unsigned __int128)(unsigned long)a * (unsigned long)b >> 64; }
unsigned long same(unsigned long a, unsigned long b) { return (unsigned __int128)a * b >> 64; }
END
    learns widecast 0
    # (which number gcc takes first is its own choice)
    code widecast mixed | grep -qE 'mul_high_u64\((a as u64, b as u64|b as u64, a as u64)\), ' || wrong "mixed: $(code widecast mixed | grep mul_high)"
    code widecast same | grep -qE 'mul_high_u64\((a, b|b, a)\), ' || wrong "same: $(code widecast same | grep mul_high)"
}

# asm NAME LINE...: a function of two numbers, a in rdi and b in rsi, whose code is these
# lines, in divisor.c
asm() {
    printf 'unsigned long %s(unsigned long a, unsigned long b)\n{\n    unsigned long r;\n    __asm__(' "$1"
    shift
    for line in "$@"; do printf '"%s\\n" ' "$(printf '%s' "$line" | sed 's/%/%%/g')"; done
    printf ': "=a"(r), "+D"(a), "+S"(b) : : "rcx", "rdx", "cc");\n    return r;\n}\n'
}

divisor() {
    third='movabs $0xaaaaaaaaaaaaaaab, %rcx'
    number='mov %rdi, %rax'
    {
        for each in right factor_moved factor_added number_added; do
            case $each in
                right)        set -- "$third" "$number" ;;
                factor_moved) set -- "$third" 'mov %rsi, %rcx' "$number" ;;
                factor_added) set -- "$third" 'add %rsi, %rcx' "$number" ;;
                number_added) set -- "$number" 'add %rsi, %rax' "$third" ;;
            esac
            asm $each "$@" 'mul %rcx' 'shr %rdx' 'mov %rdx, %rax'
        done
    } > "$out/divisor.c"
    learns divisor 0
    for each in right factor_moved factor_added number_added; do
        awk -v name="$each" '$0 == "function " name " {" { on = 1 } on { print } /^}/ { on = 0 }' "$out/divisor.j10" > "$out/one"
        grep -q 'mul_high_u64(' "$out/one" || wrong "$each: no wide multiply: $(cat "$out/one")"
        said=$(grep -c 'shifted right 1: a / 3' "$out/one")
        want=0
        [ $each != right ] || want=1
        [ "$said" = $want ] || wrong "$each: said $said times that it divides by 3: $(grep 'top half of' "$out/one")"
    done
}

# A multiple of a quotient: 2^k * q may not fit in an i64 though (2^k - 1) * q does, so that
# name is a u64.  Only when every step is gcc's for a division, and the multiple no larger
# than what was divided.  The steps are written out: gcc's own may change.
multiple() {
    high='movabs $0x4924924924924925, %rdx; mov %rdi, %rax; imul %rdx; mov %rdx, %rax; sar $1, %rax;'
    sign='mov %rdi, %rdx; sar $63, %rdx; sub %rdx, %rax;'
    eight='lea 0(,%rax,8), %rdx; sub %rax, %rdx;'
    rest='mov %rdi, %rax; sub %rdx, %rax; ret'
    fifteen='movabs $0x8888888888888889, %rdx; mov %rdi, %rax; imul %rdx;'
    sixteen='sar $3, %rax; mov %rdi, %rdx; sar $63, %rdx; sub %rdx, %rax; mov %rax, %rdx; shl $4, %rdx; sub %rax, %rdx;'
    aim() { echo "__attribute__((naked)) long $1(long a, long b) { __asm__(\"$2\"); }"; }
    {
        printf '%s\n' '__asm__(".macro ud2\n.endm");'      # (gcc writes one at the end of each)
        aim rest7 "$high $sign $eight $rest"
        aim rest15 "$fifteen lea (%rdx,%rdi), %rax; $sixteen $rest"
        # and those that stay as they are
        aim too_many "$high $sign mov %rax, %rdx; shl \$4, %rdx; sub %rax, %rdx; $rest"
        aim other_sign "$high mov %rsi, %rdx; sar \$63, %rdx; sub %rdx, %rax; $eight $rest"
        aim sign_first "$high mov %rdi, %r8; sar \$63, %r8; sub %rax, %r8; lea 0(,%r8,8), %rdx; sub %r8, %rdx; $rest"
        aim not_added "$fifteen mov %rdx, %rax; $sixteen $rest"
        aim other_taken "$high $sign lea 0(,%rsi,8), %rdx; sub %rax, %rdx; $rest"
        aim doubled "$high $sign $eight add %rdx, %rdx; $rest"
        aim or_five "$high $sign $eight test %rsi, %rsi; je 1f; mov \$5, %rdx; 1: $rest"
        aim compared "$high $sign $eight cmp %rsi, %rdx; jl 1f; $rest; 1: mov %rsi, %rax; ret"
        aim times7 'lea 0(,%rdi,8), %rax; sub %rdi, %rax; ret'
    } > "$out/multiple.c"
    learns multiple 0
    got=$(awk '/^function /{ name = $2 } / : u64 / && !(name in seen) { seen[name] = 1; printf "%s ", name }' "$out/multiple.j10")
    [ "$got" = "rest7 rest15 " ] || wrong "a u64 in: $got, and not in: rest7 rest15"
    for each in rest7 rest15 too_many other_sign sign_first not_added other_taken doubled or_five compared times7; do
        grep -q "^function $each {" "$out/multiple.j10" || wrong "$each is not written"
    done
    # run WHAT: a program that prints what a call gives, or stops
    run() {
        printf 'program runs\n\nuse print\nuse wide\nuse multiple\n\nfunctions\n    start()\n\ncode\nfunction start {\n    regs  rbx rest : i64\n\n    mov %s, rest\n    call print(rest, "\\n")\n    call exit(0)\n}\n' "$1" > "$out/runs.j10"
        said=$("$jp10" run --check "$out/runs.j10" 2> "$out/runs.err")
        status=$?
    }
    while read -r call want; do
        run "$call"
        [ $status = 0 ] && [ "$said" = "$want" ] || wrong "$call with --check: status $status, $said, not $want; $(head -2 "$out/runs.err" | tr '\n' ' ')"
    done << 'END'
rest7(9223372036854775807,0) 0
rest7(9223372036854775806,0) 6
rest7(-9223372036854775808,0) -1
rest7(-8,0) -1
rest7(0,0) 0
rest15(9223372036854775807,0) 7
rest15(-9223372036854775808,0) -8
rest15(-1,0) -1
END
    # (7 * 3500000000000000000 does not fit, and the sub sees it.  The shl is not tested, so it
    # does not see every such product: for the others above only the u64 tells)
    run "times7(3500000000000000000,0)"
    [ $status = 101 ] && grep -q 'overflows an i64' "$out/runs.err" || wrong "7 * 3500000000000000000 with --check does not stop: status $status, $said"
}

folder() {
    mkdir "$out/folder.c"
    learns folder 1
    [ "$(head -1 "$out/folder.err")" = "jp10: error: cannot open $out/folder.c" ] || wrong "$(cat "$out/folder.err")"
}

case $part in
    inline|clone|nameless|jump|multiply|unnamed|longcall|second|twonames|longtype|keptnote|ownnote|widecast|divisor|multiple|folder|bits) $part ;;
    *) echo "learncode.sh: no part $part" >&2; exit 2 ;;
esac

#!/bin/sh
# self/qtest.sh - a call inside a test, against ./jp10-seed.
#
#   sh self/qtest.sh [TRANSLATOR]
#
#     if f(n) = 1 { ... }
# is the same as
#     mov f(n), r
#     if r = 1 { ... }
# with r in the function's own register, and a && of them the same as one if in
# another.  So random programs from self/calltest/two.awk are written both ways, and
# ./jp10-seed is given both: the long one has to give the same instructions, and the short
# one the same .s, program, line map and messages, to the byte.  So do main's own random
# programs, tests/calltest/random.awk.  self/calltest/truth.awk makes programs with ||,
# parentheses and else if, and works out what they have to say.  The messages are
# written down here, from the paper on a call in a test, and held against ./jp10-seed too.
# DTEST_FIRST=1 stops at the first failure.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch"
root=$PWD
tr=$PWD/${1:-self/check}
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
unset JP10_TEST_BUILD

t=$(mktemp -d "$TMPDIR/q.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
n=0
failed=0
. self/skip.sh
same=0
refused=0
fail() {
    failed=$((failed + 1))
    [ -z "${DTEST_FIRST:-}" ] || { echo "FAIL $1"; exit 1; }
}
# is NAME WANT GOT
is() {
    n=$((n + 1))
    [ "$2" != "$3" ] || return 0
    printf 'FAIL %s\n    wanted: %s\n    got:    %s\n' "$1" "$2" "$3"
    fail "$1"
}

mkdir "$t/bin" "$t/by" "$t/hand" "$t/c"
cat > "$t/bin/as" << 'END'
#!/bin/sh
for a in "$@"; do
    case $a in
        *.s) cp "$a" "$AS_SAVE" ;;
    esac
done
exec /usr/bin/as "$@"
END
chmod +x "$t/bin/as"

# ---- Both ways of writing it, in by/p.j10 and hand/p.j10

# What they say, without the last digit of a line, and without the count of the notes:
# the long way has names of its own.  as_c compares the count.
cut_said() { sed '/^[0-9]* notes*$/d; s/p\.j10:\([0-9]*\)[0-9]:/p.j10:\1x:/g; s/ line \([0-9]*\)[0-9]\([ ,]\)/ line \1x\2/g; s/ line \([0-9]*\)[0-9]$/ line \1x/'; }
# The modes of a build: JUNK FLAG
modes='0: 0:--check 1: 1:--check'
# as_c NAME MODE: by/p.j10, to the byte what ./jp10-seed makes of it, in the same folder
as_c() {
    for who in "$root/jp10-seed" "$tr"; do
        # shellcheck disable=SC2086
        (cd "$t/by" && rm -f p p.s p.jplmap && AS_SAVE=p.s PATH="$t/bin:$PATH" JP10_TEST_BUILD=${2%:*} "$who" build ${2#*:} p.j10 > said 2>&1; echo $? >> said
         [ "$who" = "$tr" ] || { rm -f ../c/*; for f in said p p.s p.jplmap; do [ ! -f $f ] || cp $f ../c/; done; })
    done
    n=$((n + 1))
    for f in said p p.s p.jplmap; do
        [ -f "$t/c/$f" ] || [ -f "$t/by/$f" ] || continue
        cmp "$t/c/$f" "$t/by/$f" > "$t/cmp" 2>&1 && continue
        echo "FAIL $1, mode $2: ./jp10-seed has another $f: $(cat "$t/cmp")"
        fail "$1"
        break
    done
}
both_ways() {
    for mode in $modes; do
        as_c "$1" "$mode"
        flag=${mode#*:}
        # shellcheck disable=SC2086
        (cd "$t/hand" && rm -f p p.s && AS_SAVE=p.s PATH="$t/bin:$PATH" JP10_TEST_BUILD=${mode%:*} "$root/jp10-seed" build $flag p.j10 2>&1 | cut_said > said)
        sed '$d' "$t/by/said" | cut_said > "$t/by/cut" && mv "$t/by/cut" "$t/by/said"
        n=$((n + 1))
        if ! cmp -s "$t/hand/said" "$t/by/said"; then
            echo "FAIL $1, mode $mode: what is said"
            diff "$t/hand/said" "$t/by/said" | head -n 6
            fail "$1"
        elif [ ! -f "$t/hand/p" ] && [ ! -f "$t/by/p" ]; then
            refused=$((refused + 1))
            # It is refused in every mode.
            break
        else
            for d in hand by; do awk -f self/calltest/norm.awk "$t/$d/p.s" > "$t/$d/n"; done
            if [ ! -f "$t/by/p" ] || ! cmp -s "$t/hand/n" "$t/by/n"; then
                echo "FAIL $1, mode $mode: the .s"
                diff "$t/hand/n" "$t/by/n" | head -n 6
                fail "$1"
            else
                same=$((same + 1))
            fi
        fi
    done
}
two() { awk -v seed="$1" -v loose="$2" -v by="$t/by/p.j10" -v hand="$t/hand/p.j10" -f self/calltest/two.awk; }
for seed in $(seq 1 "${QTEST_SEEDS:-8}"); do two "$seed" 0; both_ways "seed $seed"; done
is "none of these is refused" 0 "$refused"
for seed in $(seq 1 "${QTEST_LOOSE:-30}"); do two "$seed" 1; both_ways "loose seed $seed"; done
is "some of these are refused" yes "$([ "$refused" -ge 5 ] && echo yes)"

# main's, which has them in every place of a test
for seed in $(seq 1 "${QTEST_MAIN:-8}"); do
    awk -v seed="$seed" -v jp10="$t/by/p.j10" -v c=/dev/null -f tests/calltest/random.awk
    for mode in $modes; do as_c "main's seed $seed" "$mode"; done
done

# With C: arguments on the stack and no other call that has them, narrow results,
# and a callback handed over in a test.
cbody() {   # by or hand
    cat << 'END'
program p
use cq

data    count : i64 = 0
buffers room : u8[100]

functions
    bye()
        changes count
    callback back()
        changes count
    f(rdi n: i64)
        returns rax i64
        changes rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15, room, count
    start()

code
function bye { inc count }
function back { call bye() }
function f {
    regs rbx k : i64
         rax got : i32
         rax small : i8
         rax byte : u8

    preserve rbx {
        mov n, k
END
    if [ "$1" = by ]; then
        cat << 'END'



        if k > 0 && snprintf(room, 100, "%d %d %d %d %d %d\n", 1, 2, 3, 4, 5, 6) = 12 && toupper('a') = 'A' {
            inc k
        }

        if abs(-300) = 44 && labs(511) = 255 {
            inc k
        }

        if k = atexit(back) {
            inc k
        }
END
    else
        cat << 'END'
        if k > 0 {
        mov snprintf(room, 100, "%d %d %d %d %d %d\n", 1, 2, 3, 4, 5, 6), got
        if got = 12 {
        mov toupper('a'), got
        if got = 'A' {
            inc k
        } } }
        mov abs(-300), small
        if small = 44 {
        mov labs(511), byte
        if byte = 255 {
            inc k
        } }
        mov atexit(back), got
        if k = got {
            inc k
        }
END
    fi
    cat << 'END'
        return k
    }
}
function start {
    regs rbx k : i64
         rdi e : i32
    mov f(1), k
    fit k, e
    je { call exit(99) }
    call exit(e)
}
END
}

for d in by hand; do
    cat > "$t/$d/cq.j10" << 'END'
library cq
functions
    public c snprintf(to: *u8, size: u64, how: reads *u8, ...) returns i32
    public c toupper(ch: i32) returns i32
    public c abs(n: i32) returns i8
    public c labs(n: i64) returns u8
    public c atexit(what: callback) returns i32
END
    cbody $d > "$t/$d/p.j10"
done
had=$same
both_ways "with C"
is "with C, all four are the same" $((had + 4)) "$same"
(cd "$t/by" && ./p); is "with C, it runs" 3 $?

# A function that calls itself in a test, a test in a loop with a break in it, and one
# inside a preserve
shapes() {
    cat << 'END'
program p
data left : i64 = 9
functions
    down(rdi n: i64)
        returns rax i64
        changes rdi
    next()
        returns rcx i64
        changes left
    start()
code
function down {
    regs rax r : i64
    if n = 0 { return 3 }
    dec n
END
    if [ "$1" = by ]; then printf '\n    if down(n) = 3 { return 3 }\n'; else printf '    mov down(n), r\n    if r = 3 { return 3 }\n'; fi
    cat << 'END'
    return 0
}
function next {
    dec left
    return left
}
function start {
    regs rbx i : i64
         rcx c : i64
         rax a : i64
         rdi e : i32
    mov 0, i
    mov 5, c
    loop {
        inc i
END
    if [ "$1" = by ]; then printf '\n        if next() < 4 { break }\n'; else printf '        mov next(), c\n        if c < 4 { break }\n'; fi
    printf '        cmp 100, i\n    } jl\n    mov 7, c\n    preserve rcx {\n'
    if [ "$1" = by ]; then
        printf '\n\n        if down(5) = 3 && next() = 2 { inc i }\n'
    else
        printf '        mov down(5), a\n        if a = 3 {\n        mov next(), c\n        if c = 2 { inc i } }\n'
    fi
    printf '    }\n    add c, i\n    fit i, e\n    je { call exit(99) }\n    call exit(e)\n}\n'
}
shapes by > "$t/by/p.j10"
shapes hand > "$t/hand/p.j10"
had=$same
both_ways "shapes"
is "shapes, all four are the same" $((had + 4)) "$same"
(cd "$t/by" && ./p); is "shapes, it runs" 14 $?

# ---- Programs that say what they do

truths() {   # FROM: every fourth seed
    mkdir "$t/truth$1"
    for seed in $(seq "$1" 4 "${QTEST_TRUTHS:-24}"); do
        awk -v seed="$seed" -v by="$t/truth$1/p.j10" -f self/calltest/truth.awk > "$t/truth$1/want"
        for mode in $modes; do
            (cd "$t/truth$1" && rm -f p && JP10_TEST_BUILD=${mode%:*} "$tr" build ${mode#*:} p.j10 > said 2>&1
             ./p > got 2>&1)
            cmp -s "$t/truth$1/want" "$t/truth$1/got" || { echo "FAIL truth, seed $seed, mode $mode"; head -n 3 "$t/truth$1/said"; diff "$t/truth$1/want" "$t/truth$1/got" | head -n 6; }
        done
    done
}
for k in 1 2 3 4; do truths $k > "$t/truth.$k" & done
wait
n=$((n + 1))
cat "$t"/truth.[1-4]
[ ! -s "$t/truth.1" ] && [ ! -s "$t/truth.2" ] && [ ! -s "$t/truth.3" ] && [ ! -s "$t/truth.4" ] || fail "truth"

# ---- The example of the paper

cat > "$t/p.j10" << 'END'
program p
functions
    same(rdi a: i64, rsi b: i64)
        returns rax i32
    start(r12 m: i64)
code
function same {
    if a = b { return 1 }
    return 0
}
function start {
    regs rbx n : i64
    mov 5, n
    if m > 2 && same(n, 5) = 1 {
        call exit(1)
    }
    call exit(0)
}
END
(cd "$t" && AS_SAVE=p.s PATH="$t/bin:$PATH" "$tr" build p.j10)
is "it is as in the paper" '	cmpq	$2, %r12
	jle	.Lstart_if1_end
	movq	%rbx, %rdi
	movl	$5, %esi
	call	same
	cmpl	$1, %eax
	jne	.Lstart_if1_end
	movl	$1, %edi
	movl	$60, %eax
	syscall
.Lstart_if1_end:' "$(sed '/\.loc/d; /^\.Ljp10_/d' "$t/p.s" | sed -n '/cmpq	\$2, %r12/,/^\.Lstart_if1_end:/p')"
"$t/p"; is "one argument: not called" 0 $?
"$t/p" a b; is "three: called" 1 $?
is "the line map has one range for the if" 1 "$(grep -c '^line .* 14$' "$t/p.jplmap")"
if has gdb "a call in a test: next and step in gdb"; then
    is "gdb: next goes over the call, step into it" "15 8" \
        "$(cd "$t" && { gdb -batch -nx -ex 'break 14' -ex 'run a b' -ex next ./p; gdb -batch -nx -ex 'break 14' -ex 'run a b' -ex step ./p; } 2>&1 | sed -n '/^Breakpoint 1, /{n;n;s/^\([0-9]*\)	.*/\1/p;};/^same /{n;s/^\([0-9]*\)	.*/\1/p;}' | tr '\n' ' ' | sed 's/ $//')"
fi

# ---- Messages and the register check.  in_f LINE...: f with these lines, from line 40.

in_f() {
    { cat << 'END'
program p
use print
struct P { x: i64, next: *P }
data v : i64 = 0
     cells : i64[8] = { 0, 0, 0, 0, 0, 0, 0, 0 }
functions
    f(rdi a: i64)
        returns rax i64
        changes rcx, xmm7, v
    fx(rsi a: i64)
        returns xmm0 f64
        changes xmm7
    eats(rdi a: i64)
        returns rax i64
        changes rdi
    g(rsi a: i64)
        returns rax i64
    small(rdi a: i64)
        returns rax i32
    byte()
        returns rax u8
    ptr()
        returns rax *u8
    deci()
        returns xmm0 f64
    in_r11()
        returns r11 i64
    in_x15()
        returns xmm15 f64
    single()
        returns xmm0 f32
    nothing()
    gone()
        returns never
    t(rdi n: i64, rbx k: i64, r12 q: *P, r13 w: u32, r14 s: *i64, r15 u: u64)
        returns r8 r: i64
END
      echo "        ${LISTS:-changes rax, rcx, rdx, rsi, rdi, r9-r11, xmm0, xmm7, xmm15, v}"
      echo "        ${USES:-uses cells}"
      cat << 'END'
    start()
code
function t {
    regs rcx c : i64
         r10 e : i64
         r11 z : i64
         r11 y : i32
         xmm7 x : f64
         rax o : i64
END
      printf '%s\n' "$@"
      cat << 'END'
    mov 0, r
}
function f {
    regs rcx c : i64
         xmm7 y : f64
    mov 0, c
    mov 0.5, y
    mov c, v
    return y_is
}
function fx {
    regs xmm7 y : f64
    mov 0.5, y
    return y
}
function eats {
    inc a
    return a
}
function g { return a }
function small { return 1 }
function byte { return 1 }
function ptr { return 0 }
function deci { return 0.5 }
function in_r11 { return 1 }
function in_x15 { return 0.5 }
function single { return 0.5 }
function nothing { }
function gone { call exit(1) }
function start {
    call t(1, 2, 0, 3, 0, 5)
    call exit(0)
}
END
    } | sed 's/y_is/a/' > "$t/p.j10"
}
line=$(in_f 'HERE'; grep -n HERE "$t/p.j10" | cut -d: -f1)
: > "$t/other"
says_all() {
    (cd "$t" && "$root/jp10-seed" check p.j10 > c.said 2>&1; "$tr" check p.j10 > said 2>&1
     cmp -s c.said said || { echo "FAIL ./jp10-seed says another thing:"; diff c.said said | head -n 6; } >> other
     cat said)
}
# Without the warnings: t lists more than most of these need.
says() { says_all | sed '/: warning: /,+1d'; }
# error NAME MESSAGE LINE...: in the first of the lines
error() {
    name=$1; want=$2; shift 2
    in_f "$@"
    is "$name" "p.j10:$line: error: $want" "$(says)"
}
takes() { name=$1; shift; in_f "$@"; is "$name" "" "$(says)"; }
error "two calls" "a test can have a call on one side only, not f(...) and g(...)
    The first result would need a hidden place to wait.  Keep it: mov f(...), x" '    if f(n) = g(n) { }'
error "no result" "nothing has no result to compare
    Write: call nothing(...)" '    if nothing() = 1 { }'
error "never returns" "gone never returns, so it has no result to compare
    Write: call gone(...)" '    if 1 = gone() { }'
error "a system call that never returns" "exit never returns, so it has no result to compare
    Write: call exit(...)" '    if exit(1) = 1 { }'
error "a result in r11" "this if needs r11 as its scratch register, but the result of in_r11 is in r11
    Keep the result in another register first: mov in_r11(...), x" '    if in_r11() = 5000000000 { }'
error "a result in r11, on the right" "this if needs r11 as its scratch register, but the result of in_r11 is in r11
    Keep the result in another register first: mov in_r11(...), x" '    if q.next.x < in_r11() { }'
error "a result in xmm15" "this if uses xmm15 as its scratch register, but the result of in_x15 is in xmm15
    Keep the result in another register first: mov in_x15(...), x" '    if 0.5 > in_x15() || 0.5 > deci() { }'
takes "a result in r11 and in xmm15" '    if in_r11() = 5 && in_x15() > 0.5 { }'
error "neither holds the other" "the result of small (i32) and w (u32) cannot be compared
    Neither type holds every value of the other.  Keep the result with mov, and use fit to put one into a type that holds both." '    if small(n) = w { }'
error "neither, the other way" "w (u32) and the result of small (i32) cannot be compared
    Neither type holds every value of the other.  Keep the result with mov, and use fit to put one into a type that holds both." '    if w = small(n) { }'
error "too big" "300 does not fit in the result of byte, which is u8, so the test would always give the same answer
    u8 holds 0 to 255." '    if byte() = 300 { }'
error "pointers" "the result of ptr (*u8) and s (*i64) cannot be compared
    A pointer can only be compared with 0, or with another pointer to the same type." '    if ptr() = s { }'
error "a decimal and not" "the result of deci and k cannot be compared: one is a decimal and the other is not
    Turn the whole number into a decimal with cvtsi2sd first." '    if deci() = k { }'
error "two sizes of decimals" "the result of single is f32 and x is f64
    Compare decimals of one size: convert with cvtss2sd or cvtsd2ss." '    if single() = x { }'
rels='expected =, !=, <, <=, > or >= in the test, found'
for one in "f(n) {|'{'" "(f(n)) = 1 {|')'" "f(n) + 1 = 2 {|'+'" "f(n).size = 1 {|'.'"; do
    in_f "    if ${one%|*} }"
    is "if ${one%|*}" "p.j10:$line: error: $rels ${one#*|}" "$(says | head -n 1)"
done
in_f '    if f(g(n)) = 1 { }'; is "a call in an argument" "p.j10:$line: error: g(...) cannot be used inside another call" "$(says | head -n 1)"
in_f '    cmp 1, f(n)';        is "cmp" "p.j10:$line: error: only mov can keep the result of a call" "$(says | head -n 1)"
in_f '    add f(n), k';        is "add" "p.j10:$line: error: only mov can keep the result of a call" "$(says | head -n 1)"
in_f '    if nope(n) = 1 { }'; is "not declared" "p.j10:$line: error: nope is not declared" "$(says | head -n 1)"
in_f '    if start() = 1 { }'; is "start" "p.j10:$line: error: start cannot be called" "$(says | head -n 1)"
in_f '    if f(n) = "x" { }';  is "a string" "p.j10:$line: error: a string cannot be compared" "$(says | head -n 1)"
in_f '    if f(n, 2) = 1 { }'; is "an argument too many" "p.j10:$line: error: f takes 1 argument (a), but 2 were given" "$(says | head -n 1)"
in_f '    if f(w, 2) = nope { }'; is "the call before the other side" "p.j10:$line: error: f takes 1 argument (a), but 2 were given" "$(says | head -n 1)"
in_f '    if nothing() = nope { }'; is "the result before the other side" "p.j10:$line: error: nothing has no result to compare" "$(says | head -n 1)"
in_f '    if small(n) = q.next.x { }'; is "two scratch registers" "p.j10:$line: error: this test needs two scratch registers, and if has no via" "$(says | head -n 1)"
in_f '    if small(n) as i64 = 1 { }'; is "as of another size" "p.j10:$line: error: i32 is 4 bytes, and i64 is 8" "$(says | head -n 1)"
takes "as" '    if small(n) as u32 = w || w != small(n) as u32 { }'
in_f '    if w != small(n) as u32 || ptr() as u64 = u || print(k, "\n") < 0 || eprint("x\n") != 0 { }'; is "as, print and eprint" "" "$(says)"

# The other side in a register the call destroys: on the left and on the right,
# alone and after an &&.
# lost REGISTER_LINE CALL OTHER WHO: REGISTER_LINE sets it.
lost() {
    for first in '' 'k = 1 && ' 'k = 1 || '; do
        for test in "$2 = $3" "$3 = $2"; do
            in_f "$1" "    if $first$test { }"
            is "if $first$test" "p.j10:$((line + 1)): error: $4 on line $((line + 1)) destroys" "$(says | head -n 1)"
        done
    done
}
lost '    mov 1, c'  'f(k)' c 'c is in rcx, which f'
lost '    mov 1, c'  'f(k)' 'cells[c]' 'c is in rcx, which f'
lost ''            'f(k)' n 'n is in rdi, which loading the arguments of f'
lost ''            'f(k)' 'cells[n]' 'n is in rdi, which loading the arguments of f'
lost '    mov 1, o'  'f(k)' o 'o is in rax, which f'
lost '    mov 0.5, x' 'fx(k)' x 'x is in xmm7, which fx'
USES='uses cells
        asks getppid'
line=$((line + 1))
lost '    mov 1, c'  'ask getppid()' 'cells[c]' 'c is in rcx, which getppid'
lost '    mov 1, y'  'ask getppid()' y 'y is in r11, which getppid'
USES=
line=$((line - 1))
takes "in a register f keeps" '    if f(n) = k && k = f(3) { }'
takes "a variable f changes" '    if v = f(k) && f(k) = v { }'

# What is changed is changed on every path.
# after TESTS: c is set before the if, and f, which destroys it, is in the test.
for tests in 'f(k) = 1' 'k = 1 && f(k) = 1' 'f(k) = 1 && k = 1' 'k = 1 || f(k) = 1' '(k = 1 || f(k) = 1) && u = 2' 'k = 1 || (u = 2 && f(k) = 1)'; do
    in_f '    mov 1, c' "    if $tests {" '        mov c, v' '    }'
    is "in the block of $tests" "p.j10:$((line + 2)): error: c is in rcx, which f on line $((line + 1)) destroys" "$(says | head -n 1)"
    in_f '    mov 1, c' "    if $tests {" '    } else {' '        mov c, v' '    }'
    is "in the else of $tests" "p.j10:$((line + 3)): error: c is in rcx, which f on line $((line + 1)) destroys" "$(says | head -n 1)"
    in_f '    mov 1, c' "    if $tests { }" '    mov c, v'
    is "after $tests" "p.j10:$((line + 2)): error: c is in rcx, which f on line $((line + 1)) destroys" "$(says | head -n 1)"
    in_f '    mov 1, c' "    if $tests {" '    } else if c = 2 { }'
    is "in the else if of $tests" "p.j10:$((line + 2)): error: c is in rcx, which f on line $((line + 1)) destroys" "$(says | head -n 1)"
    in_f '    mov 1, c' "    if ($tests) && c = 2 { }"
    is "in a later test of $tests" "p.j10:$((line + 1)): error: c is in rcx, which f on line $((line + 1)) destroys" "$(says | head -n 1)"
    in_f '    mov 1, c' "    if ($tests) && g(c) = 2 { }"
    is "in a later argument of $tests" "p.j10:$((line + 1)): error: c is in rcx, which f on line $((line + 1)) destroys" "$(says | head -n 1)"
    takes "before $tests" '    mov 1, c' "    if c = 2 && ($tests) { }"
    takes "put back after $tests" '    mov 1, c' '    preserve rcx {' "        if $tests { }" '    }' '    mov c, v'
done
in_f '    if eats(n) = 1 {' '    } else if eats(n) = 2 { }'
is "the same call twice" "p.j10:$((line + 1)): error: n is in rdi, which eats on line $line destroys" "$(says | head -n 1)"
# As with two calls today: n is where f takes it, and f leaves it there.
takes "the same call twice, when it keeps its argument" '    if f(n) = 1 || f(n) = 2 { }'
in_f '    cmp 1, k' '    if g(k) = 1 { }' '    je { mov 1, c }'
is "the flags" "p.j10:$((line + 2)): error: je needs the flags, but the if on line $((line + 1)) destroyed them" "$(says | head -n 1)"
# What one test takes for itself is gone for the calls after it, and not before.
in_f '    mov 1, z' '    if k = 5000000000 && f(z) = 1 { }'
is "r11 in an argument after a test that takes it" "p.j10:$((line + 1)): error: z is in r11, which the scratch work on line $((line + 1)) destroys" "$(says | head -n 1)"
takes "r11 in an argument before a test that takes it" '    mov 1, z' '    if f(z) = 1 && k = 5000000000 { }'

# The caller's lists: a register, a variable it changes, and one it reads
listed() { LISTS=$1 USES=$2 in_f "$3"; }
all='changes rax, rcx, rdx, rsi, rdi, r9-r11, xmm0, xmm15'
listed "$all, v" 'uses cells' '    if k = 1 && f(k) = 1 { }'
is "a register that is not listed" "p.j10:$line: error: line $line changes xmm7, which is not in the changes of t, and nothing puts xmm7 back before the closing } on line $((line + 2))" "$(says | head -n 1)"
listed "$all, xmm7" 'uses cells' '    if k = 1 && f(k) = 1 { }'
is "a variable that is not listed" "p.j10:$line: error: t calls f, which changes v, but v is not in the changes of t" "$(says | head -n 1)"
listed "$all, xmm7, v" 'changes xmm1' '    if k = 1 && g(cells[1]) = 1 { }'
is "a variable it reads" "p.j10:$line: error: t reads cells, which is not in its uses or changes" "$(says | head -n 1)"
listed 'changes rax, rcx, rdi, xmm7, v' 'uses cells' '    if cells[2] = 1 && f(k) = 1 { }'
is "all listed, and no more: not a word" "" "$(says_all)"

# ---- jp10 regs and names, and what only a test names is in the program

in_f '    mov 1, c' '    if k = 1 && f(k) = 1 { }' '    mov 2, e'
state() { (cd "$t" && "$tr" regs p.j10 2>&1) | awk -F '\t' -v at="$1" '$1 == "at" { on = $2 == at } on && $1 == "reg" && $2 == "rcx" { print $6; exit }'; }
is "regs before the if" good "$(state $((line + 1)))"
is "regs after the if" destroyed "$(state $((line + 2)))"
in_f '    if k = 1 && nope(cells[1], what) = 1 { }'
is "names" "$(sed 's/if k = 1 .. nope(cells\[1\], what) = 1 { }/mov nope(cells[1], what), o/' "$t/p.j10" > "$t/hand/p.j10"; cd "$t/hand" && "$root/jp10-seed" names p.j10 2>&1)" "$(cd "$t" && "$tr" names p.j10 2>&1)"
cat > "$t/onlylib.j10" << 'END'
library onlylib
text    word = "yes"
functions
    public yes(rdi s: reads *u8)
        returns rax i64
        changes r11
    public never_named()
code
function yes {
    regs rcx a : reads *u8
    preserve rcx {
        lea word, a
        if a[0] = s[0] { return 1 }
    }
    return 0
}
function never_named { }
END
printf 'program p\nuse onlylib\ntext here = "y"\nfunctions\n    start()\ncode\nfunction start {\n    if yes(here) = 1 { call exit(7) }\n    call exit(0)\n}\n' > "$t/p.j10"
"$tr" build "$t/p.j10"; "$t/p"
is "a library function and a text that only a test names" 7 $?

# ---- A table is not better than a call

awk 'BEGIN { print "program p\nfunctions\n    f(rdi a: i64)\n        returns rax i64\n    start(rbx n: i64)\ncode\nfunction f { return a }\nfunction start {\n    regs r12 r : i64\n    mov 0, r"
    for (i = 1; i < 7; i++) printf "%s f(n) = %d {\n        mov %d, r\n", i == 1 ? "    if" : "    } else if", i, i
    print "    }\n    call f(r)\n    call exit(0)\n}" }' > "$t/p.j10"
is "no warning for a chain with calls" "" "$(says_all)"

n=$((n + 1))
cat "$t/other"
[ ! -s "$t/other" ] || fail "what ./jp10-seed says"

echo "calltest-checked $n"
echo "calltest-same $same"
echo "calltest-refused $refused"
echo "skipped $skipped"
echo "calltest-failed $failed"
[ "$failed" -eq 0 ]

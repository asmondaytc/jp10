#!/bin/sh
# self/stest.sh - what the lists of functions that call each other do not need, and
# which two places are one, against ./jp10-seed.
#
#   sh self/stest.sh [TRANSLATOR]
#
# tests/lists/random.awk writes functions in circles, with lists that hold too much, and
# works out by itself what may come off.  Each program is given to both translators: as
# it is, with all of that off, with one thing more off, and as a library, of which a
# program reaches a part.  What they say has to be the same, in the same order, and for
# the first one what random.awk worked out.  Then a circle of 2,000 functions, and
# main's programs with a callback and a library, and those that divide into two places,
# with every pair out of 24 of them.  Before all that, the messages about r11 as scratch.
# DTEST_FIRST=1 stops at the first
# failure.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch"
tr=$PWD/${1:-self/check}
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
unset JP10_TEST_BUILD

t=$(mktemp -d "$TMPDIR/s.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
n=0
failed=0
fail() {
    failed=$((failed + 1))
    echo "FAIL $*"
    [ -z "${DTEST_FIRST:-}" ] || exit 1
}
# same NAME FILE
same() {
    n=$((n + 1))
    ./jp10-seed check "$2" > "$t/c.said" 2>&1
    cs=$?
    timeout 20 "$tr" check "$2" > "$t/j.said" 2>&1
    [ $? = $cs ] && cmp -s "$t/c.said" "$t/j.said" && return
    fail "$1"
    diff "$t/c.said" "$t/j.said" | head -n 6
}

# What borrows r11, and what to do for a value that was in it or in xmm15.  First,
# for the many broken copies these catch.
for f in tests/errors/check_r11_*.j10 tests/errors/check_lost_*.j10 tests/errors/check_scratch_r11_*.j10 \
    tests/errors/check_arg_*sign.j10 tests/errors/check_arg_mode_field.j10 \
    tests/scratchadvice.j10 tests/signas.j10 tests/lists/r11_*.j10; do same "$f" "$f"; done

for seed in $(seq 1 "${STEST_SEEDS:-60}"); do
    rm -f "$t/less.j10"
    awk -v seed="$seed" -v dir="$t" -f tests/lists/random.awk
    same "seed $seed" "$t/p.j10"
    sed -n 's/.*j10:\([0-9]*\): warning: \([a-z0-9]*\) is in the [a-z]* of \(f[0-9]*\), but f[0-9]* never .*/\1 \2 \3/p' "$t/j.said" | sort > "$t/got"
    sort "$t/want" | cmp -s - "$t/got" || fail "seed $seed: not what random.awk worked out"
    same "seed $seed, all of it off" "$t/off.j10"
    [ ! -f "$t/less.j10" ] || same "seed $seed, one more off" "$t/less.j10"
    # In a library they come when the program reaches the function, in the file's order.
    awk '/^program p$/ { print "library plib"; next } /^    start\(\)/ { next } /^function start/ { exit }
        /^    f[0-9]+\(\)/ { sub(/f/, "public f") } { print }' "$t/p.j10" > "$t/plib.j10"
    printf 'program uselib\nuse plib\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call f%d()\n    call exit(0)\n}\n' \
        $((seed % 3 + 1)) > "$t/uselib.j10"
    same "seed $seed, in a library" "$t/uselib.j10"
done
for f in tests/lists/*.j10 tests/warnings/changes_*.j10 \
    tests/errors/check_div_same_place*.j10 tests/divvia.j10 tests/ucomisdreads.j10; do same "$f" "$f"; done

awk 'BEGIN { n = 2000; print "program ring\n\nfunctions"
    for (i = 1; i <= n; i++) print "    f" i "()\n        changes rcx"
    print "    start()\n\ncode"
    for (i = 1; i <= n; i++) print "function f" i " {\n    call f" i % n + 1 "()\n}"
    print "function start {\n    call f1()\n    call exit(0)\n}" }' > "$t/ring.j10"
same "a circle of 2,000" "$t/ring.j10"
grep -q 'lists of f1, f2, f3, f4 and 1996 more together' "$t/j.said" || fail "a circle of 2,000: other words"

# A name of 90 letters is whole, and a call in a test on either side makes a circle.
awk 'BEGIN { a = "a"; while (length(a) < 90) a = a "b"
    print "program long\n\nfunctions\n    " a "(rdi n: i64)\n        returns rax i64\n        changes rcx, rdi\n    other(rdi n: i64)\n        returns rax i64\n        changes rcx, rdi"
    print "    third(rdi n: i64)\n        returns rax i64\n        changes rcx, rdi\n    start()\n\ncode\nfunction " a " {\n    if other(2) = 1 { return 1 }\n    return 0\n}"
    print "function other {\n    if 1 = third(2) { return 1 }\n    return 0\n}\nfunction third {\n    if n > 0 { return 2 }\n    return " a "(3)\n}\nfunction start {\n    call other(1)\n    call exit(0)\n}" }' > "$t/long.j10"
same "a long name, and calls in tests" "$t/long.j10"
grep -q 'and third together' "$t/j.said" || fail "a long name: other words"

# f1 keeps the result of f2 in rax, where it comes back: that is a change of its own.
# rcx is changed by f3, and f2, between f1 and f3, puts it back: f1 alone may drop it.
cat > "$t/hand.j10" << 'END'
program hand

functions
    f1(rdi n: i64)
        changes rax, rcx, rdi
    f2(rdi n: i64)
        returns rax i64
        changes rdi
    f3(rdi n: i64)
        changes rax, rcx, rdi
    start()

code
function f1 {
    regs  rax x : i64

    mov f2(1), x
    if x = 1 { mov 2, n }
}
function f2 {
    preserve rcx { call f3(2) }
    return 1
}
function f3 {
    regs  rcx k : i64

    mov 3, k
    if k = n { return }
    call f1(k)
}
function start {
    call f1(1)
    call exit(0)
}
END
same "a result, and a register put back" "$t/hand.j10"

# Every two of these places as the two answers of a div.  Four are written two ways.
two_places() {
    printf 'program places\n\nstruct  Two { a: i32, b: i32 }\n\ndata    one : i32[4] = { 1, 2, 3, 4 }\n        other : i32[4] = { 1, 2, 3, 4 }\n'
    printf '        at : *i32 = 0\n        to : *i32 = 0\n\nfunctions\n    start()\n\ncode\nfunction start {\n'
    printf '    regs  rbx n : i32\n          r12 i : i64\n          r14 j : i64\n          r13 p : *i32\n          r13 t : *Two\n          r15 q : *i32\n'
    printf '    stack s : i32[4]\n          z : i32[4]\n\n    mov 7, n\n    mov 1, i\n    mov 1, j\n    lea one, p\n    lea other, q\n    mov p, at\n    mov q, to\n'
    printf '    mov 0, s[0]\n    mov 0, z[0]\n    idiv 5, n -> %s, %s\n    call exit(0)\n}\n' "$1" "$2"
}
places='one[0] one[2] one[1+1] other[2] p[2] q[2] s[2] s[1+1] z[2] at[2] at[1+1] to[2] one[i] one[j] one[i+0] other[i] p[i] t[i].a p[j] q[i] s[i] z[i] at[i] to[i]'
refused=0
# shellcheck disable=SC2086
set -- $places
while [ $# -gt 0 ]; do
    a=$1
    for b in "$@"; do
        two_places "$a" "$b" > "$t/two.j10"
        same "$a and $b" "$t/two.j10"
        ! grep -q 'both go into' "$t/j.said" || refused=$((refused + 1))
    done
    shift
done
# Each of the 24 with itself, and one[2], s[2], at[2] and one[i] with their other way
[ "$refused" = 28 ] || fail "$refused pairs of places are one, and not 28"

echo "lists-checked $n"
echo "lists-failed $failed"
[ "$failed" -eq 0 ]

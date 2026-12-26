#!/bin/sh
# self/stest.sh - which two places are one, against ./jp10: the two answers of a div
# cannot both go into it.
#
#   sh self/stest.sh [TRANSLATOR]
#
# main's programs that divide into two places, and every pair out of 24 of them.
# DTEST_FIRST=1 stops at the first failure.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch"
tr=$PWD/${1:-self/check}
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s self/where.j10 || exit 2
    ./jp10 build self/check.j10 || exit 2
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
    ./jp10 check "$2" > "$t/c.said" 2>&1
    cs=$?
    timeout 20 "$tr" check "$2" > "$t/j.said" 2>&1
    [ $? = $cs ] && cmp -s "$t/c.said" "$t/j.said" && return
    fail "$1"
    diff "$t/c.said" "$t/j.said" | head -n 6
}

for f in tests/errors/check_div_same_place*.j10 tests/divvia.j10; do same "$f" "$f"; done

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

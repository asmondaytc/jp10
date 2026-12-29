#!/bin/sh
# self/mtest.sh - the memory self/check needs for the largest file there is.
#
#   sh self/mtest.sh [TRANSLATOR]
#
# check, asm and regs of self/check.j10, with 1 GB of addresses and no more, which
# is what ./jp10-seed took once (0.4 GB now).  What is printed has to be ./jp10-seed's.  regs once took 11 GB:
# a list copied for each line of it, and no state of the register walk ever given
# back.  notes has to do with the same.  Then check of one function of 30,000
# lines, since what a statement takes has to come back before its function ends, and
# build of 100,000 structs with starting values.
# self/broken.sh gives a TRANSLATOR to try.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="${TMPDIR:-self/scratch}"
J=${1:-self/check}
if [ -z "${JP10_BUILT:-}" ] && [ $# = 0 ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT

cases=0
fail=0
# same COMMAND FILE
same() {
    ./jp10-seed "$1" "$2" > "$d/c.out" 2> "$d/c.err"
    cs=$?
    (ulimit -v 1048576 && exec timeout 60 "./$J" "$1" "$2") > "$d/j.out" 2> "$d/j.err"
    js=$?
    cases=$((cases + 1))
    if [ "$cs" -ne "$js" ] || ! cmp -s "$d/c.out" "$d/j.out" || ! cmp -s "$d/c.err" "$d/j.err"; then
        fail=$((fail + 1))
        echo "FAIL $1 ${2##*/} in 1 GB: status $js, and ./jp10-seed's is $cs"
        head -n 5 "$d/j.err"
    fi
}

same check self/check.j10
same asm self/check.j10
same regs self/check.j10

awk 'BEGIN {
    print "program long\nuse print\n\nfunctions\n    start()\n\ncode"
    print "function start {\n    regs  rbx a : i64\n\n    mov 0, a"
    for (i = 0; i < 30000; i++) print "    add 1, a"
    print "    call exit(0)\n}"
}' > "$d/long.j10"
same check "$d/long.j10"
# 100,000 structs with starting values
awk 'BEGIN {
    print "program big\nstruct  Row { name: reads *u8, a: i32, b: i32 }\ndata    rows : Row[100000] = {"
    for (i = 0; i < 100000; i++) printf "    { b = %d, name = \"n%d\" }%s\n", i, i, i < 99999 ? "," : " }"
    print "functions\n    start()\ncode\nfunction start {\n    call exit(0)\n}"
}' > "$d/big.j10"
# (Not asm: ./jp10-seed takes 45 seconds to list them.)
cases=$((cases + 1))
./jp10-seed build "$d/big.j10" > "$d/c.out" 2>&1 && mv "$d/big" "$d/big.c"
(ulimit -v 1048576; exec timeout 60 "./$J" build "$d/big.j10") > "$d/j.out" 2>&1
if [ ! -s "$d/big.c" ] || ! cmp -s "$d/big.c" "$d/big" || ! cmp -s "$d/c.out" "$d/j.out"; then
    fail=$((fail + 1))
    echo "FAIL build of 100,000 structs in 1 GB"
    head -n 5 "$d/j.out"
fi
# The notes of the largest program there is, in the same 1 GB
./jp10-seed notes self/check.j10 > "$d/c.out" 2>&1
cases=$((cases + 1))
(ulimit -v 1048576; exec timeout 60 "./$J" notes self/check.j10) > "$d/j.out" 2> "$d/j.err"
js=$?
if [ "$js" -ne 0 ] || ! cmp -s "$d/c.out" "$d/j.out" || [ -s "$d/j.err" ]; then
    fail=$((fail + 1))
    echo "FAIL notes check.j10 in 1 GB: status $js"
    head -n 5 "$d/j.err"
fi
echo "memory-cases $cases"
echo "memory-fail $fail"
[ "$fail" -eq 0 ]

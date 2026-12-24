#!/bin/sh
# self/dtest.sh - the command line of self/check against ./jp10's.
#
#   sh self/dtest.sh
#
# Each case is run by both, and the status, what it prints and its messages
# have to be the same.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="${TMPDIR:-self/scratch}"
C=$PWD/jp10
J=$PWD/self/check
if [ -z "${JP10_BUILT:-}" ]; then
    make -s self/where.j10 || exit 2
    ./jp10 build self/check.j10 || exit 2
fi
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
D=$(cd "$d" && pwd)

cases=0
fail=0
# same WHAT ARGUMENTS...
same() {
    what=$1
    shift
    "$C" "$@" > "$D/c.out" 2> "$D/c.err" < /dev/null
    cs=$?
    "$J" "$@" > "$D/j.out" 2> "$D/j.err" < /dev/null
    js=$?
    cases=$((cases + 1))
    if [ "$cs" -ne "$js" ] || ! cmp -s "$D/c.out" "$D/j.out" || ! cmp -s "$D/c.err" "$D/j.err"; then
        fail=$((fail + 1))
        echo "FAIL $what: C status $cs, JP10 status $js"
        diff "$D/c.err" "$D/j.err" | head -n 10
        diff "$D/c.out" "$D/j.out" | head -n 10
    fi
}

# A path in a message is shorter inside the folder it runs in.
cat > "$D/two.j10" << 'END'
library two

functions
    public write2(rdi n: i64)

code
function write2 {
}
END
cat > "$D/clash.j10" << 'END'
program clash
use two

functions
    write2()
    start()

code
function write2 {
}
function start {
    call exit(0)
}
END
sed 's/program clash/program notlib/; s/use two/use clash/' "$D/clash.j10" > "$D/notlib.j10"
same "public, of a program with its whole path" public "$D/clash.j10"
same "a name a library has too, with its whole path" asm "$D/clash.j10"
same "a program used as a library, with its whole path" asm "$D/notlib.j10"

echo "cases $cases"
echo "driver-fail $fail"
[ "$fail" -eq 0 ]

#!/bin/sh
# self/utest.sh - jp10 regs --probes of self/check against ./jp10's.
#
#   sh self/utest.sh [TRANSLATOR]
#
# Each case is run by both: the status, what is printed, the messages and
# what is left in TMPDIR have to be the same.  self/broken.sh gives a
# TRANSLATOR to try, and then it stops at the first difference.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="${TMPDIR:-self/scratch}"
ROOT=$PWD
C=$PWD/jp10
J=$PWD/${1:-self/check}
if [ -z "${JP10_BUILT:-}" ] && [ $# = 0 ]; then
    make -s self/where.j10 || exit 2
    ./jp10 build self/check.j10 || exit 2
fi
d=$(mktemp -d)
trap 'chmod -R u+rwx "$d"; rm -rf "$d"' EXIT
D=$(cd "$d" && pwd)
export TMPDIR="$D/tmp"
mkdir "$TMPDIR" "$D/w"

cases=0
fail=0
FROM=/dev/null
IN=$PWD
# same WHAT ARGUMENTS...
same() {
    what=$1
    shift
    for t in "$C" "$J"; do
        n=${t##*/}
        (cd "$IN" && exec "$t" "$@") > "$D/$n.out" 2> "$D/$n.err" < "$FROM"
        echo "status $?" >> "$D/$n.out"
        ls -A "$TMPDIR" >> "$D/$n.out" 2> /dev/null
    done
    cases=$((cases + 1))
    if ! cmp -s "$D/jp10.out" "$D/check.out" || ! cmp -s "$D/jp10.err" "$D/check.err"; then
        fail=$((fail + 1))
        echo "FAIL $what"
        diff "$D/jp10.err" "$D/check.err" | head -n 10
        diff "$D/jp10.out" "$D/check.out" | head -n 10
        [ "$J" = "$ROOT/self/check" ] || exit 1
    fi
}

# ---- regs --probes
probe() {
    what=$1
    printf "$2" > "$D/lines"
    FROM=$D/lines
    same "--probes, $what" regs --probes "$3"
    FROM=/dev/null
}
probe "nothing" '' tests/wc.j10
probe "a file that is not there" '1\tx\n' tests/nothing.j10
probe "a file with a mistake" '1\tx\n' tests/errors/check_name_unknown.j10
probe "a library" '1\t# x\n40\tmov rbx, rcx\n' lib/strbuf.j10
probe "a line without a tab" '3\t# x\n4 # y\n5\t# z\n' tests/wc.j10
probe "a line that is not there" '3\t# x\n0\t# y\n' tests/wc.j10
last=$(wc -l < tests/wc.j10)
probe "the line after the last" "$last\\t# x\\n$((last + 1))\\t# x\\n$((last + 1))\\tx\\n" tests/wc.j10
probe "and one more" "$((last + 2))\\t# x\\n" tests/wc.j10
probe "the last with no newline" '30\t# x\n 31\t  # x' tests/wc.j10
printf 'program short\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call exit(0)\n}' > "$D/w/short.j10"
probe "a file with no newline at its end" '9\t# x\n10\t# x\n10\tx y\n10\n' "$D/w/short.j10"
probe "a line of 5,000 bytes" "30\\t# $(printf '%05000d' 7)\\n31\\t# x\\n" tests/wc.j10
probe "a line whose rest is a line too" "30\\t# $(printf '%04090d' 7)30\\t# x\n31\\t# x\\n" tests/wc.j10
probe "a line with two tabs" '30\t# x\ty\n30\tmov\tq, r\n' tests/wc.j10
# Every line of some programs, with a word that is no instruction, and
# with ones that may or may not be right there
for f in tests/wc.j10 tests/flow.j10 tests/checks/index.j10 lib/strings.j10; do
    [ -f "$f" ] || continue
    awk '{ print NR "\tzzz"; print NR "\tmov rbx, rcx"; print NR "\tje break"; if ($1 ~ /^r[a-z0-9]+$/) names[++n] = $2
           if (n) print NR "\tmov 1, " names[1 + NR % n] }' "$f" | awk 'NR % 3 == 0' | head -n 200 > "$D/lines"
    FROM=$D/lines
    same "--probes on $f" regs --probes "$f"
    FROM=/dev/null
done
FROM=/dev/null

echo "probes-cases $cases"
echo "probes-fail $fail"
[ "$fail" -eq 0 ]

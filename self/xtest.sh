#!/bin/sh
# self/xtest.sh - loops in loops, things 5,000 deep in each other, and div with
# decimals: against ./jp10, which had the fixes for them first.
#
#   sh self/xtest.sh [TRANSLATOR]
#
# An inner loop starts from what it settled on before (start_settled), so 18 loops
# in each other take no time: without that each one doubles it, and here a
# translator gets 2 s of the processor.  Random loops come from
# self/deep/loops.awk.  Blocks, parentheses, signs and sums may be 5,000 deep, and
# so may constants and structs that need each other (self/deep/nested.awk), all with
# the 8 MB of stack Linux gives.  What ./jp10 has not got yet, behind switches, is
# held to the same messages, written down here.
# DTEST_FIRST=1 stops at the first failure.  A translator that takes all its processor
# time ends with 152, and self/broken.sh reads that in SPENT (see bound in
# self/dtest.sh).

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch"
J=${1:-self/check}
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s self/where.j10 || exit 2
    ./jp10 build self/check.j10 || exit 2
fi
unset JP10_TEST_BUILD JP10_ELSEIF JP10_CALLTEST
ulimit -S -s 8192

d=$(mktemp -d "$TMPDIR/x.XXXXXX") || exit 2
trap 'rm -rf "$d"' EXIT
n=0
failed=0
bad() {
    failed=$((failed + 1))
    echo "FAIL $*"
    [ -z "${DTEST_FIRST:-}" ] || exit 1
}

spent() { [ "$1" != 152 ] || [ -z "${SPENT:-}" ] || echo "$2" >> "$SPENT"; }

# same NAME SECONDS COMMAND... FILE: the two say the same
same() {
    what=$1 secs=$2
    shift 2
    n=$((n + 1))
    ./jp10 "$@" > "$d/c.out" 2> "$d/c.err"
    cs=$?
    (ulimit -c 0; ulimit -S -t "$secs"; exec "./$J" "$@") > "$d/j.out" 2> "$d/j.err"
    js=$?
    spent $js "$what"
    [ $cs = $js ] && cmp -s "$d/c.out" "$d/j.out" && cmp -s "$d/c.err" "$d/j.err" && return
    bad "$what, $1: status $js, and ./jp10's is $cs"
    diff "$d/c.err" "$d/j.err" | head -n 4
}

# ---- Loops
same "18 loops" 2 check tests/loops18.j10
same "18 loops" 2 asm tests/loops18.j10
awk -v k=loop -v n=100 -f self/deep/nested.awk > "$d/p.j10"
same "100 loops" 5 check "$d/p.j10"
same "a result lost across a loop" 5 check tests/errors/check_restore_result_across_loop.j10
builds=0
for seed in $(seq 1 "${XTEST_SEEDS:-250}"); do
    awk -v seed="$seed" -f self/deep/loops.awk > "$d/p.j10"
    same "loops of seed $seed" 5 check "$d/p.j10"
    [ $cs != 0 ] || builds=$((builds + 1))
    # The notes at every line, too
    same "loops of seed $seed" 5 regs "$d/p.j10"
done
[ -n "${XTEST_SEEDS:-}" ] || [ $builds -ge 60 ] || bad "only $builds of the random programs build"

# ---- div and idiv with decimals
for f in tests/errors/check_*div*.j10; do same "${f##*/}" 5 check "$f"; done

# ---- 5,000 deep
# deep KIND N WANTED: the status, so that a test says what it is for
deep() {
    awk -v k="$1" -v n="$2" -v to="${4:-}" -f self/deep/nested.awk > "$d/p.j10"
    same "$2 of $1" 60 check "$d/p.j10"
    [ $js = "$3" ] || bad "$2 of $1: status $js, not $3"
    [ $js = 0 ] || return
    [ "$2" -gt 5000 ] || [ "$1" = preserve ] || same "$2 of $1" 60 asm "$d/p.j10"
}
for kind in if else jump '(' - + '*+' '*' 'sizeof(' test '&&'; do
    deep "$kind" 5000 0
    deep "$kind" 5001 1
done
# What is under an operator counts, on either side, and what is around it.
deep right 4998 0
deep right 4999 1
deep inside 2500 0
deep inside 2501 1
deep signed 4997 0
deep signed 4998 1
deep counted 4997 0
deep counted 4998 1
# An index in an index is refused either way.
deep '[' 5000 1
deep '[' 5001 1
deep '(' 100000 1
deep if 100000 1
deep beside 6000 0
deep preserve 1000 0
deep preserve 5001 1
for kind in name struct; do deep $kind 4999 0; deep $kind 5000 1; done
for kind in sum sizeof offsetof; do deep $kind 2499 0; deep $kind 2500 1; done
for n0 in 4999 5000 5001; do deep braces $n0 1; done
# One after another, each needs one that is done.
for kind in name sum struct; do deep $kind 6000 0 up; done

# ---- Behind the switches: else if, a call in a test
# on SWITCH KIND N STATUS MESSAGE
on() {
    awk -v k="$2" -v n="$3" -f self/deep/nested.awk > "$d/p.j10"
    n=$((n + 1))
    (export "$1=1"; ulimit -c 0; ulimit -S -t 20; exec "./$J" check "$d/p.j10") > "$d/j.out" 2> "$d/j.err"
    js=$?
    spent $js "$3 of $2"
    [ $js = "$4" ] || { bad "$3 of $2: status $js, not $4"; return; }
    [ -z "$5" ] || grep -qF "$5" "$d/j.err" || bad "$3 of $2: another message"
}
too="error: this is nested more than 5000 deep"
on JP10_ELSEIF chain 5000 0 ''
on JP10_ELSEIF chain 5001 1 "$too"
on JP10_CALLTEST calls 5000 0 ''
on JP10_CALLTEST calls 5001 1 "$too"

echo "deep-cases $n"
echo "deep-fail $failed"
[ "$failed" -eq 0 ]

#!/bin/sh
# self/xtest.sh - loops in loops, things 5,000 deep in each other, and div with
# decimals: against ./jp10-seed, which had the fixes for them first.
#
#   sh self/xtest.sh [TRANSLATOR]
#
# An inner loop starts from what it settled on before (start_settled), so 18 loops
# in each other take no time: without that each one doubles it, and here a
# translator gets 2 s of the processor.  Random loops come from
# self/deep/loops.awk.  Blocks, parentheses, signs and sums may be 5,000 deep, and
# so may constants and structs that need each other (self/deep/nested.awk), all with
# the 8 MB of stack Linux gives.  What ./jp10-seed has not got yet, behind a switch, is
# held to the same messages, written down here.
# First comes a value that not every path writes: the programs of tests/errors, random
# ones from self/deep/unwritten.awk, and loops in each other with that mistake.
# DTEST_FIRST=1 stops at the first failure.  A translator that takes all its processor
# time ends with 152, and self/broken.sh reads that in SPENT (see bound in
# self/dtest.sh).

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch"
J=${1:-self/check}
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
unset JP10_TEST_BUILD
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
    ./jp10-seed "$@" > "$d/c.out" 2> "$d/c.err"
    cs=$?
    (ulimit -c 0; ulimit -S -t "$secs"; exec "./$J" "$@") > "$d/j.out" 2> "$d/j.err"
    js=$?
    spent $js "$what"
    [ $cs = $js ] && cmp -s "$d/c.out" "$d/j.out" && cmp -s "$d/c.err" "$d/j.err" && return
    bad "$what, $1: status $js, and ./jp10-seed's is $cs"
    diff "$d/c.err" "$d/j.err" | head -n 4
}

# ---- A value that not every path writes: the message names the path, and what to write
for f in tests/errors/check_way_*.j10 tests/errors/check_result_*.j10 tests/errors/check_fit_jne_empty.j10 \
    tests/errors/check_else_if_no_value.j10 tests/errors/check_else_before_body.j10 \
    tests/errors/check_trap_fit_wrong_side.j10 tests/errors/check_named_result_empty.j10 \
    tests/errors/check_reg_empty.j10 tests/errors/check_stack_*empty*.j10; do same "${f##*/}" 5 check "$f"; done
same "each advice followed" 5 asm tests/valueadvice.j10
# written NAME BODY: one program of its own, with BODY in it
written() {
    printf 'program unwritten\n\nfunctions\n    f(rdi number: i64)\n        returns rax i64\n        changes rcx, rdx, rsi\n    start()\n\n' > "$d/p.j10"
    printf 'code\nfunction f {\n    regs  rcx size  : i64\n          rdx width : i64\n          rsi count : i64\n\n    mov number, count\n%s\n}\n\nfunction start {\n    call exit(0)\n}\n' "$2" >> "$d/p.j10"
    same "$1" 5 check "$d/p.j10"
    grep -q 'has no value here' "$d/c.err" || bad "$1: it has to be refused for a value not written"
}
written "the outer of two places" '    if count > 8 {
        mov 9, size
        if count > 8 {
            mov 8, size
        } else if count = 7 {
            loop {
                mov 2, width
                dec count
                cmp 0, count
            } jg
        }
    } else if count = 0 {
        mov 9, width
    }
    return width'
written "of two ways out, the one on the smaller line" '    loop {
        if count > 2 {
            mov 8, width
        } else {
            cmp 1, count
            jne break
            mov 9, size
        }
        cmp 2, count
        jl break
        dec count
        cmp 0, count
    } jne
    return size'
written "never written, beside one that a loop may not write" '    cmp 0, count
    je loop {
        if count = 1 { break }
        mov 9, size
        mov size, count
        dec count
        cmp 0, count
    } jne
    return width'
written "the inner loop is named, not the one around it" '    loop {
        if count = 3 {
            mov 2, size
            break
        }
        loop {
            if count = 5 {
                mov 1, size
                dec count
                continue
            }
            dec count
            cmp 2, count
        } jg
        dec count
        cmp 0, count
    } jg
    return size'
written "the path into a loop goes before what is put back in it" '    if count = 7 { mov 4, size }
    loop {
        mov size, width
        if count = 3 {
            preserve rcx { mov 1, size }
        }
        dec count
        cmp 0, count
    } jg
    return width'
named=0
for seed in $(seq 1 "${XTEST_SEEDS:-100}"); do
    awk -v seed="$seed" -f self/deep/unwritten.awk > "$d/p.j10"
    same "a value not written, seed $seed" 5 check "$d/p.j10"
    ! grep -q 'has no value here when' "$d/c.err" || named=$((named + 1))
done
[ -n "${XTEST_SEEDS:-}" ] || [ $named -ge 20 ] || bad "only $named of the random programs have a path to name"
# The walk that looks for the path goes round until the paths settle too: 24 loops take
# 0.6 s, and 10 times that is far too much.
awk -v k=unwritten -v n=24 -f self/deep/nested.awk > "$d/p.j10"
same "24 loops, and a value not written" 6 check "$d/p.j10"
[ $js = 1 ] || bad "24 loops, and a value not written: status $js, not 1"

# ---- Loops
same "18 loops" 2 check tests/loops18.j10
same "18 loops" 2 asm tests/loops18.j10
awk -v k=loop -v n=100 -f self/deep/nested.awk > "$d/p.j10"
same "100 loops" 5 check "$d/p.j10"
# Each loop is settled once, and the walk that reports does not settle it again: seconds
# if it did.  ./jp10-seed still does, so it is not asked here.
awk -v k=loop -v n=1000 -f self/deep/nested.awk > "$d/p.j10"
n=$((n + 1))
(ulimit -c 0; ulimit -S -t 2; exec "./$J" check "$d/p.j10") > "$d/j.out" 2> "$d/j.err"
js=$?
spent $js "1000 loops"
[ $js = 0 ] || bad "1000 loops, check: status $js, not 0"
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

# ---- A decimal of more than 399 characters, which a minus sign is not one of.  One of 399
# is in self/asm/longdec.j10.
for f in tests/errors/read_decimal_*.j10; do same "${f##*/}" 5 check "$f"; done
awk 'BEGIN { while (length(z) < 397) z = z "0"
    print "program minus\n\ndata    a : f64 = -1." z "0\n\nfunctions\n    start()\n\ncode\nfunction start { call exit(0) }" }' > "$d/minus.j10"
same "400 characters and a minus sign" 5 check "$d/minus.j10"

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
for kind in if else jump chain calls '(' - + '*+' '*' 'sizeof(' test '&&'; do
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

echo "deep-cases $n"
echo "deep-fail $failed"
[ "$failed" -eq 0 ]

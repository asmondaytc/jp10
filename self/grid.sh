#!/bin/sh
# self/grid.sh - every instruction and every jump, against ./jp10-seed.
#
#   sh self/grid.sh [TRANSLATOR]
#
# The tables of self/instr.j10 by themselves (self/itable.j10), the search for names in
# quotes that are compared (self/names.awk), and then a small
# program for each instruction, type and first operand, and for each jump and place a
# jump may stand in: those of tests/instructions/programs.awk and self/grid.awk.  What
# jp10 asm, regs and notes print of each, and the status, has to be the same to the
# byte.  DTEST_FIRST=1 stops at the first that is not.  JP10_PART="K N" takes only every
# Nth program, from the Kth on, as self/test.sh does.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch" LC_ALL=C
tr=$PWD/${1:-self/check}
root=$PWD
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
unset JP10_TEST_BUILD
part=${JP10_PART:-0 1}

t=$(mktemp -d "$TMPDIR/g.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
failed=0
fail() { failed=$((failed + 1)); echo "FAIL $*"; }

if [ "${part% *}" = 0 ]; then
    cp self/itable.j10 self/instr.j10 self/ptree.j10 self/scan.j10 "$t/"
    ./jp10-seed build "$t/itable.j10" > "$t/said" 2>&1 || { cat "$t/said"; exit 2; }
    "$t/itable" > "$t/said" 2>&1 || fail "the tables of self/instr.j10: $(cat "$t/said")"

    # jp10 instructions: the same as ./jp10-seed's, and as tests/instrcheck.sh wants it.
    ./jp10-seed instructions > "$t/c.words" 2>&1; echo $? >> "$t/c.words"
    "$tr" instructions > "$t/j.words" 2>&1; echo $? >> "$t/j.words"
    cmp -s "$t/c.words" "$t/j.words" || fail "jp10 instructions: $(diff "$t/c.words" "$t/j.words" | sed -n 2,4p)"
    for p in format jumps words; do
        said=$(sh tests/instrcheck.sh "$tr" "$t/ic" $p 2>&1) || fail "tests/instrcheck.sh $p: $said"
    done

    # No name of an instruction is compared: not one here, and the search finds one.
    set --
    for f in self/*.j10; do
        case $f in self/instr.j10|self/itable.j10|self/where.j10) ;; *) set -- "$@" "$f" "$f" ;; esac
    done
    awk -f self/names.awk self/instr.j10 "$@" > "$t/said"
    [ ! -s "$t/said" ] || fail "$(cat "$t/said")"
    printf '        t_fit = "fit"\n    mov eq(op, "cmp"), y\n    mov is_it(s, t_fit), y\n    if begins(op, "ro") = 1 { mov 1, y }\n    call buf_add(b, "mov")\n    mov same(w, "code"), y      # eq(w, "je")\n' > "$t/x.j10"
    [ "$(awk -f self/names.awk self/instr.j10 "$t/x.j10" "$t/x.j10" | sed 's/.*:\([0-9]*\): .* /\1 /' | tr '\n' ',')" = "2 cmp,3 fit,4 ro," ] || fail "self/names.awk does not find what is there"
fi

mkdir "$t/p" "$t/c" "$t/j"
./jp10-seed instructions > "$t/words" || exit 2
awk -v out="$t/p" -f tests/instructions/programs.awk "$t/words" | cut -f 1,3 > "$t/list"
awk -v out="$t/p" -f self/grid.awk "$t/words" >> "$t/list"
# The same number every day: fewer is a script that broke, not a pass.
[ "$(wc -l < "$t/list")" = "$(find "$t/p" -name '*.j10' | wc -l)" ] && [ "$(wc -l < "$t/list")" -ge 9900 ] || fail "only $(wc -l < "$t/list") programs"
awk -v k="${part% *}" -v n="${part#* }" 'NR % n == k' "$t/list" > "$t/mine" && mv "$t/mine" "$t/list"

# tell TRANSLATOR FILE: what it says of all of them
tell() {
    while IFS='	' read -r p what; do
        echo "== $p"
        for verb in asm regs notes; do
            "$1" $verb "$p.j10" 2>&1
            echo "-- $verb $?"
        done
    done < "$t/list" > "$2"
}
cd "$t/p" || exit 2
tell "$root/jp10-seed" "$t/c/all" &
tell "$tr" "$t/j/all"
wait
taken=$(grep -c '^-- asm 0$' "$t/c/all")
[ "$taken" -ge $((1900 / ${part#* })) ] || fail "only $taken programs are taken by ./jp10-seed"
if ! cmp -s "$t/c/all" "$t/j/all"; then
    for w in c j; do awk -v to="$t/$w" '/^== /{ if (f) close(f); f = to "/" $2 } { print > f }' "$t/$w/all"; done
    while IFS='	' read -r p what; do
        cmp -s "$t/c/$p" "$t/j/$p" && continue
        fail "$what: $(diff "$t/c/$p" "$t/j/$p" | sed -n '2p;/^>/{p;q;}' | tr '\n' ' ')"
        [ -z "${DTEST_FIRST:-}" ] || break
        [ $failed -lt 20 ] || { echo "and more"; break; }
    done < "$t/list"
fi

echo "grid-programs $(wc -l < "$t/list")"
echo "grid-taken $taken"
echo "grid-failed $failed"
[ $failed -eq 0 ]

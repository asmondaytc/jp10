#!/bin/sh
# self/gtest.sh - jp10 upgrade and jp10 asks, against ./jp10-seed.
#
#   sh self/gtest.sh [TRANSLATOR]
#   JP10_PART="0 4" sh self/gtest.sh
#
# First main's own tests, tests/askcheck.sh, which take any translator.  Then two copies
# of the project, written the old way by self/asktest/old.awk: ./jp10-seed upgrades one and
# TRANSLATOR the other, the libraries first until nothing changes, and then the
# programs.  What each says, its status and the new files have to be the same, also for
# the files that are refused.  So has jp10 asks, with --check and without.
# JP10_PART="K N" takes every Nth of main's parts and of the programs, from the Kth.
# DTEST_FIRST=1 stops at the first failure.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch" LC_ALL=C
root=$PWD
tr=$PWD/${1:-self/check}
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
part=${JP10_PART:-0 1}
parts=${part#* }
part=${part% *}
unset JP10_TEST_BUILD
t=$(mktemp -d "$TMPDIR/g.XXXXXX") || exit 2
trap 'chmod -R u+w "$t"; rm -rf "$t"' EXIT
failed=0
. self/skip.sh
fail() {
    failed=$((failed + 1))
    echo "FAIL $1"
    [ -z "${DTEST_FIRST:-}" ] || exit 1
}

# ---- main's tests

. self/allowed.sh
n=0
k=0
# A broken one is held to the small files.
all="project upgrade order stops counts report"
[ $# -eq 0 ] || { all="upgrade report stops order"; part=0; parts=1; }
make -s tests/tools/stopat || exit 2      # for tests/askcheck.sh stops
for one in $all; do
    k=$((k + 1))
    [ $(((k - 1) % parts)) = "$part" ] || continue
    n=$((n + 1))
    # tests/askcheck.sh leaves these out itself, and says nothing.
    case $one in
        stops)
            not_root "upgrade: a file and a folder that are for reading only" || :
            has strace "upgrade: a new text that does not pass the check; written, renamed, and only then said" || :
            ;;
        counts) has strace "asks: what tests/ask/ask.j10 asks for when it runs is in the list" || : ;;
    esac
    # (stops has the command line too, with the words of ./jp10-seed)
    this=$tr
    [ $one != stops ] || { like_c "$tr" "$t/as_main"; this=$t/as_main; }
    sh tests/askcheck.sh "$this" "$t/$one" $one > "$t/said" 2>&1 || { head -n 12 "$t/said"; fail "tests/askcheck.sh $one"; }
done
# call exit in the libraries of a program that uses C
if [ $# -ne 0 ]; then
    ./jp10-seed asks apps/mdedit/mdtext.j10 > "$t/c.out" 2>&1
    "$tr" asks apps/mdedit/mdtext.j10 > "$t/j.out" 2>&1
    cmp -s "$t/c.out" "$t/j.out" || fail "asks apps/mdedit/mdtext.j10"
fi
# Each list here waits for the one below it
n=$((n + 1))
for one in c j; do
    mkdir "$t/chain.$one"
    printf 'program p\n\nfunctions\n    top()\n        changes rax, rcx, r11\n    middle()\n        changes rax, rcx, r11\n    low()\n        changes rax, rcx, r11\n    start()\n\ncode\nfunction top { call middle() }\nfunction middle { call low() }\nfunction low { call getpid() }\nfunction start {\n    call top()\n    call exit(0)\n}\n' > "$t/chain.$one/p.j10"
done
(cd "$t/chain.c" && "$root/jp10-seed" upgrade p.j10 > said 2>&1; echo $? >> said)
(cd "$t/chain.j" && "$tr" upgrade p.j10 > said 2>&1; echo $? >> said)
diff -r "$t/chain.c" "$t/chain.j" > "$t/said" || { head -n 8 "$t/said"; fail "a list that waits for another"; }
echo "upgrade-parts $n"
[ $# -eq 0 ] || exit "$failed"

# ---- The project, upgraded by both

mkdir "$t/c" "$t/j"
find -H lib self apps games bench docs tests learn editor -name '*.j10' -not -path 'self/scratch/*' -not -path 'tests/out/*' 2> /dev/null | sort > "$t/files"
xargs -d '\n' dirname < "$t/files" | sort -u | (cd "$t/c" && xargs -d '\n' mkdir -p)
while IFS= read -r file; do
    case $file in
        lib/syscalls.j10) cp "$file" "$t/c/$file" ;;
        *) awk -f self/asktest/old.awk "$file" > "$t/c/$file" ;;
    esac
done < "$t/files"
cp -r "$t/c/." "$t/j/"
xargs -d '\n' grep -lE '^library ' < "$t/files" > "$t/libs"
grep -vxFf "$t/libs" "$t/files" | awk -v k="$part" -v n="$parts" '(NR - 1) % n == k' > "$t/programs"

# both FILE WORDS: ./jp10-seed and TRANSLATOR do that to it, each in its own copy.  More is 1
# when something was changed, or could not be yet.
compared=0
changed=0
refused=0
both() {
    file=$1
    shift
    (cd "$t/c" && "$root/jp10-seed" "$@" "$file") > "$t/c.out" 2> "$t/c.err"
    cs=$?
    (cd "$t/j" && "$tr" "$@" "$file") > "$t/j.out" 2> "$t/j.err"
    js=$?
    compared=$((compared + 1))
    if [ $cs != $js ] || ! cmp -s "$t/c.out" "$t/j.out" || ! cmp -s "$t/c.err" "$t/j.err" || ! cmp -s "$t/c/$file" "$t/j/$file"; then
        diff "$t/c.out" "$t/j.out" | head -n 4
        diff "$t/c.err" "$t/j.err" | head -n 4
        diff "$t/c/$file" "$t/j/$file" | head -n 4
        fail "$* $file: status $cs and $js"
    fi
    more=1
    if [ $cs != 0 ]; then refused=$((refused + 1)); return; fi
    if grep -q ': nothing to change$' "$t/c.out"; then more=0; else changed=$((changed + 1)); fi
}
cp "$t/libs" "$t/left"
before=0
while [ "$(wc -l < "$t/left")" != "$before" ] || [ "$some" = 1 ]; do
    before=$(wc -l < "$t/left")
    some=0
    : > "$t/next"
    while IFS= read -r file; do
        was=$changed
        both "$file" upgrade
        [ "$more" = 0 ] || echo "$file" >> "$t/next"
        [ "$was" = "$changed" ] || some=1
    done < "$t/left"
    mv "$t/next" "$t/left"
done
while IFS= read -r file; do both "$file" upgrade; done < "$t/programs"
echo "upgrade-changed $changed"
{ [ "$changed" -ge 25 ] && [ "$refused" -ge 100 ]; } || fail "files changed and refused: $changed and $refused, and 25 and 100 were wanted"
awk -v k="$part" -v n="$parts" '(NR - 1) % n == k' "$t/files" > "$t/some"
while IFS= read -r file; do
    both "$file" asks
    both "$file" asks --check
done < "$t/some"
echo "upgrade-compared $compared"
echo "skipped $skipped"
echo "upgrade-failed $failed"
[ "$failed" -eq 0 ]

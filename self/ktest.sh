#!/bin/sh
# self/ktest.sh - ask and asks.
#
#   sh self/ktest.sh [TRANSLATOR]
#
# main's own tests, tests/askcheck.sh, which take any translator: every system call in
# every place an ask may stand, the lists, the results that nothing checks, functions
# that call each other, and asm blocks.  Those for jp10 upgrade and jp10 asks are in
# self/gtest.sh.  The messages of tests/errors/ask*.j10 are held against ./jp10-seed too.  DTEST_FIRST=1 stops at the first part that fails.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch"
tr=$PWD/${1:-self/check}
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
t=$(mktemp -d "$TMPDIR/k.XXXXXX") || exit 2
trap 'chmod -R u+w "$t"; rm -rf "$t"' EXIT
n=0
failed=0
. self/skip.sh
for part in lists old exit names runs newer counter results circles blocks same; do
    n=$((n + 1))
    if sh tests/askcheck.sh "$tr" "$t/$part" $part > "$t/said" 2>&1; then
        # Linux may let this user have no counter: then it is a test that did not run.
        ! grep -q '^not allowed$' "$t/said" || skip "ask: perf_event_open counts" "a user whom Linux allows a counter"
        continue
    fi
    failed=$((failed + 1))
    echo "FAIL tests/askcheck.sh $part"
    head -n 12 "$t/said"
    [ -z "${DTEST_FIRST:-}" ] || exit 1
done
# What is refused: the message is the one of ./jp10-seed.
for file in tests/errors/ask*.j10 tests/errors/check_asm_uses_undeclared.j10; do
    n=$((n + 1))
    ./jp10-seed check "$file" > "$t/c" 2>&1
    cs=$?
    "$tr" check "$file" > "$t/j" 2>&1
    [ $? = $cs ] && cmp -s "$t/c" "$t/j" && continue
    failed=$((failed + 1))
    echo "FAIL check $file"
    diff "$t/c" "$t/j" | head -n 6
    [ -z "${DTEST_FIRST:-}" ] || exit 1
done
# What these say in start, where f and getpid are functions of the program: which
# mistake comes first, _ where it may not stand, and a function never called.
mkdir "$t/two"
while IFS= read -r line; do
    n=$((n + 1))
    printf 'program p\n\nfunctions\n    f()\n        returns rax i64\n    getpid()\n        returns rax i64\n    start()\n\ncode\nfunction f { return 1 }\nfunction getpid { return 2 }\nfunction start {\n    %b\n    call exit(0)\n}\n' "$line" > "$t/two/p.j10"
    for one in "$PWD/jp10-seed" "$tr"; do
        (cd "$t/two" && "$one" check p.j10 && "$one" notes p.j10) > "$t/${one##*/}.said" 2>&1
        echo "$?" >> "$t/${one##*/}.said"
    done
    cmp -s "$t/jp10-seed.said" "$t/${tr##*/}.said" && continue
    failed=$((failed + 1))
    echo "FAIL $line"
    diff "$t/jp10-seed.said" "$t/${tr##*/}.said" | head -n 6
    [ -z "${DTEST_FIRST:-}" ] || exit 1
done << 'END'
if getppid() = f() { trap }
if f() = getppid() { trap }
if ask getppid() = getppid() { trap }
if getuid() = ask getppid() { trap }
if getuid() = getppid() { trap }
if getpid() = getppid() { trap }
mov ask getpid(), _\n    call f()
asm changes rax, rcx, r11 asks getppid, getuid, getppid {\n        syscall\n    }
mov getppid(), _
mov getpid(), _
mov f(), _
mov exit(1), _
mov ask exit(1), _
mov nothing(), _
mov print("a"), _
END
# A library whose getpid is never called is not needed: ask getpid is the kernel's.
n=$((n + 1))
printf 'library own\n\nfunctions\n    public getpid()\n        returns rax i64\n\ncode\nfunction getpid { return 2 }\n' > "$t/two/own.j10"
printf 'program p\nuse own\n\nfunctions\n    start()\n\ncode\nfunction start {\n    mov ask getpid(), _\n    call exit(0)\n}\n' > "$t/two/p.j10"
if [ "$(cd "$t/two" && "$tr" notes p.j10 2>&1)" != "$(root=$PWD; cd "$t/two" && "$root/jp10-seed" notes p.j10 2>&1)" ]; then
    failed=$((failed + 1))
    echo "FAIL a library with a getpid"
fi
echo "ask-parts $n"
echo "skipped $skipped"
echo "ask-failed $failed"
[ "$failed" -eq 0 ]

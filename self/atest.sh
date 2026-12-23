#!/bin/sh
# self/atest.sh - ./jp10 asm against self/check asm.
#
#   sh self/atest.sh
#
# The same files as self/ctest.sh.  A file with a function body is later:
# this piece has not lowered one yet.  Every other file must agree on
# stdout, stderr and status.  The .s from a build waits until a program
# in this set assembles; these files are libraries and errors.

cd "$(dirname "$0")/.." || exit 2

echo "building the JP10 checker"
./jp10 build self/check.j10 || exit 2

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

find lib self tests apps games -path tests/out -prune -o -name '*.j10' -print \
    | sort > "$tmp/files"

: > "$tmp/libindex"
: > "$tmp/libnames"
find apps games -name '*.j10' | sort | while IFS= read -r f; do
    name=$(sed -n 's/^library //p' "$f" | head -n 1 | awk '{ print $1 }')
    [ -n "$name" ] || continue
    [ -f "lib/$name.j10" ] && continue
    if grep -F -x -q -- "$name" "$tmp/libnames"; then
        continue
    fi
    printf '%s\n' "$name" >> "$tmp/libnames"
    printf '%s\t%s\n' "$name" "$f" >> "$tmp/libindex"
done
if [ -f tests/header/mylib.expected ]; then
    printf 'mylib\ttests/header/mylib.expected\n' >> "$tmp/libindex"
fi

stage_of() {
    srcfile=$1
    progdir=$(dirname "$srcfile")
    : > "$tmp/seen"
    : > "$tmp/closure"
    : > "$tmp/q"
    printf '%s\n' "$srcfile" > "$tmp/q"
    qi=0
    need_stage=0
    while :; do
        qi=$((qi + 1))
        cur=$(sed -n "${qi}p" "$tmp/q")
        [ -n "$cur" ] || break
        dir=$(dirname "$cur")
        sed -n 's/^use //p' "$cur" > "$tmp/uses"
        while IFS= read -r useline; do
            name=$(printf '%s\n' "$useline" | awk '{ print $1 }')
            [ -n "$name" ] || continue
            if grep -F -x -q -- "$name" "$tmp/seen"; then
                continue
            fi
            if [ -f "$dir/$name.j10" ]; then
                got="$dir/$name.j10"
            elif [ -f "lib/$name.j10" ]; then
                printf '%s\n' "$name" >> "$tmp/seen"
                continue
            else
                got=$(awk -F '\t' -v n="$name" '$1 == n { print $2; exit }' "$tmp/libindex")
                [ -n "$got" ] || continue
            fi
            case "$got" in
                lib/*) printf '%s\n' "$name" >> "$tmp/seen"; continue ;;
            esac
            printf '%s\n' "$name" >> "$tmp/seen"
            printf '%s\t%s\n' "$name" "$got" >> "$tmp/closure"
            printf '%s\n' "$got" >> "$tmp/q"
            if [ "$got" != "$progdir/$name.j10" ]; then
                need_stage=1
            fi
        done < "$tmp/uses"
    done
    if [ "$need_stage" -eq 0 ]; then
        printf '%s\n' "$srcfile"
        return
    fi
    dest=$(mktemp -d "$tmp/stage.XXXXXX")
    cp "$srcfile" "$dest/$(basename "$srcfile")"
    while IFS= read -r row; do
        name=${row%%	*}
        got=${row#*	}
        cp "$got" "$dest/$name.j10"
    done < "$tmp/closure"
    printf '%s\n' "$dest/$(basename "$srcfile")"
}

# A function body.  The functions section is not one.
has_body() {
    awk '{ sub(/#.*/, "") } $1 == "function" { found = 1 } END { exit found ? 0 : 1 }' "$1"
}

match=0
later=0
fail=0
n=0

while IFS= read -r path; do
    n=$((n + 1))
    if has_body "$path"; then
        later=$((later + 1))
        continue
    fi
    base=${path%.j10}
    run=$(stage_of "$path")
    if [ -f "$base.syscalls" ]; then
        JP10_SYSCALLS="$base.syscalls" ./jp10 asm "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
        ./self/check asm "$run" "$base.syscalls" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    else
        ./jp10 asm "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
        ./self/check asm "$run" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    fi
    if [ "$cs" -eq "$js" ] && cmp -s "$tmp/c.out" "$tmp/j.out" && cmp -s "$tmp/c.err" "$tmp/j.err"; then
        match=$((match + 1))
    else
        fail=$((fail + 1))
        echo "FAIL $path"
        echo "    C status $cs, JP10 status $js"
        diff -u "$tmp/c.err" "$tmp/j.err" | head -n 30
        diff -u "$tmp/c.out" "$tmp/j.out" | head -n 40
    fi
done < "$tmp/files"

echo "files $n"
echo "match $match"
echo "later $later"
echo "fail $fail"
[ "$fail" -eq 0 ]

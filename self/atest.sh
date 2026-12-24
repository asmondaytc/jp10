#!/bin/sh
# self/atest.sh - ./jp10 asm against self/check asm.
#
#   sh self/atest.sh
#
# The same files as self/ctest.sh.  A file that ./jp10 refuses is compared
# whatever is in it: nothing of it is lowered.  A file whose code this piece
# lowers is compared, the listing, and for a program the .s a build writes
# too.  Any other function body is later.  A file with no function body is compared on
# the listing only.

cd "$(dirname "$0")/.." || exit 2

mkdir -p self/scratch
export TMPDIR=self/scratch

# self/test.sh has built it, and sets JP10_BUILT.
if [ -z "${JP10_BUILT:-}" ]; then
    echo "building the JP10 checker"
    ./jp10 build self/check.j10 || exit 2
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

find lib self tests apps games -path tests/out -prune -o -path self/scratch -prune -o -name '*.j10' -print \
    | sort > "$tmp/files"

# JP10_PART="K N" takes every Nth file from the Kth, counted from 0, by size.
if [ -n "${JP10_PART:-}" ]; then
    xargs -d '\n' stat -c '%s %n' < "$tmp/files" | sort -k1,1nr -k2 \
        | awk -v part="$JP10_PART" 'BEGIN { split(part, p, " ") }
            (NR - 1) % p[2] == p[1] { sub(/^[0-9]+ /, ""); print }' | sort > "$tmp/part"
    mv "$tmp/part" "$tmp/files"
fi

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

# Code this piece lowers: system calls, the straight-line instructions,
# if, loops and jumps.  A block may be written on one line, so a line is cut
# at its braces.  A regs or stack line may continue on the next line.  A mov
# of a call stays later, and so does a function with decimals.
is_lowered() {
    awk '
        BEGIN {
            while ((getline line < "lib/syscalls.j10") > 0) {
                if (line ~ /^syscall /) {
                    sub(/^syscall[ ]+[0-9]+[ ]+/, "", line)
                    sub(/\(.*/, "", line)
                    sy[line] = 1
                }
            }
        }
        function one(s,    name) {
            gsub(/^[ \t]+|[ \t]+$/, "", s)
            if (s == "") return
            if (s ~ /^call /) {
                name = s
                sub(/^call[ ]+/, "", name)
                sub(/\(.*/, "", name)
                if (!sy[name]) other = 1
                return
            }
            if (s ~ /^(mov|add|sub|and|or|xor|cmp|test|inc|dec|neg|not|lea|shl|shr|sar|rol|ror)([ \t]|$)/) {
                if (s ~ /^mov[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]*\(/ && s !~ /^mov[ \t]+(sizeof|offsetof)[ \t]*\(/) other = 1
                return
            }
            if (s ~ /^return[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]*\(/ && s !~ /^return[ \t]+(sizeof|offsetof)[ \t]*\(/) { other = 1; return }
            if (s ~ /^(return|if|else|loop|break|continue)([ \t]|$)/) return
            if (s ~ /^j(e|ne|z|nz|l|le|g|ge|b|be|a|ae|o|no|p|np)([ \t]+(loop|break|continue)([ \t]+[A-Za-z_][A-Za-z0-9_]*)?)?$/) return
            other = 1
        }
        {
            line = $0
            # What is in a text or a character is not code.
            gsub(/\\./, "", line)
            gsub(/"[^"]*"/, "\"\"", line)
            gsub(/\047[^\047]*\047/, "0", line)
            sub(/#.*/, "", line)
            gsub(/^[ \t]+|[ \t]+$/, "", line)
            if (line == "") next
            if (line ~ /^code$/) { incode = 1; next }
            if (!incode) next
            if (line ~ /:[ \t]*f(32|64)/) other = 1
            sub(/^function [A-Za-z0-9_]+/, "", line)
            if (line ~ /^(regs|stack)[ \t]/) next
            if (line ~ /:/) next
            # A call that goes over lines is one statement.
            whole = whole " " line
            opened = gsub(/\(/, "(", whole)
            if (opened > gsub(/\)/, ")", whole)) next
            n = split(whole, part, /[{}]/)
            whole = ""
            for (i = 1; i <= n; i++) one(part[i])
        }
        END { exit other ? 1 : 0 }
    ' "$1"
}

mkdir -p "$tmp/bin"
cat > "$tmp/bin/as" << 'EOF'
#!/bin/sh
for a in "$@"; do
    case $a in
        *.s) cp "$a" "$AS_SAVE" ;;
    esac
done
exec /usr/bin/as "$@"
EOF
chmod +x "$tmp/bin/as"

match=0
later=0
fail=0
n=0
built=0
refused=0

while IFS= read -r path; do
    n=$((n + 1))
    base=${path%.j10}
    run=$(stage_of "$path")
    if [ -f "$base.syscalls" ]; then
        JP10_SYSCALLS="$base.syscalls" ./jp10 asm "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
    else
        ./jp10 asm "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
    fi
    body=0
    if has_body "$path"; then
        body=1
        if [ "$cs" -eq 0 ] && ! is_lowered "$path"; then
            later=$((later + 1))
            continue
        fi
    fi
    if [ -f "$base.syscalls" ]; then
        ./self/check asm "$run" "$base.syscalls" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    else
        ./self/check asm "$run" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    fi
    ok=0
    if [ "$cs" -eq "$js" ] && cmp -s "$tmp/c.out" "$tmp/j.out" && cmp -s "$tmp/c.err" "$tmp/j.err"; then
        ok=1
    else
        echo "FAIL $path"
        echo "    C status $cs, JP10 status $js"
        diff -u "$tmp/c.err" "$tmp/j.err" | head -n 30
        diff -u "$tmp/c.out" "$tmp/j.out" | head -n 40
    fi
    if [ "$cs" -ne 0 ]; then
        refused=$((refused + 1))
    fi
    if [ "$ok" -eq 1 ] && [ "$body" -eq 1 ] && [ "$cs" -eq 0 ] && grep -q '^program ' "$path"; then
        bdir=$tmp/bld
        rm -rf "$bdir"
        mkdir -p "$bdir"
        # The program, and its own libraries, which stage_of found.  No .s
        # is left from the file before this one.
        rm -f "$tmp/c.s" "$tmp/j.s"
        cp "$run" "$bdir/$(basename "$run")"
        while IFS= read -r row; do
            cp "${row#*	}" "$bdir/${row%%	*}.j10"
        done < "$tmp/closure"
        src=$bdir/$(basename "$run")
        if [ -f "$base.syscalls" ]; then
            JP10_SYSCALLS="$base.syscalls" AS_SAVE=$tmp/c.s PATH="$tmp/bin:$PATH" \
                ./jp10 build "$src" > "$tmp/c.bout" 2> "$tmp/c.berr"
            cbs=$?
            AS_SAVE=$tmp/j.s PATH="$tmp/bin:$PATH" \
                ./self/check build "$src" "$base.syscalls" > "$tmp/j.bout" 2> "$tmp/j.berr"
            jbs=$?
        else
            AS_SAVE=$tmp/c.s PATH="$tmp/bin:$PATH" \
                ./jp10 build "$src" > "$tmp/c.bout" 2> "$tmp/c.berr"
            cbs=$?
            AS_SAVE=$tmp/j.s PATH="$tmp/bin:$PATH" \
                ./self/check build "$src" > "$tmp/j.bout" 2> "$tmp/j.berr"
            jbs=$?
        fi
        # A build that stops before the .s, as for a C library that is not
        # installed, has to stop so in both.
        if [ "$cbs" -ne 0 ] && [ ! -f "$tmp/c.s" ] && [ ! -f "$tmp/j.s" ]; then
            : > "$tmp/c.s"
            : > "$tmp/j.s"
        fi
        if [ "$cbs" -eq "$jbs" ] && cmp -s "$tmp/c.s" "$tmp/j.s" \
            && cmp -s "$tmp/c.bout" "$tmp/j.bout" && cmp -s "$tmp/c.berr" "$tmp/j.berr"; then
            [ "$cbs" -ne 0 ] || built=$((built + 1))
        else
            ok=0
            echo "FAIL .s $path"
            echo "    C status $cbs, JP10 status $jbs"
            diff -u "$tmp/c.berr" "$tmp/j.berr" | head -n 20
            diff -u "$tmp/c.s" "$tmp/j.s" | head -n 40
        fi
    fi
    if [ "$ok" -eq 1 ]; then
        match=$((match + 1))
    else
        fail=$((fail + 1))
    fi
done < "$tmp/files"

echo "files $n"
echo "match $match"
echo "refused $refused"
echo "later $later"
echo "built $built"
echo "fail $fail"
[ "$fail" -eq 0 ]

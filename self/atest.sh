#!/bin/sh
# self/atest.sh - ./jp10 asm against self/check asm.
#
#   sh self/atest.sh
#
# The same files as self/ctest.sh.  A file that ./jp10 refuses is compared
# whatever is in it: nothing of it is lowered.  A file whose code is all in
# the pieces that are done is compared, the listing; any other is later.  For
# a program the .s a build writes is compared too, unless a function it
# reaches in a library is later: that is counted as built-later.

cd "$(dirname "$0")/.." || exit 2

mkdir -p self/scratch
export TMPDIR=self/scratch

# self/test.sh has built it, and sets JP10_BUILT.
if [ -z "${JP10_BUILT:-}" ]; then
    echo "building the JP10 checker"
    make -s self/where.j10 || exit 2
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

# Is all of this file's code in the pieces that are done?  With names, only
# those functions of it.  Read from the source, and not asked of the
# translator, so that one it leaves out by mistake is a failure.
is_lowered() {
    awk -v names="${2:-}" '
        BEGIN {
            some = split(names, list, " ")
            for (i = 1; i <= some; i++) wanted[list[i]] = 1
            want = 1
        }
        function one(s) {
            gsub(/^[ \t]+|[ \t]+$/, "", s)
            if (s == "") return
            if (s ~ /^(call|mov|add|sub|and|or|xor|cmp|test|inc|dec|neg|not|lea|shl|shr|sar|rol|ror|imul|fit|i?div)([ \t]|$)/) return
            if (s ~ /^(return|if|else|loop|break|continue|preserve|restore)([ \t]|$)/) return
            if (s ~ /^j(e|ne|z|nz|l|le|g|ge|b|be|a|ae|o|no|p|np)([ \t]+(loop|break|continue)([ \t]+[A-Za-z_][A-Za-z0-9_]*)?)?$/) return
            other = 1
        }
        # The names a line gives a decimal type.
        function decimals(s, into,    at, part, m, i) {
            m = split(s, part, /[,({}]|[ \t]regs[ \t]|[ \t]stack[ \t]/)
            for (i = 1; i <= m; i++)
                if (part[i] ~ /[A-Za-z0-9_][ \t]*:.*f(32|64)/) {
                    at = part[i]
                    sub(/[ \t]*:.*/, "", at)
                    sub(/.*[ \t]/, "", at)
                    into[at] = 1
                }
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
            if (line ~ /^(const|struct|data|buffers|text|functions)([ \t]|$)/) section = $1
            if (line ~ /^code$/) { incode = 1; next }
            if (!incode && section == "functions") {
                if (line ~ /^(public[ \t]+)?[A-Za-z_][A-Za-z0-9_]*\(/) {
                    fn = line
                    sub(/^public[ \t]+/, "", fn)
                    sub(/\(.*/, "", fn)
                }
                if (line !~ /^(changes|uses)/ && line ~ /xmm|f32|f64/) dec[fn] = 1
                next
            }
            if (!incode) {
                decimals(line, dec)
                if (line ~ /=[ \t]*-?[0-9]+\.[0-9]/) {
                    fn = line
                    sub(/[ \t]*[:=].*/, "", fn)
                    sub(/.*[ \t]/, "", fn)
                    dec[fn] = 1
                }
                next
            }
            if (line ~ /^function /) {
                fn = line
                sub(/^function[ \t]+/, "", fn)
                sub(/[^A-Za-z0-9_].*/, "", fn)
                want = some == 0 || (fn in wanted)
                if (want && (fn in dec)) other = 1
                split("", own)
                sub(/^function [A-Za-z0-9_]+/, "", line)
            }
            if (!want) next
            if (line ~ /^(regs|stack)[ \t]/ || line ~ /:/) { decimals(line, own); next }
            words = line
            if (words ~ /xmm|[0-9]\.[0-9]/) other = 1
            gsub(/[^A-Za-z0-9_]+/, " ", words)
            nw = split(words, word, " ")
            for (i = 1; i <= nw; i++) if ((word[i] in dec) || (word[i] in own)) other = 1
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

# Does this file, or a library it uses, have a function of C?  stage_of has
# listed them.
uses_c() {
    {
        printf '%s\n' "$1"
        cut -f 2 "$tmp/closure"
        sed 's|.*|lib/&.j10|' "$tmp/seen"
    } | while IFS= read -r one; do
        [ -f "$one" ] && grep -E -q '^(functions)?[[:space:]]*(public )?c [a-z_A-Z0-9]+\(' "$one" && echo c
    done | grep -q c
}

# Is every function in the .s that a library brought, in the pieces done?
# The .s of ./jp10 names the files, and the functions the program reaches.
libs_lowered() {
    reached=$(sed -n 's/^\t\.type\t\(.*\), @function$/\1/p' "$1" | tr '\n' ' ')
    sed -n 's/^\t\.file\t[0-9]* "\(.*\)"$/\1/p' "$1" | sed 1d > "$tmp/libfiles"
    while IFS= read -r one; do
        unit=$(basename "$one" .j10)
        is_lowered "$one" "$(printf '%s' " $reached" | sed "s/ $unit\\./ /g")" || return 1
    done < "$tmp/libfiles"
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
slater=0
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
        if [ "$cs" -eq 0 ] && { uses_c "$path" || ! is_lowered "$path"; }; then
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
        else
            AS_SAVE=$tmp/c.s PATH="$tmp/bin:$PATH" \
                ./jp10 build "$src" > "$tmp/c.bout" 2> "$tmp/c.berr"
            cbs=$?
        fi
        if [ -f "$tmp/c.s" ]; then
            # The whole path of lib/, made short in both.
            sed -i "s|^\(\t\.file\t[0-9]* \"\)$PWD/lib/|\1lib/|" "$tmp/c.s"
            # Not built when a function is later: ld would fail.
            if ! libs_lowered "$tmp/c.s"; then
                slater=$((slater + 1))
                match=$((match + 1))
                continue
            fi
        fi
        if [ -f "$base.syscalls" ]; then
            AS_SAVE=$tmp/j.s PATH="$tmp/bin:$PATH" \
                ./self/check build "$src" "$base.syscalls" > "$tmp/j.bout" 2> "$tmp/j.berr"
            jbs=$?
        else
            AS_SAVE=$tmp/j.s PATH="$tmp/bin:$PATH" \
                ./self/check build "$src" > "$tmp/j.bout" 2> "$tmp/j.berr"
            jbs=$?
        fi
        [ ! -f "$tmp/j.s" ] || sed -i "s|^\(\t\.file\t[0-9]* \"\)$PWD/lib/|\1lib/|" "$tmp/j.s"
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
echo "built-later $slater"
echo "fail $fail"
[ "$fail" -eq 0 ]

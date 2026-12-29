#!/bin/sh
# self/ctest.sh - the JP10 checker against ./jp10-seed check.
#
#   sh self/ctest.sh
#
# Every .j10 file under lib/, self/, tests/, apps/ and games/, except
# tests/out.  A program that uses a library living in apps/ or games/,
# or the header test's mylib, is copied into a temp directory with those
# libraries beside it, so both checkers find the same files.  A sibling
# NAME.syscalls of the original program is the declarations file for
# both.  Every file has to match on stdout, stderr and status, the ones that
# ./jp10-seed refuses too: no difference is let through.  where, public and regs are
# compared the same way, on every one of those files, and so is notes.  where is run for a sample
# of names from the file: one declaration, one function, one regs or stack name,
# and one more, up to four.  A file with none still runs where once.  regs is run
# with no line number.  A sibling NAME.syscalls file is JP10_SYSCALLS for both.

cd "$(dirname "$0")/.." || exit 2

# What a run writes goes in self/scratch, unless TMPDIR names another folder.
mkdir -p self/scratch
export TMPDIR="${TMPDIR:-self/scratch}"

# self/test.sh has built it, and sets JP10_BUILT.
if [ -z "${JP10_BUILT:-}" ]; then
    echo "building the JP10 checker"
    make -s jp10-seed self/where.j10 || exit 2
    # JP10_BUILD_CHECK=1 builds with jp10 build --check. The ordinary run does not.
    if [ -n "${JP10_BUILD_CHECK:-}" ]; then
        echo "jp10 build --check"
        ./jp10-seed build --check self/check.j10 || exit 2
    else
        ./jp10-seed build self/check.j10 || exit 2
    fi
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

# Library name to the file that defines it, for names that are not in lib/.
# The first path in sorted order wins.  mylib is the header the tests
# compare; jp10 header writes it, and it is not a .j10 source file.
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

# Where both checkers should read this program.  Printed path.  A library
# the checker would not find beside the program or in lib/ is copied in,
# and so is every library that copy itself uses.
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

accepted=0
match=0
fail=0
n=0

while IFS= read -r path; do
    n=$((n + 1))
    base=${path%.j10}
    run=$(stage_of "$path")
    if [ -f "$base.syscalls" ]; then
        JP10_SYSCALLS="$base.syscalls" ./jp10-seed check "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
        JP10_SYSCALLS="$base.syscalls" ./self/check check "$run" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    else
        ./jp10-seed check "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
        ./self/check check "$run" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    fi

    [ "$cs" -ne 0 ] || accepted=$((accepted + 1))
    if [ "$cs" -eq "$js" ] && cmp -s "$tmp/c.out" "$tmp/j.out" && cmp -s "$tmp/c.err" "$tmp/j.err"; then
        if [ -f "$base.syscalls" ]; then export JP10_SYSCALLS="$base.syscalls"; fi
        ./jp10-seed notes "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
        ./self/check notes "$run" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
        unset JP10_SYSCALLS
    fi
    if [ "$cs" -eq "$js" ] && cmp -s "$tmp/c.out" "$tmp/j.out" && cmp -s "$tmp/c.err" "$tmp/j.err"; then
        match=$((match + 1))
        continue
    fi
    fail=$((fail + 1))
    echo "FAIL $path"
    echo "    C status $cs, JP10 status $js"
    diff -u "$tmp/c.err" "$tmp/j.err" | head -n 20
    diff -u "$tmp/c.out" "$tmp/j.out" | head -n 20
done < "$tmp/files"

echo "files $n"
echo "accepted $accepted"
echo "match $match"
echo "fail $fail"

check_fail=$fail

# Up to four names: a declaration, a function, a regs or stack name, and
# one more.  The line is the line that name is written on.  A file with
# no name still produces one where command.
sample_where() {
    awk '
        function ident(s) { return s ~ /^[A-Za-z_][A-Za-z0-9_]*$/ }
        function isreg(s) {
            return s ~ /^(rax|rbx|rcx|rdx|rsi|rdi|rbp|rsp|r[0-9]+|xmm[0-9]+)$/
        }
        function add(kind, ln, name) {
            sub(/\{$/, "", name)
            if (!ident(name)) return
            if (name in any) return
            any[name] = 1
            n[kind]++
            item[kind, n[kind]] = ln " " name
            oline[++norder] = ln " " name
        }
        function declname(    i, w) {
            i = 1
            if ($i == "public") i++
            w = $i
            if (w != "const" && w != "data" && w != "text" && w != "struct" && w != "buffers" && w != "c" && w != "callback")
                return ""
            i++
            if ($i == "public") i++
            w = $i
            sub(/\{$/, "", w)
            return w
        }
        /^[[:space:]]*$/ {
            if (sec == "decl" || sec == "buf") sec = "top"
            inrun = ""
            next
        }
        /^[[:space:]]*#/ { next }
        {
            if (first == "") {
                for (i = 1; i <= NF; i++) {
                    w = $i
                    sub(/[^A-Za-z0-9_].*/, "", w)
                    if (ident(w)) { first = NR " " w; break }
                }
            }
        }
        /^functions[[:space:]]*(#.*)?$/ { sec = "fn"; inrun = ""; next }
        /^code[[:space:]]*(#.*)?$/ { sec = "code"; inrun = ""; next }
        /^buffers[[:space:]]/ {
            sec = "buf"
            inrun = ""
            w = declname()
            if (w != "") add("decl", NR, w)
            next
        }
        /^(public[[:space:]]+)?(const|data|text|struct|c|callback)[[:space:]]/ {
            sec = "decl"
            inrun = ""
            w = declname()
            if (w != "") add("decl", NR, w)
            next
        }
        sec == "decl" && /^[[:space:]]/ {
            w = $1
            if (w == "public") w = $2
            add("decl", NR, w)
            next
        }
        sec == "buf" && /^[[:space:]]/ {
            w = $1
            if (w == "public") w = $2
            add("decl", NR, w)
            next
        }
        sec == "fn" && /^[[:space:]]/ && /\(/ {
            i = 1
            if ($i == "public" || $i == "c" || $i == "callback") i++
            w = $i
            sub(/\(.*/, "", w)
            add("func", NR, w)
            next
        }
        sec == "code" && /^    regs[[:space:]]/ {
            inrun = "regs"
            add("local", NR, $3)
            next
        }
        sec == "code" && /^    stack[[:space:]]/ {
            inrun = "stack"
            w = $2
            if (w == "public") w = $3
            add("local", NR, w)
            next
        }
        sec == "code" && inrun != "" && /^          [^[:space:]]/ {
            if (inrun == "regs" && isreg($1)) add("local", NR, $2)
            else add("local", NR, $1)
            next
        }
        {
            if ($0 !~ /^[[:space:]]/ && (sec == "decl" || sec == "buf")) sec = "top"
            inrun = ""
        }
        END {
            shown = 0
            for (k = 1; k <= 3; k++) {
                kind = k == 1 ? "decl" : (k == 2 ? "func" : "local")
                if (n[kind] > 0 && shown < 4) {
                    print item[kind, 1]
                    used[item[kind, 1]] = 1
                    shown++
                }
            }
            for (i = 1; i <= norder && shown < 4; i++) {
                if (used[oline[i]]) continue
                print oline[i]
                used[oline[i]] = 1
                shown++
            }
            if (shown == 0) {
                if (first != "") print first
                else print "1 name"
            }
        }
    ' "$1"
}

note_where() {
    wfail=$((wfail + 1))
    echo "FAIL $1"
    if [ "$wshown" -lt 8 ]; then
        wshown=$((wshown + 1))
        echo "    C status $cs, JP10 status $js"
        diff -u "$tmp/c.out" "$tmp/j.out" | head -n 20
        diff -u "$tmp/c.err" "$tmp/j.err" | head -n 20
    fi
}

wfail=0
wshown=0
echo "where and public"
while IFS= read -r path; do
    base=${path%.j10}
    run=$(stage_of "$path")
    sample_where "$path" > "$tmp/sample"
    while IFS= read -r spec; do
        line=${spec%% *}
        name=${spec#* }
        if [ -f "$base.syscalls" ]; then
            JP10_SYSCALLS="$base.syscalls" ./jp10-seed where "$run" "$line" "$name" > "$tmp/c.out" 2> "$tmp/c.err"
            cs=$?
            JP10_SYSCALLS="$base.syscalls" ./self/check where "$run" "$line" "$name" > "$tmp/j.out" 2> "$tmp/j.err"
            js=$?
        else
            ./jp10-seed where "$run" "$line" "$name" > "$tmp/c.out" 2> "$tmp/c.err"
            cs=$?
            ./self/check where "$run" "$line" "$name" > "$tmp/j.out" 2> "$tmp/j.err"
            js=$?
        fi
        if [ "$cs" != "$js" ] || ! cmp -s "$tmp/c.out" "$tmp/j.out" || ! cmp -s "$tmp/c.err" "$tmp/j.err"; then
            note_where "where $path $line $name"
        fi
    done < "$tmp/sample"
    if [ -f "$base.syscalls" ]; then
        JP10_SYSCALLS="$base.syscalls" ./jp10-seed public "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
        JP10_SYSCALLS="$base.syscalls" ./self/check public "$run" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    else
        ./jp10-seed public "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
        ./self/check public "$run" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    fi
    if [ "$cs" != "$js" ] || ! cmp -s "$tmp/c.out" "$tmp/j.out" || ! cmp -s "$tmp/c.err" "$tmp/j.err"; then
        note_where "public $path"
    fi
done < "$tmp/files"

echo "where-public-fail $wfail"

# regs prints the register report, and for a file that is refused the use lines
# may come first.
rfail=0
rshown=0
echo "regs"
while IFS= read -r path; do
    base=${path%.j10}
    run=$(stage_of "$path")
    if [ -f "$base.syscalls" ]; then
        JP10_SYSCALLS="$base.syscalls" ./jp10-seed regs "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
        JP10_SYSCALLS="$base.syscalls" ./self/check regs "$run" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    else
        ./jp10-seed regs "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
        ./self/check regs "$run" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    fi
    if [ "$cs" -eq "$js" ] && cmp -s "$tmp/c.out" "$tmp/j.out" && cmp -s "$tmp/c.err" "$tmp/j.err"; then
        continue
    fi
    rfail=$((rfail + 1))
    echo "FAIL regs $path"
    if [ "$rshown" -lt 8 ]; then
        rshown=$((rshown + 1))
        echo "    C status $cs, JP10 status $js"
        diff -u "$tmp/c.out" "$tmp/j.out" | head -n 20
        diff -u "$tmp/c.err" "$tmp/j.err" | head -n 20
    fi
done < "$tmp/files"

echo "regs-fail $rfail"

if [ "$check_fail" -ne 0 ] || [ "$wfail" -ne 0 ] || [ "$rfail" -ne 0 ]; then
    echo "failed"
    exit 1
fi
echo "ok"
exit 0

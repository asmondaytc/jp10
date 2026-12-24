#!/bin/sh
# self/ctest.sh - the JP10 checker against ./jp10 check, for one piece.
#
#   sh self/ctest.sh
#
# Every .j10 file under lib/, self/, tests/, apps/ and games/, except
# tests/out.  A program that uses a library living in apps/ or games/,
# or the header test's mylib, is copied into a temp directory with those
# libraries beside it, so both checkers find the same files.  A sibling
# NAME.syscalls of the original program is the declarations file for
# both.  An accepted file (./jp10 check exits 0) must match on stdout,
# stderr and status.  where and public are compared the same way, on
# every one of those files.  where is run for a sample of names from
# the file: one declaration, one function, one regs or stack name, and
# one more, up to four.  A file with none still runs where once.
# regs is compared the same way, with no line number.  A sibling
# NAME.syscalls file is JP10_SYSCALLS for both.
# A padding warning is part of this piece.  A file ./jp10 check rejects
# must match when its first error is one this piece owns.  Anything else
# it rejects is counted as later.  A pointer stepped by the wrong number
# of bytes warns, and that warning is part of this piece.

cd "$(dirname "$0")/.." || exit 2

# What a run writes goes in self/scratch, unless TMPDIR names another folder.
mkdir -p self/scratch
export TMPDIR="${TMPDIR:-self/scratch}"

# self/test.sh has built it, and sets JP10_BUILT.
if [ -z "${JP10_BUILT:-}" ]; then
    echo "building the JP10 checker"
    make -s self/where.j10 || exit 2
    # JP10_BUILD_CHECK=1 builds with jp10 build --check. The ordinary run does not.
    if [ -n "${JP10_BUILD_CHECK:-}" ]; then
        echo "jp10 build --check"
        ./jp10 build --check self/check.j10 || exit 2
    else
        ./jp10 build self/check.j10 || exit 2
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

: > "$tmp/fail"
: > "$tmp/later-accept"
: > "$tmp/later-differ"
: > "$tmp/padding"
: > "$tmp/later-warn"

# The first error line of a check.  Empty when the file only warns.
first_error() {
    grep -m 1 ': error:' "$1" || true
}

# True when the file only warns, and a warning belongs to a later piece.
# Overlap, struct padding, a pointer stepped by the wrong number of
# bytes, and a uses or changes name the function never touches are this
# piece.  So are the register walk's warnings: a register listed in
# changes and never written, one that preserve and restore put back, and
# a line that can never run.  Any other warning is later.
later_warnings() {
    awk '
        /: error:/ { bad = 1 }
        /: warning:/ && index($0, "is in both the uses and the changes") > 0 { next }
        /: warning:/ && index($0, "not a multiple of its alignment") > 0 { next }
        /: warning:/ && index($0, "bytes, but it points to") > 0 { next }
        /: warning:/ && index($0, "never reads it") > 0 { next }
        /: warning:/ && index($0, "never changes it") > 0 {
            getline nxt
            if (index(nxt, "or move it to uses") > 0) next
            if (index(nxt, "Remove it from the list") > 0) next
            ok = 1
            next
        }
        /: warning:/ && index($0, "puts it back") > 0 { next }
        /: warning:/ && index($0, "can never run") > 0 { next }
        /: warning:/ { ok = 1 }
        END { exit (bad || !ok) ? 1 : 0 }
    ' "$1"
}

# A message this piece must already get right.  Shared stems, which later
# pieces also print, are not in this list.
owns() {
    printf '%s\n' "$1" | grep -q -F \
        -e 'is already declared, in ' \
        -e 'is the name of a system call' \
        -e 'does not fit in a register' \
        -e 'never returns, so it has no uses or changes' \
        -e 'of start must be' \
        -e 'rsp cannot hold an argument' \
        -e 'rsp cannot hold a result' \
        -e 'are both in' \
        -e 'is already the name of argument' \
        -e 'is the result register' \
        -e 'rsp cannot be in changes' \
        -e 'is a constant, so it cannot be in' \
        -e 'is a text string, so it cannot be in' \
        -e 'is in both the uses and the changes' \
        -e 'cannot be a callback' \
        -e 'passed whole, which JP10' \
        -e 'is an array, which C never passes' \
        -e 'which C would pass on the stack' \
        -e 'where C puts it' \
        -e 'must return its result in' \
        -e 'cannot change' \
        -e 'a library has no start' \
        -e 'the program has no functions section' \
        -e 'the program has no code section' \
        -e 'already has a body' \
        -e 'is a public function of the' \
        -e 'is a C function, so it has no body' \
        -e 'main is the name C gives' \
        -e 'start is not declared' \
        -e 'start has no body' \
        -e 'has no body' \
        -e 'callback is a type only' \
        -e "is C's own struct" \
        -e 'an array needs a length' \
        -e 'rsp cannot be named in regs' \
        -e 'holds decimals, but' \
        -e 'lives in an xmm register' \
        -e 'numbers and pointers on its stack' \
        -e 'this sum does not fit in 64 bits' \
        -e 'this sum divides by 0' \
        -e 'is not a constant, so it cannot be in a sum' \
        -e 'holds itself' \
        -e 'is worked out from itself' \
        -e 'too small for any type' \
        -e 'must be a constant, but' \
        -e 'is not a struct' \
        -e 'has no fields JP10 knows' \
        -e 'already has a field named' \
        -e 'more than 1 GiB' \
        -e 'so it has one starting value, not braces' \
        -e 'so its starting values go in braces' \
        -e 'an array of structs, which cannot have starting' \
        -e 'in data can only start as zeros' \
        -e 'items but' \
        -e 'holds numbers, so a string cannot' \
        -e 'must be a string or a name from text' \
        -e 'a pointer in data starts as 0' \
        -e 'must be a decimal, such as' \
        -e 'whole number goes here' \
        -e 'is a decimal constant, and a whole number' \
        -e 'does not fit in an item of' \
        -e 'is not a text string, so it has no .len' \
        -e 'start is a function, not a value' \
        -e 'is a callback, not a value' \
        -e 'is a function, not a value' \
        -e 'only a constant can follow a minus sign' \
        -e 'is a string, and instructions work on numbers' \
        -e 'is a type, not a value' \
        -e 'is a register, so it needs a name' \
        -e 'a constant has no fields' \
        -e 'a constant has no items' \
        -e 'which has no fields' \
        -e 'so it has no fields' \
        -e 'so it has no items' \
        -e 'has no field named' \
        -e 'is outside' \
        -e 'is too far for any address' \
        -e 'an index must be a whole number' \
        -e 'this place has two variable indexes' \
        -e 'are too far for one address' \
        -e 'a constant needs no as' \
        -e 'as cannot read' \
        -e 'as cannot drop reads' \
        -e 'bytes, and' \
        -e 'lea only works on addresses' \
        -e 'lea cannot add bytes' \
        -e 'lea needs its size' \
        -e 'only one constant can go with it' \
        -e 'too far to add to an index' \
        -e 'so it has no fields or items' \
        -e 'is a variable, so it cannot be in a sum' \
        -e 'more than two scratch registers' \
        -e 'so the answer would always be the same' \
        -e 'this line needs r11 as its scratch register, but' \
        -e 'lea needs a place, not a constant' \
        -e 'so it has no address' \
        -e 'the address goes into a pointer' \
        -e 'holds reads pointers, so its address' \
        -e 'nothing may change' \
        -e 'this address is' \
        -e 'does not work on pointers' \
        -e 'a pointer can only be compared with 0' \
        -e 'the second operand of' \
        -e 'is a pointer, and' \
        -e 'is refused for now' \
        -e 'a pointer takes only the constant 0' \
        -e 'has two constants' \
        -e 'the count must be 0 to' \
        -e 'shr is for unsigned' \
        -e 'sar is for signed' \
        -e 'fit needs a variable to check, not a constant' \
        -e 'always fits in' \
        -e 'cannot be divided' \
        -e 'idiv is for signed' \
        -e 'div is for unsigned' \
        -e 'dividing by 0' \
        -e 'is a register the division uses' \
        -e 'which the division destroys' \
        -e 'the quotient and the remainder both go into' \
        -e 'this line needs two scratch registers' \
        -e 'via rsp is not allowed' \
        -e 'via r11 is not needed' \
        -e 'the count goes through' \
        -e 'is not allowed here' \
        -e 'is a register this line reads' \
        -e 'is the register of' \
        -e 'a register the address of' \
        -e 'cannot be shifted by a count' \
        -e 'which holds decimals' \
        -e 'which holds whole numbers' \
        -e 'works on whole numbers, and' \
        -e 'is a decimal, and' \
        -e 'Bits in an xmm register' \
        -e 'Bits go into an xmm register' \
        -e 'Change the size with' \
        -e 'fit needs a variable, not a constant' \
        -e 'fit turns a decimal into a whole number' \
        -e 'fit from a decimal into a u64' \
        -e 'turns a whole number into a decimal' \
        -e 'from a u64 is not supported' \
        -e 'makes an f' \
        -e 'changes an f' \
        -e 'works on an f' \
        -e 'this line needs no scratch register for decimals' \
        -e 'via xmm15 is not needed' \
        -e 'the scratch register this line uses for decimals' \
        -e 'which cannot be used whole' \
        -e 'this test compares two constants' \
        -e 'one is a decimal and the other is not' \
        -e 'a test compares numbers and pointers' \
        -e 'this test needs two scratch registers' \
        -e 'so the test would always give the same answer' \
        -e 'this if uses xmm15' \
        -e 'this if needs' \
        -e 'takes no arguments' \
        -e 'takes a callback, but' \
        -e 'is not declared as a callback' \
        -e 'only a number or a constant can follow a minus sign' \
        -e 'but a string was given' \
        -e 'is not a reads pointer, but a string was given' \
        -e 'reached through a scratch register' \
        -e 'so it is passed as' \
        -e 'which cannot be passed whole' \
        -e 'but a number was given' \
        -e 'is a pointer (' \
        -e 'is a number (' \
        -e 'is a whole number, and argument' \
        -e 'is a decimal, and argument' \
        -e 'is a reads pointer, and argument' \
        -e 'never returns, so it has no result' \
        -e 'has no result to ' \
        -e 'must go into a variable, not a constant' \
        -e 'which cannot hold a result' \
        -e 'which points to reads pointers, and' \
        -e 'keeping this result needs two scratch registers' \
        -e 'where the result comes back' \
        -e 'start cannot be called' \
        -e 'can only be left out when' \
        -e 'bytes long, which does not fit' \
        -e 'cannot return' \
        -e 'so return takes no value' \
        -e 'so return needs a value' \
        -e 'takes at least' \
        -e 'fit must be followed by je or jne' \
        -e 'names no registers' \
        -e 'must be inside a loop' \
        -e 'there is no loop named' \
        -e 'there is already a loop named' \
        -e 'already the name of a variable' \
        -e 'rsp cannot be in reads' \
        -e 'is listed twice' \
        -e 'has two names, ' \
        -e 'has no name in this function' \
        -e 'needs r11 to carry one value' \
        -e 'the arguments C takes on the stack' \
        -e 'C passes a decimal after' \
        -e 'width takes' \
        -e 'print needs something to print' \
        -e 'print needs the print library' \
        -e 'shows only *u8' \
        -e 'which print cannot show' \
        -e 'hex takes a number' \
        -e 'cannot be returned whole' \
        -e 'returning this place needs two scratch registers' \
        -e 'does not fit in the result' \
        -e 'is a whole number, and the result' \
        -e 'is a decimal, and the result' \
        -e 'is also a public name of the ' \
        -e 'is a public name of both the ' \
        -e 'which is private' \
        -e 'which may call it' \
        -e 'which is not in its uses or changes' \
        -e 'which is not in its changes' \
        -e 'which uses ' \
        -e 'which changes '
}

# Shared with later pieces.  JP10 accepting one of these is not a failure.
shared() {
    printf '%s\n' "$1" | grep -q -F \
        -e 'keeps for itself' \
        -e 'is not a type' \
        -e 'already declared, on line'
}

stem_of() {
    printf '%s\n' "$1" | sed 's/^[^:]*:[0-9]*: error: //; s/[0-9][0-9]*/#/g'
}

strict=0
match=0
fail=0
later_a=0
later_d=0
pad=0
later_w=0
n=0

while IFS= read -r path; do
    n=$((n + 1))
    base=${path%.j10}
    run=$(stage_of "$path")
    if [ -f "$base.syscalls" ]; then
        JP10_SYSCALLS="$base.syscalls" ./jp10 check "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
        JP10_SYSCALLS="$base.syscalls" ./self/check check "$run" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    else
        ./jp10 check "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
        ./self/check check "$run" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    fi

    if [ "$cs" -eq 0 ]; then
        if later_warnings "$tmp/c.err"; then
            later_w=$((later_w + 1))
            stem_of "$(grep -m 1 ': warning:' "$tmp/c.err" || true)" >> "$tmp/later-warn"
            continue
        fi
        strict=$((strict + 1))
        if [ "$js" -eq 0 ] && cmp -s "$tmp/c.out" "$tmp/j.out" && cmp -s "$tmp/c.err" "$tmp/j.err"; then
            match=$((match + 1))
            continue
        fi
        fail=$((fail + 1))
        echo "FAIL $path" | tee -a "$tmp/fail"
        echo "    C status $cs, JP10 status $js" | tee -a "$tmp/fail"
        if [ "$js" -ne 0 ]; then
            echo "    JP10 rejects a file ./jp10 check accepts" | tee -a "$tmp/fail"
        fi
        diff -u "$tmp/c.err" "$tmp/j.err" | head -n 20 | tee -a "$tmp/fail"
        continue
    fi

    line=$(first_error "$tmp/c.err")
    if [ "$js" -eq 0 ]; then
        if owns "$line" && ! shared "$line"; then
            fail=$((fail + 1))
            echo "FAIL $path" | tee -a "$tmp/fail"
            echo "    C status $cs, JP10 status 0" | tee -a "$tmp/fail"
            echo "    this piece owns: $line" | tee -a "$tmp/fail"
        else
            later_a=$((later_a + 1))
            stem_of "$line" >> "$tmp/later-accept"
        fi
        continue
    fi

    if cmp -s "$tmp/c.err" "$tmp/j.err" && cmp -s "$tmp/c.out" "$tmp/j.out" && [ "$cs" -eq "$js" ]; then
        match=$((match + 1))
        continue
    fi
    if owns "$line"; then
        fail=$((fail + 1))
        jline=$(first_error "$tmp/j.err")
        echo "FAIL $path" | tee -a "$tmp/fail"
        echo "    C status $cs, JP10 status $js" | tee -a "$tmp/fail"
        echo "    C: $line" | tee -a "$tmp/fail"
        echo "    JP10: $jline" | tee -a "$tmp/fail"
    else
        later_d=$((later_d + 1))
        stem_of "$line" >> "$tmp/later-differ"
    fi
done < "$tmp/files"

echo "files $n"
echo "strict $strict"
echo "match $match"
echo "fail $fail"
echo "later-accept $later_a"
echo "later-differ $later_d"
echo "padding-only $pad"
echo "later-warn $later_w"

if [ "$later_a" -ne 0 ]; then
    echo "later, JP10 accepts:"
    sort "$tmp/later-accept" | uniq -c | sort -nr | head -n 40
fi
if [ "$later_w" -ne 0 ]; then
    echo "later, accepted file warns:"
    sort "$tmp/later-warn" | uniq -c | sort -nr | head -n 20
fi
if [ "$later_d" -ne 0 ]; then
    echo "later, both reject:"
    sort "$tmp/later-differ" | uniq -c | sort -nr | head -n 40
fi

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

# where and public print these themselves.  The loader also says a file
# "is a program, not a library", so the public line is known by its hint.
# Any other error from ./jp10 is the loader or the register walk, still later.
owns_cmd() {
    printf '%s\n' "$1" | grep -q -F \
        -e 'is a library, not a program' \
        -e 'is not a line number' \
        -e 'jp10 public lists what a library makes public'
}

note_where() {
    if [ "$cs" -ne 0 ] && [ "$cs" -ne 2 ]; then
        line=$(first_error "$tmp/c.err")
        if ! owns_cmd "$line"; then
            wlater=$((wlater + 1))
            stem_of "$line" >> "$tmp/where-later"
            return
        fi
    fi
    wfail=$((wfail + 1))
    echo "FAIL $1" | tee -a "$tmp/fail"
    if [ "$wshown" -lt 8 ]; then
        wshown=$((wshown + 1))
        echo "    C status $cs, JP10 status $js" | tee -a "$tmp/fail"
        diff -u "$tmp/c.out" "$tmp/j.out" | head -n 20 | tee -a "$tmp/fail"
        diff -u "$tmp/c.err" "$tmp/j.err" | head -n 20 | tee -a "$tmp/fail"
    fi
}

wfail=0
wlater=0
wshown=0
: > "$tmp/where-later"
echo "where and public"
while IFS= read -r path; do
    base=${path%.j10}
    run=$(stage_of "$path")
    sample_where "$path" > "$tmp/sample"
    while IFS= read -r spec; do
        line=${spec%% *}
        name=${spec#* }
        if [ -f "$base.syscalls" ]; then
            JP10_SYSCALLS="$base.syscalls" ./jp10 where "$run" "$line" "$name" > "$tmp/c.out" 2> "$tmp/c.err"
            cs=$?
            JP10_SYSCALLS="$base.syscalls" ./self/check where "$run" "$line" "$name" > "$tmp/j.out" 2> "$tmp/j.err"
            js=$?
        else
            ./jp10 where "$run" "$line" "$name" > "$tmp/c.out" 2> "$tmp/c.err"
            cs=$?
            ./self/check where "$run" "$line" "$name" > "$tmp/j.out" 2> "$tmp/j.err"
            js=$?
        fi
        if [ "$cs" != "$js" ] || ! cmp -s "$tmp/c.out" "$tmp/j.out" || ! cmp -s "$tmp/c.err" "$tmp/j.err"; then
            note_where "where $path $line $name"
        fi
    done < "$tmp/sample"
    if [ -f "$base.syscalls" ]; then
        JP10_SYSCALLS="$base.syscalls" ./jp10 public "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
        JP10_SYSCALLS="$base.syscalls" ./self/check public "$run" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    else
        ./jp10 public "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
        ./self/check public "$run" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    fi
    if [ "$cs" != "$js" ] || ! cmp -s "$tmp/c.out" "$tmp/j.out" || ! cmp -s "$tmp/c.err" "$tmp/j.err"; then
        note_where "public $path"
    fi
done < "$tmp/files"

echo "where-public-fail $wfail"
echo "where-public-later $wlater"
if [ "$wlater" -ne 0 ]; then
    echo "later, where or public:"
    sort "$tmp/where-later" | uniq -c | sort -nr | head -n 20
fi

# regs prints the register report.  A run ./jp10 regs finishes is a
# failure when it differs.  A run ./jp10 regs rejects is a failure when
# this piece owns the first error, and later otherwise.  The loader and
# the stack-size error stay later.
rfail=0
rlater=0
rshown=0
: > "$tmp/regs-later"
echo "regs"
while IFS= read -r path; do
    base=${path%.j10}
    run=$(stage_of "$path")
    if [ -f "$base.syscalls" ]; then
        JP10_SYSCALLS="$base.syscalls" ./jp10 regs "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
        JP10_SYSCALLS="$base.syscalls" ./self/check regs "$run" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    else
        ./jp10 regs "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
        ./self/check regs "$run" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    fi
    if [ "$cs" -eq "$js" ] && cmp -s "$tmp/c.out" "$tmp/j.out" && cmp -s "$tmp/c.err" "$tmp/j.err"; then
        continue
    fi
    line=$(first_error "$tmp/c.err")
    if [ "$cs" -eq 0 ] || owns "$line"; then
        rfail=$((rfail + 1))
        echo "FAIL regs $path" | tee -a "$tmp/fail"
        if [ "$rshown" -lt 8 ]; then
            rshown=$((rshown + 1))
            echo "    C status $cs, JP10 status $js" | tee -a "$tmp/fail"
            diff -u "$tmp/c.out" "$tmp/j.out" | head -n 20 | tee -a "$tmp/fail"
            diff -u "$tmp/c.err" "$tmp/j.err" | head -n 20 | tee -a "$tmp/fail"
        fi
    else
        rlater=$((rlater + 1))
        stem_of "$line" >> "$tmp/regs-later"
    fi
done < "$tmp/files"

echo "regs-fail $rfail"
echo "regs-later $rlater"
if [ "$rlater" -ne 0 ]; then
    echo "later, regs:"
    sort "$tmp/regs-later" | uniq -c | sort -nr | head -n 20
fi

if [ "$check_fail" -ne 0 ] || [ "$wfail" -ne 0 ] || [ "$rfail" -ne 0 ]; then
    echo "failed"
    exit 1
fi
echo "ok"
exit 0

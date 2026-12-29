#!/bin/sh
# self/ttest.sh - trap, against ./jp10-seed and the paper on it.
#
#   sh self/ttest.sh [TRANSLATOR]
#
# Every program of the project is given to both with a trap for each call exit(...),
# as it is, with --check and in the test build.  How a program ends with a trap, and
# the messages, are written down here, from docs/papers/trap.md, and held against
# ./jp10-seed too.  self/atest.sh has self/asm/forms.j10 and self/asm/cforms.j10, the .s,
# the program and the line map.
#
# JP10_PART="K N" takes every Nth of the project's files from the Kth, and part 0
# has the rest.  DTEST_FIRST=1 stops at the first failure.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch"
root=$PWD
tr=$PWD/${1:-self/check}
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
unset JP10_TEST_BUILD
part=${JP10_PART:-0 1}

t=$(mktemp -d "$TMPDIR/tr.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
n=0
failed=0
. self/skip.sh
accepted=0
traps=0
# is NAME WANT GOT
is() {
    n=$((n + 1))
    [ "$2" != "$3" ] || return 0
    failed=$((failed + 1))
    printf 'FAIL %s\n    wanted: %s\n    got:    %s\n' "$1" "$2" "$3"
    [ -z "${DTEST_FIRST:-}" ] || exit 1
}

# ---- The programs of the project, with traps

# trapped FILE: j/FILE has trap where FILE has call exit(...)
trapped() {
    mkdir -p "$t/j/$(dirname "$1")"
    sed 's/call exit[(][^()"]*[)]/trap/g' "$1" > "$t/j/$1"
}
# agree FILE HOW JUNK: the listing of both, and what they say
agree() {
    ln=
    [ -f "$root/${1%.j10}.syscalls" ] && ln=$root/${1%.j10}.syscalls
    (cd "$t/j" && JP10_SYSCALLS=$ln JP10_TEST_BUILD=$3 "$root/jp10-seed" $2 "$1") > "$t/c.out" 2> "$t/c.err"
    cs=$?
    (cd "$t/j" && JP10_SYSCALLS=$ln JP10_TEST_BUILD=$3 "$tr" $2 "$1") > "$t/j.out" 2> "$t/j.err"
    js=$?
    n=$((n + 1))
    if [ "$cs" -ne "$js" ] || ! cmp -s "$t/c.out" "$t/j.out" || ! cmp -s "$t/c.err" "$t/j.err"; then
        failed=$((failed + 1))
        echo "FAIL $1, $2, junk $3: status $js, and ./jp10-seed's is $cs"
        diff "$t/c.err" "$t/j.err" | head -n 4
        diff "$t/c.out" "$t/j.out" | head -n 6
        [ -z "${DTEST_FIRST:-}" ] || exit 1
    elif [ "$cs" -eq 0 ]; then
        accepted=$((accepted + 1))
        traps=$((traps + $(grep -c '^ *ud2 *$' "$t/j.out")))
        return 0
    fi
    return 1
}

find tests apps games self docs/examples -path tests/out -prune -o -path self/scratch -prune \
    -o -name '*.j10' -print | LC_ALL=C sort > "$t/all"
while IFS= read -r f; do trapped "$f"; done < "$t/all"
xargs grep -l 'call exit(' < "$t/all" \
    | awk -v part="$part" 'BEGIN { split(part, p, " ") } (NR - 1) % p[2] == p[1]' > "$t/files"
while IFS= read -r f; do
    agree "$f" asm 0 || continue
    # self/check.j10 in the test build takes ./jp10-seed minutes to list.
    if [ "$f" = self/check.j10 ]; then agree "$f" "asm --check" 0; else agree "$f" "asm --check" 1; fi
done < "$t/files"

if [ "${part% *}" != 0 ]; then
    echo "traps-checked $n"
    echo "traps-accepted $accepted"
    echo "traps-written $traps"
    echo "skipped $skipped"
echo "traps-failed $failed"
    [ "$failed" -eq 0 ]
    exit
fi

# One ud2 for each trap, and for the ud2 of the asm block.
is "each trap is one ud2" "$(sed 's/ #.*//; /^#/d' self/asm/forms.j10 | grep -ow 'trap\|ud2' | wc -l)" \
    "$("$tr" asm self/asm/forms.j10 | sed '/^ *[0-9]/d' | grep -c '^ *ud2 *$')"

# ---- What it is in the .s: the example of the paper

mkdir "$t/bin"
cat > "$t/bin/as" << 'END'
#!/bin/sh
for a in "$@"; do
    case $a in
        *.s) cp "$a" "$AS_SAVE" ;;
    esac
done
exec /usr/bin/as "$@"
END
chmod +x "$t/bin/as"
cat > "$t/small.j10" << 'END'
program small

functions
    small(rdi n: i64)
        returns rax i32
        changes r11
    start(r14 argc: i64)

code
function small {
    regs rax s : i32

    fit n, s
    je { trap }
    return s
}

function start {
    regs rbx x : i32

    if argc = 1 { mov small(5), x } else { mov small(4294967301), x }
    call exit(x)
}
END
got=$(AS_SAVE=$t/small.s PATH="$t/bin:$PATH" "$tr" build "$t/small.j10" 2>&1; echo $?)
is "the paper's example builds" 0 "$got"
is "it is as in the paper" '	.cfi_startproc
	movslq	%edi, %r11
	cmpq	%r11, %rdi
	jne	.Lsmall_fit1
	movl	%r11d, %eax
.Lsmall_fit1:
	je	.Lsmall_skip1
	ud2
.Lsmall_skip1:
.Lsmall_exit:
	ret
	.cfi_endproc' "$(sed -n '/^small:$/,/cfi_endproc/p' "$t/small.s" | sed '1d; /\.loc/d; /^\.Ljp10_/d')"
ends() { "$@" > "$t/out" 2> "$t/err"; echo $?; }
is "with 5 it returns" 5 "$(ends sh -c '"$1"; exit $?' - "$t/small")"
is "with more than fits it traps" 132 "$(ends sh -c '"$1" 1; exit $?' - "$t/small")"
is "jp10 run gives its status" 132 "$(ends "$tr" run "$t/small.j10" 1)"
is "jp10 run gives the other" 5 "$(ends "$tr" run "$t/small.j10")"

# ---- Programs that trap, and do not

cp self/asm/forms.j10 self/asm/formlib.j10 self/asm/cforms.j10 self/asm/csignal.j10 "$t/"
for mode in plain check test both; do
    flag=
    junk=0
    case $mode in check | both) flag=--check ;; esac
    case $mode in test | both) junk=1 ;; esac
    for f in forms cforms; do
        got=$(JP10_TEST_BUILD=$junk "$tr" build $flag "$t/$f.j10" 2>&1 | sed '/^jp10: note: [0-9]* asm block/,$d' | grep -vE 'JP10_TEST_BUILD is set|^[0-9]+ notes?$')
        is "$f builds, $mode" "" "$got"
    done
    # In a function called, in a library, and none
    for args in ":3" "a:132" "a b:132"; do
        want=${args#*:}
        # shellcheck disable=SC2086
        got=$(ends sh -c '"$@"; exit $?' - "$t/forms" ${args%:*})
        is "forms ${args%:*}, $mode" "$want before" "$got $(cat "$t/out")"
        grep -q 'jp10\|:[0-9]*:' "$t/err" && is "it says nothing of its own" "" "$(cat "$t/err")"
    done
    # With C: an overflow that is tested by the program ends in its trap, not in
    # that of --check.  SIGILL ignored makes no difference.
    is "cforms, $mode" 132 "$(ends sh -c '"$1"; exit $?' - "$t/cforms")"
    is "cforms, SIGILL ignored, $mode" 132 "$(ends sh -c '"$1" a; exit $?' - "$t/cforms")"
    is "cforms, no trap, $mode" 3 "$(ends sh -c '"$1" a b; exit $?' - "$t/cforms")"
done

# ---- The line map, and the debugger's line

make -s tests/tools/hashagree || exit 2     # for tests/mapcheck.sh
got=$(sh tests/mapcheck.sh "$tr" "$t/mc" "$PWD/self/asm/forms.j10" "$PWD/self/asm/cforms.j10" 2>&1)
is "the line maps are right" "0 0" "$? $(printf '%s\n' "$got" | grep -c '^FAIL')"
"$tr" build "$t/small.j10"
if has objdump "trap: its line in the map has two bytes"; then
    is "a trap has a line of two bytes" 2 \
        "$(awk '$1 == "line" && $5 == 14 { print $2, $3 }' "$t/small.jplmap" | { read -r a b; objdump -d --start-address="0x$a" --stop-address="0x$b" "$t/small" | grep -c 'ud2\|j[a-z]* '; })"
fi
if has gdb "trap: gdb stops at its line"; then
    is "gdb stops at its line" "small.j10:14" \
        "$(cd "$t" && gdb -batch -nx -ex 'run 1' -ex 'info line *$pc' ./small 2>&1 | sed -n 's/^Line \([0-9]*\) of "\(.*\/\)*\([a-z.0-9]*\)".*/\3:\1/p')"
fi

# ---- Messages.  in_start LINE...: a program with these lines in start, from line 9.

in_start() {
    { printf 'program p\nfunctions\n    start()\n    f()\n        returns never\n\ncode\nfunction start {\n'
      printf '    %s\n' "$@"
      printf '}\nfunction f {\n    call exit(1)\n}\n'; } > "$t/p.j10"
}
# What check says of p.j10, and its status
says() {
    (cd "$t" && "$tr" check p.j10 2>&1; echo $?) > "$t/p.said"
    (cd "$t" && "$root/jp10-seed" check p.j10 2>&1; echo $?) | cmp -s - "$t/p.said" || echo "not as ./jp10-seed:"
    cat "$t/p.said"
}
own='    Put each statement on a line of its own.'
kept='    Keywords, instruction names, jumps and registers cannot be names.  Choose another name.'
in_start trap
is "trap alone is the end of start" 0 "$(says)"
in_start 'trap 1'
is "trap 1" "p.j10:9: error: expected the end of the line after trap, found the number 1
$own
1" "$(says)"
in_start 'trap()'
is "trap()" "p.j10:9: error: expected the end of the line after trap, found '('
$own
1" "$(says)"
in_start 'trap "no"'
is 'trap "no"' "p.j10:9: error: expected the end of the line after trap, found a string
$own
1" "$(says)"
in_start 'call trap()'
is "call trap()" "p.j10:9: error: trap is not a function
    Write it as: call exit(0)
1" "$(says)"
in_start 'regs rax x : i64' 'mov trap(), x' 'call exit(0)'
is "mov trap(), x" "p.j10:10: error: trap is not a function
    Write it as: call exit(0)
1" "$(says)"
in_start 'jo trap'
is "jo trap" "p.j10:9: error: expected {, loop, break or continue after jo, found 'trap'
    A jump goes past a block, as in: jo { ... }
1" "$(says)"
in_start ud2 'call exit(0)'
is "ud2" "p.j10:9: error: ud2 is not part of JP10
    Use trap, which is that instruction.
1" "$(says)"
in_start 'asm {' ud2 '}' trap
is "ud2 in an asm block" "jp10: note: 1 asm block: p.j10:9
    asm is deprecated and will be removed in a later release.  It is outside the compatibility promise: no upgrade or fix will come.
0" "$(says)"
in_start 'asm {' ud2 '}'
is "ud2 in an asm block does not end the path" "p.j10:12: error: start can reach its closing }
    start never returns: every path must end in trap, or in a call declared returns never, such as: call exit(0)
1" "$(says)"
in_start 'asm {' trap '}' trap
is "trap in an asm block is for as" 1 "$( (cd "$t" && "$tr" build p.j10 2>&1) | grep -c "no such instruction: .trap")"
in_start 'if 1 = 2 { trap }'
sed -i '9s/.*/    regs rax x : i64\n    mov 1, x\n    if x = 2 { trap }/' "$t/p.j10"
is "a trap on one path only" "p.j10:12: error: start can reach its closing }
    start never returns: every path must end in trap, or in a call declared returns never, such as: call exit(0)
1" "$(says)"
in_start trap
sed -i 's/^    call exit(1)$/    asm { }/; s/    asm { }/    call f/' "$t/p.j10"
sed -i '/^function f {$/,$d' "$t/p.j10"
printf 'function f {\n}\n' >> "$t/p.j10"
is "a function that returns never" "p.j10:12: error: f can reach its closing }
    f is declared returns never: every path must end in trap, or in a call declared returns never, such as: call exit(1)
1" "$(says)"
sed -i '$d' "$t/p.j10"
printf '    trap\n}\n' >> "$t/p.j10"
is "and that ends in trap" 0 "$(says)"
in_start trap 'call exit(0)'
is "a line after it" "p.j10:10: warning: this line can never run
    The lines before it always leave the block: a break, a continue, a return, an exit, a trap or a loop that never ends.
0" "$(says)"
in_start 'call exit(0)' trap
is "a trap that can never run is written" "p.j10:10: warning: this line can never run 1" \
    "$(says | head -n 1) $(cd "$t" && "$tr" asm p.j10 2> /dev/null | grep -c '^ *ud2 *$')"

# whole NAME WANT: the program on standard input
whole() { cat > "$t/p.j10"; is "$1" "$2" "$(says)"; }
for word in trap ud2; do
    printf 'program p\nconst %s = 1\nfunctions\n    start()\ncode\nfunction start {\n    call exit(0)\n}\n' $word \
        | whole "$word as a constant" "p.j10:2: error: $word is a word JP10 keeps for itself
$kept
1"
    printf 'program p\nfunctions\n    %s()\n    start()\ncode\nfunction %s {\n}\nfunction start {\n    call exit(0)\n}\n' $word $word \
        | whole "$word as a function" "p.j10:3: error: $word is a word JP10 keeps for itself
$kept
1"
    printf 'program p\nfunctions\n    start()\ncode\nfunction start {\n    regs rbx %s : i64\n    call exit(0)\n}\n' $word \
        | whole "$word as a register's name" "p.j10:6: error: $word is a word JP10 keeps for itself
$kept
1"
    printf 'program p\nfunctions\n    start()\ncode\nfunction start {\n    loop %s {\n        call exit(0)\n    }\n}\n' $word \
        | whole "$word as a loop" "p.j10:6: error: $word is a word JP10 keeps for itself
$kept
1"
done

# Nothing is concluded from it, and what is on its path is listed as before.
# same_as_exit NAME: the program on standard input gives the same message as with call exit(1) for the trap
same_as_exit() {
    cat > "$t/p.j10"
    got=$(says)
    sed 's/trap/call exit(1)/' "$t/p.j10" > "$t/q.j10"
    mv "$t/q.j10" "$t/p.j10"
    is "$1: refused" 1 "$(printf '%s\n' "$got" | tail -n 1)"
    is "$1" "$(cd "$t" && "$root/jp10-seed" check p.j10 2>&1; echo $?)" "$got"
}
same_as_exit "after n > 9 { trap } a mov does not fit" << 'END'
program p
functions
    start(r14 argc: i64)
code
function start {
    regs rbx s : i8
    if argc > 9 { trap }
    mov argc, s
    call exit(0)
}
END
same_as_exit "a fit needs its je" << 'END'
program p
functions
    start(r14 argc: i64)
code
function start {
    regs rbx s : i8
    if argc > 9 { trap }
    fit argc, s
    call exit(0)
}
END
same_as_exit "a variable read on its path only" << 'END'
program p
data v : i64 = 0
functions
    f(rdi n: i64)
        returns rax r: i64
    start()
code
function f {
    mov n, r
    if n > 9 {
        mov v, r
        trap
    }
}
function start {
    call exit(0)
}
END
same_as_exit "a variable written on its path only" << 'END'
program p
data v : i64 = 0
functions
    f(rdi n: i64)
        uses v
    start()
code
function f {
    if n > 9 {
        mov n, v
        trap
    }
}
function start {
    call exit(0)
}
END

# ---- The header

printf 'struct s { int trap; int ud2; };\nint f(int trap);\nint trap(int a);\n' > "$t/h.h"
printf 'Name: h\nDescription: h\nVersion: 1\nCflags: -I%s\n' "$t" > "$t/heads.pc"
if has pkg-config "trap: jp10 header, and names that are trap"; then
is "header: a field, an argument and a function" "               trap_: i32,
               ud2_: i32
    public c f(trap_: i32) returns i32
#   trap: a word JP10 keeps for itself (an instruction, keyword or section name)" \
    "$(PKG_CONFIG_PATH=$t "$tr" header heads h.h heads 2>&1 | grep -w 'trap\|trap_\|ud2_')"
fi

echo "traps-checked $n"
echo "traps-accepted $accepted"
echo "traps-written $traps"
echo "skipped $skipped"
echo "traps-failed $failed"
[ "$failed" -eq 0 ]

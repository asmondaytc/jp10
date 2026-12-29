#!/bin/sh
# self/etest.sh - else if, and the warning about a long one, against ./jp10-seed.
#
#   sh self/etest.sh [TRANSLATOR]
#
# else if is exactly else { if }.  Each program is given to ./jp10-seed with else { if } on
# the same lines, and to both with else if, and the .s, the program and the map have
# to be the same, in all four builds: main's programs in tests/elseif too, and with
# them the debug information as objdump reads it.  Random programs of chains come from
# self/elseif/chains.awk, which also says where the warning belongs.  The messages are
# written down here, from the paper on else if, and held against ./jp10-seed too.
# DTEST_FIRST=1 stops at the first failure.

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

t=$(mktemp -d "$TMPDIR/e.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
n=0
failed=0
. self/skip.sh
dumps=
! has objdump "else if: the lines of the debug information" || dumps=debug
warned=0
# is NAME WANT GOT
is() {
    n=$((n + 1))
    [ "$2" != "$3" ] || return 0
    failed=$((failed + 1))
    printf 'FAIL %s\n    wanted: %s\n    got:    %s\n' "$1" "$2" "$3"
    [ -z "${DTEST_FIRST:-}" ] || exit 1
}

mkdir "$t/bin" "$t/by" "$t/hand" "$t/c" "$t/one"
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

# ---- Both ways of writing it, in by/p.j10 and hand/p.j10; c is ./jp10-seed on by/p.j10

both_ways() {
    for mode in plain check test both; do
        flag=
        junk=0
        case $mode in check | both) flag=--check ;; esac
        case $mode in test | both) junk=1 ;; esac
        # In one folder, as its name is in the program
        cp "$t/by/p.j10" "$t/c/"
        for d in hand c by; do
            (cd "$t/one" && rm -f p p.s p.jplmap && cp "../$d/p.j10" . \
                && if [ $d != by ]; then
                    AS_SAVE=p.s PATH="$t/bin:$PATH" JP10_TEST_BUILD=$junk "$root/jp10-seed" build $flag p.j10
                else
                    AS_SAVE=p.s PATH="$t/bin:$PATH" JP10_TEST_BUILD=$junk "$tr" build $flag p.j10
                fi > whole 2>&1
                sed '/ branches here compare /,+1d' whole > said
                # The size of the source and its checksum are its own.
                grep -v '^file 1 ' p.jplmap > map
                : > debug
                [ -z "$dumps" ] || objdump --dwarf=decodedline p > debug 2>&1
                rm -f "../$d/p" && mv p p.s p.jplmap map whole said debug "../$d/")
        done
        for f in p.s p p.jplmap whole $dumps; do
            n=$((n + 1))
            cmp -s "$t/c/$f" "$t/by/$f" && [ -s "$t/by/p" ] && continue
            failed=$((failed + 1))
            echo "FAIL $1, $mode: $f, and ./jp10-seed's"
            [ "$f" = p ] || diff "$t/c/$f" "$t/by/$f" | head -n 6
            [ -z "${DTEST_FIRST:-}" ] || exit 1
        done
        [ "${2:-}" != alone ] || continue
        for f in p.s p map said; do
            n=$((n + 1))
            cmp -s "$t/hand/$f" "$t/by/$f" && [ -f "$t/by/p" ] && continue
            failed=$((failed + 1))
            echo "FAIL $1, $mode: $f"
            [ "$f" = p ] || diff "$t/hand/$f" "$t/by/$f" | head -n 6
            [ -z "${DTEST_FIRST:-}" ] || exit 1
        done
    done
}
for seed in $(seq 1 "${ETEST_SEEDS:-15}"); do
    awk -v seed="$seed" -v by="$t/by/p.j10" -v hand="$t/hand/p.j10" -f self/elseif/chains.awk > "$t/want"
    both_ways "seed $seed"
done
# The warning, for many more, and the same for the chain by hand
for seed in $(seq 1 "${ETEST_WARNED:-120}"); do
    awk -v seed="$seed" -v by="$t/by/p.j10" -v hand="$t/hand/p.j10" -f self/elseif/chains.awk > "$t/want"
    for d in by hand; do
        (cd "$t/$d" && "$tr" check p.j10 2>&1) | sed -n 's/^p.j10:\(.* branches here .*\)/\1/p' > "$t/got"
        is "the warnings of seed $seed, $d" "$(cat "$t/want")" "$(cat "$t/got")"
    done
    warned=$((warned + $(wc -l < "$t/want")))
done
# main's own: how every kind of block ends (steps), every branch (elseif), what gets no
# warning (quiet), and the example of the paper
for f in tests/elseif/*.j10; do
    cp "$f" "$t/by/p.j10"
    both_ways "$f" alone
done
is "some had the warning" yes "$([ "$warned" -ge $((${ETEST_WARNED:-120} / 4)) ] && echo yes)"

# ---- The example of the paper

cat > "$t/f.j10" << 'END'
program f

functions
    f(rdi n: i64)
        returns rax i64
    start(r14 argc: i64)

code
function f {
    regs rax r : i64

    mov 0, r
    if n = 1 {
        mov 10, r
    } else if n = 2 {
        if r = 0 { mov 20, r }
    } else if n = 3 {
        return 30
    } else {
        mov 40, r
    }
    return r
}

function start {
    regs rbx r : i64
         rcx s : i32

    mov f(argc), r
    fit r, s
    je { call exit(1) }
    call exit(s)
}
END
AS_SAVE=$t/f.s PATH="$t/bin:$PATH" "$tr" build "$t/f.j10"
is "it is as in the paper" '	cmpq	$1, %rdi
	jne	.Lf_if1_else
	movl	$10, %eax
	jmp	.Lf_if1_end
.Lf_if1_else:
	cmpq	$2, %rdi
	jne	.Lf_if2_else
	cmpq	$0, %rax
	jne	.Lf_if3_end
	movl	$20, %eax
.Lf_if3_end:
	jmp	.Lf_if2_end
.Lf_if2_else:
	cmpq	$3, %rdi
	jne	.Lf_if4_else
	movl	$30, %eax
	jmp	.Lf_exit
.Lf_if4_else:
	movl	$40, %eax
.Lf_if4_end:
.Lf_if2_end:
.Lf_if1_end:' "$(sed '/\.loc/d; /^\.Ljp10_/d' "$t/f.s" | sed -n '/cmpq	\$1, %rdi/,/^\.Lf_if1_end:/p')"
got=
for args in '' a 'a b' 'a b c'; do
    # shellcheck disable=SC2086
    "$t/f" $args
    got="$got $?"
done
is "every branch is taken" " 10 20 30 40" "$got"
if has gdb "else if: where gdb stops at one"; then
    is "gdb stops at an else if" "15 17" \
        "$(cd "$t" && gdb -batch -nx -ex 'break 15' -ex 'break 17' ./f 2>&1 | sed -n 's/.*line \([0-9]*\)\.$/\1/p' | tr '\n' ' ' | sed 's/ $//')"
fi

# ---- Messages.  in_f LINE...: a function f with these lines, from line 15.

in_f() {
    { cat << 'END'
program p
const FIVE = 5
struct P { x: i64, name: reads *u8 }
data v : i64 = 0
     cells : i64[8] = { 0, 0, 0, 0, 0, 0, 0, 0 }
buffers p : P
text help = "help"
functions
    f(rdi n: i64, rsi c: u8, rdx q: *u8, xmm0 x: f64)
        returns rax r: i64
        changes rcx, xmm1, v, p, cells
    start()
code
function f {
END
      printf '%s\n' "$@"
      cat << 'END'
}
function start {
    call exit(0)
}
END
    } > "$t/p.j10"
}
# What it says of p.j10, or that ./jp10-seed says something else
says() {
    (cd "$t" && "$root/jp10-seed" check p.j10 > c.said 2>&1; "$tr" check p.j10 > j.said 2>&1
     cmp -s c.said j.said && cat j.said || { echo "not what ./jp10-seed says:"; cat c.said j.said; })
}
in_f '    if n = 1 {' '        mov 1, r' '    } else loop {' '    }'
is "else loop" "p.j10:17: error: expected { or if after else, found 'loop'
    Write it as: } else { ... }, or: } else if a = 1 { ... }" "$(says)"
in_f '    if n = 1 {' '        mov 1, r' '    } else jg {' '    }'
is "else jg" "p.j10:17: error: expected { or if after else, found 'jg'
    Write it as: } else { ... }, or: } else if a = 1 { ... }" "$(says)"
in_f '    if n = 1 {' '        mov 1, r' '    } else' '    if n = 2 {' '    }'
is "the if on the next line" "p.j10:17: error: expected { or if after else, found the end of the line
    Write it as: } else { ... }, or: } else if a = 1 { ... }" "$(says)"
in_f '    cmp 1, n' '    je {' '        mov 1, r' '    } else return'
is "after a jump's block" "p.j10:18: error: expected { or if after else, found 'return'
    Write it as: } else { ... }, or: } else if a = 1 { ... }" "$(says)"
in_f '    if n = 1 {' '        mov 1, r' '    }' '    else if n = 2 {' '    }'
is "else if on a line of its own" "p.j10:18: error: else must follow the } of a jump block or an if
    Write it on the same line: } else {" "$(says)"
own='    Put each statement on a line of its own.'
in_f '    if n = 1 {' '    } else {' '    } else if n = 2 {' '    }'
is "else if after else" "p.j10:17: error: expected the end of the line after }, found 'else'
$own" "$(says)"
for word in elif elseif; do
    in_f '    if n = 1 {' "    } $word n = 2 {" '    }'
    is "$word" "p.j10:16: error: expected the end of the line after }, found '$word'
$own" "$(says)"
done
in_f '    if n = 1 {' '    } else if {' '    }'
is "no test" "p.j10:16: error: expected a value to compare, found '{'" "$(says | head -n 1)"
in_f '    if n = 1 {' '    } else if n = 2' '    }'
is "no {" "p.j10:16: error: expected { after the test, found the end of the line
    Write it as: if a = 1 || b = 2 { ... }" "$(says)"
in_f '    if n = 1 {' '    } else if n = 2 {'
is "a } too few" "p.j10:14: error: the { of function f on this line has no closing }" "$(says | head -n 1)"
in_f '    if n = 1 { mov 1, r } else if nope = 2 { mov 2, r }'
is "a mistake in a test" "p.j10:15: error: nope is not declared" "$(says | head -n 1)"

# value: r has no value without a last else.
cat > "$t/p.j10" << 'END'
program p
functions
    f(rdi n: i64)
        returns rax i64
    start()
code
function f {
    regs rcx r : i64
    if n = 1 {
        mov 1, r
    } else if n = 2 {
        mov 2, r
    }
    return r
}
function start {
    call exit(0)
}
END
sed 's/^        returns rax i64/&\n        changes rcx/' "$t/p.j10" > "$t/q.j10" && mv "$t/q.j10" "$t/p.j10"
got=$(says)
sed 's/} else if \(.*\) {$/} else { if \1 {/; s/^    }$/    } }/' "$t/p.j10" > "$t/q.j10" && mv "$t/q.j10" "$t/p.j10"
is "no value without a last else: refused" 1 "$(printf '%s\n' "$got" | grep -c ': error: ')"
is "no value without a last else" "$(cd "$t" && "$root/jp10-seed" check p.j10 2>&1)" "$got"

# ---- The warning.  chain LINE...: f with it, from line 15.

cat > "$t/head" << 'END'
program p
const FIVE = 5
struct P { x: i64, name: reads *u8 }
data v : i64 = 0
     cells : i64[8] = { 0, 0, 0, 0, 0, 0, 0, 0 }
buffers p : P
text help = "help"
functions
    f(rdi n: i64, rsi c: u8, rdx q: *u8, xmm0 x: f64)
        changes rax, xmm1, v, p, cells
    g()
    start(r14 argc: i64)
code
function f {
END
# chain COUNT TEST BLOCK [AT TEST BLOCK]: COUNT branches, where # is the number of
# each, and the one at AT is otherwise.
chain() {
    { cat "$t/head"
      echo '    regs rax r : i64'
      echo '         rdi m : i64'
      echo '         xmm1 y : f64'
      echo '    mov 0, r'
      echo '    mov 0.0, y'
      awk -v count="$1" -v test="$2" -v block="$3" -v at="${4:-0}" -v other="${5:-}" -v otherwise="${6:-}" 'BEGIN {
          for (i = 1; i <= count; i++) {
              a = i == at ? other : test
              b = i == at ? otherwise : block
              gsub(/#/, i, a); gsub(/#/, i, b)
              printf "%s if %s {\n", i == 1 ? "   " : "    } else", a
              if (b != "") { gsub(/;/, "\n        ", b); print "        " b }
          }
      }'
      echo "    ${TAIL:-\}}"
      cat << 'END'
    mov n, v
    mov n, p.x
    mov n, cells[0]
    add r, v
}
function g {
}
function start {
    call f(1, 2, 0, 0.5)
    call g()
    call exit(0)
}
END
    } > "$t/p.j10"
}
warns() { is "$1" "p.j10:20: warning: $2 branches here compare $3 with a constant, only to set $4
    A table in data does it in one line, as in: mov table[$3], $4" "$(says)"; }
quiet() { is "$1" "" "$(says)"; }
chain 5 'n = #' 'mov #, r';                                   warns "5" 5 n r
chain 12 'n = #' 'mov #, r';                                  warns "12, once" 12 n r
chain 4 'n = #' 'mov #, r';                                   quiet "4"
chain 5 "c = 'a' || c = #" 'mov #, r';                        warns "with ||" 5 c r
chain 5 '# = n' 'mov #, r';                                   warns "the constant on the left" 5 n r
chain 5 'n = FIVE + #' 'mov help.len, v';                     warns "sums, .len and a variable in data" 5 n v
chain 5 'n = #' 'mov #, p.x';                                 warns "a field" 5 n p.x
chain 5 'n = #' 'mov #, cells[2]';                            warns "an item" 5 n 'cells[2]'
chain 5 'n = #' 'mov #.5, y';                                 warns "a decimal" 5 n y
chain 5 'n = #' 'mov #, r' 3 'm = 3' 'mov 3, r'
is "it is the register, not its name (m has no value here, which is found later)" \
    "p.j10:20: warning: 5 branches here compare n with a constant, only to set r" "$(says | head -n 1)"
chain 5 'n as u64 = #' 'mov #, r';                            warns "as" 5 n r
TAIL='} else { call g() }' chain 5 'n = #' 'mov #, r';        warns "a last else that calls" 5 n r
for at in 3 6; do
    chain 6 'n = #' 'mov #, r' $at 'n < 3' 'mov 3, r';        quiet "< at $at"
    chain 6 'n = #' 'mov #, r' $at 'n = 3 && r = 0' 'mov 3, r'; quiet "&& at $at"
    chain 6 'n = #' 'mov #, r' $at 'n = 3 && n = 4' 'mov 3, r'; quiet "&& of one register at $at"
    chain 6 'n = #' 'mov #, r' $at 'c = 3' 'mov 3, r';        quiet "another register at $at"
    chain 6 'n = #' 'mov #, r' $at 'v = 3' 'mov 3, r';        quiet "memory at $at"
    chain 6 'n = #' 'mov #, r' $at 'n = 3' 'call g()';        quiet "a call at $at"
    chain 6 'n = #' 'mov #, r' $at 'n = 3' 'mov 3, v';        quiet "another place at $at"
    chain 6 'n = #' 'mov #, r' $at 'n = 3' 'mov 3, r;mov 3, v'; quiet "two at $at"
    chain 6 'n = #' 'mov #, r' $at 'n = 3' 'mov n, r';        quiet "a register at $at"
    chain 6 'n = #' 'mov #, r' $at 'n = 3' 'add 3, r';        quiet "it adds at $at"
    chain 6 'n = #' 'mov #, r' $at 'n = 3' 'return';          quiet "a return at $at"
    chain 6 'n = #' 'mov #, r' $at 'n = 3' '';                quiet "nothing at $at"
    chain 6 'n = #' 'mov #, cells[FIVE + 1]' $at 'n = 3' 'mov 3, cells[FIVE + 2]'; quiet "another item at $at"
    chain 6 'n = #' 'mov #, cells[2 + 1]' $at 'n = 3' 'mov 3, cells[2 + 2]'; quiet "another sum of numbers at $at"
done
chain 5 'v = #' 'mov #, r';                                   quiet "memory"
chain 5 'q = 0' 'mov #, r';                                   quiet "a pointer"
chain 5 'x = #.5' 'mov #, r';                                 quiet "a decimal compared"
chain 5 'n = #' 'mov #, cells[2 + 1]';                       warns "an item, by a sum, as other messages have it" 5 n 'cells[...]'
chain 5 'n = #' 'mov #, cells[FIVE + 1]';                    warns "an item, by a sum with a name" 5 n 'cells[FIVE + 1]'
# After a jump's block the chain begins at the first if.
chain 5 'n = #' 'mov #, r'
sed -i '20s/.*/    cmp 9, n\n    je { mov 1, r } else if n = 1 {/' "$t/p.j10"
is "after a jump's block" "p.j10:21: warning: 5 branches here compare n with a constant, only to set r" "$(says | head -n 1)"
# Places with a sum further in: before a pointer in memory, and beside an index
for row in 'p[2 + 1].q.a|p[2 + 2].q.a' 'p[2 + 1].q.v[1]|p[2 + 2].q.v[1]' 'pp[2 + 1].n[1]|pp[2 + 2].n[1]' \
    'p[1].r[2 + 1].a|p[1].r[2 + 2].a' 'p[n + 1].n[1]|p[n + 2].n[1]' \
    '!p[2 + 1].q.a|p[1 + 2].q.a' '!p[1].r[1].v[2 + 1]|p[1].r[1].v[1 + 2]' '!pp[2 + 1].n[1]|pp[1 + 2].n[1]'; do
    one=${row#!}
    awk -v a="${one%|*}" -v b="${one#*|}" 'BEGIN {
        print "program p\nstruct Q { v: i64[8], a: i64 }\n       P { q: *Q, r: *Q[8], n: i64[4] }"
        print "buffers p : P[8]\n        pp : *P[8]\nfunctions\n    start(r14 argc: i64)\ncode\nfunction start {"
        print "    regs rbx n : i64\n    mov argc, n"
        for (i = 1; i <= 6; i++) printf "%s n = %d {\n        mov %d, %s\n", i == 1 ? "    if" : "    } else if", i, i, i == 3 ? b : a
        print "    }\n    call exit(0)\n}" }' > "$t/p.j10"
    is "the places ${one%|*} and ${one#*|}" "$([ "$one" = "$row" ] && echo 0 || echo 1)" "$(says | grep -c ' 6 branches here compare n ')"
done
# In a branch of another: its own warning, before one of the whole.
chain 5 'n = #' 'mov #, r'
sed -i '20s/.*/    if v = 9 {\n    } else if v = 8 {\n    if n = 1 {/; s/^    mov n, v$/    }\n&/' "$t/p.j10"
is "in a branch of another" "p.j10:22: warning: 5 branches here compare n with a constant, only to set r" "$(says | head -n 1)"
is "and once" 1 "$(says | grep -c warning)"
# A mistake further on stops it first.
chain 5 'n = #' 'mov #, r' 5 'n = 5' 'mov 5, nope'
is "a mistake in the chain" "p.j10:29: error: nope is not declared" "$(says | head -n 1)"
# A function of a library that nothing reaches has no warnings.
chain 5 'n = #' 'mov #, r'
sed '/^function start/,$d; /^    start(/d; s/^program p/library plib/' "$t/p.j10" > "$t/plib.j10"
printf 'program p\nuse plib\nfunctions\n    start()\ncode\nfunction start {\n    call exit(0)\n}\n' > "$t/p.j10"
quiet "a library's function that nothing reaches"

# ---- Long ones, on 8 MB of stack

long() {   # KIND COUNT
    awk -v kind="$1" -v count="$2" 'BEGIN {
        print "program p\nfunctions\n    f(rdi n: i64)\n        returns rax r: i64\n    start()\ncode\nfunction f {\n    mov 0, r"
        for (i = 1; i <= count; i++) {
            if (kind == "by") printf "%s n = %d {\n    inc r\n", i == 1 ? "    if" : "    } else if", i
            else printf "%s n = %d {\n    inc r\n", i == 1 ? "    if" : "    } else { if", i
        }
        printf "    }"
        if (kind != "by") for (i = 2; i <= count; i++) printf " }"
        print "\n}\nfunction start {\n    call f(3)\n    call exit(0)\n}" }'
}
long by 1000 > "$t/by/p.j10"
long hand 1000 > "$t/hand/p.j10"
for how in check asm "asm --check"; do
    # shellcheck disable=SC2086
    (cd "$t/by" && ulimit -S -s 8192 && timeout 60 "$tr" $how p.j10 > out 2>&1; echo $? >> out)
    # shellcheck disable=SC2086
    (cd "$t/hand" && ulimit -S -s 8192 && timeout 60 "$tr" $how p.j10 > out 2>&1; echo $? >> out)
    # The listing shows the source: without it
    for d in by hand; do sed '/^ *[0-9][0-9]* .*[{}]/d' "$t/$d/out" > "$t/$d/cut"; done
    is "1,000 branches, $how" "$(cksum < "$t/hand/cut")" "$(cksum < "$t/by/cut")"
    is "1,000 branches are taken, $how" 0 "$(tail -n 1 "$t/by/out")"
done

chain 5 'n = #' 'mov #, r'
sed -i 's/} else if \(.*\) {$/} else { if \1 {/; s/^    }$/    } } } } }/' "$t/p.j10"
warns "by hand" 5 n r

echo "chains-checked $n"
echo "chains-warned $warned"
echo "skipped $skipped"
echo "chains-failed $failed"
[ "$failed" -eq 0 ]

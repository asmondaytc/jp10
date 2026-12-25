#!/bin/sh
# self/ktest.sh - ask, the statement for system calls, behind its switch.
#
#   sh self/ktest.sh [TRANSLATOR]
#
# JP10_ASK=1 turns it on in self/check and self/parse.  ./jp10 does not have it
# yet.  But ask NAME(...) is to write what call NAME(...) writes, so ./jp10 is given
# the same program with call: every system call there is, in every place an ask may
# stand, and the programs of the project, changed by self/asktest/toask.awk.  The
# messages are written down here, from docs/papers/ask.md.  When main has the C side
# the switch goes, and self/atest.sh and self/ctest.sh compare the two.
# DTEST_FIRST=1 stops at the first failure.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch"
root=$PWD
tr=$PWD/${1:-self/check}
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s self/where.j10 || exit 2
    ./jp10 build self/check.j10 || exit 2
fi
unset JP10_TEST_BUILD JP10_ASK JP10_CALLTEST JP10_ELSEIF JP10_TRAP

t=$(mktemp -d "$TMPDIR/k.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
n=0
failed=0
fail() {
    failed=$((failed + 1))
    [ -z "${DTEST_FIRST:-}" ] || { echo "FAIL $1"; exit 1; }
}
# is NAME WANT GOT
is() {
    n=$((n + 1))
    [ "$2" != "$3" ] || return 0
    printf 'FAIL %s\n    wanted: %s\n    got:    %s\n' "$1" "$2" "$3"
    fail "$1"
}
on() { JP10_ASK=1 JP10_CALLTEST=1 JP10_ELSEIF=1 "$@"; }

mkdir "$t/bin" "$t/a" "$t/b"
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

# ---- The same bytes: a/p.j10 with ask, b/p.j10 with call for ./jp10

modes='0: 0:--check 1: 1:--check'
# same NAME: the .s, the program, and what the program says
same() {
    for mode in $modes; do
        flag=${mode#*:}
        rm -f "$t/a.s" "$t/b.s" "$t/a/p" "$t/b/p"
        (cd "$t/a" && JP10_TEST_BUILD=${mode%%:*} AS_SAVE="$t/a.s" PATH="$t/bin:$PATH" on "$tr" build $flag p.j10) > "$t/a.out" 2>&1
        is "$1, $mode: builds" 0 "$?$(grep error "$t/a.out")"
        (cd "$t/b" && JP10_TEST_BUILD=${mode%%:*} AS_SAVE="$t/b.s" PATH="$t/bin:$PATH" "$root/jp10" build $flag p.j10) > "$t/b.out" 2>&1
        is "$1, $mode: ./jp10 builds" 0 "$?$(grep error "$t/b.out")"
        n=$((n + 1))
        cmp -s "$t/a.s" "$t/b.s" || { echo "FAIL $1, $mode: the .s"; diff "$t/a.s" "$t/b.s" | head -n 6; fail "$1"; }
    done
}

# Every system call, with numbers for its arguments, in every place
awk -v ASK=1 -f self/asktest/every.awk lib/syscalls.j10 > "$t/a/p.j10"
awk -v ASK=0 -f self/asktest/every.awk lib/syscalls.j10 > "$t/b/p.j10"
is "every system call but exit is in it" "$(($(grep -c '^syscall' lib/syscalls.j10) - 1))" "$(grep -o 'ask [a-z_0-9]*(' "$t/a/p.j10" | sort -u | wc -l)"
same "every system call"

# machine FILE: the instructions of a listing
machine() { grep '^ \{12\}' "$1"; }
for p in tests/hello apps/jpterm/jpterm apps/mdedit/mdedit games/lightwall/lightwall self/asm/calls; do
    rm -rf "$t/a"
    mkdir "$t/a"
    for file in "${p%/*}"/*.j10; do
        exit=0
        grep -q '^program' "$file" && ! grep -q '^use \(cstd\|cmath\|sdl2\|gtk3\)' "${p%/*}"/*.j10 && exit=1
        awk -v SYS=lib/syscalls.j10 -v EXIT=$exit -f self/asktest/toask.awk "$file" > "$t/a/${file##*/}"
    done
    (cd "$t/a" && on "$tr" asm "${p##*/}.j10") > "$t/a.out" 2> "$t/a.err"
    is "$p: status" 0 "$?$(grep error "$t/a.err")"
    ./jp10 asm "$p.j10" > "$t/b.out" 2> /dev/null
    is "$p" "$(machine "$t/b.out" | cksum)" "$(machine "$t/a.out" | cksum)"
done

# ---- Programs of a few lines

rm -rf "$t/a"
mkdir "$t/a"
cd "$t/a" || exit 2
cat > top << 'END'
program p
use print

data    total : i64 = 0
buffers buf : u8[64]

functions
    start()
    f(rdi n: i64)
        returns rax i64
    g()
        returns rax i64
    gone()
        returns never

code
function f { return n }
function g { return GIVES }
function gone { ENDS }
function start {
    regs rbx a : i64
         r12 b : i32
         rcx c : i64
    mov 1, a
END
# program GIVES ENDS LINES...
program() {
    gives=$1
    ends=$2
    shift 2
    sed "s/GIVES/$gives/; s/ENDS/$ends/" top
    for line in "$@"; do printf '    %s\n' "$line"; done
    printf '    call exit(0)\n}\n'
}
# refuses MESSAGE HINT LINES...: the message of the line that is refused
refuses() {
    message=$1
    hint=$2
    shift 2
    program 1 "call exit(1)" "$@" > p.j10
    on "$tr" check p.j10 > out 2> err
    is "$*: status" 1 $?
    is "$*" "p.j10:LINE: error: $message
    $hint" "$(sed '1s/^p\.j10:[0-9]*:/p.j10:LINE:/' err)"
}
known="$(sed -n 's/^syscall [0-9]* \([a-z_0-9]*\)(.*/\1/p' "$root/lib/syscalls.j10" | paste -sd, | sed 's/,/, /g')"

refuses "f is a function, not a system call" "Write: call f(...)" "ask f(1)"
refuses "print is a function, not a system call" "Write: call print(...)" 'ask print("a")'
refuses "eprint is a function, not a system call" "Write: call eprint(...)" 'mov ask eprint("a"), a'
refuses "nope is not a system call JP10 knows" "Check the spelling, or declare it in lib/syscalls.j10.  The system calls are: $known." "ask nope(1)"
refuses "expected a system call after ask, found the end of the line" "Write it as: ask write(1, text, length)" "ask"
refuses "expected a system call after ask, found the number 5" "Write it as: ask write(1, text, length)" "ask 5"
refuses "expected ( after write, found the end of the line" "Write it as: ask write(...), even with no arguments." "ask write"
refuses "expected a system call after ask, found '('" "Write it as: ask write(1, text, length), or for a function named ask: call ask(...)" "ask(1)"
refuses "ask stands in the place of call" "Write: ask write(...)" 'call ask write(1, "a")'
refuses "mov comes before ask" "Write: mov ask read(...), n" "ask mov read(0, buf, 1), a"
refuses "_ is only for the result of an ask" "Write: call f(...)" "mov f(1), _"
refuses "_ is only for the result of an ask" "Write: mov ask write(...), _" 'mov write(1, "a"), _'
refuses "_ is only for the result of an ask" "Write: call print(...)" 'mov print("a"), _'
refuses "a result that is dropped has no type" "Write: mov ask close(...), _" "mov ask close(3) as u32, _"
refuses "exit never returns, so it has no result to keep" "Write: ask exit(...)" "mov ask exit(0), a"
refuses "exit never returns, so it has no result to keep" "Write: ask exit(...)" "mov ask exit(0), _"
refuses "exit never returns, so it has no result to keep" "Write: ask exit(...)" "mov exit(0), a"
refuses "gone never returns, so it has no result to keep" "Write: call gone(...)" "mov gone(), a"
refuses "ask getpid(...) cannot be used inside a call" "Keep its result first: mov ask getpid(...), x" "call f(ask getpid())"
refuses "ask getpid(...) cannot be used inside a call" "Keep its result first: mov ask getpid(...), x" "ask close(ask getpid())"
refuses "only mov can keep the result of an ask" "Write: mov ask getpid(...), x, and then use x." "add ask getpid(), a"
refuses "only mov can keep the result of an ask" "Write: mov ask getpid(...), x, and then use x." "cmp 0, ask getpid()"
refuses "exit never returns, so it has no result to compare" "Write: ask exit(...)" "if ask exit(0) = 1 { inc a }"
one="a test can have a call on one side only, not"
wait="The first result would need a hidden place to wait.  Keep it: mov"
refuses "$one ask getpid(...) and ask getppid(...)" "$wait ask getpid(...), x" "if ask getpid() = ask getppid() { inc a }"
refuses "$one f(...) and ask getpid(...)" "$wait f(...), x" "if f(a) = ask getpid() { inc a }"
refuses "$one ask getpid(...) and f(...)" "$wait ask getpid(...), x" "if ask getpid() = f(a) { inc a }"
refuses "$one getpid(...) and f(...)" "$wait ask getpid(...), x" "if getpid() = f(a) { inc a }"
refuses "$one f(...) and g(...)" "$wait f(...), x" "if f(a) = g() { inc a }"
refuses "nope is not declared" "Check the spelling, or declare it in the functions section." "call nope(1)"

# ---- What it destroys, with _ too

refuses "c is in rcx, which getpid on line 26 destroys" "Put it in a register getpid keeps, such as rbx, or preserve it first." "mov 1, c" "mov ask getpid(), _" "mov c, a"

# passes NAME: p.j10 has nothing to say
passes() {
    on "$tr" check p.j10 > out 2> err
    is "$1" "0" "$?$(cat err)"
}
# runs NAME WANT: what it prints, and its status, in all four modes
runs() {
    for mode in $modes; do
        JP10_TEST_BUILD=${mode%%:*} on "$tr" build ${mode#*:} p.j10 > out 2> err
        is "$1, $mode: builds" "0" "$?$(grep error err)"
        is "$1, $mode" "$2" "$(timeout 10 ./p 2>&1; echo "status $?")"
    done
}

# In a test it is what a call in a test is (self/qtest.sh has those).
program 1 "call exit(1)" "if ask getpid() > 1 && a = 1 { inc a }" "if 0 > ask close(77) || f(a) = 5 { inc a }" \
    'if ask write(1, "yes ") != 4 {' "inc a" "} else if ask dup(99) as u32 = 3 {" "inc a" "}" \
    "call print(a)" > p.j10
cp p.j10 with_ask
runs "in a test" "yes 3status 0"
on "$tr" asm p.j10 > out
sed 's/ask //' with_ask > p.j10
on "$tr" asm p.j10 > out2
is "in a test, as a call" "$(grep '^ \{12\}' out2 | cksum)" "$(grep '^ \{12\}' out | cksum)"

# ---- ask and asks are no words of JP10's: names as before

cat > p.j10 << 'END'
program p
use print

data    asks : i64 = 3

functions
    start()
    ask(rdi n: i64)
        returns rax i64

code
function ask { return n }
function start {
    regs rbx ask_n : i64
    call ask(1)
    mov ask(4), ask_n
    add asks, ask_n
    if ask_n = 7 { call print("seven\n") }
    ask exit(0)
}
END
runs "a function ask, and a variable asks" "seven
status 0"

cat > p.j10 << 'END'
program p
use print

functions
    start()

code
function start {
    regs rbx ask : i32
         r12 b   : i64
    mov 5, ask
    mov ask as u32, b
    if ask = 5 { mov ask, ask }
    mov ask getpid(), ask
    if ask > 0 { call print("yes ", b, "\n") }
    ask exit(3)
}
END
runs "a register ask" "yes 5
status 3"

# ---- System calls have names of their own

{
    echo "program p"
    echo "use print"
    echo "use named"
    echo
    echo "functions"
    echo "    start()"
    for name in $(echo "$known" | tr -d ,); do printf '    %s()\n        returns rax i64\n' "$name"; done
    printf '\ncode\nfunction start {\n    regs rbx sum : i64\n         rax one : i64\n    mov 0, sum\n'
    for name in $(echo "$known" | tr -d ,); do printf '    mov %s(), one\n    add one, sum\n' "$name"; done
    printf '    call print(sum, "\\n")\n    call other()\n    if ask getpid() > 1 { call print("the kernel'"'"'s\\n") }\n    call exit()\n'
    printf '    ask exit(4)\n}\n'
    for name in $(echo "$known" | tr -d ,); do printf 'function %s { return 2 }\n' "$name"; done
} > p.j10
cat > named.j10 << 'END'
library named
use print

functions
    public other()
        changes rax, rcx, rdx, rsi, rdi, r8-r11
        asks    getppid
    getppid()
        returns rax i64
    exit()

code
function other {
    regs rax n : i64
         rbx pid : i32
    preserve rbx {
        mov getppid(), n
        call print("library ", n, "\n")
        call exit()
        mov ask getppid(), pid
        if pid > 1 { call print("a parent\n") }
    }
}
function getppid { return 9 }
function exit { return }
END
runs "a function for every name" "$((2 * $(echo "$known" | tr -d , | wc -w)))
library 9
a parent
the kernel's
status 4"

# An old call of close, before there is a function close and after
program 1 "ask exit(1)" "mov close(77), b" "call print(b)" "mov ask close(78), b" "call print(\" \", b)" > p.j10
runs "call close, the kernel's" "-9 -9status 0"
sed 's/^functions$/functions\n    close(rdi n: i64)\n        returns rax i32/; s/^code$/code\nfunction close { return 5 }/' p.j10 > q.j10
mv q.j10 p.j10
runs "call close, the function's" "5 -9status 0"

# ---- C

cat > c.j10 << 'END'
library c

functions
    public c close(fd: i32) returns i32
    public c putchar(ch: i32) returns i32
END
top_c='program p
use print
use c

functions
    start()
    exit()

code
function exit { return }
function start {
    regs rbx n : i32
'
sed '/exit()/d; /function exit/d' > no_exit << END
$top_c
END
c_program() {
    cat no_exit
    for line in "$@"; do printf '    %s\n' "$line"; done
    echo "}"
}
c_program "call putchar(65)" "mov close(77), n" "call print(n, \" \")" "mov ask close(77), n" "call print(n)" "call exit(0)" > p.j10
runs "C's close and the kernel's, and C's exit" "A-1 -9status 0"
c_program "call putchar(65)" "ask exit_group(5)" > p.j10
runs "exit_group writes nothing out" "status 5"
{
    printf '%s\n' "$top_c"
    printf '    call exit()\n    call print("on ")\n    call ended()\n}\n'
} | sed 's/^use c$/use c\nuse ends/' > p.j10
printf 'library ends\n\nfunctions\n    public ended()\n        returns never\n\ncode\nfunction ended { call exit(6) }\n' > ends.j10
runs "a function exit beside C's" "on status 6"
printf 'library ends\n\nfunctions\n    public ended()\n        returns never\n    public spare()\n        returns never\n\ncode\nfunction ended { call exit(6) }\nfunction spare { ask exit(7) }\n' > ends.j10
runs "ask exit in a library function that is not reached" "on status 6"
sed 's/call ended()/call spare()/' p.j10 > q.j10
mv q.j10 p.j10
lost="ask exit would lose what C has not written out yet
    This program uses C.  Write: call exit(...), which is C's exit and flushes C's output first."
on "$tr" check p.j10 2> err
is "ask exit in a library, reached from a program with C" "1 ends.j10:11: error: $lost" "$? $(cat err)"
printf 'program q\nuse ends\n\nfunctions\n    start()\n\ncode\nfunction start { call spare() }\n' > q.j10
on "$tr" build q.j10 2> err
is "and from one without" "0 7" "$?$(cat err) $(./q; echo $?)"
printf 'library both\nuse c\n\nfunctions\n    public ended()\n        returns never\n\ncode\nfunction ended { ask exit(6) }\n' > both.j10
on "$tr" check both.j10 2> err
is "ask exit in a library that uses C" "1 both.j10:9: error: $lost" "$? $(cat err)"
for line in "ask exit(0)" "mov ask exit(0), n" "mov ask exit(0), _" "if ask exit(0) = 1 { mov 1, n }"; do
    c_program "$line" "call exit(0)" > p.j10
    on "$tr" check p.j10 2> err
    is "with C: $line" "1 p.j10: error: $lost" "$? $(sed '1s/^p.j10:[0-9]*:/p.j10:/' err)"
done
c_program "mov exit(0), n" > p.j10
on "$tr" check p.j10 2> err
is "with C, call exit is the hint" "    Write: call exit(...)" "$(sed -n 2p err)"
printf 'library x\n\nfunctions\n    public c exit(status: i32)\n' > x.j10
on "$tr" check x.j10 2> err
is "a c line exit" "x.j10:4: error: exit is C's exit already
    Leave this line out, and write: call exit(...)" "$(cat err)"

# ---- asks

rm -f ./*
cat > top << 'END'
program p
use print
use near
use strings

functions
    start()
    f(rdi n: i32)
        returns rax i32
CONTRACT
    g()
        returns rax i32
        changes rcx, rdi, r11
        asks    close
    gone()
        returns never
    both()
        changes rax, rcx, rdi, r11
        asks    close, dup

code
function f {
BODY
    return 1
}
function g { return ask close(3) }
function gone {
    call g()
    call ask_dup()
    asm asks fork {
        nop
    }
    ask exit(1)
}
function both {
    call g()
    call ask_dup()
}
function start {
    call both()
    call f(3)
    ask close(3)
    ask exit(0)
}
END
cat > near.j10 << 'END'
library near

functions
    public ask_dup()
        returns rax i32
        changes rcx, rdi, r11
        asks    dup
    private_one()
        returns rax i32
        changes rcx, r11
        asks    getpid
    public outer()
        returns rax i32
        changes rcx, r11
        asks    getpid

code
function ask_dup { return ask dup(1) }
function private_one { return ask getpid() }
function outer { return private_one() }
END
all_regs="        changes rcx, rdx, rsi, rdi, r8-r11"
# lists ASKS BODY WANT: what the checker says about f, but for registers, with that
# list, or with none
lists() {
    contract=$all_regs
    [ -z "$1" ] || contract="$all_regs
        asks    $1"
    C=$contract B=$2 awk '$0 == "CONTRACT" { print ENVIRON["C"]; next } $0 == "BODY" { print ENVIRON["B"]; next } { print }' top > p.j10
    on "$tr" check p.j10 > out 2> err
    is "asks $1: $2" "$3" "$(awk '/is in the changes of/ { getline; next } { print }' err | sed 's/^p\.j10:[0-9]*:/p.j10:/')"
}
first="p.j10: error: f asks for close, which is not in its asks"
through="p.j10: error: f calls g, which asks for close, but close is not in the asks of f"
add="    Add a line to f: asks close"
# Complete
lists "" "ask close(n)" "$first
$add"
lists "dup" "ask close(n)" "$first
    Add close to the asks of f."
lists "" "mov ask close(n), _" "$first
$add"
lists "" "if n = 1 { return ask close(n) }" "$first
$add"
lists "" "if n = 1 { inc n } else { ask close(n) }" "$first
$add"
lists "" "loop { ask close(n) }" "$first
$add"
lists "" "if n = 1 && ask close(n) = 1 { inc n }" "$first
$add"
lists "" "if n = 1 { inc n } else if n > 2 || 1 = ask close(n) { inc n }" "$first
$add"
lists "" "if n < 0 {
    ask close(n)
    ask exit(1)
    }" "$first
$add"
lists "" "if n < 0 {
    ask close(n)
    call gone()
    }" "$first
$add"
lists "" "call g()" "$through
$add"
lists "dup" "if g() = 3 { inc n }" "$through
    Add close to the asks of f."
lists "close" "call both()" "p.j10: error: f calls both, which asks for dup, but dup is not in the asks of f
    Add dup to the asks of f."
lists "" "call ask_dup()" "p.j10: error: f calls ask_dup, which asks for dup, but dup is not in the asks of f
    Add a line to f: asks dup"
lists "" "call outer()" "p.j10: error: f calls outer, which asks for getpid, but getpid is not in the asks of f
    Add a line to f: asks getpid"
lists "" "asm asks close {
        nop
    }" "$first
$add"
lists "close" "call g()
    ask dup(3)" "p.j10: error: f asks for dup, which is not in its asks
    Add dup to the asks of f."
# Not needed
lists "" 'call print("a", n, "\n")' ""
lists "" 'call eprint("a")' ""
lists "" "if n = 9 { call gone() }" ""
lists "" "if n = 1 { ask exit(1) }" ""
lists "" "if n = 1 { ask exit_group(1) }" ""
lists "" "call close(n)" ""
lists "" "mov close(n), n" ""
lists "" "asm asks exit {
        nop
    }" ""
lists "getpid" "ask getpid()
    if n = 9 { call f(1) }" ""
# True
never() { printf 'p.j10: warning: %s is in the asks of f, but f never asks for it\n    Remove it from the list.  What JP10'"'"'s own libraries ask for is not listed.' "$1"; }
lists "close" "ask close(n)" ""
lists "close" "call close(n)" ""
lists "close" "call g()" ""
lists "close, dup" "call both()" ""
lists "dup, close" "if g() = 1 { call ask_dup() }" ""
lists "close" "asm asks close {
        nop
    }" ""
lists "close" "inc n" "$(never close)"
lists "write" 'call print("a")' "$(never write)"
lists "close" "if n = 9 { call gone() }" "$(never close)"
lists "dup, close" "ask close(n)" "$(never dup)"
lists "dup
        asks    close, getpid" "ask close(n)" "$(never dup)
$(never getpid)"
lists "close" "if n = 9 { call f(1) }" "$(never close)"
# Reading a list
what="    List what the function asks the kernel for, such as: asks read, write"
lists 5 "inc n" "p.j10: error: expected a system call in asks, found the number 5
$what"
lists rax "inc n" "p.j10: error: expected a system call in asks, found 'rax'
$what"
lists "read," "inc n" "p.j10: error: expected a system call in asks, found the end of the line
$what"
lists "read write" "inc n" "p.j10: error: expected the end of the line after the list, found 'write'
    Separate them with commas, as in: asks read, write"
lists "read, read" "inc n" "p.j10: error: read is listed twice in the asks of f
    Remove one of them."
lists "read, dup
        asks    close, read" "inc n" "p.j10: error: read is listed twice in the asks of f
    Remove one of them."
nope="p.j10: error: nope is not a system call JP10 knows
    The system calls are: $known."
lists "read, nope" "inc n" "$nope"
lists exit "inc n" "p.j10: error: exit never returns, so it is not listed in asks
    Remove it."
lists close "asm asks nope {
        nop
    }" "$nope"
lists close "asm asks close changes rcx {
        nop
    }" "p.j10: error: changes is out of place in this asm block
    Write the parts in this order, each once: reads, returns, uses, changes, asks."
lists close "asm changes rcx none {
        nop
    }" "p.j10: error: expected {, or reads, returns, uses, changes or asks, found 'none'
    Write it as: asm reads rdi returns rax changes rcx {"
# says WANT: what is wrong with p.j10, but for its line
says() {
    on "$tr" check p.j10 2> err
    is "$1" "1 $1" "$? $(sed 's/^[a-z]*\.j10:[0-9]*: error: //' err)"
}
lists close "ask close(n)" ""
cp p.j10 good
sed 's/^    gone()$/&\n        asks close/' good > p.j10
says "gone never returns, so it has no asks
    Like start, it may ask for anything.  Remove the line."
sed 's/^    start()$/&\n        asks close/' good > p.j10
says "start has no asks line
    start never returns, and may ask for anything.  Remove the line."
sed 's/^    start()$/    asks close\n&/' good > p.j10
says "an asks line must follow a function's declaration
    Write the declaration first, as in: add_tax(rdi price: i64)"
printf 'library p\n\nfunctions\n    c putchar(ch: i32) returns i32\n        asks write\n' > p.j10
says "a c line has no asks line below it
    JP10 cannot see what C asks the kernel for.  Remove the line."

# A callback, handed to C
printf 'library cq\n\nfunctions\n    public c qsort(base: *i64, n: u64, size: u64, f: callback)\n' > cq.j10
cat > p.j10 << 'END'
program p
use cq

data    cells : i64[2] = { 2, 1 }

functions
    start()
    callback order(rdi a: reads *u8, rsi b: reads *u8)
        returns rax i32
        changes rcx, r11
        asks    getpid
    sorts()
        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15, cells

code
function order { return ask getpid() }
function sorts { call qsort(cells, 2, 8, order) }
function start {
    call qsort(cells, 2, 8, order)
    call sorts()
    call exit(0)
}
END
says "sorts hands order to qsort, which may call it, and order asks for getpid, but getpid is not in the asks of sorts
    Add getpid to the asks of sorts: a callback counts as called where it is handed to C."
sed -i 's/xmm15, cells$/&\n        asks    getpid/' p.j10
on "$tr" check p.j10 > out 2> err
is "a callback in the asks" "0" "$?$(grep -v "changes of\|Remove\|List xmm" err)"
sed -i 's/^    sorts()$/    shuts()\n        returns rax i32\n        changes rcx, rdi, r11\n        asks    close\n&/
    s/^function sorts .*/function shuts { return ask close(3) }\nfunction sorts {\n    call qsort(cells, 2, 8, order)\n    call shuts()\n}/' p.j10
says "sorts calls shuts, which asks for close, but close is not in the asks of sorts
    Add close to the asks of sorts."

# A function named asks, variables named asks, and what public and the parser show
cat > p.j10 << 'END'
library p

functions
    public asks(rdi n: i64)
        returns rax i32
        changes rcx, rsi, rdx, rdi, r11
        asks    write, close, dup, getppid, dup2, connect, read
    asks_too()
        returns rax i32
        changes rcx, r11
        asks    getppid

code
function asks_too { return ask getppid() }
function asks {
    regs rax ask : i32
    ask write(1, "a")
    ask close(3)
    ask dup(3)
    ask dup2(3, 3)
    ask connect(3, 0, 0)
    ask read(3, 0, 0)
    mov asks_too(), ask
    return ask
}
END
on "$tr" public p.j10 > out 2> err
is "public" "function asks(rdi: i64) returns rax: i32 changes rcx, rdx, rsi, rdi, r11 asks close, connect, dup, dup2, getppid, read, write" "$(cat out err)"

# What lib/ asks for stays there: from one library to the next, and to a program.  A
# checker of its own, for a lib/ in which every library that asks has the lines.
mkdir made made/lib made/self run
for file in "$root"/lib/*.j10; do
    if grep -q '^function .*{' "$file" && awk -v SYS="$root/lib/syscalls.j10" -v EXIT=0 -f "$root/self/asktest/toask.awk" "$file" | grep -v '^ *#' | grep -q '[^a-z]ask [a-z]'; then
        awk -v SYS="$root/lib/syscalls.j10" -v EXIT=0 -f "$root/self/asktest/toask.awk" "$file" > "made/lib/${file##*/}"
    else
        ln -s "$file" "made/lib/${file##*/}"
    fi
done
is "libraries that ask, and that do not" "yes yes" "$(grep -q '^        asks ' made/lib/heap.j10 && echo yes) $(grep -q '^        asks ' made/lib/strbuf.j10 || echo yes)"
cp "$(dirname "$tr")"/*.j10 made/self/
printf 'library where\n\ntext    public lib_dir  = "%s/made/lib/"\n' "$PWD" > made/self/where.j10
grep '^        public' "$root/self/where.j10" >> made/self/where.j10
"$root/jp10" build made/self/check.j10 > out 2> err
is "a checker for that lib/" "0" "$?$(cat err)"
cat > run/p.j10 << 'END'
program p
use print
use heap
use strbuf
use files
use far

data    kept : *u8 = 0

functions
    start()
    f()
        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0, kept

code
function f {
    call print("a")
    mov heap_alloc(8), kept
    call heap_free(kept)
    call further()
}
function start {
    call f()
    ask exit(0)
}
END
cat > run/far.j10 << 'END'
library far
use print

functions
    public further()
        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0

code
function further { call print("b\n") }
END
for flag in "" --check; do
    (cd run && on ../made/self/check build $flag p.j10) > out 2> err
    is "a lib/ that asks$flag" "0 ab" "$?$(grep error err) $(./run/p)"
done
on made/self/check public made/lib/heap.j10 > out 2> err
is "public of it" "$(grep -c ' asks clock_gettime, close, ' out)" "$(grep -c '^function' out)"

# ---- With the switch off

printf 'program p\n\nfunctions\n    start()\n\ncode\nfunction start {\n    ask exit(0)\n}\n' > p.j10
"$tr" check p.j10 2> err
"$root/jp10" check p.j10 2> want
is "switch off" "$(cat want)" "$(cat err)"
sed 's/ask exit(0)/mov ask getpid(), rax/' p.j10 > q.j10
"$tr" check q.j10 2> err
"$root/jp10" check q.j10 2> want
is "switch off, with mov" "$(cat want)" "$(cat err)"

# ---- users and names

cat > p.j10 << 'END'
program p

functions
    start()
    close()

code
function close { return }
function start {
    regs rbx n : i32
    call close()
    ask close(3)
    mov ask close(3), n
    mov ask dup(4), _
    if ask getpid() = 1 { ask exit(1) }
    ask exit(0)
}
END
mkdir users
printf 'library shut\n\nfunctions\n    public close()\n\ncode\nfunction close { return }\n' > users/shut.j10
printf 'program p\nuse shut\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call close()\n    ask close(3)\n    mov ask close(3), _\n    ask exit(0)\n}\n' > users/p.j10
on "$tr" users close users > out 2> err
is "users does not count ask close" "users/p.j10:9:" "$(grep -o 'users/p\.j10:[0-9]*:' out)"
sed 's/ask dup(4)/ask dupp(4)/' p.j10 > q.j10
on "$tr" names q.j10 > out 2> err
is "names has what is no system call" "q.j10:14: dupp" "$(cat out err)"

# ---- The messages there were: those that show call exit show ask exit, unless the
# program uses C or is a library, and no other changes

cd "$root" || exit 2
for want in tests/errors/*.expected; do
    file=${want%.expected}.j10
    [ -f "$file" ] || continue
    case ${want##*/} in
        check_no_exit.* | check_empty_start.* | check_never_reaches_end.*)
            change='s/every path must end in a call declared/every path must end in a call or an ask declared/; s/call exit/ask exit/' ;;
        check_never_return.*) change='s/end it with a call that/end it with a call or an ask that/; s/call exit/ask exit/' ;;
        parse_call_no_name.* | parse_call_register.*) change='s/call exit(0)/call print("Hello\\n")/' ;;
        parse_call_no_paren.*) change= ;;
        parse_asm_no_brace.*) change='s/uses or changes/uses, changes or asks/' ;;
        parse_asm_order.*) change='s/changes\.$/changes, asks./' ;;
        *) change='s/call exit/ask exit/; s/\(is not declared\)$/\1/; s/  The system calls are: .*$//' ;;
    esac
    sed "$change" "$want" > "$t/want"
    # Two that are right now: a name can be a function's and a system call's.
    case ${want##*/} in
        check_c_syscall_name.* | check_func_syscall_name.*) : > "$t/want" ;;
    esac
    JP10_SYSCALLS=
    [ ! -f "${file%.j10}.syscalls" ] || JP10_SYSCALLS=${file%.j10}.syscalls
    if [ -n "$JP10_SYSCALLS" ]; then export JP10_SYSCALLS; else unset JP10_SYSCALLS; fi
    JP10_ASK=1 "$tr" check "$file" > /dev/null 2> "$t/err"
    n=$((n + 1))
    cmp -s "$t/want" "$t/err" || { echo "FAIL $file"; diff "$t/want" "$t/err" | head -n 6; fail "$file"; }
done

echo "ask-cases $n"
echo "ask-failed $failed"
[ "$failed" -eq 0 ]

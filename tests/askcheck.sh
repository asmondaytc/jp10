#!/bin/sh
# ask, asks, jp10 upgrade and jp10 asks (docs/papers/ask.md), for section 37 of
# tests/run_tests.sh.
#
#   sh tests/askcheck.sh JP10 FOLDER PART
#
# JP10 is the jp10 to test, with its whole path, and FOLDER a scratch folder.
# Nothing is printed and the status is 0 when PART is right; else what is wrong.
# What is refused, with its message, is in tests/errors as well.
#
#   same      every system call in every place an ask may stand: the instructions
#             that JP10 1.4 wrote for call (tests/ask/every.expected)
#   runs      tests/ask/ask.j10; ask in a test; ask and asks as names
#   newer     tests/ask/newer.j10: the six system calls of 2.0, done and refused
#   counter   tests/ask/counter.j10: perf_event_open, done and refused.  Prints "not
#             allowed" when Linux lets this user have no counter
#   names     a function for every name of a system call, but exit
#   exit      call exit and ask exit, in a program that uses C and in one that does not
#   old       a system call without ask is refused, wherever it stands
#   lists     asks: complete, true, read, and shown by jp10 public
#   results   a result that nothing checks
#   circles   functions that call each other, and random ones
#   blocks    an asm block with a syscall; names in lib/; jp10 users and names
#   upgrade   jp10 upgrade on small files
#   stops     when it cannot, and when it is stopped at any system call
#   order     files upgraded in any order: the same files, or a library named to do first
#   report    jp10 asks on small programs
#   project   the project written the old way, and upgraded again
#   counts    jp10 asks against the syscalls in the .s, for the project's programs
[ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ] || { echo "usage: sh tests/askcheck.sh JP10 FOLDER PART" >&2; exit 2; }
export SHELL=/bin/sh LC_ALL=C
unset JP10_TEST_BUILD
jp10=$1 part=$3
root=$PWD
chmod -R u+w "$2" 2> /dev/null
rm -rf "$2"
mkdir -p "$2" || exit 2
t=$(cd "$2" && pwd)
stopat=$root/tests/tools/stopat
failed=0

# is NAME WANT GOT
is() {
    [ "$2" != "$3" ] || return 0
    printf '%s: wanted: %s\n    got: %s\n' "$1" "$2" "$3"
    failed=1
}
known="$(sed -n 's/^syscall [0-9]* \([a-z_0-9]*\)(.*/\1/p' lib/syscalls.j10 | paste -sd, | sed 's/,/, /g')"
others=$(echo "$known" | tr -d , | tr ' ' '\n' | grep -vx exit)     # a function may have these
modes='0: 0:--check 1: 1:--check'
# The instructions of a listing
machine() { grep '^ \{12\}' "$1"; }

# passes NAME: p.j10 has nothing to say
passes() {
    "$jp10" check p.j10 > out 2> err
    is "$1" "0" "$?$(cat err)"
}
# runs NAME WANT: what it prints, and its status, in all four modes
runs() {
    for mode in $modes; do
        JP10_TEST_BUILD=${mode%%:*} "$jp10" build ${mode#*:} p.j10 > out 2> err
        is "$1, $mode: builds" "0" "$?$(grep ': error:' err)"
        is "$1, $mode" "$2" "$(timeout 10 ./p 2>&1; echo "status $?")"
    done
}

# two FILE: standard input is FILE and FILE.want in one.  @call is call and then ask, @
# is nothing and then ask, and a line that starts with + is only in FILE.want.
two() {
    cat > tmp
    sed '/^+/d; s/@call/call/g; s/@//g' tmp > "$1"
    sed 's/^+//; s/@call/ask/g; s/@/ask /g' tmp > "$1.want"
}
# up NAME FILE STATUS SAID [UNDER]: jp10 upgrade FILE says that, and then FILE is
# FILE.want.  UNDER is a program to run it with.
up() {
    $5 "$jp10" upgrade "$2" > out 2> err
    is "$1: status" "$3" "$?"
    is "$1: said" "$4" "$(cat out err)"
    is "$1: the file" "" "$(diff "$2.want" "$2" 2>&1)"
}
# again NAME FILE: it passes, and a second run changes nothing
again() {
    "$jp10" check "$2" > out 2> err
    is "$1: passes" "0" "$?$(grep ': error:' err)"
    up "$1: again" "$2" 0 "$2: nothing to change"
}


cd "$t" || exit 2
case $part in
same)
for mode in $modes; do
    cp "$root/tests/ask/every.j10" p.j10
    JP10_TEST_BUILD=${mode%%:*} "$jp10" asm ${mode#*:} p.j10 > out 2> err
    is "every system call, $mode" "0" "$?$(grep ': error:' err)"
    machine out > got
    # The test build puts junk in every register a call may change.
    [ ${mode%%:*} = 0 ] || { is "every system call, $mode" "1846429258 438122" "$(cksum < got)"; continue; }
    cmp -s got "$root/tests/ask/every.expected" || is "every system call, $mode" "the same instructions" "$(diff "$root/tests/ask/every.expected" got | head -4)"
done
;;

runs)
cp "$root/tests/ask/ask.j10" p.j10
cp "$root/tests/ask/ask.j10" input
runs "tests/ask/ask.j10" "$(cat "$root/tests/ask/ask.expected")"
"$jp10" check p.j10 > out 2> err
is "tests/ask/ask.j10: no warning" "" "$(cat out err)"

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
;;

newer)
for mode in $modes; do
    cp "$root/tests/ask/newer.j10" p.j10
    JP10_TEST_BUILD=${mode%%:*} "$jp10" build ${mode#*:} p.j10 > out 2> err
    is "the newer system calls, $mode: builds" "0" "$?$(grep ': error:' err)"
    ./p > out 2>&1
    is "the newer system calls, $mode: the check that is wrong" 0 "$?$(cat out)"
done
;;

counter)
for mode in $modes; do
    cp "$root/tests/ask/counter.j10" p.j10
    JP10_TEST_BUILD=${mode%%:*} "$jp10" build ${mode#*:} p.j10 > out 2> err
    is "perf_event_open, $mode: builds" "0" "$?$(grep ': error:' err)"
    timeout 10 ./p > out 2>&1
    status=$?
    [ $status != 77 ] || { echo "not allowed"; break; }
    is "perf_event_open, $mode: the check that is wrong" 0 "$status$(cat out)"
done
;;

names)
# ---- System calls have names of their own

{
    echo "program p"
    echo "use print"
    echo "use named"
    echo
    echo "functions"
    echo "    start()"
    for name in $others; do printf '    %s()\n        returns rax i64\n' "$name"; done
    printf '\ncode\nfunction start {\n    regs rbx sum : i64\n         rax one : i64\n    mov 0, sum\n'
    for name in $others; do printf '    mov %s(), one\n    add one, sum\n' "$name"; done
    printf '    call print(sum, "\\n")\n    call other()\n    if ask getpid() > 1 { call print("the kernel'"'"'s\\n") }\n'
    printf '    ask exit(4)\n}\n'
    for name in $others; do printf 'function %s { return 2 }\n' "$name"; done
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

code
function other {
    regs rax n : i64
         rbx pid : i32
    preserve rbx {
        mov getppid(), n
        call print("library ", n, "\n")
        mov ask getppid(), pid
        if pid > 1 { call print("a parent\n") }
    }
}
function getppid { return 9 }
END
runs "a function for every name" "$((2 * $(echo "$others" | wc -l)))
library 9
a parent
the kernel's
status 4"
;;

exit)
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

code
function start {
    regs rbx n : i32
'
cat > no_exit << END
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
    printf '    call print("on ")\n    call ended()\n}\n'
} | sed 's/^use c$/use c\nuse ends/' > p.j10
printf 'library ends\n\nfunctions\n    public ended()\n        returns never\n\ncode\nfunction ended { call exit(6) }\n' > ends.j10
runs "call exit in a library, with C's" "on status 6"
printf 'library ends\n\nfunctions\n    public ended()\n        returns never\n    public spare()\n        returns never\n\ncode\nfunction ended { call exit(6) }\nfunction spare { ask exit(7) }\n' > ends.j10
runs "ask exit in a library function that is not reached" "on status 6"
sed 's/call ended()/call spare()/' p.j10 > q.j10
mv q.j10 p.j10
lost="ask exit would lose what C has not written out yet
    This program uses C.  Write: call exit(...), which is C's exit and flushes C's output first."
"$jp10" check p.j10 2> err
is "ask exit in a library, reached from a program with C" "1 ends.j10:11: error: $lost" "$? $(cat err)"
printf 'program q\nuse ends\n\nfunctions\n    start()\n\ncode\nfunction start { call spare() }\n' > q.j10
"$jp10" build q.j10 2> err
is "and from one without" "0 7" "$?$(grep -v '^[0-9]* notes*$' err) $(./q; echo $?)"
printf 'library both\nuse c\n\nfunctions\n    public ended()\n        returns never\n\ncode\nfunction ended { ask exit(6) }\n' > both.j10
"$jp10" check both.j10 2> err
is "ask exit in a library that uses C" "1 both.j10:9: error: $lost" "$? $(cat err)"
for line in "ask exit(0)" "mov ask exit(0), n" "mov ask exit(0), _" "if ask exit(0) = 1 { mov 1, n }"; do
    c_program "$line" "call exit(0)" > p.j10
    "$jp10" check p.j10 2> err
    is "with C: $line" "1 p.j10: error: $lost" "$? $(sed '1s/^p.j10:[0-9]*:/p.j10:/' err)"
done
c_program "mov exit(0), n" > p.j10
"$jp10" check p.j10 2> err
is "with C, call exit is the hint" "    Write: call exit(...)" "$(sed -n 2p err)"
printf 'library x\n\nfunctions\n    public c exit(status: i32)\n' > x.j10
"$jp10" check x.j10 2> err
is "a c line exit" "x.j10:4: error: exit is C's exit already
    Leave this line out, and write: call exit(...)" "$(cat err)"
;;

old)
# old NAME FILE LINE CALL WRITE: FILE has an old CALL on LINE, and this is what to write
old() {
    "$jp10" check p.j10 > out 2> err
    is "$1" "1 $2:$3: error: $4 is a system call, and call is for functions
    Write: $5.  jp10 upgrade $2 changes every one in this file." "$? $(cat out err)"
}
# lines LINE...: a program with these in start
lines() {
    printf 'program p\nuse lib\n\nfunctions\n    start()\n\ncode\nfunction start {\n    regs rbx n : i32\n    mov 1, n\n'
    for line; do printf '    %s\n' "$line"; done
    printf '    call exit(0)\n}\n'
}
printf 'library lib\n\nfunctions\n    public f()\n    g()\n        returns never\n\ncode\nfunction f { return }\nfunction g { call exit(2) }\n' > lib.j10
lines "call f()" > p.j10
"$jp10" check p.j10 > out 2> err
is "call exit in both files" "0" "$?$(cat out err)"
lines "call getpid()" > p.j10;                              old "call" p.j10 11 getpid "ask getpid(...)"
lines "mov getpid(), n" > p.j10;                            old "mov" p.j10 11 getpid "mov ask getpid(...), x"
lines "mov getpid() as u32, n" > p.j10;                     old "mov, as" p.j10 11 getpid "mov ask getpid(...), x"
lines "if getpid() = 1 { inc n }" > p.j10;                  old "a test" p.j10 11 getpid "if ask getpid(...)"
lines "if n = 1 && 1 = dup(1) { inc n }" > p.j10;           old "a test, on the right" p.j10 11 dup "if ask dup(...)"
lines "if n = 1 { inc n } else if dup(1) = 1 { inc n }" > p.j10; old "an else if" p.j10 11 dup "if ask dup(...)"
# Before a mistake in its own arguments, and after one on an earlier line
lines "call write(1)" > p.j10;                              old "before its arguments" p.j10 11 write "ask write(...)"
lines "mov getpid(1, 2), n" > p.j10;                        old "before how many there are" p.j10 11 getpid "mov ask getpid(...), x"
lines "call nobody()" "call getpid()" > p.j10
"$jp10" check p.j10 2> err
is "an earlier mistake is first" "p.j10:11: error: nobody is not declared" "$(head -1 err)"
# In a library, reached or not, the library is named
lines "call f()" > p.j10
sed 's/call exit(2)/call exit_group(2)/' lib.j10 > lib.new && mv lib.new lib.j10
old "in a library, not reached" lib.j10 10 exit_group "ask exit_group(...)"
"$jp10" upgrade p.j10 > out 2> err
is "in a library, jp10 upgrade" "1 lib.j10:10: error: exit_group is a system call, and call is for functions" "$? $(cat out; head -1 err)"
for how in build "build --check" asm run notes asks; do
    "$jp10" $how p.j10 > out 2> err
    is "jp10 $how" "1 lib.j10:10: error: exit_group is a system call, and call is for functions" "$? $(cat out; head -1 err)"
done
printf 'library lib\n\nfunctions\n    public f()\n        returns rax i32\n        changes rcx, r11\n\ncode\nfunction f { return getpid() }\n' > lib.j10
old "return" lib.j10 9 getpid "return ask getpid(...)"
# exit is the program's
printf 'program p\n\nfunctions\n    start()\n    exit()\n\ncode\nfunction exit { return }\nfunction start { call exit(0) }\n' > p.j10
"$jp10" check p.j10 2> err
is "a function named exit" "p.j10:5: error: exit is the name of a system call
    Give the function another name." "$(cat err)"
;;

lists)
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
    mov ask close(3), _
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
# list, or with none.  The other warnings about system calls have tests of their own, and
# so has the note on asm blocks (tests/notescheck.sh).
lists() {
    contract=$all_regs
    [ -z "$1" ] || contract="$all_regs
        asks    $1"
    C=$contract B=$2 awk '$0 == "CONTRACT" { print ENVIRON["C"]; next } $0 == "BODY" { print ENVIRON["B"]; next } { print }' top > p.j10
    "$jp10" check p.j10 > out 2> err
    is "asks $1: $2" "$3" "$(awk '/is in the changes of|nothing checks the result|^jp10: note: [0-9]* asm block/ { getline; next } { print }' err | sed 's/^p\.j10:[0-9]*:/p.j10:/')"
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
lists "" "asm asks exit {
        nop
    }" ""
lists "getpid" "ask getpid()
    if n = 9 { call f(1) }" ""
# True
never() { printf 'p.j10: warning: %s is in the asks of f, but f never asks for it\n    Remove it from the list.  What JP10'"'"'s own libraries ask for is not listed.' "$1"; }
lists "close" "ask close(n)" ""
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
    "$jp10" check p.j10 2> err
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
hands="sorts hands order to qsort, which may call it, and order asks for getpid, but getpid is not in the asks of sorts"
says "$hands
    Add a line to sorts: asks getpid.  A callback counts as called where it is handed to C."
cp p.j10 none
sed -i 's/xmm15, cells$/&\n        asks    close/' p.j10
says "$hands
    Add getpid to the asks of sorts: a callback counts as called where it is handed to C."
mv none p.j10
sed -i 's/xmm15, cells$/&\n        asks    getpid/' p.j10
"$jp10" check p.j10 > out 2> err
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
"$jp10" public p.j10 > out 2> /dev/null
: > err
is "public" "function asks(rdi: i64) returns rax: i32 changes rcx, rdx, rsi, rdi, r11 asks close, connect, dup, dup2, getppid, read, write" "$(cat out err)"
;;

results)
# marked NAME MARK WORDS: the warnings with WORDS are on the lines of p.j10 that end
# in # MARK, and only there
marked() {
    is "$1" "$(grep -n "# $2\$" p.j10 | cut -d: -f1)" "$(sed -n "s/^p\.j10:\([0-9]*\): warning: .*$3.*/\1/p" err)"
}
cat > p.j10 << 'END'
program p
use print

data    kept : i32 = 0
        cells : i32[4] = { 0, 0, 0, 0 }

functions
    start()
    f(rbx fd: i32)
        changes rax, rcx, rdx, rsi, rdi, r8-r11, r13, xmm0, kept, cells
        asks    close, dup, getpid
    named()
        returns rax r: i32
        changes rcx, r11
        asks    getpid
    given()
        returns rax i32
        changes rcx, r11
        asks    getpid
    small()
        returns rax i32
        changes rcx, r11
        asks    getpid
    gone()
        returns never

code
function f {
    regs rax r : i32
         r12 k : i64
         r13 c : i32
         rax other : i32
    stack here : i32

    # Each way to read it
    mov ask close(fd), r
    if r < 0 { return }
    mov ask close(fd), r
    if fd = 1 || r < 0 { return }
    mov ask close(fd), r
    call print(r)
    mov ask close(fd), r
    mov r, c
    mov ask close(fd), r
    add r, c
    mov ask close(fd), r
    inc r
    mov ask close(fd), kept
    mov ask close(fd), here
    mov ask close(fd), cells[1]
    mov ask close(fd), _
    if ask close(fd) = 1 { return }
    if fd = 1 && ask close(fd) = 1 && 2 = ask dup(fd) { return }
    mov ask close(fd), r
    asm reads rax {
        nop
    }
    mov ask close(fd), r
    mov ask dup(r), _

    # Each way to lose it
    ask close(fd)                       # lost
    mov ask close(fd), r                # lost
    mov 5, r
    mov ask close(fd), r                # lost
    call print("a")
    mov ask close(fd), r                # lost
    mov ask dup(fd), r                  # lost
    mov 1, other
    mov ask dup(fd), r                  # lost
    asm changes rax {
        nop
    }

    # On one path, and from two
    if fd = 1 { mov ask close(fd), r } else { mov ask dup(fd), r }
    if r < 0 { return }
    if fd = 1 { mov ask close(fd), r } else {
        mov ask dup(fd), r              # lost
        mov 3, r
    }
    if r < 0 { return }
    mov ask close(fd), r
    if fd = 1 { mov r, c }
    if fd = 1 { mov ask close(fd), r } else { mov 2, r }
    if fd = 2 { mov r, c }
    if fd = 1 {
        mov ask close(fd), r
        if r = 3 { return }
    } else {
        mov ask dup(fd), r              # lost
    }
    if fd = 1 {
        mov ask close(fd), r            # lost
    } else {
        mov ask dup(fd), r              # lost
    }
    if fd = 3 {
        mov ask close(fd), r            # lost
        return
    }

    # Read in the next round, or in the round after that, or in none
    preserve r12 {
        mov 9, k
        mov ask close(fd), r
        loop {
            if r = 1 { inc k }
            mov ask getpid(), r
            dec k
        } jg
        mov 9, k
        mov ask close(fd), r            # lost
        loop {
            mov ask getpid(), r         # lost
            dec k
        } jg
        mov 9, k
        mov 1, r
        mov 1, c
        loop {
            if k = 1 { mov c, kept }
            if k = 2 { mov r, c }
            mov ask getpid(), r
            dec k
            jz break
        }
        mov 9, k
        loop {
            mov ask dup(fd), r
            if k = 3 { break }
            if k = 5 { continue }
            dec k
        } jg
        if r = 1 { inc k }
    }
    if fd = 9 {
        mov ask close(fd), r
        preserve rax { mov 5, rax }
        if r = 1 { return }
    }
    if fd = 8 { ask close(fd) }         # lost
    mov ask close(fd), r                # lost
}
function named {
    if 1 = 1 {
        mov ask getpid(), r
        return
    }
    mov ask getpid(), r                 # lost
    mov 1, r
}
function given { return ask getpid() }
function small {
    regs rax r : i32
    mov ask getpid(), r
    return r
}
function gone {
    ask dup(3)                          # lost
    ask exit(1)
}
function start {
    call f(77)
    call named()
    call given()
    call small()
    ask dup(1)                          # lost
    ask exit(0)
}
END
sed -i '/preserve rax { mov 5, rax }/d; s/^    if 1 = 1 {$/    mov 1, r\n    if r = 1 {/' p.j10
"$jp10" check p.j10 > out 2> err
is "a result: no mistake" "0" "$?$(grep ': error:' err)"
marked "a result that nothing checks" lost "nothing checks the result"
is "a result: the words" "p.j10: warning: nothing checks the result of close
    Below 0 is an error.  Test it, or drop it on purpose: mov ask close(...), _" "$(sed 's/^p\.j10:[0-9]*:/p.j10:/' err | grep -A1 nothing | head -n 2)"
;;

circles)
# Functions that call each other: two lists are not each other's reason
cat > top << 'END'
program p

functions
    even(rdi n: i32)
        changes rax, rcx, rdi, r11
        asks    close
    odd(rdi n: i32)
        changes rax, rcx, rdi, r11
        asks    close
    start()

code
function even {
    if n = 0 { return }
    dec n
    call odd(n)
}
function odd {
    BODY
    dec n
    call even(n)
}
function start {
    call even(4)
    ask exit(0)
}
END
# circle NAME BODY WANT: what is said of asks when BODY is in odd
circle() {
    B=$2 awk '$0 == "    BODY" { print ENVIRON["B"]; next } { print }' top > p.j10
    "$jp10" check p.j10 > out 2> err
    is "a circle: $1" "$3" "$(grep -A 1 'is in the asks of\|which asks' err | grep -v '^--$')"
}
circle "nobody asks" "    if n = 0 { return }" "p.j10:6: warning: close is in the asks of even, but even never asks for it
    Remove it from the lists of even and odd together, as they call each other.  What JP10's own libraries ask for is not listed.
p.j10:9: warning: close is in the asks of odd, but odd never asks for it
    Remove it from the lists of even and odd together, as they call each other.  What JP10's own libraries ask for is not listed."
"$jp10" notes p.j10 > out 2> err
is "a circle: the notes" "p.j10:6: asks never asked: close
p.j10:9: asks never asked: close" "$(grep asks out)$(cat err)"
circle "one asks" "    if ask close(n) = 0 { return }" ""
circle "an asm block asks" "    asm asks close {
        nop
    }" ""
sed -i 's/^    start()$/    out(rdi n: i32)\n        changes rax, rcx, rdi, r11\n        asks    close\n&/; s/^function start {$/function out { mov ask close(n), _ }\n&/' top
circle "one outside asks" "    call out(n)" ""
circle "one outside asks, in a test" "    call out(n)
    if n = 0 { return }" ""
sed 's/^        asks    close$/&, dup/' top > two && mv two top
sed -i 's/^function out { mov ask close(n), _ }$/function out {\n    mov ask close(n), _\n    mov ask dup(n), _\n}/' top
circle "a list only one needs less of" "    if ask close(n) = 0 { return }" "p.j10:6: warning: dup is in the asks of even, but even never asks for it
    Remove it from the lists of even and odd together, as they call each other.  What JP10's own libraries ask for is not listed.
p.j10:9: warning: dup is in the asks of odd, but odd never asks for it
    Remove it from the lists of even and odd together, as they call each other.  What JP10's own libraries ask for is not listed."
# What is missing is an error inside a group as well
sed -i '0,/^        asks    close, dup$/{/^        asks    close, dup$/d}' top
circle "a name one list lacks" "    if ask close(n) = 0 { return }" "p.j10:18: error: even calls odd, which asks for close, but close is not in the asks of even
    Add a line to even: asks close"

# Random circles: tests/lists/random.awk, where each register of a list, and of an asm
# block, stands for a system call as well.  Then the warnings about asks are those about
# registers, function by function, with the same lists.
circles=0
mkdir made
for seed in $(seq 1 "${CIRCLES:-60}"); do
    awk -v seed="$seed" -v dir="$t/made" -f "$root/tests/lists/random.awk"
    awk 'BEGIN { n = split("rdi getpid rcx getuid r8 getppid rsi fork rdx fsync r9 dup r10 close r11 unlink rax lseek", w, " ")
            for (i = 1; i < n; i += 2) as[w[i]] = w[i + 1] }
        { print }
        # one line for the registers of a contract, below it
        /^        changes / { k = split(substr($0, 17), e, /, */); s = ""
            for (i = 1; i <= k; i++) if (e[i] in as) s = s (s == "" ? "" : ", ") as[e[i]]
            if (s != "") print "        asks    " s }' "$t/made/p.j10" |
    awk 'BEGIN { n = split("rdi getpid rcx getuid r8 getppid rsi fork rdx fsync r9 dup r10 close r11 unlink rax lseek", w, " ")
            for (i = 1; i < n; i += 2) as[w[i]] = w[i + 1] }
        /^    asm changes / && $3 in as { sub(/ \{$/, " asks " as[$3] " {") } { print }' > p.j10
    "$jp10" check p.j10 > out 2> err
    is "circles, seed $seed: status" 0 $?
    awk 'BEGIN { n = split("rdi getpid rcx getuid r8 getppid rsi fork rdx fsync r9 dup r10 close r11 unlink rax lseek", w, " ")
            for (i = 1; i < n; i += 2) as[w[i]] = w[i + 1] }
        / is in the changes of / && $3 in as { r = as[$3]; f = $NF == "it" ? $9 : ""; getline; sub(/\.$/, ""); print r, f, $0 }' err | sort > regs.said
    awk '/ is in the asks of / { r = $3; f = $9; getline; sub(/\.  What JP10.*/, ""); print r, f, $0 }' err | sort > asks.said
    is "circles, seed $seed" "$(cat regs.said)" "$(cat asks.said)"
    circles=$((circles + $(grep -c together asks.said)))
done
[ -n "${CIRCLES:-}" ] || [ "$circles" -ge 20 ] || is "circles" "20 warnings with several lists" "$circles"

;;

blocks)
# An asm block with a system call of its own
cat > p.j10 << 'END'
program p

functions
    start()
    f()
        changes rax, rcx, r11
        asks    getpid
    gone()
        returns never

code
function f {
    asm changes rax, rcx, r11 {         # asm
        movl $39, %eax
        syscall
    }
    asm changes rax, rcx, r11 asks getpid {
        movl $39, %eax
        syscall
    }
    asm changes rax {                   # asm
        nop; int $0x80
    }
    asm changes rax {                   # asm
        nop /* a
        b */ sysenter
    }
    asm changes rax {                   # asm
    1:  here: int	$0x80 # it
    }
    asm {
        # syscall
        nop # syscall
        nop ; # syscall
        nop /* syscall
        syscall
        sysenter */ ; nop
        .pushsection .rodata
        .ascii "a; syscall", "\"; syscall"
        .popsection
        jmp syscall
    syscall:
        int3
        nop syscall
        syscalls
        int8
        .set int, 5
    syscalls: sysenter_not: nop
        int $0x8
        int $0x800
    }
}
function gone {
    asm {
        syscall
    }
    ask exit(1)
}
function start {
    asm {
        syscall
    }
    call f()
    ask exit(0)
}
END
"$jp10" check p.j10 > out 2> err
is "asm: no mistake" "0" "$?$(grep ': error:' err)"
is "asm: the lines" "$(grep -n '# asm$' p.j10 | cut -d: -f1)" "$(sed -n 's/^p\.j10:\([0-9]*\): warning: this asm block has a syscall, but no asks$/\1/p' err)"
is "asm: the words" "    Say what it asks for, after changes: asks write" "$(grep -A1 'no asks$' err | sed -n 2p)"

# lib/ has no public function with a system call's name
is "names in lib/" "" "$(cat "$root"/lib/*.j10 | sed -n 's/^    public \([a-z_0-9]*\)(.*/\1/p' | sort -u | grep -Fx "$(echo "$known" | sed 's/, */\n/g')")"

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
"$jp10" users close users > out 2> err
is "users does not count ask close" "users/p.j10:9:" "$(grep -o 'users/p\.j10:[0-9]*:' out)"
sed 's/ask dup(4)/ask dupp(4)/' p.j10 > q.j10
"$jp10" names q.j10 > out 2> err
is "names has what is no system call" "q.j10:14: dupp" "$(cat out err)"
;;

upgrade)
# Every form, in every place, and what stays
two count.j10 << 'END'
program count
use print

data    kept : i32 = 0

functions
    start()
    f(rdi p: reads *u8)
        returns rax i32
        changes rcx, rdx, rsi, rdi, r11
+        asks    close, dup, getpid, getuid, open, read, write

    g(rdi n: i32, rsi m: i32)
+        asks    close
    # what it is for
    h()     # so
        changes rax, rcx, r11   # these
        # and this
        asks    getppid
        uses    kept
    close2()
        changes rax, rcx, rdi, r11
        asks    close
    gone()
        returns never

code
function f {
    regs rbx fd : i32
          rbp n : u32
          rsi b : *u8
    stack buf : u8[64]

    # call write(1, "a", 1)
    preserve rbx, rbp {
        mov @open(p, 0), fd              # mov open(p, 0), fd
        if fd < 0 && @getpid() != 1 { return 0 }
        lea buf, b
        if @read(fd, b, 64) < 0 || (0 != @write(1, "write(", 0) && fd = 3) { return 1 }
        @call   write(1, "call write(1)", 1)  # the end
        @call	getuid ( )
        mov @getpid() as u32, n
        mov ask getpid(), _
        if n = 9 { @call write(1, "a", 1) } else if @dup(fd) = 1 { @call dup(fd) }
        asm changes rax, rcx, r11 {
            # call write(1)
            movl $39, %eax ; syscall
        }
        call close2()
        return @close(fd)
    }
}
function g {
    preserve rax, rcx, rdi, r11 { call close2() }
}
function h {
    @call getppid()
    if kept = 1 { call gone() }
}
function close2 { ask close(3) }
function gone {
    @call write(1, "a", 1)
    @call exit_group(1)
}
function start {
    call h()
    call g(1, 2)
    call f("a")
    call exit(0)
}
END
up "every form" count.j10 0 'count.j10:11: new line: asks    close, dup, getpid, getuid, open, read, write
count.j10:14: new line: asks    close
count.j10:36: mov open(...) is now mov ask open(...)
count.j10:37: if getpid(...) is now if ask getpid(...)
count.j10:39: if read(...) is now if ask read(...)
count.j10:39: if write(...) is now if ask write(...)
count.j10:40: call write(...) is now ask write(...)
count.j10:41: call getuid(...) is now ask getuid(...)
count.j10:42: mov getpid(...) is now mov ask getpid(...)
count.j10:44: call write(...) is now ask write(...)
count.j10:44: if dup(...) is now if ask dup(...)
count.j10:44: call dup(...) is now ask dup(...)
count.j10:50: return close(...) is now return ask close(...)
count.j10:57: call getppid(...) is now ask getppid(...)
count.j10:62: call write(...) is now ask write(...)
count.j10:63: call exit_group(...) is now ask exit_group(...)
count.j10: 14 calls are ask now, and 2 functions have a new asks line'
again "every form" count.j10

# One of each, and the two alone
two one.j10 << 'END'
program one

functions
    start()

code
function start { @call exit_group(0) }
END
up "one call" one.j10 0 'one.j10:7: call exit_group(...) is now ask exit_group(...)
one.j10: 1 call is ask now'
two line.j10 << 'END'
program line

functions
    start()
    f()
        changes rax, rcx, r11
+        asks    getpid

code
function f { ask getpid() }
function start {
    call f()
    ask exit(0)
}
END
up "one line" line.j10 0 'line.j10:7: new line: asks    getpid
line.j10: 1 function has a new asks line'
again "one line" line.j10

# Through a function that is called later, through two that call each other, and by a
# callback; a list that is there gets a line below it
two chain.j10 << 'END'
program chain

functions
    start()
    a(rdi n: i64)
        asks    dup
+        asks    close, getpid, getuid
        changes rax, rcx, rdi, r11
    b(rdi n: i64)
        asks    getuid
        changes rax, rcx, rdi, r11
        asks    close
+        asks    dup, getpid
	c(rdi n: i64)
		changes rax, rcx, rdi, r11
+		asks    close, getpid

code
function a {
    if n = 5 { call b(1) }
    mov ask dup(1), _
    call c(1)
}
function b {
    if n = 5 { call a(1) }

    @call getuid()
    @call close(9)
}
function c {
    mov ask close(9), _
    @call getpid()
}
function start {
    call a(5)
    ask exit(0)
}
END
up "through others" chain.j10 0 'chain.j10:7: new line: asks    close, getpid, getuid
chain.j10:13: new line: asks    dup, getpid
chain.j10:16: new line: asks    close, getpid
chain.j10:27: call getuid(...) is now ask getuid(...)
chain.j10:28: call close(...) is now ask close(...)
chain.j10:32: call getpid(...) is now ask getpid(...)
chain.j10: 3 calls are ask now, and 3 functions have a new asks line'
again "through others" chain.j10

# A line has at most 100 characters: the first of f has them all, and one more name in
# the first of g would make 101
two long.j10 << 'END'
program long

functions
    start()
    f()
+        asks    connect, dup2, fchmod, fork, fsync, getdents64, getpid, ioctl, mremap, openat, pipe2
+        asks    read, socket
    g()
+        asks    clock_gettime, fchmod, fchown, fsync, getuid, ioctl, mmap, mremap, munmap
+        asks    newfstatat, open, poll, uname

code
function f {
    asm asks socket, read, pipe2, openat, mremap, ioctl, getpid, getdents64, fsync, fork, fchmod, dup2, connect { nop }
}
function g {
    asm asks uname, poll, open, newfstatat, clock_gettime, fchmod, fchown, fsync, getuid, ioctl, mmap, mremap, munmap { nop }
}
function start { ask exit(0) }
END
sed -i 's/ { nop }$/ {\n        nop\n    }/' long.j10 long.j10.want
up "a long list" long.j10 0 'long.j10:6: new line: asks    connect, dup2, fchmod, fork, fsync, getdents64, getpid, ioctl, mremap, openat, pipe2
long.j10:7: new line: asks    read, socket
long.j10:9: new line: asks    clock_gettime, fchmod, fchown, fsync, getuid, ioctl, mmap, mremap, munmap
long.j10:10: new line: asks    newfstatat, open, poll, uname
long.j10: 2 functions have a new asks line'
again "a long list" long.j10

# A fit from a whole number into a decimal, which 1.4 took and copied the bits: every
# one is shown, and the file stays as it was, its system calls too.  In a library that
# FILE uses, it is the library's line.
two fits.j10 << 'END'
program fits

functions
    start()
    f(rdi n: i32)
        changes rax, rcx, r11, xmm0

code
function f {
    regs xmm0 d : f64
         xmm0 s : f32
    fit n, d
    je { call exit(1) }
    call getpid()
    loop {
        fit n, s
        jne { return }
    }
}
function start {
    call f(1)
    call exit(0)
}
END
up "fit into a decimal" fits.j10 1 'fits.j10:12: error: fit gives a whole number, and d is f64
    To turn a whole number into a decimal, use cvtsi2sd.
fits.j10:16: error: fit gives a whole number, and s is f32
    To turn a whole number into a decimal, use cvtsi2ss.
jp10: error: fits.j10 was not changed: 2 lines are for you to change first
    Then run jp10 upgrade fits.j10 again.'
two fitlib.j10 << 'END'
library fitlib

functions
    public half(rdi n: i32)
        returns xmm0 d : f64
        changes r11

code
function half {
    fit n, d
    je { trap }
}
END
up "fit into a decimal in a library" fitlib.j10 1 'fitlib.j10:10: error: fit gives a whole number, and d is f64
    To turn a whole number into a decimal, use cvtsi2sd.
jp10: error: fitlib.j10 was not changed: 1 line is for you to change first
    Then run jp10 upgrade fitlib.j10 again.'
two usefit.j10 << 'END'
program usefit
use fitlib

functions
    start()

code
function start {
    call getpid()
    call exit(0)
}
END
up "a library with a fit into a decimal" usefit.j10 1 'fitlib.j10:10: error: fit gives a whole number, and d is f64
    To turn a whole number into a decimal, use cvtsi2sd.'

# Lines that end in \r\n, and a file without an end of its last line
two ends.j10 << 'END'
program ends

functions
    start()
    f()
        changes rax, rcx, r11
+        asks    getpid
    g()
+        asks    getpid

code
function f { @call getpid() }
function g {
    preserve rax, rcx, r11 { @call getpid() }
}
function start {
    call f()
    call g()
    call exit(0)
}
END
for f in ends.j10 ends.j10.want; do
    sed 's/$/\r/' "$f" | head -c -2 > tmp
    mv tmp "$f"
done
up "ends of lines" ends.j10 0 'ends.j10:7: new line: asks    getpid
ends.j10:9: new line: asks    getpid
ends.j10:12: call getpid(...) is now ask getpid(...)
ends.j10:14: call getpid(...) is now ask getpid(...)
ends.j10: 2 calls are ask now, and 2 functions have a new asks line'
again "ends of lines" ends.j10

# A function with the name of a system call is called, and stays
two names.j10 << 'END'
program names
use near

functions
    start()
    close(rdi fd: i32)
        returns rax i64
    f()
        returns rax i64
        changes rcx, rdi, r11
+        asks    getppid

code
function close { return 7 }
function f {
    call getuid()
    mov ask getppid(), _
    if close(3) = 7 && @dup(1) = 1 { return 1 }
    return close(3)
}
function start {
    call f()
    call exit(0)
}
END
sed -i 's/^\( *asks    \)getppid$/\1dup, getpid, getppid/' names.j10.want
two near.j10 << 'END'
library near

functions
    public getuid()
        changes rax, rcx, r11
+        asks    getpid
    own()
        changes rax, rcx, r11
+        asks    getppid

code
function getuid {
    @call getpid()
    if rax = 0 { call exit(1) }
}
function own { @call getppid() }
END
sed -i 's/    if rax = 0 { call exit(1) }/    regs rax r : i32\n\n    mov @getpid(), r\n    if r = 0 { call exit(1) }/; /^function getuid/,/^}/{/^    @\{0,1\}\(call\|ask\) getpid()$/d}' near.j10 near.j10.want
sed -i 's/@getpid/getpid/' near.j10; sed -i 's/@getpid/ask getpid/' near.j10.want
up "a library" near.j10 0 'near.j10:6: new line: asks    getpid
near.j10:9: new line: asks    getppid
near.j10:15: mov getpid(...) is now mov ask getpid(...)
near.j10:18: call getppid(...) is now ask getppid(...)
near.j10: 2 calls are ask now, and 2 functions have a new asks line
    Programs that use it may need asks lines too: run jp10 upgrade on them.'
again "a library" near.j10
"$jp10" check names.j10 > out 2> err
is "a library that asks: the program" "names.j10:17: error: dup is a system call, and call is for functions" "$(grep ': error:' err)"
up "names" names.j10 0 'names.j10:11: new line: asks    dup, getpid, getppid
names.j10:16: call getuid(...) stays: getuid is a function here
names.j10:18: if close(...) stays: close is a function here
names.j10:18: if dup(...) is now if ask dup(...)
names.j10:19: return close(...) stays: close is a function here
names.j10: 1 call is ask now, and 1 function has a new asks line'
"$jp10" check names.j10 > out 2> err
is "names: passes" "0" "$?$(grep ': error:' err)"
up "names: again" names.j10 0 'names.j10:16: call getuid(...) stays: getuid is a function here
names.j10:18: if close(...) stays: close is a function here
names.j10:19: return close(...) stays: close is a function here
names.j10: nothing to change'

# A library whose public functions need none, and one that uses C, as a program that does
two inner.j10 << 'END'
library inner

functions
    own()
+        asks    getpid
    public other()

code
function own {
    preserve rax, rcx, r11 { @call getpid() }
}
function other { }
END
sed -i 's/^function other { }$/function other {\n}/' inner.j10 inner.j10.want
up "a library, inside" inner.j10 0 'inner.j10:5: new line: asks    getpid
inner.j10:10: call getpid(...) is now ask getpid(...)
inner.j10: 1 call is ask now, and 1 function has a new asks line'
for kind in program library; do
    { printf '%s withc\nuse cstd\n\nfunctions\n    start()\n\ncode\nfunction start {\n    @call exit_group(0)\n    call exit(0)\n}\n' $kind; } | { [ $kind = program ] && cat || sed 's/    start()/    public f()\n        returns never/; s/function start/function f/'; } > src
    two withc.j10 < src
    line=$(grep -n exit_group withc.j10 | cut -d: -f1)
    up "exit, in a $kind with C" withc.j10 0 "withc.j10:$line: call exit_group(...) is now ask exit_group(...)
withc.j10: 1 call is ask now"
    again "exit, in a $kind with C" withc.j10
done

;;

stops)
two one.j10 << 'END'
program one

functions
    start()

code
function start { @call exit_group(0) }
END
# ---- When it cannot, the file is as it was

# held NAME FILE STATUS SAID
held() {
    cp "$2" "$2.want"
    up "$@"
}
printf 'program bad\n\nfunctions\n    start()\n    f()\n\ncode\nfunction f { call getpid() }\nfunction start {\n    call f()\n    call exit(0)\n}\n' > bad.j10
held "a mistake" bad.j10 1 'bad.j10:8: error: line 8 changes rax, which is not in the changes of f, and nothing puts rax back before the closing } on line 8
    List rax in changes, or preserve it and restore it before every way out.'
sed 's/f()/f(1)/' one.j10.want > /dev/null
printf 'program bad\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call write(1)\n    call exit(0)\n}\n' > bad.j10
held "a mistake in a call" bad.j10 1 'bad.j10:8: error: write takes fd, buf and len, but 1 argument was given
    Give all 3, or leave out len when buf is a string, as in: ask write(1, "Hello\n")'
printf 'program bad\nuse nolist\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call f()\n    call exit(0)\n}\n' > bad.j10
printf 'library nolist\n\nfunctions\n    public f()\n        changes rax, rcx, r11\n\ncode\nfunction f { ask getpid() }\n' > nolist.j10
held "a mistake in a library" bad.j10 1 'nolist.j10:8: error: f asks for getpid, which is not in its asks
    Upgrade the library first: jp10 upgrade nolist.j10'
"$jp10" upgrade none.j10 > out 2> err
is "no file" "1 jp10: error: cannot open none.j10
    Check the file name and that you can read it." "$? $(cat out err)"
bad_write='jp10: error: cannot write one.j10
    Check that you can write to that folder.'
sed 's/ask exit_group/call exit_group/' one.j10.want > one.j10
if [ "$(id -u)" != 0 ]; then
    chmod a-w one.j10
    held "a file for reading only" one.j10 1 "$bad_write"
    chmod u+w one.j10
    chmod a-w .
    "$jp10" upgrade one.j10 > ../out 2> ../err
    status=$?
    chmod u+w .
    is "a folder for reading only" "1 $bad_write call" "$status $(cat ../out ../err) $(grep -o '[a-z]* exit_group' one.j10 | cut -d' ' -f1)"
fi
# a disk that is full, near enough: no file may have more than 0 bytes
(trap '' XFSZ; ulimit -f 0; "$jp10" upgrade one.j10 2>&1 > /dev/null | cat > /dev/null; "$jp10" upgrade one.j10 2>&1 | cat) | cat > said
is "no room" "$bad_write call" "$(cat said) $(grep -o '[a-z]* exit_group' one.j10 | cut -d' ' -f1)"
is "no room: nothing is left behind" "" "$(find . -name '.jp10-*')"
# The check of the new text goes wrong: the process that does it is killed
if command -v strace > /dev/null; then
    held "a new text that does not pass" one.j10 1 'jp10: error: one.j10 would not pass the check any more, so it was not changed
    This is a bug in jp10.' "strace -qq -f -o trace -e inject=dup2:signal=KILL"
fi

# A link stays one, and the file it leads to is changed and keeps its permissions
mkdir there
sed 's/ask exit_group/call exit_group/' one.j10.want > there/real.j10
chmod 640 there/real.j10
ln -s there/real.j10 link.j10
"$jp10" upgrade link.j10 > out 2> err
is "a link" "0 there/real.j10 640 ask" "$? $(readlink link.j10) $(stat -c %a there/real.j10) $(grep -o '[a-z]* exit_group' there/real.j10 | cut -d' ' -f1)"
is "a link: said" 'link.j10:7: call exit_group(...) is now ask exit_group(...)
link.j10: 1 call is ask now' "$(cat out err)"
if command -v strace > /dev/null; then
    sed 's/ask exit_group/call exit_group/' one.j10.want > one.j10
    strace -o trace -e trace=fsync,rename,renameat,renameat2,write "$jp10" upgrade one.j10 > /dev/null 2>&1
    is "written, renamed, and then said" "fsync rename fsync write" "$(sed -n 's/^\([a-z][a-z]*\).*/\1/p' trace | awk '/fsync/ { on = 1 } on' | tr '\n' ' ' | sed 's/ $//')"
fi
is "nothing is left behind" "" "$(find . -name '.jp10-*')"


# Stopped at every system call it makes: the old file is there whole, or the new one
sed 's/ask exit_group/call exit_group/' one.j10.want > old.j10
calls=$("$stopat" count "$jp10" upgrade old.j10 2>&1 > /dev/null | sed -n 's/^call .* of \([0-9]*\),.*/\1/p')
[ "${calls:-0}" -gt 20 ] || is "system calls" "more than 20" "$calls"
sed 's/ask exit_group/call exit_group/' one.j10.want > old.j10
sed 's/call exit_group/ask exit_group/' old.j10 > new.j10
k=1 olds=0 news=0
while [ $k -le ${calls:-0} ]; do
    rm -rf stop
    mkdir stop
    cp old.j10 stop/one.j10
    "$stopat" kill $k "$jp10" upgrade stop/one.j10 > /dev/null 2>&1
    if cmp -s old.j10 stop/one.j10; then olds=$((olds + 1))
    elif cmp -s new.j10 stop/one.j10; then news=$((news + 1))
    else is "stopped at system call $k" "the old file or the new" "$(head -3 stop/one.j10)"; fi
    k=$((k + 1))
done
[ $olds -gt 10 ] && [ $news -gt 0 ] || is "stopped" "old files and new ones" "$olds and $news"

# The command line
with="build, run, asm and asks"
! "$jp10" 2>&1 | grep -q '^ *jp10 time FILE' || with="build, run, asm, asks and time"
"$jp10" upgrade --check one.j10 > out 2> err
is "upgrade --check" "1 jp10: error: --check works with $with, not upgrade
    Write it as: jp10 build --check FILE" "$? $(cat out err)"
"$jp10" check --check one.j10 > out 2> err
is "check --check" "1 jp10: error: --check works with $with, not check
    Write it as: jp10 build --check FILE" "$? $(cat out err)"
"$jp10" > out 2> err
is "the usage" "       jp10 notes
       jp10 upgrade FILE                       write ask for the system calls in it
       jp10 asks [--check] FILE                all a program may ask the kernel for" "$(cat out err | grep -A2 'jp10 notes' | sed 's/\(jp10 notes\).*/\1/')"
for words in upgrade asks "upgrade a b" "asks a b" "asks --check a b"; do
    "$jp10" $words > out 2> err
    is "usage: $words" "$("$jp10" 2>&1)" "$(cat out err)"
done
;;

order)
# main calls mid, mid calls low, and only low has a system call of its own; side, which
# main calls as well, has another
mkdir old
cat > old/low.j10 << 'END'
library low

functions
    public put(rdi fd: i32)
        returns rax i32
        changes rcx, r11

code
function put { return dup(fd) }
END
cat > old/mid.j10 << 'END'
library mid
use low

functions
    public twice(rdi fd: i32)
        returns rax i32
        changes rcx, r11

code
function twice { return put(fd) }
END
cat > old/side.j10 << 'END'
library side

functions
    public who()
        returns rax i32
        changes rcx, r11

code
function who { return getpid() }
END
cat > old/main.j10 << 'END'
program main
use mid
use low
use side

functions
    start()
    both(rdi fd: i32)
        returns rax i32
        changes rcx, r11

code
function both {
    if who() < 1 { return 0 }
    return twice(fd)
}
function start {
    if both(1) < 3 { call exit(1) }
    call exit(0)
}
END
# The libraries first
cp -r old first
cd first || exit 2
for f in low mid side main; do
    "$jp10" upgrade $f.j10 > ../out 2> ../err
    is "libraries first, $f" "0" "$?$(cat ../err)"
done
"$jp10" run main.j10 > ../out 2> ../err
is "libraries first: runs" "0" "$?$(cat ../err)"
is "libraries first: the lines" "low.j10:        asks    dup
main.j10:        asks    dup, getpid
mid.j10:        asks    dup
side.j10:        asks    getpid" "$(grep '^ *asks ' *.j10)"
cd ..

# not_yet NAME FILE SAID: FILE is refused, with SAID, and is as it was
not_yet() {
    cp "$2" before
    "$jp10" upgrade "$2" > out 2> err
    is "$1: status" "1" "$?"
    is "$1: said" "$3" "$(cat out err)"
    is "$1: the file" "" "$(cmp before "$2" 2>&1)"
}
# A library with an old system call; and one with none of its own, that lacks a line
cp old/*.j10 .
not_yet "a library with an old call" mid.j10 'low.j10:9: error: dup is a system call, and call is for functions
    Write: return ask dup(...).  jp10 upgrade low.j10 changes every one in this file.'
cp first/low.j10 first/side.j10 .
not_yet "a library that lacks a line" main.j10 'mid.j10:10: error: twice calls put, which asks for dup, but dup is not in the asks of twice
    Upgrade the library first: jp10 upgrade mid.j10'
# jp10 check has the hint for one who writes the line
"$jp10" check mid.j10 > out 2> err
is "a library that lacks a line, jp10 check" '1 mid.j10:10: error: twice calls put, which asks for dup, but dup is not in the asks of twice
    Add a line to twice: asks dup' "$? $(cat err)"

# Doing what each message says, from the program on, ends with the same files
cp old/*.j10 .
steps=0
while [ $steps -lt 10 ] && ! "$jp10" upgrade main.j10 > out 2> err; do
    next=$(sed -n 's/.*jp10 upgrade \([a-z]*\.j10\).*/\1/p' err)
    while [ $steps -lt 10 ] && ! "$jp10" upgrade "${next:-none.j10}" > out 2> err; do
        next=$(sed -n 's/.*jp10 upgrade \([a-z]*\.j10\).*/\1/p' err)
        steps=$((steps + 1))
    done
    steps=$((steps + 1))
done
for f in low mid side main; do
    is "as the messages say, $f" "" "$(cmp first/$f.j10 $f.j10 2>&1)"
done

# All 24 orders, each again and again until a round changes nothing
names='low mid side main'
for a in $names; do for b in $names; do for c in $names; do for d in $names; do
    [ "$(printf '%s\n' $a $b $c $d | sort -u | wc -l)" = 4 ] || continue
    cp old/*.j10 .
    for round in 1 2 3 4 5; do
        cat low.j10 mid.j10 side.j10 main.j10 > before
        for f in $a $b $c $d; do
            cp $f.j10 was
            "$jp10" upgrade $f.j10 > out 2> err ||
                is "$a $b $c $d: $f refused, and left alone" "" "$(cmp was $f.j10 2>&1)"
        done
        cat low.j10 mid.j10 side.j10 main.j10 | cmp -s - before && break
    done
    for f in $names; do
        is "$a $b $c $d: $f" "" "$(cmp first/$f.j10 $f.j10 2>&1)"
    done
done; done; done; done
;;
report)
# ---- jp10 asks

# asked NAME FILE WANT [FLAG]
asked() {
    "$jp10" asks $4 "$2" > out 2> err
    is "asks: $1" "0
$3" "$?
$(cat out err)"
}
cat > cat.j10 << 'END'
program cat
use print
use far

data    n : i64 = 4

functions
    start()
    uncalled()
        changes rax, rcx, rdx, rsi, rdi, r11
        asks    dup, read, getppid
    gone()
        returns never

code
function uncalled {
    regs rdx b : *u8

    lea n as *u8, b
    if ask read(3, b, 1) = 1 || 0 = ask dup(1) { ask dup(1) }
    asm asks getppid, read {
        nop
    }
    asm {
        nop
    }
}
function gone {
    loop {
        if n = 1 { asm {
            syscall
        } }
        ask getpid()
        if n = 3 { ask exit(1) } else { ask exit(2) }
    }
}
function start {
    call print("a")
    call used()
    if n = 1 { call gone() }
    call exit(0)
}
END
sed -i 's/^        if n = 1 { asm {$/        if n = 1 {\n        asm {/; s/^        } }$/        }\n        }/; s/    lea n as \*u8, b/    mov 0, b/' cat.j10
cat > far.j10 << 'END'
library far

functions
    public used()
        changes rax, rcx, r11
        asks    getpid
    public unused()
        changes rax, rcx, r11
        asks    getuid

code
function used {
    ask getpid()
    asm {
        nop ; syscall
    }
}
function unused {
    asm {
        syscall
    }
    ask getuid()
}
END
is "asks: the sample passes" "0" "$("$jp10" check cat.j10 2>&1 | grep -c ': error:')"
asked "each way" cat.j10 'dup 32: 2 in cat.j10
exit 60: 3 in cat.j10
getpid 39: 1 in cat.j10, 1 in far.j10
getppid 110: 1 in cat.j10
read 0: 2 in cat.j10
write 1: 1 in lib/print.j10
not seen: the asm block in cat.j10:31, which has a syscall and no asks
not seen: the asm block in far.j10:14, which has a syscall and no asks'
asked "each way, --check" cat.j10 'dup 32: 2 in cat.j10
exit 60: 3 in cat.j10, 1 in --check
getpid 39: 1 in cat.j10, 1 in far.j10
getppid 110: 1 in cat.j10
read 0: 2 in cat.j10
write 1: 1 in lib/print.j10, 2 in --check
not seen: the asm block in cat.j10:31, which has a syscall and no asks
not seen: the asm block in far.j10:14, which has a syscall and no asks' --check
asked "a library" far.j10 'getpid 39: 1 in far.j10
getuid 102: 1 in far.j10
not seen: the asm block in far.j10:14, which has a syscall and no asks
not seen: the asm block in far.j10:19, which has a syscall and no asks'
is "asks: nothing is written" "" "$(ls | grep -vx 'bad.j10\|.*\.j10\|.*\.want\|err\|out\|want\|src\|tmp\|trace\|said\|there')"
printf 'library empty\n\nfunctions\n    public f()\n\ncode\nfunction f {\n}\n' > empty.j10
asked "nothing at all" empty.j10 ''
printf 'program plain\n\nfunctions\n    start()\n\ncode\nfunction start { call exit(0) }\n' > plain.j10
asked "no tests" plain.j10 'exit 60: 1 in plain.j10' --check
# --check has a heap of its own
printf 'program heaped\nuse heap\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call heap_free(0)\n    call exit(0)\n}\n' > heaped.j10
"$jp10" asks heaped.j10 > out 2> err
"$jp10" asks --check heaped.j10 > out2 2>> err
is "asks: heap, and heap_check" "lib/heap.j10 lib/heap_check.j10 " "$(cat out out2 err | grep -o 'lib/[a-z_]*\.j10' | LC_ALL=C sort -u | tr '\n' ' ')"
is "asks: heap_check is in --check only" "0" "$(grep -c heap_check out)"
# With C: a call of exit is C's, in a library too, and an ask of it is refused
cat > withc.j10 << 'END'
program withc
use print
use cstd
use quit
use third

functions
    start()

code
function start {
    regs rax n : i32

    call print("a")
    call puts("b")
    mov getpagesize(), n
    if n = 2 { call leave() }
    if n = 3 { call exit(1) }
    ask exit_group(0)
}
END
printf 'library quit\n\nfunctions\n    public leave()\n        returns never\n\ncode\nfunction leave { call exit(3) }\n' > quit.j10
printf 'library third\n\nfunctions\n    public c getpagesize() returns i32\n' > third.j10
writes=$(grep -c '^[^#]*[^a-z_]write(' "$root/lib/print_c.j10")
asked "with C" withc.j10 "exit_group 231: 1 in withc.j10
write 1: $writes in lib/print_c.j10
not seen: what C asks for, in print, cstd and third
not seen: what C asks for before start and in exit"
asked "a library with C" third.j10 'not seen: what C asks for, in third
not seen: what C asks for before start and in exit'
asked "a library that ends the program" quit.j10 'exit 60: 1 in quit.j10'
sed '/getpagesize/d; /^use third/d' withc.j10 > two.j10
sed -i 's/^program withc/program two/; s/rax n : i32/rax n : i64/; s/    if n = 2/    mov 1, n\n    if n = 2/' two.j10
asked "with C, two" two.j10 "exit_group 231: 1 in two.j10
write 1: $writes in lib/print_c.j10
not seen: what C asks for, in print and cstd
not seen: what C asks for before start and in exit"
"$jp10" check bad.j10 2> want
"$jp10" asks bad.j10 > out 2> err
is "asks: a mistake" "1 $(cat want)" "$? $(cat out err)"
;;

project)
# Every ask becomes a call again, every asks line goes, and every _ too: the program
# as it was before ask.  jp10 upgrade then gives back the words of the file.
old() {
    awk '
    /^ *#/ { print; next }
    /^        asks  / { next }
    /^ *asm .*{$/ { print; if ($0 !~ /}/) block = 1; next }
    block { print; if ($0 ~ /^ *}/) block = 0; next }
    {
        gsub(/mov ask exit_group\(/, "call exit_group(")
        # mov ask f(...), _  is  call f(...)
        while (match($0, /mov ask [a-z_0-9]+\(/)) {
            at = RSTART; i = RSTART + RLENGTH; depth = 1; text = 0
            while (depth > 0 && i <= length($0)) {
                c = substr($0, i, 1)
                if (text) { if (c == "\\") i++; else if (c == "\"") text = 0 }
                else if (c == "\"") text = 1
                else if (c == "(") depth++
                else if (c == ")") depth--
                i++
            }
            rest = substr($0, i)
            if (rest ~ /^, _( |$)/)
                $0 = substr($0, 1, at - 1) "call " substr($0, at + 8, i - at - 8) substr(rest, 4)
            else
                $0 = substr($0, 1, at - 1) "mov " substr($0, at + 8)
        }
        while (match($0, /return ask [a-z_0-9]+\(/)) $0 = substr($0, 1, RSTART + 6) substr($0, RSTART + 11)
        while (match($0, /(if|=|<|>|&&|\|\||\() ?ask [a-z_0-9]+\(/)) {
            word = substr($0, RSTART, RLENGTH)
            sub(/ask /, "", word)
            $0 = substr($0, 1, RSTART - 1) word substr($0, RSTART + RLENGTH)
        }
        while (match($0, /(^|[ {])ask [a-z_0-9]+\(/)) {
            k = substr($0, RSTART, 1) == "a" ? RSTART : RSTART + 1
            $0 = substr($0, 1, k - 1) "call " substr($0, k + 4)
        }
        print
    }' "$1"
}
# The words of a file, without what upgrade writes and what it cannot
same_words() { old "$1" | sed 's/  *#.*//; s/  *$//'; }
changed=0
UPGRADE_ROUNDS=20       # (they take far less than the 5 minutes of "never-done" in tests/sabotage.sh)
while read -r folder also; do
    rm -rf w
    mkdir w
    for file in "$root/$folder"/*.j10 $(for a in $also; do echo "$root/$a"/*.j10; done); do
        case $file in */syscalls.j10 | */sdl2.j10 | */gtk3.j10) continue ;; esac
        name=${file##*/}
        case $folder in lib) ;; *) old "$file" > "w/$name" ;; esac
    done
    if [ "$folder" = lib ]; then
        # one at a time, so that it uses the others as they are
        for file in "$root"/lib/*.j10; do
            name=${file##*/}
            grep -q '^        asks ' "$file" || continue
            rm -rf w; mkdir w
            old "$file" > "w/$name"
            (cd w && "$jp10" upgrade "$name") > out 2> err
            is "$folder/$name" "0" "$?$(head -2 err)"
            (cd w && "$jp10" check "$name") > out 2> err
            is "$folder/$name: passes" "0" "$?$(grep ': error:' err)"
            old "$file" > 1; old "w/$name" > 2
            is "$folder/$name: the words" "" "$(diff 1 2 | head -4)"
            is "$folder/$name: the names" "$(sed -n 's/^        asks  *//p' "$file" | tr -d ' ' | tr ',' '\n' | sort | uniq -c)" "$(sed -n 's/^        asks  *//p' "w/$name" | tr -d ' ' | tr ',' '\n' | sort | uniq -c)"
            changed=$((changed + 1))
        done
        continue
    fi
    # libraries first, until none is changed
    more=1
    rounds=0
    while [ $more = 1 ]; do
        more=0
        rounds=$((rounds + 1))
        if [ $rounds -gt $UPGRADE_ROUNDS ]; then
            echo "$folder: jp10 upgrade still changes something after $UPGRADE_ROUNDS rounds"
            exit 1
        fi
        for name in $(cd w && grep -l '^library ' *.j10) $(cd w && grep -l '^program ' *.j10); do
            (cd w && "$jp10" upgrade "$name") > out 2> err
            if [ $? != 0 ]; then
                # a library that is not upgraded yet
                grep -q 'which is not in its asks\|is a system call, and call is for functions\|is not in the asks of' err || is "$folder/$name" "" "$(cat err)"
                [ -s err ] && stuck="$folder/$name: $(head -1 err)"
                continue
            fi
            tail -1 out | grep -q ': nothing to change$' || { more=1; changed=$((changed + 1)); }
        done
    done
    for name in $(cd w && ls *.j10); do
        file=$root/$folder/$name
        [ -f "$file" ] || continue
        (cd w && "$jp10" check "$name") > out 2> err
        now=$?
        is "$folder/$name: passes" "$(cd "$root/$folder"; [ -z "$also" ] || exit; "$jp10" check "$name" > /dev/null 2>&1; echo $?)" "$([ -n "$also" ] || echo $now)"
        [ -z "$also" ] || is "$folder/$name: passes, with others" "0" "$now$(grep ': error:' err)"
        old "$file" > 1; old "w/$name" > 2
        is "$folder/$name: the words" "" "$(diff 1 2 | head -4)"
    done
done << 'END'
lib
apps/jpterm
games/lightwall
tests/jpterm apps/jpterm
docs/examples
tests
END
[ $changed -ge 25 ] || is "files that were changed" "25 or more" "$changed"
;;

counts)
mkdir bin
printf '#!/bin/sh\nfor a; do case $a in *.s) cp "$a" "$AS_SAVE" ;; esac; done\nexit 1\n' > bin/as
chmod +x bin/as
lists=0
for f in $(cd "$root" && grep -l '^program ' tests/*.j10 docs/examples/*.j10 apps/jpterm/*.j10 apps/mdedit/*.j10 games/lightwall/*.j10 tests/ask/*.j10); do
    for flag in "" --check; do
        rm -f new.s
        (cd "$root/${f%/*}" && AS_SAVE=$t/new.s PATH="$t/bin:$PATH" "$jp10" build $flag "${f##*/}") > /dev/null 2>&1
        [ -s new.s ] || continue
        (cd "$root/${f%/*}" && "$jp10" asks $flag "${f##*/}") > asks 2> err
        is "$f $flag" "0" "$?$(cat err)"
        ! grep -q '^not seen' asks || continue
        # The number goes into eax before the syscall.
        awk '/movl[ \t]+\$[0-9]+, *%eax/ { s = $0; sub(/^[^$]*\$/, "", s); sub(/,.*/, "", s); no = s } /^[ \t]*syscall/ { c[no]++ } END { for (i in c) print i, c[i] }' new.s | sort > 1
        sed 's/ in [^ ]*,\{0,1\}//g; s/^[a-z_0-9]* \([0-9]*\):/\1/' asks | awk '{ k = 0; for (i = 2; i <= NF; i++) k += $i; print $1, k }' | sort > 2
        lists=$((lists + 1))
        is "the syscalls of $f $flag" "$(cat 1)" "$(cat 2)"
    done
done
[ $lists -ge 60 ] || is "programs" "60 or more" "$lists"
# What it asks for when it runs is in the list.
if command -v strace > /dev/null; then
    cp "$root/tests/ask/ask.j10" p.j10
    cp "$root/tests/ask/ask.j10" input
    for flag in "" --check; do
        "$jp10" build $flag p.j10 > out 2> err
        strace -qq -f -o trace ./p > /dev/null 2>&1
        "$jp10" asks $flag p.j10 | sed 's/ .*//' | sort > 1
        # (execve is what starts it)
        sed -n 's/^[0-9]* *\([a-z_0-9]*\)(.*/\1/p' trace | sed 1d | sort -u > 2
        is "asked for, and not in the list $flag" "" "$(comm -13 1 2)"
        [ $(wc -l < 2) -ge 8 ] || is "system calls when it runs" "8 or more" "$(wc -l < 2)"
    done
fi
;;

*) echo "no part $part"; exit 2 ;;
esac
[ $failed = 0 ]

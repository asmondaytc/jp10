#!/bin/sh
# self/gtest.sh - jp10 upgrade and jp10 asks, behind the switch of ask.
#
#   sh self/gtest.sh [TRANSLATOR]
#   JP10_PART="0 4" sh self/gtest.sh
#
# ./jp10 does not have them yet, so what they say is written down here, from
# docs/papers/ask.md.  Then a copy of the project is upgraded, its libraries first:
# the text is the same but for ask and the new lines, each line that upgrade prints
# is in the file, the assembly is the same, and jp10 asks counts the syscalls that are
# in it.  Part 0 has the small files too.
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
part=${JP10_PART:-0 1}
parts=${part#* }
part=${part% *}
unset JP10_TEST_BUILD JP10_ASK JP10_CALLTEST JP10_ELSEIF JP10_TRAP JP10_NOTES JP10_VALS

t=$(mktemp -d "$TMPDIR/g.XXXXXX") || exit 2
trap 'chmod -R u+w "$t"; rm -rf "$t"' EXIT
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
on() { JP10_ASK=1 JP10_CALLTEST=1 JP10_ELSEIF=1 JP10_TRAP=1 JP10_VALS=1 "$@"; }

# ---- Small files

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
    on $5 "$tr" upgrade "$2" > out 2> err
    is "$1: status" "$3" "$?"
    is "$1: said" "$4" "$(cat out err)"
    is "$1: the file" "" "$(diff "$2.want" "$2" 2>&1)"
}
# again NAME FILE: it passes, and a second run changes nothing
again() {
    on "$tr" check "$2" > out 2> err
    is "$1: passes" "0" "$?$(grep ': error:' err)"
    up "$1: again" "$2" 0 "$2: nothing to change"
}

small() {
mkdir "$t/s" && cd "$t/s" || exit 2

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
    @call exit(0)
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
count.j10:69: call exit(...) is now ask exit(...)
count.j10: 15 calls are ask now, and 2 functions have a new asks line'
again "every form" count.j10

# One of each, and the two alone
two one.j10 << 'END'
program one

functions
    start()

code
function start { @call exit(0) }
END
up "one call" one.j10 0 'one.j10:7: call exit(...) is now ask exit(...)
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
    @call exit(0)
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
ends.j10:19: call exit(...) is now ask exit(...)
ends.j10: 3 calls are ask now, and 2 functions have a new asks line'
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
    @call exit(0)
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
on "$tr" check names.j10 > out 2> err
is "a library that asks: the program" "names.j10:15: error: f calls getuid, which asks for getpid, but getpid is not in the asks of f" "$(grep ': error:' err)"
up "names" names.j10 0 'names.j10:11: new line: asks    dup, getpid, getppid
names.j10:18: if dup(...) is now if ask dup(...)
names.j10:23: call exit(...) is now ask exit(...)
names.j10: 2 calls are ask now, and 1 function has a new asks line'
again "names" names.j10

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
on "$tr" check bad.j10 2> want
held "a mistake in a call" bad.j10 1 "$(cat want)"
printf 'program bad\nuse nolist\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call f()\n    call exit(0)\n}\n' > bad.j10
printf 'library nolist\n\nfunctions\n    public f()\n        changes rax, rcx, r11\n\ncode\nfunction f { ask getpid() }\n' > nolist.j10
held "a mistake in a library" bad.j10 1 'nolist.j10:8: error: f asks for getpid, which is not in its asks
    Add a line to f: asks getpid'
on "$tr" upgrade none.j10 > out 2> err
is "no file" "1 jp10: error: cannot open none.j10
    Check the file name and that you can read it." "$? $(cat out err)"
bad_write='jp10: error: cannot write one.j10
    Check that you can write to that folder.'
sed 's/ask exit/call exit/' one.j10.want > one.j10
if [ "$(id -u)" != 0 ]; then
    chmod a-w one.j10
    held "a file for reading only" one.j10 1 "$bad_write"
    chmod u+w one.j10
    chmod a-w .
    on "$tr" upgrade one.j10 > ../out 2> ../err
    status=$?
    chmod u+w .
    is "a folder for reading only" "1 $bad_write call" "$status $(cat ../out ../err) $(grep -o '[a-z]* exit' one.j10 | cut -d' ' -f1)"
fi
# a disk that is full, near enough: no file may have more than 0 bytes
(trap '' XFSZ; ulimit -f 0; on "$tr" upgrade one.j10 2>&1 > /dev/null | cat > /dev/null; on "$tr" upgrade one.j10 2>&1 | cat) | cat > said
is "no room" "$bad_write call" "$(cat said) $(grep -o '[a-z]* exit' one.j10 | cut -d' ' -f1)"
is "no room: nothing is left behind" "" "$(find . -name '.jp10-*')"
# The check of the new text goes wrong: the process that does it is killed
if command -v strace > /dev/null; then
    held "a new text that does not pass" one.j10 1 'jp10: error: one.j10 would not pass the check any more, so it was not changed
    This is a bug in jp10.' "strace -qq -f -o trace -e inject=dup2:signal=KILL"
fi

# A link stays one, and the file it leads to is changed and keeps its permissions
mkdir there
sed 's/ask exit/call exit/' one.j10.want > there/real.j10
chmod 640 there/real.j10
ln -s there/real.j10 link.j10
on "$tr" upgrade link.j10 > out 2> err
is "a link" "0 there/real.j10 640 ask" "$? $(readlink link.j10) $(stat -c %a there/real.j10) $(grep -o '[a-z]* exit' there/real.j10 | cut -d' ' -f1)"
is "a link: said" 'link.j10:7: call exit(...) is now ask exit(...)
link.j10: 1 call is ask now' "$(cat out err)"
if command -v strace > /dev/null; then
    sed 's/ask exit/call exit/' one.j10.want > one.j10
    JP10_ASK=1 strace -o trace -e trace=fsync,rename,renameat,renameat2,write "$tr" upgrade one.j10 > /dev/null 2>&1
    is "written, renamed, and then said" "fsync rename fsync write" "$(sed -n 's/^\([a-z][a-z]*\).*/\1/p' trace | awk '/fsync/ { on = 1 } on' | tr '\n' ' ' | sed 's/ $//')"
fi
is "nothing is left behind" "" "$(find . -name '.jp10-*')"

# The command line
on "$tr" upgrade --check one.j10 > out 2> err
is "upgrade --check" "1 jp10: error: --check works with build, run, asm and asks, not upgrade
    Write it as: jp10 build --check FILE" "$? $(cat out err)"
on "$tr" check --check one.j10 > out 2> err
is "check --check" "1 jp10: error: --check works with build, run, asm and asks, not check
    Write it as: jp10 build --check FILE" "$? $(cat out err)"
"$tr" check --check one.j10 > out 2> err
is "check --check, with the switch off" "jp10: error: --check works with build, run and asm, not check" "$(cat out err | head -n 1)"
JP10_ASK=1 JP10_NOTES=1 "$tr" > out 2> err
is "the usage" "       jp10 notes
       jp10 upgrade FILE                       write ask for the system calls in it
       jp10 asks [--check] FILE                all a program may ask the kernel for" "$(cat out err | grep -A2 'jp10 notes' | sed 's/\(jp10 notes\).*/\1/')"
"$tr" > out 2> err
is "the usage, with the switch off" "0" "$(cat out err | grep -c 'upgrade\|asks')"
for words in upgrade asks "upgrade a b" "asks a b" "asks --check a b"; do
    on "$tr" $words > out 2> err
    is "usage: $words" "$(on "$tr" 2>&1)" "$(cat out err)"
done
"$tr" upgrade one.j10 > out 2> err
is "upgrade, with the switch off" "$("$tr" 2>&1)" "$(cat out err)"

# ---- jp10 asks

# asked NAME FILE WANT [FLAG]
asked() {
    on "$tr" asks $4 "$2" > out 2> err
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
    if ask read(3, b, 1) = 1 || 0 = dup(1) { call dup(1) }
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
        call getpid()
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
is "asks: the sample passes" "0" "$(on "$tr" check cat.j10 2>&1 | grep -c ': error:')"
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
on "$tr" asks heaped.j10 > out 2> err
on "$tr" asks --check heaped.j10 > out2 2>> err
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
on "$tr" check bad.j10 2> want
on "$tr" asks bad.j10 > out 2> err
is "asks: a mistake" "1 $(cat want)" "$? $(cat out err)"
}

# ---- The project, in a copy of it with a checker of its own

# up_all FILE ...: each one is upgraded.  It keeps what was said, and says how many
# files were changed.
up_all() {
    changed=0
    for f; do
        cp "$f" "$t/before"
        on "$t/ck/check" upgrade "$f" > "$t/up.out" 2> "$t/up.err"
        status=$?
        n=$((n + 1))
        if [ "$status" != 0 ]; then
            # a file with a mistake: the check says the same, and it stays as it is
            on "$t/ck/check" check "$f" 2>&1 > /dev/null | tail -n "$(wc -l < "$t/up.err")" > "$t/err"
            [ "$status" = 1 ] && [ ! -s "$t/up.out" ] && cmp -s "$t/err" "$t/up.err" && cmp -s "$f" "$t/before" || { echo "FAIL $f"; head -n 3 "$t/up.err"; fail "$f"; }
            continue
        fi
        cat "$t/up.out" >> "$t/said"
        tail -n 1 "$t/up.out" | grep -q ': nothing to change$' || changed=$((changed + 1))
        [ ! -s "$t/up.err" ] || { echo "FAIL $f: it said something"; fail "$f"; }
    done
}
# The words of a file but for call and ask, and for asks lines
words() { sed 's/\(^\|[^a-z_]\)\(ask\|call\)[ 	][ 	]*\([a-z_0-9]*[ 	]*(\)/\1\3/g; /^[ 	]*asks  /d' "$1"; }
# The instructions and the data of a .s: nothing about lines, and no paths
bare() { sed '/^\t\.section\t\.jplmap/,/^\t\.section\t\.note/d; /^\t\.loc/d; /^\t\.file/d; /^\.Ljp10_map/d; s/"[^"]*\/lib\//"lib\//; s/:[0-9]*: check/: check/' "$1"; }

project() {
mkdir "$t/p" "$t/ck" "$t/old"
cd "$root" || exit 2
for f in $(find -H lib self apps games bench docs tests learn -name '*.j10' -not -path 'self/scratch/*' -not -path 'tests/errors/*' -not -path 'tests/out/*' -not -path 'self/where.j10' | sort); do
    mkdir -p "$t/p/${f%/*}"
    cp "$f" "$t/p/$f"
done
cp "$(dirname "$tr")"/*.j10 "$t/ck/"
for folder in ck p/self; do
    printf 'library where\n\ntext    public lib_dir  = "%s/p/lib/"\n' "$t" > "$t/$folder/where.j10"
    grep '^        public' self/where.j10 >> "$t/$folder/where.j10"
done
./jp10 build "$t/ck/check.j10" > "$t/out" 2> "$t/err"
is "a checker for the copy" "0" "$?$(cat "$t/err")"
cp -r "$t/p/." "$t/old/"
cd "$t/p" || exit 2
: > "$t/said"
mkdir "$t/bin"
printf '#!/bin/sh\nfor a; do case $a in *.s) cp "$a" "$AS_SAVE" ;; esac; done\nexit 1\n' > "$t/bin/as"
chmod +x "$t/bin/as"

# Libraries first, until none is changed any more
all=$(find lib -name '*.j10'; find . -name '*.j10' | sed 's/^\.\///' | grep -v '^lib/' | sort)
# The libraries of mdedit take a while: the last part has those, with its programs, and
# the others are for the rest.
if [ "$parts" -gt 1 ]; then
    if [ "$part" = $((parts - 1)) ]; then
        all=$(echo "$all" | grep '^lib/\|mdedit')
        shares=1
        share=0
    else
        all=$(echo "$all" | grep -v mdedit)
        shares=$((parts - 1))
        share=$part
    fi
else
    shares=1
    share=0
fi
libs=$(grep -l '^library' $all)
up_all $libs
is "libraries are changed" "yes" "$([ $changed -gt 5 ] && echo yes)"
while [ $changed != 0 ]; do up_all $libs; done
# The programs of this part, the largest ones spread
progs=$(grep -L '^library' $all | xargs ls -S | awk -v K="$share" -v N="$shares" '(NR - 1) % N == K')
up_all $progs
first=$changed
up_all $progs
is "a second run" "0" "$changed"
echo "upgrade-changed $first"

# The text, and what was said about it
for f in $libs $progs; do
    n=$((n + 1))
    words "$t/old/$f" > "$t/1"
    words "$f" | cmp -s - "$t/1" || { echo "FAIL the text of $f"; words "$f" | diff "$t/1" - | head -n 5; fail "$f"; }
done
n=$((n + 1))
awk -v FS=: '
    { file = $1; line = $2; what = substr($0, length(file) + length(line) + 4) }
    line !~ /^[0-9]+$/ { next }
    {
        if (file != now) { if (now) close(now); now = file; delete has; k = 0; while ((getline l < file) > 0) has[++k] = l }
        if (sub(/^new line: /, "", what)) { l = has[line]; sub(/^[ \t]+/, "", l); ok = l == what }
        else { sub(/^.* is now (if )?/, "", what); sub(/\.\.\.\)$/, "", what); l = has[line]; gsub(/[ \t]+/, " ", l); ok = index(l, what) || index(l, substr(what, 1, length(what) - 1) " (") }
        if (!ok) { print file ":" line ": " what " / " has[line]; bad = 1 }
    }
    END { exit bad }' "$t/said" > "$t/out" || { echo "FAIL a line that was printed"; head -n 5 "$t/out"; fail said; }

# The assembly, and jp10 asks against the syscalls in it
built=0
lists=0
for f in $progs; do
    for flag in "" --check; do
        rm -f "$t/new.s" "$t/old.s"
        (cd "${f%/*}" && AS_SAVE="$t/new.s" PATH="$t/bin:$PATH" on "$t/ck/check" build $flag "${f##*/}") > /dev/null 2>&1
        [ -s "$t/new.s" ] || continue
        (cd "$t/old/${f%/*}" && AS_SAVE="$t/old.s" PATH="$t/bin:$PATH" on "$tr" build $flag "${f##*/}") > /dev/null 2>&1
        built=$((built + 1))
        n=$((n + 1))
        bare "$t/old.s" > "$t/1"
        bare "$t/new.s" | cmp -s - "$t/1" || { echo "FAIL the .s of $f $flag"; bare "$t/new.s" | diff "$t/1" - | head -n 5; fail "$f"; }
        (cd "${f%/*}" && on "$t/ck/check" asks $flag "${f##*/}") > "$t/asks" 2> "$t/err"
        is "asks: $f $flag" "0" "$?$(cat "$t/err")"
        ! grep -q '^not seen' "$t/asks" || continue
        # The number goes into eax before the syscall.
        awk '/movl[ \t]+\$[0-9]+, *%eax/ { s = $0; sub(/^[^$]*\$/, "", s); sub(/,.*/, "", s); no = s } /^[ \t]*syscall/ { c[no]++ } END { for (i in c) print i, c[i] }' "$t/new.s" | sort > "$t/1"
        sed 's/ in [^ ]*,\{0,1\}//g; s/^[a-z_0-9]* \([0-9]*\):/\1/' "$t/asks" | awk '{ k = 0; for (i = 2; i <= NF; i++) k += $i; print $1, k }' | sort > "$t/2"
        lists=$((lists + 1))
        is "asks: the syscalls of $f $flag" "$(cat "$t/1")" "$(cat "$t/2")"
    done
done
echo "upgrade-built $built"
echo "asks-lists $lists"
}

[ "$part" != 0 ] || (small && echo "$n $failed" > "$t/counts") || exit 1
if [ -f "$t/counts" ]; then read -r n failed < "$t/counts"; fi
project
echo "upgrade-cases $n"
echo "upgrade-failed $failed"
[ "$failed" -eq 0 ]

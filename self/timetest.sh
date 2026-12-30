#!/bin/sh
# self/timetest.sh - jp10 time, the command.
#
#   sh self/timetest.sh [TRANSLATOR]
#
# Programs whose time is known, run for real; what the program itself sees; what is said
# when Linux refuses something; and a report that cannot be written.  What it has in common
# with jp10 run, the guardian, signals and the terminal, is part time of self/jtest.sh.  The
# paper is docs/papers/profiler.md.  self/broken.sh gives a TRANSLATOR to try.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch"
J=$PWD/${1:-self/check}
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
unset JP10_TEST_BUILD JP10_NO_GUARD
make -s tests/tools/stopat || exit 2
STOPAT=$PWD/tests/tools/stopat
C=$PWD/jp10-seed
t=$(mktemp -d "$TMPDIR/time.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
mkdir "$t/tmp"
export TMPDIR="$t/tmp"
fail=0
n=0
. self/skip.sh
is() {      # WHAT WANT GOT
    n=$((n + 1))
    [ "$2" != "$3" ] || return 0
    fail=$((fail + 1))
    printf 'FAIL %s\n    wanted: %s\n    got:    %s\n' "$1" "$2" "$3"
    [ -z "${DTEST_FIRST:-}" ] || exit 1
}
ends() {
    echo "times $n"
    echo "skipped $skipped"
    [ "$fail" -eq 0 ]
    exit
}
ROOT=$PWD
cd "$t" || exit 2

# ---- programs ----
cat > good.j10 << 'END'
program good
use print

functions
    start()

code
function start {
    call print("it runs\n")
    call exit(5)
}
END
# k says itself how many ns each of its two functions took, by the clock.
cat > k.j10 << 'END'
program k
use print

functions
    start()
    one()
        returns rax s: i64
        changes rcx
    slow()
        returns rax x: u64
        changes rcx, rdx, rsi
    now()
        returns rax ns: i64
        changes rcx, rsi, rdi, r11
        asks    clock_gettime

code
function now {
    regs  rsi t : *i64
    stack time : i64[2]

    lea time, t
    mov ask clock_gettime(2, t), _
    mov time[0], ns
    imul 1000000000, ns
    add time[1], ns
}

function one {
    regs  rcx n : i64

    mov 700000000, n
    mov 0, s
    loop {
        add 1, s
        dec n
    } jne
}

function slow {
    regs  rcx n : i64
          rdx r : u64
          rsi b : u64

    mov 40000000, n
    mov 7, b
    loop crawl {
        mov 0xFFFFFFFF1234567, x
        div b, x -> x, r
        dec n
    } jne
}

function start {
    regs  rbx a : i64
          r12 b : i64
          rax v : i64
          rax u : u64

    mov now(), a
    mov one(), v
    mov now(), v
    mov v, b
    sub a, v
    mov v, a
    mov slow(), u
    mov now(), v
    sub b, v
    call print(a, " ", v, "\n")
    call exit(0)
}
END

sed 's/^functions$/data    zeros : reads *u8 = "\/dev\/zero"\n\nbuffers\n    ch : u8[8]\n\nfunctions/' > asks.j10 << 'END'
program asks
use print

functions
    start()

code
function start {
    regs  r12 n  : i64
          rbx fd : i32
          rdi f  : i32
          rax r  : i64
          rax ns : i64
          rsi t  : *i64
    stack time : i64[2]

    mov ask open(zeros, 0), fd
    if fd < 0 { call exit(1) }
    mov 6000000, n
    loop {
        mov fd, f
        mov ask read(f, ch, 1), r
        if r != 1 { call exit(2) }
        dec n
    } jne
    lea time, t                        # what it worked, by the clock for that
    mov ask clock_gettime(2, t), _
    mov time[0], ns
    imul 1000000000, ns
    add time[1], ns
    call print(ns, "\n")
    call exit(0)
}
END
# The same with 400,000 reads of 262,144 bytes: nearly all of its time is Linux's, 1.6 s of
# 1.7.  Of asks it is 0.6 to 1.1 s, as Linux counts the way into a call as the program's.
sed 's/^program asks$/program seconds/; s/ch : u8\[8\]/ch : u8[262144]/; s/read(f, ch, 1), r/read(f, ch, 262144), r/; s/if r != 1 /if r != 262144 /; s/mov 6000000, n/mov 400000, n/' asks.j10 > seconds.j10
cat > sleeps.j10 << 'END'
program sleeps

functions
    start()

code
function start {
    mov ask poll(0, 0, 500), _
    call exit(0)
}
END
# starts works for 0.4 s, and its child for 1.5 s, as the clock of each says; the child prints first.
cat > starts.j10 << 'END'
program starts
use print

data    zeros : reads *u8 = "/dev/zero"

buffers
    room : u8[262144]

functions
    start()
    worked()
        returns rax ns: i64
        changes rcx, rsi, rdi, r11
        asks    clock_gettime
    copies()
        changes rax, rcx, rdx, rsi, rdi, r8-r11, room
        uses    zeros
        asks    open, read, clock_gettime
    counts()
        changes rax, rcx, rsi, rdi, r11
        asks    clock_gettime

code
function worked {
    regs  rsi t : *i64
    stack time : i64[2]

    lea time, t
    mov ask clock_gettime(2, t), _
    mov time[0], ns
    imul 1000000000, ns
    add time[1], ns
}

function copies {
    regs  rbx fd   : i32
          rdi file : i32
          rax got  : i64

    preserve rbx {
        mov ask open(zeros, 0), fd
        loop {
            mov fd, file
            mov ask read(file, room, 262144), got
            if got != 262144 { call exit(2) }
            mov worked(), got
            if got >= 1500000000 { break }
        }
    }
}

function counts {
    regs  rcx left : i64
          rax ns   : i64

    loop {
        mov 1000000, left
        loop {
            dec left
        } jne
        mov worked(), ns
        if ns >= 400000000 { break }
    }
}

function start {
    regs  rax child : i32
          rax ns    : i64

    mov ask fork(), child
    if child < 0 { call exit(1) }
    if child = 0 {
        call copies()
        mov worked(), ns
        call print(ns, "\n")
        call exit(0)
    }
    mov ask wait4(child, 0, 0, 0), _
    call counts()
    mov worked(), ns
    call print(ns, "\n")
    call exit(0)
}
END
# The child of orphan has worked when it closes the pipe, and no one waits for it.
cat > orphan.j10 << 'END'
program orphan

buffers
    ends : i32[2]
    byte : u8[8]

functions
    start()

code
function start {
    regs  rax child : i32
          rdi file  : i32
          rcx left  : i64

    mov ask pipe2(ends, 0), child
    if child < 0 { call exit(1) }
    mov ask fork(), child
    if child < 0 { call exit(1) }
    if child = 0 {
        mov 300000000, left
        loop {
            dec left
        } jne
        call exit(0)
    }
    mov ends[1], file
    mov ask close(file), _
    mov ends[0], file
    mov ask read(file, byte, 1), _     # 0, when the child is at its end
    call exit(0)
}
END
mkdir part
cat > part/busy.j10 << 'END'
library busy

functions
    public turn(rdi n: i64)
        returns rax s: i64
        changes rdi

code
function turn {
    mov 0, s
    loop {
        add 3, s
        dec n
    } jne
}
END
cp part/busy.j10 busy.j10
cat > uses.j10 << 'END'
program uses
use busy

functions
    start()

code
function start {
    regs  rax s : i64

    mov turn(400000000), s
    if s = 0 { call exit(1) }
    call exit(0)
}
END
cat > usesc.j10 << 'END'
program usesc
use cstd

buffers
    line : u8[4000]

functions
    start()

code
function start {
    regs  rbx n : i64
          rax s : u64
          rax p : *u8

    mov memset(line, 'a', 3999), p
    if p = 0 { call exit(1) }
    mov 3000000, n
    loop {
        mov strlen(line), s
        if s != 3999 { call exit(1) }
        dec n
    } jne
    call exit(0)
}
END
# fills maps a piece of itself 20,000 times, and Linux writes each down: more than the ring
# holds.  It waits for a line before that, and again before it works on.
cat > fills.j10 << 'END'
program fills
use print

data    me : reads *u8 = "fills"

buffers
    ch : u8[8]

functions
    start()

code
function start {
    regs  rbx n  : i64
          r12 fd : i32
          rax p  : i64
          rdi at : *u8
          r8  f  : i32
          rcx k  : i64
          rax x  : u64
          rdx r  : u64
          rsi b  : u64

    mov ask read(0, ch, 1), _
    mov ask open(me, 0), fd
    if fd < 0 { call exit(1) }
    mov 20000, n
    loop {
        mov fd, f
        mov ask mmap(0, 4096, 5, 2, f, 0), p
        if p < 0 { call exit(2) }
        mov p as *u8, at
        mov ask munmap(at, 4096), _
        dec n
    } jne
    call print("full\n")
    mov ask read(0, ch, 1), _
    mov 5000000, k
    mov 7, b
    loop {
        mov 0xFFFFFFFF1234567, x
        div b, x -> x, r
        dec k
    } jne
    call exit(0)
}
END
cp "$ROOT/tests/tac.j10" "$ROOT/tests/wc.j10" .
cat > warn.j10 << 'END'
program warn
use print

functions
    start()

code
function start {
    regs  rbx x : i64

    mov 1, x
    mov 2, x
    call print("it runs\n")
    ask getpid()
    call exit(5)
}
END
# args says what it was given, a line each, and what it reads.
cat > args.j10 << 'END'
program args
use print

buffers
    room : u8[256]

functions
    start(r14 argc: i64, r15 argv: **u8)

code
function start {
    regs  rbx k   : i64
          rax c   : *u8
          rax got : i64
          rdi e   : i32

    mov 1, k
    loop {
        if k >= argc { break }
        mov argv[k], c
        call print("[", c, "]\n")
        inc k
    }
    mov ask read(0, room, 255), got
    if got > 0 { call print("read ", got, "\n") }
    fit k, e
    je { trap }
    call exit(e)
}
END
for one in good k asks seconds sleeps uses usesc fills warn args; do
    "$C" check $one.j10 > said 2>&1
    s=$?
    is "$one.j10 is right" "0 " "$s $(grep ": error" said)"
done

# ---- wrong use, what is no program, and the usage ----
usage=$("$J" 2>&1)
is "jp10 time without a file" "$usage
2" "$("$J" time 2>&1; echo $?)"
is "jp10 time with flags and no file: as build" "$("$J" build --check 2>&1; echo $?)" "$("$J" time --all --check 2>&1; echo $?)"
# (the rest is that of ./jp10-seed: self/allowtest.sh)
is "the usage has its line, once" '       jp10 time FILE    build, run, and show where the time went, line by line' \
    "$(echo "$usage" | grep 'jp10 time')"
is "--check with another command" "jp10: error: --check works with build, run, asm, asks and time, not names" \
    "$("$J" names --check good.j10 2>&1 | head -n 1)"
for what in nosuch.j10 part/busy.j10; do
    is "jp10 time $what: as build" "$("$J" build $what 2>&1; echo $?)" "$("$J" time $what 2>&1; echo $?)"
done
sed 's/call print/call nosuch/' good.j10 > bad.j10
is "--check twice is a file, and no program" "jp10: error: --check does not end in .j10" "$("$J" time --check --check k.j10 2>&1 | head -n 1)"
is "a program with a mistake: as build" "$("$J" build bad.j10 2>&1; echo $?)" "$("$J" time bad.j10 2>&1; echo $?)"

# time WHAT.j10 ...: into out, err and status
time_it() { "$J" time "$@" > out 2> err; echo $? > status; }
# share PATTERN: the share of the first line of the report with it, in tenths; 0 without
share() { awk -v p="$1" 'index($0, p) { gsub(/[%.]/, "", $1); print $1 + 0; found = 1; exit } END { if (!found) print 0 }' err; }
# near WHAT GOT WANT OFF: all in tenths of a hundredth
near() {
    is "$1: $2 is within $4 of $3" yes "$([ $(($2 - $3)) -le "$4" ] && [ $(($3 - $2)) -le "$4" ] && echo yes)"
}

time_it good.j10
if grep -q 'perf_event_paranoid is\|does not let you take samples\|cannot take samples' err; then
    skip "jp10 time on real programs" "leave to count cycles: /proc/sys/kernel/perf_event_paranoid at most 1"
    ends
fi

# ---- known truths ----
time_it k.j10
is "k: its status" 0 "$(cat status)"
# (one line, and two times above 0: with nothing run, jp10 time could still end with 0)
ran=$(awk 'NF == 2 && $1 + 0 > 0 && $2 + 0 > 0 { good++ } END { print (good == 1 && NR == 1 ? "yes" : "no") }' out)
is "k: it ran, and gave its two times" yes "$ran"
read -r one slow < out
# Without them the shares below are compared with a half each, and the script goes on.
[ "$ran" = yes ] || { one=1; slow=1; }
want=$((1000 * one / (one + slow)))
near "k, the function one" "$(share '    one')" $want 50
near "k, the loop of one" "$(share '      loop one_loop1')" $want 50
near "k, the function slow" "$(share '    slow')" $((1000 - want)) 50
near "k, the loop of slow" "$(share '      loop crawl')" $((1000 - want)) 50
is "k: the shares of the file" yes "$([ "$(share '  k.j10')" -ge 980 ] && echo yes)"
is "k: the times are close to the clock's" yes "$(awk -v ns=$((one + slow)) 'NR == 1 && $4 >= ns / 1e9 - 0.02 && $4 < ns / 1e9 + 0.5 && $9 + 0 >= ns / 1e9 - 0.05 { print "yes" }' err)"

time_it asks.j10
is "asks: its status" 0 "$(cat status)"
is "asks: 80 of 100 are at the line that asks" yes "$([ "$(share 'mov ask read(f, ch, 1), r')" -ge 800 ] && echo yes)"
is "asks: most of it in Linux" yes "$(awk '/mov ask read/ { exit !($2 + 0 >= 70) }' err && echo yes)"
read -r own < out
is "asks: it worked for more than a second" yes "$([ "$own" -gt 1000000000 ] && echo yes)"
is "asks: the time it worked is its own, with that of Linux" yes "$(awk -v ns="$own" '/^asks ran/ { exit !($9 + 0 >= 0.95 * ns / 1e9 && $9 + 0 <= 1.05 * ns / 1e9 + 0.05) }' err && echo yes)"
is "asks: some at no known line, by that name" yes "$([ "$(share 'Linux, for no known line')" -ge 1 ] && echo yes)"

# More than a whole second in Linux, or nothing here sees those seconds left out.  The times
# are of all that this shell has run: jp10 has a tenth of a second there.
(time_it seconds.j10; times) > spent
is "seconds: its status" 0 "$(cat status)"
read -r own < out
is "seconds: more than one of them in Linux" yes "$(awk 'NR == 2 { split($2, part, /[ms]/); if (part[1] * 60 + part[2] >= 1.3) print "yes" }' spent)"
is "seconds: the time it worked has those in Linux" yes "$(awk -v ns="$own" '/^seconds ran/ { exit !($9 + 0 >= 0.95 * ns / 1e9 && $9 + 0 <= 1.05 * ns / 1e9 + 0.05) }' err && echo yes)"

time_it sleeps.j10
is "sleeps: it ran for half a second and worked for none" "sleeps ran for 0.5 worked for 0.0" "$(sed -n '1s/^\(sleeps ran for 0.5\)[0-9] seconds and \(worked for 0.0\).*/\1 \2/p' err)"
is "sleeps: nearly no samples" 1 "$(grep -c '^Only [0-9]* samples\{0,1\}: too few' err)"

# Its own time and that of a program it started: 0.4 s and 1.5 s, nearly all of it Linux's.
time_it starts.j10
is "starts: its status" 0 "$(cat status)"
{ read -r theirs; read -r own; } < out
is "starts: it gave both times" yes "$([ "${own:-0}" -gt 300000000 ] && [ "${theirs:-0}" -gt 1400000000 ] && echo yes)"
is "starts: its own time and the other's, each by itself" yes "$(awk -v own="${own:-0}" -v theirs="${theirs:-0}" '
    function near(said, ns) { return said >= 0.95 * ns / 1e9 - 0.02 && said <= 1.05 * ns / 1e9 + 0.05 }
    /^starts ran for .* worked for .*, and the programs it started for / { if (near($9 + 0, own) && near($16 + 0, theirs)) print "yes" }' err)"
# One that it does not wait for is not in the sum, and nothing is said.
time_it orphan.j10
is "orphan: nothing of a program it did not wait for" "0 1 0" "$(cat status) $(grep -c "^orphan ran for" err) $(grep -c "programs it started" err)"

time_it uses.j10
is "uses: the library's loop" yes "$([ "$(share '      loop turn_loop1')" -ge 950 ] && [ "$(share '  busy.j10')" -ge 950 ] && echo yes)"

time_it usesc.j10
is "usesc: C's library" "0 yes" "$(cat status) $([ "$(share 'libc.so.6')" -ge 900 ] && echo yes)"

time_it --check k.j10
is "--check is said" 1 "$(grep -c '^It was built with --check: the tests are in the times\.$' err)"
is "--all shows what has no share" "0 1" "$(grep -c 'program k' err) $("$J" time --all k.j10 2>&1 | grep -c 'program k')"
for how in "--all --check" "--check --all"; do
    # shellcheck disable=SC2086
    time_it $how k.j10
    is "$how" "0 1 1" "$(cat status) $(grep -c 'built with --check' err) $(grep -c 'program k' err)"
done
is "no notes are counted" 0 "$(grep -c '^[0-9]* notes\{0,1\}$' err)"
is "a flag twice is a file, and no program" "jp10: error: --all does not end in .j10" "$("$J" time --all --all k.j10 2>&1 | head -n 1)"

# ---- the program is left alone ----
# same WHAT ARGS...: output, input and status as under jp10 run
same() {
    what=$1
    shift
    printf 'some\ninput\n' | "$J" run "$@" > one 2> /dev/null
    s=$?
    printf 'some\ninput\n' | "$J" time "$@" > two 2> err
    is "$what: as under jp10 run" "$s $(cat one)" "$? $(cat two)"
    is "$what: and there is a report" 1 "$(grep -c ' samples\{0,1\}, one for each ' err)"
}
same "no arguments" args.j10
same "arguments" args.j10 a "b c" "" "it's" '$HOME' '"' '\' "$(printf 'two\nlines')" --all --check
same "one that fails" good.j10
same "tac" tac.j10
same "tac, of a file" tac.j10 k.j10
same "wc" wc.j10 k.j10
for sig in 9 11 15; do
    sed "s/^    call print.*/    regs  rdi me : i32\n          rax r : i32\n\n    mov ask getpid(), r\n    mov r, me\n    mov ask kill(me, $sig), _/" good.j10 > dies.j10
    same "ended by signal $sig" dies.j10
    is "ended by signal $sig: its status" $((128 + sig)) "$("$J" time dies.j10 > /dev/null 2>&1; echo $?)"
done
"$J" build good.j10 && mv good good.was && mv good.jplmap map.was
time_it good.j10
is "the program and its map are those of jp10 build" "same" "$(cmp good good.was && cmp good.jplmap map.was && echo same)"
is "nothing is left" "" "$(ls -A tmp; ls -d ./*.jplmap.* .jp10-* 2> /dev/null)"
is "in another folder, by its path" "1 0" "$(cd part && "$J" time ../args.j10 < /dev/null 2>&1 > /dev/null | grep -c '^args ran for') $(cd part && "$J" time ../k.j10 > /dev/null 2>&1; echo $?)"

# ---- what is refused ----
# said WHAT WANT: what came, without strace's own lines, and that nobody is left
said() { is "$1" "$2" "$(cat out err)
$(cat status)"; is "$1: nobody is left" "" "$(pgrep -f "^\./good" | while read -r id; do [ "$(readlink "/proc/$id/cwd")" != "$t" ] || echo "$id"; done)"; }
# (each within 20 seconds, as a child that waits for ever is a mistake too)
# The two mistakes after which something waits for ever are looked for in the calls first:
# the child closes its own end of the first pipe, or it would never hear that jp10 is gone;
# and when a poll comes back with nothing, jp10 looks by itself whether the program has ended.
if has strace "what would wait for ever"; then
    # (a line ends early, with <unfinished ...>, when two are in a call at once)
    strace -f -o trace -e trace=pipe2,fork,close,execve "$J" time good.j10 > out 2> err
    is "the child closes its own end of the pipe" 1 "$(awk '
        / pipe2\(\[/ { s = $0; sub(/.*\[[0-9]+, /, "", s); sub(/\].*/, "", s); if (!w) w = s }
        /execve\("\.\/good"/ { who = $1 }
        { line[++n] = $0; id[n] = $1 }
        END { for (i = 1; i <= n; i++) if (id[i] == who && line[i] ~ (" close\\(" w "[ )]")) k++; print k + 0 }' trace)"
    # (without the guardian, which has a poll of its own)
    JP10_NO_GUARD=1 strace -o trace -e trace=poll,wait4 -e inject=poll:retval=0:when=1 "$J" time good.j10 > out 2> err
    is "after a poll with nothing it looks by itself" yes "$(awk 'on && /^(poll|wait4)\(/ { if (/^wait4\(.*WNOHANG/) print "yes"; exit } /^poll.*INJECTED/ { on = 1 }' trace)"
    JP10_NO_GUARD=1 strace -o trace -e trace=wait4 -e inject=wait4:retval=0:when=3..5 "$J" time k.j10 > out 2> err
    is "it has not ended at three looks: a fourth, and its own time" "0 3 yes" "$? $(grep -c 'WNOHANG.*INJECTED' trace) $(awk '/^k ran/ && $9 + 0 > 0.1 && !/it started/ { print "yes" }' err)"
fi
# with INJECT ARGS...: jp10 itself (its child, as and ld are not looked at) is refused that
with() {
    inject=$1
    shift
    timeout -k 1 20 strace -o trace -e "trace=${inject%%:*}" -e "inject=$inject" "$J" time "$@" > out 2> err
    echo $? > status
    is "$inject: it came" yes "$(grep -q INJECTED trace && echo yes)"
}
level=$(cat /proc/sys/kernel/perf_event_paranoid)
if has strace "what jp10 time says when Linux refuses"; then
    for one in "EACCES Permission denied" "EPERM Operation not permitted"; do
        with "perf_event_open:error=${one%% *}" good.j10
        text=$(sed -n '1s/.*take samples: //p' err)
        said "samples are refused, ${one%% *}" "jp10: error: Linux does not let you take samples: $text
    Inside a container this is often forbidden.  Run it outside.
1"
        is "samples are refused, ${one%% *}: there is a reason" yes "$([ -n "$text" ] && echo yes)"
    done
    for one in ENOENT EINVAL EMFILE; do
        with "perf_event_open:error=$one" good.j10
        text=$(sed -n '1s/.*take samples: //p' err)
        said "samples cannot be taken, $one" "jp10: error: cannot take samples: $text
    This computer or its Linux cannot do it.  jp10 run runs the program without.
1"
    done
    with "perf_event_open:error=ENOENT:when=1" k.j10
    is "no cycles: by the clock, and it says so" 1 "$(grep -c 'one for each 0.25 ms' err)"
    with "perf_event_open:error=EACCES:when=1" k.j10
    is "not Linux's own time: it says so, with the number" 1 "$(grep -c "perf_event_paranoid is $level" err)"
    for k in 1 2; do
        with "pipe2:error=EMFILE:when=$k" good.j10
        said "pipe2 $k is refused" "jp10: error: could not run good
    Check that the file was built.
1"
    done
    with "fork:error=EAGAIN:when=2" good.j10
    said "fork is refused" "jp10: error: could not run good
    Check that the file was built.
1"
    # which of its own mmaps is the ring
    strace -o trace -e trace=mmap "$J" time good.j10 > out 2> err
    k=$(grep '^mmap' trace | grep -n '^mmap(NULL, 528384, ' | cut -d: -f1)
    with "mmap:error=EPERM:when=$k" good.j10
    text=$(sed -n '1s/.*for the samples: //p' err)
    said "the ring is refused" "jp10: error: cannot get memory for the samples: $text
    Another profiler may have taken what Linux allows.  Try again when it has ended.
1"
    strace -f -o trace -P ./good -e trace=execve -e inject=execve:error=ENOEXEC "$J" time good.j10 > out 2> err
    echo $? > status
    sed -i '/^strace: Requested path /d' err
    is "execve is refused: it came" 1 "$(grep -c INJECTED trace)"
    said "execve is refused" "jp10: error: could not run good
    Check that the file was built.
1"

    # Linux does not say that it has ended: jp10 time looks by itself.
    with "poll:retval=0" k.j10
    is "poll says nothing" "0 1" "$(cat status) $(grep -c '^k ran for' err)"

    # No memory, from the reading of the map on.  Before the ring is there nothing has run;
    # after it the program runs to its end, and there is no report.
    strace -o trace -e trace=mmap,open,openat "$J" time good.j10 > out 2> err
    first=$(sed '/good\.jplmap/,$d' trace | grep -c '^mmap')
    ring=$(grep '^mmap' trace | grep -n '^mmap(NULL, 528384, ' | cut -d: -f1)
    last=$(grep -c '^mmap' trace)
    is "memory is asked for before the ring, and after it" yes "$([ $((first + 1)) -lt "$ring" ] && [ "$ring" -lt "$last" ] && echo yes)"
    for m in $(seq $((first + 1)) "$last"); do
        [ "$m" != "$ring" ] || continue
        with "mmap:error=ENOMEM:when=$m" good.j10
        want=
        [ "$m" -lt "$ring" ] || want="it runs
"
        is "no memory at mmap $m, the ring is $ring" "${want}jp10: error: out of memory
    Close other programs and try again.
1" "$(cat out err status)"
    done

    # ---- by gdb: what no call of Linux can bring about ----
    if has gdb "no memory to count a sample, and memory that was used before"; then
        cat > count.gdb << 'END'
set pagination off
set confirm off
break add_sample
run
finish
set $rax = -12
printf "gives %d\n", $rax
delete
continue
END
        JP10_NO_GUARD=1 gdb -nx -batch -x count.gdb --args "$J" time k.j10 > said 2>&1
        is "no memory to count a sample" "1 1 0" "$(grep -c '^gives -12$' said) $(grep -c '^jp10: error: out of memory$' said) $(grep -c '^k ran for' said)"
        # Whether the report needs a new block depends on what the heap was used for before, so
        # the loop above may pass it by.  (self/reptest.sh has it write nothing without memory.)
        sed 's/^break add_sample$/break write_report/' count.gdb > report.gdb
        JP10_NO_GUARD=1 gdb -nx -batch -x report.gdb --args "$J" time good.j10 > said 2>&1
        is "no memory for the report" "1 1 1" "$(grep -c '^gives -12$' said) $(grep -c '^jp10: error: out of memory$' said) $(grep -c 'exited with code 01' said)"
        # The list of the program's words ends, whatever was in its memory.
        cat > words.gdb << 'END'
set pagination off
set confirm off
break 'time.start_it'
run
delete
break heap_alloc
continue
finish
set {long}($rax + 8) = 99
printf "was %d\n", {long}($rax + 8)
delete
continue
END
        JP10_NO_GUARD=1 gdb -nx -batch -x words.gdb --args "$J" time good.j10 > said 2>&1
        is "the list of words ends" "1 1 1" "$(grep -c '^was 99$' said) $(grep -c '^it runs$' said) $(grep -c '^good ran for' said)"
    fi

    # ---- the map: another's, half of one, and one of a later version ----
    # Reading it is held up for a moment, and in that it is changed.
    "$J" build k.j10
    cp k.jplmap other.map
    head -c 200 map.was > half.map
    sed '1s/.*/jplmap 2/' map.was > later.map
    sed 2d map.was > noid.map
    # changed NAME: with that map when it is read
    changed() {
        rm -f good good.jplmap
        strace -o trace -P good.jplmap -e trace=open,openat -e inject=open,openat:delay_enter=500000 "$J" time good.j10 > out 2> err &
        job=$!
        m=0
        until grep -q 'open' trace 2> /dev/null && [ -e good.jplmap ]; do
            m=$((m + 1))
            [ $m -lt 2000 ] || break
            sleep 0.01
        done
        cp "$1.map" new.map && mv new.map good.jplmap
        wait $job
        echo $? > status
    }
    # (the last digit of its ID is another)
    awk 'NR == 2 { d = substr($0, length($0)); sub(/.$/, d == "0" ? "1" : "0") } { print }' map.was > near.map
    for each in other near; do
    changed $each
    said "the map of another program, $each" "jp10: error: good.jplmap is not the line map of good
    Something else built it at the same time.  Try again.
1"
    done
    for each in half later noid; do
        changed $each
        said "the map, $each" "jp10: error: good.jplmap cannot be read as a line map, at line $(sed -n '1s/.*at line //p' err)
    Build it again; if it stays so, this is a bug in jp10.
1"
        is "the map, $each: a line" 1 "$(sed -n '1s/.*at line [1-9][0-9]*$/1/p' err)"
    done
fi

# perf_event_paranoid above 2, as Debian and Ubuntu have it: a file of ours in its place
if has strace "the number of perf_event_paranoid" && own_mounts "the number of perf_event_paranoid"; then
    for level in 2 3 4; do
        echo $level > level
        unshare --map-root-user --mount sh -c 'mount --bind level /proc/sys/kernel/perf_event_paranoid || exit 9
            strace -o trace -e trace=perf_event_open -e inject=perf_event_open:error=EACCES "$1" time good.j10' sh "$J" > out 2> err
        echo $? > status
        if [ $level = 2 ]; then
            is "perf_event_paranoid is 2" "1 1 0" "$(cat status) $(grep -c '^    Inside a container this is often forbidden' err) $(grep -c sysctl err)"
        else
            said "perf_event_paranoid is $level" "jp10: error: Linux does not let you take samples: /proc/sys/kernel/perf_event_paranoid is $level
    To allow it until the computer starts again: sudo sysctl kernel.perf_event_paranoid=1
1"
        fi
    done
fi

# jp10 time does not come to its work while the program fills the ring: some are lost, and
# the report says so.  Linux says it with the next record; so also when the program ends
# before there is one; and by a Linux that cannot count them, that it is not known.
until_true() {
    m=0
    until "$@"; do
        m=$((m + 1))
        [ $m -lt 500 ] || { is "it comes: $*" yes no; return; }
        sleep 0.01
    done
}
it_runs() { [ -s pid ] && id=$(pgrep -x fills -P "$(cat pid)"); }
stopped() { grep -q '^State:.[Tt]' "/proc/$(cat pid)/status"; }
ended() { grep -q '^State:.Z' "/proc/$id/status"; }
# (jp10 sleeps again only when it has taken all that was in the ring)
waits() { grep -q '^State:.S' "/proc/$(cat pid)/status"; }
# held_back WHEN COMMAND...: jp10 time, by COMMAND, is stopped from before the ring is filled
# until it is full, or until the program has ended
held_back() {
    when=$1
    shift
    rm -f pid go
    mkfifo go
    : > out
    "$@" sh -c 'echo $$ > pid; exec "$1" time fills.j10' sh "$J" < go > out 2> err &
    job=$!
    exec 8> go
    until_true it_runs
    kill -STOP "$(cat pid)"
    until_true stopped                 # (kill comes back before it is)
    echo >&8
    until_true grep -q full out
    [ "$when" = full ] || { echo >&8; until_true ended; }
    kill -CONT "$(cat pid)"
    [ "$when" != full ] || { until_true waits; echo >&8; }
    exec 8>&-
    wait $job
    echo $? > status
}
lost='^[1-9][0-9]* samples were lost: this computer was too busy to take them all\.$'
maybe='^Samples may be lost at the end: this computer was too busy, and this Linux does not say how many\.$'
said_lost() { echo "$(cat status) $(grep -c "$lost" err) $(grep -c "$maybe" err)"; }
held_back full env
is "some are lost, and it is said" "0 1 0" "$(said_lost)"
held_back ended env
is "some are lost at the end, and it is said" "0 1 0" "$(said_lost)"
# (each piece that is mapped is a record of 104 bytes or more: 5,041 have room at most)
is "all that are lost at the end are counted" yes "$([ "$(sed -n 's/ samples were lost: .*//p' err)" -ge 14959 ] && echo yes)"
if has strace "samples lost on a Linux that does not count them"; then
    held_back ended strace -o trace -e trace=perf_event_open -e inject=perf_event_open:error=EINVAL:when=1
    is "an older Linux is asked again" "1 2" "$(grep -c INJECTED trace) $(grep -c '^perf_event_open' trace)"
    # (The last room may be too small for a piece that is mapped, and do for a sample.  With
    # that one Linux says what was lost until then, and more is lost after it.)
    is "some are lost at the end, and it is not known how many" "0 1" "$(said_lost | cut -d' ' -f1,3)"
    held_back full strace -o trace -e trace=perf_event_open -e inject=perf_event_open:error=EINVAL:when=1
    is "an older Linux says it with the next record" "0 1 0" "$(said_lost)"
    with "perf_event_open:error=EINVAL:when=1" k.j10
    is "an older Linux, and none is lost" "0 0 0" "$(said_lost)"
fi
time_it k.j10
is "none is lost, and nothing is said" "0 0 0" "$(said_lost)"
# (Linux may write its count with the very last record, and then nothing is lost after it.  So
# a number that no record has is put into what the counter answers, and that is what is said.)
if has strace "the number that the counter says at the end"; then
    strace -o trace -P 'anon_inode:[perf_event]' -e trace=read \
        -e inject=read:poke_exit=@arg2=11000000000000004d00000000000000 "$J" time k.j10 > out 2> err
    echo $? > status
    is "the counter is read once, and answers 77" 1 "$(grep -c '= 16 (INJECTED' trace)"
    is "what the counter says at the end is said" "0 1 0 1" "$(said_lost) $(grep -c '^77 samples were lost: ' err)"
fi

# ---- what cannot be written ----
"$J" time good.j10 > out 2> /dev/full
is "the report on a full disk" "1 it runs" "$? $(cat out)"
"$J" time good.j10 > out 2>&-
is "standard error closed" "1 it runs" "$? $(cat out)"
"$J" time warn.j10 > out 2> err
is "a warning, and a report" "5 it runs 1 1" "$? $(cat out) $(grep -c warning err) $(grep -c 'warn ran for' err)"
if own_mounts "a report with room for a part"; then
    mkdir small
    { cat k.j10; seq -f '# line %g, so that the report is longer than a page of memory' 200; } > lines.j10
    is "room for a part of the report" "1 4096" "$(unshare --map-root-user --mount sh -c 'mount -t tmpfs -o size=4k none small || exit 9
        "$1" time --all lines.j10 > /dev/null 2> small/err
        s=$?
        echo "$s $(wc -c < small/err)"' sh "$J" 2>&1)"
fi

# ---- its own cost ----
# What the dividing of k takes, by its own clock, with and without in turn, best of five:
# at most 5% more.  (A loop as short as that of one takes 169 to 241 ms on a busy computer,
# with and without; division takes the same.)
with=0 without=0
for _ in 1 2 3 4 5; do
    read -r _ a << END
$(./k)
END
    read -r _ b << END
$("$J" time k.j10 2> /dev/null)
END
    [ $without -ne 0 ] && [ $without -le "$a" ] || without=$a
    [ $with -ne 0 ] && [ $with -le "$b" ] || with=$b
done
is "its cost, $without ns without and $with with" yes "$([ $((with * 100)) -le $((without * 105)) ] && echo yes)"

ends

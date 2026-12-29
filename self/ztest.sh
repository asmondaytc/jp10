#!/bin/sh
# self/ztest.sh - the samples of jp10 time: what self/samples.j10 reads from Linux.
#
#   sh self/ztest.sh [TRANSLATOR]
#
# First records that a program writes into the ring by hand, each kind there is, and at
# every awkward place.  Then real ones, of a program that works and one that only asks
# Linux.  Then what is done when Linux refuses.  The paper is docs/papers/profiler.md, "The
# samples".  self/broken.sh gives a TRANSLATOR to try: the libraries beside it are tested.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch"
tr=$PWD/${1:-self/check}
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
unset JP10_TEST_BUILD
t=$(mktemp -d "$TMPDIR/z.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
export TMPDIR="$t"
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

cp "$(dirname "$tr")/samples.j10" "$t/" || exit 2
cat > "$t/ring.j10" << 'END'
# ring NAME          records made by hand: the case NAME
# ring open          asks for the counter and its memory, and says what came
# ring live PROGRAM  runs it, and prints every sample
program ring
use heap
use print
use strings
use samples

data
    head : u64 = 0

buffers
    memory : u64[66048]
    it     : Samples

functions
    start(r14 argc: i64, r15 argv: **u8)
    put(rdi w: u64)                    # 8 bytes more
        changes rdx, head, memory
    top(rdi kind: u64, rsi misc: u64, rdx size: u64)
        changes rdi, rsi, rdx, head, memory
    from(rdi place: u64)               # both begin at this place
        changes rax, head, memory, it
    in_program(rdi at: u64)
        changes rdi, rsi, rdx, r8, head, memory
    in_linux(rdi at: u64, rsi rcx_was: u64)
        changes rdi, rsi, rdx, r8, r9, head, memory
    no_registers()
        changes rdi, rsi, rdx, head, memory
    mapped(rdi at: u64, rsi length: u64, rdx a: u64, rcx b: u64)
        changes rcx, rdi, rsi, rdx, r8-r11, head, memory
    fill(rdi bytes: i64)               # so many zeros
        changes rdi, rdx, rcx, head, memory
    say()                              # what comes until all is read
        changes rax, rcx, rdx, rsi, rdi, r8-r11, memory, it
        uses    head
    where(rdi at: u64)
        changes rax, rcx, rdx, rsi, rdi, r8-r11
        uses    it
    live(rdi path: *u8)
        changes rax, rcx, rdx, rsi, rdi, r8-r11, it
        asks    close, execve, fork, mmap, munmap, perf_event_open, pipe2, read, wait4, write

code
function put {
    regs  rdx k : u64

    mov head, k
    and 524287, k
    shr 3, k
    mov w, memory[k + 512]
    add 8, head
}

function top {
    shl 32, misc
    shl 48, size
    or misc, kind
    or size, kind
    call put(kind)
}

function from {
    mov place, head
    mov place, it.tail
    lea memory, it.page via rax
    mov place, memory[128]
    mov 7, memory[129]
}

function in_program {
    regs  r8 at0 : u64

    mov at, at0
    call top(9, 0x4002, 32)
    call put(at0)
    call put(0)
    call put(0)
}

function in_linux {
    regs  r8 at0 : u64
          r9 cx0 : u64

    mov at, at0
    mov rcx_was, cx0
    call top(9, 0x4001, 48)
    call put(0xFFFFFFFF81000000)
    call put(0)
    call put(2)
    call put(cx0)
    call put(at0)
}

function no_registers {
    call top(9, 1, 32)
    call put(0xFFFFFFFF81000000)
    call put(0)
    call put(0)
}

function mapped {
    regs  r8  at0 : u64
          r9  len : u64
          r10 a0  : u64
          r11 b0  : u64
          rcx k   : i64

    mov at, at0
    mov length, len
    mov a, a0
    mov b, b0
    call top(10, 2, 88)
    call put(0)
    call put(at0)
    call put(len)
    mov 5, k
    loop {
        call put(0xEEEEEEEEEEEEEEEE)
        dec k
    } jnz
    call put(a0)
    call put(b0)
}

function fill {
    regs  rcx left : i64

    mov bytes, left
    loop {
        call put(0)
        sub 8, left
    } jne
}

function where {
    regs  rax one : *Mapped
          rbx s   : reads *Samples

    preserve rbx {
        lea it, s
        mov file_at(s, at), one
        if one = 0 {
            call print("in none\n")
        } else {
            call print("in ", one.name, "\n")
        }
    }
}

function say {
    regs  rbx s    : *Samples
          rax what : i64
          rcx h    : u64

    preserve rbx {
        lea it, s
        mov head, h
        mov h, memory[128]
        loop {
            mov next_sample(s), what
            if what = AT_CODE {
                call print("at ", hex(s.at), " linux ", s.in_linux, " tail ", memory[129], "\n")
            } else if what = NO_PLACE {
                call print("no place, linux ", s.in_linux, "\n")
            } else if what = NO_MORE {
                break
            } else {
                call print("no memory\n")
                break
            }
        }
        call print("lost ", s.lost, " maps ", s.n_maps, " read ")
        if memory[129] = head { call print("all\n") } else { call print("not all\n") }
    }
}

function live {
    regs  rbx s    : *Samples
          r12 pid  : i32
          r13 path0 : *u8
          rax r    : i32
          rax m    : i64
          rax what : i64
          rdi fd   : i32
          rdi file : *u8
          rsi args : **u8
          rsi p    : *u8
          rsi st   : *i32
          rdx env  : **u8
    stack pipe  : i32[2]
          list  : *u8[2]
          none  : *u8[1]
          state : i32
          one   : u8

    preserve rbx, r12, r13 {
        mov path, path0
        lea it, s
        lea pipe, st
        mov ask pipe2(st, 0x80000), _
        mov ask fork(), pid
        if pid = 0 {
            mov pipe[0], fd
            lea one, p
            mov ask read(fd, p, 1), _
            mov path0, list[0]
            mov 0, list[1]
            mov 0, none[0]
            lea list, args
            lea none, env
            mov path0, file
            mov ask execve(file, args as reads *reads *u8, env as reads *reads *u8), _
            ask exit_group(127)
        }
        mov open_samples(s, pid), r
        call print("open ", r, " hidden ", s.hidden, " clock ", s.clock, "\n")
        mov map_samples(s), m
        call print("memory ", m, "\n")
        mov pipe[1], fd
        lea one, p
        mov ask write(fd, p, 1), _
        lea state, st
        mov ask wait4(pid, st, 0, 0), _
        if s.page = 0 { return }
        loop {
            mov next_sample(s), what
            if what = NO_MORE { break }
            if what = NO_PLACE {
                call print("no place\n")
            } else {
                call print(hex(s.at), " ", s.in_linux, " ")
                call where(s.at)
            }
        }
        call print("lost ", s.lost, "\n")
        call close_samples(s)
    }
}

function start {
    regs  rbx s   : *Samples
          rbp k   : i64
          r12 at  : u64
          r13 arg : *u8
          rax c   : i64
          rax r   : i32
          rax m   : i64
          rax pid : i32
          rcx one : *Mapped

    lea it, s
    if argc < 2 { call exit(2) }
    mov argv[1], arg
    call from(0)
    mov str_compare(arg, "kinds"), c
    if c = 0 {
        call say()                                 # empty
        call in_program(0x401000)
        call in_linux(0x401010, 0x401010)          # jp10's own registers still
        call say()
        call mapped(0x401000, 0x1000, 0x676F72702F612F, 0)         # /a/prog
        call in_linux(0x401010, 0x401010)          # a system call
        call in_linux(0x401010, 0x40100F)          # none: a page
        call in_linux(0x401010, 0)
        call no_registers()
        call top(2, 0, 24)                         # lost
        call put(99)
        call put(5)
        call top(3, 0, 8)                          # others, one with nothing in it
        call top(77, 2, 40)
        call put(9)
        call put(9)
        call put(9)
        call put(9)
        call top(2, 0, 24)
        call put(99)
        call put(0x100000007)
        call in_program(0x7FFFFFFFF123)
        call say()
        call where(0x400FFF)
        call where(0x401000)
        call where(0x401FFF)
        call where(0x402000)
        call say()                                 # nothing new
        call exit(0)
    }
    mov str_compare(arg, "ends"), c
    if c = 0 {
        # Each kind over the end of the ring at each place, and one that ends just there;
        # and all of it past 4 GB.
        mov 0, k
        loop {
            mov 524288, at
            sub k as u64, at
            if k >= 96 { add 0x30000000000, at }
            call from(at)
            mov 0, s.lost
            call mapped(0x5000, 0x1000, 0x6867666564636261, 0x6A69)
            call in_linux(0x5010, 0x5010)
            call in_program(0x5020)
            call top(2, 0, 24)
            call put(1)
            call put(3)
            call say()
            call where(0x5020)
            add 8, k
            cmp 200, k
        } jle
        call exit(0)
    }
    mov str_compare(arg, "many"), c
    if c = 0 {
        mov 0, k
        loop {
            mov k as u64, at
            shl 12, at
            call mapped(at, 0x1000, 0x656E6F, 0)   # one
            inc k
            cmp 100, k
        } jl
        call mapped(0x5000, 0x2000, 0x6F7774, 0)   # two, over the sixth and seventh
        call say()
        call where(0x4FFF)
        call where(0x5000)
        call where(0x6FFF)
        call where(0x7000)
        call where(0x63FFF)
        call where(0x64000)
        call exit(0)
    }
    mov str_compare(arg, "memory"), c
    if c = 0 {
        # 40 files: the list grows twice.  When there is no memory for one, those before it
        # are as they were, and reading can go on.
        mov 0, k
        loop {
            mov k as u64, at
            shl 12, at
            call mapped(at, 0x1000, 0x656E6F, 0)   # one
            inc k
            cmp 40, k
        } jl
        call say()
        mov it.n_maps, k
        mov it.maps, one
        mov 0, at
        loop {                                     # each is whole, and in its order
            if k = 0 { break }
            if one.from != at { trap }
            add 0x1000, at
            if one.to != at { trap }
            add sizeof(Mapped), one
            dec k
        }
        call where(0)
        call say()
        call exit(0)
    }
    mov str_compare(arg, "large"), c
    if c = 0 {
        call top(77, 0, 65528)
        mov 1, k
        loop {
            call put(0)
            inc k
            cmp 8191, k
        } jl
        call in_program(0x401000)
        call say()
        call exit(0)
    }
    mov str_compare(arg, "full"), c
    if c = 0 {
        # 519,680 bytes unread are few enough, and 8 more are not.  The next look finds
        # nothing, and it is as before; then a record comes, and Linux would have said it.
        mov 0, memory[129]
        call top(77, 0, 65528)
        call fill(65520)
        mov 6, k
        loop {
            call top(77, 0, 65528)
            call fill(65520)
            dec k
        } jne
        call top(77, 0, 60984)
        call fill(60976)
        call say()
        call print("unsure ", s.unsure, "\n")
        mov 7, k
        loop {
            call top(77, 0, 65528)
            call fill(65520)
            dec k
        } jne
        call top(77, 0, 60992)
        call fill(60984)
        call say()
        call print("unsure ", s.unsure, "\n")
        call say()
        call print("unsure ", s.unsure, "\n")
        call in_program(0x401000)
        call say()
        call print("unsure ", s.unsure, "\n")
        call exit(0)
    }
    mov str_compare(arg, "nothing"), c
    if c = 0 {
        call put(0)
        call say()
        call exit(0)
    }
    mov str_compare(arg, "open"), c
    if c = 0 {
        mov ask getpid(), pid
        mov open_samples(s, pid), r
        call print("open ", r, " hidden ", s.hidden, " clock ", s.clock, "\n")
        mov 0, s.page
        if s.fd != 0 {
            mov map_samples(s), m
            call print("memory ", m, "\n")
            call close_samples(s)
        }
        call exit(0)
    }
    mov 0, s.page
    call live(argv[2])
    call exit(0)
}
END

# ---- by hand ----
hand() {    # CASE WANT
    is "records by hand: $1" "0 $2" "$("$t/ring" "$1" > "$t/said" 2>&1; echo "$? $(cat "$t/said")")"
    # With the heap in guard mode, which stops at the first byte past a piece.
    is "records by hand, --check: $1" "0 $2" "$("$t/checked" "$1" > "$t/said" 2>&1; echo "$? $(cat "$t/said")")"
}
./jp10-seed build --check "$t/ring.j10" > "$t/built" 2>&1 && mv "$t/ring" "$t/checked" || { unbuilt ring.j10 "$t/built"; exit 1; }
./jp10-seed build "$t/ring.j10" > "$t/built" 2>&1 || { unbuilt ring.j10 "$t/built"; exit 1; }
# (a warning says nothing of what a broken copy does)
[ $# -ne 0 ] || is "the program of this test builds without a warning" "" "$(grep -v ' notes\{0,1\}$' "$t/built")"
hand kinds "lost 0 maps 0 read all
at 401000 linux 0 tail 0
no place, linux 1
lost 0 maps 0 read all
at 40100f linux 1 tail 80
at 401010 linux 1 tail 80
at 401010 linux 1 tail 80
no place, linux 1
at 7ffffffff123 linux 0 tail 80
lost 4294967308 maps 1 read all
in none
in /a/prog
in /a/prog
in none
lost 4294967308 maps 1 read all"
hand ends "$(k=1; while [ $k -le 26 ]; do
    printf 'at 500f linux 1 tail 7\nat 5020 linux 0 tail 7\nlost 3 maps %d read all\nin abcdefghij\n' $k
    k=$((k + 1))
done)"
hand many "lost 0 maps 101 read all
in one
in two
in two
in one
in one
in none"
hand memory "lost 0 maps 40 read all
in one
lost 0 maps 40 read all"
# Each call for memory refused, one at a time, until the first line is written (call 1).
# 9 is mmap, 25 mremap; to give some back is no call for it.  Not in the build with
# --check: its heap gets by without the one that failed.
make -s tests/tools/stopat || exit 2
after=
k=1
while [ $k -le 50 ]; do
    tests/tools/stopat fail $k 12 "$t/ring" memory > "$t/said" 2> "$t/stopped"
    call=$(sed -n 's/^call \(-*[0-9]*\) of .*, status 0$/\1/p' "$t/stopped")
    case $call in
    1) break ;;
    9 | 25)
        maps=$(sed -n '2s/^lost 0 maps \([0-9]*\) read not all$/\1/p' "$t/said")
        after="$after$maps "
        is "no memory after ${maps:-?} files: said, those kept, and it goes on" "no memory
lost 0 maps ${maps:-N} read not all
in $([ "${maps:-0}" -gt 0 ] && echo one || echo none)
lost 0 maps 39 read all" "$(cat "$t/said")"
        ;;
    11) ;;
    *) is "call $k of the case memory" "a call for memory, and a good end" "$(cat "$t/stopped")" ;;
    esac
    k=$((k + 1))
done
# The list, the heap's own table, the name; and the list again each time it grows.
is "no memory at each place that asks for some" "0 0 0 16 32 " "$after"
hand large "at 401000 linux 0 tail 7
lost 0 maps 0 read all"
hand full "lost 0 maps 0 read all
unsure 0
lost 0 maps 0 read all
unsure 1
lost 0 maps 0 read all
unsure 1
at 401000 linux 0 tail 1039368
lost 0 maps 0 read all
unsure 0"
(ulimit -t 5; "$t/ring" nothing; exit $?) > "$t/said" 2>&1
is "a record of no length stops it, and it does not go round for ever" 132 $?

# ---- from Linux ----
cat > "$t/work.j10" << 'END'
program work

functions
    start()

code
function start {
    regs  rcx n : i64
          rax s : i64

    mov 1500000000, n
    mov 0, s
    loop crawl {
        add 1, s
        dec n
    } jne
    call exit(0)
}
END
cat > "$t/asks.j10" << 'END'
program asks

buffers
    ch : u8[8]

functions
    start()

code
function start {
    regs  r12 n  : i64
          rax r  : i64
          rdi fd : i32

    mov ask open("/dev/zero", 0), fd
    mov 1000000, n
    loop {
        mov ask read(3, ch, 1), r
        cmp 1, r
        je { trap }
        dec n
    } jne
    call exit(0)
}
END
# share PROGRAM KIND NUMBERS...: how many in 100 of all samples are at these lines or loops of it
share() {
    prog=$1 kind=$2
    shift 2
    awk -v kind="$kind" -v lines=" $* " '
        function pad(a) { while (length(a) < 16) a = "0" a; return a }
        NR == FNR { if ($1 == kind && index(lines, " " $5 " ")) { k++; a[k] = pad($2); b[k] = pad($3) } next }
        $1 == "no" { all++; next }
        $3 == "in" { all++; x = pad($1); for (i = 1; i <= k; i++) if (x >= a[i] && x < b[i]) n++ }
        END { print all ? int(100 * n / all) : -1 }' "$t/$prog.jplmap" "$t/$prog.said"
}
if [ "$("$t/ring" open)" != "open 0 hidden 0 clock 0
memory 0" ]; then
    skip "real samples" "leave to count cycles: /proc/sys/kernel/perf_event_paranoid at most 1"
else
    for prog in work asks; do
        ./jp10-seed build "$t/$prog.j10" > "$t/built" 2>&1 || cat "$t/built"
        "$t/ring" live "$t/$prog" > "$t/$prog.said" 2>&1
        is "$prog: how it begins and ends" "open 0 hidden 0 clock 0
memory 0
lost 0" "$(sed -n '1,2p;$p' "$t/$prog.said")"
        is "$prog: 200 samples or more" yes "$([ "$(grep -c ' in ' "$t/$prog.said")" -ge 200 ] && echo yes)"
        is "$prog: every sample of its own is in its file" "" "$(grep ' 0 in ' "$t/$prog.said" | grep -v " in $t/$prog\$" | head -3)"
    done
    got=$(share work loop 13)
    is "work: 95 of 100 are in its loop ($got)" yes "$([ "$got" -ge 95 ] && echo yes)"
    # Some are of the instants in which Linux has no registers to give: 2 or 3 in 100 here.
    got=$(grep -c '^no place$' "$t/work.said")
    is "work: at most 5 have no place ($got)" yes "$([ "$got" -le 5 ] && echo yes)"
    got=$(awk '/ in |^no place$/ { all++; if ($1 == "no") at[++k] = all }
        END { for (i = 1; i <= k; i++) q[int(4 * (at[i] - 1) / all)]++; for (i = 0; i < 4; i++) printf "%s", q[i] ? "yes " : "no " }' "$t/asks.said")
    is "asks: some have no place, in each quarter of the run" "yes yes yes yes " "$got"
    got=$(share asks line 18)
    is "asks: 80 of 100 are at the line that asks ($got)" yes "$([ "$got" -ge 80 ] && echo yes)"
    got=$(grep -c ' 1 in ' "$t/asks.said")
    is "asks: most are in Linux ($got)" yes "$([ $((got * 2)) -gt "$(grep -c ' in ' "$t/asks.said")" ] && echo yes)"
fi

# ---- refused ----
# refused INJECT CALLS WANT: what it says, and with what it asked the last time
refused() {
    set -- "$1" "$2" "$3" "$(strace -o "$t/trace" -e trace=perf_event_open -e "inject=$1" "$t/ring" open 2>&1)"
    is "refused, $1" "$2 $3" "$(grep -c '^perf_event_open' "$t/trace") $4"
}
last() {    # WHAT WANT: is WANT in the last question?
    is "$1" 1 "$(tail -n 2 "$t/trace" | grep '^perf_event_open' | tail -n 1 | grep -c -e "$2")"
}
if has strace "what is done when Linux refuses"; then
    for why in EACCES EPERM; do
        refused "perf_event_open:error=$why:when=1" 2 "open 0 hidden 1 clock 0
memory 0"
        last "after $why without Linux's own time" 'type=PERF_TYPE_HARDWARE.*sample_period=1000000,.*exclude_kernel=1'
    done
    for why in ENOENT EOPNOTSUPP ENODEV; do
        refused "perf_event_open:error=$why:when=1" 2 "open 0 hidden 0 clock 1
memory 0"
        is "after $why with Linux's own time" 0 "$(grep -c exclude_kernel "$t/trace")"
        last "after $why by the clock" 'type=PERF_TYPE_SOFTWARE.*config=PERF_COUNT_SW_CPU_CLOCK, sample_period=250000,.*mmap=1'
    done
    refused "perf_event_open:error=EACCES" 2 "open -13 hidden 1 clock 0"
    refused "perf_event_open:error=EPERM" 2 "open -1 hidden 1 clock 0"
    refused "perf_event_open:error=ENOENT" 2 "open -2 hidden 0 clock 1"
    refused "perf_event_open:error=EINVAL:when=1" 2 "open 0 hidden 0 clock 0
memory 0"
    last "after EINVAL without the count of what is lost" 'sample_period=1000000, .*read_format=0,'
    refused "perf_event_open:error=EINVAL" 2 "open -22 hidden 0 clock 0"
    refused "perf_event_open:error=EMFILE" 1 "open -24 hidden 0 clock 0"
    strace -o "$t/trace" -e trace=munmap,close "$t/ring" open > "$t/said" 2>&1
    is "what was opened is given back" "2 = 0" "$(grep -cE '^(munmap\(0x[0-9a-f]+, 528384|close\([0-9]+)\) +(= 0)$' "$t/trace") = 0"
    is "the memory is refused" "open 0 hidden 0 clock 0
memory -1" "$(strace -o "$t/trace" -e trace=mmap -e inject=mmap:error=EPERM:when=1 "$t/ring" open 2>&1)"
fi

# Two answers, one after the other: no cycles here, and then not Linux's own time.  strace
# gives only one, so gdb does.  (Each call stops twice, on the way in and out.)
if has gdb "a clock, and without Linux's own time"; then
    cat > "$t/both.gdb" << 'END'
set pagination off
set confirm off
catch syscall 298
run open
continue
set $rax = -2
continue
continue
set $rax = -13
continue
printf "asks for type %d, period %d, flags %x\n", *(int *)$rdi, *(long *)($rdi + 16), *(int *)($rdi + 40)
delete
continue
END
    is "refused, ENOENT and then EACCES" "asks for type 1, period 250000, flags 805121
open 0 hidden 1 clock 1
memory 0" "$(gdb -nx -batch -x "$t/both.gdb" "$t/ring" 2>/dev/null | grep -E '^(asks for|open|memory) ')"
fi

echo "samples $n"
echo "skipped $skipped"
[ "$fail" -eq 0 ]

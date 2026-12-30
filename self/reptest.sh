#!/bin/sh
# self/reptest.sh - self/report.j10: the report of jp10 time, to the byte.
#
#   sh self/reptest.sh [TRANSLATOR]
#
# A program sets the counts by hand, for a small program with a map by hand, and the report
# is compared with one that was held against docs/papers/profiler.md, "The report", line by
# line.  Then a name of each kind, a report that cannot be written, and no memory for it.
# self/broken.sh gives a TRANSLATOR to try: the libraries beside it are tested.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch"
tr=$PWD/${1:-self/check}
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
unset JP10_TEST_BUILD
make -s tests/tools/stopat || exit 2
t=$(mktemp -d "$TMPDIR/rep.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
export TMPDIR="$t"
fail=0
. self/skip.sh
n=0
is() {      # WHAT WANT GOT
    n=$((n + 1))
    [ "$2" != "$3" ] || return 0
    fail=$((fail + 1))
    printf 'FAIL %s\n    wanted: %s\n    got:    %s\n' "$1" "$2" "$3"
    [ -z "${DTEST_FIRST:-}" ] || exit 1
}

cp "$(dirname "$tr")/report.j10" "$(dirname "$tr")/readmap.j10" "$t/" || exit 2
cat > "$t/rep.j10" << 'END'
# rep MAP PROG RAN WORKED LOST CLOCK HIDDEN PARANOID ALL  [ADDRESS COUNT LINUX FILE]...
#   the report on counts given by hand.  LINUX of the COUNT samples at ADDRESS, in decimal,
#   are in Linux.  FILE is what is mapped there, or - for none.  ADDRESS 0: for no line.
# rep sum FILE   its size and checksum, as in a map
program rep
use heap
use strbuf
use strings
use hash
use files
use print
use readmap
use report

buffers
    m : Map
    r : Report

functions
    start(r14 argc: i64, r15 argv: **u8)
    number(rdi k: i64, r15 argv: **u8)         # argument k
        returns rax n: i64
        changes rcx, rdx, rsi, rdi, r8-r11

code
function number {
    regs  rsi out : *i64
          rdi s   : reads *u8
          rax st  : i64
    stack v : i64

    mov argv[k], s
    lea v, out
    mov str_to_i64(s, out), st
    if st < 0 { trap }
    mov v, n
}

function start {
    regs  rbx mm    : *Map
          rbx rr    : *Report
          r12 k     : i64
          r13 left  : i64
          rbp linux : i64
          rsi m1    : *Map
          rdi path  : reads *u8
          rdx out   : *u64
          rdi x     : i64
          rsi info  : *FileInfo
          rax n     : i64
          rax e     : i64
          rsi at    : u64
          r9  is_in : i64
          rcx c     : u8
    stack sum  : u64
          at0  : u64
          file : reads *u8
          st   : FileInfo

    if argc < 3 { call exit(2) }
    if argc = 3 {
        mov argv[2], path
        lea st, info
        mov file_info(path, info), e
        if e != 0 { call exit(3) }
        mov argv[2], path
        lea sum, out
        mov hash_file(path, -1, out), e
        if e != 0 { call exit(3) }
        call print(st.size, " ")
        mov 0, k
        loop {
            mov sum, at
            shr 60, at
            call print(hex(at))
            shl 4, sum
            inc k
            cmp 16, k
        } jl
        call print("\n")
        call exit(0)
    }
    lea m, mm
    mov argv[1], path
    mov read_map(mm, path), e
    if e != 0 {
        call print("the map: ", e, " at line ", m.bad, "\n")
        call exit(4)
    }
    lea r, rr
    lea m, m1
    mov argv[2], path
    call start_report(rr, m1, path)
    mov number(3, argv), n
    mov n, r.ran
    mov number(4, argv), n
    mov n, r.worked
    mov number(5, argv), n
    mov n, r.lost
    mov number(6, argv), n
    mov n, r.clock
    mov number(7, argv), n
    mov n, r.hidden
    mov number(8, argv), n
    mov n, r.paranoid
    mov number(9, argv), n
    mov n, r.whole
    mov number(10, argv), n
    mov n, r.unsure
    mov number(11, argv), n
    mov n, r.started
    mov 12, k
    loop {
        if k >= argc { break }
        mov k, x
        mov number(x, argv), n
        mov n as u64, at0
        mov k, x
        inc x
        mov number(x, argv), left
        mov k, x
        add 2, x
        mov number(x, argv), linux
        mov k, x
        add 3, x
        mov argv[x], path
        mov path[0], c
        if c = '-' { mov 0, path }
        mov path, file
        loop {
            if left = 0 { break }
            dec left
            if at0 = 0 {
                call add_no_line(rr)
                continue
            }
            mov 0, is_in
            if linux > 0 { mov 1, is_in }
            dec linux
            mov at0, at
            mov file, path
            mov add_sample(rr, at, is_in, path), e
            if e != 0 {
                call print("add_sample ", e, "\n")
                call exit(5)
            }
        }
        add 4, k
    }
    mov write_report(rr), e
    call print("status ", e, "\n")
    call end_report(rr)
    lea m, mm
    call free_map(mm)
    call exit(0)
}
END
./jp10-seed build --check "$t/rep.j10" > "$t/built" 2>&1 && mv "$t/rep" "$t/checked" || { unbuilt rep.j10 "$t/built"; exit 1; }
./jp10-seed build "$t/rep.j10" > "$t/built" 2>&1 || { unbuilt rep.j10 "$t/built"; exit 1; }
# (a warning says nothing of what a broken copy does)
[ $# -ne 0 ] || is "the program of this test builds without a word" "" "$(cat "$t/built")"

# ---- counts by hand ----
# main.j10 has 27 lines, the last one empty and without an end of its own; side.j10 lies
# beside it, and deep.j10 is one of JP10's own, with its whole path in the map.
mkdir -p "$t/apps" "$t/own"
awk 'BEGIN { for (i = 1; i <= 26; i++) if (i == 4 || i == 13) print ""; else printf "    main %d\ttab, 100%% \\n\n", i; printf "}" }' > "$t/apps/main.j10"
printf 'side 1\nside 2\n    side 3\nside 4\n' > "$t/apps/side.j10"
printf 'deep 1\ndeep 2' > "$t/own/deep.j10"
cat > "$t/map" << END
jplmap 1
id 78ba684a06f8aba6d1e30e7fc02cbe7b7dfc731f
build plain
file 1 $("$t/rep" sum "$t/apps/main.j10") main.j10
file 2 $("$t/rep" sum "$t/apps/side.j10") side.j10
file 3 $("$t/rep" sum "$t/own/deep.j10") $t/own/deep.j10
func 1000 1080 1 3 14 alpha
func 1080 10a0 1 16 20 beta
func 10a0 10c0 1 22 26 gamma
func 10c0 10d0 2 2 4 side.go
func 10d0 10e0 3 1 2 deep.run
func 10e0 10f0 0 0 0 jp10.check_fail
loop 1010 1060 1 5 9 alpha_loop1
loop 1020 1050 1 6 8 alpha_loop2 inner
loop 1020 1030 1 6 6 alpha_loop3
line 1000 1010 1 3
line 1010 1020 1 5
line 1020 1030 1 6
line 1030 1040 1 7
line 1040 1050 1 8
line 1050 1060 1 5
line 1060 1070 1 12
line 1070 1080 1 14
line 1080 1090 1 16
line 1090 10a0 1 20
line 10a0 10b0 1 22
line 10b0 10c0 1 26
line 10c0 10d0 2 3
line 10d0 10e0 3 2
end 26
END
# report OPTIONS SAMPLES: OPTIONS are NAME=N of ran worked started lost unsure clock hidden paranoid all,
# SAMPLES are ADDRESS:COUNT[:LINUX[:FILE]], the address in hex; 0 is for no line
report() {
    set -f
    ran=1234999999 worked=995000000 lost=0 clock=0 hidden=0 paranoid=1 all=0 unsure=0 started=0
    for o in $1; do eval "$o"; done
    set -- $2
    list=
    for s; do
        f=${s#*:}
        c=${f%%:*} l=0 file=-
        case $f in *:*) f=${f#*:} l=${f%%:*} ;; esac
        l=${l:-0}
        case $f in *:*) file=${f#*:} ;; esac
        list="$list $((0x${s%%:*})) $c $l $file"
    done
    # A broken one may go round for ever, and its report grows.
    (ulimit -t 5; ulimit -v 2000000; exec "$t/${prog:-rep}" "$t/${map:-map}" "$t/apps/main.j10" $ran $worked $lost $clock $hidden $paranoid $all $unsure $started $list) 2>&1 | sed "s,^\(.\{16\}\)$t/apps/,\1apps/,"
}
sed 's/^build plain/build check/' "$t/map" > "$t/check"
sed 's/^build plain/build test/' "$t/map" > "$t/test"
sed 's/^build plain/build check test/' "$t/map" > "$t/both"
# Another size, another checksum, and a file that is gone.
awk '/^file 1/ { $3 = 1 } { print }' "$t/map" | sed '/^file 2/s/ [0-9a-f]\{4\}\([0-9a-f]\{12\}\) / ffff\1 /; /^file 3/s/deep/gone/' > "$t/changed"
# try WHAT MAP OPTIONS SAMPLES: the report has to be what stands after it
try() {
    want=$(cat)
    map=$2
    for prog in rep checked; do
        is "$prog: $1" "$want" "$(report "$3" "$4")"
    done
}
try "the limits of 1 in 100 and 1 in 1000" map "" "1000:9 1010:3000:10 1020:3000:9 1030:10 1040:9 1050:2000 1070:1000:1000 1080:50 1090:50 10a0:99 10c0:99 10d0:674" << 'END'
main ran for 1.23 seconds and worked for 1.00: 10000 samples, one for each 1000000 cycles.

 share   Linux
 92.3%   10.2%  apps/main.j10
 90.3%   10.2%    alpha
 80.2%    0.2%      loop alpha_loop1
 50.0%    0.1%         5      main 5	tab, 100% \n
 30.2%              loop inner
 30.0%              loop alpha_loop3
 30.0%                 6      main 6	tab, 100% \n
  0.1%                 7      main 7	tab, 100% \n
                     ...
 10.0%   10.0%        14      main 14	tab, 100% \n
  1.0%            beta
  0.5%                16      main 16	tab, 100% \n
                     ...
  0.5%                20      main 20	tab, 100% \n
  6.7%          lib/deep.j10
  6.7%            deep.run
  6.7%                 2  deep 2
  2.0%            2 more functions, each below 1%: jp10 time --all shows them
status 0
END
try "as many samples, libraries, and what is outside" map "lost=1" "10c0:1000 10d0:1000 1000:500 1080:500 10a0:1000 9000:7:7:/usr/lib/libc.so.6 9010:20::[vdso] 9020:3::/usr/lib/libc.so.6 9030:10::/usr/lib/libm.so.6 5:20 0:20 10e0:1 9040:5::/x/tiny.so 9050:4::/x/less.so" << 'END'
main ran for 1.23 seconds and worked for 1.00: 4090 samples, one for each 1000000 cycles.
1 sample was lost: this computer was too busy to take them all.

 share   Linux
 48.9%          apps/main.j10
 24.4%            gamma
 24.4%                22      main 22	tab, 100% \n
 12.2%            alpha
 12.2%                 3      main 3	tab, 100% \n
 12.2%            beta
 12.2%                16      main 16	tab, 100% \n
 24.4%          apps/side.j10
 24.4%            side.go
 24.4%                 3      side 3
 24.4%          lib/deep.j10
 24.4%            deep.run
 24.4%                 2  deep 2
  0.5%            [vdso]
  0.5%            outside the program
  0.5%    0.5%    Linux, for no known line
  0.2%    0.2%    libc.so.6
  0.2%            libm.so.6
  0.1%            tiny.so
  0.0%            jp10.check_fail
status 0
END
try "--all" map "all=1" "1010:50:1 1020:1 1050:49 10c0:900 10e0:1" << 'END'
main ran for 1.23 seconds and worked for 1.00: 1001 samples, one for each 1000000 cycles.

 share   Linux
 89.9%          apps/side.j10
                       1  side 1
 89.9%            side.go
                       2  side 2
 89.9%                 3      side 3
                       4  side 4
 10.0%          apps/main.j10
                       1      main 1	tab, 100% \n
                       2      main 2	tab, 100% \n
 10.0%            alpha
                       3      main 3	tab, 100% \n
                       4
 10.0%              loop alpha_loop1
  9.9%                 5      main 5	tab, 100% \n
                    loop inner
                    loop alpha_loop3
                       6      main 6	tab, 100% \n
                       7      main 7	tab, 100% \n
                       8      main 8	tab, 100% \n
                       9      main 9	tab, 100% \n
                      10      main 10	tab, 100% \n
                      11      main 11	tab, 100% \n
                      12      main 12	tab, 100% \n
                      13
                      14      main 14	tab, 100% \n
                      15      main 15	tab, 100% \n
                  beta
                      16      main 16	tab, 100% \n
                      17      main 17	tab, 100% \n
                      18      main 18	tab, 100% \n
                      19      main 19	tab, 100% \n
                      20      main 20	tab, 100% \n
                      21      main 21	tab, 100% \n
                  gamma
                      22      main 22	tab, 100% \n
                      23      main 23	tab, 100% \n
                      24      main 24	tab, 100% \n
                      25      main 25	tab, 100% \n
                      26      main 26	tab, 100% \n
                      27  }
  0.1%            jp10.check_fail
status 0
END
try "one more function, without the time of Linux" map "hidden=1 paranoid=2" "1010:995:995 10c0:5:5" << 'END'
main ran for 1.23 seconds and worked for 1.00: 1000 samples, one for each 1000000 cycles.
Time in Linux is not in it: /proc/sys/kernel/perf_event_paranoid is 2, and has to be 1 or less.

 share
 99.5%          apps/main.j10
 99.5%            alpha
 99.5%              loop alpha_loop1
 99.5%                 5      main 5	tab, 100% \n
  0.5%            1 more function, below 1%: jp10 time --all shows it
status 0
END
try "a clock, one sample, and seconds rounded" map "clock=1 worked=4999999 ran=5000000" "1000:1" << 'END'
main ran for 0.01 seconds and worked for 0.00: 1 sample, one for each 0.25 ms.
This computer lets no program count cycles, so a clock is used: the line after a system call gets some of its time.
Only 1 sample: too few to say much.  Give the program more work.

 share   Linux
100.0%          apps/main.j10
100.0%            alpha
100.0%                 3      main 3	tab, 100% \n
status 0
END
try "the programs it started, from a hundredth of a second" map "started=5000000" "" << 'END'
main ran for 1.23 seconds and worked for 1.00, and the programs it started for 0.01: 0 samples, one for each 1000000 cycles.
Only 0 samples: too few to say much.  Give the program more work.
status 0
END
try "less than that is not said" map "started=4999999" "" << 'END'
main ran for 1.23 seconds and worked for 1.00: 0 samples, one for each 1000000 cycles.
Only 0 samples: too few to say much.  Give the program more work.
status 0
END
try "no samples" map "ran=0 worked=0" "" << 'END'
main ran for 0.00 seconds and worked for 0.00: 0 samples, one for each 1000000 cycles.
Only 0 samples: too few to say much.  Give the program more work.
status 0
END
try "shares rounded, and one of each" map "" "1000:1:1 1080:1 10a0:1 10c0:1 10d0:1 7000:1 0:1" << 'END'
main ran for 1.23 seconds and worked for 1.00: 7 samples, one for each 1000000 cycles.
Only 7 samples: too few to say much.  Give the program more work.

 share   Linux
 42.9%   14.3%  apps/main.j10
 14.3%   14.3%    alpha
 14.3%   14.3%         3      main 3	tab, 100% \n
 14.3%            beta
 14.3%                16      main 16	tab, 100% \n
 14.3%            gamma
 14.3%                22      main 22	tab, 100% \n
 14.3%          apps/side.j10
 14.3%            side.go
 14.3%                 3      side 3
 14.3%          lib/deep.j10
 14.3%            deep.run
 14.3%                 2  deep 2
 14.3%            outside the program
 14.3%   14.3%    Linux, for no known line
status 0
END
try "a file with 1 in 100, and one just below" map "" "1000:19701 10c0:200 10d0:199" << 'END'
main ran for 1.23 seconds and worked for 1.00: 20100 samples, one for each 1000000 cycles.

 share   Linux
 98.0%          apps/main.j10
 98.0%            alpha
 98.0%                 3      main 3	tab, 100% \n
  2.0%            2 more functions, each below 1%: jp10 time --all shows them
status 0
END
try "a file with 1 in 100" map "" "1000:19701 10c0:201 10d0:198" << 'END'
main ran for 1.23 seconds and worked for 1.00: 20100 samples, one for each 1000000 cycles.

 share   Linux
 98.0%          apps/main.j10
 98.0%            alpha
 98.0%                 3      main 3	tab, 100% \n
  1.0%          apps/side.j10
  1.0%            side.go
  1.0%                 3      side 3
  1.0%            1 more function, below 1%: jp10 time --all shows it
status 0
END
try "a small file with --all" map "all=1" "10c0:9990 10d0:9" << 'END'
main ran for 1.23 seconds and worked for 1.00: 9999 samples, one for each 1000000 cycles.

 share   Linux
 99.9%          apps/side.j10
                       1  side 1
 99.9%            side.go
                       2  side 2
 99.9%                 3      side 3
                       4  side 4
                lib/deep.j10
                  deep.run
                       1  deep 1
                       2  deep 2
status 0
END
try "a loop whose lines are all too small" map "" "1000:1996 1020:1 1030:1 1040:1 1050:1" << 'END'
main ran for 1.23 seconds and worked for 1.00: 2000 samples, one for each 1000000 cycles.

 share   Linux
100.0%          apps/main.j10
100.0%            alpha
 99.8%                 3      main 3	tab, 100% \n
  0.2%              loop alpha_loop1
  0.2%              loop inner
status 0
END
try "lines left out before a loop, and after it" map "" "1000:100 1030:900 1070:10" << 'END'
main ran for 1.23 seconds and worked for 1.00: 1010 samples, one for each 1000000 cycles.

 share   Linux
100.0%          apps/main.j10
100.0%            alpha
  9.9%                 3      main 3	tab, 100% \n
                     ...
 89.1%              loop alpha_loop1
 89.1%              loop inner
 89.1%                 7      main 7	tab, 100% \n
                     ...
  1.0%                14      main 14	tab, 100% \n
status 0
END
try "999 samples, built with --check" check "lost=2" "1000:999" << 'END'
main ran for 1.23 seconds and worked for 1.00: 999 samples, one for each 1000000 cycles.
It was built with --check: the tests are in the times.
Only 999 samples: too few to say much.  Give the program more work.
2 samples were lost: this computer was too busy to take them all.

 share   Linux
100.0%          apps/main.j10
100.0%            alpha
100.0%                 3      main 3	tab, 100% \n
status 0
END
try "1000 samples, a test build" test "" "1000:1000" << 'END'
main ran for 1.23 seconds and worked for 1.00: 1000 samples, one for each 1000000 cycles.
It is a test build: its own checks are in the times.

 share   Linux
100.0%          apps/main.j10
100.0%            alpha
100.0%                 3      main 3	tab, 100% \n
status 0
END
try "all there is to know" both "hidden=1 paranoid=4 clock=1 lost=1234 unsure=1" "1000:2" << 'END'
main ran for 1.23 seconds and worked for 1.00: 2 samples, one for each 0.25 ms.
It was built with --check: the tests are in the times.
It is a test build: its own checks are in the times.
Time in Linux is not in it: /proc/sys/kernel/perf_event_paranoid is 4, and has to be 1 or less.
This computer lets no program count cycles, so a clock is used: the line after a system call gets some of its time.
Only 2 samples: too few to say much.  Give the program more work.
1234 samples were lost: this computer was too busy to take them all.
Samples may be lost at the end: this computer was too busy, and this Linux does not say how many.

 share
100.0%          apps/main.j10
100.0%            alpha
100.0%                 3      main 3	tab, 100% \n
status 0
END
try "the source has changed" changed "" "1000:500 1060:500 10c0:1000 10d0:1000" << 'END'
main ran for 1.23 seconds and worked for 1.00: 3000 samples, one for each 1000000 cycles.

 share   Linux
 33.3%          apps/main.j10  (changed since the build)
 33.3%            alpha
 16.7%                 3
                     ...
 16.7%                12
 33.3%          apps/side.j10  (changed since the build)
 33.3%            side.go
 33.3%                 3
 33.3%          lib/gone.j10  (changed since the build)
 33.3%            deep.run
 33.3%                 2
status 0
END
try "the source has changed, --all" changed "all=1" "1000:500 1060:500 10c0:1000" << 'END'
main ran for 1.23 seconds and worked for 1.00: 2000 samples, one for each 1000000 cycles.

 share   Linux
 50.0%          apps/main.j10  (changed since the build)
 50.0%            alpha
 25.0%                 3
                    loop alpha_loop1
                    loop inner
                    loop alpha_loop3
 25.0%                12
                  beta
                  gamma
 50.0%          apps/side.j10  (changed since the build)
 50.0%            side.go
 50.0%                 3
status 0
END

# ---- names ----
# named PATH NAME: the program's name in the first line, and its file
named() {
    is "the names for $1" "$2 ran for
100.0%          $1  (changed since the build)" "$(cd "$t/apps" && ../rep ../map "$1" 1 1 0 0 0 1 0 0 0 $((0x1000)) 2000 0 - 2>&1 | sed -n '1s/ for .*/ for/p;4p')"
}
is "the program beside us" "100.0%          main.j10" "$(cd "$t/apps" && ../rep ../map main.j10 1 1 0 0 0 1 0 0 0 $((0x1000)) 2000 0 - 2>&1 | sed -n 4p)"
is "a library beside it" "100.0%          ./side.j10" "$(cd "$t/apps" && ../rep ../map ./main.j10 1 1 0 0 0 1 0 0 0 $((0x10c0)) 2000 0 - 2>&1 | sed -n 4p)"
named none.j10 none
named ./a.b/none.j10 none
named none none
named .j10 .j10
named program program
named a.j1 a.j1

# ---- it cannot be written ----
is "a full disk" "status -28" "$("$t/rep" "$t/map" "$t/apps/main.j10" 1 1 0 0 0 1 1 0 0 4096 5 0 - 2> /dev/full)"
is "standard error closed" "status -9" "$("$t/rep" "$t/map" "$t/apps/main.j10" 1 1 0 0 0 1 1 0 0 4096 5 0 - 2>&-)"

# ---- no memory: the error, and not a word of the report ----
refused=0
: > "$t/where"
k=1
while [ $k -le 400 ]; do
    "tests/tools/stopat" fail $k 12 "$t/rep" self/check.jplmap self/check.j10 1 1 0 0 0 1 1 0 0 $((0x401000)) 1 0 - \
        1 1 0 /1 2 1 0 /2 > "$t/said" 2> "$t/stopped"
    case $(sed -n '$s/^call \([0-9]*\) of .*/\1/p' "$t/stopped") in
    1) break ;;
    9 | 25)
        refused=$((refused + 1))
        got=$(cat "$t/said")
        echo "$got" >> "$t/where"
        case $got in "the map: -12 at line 0" | "add_sample -12" | "status -12") got=-12 ;; esac
        is "no memory at call $k" "-12, and 1 line on standard error" "$got, and $(($(wc -l < "$t/stopped"))) line on standard error"
        ;;
    esac
    k=$((k + 1))
done
is "in the map, a sample and the report" 3 "$(sort -u "$t/where" | grep -c .)"
is "calls for memory refused ($refused): 30 or more" yes "$([ $refused -ge 30 ] && echo yes)"

echo "reports $n"
echo "skipped $skipped"
[ "$fail" -eq 0 ]

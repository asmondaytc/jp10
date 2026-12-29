#!/bin/sh
# self/maptest.sh - self/readmap.j10: a line map read, and an address found in it.
#
#   sh self/maptest.sh [TRANSLATOR]
#
# What was read is written again, and is the same to the byte.  Each address of the map of
# self/check is found by halves, and compared with a picture made without any search: each
# range painted over its own addresses, one after another.  Then maps that are none: cut
# off after each byte, each byte changed, and each rule of docs/papers/linemap.md broken once.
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
t=$(mktemp -d "$TMPDIR/map.XXXXXX") || exit 2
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

cp "$(dirname "$tr")/readmap.j10" "$t/" || exit 2
cat > "$t/maps.j10" << 'END'
# maps show MAP     reads it, and writes it again from what was read
# maps every MAP    finds every address of it, and counts each once
# maps cut MAP      reads every beginning of it
# maps spoil MAP    reads it with each byte changed in six ways
# maps say MAP      what read_map says
program maps
use heap
use print
use files
use strings
use readmap

data
    base  : u64 = 0
    size  : i64 = 0
    six   : u8[6] = { 0, 10, 32, 48, 57, 120 }

buffers
    m     : Map

text    t_func = "func "
        t_loop = "loop "
        t_line = "line "

functions
    start(r14 argc: i64, r15 argv: **u8)
    show()
        changes rax, rcx, rdx, rsi, rdi, r8-r11
        uses    m
    write_ranges(rbx l: reads *Ranges, r12 word: reads *u8)
        changes rax, rcx, rdx, rsi, rdi, r8-r11
    write_path(rdi p: reads *u8)       # as it is in a map
        changes rax, rcx, rdx, rsi, rdi, r8-r11
    digits(rdi v: u64, rsi most: i64)  # hex, with zeros in front up to most
        changes rax, rcx, rdx, rsi, rdi, r8-r11
    every()
        changes rax, rcx, rdx, rsi, rdi, r8-r11, base, size, m
    paint(rbx l: reads *Ranges, r12 is_loop: i64)    # over its addresses, one range after another
        returns rax p: *i32
        changes rcx, rdx, rsi, rdi, r8-r11
        uses    base, size
    totals(rbx l: reads *Ranges)       # one for each address, and the odd ones in Linux
        changes rax, rcx, rdx, rsi
    bad(rdi what: reads *u8, rsi at: u64, rdx got: i64, rcx want: i64)
        changes rax, rcx, rdx, rsi, rdi, r8-r11
    cut(r12 whole: reads *u8, r13 n: i64)
        changes rax, rcx, rdx, rsi, rdi, r8-r11, m
    spoil(r12 whole: reads *u8, r13 n: i64)
        changes rax, rcx, rdx, rsi, rdi, r8-r11, m
        uses    six
    copy(r12 whole: reads *u8, rbp n: i64)      # the first n bytes, and a zero
        returns rax p: *u8
        changes rcx, rdx, rsi, rdi, r8-r11
    found()                            # is each range found by its first address?
        changes r11, rax, rcx, rdx, rsi, rdi, r8
        uses    m

code
function bad {
    call print("at ", hex(at), ": the ", what, " is ", got, ", not ", want, "\n")
    call exit(1)
}

function digits {
    regs  rbx v0 : u64
          r12 k  : i64
          rax d  : u64
          rcx b  : i64
          rdi c  : u64

    preserve rbx, r12 {
        mov v, v0
        mov most, k
        loop {
            dec k
            mov k, b
            shl 2, b
            mov v0, d
            shr b, d
            and 15, d
            if d < 10 { add '0', d } else { add 'a' - 10, d }
            mov d, c
            call print_char(c)
            cmp 0, k
        } jne
    }
}

function write_path {
    regs  rbx q : reads *u8
          rax c : u8
          rdi d : u64

    preserve rbx {
        mov p, q
        loop {
            mov q[0], c
            add 1, q
            if c = 0 { break }
            if c = '\n' {
                call print_text("\\n")
            } else if c = '\\' {
                call print_text("\\\\")
            } else {
                mov c, d
                call print_char(d)
            }
        }
    }
}

function write_ranges {
    regs  r13 one : reads *Range
          r14 k   : i64
          rdi s   : reads *u8
          rdi x   : u64
          rdi n   : i64

    preserve r13, r14 {
        mov l.at, one
        mov l.n, k
        loop {
            if k = 0 { break }
            mov word, s
            call print_text(s)
            mov one.from, x
            call print_hex(x)
            call print_text(" ")
            mov one.to, x
            call print_hex(x)
            call print_text(" ")
            mov one.file, n
            call print_i64(n)
            call print_text(" ")
            mov one.first, n
            call print_i64(n)
            if one.name != 0 {
                call print_text(" ")
                mov one.last, n
                call print_i64(n)
                call print_text(" ")
                mov one.name, s
                call print_text(s)
                if one.own != 0 {
                    call print_text(" ")
                    mov one.own, s
                    call print_text(s)
                }
            }
            call print_text("\n")
            add sizeof(Range), one
            dec k
        }
    }
}

function show {
    regs  rbx one  : reads *MapFile
          rbx l    : reads *Ranges
          r12 k    : i64
          r12 word : reads *u8
          rdi s    : reads *u8
          rdi x    : u64
          rdi n    : i64

    preserve rbx, r12 {
        call print("jplmap 1\nid ", m.id, "\nbuild ")
        mov m.build, n
        if n = 0 { call print("plain\n") }
        if m.build = IS_CHECK { call print("check\n") }
        if m.build = IS_TEST { call print("test\n") }
        if m.build = IS_CHECK + IS_TEST { call print("check test\n") }
        mov m.files, one
        mov 0, k
        loop {
            if k = m.n_files { break }
            inc k
            call print_text("file ")
            mov k, n
            call print_i64(n)
            call print_text(" ")
            mov one.size, n
            call print_i64(n)
            call print_text(" ")
            mov one.sum, x
            call digits(x, 16)
            call print_text(" ")
            mov one.path, s
            call write_path(s)
            call print_text("\n")
            add sizeof(MapFile), one
        }
        lea m.funcs, l
        lea t_func, word
        call write_ranges(l, word)
        lea m.loops, l
        lea t_loop, word
        call write_ranges(l, word)
        lea m.lines, l
        lea t_line, word
        call write_ranges(l, word)
        call print("end ", m.entries, "\n")
        call print_end()
    }
}

function paint {
    regs  r13 one : reads *Range
          r14 k   : i64
          r15 q   : *i32
          rcx i   : i64
          rdx e   : i64
          rsi n   : i64
          rax v   : i64
          rdi x   : u64
          rdi want : i64
          r8  k32 : i32

    preserve r13-r15 {
        mov size, n
        shl 2, n
        mov n, want
        mov heap_alloc(want) as *i32, p
        if p = 0 { trap }
        mov p, q
        mov 0, i
        loop {
            mov -1, q[i]
            inc i
            cmp size, i
        } jl
        mov l.at, one
        mov 0, k
        loop {
            if k = l.n { break }
            mov one.from, x
            sub base, x
            mov x as i64, i
            mov one.to, x
            sub base, x
            mov x as i64, e
            if i < 0 || e >= size { trap }
            # Before it is painted, its first address has the loop around it.
            mov q[i], v
            if is_loop != 0 && v != one.up { trap }
            fit k, k32
            je { trap }
            loop {
                mov k32, q[i]
                inc i
                cmp e, i
            } jl
            add sizeof(Range), one
            inc k
        }
        mov q, p
    }
}

function totals {
    regs  rcx k   : i64
          rdx one : reads *Range
          rax w   : u64
          rsi v   : u64

    mov l.at, one
    mov l.n, k
    loop {
        if k = 0 { break }
        mov one.to, w
        sub one.from, w
        if w as i64 != one.all { trap }
        mov one.to, w
        shr 1, w
        mov one.from, v
        shr 1, v
        sub v, w
        if w as i64 != one.linux { trap }
        add sizeof(Range), one
        dec k
    }
}

function every {
    regs  rbx mm  : *Map
          rbx l   : reads *Ranges
          r12 is_loop : i64
          r12 lines : *i32
          r13 funcs : *i32
          r14 loops : *i32
          r15 i   : i64
          rax p   : *i32
          rax one : reads *Range
          rax k   : i64
          rcx w   : i64
          rsi at  : u64
          r9  odd : i64

    preserve rbx, r12-r15 {
        # From one before the first to one after the last.
        mov m.funcs.at, one
        mov one.from, at
        dec at
        mov at, base
        mov m.funcs.n, w
        dec w
        imul sizeof(Range), w
        add w, one
        mov one.to, at
        sub base, at
        mov at as i64, size
        inc size
        mov 0, is_loop
        lea m.funcs, l
        mov paint(l, is_loop), p
        mov p, funcs
        mov 1, is_loop
        lea m.loops, l
        mov paint(l, is_loop), p
        mov p, loops
        mov 0, is_loop
        lea m.lines, l
        mov paint(l, is_loop), p
        mov p, lines
        lea m, mm
        mov 0, i
        loop {
            mov base, at
            add i as u64, at
            mov line_of(mm, at), k
            mov lines[i], w
            if k != w { call bad("line", at, k, w) }
            mov base, at
            add i as u64, at
            mov func_of(mm, at), k
            mov funcs[i], w
            if k != w { call bad("function", at, k, w) }
            mov base, at
            add i as u64, at
            mov loop_of(mm, at), k
            mov loops[i], w
            if k != w { call bad("loop", at, k, w) }
            mov base, at
            add i as u64, at
            mov at as i64, odd
            and 1, odd
            mov count_at(mm, at, odd), k
            mov funcs[i], w
            if w < 0 { if k != 0 { trap } } else { if k != 1 { trap } }
            inc i
            cmp size, i
        } jl
        call sum_loops(mm)
        lea m.funcs, l
        call totals(l)
        lea m.loops, l
        call totals(l)
        lea m.lines, l
        call totals(l)
        call print(size, " addresses, ", m.funcs.n, " functions, ", m.loops.n, " loops, ", m.lines.n, " lines\n")
    }
}

function copy {
    regs  rcx i : i64
          rdx c : u8
          rdi want : i64

    mov n, want
    inc want
    mov heap_alloc(want), p
    if p = 0 { trap }
    mov 0, i
    loop {
        if i = n { break }
        mov whole[i], c
        mov c, p[i]
        inc i
    }
    mov 0, p[i]
}

function cut {
    regs  rbx mm : *Map
          rbp k  : i64
          r14 at_line : i64
          rax p  : *u8
          rdi t  : *u8
          rsi n1 : i64
          rax r  : i64

    preserve rbx, rbp, r14 {
        lea m, mm
        mov 0, k
        mov 1, at_line
        loop {
            mov copy(whole, k), p
            mov p, t
            mov k, n1
            mov take_map(mm, t, n1), r
            if r != BAD_MAP || m.bad != at_line {
                call print("the first ", k, " bytes: ", r, " at line ", m.bad, ", not ", at_line, "\n")
                call exit(1)
            }
            call free_map(mm)
            if whole[k] = '\n' { inc at_line }
            inc k
            cmp n, k
        } jl
        mov copy(whole, k), p
        mov p, t
        mov k, n1
        mov take_map(mm, t, n1), r
        call print("the whole: ", r, "\n")
        call free_map(mm)
    }
}

function found {
    regs  rbx mm  : reads *Map
          r12 one : reads *Range
          r13 k   : i64
          rsi at  : u64
          rax got : i64

    preserve rbx, r12, r13 {
        lea m, mm
        mov m.lines.at, one
        mov 0, k
        loop {
            if k = m.lines.n { break }
            mov one.from, at
            mov line_of(mm, at), got
            if got != k { trap }
            if one.file < 1 || one.file > m.n_files { trap }
            add sizeof(Range), one
            inc k
        }
        mov m.funcs.at, one
        mov 0, k
        loop {
            if k = m.funcs.n { break }
            mov one.to, at
            dec at
            mov func_of(mm, at), got
            if got != k { trap }
            add sizeof(Range), one
            inc k
        }
        mov m.loops.at, one
        mov 0, k
        loop {
            if k = m.loops.n { break }
            mov one.from, at
            mov loop_of(mm, at), got
            if got < k { trap }                     # it, or one inside it
            add sizeof(Range), one
            inc k
        }
    }
}

function spoil {
    regs  rbx mm  : *Map
          rbp n1  : i64
          r14 at  : i64
          r15 j   : i64
          rax p   : *u8
          rcx c   : u8
          rdi t   : *u8
          rsi n2  : i64
          rax r   : i64
    stack good : i64
          no   : i64

    preserve rbx, rbp, r14, r15 {
        lea m, mm
        mov 0, good
        mov 0, no
        mov 0, at
        loop {
            mov 0, j
            loop {
                mov n, n1
                mov copy(whole, n1), p
                mov six[j], c
                mov c, p[at]
                mov p, t
                mov n, n2
                mov take_map(mm, t, n2), r
                if r = 0 {
                    call found()
                    inc good
                } else {
                    if r != BAD_MAP || m.bad < 1 { trap }
                    inc no
                }
                call free_map(mm)
                inc j
                cmp 6, j
            } jl
            inc at
            cmp n, at
        } jl
        call print(good, " can be read, ", no, " not\n")
    }
}

function start {
    regs  rbx mm    : *Map
          r12 what  : reads *u8
          r12 whole : reads *u8
          r13 n     : i64
          rdi path  : reads *u8
          rsi out   : **u8
          rdx long  : *i64
          rax r     : i64
          rcx letter : u8
    stack piece : *u8
          got   : i64

    if argc != 3 { call exit(2) }
    lea m, mm
    mov argv[1], what
    mov argv[2], path
    if str_compare(what, "say") = 0 {
        mov argv[2], path
        mov read_map(mm, path), r
        call print(r, " at line ", m.bad, "\n")
        call free_map(mm)
        call exit(0)
    }
    if str_compare(what, "cut") = 0 || str_compare(what, "spoil") = 0 {
        mov argv[2], path
        lea piece, out
        lea got, long
        mov file_read_all(path, out, long), r
        if r != 0 { call exit(3) }
        mov argv[1], path
        mov path[0], letter
        mov piece, whole
        mov got, n
        if letter = 'c' { call cut(whole, n) } else { call spoil(whole, n) }
        call exit(0)
    }
    mov argv[2], path
    mov read_map(mm, path), r
    if r != 0 {
        call print(r, " at line ", m.bad, "\n")
        call exit(1)
    }
    if str_compare(what, "show") = 0 {
        call show()
    } else {
        call every()
    }
    call exit(0)
}
END
./jp10-seed build --check "$t/maps.j10" > "$t/built" 2>&1 && mv "$t/maps" "$t/checked" || { unbuilt maps.j10 "$t/built"; exit 1; }
./jp10-seed build "$t/maps.j10" > "$t/built" 2>&1 || { unbuilt maps.j10 "$t/built"; exit 1; }
# (a warning says nothing of what a broken copy does)
[ $# -ne 0 ] || is "the program of this test builds without a warning" "" "$(grep -v ' notes\{0,1\}$' "$t/built")"

# ---- a map by hand ----
# Loops in loops, one that begins where the one around it does, two that end together, and
# two side by side; a line with two ranges; a gap, which no translator leaves; the routine
# of --check; a path with a newline and a \ in it; and two words of a later version.
cat > "$t/hand" << 'END'
jplmap 1
later than all of this
id 78ba684a06f8aba6d1e30e7fc02cbe7b7dfc731f
build check
file 1 394 0c0c89d3b1937034 a b\nc\\d.j10
file 2 38690 97f2b79fa8a61d07 /lib/print.j10
other words of a later one
func 401000 401040 1 11 17 total
func 401040 401050 2 1 9 print.flush
func 401060 401070 0 0 0 jp10.check_fail
loop 401004 401030 1 12 17 total_loop1
loop 401004 401010 1 12 13 total_loop2 crawl
loop 401014 401030 1 14 17 total_loop3
loop 401018 401020 1 15 16 total_loop4 deep one
loop 401020 401030 1 16 17 total_loop5
loop 401042 401048 2 3 4 print.flush_loop1
line 401000 401004 1 11
line 401004 401018 1 12
line 401018 401040 1 14
line 401040 401048 2 3
line 401048 401050 2 9
end 17
END
grep -v '^later\|^other' "$t/hand" > "$t/known"
for prog in maps checked; do
    is "$prog: a map by hand, written again" "$(cat "$t/known")" "$("$t/$prog" show "$t/hand")"
    is "$prog: each address of it" "114 addresses, 3 functions, 6 loops, 5 lines" "$("$t/$prog" every "$t/hand")"
    "$t/$prog" cut "$t/hand" > "$t/$prog.cut" 2>&1 &
    { "$t/$prog" spoil "$t/hand" > "$t/$prog.spoil" 2>&1; echo $? > "$t/$prog.end"; } &
done
wait
size=$(($(wc -c < "$t/hand")))
for prog in maps checked; do
    is "$prog: cut off after each byte" "the whole: 0" "$(cat "$t/$prog.cut")"
    # (a map that is read wrong can end it with a trap, and then it has counted nothing)
    status=$(cat "$t/$prog.end")
    is "$prog: it comes to its end with each byte changed" 0 "$status"
    [ "$status" -eq 0 ] || continue
    set -- $(cat "$t/$prog.spoil")
    is "$prog: each byte changed ($*)" "$((size * 6)) yes" "$(($1 + $5)) $([ "$1" -gt 0 ] && [ "$5" -gt "$1" ] && echo yes)"
done
is "both builds say the same" "$(cat "$t/maps.spoil")" "$(cat "$t/checked.spoil")"

# ---- each rule broken once ----
# no LINE WHY SED: the map with SED done to it is refused at LINE
no() {
    sed "$3" "$t/hand" > "$t/no"
    is "not a map: $2" "different -5001 at line $1" "$(cmp -s "$t/hand" "$t/no" && echo the same || echo different) $("$t/checked" say "$t/no")"
}
no 1 "version 2" '1s/1/2/'
no 1 "another file" '1s/jplmap/jp10map/'
no 1 "more after the version" '1s/$/ 1/'
no 1 "nothing in it" '1,$d'
no 3 "an ID of 39" '3s/.$//'
no 3 "an ID of 41" '3s/$/0/'
no 3 "large letters in the ID" '3s/a/A/'
no 3 "an ID with more after it" '3s/$/ x/'
no 4 "a second ID" '3p'
no 3 "no ID" '3d'
no 4 "a build of no kind" '4s/check/checks/'
no 5 "a second build" '4p'
no 4 "a file before build" '4d'
no 4 "a function of no file before build" '3a func 401060 401070 0 0 0 jp10.check_fail'
no 5 "files that do not begin at 1" '5s/1/2/'
no 6 "a file number left out" '6s/2/3/'
no 5 "a size that is empty" '5s/394//'
no 5 "15 digits of a checksum" '5s/0c/c/'
no 5 "17 digits of a checksum" '5s/0c/00c/'
no 5 "a path that is empty" '5s/a b.*//'
no 5 "a \\ before another letter" '5s/\\n/\\t/'
no 8 "a function with nothing in it" '8s/401040/401000/'
no 8 "a function that ends before it begins" '8s/401040/400fff/'
no 9 "functions that share one address" '9s/401040/40103f/'
no 9 "functions in another order" '8{h;d};9{G}'
no 9 "a function of a file that is not there" '9s/ 2 1 / 3 1 /'
no 9 "a function without a name" '9s/ print.flush//'
no 9 "a first line after the last" '9s/ 1 9 / 10 9 /'
no 9 "line 0" '9s/ 1 9 / 0 9 /'
no 10 "lines in no file" '10s/0 0 0/0 0 5/'
no 12 "a loop that ends after the one around it" '12s/401010/401031/'
no 13 "a loop that ends after the second around it" '13s/401030/401034/'
no 12 "loops in another order" '12s/401004/401003/'
no 11 "a loop in no file" '11s/ 1 12 17/ 0 0 0/'
no 12 "an own name that is empty" '12s/crawl//'
no 18 "lines that share one address" '18s/401004/401003/'
no 17 "a line in no file" '17s/ 1 11/ 0 0/'
no 17 "a line with more after it" '17s/$/ 11/'
no 17 "an address of 17 digits" '17s/401000/00000000000401000/'
no 17 "large letters in an address" '17s/401004/40100F/'
no 17 "a line number of 19 digits" '17s/11$/0000000000000000011/'
no 17 "a line number below 0" '17s/11$/-11/'
no 17 "two spaces" '17s/ /  /'
no 21 "one entry too few" '7d'
no 23 "one entry too many" '7p'
no 22 "a count that is one too low" '22s/17/16/'
no 4 "a line before build" '4d;5,16d'
no 22 "no end" '22d'
no 23 "more after the end" '22p'
is "a file that is not there" "-2 at line 0" "$("$t/checked" say "$t/none")"
is "a folder" "-21 at line 0" "$("$t/checked" say "$t")"

# ---- no memory, at each place that asks for some ----
awk 'BEGIN { print "jplmap 1\nid 78ba684a06f8aba6d1e30e7fc02cbe7b7dfc731f\nbuild plain"
    for (i = 1; i <= 200; i++) printf "file %d 1 0123456789abcdef f%d\n", i, i
    for (i = 0; i < 3000; i++) printf "func %x %x 1 1 1 f%d\n", 4096 + 2 * i, 4098 + 2 * i, i
    for (i = 0; i < 3000; i++) printf "loop %x %x 1 1 1 l%d\n", 4096 + 2 * i, 4098 + 2 * i, i
    for (i = 0; i < 3000; i++) printf "line %x %x 1 1\n", 4096 + 2 * i, 4098 + 2 * i
    print "end 9200" }' > "$t/large"
is "a large one by hand" "0 at line 0" "$("$t/maps" say "$t/large")"
refused=0
k=1
while [ $k -le 200 ]; do
    tests/tools/stopat fail $k 12 "$t/maps" say "$t/large" > "$t/said" 2> "$t/stopped"
    case $(sed -n 's/^call \([0-9]*\) of .*, status 0$/\1/p' "$t/stopped") in
    1) break ;;
    9 | 25)
        refused=$((refused + 1))
        is "no memory at call $k" "-12 at line 0" "$(cat "$t/said")"
        ;;
    0 | 2 | 3 | 5 | 11) ;;
    *) is "call $k of a large map" "a call the test knows, and a good end" "$(cat "$t/stopped")" ;;
    esac
    k=$((k + 1))
done
is "calls for memory refused ($refused): 20 or more" yes "$([ $refused -ge 20 ] && echo yes)"

# ---- real ones ----
# known MAP NAME: written again it is the same, and each address is found
known() {
    "$t/maps" show "$1" > "$t/again" 2>&1
    is "$2, written again" "" "$(cmp "$1" "$t/again" 2>&1)"
    is "$2, each address" "$(awk '
        function value(h, v, i) { v = 0; for (i = 1; i <= length(h); i++) v = 16 * v + index("0123456789abcdef", substr(h, i, 1)) - 1; return v }
        $1 == "func" { if (!f++) a = value($2); b = value($3) } $1 == "loop" { p++ } $1 == "line" { l++ }
        END { printf "%d addresses, %d functions, %d loops, %d lines", b - a + 2, f, p, l }' "$1")" "$("$t/maps" every "$1" 2>&1)"
}
known self/check.jplmap "the map of self/check"
cp self/samples.j10 "$t/"
cp "$t/maps.j10" "$t/real.j10"
sed -i 's/^program maps/program real/' "$t/real.j10"
for how in "" --check; do
    for tests in 0 1; do
        JP10_TEST_BUILD=$tests ./jp10-seed build $how "$t/real.j10" > "$t/built" 2>&1 || { unbuilt real.j10 "$t/built"; exit 1; }
        known "$t/real.jplmap" "a map with '$how' and test $tests"
        sed -n 3p "$t/real.jplmap" >> "$t/kinds"
    done
done
is "all four kinds were there" "build plain,build test,build check,build check test," "$(tr '\n' ',' < "$t/kinds")"

echo "maps $n"
echo "skipped $skipped"
[ "$fail" -eq 0 ]

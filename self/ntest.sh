#!/bin/sh
# self/ntest.sh - jp10 notes, and the count after a build, against ./jp10-seed.
#
#   sh self/ntest.sh [TRANSLATOR]
#
# What they have to say is written down here, from the paper on notes: each kind, what
# is no note, the count in the four ways to build, the four programs the paper names,
# with the lines it names put back, and that what a note names can be taken out.  Each of
# them is given to ./jp10-seed too, and has to be the same in both.  Then main's own
# tests, tests/notescheck.sh, and random lists of functions that call each other.
# self/ctest.sh compares the notes of every file of the project.  DTEST_FIRST=1 stops at
# the first failure.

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

. self/allowed.sh
t=$(mktemp -d "$TMPDIR/n.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
n=0
failed=0
# is NAME WANT GOT
is() {
    n=$((n + 1))
    [ "$2" != "$3" ] || return 0
    printf 'FAIL %s\n    wanted: %s\n    got:    %s\n' "$1" "$2" "$3"
    failed=$((failed + 1))
    [ -z "${DTEST_FIRST:-}" ] || exit 1
}
# on TRANSLATOR ARGUMENTS: what it does, after ./jp10-seed has done the same
: > "$t/other"
on() {
    shift
    "$root/jp10-seed" "$@" > "$t/c.out" 2> "$t/c.err"
    cs=$?
    "$tr" "$@" > "$t/j.out" 2> "$t/j.err"
    js=$?
    # (but for what self/allowed.list has)
    sed "$allowed" "$t/j.err" > "$t/j.same"
    { [ $cs = $js ] && cmp -s "$t/c.out" "$t/j.out" && cmp -s "$t/c.err" "$t/j.same"; } || {
        echo "FAIL ./jp10-seed $* is another: status $cs and $js"
        diff "$t/c.out" "$t/j.out" | head -n 4
        diff "$t/c.err" "$t/j.err" | head -n 4
    } >> "$t/other"
    cat "$t/j.out"
    cat "$t/j.err" >&2
    return $js
}

mkdir "$t/w"
cd "$t/w" || exit 2
new() { rm -rf "$t/w"/*; }
file() { cat > "$1.j10"; }
count() {
    case $1 in
        0) ;;
        1) echo "1 note" ;;
        *) echo "$1 notes" ;;
    esac
}
# list NAME FILE: jp10 notes FILE says what is on standard input, and nothing else
list() {
    cat > "$t/want"
    on "$tr" notes "$2.j10" > "$t/out" 2> "$t/err"
    is "$1: status" 0 $?
    is "$1" "$(cat "$t/want")" "$(cat "$t/out")"
    is "$1: standard error" "" "$(cat "$t/err")"
}
# notes NAME: the same for p.j10, and the count after each of the four builds
notes() {
    list "$1" p
    lines=$(grep -c . "$t/want")
    for mode in 0: 0:--check 1: 1:--check; do
        flag=${mode#*:}
        JP10_TEST_BUILD=${mode%%:*} on "$tr" build $flag p.j10 > "$t/out" 2> "$t/err"
        is "$1: build $mode" 0 $?
        is "$1: count $mode" "$(count "$lines")" "$(grep -E '^[0-9]+ notes?$' "$t/err")"
        [ "$lines" = 0 ] || is "$1: count last $mode" "$(count "$lines")" "$(sed '/^jp10: note: [0-9]* asm block/,$d' "$t/err" | tail -n 1)"
        is "$1: build's standard output $mode" "" "$(cat "$t/out")"
    done
}

# ---- function never called

new
file p << 'END'
program p
use print

functions
    start()
    used()
    one()
    two()
    three()
    ping()
    pong()
    itself()
    by_asm()
    dead_asm()
        changes rax
    by_dead_asm()

code
function start {
    call used()
    asm changes rax {
        leaq by_asm(%rip), %rax
    }
    call exit(0)
}
function used { return }
function one { call two() }
function two { call three() }
function three { return }
function ping { call pong() }
function pong { call ping() }
function itself { call itself() }
function by_asm { return }
function dead_asm {
    asm changes rax {
        leaq by_dead_asm(%rip), %rax
    }
}
function by_dead_asm { return }
END
notes "never called" << 'END'
p.j10:2: library unneeded: print
p.j10:7: function never called: one
p.j10:8: function never called: two
p.j10:9: function never called: three
p.j10:10: function never called: ping
p.j10:11: function never called: pong
p.j10:12: function never called: itself
p.j10:14: function never called: dead_asm
p.j10:16: function never called: by_dead_asm
END
sed 's/leaq by_asm(%rip), %rax/.ascii "\\0"/' p.j10 > q.j10
mv q.j10 p.j10
notes "never called, with a backslash" << 'END'
p.j10:2: library unneeded: print
END

# A callback handed to C, what it calls, and one that is handed over nowhere
new
file p << 'END'
program p
use clib

buffers cells : u8[8]

functions
    start()
    callback handed(rdi a: reads *u8, rsi b: reads *u8)
        returns rax i32
    callback forgotten(rdi a: reads *u8, rsi b: reads *u8)
        returns rax i32
    from_c()
    from_none()

code
function start {
    call qsort(cells, 2, 4, handed)
    call exit(0)
}
function handed {
    call from_c()
    return 0
}
function forgotten {
    call from_none()
    return 0
}
function from_c { return }
function from_none { return }
END
cat > clib.j10 << 'END'
library clib

functions
    public c qsort(base: *u8, count: u64, size: u64, compare: callback)
    public c labs(n: i64) returns i64
END
notes "callbacks" << 'END'
p.j10:10: function never called: forgotten
p.j10:13: function never called: from_none
END

# ---- a library of the program's folder: what is reached, public or private, and
# the lists and names of what is

new
file p << 'END'
program p
use print
use mine

functions
    start()
    dead()
        changes rax, rcx
        changes seen

code
function start {
    call pub_used()
    call exit(0)
}
function dead { call pub_dead() }
END
file mine << 'END'
library mine

data    public seen : i64 = 0
        hidden : i64 = 0
        public limit : i64 = 9

functions
    public pub_used()
        uses    limit
        changes rax, rcx
        changes seen, hidden
    public pub_dead()
        changes rax, rcx
        changes seen
    public pub_not()
        changes rax, rcx
    private_used()
        changes rax
    private_not()

code
function pub_used {
    regs rax kept  : i64
         rax extra : i64
    call private_used()
    mov 1, seen
    mov 1, hidden
    mov 2, kept
}
function pub_dead {
    regs rax gone : i64
         rax zero : i64
    mov 0, zero
}
function pub_not {
    regs rax spare : i64
         rax zero  : i64
    mov 0, zero
}
function private_used {
    regs rax zero : i64
    mov 0, zero
}
function private_not { return }
END
notes "a library" << 'END'
p.j10:2: library unneeded: print
p.j10:7: function never called: dead
mine.j10:4: data never read: hidden
mine.j10:9: uses never read: limit
mine.j10:12: library function unreached: pub_dead
mine.j10:14: changes never written: seen
mine.j10:15: library function unreached: pub_not
mine.j10:19: library function unreached: private_not
mine.j10:24: name never used: extra
mine.j10:31: name never used: gone
END
list "a library alone" mine << 'END'
mine.j10:4: data never read: hidden
mine.j10:9: uses never read: limit
mine.j10:14: changes never written: seen
mine.j10:19: function never called: private_not
mine.j10:24: name never used: extra
mine.j10:31: name never used: gone
mine.j10:36: name never used: spare
END

# ---- three files, one of them used by the two others, and the order in a line

new
file p << 'END'
program p
use zeta
use alpha
use common

data    total : i64 = 0
        rate  : i64 = 0

functions
    start()
    f()
        changes total, rcx, rate, rdx

code
function start {
    call f()
    call z()
    call a()
    call exit(0)
}
function f { return }
END
for lib in zeta alpha; do
    printf 'library %s\nuse common\n\ndata    left : i64 = 0\n\nfunctions\n    public %s()\n\ncode\nfunction %s { call c() }\n' $lib ${lib%"${lib#?}"} ${lib%"${lib#?}"} > $lib.j10
done
printf 'library common\n\ndata    b_first : i64 = 0\n        a_second : i64 = 0\n\nfunctions\n    public c()\n\ncode\nfunction c { return }\n' > common.j10
notes "the order" << 'END'
p.j10:6: data never read: total
p.j10:7: data never read: rate
p.j10:12: changes never written: rcx
p.j10:12: changes never written: rdx
p.j10:12: changes never written: total
p.j10:12: changes never written: rate
common.j10:3: data never read: b_first
common.j10:4: data never read: a_second
zeta.j10:4: data never read: left
alpha.j10:4: data never read: left
END

list "a library alone, and not what it uses" zeta << 'END'
zeta.j10:4: data never read: left
END

# ---- data never read

# row LISTED LINES...: start with these lines, and whether v or w is listed
row() {
    want=$1
    shift
    {
        cat << 'END'
program p
use print

struct  Pair { a: i64, b: i64 }
data    v : i64 = 5
        w : i64[4] = { 1, 2, 3, 4 }
        h : i32 = 5
        q : *i64 = 0
        x : f64 = 1.5
buffers s : Pair

functions
    start()
    take(rdi n: i64)
    give()
        returns rax i64
        uses    v

code
function start {
    regs rbx a : i64
         r12 p : *i64
         r13 b : i64
         xmm1 f : f64

    mov 1, a
    mov 2, b
END
        for line in "$@"; do printf '    %s\n' "$line"; done
        echo '    call exit(0)'
        echo '}'
        echo 'function take { return }'
        if [ "$give" = 1 ]; then echo 'function give { return v }'; else echo 'function give { return 1 }'; fi
    } > p.j10
    on "$tr" notes p.j10 > "$t/out" 2> "$t/err"
    is "data: status: $*" "0" "$?$(cat "$t/err")"
    is "data: $*" "$want" "$(sed -n 's/^.*: data never read: //p' "$t/out" | tr '\n' ' ')"
}
give=0
row "v w h q x s "
for op in "mov a, v" "add 1, v" "sub 1, v" "inc v" "dec v" "neg v" "and 1, v" "or 1, v" "xor 1, v" "not v" "shl 1, v" "sar 1, v" "rol 1, v" "imul 3, v"; do
    row "v w h q x s " "$op"
done
row "v w h q x s " "mov 1, w[a]" "inc w[2]" "mov 3, s.b" "addsd 2.0, x" "mov 0, q"
row "v w h q x s " "idiv 7, a -> v, _"
row "v w h q x s " "fit a, h" "je { call exit(1) }"
for op in "add 1, v" "sub 1, v" "inc v" "dec v" "neg v" "and 1, v" "or 1, v" "xor 1, v"; do
    row "w h q x s " "$op" "je { call exit(1) }"
    case $op in
        and*|or*|xor*) ;;
        *) row "w h q x s " "$op" "mov 1, b" "jo { call exit(1) }" ;;
    esac
    row "w h q x s " "$op" "mov 1, b" "jl { call exit(1) }"
    row "v w h q x s " "$op" "cmp 0, a" "je { call exit(1) }"
    row "w h q x s " "cmp 0, a" "je {" "    $op" "    jl { call exit(1) }" "} else {" "    $op" "}"
done
row "w h q x s " "loop {" "    dec v" "} jne"
for op in "mov v, a" "cmp 3, v" "cmp v, a" "test 1, v" "if v = 1 { mov 1, b }" "if a < v { mov 1, b }" "call take(v)" "mov w[v], b" "add v, a" "idiv v, a -> a, _" "lea v, p" "push v" "mov v, v"; do
    case $op in
        *w\[*) row "h q x s " "$op" ;;
        push*) ;;
        *) row "w h q x s " "$op" ;;
    esac
done
row "v h q x s " "lea w, p"
row "v h q x s " "mov w[1], a"
row "v w h q x " "mov s.b, a"
row "v w h x s " "mov 1, q[0]"
row "v w h q s " "mov x, f"
row "v w h q s " "if x > 1.0 { mov 1, b }"
row "w h q x s " "asm uses v {" "    nop" "}"
row "w h q x s " "asm changes v {" "    nop" "}"
row "w h q x s " "asm {" "    .ascii \"v\"" "}"
row "v w h q x " "asm {" "    .ascii \"s\"" "}"
row "v w h q x s " "asm {" "    .ascii \"vs v2\"" "}"
row "" "asm changes rax {" "    .ascii \"\\\\0\"" "}"
give=1
row "w h q x s "
give=0

# ---- name never used

new
file p << 'END'
program p
use print

struct  Two { a: i64, b: i64 }

functions
    start()
    f(rdi given: i64)
        returns rax back: i64
        changes rcx, rdx, xmm1, xmm2

code
function start {
    regs rbx none  : i64
         rbx wrote : i64
         r12 zero  : i64
         r13 at    : i64
         r14 ptr   : *i64
         r15 asm1  : i64
         rbp asm2  : i64
         r10 cell  : i64
         rcx got   : i64
    stack s_none  : i64
          s_wrote : i64
          s_lea   : i64
          s_big   : i64[100]
          s_item  : i64[4]
          s_two   : Two
          s_field : Two
          s_in    : i64
          a       : i64

    mov 1, wrote
    mov 0, zero
    mov zero, got
    mov 0, at
    lea s_lea, ptr
    mov 5, ptr[at]
    mov 1, s_wrote
    mov 1, s_item[2]
    mov 1, s_field.b
    mov 0, asm1
    asm changes r10 {
        jmp 1f
        .ascii "s_in asm2"
    1:  nop
    }
    mov f(2), got
    call exit(0)
}
function f {
    regs rcx cell : i64
    mov 1, back
}
END
notes "names" << 'END'
p.j10:2: library unneeded: print
p.j10:10: changes never written: rcx
p.j10:10: changes never written: rdx
p.j10:10: changes never written: xmm1
p.j10:10: changes never written: xmm2
p.j10:14: name never used: none
p.j10:21: name never used: cell
p.j10:23: name never used: s_none
p.j10:26: name never used: s_big
p.j10:28: name never used: s_two
p.j10:31: name never used: a
p.j10:52: name never used: cell
END

# ---- library unneeded

new
for lib in one two three four five six; do
    case $lib in
        one) printf 'library one\n\nfunctions\n    public f1()\n\ncode\nfunction f1 { return }\n' ;;
        two) printf 'library two\n\nconst   public C2 = 2\n' ;;
        three) printf 'library three\n\nstruct  public S3 { size: i64 }\n' ;;
        four) printf 'library four\n\ndata    public v4 : i64 = 4\n' ;;
        five) printf 'library five\n\ntext    public t5 = "five"\n' ;;
        six) printf 'library six\n\nbuffers public b6 : u8[16]\n' ;;
    esac > $lib.j10
done
# with BODY..., in a program that uses all six
with() {
    use=$1
    data=$2
    reads=
    fills=
    # Its lists have to name what it reads and fills.
    case $3 in
        *v4*) reads="        uses    v4
" ;;
        *b6*) fills=", b6" ;;
    esac
    shift 2
    {
        printf 'program p\n'
        printf 'use %s\n' one two three four five six
        printf 'struct  S0 { f1: i64, C2: i64, S3: i64, v4: i64, t5: i64, b6: i64 }\n'
        printf 'data    d0 : S0 = { f1 = 1, C2 = offsetof(S0, S3) }\n%s\n' "$data"
        printf 'functions\n    start()\n    dead()\n%s        changes rax, rcx%s\n\ncode\nfunction start {\n    regs rax n : i64\n    mov d0.v4, n\n    mov d0.b6, n\n    call exit(0)\n}\nfunction dead {\n    regs rax n : i64\n         rax q : reads *u8\n' "$reads" "$fills"
        for line in "$@"; do printf '    %s\n' "$line"; done
        echo '}'
    } > p.j10
    on "$tr" notes p.j10 > "$t/out" 2> "$t/err"
    is "library: status: $*" "0" "$?$(cat "$t/err")"
    is "library: $data $*" "$use" "$(sed -n 's/^.*: library unneeded: //p' "$t/out" | tr '\n' ' ')"
}
with "one two three four five six " ""
with "two three four five six " "" "call f1()"
with "one three four five six " "" "mov C2 + 1, n"
with "one three four five six " "        d1 : i64[C2] = { 1, 2 }"
with "one two four five six " "        d1 : S3 = { size = 1 }"
with "one two four five six " "" "mov sizeof(S3), n"
with "one two four five six " "" "mov offsetof(S3, size), n"
with "one two three five six " "" "mov v4, n"
with "one two three four six " "" "lea t5, q"
with "one two three four five " "" "lea b6, q"
with "two three four five six " "" "asm changes rax, rcx {" "    call f1" "}"

# ---- the other features of 2.0: a call in a test, else if and trap

new
file p << 'END'
program p
use print

data    one : i64 = 1
        two : i64 = 2
        three : i64 = 3

functions
    start()
    f(rdi n: i64)
        returns rax i64
    after()
    dead(rdi n: i64)
        returns rax i64

code
function start {
    regs rbx used : i64
         r12 idle : i64
    mov 1, used
    if f(used) = 2 {
        mov 1, one
    } else if two = 3 {
        inc three
    } else if f(two) = 5 && used < 2 {
        trap
        call after()
    }
    call exit(0)
}
function f { return n }
function after { return }
function dead {
    if f(n) = 1 { return 1 }
    return 0
}
END
list "2.0" p << 'END'
p.j10:2: library unneeded: print
p.j10:4: data never read: one
p.j10:6: data never read: three
p.j10:13: function never called: dead
p.j10:19: name never used: idle
END

# A program has to name what its libraries use: only when strbuf's line is gone is
# heap's of no use.  A library's own lines count by themselves, and one with
# nothing public may be there for its link line.
new
file p << 'END'
program p
use print
use strbuf
use heap
use linked
use own

functions
    start()

code
function start {
    call own()
    call print("done\n")
    call exit(0)
}
END
printf 'library linked\n\nlink lib m\n' > linked.j10
printf 'program p\nuse print\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call eprint("")\n    call exit(0)\n}\n' > one.j10
list "eprint, and nothing in it" one < /dev/null
for word in print eprint; do
    printf 'program p\nuse print\n\nfunctions\n    start()\n\ncode\nfunction start {\n    if %s("a") > 0 { call exit(1) }\n    call exit(0)\n}\n' $word > one.j10
    list "$word, only in a test" one < /dev/null
done
printf 'library own\nuse heap\nuse linked\n\nfunctions\n    public own()\n\ncode\nfunction own { return }\n' > own.j10
sed 's/^use heap$/#/' own.j10 > own2 && cp own.j10 own1 && cp own2 own.j10
notes "strbuf and heap" << 'END'
p.j10:3: library unneeded: strbuf
END
sed 's/^use strbuf$/#/' p.j10 > q && mv q p.j10
notes "heap alone" << 'END'
p.j10:4: library unneeded: heap
END
cp own1 own.j10
notes "a library's own use line" << 'END'
own.j10:2: library unneeded: heap
END

# ---- a mistake, and the command line

new
printf 'program p\n\nfunctions\n    start()\n    f()\n\ncode\nfunction start {\n    mov 1, what\n}\nfunction f { return }\n' > p.j10
"$tr" check p.j10 > "$t/out" 2> "$t/want"
on "$tr" notes p.j10 > "$t/out" 2> "$t/err"
is "a mistake: status" 1 $?
is "a mistake" "$(cat "$t/want")" "$(cat "$t/err")"
is "a mistake: standard output" "" "$(cat "$t/out")"
on "$tr" build p.j10 2>&1 | grep -E '^[0-9]+ note' > "$t/out"
is "a mistake: no count" "" "$(cat "$t/out")"
for name in none.j10 p.c .; do
    "$tr" check $name > /dev/null 2> "$t/want"
    on "$tr" notes $name > "$t/out" 2> "$t/err"
    is "$name: status" 1 $?
    is "$name" "$(cat "$t/want")" "$(cat "$t/err")"
done
on "$tr" notes --check p.j10 > "$t/out" 2> "$t/err"
is "--check: status" 1 $?
is "--check" "jp10: error: --check works with build, run, asm, asks and time, not notes
    Write it as: jp10 build --check FILE" "$(cat "$t/err")"
for words in "" "p.j10 p.j10"; do
    on "$tr" notes $words > "$t/out" 2> "$t/err"
    is "words: status" 2 $?
    is "usage" "       jp10 public LIBRARY                      a library's public declarations
       jp10 notes FILE                         what the program has and does not need" "$(grep -A 1 'jp10 public' "$t/err")"
done

# ---- warnings: check prints them, notes does not, and the count is after them

new
cp "$root"/tests/warnings/*.j10 .
for w in *.j10; do
    on "$tr" notes "$w" > "$t/out" 2> "$t/err"
    is "$w: standard error" "0" "$?$(cat "$t/err")"
    is "$w: the two warnings" "$("$tr" check "$w" 2>&1 | grep -c 'but .* never \(reads\|changes\) it$')" "$(grep -c ': \(uses never read\|changes never written\): ' "$t/out")"
done
rm -f "$t/w"/*

printf 'program p\nuse print\n\nfunctions\n    start()\n    f()\n        changes rcx\n\ncode\nfunction start {\n    call f()\n    call print("ran\\n")\n    call exit(0)\n}\nfunction f { return }\n' > p.j10
on "$tr" build p.j10 2> "$t/err"
is "a warning, then the count" "p.j10:7: warning: rcx is in the changes of f, but f never changes it
    Remove it from the list.
1 note" "$(cat "$t/err")"
for c in run check asm; do
    on "$tr" $c p.j10 > "$t/out" 2>&1
    is "$c: no count" "0 0" "$? $(grep -cE '^[0-9]+ notes?$' "$t/out")"
done
# A build that fails late counts nothing either.
PATH=/nowhere "$tr" build p.j10 > "$t/out" 2> "$t/err"
is "no as: status" 1 $?
is "no as: no count" 0 "$(grep -c '^1 note$' "$t/err")"

# ---- it writes nothing and starts nothing

rm -f p
touch -d '2 days ago' p.j10
before=$(ls -la --time-style=full-iso)
PATH=/nowhere "$tr" notes p.j10 > "$t/out" 2> "$t/err"
is "no tools" "0 p.j10:7: changes never written: rcx" "$?$(cat "$t/err") $(cat "$t/out")"
is "the folder" "$before" "$(ls -la --time-style=full-iso)"

# ---- the four programs the paper names: nothing is left in them, and all of it is
# listed in a copy that tests/notesback.sh puts the lines back into

cd "$root" || exit 2
is "tests/notesback.sh" "0 " "$(sh tests/notesback.sh "$t/back" 2>&1; echo "$? ")"
# (xdemo needs strbuf again, as the xconn put back uses it)
sed '1,/^use /s/^use /use strbuf\n&/' apps/jpterm/xdemo.j10 > "$t/back/apps/jpterm/xdemo.j10"
is "lines put back" "25 13 12 4" "$(echo $(for p in jpterm mdedit lightwall walltext; do grep -c . "$t/back/$p.want"; done))"
for p in apps/jpterm/jpterm apps/mdedit/mdedit games/lightwall/lightwall games/lightwall/walltext; do
    on "$tr" notes $p.j10 > "$t/out" 2> "$t/err"
    is "$p: status" 0 "$?$(cat "$t/err")"
    is "$p" "" "$(grep -v ': library function unreached: ' "$t/out")"
    cd "$t/back" || exit 2
    on "$tr" notes $p.j10 > "$t/out" 2> "$t/err"
    is "$p, put back: status" 0 "$?$(cat "$t/err")"
    is "$p, put back" "$(cat "${p##*/}.want")" "$(grep -v ': library function unreached: ' "$t/out" | LC_ALL=C sort)"
    cd "$root" || exit 2
done
# self/ itself has nothing left over: what is in ptree.j10 and scan.j10 for another program only.
for p in check parse read; do
    on "$tr" notes self/$p.j10 > "$t/out" 2> "$t/err"
    is "self/$p.j10: status" 0 "$?$(cat "$t/err")"
    is "self/$p.j10" "" "$(grep -v ': library function unreached: ' "$t/out")"
done

# ---- What is listed can be taken out: ./jp10-seed builds the program
# without all of it, and in games/ without each alone.

# without WHICH PROGRAM: $t/list has FILE:LINE of each line that goes
without() {
    rm -rf "$t/w"
    mkdir "$t/w"
    cp "${2%/*}"/*.j10 "$t/w"
    for file in $(cut -d: -f1 "$t/list" | sort -u); do
        awk -v file="$file" '
            FNR == NR { split($0, at, ":"); if (at[1] == file) gone[at[2]] = 1; next }
            FNR in gone { if ($1 == "regs" || $1 == "stack") first = $1; print "#"; next }
            # The first name of a section gives its word to the next one.
            first != "" && NF && $1 !~ /^#/ {
                if ($0 ~ /^ +([a-z0-9]+ +)?[A-Za-z_0-9]+ *: /) sub(/^ +/, "    " first " ")
                first = ""
            }
            { print }' "$t/list" "$t/w/$file" > "$t/new"
        mv "$t/new" "$t/w/$file"
    done
    b=${2##*/}
    (cd "$t/w" && "$root/jp10-seed" build "$b") > /dev/null 2> "$t/err"
    is "$2 without $1" 0 "$?$(grep error "$t/err")"
}
for p in apps/jpterm/jpterm apps/jpterm/xdemo apps/mdedit/mdedit apps/mdedit/mdshow games/lightwall/lightwall games/lightwall/walltext self/asm/small docs/examples/reference; do
    # (those that are cleaned up, in the copy with the lines put back)
    case $p in
        */mdshow | self/* | docs/*) cd "$root" || exit 2 ;;
        *) cd "$t/back" || exit 2 ;;
    esac
    on "$tr" notes $p.j10 | sed -n "s,^${p%/*}/\(.*:[0-9]*\): \(library unneeded\|name never used\): .*$,\1,p" > "$t/list"
    is "$p has some" yes "$([ -s "$t/list" ] && echo yes)"
    without "all of them" $p.j10
    case $p in
        games/*)
            for one in $(cat "$t/list"); do
                echo "$one" > "$t/list"
                without "$one" $p.j10
            done ;;
    esac
done

# ---- registers and a variable on one line of changes

# Each note has a number of its own among those of its kind on the line.  Two with the same
# one end jp10 with an internal error: no program makes them, but a mistake in jp10 can.
cd "$t/w" || exit 2
new
file both <<'E'
program both

data    count : i64 = 0

functions
    start()
    idle()
        changes rax, rcx, count

code
function idle {
    return
}
function start {
    regs rax n : i64
    call idle()
    mov count, n
    call exit(0)
}
E
list "two registers and a variable in one list" both <<'E'
both.j10:8: changes never written: rax
both.j10:8: changes never written: rcx
both.j10:8: changes never written: count
E

# ---- thousands of notes: in order, and finding them takes little more than the check

# many N M: M functions that nothing calls below N variables that nothing reads.  The notes on
# the functions are found first, and come last.
many() {
    awk -v n="$1" -v m="$2" 'BEGIN {
        print "program many\n"
        for (i = 1; i <= n; i++) printf "%s v%d : i64 = %d\n", i == 1 ? "data   " : "       ", i, i
        print "\nfunctions"
        for (i = 1; i <= m; i++) printf "    f%d()\n", i
        print "    start()\n\ncode"
        for (i = 1; i <= m; i++) printf "function f%d { return }\n", i
        print "function start { call exit(0) }"
    }'
}
cd "$t/w" || exit 2
new
many 20000 20000 > mixed.j10
many 40000 0 > plain.j10
on "$tr" notes mixed.j10 > "$t/out" 2> "$t/err"
is "40,000 notes" "0 40000 data never read: v1 function never called: f20000" \
    "$? $(wc -l < "$t/out") $(head -n 1 "$t/out" | cut -d ' ' -f 2-) $(tail -n 1 "$t/out" | cut -d ' ' -f 2-)"
# The processor time of notes beside that of check, on one file: about the same.  With each
# note compared with all before it, notes took 6 and 30 times as long.  Once in five tries is
# enough, as other programs run too.
for one in mixed plain; do
    for try in 1 2 3 4 5; do
        took=
        for what in check notes; do
            # (times has what the children of this one shell took, on its second line)
            ( (ulimit -t 20; exec "$tr" $what $one.j10) > "$t/out" 2> "$t/err" && times > "$t/times") || took="$took failed"
            took="$took $(tail -n 1 "$t/times")"
        done
        slow=$(echo "$took" | awk '
            function seconds(t,  part) { split(t, part, /[ms]/); return part[1] * 60 + part[2] }
            /failed/ { print; exit }
            { a = seconds($1) + seconds($2); b = seconds($3) + seconds($4)
              if (a <= 0 || b >= 3 * a) print "notes takes " b " s, and check " a }')
        [ -n "$slow" ] || break
    done
    is "the time of notes, $one" "" "$slow"
done

# ---- main's own tests; self/ntest.sh takes things out by itself, above

cd "$root" || exit 2
like_c "$tr" "$t/as_main"
for part in kinds count mistakes found; do
    is "tests/notescheck.sh $part" "0 " "$(sh tests/notescheck.sh "$t/as_main" "$t/main" $part 2>&1; echo "$? ")"
done
# (the note on asm blocks: that one looks for lib/ beside the translator)
mkdir "$t/beside" && ln -s "$root/lib" "$t/beside/lib" && ln -s "$tr" "$t/beside/jp10"
is "tests/notescheck.sh asm" "0 " "$(sh tests/notescheck.sh "$t/beside/jp10" "$t/main" asm 2>&1; echo "$? ")"
# The message for a library there is not names those there are, all of them.
is "tests/liblist.sh" "$(ls lib/*.j10 | while read -r f; do n=$(basename "$f" .j10); grep -qx "library $n" "$f" && echo "$n"; done | wc -l) libraries 0" "$(echo $(sh tests/liblist.sh "$tr" "$t/liblist" 2>&1; echo $?))"
for seed in $(seq 1 "${NTEST_SEEDS:-40}"); do
    awk -v seed="$seed" -v dir="$t/w" -f tests/lists/random.awk
    on "$tr" notes "$t/w/p.j10" > "$t/out" 2> "$t/err"
    is "random lists, seed $seed" "0 $(wc -l < "$t/w/want")" "$? $(grep -c 'changes never written: \|uses never read: ' "$t/out")"
done

n=$((n + 1))
cat "$t/other"
[ ! -s "$t/other" ] || { failed=$((failed + 1)); [ -z "${DTEST_FIRST:-}" ] || exit 1; }

echo "notes-cases $n"
echo "notes-failed $failed"
[ "$failed" -eq 0 ]

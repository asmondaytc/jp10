#!/bin/sh
# self/dtest.sh - the command line of self/check against ./jp10-seed's.
#
#   sh self/dtest.sh [TRANSLATOR]
#
# Each case is run by both, and the status, what it prints and its messages
# have to be the same, and so does the program, when it builds one.  Then
# tests/build-files.sh runs with self/check: what a build does to the files
# beside the source, what it says when as, ld or gcc fail, and what is left
# when a signal stops it.  self/broken.sh gives a TRANSLATOR to try, and
# DTEST_FIRST=1, which stops at the first difference.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="${TMPDIR:-self/scratch}"
C=$PWD/jp10-seed
J=$PWD/${1:-self/check}
if [ -z "${JP10_BUILT:-}" ] && [ $# = 0 ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
make -s tests/tools/noreap tests/tools/nochld || exit 2      # for tests/build-files.sh
d=$(mktemp -d)
trap 'chmod -R u+rwx "$d"; rm -rf "$d"' EXIT
D=$(cd "$d" && pwd)
export TMPDIR="$D/tmp"
mkdir "$TMPDIR" "$D/w"

cases=0
fail=0
. self/skip.sh
. self/allowed.sh
# What same runs with: the folder, settings for env, and standard input.
IN=$PWD
E=
FROM=/dev/null
# A program it builds, to compare, or nothing.
MADE=

# A translator that goes round for ever is ended by the processor time it takes, and
# its status is 152.  Processor time may decide that, and time on the clock may not:
# a busy computer makes a good translator wait, which the clock counts, but gives it
# no more work to do.  A good one needs well under a second of these 10.
# self/broken.sh asks for the 152 in the rows that say so, and reads it in SPENT.
bound() { ulimit -c 0; ulimit -S -t 10; }
spent() { [ "$1" != 152 ] || [ -z "${SPENT:-}" ] || echo "$2" >> "$SPENT"; }

# one NAME TRANSLATOR ARGUMENTS...
one() {
    n=$1
    shift
    [ -z "$MADE" ] || rm -f "$MADE"
    (cd "$IN" && bound && exec env $E "$@") > "$D/$n.out" 2> "$D/$n.raw" < "$FROM"
    ended=$?
    spent $ended "$what"
    echo "status $ended" >> "$D/$n.out"
    # Its own folder has another name each time.
    sed 's/jp10-build-[A-Za-z0-9]*/jp10-build-X/g' "$D/$n.raw" > "$D/$n.err"
    # (but for what self/allowed.list has)
    [ $n = c ] || { sed "$allowed" "$D/$n.err" > "$D/$n.raw"; cp "$D/$n.raw" "$D/$n.err"; }
    rm -f "$D/$n.made"
    if [ -n "$MADE" ] && [ -f "$MADE" ]; then cp "$MADE" "$D/$n.made"; else : > "$D/$n.made"; fi
    # Without a guardian (JP10_NO_GUARD=1) the folder of a build that was stopped is there.
    if [ "${JP10_NO_GUARD:-}" = 1 ] && [ "$ended" != 0 ]; then rm -rf "$TMPDIR"/jp10-*; fi
    ls -A "$TMPDIR" >> "$D/$n.out"
}

# same WHAT ARGUMENTS...
same() {
    what=$1
    shift
    one c "$C" "$@"
    one j "$J" "$@"
    cases=$((cases + 1))
    if ! cmp -s "$D/c.out" "$D/j.out" || ! cmp -s "$D/c.err" "$D/j.err" || ! cmp -s "$D/c.made" "$D/j.made"; then
        fail=$((fail + 1))
        echo "FAIL $what"
        diff "$D/c.err" "$D/j.err" | head -n 10
        diff "$D/c.out" "$D/j.out" | head -n 10
        cmp "$D/c.made" "$D/j.made"
        [ -z "${DTEST_FIRST:-}" ] || exit 1
    fi
}
# built NAME WHAT ARGUMENTS...: the same, and what is at NAME after it
built() {
    MADE=$1
    shift
    same "$@"
    MADE=
}

# ---- the commands and their arguments
H=tests/hello.j10
same "nothing"
same "--version" --version
same "--version and more" --version x
same "a command there is not" compile $H
same "a command there is not, on a name that is wrong" compile tests/hello.expected
for cmd in build run asm check regs names public; do
    same "$cmd, and nothing" $cmd
    same "$cmd of a folder" $cmd tests
    same "$cmd of a folder with a /" $cmd tests/
    same "$cmd of a file that is not there" $cmd tests/nothing.j10
    same "$cmd of a name that is wrong" $cmd tests/hello.expected
    same "$cmd of a name that is only .j10" $cmd .j10
    same "$cmd of a name with a ' in it" $cmd "tests/it's.j10"
done
for cmd in build asm check regs names public where compile; do
    same "$cmd with one argument too many" $cmd $H 3 4 5 6
    same "$cmd --check" $cmd --check
    same "$cmd FILE --check" $cmd $H --check
done
for cmd in check regs names public where compile; do
    same "$cmd --check FILE" $cmd --check $H
done
same "--check twice" asm --check --check $H
same "asm --check FILE and more" asm --check $H x
same "asm --check of a folder" asm --check tests
same "check" check $H
same "check of a library" check lib/print.j10
same "asm" asm $H
same "asm --check" asm --check tests/wc.j10
same "asm of a library" asm lib/strings.j10
for cmd in build run names; do
    same "$cmd of a library" $cmd lib/print.j10
done
same "where of a library" where lib/print.j10 90 k
same "public" public lib/strings.j10
same "public of a program" public $H
same "public and more" public lib/strings.j10 x
same "names" names tests/errors/check_name_unknown.j10

# ---- the editor's
for line in 27 0 -1 +27 27x x "" " 27" 99999; do
    same "regs FILE '$line'" regs tests/wc.j10 "$line"
    same "where FILE '$line' lines" where tests/wc.j10 "$line" lines
done
same "regs of every line" regs tests/wc.j10
same "where, a system call" where tests/wc.j10 66 exit
same "where, and no name" where tests/wc.j10 66
sed 's/lines/rows/g; 1a # one more line' tests/wc.j10 > "$D/unsaved"
FROM=$D/unsaved
same "asm --text" asm --text tests/wc.j10
same "regs --text" regs --text tests/wc.j10
same "regs --text FILE LINE" regs --text tests/wc.j10 28
same "where --text" where --text tests/wc.j10 28 rows
same "asm --text of a file that is not there" asm --text tests/nothing.j10
same "check --text" check --text tests/wc.j10
same "names --text" names --text tests/wc.j10
same "build --text" build --text tests/wc.j10
head -c 200000 /dev/zero | tr '\0' '#' > "$D/long"
FROM=$D/long
same "asm --text of one long comment" asm --text tests/wc.j10
{ cat tests/wc.j10; for k in 1 2 3 4 5 6 7 8; do sed 's/^/# /' lib/print.j10; done; } > "$D/large"
FROM=$D/large
same "asm --text of a large file" asm --text tests/wc.j10
FROM=/dev/null
same "asm --text of nothing" asm --text tests/wc.j10

# ---- what the environment says
E=JP10_SYSCALLS=tests/nothing.syscalls
same "JP10_SYSCALLS, a file that is not there" check $H
E=JP10_SYSCALLS=
same "JP10_SYSCALLS, empty" check $H
for t in 1 0 11 ""; do
    E=JP10_TEST_BUILD=$t
    for cmd in check asm names public; do
        same "JP10_TEST_BUILD='$t' $cmd" $cmd lib/strings.j10
    done
done
E="JP10_TEST_BUILD=1 JP10_SYSCALLS=/dev/null"
same "no system calls" check $H
E="-u PWD"
same "no PWD" public "$PWD/$H"
E=

# A path in a message is shorter inside the folder it runs in.
cat > "$D/two.j10" << 'END'
library two

functions
    public write2(rdi n: i64)

code
function write2 {
}
END
cat > "$D/clash.j10" << 'END'
program clash
use two

functions
    write2()
    start()

code
function write2 {
}
function start {
    call exit(0)
}
END
sed 's/program clash/program notlib/; s/use two/use clash/' "$D/clash.j10" > "$D/notlib.j10"
same "public, of a program with its whole path" public "$D/clash.j10"
same "a name a library has too, with its whole path" asm "$D/clash.j10"
mkdir "$D/w2"
cp "$D/clash.j10" "$D/two.j10" "$D/w2/"
IN=$D/w
same "public, of a program in a folder whose name starts so" public "$D/w2/clash.j10"
IN=$PWD
same "a program used as a library, with its whole path" asm "$D/notlib.j10"

# ---- one name twice: the first one is found, the program's own before a library's
mkdir "$D/n"
IN=$D/n
# lib NAME SECTION LINE...: a library with that, public
lib() {
    { printf 'library %s\n\n' "$1"; case $2 in functions) ;; *) printf '%s %s\n\n' "$2" "$3" ;; esac
      printf 'functions\n'; [ "$2" != functions ] || printf '    %s\n' "$3"
      printf '    public of_%s()\n\ncode\nfunction of_%s {\n}\n' "$1" "$1"
      [ "$2" != functions ] || printf 'function same {\n}\n'; } > "$D/n/$1.j10"
}
# prog NAME USES SECTION LINE...
prog() {
    name=$1 uses=$2 kind=$3
    shift 3
    { printf 'program %s\n' "$name"; for u in $uses; do echo "use $u"; done
      if [ "$kind" != functions ]; then echo "$kind"; printf '    %s\n' "$@"; fi
      echo functions
      [ "$kind" != functions ] || printf '    %s\n' "$@"
      printf '    start()\n\ncode\n'
      if [ "$kind" = functions ]; then for u; do [ "$u" = 'other()' ] || printf 'function same {\n}\n'; done; fi
      printf 'function start {\n    call exit(0)\n}\n'; } > "$D/n/$name.j10"
}
# hides FILE USES TOP PARAMETER RESULT LINE: a program with names inside a function
hides() {
    { printf 'program hides\n'; for u in $2; do echo "use $u"; done
      printf '%s\nfunctions\n    start()\n    work(%s)\n        returns rax %s\n\ncode\n' "$3" "$4" "$5"
      printf 'function start {\n    call exit(0)\n}\nfunction work {\n    %s\n}\n' "$6"; } > "$D/n/$1.j10"
    same "a name inside a function, $1 ($what_kind)" check "$1.j10"
}
many=$(i=0; while [ $i -lt 100 ]; do echo "N$i = $i"; i=$((i + 1)); done)
twice() {      # SECTION THE-FIRST THE-SECOND
    lib one "$1" "public $2"
    lib two "$1" "public $3"
    prog own "" "$1" "$2" "$3"
    prog both "one two" "" ""
    prog turned "two one" "" ""
    prog mine one "$1" "$2"
    same "two of one name, $1" check own.j10
    same "two of one name, $1, in two libraries" check both.j10
    same "two of one name, $1, in two libraries, the other way" check turned.j10
    same "two of one name, $1, one in a library" check mine.j10
    # the message names the library's file, also that of the second library
    what_kind=$1
    lib other const "public another = 1"
    hides library "other one" "" "" i64 "regs rcx same : i64"
}
twice const 'same = 1' 'same = 2'
twice struct 'same { a: i64 }' 'same { b: i64 }'
twice text 'same = "one"' 'same = "two"'
twice functions 'same()' 'same()'
twice data 'same : i64 = 1' 'same : i64 = 2'
twice buffers 'same : i64' 'same : u8[8]'
# the four places of such a name, one of JP10's own libraries, and a name of the file itself
what_kind=buffers
hides parameter one "" "rdi same: i64" i64 "return 1"
hides result one "" "" "same: i64" "mov 1, same"
hides stack one "" "" i64 "stack same : i64"
hides of_jp10 strings "" "" i64 "regs rcx str_length : i64"
hides syscalls "" "" "" i64 "regs rcx O_RDONLY : i64"
hides own other "const same = 1" "" i64 "regs rcx same : i64"
# with so many others that the table grows, and one that is not there
{ printf 'program grown\nconst\n    same = 1\n'; echo "$many" | sed 's/^/    /'; printf '    same = 2\nfunctions\n    start()\n\ncode\nfunction start {\n    call exit(same)\n}\n'; } > "$D/n/grown.j10"
same "two of one name, and 100 between them" check grown.j10
sed '/same = 2/d; s/exit(same)/exit(N99)/' "$D/n/grown.j10" > "$D/n/last.j10"
same "the last of 101 names" asm last.j10
sed '/same = 2/d; s/exit(same)/exit(N100)/' "$D/n/grown.j10" > "$D/n/none.j10"
same "a name that is not there" check none.j10
# the same for variables and buffers: the last own one, the first and the last of a library, none
many=$(i=0; while [ $i -lt 100 ]; do echo "v$i : i64"; i=$((i + 1)); done)
for kind in data buffers; do
    { printf 'library lib_%s\n\n%s\n' $kind $kind; echo "$many" | sed 's/^v/    public w/'
      printf 'functions\n    public of_lib()\n\ncode\nfunction of_lib {\n}\n'; } > "$D/n/lib_$kind.j10"
    [ $kind = buffers ] || sed -i 's/ : i64$/ : i64 = 3/' "$D/n/lib_$kind.j10"
    for name in v0 v99 w0 w99 v100; do
        { printf 'program %s_%s\nuse lib_%s\n%s\n' $kind $name $kind $kind
          if [ $kind = data ]; then echo "$many" | sed 's/^/    /; s/$/ = 4/'; else echo "$many" | sed 's/^/    /'; fi
          printf 'functions\n    start()\n\ncode\nfunction start {\n    regs rdi n : i64\n    mov %s, n\n    call exit(n as i32)\n}\n' $name; } \
            | sed 's/exit(n as i32)/exit(0)/' > "$D/n/${kind}_$name.j10"
        same "$kind: $name of 100 own names and 100 of a library" asm ${kind}_$name.j10
    done
done
# functions: a second body, next to the first and far from it, a body or a line too few, and the
# name of a constant that comes with every program
some=$(i=0; while [ $i -lt 100 ]; do echo "f$i"; i=$((i + 1)); done)
funcs() {      # NAME DECLARED BODIES: with f0 to f99
    { printf 'program %s\nfunctions\n    start()\n' "$1"; echo "$2" | sed 's/.*/    &()/'
      printf '\ncode\nfunction start {\n    call exit(0)\n}\n'; echo "$3" | sed 's/.*/function & {\n}/'; } > "$D/n/$1.j10"
}
n='
'
funcs whole "$some" "$some"
funcs again "$some" "f0${n}$some"
funcs far "$some" "$some${n}f0"
funcs lines "$some${n}f0" "$some"
funcs bodyless "$some${n}g" "$some"
funcs lineless "$some" "$some${n}g"
for name in whole again far lines bodyless lineless; do same "100 functions, $name" check $name.j10; done
printf 'program taken\nconst\n    A = 1\n    O_RDONLY = 5\nfunctions\n    start()\n\ncode\nfunction start {\n    call exit(A)\n}\n' > "$D/n/taken.j10"
same "a constant of the system calls" check taken.j10
# a library's warnings come for a function that the program comes to, through another one too
{ printf 'library warns\n\ndata\n    count : i64 = 0\n\nfunctions\n'; for i in 1 2 3; do printf '    public go%s()\n        changes rax\n        uses count\n    in%s()\n        changes rax\n        uses count\n' $i $i; done
  printf '\ncode\n'; for i in 1 2 3; do printf 'function go%s {\n    call in%s()\n}\nfunction in%s {\n    regs rax n : i64\n    mov 1, n\n}\n' $i $i $i; done; } > "$D/n/warns.j10"
printf 'program reached\nuse warns\nfunctions\n    start()\n\ncode\nfunction start {\n    call go2()\n    call exit(0)\n}\n' > "$D/n/reached.j10"
same "the warnings of the functions it comes to" check reached.j10
same "the functions it does not come to" notes reached.j10
# and one that a line of a library's function gives as it is read, in functions that call each other too
{ printf 'library steps\n\nfunctions\n'; for i in 1 2 3; do printf '    public go%s(rdi p: *i64)\n        changes rdi\n    public to%s(rdi p: *i64)\n        changes rdi\n' $i $i; done
  printf '\ncode\n'; for i in 1 2 3; do printf 'function go%s {\n    add %s, p\n    if p != 0 { call to%s(p) }\n}\nfunction to%s {\n    sub 1%s, p\n    if p != 0 { call go%s(p) }\n}\n' $i $i $i $i $i $i; done; } > "$D/n/steps.j10"
printf 'program stepped\nuse steps\nfunctions\n    start()\n\ncode\nfunction start {\n    regs rdi p : *i64\n    mov 0, p\n    add 5, p\n    call go2(p)\n    call exit(0)\n}\n' > "$D/n/stepped.j10"
same "the steps of a pointer in the functions it comes to" check stepped.j10
IN=$PWD

# The lookup itself: check.j10 with another start, that makes a table of three own names and
# two of a library, and prints the place of each name asked for.  No program is known that
# asks for an empty name, or for none at all; both are not there.
mkdir "$D/look"
cp "$(dirname "$J")"/*.j10 "$D/look/"
awk '
    /^function start \{$/ { skip = 1; while ((getline line < "/dev/stdin") > 0) print line; next }
    skip { if ($0 == "}") skip = 0; next }
    { print }
' "$(dirname "$J")/check.j10" > "$D/look/check.j10" << 'END'
function start {
    regs  rbx t    : *NameTable
          r12 arr  : **u8
          r13 rows : *Listed
          rax at   : i64
          rax raw  : *u8
          rax one  : *Listed

    mov heap_alloc(sizeof(NameTable)), raw
    if raw = 0 { call exit(9) }
    mov raw as *NameTable, t
    call zero_bytes(raw, sizeof(NameTable))
    mov heap_alloc(16), raw
    if raw = 0 { call exit(9) }
    mov raw as **u8, arr
    mov heap_alloc(5 * sizeof(Listed)), raw
    if raw = 0 { call exit(9) }
    mov raw, t.own
    mov raw as *Listed, rows
    lea t_movq, rows[0].name via rax
    lea t_print_c, rows[1].name via rax
    lea t_movq, rows[2].name via rax
    lea t_movd, rows[3].name via rax
    lea t_movq, rows[4].name via rax
    lea rows[3], one
    mov one as *u8, arr[0]
    lea rows[4], one
    mov one as *u8, arr[1]
    mov sizeof(Listed), t.wide
    mov 3, t.n_own
    mov name_place(t, arr, 2, "movq"), at
    call print(at, " ")
    mov name_place(t, arr, 2, "print_c"), at
    call print(at, " ")
    mov name_place(t, arr, 2, "movd"), at
    call print(at, " ")
    mov name_place(t, arr, 2, "mov"), at
    call print(at, " ")
    mov name_place(t, arr, 2, ""), at
    call print(at, " ")
    mov name_place(t, arr, 2, 0), at
    call print(at, "\n")
    call exit(0)
}
END
if ./jp10-seed build "$D/look/check.j10" > "$D/look/said" 2>&1; then
    cases=$((cases + 1))
    got=$("$D/look/check" 2>&1; echo "status $?")
    if [ "$got" != "0 1 3 -1 -1 -1
status 0" ]; then
        fail=$((fail + 1))
        echo "FAIL the places of six names, an empty one and none among them: $got"
        [ -z "${DTEST_FIRST:-}" ] || exit 1
    fi
else
    unbuilt "check.j10 with another start" "$D/look/said"
    fail=$((fail + 1))
fi


# ---- build and run
W=$D/w
IN=$W
cp tests/hello.j10 tests/cat.j10 tests/cprint.j10 self/asm/checks.j10 tests/wc.j10 "$W/"
for f in hello cprint checks; do
    built "$W/$f" "build $f.j10" build $f.j10
    built "$W/$f" "build --check, with its folder" build --check "$W/$f.j10"
    built "$W/$f" "run $f.j10" run $f.j10
    built "$W/$f" "run --check $f.j10" run --check "../w/$f.j10"
    E=JP10_TEST_BUILD=1
    built "$W/$f" "run $f.j10, the test build" run $f.j10
    E=
done
printf 'two words\nx' > "$W/a file"
printf 'quoted\n' > "$W/it's"
printf 'plain\n' > "$W/\$HOME"
same "run, with arguments a shell would change" run cat.j10 "a file" "it's" '$HOME'
same "run, with an empty argument" run cat.j10 "" "it's"
same "run, with --check for the program" run cat.j10 --check
FROM=$W/it\'s
same "run, with something to read" run cat.j10
same "run wc" run wc.j10 cat.j10
FROM=/dev/null
write() {       # NAME LINE...: a program with these lines in start
    n=$1
    shift
    { printf 'program p\n\nfunctions\n    start()\n\ncode\nfunction start {\n'; printf '    %s\n' "$@"; echo '}'; } > "$W/$n.j10"
}
write status 'call exit(300)'
same "run, and its status" run status.j10
write killed 'regs  rax who : i32' '      rdi one : i32' '' 'mov ask getpid(), who' 'mov who, one' 'mov ask kill(one, 15), _' 'call exit(0)'
same "run, and a signal ends it" run killed.j10
sed 's/getpid/getppid/; s/, 15)/, 9)/' "$W/killed.j10" > "$W/shell.j10"
same "run, and a signal ends its shell" run shell.j10
# (one with an asm block, for the tests that say so)
printf 'program p\n\nfunctions\n    start()\n\ncode\nfunction start {\n    asm changes rax, rcx, rdi, rsi, r11 {\n        movl $39, %%eax\n        syscall\n        movl %%eax, %%edi\n        movl $15, %%esi\n        movl $62, %%eax\n        syscall\n    }\n    call exit(0)\n}\n' > "$W/block.j10"
write crash 'asm changes rax {' 'ud2' '}' 'call exit(0)'
same "run, and it crashes" run crash.j10
write traps 'ask getpid()' trap
same "run, and it traps" run traps.j10
same "run of a program that is wrong" run ../clash.j10

# ---- as and ld, and what they say
write warned 'asm changes rax {' '.warning "look here"' '}' 'call exit(0)'
built "$W/warned" "a warning from as" build warned.j10
write bad 'asm changes rax {' 'nonsense %rax' '}' 'call exit(0)'
same "a line as refuses" build bad.j10
same "a line as refuses, with --check" build --check bad.j10
write bad2 'regs rax n : i64' 'mov 1, n' 'add 2, n' 'asm changes rax {' 'nop' "movq \$1, 	%rax, %rbx, $(printf '%0150d' 7)" 'loop_here: nop' '}' 'call exit(0)'
same "a long line as refuses, with a tab in it" build bad2.j10
write tabs 'asm changes rax {' 'nop	# x' 'movq	$1, %rax' 'nonsense	%rax' '1:' 'jmp	1b' '}' 'call exit(0)'
same "tabs in the lines beside it" build tabs.j10
write first 'asm {' '.if 1' '}' 'call exit(0)'
same "a line as finds at the end" build first.j10
write missing 'asm changes rax {' 'call nowhere' '}' 'call exit(0)'
built "$W/missing" "a name ld does not find" build missing.j10
cat > "$W/badlib.j10" << 'END'
library badlib

functions
    public wrong()
        changes rax

code
function wrong {
    asm changes rax {
        nonsense %rax
    }
}
END
printf 'program inlib\nuse badlib\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call wrong()\n    call exit(0)\n}\n' > "$W/inlib.j10"
same "a line as refuses, in a library" build inlib.j10
SYSTEM_PATH=$PATH
fake() {        # NAME LINE...: a NAME that is found before the system's
    rm -rf "$D/fake"
    mkdir "$D/fake"
    tool=$1
    shift
    { echo '#!/bin/sh'; printf '%s\n' "$@"; } > "$D/fake/$tool"
    chmod +x "$D/fake/$tool"
    E=PATH=$D/fake:$SYSTEM_PATH
}
for line in 1 2 3 4 7 12 13 14 15 16 17 18 30 31 32 33 999 0; do
    # An as that finds a fault in one line of the .s
    fake as "for f; do case \$f in *.s) echo \"\$f:$line: Error: made up\" >&2 ;; esac; done; exit 1"
    same "as refuses line $line" build cat.j10
    same "as refuses line $line, with an asm block" build block.j10
    same "as refuses line $line, with --check" build --check hello.j10
done
for lines in '5 16 14' '14 16' '3 999 5' '999 7 0 14' '1 2'; do
    fake as "for f; do case \$f in *.s) for k in $lines; do echo \"\$f:\$k: Error: made up \$k\"; done >&2 ;; esac; done; exit 1"
    same "as refuses lines $lines" build block.j10
done
fake as 'echo "as: no such luck" >&2; echo more >&2; exit 1'
same "as says something else" build hello.j10
same "as says something else, with an asm block" build --check block.j10
fake as 'exit 1'
same "as says nothing" build hello.j10
fake as 'for n in 1 2 3 4 5 6 7 8 9; do printf "%0200d" $n >&2; done; exit 1'
same "as says a great deal" build hello.j10
fake as 'kill -TERM $$'
same "as is ended by a signal" build hello.j10
fake as 'kill -KILL $PPID' 'sleep 1'
same "the shell as runs in is ended by a signal" build hello.j10
fake as 'for f; do case $f in *.s) n=$(wc -l < "$f"); for k in 1 0 -1 -2 -3; do echo "$f:$((n + k)): Error: made up"; done >&2 ;; esac; done; exit 1'
same "as refuses the last lines" build hello.j10
fake as 'for f; do case $f in *.s) echo "$f:$(wc -l < "$f"): Error: made up" >&2 ;; esac; done; exit 1'
same "as refuses the last line" build hello.j10
same "as refuses the last line, with --check" build --check hello.j10
# Stopped: the tool is asked to end before it is killed, and jp10 ends by the
# signal.  One that catches the signal it sends itself goes round for ever: 152.
fake as "trap 'echo asked > \"$D/asked\"; exit 1' TERM" "echo > '$D/up'" 'n=0; while [ $n -lt 100 ]; do sleep 0.1; n=$((n + 1)); done'
for t in "$C" "$J"; do
    # (not without a guardian: then nobody asks a tool to end)
    [ "${JP10_NO_GUARD:-}" != 1 ] || continue
    rm -f "$D/up" "$D/asked"
    (cd "$W" && bound && exec env $E "$t" build hello.j10) 2> /dev/null &
    pid=$!
    n=0
    while [ ! -f "$D/up" ] && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
    kill -TERM $pid
    wait $pid 2> /dev/null
    status=$?
    spent $status "a tool that is stopped"
    cases=$((cases + 1))
    if [ "$status" != 143 ] || [ ! -f "$D/asked" ]; then
        fail=$((fail + 1))
        echo "FAIL ${t##*/} asks a tool to end when it is stopped: status $status"
        [ -z "${DTEST_FIRST:-}" ] || exit 1
    fi
done
fake ld 'exit 1'
same "ld fails" build hello.j10
same "ld fails, with an asm block" build block.j10
fake ld 'exit 127'
same "no ld" build hello.j10
fake gcc 'exit 127'
same "no gcc" build cprint.j10
fake gcc 'exit 1'
same "gcc fails" build cprint.j10
E=

# ---- C libraries
clib() {        # NAME LINK [LINE...]: a library for C with this link line, and its program
    n=$1
    link=$2
    shift 2
    { [ $# = 0 ] || printf '%s\n' "$@"; printf 'library %s\n\nlink %s\n\nfunctions\n    public c abs(n: i32) returns i32\n' "${n}lib" "$link"; } > "$W/${n}lib.j10"
    printf 'program %s\nuse %slib\n\nfunctions\n    start()\n\ncode\nfunction start {\n    regs rax n : i32\n\n    mov abs(-3), n\n    call exit(n)\n}\n' "$n" "$n" > "$W/$n.j10"
}
clib m 'lib m'
built "$W/m" "a C library" build m.j10
clib nolib 'lib jp10_nothing'
same "a C library that is not there" build nolib.j10
clib nopkg 'pkg-config jp10-nothing'
has pkg-config "the command line: a pkg-config name that is not there" && same "a pkg-config name that is not there" build nopkg.j10
fake pkg-config 'exit 127'
same "no pkg-config" build nopkg.j10
E=PKG_CONFIG_PATH=$PWD/tests/header
printf '#!/bin/sh\ncase $1 in --modversion) echo "4.5 " ;; esac\n' > "$D/fake/pkg-config"
E=PATH=$D/fake:$SYSTEM_PATH
clib pkg 'pkg-config thing' '# Made by: jp10 header pkglib thing.h thing' '# Made from: thing 4.4'
built "$W/pkg" "a description of another version" build pkg.j10
clib pkg 'pkg-config thing' '# x' '# Made by: jp10 header pkglib thing.h	thing ' '# Made from: thing 4.5'
built "$W/pkg" "a description of this version" build pkg.j10
clib pkg 'pkg-config thing' '# Made by: jp10 header pkglib' '# Made from: thing 4.4'
built "$W/pkg" "a description that names no header" build pkg.j10
clib pkg 'pkg-config thing' '# Made by: jp10 header a b c d' '# Made from: thing 4.4'
built "$W/pkg" "a description with too many words" build pkg.j10
clib pkg 'pkg-config thing' '# Made by: jp10 header pkglib thing.h'
built "$W/pkg" "a description that names no version" build pkg.j10
clib pkg 'pkg-config thing' '# Made by: jp10 header pkglib thing.h' '' '# Made from: glibc 1'
built "$W/pkg" "a version after an empty line" build pkg.j10
clib pkg 'pkg-config thing' 1a 2 3 4 5 6 7 8 9 10 2> /dev/null
clib pkg 'pkg-config thing' '# 1' '# 2' '# 3' '# 4' '# 5' '# 6' '# 7' '# 8' '# 9' '# 10' '# Made by: jp10 header pkglib thing.h' '# Made from: glibc 1'
built "$W/pkg" "a description of another C library, on the last line that counts" build pkg.j10
clib pkg 'pkg-config thing' '# 1' '# 2' '# 3' '# 4' '# 5' '# 6' '# 7' '# 8' '# 9' '# 10' '# 11' '# Made by: jp10 header pkglib thing.h' '# Made from: glibc 1'
built "$W/pkg" "a line later" build pkg.j10
E=

# ---- the place the program goes to
place() {       # WHAT: hello is a file of the user's; it stays as it is
    cp "$W/hello" "$D/mine"
    same "$1" build hello.j10
    cmp -s "$W/hello" "$D/mine" || { echo "FAIL $1: the file is changed"; fail=$((fail + 1)); }
    rm -f "$W/hello"
}
rm -f "$W/hello"
./jp10-seed build "$W/hello.j10"
cp "$W/hello" "$D/whole"
strip "$W/hello"
place "a program without its symbols"
for size in 3 63 64 200 1000; do
    head -c $size "$D/whole" > "$W/hello"
    place "the first $size bytes of a program"
done
# A byte of the file changed: where its tables are, how many, and their kinds
shoff=$(od -An -t u8 -j 40 -N 8 "$D/whole" | tr -d ' ')
for at in 0 4 40 42 47 60 61 $((shoff + 68)) $((shoff + 4 * 64)); do
    for byte in 000 001 377; do
        cp "$D/whole" "$W/hello"
        printf "\\$byte" | dd of="$W/hello" bs=1 seek="$at" conv=notrunc 2> /dev/null
        same "a program with byte $at changed to $byte" build hello.j10
    done
done
printf '.globl _start\n_start: nop\nmine.j10: nop\n' > "$D/other.s"
as -o "$D/other.o" "$D/other.s" && ld -o "$W/hello" "$D/other.o"
place "a program of another tool, with a name that ends in .j10"
sections=$(od -An -t u2 -j 60 -N 2 "$D/whole" | tr -d ' ')
k=0
while [ "$k" -lt "$sections" ]; do
    for field in 4 24 30 32 38 40; do
        cp "$D/whole" "$W/hello"
        printf '\377' | dd of="$W/hello" bs=1 seek=$((shoff + k * 64 + field)) conv=notrunc 2> /dev/null
        same "a program with byte $field of section $k changed" build hello.j10
    done
    cp "$D/whole" "$W/hello"
    printf "\\$(printf '%03o' "$k")" | dd of="$W/hello" bs=1 seek=60 conv=notrunc 2> /dev/null
    same "a program with $k sections" build hello.j10
    k=$((k + 1))
done
rm -f "$W/hello"
mkdir "$W/hello"
same "a folder where the program goes" build hello.j10
rmdir "$W/hello"
ln -s nowhere "$W/hello"
built "$W/nowhere" "a link to nothing where the program goes" build hello.j10
rm -f "$W/hello" "$W/nowhere"
if not_root "the command line: a build in a folder that is shut"; then
    mkdir "$W/shut"
    cp "$W/hello.j10" "$W/shut/"
    chmod 555 "$W/shut"
    same "a folder that is shut" build shut/hello.j10
    same "a folder that is shut, by its whole name" build "$W/shut/hello.j10"
fi
E=TMPDIR=$D/none
same "a TMPDIR that is not there" build hello.j10
E=TMPDIR=
built "$W/hello" "a TMPDIR that is empty" build hello.j10
mkdir "$D/it's"
E=TMPDIR=$D/it\'s
same "a TMPDIR with a ' in it" build hello.j10
E=
cd "$W" || exit 2
IN=/
same "build in /" build "/nothing.j10"
cd "$OLDPWD" || exit 2

# ---- the files beside the source, and signals
# (it leaves one out itself, and says nothing)
not_root "the command line: a program in the way that cannot be read" || :
# Most of these stop a build, so they are not for JP10_NO_GUARD=1.
: > "$D/bf.out"
[ "${JP10_NO_GUARD:-}" = 1 ] || sh tests/build-files.sh "$J" "$D/bf" > "$D/bf.out" 2>&1
# (but for the commands that only the C one has, by self/allowed.list)
allowed_names less | sed 's/.*/^FAIL jp10 & /' > "$D/less"
yet=$(grep -c -f "$D/less" "$D/bf.out")
grep '^FAIL ' "$D/bf.out" | grep -v -f "$D/less" > "$D/bf.bad"
# (each with the lines under it, which say why)
awk 'NR == FNR { bad[$0] = 1; next } /^[^ ]/ { on = $0 in bad } on' "$D/bf.bad" "$D/bf.out"
fail=$((fail + $(wc -l < "$D/bf.bad")))
echo "build-files $(grep -c '^pass ' "$D/bf.out")"
echo "not-yet $yet"
# What it leaves out is left out here too.
while read -r word tool what; do
    [ "$word" != skip ] || skip "$what" "$tool"
done < "$D/bf.out"

echo "cases $cases"
echo "skipped $skipped"
echo "driver-fail $fail"
[ "$fail" -eq 0 ]

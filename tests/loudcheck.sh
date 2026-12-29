#!/bin/sh
# Every command of jp10 that writes says so when it cannot, and does not end with
# 0: for section 13 of tests/run_tests.sh.
#
#   sh tests/loudcheck.sh JP10 FOLDER
#
# JP10 is the jp10 to test, with its whole path, and FOLDER a scratch folder.
# Nothing is printed and the status is 0 when all is right; else what is wrong.
# Without strace a line starts with "skip: ".  A command below that the usage of JP10 does not have is left out, and a line says so.
# The status is 3 when there is no /dev/full.
#
# A line for each command, or more: what it writes to (out, or err), and the
# command.  A command of the usage with no line here is a mistake.
[ -n "$1" ] && [ -n "$2" ] || { echo "usage: sh tests/loudcheck.sh JP10 FOLDER" >&2; exit 2; }
export SHELL=/bin/sh LC_ALL=C
unset JP10_TEST_BUILD JP10_LEARN_DEBUG
jp10=$1 out=$2 top=$PWD
[ -w /dev/full ] || exit 3
rm -rf "$out"
mkdir -p "$out" && cd "$out" || exit 1
export CPATH="$PWD"          # where made.h is

wrong() { echo "$*"; exit 1; }
is() { [ "$2" = "$3" ] || wrong "$1: wanted $2, got $3"; }     # WHAT WANT GOT

cp "$top/tests/hello.j10" hello.j10
cp "$top/learn/count.c" count.c
printf 'program warn\n\nfunctions\n    start()\n    f()\n        changes rbx\n\ncode\nfunction start {\n    call f()\n    call exit(0)\n}\nfunction f { }\n' > warn.j10
printf 'program undeclared\n\nfunctions\n    start()\n\ncode\nfunction start {\n    mov 1, lost\n    call exit(0)\n}\n' > lost.j10
printf 'program old\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call getpid()\n    call exit(0)\n}\n' > old.j10
printf '#define ONE 1\nint one(int a);\n' > made.h
sums() { for n in $(seq 400); do printf '    call print("%s\\n")\n' "$n"; done; }
{ printf 'program long\n\nuse print\n\nfunctions\n    start()\n\ncode\nfunction start {\n'; sums; printf '    call exit(0)\n}\n'; } > long.j10

cat > commands <<END
out asm hello.j10
out regs hello.j10
out names lost.j10
out where hello.j10 11 print
out header made made.h
out users print_i64 $top/lib
out users --check print_end $top/lib
out public $top/lib/print.j10
out notes warn.j10
out asks hello.j10
out upgrade new.j10
out instructions
out learn count.c
out --version
err time hello.j10
err check warn.j10
err build warn.j10
err run warn.j10
END
"$jp10" 2>&1 | grep -o 'jp10 [a-z-]*' | sort -u | while read -r _ name; do echo "$name"; done > has
while read -r name; do
    grep -q "^[a-z]* $name\( \|\$\)" commands || echo "$name"
done < has > missing
[ ! -s missing ] || wrong "no test here for jp10 $(tr '\n' ' ' < missing)"

lost="jp10: error: cannot write to standard output
    Check that it is open, and that the disk is not full."
while read -r where words; do
    grep -qxF -e "${words%% *}" has || { echo "left out: jp10 ${words%% *}"; continue; }
    # (Linux may let this user count nothing: then jp10 time runs nothing)
    [ "${words%% *}" != time ] || "$jp10" $words > /dev/null 2>&1 || { echo "left out: jp10 time"; continue; }
    want=$lost
    [ "$words" != instructions ] || want="jp10: error: cannot write the instructions
    Check that the disk is not full."
    [ "${words%% *}" != upgrade ] || want="$lost
    new.j10 was upgraded; the list of changes could not be written."
    cp old.j10 new.j10
    "$jp10" $words > normal.out 2> normal.err
    is "jp10 $words" 0 $?
    [ -s normal.$where ] || wrong "jp10 $words writes nothing to its $where"
    cp old.j10 new.j10
    if [ $where = out ]; then
        "$jp10" $words > /dev/full 2> err
        is "jp10 $words, on a full disk" "1 $want" "$? $(cat err)"
        cp old.j10 new.j10
        "$jp10" $words >&- 2> err
        is "jp10 $words, with standard output closed" "1 $want" "$? $(cat err)"
    else
        "$jp10" $words > /dev/null 2> /dev/full
        is "jp10 $words, its messages on a full disk" 1 $?
        "$jp10" $words > /dev/null 2>&-
        is "jp10 $words, with standard error closed" 1 $?
    fi
done < commands || exit 1

# jp10 upgrade: the file is the new one, whole; and with nothing to change it does
# not say that it was upgraded.
cp old.j10 new.j10
"$jp10" upgrade new.j10 > said || wrong "upgrade: $?"
"$jp10" upgrade new.j10 > /dev/full 2> err
is "jp10 upgrade with nothing to change, on a full disk" "1 $lost" "$? $(cat err)"
mv new.j10 whole.j10
cp old.j10 new.j10
"$jp10" upgrade new.j10 > /dev/full 2> err
cmp -s whole.j10 new.j10 || wrong "jp10 upgrade on a full disk does not leave the new file"

# With nothing to write, nothing failed.
for words in "check hello.j10" "build hello.j10"; do
    "$jp10" $words > /dev/full 2>&1
    is "jp10 $words, which writes nothing, on a full disk" 0 $?
    "$jp10" $words >&- 2>&- <&-
    is "jp10 $words, which writes nothing, with all closed" 0 $?
done
./hello > said || wrong "hello, built with all closed, ended with $?"

# A file never takes the number of a standard file that is closed, and so gets what
# is meant for that one: not in jp10, and not in a program it runs.
cat > number.j10 <<END
program number

functions
    start()

code
function start {
    regs rax fd : i32

    mov ask open("hello.j10", 0), fd
    call exit(fd)
}
END
"$jp10" build number.j10 || wrong "number.j10: $?"
(exec 3>&- 4>&- 5>&-; "$jp10" run number.j10 >&-)
[ $? -ge 3 ] || wrong "with standard output closed, a file gets its number"

# A message is written whole, however long: at its end stands what to do.  Until 2.0 it
# was cut at 2,047 bytes.  With no indent, with a line before it, and a warning.
name=$(awk 'BEGIN { for (i = 0; i < 6000; i++) printf "%d", i % 10 }')
TMPDIR=/$name "$jp10" build hello.j10 2> err
is "a message of 6,000 bytes" "1 jp10: error: cannot make a folder in /$name
    Check that you can write there, or set TMPDIR to another folder, without a ' in its name." "$? $(cat err)"
sed "s/lost/n$name/" lost.j10 > lostlong.j10
"$jp10" check lostlong.j10 2> err
is "an error in a line, of 6,000 bytes" "1 lostlong.j10:8: error: n$name is not declared
    Check the spelling, or declare it in regs, data, buffers, stack or const." "$? $(cat err)"
sed "s/^    f()/    n$name()/; s/call f()/call n$name()/; s/^function f /function n$name /" warn.j10 > warnlong.j10
sed "s/^    f()/    f12()/; s/call f()/call f12()/; s/^function f /function f12 /" warn.j10 > warnshort.j10
"$jp10" check warnshort.j10 2> want || wrong "warnshort.j10: $?"
"$jp10" check warnlong.j10 2> err || wrong "warnlong.j10: $?"
is "a warning of 6,000 bytes" "$(sed "s/f12/n$name/g; s/warnshort/warnlong/" want)" "$(cat err)"
grep -q "warning: .*n$name" err || wrong "no warning of 6,000 bytes: $(cut -c1-200 err)"
# Every library of a circle is named: 24 with names of 60 letters, 3,200 bytes.
mkdir circle
name=$(printf '%060d' 0 | tr 0 a) list=
for i in $(seq 24); do
    next=$name$((i % 24 + 1))
    printf 'library %s\nuse %s\n\nfunctions\n    public f()\n\ncode\nfunction f { return }\n' "$name$i" "$next" > "circle/$name$i.j10"
    list="$list${list:+, }$name$i uses $next"
done
printf 'program p\nuse %s\n\nfunctions\n    start()\n\ncode\nfunction start { return }\n' "${name}1" > circle/p.j10
"$jp10" check circle/p.j10 2> err
is "a circle of 24 libraries" "1 circle/${name}24.j10:2: error: these libraries use each other: $list
    A library cannot use itself, even through others.  Move what they share into a library of its own that both use." "$? $(cat err)"

# Names are whole in what jp10 check says, however long: of types, which here differ in
# their last letters only, of a place and of arguments.
name=$(printf '%0700d' 0 | tr 0 k)
printf 'program p\n\nstruct  %sOne { a: i64 }\n        %sTwo { a: i64 }\n\nbuffers x : %sOne\n        items : i64[4]\n\nfunctions\n    f(rdi %sp: *%sTwo, rsi %sn: i64)\n    start()\n\ncode\nfunction f { return }\nfunction start {\n    regs  rdi q : *%sOne\n          rax %sk : i64\n          rcx b : i32\n\n    LINE\n    call exit(0)\n}\n' \
    "$name" "$name" "$name" "$name" "$name" "$name" "$name" "$name" > names.j10
says() {        # WHAT LINE MESSAGE: jp10 check of names.j10 with that line
    sed "s/^    LINE/    $2/" names.j10 > named.j10
    "$jp10" check named.j10 2> err
    is "whole names: $1" "1 named.j10:20: error: $3" "$? $(cat err)"
}
says "types and an argument" "call f(q, 1)" "q (*${name}One) does not fit in ${name}p, argument 1 of f, which is *${name}Two
    Use as to read it as another type of the same size."
says "all arguments" "call f(q)" "f takes 2 arguments (${name}p and ${name}n), but 1 was given
    Give exactly 2."
says "a place" "mov items[${name}k], b" "items[${name}k] does not fit in b
    items[${name}k] : i64   declared on line 7
    $(printf "%-$((${#name} + 8))s" b) : i32   declared on line 18
    Widen b, or use fit to check the value."

# Of the lines that use a variable 20 are named, and then it says how many more.
for uses in 20 21 80; do
    printf 'program p\n\nfunctions\n    start()\n\ncode\nfunction start {\n    regs  rax a : i64\n          rcx b : i32\n\n' > uses.j10
    awk -v n=$uses 'BEGIN { for (i = 1; i <= n; i++) print "    mov " i ", a"; print "    mov a, b"; print "}" }' >> uses.j10
    case $uses in 20) last="29 and 30" ;; 21) last="29, 30 and 1 more" ;; *) last="29, 30 and 60 more" ;; esac
    "$jp10" check uses.j10 2> err
    is "a variable used on $uses lines" "1 uses.j10:$((uses + 11)): error: a does not fit in b
    a : i64   declared on line 8, also used on lines $(seq -s ', ' 11 28), $last
    b : i32   declared on line 9
    Widen b, or use fit to check the value." "$? $(cat err)"
done

# There is room for the first part only: the rest is lost, and jp10 says so.  (Where
# the limit is does not matter: it is below what is printed.)
"$jp10" asm long.j10 > whole || wrong "long.j10: $?"
(trap '' XFSZ; ulimit -f 8; exec "$jp10" asm long.j10 > part 2> err)
is "a disk with room for a part" "1 $lost" "$? $(cat err)"
[ -s part ] && [ "$(wc -c < part)" -lt "$(wc -c < whole)" ] || wrong "the disk had room for all"

# jp10 header --again leaves the old file when the new one has no room.
"$jp10" header made made.h > made.j10 || wrong "header: $?"
cp made.j10 before.j10
"$jp10" header --again made.j10 > /dev/full 2> err
is "header --again, which prints nothing" "0 " "$? $(cat err)"
cmp -s made.j10 before.j10 || wrong "header --again changed the file"
# A made.j10.new is the user's: never opened, written or removed, whatever it is.
# (A pipe that nobody reads would hold up whoever opens it.)
echo mine > target
for kind in "a file" "a link" "a pipe" "a file for reading only" "a folder"; do
    case $kind in
        "a file") echo mine > made.j10.new ;;
        "a link") ln -s target made.j10.new ;;
        "a pipe") mkfifo made.j10.new ;;
        "a file for reading only") echo mine > made.j10.new; chmod 444 made.j10.new ;;
        "a folder") mkdir made.j10.new ;;
    esac
    before=$(ls -lid made.j10.new target)
    echo "# an old line" >> made.j10
    timeout -k 5 20 "$jp10" header --again made.j10 > said 2>&1
    is "header --again beside $kind made.j10.new" "0 " "$? $(cat said)"
    [ "$(ls -lid made.j10.new target 2>&1)" = "$before" ] || wrong "header --again touched the user's made.j10.new, $kind"
    [ ! -f made.j10.new ] || [ "$(cat made.j10.new)" = mine ] || wrong "header --again wrote in the user's made.j10.new, $kind"
    cmp -s made.j10 before.j10 || wrong "header --again did not make the file again beside $kind"
    rm -rf made.j10.new
done
# A folder it may not write in (root may in all)
if [ "$(id -u)" != 0 ]; then
    chmod a-w .
    said=$("$jp10" header --again made.j10 2>&1)
    status=$?
    chmod u+w .
    is "header --again in a folder for reading only" "1 jp10: error: cannot write made.j10
    Check that you can write to that folder." "$status $said"
    cmp -s made.j10 before.j10 || wrong "header --again changed the file in a folder for reading only"
fi
# Only the first write fails, and there is room again for the rest: a part in the
# middle is lost, and that is a failure too.
if command -v strace > /dev/null 2>&1; then
    # (-f: the process that writes may be a child of the one started)
    first() { strace -f -qq -o trace -e trace=write -e inject=write:error=ENOSPC:when=1 "$@"; }
    first "$jp10" asm long.j10 > part 2> err
    is "a first write that fails" "1 $lost" "$? $(cat err)"
    [ -s part ] || wrong "every write failed, not only the first"
    # the assembly that build writes
    first "$jp10" build long.j10 > said 2>&1
    is "build, when a first write fails" "1 jp10: error: cannot write FILE.s
    Check that the disk is not full." "$? $(sed 's/write .*[.]s$/write FILE.s/' said)"
    # and the new file of header --again
    seq 400 | sed 's/.*/#define NUMBER_& &/' >> made.h
    "$jp10" header made made.h > made.j10 || wrong "header: $?"
    cp made.j10 before.j10
    # (its name has the process's number in it, so strace is given those that come
    # next, and it is tried again when others took them all)
    for try in 1 2 3 4 5; do
        last=$(cut -d' ' -f5 /proc/loadavg)
        first $(seq -f "-P $PWD/.jp10-%016.0f000" $((last + 1)) $((last + 300))) "$jp10" header --again made.j10 > said 2>&1
        status=$?
        ! grep -q INJECTED trace || break
    done
    grep -q INJECTED trace || wrong "header --again: strace did not find its new file"
    is "header --again, when a first write fails" "1 jp10: error: cannot write made.j10
    Check that you can write to that folder." "$status $(cat said)"
    cmp -s made.j10 before.j10 || wrong "header --again changed the file, though a write failed"
    [ -z "$(find . -name '.jp10-*')" ] || wrong "header --again leaves its new file"
else
    echo "skip: a first write that fails, with room for the rest"
fi
exit 0

#!/bin/sh
# self/wtest.sh - what self/check says when it cannot write.
#
#   sh self/wtest.sh [TRANSLATOR]
#
# Main's own test, tests/loudcheck.sh: each command that writes, on a full disk and with
# its output closed.  Then what that one does not see: what a program under jp10 run reads
# when standard input is closed, which number a file gets, and that nothing leaves by a
# way that does not look.  The paper is docs/papers/instructions.md, "When a command
# cannot write".  self/broken.sh gives a TRANSLATOR to try.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch"
tr=$PWD/${1:-self/check}
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s self/where.j10 || exit 2
    ./jp10 build self/check.j10 || exit 2
fi
unset JP10_TEST_BUILD
t=$(mktemp -d "$TMPDIR/w.XXXXXX") || exit 2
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

# The commands that are not here yet are in the usage, as in ./jp10's, and say so.
# tests/loudcheck.sh tests what the usage has, so it gets a usage without them; it names
# what it leaves out, and that has to be these and no more.
later="learn"
# (jp10 time writes nothing to standard output: self/timetest.sh has what it cannot write)
for name in $later; do
    said=$("$tr" $name 2>&1)
    is "jp10 $name, which is not here yet" "2 jp10: error: the JP10 translator has no $name yet
    Use the one written in C for it." "$? $said"
done
cat > "$t/jp10" << END
#!/bin/sh
[ \$# = 0 ] || exec "$tr" "\$@"
"$tr" 2>&1 | grep -v 'jp10 learn \|jp10 time ' >&2
exit 2
END
chmod +x "$t/jp10"
said=$(sh tests/loudcheck.sh "$t/jp10" "$t/loud" 2>&1)
status=$?
# In one piece with its own way to say that strace is not there.
has strace "what a first write that fails does, with room for the rest" || said=$(echo "$said" | grep -v '^skip: ')
is "tests/loudcheck.sh" "0 $(echo "$later" | sed 's/^/left out: jp10 /')" "$status $said"

# Standard input that is closed cannot be read, and is not an empty file: a program that
# jp10 run runs is told so, as when it runs by itself.
cat > "$t/reads.j10" << 'END'
program reads

buffers
    room : u8[8]

functions
    start()

code
function start {
    regs rax got : i64

    mov ask read(0, room, 8), got
    if got < 0 { call exit(7) }
    call exit(8)
}
END
for each in ./jp10 "$tr"; do
    "$each" run "$t/reads.j10" > "$t/said" 2>&1 <&-
    is "$each run, with standard input closed" "7 " "$? $(cat "$t/said")"
    "$each" run "$t/reads.j10" > "$t/said" 2>&1 < /dev/null
    is "$each run, with nothing to read" "8 " "$? $(cat "$t/said")"
done

# No file takes the number of a standard file that is closed.  tests/loudcheck.sh has
# standard output; here are the other two.
cat > "$t/number.j10" << 'END'
program number

functions
    start()

code
function start {
    regs rax fd : i32

    mov ask open("/dev/null", 0), fd
    call exit(fd)
}
END
for each in ./jp10 "$tr"; do
    "$each" run "$t/number.j10" > /dev/null <&-
    is "$each run, with standard input closed: a file's number is over 2" 1 $(($? > 2))
    "$each" run "$t/number.j10" > /dev/null 2>&-
    is "$each run, with standard error closed: a file's number is over 2" 1 $(($? > 2))
done

# call exit(...) looks at nothing: in the files of self/check only leave has it.
if [ $# -eq 0 ]; then
    awk '
        FNR == 1 { f = "" }
        /^function / { f = $2 }
        f != "leave" && /^[^"#]*call exit\(/ { print FILENAME ":" FNR ": " $0 }
    ' self/check.j10 self/drive.j10 self/guard.j10 self/header.j10 self/linemap.j10 self/ptree.j10 self/scan.j10 self/users.j10 > "$t/exits"
    is "what leaves by exit, and not by leave" "" "$(cat "$t/exits")"
fi

echo "write-cases $n"
echo "skipped $skipped"
echo "write-fail $fail"
[ "$fail" -eq 0 ]

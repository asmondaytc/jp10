#!/bin/sh
# self/utest.sh - jp10 users and jp10 regs --probes of self/check against
# ./jp10-seed's.
#
#   sh self/utest.sh [TRANSLATOR]
#
# Each case is run by both: the status, what is printed, the messages and
# what is left in TMPDIR have to be the same.  self/broken.sh gives a
# TRANSLATOR to try, and then it stops at the first difference.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="${TMPDIR:-self/scratch}"
ROOT=$PWD
C=$PWD/jp10-seed
J=$PWD/${1:-self/check}
if [ -z "${JP10_BUILT:-}" ] && [ $# = 0 ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
d=$(mktemp -d)
trap 'chmod -R u+rwx "$d"; rm -rf "$d"' EXIT
D=$(cd "$d" && pwd)
export TMPDIR="$D/tmp"
mkdir "$TMPDIR" "$D/w"

cases=0
fail=0
. self/skip.sh
FROM=/dev/null
IN=$PWD
# same WHAT ARGUMENTS...
same() {
    what=$1
    shift
    for t in "$C" "$J"; do
        n=${t##*/}
        (cd "$IN" && exec "$t" "$@") > "$D/$n.out" 2> "$D/$n.err" < "$FROM"
        echo "status $?" >> "$D/$n.out"
        ls -A "$TMPDIR" >> "$D/$n.out" 2> /dev/null
    done
    cases=$((cases + 1))
    if ! cmp -s "$D/jp10-seed.out" "$D/check.out" || ! cmp -s "$D/jp10-seed.err" "$D/check.err"; then
        fail=$((fail + 1))
        echo "FAIL $what"
        diff "$D/jp10-seed.err" "$D/check.err" | head -n 10
        diff "$D/jp10-seed.out" "$D/check.out" | head -n 10
        [ "$J" = "$ROOT/self/check" ] || exit 1
    fi
}

# ---- users
same "users, and nothing" users
same "users --check, and nothing" users --check
same "users of a name nothing declares" users nothing tests/users
same "users in a folder that is not there" users print_text nofolder tests/users
same "users --check, of a name with no notes" users --check SIDES tests/users
for name in area SIDES print_text FileInfo str_length heap_alloc NORM MOUSE_LEFT; do
    same "users $name" users $name tests/users apps lib
done
cp -r tests/users/a tests/users/b tests/users/c "$D/w/"
cp tests/users/changed-shapes.j10 "$D/w/a/shapes.j10"
IN=$D/w
same "users --check, with a note" users --check area a b c
same "users in the folder it runs in" users area
same "users in one folder twice" users area a a
same "users in a file" users area b/three.j10 ./a/
mkdir "$D/w/it's" "$D/w/d" "$D/w/shut"
cat > "$D/w/it's/words.j10" << 'END'
library words
use print

const   public WIDE = 1
        public deep = 2

struct  public Shape {
            size : i64
        }

data    public count : i64 = 0

buffers public room : u8[8]

text    public greeting = "hello"

functions
    public c puts(s: reads *u8) returns i32
    public c(rdi n: i64)
    public c twice(n: i32) returns i32
    public walk(rdi n: i64)
    hidden(rdi n: i64)
END
cp "$D/w/it's/words.j10" "$D/w/d/words.j10"
cat > "$D/w/d/uses.j10" << 'END'
program uses
use words
use print
# walk in a comment
    use  words
data t : reads *u8[1] = { "walk" }
    "a \" walk"
    'w' walk
    '\'' walk
    "not closed, walk
    "not closed \
 walk
    'a walk
    'walk'walk
    0x1walk
    1.walk
    1.5 walk
    1. walk
    a . 1 walk
    a . "x" walk
    walk walk(1)
    a.walk
    a . walk
    "a".walk
    walk:
    walk  :
    walk	:
    walk	(
    (walk)
    walk#
    offsetof(walk, x)
    offsetof(Shape, walk)
    offsetof ( Shape , walk )
    offsetof(Shape) walk
    offsetof Shape, walk
    f(Shape, walk)
    \walk
    walk_1
    _walk
    walk2
    2walk
    count room greeting Shape WIDE deep puts c twice hidden WIDE
	walk
END
printf 'program last\nuse words\nwalk # x\nwalk' > "$D/w/d/last.j10"
printf 'program dos\r\nuse words\r\n  walk\r\n' > "$D/w/d/dos.j10"
printf 'use words\nlibrary not\nwalk\n' > "$D/w/d/late.j10"
printf 'program apart\nuse\nwords\nwalk\n' > "$D/w/d/apart.j10"
printf 'library' > "$D/w/d/only.j10"
: > "$D/w/d/empty.j10"
printf 'program not_first\nmov use words\nwalk\n' > "$D/w/d/not_first.j10"
printf 'use print\nlibrary lately\nfunctions\n    public walk\n' > "$D/w/d/lately.j10"
printf 'library split\nfunctions\n    public\n  walk\n  public lone\n' > "$D/w/d/split.j10"
printf 'library banner\nfunctions\n    public walk\n##  Changes\n##  2026-12-01  walk\n##      was: below the code\n' > "$D/w/d/banner.j10"
printf 'program b\nuse banner\nwalk\n' > "$D/w/d/b.j10"
awk 'BEGIN { print "program long\nuse words"; for (i = 0; i < 700; i++) print "a b" i; print "walk" }' > "$D/w/d/long.j10"
for name in walk lone count room greeting Shape WIDE deep puts c twice hidden size words offsetof; do
    same "users $name, in made up files" users $name d "it's"
done
same "users --check, in made up files" users --check walk d

# The library's own notes, and the lines a message names
cat > "$D/w/shut/near_check.j10" << 'END'
##  Changes, newest first
##  2026-12-20  grab
##      was: one
library near

functions
    public grab(rdi n: i64)
END
sed 's/^##  Changes.*/#  near/' "$D/w/shut/near_check.j10" > "$D/w/shut/near.j10"
printf '##  2026-01-01  grab\n##      was: before the banner\n\n##  Changes\n##  2026-12-21\tgrab  more\n##      was: a\n##        b\n##  2026-12-19  other\n##      not this\n##  2026-12-18  grab\n##  some words\n##      nor this\n##  2026-12-17\n##      nor this\n##  2026-12-16-and-more  grab\n##      cut\n####\n##  2026-12-15  grab\n##      after it\n' \
    | cat - "$D/w/shut/near.j10" > "$D/w/shut/n" && mv "$D/w/shut/n" "$D/w/shut/near.j10"
printf '\ncode\nfunction grab {\n}\n' | tee -a "$D/w/shut/near.j10" >> "$D/w/shut/near_check.j10"
cat > "$D/w/shut/far.j10" << 'END'
program far
use near

functions
    start()

code
function start {
    regs  rcx n : i64
    mov 1, n
    call grab(n)
    call grab(n)
    call exit(0)
}
END
same "users --check of a library with a _check one" users --check grab shut
sed 's/call grab(n)$/call grab(n, 2)/' "$D/w/shut/far.j10" > "$D/w/shut/n" && mv "$D/w/shut/n" "$D/w/shut/far.j10"
same "users --check, and the error is on such a line" users --check grab shut
sed 's/mov 1, n/mov q, n/' "$D/w/shut/far.j10" > "$D/w/shut/n" && mv "$D/w/shut/n" "$D/w/shut/far.j10"
same "users --check, and the error is on another" users --check grab shut
sed 's/call grab(n, 2)/call grab(n)/; s/mov q, n/mov 1, n/; s/^    start()/    start()\n    grab()/' "$D/w/shut/far.j10" > "$D/w/shut/n" && mv "$D/w/shut/n" "$D/w/shut/far.j10"
same "users --check, and the message names other lines" users --check grab shut
for f in shut/near.j10 shut/near_check.j10 d/banner.j10; do same "public's notes, $f" public $f; done
IN=$ROOT
for f in lib/*.j10; do same "public $f" public "$f"; done
IN=$D/w
if not_root "users: a file and a folder it cannot read"; then
    mkdir "$D/w/shut/in"
    chmod 000 "$D/w/shut/in" "$D/w/shut/far.j10"
    same "users, and a file and a folder it cannot read" users grab shut
    chmod 700 "$D/w/shut/in"
    same "users, and a file it cannot read" users grab shut
    chmod 700 "$D/w/shut/far.j10"
fi
TMPDIR=$D/none
same "users, and a TMPDIR that is not there" users area
TMPDIR=$D/tmp
IN=$ROOT

# ---- regs --probes
probe() {
    what=$1
    printf "$2" > "$D/lines"
    FROM=$D/lines
    same "--probes, $what" regs --probes "$3"
    FROM=/dev/null
}
probe "nothing" '' tests/wc.j10
probe "a file that is not there" '1\tx\n' tests/nothing.j10
probe "a file with a mistake" '1\tx\n' tests/errors/check_name_unknown.j10
probe "a library" '1\t# x\n40\tmov rbx, rcx\n' lib/strbuf.j10
probe "a line without a tab" '3\t# x\n4 # y\n5\t# z\n' tests/wc.j10
probe "a line that is not there" '3\t# x\n0\t# y\n' tests/wc.j10
last=$(wc -l < tests/wc.j10)
probe "the line after the last" "$last\\t# x\\n$((last + 1))\\t# x\\n$((last + 1))\\tx\\n" tests/wc.j10
probe "and one more" "$((last + 2))\\t# x\\n" tests/wc.j10
probe "the last with no newline" '30\t# x\n 31\t  # x' tests/wc.j10
printf 'program short\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call exit(0)\n}' > "$D/w/short.j10"
probe "a file with no newline at its end" '9\t# x\n10\t# x\n10\tx y\n10\n' "$D/w/short.j10"
probe "a line of 5,000 bytes" "30\\t# $(printf '%05000d' 7)\\n31\\t# x\\n" tests/wc.j10
probe "a line whose rest is a line too" "30\\t# $(printf '%04090d' 7)30\\t# x\n31\\t# x\\n" tests/wc.j10
probe "a line with two tabs" '30\t# x\ty\n30\tmov\tq, r\n' tests/wc.j10
# Every line of some programs, with a word that is no instruction, and
# with ones that may or may not be right there
for f in tests/wc.j10 tests/flow.j10 tests/checks/index.j10 lib/strings.j10; do
    [ -f "$f" ] || continue
    awk '{ print NR "\tzzz"; print NR "\tmov rbx, rcx"; print NR "\tje break"; if ($1 ~ /^r[a-z0-9]+$/) names[++n] = $2
           if (n) print NR "\tmov 1, " names[1 + NR % n] }' "$f" | awk 'NR % 3 == 0' | head -n 200 > "$D/lines"
    FROM=$D/lines
    same "--probes on $f" regs --probes "$f"
    FROM=/dev/null
done
FROM=/dev/null
# A copy that crashes was not checked, so it is never "accepted".  Both lines are wrong; the
# second needs more stack than some of these sizes leave.  Which sizes, and so what they
# say, goes by the build: this is not compared with the seed.
awk 'BEGIN { for (i = 0; i < 1900; i++) { a = a "("; b = b ")" }
             print "9\tmov nothere, x"; print "9\tmov " a "nothere" b ", x" }' > "$D/lines"
printf 'program p\n\nfunctions\n    start()\n\ncode\nfunction start {\n    regs  rbx x : i64\n    mov 1, x\n    call exit(0)\n}\n' > "$D/w/deep.j10"
crashed=0
whole=0
bad() {
    fail=$((fail + 1))
    printf 'FAIL %s\n%s\n' "$1" "$2"
    [ "$J" = "$ROOT/self/check" ] || exit 1
}
for size in 70 110 170 300 8192; do
    cases=$((cases + 1))
    (ulimit -c 0; ulimit -S -s $size; exec "$J" regs --probes "$D/w/deep.j10") < "$D/lines" > "$D/j.out" 2> "$D/j.err"
    case "$? $(cut -f2 "$D/j.out" | tr '\n' ' ')" in
        "0 refused refused ") whole=$((whole + 1)) ;;
        "1 refused ")
            crashed=$((crashed + 1))
            grep -q '^jp10: error: jp10 regs --probes: the copy with "mov ((.*(nothere).*)), x" at line 9 was not checked to its end$' "$D/j.err" ||
                bad "--probes, a copy that crashes with a stack of $size KB" "$(head -c 300 "$D/j.err")" ;;
        *) bad "--probes, a copy that crashes with a stack of $size KB" "$(cat "$D/j.out")" ;;
    esac
done
cases=$((cases + 1))
[ $crashed -gt 0 ] && [ $whole -gt 0 ] || bad "--probes: a crash and a whole run are both there" "$crashed crashed, $whole whole"

# A name after ask or in an asks line is a system call's.
mkdir -p "$D/asks"
cat > "$D/asks/lb.j10" << 'END'
library lb

functions
    public getpid()
        changes rax
    public go()
        changes rax, rcx, r11
        asks    getpid, getppid

code
function getpid { mov 1, rax }
function go {
    regs rdx ask : i64
    mov 0, ask
    ask getpid()
    asm changes rax, rcx, r11 asks getpid {
        syscall
    }
    if ask = getpid() { return }
    call getpid()
}
END
cat > "$D/asks/q.j10" << 'END'
program q
use lb
functions
    go() asks getpid, getppid
    b()
        changes rax asks getpid
    asks()
        asks = getpid, asks
        asks go, asks = getpid
code
# go getpid
function go { asm asks go { syscall }
    asm asks
      getpid { syscall }
    ask go(asks(getpid()), getpid)
    ask, getpid()
    ask
 getpid() call getpid()
}
END
for n in getpid go; do same "users $n, with asks" users $n "$D/asks"; done

echo "users-cases $cases"
echo "skipped $skipped"
echo "users-fail $fail"
[ "$fail" -eq 0 ]

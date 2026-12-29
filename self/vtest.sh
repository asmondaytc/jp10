#!/bin/sh
# self/vtest.sh - starting values for structs.
#
#   sh self/vtest.sh [TRANSLATOR]
#
# What is wanted is written down here and in self/vals/, from the paper on
# starting values, and random structs are compared with what gcc makes of the same
# values.  The messages, and the .s, have to be those of ./jp10-seed too.  self/fuzz.sh
# vals compares the two on random values, right and wrong.
# DTEST_FIRST=1 stops at the first failure.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch"
tr=$PWD/${1:-self/check}
c=$PWD/jp10-seed
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
unset JP10_TEST_BUILD

. self/skip.sh
t=$(mktemp -d "$TMPDIR/v.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
n=0
failed=0
# is NAME WANT GOT
is() {
    n=$((n + 1))
    [ "$2" != "$3" ] || return 0
    failed=$((failed + 1))
    printf 'FAIL %s\n    wanted: %s\n    got:    %s\n' "$1" "$2" "$3"
    [ -z "${DTEST_FIRST:-}" ] || exit 1
}

mkdir "$t/bin"
cat > "$t/bin/as" << 'END'
#!/bin/sh
for a in "$@"; do
    case $a in
        *.s) cp "$a" "$AS_SAVE" ;;
    esac
done
exec /usr/bin/as "$@"
END
chmod +x "$t/bin/as"
# assembly FILE OUT: the .s of a build, and what the build says
assembly() { AS_SAVE=$2 PATH="$t/bin:$PATH" "$tr" build "$1" 2>&1; }
# as_c NAME FILE: ./jp10-seed writes the same .s, which is OUT of the last assembly
as_c() {
    AS_SAVE=$t/c.s PATH="$t/bin:$PATH" "$c" build "$2" > "$t/c.said" 2>&1
    is "$1, as ./jp10-seed" "same" "$(cmp "$t/c.s" "$3" > /dev/null 2>&1 && cmp -s "$t/c.said" "$t/said" && echo same)"
    rm -f "$t/c.s"
}

# The example of the paper, to the byte, and a program with values of every sort.
cp self/vals/*.j10 "$t/"
assembly "$t/paper.j10" "$t/paper.out" > "$t/said"
is "the paper's example builds" "0 " "$? $(grep -vE '^[0-9]+ notes?$' "$t/said")"
as_c "the paper's example" "$t/paper.j10" "$t/paper.out"
is "its data is that of the paper" "$(cat self/vals/paper.s)" \
    "$(awk '$1 == ".data" { on = 1; next } $1 == ".section" || $1 == ".text" { on = 0 } on' "$t/paper.out")"
"$t/paper"
is "its first struct is read" 100 $?
for mode in plain check test both; do
    flag=
    junk=0
    case $mode in check | both) flag=--check ;; esac
    case $mode in test | both) junk=1 ;; esac
    JP10_TEST_BUILD=$junk "$tr" build $flag "$t/vals.j10" > "$t/said" 2>&1
    "$t/vals" > "$t/out" 2>&1
    is "every sort of value, $mode" "0 $(cat self/vals/vals.expected)" "$? $(cat "$t/out")"
done
assembly "$t/vals.j10" "$t/vals.out" > "$t/said"
as_c "every sort of value" "$t/vals.j10" "$t/vals.out"
is "a text only a field holds is written" 1 "$(grep -c '^valslib.mine:$' "$t/vals.out")"
is "a text only used for its length is not" 0 "$(grep -c '^length:$' "$t/vals.out")"
# The strings have their numbers in the order of the fields, not of the values.
awk '$1 == ".quad" && $2 ~ /^\.Lstr/ { sub(/\.Lstr/, "", $2); print $2 }' "$t/vals.out" > "$t/numbers"
is "the strings have the numbers from 1" "1 2 3 4 5 6" "$(head -n 6 "$t/numbers" | tr '\n' ' ' | sed 's/ $//')"
is "the numbers go up" "$(sort -n "$t/numbers")" "$(cat "$t/numbers")"
is "the strings stand in that order, those of the library last" "first half in untitled a b one" \
    "$(awk '$1 ~ /^\.Lstr[0-9]+:$/ { getline; gsub(/"/, "", $2); print $2 }' "$t/vals.out" | head -n 7 | tr '\n' ' ' | sed 's/ $//')"

# Random structs, against gcc.
compared=0
if has objcopy "vals: random structs, against gcc"; then
for seed in $(seq 1 "${VTEST_SEEDS:-25}"); do
    awk -v seed="$seed" -v jp="$t/rnd.j10" -v c="$t/rnd.c" -f self/vals/random.awk
    assembly "$t/rnd.j10" "$t/rnd.s" > "$t/said"
    as "$t/rnd.s" -o "$t/rnd.o" && objcopy --wildcard --globalize-symbol 'v[0-9]*' "$t/rnd.o" \
        && gcc -w -no-pie "$t/rnd.c" "$t/rnd.o" -o "$t/rnd" && "$t/rnd" > "$t/out"
    is "random structs $seed" "0 " "$? $(grep differ "$t/out")$(grep error "$t/said")"
    as_c "random structs $seed" "$t/rnd.j10" "$t/rnd.s"
    compared=$((compared + $(tail -n 1 "$t/out" | cut -d ' ' -f 1)))
done
is "the random structs had values" yes "$([ "$compared" -ge $((${VTEST_SEEDS:-25} * 20)) ] && echo yes)"
fi

# program DATA: a program with that data, whose first line is line 21.
program() {
    cat << 'END'
program w

const   ONE   = 1
        NIL   = 0
        HALF  = 0.5

struct  Pair { x: i16, y: i16 }
        Item { name: reads *u8, kind: u8, nums: u8[3], at: Pair, scale: f32,
               flags: u32, words: reads *u8[2], next: *Item, all: *u8[2],
               pairs: Pair[2] }
        Line { from: Item, id: i64 }








data    count : i64 = 5
END
    printf '        %s\n' "$1"
    cat << 'END'
buffers room  : u8[8]
text    help  = "help"
functions
    start()
code
function start {
    call exit(0)
}
END
}
# wrong NAME DATA LINE MESSAGE: both lines of the message, after "error: ".
wrong() {
    program "$2" > "$t/w.j10"
    got=$(cd "$t" && "$tr" check w.j10 2>&1)
    is "$1" "1 w.j10:$3: error: $4" "$? $got"
    is "$1, as ./jp10-seed" "$(cd "$t" && "$c" check w.j10 2>&1)" "$got"
}
right() {
    program "$2" > "$t/w.j10"
    assembly "$t/w.j10" "$t/w.s" > "$t/said"
    is "$1" "0 " "$? $(grep -vE '^[0-9]+ notes?$' "$t/said")"
    as_c "$1" "$t/w.j10" "$t/w.s"
}

names='    Name every field of a struct, as in: { x = 1, y = 2 }.  The values of an array have no names.'
fields='    Name its fields, as in: { x = ... }.  A field left out is zero.'
comma='    Separate the values with commas, and end them with }.'
store='    The translator stores it as it is.'
kinds="    It can be a number, a constant sum, a variable, a string in a call, or a text name's .len."
each='    Give exactly one value for each item.'

# While reading.
wrong R1 'p : Pair = { x = 1, 2 }' 21 "a value of p has no field name, but the one before it has
$names"
wrong 'R1, on the next line' 'p : Pair = { x = 1,
    { 2 } }' 22 "a value of p has no field name, but the one before it has
$names"
wrong 'R1, further in' 'i : Item = { at = { x = 1, 2 } }' 21 "a value of i has no field name, but the one before it has
$names"
wrong R2 'p : Pair = { 1, y = 2 }' 21 "a value of p has a field name, but the one before it has none
$names"
wrong R3 'p : Pair = { x: 1 }' 21 "expected = after the field x of p, found ':'
    Write it as: x = 1.  The type is in the struct already."
wrong 'a comma before the }' 'p : Pair = { x = 1, }' 21 "expected a value, found '}'
$kinds"
wrong 'two commas' 'p : Pair = { x = 1, , y = 2 }' 21 "expected a value, found ','
$kinds"
wrong 'no value' 'p : Pair = { x = }' 21 "expected a value, found '}'
$kinds"
wrong 'no comma' 'p : Pair = { x = 1 y = 2 }' 21 "expected , or } after a value of p, found 'y'
$comma"
wrong 'no comma, further in' 'i : Item = { at = { x = 1 y = 2 } }' 21 "expected , or } after a value of i, found 'y'
$comma"
wrong 'no comma after braces' 'p : Pair[2] = { { } { } }' 21 "expected , or } after a value of p, found '{'
$comma"
wrong 'the last } on a line of its own' 'p : Pair = { x = 1
    }' 21 "expected , or } after a value of p, found the end of the line
$comma"
wrong 'as in a field' 'p : Pair = { x = 1 as i16 }' 21 "a starting value of p must be a number, a constant, a string or a name from text
$store"
wrong 'an item of a variable' 'p : Pair = { x = count[1] }' 21 "a starting value of p must be a number, a constant, a string or a name from text
$store"
wrong '.len in the braces of an array' 'i : Item = { nums = { help.len, 1, 2 } }' 21 "a starting value of i must be a number, a constant, a string or a name from text
$store"
wrong 'no values, an array' 'p : Pair[2] = { }' 21 "p has no values between the braces
    Give one value for each item, or put p in buffers, where it starts as zero."
wrong 'a string for a number' 'k : i64 = "a"' 21 "the value of k must be a number, not a string
    Strings go in the text section."
wrong 'a string for *u8' 'k : *u8 = "a"' 21 "the value of k must be a number, not a string
    Strings go in the text section."
wrong 'a string for a struct' 'p : Pair = "a"' 21 "the value of p must be a number, not a string
    Strings go in the text section."
wrong 'as after a string' 'k : reads *u8 = "a" as u64' 21 "expected the end of the line after the value, found 'as'
    Put each entry on a line of its own."

# While checking.
wrong C1 'p : Pair = 0' 21 "p is a struct, so its starting values go in braces
$fields"
wrong 'C1, an item' 'p : Pair[2] = { 1, 2 }' 21 "p[0] is a struct, so its starting values go in braces
$fields"
wrong 'C1, a field' 'i : Item = { kind = 1,
    at = 3 }' 22 "i.at is a struct, so its starting values go in braces
$fields"
wrong C2 'p : Pair = { 1, 2 }' 21 "p is a struct, so each value needs the name of its field
$fields"
wrong 'C2, two deep' 'k : Line[1] = { { from = { at = { 1 } } } }' 21 "k[0].from.at is a struct, so each value needs the name of its field
$fields"
wrong C3 'a : i64[2] = { x = 1, y = 2 }' 21 "a is an array, so its values have no names
    Write one for each item, in order, as in: { 1, 2, ... }"
wrong 'C3, a field' 'i : Item = { nums = { x = 1 } }' 21 "i.nums is an array, so its values have no names
    Write one for each item, in order, as in: { 1, 2, ... }"
wrong C4 'k : i64 = { 1 }' 21 "k is i64, so it has one starting value, not braces
    Only an array or a struct takes its values in braces.  Write it as: k : i64 = 0"
wrong 'C4, a text' 'k : reads *u8 = { 0 }' 21 "k is reads *u8, so it has one starting value, not braces
    Only an array or a struct takes its values in braces.  Write it as: k : reads *u8 = 0"
wrong 'C4, a field' 'p : Pair = { x = { 1 } }' 21 "p.x is i16, so it has one starting value, not braces
    Only an array or a struct takes its values in braces."
wrong 'C4, an item' 'a : i64[2] = { 1, { 2 } }' 21 "a[1] is i64, so it has one starting value, not braces
    Only an array or a struct takes its values in braces."
wrong C5 'i : Item = { nums = 1 }' 21 "i.nums is an array, so its starting values go in braces
    Write one for each item, as in: { 1, 2, ... }.  Leave the field out if all are zero."
wrong 'C5, none' 'i : Item = { nums = { } }' 21 "i.nums has no values between the braces
    Give one value for each item, or leave the field out if all are zero."
wrong 'C5, of today' 'a : i64[2] = 0' 21 "a is an array, so its starting values go in braces
    Write one for each item, as in: a : i64[2] = { 1, 2, ... }.  An array that starts as zeros goes in buffers."
wrong C6 'i : Item = { all = { 0, 0 } }' 21 "an array of *u8 in data can only start as zeros
    Leave i.all out.  Only an array of reads *u8 takes strings and text names."
wrong 'C6, of today' 'a : *u8[2] = { 0, 0 }' 21 "an array of *u8 in data can only start as zeros
    Put a in buffers.  Only an array of reads *u8 takes strings and text names."
wrong C7 'i : Item = { nums = { 1,
    2 } }' 22 "i.nums has 3 items but 2 starting values
$each"
wrong 'C7, too many' 'i : Item = { nums = { 1, 2, 3,
    4, 5 } }' 22 "i.nums has 3 items but 5 starting values
$each"
wrong 'C7, structs' 'p : Pair[3] = { { }, { } }' 21 "p has 3 items but 2 starting values
$each"
wrong C8 'p : Pair = { x = 1,
    z = 2 }' 22 "Pair has no field named z
    Check the spelling in struct Pair."
wrong C9 'k : Line = { from = { at = { x = 1,
    y = 2, x = 3 } } }' 22 "k.from.at.x already has a starting value, on line 21
    Give each field one value."
wrong C10 'i : Item = { next = 1 }' 21 "i.next is *Item, and a pointer in data starts as 0
    Write 0, or leave the field out."
wrong 'C10, a constant that is 0' 'i : Item = { next = NIL }' 21 "i.next is *Item, and a pointer in data starts as 0
    Write 0, or leave the field out."
wrong 'a pointer of today' 'k : *u8 = 1' 21 "a pointer in data starts as 0
    Write it as: k : *u8 = 0"
text='    It is reads *u8, a pointer to text.'
wrong C11 'i : Item = { name = 1 }' 21 "i.name must start as a string, a name from text, or 0
$text"
wrong 'C11, a constant' 'i : Item = { name = NIL }' 21 "i.name must start as a string, a name from text, or 0
$text"
wrong 'C11, a variable' 'k : reads *u8 = count' 21 "k must start as a string, a name from text, or 0
$text"
wrong 'C11, as' 'k : reads *u8 = help as u64' 21 "k must start as a string, a name from text, or 0
$text"
wrong 'C11, a length' 'k : reads *u8 = help.len' 21 "k must start as a string, a name from text, or 0
$text"
wrong 'a text not declared' 'k : reads *u8 = nope' 21 "nope is not declared
    Check the spelling, or add it to the text section."
wrong 'a text not declared, a field' 'i : Item = { name = nope }' 21 "nope is not declared
    Check the spelling, or add it to the text section."
wrong C12 'p : Pair = { x = "a" }' 21 "p.x must start as a number, not a string
    It is i16.  A field that holds a string is reads *u8."
wrong 'a decimal' 'i : Item = { scale = 1 }' 21 "the starting value of i.scale must be a decimal, such as 0.0
    i.scale is f32."
wrong 'a decimal for a number' 'p : Pair = { x = HALF }' 21 "HALF is a decimal constant, and a whole number goes here
    Write a whole number.  To turn a decimal into a whole number, use fit."
wrong 'a variable' 'p : Pair = { x = count }' 21 "the starting value of p.x must be a constant, but count is not one
    Write a number, a character or the name of a const."
wrong 'no text' 'p : Pair = { x = room.len }' 21 "room is not a text string, so it has no .len
    Only names from the text section have a length."
wrong 'not declared' 'p : Pair = { x = nope }' 21 "nope is not declared
    Check the spelling, or declare it in the const section."
wrong 'it does not fit' 'k : Line = { from = { at = { y = 40000 } } }' 21 "40000 does not fit in k.from.at.y, which is i16
    i16 holds -32768 to 32767."
wrong 'an item does not fit' 'i : Item = { nums = { 1, 300, 2 } }' 21 "300 does not fit in an item of i.nums, which is u8
    u8 holds 0 to 255."
wrong 'an array of texts takes no 0' 'i : Item = { words = { "a", 0 } }' 21 "a starting value of i.words must be a string or a name from text
    i.words holds reads pointers to text."
wrong 'a string in an array of numbers' 'i : Item = { nums = { 1, "a", 2 } }' 21 "i.nums holds numbers, so a string cannot go in it
    For strings, declare it as reads *u8[3]."

# The order: as written, and reading before checking.
wrong 'the first of two' 'i : Item = { flags = -1, kind = 300 }' 21 "-1 does not fit in i.flags, which is u32
    u32 holds 0 to 4294967295."
wrong 'the count before the values' 'i : Item = { nums = { 300, 1 } }' 21 "i.nums has 3 items but 2 starting values
$each"
wrong 'a name before its value' 'p : Pair = { z = 40000 }' 21 "Pair has no field named z
    Check the spelling in struct Pair."
wrong 'reading comes first' 'p : Pair = { z = 1 }
        q : Pair = { x: 1 }' 22 "expected = after the field x of q, found ':'
    Write it as: x = 1.  The type is in the struct already."

right 'a new line after each { and ,' 'p : Pair[2] = {
    {
    x = 1,
    y = 2 },
    { } }'
right 'nothing given' 'k : Line = { }'
right 'a sum with .len in an array' 'i : Item = { nums = { help.len + 0, 1, 2 } }'
right '0 as another type, of today' 'k : reads *u8 = 0 as u64'
right 'a number as another type, of today' 'k : i64 = 5 as u64'

# 1,000 braces deep: an ordinary message.
deep=$(awk 'BEGIN { s = "9"; for (i = 0; i < 1000; i++) s = "{ " s " }"; print s }')
wrong '1,000 deep' "k : i64[1] = $deep" 21 "k[0] is i64, so it has one starting value, not braces
    Only an array or a struct takes its values in braces."

# names lists the value of a field or an item that nothing declares, and never
# the field.
program 'p : Pair = { x = nope, y = ONE }
        a : i64[2] = { 1, gone }' > "$t/w.j10"
is "names" "21 nope 22 gone" "$(cd "$t" && "$tr" names w.j10 | awk '{ gsub(/[^A-Za-z0-9]+/, " "); print }' | grep -o '[0-9]* *\(nope\|gone\)\|\(nope\|gone\) *[0-9]*' | awk '{ if ($1 ~ /^[0-9]+$/) print $1, $2; else print $2, $1 }' | tr '\n' ' ' | sed 's/ $//')"

# users: a field is no use of a constant with its name.  Its value is one, and so
# is the type before the =.
mkdir "$t/u"
cat > "$t/u/ulib.j10" << 'END'
library ulib

const   public size = 3

struct  public Item { size: i64, more: i64 }

data    public top : Item = { size = 1 }
END
cat > "$t/u/uses.j10" << 'END'
program uses
use ulib

struct  Own { size: i64, more: i64 }

data    a : Own = { size = 1,
                    more = size }
        b : Item = { size = 2 }
        c : *Item = 0

functions
    start()

code
function start {
    regs  rbx n : i64

    mov size, n
    if n = size { call exit(0) }
    call exit(1)
}
END
lines() { (cd "$t/u" && "$tr" users "$1" . 2>&1) | grep -o 'uses\.j10:[0-9]*' | cut -d : -f 2 | sort -nu | tr '\n' ' '; }
for name in size Item more top; do
    is "users $name, as ./jp10-seed" "$(cd "$t/u" && "$c" users $name . 2>&1; echo $?)" "$(cd "$t/u" && "$tr" users $name . 2>&1; echo $?)"
done
is "names, as ./jp10-seed" "$(cd "$t" && "$c" names w.j10 2>&1; echo $?)" "$(cd "$t" && "$tr" names w.j10 2>&1; echo $?)"
is "users of a constant" "7 18 19 " "$(lines size)"
is "users of a struct" "8 9 " "$(lines Item)"

# A variable counts at its size.
cat > "$t/w.j10" << 'END'
program w
struct  Huge { a: u8[1073741824] }
data    k : Huge = { }
functions
    start()
code
function start {
    call exit(0)
}
END
is "more than 1 GiB" "w.j10:3: error: data and buffers come to more than 1 GiB with k
    Together they may be at most 1073741824 bytes, so that named variables stay at their fixed low addresses.
1" "$(cd "$t" && "$tr" check w.j10 2>&1; echo $?)"

echo "vals $n"
echo "vals-compared $compared"
echo "skipped $skipped"
echo "vals-failed $failed"
[ "$failed" -eq 0 ]

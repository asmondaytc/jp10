#!/bin/sh
# self/wordtest.sh - what self/words.sh writes in the editor and the documents.
#
#   sh self/wordtest.sh [FOLDER]
#
# FOLDER has the editor/ and docs/ to look at, and is this project if not given.  They
# have to be as sh self/words.sh writes them.  Then copies of the three files: one word
# changed in each part that is written has to be found, and put right to the byte.  What
# it cannot know, a format with another number or a mark that is not there, is refused,
# and nothing is written.
#
# words.sh and what it runs have three limits: LIMIT seconds of processor time, CLOCK
# seconds on the clock, for one that waits and does nothing, and 10 MB in a file, for
# one that writes for ever.  A run that reaches one is a failure, and ends this
# test at once: it never blocks the gate.  A good run needs a tenth of a second.
#
# Of 19 changes that broke words.sh or words.awk on purpose, the tests here find 18.
# The other is "make_part lua || exit 2" without its "|| exit 2".  It changes nothing:
# every part reads the same words with the same checks, so what stops the first part
# stops the next one too, in fill, with the same message and status, before anything is
# written.  Only the message then comes twice.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch" LC_ALL=C
if [ -z "${JP10_BUILT:-}" ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
from=${1:-.}
t=$(mktemp -d "$TMPDIR/z.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
fail=0
tests=0
bad() { fail=$((fail + 1)); echo "FAIL $*"; }

LIMIT=10
CLOCK=30
limited() {     # WORDS.SH ARGUMENT...: its status, or 3, 124 or 137 when a limit stopped it
    (ulimit -c 0; ulimit -S -t "$LIMIT" && ulimit -f 20480 && exec timeout -k 5 "$CLOCK" sh "$@")
}
stopped() { [ "$1" = 3 ] || [ "$1" = 124 ] || [ "$1" -ge 128 ]; }
words() {       # ARGUMENT...
    limited self/words.sh "$@"
    got=$?
    if stopped "$got"; then
        echo "FAIL self/words.sh $* did not end, and a limit stopped it: status $got" >> "$t/hung"
    fi
    return "$got"
}
# After each run: one that did not end is enough.
ends() {
    [ -s "$t/hung" ] || return 0
    cat "$t/hung"
    [ ! -s "$t/said" ] || head -n 3 "$t/said"
    echo failed
    exit 1
}

tests=$((tests + 1))
words check "$from" > "$t/said" 2>&1 || bad "$(cat "$t/said")"

ends

lua=editor/lite-xl/jp10/words.lua sheet=docs/cheatsheet.md ref=docs/reference.md
fresh() {       # the three files, in $t/f
    rm -rf "$t/f"
    mkdir -p "$t/f/docs" "$t/f/editor/lite-xl/jp10"
    for f in $lua $sheet $ref; do cp "$from/$f" "$t/f/$f" || exit 2; done
}

# One word changed: check finds it and writes nothing, and the next run puts it right.
changed() {     # FILE SED
    tests=$((tests + 1))
    fresh
    sed "$2" "$from/$1" > "$t/f/$1"
    cp "$t/f/$1" "$t/old"
    [ "$(diff "$from/$1" "$t/old" | grep -c '^>')" = 1 ] || { bad "$1: $2 does not change one line"; return; }
    words check "$t/f" > "$t/said" 2>&1
    got=$?
    ends
    [ "$got" = 1 ] && [ "$(grep ' is old: ' "$t/said")" = "$1 is old: run sh self/words.sh" ] ||
        bad "$1: $2 is not found: status $got, $(cat "$t/said")"
    cmp -s "$t/old" "$t/f/$1" || bad "$1: check wrote in it"
    got=$(words "$t/f" 2>&1) || bad "$1: status $? after $2"
    ends
    [ "$got" = "wrote $1" ] || bad "$1: $2: it says $got"
    cmp -s "$from/$1" "$t/f/$1" || bad "$1: $2 is not put right"
}
changed $lua 's/"offsetof"/"ofsetof"/'
changed $lua 's/^    \["jl"\] = "b less/    ["jl"] = "b more/'
changed $sheet 's/^- `cmp` `test`$/- `cmp` `tset`/'
changed $sheet 's/| `jg` | `ja` |/| `jg` | `jae` |/'
changed $ref 's/^\(| `imul a, b` | b = b\) \* a/\1 + a/'
changed $ref 's/; overflow: `jo` `jno`;/; overflow: `jo`;/'
changed $ref 's/^\(- Jumps of the processor.*\) `jrcxz`/\1/'

# All three are gone or old: all three are named, and written.
tests=$((tests + 1))
fresh
rm "$t/f/$lua"
sed -i 's/^- `cmp` `test`$//' "$t/f/$sheet"
sed -i 's/^- Registers: .*$//' "$t/f/$ref"
words check "$t/f" > "$t/said" 2>&1
got="$? $(grep -c ' is old: ' "$t/said")"
ends
[ "$got" = "1 3" ] || bad "three old files: $got"
words "$t/f" > /dev/null 2>&1 || bad "three old files are not written: $?"
ends
for f in $lua $sheet $ref; do cmp -s "$from/$f" "$t/f/$f" || bad "$f is not written again"; done

# Refused with 2 and a message, and nothing is written, also not in another file.
refused() {     # WHAT WORDS-OF-THE-MESSAGE TRANSLATOR
    rm -f "$t/f/$lua"
    cp -R "$t/f" "$t/was"
    for mode in check ""; do
        tests=$((tests + 1))
        words $mode "$t/f" "$3" > "$t/said" 2>&1
        got=$?
        ends
        [ "$got" = 2 ] && grep -qF -- "$2" "$t/said" || bad "$1: status $got, $(cat "$t/said")"
        diff -r "$t/was" "$t/f" > /dev/null || bad "$1: something was written"
    done
    rm -rf "$t/was"
}
says() {        # SED: a translator whose words are changed so
    self/check instructions | sed "$1" > "$t/words"
    self/check instructions | cmp -s - "$t/words" && bad "$1 changes nothing"
    printf '#!/bin/sh\ncat "%s"\n' "$t/words" > "$t/tr"
    chmod +x "$t/tr"
}
tab=$(printf '\t')
fresh
says "1s/1\$/2/";                       refused "another format" "format 2 of jp10 instructions is not known" "$t/tr"
says "1d";                              refused "no first line" "this is not the output of jp10 instructions" "$t/tr"
says "s/${tab}shift${tab}/${tab}slide${tab}/"; refused "another kind" "shl: the kind slide is not known" "$t/tr"
says "s/${tab}lose${tab}/${tab}drop${tab}/";   refused "other flags" "shl: the flags drop are not known" "$t/tr"
says "s/${tab}unsigned${tab}/${tab}natural${tab}/"; refused "another sign" "shr: the sign natural is not known" "$t/tr"
says "s/${tab}E,S,O${tab}/${tab}E,S,Q${tab}/";  refused "another group" "inc: no jumps are known as Q" "$t/tr"
says "/^foreign/d";                     refused "a kind of line is gone" "there is no line of the kind foreign" "$t/tr"
says "/^instruction${tab}inc/s/${tab}[^${tab}]*\$//"; refused "a field is gone" "inc: 12 fields, and not 13" "$t/tr"
says "/^jump${tab}jl/s/${tab}[^${tab}]*\$//"; refused "a field of a jump is gone" "jl: 6 fields, and not 7" "$t/tr"
says "/^jump${tab}/s/${tab}S${tab}/${tab}Z${tab}/"; refused "a group of jumps by another name" "jl: the group Z is not known" "$t/tr"
says "s/^\(instruction${tab}inc${tab}one${tab}\)1/\13/"; refused "three operands" "inc: 3 operands" "$t/tr"
printf '#!/bin/sh\nself/check instructions\nexit 1\n' > "$t/tr"
refused "a translator that fails" "instructions failed" "$t/tr"
for place in "$sheet instructions" "$sheet jumps" "$ref table" "$ref kept"; do
    file=${place% *}
    part=${place#* }
    fresh
    sed -i "/^<!-- from jp10 instructions: $part\./d" "$t/f/$file"
    refused "no mark" "$file: the part $part is not there" self/check
    fresh
    sed -i "/^<!-- from jp10 instructions: $part\./{p;a <!-- end -->
}" "$t/f/$file"
    refused "a mark that is there twice" "$file: the part $part is there twice" self/check
    fresh
    sed -i "/^<!-- from jp10 instructions: $part\./,/^<!-- end -->\$/{/^<!-- end -->\$/d}" "$t/f/$file"
    refused "no end" "$file: the part $part has no <!-- end -->" self/check
done

# What the format allows to come later is passed over.
tests=$((tests + 1))
says "s/^instruction${tab}.*/&${tab}more/; s/^jump${tab}.*/&${tab}more/; \$a opcode${tab}inc${tab}ff"
fresh
words check "$t/f" "$t/tr" > "$t/said" 2>&1 || bad "a new field and a new kind of line: $(cat "$t/said")"

ends

# Copies that never end, broken on purpose: one that only works, one that writes for
# ever, and a translator that waits.  A limit has to stop each, and say so.
endless() {     # WHAT STATUS WORDS-OF-THE-MESSAGE TRANSLATOR
    tests=$((tests + 1))
    fresh
    limited "$t/b/self/words.sh" "$t/f" "$4" > "$t/said" 2>&1
    got=$?
    [ "$got" = "$2" ] && stopped "$got" && { [ -z "$3" ] || grep -qF -- "$3" "$t/said"; } ||
        bad "$1 is not stopped as it should be: status $got, $(head -n 2 "$t/said")"
    for f in $lua $sheet $ref; do cmp -s "$from/$f" "$t/f/$f" || bad "$1: something was written in $f"; done
}
mkdir -p "$t/b/self"
cp self/words.sh "$t/b/self/"
LIMIT=1
{ cat self/words.awk; echo 'BEGIN { while (1) n++ }'; } > "$t/b/self/words.awk"
endless "a loop" 3 "self/words.awk, the part lua, was stopped: status 152" "$PWD/self/check"
{ cat self/words.awk; echo 'BEGIN { while (1) print "a line that is written again and again" }'; } > "$t/b/self/words.awk"
LIMIT=10
endless "a loop that writes" 3 "self/words.awk, the part lua, was stopped: status 153" "$PWD/self/check"
cp self/words.awk "$t/b/self/"
printf '#!/bin/sh\nexec sleep 30\n' > "$t/tr"
CLOCK=1
endless "a translator that waits" 124 "" "$t/tr"

echo "words $tests"
echo "fail $fail"
[ "$fail" -eq 0 ] && echo ok || { echo failed; exit 1; }

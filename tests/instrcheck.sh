#!/bin/sh
# jp10 instructions (docs/papers/instructions.md), for section 38 of
# tests/run_tests.sh.
#
#   sh tests/instrcheck.sh JP10 FOLDER PART [JOBS]
#
# JP10 is the jp10 to test, with its whole path, and FOLDER a scratch folder.
# Nothing is printed and the status is 0 when PART is right; else what is wrong.
#
#   format    the first line, the kinds of lines and their fields, the words of the
#             lists in src/parse.c, the whole text; the usage, and a full disk
#   programs  what it says of each instruction, against what jp10 check says of a
#             small program for each instruction, type and jump
#   jumps     what it says of each jump, against a program that takes them
#   words     which words may be a name, against what jp10 check says
[ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ] || { echo "usage: sh tests/instrcheck.sh JP10 FOLDER PART [JOBS]" >&2; exit 2; }
export SHELL=/bin/sh LC_ALL=C
unset JP10_TEST_BUILD
jp10=$1 out=$2 part=$3 jobs=${4:-2}
mkdir -p "$out"
out=$(cd "$out" && pwd)
said=$out/said

wrong() { echo "$*"; exit 1; }

"$jp10" instructions > "$said" 2> "$out/err" || wrong "status $?: $(head -1 "$out/err")"
[ ! -s "$out/err" ] || wrong "on standard error: $(head -1 "$out/err")"

# The words of a list in src/parse.c, one to a line.
list() {
    awk -v name="$1" 'index($0, "const " name "[") { on = 1; sub(/^[^{]*[{]/, "") }
        on { gsub(/\/\*[^*]*\*\//, ""); s = $0
             while (match(s, /"[^"]*"/)) { print substr(s, RSTART + 1, RLENGTH - 2); s = substr(s, RSTART + RLENGTH) }
             if (/NULL/) exit }' src/parse.c
}
words() { awk -F'\t' -v kind="$1" '$1 == kind { print $2 }' "$said"; }
same() {        # WHAT FILE: standard input is the same
    cat > "$out/is"
    [ -s "$2" ] || wrong "$1: nothing to compare with"
    cmp -s "$2" "$out/is" || wrong "$1: $(diff "$2" "$out/is" | sed -n '2,3p' | tr '\n' ' ')"
}

case $part in
format)
    awk -F'\t' '
        BEGIN {
            split("instruction 38 13 jump 16 7 instead 5 3 foreign 18 2 keyword 38 2 statement 2 2 type 10 2 register 32 2", w, " ")
            for (i = 1; i in w; i += 3) { kind[++n] = w[i]; many[w[i]] = w[i + 1]; fields[w[i]] = w[i + 2] }
            at = 1
        }
        NR == 1 { if ($0 != "jp10-instructions\t1") print "the first line is " $0; next }
        !($1 in many) { print "line " NR " starts with " $1; next }
        { while (at < n && kind[at] != $1) at++
          if (kind[at] != $1) print "line " NR ", " $1 ", is not in its place"
          if (NF != fields[$1]) print "line " NR " has " NF " fields"
          if (/[|\r]/) print "line " NR " has a character that may not be in it"
          for (i = 1; i <= NF; i++) if ($i == "") print "line " NR ": field " i " is empty"
          if (($1 == "instruction" || $1 == "jump") && length($NF) > 60) print "line " NR ": its text is too long"
          got[$1]++ }
        END { for (k in many) if (got[k] != many[k]) print got[k] + 0 " lines of " k ", not " many[k] }' "$said" > "$out/bad"
    awk -f tests/instructions/rows.awk "$said" >> "$out/bad"
    [ ! -s "$out/bad" ] || wrong "$(head -3 "$out/bad")"
    (list one_operand_ops; list two_operand_ops) > "$out/list"
    words instruction | same "the instructions and src/parse.c" "$out/list"
    list jump_words > "$out/list"
    words jump | same "the jumps and src/parse.c" "$out/list"
    list foreign_jumps > "$out/list"
    words foreign | same "the foreign jumps and src/parse.c" "$out/list"
    list keywords > "$out/list"
    (words keyword; words instead) | same "the keywords and src/parse.c" "$out/list"
    same "the whole text and tests/instructions/instructions.expected" tests/instructions/instructions.expected < "$said"
    "$jp10" > "$out/usage" 2>&1
    grep -q '^       jp10 instructions   *[a-z]' "$out/usage" || wrong "the usage does not have it"
    for more in x --check tests/hello.j10; do
        "$jp10" instructions $more > "$out/got" 2>&1
        [ $? = 2 ] && cmp -s "$out/usage" "$out/got" || wrong "jp10 instructions $more does not give the usage, and 2"
    done
    if [ -w /dev/full ]; then
        "$jp10" instructions > /dev/full 2> "$out/err"
        [ "$? $(cat "$out/err")" = "1 jp10: error: cannot write the instructions
    Check that the disk is not full." ] || wrong "a full disk: $(cat "$out/err")"
    fi
    ;;
programs)
    rm -rf "$out/p"
    mkdir "$out/p"
    awk -v out="$out/p" -f tests/instructions/programs.awk "$said" > "$out/list" || wrong "the programs could not be written"
    all=$(wc -l < "$out/list")
    [ "$all" -ge 2500 ] || wrong "only $all programs"
    # each job takes every so manyth of them
    j=0
    while [ $j -lt "$jobs" ]; do
        (
            n=$((j + 1))
            while [ $n -le "$all" ]; do
                line=0
                if ! err=$("$jp10" check "$out/p/$n.j10" 2>&1); then
                    line=${err%%: error: *}
                    line=${line##*:}
                fi
                echo "$n $line"
                n=$((n + jobs))
            done > "$out/p/got.$j"
        ) &
        j=$((j + 1))
    done
    wait
    cat "$out"/p/got.* | awk -v list="$out/list" -v all="$all" '
        BEGIN { FS = "\t"; while ((getline < list) > 0) { want[$1] = " " $2 " "; what[$1] = $3 }; FS = " " }
        { split($0, w, " "); got++
          if (!index(want[w[1]], " " w[2] " ")) print w[1] ".j10: " what[w[1]] ": " (w[2] == 0 ? "it is taken" : "refused on line " w[2]) ", and wanted was" want[w[1]] }
        END { if (got != all) print got + 0 " of " all " programs were tried" }' > "$out/bad"
    [ ! -s "$out/bad" ] || wrong "$(sort -n "$out/bad" | head -3)"
    rm -rf "$out/p"
    ;;
jumps)
    awk -v write=1 -f tests/instructions/jumps.awk "$said" > "$out/jumps.j10" || wrong "the program could not be written"
    "$jp10" build "$out/jumps.j10" > "$out/err" 2>&1 || wrong "jumps.j10 does not build: $(head -1 "$out/err")"
    "$out/jumps" > "$out/lines" || wrong "jumps ended with $?"
    awk -f tests/instructions/jumps.awk "$out/lines" "$said" > "$out/bad" || wrong "what it printed could not be read"
    [ ! -s "$out/bad" ] || wrong "$(sort -u "$out/bad" | head -3)"
    ;;
words)
    # refused as a name: what jp10 keeps; taken: the types, ask and asks
    for kind in instruction jump instead foreign keyword register statement type; do
        for word in $(words $kind); do
            printf 'program t\n\nfunctions\n    start()\n\ncode\nfunction start {\n    regs rbx %s : i64\n\n    mov 1, %s\n    call exit(0)\n}\n' "$word" "$word" > "$out/name.j10"
            "$jp10" check "$out/name.j10" > "$out/err" 2>&1
            echo "$? $kind $word"
        done
    done > "$out/names"
    awk '$1 != ($2 != "statement" && $2 != "type") { print $3 ", " $2 ": " ($1 ? "refused" : "taken") " as a name" }
        END { if (NR != 159) print NR " words were tried" }' "$out/names" > "$out/bad"
    [ ! -s "$out/bad" ] || wrong "$(head -3 "$out/bad")"
    ;;
*) wrong "no part $part" ;;
esac

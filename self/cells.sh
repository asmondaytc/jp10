#!/bin/sh
# self/cells.sh - is every cell of self/instr.j10 needed?
#
#   sh self/cells.sh [ROW...]
#
# It changes one field of one row to another value it may have, builds that copy, and
# runs self/itable.j10 and the programs of self/grid.sh that have the row's instruction
# or jump in them.  One of the two has to say something else than before, or nothing
# reads the cell.  What jp10 instructions prints is not looked at: it prints nearly all
# of them, and it is the only reader of a jump's same and of does, so those are left out.  The cells that cannot matter are listed here, each with why, and one that is
# listed and does matter is wrong too.  A ROW is the name of an instruction or a jump;
# without one all of them are done, which takes some minutes.  Not in the gate: run it
# when a row changes.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch" LC_ALL=C
unset JP10_TEST_BUILD

# ROW FIELD, and why it cannot matter.
free='
'

if [ "${1:-}" = one ]; then
    top=$2 n=$3
    here=$top/$n
    mkdir "$here"
    IFS='	' read -r row field old new < "$top/cell.$n"
    [ "$old" != - ] || old=
    cp self/*.j10 "$here/"
    awk -v row="$row" -v field="$field" -v old="$old" -v new="$new" '
        index($0, "{ name = \"" row "\", id = ") {
            at = index($0, field " = " old)
            if (old == "") { sub(/, does = /, ", " field " = " new "&"); done = 1 }
            else if (at) { $0 = substr($0, 1, at - 1) field " = " new substr($0, at + length(field " = " old)); done = 1 }
        }
        { print }
        END { exit !done }' self/instr.j10 > "$here/instr.j10" || { echo "BAD  $row $field"; exit; }
    if ! ./jp10-seed build "$here/check.j10" > "$here/built" 2>&1 || ! ./jp10-seed build "$here/itable.j10" >> "$here/built" 2>&1; then
        echo "NOT TESTED  $row $field $old -> $new: $(grep -m 1 error "$here/built")"
        rm -rf "$here"
        exit
    fi
    by=
    "$here/itable" > /dev/null 2>&1 || by="the table's own test"
    if [ -z "$by" ]; then
        grep -E "[ 	]$row( |,|\$)" "$top/list" > "$here/list"
        sh self/cells.sh tell "$top/whole/check" "$top" "$here/list" > "$here/c.out"
        sh self/cells.sh tell "$here/check" "$top" "$here/list" > "$here/j.out"
        cmp -s "$here/c.out" "$here/j.out" || by="the programs"
    fi
    echo "${by:+caught}${by:-MISSED}	$row $field ${old:-0} -> $new" | sed "s/^caught.*	/caught  /; s/^MISSED	/MISSED  /"
    rm -rf "$here"
    exit
fi
if [ "${1:-}" = tell ]; then
    cd "$3/p" || exit 2
    while IFS='	' read -r p what; do
        echo "== $p"
        for verb in asm regs notes; do timeout 20 "$2" $verb "$p.j10" 2>&1; echo "-- $verb $?"; done
    done < "$4"
    exit
fi

JOBS=$(sh self/jobs.sh) || exit 2
make -s jp10-seed self/where.j10 || exit 2
top=$(mktemp -d "$TMPDIR/c.XXXXXX") || exit 2
trap 'rm -rf "$top"' EXIT
mkdir "$top/p" "$top/whole"
cp self/*.j10 "$top/whole/"
./jp10-seed build "$top/whole/check.j10" > "$top/built" 2>&1 || { cat "$top/built"; exit 2; }
./jp10-seed instructions > "$top/words" || exit 2
awk -v out="$top/p" -f tests/instructions/programs.awk "$top/words" | cut -f 1,3 > "$top/list"
awk -v out="$top/p" -f self/grid.awk "$top/words" >> "$top/list"

awk -v top="$top" -v want=" $* " '
    # The value a field gets instead of its own.
    function other(f, v) {
        if (f == "kind") return v == "IK_ARITH" ? "IK_SHIFT" : "IK_ARITH"
        if (f == "operands") return v == 1 ? 2 : 1
        if (f == "second") return v == "S_READ" ? "S_BOTH" : v == "S_WRITE" ? "S_BOTH" : "S_WRITE"
        if (f == "sign") return v == "" ? "ONLY_SIGNED" : v == "ONLY_SIGNED" ? "ONLY_UNSIGNED" : "ONLY_SIGNED"
        if (f == "pointers") return v == "" ? 1 : 0
        if (f == "from" || f == "to") return v == 64 ? 32 : 64
        if (f == "flags") return v == "" ? "F_LOSE" : "F_KEEP"
        if (f == "if_signed") return v ~ /J_SIGNED/ ? "J_EQUAL" : "J_EQUAL + J_SIGNED"
        if (f == "if_not") return v ~ /J_UNSIGNED/ ? "J_EQUAL" : "J_EQUAL + J_UNSIGNED"
        if (f == "decimal") return v == "\"add\"" ? "\"sub\"" : "\"add\""
        if (f == "opposite" || f == "same") return v == "JMP_JL" ? "JMP_JG" : "JMP_JL"
        if (f == "other") return v == "NO_JUMP" ? "JMP_JL" : "NO_JUMP"
    }
    /^ +\{ name = "[a-z0-9]+", id = / {
        split($0, w, "\"")
        if (want != "  " && !index(want, " " w[2] " ")) next
        k = split(/id = I_/ ? "kind operands second sign pointers from to flags if_signed if_not decimal" : "opposite other", f, " ")
        for (i = 1; i <= k; i++) {
            v = ""
            if (match($0, "[ ,]" f[i] " = [^,}]*")) { v = substr($0, RSTART, RLENGTH); sub(/^[^=]*= /, "", v); sub(/ +$/, "", v) }
            printf "%s\t%s\t%s\t%s\n", w[2], f[i], v == "" ? "-" : v, other(f[i], v) > (top "/cell." ++n)
            close(top "/cell." n)
            print n
        }
    }' self/instr.j10 > "$top/todo"
[ -s "$top/todo" ] || { echo "no such row"; exit 2; }
xargs -P "$JOBS" -n 1 sh self/cells.sh one "$top" < "$top/todo" > "$top/said"

echo "$free" | sed '/^$/d' | cut -d' ' -f1,2 | sort > "$top/free"
grep '^MISSED' "$top/said" | awk '{ print $2, $3 }' | sort > "$top/missed"
bad=0
grep -v '^caught\|^MISSED' "$top/said" && bad=1
while read -r cell; do grep -qxF "$cell" "$top/free" || { grep "^MISSED  $cell " "$top/said"; bad=1; }; done < "$top/missed"
while read -r cell; do ! grep -q "^caught  $cell " "$top/said" || { echo "listed as free, and it is not: $cell"; bad=1; }; done < "$top/free"
echo "cells $(wc -l < "$top/todo")"
echo "caught $(grep -c '^caught' "$top/said")"
echo "free $(comm -12 "$top/free" "$top/missed" | wc -l)"
exit $bad

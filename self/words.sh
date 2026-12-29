#!/bin/sh
# self/words.sh - what the editor and the documents say of the instructions, from
# the translator (docs/papers/instructions.md).
#
#   sh self/words.sh [FOLDER [TRANSLATOR]]         writes it
#   sh self/words.sh check [FOLDER [TRANSLATOR]]   writes nothing, and names what is old
#
# FOLDER has editor/ and docs/, and is this project if not given.  TRANSLATOR is
# self/check if not given: the output of its "instructions" is read.
#
#   editor/lite-xl/jp10/words.lua   the whole file
#   docs/cheatsheet.md              the parts instructions and jumps
#   docs/reference.md               the parts table and kept
#
# A part of a document stands between two lines, which are written by hand, once:
#
#   <!-- from jp10 instructions: jumps.  sh self/words.sh writes it. -->
#   <!-- end -->
#
# The status is 0, 1 when something is old, and 2 when it cannot say: then nothing
# is written.  3 is that a limit stopped a program it runs (self/wordtest.sh sets them),
# and nothing is written then either.  self/words.awk makes the text.

cd "$(dirname "$0")/.." || exit 2
export LC_ALL=C
mode=write
if [ "${1:-}" = check ]; then mode=check; shift; fi
if [ $# -gt 2 ]; then echo "usage: sh self/words.sh [check] [FOLDER [TRANSLATOR]]" >&2; exit 2; fi
folder=${1:-.}
tr=${2:-self/check}
case $tr in */*) ;; *) tr=./$tr ;; esac

mkdir -p self/scratch
t=$(mktemp -d self/scratch/w.XXXXXX) || exit 2
trap 'rm -rf "$t"' EXIT

# STATUS of WHAT: from 128 on, a signal ended it.
ended() {       # STATUS WHAT
    [ "$1" -ge 128 ] || return "$1"
    echo "self/words.sh: $2 was stopped: status $1" >&2
    exit 3
}

"$tr" instructions > "$t/words"
got=$?
if ! ended "$got" "$tr instructions"; then
    echo "self/words.sh: $tr instructions failed; build it with ./jp10-seed build self/check.j10" >&2
    exit 2
fi

make_part() {   # PART
    awk -v part="$1" -f self/words.awk "$t/words" > "$t/$1"
    ended $? "self/words.awk, the part $1,"
}

# FILE with the text of each PART between its marks, in $t/new.
fill() {        # FILE PART...
    file=$1
    shift
    cp "$folder/$file" "$t/new" || return 1
    for part in "$@"; do
        make_part "$part" || return 1
        awk -v part="$part" -v from="$t/$part" -v file="$file" '
            function bad(s) { print "self/words.sh: " file ": " s > "/dev/stderr"; dead = 1; exit 1 }
            $0 == "<!-- from jp10 instructions: " part ".  sh self/words.sh writes it. -->" {
                if (n++) bad("the part " part " is there twice")
                print
                while ((getline line < from) > 0) print line
                inside = 1
                next
            }
            inside && /^<!-- from jp10 instructions: / { bad("the part " part " has no <!-- end -->") }
            inside && $0 == "<!-- end -->" { inside = 0 }
            !inside { print }
            END {
                if (dead) exit 1
                if (!n) bad("the part " part " is not there")
                if (inside) bad("the part " part " has no <!-- end -->")
            }' "$t/new" > "$t/next"
        ended $? "the search for the part $part in $file" || return 1
        mv "$t/next" "$t/new"
    done
}

# All three first, so that nothing is written when one cannot be.
make_part lua || exit 2
fill docs/cheatsheet.md instructions jumps || exit 2
mv "$t/new" "$t/cheatsheet"
fill docs/reference.md table kept || exit 2
mv "$t/new" "$t/reference"

status=0
settle() {      # NEW FILE
    cmp -s "$1" "$folder/$2" && return
    if [ "$mode" = check ]; then
        echo "$2 is old: run sh self/words.sh"
        diff "$folder/$2" "$1" 2> /dev/null | sed -n '2,4s/^/    /p'
        status=1
    else
        cat "$1" > "$folder/$2" || { status=2; return; }
        echo "wrote $2"
    fi
}
settle "$t/lua" editor/lite-xl/jp10/words.lua
settle "$t/cheatsheet" docs/cheatsheet.md
settle "$t/reference" docs/reference.md
exit "$status"

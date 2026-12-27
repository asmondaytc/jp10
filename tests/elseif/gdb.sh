#!/bin/sh
# gdb.sh SOURCE PROGRAM MOST: what gdb shows of the function f of SOURCE, built as
# PROGRAM, with 0 to MOST words after its name: the lines "next" goes through, up to
# the } of f, and where breakpoints on all of its else ifs, by hand or not, stop.
[ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ] || { echo "usage: sh tests/elseif/gdb.sh SOURCE PROGRAM MOST" >&2; exit 2; }
export SHELL=/bin/sh LC_ALL=C
at=$(sed -n '/^ *} else.*if /=' "$1")
words=
for n in $(seq 0 "$3"); do
    { echo 'set startup-with-shell off'; echo 'break f'; echo "run $words"; yes next | head -n 24; } > "$2.next"
    { echo 'set startup-with-shell off'; for one in $at; do echo "break $one"; done
      echo "run $words"; yes continue | head -n 9; } > "$2.stop"
    echo "$n: next" $(gdb -q -nx -batch -x "$2.next" "$2" 2>&1 \
        | awk -F'\t' '/^[0-9]+\t/ { print $1; if ($2 == "}") exit }') \
        "- stops" $(gdb -q -nx -batch -x "$2.stop" "$2" 2>&1 | sed -n 's/^Breakpoint [0-9]*, f () at .*:\([0-9]*\)$/\1/p')
    words="$words x"
done

#!/bin/sh
# record-screens.sh - what xterm shows for the cases in screens.cases
#
#   sh tests/jpterm/record-screens.sh [FILE] > tests/jpterm/screens.xterm
#
# On an X display of its own (Xvfb), an xterm for each case.  screenagree
# writes the bytes, asks where the cursor is and has xterm print its screen.
# A line for each: the name, xterm's answers in hexadecimal, and the rows,
# with a | after each and no empty cells at their ends.  Colours are not
# recorded.  Needed again only when the cases change; the tests compare with
# the file.
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
T=$(cd "$(dirname "$0")" && pwd)
FILE=${1:-$T/screens.cases}
W=$(mktemp -d) || exit 1
mkdir "$W/home"
Xvfb -noreset -displayfd 3 -screen 0 1280x1024x24 -nolisten tcp 3> "$W/display" > "$W/xvfb.log" 2>&1 &
xvfb=$!
trap 'kill $xvfb 2> /dev/null; rm -rf "$W"' EXIT
trap 'exit 1' HUP INT TERM
k=0
until [ -s "$W/display" ] || [ $k -ge 200 ]; do k=$((k + 1)); sleep 0.05; done
unset WAYLAND_DISPLAY XAUTHORITY XTERM_SHELL
DISPLAY=:$(cat "$W/display") HOME="$W/home" LC_ALL=C.UTF-8
export DISPLAY HOME LC_ALL
"$T/../tools/screenagree" list "$FILE" "$W" > "$W/names" || exit 1
one() {         # NAME SIZE
    timeout 20 xterm -geometry "$2" -tn xterm-256color -xrm "*printerCommand: cat > $W/$1.printed" \
        -xrm '*printAttributes: 0' -xrm '*printerAutoClose: true' \
        -e "$T/../tools/screenagree" feed "$W/$1.in" "$W/$1.out" print > /dev/null 2>&1
    k=0
    until [ -s "$W/$1.printed" ] || [ $k -ge 40 ]; do k=$((k + 1)); sleep 0.05; done
}
n=0
while read -r name size; do
    one "$name" "$size" &
    n=$((n + 1))
    # eight at a time (the X server is a child as well, so not all are waited for)
    pids="$pids $!"
    [ $((n % 8)) != 0 ] || { wait $pids; pids=""; }
done < "$W/names"
[ -z "$pids" ] || wait $pids
bad=0
while read -r name size; do
    if [ ! -f "$W/$name.out" ] || [ ! -s "$W/$name.printed" ]; then
        echo "record-screens: nothing from xterm for $name" >&2
        bad=1
        continue
    fi
    printf '%s %s ' "$name" "$(od -An -v -tx1 "$W/$name.out" | tr -d ' \n')"
    tr -d '\r\f' < "$W/$name.printed" | sed "${size#*x}q" | sed 's/ *$/|/' | tr -d '\n'
    echo
done < "$W/names"
exit $bad

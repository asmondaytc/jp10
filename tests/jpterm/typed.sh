#!/bin/sh
# typed.sh - the program typed of docs/jpterm.md, in a real window, on an X
# display of its own (section 18).
#
#   sh tests/jpterm/typed.sh PROGRAM
#
# Runs PROGRAM without a display; then types in its window, makes the window
# larger, and presses Escape.  Prints what PROGRAM printed, and whether each
# picture was right, every pixel; docs/examples/typed.out is what all of it
# should be.  Ends with PROGRAM's status.
[ -n "$1" ] || { echo "usage: sh tests/jpterm/typed.sh PROGRAM" >&2; exit 2; }
WHO=typed
T=$(cd "$(dirname "$0")" && pwd)
program=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
mkdir -p "$program.x11"
set -- "$program.x11" normal window
. "$T/display.sh"
gcc -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=2 -std=c99 -O1 -o "$W/xside" "$T/../tools/xside.c" -lX11 || exit 98
timeout 20 "$program" 2>&1
echo "status $?"

server main -screen 0 640x480x24
export DISPLAY=":$number"
"$program" > "$W/out" 2>&1 &
show=$!
window() { id=$(xdotool search --onlyvisible --name '^typed$'); [ -n "$id" ]; }
await window || { echo "no window"; cat "$W/out"; exit 98; }
xdotool windowfocus --sync "$id"
right() {
    "$W/xside" picture "$id" "$W/seen.ppm" 2> /dev/null
    "$T/../tools/fontpaint" "$T/../../apps/jpterm/font" "$W/scene" "$W/seen.ppm" > "$W/said" 2>&1 \
        && grep -q '^right: ' "$W/said"
}
picture() {     # WIDE HIGH TEXT ITS-LENGTH
    printf '%s\n' "size $1 $2 202830" "text 10 10 80c0ff 202830 1 Type, and Escape ends:" \
        "text 10 40 f0f0e0 202830 0 $3" "fill $((10 + $4 * 9)) 40 2 18 ffc040" > "$W/scene"
    if await right; then echo "'$3': every pixel is right"; else echo "'$3': $(cat "$W/said")"; fi
}
xdotool type --delay 5 'Hello,, world'
picture 400 100 'Hello,, world' 13
xdotool key --delay 5 BackSpace BackSpace BackSpace BackSpace BackSpace BackSpace BackSpace
xdotool type --delay 5 ' JP10'
picture 400 100 'Hello, JP10' 11
xdotool windowsize --sync "$id" 500 200 2> /dev/null
picture 500 200 'Hello, JP10' 11
xdotool key Escape
await sh -c "! kill -0 $show 2> /dev/null" || { echo "Escape did not end it"; exit 97; }
wait $show
status=$?
show=
cat "$W/out"
exit $status

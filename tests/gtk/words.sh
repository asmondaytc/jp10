#!/bin/sh
# words.sh - the program words of docs/gtk.md, in a real window, on an X
# display of its own (section 18).
#
#   sh tests/gtk/words.sh PROGRAM
#
# Types three words, clicks Clear, types one more and presses Ctrl+Q.  Prints
# what the label said each time (read through tests/tools/gtksee.c), then
# what PROGRAM printed, GTK's complaints among it, and ends with its status.
# Before that, PROGRAM without a display.  docs/examples/words.out is what
# all of it should be.
[ -n "$1" ] || { echo "usage: sh tests/gtk/words.sh PROGRAM" >&2; exit 2; }
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
program=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
W="$program.x11"
rm -rf "$W"
mkdir -p "$W/home" "$W/run"
chmod 700 "$W/run"
gcc -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=2 -std=c99 -O1 -shared -fPIC -o "$W/gtksee.so" tests/tools/gtksee.c \
    $(pkg-config --cflags --libs gtk+-3.0) -ldl || exit 98

unset DISPLAY WAYLAND_DISPLAY XDG_SESSION_TYPE GTK_THEME GTK_MODULES
export GDK_BACKEND=x11 HOME="$W/home" XDG_CONFIG_HOME="$W/home/.config" \
    XDG_DATA_HOME="$W/home/.local/share" XDG_CACHE_HOME="$W/home/.cache" XDG_RUNTIME_DIR="$W/run" \
    DBUS_SESSION_BUS_ADDRESS=disabled: NO_AT_BRIDGE=1 GSETTINGS_BACKEND=memory GTK_IM_MODULE=gtk-im-context-simple
timeout 20 "$program" 2>&1
echo "status $?"

Xvfb -noreset -displayfd 3 -screen 0 640x480x24 -nolisten tcp 3> "$W/display" > "$W/xvfb.log" 2>&1 &
xvfb=$!
words=
trap 'kill $xvfb $words 2> /dev/null' EXIT
trap 'exit 1' HUP INT TERM
await() {       # until COMMAND works, ten seconds at most
    waited=0
    until "$@" > /dev/null 2>&1; do
        waited=$((waited + 1))
        [ $waited -lt 200 ] || return 1
        sleep 0.05
    done
}
await test -s "$W/display" || { echo "Xvfb did not start"; exit 98; }
DISPLAY=:$(cat "$W/display")
export DISPLAY
GTKSEE="$W/see" LD_PRELOAD="$W/gtksee.so" "$program" > "$W/out" 2>&1 &
words=$!
id=$(timeout 10 xdotool search --sync --onlyvisible --name '^words$' | head -1)
[ -n "$id" ] || { echo "no window"; cat "$W/out"; exit 98; }
xdotool windowfocus --sync "$id"

# says WHAT: does the label say WHAT?
says() {
    rm -f "$W/see"
    kill -USR1 $words
    k=0
    until [ -f "$W/see" ]; do
        k=$((k + 1))
        [ $k -lt 40 ] || return 1
        sleep 0.05
    done
    grep -q "^words $1\$" "$W/see"
}
label() { # WHAT IT SHOULD SAY
    await says "$1"
    sed -n 's/^words \([0-9].*\)/label: \1/p' "$W/see"
}
xdotool type --delay 5 'one two  three'
label "3 words"
read -r _ _ x y w h _ <<END
$(grep '^widget GtkButton ' "$W/see")
END
xdotool mousemove $((x + w / 2)) $((y + h / 2)) click 1
label "0 words"
# the click took the keys to the button; Shift+Tab goes back to the text
xdotool key shift+Tab
xdotool type --delay 5 'four'
label "1 words"
xdotool key ctrl+q
await sh -c "! kill -0 $words 2> /dev/null" || { echo "Ctrl+Q did not end it"; exit 97; }
wait $words
status=$?
words=
cat "$W/out"
exit $status

#!/bin/sh
# x11.sh - gtkshow in a real window, on an X display of its own (stage 11).
#
#   sh tests/gtk/x11.sh DIR KIND
#
# DIR holds gtkshow, built already, and gtksee.so (from tests/tools/
# gtksee.c).  Starts Xvfb on a display no one else uses (Xvfb picks a free
# one) and gtkshow on it, types and clicks with xdotool, and reads what the
# window shows through gtksee.  Nothing runs on the screen in use: every
# program here gets DISPLAY of the new display, no Wayland display, no
# session bus, and a home folder of its own, so no settings are read or
# changed.  Prints "pass WHAT", or "FAIL WHAT" and the details.
[ -n "$1" ] && [ -n "$2" ] || { echo "usage: sh tests/gtk/x11.sh DIR KIND" >&2; exit 2; }
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
DIR=$(cd "$1" && pwd)
KIND=$2
W="$DIR/x11"
rm -rf "$W"
mkdir -p "$W/home" "$W/run"
chmod 700 "$W/run"

pass() { echo "pass gtkshow: $1 ($KIND build)"; }
fail() {
    echo "FAIL gtkshow: $1 ($KIND build)"
    shift
    printf '%s\n' "$@" | sed 's/^/      /'
    [ "$JP10_BROKEN" != 1 ] || exit 0   # a broken copy: that is enough
}

. "$(dirname "$0")/../gone.sh"
Xvfb -noreset -displayfd 3 -screen 0 640x480x24 -nolisten tcp 3> "$W/display" > "$W/xvfb.log" 2>&1 &
xvfb=$!
show=
trap 'kill $xvfb $show 2> /dev/null' EXIT
trap 'exit 1' HUP INT TERM
# until COMMAND works, ten seconds at most
TRIES=200
await() {
    waited=0
    until "$@" > /dev/null 2>&1; do
        waited=$((waited + 1))
        [ $waited -lt $TRIES ] || return 1
        sleep 0.05
    done
}
# (20 seconds, for a broken copy too: a late Xvfb is no fault of the program's)
waited=0
until [ -s "$W/display" ] || [ $waited -ge 400 ] || ! kill -0 $xvfb 2> /dev/null; do waited=$((waited + 1)); sleep 0.05; done
number=$(cat "$W/display")
case "$number" in
    ''|*[!0-9]*)
        fail "Xvfb starts a display of its own" "$(tail -3 "$W/xvfb.log")"
        exit 0 ;;
esac
unset WAYLAND_DISPLAY XDG_SESSION_TYPE GTK_THEME GTK_MODULES
export DISPLAY=":$number" GDK_BACKEND=x11 HOME="$W/home" XDG_CONFIG_HOME="$W/home/.config" \
    XDG_DATA_HOME="$W/home/.local/share" XDG_CACHE_HOME="$W/home/.cache" XDG_RUNTIME_DIR="$W/run" \
    DBUS_SESSION_BUS_ADDRESS=disabled: NO_AT_BRIDGE=1 GSETTINGS_BACKEND=memory GTK_IM_MODULE=gtk-im-context-simple

# xdotool lends a key to a letter the layout has not, and takes it back at once:
# a program that looks the key up a little later, on a busy computer, finds
# nothing on it.  So é has a key of its own, before the program starts.
if ! xmodmap -e 'keycode 97 = eacute' 2> "$W/xmodmap"; then
    fail "a key for é" "$(head -3 "$W/xmodmap")"
    exit 0
fi

GTKSEE="$W/see" LD_PRELOAD="$DIR/gtksee.so" "$DIR/gtkshow" > "$W/out" 2> "$W/err" &
show=$!
if ! await grep -q '^window open' "$W/out"; then
    fail "it opens a window" "$(cat "$W/out")" "$(tail -3 "$W/err")"
    exit 0
fi
id=$(timeout 10 xdotool search --sync --onlyvisible --name '^gtkshow$' | head -1)
xdotool windowfocus --sync "$id"

# see: what the window shows now, in $W/see
see() {
    rm -f "$W/see"
    kill -USR1 $show
    (TRIES=40; await test -f "$W/see")  # its own count: await calls see
}
# shows FILE: does the text box hold FILE's lines (chars, style, line)?
shows() { see && grep '^chars \|^style \|^line ' "$W/see" | cmp -s - "$1"; }
same() {    # WHAT, and the lines on standard input
    cat > "$W/want"
    k=0
    until shows "$W/want" || [ $k -ge $((TRIES / 10)) ]; do k=$((k + 1)); sleep 0.1; done
    if shows "$W/want"; then
        pass "$1"
    else
        fail "$1" "$(grep '^chars \|^style \|^line ' "$W/see" | diff "$W/want" - | head -8)"
    fi
}

see
if grep -q '^window gtkshow$' "$W/see" && grep -q '^widget GtkToolButton .* Bold: \*\*text\*\*$' "$W/see" \
   && grep -q '^widget GtkTextView ' "$W/see"; then
    pass "a window with its title, a toolbar with one button and its tooltip, and a text box"
else
    fail "a window with a toolbar and a text box" "$(head -12 "$W/see")"
fi

# The icon: the pixels in the button that are the dark blue it is drawn in
read -r _ _ x y w h _ <<EOF
$(grep '^widget GtkImage ' "$W/see")
EOF
xwd -silent -id "$id" -out "$W/icon.xwd"
"${ROOT:-.}/tests/tools/xwdpng" "$W/icon.xwd" "$W/icon.png" "$W/icon.ppm"
dark=$(tail -c $((480 * 320 * 3)) "$W/icon.ppm" | od -An -v -w3 -tu1 \
    | awk -v X="${x:-0}" -v Y="${y:-0}" -v W="${w:-0}" -v H="${h:-0}" '
        { px = (NR - 1) % 480; py = int((NR - 1) / 480) }
        $1 == 51 && $2 == 51 && $3 == 64 { if (px >= X && px < X + W && py >= Y && py < Y + H) n++; else out++ }
        END { print n + 0, out + 0 }')
case $dark in
    [0-9]*" 0") if [ "${dark% *}" -ge 40 ] && [ "${dark% *}" -le 200 ]; then
                    pass "the button's icon is drawn with Cairo, ${dark% *} pixels in its colour, all inside it"
                else
                    fail "the button's icon" "$dark pixels, inside and outside"
                fi ;;
    *) fail "the button's icon" "$dark pixels, inside and outside" ;;
esac

xdotool type --delay 5 '# One **t'
xdotool key eacute
xdotool type --delay 5 'st** two'
xdotool key Return
xdotool type --delay 5 'plain **not closed'
xdotool key Return
xdotool type --delay 5 'last word'
same "typed text is styled as it comes, in characters and not in bytes" <<'EOF'
chars 47, select 47 47
style bold 6 14
style large 0 18
line # One **tést** two
line plain **not closed
line last word
EOF

xdotool key shift+ctrl+Left
xdotool key ctrl+b
same "Ctrl+B puts ** around what is selected, once, and it is selected still" <<'EOF'
chars 51, select 45 49
style bold 6 14
style bold 43 51
style large 0 18
line # One **tést** two
line plain **not closed
line last **word**
EOF

read -r _ _ x y w h _ <<EOF
$(grep '^widget GtkToolButton ' "$W/see")
EOF
xdotool key ctrl+Home shift+Down
xdotool mousemove $((x + w / 2)) $((y + h / 2)) click 1
same "a click on the button does the same, and the styles are put right after it" <<'EOF'
chars 55, select 2 21
style bold 0 10
style bold 21 31
style bold 47 55
line **# One **tést** two
line **plain **not closed
line last **word**
EOF

# Doing nothing takes no time: ticks of 10 ms, over two seconds.  (A blinking
# cursor takes less than one; the limit is wide.)
ticks() { sed 's/.*) //' "/proc/$show/stat" | cut -d' ' -f12,13 | tr ' ' '+'; }
sleep 0.5
before=$(($(ticks)))
sleep 2
used=$(($(ticks) - before))
if [ $used -le 10 ]; then
    pass "with nothing to do it takes no more than 5 % of a processor"
else
    fail "with nothing to do it takes no time" "$used ticks of 10 ms in 2 s"
fi

xdotool key ctrl+q
if gone $show; then
    wait $show
    status=$?
    show=
else
    status="still running"
fi
printf 'button\nclose\nctrl b\nctrl q\nend, 0 pieces of the heap in use\nwindow open\n' > "$W/out.want"
if [ "$status" = 0 ] && grep -v '^text ' "$W/out" | LC_ALL=C sort | cmp -s - "$W/out.want" && [ ! -s "$W/err" ]; then
    pass "each callback ran once for each key and click, GTK had no complaint, and JP10's heap is empty"
else
    fail "each callback ran once, and GTK had no complaint" "status $status" \
        "$(grep -v '^text ' "$W/out")" "$(tail -5 "$W/err")"
fi
if [ "$(sed -n 's/^text \([0-9]*\) \1$/right/p' "$W/see.count")" = right ] \
   && [ "$(grep -v '^text ' "$W/see.count" | tr '\n' ';')" = "window 1 1;view 1 1;buffer 1 1;keys 1 1;surface 1 1;" ] \
   && ! grep -q '^text 0 ' "$W/see.count"; then
    pass "what GTK gave is handed back: the window, the text box and its text, the shortcuts, the icon, and $(sed -n 's/^text \([0-9]*\) .*/\1/p' "$W/see.count") texts"
else
    fail "what GTK gave is handed back" "$(cat "$W/see.count")"
fi

# Ended by a time, with no key: GTK's clock calls back too.
timeout 10 "$DIR/gtkshow" 200 > "$W/out" 2> "$W/err"
status=$?
if [ $status = 0 ] && [ "$(tr '\n' ';' < "$W/out")" = "window open;time;close;end, 0 pieces of the heap in use;" ] \
   && [ ! -s "$W/err" ]; then
    pass "a time set runs out once, and closes the window"
else
    fail "a time set runs out once, and closes the window" "status $status" "$(cat "$W/out")" "$(tail -3 "$W/err")"
fi

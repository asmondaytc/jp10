#!/bin/sh
# record-keys.sh - what xterm sends for the keys that are not letters
#
#   sh tests/jpterm/record-keys.sh > tests/jpterm/keys.xterm
#   sh tests/jpterm/record-keys.sh PROGRAM > what PROGRAM sends
#
# On an X display of its own (Xvfb), xdotool presses each key with each of
# Shift, Alt and Ctrl.  xterm runs a program that writes down what it reads.
# PROGRAM is xdemo, which says itself what it would have sent.  A line for
# each: the modifiers and the key, and the bytes.  Needed again only when the
# list of keys changes; the tests compare with the file.
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
PROGRAM=$1
[ -z "$PROGRAM" ] || PROGRAM=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
W=$(mktemp -d) || exit 1
mkdir "$W/home"
Xvfb -noreset -displayfd 3 -screen 0 640x480x24 -nolisten tcp 3> "$W/display" > "$W/xvfb.log" 2>&1 &
xvfb=$!
show=
trap 'kill $xvfb $show 2> /dev/null; rm -rf "$W"' EXIT
trap 'exit 1' HUP INT TERM
k=0
until [ -s "$W/display" ] || [ $k -ge 200 ]; do k=$((k + 1)); sleep 0.05; done
unset WAYLAND_DISPLAY XAUTHORITY XTERM_SHELL
DISPLAY=:$(cat "$W/display") HOME="$W/home"
export DISPLAY HOME
: > "$W/got"
if [ -n "$PROGRAM" ]; then
    "$PROGRAM" > "$W/got" 2>&1 &
else
    # as xterm is, but for Alt, which here is ESC first, and the keys it
    # keeps for itself
    xterm -xrm '*altSendsEscape: true' -xrm '*metaSendsEscape: true' -xrm '*eightBitInput: false' \
        -xrm '*backarrowKey: false' -xrm '*ptyInitialErase: false' -xrm '*omitTranslation: default' \
        -e sh -c "stty raw -echo; exec cat > '$W/got'" > /dev/null 2>&1 &
fi
show=$!
id=$(timeout 10 xdotool search --sync --onlyvisible --name "$([ -n "$PROGRAM" ] && echo xdemo || echo .)" | head -1)
xdotool windowfocus "$id"
sleep 0.5
# NAME=NUMBER where xdotool would hold Alt down as well to reach it by name
keys="Up Down Right Left Home End Prior Next Insert Delete F1=67 F2=68 F3=69 F4=70 F5=71 F6=72 F7=73 F8=74 F9=75
    F10=76 F11=95 F12=96 BackSpace Tab Return Escape space a z 2 3 4 5 6 7 8 slash question minus underscore at
    bracketleft backslash bracketright asciicircum asciitilde grave KP_Enter KP_Home KP_Up KP_Prior KP_Delete KP_Add=86"
list=$(for key in $keys; do
    for with in "" shift+ alt+ ctrl+ shift+alt+ shift+ctrl+ alt+ctrl+ shift+alt+ctrl+; do
        # xterm scrolls, pastes and fills the screen with these, and has no
        # ESC for Alt with the number pad's own keys; Ctrl and Alt with F1 to
        # F12 is for the console
        case $with$key in
            shift*Prior|shift*Next|shift*Insert|*alt*Return|*alt*KP_Enter|*alt*KP_Add*|shift*KP_Add*|alt+ctrl+F*) continue ;;
        esac
        echo "$with$key"
    done
done)
if [ -n "$PROGRAM" ]; then             # all at once: it says itself which bytes are one key's
    xdotool key --delay 0 $(echo "$list" | sed 's/[A-Z_a-z0-9]*=//')
    sleep 0.3
    echo "$list" | sed 's/=.*//' > "$W/names"
    sed -n 's/^key .*: \(..*\)/\1/p' "$W/got" | tr -d ' ' | paste -d ' ' "$W/names" -
    exit
fi
for key in $list; do
    at=$(wc -c < "$W/got")
    xdotool key --delay 0 "$(echo "$key" | sed 's/[A-Z_a-z0-9]*=//')"
    sleep 0.04
    bytes=$(tail -c +$((at + 1)) "$W/got" | od -An -v -tx1 | tr -d ' \n')
    echo "${key%=*} ${bytes:--}"
done

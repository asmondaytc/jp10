#!/bin/sh
# play.sh - a longer game in lightwall's window with real keys, and the same
# game as text (stage 10).
#
#   sh tests/lightwall/play.sh DIR KIND SEED KEYS
#
# DIR holds lightwall and walltext, built already.  Two players, so rounds
# are short, in a window on an X display of its own (Xvfb); xdotool presses
# KEYS random keys, often several at once, and then Escape.  --record keeps
# them: every key in the order it was pressed.  The text game plays that
# list and must print the same bytes, and the referee (wallcheck.c, with
# rules of its own) must agree with every step.  Nothing on the screen in
# use and not a sound.  Prints "pass WHAT", or "FAIL WHAT" and the details.
[ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ] && [ -n "$4" ] || { echo "usage: sh tests/lightwall/play.sh DIR KIND SEED KEYS" >&2; exit 2; }
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
ROOT=$(pwd)
DIR=$(cd "$1" && pwd)
KIND=$2
SEED=$3
KEYS=$4
W="$DIR/play"
rm -rf "$W"
mkdir -p "$W"

fail() {
    echo "FAIL lightwall with real keys: $1 ($KIND build)"
    shift
    printf '%s\n' "$@" | sed 's/^/      /'
    exit 0
}

. "$(dirname "$0")/../gone.sh"
Xvfb -noreset -displayfd 3 -screen 0 1100x800x24 -nolisten tcp 3> "$W/display" > "$W/xvfb.log" 2>&1 &
xvfb=$!
game=
trap 'kill $xvfb $game 2> /dev/null' EXIT
trap 'exit 1' HUP INT TERM
# until COMMAND works, ten seconds at most
await() {
    waited=0
    until "$@" > /dev/null 2>&1; do
        waited=$((waited + 1))
        [ $waited -lt 200 ] || return 1
        sleep 0.05
    done
}
# (20 seconds, for a broken copy too: a late Xvfb is no fault of the program's)
waited=0
until [ -s "$W/display" ] || [ $waited -ge 400 ] || ! kill -0 $xvfb 2> /dev/null; do waited=$((waited + 1)); sleep 0.05; done
number=$(cat "$W/display")
case "$number" in
    ''|*[!0-9]*) fail "Xvfb starts a display of its own" "$(tail -3 "$W/xvfb.log")" ;;
esac
unset WAYLAND_DISPLAY
export DISPLAY=":$number" SDL_VIDEODRIVER=x11 SDL_AUDIODRIVER=dummy

set -- --players 2 --drones 0 --speed 5 --points 99 --seed "$SEED" --moves --grid
"$ROOT/tests/tools/wallcheck" --keys "$SEED" 2 | head -"$KEYS" | sed 's/.* //' > "$W/sent"
"$DIR/lightwall" "$@" --record "$W/kept" > "$W/window" 2> "$W/err" &
game=$!
id=$(timeout 10 xdotool search --sync --onlyvisible --name '^lightwall$' | head -1)
[ -n "$id" ] || fail "it opens a window" "$(tail -3 "$W/err")"
xdotool windowfocus --sync "$id"
# The lists' names for the keys, as X has them; one to four in one go, 2 ms
# apart.  Never one key twice in a go: released and pressed again within
# 2 ms, SDL takes it for a key held down.
sed 's/up/Up/; s/right/Right/; s/down/Down/; s/left/Left/; s/pause/p/' "$W/sent" \
    | awk '{ if (NR > 1) printf "%s", NR * 7 % 11 < 4 || seen[$0] == go ? "\n" : " "
             if (NR == 1 || NR * 7 % 11 < 4 || seen[$0] == go) go++
             printf "%s", $0; seen[$0] = go } END { print "" }' > "$W/bursts"
while read -r burst; do
    xdotool key --delay 2 $burst
    sleep 0.08
done < "$W/bursts"
await sh -c "[ \$(wc -l < '$W/kept') -gt $(wc -l < "$W/sent") ]"
xdotool key Escape
gone $game || fail "Escape ends it"
wait $game
status=$?
game=
echo end >> "$W/sent"
[ $status = 0 ] && [ ! -s "$W/err" ] || fail "it ends well" "status $status" "$(head -3 "$W/err")"
sed '1d; s/.* //' "$W/kept" > "$W/names"
cmp -s "$W/names" "$W/sent" \
    || fail "every key is kept, in order" "$(diff "$W/sent" "$W/names" | head -4)"
"$DIR/walltext" "$@" --keys "$W/kept" > "$W/text" 2>&1
cmp -s "$W/window" "$W/text" \
    || fail "the text game plays the same game" "$(diff "$W/window" "$W/text" | head -4)"
"$DIR/walltext" "$@" --keys "$W/kept" | grep -v '^[.1-4]*$' | "$ROOT/tests/tools/wallcheck" "$W/kept" > "$W/said" \
    || fail "the referee agrees" "$(head -3 "$W/said")"
[ "$(wc -l < "$W/names")" = $((KEYS + 1)) ] || fail "it had $KEYS keys" "$(wc -l < "$W/names") lines"
[ "$(grep -c '^round' "$W/text")" -gt 0 ] || fail "a round was over" "$(tail -2 "$W/text")"
echo "pass lightwall with real keys: $(($(wc -l < "$W/sent") - 1)) keys, $(tail -1 "$W/text" | sed 's/.* frame //') frames, $(grep -c '^round' "$W/text") rounds over; the text game plays the same from the list, line for line, and the referee agrees ($KIND build)"

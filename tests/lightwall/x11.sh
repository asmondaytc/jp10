#!/bin/sh
# x11.sh - lightwall in a real window, on an X display of its own (stage 10).
#
#   sh tests/lightwall/x11.sh DIR KIND
#
# DIR holds lightwall and walltext, built already, and sdlcount.so,
# sdltimes.so and sdlwindow.  As tests/sdl/x11.sh: Xvfb on a free display,
# real keys from xdotool, pictures from xwd, the sound from the file of
# SDL's disk driver; nothing on the screen in use, and not a sound.
# Prints "pass WHAT", or "FAIL WHAT" and the details.
[ -n "$1" ] && [ -n "$2" ] || { echo "usage: sh tests/lightwall/x11.sh DIR KIND" >&2; exit 2; }
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
ROOT=$(pwd)
DIR=$(cd "$1" && pwd)
KIND=$2
W="$DIR/x11"
rm -rf "$W"
mkdir -p "$W"

pass() { echo "pass lightwall's window: $1 ($KIND build)"; }
fail() {
    echo "FAIL lightwall's window: $1 ($KIND build)"
    shift
    printf '%s\n' "$@" | sed 's/^/      /'
    [ "$JP10_BROKEN" != 1 ] || exit 0   # a broken copy: that is enough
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
    ''|*[!0-9]*)
        fail "Xvfb starts a display of its own" "$(tail -3 "$W/xvfb.log")"
        exit 0 ;;
esac
unset WAYLAND_DISPLAY
export DISPLAY=":$number" SDL_VIDEODRIVER=x11 SDL_AUDIODRIVER=disk SDL_DISKAUDIOFILE="$W/sound.raw"

# (with SDLTIMES too: SDL keeps a piece of memory for each variable it is given)
SDLTIMES="$W/window.times" SDLCOUNT="$W/window.count" LD_PRELOAD="$DIR/sdlcount.so" "$DIR/sdlwindow" > "$W/window.out" 2>&1 \
    || fail "the C program it is compared with runs" "$(tail -3 "$W/window.out")"

# open NAME OPTIONS...: the game, with the counters in front; its window
open() {
    name=$1
    shift
    rm -f "$W/sound.raw"
    env SDLCOUNT="$W/$name.count" SDLTIMES="$W/$name.times" LD_PRELOAD="$DIR/sdlcount.so $DIR/sdltimes.so" \
        "$DIR/lightwall" "$@" > "$W/$name.out" 2> "$W/$name.err" &
    game=$!
    if ! id=$(timeout 10 xdotool search --sync --onlyvisible --name '^lightwall$' | head -1) || [ -z "$id" ]; then
        fail "it opens a window" "$(cat "$W/$name.out")" "$(tail -3 "$W/$name.err")"
        exit 0
    fi
    xdotool windowfocus --sync "$id"
}
# ended: Escape ends the game, with status 0
ended() {
    xdotool key Escape
    if gone $game; then
        wait $game
        status=$?
    else
        kill $game
        status="still running"
    fi
    game=
    [ "$status" = 0 ]
}

# The picture of a round that is over, held by a pause: first as frame
# after frame drew it, then drawn again.  Two turns wait for one step.
printf '6 down\n24 right\n45 up\n45 left\n' > "$W/round.keys"
set -- --players 1 --drones 1 --speed 5 --points 2 --seed 3 --moves --grid --keys "$W/round.keys"
over=$("$DIR/walltext" "$@" | sed -n '/^step/h;/^round 1/{g;s/.*frame //p;q;}')
echo "$((over + 5)) pause" >> "$W/round.keys"
"$DIR/walltext" "$@" > "$W/round.want"
open round "$@"
looks() {
    xwd -silent -id "$id" -out "$W/$1.xwd" \
        && "$ROOT/tests/tools/xwdpng" "$W/$1.xwd" "$W/$1.png" "$W/$1.ppm" \
        && "$ROOT/tests/tools/wallsee" picture "$W/$1.ppm" "$W/round.want" > "$W/$1.said"
}
for shot in drawn again; do
    if [ $shot = again ]; then
        xdotool windowunmap --sync "$id"
        xdotool windowmap --sync "$id"
        what="hidden and shown again it is the same"
    else
        what="after a round it is the text game's grid"
    fi
    if await looks $shot; then
        pass "$what: $(cat "$W/$shot.said")"
    else
        fail "$what" "$(cat "$W/$shot.said")"
        break
    fi
done
xdotool windowfocus --sync "$id"
await "$ROOT/tests/tools/wallsee" sound "$W/sound.raw" 3-4 1 1
if ended && sed '$d' "$W/round.want" > "$W/a" && sed '$d' "$W/round.out" | cmp -s - "$W/a" \
   && grep -q '^stopped at frame ' "$W/round.out"; then
    pass "it tells the round as the text game does, two turns in one frame and all, and Escape ends it"
else
    fail "it tells the round as the text game does, and Escape ends it" "status $status" \
        "$(diff "$W/round.want" "$W/round.out" | head -4)" "$(tail -3 "$W/round.err")"
fi
if "$ROOT/tests/tools/wallsee" sound "$W/sound.raw" 3-4 1 1 > "$W/heard"; then
    pass "$(cat "$W/heard")"
else
    fail "the sound that was played" "$(cat "$W/heard")"
fi
if sh "$ROOT/tests/sdl/counts.sh" "$W/round.count" "$W/window.count" > "$W/counts"; then
    pass "$(cat "$W/counts")"
else
    fail "everything opened in SDL is closed" "$(cat "$W/counts")"
fi

# Two players and real keys, kept with --record; the text game plays the
# list again.  A held key counts once.
set -- --two --speed 1 --moves
open keys "$@" --record "$W/kept.keys" --seed 5
for key in Up w Left a p p; do
    xdotool key $key
    sleep 0.1
done
xdotool keydown Down
sleep 0.8
xdotool keyup Down
if ended && [ "$(sed 's/.* //' "$W/kept.keys" | tr '\n' ' ')" = "5 up w left a pause pause down end " ] \
   && "$DIR/walltext" "$@" --seed 5 --keys "$W/kept.keys" | cmp -s - "$W/keys.out"; then
    pass "real keys, a held one once, are kept in a list, and the text game plays the same game from it"
else
    fail "real keys are kept in a list" "status $status" "$(cat "$W/kept.keys")" "$(tail -3 "$W/keys.err")"
fi
# The time: 60 frames a second, and nearly all of it spent waiting.  Wide
# limits, as other things run on the computer.
if awk '{ ok = $4 > 59.4 && $4 < 60.6 && $6 < 8000 && $12 < 35; print; exit !ok }' "$W/keys.times" > "$W/took" \
   && [ -s "$W/took" ]; then
    pass "$(awk '{ printf "%s frames at %s a second; work in a frame %s us, worst %s; %s%% of a core", $2, $4, $6, $10, $12 }' "$W/took")"
else
    fail "60 frames a second, spent waiting" "$(cat "$W/took")"
fi

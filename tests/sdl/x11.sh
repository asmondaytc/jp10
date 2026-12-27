#!/bin/sh
# x11.sh - sdlshow in a real window, on an X display of its own (stage 10).
#
#   sh tests/sdl/x11.sh DIR KIND
#
# DIR holds sdlshow, built already, and sdlcount.so and sdlwindow (from
# tests/tools/sdlcount.c).  Starts Xvfb on a display no one else uses
# (Xvfb picks a free one) and sdlshow on it, sends real keys with xdotool,
# takes a picture with xwd, and reads back what was played from the file
# SDL's disk driver writes.  Nothing runs on the screen in use or makes a
# sound: every program here gets DISPLAY of the new display and no Wayland
# display.  Prints "pass WHAT", or "FAIL WHAT" and the details.
[ -n "$1" ] && [ -n "$2" ] || { echo "usage: sh tests/sdl/x11.sh DIR KIND" >&2; exit 2; }
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
ROOT=$(pwd)
DIR=$(cd "$1" && pwd)
KIND=$2
W="$DIR/x11"
rm -rf "$W"
mkdir -p "$W"

pass() { echo "pass sdlshow: $1 ($KIND build)"; }
fail() {
    echo "FAIL sdlshow: $1 ($KIND build)"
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

SDLCOUNT="$W/window.count" LD_PRELOAD="$DIR/sdlcount.so" "$DIR/sdlwindow" > "$W/window.out" 2>&1 \
    || fail "the C program it is compared with runs" "$(tail -3 "$W/window.out")"
rm -f "$W/sound.raw"

env SDLCOUNT="$W/show.count" LD_PRELOAD="$DIR/sdlcount.so" "$DIR/sdlshow" 1800 > "$W/out" 2> "$W/err" &
show=$!
if ! await grep -q '^window open' "$W/out"; then
    fail "it opens a window" "$(cat "$W/out")" "$(tail -3 "$W/err")"
    exit 0
fi
id=$(xdotool search --sync --onlyvisible --name '^sdlshow$' | head -1)

# lines N: the program has printed N lines, so it has read the key
lines() { [ "$(wc -l < "$W/out")" -ge "$1" ]; }
n=1
press() {
    n=$((n + 1))
    xdotool key "$1"
    await lines $n || { fail "it reads the key $1" "$(cat "$W/out")"; exit 0; }
}
# picture NAME: the window as text, one "r g b" for each pixel
picture() {
    xwd -silent -id "$id" -out "$W/$1.xwd" \
        && "$ROOT/tests/tools/xwdpng" "$W/$1.xwd" "$W/$1.png" "$W/$1.ppm" \
        && tail -c 230400 "$W/$1.ppm" | od -An -v -w3 -tu1 | awk '{ print $1, $2, $3 }' > "$W/$1.txt"
}
# what the picture must be, worked out here: the square at X Y
expected() {
    awk -v X="$1" -v Y="$2" 'BEGIN {
        for (y = 0; y < 240; y++)
            for (x = 0; x < 320; x++) {
                c = "16 20 32"
                if (y >= 224 && x < 16) c = "220 40 40"
                else if (y >= 224 && x < 32) c = "40 200 80"
                else if (y >= 224 && x < 48) c = "60 90 230"
                if (x >= X && x < X + 32 && y >= Y && y < Y + 32) c = "240 180 40"
                print c
            }
    }'
}
# same NAME X Y WHAT: the picture is that one, every pixel (a moment is
# given for the last change to reach the screen)
same() {
    expected "$2" "$3" > "$W/$1.want"
    if await looks "$1"; then
        pass "$4"
    else
        fail "$4" "$(cmp "$W/$1.want" "$W/$1.txt" 2>&1), $(diff "$W/$1.want" "$W/$1.txt" | grep -c '^>') pixels differ"
    fi
}
looks() { picture "$1" && cmp -s "$W/$1.want" "$W/$1.txt"; }

xdotool windowfocus --sync "$id"
same first 144 96 "the first picture, every pixel"

press Right
press Right
press Down
press space
# held down: one press, then the repeats X sends
n=$((n + 1))
xdotool keydown Down
sleep 1
xdotool keyup Down
press Left
same moved 176 160 "keys move the square one step each, a held one too, every pixel"

# hidden and shown again: the window's picture is gone, and drawn again
xdotool windowunmap --sync "$id"
xdotool windowmap --sync "$id"
same again 176 160 "a window hidden and shown again is drawn again, every pixel"

xdotool windowfocus --sync "$id"
xdotool key Escape
if gone $show; then
    wait $show
    status=$?
    show=
else
    status="still running"
fi
printf 'window open\n' > "$W/out.want"
for key in 1073741903 1073741903 1073741905 32 1073741905 1073741904 27; do
    echo "key $key" >> "$W/out.want"
done
repeats=$(sed -n 's/^square at 176 160, 7 keys, \([0-9]*\) repeats$/\1/p' "$W/out")
if [ "$status" = 0 ] && sed '$d' "$W/out" | cmp -s - "$W/out.want" && [ "${repeats:-0}" -gt 3 ]; then
    pass "real keys from the X server arrive once each and in order, $repeats repeats of a held one told apart, and Escape ends it"
else
    fail "real keys arrive once each and in order" "status $status" "$(cat "$W/out")" "$(tail -3 "$W/err")"
fi

# The tone at the start and at the space bar: 88 half waves of 50 samples
# each, 6000 and -6000 in turn, on every channel the disk driver writes.
sh "$ROOT/tests/sdl/tones.sh" "$W/sound.raw" 2 > "$W/tones" \
    && pass "$(cat "$W/tones")" || fail "the sound that was played" "$(cat "$W/tones")"

# Everything opened is closed, and SDL keeps no more than it does for C.
if sh "$ROOT/tests/sdl/counts.sh" "$W/show.count" "$W/window.count" > "$W/counts"; then
    pass "$(cat "$W/counts")"
else
    fail "everything opened in SDL is closed" "$(cat "$W/counts")"
fi

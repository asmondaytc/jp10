#!/bin/sh
# sizes.sh - what another width of the window costs jpterm
#
#   sh bench/jpterm/sizes.sh FOLDER [JPTERM]
#
# FOLDER is a new one, for the files it makes; they stay there.  JPTERM is the
# program, or apps/jpterm/jpterm, which it builds.  In an Xvfb of its own,
# 80 by 24.  The text is run.sh's 10 MB, and the docs over and over, whose
# lines are long, which fill the 32 MB (scrolled back in a window of 1,000 rows).  Each number is jpterm's processor time
# for 40 sizes, 60 and 100 columns in turn, divided by 40: once at the
# bottom, and once scrolled back.  Under a minute.
export SHELL=/bin/sh LC_ALL=C.UTF-8
unset WAYLAND_DISPLAY XAUTHORITY DISPLAY XENVIRONMENT
W=${1:?a new folder}
mkdir "$W" && W=$(cd "$W" && pwd) || exit 1
cd "$(dirname "$0")/../.." || exit 1
[ -n "$2" ] || ./jp10 build apps/jpterm/jpterm.j10 || exit 1
jpterm=${2:-apps/jpterm/jpterm}
HOME=$W
export HOME
Xvfb -noreset -displayfd 3 -nolisten tcp -screen 0 1400x18000x24 3> "$W/display" 2> "$W/xvfb.log" &
xvfb=$!
trap 'kill $xvfb 2> /dev/null' EXIT
trap 'exit 1' HUP INT TERM
await() {       # until COMMAND works, a minute at most
    k=0
    until "$@" 2> /dev/null; do
        k=$((k + 1))
        [ $k -lt 12000 ] || { echo "sizes.sh: waited for: $*" >&2; exit 1; }
        sleep 0.005
    done
}
await test -s "$W/display"
DISPLAY=:$(cat "$W/display")
export DISPLAY
awk 'BEGIN { for (k = 0; n < 10000000; k++) {
    s = sprintf("%d: the quick brown fox jumps over the lazy dog, %d times\n", k, k * 7919 % 10007)
    n += length(s); printf "%s", s } }' > "$W/text"
: > "$W/long"
while [ $(wc -c < "$W/long") -lt 45000000 ]; do cat docs/*.md PLAN.md >> "$W/long"; done
ticks() { sed 's/.*) //' "/proc/$pid/stat" | awk '{ print ($12 + $13) * 10 }'; }     # ms, in steps of 10
forty() {
    from=$(ticks)
    k=0
    while [ $k -lt 20 ]; do
        k=$((k + 1))
        xdotool windowsize "$id" 540 432 sleep 0.06 windowsize "$id" 900 432 sleep 0.06
    done
    sleep 0.3
    awk -v a="$from" -v b="$(ticks)" 'BEGIN { printf "%.1f", (b - a) / 40 }'
}
own() { awk '/^Private_/ { n += $2 } END { print n }' "/proc/$pid/smaps_rollup"; }
echo "| Saved lines | A new width, at the bottom (ms) | Scrolled back to the oldest (ms) | Memory before and after (KB) |"
echo "| --- | --- | --- | --- |"
for kind in text long; do
    "$jpterm" sh -c 'cat "$1"; echo > "$2"; read x' sh "$W/$kind" "$W/$kind.done" 2> "$W/err" &
    pid=$!
    await test -s "$W/$kind.done"
    sleep 0.5
    id=$(xdotool search --onlyvisible --class '^jpterm')
    before=$(own)
    bottom=$(forty)
    # half a screen for each Shift+Page Up: with 1,000 rows it is soon at the oldest
    xdotool windowfocus "$id" windowsize "$id" 720 18000 sleep 0.5
    xdotool key --delay 2 --repeat 2000 shift+Prior
    sleep 1
    xdotool windowsize "$id" 720 432 sleep 0.5
    up=$(forty)
    echo "| $([ $kind = text ] && echo "10 MB of text" || echo "32 MB, full, of the docs' long lines") | $bottom | $up | $before, $(own) |"
    kill $pid
    wait $pid 2> /dev/null
done
exit 0

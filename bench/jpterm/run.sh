#!/bin/sh
# run.sh - jpterm beside xterm: speed, processor time, memory, and with nothing to do
#
#   sh bench/jpterm/run.sh FOLDER [ROUNDS]
#
# FOLDER is a new one, for the files it makes; they stay there.  Both run in
# one Xvfb of their own, 80 by 24, in the font 9x18, with sh and no settings
# of yours.  Each number is the middle one of ROUNDS (5), the two taking
# turns; the lines above the screen are as they come, 32 MB for jpterm and
# 1,024 lines for xterm.  About two minutes, of which one is spent watching them do nothing.
# Run it with nothing else going on.
export SHELL=/bin/sh LC_ALL=C.UTF-8
unset WAYLAND_DISPLAY XAUTHORITY DISPLAY XENVIRONMENT
W=${1:?a new folder}
ROUNDS=${2:-5}
mkdir "$W" && W=$(cd "$W" && pwd) || exit 1
cd "$(dirname "$0")/../.." || exit 1
./jp10 build apps/jpterm/jpterm.j10 || exit 1
HOME=$W
export HOME
Xvfb -noreset -displayfd 3 -nolisten tcp -screen 0 1400x900x24 3> "$W/display" 2> "$W/xvfb.log" &
xvfb=$!
trap 'kill $xvfb 2> /dev/null' EXIT
trap 'exit 1' HUP INT TERM
await() {       # until COMMAND works, a minute at most
    k=0
    until "$@" 2> /dev/null; do
        k=$((k + 1))
        [ $k -lt 12000 ] || { echo "run.sh: waited for: $*" >&2; exit 1; }
        sleep 0.005
    done
}
await test -s "$W/display"
DISPLAY=:$(cat "$W/display")
export DISPLAY

awk 'BEGIN { for (k = 0; n < 10000000; k++) {
    s = sprintf("%d: the quick brown fox jumps over the lazy dog, %d times\n", k, k * 7919 % 10007)
    n += length(s); printf "%s", s } }' > "$W/text"
awk 'BEGIN { for (k = 0; n < 10000000; k++) {
    s = sprintf("\033[1;3%dmword\033[0m \033[38;5;%dmof\033[m \033[4;48;5;%dmmany\033[m colours %d\n", k % 8, k % 256, k * 7 % 256, k)
    n += length(s); printf "%s", s } }' > "$W/colour"
awk 'BEGIN { for (k = 0; n < 10000000; k++) {
    s = sprintf("\033[%d;%dH%d\033[K", k * 7 % 24 + 1, k * 13 % 80 + 1, k)
    n += length(s); printf "%s", s } }' > "$W/jumps"

start() {       # TERMINAL COMMAND...
    which=$1
    shift
    case $which in
        jpterm) apps/jpterm/jpterm "$@" 2> "$W/err" & ;;
        xterm) xterm -fn 9x18 -geometry 80x24 -tn xterm-256color -e "$@" 2> "$W/err" & ;;
    esac
    pid=$!
}
stop() { kill "$pid"; wait "$pid" 2> /dev/null; }
ticks() { sed 's/.*) //' "/proc/$1/stat" | awk '{ print ($12 + $13) * 10 }'; }     # ms, in steps of 10
own() { awk '/^Private_/ { n += $2 } END { print n }' "/proc/$1/smaps_rollup"; }
wakes() { awk '/^voluntary/ { print $2 }' "/proc/$1/status"; }
note() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$W/numbers"; }     # WHAT TERMINAL NUMBER
cat "$W/text" "$W/text" "$W/text" "$W/text" "$W/text" > "$W/much"
n=0
while [ $n -lt "$ROUNDS" ]; do
    n=$((n + 1))
    for t in jpterm xterm; do
        done=$W/much.$n.$t
        start $t sh -c 'cat "$1"; echo > "$2"; read x' sh "$W/much" "$done"
        await test -s "$done"
        sleep 0.3
        note "Memory of its own, after 50 MB of text (KB)" $t "$(own $pid)"
        stop
        done=$W/start.$n.$t
        from=$(date +%s%N)
        start $t sh -c 'date +%s%N > "$1.at"; echo > "$1"; read x' sh "$done"
        await test -s "$done"
        note "Until the program runs (ms)" $t $((($(cat "$done.at") - from) / 1000000))
        sleep 0.2
        note "Memory of its own, before anything has scrolled (KB)" $t "$(own $pid)"
        stop
        for kind in text colour jumps; do
            done=$W/$kind.$n.$t
            start $t sh -c 'date +%s%N > "$2.from"; cat "$1"; date +%s%N > "$2.to"; echo > "$2"; read x' sh "$W/$kind" "$done"
            await test -s "$done"
            sleep 0.3
            note "10 MB of $kind (ms)" $t $((($(cat "$done.to") - $(cat "$done.from")) / 1000000))
            note "Its processor time for that (ms), $kind" $t "$(ticks $pid)"
            if [ $kind = text ]; then
                note "Memory of its own, after 10 MB of text (KB)" $t "$(own $pid)"
                note "Memory with what is shared (KB)" $t "$(awk '/^VmRSS/ { print $2 }' "/proc/$pid/status")"
            fi
            stop
        done
    done
done
# a minute of nothing, the two side by side
start jpterm sh -c 'echo > "$1"; read x' sh "$W/idle.jpterm"
one=$pid
start xterm sh -c 'echo > "$1"; read x' sh "$W/idle.xterm"
two=$pid
await test -s "$W/idle.jpterm"
await test -s "$W/idle.xterm"
sleep 1
one_t=$(ticks $one) one_w=$(wakes $one) two_t=$(ticks $two) two_w=$(wakes $two)
sleep 60
note "A minute of nothing: processor time (ms)" jpterm $(($(ticks $one) - one_t))
note "A minute of nothing: processor time (ms)" xterm $(($(ticks $two) - two_t))
note "A minute of nothing: times awake" jpterm $(($(wakes $one) - one_w))
note "A minute of nothing: times awake" xterm $(($(wakes $two) - two_w))
kill $one $two

echo "| What | jpterm | xterm |"
echo "| --- | --- | --- |"
middle() {      # WHAT TERMINAL: the middle one, and the least and the most
    awk -F '\t' -v w="$1" -v t="$2" '$1 == w && $2 == t { print $3 }' "$W/numbers" | sort -n \
        | awk '{ v[NR] = $1 } END { m = v[int((NR + 1) / 2)]; if (NR > 1) print m " (" v[1] " to " v[NR] ")"; else print m }'
}
awk -F '\t' '!seen[$1]++ { print $1 }' "$W/numbers" | while IFS= read -r what; do
    echo "| $what | $(middle "$what" jpterm) | $(middle "$what" xterm) |"
done

#!/bin/sh
# term.sh - jpterm in a window on an X display of its own (stage 12).
#
#   sh tests/jpterm/term.sh DIR KIND PART
#
# DIR holds jpterm, jpterm-heap (the same, and it says how much memory it
# still has at the end) and jpshow, built already, and xside, xfake,
# fontpaint and termscene (tests/tools).  PART is one of
#   paint   the window against the screen model, every pixel
#   talk    keys, answers, titles, sizes; what goes to the server, and when
#   load    too much of everything, and a server that takes nothing
#   ends    how it ends, and what it leaves
#   tear    is a picture ever shown that the program has written only half of?
# Nothing runs on the screen in use, and no shell of yours: the programs are
# sh with these lines, in a home folder made for it.  Prints "pass WHAT", or
# "FAIL WHAT" and the details.
[ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ] || { echo "usage: sh tests/jpterm/term.sh DIR KIND PART" >&2; exit 2; }
WHO=jpterm
T=$(cd "$(dirname "$0")" && pwd)
. "$T/display.sh"
. "$T/window.sh"
export LC_ALL=C

# A program that writes FILE as it is, says so, and then only reads
writes() {      # FILE, in the PALETTE
    rm -f "$W/done"
    term ${PALETTE:+--palette $PALETTE} sh -c 'stty raw -echo; cat "$1"; : > "$2"; exec cat > /dev/null' sh "$1" "$W/done"
    await test -e "$W/done"
}
# A program that writes what comes through a pipe, file 9 here, and keeps
# what is typed in the file keys.  (<> does not wait for a reader: there is
# none when jpterm did not start)
piped() {
    exec 9>&-
    rm -f "$W/pipe" "$W/keys"
    mkfifo "$W/pipe"
    term sh -c 'stty raw -echo; cat "$1" & exec cat > "$2"' sh "$W/pipe" "$W/keys"
    exec 9<> "$W/pipe"
    await test -e "$W/keys"
}
# A full screen, each character in another colour, into the file colours
colours() { awk -v cols=$1 -v rows=$2 'BEGIN { for (y = 1; y <= rows; y++) { printf "\033[%d;1H", y; for (x = 0; x < cols; x++) printf "\033[38;5;%dm%c", (x + y) % 200 + 20, 65 + x % 26 } printf "\033[m" }' > "$W/colours"; }
typed() { od -An -v -tx1 "$W/keys" | tr -d ' \n'; }
got() { [ "$(typed)" = "$1" ]; }
size() { [ "$(tail -1 "$W/sizes")" = "$1" ]; }

server main -screen 0 1400x900x24
export DISPLAY=":$number"

# ----------------------------------------------------------------------
if [ "$PART" = paint ]; then
wrong=
n=0
for f in "$T"/recorded/*.rec "$D"/many.*; do
    writes "$f"
    n=$((n + 1))
    shows "$f" outline 720 432 80 24 || tell "${f##*/}: $(cat "$W/seen" "$W/err")."
    quit || tell "${f##*/}: it ends with $status."
done
if [ -z "$wrong" ]; then
    pass "what bash, less and vi send and $((n - 3)) streams of random sequences: the window shows the model's screen, every pixel"
else
    fail "the window shows the model's screen" "$wrong"
fi
printf '\033[1;31mred \033[2mdim \033[3mslant \033[9mout\033[0;7m turned \033[8mhidden\033[0m\r\n\033[38;5;17;48;5;231m a \033[38;5;244;48;2;1;2;3m b \033[m\344\270\255\033[4m\344\270\255\033[7;9m\344\270\255\033[m\r\n' > "$W/looks"
printf '\033[5;9H\344\270\255\033[5;9H' > "$W/on_wide"
wrong=
for f in looks on_wide; do
    writes "$W/$f"
    shows "$W/$f" outline 720 432 80 24 || tell "$f, without the keys: $(cat "$W/seen")."
    xdotool windowfocus "$id"
    shows "$W/$f" block 720 432 80 24 || tell "$f, with the keys: $(cat "$W/seen")."
    "$D/xside" focus root
    shows "$W/$f" outline 720 432 80 24 || tell "$f, without them again: $(cat "$W/seen")."
    quit
done
if [ -z "$wrong" ]; then
    pass "each style, 256 colours and exact ones, wide characters; the cursor full with the keys and an outline without"
else
    fail "styles, colours, wide characters and the cursor" "$wrong"
fi

# Every one of the 256 colours, in front and behind, and exact ones, in each palette
awk 'BEGIN {
    for (n = 0; n < 256; n++) printf "\033[38;5;%dma\033[39;48;5;%dmb\033[m", n, n
    for (n = 0; n < 256; n += 5) printf "\033[38;2;%d;%d;%dmc\033[48;2;%d;%d;%dmd\033[m", n, 255 - n, n * 7 % 256, n * 3 % 256, n, 255 - n
    printf "\r\n\033[31mred \033[2mdim\033[m \033[91mred\033[m \033[7mturned\033[m plain"
}' > "$W/all_colours"
wrong=
for PALETTE in "" green amber; do
    writes "$W/all_colours"
    shows "$W/all_colours" outline 720 432 80 24 || tell "${PALETTE:-none}: $(cat "$W/seen" "$W/err")."
    xdotool windowfocus "$id"
    shows "$W/all_colours" block 720 432 80 24 || tell "${PALETTE:-none}, with the keys: $(cat "$W/seen")."
    quit || tell "${PALETTE:-none}: it ends with $status."
done
PALETTE=
if [ -z "$wrong" ]; then
    pass "--palette green and amber, and none: all 256 colours and exact ones in shades of it, but for the reds"
else
    fail "--palette" "$wrong"
fi

# Which reds stay red in green and amber (docs/jpterm.md, "Palettes"): each limit with
# a color just inside and one just outside, and the colors that Claude Code draws with
cat > "$W/reds" << 'END'
red   38;2;255;0;0       pure
red   38;2;128;0;0       a red of 128
shade 38;2;127;0;0       a red of 127
red   38;2;200;110;110   the weakest part at 55%
shade 38;2;200;111;111   the weakest part above 55%
red   38;2;240;0;80      20 degrees towards pink
shade 38;2;240;0;81      more than 20 towards pink
red   38;2;240;40;0      10 degrees towards orange
shade 38;2;240;41;0      more than 10 towards orange
red   38;5;211           Claude Code's error, by its number
red   38;2;255;107;128   Claude Code's error, exactly
shade 38;5;174           Claude Code's logo, by its number
shade 38;2;215;119;87    Claude Code's logo, exactly
shade 38;5;209           salmon
red   38;5;88            the darkest red of the 256
END
awk '{ printf "\033[%smx", $2 }' "$W/reds" > "$W/red_colours"
awk '{ print }' "$W/reds" | sed 's/38;5;211 /255;135;175 /; s/38;5;174 /215;135;135 /; s/38;5;209 /255;135;95 /; s/38;5;88 /135;0;0 /; s/38;2;//' > "$W/reds_exact"
wrong=
for PALETTE in green amber; do
    writes "$W/red_colours"
    shows "$W/red_colours" outline 720 432 80 24 || tell "$PALETTE: $(cat "$W/seen" "$W/err")."
    odd=$(awk 'FNR == NR { if ($1 == "text" && $3 == 0) ink[$2 / 9] = $4; next }
        { split($2, part, ";"); itself = sprintf("%02x%02x%02x", part[1], part[2], part[3])
          if ((ink[FNR - 1] == itself) != ($1 == "red")) print "line " FNR ", " $2 " is drawn in " ink[FNR - 1] }' "$W/scene" "$W/reds_exact")
    [ -z "$odd" ] || tell "$PALETTE: $odd."
    quit || tell "$PALETTE: it ends with $status."
done
PALETTE=
if [ -z "$wrong" ]; then
    pass "--palette green and amber: a clear red stays red, up to 20 degrees towards pink and 10 towards orange"
else
    fail "--palette, the reds" "$wrong"
fi

colours 80 24                          # (so that what is left over would be seen)
f="$W/colours"
bytes=$(wc -c < "$f")
writes "$f"
wrong=
shows "$f" outline 720 432 80 24 || tell "at first: $(cat "$W/seen")."
xdotool windowsize --sync "$id" 500 300 2> /dev/null
shows "$f" outline 500 300 80 24 kept "$bytes" 55 16 || tell "smaller: $(cat "$W/seen")."
xdotool windowsize --sync "$id" 1000 517 2> /dev/null
shows "$f" outline 1000 517 80 24 kept "$bytes" 55 16 "$bytes" 111 28 || tell "larger: $(cat "$W/seen")."
xdotool windowsize --sync "$id" 5 5 2> /dev/null
shows "$f" outline 5 5 80 24 kept "$bytes" 55 16 "$bytes" 111 28 "$bytes" 1 1 || tell "5 by 5: $(cat "$W/seen")."
quit || tell "it ends with $status."
if [ -z "$wrong" ]; then
    pass "made smaller, larger, and smaller than one character: the screen for that size, and nothing beside it"
else
    fail "other sizes" "$wrong"
fi
fi

# ----------------------------------------------------------------------
if [ "$PART" = talk ]; then
LINES=9 COLUMNS=9 WINDOWID=9 TERMCAP=x TERM=dumb
export LINES COLUMNS WINDOWID TERMCAP TERM
term sh -c 'stty size > "$1"; tty | sed "s/[0-9]*$//" >> "$1"; exec cat' sh "$W/about"
await grep -q dev "$W/about"
quit
# (sh puts some of it right by itself, so what jpterm started is looked at from outside)
files() { ls "/proc/$child/fd" | tr '\n' ' '; }
files_are() { [ "$(files)" = "$1" ]; }
term sleep 30 3>&- 4>&- 5>&- 6>&- 7>&- 8>&- 9>&-
child=$(pgrep -P $show)
await grep -qx sleep "/proc/$child/comm"
{ tr '\0' '\n' < "/proc/$child/environ" | grep -E '^(TERM|LINES|COLUMNS|WINDOWID|TERMCAP)='
  await files_are "0 1 2 "              # (it reads files of its own at first, and cat makes a pipe)
  files
  grep -E '^Sig(Blk|Ign)' "/proc/$child/status" | tr -d '\t'
  [ "$(ps -o sid= -p "$child" | tr -d ' ')" = "$child" ] && echo leader; } >> "$W/about"
unset LINES COLUMNS WINDOWID TERMCAP
quit
want="24 80
/dev/pts/
TERM=xterm-256color
0 1 2 SigBlk:0000000000000000
SigIgn:0000000000000000
leader"
if [ "$status" = 0 ] && [ "$(cat "$W/about")" = "$want" ]; then
    pass "the program has a terminal of 24 rows and 80 columns of its own, TERM=xterm-256color, no files but its three, and no signal ignored or held back"
else
    fail "what the program finds" "status $status" "$(cat "$W/about")" "$(cat "$W/err")"
fi

piped
xdotool windowfocus "$id"
xdotool type 'ab '
xdotool key Return Up Delete ctrl+c alt+x        # (it presses Alt for F5 by itself)
await got 6162200d1b5b411b5b337e031b78
first=$(typed)
printf '\033[?1h' >&9
sleep 0.3
xdotool key Up
await got 6162200d1b5b411b5b337e031b781b4f41
printf '\033[3;7H\033[6n\033[c' >&9
if await got 6162200d1b5b411b5b337e031b781b4f411b5b333b37521b5b3f313b3263; then
    pass "keys reach the program, arrows as it asked for them, and so do the answers to its questions"
else
    fail "keys and answers reach the program" "first $first" "then $(typed)" "$(cat "$W/err")"
fi
printf '\033]2;another \342\202\254 title\007' >&9
title() { "$D/xside" title "$id" | grep -q '^_NET_WM_NAME UTF8_STRING 8  616e6f7468657220e282ac207469746c65$'; }
if await title; then pass "a program sets the window's title"; else fail "a program sets the window's title" "$("$D/xside" title "$id")"; fi
quit

term sh -c 'trap "stty size >> \"$1\"" WINCH; stty size > "$1"; while :; do sleep 0.05; done' sh "$W/sizes"
await size "24 80"
xdotool windowsize --sync "$id" 500 300 2> /dev/null
await size "16 55"
xdotool windowsize --sync "$id" 1000 517 2> /dev/null
if await size "28 111"; then
    pass "the program is told of each size: stty says 16 by 55, then 28 by 111"
else
    fail "the program is told of each size" "$(cat "$W/sizes")"
fi
quit

# In front of the real server, one that writes down what it is asked for
fake log "$W/log" "$number"
real=$DISPLAY
DISPLAY=":$fake"
rm -f "$W/pipe" "$W/keys"
mkfifo "$W/pipe"
env --default-signal=HUP,TERM "$D/jpterm" sh -c 'stty raw -echo; cat "$1" & exec cat > "$2"' sh "$W/pipe" "$W/keys" 2> "$W/err" &
show=$!
exec 9<> "$W/pipe"
DISPLAY=$real
await window
lines() { wc -l < "$W/log"; }
QUIET_TURNS=100     # (well below the 5 minutes of "never-quiet" in tests/sabotage.sh)
quiet() {       # until nothing more goes out for a while
    was=-1
    turns=0
    while [ "$was" != "$(lines)" ]; do
        turns=$((turns + 1))
        if [ $turns -gt $QUIET_TURNS ]; then
            fail "it stops drawing when nothing comes" "it still draws after $QUIET_TURNS looks, 0.3 seconds apart"
            exit 0
        fi
        was=$(lines)
        sleep 0.3
    done
}
# the rows drawn since line N of the log, and their bytes
rows() { tail -n +$(($1 + 1)) "$W/log" | awk '$1 == 70 || $1 == 72 { for (y = int($3 / 18); y * 18 < $3 + $5; y++) r[y] = 1; n += $6 }
    END { for (y = 0; y < 60; y++) if (r[y]) s = s " " y; print substr(s, 2), "(" n + 0 ")" }'; }
quiet
printf '\033[2J\033[Hone\r\ntwo\r\nthree' >&9
quiet
a=$(lines)
printf '4' >&9
quiet
one=$(rows "$a")
a=$(lines)
printf '\033[20;5HX' >&9
quiet
two=$(rows "$a")
a=$(lines)
printf '\033[H\033[Hon' >&9
quiet
three=$(rows "$a")
if [ "${one% *}" = 2 ] && [ "${two% *}" = "2 19" ] && [ "${three% *}" = "0 19" ]; then
    pass "only rows that changed go to the server, and those of the cursor: a letter is one row"
else
    fail "only rows that changed go to the server" "a letter: rows $one; one elsewhere: $two; back at the top: $three"
fi
# With nothing to do: no time, and not once awake
switches() { sed -n 's/^voluntary_ctxt_switches:[^0-9]*//p' "/proc/$show/status"; }
ticks() { sed 's/.*) //' "/proc/$show/stat" | cut -d' ' -f12,13 | tr ' ' '+'; }
before=$(switches)
used=$(($(ticks)))
a=$(lines)
sleep 2
if [ "$before" = "$(switches)" ] && [ $(($(ticks) - used)) = 0 ] && [ "$a" = "$(lines)" ]; then
    pass "with nothing to do it sleeps: in 2 seconds it is not awake once"
else
    fail "with nothing to do it sleeps" "awake $(($(switches) - before)) times, $(($(ticks) - used)) ticks, $(($(lines) - a)) requests"
fi
exec 9>&-
quit

fi

# ----------------------------------------------------------------------
if [ "$PART" = tear ]; then
real=$DISPLAY
# Pictures of 80 by 24, each with one background, another each time (letters, as rows of
# spaces are drawn in another way), and all of SIZE
# bytes: more than the 4,096 that a terminal gives at once.  MARKED says so to jpterm.
flags() {       # FILE [MARKED]
    awk -v marked="$2" 'BEGIN {
        for (n = 0; n < 200; n++) {
            if (marked) printf "\033[?2026h"
            for (y = 1; y <= 24; y++) {
                printf "\033[%02d;01H", y
                for (k = 0; k < 16; k++) printf "\033[48;2;%03d;%03d;060mnnnnn", 20 + n, 220 - n
            }
            if (marked) printf "\033[?2026l"
        }
    }' > "$1"
    size=$(($(wc -c < "$1") / 200))
}
# What jpterm sends while flagdrive plays FILE: "$pictures" of them, "$mixed" with parts of two
plays() {       # FILE GAP REST
    fake raw "$W/raw" "$number"
    DISPLAY=":$fake"
    env --default-signal=HUP,TERM "$D/jpterm" "$D/flagdrive" "$1" "$size" "$2" "$3" 2 2> "$W/err" &
    show=$!
    DISPLAY=$real
    ended 0 || tell "it ends with $status: $(cat "$W/err")."
    "$D/wholepictures" "$W/raw" 24 > "$W/whole" 2>&1
    read -r pictures _ mixed _ < "$W/whole"
    case $pictures$mixed in ''|*[!0-9]*) tell "$(cat "$W/whole")."; pictures=0 mixed=0 ;; esac
}
flags "$W/marked" yes
wrong=
plays "$W/marked" 0 0
[ $pictures -ge 10 ] && [ $mixed = 0 ] || tell "without a pause: $mixed of $pictures pictures mixed."
plays "$W/marked" 20000 20
[ $pictures -ge 10 ] && [ $mixed = 0 ] || tell "with 20 ms in the middle: $mixed of $pictures pictures mixed."
if [ -z "$wrong" ]; then
    pass "a program that marks its pictures (?2026): none is shown half done, however fast or slow it writes"
else
    fail "a program that marks its pictures (?2026)" "$wrong"
fi

# Without marks each of these would be shown twice, first the half of it: of what was
# sent, 31 to 38% was mixed so in 20 runs, and 0 to 4.5% now, on a busy computer, where
# the pause can be longer than jpterm waits.
flags "$W/unmarked"
wrong=
plays "$W/unmarked" 600 30
[ $pictures -ge 10 ] && [ $((mixed * 6)) -le $pictures ] || tell "$mixed of $pictures pictures mixed."
if [ -z "$wrong" ]; then
    pass "a program that does not, and stops for 0.6 ms in each: they wait for the rest of it"
else
    fail "a program that stops for 0.6 ms in each picture" "$wrong"
fi

# One that begins pictures and ends none is shown all the same
printf 'Late' > "$W/late"
term sh -c 'while :; do printf "\033[?2026h\033[HLate"; sleep 0.02; done'
if shows "$W/late" outline 720 432 80 24; then
    pass "a picture that is begun again and again and never ended does not stop the window"
else
    fail "a picture that is never ended" "$(cat "$W/seen" "$W/err")"
fi
over

# Programs ask first whether it can do that
rm -f "$W/told"
term sh -c 'stty raw -echo; printf "\033[?2026\$p\033[?2026h\033[?2026\$p\033[?2026l\033[?7777\$p"; timeout --foreground 5 dd bs=1 count=22 > "$1.part" 2> /dev/null; mv "$1.part" "$1"; sleep 30' sh "$W/told"
await test -e "$W/told"
printf '\033[?2026;2$y\033[?2026;1$y' > "$W/want"
if cmp -s "$W/want" "$W/told"; then
    pass "asked for it (CSI ? 2026 \$ p) it says that it can, and whether a picture is begun"
else
    fail "asked for the mode 2026" "$(od -An -c "$W/told" 2>&1 | head -3)"
fi
over

fi

# ----------------------------------------------------------------------
if [ "$PART" = load ]; then
real=$DISPLAY
# One that never pauses is shown all the same.  On a busy computer it does pause, when it
# is not its turn, so this is jpterm-clock: its time goes on by 1 ms with each piece it
# reads, and never while nothing comes.  A picture is due after about 20 to 36 pieces, and a
# piece is 4,096 bytes at most.
awk 'BEGIN { for (n = 0; n < 10000; n++) print "again and again" }' > "$W/again"
fake log "$W/never.log" "$number"
DISPLAY=":$fake"
rm -f "$W/written"
env --default-signal=HUP,TERM "$D/jpterm-clock" sh -c 'trap "exit 9" INT; n=0; while [ $n -lt 20 ]; do cat "$1"; n=$((n + 1)); done; : > "$2"; while :; do echo again and again; done' sh "$W/again" "$W/written" 2> "$W/err" &
show=$!
DISPLAY=$real
await test -e "$W/written"
pictures=$(awk '$1 == 72 && $3 == 0' "$W/never.log" | wc -l)
await window
xdotool windowfocus "$id"
xdotool key ctrl+c
ended 9
pieces=$(($(wc -c < "$W/again") * 20 / 4096))
if [ "$status" = 9 ] && [ -e "$W/written" ] && [ $pictures -ge 10 ]; then
    pass "a program that never pauses is shown while it writes"
else
    fail "a program that never pauses is shown while it writes" "$pictures pictures, wanted 10 or more, of $pieces pieces or more; status $status" "$(cat "$W/err")"
fi

# One that writes without end: 60 pictures a second at most, and keys go through
fake log "$W/log" "$number"
DISPLAY=":$fake"
env --default-signal=HUP,TERM "$D/jpterm" sh -c 'trap "exit 9" INT; while :; do echo again and again; done' 2> "$W/err" &
show=$!
DISPLAY=$real
await window
sleep 0.5
top() { awk '$1 == 72 && $3 == 0' "$W/log" | wc -l; }
from=$(date +%s%N)
a=$(top)
sleep 1.5
b=$(top)
ms=$((($(date +%s%N) - from) / 1000000))
xdotool windowfocus "$id"
xdotool key ctrl+c
ended 9
pictures=$((b - a))
if [ "$status" = 9 ] && [ $pictures -ge 3 ] && [ $((pictures * 1000)) -le $((63 * (ms + 100))) ]; then
    pass "a program that prints for ever: at most 60 pictures a second, and Ctrl+C reaches it"
else
    fail "a program that prints for ever" "$pictures pictures in $ms ms; after Ctrl+C status $status"
fi

# A program that reads nothing: the answers to its questions wait, and it
# goes on; 200,000 bytes of them, more than there is room for
awk 'BEGIN { for (i = 0; i < 33000; i++) printf "\033[6n"; printf "\033[2J\033[HAfter" }' > "$W/questions"
printf 'After' > "$W/after"
rm -f "$W/done"
term sh -c 'stty raw -echo; cat "$1"; : > "$2"; sleep 30' sh "$W/questions" "$W/done"
if await test -e "$W/done" && shows "$W/after" outline 720 432 80 24 && quit; then
    pass "a program that asks 33,000 times and reads nothing holds nothing up"
else
    fail "a program that reads nothing" "status $status" "$(cat "$W/seen" "$W/err")"
fi
over

# The server takes nothing for a while, and then goes on: 10 seconds is no end.
# jpterm waits for it only in a picture that is more than its own buffer (512 KB)
# and the socket's (208 KB) hold: this one is 900 KB, and must be drawn all at once,
# with no part of it before the server stops.  So it is on the screen first, and
# then the other screen comes and goes: that draws every row again.
# The 12 seconds begin when jpterm waits: the program has more to write and cannot,
# and neither of the two is awake once in a second (one that only waits for its
# turn on a busy computer is not asleep)
asleep() {      # PROCESS...: is each asleep, and how often did it wake so far?
    for p; do
        grep -q '^State:[^A-Z]*S' "/proc/$p/status" || return 1
        sed -n 's/^\(non\)*voluntary_ctxt_switches://p' "/proc/$p/status"
    done
}
stuck() {
    until=$(($(date +%s) + 20))
    while [ $(date +%s) -lt $until ]; do
        # (this changes nothing, and does not end by itself when the pipe is full)
        timeout 0.5 cat "$W/nothing" >&9 && continue
        before=$(asleep $show $writer) || continue
        sleep 1
        [ "$before" != "$(asleep $show $writer)" ] || return 0
    done
    return 1
}
sized() { [ "$(stty -F "$(cat "$W/tty")" size)" = "50 155" ]; }
fake freeze "$W/frozen" "$number"
DISPLAY=":$fake"
rm -f "$W/pipe" "$W/keys"
mkfifo "$W/pipe"
env --default-signal=HUP,TERM "$D/jpterm" sh -c 'tty > "$3"; stty raw -echo; cat "$1" & echo $! > "$4"; exec cat > "$2"' \
    sh "$W/pipe" "$W/keys" "$W/tty" "$W/writer" 2> "$W/err" &
show=$!
exec 9<> "$W/pipe"
DISPLAY=$real
await window
await test -s "$W/writer"
writer=$(cat "$W/writer")
xdotool windowsize --sync "$id" 1395 900 2> /dev/null
await sized
colours 155 50
awk 'BEGIN { for (i = 0; i < 30000; i++) printf "\033[m" }' > "$W/nothing"
timeout 10 cat "$W/colours" >&9
why=
shows "$W/colours" outline 1395 900 155 50 || why="it is not right before that"
: > "$W/frozen"
sleep 0.2       # (the server may be in its last look for more: 50 ms)
printf '\033[?1049h\033[?1049l' >&9
# (a broken copy is not given the time, but for the one this is for)
if [ "$JP10_BROKEN" != 1 ]; then
    stuck || why="$why it never waited; a socket holds $(cat /proc/sys/net/core/wmem_default) bytes"
    sleep 12
fi
rm -f "$W/frozen"
if [ -z "$why" ] && shows "$W/colours" outline 1395 900 155 50 && quit; then
    pass "a server that takes nothing for 12 seconds: it waits, and then shows what there is"
else
    fail "a server that takes nothing for 12 seconds" "$why" "status $status" "$(cat "$W/seen" "$W/err")"
fi
over
exec 9>&-
fi

# ----------------------------------------------------------------------
if [ "$PART" = ends ]; then
PROGRAM=jpterm-heap
none="0 pieces of the heap in use"
wrong=
for one in "0 exit 0" "7 exit 7" "255 exit 255" '137 kill -9 $$' '143 kill -TERM $$'; do
    TRIES=40 term sh -c "sleep 0.1; ${one#* }"      # (it may be gone before its window is seen: no fault)
    ended "${one%% *}" && [ "$(cat "$W/err")" = "$none" ] || tell "${one#* }: $status, $(cat "$W/err")."
done
if [ -z "$wrong" ]; then
    pass "it ends with the program's status, or 128 and the signal that ended it, and no memory left"
else
    fail "it ends with the program's status" "$wrong"
fi

# Another program still has the terminal open when the shell ends
term sh -c 'trap "" HUP; sleep 20 & echo $! > "$1"; exit 4' sh "$W/left"
ended 4
left=$(cat "$W/left")
kill "$left" 2> /dev/null && there=yes || there=no
if [ "$status" = 4 ] && [ $there = yes ]; then
    pass "the shell ends while a program it started goes on: the window closes at once"
else
    fail "the shell ends while a program it started goes on" "status $status, the other there: $there"
fi

# The program closes its terminal, and opens it again
printf 'again' > "$W/after"
rm -f "$W/done"
term sh -c 't=$(tty); stty raw -echo; exec < /dev/null > /dev/null 2>&1; sleep 0.5; exec > "$2" < "$2" 2>&1; printf again > "$2"; : > "$1"; sleep 30' sh "$W/done" /dev/tty
if await test -e "$W/done" && shows "$W/after" outline 720 432 80 24 && quit; then
    pass "a program that closes its terminal and opens it again is seen again"
else
    fail "a program that closes its terminal and opens it again" "status $status" "$(cat "$W/seen" "$W/err")"
fi
over

# What ends it from outside, and what the program hears.  hears: HUP
hears() {       # WHAT STATUS COMMAND
    rm -f "$W/heard" "$W/ready"
    term sh -c 'trap "echo HUP > \"$1\"; exit" HUP; : > "$2"; while :; do sleep 0.05; done' sh "$W/heard" "$W/ready"
    await test -e "$W/ready"
    child=$(pgrep -P $show)
    eval "$3"
    ended "$2"
    left=$(kill -0 "$child" 2> /dev/null && echo yes)
    kill "$child" 2> /dev/null         # (one that a broken copy told nothing)
    [ "$status" = "$2" ] && [ "$(cat "$W/heard" 2>&1)" = HUP ] && [ -z "$left" ] \
        && [ "$(tail -1 "$W/err")" = "$none" ] || tell "$1: status $status, heard $(cat "$W/heard" 2>&1), $(cat "$W/err")."
}
wrong=
hears "the close button" 0 '"$D/xside" quit "$id"'
hears "TERM" 143 'kill -TERM $show'
hears "HUP" 129 'kill -HUP $show'
if [ -z "$wrong" ]; then
    pass "its close button, SIGTERM and SIGHUP: the program gets HUP, and nothing is left"
else
    fail "its close button, SIGTERM and SIGHUP" "$wrong"
fi
# with nohup a HUP is nothing to it
rm -f "$W/ready"
env --ignore-signal=HUP "$D/jpterm" sh -c ': > "$1"; sleep 1; exit 6' sh "$W/ready" 2> "$W/err" &
show=$!
await test -e "$W/ready"
kill -HUP $show
if ended 6; then pass "started by nohup, it goes on after a HUP"; else fail "started by nohup, it goes on after a HUP" "status $status" "$(cat "$W/err")"; fi

# One that takes no notice of HUP: it is left, and nobody waits for it long
rm -f "$W/ready"
term sh -c 'trap "" HUP; echo $$ > "$1"; exec sleep 20' sh "$W/ready"
await test -s "$W/ready"
from=$(date +%s%N)
"$D/xside" quit "$id"
ended 0
ms=$((($(date +%s%N) - from) / 1000000))
kill "$(cat "$W/ready")" 2> /dev/null && there=yes || there=no
if [ "$status" = 0 ] && [ $there = yes ] && [ $ms -ge 900 ] && [ $ms -lt 8000 ]; then
    pass "a program that takes no notice of HUP is left after a second"
else
    fail "a program that takes no notice of HUP" "status $status after $ms ms, the program there: $there"
fi

wrong=
cannot() {      # STATUS WORDS COMMAND...
    wanted=$1 words=$2
    shift 2
    timeout 10 "$D/jpterm-heap" "$@" > "$W/err" 2>&1
    status=$?
    [ $status = "$wanted" ] && [ "$(head -1 "$W/err")" = "$words" ] || tell "$*: status $status, $(cat "$W/err")."
}
cannot 1 "jpterm: no-such-program: No such file or directory" no-such-program
cannot 1 "jpterm: /none/x: No such file or directory" /none/x
cannot 1 "jpterm: $W: Permission denied" "$W"
cannot 1 "jpterm: : No such file or directory" ""
cannot 2 "usage: jpterm [--back MB] [--palette NAME] [COMMAND [ARGUMENT]...]" -x
for words in "--palette" "--palette blue" "--palette -x" "--back 1 --palette Green"; do
    cannot 2 "jpterm: --palette is plain, green or amber" $words
done
cannot 1 "jpterm: no-such-program: No such file or directory" --palette amber --back 1 no-such-program
cannot 1 "jpterm: no-such-program: No such file or directory" --back 1 --palette plain no-such-program
rm -f "$W/ran"
DISPLAY= cannot 1 "jpterm: DISPLAY is empty, so there is no X server to draw on" sh -c ': > "$1"' sh "$W/ran"
[ ! -e "$W/ran" ] || tell "without a display the program ran."
if [ -z "$wrong" ]; then
    pass "a program that is not there or may not be run, and no display: a line that says so, and nothing was started"
else
    fail "a program that cannot be run, and no display" "$wrong"
fi

# $SHELL, and /bin/sh when there is none.  sh takes its first lines from ENV
echo 'echo "$0" > "$ENV.said"; exit 5' > "$W/env"
ln -sf /bin/sh "$W/myshell"
wrong=
SHELL="$W/myshell" ENV="$W/env" "$D/jpterm" 2> "$W/err" & show=$!
ended 5 && [ "$(cat "$W/env.said")" = "$W/myshell" ] || tell "SHELL: $status $(cat "$W/env.said" "$W/err")."
SHELL= ENV="$W/env" "$D/jpterm" 2> "$W/err" & show=$!
ended 5 && [ "$(cat "$W/env.said")" = /bin/sh ] || tell "none: $status $(cat "$W/env.said" "$W/err")."
ENV="$W/env" "$D/jpterm" 2> "$W/err" <&- >&- 2>&- & show=$!
ended 5 || tell "started with no files open: $status."
if [ -z "$wrong" ]; then pass "it runs \$SHELL, or /bin/sh when that says nothing, also when started with no files open"; else fail "it runs \$SHELL" "$wrong"; fi

# The server is killed
server doomed "$(own_number)" -screen 0 900x600x24
DISPLAY=":$number"
rm -f "$W/heard" "$W/ready"
term sh -c 'trap "echo HUP > \"$1\"; exit" HUP; : > "$2"; while :; do echo more; done' sh "$W/heard" "$W/ready"
await test -e "$W/ready"
child=$(pgrep -P $show)
kill -9 $xvfb
ended 1
sleep 0.2
rm -f "/tmp/.X$number-lock" "/tmp/.X11-unix/X$number"      # which it could not remove
if [ "$status" = 1 ] && [ "$(cat "$W/heard" 2>&1)" = HUP ] && ! kill -0 "$child" 2> /dev/null \
   && [ "$(cat "$W/err")" = "jpterm: the X server has gone
$none" ]; then
    pass "the X server is killed while a program prints: a line that says so, HUP for the program, and nothing left"
else
    fail "the X server is killed" "status $status, heard $(cat "$W/heard" 2>&1)" "$(cat "$W/err")"
    kill "$child" 2> /dev/null
fi
fi

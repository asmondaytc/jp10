#!/bin/sh
# real.sh - real programs in jpterm, typed at with a keyboard (stage 12).
#
#   sh tests/jpterm/real.sh DIR KIND PART
#
# DIR and KIND as for term.sh, whose tools it uses; ptyrun is there too, and
# menu, keys and fail in DIR/programs.  PART is one of
#   bash, less, vi, menu, keys    tests/jpterm/sessions/PART.keys: the keys go
#         to the program twice, from tests/tools/ptyrun, which has a terminal
#         and no window, and as key presses in jpterm's window.  At each look
#         the window has to show what the model makes of all the program sent
#         ptyrun up to there, every pixel; and at the end the same status.
#   big   10 MB at once, and how much memory it takes
#   shut  the window closed while programs run
#
# A step in a file of keys:
#   run COMMAND       the program, in a home folder made for it
#   type TEXT         characters, one key each
#   key NAME BYTES    a key as xdotool names it, and what a terminal sends
#   wheel up|down N   so many notches of the wheel over the window; without one, the
#                     arrows it is to send: five for each, as the program asked for them
#   wait MS
#   comes BYTES       without a window, wait until the program has sent these, after
#                     the last ones waited for: for what may take it a while.  After
#                     20 seconds without them the test fails
#   look TEXT         compare, when nothing more comes; TEXT is on the screen
#   size COLS ROWS    compare, and then another size of the window, in characters
#
# Nobody's own files are read or written: a program gets the variables below
# and no others, reads no startup file, keeps no history, and has no network
# where unshare may take it away.
[ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ] || { echo "usage: sh tests/jpterm/real.sh DIR KIND PART" >&2; exit 2; }
WHO=jpterm
T=$(cd "$(dirname "$0")" && pwd)
. "$T/display.sh"
. "$T/window.sh"
export LC_ALL=C.UTF-8
alone=
unshare -c -n true 2> /dev/null && alone="unshare -c -n"
homes=0
new_home() {    # the same things in each; a program begins there
    homes=$((homes + 1))
    H=$W/home/$homes
    mkdir -p "$H/things"
    : > "$H/things/apricot"
    echo 'an apple' > "$H/things/apple"
    : > "$H/things/a long name"
    ln -s apple "$H/things/link"
    cp "$D"/programs/* "$H/"
    awk 'BEGIN {
        print "/* sample.c: a little of everything */\n#include <stdio.h>\n\nint main(void)\n{"
        for (k = 1; k <= 60; k++) printf "\tprintf(\"line %d\\n\");\n", k
        print "    /* a line longer than the window is wide, so that it goes on in the next row of it, and a little more */"
        print "    /* \305\276lu\305\245ou\304\215k\303\275 k\305\257\305\210, na\303\257ve, 10 \342\202\254, \342\224\214\342\224\200\342\224\220 */"
        print "    return 0;\n}" }' > "$H/sample.c"
}
# PS1: root's own prompt has a # and other versions of bash another number
bare() {        # COMMAND...: with these variables and no others; in ( ), whose place it takes
    exec env -i HOME="$H" SHELL=/bin/sh PATH=/usr/bin:/bin LANG=C.UTF-8 LESSHISTFILE=- TERM=xterm-256color PS1='bash-5.3$ ' \
        ${DISPLAY:+DISPLAY="$DISPLAY"} "$@"
}
words() {       # what the dumped screen says, a line for each row (? for what is not ASCII)
    awk 'BEGIN { for (k = 32; k < 127; k++) ch[sprintf("%x", k)] = sprintf("%c", k) }
        $1 == "row" {
            s = ""
            for (i = 3; i <= NF; i++) {
                split($i, a, /[*\/]/)
                for (n = a[1]; n > 0; n--) s = s ((a[2] in ch) ? ch[a[2]] : "?")
            }
            print s
        }' "$W/dump"
}
said_so() { words | grep -v '^ *$' | head -30; }

server main -screen 0 1400x900x24
export DISPLAY=":$number"

session() {     # NAME
    keys=$T/sessions/$1.keys
    program=$(sed -n 's/^run //p' "$keys")
    # with no window
    awk '$1 == "type" { print "send " substr($0, 6) }
         $1 == "key"  { print "send " $3 }
         $1 == "wheel" { s = ""; for (k = 0; k < 5 * $3; k++) s = s ($2 == "up" ? "\\eOA" : "\\eOB"); print "send " s }
         $1 == "wait" { print }
         $1 == "comes" { print "expect " substr($0, 7) }
         $1 == "look" { print "quiet 200" }
         $1 == "size" { print "quiet 200"; print "resize " $3 " " $2 }' "$keys" > "$W/steps"
    new_home
    # (a job in the background of sh has INT ignored, and so would all it runs)
    (cd "$H" && DISPLAY= bare $alone env --default-signal "$D/ptyrun" "$W/sent" "$W/steps" /bin/sh -c "exec $program") > "$W/said" 2>&1
    if [ $? != 0 ]; then
        fail "$1, with no window" "$(cat "$W/said")"
        return
    fi
    sed -n 's/^at //p' "$W/said" > "$W/places"
    want=$(sed -n 's/^status //p' "$W/said")
    # and in one
    new_home
    (cd "$H" && bare $alone env --default-signal=HUP,TERM "$D/jpterm" /bin/sh -c "unset DISPLAY; exec $program") 2> "$W/err" &
    show=$!
    await window
    xdotool windowfocus --sync "$id" 2> /dev/null
    looks=0
    at=
    wide=720
    high=432
    sizes=
    exec 4< "$W/places" 5< "$keys"
    while IFS= read -r line <&5; do
        rest=${line#* }
        case $line in
            type\ *) printf '%s' "$rest" | sed 's/\\\\/\\/g' | xdotool type --delay 4 --file - ;;
            key\ *) xdotool key "${rest%% *}" ;;
            wheel\ *) xdotool mousemove --window "$id" 200 100 click --repeat "${rest#* }" --delay 10 "$([ "${rest% *}" = up ] && echo 4 || echo 5)" ;;
            wait\ *) sleep "$(echo "$rest" | awk '{ print $1 / 1000 }')" ;;
            size\ *|look*)
                read -r at <&4
                looks=$((looks + 1))
                head -c "$at" "$W/sent" > "$W/now"
                if ! shows "$W/now" block $wide $high 80 24 kept $sizes; then
                    fail "$1 in the window shows what it sends" "place $looks, '$line': $(head -3 "$W/seen")" "$(cat "$W/err")" "$(said_so)"
                    over
                    return
                fi ;;
        esac
        case $line in
            look\ *)
                if ! words | grep -qF -- "$rest"; then
                    fail "$1 says '$rest'" "place $looks" "$(said_so)"
                    over
                    return
                fi ;;
            size\ *)
                wide=$((${rest% *} * 9))
                high=$((${rest#* } * 18))
                sizes="$sizes $at $rest"
                xdotool windowsize --sync "$id" $wide $high 2> /dev/null ;;
        esac
    done
    if ended "$want" && [ ! -s "$W/err" ]; then
        pass "$1, with $(grep -c '^key\|^type' "$keys") lines of keys: at $looks places the window shows what it sends, every pixel, and it ends with status $want"
    else
        fail "$1 ends in the window as it does without" "status $status, and $want without" "$(cat "$W/err")"
        over
    fi
}

# ----------------------------------------------------------------------
if [ "$PART" = big ]; then
awk 'BEGIN { for (k = 0; n < 10000000; k++) {
    s = sprintf("%d: the quick brown fox jumps over the lazy dog, %d times\n", k, k * 7919 % 10007)
    n += length(s); printf "%s", s } }' > "$W/ten"
awk '{ printf "%s\r\n", $0 }' "$W/ten" > "$W/ten.sent"         # (as the terminal passes it on)
for back in 0 32; do                   # without the lines above the screen, and with all of them
[ $back = 0 ] && most=10240 || most=14336
rm -f "$W/ten.done"
term --back $back sh -c 'date +%s%N > "$2.from"; cat "$1"; date +%s%N > "$2.to"; echo > "$2"; read x' sh "$W/ten" "$W/ten.done"
TRIES=1200 await test -s "$W/ten.done"
ms=$((($(cat "$W/ten.done.to") - $(cat "$W/ten.done.from")) / 1000000))
shows "$W/ten.sent" outline 720 432 80 24 && seen=yes || seen=no
kb=$(sed -n 's/^VmHWM:[^0-9]*\([0-9]*\).*/\1/p' "/proc/$show/status")
xdotool windowfocus --sync "$id" 2> /dev/null
xdotool key Return
ended 0
if [ $seen = yes ] && [ "$status" = 0 ] && [ $ms -lt 10000 ] && [ "$kb" -lt $most ]; then
    pass "10 MB at once with --back $back: in less than 10 seconds and $((most / 1024)) MB of memory, and the end of it is there"
else
    fail "10 MB at once with --back $back" "$ms ms, $kb KB, seen $seen, status $status" "$(cat "$W/seen" "$W/err")"
    over
fi
done

# ----------------------------------------------------------------------
elif [ "$PART" = shut ]; then
wrong=
none_left() { [ -z "$(ps -o pid= -s "$sid")" ]; }
two() { [ "$(ps -o pid= -s "$sid" | wc -l)" -ge 2 ]; }
for one in 'yes' 'sleep 100 | cat' './menu' 'cat' '/usr/bin/vi -u NONE -i NONE -n sample.c' '/usr/bin/less sample.c'; do
    case $one in /*) [ -x "${one%% *}" ] || continue ;; esac
    new_home
    (cd "$H" && bare env --default-signal=HUP,TERM "$D/jpterm" /bin/bash --norc --noprofile) 2> "$W/err" &
    show=$!
    await window
    xdotool windowfocus --sync "$id" 2> /dev/null
    sid=$(pgrep -P "$show")
    xdotool type --delay 4 -- " $one"
    xdotool key Return
    await two || tell "$one: it did not start."
    sleep 0.2
    quit || tell "$one: status $status."
    await none_left || tell "$one: left $(ps -o args= -s "$sid" | tr '\n' ';')."
    [ ! -s "$W/err" ] || tell "$one: $(cat "$W/err")."
done
if [ -z "$wrong" ]; then
    pass "the window closed while yes, a pipe, menu, cat, vi or less runs in bash: it ends with 0, and none of them is left"
else
    fail "the window closed while a program runs" "$wrong"
fi

# ----------------------------------------------------------------------
else
    session "$PART"
fi

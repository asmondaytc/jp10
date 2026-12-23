#!/bin/sh
# clip.sh - copy and paste in jpterm, between it and others (stage 12, part 7).
#
#   sh tests/jpterm/clip.sh DIR KIND PART
#
# DIR holds jpterm, jpterm-heap and jptext, built already, and xside, clipside
# and selagree (tests/tools).  PART is one of
#   rows    from places on the screen to text, without a window: against the
#           model in selagree, and against tmux where lines are wrapped
#   same    the same drags and clicks in xterm and in jpterm
#   paste   xclip, xsel, xterm, another jpterm and itself, both selections;
#           what of a text a program gets; brackets; bash
#   owners  those that have a text and end, say nothing, or have no text
#   rules   what jpterm gives to others, also to those that end or are wrong
#   big     1 MB from and to each of them
# As with term.sh, nothing runs on the screen in use, and no shell of yours.
WHO="jpterm's clipboard"
T=$(cd "$(dirname "$0")" && pwd)
. "$T/display.sh"
. "$T/window.sh"
export LC_ALL=C.UTF-8
others= tm_place=
trap 'kill $others $servers 2> /dev/null; [ -z "$show" ] || kill -9 $show 2> /dev/null; rm -rf "$W/home" $tm_place' EXIT

# A program that writes FILE as it is, and keeps what it is sent in $W/keys
shown() {       # FILE [WHAT IT WRITES THEN, for printf]
    rm -f "$W/keys"
    term sh -c 'stty raw -echo; cat "$1"; printf "$3"; exec cat > "$2"' sh "$1" "$W/keys" "$2"
    await test -e "$W/keys"
    sleep 0.1
    xdotool windowfocus "$id"
}
mouse() { xdotool mousemove $(($1 * CW + ${3:-2})) $(($2 * CH + 5)); }
drag() {        # X Y X Y, in cells
    mouse $1 $2
    xdotool mousedown 1
    mouse $3 $4
    xdotool mouseup 1
}
clicks() {      # HOW MANY X Y
    sleep 0.3                          # not one more of the last ones
    mouse $2 $3
    xdotool click --repeat $1 --delay 40 1
}
has() { [ "$("$D/clipside" ask $1 UTF8_STRING "$W/has")" != refused ] && cmp -s "$W/has" "$W/want"; }   # SELECTION: does it have what is in $W/want?
sent() { cmp -s "$W/keys" "$W/want"; }
CW=9 CH=18
# COLS by ROWS characters, all but a few of three bytes: in $W/want, and as a
# program writes them in $W/large
wide_text() {
    awk -v cols=$1 -v rows=$2 'BEGIN { split("\342\202\254 \342\224\200 \342\225\254 \342\226\222 \342\206\222 \342\211\210 \342\210\236", c, " ")
        for (y = 0; y < rows; y++) { line = ""; for (x = 0; x < cols; x++) line = line ((x * 7 + y) % 1009 ? c[(x + y * 3) % 7 + 1] : "a"); printf "%s%s", (y ? "\n" : ""), line } }' > "$W/want"
    sed 's/$/\r/' "$W/want" | head -c -1 > "$W/large"
}
fills() {       # COLS ROWS: jpterm with a window of that size, showing $W/large
    rm -f "$W/there"
    term sh -c 'stty raw -echo; until [ "$(stty size)" = "$3" ]; do sleep 0.05; done; cat "$1"; : > "$2"; exec cat > /dev/null' sh "$W/large" "$W/there" "$2 $1"
    xdotool windowsize "$id" $(($1 * 9)) $(($2 * 18))
    await test -e "$W/there"
    sleep 0.3
}

# ----------------------------------------------------------------------
if [ "$PART" = rows ]; then
seeds="1 2 3 4"
[ "$JP10_BROKEN" = 1 ] && seeds=1
n=0
for seed in $seeds; do "$D/selagree" check "$D/jptext" $seed 150 > "$W/model.$seed" || n=1; done
if [ $n = 0 ] && [ "$(cat "$W"/model.* | wc -l)" = "$(echo $seeds | wc -w)" ]; then
    pass "$(awk '{ n += $1 } END { print n }' "$W"/model.*) parts of random screens, by characters, words and lines: the text the model has"
else
    fail "parts of random screens: the text the model has" "$(cat "$W"/model.* | head -12)"
fi
# Words: jpterm's own rule, case by case
wrong=
k=0
while IFS='|' read -r line from to want; do
    case $line in '#'*) continue ;; esac
    k=$((k + 1))
    got=$(printf '%b' "$(printf '%s' "$line" | sed 's/\\/\\0/g')" | "$D/jptext" 40 8 "$from" 0 "$to" 0 2; echo .)
    [ "$got" = "$(printf '%b.' "$(printf '%s' "$want" | sed 's/\\/\\0/g')")" ] || wrong="$wrong|$line at $from to $to: \"${got%.}\", and not \"$want\""
done < "$T/words.cases"
if [ -z "$wrong" ] && [ $k = "$(grep -vc '^#' "$T/words.cases")" ] && [ $k -ge 108 ]; then
    pass "a double click takes a word or a whole web address, without what ends the sentence: $k cases"
else
    fail "a double click takes a word or a whole web address" "$(printf '%s' "${wrong#|}" | tr '|' '\n' | head -20)"
fi
if command -v tmux > /dev/null; then
    # (its socket is in TMPDIR, or in /tmp where that name is too long for one)
    tm=${TMPDIR:-/tmp}
    [ ${#tm} -le 65 ] || tm=/tmp
    tm_place=$(mktemp -d "$tm/jpclip-XXXXXX") || exit 1
    export TMUX_TMPDIR="$tm_place"
    tm="tmux -L clip -f /dev/null"
    wrong=
    for seed in 1 2 3 4 5 6; do
        cols=$((10 + seed * 7))
        "$D/selagree" bytes $seed $cols > "$W/bytes.$seed"
        $tm new-session -d -x $cols -y 20 -s s$seed "stty raw -echo; cat '$W/bytes.$seed'; : > '$W/there.$seed'; exec sleep 60"
    done
    for seed in 1 2 3 4 5 6; do
        await test -e "$W/there.$seed"
        "$D/jptext" $((10 + seed * 7)) 20 0 0 0 0 0 < "$W/bytes.$seed" | sed 's/ *$//' > "$W/ours"
        k=0
        while :; do
            $tm capture-pane -p -J -t s$seed 2> /dev/null | sed 's/ *$//' > "$W/tmux"
            [ -s "$W/ours" ] && cmp -s "$W/ours" "$W/tmux" && break
            k=$((k + 1))
            [ $k -lt 20 ] || { wrong="$wrong $seed: $(diff "$W/tmux" "$W/ours" | head -4)"; break; }
            sleep 0.05
        done
    done
    $tm kill-server
    rm -rf "$tm_place"
    if [ -z "$wrong" ]; then pass "lines that are too long for a row are one line, as tmux joins them"; else fail "lines too long for a row are one line, as in tmux" "$wrong"; fi
fi
exit 0
fi

# ----------------------------------------------------------------------
if [ "$PART" = same ]; then
server main -screen 0 1400x900x24
export DISPLAY=":$number"
{
    printf 'abcdefghij\r\ncaf\303\251 a\303\267b x\302\265y --== a.b \316\261\316\262\316\263 \344\270\255\346\226\207 z\r\n  two  words\r\n\r\n'
    printf 'http://a.b/c_d-e?f=1&g=2\r\n'
    printf 'a line that is longer than the eighty columns of a row, and so goes on in the next one, here\r\n'
    printf '%079d\344\270\255 after a wide one that did not fit\r\n' 5
    printf '%080d\r\nlast\r\nspaces   \r\n' 8
} > "$W/words"
# what is done: drag X Y X Y, clicks N X Y, or a click, and a drag from it
cat > "$W/steps" << 'END'
drag 2 0 5 0
drag 5 0 2 0
drag 7 0 10 0
drag 7 0 11 0
drag 7 0 0 1
drag 0 3 5 3
drag 0 2 2 4
drag 24 1 26 1
drag 25 1 27 1
drag 3 5 8 6
drag 70 7 9 8
drag 78 7 3 8
drag 4 9 2 10
drag 79 1 79 9
drag 60 12 0 0
clicks 2 1 1
clicks 2 3 1
clicks 2 6 1
clicks 2 7 1
clicks 2 10 1
clicks 2 14 1
clicks 2 16 1
clicks 2 21 1
clicks 2 23 1
clicks 2 27 1
clicks 2 8 4
clicks 2 13 4
clicks 2 30 7
clicks 2 2 6
clicks 3 5 0
clicks 3 5 5
clicks 3 5 6
clicks 3 40 7
clicks 3 40 8
clicks 3 40 9
clicks 3 2 10
drag 11 0 3 1
drag 10 0 3 1
drag 40 0 3 4
drag 3 3 2 4
drag 27 1 29 1
drag 10 14 20 18
drag 0 11 20 11
drag 2 11 8 11
END
selected() {    # WHO: does all the steps; what is selected after each, in $W/WHO.N
    k=0
    while read -r what; do
        k=$((k + 1))
        "$D/clipside" own "$W/words" whole > "$W/other.$1" &   # so that what follows is new
        other=$!
        await grep -q ready "$W/other.$1"
        sleep 0.3                      # not one more click of the last ones
        $what
        await grep -q lost "$W/other.$1"
        "$D/clipside" ask PRIMARY UTF8_STRING "$W/$1.$k" > /dev/null
        kill $other
        wait $other 2> /dev/null
    done < "$W/steps"
}
# (each on a display of its own, at the same time)
display=$number
server second -screen 0 1400x900x24
(
    trap - EXIT
    export DISPLAY=":$number"
    # (charClass: xterm's own words, only _ besides letters and digits, as it is
    # without a setting.  Ubuntu's /etc/X11/app-defaults/XTerm sets more, for web
    # addresses, by a patch of Ubuntu's; Debian's has that line as a comment.)
    xterm -xrm '*charClass: 95:48' -b 0 -bw 0 +sb -geometry 80x24+0+0 -fn 6x13 -e sh -c 'stty raw -echo; cat "$1"; : > "$2"; exec sleep 100' sh "$W/words" "$W/there" 2> "$W/xterm.err" &
    xterm=$!
    await test -e "$W/there"
    eval "$(xdotool getwindowgeometry --shell "$(xdotool search --onlyvisible --class xterm | tail -1)" | grep -E '^(WIDTH|HEIGHT)=')"
    CW=$((WIDTH / 80)) CH=$((HEIGHT / 24))
    sleep 0.2
    selected xterm
    kill $xterm
    wait $xterm 2> /dev/null
) &
beside=$!
number=$display
shown "$W/words"
selected jpterm
wait $beside
wrong=
k=0
while read -r what; do
    k=$((k + 1))
    case $what in                      # what is meant to be otherwise: no spaces at the end of
                                       # a line, and a word goes on past a wrap at a wide character
        "drag 0 11 20 11"|"drag 60 12 0 0") sed -i 's/ *$//' "$W/xterm.$k" ;;
        "drag 2 11 8 11") printf 'aces\n' > "$W/xterm.$k" ;;      # and past the text is past the line
        # and what words are made of: words.cases has jpterm's rule
        "clicks 2 14 1"|"clicks 2 16 1") printf '%s' '--==' > "$W/xterm.$k" ;;
        "clicks 2 8 4"|"clicks 2 13 4") printf '%s' 'http://a.b/c_d-e?f=1&g=2' > "$W/xterm.$k" ;;
        "clicks 2 30 7") printf '\344\270\255' >> "$W/xterm.$k" ;;
    esac
    [ -s "$W/jpterm.$k" ] && cmp -s "$W/xterm.$k" "$W/jpterm.$k" \
        || wrong="$wrong|$what: \"$(cat "$W/jpterm.$k" 2> /dev/null)\", and xterm has \"$(cat "$W/xterm.$k" 2> /dev/null)\""
done < "$W/steps"
if [ -z "$wrong" ] && [ $k = 44 ]; then
    pass "$k drags, double and triple clicks select what they do in xterm, but for words, which web addresses are here"
else
    fail "drags, double and triple clicks select what they do in xterm" "$(printf '%s' "${wrong#|}" | tr '|' '\n' | head -20)"
fi
quit

# The highlight: as if the program had written that part in reverse
printf 'one two three\r\nfour \344\270\255 five\r\nsix\r\n' > "$W/plain"
printf 'one \033[7mtwo three\033[K\033[m\r\n\033[7mfour \344\270\255\033[m five\r\nsix\r\n' > "$W/reverse"
printf '\033[1;5H\033[7m%s\033[m\033[1;14H\033[7m%67s\033[m\033[2;1H\033[7mfour \344\270\255\033[m\033[4;1H' 'two three' '' > "$W/over"
shown "$W/plain"
sleep 0.2
"$D/xside" picture "$id" "$W/before.ppm"
drag 4 0 7 1
looks() { "$D/xside" picture "$id" "$W/now.ppm" 2> /dev/null; cmp -s "$W/now.ppm" "$1"; }
sleep 0.2
"$D/xside" picture "$id" "$W/part.ppm"
mouse 30 10
xdotool click 1
await looks "$W/before.ppm" && back=yes || back="no: it stays after a click elsewhere"
"$D/clipside" ask PRIMARY UTF8_STRING "$W/has" > "$W/how"
printf 'two three\nfour \344\270\255' > "$W/want"
cmp -s "$W/has" "$W/want" && kept=yes || kept="no: \"$(cat "$W/has")\""
quit
cat "$W/plain" "$W/over" > "$W/both"
shown "$W/both"
await looks "$W/part.ppm" && right=yes || right="no: not as the same part in reverse"
quit
if [ "$right$back$kept" = yesyesyes ] && ! cmp -s "$W/before.ppm" "$W/part.ppm"; then
    pass "what is selected is shown in reverse, every pixel; a click takes that away, and the text stays to be pasted"
else
    fail "what is selected is shown in reverse until a click" "in reverse: $right" "and back: $back" "the text stays: $kept"
fi

# The program writes: under the highlight it goes, elsewhere it stays
rm -f "$W/pipe"
mkfifo "$W/pipe"
term sh -c 'stty raw -echo; cat "$1"; : > "$3"; exec cat "$2"' sh "$W/plain" "$W/pipe" "$W/there2"
exec 9<> "$W/pipe"
await test -e "$W/there2"
xdotool windowfocus "$id"
sleep 0.1
drag 4 0 9 0
sleep 0.2
"$D/xside" picture "$id" "$W/on.ppm"
printf '\033[20;1Helsewhere\033[4;1H' >&9
sleep 0.2
"$D/xside" picture "$id" "$W/still.ppm"
printf '\033[20;1H\033[K\033[4;1H' >&9
await looks "$W/on.ppm" && stays=yes || stays="no"
printf '\033[1;1Ho\033[4;1H' >&9
await looks "$W/before.ppm" && goes=yes || goes="no"
printf 'two t' > "$W/want"
has PRIMARY && kept=yes || kept="no: \"$(cat "$W/has")\""
"$D/clipside" own "$W/words" whole > "$W/other" &
other=$!
await grep -q ready "$W/other"
kill $other; wait $other 2> /dev/null
drag 4 0 9 0
await has PRIMARY
"$D/clipside" own "$W/words" whole > "$W/other" &
other=$!
await looks "$W/before.ppm" && lost=yes || lost="no"
kill $other; wait $other 2> /dev/null
quit
exec 9>&-
if [ "$stays$goes$kept$lost" = yesyesyesyes ]; then
    pass "the highlight stays when the program writes elsewhere, and goes when it writes there or another program selects"
else
    fail "when the highlight stays and goes" "written elsewhere, it stays: $stays" "written there, it goes: $goes" "the text stays: $kept" "another selects, it goes: $lost"
fi
fi

# ----------------------------------------------------------------------
if [ "$PART" = paste ]; then
server main -screen 0 1400x900x24
export DISPLAY=":$number"
printf 'one two\r\nthree \303\251\342\202\254\344\270\255\r\n' > "$W/words"
printf 'two' > "$W/want"
wrong=
tell() { wrong="$wrong|$*"; }
# jpterm has it: who gets it?
shown "$W/words"
drag 4 0 7 0
await has PRIMARY || tell "clipside does not get PRIMARY"
[ "$(xclip -o -selection primary)" = two ] || tell "xclip does not get PRIMARY"
[ "$(xsel -p -o)" = two ] || tell "xsel does not get PRIMARY"
"$D/clipside" ask CLIPBOARD UTF8_STRING "$W/has" > "$W/how"
[ "$(cat "$W/how")" = refused ] || tell "CLIPBOARD is there before Ctrl+Shift+C"
xdotool key ctrl+shift+c
await has CLIPBOARD || tell "clipside does not get CLIPBOARD"
[ "$(xclip -o -selection clipboard)" = two ] || tell "xclip does not get CLIPBOARD"
[ "$(xsel -b -o)" = two ] || tell "xsel does not get CLIPBOARD"
drag 0 0 3 0
printf 'one' > "$W/want"
await has PRIMARY || tell "not another PRIMARY"
[ "$(xclip -o -selection clipboard)" = two ] || tell "CLIPBOARD does not stay when PRIMARY is another text"
xdotool click 2 key shift+Insert key ctrl+shift+v
printf 'oneonetwo' > "$W/want"
await sent || tell "from itself, with the middle button, Shift+Insert and Ctrl+Shift+V: $(cat "$W/keys")"
first=$show
# to another jpterm, and to xterm
"$D/jpterm" sh -c 'stty raw -echo; exec cat > "$1"' sh "$W/second" 2> "$W/err2" &
second=$!
others="$others $second"
await test -e "$W/second"
two=$(xdotool search --onlyvisible --class '^jpterm' | grep -vx "$id")
xdotool windowmove "$two" 0 450 windowfocus "$two" mousemove 100 600
sleep 0.1
xdotool click 2 key ctrl+shift+v
printf 'onetwo' > "$W/want"
await cmp -s "$W/second" "$W/want" || tell "from one jpterm to another: $(cat "$W/second")"
kill $second
wait $second 2> /dev/null
xterm -b 0 -bw 0 +sb -geometry 80x24+0+450 -fn 6x13 -e sh -c 'stty raw -echo; exec cat > "$1"' sh "$W/third" 2> "$W/xterm.err" &
xterm=$!
others="$others $xterm"
await test -e "$W/third"
sleep 0.2
xdotool mousemove 100 600 click 2
printf 'one' > "$W/want"
await cmp -s "$W/third" "$W/want" || tell "from jpterm to xterm: $(cat "$W/third")"
kill $xterm
wait $xterm 2> /dev/null
quit
if [ -z "$wrong" ]; then
    pass "what is selected in jpterm goes to xclip, xsel, xterm, another jpterm and itself, from PRIMARY and CLIPBOARD"
else
    fail "from jpterm to others" "$(printf '%s' "${wrong#|}" | tr '|' '\n')"
fi

# Others have it: does jpterm get it?
wrong=
: > "$W/nothing"
shown "$W/nothing"
: > "$W/want"
now() { printf "$1" >> "$W/want"; await sent || { tell "$2: $(od -An -tx1 "$W/keys" | tail -2), not $(od -An -tx1 "$W/want" | tail -2)"; cp "$W/keys" "$W/want"; }; }
printf 'h\303\251 \342\202\254' | xclip -i -selection clipboard
xdotool key ctrl+shift+v
now 'h\303\251 \342\202\254' "CLIPBOARD from xclip"
printf 'xsel one' | xsel -p -i
xdotool mousemove 100 100 click 2
now 'xsel one' "PRIMARY from xsel"
xterm -b 0 -bw 0 +sb -geometry 80x24+0+450 -fn 6x13 -e sh -c 'stty raw -echo; cat "$1"; : > "$2"; exec sleep 100' sh "$W/words" "$W/there" 2> "$W/xterm.err" &
xterm=$!
others="$others $xterm"
await test -e "$W/there"
sleep 0.2
xdotool mousemove 1 460 mousedown 1 mousemove 60 473 mouseup 1
sleep 0.2
xdotool mousemove 100 100 click 2
now 'one two\rthree \303\251\342\202\254\344\270\255' "PRIMARY from xterm"
kill $xterm
wait $xterm 2> /dev/null
printf 'caf\351 \265\n' > "$W/latin"
"$D/clipside" own "$W/latin" latin > "$W/other" &
other=$!
await grep -q ready "$W/other"
xdotool click 2
now 'caf\303\251 \302\265\r' "from a program that has only Latin-1"
[ "$(cat "$W/other")" = "ready
asked PRIMARY UTF8_STRING
asked PRIMARY STRING" ] || tell "it asks for UTF-8, and then for STRING: $(cat "$W/other")"
kill $other
wait $other 2> /dev/null
# line ends, control characters, and what is no UTF-8
printf 'a\nb\r\nc\rd\te\001\033\010\177\302\233f\377\340\200g\0h\n\n' > "$W/odd"
"$D/clipside" own "$W/odd" whole > "$W/other" &
other=$!
await grep -q ready "$W/other"
xdotool click 2
now 'a\rb\rc\rd\tef\357\277\275\357\277\275\357\277\275gh\r\r' "line ends, control characters and broken UTF-8"
kill $other
wait $other 2> /dev/null
xdotool key ctrl+c ctrl+v
now '\003\026' "Ctrl+C and Ctrl+V, which are the program's"
xdotool key ctrl+shift+c
xclip -i -selection clipboard < "$W/words"
xdotool key ctrl+shift+c
sleep 0.2
[ "$(xclip -o -selection clipboard | cksum)" = "$(cksum < "$W/words")" ] || tell "Ctrl+Shift+C with nothing selected takes CLIPBOARD"
now '' "Ctrl+Shift+C is not the program's"
quit
if [ -z "$wrong" ]; then
    pass "jpterm gets what xclip, xsel and xterm have, and a program with only Latin-1; line ends are Enter, and control characters go"
else
    fail "from others to jpterm" "$(printf '%s' "${wrong#|}" | tr '|' '\n')"
fi

# Brackets, when the program asked for them
wrong=
printf 'ls\nrm\033[201~x\n' > "$W/command"
"$D/clipside" own "$W/command" whole > "$W/other" &
other=$!
await grep -q ready "$W/other"
for one in '\033[?2004h=\033[200~ls\rrm[201~x\r\033[201~' '\033[?2004h\033[?2004l=ls\rrm[201~x\r' '\033[?2004h\033c=ls\rrm[201~x\r' \
           '\033[?2004h\033[!p=\033[200~ls\rrm[201~x\r\033[201~'; do
    shown "$W/nothing" "${one%%=*}"
    xdotool mousemove 100 100 click 2
    : > "$W/want"
    now "${one#*=}" "after ${one%%=*}"
    quit
done
kill $other
wait $other 2> /dev/null
if [ -z "$wrong" ]; then
    pass "a paste is in brackets when the program asked for that, not after it said no or a reset; nothing in it can end them"
else
    fail "a paste in brackets" "$(printf '%s' "${wrong#|}" | tr '|' '\n')"
fi

# bash: a pasted command waits for Enter
mkdir -p "$W/home/bash"
term env -i HOME="$W/home/bash" TERM=xterm-256color PATH=/usr/bin:/bin LC_ALL=C.UTF-8 PS1='$ ' HISTFILE= INPUTRC=/dev/null \
    sh -c 'cd; exec bash --norc --noprofile -i'
sleep 0.6
xdotool windowfocus "$id"
printf 'touch one\ntouch two\n' | xclip -i -selection clipboard
xdotool key ctrl+shift+v
sleep 0.6
early=$(ls "$W/home/bash")
xdotool key Return
await test -e "$W/home/bash/two"
late=$(ls "$W/home/bash" | tr '\n' ' ')
xdotool key ctrl+d
ended 0 || late="$late, and it ends with $status"
if [ -z "$early" ] && [ "$late" = "one two " ]; then
    pass "two commands pasted into bash run when Enter is pressed, and not before"
else
    fail "commands pasted into bash wait for Enter" "before: $early" "after: $late"
fi
fi

# ----------------------------------------------------------------------
if [ "$PART" = owners ]; then
server main -screen 0 1400x900x24
export DISPLAY=":$number"
: > "$W/nothing"
awk 'BEGIN { for (k = 0; k < 2000; k++) printf "line %d of a longer text\n", k }' > "$W/long"
tr '\n' '\r' < "$W/long" > "$W/long.keys"
printf 'good' > "$W/good"
PROGRAM=jpterm-heap
shown "$W/nothing"
wrong=
: > "$W/want"
for how in dies=0 dies=1 dies=3 other silent endless; do
    "$D/clipside" own "$W/long" $how > "$W/other" &
    other=$!
    await grep -q ready "$W/other"
    xdotool mousemove 100 100 click 2
    await grep -q asked "$W/other" || wrong="$wrong $how: it is not asked."
    case $how in dies=*) await sh -c "! kill -0 $other 2> /dev/null" ;; *) sleep 0.3 ;; esac
    kill $other 2> /dev/null
    wait $other 2> /dev/null
    kill -0 $show 2> /dev/null || { wrong="$wrong $how: jpterm ended, $(cat "$W/err")."; break; }
    sent || { wrong="$wrong $how: a part was pasted."; : > "$W/keys"; }
    # and the next one is pasted at once, whatever became of that one
    "$D/clipside" own "$W/good" whole > "$W/other" &
    other=$!
    await grep -q ready "$W/other"
    xdotool click 2
    printf good >> "$W/want"
    await sent || wrong="$wrong $how: the next one does not come."
    kill $other
    wait $other 2> /dev/null
done
# nobody has it
xdotool click 2 key ctrl+shift+v
xdotool key x
printf x >> "$W/want"
await sent || wrong="$wrong Nobody has it: $(tail -c 40 "$W/keys")."
# in pieces of each size, and a selection that is lost while it comes
for size in 1 3 1000 31999 32001; do
    file=long
    [ $size -lt 1000 ] && file=good
    "$D/clipside" own "$W/$file" pieces=$size > "$W/other" &
    other=$!
    await grep -q ready "$W/other"
    xdotool click 2
    if [ $file = long ]; then cat "$W/long.keys"; else cat "$W/good"; fi >> "$W/want"
    await sent || wrong="$wrong In pieces of $size: $(cmp "$W/keys" "$W/want")."
    kill $other
    wait $other 2> /dev/null
done
# An owner whose answer comes while the next one's text does
"$D/clipside" own "$W/long" late > "$W/other" &
late=$!
await grep -q ready "$W/other"
xdotool click 2
await grep -q asked "$W/other"
head -n 80 "$W/long" > "$W/some"
"$D/clipside" own "$W/some" slow > "$W/other2" &
other=$!
await grep -q ready "$W/other2"
xdotool click 2
tr '\n' '\r' < "$W/some" >> "$W/want"
await sent || wrong="$wrong Two at a time: $(cmp "$W/keys" "$W/want")."
kill $other $late
wait $other $late 2> /dev/null
"$D/xside" quit "$id"
ended 0 || wrong="$wrong It ends with $status."
[ "$(tail -1 "$W/err")" = "0 pieces of the heap in use" ] || wrong="$wrong At the end: $(tail -1 "$W/err")."
if [ -z "$wrong" ]; then
    pass "whoever has the text and ends, before or between the pieces, says nothing or has no text: nothing is pasted, the next is, and no memory is left"
else
    fail "those that have a text and do not give it" "$wrong"
fi
# 64 MB is the most: that is pasted, and with one byte more nothing is
switches() { sed -n 's/^voluntary_ctxt_switches:[^0-9]*//p' "/proc/$show/status"; }
# What it has done so far: the times it slept, its time on a processor, and what came
work() { switches; cut -d' ' -f14,15 "/proc/$show/stat"; wc -c < "$W/keys"; }
PROGRAM=jpterm
wrong=
for size in 67108865 67108864; do
    shown "$W/nothing"
    yes 'a line of thirty-one characters' | head -c $size > "$W/huge"
    "$D/clipside" own "$W/huge" pieces=4000000 > "$W/other" &
    other=$!
    await grep -q ready "$W/other"
    xdotool mousemove 100 100 click 2
    await grep -q asked "$W/other" || wrong="$wrong $size bytes: not asked."
    k=0                                # until it has nothing more to do
    same=0
    last=
    while [ $same -lt 4 ] && [ $k -lt 120 ]; do
        now=$(work)
        same=$((same + 1))
        [ "$now" = "$last" ] || same=0
        last=$now
        k=$((k + 1))
        sleep 0.25
    done
    kill $other
    wait $other 2> /dev/null
    if [ $size = 67108864 ]; then tr '\n' '\r' < "$W/huge" > "$W/want"; else : > "$W/want"; fi
    await sent || wrong="$wrong Of $size bytes $(wc -c < "$W/keys") come."
    quit || wrong="$wrong After $size bytes it ends with $status."
    rm -f "$W/keys" "$W/huge" "$W/want"
done
if [ -z "$wrong" ]; then
    pass "64 MB are pasted, every byte; of a text with one byte more nothing is"
else
    fail "64 MB is the most that is pasted" "$wrong"
fi
# with nothing to come any more, the waiting ends too, and it sleeps
shown "$W/nothing"
"$D/clipside" own "$W/long" silent > "$W/other" &
other=$!
await grep -q ready "$W/other"
xdotool mousemove 100 100 click 2
await grep -q asked "$W/other"
sleep 11
before=$(switches)
sleep 1.5
after=$(switches)
kill $other
wait $other 2> /dev/null
quit
if [ "$status" = 0 ] && [ -n "$before" ] && [ "$before" = "$after" ]; then
    pass "ten seconds without an answer, and it waits no more: then it is not awake once"
else
    fail "without an answer it waits no more after ten seconds" "awake $((after - before)) times; it ends with $status"
fi
fi

# ----------------------------------------------------------------------
if [ "$PART" = rules ]; then
server main -screen 0 3700x1900x24
export DISPLAY=":$number"
printf 'caf\303\251 \302\265 \342\202\254 \344\270\255\360\237\230\200 end\r\n' > "$W/words"
printf 'caf\303\251 \302\265 \342\202\254 \344\270\255\360\237\230\200 end' > "$W/want"
shown "$W/words"
drag 0 0 17 0
await has PRIMARY
"$D/clipside" rules "$id" "$W/want" > "$W/rules" 2>&1
if [ "$(cat "$W/rules")" = "0 wrong" ]; then
    pass "TARGETS, TIMESTAMP, MULTIPLE, UTF-8 under three names and Latin-1 are given; a picture, or for a time before the click, is not"
else
    fail "what is given as what" "$(cat "$W/rules")"
fi
# The window's own part: with the text still selected, not awake
switches() { sed -n 's/^voluntary_ctxt_switches:[^0-9]*//p' "/proc/$show/status"; }
sleep 0.3
before=$(switches)
sleep 1.5
if [ -n "$before" ] && [ "$(switches)" = "$before" ]; then
    pass "with a text selected and nobody asking it is not awake once"
else
    fail "with a text selected it sleeps" "awake $(($(switches) - before)) times"
fi
quit

# A long text, which goes in pieces: 100 rows of 399 characters of three bytes
PROGRAM=jpterm-heap
wide_text 399 100
fills 400 100
drag 0 0 399 99
await has PRIMARY && all=yes || all="no: $(cmp "$W/has" "$W/want")"
"$D/clipside" ask PRIMARY UTF8_STRING "$W/has" > "$W/how"
if [ "$all" = yes ] && grep -qx "INCR UTF8_STRING $(wc -c < "$W/want") 2" "$W/how"; then
    pass "a text of $(wc -c < "$W/want") bytes goes in two pieces"
else
    fail "a long text goes in pieces" "$all" "$(cat "$W/how")"
fi
"$D/clipside" nine "$W/want" > "$W/nine" 2>&1
if [ "$(cat "$W/nine")" = "8 right, 1 refused" ]; then
    pass "of nine that ask for it at one time eight get all of it, and one is refused"
else
    fail "nine that ask at one time" "$(cat "$W/nine")"
fi
# Something else is selected while a text is on its way: it is still the old one
cp "$W/want" "$W/old"
rm -f "$W/go"
"$D/clipside" ask PRIMARY UTF8_STRING "$W/slow" "$W/go" > "$W/how" &
asker=$!
sleep 0.3
drag 0 0 5 0
head -c 13 "$W/old" > "$W/want"
await has PRIMARY && new=yes || new=no
: > "$W/go"
wait $asker
if [ $new = yes ] && cmp -s "$W/slow" "$W/old"; then
    pass "a new selection while a text is on its way does not change that text"
else
    fail "a new selection while a text is on its way" "the new one is there: $new" "$(cmp "$W/slow" "$W/old")"
fi
sleep 0.3
drag 0 0 399 99
cp "$W/old" "$W/want"
await has PRIMARY
askers=                                # three that are gone with half of the text
for k in 1 2 3; do
    "$D/clipside" ask PRIMARY UTF8_STRING "$W/half" "$W/never" > "$W/how" &
    askers="$askers $!"
done
sleep 0.5
kill $askers
wait $askers 2> /dev/null
"$D/clipside" rude "$id" > "$W/rude" 2>&1
sleep 0.2
"$D/clipside" nine "$W/want" > "$W/nine" 2>&1          # the places they had are free
# again, but for one: the root window's, which is there and takes nothing (ten seconds)
if [ "$(tail -1 "$W/rude")" = "done" ] && kill -0 $show 2> /dev/null && await has PRIMARY && [ "$(cat "$W/nine")" = "7 right, 2 refused" ]; then
    pass "those that ask and are gone before the text, or name windows and properties that are not there, do it no harm"
else
    fail "those that ask and are gone, or are wrong" "$(cat "$W/rude")" "$(cat "$W/nine")" "$(cat "$W/err")" "$(cmp "$W/has" "$W/want")"
fi
"$D/xside" quit "$id"
ended 0
if [ "$status" = 0 ] && [ "$(tail -1 "$W/err")" = "0 pieces of the heap in use" ]; then
    pass "after all that it ends as it should, and no memory is left"
else
    fail "it ends, and no memory is left" "status $status" "$(cat "$W/err")"
fi
fi

# ----------------------------------------------------------------------
if [ "$PART" = big ]; then
# The screen has to hold 1 MB, as jpterm keeps nothing above it: 1000 by 350
# characters of three bytes.
server main -screen 0 9010x6310x16
export DISPLAY=":$number"
wide_text 999 351
MB=1048576
wrong=
tell() { wrong="$wrong|$*"; }
[ "$(wc -c < "$W/want")" -gt $MB ] || tell "the text is not 1 MB"
fills 1000 351
drag 0 0 999 350
await has PRIMARY || tell "clipside: $(cmp "$W/has" "$W/want")"
xclip -o -selection primary > "$W/xclip"
cmp -s "$W/xclip" "$W/want" || tell "xclip: $(cmp "$W/xclip" "$W/want")"
xsel -p -o > "$W/xsel"
cmp -s "$W/xsel" "$W/want" || tell "xsel: $(cmp "$W/xsel" "$W/want")"
tr '\n' '\r' < "$W/want" > "$W/want.keys"
"$D/jpterm" sh -c 'stty raw -echo; exec cat > "$1"' sh "$W/second" 2> "$W/err2" &
second=$!
others="$others $second"
await test -e "$W/second"
two=$(xdotool search --onlyvisible --class '^jpterm' | grep -vx "$id")
xdotool windowraise "$two" windowfocus "$two" mousemove 100 100 click 2
await cmp -s "$W/second" "$W/want.keys" || tell "another jpterm: $(cmp "$W/second" "$W/want.keys")"
kill $second
wait $second 2> /dev/null
xterm -b 0 -bw 0 +sb -geometry 80x24+0+0 -fn 6x13 -e sh -c 'stty raw -echo; exec cat > "$1"' sh "$W/third" 2> "$W/xterm.err" &
xterm=$!
others="$others $xterm"
await test -e "$W/third"
sleep 0.2
xdotool mousemove 100 100 click 2
await cmp -s "$W/third" "$W/want.keys" || tell "xterm: $(cmp "$W/third" "$W/want.keys")"
kill $xterm
wait $xterm 2> /dev/null
quit || tell "it ends with $status"
if [ -z "$wrong" ]; then
    pass "$(wc -c < "$W/want") bytes from jpterm to xclip, xsel, xterm and another jpterm: every one"
else
    fail "1 MB from jpterm to others" "$(printf '%s' "${wrong#|}" | tr '|' '\n')"
fi

# And back.  From xterm by a window of that size too, so not by its saved lines
wrong=
: > "$W/nothing"
cp "$W/want" "$W/text"
cp "$W/want.keys" "$W/want"
for who in xclip xsel xterm; do
    shown "$W/nothing"
    case $who in
        xclip) xclip -i -selection primary < "$W/text" ;;
        xsel) xsel -p -i < "$W/text" ;;
        xterm)
            rm -f "$W/there"
            xterm -b 0 -bw 0 +sb -geometry 1000x351+0+450 -fn 6x13 -e sh -c 'stty raw -echo; cat "$1"; : > "$2"; exec sleep 100' sh "$W/large" "$W/there" 2> "$W/xterm.err" &
            xterm=$!
            others="$others $xterm"
            await test -e "$W/there"
            xid=$(xdotool search --onlyvisible --class xterm | tail -1)
            eval "$(xdotool getwindowgeometry --shell "$xid" | grep -E '^(WIDTH|HEIGHT|X|Y)=')"
            sleep 0.5
            xdotool mousemove $((X + 2)) $((Y + 5)) mousedown 1 mousemove $((X + 999 * (WIDTH / 1000) + 2)) $((Y + 350 * (HEIGHT / 351) + 5)) mouseup 1
            from_xterm() { "$D/clipside" ask PRIMARY UTF8_STRING "$W/has" > /dev/null; cmp -s "$W/has" "$W/text"; }
            await from_xterm || tell "xterm does not have it"
            xdotool windowraise "$id"
            ;;
    esac
    xdotool windowfocus "$id" mousemove 100 100 click 2
    await sent || tell "$who: $(wc -c < "$W/keys") bytes, $(cmp "$W/keys" "$W/want")"
    [ $who != xterm ] || { kill $xterm; wait $xterm 2> /dev/null; }
    quit || tell "after $who it ends with $status"
done
if [ -z "$wrong" ]; then
    pass "$(wc -c < "$W/want") bytes from xclip, xsel and xterm to jpterm: every one"
else
    fail "1 MB from others to jpterm" "$(printf '%s' "${wrong#|}" | tr '|' '\n')"
fi
fi
exit 0

#!/bin/sh
# back.sh - the lines above the screen in jpterm (stage 12, part 8).
#
#   sh tests/jpterm/back.sh DIR KIND PART
#
# DIR holds jpterm, jpterm-heap, jptext, jpshow and ringdrive, built already, and
# xside, clipside, selagree, ringagree, wrapagree, screenagree, termscene and fontpaint
# (tests/tools).  PART is one of
#   store   the ring of lines and how a line is packed, without a window: against
#           the models in ringagree and selagree, and all that was kept against tmux
#   same    the same keys, wheel and drags in xterm and in jpterm (xterm goes to the
#           bottom at a key only with -sk)
#   wheel   on the other screen: the arrows the program gets, beside xterm
#   shows   every pixel of the window: lines above the screen, how many, while a
#           program writes, when the oldest go, after another size
#   wraps   long lines at other widths, without a window: against the model in
#           wrapagree and tmux, and what is marked keeps its text
#   sizes   the same in the window: every pixel, up in the lines and at the bottom
#   shells  the line one types on, in bash and in fish, at five widths
#   rules   what goes to the program, what empties them, --back, memory
# As with term.sh, nothing runs on the screen in use, and no shell of yours.
[ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ] || { echo "usage: sh tests/jpterm/back.sh DIR KIND PART" >&2; exit 2; }
WHO="jpterm's saved lines"
T=$(cd "$(dirname "$0")" && pwd)
. "$T/display.sh"
. "$T/window.sh"
export LC_ALL=C.UTF-8
others=
trap 'kill $others $servers 2> /dev/null; [ -z "$show" ] || kill -9 $show 2> /dev/null; rm -rf "$W/home"' EXIT
result() {      # WHAT: did all go well since the last one?
    if [ -z "$wrong" ]; then pass "$1"; else fail "$1" "$(printf '%s' "${wrong#|}" | tr '|' '\n' | head -20)"; fi
    wrong=
}
# lines FIRST LAST: these of a long text, each with a colour, characters of
# two and three bytes and wide ones, and all its marks ended
lines() {
    awk -v a="$1" -v b="$2" 'BEGIN {
        for (n = a; n <= b; n++)
            printf "\033[%dmline %d\033[m \033[1;4mbold\033[m caf\303\251 \342\202\254 \344\270\255\346\226\207 \033[48;5;%dm%*s\033[m end\r\n", 31 + n % 7, n, 16 + n % 200, 1 + n % 30, ""
    }'
}
# A program that writes FILE, and then what comes in the pipe (descriptor 9);
# what it is sent goes to $W/keys
runs() {        # FILE [JPTERM'S ARGUMENTS]
    in=$1
    shift
    rm -f "$W/keys" "$W/pipe" "$W/tty"
    mkfifo "$W/pipe"
    term "$@" sh -c 'tty > "$4"; stty raw -echo; cat "$1"; cat "$2" & exec cat > "$3"' sh "$in" "$W/pipe" "$W/keys" "$W/tty"
    exec 9<> "$W/pipe"
    await test -e "$W/keys"
    sleep 0.2
    xdotool windowfocus "$id"
}
# The window gets another size, and jpterm has seen it: the program's terminal has
# it too.  Until then the window has the old picture, cut, and that may look right.
tty_is() { [ "$(stty -F "$(cat "$W/tty")" size)" = "$2 $1" ]; }
resize() {      # COLUMNS ROWS
    xdotool windowsize "$id" $(($1 * CW)) $(($2 * CH))
    await tty_is $1 $2 || tell "the terminal is not $1 by $2"
}
# jpterm answers ESC [ 5 n when it has read all that came before it.  (Only where nothing
# looks at $W/keys later.)
all_read() { printf '\033[5n' >&9; await test -s "$W/keys"; }
mouse() { xdotool mousemove $(($1 * CW + 2)) $(($2 * CH + 5)); }
wheel() { xdotool click --repeat "$2" --delay 20 "$([ "$1" = up ] && echo 4 || echo 5)"; }
CW=9 CH=18
has() { [ "$("$D/clipside" ask PRIMARY UTF8_STRING "$W/has")" != refused ] && cmp -s "$W/has" "$W/want"; }
# Does the window show lines FIRST to LAST of the text, with how many are below?
views() {       # FIRST LAST COUNT [CURSOR]
    lines "$1" "$2" | head -c -2 > "$W/slice"
    [ "$3" = 0 ] || printf '\033[1;%dH\033[7m %s \033[m' $((79 - ${#3})) "$3" >> "$W/slice"
    shows "$W/slice" "${4:-bare}" 720 432 80 24
}

# ----------------------------------------------------------------------
if [ "$PART" = store ]; then
seeds="1 2 3"
[ "$JP10_BROKEN" = 1 ] && seeds=1
for seed in $seeds; do
    "$D/ringagree" ring "$D/ringdrive" $seed 8000 > "$W/said" 2>&1 || tell "ring, seed $seed: $(head -1 "$W/said")"
done
result "the ring gives every line as a model has it, drops the oldest at its limit, and gives the memory back"
for seed in $seeds; do
    "$D/ringagree" lines "$D/ringdrive" $seed 3000 > "$W/said" 2>&1 || tell "lines, seed $seed: $(head -1 "$W/said")"
done
result "a packed line comes back with every character and colour, cut or padded to any width"
printf '#!/bin/sh\nulimit -v 4000\nexec "%s"\n' "$D/ringdrive" > "$W/tight"
chmod +x "$W/tight"
"$D/ringagree" ring "$W/tight" 5 8000 short > "$W/said" 2>&1 || tell "$(head -1 "$W/said")"
result "with no more memory from the system the ring goes on with what it has"
for f in "$T"/recorded/*.rec; do "$D/jpshow" 80 24 wrote < "$f" >> "$W/wrote" 2>&1 || tell "${f##*/}: $(tail -1 "$W/wrote")"; done
for seed in $seeds; do
    "$D/screenagree" bytes $seed 4000 | "$D/jpshow" 80 24 wrote > "$W/wrote" 2>&1 || tell "seed $seed: $(tail -1 "$W/wrote")"
done
result "a line that changes is known by its number, also when it has gone off the top since"
# a text goes off the top, and comes back: at any size it is the same text
lines 1 300 > "$W/text"
"$D/jptext" 40 24 0 0 0 0 0 1000000 < "$W/text" > "$W/whole"
[ "$(grep -c '^line .* end$' "$W/whole")" = 300 ] || tell "$(grep -c '^line .* end$' "$W/whole") of 300 lines"
for rows in 1 2 23 25 60 200 300; do
    "$D/jptext" 40 24 0 0 0 0 0 1000000 40 $rows < "$W/text" | cmp -s - "$W/whole" || tell "after 24 rows and then $rows it is another text"
done
result "with more rows lines come back from the ring, with fewer they go there: not one is lost or there twice"
# as xterm has it: only what leaves the first row, and tmux keeps the others too
printf '1\r\n2\r\n3\r\n4\033[2;4r\033[4;1H\n\n5\033[S\033[2;1H\033[M\033[1;3r\033[H\033[S\033[1;1H\033[M\033[r\033[4;1H\nend' \
    | "$D/jptext" 10 4 0 0 0 0 0 1000000 > "$W/ours"
printf '1\n5\n\n\n\n\nend\n' > "$W/want.lines"
cmp -s "$W/ours" "$W/want.lines" || tell "$(od -An -c "$W/ours" | tr '\n' ' ')"
result "of rows that scroll only what leaves the first row is kept"
if command -v tmux > /dev/null; then
    # (a socket's whole path may be too long for one, so it is named from its folder)
    cd "$W" || exit 1
    tm="tmux -S tmux.socket -f tmux.conf"
    printf '%b\n' 'set -g history-limit 50000\nset -g scroll-on-clear off' > "$W/tmux.conf"
    tmux_starts "all that was written, from the first line on, is as in tmux" || exit 0
    lines 1 2000 > "$W/bytes.1"
    awk 'BEGIN { for (n = 1; n <= 700; n++) { s = ""; for (k = 0; k < n % 50; k++) s = s " word" n + k; printf "%s\r\n", s } }' > "$W/bytes.2"
    awk 'BEGIN { srand(7); for (n = 1; n <= 900; n++) { if (n % 40 == 0) printf "\033[%d;%dr", 1, 5 + n % 19; if (n % 90 == 0) printf "\033[r\033[24;1H"; printf "%d of them\r\n", n; if (n % 33 == 0) printf "\033[H\033[2J" } }' > "$W/bytes.3"
    n=3
    for f in "$T"/recorded/*.rec; do n=$((n + 1)); cp "$f" "$W/bytes.$n"; done
    [ $n = 6 ] || tell "$((n - 3)) recordings, and not 3"
    for n in 1 2 3 4 5 6; do
        $tm new-session -d -x 80 -y 24 -s s$n "stty raw -echo; cat '$W/bytes.$n'; : > '$W/there.$n'; exec sleep 60"
    done
    for n in 1 2 3 4 5 6; do
        await test -e "$W/there.$n"
        "$D/jptext" 80 24 0 0 0 0 0 30000000 < "$W/bytes.$n" | sed 's/ *$//' > "$W/ours"
        k=0
        while :; do
            # (tmux 3.5 and later keep a tab as one)
            $tm capture-pane -p -J -S - -t s$n 2> /dev/null | expand | sed 's/ *$//' > "$W/tmux"
            [ -s "$W/ours" ] && cmp -s "$W/ours" "$W/tmux" && break
            k=$((k + 1))
            [ $k -lt 20 ] || { wrong="$wrong|text $n: $(diff "$W/tmux" "$W/ours" | head -6 | tr '\n' '|')"; break; }
            sleep 0.05
        done
    done
    $tm kill-server
    result "all that was written, from the first line on, is as in tmux"
fi
exit 0
fi

# ----------------------------------------------------------------------
if [ "$PART" = same ]; then
awk 'BEGIN { for (n = 1; n <= 300; n++) printf "%s\r\n", (n == 200 ? "a word at 200, and so long a line that it goes on in the row after this one, which is 201 then" : "this is line " n) }' > "$W/words"
# what is done, one after the other; "at" has the first row's text kept
cat > "$W/steps" << 'END'
at
wheel up 1
at
wheel up 3
at
xdotool key shift+Prior
at
xdotool key shift+Prior shift+Prior
at
xdotool key shift+Next
at
wheel down 2
at
drag 5 2 9 8
drag 9 8 5 2
clicks 2 6 3
clicks 3 6 3
xdotool key shift+Prior shift+Prior
at
drag 0 0 30 20
clicks 3 4 10
xdotool key a
at
wheel up 200
at
wheel up 1
at
xdotool key shift+Next
at
xdotool key shift
at
wheel down 200
at
wheel down 1
at
xdotool key shift+Next
at
wheel up 16
clicks 3 3 1
clicks 3 3 2
wheel up 2
at
END
drag() {        # X Y X Y, in cells
    mouse $1 $2
    xdotool mousedown 1
    mouse $3 $4
    xdotool mouseup 1
}
clicks() {      # HOW MANY X Y
    mouse $2 $3
    xdotool click --repeat $1 --delay 40 1
}
selects() {     # WHO: does all the steps; what is selected after each, in $W/WHO.N
    k=0
    clicked
    while read -r what; do
        k=$((k + 1))
        case $what in
            at) what="drag 0 0 70 0" ;;
            wheel*|xdotool*) $what; clicked; continue ;;
        esac
        own "$W/words" whole "other.$1"   # so that what follows is new
        apart                          # not one more click of the last ones, wheel or not
        $what
        clicked
        await grep -q lost "$W/other.$1"
        "$D/clipside" ask PRIMARY UTF8_STRING "$W/$1.$k" > /dev/null
        kill $other
        wait $other 2> /dev/null
    done < "$W/steps"
}
server main -screen 0 1400x900x24
display=$number
server second -screen 0 1400x900x24
(
    trap - EXIT
    export DISPLAY=":$number"
    xterm -b 0 -bw 0 +sb -sk -sl 5000 -geometry 80x24+0+0 -fn 6x13 -e sh -c 'stty raw -echo; until [ "$(stty size)" = "24 80" ]; do sleep 0.05; done; sleep 0.3; cat "$1"; : > "$2"; exec sleep 100' sh "$W/words" "$W/there" 2> "$W/xterm.err" &
    xterm=$!
    await test -e "$W/there"
    xid=$(xdotool search --onlyvisible --class xterm | tail -1)
    eval "$(xdotool getwindowgeometry --shell "$xid" | grep -E '^(WIDTH|HEIGHT)=')"
    CW=$((WIDTH / 80)) CH=$((HEIGHT / 24))
    sleep 0.2
    xdotool windowfocus "$xid"
    selects xterm
    kill $xterm
    wait $xterm 2> /dev/null
) &
beside=$!
export DISPLAY=":$display"
runs "$W/words"
selects jpterm
wait $beside
k=0 n=0
while read -r what; do
    k=$((k + 1))
    case $what in wheel*|xdotool*) continue ;; esac
    n=$((n + 1))
    [ -s "$W/jpterm.$k" ] && cmp -s "$W/xterm.$k" "$W/jpterm.$k" \
        || tell "step $k, $what: \"$(head -c 200 "$W/jpterm.$k" 2> /dev/null)\", and xterm has \"$(head -c 200 "$W/xterm.$k" 2> /dev/null)\""
done < "$W/steps"
[ $n = 25 ] || tell "$n looks, and not 25"
printf a | cmp -s - "$W/keys" || tell "the program got \"$(od -An -c "$W/keys")\", and not an a"
quit || tell "it ends with $status"
result "Shift with Page Up and Page Down, the wheel, a key, drags and clicks: the same lines and texts as in xterm, $n times"
fi

# ----------------------------------------------------------------------
# What the program gets from the wheel, one notch up and two down: SETUP, then
# which arrows (none: -), and whether xterm is asked too (it sends reports of
# the mouse to a program that wants them, and is off until ?1007h)
if [ "$PART" = wheel ]; then
server main -screen 0 1400x900x24
export DISPLAY=":$number"
arrows() { k=0; while [ $k -lt "$1" ]; do printf '\033%s' "$2"; k=$((k + 1)); done; }      # HOW MANY WHICH
# (Nothing may be right, and is also what a slow window has sent so far.  So first
# comes its answer to ESC [ 5 n, when it has read SETUP, and last an x that is typed.)
typed_x() { [ "$(tail -c 1 "$W/keys")" = x ]; }
gets() {        # WINDOW: the wheel over it, with the button held when $held is 1
    wid=$1
    await test -s "$W/keys"
    xdotool windowfocus "$wid"
    xdotool mousemove --window "$wid" 100 100
    [ "$held" = 0 ] || xdotool mousedown 1
    xdotool click 4 click 5 click 5
    [ "$held" = 0 ] || xdotool mouseup 1
    xdotool key x
    await typed_x
}
n=0
while IFS='|' read -r setup which held asked; do
    n=$((n + 1))
    { printf '\033[0n'; [ "$which" = - ] || { arrows 5 "${which}A"; arrows 10 "${which}B"; }; printf x; } > "$W/want"
    for t in jpterm xterm; do
        [ $t = jpterm ] || [ "$asked" = yes ] || continue
        rm -f "$W/keys"
        set -- sh -c 'stty raw -echo; exec 3> "$2"; printf "$1\033[5n"; exec cat >&3' sh "$setup" "$W/keys"
        if [ $t = jpterm ]; then
            term "$@"
        else
            xterm -xrm '*alternateScroll:true' -b 0 -bw 0 +sb -geometry 80x24 -fn 6x13 -e "$@" 2> "$W/xterm.err" &
            xterm=$!
            others="$others $xterm"
        fi
        await test -s "$W/keys"
        [ $t = jpterm ] || id=$(xdotool search --onlyvisible --class xterm | tail -1)
        gets "$id"
        cmp -s "$W/keys" "$W/want" || tell "$t, $setup, button held $held: $(od -An -c "$W/keys" | tr -s ' \n' ' ' | head -c 200)"
        if [ $t = jpterm ]; then quit || tell "it ends with $status"; else kill $xterm; wait $xterm 2> /dev/null; fi
    done
done << 'END'
\033[?1049h|[|0|yes
\033[?47h|[|0|yes
\033[?1h\033[?1049h|O|0|yes
\033[?1049h\033[?1h\033[?1l|[|0|yes
one\r\ntwo|-|0|yes
\033[?1049h\033[?1049l|-|0|yes
\033[?1049h\033[?1007l|-|0|yes
\033[?1007l\033[?1007h\033[?1049h|[|0|yes
\033[?1007l\033c\033[?1049h|[|0|no
\033[?1049h\033[?1000h|-|0|no
\033[?1049h\033[?1003h\033[?1006h|-|0|no
\033[?1049h\033[?9h|-|0|no
\033[?1002h\033c\033[?1049h|[|0|yes
\033[?1049h\033[?1006h|[|0|yes
\033[?1049h\033[?1000h\033[?1002h\033[?1002l|[|0|yes
\033[?1049h|-|1|no
END
[ $n = 16 ] || tell "$n cases, and not 16"
result "the wheel on the other screen: five arrows for a notch, as xterm, in $n states; none with the button held, or for a program that asked for the mouse"
fi

# ----------------------------------------------------------------------
if [ "$PART" = shows ]; then
server main -screen 0 1400x1400x24
export DISPLAY=":$number"
lines 1 200 | head -c -2 > "$W/text"
runs "$W/text"
mouse 40 12
views 177 200 0 block || tell "at the bottom: $(head -3 "$W/seen")"
wheel up 1
views 172 195 5 || tell "five lines up: $(head -3 "$W/seen")"
xdotool key shift+Prior shift+Prior
views 148 171 29 || tell "and twice half a screen: $(head -3 "$W/seen")"
wheel up 200
views 1 24 176 || tell "at the first line: $(head -3 "$W/seen")"
wheel down 35
views 176 199 1 || tell "all but one line down: $(head -3 "$W/seen")"
wheel down 1
views 177 200 0 block || tell "at the bottom again: $(head -3 "$W/seen")"
xdotool key KP_Page_Up shift+KP_Page_Up
views 165 188 12 || tell "with the keypad's: $(head -3 "$W/seen")"
xdotool key x
views 177 200 0 block || tell "after a key: $(head -3 "$W/seen")"
result "lines above the screen are shown with their colours, and how many are below; back at the bottom that goes, every pixel"

# While the program writes the same lines stay
wheel up 4
views 157 180 20 || tell "20 lines up: $(head -3 "$W/seen")"
mouse 5 3
xdotool mousedown 1
mouse 9 5
xdotool mouseup 1
"$D/clipside" ask PRIMARY UTF8_STRING "$W/part" > /dev/null
[ "$(wc -l < "$W/part")" = 2 ] || tell "the part is \"$(cat "$W/part")\""
sleep 0.2
"$D/xside" picture "$id" "$W/marked.ppm"
{ printf '\r\n'; lines 201 260 | head -c -2; } >&9
other_picture() { "$D/xside" picture "$id" "$W/then.ppm" && ! cmp -s "$W/marked.ppm" "$W/then.ppm"; }
await other_picture || tell "the count stays at 20"
views 157 180 80 && tell "nothing is marked any more"
mouse 40 20
xdotool click 1
views 157 180 80 || tell "after 60 lines more: $(head -3 "$W/seen")"
wheel down 13
{ printf '\r\n'; lines 261 265 | head -c -2; } >&9
views 222 245 20 || tell "with rows of the screen in view, after 5 lines more: $(head -3 "$W/seen")"
xdotool key a
views 242 265 0 block || tell "after a key: $(head -3 "$W/seen")"
result "while the program writes the lines in view stay, and the marked part with them; only the count goes on"

# Another size, up in the lines and at the bottom
resize 80 30
lines 236 265 | head -c -2 > "$W/slice"
shows "$W/slice" block 720 540 80 30 || tell "30 rows: $(head -3 "$W/seen")"
wheel up 2
lines 226 255 | head -c -2 > "$W/slice"
printf '\033[1;77H\033[7m 10 \033[m' >> "$W/slice"
shows "$W/slice" bare 720 540 80 30 || tell "10 up, with 30 rows: $(head -3 "$W/seen")"
resize 80 10
xdotool key a
lines 256 265 | head -c -2 > "$W/slice"
shows "$W/slice" block 720 180 80 10 || tell "10 rows: $(head -3 "$W/seen")"
resize 80 24
views 242 265 0 block || tell "24 rows again: $(head -3 "$W/seen")"
printf '\033[?1049h' >&9
{ lines 242 265 | head -c -2; printf '\033[?1049h'; } > "$W/slice"
shows "$W/slice" block 720 432 80 24 || tell "the other screen: $(head -3 "$W/seen")"
resize 80 30
printf '\033[?1049l' >&9
lines 236 265 | head -c -2 > "$W/slice"
shows "$W/slice" block 720 540 80 30 || tell "30 rows, on the other screen: $(head -3 "$W/seen")"
resize 80 24
views 242 265 0 block || tell "and 24 on the main one: $(head -3 "$W/seen")"
resize 40 24
resize 80 24
wheel up 10
views 192 215 50 || tell "narrower and wide again, lines from before: $(head -3 "$W/seen")"
quit || tell "it ends with $status"
exec 9>&-
result "with more rows lines come down from above, with fewer they go there; lines kept have their whole width again"
fi

# ----------------------------------------------------------------------
if [ "$PART" = wraps ]; then
ends() { sed 's/ *$//' | awk '{ l[NR] = $0 } END { while (NR > 0 && l[NR] == "") NR--; for (k = 1; k <= NR; k++) print l[k] }'; }     # without what is empty
seeds=$([ "$JP10_BROKEN" = 1 ] && seq 1 12 || seq 1 60)
for kind in wide cursor; do
    for seed in $seeds; do
        sizes=$("$D/wrapagree" sizes $seed)
        "$D/wrapagree" text $seed $kind > "$W/text"
        "$D/wrapagree" rows $seed $kind $(echo $sizes | awk '{ print $1, $3, $5 }') > "$W/rows"
        "$D/jptext" 40 10 0 0 0 0 4 30000000 $sizes < "$W/text" > "$W/ours" 2> "$W/said" || tell "$kind $seed, $sizes: status $? $(cat "$W/said")"
        ends < "$W/ours" | cmp -s "$W/rows" - || tell "$kind $seed, $sizes: $(ends < "$W/ours" | diff "$W/rows" - | head -4 | tr '\n' '|')"
    done
    [ $kind = wide ] && what="long lines flow to each new width, on the screen and above it, and none is lost" \
        || what="but the line the cursor is in is cut, and stays in its rows"
    result "$what"
done
for seed in $seeds; do
    sizes=$("$D/wrapagree" sizes $seed)
    "$D/wrapagree" text $seed wide > "$W/text"
    for by in 1 2 3; do
        part=$(awk -v s=$seed$by 'BEGIN { srand(s); print int(rand() * 41), int(rand() * 60) - 50, int(rand() * 41), int(rand() * 60) - 50 }')
        "$D/jptext" 40 10 $part $by 30000000 < "$W/text" > "$W/before" || tell "$seed: status $?"
        "$D/jptext" 40 10 $part $by 30000000 $sizes < "$W/text" > "$W/after" || tell "$seed, $part by $by, $sizes: status $?"
        cmp -s "$W/before" "$W/after" || tell "$seed, $part by $by, $sizes: \"$(head -c 100 "$W/after")\", and it was \"$(head -c 100 "$W/before")\""
    done
done
result "what is marked has the same text at each new width"
# A line of 900 rows, two of them on the screen: with less and less memory it is
# wrapped again, or all is as it was
awk 'BEGIN { print "one\r"; for (n = 1; n <= 3600; n++) printf "%09d ", n; printf "\r\n%s", "$ " }' > "$W/text"
"$D/jptext" 40 4 0 0 0 0 4 3000000 100 6 < "$W/text" > "$W/after"
[ "$(sed 's/ *$//' "$W/after" | grep -c .)" = 362 ] || tell "$(wc -l < "$W/after") rows"
old=0 new=0
for limit in $(seq 600 100 7000); do
    (ulimit -v $limit; exec "$D/jptext" 40 4 0 0 0 0 4 3000000) < "$W/text" > "$W/before" 2> "$W/said" || continue       # too little to begin with
    (ulimit -v $limit; exec "$D/jptext" 40 4 0 0 0 0 4 3000000 100 6) < "$W/text" > "$W/ours" 2> "$W/said"
    k=$?
    if [ $k = 0 ] && cmp -s "$W/ours" "$W/before"; then old=$((old + 1))
    elif [ $k = 0 ] && cmp -s "$W/ours" "$W/after"; then new=$((new + 1))
    else echo "$limit $k" >> "$W/neither"; fi
done
[ $old -gt 2 ] && [ $new -gt 2 ] || tell "$old times as it was, and $new times wrapped"
[ ! -s "$W/neither" ] || tell "limit and status: $(tr '\n' ',' < "$W/neither")"
result "without memory for another size all stays as it is"
# (tmux 3.8 breaks a line that has been wrapped before at other places when it has
# wide characters, so it gets none)
if command -v tmux > /dev/null; then
    cd "$W" || exit 1
    tm="tmux -S tmux.socket -f tmux.conf"
    printf '%b\n' 'set -g history-limit 50000\nset -g status off' > "$W/tmux.conf"
    tmux_starts "each row after three sizes is as in tmux" || exit 0
    for n in 1 2 3 4 5 6; do
        "$D/wrapagree" text $n plain > "$W/bytes.$n"
        $tm new-session -d -x 40 -y 10 -s s$n "stty raw -echo; cat '$W/bytes.$n'; : > '$W/there.$n'; exec sleep 60"
    done
    for n in 1 2 3 4 5 6; do
        await test -e "$W/there.$n"
        sizes=$("$D/wrapagree" sizes $n)
        "$D/jptext" 40 10 0 0 0 0 4 30000000 $sizes < "$W/bytes.$n" | ends > "$W/ours"
        await sh -c "$tm capture-pane -p -S - -t s$n | grep -q '^60:'"
        set -- $sizes
        # (this makes the window's size manual too; with "set -g window-size manual"
        # among the settings tmux 3.4 ends at once)
        while [ $# -gt 0 ]; do $tm resize-window -t s$n -x $1 -y $2; shift 2; done
        k=0
        until $tm capture-pane -p -S - -t s$n 2> /dev/null | ends > "$W/tmux" && cmp -s "$W/ours" "$W/tmux"; do
            k=$((k + 1))
            [ $k -lt 20 ] || { wrong="$wrong|text $n, $sizes: $(diff "$W/tmux" "$W/ours" | head -6 | tr '\n' '|')"; break; }
            sleep 0.05
        done
    done
    $tm kill-server
    result "each row after three sizes is as in tmux"
fi
exit 0
fi

# ----------------------------------------------------------------------
if [ "$PART" = sizes ]; then
server main -screen 0 1400x1400x24
export DISPLAY=":$number"
PROGRAM=jpterm-heap
LAST=60
long() { awk -v first=1 -v last=$LAST "$@" -f "$T/longlines.awk"; }
# Are the rows from TOP on in the window, with COUNT more below (0: at the bottom,
# where the row after the last is empty, and has the cursor)?
rows() {        # WIDTH TOP COUNT [LONGLINES' MARK]
    wide=$1 top=$2 count=$3
    shift 3
    long -v wide=$wide "$@" | sed -n "$top,$((top + 23))p" | awk '{ printf "%s%s", (NR > 1 ? "\r\n" : ""), $0 }' > "$W/slice"
    if [ $count = 0 ]; then
        printf '\r\n' >> "$W/slice"
    else
        printf '\033[1;%dH\033[7m %s \033[m' $((wide - 1 - ${#count})) $count >> "$W/slice"
    fi
    shows "$W/slice" "$([ $count = 0 ] && echo block || echo bare)" $((wide * 9)) 432 $wide 24
}
size() { resize $1 24; base=$(($(long -v wide=$1 | wc -l) - 22)); }          # the screen's first row, from 1
long | awk '{ printf "%s\r\n", $0 }' > "$W/text"
runs "$W/text"
for wide in 50 33 100 7 80; do
    size $wide
    rows $wide $base 0 || tell "$wide columns: $(head -3 "$W/seen")"
done
result "at five widths the bottom of the text is in the window, every pixel"

# Up in the lines: a part is marked, and the first character in view stays there
size 50
mouse 20 12
for up in 4 5 6 7 8 9; do               # so that a row in the middle of a line is first
    top=$((base - up * 5))
    case $(long -v wide=50 -v row=$((top - 1)) -v col=0) in *.1) ;; *) break ;; esac
done
wheel up $up
rows 50 $top $((up * 5)) || tell "$up notches up in 50 columns: $(head -3 "$W/seen")"
# (a part of one line, as after the end of one the mark goes on to the edge)
row=$(long -v wide=50 -v ids=1 | awk -v a=$top 'NR > a + 1 && /\.[0-9][0-9]/ { print NR - a; exit }')
from=$(long -v wide=50 -v row=$((top + row - 2)) -v col=5)
upto=$(long -v wide=50 -v row=$((top + row - 1)) -v col=9)
mouse 5 $((row - 1))
xdotool mousedown 1
mouse 9 $row
xdotool mouseup 1
clicked
first=$(long -v wide=50 -v row=$((top - 1)) -v col=0)
for wide in 50 33 100 22 50; do
    size $wide
    now=$(long -v wide=$wide -v seen=$first)
    rows $wide $now $((base - now)) -v from=$from -v upto=$upto \
        || tell "$wide columns, from $first on and $from to $upto marked: $(head -3 "$W/seen")"
    # (from a wider window it may be another character of that row)
    first=$(long -v wide=$wide -v row=$((now - 1)) -v col=0)
done
result "scrolled back the first character in view stays in the first row, what is marked stays marked, and the count is of the new rows"

# the button is held while the window gets another size
size 50
apart
xdotool key shift
mouse 5 3
now=$(long -v wide=50 -v seen=$first)
from=$(long -v wide=50 -v row=$((now + 2)) -v col=5)
xdotool mousedown 1
mouse 9 4
sleep 0.1
size 33
now=$(long -v wide=33 -v seen=$first)
rows 33 $now $((base - now)) > /dev/null
mouse 4 20
upto=$(long -v wide=33 -v row=$((now + 19)) -v col=4)
xdotool mouseup 1
long -v text=1 -v from=$from -v upto=$upto > "$W/want"
[ -n "$upto" ] && await has || tell "from $from to $upto: \"$(head -c 300 "$W/has")\", and not \"$(head -c 300 "$W/want")\""
result "a part that is begun at one width and ended at another is the text between"

# what is written meanwhile, and the bottom again
xdotool click 1
sleep 0.4
LAST=66
long -v first=61 | awk '{ printf "%s\r\n", $0 }' >&9
size 33
rows 33 $now $((base - now)) || tell "6 lines more in 33 columns: $(head -3 "$W/seen")"
wheel up 1
rows 33 $((now - 5)) $((base - now + 5)) || tell "and 5 rows up: $(head -3 "$W/seen")"
wheel down 3
rows 33 $((now + 10)) $((base - now - 10)) || tell "and 15 down: $(head -3 "$W/seen")"
xdotool key a
rows 33 $base 0 || tell "after a key: $(head -3 "$W/seen")"
printf '\033[?1049h\033[Hother' >&9
printf other > "$W/slice"
shows "$W/slice" block 297 432 33 24 || tell "the other screen, in 33 columns: $(head -3 "$W/seen")"
size 60
shows "$W/slice" block 540 432 60 24 || tell "the other screen: $(head -3 "$W/seen")"
printf '\033[?1049l' >&9
rows 60 $base 0 || tell "60 columns, given on the other screen: $(head -3 "$W/seen")"
quit || tell "it ends with $status"
exec 9>&-
[ "$(cat "$W/err")" = "0 pieces of the heap in use" ] || tell "$(head -3 "$W/err")"
result "scrolling, output, a key and a size on the other screen after that, and no memory is left"

# a bar of colour is cut, and stays one row high; what is above the window has it whole
printf '%s\r\n' one two > "$W/text"
printf '\033[44mbar\033[K\033[m\r\n\033[42mgreen%75s\033[m\r\nend' '' >> "$W/text"
runs "$W/text"
shows "$W/text" block 720 432 80 24 || tell "80 columns: $(head -3 "$W/seen")"
resize 30 24
# (the old picture, cut, has the bars as they should be: one more character is only
# in a new one)
printf s >&9
printf 'one\r\ntwo\r\n\033[44mbar\033[K\033[m\r\n\033[42mgreen%25s\033[m\r\nends' '' > "$W/slice"
shows "$W/slice" block 270 432 30 24 || tell "30 columns: $(head -3 "$W/seen")"
quit || tell "it ends with $status"
exec 9>&-
result "a bar of colour up to the edge is cut, and stays one row high"
fi

# ----------------------------------------------------------------------
# What is typed takes two rows, and has output above it that is wrapped too.  A
# shell goes up as many rows as it had before, and draws it again from there.
if [ "$PART" = shells ]; then
server main -screen 0 1400x900x24
export DISPLAY=":$number"
prompt='user@host:~/dir$ '
a=a123456789b123456789c123456789d123456789e123456789f123456789g1234
e=e123456789f123456789g123456789h123456789i123456789
for shell in bash fish; do
    command -v $shell > /dev/null || continue
    if [ $shell = bash ]; then
        set -- bash --noprofile --norc -i
    else
        printf 'function fish_prompt\n echo -n "%s"\nend\nset -g fish_greeting\nset -g fish_autosuggestion_enabled 0\n' 'user@host:~/dir\$ ' > "$W/home/prompt.fish"
        set -- fish --no-config --private -C "source '$W/home/prompt.fish'"
    fi
    term env -i PATH="$PATH" HOME="$HOME" TERM=xterm-256color LC_ALL=C.UTF-8 PS1="$prompt" HISTFILE= "$@"
    xdotool windowfocus "$id"
    xdotool windowsize "$id" 360 252
    clicked
    all() {     # is this all there is in the window?
        apart
        mouse 0 0
        xdotool mousedown 1
        mouse "$1" 13
        xdotool mouseup 1
        clicked
        "$D/clipside" ask PRIMARY UTF8_STRING "$W/has" > /dev/null
        awk '{ l[NR] = $0 } END { while (NR > 0 && l[NR] == "") NR--; for (k = 1; k <= NR; k++) print l[k] }' "$W/has" | cmp -s - "$W/want"
    }
    # The size is in the terminal only when its signal is on the way.  Then the shell
    # has nothing pending, and sleeps: it waits for the next key.
    shell_knows() {     # COLUMNS
        child=$(pgrep -P $show) || return 1
        [ "$(stty -F "/proc/$child/fd/0" size)" = "14 $1" ] || return 1
        awk '$1 == "State:" { asleep = $2 == "S" }
            ($1 == "SigPnd:" || $1 == "ShdPnd:") && $2 !~ /^0+$/ { pending = 1 }
            END { exit !(asleep && !pending) }' "/proc/$child/status"
    }
    echo "$prompt" | sed 's/ $//' > "$W/want"
    await all 40 || tell "$shell: at first \"$(cat "$W/has")\""
    xdotool type --delay 10 "echo $a"
    xdotool key Return
    printf '%secho %s\n%s\n%s\n' "$prompt" $a $a "${prompt% }" > "$W/want"
    await all 40 || tell "$shell: after the first \"$(cat "$W/has")\""
    typed="echo $e"
    xdotool type --delay 10 "$typed"
    for wide in 40 30 24 55 40; do
        xdotool windowsize "$id" $((wide * 9)) 252
        await shell_knows $wide        # and has drawn its line again, if it does
        xdotool type Z                 # fish draws the line again at the next key
        typed=${typed}Z
        printf '%secho %s\n%s\n%s%s\n' "$prompt" $a $a "$prompt" "$typed" > "$W/want"
        await all $wide || tell "$shell in $wide columns: \"$(cat "$W/has")\""
    done
    quit || tell "$shell: it ends with $status"
    result "$shell draws a command of several rows again where it was, at five widths, and the output above it is all there"
done
fi

# ----------------------------------------------------------------------
if [ "$PART" = rules ]; then
server main -screen 0 1400x900x24
export DISPLAY=":$number"
PROGRAM=jpterm-heap
awk 'BEGIN { for (n = 1; n <= 300; n++) printf "%sthis is line %d", (n > 1 ? "\r\n" : ""), n }' > "$W/words"
top() {         # is this the first row's text?
    echo "$1" > "$W/want"              # with its end, as the drag goes past it
    apart
    mouse 0 0
    xdotool mousedown 1
    mouse 70 0
    xdotool mouseup 1
    clicked
    await has || tell "$2: the first row is \"$(cat "$W/has")\", and not \"$1\""
}
clean_end() {   # does it end, and has it given all its memory back?
    quit || tell "$1: it ends with $status"
    exec 9>&-
    [ "$(cat "$W/err")" = "0 pieces of the heap in use" ] || tell "$1: $(head -3 "$W/err")"
}
arrows() { k=0; while [ $k -lt "$1" ]; do printf '\033%s' "$2"; k=$((k + 1)); done; }      # HOW MANY WHICH
runs "$W/words"
clicked
mouse 10 10
xdotool key shift+Prior
top "this is line 265" "Shift+Page Up"
printf '\033[?1049h\033[Hother' >&9     # from up there
sleep 0.2
top other "the other screen is shown at once"
wheel up 3
top other "the wheel on the other screen"
mouse 10 10
xdotool key shift+Prior shift+Next
printf '\033[?1049l' >&9
sleep 0.3                              # jpterm has read it
top "this is line 277" "back on the main screen"
sleep 0.1
# (with Shift a program gets ESC [ 5 ; 2 ~)
{ arrows 15 '[A'; printf '\033[5;2~\033[6;2~'; } | cmp -s - "$W/keys" || tell "the program got $(od -An -c "$W/keys")"
result "the other screen has no lines above it: its program gets five arrows for each notch of the wheel, and Shift with Page Up and Page Down"

wheel up 1
top "this is line 272" "the lines are still there"
printf '\033[2J' >&9
sleep 0.2
wheel up 200
top "this is line 1" "CSI 2 J leaves them"
printf '\033[3J' >&9
sleep 0.2
printf '\033[Hempty' >&9
sleep 0.3                              # and this
top empty "CSI 3 J"
wheel up 3
top empty "after CSI 3 J there are none"
{ printf '\033[2J\033[H'; awk 'BEGIN { for (n = 1; n <= 40; n++) printf "%snew %d", (n > 1 ? "\r\n" : ""), n }'; } >&9
sleep 0.2
wheel up 10
top "new 1" "and then the new ones"
printf '\033cagain' >&9
sleep 0.2
wheel up 3
top again "ESC c"
clean_end "after ESC c"
result "CSI 3 J and ESC c empty them, and CSI 2 J does not"

runs "$W/words"
wheel up 1
mouse 5 20
xdotool mousedown 1
sleep 0.1
wheel up 3
mouse 7 3
xdotool mouseup 1
clicked
awk 'BEGIN { printf " line 260\n"; for (n = 261; n < 292; n++) printf "this is line %d\n", n; printf "this " }' > "$W/want"
await has || tell "from line 292 to 260, with the wheel on the way: \"$(cat "$W/has")\""
xdotool key a
apart
mouse 5 2
xdotool mousedown 1
xdotool mousemove 300 700              # below the window, at the bottom: nothing
sleep 0.2
xdotool mouseup 1
clicked
xdotool windowmove "$id" 0 300
sleep 0.2
apart
xdotool mousemove 100 500 mousedown 1 mousemove 100 100
sleep 1
"$D/xside" picture "$id" "$W/1.ppm"
sleep 1
"$D/xside" picture "$id" "$W/2.ppm"
cmp -s "$W/1.ppm" "$W/2.ppm" && tell "held above the window nothing moves"
xdotool mouseup 1
"$D/clipside" ask PRIMARY UTF8_STRING "$W/has" > /dev/null
n=$(wc -l < "$W/has")
[ $n -ge 35 ] && [ $n -le 65 ] || tell "two seconds above the window took $n lines, and not about 50"
awk -v n=$n 'BEGIN { for (k = 288 - n; k < 288; k++) printf "this is line %d\n", k; printf "this is lin" }' | cmp -s - "$W/has" || tell "the part from there: $(head -2 "$W/has"; tail -1 "$W/has")"
"$D/xside" picture "$id" "$W/1.ppm"
sleep 0.3
"$D/clipside" ask PRIMARY UTF8_STRING "$W/has" > /dev/null      # it has been awake since
"$D/xside" picture "$id" "$W/2.ppm"
cmp -s "$W/1.ppm" "$W/2.ppm" || tell "it goes on after the button"
result "a part can be longer than the window: with the wheel while the button is held, or the mouse above the window, about 20 lines each second"

switches() { sed -n 's/^voluntary_ctxt_switches:[^0-9]*//p' "/proc/$show/status"; }
sleep 0.3
before=$(switches)
sleep 1.5
[ -n "$before" ] && [ "$(switches)" = "$before" ] || tell "awake $(($(switches) - before)) times"
clean_end "scrolled back"
result "scrolled back, with a part marked, it is not awake once, and no memory is left at the end"

# one line of 1 MB, by three clicks in a window of 24 rows
awk 'BEGIN { for (n = 1; n <= 105000; n++) printf "%09d ", n }' > "$W/long"
runs "$W/long"
all_read
mouse 10 10
xdotool click --repeat 3 --delay 40 1
{ sed 's/ *$//' "$W/long" | tr -d '\n'; echo; } > "$W/want"
await has || tell "a line of $(wc -c < "$W/want") bytes: $("$D/clipside" ask PRIMARY UTF8_STRING "$W/has"; wc -c < "$W/has") came"
clean_end "after a line of 1 MB"
result "three clicks take a line of 1 MB, nearly all of it above the window"

# How much memory: 1 MB, and none.  Every character has a colour of its own, so
# that a line takes about 1 KB.
colored() {     # FIRST LAST
    awk -v a=$1 -v b=$2 'BEGIN { for (n = a; n <= b; n++) { s = sprintf("this is line %d %060d", n, n); for (k = 1; k <= length(s); k++) printf "\033[%dm%s", 31 + k % 6, substr(s, k, 1); if (n < b) printf "\033[m\r\n" } }'
}
size() { awk '$1 == "Pss_Anon:" { print $2 }' "/proc/$show/smaps_rollup"; }
colored 1 3000 > "$W/many"
runs "$W/many" --back 1
small=$(size)
all_read
wheel up 250
mouse 13 0
xdotool click --repeat 2 --delay 40 1
"$D/clipside" ask PRIMARY UTF8_STRING "$W/has" > /dev/null
first=$(cat "$W/has")
kept=$((2977 - first))
[ $kept -gt 800 ] && [ $kept -lt 1300 ] || tell "1 MB holds $kept such lines"
# the oldest go while they are in view, and marked
{ printf '\r\n'; colored 3001 3500; } >&9
sleep 0.5
xdotool click --repeat 2 --delay 40 1
"$D/clipside" ask PRIMARY UTF8_STRING "$W/has" > /dev/null
then=$(cat "$W/has")
[ $((then - first)) -gt 350 ] && [ $((then - first)) -lt 650 ] || tell "line $first was the oldest, and after 500 more $then is"
now=$(size)
[ $((now - small)) -lt 200 ] || tell "it had $small KB, and with 500 lines more $now"
clean_end "with 1 MB"
runs "$W/words" --back 0
none=$(size)
xdotool key shift+Prior
wheel up 3
top "this is line 277" "with --back 0"
printf '\033[5;2~' | cmp -s - "$W/keys" || tell "with --back 0 the program gets $(od -An -c "$W/keys")"
clean_end "with --back 0"
[ $((small - none)) -gt 900 ] && [ $((small - none)) -lt 1300 ] || tell "1 MB for lines takes $((small - none)) KB"
result "--back 1 takes 1 MB and drops the oldest, also those in view; --back 0 keeps none, and the program gets the keys"
DISPLAY= ; export DISPLAY
for what in "" "-1" "x" "4097" "1.5" "3 3x"; do
    "$D/jpterm" --back "$what" true > "$W/said" 2>&1
    [ $? = 2 ] && grep -q '^jpterm: --back is for' "$W/said" || tell "--back \"$what\": $(cat "$W/said")"
done
"$D/jpterm" --back > "$W/said" 2>&1
[ $? = 2 ] || tell "--back alone: $(cat "$W/said")"
"$D/jpterm" --other > "$W/said" 2>&1
[ $? = 2 ] && grep -q '^usage: jpterm' "$W/said" || tell "--other: $(cat "$W/said")"
result "a size that is none, and an option that is none, are a message and status 2"
fi
exit 0

# window.sh - what term.sh and real.sh have in common, read after display.sh:
# jpterm in a window, its end, and whether the window shows what it should
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
. "$T/../gone.sh"
PALETTE=
window() { id=$(timeout 5 xdotool search --onlyvisible --class '^jpterm'); [ -n "$id" ] && [ "$(echo "$id" | wc -l)" = 1 ]; }
term() {        # COMMAND...: jpterm runs it; its process in $show, its window in $id
    : > "$W/err"
    env --default-signal=HUP,TERM "$D/${PROGRAM:-jpterm}" "$@" 2> "$W/err" &
    show=$!
    await window
}
ended() {       # STATUS: does it end, so, by itself?
    if gone $show; then
        wait $show
        status=$?
    else
        status="still running"
        kill -9 $show
        wait $show 2> /dev/null
    fi
    show=
    [ "$status" = "$1" ]
}
# clipside has the text of FILE, and gives it as HOW says; its process in $other,
# and what it says in $W/other, or $W/OUT.  (The file before goes first: with two
# busy cores the "ready" that is found could be the last one's.)
own() {         # FILE HOW [OUT]
    own_said="$W/${3:-other}"
    rm -f "$own_said"
    "$D/clipside" own "$1" "$2" > "$own_said" &
    other=$!
    await grep -q ready "$own_said"
}
# Another program takes a selection by COMMAND.  It may have it only when the
# command has ended, as with xsel and with a drag in xterm: until then the one
# before has it, and what is asked for may be that one's, or half of it.
new_owner() { owner=$("$D/clipside" owner $1) && [ "$owner" != 0 ] && [ "$owner" != "$owner_was" ]; }
takes() {       # SELECTION COMMAND...
    selection=$1
    shift
    owner_was=$("$D/clipside" owner $selection)
    "$@"
    await new_owner $selection
}
# Two clicks 250 ms apart or less are one double click, for jpterm and for xterm.  The
# server stamps them with its own clock, so that is the clock to wait by, and no longer
# than it takes: clicked after the last click, and apart before the next one.
clicked() { clicked_at=$("$D/xside" time 0); }
apart() { "$D/xside" after "$clicked_at" 250; }
over() {        # what a check that failed did not end
    [ -z "$show" ] || { kill -9 $show; wait $show; } 2> /dev/null
    show=
}
quit() { "$D/xside" quit "$id"; ended 0; }
# Does the window show what the model makes of FILE?  CURSOR is block, outline
# or bare; then the window's size, and what jpshow is told: a size, and others
# it got later.  PALETTE is what jpterm got with --palette, when it did.
shows() {       # FILE CURSOR WIDE HIGH JPSHOW'S...
    file=$1 cursor=$2 w=$3 h=$4
    shift 4
    "$D/jpshow" "$@" < "$file" > "$W/dump" && "$D/termscene" "$w" "$h" "$cursor" $PALETTE < "$W/dump" > "$W/scene" \
        || { echo "no scene of $file" > "$W/seen"; return 1; }
    k=0
    while :; do
        "$D/xside" picture "$id" "$W/seen.ppm" 2> /dev/null
        "$D/fontpaint" "$T/../../apps/jpterm/font" "$W/scene" "$W/seen.ppm" > "$W/seen" 2>&1 && return 0
        k=$((k + 1))
        [ $k -lt 30 ] || return 1
        sleep 0.1
    done
}

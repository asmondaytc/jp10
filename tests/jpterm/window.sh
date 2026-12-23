# window.sh - what term.sh and real.sh have in common, read after display.sh:
# jpterm in a window, its end, and whether the window shows what it should
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
window() { id=$(timeout 5 xdotool search --onlyvisible --class '^jpterm'); [ -n "$id" ] && [ "$(echo "$id" | wc -l)" = 1 ]; }
term() {        # COMMAND...: jpterm runs it; its process in $show, its window in $id
    : > "$W/err"
    env --default-signal=HUP,TERM "$D/${PROGRAM:-jpterm}" "$@" 2> "$W/err" &
    show=$!
    await window
}
ended() {       # STATUS: does it end, so, by itself?
    if await sh -c "! kill -0 $show 2> /dev/null"; then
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
over() {        # what a check that failed did not end
    [ -z "$show" ] || { kill -9 $show; wait $show; } 2> /dev/null
    show=
}
quit() { "$D/xside" quit "$id"; ended 0; }
# Does the window show what the model makes of FILE?  CURSOR is block, outline
# or bare; then the window's size, and what jpshow is told: a size, and others
# it got later
shows() {       # FILE CURSOR WIDE HIGH JPSHOW'S...
    file=$1 cursor=$2 w=$3 h=$4
    shift 4
    "$D/jpshow" "$@" < "$file" > "$W/dump" && "$D/termscene" "$w" "$h" "$cursor" < "$W/dump" > "$W/scene" \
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

#!/bin/sh
# counts.sh - what a program opened in SDL and closed again (stage 10)
#
#   sh tests/sdl/counts.sh FILE C_FILE
#
# Both are what sdlcount.so (tests/tools/sdlcount.c) wrote: FILE for the
# program, C_FILE for a C program that only opens a window and a sound
# device.  Everything made must be destroyed, a window and a sound device
# must have been made, SDL_Quit called once, and no more pieces of SDL's
# memory left than C leaves.  Exit status 1 if not.
[ -n "$1" ] && [ -n "$2" ] || { echo "usage: sh tests/sdl/counts.sh FILE C_FILE" >&2; exit 2; }
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
[ -s "$1" ] && [ -s "$2" ] || { echo "nothing was counted"; exit 1; }
awk '
    NR == FNR { if ($1 == "pieces") c = $2; next }
    $1 == "quit" { quit = $2; next }
    $1 == "pieces" { mine = $2; next }
    { made[$1] = $2; if ($2 != $3) bad = bad $1 ": " $2 " made, " $3 " destroyed; " }
    END {
        if (made["window"] < 1 || made["audio"] < 1) bad = bad "no window or no sound device; "
        if (quit != 1) bad = bad "SDL_Quit called " quit + 0 " times; "
        if (mine != c) bad = bad mine " pieces of memory left, and C leaves " c "; "
        if (bad != "") { print bad; exit 1 }
        print "what it opened in SDL is closed, and SDL keeps the " c " pieces of memory it keeps for C"
    }' "$2" "$1"

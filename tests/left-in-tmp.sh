#!/bin/sh
# left-in-tmp.sh - did a run of the tests leave something in /tmp?
#
#   sh tests/left-in-tmp.sh list [FOLDER]             what is there now
#   sh tests/left-in-tmp.sh watch LIST OURS PID [FOLDER]
#                                                     while PID runs: what another
#                                                     program writes goes in LIST
#   sh tests/left-in-tmp.sh new LIST OURS [FOLDER]    what is there and not in LIST
#
# FOLDER is /tmp if not said.  /tmp may be a RAM disk, so what the tests
# write goes to TMPDIR, tests/out/tmp, which OURS names.  X servers and
# their sockets have to be in /tmp, and go when they end.
#
# Everything new counts, but for what is another user's, and what a program
# uses that is still running and has another TMPDIR, so is not of this run.
# So "watch" looks every second while the tests run, as whose a file is can
# only be seen while a program uses it.  What another program made and left
# within a second still counts.  New things have ten seconds to go
# (LEFT_SECONDS).
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
export LC_ALL=C
list() {
    for d in "$1" "$1/.X11-unix" "$1/tmux-$(id -u)"; do
        ls -A "$d" 2> /dev/null | sed "s|^|$d/|"
    done
}
# The programs that use PATH: by a lock with their number, a file or folder
# they have open, a socket, or a command or environment that names it (gcc's)
users() {        # (cat: a lock may go at any time, and the shell's < would say so)
    lock=
    case $1 in
        "$F"/.X11-unix/X*) lock="$F/.X${1##*/X}-lock" ;;
        "$F"/.X*-lock) lock=$1 ;;
    esac
    [ -z "$lock" ] || cat "$lock" 2> /dev/null | tr -d ' \n' | sed 's/$/\n/'
    socket=$(awk -v p="$1" '$8 == p { print $7; exit }' /proc/net/unix)
    find /proc/[0-9]*/fd /proc/[0-9]*/cwd -maxdepth 1 \
        \( -lname "$1" -o -lname "$1/*" -o -lname "socket:\\[${socket:-none}\\]" \) 2> /dev/null | cut -d/ -f3
    # (the name comes by a pipe, so that this grep is not one of them)
    printf '%s\n' "$1" | grep -lsFf - /proc/[0-9]*/environ /proc/[0-9]*/cmdline | cut -d/ -f3
}
anothers() {        # PATH: does a program use it, and none of this run?
    found=1
    for pid in $(users "$1" | sort -u); do
        [ -d "/proc/$pid" ] || continue
        if cat "/proc/$pid/environ" 2> /dev/null | tr '\0' '\n' | grep -qxF "TMPDIR=$OURS"; then return 1; fi
        found=0
    done
    return $found
}
case $1 in
    list) list "${2:-/tmp}" ;;
    watch)
        OURS=$3
        F=${5:-/tmp}
        seen=                          # each is looked at five times at most
        while [ -f "$2" ] && cat "/proc/$4/status" 2> /dev/null | grep -q '^State:[^A-Z]*[^ZX[:space:]] '; do
            for p in $(list "$F" | grep -vxFf "$2"); do
                [ "$(printf '%s' "$seen" | grep -cxF -- "$p")" -lt 5 ] || continue
                seen="$seen$p
"
                if anothers "$p"; then echo "$p" >> "$2"; fi
            done
            sleep 1
        done
        ;;
    new)
        [ -f "$2" ] || { echo "left-in-tmp.sh: there is no list $2"; exit 2; }
        OURS=$3
        F=${4:-/tmp}
        k=0
        while :; do
            left=$(list "$F" | grep -vxFf "$2" | while IFS= read -r p; do
                [ -n "$(find "$p" -maxdepth 0 -user "$(id -u)" 2> /dev/null)" ] || continue
                anothers "$p" || echo "$p"
            done)
            k=$((k + 1))
            [ -n "$left" ] && [ $k -lt "${LEFT_SECONDS:-10}" ] || break
            sleep 1
        done
        [ -z "$left" ] || printf '%s\n' "$left"
        ;;
    *) echo "usage: left-in-tmp.sh list [FOLDER] | watch LIST OURS PID [FOLDER] | new LIST OURS [FOLDER]"; exit 2 ;;
esac

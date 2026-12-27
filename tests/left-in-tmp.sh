#!/bin/sh
# left-in-tmp.sh - did a run of the tests leave something in /tmp?
#
#   sh tests/left-in-tmp.sh list [FOLDER]             what is there now
#   sh tests/left-in-tmp.sh watch LIST OURS PID [FOLDER]
#                                                     while PID runs: what another
#                                                     program uses goes in LIST, and
#                                                     what this run uses in LIST.ours
#   sh tests/left-in-tmp.sh new LIST OURS [FOLDER]    what is there and not in LIST
#   sh tests/left-in-tmp.sh names ALLOWED FILE...     lines that name /tmp itself
#
# FOLDER is /tmp if not said.  /tmp may be a RAM disk, so what the tests
# write goes to TMPDIR, tests/out/tmp, which OURS names.  X servers and
# their sockets have to be in /tmp, and go when they end.
#
# "new" prints a path alone if this run left it: it has a name that our tools
# make (below), or a program of this run was seen using it.  Anything else new
# comes after "note: ", as another program may have made it, and is no mistake.
# What another user has, or a running program with another TMPDIR uses, is
# passed over.  "watch" looks every second while the tests run, as whose a file
# is can only be seen while a program uses it.  New things have ten seconds to
# go (LEFT_SECONDS).
#
# So a test that writes /tmp/x by name, within a second, would be a note only.
# "names" finds that in the scripts: each line that names /tmp, but for
# comments and those that ALLOWED has, as FILE|TEXT (the TEXT is in the line).
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
export LC_ALL=C
# find, once more when it crashes: GNU find 4.11.0 now and then aborts in /proc
# while programs start and end.  After three crashes it says so, and that is a
# mistake for "new"; "watch" keeps it in LIST.err, and "new" says it.
sure_find() {
    crashes=0
    while :; do
        # (the braces: the shell itself says "Aborted")
        { find_said=$(find "$@"); } 2> /dev/null
        find_status=$?
        [ $find_status -ge 128 ] || break
        crashes=$((crashes + 1))
        if [ $crashes = 3 ]; then
            echo "left-in-tmp.sh: find crashed three times (status $find_status), so who uses what is not known" >&2
            return 1
        fi
    done
    [ -z "$find_said" ] || printf '%s\n' "$find_said"
}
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
    sure_find /proc/[0-9]*/fd /proc/[0-9]*/cwd -maxdepth 1 \
        \( -lname "$1" -o -lname "$1/*" -o -lname "socket:\\[${socket:-none}\\]" \) | cut -d/ -f3
    # (the name comes by a pipe, so that this grep is not one of them)
    printf '%s\n' "$1" | grep -lsFf - /proc/[0-9]*/environ /proc/[0-9]*/cmdline | cut -d/ -f3
}
our_name() {        # PATH: jp10's folders, gcc's files, mktemp's, the tests', an X server's
    case ${1##*/} in
        jp10-*|cc??????|cc??????.*|tmp.??????????|jpscreen-??????|.X*-lock) return 0 ;;
    esac
    case $1 in */.X11-unix/X*) return 0 ;; esac
    return 1
}
whose() {           # PATH: 0, another program uses it; 1, no one; 2, this run does
    found=1
    for pid in $(users "$1" | sort -u); do
        [ -d "/proc/$pid" ] || continue
        if cat "/proc/$pid/environ" 2> /dev/null | tr '\0' '\n' | grep -qxF "TMPDIR=$OURS"; then return 2; fi
        found=0
    done
    return $found
}
case $1 in
    list) list "${2:-/tmp}" ;;
    watch)
        [ -n "$2" ] && [ -n "$3" ] && [ -n "$4" ] || exec sh "$0"
        OURS=$3
        F=${5:-/tmp}
        rm -f "$2.err"
        seen=                          # each is looked at five times at most
        while [ -f "$2" ] && cat "/proc/$4/status" 2> /dev/null | grep -q '^State:[^A-Z]*[^ZX[:space:]] '; do
            for p in $(list "$F" | grep -vxFf "$2"); do
                [ "$(printf '%s' "$seen" | grep -cxF -- "$p")" -lt 5 ] || continue
                seen="$seen$p
"
                whose "$p" 2>> "$2.err"
                case $? in
                    0) echo "$p" >> "$2" ;;
                    2) echo "$p" >> "$2.ours" ;;
                esac
            done
            sleep 1
        done
        ;;
    new)
        [ -n "$2" ] && [ -n "$3" ] || exec sh "$0"
        [ -f "$2" ] || { echo "left-in-tmp.sh: there is no list $2"; exit 2; }
        OURS=$3
        F=${4:-/tmp}
        k=0
        while :; do
            left=$(list "$F" | grep -vxFf "$2" | while IFS= read -r p; do
                [ -n "$(sure_find "$p" -maxdepth 0 -user "$(id -u)")" ] || continue
                whose "$p"
                case $? in
                    0) continue ;;
                    2) echo "$p"; continue ;;
                esac
                if our_name "$p" || grep -qxF -- "$p" "$2.ours" 2> /dev/null; then echo "$p"; else echo "note: $p"; fi
            done)
            k=$((k + 1))
            printf '%s\n' "$left" | grep -qv '^note: \|^$' && [ $k -lt "${LEFT_SECONDS:-10}" ] || break
            sleep 1
        done
        [ -z "$left" ] || printf '%s\n' "$left"
        cat "$2.err" 2> /dev/null
        ;;
    names)
        [ -n "$2" ] || exec sh "$0"
        allowed=$2
        shift 2
        # (not $D/tmp, "$D"/tmp or x/tmp: another folder's.  A comment is a line
        # that starts with # or *, or what follows a # after a space.)
        names="(^|[^]A-Za-z0-9_}\"'./*)])/tmp([^A-Za-z0-9_]|\$)|(^|[^A-Za-z0-9_})])[\"']/tmp([^A-Za-z0-9_]|\$)"
        grep -nE "$names" /dev/null "$@" \
            | while IFS= read -r l; do
            file=${l%%:*}
            text=${l#*:*:}
            code=$(printf '%s\n' "$text" | sed 's/^[[:space:]]*[#*].*//; s/[[:space:]]#[[:space:]].*//; s|/\*.*\*/||')
            printf '%s\n' "$code" | grep -qE "$names" || continue
            while IFS='|' read -r f t; do
                [ "$f" = "$file" ] || continue
                case $code in *"$t"*) continue 2 ;; esac
            done < "$allowed"
            printf '%s\n' "$l"
        done
        ;;
    *) echo "usage: left-in-tmp.sh list [FOLDER] | watch LIST OURS PID [FOLDER] | new LIST OURS [FOLDER] | names ALLOWED FILE..."; exit 2 ;;
esac

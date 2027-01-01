#!/bin/sh
# self/part.sh - one part of the gate, or one build before the parts, with a limit on its time
#
#   sh self/part.sh FOLDER SCRIPT K N        part K of N of self/SCRIPT.sh, for self/test.sh
#   sh self/part.sh build COMMAND...         a build: its status is that of COMMAND
#
# What a part says goes to FOLDER/SCRIPT.K.log, and its status to FOLDER/SCRIPT.K.status.
# A SCRIPT with a / in it is a file of its own (self/ftest.sh gives one that never ends).
#
# A part has 1,200 seconds and a build 120, or both JP10_PART_LIMIT.  One that has not ended by
# then is stopped: it says FAIL, and its status is 124, or 137 when it was deaf to TERM.
# Without this the whole gate would wait for it, for ever and without a word.  What it started
# is stopped with it, also in a group or a session of its own: each has the mark of its part in
# GATE_PART, in its environment.  A mark is of one run alone, as other gates and self/broken.sh
# may run the same part at the same time; and one inside another (self/ftest.sh runs
# self/broken.sh) has the marks of both.  Only a program with an empty environment and a session
# of its own is not found.  The same goes when the gate itself is stopped, by Ctrl+C too.

cd "$(dirname "$0")/.." || exit 2
limit=${JP10_PART_LIMIT:-1200}

# What still runs of this part is killed, until there is nothing more.
left() {
    rounds=0
    while [ $rounds -lt 20 ]; do
        found=$(grep -lzF "<$mark>" /proc/[0-9]*/environ 2> /dev/null | cut -d/ -f3)
        [ -n "$found" ] || return 0
        for id in $found; do        # (looked at again, as its number may be another's by now)
            [ -O "/proc/$id" ] && grep -qzF "<$mark>" "/proc/$id/environ" 2> /dev/null && kill -KILL "$id" 2> /dev/null
        done
        rounds=$((rounds + 1))
        sleep 0.1
    done
}
# limited WHAT COMMAND...: its status.  (In the background, so that a signal to this script
# is heard at once; and there a shell has INT and QUIT ignored, which the tests must not have.
# By its whole name, as self/broken.sh puts a timeout of its own before it.)
limited() {
    what=$1
    shift
    GATE_PART="${GATE_PART:-}<$mark>" env --default-signal=INT,QUIT /usr/bin/timeout -k 10 "$limit" "$@" &
    running=$!
    trap 'kill $running 2> /dev/null; wait $running; left; exit 143' HUP INT TERM
    wait $running
    status=$?
    trap - HUP INT TERM
    case $status in 124|137)
        echo "FAIL $what did not end in $limit seconds, and was stopped"
        left ;;
    esac
    return $status
}

if [ "${1:-}" = build ]; then
    shift
    limit=${JP10_PART_LIMIT:-120}
    mark=build.$$.$(date +%s%N)
    limited "$*" "$@"
    exit
fi
[ $# = 4 ] || { sed -n '2,/^$/s/^# \{0,1\}//p' self/part.sh >&2; exit 2; }
case $2 in */*) script=$2 ;; *) script=self/$2.sh ;; esac
name=$(basename "$2")
mark=$(cd "$1" && pwd)/$name.$3
export JP10_PART="$3 $4"
limited "$script, part $3 of $4," sh "$script" > "$1/$name.$3.log" 2>&1
echo $? > "$1/$name.$3.status"

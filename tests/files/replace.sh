#!/bin/sh
# replace.sh - file_replace never loses a file (stage 11).
#
#   sh tests/files/replace.sh DIR FILEOPS STOPAT
#
# FILEOPS is tests/files/fileops, built already, and STOPAT tests/tools/
# stopat, which stops a program, or fails it, at any one of its system calls.
# Works in DIR, made afresh.  Prints "pass WHAT", or "FAIL WHAT" and details.
[ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ] || { echo "usage: sh tests/files/replace.sh DIR FILEOPS STOPAT" >&2; exit 2; }
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
DIR=$1
FILEOPS=$2
STOPAT=$3
rm -rf "$DIR"
mkdir -p "$DIR/in" || exit 1
cd "$DIR" || exit 1
umask 022

pass() { echo "pass files: $1"; }
fail() { echo "FAIL files: $1"; shift; printf '%s\n' "$@" | sed 's/^/      /'; }
verdict() { if [ -z "$wrong" ]; then pass "$1"; else fail "$1" "$wrong"; fi; }

printf 'the old text\n' > old
awk 'BEGIN { for (i = 0; i < 3000; i++) print i, "the new text" }' > new
: > empty
# afresh: in/real is the old file, rw-r-----, and in/link leads to it
afresh() {
    rm -rf in/* in/.jp10-*
    cp old in/real
    chmod 640 in/real
    ln -s real in/link
}
left_over() { find in -name '.jp10-*'; }
mode() { stat -c %a "$1"; }

# --- when nothing goes wrong
wrong=""
for from in new empty new; do
    afresh
    got=$("$FILEOPS" replace $from in/link 2>&1)
    [ "$got" = "replaced
pieces left 0" ] || wrong="$wrong $from: $got;"
    cmp -s $from in/real || wrong="$wrong $from: the file is not what was saved;"
    [ "$(readlink in/link)" = real ] || wrong="$wrong the link is no longer one;"
    [ "$(mode in/real)" = 640 ] || wrong="$wrong permissions $(mode in/real), not 640;"
    [ -z "$(left_over)" ] || wrong="$wrong left behind: $(left_over);"
done
verdict "file_replace writes the file a link leads to, keeps its permissions, and leaves nothing behind"

wrong=""
afresh
ln in/real in/second
"$FILEOPS" replace new in/real > /dev/null 2>&1
cmp -s in/second old && cmp -s in/real new || wrong="the second name does not hold the old text"
(cd in && "$FILEOPS" replace ../new made > /dev/null 2>&1)
cmp -s in/made new && [ "$(mode in/made)" = 644 ] || wrong="$wrong a new file: $(mode in/made)"
ln -s "$PWD/in/far" in/dangling
"$FILEOPS" replace new in/dangling > /dev/null 2>&1
cmp -s in/far new && [ -L in/dangling ] || wrong="$wrong a link to nothing yet"
verdict "file_replace makes a file that is not there, also through a link; another name keeps the old text"

# --- what it refuses, and leaves alone
refuses() {     # PATH WORDS
    got=$(timeout 10 "$FILEOPS" replace new "$1" 2>&1)
    [ "$got" = "error $2" ] || wrong="$wrong $1: $got, not $2;"
    [ -z "$(left_over)" ] || wrong="$wrong $1 left behind: $(left_over);"
}
wrong=""
afresh
ln -s circle in/circle
mkdir in/folder
mkfifo in/pipe
long=$(printf '%0300d' 0)
refuses in/circle "Too many levels of symbolic links"
refuses in/folder "Is a directory"
refuses in/pipe "Invalid argument"
refuses /dev/full "Invalid argument"
refuses in/none/file "No such file or directory"
refuses in/real/file "Not a directory"
refuses "in/$long" "File name too long"
[ "$(ls -A in | tr '\n' ' ')" = "circle folder link pipe real " ] || wrong="$wrong in holds $(ls -A in | tr '\n' ' ');"
verdict "file_replace refuses a loop of links, a folder, a pipe, a device and paths that lead nowhere"

if [ "$(id -u)" != 0 ]; then
    wrong=""
    afresh
    chmod 440 in/real
    refuses in/link "Permission denied"
    chmod 640 in/real
    chmod 555 in
    refuses in/link "Permission denied"
    refuses in/made "Permission denied"
    chmod 755 in
    cmp -s in/real old || wrong="$wrong the old file is not what it was"
    verdict "file_replace refuses a file that is read-only, and a folder nothing can be written in"
else
    echo "skip"
fi

# --- a disk that fills up in the middle: a limit of 8 KB, in a file of 58 KB
wrong=""
afresh
got=$( (trap '' XFSZ; ulimit -f 16; exec "$FILEOPS" replace new in/link) 2>&1)
[ "$got" = "error File too large" ] || wrong="$got;"
cmp -s in/real old || wrong="$wrong the old file is not what it was;"
[ -z "$(left_over)" ] || wrong="$wrong left behind: $(left_over)"
verdict "file_replace with room for only a part of the file: the old one is there, and nothing else"

# --- stopped, or failed, at each system call
afresh
"$STOPAT" count "$FILEOPS" replace new in/link > out 2> err
calls=$(sed -n 's/^call -1 of \([0-9]*\), status 0$/\1/p' err)
if [ "${calls:-0}" -lt 25 ]; then
    fail "file_replace makes the calls it should" "$(cat err)"
    exit 0
fi

wrong=""
olds=0
news=0
k=1
while [ $k -le "$calls" ]; do
    afresh
    "$STOPAT" kill $k "$FILEOPS" replace new in/link > out 2> err
    if cmp -s in/real old; then
        olds=$((olds + 1))
        [ $news = 0 ] || wrong="$wrong $k: the old file, after the new one;"
    elif cmp -s in/real new; then
        news=$((news + 1))
    else
        wrong="$wrong killed at call $k: neither the old file nor the new one;"
    fi
    [ "$(mode in/real)" = 640 ] && [ -L in/link ] || wrong="$wrong $k: the permissions or the link;"
    [ "$(left_over | wc -l)" -le 1 ] || wrong="$wrong $k: left behind $(left_over);"
    [ "$("$FILEOPS" replace new in/link 2> /dev/null)" = replaced ] || wrong="$wrong $k: not saved after it;"
    k=$((k + 1))
done
[ $olds -ge 15 ] && [ $news -ge 3 ] || wrong="$wrong $olds times the old, $news times the new;"
verdict "file_replace killed at each of its $calls system calls: the old file whole $olds times, the new one $news times"

for e in 5 28; do       # EIO, ENOSPC
    wrong=""
    said=0
    k=1
    while [ $k -le "$calls" ]; do
        afresh
        "$STOPAT" fail $k $e "$FILEOPS" replace new in/link > out 2> err
        number=$(sed -n 's/^call \([-0-9]*\) of .*/\1/p' err)
        if cmp -s in/real new; then
            # 93, fchown: the group has what everybody has
            [ "$(mode in/real)" = 640 ] || { [ "$number" = 93 ] && [ "$(mode in/real)" = 600 ]; } \
                || wrong="$wrong $k ($number): permissions $(mode in/real);"
            grep -q '^error' out && wrong="$wrong $k ($number): saved, and it says $(cat out);"
        elif cmp -s in/real old; then
            grep -q '^replaced' out && wrong="$wrong $k ($number): not saved, and it does not say so;"
            said=$((said + 1))
            [ "$(mode in/real)" = 640 ] || wrong="$wrong $k ($number): the old permissions;"
        else
            wrong="$wrong $k ($number): neither the old file nor the new one;"
        fi
        [ -L in/link ] || wrong="$wrong $k ($number): the link is gone;"
        [ -z "$(left_over)" ] || wrong="$wrong $k ($number): left behind $(left_over);"
        k=$((k + 1))
    done
    [ $said -ge 10 ] || wrong="$wrong only $said failures said;"
    verdict "file_replace with each of its calls failing in turn (errno $e): saved, or the old file and an error, and nothing left behind"
done

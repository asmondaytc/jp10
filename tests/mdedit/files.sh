#!/bin/sh
# files.sh - the editor's file: opened, checked, saved (stage 11).
#
#   sh tests/mdedit/files.sh DIR FILERUN UTF8AGREE
#
# FILERUN is tests/mdedit/filerun, built already, and UTF8AGREE is
# tests/tools/utf8agree.  Works in DIR, made afresh.  Prints "pass WHAT", or
# "FAIL WHAT" and details.  (That a save never loses the old file is held by
# tests/files/replace.sh: doc_save is file_replace.)
[ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ] || { echo "usage: sh tests/mdedit/files.sh DIR FILERUN UTF8AGREE" >&2; exit 2; }
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
DIR=$1
FILERUN=$2
UTF8=$3
rm -rf "$DIR"
mkdir -p "$DIR" || exit 1
cd "$DIR" || exit 1
verdict() {
    if [ -z "$wrong" ]; then
        echo "pass mdfile: $1"
    else
        echo "FAIL mdfile: $1"
        printf '%s\n' "$wrong" | sed 's/^/      /'
    fi
}

wrong=""
: > empty
printf 'no new line at the end' > noend
printf 'a\r\nb\r\n' > crlf
printf '\357\273\277# mark\n' > mark
printf '\303\251 \360\237\230\200 \342\202\254\n' > wide
awk 'BEGIN { for (i = 0; i < 40000; i++) print "line", i, "of **many**" }' > long
for f in empty noend crlf mark wide long; do
    cp $f $f.was
    got=$("$FILERUN" again $f 2>&1)
    [ "$got" = "saved $(($(wc -c < $f.was)))
pieces left 0" ] && cmp -s $f $f.was || wrong="$wrong $f: $got;"
done
verdict "opened and saved, a file is the same to the byte: empty, no new line at its end, CR LF, a byte order mark, and 700 KB"

wrong=""
refused() {     # FILE WORDS
    [ -f "$1" ] && cp "$1" was
    got=$(timeout 10 "$FILERUN" again "$1" 2>&1)
    [ "$got" = "error $2
pieces left 0" ] || wrong="$wrong $1: $got;"
    [ ! -f "$1" ] || cmp -s "$1" was || wrong="$wrong $1 was changed;"
}
printf 'caf\351\n' > latin
printf 'a\0b\n' > zero
truncate -s 67108865 big
mkfifo pipe
mkdir folder
refused latin "Not UTF-8 text"
refused zero "Not UTF-8 text"
refused big "Over 64 MB"
refused pipe "Invalid argument"
refused folder "Is a directory"
refused none "No such file or directory"
[ ! -e none ] || wrong="$wrong none was made;"
rm -f big was
verdict "what cannot be edited is refused and left alone: not UTF-8, a zero byte, over 64 MB, a pipe, a folder, nothing"

"$UTF8" write records want
"$FILERUN" good records 2> /dev/null > got
wrong=""
cmp -s want got && [ "$(wc -c < want)" -gt 400000 ] || wrong="the first difference: record $(cmp want got | sed 's/.*byte \([0-9]*\).*/\1/')"
verdict "what is UTF-8 agrees with Unicode's table on $(($(wc -c < want) - 1)) records of 4 bytes, every edge of it"

wrong=""
other() {       # WHAT ANSWER: runs WHAT while the file is open
    printf 'the text\n' > doc
    mkfifo go
    "$FILERUN" changed doc < go > got 2> err &
    exec 3> go
    # it has opened the file when it waits for a line
    n=0
    until grep -q pipe_read "/proc/$!/wchan" 2> /dev/null || [ $n -ge 40 ]; do sleep 0.02; n=$((n + 1)); done
    eval "$1"
    echo >&3
    exec 3>&-
    wait $!
    rm -f go
    [ "$(cat got)" = "$2" ] && [ "$(cat err)" = "pieces left 0" ] || wrong="$wrong $1: $(cat got err), not $2;"
}
other ":" 0
other "chmod 600 doc" 0
other "cat doc > nothing" 0
other "echo more >> doc" 1
other "printf 'the TEXT\n' > doc" 1
other "cp doc new; mv new doc" 1
other "touch -d '1 second ago' doc" 1
other "rm doc" 0
verdict "another program's change is seen: longer, the same length, another file in its place; not its permissions, or that it is gone"

wrong=""
printf 'x\n' > "a b.md"
got=$("$FILERUN" save "a b.md" folder/new.md 2>&1)
[ "$got" = "new.md, changed 0
pieces left 0" ] && cmp -s "a b.md" folder/new.md || wrong="$got"
got=$("$FILERUN" save "a b.md" none/new.md 2>&1)
[ "$got" = "error No such file or directory
pieces left 0" ] || wrong="$wrong $got"
verdict "saved under another name, that is its name from then on"

got=$("$FILERUN" twice "a b.md" 2>&1)
wrong=""
[ "$got" = "changed 0
changed 0
pieces left 0" ] && [ "$(cat "a b.md")" = x ] || wrong="$got"
verdict "saved again and again, it is not taken for another program's change"

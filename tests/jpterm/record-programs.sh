#!/bin/sh
# record-programs.sh - what bash, less and vi send to a terminal
#
#   sh tests/jpterm/record-programs.sh [FOLDER]
#
# Writes bash.rec, less.rec and vi.rec to FOLDER, or to
# tests/jpterm/recorded.  tests/tools/ptyrun is the terminal: 24 rows, 80
# columns, xterm-256color, and it answers no question.  The keys pressed are
# in tests/jpterm/recorded/NAME.keys.  Needed again only when those change;
# the tests use the files.
#
# Nobody's own files are read or written.  Each program gets a home folder
# made for this and removed after it, no variables but those below, and no
# network.  bash reads no startup file and keeps no history (the first line
# typed unsets HISTFILE); vi reads no settings and writes no viminfo; less
# keeps no history.
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
T=$(cd "$(dirname "$0")" && pwd)
to=${1:-$T/recorded}
to=$(cd "$to" && pwd) || exit 1
W=$(mktemp -d) || exit 1
trap 'rm -rf "$W"' EXIT
trap 'exit 1' HUP INT TERM
cp "$T/../tools/ptyrun" "$W/ptyrun" || exit 1
bad=0
for name in bash less vi; do
    H=$W/home
    mkdir "$H" "$H/things" || exit 1
    : > "$H/things/apple"; : > "$H/things/apricot"; : > "$H/things/a long name"
    ln -s apple "$H/things/link"
    {
        echo '/* sample.c: a little of everything */'
        echo '#include <stdio.h>'
        echo
        echo 'int main(void)'
        echo '{'
        k=1
        while [ $k -le 60 ]; do
            printf '\tprintf("line %d\\n");\n' $k
            k=$((k + 1))
        done
        echo '    /* a line longer than the window is wide, so that it goes on in the next row of it, and a little more */'
        echo '    /* žluťoučký kůň, naïve, 10 €, ┌─┐ */'
        echo '    return 0;'
        echo '}'
    } > "$H/sample.c"
    case $name in
        bash) set -- /usr/bin/bash --norc --noprofile ;;
        less) set -- /usr/bin/less -M sample.c ;;
        vi) set -- /usr/bin/vi -u NONE -i NONE -n sample.c ;;
    esac
    (cd "$H" && exec env -i HOME="$H" SHELL=/bin/sh PATH=/usr/bin:/bin TERM=xterm-256color LANG=C.UTF-8 LESSHISTFILE=- PS1='bash-5.3$ ' \
        unshare -c -n "$W/ptyrun" "$to/$name.rec" "$T/recorded/$name.keys" "$@") > "$W/said" 2>&1
    if [ $? != 0 ] || ! grep -q '^status 0$' "$W/said"; then
        echo "record-programs: $name: $(cat "$W/said")" >&2
        bad=1
    fi
    # what it left behind, and whether the recording names the folder
    left=$(cd "$H" && find . -name '.?*' -print)
    [ -z "$left" ] || { echo "record-programs: $name left $left" >&2; bad=1; }
    ! grep -q -a -F "$W" "$to/$name.rec" || { echo "record-programs: $name.rec names $W" >&2; bad=1; }
    rm -rf "$H"
done
exit $bad

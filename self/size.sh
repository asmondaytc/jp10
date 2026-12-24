#!/bin/sh
# self/size.sh - lines, words and characters of a parser, comments left out.
#
#   sh self/size.sh
#   sh self/size.sh self/parse.j10 self/cparse/parse.c
#   sh self/size.sh 06b5911:self/parse.j10 6a038b2:self/parse.j10 self/cparse/parse.c
#
# One method for a .j10 file and a .c file.  A comment is removed, and a
# blank line that remains is dropped.  Each line that remains keeps its
# indentation, and the count of characters includes one newline after it.
# A word is text separated by spaces.  An argument REV:PATH is that file
# as the commit REV stored it.  With no arguments, the current parser and
# the C parser are measured.

cd "$(dirname "$0")/.." || exit 2

if [ "$#" -eq 0 ]; then
    set -- self/parse.j10 self/cparse/parse.c
fi

# The bytes of one file on standard input, and its three counts.  The C
# locale reads bytes, so a character is a byte that does not continue one
# (UTF-8's 128 to 191), whatever awk this is.
count() {
    LC_ALL=C awk -v kind="$1" '
        # A line of JP10 up to its comment.  A # inside a text is not one.
        function jp10(s,    i, n, c, quote) {
            if (!index(s, "#")) return s
            n = length(s)
            for (i = 1; i <= n; i++) {
                c = substr(s, i, 1)
                if (quote) {
                    if (c == "\\") i++
                    else if (c == "\"") quote = 0
                } else if (c == "\"") {
                    quote = 1
                } else if (c == "#") {
                    s = substr(s, 1, i - 1)
                    sub(/[ \t]+$/, "", s)
                    return s
                }
            }
            return s
        }
        function add(s) {
            if (s !~ /[^ \t\r\f\v]/) return
            lines++
            words += split(s, part, /[ \t\r\f\v]+/)
            if (s ~ /^[ \t\r\f\v]/) words--
            if (s ~ /[ \t\r\f\v]$/) words--
            gsub(/[\200-\277]/, "", s)
            chars += length(s) + 1
        }
        kind != "c" { add(jp10($0)); next }
        # C: a comment that goes over lines joins what is before and after it.
        {
            s = $0
            while (1) {
                if (inside) {
                    at = index(s, "*/")
                    if (!at) next
                    s = substr(s, at + 2)
                    inside = 0
                }
                at = index(s, "/*")
                if (!at) break
                held = held substr(s, 1, at - 1)
                s = substr(s, at + 2)
                inside = 1
            }
            s = held s
            held = ""
            at = index(s, "//")
            if (at) s = substr(s, 1, at - 1)
            add(s)
        }
        END { printf "lines %d  words %d  chars %d\n", lines, words, chars }
    '
}

for spec in "$@"; do
    case $spec in
        *.c) kind=c ;;
        *) kind=j10 ;;
    esac
    case $spec in
        /*) rev= ;;
        *:*) rev=1 ;;
        *) rev= ;;
    esac
    if [ -n "$rev" ]; then
        git cat-file -e "$spec" || exit 1
        counts=$(git show "$spec" | count $kind)
    else
        [ -f "$spec" ] || { echo "size.sh: there is no file $spec" >&2; exit 1; }
        counts=$(count $kind < "$spec")
    fi
    echo "$spec  $counts"
done

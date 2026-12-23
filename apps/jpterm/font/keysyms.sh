#!/bin/sh
# keysyms.sh - xsyms.j10, from X's own header (stage 12)
#
#   sh keysyms.sh [/usr/include/X11/keysymdef.h] > ../xsyms.j10
#
# A keysym is a number X gives to what is printed on a key.  Those of Latin 1
# are the characters themselves, and those from 0x01000100 on are the
# character with 0x01000000 added.  This is a list of the others, older than
# Unicode, that stand for a character, in order.  (Those from 0xFD00 on are
# keys such as Enter, for all that the header gives some a character.)
HEADER=${1:-/usr/include/X11/keysymdef.h}
LC_ALL=C sed -nE 's|^#define XK_[A-Za-z0-9_]+ +0x0?([0-9a-f]{3,4}) +/\* U\+([0-9A-F]{4}) .*|\1 \2|p' "$HEADER" \
    | awk '
function number(h,   n, i) {
    n = 0
    h = tolower(h)
    for (i = 1; i <= length(h); i++) n = n * 16 + index("0123456789abcdef", substr(h, i, 1)) - 1
    return n
}
{ s = number($1); if (s > 255 && s < 64000 && !(s in seen)) { seen[s] = 1; print s, number($2) } }' | sort -n | awk '
{ sym[NR] = $1; char[NR] = $2 }
function list(name, of,   i) {
    printf "        public %s : u16[KEYSYMS] = {", name
    for (i = 1; i <= NR; i++) printf "%s%s%s", (i % 10 == 1 ? "\n            " : " "), (of ? char[i] : sym[i]), (i < NR ? "," : " }\n")
}
END {
    print "# Made by apps/jpterm/font/keysyms.sh from X11/keysymdef.h.  Do not change it"
    print "# by hand.  The keysyms, in order, that stand for a character without being"
    print "# its number, and the characters."
    print "library xsyms\n"
    print "const   public KEYSYMS = " NR "\n\ndata"
    list("keysym_from", 0)
    list("keysym_char", 1)
}'

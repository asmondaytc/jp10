#!/bin/sh
# widths.sh - jpwide.j10, from glibc's own table (stage 12)
#
#   sh widths.sh [/usr/share/i18n/charmaps/UTF-8.gz] > ../jpwide.j10
#
# How many columns a character takes in a terminal: 2 for Chinese, Japanese,
# Korean and most emoji, 0 for an accent that joins the character before it
# and other marks that take no place of their own.  The file is in the Debian
# and Ubuntu package locales, and lists every character that does not take 1,
# in order.  Runs that touch are made one.
FILE=${1:-/usr/share/i18n/charmaps/UTF-8.gz}
gzip -dc "$FILE" | LC_ALL=C sed -n '/^WIDTH$/,/^END WIDTH$/s/^<U0*\([0-9A-F]*\)>\(\.\.\.<U0*\([0-9A-F]*\)>\)\{0,1\}[ \t]*\([02]\)$/\1 \3 \4/p' | awk -v version="$(getconf GNU_LIBC_VERSION)" '
function number(h,   n, i) {
    n = 0
    for (i = 1; i <= length(h); i++) n = n * 16 + index("0123456789ABCDEF", substr(h, i, 1)) - 1
    return n
}
{
    a = number($1)
    b = NF == 3 ? number($2) : a
    if (k > 0 && a == to[k] + 1 && wide[k] == $NF) { to[k] = b; next }
    k++
    from[k] = a; to[k] = b; wide[k] = $NF
}
function list(name, type, which,   i) {
    printf "        public %s : %s[RUNS] = {", name, type
    for (i = 1; i <= k; i++)
        printf "%s%s%s", (i % 10 == 1 ? "\n            " : " "), (which == 0 ? from[i] : which == 1 ? to[i] : wide[i]), (i < k ? "," : " }\n")
}
END {
    print "# Made by apps/jpterm/font/widths.sh from the table of characters of"
    print "# " version ".  Do not change it by hand.  The runs of characters, in order,"
    print "# that do not take one column: the first, the last, and how many each takes."
    print "library jpwide\n"
    print "const   public RUNS = " k "\n\ndata"
    list("wide_from", "u32", 0)
    list("wide_to", "u32", 1)
    list("wide_is", "u8", 2)
}'

# longlines.awk - numbered lines, some of them several rows long, with colours
# and wide characters, for back.sh
#
#   awk -v first=1 -v last=60 [-v ...] -f longlines.awk
#
# As they are written; or with
#   wide=W              the rows they make in W columns, one a line, each with its
#                       colours; the characters from the place `from` to before
#                       the place `upto` in reverse
#   wide=W ids=1        of each row the place of its first character
#   wide=W row=R col=C  the place of the character in this cell, from 0
#   text=1              the text from the place `from` to before `upto`
#   wide=W seen=PLACE   which row this place is in, from 1
# A place is a line's number and a character's, as 12.30 for the 30th.
function width(k) { return k % 17 == 0 ? 2 : 1 }
function char(n, k) { return k <= length(n ":") ? substr(n ":", k, 1) : k % 17 == 0 ? "\344\270\255" : substr("abcdefghijklmnopqrstuvw", (k + n) % 23 + 1, 1) }
function color(n, k) { return 31 + (n + int(k / 11)) % 7 }
function split_place(p) { split(p, at, "."); at_n = at[1] + 0; at_k = at[2] + 0 }
function before(n, k, m, j) { return n < m || (n == m && k < j) }
function marked(n, k) { return from != "" && !before(n, k, from_n, from_k) && before(n, k, upto_n, upto_k) }
BEGIN {
    split_place(from); from_n = at_n; from_k = at_k
    split_place(upto); upto_n = at_n; upto_k = at_k
    split_place(seen); seen_n = at_n; seen_k = at_k
    r = 0
    for (n = first; n <= last; n++) {
        len = n % 3 == 0 ? 130 + n % 50 : 10 + n % 20
        out = ""
        was = ""
        used = 0
        if (wide != "") {
            r++
            if (ids) print n ".1"
        }
        for (k = 1; k <= len; k++) {
            if (wide != "" && used + width(k) > wide) {
                if (!ids && row == "" && seen == "") print out "\033[m"
                r++
                if (ids) print n "." k
                out = ""
                was = ""
                used = 0
            }
            if (text != "") { if (marked(n, k)) printf "%s", char(n, k); continue }
            if (row != "" && r == row + 1 && col >= used && col < used + width(k)) { print n "." k; exit }
            if (seen != "" && n == seen_n && k == seen_k) { print r; exit }
            now = "\033[" (marked(n, k) ? "0;7;" : "0;") color(n, k) "m"
            if (now != was) out = out now
            was = now
            out = out char(n, k)
            used += width(k)
        }
        if (text != "") { if (n >= from_n && n < upto_n) print ""; continue }
        if (ids || row != "" || seen != "") continue
        print out "\033[m"
    }
}

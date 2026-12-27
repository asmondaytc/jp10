# listorder.awk - is a listing of jp10 asm the .s file, sorted by source line, with
# the lines of each source line in the order of the .s file?
#
#   awk -f tests/listorder.awk FILE.s LISTING
#
# For a program of one file.  Prints what is wrong, or how many source lines have
# assembly in more than one place of the .s file: those are where an order can be lost.
function plain(s) { gsub(/[ \t]+/, " ", s); sub(/^ /, "", s); sub(/ $/, "", s); return s }
function wrong(text) { if (!bad) print "wrong: " text; bad = 1 }
FNR == NR {
    if ($1 == ".section") map = $2 ~ /^\.jplmap/
    if (map || $1 == ".file" || $1 == ".loc" || $1 ~ /^\.Ljp10_map[0-9]*:$/) next
    line[++n] = plain($0)
    left[line[n]]++
    next
}
/^ ? ? ?[0-9]+  / { at = 0; apart += parts > 1; parts = 0; source = $1; next }
{
    said = plain($0)
    # (the labels of the check routine, at the end, have no colon in a listing)
    if (said ~ /^\.Ljp10_check_[a-z]*$/) said = said ":"
    if (--left[said] < 0) wrong("under line " source ", once too often: " said)
    from = at
    for (at++; at <= n && line[at] != said; at++) ;
    if (at > n) { wrong("under line " source ", not in the order of the .s file: " said); at = 0 }
    if (at != from + 1) parts++
}
END {
    for (i = 1; i <= n; i++) if (left[line[i]] > 0) { wrong("not in the listing: " line[i]); break }
    if (!bad) print apart + (parts > 1)
}

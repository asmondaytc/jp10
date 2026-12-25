# norm.awk - a .s of two.awk without what the two ways of writing it may differ in:
# what a label is called (a label is the how many-th place it stands for), the .loc
# lines, the last digit of a line, and the number in the junk of a test build.  The
# junk of xmm15 is written once for a whole if, so it goes too.  Strings and decimals
# stand after the if, not between its tests, so they come last here.
/^[ \t]*\.loc[ \t]/ || /\.Ljp10_/ || /pcmpeqd[ \t]+%xmm15, %xmm15/ { next }
/^[ \t]*\.section[ \t]+\.rodata/ { aside = 1 }
aside { sub(/p\.j10:[0-9]+/, "&~"); sub(/[0-9]~/, "x"); if (/^[ \t]*\.text/) aside = 0; else if (!/\.section/) kept[++n] = $0; next }
/movabsq[ \t]+\$134646545/ { sub(/\$[0-9]+/, "$junk") }
/^\.L.*:/ { if (!last) row[++rows] = "place " ++at; name = $1; sub(/:.*/, "", name); place[name] = at; last = 1; next }
{ last = 0; row[++rows] = $0 }
END {
    for (i = 1; i <= rows; i++) {
        s = row[i]
        if (match(s, /\.L[A-Za-z0-9_]+/)) {
            name = substr(s, RSTART, RLENGTH)
            if (name in place) s = substr(s, 1, RSTART - 1) "@" place[name] substr(s, RSTART + RLENGTH)
        }
        print s
    }
    for (i = 1; i <= n; i++) print kept[i]
}

#!/bin/sh
# capitals.sh - jpcaps.j10, from Unicode's own table (stage 12)
#
#   sh capitals.sh [/usr/share/unicode] > ../jpcaps.j10
#   sh capitals.sh list [/usr/share/unicode]     each letter and its capital
#
# Every character up to U+FFFF that has a capital: field 13 of UnicodeData.txt
# (Simple_Uppercase_Mapping).  ß has none there, but is the small letter of
# ẞ (field 14, Simple_Lowercase_Mapping), so that is its capital; no other
# is so.  The folder is Debian's and Ubuntu's package unicode-data.
LIST=0
[ "$1" != list ] || { LIST=1; shift; }
DIR=${1:-/usr/share/unicode}
version=$(sed -n '1s/^# CaseFolding-\(.*\)\.txt.*/\1/p' "$DIR/CaseFolding.txt")
LC_ALL=C awk -F ';' -v version="$version" -v list=$LIST '
function number(h,   n, i) {
    n = 0
    for (i = 1; i <= length(h); i++) n = n * 16 + index("0123456789ABCDEF", substr(h, i, 1)) - 1
    return n
}
length($1) == 4 {
    c = number($1)
    if ($13 != "") up[c] = number($13)
    if ($14 != "") small[number($14)] = c
}
function table(name, which,   i) {
    printf "        %s : u32[RUNS] = {", name
    for (i = 1; i <= k; i++)
        printf "%s%s%s", (i % 10 == 1 ? "\n            " : " "), (which == 0 ? from[i] : which == 1 ? to[i] : which == 2 ? odd[i] : first[i]), (i < k ? "," : " }\n")
}
END {
    for (c = 0; c < 65536; c++) {
        if (!(c in up) && (c in small)) up[c] = small[c]
        if (!(c in up)) continue
        if (list) { printf "%04X %04X\n", c, up[c]; continue }
        # in the run before, if it is as far from its capital, and the next
        # or the next but one, as that run goes
        step = k ? c - to[k] : 0
        if (k && up[c] - c == first[k] - from[k] && (step == 1 || step == 2) && (from[k] == to[k] || step == odd[k] + 1)) {
            to[k] = c
            odd[k] = step - 1
        } else {
            k++
            from[k] = to[k] = c
            odd[k] = 0
            first[k] = up[c]
        }
    }
    if (list) exit
    print "# Made by apps/jpterm/font/capitals.sh from Unicode " version ".  Do not change it by"
    print "# hand.  Small letters in runs: the first, the last, 1 where only every second"
    print "# one is small, and the first one'"'"'s capital."
    print "library jpcaps\n"
    print "const   RUNS = " k "\n\ndata"
    table("caps_from", 0)
    table("caps_to", 1)
    table("caps_odd", 2)
    table("caps_first", 3)
}' "$DIR/UnicodeData.txt"
[ $LIST = 1 ] || cat <<'END'

functions
    public capital(rdi c: u32)         # the capital of a small letter, or c
        returns rax u32
        uses    caps_from, caps_to, caps_odd, caps_first
        changes rcx, rdx, rdi, r11

code
function capital {
    regs  rcx k   : i64
          rdx off : u32

    mov 0, k
    loop {
        if c < caps_from[k] { return c }           # they are in order
        if c <= caps_to[k] {
            mov c, off
            sub caps_from[k], off
            and caps_odd[k], off
            if off = 0 {
                sub caps_from[k], c
                add caps_first[k], c
            }
            return c
        }
        inc k
        cmp RUNS, k
    } jl
    return c
}
END

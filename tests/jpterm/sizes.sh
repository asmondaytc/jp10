#!/bin/sh
# sizes.sh - runs sizes.cases
#
#   sh tests/jpterm/sizes.sh JPSHOW
#
# Says what is wrong, or how many cases are right.
[ -n "$1" ] || { echo "usage: sh tests/jpterm/sizes.sh JPSHOW" >&2; exit 2; }
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
T=$(dirname "$0")
W=$(mktemp -d) || exit 1
trap 'rm -rf "$W"' EXIT
trap 'exit 1' HUP INT TERM
bytes() { printf '%b' "$(printf '%s' "$1" | sed 's/\\e/\\0033/g')"; }
grep -v '^#' "$T/sizes.cases" | {
    n=0
    wrong=0
    while IFS='~' read -r name size before new after want; do
        bytes "$before" > "$W/in"
        first=$(($(wc -c < "$W/in")))
        bytes "$after" >> "$W/in"
        got=$("$1" "${size%x*}" "${size#*x}" 0 "$first" "${new%x*}" "${new#*x}" < "$W/in" \
            | LC_ALL=C awk '
            function number(h,   n, i) {
                n = 0
                for (i = 1; i <= length(h); i++) n = n * 16 + index("0123456789abcdef", substr(h, i, 1)) - 1
                return n
            }
            $1 == "cursor" { printf "%s %s %s ", $2, $3, $4 }
            $1 == "row" {
                line = ""
                for (i = 3; i <= NF; i++) {
                    split($i, a, "[*/]")
                    c = number(a[2])
                    if (c == 0) s = ""
                    else if (c < 128) s = sprintf("%c", c)
                    else s = sprintf("%c%c%c", 224 + int(c / 4096), 128 + int(c / 64) % 64, 128 + c % 64)
                    for (k = 0; k < a[1]; k++) line = line s
                }
                sub(/ +$/, "", line)
                printf "%s|", line
            }')
        n=$((n + 1))
        if [ "$got" != "$want" ]; then
            echo "$name: $got, not $want"
            wrong=1
        fi
    done
    [ $wrong = 1 ] || echo "$n changes of size"
    exit $wrong
}

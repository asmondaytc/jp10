# self/allowed.sh - the reader of self/allowed.list.  Read by scripts of the gate:
#
#   . self/allowed.sh
#   sed "$allowed"                what self/check says, as the C one would say it
#   like_c TRANSLATOR FILE        FILE is then TRANSLATOR with its messages like that, for
#                                 main's own tests.  COMMAND FILE is TRANSLATOR itself, in
#                                 the same process, for a test that traces or stops it
#   allowed_names KIND            the commands of the lines of that KIND
#
# Whole lines and beginnings of lines are changed, so any other difference stays and is
# found.  What comes from the C one never goes through this.  allowed_in is the folder of
# the list, for a script that has gone to another.

allowed_list=${allowed_in:-$PWD/self}/allowed.list

allowed=$(awk -F '\t' '
    # as sed reads it: every character stands for itself
    function plain(s) { gsub(/[][\\.*^$\/]/, "\\\\&", s); return s }
    function put(s) { gsub(/[\\&\/]/, "\\\\&", s); return s }
    $1 == "usage" { print "/^" plain($3) "$/d" }
    $1 == "words" { print "s/^" plain($4) "/" put($5) "/" }
    $1 == "gone" { if (!($3 in after)) order[++n] = $3; after[$3] = after[$3] "\\\n" put($4) }
    END { for (k = 1; k <= n; k++) print "s/^" plain(order[k]) "$/&" after[order[k]] "/" }
' "$allowed_list")
[ -n "$allowed" ] || { echo "self/allowed.sh: nothing was read from $allowed_list" >&2; exit 2; }

allowed_names() {
    awk -F '\t' -v kind="$1" '$1 == kind { print $2 }' "$allowed_list"
}

like_c() {
    echo "$allowed" > "$2.sed"
    cat > "$2" << END
#!/bin/sh
case "\$# \${2:-}" in
    *" --check") ;;
    "2 "*) exec "$1" "\$@" ;;
esac
said=\$(mktemp) || exit 99
"$1" "\$@" 2> "\$said"
status=\$?
sed -f "$2.sed" "\$said" >&2
rm -f "\$said"
exit \$status
END
    chmod +x "$2"
}

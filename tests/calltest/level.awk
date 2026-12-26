# level.awk - a .s of ways.awk without what its two programs differ in: the .loc
# lines, the numbers in a test build's junk, and the strings, which stand after
# their line: here they come last.
/^\t\.(loc|file)/ || /\.Ljp10_/ { next }
/^\t\.section\t\.rodata/ { aside = 1; next }
aside && /^\t\.text/ { aside = 0; next }
aside { kept[++n] = $0; next }
{ sub(/\$134646545[0-9]*/, "$JUNK"); print }
END { for (i = 1; i <= n; i++) print kept[i] }

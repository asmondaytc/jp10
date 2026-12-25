# norm.awk - the listing ./jp10 makes with call zz_stop() for each trap, as it is
# with a trap there.  junk=1 is the test build, which saves 32 registers before a
# call, and nothing before a ud2.
{ gsub(/call zz_stop\(\)/, "trap"); sub(/ +$/, "") }
/^ *call +zz_stop$/ { sub(/call +zz_stop/, "ud2"); if (junk) n -= 32 }
{ line[n++] = $0 }
END { for (i = 0; i < n; i++) print line[i] }

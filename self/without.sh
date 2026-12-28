# self/without.sh - the translator as ./jp10 is.  Read by scripts of the gate:
#
#   . self/without.sh
#   sed "$without_time"               its messages, but for the words of jp10 time
#   without_time TRANSLATOR FILE      FILE is then TRANSLATOR without them, for main's own
#                                     tests.  COMMAND FILE is TRANSLATOR itself, in the
#                                     same process, for a test that traces or stops it
#
# jp10 time is in the translator in JP10 only: the one difference between the messages of
# the two (docs/papers/profiler.md, "Decided by Ted").  It is a line of the usage, and a
# word in the message about --check.  Both are taken out here as whole lines, so any other
# difference stays and is found; self/timetest.sh sees to it that they are there.  What
# comes from ./jp10 never goes through this.

without_time='/^       jp10 time FILE    build, run, and show where the time went, line by line$/d
s/^\(jp10: error: --check works with build, run, asm\), asks and time, not \([^ ]*\)$/\1 and asks, not \2/'

without_time() {
    cat > "$2" << END
#!/bin/sh
case "\$# \${2:-}" in
    *" --check") ;;
    "2 "*) exec "$1" "\$@" ;;
esac
said=\$(mktemp) || exit 99
"$1" "\$@" 2> "\$said"
status=\$?
sed '$without_time' "\$said" >&2
rm -f "\$said"
exit \$status
END
    chmod +x "$2"
}

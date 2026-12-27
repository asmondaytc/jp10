#!/bin/sh
# order.sh - in which order the sections of tests/run_tests.sh run, and which
# failed last time.
#
#   sh tests/order.sh list ALL ONLY FAILED FIRST   the order, on one line
#   sh tests/order.sh failed FILE SECTION          SECTION goes into FILE
#   sh tests/order.sh passed FILE SECTION          and out of it
#
# ALL, ONLY, FAILED and FIRST are lists of numbers.  ALL has every section, and
# ONLY those to run (all of them if it is empty).  First come those of FAILED, then
# those of FIRST, then the rest as ALL has them.  What a section needs comes before
# it, also when ONLY does not name it.  Any order that keeps that is right: the
# whole run was tried shuffled, and backwards (December 26, 2026).
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
case $1 in
list)
    awk -v all="$2" -v only="$3" -v failed="$4" -v first="$5" '
        function choose(n,   part, k, i) {      # n runs, and what it needs
            chosen[n] = 1
            k = split(needs[n], part, " ")
            for (i = 1; i <= k; i++) choose(part[i])
        }
        function put(n,   part, k, i) {         # what it needs, and then n
            if (!(n in chosen) || n in done) return
            k = split(needs[n], part, " ")
            for (i = 1; i <= k; i++) put(part[i])
            done[n] = 1
            line = line (line == "" ? "" : " ") n
        }
        function wrong(text) {
            print "order.sh: " text > "/dev/stderr"
            bad = 1
            exit 2
        }
        BEGIN {
            needs[3] = "1"
            needs[8] = "5"
            needs[12] = "5 9 10 11"
            needs[22] = "5"
            nall = split(all, a, " ")
            for (i = 1; i <= nall; i++) there[a[i]] = 1
            nonly = split(only, o, " ")
            for (i = 1; i <= nonly; i++) {
                if (!(o[i] in there)) wrong("JP10_SECTIONS: there is no section " o[i])
                choose(o[i])
            }
            if (nonly == 0) for (i = 1; i <= nall; i++) chosen[a[i]] = 1
            nfirst = split(first, f, " ")
            for (i = 1; i <= nfirst; i++) {
                if (!(f[i] in there)) wrong("JP10_FIRST: there is no section " f[i])
                if (!(f[i] in chosen)) wrong("JP10_FIRST has section " f[i] ", and JP10_SECTIONS does not")
            }
            n = split(failed, g, " ")           # (one that is not here is of another version)
            for (i = 1; i <= n; i++) put(g[i])
            for (i = 1; i <= nfirst; i++) put(f[i])
            for (i = 1; i <= nall; i++) put(a[i])
            print line
        }' ;;
failed|passed)
    [ -n "$2" ] && [ -n "$3" ] || exec sh "$0"      # which says the usage
    # (a new file in its place, so that another run never reads half of one)
    { [ ! -f "$2" ] || grep -vxF -e "$3" "$2"
      [ "$1" = passed ] || echo "$3"; } | sort -nu > "$2.$$" && mv "$2.$$" "$2" ;;
*)
    echo "usage: sh tests/order.sh list ALL ONLY FAILED FIRST | failed FILE SECTION | passed FILE SECTION" >&2
    exit 2 ;;
esac

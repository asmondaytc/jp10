#!/bin/sh
# usagecheck.sh - a script of the tests that needs an argument refuses without it.
#
#   sh tests/usagecheck.sh ROOT
#
# An empty name of a folder is the folder one is in, for cd and for mkdir "$1/x", so a
# script started by hand without it once wrote 45 files into the project.  So its
# first command is this line, with as many arguments as it needs:
#
#   [ -n "$1" ] && [ -n "$2" ] || { echo "usage: sh tests/NAME.sh A B" >&2; exit 2; }
#
# This reads every script of ROOT/tests and starts none.  Prints what is wrong, or how
# many scripts have the line.
[ -n "$1" ] || { echo "usage: sh tests/usagecheck.sh ROOT" >&2; exit 2; }
export SHELL=/bin/sh LC_ALL=C
cd "$1/tests" || exit 2
# These need no argument, are only read by others with a ".", or have more than one
# use and say their usage where they choose.
none=" run_tests.sh sabotage.sh dupes-scripts/answer.sh editor/find-lite-xl.sh jpterm/record-keys.sh jpterm/record-programs.sh jpterm/record-screens.sh "
read=" gone.sh jpterm/display.sh jpterm/window.sh mdedit/window.sh "
choose=" costs.sh left-in-tmp.sh order.sh public-list.sh "
wrong=0 n=0
for name in *.sh */*.sh; do
    [ -f "$name" ] || continue
    case "$none$read$choose" in *" $name "*) continue ;; esac
    first=$(grep -v '^#' "$name" | grep -v '^[[:space:]]*$' | head -1)
    # the tests, one for each argument from $1 on, and then the usage and the 2
    if printf '%s\n' "$first" | awk -v name="$name" '
        {
            while (substr($0, 1, 11) == "[ -n \"$" (k + 1) "\" ]") {
                k++
                $0 = substr($0, 12)
                if (substr($0, 1, 4) != " && ") break
                $0 = substr($0, 5)
            }
            start = " || { echo \"usage: sh tests/" name " "
            end = "\" >&2; exit 2; }"
            words = substr($0, length(start) + 1, length($0) - length(start) - length(end))
            right = k > 0 && index($0, start) == 1 && substr($0, length($0) - length(end) + 1) == end
            exit !(right && words !~ /["$`\\]/)
        }'; then
        n=$((n + 1))
    else
        echo "tests/$name: its first command is not the line with its usage, but: $first"
        wrong=1
    fi
done
[ $n -gt 0 ] || { echo "no script in $1/tests has the line"; wrong=1; }
[ $wrong = 0 ] || exit 1
echo "$n scripts"

#!/bin/sh
# self/ftest.sh - can every row of self/broken.sh still be applied?
#
#   sh self/ftest.sh
#
# No row of it is built, so a change that moves a line named there shows here, and not
# only in a full run of self/broken.sh.  First the check itself, on rows that do
# not fit and one that does, and a run of two rows: a copy that does not build is
# not tested, and not caught.  Last, the number of jobs of self/jobs.sh.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="${TMPDIR:-self/scratch}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail=0

line() { printf '%s\t%s\t%s\t%s\n' "$@"; }
fits="call atexit(at_end)"
line drive keep_clean "$fits" '' > "$work/good"
{
    cat "$work/good"
    line drive keep_clean 'call no_such()' ''
    line drive no_such "$fits" ''
    line drive keep_clean "$fits" "$fits"
    line drive keep_clean 'call ' ''
    line check:no_such keep_clean "$fits" ''
} > "$work/rows"
cat > "$work/want" << 'END'
drive, keep_clean: call no_such(): its text is not in the function
drive, no_such: call atexit(at_end): there is not one function no_such
drive, keep_clean: call atexit(at_end): it changes nothing
drive, keep_clean: call : its text is in 3 lines
check:no_such, keep_clean: call atexit(at_end): there is no test self/asm/no_such.j10
END
if sh self/broken.sh fit "$work/rows" > "$work/said" 2>&1 || ! cmp -s "$work/said" "$work/want"; then
    echo "FAIL a row that cannot be applied is found"
    diff "$work/want" "$work/said"
    fail=1
fi
if [ "$(sh self/broken.sh fit "$work/good" 2>&1)" != 1 ]; then
    echo "FAIL a row that can be applied is let through"
    fail=1
fi

{
    line data put_item 'if a0.kind = A_STRING {' 'if a0.kind = 99 {'
    line data put_item 'if a0.kind = A_STRING {' 'if a0.nothing = 99 {'
} > "$work/two"
sh self/broken.sh run "$work/two" > "$work/said" 2>&1
got="$? $(grep -c '^caught   data, put_item' "$work/said") $(grep -c '^NOT TESTED  data, put_item.*does not build$' "$work/said") $(tail -n 3 "$work/said" | tr '\n' ' ')"
if [ "$got" != "1 1 1 broken 2 caught 1 not tested 1 " ]; then
    echo "FAIL a copy that does not build is not tested, and not caught: $got"
    cat "$work/said"
    fail=1
fi

if sh self/broken.sh fit > "$work/said" 2>&1; then
    echo "broken-rows $(cat "$work/said")"
else
    echo "FAIL a row of self/broken.sh cannot be applied: change it with the code"
    cat "$work/said"
    fail=1
fi

# How many jobs self/jobs.sh gives for a number of kB available.
for row in '0 1' '2097151 1' '4194304 2' '6291455 2' '8388608 4' '30000000 4' 'x 1'; do
    echo "MemAvailable: ${row% *} kB" > "$work/meminfo"
    got=$(unset JP10_JOBS; sh self/jobs.sh "$work/meminfo" 2> "$work/said")
    if [ "$got" != "${row#* }" ] || [ ! -s "$work/said" ]; then
        echo "FAIL ${row% *} kB available gives $got jobs, not ${row#* }"
        fail=1
    fi
done
exit "$fail"

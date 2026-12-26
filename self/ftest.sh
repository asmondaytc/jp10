#!/bin/sh
# self/ftest.sh - can every row of self/broken.sh still be applied?
#
#   sh self/ftest.sh
#
# No row of it is built, so a change that moves a line named there shows here, and not
# only in a full run of self/broken.sh.  First the check itself, on rows that do
# not fit and one that does, and a run of five rows: a copy that does not build is
# not tested, and not caught, and so is one that a time limit stops, or the limit on
# its processor time when its row does not say 152; and a row that says 152 is missed
# when its copy ends in another way.  Last,
# the number of jobs of self/jobs.sh.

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
    line data put_item 'call gout(".Lstr")' 'loop { cmp 0, a0 } jne'
    line drive is_stdin 'inc k' 'mov 0, k'
    line 152:data put_item 'if a0.kind = A_STRING {' 'if a0.kind = 99 {'
} > "$work/five"
sh self/broken.sh run "$work/five" > "$work/said" 2>&1
got="$? $(grep -c '^caught   data, put_item' "$work/said") $(grep -c '^NOT TESTED  data, put_item.*does not build$' "$work/said") $(grep -c '^NOT TESTED  data, put_item: call gout("\.Lstr"): a time limit stopped it$' "$work/said") $(grep -c '^NOT TESTED  drive, is_stdin: inc k: it used up its processor time' "$work/said") $(grep -c '^MISSED   data, put_item: .*: it did not end with 152$' "$work/said") $(tail -n 3 "$work/said" | tr '\n' ' ')"
if [ "$got" != "1 1 1 1 1 1 broken 5 caught 1 not tested 3 " ]; then
    echo "FAIL what broken.sh says of a copy that does not build, or that a limit stops: $got"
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

# A check that is left out says so: only self/skip.sh may ask whether a tool is there, or
# who runs this.
if grep -nE 'command -v [^)]*> */dev/null|id -u|if (which|type) ' self/*.sh | grep -v '^self/skip.sh:\|^self/ftest.sh:' > "$work/said"; then
    echo "FAIL a script leaves checks out in a way of its own, and not by self/skip.sh:"
    cat "$work/said"
    fail=1
fi
got=$(PATH=/nowhere; . self/skip.sh; failed=0; JP10_NO_SKIP=; has gdb a; echo "$? $skipped $failed"; JP10_NO_SKIP=1; has gdb b; echo "$? $skipped $failed")
if [ "$got" != "skip  a (it needs gdb)
1 1 0
FAIL b: it would be skipped, and JP10_NO_SKIP is set (it needs gdb)
1 1 1" ]; then
    echo "FAIL what self/skip.sh says: $got"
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

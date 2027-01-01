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
# when its copy ends in another way.  Then two that show which check failed, and a test
# that fails, is stopped or gives no result with nothing broken.  Then three more that are not built, though check.j10
# is.  Then the number of jobs of self/jobs.sh.  Last, the limit on the time of a part
# (self/part.sh), on one that never ends.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="${TMPDIR:-self/scratch}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail=0

line() { printf '%s\t%s\t%s\t%s\n' "$@"; }
fits="call hold_stops(1)"
line drive own_folder "$fits" '' > "$work/good"
{
    cat "$work/good"
    line drive own_folder 'call no_such()' ''
    line drive no_such "$fits" ''
    line drive own_folder "$fits" "$fits"
    line drive own_folder 'call ' ''
    line check:no_such own_folder "$fits" ''
    line guard:no_such own_folder "$fits" ''
    line guard:page send_signal 'if who <= 1 {' 'if who = 1 {'
} > "$work/rows"
cat > "$work/want" << 'END'
drive, own_folder: call no_such(): its text is not in the function
drive, no_such: call hold_stops(1): there is not one function no_such
drive, own_folder: call hold_stops(1): it changes nothing
drive, own_folder: call : its text is in 7 lines
check:no_such, own_folder: call hold_stops(1): there is no test self/asm/no_such.j10
guard:no_such, own_folder: call hold_stops(1): self/jtest.sh has no part no_such
guard:page, send_signal: if who <= 1 {: no copy may have that one broken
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

# The check that failed is below its row: that of a file compared here, and that of a script.
{
    line data put_item 'if a0.kind = A_STRING {' 'if a0.kind = 99 {'
    line map map_clear 'if st = 0 {' 'if st = 99 {'
} > "$work/two"
sh self/broken.sh run "$work/two" > "$work/said" 2>&1
got="$? $(grep -A 1 '^caught' "$work/said" | grep -c '^    FAIL data, standard output, line [0-9]*: ..*\|^    FAIL sum cannot be removed$') $(tail -n 3 "$work/said" | tr '\n' ' ')"
if [ "$got" != "0 2 broken 2 caught 2 not tested 0 " ]; then
    echo "FAIL broken.sh shows which check failed: $got"
    cat "$work/said"
    fail=1
fi
# And when a test fails with nothing broken: here no two files are the same.
mkdir "$work/bin"
printf '#!/bin/sh\nexit 1\n' > "$work/bin/cmp"
chmod +x "$work/bin/cmp"
sed -n 2p "$work/two" > "$work/map"
PATH=$(cd "$work/bin" && pwd):$PATH sh self/broken.sh run "$work/map" > "$work/said" 2>&1
got="$? $(grep -A 3 '^FAIL map: ./jp10-seed and self/check differ with nothing broken$' "$work/said" | grep -c '^    FAIL \|^        wanted: \|^        got: ') $(grep -c '^FAIL ' self/scratch/broken.said)"
if [ "$got" != "1 3 1" ]; then
    echo "FAIL broken.sh shows what a test said that fails with nothing broken: $got"
    cat "$work/said"
    fail=1
fi
# The same for one that a time limit stops, and for one whose copy cannot be made: neither
# counts as good, though the other test beside it is, and nothing old is shown for the second.
mkdir "$work/late" "$work/full"
printf '#!/bin/sh\n[ "$1" != self/ltest.sh ] || exit 124\nexec /bin/sh "$@"\n' > "$work/late/sh"
printf '#!/bin/sh\ncase "$*" in "-a "*/whole.2) exit 1 ;; esac\nexec /bin/cp "$@"\n' > "$work/full/cp"
chmod +x "$work/late/sh" "$work/full/cp"
PATH=$(cd "$work/late" && pwd):$PATH sh self/broken.sh run "$work/two" > "$work/said" 2>&1
got="$? $(grep -c '^FAIL map: a time limit stopped it with nothing broken: timeout 90 sh self/ltest.sh ' "$work/said") $(grep -c '^FAIL' "$work/said")"
echo "FAIL of an earlier run" > self/scratch/broken.said
PATH=$(cd "$work/full" && pwd):$PATH sh self/broken.sh run "$work/two" > "$work/said2" 2>&1
got="$got $? $(grep -A 1 '^FAIL map: it gave no result with nothing broken$' "$work/said2" | grep -c 'did not get as far as its test') $(grep -c 'FAIL' "$work/said2")"
if [ "$got" != "1 1 1 1 1 1" ]; then
    echo "FAIL broken.sh finds a test that is stopped or gives no result with nothing broken: $got"
    cat "$work/said" "$work/said2"
    fail=1
fi
rm -f self/scratch/broken.said

# Nothing is caught that was not built: not a script that is none, not a program that a test
# makes of the copy's files (here a space keeps the test's own line out of it), and not a
# file that check.j10 does not use.
{
    line first:0 write_s 'cp "$d/check.s" self/check.s' 'if cp "$d/check.s" self/check.s'
    line guard:mistaken start 'mov 1, pg.ready' 'mov 1, pg.ready '
} > "$work/none"
sh self/broken.sh run "$work/none" > "$work/said" 2>&1
got="$? $(grep -c '^NOT TESTED  first:0, write_s: .*: the copy is no shell script$' "$work/said") $(grep -c '^NOT TESTED  guard:mistaken, start: .*: a program of its test does not build$' "$work/said") $(tail -n 3 "$work/said" | tr '\n' ' ')"
line drive say 'inc bad' 'no such thing' > "$work/other"
BROKEN_FILES=self/itable.j10 sh self/broken.sh run "$work/other" > "$work/said2" 2>&1
got="$got $? $(grep -c '^NOT TESTED  drive, say: inc bad: check.j10 does not use self/itable.j10$' "$work/said2")"
if [ "$got" != "1 1 1 broken 2 caught 0 not tested 2  1 1" ]; then
    echo "FAIL broken.sh counts what was not built: $got"
    cat "$work/said" "$work/said2"
    fail=1
fi

if sh self/broken.sh fit > "$work/said" 2>&1; then
    echo "broken-rows $(cat "$work/said")"
else
    echo "FAIL a row of self/broken.sh cannot be applied: change it with the code"
    cat "$work/said"
    fail=1
fi

# One function sends signals, and nothing else does: it refuses 1 and less.
if grep -nE '\bt?kill\(|\btgkill\(' self/*.j10 | grep -v '^self/[a-z]*.j10:[0-9]*: *#' > "$work/said"; [ "$(grep -c . "$work/said")" != 1 ] || ! grep -q '^self/guard.j10:.*mov ask kill(who, s), r$' "$work/said"; then
    echo "FAIL a signal is sent by something other than send_signal of self/guard.j10:"
    cat "$work/said"
    fail=1
fi
line guard:page send_signal 'if who <= 1 {' 'if who = 1 {' > "$work/no"
if sh self/broken.sh run "$work/no" > "$work/said" 2>&1 || [ "$(cat "$work/said")" != "no copy may have send_signal broken" ]; then
    echo "FAIL broken.sh runs a row that breaks send_signal"
    fail=1
fi

# A check that is left out says so: only self/skip.sh may ask whether a tool is there, or
# who runs this.  And a script that uses a tool which not every computer has asks for it:
# one that does not would fail there, or test nothing.
# own_way FILE...: the lines that ask in another way, and the tools nobody asked for
# (which is also a register's name in self/*.j10, so a row of broken.sh may say "if which = ".
# Only that is let through: a line of broken.sh that is a row from its start to its end)
quoted="('[^']*'|\"[^\"]*\")+"
own_way() {
    grep -nE 'command -v [^)]*> */dev/null|id -u' /dev/null "$@"
    grep -nE 'if (which|type) ' /dev/null "$@" | grep -vE "^([^:]*/)?broken\.sh:[0-9]+: *row [^ ]+ [^ ]+ $quoted $quoted\$"
    for f; do
        for tool in strace gdb objcopy objdump readelf nm; do
            grep -vE '^ *(#|row )|has '"$tool"' ' "$f" | grep -qE '(^|[ (|;&`"])'"$tool"'([ )]|$)' || continue
            grep -qE '(^|[ (|;&!])has '"$tool"' "' "$f" || echo "$f uses $tool, and does not ask for it"
        done
    done
}
if own_way $(ls self/*.sh | grep -vx 'self/skip\.sh\|self/ftest\.sh') > "$work/said"; [ -s "$work/said" ]; then
    echo "FAIL a script leaves checks out in a way of its own, and not by self/skip.sh:"
    cat "$work/said"
    fail=1
fi
# What it has to find, and what it has to let through
printf '%s\n' 'bare "$(command -v strace)" -f -o calls true' 'objcopy -O binary a b' 'command -v gdb > /dev/null || exit' 'if which perf; then perf; fi' "row a b '\$(id -u)' ''" > "$work/bad.sh"
printf '%s\n' '# strace shows it' 'if has strace "a trace"; then strace true; fi' 'has objcopy "the text" || :' 'objcopy a b' > "$work/good.sh"
got=$(own_way "$work/bad.sh" "$work/good.sh" | sed "s|$work/||")
if [ "$got" != "bad.sh:3:command -v gdb > /dev/null || exit
bad.sh:5:row a b '\$(id -u)' ''
bad.sh:4:if which perf; then perf; fi
bad.sh uses strace, and does not ask for it
bad.sh uses gdb, and does not ask for it
bad.sh uses objcopy, and does not ask for it" ]; then
    echo "FAIL what is found of tools nobody asked for: $got"
    fail=1
fi
# In broken.sh itself its rows are let through, and its script is searched: before the rows,
# among them, behind one on its line, and after them.  In another script no row is let through
mkdir "$work/own"
{
    echo 'if which one; then :; fi'
    sed -n '/^rows() {$/q;p' self/broken.sh
    echo 'rows() {'
    echo "    row learn f 'if which = 1 {' ''"
    echo "    row learn f 'if which = '\"'\"'a'\"'\"' {' 'if which = 2 {'"
    echo '    if which two; then :; fi'
    echo "    row learn f 'a' 'b'; if which three; then :; fi"
    sed '1,/^rows() {$/d' self/broken.sh
    echo '    if type four; then :; fi'
} > "$work/own/broken.sh"
echo "    row learn f 'if which = 1 {' ''" > "$work/own/other.sh"
got=$(own_way "$work/own/broken.sh" "$work/own/other.sh" | sed "s|^$work/own/||; s/:[0-9]*:/:/")
if [ "$got" != "broken.sh:if which one; then :; fi
broken.sh:    if which two; then :; fi
broken.sh:    row learn f 'a' 'b'; if which three; then :; fi
broken.sh:    if type four; then :; fi
other.sh:    row learn f 'if which = 1 {' ''" ]; then
    echo "FAIL what is found in broken.sh beside its rows: $got"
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
# A part of the gate that never ends is stopped, with what it started in a session of its own,
# and fails.  The same part of another run, at the same time, goes on; and it ends, with all it
# started, when its self/part.sh gets TERM.  (Each has an outer limit too, of timeout: without
# the limit of self/part.sh these checks fail, and do not hang.)
hung=$work/hung
mkdir "$hung"
case $hung in /*) at=$hung ;; *) at=./$hung ;; esac
for one in this other build; do
    mkdir "$hung/$one"
    cat > "$hung/$one/hang.sh" << 'END'
#!/bin/sh
setsid sleep 300 &
echo $! > "${0%/*}/left"
echo begun
while :; do sleep 0.1; done
END
done
runs() { case $(ps -o stat= -p "$(cat "$hung/$1/left")" 2> /dev/null) in ''|Z*) echo gone ;; *) echo runs ;; esac; }
JP10_PART_LIMIT=40 timeout -k 5 60 sh self/part.sh "$hung/other" "$at/other/hang.sh" 0 1 &
other=$!
k=0
until [ -s "$hung/other/left" ] || [ $k -ge 1000 ]; do k=$((k + 1)); sleep 0.01; done
JP10_PART_LIMIT=2 timeout -k 5 30 sh self/part.sh "$hung/this" "$at/this/hang.sh" 0 1 > "$hung/said" 2>&1
log=$hung/this/hang.sh.0.log
got="$? $(cat "$hung/this/hang.sh.0.status") $(grep -c '^begun$' "$log") $(grep -c '^FAIL .*/hang.sh, part 0 of 1, did not end in 2 seconds, and was stopped$' "$log") $(runs this)"
if [ "$got" != "0 124 1 1 gone" ]; then
    echo "FAIL self/part.sh stops a part that never ends: $got"
    cat "$hung/said" "$log"
    fail=1
fi
got=$(runs other)
kill -TERM $other
wait $other
got="$got $? $(runs other)"
if [ "$got" != "runs 143 gone" ]; then
    echo "FAIL the same part of another run goes on, and ends when it is told to: $got"
    fail=1
fi
JP10_PART_LIMIT=2 timeout -k 5 30 sh self/part.sh build sh "$at/build/hang.sh" > "$hung/said" 2>&1
got="$? $(grep -c '^FAIL sh .*/hang.sh did not end in 2 seconds, and was stopped$' "$hung/said") $(runs build)"
timeout -k 5 30 sh self/part.sh build sh -c "exit 3"
got="$got $?"
if [ "$got" != "124 1 gone 3" ]; then
    echo "FAIL self/part.sh stops a build that never ends: $got"
    cat "$hung/said"
    fail=1
fi
got="$(grep -c '^xargs .* sh self/part\.sh "$parts" <' self/test.sh) $(grep -cE '^ *(make|\./jp10-seed|sh self/learntest\.sh) ' self/test.sh)"
if [ "$got" != "1 0" ]; then
    echo "FAIL self/test.sh starts a part or a build without self/part.sh: $got"
    fail=1
fi
exit "$fail"

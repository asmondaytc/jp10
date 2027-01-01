#!/bin/sh
# self/test.sh - the JP10 reader, parser, checker and assembly against the C
# translator.  The gate for a commit under self/.
#
#   sh self/test.sh
#   JP10_JOBS=2 sh self/test.sh
#
# It runs self/rtest.sh, self/ptest.sh, self/dtest.sh, self/itest.sh,
# self/utest.sh, self/htest.sh, self/ftest.sh, self/mtest.sh, self/ltest.sh,
# self/vtest.sh, self/etest.sh, self/qtest.sh, self/ntest.sh, self/ktest.sh,
# self/xtest.sh, self/btest.sh, self/stest.sh, self/wtest.sh, self/otest.sh, self/ytest.sh, self/ztest.sh,
# self/maptest.sh, self/reptest.sh, self/timetest.sh, self/wordtest.sh,
# self/allowtest.sh, self/findtest.sh, self/learntest.sh, self/worktest.sh,
# self/cmdtest.sh, self/jtest.sh, self/gtest.sh, self/grid.sh,
# self/ttest.sh, self/ctest.sh and self/atest.sh.  The last five take their files in
# parts, and JP10_JOBS parts run at once: 4 if not set, and fewer when there is little
# memory (self/jobs.sh).  The parts are the same for
# any number of jobs, and their counts are added up, so the totals are those of one run after
# another.  The times of the readers and the parsers are only a rough guide:
# other parts run too.
#
# No part may take longer than 1,200 seconds, and no build longer than 120, or than
# JP10_PART_LIMIT (self/part.sh): one that hangs is stopped, and the gate fails.

cd "$(dirname "$0")/.." || exit 2

# What a run writes goes in self/scratch, unless TMPDIR names another folder.
mkdir -p self/scratch
export TMPDIR="${TMPDIR:-self/scratch}"

JOBS=$(sh self/jobs.sh) || exit 2
CPARTS=24
APARTS=24
TPARTS=6
GPARTS=4
JPARTS=21
IPARTS=4
YPARTS=5
LPARTS=4

# Once, here: the parts read self/check while others run.
echo "building the JP10 checker"
sh self/part.sh build make -s jp10-seed self/where.j10 || exit 2
if [ -n "${JP10_BUILD_CHECK:-}" ]; then
    echo "jp10 build --check"
    sh self/part.sh build ./jp10-seed build --check self/check.j10 || exit 2
else
    sh self/part.sh build ./jp10-seed build self/check.j10 || exit 2
fi
# (the parts of jp10 learn have two programs of their own, and two in C)
sh self/part.sh build sh self/learntest.sh build || exit 2
export JP10_BUILT=1
# And what the parts need of the tests' own tools.  Each builds what it needs, for when it
# runs alone; but many at once would make one file together, and start it half written.
sh self/part.sh build make -s tests/tools/noreap tests/tools/stopat tests/tools/ptyrun tests/tools/nochld tests/tools/hashagree || exit 2

parts=$(mktemp -d)
trap 'rm -rf "$parts"' EXIT
export parts

# The largest files are in the first parts, which start first.
{
    k=0
    while [ "$k" -lt "$CPARTS" ]; do
        echo "ctest $k $CPARTS"
        k=$((k + 1))
    done
    echo "rtest 0 1"
    echo "ptest 0 1"
    echo "dtest 0 1"
    echo "itest 0 1"
    echo "utest 0 1"
    echo "htest 0 1"
    echo "ftest 0 1"
    echo "mtest 0 1"
    echo "ltest 0 1"
    echo "vtest 0 1"
    echo "etest 0 1"
    echo "qtest 0 1"
    echo "ntest 0 1"
    echo "ktest 0 1"
    echo "xtest 0 1"
    echo "btest 0 1"
    echo "stest 0 1"
    echo "wtest 0 1"
    echo "otest 0 1"
    echo "ztest 0 1"
    echo "maptest 0 1"
    echo "reptest 0 1"
    echo "timetest 0 1"
    echo "wordtest 0 1"
    echo "allowtest 0 1"
    echo "findtest 0 1"
    k=0
    while [ "$k" -lt "$LPARTS" ]; do
        echo "learntest $k $LPARTS"
        echo "worktest $k $LPARTS"
        echo "cmdtest $k $LPARTS"
        k=$((k + 1))
    done
    k=0
    while [ "$k" -lt "$YPARTS" ]; do
        echo "ytest $k $YPARTS"
        k=$((k + 1))
    done
    k=0
    while [ "$k" -lt "$JPARTS" ]; do
        echo "jtest $k $JPARTS"
        k=$((k + 1))
    done
    k=0
    while [ "$k" -lt "$IPARTS" ]; do
        echo "grid $k $IPARTS"
        k=$((k + 1))
    done
    k=0
    while [ "$k" -lt "$GPARTS" ]; do
        echo "gtest $((GPARTS - 1 - k)) $GPARTS"
        k=$((k + 1))
    done
    k=0
    while [ "$k" -lt "$TPARTS" ]; do
        echo "ttest $k $TPARTS"
        k=$((k + 1))
    done
    k=0
    while [ "$k" -lt "$APARTS" ]; do
        echo "atest $k $APARTS"
        k=$((k + 1))
    done
} > "$parts/work"

# (each with a limit on its time)
xargs -L 1 -P "$JOBS" sh self/part.sh "$parts" < "$parts/work"

# The parts of one script as one report.  A count is added up.  Anything else,
# such as a file that fails, is printed as it is.
report() {
    script=$1
    n=$2
    echo "$1 $2" >> "$parts/reported"
    bad=0
    k=0
    : > "$parts/all"
    while [ "$k" -lt "$n" ]; do
        status=$(cat "$parts/$script.$k.status" 2> /dev/null)
        cat "$parts/$script.$k.log" >> "$parts/all" 2> /dev/null
        if [ "$status" != 0 ]; then
            bad=1
            echo "self/$script.sh, part $k of $n: status ${status:-none}"
        fi
        k=$((k + 1))
    done
    awk '
        function item(s) { if (!(s in seen)) { seen[s] = 1; order[++n] = s } }
        /^(ok|failed|building the JP10 checker)$/ { next }
        /^(where and public|regs)$/ { item($0); next }
        /^[a-z-]+ [0-9]+$/ { item($1); count[$1] += $2; next }
        { print }
        END {
            for (i = 1; i <= n; i++) {
                s = order[i]
                if (s in count) print s, count[s]
                else print s
            }
        }
    ' "$parts/all"
    if [ "$bad" -ne 0 ]; then
        echo "failed"
        rstatus=1
    else
        echo "ok"
    fi
}

rstatus=0
echo "the reader"
report rtest 1
echo "the parser"
report ptest 1
echo "the command line"
report dtest 1
echo "make install"
report itest 1
echo "users and regs --probes"
report utest 1
echo "header"
report htest 1
echo "the rows of self/broken.sh"
report ftest 1
echo "memory"
report mtest 1
echo "the line map"
report ltest 1
echo "starting values for structs"
report vtest 1
echo "else if"
report etest 1
echo "a call in a test"
report qtest 1
echo "jp10 notes"
report ntest 1
echo "ask and asks"
report ktest 1
echo "loops in loops, 5,000 deep, and div with decimals"
report xtest 1
echo "functions that call each other, and two places that are one"
report stest 1
echo "what cannot be written"
report wtest 1
report otest 1
echo "the samples of jp10 time"
report ztest 1
echo "the line map, read"
report maptest 1
echo "the report of jp10 time"
report reptest 1
echo "jp10 time"
report timetest 1
echo "jp10 on a new computer"
report ytest "$YPARTS"
echo "the guardian"
report jtest "$JPARTS"
echo "self/check builds itself"
report btest 1
echo "jp10 upgrade and jp10 asks"
report gtest "$GPARTS"
echo "every instruction and every jump"
report grid "$IPARTS"
echo "what self/words.sh writes"
report wordtest 1
echo "what the two may do differently"
report allowtest 1
report findtest 1
echo "what learn reads of a C file"
report learntest "$LPARTS"
echo "what learn works out of it"
report worktest "$LPARTS"
echo "jp10 learn"
report cmdtest "$LPARTS"
echo "trap"
report ttest "$TPARTS"
# Against ./jp10-seed check, where, public and regs.
echo "the checker"
report ctest "$CPARTS"
# Against ./jp10-seed asm, and the .s, the program and the line map of a build.
echo "the assembly"
report atest "$APARTS"
# Whatever was started counts, also when nothing above reports it.
while read -r script k n; do
    [ "$(cat "$parts/$script.$k.status" 2> /dev/null)" = 0 ] && grep -qx "$script $n" "$parts/reported" && continue
    grep -qx "$script $n" "$parts/reported" || echo "self/$script.sh, part $k of $n: self/test.sh does not report it"
    rstatus=1
done < "$parts/work"
# A check that could not run is not a pass.
cat "$parts"/*.log | grep '^skip ' > "$parts/skips"
echo "skipped in all $(wc -l < "$parts/skips")"
if [ -s "$parts/skips" ]; then
    echo "Something they need is not here (a skip is not a pass; JP10_NO_SKIP=1 makes each one a failure):"
    sed 's/^skip /   /' "$parts/skips"
fi
exit "$rstatus"

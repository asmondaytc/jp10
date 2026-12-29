#!/bin/sh
# self/rtest.sh - the JP10 reader against the C reader.
#
#   sh self/rtest.sh
#
# For every .j10 file in the project, both readers must print the same words,
# with the same line numbers, and the same error for a file that does not read.
# tests/out is left out: the tests lock that folder.  A missing file, and
# a run with no file, are compared too.  At the end, the time each reader
# takes to read every file.

cd "$(dirname "$0")/.." || exit 2

# What a run writes goes in self/scratch, unless TMPDIR names another folder.
mkdir -p self/scratch
export TMPDIR="${TMPDIR:-self/scratch}"

echo "building the C reader"
gcc -std=c99 -Wall -Wextra -pedantic -O2 -I self/cread -o self/cread/read \
    self/cread/dump.c self/cread/read.c self/cread/common.c || exit 2

echo "building the JP10 reader"
make -s jp10-seed || exit 2
./jp10-seed build self/read.j10 || exit 2

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

find . \( -path ./tests/out -o -path ./.git -o -path ./self/scratch \) -prune -o -name '*.j10' -print \
    | sort > "$tmp/files"

fail=0
n=0

one() {
    path=$1
    ./self/cread/read "$path" > "$tmp/c.out" 2> "$tmp/c.err"
    cs=$?
    ./self/read "$path" > "$tmp/j.out" 2> "$tmp/j.err"
    js=$?
    if [ "$cs" != "$js" ] || ! cmp -s "$tmp/c.out" "$tmp/j.out" || ! cmp -s "$tmp/c.err" "$tmp/j.err"; then
        echo "differ: $path"
        echo "    C status $cs, JP10 status $js"
        fail=1
    fi
}

while IFS= read -r path; do
    one "$path"
    n=$((n + 1))
done < "$tmp/files"

one "/no/such/jp10-read-file.j10"
one "lib"
one "lib/"

./self/cread/read > "$tmp/c.out" 2> "$tmp/c.err"
cs=$?
./self/read > "$tmp/j.out" 2> "$tmp/j.err"
js=$?
if [ "$cs" != "$js" ] || ! cmp -s "$tmp/c.out" "$tmp/j.out" || ! cmp -s "$tmp/c.err" "$tmp/j.err"; then
    echo "differ: no file was given"
    fail=1
fi

# The time to read every file, with the printing thrown away.
seconds() {
    start=$(date +%s%N)
    while IFS= read -r path; do
        "$1" "$path" > /dev/null 2>&1 || true
    done < "$tmp/files"
    end=$(date +%s%N)
    awk -v s="$start" -v e="$end" 'BEGIN { printf "%.3f\n", (e - s) / 1000000000 }'
}

csec=$(seconds ./self/cread/read)
jsec=$(seconds ./self/read)

echo "files $n"
echo "C reader    $csec seconds"
echo "JP10 reader $jsec seconds"

if [ "$fail" -ne 0 ]; then
    echo "failed"
    exit 1
fi
echo "ok"

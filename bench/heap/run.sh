#!/bin/sh
# run.sh - the heap benchmark: JP10's heap beside C's malloc
#
#   sh bench/heap/run.sh [JP10]
#
# heapbench makes COUNT pieces of 1 to SIZE bytes, frees and makes 2 * COUNT
# of them in a scattered order, and frees them all.  Both programs must
# print the same sum.  For each size: the processor's time, the program's
# own and the system's, the median of 5 runs, and the peak memory, all from
# bench/measure.  To compare two versions of lib/heap.j10, give the jp10 of
# each.  Run it with nothing else running.  Results: bench/heap/RESULTS.md.
JP10=${1:-./jp10}
case $JP10 in /*) ;; *) JP10=$PWD/$JP10 ;; esac
cd "$(dirname "$0")" || exit 1
B=$(mktemp -d) || exit 1
trap 'rm -r "$B"' EXIT
trap 'exit 1' HUP INT TERM

cp heapbench.j10 "$B/" || exit 1
"$JP10" build "$B/heapbench.j10" || exit 1
gcc -std=c99 -O2 -o "$B/heapbench_c" heapbench.c || exit 1
gcc -O2 -static -nostdlib -fno-stack-protector -o "$B/measure" ../measure.c || exit 1

printf '%9s %8s   %-7s %9s %9s %11s\n' pieces "up to" "" "own ms" "system ms" "memory KiB"
while read -r count size; do
    for p in JP10 malloc; do
        exe=$B/heapbench
        [ $p = JP10 ] || exe=$B/heapbench_c
        for k in 1 2 3 4 5; do
            "$B/measure" "$B/stats" "$B/out.$p" "$exe" "$count" "$size"
            cat "$B/stats"
        done > "$B/all"
        [ "$(awk '$6 != 0' "$B/all")" = "" ] || { echo "$p failed on $count $size"; exit 1; }
        printf '%9s %8s   %-7s' "$count" "$size" $p
        for f in 2 3 4; do
            v=$(awk -v f=$f '{ print $f }' "$B/all" | sort -n | sed -n 3p)
            [ $f = 4 ] && printf ' %11d' "$v" || printf ' %9.1f' "$(awk -v v="$v" 'BEGIN { print v / 1000 }')"
        done
        echo
    done
    cmp -s "$B/out.JP10" "$B/out.malloc" || { echo "the sums differ on $count $size"; exit 1; }
done <<LIST
1000 100
100000 100
1000000 100
100000 2000
20000 30000
10000 200000
LIST

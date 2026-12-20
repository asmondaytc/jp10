#!/bin/sh
# run.sh - the primes benchmark: the same sieve in JP10, C and Python
#
#   sh bench/primes/run.sh [N] [JP10]
#
# Builds each, checks that all three count the same primes below N
# (20,000,000 if none is given), then gives for each:
#   time       the best of 5 runs for N, in milliseconds
#   memory     the peak resident memory for N (GNU time's %M), in KiB
#   start-up   the time of one run for N = 2, the average of 200, in ms
# C is built twice: with gcc -O2, and with -O2 -fno-tree-vectorize
# -fno-builtin, where gcc still writes each loop as it likes but uses no
# vector instructions; the zeroing loop still becomes memset.  JP10 writes
# each loop as it is written.  Run it with nothing else running.
N=${1:-20000000}
JP10=${2:-./jp10}
D=$(dirname "$0")
cd "$D" || exit 1
case $JP10 in /*) ;; *) JP10=$OLDPWD/$JP10 ;; esac

"$JP10" build primes.j10 || exit 1
gcc -std=c99 -O2 -o primes_c primes.c || exit 1
gcc -std=c99 -O2 -fno-tree-vectorize -fno-builtin -o primes_c_plain primes.c || exit 1

ms() { date +%s%N; }

run() {     # run NAME N: the program, with N
    case $1 in
        JP10)   ./primes "$2" ;;
        C)      ./primes_c "$2" ;;
        C-plain) ./primes_c_plain "$2" ;;
        Python) python3 primes.py "$2" ;;
    esac
}

a=$(run JP10 "$N"); b=$(run C "$N"); c=$(run Python "$N")
if [ "$a" != "$b" ] || [ "$a" != "$c" ]; then
    echo "the answers differ: JP10 $a, C $b, Python $c"
    exit 1
fi
echo "primes below $N: $a, the same from all three"
echo
printf '%-8s %10s %12s %12s\n' "" "time ms" "memory KiB" "start-up ms"
for p in JP10 C C-plain Python; do
    best=
    for k in 1 2 3 4 5; do
        t0=$(ms); run $p "$N" > /dev/null; t1=$(ms)
        t=$(( (t1 - t0) / 1000000 ))
        [ -z "$best" ] || [ $t -lt $best ] && best=$t
    done
    case $p in
        JP10)    mem=$( { /usr/bin/time -f %M ./primes "$N" > /dev/null; } 2>&1 ) ;;
        C)       mem=$( { /usr/bin/time -f %M ./primes_c "$N" > /dev/null; } 2>&1 ) ;;
        C-plain) mem=$( { /usr/bin/time -f %M ./primes_c_plain "$N" > /dev/null; } 2>&1 ) ;;
        Python)  mem=$( { /usr/bin/time -f %M python3 primes.py "$N" > /dev/null; } 2>&1 ) ;;
    esac
    t0=$(ms)
    k=0
    while [ $k -lt 200 ]; do run $p 2 > /dev/null; k=$((k + 1)); done
    t1=$(ms)
    start=$(awk -v t=$(( t1 - t0 )) 'BEGIN { printf "%.2f", t / 200 / 1000000 }')
    printf '%-8s %10d %12d %12s\n' $p "$best" "$mem" "$start"
done

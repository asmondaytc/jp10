#!/bin/sh
# run.sh - the primes benchmark: the same sieve in JP10, C and Python
#
#   sh bench/primes/run.sh [N] [JP10]
#
# Builds each, checks that all three count the same primes below N
# (20,000,000 if none is given), then gives for each:
#   time       the best of 5 runs for N, in milliseconds
#   memory     the peak resident memory for N, in KiB, from bench/measure
#              (the kernel's count, in steps of 64 pages; 0 is under 256)
#   start-up   the time of one run for N = 2, the average of 200, in ms
#   size       the program file in bytes (for Python, the script)
#   lines      lines that are not blank and not only a comment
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
gcc -O2 -static -nostdlib -fno-stack-protector -o measure ../measure.c || exit 1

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
printf '%-8s %10s %12s %12s %10s %6s\n' "" "time ms" "memory KiB" "start-up ms" "size" "lines"
for p in JP10 C C-plain Python; do
    best=
    for k in 1 2 3 4 5; do
        t0=$(ms); run $p "$N" > /dev/null; t1=$(ms)
        t=$(( (t1 - t0) / 1000000 ))
        [ -z "$best" ] || [ $t -lt $best ] && best=$t
    done
    case $p in
        JP10)    exe=./primes;         src=primes.j10; c='#' ;;
        C)       exe=./primes_c;       src=primes.c;   c='//' ;;
        C-plain) exe=./primes_c_plain; src=primes.c;   c='//' ;;
        Python)  exe=primes.py;        src=primes.py;  c='#' ;;
    esac
    if [ $p = Python ]; then
        ./measure stats.tmp /dev/null "$(command -v python3)" primes.py "$N"
    else
        ./measure stats.tmp /dev/null $exe "$N"
    fi
    mem=$(awk '{ print $4 }' stats.tmp)
    rm -f stats.tmp stats.tmp.err
    size=$(wc -c < $exe)
    lines=$(grep -v -e '^[[:space:]]*$' -e "^[[:space:]]*$c" $src | wc -l)
    t0=$(ms)
    k=0
    while [ $k -lt 200 ]; do run $p 2 > /dev/null; k=$((k + 1)); done
    t1=$(ms)
    start=$(awk -v t=$(( t1 - t0 )) 'BEGIN { printf "%.2f", t / 200 / 1000000 }')
    printf '%-8s %10d %12d %12s %10d %6d\n' $p "$best" "$mem" "$start" "$size" "$lines"
done

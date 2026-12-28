#!/bin/sh
# run.sh - each function of lib/bitops.j10 beside the one instruction it stands for
#
#   sh bench/bits/run.sh [JP10]
#
# Each kind of work (bitsbench.j10 says what they are) is a program of its own
# run.  They run by turns: every kind once in each of 21 rounds, in turned order
# every other round.  A round also runs "clock", rotates that wait for each
# other, one cycle each; the others are counted in its cycles, so a clock that
# changes from round to round does not matter.  The table has the middle of the
# rounds, and the middle half of them.  A chain's round has one xor beside the
# work ("loop", 1 cycle), which is taken off; the independent ones have two adds
# each, which are not.
#
# Run it with nothing else running.  A minute.  Results: RESULTS.md.
export LC_ALL=C
JP10=${1:-./jp10}
case $JP10 in /*) ;; *) JP10=$PWD/$JP10 ;; esac
cd "$(dirname "$0")" || exit 1
B=$(mktemp -d) || exit 1
trap 'rm -r "$B"' EXIT
trap 'exit 1' HUP INT TERM

cp bitsbench.j10 "$B/" || exit 1
"$JP10" build "$B/bitsbench.j10" || exit 1
gcc -std=c99 -O2 -o "$B/bitsbench_c" bitsbench.c || exit 1
gcc -O2 -static -nostdlib -fno-stack-protector -o "$B/measure" ../measure.c || exit 1
grep -q ' abm\| lzcnt' /proc/cpuinfo && grep -q ' popcnt' /proc/cpuinfo && grep -q ' bmi1' /proc/cpuinfo \
    || { echo "this processor lacks popcnt, lzcnt or tzcnt"; exit 1; }

count=10000000
works="count lead trail test set clear flip"
kinds="J:clock J:loop"
for w in $works; do kinds="$kinds J:$w C:$w J:4$w C:4$w"; done
back=
for k in $kinds; do back="$k $back"; done
r=0
while [ $r -lt 21 ]; do
    r=$((r + 1))
    [ $((r % 2)) = 1 ] && order=$kinds || order=$back
    for k in $order; do
        exe=$B/bitsbench
        [ "${k%%:*}" = J ] || exe=$B/bitsbench_c
        "$B/measure" "$B/stats" "$B/out.$k" "$exe" "${k#*:}" $count
        read -r wall user rest < "$B/stats"
        case $rest in *" 0") ;; *) echo "$k failed"; exit 1 ;; esac
        echo "$r $k $user"
    done
done > "$B/raw"
for w in $works; do
    cmp -s "$B/out.J:$w" "$B/out.C:$w" && cmp -s "$B/out.J:4$w" "$B/out.C:4$w" || { echo "the two differ on $w"; exit 1; }
done

echo "$(sed -n 's/^model name[^:]*: //p' /proc/cpuinfo | head -1), Linux $(uname -r), $(gcc --version | head -1)"
awk '$2 == "J:clock" { print $3 }' "$B/raw" | sort -n \
    | awk -v c=$count '{ v[NR] = $1 } END { printf "clock: %.2f GHz\n\n", 8 * c / v[int((NR + 1) / 2)] / 1000 }'
echo "| Cycles for each | each waits for the last | middle half | independent | middle half |"
echo "|---|---:|---:|---:|---:|"
row() {    # KIND NAME
    printf '| %s' "$2"
    for four in "" 4; do
        awk -v k="${1%%:*}:$four${1#*:}" -v four="$four" '
            $2 == "J:clock" { c[$1] = $3 / 8 } $2 == "J:loop" { l[$1] = $3 } $2 == k { t[$1] = $3 }
            END { for (r in t) print four ? t[r] / c[r] / 4 : (t[r] - l[r]) / c[r] }' "$B/raw" | sort -n \
            | awk '{ v[NR] = $1 } END { printf " | %.1f | %.1f to %.1f", v[11], v[6], v[16] }'
    done
    echo " |"
}
pair() { row "C:$1" "\`$2\`"; row "J:$1" "\`$3\`"; }
pair count popcnt count_bits
pair lead lzcnt leading_zeros
pair trail tzcnt trailing_zeros
pair test "bt, setc" bit_test
pair set bts bit_set
pair clear btr bit_clear
pair flip btc bit_flip

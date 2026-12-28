#!/bin/sh
# run.sh - lib/wide.j10 beside the one instruction it stands for, and beside div
#
#   sh bench/wide/run.sh [JP10]
#
# Each kind of work (widebench.j10 says what they are) is a program of its own
# run.  They run by turns: every kind once in each of 21 rounds, in turned order
# every other round.  A round also runs "clock", rotates that wait for each
# other, one cycle each; the others are counted in its cycles, so a clock that
# changes from round to round does not matter.  The table has the middle of the
# rounds, and the middle half of them.  A chain's round has one xor beside the
# work ("loop", 1 cycle), which is taken off; the independent ones have two adds
# each, which are not.
#
# Run it with nothing else running.  Half a minute.  Results: RESULTS.md.
export LC_ALL=C
JP10=${1:-./jp10}
case $JP10 in /*) ;; *) JP10=$PWD/$JP10 ;; esac
cd "$(dirname "$0")" || exit 1
B=$(mktemp -d) || exit 1
trap 'rm -r "$B"' EXIT
trap 'exit 1' HUP INT TERM

cp widebench.j10 "$B/" || exit 1
"$JP10" build "$B/widebench.j10" || exit 1
gcc -std=c99 -O2 -o "$B/widebench_c" widebench.c || exit 1
gcc -O2 -static -nostdlib -fno-stack-protector -o "$B/measure" ../measure.c || exit 1
objdump -d "$B/widebench_c" | awk '/<work>:/ { m = 1 } /^$/ { m = 0 }
    m && /[ \t]i?mulq? +%r[a-z0-9]+ *$/ { n++ } END { exit n != 15 }' \
    || { echo "gcc made no mulq of the C"; exit 1; }

count=30000000
kinds="J:clock J:loop J:high_u C:high_u J:high_i C:high_i J:ten C:ten J:div
       J:4high_u C:4high_u J:4high_i C:4high_i J:4ten C:4ten J:4div"
back=
for k in $kinds; do back="$k $back"; done
r=0
while [ $r -lt 21 ]; do
    r=$((r + 1))
    [ $((r % 2)) = 1 ] && order=$kinds || order=$back
    for k in $order; do
        exe=$B/widebench
        [ "${k%%:*}" = J ] || exe=$B/widebench_c
        "$B/measure" "$B/stats" "$B/out.$k" "$exe" "${k#*:}" $count
        read -r wall user rest < "$B/stats"
        case $rest in *" 0") ;; *) echo "$k failed"; exit 1 ;; esac
        echo "$r $k $user"
    done
done > "$B/raw"
for w in high_u high_i ten 4high_u 4high_i 4ten; do
    cmp -s "$B/out.J:$w" "$B/out.C:$w" || { echo "the two differ on $w"; exit 1; }
done
cmp -s "$B/out.J:ten" "$B/out.J:div" && cmp -s "$B/out.J:4ten" "$B/out.J:4div" || { echo "ten and div differ"; exit 1; }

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
row C:high_u "\`mulq\`, from C"
row J:high_u "\`mul_high_u64\`"
row C:high_i "\`imulq\`, from C"
row J:high_i "\`mul_high_i64\`"
row J:div "\`div 10\`"
row J:ten "by 10 with \`mul_high_u64\` and \`shr\`"
row C:ten "by 10 with \`mulq\` and \`shrq\`, from C"

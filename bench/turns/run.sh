#!/bin/sh
# run.sh - two translators by turns: how much longer does the new one take?
#
#   sh bench/turns/run.sh OLD NEW [RAW]     measure, and show the tables
#   sh bench/turns/run.sh show RAW          the tables of the runs in RAW
#
# OLD and NEW are commits.  COMMIT is its ./jp10, and COMMIT:self its self/check, so
# "d7134d4 ce4f872:self" compares the two languages.  The programs are those of
# PROGRAMS, a commit too, or else of NEW.  RAW gets one line for each run
# (tests/out/turns/raw if it is not said).
#
# Each round runs every command once with both, and the two change places in each
# round, so what changes slowly on the computer meets both.  A round's difference
# is NEW less OLD; the table has the middle of them.  Two runs of this script at
# different times can differ by more than a millisecond: do not compare those.
#
#   check, asm   the command as it is
#   translate    build, with stand-ins for as, ld and gcc that copy what they made
#   build        build with the real tools
#
# The peak is of the largest process of all that ran: for the translator's own look
# at translate.  user and system are the processor's, of all processes together.
#
# It waits until no test runs.  A round in which one began, or in which other
# programs took more than half a core, is not counted.  (For hello and dupes it is
# a whole core, as this script itself is among them.)  Some 12 minutes.
#
#   CASES="hello dupes"   only those of hello dupes jpterm mdedit self
#   SHARE=0.1             a tenth of the runs
#   TRIAL=1               wait for nothing and count every round
export SHELL=/bin/sh LC_ALL=C
unset JP10_TEST_BUILD JP10_SYSCALLS JP10_BUILT
die() { echo "run.sh: $*" >&2; exit 2; }
real=$PATH
folder() { case $1 in hello|dupes) echo tests ;; self) echo self ;; *) echo "apps/$1" ;; esac; }
program() { case $1 in self) echo check ;; *) echo "$1" ;; esac; }
rounds() {
    case $1 in hello) n=300 ;; dupes) n=100 ;; jpterm) n=30 ;; *) n=12 ;; esac
    awk -v n=$n -v s="${SHARE:-1}" 'BEGIN { n = int(n * s); print n < 4 ? 4 : n }'
}
who() { case $1 in old) echo "$W/old/$old_is" ;; *) echo "$W/new/$new_is" ;; esac; }
heavy() { pgrep -f '^(/bin/)?(make|sh|bash) (.*/)?(check|test|sabotage|self/[a-z]*(test|broken)[.]sh)( |$)' > /dev/null; }
busy() { awk '/^cpu / { print $2 + $3 + $4 + $7 + $8 }' /proc/stat; }     # in 1/100 s
now() { awk '{ print int($1 * 100) }' /proc/uptime; }
others() { top -b -d 5 -n 2 -w 200 | awk '/^top/ { k++ } k == 2 && $9 + 0 >= 1 && $1 + 0 > 0 { print "#   " $9 " " $12 }'; }

# unpack COMMIT FOLDER, install COMMIT[:self] FOLDER: say which program it is
unpack() { mkdir -p "$2" && git archive "$1" | tar -x -C "$2" || die "cannot unpack $1"; }
install() {
    case $1 in *:self) is=self/check ;; *) is=jp10 ;; esac
    unpack "${1%:self}" "$W/$2.src"
    make -s -C "$W/$2.src" install DIR="$W/$2" > "$W/said" 2>&1 || { tail -5 "$W/said" >&2; die "$1 does not build"; }
    [ -x "$W/$2/$is" ] || die "$1 has no $is"
}

prepare() {
    rm -rf "$W"
    mkdir -p "$W/real" "$W/fake" "$W/tmp"
    gcc -O2 -static -nostdlib -fno-stack-protector -o "$W/measure" bench/measure.c || exit 2
    install "$old" old; old_is=$is
    install "$new" new; new_is=$is
    unpack "$programs" "$W/programs"
    if [ -f "$W/programs/self/check.j10" ]; then
        # self/where.j10 is written by make
        make -s -C "$W/programs" install DIR="$W/where" > "$W/said" 2>&1 || die "$programs does not build"
        cp "$W/where/self/where.j10" "$W/programs/self/"
    else
        cases=$(echo " $cases " | sed 's/ self / /')
        echo "$programs has no self/check.j10: it is left out" >&2
    fi
    for tool in as ld gcc; do
        kept=program
        [ $tool != as ] || kept=object
        printf '#!/bin/sh\n%s "$@" || exit\nwhile [ "$1" != -o ]; do shift; done\ncp "$2" "$KEEP/%s"\n' "$(command -v $tool)" $kept > "$W/real/$tool"
        printf '#!/bin/sh\nwhile [ "$1" != -o ]; do shift; done\nexec cp "$KEEP/%s" "$2"\n' $kept > "$W/fake/$tool"
        chmod +x "$W/real/$tool" "$W/fake/$tool"
    done
    for case in $cases; do
        for t in old new; do
            d=$W/at/$case.$t
            mkdir -p "$d"
            cp "$W/programs/$(folder $case)"/*.j10 "$d/"
            (cd "$d" && TMPDIR=$W/tmp KEEP=$d PATH=$W/real:$real "$(who $t)" build "$(program $case).j10" > said 2>&1) \
                || { head -5 "$d/said" >&2; die "$t does not build $case of $programs"; }
            for part in .text .rodata .data; do
                objcopy -O binary --only-section=$part "$d/program" "$d/part$part" 2> /dev/null
                cat "$d/part$part" 2> /dev/null
            done > "$d/made"
        done
        cmp -s "$W/at/$case.old/made" "$W/at/$case.new/made" || echo "# $case: the two make different code or data"
    done
}

take() {
    export TMPDIR="$W/tmp"
    k=0
    while [ -z "$TRIAL" ] && [ $k -lt 3 ]; do       # one run may follow another
        if heavy; then k=0; else k=$((k + 1)); fi
        sleep 10
    done
    echo "# begun $(date '+%F %T'): old $old, new $new, programs of $programs${SHARE:+, SHARE=$SHARE}${TRIAL:+, A TRIAL: nothing was waited for}"
    echo "# $(sed -n 's/^model name[^:]*: //p' /proc/cpuinfo | head -1), Linux $(uname -r), $(as --version | head -1)"
    echo "# load $(cat /proc/loadavg); the most of the processor in 5 s, in % of a core:"
    others
    echo "# case command who round wall_ns user_us sys_us peak_kb faults status"
    for case in $cases; do
        r=0 tries=0 want=$(rounds $case)
        while [ $r -lt "$want" ]; do
            waited=
            while [ -z "$TRIAL" ] && heavy; do
                [ -n "$waited" ] || echo "# $(date +%T) waits for a test"
                waited=1
                sleep 10
            done
            tries=$((tries + 1))
            [ $tries -le $((want * 2)) ] || { echo "# $case: only $r quiet rounds"; break; }
            r=$((r + 1)) b0=$(busy) t0=$(now)
            : > "$W/round"
            if [ $((r % 2)) = 1 ]; then both="old new"; else both="new old"; fi
            for how in check asm translate build; do
                for t in $both; do
                    at=$W/at/$case.$t cmd=$how path=$real
                    [ $how != translate ] || { cmd=build path=$W/fake:$real; }
                    [ $cmd != build ] || rm -f "$at/$(program $case)"
                    (cd "$at" && KEEP=$at PATH=$path exec "$W/measure" "$W/stats" "$W/out" "$(who $t)" $cmd "$(program $case).j10") \
                        || die "measure does not work"
                    read -r line < "$W/stats"
                    case $line in *" 0") ;; *) head -3 "$W/stats.err" >&2; die "$t: $cmd of $case failed: $line" ;; esac
                    echo "$case $how $t $r $line" >> "$W/round"
                done
            done
            # all of the processor's time less ours, in cores
            other=$(awk -v b=$(($(busy) - b0)) -v t=$(($(now) - t0)) '
                { own += ($6 + $7) / 10000 } END { printf "%.2f", (t > 0) ? (b - own) / t : 0 }' "$W/round")
            echo "#round $case $r others $other"
            limit=0.5
            case $case in hello|dupes) limit=1 ;; esac
            if [ -z "$TRIAL" ] && { heavy || awk -v o="$other" -v l=$limit 'BEGIN { exit !(o > l) }'; }; then
                sed 's/^/#not counted: /' "$W/round"
                r=$((r - 1))
            else
                cat "$W/round"
            fi
        done
    done
    echo "# ended $(date '+%F %T'), load $(cat /proc/loadavg)"
}

# The numbers of standard input: how many, least, a quarter, middle, three quarters, most
middle='function q(p,  x, i) { x = 1 + (NR - 1) * p; i = int(x); return v[i] + (x - i) * (v[i < NR ? i + 1 : i] - v[i]) }
    { v[NR] = $1 } END { if (NR) print NR, v[1], q(.25), q(.5), q(.75), v[NR] }'
form='function ms(x) { return sprintf((x < 100 && x > -100) ? "%.2f" : "%.0f", x) }'

show() {
    grep '^# ' "$1" | grep -v 'case command'
    awk '/^#round/ { n[$2]++; s[$2] += $5; if ($5 > m[$2]) m[$2] = $5 } /^#not/ { bad++ }
        END { for (c in n) printf "others, %s: %.2f cores on average, %.2f at most, of %d rounds\n", c, s[c] / n[c], m[c], n[c]
              printf "rounds not counted: %d\n", bad / 8 }' "$1"
    echo
    echo "| | | runs | wall ms | middle half | least to most | user | system | peak MB |"
    echo "|---|---|---:|---:|---:|---:|---:|---:|---:|"
    for case in self mdedit jpterm dupes hello; do for how in check asm translate build; do for t in old new; do
        for col in 5 6 7 8; do
            awk -v c=$case -v h=$how -v t=$t -v k=$col '$1 == c && $2 == h && $3 == t { print $k }' "$1" | sort -n | awk "$middle"
        done | awk -v name="$case $how | $t" "$form"'
            NR == 1 { wall = $1 " | " ms($4 / 1e6) " | " ms($3 / 1e6) " to " ms($5 / 1e6) " | " ms($2 / 1e6) " to " ms($6 / 1e6) }
            NR == 2 { u = ms($4 / 1e3) } NR == 3 { s = ms($4 / 1e3) }
            NR == 4 { printf "| %s | %s | %s | %s | %.1f |\n", name, wall, u, s, $4 / 1024 }'
    done; done; done
    echo
    echo "New less old, round by round. The two halves are every other pair of rounds. A"
    echo "difference is one only when both halves show it, and it is well above what they"
    echo "differ by; with few rounds (SHARE) even that can be chance."
    echo
    echo "| | wall ms | middle half | in its two halves | user and system ms | peak MB |"
    echo "|---|---:|---:|---:|---:|---:|"
    for case in self mdedit jpterm dupes hello; do for how in check asm translate build; do
        awk -v c=$case -v h=$how '$1 == c && $2 == h { w[$3, $4] = $5; u[$3, $4] = $6 + $7; p[$3, $4] = $8; if ($4 > n) n = $4 }
            END { for (i = 1; i <= n; i++) print i, (w["new", i] - w["old", i]) / 1e6, (u["new", i] - u["old", i]) / 1e3, (p["new", i] - p["old", i]) / 1024 }' "$1" > "$1.diff"
        {
            cut -d' ' -f2 "$1.diff" | sort -n | awk "$middle"
            # (pairs of rounds, so that each half has both orders)
            for half in 0 1; do awk -v half=$half 'int(($1 - 1) / 2) % 2 == half { print $2 }' "$1.diff" | sort -n | awk "$middle"; done
            cut -d' ' -f3 "$1.diff" | sort -n | awk "$middle"
            cut -d' ' -f4 "$1.diff" | sort -n | awk "$middle"
        } | awk -v name="$case $how" "$form"' { m[NR] = ms($4) } NR == 1 { half = ms($3) " to " ms($5) }
            END { if (NR == 5) printf "| %s | %s | %s | %s and %s | %s | %s |\n", name, m[1], half, m[2], m[3], m[4], m[5] }'
    done; done
    rm -f "$1.diff"
}

if [ "$1" = show ]; then
    [ -f "$2" ] || die "there is no file $2"
    show "$2"
    exit
fi
[ $# = 2 ] || [ $# = 3 ] || die "usage: sh bench/turns/run.sh OLD NEW [RAW], or: show RAW"
old=$1 new=$2 raw=${3:-tests/out/turns/raw}
case $raw in /*) ;; *) raw=$PWD/$raw ;; esac
cd "$(dirname "$0")/../.." || exit 2
programs=${PROGRAMS:-${new%:self}}
for c in "${old%:self}" "${new%:self}" "$programs"; do
    git rev-parse --verify -q "$c^{commit}" > /dev/null || die "there is no commit $c"
done
W=$PWD/tests/out/turns
cases=${CASES:-hello dupes jpterm mdedit self}
prepare > "$PWD/tests/out/turns.made" || exit
{ cat "$PWD/tests/out/turns.made"; take; } > "$W/raw.new" || exit
rm "$PWD/tests/out/turns.made"
mkdir -p "$(dirname "$raw")" && mv "$W/raw.new" "$raw" || exit
show "$raw"

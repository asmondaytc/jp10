#!/bin/sh
# run.sh - dupes in JP10, nasmkit, C++ and Python, one thread each
#
#   sh bench/dupes/run.sh [--quick] [--keep-data]
#
# nasmkit's benchmark with JP10 added (cpp/ and python/ are nasmkit's
# files, as they are) and SHA-256 left out, since JP10's dupes has none.
# Python hashes with hashlib's SHA-256, which is C code: its xxh64 in plain
# Python takes minutes.  nasmkit's dupes is found as the tests find it:
# NASMKIT_DUPES, else dupes in PATH.
#
# It builds everything, makes the data in /dev/shm (2.4 GB, so the disk is
# not measured; removed afterwards), checks that every program prints
# exactly the same, then measures each with bench/measure (the kernel's own
# accounting, from a launcher with no C library, so its own memory does not
# count).  The tables give the median of the runs after one warm-up run.
#
# Then for JP10 alone, where dupes spends its time: a copy that times its
# own stages (stages.sh).  And the hash on 1 GiB in memory (hashspeed.j10),
# against nasmkit's C++.
# Results: bench/dupes/RESULTS.md, but a quick run only shows them.  Run it with nothing else running.
QUICK= KEEP=
for a in "$@"; do
    case $a in
        --quick) QUICK=" --quick" ;;
        --keep-data) KEEP=1 ;;
        *) echo "usage: run.sh [--quick] [--keep-data]"; exit 2 ;;
    esac
done
export LC_ALL=C
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
B=$HERE/build
JP10=$ROOT/jp10
DATA=/dev/shm/jp10-bench
W=/dev/shm/jp10-bench-work
NK=${NASMKIT_DUPES:-$(command -v dupes)}
PY=$(command -v python3)
SETS="empty small mixed large"
t_start=$(date +%s)

die() { echo "run.sh: $*" >&2; exit 1; }
[ -x "$NK" ] || die "nasmkit's dupes is needed: set NASMKIT_DUPES, or put dupes in PATH"
[ -x "$PY" ] || die "python3 is needed, for the Python side of the comparison"

# ---- building ----
echo "building ..."
rm -rf "$B" "$W"
mkdir -p "$B/stages" "$W" || exit 1
trap 'rm -rf "$W"; [ -n "$KEEP" ] || rm -rf "$DATA"' EXIT
trap 'exit 1' HUP INT TERM
make -s -C "$ROOT" jp10 || exit 1
gcc -O2 -static -nostdlib -fno-stack-protector -o "$B/measure" "$ROOT/bench/measure.c" || exit 1
cp "$ROOT/tests/dupes.j10" "$HERE/hashspeed.j10" "$HERE/gen_data.j10" "$B/" || exit 1
sh "$HERE/stages.sh" < "$B/dupes.j10" > "$B/stages/dupes.j10" || exit 1
for f in dupes stages/dupes hashspeed gen_data; do "$JP10" build "$B/$f.j10" || exit 1; done
for f in dupes hashspeed; do
    g++ -O2 -std=c++20 -o "$B/${f}_cpp" "$HERE/cpp/$f.cpp" -lcrypto || exit 1
done

# ---- the data ----
if [ ! -d "$DATA/mixed" ]; then
    echo "making the data ..."
    rm -rf "$DATA"
    mkdir -p "$DATA/empty" "$DATA/large" || exit 1
    (cd "$DATA" && seq 0 399 | sed 's|^|small/d|' | xargs mkdir -p \
        && for i in $(seq 0 96); do for k in $(seq 0 12); do echo "mixed/dir$i/sub$k"; done; done | xargs mkdir -p \
        && "$B/gen_data") || die "the data could not be made"
    for i in $(seq 0 400 7999); do          # a few hard links
        f=$DATA/mixed/dir$((i % 97))/sub$((i % 13))/file$i
        ln "$f" "$f.hardlink" || exit 1
    done
fi

# ---- the programs ----
PROGRAMS="jp10 nasmkit cpp python nasmkit-all"
title() {
    case $1 in
        jp10) echo "JP10" ;;
        nasmkit) echo "nasmkit, 1 thread" ;;
        cpp) echo "C++ -O2" ;;
        python) echo "Python (hashlib SHA-256)" ;;
        nasmkit-all) echo "nasmkit, all threads" ;;
    esac
}
# once PROGRAM FOLDER: run it; its output in $W/out, what it took in $W/stats
once() {
    case $1 in
        jp10) set -- "$B/dupes" -j 1 -p "$2" ;;
        stages) set -- "$B/stages/dupes" -j 1 -p "$2" ;;
        nasmkit) set -- "$NK" -j 1 -p "$2" ;;
        cpp) set -- "$B/dupes_cpp" --hash xxh64 -p "$2" ;;
        python) set -- "$PY" "$HERE/python/dupes.py" -p "$2" ;;
        nasmkit-all) set -- "$NK" -p "$2" ;;
    esac
    "$B/measure" "$W/stats" "$W/out" "$@" || die "measure could not run $1"
}
reps() {    # SET: how many runs
    case $1$QUICK in
        "empty --quick") echo 30 ;; "large --quick") echo 2 ;; *--quick) echo 3 ;;
        empty) echo 200 ;; large) echo 5 ;; *) echo 10 ;;
    esac
}
# many PROGRAM SET: a warm-up run, then the counted ones, a line for each in
# $W/runs and what they wrote to standard error in $W/errs
many() {
    once "$1" "$DATA/$2"
    : > "$W/runs"
    : > "$W/errs"
    k=$(reps "$2")
    while [ "$k" -gt 0 ]; do
        once "$1" "$DATA/$2"
        cat "$W/stats" >> "$W/runs"
        cat "$W/stats.err" >> "$W/errs"
        k=$((k - 1))
    done
}
# median N FILE: of column N
median() {
    awk -v c="$1" '{ print $c }' "$2" | sort -n \
        | awk '{ v[NR] = $1 } END { printf "%.1f\n", NR % 2 ? v[(NR + 1) / 2] : (v[NR / 2] + v[NR / 2 + 1]) / 2 }'
}
# ms NANOSECONDS: as shown in the tables
ms() { awk -v t="$1" 'BEGIN { if (t < 1e9) printf "%.2f ms", t / 1e6; else printf "%.2f s", t / 1e9 }'; }
of() { awk -v a="$1" -v b="$2" "BEGIN { printf \"$3\", a / b }"; }

R=$W/results
{
    echo "# dupes: JP10, nasmkit, C++ and Python"
    echo
    echo "$(sed -n 's/^model name[^:]*: //p' /proc/cpuinfo | head -1), Linux $(uname -r); $("$JP10" --version);" \
        "$(g++ --version | head -1); $("$PY" --version). Written by bench/dupes/run.sh$QUICK."
    echo
    echo "Data in /dev/shm (memory), so the disk is not measured. Each program was checked to print exactly" \
        "what JP10's dupes prints before it was timed. Median of the measured runs after one warm-up run; the" \
        "range is the fastest and slowest. Peak memory is the kernel's (wait4), counted in steps of 64 pages, so" \
        "a very small program shows as under 0.3 MiB. One thread each; nasmkit on all its threads ($(nproc)" \
        "here) is an extra column. Python hashes with hashlib's SHA-256 (C code), as nasmkit's benchmark does:" \
        "xxh64 in plain Python takes minutes."
    echo
} > "$R"

echo "checking that every program agrees ..."
for s in small mixed large; do
    for p in $PROGRAMS stages; do
        once $p "$DATA/$s"
        code=$(awk '{ print $6 }' "$W/stats")
        [ "$code" = 0 ] || die "$p on $s exited with $code: $(cat "$W/stats.err")"
        [ $p != jp10 ] || cp "$W/out" "$W/want.$s"
        cmp -s "$W/out" "$W/want.$s" || die "$p on $s printed something else than JP10"
    done
    [ -s "$W/want.$s" ] || die "no program found a duplicate in $s"
done

{ echo "## The duplicate finder"; echo; } >> "$R"
for s in $SETS; do
    case $s in
        empty) what="an empty folder: starting up and exiting" ;;
        small) what="40,000 files of 0-8 KiB: the cost per file" ;;
        mixed) what="8,000 files, $(($(du -sb "$DATA/mixed" | cut -f1) / 1048576)) MiB, sizes as found on a real disk" ;;
        large) what="24 files of 64 MiB, all hashed in full: throughput" ;;
    esac
    [ $s = empty ] || what="$what ($(wc -l < "$W/want.$s") lines of output)"
    printf '%s\n' "### $s: $what" "" \
        "| Program | Wall time | vs JP10 | User CPU | System CPU | Peak memory | Page faults |" \
        "|---|---|---|---|---|---|---|" >> "$R"
    for p in $PROGRAMS; do
        echo "  $s  $(title $p)"
        many $p $s
        wall=$(median 1 "$W/runs")
        [ $p != jp10 ] || base=$wall
        lo=$(sort -n "$W/runs" | head -1 | cut -d' ' -f1)
        hi=$(sort -n "$W/runs" | tail -1 | cut -d' ' -f1)
        kib=$(median 4 "$W/runs")
        [ "$kib" = 0.0 ] && mem="under 0.3 MiB" || mem=$(of "$kib" 1024 "%.1f MiB")
        echo "| $(title $p) | $(ms "$wall") ($(ms "$lo")-$(ms "$hi")) | $(of "$wall" "$base" "%.2fx") |" \
            "$(ms "$(median 2 "$W/runs")e3") | $(ms "$(median 3 "$W/runs")e3") | $mem |" \
            "$(median 5 "$W/runs" | cut -d. -f1) |" >> "$R"
    done
    echo >> "$R"
done
{ echo "Start-up is the empty folder: everything a run costs before it has a file to look at."; echo; } >> "$R"

# ---- where JP10's dupes spends its time ----
echo "  stages ..."
: > "$W/stages"
for s in small mixed large; do
    many stages $s
    echo "$s whole $(median 1 "$W/runs")" >> "$W/stages"
    for k in walk sort group_sort hash compare other report free; do
        sed -n "s/^stages .*\\b$k=\\([0-9]*\\).*/\\1/p" "$W/errs" > "$W/one"
        [ "$(wc -l < "$W/one")" = "$(reps $s)" ] || die "the timing copy gave no time for $k on $s"
        echo "$s $k $(median 1 "$W/one")" >> "$W/stages"
    done
done
{
    echo "## Where JP10's dupes spends its time"
    echo
    echo "A copy of dupes.j10 that reads the clock between its stages (bench/dupes/stages.sh) and prints the" \
        "same; median of the runs for each stage. Sorting by group is shown on its own, as it takes every file," \
        "also those in no group, which nasmkit's compare skips."
    echo
    awk '
        function ms(t) { return t < 1e9 ? sprintf("%.2f ms", t / 1e6) : sprintf("%.2f s", t / 1e9) }
        { t[$1, $2] = $3 }
        END {
            print "| Stage | small | mixed | large |\n|---|---|---|---|"
            n = split("walk=walking the folders (getdents64, newfstatat)|sort=sorting: by inode twice, by key three times, the groups|group_sort=sorting by group: every file, also those in no group|hash=hashing: the first 4096 bytes, then whole files|compare=comparing byte by byte|other=the rest of matching: links, runs, groups|report=the report: printing|free=giving the memory back|whole=the whole run, start to exit", row, "|")
            m = split("small mixed large", set, " ")
            for (i = 1; i <= n; i++) {
                k = substr(row[i], 1, index(row[i], "=") - 1)
                line = "| " substr(row[i], index(row[i], "=") + 1)
                for (j = 1; j <= m; j++) {
                    line = line " | " ms(t[set[j], k])
                    if (k != "whole") line = line sprintf(" (%.0f%%)", 100 * t[set[j], k] / t[set[j], "whole"])
                }
                print line " |"
            }
        }' "$W/stages"
    echo
} >> "$R"

# ---- the hash in memory ----
echo "  hash speed ..."
best() {    # PROGRAM: its hash, without zeros in front, and its best speed
    k=0
    while [ $k -lt "$([ -n "$QUICK" ] && echo 1 || echo 5)" ]; do "$1"; k=$((k + 1)); done \
        | awk '$1 == "xxh64" { sub(/^0*/, "", $2); h = $2; if ($3 + 0 > b) b = $3 + 0 } END { print h, b }'
}
j=$(best "$B/hashspeed")
c=$(best "$B/hashspeed_cpp")
[ -n "${j% *}" ] && [ "${j% *}" = "${c% *}" ] || die "the hashes differ: JP10 $j, C++ $c"
{
    printf '%s\n' "## The hash: xxh64 over 1 GiB in memory" "" "| Program | xxh64 |" "|---|---|" \
        "| JP10 | $(of "${j#* }" 1000 "%.2f") GB/s |" "| C++ -O2 | $(of "${c#* }" 1000 "%.2f") GB/s |" "" \
        "Both gave the same hash." ""
} >> "$R"

# ---- sizes and lines ----
echo "  sizes ..."
size() { wc -c < "$1"; }
stripped() { strip -s -o "$W/stripped" "$1"; size "$W/stripped"; }
# code COMMENT FILE...: the lines that hold code, and all lines
code() {
    c=$1
    shift
    cat "$@" | awk -v c="$c" '{ sub(/^[ \t\r]+/, "") } $0 != "" && index($0, c) != 1 { n++ } END { print n + 0, NR }'
}
lines() { echo "${1% *} (${1#* })"; }                       # "N ALL"
both() { echo "$((${1% *} + ${2% *})) ($((${1#* } + ${2#* })))"; }
libs=$(sed -n "s|^use \\([a-z0-9_]*\\).*|$ROOT/lib/\\1.j10|p" "$ROOT/tests/dupes.j10")
own=$(code '#' "$ROOT/tests/dupes.j10")
with=$(code '#' $libs)
kib() { of "$1" 1024 "%.1f KiB"; }
mib() { of "$1" 1048576 "%.2f MiB"; }
{
    printf '%s\n' "## Size and lines of code" "" \
        "Lines of code: lines that are not blank and not only a comment; all lines in brackets." "" \
        "| Program | The program file | Stripped | With what it needs to run | Lines of code |" "|---|---|---|---|---|"
    echo "| JP10 | $(kib "$(size "$B/dupes")") | $(kib "$(stripped "$B/dupes")") | $(mib "$(size "$B/dupes")")" \
        "(static: nothing else) | $(lines "$own"); with the $(echo $libs | wc -w) libraries it uses: $(both "$own" "$with") |"
    app=$(dirname "$(dirname "$(realpath "$NK")")")
    nroot=$(dirname "$(dirname "$app")")
    if [ -d "$app/src" ]; then
        own=$(code ';' "$app"/src/* "$app"/include/*)
        inc=
        for n in $(cat "$app"/src/* "$app"/include/* | sed -n 's/^%include "\([A-Za-z0-9_]*\)\.inc".*/\1/p' | sort -u); do
            [ "$n" = dupes ] && continue
            for f in "$nroot/include/$n.inc" "$nroot/lib/$n.asm"; do [ ! -f "$f" ] || inc="$inc $f"; done
        done
        with=$(code ';' $inc)
        said="$(lines "$own"); with the $(echo $inc | wc -w) library files it includes: $(both "$own" "$with")"
    else
        said="its source was not found beside it"
    fi
    echo "| nasmkit | $(kib "$(size "$NK")") | $(kib "$(stripped "$NK")") | $(mib "$(size "$NK")") (static: nothing else) | $said |"
    total=$(size "$B/dupes_cpp")
    for f in $(ldd "$B/dupes_cpp" | grep -o '/[^ ]*'); do total=$((total + $(size "$(realpath "$f")"))); done
    echo "| C++ -O2 | $(kib "$(size "$B/dupes_cpp")") | $(kib "$(stripped "$B/dupes_cpp")") | $(mib $total)" \
        "(with its shared libraries, from ldd) | $(lines "$(code // "$HERE/cpp/dupes.cpp")") |"
    f=$HERE/python/dupes.py
    echo "| Python | $(kib "$(size "$f")") (the script) | - | $(mib "$("$PY" "$f" --footprint)")" \
        "(python3, its libraries and every module it loaded) | $(lines "$(code '#' "$f")") |"
    echo
    echo "nasmkit's dupes is the whole app: it also deletes, links and asks (-D, -L, -i) and runs threads, which" \
        "JP10's dupes parses and refuses. C++ and Python do report mode only, with no options."
    echo
    echo "The whole benchmark took $(($(date +%s) - t_start)) s."
} >> "$R"
[ -n "$QUICK" ] || cp "$R" "$HERE/RESULTS.md" || exit 1    # a quick run only shows it
echo
cat "$R"

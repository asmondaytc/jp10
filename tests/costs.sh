#!/bin/sh
# costs.sh - does jp10 build take more memory or work than tests/costs.limits says?
#
#   sh tests/costs.sh memory JP10 FOLDER [OTHER]         the peak, in KB
#   sh tests/costs.sh instructions JP10 FOLDER [OTHER]   the processor's, by perf
#   sh tests/costs.sh perf                               can perf count here?
#   sh tests/costs.sh limits                             write tests/costs.limits anew
#
# Prints one line, and ends with 1 when it is over the limit, and with 3 when it is
# under one of 25% (below).  With OTHER, another jp10, the limit is 5% more than
# OTHER takes here (for the broken copies).
#
# The program is always the same: tests/costs.awk writes it, 39,500 lines in 9
# files.  as and ld work once, before anything is measured; then stand-ins copy
# what they made, so only jp10 counts.  Not the time: beside other tests that
# doubles, and these two numbers stay the same to 1% and to 0.1%.
#
# The limit is 5% over the number in tests/costs.limits where the setup is the one
# it was measured on, which that file names: gcc and the C library.  With another
# one of the two it is 25%, and the tests count that as a skip.  The kernel and the
# processor do not count: no instruction of the kernel is in the number, the peak is
# the same with its large pages and without (another kernel was not tried), and the C
# library is told to take the same routines on every processor.  (By itself it takes
# others on an older one, which is 3.7% more instructions.)
#
# To raise a limit: sh tests/costs.sh limits, and the commit says the old number,
# the new one and why.  It prints both.
export SHELL=/bin/sh LC_ALL=C
unset JP10_TEST_BUILD JP10_SYSCALLS JP10_BUILT
cd "$(dirname "$0")/.." || exit 2
limits=tests/costs.limits
die() { echo "costs.sh: $*"; exit 2; }
real=$PATH

setup() {
    echo "gcc $(gcc --version | head -1)"
    echo "libc $(getconf GNU_LIBC_VERSION 2> /dev/null), $(ldd --version 2>&1 | head -1)"
}

# The C library's routines for any x86-64, whatever the processor has and its caches are
same=glibc.cpu.hwcaps
same=$same=-AVX512F,-AVX512VL,-AVX512BW,-EVEX,-AVX2,-AVX,-ERMS,-FSRM,-BMI2,-BMI1,-SSE4_2,-SSSE3,-SSE4_1,-LZCNT,-MOVBE,-POPCNT,-RTM,-XSAVEC,-XSAVE
same=$same:glibc.cpu.x86_non_temporal_threshold=0xc0000
same=$same:glibc.cpu.x86_rep_movsb_threshold=0x1000000:glibc.cpu.x86_rep_stosb_threshold=0x1000000

can_count() { [ "$(perf stat -x, -e instructions:u true 2>&1 | grep -c '^[1-9][0-9]*,.*instructions')" = 1 ]; }

# prepare JP10 FOLDER: the program, and what as and ld make of it
prepare() {
    rm -rf "$2"
    mkdir -p "$2/real" "$2/stand-in" "$2/tmp" || die "cannot write $2"
    F=$(cd "$2" && pwd)
    export TMPDIR="$F/tmp"
    gcc -O2 -static -nostdlib -fno-stack-protector -o "$F/measure" bench/measure.c || die "measure.c does not build"
    awk -v dir="$F" -v files=8 -v blocks=36 -f tests/costs.awk
    for tool in as ld; do
        printf '#!/bin/sh\n%s "$@" || exit\nwhile [ "$1" != -o ]; do shift; done\ncp "$2" "%s/%s.made"\n' \
            "$(command -v $tool)" "$F" $tool > "$F/real/$tool"
        printf '#!/bin/sh\nwhile [ "$1" != -o ]; do shift; done\nexec cp "%s/%s.made" "$2"\n' "$F" $tool > "$F/stand-in/$tool"
        chmod +x "$F/real/$tool" "$F/stand-in/$tool"
    done
    PATH=$F/real:$real "$1" build "$F/costs.j10" > "$F/said" 2>&1 || die "it does not build the program: $(head -1 "$F/said")"
}

# count WHAT JP10: the least of 3
count() {
    least=
    for k in 1 2 3; do
        rm -f "$F/costs"
        if [ $1 = memory ]; then
            PATH=$F/stand-in:$real "$F/measure" "$F/stats" "$F/out" "$2" build "$F/costs.j10" || die "measure does not work"
            read -r _ _ _ got _ status < "$F/stats"
            [ "$status" = 0 ] || die "status $status: $(head -1 "$F/stats.err")"
        else
            GLIBC_TUNABLES=$same PATH=$F/stand-in:$real perf stat -x, -e instructions:u -o "$F/stats" "$2" build "$F/costs.j10" > "$F/out" 2>&1 \
                || die "it failed under perf: $(head -1 "$F/out")"
            got=$(sed -n 's/^\([0-9]*\),.*instructions.*/\1/p' "$F/stats")
        fi
        [ -n "$got" ] || die "no number for the $1"
        [ -n "$least" ] && [ "$least" -le "$got" ] || least=$got
    done
    echo "$least"
}

case $1 in
perf) can_count ;;
memory|instructions)
    [ -n "$2" ] && [ -n "$3" ] || die "usage: sh tests/costs.sh $1 JP10 FOLDER [OTHER]"
    prepare "$2" "$3"
    now=$(count $1 "$2") || { echo "$now"; exit 2; }
    if [ -n "$4" ]; then
        was=$(count $1 "$4") || { echo "$was"; exit 2; }
        percent=5 by="more than another jp10"
    else
        was=$(sed -n "s/^$1 //p" $limits)
        [ -n "$was" ] || die "$limits has no line for the $1"
        setup > "$F/setup"
        other=$(sed -n '/^\(gcc\|libc\) /p' $limits | awk -v here="$F/setup" '
            BEGIN { while ((getline line < here) > 0) have[line] = 1 }
            !($0 in have) { list = list (list == "" ? "" : ", ") $1 }
            END { if (NR != 2) list = "not all is named"; print list }')
        if [ -z "$other" ]; then percent=5 by="the setup of costs.limits"; else percent=25 by="another setup: $other"; fi
    fi
    awk -v what=$1 -v now="$now" -v was="$was" -v percent=$percent -v by="$by" 'BEGIN {
        unit = (what == "memory") ? "KB" : "million"
        size = (what == "memory") ? 1 : 1e6
        more = (now - was) * 100 / was
        printf "%.0f %s, %+.1f%% from %.0f; the limit is %d%%, %s", now / size, unit, more, was / size, percent, by
        if (more < -percent) printf " (much less: write %s anew, or it can be lost again unseen)", "costs.limits"
        print ""
        exit (more > percent) ? 1 : (percent == 25) ? 3 : 0 }' ;;
limits)
    [ -x ./jp10 ] || die "make jp10 first"
    can_count || die "perf cannot count instructions here"
    prepare "$PWD/jp10" tests/out/costs-limits
    memory=$(count memory "$PWD/jp10") && instructions=$(count instructions "$PWD/jp10") || die "$memory $instructions"
    for what in memory instructions; do
        eval "new=\$$what"
        echo "$what: $(sed -n "s/^$what //p" $limits 2> /dev/null) -> $new"
    done
    {
        echo "# What jp10 build takes for the program of tests/costs.awk, and where that was"
        echo "# measured.  Written by: sh tests/costs.sh limits.  The commit that changes a number"
        echo "# says the old one, the new one and why."
        echo "# (On $(sed -n 's/^model name[^:]*: //p' /proc/cpuinfo | head -1), Linux $(uname -r): these two do not count.)"
        setup
        echo "memory $memory"
        echo "instructions $instructions"
    } > "$limits.new" && mv "$limits.new" $limits ;;
*) die "usage: see the top of tests/costs.sh" ;;
esac

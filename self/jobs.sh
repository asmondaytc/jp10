#!/bin/sh
# self/jobs.sh - how many jobs self/test.sh and self/broken.sh run at once.
#
#   sh self/jobs.sh [FILE]
#
# 4, or JP10_JOBS, but no more than the memory has room for: 2 GB each, as in
# tests/run_tests.sh.  ./jp10-seed took 1.9 GB for self/check.j10 when four at once were
# part of what filled the memory on December 25, 2026; since then 0.8 GB, in the test
# build.  Always 1 at least.  The memory is what
# /proc/meminfo has available now, or FILE, for a test.  The number goes to
# stdout, and a line that says why to stderr.

most=${JP10_JOBS:-4}
case $most in
    *[!0-9]*|0*) echo "JP10_JOBS is a number from 1" >&2; exit 2 ;;
esac
kb=$(awk '$1 == "MemAvailable:" { print $2 }' "${1:-/proc/meminfo}")
case $kb in
    ''|*[!0-9]*) echo "jobs: 1 (cannot tell how much memory is available)" >&2; echo 1; exit 0 ;;
esac
jobs=$((kb / 2097152))
[ "$jobs" -le "$most" ] || jobs=$most
[ "$jobs" -ge 1 ] || jobs=1
echo "jobs: $jobs (at most $most, and one for each 2 GB of the $((kb / 1024)) MB available)" >&2
echo "$jobs"

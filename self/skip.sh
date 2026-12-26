# self/skip.sh - a check that cannot run here says so.  Read by the scripts of the gate:
#
#   . self/skip.sh
#   if has gdb "WHAT IS LEFT OUT WITHOUT IT"; then ...; fi
#   if not_root "WHAT ROOT CANNOT TEST"; then ...; fi
#   ...
#   echo "skipped $skipped"
#
# As in tests/run_tests.sh: each prints a line, "skip  WHAT (it needs ...)", and is
# counted, and with JP10_NO_SKIP=1 it is a failure.  self/test.sh adds the counts up and
# lists the lines again at its end.  self/ftest.sh sees to it that no script looks for a
# tool or for root in another way.

skipped=0

skip() {    # WHAT NEEDS
    if [ "${JP10_NO_SKIP:-}" = 1 ]; then
        echo "FAIL $1: it would be skipped, and JP10_NO_SKIP is set (it needs $2)"
        # (the scripts count in one or the other)
        fail=$((${fail:-0} + 1))
        failed=$((${failed:-0} + 1))
        return
    fi
    skipped=$((skipped + 1))
    echo "skip  $1 (it needs $2)"
}

has() {     # TOOL WHAT
    command -v "$1" > /dev/null && return 0
    skip "$2" "$1"
    return 1
}

not_root() {    # WHAT
    [ "$(id -u)" = 0 ] || return 0
    skip "$1" "a user other than root"
    return 1
}

# gone.sh - read by the window tests, for the end of the program in the window.
#
# gone PROCESS: has it ended?  It has ten seconds, a broken copy too.  A broken one
# that must be stopped after that was not tested (untested, in tests/run_tests.sh),
# but in a part that is about the end itself, PART=ends.
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
gone() {
    gone_tries=0
    while kill -0 "$1" 2> /dev/null; do
        gone_tries=$((gone_tries + 1))
        if [ $gone_tries -ge 200 ]; then
            [ -z "$JP10_STOPPED" ] || [ "$PART" = ends ] \
                || echo "stopped in ${0##*/}: still there 10 seconds after it should have ended" >> "$JP10_STOPPED"
            return 1
        fi
        sleep 0.05
    done
}

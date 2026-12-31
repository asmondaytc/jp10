# display.sh - what x11.sh and term.sh have in common: read by them, with their
# own arguments DIR KIND PART, WHO is tested, and T, the folder this is in.
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
D=$(cd "$1" && pwd)
KIND=$2
PART=$3
W="$D/$PART"
rm -rf "$W"
mkdir -p "$W/home"

pass() { echo "pass $WHO: $1 ($KIND build)"; }
fail() {
    echo "FAIL $WHO: $1 ($KIND build)"
    shift
    printf '%s\n' "$@" | sed 's/^/      /'
    [ "$JP10_BROKEN" != 1 ] || exit 0   # a broken copy: that is enough
}
# What is wrong in a check that has many parts, for its fail to say; a broken
# copy stops at the first
wrong=
tell() {
    wrong="$wrong|$*"
    [ "$JP10_BROKEN" != 1 ] || fail "$(printf '%s\n' "$*" | head -1)" "$*"
}
# A tmux that does not start is no fault of jpterm's: does "$tm", tmux with its
# socket and settings, run a session?  If not, WHAT is skipped, with what it said.
tmux_starts() { # WHAT
    if $tm new-session -d -s starts "exec sleep 60" > "$W/tmux.said" 2>&1 \
        && $tm has-session -t starts >> "$W/tmux.said" 2>&1; then return 0; fi
    $tm kill-server 2> /dev/null
    echo "skip $WHO: $1 ($KIND build) -- a tmux that starts; $(tmux -V 2>&1 | head -1) said: $(head -1 "$W/tmux.said")"
    return 1
}
servers=
show=
# (-9: a broken copy may take no notice of less)
trap 'kill $servers 2> /dev/null; [ -z "$show" ] || kill -9 $show 2> /dev/null; rm -rf "$W/home"' EXIT
trap 'exit 1' HUP INT TERM
await() {       # until COMMAND works, ten seconds at most
    waited=0
    until "$@" > /dev/null 2>&1; do
        waited=$((waited + 1))
        [ $waited -lt ${TRIES:-200} ] || return 1
        sleep 0.05
    done
}
unset WAYLAND_DISPLAY XAUTHORITY DISPLAY
HOME="$W/home"
export HOME
server() {      # NAME XVFB'S OPTIONS: starts one; its number in $number, its process in $xvfb
    name=$1
    shift
    Xvfb -noreset -displayfd 3 -nolisten tcp "$@" 3> "$W/$name.display" > "$W/$name.log" 2>&1 &
    xvfb=$!
    servers="$servers $xvfb"
    # (20 seconds, for a broken copy too: a late Xvfb is no fault of the program's)
    k=0
    until [ -s "$W/$name.display" ] || [ $k -ge 400 ] || ! kill -0 $xvfb 2> /dev/null; do k=$((k + 1)); sleep 0.05; done
    number=$(cat "$W/$name.display")
    case $number in
        ''|*[!0-9]*) fail "Xvfb starts a display of its own" "$(tail -3 "$W/$name.log")"; exit 0 ;;
    esac
}
# One that is to be killed gets a number no other will take: what it leaves in
# /tmp is removed by that number, and must not be another server's by then.
own_number() { echo ":$((1000 + $$ % 50000))"; }
fake() {        # xfake's arguments: its number in $fake
    : > "$W/fake.display"
    "$D/xfake" "$@" > "$W/fake.display" 2> "$W/fake.err" &
    servers="$servers $!"
    k=0
    until [ -s "$W/fake.display" ] || [ $k -ge 2000 ] || ! kill -0 $! 2> /dev/null; do k=$((k + 1)); sleep 0.005; done
    fake=$(cat "$W/fake.display")
}

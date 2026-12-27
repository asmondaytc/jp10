#!/bin/sh
# compare.sh - the process library against what sh and env do (section 23,
# and the broken copies of section 12)
#
#   sh tests/process/compare.sh DRIVE TELL WITHC DIR
#
# DRIVE is tests/process/processdrive, TELL tests/tools/proctell and WITHC
# tests/process/withc, all built; DIR a new folder.  Each time processdrive
# must say "same": the same files open and signals ignored as before, no
# child left and nothing on the heap.  Prints "pass WHAT", or "FAIL WHAT"
# and the details, or "skip WHAT" when this user or computer cannot test it.
# A shell's job in the background ignores INT and QUIT, and so does all it
# starts: that would hide whether run_wait puts them back.
[ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ] && [ -n "$4" ] || { echo "usage: sh tests/process/compare.sh DRIVE TELL WITHC DIR" >&2; exit 2; }
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
if [ -z "$COMPARE_AGAIN" ] && env --default-signal=INT,QUIT true 2> /dev/null; then
    COMPARE_AGAIN=1 exec env --default-signal=INT,QUIT sh "$0" "$@"
fi
full() { case $1 in /*) echo "$1" ;; *) echo "$PWD/$1" ;; esac; }
SELF=$(full "$0"); DRIVE=$(full "$1"); TELL=$(full "$2"); WITHC=$(full "$3")
BOTHWAIT=$(dirname "$TELL")/bothwait
D=$4
rm -rf "$D"
mkdir -p "$D"
cd "$D" || exit 1

pass() { echo "pass $1"; }
fail() {
    echo "FAIL $1"
    shift
    printf '%s\n' "$@" | head -12 | sed 's/^/      /'
}
# limit COMMAND...: 30 seconds for it, and the signals ignored here are ignored
# there.  timeout itself loses some: HUP, INT, QUIT and TERM before coreutils
# 9.10, as on Ubuntu 24.04.
limit() {
    mask=0x$(sed -n 's/^SigIgn:[^0-9a-f]*//p' /proc/self/status)
    keep=
    for signal in HUP=1 INT=2 QUIT=3 ALRM=14 TERM=15 TTIN=21 TTOU=22; do
        [ $((mask >> (${signal#*=} - 1) & 1)) = 0 ] || keep="$keep,${signal%=*}"
    done
    if [ -n "$keep" ]; then set -- env --ignore-signal="${keep#,}" "$@"; fi
    timeout 30 "$@"
}
# drive MODE INPUT COMMAND...: processdrive's output in got, "same" in err
# (with 3 MB to write, the two can wait for each other for ever: bothwait sees that)
drive() {
    case $2 in
        big) limit "$BOTHWAIT" "$DRIVE" "$@" > got 2> err ;;
        *)   limit "$DRIVE" "$@" > got 2> err ;;
    esac
    ended=$?
}
# check WHAT: want and got are the same, and so is processdrive
check() {
    if [ $ended = 0 ] && cmp -s want got && [ "$(cat err)" = same ]; then
        pass "$1"
    else
        fail "$1" "processdrive ended with $ended, and said: $(head -c 300 err)" "$(diff want got 2>&1 | head -8 | cut -c1-200)"
    fi
}
counted() {     # STATUS FILE: what processdrive writes for that much output
    echo "status $1"
    echo "out $(wc -c < "$2")"
    cat "$2"
}

# ignored NUMBER, run by a shell that ignores that signal: what sh starts and
# what the three functions start ignore it too; says what is not so
ignored() {
    "$TELL" tell > plain < /dev/null
    grep -qx "ignored $1" plain || { echo "sh does not pass on signal $1"; return; }
    { cat plain plain; echo "status 7"; } > want
    "$DRIVE" wait - "$TELL" tell > got 2> err < /dev/null
    cmp -s want got && [ "$(cat err)" = same ] || echo "run_wait: $(diff want got | head -3) $(cat err)"
    counted 7 plain > want
    "$DRIVE" out - "$TELL" tell > got 2> err < /dev/null
    cmp -s want got && [ "$(cat err)" = same ] || echo "run_capture: $(diff want got | head -3) $(cat err)"
    # (processdrive starts it twice and waits for neither: a file for each, and both
    # have to end here, or the last could still write when the next signal is tried)
    rm -f told.* new.*
    "$DRIVE" forget - sh -c "'$TELL' tell > new.\$\$; mv new.\$\$ told.\$\$" > got 2> err < /dev/null
    n=0
    until [ "$(ls | grep -c '^told\.')" = 2 ] || [ $n = 100 ]; do sleep 0.1; n=$((n + 1)); done
    [ "$(cat told.* 2> /dev/null | grep -cx "ignored $1")" = 2 ] && [ "$(cat err)" = same ] || echo "run_forget: signal $1 is not ignored, $(cat err)"
}
if [ -n "$COMPARE_IGNORED" ]; then ignored "$COMPARE_IGNORED"; exit; fi

# ---- what the program is given ----
set -- "" "two  words" '*' '$HOME' "it's" "a
new line" '"'
"$TELL" tell "$@" > plain < /dev/null 2> /dev/null
{ cat plain plain; echo "status 7"; } > want
drive wait - "$TELL" tell "$@" < /dev/null
check "run_wait: the arguments, environment, open files and signals are what sh gives"
counted 7 plain > want
drive out - "$TELL" tell "$@" < /dev/null
check "run_capture: the arguments, environment, open files and signals are what sh gives"
env -i "$TELL" tell > plain < /dev/null 2> /dev/null
counted 7 plain > want
env -i "$DRIVE" out - "$TELL" tell > got 2> err < /dev/null
ended=$?
check "run_capture: an empty environment"
long=$(head -c 100000 /dev/zero | tr '\0' x)
LONG=$long "$TELL" tell > plain < /dev/null 2> /dev/null
counted 7 plain > want
LONG=$long "$DRIVE" out - "$TELL" tell > got 2> err < /dev/null
ended=$?
check "run_capture: an environment of more than 100,000 bytes"
# this program's own files 0, 1 and 2 may be closed
"$TELL" tell > plain < /dev/null 2> /dev/null
{ echo "status 7"; echo "out $(wc -c < plain)"; cat plain; echo "err 0"; } > want
limit "$DRIVE" both - "$TELL" tell > got 2> err <&-
ended=$?
check "run_capture: with standard input closed"
limit "$DRIVE" both - sh -c 'cat; echo to 1; echo to 2 >&2; exit 4' > got 2> err <&-
ended=$?
printf 'status 4\nout 5\nto 1\nerr 5\nto 2\n' > want
check "run_capture: the pipes are not mixed up with standard input closed"

# ---- how it ended ----
wrong=
for n in 0 1 2 77 126 127 128 200 255; do
    sh -c "exit $n"
    echo "status $?" > want
    drive wait - sh -c "exit $n"
    cmp -s want got && [ "$(cat err)" = same ] || wrong="$wrong exit $n: $(cat got err);"
    { cat want; echo "out 0"; } > want2
    drive out - sh -c "exit $n"
    cmp -s want2 got && [ "$(cat err)" = same ] || wrong="$wrong run_capture, exit $n: $(cat got err);"
done
for n in 1 2 3 6 9 13 15; do
    { (ulimit -c 0; "$TELL" end $n); echo "status $?" > want; } 2> /dev/null
    (ulimit -c 0; limit "$DRIVE" wait - "$TELL" end $n > got 2> err)
    cmp -s want got && [ "$(cat err)" = same ] || wrong="$wrong signal $n: $(cat got err);"
done
[ -z "$wrong" ] && pass "the status is sh's: 9 exit statuses and 7 signals" || fail "the status is sh's" "$wrong"

# ---- where it is found: as env does, which uses C's execvp ----
mkdir -p p/not p/folder/tool p/yes p/only here
printf '#!/bin/sh\necho not\n' > p/not/tool
printf '#!/bin/sh\necho yes "$0"\n' > p/yes/tool
printf '#!/bin/sh\necho here\n' > here/tool
echo text > p/only/locked
chmod 755 p/yes/tool here/tool
chmod 644 p/not/tool p/only/locked
deep=$(head -c 5000 /dev/zero | tr '\0' d)
wrong=
found() {       # PATH NAME: "none" for no PATH
    if [ "$1" = none ]; then set -- "-u PATH" "$2"; env -u PATH "$2" > plain 2> /dev/null
    else env PATH="$1" "$2" > plain 2> /dev/null; fi
    status=$?
    case $status in 127) status=-2 ;; 126) status=-13 ;; esac
    counted $status plain > want
    if [ "$1" = "-u PATH" ]; then env -u PATH "$DRIVE" out - "$2" > got 2> err
    else env PATH="$1" "$DRIVE" out - "$2" > got 2> err; fi
    cmp -s want got && [ "$(cat err)" = same ] || wrong="$wrong $(echo "$1" | cut -c1-60) $2: $(cat got err | tr '\n' ' ');"
    # run_exec: the program in processdrive's place, or its answer
    { [ $status -lt 0 ] && echo "status $status" || cat plain; } > want
    if [ "$1" = "-u PATH" ]; then env -u PATH "$DRIVE" exec - "$2" > got 2> err
    else env PATH="$1" "$DRIVE" exec - "$2" > got 2> err; fi
    ended=$?
    [ $status -ge 0 ] || status=0
    cmp -s want got && [ $ended = $status ] && [ ! -s err ] || wrong="$wrong run_exec, $(echo "$1" | cut -c1-60) $2: $ended $(cat got err | tr '\n' ' ');"
}
P=$PWD/p
found "$P/yes" tool
found "$P/not:$P/folder:$P/none:$P/yes" tool
found "$P/yes/tool:$P/yes" tool                 # a file where a folder should be
found "$P/$deep:$P/yes" tool                    # a folder too long for Linux
found "$P/none:$P/only" locked                  # there, but it may not be run
found "$P/only:$P/none" locked
found "$P/none" tool
found "" tool
found none true                                 # no PATH: /bin and /usr/bin
found "$P/yes" "$P/yes/tool"                    # a / in it: no search
found "$P/yes" ./tool
found "$P/yes" p/yes
found "$P/yes" ""
cd here
found "$P/none:" tool                           # an empty one: this folder
found ":$P/yes" tool
found "$P/none::$P/yes" tool
found "$P/yes:" tool
cd ..
[ -z "$wrong" ] && pass "the program is looked for as C's execvp does, by run_exec too (17 cases)" || fail "the program is looked for as C's execvp does" "$wrong"

# ---- input and output at the same time ----
head -c 3000000 /dev/urandom > big
"$TELL" flood 1000000 500000 < big > plain 2> plain.err
{ counted 0 plain; echo "err $(wc -c < plain.err)"; cat plain.err; } > want
drive both big "$TELL" flood 1000000 500000
check "run_capture: a million bytes each way at once, before it reads 3 MB, and nothing waits for ever"
counted 0 big > want
drive out big cat
check "run_capture: 3 MB of any bytes through cat come back the same"
printf 'status 0\nout 12\none\ntwo\nsix\n' > want
drive mixed - sh -c 'echo one; echo two >&2; echo six'
check "run_capture: one StrBuf takes both, in their order"
head -c 5 big > plain
counted 0 plain > want
drive out big head -c 5
check "run_capture: a program that stops reading does not end this one"
printf 'status 3\nout 0\n' > want
drive out big sh -c 'exec > /dev/null; rm -f kept; cat > kept; exit 3'
if cmp -s big kept; then
    check "run_capture: a program that closes its output still gets all of its input"
else
    fail "run_capture: a program that closes its output still gets all of its input" "$(ls -l kept)"
fi
printf 'status 0\nout 4\nend\n' > want
drive out - sh -c '(sleep 0.3; echo end) &'
check "run_capture: it waits for what a program left running still writes"
echo "status 0" > want
echo "out 0" >> want
limit "$DRIVE" out - sh -c 'echo said >&2' > got 2> err
ended=$?
[ "$(head -2 err | tr '\n' ' ')" = "said said " ] && sed -i 1,2d err
check "run_capture: with 0 for errors they go where this program's do"
printf 'status -22\nstatus -22\nstatus -22\nout 0\n' > want
drive bad - true
check "run_capture: a length below 0, or no StrBuf, is refused"

# ---- signals ----
printf 'status 4\n' > want
drive wait - sh -c 'kill -INT $PPID; kill -QUIT $PPID; exit 4'
check "run_wait: Ctrl+C is for the other program, not this one"
# a signal ignored when this program started stays ignored in the other one
for signal in HUP=1 INT=2 QUIT=3; do
    what=$(trap '' "${signal%=*}"; ignored "${signal#*=}")
    [ -z "$what" ] && pass "SIG${signal%=*} ignored before it starts is ignored in what it runs, as with sh" \
        || fail "SIG${signal%=*} ignored before it starts is ignored in what it runs" "$what"
done
mkdir -p nohup
what=$(COMPARE_IGNORED=1 nohup sh "$SELF" "$DRIVE" "$TELL" "$WITHC" "$PWD/nohup" 2>&1 < /dev/null)
[ -z "$what" ] && pass "under nohup what it runs ignores SIGHUP too, as with sh" \
    || fail "under nohup what it runs ignores SIGHUP too" "$what"
printf 'status 5\n' > want
env --ignore-signal=CHLD "$DRIVE" wait - sh -c 'exit 5' > got 2> err      # sh's trap does not
ended=$?
check "run_wait: the status is there when SIGCHLD is ignored"

# ---- forgotten ----
drive forget - "$TELL" where "$PWD/where"
printf 'status 0\n' > want
check "run_forget: it started"
n=0
until [ -s where ] || [ $n = 100 ]; do sleep 0.1; n=$((n + 1)); done
printf 'apart\n0 /dev/null\n1 /dev/null\n2 /dev/null\n' > want
cmp -s want where && pass "run_forget: a session of its own, and /dev/null for its input and output" \
    || fail "run_forget: a session of its own, and /dev/null for its input and output" "$(cat where)"
drive forget - sh -c "sleep 1; echo \$PPID >> '$PWD/late'"
early=$(cat late 2> /dev/null)
n=0
until [ "$(cat late 2> /dev/null | wc -l)" = 2 ] || [ $n = 100 ]; do sleep 0.1; n=$((n + 1)); done
[ -z "$early" ] && [ $n -lt 100 ] && pass "run_forget: this program goes on at once, and ends first" \
    || fail "run_forget: this program goes on at once, and ends first" "before: $early" "after: $(cat late)"
printf 'status -2\n' > want
drive forget - no-such-program
check "run_forget: a program that is not there is said"

# ---- no environment ----
# As a program whose file may be run but not read, whose /proc/self/environ is
# root's, and with an empty folder over /proc: not -13 and not -2.  Root reads
# the first, and a computer may not allow the second.
wrong=
tried=
none() {        # HOW COMMAND...: the start of a command line that ends in processdrive
    how=$1
    shift
    for mode in wait out forget; do
        rm -f ran
        echo "status -256" > want
        [ $mode = out ] && echo "out 0" >> want
        limit "$@" $mode - sh -c 'echo ran > ran' > got 2> err
        cmp -s want got && [ "$(cat err)" = same ] && [ ! -e ran ] || wrong="$wrong $how, $mode: $(cat got err | tr '\n' ' ');"
    done
    tried="$tried $how"
}
cp "$DRIVE" unreadable && chmod 111 unreadable
[ -r unreadable ] || none "may not be read" ./unreadable
rm -f unreadable
# shellcheck disable=SC2016
if unshare -rm sh -c 'mount -t tmpfs none /proc && [ ! -e /proc/self ]' 2> /dev/null; then
    none "no /proc" unshare -rm sh -c 'mount -t tmpfs none /proc && exec "$@"' sh "$DRIVE"
fi
what="with no environment to read it says -256, and starts nothing"
if [ -z "$tried" ]; then echo "skip $what"
elif [ -z "$wrong" ]; then pass "$what"
else fail "$what" "$wrong"; fi

drive words - x
{ echo "-256: the environment could not be read (/proc)"; echo "others: 0 not as error_text"; echo "-2: No such file or directory"; } > want
check "run_error_text: its own words for -256, and error_text's for the 5,255 others down to -5255"

# ---- too little of something ----
wrong=
for n in 4 5 6 7 8 9 10 11 12 16; do
    (ulimit -n $n; exec "$DRIVE" both - echo hello) > got 2> err
    case $(head -1 got) in "status 0"|"status -24"|"status 127") : ;; *) wrong="$wrong $n files: $(cat got);" ;; esac
    [ "$(tail -1 err)" = same ] || wrong="$wrong $n files: $(cat err);"
done
(ulimit -n 5; exec "$DRIVE" both - echo hello) > got 2> err
[ "$(head -1 got)" = "status -24" ] || wrong="$wrong 5 files are enough?"
[ -z "$wrong" ] && pass "with too few files left it says so, and leaves none open" || fail "with too few files left it says so" "$wrong"
echo "status -12" > want
(ulimit -v 65536; limit "$DRIVE" out - head -c 100000000 /dev/zero) > part 2> err
ended=$?
head -n 1 part > got
check "with too little memory for the output: -12, and nothing left"

# ---- with C ----
"$WITHC" > got 2> err
ended=$?
echo same > err
echo "held by C; -2 0" > want
check "in a program that uses C, its text comes out once"

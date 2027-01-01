#!/bin/sh
# self/jtest.sh - the guardian: however a command ends, nothing is left, and nothing that
# jp10 did not start is touched.  docs/papers/drop-c.md, "The JP10 side", has the tests
# by number, and self/guard.j10 what they are for.
#
#   sh self/jtest.sh [TRANSLATOR [PART]]
#
# The parts are below, at the end; JP10_PART="K N" takes one of them, for self/test.sh, and
# self/broken.sh names one with a TRANSLATOR to try.  Cases that mostly wait run side by
# side.  A signal is sent when something is there to be seen, and not after a time.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
ROOT=$PWD
C=$PWD/jp10-seed
J=$PWD/${1:-self/check}
if [ -z "${JP10_BUILT:-}" ] && [ $# = 0 ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
make -s tests/tools/noreap tests/tools/stopat tests/tools/ptyrun tests/tools/nochld || exit 2
NOREAP=$PWD/tests/tools/noreap
STOPAT=$PWD/tests/tools/stopat
PTYRUN=$PWD/tests/tools/ptyrun
NOCHLD=$PWD/tests/tools/nochld
d=$(TMPDIR="${TMPDIR:-self/scratch}" mktemp -d)
t=$(cd "$d" && pwd)
# What a broken translator leaves running goes too: all that works in this folder, which
# nobody else knows.
clean() {
    kill "$(cat "$t/watcher")"
    for id in $(pgrep .); do
        [ "$id" = $$ ] || case $(readlink "/proc/$id/cwd") in "$t"/*) kill -KILL "$id" ;; esac
    done
    chmod -R u+rwx "$t"
    rm -rf "$t"
}
trap 'clean 2> /dev/null' EXIT
export SHELL=/bin/sh TMPDIR="$t"
unset JP10_NO_GUARD
log=${JP10_GUARD_LOG:-$t/log}
[ -e "$log" ] || : > "$log"
fail=0
. self/skip.sh
calm="env --default-signal=HUP,INT,QUIT,PIPE,TERM"      # a job in the background ignores some

# is WHAT WANT GOT: one line, so that cases side by side can share the log.
is() {
    if [ "$2" = "$3" ]; then
        echo "ok $1" >> "$log"
    else
        printf 'FAIL %s: wanted [%s], got [%s]\n' "$1" "$2" "$3" | tr '\n' '~' | sed 's/~$/\n/' >> "$log"
    fi
}
number() { case $1 in HUP) echo 1 ;; INT) echo 2 ;; QUIT) echo 3 ;; ILL) echo 4 ;; KILL) echo 9 ;; PIPE) echo 13 ;; TERM) echo 15 ;; esac; }
now() { echo $(($(date +%s%N) / 1000000)); }

# Two things here can last for ever: a jp10, and a wait for something to happen.  Both have
# these seconds, by the clock: LONGEST at first, and once one of them reached it, AFTER for
# all the others, or a guardian that waits for ever would take this script past the limit that
# self/broken.sh has for all of it.  What is late after the first may only have been slow, and
# its line says so.  How the numbers were measured stands in the note of the commit: the
# slowest is meant to be, in part two, where each file is opened 0.4 seconds late (15 seconds).
LONGEST=45
AFTER=2
# (these two start no process: a wait here often has to see a moment that is soon over)
seconds() { read -r up_seconds _ < /proc/uptime; up_seconds=${up_seconds%.*}; }
limit() { given=$LONGEST; [ ! -e "$t/overdue" ] || given=$AFTER; }
# late SECONDS WHAT: a failure, by the name of its part
late() {
    note=
    [ ! -e "$t/overdue" ] || note=" (look at the first that was late: this one may only have been slow)"
    echo "FAIL part $(cat "$t/part"): not in $1 seconds: $2$note" >> "$log"
    : > "$t/overdue"
}
# until_true COMMAND...: true within that time, or it says so
until_true() {
    seconds
    begun=$up_seconds
    until "$@" 2> /dev/null; do
        seconds
        limit
        [ $((up_seconds - begun)) -lt $given ] || { late "$given" "it never came: $*"; return 1; }
        sleep 0.01
    done
}
# Most cases look at which process started which, so no run gets a timeout of its own: one
# watcher sees to all of them, and kills one that is late.  It goes by the folder, which no
# other jtest shares, and never by a name alone.
watch() {
    while kill -0 $$; do
        sleep 1
        limit
        for id in $(ps -eo pid=,etimes= | awk -v longest="$given" '$2 >= longest { print $1 }'); do
            case $(readlink "/proc/$id/exe") in "$J"|"$C"|"$t"/small/*|"$t"/copy/*) ;; *) continue ;; esac
            where=$(readlink "/proc/$id/cwd")
            case $where in "$t"/*) ;; *) continue ;; esac
            late "$given" "it did not end, in ${where#"$t"/}: $(tr '\0' ' ' < "/proc/$id/cmdline")"
            kill -KILL "$id"
        done
    done
}
# (no child of this shell, or each wait would wait for it too)
(watch > /dev/null 2>&1 & echo $! > "$t/watcher")
there() { [ -e "$1" ]; }
gone() { [ ! -e "$1" ]; }
runs() { case $(ps -o stat= -p "$1" 2> /dev/null) in ''|Z*) return 1 ;; esac; }

# place NAME: a folder for one case, and the shell goes there.  good.j10 ends with 5 and says
# so; bad.j10 has a mistake.
place() {
    p=$t/$1
    mkdir "$p" "$p/tmp" "$p/bin"
    cd "$p" || exit 2
    cp "$t/src/good.j10" "$t/src/bad.j10" .
    export TMPDIR="$p/tmp"
    # a program and its map hold the folder they were built in, so what is compared is too
    mkdir ref
    cp good.j10 ref/now.j10
    cp "$t/src/older.j10" good.j10
    for each in old new; do
        "$C" build good.j10 && mv good "ref/$each" && mv good.jplmap "ref/$each.jplmap"
        cp ref/now.j10 good.j10
    done
    PATH=$p/bin:$REAL_PATH
}
REAL_PATH=$PATH
# tool NAME LINES...: what stands in for as or ld in this place
tool() {
    one=$p/bin/$1
    shift
    { echo '#!/bin/sh'; echo "PATH=$REAL_PATH"; printf '%s\n' "$@"; } > "$one"
    chmod +x "$one"
}
# numbered COMMAND...: its number is in the file pid
numbered='echo $$ > pid; exec "$@"'

# state NAME: what stands beside NAME.j10, and in TMPDIR
state() {
    s=none
    if [ -e "$1" ] || [ -e "$1.jplmap" ]; then
        s=broken
        if cmp -s "$1" "ref/new" && cmp -s "$1.jplmap" "ref/new.jplmap"; then s=new; fi
        if cmp -s "$1" "ref/old" && cmp -s "$1.jplmap" "ref/old.jplmap"; then s=old; fi
    fi
    # shellcheck disable=SC2012
    echo "$s$(ls -d "$1".jplmap.* 2> /dev/null | tr '\n' ' ')$(ls -A tmp | tr '\n' ' ')"
}

mkdir "$t/src"
cat > "$t/src/good.j10" << 'END'
program good
use print

functions
    start()

code
function start {
    call print("it runs\n")
    call exit(5)
}
END
sed 's/it runs/an old one/; s/exit(5)/exit(6)/' "$t/src/good.j10" > "$t/src/older.j10"
sed 's/call print/call nosuch/' "$t/src/good.j10" > "$t/src/bad.j10"
# ---- 3. stopped anywhere ---------------------------------------------------------------
# stops WHAT OLD COMMAND...: the child killed at each of its system calls
stops() {
    what=$1; old=$2
    shift 2
    n=0
    while :; do
        n=$((n + 1))
        rm -f good good.jplmap
        [ "$old" = 0 ] || { cp -p "ref/old" good; cp -p "ref/old.jplmap" good.jplmap; }
        [ ! -e again ] || cp again z.j10
        "$STOPAT" child kill $n "$J" "$@" > out 2> err
        # gcc has files of its own in TMPDIR, cc and six letters.  Stopped between making one
        # and noting it, gcc leaves it: changeover.md, December 27, "gcc leaves".
        case $1 in header | learn) rm -f tmp/cc??????.* ;; esac
        case $(state good) in none|new) ;; old) [ "$old" = 1 ] || is "$what, killed at call $n" "" old ;;
            *) is "$what, killed at call $n: $(tail -n 1 err)" "nothing is left" "$(state good)" ;; esac
        [ -z "$(ls -d .jp10-* 2> /dev/null)" ] || is "$what, killed at call $n" "no .jp10-" "it is there"
        rm -f .jp10-*
        [ ! -e again ] || cmp -s again z.j10 || is "$what, killed at call $n: the file" "as it was" "not so"
        case $(tail -n 1 err) in *"call -1 of"*) break ;; esac
        [ $n -lt 2000 ] || break
    done
    is "$what, killed at each call: there are enough of them" 1 "$([ $n -gt 100 ] && [ $n -lt 2000 ] && echo 1)"
}
part_stops() {
    (place s1; stops build 0 build good.j10) &
    (place s2; stops "build over an old one" 1 build good.j10) &
    (place s3; stops run 0 run good.j10) &
    (place s4; stops users 0 users nosuch .) &
    (place s5; stops "users --check" 0 users --check nosuch .) &
    wait
}
part_header() {
    (place h1; stops header 0 header ctypes ctype.h) &
    (place h2; "$C" header ctypes ctype.h > again; cp again z.j10; stops "header --again" 0 header --again z.j10) &
    (place h3; echo 'long one(long a) { return a + 1; }' > one.c; stops learn 0 learn one.c) &
    wait
}

# ---- 4. signals --------------------------------------------------------------------------
# jp10 time holds the process for its program back until all is ready to measure.  When jp10 is
# stopped just then, that process ends by itself and the program never begins; nobody has waited
# for it, which only noreap can see.
# never_began: true when the program has not run, and what waited to become it is gone within
# this many milliseconds
GONE=5000
never_began() {
    ! grep -q 'it runs' out || return 1
    from=$(now)
    name=${J##*/}
    while :; do
        still=
        # (by name first: a look at every process there is takes a second on a busy computer)
        for id in $(pgrep -x "good|$(printf %.15s "$name")"); do
            [ "$(readlink "/proc/$id/cwd")" = "$p" ] || continue
            case $(readlink "/proc/$id/exe") in "$p/good") return 1 ;; "$J") still=1 ;; esac
        done
        [ -n "$still" ] || return 0
        [ $(($(now) - from)) -lt $GONE ] || return 1
        sleep 0.01
    done
}
# Or the program has run and ended, and jp10 is stopped before it has waited for it.  To know
# that from one that ends, or even begins, when jp10 is gone, jp10 is held still for a look.
# send_and_look SIGNAL WHO: WHO is as in kill, and jp10 is in pid; sets had_ended to the number of
# the program when that had ended before the signal, as a child of jp10, and still_ran when it ran
still_or_gone() { case $(ps -o stat= -p "$1") in ''|Z*|*T*) ;; *) return 1 ;; esac; }
send_and_look() {
    read -r it < pid
    kill -STOP "$it" 2> /dev/null
    had_ended= still_ran=
    # (no look before there is a program: the build goes on meanwhile, and would be over)
    if [ -e good ]; then
        until_true still_or_gone "$it"
        ps -o pid=,stat=,comm= --ppid "$it" > look
        had_ended=$(awk '$2 ~ /^Z/ && $3 == "good" { print $1 }' look)
        still_ran=$(awk '$2 !~ /^Z/ && $3 == "good" { print $1 }' look)
    fi
    env kill -"$1" -- "$2" 2> /dev/null      # the shell's own knows no --
    kill -CONT "$it" 2> /dev/null
}
# gone_by_itself ID: true when that process ends within GONE, and nobody here ends it
gone_by_itself() {
    from=$(now)
    while runs "$1"; do
        [ $(($(now) - from)) -lt $GONE ] || return 1
        sleep 0.01
    done
    [ -z "${GONE_TIMES:-}" ] || echo "$(($(now) - from))" >> "$GONE_TIMES"
}
# met_case SIGNAL TO STATUS: which case of jp10 time this was, in met; empty when it is none of
# them, and that is a failure.  Each has all it needs: the status, what is left, whether the
# program wrote its line, and whether the report is there.
met_case() {
    met=
    stopped=$((128 + $(number "$1")))
    wrote=$(grep -c '^it runs$' out)
    told=$(grep -c '^good ran for .* samples\{0,1\}, one for each ' out)
    case "$3 $(state good) $(cat left), $wrote $told" in
        "5 new , 1 1") met="to its end" ;;
        "$stopped none , 0 0") met="during the build" ;;
        "$stopped new , 0 0") met="before the program was there" ;;
        "$stopped new , "[01]" 1") # Ctrl+C and Ctrl+\ go to the program, and jp10 reports
            case "$1 $2" in "INT group"|"QUIT group") met="stopped, with a report" ;; esac ;;
        "$stopped new ended ${had_ended:-none}, 1 0") met="ended, not collected" ;;
        "$stopped new , 1 0") # the program was waited for, and all it wrote is there, and nothing else
            [ "$(cat out)" != "it runs" ] || met="collected, no report yet" ;;
        "$stopped new "*", "[01]" 0")
            if [ -n "$still_ran" ] && [ "$2" = one ]; then
                case $(cat left) in running|"ended $still_ran") ;; *) return ;; esac
                # it goes on without jp10, or has ended by itself since
                met="runs on"
                kill -KILL "$still_ran" 2> /dev/null
                until_true eval '! runs "$still_ran"' || met=
            elif [ -n "$still_ran" ]; then
                # its signal is on the way when jp10 ends, and it may still be there for a moment
                case $(cat left) in running|"ended $still_ran") ;; *) return ;; esac
                ! gone_by_itself "$still_ran" || met="stopped with the group"
            elif [ -z "$had_ended" ] && never_began; then
                met="never began"
            fi ;;
    esac
    [ -z "$met" ] || echo "$1 to $2: $met" >> "$t/met"
}
# hit SIGNAL TO [time]: at 50 moments over a build, to the guardian or to its group; with
# time over jp10 time, whose program is there by the last ones
hit() {
    sig=$1; to=$2; many=0
    do=${3:-build}; done=0
    [ $do = build ] || done=5
    for k in $(seq 1 50); do
        rm -f good good.jplmap pid left
        # shellcheck disable=SC2086
        "$NOREAP" left $calm sh -c "$numbered" sh setsid "$J" $do good.j10 > out 2>&1 &
        job=$!
        until_true [ -s pid ]
        read -r who < pid
        [ "$to" = one ] || who=-$who
        sleep "0.0$(printf '%03d' $((k * 5)))"
        had_ended=
        if [ $do = time ]; then send_and_look "$sig" "$who"
        else env kill -"$sig" -- "$who" 2> /dev/null; fi
        wait $job
        s=$?
        if [ $do = time ]; then
            met_case "$sig" "$to" "$s"
            is "time, $sig to $to, moment $k: it is one of the cases" "yes" \
                "$([ -n "$met" ] && echo yes || echo "$s $(state good) $(cat left), ended before: ${had_ended:-no}, ran: ${still_ran:-no}, out: $(tr '\n' '|' < out)")"
            [ "$met" = "to its end" ] || many=$((many + 1))
            continue
        fi
        case "$s $(state good) $(cat left)" in
            "$done new ") ;;
            "$((128 + $(number "$sig"))) none "|"$((128 + $(number "$sig"))) none"|"$((128 + $(number "$sig"))) new ") many=$((many + 1)) ;;
            *) is "$do, $sig to $to, moment $k" "$((128 + $(number "$sig"))) and nothing left" "$s $(state good) $(cat left)" ;;
        esac
        # (a program that is not there has not run)
        [ $do = build ] || [ "$(state good)" != none ] || is "$do, $sig to $to, moment $k: it is not run" 0 "$(grep -c 'it runs' out)"
    done
    is "$do, $sig to $to at 50 moments: enough of them came in time" 1 "$([ $many -gt 9 ] && echo 1)"
}
part_moments() {
    for sig in HUP INT QUIT PIPE TERM; do
        for to in one group; do (place "m$sig$to"; hit $sig $to) & done
    done
    wait
}

# held WHAT INJECT SEEN SIGNAL: the return of a call of the child's is late, and the signal comes
# meanwhile, to the guardian; SEEN is what tells that the call is done
held() {
    [ "$1" != "the old program" ] || { cp -p "ref/old" good; cp -p "ref/old.jplmap" good.jplmap; }
    # shellcheck disable=SC2086
    $calm strace -f -o trace -e "trace=${2%%:*}" -e "inject=$2" sh -c "$numbered" sh "$J" build good.j10 > out 2>&1 &
    job=$!
    case $1 in
        "the folder") until_true eval 'ls tmp | grep -q .' ;;
        "the map's file") until_true eval 'ls good.jplmap.??????' > /dev/null ;;
        *) until_true gone good ;;
    esac
    if [ "$4" = KILL ]; then
        read -r who < pid
        kill -KILL "$(tr -d ' ' < "/proc/$who/task/$who/children")"
    else
        kill -"$4" "$(cat pid)"
    fi
    wait $job
    is "$4 while the return of the call for $1 is late" "$((128 + $(number "$4"))) none" "$? $(state good)"
}
# both FIRST SECOND ROW NAME: two signals, with every removal 0.9 seconds long.  Gives the status.
both() {
    rm -f pid out
    tr=$J; [ "$4" = j ] || tr=$C
    # shellcheck disable=SC2086
    $calm strace -f -o trace -e trace=unlink,unlinkat,rmdir -e inject=unlink,unlinkat,rmdir:delay_exit=900000 \
        sh -c "$numbered" sh "$tr" build good.j10 > out 2>&1 &
    job=$!
    if [ "$3" = as ]; then
        until_true there up
        wait_for=0.5
    else
        # the new map, and then the first file of the folder gone
        until_true there good.jplmap
        until_true eval '[ "$(ls tmp/jp10-* | wc -l)" -lt 3 ]'
        wait_for=1
        [ "$3" = two ] || wait_for=0.2
    fi
    kill -"$1" "$(cat pid)"
    sleep $wait_for
    kill -"$2" "$(cat pid)" 2> /dev/null || echo "too late" >> out
    wait $job
    echo "$? $(state good) $(cat out)" > said
}
part_two() {
    has strace "signals while a call of the guardian's or the child's is late" || return
    for sig in HUP INT QUIT PIPE TERM; do
        (place "e1$sig"; held "the folder" mkdir:delay_exit=400000 '' $sig) &
        (place "e2$sig"; held "the map's file" openat:delay_exit=400000 '' $sig) &
        (place "e3$sig"; held "the old program" unlink:delay_exit=400000 '' $sig) &
    done
    (
        # INT comes after the last look, when TERM was read: it ends by TERM
        place later
        tool as ': > up' 'exec sleep 20'
        # shellcheck disable=SC2086
        $calm strace -o trace -e trace=rt_sigprocmask -e inject=rt_sigprocmask:delay_enter=700000:when=2 \
            sh -c "$numbered" sh "$J" build good.j10 > out 2>&1 &
        job=$!
        until_true there up
        kill -TERM "$(cat pid)"
        until_true eval '[ -z "$(ls tmp)" ]'
        sleep 0.2
        kill -INT "$(cat pid)"
        wait $job
        is "TERM, and INT after the last look" "143 none" "$? $(state good)"
    ) &
    for how in "" --block-signal=TERM; do
        (
            # TERM comes when the last look is done and all is removed: it ends the guardian all
            # the same, also when it was held back before jp10 began.  Each look takes longer
            # to come back than to look.
            place "after$how"
            # shellcheck disable=SC2086
            $calm env $how strace -o trace -e trace=poll -e inject=poll:delay_exit=600000:when=2+ \
                sh -c "$numbered" sh "$J" build good.j10 > out 2>&1 &
            job=$!
            until_true there good.jplmap
            until_true eval '[ -z "$(ls tmp)" ]'
            sleep 0.1
            kill -TERM "$(cat pid)"
            wait $job
            is "TERM after the last look $how" "143 new" "$? $(state good)"
        ) &
    done
    # A child that does not end by the first signal: it stands still.  9 after 2 seconds, and
    # at once after a second signal
    for row in one two; do
        (
            place "still$row"
            tool as "echo \$\$ > '$p/left'" ': > up' 'exec sleep 20'
            sh -c "$numbered" sh "$J" build good.j10 > out 2>&1 &
            job=$!
            until_true there up
            read -r who < pid
            read -r child < "/proc/$who/task/$who/children"
            kill -STOP "$child"
            # (kill comes back before it stands still, and TERM would be taken before STOP)
            until_true grep -q '^State:.T' "/proc/$child/status"
            began=$(now)
            kill -TERM "$who"
            [ $row = one ] || { sleep 0.3; kill -TERM "$who"; }
            wait $job
            s=$?
            took=$(($(now) - began))
            least=1900; most=3500
            [ $row = one ] || { least=250; most=1500; }
            late=
            [ $took -ge $least ] && [ $took -le $most ] || late="after $took ms"
            read -r left < left
            is "the child stands still, and TERM, $row" "143 none gone gone " "$s $(state good) $(runs "$child" && echo on || echo gone) $(runs "$left" && echo on || echo gone) $late"
            kill -KILL "$child" "$left" 2> /dev/null
        ) &
    done
    # never the old map alone
    (place e3KILL; held "the old program" unlink:delay_exit=400000 '' KILL) &
    wait
    for pair in "INT TERM" "TERM INT" "HUP TERM" "TERM HUP"; do
        for row in as two same; do
            for tr in c j; do
                # shellcheck disable=SC2086
                (set -- $pair; place "b$1$2$row$tr"; [ $row != as ] || tool as ': > up' 'exec sleep 20'; both "$1" "$2" $row $tr) &
            done
        done
    done
    wait
    for pair in "INT TERM" "TERM INT" "HUP TERM" "TERM HUP"; do
        # shellcheck disable=SC2086
        set -- $pair
        first=$((128 + $(number "$1"))); second=$((128 + $(number "$2")))
        low=$first; [ $low -lt $second ] || low=$second
        for tr in c j; do
            is "$pair, $tr: while as works, and in the first removal" "$first none " "$(cat "$t/b$1$2as$tr/said")"
            is "$pair, $tr: in the first removal and the second" "$first new " "$(cat "$t/b$1$2two$tr/said")"
            is "$pair, $tr: both in the first removal" "$low new " "$(cat "$t/b$1$2same$tr/said")"
        done
    done
}

# ---- 9. what a tool leaves ----------------------------------------------------------------
REAL_AS=$(command -v as)
# leaver LETTER THEN: an as that leaves something for 60 seconds, and then does THEN
leaver() {
    name=sleep
    case $1 in
        A) tool as "trap '' TERM" "echo \$\$ > '$p/left'" ": > '$p/up'" 'sleep 60' 'sleep 60' ;;
        B) tool as 'sleep 60 &' "echo \$! > '$p/left'" "$2" ;;
        C) tool as "setsid sh -c 'echo \$\$ > \"$p/left.new\"; mv \"$p/left.new\" \"$p/left\"; exec sleep 60' &" \
                "while [ ! -e '$p/left' ]; do sleep 0.01; done" "$2" ;;
        E) tool as "trap 'echo late > \$(ls -d \"$p\"/tmp/jp10-*)/late; exit 1' TERM" "echo \$\$ > '$p/left'" ": > '$p/up'" \
                'while :; do sleep 0.05; done' ;;
        D|F)
            [ "$1" = D ] || name='a ) b'
            cp "$(command -v sleep)" "$p/bin/$name"
            tool as "sh -c 'trap \"\" TERM; echo \$\$ > \"$p/left\"; : > \"$p/up\"; exec \"$p/bin/$name\" 60' &" "exec '$p/bin/$name' 60" ;;
    esac
}
# leaves LETTER ROW WHERE WANT: WHERE is alone, server, nolist or both.  WANT is the status, the
# most it may take in ms, and whether what was left runs on.
leaves() {
    row=$2
    case $row in
        good) leaver "$1" "exec '$REAL_AS' \"\$@\"" ;;
        fails) leaver "$1" 'exit 1' ;;
        later) leaver "$1" "exec '$REAL_AS' \"\$@\""; tool ld ": > '$p/up'" 'exec sleep 60' ;;
        *) leaver "$1" ;;
    esac
    before=:
    case $3 in server|both) before='sleep 60 & echo $! > server' ;; esac
    refuse=
    case $3 in nolist|both) refuse="strace -o trace -e trace=open -e inject=open:error=ENOENT:when=$LIST+" ;; esac
    began=$(now)
    # shellcheck disable=SC2086
    $calm $refuse sh -c "$before; $numbered" sh "$J" build good.j10 > out 2>&1 &
    job=$!
    case $row in
        later|term|twice)
            until_true there up
            until_true [ -s left ]
            began=$(now)
            kill -TERM "$(cat pid)"
            [ $row != twice ] || { sleep 0.3; began=$(now); kill -TERM "$(cat pid)" 2> /dev/null; } ;;
    esac
    wait $job
    s=$?
    took=$(($(now) - began))
    read -r id < left
    after=gone
    if runs "$id"; then after=on; kill -KILL "$id"; fi
    here=
    if [ -e server ]; then
        here=" the server gone"
        read -r id < server
        if runs "$id"; then here=; kill -KILL "$id"; fi
    fi
    # shellcheck disable=SC2086
    set -- "$1, $row, $3" $4
    late=
    [ $took -le "$3" ] || late=" after $took ms"
    [ $row = good ] && files=new || files=none
    is "a tool: $1" "$2 $files $4" "$s $(state good) $after$here$late"
}
part_leaves() {
    has strace "what a tool leaves, where the list of children cannot be read" || return
    (
        place list
        strace -o trace -e trace=open "$J" build good.j10
        k=$(grep -n '/children"' trace | cut -d: -f1 | head -n 1)
        grep '^open(' trace | grep -n '/children"' | cut -d: -f1 | head -n 1 > "$t/which"
        is "the list of children is read before the fork" 1 "$([ -n "$k" ] && echo 1)"
    )
    LIST=$(cat "$t/which")
    for one in alone server nolist both; do
        after=on
        [ $one != alone ] || after=gone
        for a in B C; do
            (place "l$a$one.good"; leaves $a good $one "0 1000 on") &
            (place "l$a$one.fails"; leaves $a fails $one "1 1000 $after") &
            (place "l$a$one.later"; leaves $a later $one "143 1000 $after") &
        done
        for a in A D E F; do
            (place "l$a$one.term"; leaves $a term $one "143 3000 gone") &
        done
        (
            # What no signal ends, as the kernel may hold it: each kill only seems to work
            place "lnever$one"
            [ $one = alone ] || exit
            leaver B 'exit 1'
            began=$(now)
            strace -o trace -e trace=kill -e inject=kill:retval=0 "$J" build good.j10 > out 2>&1
            s=$?
            took=$(($(now) - began))
            [ $took -gt 3900 ] && [ $took -lt 8000 ] || s="$s after $took ms"
            is "a tool: what no signal ends" "1 none" "$s $(state good)"
            kill -KILL "$(cat left)"
        ) &
        (
            # What has a child in another session, and ends 0.25 seconds after TERM.  Each close
            # takes 0.2 seconds, so it ends after a list was read that does not have its child.
            place "lchild$one"
            [ $one = alone ] || exit
            tool as "setsid sh -c 'trap \"sleep 0.25; exit\" TERM; setsid sleep 60 & echo \$! > \"$p/left\"; : > \"$p/up\"; wait' &" \
                "while [ ! -e '$p/up' ]; do sleep 0.01; done" 'exit 1'
            strace -o trace -e trace=close -e inject=close:delay_enter=200000 "$J" build good.j10 > out 2>&1
            s=$?
            after=gone
            if runs "$(cat left)"; then after=on; kill -KILL "$(cat left)"; fi
            is "a tool: what comes only when its parent ends" "1 none gone" "$s $(state good) $after"
        ) &
        for a in A D; do
            (place "l$a$one.twice"; leaves $a twice $one "143 1000 gone") &
        done
    done
    wait
}

# ---- 9. what was there before ----------------------------------------------------------------
# before ROW: a server, one that it starts while the build works and that loses its parent, and
# the tee of a shell
before() {
    case $1 in
        mistake) file=bad.j10 want=1 ;;
        fails) file=good.j10 want=1; tool as ': > up' "sleep 0.5" 'exit 1' ;;
        *) file=good.j10 want=143; tool as ': > up' 'exec sleep 60' ;;
    esac
    [ "$1" != killed ] || want=137
    # The one it starts later leads a group of its own, the hardest case.
    cat > server.sh << 'END'
trap '' TERM
echo $$ > server
while [ ! -e up ] && [ ! -e stop ]; do sleep 0.01; done
(setsid sh -c 'echo $$ > later; exec sleep 60' &)
exec sleep 60
END
    # shellcheck disable=SC2086
    $calm bash -c 'sh server.sh & echo $$ > pid; exec "$@" 2> >(tee log > /dev/null; : > teed)' sh "$J" build $file &
    job=$!
    if [ "$1" != mistake ] && until_true [ -s later ]; then
        case $1 in
            term) kill -TERM "$(cat pid)" ;;
            killed)
                # the child is the one that is no server and no tee
                for id in $(cat "/proc/$(cat pid)/task/$(cat pid)/children"); do
                    [ "$(readlink "/proc/$id/exe")" != "$J" ] || kill -KILL "$id"
                done ;;
        esac
    fi
    wait $job
    is "with a server and a tee, $1: the end" "$want none" "$? $(state good)"
    : > stop
    until_true [ -s later ]
    until_true there teed
    [ "$1" != mistake ] || is "with a server and a tee, $1: the log is whole" 1 "$(grep -c 'nosuch is not declared' log)"
    for id in $(cat server later); do
        if runs "$id"; then kill -KILL "$id"; else is "with a server and a tee, $1: what was there runs on" on gone; fi
    done
}
part_before() {
    for one in mistake fails killed term; do (place "b$one"; before $one) & done
    wait
}

# ---- 25. a tool that has just started --------------------------------------------------------
# reaper FILE COMMAND...: takes in orphans and waits for them, as a system's first process does.
# FILE gets how it ended, and a second later the names of those that are left.
build_reaper() {
    cat > "$t/reaper.c" << 'END'
#define _DEFAULT_SOURCE
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/prctl.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    int st, i;
    char line[400];
    pid_t pid, got;
    FILE *f = fopen(argv[1], "we");

    (void)argc;
    prctl(PR_SET_CHILD_SUBREAPER, 1, 0, 0, 0);
    if ((pid = fork()) == 0) {
        execvp(argv[2], argv + 2);
        _exit(127);
    }
    while ((got = wait(&st)) != pid)
        if (got < 0 && errno != EINTR)
            return 99;
    fprintf(f, "%s %d ", WIFSIGNALED(st) ? "signal" : "status", WIFSIGNALED(st) ? WTERMSIG(st) : WEXITSTATUS(st));
    for (i = 0; i < 100; i++) {
        while (waitpid(-1, &st, WNOHANG) > 0) { }
        nanosleep(&(struct timespec){ 0, 10000000 }, NULL);
    }
    fclose(f);
    snprintf(line, sizeof line, "for id in $(cat /proc/%d/task/%d/children); do cat /proc/$id/comm; done"
             " 2> /dev/null | grep -v '^sh$' | sort | tr '\\n' ' ' >> %s", getpid(), getpid(), argv[1]);
    return system(line) != 0;
}
END
    gcc -o "$t/reaper" "$t/reaper.c" || exit 2
}
part_early() {
    has strace "a tool that has just started when the child ends" || return
    build_reaper
    # (between getpid and the look at the parent the number is written: with a late getpid, a
    # tool that looks first and writes then would run on)
    for one in setpgid getpid getppid; do
        (place "y$one"; early $one gone) &
        (place "ys$one"; early $one stays) &
    done
    # The return of fork comes late in the child, and there is no list: only the
    # tool can have said its number.  By 9 the child ends before fork gives it one.
    if own_mounts "a tool that says its group itself, without /proc"; then
        for sig in TERM KILL; do
            (
                place "yfork$sig"
                tool as "trap '' TERM" "echo \$\$ > '$p/left'" ": > '$p/up'" 'sleep 60' 'sleep 60'
                $calm strace -D -f -o trace -e trace=fork -e inject=fork:delay_exit=700000 \
                    unshare --map-root-user --mount sh -c "echo \$\$ > pid; mount -t tmpfs none /proc; exec \"\$@\"" sh "$J" build good.j10 > out 2>&1 &
                job=$!
                until_true there up
                read -r who < pid
                [ $sig = TERM ] || read -r who < "/proc/$who/task/$who/children"
                kill -$sig "$who"
                began=$(now)
                wait $job
                s=$?
                [ $(($(now) - began)) -lt 5000 ] || s="$s, too late"
                after=gone
                if runs "$(cat left)"; then after=on; kill -KILL "$(cat left)"; fi
                is "the return of fork is late, there is no /proc, and $sig" "$((128 + $(number $sig))) none gone" "$s $(state good) $after"
            ) &
        done
    fi
    wait
}
# early CALL FOLDER: the child is killed while its tool is held up in that call.  A server is
# there, so only the group can be found.  What a tool says goes into the folder, so a late one
# cannot start when that is gone: with FOLDER stays, Linux refuses to remove it.
early() {
    tool as ": > '$p/ran'" "echo \$\$ > '$p/left'" 'exec sleep 60'
    how=delay_enter
    [ "$1" = setpgid ] || how=delay_exit
    # shellcheck disable=SC2086
    keep=
    [ "$2" = gone ] || keep="-e inject=unlinkat:error=EACCES"
    # shellcheck disable=SC2086
    $calm "$t/reaper" ended strace -D -f -o trace -e "trace=$1,unlinkat" -e "inject=$1:$how=700000" $keep \
        sh -c "sleep 12 & $numbered" sh "$J" build good.j10 > out 2>&1 &
    job=$!
    until_true [ -s pid ]
    read -r who < pid
    # the child, and then its tool
    until_true eval 'for id in $(cat "/proc/$who/task/$who/children"); do [ "$(readlink "/proc/$id/exe")" != "$J" ] || echo "$id" > child; done; [ -s child ]'
    read -r child < child
    until_true eval '[ -n "$(cat "/proc/$child/task/$child/children")" ]'
    if [ "$1" != setpgid ]; then
        read -r one < "/proc/$child/task/$child/children"
        until_true eval '[ "$(ps -o pgid= -p $one | tr -d " ")" = $one ]'
        sleep 0.1
    fi
    kill -KILL "$child"
    began=$(now)
    until_true [ -s ended ]
    [ $(($(now) - began)) -lt 5000 ] || is "the child is killed before $1 of its tool, folder $2: the time" "" "too long"
    if [ -s left ] && runs "$(cat left)"; then is "the child is killed before $1 of its tool, folder $2" "as is gone" "it runs"; fi
    [ "$1" = getppid ] || is "the child is killed before $1 of its tool, folder $2: as" "never ran" "$([ -e ran ] && echo ran || echo never ran)"
    wait $job
    [ "$2" = gone ] || { is "the folder that Linux keeps" 1 "$(ls tmp | wc -l)"; rm -r tmp/jp10-*; }
    is "the child is killed before $1 of its tool, folder $2: after a second" "signal 9 sleep strace none" "$(cat ended)$(state good)"
}

# ---- 5. signals ignored or blocked from the start, and process 1 --------------------------------
said_by() {     # TRANSLATOR COMMAND...: the six letters and the time do not count
    tr=$1
    shift
    # One that waits for ever shows itself in no other way, and all of this takes less than a
    # second.  So this limit decides, and is not one that says "not tested" in self/broken.sh.
    /usr/bin/timeout 20 "$@" > said 2>&1
    echo "$? $(sed "s/\(jp10-[a-z]*-\)[A-Za-z0-9]\{6\}/\1XXXXXX/g" said | cksum) $(head -n 2 said)"
    case $tr in c) (cd tmp && rm -rf ./jp10-*) ;; esac
}
ignored() {     # SIGNAL
    tool as ': > up' "while [ ! -e go ]; do sleep 0.01; done" "exec '$REAL_AS' \"\$@\""
    # shellcheck disable=SC2086
    $calm env --ignore-signal="$1" sh -c "$numbered" sh "$J" build good.j10 > out 2>&1 &
    job=$!
    until_true there up
    kill -"$1" "$(cat pid)"
    sleep 0.1
    : > go
    wait $job
    is "$1 ignored from the start" "0 new" "$? $(state good)"
}
blocked() {     # SIGNAL
    tool as ': > up' 'exec sleep 20'
    for tr in "$C" "$J"; do
        rm -f up pid
        # shellcheck disable=SC2086
        $calm env --block-signal="$1" sh -c "$numbered" sh "$tr" build good.j10 > out 2>&1 &
        job=$!
        until_true there up
        kill -"$1" "$(cat pid)"
        wait $job
        is "$1 blocked from the start, ${tr##*/}" "$((128 + $(number "$1"))) none" "$? $(state good)"
    done
}
# Whoever starts jp10 may ignore CHLD, and then Linux tells nobody how a child ended: a
# tool, the check of a new text, or the guardian's own child.  All is as it always is.
no_chld() {     # COMMAND...
    cp good.j10 first.j10
    [ ! -e again ] || cp again z.j10
    want="$(said_by c "$C" "$@") $(state good) $([ ! -f "$2" ] || cksum < "$2")"
    rm -f good good.jplmap
    cp first.j10 good.j10
    [ ! -e again ] || cp again z.j10
    [ ! -e calls ] || cp calls old.j10
    began=$(now)
    got="$(said_by j "$NOCHLD" "$J" "$@") $(state good) $([ ! -f "$2" ] || cksum < "$2")"
    [ $(($(now) - began)) -lt 5000 ] || got="$got, too late"
    is "CHLD ignored: $*" "$want" "$got"
}
# The first process of a container.  No signal of its own ends it.
first() {       # ROW
    how=
    case $1 in
        works) tool as ': > up' 'exec sleep 20' ;;
        *) how="strace -f -o trace -e trace=unlinkat -e inject=unlinkat:delay_enter=700000:when=4" ;;
    esac
    what=build
    [ "$1" != run ] || what=run
    # shellcheck disable=SC2086
    $calm $how unshare --user --map-current-user --pid --fork --kill-child --mount-proc "$J" $what good.j10 > out 2>&1 &
    job=$!
    if [ "$1" = works ]; then
        until_true there up
    else
        until_true there good.jplmap
        # only the folder itself is left to be removed
        until_true eval '[ -z "$(ls tmp/jp10-*)" ]'
    fi
    for id in $(pgrep -f "^$J $what good.j10"); do
        [ "$(readlink "/proc/$id/cwd")" != "$p" ] || { kill -TERM "$id"; break; }
    done
    wait $job
    s=$?
    want="143 none"
    [ "$1" = works ] || want="143 new"
    is "process 1, $1: TERM" "$want " "$s $(state good) $(cat out)"
}
# It gets the orphans of everyone in the container, and leaves them alone.
orphan() {
    has nsenter "a process of others in the container of the guardian" || return
    tool as ': > up' "while [ ! -e '$p/go' ]; do sleep 0.01; done" 'exit 1'
    $calm unshare --user --map-current-user --pid --fork --kill-child --mount-proc "$J" build good.j10 > out 2>&1 &
    job=$!
    until_true there up
    who=
    for id in $(pgrep -f "^$J build good.j10"); do
        [ "$(readlink "/proc/$id/cwd")" != "$p" ] || { [ -n "$who" ] || who=$id; }
    done
    # (that is the guardian: its child has a higher number)
    cat > other.sh << 'END'
trap ': > told' TERM
: > other
while :; do sleep 0.05; done
END
    nsenter --preserve-credentials -U -p -t "$who" sh -c "cd '$p' && setsid sh other.sh > /dev/null 2>&1 &"
    until_true there other
    until_true eval '[ "$(wc -w < "/proc/$who/task/$who/children")" = 2 ]'
    : > go
    wait $job
    is "process 1: as fails, and a process of others is there" "1 none not told" "$? $(state good) $([ -e told ] && echo told || echo not told)"
}
# while the program of run works: TERM to the first process, blocked from the start or not
waiting() {     # the numbers of the program waits of this place, and of no other
    for id in $(pgrep -x waits); do [ "$(readlink "/proc/$id/exe")" != "$p/waits" ] || echo "$id"; done
}
running() {     # ENV-OPTION...
    printf 'program waits\n\nfunctions\n    start()\n\ncode\nfunction start {\n    loop { mov ask poll(0, 0, 1000), _ }\n}\n' > waits.j10
    "$C" check waits.j10 > said 2>&1 || { is "waits.j10 is right" "" "$(cat said)"; return; }
    for tr in "$C" "$J"; do
        rm -f pid
        # shellcheck disable=SC2086
        $calm env "$@" sh -c "$numbered" sh "$tr" run waits.j10 > out 2>&1 &
        job=$!
        until_true eval '[ -n "$(waiting)" ]'
        kill -TERM "$(cat pid)"
        # one that does not end by it shows itself here, and is ended
        until_true eval '! runs "$(cat pid)"' || for id in $(waiting); do kill -KILL "$id"; done
        wait $job
        is "run, and TERM while the program runs, ${tr##*/} $*" "143 " "$? $(ls tmp)"
        for id in $(waiting); do kill -KILL "$id"; done
    done
}
part_start() {
    build_reaper
    (
        # Most shells let the signals through by themselves, so only a trace shows this.
        place asitwas
        strace -ff -o trace -e trace=setpgid,rt_sigprocmask,execve "$J" build good.j10
        who=$(grep -l 'setpgid(0, 0)' trace.* | head -n 1)
        is "a tool gets its signals as they were" 1 "$(sed -n '/^setpgid(/,/^execve(/p' "$who" | grep -c 'SIG_UNBLOCK, \[HUP INT QUIT PIPE TERM\]')"
    ) &
    (
        # It ends by the signal, and not with a number that looks the same to a shell
        place truly
        tool as "kill -TERM \$(cat '$p/pid')" 'exec sleep 20'
        $calm "$t/reaper" ended sh -c "$numbered" sh "$J" build good.j10
        is "TERM: it ends by the signal, and nothing is left" "signal 15 none" "$(cat ended)$(state good)"
    ) &
    (
        # 9 to the guardian: the child goes too, and the folder stays, as with ./jp10-seed
        place nine
        tool as "echo \$\$ > '$p/left'" ': > up' 'exec sleep 60'
        sh -c "$numbered" sh "$J" build good.j10 > out 2>&1 &
        job=$!
        until_true there up
        read -r who < pid
        read -r child < "/proc/$who/task/$who/children"
        kill -KILL "$who"
        wait $job
        is "9 to the guardian" "137 1" "$? $(ls tmp | wc -l)"
        sleep 0.5
        is "9 to the guardian: the child" gone "$(runs "$child" && echo on || echo gone)"
        kill -KILL "$(cat left)"            # with ./jp10-seed it runs on too
    ) &
    (place run1; running --default-signal=TERM; running --block-signal=TERM) &
    for sig in HUP INT QUIT PIPE TERM; do
        (place "i$sig"; ignored $sig) &
        (place "k$sig"; blocked $sig) &
    done
    # The helper ignores CHLD, or the cases below would test nothing: signal 17 is the
    # lowest bit of the fifth digit from the right
    ignored=$("$NOCHLD" /bin/sed -n 's/^SigIgn:.*\(.\)....$/\1/p' /proc/self/status)
    case $ignored in [13579bdf]) ignored=yes ;; esac
    is "tests/tools/nochld starts a program with CHLD ignored" yes "$ignored"
    (place c1; no_chld build good.j10) &
    (place c2; no_chld build bad.j10) &
    (place c3; no_chld run good.j10) &
    (place c4; no_chld header ctypes ctype.h) &
    (place c5; "$C" header ctypes ctype.h > again; no_chld header --again z.j10) &
    (place c6; no_chld users nosuch .) &
    (place c7; mkdir one; sed 's/print(/print_text(/' good.j10 > one/good.j10; no_chld users --check print_text one) &
    (place c8; echo 'long one(long a) { return a + 1; }' > one.c; no_chld learn one.c) &
    (place c9; sed 's/call exit/call write(1, "x")\n    call exit/' good.j10 > calls; cp calls old.j10; no_chld upgrade old.j10) &
    (
        # The checking process has /dev/null as 1 and 2, its parent has not.  So a library
        # that is a link to 2 is whole for jp10 upgrade, and empty for its check.
        place c10
        printf 'library other\n\nfunctions\n    public one()\n\ncode\nfunction one { }\n' > other.text
        printf 'program old\nuse other\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call one()\n    call exit_group(3)\n}\n' > calls
        ln -s /proc/self/fd/2 other.j10
        for who in "$C" "$J"; do
            cp calls old.j10
            cp other.text "said.${who##*/}"
            "$NOCHLD" "$who" upgrade old.j10 > out 2>> "said.${who##*/}"
            is "a new text that does not pass, with CHLD ignored: ${who##*/}" "1 same 1" \
                "$? $(cmp -s calls old.j10 && echo same) $(grep -c '^jp10: error: old.j10 would not pass the check any more' "said.${who##*/}")"
        done
    ) &
    wait
    if own_numbers "the guardian as the first process of a container"; then
        for row in works last run; do (place "p$row"; first $row) & done
        (place orphan; orphan) &
    fi
    wait
}

# ---- 18. closed standard files -------------------------------------------------------------------
part_closed() {
    has strace "the file of signals and closed standard files" || return
    for row in "0 <&-" "1 >&-" "2 2>&-" "all <&-_>&-_2>&-"; do
        for what in "build good.j10" "run good.j10" "header ctypes ctype.h" "users nosuch ." "users --check nosuch ."; do
            (
                place "f${row%% *}$(echo "$what" | tr -d ' ./-')"
                closed=$(echo "${row#* }" | tr _ ' ')
                eval "strace -o trace -e trace=signalfd4 \"$J\" $what $closed"
                is "closed: $row, $what: the file of signals" yes "$(sed -n 's/^signalfd4(.*) *= \([0-9]*\)$/\1/p' trace | awk '{ print ($1 > 2 ? "yes" : $1) }')"
            ) > /dev/null 2>&1 &
        done
        (
            place "g${row%% *}"
            tool as ': > up' 'exec sleep 20'
            closed=$(echo "${row#* }" | tr _ ' ')
            eval "$calm sh -c '$numbered' sh \"$J\" build good.j10 $closed &"
            job=$!
            until_true there up
            kill -TERM "$(cat pid)"
            wait $job
            is "closed: $row, and TERM" "143 none" "$? $(state good)"
        ) &
    done
    wait
}

# ---- 6. a terminal ---------------------------------------------------------------------------------
keys() {        # NAME
    tool as ': > up' "while [ ! -e go ]; do sleep 0.01; done" "exec '$REAL_AS' \"\$@\""
    for tr in c j; do
        one=$J
        [ $tr = j ] || one=$C
        rm -f up go good good.jplmap
        case $1 in
            c) steps='wait 300\nsend \\x03\nexpect ready\nsend echo end=$?\\r\nexpect end=130' ;;
            quit) steps='wait 300\nsend \\x1c\nexpect ready\nsend echo end=$?\\r\nexpect end=131' ;;
            fg) steps='wait 300\nsend \\x1a\nexpect end=148\nsend : > go; fg; echo then=$?\\r\nexpect then=0' ;;
            bg) steps='wait 300\nsend \\x1a\nexpect end=148\nsend : > go; bg; wait %1; echo then=$?\\r\nexpect then=0' ;;
        esac
        # (after Ctrl+C the shell drops the rest of its line)
        after='; echo end=$?'
        case $1 in c|quit) after= ;; esac
        printf 'expect ready\nsend %s build good.j10%s\\r\n%b\nsend exit 0\\r\n' "$one" "$after" "$steps" > script
        PS1='ready ' HISTFILE=/dev/null $calm "$PTYRUN" "said.$tr" script /bin/bash --norc --noprofile -i > "ended.$tr" 2>&1
        echo "$? $(state good)" >> "ended.$tr"
    done
    is "in a terminal, $1" "$(cat ended.c)" "$(cat ended.j)"
    want=none
    case $1 in fg|bg) want=new ;; esac
    is "in a terminal, $1: the end" "0 $want" "$(tail -n 1 ended.j)"
}
part_keys() {
    for one in c quit fg bg; do (place "t$one"; keys $one) & done
    wait
}

# ---- 10, 22, 23, 24. what Linux refuses, long names, and files of the user's --------------------
# no_guard WHAT CALL WHEN COMMAND...: that call of the guardian's is refused.  Then no tool can be
# started, and ./jp10-seed, which cannot start one either, says the same.
no_guard() {
    what=$1; call=$2; when=$3
    shift 3
    [ ! -e again ] || cp again z.j10
    want=$(said_by c strace -f -o /dev/null -e trace=fork,vfork,clone,clone3 -e inject=fork,vfork,clone,clone3:error=EAGAIN "$C" "$@")
    # The shared page is another one of the mmaps in each command.
    if [ -z "$when" ]; then
        strace -o trace -e trace=mmap "$J" "$@" > /dev/null 2>&1
        when=$(grep '^mmap(' trace | grep -n 'MAP_SHARED|MAP_ANONYMOUS' | cut -d: -f1)
        rm -f good good.jplmap
        [ ! -e again ] || cp again z.j10
    fi
    # (./jp10-seed header --again and users leave their folder then: changeover.md)
    got=$(said_by j strace -o trace -e "trace=$call" -e "inject=$call:error=EAGAIN:when=$when" "$J" "$@")
    is "$what is refused: $*" "$want none" "$got $(state good)"
    is "$what is refused: $*, by the test" 1 "$(grep INJECTED trace | grep -c '^[sfp]\|MAP_SHARED|MAP_ANONYMOUS')"
    [ -z "$(ls -d .jp10-* 2> /dev/null)" ] || is "$what is refused: $*" "no .jp10-" "it is there"
}
# each_refused TOOLS COMMAND...: Linux refuses the processes of the command one at a time,
# and each time jp10 says which tool could not be started, as ./jp10-seed does.  TOOLS are
# the names in their order.  Every line for a tool begins with exec, so sh starts none.
each_refused() {
    tools=$1; shift
    at=0; names=
    while [ $at -lt 40 ]; do
        at=$((at + 1))
        want=$(said_by c strace -o seed.trace -e trace=fork,vfork,clone,clone3 -e "inject=fork,vfork,clone,clone3:error=EAGAIN:when=$at" "$C" "$@")
        # (strace counts for each process, so the first of the guardian's child is 1 too)
        got=$(said_by j strace -f -o trace -e trace=fork -e "inject=fork:error=EAGAIN:when=$at" "$J" "$@")
        is "process $at is refused: $*" "$want" "$got"
        is "process $at is refused: $*, by the test" "$(grep -c INJECTED seed.trace)" "$(grep -c INJECTED trace)"
        grep -q INJECTED trace || break
        is "process $at is refused: $*, what is left" none "$(state good)"
        names="$names $(sed -n 's/.*jp10: error: \(.*\) could not be started.*/\1/p' said | sed 's/^jp10 [a-z]*: //; s/ /_/g')"
    done
    is "the tools that could not be started: $*" "$tools" "${names# }"
}
part_refused() {
    has strace "what Linux refuses the guardian" || return
    (
        place which
        strace -o trace -e trace=mmap "$J" build good.j10
        is "there is one shared page" 1 "$(grep -c 'MAP_SHARED|MAP_ANONYMOUS' trace)"
    )
    printf 'library asks\nlink pkg-config zlib\n\nfunctions\n    public c zlibVersion() returns *u8\n' > "$t/asks.j10"
    printf 'program one\nuse print\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call print_text("one")\n    call exit(0)\n}\n' > "$t/print_text.j10"
    printf 'program uses\nuse asks\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call zlibVersion()\n    call exit(0)\n}\n' > "$t/uses.j10"
    printf 'library links\nlink pkg-config zlib\nlink lib m\n\nfunctions\n    public c zlibVersion() returns *u8\n' > "$t/links.j10"
    sed 's/uses/linked/; s/use asks/use links/' "$t/uses.j10" > "$t/linked.j10"
    for each in "as ld:build good.j10" "pkg-config pkg-config gcc as gcc:build linked.j10" \
        "find find jp10_check:users --check print_text one" "HEADER:header ctypes ctype.h"; do
        (
            tools=${each%%:*}; what=${each#*:}      # (place has an each of its own)
            place "each$(echo "$what" | tr -cd a-z)"
            cp "$t/links.j10" "$t/linked.j10" .
            mkdir one && cp "$t/print_text.j10" one/
            [ "$tools" != HEADER ] || tools="gcc gcc gcc gcc gcc gcc its_probe gcc its_probe gcc its_probe gcc its_probe getconf"
            # shellcheck disable=SC2086
            each_refused "$tools" $what
        ) &
    done
    wait
    for each in "the page:mmap:" "the file of signals:signalfd4:1" "the number 36:prctl:1" "the child:fork:1"; do
        n=${each%%:*}; call=${each#*:}; when=${call#*:}; call=${call%:*}
        for what in "build good.j10" "run good.j10" "build bad.j10" "build uses.j10" "header ctypes ctype.h" \
            "header zlib zlib.h zlib" "header --again z.j10" "users nosuch ." "users --check nosuch ."; do
            (
                place "n$call$(echo "$what" | tr -d ' ./-')"
                cp "$t/asks.j10" "$t/uses.j10" .
                case $what in *again*) "$C" header ctypes ctype.h > again ;; esac
                # shellcheck disable=SC2086
                no_guard "$n" "$call" "$when" $what
            ) &
        done
        wait
    done
    (
        # The child asks to be killed with the guardian.  Refused, it works on.
        place late
        # It is the child's first call, and stopat says its number: 157 is prctl.
        k=$("$STOPAT" child fail 1 1 "$J" build good.j10 2>&1; echo "$?")
        is "the child cannot ask to be killed with the guardian" "call 157 of N, status 0, child 0 0 new" "$(echo "$k" | sed 's/ of [0-9]*/ of N/' | tr '\n' ' ')$(state good)"
        strace -ff -o trace "$J" build good.j10
        is "that call was the one" 1 "$(head -qn 1 trace.* | grep -c '^prctl(PR_SET_PDEATHSIG, SIGKILL')"
    ) &
    (
        place dirs
        : > file
        mkdir shut && cp good.j10 shut/ && chmod 555 shut
        echo 'long one(long a) { return a + 1; }' > one.c
        for one in "$p/nowhere" "$p/file" "$p/shut" ""; do
            for what in "build good.j10" "header ctypes ctype.h" "users nosuch ." "learn one.c"; do
                # shellcheck disable=SC2086
                is "TMPDIR is [${one#"$p/"}], $what" "$(TMPDIR=$one "$C" $what 2>&1; echo "$?")" "$(TMPDIR=$one "$J" $what 2>&1; echo "$?")"
            done
        done
        rm -f good good.jplmap
        if not_root "a folder nobody may write to"; then
            is "the folder of FILE is shut" "$("$C" build shut/good.j10 2>&1; echo "$?")" "$("$J" build shut/good.j10 2>&1; echo "$?")"
            "$C" header ctypes ctype.h > again
            chmod 755 shut; cp again shut/z.j10; chmod 555 shut
            is "the folder of FILE is shut, header --again" "$("$C" header --again shut/z.j10 2>&1; echo "$?")" "$("$J" header --again shut/z.j10 2>&1; echo "$?")"
        fi
        is "and nothing is left" "none" "$(state good)"
        chmod 755 shut
    ) &
    (
        place names
        for n in 235 239 240 241 242 243 244 245 247 248 249 250 251 255; do
            name=$(printf "%0$((n - 4))d" 7)
            cp good.j10 "$name.j10"
            want=$("$C" build "$name.j10" 2>&1; echo "$?")
            w=$(ls "$name" "$name.jplmap" 2> /dev/null)
            rm -f "$name" ./*.jplmap*
            got=$("$J" build "$name.j10" 2>&1; echo "$?")
            is "a name of $n bytes" "$want $w" "$got $(ls "$name" ./*.jplmap* 2> /dev/null | sed 's|^\./||')"
            rm -f "$name" ./*.jplmap*
        done
        "$C" header ctypes ctype.h > again
        for n in 249 250 251 252 253 255; do
            name=$(printf "%0${n}d" 7)
            cp again "$name"
            want=$("$C" header --again "$name" 2>&1; echo "$?")
            is "header --again, a name of $n bytes" "$want" "$("$J" header --again "$name" 2>&1; echo "$?")"
            is "header --again, a name of $n bytes: the file" "" "$(ls -d .jp10-* 2> /dev/null; cmp again "$name" 2>&1)"
            rm -f "$name"
        done
        is "long names: nothing is left" "none" "$(state good)"
    ) &
    (
        place paths
        part=$(printf '%0200d' 5)
        deep=$p/deep
        while [ ${#deep} -lt 3700 ]; do deep=$deep/$part; done
        for n in 4070 4076 4077 4078 4079 4080 4085 4086 4087 4088 4089 4090 4091 4092 4095 4096 4100; do
            # a folder whose path makes that of good.j10 so long
            rest=$((n - ${#deep} - 1 - 9))
            dir=$deep/$(printf "%0$((rest / 2))d" 1)/$(printf "%0$((rest - rest / 2 - 1))d" 2)
            (
                mkdir -p "$deep" && cd "$deep" && mkdir -p "${dir#"$deep/"}" && cd "${dir#"$deep/"}" && cp "$p/good.j10" .
                for tr in "$C" "$J"; do
                    "$tr" build "$dir/good.j10" > said 2>&1
                    echo "$? $(cksum < said) $(ls | tr '\n' ' ')" > "$p/path.${tr##*/}"
                    rm -f good good.jplmap*
                    TMPDIR=$dir "$tr" build "$p/good.j10" > said 2>&1
                    echo "$? $(sed 's/\(jp10-build-\)[A-Za-z0-9]\{6\}/\1/g' said | cksum) $(ls | tr '\n' ' ')" >> "$p/path.${tr##*/}"
                    rm -f "$p/good" "$p/good.jplmap"
                done
            )
            is "a path of $n bytes, and a TMPDIR nearly as long" "$(cat path.jp10-seed)" "$(cat "path.${J##*/}")"
            (cd "$deep" && rm -r "$(printf "%0$((rest / 2))d" 1)")
        done
        rm -r "$p/deep"
        is "long paths: nothing is left" "none" "$(state good)"
    ) &
    (
        place mine
        # FILE.new is one of the user's own, and header --again refuses before it needs it
        echo "mine" > good.j10.new
        "$J" header --again good.j10 > out 2>&1
        is "header --again refuses a file: FILE.new stays" "1 mine" "$? $(cat good.j10.new)"
        "$C" header ctypes ctype.h > again
        # (tests/loudcheck.sh, which self/wtest.sh runs, has a FILE.new of every kind)
        # While the call that makes its own new file is late, that one goes
        cp again z.j10
        for sig in HUP INT QUIT PIPE TERM; do
            # shellcheck disable=SC2086
            $calm strace -f -o trace -e trace=openat -e inject=openat:delay_exit=400000 sh -c "$numbered" sh "$J" header --again z.j10 > out 2>&1 &
            job=$!
            until_true eval '[ -s pid ] && ls .jp10-* 2> /dev/null | grep -q .'
            kill -$sig "$(cat pid)"
            wait $job
            is "$sig while the new file of --again is made" "$((128 + $(number $sig))) none" "$? $(state good)$(ls -d .jp10-* 2> /dev/null)"
            rm -f pid .jp10-*
        done
        cmp -s again z.j10 || is "stopped while the new file is made: the file" "as it was" "not so"
    ) &
    (
        # Its names are known in a namespace of its own, where the child has number 2.  Those
        # that are there already are the user's
        place taken
        "$C" header ctypes ctype.h > again
        cp again z.j10
        its() { unshare --user --map-current-user --pid --fork --kill-child --mount-proc "$J" header --again z.j10 2>&1; echo "$?"; }
        if own_numbers "the names of the new file of --again"; then
            echo theirs > .jp10-0000000000000002000
            ln -s good.j10 .jp10-0000000000000002001
            is "two names are taken" "0 theirs good.j10 2" "$(its) $(cat .jp10-*2000) $(readlink .jp10-*2001) $(ls -d .jp10-* | wc -l)"
            cmp -s again z.j10 || is "two names are taken: the file" "as it was" "not so"
            rm .jp10-*
            (cd . && for n in $(seq 2000 2999); do echo "$n" > ".jp10-000000000000000$n"; done)
            cat .jp10-* > before
            is "all 1,000 are taken" "jp10: error: cannot write z.j10
    Check that you can write to that folder.
1" "$(its)"
            cat .jp10-* | cmp -s before - || is "all 1,000 are there" "as they were" "not so"
            rm .jp10-000000000000000299*
            is "990 are taken" "0 990" "$(its) $(ls -d .jp10-* | wc -l)"
        fi
    ) &
    (
        # ld leaves half a program, and that cannot be removed: then its map stays too
        place stays
        tool ld ': > good' 'echo a map > good.jplmap' 'exit 1'
        strace -o trace -e trace=unlinkat -e inject=unlinkat:error=EACCES:when=1 "$J" build good.j10 > out 2>&1
        is "the program cannot be removed, so its map stays" "1 a map" "$? $(cat good.jplmap)"
        is "the program cannot be removed: it was that call" 1 "$(grep -c '"good", 0) *= -1 EACCES.*INJECTED' trace)"
        rm -f good good.jplmap
        "$J" build good.j10 > out 2>&1
        is "ld fails: both go" "1 none" "$? $(state good)"
    ) &
    wait
}

# ---- 12, 20, 21. a page that is wrong, links, names that are taken, other owners --------------------
# small.j10 is the guardian's own functions, with a start value that is known:
#   small names                 the 100 names of the folder, and the 100 of the map
#   small page KIND FIELD=N...  clears up after that page; ends with 1 when it refused a path
#   small garbage KIND          1,000 pages of random numbers, that of the tool too
#   small tool N [first]        stops what is left, with that number for the tool
#   small signal                what send_signal says to 1, 0, -1, and the smallest number there is
#   small owner A B C MODE      what owner_says
#   small work                  a guardian, and a child that makes the folder and the map
small_program() {
    mkdir "$t/small"
    cp self/scan.j10 self/where.j10 self/findlib.j10 self/instr.j10 self/ptree.j10 "$(dirname "$J")/guard.j10" "$(dirname "$J")/drive.j10" "$t/small/"
    cat > "$t/small/small.j10" << 'END'
program small
use hash
use heap
use files
use strbuf
use strings
use print
use scan
use findlib
use where
use instr
use ptree
use drive
use guard

data    seed   : u64 = 20261227
        fields : reads *u8[9] = { "made=", "at=", "keep=", "tool=", "ready=", "output=", "new_on=", "new_at=", "again=" }

buffers
    asked  : Shared

text    tmp = "tmp"
        none = ""
        prog = "prog"
        prog_map = "prog.jplmap"

functions
    start(r14 argc: i64, r15 argv: **u8)
    next()
        returns rax x: u64
        changes rcx, seed
    # Any of all 32 bits, or, when small is 1, from -1 to 102.
    any_number(rdi small: i64)
        returns rax n: i32
        changes rcx, rdx, seed, r11
    fill(rdi kind: reads *u8)          # what that command may remove
        changes rax, rcx, rdx, rsi, rdi, r8-r11, removable, page, asked
        asks    open

code
function next {
    regs  rcx k : u64

    mov seed, x
    mov 6364136223846793005, k
    imul k, x
    mov 1442695040888963407, k
    add k, x
    mov x, seed
    shr 24, x
}

function any_number {
    regs  rax x : u64
          rdx r : u64
          rcx m : i64

    mov next(), x
    if small != 0 {
        div 104, x -> _, r
        mov r as i64, m
        dec m
        fit m, n
        je { trap }
        return
    }
    and 0xFFFFFFFF, x via rcx
    mov x as i64, m
    shl 32, m
    sar 32, m
    fit m, n
    je { trap }
}

function fill {
    regs  rbx what : reads *u8
          rcx pg   : *Shared
          rax y    : i64
          rax fd   : i32
          rax p    : *u8
          rsi name : reads *u8

    preserve rbx {
        mov kind, what
        lea asked, pg
        mov pg, page
        mov 7, removable.start
        lea tmp, name
        mov name, removable.tmp
        mov ask open("tmp", 0x290000), fd
        mov fd, removable.tmp_fd
        mov ask open(".", 0x290000), fd
        mov fd, removable.dir_fd
        lea none, name
        mov name, removable.dir
        mov joined("jp10-", what, "-XXXXXX", "", ""), p
        mov p, removable.folder
        mov eq(what, "run"), y
        mov y, removable.runs
        if y = 0 { mov eq(what, "build"), y }
        if y != 0 {
            lea prog, name
            mov name, removable.file
            lea prog_map, name
            mov name, removable.map
            mov joined(prog_map, ".XXXXXX", "", "", ""), p
            mov p, removable.map_new
        }
        mov eq(what, "header"), y
        if y != 0 {
            mov 1, removable.keeps
            mov joined(".jp10-", "XXXXXXXXXXXXXXXXXXX", "", "", ""), p
            mov p, removable.again
            mov 7, removable.who
        }
    }
}

function start {
    regs  rbx k    : i64
          r12 at   : *i32
          r13 one  : *u8
          rbp size : i64
          rax y    : i64
          rax n    : i32
          rax p    : *u8
          rdi s    : u64
          rsi num  : i32
          rdi mode : i64
          rcx pg   : *Shared
          rdx own  : u32
          rcx bits : u32
          rdi a    : u32
          rsi b    : u32
    stack left : i64

    call keep_environment(argc, argv)
    mov argv[1], one
    mov eq(one, "names"), y
    if y != 0 {
        call fill("build")
        mov 1, k
        loop {
            fit k, num
            je { trap }
            mov removable.folder, one
            call six_at_end(one, num)
            call print(one, "\n")
            inc k
            cmp TRIES, k
        } jle
        mov 1, k
        loop {
            fit k, num
            je { trap }
            add TRIES, num
            mov removable.map_new, one
            call six_at_end(one, num)
            call print(one, "\n")
            inc k
            cmp TRIES, k
        } jle
        call leave(0)
    }
    mov eq(one, "page"), y
    if y != 0 {
        call fill(argv[2])
        mov 3, left
        loop {
            cmp left, argc
            jle break
            mov left, k
            mov argv[k], one
            mov 0, k
            loop {
                cmp 9, k
                jge break
                mov begins(one, fields[k]), y
                if y != 0 {
                    mov str_length(fields[k]), size
                    lea one[size], p
                    mov number_of(p), n
                    mov page, pg
                    mov pg as *i32, at
                    mov n, at[k]
                }
                inc k
            }
            inc left
        }
        call clear_up()
        if passed_over != 0 { call leave(1) }
        call leave(0)
    }
    mov eq(one, "garbage"), y
    if y != 0 {
        call fill(argv[2])
        call children_at_start()
        mov 1000, left
        loop {
            mov 0, k
            loop {
                mov page, pg
                mov pg as *i32, at
                mov left, mode
                and 1, mode
                mov any_number(mode), n
                # made, keep, ready, output, new_on, again are flags
                if k != 1 && k != 3 && k != 7 { and 1, n }
                mov n, at[k]
                inc k
                cmp 9, k
            } jl
            call stop_left()
            call clear_up()
            dec left
        } jg
        call leave(0)
    }
    mov eq(one, "tool"), y
    if y != 0 {
        call fill("build")
        if argc > 3 { call children_at_start() }
        mov number_of(argv[2]), n
        mov page, pg
        mov n, pg.tool
        call stop_left()
        call leave(0)
    }
    mov eq(one, "signal"), y
    if y != 0 {
        mov send_signal(1, 0, 0), n
        call print(n)
        mov send_signal(0, 0, 0), n
        call print(" ", n)
        mov send_signal(-1, 0, 0), n
        call print(" ", n)
        mov send_signal(1, 1, 0), n
        call print(" ", n)
        mov send_signal(0, 1, 0), n
        call print(" ", n)
        mov send_signal(-1, 1, 0), n
        call print(" ", n)
        mov send_signal(-2147483648, 1, 0), n
        call print(" ", n, "\n")
        call leave(0)
    }
    mov eq(one, "owner"), y
    if y != 0 {
        # owner, user, the owner of the folder it is in, and the mode of that one
        mov number_of(argv[2]), n
        mov n as u32, a
        preserve rdi {
            mov number_of(argv[3]), n
        }
        mov n as u32, b
        preserve rdi, rsi {
            mov number_of(argv[4]), n
        }
        mov n as u32, own
        preserve rdi, rsi, rdx {
            mov number_of(argv[5]), n
        }
        mov n as u32, bits
        mov owner_says(a, b, own, bits), y
        call print(y, "\n")
        call leave(0)
    }
    call fill("build")
    mov guard_start(), y
    if y != 0 { call leave(9) }
    call make_work("prog")
    mov put_map(prog_map, "a new map\n", 10), y
    if y != 0 { call leave(3) }
    call leave(0)
}
END
    ./jp10-seed build "$t/small/small.j10" > "$t/small/said" 2>&1 || { unbuilt small.j10 "$t/small/said"; exit 2; }
    SMALL=$t/small/small
    "$SMALL" names > "$t/small/names"
}
# in_its_own PART WHAT: that part again, in a namespace whose first process it is.  There even
# a signal to everyone reaches only the test.
in_its_own() {
    own_numbers "$2" || return
    unshare --user --map-current-user --pid --fork --kill-child --mount-proc \
        env JP10_BUILT=1 JP10_GUARD_LOG="$log" TMPDIR="$ROOT/self/scratch" sh self/jtest.sh "${J#"$ROOT/"}" "$1" > "$t/inner" 2>&1 \
        || grep -q '^guardian-fail' "$t/inner" || { echo "FAIL $1 in its own namespace: $(tail -n 3 "$t/inner" | tr '\n' '~')" >> "$log"; }
    skipped=$((skipped + $(sed -n 's/^skipped //p' "$t/inner" | grep . || echo 0)))
}
bug="    This is a bug in jp10.  Nothing was removed there."
no() { printf 'jp10: error: will not remove %s: it is not what this command makes\n%s' "$1" "$bug"; }
# wrong WHAT KIND SAID FIELD=N...: the page is refused, and what stands there is not touched
wrong() {
    what=$1; kind=$2; want=$3
    shift 3
    find . -path ./got -prune -o -print | sort > before
    got=$("$SMALL" page "$kind" "$@" 2>&1; echo "$?")
    find . -path ./got -prune -o -print | sort > after
    is "$what: $kind $*" "$want
1 " "$got $(diff before after)"
}
part_page() {
    # shellcheck disable=SC2016
    [ $$ = 1 ] || { in_its_own page "pages with wrong numbers"; return; }
    small_program
    x=XXXXXX
    (
        place w1
        : > before; : > after
        first=$(sed -n 1p "$t/small/names")
        for n in 0 101 -1 2147483647 -2147483648; do
            wrong "a number that is none" build "$(no "tmp/jp10-build-$x")" made=1 at=$n
            wrong "a number that is none" build "$(no "prog.jplmap.$x")" new_on=1 new_at=$n
        done
        for n in 0 1001 -1 2147483647 -2147483648; do
            wrong "a number that is none" header "$(no ".jp10-XXXXXXXXXXXXXXXXXXX")" again=1 new_at=$n
        done
        for n in 1 101 1000; do
            for k in 6999 7000 7100 7999 8000; do : > ".jp10-000000000000000$k"; done
            mine=.jp10-000000000000000$((6999 + n))
            is "the new file of --again, name $n" "0 $(ls -d .jp10-* | grep -vx "$mine" | tr '\n' ' ')" "$("$SMALL" page header again=1 new_at=$n 2>&1; echo "$? $(ls -d .jp10-* | tr '\n' ' ')")"
            rm -f .jp10-*
        done
        for n in 2 -1 2147483647 -2147483648; do
            wrong "a flag that is none" build "$(no "tmp/$first")" made=$n at=1
            wrong "a flag that is none" build "$(no "$(sed -n 101p "$t/small/names")")" new_on=$n new_at=1
            wrong "a flag that is none" build "$(no prog)" output=$n
            wrong "a flag that is none" run "$(no prog)" ready=$n
            wrong "a flag that is none, and another that is right" run "$(no prog)" ready=$n output=1
            wrong "two flags that are none" run "$(no prog)" ready=$n output=$n
            wrong "a flag that is none" header "$(no ".jp10-0000000000000007004")" again=$n new_at=5
            wrong "a flag that is none" header "$(no "tmp/$(echo "$first" | sed s/build/header/)")" made=1 at=1 keep=$n
        done
        is "ready is 1: that is no mistake" 0 "$("$SMALL" page run ready=1 2>&1; echo "$?")"
        # at the right name: a file, and links
        echo file > "tmp/$first"
        wrong "a file where the folder should be" build "$(no "tmp/$first")" made=1 at=1
        rm "tmp/$first"
        mkdir other && echo whole > other/one
        ln -s ../other "tmp/$first"
        wrong "a link to a folder" build "$(no "tmp/$first")" made=1 at=1
        rm "tmp/$first"
        ln -s ../nowhere "tmp/$first"
        wrong "a link that leads nowhere" build "$(no "tmp/$first")" made=1 at=1
        rm "tmp/$first"
        # what is refused does not keep the rest
        : > prog; : > prog.jplmap; : > "$(sed -n 107p "$t/small/names")"
        is "all the rest is removed" "$(no "tmp/jp10-build-$x")
1 other/one" "$("$SMALL" page build made=1 at=0 output=1 new_on=1 new_at=7 2>&1; echo "$? $(ls prog* 2> /dev/null; ls other/*)")"
        # what this command never makes is not looked at
        is "fields of other commands" "0" "$("$SMALL" page build again=2 keep=2 ready=2 2>&1; echo "$?")"
        is "fields of other commands, users" "0" "$("$SMALL" page users again=2 keep=2 output=2 new_on=2 2>&1; echo "$?")"
        # keep is of header: its folder stays, and that is no mistake
        kept=$(echo "$first" | sed s/build/header/)
        mkdir "tmp/$kept"
        is "a folder that is kept" "0 $kept" "$("$SMALL" page header made=1 at=1 keep=1 2>&1; echo "$? $(ls tmp)")"
        is "and one that is not" "0 " "$("$SMALL" page header made=1 at=1 2>&1; echo "$? $(ls tmp)")"
    ) &
    (
        # 21. What a link leads to is never touched, also in a folder in the folder
        place w2
        first=$(sed -n 1p "$t/small/names")
        mkdir -p other/deep "tmp/$first/in/in"
        echo whole > other/one; echo whole > other/deep/two; echo whole > three
        for at in "tmp/$first" "tmp/$first/in" "tmp/$first/in/in"; do
            ln -s "$p/three" "$at/a_file"; ln -s "$p/other" "$at/a_folder"; ln -s .. "$at/above"
            ln -s nowhere "$at/none"; echo x > "$at/own"
        done
        is "links in the folder" "0 " "$("$SMALL" page build made=1 at=1 2>&1; echo "$? $(ls -A tmp)")"
        is "what they lead to" "whole whole whole" "$(cat other/one other/deep/two three | tr '\n' ' ' | sed 's/ $//')"
        # many files, more than one read of the folder gives
        mkdir "tmp/$first" && (cd "tmp/$first" && seq -f 'a_long_name_of_a_file_%06g' 1 3000 | xargs touch)
        is "3,000 files" "0 " "$("$SMALL" page build made=1 at=1 2>&1; echo "$? $(ls -A tmp)")"
    ) &
    for kind in build header users; do
        (
            place "w3$kind"
            # beside the names of this command, what is not its own
            mkdir tmp/jp10-build-another tmp/jp10-header-kept01 && : > tmp/jp10-build-another/x.s && : > tmp/jp10-header-kept01/h.c
            : > another; : > another.jplmap; : > .jp10-0000000000000008000; : > z.new
            find another* .jp10-* z.new tmp | sort > before
            # (less than a second; a broken one waits for programs that are not its own)
            sh -c 'sleep 30 & echo $! > in_group; setsid sleep 30 & echo $! > leads; exec "$@"' sh /usr/bin/timeout 20 "$SMALL" garbage $kind > out 2>&1
            is "1,000 pages of garbage, $kind: the end" 0 "$?"
            is "1,000 pages of garbage, $kind: many are refused" 1 "$([ "$(grep -c 'will not remove' out)" -gt 100 ] && echo 1)"
            find another* .jp10-* z.new tmp | sort > after
            is "1,000 pages of garbage, $kind: what is there" "" "$(diff before after)"
            for one in in_group leads; do
                if runs "$(cat $one)"; then kill -KILL "$(cat $one)"; else is "1,000 pages of garbage, $kind: a program, $one" runs gone; fi
            done
        ) &
    done
    (
        place w4
        sleep 30 & in_group=$!
        setsid sleep 30 & leads=$!
        until_true eval '[ "$(ps -o pgid= -p $leads | tr -d " ")" = $leads ]'
        mine=$(ps -o pgid= -p $$ | tr -d ' ')
        # (first the one whose end is not that of this test)
        for n in "$leads" 1 0 -1 -2147483648 "$mine" "$in_group"; do
            runs $leads || break
            timeout 20 "$SMALL" tool "$n"
            is "the tool is $n: the end" 0 "$?"
            timeout 20 "$SMALL" tool "$n" first
            is "the tool is $n, with children looked at first: the end" 0 "$?"
        done
        # The list that could be read at the start, and cannot at the end: what was there before
        # is known all the same
        if has strace "a list of children that cannot be read any more"; then
            strace -o trace -e trace=open -e inject=open:error=ENOENT:when=4+ \
                sh -c 'setsid sleep 30 & echo $! > leads; sleep 0.1; exec "$1" tool "$(cat leads)" first' sh "$SMALL"
            is "the list goes: that call was refused, and no other" "1 1" "$(grep -c '/children".* = [0-9]' trace) $(grep -c '/children".*INJECTED' trace)"
            if runs "$(cat leads)"; then kill -KILL "$(cat leads)"; else is "the tool is one of the start, and the list goes" runs gone; fi
        fi
        # and its own children, that were there at the start
        for one in in_group leads; do
            sh -c 'sleep 30 & echo $! > in_group; setsid sleep 30 & echo $! > leads; sleep 0.1; exec "$1" tool "$(cat "$2")" first' sh "$SMALL" $one
            for each in in_group leads; do
                if runs "$(cat $each)"; then kill -KILL "$(cat $each)"; else is "the tool is $one of the start: $each" runs gone; fi
            done
        done
        for one in $in_group $leads; do
            if runs "$one"; then kill -KILL "$one"; else is "the tool is a wrong number: $one" runs gone; fi
        done
        is "send_signal to 1 and less" "-1 -1 -1 -1 -1 -1 -1" "$("$SMALL" signal)"
    ) &
    (
        place w5
        is "the owner: the user" 0 "$("$SMALL" owner 5 5 0 511)"
        is "the owner of a private TMPDIR" 0 "$("$SMALL" owner 7 5 7 448)"
        is "the owner of a TMPDIR that others may only read" 0 "$("$SMALL" owner 7 5 7 493)"
        is "root in /tmp" 2 "$("$SMALL" owner 0 5 0 1023)"
        is "the owner of a TMPDIR that everyone may write to" 2 "$("$SMALL" owner 7 5 7 450)"
        is "the owner of a TMPDIR that a group may write to" 2 "$("$SMALL" owner 7 5 7 464)"
        is "a third owner in a private one" 1 "$("$SMALL" owner 7 5 8 448)"
        is "a third owner in a shared one" 2 "$("$SMALL" owner 7 5 8 511)"
    ) &
    wait
}

# owned MODE COMMAND: whole commands, with a folder that belongs to someone else than the user
owned() {
    chmod "$1" tmp
    strace -o trace -e trace=getuid -e inject=getuid:retval=4242 "$J" "$2" good.j10 > out 2>&1
    s=$?
    if [ "$1" = 0700 ]; then
        want="0 new"
        [ "$2" = build ] || want="5 new"
        is "another owner, a private TMPDIR: $2" "$want" "$s $(state good)"
        return
    fi
    one=$(ls tmp)
    is "another owner, TMPDIR $1: $2" "1 jp10: error: will not remove $p/tmp/$one: it belongs to another user, and others can write to $p/tmp
    Set TMPDIR to a folder of yours that only you can write to.  Nothing was removed there." "$s $(cat out)"
    is "another owner, TMPDIR $1: $2: what is in the folder" "check good.o good.s" "$(ls "tmp/$one" | tr '\n' ' ' | sed 's/ $//')"
    rm -r "tmp/$one"
    is "another owner, TMPDIR $1: $2: the program" new "$(state good)"
}
part_taken() {
    has strace "names that are taken, and other owners" || return
    small_program
    for mode in 0700 0777 0770; do
        for what in build run time; do (place "o$mode$what"; owned $mode $what) & done
    done
    (
        # A link is removed before anything there is opened, so only the call itself shows
        # that no folder is opened through one.
        place inner
        tool as 'mkdir "$(ls -d tmp/jp10-*)/a" "$(ls -d tmp/jp10-*)/a/b"' "exec '$REAL_AS' \"\$@\""
        strace -o trace -e trace=openat "$J" build good.j10
        is "folders in the folder" "0 new" "$? $(state good)"
        is "each is opened, and never through a link" "3 0" "$(grep O_DIRECTORY trace | grep -c O_NOFOLLOW) $(grep O_DIRECTORY trace | grep -vc O_NOFOLLOW)"
    ) &
    # A TMPDIR that is a link itself, and one below it
    (
        place link
        mkdir -p real/below && ln -s real linked
        for one in linked linked/below; do
            TMPDIR=$p/$one "$J" build good.j10
            is "TMPDIR is $one" "0 new " "$? $(state good) $(find real -name 'jp10-*')"
        done
    ) &
    # What stands at a name is someone's.  A signal comes while the call that found that out
    # is still on its way back, and the page has the number but no flag.
    for one in folder map; do
        (
            place "x$one"
            here=$(sed -n 1p "$t/small/names"); that=$(sed -n 101p "$t/small/names")
            if [ $one = folder ]; then
                mkdir "tmp/$here"; echo whole > "tmp/$here/x"; mine=tmp/$here/x; call=mkdir
            else
                echo whole > "$that"; mine=$that; call=openat
            fi
            "$SMALL" work > out 2>&1
            is "the first name of the $one is taken" "0 whole 1" "$? $(cat "$mine") $(ls -d tmp/* prog.jplmap.* 2> /dev/null | wc -l)"
            is "and the map is there" "a new map" "$(cat prog.jplmap)"
            # shellcheck disable=SC2086
            $calm strace -f -o trace -e "trace=$call" -e "inject=$call:delay_exit=700000" sh -c "$numbered" sh "$SMALL" work > out 2>&1 &
            job=$!
            until_true [ -s pid ]
            sleep 0.3
            [ $one = folder ] || until_true eval '[ "$(ls -d tmp/jp10-*)" ]'
            [ $one = folder ] || sleep 0.2
            kill -TERM "$(cat pid)"
            wait $job
            is "the first name of the $one is taken, and TERM" "143 whole 1" "$? $(cat "$mine") $(ls -d tmp/* prog.jplmap.* 2> /dev/null | wc -l)"
        ) &
        (
            place "z$one"
            if [ $one = folder ]; then
                for name in $(head -n 100 "$t/small/names"); do mkdir "tmp/$name"; echo whole > "tmp/$name/x"; done
                "$SMALL" work > out 2>&1
                is "all the names of the folder are taken" "1 jp10: error: cannot make a folder in tmp
    Check that you can write there, or set TMPDIR to another folder, without a ' in its name. 100" "$? $(cat out) $(cat tmp/*/x | grep -c whole)"
            else
                for name in $(tail -n 100 "$t/small/names"); do echo whole > "$name"; done
                "$SMALL" work > out 2>&1
                is "all the names of the map are taken" "3 100 " "$? $(cat prog.jplmap.* | grep -c whole) $(ls tmp)"
                rm "$(tail -n 1 "$t/small/names")"
                "$SMALL" work > out 2>&1
                is "99 names of the map are taken" "0 99 a new map" "$? $(cat prog.jplmap.* | grep -c whole) $(cat prog.jplmap)"
            fi
        ) &
    done
    wait
}

# ---- 5, 17, 20. a child that has a mistake in it -----------------------------------------------------
# A copy of the translator that writes WRONG_AT and WRONG_TOOL into the page, and after as
# ends as WRONG_END says: 1 or 2 is a status, 3 is ud2.
part_mistaken() {
    # shellcheck disable=SC2016
    [ $$ = 1 ] || { in_its_own mistaken "a child that writes wrong numbers"; return; }
    mkdir "$t/copy"
    cp "$(dirname "$J")"/*.j10 "$t/copy/"
    awk '
        /^functions$/ && !done { print; done = 1
            print "    mistaken(rdi after: i64)\n        changes rax, rcx, rdx, rsi, rdi, r8-r11"
            print "        uses    page"; next }
        /^code$/ && !body { print; body = 1
            print "function mistaken {\n    regs  rbx late : i64\n          rax v : *u8\n          rdi s : reads *u8\n          rax n : i32\n          rcx pg : *Shared\n"
            print "    preserve rbx {\n        mov after, late\n        if late = 0 {\n            mov env_text(\"WRONG_AT\"), v"
            print "            if v != 0 {\n                mov v, s\n                mov number_of(s), n\n                mov page, pg\n                mov n, pg.at\n            }\n            return\n        }"
            print "        if late = 2 {\n            mov env_text(\"WRONG_READY\"), v\n            if v != 0 {\n                mov v, s\n                mov number_of(s), n\n                mov page, pg\n                mov n, pg.ready\n            }\n            return\n        }"
            print "        mov env_text(\"WRONG_TOOL\"), v\n        if v != 0 {\n            mov v, s\n            mov number_of(s), n\n            mov page, pg\n            mov n, pg.tool\n        }"
            print "        mov env_text(\"WRONG_END\"), v\n        if v != 0 {\n            mov v, s\n            mov number_of(s), n\n            if n = 3 { trap }\n            call leave(n)\n        }\n    }\n}\n"; next }
        { print }
        /^        mov 1, pg.ready$/ { print "        call mistaken(2)" }
        /if p0.is_c != 0 \{ call check_links\(lop\) \}/ { print "        call mistaken(0)" }
        /if got != 0 \{ call eprint\(got\) \}           # its warnings/ { print "        call mistaken(1)" }
    ' "$(dirname "$J")/check.j10" > "$t/copy/check.j10"
    # (three lines are looked for by their text: one that is not there is no copy to test)
    [ "$(grep -c '^        call mistaken([012])$' "$t/copy/check.j10")" = 3 ] || echo "the three calls are not in it" > "$t/copy/said"
    if [ -s "$t/copy/said" ] || ! ./jp10-seed build "$t/copy/check.j10" > "$t/copy/said" 2>&1; then
        unbuilt "the copy with a mistake in it" "$t/copy/said" >> "$log"
        return
    fi
    M=$t/copy/check
    for n in 2 -1; do
        (
            place "r$n"
            WRONG_READY=$n "$M" run good.j10 > out 2>&1
            is "ready is $n: the program is not run" "1 $(no good)" "$? $(cat out)"
            is "ready is $n: the rest" new "$(state good)"
            rm -f good good.jplmap
            WRONG_READY=$n "$M" time good.j10 > out 2>&1
            is "ready is $n: the program of time is not run" "1 $(no good)" "$? $(cat out)"
        ) &
    done
    (
        # Two that crash: the core file is the child's alone
        place cores
        has strace "which of the two leaves a core file" || exit 0
        sh -c 'ulimit -c unlimited; kill -ILL $$' > /dev/null 2>&1
        WRONG_END=3 sh -c 'ulimit -c unlimited; exec "$@"' sh strace -f -o trace -e trace=prctl "$M" build good.j10 > out 2>&1
        is "the child crashes" "132 2" "$? $(grep -c 'killed by SIGILL' trace)"
        is "the guardian ends by it too, and leaves no core file" 1 "$(grep -c 'killed by SIGILL +++' trace)"
        is "it asks for none" 1 "$(grep -c 'prctl(PR_SET_DUMPABLE, SUID_DUMP_DISABLE) *= 0' trace)"
        rm -f core core.*
    ) &
    for n in 0 101 -7; do
        for row in "build 0 1 new" "build 1 1 none" "build 2 2 none" "build 3 132 none" "run 0 1 new" "run 1 1 none" "run 3 132 none"; do
            (
                # shellcheck disable=SC2086
                set -- $row
                place "m$n$1$2"
                end=
                [ "$2" = 0 ] || end=WRONG_END=$2
                sh -c 'ulimit -c 0; exec "$@"' sh env WRONG_AT=$n $end "$M" "$1" good.j10 > out 2>&1
                s=$?
                # (the shell has a word of its own for a crash)
                is "a wrong number, $n: $1, and the child ends with $2" "$3 $(no "$p/tmp/jp10-build-XXXXXX")" "$s $(grep -v '^Illegal instruction' out)"
                rm -r tmp/jp10-*
                is "a wrong number, $n: $1, and the child ends with $2: the rest" "$4" "$(state good)"
            ) &
        done
    done
    wait
    for sig in KILL HUP INT QUIT PIPE TERM; do
        (
            place "m$sig"
            tool as ': > up' 'exec sleep 20'
            # shellcheck disable=SC2086
            $calm WRONG_AT=101 sh -c "$numbered" sh "$M" build good.j10 > out 2>&1 &
            job=$!
            until_true there up
            read -r who < pid
            [ $sig != KILL ] || read -r who < "/proc/$who/task/$who/children"
            kill -$sig "$who"
            wait $job
            s=$?
            is "a wrong number, and $sig" "$((128 + $(number $sig))) $(no "$p/tmp/jp10-build-XXXXXX")" "$s $(cat out)"
            rm -r tmp/jp10-*
            is "a wrong number, and $sig: the rest" none "$(state good)"
        ) &
    done
    # A wrong number for the tool, on a bad end: nothing gets a signal but what is ours
    for n in 1 0 -1 -2147483648 server group; do
        (
            place "q$n"
            setsid sleep 30 & echo $! > server
            sleep 30 & echo $! > one
            number=$n
            [ "$n" != server ] || number=$(cat server)
            [ "$n" != group ] || number=$(ps -o pgid= -p "$(cat one)" | tr -d ' ')
            WRONG_TOOL=$number WRONG_END=1 "$M" build good.j10 > out 2>&1
            is "the child says that its tool is $n" "1 none " "$? $(state good) $(cat out)"
            for each in server one; do
                if runs "$(cat $each)"; then kill -KILL "$(cat $each)"; else is "the child says that its tool is $n: $each" runs gone; fi
            done
        ) &
    done
    (
        # ILL ignored from the start: a crash by it ends the child all the same
        place ill
        WRONG_END=3 env --ignore-signal=ILL sh -c 'ulimit -c 0; exec "$@"' sh "$M" build good.j10 > out 2>&1
        is "ILL ignored, and the child ends by it" "132 none" "$? $(state good)"
    ) &
    (
        # Lost messages, and then the refused path: standard error is closed
        place lost
        WRONG_AT=101 "$M" build good.j10 2>&-
        is "a wrong number, and standard error closed" 1 "$?"
        rm -r tmp/jp10-* good good.jplmap
        WRONG_END=3 sh -c 'ulimit -c 0; exec "$@"' sh "$M" build good.j10 2> /dev/full
        is "ended by a signal, and messages to a full disk" "132 none" "$? $(state good)"
    ) &
    wait
}

# ---- 17. run, when a message could not be written ------------------------------------------------------
part_lost() {
    for tr in c j; do
        (
            place "r$tr"
            one=$J
            [ $tr = j ] || one=$C
            # a warning, and a program that ends with 5
            sed 's/^    call exit(5)$/    mov 1, x\n    mov 2, x\n    ask getpid()\n    call exit(5)/; s/^function start {$/function start {\n    regs  rbx x : i64\n/' good.j10 > warn.j10
            {
                "$one" run warn.j10 2> err; echo "as it is $? $(grep -c warning err)"
                "$one" run warn.j10 2> /dev/full; echo "a full disk $?"
                "$one" run warn.j10 2>&-; echo "closed $?"
                "$one" run warn.j10 > /dev/full 2> /dev/null; echo "output to a full disk $?"
                "$one" run warn.j10 >&- 2> /dev/null; echo "output closed $?"
                "$one" run bad.j10 2> /dev/full; echo "a mistake, and a full disk $?"
                sed 's/exit(5)/kill(me, 15)/; s/call kill/ask kill/; s/ask getpid()/mov ask getpid(), me/; s/rbx x : i64/rbx x : i64\n          rdi me : i32/' warn.j10 > ends.j10
                "$one" run ends.j10 > /dev/null 2> err; echo "ended by TERM $? $(grep -c warning err)"
                "$one" run ends.j10 > /dev/null 2> /dev/full; echo "ended by TERM, and a full disk $?"
            } > said
            is "run, and lost messages: nothing left, $tr" "" "$(ls tmp)"
        ) &
    done
    wait
    is "run, when a message cannot be written" "$(cat "$t/rc/said")" "$(cat "$t/rj/said")"
    is "run, when a message cannot be written: it runs" 3 "$(grep -c 'it runs' "$t/rj/said")"
}

# ---- 13. no guardian -------------------------------------------------------------------------------------
part_alone() {
    # all of the driver's tests but for what stops a build
    (
        TMPDIR=$t JP10_NO_GUARD=1 JP10_BUILT=1 sh self/dtest.sh "${J#"$ROOT/"}" > "$t/driver" 2>&1
        s=$?
        is "JP10_NO_GUARD=1: self/dtest.sh" "0 1 " "$s $(awk '/^cases/ { print ($2 > 300 ? 1 : $2) }' "$t/driver") $(grep '^FAIL' "$t/driver" | head -n 3)"
    ) &
    for one in 0 2 '' 1; do
        (
            place "v${one:-e}"
            JP10_NO_GUARD=$one strace -f -o trace -e trace=fork,mkdir,signalfd4,setpgid,prctl "$J" build good.j10
            s=$?
            want="0 new 1"
            [ "$one" != 1 ] || want="0 new 0"
            is "JP10_NO_GUARD=$one: the file of signals" "$want" "$s $(state good) $(grep -c 'signalfd4(' trace)"
            [ "$one" != 1 ] || is "JP10_NO_GUARD=1: the same process makes the folder" "$(head -n 1 trace | cut -d' ' -f1) 0" \
                "$(sed -n 's/^\([0-9]*\) *mkdir.*/\1/p' trace) $(grep -c 'setpgid(\|prctl(' trace)"
        ) &
    done
    for row in fails killed crash; do
        (
            place "v$row"
            case $row in
                fails) tool as 'exit 1' ;;
                *) tool as ': > up' "echo \$\$ > '$p/left'" 'exec sleep 20' ;;
            esac
            if [ $row = fails ]; then
                JP10_NO_GUARD=1 "$J" build good.j10 > out 2>&1
                is "JP10_NO_GUARD=1, as fails: the folder is there" "1 1" "$? $(ls tmp | wc -l)"
            else
                sig=TERM
                [ $row = killed ] || sig=ILL
                JP10_NO_GUARD=1 $calm sh -c "ulimit -c 0; $numbered" sh "$J" build good.j10 > out 2>&1 &
                job=$!
                until_true [ -s left ]
                kill -$sig "$(cat pid)"
                wait $job
                is "JP10_NO_GUARD=1, $sig: the folder is there" "$((128 + $(number $sig))) 1" "$? $(ls tmp | wc -l)"
                kill -KILL "$(cat left)"
            fi
        ) &
    done
    (
        place vrest
        for what in "build good.j10" "run good.j10" "build bad.j10" "users nosuch ." "header ctypes ctype.h"; do
            rm -rf tmp/jp10-* good good.jplmap
            # shellcheck disable=SC2086
            want=$("$J" $what 2>&1; echo "$? $(ls)")
            rm -rf good good.jplmap
            # shellcheck disable=SC2086
            is "JP10_NO_GUARD=1, $what" "$want" "$(JP10_NO_GUARD=1 "$J" $what 2>&1; echo "$? $(ls)")"
            case $what in
                users*|*bad*) ;;
                *) is "JP10_NO_GUARD=1, $what: nothing is left" "" "$(ls tmp)" ;;
            esac
        done
    ) &
    wait
}

# ---- 7, 8, 11. the program of run ------------------------------------------------------------------------
# with_script: this place gets what.j10, a program that becomes sh with the lines of what.sh, and
# beside it the folders c and j, each with its translator under the name jp10
with_script() {
    cat > what.j10 << 'END'
program what

data    args : reads *u8[3] = { "sh", "what.sh", "" }

text    sh = "/bin/sh"

functions
    start(r14 argc: i64, r15 argv: **u8)

code
function start {
    regs  rdi path : reads *u8
          rsi list : reads *reads *u8
          rdx env  : reads *reads *u8
          rax all  : **u8

    mov 0, args[2]
    lea sh, path
    lea args, list
    lea argv[argc + 1], all
    mov all as reads *reads *u8, env
    mov ask execve(path, list, env), _
    call exit(99)
}
END
    printf 'program flood\nuse print\n\nfunctions\n    start()\n\ncode\nfunction start {\n    loop { call print("water\\n") }\n}\n' > flood.j10
    "$C" check what.j10 > said 2>&1 && "$C" check flood.j10 >> said 2>&1 || is "what.j10 and flood.j10 are right" "" "$(cat said)"
    printf '%s\n' "$@" > what.sh
    for tr in c j; do
        mkdir $tr $tr/tmp
        cp what.j10 what.sh flood.j10 good.j10 bad.j10 $tr/
    done
    ln -s "$C" c/jp10
    ln -s "$J" j/jp10
}
# ours NAME: the numbers of the program NAME of this folder, and of no other
ours() {
    for id in $(pgrep -x "$1"); do [ "$(readlink "/proc/$id/exe")" != "$PWD/$1" ] || echo "$id"; done
}

# session NAME WANT STEPS...: typed into bash in a terminal of its own, for both.  WANT is what is
# seen in the end, the lines that begin as below; both have to show it.  With only=j it is for
# the one in JP10 alone, as jp10 time is there only.
only=
session() {
    name=$1; want=$2
    shift 2
    { echo 'expect ready'; printf '%s\n' "$@" 'send exit 0\r'; } > script
    # who is there of this terminal, but for bash and what looks.  "states stopped" looks until
    # all of them are stopped, for 10 seconds at most, and says what it saw last.
    cat > states << 'END'
#!/bin/sh
look() {
    ps -t "$on" -o pgid=,stat=,comm= |
        awk '$3 !~ /^(bash|states|ps|awk|sed|tty)$/ { g[$1]; s = s " " $3 ":" substr($2, 1, 1) } END { for (k in g) n++; print "here" s " groups " n + 0 }'
}
on=$(tty | sed 's|/dev/||')
seen=$(look)
n=0
while [ "$1" = stopped ] && [ $n -lt 200 ]; do
    case $seen in *:[!T]*|*" groups 0") ;; *) break ;; esac
    n=$((n + 1))
    # bg wakes the group one by one, jp10 last.  When the program reads before that, its
    # signal to stop comes too early for jp10, and is lost: once more, for all of them.
    [ $n != 20 ] || kill -TTIN "-$(ps -t "$on" -o pgid=,comm= | awk '$2 == "jp10" { print $1 }')"
    sleep 0.05
    seen=$(look)
done
echo "$seen"
END
    chmod +x states
    for tr in ${only:-c j}; do
        cp states $tr/
        (
            cd $tr || exit
            PS1='ready ' HISTFILE=/dev/null TMPDIR=$PWD/tmp $calm "$PTYRUN" raw ../script /bin/bash --norc --noprofile -i > ended 2>&1
            s=$?
            # without the codes for the screen; what is typed comes back too, after a prompt
            tr -d '\r' < raw | sed "s/$(printf '\033')\\[[?0-9;]*[a-zA-Z]//g" | sed 's/^.*what ran for .*/what ran/' | grep -aE '^(end |here |got |water|asks|in all |what ran)' | uniq | tr '\n' ';' > seen
            echo "$s $(grep settings ended) $(ls tmp)" >> seen
        ) &
    done
    wait
    # Some shells, dash too, end with 130 when Ctrl+C came while they waited, whatever the
    # program ended with; others give its own status.
    case $want in *"end ANY"*) want="${want%ANY*}$(tr ';' '\n' < c/seen | sed -n 's/^end //p')${want#*ANY}" ;; esac
    [ -n "$only" ] || is "run in a terminal, $name, jp10 in C" "$want;0 settings same " "$(cat c/seen)"
    is "run in a terminal, $name" "$want;0 settings same " "$(cat j/seen)"
}
part_terminal() {
    asks='echo asks; while read -r one; do echo "got $one"; done; exit 7'
    up='send ./jp10 run what.j10\r
expect asks
wait 200'
    end='expect ready
send echo "end $?"\r
expect end 
expect ready
send ./states\r
expect groups 
expect ready'
    # the same, after Ctrl+Z: what is stopped is seen when it is stopped
    halt=$(printf '%s\n' "$end" | sed 's|^send ./states|& stopped|')
    goes='send fg\r
wait 200
send one line\r
expect got one line
send \x04'
    (place t1; with_script "$asks"; session "Ctrl+C" "asks;end 130;here groups 0" "$up" 'send \x03' "$end") &
    (place t2; with_script "$asks"; session "Ctrl+\\" "asks;end 131;here groups 0" "$up" 'send \x1c' "$end") &
    (place t3; with_script "$asks"; session "Ctrl+Z and fg" "asks;end 148;here jp10:T sh:T sh:T groups 1;got one line;end 7;here groups 0" \
        "$up" 'send \x1a' "$halt" "$goes" "$end") &
    # (when bash says Stopped after bg is by chance)
    (place t4; with_script "$asks"; session "Ctrl+Z, bg and fg" "asks;end 148;here jp10:T sh:T sh:T groups 1;got one line;end 7;here groups 0" \
        "$up" 'send \x1a' "$halt" 'send bg\r' 'expect ready' 'send ./states stopped\r' 'expect groups ' 'expect ready' "$goes" "$end") &
    (place t5; with_script 'echo asks; sleep 2; echo; echo "got to the end"; exit 7'
        session "Ctrl+Z and bg, and it never reads" "asks;end 148;here jp10:T sh:T sh:T sleep:T groups 1;got to the end;end 7;here groups 0" \
            "$up" 'send \x1a' "$halt" 'send bg\r' 'expect got to the end' 'send wait %1; echo "end $?"\r' 'expect end ' 'expect ready' 'send ./states\r' 'expect groups ') &
    (place t6; with_script "trap 'echo; echo got INT' INT" "$asks" # (read is begun again)
        sed -i 's/^echo asks.*/echo asks; n=0; bad=0; while [ $n -lt 3 ] \&\& [ $bad -lt 9 ]; do if read -r one; then echo "got $one"; n=$((n + 1)); else bad=$((bad + 1)); fi; done; exit 7/' c/what.sh j/what.sh
        session "Ctrl+C to one that catches it" "asks;got INT;got one line;got INT;got two;got three;end ANY;here groups 0" \
            "$up" 'send \x03' 'expect got INT' 'send one line\r' 'expect got one' 'send \x03' 'expect got INT' 'send two\r' 'expect got two' 'send three\r' 'expect got three' "$end") &
    (place t7; with_script 'was=$(stty -g); stty raw -echo; printf "\033[?1049h\033[2J"; echo asks' \
            'keys=$(dd bs=1 count=5 2> /dev/null | od -An -tx1 | tr -d "\n")' 'size=$(stty size)' 'printf "\033[?1049l"; stty "$was"; echo; echo "got$keys, $size"; exit 7'
        session "raw, and the whole screen" "asks;got 03 1a 1b 5b 41, 30 100;end 7;here groups 0;in all same" \
            'send stty -g > before\r' 'expect ready' "$up" 'resize 30 100' 'send \x03\x1a\e[A' 'expect got' "$end" 'send stty -g | cmp -s - before && echo in all same\r' 'expect all same' 'expect ready') &
    (place t8; with_script :; session "PIPE" "water;end 141 0;here groups 0" \
        'send ./jp10 run flood.j10 | head -2; echo "end ${PIPESTATUS[*]}"\r' 'expect end 1' 'expect ready' 'send ./states\r' 'expect groups ') &
    wait
}

# gone_reader ROW COMMAND...: what a reader that has gone does.  The status of the command.
gone_reader() {
    row=$1
    shift
    if [ "$row" = output ]; then
        { sh -c 'sleep 0.2; exec "$@"' sh $calm "$@" 2> err; echo $? > status; } | true
    else
        { sh -c 'sleep 0.2; exec "$@"' sh $calm "$@" 2>&1 > out; echo $? > status; } | true
    fi
    until_true [ -s status ]
    cat status
    rm status
}
part_pipe() {
    (
        place flood
        with_script :
        for tr in c j; do
            cd "$p/$tr" || exit
            began=$(now)
            TMPDIR=$PWD/tmp $calm bash -c './jp10 run flood.j10 | head -2; echo "${PIPESTATUS[*]}"' > seen 2>&1
            [ $(($(now) - began)) -lt 3000 ] || echo "too late" >> seen
            is "run flood | head -2, $tr" "water water 141 0  " "$(tr '\n' ' ' < seen) $(ours flood)$(ls tmp)"
            # with PIPE ignored from the start it goes on, until it is stopped
            TMPDIR=$PWD/tmp $calm env --ignore-signal=PIPE bash -c 'sh -c "echo \$\$ > pid; exec ./jp10 run flood.j10" 2> /dev/null | head -2; echo "${PIPESTATUS[*]}"' > seen &
            job=$!
            until_true eval '[ -n "$(ours flood)" ]'
            sleep 1
            is "run flood with PIPE ignored, $tr: it goes on" 1 "$(ours flood | wc -l)"
            kill -TERM "$(cat pid)"
            wait $job
            is "run flood with PIPE ignored, $tr: until it is stopped" "water water 143 0  " "$(tr '\n' ' ' < seen) $(ls tmp)"
            for id in $(ours flood); do kill -KILL "$id"; done
        done
    ) &
    for row in "output asm good.j10 141" "output check good.j10 0" "output build good.j10 0" "messages check bad.j10 141" \
        "messages build bad.j10 141" "messages asm bad.j10 141" "messages run bad.j10 141" "output run good.j10 5"; do
        (
            # shellcheck disable=SC2086
            set -- $row
            place "g$1$2$3"
            [ "$1$2" != outputrun ] || want=141
            for tr in "$C" "$J"; do
                got=$(gone_reader "$1" "$tr" "$2" "$3")
                rm -f good good.jplmap
                is "a reader of the $1 that has gone, $2 $3, ${tr##*/}" "${want:-$4} none" "$got $(state good)"
            done
        ) &
    done
    wait
}

# alike WHAT: what.sh run by both, with $before in front, says and gives the same, and it ran
alike() {
    for tr in c j; do
        (
            cd $tr || exit
            # shellcheck disable=SC2086
            echo "typed in" | TMPDIR=$PWD/tmp $before ./jp10 run what.j10 "a b" "it's" '$HOME' > said 2> err
            echo "$? $(ls tmp)" >> said
            cat err >> said
        )
    done
    is "run: $1" "$(cat c/said)" "$(cat j/said)"
    is "run: $1: it ran" here "$(head -n 1 j/said)"
}
part_run() {
    before=
    (
        # a shell shows the signal for what ends by one: 128 and the number
        place signals
        with_script :
        for k in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 24 25 26 27 29 30 31; do
            echo "ulimit -c 0; echo here; kill -$k \$\$; echo and on" | tee c/what.sh > j/what.sh
            alike "it ends by signal $k"
        done
    ) &
    (place r1; with_script 'echo here; read -r one; echo "$one"; echo to err >&2; env | grep -v "^PWD\|^OLDPWD\|^TMPDIR\|^_=" | sort; exit 9'; ONLY_HERE="a = b" alike "input, output, messages and the environment"; is "run: the environment" 1 "$(grep -c '^ONLY_HERE=a = b$' j/said)") &
    n=0
    for before in "$calm" "env --ignore-signal=INT" "env --ignore-signal=QUIT" "env --ignore-signal=INT,QUIT,PIPE,HUP,TERM" \
        "env --block-signal=INT,TERM,PIPE" "env JP10_NO_GUARD=1"; do
        n=$((n + 1))
        (place "s$n"; with_script 'echo here; exec grep "^Sig[BI]" /proc/self/status'; alike "signals as they were: $before") &
    done
    before=
    if has strace "the program of run, when Linux refuses something"; then
        (
            # The program is gone when the shell looks for it.  Its words start with its own name.
            place gone
            with_script :
            for tr in c j; do
                (
                    cd $tr || exit
                    TMPDIR=$PWD/tmp strace -f -o trace -P ./good -P "$PWD/good" -e trace=execve -e inject=execve:error=ENOENT ./jp10 run good.j10 > said 2>&1
                    echo "$? $(ls tmp)" >> said
                )
            done
            is "run, and the program is gone" "$(cat c/said)" "$(cat j/said)"
            is "run, and the program is gone: the shell's words" "1 127" "$(grep -c '^sh: .*\./good: .*not found' j/said) $(tail -n 1 j/said | tr -d ' ')"
            is "run, and the program is gone: by the test" 1 "$(grep -c '"./good".*INJECTED' j/trace)"
        ) &
        (
            place nofork
            strace -o trace -e trace=fork -e inject=fork:error=EAGAIN:when=2 "$J" run good.j10 > out 2>&1
            is "run, and Linux refuses the process for the program" "1 jp10: error: could not run good
    Check that the file was built. new" "$? $(cat out) $(state good)"
        ) &
        (
            # The map cannot be put in its place, so the program is not whole, and is not run
            place nomap
            for tr in "$C" "$J"; do
                strace -f -o trace -e trace=rename -e inject=rename:error=EACCES "$tr" run good.j10 > "said.${tr##*/}" 2>&1
                echo "$? $(state good)" >> "said.${tr##*/}"
            done
            is "run, and the map cannot be written" "$(cat said.jp10-seed)" "$(cat said.check)"
            is "run, and the map cannot be written: it is not run" "0 1 none" "$(grep -c 'it runs' said.check) $(tail -n 1 said.check)"
        ) &
        (
            # Most shells let the signals through by themselves, so only a trace shows this
            place mask
            for how in "" --block-signal=TERM "--block-signal=TERM JP10_NO_GUARD=1"; do
                one="[]"
                [ -z "$how" ] || one="[TERM]"
                rm -f trace.*
                # (a file for each process: in one, a line is split when two are in a call)
                # shellcheck disable=SC2086
                env $how strace -ff -o trace -e trace=rt_sigprocmask,execve "$J" run good.j10 > /dev/null
                who=$(grep -l "^execve(\"/bin/sh\", \[\"sh\", \"-c\", \"'./good'" trace.*)
                is "run: what is held back when the shell starts, $how" "$one" \
                    "$(sed '/^execve("\/bin\/sh"/,$d' "$who" | tail -n 1 | sed 's/.*SIG_SETMASK, \(\[[A-Z ]*\]\).*/\1/')"
            done
        ) &
    fi
    (
        # what the program leaves runs on, nobody waits for it, and it is not the guardian's
        place left
        with_script '(sh -c '\''echo $$ > left; sleep 0.3; ps -o ppid= -p $$ | tr -d " " > parent; exec sleep 60'\'' > /dev/null 2>&1 &)' \
            'while [ ! -s left ]; do sleep 0.01; done' 'if [ -e slow ]; then sleep 0.8; fi' 'exit 3'
        for tr in c j; do
            cd "$p/$tr" || exit
            for slow in 0 1; do
                rm -f left parent
                [ $slow = 0 ] || : > slow
                began=$(now)
                TMPDIR=$PWD/tmp sh -c "$numbered" sh ./jp10 run what.j10
                s=$?
                [ $(($(now) - began)) -lt 5000 ] || s="$s, too late"
                until_true [ -s parent ]
                is "run, and it leaves one, $tr $slow" "3 on not of jp10 " "$s $(runs "$(cat left)" && echo on) $([ "$(cat parent)" = "$(cat pid)" ] && echo of jp10 || echo not of jp10) $(ls tmp)"
                kill -KILL "$(cat left)"
            done
        done
    ) &
    wait
}

# ---- jp10 time (docs/papers/profiler.md, "The JP10 side", 5, 6 and 13) ------------------------------------
# The build is that of run, and the guardian too.
# The same moment, made long: the counter is opened after the process is there, and before it may begin
before_it_begins() {
    # shellcheck disable=SC2086
    strace -f -o trace -e trace=perf_event_open -e inject=perf_event_open:delay_enter=700000 \
        "$NOREAP" left $calm sh -c "$numbered" sh setsid "$J" time good.j10 > out 2>&1 &
    job=$!
    until_true grep -q perf_event_open trace
    kill -TERM "$(cat pid)"
    wait $job
    is "time, TERM before the program begins" "143 new, gone" "$? $(state good), $(never_began && echo gone)"
}
# The other cases, made certain.  certain CASE SIGNAL TO: "ended, not collected" has a program
# that ends while jp10 is held still; all others have one that cannot end by itself.
certain() {
    want=$1
    regs='&\n    regs  rbx rounds : i64\n'
    if [ "$want" = "ended, not collected" ]; then
        more='    mov 1000000000, rounds\n    loop { dec rounds } jnz\n&'
    else
        more='    mov 1, rounds\n    loop { mov ask poll(0, 0, 1000), _ }'
    fi
    sed "s/^function start {/$regs/; s/^    call exit(5)/$more/" good.j10 > slow.j10
    mv slow.j10 good.j10
    # (what it builds is not that of good.j10, so state has to know it)
    "$C" build good.j10 && mv good ref/new && mv good.jplmap ref/new.jplmap
    # shellcheck disable=SC2086
    "$NOREAP" left $calm sh -c "$numbered" sh setsid "$J" time good.j10 > out 2>&1 &
    job=$!
    until_true grep -q 'it runs' out
    read -r it < pid
    if [ "$want" = "ended, not collected" ]; then
        kill -STOP "$it"
        until_true eval 'ps -o stat= --ppid "$it" | grep -q Z'
    fi
    who=$it
    [ "$3" = one ] || who=-$it
    send_and_look "$2" "$who"
    # one that does not end by it shows itself here, and is ended
    until_true still_or_gone "$job" || env kill -KILL -- "-$it"
    wait $job
    met_case "$2" "$3" "$?"
    is "time, made certain, $2 to $3" "$want" "${met:-none: $(cat left), $(tr '\n' '|' < out)}"
    for id in $(pgrep -x good); do [ "$(readlink "/proc/$id/exe")" != "$p/good" ] || kill -KILL "$id"; done
}
# "collected, no report yet", made certain: each wait of jp10 comes back 0.5 seconds late, so the
# program is waited for and gone, and jp10 has not gone on
before_the_report() {
    # shellcheck disable=SC2086
    strace -f -o trace -e trace=wait4 -e inject=wait4:delay_exit=500000 \
        "$NOREAP" left $calm sh -c "$numbered" sh setsid "$J" time good.j10 > out 2>&1 &
    job=$!
    until_true grep -q 'it runs' out
    read -r it < pid
    # (ps writes "good <defunct>" for one that has ended and was not waited for)
    until_true eval '! ps -o comm= --ppid "$it" | grep -q "^good"'
    had_ended= still_ran=
    env kill -TERM -- "$it"
    wait $job
    met_case TERM one "$?"
    is "time, made certain, TERM before the report" "collected, no report yet" "${met:-none: $(cat left), $(tr '\n' '|' < out)}"
}
part_time() {
    (place y1; stops time 0 time good.j10) &
    if has strace "jp10 time stopped before its program begins" && may_count "jp10 time stopped before its program begins"; then
        (place unbegun; before_it_begins) &
        (place unsaid; before_the_report) &
        (place ended; certain "ended, not collected" TERM one) &
        for sig in HUP PIPE TERM; do
            (place "on$sig"; certain "runs on" $sig one) &
            (place "with$sig"; certain "stopped with the group" $sig group) &
        done
        for sig in INT QUIT; do (place "with$sig"; certain "stopped, with a report" $sig group) & done
    fi
    for sig in HUP INT QUIT PIPE TERM; do
        for to in one group; do (place "y$sig$to"; hit $sig $to time) & done
    done
    wait
}
# may_count WHAT: samples can be taken here, or it is a skip
may_count() {
    place may
    "$J" time good.j10 > out 2> err
    grep -q 'does not let you take samples\|cannot take samples' err || return 0
    skip "$1" "leave to count cycles: /proc/sys/kernel/perf_event_paranoid at most 1"
    return 1
}
# as_run WHAT: what.sh under jp10 run and under jp10 time, with $before in front: the same input,
# output, messages, status and what is left; and then the report
as_run() {
    for how in run time; do
        (
            cd j || exit
            # shellcheck disable=SC2086
            echo "typed in" | TMPDIR=$PWD/tmp $before ./jp10 $how what.j10 "a b" "it's" '$HOME' > said.$how 2> err.$how
            echo "$? $(ls tmp)" >> said.$how
        )
    done
    is "time: $1" "$(cat j/said.run j/err.run)" "$(cat j/said.time; sed '/^what ran for .* samples\{0,1\}, one for each /,$d' j/err.time)"
    is "time: $1: it ran, and there is a report" "here 1" "$(head -n 1 j/said.time) $(grep -c '^what ran for .* samples\{0,1\}, one for each ' j/err.time)"
}
part_timed() {
    may_count "the program of jp10 time: signals, a terminal, and what it leaves" || return
    (place y1; with_script 'echo here; read -r one; echo "$one"; echo to err >&2; env | grep -v "^PWD\|^OLDPWD\|^TMPDIR\|^_=" | sort; exit 9'; before=; ONLY_HERE="a = b" as_run "input, output, messages and the environment"; is "time: the environment" 1 "$(grep -c '^ONLY_HERE=a = b$' j/said.time)") &
    n=0
    for before in "$calm" "env --ignore-signal=INT" "env --ignore-signal=QUIT" "env --ignore-signal=INT,QUIT,PIPE,HUP,TERM" \
        "env JP10_NO_GUARD=1"; do
        n=$((n + 1))
        (place "ys$n"; with_script 'echo here; exec grep "^Sig[BI]" /proc/self/status'; as_run "signals as they were: $before") &
        # its files are the three it had, and no pipe or counter of jp10's
        (place "yf$n"; with_script 'echo here; ls /proc/self/fd | wc -l'; as_run "the open files: $before") &
    done
    before=
    (
        # What is held back stays so.  (The shell of jp10 run lets it through, so this is
        # held against the program by itself.)
        place yb
        with_script 'echo here; exec grep "^Sig[BI]" /proc/self/status'
        cd j || exit
        "$C" build what.j10
        env --block-signal=INT,TERM,PIPE ./what > alone
        is "time: some are held back from the start" 1 "$(grep -c '^SigBlk:.*5002$' alone)"
        for guard in "" JP10_NO_GUARD=1; do
            # shellcheck disable=SC2086
            is "time: signals held back, $guard" "$(cat alone)" "$(env --block-signal=INT,TERM,PIPE $guard ./jp10 time what.j10 2> err)"
        done
    ) &
    asks='echo asks; while read -r one; do echo "got $one"; done; exit 7'
    up='send ./jp10 time what.j10\r
expect asks
wait 200'
    end='expect ready
send echo "end $?"\r
expect end 
expect ready
send ./states\r
expect groups 
expect ready'
    (place yt1; only=j; with_script "$asks"; session "time, Ctrl+C" "asks;what ran;end 130;here groups 0" "$up" 'send \x03' "$end") &
    (place yt2; only=j; with_script "$asks"; session "time, Ctrl+\\" "asks;what ran;end 131;here groups 0" "$up" 'send \x1c' "$end") &
    (place yt3; only=j; with_script "$asks"; session "time, to its end" "asks;got one line;what ran;end 7;here groups 0" "$up" 'send one line\r' 'expect got one line' 'send \x04' "$end") &
    (
        # what the program leaves runs on, and nobody waits for it
        place yleft
        with_script '(sh -c '\''echo $$ > left; exec sleep 60'\'' > /dev/null 2>&1 &)' \
            'while [ ! -s left ]; do sleep 0.01; done' 'date +%s%N > ended' 'exit 3'
        cd j || exit
        for guard in "" JP10_NO_GUARD=1; do
            rm -f left ended
            # shellcheck disable=SC2086
            TMPDIR=$PWD/tmp env $guard ./jp10 time what.j10 > said 2> err
            s=$?
            late=$(($(now) - $(cat ended) / 1000000))
            [ $late -lt 1000 ] || s="$s, $late ms after it"
            is "time, and it leaves one, $guard" "3 on 1 " "$s $(runs "$(cat left)" && echo on) $(grep -c '^what ran for ' err) $(ls tmp)"
            kill -KILL "$(cat left)"
        done
    ) &
    wait
}

# ---- the parts ---------------------------------------------------------------------------
PARTS="stops header moments two leaves before early start closed keys refused page taken mistaken lost alone terminal pipe run time timed"
run=$PARTS
if [ -n "${2:-}" ]; then
    run=$2
elif [ -n "${JP10_PART:-}" ]; then
    k=${JP10_PART% *}
    # shellcheck disable=SC2086
    set -- $PARTS
    [ $# -eq "${JP10_PART#* }" ] || { echo "FAIL there are $# parts, and self/test.sh has ${JP10_PART#* }"; exit 1; }
    run=$(printf '%s\n' $PARTS | sed -n "$((k + 1))p")
fi
for one in $run; do
    echo "$one" > "$t/part"             # for the watcher
    "part_$one"
    cd "$ROOT" || exit 2
    wait
done
kill -0 "$(cat "$t/watcher")" 2> /dev/null || echo "FAIL the watcher is gone, so nothing had a time limit" >> "$log"
# how often each case of jp10 time was met: a run that meets only one of them shows here
[ ! -e "$t/met" ] || sort "$t/met" | uniq -c | sed 's/^ *\([0-9]*\) \(.*\)/time met, \2, \1 times/'
grep '^FAIL' "$log"
bad=$(($(grep -c '^FAIL' "$log") + fail))
echo "guardian-cases $(wc -l < "$log")"
echo "skipped $skipped"
echo "guardian-fail $bad"
[ "$bad" -eq 0 ]

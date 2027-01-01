#!/bin/sh
# build-files.sh - jp10 build writes over no file it did not make, and
# deletes none (section 13, and the broken copies of section 12).
#
#   sh tests/build-files.sh JP10 DIR
#
# In DIR, a new folder: files written by hand beside each source, under
# every name a build could use, must be the same to the byte after a build
# that works, after each way it can fail and after each signal that stops
# it; there must be no line map (NAME.jplmap) then, and no program without
# one; and its own temporary folder must be gone, as must that of jp10 learn,
# header and users when a signal stops them.  Prints "pass WHAT", or "FAIL WHAT" and the details,
# and "none WHAT" for a check of a command that this jp10 does not have.
[ -n "$1" ] && [ -n "$2" ] || { echo "usage: sh tests/build-files.sh JP10 DIR" >&2; exit 2; }
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
case $1 in /*) JP10=$1 ;; *) JP10=$PWD/$1 ;; esac
NOREAP=$(cd "$(dirname "$0")/tools" && pwd)/noreap
NOCHLD=${NOREAP%/*}/nochld
D=$2
chmod -R u+rwx "$D" 2> /dev/null
rm -rf "$D"
mkdir -p "$D/tmp"
cd "$D" || exit 1             # jp10 shows the names in it without a folder
D=$(pwd)
export TMPDIR="$D/tmp"

pass() { echo "pass $1"; }
fail() {
    echo "FAIL $1"
    shift
    printf '%s\n' "$@" | sed 's/^/      /'
}

# by_hand NAME: files of the user's beside NAME.j10, and a copy of them
by_hand() {
    rm -rf "$D/copy"
    mkdir "$D/copy"
    for end in s o jp10-check c out map jplmap.new; do
        echo "written by hand: $1.$end" > "$D/$1.$end"
        cp "$D/$1.$end" "$D/copy/"
    done
}
# kept NAME: says what is not as it was
kept() {
    for f in "$D"/copy/*; do
        cmp "$f" "$D/${f##*/}" 2>&1
    done
    [ -z "$(ls -A "$D/tmp")" ] || echo "left in TMPDIR: $(ls -A "$D/tmp")"
}
# try WHAT NAME STATUS COMMAND...: the command's status, and every file kept
try() {
    what=$1; name=$2; want=$3
    shift 3
    by_hand "$name"
    "$@" > "$D/said" 2>&1
    status=$?
    wrong=$(kept)
    if [ $status = "$want" ] && [ -z "$wrong" ]; then
        pass "$what"
    else
        fail "$what" "status $status, wanted $want" "$wrong" "$(head -5 "$D/said")"
    fi
}

write() {       # NAME LINE...: a program with these lines in start
    n=$1
    shift
    { printf 'program p\n%s\nfunctions\n    start()\n\ncode\nfunction start {\n' "$uses"; printf '    %s\n' "$@"; echo '}'; } > "$D/$n.j10"
}
uses=
write plain 'call exit(3)'
write refused 'mov 1, nothing'
uses='use cstd'
write withc 'call printf("%d\n", 1)' 'call exit(3)'

try "a FILE.s and a FILE.o written by hand survive jp10 build" plain 0 "$JP10" build "$D/plain.j10"
try "they survive a build with --check over the program of the one before" plain 0 "$JP10" build --check "$D/plain.j10"
try "they survive jp10 run" plain 3 "$JP10" run "$D/plain.j10"
try "they survive the build of a program that uses C" withc 0 "$JP10" build "$D/withc.j10"
try "they survive a build jp10 refuses" refused 1 "$JP10" build "$D/refused.j10"

# says WHAT NAME TEXT: that build fails with this message, and nothing else
says() {
    try "$1" "$2" 1 "$JP10" build "$D/$2.j10"
    if [ "$(cat "$D/said")" = "$3" ]; then
        pass "$1: the message"
    else
        fail "$1: the message" "$(cat "$D/said")"
    fi
}
# maps: every line map there is, whole or half (but the user's jplmap.new)
maps() { ls -d "$D"/*.jplmap* 2> /dev/null | grep -v '\.jplmap\.new$'; }
# fake NAME LINE...: a NAME that is found before the system's
SYSTEM_PATH=$PATH
fake() {
    rm -rf "$D/fake"
    mkdir "$D/fake"
    tool=$1
    shift
    { echo '#!/bin/sh'; printf '%s\n' "$@"; } > "$D/fake/$tool"
    chmod +x "$D/fake/$tool"
    PATH=$D/fake:$SYSTEM_PATH
}
uses=
write asm 'regs  rcx n : i64' 'mov 5, n' 'asm changes rax {' 'movq $1, %rax' 'nonsense %rax    # why' '}' 'imul 3, n' 'call exit(3)'
says "a mistake in an asm block" asm "$D/asm.j10:12: error: as could not assemble this line: no such instruction: \`nonsense %rax'
            movl     \$5, %ecx
            movq \$1, %rax
      >     nonsense %rax
            imulq    \$3, %rcx, %rcx
            movl     \$3, %edi
    The mistake is in the asm block on line 10."
# found at the end of the file, but its asm block is what as names next
write open 'asm changes rax {' '.if 1' '}' 'call exit(3)'
"$JP10" build "$D/open.j10" > "$D/said" 2>&1
if [ $? = 1 ] && grep -q '^    The mistake is in the asm block on line 8\.$' "$D/said" && grep -q '^      >     \.if 1$' "$D/said"; then
    pass "a mistake in an asm block that as finds only at the end of the file"
else
    fail "a mistake in an asm block that as finds only at the end of the file" "$(cat "$D/said")"
fi
write times 'regs  rcx n : i64' 'mov 5, n' 'imul 3, n' 'call exit(3)'
write both 'regs  rcx n : i64' 'mov 5, n' 'asm changes rax {' 'movq $1, %rax' '}' 'imul 3, n' 'call exit(3)'
# (an as that finds jp10's own imulq spoilt)
fake as 'for f; do case $f in *.s) sed s/imulq/imulqq/ "$f" > "$f.new" && cat "$f.new" > "$f"; rm "$f.new" ;; esac; done' \
    "PATH='$SYSTEM_PATH'" 'exec as "$@"'
bug="jp10: error: as could not assemble this line: no such instruction: \`imulqq \$3,%rcx,%rcx'
            .cfi_undefined %rip
            movl     \$5, %ecx
      >     imulq    \$3, %rcx, %rcx
            movl     \$3, %edi
            movl     \$60, %eax
    It came from times.j10:10: imul 3, n
    This is a bug in jp10; jp10 asm times.j10 shows all of it."
says "a line of jp10's own that as refuses" times "$bug"
"$JP10" build "$D/both.j10" > "$D/said" 2>&1
if [ $? = 1 ] && grep -q '^    It came from both.j10:13: imul 3, n$' "$D/said" \
   && grep -q '^    This is a bug in jp10, unless an asm block led to it; jp10 asm both.j10 shows all of it\.$' "$D/said"; then
    pass "a line of jp10's own that as refuses, in a program with an asm block"
else
    fail "a line of jp10's own that as refuses, in a program with an asm block" "$(cat "$D/said")"
fi
fake ld 'exit 1'
says "a program ld cannot link" plain "jp10: error: ld could not link the program
    This is a bug in jp10; jp10 asm plain.j10 shows all of it."
fake gcc 'exit 1'
says "a program that uses C which gcc cannot link" withc "jp10: error: gcc could not link the program
    Check that the C libraries the link lines name are installed."
fake as 'exit 127'
says "an as that is not there" plain "jp10: error: as is not installed
    Install it: it is part of binutils."
fake as 'kill -KILL $$'
says "an as that something else ended" plain "jp10: error: as was stopped before it was done (signal 9)
    Build the program again."

# Stopped by a signal while as, ld or gcc works: the folder goes, the tool
# is stopped too, no half a program is left, and jp10 ends by that signal.
# (The tool sends it, to the process jp10 is: sh, then exec.  ulimit: no
# core file for QUIT.)
# A shell's job in the background ignores INT and QUIT, and so does all it
# starts, jp10 too, and what nohup starts ignores HUP: that is as it should be.
NOT_IGNORED="env --default-signal=HUP,INT,QUIT,PIPE,TERM"
$NOT_IGNORED true 2> /dev/null || NOT_IGNORED=
# gone: the tool has ended, though maybe nobody has collected it yet (Z, a
# zombie: this may be a container whose init never does), and jp10 left
# nothing it had not waited for (noreap)
gone() {
    [ -s "$D/tool" ] || { echo "the tool did not run"; return 1; }
    state=$(sed 's/.*) //; s/ .*//' "/proc/$(cat "$D/tool")/stat" 2> /dev/null)
    case $state in ""|Z|X) ;; *) echo "the tool still runs ($state)"; return 1 ;; esac
    [ -e "$D/left" ] && [ ! -s "$D/left" ] || { echo "jp10 did not wait for: $(cat "$D/left" 2>&1)"; return 1; }
}
stopped() {     # TOOL PROGRAM SIGNAL NUMBER
    fake "$1" 'for f; do [ "$last" = -o ] && echo half > "$f"; last=$f; done' \
        "echo \$\$ > '$D/tool'" "kill -$3 \$(cat '$D/pid')" 'exec sleep 20'
    rm -f "$D/$2" "$D/tool" "$D/left"
    echo "jplmap 1" > "$D/$2.jplmap"
    try "stopped by $3 while $1 works" "$2" $((128 + $4)) \
        "$NOREAP" "$D/left" $NOT_IGNORED sh -c 'ulimit -c 0; echo $$ > "$1"; exec "$2" build "$3"' sh "$D/pid" "$JP10" "$D/$2.j10"
    # (the old line map goes when the program does, just before ld or gcc)
    left='nor a line map'
    old=
    [ "$1" != as ] || { left='and the old line map does'; old=$D/$2.jplmap; }
    if why=$(gone) && [ ! -e "$D/$2" ] && [ "$(maps)" = "$old" ]; then
        pass "stopped by $3 while $1 works: $1 is stopped too, and no half a program stays, $left"
    else
        fail "stopped by $3 while $1 works: $1 is stopped too, and no half a program stays, $left" "$why" "$(ls -l "$D/$2" 2>&1)" "$(maps)"
        kill "$(cat "$D/tool")" 2> /dev/null
    fi
}
stopped as plain HUP 1
stopped as plain INT 2
stopped as plain QUIT 3
stopped as plain PIPE 13
stopped as plain TERM 15
stopped ld plain INT 2
stopped ld plain TERM 15
stopped gcc withc INT 2
stopped gcc withc TERM 15
# A tool with a child of its own that TERM does not end, as gcc has cc1: the tool ends
# first, and then only jp10 can wait for the child, which it kills after 2 seconds.
# (The child says when it ignores TERM; only then is jp10 stopped.)
fake as "(trap '' TERM; echo ready > '$D/ready'; exec sleep 20) &" "echo \$! > '$D/child'" \
    'n=0; while [ ! -s '"'$D/ready'"' ] && [ $n -lt 200 ]; do sleep 0.05; n=$((n + 1)); done' \
    "echo \$\$ > '$D/tool'" "kill -TERM \$(cat '$D/pid')" 'exec sleep 20'
rm -f "$D/plain" "$D/tool" "$D/left" "$D/pid" "$D/child" "$D/ready"
"$NOREAP" "$D/left" $NOT_IGNORED sh -c 'echo $$ > "$1"; exec "$2" build "$3"' sh "$D/pid" "$JP10" "$D/plain.j10" > "$D/said" 2>&1
status=$?
if [ -s "$D/ready" ] && [ $status = 143 ] && why=$(gone) && [ -z "$(ls -A "$D/tmp")" ]; then
    pass "what as started itself is waited for too, when jp10 is stopped"
else
    fail "what as started itself is waited for too, when jp10 is stopped" "status $status" "ready: $(cat "$D/ready" 2>&1)" "$why" "$(ls -A "$D/tmp")"
    kill -KILL "$(cat "$D/child")" "$(cat "$D/tool")" 2> /dev/null
    rm -rf "$D"/tmp/jp10-*
fi
# one that does not end when it is asked to: killed, after 2 seconds
fake as "trap '' TERM" "echo \$\$ > '$D/tool'" "kill -TERM \$(cat '$D/pid')" 'n=0; while [ $n -lt 20 ]; do sleep 1; n=$((n + 1)); done'
rm -f "$D/plain" "$D/tool" "$D/left" "$D/pid"
"$NOREAP" "$D/left" sh -c 'echo $$ > "$1"; exec "$2" build "$3"' sh "$D/pid" "$JP10" "$D/plain.j10" > "$D/said" 2>&1 &
noreap=$!
# (2 seconds are 400 naps of jp10's.  After 1,000 it will never do it, however busy the
# computer is; and one that is only slow has not had them)
naps() { sed -n 's/^voluntary_ctxt_switches:[^0-9]*//p' "/proc/$(cat "$D/pid")/status" 2> /dev/null; }
never=
while kill -0 $noreap 2> /dev/null; do
    if [ -s "$D/pid" ] && [ "$(naps || echo 0)" -gt 1000 ] 2> /dev/null; then
        never="1,000 naps, and it is not killed"
        kill -KILL "$(cat "$D/pid")" "$(cat "$D/tool")" 2> /dev/null
        break
    fi
    sleep 0.05
done
wait $noreap
status=$?
if [ -z "$never" ] && [ $status = 143 ] && why=$(gone) && [ -z "$(ls -A "$D/tmp")" ]; then
    pass "an as that ignores TERM is killed when jp10 is stopped"
else
    fail "an as that ignores TERM is killed when jp10 is stopped" "$never" "status $status" "$why" "$(ls -A "$D/tmp")"
    kill -KILL "$(cat "$D/pid")" "$(cat "$D/tool")" 2> /dev/null
    rm -rf "$D"/tmp/jp10-*
fi

# The other commands with a folder of their own in TMPDIR, in the same way:
# cut WHAT TOOL SIGNAL NUMBER ARGUMENTS...
cut() {
    what="$1 stopped by $3"; tool=$2; name=$3; number=$4
    shift 4
    own=:           # gcc has a file of its own in TMPDIR, which it may not get to remove
    [ "$tool" != gcc ] || own=': > "$TMPDIR/ccStopped.s"'
    fake "$tool" "echo \$\$ > '$D/tool'" "$own" "ls '$D/tmp' > '$D/there'" "kill -$name \$(cat '$D/pid')" 'exec sleep 20'
    rm -f "$D/tool" "$D/there" "$D/left"
    ls -A "$D/part" > "$D/part.before"
    "$NOREAP" "$D/left" $NOT_IGNORED sh -c 'ulimit -c 0; echo $$ > "$1"; shift; exec "$@"' sh "$D/pid" "$JP10" "$@" > "$D/said" 2>&1
    status=$?
    left=$(ls -A "$D/tmp"; ls -A "$D/part" | cmp - "$D/part.before" 2>&1)
    if [ $status = $((128 + number)) ] && [ -z "$left" ] && grep -q '^jp10-' "$D/there" && why=$(gone); then
        pass "$what leaves nothing behind, and $tool is stopped too"
    else
        fail "$what leaves nothing behind" "status $status" "$why" "left: $left" "there while it ran: $(cat "$D/there" 2>&1)" "$(head -3 "$D/said")"
        kill "$(cat "$D/tool")" 2> /dev/null
        rm -rf "$D"/tmp/jp10-* "$D"/tmp/ccStopped.s
    fi
}
mkdir "$D/part"
echo 'int one(void) { return 1; }' > "$D/part/one.c"
PATH=$SYSTEM_PATH
"$JP10" header ctypes ctype.h > "$D/part/ctypes.j10" 2> "$D/said"
cp "$D/part/ctypes.j10" "$D/ctypes.old"
# (jp10 of 2.0 has no learn; jp10-seed has)
learns=$("$JP10" 2>&1 | grep "^ *jp10 learn FILE")
for s in "HUP 1" "INT 2" "TERM 15"; do
    [ -z "$learns" ] || cut "jp10 learn" gcc $s learn "$D/part/one.c"
    cut "jp10 header" gcc $s header ctypes ctype.h
    cut "jp10 header --again" gcc $s header --again "$D/part/ctypes.j10"
    cut "jp10 users" find $s users print "$D/part"
done
fake gcc 'exit 1'
"$JP10" header --again "$D/part/ctypes.j10" > "$D/said" 2>&1
status=$?
if [ $status = 1 ] && [ -z "$(find "$D/part" -name '.jp10-*')" ] && [ -s "$D/ctypes.old" ] && cmp -s "$D/part/ctypes.j10" "$D/ctypes.old" && [ -z "$(ls -A "$D/tmp")" ]; then
    pass "jp10 header --again that fails leaves the old file, and no new one"
else
    fail "jp10 header --again that fails leaves the old file, and no new one" "status $status" "$(ls -A "$D/part" "$D/tmp")" "$(head -3 "$D/said")"
fi
PATH=$SYSTEM_PATH
rm -rf "$D/fake"

# refuse WHEN COMMAND...: Linux refuses the command process number WHEN, or each
# from there on with "3+".  jp10 starts its tools in a child of its own, by fork,
# which gcc and sh never call, and jp10-seed in itself, by the clone of the C library.
# strace counts for each process, so WHEN is the number of the tool in both.
refuse() {
    when=$1
    shift
    if [ "$calls" = fork ]; then
        strace -f -o "$D/trace" -e trace=fork -e inject=fork:error=EAGAIN:when=$when "$@"
    else
        strace -o "$D/trace" -e trace=process -e inject=fork,vfork,clone,clone3:error=EAGAIN:when=$when "$@"
    fi
}
# no_process ARGUMENTS...: Linux refuses jp10 every process, so it can start no rm either
no_process() {
    refuse 1+ "$JP10" "$@" > "$D/said" 2>&1
    status=$?
    left=$(ls -A "$D/tmp")
    if [ $status = 1 ] && [ -z "$left" ] && grep -q INJECTED "$D/trace"; then
        pass "jp10 $what that Linux refuses a process leaves nothing behind"
    else
        fail "jp10 $what that Linux refuses a process leaves nothing behind" "status $status" "left: $left" "$(head -3 "$D/said")"
        rm -rf "$D"/tmp/jp10-*
    fi
}
if command -v strace > /dev/null 2>&1; then
    strace -o "$D/trace" -e trace=fork "$JP10" build "$D/plain.j10" > /dev/null 2>&1
    calls=clone
    ! grep -q '^fork(' "$D/trace" || calls=fork
    [ -z "$learns" ] || what=learn no_process learn "$D/part/one.c"
    what=header no_process header ctypes ctype.h
    what="header --again" no_process header --again "$D/part/ctypes.j10"
    what=users no_process users print "$D/part"

    # each_process WHAT TOOLS WORDS ARGUMENTS...: every process that jp10 starts is
    # refused in its turn: the name of that tool and the reason, WORDS in front, and
    # nothing left; no file written, and none called checked.  (users has printed
    # the lines it found.)  TOOLS: their names in order, where rounds of gcc and its
    # probe count as one.
    each_process() {
        what="jp10 $1, with each of its processes refused in turn, says which and why"
        tools=$2 words=$3 named= wrong= number=1
        shift 3
        while [ $number -le 60 ]; do
            refuse $number "$JP10" "$@" > "$D/said" 2> "$D/err"
            status=$?
            grep -q INJECTED "$D/trace" || break
            tool=$(sed -n "1s/^jp10: error: $words\\(.*\\) could not be started\$/\\1/p" "$D/err")
            [ $status = 1 ] && [ -n "$tool" ] && ! grep -qv "^print_i64: \|:  call print_i64(5)\$" "$D/said" && [ -z "$(ls -A "$D/tmp")" ] \
                && [ "$(sed 1d "$D/err")" = "    Linux refused to start a process. Try it again." ] \
                || { wrong="process $number: status $status, left: $(ls -A "$D/tmp"), $(head -3 "$D/said" "$D/err")"; break; }
            named="$named$tool, "
            number=$((number + 1))
        done
        rm -rf "$D"/tmp/jp10-*
        named=$(echo "$named" | sed 's/\(gcc, its probe, \)\(gcc, its probe, \)*/\1/')
        if [ -z "$wrong" ] && [ $status = 0 ] && [ "$named" = "$tools" ]; then
            pass "$what"
        else
            fail "$what" "$wrong" "status $status at process $number" "named:  $named" "wanted: $tools"
        fi
    }
    # a library with both kinds of link line, made from a version of its C library
    fake pkg-config 'case $1 in --version) echo 1.8 ;; --modversion) echo 1.0 ;; --libs) echo -lm ;; esac'
    cp "$D/part/ctypes.j10" "$D/ctypes.j10"
    printf 'library linked\nlink lib m\nlink pkg-config fakelib\n\nfunctions\n    public c labs(number: i64) returns i64\n' > "$D/linked.j10"
    printf 'program links\n\nuse ctypes\nuse linked\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call labs(5)\n    call isalnum(65)\n    call exit(0)\n}\n' > "$D/links.j10"
    # a file that uses the name, to be checked
    mkdir "$D/uses"
    printf 'program one\n\nuse print\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call print_i64(5)\n    call print_end()\n    call exit(0)\n}\n' > "$D/uses/one.j10"
    each_process "build" "as, ld, " "" build "$D/plain.j10"
    each_process "build of a program that uses C" "getconf, gcc, pkg-config, pkg-config, as, gcc, " "" build "$D/links.j10"
    PATH=$SYSTEM_PATH
    each_process "header" "gcc, gcc, gcc, gcc, gcc, gcc, its probe, getconf, " "jp10 header: " header ctypes ctype.h
    each_process "users --check" "find, find, jp10 check, " "jp10 users: " users --check print_i64 "$D/uses"
    rm -rf "$D/fake" "$D/links" "$D/links.jplmap" "$D/uses"
else
    echo "skip strace jp10 learn, header, users and build that Linux refuses a process"
fi

# Whoever starts jp10 may ignore CHLD, and then so does jp10, until it says otherwise:
# Linux would not tell how a tool ended.
# make test starts jp10 through a script that sets a limit, and a shell may set CHLD back
# to its default.  So $UNHEARD is that script with nochld as the last step before jp10.
UNHEARD=$D/unheard
if [ "$(head -c 2 "$JP10")" = '#!' ]; then
    direct=$(sed -n 's/^exec "\(.*\)" "\$@"$/\1/p' "$JP10")
    sed "s|^exec |exec \"$NOCHLD\" |" "$JP10" > "$UNHEARD"
else
    direct=$JP10
    printf '#!/bin/sh\nexec "%s" "%s" "$@"\n' "$NOCHLD" "$JP10" > "$UNHEARD"
fi
# The same script with sed in jp10's place shows what jp10 gets: the bit of signal 17 in
# the ones that are ignored.
sed "s|\"$direct\"|\"$(command -v sed)\"|" "$UNHEARD" > "$UNHEARD.look"
chmod +x "$UNHEARD" "$UNHEARD.look"
ignored=$("$UNHEARD.look" -n 's/^SigIgn:.*\(.\)....$/\1/p' /proc/self/status)
case $ignored in
    1|3|5|7|9|b|d|f) ;;
    *) fail "tests/tools/nochld starts a program with CHLD ignored" "SigIgn: $ignored" "$(cat "$UNHEARD.look")" ;;
esac
[ "$(head -c 4 "$direct" | tail -c 3)" = ELF ] || fail "nochld starts jp10 itself, and no script" "it starts: $direct"
# unheard STATUS ARGUMENTS...: with CHLD ignored jp10 does what it does without
unheard() {
    want=$1
    shift
    "$JP10" "$@" > "$D/said" 2>&1
    first=$?
    "$UNHEARD" "$@" > "$D/said.unheard" 2>&1
    status=$?
    if [ "$first $status" = "$want $want" ] && cmp -s "$D/said" "$D/said.unheard" && [ -z "$(ls -A "$D/tmp")" ]; then
        pass "jp10 $1 with CHLD ignored does what it does without"
    else
        fail "jp10 $1 with CHLD ignored does what it does without" "status $status, without $first, wanted $want" "$(head -3 "$D/said.unheard")"
        rm -rf "$D"/tmp/jp10-*
    fi
}
mkdir "$D/heard"
cp "$D/plain.j10" "$D/withc.j10" "$D/heard/"
unheard 0 build "$D/heard/plain.j10"
unheard 3 run "$D/heard/withc.j10"
unheard 0 header ctypes ctype.h
unheard 0 users --check printf "$D/heard"
[ -z "$learns" ] || unheard 0 learn "$D/part/one.c"
# (jp10-seed has no time; the times are other ones in each run)
if "$JP10" 2>&1 | grep -q '^ *jp10 time FILE'; then
    "$UNHEARD" time "$D/heard/plain.j10" > "$D/said" 2>&1
    status=$?
    if [ $status = 3 ] && grep -q '^plain ran for .* seconds' "$D/said" && ! grep -q error "$D/said"; then
        pass "jp10 time with CHLD ignored builds and measures the program"
    else
        fail "jp10 time with CHLD ignored builds and measures the program" "status $status" "$(head -3 "$D/said")"
    fi
else
    echo "none jp10 time with CHLD ignored"
fi
rm -rf "$D/heard" "$D/said.unheard"
# jp10 upgrade checks the new text in a process of its own, and when that fails the file
# stays as it is.  Here it fails: the library is a link to standard error, where jp10
# finds other.text, and that process, which has /dev/null there, finds nothing.
write_old() {
    printf 'program old\nuse other\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call one()\n    call exit_group(3)\n}\n' > "$D/upgrade/old.j10"
}
mkdir "$D/upgrade"
write_old
cp "$D/upgrade/old.j10" "$D/upgrade/before"
printf 'library other\n\nfunctions\n    public one()\n\ncode\nfunction one { }\n' > "$D/upgrade/other.text"
ln -s /proc/self/fd/2 "$D/upgrade/other.j10"
"$UNHEARD" upgrade "$D/upgrade/old.j10" > "$D/said" 2>> "$D/upgrade/other.text"
status=$?
if [ $status = 1 ] && cmp -s "$D/upgrade/before" "$D/upgrade/old.j10" && [ ! -s "$D/said" ] \
   && grep -q 'would not pass the check any more' "$D/upgrade/other.text"; then
    pass "jp10 upgrade with CHLD ignored leaves the file when its check fails"
else
    fail "jp10 upgrade with CHLD ignored leaves the file when its check fails" "status $status" "$(diff "$D/upgrade/before" "$D/upgrade/old.j10")" "$(cat "$D/said" "$D/upgrade/other.text")"
fi
rm "$D/upgrade/other.j10"
printf 'library other\n\nfunctions\n    public one()\n\ncode\nfunction one { }\n' > "$D/upgrade/other.j10"
write_old
"$UNHEARD" upgrade "$D/upgrade/old.j10" > "$D/said" 2>&1
status=$?
if [ $status = 0 ] && grep -q '^    call one()$' "$D/upgrade/old.j10" && grep -q '^    ask exit_group(3)$' "$D/upgrade/old.j10" \
   && grep -q '1 call is ask now' "$D/said"; then
    pass "jp10 upgrade with CHLD ignored changes the file when its check passes"
else
    fail "jp10 upgrade with CHLD ignored changes the file when its check passes" "status $status" "$(cat "$D/said" "$D/upgrade/old.j10")"
fi
rm -rf "$D/upgrade"

# taken WHAT: plain is a file jp10 did not make
taken() {
    cp -p "$D/plain" "$D/mine"
    by_hand plain
    "$JP10" build "$D/plain.j10" > "$D/said" 2>&1
    status=$?
    wrong=$(cmp "$D/mine" "$D/plain" 2>&1; kept)
    if [ $status = 1 ] && [ -z "$wrong" ] && [ "$(cat "$D/said")" = "jp10: error: cannot make the program plain: there is a file of that name, and jp10 did not make it
    The program goes beside plain.j10, named after it.  Rename that file, or delete it if you do not need it." ]; then
        pass "$1 where the program goes is refused, and kept"
    else
        fail "$1 where the program goes is refused, and kept" "status $status" "$wrong" "$(cat "$D/said")"
    fi
    chmod u+rw "$D/plain" "$D/mine"
    rm -f "$D/plain" "$D/mine"
}
rm -f "$D/plain"
printf '#!/bin/sh\necho mine.j10\n' > "$D/plain"
taken "a script"
: > "$D/plain"
taken "an empty file"
echo 'char *s = "plain.j10"; int main(void) { return s[0]; }' > "$D/other.c"
gcc -o "$D/plain" "$D/other.c"
taken "a program gcc made, with .j10 in its text"
"$JP10" build "$D/plain.j10"
head -c 700 "$D/plain" > "$D/cut" && mv "$D/cut" "$D/plain"
taken "a program cut short"
if [ "$(id -u)" != 0 ]; then
    echo secret > "$D/plain"
    chmod 0 "$D/plain"
    "$JP10" build "$D/plain.j10" > "$D/said" 2>&1
    status=$?
    chmod 600 "$D/plain"
    if [ $status = 1 ] && [ "$(cat "$D/plain")" = secret ] && grep -q 'jp10 did not make it' "$D/said"; then
        pass "a file it cannot read is refused, and kept"
    else
        fail "a file it cannot read is refused, and kept" "status $status" "$(cat "$D/said")"
    fi
    rm -f "$D/plain"
    mkdir "$D/shut"
    cp "$D/plain.j10" "$D/shut/"
    chmod 555 "$D/shut"
    "$JP10" build "$D/shut/plain.j10" > "$D/said" 2>&1
    status=$?
    chmod 755 "$D/shut"
    if [ $status = 1 ] && [ "$(cat "$D/said")" = "jp10: error: cannot write shut/plain
    Check that you can write to that folder." ]; then
        pass "a folder it cannot write to is said, not blamed on ld"
    else
        fail "a folder it cannot write to" "status $status" "$(cat "$D/said")"
    fi
else
    echo "skip 2 a file it cannot read, and a folder it cannot write to"
fi
# The line map, plain.jplmap
map=$D/plain.jplmap
id_of() { readelf -n "$1" 2> /dev/null | sed -n 's/^ *Build ID: //p'; }
write plain 'call exit(3)'
"$JP10" build "$D/plain.j10"
cp "$map" "$D/first"
write plain 'call exit(4)'
"$JP10" build "$D/plain.j10"
if [ "$(sed -n 2p "$map")" = "id $(id_of "$D/plain")" ] && [ "$(sed -n 2p "$map")" != "$(sed -n 2p "$D/first")" ] && [ "$(maps)" = "$map" ] \
   && [ "$(stat -c %a "$map")" = "$(stat -c %a "$D/plain.j10")" ]; then
    pass "a second build replaces the line map: it has the new program's ID"
else
    fail "a second build replaces the line map: it has the new program's ID" "$(id_of "$D/plain")" "$(head -3 "$map")" "$(maps)"
fi
# map_taken WHAT: there is something at plain.jplmap that jp10 did not make
map_taken() {
    rm -f "$D/plain"
    ls -ld "$map" > "$D/mine"
    [ ! -f "$map" ] || cat "$map" >> "$D/mine" 2> /dev/null
    by_hand plain
    timeout 10 "$JP10" build "$D/plain.j10" > "$D/said" 2>&1
    status=$?
    wrong=$({ ls -ld "$map"; [ ! -f "$map" ] || cat "$map" 2> /dev/null; } | cmp "$D/mine" - 2>&1; kept)
    if [ $status = 1 ] && [ -z "$wrong" ] && [ ! -e "$D/plain" ] && [ "$(cat "$D/said")" = "$2" ]; then
        pass "$1 where the line map goes is refused, and kept, and no program is made"
    else
        fail "$1 where the line map goes is refused, and kept, and no program is made" "status $status" "$wrong" "$(cat "$D/said")"
    fi
    chmod u+rwx "$map" 2> /dev/null
    rm -rf "$map" "$D/mine"
}
not_mine="jp10: error: cannot make the line map plain.jplmap: there is a file of that name, and jp10 did not make it
    The map goes beside plain.j10, named after it.  Rename that file, or delete it if you do not need it."
echo "jplmaps of my own" > "$map"
map_taken "a text" "$not_mine"
: > "$map"
map_taken "an empty file" "$not_mine"
rm -f "$map"
ln -s nowhere "$map"
map_taken "a link to nothing" "$not_mine"
rm -f "$map"
mkfifo "$map"
map_taken "a pipe" "$not_mine"
rm -rf "$map"
mkdir "$map"
map_taken "a folder" "jp10: error: cannot make the line map plain.jplmap: there is a folder of that name
    The map goes beside plain.j10, named after it.  Rename the folder, or the .j10 file."
# A build that fails: no map, and no program without one.  neither WHAT TEXT
neither() {
    try "$1" plain 1 "$JP10" build "$D/plain.j10"
    [ -d "$map" ] && rmdir "$map"
    if [ -z "$(maps)" ] && [ ! -e "$D/plain" ] && [ "$(cat "$D/said")" = "$2" ]; then
        pass "$1: the message, and neither a program nor a line map"
    else
        fail "$1: the message, and neither a program nor a line map" "$(maps)" "$(ls "$D/plain" 2>&1)" "$(cat "$D/said")"
    fi
}
"$JP10" build "$D/plain.j10"
before=$(cat "$D/plain" "$map" | cksum)
fake as 'exit 1'
try "an as that fails" plain 1 "$JP10" build "$D/plain.j10"
if [ "$(cat "$D/plain" "$map" 2>&1 | cksum)" = "$before" ] && [ "$(maps)" = "$map" ]; then
    pass "an as that fails leaves the program and its line map as they were"
else
    fail "an as that fails leaves the program and its line map as they were" "$(maps)" "$(cat "$D/said")"
fi
PATH=$SYSTEM_PATH
"$JP10" build "$D/plain.j10"
rm "$D/plain"
fake ld 'exit 1'
neither "a ld that fails" "jp10: error: ld could not link the program
    This is a bug in jp10; jp10 asm plain.j10 shows all of it."
fake ld "PATH='$SYSTEM_PATH'" "mkdir '$map'" 'exec ld "$@"'
neither "a line map that cannot be written" "jp10: error: cannot write plain.jplmap
    Check that you can write to that folder, and that the disk is not full."
fake ld "PATH='$SYSTEM_PATH'" 'shift; exec ld "$@"'
neither "a program without a build ID" "jp10: error: cannot make the line map: plain has no build ID
    The program needs as and ld from binutils; if they are, this is a bug in jp10."
PATH=$SYSTEM_PATH
rm -rf "$D/fake"
# Wherever a build stops, a program is never without its line map, and a map is
# never another program's.  Each starts with a program and its map of an older
# source.  When as stops it both are as they were; from ld or gcc on both are gone.
# (withc is linked by gcc.)
# after TOOL PROGRAM STATUS WHAT LINE...: the tool that these lines make
after() {
    tool=$1; prog=$2; want=$3; what="$1 $4"
    shift 4
    PATH=$SYSTEM_PATH
    sed "s/call exit([0-9]*)/call exit(5)/" "$D/$prog.j10" > "$D/older"
    cp "$D/$prog.j10" "$D/newer"
    cp "$D/older" "$D/$prog.j10"
    "$JP10" build "$D/$prog.j10" > "$D/said" 2>&1
    was=$(cat "$D/$prog" "$D/$prog.jplmap" 2>&1 | cksum)
    sed "s/call exit([0-9]*)/call exit(6)/" "$D/newer" > "$D/$prog.j10"
    older_id=$(id_of "$D/$prog")
    fake "$tool" "REAL='$(command -v "$tool")'" "PATH='$SYSTEM_PATH'" "$@"
    $NOT_IGNORED sh -c 'ulimit -c 0; echo $$ > "$1"; exec "$2" build "$3"' sh "$D/pid" "$JP10" "$D/$prog.j10" > "$D/said" 2>&1
    status=$?
    PATH=$SYSTEM_PATH
    cp "$D/newer" "$D/$prog.j10"
    if [ "$tool" = as ]; then
        [ "$(cat "$D/$prog" "$D/$prog.jplmap" 2>&1 | cksum)" = "$was" ] && [ -n "$older_id" ] \
            && [ "$(sed -n 2p "$D/$prog.jplmap")" = "id $older_id" ]
        good=$?
        left="the older program and its line map are as they were"
    else
        [ -n "$older_id" ] && [ ! -e "$D/$prog" ] && [ -z "$(maps)" ]
        good=$?
        left="neither a program nor a line map is left"
    fi
    if [ $good = 0 ] && [ $status = "$want" ]; then
        pass "$what: $left"
    else
        fail "$what: $left" "status $status, wanted $want" "$(ls -l "$D/$prog" "$D/$prog.jplmap" 2>&1)" "$(head -5 "$D/said")"
    fi
    rm -f "$D/$prog" "$D/$prog.jplmap" "$D/older" "$D/newer"
}
rm -f "$D"/plain "$D"/plain.jplmap "$D"/withc "$D"/withc.jplmap
for pair in "as plain" "ld plain" "gcc withc"; do
    t=${pair% *}
    p=${pair#* }
    after $t $p 1 "fails before it writes" 'exit 1'
    after $t $p 1 "fails after its work" '"$REAL" "$@"' 'exit 1'
    after $t $p 1 "is not there" 'exit 127'
    after $t $p 1 "is killed" 'kill -KILL $$'
    for sig in HUP:129 INT:130 QUIT:131 PIPE:141 TERM:143; do
        after $t $p ${sig#*:} "is stopped by ${sig%:*} before it writes" "kill -${sig%:*} \$(cat '$D/pid')" 'exec sleep 20'
        after $t $p ${sig#*:} "is stopped by ${sig%:*} after its work" '"$REAL" "$@"' "kill -${sig%:*} \$(cat '$D/pid')" 'exec sleep 20'
    done
done
after ld plain 1 "leaves the build ID out" 'shift; exec "$REAL" "$@"'
after ld plain 1 "makes half a program" '"$REAL" "$@"; for f; do [ "$last" = -o ] && truncate -s 100 "$f"; last=$f; done'
rm -rf "$D/fake"
# a path that has a space, a \ and a line end is one line
odd='a b\n
c'
mkdir "$D/odd"
cp "$D/plain.j10" "$D/odd/$odd.j10"
if "$JP10" build "$D/odd/$odd.j10" > "$D/said" 2>&1 && [ "$(sed -n 's/^file 1 [0-9]* [0-9a-f]* //p' "$D/odd/$odd.jplmap")" = 'a b\\n\nc.j10' ]; then
    pass "a file name with a space, a \\ and a line end in it is one line of the line map"
else
    fail "a file name with a space, a \\ and a line end in it is one line of the line map" "$(cat "$D/said")" "$(grep '^file' "$D/odd/$odd.jplmap")"
fi
TMPDIR=$D/none "$JP10" build "$D/plain.j10" > "$D/said" 2>&1
status=$?
if [ $status = 1 ] && [ ! -e "$D/plain" ] && [ "$(head -1 "$D/said")" = "jp10: error: cannot make a folder in $D/none" ]; then
    pass "a TMPDIR that is not there is said"
else
    fail "a TMPDIR that is not there" "status $status" "$(cat "$D/said")"
fi
# ---- long names --------------------------------------------------------------------
# (cut is a function of this script)
# A name may have any length.  The two functions differ in the last letter only, and
# each has every kind of label jp10 makes, so a label that is cut short is the other's too.
# text_of COUNT: that many letters
text_of() { printf "%$1s" '' | tr ' ' f; }
for count in 200 240 247 250 254 255 290 295 300 1000; do
    name=$(text_of $count)
    {
        printf 'program names\nuse print\n\ndata    %st : i64 = 5\n        %su : i64 = 6\n\nfunctions\n' $name $name
        for end in a b; do
            printf '    %s%s(rdi number: i64)\n        returns rax i64\n        changes rdi\n' $name $end
        done
        printf '    start()\n\ncode\n'
        for end in a:10 b:20; do
            printf 'function %s%s {\n    regs  rax sum : i64\n\n    mov %s, sum\n' $name ${end%:*} ${end#*:}
            printf '    loop {\n        if number = 0 { break }\n'
            printf '        if number = 7 && sum > 3 {\n            dec number\n            continue\n'
            printf '        } else if number = 5 || sum = 1000 {\n            add 100, sum\n'
            printf '        } else {\n            add number, sum\n        }\n        dec number\n    }\n    return sum\n}\n\n'
        done
        printf 'function start {\n    regs  rbx first : i64\n          rax value : i64\n\n'
        printf '    mov %sa(8), first\n    mov %sb(3), value\n    add value, first\n' $name $name
        printf '    add %st, first\n    add %su, first\n    call print(first, "\\n")\n    call exit(0)\n}\n' $name $name
    } > "$D/names.j10"
    "$JP10" run "$D/names.j10" > "$D/said" 2>&1
    status=$?
    # 10 + 8 + 6 + 100 + 4 + 3 + 2 + 1, then 20 + 3 + 2 + 1, then 5 and 6
    if [ $status = 0 ] && [ "$(cat "$D/said")" = 171 ]; then
        pass "names of $((count + 1)) letters stay whole"
    else
        fail "names of $((count + 1)) letters stay whole" "status $status, wanted 0 and 171" "$(head -4 "$D/said" | head -c 800)"
    fi
done
# a word in a message, too
printf 'program names\n\nconst\n    wide %send\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call exit(0)\n}\n' "$(text_of 400)" > "$D/names.j10"
"$JP10" check "$D/names.j10" > "$D/said" 2>&1
if grep -q "ff$(text_of 390)end" "$D/said"; then
    pass "a message has the whole of a long name"
else
    fail "a message has the whole of a long name" "$(head -c 500 "$D/said")"
fi
# jp10 header works in a folder in TMPDIR: its path is in each command it gives to gcc
mkdir "$D/header"
(cd "$D/header" && "$JP10" header ctypes ctype.h) > "$D/said.short" 2>&1
short=$?
for parts in 3 8 15; do
    deep=$D/tmp
    for part in $(seq $parts); do
        deep=$deep/$(text_of 240)
    done
    mkdir -p "$deep"
    (cd "$D/header" && rm -f ctypes.j10 && TMPDIR=$deep "$JP10" header ctypes ctype.h) > "$D/said" 2>&1
    status=$?
    if [ $short = 0 ] && [ $status = 0 ] && cmp -s "$D/said" "$D/said.short" && [ -z "$(ls "$deep")" ]; then
        pass "jp10 header works with a TMPDIR $parts long folders deep"
    else
        fail "jp10 header works with a TMPDIR $parts long folders deep" "status $status, with a short one $short" "$(head -4 "$D/said" | head -c 800)" "left: $(ls "$deep" | head -3)"
    fi
    rm -rf "$D/tmp/$(text_of 240)"
done
rm -rf "$D/header" "$D/said.short"

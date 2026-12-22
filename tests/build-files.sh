#!/bin/sh
# build-files.sh - jp10 build writes over no file it did not make, and
# deletes none (section 13, and the broken copies of section 12).
#
#   sh tests/build-files.sh JP10 DIR
#
# In DIR, a new folder: files written by hand beside each source, under
# every name a build could use, must be the same to the byte after a build
# that works and after each way it can fail; and its own temporary folder
# must be gone.  Prints "pass WHAT", or "FAIL WHAT" and the details.
case $1 in /*) JP10=$1 ;; *) JP10=$PWD/$1 ;; esac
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
    for end in s o jp10-check c out; do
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
write asm 'asm changes rax {' 'nonsense %rax' '}' 'call exit(3)'
uses='use cstd'
write withc 'call printf("%d\n", 1)' 'call exit(3)'

try "a FILE.s and a FILE.o written by hand survive jp10 build" plain 0 "$JP10" build "$D/plain.j10"
try "they survive a build with --check over the program of the one before" plain 0 "$JP10" build --check "$D/plain.j10"
try "they survive jp10 run" plain 3 "$JP10" run "$D/plain.j10"
try "they survive the build of a program that uses C" withc 0 "$JP10" build "$D/withc.j10"
try "they survive a build jp10 refuses" refused 1 "$JP10" build "$D/refused.j10"

# as cannot read it: jp10's own .s is kept, in a folder of its own
by_hand asm
"$JP10" build "$D/asm.j10" > "$D/said" 2>&1
status=$?
left=$(sed -n 's/^jp10: error: as could not assemble //p' "$D/said")
if [ $status = 1 ] && case $left in "$D"/tmp/jp10-build-*/asm.s) : ;; *) false ;; esac && grep -q nonsense "$left"; then
    rm -rf "$D"/tmp/jp10-build-*
    wrong=$(kept)
    [ -z "$wrong" ] && pass "when as fails, the .s it names is there, in TMPDIR, and those by hand survive" \
        || fail "a FILE.s written by hand survives a failure of as" "$wrong"
else
    fail "when as fails, jp10 says where the .s is" "status $status" "$(cat "$D/said")"
    rm -rf "$D"/tmp/jp10-build-*
fi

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
TMPDIR=$D/none "$JP10" build "$D/plain.j10" > "$D/said" 2>&1
status=$?
if [ $status = 1 ] && [ ! -e "$D/plain" ] && [ "$(head -1 "$D/said")" = "jp10: error: cannot make a folder in $D/none" ]; then
    pass "a TMPDIR that is not there is said"
else
    fail "a TMPDIR that is not there" "status $status" "$(cat "$D/said")"
fi

#!/bin/sh
# self/findtest.sh - which lib/ self/check finds, and what it says when none will do.
#
#   sh self/findtest.sh [TRANSLATOR]
#
# The paper is docs/papers/lib-beside.md.  Each of the three places gets a library that
# says which one it is, so what is seen is which was used, and not only that one was.  The
# third place, the path built in, is the lib/ of this project: another folder is put there,
# which only the commands of this test see.  self/itest.sh has the installed ones.

cd "$(dirname "$0")/.." || exit 2
root=$PWD
export LC_ALL=C
unset JP10_SYSCALLS JP10_TEST_BUILD
n=0
fail=0
is() {      # WHAT WANT GOT
    n=$((n + 1))
    [ "$2" != "$3" ] || return 0
    fail=$((fail + 1))
    printf 'FAIL %s\n    wanted: %s\n    got:    %s\n' "$1" "$2" "$3"
    [ -z "${DTEST_FIRST:-}" ] || exit 1
}
# said COMMAND...: what it says, and its status
said() { "$@" 2>&1; echo "[$?]"; }
keep="    Keep bin/ and share/ of one release together, or run make install in the source."
other() {   # FOLDER VERSION
    printf '%s\n' "jp10: error: this jp10 is $version, and its libraries are of $2" "    The libraries are in $1" "$keep" "[1]"
}
cannot() { printf '%s\n' "jp10: error: cannot open $1/syscalls.j10" "    Check the file name and that you can read it." "[1]"; }
# place FOLDER WORD: a lib/ there, which says WORD
place() {
    mkdir -p "$1" && cp "$t/lib/"*.j10 "$1/" || exit 2
    printf 'library here\n\ntext    public which = "%s"\n' "$2" > "$1/here.j10"
}
# release FOLDER: FOLDER/bin/jp10, with the first two places
release() {
    mkdir -p "$1/bin" && cp "$tr" "$1/bin/jp10" || exit 2
    place "$1/bin/lib" first
    place "$1/share/jp10/lib" second
}
# stamp FOLDER VERSION: its lib/ is of that one; without VERSION it does not say
stamp() {
    if [ $# -eq 2 ]; then
        sed "s/^# This lib\/ is of JP10 .*/# This lib\/ is of JP10 $2/" "$t/lib/syscalls.j10" > "$1/syscalls.j10"
    else
        grep -v '^# This lib/' "$t/lib/syscalls.j10" > "$1/syscalls.j10"
    fi
}

# ---- With this project's own lib/ in the third place
outside() {
    is "lib/ is of this version" "# This lib/ is of JP10 $version" "$(grep '^# This lib/' "$root/lib/syscalls.j10")"
    release "$t/a"
    a=$t/a/bin/jp10
    is "the first two: the first" "first
[0]" "$(said "$a" run h.j10)"
    for how in "$a" ../a/bin/jp10 "$t/link" "$t/link2"; do
        ln -sf "$a" "$t/link"
        ln -sf link "$t/link2"
        is "started as $how" "first
[0]" "$(said "$how" run h.j10)"
    done
    is "started through PATH" "first
[0]" "$(PATH=$t/a/bin:$PATH; said jp10 run h.j10)"

    # A file that is there and cannot be opened is not passed over, whoever runs this
    rm "$t/a/bin/lib/syscalls.j10"
    ln -s syscalls.j10 "$t/a/bin/lib/syscalls.j10"
    is "a link to itself" "$(cannot "$t/a/bin/lib")" "$(said "$a" run h.j10)"
    rm "$t/a/bin/lib/syscalls.j10"
    cp "$t/lib/syscalls.j10" "$t/a/bin/lib/"
    chmod 0 "$t/a/bin/lib/syscalls.j10"
    [ -r "$t/a/bin/lib/syscalls.j10" ] ||
        is "one that may not be read" "$(cannot "$t/a/bin/lib")" "$(said "$a" run h.j10)"
    rm "$t/a/bin/lib/syscalls.j10"
    is "a lib/ without syscalls.j10 does not count" "second
[0]" "$(said "$a" run h.j10)"

    # The version, to the letter
    for of in "$version.1" "${version%?}" "$version " 9.9; do
        stamp "$t/a/bin/lib" "$of"
        is "the first is of '$of'" "$(other "$t/a/bin/lib" "$of")" "$(said "$a" run h.j10)"
    done
    is "and JP10_SYSCALLS is set" "$(other "$t/a/bin/lib" 9.9)" "$(JP10_SYSCALLS=$t/lib/syscalls.j10 said "$a" run h.j10)"
    is "and users" "$(other "$t/a/bin/lib" 9.9)" "$(said "$a" users read .)"
    stamp "$t/a/bin/lib"
    is "the first does not say" "$(other "$t/a/bin/lib" "2.0.2 or older")" "$(said "$a" run h.j10)"
    # What stands below the comment at the head is no stamp
    echo "# This lib/ is of JP10 $version" >> "$t/a/bin/lib/syscalls.j10"
    is "a stamp that is not at the head" "$(other "$t/a/bin/lib" "2.0.2 or older")" "$(said "$a" run h.j10)"
    rm -r "$t/a/bin/lib"
    stamp "$t/a/share/jp10/lib" 9.9
    is "the second is of 9.9" "$(other "$t/a/share/jp10/lib" 9.9)" "$(said "$a" run h.j10)"

    # A program whose file is gone while it runs: Linux says "jp10 (deleted)"
    release "$t/gone"
    is "its file was removed" "first
[0]" "$(exec 9< "$t/gone/bin/jp10"; rm "$t/gone/bin/jp10"; said /proc/self/fd/9 run h.j10)"

    for odd in "a b" "a'b" 'a"b' 'a\b' 'a
b'; do
        release "$t/$odd"
        is "a folder named $odd" "first
[0]" "$(said "$t/$odd/bin/jp10" run h.j10)"
        rm -r "$t/$odd"
    done
}

# ---- With another folder in the third place, or none.  lib/ of this project is hidden.
inside() {
    release "$t/b"
    b=$t/b/bin/jp10
    place "$t/third" third
    mount --bind "$t/third" "$root/lib" || exit 9
    is "all three: the first" "first
[0]" "$(said "$b" run h.j10)"
    rm -r "$t/b/bin/lib"
    is "without the first" "second
[0]" "$(said "$b" run h.j10)"
    rm -r "$t/b/share"
    is "without the second" "third
[0]" "$(said "$b" run h.j10)"

    # A path too long for Linux to tell: only the third.  It is made of two halves.
    long=$(printf '%0200d' 0)
    deep=$long/$long/$long/$long/$long/$long/$long/$long/$long/$long/$long
    release "$t/half/$deep"
    mkdir -p "$t/whole/$deep"
    mv "$t/half" "$t/whole/$deep/"
    ln -s "whole/$deep/half" "$t/far"
    is "a path that is too long" "third
[0]" "$(said "$t/far/$deep/bin/jp10" run h.j10)"
    # And one that is long, and not too long
    is "a long path" "first
[0]" "$(release "$t/half/$deep"; said "$t/half/$deep/bin/jp10" run h.j10)"

    stamp "$root/lib" 9.9
    is "the third is of 9.9" "$(other "$root/lib" 9.9)" "$(said "$b" run h.j10)"
    stamp "$root/lib"
    is "the third does not say" "$(other "$root/lib" "2.0.2 or older")" "$(said "$b" run h.j10)"

    rm "$root/lib/syscalls.j10"
    rm -f h h.jplmap
    none="jp10: error: jp10 cannot find its libraries
    It looked for syscalls.j10 in:
        $t/b/bin/lib
        $t/b/share/jp10/lib
        $root/lib
    Keep bin/ and share/ of the release in one folder, or run make install in the source.
[1]"
    while read -r command; do
        # (the commands are words without spaces in them)
        is "no lib/: jp10 $command" "$none" "$(said "$b" $command)"
    done << END
build h.j10
build --check h.j10
run h.j10
time h.j10
asm h.j10
check h.j10
regs h.j10
regs h.j10 5
names h.j10
where h.j10 11 start
header mine stdio.h
header --again h.j10
learn t.c
users read .
users --check read .
public h.j10
notes h.j10
upgrade h.j10
asks h.j10
END
    is "no lib/: nothing is written" "$before" "$(ls -A)"
    is "no lib/: --version" "JP10 $version
[0]" "$(said "$b" --version)"
    is "no lib/: instructions" "$(cat "$t/words")" "$(said "$b" instructions)"
    is "no lib/: the usage" "$(cat "$t/usage")" "$(said "$b")"

    # No /proc: only the third is left
    mount -t tmpfs none /proc || exit 9
    place "$t/b/bin/lib" first
    is "no /proc, and no lib/ built in" "jp10: error: jp10 cannot find its libraries
    It looked for syscalls.j10 in:
        $root/lib
    Keep bin/ and share/ of the release in one folder, or run make install in the source.
[1]" "$(said "$b" check h.j10)"
}

if [ "${1:-}" = inside ]; then
    tr=$2 t=$3 version=$4
    cd "$t/work" || exit 2
    before=$(ls -A)
    inside
    echo "$n $fail" > "$t/counts"
    exit 0
fi
tr=${1:-self/check}
case $tr in /*) ;; *) tr=$root/$tr ;; esac
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
mkdir -p self/scratch
t=$(mktemp -d "$root/self/scratch/find.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
export TMPDIR="$t/tmp"
mkdir "$t/work" "$t/tmp" "$t/lib"
cp lib/*.j10 "$t/lib/"
version=$("$tr" --version)
version=${version#JP10 }
"$tr" instructions > "$t/words"; echo "[$?]" >> "$t/words"
"$tr" > "$t/usage" 2>&1; echo "[$?]" >> "$t/usage"
cat > "$t/work/h.j10" << 'END'
program h
use print
use here

functions
    start()

code
function start {
    call print(which, "\n")
    call exit(0)
}
END
cd "$t/work" || exit 2
(outside; echo "$n $fail" > "$t/counts") || exit 1
read -r n fail < "$t/counts"
rm "$t/counts"
rm -f h h.jplmap
if unshare -rm mount -t tmpfs none /proc 2> /dev/null; then
    unshare -rm sh "$root/self/findtest.sh" inside "$tr" "$t" "$version" || { echo "FAIL the part with a lib/ of its own ended early"; exit 1; }
    read -r more bad < "$t/counts" || exit 1
    n=$((n + more)) fail=$((fail + bad))
elif [ "${JP10_NO_SKIP:-}" = 1 ]; then
    fail=$((fail + 1))
    echo "FAIL the third place: this system gives no folder of its own to mount on"
else
    echo "skip the third place: this system gives no folder of its own to mount on"
fi
echo "find $n"
echo "fail $fail"
[ "$fail" -eq 0 ] && echo ok || { echo failed; exit 1; }

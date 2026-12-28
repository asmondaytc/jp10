#!/bin/sh
# self/ytest.sh - jp10 on a new computer: self/first.sh, with as, ld, sh and five small tools.
#
#   sh self/ytest.sh [TRANSLATOR [SCRIPT]]
#
# Test 14 of docs/papers/drop-c.md.  TRANSLATOR is one to try in place of self/check, and
# SCRIPT in place of self/first.sh.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch"
root=$PWD
tr=$PWD/${1:-self/check}
script=${2:-self/first.sh}
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s self/where.j10 || exit 2
    ./jp10 build self/check.j10 || exit 2
fi
unset JP10_TEST_BUILD

t=$(mktemp -d "$TMPDIR/y.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
n=0
failed=0
# is NAME WANT GOT
is() {
    n=$((n + 1))
    [ "$2" != "$3" ] || return 0
    printf 'FAIL %s\n    wanted: %s\n    got:    %s\n' "$1" "$2" "$3"
    failed=$((failed + 1))
    [ -z "${DTEST_FIRST:-}" ] || exit 1
}
# tree FOLDER: what a release has, but for check.s and where.j10
tree() {
    mkdir -p "$1/self"
    cp -r lib "$1/"
    cp self/*.j10 "$1/self/"
    rm -f "$1/self/where.j10"
    cp "$script" "$1/self/first.sh"
}
# there: everything in the folder, with what it holds
there() { find . -type f -exec cksum {} + | sort -k 3; }

# ---- On this computer
tree "$t/old"
cp self/where.j10 "$t/old/self/"
for who in jp10 tr; do
    with=$tr
    [ $who = tr ] || with=$root/jp10
    is "write, with $who" "0 " "$(sh "$t/old/self/first.sh" write "$with" 2>&1; echo "$? ")"
    mv "$t/old/self/check.s" "$t/$who.s"
done
is "both write the same .s" "" "$(cmp "$t/jp10.s" "$t/tr.s" 2>&1)"
is "it has the folder of lib/ in two lines" 2 "$(grep '^	\.asciz	' "$t/tr.s" | grep -cF "\"$root/lib/")"

# ---- On the new one
mkdir "$t/bin"
for tool in as ld sh sed cmp mv rm dirname; do
    ln -s "$(command -v $tool)" "$t/bin/$tool"
done
new="$t/a new, & | place"
tree "$new"
cp "$t/tr.s" "$new/self/check.s"
bare() { env -i PATH="$t/bin" "$@"; }
cd "$new" || exit 2
is "build" "0" "$(bare sh self/first.sh build > ../said 2>&1; echo $?)"
is "build, and what it says" "self/check is built, twice and the same" "$(tail -n 1 ../said)"
is "nothing is left over" "check check.jplmap check.s first.sh" "$(ls self | grep -v '\.j10$' | tr '\n' ' ' | sed 's/ $//')"
is "where.j10 is what make writes" "$(sed "s|$root|HERE|" "$root/self/where.j10")" "$(sed 's|"/.*/lib/|"HERE/lib/|' self/where.j10)"
is "where.j10 has this folder" 2 "$(grep -cF "\"$new/lib/" self/where.j10)"
mkdir ../mine
mv self/check self/check.jplmap ../mine/
"$root/jp10" build self/check.j10 > /dev/null 2>&1
# ./jp10 looks for lib/ in its own folder: only that differs, in the names of the files
objcopy -O binary -j .text self/check ../c.text
objcopy -O binary -j .text ../mine/check ../j.text
is "it is what ./jp10 builds here" "" "$(cmp ../c.text ../j.text 2>&1)"
mv ../mine/check ../mine/check.jplmap self/
printf 'program hi\nuse print\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call print("it runs\\n")\n    call exit(0)\n}\n' > hi.j10
is "it builds and runs a program" "it runs 0" "$(echo $(bare self/check run hi.j10 2>&1; echo $?))"
bare "$(command -v strace)" -f -o ../calls self/check build hi.j10 > /dev/null 2>&1
is "a build, traced" 0 $?
is "it reads lib/ here" yes "$(grep -qF "$new/lib/print.j10" ../calls && echo yes)"
is "and nothing of the old folder" "" "$(grep -F "\"$root/lib" ../calls | head -n 1)"

# ---- Refused, and nothing is touched
two="self/first.sh: self/check.s does not name the folder of lib/ in two lines"
# refused NAME MESSAGE
refused() {
    there > ../before
    is "$1: refused" "$2" "$(bare sh self/first.sh build 2>&1)"
    bare sh self/first.sh build > /dev/null 2>&1
    is "$1: the status" 1 $?
    is "$1: nothing is touched" "" "$(there | cmp - ../before 2>&1)"
}
cp self/check.s ../good.s
sed 's,/lib/syscalls\.j10"$,/lab/syscalls.j10",' ../good.s > self/check.s
refused "one line" "$two"
{ cat ../good.s; grep '^	\.asciz	"/.*/lib/"$' ../good.s; } > self/check.s
refused "three lines" "$two"
grep -v '^	\.asciz	"/.*/lib/' ../good.s > self/check.s
refused "no line" "$two"
rm self/check.s
refused "no check.s" "self/first.sh: self/check.s is not here: sh self/first.sh write makes it"
cp ../good.s self/check.s
for odd in 'a " in it' 'a \ in it'; do
    cd "$t" && mv "$new" "$t/$odd" && new=$t/$odd && cd "$new" || exit 2
    refused "a folder with $odd" 'self/first.sh: the name of this folder has a " or a \ in it: use another'
done
# ---- A first translator that works, and writes something else than its source says
cd "$t" && mv "$new" "$t/again" && cd "$t/again" || exit 2
sed 's/^\(	\.asciz	"\)xorl"$/\1subl"/' ../good.s > self/check.s
is "a first one that writes subl for xorl" "1 self/first.sh: what the first and the second build is not the same" "$(bare sh self/first.sh build > ../said 2>&1; echo "$? $(tail -n 1 ../said)")"
is "no command: its use, and status 2" "2 jp10 on a computer that has none" "$(bare sh self/first.sh > ../said 2>&1; echo "$? $(sed -n '1s/^.* - \(.*\): from.*/\1/p' ../said)")"

cd "$root" || exit 2
echo "new-cases $n"
echo "new-failed $failed"
[ $failed -eq 0 ]

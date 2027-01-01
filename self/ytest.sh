#!/bin/sh
# self/ytest.sh - jp10 on a new computer: self/first.sh, with as, ld, sh and eight small tools.
#
#   sh self/ytest.sh [TRANSLATOR [SCRIPT]]
#
# Test 14 of docs/papers/drop-c.md.  TRANSLATOR is one to try in place of self/check, and
# SCRIPT in place of self/first.sh.  JP10_PART="K 5" runs one part of the five: 0 writes
# check.s, 1 builds, 2 has builds that fail, 3 what is refused and builds that differ, and
# 4 builds with something set in the environment.
# DTEST_FIRST=1 stops at the first that fails, and sets two of the variables, not six.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch"
root=$PWD
tr=$PWD/${1:-self/check}
script=${2:-self/first.sh}
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
# (first.sh clears these itself, which is tried below with each one set)
unset JP10_TEST_BUILD JP10_SYSCALLS JP10_NO_GUARD LDEMULATION GNUTARGET LD_RUN_PATH
. self/skip.sh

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
unused="self/first.sh: set in the environment, and not used here:"
settings="JP10_TEST_BUILD=1 LDEMULATION=elf_i386"
[ -n "${DTEST_FIRST:-}" ] || settings="$settings JP10_SYSCALLS=/none JP10_NO_GUARD=1 GNUTARGET=elf32-i386 LD_RUN_PATH=/none"

# ---- On this computer.  Every part needs the check.s that it writes.
tree "$t/old"
cp self/where.j10 "$t/old/self/"
is "write, with self/check" "0 " "$(sh "$t/old/self/first.sh" write "$tr" 2>&1; echo "$? ")"
mv "$t/old/self/check.s" "$t/tr.s"

part_0() {
    is "write, with jp10" "0 " "$(sh "$t/old/self/first.sh" write "$root/jp10-seed" 2>&1; echo "$? ")"
    is "both write the same .s" "" "$(cmp "$t/old/self/check.s" "$t/tr.s" 2>&1)"
    is "it has the folder of lib/ in one line" 1 "$(grep '^	\.asciz	' "$t/tr.s" | grep -cF "\"$root/lib/")"
    # What is set in the environment does not get in.  This is all that jp10 reads there: a
    # new one has to be cleared by first.sh, or not to matter.
    is "what jp10 reads in the environment" "JP10_LEARN_DEBUG JP10_NO_GUARD JP10_SYSCALLS JP10_TEST_BUILD PWD TMPDIR" \
        "$(sed -n 's/^[^#]*env_text("\([A-Z_0-9]*\)").*/\1/p' self/*.j10 | sort -u | tr '\n' ' ' | sed 's/ $//')"
    # Only jp10 learn reads this one, so it does not matter, and first.sh leaves it.
    is "write with JP10_LEARN_DEBUG=1" "0 " "$(JP10_LEARN_DEBUG=1 sh "$t/old/self/first.sh" write "$tr" 2>&1; echo "$? ")"
    is "write with JP10_LEARN_DEBUG=1: the same .s" "" "$(cmp "$t/old/self/check.s" "$t/tr.s" 2>&1)"
    for set in $settings; do
        is "write with $set" "$unused ${set%%=*} 0" "$(echo $(env "$set" sh "$t/old/self/first.sh" write "$tr" 2>&1; echo $?))"
        is "write with $set: the same .s" "" "$(cmp "$t/old/self/check.s" "$t/tr.s" 2>&1)"
    done
    is "write with two set" "$unused JP10_TEST_BUILD, JP10_SYSCALLS 0" \
        "$(echo $(JP10_TEST_BUILD= JP10_SYSCALLS=/none sh "$t/old/self/first.sh" write "$tr" 2>&1; echo $?))"
    # A fresh clone has no where.j10: make writes it.  A check.s that is there stays.
    tree "$t/fresh"
    echo kept > "$t/fresh/self/check.s"
    is "write in a fresh clone" "self/first.sh: self/where.j10 is not here: run make first 1" \
        "$(echo $(sh "$t/fresh/self/first.sh" write "$tr" 2>&1; echo $?))"
    is "write in a fresh clone: check.s stays" "kept" "$(cat "$t/fresh/self/check.s")"
}

# ---- On the new one
mkdir "$t/bin"
for tool in as ld sh sed cmp cp mv rm mkdir chmod dirname; do
    ln -s "$(command -v $tool)" "$t/bin/$tool"
done
new="$t/a new, & | place"
bare() { env -i PATH="$t/bin" "$@"; }
new_folder() {
    tree "$new"
    cp "$t/tr.s" "$new/self/check.s"
    mkdir "$t/mine"
    cd "$new" || exit 2
}

part_1() {
    new_folder
    is "build" "0" "$(bare sh self/first.sh build > ../said 2>&1; echo $?)"
    is "build, and what it says" "self/check is built, twice and the same" "$(tail -n 1 ../said)"
    is "nothing is left over" "check check.jplmap check.s first.sh" "$(ls self | grep -v '\.j10$' | tr '\n' ' ' | sed 's/ $//')"
    is "where.j10 is what make writes" "$(sed "s|$root|HERE|" "$root/self/where.j10")" "$(sed 's|"/.*/lib/|"HERE/lib/|' self/where.j10)"
    is "where.j10 has this folder" 1 "$(grep -cF "\"$new/lib/" self/where.j10)"
    printf 'program hi\nuse print\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call print("it runs\\n")\n    call exit(0)\n}\n' > hi.j10
    is "it builds and runs a program" "it runs 0" "$(echo $(bare self/check run hi.j10 2>&1; echo $?))"
    if has strace "first.sh: what it builds reads lib/ here, and nothing of the old folder"; then
        bare "$(command -v strace)" -f -o ../calls self/check build hi.j10 > /dev/null 2>&1
        is "a build, traced" 0 $?
        is "it reads lib/ here" yes "$(grep -qF "$new/lib/print.j10" ../calls && echo yes)"
        is "and nothing of the old folder" "" "$(grep -F "\"$root/lib" ../calls | head -n 1)"
    fi
    mv self/check self/check.jplmap ../mine/
    is "built here, and not in a folder of its own" 0 "$(bare ../mine/check build self/check.j10 > ../said 2>&1; echo $?)"
    is "it is the same, with all it says of its source" "" "$(cmp self/check ../mine/check 2>&1; cmp self/check.jplmap ../mine/check.jplmap 2>&1)"
    # ./jp10-seed looks for lib/ in its own folder: only that differs, in the names of the files
    if has objcopy "first.sh: what it builds is what ./jp10-seed builds"; then
        "$root/jp10-seed" build self/check.j10 > /dev/null 2>&1
        objcopy -O binary -j .text self/check ../c.text
        objcopy -O binary -j .text ../mine/check ../j.text
        is "it is what ./jp10-seed builds here" "" "$(cmp ../c.text ../j.text 2>&1)"
    fi
}

# What is set in the environment does not get in here either.
part_4() {
    new_folder
    is "build, with nothing set" "0 " "$(bare sh self/first.sh build > ../said 2>&1; echo "$? $(grep '^self/first' ../said)")"
    mv self/check self/check.jplmap ../mine/
    for set in $settings; do
        is "build with $set" "$unused ${set%%=*} 0" "$(bare "$(command -v env)" "$set" sh self/first.sh build > ../said 2>&1; k=$?; echo "$(grep '^self/first' ../said) $k")"
        is "build with $set: the same self/check" "" "$(cmp self/check ../mine/check 2>&1; cmp self/check.jplmap ../mine/check.jplmap 2>&1)"
    done
}

# ---- A build that fails leaves what was there: the program, its map and where.j10
# fails NAME MESSAGE
fails() {
    there > ../before
    is "$1" "1 self/first.sh: $2" "$(env -i PATH="$t/odd" sh self/first.sh build > ../said 2>&1; echo "$? $(tail -n 1 ../said)")"
    is "$1: nothing is touched" "" "$(there | cmp - ../before 2>&1)"
}
# with TOOL SCRIPT: a folder of tools in which TOOL is SCRIPT
with() {
    rm -rf ../odd
    cp -R ../bin ../odd
    rm "../odd/$1"
    printf '#!/bin/sh\n%s\n' "$2" > "../odd/$1"
    chmod +x "../odd/$1"
}
part_2() {
    new_folder
    with as 'exit 1'
    fails "an as that fails, and no self/check" "the first translator cannot be made"
    cp "$tr" self/check
    echo "its map" > self/check.jplmap
    echo "# mine" > self/where.j10
    fails "an as that fails" "the first translator cannot be made"
    # the second time it is asked, and then the third
    for who in first second; do
        k=2
        [ $who = first ] || k=3
        rm -f ../count
        with as "echo >> '$t/count'; [ \$(sed -n '\$=' '$t/count') != $k ] || exit 1; exec '$(command -v as)' \"\$@\""
        fails "as fails the time $k" "the $who translator does not build self/check.j10"
    done
    with ld 'exit 1'
    fails "an ld that fails" "the first translator cannot be made"
    rm ../odd/as
    fails "no as" "there is no as"
}

# ---- Refused, and nothing is touched
one_line="self/first.sh: self/check.s does not name the folder of lib/ in one line"
# refused NAME MESSAGE
refused() {
    there > ../before
    is "$1: refused" "$2" "$(bare sh self/first.sh build 2>&1)"
    bare sh self/first.sh build > /dev/null 2>&1
    is "$1: the status" 1 $?
    is "$1: nothing is touched" "" "$(there | cmp - ../before 2>&1)"
}
part_3() {
    new_folder
    cp "$tr" self/check
    echo "its map" > self/check.jplmap
    cp self/check.s ../good.s
    sed 's,^\(	\.asciz	"/.*\)/lib/"$,\1/lab/",' ../good.s > self/check.s
    refused "another folder" "$one_line"
    { cat ../good.s; grep '^	\.asciz	"/.*/lib/"$' ../good.s; } > self/check.s
    refused "two lines" "$one_line"
    grep -v '^	\.asciz	"/.*/lib/' ../good.s > self/check.s
    refused "no line" "$one_line"
    rm self/check.s
    refused "no check.s" "self/first.sh: self/check.s is not here: sh self/first.sh write makes it"
    cp ../good.s self/check.s
    for odd in 'a " in it' 'a \ in it'; do
        cd "$t" && mv "$new" "$t/$odd" && new=$t/$odd && cd "$new" || exit 2
        refused "a folder with $odd" 'self/first.sh: the name of this folder has a " or a \ in it: use another'
    done
    is "no command: its use, and status 2" "2 jp10 on a computer that has none" "$(bare sh self/first.sh > ../said 2>&1; echo "$? $(sed -n '1s/^.* - \(.*\): from.*/\1/p' ../said)")"

    # A first translator that works, and writes something else than its source says
    cd "$t" && mv "$new" "$t/again" && cd "$t/again" || exit 2
    sed 's/^\(	\.asciz	"\)xorl"$/\1subl"/' ../good.s > self/check.s
    differ="1 self/first.sh: what the first and the second build is not the same: see self/check.1 and self/check.2;"
    there > ../before
    is "a first one that writes subl for xorl" "$differ self/check is the one that was here before" "$(bare sh self/first.sh build > ../said 2>&1; echo "$? $(tail -n 1 ../said)")"
    is "the self/check that was there is there" "" "$(there | grep -v 'self/check\.[12]' | cmp - ../before 2>&1)"
    is "the two that differ, each with its map" "check.1 check.1.jplmap check.2 check.2.jplmap differ" "$(echo $(ls self | grep '^check\.[12]') $(cmp -s self/check.1 self/check.2 || echo differ))"
    is "both can be tried" "JP10 JP10" "$(echo $(bare self/check.1 --version | cut -c1-4) $(bare self/check.2 --version | cut -c1-4))"
    rm -f self/check self/check.jplmap self/check.[12]*
    is "and with none there before" "$differ there is no self/check" "$(bare sh self/first.sh build > ../said 2>&1; echo "$? $(tail -n 1 ../said)")"
    is "a doubtful one does not get the name" "" "$(ls self | grep -x 'check\|check\.jplmap')"
    cp ../good.s self/check.s
    is "a good build after it" "0 check check.jplmap check.s first.sh" "$(bare sh self/first.sh build > ../said 2>&1; echo $? $(ls self | grep -v '\.j10$'))"
}

part=${JP10_PART:-all}
for k in 0 1 2 3 4; do
    case $part in all | "$k "*) ;; *) continue ;; esac
    cd "$root" || exit 2
    rm -rf "$t/mine" "$t/again" "$t/a new, & | place"
    new="$t/a new, & | place"
    part_$k
done

cd "$root" || exit 2
echo "new-cases $n"
echo "skipped $skipped"
echo "new-failed $failed"
[ $failed -eq 0 ]

#!/bin/sh
# self/btest.sh - the translator builds itself, and what it built builds itself.
#
#   sh self/btest.sh [TRANSLATOR]
#
# ./jp10-seed builds self/check.j10, that program builds it again, and so does the
# second one.  The three programs have to be the same to the byte, and their line
# maps and what they say, the count of its notes, too.  self/atest.sh compares what the first two builds write; only here does
# a copy that self/check built do any work.  All in a folder of its own, as other
# parts read self/check.  TRANSLATOR is one to try in place of the first program.
#
# And no C: the program needs no library and leaves no name open, none of its files
# declares a function of C, and jp10 asks has nothing it cannot see.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="${TMPDIR:-self/scratch}"
[ -f self/where.j10 ] || make -s jp10-seed self/where.j10 || exit 2
. self/skip.sh
d=$(mktemp -d) || exit 2
trap 'rm -rf "$d"' EXIT
cp self/*.j10 "$d/" || exit 2

fail=0
# build N TRANSLATOR: the program and the map it makes, as $d/N and $d/N.map
build() {
    rm -f "$d/check" "$d/check.jplmap"
    if ! "$2" build "$d/check.j10" > "$d/said" 2>&1 || grep -qvE '^[0-9]+ notes?$' "$d/said"; then
        echo "FAIL build $1 of self/check.j10"
        head -n 5 "$d/said"
        exit 1
    fi
    mv "$d/said" "$d/$1.said" || exit 1
    mv "$d/check" "$d/$1" && mv "$d/check.jplmap" "$d/$1.map" || exit 1
}
build 1 ./jp10-seed
build 2 "${1:-$d/1}"
build 3 "$d/2"
for n in 2 3; do
    for what in "" .map .said; do
        cmp "$d/1$what" "$d/$n$what" && continue
        echo "FAIL self/check.j10: build $n is not the same as ./jp10-seed's"
        fail=$((fail + 1))
    done
done
# none NAME TEXT: there is nothing to say
none() {
    [ -n "$2" ] || return 0
    printf 'FAIL no C in self/check: %s\n%s\n' "$1" "$2"
    fail=$((fail + 1))
}
if has readelf "self/check: it needs no library"; then
    none "readelf shows a library" "$(readelf -dW "$d/1" 2>&1 | grep -v '^$' | grep -vx 'There is no dynamic section in this file\.')"
    none "readelf shows a program that starts it" "$(readelf -lW "$d/1" 2>&1 | grep -w INTERP)"
fi
if has nm "self/check: it leaves no name open"; then
    none "nm shows an open name" "$(nm -u "$d/1" 2>&1)"
fi
sed -n 's/^file [0-9]* [0-9]* [0-9a-f]* //p' "$d/1.map" > "$d/files"
[ "$(wc -l < "$d/files")" -ge 15 ] || none "the map names its files" "$(cat "$d/files") "
none "a file declares a function of C" "$(cd "$d" && while read -r f; do grep -HnE '^ *(public )?c [A-Za-z_0-9]+\(' "$f"; done < files)"
"$d/1" asks "$d/check.j10" > "$d/asks" 2>&1
[ $? = 0 ] && grep -q '^write 1: ' "$d/asks" || none "jp10 asks" "$(tail -n 5 "$d/asks") "
none "jp10 asks cannot see all" "$(grep 'not seen' "$d/asks")"
echo "self-builds 3"
echo "skipped $skipped"
echo "self-fail $fail"
[ $fail = 0 ]

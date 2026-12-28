#!/bin/sh
# liblist.sh - jp10's message for a library that does not exist names those there are
#
#   sh tests/liblist.sh JP10 FOLDER    prints how many, or what is missing or too much
#
# A library in lib/ is a file whose "library" line has the file's own name: so not
# syscalls.j10, nor arena_check.j10, heap_check.j10 and print_c.j10, which stand in for
# another.  FOLDER is made, for the program that asks for one there is not.
[ -n "$1" ] && [ -n "$2" ] || { echo "usage: sh tests/liblist.sh JP10 FOLDER" >&2; exit 2; }
export SHELL=/bin/sh LC_ALL=C
cd "$(dirname "$0")/.." || exit 2
mkdir -p "$2" || exit 2
printf 'program asks_none\nuse no_such_library\nfunctions\n    start()\ncode\nfunction start {\n    call exit(0)\n}\n' > "$2/asks_none.j10"
"$1" check "$2/asks_none.j10" > "$2/said" 2>&1
sed -n 's/^ *The libraries are: \([^.]*\)[.].*/\1/p' "$2/said" | tr -d ' ' | tr ',' '\n' | sort > "$2/named"
for f in lib/*.j10; do
    name=$(basename "$f" .j10)
    grep -qx "library $name" "$f" && echo "$name"
done | sort > "$2/there"
[ -s "$2/named" ] && [ -s "$2/there" ] || { echo "no list: $(head -2 "$2/said")"; exit 1; }
missing=$(comm -13 "$2/named" "$2/there" | tr '\n' ' ')
extra=$(comm -23 "$2/named" "$2/there" | tr '\n' ' ')
[ -z "$missing$extra" ] || { echo "not named: ${missing:-none}; named and not in lib/: ${extra:-none}"; exit 1; }
echo "$(wc -l < "$2/there") libraries"

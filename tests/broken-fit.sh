#!/bin/sh
# broken-fit.sh - can every broken copy still be made?
#
#   sh tests/broken-fit.sh ROOT WORK
#
# A broken copy (tests/.../NAME.mut) is made by finding a few lines in a file
# and putting others in their place.  When the file changes there, it cannot be
# made any more, and the section that needs it says so only when it runs.  This
# makes each of them, in ROOT, and builds none: it takes a second or two.
# WORK is a folder for the copies.  It says which cannot be made and why, or how
# many there are, and ends with 1 or 0.
#
# "file NAME" in one is from ROOT when it has a folder in it (lib/heap.j10),
# from src/ for those in tests/mutants, and otherwise the one file of that name
# in apps/, games/, examples/, lib/ or tests/.
[ -n "$1" ] && [ -n "$2" ] || { echo "usage: sh tests/broken-fit.sh ROOT WORK" >&2; exit 2; }
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
export LC_ALL=C
R=$1
W=$2
rm -rf "$W"
mkdir -p "$W" || exit 2
places=
for d in apps games examples lib tests; do [ ! -d "$R/$d" ] || places="$places $R/$d"; done
find $places -path "$R/tests/out" -prune -o -type f \( -name '*.j10' -o -name '*.mut' \) -print > "$W/files"
grep '\.mut$' "$W/files" | sort > "$W/all"
n=0
wrong=0
say() { echo "${mut#"$R"/}: $*"; wrong=$((wrong + 1)); }
while IFS= read -r mut; do
    n=$((n + 1))
    file=$(sed -n '/^old$/q; s/^file //p' "$mut")
    case $file in
        '') say "it names no file"; continue ;;
        */*) from=$R/$file ;;
        *) case $mut in
               "$R"/tests/mutants/*) from=$R/src/$file ;;
               *) from=$(grep "/$file\$" "$W/files") ;;
           esac ;;
    esac
    if [ "$(printf '%s\n' "$from" | wc -l)" != 1 ] || [ ! -f "$from" ]; then
        say "there is not one file $file: $(echo $from)"
        continue
    fi
    rm -rf "$W/copy"
    mkdir -p "$W/copy/$(dirname "$file")"
    cp "$from" "$W/copy/$file"
    if ! "$R/tests/tools/mutate" "$mut" "$W/copy" 2> "$W/err"; then
        say "$(sed 's/^mutate: //; s/^the old text of .* is /its old text is /; s/: update the mutation$//' "$W/err")"
    elif cmp -s "$from" "$W/copy/$file"; then
        say "it changes nothing"
    fi
done < "$W/all"
[ $wrong != 0 ] || echo "$n"
[ $wrong = 0 ]

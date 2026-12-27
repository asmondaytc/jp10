#!/bin/sh
# jp10 header refuses a header it can take nothing from: for section 22 of
# tests/run_tests.sh.
#
#   sh tests/emptycheck.sh JP10 FOLDER
#
# JP10 is the jp10 to test, with its whole path, and FOLDER a scratch folder.
# Nothing is printed and the status is 0 when all is right; else what is wrong.
[ -n "$1" ] && [ -n "$2" ] || { echo "usage: sh tests/emptycheck.sh JP10 FOLDER" >&2; exit 2; }
export SHELL=/bin/sh LC_ALL=C
jp10=$1 out=$2
rm -rf "$out"
mkdir -p "$out" && cd "$out" || exit 1

wrong() { echo "$*"; exit 1; }
# WHAT CPATH NAME HINT [LIST]: refused with this message, and nothing is written
refused() {
    said=$(CPATH=$2 "$jp10" header made "$3" 2>&1 > made.j10)
    [ "$? $said" = "1 jp10: error: jp10 header found nothing to write in $3
    $4${5:+
    What it has, and why each is left out:
$5}" ] || wrong "$1: $said"
    [ ! -s made.j10 ] || wrong "$1: something was written"
}
none="It declares no function, constant or struct that JP10 can use.  Give the header that does."
whole="gcc found it through a folder without its whole name.  Give that folder with a name that starts with /, in CPATH or in pkg-config's -I."

echo '/* nothing */' > empty.h
echo '#define TWICE(x) ((x) * 2)' > macro.h
echo '#include <math.h>' > other.h
for name in empty other; do refused "$name.h" "$PWD" $name.h "$none"; done

refused macro.h "$PWD" macro.h "$none" "       TWICE: a macro that looks like a function"
# ... and a list longer than any message is whole
seq 500 | sed 's/.*/#define TIMES_&(x) ((x) * &)/' > macros.h
refused macros.h "$PWD" macros.h "$none" "$(seq 500 | sed 's/.*/       TIMES_&: a macro that looks like a function/')"

# Each of the three alone is enough to write a library.
echo 'int one(int a);' > function.h
echo '#define ONE 1' > constant.h
echo 'struct One { int a; };' > struct.h
echo '#define TEXT "one"' > text.h
for name in function constant struct text; do
    CPATH=$PWD "$jp10" header made $name.h > made.j10 2> err || wrong "$name.h is refused: $(cat err)"
    grep -q '^library made$' made.j10 && grep -qi ' public .*\(one\|text\)' made.j10 || wrong "$name.h is not in its library"
    "$jp10" check made.j10 > err 2>&1 || wrong "the library of $name.h: $(cat err)"
done

# The same header, found through . and through the folder's name
refused "function.h in ." . function.h "$whole"

# --again keeps the old file, and leaves nothing beside it.
CPATH=$PWD "$jp10" header made function.h > made.j10 || wrong "header: $?"
cp made.j10 before.j10
CPATH=. "$jp10" header --again made.j10 > said 2>&1
[ $? = 1 ] && grep -q 'found nothing to write in function.h' said || wrong "--again: $(cat said)"
cmp -s made.j10 before.j10 || wrong "--again changed the file"
[ -z "$(find . -name '.jp10-*')" ] || wrong "--again leaves its new file"
exit 0

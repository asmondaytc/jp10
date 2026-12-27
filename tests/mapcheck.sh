#!/bin/sh
# mapcheck.sh - the line map of a program against tools that know nothing of
# it (section 35, and the gate of self/).
#
#   sh tests/mapcheck.sh TRANSLATOR DIR [FILE.j10 ...]
#
# Each program is built in DIR, a new folder, by TRANSLATOR (jp10, or another
# that takes the same commands), plain, with --check, in the test build, and
# with both.  Then for its NAME.jplmap:
#
#   lines      objdump's decoded .debug_line has the same line at every address
#   functions  nm -S has the same ranges; in the source each begins at its line
#   loops      the labels, from the .s assembled again with --keep-locals
#   the ID     readelf -n
#   files      wc and tests/tools/hashagree, of the file at that path
#   the rest   the order, no two ranges on one address, each function's lines
#              cover it, what "build" says, how many entries "end" says
#
# and the program is byte for byte the one without the table and its labels.
# Without a FILE it takes those named below.  Prints "pass WHAT", or "FAIL
# WHAT" and the details, for each program; the status is 1 if one failed.  One
# that uses SDL or GTK is "skip WHAT -- NEEDS" where that is not installed.
[ -n "$1" ] && [ -n "$2" ] || { echo "usage: sh tests/mapcheck.sh TRANSLATOR DIR [FILE.j10 ...]" >&2; exit 2; }
export SHELL=/bin/sh LC_ALL=C    # a test never runs the shell of whoever started it
case $1 in /*) JP10=$1 ;; *) JP10=$PWD/$1 ;; esac
D=$2
shift 2
ROOT=$(cd "$(dirname "$0")/.." && pwd)
[ $# -gt 0 ] || set -- tests/map/loops.j10 tests/map/sections.j10 tests/map/away.j10 tests/map/moves.j10 \
    tests/map/cold.j10 tests/sum.j10 tests/calls.j10 \
    tests/asm_block.j10 tests/csort.j10 tests/cexit.j10 tests/tac.j10 tests/stats.j10 tests/heapdrive.j10 \
    tests/checks/div_overflow8.j10 tests/trap/trap.j10 tests/elseif/elseif.j10 tests/calltest/calltest.j10 tests/libs7/texts/texts.j10 apps/jpterm/jpterm.j10
rm -rf "$D"
mkdir -p "$D/bin" || exit 2
D=$(cd "$D" && pwd)
AS=$(command -v as)
# an as that keeps the .s it is given
cat > "$D/bin/as" <<EOF
#!/bin/sh
for f; do case \$f in *.s) cp "\$f" "\$KEEP" ;; esac; done
exec '$AS' "\$@"
EOF
chmod +x "$D/bin/as"

# one SOURCE KIND NUMBER: says what is wrong with its map
one() {
    name=$(basename "$1" .j10)
    dir="$D/$3-$name-$2"
    mkdir "$dir"
    cp "$(dirname "$1")"/*.j10 "$dir/"
    cd "$dir" || return
    check='' test=0
    case $2 in *check*) check=--check ;; esac
    case $2 in *test*) test=1 ;; esac
    KEEP="$dir/kept.s" JP10_TEST_BUILD=$test PATH="$D/bin:$PATH" "$JP10" build $check "$name.j10" > said 2>&1 \
        || { echo "it does not build: $(head -3 said)"; return; }
    map=$name.jplmap
    [ -f "$map" ] || { echo "there is no map"; return; }

    # what the other tools say, one kind to a file
    readelf -n "$name" 2> /dev/null | sed -n 's/^ *Build ID: //p' > id
    nm -S "$name" > nm.program
    "$AS" --64 --keep-locals -o locals.o kept.s 2> as.said || { echo "as refuses the .s"; return; }
    nm locals.o > nm.locals
    objdump -w --dwarf=decodedline "$name" > lines.raw

    # the files of the map: size and checksum; and the lines that begin and end
    # things, for awk
    grep '^file ' "$map" | while read -r _ n size sum path; do
        # (a \ in a path is written twice)
        path=$(printf '%s' "$path" | sed 's/\\\\/\\/g')
        [ -f "$path" ] || { echo "file $n is not there: $path"; continue; }
        [ "$size" = "$(($(wc -c < "$path")))" ] || echo "file $n has another size than $size"
        [ "$sum" = "$("$ROOT/tests/tools/hashagree" "$path" --file)" ] || echo "file $n has another checksum than $sum"
        case $n:$path in 1:"$name.j10") ;; 1:*) echo "file 1 is $path" ;; esac
        awk -v n="$n" '{ print n "\t" NR "\t" $0 }' "$path" >> sources
    done
    # each library the program names, and only those
    want=$(grep -c '^use ' "$name.j10")
    have=$(grep -c '^file ' "$map")
    [ "$have" = $((want + 1)) ] || echo "$have files, for a program that uses $want libraries"

    uses_c=0
    grep -q ' T main$' nm.program && uses_c=1
    case $2 in checktest) build="check test" ;; *) build=$2 ;; esac
    awk -v id="$(cat id)" -v build="$build" -v uses_c=$uses_c -f "$ROOT/tests/mapcheck.awk" \
        what=nm nm.program what=locals nm.locals what=own kept.s what=source sources what=lines lines.raw what=map "$map"

    # the program without them; one that uses C is gcc's to link
    if [ $uses_c = 0 ]; then
        mv "$name" with
        sed '/^\.Ljp10_map[0-9]*:$/d; /^\t\.section\t\.jplmap,/,/^\t\.section/{ /\.jplmap/d; /^\t\.long/d; }' kept.s > without.s
        grep -q 'jp10_map\|jplmap' without.s && echo "the .s without the table still has some of it"
        "$AS" --64 -o without.o without.s 2>> as.said && ld --build-id=sha1 -e start -o "$name" without.o
        cmp "$name" with 2>&1
    fi
}

# needs SOURCE: what is not installed that the program is linked with
needs() {
    for lib in "sdl2 sdl2 SDL2 libsdl2-dev SDL2-devel" "gtk3 gtk+-3.0 GTK_3 libgtk-3-dev gtk3-devel"; do
        (
            set -- "$1" $lib
            grep -q "^use $2\$" "$1" || exit 0
            pkg-config --exists "$3" 2> /dev/null \
                || echo "pkg-config, and $(echo "$4" | tr _ ' ')'s development package (Debian and Ubuntu: apt install pkg-config $5; Fedora: dnf install pkgconf $6)"
        )
    done
}

n=0
for f; do
    if [ -n "$(needs "$f")" ]; then
        n=$((n + 4))
        continue
    fi
    for kind in plain check test checktest; do
        n=$((n + 1))
        (one "$f" $kind $n) > "$D/$n.out" 2>&1 &
        [ $((n % 8)) != 0 ] || wait
    done
done
wait
n=0
status=0
for f; do
    need=$(needs "$f")
    if [ -n "$need" ]; then
        n=$((n + 4))
        echo "skip the line map of $f, in four builds -- $need"
        continue
    fi
    wrong=
    for kind in plain check test checktest; do
        n=$((n + 1))
        [ ! -s "$D/$n.out" ] || wrong="$wrong$(sed "s/^/      $kind: /" "$D/$n.out" | head -6)
"
    done
    if [ -z "$wrong" ]; then
        echo "pass the line map of $f, in four builds"
    else
        echo "FAIL the line map of $f, in four builds"
        printf '%s' "$wrong"
        status=1
    fi
done
exit $status

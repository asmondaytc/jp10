#!/bin/sh
# self/itest.sh - make install puts self/check in the folder too, and there
# it finds that folder's lib/ and writes what the installed jp10 writes.  Then an
# installation that was moved, one over another version, and the program copied alone.
# (Which lib/ jp10 finds, and what it says without one, is self/findtest.sh.)
#
#   sh self/itest.sh

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
d=$(mktemp -d "$PWD/self/scratch/itest-XXXXXX") || exit 2
trap 'rm -rf "$d"' EXIT
fail=0
cases=0
bad() {
    echo "FAIL $1"
    fail=$((fail + 1))
}

mkdir "$d/bin" "$d/work" "$d/tmp"
if ! make install DIR="$d/inst" > "$d/made" 2>&1; then
    bad "make install"
    cat "$d/made"
fi
cat > "$d/bin/as" << 'END'
#!/bin/sh
for a in "$@"; do
    case $a in
        *.s) cp "$a" "$AS_SAVE" ;;
    esac
done
exec /usr/bin/as "$@"
END
chmod +x "$d/bin/as"
cp tests/wc.j10 tests/cprint.j10 "$d/work/"
cd "$d/work" || exit 2
for f in wc cprint; do
    for t in jp10-seed jp10; do
        AS_SAVE="$d/${t##*/}.s" PATH="$d/bin:$PATH" TMPDIR="$d/tmp" "$d/inst/$t" build "$f.j10" \
            || bad "$t build $f.j10, installed"
        "$d/inst/$t" asm "$f.j10" > "$d/${t##*/}.asm" 2>&1
    done
    cases=$((cases + 2))
    cmp "$d/jp10-seed.s" "$d/jp10.s" || bad "the .s of $f.j10, installed"
    cmp "$d/jp10-seed.asm" "$d/jp10.asm" || bad "the listing of $f.j10, installed"
    grep -q "^	\.file	[0-9]* \"$d/inst/lib/" "$d/jp10.s" \
        || bad "$f.j10 is not built with the libraries installed"
done
# Without DIR: programs in /usr/local/bin, the rest in /usr/local/share/jp10.  In a
# /usr/local that only these commands see.
cd "$d/../../.." || exit 2
cat > "$d/work/hello.j10" << 'END'
program hello
use print

functions
    start()

code
function start {
    call print("found\n")
    call exit(0)
}
END
cat > "$d/plain" << 'END'
mount -t tmpfs none /usr/local || exit 9
make install > "$1/made" 2>&1 || { cat "$1/made"; exit 1; }
export TMPDIR="$1/tmp"
cd "$1/work" && ls /usr/local/bin && ls /usr/local/share/jp10 || exit 1
for t in jp10 jp10-seed; do /usr/local/bin/$t run hello.j10; done
# The program alone has only the path built in, and takes only its own version there
mkdir "$1/alone" && cp /usr/local/bin/jp10 "$1/alone/" || exit 1
"$1/alone/jp10" run hello.j10
sed -i 's/^\(# This lib\/ is of JP10\) .*/\1 9.9/' /usr/local/share/jp10/lib/syscalls.j10
"$1/alone/jp10" run hello.j10
echo "status $?"
# make install over another version writes all of lib/ again, and its version with it
make -C "$2" install > "$1/made" 2>&1 || { cat "$1/made"; exit 1; }
/usr/local/bin/jp10 run hello.j10
# An old lib/ beside the program would win over the new one
mkdir /usr/local/bin/lib && echo old > /usr/local/bin/lib/syscalls.j10
echo old > /usr/local/bin/jp10
make -C "$2" install > "$1/made" 2>&1 && echo "an old lib/ in the way is not refused"
grep '^make install: ' "$1/made"
head -c 4 /usr/local/bin/jp10 | tr -dc 'A-Za-z\n'      # (ELF is a new program)
END
cases=$((cases + 1))
if unshare -rm mount -t tmpfs none /usr/local 2> /dev/null; then
    unshare -rm sh "$d/plain" "$d" "$PWD" > "$d/said" 2>&1
    version=$("$d/inst/jp10" --version)
    printf '%s\n' jp10 jp10-seed editor lib self found found found \
        "jp10: error: this jp10 is ${version#JP10 }, and its libraries are of 9.9" \
        "    The libraries are in /usr/local/share/jp10/lib" \
        "    Keep bin/ and share/ of one release together, or run make install in the source." "status 1" found \
        "make install: jp10 would take the old libraries in /usr/local/bin/lib, so nothing is installed" old > "$d/want"
    cmp -s "$d/want" "$d/said" || { bad "make install, without DIR"; diff "$d/want" "$d/said" | head -n 20; }
elif [ "${JP10_NO_SKIP:-}" = 1 ]; then
    bad "make install, without DIR: this system gives no folder of its own to mount on"
else
    echo "skip make install, without DIR: this system gives no folder of its own to mount on"
fi

# The folder of make install DIR=FOLDER can be moved.  Its jp10-seed has only the path
# built into it.
mv "$d/inst" "$d/moved here"
cases=$((cases + 2))
[ "$("$d/moved here/jp10" run "$d/work/hello.j10" 2>&1)" = found ] || bad "jp10 in an installed folder that was moved"
"$d/moved here/jp10-seed" check "$d/work/hello.j10" 2>&1 | grep -q "cannot open $d/inst/lib/syscalls.j10" \
    || bad "jp10-seed in an installed folder that was moved"

# A folder that make and the shell read as two is refused, and nothing is made
for to in "$d/a b" '~/jp10' "$d/it's"; do
    cases=$((cases + 1))
    make install DIR="$to" > "$d/made" 2>&1
    status=$?
    [ "$status" -ne 0 ] || bad "make install DIR=$to is not refused"
    [ ! -e "$d/a" ] && [ ! -e "$d/a b" ] && [ ! -e "$d/its" ] && [ ! -e "$to" ] && [ ! -e '~' ] || bad "make install DIR=$to left something"
    case $to in *"'"*) continue ;; esac     # (the shell itself refuses the quote)
    grep -q '^make install: jp10-seed would not find its libraries, so nothing is installed$' "$d/made" \
        || { bad "make install DIR=$to does not say why"; cat "$d/made"; }
done
echo "install-cases $cases"
echo "install-fail $fail"
[ "$fail" -eq 0 ]

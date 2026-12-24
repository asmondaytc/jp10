#!/bin/sh
# self/itest.sh - make install puts self/check in the folder too, and there
# it finds that folder's lib/ and writes what the installed jp10 writes.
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
    for t in jp10 self/check; do
        AS_SAVE="$d/${t##*/}.s" PATH="$d/bin:$PATH" TMPDIR="$d/tmp" "$d/inst/$t" build "$f.j10" \
            || bad "$t build $f.j10, installed"
        "$d/inst/$t" asm "$f.j10" > "$d/${t##*/}.asm" 2>&1
    done
    cases=$((cases + 2))
    cmp "$d/jp10.s" "$d/check.s" || bad "the .s of $f.j10, installed"
    cmp "$d/jp10.asm" "$d/check.asm" || bad "the listing of $f.j10, installed"
    grep -q "^	\.file	[0-9]* \"$d/inst/lib/" "$d/check.s" \
        || bad "$f.j10 is not built with the libraries installed"
done
echo "install-cases $cases"
echo "install-fail $fail"
[ "$fail" -eq 0 ]

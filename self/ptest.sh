#!/bin/sh
# self/ptest.sh - the JP10 parser against the C parser.
#
#   sh self/ptest.sh
#
# Every .j10 file under lib/, self/ and tests/, except tests/out.  Every
# failing program in tests/errors whose source is a declarations file
# (*.syscalls), and lib/syscalls.j10 again with --syscalls.  The dump, the
# error text and the exit code must match, or the run fails and names the
# file.  At the end, the time each parser takes to do that same work.

cd "$(dirname "$0")/.." || exit 2

# What a run writes goes in self/scratch, unless TMPDIR names another folder.
mkdir -p self/scratch
export TMPDIR="${TMPDIR:-self/scratch}"

echo "building the C parser"
gcc -std=c99 -Wall -Wextra -pedantic -O2 -I self/cparse -o self/cparse/parse \
    self/cparse/dump.c self/cparse/parse.c self/cparse/read.c self/cparse/common.c || exit 2

echo "building the JP10 parser"
./jp10 build self/parse.j10 || exit 2

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

find lib self tests -path tests/out -prune -o -path self/scratch -prune -o -name '*.j10' -print \
    | sort > "$tmp/files"
find tests/errors -name '*.syscalls' -print | sort > "$tmp/sys"

: > "$tmp/work"
while IFS= read -r path; do
    printf '%s\n' "$path" >> "$tmp/work"
done < "$tmp/files"
while IFS= read -r path; do
    printf '%s\n' "--syscalls $path" >> "$tmp/work"
done < "$tmp/sys"
printf '%s\n' "--syscalls lib/syscalls.j10" >> "$tmp/work"

fail=0
n=0

one() {
    line=$1
    set -- $line
    if [ "$1" = "--syscalls" ]; then
        label="--syscalls $2"
        ./self/cparse/parse --syscalls "$2" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
        ./self/parse --syscalls "$2" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    else
        label=$1
        ./self/cparse/parse "$1" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
        ./self/parse "$1" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    fi
    if [ "$cs" != "$js" ] || ! cmp -s "$tmp/c.out" "$tmp/j.out" || ! cmp -s "$tmp/c.err" "$tmp/j.err"; then
        echo "differ: $label"
        echo "    C status $cs, JP10 status $js"
        fail=1
    fi
}

while IFS= read -r line; do
    one "$line"
    n=$((n + 1))
done < "$tmp/work"

# Starting values for structs, which the C parser does not have yet: the dump of
# the example in the paper, as it was read by hand.
JP10_STRUCTVALS=1 ./self/parse self/vals/paper.j10 > "$tmp/j.out" 2>&1
if ! cmp -s "$tmp/j.out" self/vals/paper.dump; then
    echo "differ: self/vals/paper.j10, with JP10_STRUCTVALS=1"
    fail=1
fi

# trap, the same way.
if [ "$(JP10_TRAP=1 ./self/parse self/trap/formlib.j10 | sed -n 's/^ *\(stmt .* trap\)$/\1/p' | tr '\n' ' ')" != "stmt 13 trap stmt 17 trap stmt 20 trap " ]; then
    echo "differ: self/trap/formlib.j10, with JP10_TRAP=1"
    fail=1
fi

# A call in a test: its lines are those of call f(...) in the C parser, one step
# further in, and the rest is as with a name in its place.
cat > "$tmp/by.j10" << 'END'
program p
functions
    start()
code
function start {
    if f(n, cells[k].x, "text", -4 * 2) as *P != 0 { }
    if a < 5 && (0.5 >= g() || print("a", width(n, 4)) = b as u8) { inc a }
}
END
sed 's/f(n, .* 2) as \*P/HERE as *P/; s/g()/HERE/; s/print(.*4))/HERE/' "$tmp/by.j10" > "$tmp/hand.j10"
{ sed -n 1,5p "$tmp/by.j10"
  printf '    call f(n, cells[k].x, "text", -4 * 2)\n\n}\n'; } > "$tmp/calls1.j10"
{ sed -n 1,5p "$tmp/by.j10"
  printf '\n    call g()\n}\n'; } > "$tmp/calls2.j10"
{ sed -n 1,5p "$tmp/by.j10"
  printf '\n    call print("a", width(n, 4))\n}\n'; } > "$tmp/calls3.j10"
for k in 1 2 3; do
    ./self/cparse/parse "$tmp/calls$k.j10" | sed -n '/ call /,/^ *close/p' | sed '$d; s/^ *stmt \([0-9]*\) call /call \1 /; s/^    //' > "$tmp/call$k"
done
./self/cparse/parse "$tmp/hand.j10" | awk -v tmp="$tmp" '
    / name HERE$/ {
        match($0, /^ */); pad = substr($0, 1, RLENGTH); f = tmp "/call" (++k); first = 1
        # as comes before the arguments
        held = ""; while ((getline line < f) > 0) { if (first) print pad line; else held = held pad line "\n"; first = 0 }
        if (k == 1) { getline; print; getline; print; getline; print }
        printf "%s", held; next }
    { print }' > "$tmp/c.out"
JP10_CALLTEST=1 ./self/parse "$tmp/by.j10" > "$tmp/j.out" 2>&1
if ! cmp -s "$tmp/j.out" "$tmp/c.out" || [ "$(grep -c '^ *call ' "$tmp/j.out")" != 3 ]; then
    echo "differ: a call in a test, with JP10_CALLTEST=1"
    diff "$tmp/c.out" "$tmp/j.out" | head -n 20
    fail=1
fi
# ask: the tree of the same with call, but for the word, and drop where _ stands.
cat > "$tmp/by.j10" << 'END'
program p
functions
    start()
code
function start {
    mov ask close(4), _
    ask write(1, "a", n * 2)
    mov ask read(0, buf, 4) as u32, p.n
    return ask close(3)
}
END
sed 's/mov ask close(4), _/call close(4)/; s/^    ask /    call /; s/ask //' "$tmp/by.j10" > "$tmp/hand.j10"
./self/cparse/parse "$tmp/hand.j10" | awk '
    /^ *stmt 7 / { print "      dest\n        drop" }
    /^ *stmt [0-9]* call / { sub(/ call /, " ask ") }
    { print }' > "$tmp/c.out"
JP10_ASK=1 ./self/parse "$tmp/by.j10" > "$tmp/j.out" 2>&1
if ! cmp -s "$tmp/j.out" "$tmp/c.out"; then
    echo "differ: ask, with JP10_ASK=1"
    diff "$tmp/c.out" "$tmp/j.out" | head -n 20
    fail=1
fi
# asks: the tree of the file without it, and a line for each name.
cat > "$tmp/by.j10" << 'END'
program p
functions
    start()
    f()
        asks read, write
        changes rcx
        asks close
code
function f {
    asm changes rcx asks dup, exit {
        nop
    }
}
END
sed 's/^ *asks .*//; s/ asks dup, exit//' "$tmp/by.j10" > "$tmp/hand.j10"
./self/cparse/parse "$tmp/hand.j10" > "$tmp/c.out"
JP10_ASK=1 ./self/parse "$tmp/by.j10" > "$tmp/j.out" 2>&1
if ! grep -v '^ *asks ' "$tmp/j.out" | cmp -s - "$tmp/c.out" ||
   [ "$(sed -n 's/^ *asks //p' "$tmp/j.out" | paste -sd, -)" != "read 5,write 5,close 7,dup 10,exit 10" ]; then
    echo "differ: asks, with JP10_ASK=1"
    cat "$tmp/j.out"
    fail=1
fi
# else if, which the C parser reads as else { if } on the same lines.
for seed in 1 2 3 4 5 6 7 8; do
    awk -v seed=$seed -v by="$tmp/by.j10" -v hand="$tmp/hand.j10" -f self/elseif/chains.awk > /dev/null
    JP10_ELSEIF=1 ./self/parse "$tmp/by.j10" > "$tmp/j.out" 2>&1
    ./self/cparse/parse "$tmp/hand.j10" > "$tmp/c.out" 2>&1
    if ! cmp -s "$tmp/j.out" "$tmp/c.out" || ! grep -q ' if$' "$tmp/j.out"; then
        echo "differ: self/elseif/chains.awk with seed $seed, with JP10_ELSEIF=1"
        fail=1
    fi
done

# The time to parse every file, with the printing thrown away.
seconds() {
    prog=$1
    start=$(date +%s%N)
    while IFS= read -r line; do
        set -- $line
        if [ "$1" = "--syscalls" ]; then
            "$prog" --syscalls "$2" > /dev/null 2>&1 || true
        else
            "$prog" "$1" > /dev/null 2>&1 || true
        fi
    done < "$tmp/work"
    end=$(date +%s%N)
    awk -v s="$start" -v e="$end" 'BEGIN { printf "%.3f\n", (e - s) / 1000000000 }'
}

csec=$(seconds ./self/cparse/parse)
jsec=$(seconds ./self/parse)

echo "files $n"
echo "C parser    $csec seconds"
echo "JP10 parser $jsec seconds"

if [ "$fail" -ne 0 ]; then
    echo "failed"
    exit 1
fi
echo "ok"

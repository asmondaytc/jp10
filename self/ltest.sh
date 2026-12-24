#!/bin/sh
# self/ltest.sh - the line map of self/check, with its switch on (JP10_LINEMAP=1).
#
#   sh self/ltest.sh [TRANSLATOR]
#
# What is left, what is said and the status when a map cannot be made or a
# build stops, and self/mapcheck.sh on a few programs.  self/atest.sh looks at the
# map of every program.  DTEST_FIRST=1 stops at the first failure.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch"
tr=$PWD/${1:-self/check}
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s self/where.j10 || exit 2
    ./jp10 build self/check.j10 || exit 2
fi
export JP10_LINEMAP=1
unset JP10_TEST_BUILD

t=$(mktemp -d "$TMPDIR/l.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
n=0
failed=0
# is NAME WANT GOT
is() {
    n=$((n + 1))
    [ "$2" != "$3" ] || return 0
    failed=$((failed + 1))
    printf 'FAIL %s\n    wanted: %s\n    got:    %s\n' "$1" "$2" "$3"
    [ -z "${DTEST_FIRST:-}" ] || exit 1
}
# try DIR [COMMAND]: a build there, with DIR/bin first in PATH.
try() {
    said=$(cd "$t/$1" && PATH="$t/$1/bin:$PATH" "$tr" "${2:-build}" sum.j10 2>&1)
    status=$?
}
there() { (cd "$t/$1" && ls -d sum* 2> /dev/null | tr '\n' ' '); }
new() { mkdir -p "$t/$1/bin"; cp tests/sum.j10 "$t/$1/"; }
tool() { cat > "$t/$1/bin/$2"; chmod +x "$t/$1/bin/$2"; }

new plain
try plain
is "a build" "0 sum sum.j10 sum.jplmap " "$status $(there plain)"
rm "$t/plain/sum" "$t/plain/sum.jplmap"
try plain run
is "a run" "sum sum.j10 sum.jplmap " "$(there plain)"
echo '# more' >> "$t/plain/sum.j10"
try plain
is "an old map is replaced" "0 $(wc -c < "$t/plain/sum.j10")" \
    "$status $(awk '$1 == "file" { print $3; exit }' "$t/plain/sum.jplmap")"

new off
echo mine > "$t/off/sum.jplmap"
JP10_LINEMAP=0 try off
is "the switch is off" "0 sum sum.j10 sum.jplmap mine" "$status $(there off)$(cat "$t/off/sum.jplmap")"

# What jp10 did not make stays, and nothing is built.
other="jp10: error: cannot make the line map sum.jplmap: there is a file of that name, and jp10 did not make it
    The map goes beside sum.j10, named after it.  Rename that file, or delete it if you do not need it."
for what in 'by hand' 'jplmap' ''; do
    new hand
    printf '%s' "$what" > "$t/hand/sum.jplmap"
    try hand
    is "a map by hand, '$what'" "1 sum.j10 sum.jplmap $other" "$status $(there hand)$said"
    is "it is as it was, '$what'" "$what" "$(cat "$t/hand/sum.jplmap")"
done
new link
echo 'jplmap 1' > "$t/link/other"
ln -s other "$t/link/sum.jplmap"
try link
is "a link" "1 sum.j10 sum.jplmap $other" "$status $(there link)$said"
new folder
mkdir "$t/folder/sum.jplmap"
try folder
is "a folder" "1 sum.j10 sum.jplmap jp10: error: cannot make the line map sum.jplmap: there is a folder of that name
    The map goes beside sum.j10, named after it.  Rename the folder, or the .j10 file." "$status $(there folder)$said"

# as fails: the program and the map before it stay, and go together.
new as
try as
before=$(cat "$t/as/sum" "$t/as/sum.jplmap" | cksum)
echo 'exit 1' | sed '1i #!/bin/sh' | tool as as
try as
is "as fails" "1 sum sum.j10 sum.jplmap $before" "$status $(there as)$(cat "$t/as/sum" "$t/as/sum.jplmap" | cksum)"

# ld fails: the program before is ld's to keep, and the old map is gone.
new ld
try ld
tool ld ld <<'END'
#!/bin/sh
rm -f sum
exit 1
END
try ld
is "ld fails" "1 sum.j10 " "$status $(there ld)"

# The map cannot go where it belongs: the program goes too.
new late
tool late ld <<'END'
#!/bin/sh
/usr/bin/ld "$@" && mkdir sum.jplmap
END
try late
is "a map that cannot be written" "1 sum.j10 sum.jplmap jp10: error: cannot write sum.jplmap
    Check that the disk is not full, and that you can write to that folder." "$status $(there late)$said"

# A linker that leaves the ID out.
new noid
tool noid ld <<'END'
#!/bin/sh
for a in "$@"; do
    shift
    case $a in --build-id=*) ;; *) set -- "$@" "$a" ;; esac
done
exec /usr/bin/ld "$@"
END
try noid
is "no build ID" "1 sum.j10 jp10: error: cannot write sum.jplmap
    The program has no build ID: the linker did not write one." "$status $(there noid)$said"

# An assembler that drops a line of the table, and one that drops it all.
for drop in '$d' '/^\t\.section\t\.jplmap/,$d'; do
    new table
    printf '#!/bin/sh\nfor a in "$@"; do case $a in *.s) sed -i '"'%s'"' "$a" ;; esac; done\nexec /usr/bin/as "$@"\n' "$drop" | tool table as
    try table
    case $said in *"The table of addresses is not whole."*) got=part ;; *"as left out the table"*) got=all ;; *) got=$said ;; esac
    is "a table without $drop" "1 sum.j10 $([ "$drop" = '$d' ] && echo part || echo all)" "$status $(there table)$got"
done

# A signal while ld writes: nothing is left, not the name it is written under.
new stop
try stop
tool stop ld <<'END'
#!/bin/sh
touch sum
echo half > sum.jplmap
# The translator is one of these.
p=$PPID
for i in 1 2; do
    echo half > "sum.jplmap.$p"
    p=$(ps -o ppid= -p "$p" | tr -d ' ')
done
# The one that is left over is not the translator's.
echo "$PPID $p" > pids
echo ready > ready
exec sleep 30
END
(cd "$t/stop" && PATH="$t/stop/bin:$PATH" exec "$tr" build sum.j10) > "$t/stop/said" 2>&1 &
pid=$!
i=0
while [ ! -f "$t/stop/ready" ] && [ "$i" -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
kill -TERM "$pid"
wait "$pid"
status=$?
for f in "$t/stop"/sum.jplmap.*; do [ "$f" = "$t/stop/sum.jplmap.$pid" ] || rm -f "$f"; done
is "a signal" "143 sum.j10 " "$status $(there stop)"

# The right map: names with a space and a \, a library beside it, C, asm.
odd=$t/a\ b
mkdir "$odd"
cp tests/sum.j10 "$odd/s u\\m.j10"
printf 'library near\n\nfunctions\n    public twice(rdi n: i64)\n        returns rax r: i64\n\ncode\nfunction twice {\n    mov n, r\n    add n, r\n}\n' > "$odd/near.j10"
printf 'program far\nuse near\nuse print\n\nfunctions\n    start()\n\ncode\nfunction start {\n    regs rbx n : i64\n\n    mov 0, n\n    loop rounds {\n        mov twice(n), n\n        inc n\n        cmp 40, n\n    } jl\n    call print(n, "\\n")\n    call exit(0)\n}\n' > "$odd/far.j10"
cp tests/csort.j10 self/asm/rawmove.j10 "$odd/"
# Two lines that come to nothing: their labels go out of the .s again.
cat > "$odd/gone.j10" <<'END'
program gone
use print

functions
    bare(rdi n: i64)
        returns rax r: i64
    same(xmm0 x: f64)
        returns xmm0 r: f64
    start()

code
function bare {
    mov n, r
    return
}

function same {
    mov x, r
    return
}

function start {
    regs rbx n : i64
          xmm0 d : f64

    mov bare(3), n
    mov 1.5, d
    mov same(d), d
    call print(n, "\n")
    call exit(0)
}
END
for f in 's u\m' far csort rawmove gone; do
    for flag in '' --check; do
        got=$(sh self/mapcheck.sh "$tr" $flag "$odd/$f.j10" 2>&1)
        is "the map of $f, $flag" "" "$got"
    done
done
is "a \\ in a path" 's u\\m.j10' "$(sed -n 's/^file 1 [0-9]* [0-9a-f]* //p' "$odd/s u\\m.jplmap")"
is "a library beside the program" near.j10 "$(sed -n 's/^file [0-9]* [0-9]* [0-9a-f]* \(near.*\)/\1/p' "$odd/far.jplmap")"
is "the loop's own name" "start_loop1 rounds" "$(sed -n 's/^loop .* \(start_loop1.*\)/\1/p' "$odd/far.jplmap")"

echo "checks $n"
echo "fail $failed"
[ "$failed" -eq 0 ]

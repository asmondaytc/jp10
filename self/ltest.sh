#!/bin/sh
# self/ltest.sh - the line map of self/check.
#
#   sh self/ltest.sh [TRANSLATOR]
#
# What is left, what is said and the status when a map cannot be made or a
# build stops, and tests/mapcheck.sh on a few programs.  self/atest.sh compares the
# map of every program with that of ./jp10.  DTEST_FIRST=1 stops at the first failure.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch"
tr=$PWD/${1:-self/check}
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s self/where.j10 || exit 2
    ./jp10 build self/check.j10 || exit 2
fi
unset JP10_TEST_BUILD

t=$(mktemp -d "$TMPDIR/l.XXXXXX") || exit 2
# A build that stops halfway leaves its folder: in here, so that it goes too.
export TMPDIR="$t"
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
ln -s nowhere "$t/link/sum.jplmap"
try link
is "a link to nothing" "1 sum.j10 sum.jplmap $other" "$status $(there link)$said"
# One to a map is replaced, and the map it was to stays.
echo 'jplmap 1' > "$t/link/other"
ln -sf other "$t/link/sum.jplmap"
try link
is "a link to a map" "0 sum sum.j10 sum.jplmap no jplmap 1" \
    "$status $(there link)$([ -L "$t/link/sum.jplmap" ] && echo yes || echo no) $(cat "$t/link/other")"
# A pipe is not opened: with nobody at its other end that would wait for ever, which
# bothwait sees (status 99).
[ -x tests/tools/bothwait ] || make -s tests/tools/bothwait || exit 2
bothwait=$PWD/tests/tools/bothwait
new pipe
mkfifo "$t/pipe/sum.jplmap"
said=$(cd "$t/pipe" && "$bothwait" "$tr" build sum.j10 2>&1)
status=$?
is "a pipe" "1 sum.j10 sum.jplmap $other" "$status $(there pipe)$said"
# And one that holds the first words of a map is not taken for a map.
exec 9<> "$t/pipe/sum.jplmap"
echo 'jplmap 1' >&9
try pipe
is "a pipe with a map in it" "1 sum.j10 sum.jplmap $other" "$status $(there pipe)$said"
is "it is still a pipe" yes "$([ -p "$t/pipe/sum.jplmap" ] && echo yes || echo no)"
exec 9>&-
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
    Check that you can write to that folder, and that the disk is not full." "$status $(there late)$said"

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
is "no build ID" "1 sum.j10 jp10: error: cannot make the line map: sum has no build ID
    The program needs as and ld from binutils; if they are, this is a bug in jp10." "$status $(there noid)$said"

# An assembler that drops a line of the table, and one that drops it all.
for drop in '/Ljp10_map1-/d' '/^\t\.section\t\.jplmap/,/^\t\.section/d'; do
    new table
    printf '#!/bin/sh\nfor a in "$@"; do case $a in *.s) sed -i '"'%s'"' "$a" ;; esac; done\nexec /usr/bin/as "$@"\n' "$drop" | tool table as
    try table
    said=$(printf '%s\n' "$said" | sed -n '1s/map: .* has/map: has/p')
    is "a table without $drop" "1 sum.j10 jp10: error: cannot make the line map: has not the table of its lines" "$status $(there table)$said"
done

# A program that is cut short, in its table of sections and in a section.
for cut in 'truncate -s -8 sum' 'printf "\377\377\377\177" | dd of=sum bs=1 seek=$(($(od -An -tu8 -j40 -N8 sum) + 64 + 32)) conv=notrunc 2> /dev/null'; do
    new cut
    printf '#!/bin/sh\n/usr/bin/ld "$@"\n%s\n' "$cut" | tool cut ld
    try cut
    is "cut short by $cut" "1 sum.j10 jp10: error: cannot make the line map: sum is cut short
    The program needs as and ld from binutils; if they are, this is a bug in jp10." "$status $(there cut)$said"
done

# A signal while ld writes: nothing is left.
new stop
try stop
tool stop ld <<'END'
#!/bin/sh
touch sum
echo half > sum.jplmap
echo ready > ready
exec sleep 30
END
(cd "$t/stop" && PATH="$t/stop/bin:$PATH" exec "$tr" build sum.j10) > "$t/stop/said" 2>&1 &
pid=$!
i=0
while [ ! -f "$t/stop/ready" ] && [ "$i" -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
kill -TERM "$pid"
wait "$pid"
is "a signal" "143 sum.j10 " "$? $(there stop)"
# The map can be read by who can read the program's source.
new mode
mask=$(umask)
umask 027
try mode
umask "$mask"
is "its mode" "640 750 " "$(cd "$t/mode" && stat -c %a sum.jplmap sum | tr '\n' ' ')"

# The right map: names with a space and a \, a library beside it, C, asm.
odd=$t/a\ b
mkdir "$odd"
cp tests/sum.j10 "$odd/s u\\m.j10"
printf 'library near\n\nfunctions\n    public twice(rdi n: i64)\n        returns rax r: i64\n\ncode\nfunction twice {\n    mov n, r\n    add n, r\n}\n' > "$odd/near.j10"
printf 'program far\nuse near\nuse print\n\nfunctions\n    start()\n\ncode\nfunction start {\n    regs rbx n : i64\n\n    mov 0, n\n    loop rounds {\n        mov twice(n), n\n        inc n\n        cmp 40, n\n    } jl\n    call print(n, "\\n")\n    call exit(0)\n}\n' > "$odd/far.j10"
cp tests/csort.j10 self/asm/rawmove.j10 self/asm/rawaway.j10 "$odd/"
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
[ -x tests/tools/hashagree ] || make -s tests/tools/hashagree || exit 2
for f in far csort rawmove rawaway gone; do
    got=$(sh tests/mapcheck.sh "$tr" "$t/mc" "$odd/$f.j10" 2>&1)
    is "the map of $f" "pass the line map of $odd/$f.j10, in four builds" "$got"
done
# A name tests/mapcheck.sh cannot read in what objdump says; and the paths of the map.
for f in 's u\m' far; do
    ./jp10 build "$odd/$f.j10"
    mv "$odd/$f.jplmap" "$t/c.map"
    mv "$odd/$f" "$t/c.prog"
    "$tr" build "$odd/$f.j10"
    is "$f, and ./jp10's" "" "$(cmp "$t/c.prog" "$odd/$f" 2>&1; cmp "$t/c.map" "$odd/$f.jplmap" 2>&1)"
done
# A text between a block that leaves .text and the one that comes back: JP10
# writes .text after it.  Then .previous is .rodata, up to the next text.
new text
cat > "$t/text/sum.j10" <<'END'
program sum
use print

functions
    start()

code
function start {
    asm {
        .section .text.cold, "ax"
        nop
    }
    call print("one\n")
    asm {
        .previous
        nop
    }
    call print("two\n")
    call exit(0)
}
END
try text
is "a text between two blocks" "0" "$status"
grep ' 1 [0-9]*$' "$t/text/sum.jplmap" > "$t/text/lines" 2> /dev/null
is "its lines" "19 " "$(awk '{ printf "%s ", $5 }' "$t/text/lines")"
# What a block leaves open for a later one: the lines src/map.c has too.
cp self/asm/rawopen.j10 "$odd/"
"$tr" build "$odd/rawopen.j10"
is "the lines where a block leaves something open" "25 27 41 42 45 47 54 55 59 70 72 74 78 80 84 92 93 96 98 99 100 101 102 103 104 105 106 108 109 114 115 116 117 118 119 120 121 122 123 124 " \
    "$(awk '$1 == "line" && $4 == 1 { printf "%s ", $5 }' "$odd/rawopen.jplmap")"
# lines NAME WANT: the lines of its own that $t/NAME/sum.j10 has in the map.
lines() {
    try "$1"
    is "its status, $1" 0 "$status"
    is "its lines, $1" "$2" "$(awk '$1 == "line" && $4 == 1 { printf "%s ", $5 }' "$t/$1/sum.jplmap" 2> /dev/null)"
}
# A string that goes on in the next line.
new string
cat > "$t/string/sum.j10" <<'END'
program sum
use print

functions
    start()

code
function start {
    asm {
        jmp on
        .ascii "one
        two"
        on: nop
        nop
    }
    call exit(0)
}
END
lines string "10 16 "
# .if 0 in another section, and a text that as skips there: no .text comes of it.
new skipped
cat > "$t/skipped/sum.j10" <<'END'
program sum
use print

functions
    start()

code
function start {
    regs rbx n : i64

    asm {
        jmp on
        .section .text.cold, "ax"
        on: nop
        .if 0
    }
    call print("never\n")
    asm {
        .endif
        nop
    }
    mov 1, n
    asm {
        jmp back
        .text
        back: nop
    }
    call exit(0)
}
END
lines skipped "12 28 "
# At the first function .previous is what the data is in.
new first
cat > "$t/first/sum.j10" <<'END'
program sum

data    one : i64 = 1

functions
    start()

code
function start {
    regs rbx n : i64

    asm {
        .previous
        .quad 2
    }
    mov 1, n
    asm {
        .text
        nop
    }
    call exit(0)
}
END
lines first "13 21 "
is "a \\ in a path" 's u\\m.j10' "$(sed -n 's/^file 1 [0-9]* [0-9a-f]* //p' "$odd/s u\\m.jplmap")"
is "a library beside the program" near.j10 "$(sed -n 's/^file [0-9]* [0-9]* [0-9a-f]* \(near.*\)/\1/p' "$odd/far.jplmap")"
is "the loop's own name" "start_loop1 rounds" "$(sed -n 's/^loop .* \(start_loop1.*\)/\1/p' "$odd/far.jplmap")"

# Wherever a build stops, a program is never without its map, and a map is never
# another program's.  Each starts with the program and the map of an older source.
# When as stops it both are as they were; from ld or gcc on, both are gone.
calm="env --default-signal=HUP,INT,QUIT,PIPE,TERM"      # a job in the background ignores some
for p in sum csort; do
    new "old$p"
    { cat "tests/$p.j10"; echo '# older'; } > "$t/old$p/sum.j10"
    try "old$p"
    is "the older $p" "0 sum sum.j10 sum.jplmap " "$status $(there "old$p")"
done
# after TOOL PROGRAM STATUS WHAT LINE...: the tool that these lines make
after() {
    of=$1 old=$t/old$2 want=$3 what="$1 $4"
    shift 4
    rm -rf "$t/after"
    mkdir -p "$t/after/bin"
    cp "$old/sum" "$old/sum.jplmap" "$t/after/"
    cp "tests/${old##*/old}.j10" "$t/after/sum.j10"
    { echo '#!/bin/sh'; echo "PATH='$PATH'"; echo "REAL='$(command -v "$of")'"; printf '%s\n' "$@"; } | tool after "$of"
    (cd "$t/after" && PATH="$t/after/bin:$PATH" exec $calm sh -c 'ulimit -c 0; echo $$ > pid; exec "$1" build sum.j10' sh "$tr") > "$t/said" 2>&1
    status=$?
    left="sum.j10 "
    [ "$of" != as ] || left="sum sum.j10 sum.jplmap the older"
    got=$(there after)
    [ ! -e "$t/after/sum" ] || ! cmp -s "$t/after/sum" "$old/sum" || ! cmp -s "$t/after/sum.jplmap" "$old/sum.jplmap" || got="${got}the older"
    is "$what" "$want $left" "$status $got"
}
for pair in "as sum" "ld sum" "gcc csort"; do
    a=${pair% *} p=${pair#* }
    after "$a" "$p" 1 "fails before it writes" 'exit 1'
    after "$a" "$p" 1 "fails after its work" '"$REAL" "$@"' 'exit 1'
    after "$a" "$p" 1 "is not there" 'exit 127'
    after "$a" "$p" 1 "is killed" 'kill -KILL $$'
    for sig in HUP:129 INT:130 QUIT:131 PIPE:141 TERM:143; do
        after "$a" "$p" "${sig#*:}" "is stopped by ${sig%:*} before it writes" "kill -${sig%:*} \$(cat pid)" 'exec sleep 20'
        after "$a" "$p" "${sig#*:}" "is stopped by ${sig%:*} after its work" '"$REAL" "$@"' "kill -${sig%:*} \$(cat pid)" 'exec sleep 20'
    done
done
after ld sum 1 "leaves the build ID out" 'for a; do shift; case $a in --build-id=*) ;; *) set -- "$@" "$a" ;; esac; done' 'exec "$REAL" "$@"'
after ld sum 1 "makes half a program" '"$REAL" "$@"' 'truncate -s 100 sum'

# Both are gone before ld starts, and not before as does.
after as sum 1 "sees both" 'ls sum* > seen' 'exit 1'
is "what as sees" "sum sum.j10 sum.jplmap " "$(tr '\n' ' ' < "$t/after/seen")"
after ld sum 1 "sees neither" 'ls sum* > seen' 'exit 1'
is "what ld sees" "sum.j10 " "$(tr '\n' ' ' < "$t/after/seen")"
# One of them cannot be removed: a folder took its place.
for what in sum sum.jplmap; do
    rm -rf "$t/after"
    new after
    cp "$t/oldsum/sum" "$t/oldsum/sum.jplmap" "$t/after/"
    printf '#!/bin/sh\n/usr/bin/as "$@" && rm %s && mkdir %s\n' "$what" "$what" | tool after as
    try after
    left="sum sum.j10 sum.jplmap"
    [ $what = sum ] || left="sum.j10 sum.jplmap"
    is "$what cannot be removed" "1 $left jp10: error: cannot write sum.jplmap
    Check that you can write to that folder." "$status $(there after)$said"
done

echo "checks $n"
echo "fail $failed"
[ "$failed" -eq 0 ]

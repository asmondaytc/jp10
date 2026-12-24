#!/bin/sh
# self/mapcheck.sh - is a line map right?  It asks tools that know nothing of it.
#
#   sh self/mapcheck.sh TRANSLATOR [--check] FILE.j10
#
# TRANSLATOR builds the program with its map, beside FILE.  Then:
#   lines       objdump --dwarf=decodedline, of the program
#   functions   nm -S of the .o, and nm of the program for the addresses
#   loops       the labels that as --keep-locals leaves in a .o
#   the ID      readelf -n
#   checksums   tests/tools/hashagree, and wc for the size
# and the order, the gaps, the count, and that the first and last line of a
# function and a loop look like one in the source.  The program without a map
# has to have the same code at the same addresses.
# JP10_TEST_BUILD and JP10_SYSCALLS are the caller's.  Nothing is printed for a map that is right.

tr=$1
shift
flag=
[ "$1" != --check ] || { flag=--check; shift; }
src=$1
base=${src%.j10}
dir=$(dirname "$src")
map=$base.jplmap

t=$(mktemp -d "${TMPDIR:-self/scratch}/map.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
bad=0
fail() {
    echo "FAIL map of $src: $1"
    [ ! -s "$t/d" ] || head -n 12 "$t/d"
    bad=1
}

mkdir "$t/bin"
cat > "$t/bin/as" <<'END'
#!/bin/sh
for a in "$@"; do
    case $a in
        *.s) cp "$a" "$MAP_SAVE" ;;
    esac
done
exec /usr/bin/as "$@"
END
chmod +x "$t/bin/as"

rm -f "$map"
MAP_SAVE=$t/plain.s PATH=$t/bin:$PATH JP10_LINEMAP=0 "$tr" build $flag "$src" > "$t/said" 2>&1 || {
    cat "$t/said"
    fail "it does not build without a map"
    exit 1
}
[ ! -e "$map" ] || fail "there is a map with the switch off"
nm "$base" | grep -v ' _end$\| _edata$\| __bss_start$' > "$t/plain.nm"
objcopy -O binary -j .text "$base" "$t/plain.text"
MAP_SAVE=$t/map.s PATH=$t/bin:$PATH JP10_LINEMAP=1 "$tr" build $flag "$src" > "$t/said" 2>&1 || {
    cat "$t/said"
    fail "it does not build with a map"
    exit 1
}
[ -f "$map" ] || { fail "there is no map"; exit 1; }
# To try the checker: a sed script that damages the map first.
[ -z "${MAP_DAMAGE:-}" ] || sed -i "$MAP_DAMAGE" "$map"

# The same program?
objcopy -O binary -j .text "$base" "$t/map.text"
nm "$base" | grep -v ' _end$\| _edata$\| __bss_start$' > "$t/map.nm"
cmp -s "$t/plain.text" "$t/map.text" || fail "the code is not the same as without a map"
diff "$t/plain.nm" "$t/map.nm" > "$t/d" || fail "an address moved"
: > "$t/d"
grep -v '^\.Ljp10_map[0-9]*:$' "$t/map.s" | sed '/^\t\.section\t\.jplmap,/,/^\t\.section/{ /\.jplmap/d; /^\t\.long/d; }' | diff "$t/plain.s" - > "$t/d" \
    || fail "the .s has more in it than labels and the table"
: > "$t/d"

/usr/bin/as --64 --keep-locals -o "$t/k.o" "$t/map.s" 2> /dev/null || fail "as"
# Only what is in .text: a loop that an asm block took elsewhere is in no map.
objdump -t "$t/k.o" | sed -n 's/^\([0-9a-f]*\) .* \.text\t[0-9a-f]* \(.*\)$/\1 t \2/p' > "$t/k.nm"
nm -S "$t/k.o" | awk 'NF == 4 && ($3 == "t" || $3 == "T")' > "$t/k.func"
readelf -n "$base" 2> /dev/null | sed -n 's/.*Build ID: //p' | head -n 1 > "$t/id"
objdump -W --dwarf=decodedline "$base" 2> /dev/null > "$t/rows"
sed -n 's/^file \([0-9]*\) .*/\1/p' "$map" > "$t/nums"

# The files: size and checksum.
while read -r word num size sum path; do
    [ "$word" = file ] || continue
    path=$(printf '%b' "$path")        # \\ and \n
    case $path in /*) at=$path ;; *) at=$dir/$path ;; esac
    case $at in "$PWD"/*) at=${at#"$PWD"/} ;; esac
    [ -f "$at" ] || { fail "file $num, $path: there is none"; continue; }
    [ "$(wc -c < "$at")" -eq "$size" ] || fail "file $num: its size"
    [ "$(tests/tools/hashagree "$at" --file)" = "$sum" ] || fail "file $num: its checksum"
    printf '%s\t%s\n' "$num" "$at" >> "$t/files"
done < "$map"

# The rest, in one awk.  An address is a number in it: they are small.
awk -v id="$(cat "$t/id")" -v kind="$(
        k=
        [ -z "$flag" ] || k=check
        [ "${JP10_TEST_BUILD:-0}" != 1 ] || k="$k${k:+ }test"
        echo "${k:-plain}")" '
    function hex(s,   i, v) {
        v = 0
        s = tolower(s)
        sub(/^0x/, "", s)
        for (i = 1; i <= length(s); i++) v = v * 16 + index("0123456789abcdef", substr(s, i, 1)) - 1
        return v
    }
    function wrong(s) { if (++nwrong <= 8) print "    " s; }

    FNR == 1 { file++ }
    # 1: the numbers and paths of the files
    file == 1 {
        split($0, f, "\t")
        path[f[1]] = f[2]
        n = split(f[2], g, "/")
        name_of[f[1]] = g[n]
        num_of[name_of[f[1]]] = f[1]
        top = gone = 0
        while ((getline line < f[2]) > 0) {
            k = ++len[f[1]]
            src[f[1], k] = line
            # An asm block with one of these in it counts as its first line.
            if (line ~ /^[ \t]*asm([ \t].*)?{[ \t]*(#.*)?$/) { top = k; moves = 0; if (!gone) begins = 0; continue }
            if (line ~ /^function /) gone = was = depth = 0
            if (gone) whole[f[1], k] = begins
            if (!top) continue
            if (line ~ /^[ \t]*}/) {
                if (moves) for (i = top + 1; i < k; i++) whole[f[1], i] = begins
                # Where the block left it: the lines after it are not labelled.
                gone = sec
                top = 0
                continue
            }
            if (line ~ /^[ \t]*(#.*)?$/) continue
            if (!begins) begins = k
            if (!(top in opened)) { opened[top]; sec = gone }
            if (gone) moves = 1
            quoted = line
            sub(/#.*/, "", quoted)
            sub(/#.*/, "", line)
            gsub(/"[^"]*"/, "", line)
            if (line ~ /(^|[ \t;:])\.(section|text|data|bss|pushsection|popsection|previous|macro|endm|rept|endr|if|endif)([ \t;]|$)/) {
                moves = 1
                # These tests have one such directive to a line, or end in .text.
                n = split(quoted, bits, ";")
                for (i = 1; i <= n; i++) {
                    s = bits[i]
                    sub(/^[ \t]*([A-Za-z_0-9]+:)?[ \t]*/, "", s)
                    gsub(/"/, "", s)
                    split(s, wd, /[ \t,]+/)
                    if (wd[1] == ".popsection") { sec = kept[depth]; was = kept_was[depth--] }
                    else if (wd[1] == ".previous") { x = sec; sec = was; was = x }
                    else if (wd[1] ~ /^\.(section|pushsection|text|data|bss)$/) {
                        if (wd[1] == ".pushsection") { kept[++depth] = sec; kept_was[depth] = was }
                        was = sec
                        sec = wd[1] == ".text" ? (wd[2] + 0 != 0) : wd[2] != ".text"
                    }
                }
            }
        }
        delete opened
        next
    }
    # 2: the symbols of the .o with every label kept, 3: its functions
    file == 2 { off[$3] = hex($1); if ($3 ~ /^\.L.*_loop[0-9]+$/) loops_o++; next }
    file == 3 { fsize[$4] = hex($2); funcs_o++; next }
    # 4: the symbols of the program
    file == 4 { at[$3] = hex($1); next }
    # 5: the rows of the line table
    file == 5 {
        if ($0 ~ /^[^ ].*[ \t][0-9]+[ \t]+0x[0-9a-f]+/ || $0 ~ /[ \t]-[ \t]+0x[0-9a-f]+/) {
            for (i = NF; i > 0; i--) if ($i ~ /^0x[0-9a-f]+$/) break
            nr++
            raddr[nr] = hex($i)
            rline[nr] = $(i - 1)
            rname[nr] = $0             # it may have spaces
            sub(/[ \t]+[0-9-]+[ \t]+0x.*$/, "", rname[nr])
        }
        next
    }
    # 6: the map
    FNR == 1 { if ($0 != "jplmap 1") wrong("first line: " $0); next }
    FNR == 2 { if ($0 != "id " id || length(id) != 40) wrong("the ID: " $0 ", and readelf: " id); next }
    FNR == 3 { if ($0 != "build " kind) wrong($0 ", and it is " kind); next }
    ended { wrong("after end: " $0) }
    $1 == "end" { ended = 1; if ($2 != FNR - 4) wrong("end says " $2 ", and there are " FNR - 4); next }
    {
        r = $1 == "file" ? 1 : $1 == "func" ? 2 : $1 == "loop" ? 3 : $1 == "line" ? 4 : 0
        if (r == 0) wrong("what is " $0)
        if (r < rank) wrong("out of order: " $0)
        if (r != rank) last_from = last_to = 0
        rank = r
    }
    $1 == "file" { if ($2 != ++nfiles) wrong("file number: " $0); next }
    {
        if ($2 !~ /^[1-9a-f][0-9a-f]*$/ || $3 !~ /^[1-9a-f][0-9a-f]*$/) wrong("an address: " $0)
        from = hex($2); to = hex($3)
        if (from >= to) wrong("an empty range: " $0)
        if ($1 != "loop" && from < last_to) wrong("two ranges share an address: " $0)
        if (from < last_from) wrong("out of order: " $0)
        if ($1 == "loop" && from == last_from && to > last_to) wrong("the inside loop is first: " $0)
        last_from = from; last_to = to
        if ($4 != 0 && !($4 in path)) wrong("no such file: " $0)
    }
    $1 == "func" {
        nf++
        ffrom[nf] = from; fto[nf] = to; ffile[nf] = $4
        if ($4 == 0) {
            if ($0 !~ / 0 0 0 jp10\.check_fail$/) wrong($0)
            routine = from
            next
        }
        s = $7
        if (s == "start" && !("start" in fsize)) s = "main"
        if (!(s in fsize)) { wrong("no such function: " $0); next }
        seen_f++
        if (at[s] != from) wrong("nm has it at another address: " $0)
        if (fsize[s] != to - from) wrong("nm has another size, " fsize[s] ": " $0)
        base = from - off[s]
        plain = $7
        sub(/^.*\./, "", plain)
        if (src[$4, $5] !~ ("^function[ \t]+" plain "[ \t]*[{(]")) wrong("its first line is: " src[$4, $5] ": " $0)
        if (src[$4, $6] !~ /^}/ && ($5 != $6 || src[$4, $6] !~ /}[ \t]*(#.*)?$/)) wrong("its last line is: " src[$4, $6] ": " $0)
        next
    }
    $1 == "loop" {
        nl++
        l = ".L" $7
        if (!(l in off)) { wrong("no such loop: " $0); next }
        if (off[l] + base != from || off[l "_end"] + base != to) wrong("as has it elsewhere: " $0)
        if (src[$4, $5] !~ /(^|[ \t{])loop/) wrong("its first line is: " src[$4, $5] ": " $0)
        if (src[$4, $6] !~ /}/) wrong("its last line is: " src[$4, $6] ": " $0)
        if (NF == 8 && index(src[$4, $5], "loop " $8) == 0) wrong("its own name: " $0)
        if (NF == 7 && src[$4, $5] ~ /loop[ \t]+[a-z_]/) wrong("it has a name: " $0)
        next
    }
    $1 == "line" {
        nlines++
        lfrom[nlines] = from; lto[nlines] = to
        # What a directive puts in .text, such as the bytes of .balign: the map
        # has it at that line, and as at the line of the code before it.
        if (src[$4, $5] ~ /^[ \t]*([A-Za-z_.0-9]+:)?[ \t]*\.(balign|align|p2align|ascii|asciz|string|byte|short|long|quad|zero|skip|space|fill)[ \t]/ && before != "" && before_to == from) {
            sub(/^[0-9]+/, to, said[before])
            before_to = to
            given++
            next
        }
        before = from; before_to = to
        said[from] = to " " name_of[$4] " " $5
        next
    }
    END {
        if (!ended) wrong("there is no end")
        if (seen_f != funcs_o) wrong("nm has " funcs_o " functions, and the map " seen_f)
        for (l in off) if (l ~ /^\.L.*_loop[0-9]+$/ && ((l "_end") in off) && off[l] != off[l "_end"]) full++
        if (nl != full + 0) wrong("as has " full " loops, and the map " nl)
        if (routine && off[".Ljp10_check_fail"] + base != routine) wrong("jp10.check_fail is elsewhere")
        if (!routine && (".Ljp10_check_fail" in off)) wrong("jp10.check_fail is not in the map")
        # The lines cover a function, with no gap.
        k = 1
        for (i = 1; i <= nf; i++) {
            if (ffile[i] == 0) continue
            here = ffrom[i]
            while (k <= nlines && lfrom[k] < fto[i]) {
                if (lfrom[k] != here) { wrong(sprintf("a gap at %x", here)) }
                here = lto[k++]
            }
            if (here != fto[i]) wrong(sprintf("the lines end at %x, and the function at %x", here, fto[i]))
        }
        if (k <= nlines) wrong("lines after the last function")
        # Each row of the line table up to the next one, those with something in them.
        for (i = 1; i < nr; i++) {
            if (rline[i] == "-") continue
            to = raddr[i + 1]
            if (routine && to > routine) to = routine
            if (raddr[i] >= to) continue
            num = num_of[rname[i]]
            if ((num, rline[i]) in whole) {
                inside = 0
                for (j = 1; j <= nf; j++) if (ffile[j] != 0 && raddr[i] >= ffrom[j] && raddr[i] < fto[j]) inside = 1
                if (!inside) { elsewhere++; continue }
                rline[i] = whole[num, rline[i]]
                # and so do those after it
                while (rline[i + 1] != "-" && raddr[i + 1] == to && (num, rline[i + 1]) in whole && whole[num, rline[i + 1]] == rline[i]) {
                    rline[i + 1] = rline[i]
                    raddr[i + 1] = raddr[i]
                    i++
                    to = raddr[i + 1]
                    if (routine && to > routine) to = routine
                }
            }
            rows++
            w = to " " rname[i] " " rline[i]
            if (said[raddr[i]] != w) wrong(sprintf("objdump has %x to %s, and the map: %s", raddr[i], w, said[raddr[i]]))
        }
        if (rows != nlines - given) wrong("objdump has " rows " lines, and the map " nlines - given)
        if (nwrong) print "    " nwrong " in all"
        exit nwrong ? 1 : 0
    }
' "$t/files" "$t/k.nm" "$t/k.func" "$t/map.nm" "$t/rows" "$map" > "$t/d" || fail "against objdump, nm and as"
[ "${MAP_COUNT:-}" = "" ] || awk '{ n[$1]++ } END { print "counted", n["line"], n["func"], n["loop"] + 0 }' "$map"
exit "$bad"

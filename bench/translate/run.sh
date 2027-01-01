#!/bin/sh
# run.sh - what the two translators cost, against the numbers in BASELINE
#
#   sh bench/translate/run.sh                       (or: make bench)
#   sh bench/translate/run.sh --baseline [COMMIT]   write BASELINE anew
#
# jp10-seed (C) and self/check (JP10) are built from the files as they are now.  What
# they translate is fixed: self/check.j10, jpterm, mdedit and every test file, and
# the libraries, as COMMIT has them, which BASELINE names.  So another number
# comes from the translator, and not from a program that grew.
#
# The first three are "jp10 build".  as, ld and gcc work once, before anything is
# measured; then stand-ins copy what they made, so that only the translator
# counts.  The test files are one run of "jp10 asm" on each: libraries and files
# with mistakes in them are among them.
#
#   memory   the peak, in KB: the most of 3 runs.  Over its limit in BASELINE
#            (5% more than was measured, and at least 512 KB) the status is 1.
#   time     the processor's, user and system, in ms: the best of 3.  A warning
#            from 10% more, on the computer of BASELINE only.
#   size     bytes of assembly, of code and data, and of the line map; of the
#            test files, the listings.  A warning when one grew, and a note when one
#            shrank: less is good only if nothing is missing.
#
# Do not run it while the computer has other work.  It takes a minute.
export SHELL=/bin/sh LC_ALL=C
unset JP10_TEST_BUILD JP10_SYSCALLS JP10_BUILT
cd "$(dirname "$0")/../.." || exit 2
base=bench/translate/BASELINE
die() { echo "run.sh: $*" >&2; exit 2; }
write=
case ${1:-} in
    '') [ -f $base ] || die "there is no $base: make it with --baseline"
        inputs=$(sed -n 's/^inputs //p' $base) ;;
    --baseline) write=1
        inputs=$(git rev-parse --verify -q "${2:-HEAD}^{commit}") || die "there is no commit $2" ;;
    *) die "usage: sh bench/translate/run.sh [--baseline [COMMIT]]" ;;
esac
git cat-file -e "$inputs^{commit}" 2> /dev/null || die "this copy of the repository has no commit $inputs, which has the files to translate"

mkdir -p tests/out
W=$(mktemp -d "$PWD/tests/out/translate.XXXXXX") || exit 2
trap 'rm -rf "$W"' EXIT
trap 'exit 2' HUP INT TERM
export TMPDIR="$W/tmp"
mkdir "$W/tmp" "$W/src" "$W/real" "$W/fake"
gcc -O2 -static -nostdlib -fno-stack-protector -o "$W/measure" bench/measure.c || exit 2
# In a folder of their own, whose lib/ is then the one of the inputs.
make -s install DIR="$W/jp10" > "$W/said" 2>&1 || { cat "$W/said" >&2; die "the translators do not build"; }
for t in jp10-seed self/check; do [ -x "$W/jp10/$t" ] || die "make install left no $t"; done
git archive "$inputs" lib self apps tests | tar -x -C "$W/src" || exit 2
rm -rf "$W/jp10/lib"
mv "$W/src/lib" "$W/jp10/lib"
# The one file of self/ that make writes, with a path as long everywhere.
sed "s#$W/jp10#/jp10#g" "$W/jp10/self/where.j10" > "$W/src/self/where.j10"
(cd "$W/src" && find tests -name '*.j10' | sort > "$W/tests")

# The tools: a real one that keeps what it makes, and its stand-in.
for tool in as ld gcc; do
    kept=program
    [ $tool != as ] || kept=object
    cat > "$W/real/$tool" <<END
#!/bin/sh
$(command -v $tool) "\$@" || exit
for f; do case \$f in *.s) cp "\$f" "\$KEEP/s" ;; esac; done
while [ "\$1" != -o ]; do shift; done
cp "\$2" "\$KEEP/$kept"
END
    cat > "$W/fake/$tool" <<END
#!/bin/sh
while [ "\$1" != -o ]; do shift; done
exec cp "\$KEEP/$kept" "\$2"
END
    chmod +x "$W/real/$tool" "$W/fake/$tool"
done

who() { if [ "$1" = C ]; then echo "$W/jp10/jp10-seed"; else echo "$W/jp10/self/check"; fi; }
# Or one of them is measured twice, as jp10 was after it became the one in JP10.
! cmp -s "$(who C)" "$(who JP10)" || die "the two translators are one program"
# folder CASE: where its program is
folder() { case $1 in self) echo self ;; *) echo "apps/$1" ;; esac; }
program() { case $1 in self) echo check ;; *) echo "$1" ;; esac; }
short() { sed "s#$W/jp10#/jp10#g" "$1" | wc -c; }

# Once with the real tools, side by side: nothing is measured yet.  Each in a
# copy of its own, as the program goes beside its source.
for case in self jpterm mdedit; do
    for t in C JP10; do
        d=$W/$case.$t
        mkdir "$d"
        cp "$W/src/$(folder $case)"/*.j10 "$d/"
        (cd "$d" && KEEP=$d PATH=$W/real:$PATH "$(who $t)" build "$(program $case).j10" > said 2>&1 \
            && mv "$(program $case).jplmap" map) &
    done
done
wait
for case in self jpterm mdedit; do
    for t in C JP10; do
        d=$W/$case.$t
        [ -f "$d/map" ] || { head -5 "$d/said" >&2; die "$t does not translate $case of $inputs any more: make a new baseline, of a commit it does"; }
    done
    cmp -s "$W/$case.C/s" "$W/$case.JP10/s" || echo "note: the two translators do not write the same assembly for $case"
done

# take CASE TRANSLATOR FOLDER COMMAND...: a line of numbers in $W/now
take() {
    case=$1 t=$2 at=$3
    shift 3
    best=0 peak=0
    for k in 1 2 3; do
        [ "$case" = tests ] || rm -f "$at/$(program "$case")"
        (cd "$at" && exec "$W/measure" "$W/stats" "$W/out" "$@") || die "measure does not work"
        read -r _ user sys rss _ status < "$W/stats"
        [ "$status" = 0 ] || { head -5 "$W/stats.err" >&2; die "$t stopped at $case, status $status"; }
        [ $best != 0 ] && [ $best -le $((user + sys)) ] || best=$((user + sys))
        [ "$rss" -le $peak ] || peak=$rss
    done
    if [ "$case" = tests ]; then
        sizes="$(short "$W/out") 0 0"
    else
        cmp -s "$at/map" "$at/$(program "$case").jplmap" || die "$t: another line map of $case with the stand-ins"
        sizes="$(short "$at/s") $(size "$at/program" | awk 'NR == 2 { print $1 + $2 }') $(short "$at/map")"
    fi
    echo "$case $t $peak $((best / 1000)) $sizes" >> "$W/now"
}
real=$PATH
for case in self jpterm mdedit; do
    for t in C JP10; do
        export KEEP="$W/$case.$t" PATH="$W/fake:$real"
        take $case $t "$KEEP" "$(who $t)" build "$(program $case).j10"
    done
done
PATH=$real
for t in C JP10; do
    take tests $t "$W/src" /bin/sh -c 'while read -r f; do "$1" asm "$f"; done < "$2"; exit 0' sh "$(who $t)" "$W/tests"
done

computer=$(sed -n 's/^model name[^:]*: //p' /proc/cpuinfo | head -1)
if [ -n "$write" ]; then
    {
        echo "# What bench/translate/run.sh measured, and compares with.  Written by its --baseline."
        echo "inputs $inputs"
        echo "computer $computer"
        echo "date $(date +%Y-%m-%d)"
        echo "files $(wc -l < "$W/tests")"
        echo "# case, translator, peak KB, its limit, ms, bytes of assembly, of code and data, of the line map"
        awk '{ room = int($3 / 20); if (room < 512) room = 512; print $1, $2, $3, $3 + room, $4, $5, $6, $7 }' "$W/now"
    } > "$W/baseline" && mv "$W/baseline" $base
    echo "$base is written"
fi
echo "inputs: $(sed -n 's/^inputs \(.\{7\}\).*/\1/p' $base), $(sed -n 's/^files //p' $base) test files; baseline of $(sed -n 's/^date //p' $base)"
awk -v computer="$computer" '
    function by(new, old) { return old ? sprintf("%+.1f%%", (new - old) * 100 / old) : "" }
    function grew(what, new, old) { if (new > old) warn[++nw] = "warning: " $1 ", " $2 ": " what " grew from " old " to " new " bytes"
        if (new < old) warn[++nw] = "note: " $1 ", " $2 ": " what " shrank from " old " to " new " bytes" }
    FNR == NR && $1 == "computer" { sub(/^computer /, ""); same = $0 == computer; was = $0 }
    FNR == NR { if (NF == 8 && $1 != "#") { row = $1 " " $2; mem[row] = $3; limit[row] = $4; ms[row] = $5; s[row] = $6; code[row] = $7; map[row] = $8 } next }
    FNR == 1 { printf "%-7s %-5s %10s %7s %8s %7s %11s %10s %10s\n", "", "", "memory KB", "", "time ms", "", "assembly", "code", "line map" }
    {
        row = $1 " " $2
        if (!(row in mem)) { print "BASELINE has no " row; bad = 1; next }
        printf "%-7s %-5s %10d %7s %8d %7s %11d %10s %10s\n", $1, $2, $3, by($3, mem[row]), $4, same ? by($4, ms[row]) : "", $5, $6 ? $6 : "", $7 ? $7 : ""
        if ($3 > limit[row]) { warn[++nw] = "FAIL " $1 ", " $2 ": " $3 " KB of memory, and the limit is " limit[row]; bad = 1 }
        if (same && $4 > ms[row] * 1.1) warn[++nw] = "warning: " $1 ", " $2 ": " $4 " ms, and the baseline is " ms[row]
        grew("the assembly", $5, s[row]); grew("the code", $6, code[row]); grew("the line map", $7, map[row])
    }
    END {
        if (!same) print "note: times are not compared: the baseline is of another computer, " was
        for (i = 1; i <= nw; i++) print warn[i]
        exit bad
    }' $base "$W/now"

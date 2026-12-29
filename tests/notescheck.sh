#!/bin/sh
# jp10 notes (docs/papers/notes.md), for section 36 of tests/run_tests.sh.
#
#   sh tests/notescheck.sh JP10 FOLDER PART [JOBS]
#
# JP10 is the jp10 to test, with its whole path, and FOLDER a scratch folder.
# Nothing is printed and the status is 0 when PART is right; else what is wrong.
#
#   kinds       every program of tests/notes, and the programs of tests/warnings
#   count       the line after a build, in all four builds, and none elsewhere
#   asm         the note on asm blocks, which are deprecated: its words, when, and where
#   mistakes    a program that is wrong, and a command that is; nothing is written
#   found       what the paper says is found in the project today; it goes when
#               those are cleaned up
#   safe        what is listed is taken out of every program, and it still builds
[ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ] || { echo "usage: sh tests/notescheck.sh JP10 FOLDER PART [JOBS]" >&2; exit 2; }
export SHELL=/bin/sh LC_ALL=C
unset JP10_TEST_BUILD
jp10=$1 out=$2 part=$3 jobs=${4:-2}
mkdir -p "$out"
out=$(cd "$out" && pwd)

wrong() { echo "$*"; exit 1; }

# PROGRAM TO: without what names its folder.
bare() { objcopy -S -R .note.gnu.build-id "$1" "$2"; }

# LINES: these entries of regs and stack, and these use lines, are taken out, and
# every other line keeps its number.
take_out='
    { line[NR] = $0 }
    function entry(s) { return s !~ /^ *(#|$)/ }
    END {
        n = split(lines, gone, " ")
        for (i = 1; i <= n; i++) out[gone[i]] = 1
        for (k = NR; k >= 1; k--) {
            if (!(k in out)) continue
            if (match(line[k], /^ *(regs|stack) /)) {
                word = line[k]; sub(/^ */, "", word); sub(/ .*/, "", word)
                for (j = k + 1; j <= NR && line[j] ~ /^ *#/; j++) ;
                # (an entry that is out as well is empty by now)
                while (j in out && line[j] == "") for (j++; j <= NR && line[j] ~ /^ *#/; j++) ;
                if (line[j] ~ /^ +[A-Za-z_0-9]+( +[A-Za-z_0-9]+)? *:/ && line[j] !~ /^ *(regs|stack) /)
                    sub(/^ +/, "    " word " ", line[j])
            }
            line[k] = ""
        }
        for (k = 1; k <= NR; k++) print line[k]
    }'

case $part in
kinds)
    for want in tests/notes/*.expected; do
        name=${want%.expected}
        "$jp10" notes "$name.j10" > "$out/got" 2> "$out/err" || wrong "$name.j10: status $?: $(head -1 "$out/err")"
        [ ! -s "$out/err" ] || wrong "$name.j10: on standard error: $(head -1 "$out/err")"
        cmp -s "$want" "$out/got" || wrong "$name.j10: $(diff "$want" "$out/got" | sed -n '2,4p' | tr '\n' ' ')"
    done
    # What a line of tests/notes says about itself, against the same.
    grep -n '# listed' tests/notes/*.j10 | cut -d: -f1,2 | sort -u > "$out/say"
    cut -d: -f1,2 tests/notes/*.expected | sort -u > "$out/are"
    cmp -s "$out/say" "$out/are" || wrong "a line with \"listed\" and its .expected differ: $(diff "$out/say" "$out/are" | sed -n 2p)"
    # The notes on uses and changes are the warnings, line for line.
    n=0
    for name in tests/warnings/*.j10 tests/notes/lists.j10 tests/notes/order.j10 tests/lists/callback.j10; do
        "$jp10" check "$name" 2>&1 | sed -n \
            's/^\([^ ]*:[0-9]*\): warning: \([^ ]*\) is in the \(uses\|changes\) of .* never \(reads\|changes\) it$/\1: \3: \2/p' \
            | sort > "$out/warned"
        "$jp10" notes "$name" 2>&1 | sed -n 's/: uses never read: /: uses: /p; s/: changes never written: /: changes: /p' | sort > "$out/noted"
        cmp -s "$out/warned" "$out/noted" || wrong "$name: the warnings and the notes differ: $(diff "$out/warned" "$out/noted" | sed -n 2p)"
        n=$((n + $(grep -c . "$out/noted")))
    done
    [ $n -ge 25 ] || wrong "only $n notes on uses and changes"
    # A library of JP10 is taken when it is the one named.
    "$jp10" notes lib/print.j10 > "$out/got" 2>&1 || wrong "lib/print.j10 is refused: $(head -1 "$out/got")"
    ! grep -v '^lib/print.j10:[0-9]*: [a-z ]*: [a-z_0-9]*$' "$out/got" || exit 1
    ;;

count)
    rm -rf "$out/c"
    mkdir -p "$out/c"
    cp tests/notes/*.j10 tests/sum.j10 "$out/c/"
    cat > "$out/c/fails.j10" <<'END'
program fails

functions
    idle()
    start()

code
function idle { return }
function start {
    asm {
        call nobody_has_this
    }
    call exit(0)
}
END
    printf '%s' > "$out/c/seen"
    for name in calls handed reads names order lists libs sum; do
        lines=$("$jp10" notes "$out/c/$name.j10" | wc -l)
        case $lines in 0) want= ;; 1) want='1 note' ;; *) want="$lines notes" ;; esac
        echo "$lines" >> "$out/c/seen"
        for how in build "build --check"; do
            for test in 0 1; do
                rm -f "$out/c/$name"
                JP10_TEST_BUILD=$test "$jp10" $how "$out/c/$name.j10" > "$out/said" 2> "$out/err" \
                    || wrong "$name.j10 does not build ($how, test $test): $(head -1 "$out/err")"
                [ ! -s "$out/said" ] || wrong "$name ($how, test $test): on standard output: $(head -1 "$out/said")"
                got=$(grep -v 'JP10_TEST_BUILD is set' "$out/err" | sed '/^jp10: note: [0-9]* asm block/,$d' | tail -1)
                [ "$got" = "$want" ] || wrong "$name ($how, test $test): it says \"$got\", not \"$want\""
                [ "$(grep -c '^[0-9]* notes*$' "$out/err")" = $((lines > 0)) ] || wrong "$name ($how, test $test): more than one count"
            done
        done
    done
    [ "$(sort -u "$out/c/seen" | grep -cx '[01]')" = 2 ] || wrong "no program with 1 note, or none without"
    for how in check asm run; do
        "$jp10" $how "$out/c/calls.j10" > "$out/said" 2>&1 || wrong "$how calls.j10: $(head -1 "$out/said")"
        ! grep -q '^[0-9]* notes*$' "$out/said" || wrong "$how says how many notes there are"
    done
    [ "$("$jp10" notes "$out/c/fails.j10" | wc -l)" = 1 ] || wrong "fails.j10 has not 1 note"
    ! "$jp10" build "$out/c/fails.j10" > "$out/said" 2>&1 || wrong "fails.j10 builds"
    ! grep -q '^[0-9]* notes*$' "$out/said" || wrong "a build that fails says how many notes there are"
    ;;

asm)
    rm -rf "$out/a"
    mkdir -p "$out/a/own"
    a=$out/a
    cd "$a" || exit 2
    second='    asm is deprecated and will be removed in a later release.  It is outside the compatibility promise: no upgrade or fix will come.'
    block() { printf '    asm {\n        nop\n    }\n'; }
    top() { printf '%s %s\n%s\nfunctions\n%s\n\ncode\n' "$1" "$2" "$3" "$4"; }
    # ends WANT COMMAND...: the last lines on standard error; WANT is the first, or nothing
    ends() {
        want=$1
        shift
        "$jp10" "$@" > "$a/said" 2> "$a/err"
        status=$?
        [ $status = "${st:-0}" ] || wrong "$*: status $status: $(head -1 "$a/err")"
        [ "$(grep -c 'asm block.*:[0-9]\|asm is deprecated' "$a/err")" = $((${#want} > 0 ? 2 : 0)) ] || wrong "$*: not one note, but: $(cat "$a/err")"
        ! grep -q 'asm is deprecated' "$a/said" || [ "$1" = run ] || wrong "$*: the note is on standard output"
        [ -z "$want" ] || [ "$(tail -2 "$a/err")" = "$want
$second" ] || wrong "$*: it ends with \"$(tail -2 "$a/err")\", not \"$want\" and the second line"
    }
    # One, in every command that has it, last of all; the program's own status and output.
    { top program one '' '    idle()
    start()'; echo 'function idle { return }'; echo 'function start {'; block; echo '    call exit(7)'; echo '}'; } > one.j10
    at=$(grep -n 'asm {' one.j10 | cut -d: -f1)
    note="jp10: note: 1 asm block: one.j10:$at"
    for how in check asm build "asm --check" "build --check"; do ends "$note" $how one.j10; done
    [ "$(head -1 err)" = '1 note' ] || wrong "build one.j10: the count of notes is not before it"
    st=7 ends "$note" run one.j10
    st=7 ends "$note" run --check one.j10
    "$jp10" asm --text one.j10 < one.j10 > said 2> err || wrong "asm --text fails"
    [ "$(cat err)" = "$note
$second" ] || wrong "asm --text: it says $(cat err)"
    "$jp10" asm one.j10 > both 2>&1
    [ "$(tail -2 both)" = "$note
$second" ] || wrong "asm, with both outputs in one file: the note is not last"
    sed 's/call exit(7)/call print("ran\\n")\n    call exit(7)/; s/^program one$/&\nuse print/' one.j10 > two.j10
    "$jp10" run two.j10 > both 2>&1
    [ "$(tail -1 both)" = ran ] && [ "$(sed -n 2p both)" = "$second" ] || wrong "run: the note is not before what the program prints"
    for how in notes asks names public upgrade; do
        "$jp10" $how one.j10 > both 2>&1
        ! grep -q 'jp10: note\|deprecated' both || wrong "$how one.j10 has the note"
    done
    [ "$("$jp10" notes one.j10 | wc -l)" = 1 ] || wrong "jp10 notes counts the asm block"
    # After an error, none: of check, of as, and when the listing cannot be written.
    sed 's/call exit(7)/call nobody()/' one.j10 > bad.j10
    sed 's/ nop$/ nonsense/' one.j10 > as.j10
    st=1 ends '' check bad.j10
    st=1 ends '' build bad.j10
    st=1 ends '' build as.j10
    if [ -w /dev/full ]; then
        "$jp10" asm one.j10 > /dev/full 2> err
        [ $? = 1 ] && ! grep -q 'deprecated' err || wrong "asm one.j10 > /dev/full: $(head -1 err)"
    fi
    # Nested, and in own libraries, called or not: the program first, then by use lines.
    for lib in zeta alpha; do
        { top library $lib '' "    public $lib()"; echo "function $lib {"; block; echo '}'; } > own/$lib.j10
    done
    { top program many 'use zeta
use heap
use arena
use alpha
' '    idle(rdi n: i64)
    start()'
      echo 'function idle {'; echo '    if n = 1 {'; block; echo '    } else {'; block; echo '    }'; echo '}'
      echo 'function start {'; echo '    loop {'; block; echo '        break'; echo '    }'; echo '    call exit(0)'; echo '}'; } > own/many.j10
    set -- $(grep -n 'asm {' own/many.j10 | cut -d: -f1)
    l=$(grep -n 'asm {' own/zeta.j10 | cut -d: -f1)
    note="jp10: note: 5 asm blocks: own/many.j10:$1, own/many.j10:$2, own/many.j10:$3, own/zeta.j10:$l, own/alpha.j10:$l"
    ends "$note" check own/many.j10
    ends "$note" build --check own/many.j10
    ends "jp10: note: 1 asm block: own/zeta.j10:$l" check own/zeta.j10
    # A library on its own reaches one that it does not name.
    { top library mid 'use zeta
' '    public mid()'; echo 'function mid { return }'; } > own/mid.j10
    { top library outer 'use mid
' '    public outer()'; echo 'function outer { return }'; } > own/outer.j10
    ends "jp10: note: 1 asm block: own/zeta.j10:$l" check own/outer.j10
    # 20 places, and then how many more
    for n in 20 21 22; do
        { top program long$n '' '    start()'; echo 'function start {'
          i=0; while [ $i -lt $n ]; do block; i=$((i + 1)); done; echo '    call exit(0)'; echo '}'; } > long$n.j10
        places=$(grep -n 'asm {' long$n.j10 | cut -d: -f1 | head -20 | sed "s/^/long$n.j10:/" | paste -sd, | sed 's/,/, /g')
        [ $n = 20 ] || places="$places and $((n - 20)) more"
        ends "jp10: note: $n asm blocks: $places" check long$n.j10
    done
    # None in a program without one, nor for JP10's own libraries, by any way to them:
    # where this jp10 reads them, as a broken copy has its own.
    sed '/asm {/,/}/d' one.j10 > none.j10
    ends '' check none.j10
    home=$("$jp10" regs own/many.j10 2> err | sed -n 's|^use\theap\t\(/.*\)/lib/heap\.j10$|\1|p')
    [ -n "$home" ] || wrong "jp10 regs does not say where lib/heap.j10 is: $(head -1 err)"
    cd "$home" || exit 2
    for lib in heap heap_check arena arena_check; do
        for file in lib/$lib.j10 ./lib/$lib.j10 "$home/lib/$lib.j10"; do ends '' check "$file"; done
        [ "$(grep -c '^ *asm .*{' lib/$lib.j10)" -gt 0 ] || wrong "lib/$lib.j10 has no asm block: this test shows nothing"
    done
    cd lib || exit 2
    ends '' check heap.j10
    ;;

mistakes)
    rm -rf "$out/m"
    mkdir -p "$out/m/none"
    cp tests/notes/*.j10 "$out/m/"
    m=$out/m
    # Every sort of mistake that check has, first of all in a function nobody calls.
    sed 's/^function three { return }/function three { return 1 }/' tests/notes/calls.j10 > "$m/wrong.j10"
    sed 's/^function area { return n }/function area { return nobody }/' tests/notes/shapes.j10 > "$m/shapes.j10"
    printf 'hello\n' > "$m/words.j10"
    for name in wrong order words nowhere text.txt; do
        case $name in *.txt) file=$m/$name ;; *) file=$m/$name.j10 ;; esac
        "$jp10" check "$file" > /dev/null 2> "$out/want"
        "$jp10" notes "$file" > "$out/got" 2> "$out/err"
        status=$?
        [ $status = 1 ] || wrong "$name: status $status, not 1"
        [ ! -s "$out/got" ] || wrong "$name: on standard output: $(head -1 "$out/got")"
        # (check may have warned first)
        grep -q error "$out/err" || wrong "$name: no message"
        sed -n '/error: /,$p' "$out/want" | cmp -s - "$out/err" || wrong "$name: not the message of check: $(head -1 "$out/err")"
    done
    with="build, run, asm and asks"
    ! "$jp10" 2>&1 | grep -q '^ *jp10 time FILE' || with="build, run, asm, asks and time"
    "$jp10" notes --check tests/notes/calls.j10 > "$out/got" 2>&1
    [ $? = 1 ] || wrong "notes --check: another status than 1"
    printf '%s\n' "jp10: error: --check works with $with, not notes" \
        '    Write it as: jp10 build --check FILE' | cmp -s - "$out/got" || wrong "notes --check: $(head -1 "$out/got")"
    for words in "" "tests/notes/calls.j10 tests/notes/names.j10" "tests/notes/calls.j10 1 2"; do
        "$jp10" notes $words > "$out/got" 2>&1
        [ $? = 2 ] || wrong "notes $words: another status than 2"
        grep -A1 '^       jp10 public LIBRARY ' "$out/got" | tail -1 | grep -qx \
            '       jp10 notes FILE                         what the program has and does not need' \
            || wrong "notes $words: the usage has no line for it after jp10 public"
    done
    # It writes nothing, and runs nothing.
    cp tests/notes/shapes.j10 "$m/shapes.j10"
    list() { (cd "$m" && find . -exec stat -c '%n %s %y %Z' {} + | sort && cat *.j10 | cksum); }
    list > "$out/before"
    mkdir "$out/m.tmp" 2> /dev/null
    for name in order handed writes; do
        (cd "$m" && PATH=$m/none TMPDIR=$out/m.tmp "$jp10" notes "$name.j10") > "$out/got" 2>&1 || wrong "$name.j10 without as, ld and gcc: $(head -1 "$out/got")"
        [ -s "$out/got" ] || wrong "$name.j10 without as, ld and gcc: nothing is listed"
    done
    list | cmp -s - "$out/before" || wrong "jp10 notes changed something in the program's folder"
    [ -z "$(ls -A "$out/m.tmp")" ] || wrong "jp10 notes left something in TMPDIR"
    ;;

found)
    for each in "apps/jpterm/jpterm 23" "apps/mdedit/mdedit 11" "games/lightwall/lightwall 12" "games/lightwall/walltext 4"; do
        program=${each% *}
        "$jp10" notes "$program.j10" > "$out/${program##*/}" 2> "$out/err" || wrong "$program.j10: $(head -1 "$out/err")"
        n=$(grep -c ': library unneeded: ' "$out/${program##*/}")
        [ "$n" = "${each#* }" ] || wrong "$program.j10 has $n use lines that could go, not ${each#* }"
    done
    # by file and name: the paper has the lines too, as they were in 842317f
    while read -r program file kind names; do
        for name in $names; do
            grep -q "^$file:[0-9]*: $(echo "$kind" | tr _ ' '): $name\$" "$out/$program" || wrong "$program: not listed: $file: $kind: $name"
        done
    done <<'END'
jpterm apps/jpterm/xkeys.j10 data_never_read first_code
jpterm apps/jpterm/jpscreen.j10 name_never_used m
jpterm apps/jpterm/xconn.j10 library_unneeded print strbuf
jpterm apps/jpterm/xwin.j10 library_unneeded print heap files strbuf jpcaps
jpterm apps/jpterm/jpselect.j10 library_unneeded print files strbuf strings xsyms jpcaps jpwide
jpterm apps/jpterm/xclip.j10 library_unneeded print files strbuf strings jpglyphs jpfont xsyms jpcaps xkeys
mdedit apps/mdedit/mdwindow.j10 data_never_read closed
mdedit apps/mdedit/mdstyle.j10 name_never_used weight
mdedit apps/mdedit/mdfile.j10 library_unneeded strings
mdedit apps/mdedit/mdlive.j10 library_unneeded strbuf
mdedit apps/mdedit/mdtext.j10 library_unneeded strbuf sort
mdedit apps/mdedit/mdwindow.j10 library_unneeded strings strbuf sort files markdown mdundo mdlook
lightwall games/lightwall/wallsay.j10 library_unneeded strings heap files strbuf
lightwall games/lightwall/walldraw.j10 library_unneeded print strings heap files strbuf walldrone
lightwall games/lightwall/wallsound.j10 library_unneeded wallgrid walldrone
walltext games/lightwall/wallsay.j10 library_unneeded strings heap files strbuf
END
    ;;

one)
    # (for safe) FOLDER is this one's own; PROGRAM and what goes: FILE:LINE:KIND ...
    program=$4
    shift 4
    folder=$(dirname "$program")
    cp -r "$folder" "$out/p"
    base=$out/p/$(basename "$program" .j10)
    rm -f "$base"
    for file in $(printf '%s\n' "$@" | cut -d: -f1 | sort -u); do
        lines=$(printf '%s\n' "$@" | sed -n "s|^$file:\([0-9]*\):.*|\1|p" | tr '\n' ' ')
        awk -v lines="$lines" "$take_out" "$file" > "$out/p/${file#"$folder"/}"
    done
    "$jp10" build "$base.j10" > "$out/err" 2>&1 || wrong "$program without $*: $(grep -m1 error "$out/err")"
    # Without a name of stack the frame is smaller; and a library that no other
    # file names is gone, with its data.
    case " $* " in *:stack*|*" $program:"*:use*) exit 0 ;; esac
    bare "$base" "$out/bare"
    cmp -s "$out/bare" "$out/../whole/bare" || wrong "$program without $*: another program"
    ;;

safe)
    rm -rf "$out/s"
    mkdir -p "$out/s"
    # Every program, but those that are wrong on purpose.
    grep -rl '^program ' --include=*.j10 apps games docs/examples learn tests 2> /dev/null \
        | grep -v '^tests/\(out\|errors\|mutants\)/\|^docs/examples/wrong/' | sort > "$out/s/programs"
    number=0 taken=0
    while read -r program; do
        "$jp10" notes "$program" 2> /dev/null | sed -n 's/^\([^:]*\):\([0-9]*\): \(library unneeded\|name never used\): .*/\1 \2 \3/p' > "$out/s/notes"
        [ -s "$out/s/notes" ] || continue
        number=$((number + 1))
        d=$out/s/$number
        mkdir -p "$d/whole"
        cp -r "$(dirname "$program")" "$d/base"
        name=$(basename "$program" .j10)
        if ! "$jp10" build "$d/base/$name.j10" > "$d/err" 2>&1; then
            grep -q 'pkg-config\|is not installed' "$d/err" || wrong "$program does not build: $(grep -m1 error "$d/err")"
            echo "left out: $program"
            continue
        fi
        bare "$d/base/$name" "$d/whole/bare"
        all= k=0
        while read -r file line kind more; do
            # the section it is in: the last regs or stack before it
            [ "$kind" = library ] && in=use || in=$(sed -n "1,${line}s/^ *\(regs\|stack\) .*/\1/p" "$file" | tail -1)
            k=$((k + 1)) taken=$((taken + 1))
            all="$all $file:$line:$in"
            echo "$d/$k one $program $file:$line:$in" >> "$out/s/jobs"
        done < "$out/s/notes"
        echo "$d/all one $program$all" >> "$out/s/jobs"
    done < "$out/s/programs"
    [ $taken -ge 100 ] || wrong "only $taken to take out"
    # (a folder of its own for each, gone when it was right)
    xargs -P "$jobs" -L 1 sh -c 'jp10=$1; d=$2; shift 2
        if sh tests/notescheck.sh "$jp10" "$d" "$@" > "$d.said" 2>&1; then rm -r "$d" "$d.said"; fi' sh "$jp10" < "$out/s/jobs"
    said=$(cat "$out"/s/*/*.said 2> /dev/null | head -1)
    [ -z "$said" ] || wrong "$said"
    ;;
*)
    wrong "tests/notescheck.sh has no part $part"
    ;;
esac
exit 0

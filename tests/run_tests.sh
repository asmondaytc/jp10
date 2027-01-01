#!/bin/sh
#
# run_tests.sh - every test.  "make test" runs it from the project folder.
# It needs only what jp10 needs (gcc, make, as and ld) and the commands
# every Linux has: sh, cmp, diff, grep, awk, sed, sort, tac, wc and the
# basic file commands.  A part that needs something more (gdb, pkg-config
# and C libraries, Lite XL, Xvfb ...) is skipped when that is missing, and
# listed at the end with what to install for it.  A skip is never a pass;
# with JP10_NO_SKIP=1 every skip is a failure instead.
#
#   1. Programs that run: output and exit status
#   2. jp10 run and jp10 asm
#   3. gdb: source lines, stepping, and the call stack
#   4. Each kind of line becomes the assembly chapter 4 says
#   5. Agreement with C: programs written by tests/tools/agree, struct
#      layouts by tests/tools/layout, memory by tests/tools/memagree,
#      lea and pointer compares by tests/tools/ptragree, division by
#      tests/tools/divagree, decimals by tests/tools/decagree, and calls
#      between JP10 and C by tests/tools/cagree; and starting values for
#      structs, against C and lines written by hand (tests/values)
#   6. One failing program per error: the line and the message
#   7. Warnings: printed, and the program still builds
#   8. The test-only build: the same results with junk in registers
#   9. The register check in both directions: tests/tools/pathcheck
#  10. Contracts kept: tests/tools/contract
#  11. Arguments loaded in a safe order: tests/tools/argorder
#  12. Broken copies of jp10 are caught: tests/mutants
#  13. Errors from the jp10 command itself
#  14. --check: each test stops the program on the right line, and good
#      programs give the same results with it
#  15. (retired: wc against the system's wc; section 12 still runs wc)
#  16. The print and strings libraries
#  17. bits, from docs/getting-started.md
#  18. The code in docs/: every program builds and runs, and every piece
#      is in a program that builds
#  19. jp10 regs, jp10 names and jp10 where, for the editor: regs agrees
#      with the register check on every line of every program here, and
#      with tests/tools/pathcheck on random functions
#  20. The editor: the real Lite XL with the plugin and no visible window,
#      (tests/editor), and in a real window on an X display of its own
#      (Xvfb, xdotool, xwd, xmodmap and xfce4-terminal; skipped with one
#      message if one is missing)
#  21. Stage 7: programs of several files and the library rules, tac
#      against the system's tac, the heap and the arena against a model in
#      C, guard mode, and term and menu in a pseudo-terminal
#  22. Stage 8: stats against the same program in C (tests/tools/statsc),
#      on random and edge files, in every build; csort against sort -n,
#      C's exit, print_c, and jp10 header on a library of its own and on
#      the C libraries installed
#  23. Stage 9: the everyday libraries and dupes, jp10 users, the public list
#  24. jp10 learn
#  25. Stage 10: lightwall with no window, and SDL: lib/sdl2.j10 against the
#      real header, and tests/sdl/sdlshow.j10 with SDL's dummy drivers and
#      in a window on an X display of its own (Xvfb, xdotool and xwd);
#      then lightwall in its window, with sound, the same ways
#  26. Stage 11: the markdown library, through apps/mdedit/mdshow: documents
#      made by hand, random ones against cmark and a referee in C, and
#      where each block and span is in the file
#  27. Stage 11: GTK: lib/gtk3.j10 against the real headers, and
#      tests/gtk/gtkshow.j10 in a window on an X display of its own
#  28. Stage 11: the editor's parts that know no GTK: what each button
#      writes, undo, the file, and how the text and the preview look
#  29. Stage 11: the editor in a window on an X display of its own
#  30. Stage 12: jpterm's window library, on X displays of its own, against
#      Xlib, xterm and servers that go wrong
#  31. Stage 12: jpterm's screen model, against tmux and xterm
#  32. Stage 12: jpterm itself, on X displays of its own
#  33. Stage 12: copy and paste in jpterm, with xclip, xsel and xterm
#  35. The line map beside each program, against objdump, nm, readelf and as
#  36. jp10 notes
#  37. ask and asks, jp10 upgrade and jp10 asks
#  38. jp10 instructions
#  39. What jp10 build costs: its memory and its work, against tests/costs.limits

# Which of them run and in which order: JP10_SECTIONS, JP10_FIRST and JP10_GO_ON,
# below.  The run stops after the first section with a failure.

export SHELL=/bin/sh             # a test never runs the shell of whoever started it
FORTIFY='-U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=2'     # for every C tool, as in the Makefile
JP10=${JP10:-./jp10}   # "make sanitize" runs the tests with another build
JP10_GIVEN=$JP10
JP10_SEED=${JP10_SEED:-./jp10-seed}      # the one in C, which builds ./jp10
case $JP10_SEED in /*) JP10_SEED_ABS=$JP10_SEED ;; *) JP10_SEED_ABS=$PWD/$JP10_SEED ;; esac
case $JP10 in /*) JP10_ABS=$JP10 ;; *) JP10_ABS=$PWD/$JP10 ;; esac    # for a test in another folder

# How many things run at once where they can (the broken copies, the
# jp10 regs comparison): every core, or JP10_JOBS.  1 runs them one after
# another, as before.  A timed test never runs beside them: each of those
# steps waits for all its jobs before the next test starts.
# And never more than the memory there is now has room for, at 2 GB for each,
# which is what a translator may take (limited, below): the kernel ended a
# whole desktop once, when two runs had 24 of them at work.
CORES=${JP10_JOBS:-$(nproc 2> /dev/null || echo 1)}
case $CORES in ''|*[!0-9]*|0) CORES=1 ;; esac
JP10_MEMORY=2097152         # KB
memory_jobs() {     # CORES MEMINFO: how many at once
    awk -v most="$1" -v each=$JP10_MEMORY '
        /^MemAvailable:/ { n = int($2 / each); seen = 1 }
        END { if (!seen || n > most) n = most; if (n < 1) n = 1; print n }' "$2"
}
JOBS=$(memory_jobs "$CORES" /proc/meminfo 2> /dev/null)
case $JOBS in ''|*[!0-9]*|0) JOBS=1 ;; esac
echo "jobs: $JOBS at once (at most $CORES; $(awk '/^MemAvailable:/ { printf "%.1f GB of memory is available", $2 / 1048576 }' /proc/meminfo 2> /dev/null), 2 GB for each)"

# The quick run (make check, JP10_QUICK=1), for everyday work: every
# program and failing program once, the random tests with small counts,
# the jp10 regs comparison on every 20th line, and only the broken copies
# of what changed since the last commit.  make test runs everything, and
# is the test before a push.
QUICK=${JP10_QUICK:-0}
[ "$QUICK" = 1 ] || QUICK=0
q() { if [ $QUICK = 1 ]; then echo "$1"; else echo "$2"; fi; }    # QUICK FULL

LAYOUT_PROGRAMS=${LAYOUT_PROGRAMS:-$(q 20 100)}
MEMORY_PROGRAMS=${MEMORY_PROGRAMS:-$(q 20 100)}
POINTER_PROGRAMS=${POINTER_PROGRAMS:-$(q 10 50)}
DIVISION_PROGRAMS=${DIVISION_PROGRAMS:-$(q 12 60)}
PRINT_PROGRAMS=${PRINT_PROGRAMS:-$(q 5 20)}
STRINGS_PROGRAMS=${STRINGS_PROGRAMS:-$(q 6 30)}
DEC_PRINT_VALUES=$(q 10000 100000)
LEARN_INPUTS=$(q 300 10000)
RANDOM_INPUTS=$(q 100 1000)     # jp10 learn's random functions: inputs for each
REGS_EVERY=$(q 20 1)            # the jp10 regs comparison: every Nth line
REGS_BIG=$(q 1000 200)          # and in make sanitize, self/check.j10: every Nth statement,
REGS_START=${REGS_START:-}      # from this one on (if not set, another one each day)
REGS_BIG_MB=5500                # the memory a piece of it may take there: 4,449 MB was measured
REGS_BIG_JOBS=3                 # how many of those pieces run at once, at most
REGS_MB=1100                    # and a piece of any other file: 836 MB was measured
# tests/learn/*.expected are jp10 learn's text from this gcc's major version;
# with another gcc the code differs, so that comparison is skipped (the
# agreement with the C and jp10 check still run).  Change it with the files.
LEARN_GCC=16
GCC_MAJOR=$(gcc -dumpversion 2> /dev/null | cut -d. -f1)
OUT=tests/out
ROOT=$(pwd -P)
pass=0
fail=0

# (stage 9's folders have parts that cannot be read: make them deletable)
[ -d "$OUT" ] && chmod -R u+rwx "$OUT" 2> /dev/null
rm -rf "$OUT"
# Everything a test writes is in there: also what gcc, jp10 and mktemp put
# in /tmp otherwise, which may be a RAM disk.  So the line above also takes
# away what a run left that was stopped, and /tmp has nothing new at the end.
mkdir -p "$OUT/tmp"
export TMPDIR="$ROOT/$OUT/tmp"
sh tests/left-in-tmp.sh list > "$OUT/tmp.before"
# (no child of this shell: wait must not wait for it)
(sh tests/left-in-tmp.sh watch "$OUT/tmp.before" "$TMPDIR" $$ > /dev/null 2>&1 &)
# jp10 reads the lib/ of the folder it was built for.  In a copy of the
# project with the jp10 of the first folder, every test would test that
# folder's libraries: stop.  make builds jp10 again in a copy.
if ! grep -qaF "$(pwd -P)/lib/" "$JP10"; then
    echo "run_tests.sh: $JP10 was built for another folder, and reads its lib/, not $(pwd -P)/lib"
    echo "    Run make here, which builds it again for this folder."
    exit 1
fi

# Every translator a test starts has a limit: one that runs away says "out of
# memory" and fails its test, and nothing else on the computer is ended.
# (Sanitizers reserve terabytes, so make sanitize has none.)
limited() {     # FILE PROGRAM: FILE runs PROGRAM with the limit
    printf '#!/bin/sh\nulimit -v %s\nexec "%s" "$@"\n' "$JP10_MEMORY" "$2" > "$1"
    chmod +x "$1"
}
mkdir -p "$OUT/bin"     # (section 13 writes there too, also for make sanitize)
# What a sanitizer finds ends jp10 with status 1, as a mistake in a program does, and many
# tests want just that, or look at the status alone.  So in make sanitize each report goes to
# a file, the status is 99, and a section that leaves a report fails (section_end).  The two
# sanitizers of gcc have their options each.
REPORTS=$ROOT/$OUT/reports
case $JP10 in
    *sanitize*)
        mkdir -p "$REPORTS"
        export ASAN_OPTIONS="${ASAN_OPTIONS:+$ASAN_OPTIONS:}exitcode=99:log_path=$REPORTS/report"
        export UBSAN_OPTIONS="${UBSAN_OPTIONS:+$UBSAN_OPTIONS:}print_stacktrace=1:exitcode=99:log_path=$REPORTS/report" ;;
    *)  limited "$OUT/bin/jp10" "$JP10_ABS"
        JP10=./$OUT/bin/jp10
        JP10_ABS=$PWD/$OUT/bin/jp10
        limited "$OUT/bin/jp10-seed" "$JP10_SEED_ABS"
        JP10_SEED=./$OUT/bin/jp10-seed
        JP10_SEED_ABS=$PWD/$OUT/bin/jp10-seed ;;
esac
# jp10 is self/check.  What it has and the C one has not, and the other way round, is
# in self/allowed.list; make sanitize runs these tests on the C one.
IS_SEED=no CHECK_WITH="build, run, asm, asks and time"
if $JP10 2>&1 | grep -q '^ *This is jp10-seed'; then IS_SEED=yes CHECK_WITH="build, run, asm and asks"; fi

# The tests never write into lib/: its files now, checked at the end.
ls -la --time-style=+%s lib > "$OUT/lib.before"

# --- What keeps a test from passing without having tested anything -----
#
# A section that ran fewer checks than tests/checks.count says fails: its
# list was empty, or a tool wrote nothing.  A tool of the tests that fails,
# or says nothing where it should, is written down here, from any subshell,
# and fails its section.  And a program is removed before it is built, so
# that an old one never runs in its place.
HELPERS="$PWD/$OUT/helpers"
: > "$HELPERS"

# No program in a test runs for ever: one that has gone on for TIME_LIMIT
# seconds, itself and not what it started, is stopped (tests/tools/
# timelimit), and the test it was in fails, with the program's command.  The
# longest take under a minute here.  JP10_TIME_LIMIT changes it, for a slower
# computer.  A broken copy that is stopped was not tested (below).
TIME_LIMIT=${JP10_TIME_LIMIT:-$(q 180 300)}
HUNG="$PWD/$OUT/hung"
HUNG_ENOUGH=3
# (started so that it is no child of this shell: wait must not wait for it)
(tests/tools/timelimit $$ "$TIME_LIMIT" "$HUNG" > /dev/null 2> "$HUNG.err" &)

stands=0                    # checks that skips stood for, beyond one each
section_now=""
section_new=""

# writes TOOL ARGS...: a tool in tests/tools that writes files
writes() {
    "tests/tools/$@" || { echo "tests/tools/$* exited with $?" >> "$HELPERS"; return 1; }
}

# numbers TOOL ARGS...: one that writes files, and prints how many programs,
# cases or values are in them
numbers() {
    numbers_out=$("tests/tools/$@") || echo "tests/tools/$* exited with $?" >> "$HELPERS"
    case $numbers_out in
        ''|0|*[!0-9]*)
            echo "tests/tools/$* said '$numbers_out', not how many it wrote" >> "$HELPERS"
            numbers_out=0 ;;
    esac
    echo "$numbers_out"
}

# count_of NAME: the least that tests/checks.count allows, in this kind of run
count_of() {
    awk -v name="$1" -v quick=$QUICK '$1 == name { print quick ? $2 : $3 }' tests/checks.count
}

# enough NAME COUNT WHAT: a list of files a check goes through is no shorter
# than it should be; one that is longer is named at the end of the run
enough() {
    enough_want=$(count_of "$1")
    if [ -z "$enough_want" ] || [ "$2" -lt "$enough_want" ]; then
        echo "$3: $2, and tests/checks.count has ${enough_want:-no line} for $1" >> "$HELPERS"
    elif [ "$2" -gt "$enough_want" ]; then
        section_new="$section_new $1:$2"
    fi
}

# --- Which sections run, and in which order ----------------------------
#
# Each section is a function, section_1 and so on, and they are called one after
# another at the end of this file.  Never two at once: they use the same names in
# tests/out.
#   JP10_SECTIONS="11 18"   only those, and what they need
#   JP10_FIRST="7 36"       those before the others: the ones a change touches
#   JP10_GO_ON=1            goes on after a section with a failure, and after programs
#                           that hung; otherwise the run stops there, as it cannot
#                           pass any more
# Those that failed last time come before all others.  They are in the git directory
# of this folder, so each worktree has its own; without git nothing is remembered.
# Only ./jp10 itself counts there, and only a run in full takes a section out of it.
FAILED=
if [ -e .git ] && [ "$JP10_GIVEN" = ./jp10 ] && FAILED=$(git rev-parse --git-dir 2> /dev/null); then
    FAILED=$FAILED/jp10-failed-sections
fi
SECTIONS_ALL=$(echo $(sed -n 's/^section_\([0-9][0-9]*\)() {$/\1/p' tests/run_tests.sh))
sections_failed=""
[ -n "$FAILED" ] && [ -f "$FAILED" ] && sections_failed=$(echo $(cat "$FAILED"))
SECTIONS=$(sh tests/order.sh list "$SECTIONS_ALL" "$JP10_SECTIONS" "$sections_failed" "$JP10_FIRST") || exit 2
# (whatever the order, not one is left out)
if [ -z "$SECTIONS" ] || { [ -z "$JP10_SECTIONS" ] \
        && [ "$(printf '%s\n' $SECTIONS | sort -n)" != "$(printf '%s\n' $SECTIONS_ALL | sort -n)" ]; }; then
    echo "run_tests.sh: tests/order.sh gave '$SECTIONS', and the sections are $SECTIONS_ALL"
    exit 1
fi
[ -z "$sections_failed$JP10_FIRST" ] || echo "sections: $SECTIONS (failed last time: ${sections_failed:-none}; JP10_FIRST: ${JP10_FIRST:-none})"

section_remember() {        # failed|passed SECTION
    [ -n "$FAILED" ] || return 0
    [ "$1" = passed ] && { [ $QUICK = 1 ] || [ ! -f "$FAILED" ]; } && return 0
    sh tests/order.sh "$1" "$FAILED" "$2" || echo "note  $FAILED could not be written"
}

section() {     # NUMBER: runs it; false if something in it failed
    section_now=$1
    section_from=$((pass + fail + skipped + stands))
    section_fails=$fail
    section_want=$(count_of "$1")
    section_stops=$(stopped_programs)
    section_$1
    section_end
    if [ $fail -gt $section_fails ]; then
        section_remember failed "$1"
        return 1
    fi
    section_remember passed "$1"
}
section_end() {
    section_ran=$((pass + fail + skipped + stands - section_from))
    [ -f "$HUNG.watched" ] || echo "tests/tools/timelimit did not start $(cat "$HUNG.err")" >> "$HELPERS"
    if [ -s "$HELPERS" ]; then
        bad "section $section_now: every tool of the tests did its work" "$(sort -u "$HELPERS" | head -8 | cut -c1-300)"
        : > "$HELPERS"
    fi
    case $JP10 in *sanitize*)
        [ -d "$REPORTS" ] || { bad "section $section_now: the sanitizers' folder for reports is there" "$REPORTS is gone, so what they found here is lost"; mkdir -p "$REPORTS"; } ;;
    esac
    section_reports=$(find "$REPORTS" -type f -name 'report.*' 2> /dev/null | sort)
    if [ -n "$section_reports" ]; then
        bad "section $section_now: no sanitizer reports anything" "$(echo "$section_reports" | wc -l) reports, in $OUT/reports.seen; the first ones:" \
            "$(echo "$section_reports" | head -3 | while read -r each; do head -25 "$each" | cut -c1-200; done)"
        mkdir -p "$REPORTS.seen"
        echo "$section_reports" | while read -r each; do mv "$each" "$REPORTS.seen/$section_now.${each##*/}"; done
    fi
    if [ -s "$HUNG" ]; then
        bad "section $section_now: every program in it ended"
    fi
    if [ -s "$HUNG.broken" ]; then
        bad "section $section_now: every program of its broken copies ended" "$(head -8 "$HUNG.broken" | cut -c1-300)"
        rm -f "$HUNG.broken"
    fi
    enough_hung && gave_up      # it came from a subshell
    # (a failure in a subshell is not counted here: with JP10_GO_ON=1 it would be lost)
    if [ "$(stopped_programs)" -gt "$section_stops" ] && [ $fail = "$section_fails" ]; then
        bad "section $section_now: every program in its subshells ended" \
            "$(tail -n +$((section_stops + 1)) "$HUNG.all" | head -8 | cut -c1-300)"
    fi
    if [ -z "$section_want" ] || [ "$section_ran" -lt "$section_want" ]; then
        bad "section $section_now ran all of its checks" \
            "it ran $section_ran, and tests/checks.count says ${section_want:-nothing about it}"
    elif [ "$section_ran" -gt "$section_want" ]; then
        section_new="$section_new $section_now:$section_ran"
    fi
    section_now=""
}

# jbuild KIND FILE: jp10 build, plain (normal), with junk in the registers
# (junk, or test) or with --check (check).  A failed build leaves the
# program of the build before it, which must not run in its place.
# FILE, what a build said: without how many notes there are, which is one line and
# the last (section 36).
but_count() { sed '${/^[0-9][0-9]* notes*$/d;}' "$1"; }

jbuild() {
    rm -f "${2%.j10}" 2> /dev/null
    case $1 in
        normal|plain) $JP10 build "$2" ;;
        junk|test)    JP10_TEST_BUILD=1 $JP10 build "$2" ;;
        check)        $JP10 build --check "$2" ;;
        *) echo "jbuild: no kind $1" >> "$HELPERS"; return 1 ;;
    esac
}

# The files wc is compared on (section 12, check_data), and the comparison:
# the system's numbers and ours, for a file.
wc_files=""
for f in *.md src/*.c src/*.h lib/*.j10 tests/*.j10 tests/*/*.j10 tests/*.expected \
         tests/*/*.expected tests/tools/*.c; do
    case $f in later.md|surprise.md) continue ;; esac   # Ted's own, not in git: not counted
    [ -f "$f" ] && wc_files="$wc_files $f"
done
enough wc-files $(echo $wc_files | wc -w) "the files wc is compared on"

# The print and strings programs (section 16); the broken copies run
# them too.
mkdir -p "$OUT/print" "$OUT/str"
print_values=$(numbers printagree "$OUT/print" $PRINT_PROGRAMS)
dec_print_values=$(numbers printagree --decimals "$OUT/print" 10 $DEC_PRINT_VALUES)
str_cases=$(numbers stragree "$OUT/str" $STRINGS_PROGRAMS)

# wc_same FILE: the right numbers and ours, for a file.  Lines and bytes
# from the system's wc; words from tests/tools/words, as older versions of
# GNU wc do not count a word with no printable ASCII byte in it.
wc_same() {
    want="$(LC_ALL=C wc -l < "$1" | tr -d ' ') $(tests/tools/words "$1") $(LC_ALL=C wc -c < "$1" | tr -d ' ')"
    set -- $(./tests/wc "$1")
    [ "$want" = "$1 $2 $3" ]
}


# What a program says on standard error: tests/NAME.stderr, and nothing where there is no such file
stderr_of() { [ -f "tests/$1.stderr" ] && echo "tests/$1.stderr" || echo /dev/null; }

ok() {
    if [ -s "$HUNG" ]; then
        bad "$1"            # something in it was stopped: the reason is added there
        return 0
    fi
    pass=$((pass + 1))
    case $1 in
        *"
"*) printf '%s\n' "pass  $1" | sed '2,$s/^/      /' ;;   # every line after the first indented
        *) echo "pass  $1" ;;
    esac
}

bad() {
    fail=$((fail + 1))
    echo "FAIL  $1"
    shift
    for line in "$@"; do
        printf '%s\n' "$line" | sed 's/^/      /'     # every line of it indented
    done
    if [ -s "$HUNG" ]; then
        mv "$HUNG" "$HUNG.now"
        sed 's/^/      /' "$HUNG.now"
        cat "$HUNG.now" >> "$HUNG.all"
    fi
    enough_hung && gave_up
    return 0
}
# A broken copy is caught by what it does wrong.  One that was stopped at a time
# limit, or had no display, may only have been slow: it was not tested, and that is
# a failure.
broken_copy() {     # DIR: what this shell runs from here on is the broken copy in DIR
    case $1 in /*) JP10_STOPPED="$1/stopped" ;; *) JP10_STOPPED="$ROOT/$1/stopped" ;; esac
    rm -f "$JP10_STOPPED"
    JP10_BROKEN=1
    case $PATH in "$ROOT/$OUT/stops:"*) ;; *) PATH="$ROOT/$OUT/stops:$PATH" ;; esac
    export JP10_STOPPED JP10_BROKEN PATH
}
# (its timeout says so when it stopped a program: not one of ours that only waits)
mkdir -p "$OUT/stops"
cat > "$OUT/stops/timeout" <<EOF
#!/bin/sh
"$(command -v timeout)" "\$@"
status=\$?
case "\$status \$*" in
    "124 -"*|"124 "*" xdotool "*|"124 "*" cat "*) ;;
    "124 "*) echo "stopped by timeout \$*" >> "\$JP10_STOPPED" ;;
esac
exit \$status
EOF
chmod +x "$OUT/stops/timeout"
# in_turn AT_ONCE DIR COMMAND ITEM...: COMMAND with each ITEM, in a shell of its own,
# at most AT_ONCE of them at a time, and the next as soon as one ends.  Each place takes
# the next item not yet taken (mkdir in DIR is the lock), and all have ended when it returns.
in_turn() {
    at_once=$1
    taken=$2
    command=$3
    shift 3
    rm -rf "$taken"
    mkdir -p "$taken"
    place=1
    while [ $place -le $at_once ]; do
        (
            number=0
            for item in "$@"; do
                number=$((number + 1))
                mkdir "$taken/$number" 2> /dev/null || continue
                ("$command" "$item")
            done
        ) &
        place=$((place + 1))
    done
    wait
}
untested() {        # WHAT DIR [ITS_OUTPUT]: says so, and is true, if the copy in DIR was not tested
    if [ -s "$2/stopped" ]; then
        bad "$1 was not tested: it ran past a time limit" "$(head -3 "$2/stopped" | cut -c1-300)"
        return 0
    fi
    [ -n "$3" ] && grep -m1 '^FAIL ' "$3" | grep -q ': Xvfb starts a display of its own (' || return 1
    bad "$1 was not tested: Xvfb did not start" "$(grep -m1 -A3 '^FAIL ' "$3" | tail -n +2)"
}

# After a few, whatever hangs is likely to hang every test after it: the run
# ends there.  (In a subshell only that ends, and then the run at the end of
# the section.)  Not with JP10_GO_ON=1, as in make sanitize, where a program may
# only be slow: each one that is stopped is a failure, and every section runs.
stopped_programs() { if [ -s "$HUNG.all" ]; then wc -l < "$HUNG.all"; else echo 0; fi; }
enough_hung() { [ "$JP10_GO_ON" != 1 ] && [ "$(stopped_programs)" -ge $HUNG_ENOUGH ]; }
gave_up() {
    section_remember failed "$section_now"
    echo
    echo "$HUNG_ENOUGH programs hung, so the tests stop here:"
    cat "$HUNG.all"
    echo "$pass passed, $fail failed, $skipped skipped, and the rest did not run"
    exit 1
}

# skip WHAT NEEDS: a part that cannot run here, and what it needs.  It is
# counted, and listed at the end; with JP10_NO_SKIP=1 it is a failure.
skipped=0
skip_list=""

# As root every file and folder can be read, whatever its permissions, so a
# test of one that cannot be is skipped, with this need.
ROOT_USER=no
[ "$(id -u)" = 0 ] && ROOT_USER=yes
NEED_USER="a user other than root, who can read everything"
skip() {    # WHAT NEEDS [CHECKS]: how many checks it stands for, 1 if not said
    stands=$((stands + ${3:-1} - 1))
    if [ "$JP10_NO_SKIP" = 1 ]; then
        bad "$1: it would be skipped, and JP10_NO_SKIP is set" "it needs $2"
        return
    fi
    skipped=$((skipped + 1))
    echo "skip  $1 (it needs $2)"
    skip_list="$skip_list
  - $1
      it needs $2"
}

# The checks that jp10-seed cannot run, and why: SECTION CHECK: REASON.  Any other check that
# is missing with it fails its section, as with jp10.
SEED_LACKS="13 an unknown command: jp10-seed refuses it too, but with a usage text of its own
13 build jp10 time with CHLD ignored: jp10-seed has no command time"
seed_lacked="
"                               # those met so far, one a line

# seed_lacks CHECK: stands for a check of that list, once, and only with jp10-seed.  It is
# no skip, as there is nothing to install that could run it.
seed_lacks() {
    why_not=$(printf '%s\n' "$SEED_LACKS" | awk -v start="$section_now $1: " 'index($0, start) == 1 { print substr($0, length(start) + 1) }')
    if [ $IS_SEED = no ]; then
        bad "$1: jp10 runs this check"
    elif [ -z "$why_not" ]; then
        bad "$1: this check is not on the list of those that jp10-seed cannot run"
    elif case $seed_lacked in *"
$section_now $1
"*) true ;; *) false ;; esac; then
        bad "$1: jp10-seed lacks this check once, and not twice"
    else
        seed_lacked="$seed_lacked$section_now $1
"
        stands=$((stands + 1))
        echo "note  not run, $1: $why_not"
    fi
}

# gdb_shows TEXT DESCRIPTION: the gdb session printed this line.
gdb_shows() {
    if grep -qF -- "$1" "$OUT/gdb.out"; then
        ok "gdb: $2"
    else
        bad "gdb: $2" "expected to see: $1" "gdb printed:" "$(cat "$OUT/gdb.out")"
    fi
}

# command_error DESCRIPTION STATUS EXPECTED -- COMMAND...
command_error() {
    what=$1
    want_status=$2
    want=$3
    shift 4
    "$@" > "$OUT/stdout" 2> "$OUT/stderr"
    status=$?
    if [ "$status" -ne "$want_status" ]; then
        bad "$what" "exited with $status, not $want_status"
    elif [ "$(cat "$OUT/stderr")" != "$want" ]; then
        bad "$what" "expected:" "$want" "got:" "$(cat "$OUT/stderr")"
    else
        ok "$what"
    fi
}

regs_has() {    # NAME COMMAND... : the output holds the line in $want
    name=$1
    shift
    "$@" > "$OUT/regs1.out" 2>&1
    if grep -qxF "$want" "$OUT/regs1.out"; then
        ok "jp10 regs: $name"
    else
        bad "jp10 regs: $name" "wanted the line: $want
got: $(head -5 "$OUT/regs1.out")"
    fi
}
# have COMMAND: is it installed?
have() { command -v "$1" > /dev/null 2>&1; }

# What to install, for the messages.
NEED_GDB="gdb (Debian and Ubuntu: apt install gdb; Fedora: dnf install gdb)"
NEED_PERF="perf, and leave to count with it (Debian: apt install linux-perf; Ubuntu: linux-tools-generic; /proc/sys/kernel/perf_event_paranoid at most 2)"
NEED_PKG="pkg-config (Debian and Ubuntu: apt install pkg-config; Fedora: dnf install pkgconf)"
HAVE_GDB=no
have gdb && HAVE_GDB=yes
HAVE_PKG=no
have pkg-config && HAVE_PKG=yes

# ------------------------------------------------------------------
# 1. Programs that run
# ------------------------------------------------------------------
section_1() {

# run_program NAME STATUS: build tests/NAME.j10, run it, and compare its
# output with tests/NAME.expected, byte for byte.
run_program() {
    name=$1
    want=$2

    if ! jbuild normal "tests/$name.j10" 2> "$OUT/$name.err"; then
        bad "$name builds" "$(cat "$OUT/$name.err")"
        return
    fi
    "./tests/$name" > "$OUT/$name.out" 2> "$OUT/$name.stderr"
    status=$?
    if [ "$status" -ne "$want" ]; then
        bad "$name exits with $want" "it exited with $status" "$(cat "$OUT/$name.stderr")"
    elif ! cmp -s "$OUT/$name.out" "tests/$name.expected"; then
        bad "$name prints the expected bytes" "$(diff "tests/$name.expected" "$OUT/$name.out")"
    elif ! cmp -s "$OUT/$name.stderr" "$(stderr_of $name)"; then
        bad "$name writes the expected bytes to standard error" "$(diff "$(stderr_of $name)" "$OUT/$name.stderr")"
    else
        ok "$name prints the expected bytes and exits with $want"
    fi
}

run_program hello 0
run_program text 7
run_program escapes 255
run_program sum 0
run_program flow 0
run_program names 0
run_program calls 0
run_program returncall 0     # return f(x)

# return f(x) is mov f(x), r and then return r: in tests/returncall.j10 each
# function f has an f2 written the long way, and the two must be the same
# instructions.
$JP10 asm tests/returncall.j10 > "$OUT/returncall.lst"
awk '/^ *[0-9]+  function /{ f = $3; has[f] = 1; order[++n] = f; next }
     /^ *[0-9]+  / || f == "" || NF == 0 { next }
     { b = f; sub(/2$/, "", b); gsub(f, b); text[f] = text[f] $0 "\n" }
     END { for (i = 1; i <= n; i++) { f = order[i]
             if (!((f "2") in has)) continue
             pairs++
             if (text[f] != text[f "2"]) print f " is not as " f "2:\n" text[f] "but\n" text[f "2"] }
           print pairs + 0 " pairs" }' "$OUT/returncall.lst" > "$OUT/returncall.pairs"
if [ "$(cat "$OUT/returncall.pairs")" = "10 pairs" ]; then
    ok "return f(x) gives the same instructions as mov f(x), r and return r (10 pairs of functions)"
else
    bad "return f(x) gives the same instructions as mov f(x), r and return r" "$(cat "$OUT/returncall.pairs")"
fi
run_program system 0
run_program preserve 0
run_program restores 0
run_program asm_block 35
run_program pointers 0
run_program libnames 0
run_program greet 0
run_program never 3
run_program arrays 0
run_program divvia 0         # division with via: a second scratch register
run_program scratchadvice 0  # each way out of a line that borrows r11, as the message says
run_program valueadvice 0    # what "NAME has no value here when ..." advises, each piece of it followed
run_program ucomisdreads 0   # ucomisd only reads its second value
run_program signas 0         # an argument of the other sign, with as
run_program shiftindex 0     # a shift with its index in rcx, read before cl (third round)
run_program printbytes 0

# cat (chapter 12) copies files of every size byte for byte, and a long
# pipe, in the normal build, the test build and the --check build.
# tests/tools/bytes writes the files.
cat_build() {
    jbuild $1 tests/cat.j10
}
for kind in normal junk check; do
    if ! cat_build $kind 2> "$OUT/cat.err"; then
        bad "cat builds ($kind)" "$(cat "$OUT/cat.err")"
        continue
    fi
    failed=""
    for size in 0 1 65535 65536 65537 3000017; do
        rm -f "$OUT/cat.in"
        writes bytes "$OUT/cat.in" $size $size
        if ! ./tests/cat "$OUT/cat.in" > "$OUT/cat.out" || ! cmp -s "$OUT/cat.in" "$OUT/cat.out"; then
            failed="$failed $size"
        fi
    done
    if [ -z "$failed" ]; then
        ok "cat copies files of 0, 1, 65535, 65536, 65537 and 3000017 bytes exactly ($kind build)"
    else
        bad "cat copies files exactly ($kind build)" "wrong for sizes:$failed"
    fi

    writes bytes "$OUT/pipe.want" 20000000 7
    writes bytes - 20000000 7 | ./tests/cat > "$OUT/pipe.out"
    if cmp -s "$OUT/pipe.want" "$OUT/pipe.out"; then
        ok "cat copies a 20 MB pipe from standard input exactly ($kind build)"
    else
        bad "cat copies a long pipe ($kind build)" "the output differs"
    fi
    rm -f "$OUT/pipe.want" "$OUT/pipe.out" "$OUT/cat.in" "$OUT/cat.out"
done

./tests/cat tests/no-such-file > "$OUT/cat.out" 2> "$OUT/cat.err"
status=$?
if [ "$status" -eq 1 ] && [ ! -s "$OUT/cat.out" ] \
   && [ "$(cat "$OUT/cat.err")" = "cat: cannot open file" ]; then
    ok "cat on a missing file prints its message and exits with 1"
else
    bad "cat on a missing file" "status $status, stderr: $(cat "$OUT/cat.err")"
fi
./tests/cat tests/cat.j10 > /dev/full
status=$?
if [ "$status" -eq 1 ]; then
    ok "cat writing to /dev/full exits with 1"
else
    bad "cat writing to /dev/full exits with 1" "it exited with $status"
fi

# items (chapter 4's sample of an odd-sized struct): exits 0 when it
# counts 5 done items, in every build.
for kind in normal junk check; do
    jbuild $kind tests/items.j10 2> "$OUT/items.err"
    ./tests/items
    status=$?
    if [ "$status" -eq 0 ]; then
        ok "items counts 5 done items ($kind build)"
    else
        bad "items counts 5 done items ($kind build)" "it exited with $status" \
            "$(cat "$OUT/items.err")"
    fi
done
}       # section 1

# ------------------------------------------------------------------
# 2. jp10 run and jp10 asm
# ------------------------------------------------------------------
section_2() {

$JP10 run tests/hello.j10 > "$OUT/run.out"
status=$?
if [ "$status" -eq 0 ] && cmp -s "$OUT/run.out" tests/hello.expected; then
    ok "jp10 run prints Hello World and passes on status 0"
else
    bad "jp10 run" "status $status, output: $(cat "$OUT/run.out")"
fi

# jp10 run passes on the arguments after the file, each as it is.
cp tests/cat.j10 "$OUT/it's.txt"
$JP10 run tests/cat.j10 "$OUT/it's.txt" > "$OUT/run.out"
status=$?
if [ "$status" -eq 0 ] && cmp -s "$OUT/run.out" tests/cat.j10; then
    ok "jp10 run passes its arguments on to the program"
else
    bad "jp10 run passes its arguments on to the program" "status $status"
fi

$JP10 run tests/text.j10 > /dev/null
status=$?
if [ "$status" -eq 7 ]; then
    ok "jp10 run passes on the program's exit status"
else
    bad "jp10 run passes on the program's exit status" "wanted 7, got $status"
fi

# An asm block's lines go out as written, with their comments removed
# but a # in a string or a character constant kept.
$JP10 asm tests/asm_block.j10 > "$OUT/asm_block.lst"
if grep -qx "                movl \$'#, %edi" "$OUT/asm_block.lst" \
   && grep -qx '                .ascii "#not a comment"' "$OUT/asm_block.lst" \
   && grep -qx "                jmp 1f" "$OUT/asm_block.lst"; then
    ok "jp10 asm shows an asm block's lines without their comments"
else
    bad "jp10 asm shows an asm block's lines without their comments" "$(cat "$OUT/asm_block.lst")"
fi

$JP10 asm tests/hello.j10 > "$OUT/hello.asm"
if cmp -s "$OUT/hello.asm" tests/hello.asm.expected; then
    ok "jp10 asm shows hello as expected"
else
    bad "jp10 asm shows hello as expected" "$(diff tests/hello.asm.expected "$OUT/hello.asm")"
fi
if check_listing "$JP10_ABS"; then
    ok "jp10 asm has every line of the .s file once, in its order under each source line, and $listing_time"
else
    bad "jp10 asm: the order of its lines, or its time" "$why"
fi
if check_listing "$JP10_SEED_ABS"; then
    ok "jp10-seed asm has every line of the .s file once, in its order under each source line, and $listing_time"
else
    bad "jp10-seed asm: the order of its lines, or its time" "$why"
fi
}       # section 2

# ------------------------------------------------------------------
# 3. gdb
# ------------------------------------------------------------------
section_3() {

if [ $HAVE_GDB = no ]; then
    skip "gdb: source lines, stepping and the call stack (section 3)" "$NEED_GDB" 29
else
# -nx: ignore any personal .gdbinit, so the test sees plain gdb.
gdb -q -nx -batch -x tests/hello.gdb tests/hello > "$OUT/gdb.out" 2>&1

tab=$(printf '\t')
gdb_shows "Breakpoint 1, start () at tests/hello.j10:8" "the breakpoint stops on the write line"
gdb_shows "8${tab}    mov ask write(1, \"Hello World\\n\"), _" "it shows the write line of the source"
gdb_shows "9${tab}    call exit(0)" "next stops on the exit line"
gdb_shows "#0  start () at tests/hello.j10:9" "the call stack shows the source line"
gdb_shows "Current source file is tests/hello.j10" "the source file is hello.j10"
if grep -q 'hello\.s' "$OUT/gdb.out"; then
    bad "gdb never mentions the .s file" "$(grep 'hello\.s' "$OUT/gdb.out")"
else
    ok "gdb never mentions the .s file"
fi

# sum: stop on the first line of the loop, step through it with next,
# and come back to the first line from the jump at the bottom.
gdb -q -nx -batch -x tests/sum.gdb tests/sum > "$OUT/gdb.out" 2>&1
gdb_shows "Breakpoint 1, start () at tests/sum.j10:15" "sum stops on the first line of its loop"
gdb_shows "16${tab}        inc n" "next goes to inc n"
gdb_shows "17${tab}        cmp LAST, n" "next goes to cmp LAST, n"
gdb_shows "18${tab}    } jle" "next goes to the jump at the bottom of the loop"
if [ "$(grep -c "Breakpoint 1, start () at tests/sum.j10:15" "$OUT/gdb.out")" -eq 2 ]; then
    ok "gdb: next from the bottom goes back to the first line of the loop"
else
    bad "gdb: next from the bottom goes back to the first line of the loop" "$(cat "$OUT/gdb.out")"
fi
gdb_shows '$1 = 2' "n is 2 after one time round"

# steps: if, else, a nested loop and fit, where several labels share a
# line.  next must stop on exactly the lines in tests/steps.lines.
if jbuild normal tests/steps.j10 2> "$OUT/steps.err"; then
    gdb -q -nx -batch -x tests/steps.gdb tests/steps > "$OUT/gdb.out" 2>&1
    : > "$OUT/steps.got"
    while IFS= read -r line; do
        case "$line" in
            [0-9]*"${tab}"*) echo "${line%%"${tab}"*}" >> "$OUT/steps.got" ;;
        esac
    done < "$OUT/gdb.out"
    if cmp -s "$OUT/steps.got" tests/steps.lines; then
        ok "gdb: next through if, else, a nested loop and fit stops on the right lines"
    else
        bad "gdb: next through if, else, a nested loop and fit" \
            "$(diff tests/steps.lines "$OUT/steps.got")"
    fi
else
    bad "steps builds" "$(cat "$OUT/steps.err")"
fi

# calls: stop inside fact when n is 17, three calls deep, and show the
# call stack back to start, on the right source lines.
gdb -q -nx -batch -x tests/calls.gdb tests/calls > "$OUT/gdb.out" 2>&1
gdb_shows "Breakpoint 1, fact () at tests/calls.j10:31" "calls stops inside fact"
gdb_shows "#0  fact () at tests/calls.j10:31" "the call stack starts in fact, on line 31"
if [ "$(grep -c "in fact () at tests/calls.j10:32" "$OUT/gdb.out")" -eq 3 ]; then
    ok "gdb: three more frames of fact, each at its call on line 32"
else
    bad "gdb: three more frames of fact, each at its call on line 32" "$(cat "$OUT/gdb.out")"
fi
gdb_shows "in start () at tests/calls.j10:44" "the call stack ends in start, at its call on line 44"

# cat: step from start into copy and back out, on the source lines.
if jbuild normal tests/cat.j10 2> "$OUT/cat.err"; then
    gdb -q -nx -batch -x tests/cat.gdb tests/cat > "$OUT/gdb.out" 2>&1
    gdb_shows "Breakpoint 1, start () at tests/cat.j10:39" "cat stops at the start of start"
    gdb_shows "46${tab}        mov ask open(argv[1], O_RDONLY), fd" "next goes to the open of the file named"
    gdb_shows "53${tab}    mov copy(fd), result" "next goes to the call of copy"
    gdb_shows "copy () at tests/cat.j10:25" "step goes into copy, to its first line"
    gdb_shows "in start () at tests/cat.j10:53" "the call stack shows start at its call of copy"
    gdb_shows "30${tab}            mov ask write(1, at, left), sent" "next goes through copy into its inner loop"
    gdb_shows "start () at tests/cat.j10:54" "finish comes back to start, after the call"
    gdb_shows "56${tab}    call exit(0)" "next goes on to the exit"
else
    bad "cat builds for gdb" "$(cat "$OUT/cat.err")"
fi

# greet: step from start into print_text, in the print library, and see
# the library's own source line, then come back to the print line.
if jbuild normal tests/greet.j10 2> "$OUT/greet.err"; then
    gdb -q -nx -batch -x tests/greet.gdb tests/greet > "$OUT/gdb.out" 2>&1
    gdb_shows "13${tab}    call print(\"n is \", n, \"\\n\")" "next goes to the print line"
    gdb_shows "lib/print.j10:" "step goes into the print library's own file"
    gdb_shows "${tab}    lea out, o" "gdb shows the library's source line"
    gdb_shows "in start () at tests/greet.j10:13" "the call stack shows start at its print line"
else
    bad "greet builds" "$(cat "$OUT/greet.err")"
fi
fi      # gdb
}       # section 3

# ------------------------------------------------------------------
# 4. Each kind of line becomes the assembly chapter 4 says
# ------------------------------------------------------------------
section_4() {

# The lines of tests/forms/*.j10 carry the expected assembly in #=
# comments, written by hand from the tables of chapter 4.
for src in tests/forms/*.j10; do
    short=${src#tests/}
    if ! $JP10 asm "$src" > "$OUT/forms.lst" 2> "$OUT/forms.err"; then
        bad "$short" "$(cat "$OUT/forms.err")"
    elif tests/tools/formcheck "$src" "$OUT/forms.lst" > "$OUT/forms.out" && grep -q '^[1-9][0-9]* marked' "$OUT/forms.out"; then
        ok "$short: every marked line as chapter 4 says ($(cut -d' ' -f1 "$OUT/forms.out"))"
    else
        bad "$short" "$(cat "$OUT/forms.out")"
    fi
done
}       # section 4

# Starting values for structs, and for one reads *u8 (tests/values).
# The assembly of FILE.j10 there: what as is given, and nothing left out.
values_assembly() {     # JP10 NAME
    mkdir -p "$OUT/values/bin"
    rm -f "$OUT/values/$2.s"        # (the one written by hand, in a copy of tests/values)
    printf '#!/bin/sh\nfor a; do case $a in *.s) cp "$a" "$VALUES_S" ;; esac; done\nexec %s "$@"\n' \
        "$(command -v as)" > "$OUT/values/bin/as"
    chmod +x "$OUT/values/bin/as"
    VALUES_S="$OUT/values/$2.s" PATH="$(pwd)/$OUT/values/bin:$PATH" $1 build "$OUT/values/$2.j10" \
        2> "$OUT/values/err" || { why="tests/values/$2.j10 does not build: $(head -1 "$OUT/values/err")"; return 1; }
}

values_start() { rm -rf "$OUT/values"; mkdir -p "$OUT/values"; cp tests/values/* "$OUT/values/"; }

# Two programs whose data was written by hand: the example of the paper
# docs/papers/struct-values.md, and one with everything out of order.
check_values_lines() {      # JP10
    values_start
    values_assembly "$1" paper && values_assembly "$1" order || return 1
    awk '$1 == ".data" { on = 1; next } $1 == ".section" { exit } on' "$OUT/values/paper.s" \
        | cmp -s - tests/values/paper.s || { why="the data of tests/values/paper.j10 is not that of paper.s"; return 1; }
    awk '$1 == ".data" { on = 1; next } $1 == ".section" { next } $1 == ".text" { exit } on' "$OUT/values/order.s" \
        | cmp -s - tests/values/order.s || { why="the data of tests/values/order.j10 is not that of order.s"; return 1; }
}

# Every sort of value, read back, with a library and in a program that uses C.
check_values_runs() {       # JP10
    values_start
    for how in build "build --check" test "test --check"; do
        for name in values cvalues; do
            case $how in
                build*) $1 $how "$OUT/values/$name.j10" ;;
                *)      JP10_TEST_BUILD=1 $1 build ${how#test} "$OUT/values/$name.j10" ;;
            esac 2> "$OUT/values/err" || { why="tests/values/$name.j10 does not build ($how)"; return 1; }
            "$OUT/values/$name" > "$OUT/values/out" 2>&1 && cmp -s "$OUT/values/out" "tests/values/$name.expected" \
                || { why="tests/values/$name.j10 prints something else ($how)"; return 1; }
        done
    done
    # A text a value holds is in the program, and one with only its length used is not.
    values_assembly "$1" values || return 1
    [ "$(grep -c '^lone:$\|^valueslib.mine:$' "$OUT/values/values.s")" = 2 ] && ! grep -q '^length:$' "$OUT/values/values.s" \
        || { why="tests/values/values.j10 has other texts in it"; return 1; }
}

# Random structs in each other, not lined up, with some fields left out and the
# rest in any order, against the same values in C.
check_values_random() {     # JP10 [SEEDS]
    values_start
    compared=0
    for seed in $(seq 1 "${2:-5}"); do
        awk -v seed="$seed" -v jp="$OUT/values/rnd.j10" -v c="$OUT/values/rnd.c" -f tests/values/random.awk
        values_assembly "$1" rnd || { why="random structs $seed do not build"; return 1; }
        as "$OUT/values/rnd.s" -o "$OUT/values/rnd.o" 2> "$OUT/values/err" \
            && objcopy --wildcard --globalize-symbol 'v[0-9]*' "$OUT/values/rnd.o" \
            && gcc -w -no-pie "$OUT/values/rnd.c" "$OUT/values/rnd.o" -o "$OUT/values/rndc" 2> "$OUT/values/err" \
            && "$OUT/values/rndc" > "$OUT/values/out" || { why="random structs $seed are not as in C"; return 1; }
        compared=$((compared + $(sed -n '$s/ .*//p' "$OUT/values/out")))
    done
    [ $compared -ge $((20 * ${2:-5})) ] || { why="only $compared values of random structs were compared"; return 1; }
}

# jp10 names lists the names in braces, never those of fields; for jp10 users a
# field is no use of a name, but its value and its type are.
check_values_names() {      # JP10
    values_start
    cat > "$OUT/values/names.j10" << 'END'
program names
use sizes

struct  Own { size: i64, more: i64 }

data    a : Own = { size = 1,
                    more = size }
        b : Item = { size = 2 }
        c : *Item = 0
        d : i64[2] = { 1, gone }
        e : Own = { more = nope }
        f : reads *u8 = lost
END
    printf '\nfunctions\n    start()\n\ncode\nfunction start {\n    if a.size = size { call exit(0) }\n    call exit(1)\n}\n' \
        >> "$OUT/values/names.j10"
    printf 'library sizes\n\nconst   public size = 3\n\nstruct  public Item { size: i64, more: i64 }\n\ndata    public top : Item = { size = 1 }\n' \
        > "$OUT/values/sizes.j10"
    got=$($1 names "$OUT/values/names.j10" | sed 's/.*:\([0-9]*\): /\1 /' | grep 'gone\|nope\|lost\|more' | tr '\n' ' ')
    [ "$got" = "10 gone 11 nope 12 lost " ] || { why="jp10 names of values in braces: $got"; return 1; }
    got=$($1 users size "$OUT/values" | grep -o 'names\.j10:[0-9]*' | sort -u | tr '\n' ' ')
    [ "$got" = "names.j10:19 names.j10:7 " ] || { why="jp10 users of a constant and fields of its name: $got"; return 1; }
    got=$($1 users Item "$OUT/values" | grep -o 'names\.j10:[0-9]*' | sort -u | tr '\n' ' ')
    [ "$got" = "names.j10:8 names.j10:9 " ] || { why="jp10 users of a struct with starting values: $got"; return 1; }
    sed -i 's/struct  public/struct /' "$OUT/values/sizes.j10"
    $1 check "$OUT/values/names.j10" 2>&1 | grep -q 'uses the struct Item, which is private' \
        || { why="a public variable of a private struct is taken"; return 1; }
}

# Braces count with blocks and sums.
check_values_deep() {       # JP10
    values_start
    for n in 1000 5000 5001 100000; do
        awk -v n=$n 'BEGIN {
            printf "program deep\ndata    d : i64[1] = "
            for (i = 0; i < n; i++) printf "{ "
            printf "9"
            for (i = 0; i < n; i++) printf " }"
            print "\nfunctions\n    start()\ncode\nfunction start {\n    call exit(0)\n}" }' > "$OUT/values/deep.j10"
        want="d[0] is i64, so it has one starting value, not braces"
        [ $n -le 5000 ] || want="this is nested more than 5000 deep"
        got=$( (ulimit -S -s 8192; $1 check "$OUT/values/deep.j10") 2>&1)
        status=$?
        [ $status = 1 ] && [ "$(echo "$got" | sed -n '1s/.*: error: //p')" = "$want" ] \
            || { why="$n braces in each other: status $status, $(echo "$got" | head -1 | cut -c1-100)"; return 1; }
    done
}

check_values() {            # JP10
    check_values_lines "$1" && check_values_runs "$1" && check_values_random "$1" \
        && check_values_names "$1" && check_values_deep "$1"
}

# trap (2.0): the programs are in tests/trap.
trap_start() { rm -rf "$OUT/trap"; mkdir -p "$OUT/trap"; cp tests/trap/*.j10 "$OUT/trap/"; }

# Its lines are as written by hand in tests/forms/trap.j10, and the function of
# docs/papers/trap.md is as in the paper.
check_trap_lines() {        # JP10
    trap_start
    $1 asm tests/forms/trap.j10 > "$OUT/trap/forms.lst" 2>&1 \
        || { why="tests/forms/trap.j10 does not build: $(head -1 "$OUT/trap/forms.lst")"; return 1; }
    tests/tools/formcheck tests/forms/trap.j10 "$OUT/trap/forms.lst" > "$OUT/trap/out" \
        || { why="tests/forms/trap.j10 is not as marked: $(sed -n '1,3p' "$OUT/trap/out" | tr '\n' ' ')"; return 1; }
    $1 asm "$OUT/trap/paper.j10" 2>&1 | sed -n '/^ *[a-z.]*small:/,/cfi_endproc/p' | sed 's/^ *[0-9][0-9]*  .*//; s/^ *//; s/  */ /g; /^$/d; /^\.cfi_undefined/d' \
        > "$OUT/trap/paper.got"
    cmp -s "$OUT/trap/paper.got" tests/trap/paper.s \
        || { why="the function of the paper: $(diff tests/trap/paper.s "$OUT/trap/paper.got" | head -4 | tr '\n' ' ')"; return 1; }
}

# trap_ends PROGRAM STATUS PRINTED [ARGUMENT...]: how it ends, and what it wrote
trap_ends() {
    trap_program=$1 trap_status=$2 trap_text=$3
    shift 3
    # (a shell of its own, as the shell says "Illegal instruction" itself)
    sh -c 'ulimit -c 0; exec "$@" > "$0.out" 2> "$0.err"' "$OUT/trap/run" $trap_with "$trap_program" "$@" 2> /dev/null
    trap_got=$?
    printf "$trap_text" > "$OUT/trap/run.want"
    [ $trap_got = "$trap_status" ] || { why="${trap_program##*/} $* ($how) ended with $trap_got, not $trap_status"; return 1; }
    cmp -s "$OUT/trap/run.out" "$OUT/trap/run.want" || { why="${trap_program##*/} $* ($how) printed something else"; return 1; }
    [ ! -s "$OUT/trap/run.err" ] || { why="${trap_program##*/} $* ($how) wrote $(head -1 "$OUT/trap/run.err")"; return 1; }
}

# Wherever it stands, the program ends there with SIGILL and says nothing, and
# with a good value it goes past: in every build, and with SIGILL ignored.
check_trap_runs() {         # JP10
    trap_start
    trap_with=
    for how in build "build --check" test "test --check"; do
        for name in trap ctrap unproved; do
            case $how in
                build*) $1 $how "$OUT/trap/$name.j10" ;;
                *)      JP10_TEST_BUILD=1 $1 build ${how#test} "$OUT/trap/$name.j10" ;;
            esac 2> "$OUT/trap/err" || { why="tests/trap/$name.j10 does not build ($how): $(head -1 "$OUT/trap/err")"; return 1; }
        done
        for one in 'f:5\n' 'o:7\n' 'i:5\n' 'e:50\n' 'p:5\n' 'w:5\n' 'l:3\n' s:; do
            trap_ends "$OUT/trap/trap" 132 "before ${one%:*}\n" ${one%:*} || return 1
            trap_ends "$OUT/trap/trap" 0 "before ${one%:*}\n${one#*:}" ${one%:*} good || return 1
        done
        trap_ends "$OUT/trap/ctrap" 132 "before\n" trap || return 1
        trap_ends "$OUT/trap/ctrap" 0 "before\n5\n" || return 1
        # nothing is concluded from it: the index after it has its test
        case $how in *--check)
            "$OUT/trap/unproved" 2> "$OUT/trap/err"
            [ $? = 101 ] || { why="after if n > 3 { trap }, --check does not test an index of n"; return 1; } ;;
        esac
    done
    how="SIGILL ignored"
    trap_with="env --ignore-signal=ILL"
    env --ignore-signal=ILL true 2> /dev/null || trap_with=
    trap_ends "$OUT/trap/trap" 132 "before f\n" f || return 1
    $1 run "$OUT/trap/trap.j10" f > "$OUT/trap/run.out" 2> "$OUT/trap/err"
    trap_got=$?
    [ $trap_got = 132 ] || { why="jp10 run of a trap gives $trap_got, not 132"; return 1; }
}

# The path ends at a trap.  What it touches on the way has to be listed, but
# for registers, and nothing else is asked of it.
check_trap_paths() {        # JP10
    trap_start
    $1 check "$OUT/trap/ends.j10" > "$OUT/trap/out" 2>&1 && [ ! -s "$OUT/trap/out" ] \
        || { why="tests/trap/ends.j10: $(head -1 "$OUT/trap/out")"; return 1; }
    for one in tests/errors/*_trap_*.j10 tests/errors/check_ud2_*.j10 tests/warnings/after_trap.j10; do
        $1 check "$one" > /dev/null 2> "$OUT/trap/err"
        cmp -s "$OUT/trap/err" "${one%.j10}.expected" || { why="$one gives another message"; return 1; }
    done
    # In an asm block ud2 is as any instruction, and a trap ends the path there.
    printf 'program raw\n\nfunctions\n    start()\n\ncode\nfunction start {\n    asm {\n        ud2\n    }\n    trap\n}\n' > "$OUT/trap/raw.j10"
    $1 build "$OUT/trap/raw.j10" 2> "$OUT/trap/err" || { why="ud2 in an asm block: $(head -1 "$OUT/trap/err")"; return 1; }
    # jp10 regs: after it there is no state, and jp10 header gives the words a _
    $1 regs tests/warnings/after_trap.j10 14 2> /dev/null | grep -qx never || { why="jp10 regs has a state after a trap"; return 1; }
    echo 'struct S { int trap; int ud2; };' > "$OUT/trap/words.h"
    [ "$($1 header words "$(pwd)/$OUT/trap/words.h" 2>&1 | grep -c '^ *trap_: i32,$\|^ *ud2_: i32$')" = 2 ] \
        || { why="jp10 header writes a field named trap or ud2 as it is"; return 1; }
}

check_trap() {              # JP10
    check_trap_lines "$1" && check_trap_runs "$1" && check_trap_paths "$1"
}

# else if (2.0): the programs are in tests/elseif.  An as that keeps the .s:
elseif_start() {
    rm -rf "$OUT/elseif"
    mkdir -p "$OUT/elseif/bin" "$OUT/elseif/short" "$OUT/elseif/long" "$OUT/elseif/one"
    cp tests/elseif/*.j10 "$OUT/elseif/"
    printf '#!/bin/sh\nfor a; do case $a in *.s) cp "$a" "$ELSEIF_S" ;; esac; done\nexec %s "$@"\n' \
        "$(command -v as)" > "$OUT/elseif/bin/as"
    chmod +x "$OUT/elseif/bin/as"
}

# One build, whose .s is $OUT/elseif/got.s
elseif_build() {            # JP10 HOW FILE
    elseif_flag='' elseif_junk=0
    case $2 in *--check) elseif_flag=--check ;; esac
    case $2 in test*) elseif_junk=1 ;; esac
    rm -f "$OUT/elseif/got.s"
    ELSEIF_S="$OUT/elseif/got.s" PATH="$(pwd)/$OUT/elseif/bin:$PATH" JP10_TEST_BUILD=$elseif_junk \
        $1 build $elseif_flag "$3" > /dev/null 2> "$OUT/elseif/err"
}

# Random programs of chains, with else if and with else { if } on the same lines:
# the .s, the program and the map are the same to the byte, in all four builds.
# And both get the warning where tests/elseif/random.awk says, and nowhere else.
check_elseif_ways() {       # JP10 [SEEDS [SEEDS FOR THE WARNING ALONE]]
    elseif_start
    elseif_warned=0
    e=$OUT/elseif
    for seed in $(seq 1 "${3:-40}"); do
        awk -v seed="$seed" -v short="$e/short/p.j10" -v long="$e/long/p.j10" -f tests/elseif/random.awk > "$e/want"
        elseif_warned=$((elseif_warned + $(wc -l < "$e/want")))
        for way in short long; do
            $1 check "$e/$way/p.j10" > "$e/said" 2>&1 \
                || { why="else ifs $seed ($way) do not check: $(grep -m1 error "$e/said")"; return 1; }
            sed -n 's/^.*p\.j10:\([0-9]*\): warning: \([0-9]*\) branches here compare \(.*\) with a constant, only to set \(.*\)$/\1 \2 \3 \4/p' \
                "$e/said" | cmp -s - "$e/want" || { why="else ifs $seed ($way) have the warning elsewhere: $(grep -c branches "$e/said"), not $(wc -l < "$e/want")"; return 1; }
        done
        [ "$seed" -le "${2:-4}" ] || continue
        for how in build "build --check" test "test --check"; do
            for way in long short; do
                cp "$e/$way/p.j10" "$e/one/p.j10"       # (in one folder, as its path is in the program)
                rm -f "$e/one/p" "$e/one/p.jplmap"
                elseif_build "$1" "$how" "$e/one/p.j10"
                mv "$e/one/p" "$e/got.s" "$e/$way/" && grep -v '^file 1 ' "$e/one/p.jplmap" > "$e/$way/map" \
                    || { why="else ifs $seed ($way, $how) do not build"; return 1; }
            done
            for each in got.s p map; do
                cmp -s "$e/short/$each" "$e/long/$each" \
                    || { why="else ifs $seed ($how): $each is not the same as with else { if }"; return 1; }
            done
        done
    done
    [ $elseif_warned -ge $((${3:-40} / 2)) ] || { why="only $elseif_warned chains should have the warning"; return 1; }
}

# Every branch is taken, the last else, and none, in all four builds; and the
# function of docs/papers/else-if.md is as in the paper.
check_elseif_runs() {       # JP10
    elseif_start
    for how in build "build --check" test "test --check"; do
        elseif_build "$1" "$how" "$OUT/elseif/elseif.j10" \
            || { why="tests/elseif/elseif.j10 does not build ($how): $(head -1 "$OUT/elseif/err")"; return 1; }
        "$OUT/elseif/elseif" > "$OUT/elseif/out" 2>&1 && cmp -s "$OUT/elseif/out" tests/elseif/elseif.expected \
            || { why="tests/elseif/elseif.j10 prints something else ($how)"; return 1; }
    done
    elseif_build "$1" build "$OUT/elseif/paper.j10" \
        || { why="tests/elseif/paper.j10 does not build: $(head -1 "$OUT/elseif/err")"; return 1; }
    sed '/\.loc/d; /^\.Ljp10_/d' "$OUT/elseif/got.s" | sed -n '/cmpq\t\$1, %rdi/,/^\.Lf_if1_end:/p' > "$OUT/elseif/out"
    cmp -s "$OUT/elseif/out" tests/elseif/paper.s \
        || { why="the function of the paper: $(diff tests/elseif/paper.s "$OUT/elseif/out" | head -4 | tr '\n' ' ')"; return 1; }
    # jp10 asm has where each of the three ends at the line of the last }
    last=$(grep -n '^    }$' tests/elseif/paper.j10 | tail -1 | cut -d: -f1)
    [ "$($1 asm "$OUT/elseif/paper.j10" | awk -v at="$last" '$1 ~ /^[0-9]+$/ { on = $1 == at } on && /_end:$/' | wc -l)" = 3 ] \
        || { why="jp10 asm has the ends of a chain at other lines"; return 1; }
}

# What is refused, the warning, and all that is near it and has none.
check_elseif_says() {       # JP10
    elseif_start
    for one in tests/errors/*else*.j10 tests/errors/parse_elif.j10 tests/warnings/chain_*.j10; do
        $1 check "$one" > /dev/null 2> "$OUT/elseif/err"
        cmp -s "$OUT/elseif/err" "${one%.j10}.expected" || { why="$one says something else: $(head -1 "$OUT/elseif/err")"; return 1; }
    done
    $1 check tests/elseif/quiet.j10 > "$OUT/elseif/out" 2>&1 && [ ! -s "$OUT/elseif/out" ] \
        || { why="tests/elseif/quiet.j10: $(head -1 "$OUT/elseif/out")"; return 1; }
    # a mistake in the chain stops it first; a library's function that nothing
    # reaches has none, and one that is reached has it
    sed 's/n = 5 {/nope = 5 {/' tests/warnings/chain_five.j10 > "$OUT/elseif/bad.j10"
    $1 check "$OUT/elseif/bad.j10" 2>&1 | head -1 | grep -q ': error: nope is not declared' \
        || { why="a mistake in a long chain is not what is said first"; return 1; }
    sed '/^function start/,$d; /^    start()/d; s/^program .*/library chained/; s/^    f(/    public f(/' tests/warnings/chain_five.j10 > "$OUT/elseif/chained.j10"
    for reached in 0 1; do
        { printf 'program uses_it\nuse chained\n\nfunctions\n    start()\n\ncode\nfunction start {\n'
          [ $reached = 0 ] || echo '    call f(1)'
          printf '    call exit(0)\n}\n'; } > "$OUT/elseif/uses_it.j10"
        $1 check "$OUT/elseif/uses_it.j10" > "$OUT/elseif/out" 2>&1 && [ "$(grep -c ' branches here ' "$OUT/elseif/out")" = $reached ] \
            || { why="the warning in a library: $(head -1 "$OUT/elseif/out")"; return 1; }
    done
    # jp10 regs at an else if: before its test, on the way that comes there
    [ "$($1 regs tests/elseif/elseif.j10 "$(grep -n '} else if n = TWO' tests/elseif/elseif.j10 | cut -d: -f1)" | grep -c '^reg.rax.r.*.empty')" = 1 ] \
        || { why="jp10 regs at an else if does not show the state before its test"; return 1; }
}

# The line of an else begins at what the else does.  The jump before it, which ends
# the block above, has the line of the instruction before it, whatever the block
# ends with; and no line begins twice where it goes on.
check_elseif_lines() {      # JP10
    elseif_start
    for how in build "build --check" test "test --check"; do
        for name in steps paper elseif; do
            elseif_build "$1" "$how" "$OUT/elseif/$name.j10" \
                || { why="tests/elseif/$name.j10 does not build ($how): $(head -1 "$OUT/elseif/err")"; return 1; }
            # (an instruction after the label is what makes a .loc there)
            awk -v src="tests/elseif/$name.j10" -v way="$name.j10 ($how)" '
                BEGIN { while ((getline l < src) > 0) if (l ~ /^ *} else/) is_else[++n] = 1; else n++ }
                $1 == ".loc" { if ($3 == at && $2 == file) { print way ": line " at " begins twice"; exit }
                               file = $2; at = $3; first = 1; next }
                /:$/ { if (!/^\.L/) at = 0; next }
                $1 !~ /^\./ { if (first && $1 == "jmp" && file == 1 && at in is_else) {
                                  print way ": a jump out of a block has the line of the else, " at; exit }
                              first = 0 }' \
                "$OUT/elseif/got.s" > "$OUT/elseif/out"
            [ ! -s "$OUT/elseif/out" ] || { why=$(cat "$OUT/elseif/out"); return 1; }
        done
    done
}

check_elseif() {            # JP10
    check_elseif_runs "$1" && check_elseif_lines "$1" && check_elseif_says "$1" && check_elseif_ways "$1"
}

# What the lists of functions that call each other do not need: random circles of
# them get the warnings that tests/lists/random.awk works out, no more and no fewer;
# with all of it off the lists jp10 takes the program, and with one more off not.
# In a library the program has to reach them; and a callback can be in a circle.
check_lists() {             # JP10 [SEEDS]
    mkdir -p "$OUT/lists"
    cp tests/lists/*.j10 "$OUT/lists/"
    for seed in $(seq 1 "${2:-20}"); do
        l=$OUT/lists
        rm -f "$l/less.j10"
        awk -v seed="$seed" -v dir="$l" -f tests/lists/random.awk
        $1 check "$l/p.j10" 2> "$l/err" || { why="lists $seed: $(grep error "$l/err")"; return 1; }
        sed -n 's/.*j10:\([0-9]*\): warning: \([a-z0-9]*\) is in the [a-z]* of \(f[0-9]*\), but f[0-9]* never .*/\1 \2 \3/p' "$l/err" | sort > "$l/got"
        sort "$l/want" | cmp -s - "$l/got" || { why="lists $seed: $(sort "$l/want" | diff - "$l/got" | head -3 | tr '\n' ' ')"; return 1; }
        $1 check "$l/off.j10" 2> "$l/err" || { why="lists $seed, all off: $(grep error "$l/err")"; return 1; }
        if [ -f "$l/less.j10" ] && $1 check "$l/less.j10" 2> /dev/null; then
            why="lists $seed: taken with one entry too few"; return 1
        fi
    done
    [ -z "$($1 check "$OUT/lists/usering.j10" 2>&1)" ] || { why="a library's circle that nothing reaches gets a warning"; return 1; }
    sed -i 's/call other()/call ping()/' "$OUT/lists/usering.j10"
    [ "$($1 check "$OUT/lists/usering.j10" 2>&1 | grep -c 'kept is in the changes of p[io]ng, but')" = 2 ] \
        || { why="a library's circle that the program reaches gets other warnings"; return 1; }
    [ "$($1 check "$OUT/lists/callback.j10" 2>&1 | sed -n 's/.*warning: \(.*\), but.*/\1/p' | tr '\n' '.')" = "idle is in the changes of back.idle is in the changes of again." ] \
        || { why="a callback in a circle: $($1 check "$OUT/lists/callback.j10" 2>&1 | head -1)"; return 1; }
    # two circles: the advice names the functions of its own
    awk -v circles=2 -v many=3 -f tests/lists/circles.awk > "$OUT/lists/two.j10"
    got=$($1 check "$OUT/lists/two.j10" 2>&1 | sed -n 's/^ *Remove it from the lists of \(.*\) together, as they call each other\.$/\1/p' | uniq -c | tr -s ' \n' ' ')
    [ "$got" = " 3 a1, a2 and a3 3 b1, b2 and b3 " ] || { why="two circles: the advice names$got"; return 1; }
}

# jp10 notes (2.0): tests/notescheck.sh, and more of it in section 36.
# ask, asks, jp10 upgrade and jp10 asks (2.0): tests/askcheck.sh, and more of it in
# section 37.
check_ask() {               # JP10
    for each in results lists old newer blocks upgrade order report names same runs circles exit stops; do
        why="$each: $(sh tests/askcheck.sh "$1" "$OUT/ask-check" $each 2>&1)" || return 1
    done
}
# time_limited SECONDS COMMAND...: runs it, and says in $slow what was wrong, its time or
# its result.  The limit is the processor's time, and a soft one: it ends the
# command with SIGXCPU (status 152), as nothing else does.
time_limited() {
    slow_limit=$1; shift
    (ulimit -S -t "$slow_limit"; exec "$@") > /dev/null 2> "$OUT/time_limited.err"
    slow=$?
    case $slow in
        0)   slow=; return 0 ;;
        152) slow="took more than $slow_limit s of the processor" ;;
        *)   slow="ended with status $slow: $(head -c 300 "$OUT/time_limited.err")" ;;
    esac
    return 1
}
# jp10 asm (section 2): the lines under a source line are in the order of the .s file
# (tests/listorder.awk), and a file twice as long takes about twice as long.  Until
# 2.0 all of the assembly was gone through for each source line.
check_listing() {           # JP10
    p=$OUT/listing
    listing_time="twice the length takes about twice the time"
    case $1 in *sanitize*) listing_time="40000 statements take 5 s or less" ;; esac
    rm -rf "$p"
    mkdir -p "$p/bin"
    # an as that keeps the .s file
    printf '#!/bin/sh\nfor a; do case $a in *.s) cp "$a" "$LISTING_S" ;; esac; done\nexec %s "$@"\n' "$(command -v as)" > "$p/bin/as"
    chmod +x "$p/bin/as"
    list_apart=0
    for name in fitedge preserve items flow calls text cat; do
        cp "tests/$name.j10" "$p/"
        for how in "" --check; do
            PATH="$PWD/$p/bin:$PATH" LISTING_S="$p/kept.s" "$1" build $how "$p/$name.j10" > "$p/err" 2>&1 \
                && "$1" asm $how "$p/$name.j10" > "$p/list" 2>> "$p/err" || { why="$name.j10 does not build ($how)"; return 1; }
            why=$(awk -f tests/listorder.awk "$p/kept.s" "$p/list")
            case $why in ''|*[!0-9]*) why="$name.j10 ($how): $why"; return 1 ;; esac
            list_apart=$((list_apart + why))
        done
    done
    [ $list_apart -ge 50 ] || { why="only $list_apart source lines have assembly in two places"; return 1; }
    case $1 in *sanitize*) check_listing_sanitized "$1"; return ;; esac
    for n in 40000 80000; do
        awk -v n=$n 'BEGIN {
            print "program long\n"
            for (i = 1; i <= n; i++) printf "%s S%d { a: i64 }\n", i == 1 ? "struct " : "       ", i
            for (i = 1; i <= n; i++) printf "%s v%d : S%d\n", i == 1 ? "buffers" : "       ", i, i
            print "\nfunctions\n    start()\n\ncode\nfunction start { call exit(0) }"
        }' > "$p/long$n.j10"
    done
    # The limit is twenty times what jp10 takes, or more, and twice the length is not
    # four times the time.  Once in five tries is enough, as other programs run too.
    for try in 1 2 3 4 5; do
        list_times=""
        for n in 40000 80000; do
            # (times has what the children of this one shell took, on its second line)
            (time_limited 10 "$1" asm "$p/long$n.j10" && times > "$p/times"; echo "$slow" > "$p/slow")
            slow=$(cat "$p/slow")
            [ -z "$slow" ] || { why="jp10 asm with $n variables $slow"; return 1; }
            list_times="$list_times $(tail -1 "$p/times")"
        done
        why=$(echo "$list_times" | awk '
            function seconds(t,  part) { split(t, part, /[ms]/); return part[1] * 60 + part[2] }
            { a = seconds($1); b = seconds($3); if (a <= 0 || b >= 3 * a) print "twice as many variables take " b " s, and not " a }')
        [ -n "$why" ] || return 0
    done
    return 1
}
# The same under make sanitize, for that build only.  There the lists of variables, which
# grow one entry at a time, are copied whole each time, and take longer than the fault
# this is for (26 s and 38 s with 20,000).  So: 40,000 statements and hardly a variable.
# In user time the sound build took 1.1 s, and a copy with the fault (listing_search) 20 s.
check_listing_sanitized() { # JP10
    awk 'BEGIN {
        print "program long\n\nfunctions\n    start()"
        for (f = 1; f <= 40; f++) print "    part" f "()\n        changes rax"
        print "\ncode"
        for (f = 1; f <= 40; f++) {
            print "function part" f " {\n    regs  rax sum : i64\n\n    mov 0, sum"
            for (i = 0; i < 1000; i++) print "    inc sum"
            print "}\n"
        }
        print "function start { call exit(0) }"
    }' > "$p/statements.j10"
    (time_limited 60 "$1" asm "$p/statements.j10" && times > "$p/times"; echo "$slow" > "$p/slow")
    slow=$(cat "$p/slow")
    [ -z "$slow" ] || { why="jp10 asm with 40000 statements $slow"; return 1; }
    why=$(tail -1 "$p/times" | awk '
        { split($1, part, /[ms]/); used = part[1] * 60 + part[2]
          if (used <= 0 || used > 5) print "jp10 asm with 40000 statements took " used " s of its own, and the limit is 5" }')
    [ -z "$why" ]
}
# The words of every error, as C has them (section 23)
check_words() {             # JP10
    p=$OUT/words
    mkdir -p "$p"
    cp tests/files/errwords.j10 "$p/"
    why="errwords.j10 does not build"
    "$1" build "$p/errwords.j10" > "$p/err" 2>&1 || return 1
    writes errwords > "$p/want"
    "$p/errwords" > "$p/got"
    [ "$(wc -l < "$p/want")" = 135 ] || { why="tests/tools/errwords gave $(wc -l < "$p/want") lines"; return 1; }
    why="wanted < and got >: $(diff "$p/want" "$p/got" | sed -n 2,5p)"
    cmp -s "$p/want" "$p/got"
}
# print_failed (2.0): tests/printfailed.j10 ends with the number of the check that is
# wrong; also with C, where lib/print_c.j10 is read for use print.
check_printed() {           # JP10
    p=$OUT/printed
    mkdir -p "$p"
    cp tests/printfailed.j10 "$p/"
    sed 's/^use print$/use print\nuse cstd/' tests/printfailed.j10 > "$p/withc.j10"
    for how in "" --check junk; do
        for name in printfailed withc; do
            if [ "$how" = junk ]; then
                JP10_TEST_BUILD=1 "$1" build "$p/$name.j10" > "$p/err" 2>&1
            else
                "$1" build $how "$p/$name.j10" > "$p/err" 2>&1
            fi || { why="$name.j10 does not build ($how): $(head -1 "$p/err")"; return 1; }
            "$p/$name" > /dev/null 2>&1
            status=$?
            [ $status = 0 ] || { why="$name.j10 ($how): check $status is wrong"; return 1; }
        done
    done
}
# print goes on after a write that a signal interrupted, and after one that wrote only
# a part; any other error is kept, and not tried again.  strace makes the writes so.
check_again() {             # JP10
    have strace || return 0
    p=$OUT/again-print
    mkdir -p "$p"
    cp tests/printagain.j10 "$p/"
    sed 's/^use print$/use print\nuse cstd/' tests/printagain.j10 > "$p/withc.j10"
    for name in printagain withc; do
        "$1" build "$p/$name.j10" > "$p/err" 2>&1 || { why="$name.j10 does not build: $(head -1 "$p/err")"; return 1; }
        "$p/$name" > "$p/want" || { why="$name ended with $?"; return 1; }
        # HOW, STATUS and how many bytes less: the first three writes interrupted; one in
        # the middle; the first writes 100 bytes only (strace says so, and writes none);
        # an output that is full, and no room: these end that print
        while read -r how status less; do
            strace -qq -o "$p/trace" -e trace=write -e "inject=write:$how" "$p/$name" > "$p/got"
            got=$?
            [ $got = $status ] || { why="$name, $how: it ended with $got, not $status"; return 1; }
            tail -c +$((less + 1)) "$p/want" | cmp -s - "$p/got" || { why="$name, $how: what it wrote is not as it should be"; return 1; }
        done <<END || return 1
error=EINTR:when=1..3 0 0
error=EINTR:when=2 0 0
retval=100:when=1 0 100
error=EAGAIN:when=1 11 4096
error=ENOSPC:when=1 28 4096
END
    done
}
# A write that fails is reported (section 13): tests/loudcheck.sh.
check_loud() {              # JP10
    why=$(sh tests/loudcheck.sh "$1" "$OUT/loud-check" 2>&1) && [ -z "$(echo "$why" | grep -v '^skip: \|^left out: jp10 time$')" ] || return 1
    why=$(sh tests/emptycheck.sh "$1" "$OUT/empty-check" 2>&1)
}
# jp10 instructions (2.0): tests/instrcheck.sh, for section 38 too.
check_instructions() {      # JP10
    for each in format words jumps programs; do
        why="$each: $(sh tests/instrcheck.sh "$1" "$OUT/instr-check" $each 2>&1)" || return 1
    done
}
check_notes() {             # JP10
    for each in kinds count asm mistakes; do
        why="$each: $(sh tests/notescheck.sh "$1" "$OUT/notes-check" $each 2>&1)" || return 1
    done
}

# A call in the test of an if (2.0): the programs are in tests/calltest.
calltest_start() {
    elseif_start
    cp tests/calltest/*.j10 "$OUT/elseif/"
}

# Every form runs, in all four builds, and one with C; the example of
# docs/papers/call-in-test.md is as in the paper; and what only a test names is in
# the program.
check_calltest_runs() {     # JP10
    calltest_start
    e=$OUT/elseif
    for how in build "build --check" test "test --check"; do
        for name in calltest ccalls reached; do
            elseif_build "$1" "$how" "$e/$name.j10" \
                || { why="tests/calltest/$name.j10 does not build ($how): $(head -1 "$e/err")"; return 1; }
        done
        "$e/calltest" > "$e/out" 2>&1 && cmp -s "$e/out" tests/calltest/calltest.expected \
            || { why="tests/calltest/calltest.j10 prints something else ($how): $(diff tests/calltest/calltest.expected "$e/out" | head -2 | tr '\n' ' ')"; return 1; }
        "$e/ccalls"; status=$?
        [ $status = 15 ] || { why="tests/calltest/ccalls.j10 ended with $status, not 15 ($how)"; return 1; }
        "$e/reached"; status=$?
        [ $status = 7 ] || { why="tests/calltest/reached.j10 ended with $status, not 7 ($how)"; return 1; }
    done
    elseif_build "$1" build "$e/paper.j10" \
        || { why="tests/calltest/paper.j10 does not build: $(head -1 "$e/err")"; return 1; }
    sed '/\.loc/d; /^\.Ljp10_/d' "$e/got.s" | sed -n '/cmpq\t\$2, %r12/,/^\.Lstart_if1_end:/p' > "$e/out"
    cmp -s "$e/out" tests/calltest/paper.s \
        || { why="the example of the paper: $(diff tests/calltest/paper.s "$e/out" | head -4 | tr '\n' ' ')"; return 1; }
    [ "$(grep -c "^line .* $(grep -n 'same(n, 5)' tests/calltest/paper.j10 | cut -d: -f1)\$" "$e/paper.jplmap")" = 1 ] \
        || { why="the line map has more than one range for a test with a call"; return 1; }
}

# Random programs: if f(a) = b has the instructions of mov f(a), r and if r = b,
# in all four builds.  And random tests joined with && and || take the branches of
# the same tests in C, and make its calls in its order.
check_calltest_ways() {     # JP10 [SEEDS]
    calltest_start
    e=$OUT/elseif
    for seed in $(seq 1 "${2:-3}"); do
        awk -v seed="$seed" -v short="$e/short/p.j10" -v long="$e/long/p.j10" -f tests/calltest/ways.awk
        awk -v seed="$seed" -v jp10="$e/one/c.j10" -v c="$e/one/c.c" -f tests/calltest/random.awk
        gcc -w -O0 -o "$e/one/c_by_gcc" "$e/one/c.c" && "$e/one/c_by_gcc" > "$e/want" \
            || { why="the C of random tests $seed does not build"; return 1; }
        for how in build "build --check" test "test --check"; do
            for way in long short; do
                cp "$e/$way/p.j10" "$e/one/p.j10"
                elseif_build "$1" "$how" "$e/one/p.j10" \
                    || { why="calls in tests $seed ($way, $how) do not build: $(head -1 "$e/err")"; return 1; }
                awk -f tests/calltest/level.awk "$e/got.s" > "$e/$way/level"
            done
            cmp -s "$e/short/level" "$e/long/level" \
                || { why="calls in tests $seed ($how) are not the same as on two lines: $(diff "$e/long/level" "$e/short/level" | head -4 | tr '\n' ' ')"; return 1; }
            elseif_build "$1" "$how" "$e/one/c.j10" \
                || { why="random tests $seed ($how) do not build: $(head -1 "$e/err")"; return 1; }
            "$e/one/c" > "$e/out" 2>&1 && cmp -s "$e/out" "$e/want" \
                || { why="random tests $seed ($how) do not do as in C: $(diff "$e/want" "$e/out" | head -2 | tr '\n' ' ')"; return 1; }
        done
    done
}

# Many more random tests against C, each in one of the four builds, four at a time.
check_calltest_many() {     # JP10 [IGNORED [PROGRAMS]]
    calltest_start
    e=$OUT/elseif
    for part in 0 1 2 3; do
        mkdir -p "$e/many$part"
        (
            m=$e/many$part n=0 seed=$part
            check=$([ $((part % 2)) = 1 ] && echo --check)
            while [ $seed -lt ${3:-40} ]; do
                rm -f "$m/c" "$m/c_by_gcc"
                awk -v seed=$((100 + seed)) -v jp10="$m/c.j10" -v c="$m/c.c" -f tests/calltest/random.awk
                gcc -w -O0 -o "$m/c_by_gcc" "$m/c.c" && "$m/c_by_gcc" > "$m/want" || { echo "$seed: no C"; break; }
                JP10_TEST_BUILD=$((part / 2)) $1 build $check "$m/c.j10" > "$m/err" 2>&1 || { echo "$seed: $(head -1 "$m/err")"; break; }
                "$m/c" > "$m/out" 2>&1
                cmp -s "$m/out" "$m/want" || { echo "$seed: $(diff "$m/want" "$m/out" | head -2 | tr '\n' ' ')"; break; }
                seed=$((seed + 4)) n=$((n + 1))
            done > "$m/said"
            echo "$n" > "$m/count"
        ) &
    done
    wait
    [ "$(cat "$e"/many?/count | awk '{ n += $1 } END { print n }')" = "${3:-40}" ] \
        || { why="random tests against C: $(cat "$e"/many?/said | head -2 | tr '\n' ' ')"; return 1; }
}

# What is refused, what is right and gets no message, and what jp10 regs and
# jp10 names say.
check_calltest_says() {     # JP10
    calltest_start
    e=$OUT/elseif
    for one in tests/errors/*_test_call_*.j10; do
        $1 check "$one" > /dev/null 2> "$e/err"
        cmp -s "$e/err" "${one%.j10}.expected" || { why="$one says something else: $(head -1 "$e/err")"; return 1; }
    done
    $1 check tests/calltest/quiet.j10 > "$e/out" 2>&1 && [ ! -s "$e/out" ] \
        || { why="tests/calltest/quiet.j10: $(head -1 "$e/out")"; return 1; }
    # rcx holds c before the if, and nothing after it, though f may be skipped
    line=$(grep -n 'if k = 2 || f(k) = 1' tests/calltest/quiet.j10 | cut -d: -f1)
    [ "$($1 regs tests/calltest/quiet.j10 $line | awk -F '\t' '$1 == "reg" && $2 == "rcx" { print $6 }')" = good ] \
        && [ "$($1 regs tests/calltest/quiet.j10 $((line + 1)) | awk -F '\t' '$1 == "reg" && $2 == "rcx" { print $6 }')" = destroyed ] \
        || { why="jp10 regs around a test with a call"; return 1; }
    # a name in a call in a test, and the function, count as in a call
    sed 's/f(k) = 6 {/nope(cells[1], what) = 6 {/' tests/calltest/quiet.j10 > "$e/names.j10"
    sed 's/f(k) = 6 {/k = 6 {/; s/^        mov 6, r$/        mov nope(cells[1], what), r/' tests/calltest/quiet.j10 > "$e/byhand.j10"
    $1 names "$e/names.j10" 2>&1 | sed 's/^.*\.j10:[0-9]*: //' > "$e/out"
    $1 names "$e/byhand.j10" 2>&1 | sed 's/^.*\.j10:[0-9]*: //' | cmp -s - "$e/out" && [ "$(grep -c 'nope\|what' "$e/out")" = 2 ] \
        || { why="jp10 names with a call in a test: $(tr '\n' ' ' < "$e/out")"; return 1; }
}

check_calltest() {          # JP10
    check_calltest_runs "$1" && check_calltest_says "$1" && check_calltest_ways "$1"
}

# ------------------------------------------------------------------
# 5. Agreement with C
# ------------------------------------------------------------------
section_5() {

# tests/tools/agree writes the programs and works out every answer in C;
# each program exits with the number of the first case that disagrees.
mkdir -p "$OUT/agree"
agree_programs=$(numbers agree "$OUT/agree")
agree_fail=0
cases=0
i=1
while [ "$i" -le "$agree_programs" ]; do
    src="$OUT/agree/agree$i.j10"
    while read -r line; do cases=$((cases + 1)); done < "$OUT/agree/agree$i.cases"
    if ! jbuild normal "$src" 2> "$OUT/agree.err"; then
        bad "agreement program $i builds" "$(cat "$OUT/agree.err")"
        agree_fail=1
    else
        "$OUT/agree/agree$i"
        status=$?
        if [ "$status" -ne 0 ]; then
            n=0
            while read -r line; do
                n=$((n + 1))
                if [ "$n" -eq "$status" ]; then
                    bad "agreement program $i" "case $status disagrees with C: $line" \
                        "see $src"
                fi
            done < "$OUT/agree/agree$i.cases"
            agree_fail=1
        fi
    fi
    i=$((i + 1))
done
if [ "$agree_fail" -eq 0 ] && [ "$agree_programs" -gt 0 ]; then
    ok "agreement with C: $cases cases in $agree_programs programs"
fi

# Decimals (stage 8): tests/tools/decagree writes the programs and works
# out every answer in C, bit for bit.  Each is built three ways: plain, as
# a test build with junk in registers, and with --check.
mkdir -p "$OUT/dec"
programs=$(numbers decagree "$OUT/dec")
dec_fail=0
cases=0
i=1
while [ "$i" -le "$programs" ]; do
    src="$OUT/dec/dec$i.j10"
    while read -r line; do cases=$((cases + 1)); done < "$OUT/dec/dec$i.cases"
    for how in plain test check; do
        built=$(jbuild $how "$src" 2>&1)
        if [ ! -x "$OUT/dec/dec$i" ] || echo "$built" | grep -q "error:"; then
            bad "decimal program $i builds ($how)" "$built"
            dec_fail=1
            continue
        fi
        "$OUT/dec/dec$i"
        status=$?
        rm -f "$OUT/dec/dec$i"
        if [ "$status" -ne 0 ]; then
            line=$(sed -n "${status}p" "$OUT/dec/dec$i.cases")
            bad "decimal program $i ($how)" "case $status disagrees with C: $line" "see $src"
            dec_fail=1
        fi
    done
    i=$((i + 1))
done
if [ "$dec_fail" -eq 0 ] && [ "$programs" -gt 0 ]; then
    ok "decimals agree with C, bit for bit: $cases cases in $programs programs, in 3 builds"
fi
if check_long_decimals "$JP10"; then
    ok "decimal constants of 399 characters, the most there may be, and a minus sign are rounded as gcc rounds them"
else
    bad "decimal constants of 399 characters, the most there may be, and a minus sign" "$why"
fi

# Calls between JP10 and C (stage 8): tests/tools/cagree writes each
# program, its description file and its C functions, which become
# libcN.so.  C functions and callbacks with up to 12 arguments of every
# type, and calls with ..., in the three builds.
mkdir -p "$OUT/cagree"
cprograms=$(numbers cagree "$OUT/cagree")
c_fail=0
cases=0
i=1
while [ "$i" -le "$cprograms" ]; do
    src="$OUT/cagree/cagree$i.j10"
    while read -r line; do cases=$((cases + 1)); done < "$OUT/cagree/cagree$i.cases"
    if ! gcc -shared -fPIC -O0 -fno-omit-frame-pointer -o "$OUT/cagree/libc$i.so" \
         "$OUT/cagree/c$i.c" 2> "$OUT/cagree.err"; then
        bad "the C functions of program $i compile" "$(cat "$OUT/cagree.err")"
        c_fail=1
        i=$((i + 1))
        continue
    fi
    for how in plain test check; do
        case $how in
            plain) built=$(LIBRARY_PATH="$OUT/cagree" $JP10 build "$src" 2>&1) ;;
            test)  built=$(LIBRARY_PATH="$OUT/cagree" JP10_TEST_BUILD=1 $JP10 build "$src" 2>&1) ;;
            check) built=$(LIBRARY_PATH="$OUT/cagree" $JP10 build --check "$src" 2>&1) ;;
        esac
        if [ ! -x "$OUT/cagree/cagree$i" ] || echo "$built" | grep -q "error:\|warning:"; then
            bad "C call program $i builds ($how)" "$built"
            c_fail=1
            continue
        fi
        LD_LIBRARY_PATH="$OUT/cagree" "$OUT/cagree/cagree$i"
        status=$?
        rm -f "$OUT/cagree/cagree$i"
        if [ "$status" -ne 0 ]; then
            line=$(sed -n "${status}p" "$OUT/cagree/cagree$i.cases")
            bad "C call program $i ($how)" "case $status went wrong: $line" "see $src"
            c_fail=1
        fi
    done
    i=$((i + 1))
done
if [ "$c_fail" -eq 0 ] && [ "$cprograms" -gt 0 ]; then
    ok "calls between JP10 and C get the right values: $cases cases in $cprograms programs, in 3 builds"
fi

# A decimal's bits read as a narrower whole number (f as i32) and passed
# to a wider parameter, of JP10 and of C, in a register and on the
# stack, in the three builds (tests/xmmbits).  Built in a copy, so the
# folder stays as it is.
mkdir -p "$OUT/xmmbits"
cp tests/xmmbits/xmmbits.j10 tests/xmmbits/xmmc.j10 tests/xmmbits/xmmc.c "$OUT/xmmbits/"
if ! gcc -shared -fPIC -O0 -o "$OUT/xmmbits/libxmmc.so" "$OUT/xmmbits/xmmc.c" 2> "$OUT/xmmbits.err"; then
    bad "xmmbits' C functions compile" "$(cat "$OUT/xmmbits.err")"
else
    x_fail=
    for how in plain test check; do
        rm -f "$OUT/xmmbits/xmmbits"
        case $how in
            plain) LIBRARY_PATH="$OUT/xmmbits" $JP10 build "$OUT/xmmbits/xmmbits.j10" 2> "$OUT/xmmbits.err" ;;
            test)  LIBRARY_PATH="$OUT/xmmbits" JP10_TEST_BUILD=1 $JP10 build "$OUT/xmmbits/xmmbits.j10" 2> "$OUT/xmmbits.err" ;;
            check) LIBRARY_PATH="$OUT/xmmbits" $JP10 build --check "$OUT/xmmbits/xmmbits.j10" 2> "$OUT/xmmbits.err" ;;
        esac
        if [ ! -x "$OUT/xmmbits/xmmbits" ]; then
            x_fail="$x_fail $how: $(cat "$OUT/xmmbits.err")"
            continue
        fi
        got=$(LD_LIBRARY_PATH="$OUT/xmmbits" "$OUT/xmmbits/xmmbits" 2>&1)
        [ "$got" = "xmmbits ok" ] || x_fail="$x_fail $how: $got"
    done
    if [ -z "$x_fail" ]; then
        ok "f as i32 and f as u32 widen into i64 and u64 parameters, of JP10 and of C, in 3 builds"
    else
        bad "f as i32 and f as u32 widen into i64 and u64 parameters" "$x_fail"
    fi
fi

# What section 22 and the broken copies (check_c) need: csort's numbers
# with sort -n's answer, and mylib (tests/header) built into
# libmylib.so, with the description file jp10 header writes for it.
mkdir -p "$OUT/csort" "$OUT/header"
awk 'BEGIN {
    srand(8);
    for (i = 0; i < 30000; i++) {
        k = int(rand() * 7);
        if (k == 0) printf "%d\n", int(rand() * 2000) - 1000;
        else if (k == 1) printf "%.3f\n", rand() * 100 - 50;
        else if (k == 2) printf "%.15g\n", (rand() - 0.5) * 1e6;
        else if (k == 3) printf "%d.%d0\n", int(rand() * 10), int(rand() * 10);
        else if (k == 4) printf "-0\n";
        else if (k == 5) printf "0.%06d\n", int(rand() * 1000000);
        else printf "%.2f\n", int(rand() * 20) / 4;
    }
}' > "$OUT/csort/random"
LC_ALL=C sort -n "$OUT/csort/random" > "$OUT/csort/random.want"
gcc -shared -fPIC -Itests/header/inc -o "$OUT/header/libmylib.so" tests/header/mylib.c
# libwhole.so: the functions of tests/widen/whole.s, which give back an
# argument's whole register (the widening of 8- and 16-bit arguments).
mkdir -p "$OUT/widen"
gcc -shared -o "$OUT/widen/libwhole.so" tests/widen/whole.s
cp tests/widen/widen.j10 tests/widen/whole.j10 "$OUT/widen/"
# libgiven.so: C functions whose callbacks may be NULL (tests/nocallback)
mkdir -p "$OUT/nocallback"
gcc -shared -fPIC -o "$OUT/nocallback/libgiven.so" tests/nocallback/given.c
cp tests/nocallback/nocallback.j10 tests/nocallback/given.j10 "$OUT/nocallback/"
if [ $HAVE_PKG = yes ]; then
    PKG_CONFIG_PATH=tests/header $JP10 header mylib mylib/mylib.h mylib > "$OUT/header/mylib.j10" \
        2> "$OUT/header/mylib.err"
fi
cp tests/header/use.j10 tests/header/mylib_extra.j10 "$OUT/header/"

# Struct layouts: tests/tools/layout writes each struct twice, in JP10
# and in C, padded so jp10 gives no warning.  Both programs write the
# same bytes, or a field is at the wrong offset.
mkdir -p "$OUT/layout"
numbers layout "$OUT/layout" $LAYOUT_PROGRAMS > /dev/null
layout_fail=0
i=1
while [ "$i" -le "$LAYOUT_PROGRAMS" ]; do
    src="$OUT/layout/layout$i"
    if ! jbuild normal "$src.j10" 2> "$OUT/layout.err" || [ -s "$OUT/layout.err" ]; then
        bad "layout program $i builds with no warning" "$(cat "$OUT/layout.err")"
        layout_fail=1
    elif ! gcc -std=c99 -w -o "$src.c.out" "$src.c"; then
        bad "layout program $i: the C version builds"
        layout_fail=1
    else
        "$src" > "$OUT/layout.j10.bytes"
        "$src.c.out" > "$OUT/layout.c$i.bytes"
        if ! cmp -s "$OUT/layout.j10.bytes" "$OUT/layout.c$i.bytes"; then
            bad "layout program $i lays out its structs as C does" "see $src.j10 and $src.c"
            layout_fail=1
        fi
    fi
    i=$((i + 1))
done
if [ "$layout_fail" -eq 0 ]; then
    ok "struct layouts agree with C: offsets and sizes in $LAYOUT_PROGRAMS programs"
fi

# Memory: tests/tools/memagree writes reads and writes of items of every
# size through every kind of place and index; each program exits with
# the number of the first case that disagrees with the C model.  Each
# runs in the normal build, the test build and the --check build.
mkdir -p "$OUT/mem"
mem_cases=$(numbers memagree "$OUT/mem" $MEMORY_PROGRAMS)
for kind in normal junk check; do
    mem_fail=0
    i=1
    while [ "$i" -le "$MEMORY_PROGRAMS" ]; do
        src="$OUT/mem/mem$i"
        jbuild $kind "$src.j10" 2> "$OUT/mem.err"
        if [ $? -ne 0 ]; then
            bad "memory program $i builds ($kind)" "$(cat "$OUT/mem.err")"
            mem_fail=1
        else
            "$src" 2> "$OUT/mem.err"
            status=$?
            if [ "$status" -ne 0 ]; then
                n=0
                while read -r line; do
                    n=$((n + 1))
                    [ "$n" -eq "$status" ] && case_text=$line
                done < "$src.cases"
                bad "memory program $i ($kind build)" "case $status: $case_text" \
                    "$(cat "$OUT/mem.err")" "see $src.j10"
                mem_fail=1
            fi
        fi
        i=$((i + 1))
    done
    if [ "$mem_fail" -eq 0 ]; then
        ok "memory agrees with C: $mem_cases cases in $MEMORY_PROGRAMS programs ($kind build)"
    fi
done

# Pointers: tests/tools/ptragree writes lea p + n*S + K with every index
# type and scale, and pointer compares with every unsigned jump and every
# relation of if, each checked against the answer C works out.
mkdir -p "$OUT/ptr"
ptr_cases=$(numbers ptragree "$OUT/ptr" $POINTER_PROGRAMS)
for kind in normal junk check; do
    ptr_fail=0
    i=1
    while [ "$i" -le "$POINTER_PROGRAMS" ]; do
        src="$OUT/ptr/ptr$i"
        jbuild $kind "$src.j10" 2> "$OUT/ptr.err"
        if [ $? -ne 0 ]; then
            bad "pointer program $i builds ($kind)" "$(cat "$OUT/ptr.err")"
            ptr_fail=1
        else
            "$src" 2> "$OUT/ptr.err"
            status=$?
            if [ "$status" -ne 0 ]; then
                n=0
                while read -r line; do
                    n=$((n + 1))
                    [ "$n" -eq "$status" ] && case_text=$line
                done < "$src.cases"
                bad "pointer program $i ($kind build)" "case $status: $case_text" "see $src.j10"
                ptr_fail=1
            fi
        fi
        i=$((i + 1))
    done
    if [ "$ptr_fail" -eq 0 ]; then
        ok "lea and pointer compares agree with C: $ptr_cases cases in $POINTER_PROGRAMS programs ($kind build)"
    fi
done

# Division: tests/tools/divagree writes div and idiv of every size and
# sign, values and answers in registers (rax, rdx and r11 among them) and
# memory, all three forms of ->, and edge values, each against C.  The
# set for --check leaves out the i8 and i16 lowest / -1, which it stops on.
mkdir -p "$OUT/div" "$OUT/divc"
div_cases=$(numbers divagree "$OUT/div" $DIVISION_PROGRAMS)
divc_cases=$(numbers divagree "$OUT/divc" $((DIVISION_PROGRAMS / 2)) nowrap)
for kind in normal junk check; do
    div_fail=0
    dir=div
    count=$DIVISION_PROGRAMS
    cases=$div_cases
    if [ "$kind" = check ]; then
        dir=divc
        count=$((DIVISION_PROGRAMS / 2))
        cases=$divc_cases
    fi
    i=1
    while [ "$i" -le "$count" ]; do
        src="$OUT/$dir/div$i"
        jbuild $kind "$src.j10" 2> "$OUT/div.err"
        if [ $? -ne 0 ]; then
            bad "division program $i builds ($kind)" "$(cat "$OUT/div.err")"
            div_fail=1
        else
            "$src" 2> "$OUT/div.err"
            status=$?
            if [ "$status" -ne 0 ]; then
                n=0
                while read -r line; do
                    n=$((n + 1))
                    [ "$n" -eq "$status" ] && case_text=$line
                done < "$src.cases"
                bad "division program $i ($kind build)" "case $status: $case_text" "see $src.j10"
                div_fail=1
            fi
        fi
        i=$((i + 1))
    done
    if [ "$div_fail" -eq 0 ]; then
        ok "division agrees with C: $cases cases in $count programs ($kind build)"
    fi
done

# Starting values for structs, and for one reads *u8
for each in "lines:starting values: the assembly of two programs is as written by hand" \
            "runs:starting values: every sort is read back, in all four builds, with a library and with C" \
            "random:starting values: random structs in each other are as in C" \
            "names:starting values: jp10 names and jp10 users know fields from names" \
            "deep:starting values: 5,000 braces in each other, and a message for more"; do
    if check_values_${each%%:*} "$JP10" $([ ${each%%:*} != random ] || echo 25); then
        ok "${each#*:}"
    else
        bad "${each#*:}" "$why"
    fi
done

# trap
for each in "lines:trap is a ud2 in every kind of block, and as the paper says" \
            "runs:trap ends the program with SIGILL wherever it stands, and a good value goes past it, in all four builds" \
            "paths:the path ends at a trap, and what it touches has to be listed"; do
    if check_trap_${each%%:*} "$JP10"; then
        ok "${each#*:}"
    else
        bad "${each#*:}" "$why"
    fi
done
if [ $HAVE_GDB = yes ]; then
    trap_line=$(grep -n '^    je { trap }$' tests/trap/trap.j10 | head -1 | cut -d: -f1)
    jbuild normal "$OUT/trap/trap.j10" 2> /dev/null
    gdb -q -nx -batch -ex 'set startup-with-shell off' -ex 'run f' -ex bt "$OUT/trap/trap" > "$OUT/trap/gdb.out" 2>&1
    if grep -q SIGILL "$OUT/trap/gdb.out" && grep -q "^#0  .*small () at .*trap\.j10:$trap_line\$" "$OUT/trap/gdb.out"; then
        ok "gdb stops on the line of the trap"
    else
        bad "gdb stops on the line of the trap" "$(cat "$OUT/trap/gdb.out")"
    fi
else
    skip "gdb stops on the line of the trap" "$NEED_GDB"
fi

# else if
for each in "ways:else if is else { if } to the byte: the .s, the program and the map of $(q 5 20) random programs of chains, in all four builds" \
            "runs:every branch of a chain is taken, its last else, and none, in all four builds, and it is as the paper says" \
            "lines:the line of an else begins at what the else does, and the jump before it belongs to the block above, in all four builds" \
            "says:what may follow else, the warning for a long chain that only sets one place, and none for all that is near it"; do
    if check_elseif_${each%%:*} "$JP10" $(q 5 20) $(q 60 300); then
        ok "${each#*:}"
    else
        bad "${each#*:}" "$why"
    fi
done
# a call in a test
for each in "runs:calls in tests: every kind of function and result, on both sides, in all four builds, and it is as the paper says" \
            "ways:a call in a test is the two lines it stands for, and $(q 3 15) random programs with && and || do as C does, in all four builds" \
            "many:$(q 40 400) more random programs with calls in tests do as in C, in one of the four builds each" \
            "says:calls in tests: what is refused, what a skipped call still destroys, what is right, jp10 regs and jp10 names"; do
    if check_calltest_${each%%:*} "$JP10" $(q 3 15) $(q 40 400); then
        ok "${each#*:}"
    else
        bad "${each#*:}" "$why"
    fi
done
if [ $HAVE_GDB = yes ]; then
    # next goes over both calls of a line, and step into the first
    calltest_start
    sed 's/if m > 2 && same(n, 5) = 1 {/if same(n, 5) = 1 \&\& same(n, 5) = 1 {/' tests/calltest/paper.j10 > "$OUT/elseif/paper.j10"
    elseif_build "$JP10" build "$OUT/elseif/paper.j10"
    line=$(grep -n 'same(n, 5) = 1 &&' "$OUT/elseif/paper.j10" | cut -d: -f1)
    for go in next step; do
        gdb -q -nx -batch -ex 'set startup-with-shell off' -ex "break $line" -ex run -ex $go "$OUT/elseif/paper" 2>&1 \
            | sed -n '$s/^\([0-9]*\)\t.*/\1/p'
    done > "$OUT/elseif/out"
    printf '%s\n' $((line + 1)) "$(grep -n 'if a = b' "$OUT/elseif/paper.j10" | cut -d: -f1)" > "$OUT/elseif/want"
    if cmp -s "$OUT/elseif/out" "$OUT/elseif/want"; then
        ok "gdb: next goes over the calls in a test, and step into the first"
    else
        bad "gdb: next goes over the calls in a test, and step into the first" "$(diff "$OUT/elseif/want" "$OUT/elseif/out")"
    fi
else
    skip "gdb: next goes over the calls in a test, and step into the first" "$NEED_GDB"
fi

if [ $HAVE_GDB = yes ]; then
    # A breakpoint on an else if stops once, when its test is reached, and next shows
    # each test: in the function of the paper, also by hand with else { if }, and with
    # branches that end in every way, in all four builds.
    elseif_start
    awk '/} else if /{ sub(/} else if /, "} else { if "); n++ } /^    }$/ && n { print "    } } }"; n = 0; next } { print }' \
        tests/elseif/paper.j10 | sed 's/^program paper/program byhand/' > "$OUT/elseif/byhand.j10"
    sed -i 's/^    start()/    start(r14 argc: i64)/; s/call f(1)/call f(argc)/' "$OUT/elseif/byhand.j10" "$OUT/elseif/paper.j10"
    elseif_n=0
    for each in "paper 3:build" "byhand 3:build" "steps 7:build" "steps 7:build --check" "steps 7:test" "steps 7:test --check"; do
        elseif_name=${each%% *} elseif_most=${each%%:*}
        elseif_build "$JP10" "${each#*:}" "$OUT/elseif/$elseif_name.j10"
        elseif_n=$((elseif_n + 1))
        mv "$OUT/elseif/$elseif_name" "$OUT/elseif/gdb$elseif_n"
        { echo "$each"; sh tests/elseif/gdb.sh "$OUT/elseif/$elseif_name.j10" "$OUT/elseif/gdb$elseif_n" "${elseif_most#* }"; } > "$OUT/elseif/gdb$elseif_n.said" &
    done
    wait
    cat "$OUT"/elseif/gdb?.said > "$OUT/elseif/gdb.out"
    if cmp -s "$OUT/elseif/gdb.out" tests/elseif/gdb.expected; then
        ok "gdb: a breakpoint on an else if stops once, at its test, and next shows each test"
    else
        bad "gdb: a breakpoint on an else if stops once, at its test, and next shows each test" "$(diff tests/elseif/gdb.expected "$OUT/elseif/gdb.out")"
    fi
else
    skip "gdb: a breakpoint on an else if stops once, at its test, and next shows each test" "$NEED_GDB"
fi
}       # section 5

# Things deep in each other: 1,000 are an ordinary program, 5,000 the most there
# may be, and more gets its message, with the 8 MB of stack Linux gives.  And
# 6,000 beside each other are not deep.
deep_program() {    # KIND N: its exit status says what it worked out
    awk -v k="$1" -v n="$2" '
        function many(text,    i) { for (i = 0; i < n; i++) printf "%s", text }
        BEGIN {
            print "program deep\n\nfunctions\n    start()\n\ncode\nfunction start {"
            print "    regs  rbx n : i32\n\n    mov 1, n"
            if (k == "if")       { many("if n > 0 {\n"); print "mov 2, n"; many("}\n") }
            if (k == "else")     { many("if n = 9 {\nmov 8, n\n} else {\n"); print "mov 2, n"; many("}\n") }
            if (k == "else if")  { printf "if n = 9 {\nmov 8, n\n"; for (i = 1; i < n; i++) print "} else if n = 9 {\nmov 8, n"; print "} else {\nmov 2, n\n}" }
            if (k == "jump")     { many("cmp 0, n\njle {\n"); print "mov 2, n"; many("}\n") }
            if (k == "preserve") { many("preserve r12 {\n"); print "mov 2, n"; many("}\n") }
            if (k == "(")        { printf "mov "; many("("); printf "2"; many(")"); print ", n" }
            if (k == "-")        { printf "mov "; many("- "); print "2, n" }
            if (k == "+")        { printf "mov 2"; many(" + 0"); print ", n" }
            if (k == "test")     { printf "if "; many("("); printf "n = 1"; many(")"); print " { mov 2, n }" }
            if (k == "&&")       { printf "if "; many("(n = 1 && "); printf "n = 1"; many(")"); print " { mov 2, n }" }
            if (k == "beside")   { many("if n > 0 { mov (2), n }\n"); printf "if n = 2"; many(" && (n = 2)"); print " { mov (2) + (0), n }" }
            print "    call exit(n)\n}"
        }'
}
# Constants and structs, each above the one it needs: 5,000 may be, counted with
# the operators between them.  Each below it, as many as wanted.
deep_entries() {    # KIND N up|down
    awk -v k="$1" -v n="$2" -v to="$3" '
        BEGIN {
            print "program deep\n\n" (k == "struct" ? "struct" : "const")
            for (i = 0; i <= n; i++) {
                at = to == "up" ? n - i : i
                if (k == "struct")       print "    C" at " { a: " (at == n ? "u64" : "C" (at + 1)) " }"
                else if (at == n)        print "    C" at " = 1"
                else if (k == "name")    print "    C" at " = C" (at + 1)
                else if (k == "sum")     print "    C" at " = C" (at + 1) " + 1"
                else if (k == "sizeof")  print "    C" at " = sizeof(u8[C" (at + 1) "])"
            }
            print "\nfunctions\n    start()\n\ncode\nfunction start {\n    call exit(0)\n}"
        }'
}
check_deep_entries() {
    src="$OUT/deep/entries.j10"
    for how in "name 4999 5000 C5000" "sum 2499 2500 C2500" "sizeof 2499 2500 C2500" "struct 4999 5000 C5000"; do
        set -- "$1" $how
        for n in $3 $4 100000; do
            deep_entries $2 $n down > "$src"
            (ulimit -S -s 8192; $1 check "$src") > "$OUT/deep/out" 2> "$OUT/deep/err"
            status=$?
            if [ $n = $3 ]; then
                [ $status = 0 ] || { why="$n of $2: jp10 check gave $status"; return 1; }
            else
                sed 's/^[^:]*:[0-9]*: //' "$OUT/deep/err" > "$OUT/deep/said"
                [ $status = 1 ] && cmp -s "$OUT/deep/said" - << END || { why="$n of $2: jp10 check gave $status and another message"; return 1; }
error: $5 is nested more than 5000 deep
    Constants, structs and the operators of a sum count together, when each needs one further down.  Write each above the ones that need it.
END
            fi
        done
        deep_entries $2 20000 up > "$src"
        $1 check "$src" 2> "$OUT/deep/err" || { why="20000 of $2, each below the one it needs, are refused"; return 1; }
    done
    return 0
}

# 18 loops in each other took minutes, as each doubled the time: now 0.03 s.  The
# time is the processor's, so a busy computer does not matter.
# The build of make sanitize has a limit of its own, 30 s: it took 0.4 s for these and 6.8 s for
# the 1,000 below, and a copy with either fault more than 120 s.
check_loops18() {
    loops_limit=2
    case $1 in *sanitize*) loops_limit=30 ;; esac
    for how in check asm "build --check"; do
        time_limited $loops_limit $1 $how tests/loops18.j10 || { why="18 loops in each other: jp10 $how $slow"; return 1; }
    done
    [ "$(tests/loops18)" = 262144 ] || { why="18 loops in each other do not go round 262144 times"; return 1; }
    # The walk that reports does not settle a loop again: seconds if it did.
    awk 'BEGIN {
        print "program loops\n\nfunctions\n    start()\n\ncode\nfunction start {\n    regs  rbx n : i32\n\n    mov 0, n"
        for (i = 0; i < 1000; i++) print "loop {"
        print "inc n"
        for (i = 0; i < 1000; i++) print "cmp 5, n\n} jl"
        print "    call exit(n)\n}"
    }' > "$OUT/deep/loops.j10"
    for how in check asm "build --check"; do
        time_limited $loops_limit $1 $how "$OUT/deep/loops.j10" || { why="1000 loops in each other: jp10 $how $slow"; return 1; }
    done
    "$OUT/deep/loops"
    status=$?
    [ $status = 5 ] || { why="1000 loops in each other: the program gave $status"; return 1; }
    return 0
}

check_deep() {
    rm -rf "$OUT/deep"
    mkdir -p "$OUT/deep"
    for kind in if else "else if" jump preserve "(" - + test "&&" beside; do
        for n in 1000 5000 5001 100000; do
            [ "$kind" != beside ] || n=6000
            src="$OUT/deep/deep.j10"
            deep_program "$kind" $n > "$src"
            for how in check asm "build --check"; do
                [ "$n $how" != "5000 build --check" ] || continue       # as asm, and slow
                (ulimit -S -s 8192; $1 $how "$src") > "$OUT/deep/out" 2> "$OUT/deep/err"
                status=$?
                if [ $n -le 5000 ] || [ "$kind" = beside ]; then
                    [ $status = 0 ] || { why="$n of $kind: jp10 $how gave $status"; return 1; }
                else
                    sed 's/^[^:]*:[0-9]*: //' "$OUT/deep/err" > "$OUT/deep/said"
                    [ $status = 1 ] && cmp -s "$OUT/deep/said" - << 'END' || { why="$n of $kind: jp10 $how gave $status and another message"; return 1; }
error: this is nested more than 5000 deep
    Blocks, parentheses, signs and the operators of a sum count together.  Move some of it to a function or a constant of its own.
END
                fi
            done
            if [ $n = 1000 ] || [ "$kind" = beside ]; then
                "$OUT/deep/deep"
                status=$?
                [ $status = 2 ] || { why="$n of $kind: the program gave $status, not 2"; return 1; }
            fi
            [ "$kind" != beside ] || break
        done
    done
    check_deep_entries "$1" && check_loops18 "$1"
}

# ------------------------------------------------------------------
# 6. One failing program per error
# ------------------------------------------------------------------
section_6() {

# Each tests/errors/NAME.j10 has its exact message in NAME.expected.
# If NAME.syscalls exists, it is used as the declarations file.
for src in tests/errors/*.j10; do
    name=${src%.j10}
    short=${name#tests/errors/}
    cp "$src" "$OUT/before.j10"

    if [ -f "$name.syscalls" ]; then
        JP10_SYSCALLS="$name.syscalls" $JP10 check "$src" > "$OUT/stdout" 2> "$OUT/stderr"
    else
        $JP10 check "$src" > "$OUT/stdout" 2> "$OUT/stderr"
    fi
    status=$?

    if [ "$status" -ne 1 ]; then
        bad "$short" "jp10 check exited with $status, not 1"
    elif ! cmp -s "$OUT/stderr" "$name.expected"; then
        bad "$short" "$(diff "$name.expected" "$OUT/stderr")"
    elif [ -s "$OUT/stdout" ]; then
        bad "$short" "jp10 check printed to stdout"
    elif ! cmp -s "$src" "$OUT/before.j10"; then
        bad "$short" "jp10 changed the source file"
    else
        read -r first < "$name.expected"
        ok "$short: ${first#* error: }"
    fi
done

# A failed build leaves nothing behind.
jbuild normal tests/errors/check_no_exit.j10 2> /dev/null
if [ -e tests/errors/check_no_exit ] || [ -e tests/errors/check_no_exit.s ] \
   || [ -e tests/errors/check_no_exit.o ]; then
    bad "a failed build writes no files"
else
    ok "a failed build writes no files"
fi

what="5,000 blocks, sums, tests, constants or structs in each other, a message for more, and 18 loops in no time"
if check_deep "$JP10"; then ok "$what"; else bad "$what" "$why"; fi
}       # section 6

# ------------------------------------------------------------------
# 7. Warnings: printed, and the program still builds
# ------------------------------------------------------------------
section_7() {

for src in tests/warnings/*.j10; do
    name=${src%.j10}
    short=${name#tests/warnings/}
    $JP10 check "$src" > "$OUT/stdout" 2> "$OUT/stderr"
    status=$?
    if [ "$status" -ne 0 ]; then
        bad "warning $short" "jp10 check exited with $status, not 0"
    elif ! cmp -s "$OUT/stderr" "$name.expected"; then
        bad "warning $short" "$(diff "$name.expected" "$OUT/stderr")"
    elif ! jbuild normal "$src" 2> "$OUT/stderr" || [ ! -x "$name" ]; then
        bad "warning $short" "the program was not built"
    elif ! but_count "$OUT/stderr" | cmp -s - "$name.expected"; then
        bad "warning $short" "jp10 build did not print the warning"
    else
        read -r first < "$name.expected"
        ok "warning $short: ${first#* warning: }, and it still builds"
    fi
    rm -f "$name"
done
if check_lists "$JP10" $(q 60 400); then
    ok "functions that call each other: what their lists do not need, in $(q 60 400) random programs, a library and with a callback"
else
    bad "functions that call each other: what their lists do not need" "$why"
fi

}       # section 7

# ------------------------------------------------------------------
# Checks used both here and on the broken copies of section 12.  Each
# runs with the jp10 in $1, returns 0 if everything is right, and
# otherwise sets $why to what went wrong first.
# ------------------------------------------------------------------

RUN_PROGRAMS="hello:0 text:7 escapes:255 sum:0 flow:0 names:0 calls:0 system:0 preserve:0 restores:0 asm_block:35 pointers:0 libnames:0 never:3 arrays:0 printbytes:0 readslists:0 fitedge:0 stackkeep:0 ifmem:0 indexplus:0 returncall:0 divvia:0 scratchadvice:0 valueadvice:0 ucomisdreads:0 signas:0"
TEST_ENV="env JP10_TEST_BUILD=1"

# The programs that run, in the normal build and in the test build: the
# same status and output from both.
# Every conditional jump that leaves a loop with break, break NAME or
# continue, inside and outside preserve, taken and not taken
# (tests/tools/jumpagree).  Leaving a preserve block takes the opposite
# jump over the putting back of its registers; 1.0.1 had no opposite for jp
# and jnp, and jumped the wrong way.
check_jumps() {   # JP10
    mkdir -p "$OUT/jumps"
    [ -f "$OUT/jumps/jumps.want" ] || writes jumpagree "$OUT/jumps"
    $1 build "$OUT/jumps/jumps.j10" 2> "$OUT/jumps/build.err" \
        || { why="the jump program does not build: $(head -2 "$OUT/jumps/build.err")"; return 1; }
    "$OUT/jumps/jumps" > "$OUT/jumps/got" 2>&1
    cmp -s "$OUT/jumps/got" "$OUT/jumps/jumps.want" \
        || { why="case $(paste -d' ' "$OUT/jumps/jumps.want" "$OUT/jumps/got" | awk '$2 != $4 { print $1; exit }'): $(grep "^function c$(paste -d' ' "$OUT/jumps/jumps.want" "$OUT/jumps/got" | awk '$2 != $4 { print $1; exit }') " "$OUT/jumps/jumps.j10")"; return 1; }
    return 0
}

# Stage 7 (section 21): the heap against its model, and the terminal
# put back after menu.  The broken copies run these too.
check_heap() {   # JP10 [COUNT]: heapagree on the driver, in a normal build
    $1 build tests/heapdrive.j10 2> /dev/null || { why="heapdrive does not build"; return 1; }
    (cd "$OUT" && ../tools/heapagree ../heapdrive 11 "${2:-5000}") > "$OUT/heap.out" 2>&1 && grep -q '^pass [1-9]' "$OUT/heap.out" \
        || { why="$(cat "$OUT/heap.out")"; return 1; }
    $1 build tests/heap/blocks.j10 2> /dev/null || { why="blocks does not build"; return 1; }
    ./tests/heap/blocks > /dev/null 2> "$OUT/heap.err"
    status=$?
    [ $status -eq 0 ] || { why="blocks: status $status $(cat "$OUT/heap.err")"; return 1; }
    return 0
}

# Guard mode on big programs (section 21): what guard_run found is in why.
guard_run() {   # STATUS TEXT PROGRAM...: a --check build, already made
    gwant=$1
    gtext=$2
    shift 2
    "$@" > "$OUT/guard.out" 2> "$OUT/guard.err"
    gstatus=$?
    why="$*: status $gstatus, not $gwant: $(head -2 "$OUT/guard.err" | tr '\n' ' ')"
    [ "$gstatus" = "$gwant" ] || return 1
    why="$*: it does not say \"$gtext\": $(tail -5 "$OUT/guard.err" | tr '\n' ' ')"
    [ -z "$gtext" ] || grep -qE "$gtext" "$OUT/guard.err"
}
GUARD_SHARES="^heap: guard mode \(--check\): more than [1-9][0-9]* pieces are in use at once\.$"
# 200,000 pieces, in at most 40,000 mappings by the program's own count
guard_crowd() {
    guard_run 0 "$GUARD_SHARES" tests/heap/crowd || return 1
    why="crowd: $(head -1 "$OUT/guard.out") mappings, and $(wc -l < "$OUT/guard.err") lines on standard error"
    [ "$(cat "$OUT/guard.out")" -gt 1000 ] 2> /dev/null && [ "$(cat "$OUT/guard.out")" -le 40000 ] \
        && [ "$(wc -l < "$OUT/guard.err")" -eq 3 ]
}
guard_limit() {
    guard_run 133 "^heap: heap_alloc: Linux's limit on separate memory mappings was reached$" tests/heap/many || return 1
    why="many: it does not say how many mappings it has and may have: $(cat "$OUT/guard.err")"
    grep -qE "^    The program has [1-9][0-9]+ and may have $(cat /proc/sys/vm/max_map_count) " "$OUT/guard.err"
}
GUARD_FREED="^heap: heap_free: 0x[0-9a-f]{16} was freed already$"
GUARD_WRITTEN="^heap: heap_alloc: 0x[0-9a-f]{16} was written to after it was freed$"
GUARD_PAST="^heap: heap_free: 0x[0-9a-f]{16} has been written past its end: its guard bytes are damaged$"
# jp10 regs --probes checks each copy in a process of its own.  One that crashes was not
# checked: it is reported, and never "accepted".  Both lines are wrong; the second, 1,900
# parentheses, needs more stack than some of these sizes leave (which, depends on the build).
check_probes() {            # JP10
    p=$OUT/probes
    mkdir -p "$p"
    printf 'program p\n\nfunctions\n    start()\n\ncode\nfunction start {\n    regs  rbx x : i64\n\n    mov 1, x\n    call exit(0)\n}\n' > "$p/p.j10"
    awk 'BEGIN { for (i = 0; i < 1900; i++) { a = a "("; b = b ")" }
                 print "11\tmov nothere, x"; print "11\tmov " a "nothere" b ", x" }' > "$p/in"
    probes_seen=
    for size in 70 90 110 140 170 200 300 8192; do
        # (a sanitizer would report the crash, which is wanted here)
        (ulimit -c 0; ulimit -S -s $size; export ASAN_OPTIONS=detect_leaks=0:exitcode=99
         exec $1 regs --probes "$p/p.j10") < "$p/in" > "$p/out" 2> "$p/err"
        status=$?
        case "$status $(cut -f2 "$p/out" | tr '\n' ' ')" in
            "0 refused refused ") probes_seen="$probes_seen both" ;;
            "1 refused ")
                grep -q '^jp10: error: jp10 regs --probes: the copy with "mov ((.* at line 11 was not checked to its end$' "$p/err" \
                    || { why="a copy that crashes, with a stack of $size KB: $(head -c 200 "$p/err")"; return 1; }
                probes_seen="$probes_seen crash" ;;
            *) why="a copy that crashes, with a stack of $size KB: status $status, $(cut -f2 "$p/out" | tr '\n' ' ')"; return 1 ;;
        esac
    done
    case $probes_seen in *crash*both) ;; *) why="no size of the stack shows both a crash and two refusals:$probes_seen"; return 1 ;; esac
}

check_guard() {   # JP10
    for prog in crowd many nearly shared_past_end shared_again shared_written; do
        $1 build --check tests/heap/$prog.j10 2> /dev/null || { why="$prog does not build"; return 1; }
    done
    guard_crowd && guard_limit && guard_run 0 "$GUARD_SHARES" tests/heap/nearly \
        && guard_run 133 "$GUARD_PAST" tests/heap/shared_past_end \
        && guard_run 133 "$GUARD_FREED" tests/heap/shared_again twice \
        && guard_run 139 "$GUARD_SHARES" tests/heap/shared_again \
        && guard_run 133 "$GUARD_WRITTEN" tests/heap/shared_written
}

# Constants as long as they may be, 399 characters and a minus sign: 1 and a half of
# its last bit, and then zeros, or a 1 in the last place, which alone says to round up.
# gcc reads the same ones.  (One longer is refused: tests/errors/read_decimal_*.)
check_long_decimals() {     # JP10
    e=$OUT/longdec
    rm -rf "$e"
    mkdir -p "$e"
    awk -v dir="$e" 'BEGIN {
        half["f64"] = "1.00000000000000011102230246251565404236316680908203125"
        half["f32"] = "1.000000059604644775390625"
        n["f64"] = "double"; n["f32"] = "float"
        for (t in half) {
            zeros = half[t]
            while (length(zeros) < 398) zeros = zeros "0"
            list = zeros "0, " zeros "1, -" zeros "0, -" zeros "1"
            jp10 = jp10 sprintf("%s%s : %s[4] = { %s }\n", jp10 == "" ? "data    " : "        ", t "s", t, list)
            if (t == "f32") gsub(/[01](,|$)/, "&f", list)
            gsub(/,f/, "f,", list)
            c = c sprintf("static const %s %ss[4] = { %s };\n", n[t], t, list)
        }
        print "program longdec\n\n" jp10 "\nfunctions\n    start()\n\ncode\nfunction start {\n    regs  rsi p : reads *f64\n          rsi q : reads *f32\n\n    lea f64s, p\n    mov ask write(1, p as reads *u8, 32), _\n    lea f32s, q\n    mov ask write(1, q as reads *u8, 16), _\n    ask exit_group(0)\n}" > dir "/longdec.j10"
        print "#include <stdio.h>\n" c "int main(void) { fwrite(f64s, 1, 32, stdout); fwrite(f32s, 1, 16, stdout); return 0; }" > dir "/c.c"
    }'
    gcc -std=c99 -o "$e/c" "$e/c.c" 2> "$e/err" && "$e/c" > "$e/want" && [ "$(wc -c < "$e/want")" = 48 ] \
        || { why="constants of 399 characters: no answer from gcc: $(head -1 "$e/err")"; return 1; }
    $1 build "$e/longdec.j10" 2> "$e/err" || { why="constants of 399 characters are refused: $(cut -c1-200 "$e/err" | head -1)"; return 1; }
    "$e/longdec" > "$e/got"
    cmp -s "$e/got" "$e/want" || { why="constants of 399 characters are not what gcc makes of them: $(cmp "$e/got" "$e/want" 2>&1 | sed 's/.*: //')"; return 1; }
}
check_decimals() {   # JP10: decimals against C, and decimal printing (stage 8)
    check_long_decimals "$1" || return 1
    i=1
    while [ -f "$OUT/dec/dec$i.j10" ]; do
        $1 build "$OUT/dec/dec$i.j10" 2> /dev/null || { why="decimal program $i does not build"; return 1; }
        "$OUT/dec/dec$i"
        status=$?
        [ "$status" -eq 0 ] || { why="decimal program $i: case $status: $(sed -n "${status}p" "$OUT/dec/dec$i.cases")"; return 1; }
        i=$((i + 1))
    done
    for i in 1 2; do
        $1 build "$OUT/print/dec$i.j10" 2> /dev/null || { why="decimal print program $i does not build"; return 1; }
        "$OUT/print/dec$i" > "$OUT/decprint.out" 2> "$OUT/decprint.err"
        cmp -s "$OUT/decprint.out" "$OUT/print/dec$i.out" && cmp -s "$OUT/decprint.err" "$OUT/print/dec$i.err" \
            || { why="decimal print program $i: $(diff "$OUT/decprint.out" "$OUT/print/dec$i.out" | head -2 | tr '\n' ' ')"; return 1; }
    done
    return 0
}

# Stage 9: the libraries written in JP10, quickly: the walk against find
# on the difficult folder, and the sorts against C.  The full tests are in
# section 23; this is what broken copies must fail.
# Only the texts a program uses go into it, each once: the strings of
# tests/libs7/texts say which those are.
check_texts() {     # JP10 [KIND]
    set -- "$1" "${2:-normal}" tests/libs7/texts/texts
    case $2 in
        junk)  $TEST_ENV $1 build $3.j10 2> "$OUT/texts.err" ;;
        check) $1 build --check $3.j10 2> "$OUT/texts.err" ;;
        *)     $1 build $3.j10 2> "$OUT/texts.err" ;;
    esac || { why="tests/libs7/texts does not build: $(tail -1 "$OUT/texts.err")"; return 1; }
    $3 > "$OUT/texts.got" 2>&1
    cmp -s "$OUT/texts.got" $3.out || { why="tests/libs7/texts prints something else"; return 1; }
    cat $3.j10 tests/libs7/texts/words.j10 | grep -v '^#' | grep -o '"in: [^"]*"' | tr -d '"' | sort > "$OUT/texts.want"
    tr '\0' '\n' < $3 | grep -a '^in: \|^out: ' | sort > "$OUT/texts.has"
    cmp -s "$OUT/texts.has" "$OUT/texts.want" \
        || { why="tests/libs7/texts has other texts in it: $(diff "$OUT/texts.want" "$OUT/texts.has" | sed -n 2,3p | tr '\n' ' ')"; return 1; }
    # a name that only an assembler macro makes
    $1 build tests/libs7/textmacro/textmacro.j10 2> "$OUT/texts.err" \
        && [ "$(tests/libs7/textmacro/textmacro)" = two ] \
        || { why="tests/libs7/textmacro: a text named by a macro is missing: $(head -1 "$OUT/texts.err")"; return 1; }
    return 0
}

check_libs() {   # JP10
    j10=$1
    L9="$OUT/libs"
    mkdir -p "$L9"
    if [ ! -d "$L9/difficult" ]; then
        sh tests/dupes-scripts/make-folder.sh "$L9/difficult" difficult 2> /dev/null
        find "$L9/difficult" -printf '%y %d %p\0' 2> /dev/null | sed -z 's/^[pscb] /o /' \
            | LC_ALL=C awk 'BEGIN { RS = "\0"; ORS = "\0" } { if (length($0) - index($0, $3) + 1 < 4096) print }' \
            | sort -z > "$L9/find.list"
        for set in "i64 1000 random" "i64 17 reversed" "f64 1000 random" "text 1000 random" \
                   "rec 300 random" "rec 100 few"; do
            set -- $set
            mkdir -p "$L9/$1-$2-$3"
            writes sortagree "$L9/$1-$2-$3" "$1" "$2" "$3" 5
        done
    fi
    check_texts "$j10" || return 1
    $j10 build tests/files/walkprint.j10 2> /dev/null || { why="walkprint does not build"; return 1; }
    tests/files/walkprint "$L9/difficult" > "$L9/walk.bin" 2> /dev/null
    grep -zav '^e ' "$L9/walk.bin" | sort -z > "$L9/walk.list"
    cmp -s "$L9/find.list" "$L9/walk.list" || { why="the walk differs from find"; return 1; }
    $j10 build tests/process/processdrive.j10 2> /dev/null && $j10 build tests/process/withc.j10 2> /dev/null \
        || { why="processdrive or withc does not build"; return 1; }
    sh tests/process/compare.sh tests/process/processdrive tests/tools/proctell tests/process/withc \
        "$L9/process" > "$L9/process.out" 2>&1
    why=$(sed -n 's/^FAIL //p' "$L9/process.out" | head -1)
    [ -z "$why" ] && grep -q '^pass in a program that uses C' "$L9/process.out" \
        || { why="process: ${why:-compare.sh did not end}"; return 1; }
    $j10 build tests/hash/hashcheck.j10 2> /dev/null || { why="hashcheck does not build"; return 1; }
    [ -f "$L9/hash.want" ] || writes hashagree "$L9"
    tests/hash/hashcheck "$L9/hash.data" 2> /dev/null | cmp -s - "$L9/hash.want" \
        || { why="the hash differs from C"; return 1; }
    $j10 build tests/wide/widecheck.j10 2> /dev/null || { why="widecheck does not build"; return 1; }
    [ -f "$L9/wide.want" ] || writes wideagree "$L9" 20000 7 > /dev/null
    tests/wide/widecheck "$L9/wide.data" 2> /dev/null | cmp -s - "$L9/wide.want" \
        || { why="the high half of a multiply differs from C"; return 1; }
    $j10 build tests/bitops/bitopscheck.j10 2> /dev/null || { why="bitopscheck does not build"; return 1; }
    [ -f "$L9/bitops.want" ] || writes bitopsagree "$L9" 20000 7 > /dev/null
    tests/bitops/bitopscheck "$L9/bitops.data" 2> /dev/null | cmp -s - "$L9/bitops.want" \
        || { why="the bits counted, set, cleared or flipped differ from C"; return 1; }
    $j10 build tests/strbuf/strbufdrive.j10 2> /dev/null || { why="strbufdrive does not build"; return 1; }
    [ -f "$L9/steps" ] || writes strbufagree "$L9" 20000 3
    tests/strbuf/strbufdrive "$L9/steps" > "$L9/strbuf.got" 2> "$L9/strbuf.err"
    cmp -s "$L9/strbuf.got" "$L9/want" && grep -qx 'pieces left 0' "$L9/strbuf.err" \
        || { why="strbuf differs from the C model: $(cat "$L9/strbuf.err")"; return 1; }
    $j10 build tests/sort/sortcheck.j10 2> /dev/null || { why="sortcheck does not build"; return 1; }
    for d in "$L9"/*-*-*/; do
        kind=$(basename "$d")
        kind=${kind%%-*}
        tests/sort/sortcheck "$kind" "$d/sort.in" > "$L9/sort.got" 2> "$L9/sort.err"
        cmp -s "$L9/sort.got" "$d/sort.want" || { why="sort differs from C on $(basename "$d")"; return 1; }
        grep -qx 'pieces left 0' "$L9/sort.err" || { why="sort leaves pieces on the heap"; return 1; }
    done
    return 0
}

# Stage 8: calls to C.  csort against sort -n, the C call programs, the
# program that uses jp10 header's description of mylib, and C's exit.
check_c() {   # JP10
    $1 build tests/csort.j10 2> /dev/null || { why="csort does not build"; return 1; }
    tests/csort "$OUT/csort/random" > "$OUT/csort.out" 2> /dev/null
    cmp -s "$OUT/csort.out" "$OUT/csort/random.want" || { why="csort differs from sort -n"; return 1; }
    i=1
    while [ -f "$OUT/cagree/cagree$i.j10" ]; do
        LIBRARY_PATH="$OUT/cagree" $1 build "$OUT/cagree/cagree$i.j10" 2> /dev/null \
            || { why="C call program $i does not build"; return 1; }
        LD_LIBRARY_PATH="$OUT/cagree" "$OUT/cagree/cagree$i"
        status=$?
        [ "$status" -eq 0 ] || { why="C call program $i: case $status: $(sed -n "${status}p" "$OUT/cagree/cagree$i.cases")"; return 1; }
        i=$((i + 1))
    done
    # mylib is found through pkg-config: without it, this part cannot run
    if [ $HAVE_PKG = yes ]; then
        PKG_CONFIG_PATH=tests/header $1 header mylib mylib/mylib.h mylib > "$OUT/header/mylib.got" 2> /dev/null
        cmp -s "$OUT/header/mylib.got" tests/header/mylib.expected \
            || { why="jp10 header on mylib: $(diff tests/header/mylib.expected "$OUT/header/mylib.got" | sed -n 2,3p | tr '\n' ' ')"; return 1; }
        PKG_CONFIG_PATH=tests/header $1 build "$OUT/header/use.j10" 2> /dev/null \
            || { why="the mylib program does not build"; return 1; }
        LD_LIBRARY_PATH="$OUT/header" "$OUT/header/use" > "$OUT/header/use.got" 2> /dev/null
        cmp -s "$OUT/header/use.got" tests/header/use.expected || { why="the mylib program: $(diff tests/header/use.expected "$OUT/header/use.got" | head -3 | tr '\n' ' ')"; return 1; }
    fi
    LIBRARY_PATH="$OUT/widen" $1 build "$OUT/widen/widen.j10" 2> /dev/null \
        || { why="widen does not build"; return 1; }
    LD_LIBRARY_PATH="$OUT/widen" "$OUT/widen/widen" > "$OUT/widen.got" 2> /dev/null
    cmp -s "$OUT/widen.got" tests/widen/widen.expected \
        || { why="widen: $(diff tests/widen/widen.expected "$OUT/widen.got" | head -3 | tr '\n' ' ')"; return 1; }
    LIBRARY_PATH="$OUT/nocallback" JP10_TEST_BUILD=1 $1 build "$OUT/nocallback/nocallback.j10" 2> /dev/null \
        || { why="nocallback does not build"; return 1; }
    LD_LIBRARY_PATH="$OUT/nocallback" "$OUT/nocallback/nocallback" > "$OUT/nocallback.got" 2> /dev/null
    cmp -s "$OUT/nocallback.got" tests/nocallback/nocallback.expected || { why="nocallback: a callback of 0 is not 0"; return 1; }
    $1 build tests/cprint.j10 2> /dev/null || { why="cprint does not build"; return 1; }
    tests/cprint > "$OUT/cprint.out" 2> /dev/null
    cmp -s "$OUT/cprint.out" tests/cprint.expected \
        || { why="cprint: printf and print out of order: $(tr '\n' ' ' < "$OUT/cprint.out")"; return 1; }
    $1 build tests/cexit.j10 2> /dev/null || { why="cexit does not build"; return 1; }
    tests/cexit > "$OUT/cexit.out"
    status=$?
    [ "$status" -eq 3 ] && [ "$(cat "$OUT/cexit.out")" = "bye 3" ] \
        || { why="cexit: status $status, printed '$(cat "$OUT/cexit.out")'"; return 1; }
    return 0
}

check_term() {   # JP10: the menu leaves the terminal as it found it
    $1 build tests/menu.j10 2> /dev/null || { why="menu does not build"; return 1; }
    tests/tools/ptyrun "$OUT/term.out" tests/term/menu_q.script tests/menu > "$OUT/term.res" 2>&1
    grep -qx "settings same" "$OUT/term.res" || { why="menu: $(cat "$OUT/term.res")"; return 1; }
    return 0
}

check_runs() {
    for item in $RUN_PROGRAMS; do
        name=${item%:*}
        want=${item#*:}
        for build in normal test; do
            if [ $build = test ]; then
                $TEST_ENV $1 build "tests/$name.j10" 2> "$OUT/runs.err" || { why="$name does not build as a test build"; return 1; }
                grep -q "this is a test build" "$OUT/runs.err" || { why="the test build of $name did not say so"; return 1; }
            else
                $1 build "tests/$name.j10" 2> "$OUT/runs.err" || { why="$name does not build"; return 1; }
            fi
            "./tests/$name" > "$OUT/runs.out" 2> "$OUT/runs.stderr"
            status=$?
            [ "$status" -eq "$want" ] || { why="$name ($build build) exited with $status, not $want"; return 1; }
            cmp -s "$OUT/runs.out" "tests/$name.expected" || { why="$name ($build build) printed something else"; return 1; }
            cmp -s "$OUT/runs.stderr" "$(stderr_of $name)" || { why="$name ($build build) wrote something else to standard error"; return 1; }
        done
    done
    return 0
}

# Data: items, cat on a file that crosses its buffer, the struct layouts
# and the memory programs, in the normal build.
check_data() {
    $1 build tests/items.j10 2> /dev/null || { why="items does not build"; return 1; }
    ./tests/items || { why="items exited with $?"; return 1; }
    $1 build tests/cat.j10 2> /dev/null || { why="cat does not build"; return 1; }
    rm -f "$OUT/cat.in"
    writes bytes "$OUT/cat.in" 70001 3
    ./tests/cat "$OUT/cat.in" > "$OUT/cat.out" && cmp -s "$OUT/cat.in" "$OUT/cat.out" \
        || { why="cat copied 70001 bytes wrongly"; return 1; }
    i=1
    while [ "$i" -le "$LAYOUT_PROGRAMS" ]; do
        src="$OUT/layout/layout$i"
        $1 build "$src.j10" 2> /dev/null || { why="layout program $i does not build"; return 1; }
        "$src" > "$OUT/layout.j10.bytes"
        cmp -s "$OUT/layout.j10.bytes" "$OUT/layout.c$i.bytes" \
            || { why="layout program $i lays out its structs unlike C"; return 1; }
        i=$((i + 1))
    done
    i=1
    while [ "$i" -le "$MEMORY_PROGRAMS" ]; do
        src="$OUT/mem/mem$i"
        $1 build "$src.j10" 2> /dev/null || { why="memory program $i does not build"; return 1; }
        "$src" 2> /dev/null || { why="memory program $i failed case $?"; return 1; }
        i=$((i + 1))
    done
    i=1
    while [ "$i" -le "$PRINT_PROGRAMS" ]; do
        src="$OUT/print/print$i"
        $1 build "$src.j10" 2> /dev/null || { why="print program $i does not build"; return 1; }
        "$src" > "$OUT/print.out" 2> "$OUT/print.err"
        cmp -s "$OUT/print.out" "$src.out" && cmp -s "$OUT/print.err" "$src.err" \
            || { why="print program $i printed something else"; return 1; }
        i=$((i + 1))
    done
    i=1
    while [ "$i" -le "$STRINGS_PROGRAMS" ]; do
        src="$OUT/str/str$i"
        $1 build "$src.j10" 2> /dev/null || { why="strings program $i does not build"; return 1; }
        "$src" 2> /dev/null || { why="strings program $i failed case $?"; return 1; }
        i=$((i + 1))
    done
    $1 build tests/wc.j10 2> /dev/null || { why="wc does not build"; return 1; }
    for f in $wc_files; do
        wc_same "$f" || { why="wc gave other numbers for $f"; return 1; }
    done
    i=1
    while [ "$i" -le "$DIVISION_PROGRAMS" ]; do
        src="$OUT/div/div$i"
        $1 build "$src.j10" 2> /dev/null || { why="division program $i does not build"; return 1; }
        "$src" 2> /dev/null || { why="division program $i failed case $?"; return 1; }
        i=$((i + 1))
    done
    i=1
    while [ "$i" -le "$POINTER_PROGRAMS" ]; do
        src="$OUT/ptr/ptr$i"
        $1 build "$src.j10" 2> /dev/null || { why="pointer program $i does not build"; return 1; }
        "$src" 2> /dev/null || { why="pointer program $i failed case $?"; return 1; }
        i=$((i + 1))
    done
    return 0
}

# --check: every test program stops with its message, or runs to the end.
check_checks() {
    for src in tests/checks/*.j10; do
        name=${src%.j10}
        $1 build --check "$src" 2> /dev/null || { why="${name#tests/checks/} does not build"; return 1; }
        "./$name" > /dev/null 2> "$OUT/check.err"
        cmp -s "$OUT/check.err" "$name.expected" || { why="${name#tests/checks/} stopped otherwise"; return 1; }
    done
    return 0
}

# Every failing program fails with its message, and every warning only warns.
check_errors() {
    for src in tests/errors/*.j10; do
        name=${src%.j10}
        if [ -f "$name.syscalls" ]; then
            JP10_SYSCALLS="$name.syscalls" $1 check "$src" > /dev/null 2> "$OUT/err.out"
        else
            $1 check "$src" > /dev/null 2> "$OUT/err.out"
        fi
        cmp -s "$OUT/err.out" "$name.expected" || { why="${name#tests/errors/} gives another message"; return 1; }
    done
    for src in tests/warnings/*.j10; do
        $1 check "$src" > /dev/null 2> "$OUT/err.out" || { why="${src#tests/warnings/} is refused"; return 1; }
        cmp -s "$OUT/err.out" "${src%.j10}.expected" || { why="${src#tests/warnings/} gives another warning"; return 1; }
    done
    return 0
}

# The register check in both directions: tests/tools/pathcheck worked out
# whether each program must be accepted or refused.
PATH_PROGRAMS=$(q 500 5000)
check_paths() {
    i=1
    while [ "$i" -le "$PATH_PROGRAMS" ]; do
        read -r want < "$OUT/paths/path$i.want"
        if $1 check "$OUT/paths/path$i.j10" > /dev/null 2> "$OUT/path.err"; then
            got=accept
        else
            got=refuse
        fi
        if [ "$want" != "$got" ]; then
            why="$OUT/paths/path$i.j10 must be ${want}ed, and jp10 ${got}d it"
            return 1
        fi
        if [ "$got" = refuse ] && ! grep -qE "has no value|destroy|needs the flags|can follow|can only follow|needs a jp first|cannot follow|cannot be used|: use j|throw away" "$OUT/path.err"; then
            why="$OUT/paths/path$i.j10 was refused for another reason: $(grep error "$OUT/path.err")"
            return 1
        fi
        i=$((i + 1))
    done
    return 0
}

# Generated functions keep their contracts, in both builds.
CONTRACT_PROGRAMS=100
check_contracts() {
    i=1
    while [ "$i" -le "$CONTRACT_PROGRAMS" ]; do
        src="$OUT/contracts/contract$i.j10"
        read -r want < "$OUT/contracts/contract$i.want"
        if [ "$want" = refuse ]; then
            # It reads a register it must keep: refused, or caught by its
            # two runs reading different junk below.
            if ! $1 build "$src" 2> "$OUT/contract.err"; then
                grep -q "has no value" "$OUT/contract.err" || { why="$src was refused for another reason: $(grep error "$OUT/contract.err")"; return 1; }
                i=$((i + 1))
                continue
            fi
        else
            $1 build "$src" 2> "$OUT/contract.err" || { why="$src is refused: $(grep error "$OUT/contract.err")"; return 1; }
        fi
        "${src%.j10}"
        status=$?
        [ "$status" -eq 0 ] || { why="$src broke its contract, or gave different results with different junk (status $status)"; return 1; }
        [ "$want" = accept ] || { why="$src reads a register it must keep, and was accepted"; return 1; }
        $TEST_ENV $1 build "$src" 2> /dev/null || { why="$src does not build as a test build"; return 1; }
        "${src%.j10}"
        status=$?
        [ "$status" -eq 0 ] || { why="$src broke its contract in the test build (status $status)"; return 1; }
        i=$((i + 1))
    done
    return 0
}

# Arguments arrive as C works them out, in both builds.
check_arguments() {
    i=1
    while [ "$i" -le "$ARG_PROGRAMS" ]; do
        src="$OUT/args/argorder$i.j10"
        for env in "" "$TEST_ENV"; do
            $env $1 build "$src" 2> "$OUT/args.err" || { why="$src is refused: $(grep error "$OUT/args.err")"; return 1; }
            "${src%.j10}"
            status=$?
            if [ "$status" -ne 0 ]; then
                n=0
                while read -r line; do
                    n=$((n + 1))
                    [ "$n" -eq "$status" ] && why="$src case $status, $line, gets a wrong value${env:+ in the test build}"
                done < "$OUT/args/argorder$i.cases"
                return 1
            fi
        done
        i=$((i + 1))
    done
    # Arguments that read each other's registers, whole numbers and
    # decimals mixed (tests/tools/argmix, seed 1): circles of xmm and
    # whole-number registers go through r11, which 1.0.1 got wrong.
    for env in "" "$TEST_ENV"; do
        $env $1 build "$OUT/args/argmix.j10" 2> "$OUT/args.err" \
            || { why="argmix is refused: $(grep error "$OUT/args.err")"; return 1; }
        "$OUT/args/argmix" > "$OUT/args/argmix.out" 2>&1 \
            || { why="argmix${env:+ in the test build}: $(head -3 "$OUT/args/argmix.out")"; return 1; }
    done
    return 0
}

# ------------------------------------------------------------------
# 8. The test-only build: the same results with junk in registers
# ------------------------------------------------------------------
section_8() {

if check_runs "$JP10"; then
    ok "the programs that run give the same results in the test build"
else
    bad "the test build" "$why"
fi

# The agreement programs too: the test build puts junk in r11 after every
# line that uses it.
i=1
agree_fail=0
while [ "$i" -le "$agree_programs" ]; do
    src="$OUT/agree/agree$i.j10"
    if ! jbuild junk "$src" 2> /dev/null || ! "$OUT/agree/agree$i"; then
        bad "agreement program $i in the test build"
        agree_fail=1
    fi
    i=$((i + 1))
done
if [ "$agree_fail" -eq 0 ]; then
    ok "agreement with C in the test build too, $agree_programs programs"
fi
}       # section 8

# ------------------------------------------------------------------
# 9. The register check in both directions
# ------------------------------------------------------------------
section_9() {

mkdir -p "$OUT/paths"
if counts=$(tests/tools/pathcheck "$OUT/paths" $PATH_PROGRAMS) && [ -n "$counts" ]; then
    if check_paths "$JP10"; then
        ok "the register check agrees with every path: $PATH_PROGRAMS programs (accept, refuse: $counts)"
    else
        bad "the register check agrees with every path" "$why"
    fi
else
    bad "the path check programs are written"
fi
}       # section 9

# ------------------------------------------------------------------
# 10. Contracts kept
# ------------------------------------------------------------------
section_10() {

mkdir -p "$OUT/contracts"
writes contract "$OUT/contracts" $CONTRACT_PROGRAMS
if check_contracts "$JP10"; then
    ok "$CONTRACT_PROGRAMS generated functions keep their contracts, and give the same results with different junk in the registers they keep, in both builds"
else
    bad "contracts kept" "$why"
fi
}       # section 10

# ------------------------------------------------------------------
# 11. Arguments loaded in a safe order
# ------------------------------------------------------------------
section_11() {

mkdir -p "$OUT/args"
ARG_PROGRAMS=$(numbers argorder "$OUT/args")
writes argmix "$OUT/args" 1500 1
if check_arguments "$JP10"; then
    ok "every order of up to 4 arguments, mixed calls, and 1,500 calls whose whole-number and decimal arguments read each other's registers arrive as C works them out"
else
    bad "arguments loaded in a safe order" "$why"
fi

if check_jumps $JP10; then
    ok "every jump leaving a loop by break, break NAME or continue goes the right way, inside and outside preserve ($(wc -l < "$OUT/jumps/jumps.want") cases)"
else
    bad "jumps leaving a loop" "$why"
fi
}       # section 11

# ------------------------------------------------------------------
# 12. Broken copies of jp10 are caught
# ------------------------------------------------------------------
section_12() {

# jp10 learn (after stage 9), quickly, for the broken copies: what it writes
# for eight lessons, the C library calls and the faults of 2.0 (only with gcc $LEARN_GCC, which
# made the .expected files), and 300 inputs of each against the C; then the
# 500 random functions, 100 inputs each
check_learn() {     # JP10
    case $1 in /*) lj=$1 ;; *) lj=$PWD/$1 ;; esac
    ld="$OUT/learn-check"
    rm -rf "$ld"
    mkdir -p "$ld"
    # its folder in TMPDIR goes, also when gcc refuses the C: first,
    # as a copy that leaves it would leave one in /tmp for each lesson
    mkdir "$ld/tmp"
    TMPDIR=$PWD/$ld/tmp "$lj" learn tests/learn/broken.c > /dev/null 2>&1
    [ $? = 1 ] && [ -z "$(ls -A "$ld/tmp")" ] || { why="jp10 learn leaves its folder behind"; return 1; }
    for each in long missing refused; do
        [ "$each$ROOT_USER" != refusedyes ] || continue
        why="$each: $(sh tests/learnstart.sh "$lj" "$ld/start" "$each" 2>&1)" || return 1
    done
    for each in inline clone nameless jump multiply unnamed longcall second twonames longtype keptnote ownnote widecast divisor multiple folder bits; do
        why="$each: $(sh tests/learncode.sh "$lj" "$ld/code" "$each" 2>&1)" || return 1
    done
    for lesson in count pairs bits widen items largest list months clib casts tophalf faults moved; do
        lsrc=learn/$lesson.c
        [ $lesson = widen ] && lsrc=tests/learn/widen.c
        [ $lesson = clib ] && lsrc=tests/learn/clib.c
        [ $lesson = casts ] && lsrc=tests/learn/casts.c
        [ $lesson = tophalf ] && lsrc=tests/learn/tophalf.c
        [ $lesson = faults ] && lsrc=tests/learn/faults.c
        [ $lesson = moved ] && lsrc=tests/learn/moved.c
        "$lj" learn "$lsrc" > "$ld/$lesson.j10" 2> /dev/null
        [ "$GCC_MAJOR" != "$LEARN_GCC" ] || cmp -s "$ld/$lesson.j10" "tests/learn/$lesson.expected" \
            || { why="jp10 learn $lsrc writes something else"; return 1; }
        tests/tools/learnagree $lesson "$ld" 300 > /dev/null 2>&1 \
            || { why="learnagree $lesson failed"; return 1; }
        (cd "$ld" && "$lj" build "drive_$lesson.j10" > /dev/null 2>&1) \
            || { why="the driver for $lesson does not build"; return 1; }
        (cd "$ld" && "./drive_$lesson" "$lesson.in") > "$ld/$lesson.got" 2>&1
        cmp -s "$ld/$lesson.got" "$ld/$lesson.want" || { why="$lesson differs from its C"; return 1; }
    done
    # the random functions (section 24): 100 inputs each, the normal build
    mkdir -p "$ld/random"
    writes cgen "$ld/random" 500
    "$lj" learn "$ld/random/rnd.c" > "$ld/random/rnd.j10" 2> "$ld/random/rnd.err"
    [ $? -le 1 ] && ! grep -q 'This is a bug in jp10 learn' "$ld/random/rnd.err" \
        || { why="jp10 learn on the random functions failed"; return 1; }
    ! grep -q "^#   why:  jp10's own check" "$ld/random/rnd.j10" \
        || { why="jp10 check refused a random function learn wrote"; return 1; }
    gcc $FORTIFY -std=c99 -O1 -DLEARN_RANDOM -I"$ld/random" -o "$ld/random/randagree" tests/tools/learnagree.c \
        -lm > /dev/null 2>&1 \
        && "$ld/random/randagree" rnd "$ld/random" 100 > /dev/null 2>&1 \
        || { why="learnagree on the random functions failed"; return 1; }
    (cd "$ld/random" && "$lj" build drive_rnd.j10 > /dev/null 2>&1) \
        || { why="the driver for the random functions does not build"; return 1; }
    (cd "$ld/random" && ./drive_rnd rnd.in) > "$ld/random/rnd.got" 2>&1
    cmp -s "$ld/random/rnd.got" "$ld/random/rnd.want" \
        || { why="a random function differs from its C"; return 1; }
    return 0
}

# the message for a library there is not names every library in lib/ (section 23)
check_liblist() {   # JP10
    why=$(sh tests/liblist.sh "$1" "$OUT/liblist" 2>&1)
}

# what jp10 build does to the files beside a source (section 13)
check_files() {     # JP10
    sh tests/build-files.sh "$1" "$OUT/build-files" > "$OUT/build-files.out" 2>&1
    why=$(sed -n 's/^FAIL //p' "$OUT/build-files.out" | head -1)
    [ -z "$why" ] && grep -q '^pass a TMPDIR' "$OUT/build-files.out"
}

# the line map (section 35)
check_map() {       # JP10
    sh tests/mapcheck.sh "$1" "$OUT/map-files" tests/map/loops.j10 tests/map/sections.j10 tests/map/away.j10 \
        tests/map/moves.j10 tests/map/cold.j10 > "$OUT/map-files.out" 2>&1
    why=$(sed -n '/^FAIL/{n;s/^ *//p;}' "$OUT/map-files.out" | head -1)
    [ "$(grep -c '^pass ' "$OUT/map-files.out")" = 5 ]
}

# what jp10 build costs (section 39): not more than 5% over what ./jp10-seed takes here
# (a broken copy is built without the sanitizers, so jp10-sanitize, which takes many
# times as much, says nothing about it)
case $JP10_SEED_ABS in *sanitize*) costs_seed=$ROOT/jp10-seed ;; *) costs_seed=$JP10_SEED_ABS ;; esac
check_costs() {     # JP10
    for cost in memory instructions; do
        [ $cost = memory ] || sh tests/costs.sh perf || continue
        why=$(sh tests/costs.sh $cost "$1" "$OUT/costs" "$costs_seed" 2>&1) || return 1
    done
}

# Each tests/mutants/NAME.mut is one deliberate mistake.  A copy of jp10
# with that mistake must fail at least one of the checks above.

mutant_checks="errors values trap elseif calltest lists notes ask instructions loud printed again words listing runs data checks arguments contracts paths heap term decimals c libs jumps files map learn guard probes deep costs liblist"

# named_check NAME: the check that tests/mutants/first.list names for that broken copy, or nothing
named_check() {
    awk -v name="$1" '$1 == name { print $2; exit }' tests/mutants/first.list
}

# The checks in the order a broken copy tries them: first the one that
# first.list names for it, then those for the file it breaks (its "file"
# line), then the rest.  Any check that fails catches it; the order only
# saves time.
mutant_tests() {   # MUT
    case $([ "$1" = unbroken ] || sed -n 's/^file //p' "$1" | head -1) in
        learn.c|learn_read.c) first=learn ;;
        map.c) first="map files" ;;
        main.c|common.c) first=files ;;     # (those that leave a folder: not in /tmp)
        lib/heap_check.j10) first=guard ;;
        lib/heap.j10) first=heap ;;
        lib/*) first="libs heap term c" ;;
        *) first= ;;
    esac
    case $1 in */deep_*|*/loops_*) first=deep ;; */values_*) first=values ;; */trap_*) first=trap ;; */elseif_*) first=elseif ;; */calltest_*) first=calltest ;; */lists_*) first=lists ;; */notes_*) first=notes ;; */ask_*) first=ask ;; */instructions_*) first=instructions ;; */loud_*) first=loud ;; */printed_*) first=printed ;; */again_*) first=again ;; */words_*) first=words ;; */listing_*) first=listing ;; */costs_*) first=costs ;; */newer_*) first=ask ;; */liblist_*) first=liblist ;; esac
    named=$(named_check "$(basename "$1" .mut)")
    # (one that is no check, as after a wrong word in that file, would be tried and fail: it would "catch")
    case " $mutant_checks " in *" $named "*) first="$named $(echo " $first " | sed "s/ $named / /")" ;; esac
    for t in $first; do echo $t; done
    for t in $mutant_checks; do
        case " $first " in *" $t "*) ;; *) echo $t ;; esac
    done
}

# Notes, never a failure, on rows of first.list that are out of date: they save no time any more.
first_list_notes() {
    no_copy= no_check=
    while read -r name check rest; do
        case $name in ''|'#'*) continue ;; esac
        [ -f "tests/mutants/$name.mut" ] || no_copy="$no_copy $name"
        case " $mutant_checks " in *" $check "*) ;; *) no_check="$no_check $name" ;; esac
    done < tests/mutants/first.list
    [ -z "$no_copy" ] || echo "note  first.list: there is no broken copy of this name:$no_copy"
    [ -z "$no_check" ] || echo "note  first.list: the check named for these does not exist:$no_check"
}

# The object files of the translator with nothing broken, one for each of src/*.c, made once.
# (Not of a file that has JP10_SYSCALLS in it, the path of a copy's own lib/.)
mutant_objects() {  # FOLDER
    rm -rf "$1"
    mkdir -p "$1"
    grep -L JP10_SYSCALLS src/*.c | xargs -P "$JOBS" -I{} sh -c '
        o=$1/$(basename "$2" .c)
        gcc -std=c99 -O1 -c -o "$o.part" "$2" 2> /dev/null && mv "$o.part" "$o.o"' - "$1" {}
    cp src/*.c src/*.h "$1/"        # what they were made from
}

# build_mutant DIR OBJECTS: DIR/broken/jp10 from DIR/*.c, as one gcc with all of them makes it.
# A file that is the same as the one in OBJECTS, with every header the same, is not compiled again.
build_mutant() {
    headers=same
    for f in "$1"/*.h; do cmp -s "$f" "$2/${f##*/}" || headers=other; done
    parts=      # (the objects, linked in the order of the files)
    for f in "$1"/*.c; do
        o=$2/$(basename "$f" .c).o
        if [ $headers = other ] || [ ! -f "$o" ] || ! cmp -s "$f" "$2/${f##*/}"; then
            o=$1/$(basename "$f" .c).o
            gcc -std=c99 -O1 -DJP10_SYSCALLS="\"$1/lib/syscalls.j10\"" -c -o "$o" "$f" || return 1
        fi
        parts="$parts ${o##*/}"
        ln -sf "$o" "$1/broken/${o##*/}" 2> /dev/null
    done
    (cd "$1/broken" && gcc -o jp10 $parts) || return 1
    (cd "$1/broken" && rm -f $parts)
}

# One broken copy, built in ROOT's $OUT/mutants: its line, on standard
# output.  It runs in the folder it is started in: the project, or a copy
# of it (below).
run_mutant() {   # MUT ROOT
    mut=$1
    short=${mut#tests/mutants/}
    short=${short%.mut}
    if [ $mut = unbroken ]; then what="an unbroken copy"; else read -r what < "$mut"; fi
    dir="$2/$OUT/mutants/$short"
    mkdir -p "$dir"
    cp src/*.c src/*.h "$dir/"
    mkdir -p "$dir/lib" "$dir/broken"
    limited "$dir/jp10" "$dir/broken/jp10"
    cp lib/*.j10 "$dir/lib/"           # a mistake may be in a library
    if [ $mut = unbroken ]; then unset JP10_BROKEN JP10_STOPPED; else broken_copy "$dir"; fi
    if [ $mut != unbroken ] && ! tests/tools/mutate "$mut" "$dir" 2> "$dir/mutate.err"; then
        bad "broken copy $short" "$(cat "$dir/mutate.err")"
        return
    fi
    if ! build_mutant "$dir" "$2/$OUT/objects" 2> "$dir/gcc.err"; then
        bad "broken copy $short builds" "$(cat "$dir/gcc.err")"
        return
    fi
    caught=""
    for test in $(mutant_tests "$mut"); do
        if ! check_$test "$dir/jp10" 2> /dev/null; then
            caught="$test: $why"
            break
        fi
    done
    named=$(named_check "$short")
    case " $mutant_checks " in
        *" $named "*) [ -z "$caught" ] || [ "$test" = "$named" ] \
            || echo "note  first.list: $short is caught by $test, not by $named" ;;
    esac
    if [ $mut = unbroken ]; then
        if [ -z "$caught" ]; then
            ok "a copy of jp10 with no mistake passes every check the broken copies are caught by"
        else
            bad "a copy of jp10 with no mistake passes every check the broken copies are caught by" "$caught"
        fi
    elif untested "broken copy: ${what#\# }" "$dir"; then :
    elif [ -n "$caught" ]; then
        ok "broken copy caught: ${what#\# } ($caught)"
    elif [ "$(mutant_tests "$mut" | head -1)" = learn ] && [ "$GCC_MAJOR" != "$LEARN_GCC" ]; then
        # one only the lessons' text shows (a comment, a changes list):
        # that comparison is gcc $LEARN_GCC's only
        skip "broken copy: ${what#\# } (not caught without the lessons' text, which is gcc $LEARN_GCC's; this is gcc ${GCC_MAJOR:-?})" \
             "gcc $LEARN_GCC"
    elif [ $ROOT_USER = yes ] && case $short in walk_stops_at_unreadable|learn_not_refused|learn_check_not_refused) ;; *) false ;; esac; then
        skip "broken copy: ${what#\# } (section 12)" "$NEED_USER"
    elif [ "$short" = costs_needless_work ] && ! sh tests/costs.sh perf; then
        skip "broken copy: ${what#\# } (section 12)" "$NEED_PERF"
    else
        bad "broken copy not caught: ${what#\# }"
    fi
}

# After a copy that failed no more are started: the run stops here anyway.
mutant_stop() {     # FOLDER NUMBER
    [ "$JP10_GO_ON" = 1 ] || ! grep -q '^FAIL  ' "$1/$2.out" || : > "$1/stop"
}

# Which broken copies run: every one, or in the quick run those of what
# changed since the last commit (the file a copy breaks, or the copy itself)
mutants=""
# (.git: in a copy without it, git would answer for a folder above, as for one that
# tests/sabotage.sh makes)
if [ $QUICK = 1 ] && [ -e .git ] && git rev-parse --git-dir > /dev/null 2>&1; then
    changed=$( (git diff --name-only HEAD; git ls-files --others --exclude-standard) 2> /dev/null)
    for mut in tests/mutants/*.mut; do
        f=$(sed -n 's/^file //p' "$mut" | head -1)
        case $f in lib/*) ;; *) f=src/$f ;; esac
        if printf '%s\n' "$changed" | grep -qxF -e "$f" -e "$mut"; then
            mutants="$mutants $mut"
        fi
    done
    [ -n "$mutants" ] || echo "note  broken copies: none belongs to what changed since the last commit; make test runs all $(echo tests/mutants/*.mut | wc -w)"
else
    mutants=$(echo tests/mutants/*.mut)     # in the shell's order, as always
    enough broken-copies $(echo $mutants | wc -w) "the broken copies"
fi
# and first one with no mistake: a check that fails for another reason, such
# as a file missing from a job's folder, would "catch" every broken copy
[ -z "$mutants" ] || mutants="unbroken $mutants"
section_want=$(echo $mutants | wc -w)       # one line for each

# Each copy's line goes to a file of its own, and the files are shown in
# order.  With more than one job, each job works in a copy of the project
# (the checks build their programs beside their sources) with a copy of
# $OUT as it is now, and takes the next copy not yet taken (mkdir is the
# lock).
rm -rf "$OUT/mutres" "$OUT/work"
mkdir -p "$OUT/mutres"
if [ -n "$mutants" ]; then
    first_list_notes
    mutant_objects "$ROOT/$OUT/objects"
fi
nmut=$(echo $mutants | wc -w)
if [ "$JOBS" -gt 1 ] && [ "$nmut" -gt 1 ]; then
    slots=$JOBS
    [ "$slots" -gt "$nmut" ] && slots=$nmut
    s=1
    while [ $s -le $slots ]; do
        W="$ROOT/$OUT/work/$s"
        mkdir -p "$W/$OUT"
        tar -cf - --exclude=./.git --exclude="./$OUT" . | (cd "$W" && tar -xf -)
        (cd "$OUT" && tar -cf - --exclude=./work --exclude=./mutants --exclude=./mutres --exclude=./objects --exclude=./tmp .) \
            | (cd "$W/$OUT" && tar -xf -)
        (
            cd "$W" || exit 1
            k=0
            for mut in $mutants; do
                k=$((k + 1))
                [ -f "$ROOT/$OUT/mutres/stop" ] && break
                mkdir "$ROOT/$OUT/mutres/$k.taken" 2> /dev/null || continue
                run_mutant "$mut" "$ROOT" > "$ROOT/$OUT/mutres/$k.out" 2>&1
                mutant_stop "$ROOT/$OUT/mutres" $k
            done
        ) &
        s=$((s + 1))
    done
    wait
else
    k=0
    for mut in $mutants; do
        k=$((k + 1))
        [ -f "$OUT/mutres/stop" ] && break
        (run_mutant "$mut" "$ROOT") > "$OUT/mutres/$k.out" 2>&1     # counted below
        mutant_stop "$OUT/mutres" $k
    done
fi
k=0
mutants_left=0
for mut in $mutants; do
    k=$((k + 1))
    [ -f "$OUT/mutres/$k.out" ] || { mutants_left=$((mutants_left + 1)); continue; }
    cat "$OUT/mutres/$k.out"
    pass=$((pass + $(grep -c '^pass  ' "$OUT/mutres/$k.out")))
    fail=$((fail + $(grep -c '^FAIL  ' "$OUT/mutres/$k.out")))
    # a skip in the copy's own shell: counted and listed here
    skipped=$((skipped + $(grep -c '^skip  ' "$OUT/mutres/$k.out")))
    skip_list="$skip_list$(sed -n 's/^skip  \(.*\) (it needs \(.*\))$/\
  - \1\
      it needs \2/p' "$OUT/mutres/$k.out")"
done
if [ -f "$OUT/mutres/stop" ] && [ $mutants_left -gt 0 ]; then
    echo "note  $mutants_left broken copies did not run, as one before them failed"
    section_want=$((section_want - mutants_left))
fi
rm -rf "$OUT/work"
}       # section 12

# ------------------------------------------------------------------
# 13. Errors from the jp10 command itself
# ------------------------------------------------------------------
section_13() {

# The two limits on memory, above: how many at once, and each translator's.
printf 'MemTotal: 32000000 kB\nMemAvailable: 9000000 kB\n' > "$OUT/meminfo"
echo 'MemAvailable: 1000 kB' > "$OUT/meminfo.little"
echo 'MemTotal: 32000000 kB' > "$OUT/meminfo.old"
limited "$OUT/bin/limit" /bin/sh
got="$(memory_jobs 12 "$OUT/meminfo") $(memory_jobs 3 "$OUT/meminfo") $(memory_jobs 12 "$OUT/meminfo.little") $(memory_jobs 12 "$OUT/meminfo.old") $("$OUT/bin/limit" -c 'ulimit -v')"
if [ "$got" = "4 3 1 12 $JP10_MEMORY" ]; then
    ok "as many jobs as cores and memory allow, and 2 GB for each translator"
else
    bad "as many jobs as cores and memory allow, and 2 GB for each translator" "$got"
fi

# Every broken copy can still be made: the text it changes is where it was.  None
# is built, so a change that moves those lines shows here, and not only in a
# full run.  First the check itself, on a small project with four that do not
# fit and one that does.
BF="$OUT/broken-fit"
rm -rf "$BF"
mkdir -p "$BF/p/apps" "$BF/p/src" "$BF/p/tests/tools" "$BF/p/tests/mutants"
cp tests/tools/mutate "$BF/p/tests/tools/"
printf 'one\ntwo\ntwo\nthree\n' > "$BF/p/apps/a.j10"
cp "$BF/p/apps/a.j10" "$BF/p/src/a.c"
fit_mut() { printf '# %s\nfile %s\nold\n%s\nnew\n%s\nend\n' "$1" "$2" "$3" "$4" > "$BF/p/tests/$1.mut"; }     # NAME FILE OLD NEW
fit_mut mutants/fits a.c one 1
fit_mut gone a.j10 four 4
fit_mut nofile b.j10 one 1
fit_mut same a.j10 one one
fit_mut twice a.j10 two 2
cat > "$BF/want" << 'END'
tests/gone.mut: its old text is not in a.j10
tests/nofile.mut: there is not one file b.j10:
tests/same.mut: it changes nothing
tests/twice.mut: its old text is more than once in a.j10
END
if ! sh tests/broken-fit.sh "$BF/p" "$BF/work" > "$BF/said" 2>&1 && sed 's/ *$//' "$BF/said" | cmp -s - "$BF/want"; then
    ok "a broken copy whose text is gone, there twice or left as it is, or whose file is gone, is found"
else
    bad "a broken copy that cannot be made is found" "$(diff "$BF/want" "$BF/said")"
fi
if sh tests/broken-fit.sh . "$BF/work" > "$BF/said" 2>&1; then
    ok "all $(cat "$BF/said") broken copies can still be made from the files as they are"
    enough broken-fit "$(cat "$BF/said")" "the broken copies that can be made"
else
    bad "a broken copy cannot be made from the files as they are: change its text with them" "$(cat "$BF/said")"
fi

# What the check at the end finds in a /tmp: what has a name of our tools, the
# lock of a server that is gone, and what a program of this run uses or was
# seen using.  Another file or folder is a note; what was there, and what
# another program uses, is nothing.
LF="$ROOT/$OUT/left"
mkdir -p "$LF/was" "$LF/.X11-unix"
sh tests/left-in-tmp.sh list "$LF" > "$OUT/left.before"
mkdir "$LF/folder" "$LF/ours" "$LF/anothers" "$LF/told"
: > "$LF/named"
: > "$LF/file"
mkdir "$LF/jp10-build-Ab12Cd"
: > "$LF/ccAb12Cd.s"
: > "$LF/tmp.Ab12Cd34Ef"
: > "$LF/cstd.asm"
echo " 999999999" > "$LF/.X7-lock"
: > "$LF/.X11-unix/X7"
(cd "$LF/ours" && exec sleep 60) &
left_pids=$!
(cd "$LF/anothers" && TMPDIR=/tmp exec sleep 60) &
left_pids="$left_pids $!"
TMPDIR="$LF/told" sleep 60 &
left_pids="$left_pids $!"
echo " $!" > "$LF/.X8-lock"
TMPDIR=/tmp sh -c 'sleep 60; :' "$LF/named" > /dev/null 2>&1 &
left_pids="$left_pids $!"
: > "$LF/.X11-unix/X8"
sleep 0.2
# A log that another program wrote and closed, and one of this run's
(TMPDIR=/tmp exec sleep 3 > "$LF/log") &
left_pids="$left_pids $!"
sleep 3 > "$LF/our-log" &
sh tests/left-in-tmp.sh watch "$OUT/left.before" "$TMPDIR" $! "$LF"
LEFT_SECONDS=1 sh tests/left-in-tmp.sh new "$OUT/left.before" "$TMPDIR" "$LF" 2>&1 | sed "s|^$LF/||" | sort > "$OUT/left.out"
kill $left_pids
wait $left_pids 2> /dev/null
printf '%s\n' .X11-unix/X7 .X7-lock ccAb12Cd.s jp10-build-Ab12Cd our-log ours tmp.Ab12Cd34Ef \
    "note: $LF/cstd.asm" "note: $LF/file" "note: $LF/folder" | LC_ALL=C sort > "$OUT/left.want"
if LC_ALL=C sort "$OUT/left.out" | cmp -s - "$OUT/left.want"; then
    ok "what a run leaves in /tmp is found, and what others have there is passed over"
else
    bad "what a run leaves in /tmp is found" "$(diff "$OUT/left.want" "$OUT/left.out")"
fi
# The same with a find that crashes, as the real one now and then does in /proc:
# twice is no matter, and three times is said, also when it was while watching
FC="$ROOT/$OUT/find-crash"
rm -rf "$FC"
mkdir -p "$FC/bin" "$FC/in"
cat > "$FC/bin/find" << END
#!/bin/sh
ulimit -c 0
case \$1 in
    /proc/*)
        echo >> "$FC/calls"
        [ \$(wc -l < "$FC/calls") -gt \$CRASHES ] || kill -ABRT \$\$ ;;
esac
exec $(command -v find) "\$@"
END
chmod +x "$FC/bin/find"
crash_new() {       # CRASHES: what "new" says, with that many
    : > "$FC/calls"
    CRASHES=$1 PATH="$FC/bin:$PATH" LEFT_SECONDS=1 \
        sh tests/left-in-tmp.sh new "$FC/list" "$TMPDIR" "$FC/in" 2>&1
}
sh tests/left-in-tmp.sh list "$FC/in" > "$FC/list"
mkdir "$FC/in/jp10-build-Ab12Cd"
said=$(crash_new 2)
if [ "$said" = "$FC/in/jp10-build-Ab12Cd" ] && [ "$(wc -l < "$FC/calls")" = 3 ]; then
    ok "a find that crashes twice is run again, and what was left is found"
else
    bad "a find that crashes twice is run again" "$(wc -l < "$FC/calls") calls: $said"
fi
said=$(crash_new 99)
: > "$FC/calls"
sleep 1 &
CRASHES=99 PATH="$FC/bin:$PATH" sh tests/left-in-tmp.sh watch "$FC/list" "$TMPDIR" $! "$FC/in"
rmdir "$FC/in/jp10-build-Ab12Cd"
watched=$(crash_new 0)
case "$said|$watched" in
    *"find crashed three times"*"|"*"find crashed three times"*)
        ok "a find that crashes three times is a mistake, also while watching" ;;
    *) bad "a find that crashes three times is a mistake, also while watching" "$said | $watched" ;;
esac
# Nothing in tests/ names /tmp, but for what tests/tmp.allowed has
in_tests=$(find Makefile tests editor/tests -path tests/out -prune -o -type f \
    ! -name '*.md' ! -name '*.expected' ! -name 'tmp.*' -print 2> /dev/null | xargs grep -lI '/tmp')
echo 'tests/tmp.sample|rm -f "/tmp/.X' > "$LF/allowed"
found=$(sh tests/left-in-tmp.sh names "$LF/allowed" tests/tmp.sample | cut -d: -f2 | tr '\n' ' ')
if [ "$found" = "2 3 4 5 " ]; then
    ok "a script that writes to /tmp by name is found"
else
    bad "a script that writes to /tmp by name is found" "lines $found"
fi
found=$(sh tests/left-in-tmp.sh names tests/tmp.allowed $in_tests)
if [ -z "$found" ] && [ -n "$in_tests" ]; then
    ok "no test script writes to /tmp by name"
else
    bad "no test script writes to /tmp by name" "$(printf '%s\n' "$found" | head -20)" \
        "(write to \$TMPDIR or tests/out; tests/tmp.allowed has the few that must)"
fi

command_error "a file that does not end in .j10" 1 \
"jp10: error: tests/hello.expected does not end in .j10
    JP10 source files end in .j10." \
    -- $JP10 check tests/hello.expected

mkdir -p "$OUT/folder/hello"
cp tests/hello.j10 "$OUT/folder/hello.j10"
# A folder opens as a file does; it was read as an empty one, "the file
# must start with: program NAME" (found in stage 10).
mkdir -p "$OUT/folder/game.j10" "$OUT/folder/uses/box.j10"
for spec in "build $OUT/folder/hello" "run $OUT/folder/game.j10" "check $OUT/folder/game.j10" "asm $OUT/folder"; do
    command_error "jp10 ${spec%% *} on a folder" 1 \
"jp10: error: ${spec#* } is a folder, not a file
    Name the .j10 file to use, such as ${spec#* }/NAME.j10." \
        -- $JP10 $spec
done
printf 'program p\nuse box\n' > "$OUT/folder/uses/p.j10"
command_error "a library that is a folder" 1 \
"jp10: error: $OUT/folder/uses/box.j10 is a folder, not a file
    Name the .j10 file to use, such as $OUT/folder/uses/box.j10/NAME.j10." \
    -- $JP10 check "$OUT/folder/uses/p.j10"

command_error "a program whose name is taken by a folder" 1 \
"jp10: error: cannot make the program $OUT/folder/hello: there is a folder of that name
    The program goes beside $OUT/folder/hello.j10, named after it.  Rename the folder, or the .j10 file." \
    -- $JP10 build "$OUT/folder/hello.j10"

# jp10 build writes over no file it did not make, and deletes none
sh tests/build-files.sh "$JP10_ABS" "$OUT/build-files" > "$OUT/build-files.out" 2>&1
while IFS= read -r line; do
    case $line in
        "pass "*) ok "build: ${line#pass }" ;;
        "skip strace "*) skip "build: ${line#skip strace }" "strace (Debian and Ubuntu: apt install strace)" 8 ;;
        "skip "*) skip "build: ${line#skip 2 }" "$NEED_USER" 2 ;;
        "none "*) seed_lacks "build ${line#none }" ;;
        "FAIL "*) bad "build: ${line#FAIL }" "$(sed -n '/^FAIL /,$p' "$OUT/build-files.out" | head -20)" ;;
    esac
done < "$OUT/build-files.out"

# (nothing is started: tests/usagecheck.sh reads the scripts)
if said=$(sh tests/usagecheck.sh . 2>&1); then
    ok "every script of the tests that needs an argument has its usage as its first command ($said)"
else
    bad "every script of the tests that needs an argument has its usage as its first command" "$said"
fi
UC=$OUT/usage/tests
mkdir -p "$UC"
usage_line() { echo "[ -n \"\$$1\" ] $3|| { echo \"usage: sh tests/$2.sh DIR\" >&2; exit 2; }"; }
usage_line 1 right > "$UC/right.sh"
{ echo '# its usage: DIR'; echo 'OUT=$1'; usage_line 1 late; } > "$UC/late.sh"
usage_line 2 second > "$UC/second.sh"
usage_line 1 writes '|| : > here ' > "$UC/writes.sh"
usage_line 1 other > "$UC/name.sh"
said=$(sh tests/usagecheck.sh "$OUT/usage" 2>&1)
status=$?
said=$(echo $(echo "$said" | cut -d: -f1))
if [ "$status $said" = "1 tests/late.sh tests/name.sh tests/second.sh tests/writes.sh" ]; then
    ok "a script without that line is reported, and not started"
else
    bad "a script without that line is reported, and not started" "status $status: $said"
fi

command_error "a file that does not exist" 1 \
"jp10: error: cannot open tests/nothing.j10
    Check the file name and that you can read it." \
    -- $JP10 check tests/nothing.j10

check_without_declarations() {
    JP10_SYSCALLS=tests/nothing.syscalls $JP10 check tests/hello.j10
}
command_error "a missing declarations file" 1 \
"jp10: error: cannot open tests/nothing.syscalls
    Check the file name and that you can read it." \
    -- check_without_declarations

cp tests/hello.j10 "$OUT/it's.j10"
command_error "a file name with a ' in it" 1 \
"jp10: error: the file name $OUT/it's.j10 contains a ' character
    Rename the file without it." \
    -- $JP10 build "$OUT/it's.j10"

if [ $IS_SEED = no ]; then
command_error "an unknown command" 2 \
"usage: jp10 build FILE   translate, assemble and link
       jp10 run FILE     build, then run; arguments after FILE go to it
       jp10 time FILE    build, run, and show where the time went, line by line
       jp10 asm FILE     show each source line with its assembly
       jp10 check FILE   report mistakes without building
       for the editor: jp10 regs FILE [LINE], jp10 names FILE,
       jp10 where FILE LINE NAME
       jp10 header NAME HEADER [PKG]   a description file for a C library
       jp10 header --again FILE        that file again, for the version installed
       jp10 users [--check] NAME [FOLDER ...]   where a library's public NAME is used
       jp10 public LIBRARY                      a library's public declarations
       jp10 notes FILE                         what the program has and does not need
       jp10 upgrade FILE                       write ask for the system calls in it
       jp10 asks [--check] FILE                all a program may ask the kernel for
       jp10 instructions                       the words of JP10, for programs to read
       jp10 learn FILE.c [NAME] [-- OPTIONS]  each C function as gcc compiled
                         it, in JP10; OPTIONS go to gcc
       jp10 --version    which JP10 this is
       build, run and asm take --check before FILE: tests while it runs" \
    -- $JP10 compile tests/hello.j10
else
    seed_lacks "an unknown command"
fi

for each in jp10 jp10-seed; do
    [ $each = jp10 ] && said=$($JP10 --version 2>&1) || said=$($JP10_SEED --version 2>&1)
    if [ "$said" = "JP10 2.1-dev" ]; then
        ok "$each --version prints JP10 2.1-dev"
    else
        bad "$each --version prints JP10 2.1-dev" "$said"
    fi
done
# lib/ says which JP10 it belongs to (docs/papers/lib-beside.md), before the first
# system call, and once
stamp=$(sed -n '/^syscall /q; s/^# This lib\/ is of //p' lib/syscalls.j10)
if [ "$stamp" = "$($JP10 --version 2>&1)" ] && [ "$stamp" = "$($JP10_SEED --version 2>&1)" ]; then
    ok "lib/syscalls.j10 says that lib/ is of the JP10 that --version prints"
else
    bad "lib/syscalls.j10 says that lib/ is of the JP10 that --version prints" "$stamp"
fi

command_error "a library given to build" 1 \
"lib/print.j10:21: error: lib/print.j10 is a library, not a program
    A program starts with program NAME and has use print.  jp10 check and jp10 asm take a library." \
    -- $JP10 build lib/print.j10

# jp10 check takes a library on its own (stage 7): nothing wrong, nothing said.
for lib in lib/print.j10 lib/strings.j10; do
    if $JP10 check "$lib" > "$OUT/libcheck.out" 2>&1 && [ ! -s "$OUT/libcheck.out" ]; then
        ok "jp10 check takes a library on its own: $lib"
    else
        bad "jp10 check takes a library on its own: $lib" "$(cat "$OUT/libcheck.out")"
    fi
done

command_error "--check with the check command" 1 \
"jp10: error: --check works with $CHECK_WITH, not check
    Write it as: jp10 build --check FILE" \
    -- $JP10 check --check tests/hello.j10

# tests/loudcheck.sh also lets a write fail when a child of what it started does the
# writing, as self/check's does (docs/papers/drop-c.md).
printf '#!/bin/sh\n"%s" "$@"\nexit $?\n' "$JP10_ABS" > "$OUT/guarded"
chmod +x "$OUT/guarded"
if ! have strace; then
    skip "a write that fails in a child of the command (section 13)" "strace (Debian and Ubuntu: apt install strace)"
elif [ ! -w /dev/full ]; then
    skip "a write that fails in a child of the command (section 13)" "/dev/full"
elif said=$(sh tests/loudcheck.sh "$PWD/$OUT/guarded" "$OUT/loud-child" 2>&1) \
     && ! echo "$said" | grep -v '^left out: jp10 time$' | grep -q .; then
    ok "a write that fails is seen when a child of the command does the writing"
else
    bad "a write that fails is seen when a child of the command does the writing" "$said"
fi

# What jp10 prints is written, or it says so and does not end with 0.
said=$(sh tests/loudcheck.sh "$JP10_ABS" "$OUT/loud" 2>&1)
status=$?
late=$(echo "$said" | sed -n 's/^skip: //p')
uncounted=$(echo "$said" | grep '^left out: jp10 time$')
said=$(echo "$said" | grep -v '^skip: \|^left out: jp10 time$')
case $status$said in
    0) ok "every command that writes reports a write that failed, and ends with 1: a full disk, room for a part, and output closed" ;;
    3*) skip "a full disk, and standard output closed, for every command (section 13)" "/dev/full" ;;
    *) bad "every command that writes reports a write that failed" "$said" ;;
esac
[ -z "$late" ] || skip "$late (section 13)" "strace (Debian and Ubuntu: apt install strace)" 0
[ $IS_SEED = yes ] || [ -z "$uncounted" ] || skip "jp10 time with its report on a full disk (section 13)" "a Linux that lets this user count" 0
# tests/order.sh, which says in which order these sections run
order_is() {        # ONLY FAILED FIRST WANTED
    got=$(sh tests/order.sh list "1 2 3 5 8 9 10 11 12 13 22" "$1" "$2" "$3" 2>&1)
    [ "$got" = "$4" ] || order_bad="$order_bad
only '$1', failed '$2', first '$3': $got"
}
order_bad=""
order_is "" "" "" "1 2 3 5 8 9 10 11 12 13 22"
order_is "" "13 9" "22 2" "13 9 5 22 2 1 3 8 10 11 12"
order_is "" "12" "3" "5 9 10 11 12 1 3 2 8 13 22"
order_is "" "99 2 2" "2" "2 1 3 5 8 9 10 11 12 13 22"
order_is "3 13" "9 13" "" "13 1 3"
order_is "12" "" "11" "11 5 9 10 12"
order_is "2 15" "" "" "order.sh: JP10_SECTIONS: there is no section 15"
order_is "" "" "15" "order.sh: JP10_FIRST: there is no section 15"
order_is "2" "" "3" "order.sh: JP10_FIRST has section 3, and JP10_SECTIONS does not"
rm -f "$OUT/failed-list"
for each in "failed 12:12" "failed 7:7 12" "failed 12:7 12" "passed 2:7 12" "passed 12:7" "passed 7:"; do
    sh tests/order.sh ${each%% *} "$OUT/failed-list" $(echo "${each#* }" | cut -d: -f1)
    got=$(echo $(cat "$OUT/failed-list"))
    [ "$got" = "${each#*:}" ] || order_bad="$order_bad
$each: the file has '$got'"
done
if [ -z "$order_bad" ]; then
    ok "the order of the sections: those that failed, those given, the rest, each after what it needs; and what failed is remembered"
else
    bad "the order of the sections" "$order_bad"
fi
}       # section 13

# ------------------------------------------------------------------
# 14. --check
# ------------------------------------------------------------------
section_14() {

# Each tests/checks/NAME.j10 is built with --check.  If NAME.expected
# holds a message, the program must stop with it on stderr and status
# 101; if it is empty, the program must run to the end with status 0.
for src in tests/checks/*.j10; do
    name=${src%.j10}
    short=${name#tests/checks/}
    if ! jbuild check "$src" 2> "$OUT/check.err"; then
        bad "check $short builds" "$(cat "$OUT/check.err")"
        continue
    fi
    "./$name" > /dev/null 2> "$OUT/check.err"
    status=$?
    if [ -s "$name.expected" ]; then
        want=101
    else
        want=0
    fi
    if [ "$status" -ne "$want" ]; then
        bad "check $short exits with $want" "it exited with $status: $(cat "$OUT/check.err")"
    elif ! cmp -s "$OUT/check.err" "$name.expected"; then
        bad "check $short" "$(diff "$name.expected" "$OUT/check.err")"
    elif [ "$want" -eq 101 ]; then
        ok "check $short: $(cat "$name.expected")"
    else
        ok "check $short: runs to the end"
    fi
done

# Good programs give the same output and status with --check.
for name in hello text escapes sum flow names calls system preserve restores asm_block pointers libnames; do
    jbuild normal tests/$name.j10 2> /dev/null && "./tests/$name" > "$OUT/plain.out" 2>&1
    plain=$?
    if ! jbuild check tests/$name.j10 2> "$OUT/check.err"; then
        bad "$name builds with --check" "$(cat "$OUT/check.err")"
        continue
    fi
    "./tests/$name" > "$OUT/check.out" 2>&1
    status=$?
    if [ "$status" -eq "$plain" ] && cmp -s "$OUT/plain.out" "$OUT/check.out"; then
        ok "$name gives the same output and status with --check"
    else
        bad "$name gives the same output and status with --check" \
            "status $plain without, $status with" "$(diff "$OUT/plain.out" "$OUT/check.out")"
    fi
done

# The tests leave no trace: with --check, jp10 asm shows pushfq before
# each test and popfq after it, in matching pairs.
$JP10 asm --check tests/checks/flags_kept.j10 > "$OUT/check.lst"
pushes=$(grep -c "pushfq" "$OUT/check.lst")
pops=$(grep -c "popfq" "$OUT/check.lst")
if [ "$pushes" -gt 0 ] && [ "$pushes" -eq "$pops" ]; then
    ok "--check keeps the flags around each of its $pushes tests"
else
    bad "--check keeps the flags around each test" "$pushes pushfq, $pops popfq"
fi
}       # section 14

# ------------------------------------------------------------------
# 16. The print and strings libraries
# ------------------------------------------------------------------
section_16() {

# print: tests/tools/printagree writes prints and eprints of random and
# edge values of every type, with width, hex and char, from every
# register, memory and constants, and lines longer than the buffer; what
# printf gives is in printN.out and printN.err.  strings:
# tests/tools/stragree checks every function against a model in C, with
# guard bytes around every copy.  Both in every build.
for kind in normal junk check; do
    lib_fail=0
    i=1
    while [ "$i" -le "$PRINT_PROGRAMS" ]; do
        src="$OUT/print/print$i"
        jbuild $kind "$src.j10" 2> "$OUT/lib.err"
        if [ $? -ne 0 ]; then
            bad "print program $i builds ($kind)" "$(cat "$OUT/lib.err")"
            lib_fail=1
        else
            "$src" > "$OUT/print.out" 2> "$OUT/print.err"
            status=$?
            if [ "$status" -ne 0 ] || ! cmp -s "$OUT/print.out" "$src.out" \
               || ! cmp -s "$OUT/print.err" "$src.err"; then
                bad "print program $i agrees with printf ($kind build)" "status $status" \
                    "$(cmp "$OUT/print.out" "$src.out")" "$(cmp "$OUT/print.err" "$src.err")"
                lib_fail=1
            fi
        fi
        i=$((i + 1))
    done
    [ "$lib_fail" -eq 0 ] && ok "print and eprint agree with printf: $print_values values in $PRINT_PROGRAMS programs ($kind build)"

    # Decimals (stage 8): plain and at 0 to 17 places, f64 by print and
    # f32 by eprint, against printf and strtod.
    lib_fail=0
    for i in 1 2 3 4 5 6 7 8 9 10; do
        src="$OUT/print/dec$i"
        jbuild $kind "$src.j10" 2> "$OUT/lib.err"
        if [ $? -ne 0 ]; then
            bad "decimal print program $i builds ($kind)" "$(cat "$OUT/lib.err")"
            lib_fail=1
        else
            "$src" > "$OUT/print.out" 2> "$OUT/print.err"
            status=$?
            if [ "$status" -ne 0 ] || ! cmp -s "$OUT/print.out" "$src.out" \
               || ! cmp -s "$OUT/print.err" "$src.err"; then
                bad "decimal print program $i agrees with printf ($kind build)" "status $status" \
                    "$(diff "$OUT/print.out" "$src.out" | head -4)" \
                    "$(diff "$OUT/print.err" "$src.err" | head -4)"
                lib_fail=1
            fi
        fi
    done
    [ "$lib_fail" -eq 0 ] && ok "decimals print as printf does: $dec_print_values values, plain and at 0-17 places ($kind build)"

    lib_fail=0
    i=1
    while [ "$i" -le "$STRINGS_PROGRAMS" ]; do
        src="$OUT/str/str$i"
        jbuild $kind "$src.j10" 2> "$OUT/lib.err"
        if [ $? -ne 0 ]; then
            bad "strings program $i builds ($kind)" "$(cat "$OUT/lib.err")"
            lib_fail=1
        else
            "$src" 2> "$OUT/lib.err"
            status=$?
            if [ "$status" -ne 0 ]; then
                n=0
                while read -r line; do
                    n=$((n + 1))
                    [ "$n" -eq "$status" ] && case_text=$line
                done < "$src.cases"
                bad "strings program $i ($kind build)" "case $status: $case_text" "see $src.j10"
                lib_fail=1
            fi
        fi
        i=$((i + 1))
    done
    [ "$lib_fail" -eq 0 ] && ok "strings agrees with a model in C: $str_cases cases in $STRINGS_PROGRAMS programs ($kind build)"
done

# Errors and warnings in a library name the library's file, and a
# library function no program reaches gives no warning.  Libraries come
# from the built-in folder, so this uses a copy of jp10 whose folder is
# filled, case by case, with the faulty libraries in tests/libs/CASE.
mkdir -p "$OUT/libs"
cp lib/syscalls.j10 "$OUT/libs/"

# lib_case CASE PROGRAM STATUS TEXT DESCRIPTION: with the libraries of
# tests/libs/CASE, jp10 check PROGRAM exits with STATUS and says TEXT.
lib_case() {
    cp lib/print.j10 lib/strings.j10 "$OUT/libs/"
    cp tests/libs/$1/*.j10 "$OUT/libs/"
    "$OUT/libs/jp10" check "tests/libs/$2.j10" 2> "$OUT/libs.err"
    status=$?
    if [ "$status" -eq "$3" ] && grep -qF -- "$4" "$OUT/libs.err"; then
        ok "$5"
    else
        bad "$5" "status $status" "$(cat "$OUT/libs.err")"
    fi
}

if gcc -std=c99 -O1 -DJP10_SYSCALLS="\"$PWD/$OUT/libs/syscalls.j10\"" -o "$OUT/libs/jp10" src/*.c; then
    lib_case warning use_print 0 "$OUT/libs/print.j10:9: warning: spare is in the uses of print_text" \
        "a warning in a library names the library's file and line"
    if grep -q print_unused "$OUT/libs.err"; then
        bad "a library function no program reaches gives no warning" "$(cat "$OUT/libs.err")"
    else
        ok "a library function no program reaches gives no warning"
    fi
    lib_case error use_strings 1 "$OUT/libs/strings.j10:10: error: nothing is not declared" \
        "an error in a library names the library's file and line"
    lib_case use use_print 1 "tests/libs/use_print.j10:2: error: the print library uses strings, so this program needs use strings too" \
        "a library may use another library, and the program must name it too"
    lib_case start use_print 1 "$OUT/libs/print.j10:7: error: a library has no start" \
        "a library has no start"
    lib_case header use_print 1 "$OUT/libs/print.j10:2: error: this file must start with: library print" \
        "a library file must start with its own name"
else
    bad "a copy of jp10 for the faulty libraries builds"
fi
# print_failed and eprint_failed (2.0): the first error since the program started.
if check_printed "$JP10_ABS"; then
    ok "print_failed gives the first error of the whole program, for each output, in 3 builds and with C"
else
    bad "print_failed gives the first error of the whole program" "$why"
fi
if have strace; then
    if check_again "$JP10_ABS"; then
        ok "print writes again what a signal interrupted, goes on after a part, and keeps any other error; also with C"
    else
        bad "print writes again what a signal interrupted" "$why"
    fi
else
    skip "print, when a signal interrupts its writes (section 16)" "strace (Debian and Ubuntu: apt install strace)"
fi
}       # section 16

# ------------------------------------------------------------------
# 17. bits, from docs/getting-started.md
# ------------------------------------------------------------------
section_17() {

# bits_case ARGUMENT STATUS OUTPUT: what bits prints, on its standard
# output and standard error together, and its status.
bits_case() {
    ./tests/bits "$1" > "$OUT/bits.out" 2>&1
    status=$?
    if [ "$status" -eq "$2" ] && [ "$(cat "$OUT/bits.out")" = "$3" ]; then
        ok "bits $1: $3"
    else
        bad "bits $1" "status $status, wanted $2" "got:    $(cat "$OUT/bits.out")" "wanted: $3"
    fi
}
if jbuild normal tests/bits.j10 2> "$OUT/bits.err"; then
    bits_case 0 0 ".... .... .... .... .... .... .... .... .... .... .... .... .... .... .... ...."
    bits_case 1 0 ".... .... .... .... .... .... .... .... .... .... .... .... .... .... .... ...*"
    bits_case 4096 0 ".... .... .... .... .... .... .... .... .... .... .... .... ...* .... .... ...."
    bits_case 18446744073709551615 0 "**** **** **** **** **** **** **** **** **** **** **** **** **** **** **** ****"
    bits_case 18446744073709551616 1 "bits: too big"
    bits_case abc 1 "bits: not a number"
else
    bad "bits builds" "$(cat "$OUT/bits.err")"
fi
}       # section 17

# ------------------------------------------------------------------
# 18. The code in docs/
# ------------------------------------------------------------------
section_18() {

# tests/tools/doccheck sorts every code block of docs/*.md.  A whole
# program is built and run as docs/examples/run.txt says, and its output
# compared with docs/examples/NAME.out if there is one.  Any other piece
# must appear, line for line, in a program under docs/examples, and
# every one of those is built.  A piece that only shows a form, with ...
# or a word in capitals no example uses, is skipped and listed.  The
# libraries are read too, so a name they declare, such as KIND_FILE, is
# no placeholder.
mkdir -p "$OUT/docs"
(ls docs/*.md; echo --; ls docs/examples/*.j10 docs/examples/wrong/*.j10 tests/tac.j10 tests/menu.j10 tests/stats.j10 tests/csort.j10 \
    games/lightwall/*.j10 tests/gtk/gtkshow.j10 apps/mdedit/*.j10 apps/jpterm/*.j10 lib/*.j10) | writes doccheck docs docs/examples "$OUT/docs" > "$OUT/docs.list"
while read -r kind where what; do
    case "$kind $where" in
        "skip docs/ai-start.md"*|"other docs/ai-start.md"*|"skip docs/ai-lessons.md"*|"other docs/ai-lessons.md"*)
            bad "docs: $where is checked, as every example of that page is" "doccheck took it for a form, or not for JP10"
            continue ;;
    esac
    case "$kind" in
        wrong)
            # its first line says how it goes wrong
            cp "$what" "$OUT/docs/wrong.j10"
            how=$(sed -n '1s/^# //p' "$what")
            jbuild normal "$OUT/docs/wrong.j10" > "$OUT/docs.err" 2>&1
            status=$?
            case $how in
                "refused: "?*)
                    if [ $status = 1 ] && grep -q 'error: ' "$OUT/docs.err" && grep -qF -- "${how#refused: }" "$OUT/docs.err"; then
                        ok "docs: $where is refused, as it says: ${how#refused: }"
                    else
                        bad "docs: $where is refused ($what)" "wanted: ${how#refused: }" "status $status: $(head -3 "$OUT/docs.err")"
                    fi ;;
                "warns: "?*)
                    if [ $status = 0 ] && grep 'warning: ' "$OUT/docs.err" | grep -qF -- "${how#warns: }"; then
                        ok "docs: $where builds with a warning, as it says: ${how#warns: }"
                    else
                        bad "docs: $where builds with a warning ($what)" "wanted: ${how#warns: }" "status $status: $(head -3 "$OUT/docs.err")"
                    fi ;;
                "prints: "*)
                    if [ $status = 0 ] && said=$("$OUT/docs/wrong") && [ "$said" = "${how#prints: }" ]; then
                        ok "docs: $where builds, and prints '$said', as it says"
                    else
                        bad "docs: $where builds and prints '${how#prints: }' ($what)" "status $status: $(head -3 "$OUT/docs.err")" "it printed '$said'"
                    fi ;;
                *) bad "docs: $what says in its first line how it goes wrong" "$how" ;;
            esac
            rm -f "$OUT/docs/wrong"
            ;;
        skip)
            ok "docs: $where only shows a form, so it is skipped"
            ;;
        other)
            ok "docs: $where is not JP10 (its fence names another language), so it is not built"
            ;;
        piece)
            ok "docs: $where appears in $what"
            ;;
        library)
            if $JP10 check "$OUT/docs/$what.j10" > "$OUT/docs.err" 2>&1 && [ ! -s "$OUT/docs.err" ]; then
                ok "docs: the library $what ($where) checks, with nothing to say"
            else
                bad "docs: the library $what ($where) checks" "$(cat "$OUT/docs.err")"
            fi
            ;;
        missing)
            bad "docs: $where appears in a program under docs/examples" "no example holds all of its lines"
            ;;
        program)
            entry=""
            while read -r name want args; do
                [ "$name" = "$what" ] && entry="$want $args"
            done < docs/examples/run.txt
            if [ -z "$entry" ]; then
                bad "docs: the program $what ($where) is in docs/examples/run.txt"
                continue
            fi
            set -- $entry
            want=$1
            shift
            # One with a window runs with SDL's dummy drivers, and is told
            # to end after a second, as when its window is closed.
            run=
            if grep -q '^use sdl2' "$OUT/docs/$what.j10"; then
                if [ $HAVE_PKG = no ] || ! pkg-config --exists sdl2 2> /dev/null; then
                    skip "docs: the program $what ($where) (section 18)" \
                        "$NEED_PKG, and SDL2's development package (Debian and Ubuntu: apt install libsdl2-dev; Fedora: dnf install SDL2-devel)"
                    continue
                fi
                run="env SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy timeout --preserve-status -s TERM 1"
            fi
            # One of GTK's is typed at and clicked, on an X display of its own.
            if grep -q '^use gtk3' "$OUT/docs/$what.j10"; then
                if [ $HAVE_PKG = no ] || ! pkg-config --exists gtk+-3.0 2> /dev/null || ! have Xvfb || ! have xdotool; then
                    skip "docs: the program $what ($where) (section 18)" \
                        "$NEED_PKG, GTK 3's development package, Xvfb and xdotool (Debian and Ubuntu: apt install libgtk-3-dev xvfb xdotool; Fedora: dnf install gtk3-devel xorg-x11-server-Xvfb xdotool)"
                    continue
                fi
                run="timeout 120 sh tests/gtk/$what.sh"
            fi
            # So is one with jpterm's window library, which goes beside it.
            if grep -q '^use xwin' "$OUT/docs/$what.j10"; then
                if ! have Xvfb || ! have xdotool || [ ! -f /usr/include/X11/Xlib.h ]; then
                    skip "docs: the program $what ($where) (section 18)" \
                        "Xvfb, xdotool and Xlib's headers (Debian and Ubuntu: apt install xvfb xdotool libx11-dev)"
                    continue
                fi
                for f in xwin xconn xkeys xsyms jpcaps jpfont jpglyphs; do cp "apps/jpterm/$f.j10" "$OUT/docs/"; done
                run="timeout 120 sh tests/jpterm/$what.sh"
            fi
            if ! jbuild normal "$OUT/docs/$what.j10" 2> "$OUT/docs.err"; then
                bad "docs: the program $what ($where) builds" "$(cat "$OUT/docs.err")"
                continue
            fi
            $run "$OUT/docs/$what" "$@" > "$OUT/docs.out"
            status=$?
            if [ "$status" -ne "$want" ]; then
                bad "docs: the program $what ($where) exits with $want" "it exited with $status"
            elif [ -f "docs/examples/$what.out" ] && ! cmp -s "$OUT/docs.out" "docs/examples/$what.out"; then
                bad "docs: the program $what ($where) prints what docs/examples/$what.out says" \
                    "$(diff "docs/examples/$what.out" "$OUT/docs.out")"
            else
                ok "docs: the program $what ($where) builds, runs and exits with $want"
            fi
            ;;
    esac
done < "$OUT/docs.list"
for src in docs/examples/*.j10; do
    if jbuild normal "$src" 2> "$OUT/docs.err"; then
        ok "docs: the example ${src#docs/examples/} builds"
    else
        bad "docs: the example ${src#docs/examples/} builds" "$(cat "$OUT/docs.err")"
    fi
done
# (one taken for a form would be skipped, and never run)
unrun=
while read -r name want args; do
    case $name in ''|'#'*) continue ;; esac
    grep -q "^program .* $name$" "$OUT/docs.list" || unrun="$unrun $name"
done < docs/examples/run.txt
if [ -z "$unrun" ]; then
    ok "docs: every program in docs/examples/run.txt was found in docs/"
else
    bad "docs: every program in docs/examples/run.txt was found in docs/" "not:$unrun"
fi
# docs/ai-start.md and docs/ai-lessons.md: their right examples do what they
# should, and each wrong one is on one of the two pages
for page in ai-start ai-lessons; do
    name=$(echo $page | tr - _)
    "docs/examples/$name" > "$OUT/docs.out" 2>&1
    status=$?
    if [ $status = 0 ] && cmp -s "$OUT/docs.out" "docs/examples/$name.out"; then
        ok "docs: the right examples of $page.md print what docs/examples/$name.out says"
    else
        bad "docs: the right examples of $page.md" "status $status" "$(diff "docs/examples/$name.out" "$OUT/docs.out")"
    fi
done
unseen=
for src in docs/examples/wrong/*.j10; do
    grep -q "^wrong docs/ai-[a-z]*.md:.* $src$" "$OUT/docs.list" || unseen="$unseen $src"
done
if [ -z "$unseen" ]; then
    ok "docs: each of the $(ls docs/examples/wrong/*.j10 | wc -l) wrong programs is shown in ai-start.md or ai-lessons.md"
else
    bad "docs: each wrong program is shown in ai-start.md or ai-lessons.md" "not:$unseen"
fi
# cat.j10 and wc.j10 are in three places: tests/, docs/examples/ and PLAN.md
# (the first code of chapters 12 and 13).  A change to one goes in all three.
apart=
for each in "12 cat" "13 wc"; do
    name=${each#* }
    awk -v chapter="## ${each% *}. " '
        /^## / && !inside { here = index($0, chapter) == 1 }   # (a banner has ## too)
        here && /^```/ { if (inside) exit; inside = 1; next }
        inside' PLAN.md > "$OUT/docs.copy"
    for copy in "tests/$name.j10" "$OUT/docs.copy"; do
        cmp -s "$copy" "docs/examples/$name.j10" && continue
        [ "$copy" = "tests/$name.j10" ] || copy="PLAN.md, chapter ${each% *},"
        apart="$apart$copy differs from docs/examples/$name.j10. "
    done
done
if [ -z "$apart" ]; then
    ok "docs: cat.j10 and wc.j10 are the same in tests/, docs/examples/ and PLAN.md"
else
    bad "docs: cat.j10 and wc.j10 are the same in tests/, docs/examples/ and PLAN.md" "$apart"
fi
}       # section 18

# ------------------------------------------------------------------
# 19. jp10 regs and jp10 names, for the editor (stage 6)
# ------------------------------------------------------------------
section_19() {

# Every program here that checks, line by line: a line that reads a name
# must be refused exactly where jp10 regs says the name has no value, and
# a jump exactly where it says the flags are not set for it.
for src in tests/*.j10 tests/*/*.j10 tests/libs/*/*.j10 tests/libs7/*/*.j10; do
    case "$src" in tests/errors/*|tests/out/*) continue ;; esac
    # (a file of declarations only has no lines to compare)
    [ -f "$src" ] && grep -q '^function ' "$src" && $JP10 check "$src" > /dev/null 2>&1 \
        && echo "$src"
done > "$OUT/regs.list"
ls lib/print.j10 lib/strings.j10 lib/arena.j10 lib/arena_check.j10 lib/heap.j10 \
   lib/heap_check.j10 lib/term.j10 >> "$OUT/regs.list"     # the libraries too
enough regs-files $(wc -l < "$OUT/regs.list") "the programs jp10 regs is compared on"
# make sanitize: JP10's own sources in the place of tests/gtk/gtkshow.j10, whose
# 11,000 C functions make each copy take two minutes there.  jp10 regs runs on it once.
regs_plain=
case $JP10 in *sanitize*)
    regs_plain=tests/gtk/gtkshow.j10
    [ -n "$REGS_START" ] || REGS_START=$(($(date +%s) / 86400 % REGS_BIG + 1))
    grep -vxF "$regs_plain" "$OUT/regs.list" > "$OUT/regs.most"
    ls self/guard.j10 self/check.j10 >> "$OUT/regs.most"
    mv "$OUT/regs.most" "$OUT/regs.list"
    echo "      self/check.j10: every ${REGS_BIG}th statement from number $REGS_START on.  The same lines again: REGS_START=$REGS_START"
esac
# One regsagree for each file, and for a large one several, each with a share
# of its lines: a line takes longer the longer its file is.  $JOBS run at
# once, the largest first, each taking the next piece not yet taken (mkdir is
# the lock).  Every piece must end, and every file have something compared.
REGS_PIECE=60               # a file has one piece for every so many lines
# jp10 regs on FILE once: it ends well, and says what the jp10-seed without sanitizers says
regs_once() {               # FILE FOLDER
    regs_within $regs_limit $JP10 regs "$1" > "$2/said" 2> "$2/err"
    status=$?
    ./jp10-seed regs "$1" > "$2/want" 2> /dev/null
    if [ $status != 0 ] || ! grep -q '^at' "$2/said"; then
        echo "$1: jp10 regs ends with $status (its memory limit is $regs_limit MB, and 137 means it got there): $(head -c 600 "$2/err")"
    elif ! cmp "$2/said" "$2/want"; then
        echo "$1: jp10 regs says something else than the normal build"
    else
        echo "once $1 $(grep -c '^at' "$2/said")"
    fi
    rm -rf "$2"/*
}
rm -rf "$OUT/regs"
mkdir -p "$OUT/regs"
xargs wc -l < "$OUT/regs.list" | grep -v ' total$' | sort -rn \
    | awk -v lines=$REGS_PIECE -v every=$REGS_EVERY -v big="--every $REGS_BIG --start $REGS_START --alone 2000" -v plain="$regs_plain" '
          BEGIN { if (plain != "") print "plain", 1, plain }
          { n = int(($1 + lines - 1) / lines); if (n < 1) n = 1
            how = "--every " every
            if ($2 == "self/check.j10") { n = 64; how = big }   # (each piece reads all of it first)
            for (k = 1; k <= n; k++) print k, n, $2, how }' > "$OUT/regs/pieces"
# In make sanitize each piece has a memory limit of its own, for all it starts together,
# and as many run at once as leave 6 GB free when each takes all of its limit.
regs_heavy=$JOBS regs_light=0 regs_limit= regs_room=
if [ -n "$regs_plain" ]; then
    regs_room=$(($(awk '/^MemAvailable:/ { print int($2 / 1024) }' /proc/meminfo) - 6144))
    regs_heavy=$((regs_room / REGS_BIG_MB))
    [ $regs_heavy -le $REGS_BIG_JOBS ] || regs_heavy=$REGS_BIG_JOBS
    [ $regs_heavy -le "$JOBS" ] || regs_heavy=$JOBS
    [ $regs_heavy -ge 0 ] || regs_heavy=0
    [ $regs_heavy -ge 1 ] \
        || bad "make sanitize: there is memory for one piece of self/check.j10" "$regs_room MB may be used, with 6144 kept free, and a piece may take $REGS_BIG_MB: it was not compared"
    regs_light=$(((regs_room - regs_heavy * REGS_BIG_MB) / REGS_MB))
    [ $regs_light -ge 0 ] || regs_light=0
    [ $((regs_heavy + regs_light)) -le "$JOBS" ] || regs_light=$((JOBS - regs_heavy))
    echo "      pieces at once: $regs_heavy of up to $REGS_BIG_MB MB each, and $regs_light of up to $REGS_MB MB; $regs_room MB may be used"
fi
# regs_within MB COMMAND...: the kernel ends all of it when it takes more (status 137)
regs_within() {
    regs_mb=$1; shift
    if [ -z "$regs_plain" ]; then "$@"; else
        systemd-run --user --scope -q --collect -p MemoryMax="${regs_mb}M" -p MemorySwapMax=0 -p OOMPolicy=kill "$@"
    fi
}
if ! regs_said=$(regs_within 64 true 2>&1); then     # never without a limit
    bad "make sanitize: each piece of this comparison has a memory limit of its own" "systemd-run --user --scope cannot make one here, so nothing was compared: $regs_said"
    regs_heavy=0 regs_light=0
fi
j=1
while [ $j -le $((regs_heavy + regs_light)) ]; do
    (
        i=0
        while read -r k n f how; do
            i=$((i + 1))
            regs_limit=$REGS_MB
            case $f in "$regs_plain"|self/check.j10)
                [ $j -le "$regs_heavy" ] || continue
                regs_limit=$REGS_BIG_MB ;;
            esac
            mkdir "$OUT/regs/$i" 2> /dev/null || continue
            began=$(date +%s)
            if [ "$k" = plain ]; then
                regs_once "$f" "$OUT/regs/$i" > "$OUT/regs/$i.out" 2>&1 < /dev/null
                echo "$f $(($(date +%s) - began))" >> "$OUT/regs/seconds"
                continue
            fi
            regs_within $regs_limit tests/tools/regsagree $how --part "$k" "$n" "$JP10" "$OUT/regs/$i" "$f" \
                > "$OUT/regs/$i.out" 2>&1 < /dev/null
            status=$?
            echo "ended $status" >> "$OUT/regs/$i.out"
            [ $status != 137 ] || [ -z "$regs_plain" ] || echo "$f: piece $k of $n was ended at its memory limit of $regs_limit MB, or by someone" >> "$OUT/regs/$i.out"
            echo "$f $(($(date +%s) - began))" >> "$OUT/regs/seconds"     # (to see what takes long)
            rm -rf "$OUT/regs/$i/copies"
        done < "$OUT/regs/pieces"
    ) &
    j=$((j + 1))
done
wait
cat "$OUT"/regs/*.out > "$OUT/regs.out"
regs_counts=$(awk '/^compared / { c += $2; r += substr($3, 2); d += $NF }
                   END { printf "compared %d (%d where it has no value or the flags are not set), disagreed %d", c, r, d }' "$OUT/regs.out")
regs_blind=$(awk '$1 == "file" { n[$2] += $3 } END { for (f in n) if (n[f] == 0) print f ": nothing was compared" }' "$OUT/regs.out")
# every line of a file was read: none may be longer than the tool can take
regs_short=$(xargs awk '{ n[FILENAME] = FNR } END { for (f in n) print "lines", f, n[f] }' < "$OUT/regs.list" \
    | awk '$1 == "lines" { n[$2] = $3; next } $1 == "file" && $4 != n[$2] && !said[$2]++ {
               print $2 ": " $4 + 0 " lines were read, and it has " n[$2] }' - "$OUT/regs.out")
regs_pieces=$(grep -vc '^plain ' "$OUT/regs/pieces")
regs_said=$(grep -v '^compared \|^file \|^ended 0$\|^once ' "$OUT/regs.out")
regs_also=
[ -z "$regs_plain" ] || regs_also=" (self/check.j10 on every ${REGS_BIG}th statement from number $REGS_START on; the same again: REGS_START=$REGS_START), and runs on $regs_plain"
if [ "$(grep -c '^once ' "$OUT/regs.out")" = "$(grep -c '^plain ' "$OUT/regs/pieces")" ] && [ -z "$regs_short" ] \
   && [ -z "$regs_said" ] && [ -z "$regs_blind" ] && [ "${regs_counts##* }" = 0 ] && [ "$regs_pieces" -gt 0 ] \
   && [ "$(grep -c '^compared ' "$OUT/regs.out")" = "$regs_pieces" ] \
   && [ "$(awk '$1 == "file" { print $2 }' "$OUT/regs.out" | sort -u | wc -l)" = "$(wc -l < "$OUT/regs.list")" ]; then
    ok "jp10 regs agrees with the register check on $(q "every 20th line" "every line") of $(wc -l < "$OUT/regs.list") programs and libraries$regs_also, in $regs_pieces pieces: $regs_counts"
else
    bad "jp10 regs agrees with the register check on every line$regs_also" "$(printf '%s\n' "$regs_said" | head -20)" "$regs_blind" "$regs_short" "$regs_counts"
fi
# The tool itself: what stands behind 6,000 lines, one of them of 5,000 characters, is
# compared too; and the three starts of every third statement are all of them, each once.
mkdir -p "$OUT/regslong"
awk 'BEGIN { print "program long"; print "# " sprintf("%5000s", "") "end"
             for (i = 0; i < 6000; i++) print "# nothing to compare"
             print "\nfunctions\n    start()\n\ncode\nfunction start {\n    regs  rbx sum : i64\n\n    mov 1, sum"
             for (i = 0; i < 9; i++) print "    add " i + 2 ", sum"
             print "    call exit(0)\n}" }' > "$OUT/regslong/long.j10"
regs_of() { tests/tools/regsagree "$@" "$JP10" "$OUT/regslong/work" "$OUT/regslong/long.j10" 2>&1; }
regs_all=$(regs_of --alone 1000000)
regs_sum=0
for k in 1 2 3; do
    regs_third=$(regs_of --every 3 --start $k --alone 1000000 | awk '$1 == "file" { print $3 }')
    regs_sum=$((regs_sum + ${regs_third:-0}))
done
regs_want=$(awk 'END { print NR }' "$OUT/regslong/long.j10")
if printf '%s\n' "$regs_all" | grep -q "^file .* $regs_sum $regs_want\$" && [ $regs_sum -ge 20 ] \
   && printf '%s\n' "$regs_all" | grep -q 'disagreed 0$'; then
    ok "the comparison reaches the end of a file of $regs_want lines, and three starts together are all of it"
else
    bad "the comparison reaches the end of a file of $regs_want lines, and three starts together are all of it" "the starts: $regs_sum" "$regs_all"
fi
# And a wrong answer late in that file is noticed: a jp10 that says at its last
# statement that sum is destroyed, where the check says it is good.
cat > "$OUT/regslong/wrong-jp10" <<EOF
#!/bin/sh
[ "\$1 \$2" != "regs --probes" ] || exec $JP10 "\$@"
$JP10 "\$@" | awk '{ line[NR] = \$0 } /^reg\t.*\tgood\t/ { last = NR }
    END { sub(/\tgood\t/, "\tdestroyed\t", line[last]); for (i = 1; i <= NR; i++) print line[i] }'
EOF
chmod +x "$OUT/regslong/wrong-jp10"
regs_wrong=$(tests/tools/regsagree --alone 1000000 "$OUT/regslong/wrong-jp10" "$OUT/regslong/work" "$OUT/regslong/long.j10" 2>&1)
regs_last=$(grep -n 'call exit(0)' "$OUT/regslong/long.j10" | cut -d: -f1)
if printf '%s\n' "$regs_wrong" | grep -q "^$OUT/regslong/long.j10:$regs_last: jp10 regs says .* but the check accepts" \
   && printf '%s\n' "$regs_wrong" | grep -q 'disagreed 1$'; then
    ok "one wrong answer, in line $regs_last of that file, is reported"
else
    bad "one wrong answer, in line $regs_last of that file, is reported" "$regs_wrong"
fi

# 1,000 random functions: what every path brings to each line, worked
# out by tests/tools/pathcheck its own way.
REGS_PROGRAMS=${REGS_PROGRAMS:-$(q 100 1000)}
rm -rf "$OUT/regpaths"
mkdir -p "$OUT/regpaths"
writes pathcheck --regs "$OUT/regpaths" "$REGS_PROGRAMS" > /dev/null
if tests/tools/regsagree --paths "$JP10" "$OUT/regpaths" "$REGS_PROGRAMS" > "$OUT/regpaths.out" \
   && grep -q '^compared [1-9]' "$OUT/regpaths.out"; then
    ok "jp10 regs agrees with the path checker on $REGS_PROGRAMS random functions: $(tail -1 "$OUT/regpaths.out")"
else
    bad "jp10 regs agrees with the path checker" "$(head -20 "$OUT/regpaths.out")"
fi

if check_probes "$JP10"; then
    ok "jp10 regs --probes: a copy that crashes is reported, and not accepted"
else
    bad "jp10 regs --probes: a copy that crashes is reported, and not accepted" "$why"
fi

# What a jump will do, in words worked out from the compare that set the
# flags (the editor's panel shows them): every kind of jump and compare.
$JP10 regs tests/jumps/words.j10 | awk -F'\t' '/^at/{l=$2} /^jump/{print l"\t"$2}' > "$OUT/jumps.out"
if cmp -s "$OUT/jumps.out" tests/jumps/words.expected; then
    ok "jp10 regs says in words what each of $(wc -l < tests/jumps/words.expected) jumps does"
else
    bad "jp10 regs says in words what each jump does" "$(diff tests/jumps/words.expected "$OUT/jumps.out")"
fi

# One line, every line, unsaved text, and lines outside or never run.
want="$(printf 'at\t27\tcount\t27\t22')"
regs_has "one line names its function and where the function starts" $JP10 regs tests/wc.j10 27
want="$(printf 'reg\trax\tc\tc\ti32\tgood\t26\t')"
regs_has "a register holds the name written on the line before" $JP10 regs tests/wc.j10 27
want="$(printf 'reg\trdx\t-\t-\t-\tdestroyed\t58\tthe arguments of read')"
regs_has "a destroyed register says by which line and why" $JP10 regs tests/wc.j10 63
want="$(printf 'flags\tdestroyed\t62\tthe call\t')"
regs_has "destroyed flags say by which line" $JP10 regs tests/wc.j10 63
want="$(printf 'at\t63\tstart\t63\t43')"
regs_has "every line at once holds the same as one line" $JP10 regs tests/wc.j10
want="outside	1"
regs_has "a line outside every function says so" $JP10 regs tests/wc.j10 1
awk 'NR == 27 { print "        mov 7, c" } { print }' tests/wc.j10 > "$OUT/regs-unsaved.j10"
want="$(printf 'reg\trax\tc\tc\ti32\tgood\t27\t')"
regs_has "--text reads the unsaved text from standard input" \
    sh -c "$JP10 regs --text tests/wc.j10 28 < '$OUT/regs-unsaved.j10'"
want="never"
line=$(sed -n 's/^[^:]*:\([0-9]*\): warning: this line can never run$/\1/p' tests/warnings/after_break.expected)
regs_has "a line no path reaches says it never runs" $JP10 regs tests/warnings/after_break.j10 "$line"
want="tests/errors/check_name_unknown.j10:8: usage"
regs_has "jp10 names lists a name nothing declares" $JP10 names tests/errors/check_name_unknown.j10
if [ -z "$($JP10 names tests/wc.j10)" ]; then
    ok "jp10 names lists nothing for a program that declares every name"
else
    bad "jp10 names lists nothing for wc" "$($JP10 names tests/wc.j10)"
fi
printf 'program x\n\ncode\nfunction start {\n    mov a, b\n    call nothing(c)\n}\n' > "$OUT/names.j10"
want="$OUT/names.j10:6: c"
regs_has "jp10 names goes on past the first unknown name" $JP10 names "$OUT/names.j10"
want="tests/wc.j10:23"
regs_has "jp10 where finds a register's name in the function holding the line" \
    $JP10 where tests/wc.j10 27 c
want="-"
regs_has "jp10 where finds nothing for a name of another function" $JP10 where tests/wc.j10 27 fd
want="tests/wc.j10:8"
regs_has "jp10 where finds a variable" $JP10 where tests/wc.j10 27 lines
want="$(printf 'free\trbx rdx rdi rbp r8 r9 r10 r11 r12 r13 r14 r15 xmm0 xmm1 xmm2 xmm3 xmm4 xmm5 xmm6 xmm7 xmm8 xmm9 xmm10 xmm11 xmm12 xmm13 xmm14 xmm15')"
regs_has "jp10 where lists the registers the function gives no name" $JP10 where tests/wc.j10 27 c
want="$(pwd)/lib/syscalls.j10:20"
regs_has "jp10 where finds a system call in the declarations file" $JP10 where tests/wc.j10 66 exit
$JP10 asm --text tests/wc.j10 < "$OUT/regs-unsaved.j10" > "$OUT/asm-text.out" 2>&1
if grep -q 'mov 7, c' "$OUT/asm-text.out"; then
    ok "jp10 asm --text lists the unsaved text"
else
    bad "jp10 asm --text lists the unsaved text" "$(head -5 "$OUT/asm-text.out")"
fi
}       # section 19

# ------------------------------------------------------------------
# 20. The editor (stage 6)
# ------------------------------------------------------------------
section_20() {

# notty, the editor's helper for F9 on a full-screen program, builds
# (into tests/out: nothing is written beside the plugin).
mkdir -p "$OUT/notty"
cp editor/lite-xl/jp10/notty.j10 "$OUT/notty/"
if jbuild normal "$OUT/notty/notty.j10" 2> "$OUT/notty.err" && [ ! -s "$OUT/notty.err" ]; then
    ok "the editor's helper notty builds, with no warning"
else
    bad "the editor's helper notty builds" "$(cat "$OUT/notty.err")"
fi

# The real Lite XL runs the plugin with no visible window.  It prints
# "pass WHAT" or "FAIL WHAT" and the details (tests/editor/run.sh).
sh tests/editor/run.sh "$JP10" "$OUT/editor" > "$OUT/editor.txt" 2>&1 &
alone=$!
# And in a real window, on an X display of its own (Xvfb), never the screen
# in use: real keys and clicks, pictures to look at in tests/out/x11/pictures,
# and full-screen programs in a real xfce4-terminal (tests/editor/x11.sh).
sh tests/editor/x11.sh "$JP10" "$OUT/x11" > "$OUT/x11.txt" 2>&1 &
window=$!
wait $alone || echo "tests/editor/run.sh exited with $?" >> "$HELPERS"
wait $window || echo "tests/editor/x11.sh exited with $?" >> "$HELPERS"
for kind in alone x11; do
    case $kind in
        alone) file="$OUT/editor.txt"; label="editor" ;;
        x11)   file="$OUT/x11.txt"; label="editor in a real window" ;;
    esac
    what=""
    detail=""
    while IFS= read -r line; do
        case "$line" in
            "version "*) echo "note  $label: Lite XL ${line#version }" ;;
            "pass "*) ok "$label: ${line#pass }" ;;
            "skip "*) what_skip=${line#skip }; skip "$label: ${what_skip% -- *}" "${what_skip##* -- }" $(count_of "editor-$kind") ;;
            "pictures "*) echo "note  $label: pictures in ${line#pictures }" ;;
            "FAIL "*)
                [ -n "$what" ] && bad "$label: $what" "$detail"
                what=${line#FAIL }
                detail=""
                ;;
            "      "*) detail="$detail${detail:+
}${line#      }" ;;
            done) ;;
        esac
        case "$line" in
            "FAIL "*|"      "*) ;;
            *) [ -n "$what" ] && bad "$label: $what" "$detail"; what="" ;;
        esac
    done < "$file"
    [ -n "$what" ] && bad "$label: $what" "$detail"
    grep -q '^pass \|^FAIL \|^skip ' "$file" || echo "the $label's tests gave no result" >> "$HELPERS"
done
}       # section 20

# ------------------------------------------------------------------
# 21. Stage 7: several files, the libraries, tac, the heap, term
# ------------------------------------------------------------------
section_21() {

# --- Programs of several files: the library rules (chapter 5) ---------

# Each tests/libs7/CASE/NAME.j10 with a NAME.expected must be refused
# with exactly that message; with a NAME.out it must print that.
for src in tests/libs7/*/*.j10; do
    name=${src%.j10}
    if [ -f "$name.expected" ]; then
        $JP10 check "$src" > "$OUT/libs7.out" 2> "$OUT/libs7.err"
        status=$?
        if [ "$status" -eq 1 ] && cmp -s "$OUT/libs7.err" "$name.expected"; then
            read -r first < "$name.expected"
            ok "library rule: ${first#* error: }"
        else
            bad "library rule: $src" "status $status" "$(diff "$name.expected" "$OUT/libs7.err")"
        fi
    elif [ -f "$name.out" ]; then
        for build in normal test check; do
            jbuild $build "$src" 2> "$OUT/libs7.err"
            if "./$name" > "$OUT/libs7.out" && cmp -s "$OUT/libs7.out" "$name.out"; then
                ok "a program of several files runs: $src ($build build)"
            else
                bad "a program of several files runs: $src ($build build)" \
                    "$(cat "$OUT/libs7.err")" "$(diff "$name.out" "$OUT/libs7.out")"
            fi
        done
    fi
done

# Of the texts of a program and its libraries, only those it uses go in.
for kind in normal junk check; do
    if check_texts "$JP10" $kind; then
        ok "only the texts a program uses go into it, once each, $(wc -l < "$OUT/texts.has") of $(cat tests/libs7/texts/*.j10 | grep -v '^#' | grep -c '"in: \|"out: ') ($kind build)"
    else
        bad "only the texts a program uses go into it ($kind build)" "$why"
    fi
done
if [ "$($JP10 asm tests/libs7/texts/words.j10 | grep -c '\.asciz')" = "$(grep -v '^#' tests/libs7/texts/words.j10 | grep -c '"in: \|"out: ')" ]; then
    ok "jp10 asm on a library on its own lists all of its texts"
else
    bad "jp10 asm on a library on its own lists all of its texts"
fi

# A library a library uses, named by the program: mid reaches low.
jbuild normal tests/libs7/missing/named.j10 2> "$OUT/libs7.err"
tests/libs7/missing/named
status=$?
if [ "$status" -eq 7 ]; then
    ok "a library that uses a library works when the program names both"
else
    bad "a library that uses a library" "exited with $status" "$(cat "$OUT/libs7.err")"
fi

# Only the reached function of a library gives its warning; on its own,
# the library gives both.
$JP10 check tests/libs7/reach/main.j10 2> "$OUT/libs7.err"
if grep -q "uses of used," "$OUT/libs7.err" && ! grep -q "uses of unused," "$OUT/libs7.err"; then
    ok "only library functions the program reaches give warnings"
else
    bad "only library functions the program reaches give warnings" "$(cat "$OUT/libs7.err")"
fi
$JP10 check tests/libs7/reach/quiet.j10 2> "$OUT/libs7.err"
if grep -q "uses of used," "$OUT/libs7.err" && grep -q "uses of unused," "$OUT/libs7.err"; then
    ok "jp10 check on a library on its own gives the warnings of every function"
else
    bad "jp10 check on a library on its own" "$(cat "$OUT/libs7.err")"
fi
if $JP10 asm lib/heap.j10 > "$OUT/libs7.out" 2>&1 && grep -q "heap_alloc:" "$OUT/libs7.out" \
   && grep -q "function piece_block {" "$OUT/libs7.out"; then
    ok "jp10 asm lists a library's own lines"
else
    bad "jp10 asm lists a library's own lines" "$(head -5 "$OUT/libs7.out")"
fi

# An error in a library in the program's folder names that file.
rm -rf "$OUT/three"
mkdir -p "$OUT/three"
cp tests/libs7/three/*.j10 "$OUT/three/"
printf '\nfunction stray {\n}\n' >> "$OUT/three/stock.j10"
$JP10 check "$OUT/three/main.j10" 2> "$OUT/libs7.err"
if grep -q "^$OUT/three/stock.j10:4[0-9]: error: stray is not declared" "$OUT/libs7.err"; then
    ok "an error in a library of the program's folder names the library's file"
else
    bad "an error in a library of the program's folder names its file" "$(cat "$OUT/libs7.err")"
fi

# gdb stops in a library of the program's folder, on its own lines, and
# the call stack goes back through the program's file.
if [ $HAVE_GDB = yes ]; then
    jbuild normal tests/libs7/three/main.j10 2> /dev/null
    gdb -q -nx -batch -x tests/libs7/three/main.gdb tests/libs7/three/main > "$OUT/gdb.out" 2>&1
    gdb_shows "Breakpoint 1, stock_add () at tests/libs7/three/stock.j10:" "it stops in the program's own library"
    gdb_shows "in sell () at tests/libs7/three/main.j10:" "the call stack goes back to the program's file"
    gdb_shows "Current source file is tests/libs7/three/stock.j10" "the source file is the library's"
else
    skip "gdb in a library of the program's folder (section 21)" "$NEED_GDB" 3
fi

# jp10 regs: the libraries a program ends up with, and a library's own
# lines, with a public variable of another library.
want="$(printf 'use\tstock\ttests/libs7/three/stock.j10')"
regs_has "it names each library the program uses, and its file" $JP10 regs tests/libs7/three/main.j10
want="$(printf 'data\tsell\ttotal\ti64\ttotal')"
regs_has "a public variable of a library keeps its own name, for the debugger" \
    $JP10 regs tests/libs7/three/main.j10
want="$(printf 'reg\trsi\tprice\tprice\ti64\tgood\t0\targument')"
regs_has "it reads a library of the program's folder" $JP10 regs tests/libs7/three/stock.j10 29

# The two files of the heap and of the arena declare the same public
# functions and results.
for pair in heap arena; do
    grep -A1 -E '^ *public ' "lib/$pair.j10" | grep -E 'public|returns' > "$OUT/decl1"
    grep -A1 -E '^ *public ' "lib/${pair}_check.j10" | grep -E 'public|returns' > "$OUT/decl2"
    if cmp -s "$OUT/decl1" "$OUT/decl2"; then
        ok "lib/$pair.j10 and lib/${pair}_check.j10 declare the same public functions"
    else
        bad "lib/$pair.j10 and lib/${pair}_check.j10 declare the same public functions" \
            "$(diff "$OUT/decl1" "$OUT/decl2")"
    fi
done

# --- tac against the system's tac ---------------------------------

tac_files=""
for f in *.md docs/*.md src/*.c src/*.h lib/*.j10 tests/*.j10 tests/*/*.j10 tests/*/*/*.j10 \
         tests/*.expected tests/*/*.expected tests/tools/*.c tests/run_tests.sh Makefile \
         editor/lite-xl/*.lua editor/lite-xl/jp10/*.lua tests/editor/*.lua; do
    case "$f" in tests/out/*|later.md|surprise.md) continue ;; esac   # made by the tests, or Ted's own: not the project's
    [ -f "$f" ] && tac_files="$tac_files $f"
done
enough tac-files $(echo $tac_files | wc -w) "the files tac is compared on"
: > "$OUT/tac-empty"
printf 'one\ntwo\nno newline' > "$OUT/tac-no-newline"
i=0
: > "$OUT/tac-block"
while [ "$i" -lt 64 ]; do cat lib/heap.j10 >> "$OUT/tac-block"; i=$((i + 1)); done
tr -d '\n' < "$OUT/tac-block" > "$OUT/tac-line1"
: > "$OUT/tac-line"
while [ "$(wc -c < "$OUT/tac-line")" -lt 10485760 ]; do
    cat "$OUT/tac-line1" "$OUT/tac-line1" "$OUT/tac-line1" "$OUT/tac-line1" >> "$OUT/tac-line"
done
printf '\n' >> "$OUT/tac-line"
printf 'line %d\n' 0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 \
    28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 \
    58 59 60 61 62 63 64 65 66 67 68 69 70 71 72 73 74 75 76 77 78 79 80 81 82 83 84 85 86 87 \
    88 89 90 91 92 93 94 95 96 97 98 99 > "$OUT/tac-hundred"
: > "$OUT/tac-million"
: > "$OUT/tac-thousand"
for i in 0 1 2 3 4 5 6 7 8 9; do cat "$OUT/tac-hundred" >> "$OUT/tac-thousand"; done
: > "$OUT/tac-tenk"
for i in 0 1 2 3 4 5 6 7 8 9; do cat "$OUT/tac-thousand" >> "$OUT/tac-tenk"; done
: > "$OUT/tac-hundredk"
for i in 0 1 2 3 4 5 6 7 8 9; do cat "$OUT/tac-tenk" >> "$OUT/tac-hundredk"; done
for i in 0 1 2 3 4 5 6 7 8 9; do cat "$OUT/tac-hundredk" >> "$OUT/tac-million"; done
for build in normal test check; do
    jbuild $build tests/tac.j10 2> "$OUT/tac.err"
    count=0
    differ=""
    for f in $tac_files "$OUT/tac-empty" "$OUT/tac-no-newline"; do
        count=$((count + 1))
        tac "$f" > "$OUT/tac.want"
        ./tests/tac "$f" > "$OUT/tac.got" && cmp -s "$OUT/tac.want" "$OUT/tac.got" || differ="$differ $f"
    done
    if [ -z "$differ" ]; then
        ok "tac matches the system's tac on $count files, an empty one and one with no newline at the end ($build build)"
    else
        bad "tac matches the system's tac ($build build)" "it differs on:$differ"
    fi
    for f in tac-line tac-million; do
        tac "$OUT/$f" > "$OUT/tac.want"
        if ./tests/tac < "$OUT/$f" > "$OUT/tac.got" && cmp -s "$OUT/tac.want" "$OUT/tac.got"; then
            ok "tac matches the system's tac on $f, $(wc -c < "$OUT/$f") bytes, from standard input ($build build)"
        else
            bad "tac matches the system's tac on $f ($build build)"
        fi
    done
done
./tests/tac tests/no-such-file > "$OUT/tac.got" 2> "$OUT/tac.err"
status=$?
if [ "$status" -eq 1 ] && [ "$(cat "$OUT/tac.err")" = "tac: cannot open tests/no-such-file" ]; then
    ok "tac on a missing file prints its message and exits with 1"
else
    bad "tac on a missing file" "status $status: $(cat "$OUT/tac.err")"
fi
./tests/tac tests/tac.j10 > /dev/full
status=$?
if [ "$status" -eq 1 ]; then
    ok "tac writing to /dev/full exits with 1"
else
    bad "tac writing to /dev/full exits with 1" "it exited with $status"
fi

# A million short lines take fewer than 10,000 write calls: gdb counts
# them (it stops twice for each, going in and coming out).
if [ $HAVE_GDB = no ]; then
    skip "tac's count of write calls, which gdb counts (section 21)" "$NEED_GDB"
else
jbuild normal tests/tac.j10 2> /dev/null
printf 'set pagination off\ncatch syscall write\ncommands\nsilent\nset $n = $n + 1\ncontinue\nend\nset $n = 0\nrun %s > /dev/null\nprint $n\n' \
    "$OUT/tac-million" > "$OUT/tac.gdb"
gdb -q -nx -batch -x "$OUT/tac.gdb" tests/tac > "$OUT/gdb.out" 2>&1
stops=$(grep '^\$1 = ' "$OUT/gdb.out")
stops=${stops#\$1 = }
if [ -n "$stops" ] && [ "$((stops / 2))" -gt 0 ] && [ "$((stops / 2))" -lt 10000 ]; then
    ok "tac writes a million short lines with $((stops / 2)) write calls, fewer than 10,000"
else
    bad "tac writes a million short lines with fewer than 10,000 write calls" "$(tail -5 "$OUT/gdb.out")"
fi
fi      # gdb

# --- The heap and the arena (chapter 8) ----------------------------

HEAP_REQUESTS=${HEAP_REQUESTS:-$(q 10000 100000)}
for build in normal test check crowd; do
    case $build in
        normal) jbuild normal tests/heapdrive.j10 2> "$OUT/heap.err"; n=$HEAP_REQUESTS; mode="" ;;
        test)   jbuild junk tests/heapdrive.j10 2> "$OUT/heap.err"; n=$HEAP_REQUESTS; mode="" ;;
        check)  jbuild check tests/heapdrive.j10 2> "$OUT/heap.err"; n=30000; mode=check ;;
        crowd)  n=60000; mode=crowd ;;      # the same program: its pieces share blocks
    esac
    if (cd "$OUT" && ../tools/heapagree ../heapdrive 7 "$n" $mode) > "$OUT/heap.out" 2>&1 && grep -q '^pass [1-9]' "$OUT/heap.out"; then
        ok "the heap and the arena agree with a model in C: $(tail -1 "$OUT/heap.out") ($build build)"
    else
        bad "the heap and the arena agree with a model in C ($build build)" "$(cat "$OUT/heap.out")"
    fi
done

for build in normal junk; do
    jbuild $build tests/heap/blocks.j10 2> "$OUT/heap.err"
    ./tests/heap/blocks 2>> "$OUT/heap.err"
    status=$?
    if [ "$status" -eq 0 ]; then
        ok "46,000 pieces of every slot size and above, freed, made again and grown, keep what is in them, and all goes back ($build build)"
    else
        bad "46,000 pieces of every slot size and above ($build build)" "status $status" "$(cat "$OUT/heap.err")"
    fi
done

# Where Linux puts memory is different each time a program runs; the calls the
# heap makes must not be, or a program cannot be stopped at the same one twice.
jbuild normal tests/heap/blocks.j10 2> "$OUT/heap.err"
k=0
while [ $k -lt 20 ]; do
    tests/tools/stopat count ./tests/heap/blocks 2>&1
    k=$((k + 1))
done | sort | uniq -c > "$OUT/heap.calls"
if grep -qE '^ *20 call -1 of [1-9][0-9]*, status 0$' "$OUT/heap.calls"; then
    ok "the heap makes the same system calls each time a program runs ($(awk '{ print $5 + 0 }' "$OUT/heap.calls") in 20 runs)"
else
    bad "the heap makes the same system calls each time a program runs" "$(head -5 "$OUT/heap.calls")"
fi

# heap_stops NAME TEXT: the program stops with that message and int3.
heap_stops() {
    jbuild normal "tests/heap/$1.j10" 2> "$OUT/heap.err"
    "./tests/heap/$1" > /dev/null 2> "$OUT/heap.err"
    status=$?
    if [ "$status" -eq 133 ] && grep -qE "^$2\$" "$OUT/heap.err"; then
        ok "the heap stops the program: $1"
    else
        bad "the heap stops the program: $1" "status $status" "$(cat "$OUT/heap.err")"
    fi
}
heap_stops double_free "heap: heap_free: 0x[0-9a-f]{16} was freed already"
heap_stops never_given "heap: heap_free: 0x[0-9a-f]{16} is not a piece in use"
heap_stops inside "heap: heap_free: 0x[0-9a-f]{16} is not a piece in use"
heap_stops zero "heap: heap_free: 0x0000000000000000 is not a piece in use"
heap_stops past_end "heap: heap_free: 0x[0-9a-f]{16} has been written past its end: its guard bytes are damaged"
heap_stops resize_freed "heap: heap_resize: 0x[0-9a-f]{16} is not a piece in use"
heap_stops arena_past_end "arena: arena_reset: 0x[0-9a-f]{16} has been written past its end: its guard bytes are damaged"

jbuild normal tests/heap/sizes.j10 2> /dev/null
tests/heap/sizes
status=$?
if [ "$status" -eq 0 ]; then
    ok "sizes that are 0, negative or too big give 0, a failed resize keeps the piece, and arena_init refuses a block above 64 TiB"
else
    bad "sizes that are 0, negative or too big" "case $status failed"
fi
jbuild normal tests/heap/junk.j10 2> /dev/null
tests/heap/junk
normal=$?
jbuild check tests/heap/junk.j10 2> /dev/null
tests/heap/junk
checked=$?
if [ "$normal" -eq 0 ] && [ "$checked" -eq 1 ]; then
    ok "new pieces are not cleared, and hold junk in a --check build"
else
    bad "new pieces hold junk in a --check build" "normal $normal, check $checked"
fi

# Guard mode: gdb stops on the line that writes past the end, and on the
# line that uses a freed piece.
for prog in overrun:17 after_free:14 shared_again:44; do
    name=${prog%:*}
    line=${prog#*:}
    if [ $HAVE_GDB = no ]; then
        skip "gdb shows where guard mode stops $name (section 21)" "$NEED_GDB" 2
        continue
    fi
    jbuild check "tests/heap/$name.j10" 2> /dev/null
    gdb -q -nx -batch -ex run -ex "bt 1" "tests/heap/$name" > "$OUT/gdb.out" 2>&1
    gdb_shows "SIGSEGV" "guard mode stops $name"
    gdb_shows "#0  start () at tests/heap/$name.j10:$line" "guard mode stops $name on line $line"
done
# Guard mode on big programs: pieces that share blocks.
for prog in crowd many nearly shared_past_end shared_again shared_written; do
    jbuild check "tests/heap/$prog.j10" 2> "$OUT/heap.err" || bad "tests/heap/$prog.j10 builds" "$(cat "$OUT/heap.err")"
done
guard_test() {   # DESCRIPTION COMMAND...
    what=$1
    shift
    if "$@"; then ok "guard mode: $what"; else bad "guard mode: $what" "$why"; fi
}
guard_test "200,000 pieces in use at once, and 200,000 more made and freed, take at most 40,000 mappings" guard_crowd
guard_test "at Linux's limit on mappings it stops with a message that says so, with both numbers" guard_limit
guard_test "with nearly all mappings used by the program, 1,000 pieces are still had" \
    guard_run 0 "$GUARD_SHARES" tests/heap/nearly
guard_test "writing past the end of a piece that shares a block is found when it is freed" \
    guard_run 133 "$GUARD_PAST" tests/heap/shared_past_end
guard_test "freeing one twice is recognised" guard_run 133 "$GUARD_FREED" tests/heap/shared_again twice
guard_test "once there is room again, a new piece has a page of its own" \
    guard_run 139 "$GUARD_SHARES" tests/heap/shared_again
guard_test "writing to a freed one is found before its place is used again" \
    guard_run 133 "$GUARD_WRITTEN" tests/heap/shared_written

# --- term and menu in a pseudo-terminal (chapter 9) ----------------

# term_run PROGRAM SCRIPT STATUS TEXT DESCRIPTION: run it in a
# pseudo-terminal; it must end with STATUS, its output must hold TEXT,
# and the terminal's settings must be the same afterwards, byte for byte.
term_run() {
    tests/tools/ptyrun "$OUT/term.out" "$2" "$1" > "$OUT/term.res" 2>&1
    if grep -qx "status $3" "$OUT/term.res" && grep -qx "settings same" "$OUT/term.res" \
       && grep -qF -- "$4" "$OUT/term.out"; then
        ok "$5"
    else
        bad "$5" "$(cat "$OUT/term.res")" "$(tail -c 200 "$OUT/term.out")"
    fi
}
for build in normal test check; do
    jbuild $build tests/menu.j10 2> /dev/null
    term_run tests/menu tests/term/menu_down.script 0 "You chose Cherry." \
        "menu: down, down and Enter choose Cherry ($build build)"
    term_run tests/menu tests/term/menu_q.script 0 "Nothing chosen." \
        "menu: q leaves, and the message comes after the screen is normal ($build build)"
    term_run tests/menu tests/term/menu_ctrl_c.script 130 "[?1049l" \
        "menu: Ctrl+C leaves with status 130 ($build build)"
done
term_run tests/menu tests/term/menu_top.script 0 "You chose Apple." "menu: up at the top stays at the top"
term_run tests/menu tests/term/menu_bottom.script 0 "You chose Grape." "menu: down at the bottom stays at the bottom"
term_run tests/menu tests/term/menu_escape.script 0 "You chose Banana." \
    "menu: Escape alone, and Escape then a key, are not arrows"
term_run tests/menu tests/term/menu_slow.script 0 "You chose Cherry." \
    "menu: an arrow over a slow connection is still an arrow"
term_run tests/menu tests/term/menu_other.script 0 "You chose Banana." \
    "menu: other keys do nothing, and Ctrl+Down is Down"
tests/tools/ptyrun "$OUT/term.out" tests/term/menu_resize.script tests/menu > "$OUT/term.res" 2>&1
set -- $(grep '^count ' "$OUT/term.res")
if [ "$#" -eq 4 ] && [ "$4" -gt "$2" ] && grep -qx "settings same" "$OUT/term.res"; then
    ok "menu: a resize while it waits for a key draws the screen again ($2 then $4 clears)"
else
    bad "menu: a resize draws the screen again" "$(cat "$OUT/term.res")"
fi
tests/tools/ptyrun "$OUT/term.out" tests/term/menu_down.script tests/menu > "$OUT/term.res" 2>&1
if grep -qF "$(printf '\033[5;5H\033[30;47mCherry')" "$OUT/term.out"; then
    ok "menu: the chosen line is drawn black on white"
else
    bad "menu: the chosen line is drawn black on white" "$(tail -c 300 "$OUT/term.out")"
fi
jbuild normal tests/term/values.j10 2> /dev/null
if tests/term/values < /dev/null > "$OUT/term.out" && cmp -s "$OUT/term.out" tests/term/values.expected; then
    ok "term without a terminal: -25 and -22 where they belong, and the codes of a move and colours"
else
    bad "term's results without a terminal" "$(od -c "$OUT/term.out" | head -5)"
fi
jbuild normal tests/term/fail.j10 2> /dev/null
term_run tests/term/fail tests/term/fail.script 3 "[?1049lfail: something went wrong" \
    "an error part way through: term_fail puts the terminal back, then gives the message"
tests/menu < /dev/null > "$OUT/term.out" 2> "$OUT/term.err"
status=$?
if [ "$status" -eq 1 ] && [ "$(cat "$OUT/term.err")" = "menu: this needs a terminal" ]; then
    ok "menu outside a terminal says so and exits with 1"
else
    bad "menu outside a terminal" "status $status: $(cat "$OUT/term.err")"
fi
jbuild normal tests/term/keys.j10 2> /dev/null
term_run tests/term/keys tests/term/keys.script 0 \
    "97 13 127 9 3 26 256 257 258 259 256 260 261 260 261 262 263 264 265 266 267 268 269 270 271 272 273 274 275 276 277 256 266 301 301 27 27 120 257 256 300 " \
    "term_key: every key, Escape alone, a slow arrow, an unknown sequence and a resize"

# The output of a full screen goes out together: gdb counts every write
# call of a whole run of menu, in a pseudo-terminal.
if [ $HAVE_GDB = no ]; then
    skip "menu's count of write calls, which gdb counts (section 21)" "$NEED_GDB"
else
printf 'set pagination off\nset $n = 0\ncatch syscall write\ncommands\nsilent\nset $n = $n + 1\ncontinue\nend\nrun\nprint $n\n' > "$OUT/menu.gdb"
jbuild normal tests/menu.j10 2> /dev/null
tests/tools/ptyrun "$OUT/term.out" tests/term/menu_q.script "$(command -v gdb)" -q -nx -batch \
    -x "$OUT/menu.gdb" tests/menu > "$OUT/term.res" 2>&1
writes=$(grep -a '^\$1 = ' "$OUT/term.out" | tr -d '\r')
writes=${writes#\$1 = }
# start: the first screen (1); q: nothing more drawn; term_end (1); the
# message (1).  Each counted twice by gdb.
if [ -n "$writes" ] && [ "$writes" -le 8 ]; then
    ok "term output goes out together: the whole menu run takes $((writes / 2)) write calls"
else
    bad "term output goes out together" "writes: $writes" "$(tail -c 300 "$OUT/term.out")"
fi
fi      # gdb
}       # section 21

# ------------------------------------------------------------------
# 22. Stage 8: stats against the same program in C
# ------------------------------------------------------------------
section_22() {

# The files: random numbers written every way str_to_f64 takes them, big
# enough that lines cross read's 65536-byte chunks; and the edges: no
# file content, one number, two, lines that are not numbers or are too
# large, a line of exactly 255 bytes and one of 256, blank lines, no
# newline at the end, inf, nan, -0.0, carriage returns and spaces.
mkdir -p "$OUT/stats"
awk 'BEGIN {
    srand(8);
    for (i = 0; i < 12000; i++) {
        k = int(rand() * 6); x = (rand() - 0.5) * 10 ^ int(rand() * 12 - 4);
        if (k == 0) printf "%.6f\n", x;
        else if (k == 1) printf "%.17e\n", x;
        else if (k == 2) printf "%d.%d\n", int(rand() * 100000) - 50000, int(rand() * 1000);
        else if (k == 3) printf "%.3E\n", x;
        else if (k == 4) printf "%.1f\n", x * 1000000;
        else printf "%.25f\n", x;
    }
}' > "$OUT/stats/random1"
awk 'BEGIN {
    srand(88);
    for (i = 0; i < 3000; i++) printf "%.15e\n", 1e8 + rand();   # close together: the spread is tiny
}' > "$OUT/stats/close"
: > "$OUT/stats/empty"
printf '42.5\n' > "$OUT/stats/one"
printf '1.0\n2.0' > "$OUT/stats/two_no_newline"
printf '\n\n3.0\n\n' > "$OUT/stats/blanks"
printf 'abc\n1.5x\n.5\n5.\n+1\n 1\n1 \n1e400\n-1e400\n1.5\r\nnan\n-nan\n' > "$OUT/stats/all_bad"
printf '1.0\ninf\n2.0\n' > "$OUT/stats/inf"
printf -- '-0.0\n0.0\n-inf\n' > "$OUT/stats/signs"
{
    printf '1.'; i=0; while [ $i -lt 253 ]; do printf '5'; i=$((i + 1)); done; printf '\n'
    printf '2.'; i=0; while [ $i -lt 254 ]; do printf '5'; i=$((i + 1)); done; printf '\n'
    printf '3.0\n'
    i=0; while [ $i -lt 70000 ]; do printf '9'; i=$((i + 1)); done; printf '\n'
    printf '4.0\n1e5\n'
} > "$OUT/stats/long_lines"
stats_fail=0
stats_files=0
enough stats-files $(ls "$OUT/stats" | wc -l) "the files stats is compared on"
for kind in normal junk check; do
    jbuild $kind tests/stats.j10 2> "$OUT/stats.err" || { bad "stats builds ($kind)" "$(cat "$OUT/stats.err")"; stats_fail=1; continue; }
    for f in "$OUT"/stats/*; do
        case "$f" in *.out|*.err|*.want|*.wanterr) continue ;; esac
        [ "$kind" = normal ] && stats_files=$((stats_files + 1))
        tests/tools/statsc "$f" > "$f.want" 2> "$f.wanterr"
        want_status=$?
        for how in file stdin; do
            if [ "$how" = file ]; then
                tests/stats "$f" > "$f.out" 2> "$f.err"
            else
                tests/stats < "$f" > "$f.out" 2> "$f.err"
            fi
            status=$?
            if [ "$status" -ne "$want_status" ] || ! cmp -s "$f.out" "$f.want" \
               || ! cmp -s "$f.err" "$f.wanterr"; then
                bad "stats agrees with C on ${f##*/} ($kind build, $how)" \
                    "status $status, C gives $want_status" \
                    "$(diff "$f.out" "$f.want" | head -6)" "$(diff "$f.err" "$f.wanterr" | head -4)"
                stats_fail=1
            fi
        done
    done
done
[ "$stats_fail" -eq 0 ] && ok "stats agrees with the same program in C on $stats_files files, from a file and from standard input, in every build"
if tests/stats "$OUT/stats/no_such_file" > /dev/null 2> "$OUT/stats.err"; then
    bad "stats with a file that is not there exits with 1"
elif [ "$(cat "$OUT/stats.err")" = "stats: cannot open $OUT/stats/no_such_file" ]; then
    ok "stats with a file that is not there says so and exits with 1"
else
    bad "stats with a file that is not there" "$(cat "$OUT/stats.err")"
fi

# --- csort: the lines of a file sorted by their numbers, with C's qsort
# and a JP10 callback; it must agree with sort -n.  The numbers are
# written as sort -n reads them: plain digits, no exponents. -----------
printf '' > "$OUT/csort/empty"
printf '7\n' > "$OUT/csort/one"
printf '2\n10\n1' > "$OUT/csort/no_newline"
printf '1.5\n1.50\n1.500\n-0\n0\n-0.0\n0.0\n3\n3\n-1\n' > "$OUT/csort/ties"
awk 'BEGIN { for (i = 0; i < 200000; i++) printf "%d\n", (i * 7919) % 100003 }' > "$OUT/csort/big"
for f in empty one no_newline ties big; do
    LC_ALL=C sort -n "$OUT/csort/$f" > "$OUT/csort/$f.want"
done
csort_fail=0
for kind in normal junk check; do
    jbuild $kind tests/csort.j10 2> "$OUT/csort.err" || { bad "csort builds ($kind)" "$(cat "$OUT/csort.err")"; csort_fail=1; continue; }
    for f in random empty one no_newline ties big; do
        for how in file stdin; do
            if [ "$how" = file ]; then
                tests/csort "$OUT/csort/$f" > "$OUT/csort.out" 2> "$OUT/csort.err"
            else
                tests/csort < "$OUT/csort/$f" > "$OUT/csort.out" 2> "$OUT/csort.err"
            fi
            status=$?
            if [ "$status" -ne 0 ] || ! cmp -s "$OUT/csort.out" "$OUT/csort/$f.want"; then
                bad "csort agrees with sort -n on $f ($kind build, $how)" "status $status" \
                    "$(diff "$OUT/csort.out" "$OUT/csort/$f.want" | head -6)" "$(cat "$OUT/csort.err")"
                csort_fail=1
            fi
        done
    done
done
[ "$csort_fail" -eq 0 ] && ok "csort agrees with sort -n on 6 files, from a file and from standard input, in every build"
printf '3\n1\nabc\n2\n' | tests/csort > "$OUT/csort.out" 2> "$OUT/csort.err"
status=$?
if [ "$status" -eq 1 ] && [ ! -s "$OUT/csort.out" ] \
   && [ "$(cat "$OUT/csort.err")" = "csort: line 3 is not a number" ]; then
    ok "csort with a line that is not a number says which, prints nothing and exits with 1"
else
    bad "csort with a line that is not a number" "status $status" "$(cat "$OUT/csort.err")"
fi
printf '1\nnan\n' | tests/csort > /dev/null 2> "$OUT/csort.err"
[ "$(cat "$OUT/csort.err")" = "csort: line 2 is not a number" ] \
    && ok "csort refuses nan, which has no place in the order" \
    || bad "csort refuses nan" "$(cat "$OUT/csort.err")"
if tests/csort "$OUT/csort/no_such_file" > /dev/null 2> "$OUT/csort.err"; then
    bad "csort with a file that is not there exits with 1"
elif [ "$(cat "$OUT/csort.err")" = "csort: cannot open $OUT/csort/no_such_file" ]; then
    ok "csort with a file that is not there says so and exits with 1"
else
    bad "csort with a file that is not there" "$(cat "$OUT/csort.err")"
fi
if [ -w /dev/full ]; then
    tests/csort "$OUT/csort/big" > /dev/full 2> "$OUT/csort.err"
    status=$?
    [ "$status" -eq 1 ] && [ "$(cat "$OUT/csort.err")" = "csort: cannot write the output" ] \
        && ok "csort writing to /dev/full says so and exits with 1" \
        || bad "csort writing to /dev/full" "status $status" "$(cat "$OUT/csort.err")"
fi

# --- Calling C: exit, print beside printf, the frame ---------------------
for kind in normal junk check; do
    jbuild $kind tests/cexit.j10 2> "$OUT/cexit.err"
    tests/cexit > "$OUT/cexit.out"
    status=$?
    if [ "$status" -eq 3 ] && [ "$(cat "$OUT/cexit.out")" = "bye 3" ]; then
        ok "exit in a program that uses C is C's exit: printf's buffer is written ($kind build)"
    else
        bad "exit in a program that uses C ($kind build)" "status $status" "$(cat "$OUT/cexit.out")"
    fi
    jbuild $kind tests/cprint.j10 2> "$OUT/cprint.err"
    tests/cprint > "$OUT/cprint.out" 2>&1
    if cmp -s "$OUT/cprint.out" tests/cprint.expected; then
        ok "printf and print take turns, in order, into a file ($kind build)"
    else
        bad "printf and print take turns, in order ($kind build)" "$(cat "$OUT/cprint.out")"
    fi
done
# names of our own that C has too, in a program that uses C: a library's
# public data name main, and its private names strlen and puts (tests/cnames)
for kind in normal junk check; do
    jbuild $kind tests/cnames/cnames.j10 2> "$OUT/cnames.err"
    tests/cnames/cnames > "$OUT/cnames.out" 2>> "$OUT/cnames.err"
    if cmp -s "$OUT/cnames.out" tests/cnames/cnames.expected; then
        ok "a library's own main, strlen and puts stay apart from C's ($kind build)"
    else
        bad "a library's own main, strlen and puts stay apart from C's ($kind build)" "$(cat "$OUT/cnames.err")" \
            "$(diff tests/cnames/cnames.expected "$OUT/cnames.out")"
    fi
done
diff lib/print.j10 lib/print_c.j10 > "$OUT/print_c.diff"
if cmp -s "$OUT/print_c.diff" tests/print_c.diff; then
    ok "print_c.j10 is print.j10 with only the fflush before each write"
else
    bad "print_c.j10 differs from print.j10 in other ways" "$(diff tests/print_c.diff "$OUT/print_c.diff" | head -8)" \
        "A change to print.j10 belongs in print_c.j10 too; then: diff lib/print.j10 lib/print_c.j10 > tests/print_c.diff"
fi
$JP10 asm tests/csort.j10 > "$OUT/csort.asm" 2>&1
if grep -q "\.globl *main" "$OUT/csort.asm" && [ "$(grep -c "\.globl" "$OUT/csort.asm")" -eq 1 ]; then
    ok "a program that uses C exports only main"
else
    bad "a program that uses C exports only main" "$(grep globl "$OUT/csort.asm")"
fi

# --- jp10 header (stage 8) ---------------------------------------------
# mylib (tests/header): a header with one of each thing jp10 header turns
# into a line or lists; then a program that uses the file it wrote, and
# mylib_extra, written by hand, in the three builds.
if [ $HAVE_PKG = no ]; then
    skip "jp10 header on mylib, the tests' own C library, and a program that uses it (section 22)" "$NEED_PKG" 5
elif cmp -s "$OUT/header/mylib.j10" tests/header/mylib.expected; then
    ok "jp10 header writes mylib's description file as expected"
else
    bad "jp10 header on mylib" "$(cat "$OUT/header/mylib.err")" \
        "$(diff tests/header/mylib.expected "$OUT/header/mylib.j10" | head -10)"
fi
for kind in normal junk check; do
    [ $HAVE_PKG = yes ] || break
    rm -f "$OUT/header/use"
    case "$kind" in
        normal) PKG_CONFIG_PATH=tests/header $JP10 build "$OUT/header/use.j10" 2> "$OUT/header/use.err" ;;
        junk)   PKG_CONFIG_PATH=tests/header JP10_TEST_BUILD=1 $JP10 build "$OUT/header/use.j10" 2> "$OUT/header/use.err" ;;
        check)  PKG_CONFIG_PATH=tests/header $JP10 build --check "$OUT/header/use.j10" 2> "$OUT/header/use.err" ;;
    esac
    LD_LIBRARY_PATH="$OUT/header" "$OUT/header/use" > "$OUT/header/use.got" 2>&1
    if cmp -s "$OUT/header/use.got" tests/header/use.expected; then
        ok "a program calls mylib through its generated description file ($kind build)"
    else
        bad "a program calls mylib through its generated description file ($kind build)" \
            "$(cat "$OUT/header/use.err")" "$(diff tests/header/use.expected "$OUT/header/use.got" | head -6)"
    fi
done
# 8- and 16-bit arguments reach C widened to 32 bits: tests/widen/whole.s
# gives back each argument's whole register or stack slot.
for kind in plain test check; do
    rm -f "$OUT/widen/widen"
    case $kind in
        plain) LIBRARY_PATH="$OUT/widen" $JP10 build "$OUT/widen/widen.j10" 2> "$OUT/widen.err" ;;
        test)  LIBRARY_PATH="$OUT/widen" JP10_TEST_BUILD=1 $JP10 build "$OUT/widen/widen.j10" 2> "$OUT/widen.err" ;;
        check) LIBRARY_PATH="$OUT/widen" $JP10 build --check "$OUT/widen/widen.j10" 2> "$OUT/widen.err" ;;
    esac
    LD_LIBRARY_PATH="$OUT/widen" "$OUT/widen/widen" > "$OUT/widen.got" 2>&1
    if cmp -s "$OUT/widen.got" tests/widen/widen.expected; then
        ok "8- and 16-bit arguments reach C widened to 32 bits, in registers and on the stack ($kind build)"
    else
        bad "8- and 16-bit arguments reach C widened to 32 bits ($kind build)" \
            "$(grep -v '^jp10: note' "$OUT/widen.err")" "$(diff tests/widen/widen.expected "$OUT/widen.got" | head -6)"
    fi
done
# 0 where C takes a callback is no callback: tests/nocallback/given.c says
# which it was given, in registers and on the stack.
for kind in normal junk check; do
    LIBRARY_PATH="$OUT/nocallback" jbuild $kind "$OUT/nocallback/nocallback.j10" 2> "$OUT/nocallback.err"
    LD_LIBRARY_PATH="$OUT/nocallback" "$OUT/nocallback/nocallback" > "$OUT/nocallback.got" 2>&1
    if cmp -s "$OUT/nocallback.got" tests/nocallback/nocallback.expected; then
        ok "0 where C takes a callback is no callback, in registers and on the stack ($kind build)"
    else
        bad "0 where C takes a callback is no callback ($kind build)" \
            "$(cat "$OUT/nocallback.err")" "$(diff tests/nocallback/nocallback.expected "$OUT/nocallback.got")"
    fi
done

# gdb, stopped in csort's compare, which C's qsort calls: the call stack
# goes from compare through the C library's qsort back to the line of
# start that calls qsort.  (A program that uses C starts as main, so gdb
# names start's frame main.)
if [ $HAVE_GDB = no ]; then
    skip "gdb: stopped in csort's compare, bt goes through C's qsort (section 22)" "$NEED_GDB"
else
jbuild normal tests/csort.j10 2> "$OUT/csort-gdb.err"
printf '3\n1\n2\n' > "$OUT/csort-gdb.txt"
gdb -nx -batch -ex 'break compare' -ex "run $OUT/csort-gdb.txt" -ex 'bt' tests/csort \
    > "$OUT/csort-gdb.out" 2>&1
qline=$(grep -n 'call qsort(' tests/csort.j10 | cut -d: -f1)
# The frames between are the C library's, whatever their names
# (qsort_r, msort_with_tmp ... differ between versions): there must be at
# least one, and none of them in csort.j10.
grep '^#[0-9]' "$OUT/csort-gdb.out" > "$OUT/csort-gdb.frames"
nframes=$(wc -l < "$OUT/csort-gdb.frames")
if head -1 "$OUT/csort-gdb.frames" | grep -q '^#0  compare () at tests/csort.j10:' \
   && tail -1 "$OUT/csort-gdb.frames" | grep -q " in main () at tests/csort.j10:$qline\$" \
   && [ "$nframes" -ge 3 ] \
   && [ "$(sed '1d;$d' "$OUT/csort-gdb.frames" | grep -c 'csort.j10')" -eq 0 ]; then
    ok "gdb: stopped in compare, bt goes through $((nframes - 2)) frames of C's qsort to start's line $qline"
else
    bad "gdb: stopped in compare, bt goes through C's qsort to start" \
        "$(cat "$OUT/csort-gdb.err")" "$(grep '^#' "$OUT/csort-gdb.out")"
fi
fi      # gdb

# The C libraries installed here: each description file must be one jp10
# takes, whole.  A library that is not installed is skipped, and listed
# with its development package.
header_libs=""
# math.h and string.h are the C library's own, with no pkg-config name.
# (sdl2_h and gtk3_h: lib/ has an sdl2 and a gtk3 of its own, perhaps from
# another version, and two libraries of one name are refused.)
for spec in "cmath_h:math.h::" "string_h:string.h::" \
            "zlib:zlib.h:zlib:zlib1g-dev; Fedora: zlib-devel" \
            "sdl2_h:SDL2/SDL.h:sdl2:libsdl2-dev; Fedora: SDL2-devel" \
            "ncurses:ncurses.h:ncurses:libncurses-dev; Fedora: ncurses-devel" \
            "gtk3_h:gtk/gtk.h:gtk+-3.0:libgtk-3-dev; Fedora: gtk3-devel"; do
    lib=${spec%%:*}; rest=${spec#*:}; h=${rest%%:*}; rest=${rest#*:}; pkg=${rest%%:*}
    dev=${rest#*:}
    if [ -n "$pkg" ] && { [ $HAVE_PKG = no ] || ! pkg-config --exists "$pkg" 2> /dev/null; }; then
        skip "jp10 header on $h, the check of its file against the header, and the programs that use it (section 22)" \
            "$NEED_PKG, and $lib's development package (Debian and Ubuntu: $dev)" \
            $(case $lib in gtk3_h) echo 0 ;; ncurses) echo 2 ;; *) echo 3 ;; esac)
        continue
    fi
    mkdir -p "$OUT/header/$lib"
    if ! $JP10 header "$lib" "$h" $pkg > "$OUT/header/$lib/$lib.j10" 2> "$OUT/header/$lib.err"; then
        bad "jp10 header on $h" "$(cat "$OUT/header/$lib.err")"
        continue
    fi
    printf 'program uses_%s\nuse %s\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call exit(0)\n}\n' \
        "$lib" "$lib" > "$OUT/header/$lib/uses_$lib.j10"
    if $JP10 check "$OUT/header/$lib/uses_$lib.j10" > /dev/null 2> "$OUT/header/$lib.err" \
       && [ ! -s "$OUT/header/$lib.err" ]; then
        n=$(grep -c "public c " "$OUT/header/$lib/$lib.j10")
        header_libs="$header_libs $lib ($n functions)"
    else
        bad "jp10 takes the description file jp10 header wrote for $h" "$(head -5 "$OUT/header/$lib.err")"
    fi
done
[ -n "$header_libs" ] && ok "jp10 header on the C libraries installed, each taken whole by jp10:$header_libs"
# What jp10 header wrote, against the real headers: tests/tools/hdrcheck
# compiles C files that make gcc give every function's argument and result
# types, and every struct's size and field places, and every constant.
for spec in "cmath_h:math.h:" "string_h:string.h:" "zlib:zlib.h:zlib" "sdl2_h:SDL2/SDL.h:sdl2" \
            "ncurses:ncurses.h:ncurses"; do
    lib=${spec%%:*}; rest=${spec#*:}; h=${rest%%:*}; pkg=${rest#*:}
    [ -s "$OUT/header/$lib/$lib.j10" ] || continue
    flags=""
    [ -n "$pkg" ] && flags=$(pkg-config --cflags "$pkg")
    mkdir -p "$OUT/header/$lib/check"
    if tests/tools/hdrcheck "$OUT/header/$lib/$lib.j10" "$h" "$OUT/header/$lib/check" "$flags" \
           > "$OUT/header/$lib/check.txt" 2>&1 && [ -s "$OUT/header/$lib/check.txt" ]; then
        ok "jp10 header's file for $h agrees with the header: $(tail -1 "$OUT/header/$lib/check.txt")"
    else
        bad "jp10 header's file for $h agrees with the header" "$(head -12 "$OUT/header/$lib/check.txt")"
    fi
done
# Nothing is left out without a word: every #define in the library's own
# files, as gcc's preprocessor lists them, is a name in the file jp10
# header wrote, as a constant or in the list at its end (names C keeps for
# itself are only counted there).
for spec in "zlib:zlib.h:zlib:/zlib[.]h" "sdl2_h:SDL2/SDL.h:sdl2:/SDL2/" "ncurses:ncurses.h:ncurses:/n?curses[.]h"; do
    lib=${spec%%:*}; rest=${spec#*:}; h=${rest%%:*}; rest=${rest#*:}; pkg=${rest%%:*}; own=${rest#*:}
    [ -s "$OUT/header/$lib/$lib.j10" ] || continue
    echo "#include <$h>" | gcc -w $(pkg-config --cflags "$pkg") -E -dD -x c - 2> /dev/null | awk -v own="$own" '
        /^# [0-9]/ { file = $3; next }
        $1 == "#define" && file ~ own { n = $2; sub(/[(].*/, "", n); if (n !~ /^_[_A-Z]/) have[n] = 1 }
        $1 == "#undef" { delete have[$2] }
        END { for (n in have) print n }' | sort > "$OUT/header/$lib/defines"
    tr -c 'A-Za-z0-9_' '\n' < "$OUT/header/$lib/$lib.j10" | sort -u > "$OUT/header/$lib/words"
    comm -23 "$OUT/header/$lib/defines" "$OUT/header/$lib/words" > "$OUT/header/$lib/silent"
    ndefines=$(wc -l < "$OUT/header/$lib/defines")
    if [ "$ndefines" -gt 30 ] && [ ! -s "$OUT/header/$lib/silent" ]; then
        ok "jp10 header's file for $h has every one of its $ndefines #defines, as a constant or listed"
    else
        bad "jp10 header's file for $h has every #define, as a constant or listed" \
            "of $ndefines, missing: $(head -8 "$OUT/header/$lib/silent" | tr '\n' ' ')"
    fi
done
# gcc before 14 (Ubuntu 24.04 has gcc 13) does not take a type in
# __builtin_classify_type: there a probe written that way does not compile,
# and a callback became *u8.  Neither jp10 header nor hdrcheck asks so;
# whether a pointer points to a function is asked with _Generic.
if grep -n '__builtin_classify_type(__typeof__' src/header.c tests/tools/hdrcheck.c > "$OUT/classify.txt"; then
    bad "jp10 header and hdrcheck ask only what gcc 13 can answer" "$(cat "$OUT/classify.txt")"
else
    ok "jp10 header and hdrcheck ask only what gcc 13 can answer (no type given to __builtin_classify_type)"
fi
# lib/cstd.j10 and lib/cmath.j10, written by hand, against the headers
# installed here
for spec in "cstd:cstd.h" "cmath:math.h"; do
    lib=${spec%%:*}; h=${spec#*:}
    mkdir -p "$OUT/header/$lib-check"
    if tests/tools/hdrcheck "lib/$lib.j10" "$h" "$OUT/header/$lib-check" "-Itests/c" \
           > "$OUT/header/$lib-check.txt" 2>&1 && [ -s "$OUT/header/$lib-check.txt" ]; then
        ok "lib/$lib.j10 agrees with the C headers installed: $(tail -1 "$OUT/header/$lib-check.txt")"
    else
        bad "lib/$lib.j10 agrees with the C headers installed" "$(head -12 "$OUT/header/$lib-check.txt")"
    fi
done
# and on mylib, the tests' own small library
mkdir -p "$OUT/header/mylib-check"
if [ $HAVE_PKG = no ]; then
    :       # skipped above, with mylib's other tests
elif tests/tools/hdrcheck "$OUT/header/mylib.j10" mylib/mylib.h "$OUT/header/mylib-check" \
       "$(PKG_CONFIG_PATH=tests/header pkg-config --cflags mylib)" > "$OUT/header/mylib-check.txt" 2>&1 && [ -s "$OUT/header/mylib-check.txt" ]; then
    ok "jp10 header's file for mylib.h agrees with the header: $(tail -1 "$OUT/header/mylib-check.txt")"
else
    bad "jp10 header's file for mylib.h agrees with the header" "$(head -12 "$OUT/header/mylib-check.txt")"
fi
# The enum values and sizes are there: SDL_KEYDOWN, an enum value, and the
# size of SDL_Event, a union, used by a program.
if [ -d "$OUT/header/sdl2_h" ]; then
    cat > "$OUT/header/sdl2_h/sdlsize.j10" <<'EOF2'
program sdlsize
use print
use sdl2_h

buffers  event : u8[SIZEOF_SDL_Event]

functions
    start()

code
function start {
    call print(SDL_KEYDOWN, " ", SIZEOF_SDL_Event, "\n")
    call exit(0)
}
EOF2
    jbuild normal "$OUT/header/sdl2_h/sdlsize.j10" 2> "$OUT/header/sdlsize.err"
    if [ "$("$OUT/header/sdl2_h/sdlsize")" = "768 56" ]; then
        ok "jp10 header writes enum values and the size of a union as constants a program uses"
    else
        bad "jp10 header writes enum values and union sizes" "$(cat "$OUT/header/sdlsize.err")"
    fi
fi
if [ -d "$OUT/header/zlib" ]; then
    cat > "$OUT/header/zlib/zcrc.j10" <<'EOF2'
program zcrc
use print
use zlib

functions
    start()

code
function start {
    regs  rbx crc : u64

    mov crc32(0, "hello", 5), crc
    call print(hex(crc), "\n")
    call exit(0)
}
EOF2
    jbuild normal "$OUT/header/zlib/zcrc.j10" 2> "$OUT/header/zcrc.err"
    if [ "$("$OUT/header/zlib/zcrc")" = "3610a686" ]; then
        ok "a program calls zlib's crc32 through the file jp10 header wrote"
    else
        bad "a program calls zlib's crc32" "$(cat "$OUT/header/zcrc.err")"
    fi
fi
if [ $HAVE_PKG = yes ]; then
command_error "jp10 header with a package pkg-config does not know" 1 \
"jp10: error: pkg-config does not know no_such_package
    Install its development package, or check the name with: pkg-config --list-all" \
    -- $JP10 header nope nope.h no_such_package
else
command_error "jp10 header with a package, and no pkg-config" 1 \
"jp10: error: pkg-config is not installed
    jp10 header asks it where no_such_package's headers are.  Install pkg-config, or leave PKG out for a header gcc finds on its own." \
    -- $JP10 header nope nope.h no_such_package
fi

# A program that uses a C library that is not installed: one message, at
# the link line, naming the library and its development package.
mkdir -p "$OUT/missing"
printf 'library nolib\nlink lib no_such_lib\n\nfunctions\n    public c nf() returns i32\n' \
    > "$OUT/missing/nolib.j10"
printf 'library nopkg\nlink pkg-config no_such_pkg\n\nfunctions\n    public c nf() returns i32\n' \
    > "$OUT/missing/nopkg.j10"
for l in nolib nopkg; do
    printf 'program uses_%s\nuse %s\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call nf()\n    call exit(0)\n}\n' \
        $l $l > "$OUT/missing/uses_$l.j10"
done
command_error "a program that uses a C library that is not installed (link lib)" 1 \
"$OUT/missing/nolib.j10:2: error: the C library no_such_lib is not installed
    Install its development package (usually named after it, with -dev on Debian and Ubuntu, -devel on Fedora)." \
    -- $JP10 build "$OUT/missing/uses_nolib.j10"
if [ $HAVE_PKG = yes ]; then
command_error "a program that uses a C library that is not installed (link pkg-config)" 1 \
"$OUT/missing/nopkg.j10:2: error: the C library no_such_pkg is not installed
    Install its development package (usually named after it, with -dev on Debian and Ubuntu, -devel on Fedora)." \
    -- $JP10 build "$OUT/missing/uses_nopkg.j10"
else
command_error "a program that uses a C library through pkg-config, with no pkg-config" 1 \
"$OUT/missing/nopkg.j10:2: error: pkg-config is not installed, and this line needs it to find the C library no_such_pkg
    Install pkg-config, and the development package of no_such_pkg." \
    -- $JP10 build "$OUT/missing/uses_nopkg.j10"
fi

# A description file made from another version of its library: a warning
# with the command that makes it again; jp10 header --again does, and
# then there is no warning.
if [ $HAVE_PKG = yes ]; then
    mkdir -p "$OUT/again"
    sed 's/^# Made from: mylib 1.0$/# Made from: mylib 0.9/' tests/header/mylib.expected > "$OUT/again/mylib.j10"
    cp tests/header/use.j10 tests/header/mylib_extra.j10 "$OUT/again/"
    PKG_CONFIG_PATH=tests/header $JP10 build "$OUT/again/use.j10" > /dev/null 2> "$OUT/again/warn.txt"
    printf '%s\n' "$OUT/again/mylib.j10:4: warning: this file was made from mylib 0.9, and mylib 1.0 is installed" \
        "    Make it again for the version installed: jp10 header --again $OUT/again/mylib.j10" > "$OUT/again/warn.want"
    if but_count "$OUT/again/warn.txt" | cmp -s - "$OUT/again/warn.want"; then
        ok "a description file made from another version than the one installed gives a warning"
    else
        bad "a description file made from another version gives a warning" "$(cat "$OUT/again/warn.txt")"
    fi
    # jp10 by its full path, then by one from the folder it is run in
    cp "$OUT/again/mylib.j10" "$OUT/again/old"
    for how in full relative; do
        cp "$OUT/again/old" "$OUT/again/mylib.j10"
        jp10_there=$JP10_ABS
        [ $how = full ] || jp10_there=./jp10-here
        ln -sf "$JP10_ABS" "$OUT/again/jp10-here"
        (cd "$OUT/again" && PKG_CONFIG_PATH="$ROOT/tests/header" "$jp10_there" header --again mylib.j10) \
            2> "$OUT/again/again.err"
        PKG_CONFIG_PATH=tests/header $JP10 build "$OUT/again/use.j10" > /dev/null 2> "$OUT/again/warn.txt"
        if cmp -s "$OUT/again/mylib.j10" tests/header/mylib.expected && [ -z "$(but_count "$OUT/again/warn.txt")" ]; then
            ok "jp10 header --again makes the file again for the version installed, and the warning goes (jp10 by a $how path)"
        else
            bad "jp10 header --again makes the file again (jp10 by a $how path)" "$(cat "$OUT/again/again.err" "$OUT/again/warn.txt")" \
                "$(diff tests/header/mylib.expected "$OUT/again/mylib.j10" | head -5)"
        fi
    done
else
    skip "jp10 header --again, and the warning for another version (section 22)" "$NEED_PKG" 3
fi
# A header that gives nothing is refused, and no library without anything in it is
# written: tests/emptycheck.sh.
said=$(sh tests/emptycheck.sh "$JP10_ABS" "$OUT/empty" 2>&1) \
    && ok "jp10 header refuses a header it takes nothing from, writes nothing, and --again keeps the old file" \
    || bad "jp10 header refuses a header it takes nothing from" "$said"

command_error "jp10 header with a header gcc cannot find" 1 \
"jp10: error: gcc cannot find no/such_header.h
    Give it as you would #include it, such as SDL2/SDL.h, and the pkg-config name if it has one." \
    -- $JP10 header nope no/such_header.h
}       # section 22

# ------------------------------------------------------------------
# 23. Stage 9: the everyday libraries, written in JP10
# ------------------------------------------------------------------
section_23() {

# The difficult folder (tests/dupes-scripts/make-folder.sh) holds what a
# walk must get right: links that are not followed, a loop of links, a
# folder that cannot be read, odd names, a path longer than Linux takes.
# As root everything can be read, so what cannot be read is skipped, here
# and in the dupes tests that use the same folder.
S9="$OUT/s9"
mkdir -p "$S9"
sh tests/dupes-scripts/make-folder.sh "$S9/difficult" difficult 2> "$S9/make.err" \
    || bad "make-folder.sh makes the difficult folder" "$(cat "$S9/make.err")"

# files: the walk against find.  find lists what is past 4095 bytes too;
# the walk gives "File name too long" for the folder holding each, as
# nasmkit does, so those are taken out of find's list and counted.
find "$S9/difficult" -printf '%y %d %p\0' 2> /dev/null | sed -z 's/^[pscb] /o /' \
    | LC_ALL=C awk 'BEGIN { RS = "\0"; ORS = "\0" } { if (length($0) - index($0, $3) + 1 < 4096) print }' \
    | sort -z > "$S9/find.list"
toolong=$(find "$S9/difficult" -printf '%p\0' 2> /dev/null | LC_ALL=C awk 'BEGIN { RS = "\0" }
    length($0) >= 4096 { d = $0; sub(/\/[^\/]*$/, "", d); if (length(d) < 4096) n++ }
    END { print n + 0 }')       # (each in a folder Linux can still open)
want_locked=1
locked_text=" the folder it cannot read and"
if [ $ROOT_USER = yes ]; then
    want_locked=0
    locked_text=
    skip "files: the walk reports a folder it cannot read, and goes on (section 23)" "$NEED_USER" 0
fi
for kind in normal junk check; do
    jbuild $kind tests/files/walkprint.j10 2> "$S9/build.err"
    tests/files/walkprint "$S9/difficult" > "$S9/walk.bin" 2> "$S9/walk.err"
    grep -zav '^e ' "$S9/walk.bin" | sort -z > "$S9/walk.list"
    long=$(grep -zac ': File name too long$' "$S9/walk.bin")
    locked=$(grep -zac 'locked: Permission denied$' "$S9/walk.bin")
    if cmp -s "$S9/find.list" "$S9/walk.list" && [ "$long" = "$toolong" ] \
       && [ "$locked" = $want_locked ] && grep -qx 'pieces left: 0' "$S9/walk.err"; then
        ok "files: the walk finds what find finds, never follows a link, reports$locked_text each path too long, and gives back its memory ($kind build)"
    else
        bad "files: the walk agrees with find ($kind build)" "$(grep -v '^jp10: note' "$S9/build.err")" \
            "too long: $long of $toolong; unreadable folder: $locked" "$(cat "$S9/walk.err")" \
            "$(tr '\0' '\n' < "$S9/find.list" > "$S9/find.txt"; tr '\0' '\n' < "$S9/walk.list" > "$S9/walk.txt"; diff "$S9/find.txt" "$S9/walk.txt" | head -6)"
    fi
done

# files: file_info against stat, on every path the walk can reach; the
# list is read with file_read_all
jbuild normal tests/files/infoprint.j10 2> "$S9/build.err"
find "$S9/difficult" -printf '%p\0' 2> /dev/null \
    | LC_ALL=C awk 'BEGIN { RS = "\0"; ORS = "\0" } length($0) < 4096' > "$S9/info.list"
tests/files/infoprint "$S9/info.list" > "$S9/info.got" 2> "$S9/info.err"
xargs -0 stat -c '%F|%s|%.9Y|%.9Z|%i|%h|%f' < "$S9/info.list" 2> /dev/null | LC_ALL=C awk -F'|' '{
    k = ($1 ~ /^regular/) ? "f" : ($1 == "directory") ? "d" : ($1 == "symbolic link") ? "l" : "o"
    split($3, m, "."); split($4, c, ".")
    printf "%s|%s|%s|%d|%s|%d|%s|%s|%s\n", k, $2, m[1], m[2], c[1], c[2], $5, $6, $7 }' > "$S9/info.want"
if cmp -s "$S9/info.want" "$S9/info.got" && grep -qx 'pieces left: 0' "$S9/info.err"; then
    ok "files: kind, size, dates to the nanosecond, inode, links and mode agree with stat on $(wc -l < "$S9/info.want") paths"
else
    bad "files: file_info agrees with stat" "$(cat "$S9/build.err" "$S9/info.err")" \
        "$(diff "$S9/info.want" "$S9/info.got" | head -6)"
fi

# files: whole files read and written: empty, small, large, and every way
# it can fail
jbuild normal tests/files/fileops.j10 2> "$S9/build.err" \
    || bad "fileops builds" "$(cat "$S9/build.err")"
FO="$S9/fileops"
mkdir -p "$FO"
fo_ok=yes
for n in 0 1 4095 4096 4097 65536 3000000; do
    tests/files/fileops write "$FO/w$n" $n 2> "$FO/err" || fo_ok="write $n: $(cat "$FO/err")"
    tests/files/fileops read "$FO/w$n" > "$FO/r$n" 2> "$FO/err"
    head=$(head -1 "$FO/r$n")
    tail -c +$((${#head} + 2)) "$FO/r$n" > "$FO/b$n"
    { [ "$head" = "size $n" ] && cmp -s "$FO/b$n" "$FO/w$n" && [ "$(wc -c < "$FO/w$n")" = $n ] \
      && grep -qx 'pieces left 0' "$FO/err"; } || fo_ok="read back $n bytes: $head"
done
tests/files/fileops copy "$FO/w3000000" "$FO/copy" 2> /dev/null && cmp -s "$FO/w3000000" "$FO/copy" \
    || fo_ok="copy"
[ "$fo_ok" = yes ] && ok "files: written and read back whole, 0 bytes to 3 MB, and copied" \
    || bad "files: written and read back whole" "$fo_ok"
fo_case() {   # fo_case WHAT EXPECTED fileops ARGS...
    what=$1
    want=$2
    shift 2
    got=$(tests/files/fileops "$@" 2> /dev/null)
    if [ "$got" = "$want" ]; then
        ok "files: $what gives: $want"
    else
        bad "files: $what" "wanted: $want" "got: $got"
    fi
}
fo_case "reading a file that is not there" "error No such file or directory" read "$FO/none"
fo_case "reading a folder" "error Is a directory" read "$FO"
fo_case "writing a folder" "error Is a directory" write "$FO" 5
fo_case "writing a full disk (/dev/full)" "error No space left on device" write /dev/full 100
if [ $ROOT_USER = no ]; then
    : > "$FO/locked"
    chmod 000 "$FO/locked"
    fo_case "reading a file with no permission" "error Permission denied" read "$FO/locked"
else
    skip "files: reading a file with no permission (section 23)" "$NEED_USER"
fi
mkdir -p "$FO/vanish"
echo gone > "$FO/vanish/file"
fo_case "a file found by the walk and gone before it is read" "error No such file or directory" vanish "$FO/vanish"
tests/files/fileops write "$FO/growing" 20000000 2> /dev/null
( while :; do echo more >> "$FO/growing"; done ) &
grower=$!
fo_case "a file that grows while it is read" "changed" changing "$FO/growing" 500
kill $grower 2> /dev/null
wait $grower 2> /dev/null
fo_case "a file that does not change" "steady" changing "$FO/w65536" 20
# a count below 0: -22, and the file as it was (creat used to empty it
# first), and the read leaves the file where it was
printf abcde > "$FO/neg"
got=$(tests/files/fileops negative "$FO/neg" 2> /dev/null | tr '\n' ' ')
if [ "$got" = "write -22 read -22, 90 then 1, 97 " ] && [ "$(cat "$FO/neg")" = abcde ]; then
    ok "files: file_write_all and file_read_full with a count below 0 give -22 and change nothing"
else
    bad "files: a count below 0" "got: $got" "the file: $(cat "$FO/neg")"
fi

# stopat on a child: only its calls count, and the parent runs on and sees its end
jbuild normal tests/files/twoprocs.j10 2> "$S9/build.err"
two_bad=$(cat "$S9/build.err")
jbuild normal tests/files/paths.j10 2> /dev/null      # one that starts no other
while IFS='|' read -r how two_want; do
    got=$(tests/tools/stopat $how tests/files/twoprocs 2>&1 | tr '\n' ';')
    [ "$got" = "$two_want" ] || two_bad="$two_bad
$how: $got"
done <<END
child count|child;the child: 1792;call -1 of 3, status 3, child 7;
child kill 1|the child: 9;call 1 of 1, status 3, child -1;
child kill 2|child;the child: 9;call 39 of 2, status 3, child -1;
child kill 3|child;the child: 9;call 60 of 3, status 3, child -1;
child kill 4|child;the child: 1792;call -1 of 3, status 3, child 7;
child fail 1 5|the child: 2048;call 1 of 3, status 3, child 8;
count|child;the child: 1792;call -1 of 4, status 3;
fail 1 11|call 57 of 2, status 9;
END
got=$(tests/tools/stopat child count tests/files/paths 2>&1 > /dev/null)
[ "$?$got" = "99stopat: the program started no other" ] || two_bad="$two_bad
no child: $got"
if [ -z "$two_bad" ]; then
    ok "stopat counts, kills and fails the calls of a program's child, and its parent runs on"
else
    bad "stopat on a program's child" "$two_bad"
fi

# files: file_replace, killed and failed at each of its system calls; then
# broken copies of it, each in a library folder of its own
sh tests/files/replace.sh "$S9/replace" "$ROOT/tests/files/fileops" "$ROOT/tests/tools/stopat" > "$S9/replace.out" 2>&1
nlines=0
while IFS= read -r line; do
    case $line in
        "pass "*) ok "${line#pass }"; nlines=$((nlines + 1)) ;;
        "FAIL "*) bad "${line#FAIL }"; nlines=$((nlines + 1)) ;;
        skip) skip "files: file_replace on a read-only file and folder (section 23)" "$NEED_USER" ;;
        *) echo "$line" ;;
    esac
done < "$S9/replace.out"
[ $nlines -gt 0 ] || bad "file_replace's tests ran" "$(tail -3 "$S9/replace.out")"
RB="$S9/replace-broken"
rm -rf "$RB"
mkdir -p "$RB/lib"
if gcc -std=c99 -O1 -DJP10_SYSCALLS="\"$ROOT/$RB/lib/syscalls.j10\"" -o "$RB/jp10" src/*.c 2> "$RB/gcc.err"; then
    for mut in tests/files/broken/*.mut; do
        short=$(basename "$mut" .mut)
        read -r what < "$mut"
        cp lib/*.j10 "$RB/lib/"
        cp tests/files/fileops.j10 "$RB/"
        rm -f "$RB/fileops"
        if [ $short = read_only_replaced ] && [ $ROOT_USER = yes ]; then
            skip "broken copy of file_replace: ${what#\# } (section 23)" "$NEED_USER"
        elif ! tests/tools/mutate "$mut" "$RB" 2> "$RB/err" || ! "$RB/jp10" build "$RB/fileops.j10" 2> "$RB/err"; then
            bad "broken copy of file_replace $short builds" "$(head -3 "$RB/err")"
        else
            sh tests/files/replace.sh "$RB/$short" "$ROOT/$RB/fileops" "$ROOT/tests/tools/stopat" > "$RB/out" 2>&1
            if grep -q '^FAIL ' "$RB/out"; then
                ok "broken copy of file_replace caught: ${what#\# }"
            else
                bad "broken copy of file_replace not caught: ${what#\# }" "$(tail -3 "$RB/out")"
            fi
        fi
    done
else
    bad "a jp10 for the broken copies of file_replace builds" "$(head -5 "$RB/gcc.err")"
fi

# files: path_match against fnmatch, on 100,000 random patterns and names
jbuild normal tests/files/globcheck.j10 2> "$S9/build.err"
writes globagree "$S9" $(q 10000 100000)
tests/files/globcheck "$S9/glob.in" > "$S9/glob.got" 2>&1
if cmp -s "$S9/glob.want" "$S9/glob.got"; then
    ok "files: path_match agrees with fnmatch on 100,000 random patterns and names"
else
    bad "files: path_match agrees with fnmatch" "$(cat "$S9/build.err")" \
        "first difference on pair $(paste -d' ' "$S9/glob.want" "$S9/glob.got" | awk '$1 != $2 { print NR; exit }')"
fi

# files: the words of every error, as C has them
if check_words "$JP10_ABS"; then
    ok "files: error_text has C's words for every error, and \"Unknown error\" where C has none"
else
    bad "files: error_text has C's words" "$why"
fi

# files: path names and error words
jbuild normal tests/files/paths.j10 2> "$S9/build.err"
if tests/files/paths | cmp -s - tests/files/paths.expected; then
    ok "files: path_join, path_base, path_dir_length and error_text"
else
    bad "files: path names and error words" "$(cat "$S9/build.err")" \
        "$(tests/files/paths | diff tests/files/paths.expected - | head -6)"
fi
# sort: every kind against C, on random input and on the inputs that make
# simple sorts slow or unstable, from 0 items to a million.  A million
# must take under 3 seconds: a sort that is slow on bad input takes hours.
jbuild normal tests/sort/sortcheck.j10 2> "$S9/build.err" \
    || bad "sortcheck builds" "$(cat "$S9/build.err")"
SO="$S9/sort"
mkdir -p "$SO"
sort_ok=yes
sort_runs=0
for kind in i64 u64 f64 text reads rec; do
    gen=$kind
    [ $kind = reads ] && gen=text
    for pattern in random sorted reversed equal few pipe saw; do
        for n in 0 1 2 15 16 17 33 100 1000; do
            rm -f "$SO/sort.in" "$SO/sort.want"        # never the last one again
            writes sortagree "$SO" $gen $n $pattern $n
            tests/sort/sortcheck $kind "$SO/sort.in" > "$SO/got" 2> "$SO/err"
            sort_runs=$((sort_runs + 1))
            cmp -s "$SO/got" "$SO/sort.want" && grep -qx 'pieces left 0' "$SO/err" \
                || { sort_ok="$kind, $pattern, $n items: $(cat "$SO/err")"; break 3; }
        done
    done
done
[ "$sort_ok" = yes ] && ok "sort: $sort_runs sorts of 0 to 1000 items agree with C, every kind, random and bad input, stable, nothing left on the heap" \
    || bad "sort agrees with C" "$sort_ok"
sort_ok=yes
slowest=0
for kind in i64 u64 f64 text reads rec; do
    gen=$kind
    [ $kind = reads ] && gen=text
    n=$(q 100000 1000000)
    [ $kind = rec ] && n=$(q 20000 200000)        # 12 sorts each
    for pattern in random sorted reversed equal few pipe saw; do
        rm -f "$SO/sort.in" "$SO/sort.want"
        writes sortagree "$SO" $gen $n $pattern 11
        start=$(date +%s%N)
        tests/sort/sortcheck $kind "$SO/sort.in" > "$SO/got" 2> "$SO/err"
        took=$((($(date +%s%N) - start) / 1000000))
        [ $took -gt $slowest ] && slowest=$took
        cmp -s "$SO/got" "$SO/sort.want" && grep -qx 'pieces left 0' "$SO/err" \
            || { sort_ok="$kind, $pattern, $n items: $(cat "$SO/err")"; break 2; }
        [ $took -lt 3000 ] || { sort_ok="$kind, $pattern, $n items took $took ms"; break 2; }
    done
done
[ "$sort_ok" = yes ] && ok "sort: $(q "100,000" "a million") items of each kind (records: $(q "20,000" "200,000"), 12 ways) agree with C, each under 3 s (slowest $slowest ms)" \
    || bad "sort: a million items" "$sort_ok"
jbuild normal tests/sort/sortbad.j10 2> "$S9/build.err"
if tests/sort/sortbad | cmp -s - tests/sort/sortbad.expected; then
    ok "sort: sort_records refuses a key that does not lie inside the record, a kind that is not one, and n or bytes below 0, with -22"
else
    bad "sort: sort_records refusals" "$(cat "$S9/build.err")" "$(tests/sort/sortbad | diff tests/sort/sortbad.expected - | head -6)"
fi

# "No memory" in the new libraries, under a limit of 64 MiB (ulimit -v):
# sorts too large for it give -12 and leave the list as it was; with the
# heap used up, sort, strbuf, the walk, path_join and file_read_all say
# so and change nothing; given the memory back, each works; nothing is
# left on the heap.  tests/nomem/nomem.j10 says what it does.
jbuild normal tests/nomem/nomem.j10 2> "$S9/build.err" || bad "nomem builds" "$(cat "$S9/build.err")"
(ulimit -v 65536 && tests/nomem/nomem tests/nomem/nomem.j10) > "$S9/nomem.out" 2>&1
if cmp -s "$S9/nomem.out" tests/nomem/nomem.expected; then
    ok "no memory: sort gives -12, strbuf -12, the walk -12, path_join 0, file_read_all -12, each changing nothing, under a 64 MiB limit; then each works"
else
    bad "no memory, under ulimit -v 65536" "$(diff tests/nomem/nomem.expected "$S9/nomem.out" | head -8)"
fi

# strbuf: 100,000 random steps against a C model, in a normal build and in
# a --check build, whose heap checks its guard bytes; after every step the
# text must end in a zero byte inside a piece as large as room says
for kind in normal check; do
    jbuild $kind tests/strbuf/strbufdrive.j10 2> "$S9/build.err" \
        || bad "strbufdrive builds ($kind)" "$(cat "$S9/build.err")"
    sb_ok=yes
    for seed in 1 2 3; do
        rm -f "$S9/steps" "$S9/want"
        writes strbufagree "$S9" $(q 10000 100000) $seed
        tests/strbuf/strbufdrive "$S9/steps" > "$S9/strbuf.got" 2> "$S9/strbuf.err"
        cmp -s "$S9/strbuf.got" "$S9/want" && grep -qx 'pieces left 0' "$S9/strbuf.err" \
            || { sb_ok="seed $seed: $(cat "$S9/strbuf.err") $(diff "$S9/want" "$S9/strbuf.got" | head -3)"; break; }
    done
    [ "$sb_ok" = yes ] && ok "strbuf: 3 x 100,000 random steps agree with a C model, the zero byte always there, nothing left on the heap ($kind build)" \
        || bad "strbuf agrees with a C model ($kind build)" "$sb_ok"
done

# bothwait ends programs that wait for each other for ever, and only those: a
# sleep of three seconds, longer than it looks, is left alone.
tests/tools/bothwait sleep 3 2> "$S9/bothwait.sleep" &
slept=$!
(sleep 3; echo late) | tests/tools/bothwait sh -c 'read x; exit 3' 2> "$S9/bothwait.late" &
later=$!
timeout 60 tests/tools/bothwait sh -c '{ read x < /proc/self/fd/1; } | { read y; }' 2> "$S9/bothwait.stuck"
stuck=$?
wait $slept; slept=$?
wait $later; later=$?
if [ "$slept" = 0 ] && [ "$later" = 3 ] && [ ! -s "$S9/bothwait.sleep" ] && [ ! -s "$S9/bothwait.late" ]; then
    ok "bothwait leaves a sleep of three seconds alone, and a pipe another program writes to"
else
    bad "bothwait leaves a sleep of three seconds alone" "sleep 3 ended with $slept, the pipe with $later" \
        "$(cat "$S9/bothwait.sleep" "$S9/bothwait.late")"
fi
if [ "$stuck" = 99 ]; then
    ok "bothwait ends two programs that wait for each other for ever"
else
    bad "bothwait ends two programs that wait for each other" "ended with $stuck" "$(cat "$S9/bothwait.stuck")"
fi

# process: running other programs, against what sh and env (C's execvp) do;
# after each run the same files are open, the same signals ignored, and no
# child and nothing on the heap is left
jbuild normal tests/process/withc.j10 2> "$S9/build.err" || bad "withc builds" "$(cat "$S9/build.err")"
for kind in normal junk check; do
    jbuild $kind tests/process/processdrive.j10 2> "$S9/build.err" \
        || bad "processdrive builds ($kind)" "$(cat "$S9/build.err")"
    sh tests/process/compare.sh tests/process/processdrive tests/tools/proctell tests/process/withc \
        "$S9/process" > "$S9/process.out" 2>&1
    while IFS= read -r line; do
        case $line in
            "pass "*) ok "process: ${line#pass } ($kind build)" ;;
            "skip "*) skip "process: ${line#skip } ($kind build)" "$NEED_USER, or unshare" ;;
            "FAIL "*) bad "process: ${line#FAIL } ($kind build)" "$(grep -F -A12 -e "$line" "$S9/process.out" | sed 1d)" ;;
        esac
    done < "$S9/process.out"
done

# hash: every length from 0 to 1000, whole and in pieces, and a large file,
# whole and by its first bytes, against XXH64 in C
jbuild normal tests/hash/hashcheck.j10 2> "$S9/build.err" \
    || bad "hashcheck builds" "$(cat "$S9/build.err")"
if ! tests/tools/hashagree "$S9"; then
    bad "hash: the C XXH64 gives the published values"
elif tests/hash/hashcheck "$S9/hash.data" 2> "$S9/hash.err" | cmp -s - "$S9/hash.want"; then
    ok "hash: XXH64 of every length 0 to 1000 agrees with C, all at once and in pieces of 1 to 40 bytes"
else
    bad "hash: lengths 0 to 1000" "$(cat "$S9/hash.err")"
fi
head -c 100000000 /dev/urandom > "$S9/big" 2> /dev/null
printf 'tail' >> "$S9/big"
hash_ok=yes
for args in "--file" "--first 0" "--first 4096" "--first 4097" "--first 100000004" "--first 999999999"; do
    want=$(writes hashagree "$S9/big" $args)
    got=$(tests/hash/hashcheck $args "$S9/big")
    [ -n "$want" ] && [ "$want" = "$got" ] || { hash_ok="$args: C $want, JP10 $got"; break; }
done
[ "$hash_ok" = yes ] && ok "hash: hash_file of a 100 MB file agrees with C, whole and by its first 0, 4096, 4097 and more bytes" \
    || bad "hash: a large file" "$hash_ok"
rm -f "$S9/big"
got=$(tests/hash/hashcheck --file "$S9" 2>&1)
[ "$got" = "error Is a directory" ] && ok "hash: hash_file of a folder gives: $got" \
    || bad "hash: hash_file of a folder" "$got"
# hash_file notices a change in a file that takes more than one read
# (a file read in one go is taken as it comes): a file of 20 MB that grows
# while it is hashed, tried up to 50 times
head -c 20000000 /dev/zero > "$S9/growing" 2> /dev/null
( while :; do echo more >> "$S9/growing"; done ) &
grower=$!
got=
for try in $(seq 1 50); do
    got=$(tests/hash/hashcheck --file "$S9/growing" 2>&1)
    [ "$got" = "error File changed while being read" ] && break
done
kill $grower 2> /dev/null
wait $grower 2> /dev/null
[ "$got" = "error File changed while being read" ] && ok "hash: hash_file of a large file that grows while it is read gives: $got" \
    || bad "hash: hash_file of a growing file" "$got"
rm -f "$S9/growing"

# wide: the high half of a multiply, unsigned and signed, against C's __int128
wide_pairs=$(numbers wideagree "$S9" 100000 1)
for kind in normal check; do
    what="wide: the high half of $wide_pairs multiplies, unsigned and signed, is C's: every edge by every edge, and 100000 random pairs ($kind build)"
    if ! jbuild $kind tests/wide/widecheck.j10 2> "$S9/build.err"; then
        bad "$what" "$(cat "$S9/build.err")"
    elif tests/wide/widecheck "$S9/wide.data" > "$S9/wide.got" 2> "$S9/wide.err" && cmp -s "$S9/wide.got" "$S9/wide.want"; then
        ok "$what"
    else
        bad "$what" "$(cat "$S9/wide.err"; diff "$S9/wide.want" "$S9/wide.got" | head -3)"
    fi
done

# bitops: the bits counted, and one bit by its number, against gcc's builtins and plain C;
# and the number of a bit that there is not: its low 6 bits count, as in shl, and a
# program built with --check stops, at a line of the library
bit_lines=$(numbers bitopsagree "$S9" 100000 1)
for kind in normal check; do
    what="bitops: all seven functions give what C gives for $bit_lines numbers and bits: 0, all ones and every single bit with every bit, and 100000 random ones ($kind build)"
    far="bitops: bit 64, 65, 127, 128, -64 and -1 are bits 0, 1, 63, 0, 0 and 63 for test, set, clear and flip (normal build)"
    [ $kind = normal ] || far="bitops: test, set, clear and flip stop at bit 64, 65, 127, 128, -64 and -1, at a line of lib/bitops.j10 (check build)"
    if ! jbuild $kind tests/bitops/bitopscheck.j10 2> "$S9/build.err"; then
        bad "$what" "$(cat "$S9/build.err")"
        bad "$far" "bitopscheck does not build"
        continue
    elif tests/bitops/bitopscheck "$S9/bitops.data" > "$S9/bitops.got" 2> "$S9/bitops.err" && cmp -s "$S9/bitops.got" "$S9/bitops.want"; then
        ok "$what"
    else
        bad "$what" "$(cat "$S9/bitops.err"; diff "$S9/bitops.want" "$S9/bitops.got" | head -3)"
    fi
    far_bad=
    for how in test set clear flip; do
        for pair in 64:0 65:1 127:63 128:0 -64:0 -1:63; do
            got=$(tests/bitops/bitopscheck $how ${pair%:*} 2>&1; echo "status $?")
            if [ $kind = normal ]; then
                [ "$got" = "$(tests/bitops/bitopscheck $how ${pair#*:} 2>&1; echo "status $?")" ] && [ "${got#*status }" = 0 ]
            else
                echo "$got" | tr '\n' ' ' | grep -q "^[^ ]*lib/bitops\.j10:[0-9]*: check: shift count ${pair%:*} is too large for a u64 status 101 \$"
            fi || far_bad="$far_bad$how ${pair%:*}: $got
"
        done
    done
    [ -z "$far_bad" ] && ok "$far" || bad "$far" "$(echo "$far_bad" | head -4)"
done

# dupes: the right answer, from tests/dupes-scripts/answer.sh (find, cmp
# and awk alone); its status is 3 if dupes did not give back all its memory.
# On the difficult folder in the normal, junk and --check builds; on random
# folders from tests/tools/dupesfolder with a fixed seed; and again with every
# hash 0 or 1, so that only the byte-by-byte compare keeps different files apart.
DU="$PWD/$S9/dupes"                    # absolute: the random runs change folder
mkdir -p "$DU"
jbuild normal tests/dupes.j10 2> "$S9/build.err" || bad "dupes builds" "$(cat "$S9/build.err")"
cp tests/dupes "$DU/dupes-normal"
jbuild junk tests/dupes.j10 2> /dev/null && cp tests/dupes "$DU/dupes-junk"
jbuild check tests/dupes.j10 2> /dev/null && cp tests/dupes "$DU/dupes-check"
jbuild normal tests/dupes.j10 2> /dev/null
# every hash 0 or 1: a copy of jp10 whose hash library keeps one bit
mkdir -p "$DU/h01/lib"
cp src/*.c src/*.h "$DU/h01/"
cp lib/*.j10 "$DU/h01/lib/"
if tests/tools/mutate tests/dupes-scripts/hash01.mut "$DU/h01" && ! cmp -s lib/hash.j10 "$DU/h01/lib/hash.j10" \
   && gcc -std=c99 -O1 -DJP10_SYSCALLS="\"$DU/h01/lib/syscalls.j10\"" -o "$DU/h01/jp10" "$DU"/h01/*.c \
   && cp tests/dupes.j10 "$DU/h01/dupes.j10" && "$DU/h01/jp10" build "$DU/h01/dupes.j10" 2> /dev/null; then
    cp "$DU/h01/dupes" "$DU/dupes-hash01"
else
    bad "dupes: a build with every hash 0 or 1" "it does not build"
fi

# the answer script on the difficult folder
[ $ROOT_USER = no ] || skip "dupes: files and folders it cannot read, in the difficult folder and the random ones (section 23)" "$NEED_USER" 0
sh tests/dupes-scripts/answer.sh "$S9/difficult" > "$DU/difficult.ans" 2> /dev/null
for kind in normal junk check hash01; do
    "$DU/dupes-$kind" -p "$S9/difficult" > "$DU/difficult.p" 2> /dev/null
    du_js=$?
    if [ $du_js != 3 ] && cmp -s "$DU/difficult.ans" "$DU/difficult.p"; then
        ok "dupes: on the difficult folder, -p gives the answer find, cmp and awk work out, and all its memory back ($kind build)"
    else
        bad "dupes: the right answer on the difficult folder ($kind build)" "status $du_js" "$(diff "$DU/difficult.ans" "$DU/difficult.p" | head -6)"
    fi
done

# a hard link whose file is named twice
mkdir -p "$DU/twice"
printf 'same\n' > "$DU/twice/a"
ln -f "$DU/twice/a" "$DU/twice/b"
printf 'same\n' > "$DU/twice/c"
(cd "$DU/twice" && "$DU/dupes-normal" a a b c > "$DU/twice.out" 2>&1)
if cmp -s "$DU/twice.out" tests/dupes-scripts/twice.expected; then
    ok "dupes: a hard link stays in the report when its file is named twice (dupes a a b c)"
else
    bad "dupes: a hard link whose file is named twice" "$(diff tests/dupes-scripts/twice.expected "$DU/twice.out")"
fi

TOP=$PWD
# one folder spelled two or three ways (r, ./r, r/, in every order): each
# file is one directory entry, named once, by the spelling that sorts
# first; the hard link r/b is still "also named"; 3 files compared.  As
# the answer script says (-p)
mkdir -p "$DU/spell/r"
printf 'same\n' > "$DU/spell/r/a"
ln -f "$DU/spell/r/a" "$DU/spell/r/b"
printf 'same\n' > "$DU/spell/r/c"
du_spell_bad=
du_spell_sets=0
for set in "r" "./r" "r/" "r ./r" "./r r" "r r/" "r/ r" "./r r/" "r/ ./r" \
           "r ./r r/" "r r/ ./r" "./r r r/" "./r r/ r" "r/ r ./r" "r/ ./r r"; do
    du_spell_sets=$((du_spell_sets + 1))
    cd "$DU/spell"
    set -f
    "$DU/dupes-normal" $set > got.out 2>&1
    links=$(grep -c '^      also named .*r/b (a hard link: the same file)$' got.out)
    "$DU/dupes-normal" -p $set > got.p 2> /dev/null
    du_js=$?
    sh "$TOP/tests/dupes-scripts/answer.sh" $set > answer.p 2> /dev/null
    set +f
    cd "$TOP"
    if [ $du_js = 3 ] || [ "$links" != 1 ] || [ "$(grep -c 'also named' "$DU/spell/got.out")" != 1 ] \
       || ! grep -q '(3 files compared)\.$' "$DU/spell/got.out" \
       || ! cmp -s "$DU/spell/answer.p" "$DU/spell/got.p"; then
        du_spell_bad="dupes $set: status $du_js, $(cat "$DU/spell/got.out" | tr '\n' '|') answer: $(cat "$DU/spell/answer.p" | tr '\n' '|')"
        break
    fi
done
if [ -z "$du_spell_bad" ]; then
    ok "dupes: one folder spelled r, ./r and r/, in $du_spell_sets orders: each file named once, the hard link still also named, as the answer script says"
else
    bad "dupes: one folder spelled two ways" "$du_spell_bad"
fi

# random folders, the same seeds every time
TOP=$PWD
du_folders=0
du_bad=
for seed in $(seq 1 60); do
    R="$DU/r$seed"
    [ -d "$R" ] && chmod -R u+rwx "$R"
    rm -rf "$R"
    mkdir -p "$R"
    ops=$(tests/tools/dupesfolder "$R" $seed) && [ -n "$ops" ] || { du_bad="dupesfolder $seed failed, or said nothing"; break; }
    du_folders=$((du_folders + 1))
    (cd "$R" && set -f && sh "$TOP/tests/dupes-scripts/answer.sh" $ops > answer.p 2> /dev/null)
    for kind in normal junk check hash01; do
        [ $kind != normal ] && [ $((seed % 4)) != 0 ] && continue
        (cd "$R" && set -f && "$DU/dupes-$kind" -p $ops > got.p 2> /dev/null)
        [ $? != 3 ] && cmp -s "$R/answer.p" "$R/got.p" \
            || { du_bad="seed $seed [$ops], $kind build, -p against the answer, or status 3: $(diff "$R/answer.p" "$R/got.p" | head -4)"; break 2; }
    done
done
if [ -z "$du_bad" ]; then
    ok "dupes: $du_folders random folders give the answer find, cmp and awk work out, and dupes gives all its memory back (normal build; junk, --check and every-hash-0-or-1 builds on a quarter of them)"
else
    bad "dupes: random folders" "$du_bad"
fi
# jp10 users: every line that uses a library's public name, and nothing
# that only looks like one (a comment, a string, a field, offsetof's
# field, a program's own name); two libraries of one name each with their
# own; --check with the library's Changes note where the error names a
# line that uses the name; and files and folders it cannot read, reported
for name in area sides; do
    want=tests/users/$name.expected
    [ $name = sides ] && name=SIDES
    $JP10 users $name tests/users/a tests/users/b tests/users/c > "$S9/users.out" 2>&1
    if cmp -s "$S9/users.out" "$want"; then
        ok "jp10 users $name: every use, in the library each file really uses, and no false ones"
    else
        bad "jp10 users $name" "$(diff "$want" "$S9/users.out")"
    fi
done
mkdir -p "$S9/users"
cp -r tests/users/a tests/users/b tests/users/c "$S9/users/"
cp tests/users/changed-shapes.j10 "$S9/users/a/shapes.j10"
(cd "$S9/users" && "$JP10_ABS" users --check area a b c) > "$S9/users.out" 2>&1
if cmp -s "$S9/users.out" tests/users/check.expected; then
    ok "jp10 users --check: the error on a later line names the call, and the change note is shown beside it"
else
    bad "jp10 users --check" "$(diff tests/users/check.expected "$S9/users.out")"
fi
if [ $ROOT_USER = no ]; then
    cp tests/users/a/one.j10 "$S9/users/a/locked.j10"
    chmod 000 "$S9/users/a/locked.j10"
    mkdir -p "$S9/users/d/inner"
    chmod 000 "$S9/users/d/inner"
    (cd "$S9/users" && "$JP10_ABS" users SIDES a d) > "$S9/users.out" 2>&1
    status=$?
    chmod 755 "$S9/users/d/inner"
    if [ $status = 1 ] && grep -qx 'cannot read a/locked.j10: Permission denied' "$S9/users.out" \
       && grep -q '^cannot read: .*d/inner' "$S9/users.out"; then
        ok "jp10 users reports a file and a folder it cannot read, and exits with 1"
    else
        bad "jp10 users with a file and a folder it cannot read" "status $status" "$(cat "$S9/users.out")"
    fi
else
    skip "jp10 users with a file and a folder it cannot read (section 23)" "$NEED_USER"
fi

# The public list: every public declaration in lib/ is as tests/public.list
# says, or has a new note in its library's Changes banner.  Then in a copy:
# a changed constant and a removed function without notes must fail, and
# pass once a note is there.
if sh tests/public-list.sh check "$JP10" > "$S9/public.out" 2>&1; then
    ok "the public declarations of lib/ are as tests/public.list has them$(grep '^new:' "$S9/public.out" | sed 's/^new:/; new:/')"
else
    bad "the public declarations of lib/" "$(cat "$S9/public.out")"
fi
PU="$S9/public"
mkdir -p "$PU/tests"
cp -r lib "$PU/"
cp tests/public.list tests/public-list.sh "$PU/tests/"
sed -i 's/^        public SORT_DOWN = 16 /        public SORT_DOWN = 32 /' "$PU/lib/sort.j10"
sed -i '/^    public sort_text_reads(/,/^        changes/d' "$PU/lib/sort.j10"
sed -i '/^function sort_text_reads {/,/^}/d' "$PU/lib/sort.j10"
(cd "$PU" && sh tests/public-list.sh check "$JP10_ABS") > "$S9/public.out" 2>&1
status=$?
if [ $status = 1 ] && grep -qx 'lib/sort.j10: SORT_DOWN changed without a note' "$S9/public.out" \
   && grep -qx 'lib/sort.j10: sort_text_reads is gone without a note' "$S9/public.out"; then
    ok "the public list: a changed constant and a removed function without notes fail"
else
    bad "the public list: changes without notes" "status $status" "$(cat "$S9/public.out")"
fi
{
    sed -n '1,3p' "$PU/lib/sort.j10"
    printf '%s\n' '##  Changes, newest first' '##  2026-12-21  SORT_DOWN' '##      was: 16  now: 32' \
        '##  2026-12-21  sort_text_reads' '##      was: a function  now: gone  fix: sort_text'
    sed -n '4,$p' "$PU/lib/sort.j10"
} > "$PU/sort.new" && mv "$PU/sort.new" "$PU/lib/sort.j10"
if (cd "$PU" && sh tests/public-list.sh check "$JP10_ABS") > "$S9/public.out" 2>&1; then
    ok "the public list: the same changes pass with a note for each in the Changes banner"
else
    bad "the public list: changes with notes" "$(cat "$S9/public.out")"
fi
# the message for a library there is not
if said=$(sh tests/liblist.sh "$JP10" "$OUT/liblist" 2>&1); then
    ok "the message for a library that does not exist names every library in lib/: $said"
else
    bad "the message for a library that does not exist names every library in lib/" "$said"
fi

# make public-list is no way round the check: a change with no note is
# refused, and the list is left as it was.
PU2="$S9/public2"
mkdir -p "$PU2/tests"
cp -r lib "$PU2/"
cp tests/public.list tests/public-list.sh "$PU2/tests/"
sed -i 's/^        public SORT_DOWN = 16 /        public SORT_DOWN = 32 /' "$PU2/lib/sort.j10"
(cd "$PU2" && sh tests/public-list.sh write "$JP10_ABS") > "$S9/public.out" 2>&1
status=$?
if [ $status = 1 ] && cmp -s tests/public.list "$PU2/tests/public.list" \
   && grep -qx 'lib/sort.j10: SORT_DOWN changed without a note' "$S9/public.out"; then
    ok "make public-list refuses a change with no note, and leaves the list as it was"
else
    bad "make public-list with a change that has no note" "status $status" "$(cat "$S9/public.out")"
fi
# The same thing changed twice on one day: once the first change is
# accepted, the second needs a note of its own, with the same date and name,
# and passes with it.
(cd "$PU" && sh tests/public-list.sh write "$JP10_ABS") > "$S9/public.out" 2>&1 \
    || bad "make public-list accepts changes with notes" "$(cat "$S9/public.out")"
sed -i 's/^        public SORT_DOWN = 32 /        public SORT_DOWN = 64 /' "$PU/lib/sort.j10"
(cd "$PU" && sh tests/public-list.sh check "$JP10_ABS") > "$S9/public.out" 2>&1
status=$?
sed -i '/^##  Changes, newest first/a ##  2026-12-21  SORT_DOWN\n##      was: 32  now: 64' "$PU/lib/sort.j10"
if [ $status = 1 ] && grep -qx 'lib/sort.j10: SORT_DOWN changed without a note' "$S9/public.out" \
   && (cd "$PU" && sh tests/public-list.sh check "$JP10_ABS") > "$S9/public.out" 2>&1; then
    ok "the public list: a second change on the same day needs a second note, and passes with it"
else
    bad "the public list: a second change on the same day" "status $status" "$(cat "$S9/public.out")"
fi

# A C tool that writes past a buffer has to stop here too, and not only where
# gcc has _FORTIFY_SOURCE on by itself, as Ubuntu's: every line that builds one.
grep -nE '(gcc|CC\)).* -o ' Makefile tests/*.sh tests/*/*.sh \
    | grep -E 'tests/tools|/tools/|^Makefile:.*(-O1.*\$@|xside)' > "$OUT/fortify.all"
sh_none=$(grep -vE 'FORTIFY|fortify' "$OUT/fortify.all" | head -5)
printf '#include <string.h>\nint main(int n, char **a) { char b[4]; return strcpy(b, a[n - 1])[0]; }\n' > "$OUT/fortify.c"
gcc $FORTIFY -O1 -w -o "$OUT/fortify" "$OUT/fortify.c"
"$OUT/fortify" "longer than four" > /dev/null 2> "$OUT/fortify.err"
status=$?
if [ $(wc -l < "$OUT/fortify.all") -ge 12 ] && [ -z "$sh_none" ] && [ $status = 134 ]; then
    ok "every C tool is built so that writing past a buffer stops it ($(wc -l < "$OUT/fortify.all") places)"
else
    bad "every C tool is built so that writing past a buffer stops it" "status $status, $(wc -l < "$OUT/fortify.all") places" "$sh_none"
fi

# tmux, xterm, gdb and jpterm run what SHELL says.  A test that did not set it
# would run the shell of whoever runs the tests, with their settings (Ted).
sh_none=""
for f in $(find tests -name '*.sh' ! -path 'tests/out/*'); do
    grep -q '^export SHELL=/bin/sh ' "$f" || grep -qE '^\. .*/(display|window)\.sh"$' "$f" || sh_none="$sh_none $f"
done
if [ -z "$sh_none" ] && [ "$SHELL" = /bin/sh ]; then
    ok "every script of the tests sets SHELL itself"
else
    bad "every script of the tests sets SHELL itself" "not in:$sh_none"
fi

chmod -R u+rwx "$S9" 2> /dev/null

}       # section 23

# ------------------------------------------------------------------
# 24. jp10 learn: C as gcc compiled it, in JP10 (after stage 9)
# ------------------------------------------------------------------
section_24() {
# (self/cmdtest.sh, in the gate, compares it with jp10-seed learn, to the byte)

# Each lesson in learn/: jp10 learn's output is what tests/learn/LESSON.expected
# says, and builds; then tests/tools/learnagree runs each function on 10,000
# random inputs and the difficult ones, through the C and through the
# JP10, in the normal, junk and --check builds, and the results and the
# memory left behind must be the same.
LE="$OUT/learn"
mkdir -p "$LE"

# Its folder in TMPDIR is gone after every way out: C it can write, gcc
# refusing the C or an option, a function that is not there, a name JP10
# cannot have, and a function it refuses.
LT=$OUT/learn/tmp         # said in full: it is removed
rm -rf "$LT"
mkdir -p "$LT"
cp learn/count.c "$LE/2count.c"
cp learn/count.c "$LE/loop.c"
left=
for try in "0 learn/count.c" "1 tests/learn/broken.c" "1 learn/count.c -- -fno-such-option" "1 learn/count.c nothing" \
           "1 $LE/2count.c" "1 $LE/loop.c" "1 learn/bits.c"; do
    TMPDIR=$PWD/$LT $JP10 learn ${try#* } > "$LE/left.out" 2>&1
    status=$?
    if [ $status != "${try%% *}" ] || [ -n "$(ls -A "$LT")" ]; then
        left="$left jp10 learn ${try#* }: status $status, left $(ls -A "$LT");"
        rm -rf "$LT"
        mkdir "$LT"
    fi
done
if [ -z "$left" ]; then
    ok "learn: nothing is left in TMPDIR, whether it works or not (gcc refusing the C, and five more)"
else
    bad "learn: nothing is left in TMPDIR" "$left"
fi

# A build said nothing, or only how many notes there are.
only_notes() {      # SAID
    [ -z "$(sed '/^[0-9][0-9]* notes*$/d' "$1")" ]
}
learn_lesson() {    # LESSON [FOLDER [STATUS]]: the C is FOLDER/LESSON.c (learn/ if not given)
    src="${2:-learn}/$1.c"
    $JP10 learn "$src" > "$LE/$1.j10" 2> "$LE/$1.err"
    status=$?
    if [ $status != "${3:-0}" ]; then
        bad "jp10 learn $src exits with ${3:-0}" "status $status" "$(cat "$LE/$1.err")"
        return
    fi
    if [ "$GCC_MAJOR" != "$LEARN_GCC" ]; then
        skip "jp10 learn $src against tests/learn/$1.expected, which is gcc $LEARN_GCC's; this is gcc ${GCC_MAJOR:-?}" \
             "gcc $LEARN_GCC"
    elif cmp -s "$LE/$1.j10" "tests/learn/$1.expected"; then
        ok "jp10 learn $src writes what tests/learn/$1.expected says (gcc $LEARN_GCC)"
    else
        bad "jp10 learn $src" "$(diff "tests/learn/$1.expected" "$LE/$1.j10" | head -20)"
    fi
    if ! tests/tools/learnagree "$1" "$LE" $LEARN_INPUTS > "$LE/$1.counts" 2>&1; then
        bad "learnagree $1" "$(cat "$LE/$1.counts")"
        return
    fi
    for kind in normal junk check; do
        case $kind in
            normal) (cd "$LE" && $JP10_ABS build "drive_$1.j10") > "$LE/$1.build" 2>&1 ;;
            junk) (cd "$LE" && JP10_TEST_BUILD=1 $JP10_ABS build "drive_$1.j10") > "$LE/$1.build" 2>&1 ;;
            check) (cd "$LE" && $JP10_ABS build --check "drive_$1.j10") > "$LE/$1.build" 2>&1 ;;
        esac
        if [ $? != 0 ] || { [ $kind != junk ] && ! only_notes "$LE/$1.build"; }; then
            bad "the driver for $1 builds ($kind)" "$(cat "$LE/$1.build")"
            continue
        fi
        (cd "$LE" && "./drive_$1" "$1.in") > "$LE/$1.got" 2>&1
        if cmp -s "$LE/$1.got" "$LE/$1.want"; then
            ok "learn: $1 agrees with its C in the $kind build ($(paste -sd, "$LE/$1.counts" | sed 's/,/; /g'))"
        else
            bad "learn: $1 against its C ($kind build)" "$(diff "$LE/$1.want" "$LE/$1.got" | head -6)"
        fi
    done
}
for lesson in count length largest reverse pairs months fib divide primes items list; do
    learn_lesson $lesson
done
learn_lesson bits learn 1               # parity is refused: decision 1
learn_lesson widen tests/learn          # widenings gcc does each way
learn_lesson inplace tests/learn 1      # a lea in place, its register renamed: plus9 needs a second place
# a lea that writes the register it reads, under a new name (gcc's
# leaq (%rax,%rax,4), %rax from five to t25): written by its new name, and
# with a shift, refused by learn before jp10 check sees it
if grep -q '^    mov v1, t25 .*gcc: leaq (%rax,%rax,4), %rax$' "$LE/inplace.j10" \
   && grep -q '^    imul 5, t25$' "$LE/inplace.j10" \
   && grep -q '^#   why:  gcc: leaq (%rdx,%rsi,4), %rdx needs a second place to work in$' "$LE/inplace.j10"; then
    ok "learn: a lea in place that renames its register is written by the new name, or refused by learn"
else
    bad "learn: a lea in place that renames its register" "$(grep -n 'lea\|why' "$LE/inplace.j10")"
fi
learn_lesson faults tests/learn 1       # the faults of 2.0: widths and signs
learn_lesson moved tests/learn 1        # a copy used after what it was copied from has changed
# what learn cannot say in JP10 is refused by a rule of its own, and never by jp10 check
if grep -q 'not written in JP10: cut_return low_cleared zeros_above zeros_read$' "$LE/faults.err" \
   && grep -q 'not written in JP10: item_before item_later$' "$LE/moved.err" \
   && [ "$(grep -c '^#   why:  gcc: mov[bs].* are read after it: JP10 ' "$LE/faults.j10")" = 2 ] \
   && ! grep -q "jp10's own check" "$LE/faults.j10" "$LE/moved.j10"; then
    ok "learn: a register written in part, zeros above a signed number, and an index that changed are refused with their reasons"
else
    bad "learn: the faults of 2.0" "$(cat "$LE/faults.err" "$LE/moved.err")" "$(grep -h 'why' "$LE/faults.j10" "$LE/moved.j10")"
fi
learn_lesson tophalf tests/learn        # the top half of a multiply, by lib/wide
# a C file named wide.c cannot use JP10's wide, nor a C function of one of its names
# (in a folder of its own: a wide.j10 beside the lessons would be a second wide)
mkdir -p "$LE/names"
printf 'unsigned long tenth(unsigned long n) { return n / 10; }\n' > "$LE/names/wide.c"
printf 'unsigned long tenth(unsigned long n) { return n / 10; }\nint mul_high_i64(int a) { return a; }\n' > "$LE/names/taken.c"
$JP10 learn "$LE/names/wide.c" > "$LE/names/wide.j10" 2> /dev/null; wide_was=$?
$JP10 learn "$LE/names/taken.c" > "$LE/names/taken.j10" 2> /dev/null; taken_was=$?
if [ "$wide_was $taken_was" = "1 1" ] && grep -q '^#   why:  gcc: .*Give the C file another name$' "$LE/names/wide.j10" \
   && grep -q '^#   why:  gcc: .*which has a function mul_high_i64, and so has the C[.]' "$LE/names/taken.j10" \
   && grep -q '^function mul_high_i64 {$' "$LE/names/taken.j10"; then
    ok "learn: a C file named wide.c, or a C function named as one of wide's, is refused where it needs JP10's wide"
else
    bad "learn: names that JP10's wide has" "status $wide_was and $taken_was" "$(grep -h 'why' "$LE/names/wide.j10" "$LE/names/taken.j10")"
fi
learn_lesson clib tests/learn 1         # the C library: complain calls perror, which cstd lacks
# C's own functions: use cstd and use cmath at the top, and one that neither
# declares refused, naming it
if grep -q '^use cmath$' "$LE/clib.j10" && grep -q '^use cstd$' "$LE/clib.j10" \
   && grep -q 'call printf("n is %ld, d is %f\\n", n, d)' "$LE/clib.j10" \
   && grep -q 'a call to perror, which is neither in this file nor declared by use cstd or use cmath' "$LE/clib.j10" \
   && grep -q 'not written in JP10: complain$' "$LE/clib.err"; then
    ok "learn: calls to the C library through use cstd and use cmath, and perror refused"
else
    bad "learn: the C library calls" "$(grep -n 'use c\|printf\|perror' "$LE/clib.j10")"
fi
learn_lesson casts tests/learn 1        # pointers as another kind, and divisions C cuts
if [ "$(grep -c '^#   why:  gcc: i*div[lq] .* leaves a \(quotient\|remainder\) of \(64\|32\) bits, and only the low .*decision 1)$' "$LE/casts.j10")" = 3 ] \
   && ! grep -q "jp10's own check" "$LE/casts.j10" && grep -q 'not written in JP10: cut_quotient cut_remainder cut_int$' "$LE/casts.err" \
   && grep -q '^ *mov malloc(8) as \*two, t' "$LE/casts.j10" && grep -q 'call memset(a as \*u8, 0, ' "$LE/casts.j10"; then
    ok "learn: a pointer passed or returned as another kind gets its as, and a division C cuts short is refused by decision 1"
else
    bad "learn: pointers as another kind, and divisions C cuts short" "$(grep -n ' as \*\|why' "$LE/casts.j10")"
fi
# a struct refused for one of its fields goes from the top of the output,
# and one its other fields brought in stays only where a function uses it
$JP10 learn tests/learn/closed.c > "$LE/closed.j10" 2> "$LE/closed.err"
if (cd "$LE" && $JP10_ABS check closed.j10) > "$LE/closed.out" 2>&1 && [ ! -s "$LE/closed.out" ] \
   && grep -q '^# picture_count: not written in JP10$' "$LE/closed.j10" \
   && grep -q '^function size_wide {$' "$LE/closed.j10" \
   && grep -q '^struct  public size {$' "$LE/closed.j10" && ! grep -q 'public picture {\|(null)' "$LE/closed.j10"; then
    ok "learn: a struct with a pointer to one only declared is refused whole, and leaves nothing at the top"
else
    bad "learn: a struct with a pointer to one only declared" "$(cat "$LE/closed.err" "$LE/closed.out")" \
        "$(grep -n 'public\|not written' "$LE/closed.j10")"
fi
# a refused function: no JP10 for it, its C line, gcc's instruction and the
# reason where it would be, and its name at the end with status 1
if grep -q '^# parity: not written in JP10$' "$LE/bits.j10" \
   && grep -q '^#   bits.c:21:  return x & 1;$' "$LE/bits.j10" \
   && grep -q '^#   gcc:  andl \$1, %eax$' "$LE/bits.j10" \
   && grep -q 'decision 1' "$LE/bits.j10" && ! grep -q 'parity(' "$LE/bits.j10" \
   && grep -q 'not written in JP10: parity$' "$LE/bits.err"; then
    ok "learn: a refused function gets its C line, gcc's instruction and the reason, and no JP10"
else
    bad "learn: the refused parity" "$(cat "$LE/bits.err")"
fi
# what jp10 learn writes must build as it is, with nothing to say
for lesson in count length largest reverse pairs months fib divide bits primes widen inplace items list clib casts tophalf faults moved; do
    if (cd "$LE" && $JP10_ABS check "$lesson.j10") > "$LE/check.out" 2>&1 && [ ! -s "$LE/check.out" ]; then
        ok "learn: $lesson.j10 checks with no error or warning"
    else
        bad "learn: $lesson.j10 checks" "$(cat "$LE/check.out")"
    fi
done
# C that does not compile: gcc's own message, and status 1
$JP10 learn tests/learn/broken.c > "$LE/broken.out" 2>&1
status=$?
if [ $status = 1 ] && grep -q 'broken.c:4:.*error: expected' "$LE/broken.out" \
   && grep -q "gcc could not compile" "$LE/broken.out"; then
    ok "learn: C that does not compile shows gcc's message, and status 1"
else
    bad "learn: C that does not compile" "status $status" "$(cat "$LE/broken.out")"
fi
# how it starts gcc, objdump and jp10 check: tests/learnstart.sh, for section 12 too
for each in "long: a TMPDIR or gcc options of thousands of bytes cut no command" \
            "missing: without a gcc it says that gcc could not be started" \
            "refused: a process that Linux refuses is an error, for each command it starts"; do
    if [ "${each%%:*}$ROOT_USER" = refusedyes ]; then
        skip "learn: ${each#*: }" "$NEED_USER"
    elif sh tests/learnstart.sh "$JP10_ABS" "$LE/start" "${each%%:*}" > "$LE/start.out" 2>&1; then
        ok "learn: ${each#*: }"
    else
        bad "learn: ${each#*: }" "$(cat "$LE/start.out")"
    fi
done
# C it once crashed on or refused without need: tests/learncode.sh, for section 12 too
for each in "inline: an inline function with code of its own is written like any other" \
            "clone: a clone that gcc makes of a function is not taken for it" \
            "nameless: a function without a name stops it" \
            "jump: goto *p is a jump out of the function" \
            "multiply: a multiply that only writes its target is no cut of what was there" \
            "unnamed: a parameter without a name refuses its function, and no other" \
            "longcall: a call goes to the function it names, however long the name" \
            "second: a long variable name that needs a second one gets it" \
            "twonames: two long variable names that differ at their end stay two" \
            "longtype: two long struct names that differ at their end stay two" \
            "keptnote: gcc's instruction stands beside its line, among many lines" \
            "ownnote: a note of a refused function does not turn up in the next one" \
            "widecast: a number of the other sign goes into a wide multiply with its as" \
            "divisor: a division is named beside a wide multiply only when its numbers are the last ones" \
            "multiple: 7 * (x / 7) does not stop --check half way, and what overflows still does" \
            "folder: a folder with the name of a C file cannot be opened" \
            "bits: the numbers a test of bits is for: none, and up to the last bit"; do
    if sh tests/learncode.sh "$JP10_ABS" "$LE/code" "${each%%:*}" > "$LE/code.out" 2>&1; then
        ok "learn: ${each#*: }"
    else
        bad "learn: ${each#*: }" "$(cat "$LE/code.out")"
    fi
done
# an objdump that writes something learn does not expect (here a relocation on
# a line of its own, which -w puts beside the instruction): it stops with the
# line, and guesses nothing
mkdir -p "$LE/bin"
cat > "$LE/bin/objdump" <<'EOF2'
#!/bin/sh
PATH=${PATH#*:}         # the real one, after this folder
objdump "$@" | sed 's/^\( *[0-9a-f]*:\)\(.*\)$/\1\2\n\1\tR_X86_64_PLT32\tnowhere/'
EOF2
chmod +x "$LE/bin/objdump"
PATH="$ROOT/$LE/bin:$PATH" $JP10 learn learn/count.c > "$LE/objdump.out" 2> "$LE/objdump.err"
status=$?
if [ $status = 1 ] && [ ! -s "$LE/objdump.out" ] \
   && grep -q 'objdump wrote something it does not expect, in the instructions:$' "$LE/objdump.err" \
   && grep -q 'R_X86_64_PLT32	nowhere$' "$LE/objdump.err"; then
    ok "learn: an objdump it does not know stops it, with the line, and nothing is guessed"
else
    bad "learn: an objdump it does not know" "status $status" "$(head -5 "$LE/objdump.err")"
fi
# docs/learn.md: its worked lesson and its refused function are what jp10
# learn prints for them
awk '/^```text$/ { n++; on = 1; next } /^```$/ { on = 0 } on && n == 2' docs/learn.md > "$LE/doc_count.out"
awk '/^```text$/ { n++; on = 1; next } /^```$/ { on = 0 } on && n == 3' docs/learn.md > "$LE/doc_parity.out"
if cmp -s "$LE/doc_count.out" tests/learn/count.expected \
   && sed -n '/^# parity: not written in JP10$/,/^#   why:/p' tests/learn/bits.expected \
      | cmp -s - "$LE/doc_parity.out"; then
    ok "learn: docs/learn.md shows what jp10 learn prints for count.c and the refused parity"
else
    bad "learn: docs/learn.md against jp10 learn" "$(diff tests/learn/count.expected "$LE/doc_count.out" | head -5)"
fi
# options after -- go to gcc, before learn's own (so -O2 does not win), and
# the header says them
$JP10 learn learn/length.c length -- -O2 -DUNUSED=1 > "$LE/opts.out" 2>&1
if [ $? = 0 ] && grep -q '^##  Made by: jp10 learn length.c length -- -O2 -DUNUSED=1, from gcc' "$LE/opts.out" \
   && [ "$(sed 3d "$LE/opts.out")" = "$($JP10 learn learn/length.c length 2>&1 | sed 3d)" ]; then
    ok "learn: options after -- go to gcc, and learn's own still decide the code"
else
    bad "learn: options after --" "$(head -5 "$LE/opts.out")"
fi
$JP10 learn tests/learn/broken.c -- -DNO_SUCH_THING > "$LE/opts.out" 2>&1
st=$?
$JP10 learn learn/length.c -- "-Dit's" > "$LE/opts2.out" 2>&1
st2=$?
if [ $st = 1 ] && [ $st2 = 1 ] && grep -q "a ' in the gcc option" "$LE/opts2.out"; then
    ok "learn: a gcc option with a ' is refused, and gcc's failure still gives status 1"
else
    bad "learn: a gcc option with a '" "$(cat "$LE/opts2.out")"
fi
# one function by name
$JP10 learn learn/length.c length > "$LE/one.out" 2>&1
if [ $? = 0 ] && grep -q '^function length {' "$LE/one.out" && ! grep -q 'function copy' "$LE/one.out"; then
    ok "learn: jp10 learn FILE.c NAME shows only that function"
else
    bad "learn: jp10 learn FILE.c NAME" "$(cat "$LE/one.out")"
fi
$JP10 learn learn/length.c nosuch > "$LE/one.out" 2>&1
if [ $? = 1 ] && grep -q 'has no function nosuch' "$LE/one.out"; then
    ok "learn: a function the file does not have is an error"
else
    bad "learn: a function the file does not have" "$(cat "$LE/one.out")"
fi

# jp10 learn's reasons for refusing, counted: one line each, "COUNT REASON",
# with the names and numbers taken out, and the three about variables on the
# stack (learn's gap, not JP10's) made one
learn_reasons() {
    sed 's/^#   why:  //
         s/^gcc: .* reads the low .*decision 1)$/C cuts a value to a smaller type (decision 1)/
         s/^gcc: .* cuts .* to [0-9]* bits (C.s silent cut.*/C cuts a value to a smaller type (decision 1)/
         s/^room on the stack for variables.*/variables on the stack (learn does not write them yet)/
         s/^a variable on the stack.*/variables on the stack (learn does not write them yet)/
         s/^the variable [A-Za-z_0-9]* is an array variable (it would be on the stack)/variables on the stack (learn does not write them yet)/
         s/^jp10.s own check: .*/jp10 check refused what learn wrote/
         s/^the parameter [A-Za-z_0-9]* /a parameter /
         s/^the variable [A-Za-z_0-9]* /a variable /
         s/^it calls [A-Za-z_0-9]*, which is not written in JP10/it calls a function that is refused/
         s/^a call to [A-Za-z_0-9]*, which is neither/a call to a C function, which is neither/
         s/^gcc: .*, which jp10 learn does not know$/an instruction jp10 learn does not know/
         s/^gcc: .* shifts .*, a signed value, as unsigned$/a shift whose sign is the other way/
         s/^gcc: .* shifts .*, an unsigned value, as signed$/a shift whose sign is the other way/
         s/^gcc: .* adds at [0-9]* bits, and the sum is read as .*/a 32-bit lea read as 64 bits/
         s/^gcc: .*, a move that depends on the flags.*/cmov, a move that depends on the flags/
         s/^gcc: .* on a u[0-9]*, which cvtsi2.. reads as signed/cvtsi2sd on an unsigned value/
         s/^the jump j[a-z]*, which JP10 does not have/a jump JP10 does not have (js, jns)/
         s/^the flags this jump reads would be changed.*/a step JP10 writes would change the flags a jump reads/
         s/^gcc: .* takes one pointer from another.*/one pointer taken from another/
         s/^gcc: [^ ]* [^ ]* //
         s/decision \([0-9]\)/decisionQ\1/
         s/\([^A-Za-z0-9_]\)[0-9][0-9]*\([^0-9]\)/\1N\2/g
         s/^[0-9][0-9]*\([^0-9]\)/N\1/
         s/  .*//
         s/decisionQ/decision /' | sort | uniq -c | sort -rn
}

# 500 random C functions, from tests/tools/cgen with its fixed seed: each
# one jp10 learn writes checks, and agrees with its C on RANDOM_INPUTS
# inputs (those C has an answer for, as each function's twin says) in the
# normal, junk and --check builds; each one it does not write is refused
# with a reason.  The reasons, counted, are in tests/out/learn/random/reasons.
learn_random() {    # FOLDER WHAT MOST KINDS [COUNT SEED copies]: jp10 check may refuse MOST of them
LR="$LE/$1"
what=$2 most=$3 kinds=$4
shift 4
many=${1:-500}
mkdir -p "$LR"
rm -f "$LR"/rnd* "$LR"/drive_rnd*
writes cgen "$LR" "$@"
$JP10 learn "$LR/rnd.c" > "$LR/rnd.j10" 2> "$LR/rnd.err"
status=$?
written=$(grep -c '^function r[0-9]* {' "$LR/rnd.j10")
refused=$(grep -c '^# r[0-9]*: not written in JP10$' "$LR/rnd.j10")
whys=$(grep -c '^#   why:  ' "$LR/rnd.j10")
bycheck=$(grep -c "^#   why:  jp10's own check" "$LR/rnd.j10")
grep -h '^#   why:  ' "$LR/rnd.j10" | learn_reasons > "$LR/reasons"
if [ $status -le 1 ] && [ $((written + refused)) = "$many" ] && [ "$whys" = "$refused" ] \
   && [ "$written" -gt 0 ] && ! grep -q 'This is a bug in jp10 learn' "$LR/rnd.err"; then
    ok "learn: $many $what: $written written, $refused refused, each with a reason"
else
    bad "learn: $many $what" "status $status, $written written, $refused refused, $whys reasons" \
        "$(tail -3 "$LR/rnd.err" | cut -c1-200)"
fi
# learn refuses what it cannot write before jp10 check sees it: the check
# refusing one is a mistake in learn, caught before it was printed
if [ "$bycheck" -le "$most" ]; then
    ok "learn: jp10 check refuses $bycheck of what learn writes for the $what (at most $most)"
else
    bad "learn: jp10 check refused $bycheck $what learn wrote, and not at most $most" \
        "$(grep "^#   why:  jp10's own check" "$LR/rnd.j10" | head -3 | cut -c1-160)"
fi
if (cd "$LR" && $JP10_ABS check rnd.j10) > "$LR/check.out" 2>&1 && [ ! -s "$LR/check.out" ]; then
    ok "learn: the JP10 of the $what checks with no error or warning"
else
    bad "learn: the JP10 of the $what checks" "$(head -5 "$LR/check.out")"
fi
if ! gcc $FORTIFY -std=c99 -O1 -DLEARN_RANDOM -I"$LR" -o "$LR/randagree" tests/tools/learnagree.c -lm \
        > "$LR/randagree.build" 2>&1 \
   || ! "$LR/randagree" rnd "$LR" $RANDOM_INPUTS > "$LR/rnd.counts" 2>&1; then
    bad "learnagree on the $what" "$(head -5 "$LR/randagree.build" "$LR/rnd.counts")"
else
    for kind in $kinds; do
        case $kind in
            normal) (cd "$LR" && $JP10_ABS build drive_rnd.j10) > "$LR/rnd.build" 2>&1 ;;
            junk) (cd "$LR" && JP10_TEST_BUILD=1 $JP10_ABS build drive_rnd.j10) > "$LR/rnd.build" 2>&1 ;;
            check) (cd "$LR" && $JP10_ABS build --check drive_rnd.j10) > "$LR/rnd.build" 2>&1 ;;
        esac
        if [ $? != 0 ] || { [ $kind != junk ] && ! only_notes "$LR/rnd.build"; }; then
            bad "the driver for the $what builds ($kind)" "$(head -5 "$LR/rnd.build")"
            continue
        fi
        (cd "$LR" && ./drive_rnd rnd.in) > "$LR/rnd.got" 2>&1
        if cmp -s "$LR/rnd.got" "$LR/rnd.want"; then
            ok "learn: the $written $what written agree with their C in the $kind build ($(grep -c ' inputs$' "$LR/rnd.counts") run, $(awk '/ inputs$/ { n += $2 } END { print n }' "$LR/rnd.counts") inputs)"
        else
            bad "learn: the $what against their C ($kind build)" \
                "these disagree: $(diff "$LR/rnd.want" "$LR/rnd.got" | awk '/^[<>]/ { print $2 }' | sort -u | tr '\n' ' ')"
        fi
    done
fi
}
# the second 500 copy a value, change what it was copied from, and use the copy:
# in 2.0 learn wrote some of those wrong and said nothing.  A few it writes are
# still refused by jp10 check (docs/papers/learn.md): that number may only go down.
# Not the --check build: gcc works out x % 7 with 8 * q - q, which may pass the
# largest number on the way, and --check stops there, saying so.
learn_random copies "random functions that change what they copied" 2 "normal junk" 500 1 copies
learn_random random "random C functions" 0 "normal junk check" 500
# The last of these 33 gives a NaN, and gcc -O1 and -Og give it two signs.  Neither is
# wrong, so learnagree takes any two NaNs as the same.
learn_random nans "random functions, one with a NaN of either sign" 0 normal 33 9004
if grep -q '^r033 nan$' "$LE/nans/rnd.want" && grep -q '^r033 nan$' "$LE/nans/rnd.got"; then
    ok "learn: a NaN is there to be compared, in the C and in the JP10"
else
    bad "learn: a NaN is there to be compared, in the C and in the JP10" "$(grep -h '^r033' "$LE/nans/rnd.want" "$LE/nans/rnd.got" | sort | uniq -c | head -4)"
fi

# jp10 learn on JP10's own source, src/ and tests/tools/: it never crashes or
# hangs (60 s a file), and every function is written and checked, or refused
# with a reason; jp10 check refuses none of what it writes.  Each file is
# compiled as the Makefile compiles it, through -- (-std=c99, and for
# src/learn.c the JP10_SYSCALLS it gives).  A file whose header is not
# installed, such as SDL's, is skipped, naming the header; one of the
# project's own headers missing is a failure.  The reasons, counted beside
# the random functions', are in tests/out/learn/own/reasons.
LO="$LE/own"
rm -rf "$LO"
mkdir -p "$LO"
own_files=0 own_skips=0 own_written=0 own_refused=0 own_bad=
: > "$LO/bad.txt"
for f in src/*.c tests/tools/*.c; do
    b=$(basename "$f" .c)
    case $f in tests/*) b=tools_$b ;; esac
    own_flags=                  # GTK's headers are in folders of their own
    grep -q '^#include <gtk/' "$f" && [ $HAVE_PKG = yes ] && own_flags=$(pkg-config --cflags gtk+-3.0 2> /dev/null)
    LC_ALL=C timeout 60 $JP10 learn "$f" -- -std=c99 '-DJP10_SYSCALLS="syscalls.j10"' $own_flags \
        > "$LO/$b.j10" 2> "$LO/$b.err"
    st=$?
    header=$(sed -n 's/^.*: fatal error: \(.*\): No such file or directory$/\1/p' "$LO/$b.err" | head -1)
    if [ $st = 1 ] && [ -n "$header" ] && ! grep -qF "\"$header\"" src/*.[ch] tests/tools/*.c; then
        skip "learn: $f, one of JP10's own files (section 24)" "the C header $header, which gcc cannot find" 0
        own_skips=$((own_skips + 1))
        rm -f "$LO/$b.j10"          # empty: nothing for the check below
        continue
    fi
    own_was=$own_bad
    w=$(grep -c '^function ' "$LO/$b.j10")
    r=$(grep -c '^# [A-Za-z_0-9]*: not written in JP10$' "$LO/$b.j10")
    y=$(grep -c '^#   why:  ' "$LO/$b.j10")
    m=$(sed -n 's/^jp10 learn: \([0-9]*\) of \([0-9]*\) functions* not written.*/\1 \2/p' "$LO/$b.err")
    own_files=$((own_files + 1))
    if [ $st -gt 1 ]; then
        own_bad="$own_bad $f (status $st$( [ $st = 124 ] && echo ', 60 s'))"
    elif grep -q 'This is a bug in jp10 learn' "$LO/$b.err" || [ "$y" != "$r" ] \
         || { [ $st = 1 ] && [ "$m" != "$r $((w + r))" ]; } || { [ $st = 0 ] && [ $r != 0 ]; }; then
        own_bad="$own_bad $f (status $st, $w written, $r refused, $y reasons)"
    fi
    if [ "$own_bad" != "$own_was" ]; then
        { echo "stderr for $f:"; head -8 "$LO/$b.err" | cut -c1-200; } >> "$LO/bad.txt"
    fi
    own_written=$((own_written + w))
    own_refused=$((own_refused + r))
done
cat "$LO"/*.j10 | grep '^#   why:  ' | learn_reasons > "$LO/reasons.own"
enough learn-own $((own_files + own_skips)) "JP10's own files given to jp10 learn"
own_stack=$(awk '/variables on the stack/ { print $1 }' "$LO/reasons.own")
own_bycheck=$(awk '/jp10 check refused what learn wrote/ { print $1 }' "$LO/reasons.own")
if [ -z "$own_bad" ] && [ -z "$own_bycheck" ]; then
    ok "learn: JP10's own source, $own_files files: $own_written functions written and checked, $own_refused refused with a reason (${own_stack:-0} for variables on the stack); no crash or hang"
else
    bad "learn on JP10's own source" "${own_bad:-jp10 check refused $own_bycheck functions learn wrote}" \
        "$(cat "$LO/bad.txt")"
fi
# the table: each reason, its count on JP10's source and in the 500
{ printf '%6s %6s  %s\n' source random reason
  awk 'FNR == 1 { f++ } { n = $1; $1 = ""; sub(/^ /, ""); c[f, $0] = n; all[$0] = 1 }
       END { for (r in all) printf "%6d %6d  %s\n", c[1, r], c[2, r], r }' \
      "$LO/reasons.own" "$LR/reasons" | sort -k1,1nr -k2,2nr; } > "$LO/reasons"
own_bad=                    # only what this check finds
for f in "$LO"/*.j10; do
    [ -s "$f" ] || continue     # learn wrote nothing: reported above
    (cd "$LO" && $JP10_ABS check "$(basename "$f")") > "$LO/check.out" 2>&1 && [ ! -s "$LO/check.out" ] \
        || { own_bad="$own_bad $f"; break; }
done
if [ -z "$own_bad" ]; then
    ok "learn: what it writes for JP10's own source checks with no error or warning"
else
    bad "learn: what it writes for JP10's own source checks" "$own_bad" "$(head -3 "$LO/check.out")"
fi
}       # section 24

# ------------------------------------------------------------------
# 25. Stage 10: SDL, and lightwall, a game with it
# ------------------------------------------------------------------
section_25() {

# The game with no window: games/lightwall/walltext.  A test program is not
# in the game's folder, where its libraries are found, so both are copied
# into one folder and built there, once for each kind of build.
LW="$OUT/lightwall"
rm -rf "$LW"
mkdir -p "$LW"
lightwall_build() {     # JP10 KIND: $LW/KIND with the game built that way
    mkdir -p "$LW/$2"
    [ -f "$LW/$2/walltext.j10" ] || cp games/lightwall/*.j10 tests/lightwall/wallpos.j10 "$LW/$2/"
    for p in walltext wallpos; do
        case $2 in
            junk)  JP10_TEST_BUILD=1 $1 build "$LW/$2/$p.j10" > "$LW/$2/build.out" 2>&1 || return 1 ;;
            check) $1 build --check "$LW/$2/$p.j10" > "$LW/$2/build.out" 2>&1 || return 1 ;;
            *)     $1 build "$LW/$2/$p.j10" > "$LW/$2/build.out" 2>&1 || return 1 ;;
        esac
    done
}
# Games of one round with every mix of riders, every speed, and random key
# presses for the players: the referee (tests/tools/wallcheck.c, with rules
# of its own) must agree with every step.  One line for each game: its sum.
lightwall_seeds() {     # FOLDER FIRST LAST STEP
    s=$2
    while [ "$s" -le "$3" ]; do
        writes wallcheck --keys "$s" 2 > "$1/$2.keys"
        # (5 seconds of the processor are many games: one that goes on for ever has them
        # however busy the computer is, and one that is only slow has not)
        ( ulimit -t 5
          exec timeout 60 "$1/walltext" --moves --points 1 --seed "$s" --players $((s % 3)) \
              --drones $((4 - s % 3 - s % 2)) --speed $((s % 5 + 1)) --keys "$1/$2.keys" \
              > "$1/$2.moves" 2>&1 ) 2> /dev/null
        status=$?
        if [ $status != 0 ] || ! tests/tools/wallcheck "$1/$2.keys" < "$1/$2.moves" > "$1/$2.said" || [ ! -s "$1/$2.said" ]; then
            echo "seed $s: status $status, $(head -2 "$1/$2.said" 2> /dev/null | tr '\n' ' ')" > "$1/$2.wrong"
            return
        fi
        echo "$s $(cksum < "$1/$2.moves")"
        s=$((s + $4))
    done
}

if [ $QUICK = 1 ]; then LW_SEEDS=100 LW_CHECKED=12; else LW_SEEDS=1000 LW_CHECKED=200; fi
for kind in normal junk check; do
    if ! lightwall_build "$JP10" $kind; then
        bad "lightwall's text game builds ($kind build)" "$(head -4 "$LW/$kind/build.out")"
        continue
    fi
    if "$LW/$kind/wallpos" > "$LW/$kind/pos.out" 2>&1 && [ "$(grep -c '^right' "$LW/$kind/pos.out")" = 22 ]; then
        ok "lightwall: 21 positions made by hand, the riders in all 24 orders, and a drone's one way out ($kind build)"
    else
        bad "lightwall: the positions made by hand ($kind build)" "$(grep -v '^right' "$LW/$kind/pos.out" | head -5)"
    fi
    n=$LW_SEEDS
    [ $kind = check ] && n=$LW_CHECKED      # every call checked: 15 times slower
    j=1
    while [ $j -le "$JOBS" ]; do
        lightwall_seeds "$LW/$kind" $j "$n" "$JOBS" > "$LW/$kind/$j.sums" &
        j=$((j + 1))
    done
    wait
    cat "$LW/$kind"/*.sums | sort -n > "$LW/$kind/sums"
    head -"$n" "$LW/normal/sums" > "$LW/$kind/want"
    if cat "$LW/$kind"/*.wrong > "$LW/$kind/wrong" 2> /dev/null; then
        bad "lightwall: the referee agrees with every game ($kind build)" "$(head -5 "$LW/$kind/wrong")"
    elif [ "$(wc -l < "$LW/$kind/sums")" = "$n" ] && cmp -s "$LW/$kind/sums" "$LW/$kind/want"; then
        ok "lightwall: $n games, seeds 1 to $n, and the referee agrees with every step and random number; the same games in every build ($kind build)"
    else
        bad "lightwall: the same $n games in every build ($kind build)" "$(diff "$LW/normal/sums" "$LW/$kind/sums" | head -4)"
    fi
done

if [ -x "$LW/normal/walltext" ]; then
    lw="$LW/normal/walltext"
    # a whole game, twice, and another seed
    $lw --seed 7 --drones 4 --moves > "$LW/a.out" 2>&1
    $lw --seed 7 --drones 4 --moves > "$LW/b.out" 2>&1
    $lw --seed 8 --drones 4 --moves > "$LW/c.out" 2>&1
    if grep -q 'wins the game' "$LW/a.out" && cmp -s "$LW/a.out" "$LW/b.out" && ! cmp -s "$LW/a.out" "$LW/c.out" \
        && tests/tools/wallcheck < "$LW/a.out" > "$LW/said" && [ -s "$LW/said" ]; then
        ok "lightwall: four drones play to 5 points, the same game for the same seed, another for another ($(cat "$LW/said"))"
    else
        bad "lightwall: the same game for the same seed" "$(cat "$LW/said")" "$(diff "$LW/a.out" "$LW/b.out" | head -4)"
    fi
    # every step of the drones' is used
    used=$(awk '/^  /{ print $3 }' "$LW/a.out" | sort -u | tr '\n' ' ')
    if [ "$used" = "avoid cruise cut fill " ]; then
        ok "lightwall: the drones use each of their steps in one game: $used"
    else
        bad "lightwall: the drones use each of their steps" "used: $used"
    fi

    # Two turns pressed in one frame both happen, one at each step; the way
    # it goes, straight back, and a fourth one waiting do nothing.
    printf '# quick turns\n\n3 right\n3 left\n3 up\n3 left\n3 down\n3 right\n30 end\n' > "$LW/quick.keys"
    got=$($lw --players 1 --drones 1 --moves --keys "$LW/quick.keys" | awk '/^  1/{ printf "%s ", $2 }')
    if [ "$got" = "up left down down down " ]; then
        ok "lightwall: turns pressed in one frame wait for their steps, three at most: $got"
    else
        bad "lightwall: turns pressed in one frame wait for their steps" "went: $got"
    fi

    # A list that ends in a pause ends the text game: nobody is there.
    printf '20 pause\n' > "$LW/paused.keys"
    got=$(timeout 10 $lw --players 1 --drones 1 --keys "$LW/paused.keys")
    if [ "$got" = "stopped at frame 19" ]; then
        ok "lightwall: a key list that ends in a pause stops the text game"
    else
        bad "lightwall: a key list that ends in a pause stops the text game" "$got"
    fi

    # What a player presses never changes the numbers a drone draws.
    printf '40 up\n41 right\n90 down\n' > "$LW/one.keys"
    printf '20 down\n60 right\n61 up\n100 pause\n130 pause\n' > "$LW/two.keys"
    for k in one two; do
        $lw --players 1 --drones 2 --points 1 --seed 3 --moves --keys "$LW/$k.keys" \
            | awk '/^start/{ r = $2 } /^step/{ s = $2 } /^  [23]/{ print r, s, $1, $4 }' | sort > "$LW/$k.drawn"
    done
    awk 'NR == FNR { have[$1 " " $2 " " $3] = $4; next }
         ($1 " " $2 " " $3) in have { n++; if (have[$1 " " $2 " " $3] != $4) bad++ }
         END { print n + 0, bad + 0 }' "$LW/one.drawn" "$LW/two.drawn" > "$LW/drawn"
    read -r n differ < "$LW/drawn"
    if [ "$n" -gt 40 ] && [ "$differ" = 0 ]; then
        ok "lightwall: other presses, the same random numbers for the drones ($n compared)"
    else
        bad "lightwall: other presses, the same random numbers for the drones" "$n compared, $differ differ"
    fi

    # Options and lists that are wrong: status 2, one line that says why.
    printf '10 up\n9 left\n' > "$LW/back.keys"
    printf '10 up\n12 sideways\n' > "$LW/word.keys"
    printf 'up\n' > "$LW/none.keys"
    wrong=""
    while IFS='|' read -r args want; do
        got=$($lw $args 2>&1 > /dev/null)
        status=$?
        case $got in *"$want"*) ;; *) status="$status: $got" ;; esac
        [ "$status" = 2 ] && [ "$(printf '%s\n' "$got" | wc -l)" = 1 ] || wrong="$wrong[$args] gives $status; "
    done <<LIST
--drones 5|--drones 5: not a number from 0 to 4
--speed 0|--speed 0: not a number from 1 to 5
--points x|--points x: not a number
--seed 99999999999999999999|--seed 99999999999999999999: not a number
--seed|--seed needs a number
--keys|--keys needs a file
--fast|no option --fast
--drones 1|there must be 2 to 4 riders
--two --drones 3|there must be 2 to 4 riders
--keys $LW/missing|No such file
--keys $LW/back.keys|line 2 is not
--keys $LW/word.keys|line 2 is not
--keys $LW/none.keys|line 1 is not
LIST
    if [ -z "$wrong" ]; then
        ok "lightwall: 13 wrong options and key lists each get one line that says why, and status 2"
    else
        bad "lightwall: wrong options and key lists" "$wrong"
    fi
fi

# Broken copies of the game: each tests/lightwall/broken/NAME.mut is one
# mistake, which the positions or the referee must notice in a few games.
lightwall_broken() {    # MUT
    short=$(basename "$1" .mut)
    d="$LW/broken-$short"
    mkdir -p "$d"
    broken_copy "$d"
    cp games/lightwall/*.j10 tests/lightwall/wallpos.j10 "$d/"
    read -r what < "$1"
    if ! tests/tools/mutate "$1" "$d" 2> "$d/err" \
        || ! jbuild normal "$d/walltext.j10" 2> "$d/err" || ! jbuild normal "$d/wallpos.j10" 2> "$d/err"; then
        bad "lightwall's broken copy $short builds" "$(head -4 "$d/err")"
        return
    fi
    if ! timeout 10 "$d/wallpos" > "$d/pos.out" 2>&1; then
        untested "broken copy of lightwall: ${what#\# }" "$d" || ok "broken copy of lightwall caught: ${what#\# } (positions: $(grep -m1 WRONG "$d/pos.out" | cut -c9-))"
        return
    fi
    lightwall_seeds "$d" 1 24 1 > "$d/sums"
    if untested "broken copy of lightwall: ${what#\# }" "$d"; then :
    elif [ -s "$d/1.wrong" ]; then
        ok "broken copy of lightwall caught: ${what#\# } (referee: $(cut -c1-90 "$d/1.wrong"))"
    else
        bad "broken copy of lightwall not caught: ${what#\# }"
    fi
}
for mut in tests/lightwall/broken/*.mut; do
    lightwall_broken "$mut" > "$LW/$(basename "$mut" .mut).line" 2>&1 &
done
wait
for mut in tests/lightwall/broken/*.mut; do
    line="$LW/$(basename "$mut" .mut).line"
    cat "$line"
    pass=$((pass + $(grep -c '^pass  ' "$line")))
    fail=$((fail + $(grep -c '^FAIL  ' "$line")))
done

# --- SDL itself (part 3) -----------------------------------------------
# lib/sdl2.j10 is what jp10 header writes, and nothing else; then
# tests/sdl/sdlshow.j10, a small program with a window, keys and a tone.
# Never on the screen in use, and never a sound: SDL's dummy, offscreen and
# disk drivers, and an X display of its own (tests/sdl/x11.sh).
SD="$OUT/sdl"
mkdir -p "$SD/lib"
NEED_SDL="$NEED_PKG, and SDL2's development package (Debian and Ubuntu: apt install libsdl2-dev; Fedora: dnf install SDL2-devel)"
sdl_kinds="normal junk check"
sdl_x11_missing=""
for tool in Xvfb xdotool xwd; do
    have $tool || sdl_x11_missing="$sdl_x11_missing $tool"
done
NEED_SDL_X11="${sdl_x11_missing# } (Debian and Ubuntu: apt install xvfb xdotool x11-apps)"

sdl_build() {   # DIR KIND: DIR/sdlshow, with the counters beside it
    jbuild $2 "$1/sdlshow.j10" > "$1/build.out" 2>&1 && cp "$SD/sdlcount.so" "$SD/sdlwindow" "$1/"
}
# sdl_run DIR VIDEO AUDIO COMMAND...: with those drivers and no display;
# leaves out, err, count and sound.raw in DIR, and gives COMMAND's status
sdl_run() {
    d=$1 v=$2 a=$3
    shift 3
    rm -f "${d:?}/count" "${d:?}/sound.raw"
    timeout 30 env -u DISPLAY -u WAYLAND_DISPLAY SDL_VIDEODRIVER="$v" SDL_AUDIODRIVER="$a" \
        SDL_DISKAUDIOFILE="$d/sound.raw" SDLCOUNT="$d/count" LD_PRELOAD="$ROOT/$d/sdlcount.so" \
        "$@" > "$d/out" 2> "$d/err"
}

if [ $HAVE_PKG = no ] || ! pkg-config --exists sdl2 2> /dev/null; then
    skip "SDL: lib/sdl2.j10 against the header, and sdlshow (section 25)" "$NEED_SDL" 40
elif ! gcc $FORTIFY -std=c99 -Wall -Wextra -O1 -shared -fPIC -o "$SD/sdlcount.so" tests/tools/sdlcount.c \
         $(pkg-config --cflags --libs sdl2) -ldl > "$SD/gcc.err" 2>&1 \
     || ! gcc $FORTIFY -std=c99 -Wall -Wextra -O1 -DPROGRAM -o "$SD/sdlwindow" tests/tools/sdlcount.c \
         $(pkg-config --cflags --libs sdl2) >> "$SD/gcc.err" 2>&1; then
    bad "tests/tools/sdlcount.c builds" "$(head -5 "$SD/gcc.err")"
else
    sdl_made=$(sed -n 's/^# Made from: sdl2 //p' lib/sdl2.j10)
    sdl_here=$(pkg-config --modversion sdl2)
    if [ "$sdl_made" != "$sdl_here" ]; then
        skip "lib/sdl2.j10 against the header it was made from (section 25)" \
            "SDL $sdl_made, and SDL $sdl_here is installed; jp10 header --again lib/sdl2.j10 makes the file for that" 2
    else
        if tests/tools/hdrcheck lib/sdl2.j10 SDL2/SDL.h "$SD/lib" "$(pkg-config --cflags sdl2)" \
               > "$SD/hdrcheck.txt" 2>&1 && [ -s "$SD/hdrcheck.txt" ]; then
            ok "lib/sdl2.j10 agrees with SDL's header: $(tail -1 "$SD/hdrcheck.txt")"
        else
            bad "lib/sdl2.j10 agrees with SDL's header" "$(head -12 "$SD/hdrcheck.txt")"
        fi
        cp lib/sdl2.j10 "$SD/lib/sdl2.j10"
        if (cd "$SD/lib" && "$JP10_ABS" header --again sdl2.j10) > "$SD/again.txt" 2>&1 \
           && cmp -s "$SD/lib/sdl2.j10" lib/sdl2.j10; then
            ok "lib/sdl2.j10 is what jp10 header writes, every byte: --again gives the same file"
        else
            bad "lib/sdl2.j10 is what jp10 header writes" "$(head -3 "$SD/again.txt")" \
                "$(diff lib/sdl2.j10 "$SD/lib/sdl2.j10" | head -6)" "Never change it by hand: that goes in a second library."
        fi
    fi

    for kind in $sdl_kinds; do
        D="$SD/$kind"
        mkdir -p "$D"
        cp tests/sdl/sdlshow.j10 "$D/"
        if ! sdl_build "$D" $kind; then
            bad "sdlshow builds ($kind build)" "$(head -4 "$D/build.out")"
            continue
        fi
        for video in dummy offscreen; do
            tones="" counts=""
            sdl_run "$D" $video disk "./$D/sdlwindow"
            cp "$D/count" "$D/c.count" 2> /dev/null
            sdl_run "$D" $video disk "./$D/sdlshow" 10
            status=$?
            printf 'window open\nsquare at 144 96, 0 keys, 0 repeats\n' > "$D/want"
            if [ $status = 0 ] && cmp -s "$D/out" "$D/want" \
               && tones=$(sh tests/sdl/tones.sh "$D/sound.raw" 1) \
               && counts=$(sh tests/sdl/counts.sh "$D/count" "$D/c.count") && [ -n "$tones" ] && [ -n "$counts" ]; then
                ok "sdlshow with SDL's $video driver: $tones; $counts ($kind build)"
            else
                bad "sdlshow with SDL's $video driver ($kind build)" "status $status" "$(cat "$D/out")" \
                    "$(tail -3 "$D/err")" "$tones" "$counts"
            fi
        done
        # of SDL's 212 texts it uses one
        if [ "$(nm "$D/sdlshow" | sed -n 's/.* r SDL_/SDL_/p')" = SDL_HINT_FRAMEBUFFER_ACCELERATION ]; then
            ok "sdlshow has one of SDL's texts in it, the one it uses, $(wc -c < "$D/sdlshow") bytes in all ($kind build)"
        else
            bad "sdlshow has only the SDL text it uses in it ($kind build)" "$(nm "$D/sdlshow" | grep -c ' r SDL_') texts"
        fi
        # no sound device: one line that says so, and it goes on
        sdl_run "$D" dummy no_such_driver "./$D/sdlshow" 3
        status=$?
        if [ $status = 0 ] && cmp -s "$D/out" "$D/want" && [ "$(wc -l < "$D/err")" = 1 ] \
           && grep -q '^sdlshow: no sound: ' "$D/err" && grep -qx 'audio 0 0' "$D/count"; then
            ok "sdlshow with no sound device says so in one line, and goes on ($kind build)"
        else
            bad "sdlshow with no sound device ($kind build)" "status $status" "$(cat "$D/out" "$D/err")"
        fi
        # no display: one line, status 1, and nothing left open
        sdl_run "$D" no_such_driver dummy "./$D/sdlshow" 3
        status=$?
        if [ $status = 1 ] && [ ! -s "$D/out" ] && [ "$(wc -l < "$D/err")" = 1 ] \
           && grep -q '^sdlshow: ' "$D/err" && grep -qx 'window 0 0' "$D/count" && grep -qx 'quit 1' "$D/count"; then
            ok "sdlshow with no display says why in one line, and ends with status 1 ($kind build)"
        else
            bad "sdlshow with no display ($kind build)" "status $status" "$(cat "$D/out" "$D/err")"
        fi
    done

    if [ -n "$sdl_x11_missing" ]; then
        skip "sdlshow in a real window, on an X display of its own (section 25)" "$NEED_SDL_X11" 23
    else
        for kind in $sdl_kinds; do
            D="$SD/$kind"
            [ -x "$D/sdlshow" ] || continue
            sh tests/sdl/x11.sh "$D" $kind > "$D/x11.out" 2>&1
            nlines=0
            while IFS= read -r line; do
                case $line in
                    "pass "*) ok "${line#pass }"; nlines=$((nlines + 1)) ;;
                    "FAIL "*) bad "${line#FAIL }"; nlines=$((nlines + 1)) ;;
                    *) echo "$line" ;;
                esac
            done < "$D/x11.out"
            [ $nlines -gt 0 ] || bad "sdlshow in a real window ran its tests ($kind build)" "$(tail -3 "$D/x11.out")"
        done
        # Broken copies: each tests/sdl/broken/NAME.mut is one mistake, which
        # the tests in the window must notice.
        for mut in tests/sdl/broken/*.mut; do
            short=$(basename "$mut" .mut)
            D="$SD/broken-$short"
            mkdir -p "$D"
            cp tests/sdl/sdlshow.j10 "$D/"
            read -r what < "$mut"
            if ! tests/tools/mutate "$mut" "$D" 2> "$D/build.out" || ! sdl_build "$D" normal; then
                bad "sdlshow's broken copy $short builds" "$(head -4 "$D/build.out")"
                continue
            fi
            (broken_copy "$D"; sh tests/sdl/x11.sh "$D" normal > "$D/x11.out" 2>&1)
            if untested "broken copy of sdlshow: ${what#\# }" "$D" "$D/x11.out"; then :
            elif grep -q '^FAIL ' "$D/x11.out"; then
                ok "broken copy of sdlshow caught: ${what#\# } ($(grep -m1 '^FAIL ' "$D/x11.out" | cut -c6-))"
            else
                bad "broken copy of sdlshow not caught: ${what#\# }"
            fi
        done
    fi
fi

# --- lightwall in its window (part 4) ----------------------------------
# SDL's dummy drivers and a clock that goes on by itself (sdltimes.c) for
# whole games in a moment; then a real window, real time and real keys
# (tests/lightwall/x11.sh), every kind of build and every broken copy in an
# X display of its own, a few at once.
WIN="$OUT/lightwin"
rm -rf "$WIN"
mkdir -p "$WIN"
wall_build() {  # DIR KIND: DIR/lightwall and DIR/walltext, with what is loaded in front
    for p in lightwall walltext; do
        jbuild $2 "$1/$p.j10" > "$1/build.out" 2>&1 || return 1
    done
    cp "$SD/sdlcount.so" "$SD/sdlwindow" "$WIN/sdltimes.so" "$1/"
}
# wall_run DIR VIDEO AUDIO OPTIONS...: a game with the fast clock
wall_run() {
    d=$1 v=$2 a=$3
    shift 3
    rm -f "${d:?}/count"
    timeout 60 env -u DISPLAY -u WAYLAND_DISPLAY SDL_VIDEODRIVER="$v" SDL_AUDIODRIVER="$a" SDLFAST=1 \
        SDLCOUNT="$d/count" LD_PRELOAD="$ROOT/$d/sdlcount.so $ROOT/$d/sdltimes.so" "$@" > "$d/out" 2> "$d/err"
}
wall_kind() {   # KIND: without a screen
    kind=$1
    D="$WIN/$kind"
    wall_run "$D" dummy dummy "./$D/sdlwindow"
    cp "$D/count" "$D/c.count" 2> /dev/null
    : > "$D/no.keys"
    # 1 round of four drones, and 20 rounds or more (one drone, as the
    # --check build is slow at what drones do): the same lines as the text game, everything
    # closed, no more of SDL's memory kept, and JP10's heap empty (status 3 if not)
    for points in 1 20; do
        set -- --players 0 --drones 4 --speed 5 --points $points --seed 3
        [ $points = 1 ] || set -- --players 1 --drones 1 --speed 5 --points $points --seed 3
        "./$D/walltext" "$@" --moves --grid > "$D/want"
        rounds=$(sed -n 's/.* wins the game in \([0-9]*\) rounds.*/\1/p' "$D/want")
        wall_run "$D" dummy dummy "./$D/lightwall" "$@" --moves --grid --keys "$D/no.keys"
        status=$?
        if [ $status = 0 ] && cmp -s "$D/out" "$D/want" && [ ! -s "$D/err" ] \
           && { [ $points = 1 ] || [ "$rounds" -ge 20 ]; } \
           && counts=$(sh tests/sdl/counts.sh "$D/count" "$D/c.count") && [ -n "$counts" ]; then
            ok "lightwall's window after a game of $rounds round(s), line for line the text game's: $counts ($kind build)"
        else
            bad "lightwall's window: a game to $points ($kind build)" "status $status, $rounds rounds" \
                "$(diff "$D/want" "$D/out" | head -4)" "$(head -3 "$D/err")" "$counts"
        fi
    done
    echo '30 end' > "$D/end.keys"
    wall_run "$D" dummy no_such_driver "./$D/lightwall" --keys "$D/end.keys"
    status=$?
    if [ $status = 0 ] && [ "$(cat "$D/out")" = "stopped at frame 29" ] && [ "$(wc -l < "$D/err")" = 1 ] \
       && grep -q '^lightwall: no sound: ' "$D/err" && grep -qx 'audio 0 0' "$D/count"; then
        ok "lightwall with no sound device says so in one line, and goes on ($kind build)"
    else
        bad "lightwall with no sound device ($kind build)" "status $status" "$(cat "$D/out" "$D/err")"
    fi
    wall_run "$D" no_such_driver dummy "./$D/lightwall" --keys "$D/end.keys" --record "$D/kept"
    status=$?
    if [ $status = 1 ] && [ ! -s "$D/out" ] && [ "$(wc -l < "$D/err")" = 1 ] \
       && grep -q '^lightwall: ' "$D/err" && grep -qx 'window 0 0' "$D/count" && grep -qx 'quit 1' "$D/count"; then
        ok "lightwall with no display says why in one line, and ends with status 1 ($kind build)"
    else
        bad "lightwall with no display ($kind build)" "status $status" "$(cat "$D/out" "$D/err")"
    fi
    # its window closed (SDL makes the same event of a signal): as Escape
    echo '5 pause' > "$D/pause.keys"
    SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy timeout -s TERM 1 "./$D/lightwall" --keys "$D/pause.keys" \
        --record "$D/kept" --seed 9 > "$D/out" 2> "$D/err"
    if grep -q '^stopped at frame ' "$D/out" && [ ! -s "$D/err" ] \
       && [ "$(sed 's/^[0-9]* //' "$D/kept" | tr '\n' ' ')" = "# --players 1 --drones 2 --speed 3 --points 5 --seed 9 pause end " ]; then
        ok "lightwall told to close ends as with Escape, and the list of keys has it ($kind build)"
    else
        bad "lightwall told to close ends as with Escape ($kind build)" "$(cat "$D/out" "$D/err" "$D/kept")"
    fi
    # a list that cannot be made, and one on a full disk
    said=""
    for list in "$D/none/list" /dev/full; do
        wall_run "$D" dummy dummy "./$D/lightwall" --keys "$D/end.keys" --record $list
        said="$said$? $(cat "$D/err");"
    done
    if [ "$said" = "2 lightwall: $D/none/list: No such file or directory;2 lightwall: /dev/full: No space left on device;" ]; then
        ok "lightwall --record with a list that cannot be written gives one line that says why, and status 2 ($kind build)"
    else
        bad "lightwall --record with a list that cannot be written ($kind build)" "$said"
    fi
}
# wall_same DIR FIRST LAST STEP: random games, one round to three, with a
# list of random keys that goes through SDL's own queue; the text game must
# print the same bytes for that list, and for the one --record kept.  A line
# for each game: its seed, frames and presses kept; DIR/FIRST.differs if one
# is not the same.
wall_same() {
    dir=$1 s=$2 last=$3 step=$4
    k="$dir/$s"
    while [ "$s" -le "$last" ]; do
        writes wallcheck --keys "$s" 2 > "$k.keys"
        if [ $((s % 4)) = 0 ]; then     # and in some of them Escape, soon
            awk -v at=$((s * 37 % 600 + 20)) '$1 >= at { exit } { print } END { print at, "end" }' "$k.keys" > "$k.short"
            mv "$k.short" "$k.keys"
        fi
        players=$((s % 7 % 3))
        set -- --moves --grid --seed "$s" --points $((s % 6 / 5 + 1)) --players $players \
            --drones $((4 - players - s % 2)) --speed $((s % 5 + 1))
        timeout 60 env -u DISPLAY -u WAYLAND_DISPLAY SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy SDLFAST=1 \
            LD_PRELOAD="$ROOT/$dir/sdltimes.so" "$dir/lightwall" "$@" --keys "$k.keys" --record "$k.kept" \
            > "$k.window" 2>&1
        status=$?
        "$dir/walltext" "$@" --keys "$k.keys" > "$k.text" 2>&1
        "$dir/walltext" "$@" --keys "$k.kept" > "$k.again" 2>&1
        why=
        if [ $status != 0 ]; then
            why="status $status, $(tail -1 "$k.window")"
        elif ! cmp -s "$k.window" "$k.text"; then
            why="the window and the text differ: $(diff "$k.window" "$k.text" | sed -n 2p)"
        elif ! cmp -s "$k.window" "$k.again"; then
            why="the list it kept is another game: $(diff "$k.window" "$k.again" | sed -n 2p)"
        fi
        if [ -n "$why" ]; then
            echo "seed $s: $why" > "$k.differs"
            return
        fi
        echo "$s $(sed -n '$s/[^0-9]*\([0-9]*\)[^0-9]*$/ \1/p' "$k.text" | sed 's/.* //') $(grep -vc '^#' "$k.kept") $(cksum < "$k.text")"
        s=$((s + step))
    done
}
wall_same_broken() {    # MUT: one more mistake, for the random games and real keys
    short=$(basename "$1" .mut)
    D="$WIN/same-$short"
    mkdir -p "$D"
    broken_copy "$D"
    cp games/lightwall/*.j10 "$D/"
    read -r what < "$1"
    if ! tests/tools/mutate "$1" "$D" 2> "$D/build.out" || ! wall_build "$D" normal; then
        bad "lightwall's broken copy $short builds" "$(head -4 "$D/build.out")"
        return
    fi
    wall_same "$D" 1 12 1 > "$D/games"
    if untested "broken copy of lightwall: ${what#\# }" "$D"; then :
    elif [ -s "$D/1.differs" ]; then
        ok "broken copy of lightwall caught: ${what#\# } (random games: $(cut -c1-110 "$D/1.differs"))"
    elif [ -z "$sdl_x11_missing" ] && sh tests/lightwall/play.sh "$D" normal 7 12 > "$D/play.out" 2>&1 \
         && untested "broken copy of lightwall: ${what#\# }" "$D" "$D/play.out"; then :
    elif [ -z "$sdl_x11_missing" ] && grep -q '^FAIL ' "$D/play.out"; then
        ok "broken copy of lightwall caught: ${what#\# } ($(grep -m1 '^FAIL ' "$D/play.out" | cut -c6-))"
    elif [ -n "$sdl_x11_missing" ]; then
        skip "broken copy of lightwall: ${what#\# } (only real keys may show it)" "$NEED_SDL_X11"
    else
        bad "broken copy of lightwall not caught: ${what#\# }"
    fi
}
wall_broken() { # MUT
    short=$(basename "$1" .mut)
    D="$WIN/broken-$short"
    mkdir -p "$D"
    broken_copy "$D"
    cp games/lightwall/*.j10 "$D/"
    read -r what < "$1"
    if ! tests/tools/mutate "$1" "$D" 2> "$D/build.out" || ! wall_build "$D" normal; then
        bad "lightwall's broken copy $short builds" "$(head -4 "$D/build.out")"
        return
    fi
    sh tests/lightwall/x11.sh "$D" normal > "$D/x11.out" 2>&1
    if untested "broken copy of lightwall: ${what#\# }" "$D" "$D/x11.out"; then :
    elif grep -q '^FAIL ' "$D/x11.out"; then
        ok "broken copy of lightwall caught: ${what#\# } ($(grep -m1 '^FAIL ' "$D/x11.out" | cut -c6-))"
    else
        bad "broken copy of lightwall not caught: ${what#\# }"
    fi
}
if [ ! -x "$SD/sdlwindow" ] || [ ! -f "$SD/sdlcount.so" ]; then
    skip "lightwall in its window (section 25)" "$NEED_SDL" $(count_of lightwall-window)
elif ! gcc $FORTIFY -std=c99 -Wall -Wextra -O1 -shared -fPIC -o "$WIN/sdltimes.so" tests/tools/sdltimes.c \
         $(pkg-config --cflags --libs sdl2) -ldl > "$WIN/gcc.err" 2>&1; then
    bad "tests/tools/sdltimes.c builds" "$(head -5 "$WIN/gcc.err")"
else
    wall_kinds=""
    for kind in $sdl_kinds; do
        mkdir -p "$WIN/$kind"
        cp games/lightwall/*.j10 "$WIN/$kind/"
        if wall_build "$WIN/$kind" $kind; then
            wall_kinds="$wall_kinds $kind"
            wall_kind $kind > "$WIN/$kind.line" 2>&1 &
        else
            bad "lightwall builds ($kind build)" "$(head -4 "$WIN/$kind/build.out")"
        fi
    done
    wait
    # The window game is the same game (part 5): many random games, the
    # same in every build
    for kind in $wall_kinds; do
        games=$(q 48 240)
        [ $kind != check ] || games=$(q 12 36)      # 15 times slower
        j=1
        while [ $j -le "$JOBS" ]; do
            wall_same "$WIN/$kind" $j "$games" "$JOBS" > "$WIN/$kind/$j.games" 2>&1 &
            j=$((j + 1))
        done
        wait
        sort -n "$WIN/$kind"/*.games > "$WIN/$kind.games"
        head -"$games" "$WIN/normal.games" > "$WIN/want.games"
        if cat "$WIN/$kind"/*.differs > "$WIN/differs" 2> /dev/null; then
            bad "lightwall's window game is the text game ($kind build)" "$(head -5 "$WIN/differs")"
        elif [ "$(wc -l < "$WIN/$kind.games")" = "$games" ] && cmp -s "$WIN/$kind.games" "$WIN/want.games"; then
            ok "lightwall's window game is the text game: $games random games, $(awk '{ f += $2; k += $3 } END { print f " frames and " k " presses" }' "$WIN/$kind.games") through SDL's queue, line for line, and again from the list it kept ($kind build)"
        else
            bad "lightwall's window game is the text game ($kind build)" "$(diff "$WIN/want.games" "$WIN/$kind.games" | head -4)"
        fi
    done
    for mut in tests/lightwall/same/*.mut; do
        wall_same_broken "$mut" > "$WIN/same-$(basename "$mut" .mut).line" 2>&1 &
    done
    wait
    if [ -n "$sdl_x11_missing" ]; then
        skip "lightwall in a real window, on an X display of its own (section 25)" "$NEED_SDL_X11" $(count_of lightwall-x11)
    else
        for kind in $wall_kinds; do
            { sh tests/lightwall/x11.sh "$WIN/$kind" $kind 2>&1 | sed 's/^pass /pass  /; s/^FAIL /FAIL  /'; } \
                > "$WIN/$kind.x11.line" &
        done
        wait
        # longer games with real keys, each build with keys of its own
        n=40
        for kind in $wall_kinds; do
            n=$((n + 1))
            { sh tests/lightwall/play.sh "$WIN/$kind" $kind $n $(q 60 200) 2>&1 | sed 's/^pass /pass  /; s/^FAIL /FAIL  /'; } \
                > "$WIN/$kind.play.line" &
        done
        wait
        n=0
        for mut in tests/lightwall/window/*.mut; do
            wall_broken "$mut" > "$WIN/broken-$(basename "$mut" .mut).line" 2>&1 &
            n=$((n + 1))
            [ $((n % JOBS)) != 0 ] || wait
        done
        wait
        for kind in $wall_kinds; do
            [ "$(grep -c '^pass  \|^FAIL  ' "$WIN/$kind.x11.line")" -ge 7 ] || grep -q '^FAIL  ' "$WIN/$kind.x11.line" \
                || bad "lightwall in a real window ran its tests ($kind build)" "$(tail -3 "$WIN/$kind.x11.line")"
        done
    fi
    for line in "$WIN"/*.line; do
        cat "$line"
        pass=$((pass + $(grep -c '^pass  ' "$line")))
        fail=$((fail + $(grep -c '^FAIL  ' "$line")))
    done
fi

# lib/sdl2.j10 is not in the public list: its lines are SDL's, and change
# with its version (hdrcheck holds them).
if grep -q '^lib/sort[.]j10' tests/public.list && ! grep -q '^lib/sdl2[.]j10' tests/public.list; then
    ok "the public list leaves out lib/sdl2.j10, which jp10 header writes"
else
    bad "the public list leaves out lib/sdl2.j10"
fi

# A copy of the project, with the times kept (cp -p), has the jp10 of
# the first folder, which reads that folder's lib/: make must build it
# again, for the copy, and only once.
MC="$OUT/makecopy"
mkdir -p "$MC/src" "$MC/lib"
cp -p Makefile jp10-seed "$MC/"
[ -f .jp10-folder ] && cp -p .jp10-folder "$MC/"
cp -p src/*.c src/*.h "$MC/src/"
cp -p lib/*.j10 "$MC/lib/"
mkdir -p "$MC/self"
cp -p self/*.j10 "$MC/self/"
[ ! -e self/check ] || cp -p self/check "$MC/self/"
ln -s self/check "$MC/jp10"
(cd "$MC" && make jp10 > make1.out 2>&1 && make jp10 > make2.out 2>&1)
MC_IS=$(cd "$MC" && pwd -P)/lib/
if grep -qaF "$MC_IS" "$MC/jp10-seed" && grep -qaF "$MC_IS" "$MC/jp10" \
   && ! grep -qaF "$(pwd -P)/lib/" "$MC/jp10-seed" \
   && ! grep -qaF "$(pwd -P)/lib/" "$MC/jp10" \
   && grep -q 'gcc' "$MC/make1.out" && grep -q 'jp10-seed build' "$MC/make1.out" \
   && ! grep -q 'gcc\|jp10-seed build' "$MC/make2.out"; then
    ok "make in a copy of the project builds jp10 and jp10-seed again for the copy's lib/, and only once"
else
    bad "make in a copy of the project" "first: $(cat "$MC/make1.out" | cut -c1-80)" \
        "second: $(cat "$MC/make2.out" | cut -c1-80)"
fi
}       # section 25

# ----------------------------------------------------------------------
# 26. Stage 11: markdown, the library of the editor mdedit
# ----------------------------------------------------------------------
section_26() {

# mdshow prints what the library finds, or writes it as HTML.  It is built
# in folders of its own, once for each kind of build.
MD="$OUT/mdedit"
rm -rf "$MD"
mkdir -p "$MD"
NEED_CMARK="cmark and pandoc (Debian and Ubuntu: apt install cmark pandoc; Fedora: dnf install cmark pandoc)"
have_cmark=1
for p in cmark pandoc; do command -v $p > /dev/null 2>&1 || have_cmark=0; done

# The documents made by hand, one for each rule: tests/mdedit/NAME.md, with
# its HTML in NAME.html.  Prints the first one that is wrong.
md_by_hand() {      # FOLDER
    for d in tests/mdedit/*.md; do
        name=$(basename "$d" .md)
        "$1/mdshow" --html "$d" > "$1/$name.html" 2>&1 || { echo "$name: --html ended with $?"; return; }
        if ! cmp -s "$1/$name.html" "tests/mdedit/$name.html"; then
            echo "$name: $(diff "tests/mdedit/$name.html" "$1/$name.html" | sed -n 2,4p | tr '\n' ' ')"
            return
        fi
        "$1/mdshow" "$d" > "$1/$name.list" 2>&1 || { echo "$name: ended with $?"; return; }
        tests/tools/mdplaces "$d" < "$1/$name.list" > "$1/$name.said" 2>&1
        grep -q ' are where they should be$' "$1/$name.said" || { echo "$name: places: $(head -1 "$1/$name.said")"; return; }
    done
}
# TOOL (mdagree, mdref or mdplaces) on COUNT random documents, a quarter
# from each of four seeds, so that they are the same ones however many run at
# once; its last words in FOLDER/TOOL.N, and in md_said.  Status 0 when every
# one of them was right.
md_random() {       # TOOL FOLDER COUNT SEED
    case $1 in mdagree) md_how= ;; *) md_how=--random ;; esac
    for j in 1 2 3 4; do
        mkdir -p "$2/$1-$j"
        (tests/tools/$1 $md_how "$ROOT/$2/mdshow" "$2/$1-$j" $(($3 / 4)) $(($4 + j)) > "$2/$1.$j" 2>&1
         echo "status $?" >> "$2/$1.$j") &
        [ $((j % JOBS)) = 0 ] && wait
    done
    wait
    md_said=$(cat "$2/$1".[1-4] | grep -v '^status 0$' | grep 'differ\|not so\|status' | head -4 | cut -c1-200)
    [ "$(cat "$2/$1".[1-4] | grep -c '^status 0$')" = 4 ] \
        && [ "$(cat "$2/$1".[1-4] | grep -c '^[1-9][0-9]* \(documents agree\|files: all\)')" = 4 ]
}
# A megabyte of what makes a careless reader slow: one that goes through the
# text again for each mark would need minutes.
md_big() {          # FILE PATTERN: \n in PATTERN is a line's end
    printf -- "$2%.0s" $(seq 1000) > "$1.part"
    [ -s "$1.part" ] || { echo "nothing in $1" >> "$HELPERS"; return; }
    while [ "$(wc -c < "$1.part")" -lt 1000000 ]; do
        cat "$1.part" "$1.part" "$1.part" "$1.part" > "$1" && mv "$1" "$1.part"
    done
    head -c 1000000 "$1.part" > "$1"
    rm "$1.part"
}
mkdir -p "$MD/big"
while read -r name pattern; do
    md_big "$MD/big/$name" "$pattern"
done <<'LIST'
stars *
words_in_stars *a\040
bold_open a**b
mixed *a_\040
brackets [
bracket_pairs []
pictures ![
links [a](b
parens [a]((
backticks `a
backtick_lines `\n
dollars $a\040
dollar_backticks $`a
dollars_in_code $`$`\040
math_line_backticks $$`\n
math_line_code $$a\n`$$`\n
double_dollars $$a
only_dollars $
math_lines $$x\n
backslashes \\\\
quotes >\040
bullets -\040
items -\040a\n\n
cells |a
rows |a|b|\n|-|-|\n
dashes a\n---\n
blank \n
spaces \040
tabs \t
one_line word\040
LIST

for kind in normal junk check; do
    D="$MD/$kind"
    mkdir -p "$D"
    cp apps/mdedit/markdown.j10 apps/mdedit/mdshow.j10 tests/mdedit/mdcalls.j10 "$D/"
    if ! jbuild $kind "$D/mdshow.j10" > "$D/build.out" 2>&1 || ! jbuild $kind "$D/mdcalls.j10" > "$D/build.out" 2>&1; then
        bad "mdshow builds ($kind build)" "$(head -4 "$D/build.out")"
        continue
    fi
    wrong=$(md_by_hand "$D")
    if [ -z "$wrong" ]; then
        ok "markdown: $(ls tests/mdedit/*.md | wc -l) documents made by hand, one for each rule, and every place in them ($kind build)"
    else
        bad "markdown: the documents made by hand ($kind build)" "$wrong"
    fi
    if md_random mdplaces "$D" $(q 1000 20000) 100; then
        ok "markdown: random bytes and spoilt documents: every block and span lies where it says, inside its parent ($kind build)"
    else
        bad "markdown: random bytes and spoilt documents ($kind build)" "$md_said"
    fi
    if md_random mdref "$D" $(q 1000 20000) 200; then
        ok "markdown: random tables and math are what the referee makes of them ($kind build)"
    else
        bad "markdown: random tables and math against the referee ($kind build)" "$md_said"
    fi
    if [ $have_cmark = 0 ]; then
        skip "markdown: random documents against cmark ($kind build)" "$NEED_CMARK"
    elif md_random mdagree "$D" $(q 1000 20000) 300; then
        ok "markdown: random documents are what cmark makes of them, or pandoc where cmark is wrong ($kind build)"
    else
        bad "markdown: random documents against cmark ($kind build)" "$md_said"
    fi
    # (10 s of the processor, not of the clock: most of it is writing, and a
    # busy computer makes that take any time; 2 minutes for one that hangs)
    wrong= seen=0
    for d in "$MD"/big/*; do
        (ulimit -t 10; exec timeout 120 "$D/mdshow" "$d") > "$D/big.list" 2>&1
        status=$?
        if [ $status != 0 ]; then
            case $status in
                124) why="not done after 2 minutes" ;;
                137|152) why="more than 10 s of the processor" ;;
                *) why="status $status" ;;
            esac
            wrong="$wrong $(basename "$d"): $why: $(tail -c 200 "$D/big.list" | tail -1);"
        elif ! tests/tools/mdplaces "$d" < "$D/big.list" > "$D/big.said" 2>&1; then
            wrong="$wrong $(head -1 "$D/big.said");"
        else
            seen=$((seen + 1))
        fi
    done
    if [ -z "$wrong" ] && [ $seen -ge 30 ]; then
        ok "markdown: a megabyte of each of $seen kinds of marks is read in a moment ($kind build)"
    else
        bad "markdown: a megabyte of marks ($kind build)" "$seen right;$wrong"
    fi
    "$D/mdcalls" > "$D/calls.out" 2>&1
    status=$?
    if [ $status = 0 ] && [ "$(cat "$D/calls.out")" = "right" ]; then
        ok "markdown: a size below 0, no text at all, lists given back twice and used again ($kind build)"
    else
        bad "markdown: md_read and md_free by themselves ($kind build)" "status $status" "$(head -3 "$D/calls.out")"
    fi
    # Not enough memory, at every step of the way: one line and status 1,
    # and everything given back.
    wrong= none=0 enough=0
    for k in $(seq 1200 1600 100000); do
        (ulimit -v $k; exec "$D/mdshow" "$MD/big/mixed") > "$D/none.out" 2> "$D/none.err"
        case "$?:$(head -1 "$D/none.err")" in
            0:) enough=$((enough + 1)) ;;
            "1:mdshow: no memory") none=$((none + 1)) ;;
            "1:mdshow: cannot read"*) ;;
            *) wrong="$wrong $k KB: $(head -c 200 "$D/none.err");" ;;
        esac
    done
    if [ -z "$wrong" ] && [ $none -ge 5 ] && [ $enough -ge 1 ]; then
        ok "markdown: with too little memory md_read says so, and gives everything back ($kind build)"
    else
        bad "markdown: with too little memory ($kind build)" "$none times none, $enough times enough;$wrong"
    fi
done

# Math in a line, one paragraph for each line of pandoc-math.txt that begins
# with = or !: pandoc must read the first kind as mdshow does, and the second
# kind otherwise, for the reason that stands there.  A line with < has what an
# older pandoc may make of the one above it.
MATHS=tests/mdedit/pandoc-math.txt
md_maths_agree() {  # VERSION OURS THEIRS: "right", or the first that is not
    awk -v HAVE="$1" '
        function older(a, b,    x, y, i, n, m) {        # is version a before b?
            n = split(a, x, "."); m = split(b, y, ".")
            for (i = 1; i <= n || i <= m; i++)
                if (x[i] + 0 != y[i] + 0) return x[i] + 0 < y[i] + 0
            return 0
        }
        FILENAME == ARGV[1] && /^[=!] / { line[++n] = $0 }
        FILENAME == ARGV[1] && /^< / {
            if (older(HAVE, $2)) { html = $0; sub(/^< [^ ]* /, "", html); once[n] = html }
        }
        FILENAME == ARGV[1] { next }
        FILENAME == ARGV[2] { ours[++a] = $0; next }
        { theirs[++b] = $0 }
        END {
            if (HAVE !~ /^[0-9]+[.][0-9.]*$/) { print "pandoc does not say its version: " HAVE; exit }
            if (n < 20 || a != n || b != n) { print n " lines, " a " of ours, " b " of pandoc"; exit }
            for (i = 1; i <= n; i++)
                if ((substr(line[i], 1, 1) == "=") != (ours[i] == theirs[i]) && !(i in once && once[i] == theirs[i])) {
                    print "line " line[i] ": mdshow " ours[i] ", pandoc " HAVE " " theirs[i]
                    exit
                }
            print "right"
        }' $MATHS "$2" "$3"
}
sed -n 's/^[=!] //p' $MATHS | sed 's/$/\n/' > "$MD/pandoc.md"
"$MD/normal/mdshow" --html "$MD/pandoc.md" | sed 's/&quot;/"/g' > "$MD/pandoc.ours"
if ! command -v pandoc > /dev/null 2>&1; then
    skip "markdown: math in a line against pandoc" "$NEED_CMARK"
else
    pandoc -f commonmark+tex_math_dollars -t html --mathjax --wrap=preserve "$MD/pandoc.md" 2> /dev/null \
        | sed 's/&quot;/"/g
               s/<span class="math inline">\\(/<span class="math">/g
               s/<span class="math display">\\\[/<span class="math">/g
               s/\\[])]<\/span>/<\/span>/g' > "$MD/pandoc.theirs"
    version=$(pandoc --version | sed -n '1s/^pandoc[^ ]* //p')
    said=$(md_maths_agree "$version" "$MD/pandoc.ours" "$MD/pandoc.theirs")
    if [ "$said" = right ]; then
        ok "markdown: math in a line is what pandoc makes of it ($(grep -c '^= ' $MATHS) lines), but for $(grep -c '^! ' $MATHS) that must differ, for the reason in the list"
    else
        bad "markdown: math in a line against pandoc" "$said"
    fi
fi
# The comparison itself, with no pandoc: an answer of an older one is taken
# from an older one only, and only where the list has it.
awk 'FNR == NR { ours[FNR] = $0; next } /^= / { print ours[++n] } /^! / { n++; print "otherwise" }' \
    "$MD/pandoc.ours" $MATHS > "$MD/pandoc.new"
awk 'FNR == NR { theirs[FNR] = $0; m = FNR; next } /^[=!] / { n++ } /^< / { sub(/^< [^ ]* /, ""); theirs[n] = $0 }
    END { for (i = 1; i <= m; i++) print theirs[i] }' "$MD/pandoc.new" $MATHS > "$MD/pandoc.old"
sed '1s/.*/something else/' "$MD/pandoc.old" > "$MD/pandoc.odd"
said=
for try in "3.1.3 old right" "3.9.0.2 old right" "2.9.2 old right" "3.1.3 new right" "3.10 new right" "3.11 new right" \
           "3.10 old line" "3.10.1 old line" "3.11 old line" "4.0 old line" "3.1.3 odd line"; do
    set -- $try
    case $(md_maths_agree $1 "$MD/pandoc.ours" "$MD/pandoc.$2") in
        $3*) ;;
        *) said="$said $1 with the $2 answers;" ;;
    esac
done
if [ -z "$said" ] && ! cmp -s "$MD/pandoc.new" "$MD/pandoc.old"; then
    ok "markdown: what only pandoc before 3.10 makes of math is let pass there, and is a failure from 3.10 on"
else
    bad "markdown: the known differences of an older pandoc" "$said"
fi

"$MD/normal/mdshow" > "$MD/usage" 2>&1; said="$? $(cat "$MD/usage")"
"$MD/normal/mdshow" "$MD/not_there" > "$MD/usage" 2>&1; said="$said; $? $(cat "$MD/usage")"
if [ "$said" = "2 usage: mdshow [--html] FILE; 1 mdshow: cannot read $MD/not_there" ]; then
    ok "mdshow with no file, and with one that is not there, gives one line"
else
    bad "mdshow with no file, and with one that is not there" "$said"
fi

# Broken copies of the library: tests/mdedit/broken/NAME.mut is one mistake.
md_broken() {       # MUT
    JOBS=1
    short=$(basename "$1" .mut)
    D="$MD/broken-$short"
    mkdir -p "$D"
    broken_copy "$D"
    cp apps/mdedit/markdown.j10 apps/mdedit/mdshow.j10 "$D/"
    read -r what < "$1"
    if ! tests/tools/mutate "$1" "$D" 2> "$D/err" || ! jbuild normal "$D/mdshow.j10" > "$D/err" 2>&1; then
        bad "markdown's broken copy $short builds" "$(head -4 "$D/err")"
        return
    fi
    by=$(md_by_hand "$D" | head -1 | cut -c1-100)
    for t in mdref mdplaces; do
        [ -n "$by" ] || md_random $t "$D" 1000 500 || by="$t: $(echo "$md_said" | cut -c1-100)"
    done
    if untested "broken copy of markdown: ${what#\# }" "$D"; then :
    elif [ -n "$by" ]; then
        ok "broken copy of markdown caught: ${what#\# } ($by)"
    else
        bad "broken copy of markdown not caught: ${what#\# }"
    fi
}
n=0
for mut in tests/mdedit/broken/*.mut; do
    md_broken "$mut" > "$MD/$(basename "$mut" .mut).line" 2>&1 &
    n=$((n + 1))
    [ $((n % JOBS)) = 0 ] && wait
done
wait
for mut in tests/mdedit/broken/*.mut; do
    line="$MD/$(basename "$mut" .mut).line"
    cat "$line"
    pass=$((pass + $(grep -c '^pass  ' "$line")))
    fail=$((fail + $(grep -c '^FAIL  ' "$line")))
done
}       # section 26

# ----------------------------------------------------------------------
# 27. Stage 11: GTK
# ----------------------------------------------------------------------
section_27() {

# lib/gtk3.j10 is what jp10 header writes, and nothing else; then
# tests/gtk/gtkshow.j10, a small program with what the editor needs.  Never
# on the screen in use: an X display of its own, and a home folder and
# settings of its own (tests/gtk/x11.sh).
GD="$OUT/gtk"
rm -rf "$GD"
mkdir -p "$GD/lib" "$GD/again"
NEED_GTK="$NEED_PKG, and GTK 3's development package (Debian and Ubuntu: apt install libgtk-3-dev; Fedora: dnf install gtk3-devel)"
gtk_x11_missing=""
for tool in Xvfb xdotool xwd xmodmap; do
    have $tool || gtk_x11_missing="$gtk_x11_missing $tool"
done
NEED_GTK_X11="${gtk_x11_missing# } (Debian and Ubuntu: apt install xvfb xdotool x11-apps x11-xserver-utils)"
gtk_build() {   # DIR KIND
    jbuild $2 "$1/gtkshow.j10" > "$1/build.out" 2>&1 && cp "$GD/gtksee.so" "$1/"
}
if [ $HAVE_PKG = no ] || ! pkg-config --exists gtk+-3.0 2> /dev/null; then
    skip "GTK: lib/gtk3.j10 against the headers, and gtkshow (section 27)" "$NEED_GTK" $(count_of gtk)
elif ! gcc $FORTIFY -std=c99 -Wall -Wextra -O1 -shared -fPIC -o "$GD/gtksee.so" tests/tools/gtksee.c \
        $(pkg-config --cflags --libs gtk+-3.0) -ldl > "$GD/gcc.err" 2>&1; then
    bad "tests/tools/gtksee.c builds" "$(head -5 "$GD/gcc.err")"
else
    # The two long ones, at once: every type, size and constant against what
    # gcc makes of the headers; and the file made again.
    gtk_made=$(sed -n 's/^# Made from: gtk+-3.0 //p' lib/gtk3.j10)
    gtk_here=$(pkg-config --modversion gtk+-3.0)
    if [ "$gtk_made" = "$gtk_here" ]; then
        (tests/tools/hdrcheck lib/gtk3.j10 gtk/gtk.h "$GD/lib" "$(pkg-config --cflags gtk+-3.0)" \
            > "$GD/hdrcheck.txt" 2>&1; echo $? > "$GD/hdrcheck.status") &
        [ "$JOBS" -gt 1 ] || wait
        cp lib/gtk3.j10 "$GD/again/gtk3.j10"
        (cd "$GD/again" && "$JP10_ABS" header --again gtk3.j10; echo $? > again.status) > "$GD/again.txt" 2>&1 &
        [ "$JOBS" -gt 1 ] || wait
    fi
    for kind in normal junk check; do
        D="$GD/$kind"
        mkdir -p "$D"
        cp tests/gtk/gtkshow.j10 "$D/"
        if ! gtk_build "$D" $kind; then
            bad "gtkshow builds ($kind build)" "$(head -4 "$D/build.out")"
            continue
        fi
        # of the 364 texts of GTK and its libraries it uses none
        sed -n 's/^ *\(text\)* *public \([A-Za-z_0-9]*\) *= *".*/\2/p' lib/gtk3.j10 | sort > "$GD/texts"
        nm "$D/gtkshow" | sed -n 's/.* r \([A-Za-z_0-9]*\)$/\1/p' | sort | comm -12 - "$GD/texts" > "$D/texts"
        if [ "$(wc -l < "$GD/texts")" -ge 300 ] && [ ! -s "$D/texts" ]; then
            ok "gtkshow has none of gtk3's $(wc -l < "$GD/texts") texts in it, as it uses none: $(wc -c < "$D/gtkshow") bytes in all ($kind build)"
        else
            bad "gtkshow has only the texts it uses in it ($kind build)" "$(wc -l < "$GD/texts") texts, in it: $(head -5 "$D/texts" | tr '\n' ' ')"
        fi
        # no display: one line, status 1
        env -u DISPLAY -u WAYLAND_DISPLAY GDK_BACKEND=x11 HOME="$ROOT/$D" DBUS_SESSION_BUS_ADDRESS=disabled: \
            timeout 20 "$D/gtkshow" 200 > "$D/out" 2> "$D/err"
        status=$?
        if [ $status = 1 ] && [ ! -s "$D/out" ] && [ "$(cat "$D/err")" = "gtkshow: there is no display to open a window on" ]; then
            ok "gtkshow with no display says so in one line, and ends with status 1 ($kind build)"
        else
            bad "gtkshow with no display ($kind build)" "status $status" "$(cat "$D/out" "$D/err")"
        fi
    done
    if [ -n "$gtk_x11_missing" ]; then
        skip "gtkshow in a real window, on an X display of its own (section 27)" "$NEED_GTK_X11" $(count_of gtk-x11)
    else
        # Each in an X display of its own, so they run at the same time.
        gtk_window() {      # NAME KIND
            [ -x "$GD/$1/gtkshow" ] || return
            sh tests/gtk/x11.sh "$GD/$1" $2 > "$GD/$1/x11.out" 2>&1
        }
        gtk_broken() {      # MUT
            short=$(basename "$1" .mut)
            mkdir -p "$GD/$short"
            broken_copy "$GD/$short"
            cp tests/gtk/gtkshow.j10 "$GD/$short/"
            tests/tools/mutate "$1" "$GD/$short" 2> "$GD/$short/build.out" && gtk_build "$GD/$short" normal || return
            gtk_window $short normal
        }
        # (two at once at most: they are timed a little, with wide limits)
        n=0
        for kind in normal junk check; do
            gtk_window $kind $kind &
            n=$((n + 1))
            [ "$JOBS" -gt 1 ] && [ $((n % 2)) = 1 ] || wait
        done
        wait
        for mut in tests/gtk/broken/*.mut; do
            gtk_broken "$mut" &
            n=$((n + 1))
            [ "$JOBS" -gt 1 ] && [ $((n % 3)) != 0 ] || wait
        done
        wait
        for kind in normal junk check; do
            nlines=0
            while IFS= read -r line; do
                case $line in
                    "pass "*) ok "${line#pass }"; nlines=$((nlines + 1)) ;;
                    "FAIL "*) bad "${line#FAIL }"; nlines=$((nlines + 1)) ;;
                    *) echo "$line" ;;
                esac
            done < "$GD/$kind/x11.out"
            [ $nlines -gt 0 ] || bad "gtkshow in a real window ran its tests ($kind build)" "$(tail -3 "$GD/$kind/x11.out")"
        done
        for mut in tests/gtk/broken/*.mut; do
            short=$(basename "$mut" .mut)
            read -r what < "$mut"
            if [ ! -s "$GD/$short/x11.out" ]; then
                bad "gtkshow's broken copy $short builds and runs" "$(head -4 "$GD/$short/build.out")"
            elif untested "broken copy of gtkshow: ${what#\# }" "$GD/$short" "$GD/$short/x11.out"; then :
            elif grep -q '^FAIL ' "$GD/$short/x11.out"; then
                ok "broken copy of gtkshow caught: ${what#\# } ($(grep -m1 '^FAIL ' "$GD/$short/x11.out" | cut -c6-))"
            else
                bad "broken copy of gtkshow not caught: ${what#\# }"
            fi
        done
    fi
    wait
    if [ "$gtk_made" != "$gtk_here" ]; then
        skip "lib/gtk3.j10 against the headers it was made from (section 27)" \
            "GTK $gtk_made, and GTK $gtk_here is installed; jp10 header --again lib/gtk3.j10 makes the file for that" 2
    else
        if [ "$(cat "$GD/hdrcheck.status")" = 0 ] && [ -s "$GD/hdrcheck.txt" ]; then
            ok "lib/gtk3.j10 agrees with GTK's headers: $(tail -1 "$GD/hdrcheck.txt")"
        else
            bad "lib/gtk3.j10 agrees with GTK's headers" "$(head -12 "$GD/hdrcheck.txt")"
        fi
        if [ "$(cat "$GD/again/again.status")" = 0 ] && cmp -s "$GD/again/gtk3.j10" lib/gtk3.j10; then
            ok "lib/gtk3.j10 is what jp10 header writes, every byte: --again gives the same file"
        else
            bad "lib/gtk3.j10 is what jp10 header writes" "$(head -3 "$GD/again.txt")" \
                "$(diff lib/gtk3.j10 "$GD/again/gtk3.j10" | head -6)" "Never change it by hand: that goes in a second library."
        fi
    fi
fi
# Its lines are GTK's, and change with its version (hdrcheck holds them).
if grep -q '^lib/sort[.]j10' tests/public.list && ! grep -q '^lib/gtk3[.]j10' tests/public.list; then
    ok "the public list leaves out lib/gtk3.j10, which jp10 header writes"
else
    bad "the public list leaves out lib/gtk3.j10"
fi
}       # section 27

# ----------------------------------------------------------------------
# 28. Stage 11: the editor's parts that know no GTK
# ----------------------------------------------------------------------
section_28() {

ED="$OUT/mdparts"
rm -rf "$ED"
mkdir -p "$ED"
md_parts="markdown mdtools mdundo mdfile mdlook mdlive"
md_part_copy() {    # DIR: the libraries, and the programs that try them
    mkdir -p "$1"
    for part in $md_parts; do cp "apps/mdedit/$part.j10" "$1/"; done
    cp tests/mdedit/toolrun.j10 tests/mdedit/undorun.j10 tests/mdedit/filerun.j10 tests/mdedit/lookrun.j10 \
        tests/mdedit/liverun.j10 "$1/"
}
# mdshow says where the blocks are; it is not the one that is tried here
cp apps/mdedit/markdown.j10 apps/mdedit/mdshow.j10 "$ED/"
jbuild normal "$ED/mdshow.j10" > "$ED/build.out" 2>&1 || bad "mdshow builds, for the looks" "$(head -4 "$ED/build.out")"
md_by_looks() {     # DIR COUNT SEED: mdlook against the model
    looks=0
    for doc in tests/mdedit/*.md tests/mdedit/window.txt; do
        tests/tools/mdlooks "$ED/mdshow" "$1/lookrun" "$doc" > "$1/looks.out" || { head -c 600 "$1/looks.out"; return; }
        looks=$((looks + 1))
    done
    echo $looks > "$1/looks.count"
    mkdir -p "$1/looks"
    tests/tools/mdlooks "$ED/mdshow" "$1/lookrun" "$1/looks" $2 $3 > "$1/looks.out" || head -c 600 "$1/looks.out"
    grep -q "^$2 documents, 0 wrong$" "$1/looks.out" || echo "mdlooks did not go through all $2"
}
# The three tests, each in DIR: what is wrong on standard output, nothing if
# all is right.
md_by_button() {    # DIR: tests/mdedit/buttons.txt, by hand
    tests/tools/mdpress hand tests/mdedit/buttons.txt "$1/hand.cases" || { echo "no cases"; return; }
    timeout 20 "$1/toolrun" "$1/hand.cases" > "$1/hand.out" 2> "$1/hand.err" || { echo "toolrun ended with $?"; return; }
    tests/tools/mdpress answers tests/mdedit/buttons.txt "$1/hand.out" > "$1/hand.said" || head -c 600 "$1/hand.said"
    grep -q '^[1-9][0-9]* cases by hand, ' "$1/hand.said" || echo "mdpress said nothing"
}
md_by_press() {     # DIR COUNT SEED: random texts and selections
    tests/tools/mdpress write "$1/press.cases" $3 $2 || { echo "no cases"; return; }
    timeout 100 "$1/toolrun" "$1/press.cases" > "$1/press.out" 2> "$1/press.err" || { echo "toolrun ended with $?"; return; }
    tests/tools/mdpress check "$1/press.cases" "$1/press.out" > "$1/press.said" || head -c 900 "$1/press.said"
    grep -q "^$2 cases: .*; 0 wrong$" "$1/press.said" || echo "mdpress did not go through all $2"
}
# The check build's heap keeps every piece it ever gave, and looks through
# them at each free: 40,000 cases in one go take minutes, 2,000 at a time not.
md_by_press_lots() {    # DIR COUNT SEED: the same, in lots of 2,000
    lots=0
    while [ $((lots * 2000)) -lt $2 ]; do
        md_by_press "$1" 2000 $(($3 + lots))
        lots=$((lots + 1))
    done
}
md_by_edits() {     # DIR COUNT SEED: mdlive against reading all of it again
    tests/tools/mdedits write $3 $2 "$1/edits.ops" || { echo "no texts"; return; }
    timeout 100 "$1/liverun" "$1/edits.ops" > "$1/edits.out" 2> "$1/edits.err" || { echo "liverun ended with $?: $(cat "$1/edits.err")"; return; }
    tests/tools/mdedits check $3 $2 "$1/edits.out" > "$1/edits.said" || head -c 900 "$1/edits.said"
    grep -q "^$2 texts, read again [0-9]* times, 0 wrong: " "$1/edits.said" || echo "mdedits did not go through all $2"
    rm -f "$1/edits.out"
}
# Typing costs as much in 1 MB as in 10 KB
md_by_size() {      # DIR
    timeout 60 tests/tools/mdedits grow "$1/liverun" "$1/size.ops" > "$1/size.said" 2>&1 || { echo "it grows with the text: $(head -c 600 "$1/size.said")"; }
    rm -f "$1/size.ops"
}
md_by_edits_lots() {    # DIR COUNT SEED: the same, in lots of 100 (see above)
    lots=0
    while [ $((lots * 100)) -lt $2 ]; do
        md_by_edits "$1" 100 $(($3 + lots))
        lots=$((lots + 1))
    done
}
md_by_steps() {     # DIR COUNT SEED: mdundo against the model
    tests/tools/mdsteps "$1/steps.ops" "$1/steps.want" $3 $2 || { echo "no changes"; return; }
    timeout 100 "$1/undorun" "$1/steps.ops" > "$1/steps.out" 2> "$1/steps.err" || { echo "undorun ended with $?"; return; }
    [ "$(wc -l < "$1/steps.want")" = "$2" ] || echo "mdsteps wrote $(wc -l < "$1/steps.want") answers"
    cmp -s "$1/steps.want" "$1/steps.out" || echo "$(cmp "$1/steps.want" "$1/steps.out" 2>&1 | sed 's/.*, //'): the text is not the model's"
}
for kind in normal junk check; do
    D="$ED/$kind"
    md_part_copy "$D"
    built=yes
    for p in toolrun undorun filerun lookrun liverun; do
        jbuild $kind "$D/$p.j10" > "$D/build.out" 2>&1 || { bad "$p builds ($kind build)" "$(head -4 "$D/build.out")"; built=no; }
    done
    [ $built = yes ] || continue
    n=$(q 4000 40000)
    md_by_button "$D" > "$D/by_button" &
    by_press=md_by_press
    [ $kind != check ] || by_press=md_by_press_lots
    $by_press "$D" $n 11 > "$D/by_press" &
    [ "$JOBS" -gt 1 ] || wait
    md_by_steps "$D" $(q 20000 100000) 12 > "$D/by_steps" &
    [ "$JOBS" -gt 1 ] || wait
    nl=$(q 1000 10000)
    md_by_looks "$D" $nl 13 > "$D/by_looks" &
    [ "$JOBS" -gt 1 ] || wait
    ne=$(q 400 2000)
    by_edits=md_by_edits
    [ $kind != check ] || by_edits=md_by_edits_lots
    $by_edits "$D" $ne 14 > "$D/by_edits" &
    wait
    if [ ! -s "$D/by_edits" ]; then
        ok "mdlive: $ne random texts, each changed again and again, look after every change as when all of it is read afresh, and so does the preview ($kind build)"
    else
        bad "mdlive: a text that is changed against one read afresh ($kind build)" "$(cat "$D/by_edits")"
    fi
    if [ ! -s "$D/by_looks" ]; then
        ok "mdlook: $(cat "$D/looks.count") documents made by hand and $nl random ones look as the model says, each letter of the text and of the preview ($kind build)"
    else
        bad "mdlook: against the model ($kind build)" "$(cat "$D/by_looks")"
    fi
    if [ ! -s "$D/by_button" ]; then
        ok "mdtools: $(sed -n 's/ cases by hand.*//p' "$D/hand.said") cases written by hand, for every button ($kind build)"
    else
        bad "mdtools: the cases written by hand ($kind build)" "$(cat "$D/by_button")"
    fi
    if [ ! -s "$D/by_press" ]; then
        ok "mdtools: every button on $n random texts and selections does its work on each letter selected, and on no other ($kind build)"
    else
        bad "mdtools: random texts and selections ($kind build)" "$(cat "$D/by_press")"
    fi
    if [ ! -s "$D/by_steps" ]; then
        ok "mdundo: $(wc -l < "$D/steps.out") random changes, back and forward, to the start and the end, are the model's ($kind build)"
    else
        bad "mdundo: random changes against the model ($kind build)" "$(cat "$D/by_steps")"
    fi
    sh tests/mdedit/files.sh "$D/files" "$ROOT/$D/filerun" "$ROOT/tests/tools/utf8agree" > "$D/files.out" 2>&1
    nlines=0
    while IFS= read -r line; do
        case $line in
            "pass "*) ok "${line#pass } ($kind build)"; nlines=$((nlines + 1)) ;;
            "FAIL "*) bad "${line#FAIL } ($kind build)"; nlines=$((nlines + 1)) ;;
            *) echo "$line" ;;
        esac
    done < "$D/files.out"
    [ $nlines -gt 0 ] || bad "mdfile's tests ran ($kind build)" "$(tail -3 "$D/files.out")"
done
# (alone: it is timed)
md_by_size "$ED/normal" > "$ED/by_size"
if [ ! -s "$ED/by_size" ]; then
    ok "mdlive: $(cat "$ED/normal/size.said"): it does not grow with the text"
else
    bad "mdlive: what a letter costs" "$(cat "$ED/by_size")"
fi
# A megabyte selected, and a button pressed: no button may go through the
# text again for each line or mark
wrong= seen=0
for doc in 'some **bold** and *it* `c`\n' '- item\n  more\n' '- a\n  - b\n' '> quoted\n' 'word *x* ' '1. a\n' '\n'; do
    printf -- "$doc%.0s" $(seq 2000) > "$ED/part"
    n=$(wc -c < "$ED/part")
    while [ $n -lt 1000000 ]; do
        cat "$ED/part" "$ED/part" > "$ED/part2" && mv "$ED/part2" "$ED/part"
        n=$((n * 2))
    done
    for tool in 0 3 5 6 7 8 9 10 11 12; do
        { echo "$tool 0 $n $n"; cat "$ED/part"; echo; }
    done > "$ED/big.cases"
    if timeout 20 "$ED/normal/toolrun" "$ED/big.cases" > "$ED/big.out" 2>&1 && [ "$(grep -ac '^0 [0-9]* [0-9]* [0-9]* [0-9]* [0-9]*$' "$ED/big.out")" -ge 10 ]; then
        seen=$((seen + 1))
    else
        wrong="$wrong $doc: slow, or it failed;"
    fi
done
rm -f "$ED/big.out" "$ED/big.cases"
if [ -z "$wrong" ] && [ $seen = 7 ]; then
    ok "mdtools: ten buttons on a megabyte or more of each of $seen kinds of text, in under 20 seconds"
else
    bad "mdtools: ten buttons on a megabyte" "$wrong"
fi
md_part_broken() {  # MUT
    D="$ED/$(basename "$1" .mut)"
    md_part_copy "$D"
    broken_copy "$D"
    tests/tools/mutate "$1" "$D" 2> "$D/build.out" || return
    case $(sed -n 's/^file //p' "$1") in
        mdtools.j10)
            jbuild normal "$D/toolrun.j10" > "$D/build.out" 2>&1 || return
            { md_by_button "$D"; md_by_press "$D" 4000 11; } > "$D/said" ;;
        mdundo.j10)
            jbuild normal "$D/undorun.j10" > "$D/build.out" 2>&1 || return
            md_by_steps "$D" 20000 12 > "$D/said" ;;
        mdlook.j10)
            jbuild normal "$D/lookrun.j10" > "$D/build.out" 2>&1 || return
            md_by_looks "$D" 1000 13 > "$D/said" ;;
        mdlive.j10)
            jbuild normal "$D/liverun.j10" > "$D/build.out" 2>&1 || return
            md_by_edits "$D" 1500 14 > "$D/said"
            [ -s "$D/said" ] || md_by_size "$D" > "$D/said" ;;
        *)
            jbuild normal "$D/filerun.j10" > "$D/build.out" 2>&1 || return
            sh tests/mdedit/files.sh "$D/files" "$ROOT/$D/filerun" "$ROOT/tests/tools/utf8agree" 2>&1 \
                | grep '^FAIL ' > "$D/said" ;;
    esac
    touch "$D/ran"
}
n=0
for mut in tests/mdedit/broken_parts/*.mut; do
    md_part_broken "$mut" &
    n=$((n + 1))
    [ $((n % JOBS)) = 0 ] && wait
done
wait
for mut in tests/mdedit/broken_parts/*.mut; do
    D="$ED/$(basename "$mut" .mut)"
    read -r what < "$mut"
    if [ ! -f "$D/ran" ]; then
        bad "broken copy $(basename "$mut" .mut) of the editor's parts builds" "$(head -4 "$D/build.out")"
    elif untested "broken copy of the editor's parts: ${what#\# }" "$D"; then :
    elif [ -s "$D/said" ]; then
        ok "broken copy of the editor's parts caught: ${what#\# } ($(head -1 "$D/said" | cut -c1-120))"
    else
        bad "broken copy of the editor's parts not caught: ${what#\# }"
    fi
done
}       # section 28

# ----------------------------------------------------------------------
# 29. Stage 11: the editor in a window
# ----------------------------------------------------------------------
section_29() {

# Never on the screen in use: tests/mdedit/x11.sh gives each its own X
# display, home folder and settings.
EW="$OUT/mdwindow"
rm -rf "$EW"
mkdir -p "$EW"
NEED_GTK="$NEED_PKG, and GTK 3's development package (Debian and Ubuntu: apt install libgtk-3-dev; Fedora: dnf install gtk3-devel)"
NEED_GTK_X11="Xvfb, xdotool and xmodmap (Debian and Ubuntu: apt install xvfb xdotool x11-xserver-utils)"
ed_build() {        # DIR KIND [MUT]
    cp apps/mdedit/*.j10 tests/mdedit/lookrun.j10 tests/mdedit/toolrun.j10 "$EW/gtksee.so" tests/tools/mdlooks "$1/"
    [ -z "$3" ] || tests/tools/mutate "$3" "$1" 2> "$1/build.out" || return
    for p in mdedit lookrun toolrun mdshow; do
        jbuild $2 "$1/$p.j10" > "$1/build.out" 2>&1 || return
    done
}
if [ $HAVE_PKG = no ] || ! pkg-config --exists gtk+-3.0 2> /dev/null; then
    skip "mdedit in a window (section 29)" "$NEED_GTK" $(count_of mdedit)
elif ! gcc $FORTIFY -std=c99 -Wall -Wextra -O1 -shared -fPIC -o "$EW/gtksee.so" tests/tools/gtksee.c \
        $(pkg-config --cflags --libs gtk+-3.0) -ldl > "$EW/gcc.err" 2>&1; then
    bad "tests/tools/gtksee.c builds" "$(head -5 "$EW/gcc.err")"
else
    for kind in normal junk check; do
        D="$EW/$kind"
        mkdir -p "$D"
        if ! ed_build "$D" $kind; then
            bad "mdedit builds ($kind build)" "$(head -4 "$D/build.out")"
            continue
        fi
        env -u DISPLAY -u WAYLAND_DISPLAY GDK_BACKEND=x11 HOME="$ROOT/$D" DBUS_SESSION_BUS_ADDRESS=disabled: \
            timeout 20 "$D/mdedit" > "$D/out" 2> "$D/err"
        status=$?
        if [ $status = 1 ] && [ ! -s "$D/out" ] && [ "$(cat "$D/err")" = "mdedit: there is no display to open a window on" ]; then
            ok "mdedit with no display says so in one line, and ends with status 1 ($kind build)"
        else
            bad "mdedit with no display ($kind build)" "status $status" "$(cat "$D/out" "$D/err")"
        fi
    done
    if ! have Xvfb || ! have xdotool || ! have xmodmap; then
        skip "mdedit in a real window, on an X display of its own (section 29)" "$NEED_GTK_X11" $(count_of mdedit-x11)
    else
        ed_window() {       # NAME KIND
            [ -x "$EW/$1/mdedit" ] || return
            sh tests/mdedit/x11.sh "$EW/$1" $2 > "$EW/$1/x11.out" 2>&1
        }
        ed_broken() {       # MUT
            short=$(basename "$1" .mut)
            mkdir -p "$EW/$short"
            broken_copy "$EW/$short"
            ed_build "$EW/$short" normal "$1" && ed_window $short normal
        }
        ed_lists() {        # NAME KIND: lists of actions, by hand and random
            [ -x "$EW/$1/mdedit" ] || return
            sh tests/mdedit/actions.sh "$EW/$1" $2 lists $(q "15 2 40" "15 8 60") > "$EW/$1/lists.out" 2>&1
        }
        ed_costs() {        # NAME KIND
            [ -x "$EW/$1/mdedit" ] || return
            sh tests/mdedit/actions.sh "$EW/$1" $2 costs > "$EW/$1/costs.out" 2>&1
        }
        # The same as ed_broken, by the lists; cost_...: by what typing costs
        ed_broken_lists() { # MUT
            short=$(basename "$1" .mut)
            mkdir -p "$EW/$short"
            broken_copy "$EW/$short"
            ed_build "$EW/$short" normal "$1" || return
            case $short in
                cost_*) ed_costs $short normal; mv "$EW/$short/costs.out" "$EW/$short/x11.out" ;;
                *) ed_lists $short normal; mv "$EW/$short/lists.out" "$EW/$short/x11.out" ;;
            esac
        }
        ed_one() {          # KIND, lists_KIND, costs or MUT
            case $1 in
                lists_*) ed_lists ${1#lists_} ${1#lists_} ;;
                costs) ed_costs normal normal ;;
                */broken_actions/*) ed_broken_lists "$1" ;;
                *.mut) ed_broken "$1" ;;
                *) ed_window $1 $1 ;;
            esac
        }
        # (each waits for its window most of the time)
        [ "$JOBS" -gt 1 ] && at_once=4 || at_once=1
        in_turn $at_once "$EW/taken" ed_one normal junk check costs lists_normal lists_junk lists_check \
            tests/mdedit/broken_window/*.mut tests/mdedit/broken_actions/*.mut
        for said in normal/x11 junk/x11 check/x11 normal/lists junk/lists check/lists normal/costs; do
            nlines=0
            while IFS= read -r line; do
                case $line in
                    "pass "*) ok "${line#pass }"; nlines=$((nlines + 1)) ;;
                    "FAIL "*) bad "${line#FAIL }"; nlines=$((nlines + 1)) ;;
                    *) echo "$line" ;;
                esac
            done < "$EW/$said.out"
            [ $nlines -gt 0 ] || bad "mdedit in a real window ran its tests ($said)" "$(tail -3 "$EW/$said.out")"
        done
        for mut in tests/mdedit/broken_window/*.mut tests/mdedit/broken_actions/*.mut; do
            short=$(basename "$mut" .mut)
            read -r what < "$mut"
            if [ ! -s "$EW/$short/x11.out" ]; then
                bad "mdedit's broken copy $short builds and runs" "$(head -4 "$EW/$short/build.out")"
            elif untested "broken copy of mdedit: ${what#\# }" "$EW/$short" "$EW/$short/x11.out"; then :
            elif grep -q '^FAIL ' "$EW/$short/x11.out"; then
                ok "broken copy of mdedit caught: ${what#\# } ($(grep -m1 '^FAIL ' "$EW/$short/x11.out" | cut -c6-))"
            else
                bad "broken copy of mdedit not caught: ${what#\# }"
            fi
        done
    fi
fi
}       # section 29

# ----------------------------------------------------------------------
# 30. Stage 12: jpterm's window library, which talks to the X server itself
# ----------------------------------------------------------------------
section_30() {

# Never on the screen in use: tests/jpterm/x11.sh starts an Xvfb for each
# of its parts, and gives it a home folder of its own.
XW="$OUT/xwin"
rm -rf "$XW"
mkdir -p "$XW"
# The tables that are made from other files
if jbuild normal apps/jpterm/font/bdffont.j10 > "$XW/build.out" 2>&1 \
   && (cd apps/jpterm/font && ./bdffont 9x18.bdf 9x18B.bdf) > "$XW/jpglyphs.j10" \
   && cmp -s "$XW/jpglyphs.j10" apps/jpterm/jpglyphs.j10; then
    ok "apps/jpterm/jpglyphs.j10 is what bdffont makes of the two fonts, every byte"
else
    bad "apps/jpterm/jpglyphs.j10 is what bdffont makes of the two fonts" "$(head -4 "$XW/build.out")" \
        "$(diff apps/jpterm/jpglyphs.j10 "$XW/jpglyphs.j10" | head -4)"
fi
xw_missing=""
for tool in Xvfb xdotool xauth setxkbmap; do
    have $tool || xw_missing="$xw_missing $tool"
done
[ -f /usr/include/X11/Xlib.h ] && [ -f /usr/include/X11/keysymdef.h ] || xw_missing="$xw_missing Xlib's headers"
xw_build() {        # DIR KIND [MUT]
    mkdir -p "$1"
    cp apps/jpterm/*.j10 tests/jpterm/keydrive.j10 tests/jpterm/capcheck.j10 tests/tools/fontpaint tests/tools/xfake "$XW/xside" "$1/"
    [ -z "$3" ] || tests/tools/mutate "$3" "$1" 2> "$1/build.out" || return
    for p in xdemo keydrive capcheck; do
        jbuild $2 "$1/$p.j10" > "$1/build.out" 2>&1 || return
    done
}
if [ -n "$xw_missing" ]; then
    skip "xwin, a window with system calls only, on an X display of its own (section 30)" \
        "${xw_missing# } (Debian and Ubuntu: apt install xvfb xdotool xauth x11-xkb-utils libx11-dev)" $(count_of xwin)
elif ! gcc $FORTIFY -std=c99 -Wall -Wextra -O1 -o "$XW/xside" tests/tools/xside.c -lX11 > "$XW/gcc.err" 2>&1; then
    bad "tests/tools/xside.c builds" "$(head -5 "$XW/gcc.err")"
else
    if sh apps/jpterm/font/keysyms.sh > "$XW/xsyms.j10" && cmp -s "$XW/xsyms.j10" apps/jpterm/xsyms.j10; then
        ok "apps/jpterm/xsyms.j10 is what keysyms.sh makes of X's header, every byte"
    else
        bad "apps/jpterm/xsyms.j10 is what keysyms.sh makes of X's header" "$(diff apps/jpterm/xsyms.j10 "$XW/xsyms.j10" | head -4)"
    fi
    # capitals, from the version of Unicode that jpcaps names
    xw_say() { if [ "$1" = 0 ]; then ok "$2"; else bad "$2" "$3"; fi; }
    grep -v '^#' tests/jpterm/case.txt > "$XW/case.want"
    if ! grep -qs "^# CaseFolding-$(sed -n '1s/.* Unicode \(.*\)\.  Do.*/\1/p' apps/jpterm/jpcaps.j10)\.txt" /usr/share/unicode/CaseFolding.txt; then
        skip "apps/jpterm/jpcaps.j10 is what capitals.sh makes" "the version of Unicode it was made from (Debian: apt install unicode-data)" $(count_of xwin-capitals)
    else
        sh apps/jpterm/font/capitals.sh > "$XW/jpcaps.j10"
        [ -s "$XW/jpcaps.j10" ] && cmp -s "$XW/jpcaps.j10" apps/jpterm/jpcaps.j10
        xw_say $? "apps/jpterm/jpcaps.j10 is what capitals.sh makes of Unicode's table, every byte" "$(diff apps/jpterm/jpcaps.j10 "$XW/jpcaps.j10" | head -4)"
        said=$(awk -F ';' 'length($1) == 4 && $13 != "" { print $1, $13 } $1 == "1E9E" { print $14, $1 }' /usr/share/unicode/UnicodeData.txt \
            | LC_ALL=C sort | diff - "$XW/case.want" 2>&1 | head -4)
        [ -z "$said" ]
        xw_say $? "tests/jpterm/case.txt has each letter up to U+FFFF with a capital in Unicode's table, and no other" "$said"
    fi
    xw_parts="look keys allowed wrong gone"
    for kind in normal junk check; do
        if ! xw_build "$XW/$kind" $kind; then
            bad "xdemo and keydrive build ($kind build)" "$(head -4 "$XW/$kind/build.out")"
        elif [ -n "$(readelf -d "$XW/$kind/xdemo" 2>&1 | grep NEEDED)" ] || nm "$XW/$kind/xdemo" | grep -q ' U '; then
            bad "xdemo needs no library ($kind build)" "$(readelf -d "$XW/$kind/xdemo" | head -5)"
        else
            ok "xdemo needs no C and no other library: $(wc -c < "$XW/$kind/xdemo") bytes in all ($kind build)"
        fi
        said=$("$XW/$kind/capcheck" 2>&1 | diff "$XW/case.want" - | head -4)
        [ -s "$XW/case.want" ] && [ -z "$said" ]
        xw_say $? "of all characters in Unicode just the $(wc -l < "$XW/case.want") in case.txt have a capital, and that one ($kind build)" "$said"
    done
    xw_broken() {       # MUT, or unbroken: the part its name begins with
        short=$(basename "$1" .mut)
        broken_copy "$XW/$short"
        case $1 in
            unbroken) xw_build "$XW/$short" normal || return; todo=$xw_parts ;;
            *) xw_build "$XW/$short" normal "$1" || return; todo=${short%%_*} ;;
        esac
        for part in $todo; do
            sh tests/jpterm/x11.sh "$XW/$short" normal $part > "$XW/$short/$part.out" 2>&1 &
            [ "$JOBS" -gt 1 ] || wait
        done
        wait
        for part in $todo; do cat "$XW/$short/$part.out"; done > "$XW/$short/x11.out"
    }
    # (the parts wait for a server or a window most of the time, and wrong for
    # ten seconds: those three first, together)
    n=0
    for one in $(for part in wrong look keys allowed gone; do echo normal/$part junk/$part check/$part; done) \
        unbroken tests/jpterm/broken/*.mut; do
        case $one in
            *.mut|unbroken) xw_broken "$one" & ;;
            *) [ ! -x "$XW/${one%/*}/keydrive" ] \
                   || sh tests/jpterm/x11.sh "$XW/${one%/*}" ${one%/*} ${one#*/} > "$XW/$one.out" 2>&1 & ;;
        esac
        n=$((n + 1))
        [ "$JOBS" -gt 1 ] && [ $((n % 5)) != 0 ] || wait
    done
    wait
    for kind in normal junk check; do
        for part in $xw_parts; do
            nlines=0
            while IFS= read -r line; do
                case $line in
                    "pass "*) ok "${line#pass }"; nlines=$((nlines + 1)) ;;
                    "FAIL "*) bad "${line#FAIL }"; nlines=$((nlines + 1)) ;;
                    *) echo "$line" ;;
                esac
            done < "$XW/$kind/$part.out"
            [ $nlines -gt 0 ] || bad "xwin ran its tests ($part, $kind build)" "$(tail -3 "$XW/$kind/$part.out")"
        done
    done
    # the copy with nothing broken passes, so that what fails below is the break
    if [ "$(grep -c '^pass ' "$XW/unbroken/x11.out")" -ge 30 ] && ! grep -q '^FAIL ' "$XW/unbroken/x11.out"; then
        ok "a copy of xwin with nothing broken passes as the broken ones are tried"
    else
        bad "a copy of xwin with nothing broken passes" "$(grep -A4 '^FAIL ' "$XW/unbroken/x11.out" | head -8)"
    fi
    for mut in tests/jpterm/broken/*.mut; do
        short=$(basename "$mut" .mut)
        read -r what < "$mut"
        if [ ! -s "$XW/$short/x11.out" ]; then
            bad "xwin's broken copy $short builds and runs" "$(head -4 "$XW/$short/build.out")"
        elif untested "broken copy of xwin: ${what#\# }" "$XW/$short" "$XW/$short/x11.out"; then :
        elif grep -q '^FAIL ' "$XW/$short/x11.out"; then
            ok "broken copy of xwin caught: ${what#\# } ($(grep -m1 '^FAIL ' "$XW/$short/x11.out" | cut -c6-))"
        else
            bad "broken copy of xwin not caught: ${what#\# }"
        fi
    done
fi
}       # section 30

# ----------------------------------------------------------------------
# 31. Stage 12: jpterm's screen model against tmux and xterm
# ----------------------------------------------------------------------
section_31() {

# No window: tests/tools/screenagree runs tmux on a socket of its own with no
# settings, and what xterm shows is recorded (tests/jpterm/record-screens.sh).
JS="$OUT/jpscreen"
rm -rf "$JS"
mkdir -p "$JS"
JT=tests/jpterm
js_random=$(q 400 4000)
js_build() {        # DIR KIND [MUT]
    mkdir -p "$1/work"
    cp apps/jpterm/jpscreen.j10 apps/jpterm/jpline.j10 apps/jpterm/linering.j10 apps/jpterm/jpwide.j10 $JT/jpshow.j10 "$1/"
    [ -z "$3" ] || tests/tools/mutate "$3" "$1" 2> "$1/build.out" || return
    jbuild $2 "$1/jpshow.j10" > "$1/build.out" 2>&1
}
tests/tools/screenagree bytes 1 $(q 1000 10000) > "$JS/many"
js_new_tmux=""
if have tmux; then
    case $(tmux -V) in
        "tmux 3."[89]*|"tmux 3."[1-9][0-9]*|"tmux "[4-9]*) js_new_tmux=yes ;;
    esac
fi
js_says() {         # DIR WHAT...: screenagree's answer, in $said
    js_dir=$1
    js_what=$2
    shift 2
    said=$(timeout 300 tests/tools/screenagree "$js_dir/jpshow" "$js_dir/work" $js_what "$@" 2>&1) || return
    case $said in *" cases, as "*|*" recordings, "*|*" random sequences, "*) ;; *) return 1 ;; esac    # it has to say so
}
# Each check prints a line that begins with pass or FAIL
js_check() {        # DIR KIND
    d=$1
    say() { if [ "$1" = 0 ]; then echo "pass jpscreen: $2 ($3 build)"; else echo "FAIL jpscreen: $2 ($3 build)"; echo "$said" | head -6 | sed 's/^/      /'; fi; }
    js_says $d xterm $JT/screens.cases $JT/screens.differ $JT/screens.xterm
    say $? "each sequence by hand as xterm shows it, and answers" $2
    said=$(sh $JT/sizes.sh "$d/jpshow" 2>&1) && [ "$said" = "$(grep -vc '^#' $JT/sizes.cases) changes of size" ]
    say $? "another size: lines wrapped again, the cursor's cut or padded, its row kept, on both screens" $2
    # the same bytes in pieces give the same screen
    said=""
    [ -s "$JS/many" ] || said="screenagree made no sequences."
    for f in "$JS/many" $JT/recorded/*.rec; do
        "$d/jpshow" 80 24 < "$f" > "$d/whole" 2>&1 || said="$said ${f##*/} fails: $(tail -1 "$d/whole")"
        for piece in 1 2 3 7; do
            "$d/jpshow" 80 24 $piece < "$f" 2>&1 | cmp -s - "$d/whole" || said="$said ${f##*/} in pieces of $piece is another screen."
        done
    done
    [ -z "$said" ]
    say $? "the same bytes in pieces of 1, 2, 3 and 7 give the same screen" $2
    said=$(for f in "$JS/many" $JT/recorded/*.rec; do "$d/jpshow" 80 24 marks < "$f" 2>&1 || echo "${f##*/}: status $?"; done)
    [ -z "$said" ]
    say $? "each row that changes is marked" $2
    # any size at any time; jpshow ends with 4 when memory is not given back
    sizes=$(awk 'BEGIN { at = 0; for (i = 0; i < 90; i++) { at = at + 1 + (i * 7919) % 700; printf "%d %d %d ", at, 1 + (i * 37) % 150, 1 + (i * 23) % 50 } }')
    "$d/jpshow" 80 24 0 $sizes < "$JS/many" > "$d/whole" 2>&1
    said="status $?"
    "$d/jpshow" 80 24 5 $sizes < "$JS/many" 2>&1 | cmp - "$d/whole" > "$d/cmp" 2>&1 || said="$said $(cat "$d/cmp")"
    [ "$said" = "status 0" ]
    say $? "90 sizes while bytes come, and no memory kept" $2
    "$d/jpshow" 80 24 kept $sizes < "$JS/many" > "$d/whole" 2>&1
    said="status $?: $(tail -1 "$d/whole")"
    case $said in "status 0: row "*) true ;; *) false ;; esac
    say $? "the same with the lines above the screen kept" $2
    awk '/ : u(32|8)\[RUNS\]/ { k++; next } k { gsub(/[,}]/, ""); for (i = 1; i <= NF; i++) v[k, ++n[k]] = $i }
        END { print "128 159 0"; for (i = 1; i <= n[1]; i++) print v[1, i], v[2, i], v[3, i] }' "$d/jpwide.j10" > "$d/widths"
    said=$("$d/jpshow" widths 2>&1 | diff "$d/widths" - | head -4)
    [ -s "$d/widths" ] && [ -z "$said" ]
    say $? "every character is as wide as the table says" $2
    [ -n "$js_new_tmux" ] || return
    js_says $d cases $JT/screens.cases $JT/screens.differ
    say $? "each sequence by hand as tmux shows it: characters, colours, styles, cursor, modes, title" $2
    js_says $d recorded $JT/recorded/*.rec
    say $? "what bash, less and vi send, stopped at 144 places, as tmux shows it" $2
    js_says $d random 1 $js_random
    say $? "$js_random random sequences as tmux shows them" $2
}
for kind in normal junk check; do
    if js_build "$JS/$kind" $kind; then js_check "$JS/$kind" $kind > "$JS/$kind/out" 2>&1; else echo "FAIL jpshow builds ($kind build)" > "$JS/$kind/out"; cat "$JS/$kind/build.out" >> "$JS/$kind/out"; fi &
    [ "$JOBS" -gt 1 ] || wait
done
wait
for kind in normal junk check; do
    while IFS= read -r line; do
        case $line in
            "pass "*) ok "${line#pass }" ;;
            "FAIL "*) bad "${line#FAIL }" ;;
            *) echo "$line" ;;
        esac
    done < "$JS/$kind/out"
done
if [ -z "$js_new_tmux" ]; then
    skip "jpscreen against tmux (section 31)" "tmux 3.8 or newer: an older one does other things in other ways" $(count_of jpscreen-tmux)
fi
# the table of widths, where the C library is the one it was made from
if [ ! -f /usr/share/i18n/charmaps/UTF-8.gz ] || ! grep -q "^# $(getconf GNU_LIBC_VERSION)\. " apps/jpterm/jpwide.j10; then
    skip "apps/jpterm/jpwide.j10 is what widths.sh makes" "the characters of the glibc it was made from (Debian: apt install locales)" $(count_of jpscreen-widths)
elif sh apps/jpterm/font/widths.sh > "$JS/jpwide.j10" && cmp -s "$JS/jpwide.j10" apps/jpterm/jpwide.j10; then
    ok "apps/jpterm/jpwide.j10 is what widths.sh makes of glibc's table, every byte"
else
    bad "apps/jpterm/jpwide.j10 is what widths.sh makes" "$(diff apps/jpterm/jpwide.j10 "$JS/jpwide.j10" | head -4)"
fi
# Broken copies.  Those named tmux_ go wrong in what only tmux shows, and are
# among the skipped above without it; the others are found without it.
n=0
js_muts=$(ls $JT/screen-broken/*.mut)
[ -n "$js_new_tmux" ] || js_muts=$(ls $JT/screen-broken/*.mut | grep -v /tmux_)
for mut in $js_muts; do
    short=$(basename "$mut" .mut)
    (
        case $short in tmux_*) ;; *) js_new_tmux="" ;; esac
        broken_copy "$JS/$short"
        js_build "$JS/$short" check "$mut" && js_check "$JS/$short" check > "$JS/$short/out" 2>&1
    ) &
    n=$((n + 1))
    [ "$JOBS" -gt 1 ] && [ $((n % JOBS)) != 0 ] || wait
done
wait
for mut in $js_muts; do
    short=$(basename "$mut" .mut)
    read -r what < "$mut"
    if [ ! -s "$JS/$short/out" ]; then
        bad "jpscreen's broken copy $short builds and runs" "$(head -4 "$JS/$short/build.out")"
    elif untested "broken copy of jpscreen: ${what#\# }" "$JS/$short"; then :
    elif grep -q '^FAIL ' "$JS/$short/out"; then
        ok "broken copy of jpscreen caught: ${what#\# } ($(grep -m1 '^FAIL ' "$JS/$short/out" | cut -c6-))"
    else
        bad "broken copy of jpscreen not caught: ${what#\# }"
    fi
done
}       # section 31

# ----------------------------------------------------------------------
# 32. Stage 12: jpterm itself, in a window
# ----------------------------------------------------------------------
section_32() {

# Never on the screen in use, and never your shell or your home folder:
# tests/jpterm/term.sh sees to both, and real.sh, which has the real programs.
JR="$OUT/jpterm"
rm -rf "$JR"
mkdir -p "$JR"
JT=tests/jpterm
jt_missing=""
for tool in Xvfb xdotool bash; do
    have $tool || jt_missing="$jt_missing $tool"
done
[ -f /usr/include/X11/Xlib.h ] || jt_missing="$jt_missing Xlib's headers"
jt_build() {        # DIR KIND [MUT]: jpterm, jpshow, and jpterm-heap, which counts its memory
    mkdir -p "$1/heap"
    cp apps/jpterm/*.j10 $JT/jpshow.j10 $JT/flagdrive.j10 tests/tools/fontpaint tests/tools/xfake tests/tools/termscene tests/tools/wholepictures tests/tools/ptyrun "$JR/xside" "$JR"/many.* "$1/"
    mkdir -p "$1/programs"
    cp "$JR"/programs/* "$1/programs/"
    [ -z "$3" ] || tests/tools/mutate "$3" "$1" 2> "$1/build.out" || return
    cp "$1"/*.j10 "$1/heap/"
    tests/tools/mutate $JT/heap.mut "$1/heap" 2> "$1/build.out" || return
    for p in jpterm jpshow flagdrive heap/jpterm; do
        jbuild $2 "$1/$p.j10" > "$1/build.out" 2>&1 || return
    done
    mv "$1/heap/jpterm" "$1/jpterm-heap"
    # jpterm-clock, whose time only goes on when the program writes (term.sh, load)
    case ${3##*/} in ""|load_*) ;; *) return ;; esac
    mkdir -p "$1/clock"
    cp "$1"/*.j10 "$1/clock/"
    tests/tools/mutate $JT/clock_read.mut "$1/clock" 2> "$1/build.out" \
        && tests/tools/mutate $JT/clock_draw.mut "$1/clock" 2> "$1/build.out" \
        && jbuild $2 "$1/clock/jpterm.j10" > "$1/build.out" 2>&1 || return
    mv "$1/clock/jpterm" "$1/jpterm-clock"
}
if [ -n "$jt_missing" ]; then
    skip "jpterm in a window, on an X display of its own (section 32)" \
        "${jt_missing# } (Debian and Ubuntu: apt install xvfb xdotool libx11-dev)" $(count_of jpterm)
elif ! gcc $FORTIFY -std=c99 -Wall -Wextra -O1 -o "$JR/xside" tests/tools/xside.c -lX11 > "$JR/gcc.err" 2>&1; then
    bad "tests/tools/xside.c builds" "$(head -5 "$JR/gcc.err")"
else
    for k in $(q "1 2" "1 2 3 4 5 6 7 8 9 10 11 12"); do tests/tools/screenagree bytes $((k * 1000)) 40 > "$JR/many.$k"; done
    for f in "$JR"/many.*; do [ -s "$f" ] || bad "screenagree makes sequences for jpterm" "${f##*/} is empty"; done
    mkdir -p "$JR/programs"
    for f in tests/menu tests/term/keys tests/term/fail; do
        jbuild normal $f.j10 > "$JR/gcc.err" 2>&1 && cp $f "$JR/programs/" || bad "$f builds, to run in jpterm" "$(head -4 "$JR/gcc.err")"
    done
    jt_parts="load tear paint talk ends bash menu keys big shut"
    if [ -x /usr/bin/less ]; then jt_parts="$jt_parts less"; else skip "less in jpterm (section 32)" "less (Debian and Ubuntu: apt install less)" 3; fi
    if /usr/bin/vi --version 2> /dev/null | grep -q '^VIM '; then jt_parts="$jt_parts vi"; else skip "vi in jpterm (section 32)" "Vim as vi (Debian and Ubuntu: apt install vim-tiny)" 3; fi
    jt_script() { case $1 in load|paint|talk|ends|tear) echo $JT/term.sh ;; *) echo $JT/real.sh ;; esac; }     # PART
    for kind in normal junk check; do
        if ! jt_build "$JR/$kind" $kind; then
            bad "jpterm builds ($kind build)" "$(head -4 "$JR/$kind/build.out")"
        elif [ -n "$(readelf -d "$JR/$kind/jpterm" 2>&1 | grep NEEDED)" ] || nm "$JR/$kind/jpterm" | grep -q ' U '; then
            bad "jpterm needs no library ($kind build)" "$(readelf -d "$JR/$kind/jpterm" | head -5)"
        else
            ok "jpterm needs no C and no other library: $(wc -c < "$JR/$kind/jpterm") bytes in all ($kind build)"
        fi
    done
    jt_broken() {       # MUT: the part its name begins with
        short=$(basename "$1" .mut)
        broken_copy "$JR/$short"
        case $short in load_patience) unset JP10_BROKEN ;; esac      # (that one takes its time)
        jt_build "$JR/$short" normal "$1" || return
        sh $(jt_script ${short%%_*}) "$JR/$short" normal ${short%%_*} > "$JR/$short/term.out" 2>&1
    }
    jt_one() {          # KIND/PART or MUT
        case $1 in
            *.mut) jt_broken "$1" ;;
            *) [ ! -x "$JR/${1%/*}/jpterm-heap" ] \
                   || sh $(jt_script ${1#*/}) "$JR/${1%/*}" ${1%/*} ${1#*/} > "$JR/$1.out" 2>&1 ;;
        esac
    }
    # (they wait most of the time)
    [ "$JOBS" -gt 1 ] && at_once=4 || at_once=1
    in_turn $at_once "$JR/taken" jt_one \
        $(for part in $jt_parts; do echo normal/$part junk/$part check/$part; done) $JT/term-broken/*.mut
    for kind in normal junk check; do
        for part in $jt_parts; do
            nlines=0
            while IFS= read -r line; do
                case $line in
                    "pass "*) ok "${line#pass }"; nlines=$((nlines + 1)) ;;
                    "FAIL "*) bad "${line#FAIL }"; nlines=$((nlines + 1)) ;;
                    *) echo "$line" ;;
                esac
            done < "$JR/$kind/$part.out"
            [ $nlines -gt 0 ] || bad "jpterm ran its tests ($part, $kind build)" "$(tail -3 "$JR/$kind/$part.out")"
        done
    done
    for mut in $JT/term-broken/*.mut; do
        short=$(basename "$mut" .mut)
        read -r what < "$mut"
        if [ ! -s "$JR/$short/term.out" ]; then
            bad "jpterm's broken copy $short builds and runs" "$(head -4 "$JR/$short/build.out")"
        elif untested "broken copy of jpterm: ${what#\# }" "$JR/$short" "$JR/$short/term.out"; then :
        elif grep -q '^FAIL ' "$JR/$short/term.out"; then
            ok "broken copy of jpterm caught: ${what#\# } ($(grep -m1 '^FAIL ' "$JR/$short/term.out" | cut -c6-))"
        else
            bad "broken copy of jpterm not caught: ${what#\# }"
        fi
    done
fi
}       # section 32

# ----------------------------------------------------------------------
# 33. Stage 12: copy and paste in jpterm
# ----------------------------------------------------------------------
section_33() {

# tests/jpterm/clip.sh, with xclip, xsel and xterm for others, and
# tests/tools/clipside, which is not always a good one.
JC="$OUT/jpclip"
rm -rf "$JC"
mkdir -p "$JC"
JT=tests/jpterm
jc_missing=""
for tool in Xvfb xdotool xclip xsel xterm bash; do
    have $tool || jc_missing="$jc_missing $tool"
done
[ -f /usr/include/X11/Xlib.h ] || jc_missing="$jc_missing Xlib's headers"
jc_build() {        # DIR KIND [MUT]: jpterm, jptext, and jpterm-heap, which counts its memory
    mkdir -p "$1/heap"
    cp apps/jpterm/*.j10 $JT/jptext.j10 "$JC/xside" "$JC/clipside" tests/tools/selagree "$1/"
    [ -z "$3" ] || tests/tools/mutate "$3" "$1" 2> "$1/build.out" || return
    cp "$1"/*.j10 "$1/heap/"
    tests/tools/mutate $JT/heap.mut "$1/heap" 2> "$1/build.out" || return
    for p in jpterm jptext heap/jpterm; do
        jbuild $2 "$1/$p.j10" > "$1/build.out" 2>&1 || return
    done
    mv "$1/heap/jpterm" "$1/jpterm-heap"
}
if [ -n "$jc_missing" ]; then
    skip "copy and paste in jpterm, on X displays of its own (section 33)" \
        "${jc_missing# } (Debian and Ubuntu: apt install xvfb xdotool xclip xsel xterm libx11-dev)" $(count_of jpclip)
elif ! { gcc $FORTIFY -std=c99 -Wall -Wextra -O1 -o "$JC/xside" tests/tools/xside.c -lX11 \
         && gcc $FORTIFY -std=c99 -Wall -Wextra -O1 -o "$JC/clipside" tests/tools/clipside.c -lX11; } > "$JC/gcc.err" 2>&1; then
    bad "tests/tools/clipside.c builds" "$(head -5 "$JC/gcc.err")"
else
    jc_parts="rows same paste owners rules big"
    have tmux || skip "wrapped lines against tmux (section 33)" "tmux (Debian and Ubuntu: apt install tmux)" 3
    for kind in normal junk check; do
        jc_build "$JC/$kind" $kind || bad "jpterm and jptext build ($kind build)" "$(head -4 "$JC/$kind/build.out")"
    done
    jc_broken() {       # MUT: the part its name begins with
        short=$(basename "$1" .mut)
        broken_copy "$JC/$short"
        jc_build "$JC/$short" normal "$1" || return
        sh $JT/clip.sh "$JC/$short" normal ${short%%_*} > "$JC/$short/clip.out" 2>&1
    }
    jc_one() {          # KIND/PART or MUT
        case $1 in
            */big) ;;       # (after these)
            *.mut) jc_broken "$1" ;;
            *) [ ! -x "$JC/${1%/*}/jpterm-heap" ] \
                   || sh $JT/clip.sh "$JC/${1%/*}" ${1%/*} ${1#*/} > "$JC/$1.out" 2>&1 ;;
        esac
    }
    # (they wait most of the time; big is one at a time, as its screen takes 180 MB)
    [ "$JOBS" -gt 1 ] && at_once=5 || at_once=1
    in_turn $at_once "$JC/taken" jc_one \
        $(for part in $jc_parts; do echo normal/$part junk/$part check/$part; done) $JT/clip-broken/*.mut
    for kind in normal junk check; do
        [ ! -x "$JC/$kind/jpterm-heap" ] || sh $JT/clip.sh "$JC/$kind" $kind big > "$JC/$kind/big.out" 2>&1
        for part in $jc_parts; do
            nlines=0
            while IFS= read -r line; do
                case $line in
                    "pass "*) ok "${line#pass }"; nlines=$((nlines + 1)) ;;
                    "FAIL "*) bad "${line#FAIL }"; nlines=$((nlines + 1)) ;;
                    "skip "*) line=${line#skip }; skip "${line%% -- *}" "${line#* -- }"; nlines=$((nlines + 1)) ;;
                    *) echo "$line" ;;
                esac
            done < "$JC/$kind/$part.out"
            [ $nlines -gt 0 ] || bad "jpterm's clipboard ran its tests ($part, $kind build)" "$(tail -3 "$JC/$kind/$part.out")"
        done
    done
    for mut in $JT/clip-broken/*.mut; do
        short=$(basename "$mut" .mut)
        read -r what < "$mut"
        if [ ! -s "$JC/$short/clip.out" ]; then
            bad "the clipboard's broken copy $short builds and runs" "$(head -4 "$JC/$short/build.out")"
        elif untested "broken copy of the clipboard: ${what#\# }" "$JC/$short" "$JC/$short/clip.out"; then :
        elif grep -q '^FAIL ' "$JC/$short/clip.out"; then
            ok "broken copy of the clipboard caught: ${what#\# } ($(grep -m1 '^FAIL ' "$JC/$short/clip.out" | cut -c6-))"
        else
            bad "broken copy of the clipboard not caught: ${what#\# }"
        fi
    done
fi
}       # section 33

# ----------------------------------------------------------------------
# 34. Stage 12: the lines above the screen in jpterm
# ----------------------------------------------------------------------
section_34() {

# tests/jpterm/back.sh, whose parts without a window are tests/tools/ringagree
# against the two libraries and wrapagree against the screen, and with one xterm, and pictures of the window.
JB="$OUT/jpback"
rm -rf "$JB"
mkdir -p "$JB"
JT=tests/jpterm
jb_missing=""
for tool in Xvfb xdotool xterm bash; do
    have $tool || jb_missing="$jb_missing $tool"
done
[ -f /usr/include/X11/Xlib.h ] || jb_missing="$jb_missing Xlib's headers"
jb_build() {        # DIR KIND [MUT]: the program, jpterm-heap, which counts its memory, and the drivers
    mkdir -p "$1/heap"
    cp apps/jpterm/*.j10 $JT/jptext.j10 $JT/jpshow.j10 $JT/ringdrive.j10 "$JB/xside" "$JB/clipside" \
        tests/tools/ringagree tests/tools/wrapagree tests/tools/screenagree tests/tools/termscene tests/tools/fontpaint "$1/"
    [ -z "$3" ] || tests/tools/mutate "$3" "$1" 2> "$1/build.out" || return
    cp "$1"/*.j10 "$1/heap/"
    tests/tools/mutate $JT/heap.mut "$1/heap" 2> "$1/build.out" || return
    for p in jpterm jptext jpshow ringdrive heap/jpterm; do
        jbuild $2 "$1/$p.j10" > "$1/build.out" 2>&1 || return
    done
    mv "$1/heap/jpterm" "$1/jpterm-heap"
}
if [ -n "$jb_missing" ]; then
    skip "the lines above the screen in jpterm, on X displays of its own (section 34)" \
        "${jb_missing# } (Debian and Ubuntu: apt install xvfb xdotool xterm libx11-dev)" $(count_of jpback)
elif ! { gcc $FORTIFY -std=c99 -Wall -Wextra -O1 -o "$JB/xside" tests/tools/xside.c -lX11 \
         && gcc $FORTIFY -std=c99 -Wall -Wextra -O1 -o "$JB/clipside" tests/tools/clipside.c -lX11; } > "$JB/gcc.err" 2>&1; then
    bad "tests/tools/xside.c and clipside.c build" "$(head -5 "$JB/gcc.err")"
else
    jb_parts="store same wheel shows wraps sizes shells rules"
    have tmux || skip "all that was kept, and long lines at other widths, against tmux (section 34)" "tmux (Debian and Ubuntu: apt install tmux)" 6
    have fish || skip "jpterm's saved lines: the line one types on in fish (section 34)" "fish (Debian and Ubuntu: apt install fish)" 3
    for kind in normal junk check; do
        jb_build "$JB/$kind" $kind || bad "jpterm and its drivers build ($kind build)" "$(head -4 "$JB/$kind/build.out")"
    done
    jb_broken() {       # MUT: the part its name begins with
        short=$(basename "$1" .mut)
        broken_copy "$JB/$short"
        jb_build "$JB/$short" normal "$1" || return
        sh $JT/back.sh "$JB/$short" normal ${short%%_*} > "$JB/$short/back.out" 2>&1
    }
    jb_one() {          # KIND/PART or MUT
        case $1 in
            *.mut) jb_broken "$1" ;;
            *) [ ! -x "$JB/${1%/*}/jpterm-heap" ] \
                   || sh $JT/back.sh "$JB/${1%/*}" ${1%/*} ${1#*/} > "$JB/$1.out" 2>&1 ;;
        esac
    }
    # (they wait most of the time)
    [ "$JOBS" -gt 1 ] && at_once=5 || at_once=1
    in_turn $at_once "$JB/taken" jb_one \
        $(for part in $jb_parts; do echo normal/$part junk/$part check/$part; done) $JT/back-broken/*.mut
    for kind in normal junk check; do
        for part in $jb_parts; do
            nlines=0
            while IFS= read -r line; do
                case $line in
                    "pass "*) ok "${line#pass }"; nlines=$((nlines + 1)) ;;
                    "FAIL "*) bad "${line#FAIL }"; nlines=$((nlines + 1)) ;;
                    "skip "*) line=${line#skip }; skip "${line%% -- *}" "${line#* -- }"; nlines=$((nlines + 1)) ;;
                    *) echo "$line" ;;
                esac
            done < "$JB/$kind/$part.out"
            [ $nlines -gt 0 ] || bad "jpterm's saved lines ran their tests ($part, $kind build)" "$(tail -3 "$JB/$kind/$part.out")"
        done
    done
    for mut in $JT/back-broken/*.mut; do
        short=$(basename "$mut" .mut)
        read -r what < "$mut"
        if [ ! -s "$JB/$short/back.out" ]; then
            bad "the saved lines' broken copy $short builds and runs" "$(head -4 "$JB/$short/build.out")"
        elif untested "broken copy of the saved lines: ${what#\# }" "$JB/$short" "$JB/$short/back.out"; then :
        elif grep -q '^FAIL ' "$JB/$short/back.out"; then
            ok "broken copy of the saved lines caught: ${what#\# } ($(grep -m1 '^FAIL ' "$JB/$short/back.out" | cut -c6-))"
        else
            bad "broken copy of the saved lines not caught: ${what#\# }"
        fi
    done
fi
}       # section 34

# ------------------------------------------------------------------
# 35. The line map
# ------------------------------------------------------------------
section_35() {

# NAME.jplmap, beside every program, against objdump, nm, readelf, as and
# XXH64 in C (tests/mapcheck.sh).  What a build that fails leaves is in
# section 13.
map_programs=
[ $QUICK = 1 ] || map_programs=$(grep -l '^program ' tests/*.j10 docs/examples/*.j10 games/lightwall/*.j10 apps/mdedit/mdedit.j10)
sh tests/mapcheck.sh "$JP10_ABS" "$OUT/map" > "$OUT/map.out" 2>&1
[ -z "$map_programs" ] || sh tests/mapcheck.sh "$JP10_ABS" "$OUT/map-more" $map_programs > "$OUT/map-more.out" 2>&1
[ $QUICK = 1 ] || cat "$OUT/map-more.out" >> "$OUT/map.out"
# A name with a space and a \ in it.
mkdir -p "$OUT/map-odd"
cp tests/sum.j10 "$OUT/map-odd/s u\\m.j10"
sh tests/mapcheck.sh "$JP10_ABS" "$OUT/map-name" "$OUT/map-odd/s u\\m.j10" >> "$OUT/map.out" 2>&1
# The checker with mawk, Ubuntu's awk: it crashed on these two.
if have mawk; then
    mkdir -p "$OUT/mawk"
    ln -sf "$(command -v mawk)" "$OUT/mawk/awk"
    PATH="$PWD/$OUT/mawk:$PATH" sh tests/mapcheck.sh "$JP10_ABS" "$OUT/map-mawk" tests/map/sections.j10 tests/map/moves.j10 \
        | sed '/^pass\|^FAIL/s/$/, read with mawk/' >> "$OUT/map.out"
else
    skip "the line maps read with mawk" "mawk (Debian and Ubuntu: apt install mawk; Fedora: dnf install mawk)" 2
fi
maps=0
while IFS= read -r line; do
    case $line in
        "pass "*) ok "${line#pass }"; maps=$((maps + 1)) ;;
        "FAIL "*) bad "${line#FAIL }"; maps=$((maps + 1)) ;;
        "skip "*) line=${line#skip }; skip "${line%% -- *}" "${line#* -- }"; maps=$((maps + 1)) ;;
        *) echo "$line" ;;
    esac
done < "$OUT/map.out"
[ $maps -gt 0 ] || bad "tests/mapcheck.sh ran" "$(tail -3 "$OUT/map.out")"
}       # section 35

# ------------------------------------------------------------------
# 36. jp10 notes: what a program has and does not need
# ------------------------------------------------------------------
section_36() {

for each in "kinds:jp10 notes: every kind, in the order of the files and lines; and the notes on uses and changes are the warnings" \
            "count:the line after a build says how many notes there are, in all four builds, and nothing else says it" \
            "asm:check, build, run and asm end with one note on the asm blocks of the program and its own libraries, and none on lib/" \
            "mistakes:jp10 notes on what is wrong has the messages of jp10 check, and it writes and runs nothing" \
            "found:jp10 notes finds what docs/papers/notes.md names in jpterm, mdedit and lightwall, put back into a copy, and nothing else but functions not reached" \
            "safe:each use line and each name that is listed can be taken out, alone or all at once, in every program"; do
    part=${each%%:*}
    if sh tests/notescheck.sh "$JP10_ABS" "$OUT/notes/$part" $part "$JOBS" > "$OUT/notes.$part" 2>&1; then
        ok "${each#*:}"
    else
        bad "${each#*:}" "$(grep -v '^left out: ' "$OUT/notes.$part" | head -3 | cut -c1-400)"
    fi
done
if grep -q '^left out: ' "$OUT/notes.safe"; then
    skip "what jp10 notes lists, taken out of $(sed -n 's/^left out: //p' "$OUT/notes.safe" | tr '\n' ' ')" "the C libraries these programs use"
fi
}       # section 36

# ------------------------------------------------------------------
# 37. ask and asks, jp10 upgrade and jp10 asks
# ------------------------------------------------------------------
section_37() {

ask_parts="same:every system call but exit, by ask in every place it may stand, has the instructions 1.4 wrote for call, in all four builds
runs:a program that asks for files, a pipe, a child and a socket; and ask and asks are still names, in all four builds
newer:access, kill, setpgid, prctl, mkdir and unlinkat do what they say, and are refused as Linux refuses them, in all four builds
counter:perf_event_open gives a counter of the program itself, and is refused as Linux refuses it, in all four builds
names:a program and a library may name a function as any system call but exit, and ask still means the kernel
exit:call exit ends a program with C and one without, and ask exit is refused where C would lose what it holds
old:a system call without ask is refused, in a program and in a library, wherever it stands and from every command
lists:asks is complete, true and read as docs/papers/ask.md says, also through libraries, tests, asm blocks and callbacks
results:a result of ask that nothing reads on any path has a warning, and no other
circles:the asks of functions that call each other, and 60 random groups, have the warnings that their registers have
blocks:an asm block with a syscall and no asks is found; no library of lib/ is in the way; jp10 users and jp10 names
upgrade:jp10 upgrade changes what it must and nothing else, says so, and has nothing to do the second time
stops:jp10 upgrade leaves the old file or the new one, whole, stopped at any system call; and it stops for a mistake
order:jp10 upgrade gives the same files in any order, and names the library to upgrade first
report:jp10 asks lists what a program and a library may ask for, and says what it cannot see
project:the libraries of lib/, jpterm, lightwall, the docs and the tests, written the old way, are themselves again after jp10 upgrade
counts:jp10 asks has the numbers of the syscalls in the assembly, for every program without C"
echo "$ask_parts" | while IFS= read -r each; do
    part=${each%%:*}
    (sh tests/askcheck.sh "$JP10_ABS" "$OUT/ask/$part" $part > "$OUT/ask.$part" 2>&1; echo $? > "$OUT/ask.$part.status") &
    # as many at once as there are jobs
    n=$((${n:-0} + 1))
    [ $((n % JOBS)) != 0 ] || wait
    [ "$part" != counts ] || wait
done
while IFS= read -r each; do
    part=${each%%:*}
    if [ "$(cat "$OUT/ask.$part.status")" = 0 ] && grep -qx 'not allowed' "$OUT/ask.$part"; then
        skip "${each#*:}" "a Linux that lets this user count what its own programs do: 2 or less in /proc/sys/kernel/perf_event_paranoid, and no container that forbids it"
    elif [ "$(cat "$OUT/ask.$part.status")" = 0 ]; then
        ok "${each#*:}"
    else
        bad "${each#*:}" "$(head -4 "$OUT/ask.$part" | cut -c1-400)"
    fi
done <<END
$ask_parts
END
[ $ROOT_USER = no ] || skip "jp10 upgrade on a file and in a folder it cannot write to (section 37)" "$NEED_USER" 0
have strace || skip "jp10 upgrade and what a program asks for, seen from outside (section 37)" "strace (Debian and Ubuntu: apt install strace)" 3
}       # section 37

# ------------------------------------------------------------------
# 38. jp10 instructions: what jp10 knows of its words
# ------------------------------------------------------------------
section_38() {

for each in "format:jp10 instructions has the words of src/parse.c, each line in its form; a word too many gives the usage, and a full disk a message" \
            "programs:what it says of each instruction is what jp10 check takes and refuses, with every type and every jump after it" \
            "jumps:what it says of each jump is what the jump does, and its opposite and the one for the other sign are right" \
            "words:every word it says is kept is refused as a name, and the types, ask and asks are taken"; do
    part=${each%%:*}
    if sh tests/instrcheck.sh "$JP10_ABS" "$OUT/instructions/$part" $part "$JOBS" > "$OUT/instructions.$part" 2>&1; then
        ok "${each#*:}"
    else
        bad "${each#*:}" "$(head -3 "$OUT/instructions.$part" | cut -c1-400)"
    fi
done
[ -w /dev/full ] || skip "jp10 instructions on a full disk (section 38)" "/dev/full" 0
}       # section 38

# ----------------------------------------------------------------------
# 39. What jp10 build costs: tests/costs.sh, and more of it in section 12
# ----------------------------------------------------------------------
section_39() {

for what in memory instructions; do
    if [ "$JP10_GIVEN" != ./jp10 ]; then
        skip "the $what of jp10 build, against its limit (section 39)" "./jp10 as make builds it: the limits are its own"
    elif [ $what = instructions ] && ! sh tests/costs.sh perf; then
        skip "the instructions of jp10 build, against their limit (section 39)" "$NEED_PERF"
    else
        said=$(sh tests/costs.sh $what "$JP10_ABS" "$OUT/costs" 2>&1)
        case $? in
            0) ok "jp10 build stays under its limit of $what ($said)" ;;
            3) skip "the $what of jp10 build at 5% (section 39): $said" \
                    "the gcc and C library of tests/costs.limits, or its numbers measured here: sh tests/costs.sh limits" ;;
            *) bad "jp10 build stays under its limit of $what" "$said" ;;
        esac
    fi
done
}       # section 39

# ------------------------------------------------------------------
# The sections, one after another
# ------------------------------------------------------------------
sections_left=$SECTIONS
stopped=""
for section_next in $SECTIONS; do      # (a name that no section uses)
    sections_left=${sections_left#"$section_next"}
    sections_left=${sections_left# }
    section $section_next && continue
    [ "$JP10_GO_ON" = 1 ] && continue
    stopped=$section_next
    break
done

ls -la --time-style=+%s lib > "$OUT/lib.after"
if cmp -s "$OUT/lib.before" "$OUT/lib.after"; then
    ok "the tests wrote nothing into lib/"
else
    bad "the tests wrote nothing into lib/" "$(diff "$OUT/lib.before" "$OUT/lib.after")"
fi
# (not in tests/sabotage.sh, where many run at once with tools that fail)
if [ "$JP10_TMP_CHECK" != 0 ]; then
    left=$(sh tests/left-in-tmp.sh new "$OUT/tmp.before" "$TMPDIR" 2>&1)
    ours=$(printf '%s\n' "$left" | grep -v '^note: ')
    if [ -z "$ours" ]; then
        ok "the tests left nothing new in /tmp"
    else
        bad "the tests left nothing new in /tmp" "$(printf '%s\n' "$ours" | head -8)"
    fi
    printf '%s\n' "$left" | sed -n 's/^note: /note  new in \/tmp, and not known to be of this run: /p'
fi

echo
echo "$pass passed, $fail failed, $skipped skipped"
if [ "$(stopped_programs)" -gt 0 ]; then
    echo
    echo "Stopped at the time limit, each in a failure above: $(stopped_programs)"
    cat "$HUNG.all"
fi
if [ -n "$section_new" ]; then
    echo
    echo "tests/checks.count has fewer checks than were run, or files than there are: raise these lines"
    echo "(the $(q first second) number):$section_new"
fi
echo
if [ -n "$stopped" ]; then
    echo "Stopped after section $stopped, the first with a failure (JP10_GO_ON=1 goes on)."
    echo "These did not run: ${sections_left:-none}"
elif [ -n "$JP10_SECTIONS" ]; then
    echo "Only these sections ran (JP10_SECTIONS): $SECTIONS"
else
    echo "Every section ran."
fi
if [ $QUICK = 1 ]; then
    echo
    echo "This was the quick run (make check): small counts, and only the broken"
    echo "copies of what changed.  make test runs everything, before a push."
fi
if [ "$skipped" -gt 0 ]; then
    echo
    echo "Skipped, because something they need is not installed here (a skip is"
    echo "not a pass; JP10_NO_SKIP=1 makes each one a failure):$skip_list"
fi
[ "$fail" -eq 0 ]

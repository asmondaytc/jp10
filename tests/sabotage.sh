#!/bin/sh
# sabotage.sh - do the tests notice when their own tools do nothing?
#
#   make sabotage          every case
#   sh tests/sabotage.sh NAME...   those whose name begins with a NAME
#
# Each case is a copy of the project with one tool of the tests replaced by
# a script that fails (status 1), or by one that says nothing and ends with
# status 0; or with something else a test leans on broken.  The section that
# uses it runs there, in the quick run's sizes, and must give a FAIL line.
# A case that gives none is a hollow pass: "NOT NOTICED", and status 1.
#
# JP10_JOBS cases run at once (4 if not set).  Not part of make test: it is
# for when the tests themselves change.  A new tool gets a line in "cases".
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
cd "$(dirname "$0")/.." || exit 1
ROOT=$(pwd -P)
JOBS=${JP10_JOBS:-4}
# (on disk, as /tmp may be a RAM disk; what a run left that was stopped goes)
WORK=$ROOT/tests/out/sabotage
[ -d "$WORK" ] && chmod -R u+rwx "$WORK" 2> /dev/null
rm -rf "$WORK"
mkdir -p "$WORK/tmp" || exit 1
export TMPDIR="$WORK/tmp"
export JP10_TMP_CHECK=0          # many run at once: what is whose cannot be told
trap 'chmod -R u+rwx "$WORK" 2> /dev/null; rm -rf "$WORK"' EXIT
trap 'kill $(jobs -p) 2> /dev/null; exit 1' HUP INT TERM
[ -x ./jp10 ] || { echo "sabotage.sh: run make test first: there is no jp10"; exit 1; }

# SECTION  the tools and scripts it uses, under tests/
cases() {
    while read -r section files; do
        for f in $files; do
            for how in fails silent; do echo "$section $f $how"; done
        done
    done <<LIST
1 tools/bytes
2 tools/timelimit
4 tools/formcheck
5 tools/agree tools/decagree tools/cagree tools/layout tools/memagree tools/ptragree tools/divagree
9 tools/pathcheck
10 tools/contract
11 tools/argorder tools/argmix tools/jumpagree
12 tools/mutate tools/words
13 build-files.sh tools/noreap tools/nochld tools/mutate broken-fit.sh
16 tools/printagree tools/stragree
18 tools/doccheck tools/fontpaint tools/xside.c jpterm/typed.sh
19 tools/regsagree tools/pathcheck
20 tools/xwdpng tools/ptyrun editor/run.sh editor/x11.sh
21 tools/heapagree tools/ptyrun
22 tools/statsc tools/hdrcheck
23 tools/sortagree tools/strbufagree tools/hashagree tools/wideagree tools/bitopsagree tools/globagree tools/dupesfolder tools/mutate
23 tools/proctell process/compare.sh tools/stopat tools/errwords files/replace.sh dupes-scripts/make-folder.sh dupes-scripts/answer.sh public-list.sh
24 tools/learnagree tools/cgen
25 tools/hdrcheck tools/mutate tools/wallcheck tools/wallsee
25 sdl/tones.sh sdl/counts.sh sdl/x11.sh lightwall/x11.sh lightwall/play.sh
26 tools/mdagree tools/mdref tools/mdplaces tools/mutate
29 tools/gtksee.c tools/mutate tools/mdacts tools/mdlooks mdedit/x11.sh mdedit/window.sh mdedit/actions.sh
28 tools/mdpress tools/mdedits tools/mdsteps tools/mdlooks tools/utf8agree tools/mutate mdedit/files.sh
27 tools/hdrcheck tools/mutate tools/xwdpng tools/gtksee.c gtk/x11.sh
30 tools/fontpaint tools/xfake tools/xside.c tools/mutate jpterm/x11.sh jpterm/record-keys.sh jpterm/display.sh
31 tools/screenagree tools/mutate jpterm/sizes.sh
32 tools/screenagree tools/mutate tools/fontpaint tools/xfake tools/termscene tools/xside.c jpterm/term.sh jpterm/real.sh tools/ptyrun
LIST
    echo "3 gdb silent"             # a gdb that prints nothing
    echo "6 one-check hangs"        # one jp10 that never ends, and then all
    echo "6 every-check hangs"
    echo "6 eight-seconds used"     # jp10 takes 8 s for 18 loops: too much, but not for the build of make sanitize
    echo "6 four-checks go-on"      # four that never end, with JP10_GO_ON=1: the next section still runs
    echo "7 subshell hangs"         # one that never ends, in a subshell, whose failures are not counted
    echo "13 tools/nochld only-starts" # the program is started, but CHLD is not ignored
    echo "13 seed other-lack"       # with jp10-seed a check is said to be missing that is not on its list
    echo "13 sanitize no-folder"    # make sanitize, where no folder is made for the scripts that set the limit
    echo "19 sanitize cut-short"    # make sanitize, where the lines of self/check.j10 after the 5,000th are not read
    echo "19 sanitize memory-error"  # or a copy of self/guard.j10 has a memory error, which looks like accepted
    echo "19 late-lines unseen"      # the answers for the lines after the 5,000th are not looked up
    echo "36 later-report unseen"       # or there are reports in section 2, and in section 36 after it
    echo "19 sanitize one-line-less"    # or jp10 regs says a line less of tests/gtk/gtkshow.j10
    echo "13 seed one-less"         # or one is not run, and nothing is said
    echo "13 broken-copy fewer"     # one broken copy of the translator less, of all there are
    echo "12 broken-copies fewer"   # and one less than checks.count has, where they are tried
    # Each of these goes on for 5 minutes.  The limit in the script (QUIET_TURNS, UPGRADE_ROUNDS) is
    # reached well before, and only its words count: tests/tools/timelimit may stop a program too
    echo "29 mdedit/actions.sh never-quiet" # the editor always has something to do
    echo "32 jpterm/term.sh never-quiet"    # jpterm never stops drawing
    echo "37 upgrade never-done"            # jp10 upgrade always says that it changed something
    echo "12 copy missing"          # a file every broken copy's checks read
    for n in 1 21 22; do
        echo "$n junk-build fails"  # the program of the build before is there
    done
    for n in 1 8; do
        echo "$n stderr unsaid"     # what a program writes to standard error is not what its file says
    done
}

one_case() {    # N SECTION WHAT HOW
    d=$WORK/$1
    mkdir "$d"
    tar -cf - --exclude=./.git --exclude=./tests/out --exclude=./jp10 --exclude=./jp10-seed --exclude=./self/check --exclude=./self/scratch --exclude=./.jp10-folder . | (cd "$d" && tar -xf -)
    cd "$d" || return
    make jp10 > /dev/null 2>&1
    jp10=./jp10
    by= unmade=             # words the failure must have; why the fault could not be made
    sections=$2 stops=      # with STOPS: so many are reported, and every section ran
    case "$3 $4" in
        "gdb silent")
            mkdir bin
            printf '#!/bin/sh\nexit 0\n' > bin/gdb
            chmod +x bin/gdb
            PATH=$d/bin:$PATH ;;
        "copy missing")
            rm tests/items.j10 ;;
        "broken-copy fewer")
            by="the broken copies that can be made: "
            rm "$(ls tests/mutants/*.mut | head -1)" ;;
        "broken-copies fewer")      # (one of the two that are left below)
            by="the broken copies: 1, and tests/checks.count has 2" ;;
        "junk-build fails")
            printf '#!/bin/sh\n# %s/lib/syscalls.j10\n[ "$JP10_TEST_BUILD" = 1 ] && [ "$1" = build ] && exit 1\nexec %s/jp10 "$@"\n' "$d" "$d" > jp10-junk
            chmod +x jp10-junk
            jp10=./jp10-junk ;;
        "stderr unsaid")
            by="to standard error"
            tr a b < tests/printbytes.stderr > stderr.wrong
            if [ ! -s stderr.wrong ] || cmp -s stderr.wrong tests/printbytes.stderr; then
                unmade="tests/printbytes.stderr has no a that could be changed"
            fi
            mv stderr.wrong tests/printbytes.stderr ;;
        *"-check hangs")        # stopped after 5 s here
            only=
            [ "$3" = every-check ] || only=tests/errors/check_via_rsp.j10
            printf '#!/bin/sh\n# %s/lib/syscalls.j10\ncase "$1 $2" in "check %s"*) while :; do :; done ;; esac\nexec %s/jp10 "$@"\n' "$d" "$only" "$d" > jp10-hangs
            chmod +x jp10-hangs
            jp10=./jp10-hangs
            export JP10_TIME_LIMIT=5 ;;
        "eight-seconds used")   # (in this process itself, as the limit is for each one)
            printf '#!/bin/sh\n# %s/lib/syscalls.j10\n[ "$1 $2" != "check tests/loops18.j10" ] || { i=0; while [ $i -lt 6500000 ]; do i=$((i + 1)); done; }\nexec %s/jp10 "$@"\n' "$d" "$d" > jp10-slow
            chmod +x jp10-slow
            jp10=./jp10-slow by="18 loops in each other: jp10 check took more than 2 s of the processor" ;;
        "four-checks go-on"|"subshell hangs")   # stopped after 20 s here: some checks of section 6 take over 5
            if [ "$3" = four-checks ]; then
                sections="6 7" stops=4
                grep -q 'JP10_GO_ON=1 .*sh tests/run_tests.sh$' Makefile || unmade="make sanitize does not set JP10_GO_ON=1"
            else
                stops=1 by="every program in its subshells ended"
                sed -i 's|^section_7() {$|&\n($JP10 check hang.j10; bad "one in a subshell")|' tests/run_tests.sh
                grep -q '^(\$JP10 check hang.j10; ' tests/run_tests.sh || unmade="tests/run_tests.sh has no section_7"
            fi
            set -- "$@" $(ls tests/errors/*.j10 | head -4)
            printf '#!/bin/sh\n# %s/lib/syscalls.j10\ncase "$1 $2" in "check hang.j10"|"check %s"|"check %s"|"check %s"|"check %s") while :; do :; done ;; esac\nexec %s/jp10 "$@"\n' \
                "$d" "$5" "$6" "$7" "$8" "$d" > jp10-hangs
            chmod +x jp10-hangs
            jp10=./jp10-hangs
            export JP10_TIME_LIMIT=20 JP10_GO_ON=1 ;;
        "seed other-lack")
            jp10=./jp10-seed by="not on the list of those that jp10-seed cannot run"
            sed -i 's/echo "none jp10 time with CHLD ignored"/echo "none jp10 users with CHLD ignored"/' tests/build-files.sh
            grep -q 'echo "none jp10 users with CHLD ignored"' tests/build-files.sh || unmade="tests/build-files.sh has no such line" ;;
        "sanitize no-folder")   # (the name is what run_tests.sh goes by; one with sanitizers takes minutes)
            cp jp10-seed jp10-sanitize
            jp10=./jp10-sanitize by="and 2 GB for each translator"
            [ "$(grep -c '^mkdir -p "$OUT/bin"' tests/run_tests.sh)" = 1 ] || unmade="tests/run_tests.sh has not one line that makes tests/out/bin"
            sed -i '/^mkdir -p "$OUT\/bin"/d' tests/run_tests.sh ;;
        "sanitize cut-short")
            cp jp10-seed jp10-sanitize
            jp10=./jp10-sanitize by="self/check.j10: 5000 lines were read"
            sed -i 's/while (getline(/while (nlines < 5000 \&\& getline(/; s/if (ferror(f) || !feof(f))/if (ferror(f))/' tests/tools/regsagree.c
            [ "$(grep -c 'nlines < 5000 && getline(\|if (ferror(f)) {' tests/tools/regsagree.c)" = 2 ] \
                && rm -f tests/tools/regsagree && make -s tests/tools/regsagree > /dev/null 2>&1 || unmade="tests/tools/regsagree.c does not read lines as it did" ;;
        "late-lines unseen")
            jp10=./jp10-seed by="the comparison reaches the end of a file"
            sed -i 's/line <= nlines && where\[line\]/line <= 5000 \&\& where[line]/' tests/tools/regsagree.c
            grep -q 'line <= 5000 && where' tests/tools/regsagree.c \
                && rm -f tests/tools/regsagree && make -s tests/tools/regsagree > /dev/null 2>&1 || unmade="tests/tools/regsagree.c does not find the lines as it did" ;;
        "sanitize memory-error")
            printf '#!/bin/sh\n# %s/lib/syscalls.j10\n[ "$1 $2 $3" != "regs --probes self/guard.j10" ] || { log=${ASAN_OPTIONS##*log_path=}; echo "1: ERROR: AddressSanitizer: put in" > "${log%%%%:*}.$$"; }\nexec %s/jp10-seed "$@"\n' "$d" "$d" > jp10-sanitize
            chmod +x jp10-sanitize
            jp10=./jp10-sanitize by="1: ERROR: AddressSanitizer: put in" ;;
        "later-report unseen")
            sections="2 36"
            printf '#!/bin/sh\n# %s/lib/syscalls.j10\n[ "$1" != run ] && [ "$1" != names ] || { log=${ASAN_OPTIONS##*log_path=}; echo "1: ERROR: AddressSanitizer: put in" > "${log%%%%:*}.$$"; }\nexec %s/jp10-seed "$@"\n' "$d" "$d" > jp10-sanitize
            chmod +x jp10-sanitize
            jp10=./jp10-sanitize by="section 36: no sanitizer reports anything"
            export JP10_GO_ON=1 ;;      # as make sanitize has it
        "sanitize one-line-less")
            printf '#!/bin/sh\n# %s/lib/syscalls.j10\n[ "$*" = "regs tests/gtk/gtkshow.j10" ] && { %s/jp10-seed "$@" | sed "\$d"; exit; }\nexec %s/jp10-seed "$@"\n' "$d" "$d" "$d" > jp10-sanitize
            chmod +x jp10-sanitize
            jp10=./jp10-sanitize by="says something else than the normal build" ;;
        "seed one-less")
            jp10=./jp10-seed by="section 13 ran all of its checks"
            [ "$(grep -c '^unheard 0 users ' tests/build-files.sh)" = 1 ] || unmade="tests/build-files.sh has not one line for users"
            sed -i '/^unheard 0 users /d' tests/build-files.sh ;;
        *" only-starts")
            by="starts a program with CHLD ignored"
            rm -f "tests/$3"; printf '#!/bin/sh\nexec "$@"\n' > "tests/$3"; chmod +x "tests/$3" ;;
        *" never-quiet")        # what it looks at is new each time, and after 5 minutes right again
            case $3 in
                jpterm/*) looks=lines by="it stops drawing when nothing comes" ;;
                *) looks=ticks by="it rests when it has nothing to do" ;;
            esac
            cat > never <<END
$looks() {
    [ -f "\$W/began" ] || date +%s > "\$W/began"
    if [ \$((\$(date +%s) - \$(cat "\$W/began"))) -lt 300 ]; then date +%s%N; else really_$looks; fi
}
END
            sed -i -e "s/^$looks() {/really_$looks() {/" -e "/^really_$looks() {.*}\$/r never" "tests/$3"
            [ "$(grep -c "^$looks() {\$" "tests/$3")" = 1 ] && [ "$(grep -c "^really_$looks() {" "tests/$3")" = 1 ] \
                || unmade="tests/$3 has not one line with $looks() { ... }"
            # (each waits until the limit, and has one job, so one or two broken copies are enough; the section has fewer checks then)
            case $3 in
                jpterm/*)
                    ls tests/jpterm/term-broken/*.mut | grep -v /talk_arrows | xargs rm -f
                    sed -i "s/^32 .*/32 112 112/" tests/checks.count
                    [ -f tests/jpterm/term-broken/talk_arrows.mut ] || unmade="there is no broken copy talk_arrows" ;;
                *)
                    ls tests/mdedit/broken_window/*.mut tests/mdedit/broken_actions/*.mut | grep -v -e /two_keys -e /cost_all | xargs rm -f
                    sed -i "s/^29 .*/29 107 107/" tests/checks.count
                    [ -f tests/mdedit/broken_window/two_keys.mut ] && [ -f tests/mdedit/broken_actions/cost_all.mut ] \
                        || unmade="there is no broken copy two_keys or cost_all" ;;
            esac ;;
        *" never-done")         # in the part project alone, and after 5 minutes right again
            by="jp10 upgrade still changes something"
            cat > jp10-again <<END
#!/bin/sh
# $d/lib/syscalls.j10
"$d/jp10" "\$@"
status=\$?
case "\$1 \$PWD" in "upgrade "*/ask/project/w)
    [ -f "$d/began" ] || date +%s > "$d/began"
    [ \$((\$(date +%s) - \$(cat "$d/began"))) -ge 300 ] || echo "changed again" ;;
esac
exit \$status
END
            chmod +x jp10-again
            jp10=./jp10-again ;;
        *" fails")  rm -f "tests/$3"; printf '#!/bin/sh\necho poisoned >&2\nexit 1\n' > "tests/$3"; chmod +x "tests/$3" ;;
        *" silent") rm -f "tests/$3"; printf '#!/bin/sh\nexit 0\n' > "tests/$3"; chmod +x "tests/$3" ;;
    esac
    if [ "$2" = 12 ]; then      # two broken copies are enough
        ls tests/mutants/*.mut | sed '1,2d' | xargs rm -f
        sed -i 's/^broken-copies .*/broken-copies 2 2/' tests/checks.count
        [ "$3" != broken-copies ] || rm "$(ls tests/mutants/*.mut | head -1)"
    fi
    JP10=$jp10 JP10_QUICK=1 JP10_JOBS=1 JP10_SECTIONS=$sections sh tests/run_tests.sh > log 2>&1
    status=$?
    [ "$4" != never-done ] || [ -f began ] || unmade="the part project did not ask for jp10 upgrade"
    n=$(grep -ac '^FAIL  ' log)
    if [ -n "$unmade" ]; then
        echo "NOT NOTICED  section $2, $3 $4: the fault was not made: $unmade"
    elif [ -n "$by" ] && ! grep -aA3 '^FAIL  ' log | grep -q "$by"; then
        echo "NOT NOTICED  section $2, $3 $4: no failure says \"$by\"; $n FAIL, first: $(grep -am1 '^FAIL  ' log | cut -c7-110)"
    elif [ -n "$stops" ] && ! { grep -aqx "Stopped at the time limit, each in a failure above: $stops" log \
            && grep -aqxF "Only these sections ran (JP10_SECTIONS): $sections" log; }; then
        echo "NOT NOTICED  section $2, $3 $4: not $stops stopped and sections $sections run: $(grep -a -A6 -e ' passed, ' log | tr '\n' ' ')"
    elif [ "$n" -gt 0 ] && [ $status != 0 ]; then
        echo "noticed      section $2, $3 $4: $n FAIL, first: $(grep -am1 '^FAIL  ' log | cut -c7-110)"
    elif grep -aq '^skip  ' log; then      # what uses it may not have run
        echo "cannot tell  section $2, $3 $4: $(grep -am1 '^skip  ' log | cut -c7-160)"
    else
        echo "NOT NOTICED  section $2, $3 $4: status $status, $(grep -a ' passed, ' log)"
    fi > "$WORK/$1.said"
    cd "$ROOT" || return
    chmod -R u+rwx "$d" 2> /dev/null
    rm -rf "$d"
}

cases > "$WORK/list"
if [ $# -gt 0 ]; then
    for name in "$@"; do
        awk -v n="$name" 'index($2, n) == 1 || $1 == n { print; some = 1 } END { exit !some }' "$WORK/list" \
            || { echo "sabotage.sh: no case has a name that begins with $name" >&2; exit 1; }
    done > "$WORK/some"
    mv "$WORK/some" "$WORK/list"
fi
total=$(wc -l < "$WORK/list")
j=1
while [ $j -le "$JOBS" ]; do
    (
        k=0
        while read -r section what how; do
            k=$((k + 1))
            mkdir "$WORK/$k.taken" 2> /dev/null || continue
            (one_case $k "$section" "$what" "$how" < /dev/null)     # (what one exports is not there in the next)
            cat "$WORK/$k.said"
        done < "$WORK/list"
    ) &
    j=$((j + 1))
done
wait
missed=$(cat "$WORK"/*.said | grep -c '^NOT NOTICED')
echo "$total cases, $missed not noticed"
[ "$missed" = 0 ]

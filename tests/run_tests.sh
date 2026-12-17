#!/bin/sh
#
# run_tests.sh - every test of stage 1.  "make test" runs it from the
# project folder.  Besides jp10 and gdb it uses only sh, cmp, diff, grep
# and the basic file commands cat, cp, rm and mkdir.
#
#   1. Programs that run: output and exit status
#   2. jp10 run and jp10 asm
#   3. gdb stops on the source lines of hello.j10 and sum.j10
#   4. Each kind of line becomes the assembly chapter 4 says
#   5. Agreement with C: programs written by tests/tools/agree
#   6. One failing program per error: the line and the message
#   7. Warnings: printed, and the program still builds
#   8. Errors from the jp10 command itself

JP10=${JP10:-./jp10}   # "make sanitize" runs the tests with another build
OUT=tests/out
pass=0
fail=0

rm -rf "$OUT"
mkdir -p "$OUT"

ok() {
    pass=$((pass + 1))
    echo "pass  $1"
}

bad() {
    fail=$((fail + 1))
    echo "FAIL  $1"
    shift
    for line in "$@"; do
        echo "      $line"
    done
}

# ------------------------------------------------------------------
# 1. Programs that run
# ------------------------------------------------------------------

# run_program NAME STATUS: build tests/NAME.j10, run it, and compare its
# output with tests/NAME.expected, byte for byte.
run_program() {
    name=$1
    want=$2

    if ! $JP10 build "tests/$name.j10" 2> "$OUT/$name.err"; then
        bad "$name builds" "$(cat "$OUT/$name.err")"
        return
    fi
    "./tests/$name" > "$OUT/$name.out"
    status=$?
    if [ "$status" -ne "$want" ]; then
        bad "$name exits with $want" "it exited with $status"
    elif ! cmp -s "$OUT/$name.out" "tests/$name.expected"; then
        bad "$name prints the expected bytes" "$(diff "tests/$name.expected" "$OUT/$name.out")"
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

# ------------------------------------------------------------------
# 2. jp10 run and jp10 asm
# ------------------------------------------------------------------

$JP10 run tests/hello.j10 > "$OUT/run.out"
status=$?
if [ "$status" -eq 0 ] && cmp -s "$OUT/run.out" tests/hello.expected; then
    ok "jp10 run prints Hello World and passes on status 0"
else
    bad "jp10 run" "status $status, output: $(cat "$OUT/run.out")"
fi

$JP10 run tests/text.j10 > /dev/null
status=$?
if [ "$status" -eq 7 ]; then
    ok "jp10 run passes on the program's exit status"
else
    bad "jp10 run passes on the program's exit status" "wanted 7, got $status"
fi

$JP10 asm tests/hello.j10 > "$OUT/hello.asm"
if cmp -s "$OUT/hello.asm" tests/hello.asm.expected; then
    ok "jp10 asm shows hello as expected"
else
    bad "jp10 asm shows hello as expected" "$(diff tests/hello.asm.expected "$OUT/hello.asm")"
fi

# ------------------------------------------------------------------
# 3. gdb
# ------------------------------------------------------------------

# -nx: ignore any personal .gdbinit, so the test sees plain gdb.
gdb -q -nx -batch -x tests/hello.gdb tests/hello > "$OUT/gdb.out" 2>&1

# gdb_shows TEXT DESCRIPTION: the gdb session printed this line.
gdb_shows() {
    if grep -qF -- "$1" "$OUT/gdb.out"; then
        ok "gdb: $2"
    else
        bad "gdb: $2" "expected to see: $1" "gdb printed:" "$(cat "$OUT/gdb.out")"
    fi
}

tab=$(printf '\t')
gdb_shows "Breakpoint 1, start () at tests/hello.j10:8" "the breakpoint stops on the write line"
gdb_shows "8${tab}    call write(1, \"Hello World\\n\")" "it shows the write line of the source"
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
if $JP10 build tests/steps.j10 2> "$OUT/steps.err"; then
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

# ------------------------------------------------------------------
# 4. Each kind of line becomes the assembly chapter 4 says
# ------------------------------------------------------------------

# The lines of tests/forms/*.j10 carry the expected assembly in #=
# comments, written by hand from the tables of chapter 4.
for src in tests/forms/*.j10; do
    short=${src#tests/}
    if ! $JP10 asm "$src" > "$OUT/forms.lst" 2> "$OUT/forms.err"; then
        bad "$short" "$(cat "$OUT/forms.err")"
    elif tests/tools/formcheck "$src" "$OUT/forms.lst" > "$OUT/forms.out"; then
        ok "$short: every marked line as chapter 4 says"
    else
        bad "$short" "$(cat "$OUT/forms.out")"
    fi
done

# ------------------------------------------------------------------
# 5. Agreement with C
# ------------------------------------------------------------------

# tests/tools/agree writes the programs and works out every answer in C;
# each program exits with the number of the first case that disagrees.
mkdir -p "$OUT/agree"
if ! programs=$(tests/tools/agree "$OUT/agree" 2> "$OUT/agree.err"); then
    bad "the agreement programs are written" "$(cat "$OUT/agree.err")"
    programs=0
fi
agree_fail=0
cases=0
i=1
while [ "$i" -le "$programs" ]; do
    src="$OUT/agree/agree$i.j10"
    while read -r line; do cases=$((cases + 1)); done < "$OUT/agree/agree$i.cases"
    if ! $JP10 build "$src" 2> "$OUT/agree.err"; then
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
if [ "$agree_fail" -eq 0 ] && [ "$programs" -gt 0 ]; then
    ok "agreement with C: $cases cases in $programs programs"
fi

# ------------------------------------------------------------------
# 6. One failing program per error
# ------------------------------------------------------------------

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
$JP10 build tests/errors/check_no_exit.j10 2> /dev/null
if [ -e tests/errors/check_no_exit ] || [ -e tests/errors/check_no_exit.s ] \
   || [ -e tests/errors/check_no_exit.o ]; then
    bad "a failed build writes no files"
else
    ok "a failed build writes no files"
fi

# ------------------------------------------------------------------
# 7. Warnings: printed, and the program still builds
# ------------------------------------------------------------------

for src in tests/warnings/*.j10; do
    name=${src%.j10}
    short=${name#tests/warnings/}
    $JP10 check "$src" > "$OUT/stdout" 2> "$OUT/stderr"
    status=$?
    if [ "$status" -ne 0 ]; then
        bad "warning $short" "jp10 check exited with $status, not 0"
    elif ! cmp -s "$OUT/stderr" "$name.expected"; then
        bad "warning $short" "$(diff "$name.expected" "$OUT/stderr")"
    elif ! $JP10 build "$src" 2> "$OUT/stderr" || [ ! -x "$name" ]; then
        bad "warning $short" "the program was not built"
    elif ! cmp -s "$OUT/stderr" "$name.expected"; then
        bad "warning $short" "jp10 build did not print the warning"
    else
        read -r first < "$name.expected"
        ok "warning $short: ${first#* warning: }, and it still builds"
    fi
    rm -f "$name"
done

# ------------------------------------------------------------------
# 8. Errors from the jp10 command itself
# ------------------------------------------------------------------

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

command_error "a file that does not end in .j10" 1 \
"jp10: error: tests/hello.expected does not end in .j10
    JP10 source files end in .j10." \
    -- $JP10 check tests/hello.expected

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

command_error "an unknown command" 2 \
"usage: jp10 build FILE   translate, assemble and link
       jp10 run FILE     build, then run
       jp10 asm FILE     show each source line with its assembly
       jp10 check FILE   report mistakes without building" \
    -- $JP10 compile tests/hello.j10

# ------------------------------------------------------------------

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

#!/bin/sh
# How jp10 learn starts gcc, objdump and jp10 check, for sections 12 and 24 of
# tests/run_tests.sh.
#
#   sh tests/learnstart.sh JP10 FOLDER PART
#
# JP10 is the jp10-seed to test, with its whole path, and FOLDER a scratch folder.
# Nothing is printed and the status is 0 when PART is right; else what is wrong.
#
#   long      a TMPDIR and gcc options of thousands of bytes: no command is cut
#   missing   no gcc, and one that may not be run
#   refused   Linux refuses the process, for each command that learn starts.  Not as
#             root, whom the limit does not hold.
[ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ] || { echo "usage: sh tests/learnstart.sh JP10 FOLDER PART" >&2; exit 2; }
export SHELL=/bin/sh LC_ALL=C
jp10=$1 part=$3
rm -rf "$2"
mkdir -p "$2/tmp" || exit 2
out=$(cd "$2" && pwd)
export TMPDIR="$out/tmp"

wrong() { echo "$*"; exit 1; }

# fails WHAT TOOL REASON COMMAND...: the message and nothing else, status 1, no folder left
fails() {
    what=$1
    printf 'jp10: error: jp10 learn: %s could not be started\n    %s\n' "$2" "$3" > "$out/want"
    shift 3
    "$@" > "$out/said" 2> "$out/err"
    status=$?
    [ $status = 1 ] || wrong "$what: status $status"
    [ ! -s "$out/said" ] || wrong "$what: it printed $(head -1 "$out/said")"
    cmp -s "$out/want" "$out/err" || wrong "$what: it said $(head -2 "$out/err" | tr '\n' ' ')"
    [ -z "$(ls -A "$TMPDIR")" ] || wrong "$what: it left $(ls -A "$TMPDIR")"
}

long() {
    "$jp10" learn learn/pairs.c > "$out/short" 2> "$out/err" || wrong "learn/pairs.c: status $?"
    word=$(printf '%0200d' 0)
    # 1,000 bytes were too long for one of the names, and 2,000 for a command
    for times in 5 10 15; do
        folder=$out/long i=0
        while [ $i -lt $times ]; do folder=$folder/$word i=$((i + 1)); done
        mkdir -p "$folder" || exit 2
        TMPDIR=$folder "$jp10" learn learn/pairs.c > "$out/said" 2> "$out/err" \
            || wrong "a TMPDIR of ${#folder} bytes: $(head -1 "$out/err")"
        cmp -s "$out/short" "$out/said" || wrong "a TMPDIR of ${#folder} bytes: other text"
        [ -z "$(ls -A "$folder")" ] || wrong "a TMPDIR of ${#folder} bytes: it left $(ls -A "$folder")"
    done
    # The last option decides, so it has to arrive.  Line 3 has the options.
    set --
    while [ $# -lt 600 ]; do set -- "$@" "-DN$#=$word"; done
    "$jp10" learn learn/pairs.c -- "$@" -include "$out/last.h" > "$out/said" 2> "$out/err" \
        && wrong "the last of 600 options did not reach gcc"
    grep -q 'last\.h' "$out/err" || wrong "600 options: $(head -c 300 "$out/err")"
    echo > "$out/last.h"
    "$jp10" learn learn/pairs.c -- "$@" -include "$out/last.h" > "$out/said" 2> "$out/err" \
        || wrong "600 options: $(head -c 300 "$out/err")"
    sed 3d "$out/short" > "$out/short3"
    sed 3d "$out/said" | cmp -s - "$out/short3" || wrong "600 options: other text"
    # More than Linux takes as one word
    "$jp10" learn learn/pairs.c -- "$@" "$@" > "$out/said" 2> "$out/err"
    status=$?
    printf 'jp10: error: jp10 learn: the gcc options are too long\n    Give fewer, or shorter ones.\n' > "$out/want"
    [ $status = 1 ] && cmp -s "$out/want" "$out/err" || wrong "1,200 options: status $status, $(head -c 300 "$out/err")"
}

missing() {
    mkdir "$out/none" "$out/locked"
    echo 'exit 0' > "$out/locked/gcc"
    fails "no gcc" gcc "Is gcc installed?" env PATH="$out/none" "$jp10" learn learn/count.c
    fails "a gcc that may not be run" gcc "Is gcc installed?" env PATH="$out/locked" "$jp10" learn learn/count.c
}

# A gcc and an objdump that do their work, and then take from learn the right to start
# another process, when their first word is $LAST.
refused() {
    no="Linux refused to start a process. Try it again."
    fails "the limit from the start" gcc "$no" prlimit --nproc=1:1 "$jp10" learn learn/count.c
    mkdir "$out/bin"
    for tool in gcc objdump; do
        cat > "$out/bin/$tool" << END
#!/bin/sh
$(command -v $tool) "\$@" || exit
[ "\$1" != "\$LAST" ] || prlimit --pid \$PPID --nproc=1:1
END
    done
    chmod +x "$out/bin/gcc" "$out/bin/objdump"
    PATH=$out/bin:$PATH
    LAST=nothing "$jp10" learn learn/count.c > "$out/said" 2> "$out/err" && [ -s "$out/said" ] \
        || wrong "without a limit: $(head -1 "$out/err")"
    for last in -c --dwarf=info --dwarf=loc -d -s; do
        fails "refused after $last" objdump "$no" env LAST=$last "$jp10" learn learn/count.c
    done
    fails "refused after the last objdump" "jp10 check" "$no" env LAST=--dwarf=decodedline "$jp10" learn learn/count.c
}

case $part in
    long|missing|refused) $part ;;
    *) echo "learnstart.sh: no part $part" >&2; exit 2 ;;
esac

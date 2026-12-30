#!/bin/sh
# self/otest.sh - the small things self/check did with C before, against C itself.
#
#   sh self/otest.sh [TRANSLATOR]
#
# number_of against atoi, env_text against getenv, what jp10 users says when a file
# cannot be read against ./jp10-seed, which has strerror, and the names of new files and
# folders: a name that is there is never taken.  The paper is docs/papers/drop-c.md, "The small ones".
# self/broken.sh gives a TRANSLATOR to try.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch"
tr=$PWD/${1:-self/check}
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
unset JP10_TEST_BUILD
t=$(mktemp -d "$TMPDIR/o.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
export TMPDIR="$t"
fail=0
n=0
. self/skip.sh
is() {      # WHAT WANT GOT
    n=$((n + 1))
    [ "$2" != "$3" ] || return 0
    fail=$((fail + 1))
    printf 'FAIL %s\n    wanted: %s\n    got:    %s\n' "$1" "$2" "$3"
    [ -z "${DTEST_FIRST:-}" ] || exit 1
}

# ---- the functions themselves, in a small program beside a copy of the libraries ----
mkdir "$t/p" "$t/w"
cp "$(dirname "$tr")"/*.j10 "$t/p/"
cat > "$t/p/small.j10" << 'END'
# small numbers < FILE        number_of each text, each with its zero byte
# small env NAME ...          what env_text gives for each
program small
use heap
use hash
use files
use strbuf
use strings
use print
use scan
use findlib
use where
use instr
use ptree
use drive
use guard

buffers
    room : u8[4000000]

functions
    start(r14 argc: i64, r15 argv: **u8)

code
function start {
    regs  rbx at   : i64
          r12 size : i64
          rbp k    : i64
          rax got  : i64
          rax num  : i32
          rax value : *u8
          rdi one  : reads *u8
          rsi into : *u8

    call keep_environment(argc, argv)
    if argc = 2 {
        mov 0, size
        loop {
            lea room[size], into
            mov ask read(0, into, 65536), got
            cmp 0, got
            jle break
            add got, size
        }
        mov 0, at
        loop {
            cmp size, at
            jge break
            lea room[at], one
            mov number_of(one), num
            call print_i64(num)
            call print_text("\n")
            loop {
                inc at
                cmp 0, room[at - 1]
            } jne
        }
    } else {
        mov 2, k
        loop {
            cmp argc, k
            jge break
            mov env_text(argv[k]), value
            if value = 0 {
                call print("none\n")
            } else {
                call print("[", value, "]\n")
            }
            inc k
        }
    }
    call print_end()
    call exit(0)
}
END
cat > "$t/ref.c" << 'END'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static unsigned long long seed = 20261226;

static unsigned pick(unsigned n)
{
    seed = seed * 6364136223846793005ULL + 1442695040888963407ULL;
    return (unsigned)(seed >> 33) % n;
}

static const char *edges[] = {
    "", " ", "0", "-0", "+0", "-", "+", "+-1", "-+1", "--1", "- 1", "+ 1", "1", "-1", "+1",
    "\t\n\v\f\r 7", "\b7", "\0167", "\0377", "\2407", "/9", ":9", "7/", "7:", "12abc", "0x10", "1e3", "007",
    "2147483647", "2147483648", "-2147483648", "-2147483649", "4294967295", "4294967296",
    "4294967297", "-4294967297", "922337203685477580", "9223372036854775799",
    "9223372036854775800", "9223372036854775806", "9223372036854775807",
    "9223372036854775808", "9223372036854775809", "-9223372036854775807",
    "-9223372036854775808", "-9223372036854775809", "9223372036854775810",
    "-9223372036854775810", "18446744073709551615", "18446744073709551616",
    "18446744073709551617", "-18446744073709551617", "99999999999999999999999999999",
    "-99999999999999999999999999999", "92233720368547758070", "00000000000000000000000000012" };

int main(int argc, char **argv)
{
    static char line[1 << 16];
    int i, k;

    if (strcmp(argv[1], "texts") == 0) {
        for (i = 0; i < (int)(sizeof edges / sizeof *edges); i++)
            fwrite(edges[i], 1, strlen(edges[i]) + 1, stdout);
        for (i = 0; i < 10000; i++) {
            for (k = (int)pick(3); k > 0; k--)
                putchar(" \t\n\v\f\r"[pick(6)]);
            if (pick(2))
                putchar("+-"[pick(2)]);
            for (k = (int)pick(23); k > 0; k--)
                putchar('0' + (int)pick(10));
            for (k = (int)pick(3); k > 0; k--)
                putchar(1 + (int)pick(255));
            putchar(0);
        }
    } else if (strcmp(argv[1], "numbers") == 0) {
        int c;
        k = 0;
        while ((c = getchar()) != EOF) {
            line[k++] = (char)c;
            if (c == 0) {
                printf("%d\n", atoi(line));
                k = 0;
            }
        }
    } else if (strcmp(argv[1], "env") == 0) {
        for (i = 2; i < argc; i++) {
            char *v = getenv(argv[i]);
            if (v)
                printf("[%s]\n", v);
            else
                puts("none");
        }
    } else {    /* with PROGRAM ...: an environment that no shell gives */
        static char *many[] = { "ONE=first", "ONEMORE=no", "ONE=second", "EMPTY=", "NOVALUE",
            "NOVALUE=late", "EQ==a=b", "=C=odd", "ON=short", "LAST=x", NULL };
        static char *none[] = { NULL };
        execve(argv[2], argv + 2, strcmp(argv[1], "many") == 0 ? many : none);
        return 99;
    }
    return 0;
}
END
gcc -O1 -o "$t/ref" "$t/ref.c" || exit 2
./jp10-seed build "$t/p/small.j10" > "$t/said" 2>&1 || { unbuilt small.j10 "$t/said"; exit 2; }

"$t/ref" texts > "$t/texts"
"$t/ref" numbers < "$t/texts" > "$t/want"
"$t/p/small" numbers < "$t/texts" > "$t/got"
is "how many texts number_of was given" 10056 "$(wc -l < "$t/want")"
is "number_of is atoi" "" "$(cmp "$t/want" "$t/got" 2>&1; diff "$t/want" "$t/got" | head -n 5)"

for kind in many none; do
    set -- env ONE ONEMORE EMPTY NOVALUE EQ ON O LAST LASTLY NOTHERE
    is "env_text is getenv, with $kind" "$("$t/ref" $kind "$t/ref" "$@")" "$("$t/ref" $kind "$t/p/small" "$@")"
done

# ---- in self/check: TMPDIR, and the names ----
cat > "$t/w/good.j10" << 'END'
program good

functions
    start()

code
function start {
    call exit(0)
}
END
cat > "$t/w/greet.j10" << 'END'
library greet

functions
    public greet()
        changes rax

code
function greet {
    mov 1, rax
}
END

if has strace "names of new files that are there already, and every error jp10 users can meet"; then
    # What strace says: the names asked for, one on each line.
    asked() { grep -o "$1" "$t/trace" | sed 's/.*\(......\)$/\1/'; }

    # INJECT, COMMAND ...: with this many of its calls refused.
    traced() {
        inject=$1
        shift
        [ "${JP10_NO_GUARD:-}" = 1 ] && follow= || follow=-f
        # shellcheck disable=SC2086
        strace $follow -o "$t/trace" -e "trace=${inject%%:*}" -e "inject=$inject" "$@" > "$t/said" 2>&1
        echo "$?"
    }
    folder='jp10-[a-z]*-[A-Za-z0-9]\{6\}'
    no="jp10: error: cannot make a folder in $t
    Check that you can write there, or set TMPDIR to another folder, without a ' in its name."
    : > "$t/names"
    for one in "build $t/w/good.j10" "users --check greet $t/w"; do
        [ "${one#build}" = "$one" ] || kind=build
        [ "${one#users}" = "$one" ] || kind=users
        for times in 1 99; do
            # shellcheck disable=SC2086
            is "$kind, and $times names for its folder are there" 0 "$(traced "mkdir:error=EEXIST:when=1..$times" "$tr" $one)"
            is "$kind: a name for each time" $((times + 1)) "$(asked "$folder" | sort -u | wc -l)"
        done
        # shellcheck disable=SC2086
        is "$kind, and 100 names for its folder are there" "1 $no" "$(traced mkdir:error=EEXIST "$tr" $one) $(cat "$t/said")"
        is "$kind: 100 names and no more" 100 "$(asked "$folder" | wc -l)"
        asked "$folder" >> "$t/names"
        # shellcheck disable=SC2086
        is "$kind, and no folder can be made" "1 $no" "$(traced mkdir:error=EACCES "$tr" $one) $(cat "$t/said")"
        is "$kind: another error is not tried again" 1 "$(asked "$folder" | wc -l)"
        is "$kind leaves no folder" "" "$(ls -d "$t"/jp10-* 2> /dev/null)"
    done
    strace -f -o "$t/trace" -e trace=mkdir "$tr" build "$t/w/good.j10"
    is "the folder is for its owner alone" 1 "$(grep -c 'mkdir(.*, 0700) *= 0' "$t/trace")"

    # The map's new file: which openat it is, and then that one refused.  strace counts
    # the calls of each process on their own, so this is in one: without a guardian.  With
    # one, and names that are really there, it is in self/jtest.sh.
    export JP10_NO_GUARD=1
    map='good\.jplmap\.[A-Za-z0-9]\{6\}'
    strace -o "$t/trace" -e trace=openat "$tr" build "$t/w/good.j10"
    k=$(grep '^openat' "$t/trace" | grep -n "$map.*O_CREAT|O_EXCL, 0666" | cut -d: -f1 | head -n 1)
    is "the map is made under a name of its own" 1 "$([ -n "$k" ] && echo 1)"
    k=${k:-1}
    for times in 1 99; do
        is "$times names for the map are there" 0 "$(traced "openat:error=EEXIST:when=$k..$((k + times - 1))" "$tr" build "$t/w/good.j10")"
        is "a name for each time, for the map" $((times + 1)) "$(asked "$map" | sort -u | wc -l)"
    done
    is "100 names for the map are there" "1 jp10: error: cannot write ${t#"$PWD/"}/w/good.jplmap
    Check that you can write to that folder, and that the disk is not full." "$(traced "openat:error=EEXIST:when=$k+" "$tr" build "$t/w/good.j10") $(cat "$t/said")"
    is "100 names for the map and no more" 100 "$(asked "$map" | wc -l)"
    asked "$map" >> "$t/names"
    unset JP10_NO_GUARD
    rm -rf "$t"/jp10-build-* "$t/w/good" "$t/w/good.jplmap"
    is "no new map is left" "good.j10 greet.j10" "$(ls "$t/w" | tr '\n' ' ' | sed 's/ $//')"

    # 300 names, 1,800 characters: one of the 62 is missing once in ten million runs.
    is "names in all" 300 "$(sort -u "$t/names" | wc -l)"
    is "all the letters and digits come" 62 "$(fold -w 1 "$t/names" | grep . | sort -u | wc -l)"
    for k in 1 2 3 4 5 6; do
        some=$(cut -c "$k" "$t/names" | sort -u | wc -l)
        is "and more than 40 of them in place $k" 1 "$([ "$some" -gt 40 ] && echo 1)"
    done
    strace -f -o "$t/trace" -e trace=mkdir,clock_gettime -e inject=mkdir:error=EEXIST \
        -e inject=clock_gettime:error=EPERM "$tr" build "$t/w/good.j10" > /dev/null 2>&1
    is "another name each time without a clock too" 100 "$(asked "$folder" | sort -u | wc -l)"

    # Every error Linux has, for a file that jp10 users cannot open.
    mkdir "$t/u"
    cp "$t/w/greet.j10" "$t/u/shut.j10"
    # Not 134 here: a new C library has words for it, and an older one has not.  Four at once.
    cat > "$t/said1" << 'END'
# TRANSLATOR NAME FOLDER ERROR
timeout 10 strace -f -o /dev/null -P "$3/shut.j10" -e trace=open,openat \
    -e "inject=open,openat:error=$4" "$1" users greet "$3" 2>&1 | grep '^cannot read ' > "$3/../$2.$4"
END
    { seq 1 133; echo 135; echo 136; } > "$t/errors"
    for one in "./jp10-seed c" "$tr j"; do
        # shellcheck disable=SC2086
        xargs -P 4 -n 1 sh "$t/said1" $one "$t/u" < "$t/errors"
    done
    while read -r k; do
        is "jp10 users, and error $k" "$(cat "$t/c.$k")" "$(cat "$t/j.$k")"
    done < "$t/errors"
    sh "$t/said1" "$tr" j "$t/u" 134
    is "jp10 users, and error 134, whatever C library this is" "cannot read $t/u/shut.j10: Inappropriate file type or format" "$(cat "$t/j.134")"
    is "that is said at all" "cannot read $t/u/shut.j10: Unknown error 41" "$(cat "$t/j.41")"
fi

echo "small-cases $n"
echo "skipped $skipped"
echo "small-fail $fail"
[ "$fail" -eq 0 ]

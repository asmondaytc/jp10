#!/bin/sh
# self/cmdfuzz.sh - the command line and the build of ./jp10-seed and self/check,
# on random cases.
#
#   sh self/cmdfuzz.sh KIND [COUNT] [SEED]
#
# KIND is args, a random command, option, file and what follows them; run,
# a program run with random arguments, of quotes, spaces, $ and such; tool,
# an as that finds faults in random lines of the .s, and says random things;
# file, a program jp10 made with some of its bytes changed, where the new one
# has to go; users, jp10 users on files of random words, with libraries and
# notes among them; probes, random lines for jp10 regs --probes; or header,
# jp10 header on a header of random types, structs, macros and functions.  COUNT is 500 unless it is given, and SEED is 1: the same
# seed makes the same cases.  Each is a script, run by both translators: the
# status, what is printed, the messages, the file where the program goes and
# what is left in TMPDIR have to be the same.  One they differ on is kept in
# self/scratch/cmdfuzz.  JP10_JOBS is how many run at once, 4 unless set.  It
# uses the self/check that self/test.sh built.

cd "$(dirname "$0")/.." || exit 2
top=$PWD

# One case, for xargs below
if [ "${1:-}" = --one ]; then
    cd "$2" || exit 2
    for t in "$top/jp10-seed" "$top/self/check"; do
        n=${t##*/}
        rm -rf w tmp
        mkdir w tmp
        cp ../w/* w/
        (T=$t TMPDIR=$PWD/tmp SYSTEM_PATH=$PATH && export T TMPDIR SYSTEM_PATH && cd w && exec sh ../case) \
            > "$n.out" 2> "$n.err" < ../w/wc.j10
        echo "status $?" >> "$n.out"
        ls -A tmp >> "$n.out"
        (cd w && find . -type f -exec cksum {} + | sort -k 3) >> "$n.out"
        sed 's/jp10-build-[A-Za-z0-9]*/jp10-build-X/g' "$n.err" >> "$n.out"
    done
    # (but for what self/allowed.list has)
    allowed_in=$top/self
    . "$top/self/allowed.sh"
    sed "$allowed" check.out > check.same && mv check.same check.out
    if ! cmp -s jp10-seed.out check.out; then
        echo "differs $2"
    else
        echo "same $(grep '^status ' jp10-seed.out | head -n 1)"
    fi
    rm -rf w tmp
    exit 0
fi

kind=${1:-}
count=${2:-500}
seed=${3:-1}
case $kind in
    args | run | tool | file | users | probes | header) ;;
    *) echo "usage: sh self/cmdfuzz.sh args|run|tool|file|users|probes|header [COUNT] [SEED]" >&2; exit 2 ;;
esac
[ -x self/check ] || { echo "self/check is not built: run sh self/test.sh" >&2; exit 2; }
mkdir -p self/scratch
tmp=$(mktemp -d "$top/self/scratch/tmp.XXXXXX")
rm -rf self/scratch/cmdfuzz
trap 'rm -rf "$tmp"' EXIT

mkdir "$tmp/w" "$tmp/w/dir"
cp tests/hello.j10 tests/wc.j10 tests/cat.j10 lib/strings.j10 "$tmp/w/"
rmdir "$tmp/w/dir"
# It prints its arguments, each on a line, and ends with their number.
cat > "$tmp/w/echo.j10" << 'END'
program echo
use print

functions
    start(rbx n: i64, r12 list: **u8)

code
function start {
    regs  r13 i  : i64
          rdi st : i32

    mov 1, i
    loop {
        cmp n, i
        jge break
        call print("[", list[i], "]\n")
        inc i
    }
    and 127, n
    fit n, st
    je { call exit(200) }
    call exit(st)
}
END
cat > "$tmp/w/block.j10" << 'END'
program block
use print

functions
    start()

code
function start {
    regs  rbx n : i64

    mov 5, n
    asm changes rax, rcx {
        movq	$1, %rax
    1:
        nop
        leaq 8(%rax), %rcx      # a comment
    }
    imul 3, n
    call print(n, "\n")
    call exit(0)
}
END
if [ "$kind" = file ]; then ./jp10-seed build "$tmp/w/hello.j10" || exit 2; fi
bytes=0
[ ! -f "$tmp/w/hello" ] || bytes=$(wc -c < "$tmp/w/hello")
tables=0
[ "$bytes" = 0 ] || tables=$(od -An -t u8 -j 40 -N 8 "$tmp/w/hello" | tr -d ' ')

i=0
while [ "$i" -lt "$count" ]; do
    mkdir "$tmp/$i"
    i=$((i + 1))
done
awk -v kind="$kind" -v count="$count" -v seed="$seed" -v top="$tmp" -v bytes="$bytes" -v tables="$tables" '
    # 0 to n - 1.  Not rand(), which differs from one awk to another.
    function r(n) { state = (state * 16807) % 2147483647; return int(state / 7) % n }
    function pick(s,    a, n) { n = split(s, a, "|"); return a[1 + r(n)] }
    # A word as the shell has to be given it
    function quoted(s) { gsub(q, q "\\" q q, s); return q s q }
    function word(    s, n) {
        s = ""
        for (n = r(9); n > 0; n--)
            s = s pick("a|b c|" q "|" q q "|\"|$HOME|$(echo x)|`|\\|\\\\|*|?|;|&|<|>|(|)|{|}|~|!|#|%|%s|-|--|\t|\n|é|=|" 7)
        return s
    }
    function args(    s, n, c) {
        s = "\"$T\" " quoted(c = pick("build|run|asm|check|regs|names|public|where|build|asm|regs|where|compile|--version|"))
        for (n = r(5) - 2; n > 0; n--) s = s " " pick("--check|--check|--text|--text|-c")
        if (r(12)) s = s " " quoted(pick("hello.j10|wc.j10|strings.j10|echo.j10|cat.j10|./wc.j10|../w/wc.j10|none.j10|.|./|.j10|hello|x.j1|it" q "s.j10|"))
        if (c == "where" && r(4)) return s " " pick("2|9|12|27|27|66") " " pick("lines|print|exit|k|n|start|rax|total|c")
        if (c == "regs" && r(2)) return s " " pick("1|9|12|27|44|66")
        for (n = r(6) - 2; n > 0; n--)
            s = s " " quoted(pick("1|12|27|66|0|-3|+9| 5|5 |5x|99999|99999999999|lines|k|exit|text_length|nothing|--check|--text||wc.j10"))
        if (r(6) == 0) s = "JP10_TEST_BUILD=" pick("1|0|") " " s
        if (r(9) == 0) s = "JP10_SYSCALLS=" pick("none|hello.j10|/dev/null|") " " s
        return s
    }
    function run(    s, n) {
        s = "\"$T\" run " pick("|--check ") "echo.j10"
        for (n = r(7); n > 0; n--) s = s " " quoted(word())
        return s
    }
    function tool(    s, n) {
        s = "mkdir ../tmp/bin\ncat > ../tmp/bin/as << \"END\"\n#!/bin/sh\nfor s; do case $s in *.s) break ;; esac; done\n"
        for (n = 1 + r(4); n > 0; n--)
            s = s "echo " pick("\"$s:|\"$s:|\"$s:|\"$s:|\"$s|\"x:|\"") pick("|||||0|-|x") r(pick("9|40|40|90|400")) \
                pick(":|:|:|: |") pick(" Error: | Error: | Error: | Warning: | Fatal error: |Error: | error: ") \
                pick("no such thing|bad `mov %rax" q "|a: Error: b||%s %d|" sprintf("%0*d", 290 + r(20), 7)) "\" >&2\n"
        s = s pick("exit 1|exit 1|exit 1|exit 2|exit 126|exit 127|exit 128|exit 130|kill -9 $$|PATH=$SYSTEM_PATH exec as \"$@\"") "\nEND\nchmod +x ../tmp/bin/as\n"
        if (r(4) == 0) s = s "export JP10_TEST_BUILD=1\n"
        s = s "PATH=$PWD/../tmp/bin:$PATH \"$T\" " pick("build|build|run") pick("|| --check") " " pick("|../w/") pick("hello|wc|echo|block|block") ".j10\n"
        return s "st=$?\nrm -r ../tmp/bin\nexit $st"
    }
    function file(    s, n, at) {
        s = ""
        for (n = 1 + r(3); n > 0; n--) {
            at = r(3) ? tables + r(bytes - tables) : r(3) ? r(64) : r(bytes)
            s = s "printf " quoted("\\" pick("000|001|002|003|004|010|100|177|200|377")) " | dd of=hello bs=1 seek=" at " conv=notrunc 2> /dev/null\n"
        }
        if (r(9) == 0) s = s "head -c " r(bytes) " hello > cut; mv cut hello\n"
        return s "\"$T\" build hello.j10"
    }
    # Lines of words that mean something to jp10 users, and their traps
    function soup(n,    s, k) {
        s = ""
        for (; n > 0; n--) {
            for (k = r(7); k > 0; k--)
                s = s pick("one|two|one|public|public|c|offsetof|use|library|data|const|functions|struct|own|lib|0x1|7|line|\"one\"|\"|" q "|" q "a" q "|\\\\|#|.|,|:|(|)|one,|(one|one(|.one|one:|_one|one_") pick(" | | | ||\t|, |. |\r")
            s = s "\n"
        }
        return s
    }
    function notes(    s, n) {
        s = ""
        for (n = r(8); n > 0; n--)
            s = s pick("##  Changes, newest first|##  Changes|##  2026-12-20  one|##  2026-12-20 two|##  1  one|##  2026-12-20-20-20  one|##  9\tone  more|##      was: a|##      now: b|##        deep|##  text|####|##|# x||##  2026") "\n"
        return s
    }
    function users(    s, i, n) {
        s = "mkdir a b\n"
        n = split("a/lib.j10 b/lib.j10 b/lib_check.j10 a/own.j10 a/x.j10 b/y.j10 b/z.j10", files, " ")
        for (i = 1; i <= n; i++) {
            if (r(5) == 0) continue
            s = s "cat > " files[i] " << \"END\"\n"
            if (i < 5) s = s notes() pick("library lib|library lib|library own|program lib|library") "\n" pick("|use own") "\n" pick("functions|const|data|text|struct|") "\n    public " pick("one|two|c one|c two(|one(") "\n" soup(3)
            else s = s "program x\n" pick("use lib|use own|use lib\nuse own|  use  lib|use") "\n" soup(2 + r(8))
            s = s "END\n"
        }
        return s "\"$T\" users " pick("||--check ") pick("one|one|two|own|c|exit") " " pick("|a|b|a b|b a|. a|a/lib.j10 b|none a")
    }
    function probes(    s, n, f) {
        f = pick("wc.j10|echo.j10|cat.j10|strings.j10|block.j10")
        s = "cat > ../tmp/lines << \"END\"\n"
        for (n = r(12); n > 0; n--)
            s = s pick("||||| |+") (r(40) ? 1 + r(40) : r(400)) pick("\t|\t|\t|\t|\t|\t|\t|\t|\t|\t|\t|\t| ") pick("mov 1, n|mov rbx, rcx|je break|x|# x|}|loop {|    call exit(0)|\"|inc i|mov i, n|jl {|return|if n = 1 { return }||\t|use print|start()|preserve rbx {") "\n"
        return s "END\n\"$T\" regs --probes " f " < ../tmp/lines\nst=$?\nrm ../tmp/lines\nexit $st"
    }
    # A header: types of every kind, structs and unions of them, #defines
    # that may or may not be a value, enums and functions
    function ctype(    s, t) {
        s = pick("||||||const |const |volatile ")
        t = pick("int|char|unsigned char|signed char|short|unsigned|long|unsigned long long|float|double|void|_Bool|long double|long unsigned int|unsigned short int|T1|T1|T2|T3|T4|T5|T6|struct s1|struct s1|union u1|enum e1|FILE|size_t|int8_t|uint16_t|char_t|cb|hidp|__int128|struct tm|struct hid|fn")
        if (t ~ /^(void|struct hid|fn)$/ && r(40)) return s t pick(" *| *| **")
        if (t ~ /^(cb|hidp|T[1-6])$/ && r(40)) return s t pick(" | | | *")
        return s t pick(" | | | *| *| *| **| *const | * const *")
    }
    function field(k,    s) {
        s = ctype() " " pick("f|f|f|f|reads|text|add_|_g") k
        if (r(5) == 0) s = s "[" pick("3|1|A + 2|4|2][2") "]"
        if (r(9) == 0) s = s ", *h" k pick("||[2]")
        if (r(15) == 0) s = s " : 3"
        if (r(12) == 0) s = "int (*g" k ")(" ctype() ")"
        if (r(25) == 0) s = "struct { int in; } n" k
        if (r(30) == 0) s = "union { int in; }"
        return s "; "
    }
    function body(    s, k, n) {
        n = r(12) ? 1 + r(5) : 0
        for (k = 1; k <= n; k++) s = s field(k)
        return "{ " s "}" pick("||||||||||| __attribute__((packed))")
    }
    function value(    s, k) {
        s = pick("|(||(-|-|(|~|(char)|(unsigned long)")
        s = s pick("0|1|7|42|0x1F|0Xabcdef|017|08|1u|2UL|3LL|4uu|0x|18446744073709551615|18446744073709551616|9223372036854775808|1.5|2.f|a_var|E1|E2|A|B|C|D|__LINE__|__FILE__|__func__|\"t\"|\"a\\n\\x41\"|\"\\177\"|q|q()|sizeof(int)|(int *)0|NULL|void|int|{ 1 }|;|#x|]|M(2)|M|\"t\" \"u\"|L\"w\"|" q "a" q "|" q "\\" q q "||\"")
        for (k = r(4); k > 1; k--) s = s pick(" + | | << | , |)| : |? 1 :") pick("1|A|B|0x10|)|(|M(3)|\"v\"|E2")
        return s pick("||||)|)|))|  /* c */|\t")
    }
    function header(    s, n, k, i, name) {
        s = "cat > made.pc << \"END\"\nName: w\nDescription: w\nVersion: 1\nCflags: -I.\nEND\ncat > h.h << \"END\"\n"
        s = s "#include <stdio.h>\n#include <stdint.h>\n#include <time.h>\n#define A 3\n#define M(x) ((x) + 1)\nextern int a_var;\nint q(void);\ntypedef char char_t;\ntypedef int (*cb)(void *);\ntypedef int fn(int);\ntypedef struct hid *hidp;\nenum e1 { E1, E2 = " pick("5|-1|A << 2|4000000000u") pick("|, E3|,") " };\n"
        s = s "struct s1 { int a; char b" pick("|[3]|; short c") "; };\nunion u1 { int i; " pick("double d|char c[3]|short s") "; };\n"
        for (i = 1; i <= 6; i++)
            s = s pick("typedef int T|typedef unsigned char T|typedef struct s1 T|typedef struct s1 *T|typedef const struct hid *T|typedef union u1 T|typedef enum e1 T|typedef double T|typedef char **T|typedef void *T|typedef struct { int z; } T|typedef struct t" i " { struct t" i " *next; char c; } T|typedef short T|typedef struct later T|typedef long double T") i ";\n"
        s = s "struct s2 " body() ";\n"
        for (n = 2 + r(8); n > 0; n--) {
            k = r(10)
            name = pick("A|B|B|C|D|two|v|w_|_x|__y|_Z|mov|read|O_RDONLY|start|print|loop|g") (r(3) ? n : "")
            if (k < 4) s = s "#define " name pick("| | | | |(x) ") value() "\n"
            else if (k == 4) s = s "#undef " name "\n"
            else if (k == 5) s = s pick("struct |struct |union |typedef struct ") "x" n " " body() pick("|| y" n) ";\n"
            else if (k == 6) s = s "enum " pick("|en" n " ") "{ K" n pick("| = 3| = A| = E2 * 2") ", L" n pick("|,| = 1 << 5") " };\n"
            else if (k == 7) s = s "typedef " ctype() " W" n pick("|[2]|") ";\n"
            else {
                s = s pick("|||extern |static inline ") ctype() " " pick("||\n") "fun" name n pick("| |\n  ") "("
                k = r(5)
                for (i = 0; i < k; i++)
                    s = s (i ? pick(",|, | ,\n    ") : "") ctype(1) pick("|| a| b" i "| mov" i "| __c" i "| _Up" i "| f" i "[]| f" i "[4]|/* n */ d" i "| (*p" i ")(int)")
                s = s (i ? pick("|||, ...") : pick("void|")) ")" pick("|||||| __attribute__((const))") pick(";|;|;|;|;|; int more" n "(int z);") "\n"
            }
        }
        return s "END\nPKG_CONFIG_PATH=. \"$T\" header lib h.h made 2> ../tmp/said\nst=$?\nsed \"s/jp10-header-[A-Za-z0-9]*/jp10-header-X/g\" ../tmp/said >&2\nrm -r ../tmp/*\nexit $st"
    }
    BEGIN {
        q = sprintf("%c", 39)
        state = (seed * 7919 + 1) % 2147483647
        for (i = 0; i < 20; i++) r(2)
        for (i = 0; i < count; i++) {
            s = kind == "args" ? args() : kind == "run" ? run() : kind == "tool" ? tool() : kind == "file" ? file() : kind == "users" ? users() : kind == "header" ? header() : probes()
            f = top "/" i "/case"
            print s > f
            close(f)
        }
    }
' || exit 2

i=0
while [ "$i" -lt "$count" ]; do
    echo "$tmp/$i"
    i=$((i + 1))
done | xargs -n 1 -P "${JP10_JOBS:-4}" sh self/cmdfuzz.sh --one > "$tmp/said"

echo "cases $count"
differs=$(grep -c '^differs' "$tmp/said")
echo "differs $differs"
sed -n 's/^same //p' "$tmp/said" | sort | uniq -c | sort -rn | head -n 8
if [ "$differs" -ne 0 ]; then
    mkdir self/scratch/cmdfuzz
    cp -r "$tmp/w" self/scratch/cmdfuzz/
    sed -n 's/^differs //p' "$tmp/said" | while IFS= read -r d; do
        cp -r "$d" self/scratch/cmdfuzz/
    done
    echo "they are in self/scratch/cmdfuzz"
    exit 1
fi

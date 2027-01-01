#!/bin/sh
# self/learntest.sh - do self/learnread.j10 and self/learn.j10 do with a C file what the C does?
#
#   sh self/learntest.sh [LEARNSHOW]
#   sh self/learntest.sh work [LEARNWORK]
#   sh self/learntest.sh command [TRANSLATOR]
#   sh self/learntest.sh build        only builds the four, for self/test.sh and self/broken.sh
#
# With command it is jp10 learn itself, against ./jp10-seed learn: the whole of what it
# writes.  The other two see what is behind that, so a difference is found where it begins.
# self/learnshow prints all that was read, and so does self/cparse/learnshow, which is made
# of src/learn_read.c.  With work it is self/learnwork and self/cparse/learnwork instead,
# made of src/learn.c, which print what was worked out of it.  Standard output, standard
# error and the status have to be the same.  The gcc of the computer does not matter, as
# both read what the same one writes.
#
# gcc and objdump are also replaced by scripts: one that fails, and an objdump whose text is
# cut off, or changed in a few places.  Neither of the two may crash.
#
# JP10_LEARN_SEEDS=2000 tries more of the changed texts than the 80 seeds of the gate.
# JP10_PART="K N" does the Kth of N parts, from 0.

cd "$(dirname "$0")/.." || exit 2
root=$PWD
. self/skip.sh
mkdir -p self/scratch
export LC_ALL=C
unset JP10_SYSCALLS JP10_NO_GUARD
part=${JP10_PART:-0 1}
of=${part#* }
part=${part% *}
fail=0
short=${JP10_LEARN_SHORT:-}
pair=learnshow
[ "${1:-}" != work ] || { pair=learnwork; shift; }
[ "${1:-}" != command ] || { pair=command; shift; }
J=$root/self/$pair
C=$root/self/cparse/$pair
[ $pair != command ] || J=$root/self/check
t=$(mktemp -d "$root/self/scratch/learn.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
only_build=
case ${1:-} in
    build) only_build=1 ;;
    "") ;;
    /*) J=$1 ;;
    *) J=$root/$1 ;;
esac
if [ -z "${JP10_BUILT:-}" ]; then
    make -s jp10-seed self/where.j10 tests/tools/cgen || exit 2
    [ $# -gt 0 ] && [ -z "$only_build" ] || { ./jp10-seed build self/learnshow.j10 \
        && ./jp10-seed build self/learnwork.j10; } || exit 2
    gcc -std=c99 -Wall -Wextra -O1 -Wl,--wrap=realloc -DJP10_SYSCALLS='"none"' -o self/cparse/learnshow \
        self/cparse/learnshow.c src/learn_read.c src/common.c || exit 2
    # (the second half of learn.c is not used in it, and the linker leaves that out)
    gcc -std=c99 -Wall -Wextra -Wno-unused-function -O1 -ffunction-sections -Wl,--gc-sections \
        -Wl,--wrap=realloc -DJP10_SYSCALLS="\"$root/lib/syscalls.j10\"" -o self/cparse/learnwork \
        self/cparse/learnwork.c src/learn_read.c src/common.c src/read.c src/parse.c src/instr.c || exit 2
fi
[ -z "$only_build" ] || exit 0
if ! has objdump "learn: what gcc and objdump say of a C file"; then
    echo "skipped $skipped"
    [ "$fail" -eq 0 ]
    exit
fi
export TMPDIR="$t/tmp"
mkdir "$t/tmp" "$t/folder" "$t/fake" "$t/real" "$t/work"
tools=$PATH        # where the two find gcc and objdump
work=$t/folder     # and what they tell them to write in
limit=             # a command that starts them, with less than they need
n=0
turn=0
# mine: is the next case one of this part?
mine() { turn=$((turn + 1)); [ $((turn % of)) -eq "$part" ]; }
# A program that used up its processor time ended with 152 (self/broken.sh reads it in SPENT)
spent() { [ "$1" != 152 ] || [ -z "${SPENT:-}" ] || echo "$2" >> "$SPENT"; }
bad() {
    fail=$((fail + 1))
    printf 'FAIL %s\n' "$*"
    [ -z "${DTEST_FIRST:-}" ] || exit 1
}
# both NAME WANTED ARGUMENTS...: the same from the two, with the status WANTED
both() {
    name=$1 wanted=$2
    shift 2
    n=$((n + 1))
    # (when it crashes, the shell says so: that is counted below)
    { (PATH=$tools; ulimit -S -t 20; $limit "$C" "$1" "$work" ${2+"$2"} ${3+"$3"}) > "$t/c.out" 2> "$t/c.err"
    cs=$?; } 2> /dev/null
    (PATH=$tools; ulimit -S -t 20; $limit "$J" "$1" "$work" ${2+"$2"} ${3+"$3"}) > "$t/j.out" 2> "$t/j.err"
    js=$?
    spent "$js" "$name"
    [ "$js" -le 1 ] || { bad "$name: status $js: $(head -n 2 "$t/j.err")"; return; }
    [ "$cs" -le 1 ] || { bad "$name: the C one ended with $cs"; return; }
    [ "$js" -eq "$cs" ] || { bad "$name: status $js, and $cs in C: $(head -n 2 "$t/j.err")"; return; }
    # (jp10 learn ends with 1 when it refused a function: the cases for it alone say which)
    [ "$pair$wanted" != command0 ] || wanted=any
    [ "$wanted" = any ] || [ "$js" -eq "$wanted" ] || bad "$name: status $js, and not $wanted: $(head -n 2 "$t/j.err")"
    cmp -s "$t/c.out" "$t/j.out" || { bad "$name: what was read"; diff "$t/c.out" "$t/j.out" | head -n 6 | cut -c 1-200; }
    cmp -s "$t/c.err" "$t/j.err" || { bad "$name: standard error"; diff "$t/c.err" "$t/j.err" | head -n 6 | cut -c 1-200; }
    [ $pair != command ] || [ -z "$(ls -A "$t/tmp")" ] || { bad "$name: left in TMPDIR: $(ls -A "$t/tmp")"; rm -rf "$t/tmp"; mkdir "$t/tmp"; }
    return 0
}

if [ $pair = command ]; then
# ---- The two get the words the other pairs get: FILE FOLDER OPTIONS
translator=$J
for each in "seed $root/jp10-seed" "self $J"; do
    printf '#!/bin/sh\nfile=$1\nshift 2\n[ $# -eq 0 ] || set -- -- "$@"\nexec "%s" learn "$file" "$@"\n' "${each#* }" > "$t/${each%% *}"
    chmod +x "$t/${each%% *}"
done
C=$t/seed J=$t/self
# ---- The command line and every message that stops it.  says STATUS WORDS ARGUMENTS...:
# the same from the two, with that status, and WORDS in what they say
says() {
    mine || return 0
    n=$((n + 1))
    wanted=$1 words=$2
    shift 2
    "$root/jp10-seed" learn "$@" > "$t/c.out" 2> "$t/c.err"
    cs=$?
    (ulimit -S -t 20; "$translator" learn "$@") > "$t/j.out" 2> "$t/j.err"
    js=$?
    spent "$js" "jp10 learn $*"
    [ "$js" -eq "$wanted" ] && [ "$cs" -eq "$wanted" ] || bad "jp10 learn $*: status $js, and $cs in C, not $wanted"
    cat "$t/j.out" "$t/j.err" | grep -qF -e "$words" || bad "jp10 learn $*: nothing says $words"
    cmp -s "$t/c.out" "$t/j.out" || { bad "jp10 learn $*: what it writes"; diff "$t/c.out" "$t/j.out" | head -n 6; }
    cmp -s "$t/c.err" "$t/j.err" || { bad "jp10 learn $*: standard error"; diff "$t/c.err" "$t/j.err" | head -n 6; }
    [ -z "$(ls -A "$t/tmp")" ] || { bad "jp10 learn $*: left in TMPDIR: $(ls -A "$t/tmp")"; rm -rf "$t/tmp"; mkdir "$t/tmp"; }
}
cd "$t/work" || exit 2
for name in count 1count a-count loop "it's" _count9; do cp "$root/learn/count.c" "$name.c"; done
cp count.c .c
cp count.c count.txt
: > empty.c
echo 'long f(' > open.c
printf '%s\n' 'long after(long a) { return a + 1; }' 'int main(void) { return after(0); }' > start.c
# one that is refused, those that call it, and one that calls none of them
cat > chain.c << 'END'
#include <stdio.h>
long first(long a);
long third(long a) { return first(a) * 3; }
long bad(const char *s) { perror(s); return 1; }
long first(long a) { return bad("x") + a; }
long free_of_it(long a, long b) { return a * b; }
long itself(long a) { if (a < 2) return a; return itself(a - 1) + 1; }
long there(long a);
long back(long a) { if (a < 1) return a; return there(a - 1); }
long there(long a) { return back(a) + a / 3; }
END
# functions that call each other: gcc puts one before what it calls, so what is said of the
# one has to be passed on more than once
cat > circle.c << 'END'
#include <stdio.h>
long bad(const char *s) { perror(s); return 1; }
long there(long a);
long back(long a) { if (a < 1) return bad("x"); return there(a - 1); }
long there(long a) { return back(a) * 3; }
long back2(long a);
long there2(long a) { if (a < 1) return bad("x"); return back2(a - 1); }
long back2(long a) { return there2(a) * 3; }
long turnb_1(long a);
long turnc_1(long a);
long turna_1(long a) { if (a < 1) return a; return turnb_1(a - 1) + a / 3; }
long turnb_1(long a) { if (a < 2) return a; return turnc_1(a - 1); }
long turnc_1(long a) { if (a < 3) return a; return turna_1(a - 1); }
long turnb_2(long a);
long turnc_2(long a);
long turna_2(long a) { if (a < 1) return a; return turnb_2(a - 1); }
long turnb_2(long a) { if (a < 2) return a; return turnc_2(a - 1) + a / 3; }
long turnc_2(long a) { if (a < 3) return a; return turna_2(a - 1); }
long turnb_3(long a);
long turnc_3(long a);
long turna_3(long a) { if (a < 1) return a; return turnb_3(a - 1); }
long turnb_3(long a) { if (a < 2) return a; return turnc_3(a - 1); }
long turnc_3(long a) { if (a < 3) return a; return turna_3(a - 1) + a / 3; }
END
# structs with room C leaves free, in the middle, twice and at the end, and one with arrays
cat > room.c << 'END'
struct one { char a; long b; char c; int d; short e; };
struct two { int n; };
struct all { char name[12]; struct one *up; struct two in; double x[3]; unsigned char last; };
struct none_free { long a; long b; };
long sums(struct one *p) { return p->b + p->d + p->e; }
long sums2(struct all *p) { return p->up->b + p->last; }
long sums3(struct none_free *p) { return p->a - p->b; }
END
printf '%s\n' '#include <math.h>' 'double root(double a) { return sqrt(a); }' > maths.c
printf '%s\n' '#include <math.h>' '#include <stdlib.h>' 'double root(double a) { return sqrt(a); }' 'int less(int a) { return abs(a); }' \
    'unsigned long top(unsigned long a, unsigned long b) { return (unsigned __int128)a * b >> 64; }' 'long none(long a) { return a; }' > three.c
says 1 "usage: jp10 learn FILE.c [NAME] [-- OPTIONS]"
says 1 "usage: jp10 learn FILE.c [NAME] [-- OPTIONS]" a.c b c
says 1 "usage: jp10 learn FILE.c [NAME] [-- OPTIONS]" --
says 1 "usage: jp10 learn FILE.c [NAME] [-- OPTIONS]" -- count.c
says 1 "usage: jp10 learn FILE.c [NAME] [-- OPTIONS]" count.c a b -- -DX
says 1 "count.txt is not a C file" count.txt
says 1 ".c is not a C file" .c
says 1 "cannot open none.c" none.c
mkdir folder.c
says 1 "cannot open folder.c" folder.c
says 1 "a ' in the file name" "it's.c"
says 1 "a ' in the gcc option -DX='a'" count.c -- -std=c99 "-DX='a'"
says 1 "1count is not a JP10 name" 1count.c
says 1 "a-count is not a JP10 name" a-count.c
says 1 "loop is a JP10 word" loop.c
says 1 "gcc could not compile open.c" open.c
says 1 "gcc could not compile count.c" count.c -- -fno-such-option
says 1 "has no function nobody" count.c nobody
says 0 "library _count9" _count9.c
says 0 "library empty" empty.c
says 0 "learn count.c count_char, from" count.c count_char
says 0 "learn count.c, from" count.c --
says 0 "learn count.c -- -DX=1 -std=c99, from" count.c -- -DX=1 -std=c99
says 0 "learn count.c count_char -- -O2, from" count.c count_char -- -O2
says 1 "1 of 2 functions not written in JP10: main" start.c
says 1 "1 of 1 function not written in JP10: main" start.c main
says 0 "function after {" start.c after
says 1 "it calls first, which is not written in JP10" chain.c
says 1 "1 of 1 function not written in JP10: third" chain.c third
says 0 "function there {" chain.c there
says 0 "function itself {" chain.c itself
says 1 "it calls back, which is not written in JP10" circle.c
says 1 "name:  u8[12]" room.c
says 0 "_pad3:" room.c sums
says 0 "use cmath" maths.c
says 0 "use wide" three.c
says 0 "use cstd" three.c less
says 0 "function none {" three.c none
if mine; then
    n=$((n + 1))
    # only what the function shown needs, and in the order cmath, cstd, wide
    "$translator" learn three.c > "$t/j.out" 2>&1
    [ "$(grep '^use ' "$t/j.out" | tr '\n' ' ')" = "use cmath use cstd use wide " ] || bad "the libraries of three.c: $(grep '^use ' "$t/j.out")"
    "$translator" learn three.c none > "$t/j.out" 2>&1
    ! grep -q '^use ' "$t/j.out" || bad "libraries for a function that needs none: $(grep '^use ' "$t/j.out")"
    # a debugging word, and a TMPDIR that is not there
    [ "$(JP10_LEARN_DEBUG=1 "$translator" learn count.c 2>&1 > /dev/null | head -n 1)" = "---- jp10 learn, before the check:" ] \
        || bad "JP10_LEARN_DEBUG shows nothing"
    TMPDIR=$t/no-folder "$translator" learn count.c > "$t/j.out" 2>&1
    [ $? = 1 ] && grep -q '^jp10: error: cannot make a folder in ' "$t/j.out" || bad "a TMPDIR that is not there: $(head -n 2 "$t/j.out")"
fi
cd "$root" || exit 2
fi

if [ $pair = learnwork ]; then
cd "$t/work" || exit 2
# ---- A function that can refuse gives 0 then, and who calls it has to ask: "call" alone
# throws the answer away, and jp10 check has nothing against that
if mine; then
    n=$((n + 1))
    awk '
        /^function / { f = $2 }
        /^}/ { f = "" }
        f != "" { line[++count] = $0; of[count] = f }
        END {
            for (more = 1; more;) {
                more = 0
                for (i = 1; i <= count; i++) {
                    if (of[i] in can || of[i] ~ /^refuse/) continue
                    s = line[i]
                    while (match(s, /[a-z_0-9]+\(/)) {
                        name = substr(s, RSTART, RLENGTH - 1); s = substr(s, RSTART + RLENGTH)
                        if (name ~ /^refuse/ || name in can) { can[of[i]] = 1; more = 1; break }
                    }
                }
            }
            for (f in can) found++
            if (found < 10) print "only " found + 0 " functions that can refuse"
            for (i = 1; i <= count; i++)
                if (match(line[i], /(^|[ {])call [a-z_0-9]+\(/)) {
                    name = substr(line[i], RSTART, RLENGTH - 1); sub(/.*call /, "", name)
                    if (name in can) print of[i] ": " line[i]
                }
        }' "$root/self/learn.j10" > "$t/unasked"
    [ ! -s "$t/unasked" ] || bad "a function that can refuse is not asked whether it did: $(cat "$t/unasked")"
fi

# ---- Instructions one by one: each line is a function of its own, up to its ret
{
    # (gcc ends such a function with ud2, which nothing reaches: a macro that is empty)
    printf '%s\n' '__asm__(".macro ud2\n.endm"); long other(long a) { return a + 1; }'
    awk '{ printf "__attribute__((naked)) long line%d(long a, long b, long c, double x, double y) { __asm__(\"%s; ret\"); }\n", NR, $0 }' << 'END'
mov %rdi, %rax; mov %edi, %eax; mov %di, %ax; mov %dil, %al; mov (%rdi,%rsi,4), %rax; mov %rax, 8(%rdi)
add %rdi, %rsi; add %edi, %eax; add $5, %rdi; add (%rdi), %rax; add %rax, (%rdi); addq $1, (%rdi)
sub %rdi, %rsi; and %edi, %esi; or %rdi, (%rsi); xor %rdi, %rsi; xor %edi, %esi; mov %rsi, %rax
xor %edi, %edi; xor %rsi, %rsi; mov %rdi, %rax; xor (%rdx), %rdx
sub %edi, %edi; mov %edi, %eax
cmp %rdi, %rsi; cmp $1, %edi; cmp (%rdi), %rsi; cmpb $1, (%rdi); test %rdi, %rdi; test $1, %dil; testb $1, (%rdi)
inc %rdi; inc %edi; incl (%rdi); dec %rsi; decq (%rsi); neg %rdi; negl (%rdi); not %esi; notq (%rsi)
shl $3, %rdi; shl %edi; shl %cl, %rdi; shr %cl, %esi; sar %rsi; sar $63, %rsi; rol $5, %edi; ror %cl, %rdi; shlq (%rdi); sarl %cl, (%rdi)
mov %rdi, %rcx; shl %cl, %rcx; mov %rcx, %rax
lea 8(%rdi), %rdi; lea (%rdi,%rdi), %rdi; lea (%rsi,%rdi,2), %rdi; lea (%rdi,%rsi,2), %rdi; lea 1(%rdi), %eax; lea (%rdi,%rsi), %eax
lea 0(,%rsi,4), %rdx; lea (%edi,%esi), %eax; lea 5, %rax
imul %rdi, %rsi; imul %edi, %eax; imul $3, %rdi, %rax; imul $3, %edi, %edi; imul $3, (%rdi), %eax; imul (%rdi), %rax
mov %rdi, %rax; imul %rsi; mul %rdx; mov %rdx, %rax
mov %edi, %eax; mull %esi; mulq (%rdi); imull (%rdi); imulb (%rdi)
mov %rdi, %rax; cqto; idiv %rsi; mov $10, %eax; mov $0, %edx; div %rsi; divq (%rdi); cltd; idivl (%rdi)
mov $10, %eax; mov $0, %edx; div %rsi; mov %rdx, %rax
adc %rdi, %rsi; adc $0, %edi; sbb %rdi, %rdi; sbb %eax, %eax; adcq $0, (%rdi)
cltq; cqto; mov %rdx, %rax
cmp $1, %rdi; sete %al; setne (%rdi); movzbl %al, %eax; cmovg %rsi, %rax; cmovle (%rdi), %rax; cmovl %edi, %esi
movslq %edi, %rax; movzbl %dil, %eax; movsbq (%rdi), %rax; movzwl %si, %eax; movswl (%rsi,%rdi,2), %edi; movsbl %al, %eax
pxor %xmm0, %xmm0; pxor %xmm1, %xmm0; xorps %xmm1, %xmm1; xorpd %xmm0, %xmm1; xorps (%rdi), %xmm0
addsd %xmm1, %xmm0; subsd (%rdi), %xmm0; mulsd %xmm0, %xmm0; divsd %xmm1, %xmm0; sqrtsd %xmm0, %xmm1; sqrtsd (%rdi), %xmm1; addsd %xmm1, %xmm0
addss %xmm1, %xmm0; subss (%rdi), %xmm0; mulss %xmm0, %xmm0; divss %xmm1, %xmm0; sqrtss %xmm1, %xmm1; addss %xmm1, %xmm0
minsd %xmm1, %xmm0; maxsd %xmm1, %xmm0; minss (%rdi), %xmm0; maxss %xmm0, %xmm1
movsd %xmm0, (%rdi); movsd (%rdi), %xmm2; movss %xmm2, 4(%rdi); movss (%rsi), %xmm3; movapd %xmm3, %xmm0; movaps %xmm0, %xmm1; movsd %xmm1, %xmm0
ucomisd %xmm1, %xmm0; ucomiss (%rdi), %xmm0; comisd %xmm0, %xmm1; comiss %xmm0, %xmm1
cvtsi2sd %rdi, %xmm0; cvtsi2sdl (%rdi), %xmm1; cvtsi2ss %edi, %xmm1; cvtss2sd %xmm1, %xmm1; cvtsd2ss %xmm0, %xmm1; cvttsd2si %xmm0, %rax; cvttss2si (%rdi), %eax; cvtps2pd %xmm1, %xmm0
movq %xmm0, %rax; movq %rdi, %xmm0; movd %edi, %xmm1; movdqa %xmm1, %xmm0; unpcklps %xmm0, %xmm0; shufps $0, %xmm1, %xmm0; pshufd $1, %xmm1, %xmm0
andpd %xmm1, %xmm0; andps (%rdi), %xmm0; roundsd $1, %xmm0, %xmm1
bt %rsi, %rdi; bts $3, %rdi; bswap %rdi; bsf %rdi, %rax; tzcnt %rdi, %rax; popcnt %edi, %eax; xchg %rdi, %rsi; cmpxchg %rdi, (%rsi)
rep stosq; rep movsb; cwtl; cbtw; leave; hlt; pause; nop; nopw (%rax,%rax); xchg %ax, %ax; endbr64
xchg %eax, %eax; cmpltsd %xmm1, %xmm0; cmpleps %xmm0, %xmm1; movlhps %xmm1, %xmm0; mov %rax, %rcx
test %rdi, %rdi; je 1f; mov %rsi, %rax; ret; 1: jmp 2f; 3: jmp 4f; 2: jmp 3b; 4: jmp 6f; 5: jmp 7f; 6: jmp 5b; 7: mov %rdi, %rax
jmp 2f; 1: dec %rdx; je 3f; 2: cmp %rsi, %rax; jl 1b; mov %rsi, %rax; ret; 3: mov %rdi, %rax
movabs $5, %rax; add %rax, %rdi; shld $3, %rdi, %rsi; shrd %cl, %rdi, %rsi; mulsd %xmm3, %xmm2
push %rbx; push %rbp; push %r12; push %r13; push %r14; push %r15; mov %rdi, %rbx; mov %rbx, %rax; pop %r15; pop %r14; pop %r13; pop %r12; pop %rbp; pop %rbx
push %rbx; sub $8, %rsp; mov %rdi, %rbx; call other; add %rbx, %rax; add $8, %rsp; pop %rbx
sub $8, %rsp; call other; call *%rax; add $8, %rsp
sub $8, %rsp; call nobody; mov %rax, %rdi; call other; add $8, %rsp
mov %r8, %rax; mov %r10, %rcx; movaps %xmm7, %xmm0
1: dec %rdi; jne 1b; test %rsi, %rsi; je 2f; mov %rsi, %rax; ret; 2: mov %rdx, %rax
jmp 2f; 1: add %rdi, %rax; 2: cmp %rsi, %rax; jl 1b
test %rdi, %rdi; je 9f; 1: mov %rsi, %rcx; 2: dec %rcx; je 3f; cmp $7, %rcx; je 4f; jmp 2b; 3: dec %rdi; jne 1b; 4: mov %rcx, %rax; ret; 9: xor %eax, %eax
mov %rdi, %rdx; 1: mov %rdx, %rcx; add $1, %rdx; cmp %rsi, %rcx; jl 1b; mov %rcx, %rax
mov %rdi, %rax; test %rsi, %rsi; je 1f; mov %rsi, %rdi; 1: add %rax, %rdi; mov %rdi, %rax
mov %rdi, %rax; test %rsi, %rsi; je 1f; mov %rsi, %rax; mov %rdx, %rdi; 1: add %rax, %rdx; mov %rdx, %rax
je 1f; jg 2f; mov %rdi, %rax; jmp 3f; 1: mov %rsi, %rax; ret; 2: mov %rdx, %rax; 3: call other
je 1f; 3: mov %rdi, %rax; add $1, %rax; sub $1, %rax; add $1, %rax; ret; 1: mov %rsi, %rdi; test %rdx, %rdx; jne 3b
END
} > "$t/work/lines.c"
mine && both "instructions one by one" 0 lines.c
# The same, each instruction in functions of its own: a line is refused at the first that learn
# does not know, and what comes after it is not written.  What it leaves is read: rax alone,
# every register, those beside two pointers, and xmm0
sed -n 's/^.*__asm__("\(.*\); ret"); }$/\1/p' "$t/work/lines.c" | awk '
    BEGIN { print "__asm__(\".macro ud2\\n.endm\"); long other(long a) { return a + 1; }" }
    /[0-9]:/ { next }
    {
        count = split($0, one, /; */)
        for (i = 1; i <= count; i++) {
            if (one[i] ~ /^(ret|push|pop|call|leave|hlt)/ || one[i] in had) continue
            had[one[i]] = 1; n++
            head = "__attribute__((naked)) "
            printf "%slong one%d(long a, long b, long c) { __asm__(\"mov %%rdx, %%rax; mov %%rdx, %%rcx; %s; ret\"); }\n", head, n, one[i]
            printf "%slong all%d(long a, long b, long c) { __asm__(\"mov %%rdx, %%rax; mov %%rdx, %%rcx; %s; add %%rcx, %%rax; add %%rdi, %%rax; add %%rsi, %%rax; add %%rdx, %%rax; ret\"); }\n", head, n, one[i]
            printf "%slong at%d(long *a, long b, int *c) { __asm__(\"mov %%rsi, %%rax; mov %%rsi, %%rcx; %s; add %%rcx, %%rax; add %%rsi, %%rax; ret\"); }\n", head, n, one[i]
            printf "%sdouble real%d(double x, double y, long *a, long *b) { __asm__(\"%s; ret\"); }\n", head, n, one[i]
        }
    }' > "$t/work/single.c"
if mine; then
    both "each instruction alone" 0 single.c
    written=$(grep -c '^  uses r11' "$t/c.out")
    [ $pair != learnwork ] || [ "$written" -ge 100 ] || bad "each instruction alone: only $written of them are written"
fi

cat > "$t/work/goto.c" << 'END'
long pick(long k, long a)
{
    void *to = k > 0 ? &&one : &&two;
    goto *to;
one: return a + 1;
two: return a * 3;
}
END
if mine; then
    both "a jump to an address in a register" 0 goto.c
    grep -qF 'a jump out of the function (gcc: jmp' "$t/j.out" || bad "goto *: $(grep refused "$t/j.out")"
fi

# ---- What it refuses: each of these reasons has to be reached
cat > "$t/work/refused.c" << 'END'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
__asm__(".macro ud2\n.endm");
#define ASM(NAME, TEXT) __attribute__((naked)) long NAME(long a, long b) { __asm__(TEXT); }
ASM(out, "jmp 1f")
ASM(target, "nop; 1: mov %rdi, %rax; ret")
ASM(only_nops, "nop; nopw (%rax,%rax)")
ASM(last_jump, "1: dec %rdi; jne 1b")
ASM(past_end, "mov %rdi, %rax")
ASM(unreached, "mov %rdi, %rax; ret; mov %rsi, %rax; ret")
ASM(two_ways, "test %rdi, %rdi; je 2f; 1: dec %rdi; 2: dec %rsi; jne 1b; ret")
ASM(odd_push, "push %rdi; ret")
ASM(push_number, "push $5; ret")
ASM(late_push, "mov %rdi, %rax; push %rbx; ret")
ASM(odd_pop, "push %rbx; pop %rdi; ret")
ASM(pop_memory, "popq (%rdi); ret")
ASM(room, "sub $24, %rsp; ret")
ASM(room_by_register, "sub %rdi, %rsp; ret")
ASM(change, "sub $8, %rsp; add $16, %rsp; ret")
ASM(change_alone, "add $8, %rsp; ret")
ASM(late_room, "mov %rdi, %rax; sub $8, %rsp; ret")
ASM(on_stack, "mov 8(%rsp), %rax; ret")
ASM(at_index, "mov %rsp, %rax; ret")
ASM(count_missing, "sub $8, %rsp; mov $.Lformat, %edi; call printf; add $8, %rsp; ret; .section .rodata.str1.1,\"aMS\",@progbits,1; .Lformat: .string \"%d\"; .text")
ASM(count_wrong, "sub $8, %rsp; mov $.Lformat, %edi; mov $1, %eax; call printf; add $8, %rsp; ret")
ASM(count_copied, "sub $8, %rsp; mov $.Lformat, %edi; mov %esi, %eax; call printf; add $8, %rsp; ret")
ASM(on_the_stack, "sub $8, %rsp; mov $.Lmany, %edi; mov $0, %eax; call printf; add $8, %rsp; ret; .section .rodata.str1.1,\"aMS\",@progbits,1; .Lmany: .string \"%d%d%d%d%d%d\"; .text")
ASM(decimals_on_the_stack, "sub $8, %rsp; mov $.Lnine, %edi; mov $9, %eax; call printf; add $8, %rsp; ret; .section .rodata.str1.1,\"aMS\",@progbits,1; .Lnine: .string \"%f%f%f%f%f%f%f%f%f\"; .text")
ASM(past_the_texts, "sub $8, %rsp; mov $.Lformat+9999, %edi; mov $0, %eax; call printf; add $8, %rsp; ret")
ASM(before_the_texts, "sub $8, %rsp; mov $.Lformat-9999, %edi; mov $0, %eax; call printf; add $8, %rsp; ret")
ASM(other_block, "sub $8, %rsp; mov $.Lformat, %edi; mov $0, %eax; test %rsi, %rsi; je 1f; inc %rsi; 1: call printf; add $8, %rsp; ret")
ASM(count_in_other_block, "sub $8, %rsp; mov $0, %eax; test %rsi, %rsi; je 1f; inc %rsi; 1: mov $.Lformat, %edi; call printf; add $8, %rsp; ret")
ASM(moved_whole, "sub $8, %rsp; movabs $.Lformat, %rdi; movabs $0, %rax; call printf; add $8, %rsp; ret")
ASM(compared, "sub $8, %rsp; mov $.Lformat, %edi; mov $0, %eax; cmp %rsi, %rdi; test %rax, %rax; call printf; add $8, %rsp; ret")
ASM(calls, "sub $8, %rsp; call with_const; call gives_text; call takes_points; call seven; call abort; call fflush; call sqrt; call nothing; add $8, %rsp; ret")
ASM(called_before, "sub $8, %rsp; mov $.Lformat, %edi; mov $0, %eax; call only_nops; call printf; add $8, %rsp; ret")
typedef struct { int x; } NoName;
struct mov { int x; };
struct hidden;
struct word { int add; };
struct inner { struct word w; };
struct pads { struct word many[3]; };
struct empty_end { long n; char rest[]; };
struct points { struct points *next; struct also *other; char name[8]; const char *text; const void *raw; };
struct also { struct points *back; float f[2]; };
struct bad { struct also *fine; union { int a; } u; };
union both { int a; float b; };
enum kind { RED, BLUE };
int compare(const void *a, const void *b);
long global_number;
char bytes[] = "a";
void sorts(int *p) { qsort(p, 5, 4, compare); }
void odd_byte(void) { printf("a\001b\n"); }
void odd_byte2(void) { printf("a\177b%d\n", 5); }
void tab(int n) { printf("a\tb\r%d\n", n); }
void sizes(long n, short h, signed char c) { printf("%'ld %zu %hd %hhd %lld\n", n, (size_t)n, h, c, (long long)n); }
const char *gives_text(const char *t) { return t + strlen(t); }
double with_const(const double x, const long n, double y) { return x * n + y; }
void a_global(void) { puts(bytes); }
void global_format(int n) { printf(bytes, n); }
void not_text(const char *f, int n) { printf(f, n); }
void odd_format(int n) { printf("%w\n", n); }
void odd_format2(int n) { printf("%d %", n); }
void many(int a, int b, int c, int d, int e) { printf("%d %d %d %d %d %d\n", a, b, c, d, e, 9); }
void full(int a, int b, int c, int d, int e, double x) { printf("%-5d %+.3f %*d %.*s %%\n", a, x, b, c, d, "text"); fprintf(stderr, "%ld", (long)e); }
void decimals(double x, double y) { printf("%f %5.2e %G %a\n", x, y, x, y); }
void nine(double x) { printf("%f %f %f %f %f %f %f %f %f\n", x, x, x, x, x, x, x, x, x); }
long takes_noname(NoName *p) { return p->x; }
long takes_mov(struct mov *p) { return p->x; }
long takes_hidden(struct hidden *p) { return (long)p; }
long takes_word(struct word *p) { return p->add; }
long takes_inner(struct inner *p) { return p->w.add; }
long takes_pads(struct pads *p) { return p->many[1].add; }
long takes_empty_end(struct empty_end *p) { return p->n; }
long takes_points(struct points *p) { return p->next->other->f[1] > 2; }
long takes_bad(struct bad *p) { return p->fine->f[0] > 2; }
long takes_after_bad(struct also *p) { return p->f[0] > 2; }
long takes_union(union both *p) { return p->a; }
long takes_enum(enum kind k) { return k; }
long takes_long_double(long double x) { return x > 2; }
long takes_wide(__int128 x) { return (long)x; }
long takes_struct(struct mov m) { return m.x; }
long seven(long a, long b, long c, long d, long e, long f, long g) { return a + g; }
struct mov gives_struct(int n) { struct mov m; m.x = n; return m; }
long double gives_long_double(int n) { return n; }
enum kind gives_enum(int n) { return n; }
long has_array(int n) { char made[40]; sprintf(made, "%d", n); return strlen(made); }
long has_union(int n) { union both b; b.a = n; return b.b > 2; }
long six(char c, unsigned char u, short s, signed char i, _Bool y, const char *const *t) { return c + u + s + i + y + **t; }
unsigned short small(unsigned short a, float x) { return a + (int)x; }
volatile int *of_volatile(volatile int *p) { return p + *p; }
void nothing(void) { }
int main(int argc, char **argv) { return argc > 1 ? argv[1][0] : 0; }
END
if mine; then
    both "what it refuses" 0 refused.c
    while read -r reason; do
        grep -qF "$reason" "$t/j.out" || bad "no function was refused with: $reason"
    done << 'END'
a jump out of the function (gcc: jmp), which JP10 has no form for
no instructions
a jump at the end of the function
the code runs past the end of the function
a block of gcc's code that nothing reaches
a loop that is entered in two places, which JP10 cannot write without a label
a push of something other than a register C keeps
a pop of something other than a register C keeps
a push in the middle of the function
room on the stack for variables (jp10 learn does not write them yet)
a change of the stack JP10 does itself
a variable on the stack (jp10 learn does not write them yet)
without the count of decimal arguments in al that the format says
a call to qsort, which takes a function C calls back; jp10 learn does not write that yet
a text with the byte 1 in it, which JP10 has no escape for
a text with the byte 127 in it, which JP10 has no escape for
which is not a text in the file (globals come later)
a call to printf whose format is not a text written in the call, so what follows it is not known
a call to printf with a format jp10 learn cannot read
a call to printf with arguments on the stack
more than six parameters
is a struct with no name
is a struct whose name is a JP10 word
is a struct whose fields the debugging information does not give
is a struct with a field whose name is a JP10 word, or that has none
is a struct with an array field JP10 has no form for
is a struct as a value (a JP10 function takes and gives a pointer to one)
is a C type JP10 has no match for (a union, an enum or a function)
is a decimal of a size JP10 does not have (long double)
is a whole number of a size JP10 does not have
is an array variable (it would be on the stack)
the function gives a struct as a value
the function gives a decimal of a size
END
fi

# ---- The types of the values: from the C, from how gcc uses them, and what is refused
cat > "$t/work/types.c" << 'END'
typedef struct Item { long price; long count; } Item;                  /* 16 bytes */
typedef struct Wide { long a, b, c, d; } Wide;                         /* 32 */
typedef struct Pair { int x, y; } Pair;                                /* 8 */
long price_of(Item *items, long n) { return items[n].price; }
Item *item_at(Item *items, long n) { return &items[n]; }
long both(const Item *items, long n) { return items[n].price + items[n].count; }
long wide_at(Wide *w, long n) { return w[n].c; }
Wide *wide_item(Wide *w, long n) { return &w[n + 1]; }
long moved_index(Item *it, long n) { long p = it[n].price; n += 3; return p + it[n].price * n; }
long walk(Item *it, long n) { long s = 0; long i; for (i = 0; i < n; i++) s += it[i].price; return s; }
long scaled_twice(Item *items, long n) { return items[n].price + (n << 4); }
int pair_at(Pair *p, long n) { return p[n].y; }
long far_index(Item *it, long n, long m) { return it[n].count - it[m].price; }
long uindex(Item *it, unsigned n) { return it[n].price; }
long char_of(char **list, long n) { return list[n][1]; }
long deref3(char ***l) { return l[1][2][3]; }
long int_list(int **l, long n) { int *p = l[n]; return p[1]; }
const char *skip(const char *s) { while (*s == ' ') s++; return s; }
char *back(char *s, long n) { char *e = s + n; while (e > s && e[-1] == 'x') e--; return e; }
Item *next_of(Item *i) { Item *k = i + 1; return k->price ? k : k + 1; }
int half(int a) { return a / 2; }
unsigned uhalf(unsigned a, unsigned b) { return a / b + a % b; }
long sdiv(long a, long b) { return a / b - a % b; }
int cut_quotient(long a, long b) { return (int)(a / b); }
int cut_remainder(long a, long b) { int r = (int)(a % b); return r + 1; }
int cut_value(long a, int b) { return (int)a + b; }
int cut_lea(long a, long b) { long x = a * b; return (int)x + 5 + (int)b; }
int cut_div(long a, int b) { long x = a * 3; return (int)x / b; }
long part_byte(long a) { *(char *)&a = 0; return a; }
unsigned part_word(unsigned b) { return (b & 0xFFFF0000) | 0x1234; }
long zeros_above(signed char c) { return (long)(unsigned)c; }
long zero_sign(int a) { unsigned b = (unsigned)a; return (long)b; }
long zero_add(int a, int b) { return (long)(unsigned)(a + b); }
long zero_neg(int a) { return a ? 4294967295L : 0; }
unsigned long uneg(void) { return 0xFFFFFFF0u; }
long widen_var(int a) { int b = a * 3; long c = b; return c * 5; }
long udiv_wide(unsigned a, unsigned b) { return a / b; }
unsigned mask(unsigned long a) { return (a & 0x7F) != 0; }
int mask_byte(long a) { long b = a * 7; if (b & 8) return 1; return 2; }
int mask_top(long a) { long b = a * 7; if (b & 0x80) return 1; return 2; }
int mask_word(long a) { long b = a * 7; if (b & 0x4000) return 1; return 2; }
int first_s(long a) { return a < 0; }
int neg_jump(long a) { a -= 7; if (a < 0) return 3; return 4; }
int test_sign(long a) { long b = a * 9; if (b < 0) return 3; return 4; }
int unsigned_cmp(unsigned a, unsigned b) { if (a > b) return 1; return 2; }
int byte_cmp(unsigned char *s) { unsigned char c = s[1]; if (c > 'x') return 1; return c; }
int letter(char *s) { char c = *s; if (c == 'q') return 1; if (c > 'x') return 2; return 3; }
long high_u(unsigned long a, unsigned long b) { return (long)(((unsigned __int128)a * b) >> 64); }
long high_s(long a, long b) { return (long)(((__int128)a * b) >> 64); }
double mean(double a, double b) { return (a + b) / 2; }
float meanf(float a, float b) { return (a + b) / 2; }
double from_int(int a, long b) { return (double)a + (double)b; }
float from_intf(int a, long b) { return (float)a * (float)b; }
double grow(float a) { return (double)a * 2; }
float shrink(double a) { return (float)a + 1; }
float zero_f(void) { return 0; }
double pick(double a, double b) { return a > b ? a : b; }
float floats(float *f, long n) { float s = 0; long i; for (i = 0; i < n; i++) s += f[i]; return s; }
long helper(long a, long b) { return a * b + 1; }
unsigned uhelper(unsigned a) { return a * 7; }
Item *ihelper(Item *i) { return i + 2; }
double dhelper(double d) { return d * 3; }
long calls(long a) { return helper(a, 3) + 2; }
unsigned ucalls(unsigned a) { return uhelper(a) >> 3; }
long icalls(Item *i) { return ihelper(i)->price; }
double dcalls(double d) { return dhelper(d) + 1; }
int three(long a, long b, int c) { long x = a * b; if (x > 9) return c * 100; return 4; }
int xor_old(long a, long b, int c) { long x = a / b; if (x > 9) return c * 19; return (int)c; }
short shorts(short a, short b) { return a + b; }
long signed_shift(long a, unsigned long b) { return (a >> 3) + (long)(b >> 5); }
long shift_none(long *p) { return (p[0] * 3) >> 2; }
unsigned long shift_u(unsigned long *p) { return (p[0] * 3) >> 2; }
int copies(int a, int b) { int c = a; a = b; b = c; while (a-- > 0) b += a ^ c; return b; }
int logic(int a, int b) { return (a & b) | (a ^ 5); }
END
# (and what gcc seldom writes, each with parameters of 64, 32 and 8 bits)
cat > "$t/work/typed.c" << 'END'
__asm__(".macro ud2\n.endm");
#define ONE(TYPE, NAME, TEXT) __attribute__((naked)) TYPE NAME(TYPE a, TYPE b) { __asm__(TEXT); }
#define ASM(NAME, TEXT) ONE(long, NAME, TEXT) ONE(int, NAME##_int, TEXT) ONE(unsigned char, NAME##_byte, TEXT)
typedef struct Item { long price; long count; } Item;
typedef struct readsome { long price; long count; } readsome;
#define AI(NAME, TEXT) __attribute__((naked)) long NAME(Item *it, long n, long m) { __asm__(TEXT); }
long odd_name(struct readsome *r, long n) { return r[n].count; }
AI(f_places_on, "mov 24(%rdi,%rsi,8), %rax; ret")
long places_on(long *p, long n) { return p[n + 3]; }
AI(flags_fall, "cmp %rdx, %rsi; jge 1f; add %rdx, %rsi; mov %rsi, %rax; ret; 1: je 2f; mov $3, %eax; ret; 2: mov $4, %eax; ret")
AI(flags_jump, "cmp %rdx, %rsi; jge 1f; je 2f; add %rdx, %rsi; mov %rsi, %rax; ret; 1: jne 2f; mov $3, %eax; ret; 2: mov $4, %eax; ret")
AI(f_addr, "mov %rsi, %rax; shl $4, %rax; add %rdi, %rax; mov (%rax), %rax; ret")
AI(f_addr_named, "mov %rsi, %rdx; shl $4, %rdx; add %rdi, %rdx; mov 8(%rdx), %rax; ret")
AI(f_wrong_size, "mov %rsi, %rax; shl $5, %rax; add %rdi, %rax; mov (%rax), %rax; ret")
AI(f_three, "mov %rsi, %rax; shl $3, %rax; add %rdi, %rax; mov (%rax), %rax; ret")
AI(f_low, "mov %esi, %eax; shl $4, %rax; add %rdi, %rax; mov (%rax), %rax; ret")
AI(f_addl, "mov %rsi, %rax; shl $4, %rax; add %edi, %eax; ret")
AI(f_other_reg, "mov %rsi, %rax; shl $4, %rdx; add %rdi, %rax; mov (%rax), %rax; ret")
AI(f_number, "mov %rdx, %rax; shl $4, %rax; add %rsi, %rax; ret")
AI(f_block, "mov %rsi, %rax; shl $4, %rax; test %rdx, %rdx; je 1f; inc %rdx; 1: mov (%rdi,%rax,1), %rax; ret")
AI(f_block2, "mov %rsi, %rax; shl $4, %rax; 1: add %rdi, %rax; dec %rdx; jne 1b; ret")
AI(f_first, "mov %rsi, %rax; 1: shl $4, %rax; dec %rdx; jne 1b; mov (%rdi,%rax), %rax; ret")
AI(f_scale2, "mov %rsi, %rax; shl $4, %rax; mov (%rdi,%rax,2), %rax; ret")
AI(f_alone, "mov %rsi, %rax; shl $4, %rax; mov (%rax), %rdx; mov %rdx, %rax; ret")
AI(f_base, "mov %rsi, %rax; shl $4, %rax; mov (%rax,%rdi,1), %rax; ret")
AI(f_numbase, "mov %rsi, %rax; shl $4, %rax; mov (%rdx,%rax,1), %rax; ret")
AI(f_nobase, "mov %rsi, %rax; shl $4, %rax; mov 0(,%rax,1), %rax; ret")
AI(f_changed, "mov %rsi, %rax; shl $4, %rax; inc %rsi; mov (%rdi,%rax,1), %rax; ret")
AI(f_new_index, "mov %rsi, %rax; shl $4, %rax; mov %rdx, %rsi; mov (%rdi,%rax,1), %rax; ret")
AI(f_two, "mov %rsi, %rcx; shl $4, %rcx; mov 8(%rdi,%rcx,1), %rax; add (%rdi,%rcx,1), %rax; ret")
AI(f_two_bad, "mov %rsi, %rcx; shl $4, %rcx; mov 8(%rdi,%rcx,1), %rax; add %rcx, %rax; ret")
AI(f_unread, "mov %rsi, %rcx; shl $4, %rcx; mov %rdi, %rax; ret")
AI(f_twelve, "mov %rsi, %rcx; shl $13, %rcx; mov (%rdi,%rcx,1), %rax; ret")
AI(f_pointer, "mov %rdi, %rcx; shl $4, %rcx; mov (%rdi,%rcx,1), %rax; ret")
AI(f_twice, "mov %rsi, %rcx; shl $4, %rcx; mov (%rdi,%rcx,1), %r8; mov %rdx, %rcx; shl $4, %rcx; mov (%rdi,%rcx,1), %rax; add %r8, %rax; ret")
AI(f_skip, "mov %rsi, %rcx; sal $4, %rcx; mov %rcx, %rcx; mov (%rdi,%rcx,1), %rax; ret")
AI(lea_index, "lea (%rsi,%rdi,1), %rax; mov (%rax), %rax; ret")
AI(lea_number, "lea 8(%rsi,%rdx,1), %rax; ret")
AI(lea_none, "lea 0(,%rsi,8), %rax; ret")
AI(chain, "mov %rdi, %rax; mov %rax, %rcx; mov %rcx, %r8; mov %r8, %r9; mov (%r9), %rax; ret")
AI(chain_back, "jmp 5f; 1: mov (%r8), %rax; ret; 2: mov %r9, %r8; jmp 1b; 3: mov %r10, %r9; jmp 2b; 4: mov %r11, %r10; jmp 3b; 6: mov %rcx, %r11; jmp 4b; 7: mov %rax, %rcx; jmp 6b; 5: mov %rdi, %rax; jmp 7b")
ASM(sar_u, "mov %rdi, %rax; sar $3, %rax; ret")
ASM(shr_cl, "mov %rsi, %rcx; shr %cl, %rdi; mov %rdi, %rax; ret")
ASM(sar_mem, "mov %rsi, %rcx; sarq %cl, (%rdi); mov %rdi, %rax; ret")
ASM(shr_one, "imul %rdi, %rsi; mov %rsi, %rax; shr %rax; ret")
ASM(div_zeroed, "mov %rdi, %rax; xor %edx, %edx; div %rsi; ret")
ASM(div_mem, "mov %rdi, %rax; mov $0, %edx; divq (%rsi); ret")
ASM(div_mem32, "mov %rdi, %rax; mov $0, %edx; divl (%rsi); ret")
ASM(div_both, "imul %rdi, %rsi; mov %rsi, %rax; mov $0, %edx; div %rdi; add %rdx, %rax; ret")
ASM(div_32, "imul %rdi, %rsi; mov %rsi, %rax; mov $0, %edx; div %edi; ret")
ASM(div_32_wide, "mov %edi, %eax; mov $0, %edx; div %esi; ret")
ASM(idiv_32_wide, "mov %edi, %eax; cltd; idiv %esi; ret")
ASM(idiv_rem_wide, "mov %edi, %eax; cltd; idiv %esi; mov %rdx, %rax; ret")
ASM(div_8, "mov %edi, %eax; div %sil; ret")
ASM(div_16, "mov %edi, %eax; mov $0, %edx; div %si; ret")
ASM(mul_mem, "mov %rdi, %rax; mulq (%rsi); mov %rdx, %rax; ret")
ASM(div_by_three, "mov %rdi, %rax; movabs $0xAAAAAAAAAAAAAAAB, %rcx; mul %rcx; shr %rdx; mov %rdx, %rax; ret")
ASM(factor_again, "movabs $0xAAAAAAAAAAAAAAAB, %rcx; mov %rsi, %rcx; mov %rdi, %rax; mul %rcx; shr %rdx; mov %rdx, %rax; ret")
ASM(factor_added, "movabs $0xAAAAAAAAAAAAAAAB, %rcx; add %rsi, %rcx; mov %rdi, %rax; mul %rcx; shr %rdx; mov %rdx, %rax; ret")
ASM(name_added, "mov %rdi, %rax; add %rsi, %rax; movabs $0xAAAAAAAAAAAAAAAB, %rcx; mul %rcx; shr %rdx; mov %rdx, %rax; ret")
ASM(mul_one, "mov %rdi, %rax; mul %rsi; mov %rdx, %rax; ret")
ASM(imul_one, "mov %rdi, %rax; imul %rsi; mov %rdx, %rax; ret")
ASM(mul_low, "mov %rdi, %rax; mul %esi; mov %edx, %eax; ret")
ASM(imul_two, "imul %rdi, %rsi; mov %rsi, %rax; ret")
ASM(imul_free, "imul $9, %edi, %ecx; mov %ecx, %eax; ret")
ASM(imul_mem, "imul $9, (%rdi), %rcx; mov %rcx, %rax; ret")
ASM(imul_same, "imul %rsi, %rdi; imul $9, %edi, %edi; mov %rdi, %rax; ret")
ASM(xor_zero, "xor %eax, %eax; ret")
ASM(xor_after, "imul %rsi, %rdi; mov %rdi, %rax; xor %eax, %eax; ret")
ASM(xor_low, "mov %rdi, %rcx; xor %esi, %ecx; mov %rcx, %rax; ret")
ASM(xor_two, "mov %edi, %ecx; xor %esi, %ecx; mov %rcx, %rax; ret")
ASM(neg_low, "mov %edi, %ecx; neg %ecx; mov %rcx, %rax; ret")
ASM(mov_minus, "mov $-5, %ecx; mov %rcx, %rax; ret")
ASM(movl_minus, "movl $-5, %ecx; add %rdi, %rcx; mov %rcx, %rax; ret")
ASM(mov_zero, "movl $0, %ecx; add %rdi, %rcx; mov %rcx, %rax; ret")
ASM(mov_byte, "mov %dil, %cl; add %rcx, %rsi; mov %rsi, %rax; ret")
ASM(mov_word, "mov %di, %cx; mov %ecx, %eax; ret")
ASM(mov_byte_only, "mov %dil, %cl; mov %cl, (%rsi); mov $0, %eax; ret")
ASM(movz_zeros, "movzbl %dil, %ecx; add %rsi, %rcx; mov %rcx, %rax; ret")
ASM(movs_zeros, "movsbl %dil, %ecx; add %rsi, %rcx; mov %rcx, %rax; ret")
ASM(movs_whole, "movslq %edi, %rcx; add %rsi, %rcx; mov %rcx, %rax; ret")
ASM(movz_reg, "imul %rdi, %rsi; movzbl %sil, %eax; ret")
ASM(movz_first, "mov (%rdi), %cl; movzbl %cl, %eax; ret")
ASM(movs_first, "mov (%rdi), %cl; movsbl %cl, %eax; ret")
ASM(lea_low, "imul %rdi, %rsi; lea 5(%rsi), %eax; ret")
ASM(lea_low_index, "imul %rdi, %rsi; mov (%rdi), %ecx; lea 5(%ecx,%esi,2), %eax; ret")
ASM(lea_same, "imul %rdi, %rsi; lea 5(%esi), %esi; mov %esi, %eax; ret")
ASM(lea_zeros, "mov (%rdi), %ecx; lea 5(%ecx), %edx; add %rdx, %rsi; mov %rsi, %rax; ret")
ASM(lea_word, "imul %rdi, %rsi; lea 5(%rsi), %ax; ret")
ASM(test_mask, "imul %rdi, %rsi; test $0x40, %sil; je 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(test_top, "imul %rdi, %rsi; test $0x80, %sil; je 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(test_mask32, "imul %rdi, %rsi; test $0x7fffffff, %esi; js 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(test_reg, "mov (%rdi), %rcx; test %rcx, %rcx; jns 1f; mov %rcx, %rax; ret; 1: mov $2, %eax; ret")
ASM(cmp_u, "mov (%rdi), %rcx; mov (%rsi), %rdx; cmp %rcx, %rdx; jbe 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(cmp_mem, "mov (%rdi), %rcx; cmp (%rsi), %rcx; jae 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(cmp_equal, "mov (%rdi), %rcx; cmp %rsi, %rcx; je 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(cmp_set, "mov (%rdi), %rcx; mov (%rsi), %rdx; cmp %rcx, %rdx; seta %al; movzbl %al, %eax; ret")
ASM(cmp_last, "mov (%rdi), %cl; cmp $5, %cl; jb 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(byte_text, "mov (%rdi), %cl; mov %cl, (%rsi); mov %rdi, %rax; ret")
ASM(byte_alu, "imul %rdi, %rsi; add %sil, (%rdi); mov %rdi, %rax; ret")
ASM(shift_count, "imul %rdi, %rsi; mov %rsi, %rcx; mov %rdi, %rax; shl %cl, %rax; ret")
ASM(shift_in_rcx, "mov (%rdi), %rcx; shl $3, %ecx; mov %ecx, %eax; ret")
ASM(first_sign, "mov (%rdi), %rcx; mov %rcx, %rdx; sar $3, %rcx; shr $3, %rdx; add %rcx, %rdx; mov %rdx, %rax; ret")
ASM(joined, "mov (%rdi), %rcx; mov (%rsi), %rdx; and %rcx, %rdx; mov (%rdi), %r8; or %rdx, %r8; shr $3, %r8; mov (%rdi), %r9; sub %r8, %r9; mov %r9, %rax; ret")
ASM(widths_differ, "mov (%rdi), %ecx; mov (%rsi), %edx; test %ecx, %edx; mov %ecx, %eax; ret")
ASM(whole_signed, "mov (%rdi), %ecx; mov %ecx, (%rsi); lea (%rdi,%rcx), %rax; ret")
ASM(sbb_low, "imul %rdi, %rsi; mov %rsi, %rax; sbb %edi, %eax; ret")
__attribute__((naked)) double d1(double a, double b) { __asm__("movapd %xmm0, %xmm3; addsd %xmm1, %xmm3; movapd %xmm3, %xmm0; ret"); }
__attribute__((naked)) float d2(float a, float b) { __asm__("movaps %xmm0, %xmm3; addss %xmm1, %xmm3; cvtsi2ssq %rdi, %xmm4; xorps %xmm6, %xmm6; pxor %xmm7, %xmm7; movss %xmm3, %xmm0; ret"); }
__attribute__((naked)) double d3(double a, double b) { __asm__("cvtsi2sdq %rdi, %xmm4; cvtss2sd %xmm1, %xmm5; cvtsd2ss %xmm1, %xmm6; movq %rdi, %xmm8; movss (%rdi), %xmm9; addsd %xmm4, %xmm0; ret"); }
ASM(byte_jl, "mov (%rdi), %cl; cmp $5, %cl; jl 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(whole_jl, "mov (%rdi), %rcx; cmp %rcx, (%rsi); jl 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(byte_jle, "mov (%rdi), %cl; cmp $5, %cl; jle 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(whole_jle, "mov (%rdi), %rcx; cmp %rcx, (%rsi); jle 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(byte_jg, "mov (%rdi), %cl; cmp $5, %cl; jg 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(whole_jg, "mov (%rdi), %rcx; cmp %rcx, (%rsi); jg 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(byte_jge, "mov (%rdi), %cl; cmp $5, %cl; jge 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(whole_jge, "mov (%rdi), %rcx; cmp %rcx, (%rsi); jge 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(byte_js, "mov (%rdi), %cl; cmp $5, %cl; js 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(whole_js, "mov (%rdi), %rcx; cmp %rcx, (%rsi); js 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(byte_jns, "mov (%rdi), %cl; cmp $5, %cl; jns 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(whole_jns, "mov (%rdi), %rcx; cmp %rcx, (%rsi); jns 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(byte_jb, "mov (%rdi), %cl; cmp $5, %cl; jb 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(whole_jb, "mov (%rdi), %rcx; cmp %rcx, (%rsi); jb 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(byte_jbe, "mov (%rdi), %cl; cmp $5, %cl; jbe 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(whole_jbe, "mov (%rdi), %rcx; cmp %rcx, (%rsi); jbe 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(byte_ja, "mov (%rdi), %cl; cmp $5, %cl; ja 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(whole_ja, "mov (%rdi), %rcx; cmp %rcx, (%rsi); ja 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(byte_jae, "mov (%rdi), %cl; cmp $5, %cl; jae 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(whole_jae, "mov (%rdi), %rcx; cmp %rcx, (%rsi); jae 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(byte_jo, "mov (%rdi), %cl; cmp $5, %cl; jo 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(whole_jo, "mov (%rdi), %rcx; cmp %rcx, (%rsi); jo 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(byte_jno, "mov (%rdi), %cl; cmp $5, %cl; jno 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(whole_jno, "mov (%rdi), %rcx; cmp %rcx, (%rsi); jno 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(byte_jp, "mov (%rdi), %cl; cmp $5, %cl; jp 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(whole_jp, "mov (%rdi), %rcx; cmp %rcx, (%rsi); jp 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(byte_je, "mov (%rdi), %cl; cmp $5, %cl; je 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
ASM(whole_je, "mov (%rdi), %rcx; cmp %rcx, (%rsi); je 1f; mov $1, %eax; ret; 1: mov $2, %eax; ret")
typedef struct Page { long n[1]; char rest[4088]; } Page;
typedef struct Pages { char rest[8192]; } Pages;
typedef struct Two { int x, y; } Two;
#define AT(TYPE, NAME, TEXT) __attribute__((naked)) long NAME(TYPE it, long n, long m) { __asm__(TEXT); }
AT(Two *, size_8, "mov %rsi, %rcx; shl $3, %rcx; add %rdi, %rcx; mov (%rcx), %rax; ret")
AT(Page *, size_4096, "mov %rsi, %rcx; shl $12, %rcx; add %rdi, %rcx; mov (%rcx), %rax; ret")
AT(Pages *, size_8192, "mov %rsi, %rcx; shl $13, %rcx; add %rdi, %rcx; mov (%rcx), %rax; ret")
AT(Item *, other_sum, "mov %rsi, %rcx; shl $4, %rcx; add %rdi, %rdx; mov (%rdx,%rcx,1), %rax; ret")
AT(Item *, scale_2, "mov %rsi, %rcx; shl $4, %rcx; mov (%rdi,%rcx,2), %rax; ret")
AT(Item *, no_base, "mov %rsi, %rcx; shl $4, %rcx; mov 0(,%rcx,1), %rax; ret")
AT(Item *, base_in_rax, "mov %rdi, %rax; mov %rsi, %rcx; shl $4, %rcx; mov (%rax,%rcx,1), %rax; ret")
AT(Item *, other_index, "mov %rsi, %rcx; shl $4, %rcx; mov (%rdi,%rcx,1), %rax; add (%rdi,%rdx,1), %rax; ret")
AT(Item *, both_in_one, "mov %rsi, %rcx; shl $4, %rcx; mov %rcx, (%rdi,%rcx,1); mov $0, %eax; ret")
AT(Item *, lea_rax_index, "mov %rdi, %rax; lea (%rsi,%rax,1), %rcx; mov (%rcx), %rax; ret")
AT(char **, load_by_index, "mov (%rsi,%rdi,1), %rax; ret")
AT(char **, load_by_base, "mov (%rdi,%rsi,1), %rax; ret")
unsigned unsigned_one(void) { return 5; }
signed char signed_one(void) { return 5; }
ASM(from_unsigned, "push %rbx; mov (%rdi), %ebx; call unsigned_one; add %ebx, %eax; pop %rbx; ret")
ASM(from_signed, "push %rbx; mov (%rdi), %bl; call signed_one; add %bl, %al; mov $0, %eax; pop %rbx; ret")
ASM(jump_decides, "push %rbx; mov (%rdi), %ebx; cmp $5, %ebx; jl 1f; inc %ebx; 1: call unsigned_one; add %ebx, %eax; mov $0, %eax; pop %rbx; ret")
ONE(short, div_short, "mov %di, %ax; mov $0, %dx; div %si; mov %eax, %ecx; mov $0, %eax; ret")
__attribute__((naked)) float from_memory(int *a) { __asm__("cvtsi2ssl (%rdi), %xmm3; cvtsi2ssq (%rdi), %xmm0; ret"); }
END
mine && both "the types of what is written by hand" 0 typed.c
if mine; then
    both "the types of the values" 0 types.c
    # (a multiply with three operands only writes its last)
    ! grep -q 'no types.*imull \$[0-9]*, %[a-z]*, %eax reads the low 32 bits of rax' "$t/j.out" || bad "a multiply counts what it writes as read"
    while read -r line; do
        grep -qF "$line" "$t/j.out" || bad "no value or refusal with: $line"
    done << 'END'
leaves a quotient of 64 bits, and only the low 32 are used
leaves a remainder of 64 bits, and only the low 32 are used
changes only the low 8 bits of rax and keeps the rest, and 64 bits are read after it
writes the low 32 bits of rax and zeros above them, and 64 bits are read after it
reads the low 32 bits of rdi, last written as 64 bits
reads the low 8 bits of rax, last written as 64 bits
  folded
scales 5 at 0
widened to 64 bits
"*Item"
"f32"
"reads *u8"
END
fi
cd "$root" || exit 2
fi

# ---- What gcc makes of C, the largest files first
for f in $(ls -S src/*.c tests/tools/*.c); do
    # (JP10_LEARN_SHORT=1 leaves them out, for a run of broken copies; with work also most
    # of the random functions and the damaged text, which no copy of learn.j10 needs)
    [ -z "$short" ] || break
    # (the gcc of the computer may take none of it as it is: then the messages are compared)
    mine && both "$f" any "$f" '-DJP10_SYSCALLS="none"' -std=gnu99
done
for f in learn/*.c tests/learn/*.c; do
    status=0
    [ "$f" != tests/learn/broken.c ] || status=1
    mine && both "$f" "$status" "$f"
done
for seed in 1 2 3 4; do
    [ "${pair#learn}$short" != work1 ] && [ $pair$short != command1 ] || [ $seed -le 1 ] || break
    for kind in "" copies; do
        mine || continue
        mkdir "$t/r$seed$kind"
        tests/tools/cgen "$t/r$seed$kind" 500 "$seed" $kind > /dev/null || bad "cgen $seed $kind"
        both "500 random functions, seed $seed $kind" 0 "$t/r$seed$kind/rnd.c"
    done
done

# ---- One small file with some of everything, for the rest
cat > "$t/work/t.c" << 'END'
#include <stdio.h>
#include <string.h>
typedef struct item { long key; int price; char name[12]; struct item *next; } item;
typedef const unsigned char *Text;
long counter;
static const double table[4] = { 1.5, 2.5, 3.5, 4.5 };
long sum(item *it, long n) { long s = 0; for (long i = 0; i < n; i++) { s += it[i].price * 3 + it->key; } return s; }
int say(Text s, int n)
{
    if (n > 3) { printf("n is %d\n", n); counter += strlen((const char *)s); }
    return s[n] & 0x7F;
}
double pick(int k, double x) { return table[k & 3] * x + (unsigned)k / 7; }
long hash(unsigned char *p, unsigned long b, short c) { p[3] = (unsigned char)c; return (long)(b & 0xFFFFFFFFFFFFFF00ul) ^ -5; }
#ifdef MORE
int more(int a) { return a + MORE; }
#endif
END
cd "$t/work" || exit 2
cp t.c "a b.c"
cp t.c "it's.c"
cp t.c noend
mkdir sub
cp t.c sub/t.c
mine && both "an option" 0 t.c -DMORE=3
# An inline function with code of its own: that entry has no name, but points to the one that
# has it.  The variables of a function put into it are not its own
cat > inline.c << 'END'
#define INLINE inline __attribute__((always_inline))
extern long steep(long start);
extern long outer(long first, char *text);
INLINE long steep(long start) { long high = start * 3; if (start > 4) { long more = high + start; high = more * more; } return high; }
INLINE long outer(long first, char *text) { long sum = steep(first) + first; { long inner = sum * 5; sum += inner; } return sum + text[first]; }
long third(long at, char *t) { return outer(at, t) * 2; }
int times(int c) { return c * 100; }
END
if mine; then
    both "an inline function, whose own entry has no name" 0 inline.c
    [ $pair = command ] || [ "$(grep -c '^function .*"\(steep\|outer\|third\)"' "$t/j.out")" -ge 3 ] || bad "an inline function without its name: $(grep '^function' "$t/j.out" | tr '\n' ' ')"
fi
# gcc's clone of a function has its name, and another address
cat > clone.c << 'END'
static __attribute__((noinline)) long walk(long *p, long n) { if (p == 0) return 0; long s = 0; for (long i = 0; i < n; i++) { s += p[i] * i; if (s > 1000) s = s / 3; if (s == 77) s = p[0] / (n + 1); } return s; }
long five(long *p) { return walk(p, 5) + 1; }
long any(long *p, long n) { return walk(p, n) * 2; }
END
mine && both "a function and gcc's clone of it" 0 clone.c -fipa-cp -fipa-cp-clone
# (C23 allows it, and only its own function is refused)
printf '%s\n' 'long second(long a, long) { return a * 3; }' 'long after(long a) { return a + 1; }' > unnamed.c
if mine; then
    both "a parameter without a name" 0 unnamed.c -std=gnu23
    [ $pair != learnwork ] || { grep -q 'refused at -1: parameter 2 has no name$' "$t/j.out" && [ "$(grep -c refused "$t/j.out")" = 1 ]; } \
        || bad "a parameter without a name: $(grep refused "$t/j.out")"
fi
# The names: a word of JP10, one of a function of the file, of lib/wide.j10 or like v1, one of
# 70 bytes, and a variable in a second register, for each reason that is given for it
cat > given.c << 'END'
long next(long a) { return a + 1; }
long words(long loop, long rax, long next) { return loop * rax - next; }
long wide(long mul_high_u64, long mul_high_i64) { return mul_high_u64 - mul_high_i64; }
long taken(long v1, long v3) { return (v1 + 5) * (v3 + 7) * (v1 - v3); }
long kept(long n) { return next(n) + n; }
long kept_twice(long n) { long s = next(n); return next(s) + n + s; }
long loop_kept(long loop) { return next(loop) + loop; }
long wants(long n, long d) { long q = n / d; return q + n; }
long leaves(long n, long d) { long q = n / d; long r = n % d; n = r; return q * n + d; }
unsigned long halves(unsigned long n) { unsigned long q = n / 10; return q * 3 + n; }
long after(long n, long d, long e) { long q = n / d; long r = q / e; return r * q + n; }
long remains(long n, long d, long e) { long r = n % d; long s = r / e; return s * r + n; }
long MMMM(long NAME) { return next(NAME) + NAME; }
long gives(long n, long d) { n = n / d; return n * 3 + d; }
unsigned long sevenths(unsigned long n) { n = n / 7; return n * 3; }
long v2(long n) { return (n + 1) * (n + 2) * (n + 3); }
END
sed "s/NAME/mmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmm/g" given.c > named.c
if mine; then
    both "the names given to the values" 0 named.c
    [ $pair != learnwork ] || for says in "is a JP10 word, so" "kept across the call\"" "kept across the calls\"" "wants it" \
        "leaves the remainder" "leaves the quotient" "leaves the top half" "out of rax, which" "no name in the C"; do
        grep -q "^  name .*$says" "$t/j.out" || bad "the names given to the values: none $says"
    done
fi
# What folds into another line, and what must not: a value that is read again, one from another
# block, an argument that is there already
cat > folds.c << 'END'
#include <stdio.h>
#include <math.h>
long next(long a) { return a + 1; }
long add3(long a, long b, long c) { return a + b * c; }
double mean(double a, double b) { return (a + b) / 2; }
struct pair { long a, b; };
long indexed(struct pair *p, long i) { return add3(p[i].b, 5, 6); }
long indexed2(struct pair *p, long i) { return add3(5, 6, p[i].b); }
long indexed3(struct pair *p, long i) { return add3(5, p[i].b, 6); }
long constants(void) { return add3(1, 2, 3); }
long turned(long a, long b, long c) { return add3(c, a, b); }
long there(long a, long b) { return add3(a, b, 7); }
long twice(long a) { long b = a * 3; next(b); return next(b) + b; }
long stored(long *to, long a) { long b = next(a); *to = b; return next(b) * b; }
long result(long a) { long b = next(a); long c = next(5); return b * c; }
int small(int a) { int b = (int)next(a); next(1); return b; }
double decimals(double a, double b) { return mean(b, a) + mean(a, 1.5); }
double kept(double a) { double b = mean(a, a); return b + mean(b, a); }
void says(long a, double b) { printf("%ld %f\n", a, b); }
void counts(long a) { printf("%ld\n", a); }
double root(double a) { return sqrt(a) + pow(a, 2.5); }
long divides(long a, long b) { return a / b + a % b; }
int divides32(int a, int b) { return a / b; }
unsigned long whole(unsigned long a, unsigned long b) { return a / b; }
unsigned whole32(unsigned a, unsigned b) { return a % b; }
unsigned long zero_read(unsigned long a, unsigned long b, unsigned long *to) { unsigned long z = 0; *to = z; return a / b + z; }
unsigned long tenth(unsigned long a) { return a / 10; }
long tenth_signed(long a) { return a / 10; }
unsigned long two_tenths(unsigned long a, unsigned long b) { return a / 10 + b / 10; }
unsigned long top(unsigned long a, unsigned long b) { return (unsigned __int128)a * b >> 64; }
long top_signed(long a, long b) { return (__int128)a * b >> 64; }
unsigned long squared(unsigned long a) { return (unsigned __int128)a * a >> 64; }
long choose(long a, long b) { long c = 4; if (a > b) c = 9; return add3(a, c, b); }
END
mine && both "what folds into another line" 0 folds.c
# Each kind of line, and the reasons there is none
cat > lines2.c << 'END'
struct item { long key; int count; short small; unsigned char flag; double price; struct item *next; };
long widens(int a) { return a; }
unsigned long widens_u(int a) { return a; }
unsigned long widens_var(int a, unsigned long b) { unsigned long c = a; return c * b; }
unsigned long small_signed(struct item *p) { return p->small; }
int same_bits(unsigned a) { return a; }
unsigned long as_unsigned(long a, long b) { return a * b; }
long pointer_out(long *p, long i) { return *(p + i); }
long *place(long *p, long i) { return p + i; }
struct item *place2(struct item *p, long i) { return p + i; }
struct item *place3(struct item *p, long i) { struct item *q = p + i; q->key = i; return q; }
long *past(long *p) { return p + 3; }
char *before(char *p) { return p - 1; }
long lea1(long a, long b) { return a + b; }
long lea2(long a, long b) { return a + b * 4 - 7; }
long lea3(long a) { return a * 9; }
long lea4(long a) { return a * 8 + 5; }
long lea5(long a) { return a * 5 + 1; }
unsigned lea32(unsigned a, unsigned b) { return a + b * 2 + 1; }
long both_ways(long a, long b) { long c = a; a = a * 3 + b; return a ^ c; }
unsigned long shifts(unsigned long a, int n) { return (a << n) ^ (a >> 3) ^ (a >> n); }
long shifts_signed(long a, int n) { return (a >> n) + (a >> 1); }
unsigned rolls(unsigned a, unsigned n) { return (a << (n & 31)) | (a >> (-n & 31)); }
unsigned long rolls64(unsigned long a) { return (a << 13) | (a >> 51); }
unsigned long rolls_kept(unsigned long a, unsigned n) { return ((a << (n & 63)) | (a >> (-n & 63))) + n; }
void steps(struct item *p) { p->key++; p->count--; p->key = -p->key; p->count = ~p->count; p->key += 5; p->key -= p->count; p->small |= 3; p->flag ^= 1; }
long negs(long a, long b) { a = -a; b = ~b; a &= b; a |= 12; return a - b; }
long times(long a, long b) { return a * 100 + b * 7; }
unsigned long below(unsigned long a) { return a - 5; }
unsigned long mask(unsigned long a) { return a & -16; }
long apart(long *p, long *q) { return p - q; }
long parts(long a, long b, long *left) { *left = a % b; return a / b; }
long left_only(long a, long b) { return a % b; }
unsigned long divides_u(unsigned long a, unsigned long b, unsigned long c) { return a / b + a % c + a; }
long divides_mem(long a, struct item *p) { return a / p->key; }
int is_less(long a, long b) { return a < b; }
int is_below(unsigned long a, unsigned long b) { return a <= b; }
int is_same(struct item *a, struct item *b) { return a == b; }
int is_zero(long a) { return a == 0; }
unsigned char byte_less(long a, long b) { return a < b; }
unsigned char byte_dec(double a, double b) { return a < b; }
unsigned char byte_dec2(double a, double b) { return a == b; }
unsigned char byte_dec3(double a, double b) { return a >= b; }
double to_double(long a) { return a; }
double to_double2(int a) { return a * 0.5; }
double to_double3(unsigned long a) { return a; }
float to_float(int a) { return a; }
double from_mem(struct item *p) { return p->count; }
double half(double a) { return -a / 2; }
double zero(void) { return 0.0; }
double sums(double *p, long n) { double s = 0; long i; for (i = 0; i < n; i++) s += p[i] * p[i]; return s; }
void sets(double *p, double a) { p[0] = a; p[1] = 0.0; p[2] = 1.5; }
long truncs(double a) { return (long)a; }
const char *words(void) { return "words"; }
static long count;
long counts(void) { return ++count; }
long *where(void) { return &count; }
int cuts(long a) { return a; }
int cuts2(long a, long b) { return a * b; }
char text_at(const char *s, long i) { return s[i]; }
long huge(void) { return 0x123456789abcdef0; }
unsigned long huge_u(void) { return 0xfedcba9876543210; }
long minus(void) { return -300; }
void nothing(void) { }
END
mine && both "each kind of line" any lines2.c
# Loops, ifs and what gcc's jumps become
cat > shape.c << 'END'
long next(long a);
struct list { struct list *next; long key; };
long sum(long n) { long s = 0, i; for (i = 0; i < n; i++) s += i; return s; }
long down(long n) { long s = 0; while (n > 0) { s ^= n; n--; } return s; }
long until(long n) { do n -= 3; while (n > 9); return n; }
long skips(long *p, long n) { long s = 0, i; for (i = 0; i < n; i++) { if (p[i] < 0) continue; if (p[i] == 99) break; s += p[i]; } return s; }
long nested(long *p, long n) { long s = 0, i, j; for (i = 0; i < n; i++) for (j = 0; j < n; j++) s += p[i] * p[j]; return s; }
long out_of(long *p, long n) { long s = 0, i, j; for (i = 0; i < n; i++) { for (j = 0; j < n; j++) { if (p[i] == p[j] * 3) goto done; s += p[j]; } s ^= i; } done: return s * 5 + s % 7; }
long next_of(long *p, long n) { long s = 0, i, j; for (i = 0; i < n; i++) { for (j = 0; j < n; j++) { if (p[j] == i) goto more; s += p[j]; } s ^= i; more:; } return s; }
long do_next(long *p, long n) { long s = 0, i = 0, j; do { for (j = 0; j < 9; j++) { if (p[j] == i) goto more; s += p[j]; } s ^= i; more: i++; } while (i < n); return s; }
long three(long *p, long n) { long s = 0, i, j, k; for (i = 0; i < n; i++) for (j = 0; j < n; j++) { for (k = 0; k < n; k++) { if (p[k] == 7) goto out; if (p[k] == 8) goto mid; s += p[k]; } mid: s *= 3; } out: return s; }
long forever(long a) { for (;;) { a = a * 3 + 1; if (a > 1000) return a; if (a & 1) a ^= 5; } }
long early(long a) { if (a < 0) return -1; if (a == 0) return 0; if (a > 100) return 100; return a * 2; }
long early2(long a, long *p) { if (p == 0) return 0; if (!a) return *p; *p = a; return a; }
long either(long a, long b) { long c; if (a > b) c = a - 3; else c = b ^ 5; return c ^ a; }
long chain(long a) { long c; if (a == 1) c = 10; else if (a == 2) c = 25; else if (a == 5) c = 7; else c = a * a; return c + 1; }
unsigned long below(unsigned long a, unsigned long b) { if (a < b) a += b; if (a >= 10) b ^= a; return a - b; }
long and_or(long a, long b, long c) { if ((a > 0 && b > 0) || c == 3) a ^= b; if (a && (b || c)) b += 9; return a * b; }
int three_ways(long a, long b) { if (a < b) return -1; if (a == b) return 0; return 1; }
long one_compare(long a, long b) { long c = 1; if (a == 5) c = b; else if (a > 5) c = b * 3; return c; }
long bits(int a) { if (a == 1 || a == 3 || a == 5 || a == 40) return 9; return a; }
long bits2(int a, long b) { if (a != 1 && a != 3 && a != 5 && a != 40) b ^= 77; return b * 3; }
long switched(int a) { long c = 0; switch (a) { case 1: c = 5; break; case 2: c = 9; case 3: c++; break; case 9: return 4; default: c = -a; } return c * 7; }
long length(struct list *p) { long n = 0; while (p) { n++; p = p->next; } return n; }
struct list *find(struct list *p, long key) { while (p != 0 && p->key != key) p = p->next; return p; }
double most(double *p, long n) { double m = p[0]; long i; for (i = 1; i < n; i++) if (p[i] > m) m = p[i]; return m; }
double least(double a, double b) { if (a < b) a = a * 3; return a + b; }
double equals(double a, double b) { if (a == b) a = a * 3; return a + b; }
double differs(double a, double b) { if (a != b) a = a * 3; return a + b; }
double at_most(double a, double b) { if (a <= b) a = a * 3; else a = b - 1; return a + b; }
long dec_loop(double *p, double a) { long i = 0; while (p[i] < a) i++; return i; }
long dec_loop2(double *p, double a) { long i = 0; while (p[i] != a) { if (p[i] == 1.5) break; i++; } return i; }
long dec_return(double a) { if (a > 1.0) return 5; return 6; }
void store(long *p, long n) { long i; for (i = 0; i < n; i++) { if (p[i] > 3) { p[i] = 0; } else { p[i]++; next(i); } } }
void leaves(long *p) { if (*p) return; *p = 5; next(*p); }
long calls(long n) { long i, s = 0; for (i = 0; i < n; i++) if (next(i) > 4) s += next(s); return s; }
long next(long a) { return a + 1; }
long mask(unsigned a, long b) { if (a & 8) b++; if ((a & 7) == 0) b ^= 3; return b * a; }
long after_sub(long a, long b) { a -= b; if (a) b++; if (a < 0) b ^= 4; return a * b; }
long same_place(long a, long b) { while (a > 0) { if (b > a) { b -= 3; if (b == 7) goto over; } else { a--; if (a == b) goto over; } b++; } return b; over: b *= a; return b ^ 3; }
END
mine && both "loops and ifs" any shape.c
mine && both "loops and ifs, with more moves and sets for jumps" any shape.c -fif-conversion -fif-conversion2
# A test of bits names the last one too, and none for 0
cat > bits.c << 'END'
__asm__(".macro ud2\n.endm");
__attribute__((naked)) long bits_high(int a, long b, long *c) { __asm__("mov $1, %eax; mov %edi, %ecx; shl %cl, %rax; test $0xffffffff80000001, %rax; je 1f; mov %rsi, %rax; ret; 1: mov %rdx, %rax; ret"); }
__attribute__((naked)) long bits_none(int a, long b, long *c) { __asm__("mov $1, %eax; mov %edi, %ecx; shl %cl, %rax; test $0, %rax; je 1f; mov %rsi, %rax; ret; 1: mov %rdx, %rax; ret"); }
__attribute__((naked)) long bits_32(int a, long b, long *c) { __asm__("mov $1, %eax; mov %edi, %ecx; shl %cl, %eax; test $0x80000001, %eax; jne 1f; mov %rsi, %rax; ret; 1: mov %rdx, %rax; ret"); }
END
mine && both "a test of bits" any bits.c
# A C file whose #line is past its end, and one with a function of the library wide
cat > beyond.c << 'END'
#line 3000
long beyond(long a, long b) { long c = a + 1;
 if (c > b) c = b;
 return c * a; }
END
mine && both "a line past the end of the file" 0 beyond.c
cat > highs.c << 'END'
long mul_high_i64(long a) { return a + 1; }
unsigned long top(unsigned long a, unsigned long b) { return (unsigned __int128)a * b >> 64; }
END
mine && both "a name of the library wide" any highs.c
# A library whose last line has no end
if [ $pair != command ] && mine; then
    mkdir lib
    for each in "$root"/lib/*.j10; do
        case $each in */gtk3.j10 | */sdl2.j10) ;; *) printf %s "$(cat "$each")" > "lib/${each##*/}" ;; esac
    done
    cat > unended.c << 'END'
#include <math.h>
#include <stdlib.h>
float plain(float a) { return fabsf(a) + 1; }
END
    cp "$J" beside
    whole=$J J=$t/work/beside
    export JP10_SYSCALLS="$t/work/lib/syscalls.j10"
    both "a library whose last line has no end" 0 unended.c
    unset JP10_SYSCALLS
    J=$whole
fi
# One small function for each rule that the cases above do not reach (the rows of self/broken.sh)
cat > aimed.c << 'END'
__asm__(".macro ud2\n.endm");
#include <string.h>
#include <stdio.h>
#include <stdlib.h>
#include <math.h>
__attribute__((naked)) long aim_1(long a) { __asm__("1: dec %rdi; jne 1b; mov %rdi, %rax; ret"); }
long next_2(long a) { return a + 1; }
long aim_2(long a, long b)
{
long x = next_2(a);
long Ax = x;
Ax++;
x = Ax;
x = next_2(x);
return x;
}
__attribute__((naked)) long aim_3(long a, long b, long c, double x) { __asm__("1: lea (%rsi,%rsi,2), %rsi; dec %rdi; jne 1b; mov %rsi, %rax; ret"); }
void aim_4(double x) { printf("%d %d %d %d %d %f %f %f %f %f %f %f %f\n", 1, 2, 3, 4, 5, x, x, x, x, x, x, x, x); }
__attribute__((naked)) long aim_5(int a, long b, long *c) { __asm__("mov $1, %eax; mov %edi, %ecx; shl %cl, %rax; test $1, %rax; je 1f; mov %rsi, %rax; ret; 1: mov %rdx, %rax; ret"); }
__attribute__((naked)) long aim_6(int a, long b, long *c) { __asm__("mov $2, %eax; mov %edi, %ecx; shl %cl, %rax; test $42, %rax; je 1f; mov %rsi, %rax; ret; 1: mov %rdx, %rax; ret"); }
__attribute__((naked)) long aim_7(long a, long b, long c, long d, long e) { __asm__("1: add %rcx, %r8; rol %cl, %rdi; sub $1, %rsi; jne 1b; mov %rdi, %rax; ret"); }
__attribute__((naked)) unsigned long aim_8(unsigned long a, unsigned long b, unsigned long c, unsigned long d, unsigned long *e) { __asm__("movabs $1, %rcx; mov %rdi, %rax; mul %rcx; shr %rdx; mov %rdx, %rax; ret"); }
__attribute__((naked)) long aim_9(unsigned long a, unsigned long b, unsigned long *c) { __asm__("cmp %rsi, %rdi; jle 1f; mov %rsi, %rax; ret; 1: mov %rdx, %rax; ret"); }
long aim_10(unsigned long b, unsigned long c, unsigned long d)
{
    unsigned long x1 = (c <= 0UL ? ~(c) : (d << 12));
    if ((c & x1) <= b) {
        switch ((((int)b % (int)d) % -3)) {
        case -1:
        case 6:
        case 0: {
            d |= ((x1 & d) | (c >= 0UL ? x1 : c));
            break;
        }
        case 5: {
            b |= (c <= d ? (c == b ? c : b) : x1);
            break;
        }
        default: {
            d += (0 == (int)b ? (c << 63) : d);
        }
        }
        d = ((-5L > 0L) && (d != 0UL) ? (x1 / d) : (c | x1));
    }
    c ^= d;
    return 3L ^ (long)x1;
}
__attribute__((naked)) long aim_11(long nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn, long b) { __asm__("test $5, %rdi; jne 1f; add $3, %rsi; 1: mov %rsi, %rax; ret"); }
struct in_12 { long q, r; };
typedef struct in_12 in_t_12;
struct typed_12 { in_t_12 t; in_t_12 *u; long w; };
__attribute__((naked)) long aim_12(struct typed_12 *p, long b) { __asm__("mov 0(%rdi), %rax; ret"); }
__attribute__((naked)) unsigned long aim_13(unsigned long a, unsigned long b) { __asm__("movabs $0xAAAAAAAAAAAAAAAB, %rcx; mov %rsi, %rcx; mov %rdi, %rax; mul %rcx; shr $1, %rdx; mov %rdx, %rax; ret"); }
__attribute__((naked)) long aim_14(long a, long b, long *p) { __asm__("mov %rdi, %rcx; mov %rsi, %rdx; mov $1, %eax; shl %cl, %rax; test $9, %rax; je 1f; mov $3, %eax; ret; 1: mov $4, %eax; ret"); }
__attribute__((naked)) long aim_15(long a, long b, double *p, double x, double y) { __asm__("1: movapd %xmm0, %xmm0; dec %rdi; jne 1b; ret"); }
long aim_16(long a, long b)
{
    long c =
a
+
b
;
    if (c > b)
    c
    =
    b
    ;
    return
    c
    *
    a
    ;
}
struct c16_17 { long a, b; };
__attribute__((naked)) long aim_17(long a, struct c16_17 *p, struct c16_17 *r, long c, long d) { __asm__("mov %rdi, %rax; shl $4, %rax; add %r8, %rcx; mov (%rsi,%rax), %rdx; mov %rcx, %rax; add %rdx, %rax; ret"); }
struct c_18 { long a, b; };
struct d_18 { long a, b, c_18, d_18; };
__attribute__((naked)) struct c_18 *aim_18(long a, struct c_18 *p, long c_18, long d_18, struct c_18 *e) { __asm__("cmp $5, %rcx; je 1f; mov %rdi, %rax; shl $4, %rax; add %rsi, %rax; jmp 2f; 1: mov %rdx, %rax; mov %rdi, %r10; shl $4, %r10; mov (%rsi,%r10), %rcx; add %rdx, %rax; 2: ret"); }
__attribute__((naked)) int aim_19(long * a, unsigned long b, unsigned long *p) { __asm__("cmp %rsi, %rdi; setl %al; movzbl %al, %eax; ret"); }
long aim_20(long a, long b) { long c = a + 1;
 if (c > b) c = b;
 return c * a; }
unsigned char aim_21(signed char *p, long i) { return p[i]; }
__attribute__((naked)) long aim_22(long a, long b, long *p) { __asm__("lea 8(%rdx,%rdi,8), %rdx; lea (%rdi,%rdi,2), %rsi; shl $2, %rsi; add %rsi, %rdx; mov (%rdx), %eax; add %rdi, %rax; add %rsi, %rax; ret"); }
__attribute__((naked)) long aim_23(long a, long b, int c, long *d) { __asm__("mov %rdi, %rax; cqto; idivq (%rcx); mov %edx, %eax;  ret"); }
__attribute__((naked)) long aim_24(long *p, long b, long c) { __asm__("cmp %rdi, %rdi; je 1f; ja 2f; mov %rsi, %rax; ret; 1: mov %rdx, %rax; ret; 2: mov $5, %eax; ret"); }
__attribute__((naked)) long aim_25(long *p, long b, long c) { __asm__("mov %rdi, %rax; test %rax, (%rdi); je 1f; mov %rsi, %rax; ret; 1: mov %rdx, %rax; ret"); }
long *aim_26(long a) { return (long *)a; }
__attribute__((naked)) long aim_27(double x, double y, long a, long b, double *p) { __asm__("ucomisd %xmm1, %xmm0; setne %al; movzbl %al, %eax; ret"); }
__attribute__((naked)) long aim_28(long *p, long b, long c) { __asm__("cmp %rdi, %rsi; ja 1f; je 2f; mov %rsi, %rax; ret; 1: mov %rdx, %rax; ret; 2: mov $5, %eax; ret"); }
__attribute__((naked)) long aim_29(long *p, long b, long c) { __asm__("mov %rdi, %rax; test $7, %al; je 1f; mov %rsi, %rax; ret; 1: mov %rdx, %rax; ret"); }
__attribute__((naked)) long aim_30(short a, short b, short *p) { __asm__("mov %rdi, %rax; ret"); }
__attribute__((naked)) unsigned long aim_31(unsigned long a, long *b) { __asm__("mov %rdi, %rax; movabs $0x5555555555555556, %r8; mul %r8; shr %cl, %rdx; mov %rdx, %rax; ret"); }
__attribute__((naked)) long * aim_32(long a, long b, long *p) { __asm__("xor %eax, %eax; ret"); }
__attribute__((naked)) unsigned long aim_33(unsigned a, unsigned b, unsigned *p) { __asm__("movslq %edi, %rax; ret"); }
__attribute__((naked)) unsigned aim_34(int a, int b, int *p) { __asm__("movslq %edi, %rax; ret"); }
__attribute__((naked)) int aim_35(int a, int b, int c, int d, int *p) { __asm__("movslq %edi, %rax; xor %edx, %edx; divl %esi; ret"); }
long aim_36(long a) { return a + 1; }
long next_37(long a) { return a + 1; }
__attribute__((naked)) long aim_37(long a, long b) { __asm__("mov next_37, %rax; ret"); }
__attribute__((naked)) long aim_38(long a, long b, long c, long d, long *p) { __asm__("mov $1, %eax; mov %rsi, %rcx; mov %rdi, %rcx; shl %cl, %rax; test $5, %al; je 1f; add %rsi, %rdi; 1: lea 3(%rdi), %rax; ret"); }
__attribute__((naked)) long aim_39(unsigned long a, long *p, long c) { __asm__("mov %rdi, %rax; testq $-5, (%rsi); je 1f; add $3, %rax; 1: ret"); }
unsigned long aim_40(unsigned long a, unsigned long b) { return (unsigned __int128)a * b >> 64; }
__attribute__((naked)) long aim_41(long a, long b, long c, long *p) { __asm__("cmp $3, %rdi; je 1f; mov %rdi, %rax; cqto; idiv %rsi; 1: mov %rdx, %rax; ret"); }
__attribute__((naked)) unsigned long aim_42(int a, int *p, unsigned long c, long d, unsigned long *q) { __asm__("mov %edi, %eax; add %rdx, %rax; ret"); }
__attribute__((naked)) long aim_43(long a, long b, long c, long *p) { __asm__("mov %rsi, %rax; xor %rax, (%rdi); ret"); }
__attribute__((naked)) long aim_44(long a, long b, long c, long *p) { __asm__("100: cmp $1, %rdi; je 102f; 101: add $4, %rsi; test %rdi, %rdi; jge 103f; 102: add $4, %rsi; jne 103f; 103: cmp $5, %rsi; jl 104f; 104: lea (%rdi,%rsi), %rax; ret"); }
__attribute__((naked)) long aim_45(long a, long b, long c, long *p) { __asm__("100: lea (%rdi,%rsi), %rdi; cmp $1, %rdi; jb 103f; 101: test %rdi, %rdi; jne 104f; 102: inc %rdi; jmp 107f; 103: add %rsi, %rdi; cmp %rsi, %rdi; jge 100b; 104: add %rsi, %rdi; cmp $3, %rdi; jb 106f; 105: add $4, %rsi; cmp $7, %rdi; je 106f; 106: add $4, %rsi; je 107f; 107: lea (%rdi,%rsi), %rax; ret"); }
__attribute__((naked)) long aim_46(long a, long b, long c, long *p) { __asm__("100: test %rdi, %rdi; jl 102f; 101: mov %rdi, (%rcx); jmp 103f; 102: lea (%rdi,%rsi), %rdi; cmp %rsi, %rdi; jge 101b; 103: test %rdi, %rdi; jb 104f; 104: mov %rdi, %rax; ret"); }
__attribute__((naked)) long aim_47(long a) { __asm__("101: add $1, %rdi; 102: add $2, %rdi; 103: add $3, %rdi; 104: add $4, %rdi; 105: add $5, %rdi; 106: add $6, %rdi; 107: add $7, %rdi; 108: add $8, %rdi; 109: add $9, %rdi; 110: add $10, %rdi; 111: add $11, %rdi; 112: add $12, %rdi; 113: add $13, %rdi; 114: add $14, %rdi; 115: add $15, %rdi; 116: add $16, %rdi; 117: add $17, %rdi; 118: add $18, %rdi; 119: add $19, %rdi; 120: add $20, %rdi; 121: add $21, %rdi; 122: add $22, %rdi; 123: add $23, %rdi; 124: add $24, %rdi; 125: add $25, %rdi; 126: add $26, %rdi; 127: add $27, %rdi; 128: add $28, %rdi; 129: add $29, %rdi; 130: add $30, %rdi; 131: add $31, %rdi; 132: add $32, %rdi; 133: add $33, %rdi; cmp $33, %rdi; jl 133b; cmp $32, %rdi; jl 132b; cmp $31, %rdi; jl 131b; cmp $30, %rdi; jl 130b; cmp $29, %rdi; jl 129b; cmp $28, %rdi; jl 128b; cmp $27, %rdi; jl 127b; cmp $26, %rdi; jl 126b; cmp $25, %rdi; jl 125b; cmp $24, %rdi; jl 124b; cmp $23, %rdi; jl 123b; cmp $22, %rdi; jl 122b; cmp $21, %rdi; jl 121b; cmp $20, %rdi; jl 120b; cmp $19, %rdi; jl 119b; cmp $18, %rdi; jl 118b; cmp $17, %rdi; jl 117b; cmp $16, %rdi; jl 116b; cmp $15, %rdi; jl 115b; cmp $14, %rdi; jl 114b; cmp $13, %rdi; jl 113b; cmp $12, %rdi; jl 112b; cmp $11, %rdi; jl 111b; cmp $10, %rdi; jl 110b; cmp $9, %rdi; jl 109b; cmp $8, %rdi; jl 108b; cmp $7, %rdi; jl 107b; cmp $6, %rdi; jl 106b; cmp $5, %rdi; jl 105b; cmp $4, %rdi; jl 104b; cmp $3, %rdi; jl 103b; cmp $2, %rdi; jl 102b; cmp $1, %rdi; jl 101b; mov %rdi, %rax; ret"); }
long next_48(long a);
long aim_48(long a, long b, long *p) {
 long c = next_48(a);
 long d = b;
 d = ++c;
 *p = next_48(c);
 return c * d + b;
}
__attribute__((naked)) double aim_49(double a, double b, long c, long *d) { __asm__("ucomisd %xmm1, %xmm0; jae 1f; 2: mov %rdi, (%rsi); mulsd %xmm1, %xmm0; mov %rsi, (%rsi); addsd %xmm1, %xmm0; ret; 1: addsd %xmm1, %xmm0; mulsd %xmm1, %xmm0; jmp 2b"); }
__attribute__((naked)) long aim_50(long a, long b, long *p) { __asm__("1: mov $0, %ecx; 2: mov (%rdx,%rcx,8), %rax; cmp $7, %rax; je 5f; cmp %rax, %rsi; je 9f; add %rax, %rsi; inc %rcx; cmp $9, %rcx; jl 2b; 5: dec %rdi; je 9f; jmp 1b; 9: mov %rsi, %rax; ret"); }
__attribute__((naked)) long aim_51(long a, long b, long *p) { __asm__("jmp 1f; 2: mov (%rdx,%rcx,8), %rax; cmp %rax, %rsi; je 9f; add %rax, %rsi; inc %rcx; cmp $9, %rcx; jl 2b; imul $3, %rsi; dec %rdi; je 7f; 1: mov $0, %ecx; jmp 2b; 7: mov $77, %rax; ret; 9: mov %rsi, %rax; ret"); }
__attribute__((naked)) long aim_52(long a, long b, long c, long *p) { __asm__("mov %rdi, %rax; mov %rdx, %r8; test %rdi, %rdi; jle 1f; test %rsi, %rsi; jg 2f; 1: cmp $3, %r8; jne 3f; 2: cqto; idiv %rsi; 3: mov %rax, 40(%rcx); add $5, %rax; mov %rax, 48(%rcx); imul $3, %rax; ret"); }
int printf(const char *, ...);
__asm__(".section .rodata.str1.1,\"aMS\",@progbits,1\n.Lsays: .string \"%ld\\n\"\n.Lno: .string \"no\\n\"\n.text");
__attribute__((naked)) void aim_53(long unused, long a) { __asm__("mov $0, %eax; mov $.Lsays, %edi; call printf; ret"); }
END
mine && both "a function for each rule" any aimed.c
# x % 7 is x - (8 * q - q) in gcc's code, with q = x / 7.  8 * q may not fit though 7 * q does, so
# that name is a u64, but only when all the steps are known: each function below the C ones has
# gcc's steps, and its name says what is different.  want has those that get a u64.
{
    high='movabs $0x4924924924924925, %rdx; mov %rdi, %rax; imul %rdx; mov %rdx, %rax;'
    sign='mov %rdi, %rdx; sar $63, %rdx; sub %rdx, %rax;'
    rest='mov %rdi, %rax; sub %rdx, %rax; ret'
    fifteen='movabs $0x8888888888888889, %rdx; mov %rdi, %rax; imul %rdx;'
    aim() { echo "__attribute__((naked)) long $1(long a, ${3:-long b}) { __asm__(\"$2\"); }"; }
    cat << 'END'
__asm__(".macro ud2\n.endm");
long rest7(long x) { return x % 7; }
long rest15(long x) { return x % 15; }
long rest31(long x) { return x % 31; }
long rest63(long x) { return x % 63; }
long rest14(long x) { return x % 14; }
long times7(long x) { return x * 7; }
long less(long x) { return x - x / 3 * 7; }
long twice(long x) { return x / 7 * 14; }
int both(long x, long y) { return x % 7 < y % 15; }
long named(long x) { long q = x / 7; long p = q * 7; p++; return x - p; }
END
    aim as_gcc "$high sar \$1, %rax; $sign lea 0(,%rax,8), %rdx; sub %rax, %rdx; $rest"
    aim by_mov "$high sar \$1, %rax; $sign mov %rax, %rdx; shl \$3, %rdx; sub %rax, %rdx; $rest"
    aim by_four "$high sar \$1, %rax; $sign lea 0(,%rax,4), %rdx; sub %rax, %rdx; $rest"
    aim by_two "$high sar \$1, %rax; $sign lea 0(,%rax,2), %rdx; sub %rax, %rdx; $rest"
    aim by_one "$high sar \$1, %rax; $sign lea 0(,%rax,1), %rdx; sub %rax, %rdx; $rest"
    aim short_shl "$high sar \$1, %rax; $sign mov %rax, %rdx; shl %rdx; sub %rax, %rdx; $rest"
    aim too_many "$high sar \$1, %rax; $sign mov %rax, %rdx; shl \$4, %rdx; sub %rax, %rdx; $rest"
    aim count_shl "$high sar \$1, %rax; $sign mov %rax, %rdx; mov \$3, %ecx; shl %cl, %rdx; sub %rax, %rdx; $rest"
    aim shl_63 "$high sar \$1, %rax; $sign mov %rax, %rdx; shl \$63, %rdx; sub %rax, %rdx; $rest"
    aim other_sign "$high sar \$1, %rax; mov %rsi, %rdx; sar \$63, %rdx; sub %rdx, %rax; lea 0(,%rax,8), %rdx; sub %rax, %rdx; $rest"
    aim sign_62 "$high sar \$1, %rax; mov %rdi, %rdx; sar \$62, %rdx; sub %rdx, %rax; lea 0(,%rax,8), %rdx; sub %rax, %rdx; $rest"
    aim sign_first "$high sar \$1, %rax; mov %rdi, %r8; sar \$63, %r8; sub %rax, %r8; lea 0(,%r8,8), %rdx; sub %r8, %rdx; $rest"
    aim not_divided "$high lea 0(,%rax,8), %rdx; sub %rax, %rdx; $rest"
    aim unshifted "movabs \$0x5555555555555556, %rdx; mov %rdi, %rax; imul %rdx; mov %rdx, %rax; $sign lea 0(,%rax,4), %rdx; sub %rax, %rdx; $rest"
    aim twice_shifted "$high sar \$1, %rax; sar \$1, %rax; $sign lea 0(,%rax,8), %rdx; sub %rax, %rdx; $rest"
    aim no_divisor "movabs \$0x4924924924924965, %rdx; mov %rdi, %rax; imul %rdx; mov %rdx, %rax; sar \$1, %rax; $sign lea 0(,%rax,8), %rdx; sub %rax, %rdx; $rest"
    aim no_number "mov %rdi, %rax; imul %rsi; mov %rdx, %rax; sar \$1, %rax; $sign lea 0(,%rax,8), %rdx; sub %rax, %rdx; $rest"
    aim unsigned_high "movabs \$0x4924924924924925, %rdx; mov %rdi, %rax; mul %rdx; mov %rdx, %rax; sar \$1, %rax; $sign lea 0(,%rax,8), %rdx; sub %rax, %rdx; $rest"
    aim number_in_rax "movabs \$0x4924924924924925, %rax; imul %rdi; mov %rdx, %rax; sar \$1, %rax; $sign lea 0(,%rax,8), %rdx; sub %rax, %rdx; $rest"
    aim added "$fifteen add %rdi, %rdx; mov %rdx, %rax; sar \$3, %rax; $sign mov %rax, %rdx; shl \$4, %rdx; sub %rax, %rdx; $rest"
    aim added_lea "$fifteen lea (%rdi,%rdx), %rax; sar \$3, %rax; $sign mov %rax, %rdx; shl \$4, %rdx; sub %rax, %rdx; $rest"
    aim added_8 "$fifteen lea 8(%rdx,%rdi), %rax; sar \$3, %rax; $sign mov %rax, %rdx; shl \$4, %rdx; sub %rax, %rdx; $rest"
    aim added_scaled "$fifteen lea (%rdx,%rdi,2), %rax; sar \$3, %rax; $sign mov %rax, %rdx; shl \$4, %rdx; sub %rax, %rdx; $rest"
    aim not_added "$fifteen mov %rdx, %rax; sar \$3, %rax; $sign mov %rax, %rdx; shl \$4, %rdx; sub %rax, %rdx; $rest"
    aim added_7 "$high add %rdi, %rax; sar \$1, %rax; $sign lea 0(,%rax,8), %rdx; sub %rax, %rdx; $rest"
    aim added_other "$fifteen add %rsi, %rdx; mov %rdx, %rax; sar \$3, %rax; $sign mov %rax, %rdx; shl \$4, %rdx; sub %rax, %rdx; $rest"
    aim added_twice "$fifteen add %rdi, %rdx; add %rdi, %rdx; mov %rdx, %rax; sar \$3, %rax; $sign mov %rax, %rdx; shl \$4, %rdx; sub %rax, %rdx; $rest"
    aim added_late "$fifteen mov %rdx, %rax; sar \$3, %rax; add %rdi, %rax; $sign mov %rax, %rdx; shl \$4, %rdx; sub %rax, %rdx; $rest"
    aim lea_8 "$high sar \$1, %rax; $sign lea 8(,%rax,8), %rdx; sub %rax, %rdx; $rest"
    aim lea_base "$high sar \$1, %rax; $sign lea (%rsi,%rax,4), %rdx; sub %rax, %rdx; $rest"
    aim lea_copy "$high sar \$1, %rax; $sign lea 0(%rax), %rdx; shl \$3, %rdx; sub %rax, %rdx; $rest"
    aim other_taken "$high sar \$1, %rax; $sign lea 0(,%rsi,8), %rdx; sub %rax, %rdx; $rest"
    aim doubled "$high sar \$1, %rax; $sign lea 0(,%rax,8), %rdx; sub %rax, %rdx; add %rdx, %rdx; $rest"
    aim one_more "$high sar \$1, %rax; $sign lea 0(,%rax,8), %rdx; sub %rax, %rdx; add \$1, %rdx; $rest"
    aim compared "$high sar \$1, %rax; $sign lea 0(,%rax,8), %rdx; sub %rax, %rdx; cmp %rsi, %rdx; jl 1f; $rest; 1: mov %rsi, %rax; ret"
    aim kept "$high sar \$1, %rax; $sign lea 0(,%rax,8), %rdx; sub %rax, %rdx; mov %rdx, (%rsi); $rest" "long *b"
    aim returned "$high sar \$1, %rax; $sign mov %rax, %rdx; lea 0(,%rax,8), %rax; sub %rdx, %rax; ret"
    aim copied "$high sar \$1, %rax; $sign lea 0(,%rax,8), %rdx; sub %rax, %rdx; mov %rdx, %rax; add %rdi, %rax; ret"
    aim added_to "$high sar \$1, %rax; $sign lea 0(,%rax,8), %rdx; sub %rax, %rdx; mov %rdi, %rax; add %rdx, %rax; ret"
    aim multiplied "$high sar \$1, %rax; $sign lea 0(,%rax,8), %rdx; sub %rax, %rdx; mov %rdi, %rax; imul %rdx, %rax; ret"
    aim two_blocks "$high sar \$1, %rax; $sign test %rsi, %rsi; je 1f; add \$1, %rsi; 1: lea 0(,%rax,8), %rdx; sub %rax, %rdx; mov %rdi, %rax; sub %rdx, %rax; add %rsi, %rax; ret"
    aim less_high "$high sar \$1, %rax; sub %rdx, %rax; lea 0(,%rax,8), %rdx; sub %rax, %rdx; $rest"
    aim or_five "$high sar \$1, %rax; $sign lea 0(,%rax,8), %rdx; sub %rax, %rdx; test %rsi, %rsi; je 1f; mov \$5, %rdx; 1: $rest"
    aim plus "$high sar \$1, %rax; $sign lea 0(,%rax,8), %rdx; add %rax, %rdx; $rest"
    aim late_half "movabs \$0x8000000000000001, %rdx; mov %rdi, %rax; imul %rdx; mov %rdx, %rax; sar \$3, %rax; add %rdi, %rax; $sign lea 0(,%rax,2), %rdx; sub %rax, %rdx; $rest"
    aim far_back "$high mov %rax, %r8; mov %r8, %rax; mov %rax, %r8; mov %r8, %rax; mov %rax, %r8; mov %r8, %rax; mov %rax, %r8; mov %r8, %rax; sar \$1, %rax; $sign lea 0(,%rax,8), %rdx; sub %rax, %rdx; $rest"
    echo "__attribute__((naked)) long with_name(long a, long b, long c) { __asm__(\"$high sar \$1, %rax; $sign lea 0(,%rax,8), %rdx; sub %rax, %rdx; $rest\"); }"
} > multiples.c
if mine; then
    # (an older objdump writes a shift by one without its number)
    mkdir "$t/older"
    printf '#!/bin/sh\n%s "$@" | sed "s/\\(shl\\|sar\\)\\( *\\)[$]\\(0x\\)*1,/\\1\\2/"\n' "$(command -v objdump)" > "$t/older/objdump"
    chmod +x "$t/older/objdump"
    usual=$tools
    tools=$t/older:$tools
    both "a multiple of a quotient, an older objdump" 0 multiples.c
    tools=$usual
    both "a multiple of a quotient" 0 multiples.c
    if [ $pair = command ]; then
        got=$(awk '/^function /{ f = $2 } / : u64 / && !(f in seen) { seen[f] = 1; printf "%s ", f }' "$t/j.out")
        want="rest7 rest15 rest31 rest63 both as_gcc by_mov by_four by_two short_shl unshifted number_in_rax added added_lea copied added_to "
        [ "$got" = "$want" ] || bad "a multiple of a quotient: a u64 in [$got], and not in [$want]"
    fi
fi
# Names stay whole at any length: one cut short, or at a $ or an accented letter, can be
# another's.  The sources of tests/learncode.sh: longcall, second, twonames and longtype,
# and a long name in jumps, in a text's address and in a section's name
letters() { printf "%0$2d" 0 | tr 0 "$1"; }
near=$(letters f 99) far=$(letters g 210) caller=$(letters h 190) tag=$(letters S 100)
{
    echo "long $near(long a) { return a + 1; }"
    echo "long ${near}x(long a) { return a * 7; }"
    echo "long $far(long a) { while (a > 9) a -= 3; return a + 2; }"
    echo "long first(long a) { return $near(a); }"
    echo "long next(long a) { return ${near}x(a); }"
    echo "long last(long a) { return $far(a); }"
    echo "long $caller(long a) { return ${near}x(a); }"
    for each in 71 72 75 250; do
        long=$(letters n $each)
        echo "long keeps$each(long $long) { return next($long) + $long; }"
    done
    long=$(letters n 71)
    echo "long two(long ${long}a, long ${long}b) { return ${long}a - ${long}b; }"
    echo "struct ${tag}a { long one; long two; };"
    echo "struct ${tag}b { int four; int five; long six; };"
    echo "long six(struct ${tag}a *p, struct ${tag}b *q) { return p->two + q->six; }"
    echo "struct ${tag}b *${far}b(struct ${tag}b *q) { return q + 1; }"
    echo "long uses(struct ${tag}b *q) { return ${far}b(q)->six; }"
    # (a call in the file itself has no relocation, but a name in < >)
    echo "static __attribute__((noinline)) long ${near}s(long a) { return a + 5; }"
    echo "static __attribute__((noinline)) long ${near}sx(long a) { return a * 9; }"
    echo "long here(long a) { return ${near}s(a) - ${near}sx(a); }"
    echo "extern long ${far}c; long global(long a) { return a + ${far}c; }"
    echo "const char kept[] __attribute__((section(\".rodata.$far\"))) = \"kept\";"
    echo "const char *text(void) { return kept; }"
} > long.c
{
    echo 'long go(long a) { return a + 1; }'
    for odd in 'go$far' "$(printf 'go\303\251')"; do
        echo "long $odd(long a) { return a * 7; }"
        echo "long next_${#odd}(long a) { return $odd(a); }"
    done
    echo 'long near(long a) { return go(a); }'
} > odd.c
# gcc's instruction stands beside its line, however many lines there are, and what is said of a
# refused function does not turn up in the next one (keptnote and ownnote of tests/learncode.sh)
steps=
for each in $(seq 34); do
    steps="$steps b $([ $((each % 2)) = 1 ] && echo '*=' || echo '^=') a;"
    echo "long f$each(long a, long b) {$steps return b * 4 + a + 9; }"
done > keptnote.c
{
    echo 'struct in { long x, y; };'
    echo 'struct out { struct in first; long a, b; };'
    echo 'long refused(struct out *p, long i) { return p[i].first.x + i; }'
    echo 'long after(long a) { return a * 3 + 1; }'
} > ownnote.c
if [ $pair = learnwork ]; then
    mine && both "a comment beside its line, among many" 0 keptnote.c
    mine && both "a comment of a refused function" 0 ownnote.c
fi
if mine; then
    both "long names" 0 long.c
    # (each has to be there whole, in what the two said)
    for each in "$near" "${near}x" "${near}sx" "$far" "$(letters n 250)" "${tag}a" "${tag}b" ".rodata.$far"; do
        [ $pair = learnwork ] && [ "$each" = ".rodata.$far" ] && continue
        [ $pair != command ] || break
        grep -qF "\"$each\"" "$t/c.out" || bad "long names: the C one does not say $each"
    done
fi
if mine; then
    both "names with a letter JP10 has not" 0 odd.c
    grep -qF "go\$far" "$t/c.out" || bad "names with a letter JP10 has not: the C one does not say it"
fi
mine && both "an option learn has too: its own wins" 0 t.c -O2
mine && both "an option gcc does not know" 1 t.c --no-such-option
mine && both "a file in a folder" 0 sub/t.c
mine && both "a space in the name" 0 "a b.c"
mine && both "a ' in the name" 1 "it's.c"
mine && both "a file that is not there" 1 none.c
mine && both "a name without .c, which the command refuses later" any noend

# ---- gcc and objdump that fail, or are not there
cat > "$t/fake/gcc" << 'END'
#!/bin/sh
exit 0
END
cat > "$t/fake/objdump" << 'END'
#!/bin/sh
case $1 in --dwarf=info) k=info ;; --dwarf=loc) k=loc ;; -d) k=code ;; -s) k=data ;; *) k=lines ;; esac
[ "$k" != "${FAILS:-}" ] || { echo "it fails"; exit 3; }
cat "$REAL/$k"
END
chmod +x "$t/fake/gcc" "$t/fake/objdump"
opts=$(sed -n 's/^text    public learn_gcc_options = "\(.*\)"$/\1/p' "$root/self/learnread.j10")
[ -n "$opts" ] || bad "learnread.j10 has no line with the options for gcc"
gcc -c $opts -o "$t/t.o" t.c || exit 2
objdump --dwarf=info "$t/t.o" > "$t/real/info"
objdump --dwarf=loc "$t/t.o" > "$t/real/loc"
objdump -d -r --no-show-raw-insn -w "$t/t.o" > "$t/real/code"
objdump -s "$t/t.o" > "$t/real/data"
objdump --dwarf=decodedline "$t/t.o" > "$t/real/lines"
tools=$t/fake:$PATH
export REAL="$t/real"
mine && both "the replaced objdump" 0 t.c
for kind in info loc code data lines; do
    status=1
    case $kind in loc | data | lines) status=0 ;; esac
    export FAILS=$kind
    mine && both "objdump fails at $kind" "$status" t.c
done
export FAILS=
mkdir "$t/only"
for tool in sh cat; do ln -s "$(command -v $tool)" "$t/only/"; done
tools=$t/only
said() {    # the last case of this part had this message
    printf 'jp10: error: jp10 learn: %s\n    %s\n' "$1" "$2" | cmp -s - "$t/j.err" || bad "$name: it said $(head -n 2 "$t/j.err")"
}
mine && both "no gcc" 1 t.c && said "gcc could not be started" "Is gcc installed?"
mkdir "$t/locked"
cp "$t/only/sh" "$t/locked/"
echo 'exit 0' > "$t/locked/gcc"
tools=$t/locked
mine && both "a gcc that may not be run" 1 t.c && said "gcc could not be started" "Is gcc installed?"
tools=$t/only
cp "$t/fake/gcc" "$t/only/"
mine && both "no objdump" 1 t.c

# Linux takes 131,072 bytes as one word, with the 0 at its end, and the command is one
tools=$t/fake:$PATH
bytes="exec gcc -c '-DMANY=' $opts -o '$work/learn.o' 't.c' > '$work/gcc.txt' 2>&1"
many=$(printf '%0131072d' 0)
for more in -1 0 1; do
    mine || continue
    word=$(printf '%s' "$many" | head -c $((131071 - ${#bytes} + more)))
    if [ $more = 1 ]; then
        both "a command of a byte too many" 1 t.c "-DMANY=$word"
        said "the gcc options are too long" "Give fewer, or shorter ones."
    else
        both "the longest command, $more" 0 t.c "-DMANY=$word"
    fi
done

# Linux refuses the process: from the start, or after the tool whose first word is LAST
if has prlimit "learn: when Linux refuses to start gcc or objdump" \
    && not_root "learn: when Linux refuses to start gcc or objdump"; then
    no="Linux refused to start a process. Try it again."
    limit="$(command -v prlimit) --nproc=1:1"
    mine && both "refused from the start" 1 t.c && said "gcc could not be started" "$no"
    limit=
    mkdir "$t/then"
    for tool in gcc objdump; do
        { cat "$t/fake/$tool"; echo '[ "$1" != "$LAST" ] || prlimit --pid $PPID --nproc=1:1'; } \
            | sed 's/^exit 0$//' > "$t/then/$tool"
    done
    chmod +x "$t/then/gcc" "$t/then/objdump"
    tools=$t/then:$PATH
    for last in -c --dwarf=info --dwarf=loc -d -s; do
        export LAST=$last
        mine && both "refused after $last" 1 t.c && said "objdump could not be started" "$no"
    done
    # (after the last of them learn starts nothing here, so the limit changes nothing)
    export LAST=--dwarf=decodedline
    mine && both "refused after the last objdump" 0 t.c
    unset LAST
fi
tools=$PATH work=$t/none
mine && both "a folder that is not there" 1 t.c
work=$t/folder
tools=$t/fake:$PATH

# ---- Lines written by hand, each for a rule that real text and chance seldom reach
export REAL="$t/odd"
mkdir "$t/odd"
odd() { cp "$t"/real/* "$t/odd/"; cat >> "$t/odd/$1"; }
odd info << 'END'
 <1><900>: Abbrev Number: 1 (DW_TAG_subprogram)
    <901>   DW_AT_name        : no_end
    <902>   DW_AT_low_pc      : 0x200
 <2><910>: Abbrev Number: 1 (DW_TAG_formal_parameter)
    <911>   DW_AT_name        : its_own
    <912>   DW_AT_location    : 2 byte block: 90 21 	(DW_OP_regx: 33 (xmm16))
 <2><918>: Abbrev Number: 1 (DW_TAG_formal_parameter)
    <919>   DW_AT_name        : in_two
    <91a>   DW_AT_location    : 6 byte block: 55 93 8 54 93 8 	(DW_OP_reg5 (rdi); DW_OP_piece: 8; DW_OP_reg4 (rsi); DW_OP_piece: 8)
 <3><920>: Abbrev Number: 1 (DW_TAG_formal_parameter)
    <921>   DW_AT_name        : too_deep
 <2><930>: Abbrev Number: 1 (DW_TAG_variable)
    <931>   DW_AT_type        : <0x75>
 <1><940>: Abbrev Number: 1 (DW_TAG_subprogram)
    <941>   DW_AT_name        : only_declared
    <942>   DW_AT_low_pc      : 0x300
    <943>   DW_AT_high_pc     : 0x10
    <944>   DW_AT_declaration : 1
 <1><970>: Abbrev Number: 1 (DW_TAG_structure_type)
    <971>   DW_AT_name        : nested
    <972>   DW_AT_byte_size   : 020
 <2><973>: Abbrev Number: 1 (DW_TAG_member)
    <974>   DW_AT_name        : first
    <975>   DW_AT_type        : <0x75>
    <976>   DW_AT_data_member_location: 0
 <3><977>: Abbrev Number: 1 (DW_TAG_member)
    <978>   DW_AT_name        : too_deep
    <979>   DW_AT_data_member_location: 4
 <2><97a>: Abbrev Number: 1 (DW_TAG_member)
    <97b>   DW_AT_name        : last
    <97c>   DW_AT_data_member_location: 010
 <1><980>: Abbrev Number: 1 (DW_TAG_array_type)
    <981>   DW_AT_type        : <0x970>
 <2><982>: Abbrev Number: 1 (DW_TAG_subrange_type)
    <983>   DW_AT_upper_bound : 0x7
 <1><990>: Abbrev Number: 1 (DW_TAG_array_type)
    <991>   DW_AT_type        : <0x970>
 <3><992>: Abbrev Number: 1 (DW_TAG_subrange_type)
    <993>   DW_AT_upper_bound : 7
 <1><9a0>: Abbrev Number: 1 (DW_TAG_pointer_type)
    <9a1>   DW_AT_byte_size   : 4
 <1><9b0>: Abbrev Number: 1 (DW_TAG_base_type)
    <9b1>   DW_AT_byte_size   : 99999999999999999999
    <9b2>   DW_AT_encoding    : 2	(boolean)
 <1><9c0>: Abbrev Number: 1 (DW_TAG_base_type)
    <9c1>   DW_AT_byte_size   : -99999999999999999999
    <9c2>   DW_AT_encoding    : 8	(unsigned char)
END
mine && both "types and functions written by hand" 0 t.c
cat > "$t/odd.code" << 'END'
 200:	mov    %rip,%rax
 201:	push   %bx
 202:	pop    %r9d
 203:	mov    %rax,%xmm0
 204:	mov    %xmm15,(%rax)
 205:	mov    $0777,%eax
 206:	mov    $01777777777777777777777,%rax
 207:	mov    $07777777777777777777777,%rax
 208:	mov    $18446744073709551615,%rax
 209:	mov    $18446744073709551616,%rax
 20a:	mov    $29999999999999999999,%rax
 20b:	mov    $0xffffffffffffffffff,%rax
 20b:	mov    $15000000000000000000,%rax
 20b:	mov    $01400000000000000000000,%rax
 20c:	mov    $-5,%al
 20d:	mov    $0x80,%al
 20e:	mov    $0x7fff,%ax
 20f:	mov    -99999999999999999999(%rdi),%rax
 210:	mov    99999999999999999999(%rdi),%rax
 210:	mov    0x123456789(%rdi),%rax
 211:	mov    012(%rdi,%rcx,4),%rax
 212:	mov    0x10,%eax
 213:	mov    0x10x,%eax
 214:	mov    (%rdi,%rcx),%eax
 215:	mov    (%rdi,%none,4),%eax
 216:	mov    (%none),%eax
 217:	mov    (,%rcx,8),%eax
 218:	mov    (%rdi,%eax
 219:	mov    %r8x,%r16
 21a:	mov    %r7,%xmm16
 21b:	four   %eax,%ebx,%ecx,%edx
 21c:	cs nopw 0x0(%rax,%rax,1)
 21d:	data16 cs nopw 0x0(%rax,%rax,1)
 21e:	ds call 21f <no_end+0x1f>
 21f:	jmp    14 <no_end+0x14>	21f: R_X86_64_PLT32	other-0x4
 220:	call   225 <no_end+0x25>	221: R_X86_64_PLT32	printf-0x4
 225:	call   *%rax
 226:	jmp    *%rax
 227:	call   14
 228:	lea    0x0(%rip),%rdi        # 22f <no_end+0x2f>	22b: R_X86_64_PC32	.LC0+0x1c
 229:	mov    $0x0,%edi	22a: R_X86_64_32	.rodata.str1.1+0x5
 22a:	a_name_of_more_than_23_letters %eax
 22b:	ret
 22c:	
END
long=1111111111111111111111111111111111111111111111111111111111111111111111111111111111111111
{ echo '0000000000000200 <no_end>:'; cat "$t/odd.code"
  printf ' 22d:\timul   %s,%s,%s\n 22e:\tmov    (%%rax,%s),%%eax\n' $long $long $long $long
  printf '\n0000000000000300 <only_declared>:\n 300:\tret\n\n0000000000000400 <nobody>:\n 400:\tret\n'; } > "$t/odd.all"
tail -n 47 "$t/odd/info" > "$t/odd.info"
odd code < "$t/odd.all"
cat "$t/odd.info" >> "$t/odd/info"
mine && both "instructions written by hand" 0 t.c
odd info << 'END'
 <1><900>: Abbrev Number: 1 (DW_TAG_subprogram)
    <901>   DW_AT_name        : pick
    <902>   DW_AT_low_pc      : 0x200
    <903>   DW_AT_high_pc     : 0x10
END
mine && both "two functions of one name: the address says which has the code" 0 t.c
low=$(sed -n 's/^\([0-9a-f]*\) <pick>:$/\1/p' "$t/real/code")
[ -n "$low" ] || bad "objdump does not say where pick begins"
odd info << END
 <1><900>: Abbrev Number: 1 (DW_TAG_subprogram)
    <901>   DW_AT_name        : pick
    <902>   DW_AT_low_pc      : 0x$low
    <903>   DW_AT_high_pc     : 0x10
END
mine && both "two functions of one name and one address: the last has the code" 0 t.c
# An entry that points to the one with its name.  0xa00 has what 0xa30 lacks; what lies in the
# code of another function stays as it is, also in one inside another
odd info << 'END'
 <1><a00>: Abbrev Number: 1 (DW_TAG_subprogram)
    <a01>   DW_AT_external    : 1
    <a02>   DW_AT_name        : first_entry
    <a03>   DW_AT_decl_line   : 7
    <a04>   DW_AT_type        : <0x75>
 <2><a10>: Abbrev Number: 1 (DW_TAG_formal_parameter)
    <a11>   DW_AT_name        : given
    <a12>   DW_AT_decl_line   : 8
    <a13>   DW_AT_type        : <0x75>
 <2><a18>: Abbrev Number: 1 (DW_TAG_variable)
    <a19>   DW_AT_name        : inside
    <a1a>   DW_AT_decl_line   : 9
    <a1b>   DW_AT_type        : <0x75>
 <1><a30>: Abbrev Number: 1 (DW_TAG_subprogram)
    <a31>   DW_AT_abstract_origin: <0xa00>
    <a32>   DW_AT_low_pc      : 0x200
    <a33>   DW_AT_high_pc     : 0x10
 <2><a34>: Abbrev Number: 1 (DW_TAG_formal_parameter)
    <a35>   DW_AT_abstract_origin: <0xa10>
 <2><a36>: Abbrev Number: 1 (DW_TAG_variable)
    <a37>   DW_AT_abstract_origin: <0xa18>
 <2><a38>: Abbrev Number: 1 (DW_TAG_variable)
    <a39>   DW_AT_name        : stays
    <a3a>   DW_AT_abstract_origin: <0xfff>
 <2><a40>: Abbrev Number: 1 (DW_TAG_inlined_subroutine)
    <a41>   DW_AT_abstract_origin: <0xa00>
 <3><a42>: Abbrev Number: 1 (DW_TAG_variable)
    <a43>   DW_AT_abstract_origin: <0xa18>
 <3><a44>: Abbrev Number: 1 (DW_TAG_inlined_subroutine)
    <a45>   DW_AT_abstract_origin: <0xa00>
 <4><a46>: Abbrev Number: 1 (DW_TAG_variable)
    <a47>   DW_AT_abstract_origin: <0xa18>
 <3><a48>: Abbrev Number: 1 (DW_TAG_variable)
    <a49>   DW_AT_abstract_origin: <0xa18>
 <2><a4a>: Abbrev Number: 1 (DW_TAG_variable)
    <a4b>   DW_AT_abstract_origin: <0xa18>
 <1><a50>: Abbrev Number: 1 (DW_TAG_subprogram)
    <a51>   DW_AT_name        : no_origin
 <2><a52>: Abbrev Number: 1 (DW_TAG_variable)
    <a53>   DW_AT_abstract_origin: <0xa18>
 <1><a60>: Abbrev Number: 1 (DW_TAG_subprogram)
    <a61>   DW_AT_low_pc      : 0x300
    <a62>   DW_AT_declaration : 1
END
if mine; then
    both "entries that point to another for their name" 0 t.c
    # (learnwork has only the one with code)
    need=2
    [ $pair != learnwork ] || need=1
    [ $pair = command ] || [ "$(grep -c first_entry "$t/j.out")" -ge $need ] || bad "a function did not get its name from where its entry points"
fi
# (two values with an empty name: none is taken)
cp "$t"/real/* "$t/odd/"
sed 's/\(DW_AT_name  *:\).* n$/\1 /' "$t/real/info" > "$t/odd/info"
cmp -s "$t/real/info" "$t/odd/info" && bad "no name to take out of the text of objdump"
mine && both "names that are empty" 0 t.c
odd info << 'END'
 <1><a60>: Abbrev Number: 1 (DW_TAG_subprogram)
    <a61>   DW_AT_low_pc      : 0x300
END
if mine; then
    both "a function that gets a name from nowhere" 1 t.c
    grep -q 'a function without a name$' "$t/j.err" || bad "a function without a name: $(head -n 2 "$t/j.err")"
fi
odd data << 'END'
Contents  of section	.rodata.more:
 0000 6e20697320 2564 25640a00 11223344 55667788  n is %d.........
 0020 0a0b0c0d 0
 0030 0A1B2C3D 4E5F
 001e zz
 0008
Contents of section .data:
 0000 11111111
Contents of section :
 0000 22222222
END
mine && both "constants written by hand" 0 t.c
# (0x with no digit after it is no number to C's sscanf, so these rows say nothing.  Read as
# 0 they would give the first instruction another line, as the last row for it wins)
odd lines << 'END'
t.c    1    0x
t.c    2    0xg
t.c    3    -0x
END
mine && both "a line's address without digits" 0 t.c
if [ $pair = learnshow ] && [ "$name" = "a line's address without digits" ]; then
    cp "$t/j.out" "$t/with.out"
    export REAL="$t/real"
    "$J" t.c "$work" > "$t/without.out" 2> /dev/null
    export REAL="$t/odd"
    cmp -s "$t/with.out" "$t/without.out" || bad "$name: they are not left out"
fi
# (the call of printf looks for the mov of its format and the one of its count)
cp "$t"/real/* "$t/odd/"
sed 's/mov    \(\$0x0,%e[ad][ix]\)/mov+   \1/' "$t/real/code" > "$t/odd/code"
cmp -s "$t/real/code" "$t/odd/code" && bad "no mov+ in the text of objdump"
mine && both "a mov with a name gcc does not write" 0 t.c
odd code << 'END'
  bd:	R_X86_64_PLT32	puts-0x4
END
mine && both "a relocation on a line of its own" 1 t.c

# ---- Which of the C's variables a register has, when several are in it: what the line
# of the C gives a value to says it, and this is a line for each way to do that
if [ $pair = learnwork ]; then
export REAL="$t/names"
mkdir "$t/names"
cat > "$t/work/names.c" << 'END'
two = 1; three = 1;
two == 1; three = 1;
two=1; three = 1;
two++; three = 1;
two--; three = 1;
++two; three = 1;
--two; three = 1;
+two; three--;
- -two; three += 1;
two    = 1; three = 1;
two += 1; three = 1;
two -= 1; three = 1;
two *= 1; three = 1;
two /= 1; three = 1;
two %= 1; three = 1;
two &= 1; three = 1;
two ^= 1; three = 1;
two |= 1; three = 1;
two <<= 1; three = 1;
two >>= 1; three = 1;
two < = 1; three = 1;
two <> = 1; three = 1;
two <= 1; three = 1;
two ! = 1; three = 1;
two != 1; three = 1;
atwo = 1; three = 1;
_two = 1; three = 1;
twos = 1; three = 1;
two_ = 1; three = 1;
two9 = 1; three = 1;
Ztwo = 1; three = 1;
twotwo = 1; three = 1;
two + 1; long two = 5;
two + 1;
two
x = two; two = 1;
x = one; one = 1; two = 1;
END
awk '
    { n++ }
    END {
        print " <1><75>: Abbrev Number: 1 (DW_TAG_base_type)\n    <76>   DW_AT_byte_size   : 8\n    <77>   DW_AT_encoding    : 5\t(signed)\n    <78>   DW_AT_name        : long int"
        print " <1><80>: Abbrev Number: 1 (DW_TAG_subprogram)\n    <81>   DW_AT_name        : names\n    <82>   DW_AT_type        : <0x75>\n    <83>   DW_AT_low_pc      : 0x200"
        printf "    <84>   DW_AT_high_pc     : %d\n", n + 1
        split("one two three", name, " ")
        for (k = 1; k <= 3; k++)
            printf " <2><%x>: Abbrev Number: 1 (DW_TAG_variable)\n    <%x>   DW_AT_name        : %s\n    <%x>   DW_AT_type        : <0x75>\n    <%x>   DW_AT_location    : %s\n", 144 + 8 * k, 145 + 8 * k, name[k], 146 + 8 * k, 147 + 8 * k, k == 1 ? "0x9 (location list)" : "1 byte block: 50 \t(DW_OP_reg0 (rax))"
        print " <1><b0>: Abbrev Number: 1 (DW_TAG_subprogram)\n    <b1>   DW_AT_name        : untyped\n    <b2>   DW_AT_low_pc      : 0x300\n    <b3>   DW_AT_high_pc     : 1"
        print " <2><b8>: Abbrev Number: 1 (DW_TAG_variable)\n    <b9>   DW_AT_name        : passes"
        print " <2><c0>: Abbrev Number: 1 (DW_TAG_formal_parameter)\n    <c1>   DW_AT_name        : stops"
    }' "$t/work/names.c" > "$t/names/info"
awk 'BEGIN { print "0000000000000200 <names>:" }
    { printf " %x:\tmov    $0x%x,%%eax\n", 511 + NR, NR; n = NR }
    END { printf " %x:\tret\n\n0000000000000300 <untyped>:\n 300:\tret\n", 512 + n }' "$t/work/names.c" > "$t/names/code"
awk '{ printf "names.c  %d  0x%x  x\n", NR, 511 + NR }' "$t/work/names.c" > "$t/names/lines"
cat > "$t/names/loc" << 'END'
    00000009 0000000000000200 0000000000000300 (DW_OP_reg0 (rax))
    00000010 0000000000000200 0000000000000300 (DW_OP_reg3 (rbx))
    00000017 <End of list>
END
: > "$t/names/data"
if mine; then
    both "the names of values" 0 names.c
    grep -q ' web [0-9]* "three"$' "$t/j.out" && grep -q ' web [0-9]* "two"$' "$t/j.out" && grep -q ' web [0-9]* "one"$' "$t/j.out" \
        || bad "the names of values: not all three are there"
    grep -q 'the parameter stops is a type the debugging information does not give' "$t/j.out" \
        || bad "the names of values: a parameter without a type"
fi
fi

# ---- objdump's text cut off: at 24 places in each, in the middle of a line too
export REAL="$t/cut"
mkdir "$t/cut"
for kind in info loc code data lines; do
    size=$(wc -c < "$t/real/$kind")
    k=0
    while [ "$k" -lt 24 ] && [ "${pair#learn}$short" != work1 ] && [ $pair$short != command1 ]; do
        k=$((k + 1))
        mine || continue
        cp "$t"/real/* "$t/cut/"
        head -c $((size * k / 25 + k)) "$t/real/$kind" > "$t/cut/$kind"
        both "$kind cut off, $k" any t.c
    done
done

# ---- A few changes: a character more, less or another, a line lost, twice or cut
cat > "$t/mangle.awk" << 'END'
# (its own random numbers: those of awk are not the same everywhere)
function random(n) { x = (x * 1103 + 12345) % 1048573; return int(x / 7) % n }
BEGIN { x = SEED * 7919 + 17; count = split("0 1 9 a f x - + : ( ) < > , % $ . _ q ~", set, " "); set[++count] = " "; set[++count] = "\t" }
{ line[NR] = $0 }
END {
    for (left = 1 + random(4); left > 0; left--) {
        i = 1 + random(NR); p = 1 + random(length(line[i]) + 1); what = random(8); new = set[1 + random(count)]
        if (what == 0) line[i] = substr(line[i], 1, p - 1)
        else if (what == 1) line[i] = substr(line[i], 1, p - 1) substr(line[i], p + 1)
        else if (what <= 3) line[i] = substr(line[i], 1, p - 1) new substr(line[i], p + 1)
        else if (what <= 5) line[i] = substr(line[i], 1, p - 1) new substr(line[i], p)
        else if (what == 6) line[i] = line[1 + random(NR)]
        else lost[i] = 1
    }
    for (i = 1; i <= NR; i++) if (!lost[i]) print line[i]
}
END
seed=0
[ $pair != command ] || : "${JP10_LEARN_SEEDS:=20}"        # the other two have more
while [ "$seed" -lt "${JP10_LEARN_SEEDS:-80}" ] && [ "${pair#learn}$short" != work1 ] && [ $pair$short != command1 ]; do
    seed=$((seed + 1))
    for kind in info loc code data lines; do
        mine || continue
        cp "$t"/real/* "$t/cut/"
        awk -v SEED="$seed" -f "$t/mangle.awk" "$t/real/$kind" > "$t/cut/$kind"
        both "$kind changed, seed $seed" any t.c
    done
done

echo "learn $n"
echo "skipped $skipped"
echo "fail $fail"
[ "$fail" -eq 0 ] && echo ok || { echo failed; exit 1; }

#!/bin/sh
# self/learntest.sh - do self/learnread.j10 and self/learn.j10 do with a C file what the C does?
#
#   sh self/learntest.sh [LEARNSHOW]
#   sh self/learntest.sh work [LEARNWORK]
#   sh self/learntest.sh build        only builds the four, for self/test.sh and self/broken.sh
#
# jp10 learn comes to self/ in steps (docs/papers/learn.md, "The order").  So far it has
# what gcc and objdump say, and the blocks and the values of each function.
# self/learnshow prints all that was read, and so does self/cparse/learnshow, which is made
# of src/learn_read.c.  With work it is self/learnwork and self/cparse/learnwork instead,
# made of src/learn.c, which print what was worked out of it.  Standard output, standard
# error and the status have to be the same.  The gcc of the computer does not matter, as
# both read what the same one writes.
#
# gcc and objdump are also replaced by scripts: one that fails, and an objdump whose text is
# cut off, or changed in a few places.  There the C one may crash, and is then not compared.
# This one may not.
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
J=$root/self/$pair
C=$root/self/cparse/$pair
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
crashed=0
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
    { (PATH=$tools; ulimit -t 20; $limit "$C" "$1" "$work" ${2+"$2"} ${3+"$3"}) > "$t/c.out" 2> "$t/c.err"
    cs=$?; } 2> /dev/null
    (PATH=$tools; ulimit -t 20; $limit "$J" "$1" "$work" ${2+"$2"} ${3+"$3"}) > "$t/j.out" 2> "$t/j.err"
    js=$?
    spent "$js" "$name"
    [ "$js" -le 1 ] || { bad "$name: status $js: $(head -n 2 "$t/j.err")"; return; }
    if [ "$cs" -gt 1 ]; then
        [ "$wanted" = any ] || bad "$name: the C one ended with $cs"
        crashed=$((crashed + 1))
        return
    fi
    [ "$js" -eq "$cs" ] || { bad "$name: status $js, and $cs in C: $(head -n 2 "$t/j.err")"; return; }
    [ "$wanted" = any ] || [ "$js" -eq "$wanted" ] || bad "$name: status $js, and not $wanted: $(head -n 2 "$t/j.err")"
    cmp -s "$t/c.out" "$t/j.out" || { bad "$name: what was read"; diff "$t/c.out" "$t/j.out" | head -n 6 | cut -c 1-200; }
    cmp -s "$t/c.err" "$t/j.err" || { bad "$name: standard error"; diff "$t/c.err" "$t/j.err" | head -n 6 | cut -c 1-200; }
    return 0
}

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

# (the C reads before the start of a table for it: self/cparse/learnwork.c)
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
    both "a jump to an address in a register" any goto.c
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
    [ $pair$short != learnwork1 ] || [ $seed -le 1 ] || break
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
mine && both "two functions of one name: the last has the code" 0 t.c
odd data << 'END'
Contents  of section	.rodata.more:
 0000 6e20697320 2564 25640a00 11223344 55667788  n is %d.........
 0020 0a0b0c0d 0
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
    while [ "$k" -lt 24 ] && [ $pair$short != learnwork1 ]; do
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
while [ "$seed" -lt "${JP10_LEARN_SEEDS:-80}" ] && [ $pair$short != learnwork1 ]; do
    seed=$((seed + 1))
    for kind in info loc code data lines; do
        mine || continue
        cp "$t"/real/* "$t/cut/"
        awk -v SEED="$seed" -f "$t/mangle.awk" "$t/real/$kind" > "$t/cut/$kind"
        both "$kind changed, seed $seed" any t.c
    done
done
[ $((crashed * 20)) -le "$n" ] || bad "the C one crashed in $crashed of $n cases: too few are compared"

echo "learn $n"
echo "learn-not-compared $crashed"
echo "skipped $skipped"
echo "fail $fail"
[ "$fail" -eq 0 ] && echo ok || { echo failed; exit 1; }

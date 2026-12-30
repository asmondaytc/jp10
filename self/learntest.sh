#!/bin/sh
# self/learntest.sh - does self/learnread.j10 read of a C file what the C one reads?
#
#   sh self/learntest.sh [LEARNSHOW]
#   sh self/learntest.sh build        only builds the two, for self/test.sh and self/broken.sh
#
# jp10 learn comes to self/ in steps (docs/papers/learn.md, "The order").  So far it has
# what gcc and objdump say.  self/learnshow prints all that was read, and so does
# self/cparse/learnshow, which is made of src/learn_read.c: standard output, standard error
# and the status have to be the same.  The gcc of the computer does not matter, as both
# read what the same one writes.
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
J=$root/self/learnshow
C=$root/self/cparse/learnshow
part=${JP10_PART:-0 1}
of=${part#* }
part=${part% *}
fail=0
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
    [ $# -gt 0 ] && [ -z "$only_build" ] || ./jp10-seed build self/learnshow.j10 || exit 2
    gcc -std=c99 -Wall -Wextra -O1 -Wl,--wrap=realloc -DJP10_SYSCALLS='"none"' -o "$C" \
        self/cparse/learnshow.c src/learn_read.c src/common.c || exit 2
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

# ---- What gcc makes of C, the largest files first
for f in $(ls -S src/*.c tests/tools/*.c); do
    # (JP10_LEARN_SHORT=1 leaves them out, for a run of broken copies)
    [ -z "${JP10_LEARN_SHORT:-}" ] || break
    # (the gcc of the computer may take none of it as it is: then the messages are compared)
    mine && both "$f" any "$f" '-DJP10_SYSCALLS="none"' -std=gnu99
done
for f in learn/*.c tests/learn/*.c; do
    status=0
    [ "$f" != tests/learn/broken.c ] || status=1
    mine && both "$f" "$status" "$f"
done
for seed in 1 2 3 4; do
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
odd code << 'END'
  bd:	R_X86_64_PLT32	puts-0x4
END
mine && both "a relocation on a line of its own" 1 t.c

# ---- objdump's text cut off: at 24 places in each, in the middle of a line too
export REAL="$t/cut"
mkdir "$t/cut"
for kind in info loc code data lines; do
    size=$(wc -c < "$t/real/$kind")
    k=0
    while [ "$k" -lt 24 ]; do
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
while [ "$seed" -lt "${JP10_LEARN_SEEDS:-80}" ]; do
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

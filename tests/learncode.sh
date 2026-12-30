#!/bin/sh
# C that jp10 learn once crashed on or refused without need, for sections 12 and 24
# of tests/run_tests.sh.
#
#   sh tests/learncode.sh JP10 FOLDER PART
#
# JP10 is the jp10-seed to test, with its whole path, and FOLDER a scratch folder.
# Nothing is printed and the status is 0 when PART is right; else what is wrong.
#
#   inline    an inline function that has code of its own too: its entry has no name
#             and points to the one that has it
#   clone     a function and gcc's clone of it have one name, and only the first is
#             written
#   nameless  a function that gets a name from nowhere stops it
#   jump      goto *p has no target, and is refused
#   multiply  a multiply with three operands only writes its last
#   unnamed   a function with a parameter that has no name is refused, and no other for it
[ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ] || { echo "usage: sh tests/learncode.sh JP10 FOLDER PART" >&2; exit 2; }
export SHELL=/bin/sh LC_ALL=C
jp10=$1 part=$3
rm -rf "$2"
mkdir -p "$2/tmp" || exit 2
out=$(cd "$2" && pwd)
export TMPDIR="$out/tmp"

wrong() { echo "$*"; exit 1; }

# learns NAME STATUS OPTION...: $out/NAME.c in JP10, in $out/NAME.j10
learns() {
    name=$1 want=$2
    shift 2
    "$jp10" learn "$out/$name.c" "$@" > "$out/$name.j10" 2> "$out/$name.err"
    status=$?
    [ $status = "$want" ] || wrong "$name.c: status $status, $(head -2 "$out/$name.err" | tr '\n' ' ')"
}

# code NAME FUNCTION: its declaration and code in NAME.j10, without the comments
code() {
    sed 's/ *#.*//' "$out/$1.j10" | awk -v name="$2" '
        /^    public / { on = index($0, "public " name "(") > 0 }
        /^code/ { on = 0 }
        $0 == "function " name " {" { on = 1 }
        on { print }
        /^}/ { on = 0 }'
}

# same FUNCTION NAME OTHER: the same code in both, and not empty
same() {
    code "$2" "$1" > "$out/one"
    code "$3" "$1" > "$out/other"
    grep -q "^function $1 {" "$out/one" || wrong "$2.c: $1 is not written"
    cmp -s "$out/one" "$out/other" || wrong "$1 differs: $(diff "$out/one" "$out/other" | head -4 | tr '\n' ' ')"
}

inline() {
    cat > "$out/both.c" << 'END'
#define INLINE inline __attribute__((always_inline))
#define OUTER INLINE
extern long steep(long start);
extern long outer(long first);
INLINE long steep(long start) { long high = start * 3; if (start > 4) { long more = high + start; high = more * more; } return high; }
OUTER long outer(long first) { return steep(first) + first; }
long third(long at) { return outer(at) * 2; }
END
    # third uses outer: only a function that is inlined somewhere loses its name
    # The same with a function that is not inline: it has a name of its own
    sed 's/^#define INLINE .*/#define INLINE/' "$out/both.c" > "$out/steep.c"
    sed 's/^#define OUTER .*/#define OUTER/' "$out/both.c" > "$out/outer.c"
    learns both 0
    learns steep 0
    learns outer 0
    same steep both steep
    same outer both outer
}

clone() {
    cat > "$out/clone.c" << 'END'
static __attribute__((noinline)) long walk(long *p, long n) { if (p == 0) return 0; long s = 0; for (long i = 0; i < n; i++) { s += p[i] * i; if (s > 1000) s = s / 3; if (s == 77) s = p[0] / (n + 1); } return s; }
long five(long *p) { return walk(p, 5) + 1; }
long any(long *p, long n) { return walk(p, n) * 2; }
END
    cp "$out/clone.c" "$out/plain.c"
    learns clone 1 -- -fipa-cp -fipa-cp-clone
    grep -q 'call walk\.constprop' "$out/clone.j10" || wrong "gcc made no clone of walk"
    learns plain 0
    same walk clone plain
    same any clone plain
}

nameless() {
    echo 'long once(long a) { return a + 1; }' > "$out/nameless.c"
    mkdir "$out/bin"
    printf '#!/bin/sh\n%s "$@" | sed "/DW_AT_name .*once/d"\n' "$(command -v objdump)" > "$out/bin/objdump"
    chmod +x "$out/bin/objdump"
    PATH=$out/bin:$PATH
    learns nameless 1
    [ ! -s "$out/nameless.j10" ] || wrong "it printed $(head -1 "$out/nameless.j10")"
    grep -q '^ *a function without a name$' "$out/nameless.err" || wrong "it said $(head -2 "$out/nameless.err" | tr '\n' ' ')"
}

jump() {
    echo 'long leave(long a, void *p) { if (a > 5) return 7; goto *p; }' > "$out/jump.c"
    learns jump 1
    grep -q '^#   why:  a jump out of the function (gcc: jmp' "$out/jump.j10" || wrong "$(grep 'why:' "$out/jump.j10")"
}

multiply() {
    cat > "$out/multiply.c" << 'END'
int times(int c) { return c * 100; }
unsigned scale(unsigned c) { return c * 100; }
int cut(long c) { int low = c; return low * low; }
END
    learns multiply 1
    for name in times scale; do
        code multiply $name > "$out/one"
        grep -q "^    imul 100, " "$out/one" || wrong "$name: $(grep 'why:' "$out/multiply.j10")"
    done
    # A multiply with two operands reads the one it writes, and this one was a long
    grep -q "^#   why: .*imull .* reads the low 32 bits" "$out/multiply.j10" || wrong "cut is not refused for its multiply"
}

# tests/learn/unnamed has a C file, and what objdump said of it with a few places damaged:
# the name of hash's first parameter is gone.  (Seed 76 of self/learntest.sh found it.)
unnamed() {
    cp tests/learn/unnamed/unnamed.c "$out/unnamed.c"
    mkdir "$out/bin"
    cat > "$out/bin/objdump" << END
#!/bin/sh
case \$1 in --dwarf=info) said=info ;; --dwarf=loc) said=loc ;; -d) said=code ;; -s) said=data ;; *) said=lines ;; esac
cat "$PWD/tests/learn/unnamed/\$said"
END
    chmod +x "$out/bin/objdump"
    PATH=$out/bin:$PATH
    learns unnamed 1
    sed -n '/^# hash: not written/,/why:/p' "$out/unnamed.j10" | grep -q '^#   why:  parameter 1 has no name$' \
        || wrong "hash: $(sed -n '/^# hash:/,/why:/p' "$out/unnamed.j10" | tail -1)"
    # (the others are refused as well, each for a reason of its own: the type of k is gone too)
    for each in "sum an index scaled by 1" "say a variable on the stack" "pick the parameter k is a type"; do
        sed -n "/^# ${each%% *}: not written/,/why:/p" "$out/unnamed.j10" | grep -q "^#   why:  ${each#* }" \
            || wrong "${each%% *} has another reason: $(sed -n "/^# ${each%% *}:/,/why:/p" "$out/unnamed.j10" | tail -1)"
    done
    # C23 allows it, and gcc from 11 on: an older one has only the damaged text above
    PATH=${PATH#*:}
    echo 'long second(long, long b) { long c = b * 3; return c + b; } long third(long a) { return a + 3; }' > "$out/c23.c"
    if gcc -c -o "$out/c23.o" "$out/c23.c" 2> /dev/null; then
        learns c23 1
        grep -q '^#   why:  parameter 1 has no name$' "$out/c23.j10" || wrong "second: $(grep 'why:' "$out/c23.j10")"
        grep -q '^function third {' "$out/c23.j10" || wrong "third is not written"
    fi
}

case $part in
    inline|clone|nameless|jump|multiply|unnamed) $part ;;
    *) echo "learncode.sh: no part $part" >&2; exit 2 ;;
esac

#!/bin/sh
# self/atest.sh - ./jp10-seed asm against self/check asm.
#
#   sh self/atest.sh
#
# The same files as self/ctest.sh: the listing, or the messages of a file that
# ./jp10-seed refuses.  For a program the .s a build writes is compared too, and so are
# the program and its line map.
#
# A file ./jp10-seed accepts is then compared again with --check, in the test build
# (JP10_TEST_BUILD=1), and with both.  "checked" counts those comparisons.
# One is left out: the listing of self/check.j10 in the test build and with
# both, which takes ./jp10-seed 100 seconds each.  Its .s is compared.

cd "$(dirname "$0")/.." || exit 2

mkdir -p self/scratch
export TMPDIR=self/scratch

# self/test.sh has built it, and sets JP10_BUILT.
if [ -z "${JP10_BUILT:-}" ]; then
    echo "building the JP10 checker"
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

find lib self tests apps games -path tests/out -prune -o -path self/scratch -prune -o -name '*.j10' -print \
    | sort > "$tmp/files"

# JP10_PART="K N" takes every Nth file from the Kth, counted from 0, by size.
if [ -n "${JP10_PART:-}" ]; then
    xargs -d '\n' stat -c '%s %n' < "$tmp/files" | sort -k1,1nr -k2 \
        | awk -v part="$JP10_PART" 'BEGIN { split(part, p, " ") }
            (NR - 1) % p[2] == p[1] { sub(/^[0-9]+ /, ""); print }' | sort > "$tmp/part"
    mv "$tmp/part" "$tmp/files"
fi

: > "$tmp/libindex"
: > "$tmp/libnames"
find apps games -name '*.j10' | sort | while IFS= read -r f; do
    name=$(sed -n 's/^library //p' "$f" | head -n 1 | awk '{ print $1 }')
    [ -n "$name" ] || continue
    [ -f "lib/$name.j10" ] && continue
    if grep -F -x -q -- "$name" "$tmp/libnames"; then
        continue
    fi
    printf '%s\n' "$name" >> "$tmp/libnames"
    printf '%s\t%s\n' "$name" "$f" >> "$tmp/libindex"
done
if [ -f tests/header/mylib.expected ]; then
    printf 'mylib\ttests/header/mylib.expected\n' >> "$tmp/libindex"
fi

stage_of() {
    srcfile=$1
    progdir=$(dirname "$srcfile")
    : > "$tmp/seen"
    : > "$tmp/closure"
    : > "$tmp/q"
    printf '%s\n' "$srcfile" > "$tmp/q"
    qi=0
    need_stage=0
    while :; do
        qi=$((qi + 1))
        cur=$(sed -n "${qi}p" "$tmp/q")
        [ -n "$cur" ] || break
        dir=$(dirname "$cur")
        sed -n 's/^use //p' "$cur" > "$tmp/uses"
        while IFS= read -r useline; do
            name=$(printf '%s\n' "$useline" | awk '{ print $1 }')
            [ -n "$name" ] || continue
            if grep -F -x -q -- "$name" "$tmp/seen"; then
                continue
            fi
            if [ -f "$dir/$name.j10" ]; then
                got="$dir/$name.j10"
            elif [ -f "lib/$name.j10" ]; then
                printf '%s\n' "$name" >> "$tmp/seen"
                continue
            else
                got=$(awk -F '\t' -v n="$name" '$1 == n { print $2; exit }' "$tmp/libindex")
                [ -n "$got" ] || continue
            fi
            case "$got" in
                lib/*) printf '%s\n' "$name" >> "$tmp/seen"; continue ;;
            esac
            printf '%s\n' "$name" >> "$tmp/seen"
            printf '%s\t%s\n' "$name" "$got" >> "$tmp/closure"
            printf '%s\n' "$got" >> "$tmp/q"
            if [ "$got" != "$progdir/$name.j10" ]; then
                need_stage=1
            fi
        done < "$tmp/uses"
    done
    if [ "$need_stage" -eq 0 ]; then
        printf '%s\n' "$srcfile"
        return
    fi
    dest=$(mktemp -d "$tmp/stage.XXXXXX")
    cp "$srcfile" "$dest/$(basename "$srcfile")"
    while IFS= read -r row; do
        name=${row%%	*}
        got=${row#*	}
        cp "$got" "$dest/$name.j10"
    done < "$tmp/closure"
    printf '%s\n' "$dest/$(basename "$srcfile")"
}

# A function body.  The functions section is not one.
has_body() {
    awk '{ sub(/#.*/, "") } $1 == "function" { found = 1 } END { exit found ? 0 : 1 }' "$1"
}

mkdir -p "$tmp/bin"
cat > "$tmp/bin/as" << 'EOF'
#!/bin/sh
for a in "$@"; do
    case $a in
        *.s) cp "$a" "$AS_SAVE" ;;
    esac
done
exec /usr/bin/as "$@"
EOF
chmod +x "$tmp/bin/as"

# The program and its line map, NAME and NAME.jplmap, as ./jp10-seed left them and as
# ./self/check did: byte for byte the same.  tests/mapcheck.sh has what is right.
# kept: those of ./jp10-seed are put aside, so that self/check makes both.
kept() {
    rm -f "$tmp/c.prog" "$tmp/c.map"
    [ ! -f "${src%.j10}" ] || mv "${src%.j10}" "$tmp/c.prog"
    [ ! -f "${src%.j10}.jplmap" ] || mv "${src%.j10}.jplmap" "$tmp/c.map"
}
# a_map STATUS: neither is there after a build that fails.
a_map() {
    if [ "$1" -ne 0 ]; then
        [ ! -e "$tmp/c.prog" ] && [ ! -e "$tmp/c.map" ] && [ ! -e "${src%.j10}" ] && [ ! -e "${src%.j10}.jplmap" ] && return 0
        echo "FAIL a build that fails leaves something: $path"
        return 1
    fi
    cmp "$tmp/c.prog" "${src%.j10}" && cmp "$tmp/c.map" "${src%.j10}.jplmap" || {
        echo "FAIL the program or its line map: $path"
        diff "$tmp/c.map" "${src%.j10}.jplmap" | head -n 20
        return 1
    }
    maps=$((maps + 1))
}

# The warnings of as name the folder of the build, which has another name each time.
no_folder() { sed -i 's/jp10-build-[A-Za-z0-9]*/jp10-build/' "$@"; }

# modes PATH: the file in the three other ways.  $run and $tmp/closure are its
# own, and so is $sys, its declarations file or nothing.
modes() {
    bad=0
    mdir=$tmp/modes
    rm -rf "$mdir"
    mkdir -p "$mdir"
    cp "$run" "$mdir/"
    while IFS= read -r row; do
        cp "${row#*	}" "$mdir/${row%%	*}.j10"
    done < "$tmp/closure"
    src=$mdir/$(basename "$run")
    for mode in check test both; do
        flag=
        junk=0
        [ "$mode" = test ] || flag=--check
        [ "$mode" = check ] || junk=1
        for cmd in asm build; do
            if [ "$cmd" = build ]; then
                [ "$body" -eq 1 ] && grep -q '^program ' "$path" || continue
            elif [ "$path" = self/check.j10 ] && [ "$mode" != check ]; then
                continue
            fi
            rm -f "$tmp/c.s" "$tmp/j.s"
            JP10_TEST_BUILD=$junk JP10_SYSCALLS=$sys AS_SAVE=$tmp/c.s PATH="$tmp/bin:$PATH" \
                ./jp10-seed $cmd $flag "$src" > "$tmp/c.out" 2> "$tmp/c.err"
            cs=$?
            [ "$cmd" = asm ] || kept
            JP10_TEST_BUILD=$junk JP10_SYSCALLS=$sys AS_SAVE=$tmp/j.s PATH="$tmp/bin:$PATH" \
                ./self/check $cmd $flag "$src" > "$tmp/j.out" 2> "$tmp/j.err"
            js=$?
            no_folder "$tmp/c.err" "$tmp/j.err"
            # Neither has a .s when the listing is asked for, or the build
            # stops before it.
            [ -f "$tmp/c.s" ] || [ -f "$tmp/j.s" ] || : | tee "$tmp/c.s" > "$tmp/j.s"
            if [ "$cs" -eq "$js" ] && cmp -s "$tmp/c.out" "$tmp/j.out" \
                && cmp -s "$tmp/c.err" "$tmp/j.err" && cmp -s "$tmp/c.s" "$tmp/j.s"; then
                checked=$((checked + 1))
                if [ "$cmd" = build ]; then
                    a_map "$cs" || bad=1
                fi
            else
                bad=1
                echo "FAIL $cmd, $mode: $path"
                echo "    C status $cs, JP10 status $js"
                diff -u "$tmp/c.err" "$tmp/j.err" | head -n 20
                diff -u "$tmp/c.out" "$tmp/j.out" | head -n 30
                diff -u "$tmp/c.s" "$tmp/j.s" | head -n 30
            fi
        done
    done
    return "$bad"
}

checked=0
maps=0
match=0
fail=0
n=0
built=0
refused=0

while IFS= read -r path; do
    n=$((n + 1))
    base=${path%.j10}
    run=$(stage_of "$path")
    if [ -f "$base.syscalls" ]; then
        JP10_SYSCALLS="$base.syscalls" ./jp10-seed asm "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
    else
        ./jp10-seed asm "$run" > "$tmp/c.out" 2> "$tmp/c.err"
        cs=$?
    fi
    body=0
    if has_body "$path"; then
        body=1
    fi
    if [ -f "$base.syscalls" ]; then
        JP10_SYSCALLS="$base.syscalls" ./self/check asm "$run" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    else
        ./self/check asm "$run" > "$tmp/j.out" 2> "$tmp/j.err"
        js=$?
    fi
    ok=0
    if [ "$cs" -eq "$js" ] && cmp -s "$tmp/c.out" "$tmp/j.out" && cmp -s "$tmp/c.err" "$tmp/j.err"; then
        ok=1
    else
        echo "FAIL $path"
        echo "    C status $cs, JP10 status $js"
        diff -u "$tmp/c.err" "$tmp/j.err" | head -n 30
        diff -u "$tmp/c.out" "$tmp/j.out" | head -n 40
    fi
    accepted=1
    if [ "$cs" -ne 0 ]; then
        refused=$((refused + 1))
        accepted=0
    fi
    if [ "$ok" -eq 1 ] && [ "$body" -eq 1 ] && [ "$cs" -eq 0 ] && grep -q '^program ' "$path"; then
        bdir=$tmp/bld
        rm -rf "$bdir"
        mkdir -p "$bdir"
        # The program, and its own libraries, which stage_of found.  No .s
        # is left from the file before this one.
        rm -f "$tmp/c.s" "$tmp/j.s"
        cp "$run" "$bdir/$(basename "$run")"
        while IFS= read -r row; do
            cp "${row#*	}" "$bdir/${row%%	*}.j10"
        done < "$tmp/closure"
        src=$bdir/$(basename "$run")
        if [ -f "$base.syscalls" ]; then
            JP10_SYSCALLS="$base.syscalls" AS_SAVE=$tmp/c.s PATH="$tmp/bin:$PATH" \
                ./jp10-seed build "$src" > "$tmp/c.bout" 2> "$tmp/c.berr"
            cbs=$?
        else
            AS_SAVE=$tmp/c.s PATH="$tmp/bin:$PATH" \
                ./jp10-seed build "$src" > "$tmp/c.bout" 2> "$tmp/c.berr"
            cbs=$?
        fi
        kept
        if [ -f "$base.syscalls" ]; then
            JP10_SYSCALLS="$base.syscalls" AS_SAVE=$tmp/j.s PATH="$tmp/bin:$PATH" \
                ./self/check build "$src" > "$tmp/j.bout" 2> "$tmp/j.berr"
            jbs=$?
        else
            AS_SAVE=$tmp/j.s PATH="$tmp/bin:$PATH" \
                ./self/check build "$src" > "$tmp/j.bout" 2> "$tmp/j.berr"
            jbs=$?
        fi
        no_folder "$tmp/c.berr" "$tmp/j.berr"
        # A build that stops before the .s, as for a C library that is not
        # installed, has to stop so in both.
        if [ "$cbs" -ne 0 ] && [ ! -f "$tmp/c.s" ] && [ ! -f "$tmp/j.s" ]; then
            : > "$tmp/c.s"
            : > "$tmp/j.s"
        fi
        if [ "$cbs" -eq "$jbs" ] && cmp -s "$tmp/c.s" "$tmp/j.s" \
            && cmp -s "$tmp/c.bout" "$tmp/j.bout" && cmp -s "$tmp/c.berr" "$tmp/j.berr"; then
            [ "$cbs" -ne 0 ] || built=$((built + 1))
            a_map "$cbs" || ok=0
        else
            ok=0
            echo "FAIL .s $path"
            echo "    C status $cbs, JP10 status $jbs"
            diff -u "$tmp/c.berr" "$tmp/j.berr" | head -n 20
            diff -u "$tmp/c.s" "$tmp/j.s" | head -n 40
        fi
    fi
    if [ "$accepted" -eq 1 ]; then
        sys=
        [ ! -f "$base.syscalls" ] || sys=$base.syscalls
        modes "$path" || ok=0
    fi
    if [ "$ok" -eq 1 ]; then
        match=$((match + 1))
    else
        fail=$((fail + 1))
    fi
done < "$tmp/files"

echo "files $n"
echo "match $match"
echo "refused $refused"
echo "built $built"
echo "checked $checked"
echo "maps $maps"
echo "fail $fail"
[ "$fail" -eq 0 ]

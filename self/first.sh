#!/bin/sh
# self/first.sh - jp10 on a computer that has none: from its assembly, with as and ld.
#
#   sh self/first.sh write [TRANSLATOR]   writes self/check.s, here (./jp10-seed is the default)
#   sh self/first.sh build                on the new computer: self/check, from self/check.s
#
# "write" keeps what the translator gives to as.  (jp10 asm shows a listing, which as
# cannot take.)  "build" puts the folder of lib/ in, assembles the first translator, lets
# it build self/check.j10, and lets that one build it again: the two have to be the same.
# It works in self/first.tmp, and self/check gets its name only then: a build that fails
# leaves the self/check that was there.  Two that differ stay, as self/check.1 and .2.
# It needs as, ld and sh, and sed, cmp, cp, mv, rm, mkdir, chmod and dirname.  No C, and
# no make.  The paper is docs/papers/drop-c.md, "Building it on a new computer".

unset CDPATH
cd "$(dirname "$0")/.." || exit 2
root=$PWD
tab=$(printf '\t')
# The line with the folder of lib/ in it
line="^$tab\\.asciz$tab\"/.*/lib/\"\$"

stop() {
    echo "self/first.sh: $*" >&2
    exit 1
}

# What is built goes by the files alone.  These would change it, or what is left over:
# the three that a build reads, and those of ld.  self/ytest.sh sees to it that jp10 reads
# no other but JP10_LEARN_DEBUG, which only jp10 learn looks at.
own_environment() {
    cleared=
    for v in JP10_TEST_BUILD JP10_SYSCALLS JP10_NO_GUARD LDEMULATION GNUTARGET LD_RUN_PATH; do
        eval "[ -z \"\${$v+set}\" ]" || cleared="$cleared${cleared:+, }$v"
        unset "$v"
    done
    [ -z "$cleared" ] || echo "self/first.sh: set in the environment, and not used here: $cleared" >&2
    export LC_ALL=C
}

write_s() {
    [ -f self/where.j10 ] || stop "self/where.j10 is not here: run make first"
    tr=${1:-./jp10-seed}
    case $tr in /*) ;; *) tr=$root/$tr ;; esac
    as=$(command -v as) || stop "there is no as"
    d=$(mktemp -d) || exit 2
    trap 'rm -rf "$d"' EXIT
    mkdir "$d/bin" "$d/self"
    cp self/*.j10 "$d/self/" || exit 2
    printf '#!/bin/sh\nfor a; do case $a in *.s) cp "$a" "$KEPT" ;; esac; done\nexec "%s" "$@"\n' "$as" > "$d/bin/as"
    chmod +x "$d/bin/as"
    (cd "$d" && KEPT=$d/check.s PATH=$d/bin:$PATH "$tr" build self/check.j10) > "$d/said" 2>&1 || {
        cat "$d/said" >&2
        stop "self/check.j10 does not build"
    }
    [ -s "$d/check.s" ] || stop "as was given no .s"
    cp "$d/check.s" self/check.s
}

# May it begin?  Nothing is touched before this.
look_first() {
    [ -f self/check.s ] || stop "self/check.s is not here: sh self/first.sh write makes it"
    case $root in *[\"\\]*) stop "the name of this folder has a \" or a \\ in it: use another" ;; esac
    [ "$(sed -n "\\|$line|p" self/check.s | sed -n '$=')" = 1 ] ||
        stop "self/check.s does not name the folder of lib/ in one line"
    as=$(command -v as) || stop "there is no as"
}

# The folder it works in.  The debug information names the folder that as runs in: a
# stand-in before it goes to this one first, so what is built there is, to the byte, what
# is built here.
make_room() {
    new=$root/self/first.tmp
    rm -rf "$new"
    trap 'rm -rf "$new"' EXIT
    trap 'exit 1' HUP INT TERM
    mkdir "$new" "$new/self" "$new/bin" && cp self/*.j10 "$new/self/" || exit 1
    printf '#!/bin/sh\ncd "$FIRST_ROOT" && exec "$FIRST_AS" "$@"\n' > "$new/bin/as" && chmod +x "$new/bin/as" || exit 1
}

first_one() {
    to=$(printf '%s\n' "$root" | sed 's/[&|]/\\&/g')
    sed "s|$line|$tab.asciz$tab\"$to/lib/\"|" self/check.s > "$new/first.s" &&
    as -o "$new/first.o" "$new/first.s" &&
    ld -e start -o "$new/first" "$new/first.o" || stop "the first translator cannot be made"
}

write_where() {
    printf '%s\n' '# Written by make: where lib/ is, when it is not beside jp10.' \
        'library where' '' \
        "text    public built_dir = \"$root/lib/\"" > "$new/self/where.j10" || exit 1
}

# by TRANSLATOR: it builds self/check.j10 in the new folder
by() {
    (cd "$new" && FIRST_ROOT=$root FIRST_AS=$as PATH=$new/bin:$PATH "$new/$1" build self/check.j10)
}

build_twice() {
    by first || stop "the first translator does not build self/check.j10"
    mv "$new/self/check" "$new/second" && mv "$new/self/check.jplmap" "$new/second.map" || exit 1
    by second || stop "the second translator does not build self/check.j10"
    cmp -s "$new/second" "$new/self/check" && cmp -s "$new/second.map" "$new/self/check.jplmap" || differ
}

# A program finds its map by its name, so each keeps one.
differ() {
    mv "$new/second" self/check.1 && mv "$new/second.map" self/check.1.jplmap &&
    mv "$new/self/check" self/check.2 && mv "$new/self/check.jplmap" self/check.2.jplmap || exit 1
    had="there is no self/check"
    [ ! -f self/check ] || had="self/check is the one that was here before"
    stop "what the first and the second build is not the same: see self/check.1 and self/check.2; $had"
}

# The only place where self/check changes.  A map of another build is known by its id.
in_place() {
    mv -f "$new/self/where.j10" self/where.j10 &&
    mv -f "$new/self/check.jplmap" self/check.jplmap &&
    mv -f "$new/self/check" self/check || stop "self/check cannot be put in its place"
}

case ${1:-} in
write)
    own_environment
    write_s "${2:-}" ;;
build)
    own_environment
    look_first
    make_room
    first_one
    write_where
    build_twice
    in_place
    rm -f self/check.1 self/check.1.jplmap self/check.2 self/check.2.jplmap
    echo "self/check is built, twice and the same" ;;
*)
    sed -n '2,/^$/s/^# \{0,1\}//p' self/first.sh >&2
    exit 2 ;;
esac

#!/bin/sh
# self/first.sh - jp10 on a computer that has none: from its assembly, with as and ld.
#
#   sh self/first.sh write [TRANSLATOR]   writes self/check.s, here (./jp10 is the default)
#   sh self/first.sh build                on the new computer: self/check, from self/check.s
#
# "write" keeps what the translator gives to as.  (jp10 asm shows a listing, which as
# cannot take.)  "build" puts the folder of lib/ in, assembles the first translator, lets
# it build self/check.j10, and lets that one build it again: the two have to be the same.
# It needs as, ld and sh, and sed, cmp, mv, rm and dirname.  No C, and no make.
# The paper is docs/papers/drop-c.md, "Building it on a new computer".

cd "$(dirname "$0")/.." || exit 2
root=$PWD
tab=$(printf '\t')
# The two lines with the folder of lib/ in them
lines="^$tab\\.asciz$tab\"/.*/lib/\\(syscalls\\.j10\\)\\{0,1\\}\"\$"

stop() {
    echo "self/first.sh: $*" >&2
    exit 1
}

write_s() {
    tr=${1:-./jp10}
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
    [ "$(sed -n "\\|$lines|p" self/check.s | sed -n '$=')" = 2 ] ||
        stop "self/check.s does not name the folder of lib/ in two lines"
}

first_one() {
    to=$(printf '%s\n' "$root" | sed 's/[&|]/\\&/g')
    sed "s|$lines|$tab.asciz$tab\"$to/lib/\\1\"|" self/check.s > self/first.s &&
    as -o self/first.o self/first.s &&
    ld -e start -o self/first self/first.o || stop "the first translator cannot be made"
}

write_where() {
    printf '%s\n' '# Written by make: where lib/ is.  jp10 has the same path built in.' \
        'library where' '' \
        "text    public lib_dir  = \"$root/lib/\"" \
        "        public sys_file = \"$root/lib/syscalls.j10\"" > self/where.j10 || exit 1
}

build_twice() {
    self/first build self/check.j10 || stop "the first translator does not build self/check.j10"
    mv self/check self/second && mv self/check.jplmap self/second.map || exit 1
    self/second build self/check.j10 || stop "the second translator does not build self/check.j10"
    cmp self/second self/check && cmp self/second.map self/check.jplmap ||
        stop "what the first and the second build is not the same"
}

case ${1:-} in
write)
    write_s "${2:-}" ;;
build)
    look_first
    rm -f self/check self/check.jplmap
    first_one
    write_where
    build_twice
    rm -f self/first self/first.o self/first.s self/second self/second.map
    echo "self/check is built, twice and the same" ;;
*)
    sed -n '2,/^$/s/^# \{0,1\}//p' self/first.sh >&2
    exit 2 ;;
esac

#!/bin/sh
# self/release.sh - the three files of a release, in a new folder.
#
#   sh self/release.sh FOLDER [COMMIT]       COMMIT is HEAD unless it is given
#
#   jp10-VERSION-source.tar.gz          the project at COMMIT, and self/check.s
#   jp10-VERSION-x86_64-linux.tar.gz    bin/jp10 and share/jp10/lib, for any folder
#   SHA256SUMS                          of the two
#
# The program is built as anyone can build it again: the tarball of the source is
# unpacked in /usr/local/share/jp10, and there self/first.sh build makes it from
# self/check.s, with as and ld and nothing else.  jp10 has the path of that lib/ in it, so
# whoever builds it in the same folder gets the same bytes.  It is a /usr/local that only
# this script sees (unshare), and the one of the computer is left alone.  Before anything
# is packed, that program and what "make install" puts in /usr/local/bin are held against
# each other: the same to the byte.
# Then the tarball of the program is tried in another folder, with nothing in /usr/local:
# jp10 has to find the lib/ beside it, and build a program with it.
# Nothing here goes to GitHub.  The papers are docs/papers/drop-c.md, "The 2.0 switch", and
# docs/papers/lib-beside.md.
[ -n "$1" ] || { echo "usage: sh self/release.sh FOLDER [COMMIT]" >&2; exit 2; }
export SHELL=/bin/sh LC_ALL=C
unset CDPATH JP10_SYSCALLS JP10_TEST_BUILD JP10_NO_GUARD
umask 022
cd "$(dirname "$0")/.." || exit 2
stop() { echo "self/release.sh: $*" >&2; exit 1; }

commit=$(git rev-parse --verify "${2:-HEAD}^{commit}") || stop "there is no commit ${2:-HEAD}"
[ ! -e "$1" ] || stop "$1 is there already"
unshare -rm mount -t tmpfs none /usr/local 2> /dev/null || stop "Linux gives this user no /usr/local of its own (unshare -rm)"
mkdir -p "$1" || exit 2
to=$(cd "$1" && pwd)
d=$(mktemp -d "$to/work.XXXXXX") || exit 2
trap 'rm -rf "$d"' EXIT
when=$(git log -1 --format=%ct "$commit")
# pack FILE FOLDER NAME...: the same bytes each time, whoever packs it, and when
pack() {
    f=$1 from=$2
    shift 2
    tar -C "$from" --sort=name --format=ustar --owner=0 --group=0 --numeric-owner --mtime="@$when" -cf "$d/tar" "$@" \
        && gzip -9 -n < "$d/tar" > "$to/$f" || stop "$f cannot be packed"
}

git archive "$commit" > "$d/a.tar" || stop "the project cannot be taken out of git"
# The source, and in it the assembly that this source gives.  That names the folder of
# lib/ in its debug information, so it is made in the same folder too.
cat > "$d/write" << 'END'
mount -t tmpfs none /usr/local && mkdir -p /usr/local/share/jp10 && cd /usr/local/share/jp10 || exit 2
tar -xf "$1/a.tar" && make jp10 && sh self/first.sh write || exit 1
cp self/check.s "$1/check.s" && ./jp10 --version > "$1/version"
END
unshare -rm sh "$d/write" "$d" > "$d/said" 2>&1 || { cat "$d/said"; stop "the source does not build"; }
version=$(sed 's/^JP10 //' "$d/version")
name=jp10-$version
tar -xOf "$d/a.tar" lib/syscalls.j10 | sed '/^syscall /q' | grep -qxF "# This lib/ is of JP10 $version" \
    || stop "lib/syscalls.j10 does not say that lib/ is of JP10 $version"
mkdir "$d/$name" && tar -C "$d/$name" -xf "$d/a.tar" && cp "$d/check.s" "$d/$name/self/check.s" || exit 2
! grep -n "$d\|$HOME/" "$d/check.s" || stop "self/check.s names a folder of this computer"
pack "$name-source.tar.gz" "$d" "$name"

# The program, from that tarball alone, and make install's from it too
cat > "$d/build" << 'END'
d=$1 name=$2
mount -t tmpfs none /usr/local && mkdir -p /usr/local/share || exit 2
tar -C /usr/local/share -xzf "$d/../$name-source.tar.gz" && mv "/usr/local/share/$name" /usr/local/share/jp10 && cd /usr/local/share/jp10 || exit 2
sh self/first.sh build && cp self/check "$d/first" && cp self/check.jplmap "$d/first.map" || exit 1
mv /usr/local/share/jp10 /usr/local/source && cd /usr/local/source || exit 2
make install && cp /usr/local/bin/jp10 "$d/installed" || exit 1
END
unshare -rm sh "$d/build" "$d" "$name" > "$d/said" 2>&1 || { cat "$d/said"; stop "the program does not build from the tarball"; }
cmp "$d/first" "$d/installed" || stop "self/first.sh build and make install give two programs"

mkdir -p "$d/local/bin" "$d/local/share/jp10"
cp "$d/first" "$d/local/bin/jp10" && cp -r "$d/$name/lib" "$d/$name/LICENSE" "$d/local/share/jp10/" || exit 2
chmod 755 "$d/local/bin/jp10"
pack "$name-x86_64-linux.tar.gz" "$d/local" bin share

# The program from its tarball alone, in a folder with a space in its name
cat > "$d/try" << 'END'
mount -t tmpfs none /usr/local && mkdir "$1/any folder" && cd "$1/any folder" && tar -xzf "$2" || exit 2
printf '%s\n' 'program hello' 'use print' '' 'functions' '    start()' '' 'code' 'function start {' \
    '    call print("found\n")' '    call exit(0)' '}' > hello.j10
bin/jp10 run hello.j10
END
said=$(unshare -rm sh "$d/try" "$d" "$to/$name-x86_64-linux.tar.gz" 2>&1)
[ "$said" = found ] || { echo "$said"; stop "the program does not work from its tarball in another folder"; }
(cd "$to" && sha256sum "$name-source.tar.gz" "$name-x86_64-linux.tar.gz" > SHA256SUMS) || exit 2
cat "$to/SHA256SUMS"
echo "jp10 itself: $(sha256sum < "$d/first" | cut -d' ' -f1)"
echo "built with: $(as --version | head -1); $(ld --version | head -1)"

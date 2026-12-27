#!/bin/sh
# make-folder.sh - fill a folder with files for testing dupes and the
# files library (stage 9).
#
#   sh tests/dupes-scripts/make-folder.sh DIR difficult
#   sh tests/dupes-scripts/make-folder.sh DIR random SEED
#
# difficult: duplicates of every size around the 4096-byte first hash and
# the 65536-byte reads; files of the same size that differ only in their
# last byte (or their first); empty files; names with spaces, a newline,
# glob characters, a leading dot, bytes that are not UTF-8 and 255 bytes;
# a path longer than Linux takes; hard links; symbolic links to a file, to
# a folder and in a loop; a pipe; a folder and a file that cannot be read
# (unless run as root, who can read them anyway).
#
# random SEED: a few hundred files in nested folders, with sizes chosen
# so that many share a size, and some copies among them.
#
# Only sh, awk, mkdir, ln, chmod and mkfifo.  DIR must not exist yet.
[ -n "$1" ] && [ -n "$2" ] || { echo "usage: sh tests/dupes-scripts/make-folder.sh DIR difficult|random [SEED]" >&2; exit 2; }
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
DIR=$1
KIND=$2
SEED=${3:-1}
set -e
mkdir "$DIR"
cd "$DIR"

# file NAME SIZE SEED [LASTBYTE]: SIZE bytes of text worked out from SEED;
# with LASTBYTE, the last byte is that character instead
file() {
    awk -v size="$2" -v seed="$3" -v last="$4" 'BEGIN {
        srand(seed); s = ""
        while (length(s) < size) s = s sprintf("%x", int(rand() * 4294967296)) (rand() < 0.05 ? "\n" : "")
        s = substr(s, 1, size)
        if (last != "" && size > 0) s = substr(s, 1, size - 1) last
        printf "%s", s
    }' > "$1"
}

if [ "$KIND" = difficult ]; then
    mkdir -p Docs/old Photos/2024 Photos/backup "with space" empty deep .hidden
    # copies around the first hash's 4096 bytes and the 65536-byte reads
    for size in 1 2 100 4095 4096 4097 65535 65536 65537 200000; do
        file "Docs/a$size" $size $size
        file "Docs/old/a$size" $size $size
    done
    file "Photos/2024/IMG 0412.jpg" 70000 7
    file "Photos/backup/IMG 0412.jpg" 70000 7
    file "Photos/IMG 0412 (1).jpg" 70000 7
    # the same size, a different last byte; and a different first byte
    file "Docs/last5000a" 5000 50 x
    file "Docs/last5000b" 5000 50 y
    file "Docs/last70000a" 70000 51 x
    file "Docs/last70000b" 70000 51 y
    file "Docs/first300a" 300 52
    { printf 'Z'; file /dev/stdout 299 53; } > "Docs/first300b"
    # empty files (only -z counts them)
    : > empty/one
    : > empty/two
    : > "with space/three"
    # odd names
    file "with space/a b" 64 64
    file "with space/x  y" 64 64
    file "$(printf 'new\nline')" 64 64
    file "glob*?[x]" 64 64
    file ".hidden/copy" 64 64
    file ".dotfile" 64 64
    file "$(printf 'not\377utf8')" 64 64
    long=$(awk 'BEGIN { while (length(s) < 255) s = s "n"; print s }')
    file "$long" 64 64
    # a path longer than Linux takes: 17 folders of 250 bytes
    sub=$(awk 'BEGIN { while (length(s) < 250) s = s "d"; print s }')
    (cd deep && for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17; do
        mkdir "$sub" && cd -P "$sub"
    done && file inside 64 64)       # each level made from inside the one above
    # hard links: one file, several names
    ln "Docs/a100" "Docs/a100.hard"
    ln "Docs/a100" "Photos/a100.hard"
    # symbolic links, never followed: to a file, to a folder, in a loop
    ln -s ../Docs/a100 Photos/to-a100
    ln -s ../Docs Photos/to-docs
    ln -s loop2 loop1
    ln -s loop1 loop2
    mkfifo pipe
    # what cannot be read
    mkdir locked
    file locked/inside 64 64
    chmod 000 locked
    file "Docs/unreadable" 4096 4096
    chmod 000 "Docs/unreadable"
else
    # random: folders three deep, sizes from a short list so many match
    awk -v seed="$SEED" 'BEGIN {
        srand(seed)
        n = 300 + int(rand() * 200)
        for (i = 0; i < n; i++) {
            d = "f" int(rand() * 6) "/g" int(rand() * 4)
            if (rand() < 0.3) d = d "/h" int(rand() * 3)
            k = int(rand() * 8)
            size = (k == 0) ? 0 : (k == 1) ? 1 : (k == 2) ? 4096 : (k == 3) ? 4097 \
                 : (k == 4) ? 65536 + int(rand() * 3) : int(rand() * 9000)
            content = (rand() < 0.4) ? int(rand() * 10) : 1000 + i
            print d, "file" i, size, content
        }
    }' | while read -r d name size content; do
        mkdir -p "$d"
        file "$d/$name" "$size" "$content"
    done
fi

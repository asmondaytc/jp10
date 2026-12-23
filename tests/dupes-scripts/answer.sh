#!/bin/sh
# answer.sh - what dupes -p must print, worked out with find, cmp and awk
#
#   sh tests/dupes-scripts/answer.sh [DIR|FILE ...]
#
# It shares nothing with dupes or with nasmkit, and does it the slow, sure
# way: every regular file of at least one byte that find reaches below the
# folders and files named, without following links; one name for each
# file (the smallest, byte by byte, of the names found for it: its hard
# links are one file); files of the same size compared with cmp; and each
# set of two or more files with the same bytes is a group.  It prints the
# groups as dupes -p does: most bytes wasted first ((files - 1) x size),
# then by the first path, and in each group the paths byte by byte, as
# "GROUP SIZE PATH".  A file it cannot read is in no group, nor is a path
# of 4096 bytes or more, which Linux does not take.
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
LC_ALL=C
export LC_ALL

find "$@" -type f -printf '%D %i %s %p\0' 2> /dev/null | awk '
BEGIN { RS = "\0" }

function quoted(s) {                    # for the shell, inside single quotes
    gsub(/\047/, "\047\\\047\047", s)
    return "\047" s "\047"
}

function same(a, b) {
    return system("cmp -s -- " quoted(a) " " quoted(b)) == 0
}

function readable(p) {
    return system("test -r " quoted(p)) == 0
}

# sort a[1..n] byte by byte (insertion: the lists are short)
function sort_paths(a, n,    i, j, t) {
    for (i = 2; i <= n; i++) {
        t = a[i]
        for (j = i - 1; j >= 1 && a[j] > t; j--)
            a[j + 1] = a[j]
        a[j + 1] = t
    }
}

{
    # dev, inode, size, then the path, which may hold spaces and new lines
    dev = $1; ino = $2; size = $3
    path = substr($0, length(dev) + length(ino) + length(size) + 4)
    if (size == 0 || length(path) >= 4096)
        next
    key = dev " " ino
    if (!(key in name) || path < name[key]) {
        if (!(key in name))
            keys[++nkeys] = key
        name[key] = path
        bytes[key] = size
    }
}

END {
    # files of the same size, then the same bytes
    ngroups = 0
    for (k = 1; k <= nkeys; k++) {
        key = keys[k]
        p = name[key]
        if (!readable(p))
            continue
        s = bytes[key]
        placed = 0
        for (g = 1; g <= ngroups && !placed; g++)
            if (gsize[g] == s && same(member[g, 1], p)) {
                member[g, ++count[g]] = p
                placed = 1
            }
        if (!placed) {
            ngroups++
            gsize[ngroups] = s
            count[ngroups] = 1
            member[ngroups, 1] = p
        }
    }
    # the groups of two or more, their paths in order
    n = 0
    for (g = 1; g <= ngroups; g++) {
        if (count[g] < 2)
            continue
        delete list
        for (i = 1; i <= count[g]; i++)
            list[i] = member[g, i]
        sort_paths(list, count[g])
        n++
        waste[n] = (count[g] - 1) * gsize[g]
        first[n] = list[1]
        cnt[n] = count[g]
        sz[n] = gsize[g]
        for (i = 1; i <= count[g]; i++)
            plist[n, i] = list[i]
        order[n] = n
    }
    # most bytes wasted first, then by the first path
    for (i = 2; i <= n; i++) {
        t = order[i]
        for (j = i - 1; j >= 1 && (waste[order[j]] < waste[t] \
                || (waste[order[j]] == waste[t] && first[order[j]] > first[t])); j--)
            order[j + 1] = order[j]
        order[j + 1] = t
    }
    for (i = 1; i <= n; i++) {
        g = order[i]
        for (k = 1; k <= cnt[g]; k++)
            printf "%d %d %s\n", i, sz[g], plist[g, k]
    }
}
'

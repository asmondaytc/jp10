#!/bin/sh
# public-list.sh - the list of every public declaration in lib/ (stage 9)
#
#   sh tests/public-list.sh write [JP10]   tests/public.list as lib/ is now
#                                          (make public-list)
#   sh tests/public-list.sh check [JP10]   lib/ against the list (make test)
#
# The list holds, for each library in lib/, what jp10 public gives: each
# public declaration on a line of its own, and each note of its Changes
# banner as "note DATE NAME".  check fails when a declaration in the list
# has changed or gone, and the library has no new note for its name: the
# library has more notes for that name than the list has, so a second change
# on the same day needs a second note.  Something new needs no note
# (chapter 5); check names it, and make public-list adds it.  write runs
# check first, and writes nothing if it fails: it is not a way round it.
#
# A file jp10 header wrote, such as lib/sdl2.j10, stays out of the list: it
# changes with the C library's version, and tests/tools/hdrcheck holds it
# against the real header instead (stage 10).
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
LIST=tests/public.list
JP10=${2:-./jp10}
TAB=$(printf '\t')

current() {
    for f in lib/*.j10; do
        grep -q '^library ' "$f" || continue        # syscalls.j10 is not a library
        grep -q '^# Made by: jp10 header ' "$f" && continue
        "$JP10" public "$f" > "$LIST.one" || { rm -f "$LIST.one"; exit 2; }
        # what a function asks the kernel for passes to nobody, so a change of it
        # breaks no program (docs/papers/ask.md)
        sed "/^\\(function\\|callback\\) /s/ asks [a-z0-9_, ]*\$//; s|^|$f$TAB|" "$LIST.one"
    done
    rm -f "$LIST.one"
}

check() {
    [ -f "$LIST" ] || { echo "there is no $LIST: make public-list writes it"; exit 1; }
    current > "$LIST.now" || exit 2
    awk -F "$TAB" -v list="$LIST" '
    # the key of a line: its file, its kind and its name
    function key(file, text,    parts, name) {
        split(text, parts, " ")
        name = parts[2]
        sub(/\(.*/, "", name)
        return file " " parts[1] " " name
    }
    function name_of(text,    parts, name) {
        split(text, parts, " ")
        name = parts[2]
        sub(/\(.*/, "", name)
        return name
    }
    FNR == NR {                         # the list
        if ($2 ~ /^note /) { split($2, n, " "); oldnote[$1 " " n[3]]++; next }
        k = key($1, $2); old[k] = $2; oldfile[k] = $1; order[++nold] = k
        next
    }
    {                                   # lib/ now
        if ($2 ~ /^note /) { split($2, n, " "); newnote[$1 " " n[3]]++; next }
        k = key($1, $2); now[k] = $2; nowfile[k] = $1; norder[++nnow] = k
    }
    # a new note for this name in this file: more notes than the list has,
    # so two notes with the same date and name count as two
    function noted(file, name) {
        return newnote[file " " name] + 0 > oldnote[file " " name] + 0
    }
    END {
        bad = 0
        for (i = 1; i <= nold; i++) {
            k = order[i]
            if ((k in now) && now[k] == old[k])
                continue
            name = name_of(old[k])
            if (noted(oldfile[k], name))
                continue
            bad++
            if (k in now)
                printf "%s: %s changed without a note\n    was: %s\n    now: %s\n", oldfile[k], name, old[k], now[k]
            else
                printf "%s: %s is gone without a note\n    was: %s\n", oldfile[k], name, old[k]
            printf "    Add a note for %s to the Changes banner at the top of %s:\n", name, oldfile[k]
            printf "    ##  DATE  %s, then lines of ##      was: ... now: ... fix: ... why: ...\n", name
            printf "    Then make public-list accepts it.\n"
        }
        for (i = 1; i <= nnow; i++)
            if (!(norder[i] in old))
                new++
        if (new > 0)
            printf "new: %d public declaration%s not in %s yet; make public-list adds %s\n", \
                   new, new == 1 ? "" : "s", list, new == 1 ? "it" : "them"
        exit (bad > 0)
    }' "$LIST" "$LIST.now"
    status=$?
    rm -f "$LIST.now"
    return $status
}

case $1 in
write)
    if [ -f "$LIST" ]; then
        check || { echo "$LIST is not written: add the notes above first"; exit 1; }
    fi
    current > "$LIST.new" && mv "$LIST.new" "$LIST"
    echo "$LIST: $(grep -cv "${TAB}note " "$LIST") public declarations, $(grep -c "${TAB}note " "$LIST") notes"
    ;;
check)
    check
    exit $?
    ;;
*)
    echo "usage: sh tests/public-list.sh write|check [JP10]"
    exit 2
    ;;
esac

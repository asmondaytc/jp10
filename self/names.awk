# No line of self/ compares a word with the name of an instruction or a jump: what a
# line is, the parser asked the table once.  For self/grid.sh:
#
#   awk -f self/names.awk self/instr.j10 FILE FILE [FILE FILE]...
#
# The names come from the table, and each file is given twice: first for its texts that
# are such a name, since t_fit = "fit" hides one.  A name goes only to a function that
# writes it, one of the list here.  To begins, a text that a name starts with does not
# go either.
BEGIN {
    n = split("buf_add emit_compare emit_num emit_sized emit_sse emit_two fail_jump ginst gop0 note_fail put_jump set_lab", w, " ")
    for (i = 1; i <= n; i++) writes[w[i]] = 1
}
FNR == 1 { turn[FILENAME]++ }
FILENAME ~ /instr\.j10$/ {
    if (/^ +\{ name = "[a-z0-9]+", id = /) { split($0, w, "\""); name[w[2]] = 1; names++ }
    next
}
turn[FILENAME] == 1 {
    if (match($0, /[a-z_][a-z_0-9]* *= *"[a-z0-9]+"$/)) {
        s = substr($0, RSTART); split(s, w, "\""); sub(/ *=.*/, "", s)
        if (w[2] in name) text[s] = w[2]
    }
    next
}
{
    # What is in quotes and is no name by itself goes first: it may have a ( in it.
    s = ""; rest = $0
    while (match(rest, /"([^"\\]|\\.)*"/)) {
        q = substr(rest, RSTART + 1, RLENGTH - 2)
        s = s substr(rest, 1, RSTART - 1) "\"" (q ~ /^[a-z0-9]+$/ ? q : "") "\""
        rest = substr(rest, RSTART + RLENGTH)
    }
    s = s rest
    sub(/#.*/, "", s)
    # the innermost call first, and then what is around it
    while (match(s, /[a-z_][a-z_0-9]*\([^()]*\)/)) {
        call = substr(s, RSTART, RLENGTH)
        s = substr(s, 1, RSTART - 1) "0" substr(s, RSTART + RLENGTH)
        f = call; sub(/\(.*/, "", f)
        sub(/^[^(]*\(/, "", call); sub(/\)$/, "", call)
        if (f in writes) continue
        k = split(call, arg, /, */)
        for (i = 1; i <= k; i++) {
            a = arg[i]
            if (a in text) a = "\"" text[a] "\""
            if (a !~ /^"[a-z0-9]+"$/) continue
            a = substr(a, 2, length(a) - 2)
            bad = a in name
            if (f == "begins") for (x in name) if (index(x, a) == 1) bad = 1
            if (bad) print FILENAME ":" FNR ": " f " gets the name " a
        }
    }
}
END { if (names != 54) print names + 0 " names in the table, and it has 54" }

# mapcheck.awk - for mapcheck.sh: reads what nm, as and objdump say, then the
# map, and prints what does not agree.  "what" says which file it reads.
function hex(s,   v, i) {
    v = 0
    s = tolower(s)
    for (i = 1; i <= length(s); i++)
        v = v * 16 + index("0123456789abcdef", substr(s, i, 1)) - 1
    return v
}
function wrong(s) { if (++nwrong <= 20) print s }
function base(path) { sub(/^.*\//, "", path); return path }
# from the N-th field on
function rest(s, n,   i) {
    for (i = 1; i < n; i++)
        sub(/^[^ ]* /, "", s)
    return s
}
FNR == 1 && what != "map" { heading = "" }

# ADDRESS SIZE T NAME: a function, unless as gives no size
what == "nm" {
    if (NF == 4 && $3 ~ /^[tT]$/) {
        size_of[$4] = hex($2)
        at[$4] = hex($1)
        nfunctions++
    } else if (NF == 3 && $2 ~ /^[tT]$/)
        at[$3] = hex($1)
    next
}
what == "locals" {
    if ($2 ~ /^[tT]$/) {
        local[$3] = hex($1)
        if ($3 ~ /^\.L.*_loop[0-9]+$/)
            loops[$3] = 1
    }
    next
}

# The .s: after which lines of the source jp10 wrote .text, after a text of
# its own.  (A .text that an asm block has is at a line of that block.)
what == "own" {
    if ($1 == ".loc")
        own_line = $2 SUBSEP $3
    else if ($0 == "\t.text")
        own_text[own_line] = 1
    next
}

# One line of an asm block without its comments, and with "" for a string or a
# character; but ".text" stays, without its quotes.  A comment or a string may
# go on in the next line: then the block counts as its first line (odd).
function plain(text,   out, c, i, n) {
    n = length(text)
    out = ""
    if (string || comment)
        odd = 1
    for (i = 1; i <= n; i++) {
        c = substr(text, i, 1)
        if (comment) {
            if (substr(text, i, 2) == "*/") {
                comment = 0
                i++
            }
        } else if (string) {
            if (c == "\\") {
                i++
                held = held "\\"
            } else if (c == "\"") {
                string = 0
                out = out (held == ".text" ? held : "\"\"")
            } else
                held = held c
        } else if (c == "\"") {
            string = 1
            held = ""
        } else if (substr(text, i, 2) == "/*") {
            comment = odd = 1
            i++
        } else if (c == "#")
            break
        else if (c == "'") {
            i += substr(text, i + 1, 1) == "\\" ? 2 : 1
            if (substr(text, i + 1, 1) == "'")
                i++
            out = out "\"\""
        } else
            out = out c
    }
    if (string)
        odd = 1
    return out
}

# What a line leaves: in another section (away), or in lines that as skips or
# repeats.
function follow(text,   n, i, k, arg, part, now) {
    n = split(text, part, ";")
    for (i = 1; i <= n; i++) {
        sub(/^[ \t]*([A-Za-z_.0-9]+:[ \t]*)*/, "", part[i])
        # (not with split: an array here, its elements set and then split's,
        # made mawk 1.3.4 crash)
        k = arg = part[i]
        sub(/[ \t,].*/, "", k)
        sub(/^[^ \t,]*[ \t,]*/, "", arg)
        sub(/[ \t,].*/, "", arg)
        if (k ~ /^\.(macro|rept|irp|irpc)$/) repeats++
        else if (k ~ /^\.(endm|endr)$/) repeats--
        else if (k ~ /^\.if/) skips++
        else if (k == ".endif") skips--
        else if (repeats > 0) continue
        else if (k == ".popsection") {
            away = kept_away[pushes]
            was_away = kept_was[pushes--]
        } else if (k ~ /^\.(section|pushsection|previous|text|subsection|data|bss)$/) {
            if (k == ".pushsection") {
                kept_away[++pushes] = away
                kept_was[pushes] = was_away
            }
            now = 1
            if (k == ".previous") now = was_away
            else if (k ~ /section$/ && k != ".subsection") now = arg != ".text"
            else if (k == ".text" || k == ".subsection") now = arg + 0 != 0
            was_away = away
            away = now
        }
    }
}
function is_open() { return away || skips > 0 || repeats > 0 || comment }

# The source, "FILE<tab>LINE<tab>TEXT": and in an asm block where a directive
# changes the section, or what as reads, every line is the first of it; so is
# all from one that leaves something open to the end of the one that closes it.
what == "source" {
    split($0, part, "\t")
    n = part[1]
    line = part[2]
    text = $0
    sub(/^[^\t]*\t[^\t]*\t/, "", text)
    source[n, line] = text
    if (text ~ /^[ \t]*function[ \t]/) {
        away = pushes = skips = repeats = comment = string = 0
        # before the first one is the data; the program is file 1
        was_away = n == 1 && !nstarts++
    }
    if (in_asm) {
        in_block[n, line] = 1
        if (text ~ /^[ \t]*}[ \t]*(#.*)?$/) {
            if (odd || was_open)
                for (k = asm_from; k < line; k++)
                    first_of[n, k] = was_open ? open_from : asm_from
            if (is_open() && !was_open)
                open_from = asm_from
            in_asm = 0
        } else {
            text = plain(text)
            if (text ~ /(^|[ \t;:])\.(section|pushsection|popsection|previous|text|subsection|data|bss|macro|rept|irp|if|else|endif)([ \t;]|$)/)
                odd = 1
            follow(text)
        }
    } else if (text ~ /^[ \t]*asm[ \t].*{[ \t]*(#.*)?$/) {
        in_asm = 1
        odd = 0
        asm_from = line + 1
        was_open = is_open()
    } else {
        if (is_open()) {
            first_of[n, line] = open_from
            if (text ~ /^[ \t]*loop([ \t]|$)/)
                loops_between++
        }
        if ((n, line) in own_text && skips <= 0 && repeats <= 0 && !comment) {
            away = 0
            was_away = 1
        }
    }
    next
}

# "PATH:" and then rows "NAME LINE 0xADDRESS ..."; the last ends its part (-)
what == "lines" {
    if (match($0, /[ \t]([0-9]+|-)[ \t]+0x[0-9a-f]+/)) {
        split(substr($0, RSTART, RLENGTH), part)
        if (nrows == 0 || row_line[nrows] == "-")
            part_from[++nparts] = nrows + 1
        nrows++
        row_at[nrows] = hex(substr(part[2], 3))
        row_line[nrows] = part[1]
        row_file[nrows] = heading
    } else if ($0 ~ /:(\[\+\+\])?$/) {
        heading = $0
        sub(/^CU: /, "", heading)
        sub(/:(\[\+\+\])?$/, "", heading)
        heading = base(heading)
    }
    next
}

function is_data(n, line) {
    return in_block[n, line] && source[n, line] ~ /(^|[ \t;:])\.(byte|[248]byte|short|h?word|value|int|long|quad|octa|float|single|double|ascii|asciz|string|zero|skip|space|(p2|b)?align)[ \t]/
}

# ---- the map
# The parts of the lines by address: one of another section may be first.
FNR == 1 {
    for (i = 1; i <= nparts; i++) {
        part_to[i] = i < nparts ? part_from[i + 1] - 1 : nrows
        for (k = i; k > 1 && row_at[part_from[order[k - 1]]] > row_at[part_from[i]]; k--)
            order[k] = order[k - 1]
        order[k] = i
    }
    k = 0
    for (i = 1; i <= nparts; i++)
        for (r = part_from[order[i]]; r <= part_to[order[i]]; r++) {
            new_at[++k] = row_at[r]
            new_line[k] = row_line[r]
            new_file[k] = row_file[r]
        }
    for (r = 1; r <= nrows; r++) {
        row_at[r] = new_at[r]
        row_line[r] = new_line[r]
        row_file[r] = new_file[r]
    }
    r = 0
}
FNR == 1 { if ($0 != "jplmap 1") wrong("the first line is " $0); next }
FNR == 2 { if ($0 != "id " id || length(id) != 40) wrong($0 ", and readelf says " id); next }
FNR == 3 { if ($0 != "build " build) wrong($0 ", and it is " build); next }
ended { wrong("after the end: " $0) }
$1 == "end" { ended = 1; if ($2 != FNR - 4) wrong($0 ", after " FNR - 4 " entries"); next }
{
    rank = index("file func loop line", $1)
    if (rank < last_rank)
        wrong("out of order: " $0)
    if (rank != last_rank)
        last_from = 0
    last_rank = rank
}
$1 == "file" {
    if ($2 != ++nfiles || length($4) != 16)
        wrong("a file: " $0)
    file_name[nfiles] = base(rest($0, 5))
    gsub(/\\\\/, "\\", file_name[nfiles])     # written twice in the map
    next
}
{
    from = hex($2)
    to = hex($3)
    if ($2 !~ /^[1-9a-f][0-9a-f]*$/ || $3 !~ /^[1-9a-f][0-9a-f]*$/ || from >= to)
        wrong("not a range: " $0)
    if (from < last_from)
        wrong("not in order: " $0)
    last_from = from
}
$1 == "func" {
    name = rest($0, 7)
    if (from < func_to[nfuncs])
        wrong("on the address of another: " $0)
    func_from[++nfuncs] = from
    func_to[nfuncs] = to
    func_file[nfuncs] = $4
    if (name == "jp10.check_fail") {
        checks = 1
        start_symbol = uses_c ? "main" : "start"
        if ($4 $5 $6 != "000" || from - at[start_symbol] != local[".Ljp10_check_fail"] - local[start_symbol])
            wrong("the routine of --check: " $0)
        next
    }
    symbol = name == "start" && uses_c ? "main" : name
    if (!(symbol in size_of) || at[symbol] != from || size_of[symbol] != to - from)
        wrong("nm has another range: " $0)
    sub(/^.*\./, "", name)
    if (source[$4, $5] !~ ("^[ \t]*function[ \t]+" name "[ \t]*{") || source[$4, $6] !~ /}/)
        wrong("not its lines in the source: " $0)
    next
}
$1 == "loop" {
    label = $7
    symbol = label
    sub(/_loop[0-9]+$/, "", symbol)
    where = at[symbol] - local[symbol]
    if (!((".L" label) in loops) || local[".L" label] + where != from || local[".L" label "_end"] + where != to)
        wrong("as has another range: " $0)
    delete loops[".L" label]
    text = source[$4, $5]
    sub(/#.*/, "", text)
    if (text !~ /(^|[ \t])loop([ \t]|$)/ || source[$4, $6] !~ /}/)
        wrong("not its lines in the source: " $0)
    own = ""
    if (match(text, /(^|[ \t])loop[ \t]+[a-z_A-Z0-9]+/)) {
        own = substr(text, RSTART, RLENGTH)
        sub(/^.*[ \t]/, "", own)
    }
    if (own != rest($0 " ", 8) && own " " != rest($0 " ", 8))
        wrong("its own name is " own ": " $0)
    # a loop is in one function, and one inside another comes after it
    while (nopen > 0 && open_to[nopen] <= from)
        nopen--
    if (nopen > 0 && to > open_to[nopen])
        wrong("half in another loop: " $0)
    open_to[++nopen] = to
    next
}
$1 == "line" {
    if (cur == 0) {
        cur = 1
        reached = func_from[1]
    }
    # each function's lines go from its start to its end
    while (reached == func_to[cur] && cur < nfuncs) {
        cur++
        reached = func_from[cur]
        if (func_file[cur] == 0)
            reached = func_to[cur]
    }
    if (from != reached || to > func_to[cur] || $4 != func_file[cur])
        wrong("the lines of a function do not follow each other: " $0)
    reached = to
    # what .debug_line has from here to there
    while (r < nrows && row_at[r + 1] <= from)
        r++
    for (k = r; k <= nrows && (k == r || row_at[k] < to); k++) {
        if (k > r && row_at[k] == row_at[k + 1])
            continue            # the last at an address counts
        got = row_line[k]
        # (what --check does when a test fails stands after the function, so
        # there a line between two blocks has an entry of its own)
        if (($4, got) in first_of && (got != $5 || in_block[$4, got]))
            got = first_of[$4, got]
        # as gives data in an asm block no row where it begins: it is under the
        # one before, which may be of another function, or there is none.  Data
        # may have its row where it ends.
        if (k == r && is_data($4, $5) && (k == 0 || row_at[k] < from || is_data($4, got)))
            continue
        if (k == 0 || got != $5 || row_file[k] != file_name[$4])
            wrong("objdump has line " row_line[k] " of " row_file[k] ": " $0)
    }
    nlines++
    next
}
{ wrong("an entry of another kind: " $0) }

END {
    if (!ended)
        wrong("it has no end")
    if (nfuncs == 0 || nlines == 0 || nrows == 0)
        wrong("it has " nfuncs + 0 " functions and " nlines + 0 " lines, and objdump " nrows + 0)
    if (reached != func_to[nfuncs] && !(checks && cur >= nfuncs - 1 && reached == func_to[nfuncs - 1]))
        wrong("the lines end before the last function")
    if (checks != (".Ljp10_check_fail" in local) || (checks && build !~ /check/))
        wrong("the routine of --check is there: " checks + 0)
    if (!uses_c && nfuncs - checks != nfunctions)
        wrong(nfuncs - checks " functions, and nm has " nfunctions)
    for (label in loops)
        if (local[label] != local[label "_end"] && ++left_out > loops_between)
            wrong("a loop that is not in it: " label)
    if (left_out + 0 != loops_between + 0)
        wrong(left_out + 0 " loops are not in it, and " loops_between + 0 " are between two asm blocks")
}

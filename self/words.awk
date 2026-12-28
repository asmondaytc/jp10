# self/words.awk - what self/words.sh writes, from the output of jp10 instructions.
#
#   awk -v part=PART -f self/words.awk WORDS
#
# PART is lua (all of words.lua), or what stands between the marks of a document:
# instructions and jumps (the cheat sheet), table and kept (the reference).
# A kind of line that is not known, and fields after the last one known, are passed over.
# A value that is not known stops it: the format's number would have gone up.

function die(s) { if (!dead) print "self/words.awk: " s > "/dev/stderr"; dead = 1; exit 2 }
function code(s) { return "`" s "`" }
function quoted(s) { gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s); return "\"" s "\"" }
function add(kind, w) { list[kind, ++count[kind]] = w }

# WORDS of a kind, each written by code() or quoted(), with GAP between.
function words(kind, lua, gap,    k, s) {
    for (k = 1; k <= count[kind]; k++) s = s (k > 1 ? gap : "") (lua ? quoted(list[kind, k]) : code(list[kind, k]))
    return s
}

# The one for f32 that does the same as the f64 one NAME, or "".
function single(name,    other, text) {
    if (name !~ /sd$/) return ""
    other = name; sub(/sd$/, "ss", other)
    text = does[name]; gsub(/f64/, "f32", text)
    return other in does && does[other] == text ? other : ""
}

# Which jumps may follow NAME, for a signed value or for the others.
function after(name, groups,    n, k, g, s) {
    if (flags[name] == "keep") return "flags unchanged"
    if (flags[name] == "lose") return "flags destroyed"
    if (groups == "none") return "none"
    n = split(groups, g, ",")
    for (k = 1; k <= n; k++) {
        if (g[k] in group) s = s (k > 1 ? ", " : "") group[g[k]]
        else if (g[k] in tests) s = s (k > 1 ? " " : "") code(g[k])
        else die(name ": no jumps are known as " g[k])
    }
    return s
}

BEGIN {
    FS = "\t"
    # The groups of jumps, in the order of the legend.
    norder = split("E S U O P", order, " ")
    group["E"] = "equal"; group["S"] = "signed"; group["U"] = "unsigned"
    group["O"] = "overflow"; group["P"] = "not a number"
    # How the kinds stand together in the cheat sheet, a line for each number.
    split("one 1 move 2 arith 2 compare 3 shift 4 multiply 5 fit 5 address 5 divide 5 decimal 6 convert 7", f, " ")
    for (k = 1; k in f; k += 2) family[f[k]] = f[k + 1]
    # What a value may be.
    split("keep lose set", f, " "); for (k in f) isflag[f[k]] = 1
    split("any signed unsigned", f, " "); for (k in f) issign[f[k]] = 1
}

NR == 1 {
    if ($1 != "jp10-instructions") die("this is not the output of jp10 instructions")
    if ($2 != "1") die("format " $2 " of jp10 instructions is not known, only 1")
    next
}
$1 == "instruction" {
    if (NF < 13) die($2 ": " NF " fields, and not 13")
    if (!($3 in family)) die($2 ": the kind " $3 " is not known")
    if (!($10 in isflag)) die($2 ": the flags " $10 " are not known")
    if (!($6 in issign)) die($2 ": the sign " $6 " is not known")
    if ($4 != 1 && $4 != 2) die($2 ": " $4 " operands")
    kind[$2] = $3; operands[$2] = $4; sign[$2] = $6; flags[$2] = $10
    if_signed[$2] = $11; if_not[$2] = $12; does[$2] = $13
    add("instruction", $2); add("about", $2); about[$2] = $13
    next
}
$1 == "jump" {
    if (NF < 7) die($2 ": " NF " fields, and not 7")
    if (!($6 in group)) die($2 ": the group " $6 " is not known")
    other[$2] = $4; same[$2] = $5; ingroup[$2] = $6; tests[$2] = $7
    add("jump", $2); add("about", $2); about[$2] = $7
    next
}
$1 == "instead" { add("instead", $2); add("about", $2); about[$2] = "write " $3; next }
$1 == "foreign" || $1 == "keyword" || $1 == "statement" || $1 == "type" || $1 == "register" { add($1, $2) }

END {
    if (dead) exit 2
    n = split("instruction jump instead foreign keyword statement type register", f, " ")
    for (k = 1; k <= n; k++) if (!count[f[k]]) die("there is no line of the kind " f[k])
    if (part == "lua") lua()
    else if (part == "instructions") names()
    else if (part == "jumps") jumps()
    else if (part == "table") table()
    else if (part == "kept") kept()
    else die("there is no part " part)
    if (dead) exit 2
}

function lua(    k, w) {
    print "-- Written by sh self/words.sh, from jp10 instructions.  Do not edit."
    print "return {"
    print "  format = 1,"
    # _ is no word to colour; those of instead are, as src/parse.c has them.
    for (k = 1; k <= count["keyword"]; k++) if (list["keyword", k] != "_") add("colour", list["keyword", k])
    for (k = 1; k <= count["instead"]; k++) add("colour", list["instead", k])
    print "  keywords = { " words("colour", 1, ", ") " },"
    print "  statements = { " words("statement", 1, ", ") " },"
    print "  instructions = { " words("instruction", 1, ", ") " },"
    print "  jumps = { " words("jump", 1, ", ") " },"
    print "  types = { " words("type", 1, ", ") " },"
    print "  registers = { " words("register", 1, ", ") " },"
    print "  about = {"
    for (k = 1; k <= count["about"]; k++) {
        w = list["about", k]
        print "    [" quoted(w) "] = " quoted(about[w]) ","
    }
    print "  },"
    print "}"
}

# The names, a line for each family.
function names(    k, w, line, last, s) {
    for (k = 1; k <= count["instruction"]; k++) {
        w = list["instruction", k]
        if (w in done) continue
        s = code(w)
        if (single(w) != "") { s = s " " code(single(w)); done[single(w)] = 1 }
        if (sign[w] != "any") s = s " (" sign[w] ")"
        if (family[kind[w]] != last) { if (line != "") print "- " line; line = s }
        else line = line " " s
        last = family[kind[w]]
    }
    print "- " line
}

# The jumps of a compare: the equal ones, which are the same for both, and each signed
# one with its fellow.  A second name (jz) is left to the text below.
function jumps(    k, w, text) {
    print "| After `cmp a, b` | Signed | Unsigned, pointers |"
    print "| --- | --- | --- |"
    for (k = 1; k <= count["jump"]; k++) {
        w = list["jump", k]
        if (same[w] != w) continue
        text = tests[w]; sub(/, signed$/, "", text)
        if (ingroup[w] == "E") print "| " text " | " code(w) " | " code(w) " |"
        if (ingroup[w] == "S") {
            if (!(other[w] in tests)) die(w ": there is no jump " other[w])
            print "| " text " | " code(w) " | " code(other[w]) " |"
        }
    }
}

function written(w) {
    if (operands[w] == 1) return code(w " b")
    return code(w " a, b" (kind[w] == "divide" ? " -> q, r" : ""))
}

function table(    k, j, w, s, text, a, b) {
    print "| Instruction | Does | Jumps after it: signed `b` | Any other `b` |"
    print "| --- | --- | --- | --- |"
    for (k = 1; k <= count["instruction"]; k++) {
        w = list["instruction", k]
        if (w in done) continue
        s = written(w); text = does[w]
        if (single(w) != "") {
            s = s ", " written(single(w)); done[single(w)] = 1
            gsub(/f64/, "f64 or f32", text)
        }
        a = sign[w] == "unsigned" ? "refused" : after(w, if_signed[w])
        b = sign[w] == "signed" ? "refused" : after(w, if_not[w])
        print "| " s " | " text " | " a " | " b " |"
    }
    print ""
    s = ""
    for (j = 1; j <= norder; j++) {
        text = ""
        for (k = 1; k <= count["jump"]; k++) if (ingroup[list["jump", k]] == order[j]) text = text " " code(list["jump", k])
        if (text == "") die("no jump is in the group " order[j])
        s = s (j > 1 ? "; " : "") group[order[j]] ":" text
    }
    print "The jumps that may follow, by group: " s "."
}

function kept(    k) {
    for (k = 1; k <= count["instead"]; k++) add("keyword", list["instead", k])
    print "No name may be one of these words:"
    print ""
    print "- Keywords: " words("keyword", 0, " ")
    print "- Instructions: " words("instruction", 0, " ")
    print "- Jumps: " words("jump", 0, " ")
    print "- Jumps of the processor that JP10 has not: " words("foreign", 0, " ")
    print "- Registers: " words("register", 0, " ")
}

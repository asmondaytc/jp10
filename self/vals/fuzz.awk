# fuzz.awk - random structs with starting values, right and wrong, for self/fuzz.sh.
#   awk -v count=N -v seed=N -v top=FOLDER -f self/vals/fuzz.awk
# It writes top/0/fuzz.j10 and on.  Half the programs have no mistake put in, and
# the others one or more.  Braces are up to five deep.

# 0 to n - 1.  Not rand(), which differs from one awk to another.
function r(n) { state = (state * 16807) % 2147483647; return int(state / 7) % n }
function pick(s,    a, n) { n = split(s, a, "|"); return a[1 + r(n)] }
function slip() { return wrong && r(wrong) == 0 }

function number(t) {
    if (slip()) return pick("-129|256|65536|-32769|4294967296|-1|-2147483649|0.5|HALF|room|count|nope|\"s\"|word|1 as u8|count[1]|-word|word.len|room.len|nope.len|room.len|{ 1 }|{ }|{ x = 1 }|")
    if (t == "f32" || t == "f64") return pick("0.0|-1.5|0.1|HALF|-HALF|16777217.0|1.0e-45|-0.0")
    return pick("0|1|ONE|" (t ~ /^i/ ? "-1|-ONE|-128|127" : "255|'a'|'\\n'") "|2 + 3 * ONE|sizeof(S1)|offsetof(S1, f1)|word.len + 0|(1 + 3) * 2")
}
function text(item) {
    if (slip()) return pick("1|ONE|NIL|room|nope|-word|word as u64|word.len|word[0]|{ \"a\" }|0.5|'a'|0 + 0" (item ? "|0" : "|0 as u64"))
    k_ = r(item ? 3 : 4)
    if (k_ == 0) return "word"
    if (k_ == 1) return "other"
    if (k_ == 2) return "\"text " r(9) "\""
    return "0"
}
function comma() {
    if (slip()) return pick(" |,,|, ,|\n        ,|;|: ")
    return r(5) ? ", " : ",\n        "
}
function open() { return r(8) ? "{ " : "{\n        " }
function close_() { return slip() ? pick(", }|\n    }|]|) }|} }|") : " }" }

# n is the count of an array, or 0
function value(t, n, item,    i, k, m, out, name, order, nf, j, tmp, was) {
    if (n > 0) {
        if (slip()) return pick("0|\"a\"|{ }|word|{ f1 = 1 }")
        m = n
        if (slip()) m += pick("1|-1|2")
        out = open()
        for (i = 0; i < m; i++) {
            if (i) out = out comma()
            if (slip()) out = out pick("f1 = |x = |f1: ")
            out = out value(t, 0, 1)
        }
        return out close_()
    }
    if (t ~ /^S/) {
        if (slip()) return pick("0|\"a\"|{ 1 }|{ 1, 2 }|{ { } }|{ f1 = 0, 1 }|{ 1, f1 = 0 }|room")
        nf = nfields[t]
        for (i = 1; i <= nf; i++) order[i] = i
        for (i = nf; i > 1; i--) { j = 1 + r(i); tmp = order[i]; order[i] = order[j]; order[j] = tmp }
        out = open()
        k = 0
        for (i = 1; i <= nf; i++) {
            if (r(4) == 0) continue
            if (k++) out = out comma()
            name = "f" order[i]
            if (slip()) name = pick("f1|f2|nope|ONE|S1|word")
            if (!slip()) out = out name (slip() ? pick(": |== | ") : pick(" = |=| =    "))
            out = out value(ftype[t, order[i]], fcount[t, order[i]], 0)
        }
        return k ? out close_() : "{ }"
    }
    if (t == "reads *u8") return text(item)
    if (t ~ /^\*/) return slip() ? pick("1|NIL|word|\"a\"|room|{ 0 }|0 + 0|nope") : "0"
    return number(t)
}

function program(at,    i, k, n, t, s, out, nt, types, deep, d, m, v, u) {
    file = top "/" at "/fuzz.j10"
    wrong = r(2) ? 0 : 12 + r(60)
    nt = split("i8|u8|i16|u16|i32|u32|i64|u64|f32|f64|reads *u8|reads *u8|*u8|*S1|*reads *u8", types, "|")
    out = "program fuzz\n\nconst   ONE   = 1\n        NIL   = 0\n        HALF  = 0.5\n        f1    = 3\n\nstruct"
    n = 1 + r(5)
    for (s = 1; s <= n; s++) {
        t = "S" s
        nfields[t] = 1 + r(5)
        out = out (s > 1 ? "       " : "") "  " t " { "
        for (k = 1; k <= nfields[t]; k++) {
            u = s > 1 && r(2) ? "S" (s - 1) : types[1 + r(nt)]
            m = r(4) ? 0 : 1 + r(3)
            if (u ~ /^\*/ && r(6)) m = 0
            ftype[t, k] = u; fcount[t, k] = m
            out = out (k > 1 ? ", " : "") "f" k ": " u (m ? "[" m "]" : "")
        }
        out = out " }\n"
    }
    out = out "\ndata    count : i64 = 5\n"
    v = 1 + r(5)
    for (i = 1; i <= v; i++) {
        u = r(5) ? "S" (1 + r(n)) : types[1 + r(nt)]
        m = r(3) ? 0 : 1 + r(3)
        if (u ~ /^\*/) m = 0
        out = out "        " (i == 1 && r(9) == 0 ? "f2" : "v" i) " : " u (m ? "[" m "]" : "") " = " value(u, m, 0) "\n"
    }
    out = out "\nbuffers room : u8[8]\n\ntext    word  = \"a word\"\n        other = \"another\"\n        lost  = \"no one's\"\n"
    out = out "\nfunctions\n    start()\n\ncode\nfunction start {\n    call exit(0)\n}\n"
    printf "%s", out > file
    close(file)
}

BEGIN {
    state = (seed * 7919 + 1) % 2147483647
    for (i = 0; i < 20; i++) r(2)
    for (at = 0; at < count; at++) program(at)
}

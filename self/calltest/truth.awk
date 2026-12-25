# truth.awk - a random program that says which branches it takes and which calls it
# makes, and what it has to say.
#   awk -v seed=N -v by=OUT -f truth.awk
# Each function answers from a table, writes its number down, and destroys what it may.
# awk works out each test as it writes it, for three values of n, with && and ||
# stopping as they should.  The answer goes to stdout.
function r(n) { state = (state * 16807) % 2147483647; return int(state / 7) % n }
function pick(s,   a, n) { n = split(s, a, "|"); return a[1 + r(n)] }
function put(s) { print s > by }
function holds(a, rel, b) {
    if (rel == "=") return a == b
    if (rel == "!=") return a != b
    if (rel == "<") return a < b
    if (rel == "<=") return a <= b
    if (rel == ">") return a > b
    return a >= b
}
# The nodes of a test: kind[i] is and, or, call or plain.
function leaf(   i, f, rel, c, var, left) {
    i = ++nodes
    rel = pick("=|!=|<|<=|>|>=")
    REL[i] = rel
    if (r(4) == 0) {
        kind[i] = "plain"; C[i] = r(3)
        return i SUBSEP "n " rel " " C[i]
    }
    kind[i] = "call"; calls++
    f = pick("ti|tw|tu|td|ts"); K[i] = 1 + r(8); F[i] = f
    c = r(5); C[i] = f == "td" || f == "ts" ? c + 0.5 : (f == "tu" ? c + 200 : (f == "tw" ? -c : c))
    if (r(4) == 0) { C[i] = "seen"; c = "seen"; F[i] = f = "ti" }   # the other side is what the call left there
    else c = C[i]
    left = r(3)
    SWAP[i] = !left
    return i SUBSEP (left ? f "(" K[i] ", n) " rel " " c : c " " rel " " f "(" K[i] ", n)")
}
function tree(deep, inside,   i, m, j, k, s, p) {
    if (deep == 0 || r(3) == 0) return leaf()
    i = ++nodes; kind[i] = inside == "and" ? "or" : (inside == "or" ? "and" : pick("and|or"))
    m = 2 + r(2); KIDS[i] = m; s = ""
    for (j = 1; j <= m; j++) {
        split(tree(deep - 1, kind[i]), p, SUBSEP)
        KID[i, j] = p[1]
        k = p[2]
        if (kind[p[1]] == "and" || kind[p[1]] == "or") k = "(" k ")"
        s = s (j > 1 ? (kind[i] == "and" ? " && " : " || ") : "") k
    }
    return i SUBSEP s
}
function value(i, n,   j, a, b, c) {
    if (kind[i] == "plain") return holds(n, REL[i], C[i])
    if (kind[i] == "call") {
        a = (K[i] * 3 + n) % 5
        if (F[i] == "tu") a += 200
        if (F[i] == "tw") a = -a
        if (F[i] == "td" || F[i] == "ts") a += 0.5
        seen = K[i] % 4; trace = trace K[i]
        b = C[i] == "seen" ? seen : C[i]
        return SWAP[i] ? holds(b, REL[i], a) : holds(a, REL[i], b)
    }
    for (j = 1; j <= KIDS[i]; j++) {
        c = value(KID[i, j], n)
        if (kind[i] == "and" && !c) return 0
        if (kind[i] == "or" && c) return 1
    }
    return kind[i] == "and"
}
BEGIN {
    state = seed * 7919 + 1; for (i = 0; i < 9; i++) r(2)
    put("program p\nuse print\ndata seen : i64 = 0\n     trace : i64 = 0\n     half : f64 = 0.5\n     small : f32 = 0.5\nfunctions")
    split("ti rax i64|tw rax i32|tu rcx u8|td xmm0 f64|ts xmm1 f32", fs, "|")
    put("    note(rdi k: i64, rsi n: i64)\n        returns rax a: i64\n        changes rcx, rdx, seen, trace")
    for (i = 1; i <= 5; i++) {
        split(fs[i], p, " ")
        ch = "rax, rcx, rdx, r8, r9, r10, r11, xmm0, xmm1"; gsub(p[2] ", ", "", ch); if (p[2] == "xmm1") sub(/, xmm1/, "", ch)
        put("    " p[1] "(rdi k: i64, rsi n: i64)\n        returns " p[2] " " p[3] "\n        changes " ch ", rdi, rsi, seen, trace" (p[1] == "td" ? "\n        uses half" : p[1] == "ts" ? "\n        uses small" : ""))
    }
    put("    say(rdi g: i64, rsi b: i64)\n        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0\n        uses trace\n    start()\ncode")
    put("function note {\n    regs rdx x : i64\n         rcx q : i64\n    mov k, x\n    and 3, x\n    mov x, seen\n    mov trace, x\n    imul 10, x\n    add k, x\n    mov x, trace\n    mov k, a\n    imul 3, a\n    add n, a\n    loop {\n        cmp 5, a\n        jl break\n        sub 5, a\n    }\n    mov 0, q\n}")
    for (i = 1; i <= 5; i++) {
        split(fs[i], p, " ")
        put("function " p[1] " {\n    regs rax v : i64\n         r8 a8 : i64\n         r9 a9 : i64\n         r10 a10 : i64\n         rdi aa : i64\n         rsi bb : i64")
        if (p[1] == "tw") put("         rax w : i32")
        if (p[1] == "tu") put("         rcx c : u8")
        put("         xmm0 x : f64\n         xmm1 y : f32")
        put("    mov note(k, n), v\n    mov 81, a8\n    mov 82, a9\n    mov 83, a10\n    mov 84, aa\n    mov 85, bb")
        if (p[1] != "td") put("    mov 7.5, x")
        if (p[1] != "ts") put("    mov 8.5, y")
        if (p[1] == "ti") put("    return v")
        if (p[1] == "tw") put("    neg v\n    fit v, w\n    je { call exit(9) }\n    return w")
        if (p[1] == "tu") put("    add 200, v\n    fit v, c\n    je { call exit(9) }\n    return c")
        if (p[1] == "td") put("    cvtsi2sd v, x\n    addsd half, x\n    return x")
        if (p[1] == "ts") put("    cvtsi2ss v, y\n    addss small, y\n    return y")
        put("}")
    }
    put("function start {\n    regs rbx n : i64\n    mov 0, n\n    loop {")
    for (g = 1; g <= 14; g++) {
        # So many branches, and an else or not.  17 calls at most, for the trace.
        many[g] = 1 + r(2); last[g] = r(2)
        put("        mov 0, trace")
        for (b = 1; b <= many[g]; b++) {
            split(tree(2, ""), p, SUBSEP); ROOT[g, b] = p[1]
            put("        " (b > 1 ? "} else if " : "if ") p[2] " {\n            call say(" g ", " b ")")
        }
        if (last[g]) put("        } else {\n            call say(" g ", 0)")
        put("        }")
    }
    put("        inc n\n        cmp 3, n\n    } jl\n    call exit(0)\n}")
    put("function say {\n    call print(g, \" \", b, \" \", trace, \"\\n\")\n}")
    for (n = 0; n < 3; n++) for (g = 1; g <= 14; g++) {
        trace = ""; taken = 0
        for (b = 1; b <= many[g] && !taken; b++) if (value(ROOT[g, b], n)) taken = b
        if (taken || last[g]) print g, taken, trace == "" ? 0 : trace
    }
}

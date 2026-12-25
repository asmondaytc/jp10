# chains.awk - a random program of chains, written twice on the same lines.
#   awk -v seed=N -v by=OUT1 -v hand=OUT2 -f chains.awk
# OUT1 has else if, and OUT2 else { if } with a } more at the end for each.  It
# also says on stdout, a line each, which chains should have the warning.
function r(n) { state = (state * 16807) % 2147483647; return int(state / 7) % n }
function pick(s,   a, n) { n = split(s, a, " "); return a[1 + r(n)] }
function pad(d,   s) { s = ""; while (d-- > 0) s = s "    "; return s }
function put(d, s) { line++; print pad(d) s > by; print pad(d) s > hand }
# A } and what follows it: a with else if, b by hand
function both(d, a, b) { line++; print pad(d) a > by; print pad(d) b > hand }
function test(   k) {
    k = r(9)
    if (k < 3) return pick("a b n") " " pick("= != < > <= >=") " " r(20)
    if (k == 3) return "a = " r(9) " || (b > " r(9) " && n != " r(9) ")"
    if (k == 4) return "cells[n] " pick("= > <") " " r(9)
    if (k == 5) return "p.y = " r(9) " && a < b"
    if (k == 6) return "x " pick("< > =") " " r(9) ".5"
    if (k == 7) return "w = 5000000000"
    return pick("a b") " " pick("< =") " cells[" r(4) "]"
}
function simple(d,   k) {
    k = r(9)
    if (k < 3) put(d, "mov " r(100) ", " pick("a b total w"))
    else if (k == 3) put(d, "add " r(9) ", a")
    else if (k == 4) put(d, "inc total")
    else if (k == 5) put(d, "mov cells[n], a")
    else if (k == 6) put(d, "addsd half, x")
    else if (k == 7) { put(d, "preserve rcx {"); put(d + 1, "mov " r(9) ", b"); put(d, "}") }
    else { put(d, "add a, p.y") }
}
function block(d, deep,   k, i) {
    k = r(10)
    if (k == 0) return
    if (deep < 3 && k < 4) chain(d, deep + 1)
    if (k > 6) simple(d)
    if (deep > 0 && k == 5 && r(2)) { put(d, pick("return") ); return }
    if (loops && k == 6) { put(d, pick("break continue")); return }
    simple(d)
}
function chain(d, deep,   n, i, jumps) {
    n = 1 + r(r(3) ? 4 : 12)
    jumps = r(5) == 0
    if (jumps) { put(d, "cmp " r(9) ", a"); put(d, pick("je jne jl jge") " {") }
    else put(d, "if " test() " {")
    block(d + 1, deep)
    for (i = 2; i <= n; i++) {
        T = test()
        both(d, "} else if " T " {", "} else { if " T " {")
        block(d + 1, deep)
    }
    if (r(2)) { put(d, "} else {"); block(d + 1, deep) }
    ends = "}"
    for (i = 2; i <= n; i++) ends = ends " }"
    both(d, "}", ends)
}
# A chain that could be a table, or just not.
function table(d,   n, i, spoil, at, reg, place, t, first, v, how) {
    n = 3 + r(5)
    how = r(14)                        # 1 to 8 spoil it
    at = 1 + r(n)
    reg = pick("a b n"); place = pick("a b total w p.y cells[1]")
    if (place == reg) place = "total"
    first = line + 1
    for (i = 1; i <= n; i++) {
        t = r(4) ? reg " = " r(99) : (r(2) ? reg " = 'k' || " reg " = " r(9) : r(9) " = " reg)
        v = pick("1 2 BIG 'c' help.len 1+2")
        if (v == "1+2") v = "1 + 2"
        body = "mov " v ", " place
        if (i == at) {
            if (how == 1) t = reg " < 5"
            if (how == 2) t = reg " = 5 && w = 1"
            if (how == 3) t = "cells[2] = 5"
            if (how == 4) body = "inc total"
            if (how == 5) body = "mov 1, cells[2]"
            if (how == 6) body = "mov n, " (place == "n" ? "w" : place)
            if (how == 7) t = (reg == "w" ? "a" : "w") " = 3"
            if (how == 8) body = ""
        }
        if (i == 1) put(d, "if " t " {"); else both(d, "} else if " t " {", "} else { if " t " {")
        if (body != "") put(d + 1, body)
    }
    if (r(2)) { put(d, "} else {"); put(d + 1, "add 1, total") }
    ends = "}"
    for (i = 2; i <= n; i++) ends = ends " }"
    both(d, "}", ends)
    if ((how == 0 || how > 8) && n >= 5) print first ": warning: " n " branches here compare " reg " with a constant, only to set " place
}
BEGIN {
    state = seed * 7919 + 1; for (i = 0; i < 9; i++) r(2)
    put(0, "program chains"); put(0, "const   BIG = 70")
    put(0, "struct  P { x: i64, y: i64 }")
    put(0, "data    cells : i64[4] = { 3, 1, 4, 1 }")
    put(0, "        total : i64 = 0"); put(0, "        half : f64 = 0.5"); put(0, "        w : i64 = 0")
    put(0, "buffers p : P"); put(0, "text    help = \"help\"")
    put(0, "functions")
    put(1, "f(rdi n: i64)"); put(2, "changes rax, rcx, r11, xmm0, xmm15, total, w, cells, p"); put(2, "uses half")
    put(1, "start()"); put(0, "code"); put(0, "function f {")
    put(1, "regs  rax a : i64"); put(1, "      rcx b : i64"); put(1, "      xmm0 x : f64"); put(1, "stack turns : i64"); put(0, "")
    put(1, "mov n, a"); put(1, "mov 5, b"); put(1, "mov half, x"); put(1, "mov n, cells[0]"); put(1, "mov n, p.y"); put(1, "mov n, w");
    for (c = 0; c < 6; c++) {
        if (r(3) == 0) {
            loops = 1; put(1, "mov 3, turns"); put(1, "loop {"); put(2, "dec turns"); put(2, "jl break"); chain(2, 1); put(1, "}"); loops = 0
        } else if (r(2)) table(1)
        else chain(1, 0)
    }
    put(1, "add a, total"); put(1, "add b, total"); put(0, "}")
    put(0, "function start {"); put(1, "regs  rbx i : i64"); put(1, "      rcx e : i32"); put(0, "")
    put(1, "mov 0, i"); put(1, "loop {"); put(2, "call f(i)"); put(2, "mov total, i")
    put(2, "and 3, i"); put(2, "inc w"); put(2, "inc p.x"); put(2, "cmp 40, p.x"); put(1, "} jl")
    put(1, "mov total, i"); put(1, "and 127, i"); put(1, "fit i, e"); put(1, "je { call exit(1) }"); put(1, "call exit(e)"); put(0, "}")
}

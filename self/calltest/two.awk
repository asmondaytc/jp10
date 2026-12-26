# two.awk - a random program of calls in tests, written twice.
#   awk -v seed=N -v by=OUT1 -v hand=OUT2 -f two.awk
# OUT1 has the calls in the tests, as in
#     if n > 2 && f(n) = 1 { ... }
# and OUT2 keeps each result with mov, in the function's own register:
#     if n > 2 {
#         mov f(n), r
#         if r = 1 { ... } }
# Each if has ten lines of its own in both, so line N of one is line N of the other
# but for the last digit.  With -v loose=1 some values are in registers the calls
# destroy, so that a third of the programs or so are refused.
function r(n) { state = (state * 16807) % 2147483647; return int(state / 7) % n }
function pick(s,   a, n) { n = split(s, a, "|"); return a[1 + r(n)] }
function put(s) { line++; print s > by; print s > hand }
function rel() { return pick("=|!=|<|<=|>|>=") }
# One test with a call: C is the call, V what keeps its result and O the other side.
function call(   k) {
    k = r(13)
    W = "n|7|total|cells[n]|wide|q.y|q.next.x|slot|5000000000|cells[2]"
    if (loose) W = W "|g|h|cells[h]|g|h"
    if (k < 3) { C = "fi(" pick("n|3|total|cells[n]|cells[k]") ", " pick("k|wide|9|q.y") ")"; V = "ri"; O = pick(W) }
    else if (k < 5) { C = "fw(" pick("wide|4|w") ")"; V = "rw"; O = pick("n|7|wide|w|cells[n]|-3") }
    else if (k == 5) { C = "fb(" pick("n|cells[n]") ")"; V = "rb"; O = pick("'a'|b|n|200|total") }
    else if (k == 6) { C = "fd(" pick("half|z|0.25") ")"; V = "rd"; O = pick("0.5|half|z|q.d|q.next.d") }
    else if (k == 7) { C = "fs(n)"; V = "rs"; O = pick("0.5|small") }
    else if (k == 8) { C = "fp(n)"; V = "rp"; O = pick("0|s"); R = pick("=|!=") }
    else if (k == 9) { C = "ft(\"text " r(3) "\")"; V = "ri"; O = pick(W) }
    else if (k == 10) { C = "ask getpid()"; V = "rg"; O = pick("n|7|wide|w") }
    else if (k == 11) { C = pick("print|eprint") "(\"n is \", " pick("n|k|half|width(n, 5)") ", \"\\n\")"; V = "ri"; O = pick("0|n|total") }
    else { C = pick(alone ? "fi(n, k)|fr(n)" : "fi(n, k)"); V = C ~ /fr/ ? "rr" : "ri"; C = C (V == "ri" ? " as u64" : ""); O = "7"; if (V == "ri") V = "ru" }
}
function one(  ) {
    R = rel(); call()
    if (V == "rp") R = pick("=|!=")
    if (r(3)) { T = C " " R " " O; H = V " " R " " O } else { T = O " " R " " C; H = O " " R " " V }
}
function group(   m, i, tests, nh, h, body) {
    m = r(2) ? 1 : 1 + r(3)
    if (loose && r(4)) { put("mov 1, g"); put("mov 2, h") }
    alone = m == 1; tests = ""; nh = 0
    for (i = 1; i <= m; i++) {
        if (m > 1 && r(3) == 0) { T = pick("n > 1|wide != 3|total < cells[1]|k = 4"); H = T; C = "" }
        else one()
        tests = tests (i > 1 ? " && " : "") T
        if (C != "") h[++nh] = "mov " C ", " V
        h[++nh] = "if " H " {"
    }
    body = pick((loose && r(3) == 0 ? "mov g, total|mov h, slot|" : "") "inc total|add 1, q.y|mov 3, slot|call fi(1, 2)|call exit(3)")
    for (i = 1; i <= nh; i++) { print h[i] > hand; if (i < nh) print "" > by }
    line += nh
    print "if " tests " {" > by
    put("    " body)
    if (m == 1 && r(2)) { put("} else {"); put("    dec total"); put("}") }
    else { print "}" > by; line++; for (i = 1; i <= m; i++) printf "} " > hand; print "" > hand }
    while (line % 10) put("")
}
BEGIN {
    state = seed * 7919 + 1; for (i = 0; i < 9; i++) r(2)
    n = split("program p|use print|struct P { x: i64, y: i64, d: f64, next: *P }|data total : i64 = 0|     cells : i64[4] = { 3, 1, 4, 1 }|     half : f64 = 0.5|     small : f32 = 0.5|buffers one : P|functions|    fi(rdi a: i64, rsi b: i64)|        returns rax i64|        changes rcx, r9, total|    fw(rdi a: i32)|        returns rax i32|    fb(rdi a: i64)|        returns rcx u8|        changes rax, rdx|    fd(xmm0 x: f64)|        returns xmm0 f64|    fs(rdi a: i64)|        returns xmm1 f32|        uses small|    fp(rdi a: i64)|        returns rax *u8|    ft(rdi a: reads *u8)|        returns rax i64|    fr(rdi a: i64)|        returns r11 i64|    start()|code", a, "|")
    for (i = 1; i <= n; i++) put(a[i])
    n = split("function fi {|    mov 5, rcx|    mov 6, r9|    add a, total|    add b, a2|    return a2|}|function fw { return a }|function fb {|    mov a as u64, u|    return 'a'|}|function fd { return x }|function fs { return small }|function fp { return 0 }|function ft { return 4 }|function fr {|    mov a, y|    return y|}", a, "|")
    # Bare registers are not names here: each function has its own.
    for (i = 1; i <= n; i++) {
        s = a[i]
        if (s == "function fi {") { put(s); put("    regs rcx c : i64"); put("         r9 d : i64"); put("         rax a2 : i64"); put("    mov 0, a2"); continue }
        if (s == "function fb {") { put(s); put("    regs rdx u : u64"); put("         rax v : i64"); put("    mov 1, v"); continue }
        if (s == "function fr {") { put(s); put("    regs r11 y : i64"); continue }
        sub(/rcx$/, "c", s); sub(/r9$/, "d", s)
        put(s)
    }
    put("function start {")
    put("regs rbx n : i64"); put("     r12 k : i64"); put("     rbp wide : i32"); put("     r13 w : i32"); put("     r14 q : *P"); put("     r15 b : u8"); put("     xmm6 z : f64"); put("     r10 s : *u8"); put("     r9 g : i64"); put("     rdx h : i64")
    put("     rax ri : i64"); put("     rax ru : u64"); put("     rax rw : i32"); put("     rcx rb : u8"); put("     xmm0 rd : f64"); put("     xmm1 rs : f32"); put("     rax rp : *u8"); put("     r11 rr : i64"); put("     rax rg : i32")
    put("stack slot : i64")
    put("mov 2, n"); put("mov 3, k"); put("mov 4, wide"); put("mov 5, w"); put("lea one, q"); put("mov q, q.next"); put("mov 97, b"); put("mov half, z"); put("mov 0, s"); put("mov 1, slot")
    while (line % 10) put("")
    for (g = 0; g < (loose ? 3 : 12); g++) group()
    put("call exit(0)"); put("}")
}

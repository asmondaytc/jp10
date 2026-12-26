# random.awk - a random program of else ifs, written in both ways.
#
#   awk -v seed=N -v short=FILE -v long=FILE -f tests/elseif/random.awk
#
# SHORT has } else if TEST {, and LONG } else { if TEST { on the same lines, with
# the } } } it needs at the end.  On standard output is each chain that should
# have the warning: its line, how many branches, the register and the place.
#
# The chains are in loops, in preserve blocks, in each other and after a jump's
# block.  Their tests need r11 or xmm15 now and then, and some branches leave.

function rnd(n) { return int(rand() * n) }
function one(words,   w, n) { n = split(words, w, " "); return w[1 + rnd(n)] }
function emit(a, b,   s) {
    nr++
    s = sprintf("%" 4 * depth "s", "")
    print s a > short
    print s (b == "" ? a : b) > long
}

function some_test(   k) {
    k = rnd(8)
    if (k == 0) return "x " one("< > = !=") " " rnd(9) ".5"
    if (k == 1) return "half " one("< >") " x"
    if (k == 2) return "all[k] = " rnd(9)
    if (k == 3) return "total " one("= > <=") " 5000000000"
    if (k == 4) return "(u = " rnd(5) " || v > " rnd(5) ") && k != " rnd(4)
    if (k == 5) return rnd(9) " " one("< >= =") " u"
    if (k == 6) return "at[k].n = " rnd(9) " || u = v"
    return one("u v k") " " one("= != < <= > >=") " " rnd(6)
}

function some_work(   k) {
    k = rnd(7)
    if (k == 0) emit("add " rnd(9) ", total")
    else if (k == 1) emit("mov " rnd(99) ", " one("u v total all[2]"))
    else if (k == 2) emit("mov u, at[k].n")
    else if (k == 3) emit("addsd half, x")
    else if (k == 4) emit("add v, u")
    else if (k == 5) { emit("preserve rcx {"); depth++; emit("add 3, v"); emit("add v, total"); depth--; emit("}") }
    else emit("inc v")
}

function branch(level) {
    depth++
    if (rnd(8) > 0) some_work()
    if (level < 3 && rnd(4) == 0) chain(level + 1)
    if (rnd(6) == 0) emit(in_loop ? one("break continue return") : "return")
    depth--
}

function chain(level,   n, i, t, ends) {
    n = 1 + rnd(rnd(3) ? 4 : 12)
    if (rnd(4) == 0) { emit("cmp " rnd(6) ", " one("u v")); emit(one("je jne jl jge") " {") }
    else emit("if " some_test() " {")
    branch(level)
    ends = "}"
    for (i = 2; i <= n; i++) {
        t = some_test()
        emit("} else if " t " {", "} else { if " t " {")
        ends = ends " }"
        branch(level)
    }
    if (rnd(2)) { emit("} else {"); branch(level) }
    emit("}", ends)
}

# One that a table could do, or that one branch keeps from it.
function table(   n, i, odd, r, r2, to, to2, t, w, line, ends) {
    n = 3 + rnd(6)
    odd = rnd(2) ? 1 + rnd(n) : 0
    r = one("u v k"); r2 = r == "u" ? "v" : "u"
    to = one("total all[1] at[2].n all[k] half " r2)
    to2 = to == "total" ? "all[1]" : "total"
    line = nr + 1
    for (i = 1; i <= n; i++) {
        t = one("1 2 3 4") == 1 ? i " = " r : r " = " i
        if (rnd(4) == 0) t = r " = 'x' || " t
        if (rnd(6) == 0) t = "(" r " = MANY || " t ") || " r " = help.len"
        w = "mov " (to == "half" ? i ".25" : one(i " MANY 'q' help.len")) ", " to
        if (i == odd) {
            k = rnd(9)
            if (k == 0) t = r " > 3"
            if (k == 1) t = r2 " = 3"
            if (k == 2) t = r " = 3 && " r2 " = 4"
            if (k == 3) t = "all[3] = 3"
            if (k == 4) t = "x = 3.5"
            if (k == 5) w = "mov 7, " to2
            if (k == 6) w = to == "half" ? "addsd 1.5, half" : "add 1, " to
            if (k == 7) w = ""
            if (k == 8) w = w "\n"
        }
        if (i == 1) emit("if " t " {"); else emit("} else if " t " {", "} else { if " t " {")
        ends = ends (i == 1 ? "}" : " }")
        depth++
        if (w ~ /\n/) { emit(substr(w, 1, length(w) - 1)); emit("inc v") } else if (w != "") emit(w)
        depth--
    }
    if (rnd(2)) { emit("} else {"); depth++; emit("inc total"); some_work(); depth--; }
    emit("}", ends)
    if (!odd && n >= 5) print line, n, r, to
}

BEGIN {
    srand(seed)
    emit("program random"); emit("const   MANY = 40"); emit("struct  Pair { n: i64, m: i64, o: i64 }")
    emit("data    all : i64[4] = { 1, 2, 3, 4 }"); emit("        total : i64 = 0"); emit("        half : f64 = 0.5")
    emit("buffers at : Pair[4]"); emit("text    help = \"help\"")
    emit("functions"); depth = 1
    emit("f(rdi k: i64)"); depth = 2
    emit("changes rax, rcx, r11, xmm0, xmm15, all, total, half, at"); depth = 1
    emit("start()"); depth = 0
    emit("code"); emit("function f {"); depth = 1
    emit("regs  rax u : i64"); emit("      rcx v : i64"); emit("      xmm0 x : f64"); emit("stack turns : i64"); emit("")
    emit("mov k, u"); emit("mov 2, v"); emit("mov half, x")
    emit("mov u, all[0]"); emit("mov u, total"); emit("mov u, at[0].n"); emit("mov x, half")
    for (c = 0; c < 6; c++) {
        kind = rnd(5)
        if (kind < 2) table()
        else if (kind < 4) chain(0)
        else {
            emit("mov 3, turns"); emit("loop {"); depth++; in_loop = 1
            emit("dec turns"); emit("jl break"); chain(1)
            in_loop = 0; depth--; emit("}")
        }
    }
    emit("add u, total"); emit("add v, total"); depth = 0
    emit("}")
    emit("function start {"); depth = 1
    emit("regs  rbx i : i64"); emit("      rcx s : i32"); emit("")
    emit("mov 0, i"); emit("loop {"); depth++; emit("call f(i)"); emit("inc i"); emit("cmp 4, i"); depth--; emit("} jl")
    emit("mov total, i"); emit("and 127, i"); emit("fit i, s"); emit("je { trap }"); emit("call exit(s)"); depth = 0
    emit("}")
}

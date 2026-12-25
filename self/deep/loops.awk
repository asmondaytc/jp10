# loops.awk - a random program of loops in each other, for self/xtest.sh.
#
#   awk -v seed=N -f loops.awk
#
# Most are refused, for a register that was destroyed, a result that was lost or a
# value put back too early: what the two translators say has to be the same.
function r(n) { return int(rand() * n) }
function say(s) { printf "%*s%s\n", 4 * (deep + 1), "", s }
function reg() { return names[r(nn)] }
function stmt(    k, was, tag) {
    if (++count > 60) { say("inc n"); return }
    k = r(24)
    if (k < 5 && deep < 6) {
        tag = r(3) == 0 ? "outer" ++named : ""
        say(tag == "" ? "loop {" : "loop " tag " {")
        deep++; inloop++; tags[inloop] = tag
        body(1 + r(4))
        k = r(4)
        if (k == 0) say("break")
        else if (k == 1) { say("cmp " r(9) ", " reg()); say("jge break") }
        else if (k == 2) { say("if " reg() " > " r(9) " { break }") }
        deep--; inloop--
        if (k == 3) { deep++; say("dec " reg()); deep--; say("} jnz") } else say("}")
    } else if (k < 7 && deep < 6) {
        say("if " reg() " = " r(5) " {"); deep++; body(1 + r(2)); deep--
        if (r(2)) { say("} else {"); deep++; body(1); deep-- }
        say("}")
    } else if (k < 9 && deep < 6) {
        was = regs[r(5)]
        say("preserve " was " {"); deep++; body(1 + r(3))
        if (r(6) == 0) say("restore " was)
        body(r(2)); deep--; say("}")
    } else if (k < 12) { say("mov f(" reg() "), " reg()); if (r(3)) say("mov 7, d") }
    else if (k < 14) { say("call g()"); if (r(3)) say("mov 7, b") }
    else if (k == 14) { say("preserve rax, rcx {"); deep++; say("call print(" reg() ")"); deep--; say("}") }
    else if (k < 18) say("mov " reg() ", " reg())
    else if (k < 20 || r(3) == 0) say("mov " r(100) ", " reg())
    else if (k == 20) say("add " reg() ", " reg())
    else if (k == 21) { say("cmp " reg() ", " reg()); say("je { inc " reg() " }") }
    else if (k == 22 && inloop) say("if " reg() " = 3 { " (r(2) ? "break" (tags[inloop] != "" ? " " tags[inloop] : "") : "continue") " }")
    else say("inc " reg())
}
function body(k) { while (k-- > 0) stmt() }
BEGIN {
    srand(seed)
    nn = split("a b c d e n", t, " "); for (i = 1; i <= nn; i++) names[i - 1] = t[i]
    split("rbx rcx r13 rax r12", t, " "); for (i = 1; i <= 5; i++) regs[i - 1] = t[i]
    print "program loops\nuse print\n\nfunctions\n    start()\n    f(rdi x: i64)\n        returns rax y: i64\n    g()\n        changes rcx\n\ncode"
    print "function start {\n    regs  rbx a : i64\n          rcx b : i64\n          r13 c : i64\n          rax d : i64\n          r12 e : i64\n          r14 n : i64\n"
    if (r(20)) print "    mov 1, a\n    mov 2, b\n    mov 3, c\n    mov 4, d\n    mov 5, e\n    mov 6, n"
    body(3 + r(5))
    print "    call exit(0)\n}\n\nfunction f {\n    mov x, y\n    inc y\n}\n\nfunction g {\n    regs  rcx z : i64\n\n    mov 1, z\n}"
}

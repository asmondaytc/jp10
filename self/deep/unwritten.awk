# unwritten.awk - a random program that reads a value not every path writes, for self/xtest.sh.
#
#   awk -v seed=N -f unwritten.awk
#
# Most are refused, with the path on which nothing writes it: what the two translators say
# has to be the same.
function r(n) { return int(rand() * n) }
function say(s) { printf "%*s%s\n", 4 * (deep + 1), "", s }
function jump() { return jumps[r(6)] }
# block HEAD: a block, perhaps with else ifs and an else
function block(head) {
    say(head " {"); inside()
    while (r(4) == 0) { say("} else if count = " r(9) " {"); inside() }
    if (r(3) == 0) { say("} else {"); inside() }
    say("}")
}
function inside() { deep++; body(1 + r(2)); if (r(3) == 0) say("mov " r(9) ", size"); deep--; wrote = 1 }
function stmt(    k) {
    if (++made > 40) { say("inc other"); return }
    k = r(20)
    if (k < 6) say("mov " r(9) ", size")
    else if (k == 6) say(wrote ? "mov size, other" : "inc other")
    else if (k == 7 && inloop) say("if count = " r(5) " { " (r(3) ? "break" : "continue") " }")
    else if (k == 8 && inloop) { say("cmp " r(5) ", count"); say(jump() " " (r(3) ? "break" : "continue")) }
    else if (k == 9) {
        say("fit count, small")
        if (inloop && r(3) == 0) say((r(2) ? "je" : "jne") " break")
        else block(r(2) ? "je" : "jne")
        if (r(6) == 0) say("if small = 3 { mov 2, other }")
    } else if (k == 10) say("if count = 9 { return 5 }")
    else if (deep > 3 || k == 11) say("inc other")
    else if (k == 12 && r(3) == 0) { say("preserve rcx {"); inside(); say("}") }
    else if (k < 15) block("if count > " r(9))
    else if (k < 17) { say("cmp " r(9) ", count"); block(jump()) }
    else {
        if (r(3) == 0) { say("cmp 0, count"); say(jump() " loop {") } else say("loop {")
        inloop++; inside(); inloop--
        say("    dec count"); say("    cmp 0, count"); say("} " (r(2) ? "jg" : "jne"))
    }
}
function body(k) { while (k-- > 0) stmt() }
BEGIN {
    srand(seed)
    split("je jne jg jle jl jge", t, " "); for (i = 1; i <= 6; i++) jumps[i - 1] = t[i]
    print "program unwritten\n\nfunctions\n    f(rdi number: i64)\n        returns rax i64\n        changes rcx, rsi, r8-r11\n    start()\n\ncode"
    print "function f {\n    regs  rcx size  : i64\n          rsi count : i64\n          r8  other : i64\n          r9  small : u8\n"
    print "    mov number, count\n    mov 0, other"
    body(2 + r(3)); block(r(2) ? "if count > 4" : "if other = 2")
    print "    return size\n}\n\nfunction start {\n    call exit(0)\n}"
}

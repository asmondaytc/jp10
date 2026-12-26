# ways.awk - a call in a test, and the two lines it stands for.
#
#   awk -v seed=N -v short=FILE -v long=FILE -f tests/calltest/ways.awk
#
# SHORT has if f(a) = b { ... }, and LONG mov f(a), r on the line above it and
# if r = b { ... }, with r in the register the result comes back in.  So the two
# have the same instructions.

function rnd(n) { return int(rand() * n) }
function one(words,   w, n) { n = split(words, w, " "); return w[1 + rnd(n)] }
function both(s) { print s > short; print s > long }

# Sets CALL, its R and what it is compared with, OTHER
function pick(   k, v) {
    k = rnd(8); v = one("a b c 3 -2")
    if (k == 0) { CALL = "get(" v ")"; R = "ra"; OTHER = one("a c 7 -1 total 5000000000 at.n") }
    if (k == 1) { CALL = "turn(" v ")"; R = "rc"; OTHER = one("a c 7 total") }
    if (k == 2) { CALL = "low(" v ")"; R = "rl"; OTHER = one("a c 7 e") }
    if (k == 3) { CALL = "half(" v ")"; R = "rh"; OTHER = one("0.5 x -1.0 part") }
    if (k == 4) { CALL = "ask getppid()"; R = "rl"; OTHER = one("0 e c") }
    if (k == 5) { CALL = one("print eprint") "(" one("a \"n\" 0.5") ", \" \", " one("b c hex(a) x") ", \"\\n\")"; R = "ra"; OTHER = one("0 a -5") }
    if (k == 6) { CALL = "get(" v ") as u64"; R = "ru"; OTHER = one("7 u") }
    if (k == 7) { CALL = "ask write(1, \"text\\n\")"; R = "ra"; OTHER = one("5 c") }
}

BEGIN {
    srand(seed)
    both("program p\nuse print\n\nstruct  P { m : i64, n : i64 }\n\ndata    total : i64 = 7\n        part  : f64 = 0.5\n        at    : *P = 0\n\nfunctions")
    both("    get(rdi n: i64)\n        returns rax i64\n    turn(rsi n: i64)\n        returns rcx i64\n        changes rsi, total")
    both("    low(rdi n: i64)\n        returns rax i32\n    half(rdi n: i64)\n        returns xmm0 f64\n    start()\n\ncode")
    both("function get { return n }\nfunction turn {\n    neg n\n    mov n, total\n    return n\n}\nfunction low { return 7 }\nfunction half {\n    regs xmm0 r : f64\n    cvtsi2sd n, r\n    return r\n}")
    both("function start {\n    regs rbx a : i64\n         r12 b : i64\n         r13 c : i64\n         r14 u : u64\n         r15 e : i32\n         xmm9 x : f64\n         rax ra : i64\n         rax rl : i32\n         rax ru : u64\n         rcx rc : i64\n         xmm0 rh : f64\n         rbp p : *P")
    both("    mov 1, a\n    mov 2, b\n    mov 3, c\n    mov 4, u\n    mov 5, e\n    mov 0.5, x")
    for (i = 1; i <= 30; i++) {
        pick()
        rel = one("= != < <= > >=")
        if (rnd(2)) { by = CALL " " rel " " OTHER; hand = R " " rel " " OTHER }
        else        { by = OTHER " " rel " " CALL; hand = OTHER " " rel " " R }
        print "" > short
        print "    mov " CALL ", " R > long
        print "    if " by " {" > short
        print "    if " hand " {" > long
        both("        inc b")
        if (rnd(2)) both("    } else {\n        dec b")
        both("    }")
    }
    both("    call exit(0)\n}")
}

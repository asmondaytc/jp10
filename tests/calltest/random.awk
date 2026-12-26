# random.awk - random tests with calls in them, in JP10 and in C.
#
#   awk -v seed=N -v jp10=FILE -v c=FILE -f tests/calltest/random.awk
#
# Both programs print, for each if, the branch taken, how many calls there were and
# a number made of which they were and in what order.  Up to four tests are joined
# with && and ||, with and without parentheses, some of them else ifs.

function rnd(n) { return int(rand() * n) }
function one(words,   w, n) { n = split(words, w, " "); return w[1 + rnd(n)] }

# Sets J and C to one value, a call or not
function value(call,   k) {
    k = rnd(6) - 2
    if (!call) { J = C = one("a b c " rnd(6) - 2 " " rnd(6) - 2); return }
    J = C = one("get turn low half") "(" one("a b c " k) ")"
}

# Sets TJ and TC to one compare
function compare(   rel, j, k, called, dec) {
    rel = one("= != < <= > >=")
    called = rnd(3)
    value(called > 0)
    j = J; k = C
    dec = j ~ /^half/
    if (dec) J = C = one("0.5 1.0 -0.5 x")
    else if (called) value(0)
    else { j = k = one("a b c"); value(0) }
    # (the call first, and then the other side: C leaves that order open)
    TC = called ? "(t = " k ", " : "("
    if (called) k = "t"
    if (rnd(2)) { TJ = j " " rel " " J; TC = TC k " " (rel == "=" ? "==" : rel) " " C ")" }
    else        { TJ = J " " rel " " j; TC = TC C " " (rel == "=" ? "==" : rel) " " k ")" }
}

# Sets TJ and TC to tests joined with one joint, some of them groups
function tests(depth,   n, i, joint, j, k) {
    n = depth ? 2 : 1 + rnd(4)
    joint = one("&& ||")
    for (i = 1; i <= n; i++) {
        if (depth == 0 && n > 1 && rnd(4) == 0) { tests(1); TJ = "(" TJ ")"; TC = "(" TC ")" }
        else compare()
        j = j (i > 1 ? " " joint " " : "") TJ
        k = k (i > 1 ? " " joint " " : "") TC
    }
    TJ = j; TC = k
}

function both(s) { print s > jp10; print s > c }

BEGIN {
    srand(seed)
    print "program p\nuse print\n\ndata    calls : i64 = 0\n        order : i64 = 0\n        b     : i64 = 1\n\nfunctions" > jp10
    split("get turn low half", one4, " ")
    for (i = 1; i <= 4; i++) {
        name = one4[i]
        print "    " name "(rdi n: i64)\n        returns " (i == 4 ? "xmm0 f64" : i == 3 ? "rax i32" : i == 2 ? "rcx i64" : "rax i64") \
              "\n        changes r11, calls, order" (i == 2 ? ", rdi, b" : "") > jp10
        body[i] = name
    }
    print "    start()\n\ncode" > jp10
    seen = "    inc calls\n    imul 5, order\n    add %d, order\n    and 0xFFFFFFF, order\n"
    printf "function get {\n" seen "    return n\n}\nfunction turn {\n" seen "    neg n\n    mov n, b\n    return n\n}\n", 1, 2 > jp10
    printf "function low {\n    regs rax r : i32\n" seen "    fit n, r\n    je { trap }\n    return r\n}\n", 3 > jp10
    printf "function half {\n    regs xmm0 r : f64\n" seen "    cvtsi2sd n, r\n    mulsd 0.5, r\n    return r\n}\n", 4 > jp10
    print "function start {\n    regs rbx a : i64\n         r12 c : i64\n         r13 k : i64\n         xmm9 x : f64\n    mov 1.0, x" > jp10

    print "#include <stdio.h>\nstatic long long calls, order, a, b = 1, c, k;\nstatic double x = 1.0, t;" > c
    print "static void seen(int i) { calls++; order = (order * 5 + i) & 0xFFFFFFF; }" > c
    print "static long long get(long long n) { seen(1); return n; }\nstatic long long turn(long long n) { seen(2); b = -n; return b; }" > c
    print "static int low(long long n) { seen(3); return (int)n; }\nstatic double half(long long n) { seen(4); return n * 0.5; }\nint main(void) {" > c

    for (i = 1; i <= 40; i++) {
        va = rnd(4) - 1; vb = rnd(4) - 1; vc = rnd(4) - 1
        print "    mov " va ", a\n    mov " vb ", b\n    mov " vc ", c" > jp10
        print "    a = " va "; b = " vb "; c = " vc ";" > c
        n = 1 + rnd(3)
        for (m = 1; m <= n; m++) {
            tests(0)
            print (m == 1 ? "    if " : "    } else if ") TJ " {\n        mov " m ", k" > jp10
            print (m == 1 ? "    if (" : "    } else if (") TC ") {\n        k = " m ";" > c
        }
        print "    } else {\n        mov 0, k\n    }\n    call print(k, \" \", calls, \" \", order, \" \", b, \"\\n\")" > jp10
        print "    } else {\n        k = 0;\n    }\n    printf(\"%lld %lld %lld %lld\\n\", k, calls, order, b);" > c
    }
    print "    call exit(0)\n}" > jp10
    print "    return 0;\n}" > c
}

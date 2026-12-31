# nested.awk - a program with n of one thing in each other, for self/xtest.sh.
#
#   awk -v k=KIND -v n=N [-v to=up] -f nested.awk
#
# The constants and structs each need the next one: further down, or with to=up
# the one above.  chain, braces and calls came later.  unwritten is loops that may end
# before a value is written, which is a mistake.
function many(text,    i) { for (i = 0; i < n; i++) printf "%s", text }
function entries(    i, at) {
    print "program deep\n\n" (k == "struct" ? "struct" : "const")
    for (i = 0; i <= n; i++) {
        at = to == "up" ? n - i : i
        if (k == "struct")   print "    C" at " { a: " (at == n ? "u64" : "C" (at + 1)) " }"
        else if (at == n)    print "    C" at " = 1"
        else if (k == "name")   print "    C" at " = C" (at + 1)
        else if (k == "sum")    print "    C" at " = C" (at + 1) " + 1"
        else if (k == "sizeof") print "    C" at " = sizeof(u8[C" (at + 1) "])"
        else if (k == "offsetof") print "    C" at " = C" (at + 1) " + offsetof(S, b)"
    }
    if (k == "offsetof") print "\nstruct  S { a: u64, b: u64 }"
    print "\nfunctions\n    start()\n\ncode\nfunction start {\n    call exit(0)\n}"
}
BEGIN {
    if (k ~ /^(name|sum|sizeof|offsetof|struct)$/) { entries(); exit }
    print "program deep\n"
    if (k == "braces") {
        printf "struct  S { a: u64 }\n\ndata    s : S = "
        many("{ a = "); printf "1"; many(" }"); print "\n"
    }
    if (k == "*") { printf "data    p : "; many("*"); print "u8 = 0\n" }
    if (k == "[") print "data    t : i64[2] = { 0, 1 }\n"
    print "functions\n    start()\n    f(rdi x: i32)\n        returns rax y: i32\n\ncode\nfunction start {"
    print "    regs  rbx n : i32" (k == "unwritten" ? "\n          r12 size : i32" : "") "\n\n    mov 1, n"
    if (k == "if")       { many("if n > 0 {\n"); print "mov 2, n"; many("}\n") }
    if (k == "else")     { many("if n = 9 {\nmov 8, n\n} else {\n"); print "mov 2, n"; many("}\n") }
    if (k == "jump")     { many("cmp 0, n\njle {\n"); print "mov 2, n"; many("}\n") }
    if (k == "loop")     { many("loop {\n"); print "mov 2, n"; many("break\n}\n") }
    if (k == "unwritten") {
        many("loop {\n"); print "cmp 5, n\nje break\nmov 1, size\ndec n"
        many("cmp 0, n\n} jg\n"); print "mov size, n"
    }
    if (k == "preserve") { many("preserve r12 {\n"); print "mov 2, n"; many("}\n") }
    if (k == "(")        { printf "mov "; many("("); printf "2"; many(")"); print ", n" }
    if (k == "-")        { printf "mov "; many("- "); print "2, n" }
    if (k == "+")        { printf "mov 2"; many(" + 0"); print ", n" }
    if (k == "*+")       { printf "mov 2"; many(" * 1"); print ", n" }
    if (k == "sizeof(")  { printf "mov "; many("sizeof(u8["); printf "2"; many("])"); print ", n" }
    if (k == "right")    { printf "mov 0 + (2"; many(" + 0"); print ") + 0, n" }
    if (k == "inside")   { printf "mov "; many("("); printf "2"; many(" + 0"); many(")"); print ", n" }
    if (k == "signed")   { printf "mov 4 + -(2"; many(" + 0"); print ") + 0, n" }
    if (k == "counted")  { printf "mov 0 + sizeof(u8[2"; many(" + 0"); print "]) + 0, n" }
    if (k == "[")        { printf "mov "; many("t["); printf "1"; many("]"); print ", n" }
    if (k == "test")     { printf "if "; many("("); printf "n = 1"; many(")"); print " { mov 2, n }" }
    if (k == "&&")       { printf "if "; many("(n = 1 && "); printf "n = 1"; many(")"); print " { mov 2, n }" }
    if (k == "beside")   { many("if n > 0 { mov (2), n }\n"); printf "if n = 2"; many(" && (n = 2)"); print " { mov (2) + (0), n }" }
    if (k == "calls")    { printf "if "; many("("); printf "f(n) = 1"; many(")"); print " { mov 2, n }" }
    if (k == "chain")    { printf "if n = 9 { mov 8, n }"; for (i = 1; i < n; i++) printf " else if n = 7 { mov 8, n }"; print "" }
    print "    call exit(n)\n}\n\nfunction f {\n    mov x, y\n}"
}

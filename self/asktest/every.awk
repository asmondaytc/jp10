# self/asktest/every.awk - a program with every system call in every place an ask may
# stand, for self/ktest.sh.
#
#   awk -v ASK=1 -f self/asktest/every.awk lib/syscalls.j10
#
# ASK=0 writes the same with call, and with nothing for the _ of mov ask f(), _.
BEGIN { ask = ASK ? "ask " : ""; stmt = ASK ? "ask " : "call " }
/^syscall / {
    name = $3
    sub(/\(.*/, "", name)
    args = $0
    sub(/^[^(]*\(/, "", args)
    sub(/\)[^)]*$/, "", args)
    n = split(args, a, /, */)
    list = ""
    for (i = 1; i <= n; i++) {
        type = a[i]
        sub(/^[^:]*: */, "", type)
        sub(/ *=.*/, "", type)
        if (!(type in seen)) { seen[type] = ++ntypes; types[ntypes] = type }
        list = list (i > 1 ? ", " : "") (type ~ /\*/ ? "v" seen[type] : (i + n) % 2 ? "v" seen[type] : i)
    }
    names[++count] = name
    given[count] = list
    next
}
/^    returns / { result[count] = $2 == "never" ? "" : $3 }
END {
    print "program p\n"
    print "struct  Box { pad: i64, s: i32, w: i64, us: u32 }"
    print "data    d64 : i64 = 0\n        d32 : i32 = 0\n        du32 : u32 = 0\n        du64 : u64 = 0"
    for (i = 1; i <= ntypes; i++) print "        v" i " : " types[i] " = 0"
    print "buffers box : Box\n\nfunctions\n    start()"
    for (i = 1; i <= count; i++) if (result[i] != "") print "    r_" names[i] "()\n        returns rax " result[i] "\n        changes rcx, rdx, rsi, rdi, r8-r11" uses() "\n" (ASK ? "        asks    " names[i] : "")
    print "\ncode\nfunction start {\n    regs  rbx s : i32\n          rbp us : u32\n          r12 w : i64\n          rdx again : i64\n    stack here : i64\n"
    for (i = 1; i <= count; i++) {
        f = names[i] "(" given[i] ")"
        t = result[i]
        if (t == "") continue
        small = t == "i64" ? "w" : t == "i32" ? "s" : "us"
        print "    " stmt f
        print "    mov " ask f ", " small
        if (ASK) print "    mov ask " f ", _"; else print "    call " f
        print "    mov " ask f ", " (t == "i64" ? "d64" : t == "i32" ? "d32" : "du32")
        print "    mov " ask f ", box." small
        if (t != "u32") print "    mov " ask f ", here"
        if (t != "u32") print "    mov " ask f ", again\n    mov again, d64"
        print "    mov " ask f " as " (t == "i64" ? "u64, du64" : t == "i32" ? "u32, us" : "i32, s")
        print "    mov r_" names[i] "(), " small
    }
    print "    " stmt "exit_group(1)\n}"
    for (i = 1; i <= count; i++) if (result[i] != "") print "function r_" names[i] " { return " ask names[i] "(" given[i] ") }"
    print "" > "/dev/null"
}
function uses(   i, s) {
    s = "\n        uses    "
    for (i = 1; i <= ntypes; i++) s = s (i > 1 ? ", " : "") "v" i
    return s
}

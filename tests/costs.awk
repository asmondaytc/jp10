# costs.awk - the program that tests/costs.sh measures jp10 with
#
#   awk -v dir=FOLDER -v files=8 -v blocks=50 -f tests/costs.awk
#
# Writes FOLDER/costs.j10 and its libraries part1.j10 to partN.j10, always the
# same.  It is large in all that takes a translator's memory: structs and data of
# many types, lists of what a function changes, uses and asks, system calls, texts,
# loops, tests and divisions, calls in a file and across files, --check's places, and
# things jp10 notes has something to say of.  Another program means other numbers:
# change it only with new limits (sh tests/costs.sh limits).
function put(s) { print s > out }
function section(name, s) { put(sprintf("%-8s%s", (name != last) ? name : "", s)); last = name }

function declare(f, b,   n) {
    n = f "_" b
    put("    walk" n "(rdi p: *Row" n ", rsi n: i64)")
    put("        returns rax sum: i64")
    put("        changes rcx, rdx, rsi, rdi")
    put("    part" n "(rdi whole: i64, rsi by: i64)")
    put("        returns rax answer: i64")
    put("        uses    table" n)
    put("        changes rcx, rdx, rdi, total" n)
    put("    send" n "(rdi length: u64)")
    put("        returns rax result: i64")
    put("        changes rcx, rdx, rsi, rdi, r11")
    put("        asks    write, getpid")
    put("    show" n "(rdi n: i64, rsi name: reads *u8)")
    put("        changes rax, rcx, rdx, rsi, rdi, r8-r11")
    put("    rest" n "(rdi n: i64)")
    put("        returns rax i64")
    if (b % 5 == 0) put("        uses    table" n)           # it does not: a warning, and a note
    put("        changes rcx")
    if (b % 4 == 0) {
        put("    alone" n "(rdi n: i64)")                        # nothing calls it: a note
        put("        returns rax i64")
    }
    put("    block" n "(rdi n: i64)")
    put("        returns rax sum: i64")
    put("        uses    table" n)
    put("        changes rcx, rdx, rsi, rdi, r8-r11, total" n ", rows" n)
    put("        asks    write, getpid")
}

function define(f, b,   n) {
    n = f "_" b
    put("\n# The rows of block " n ", and what they add up to.")
    put("function walk" n " {")
    put("    regs  rcx k    : i64\n          rdx more : i64\n")
    put("    mov 0, sum\n    mov 0, k")
    put("    loop {")
    put("        if k >= n || k >= ROWS" f " { break }")
    put("        add p.left, sum")
    put("        mov p.many[k], more                 # one of its own numbers")
    put("        if more > " b * 7 + 1 " {")
    put("            sub more, sum")
    put("        } else if more = " b " {")
    put("            inc sum\n        } else {")
    put("            mov k, p.many[k]\n            add 2, sum\n        }")
    put("        mov p.next, p")
    put("        cmp 0, p\n        je break")
    put("        inc k\n    }\n    return\n}")

    put("\nfunction part" n " {")
    put("    regs  rcx left : i64\n          rdx at   : i64\n")
    put("    if by = 0 {\n        mov -1, answer\n        return\n    }")
    put("    idiv by, whole -> answer, left")
    put("    mov left, at\n    and 3, at")
    put("    add table" n "[at], answer")
    put("    imul " b % 9 + 2 ", answer\n    sar 1, answer")
    put("    add answer, total" n)
    put("    return\n}")

    put("\nfunction send" n " {")
    put("    regs  rdx kept : i64\n")
    put("    if length > sizeof(Row" n ") { mov sizeof(Row" n "), length }")
    put("    mov ask write(2, \"block " n "\\n\", 0), result")
    put("    cmp 0, result\n    jge { return }")
    put("    mov result, kept")
    put("    mov ask getpid(), result")
    put("    add kept, result\n    return\n}")

    put("\nfunction show" n " {")
    put("    regs  rbx kept : i64\n")
    put("    preserve rbx {")
    put("        mov n, kept")
    put("        call print(\"block " n ": \", name, \" \", kept, \"\\n\")")
    put("        if kept < 0 { call print(\"below zero in " n "\\n\") }")
    put("    }\n}")

    put("\nfunction rest" n " {")
    put("    regs  rcx k : i64\n")
    put("    mov n, k\n    and " 15 + b % 16 ", k")
    put("    loop {\n        cmp 3, k\n        jle break\n        sub 3, k\n    }")
    put("    return k\n}")

    if (b % 4 == 0) put("\nfunction alone" n " { return n }")

    put("\nfunction block" n " {")
    put("    regs  rbx given : i64\n          r12 all   : i64\n          rsi got   : i64")
    put("    stack spare : i64[4]\n")
    put("    preserve rbx, r12 {")
    put("        mov n, given\n        mov 0, all")
    put("        mov 1, spare[2]")
    put("        mov given, rows" n "[1].left")
    put("        mov walk" n "(rows" n ", 3), got\n        add got, all")
    put("        mov part" n "(given, " b + 1 "), got\n        add got, all")
    put("        if send" n "(8) < 0 { inc all }")
    put("        if rest" n "(given) = 2 && given > 4 { add spare[2], all }")
    put("        call show" n "(all, title" n ")")
    if (f > 1) put("        mov near" f - 1 "(all, 100), got              # in another file\n        add got, all")
    put("        mov all, sum\n    }\n    return\n}")
}

function library(f,   b, n) {
    out = dir "/part" f ".j10"
    last = ""
    put("# part" f ".j10 - written by tests/costs.awk\nlibrary part" f "\nuse print")
    if (f > 1) put("use part" f - 1)
    put("")
    section("const", "ROWS" f " = 8")
    put("")
    for (b = 1; b <= blocks; b++) {
        n = f "_" b
        section("struct", "Row" n " { left: i64, name: reads *u8, next: *Row" n ", many: i64[ROWS" f "], small: u32, _pad: u8[4] }")
    }
    put("")
    for (b = 1; b <= blocks; b++) {
        n = f "_" b
        section("data", "total" n " : i64 = 0")
        section("data", "table" n " : i64[4] = { " b ", " b * 3 ", -" b ", " b + f " }")
        section("data", "first" n " : Row" n " = { left = " b ", name = \"first of " n "\", small = 3 }")      # a note
    }
    put("")
    for (b = 1; b <= blocks; b++) section("buffers", "rows" f "_" b " : Row" f "_" b "[4]")
    put("")
    for (b = 1; b <= blocks; b++) section("text", "title" f "_" b " = \"the title of " f "_" b "\"")
    put("\nfunctions")
    for (b = 1; b <= blocks; b++) declare(f, b)
    put("    public near" f "(rdi n: i64, rsi most: i64)\n        returns rax i64")
    put("    public run" f "(rdi n: i64)\n        returns rax sum: i64")
    read = "        uses    table" f "_1"
    changed = "        changes rcx, rdx, rsi, rdi, r8-r11, total" f "_1, rows" f "_1"
    for (b = 2; b <= blocks; b++) {
        read = read ", table" f "_" b
        changed = changed ", total" f "_" b ", rows" f "_" b
    }
    put(read "\n" changed)
    put("        asks    write, getpid\n\ncode")
    for (b = 1; b <= blocks; b++) define(f, b)
    put("\nfunction near" f " {\n    if n > most { return most }\n    return n\n}")
    put("\nfunction run" f " {\n    regs  rbx given : i64\n          r12 all   : i64\n          rsi got   : i64\n")
    put("    preserve rbx, r12 {\n        mov n, given\n        mov 0, all")
    for (b = 1; b <= blocks; b++) put("        mov block" f "_" b "(given), got\n        add got, all")
    put("        mov all, sum\n    }\n    return\n}")
    close(out)
}

BEGIN {
    for (i = 1; i <= files; i++) library(i)
    out = dir "/costs.j10"
    put("# costs.j10 - written by tests/costs.awk\nprogram costs\nuse print")
    for (i = 1; i <= files; i++) put("use part" i)
    put("\nfunctions\n    start()\n\ncode\nfunction start {\n    regs  rsi got : i64\n")
    for (i = 1; i <= files; i++) put("    mov run" i "(" i "), got\n    call print(\"part " i ": \", got, \"\\n\")")
    put("    call exit(0)\n}")
}

# Small programs for self/grid.sh:  jp10 instructions | awk -v out=FOLDER -f self/grid.awk
#
# Each is FOLDER/gN.j10, and its line on standard output is gN, a tab, and what it
# is.  They are what tests/instructions/programs.awk has not: every first operand
# before every type, and every jump everywhere a jump may stand.  Most are refused.
BEGIN {
    FS = "\t"
    ntypes = split("i8 i16 i32 i64 u8 u16 u32 u64 f32 f64 *i64", types, " ")
    # one of each size and kind, two constants, a decimal one, and places in memory
    nfirsts = split("i8 u16 i32 u64 f32 f64 *i64 3 -1 1.5 whole small byte[2]", firsts, " ")
    nsets = split("cmp a, b|cmp ub, ua|ucomisd xa, xb|sub a, b|imul a, b|add ua, ub|shl 2, b|mov a, b|inc b|test p, p|", sets, "|")
}
function program(what, params, body,    f) {
    f = out "/g" ++n ".j10"
    printf "program t\n\nconst   K = 3\n\ndata    whole : i64 = 5\n        small : i16 = 5\n        byte  : u8[4] = { 1, 2, 3, 4 }\n" > f
    printf "\nfunctions\n    start()\n    f(%s)\n        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15, whole, small, byte\n", params > f
    printf "\ncode\nfunction start { call exit(0) }\nfunction f {\n    regs r8 c : i64\n\n    mov 0, c\n%s}\n", body > f
    close(f)
    print "g" n "\t" what
}
function reg(t, x, r) { return t ~ /^f/ ? x : r }
$1 == "jump" { jumps[++njumps] = $2 }
$1 == "instruction" { name[++ni] = $2; kind[ni] = $3; operands[ni] = $4 }
END {
    for (i = 1; i <= ni; i++) if (operands[i] == 2)
        for (j = 1; j <= ntypes; j++) for (k = 1; k <= nfirsts; k++) {
            a = firsts[k]; t = types[j]
            var = a ~ /^[iuf*]/
            params = (var ? reg(a, "xmm0", "rdi") " a: " a ", " : "") reg(t, "xmm1", "rsi") " b: " t
            program(name[i] " " a ", " t, params, "    " name[i] " " (var ? "a" : a) ", b" \
                    (kind[i] == "divide" ? " -> b, _" : "") "\n" (kind[i] == "fit" ? "    je { mov 1, c }\n" : ""))
        }
    # a place in memory as the last operand
    for (i = 1; i <= ni; i++) for (k = 1; k <= 3; k++) {
        m = k == 1 ? "whole" : k == 2 ? "small" : "byte[1]"
        program(name[i] " to " m, "rdi a: i16", "    " name[i] " " (operands[i] == 1 ? m : "a, " m (kind[i] == "divide" ? " -> c, _" : "")) "\n" (kind[i] == "fit" ? "    je { mov 1, c }\n" : ""))
    }
    params = "rdi a: i64, rsi b: i64, rdx ua: u32, rcx ub: u32, r9 p: *i64, xmm0 xa: f64, xmm1 xb: f64"
    for (i = 1; i <= njumps; i++) for (s = 1; s <= nsets; s++) {
        w = jumps[i]; set = sets[s] == "" ? "" : "    " sets[s] "\n"; of = w " after " (set == "" ? "nothing" : sets[s])
        program("a block, " of, params, set "    " w " { mov 1, c }\n")
        program("two blocks, " of, params, set "    " w " { mov 1, c } else { mov 2, c }\n")
        program("a second one, " of, params, set "    jp { mov 1, c }\n    " w " { mov 2, c }\n")
        program("after jne, " of, params, set "    jne { mov 1, c }\n    " w " { mov 2, c }\n")
        program("a loop's bottom, " of, params, "    loop {\n    " set "    } " w "\n")
        program("break, " of, params, "    loop {\n    " set "        " w " break\n        inc c\n    }\n")
        program("continue, " of, params, "    loop {\n    " set "        " w " continue\n        break\n    }\n")
        program("a jump to a loop, " of, params, "    loop {\n    " set "        " w " loop\n        break\n    }\n")
    }
}

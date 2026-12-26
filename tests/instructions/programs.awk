# Small programs that show whether a line of jp10 instructions is true, for
# tests/instrcheck.sh:  jp10 instructions | awk -v out=FOLDER -f programs.awk
#
# Each is FOLDER/N.j10, and its line on standard output: N, a tab, what jp10
# check has to say (0: nothing wrong; else the lines, one of which its error is
# on), a tab, and what the program is.
BEGIN {
    FS = "\t"
    ntypes = split("i8 i16 i32 i64 u8 u16 u32 u64 f32 f64 *i64", types, " ")
    member["E"] = " je jne jz jnz "; member["S"] = " jl jle jg jge "
    member["U"] = " jb jbe ja jae "; member["O"] = " jo jno "; member["P"] = " jp jnp "
}
function in_xmm(t) { return t ~ /^f/ }
function whole(t) { return t ~ /^[iu]/ }
# WANT WHAT A B LISTED BODY: b may be changed when LISTED is 1
function program(want, what, a, b, listed, body,    f, i, lines) {
    f = out "/" ++n ".j10"
    printf "program t\n\nbuffers place : %s\n\nfunctions\n    start()\n", (b ~ /^\*/ ? substr(b, 2) : b) > f
    printf "    f(%s a: %s, %s b: %s, rdx m: i64)\n", in_xmm(a) ? "xmm0" : "rdi", a, in_xmm(b) ? "xmm1" : "rsi", b > f
    # every register but b's, and b's too
    printf "        changes rax, rcx, rdx, rdi, r8-r11, xmm0, xmm2-xmm15, place%s\n", listed ? ", rsi, xmm1" : "" > f
    printf "\ncode\nfunction start { call exit(0) }\nfunction f {\n    regs r8 c : i64\n         %s u : %s\n    cmp 0, m\n%s}\n", in_xmm(b) ? "xmm2" : "r9", b, body > f
    close(f)
    print n "\t" want "\t" what
}
# Does it take this type as its last operand?  The lines about types say so.
function takes(t) {
    if (t ~ /^\*/) return pointer == "pointer"
    if (kind == "address") return 0
    if (kind == "move") return 1
    if (to != 0) return t == "f" to
    if (in_xmm(t)) return 0
    return sign == "any" || (sign == "signed") == (t ~ /^i/)
}
# The first operand that goes with it.
function first(t) {
    if (kind == "convert") return from != 0 ? "f" from : "i32"
    if (kind == "decimal" && in_xmm(t)) return "f" from
    if (kind == "fit") return t == "i64" ? "u64" : t ~ /^\*/ ? "u64" : "i64"
    return t
}
function line(b, t) {
    if (operands == 1) return "    " name " " b "\n"
    if (kind == "address") return "    lea place, " b "\n"
    if (kind == "divide") return "    " name " a, " b " -> u, _\n"
    if (t ~ /^\*/ && kind == "arith") return "    " name " 8, " b "\n"
    return "    " name " a, " b "\n"
}
function may_follow(jump, t,    list, i, k, g) {
    if (flags == "keep") list = "E,S"           # those of the cmp before it
    else list = t ~ /^i/ ? if_signed : if_not
    if (name == "imul" && t == "i8") return 0   # the reference: as for unsigned ones
    k = split(list, g, ",")
    for (i = 1; i <= k; i++)
        if (g[i] == jump || index(member[g[i]], " " jump " ")) return 1
    return 0
}
$1 == "jump" { jumps[++njumps] = $2 }
$1 == "instruction" { rows[++nrows] = $0 }
END {
    for (r = 1; r <= nrows; r++) {
        split(rows[r], x, "\t")
        name = x[2]; kind = x[3]; operands = x[4]; last = x[5]; sign = x[6]; pointer = x[7]
        from = x[8]; to = x[9]; flags = x[10]; if_signed = x[11]; if_not = x[12]
        after = kind == "fit" ? "    je { mov 1, c }\n" : ""
        # as many operands as it says: line 16 is the instruction
        program(16, name " with " (3 - operands) " operands", "i64", "i64", 1, operands == 1 ? "    " name " a, b\n" : "    " name " b\n")
        for (i = 1; i <= ntypes; i++) {
            t = types[i]
            if (kind == "fit" && in_xmm(t)) continue    # from a decimal: section 6
            program(takes(t) ? 0 : 16, name " on " t, first(t), t, 1, line("b", t) after)
            if (!takes(t)) continue
            program(last == "write" ? 0 : 16, name " on " t ", which has no value yet", first(t), t, 1, line("u", t) after)
            # (the error is on the line that writes it)
            program(last == "read" ? 0 : 16, name " on " t ", which may not change", first(t), t, 0, line("b", t) after)
            for (j = 1; j <= njumps; j++)
                program(may_follow(jumps[j], t) ? 0 : "16 17", jumps[j] " after " name " on " t, first(t), t, 1, \
                        line("b", t) "    " jumps[j] " { mov 1, c }\n")
        }
    }
}

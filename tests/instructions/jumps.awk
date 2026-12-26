# For tests/instrcheck.sh, from the output of jp10 instructions.
#
#   awk -v write=1 -f jumps.awk             a program that takes every jump, or
#                                           not, after what sets its flags, and
#                                           prints a line for each
#   awk -f jumps.awk LINES INSTRUCTIONS     what is wrong in those lines, if anything
BEGIN {
    FS = "\t"
    nv = split("-3 -1 0 1 5 9223372036854775807", v, " ")
    group_type["E"] = "i64 u64"; group_type["S"] = "i64"; group_type["U"] = "u64"
}
!write && FILENAME == ARGV[1] { split($0, w, " "); taken[w[1], w[2], w[3], w[4]] = 1 - w[5]; got++; next }
$1 == "jump" {
    jumps[++n] = $2; opposite[$2] = $3; twin[$2] = $4; same[$2] = $5; group[$2] = $6; tests[$2] = $7
}
# only its place among the others: awk has no whole numbers this big
function value(t, i) { return (i == 6 ? 1000 : v[i]) + (t == "u64" && v[i] < 0 ? 10000 : 0) }
function shown(t, i) { return t == "u64" && v[i] == -3 ? "18446744073709551613" : t == "u64" && v[i] == -1 ? "18446744073709551615" : v[i] }
function one(jump, t, i, k, setter) {
    if (write) {
        body = body sprintf("    mov 0, c\n%s    %s { mov 1, c }\n    call print(\"%s %s %d %d \", c, \"\\n\")\n", setter, jump, jump, t, i, k)
    } else {
        want++
        if (!((jump, t, i, k) in taken)) { print "no line for " jump " " t " " i " " k; exit }
        check(jump, t, i, k)
    }
}
function check(jump, t, i, k,    did, a, b, s, true) {
    did = taken[jump, t, i, k]
    if (taken[opposite[jump], t, i, k] != 1 - did) print jump " and " opposite[jump] " are not opposites"
    if (taken[same[jump], t, i, k] != did) print jump " and " same[jump] " are not the same"
    if (group[jump] ~ /[SU]/) {
        if (v[i] >= 0 && v[k] >= 0 && taken[twin[jump], t == "i64" ? "u64" : "i64", i, k] != did)
            print jump " and " twin[jump] " are not the same test"
    } else if (twin[jump] != "-") print jump " has " twin[jump] " for the other sign"
    # and what it says it tests; a is i and b is k
    s = tests[jump]
    if (t == "sum") true = s == "the signed answer did not fit" ? (i == 6 && k >= 4) || (k == 6 && i >= 4) : s == "the signed answer fitted" ? !((i == 6 && k >= 4) || (k == 6 && i >= 4)) : -1
    else if (t == "nan") true = s == "a or b is not a number" ? i == 1 || k == 1 : s == "a and b are both numbers" ? i != 1 && k != 1 : -1
    else {
        a = value(t, i); b = value(t, k)
        if (group[jump] == "S" && s !~ /, signed$/ || group[jump] == "U" && s !~ /, unsigned$/) print jump ": " s
        sub(/, (un)?signed$/, "", s)
        true = s == "b equal to a" ? b == a : s == "b not equal to a" ? b != a \
             : s == "the answer is zero" ? b == a : s == "the answer is not zero" ? b != a \
             : s == "b less than a" ? b < a : s == "b less than or equal to a" ? b <= a \
             : s == "b greater than a" ? b > a : s == "b greater than or equal to a" ? b >= a : -1
    }
    if (true != did) print jump " says it tests: " tests[jump]
}
END {
    for (j = 1; j <= n; j++) {
        jump = jumps[j]
        if (group[jump] in group_type) {
            m = split(group_type[group[jump]], t, " ")
            for (x = 1; x <= m; x++) for (i = 1; i <= nv; i++) for (k = 1; k <= nv; k++)
                one(jump, t[x], i, k, sprintf("    mov %s, a%s\n    mov %s, b%s\n    cmp a%s, b%s\n", shown(t[x], i), t[x], shown(t[x], k), t[x], t[x], t[x]))
        } else if (group[jump] == "O") {
            for (i = 1; i <= nv; i++) for (k = 1; k <= nv; k++)
                one(jump, "sum", i, k, sprintf("    mov %s, ai64\n    mov %s, bi64\n    add ai64, bi64\n", v[i], v[k]))
        } else if (group[jump] == "P") {
            for (i = 1; i <= 2; i++) for (k = 1; k <= 2; k++)
                one(jump, "nan", i, k, sprintf("    mov 0.0, x\n    mov 0.0, y\n    divsd %s, x\n    divsd %s, y\n    ucomisd x, y\n", i == 1 ? "0.0" : "2.0", k == 1 ? "0.0" : "2.0"))
        } else print jump " is in no group"
    }
    if (!write) { if (got != want || want < 500) print got " lines, and " want " wanted"; exit }
    printf "program jumps\n\nuse print\n\nfunctions\n    start()\n\ncode\nfunction start {\n    regs rbx c : i64\n         r12 ai64 : i64\n         r13 bi64 : i64\n         r14 au64 : u64\n         r15 bu64 : u64\n         xmm1 x : f64\n         xmm2 y : f64\n%s    call exit(0)\n}\n", body
}

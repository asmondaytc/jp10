# random.awk - functions that call each other in circles, and what their lists need.
#
#   awk -v seed=N -v dir=DIR -f tests/lists/random.awk
#
# DIR/p.j10 has lists that hold all they must, and more.  DIR/want has what may come
# off, a line each: LINE NAME FUNCTION.  In DIR/off.j10 all of it is off, and jp10
# has to take the program; in DIR/less.j10 one thing more is off, and it may not.
#
# Worked out here from the paths: an entry is needed when a path of calls inside the
# group leads to a function that does it itself, or calls one outside that lists it.

function rnd(n) { return int(rand() * n) }

function program(file, need, less,   i, k, s, u, r, v) {
    line = 0
    out(file, "program p\n\ndata    v0 : i64 = 0\n        v1 : i64 = 0\n        v2 : i64 = 0\n\nfunctions")
    for (i = 1; i <= n; i++) {
        out(file, "    f" i "()")
        u = r = v = ""
        for (k = 1; k <= items; k++) {
            if (i == lf && k == lk && less) continue
            if (kind[k] == "use" && (need ? (R[i, k] && !(needs[i, k + 3] && !(less && i == lf && k + 3 == lk))) : L[i, k])) u = u ", " name[k]
            if (kind[k] == "reg" && (need ? needs[i, k] : L[i, k])) r = r ", " name[k]
            if (kind[k] == "var" && (need ? needs[i, k] : L[i, k])) v = v ", " name[k]
        }
        if (u != "") { out(file, "        uses " substr(u, 3)); at[i, "use"] = line }
        s = r v
        if (s != "") { out(file, "        changes " substr(s, 3)); at[i, "reg"] = at[i, "var"] = line }
        if (!need) for (k in at) where[k] = at[k]
    }
    out(file, "    start()\n\ncode")
    for (i = 1; i <= n; i++) out(file, "function f" i " {\n" body[i] "}")
    out(file, "function start {\n    call f1()\n    call exit(0)\n}")
    close(file)
}
function out(file, s,   x) { print s > file; line += split(s, x, "\n") }

BEGIN {
    srand(seed)
    # uses of v0-v2 are entries 1-3, changes of them 4-6, then registers
    items = split("v0 v1 v2 v0 v1 v2 rdi rcx rdx r8 xmm3", name, " ")
    for (k = 1; k <= items; k++) kind[k] = k < 4 ? "use" : k < 7 ? "var" : "reg"
    n = 2 + rnd(7)
    for (i = 1; i <= n; i++) {
        for (k = 1; k <= items; k++) if (rnd(6) == 0) {
            own[i, k] = 1
            if (kind[k] == "use") body[i] = body[i] "    cmp 0, " name[k] "\n"
            else if (name[k] == "xmm3") body[i] = body[i] "    asm changes xmm3 {\n        nop\n    }\n"
            else body[i] = body[i] "    " (kind[k] == "var" ? "mov 7, " name[k] : "asm changes " name[k] " {\n        nop\n    }") "\n"
        }
        for (j = 1 + rnd(3); j > 0; j--) {
            to = 1 + rnd(n)
            calls[i, to] = P[i, to] = 1
            body[i] = body[i] "    call f" to "()\n"
        }
        for (k = 1; k <= items; k++) if (own[i, k] || rnd(5) == 0) L[i, k] = 1
    }
    for (k = 1; k <= n; k++) for (i = 1; i <= n; i++) for (j = 1; j <= n; j++)
        if (P[i, k] && P[k, j]) P[i, j] = 1

    # a list holds what the lists of those it calls hold; changes do for a use
    do {
        more = 0
        for (i = 1; i <= n; i++) for (j = 1; j <= n; j++) if (calls[i, j] && i != j)
            for (k = 1; k <= items; k++)
                if (L[j, k] && !L[i, k] && !(k < 4 && L[i, k + 3])) more = L[i, k] = 1
        for (i = 1; i <= n; i++) for (k = 1; k < 4; k++)
            if (L[i, k] && L[i, k + 3]) L[i, k] = 0
    } while (more)

    for (i = 1; i <= n; i++) for (k = 1; k <= items; k++) {
        for (j = 1; j <= n; j++) {      # j is i, or in its group
            if (j != i && !(P[i, j] && P[j, i])) continue
            if (own[j, k]) N[i, k] = real[i, k] = 1
            for (m = 1; m <= n; m++)
                if (calls[j, m] && m != j && !(P[m, j] && P[j, m]) && L[m, k]) N[i, k] = 1
        }
        if (k < 4) R[i, k] = N[i, k]    # it is read; and listed as a use, or as a change
        else needs[i, k] = N[i, k]
    }
    want = dir "/want"
    printf "" > want
    program(dir "/p.j10", 0, 0)
    for (i = 1; i <= n; i++) for (k = 1; k <= items; k++) {
        if (L[i, k] && !N[i, k]) print where[i, kind[k]], name[k], "f" i > want
        # (not one that only a list outside needs, as that is shorter now too)
        if (real[i, k] && !(k < 4 && needs[i, k + 3])) { lots++; if (rnd(lots) == 0) { lf = i; lk = k } }
    }
    close(want)
    program(dir "/off.j10", 1, 0)
    if (lots) program(dir "/less.j10", 1, 1)
}

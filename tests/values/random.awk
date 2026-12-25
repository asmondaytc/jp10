# random.awk - random structs with random starting values, in JP10 and in C.
#   awk -v seed=N -v jp=FILE.j10 -v c=FILE.c -f random.awk
# The C file has the same structs, packed, as JP10 never pads by itself.  It
# compares every field with the value it was given, and says how many.
function pick(n) { return int(rand() * n) }
function value(t, item,   k, l) {  # sets J, as JP10 writes it, and C
    k = split(vals[t], l, " ")
    J = l[1 + pick(k)]
    C = J
    if (t ~ /^u/) C = J "u"
    if (t == "u64") C = J "ull"
    if (t == "i64") C = (J == "-9223372036854775808") ? "(-9223372036854775807ll-1)" : J "ll"
    if (t == "f32") C = J "f"
    if (t == "text") {
        k = item ? 1 + pick(3) : pick(4)       # an array takes no 0
        if (k == 0) { J = "0"; C = "0" }
        else if (k == 1) { J = "word"; C = "\"a word\"" }
        else { ns++; J = C = "\"s" ns "\"" }
    }
    if (t == "ptr") { J = "0"; C = "0" }
}
# One value of type t; at is the C expression of its place.  J is its JP10 text.
function make(t, at, item,   n, i, out, order, k, j, tmp, nf) {
    if (t ~ /^S/) {
        nf = nfields[t]
        for (i = 1; i <= nf; i++) order[i] = i
        for (i = nf; i > 1; i--) { j = 1 + pick(i); tmp = order[i]; order[i] = order[j]; order[j] = tmp }
        out = ""
        for (i = 1; i <= nf; i++) {
            k = order[i]
            if (rand() < 0.3) { absent(ftype[t, k], fcount[t, k], at ".f" k); continue }
            many(ftype[t, k], fcount[t, k], at ".f" k)
            out = out (out == "" ? "" : (rand() < 0.2 ? ",\n        " : ", ")) "f" k " = " J
        }
        J = "{ " out (out == "" ? "" : " ") "}"
        return
    }
    value(t, item)
    if (t == "text" && C != "0") print "    TEXT(" at ", " C ");" > c
    else if (t == "f32" || t == "f64") print "    BITS(" at ", (" ct[t] ")" C ");" > c
    else print "    SAME(" at ", " C ");" > c
}
function many(t, n, at,   i, out) {
    if (n == 0) { make(t, at, 0); return }
    out = ""
    for (i = 0; i < n; i++) {
        make(t, at "[" i "]", 1)
        out = out (i ? ", " : "") J
    }
    J = "{ " out " }"
}
function absent(t, n, at) { print "    ZERO(" at ");" > c }
BEGIN {
    srand(seed)
    vals["i8"] = "-128 127 0 -1 5"; vals["u8"] = "0 255 1 200"
    vals["i16"] = "-32768 32767 0 -2"; vals["u16"] = "0 65535 9"
    vals["i32"] = "-2147483648 2147483647 0 77"; vals["u32"] = "0 4294967295 3"
    vals["i64"] = "-9223372036854775808 9223372036854775807 0 -5"
    vals["u64"] = "0 18446744073709551615 6"
    vals["f32"] = "0.5 -1.25 0.1 3.14159265358979 1.5e-9 0.0"
    vals["f64"] = "0.5 -1.25 0.1 3.14159265358979 1.5e-9 1.0e300"
    nt = split("i8 u8 i16 u16 i32 u32 i64 u64 f32 f64 text ptr", types, " ")
    split("int8_t uint8_t int16_t uint16_t int32_t uint32_t int64_t uint64_t float double char* void*", ctypes, " ")
    split("i8 u8 i16 u16 i32 u32 i64 u64 f32 f64 reads_*u8 *u8", jtypes, " ")
    for (i = 1; i <= nt; i++) { ct[types[i]] = ctypes[i]; jt[types[i]] = jtypes[i]; sub(/_/, " ", jt[types[i]]) }
    print "program rnd\n\nstruct" > jp
    print "#include <stdint.h>\n#include <stdio.h>\n#include <string.h>\nstatic int n, bad;" > c
    print "static int none(const void *p, size_t k) { const char *q = p; while (k--) if (*q++) return 0; return 1; }" > c
    print "#define SAY(ok, what) (n++, (ok) ? 0 : (bad++, printf(\"differ: %s\\n\", what)))" > c
    print "#define SAME(a, v) SAY(a == v, #a)" > c
    print "#define BITS(a, v) do { __typeof__(v) x = v; SAY(memcmp(&x, &a, sizeof x) == 0, #a); } while (0)" > c
    print "#define TEXT(a, v) SAY(a && strcmp(a, v) == 0, #a)" > c
    print "#define ZERO(a) SAY(none(&a, sizeof a), #a)" > c
    ntypes = 4 + pick(3)
    for (s = 1; s <= ntypes; s++) {
        t = "S" s
        nfields[t] = 1 + pick(7)
        printf "        %s { ", t > jp
        printf "struct __attribute__((packed)) %s { ", t > c
        for (k = 1; k <= nfields[t]; k++) {
            if (s > 1 && rand() < 0.4) { u = "S" (1 + pick(s - 1)); ju = u; cu = "struct " u }
            else { u = types[1 + pick(nt)]; ju = jt[u]; cu = ct[u] }
            m = rand() < 0.3 ? 1 + pick(3) : 0
            if (u == "ptr") m = 0
            ftype[t, k] = u; fcount[t, k] = m
            printf("%sf%d: %s%s", k > 1 ? ", " : "", k, ju, m ? "[" m "]" : "") > jp
            printf("%s f%d%s; ", cu, k, m ? "[" m "]" : "") > c
        }
        print " }" > jp
        print "};" > c
    }
    nv = 8
    for (v = 1; v <= nv; v++) {
        vt[v] = "S" (1 + pick(ntypes)); if (v == 1) vt[v] = "S" ntypes
        vn[v] = rand() < 0.5 ? 1 + pick(4) : 0
        printf("extern struct %s v%d%s;\n", vt[v], v, vn[v] ? "[" vn[v] "]" : "") > c
    }
    print "int main(void) {" > c
    print "\ndata" > jp
    for (v = 1; v <= nv; v++) {
        many(vt[v], vn[v], "v" v)
        printf("        v%d : %s%s = %s\n", v, vt[v], vn[v] ? "[" vn[v] "]" : "", J) > jp
    }
    print "    printf(\"%d %d\\n\", n, bad);\n    return bad != 0;\n}" > c
    print "\ntext    word = \"a word\"\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call exit(0)\n}" > jp
}

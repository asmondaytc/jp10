#!/bin/sh
# self/fuzz.sh - ./jp10 asm against self/check asm, on random programs.
#
#   sh self/fuzz.sh KIND [COUNT] [SEED]
#
# KIND is c, calls of C with arguments of every size and from every place,
# or math, the instructions on whole numbers.  COUNT is 500 unless it is
# given, and SEED is 1: the same seed makes the same programs.  Each is given
# to both translators: the status, the listing and the messages have to be the
# same.  Many are refused, which is compared too; the end counts how many
# ./jp10 accepted, and why it refused the others.  A program they differ on is
# kept in self/scratch/fuzz.  JP10_JOBS is how many run at once, 4 unless set.
# It uses the self/check that self/test.sh built.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR=self/scratch

# One program, for xargs below
if [ "${1:-}" = --one ]; then
    d=$2
    ./jp10 asm "$d/fuzz.j10" > "$d/c.out" 2> "$d/c.err"
    cs=$?
    ./self/check asm "$d/fuzz.j10" > "$d/j.out" 2> "$d/j.err"
    js=$?
    if [ "$cs" -ne "$js" ] || ! cmp -s "$d/c.out" "$d/j.out" || ! cmp -s "$d/c.err" "$d/j.err"; then
        echo "differs $d"
    elif [ "$cs" -eq 0 ]; then
        echo accepted
    else
        # The message, with its names and numbers left out
        echo "refused $(grep -m 1 ': error: ' "$d/c.err" | sed 's/^.*: error: //; s/[a-z]*_[a-z0-9_.]*/NAME/g; s/[0-9][0-9]*/N/g')"
    fi
    exit 0
fi

kind=${1:-}
count=${2:-500}
seed=${3:-1}
case $kind in
    c | math) ;;
    *) echo "usage: sh self/fuzz.sh c|math [COUNT] [SEED]" >&2; exit 2 ;;
esac
[ -x self/check ] || { echo "self/check is not built: run sh self/test.sh" >&2; exit 2; }

tmp=$(mktemp -d)
rm -rf self/scratch/fuzz
trap 'rm -rf "$tmp"' EXIT
i=0
while [ "$i" -lt "$count" ]; do
    mkdir "$tmp/$i"
    i=$((i + 1))
done

awk -v kind="$kind" -v count="$count" -v seed="$seed" -v top="$tmp" '
    # 0 to n - 1.  Not rand(), which differs from one awk to another.
    function r(n) { state = (state * 16807) % 2147483647; return int(state / 7) % n }
    function pick(s,    a, n) { n = split(s, a, " "); return a[1 + r(n)] }
    function size(t) { return substr(t, 2) + 0 }
    function sign(t) { return substr(t, 1, 1) }

    # A number, near the edges of a type more often than not
    function number(t,    s, k) {
        s = size(t); k = r(10)
        if (r(kind == "c" ? 200 : 40) == 0) return pick("256 -129 65536 -32769 4294967296 -2147483649 -1")
        if (k < 4) return r(100)
        if (sign(t) == "i") {
            if (k < 6) return -r(100) - 1
            if (s == 8) return pick("127 -128")
            if (s == 16) return pick("32767 -32768 128 255")
            if (s == 32) return pick("2147483647 -2147483648 65535")
            return pick("9223372036854775807 -9223372036854775808 2147483648 -2147483649 4294967295 -2147483648")
        }
        if (s == 8) return pick("255 128")
        if (s == 16) return pick("65535 32768")
        if (s == 32) return pick("4294967295 2147483648")
        return pick("18446744073709551615 9223372036854775808 4294967296 4294967295 2147483648")
    }

    # A name for a place of type t.  wr is 1 when the line writes it.
    function place(t, wr,    k, i, n, got) {
        k = r(9)
        if (k < 3) {
            n = 0
            for (i = 1; i <= nreg; i++) if (rtype[i] == t) got[++n] = i
            if (n > 0) {
                i = got[1 + r(n)]
                if (!wr && !rkept[i]) need[i] = 1
                if (wr) wrote[i] = 1
                return "r_" i
            }
        }
        if (k < 4) { onstack[t] = 1; return "s_" t }
        if (k < 5) { if (wr) chg["d_" t] = 1; else use["d_" t] = 1; return "d_" t }
        if (k == 5) { if (wr) chg["a_" t] = 1; else use["a_" t] = 1; return "a_" t "[" pick("0 1 3 ix ix") "]" }
        if (k == 6) { if (wr) chg["recs"] = 1; else use["recs"] = 1; return "pt.f_" t }
        if (k == 7) { if (wr) chg["recs"] = 1; else use["recs"] = 1; return "recs[" pick(kind == "c" && r(6) ? "1 2" : "1 ix ix small") "].f_" t }
        # An item reached through memory needs a register of its own: fewer in calls
        if (kind == "c" && r(4)) { onstack[t] = 1; return "s_" t }
        use["dp"] = 1
        return "dp.f_" t
    }

    # A type no wider than t that goes into it
    function narrower(t,    s) {
        if (r(3)) return t
        s = size(t)
        if (r(kind == "c" ? 80 : 12) == 0) return pick(types)
        if (sign(t) == "i" && s > 8 && r(3) == 0) return "u" (s == 64 ? pick("8 16 32") : s == 32 ? pick("8 16") : 8)
        return sign(t) (s == 64 ? pick("8 16 32 64") : s == 32 ? pick("8 16 32") : s == 16 ? pick("8 16") : 8)
    }

    function value(t,    s, p) {
        if (r(4) == 0) return number(t)
        s = narrower(t)
        if (r(12) == 0) return place((sign(s) == "i" ? "u" : "i") size(s), 0) " as " s
        return place(s, 0)
    }

    function argument(t,    k) {
        if (t == "*u8") {
            k = r(6)
            if (k == 0) return "0"
            if (k == 1) { need["ptr"] = 1; return "ptr" }
            return "room"
        }
        if (t == "reads *u8") {
            k = r(6)
            if (k == 0) return "0"
            if (k == 1) return "words"
            if (k == 2) { need["ptr"] = 1; return "ptr" }
            return "\"text " r(5) "\""
        }
        if (t == "callback") return pick("back back other 0")
        return value(t)
    }

    # The registers a call loads from, set just before it
    function settle(ind,    i) {
        for (i = 1; i <= nreg; i++) if (need[i]) body = body ind "mov " (r(100)) ", r_" i "\n"
        if (need["ptr"] && !ptrkept) body = body ind "lea room, ptr\n"
        split("", need)
    }

    function c_call(ind,    f, i, n, line, t, k, dst) {
        f = 1 + r(nfn)
        line = "cc_" f "("
        n = np[f]
        for (i = 1; i <= n; i++) line = line (i > 1 ? ", " : "") argument(ptype[f, i])
        if (dots[f]) {
            k = r(8)
            for (i = 1; i <= k; i++) line = line ", " argument(r(3) ? pick(types) : pick("*u8 reads") == "reads" ? "reads *u8" : "*u8")
        }
        line = line ")"
        t = rtyp[f]
        settle(ind)
        split("", wrote)
        if (t == "" || r(15) == 0) { body = body ind "call " line "\n"; return }
        if (t == "*u8") { chg["dq"] = 1; body = body ind "mov " line ", dq\n"; return }
        dst = place(r(4) ? t : pick(types), 1)
        body = body ind "mov " line ", " dst "\n"
        for (i in wrote) { chg["d_" rtype[i]] = 1; body = body ind "mov r_" i ", d_" rtype[i] "\n" }
        split("", wrote)
    }

    function math(ind,    t, k, s, d) {
        t = pick(types)
        k = r(12)
        if (k < 3) body = body ind "imul " value(t) ", " place(t, 1) "\n"
        else if (k < 6) {
            d = place(t, 1)
            s = place(pick(types), 0)
            body = body ind "fit " s ", " d (r(8) ? "" : " via " pick("r10 r11 rax rcx r15")) "\n" ind pick("je jne") " { mov 1, d_u8 }\n"
            chg["d_u8"] = 1
        } else if (k < 10) {
            s = value(t)
            d = place(t, 0)
            body = body ind (r(15) ? (sign(t) == "i" ? "idiv" : "div") : pick("div idiv")) " " s ", " d " -> " \
                (r(5) ? place(t, 1) : "_") ", " (r(4) ? place(t, 1) : "_") (r(8) ? "" : " via " pick("r10 r11 rax rcx r15")) "\n"
        } else body = body ind pick("mov add sub and or xor cmp") " " value(t) ", " place(t, 1) "\n"
        split("", wrote)
        split("", need)
    }

    function join(set, first,    k, out, i, n, all) {
        n = split("d_i8 d_u8 d_i16 d_u16 d_i32 d_u32 d_i64 d_u64 a_i8 a_u8 a_i16 a_u16 a_i32 a_u32 a_i64 a_u64 recs dp dq room", all, " ")
        out = first
        for (i = 1; i <= n; i++) if (all[i] in set) out = out (out == "" ? "" : ", ") all[i]
        return out
    }

    function program(at,    i, j, k, f, t, n, ks, all, lib, out, decl, order, tmp1, more, regs, st, ind) {
        split("", use); split("", chg); split("", onstack)
        chg["recs"] = chg["room"] = 1; split("", need); split("", wrote)
        body = ""
        if (kind == "c") {
            nfn = 1 + r(3)
            lib = "library fuzzlib\n\nfunctions\n"
            for (f = 1; f <= nfn; f++) {
                np[f] = r(4) ? r(9) : r(16)
                dots[f] = r(4) == 0
                if (dots[f] && np[f] == 0) np[f] = 1
                lib = lib "    public c cc_" f "("
                for (i = 1; i <= np[f]; i++) {
                    k = r(10)
                    t = k == 0 ? "*u8" : k == 1 ? "reads *u8" : k == 2 ? "callback" : pick(types)
                    ptype[f, i] = t
                    lib = lib (i > 1 ? ", " : "") "p" i ": " t
                }
                if (dots[f]) lib = lib ", ..."
                rtyp[f] = r(4) == 0 ? "" : r(8) == 0 ? "*u8" : pick(types)
                lib = lib ")" (rtyp[f] == "" ? "" : " returns " rtyp[f]) "\n"
            }
            printf "%s", lib > (top "/" at "/fuzzlib.j10")
            close(top "/" at "/fuzzlib.j10")
        }
        # The registers: rbx is an index, r12 a pointer, and the others any type
        n = split("r13 r14 r15 rbp rax rcx rdx rsi rdi r8 r9 r10 r11", all, " ")
        nreg = 0
        ptrkept = r(2)
        regs = "    regs  rbx ix : i64\n          r12 pt : *Rec\n          " (ptrkept ? "r13" : pick("rdi rsi rax r8 r9 r10")) " ptr : *u8\n"
        for (i = ptrkept ? 2 : 1; i <= n; i++) {
            if (kind == "math" && r(3) == 0) continue
            # The arguments on the stack go through r11
            if (kind == "c" && all[i] == "r11" && r(5)) continue
            nreg++
            rtype[nreg] = pick(types)
            rkept[nreg] = i <= 4
            rname[nreg] = all[i]
            regs = regs "          " all[i] " r_" nreg " : " rtype[nreg] "\n"
        }
        ks = 1 + r(kind == "c" ? 3 : 4)
        for (j = 1; j <= ks; j++) {
            ind = "        "
            k = kind == "c" ? r(6) : 5
            if (k == 0) { body = body ind "if ix > " r(9) " {\n"; ind = ind "    " }
            if (k == 1) { body = body ind "preserve " pick("rbx r12 rbx,r12") " {\n"; ind = ind "    " }
            if (kind == "c") c_call(ind); else math(ind)
            if (k < 2) body = body "        }\n"
        }
        out = "program fuzz\n" (kind == "c" ? "use fuzzlib\n" : "") "\nstruct  Rec { "
        # The fields in any order, so an item is of any size
        nt = split(types, order, " ")
        for (i = nt; i > 1; i--) { j = 1 + r(i); tmp1 = order[i]; order[i] = order[j]; order[j] = tmp1 }
        for (i = 1; i <= nt; i++) out = out (i > 1 ? ", " : "") "f_" order[i] ": " order[i]
        if (r(2)) out = out ", more: u8[" pick("2 2 2 1 5") "]"
        out = out " }\n\ndata    small : i32 = 1\n        dp : *Rec = 0\n        dq : *u8 = 0\n"
        for (i = 1; i <= nt; i++) {
            t = order[i]
            out = out "        d_" t " : " t " = " (1 + r(100)) "\n        a_" t " : " t "[4] = { 1, 2, 3, 4 }\n"
        }
        out = out "\nbuffers recs : Rec[4]\n        room : u8[64]\n\ntext    words = \"some words\"\n\nfunctions\n"
        if (kind == "c") out = out "    callback back()\n    callback other(rdi a: *u8)\n        returns rax n: i32\n"
        out = out "    work()\n        changes rax, rcx, rdx, rsi, rdi, r8-r11" (kind == "c" ? ", xmm0-xmm15" : "") "\n"
        more = join(chg, "")
        if (more != "") out = out "        changes " more "\n"
        for (i in chg) delete use[i]
        use["small"] = 1
        more = join(use, "small")
        out = out "        uses    " more "\n    start()\n\ncode\n"
        if (kind == "c") out = out "function back {\n}\n\nfunction other {\n    mov 1, n\n}\n\n"
        st = ""
        for (i = 1; i <= nt; i++) if (order[i] in onstack) st = st (st == "" ? "    stack " : "          ") "s_" order[i] " : " order[i] "\n"
        if (r(2)) st = st (st == "" ? "    stack " : "          ") "gap : u8[" (1 + r(40)) "]\n"
        out = out "function work {\n" regs st "\n    preserve rbx, rbp, r12-r15 {\n        mov 2, ix\n        lea recs[1], pt\n"
        if (ptrkept) out = out "        lea room, ptr\n"
        for (i = 1; i <= nreg; i++) if (rkept[i] || kind == "math") out = out "        mov " r(100) ", r_" i "\n"
        for (i = 1; i <= nt; i++) if (order[i] in onstack) out = out "        mov " r(100) ", s_" order[i] "\n"
        out = out body "    }\n}\n\nfunction start {\n    call work()\n    call exit(0)\n}\n"
        printf "%s", out > (top "/" at "/fuzz.j10")
        close(top "/" at "/fuzz.j10")
    }

    BEGIN {
        types = "i8 u8 i16 u16 i32 u32 i64 u64"
        state = (seed * 7919 + 1) % 2147483647
        for (i = 0; i < 20; i++) r(2)
        for (at = 0; at < count; at++) program(at)
    }
'

i=0
while [ "$i" -lt "$count" ]; do
    echo "$tmp/$i"
    i=$((i + 1))
done | xargs -n 1 -P "${JP10_JOBS:-4}" sh self/fuzz.sh --one > "$tmp/said"

echo "programs $count"
echo "accepted $(grep -c '^accepted' "$tmp/said")"
echo "refused $(grep -c '^refused' "$tmp/said")"
differs=$(grep -c '^differs' "$tmp/said")
echo "differs $differs"
sed -n 's/^refused //p' "$tmp/said" | sort | uniq -c | sort -rn | head -n "${FUZZ_WHY:-5}"
if [ "$differs" -ne 0 ]; then
    mkdir self/scratch/fuzz
    sed -n 's/^differs //p' "$tmp/said" | while IFS= read -r d; do
        cp -r "$d" self/scratch/fuzz/
    done
    echo "they are in self/scratch/fuzz"
    exit 1
fi
exit 0

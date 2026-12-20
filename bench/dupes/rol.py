#!/usr/bin/env python3
"""rol.py IN OUT - a copy of lib/hash.j10 whose rotates are rol.

JP10 has no rol, so hash.j10 turns a number X by A bits in four lines:
    mov X, t / shl A, X / shr 64-A, t / or t, X
This writes each as one asm block, rolq $A on X's register, so the two can
be timed against each other.  Every rotate must be found, and the count
must be the 16 of hash.j10, or nothing is written."""
import re, sys

src, dst = sys.argv[1], sys.argv[2]
lines = open(src).read().split("\n")
out, regs, n, i = [], {}, 0, 0
while i < len(lines):
    line = lines[i]
    if line.startswith("function "):
        regs = {}
    m = re.match(r"\s*(?:regs\s+)?(r\w+|e\w+)\s+(\w+)\s*:", line)
    if m:
        regs[m.group(2)] = m.group(1)
    m = re.match(r"(\s*)mov (\w+), (\w+)$", line)
    if m and i + 3 < len(lines):
        ind, x, t = m.groups()
        a = re.match(rf"\s*shl (\d+), {x}$", lines[i + 1])
        b = re.match(rf"\s*shr (\d+), {t}$", lines[i + 2])
        c = re.match(rf"\s*or {t}, {x}$", lines[i + 3])
        if a and b and c and int(a.group(1)) + int(b.group(1)) == 64:
            r = regs[x]
            out += [f"{ind}asm reads {r} returns {r} {{", f"{ind}    rolq ${a.group(1)}, %{r}", f"{ind}}}"]
            n += 1
            i += 4
            continue
    out.append(line)
    i += 1
if n != 16:
    sys.exit(f"rol.py: {n} rotates found in {src}, not 16")
open(dst, "w").write("\n".join(out))

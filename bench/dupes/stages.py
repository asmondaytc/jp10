#!/usr/bin/env python3
"""stages.py IN OUT - a copy of dupes.j10 that times its own stages.

Each mark(STAGE) adds the time since the last mark to that stage, read
with clock_gettime(CLOCK_MONOTONIC) in an asm block (JP10 declares no
clock).  At the end the totals go to standard error, in nanoseconds, as
one line: "stages walk=N sort=N group_sort=N group_sort_path=N hash=N
compare=N other=N report=N free=N".  Each change is an exact piece of
text, so a change to dupes.j10 that moves one stops this script instead of
timing the wrong thing.  The copy gives the same output as dupes.j10."""
import sys

src, dst = sys.argv[1], sys.argv[2]
text = open(src).read()

def change(old, new, count=1):
    global text
    n = text.count(old)
    if n != count:
        sys.exit(f"stages.py: expected {count} of {old!r} in {src}, found {n}")
    text = text.replace(old, new)

STAGES = ["walk", "sort", "group_sort", "group_sort_path", "hash", "compare",
          "other", "report", "free"]
# slots 0 and 1: the clock's answer; 2: the last mark; 3 on: the stages; 15: before the first
consts = "".join(f"        T_{s.upper()} = {i + 3}\n" for i, s in enumerate(STAGES))
change("const   HEAD       = 4096", "const   T_START = 15\n" + consts + "        HEAD       = 4096")
change("buffers ", "buffers timer : i64[16]\n        ", 1)
change("    narrow(rdi step: i64)\n", "    mark(rdi stage: i64)\n        changes timer\n    narrow(rdi step: i64)\n")
# the functions that mark, and those that call them, change timer
for fn in ("    narrow(rdi step: i64)\n", "    match_files()\n", "    sort_by_group()                    # group (none last), first name, state, path\n"):
    i = text.index(fn) + len(fn)
    j = text.index("\n    ", i)                     # the end of its declaration
    while text[j + 5] == " ":                       # continuation lines
        j = text.index("\n    ", j + 1)
    text = text[:j] + "\n        changes timer" + text[j:]

change("function narrow {", """function mark {
    regs  r8  s   : i64
          r9  now : i64
    preserve rax, rcx, rdx, rsi, rdi, r8, r9, r11 {
        mov stage, s
        asm changes rax, rcx, rdx, rsi, rdi, r11, timer {
            movl $228, %eax
            movl $1, %edi
            leaq timer(%rip), %rsi
            syscall
        }
        mov timer[0], now
        imul 1000000000, now
        add timer[1], now
        mov now, timer[1]
        sub timer[2], now
        add now, timer[s]
        mov timer[1], now
        mov now, timer[2]
    }
}

function narrow {""")
# start: before walking, after it, the report, the freeing
change("    mov roots, list\n    mov 0, i\n    loop {\n        cmp nroots, i",
       "    call mark(T_START)\n    mov roots, list\n    mov 0, i\n    loop {\n        cmp nroots, i")
change("    call match_files()\n    call report()\n", "    call mark(T_WALK)\n    call match_files()\n    call report()\n    call mark(T_REPORT)\n")
change("    call print_end()\n\n    # every piece", "    call print_end()\n    call mark(T_REPORT)\n\n    # every piece")
stages_print = "    call mark(T_FREE)\n    call eprint(\"stages" + "".join(
    f" {s}=\", timer[T_{s.upper()}], \"" for s in STAGES) + "\\n\")\n"
change("    if errors != 0 { call exit(1) }\n    call exit(0)\n}", stages_print + "    if errors != 0 { call exit(1) }\n    call exit(0)\n}")
# narrow: the sort, then hashing or comparing
change("        call sort_by_key()\n        mov 0, i\n", "        call sort_by_key()\n        call mark(T_SORT)\n        mov 0, i\n")
change("        call report_errors()\n    }\n}", """        if which = BY_WHOLE { call mark(T_COMPARE) } else { call mark(T_HASH) }
        call report_errors()
        call mark(T_OTHER)
    }
}""")
# match_files
change("        # 1. hard links: the same file under several names is one file\n        call sort_by_inode()\n",
       "        call mark(T_OTHER)\n        # 1. hard links: the same file under several names is one file\n        call sort_by_inode()\n        call mark(T_SORT)\n")
change("        # 2. sizes, 3. the first", "        call mark(T_OTHER)\n        # 2. sizes, 3. the first")
change("        # before it: nasmkit moved onto it, and lost the link (dupes a a b,\n        # with b a hard link of a).\n        call sort_by_inode()\n",
       "        # before it: nasmkit moved onto it, and lost the link (dupes a a b,\n        # with b a hard link of a).\n        call sort_by_inode()\n        call mark(T_SORT)\n")
change("        call sort_by_group()\n        mov groups, g\n", "        call mark(T_OTHER)\n        call sort_by_group()\n        call mark(T_GROUP_SORT)\n        mov groups, g\n")
change("        call sort_groups()\n    }\n}", "        call mark(T_OTHER)\n        call sort_groups()\n        call mark(T_SORT)\n    }\n}")
# sort_by_group: its pass over the paths on its own
change("function sort_by_group {\n    call by_field(offsetof(File, path), SORT_TEXT)\n",
       "function sort_by_group {\n    call by_field(offsetof(File, path), SORT_TEXT)\n    call mark(T_GROUP_SORT_PATH)\n")
open(dst, "w").write(text)

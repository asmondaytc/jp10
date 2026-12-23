#!/bin/sh
# stages.sh - a copy of tests/dupes.j10 that times its own stages
#
#   sh bench/dupes/stages.sh < tests/dupes.j10 > stages.j10
#
# Each mark(STAGE) adds the time since the last mark to that stage, read
# with clock_gettime(CLOCK_MONOTONIC) in an asm block (JP10 declared no
# clock then).  At the end the totals go to standard error, in nanoseconds, as
# one line: "stages walk=N sort=N group_sort=N hash=N compare=N other=N
# report=N free=N".  The marks go around the calls that sort, match and
# report; if dupes.j10 has changed so that a stage gets none, this says so
# and ends with status 1, instead of timing the wrong thing.  The copy
# prints what dupes.j10 prints.
exec awk '
BEGIN {
    n = split("walk sort group_sort hash compare other report free", stage)
    for (i = 1; i <= n; i++) { slot[stage[i]] = i + 2; names[i] = stage[i] }
    slot["start"] = 15                  # the time before the first stage
}
function mark(what) { print "    call mark(T_" toupper(what) ")"; marked[what]++ }
# slots 0 and 1: the clock; 2: the last mark; 3 on: the stages
/^const / { sub(/^const  /, "       "); print "const   T_START = 15"
            for (i = 1; i <= n; i++) print "        T_" toupper(names[i]) " = " slot[names[i]] }
/^buffers / { sub(/^buffers/, "       "); print "buffers timer : i64[16]" }
/^functions/ { print; declaring = 1; print "    mark(rdi stage: i64)"; print "        changes timer"; next }
/^code/ { declaring = 0; coding = 1 }
# those that mark, and those that call them, change timer
declaring && lists && !/^        / { print "        changes timer"; lists = 0 }
declaring && /^    (narrow|match_files)\(/ { lists = 1; declared++ }
/^function / { fn = $2 }
!coding { print; next }
/^function narrow / {
    print "function mark {"
    print "    regs  r8  s   : i64"
    print "          r9  now : i64"
    print "    preserve rax, rcx, rdx, rsi, rdi, r8, r9, r11 {"
    print "        mov stage, s"
    print "        asm changes rax, rcx, rdx, rsi, rdi, r11, timer {"
    print "            movl $228, %eax"
    print "            movl $1, %edi"
    print "            leaq timer(%rip), %rsi"
    print "            syscall"
    print "        }"
    print "        mov timer[0], now"
    print "        imul 1000000000, now"
    print "        add timer[1], now"
    print "        mov now, timer[1]"
    print "        sub timer[2], now"
    print "        add now, timer[s]"
    print "        mov timer[1], now"
    print "        mov now, timer[2]"
    print "    }"
    print "}"
    print ""
}
(fn == "narrow" || fn == "match_files") && /^ *call sort_/ {
    mark("other"); print; mark(/sort_by_group/ ? "group_sort" : "sort"); next
}
fn == "narrow" && /^ *call report_errors\(/ {
    print "    if which = BY_WHOLE { call mark(T_COMPARE) } else { call mark(T_HASH) }"
    marked["compare"]++; marked["hash"]++
}
fn == "start" && /^ *call scan_root\(/ { scans = 1 }
fn == "start" && /^    loop / && !begun { begun = 1; mark("start") }     # over the folders named
fn == "start" && /^ *call match_files\(/ { mark("walk"); print; mark("other"); next }
fn == "start" && /^ *call print_end\(/ { print; mark("report"); next }
fn == "start" && /^    if errors != 0/ {
    mark("free")
    line = "    call eprint(\"stages"
    for (i = 1; i <= n; i++) line = line " " names[i] "=\", timer[T_" toupper(names[i]) "], \""
    print line "\\n\")"
}
{ print }
END {
    marked["start"] += 0
    for (s in slot) if (!marked[s]) { print "stages.sh: dupes.j10 has no place for the stage " s > "/dev/stderr"; bad = 1 }
    if (declared != 2 || !scans) { print "stages.sh: narrow, match_files or scan_root is not where it was" > "/dev/stderr"; bad = 1 }
    exit bad
}'

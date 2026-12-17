# Stop on the write line of hello.j10, step over it with next,
# and show where gdb is: it should be the exit line.
set pagination off
break hello.j10:8
run
next
bt
info source

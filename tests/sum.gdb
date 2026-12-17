# Stop on the first line of sum's loop, step through it with next,
# and see that the jump at the bottom goes back to the first line.
set pagination off
break sum.j10:15
run
next
next
next
next
print $r12

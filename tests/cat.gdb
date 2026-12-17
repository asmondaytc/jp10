# Step through cat copying its own source: through start's lines, into
# copy with step, through copy's first lines, and back out with finish.
set pagination off
break start
run tests/cat.j10 > /dev/null
next
next
next
next
next
next
next
step
bt
next
next
next
next
finish
next
next

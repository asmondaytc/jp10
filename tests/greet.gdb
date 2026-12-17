# Step from start into print_text, in the print library, and back.
set pagination off
break start
run > /dev/null
next
step
bt
next
finish

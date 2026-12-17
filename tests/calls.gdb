# Stop inside fact when n is 17, three calls deep from fact(20), and show
# the call stack: every call back to start, on the right source lines.
set pagination off
break calls.j10:31 if $rdi == 17
run
bt

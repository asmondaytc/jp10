# Stop in the stock library, called from the program in its folder.
set pagination off
break stock_add
run > /dev/null
bt
next
info source

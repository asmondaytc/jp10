# What the fields of one line of jp10 instructions have to do with each other, where
# no program can show it, for tests/instrcheck.sh:
#
#   jp10 instructions | awk -f rows.awk     prints what is wrong, if anything
BEGIN { FS = "\t" }
$1 != "instruction" { next }
{ decimal = $3 == "decimal" || $3 == "convert" }
# jumps are named when the flags are set, and only then
($10 == "set") != ($11 != "-") || ($10 == "set") != ($12 != "-") { print $2 ": its flags are " $10 ", and its jumps " $11 " and " $12 }
# only those that work on decimals and nothing else have a size of one
($9 != 0) != decimal || ($8 != 0 && !decimal) { print $2 " is of the kind " $3 ", with the decimals " $8 " and " $9 }
# a decimal has no other sign
decimal && ($6 != "any" || $11 != $12) { print $2 " is for decimals, with " $6 ", " $11 " and " $12 }
# those that take numbers of any kind say so
($3 == "move" || $3 == "address") && $6 != "any" { print $2 " is " $6 }

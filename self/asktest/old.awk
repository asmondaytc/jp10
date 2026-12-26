# old.awk - a file as it was before ask: every ask is a call again, and the asks lines
# and each _ are gone.  As in tests/askcheck.sh.  jp10 upgrade then has all to do.
/^ *#/ { print; next }
/^        asks  / { next }
/^ *asm .*{$/ { print; if ($0 !~ /}/) block = 1; next }
block { print; if ($0 ~ /^ *}/) block = 0; next }
{
    gsub(/mov ask exit_group\(/, "call exit_group(")
    # mov ask f(...), _  is  call f(...)
    while (match($0, /mov ask [a-z_0-9]+\(/)) {
        at = RSTART; i = RSTART + RLENGTH; depth = 1; text = 0
        while (depth > 0 && i <= length($0)) {
            c = substr($0, i, 1)
            if (text) { if (c == "\\") i++; else if (c == "\"") text = 0 }
            else if (c == "\"") text = 1
            else if (c == "(") depth++
            else if (c == ")") depth--
            i++
        }
        rest = substr($0, i)
        if (rest ~ /^, _( |$)/)
            $0 = substr($0, 1, at - 1) "call " substr($0, at + 8, i - at - 8) substr(rest, 4)
        else
            $0 = substr($0, 1, at - 1) "mov " substr($0, at + 8)
    }
    while (match($0, /return ask [a-z_0-9]+\(/)) $0 = substr($0, 1, RSTART + 6) substr($0, RSTART + 11)
    while (match($0, /(if|=|<|>|&&|\|\||\() ?ask [a-z_0-9]+\(/)) {
        word = substr($0, RSTART, RLENGTH)
        sub(/ask /, "", word)
        $0 = substr($0, 1, RSTART - 1) word substr($0, RSTART + RLENGTH)
    }
    while (match($0, /(^|[ {])ask [a-z_0-9]+\(/)) {
        k = substr($0, RSTART, 1) == "a" ? RSTART : RSTART + 1
        $0 = substr($0, 1, k - 1) "call " substr($0, k + 4)
    }
    print
}

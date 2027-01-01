# CIRCLES circles of MANY functions each, which list rdx without need:
#   awk -v circles=CIRCLES -v many=MANY -f circles.awk
BEGIN {
    print "program circles\n\nfunctions\n    start()"
    for (c = 1; c <= circles; c++)
        for (i = 1; i <= many; i++) print "    " name(c, i) "(rdi left: i64)\n        changes rdi, rdx"
    print "\ncode\nfunction start {"
    for (c = 1; c <= circles; c++) print "    call " name(c, 1) "(5)"
    print "    call exit(0)\n}"
    for (c = 1; c <= circles; c++)
        for (i = 1; i <= many; i++)
            print "function " name(c, i) " {\n    dec left\n    if left > 0 { call " name(c, i % many + 1) "(left) }\n}"
}
function name(c, i) { return substr("abcdefgh", c, 1) i }

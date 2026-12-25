# self/asktest/toask.awk - a program with ask in the place of call, for self/ktest.sh.
#
#   awk -v SYS=lib/syscalls.j10 -v EXIT=1 -f self/asktest/toask.awk FILE.j10
#
# call, mov and return of a system call get ask, but for what stands in a text or a
# comment.  EXIT=0 leaves exit, as in a library or a program that uses C.
BEGIN { while ((getline l < SYS) > 0) if (split(l, w, /[ (]+/) > 2 && w[1] == "syscall") sys[w[3]] = 1; if (!EXIT) delete sys["exit"] }
function code(s,   out, m, nm) {
    out = ""
    while (match(s, /(^|[^A-Za-z0-9_])(call|mov|return) +[a-z_0-9]+\(/)) {
        m = substr(s, RSTART, RLENGTH); nm = m; sub(/\($/, "", nm); sub(/^.* /, "", nm)
        if (nm in sys) { if (m ~ /call +/) sub(/call +/, "ask ", m); else sub(/ +[a-z_0-9]+\($/, " ask " nm "(", m) }
        out = out substr(s, 1, RSTART - 1) m; s = substr(s, RSTART + RLENGTH)
    }
    return out s
}
{ line = $0; out = ""
  while (length(line)) {
      if (match(line, /["#']/)) {
          at = RSTART; out = out code(substr(line, 1, at - 1)); c = substr(line, at, 1); line = substr(line, at)
          if (c == "#") { out = out line; break }
          i = 2; while (i <= length(line) && substr(line, i, 1) != c) { if (substr(line, i, 1) == "\\") i++; i++ }
          out = out substr(line, 1, i); line = substr(line, i + 1)
      } else { out = out code(line); line = "" } }
  print out }

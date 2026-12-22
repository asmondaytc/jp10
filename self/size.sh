#!/bin/sh
# self/size.sh - lines, words and characters of a parser, comments left out.
#
#   sh self/size.sh
#   sh self/size.sh self/parse.j10 self/cparse/parse.c
#   sh self/size.sh 06b5911:self/parse.j10 6a038b2:self/parse.j10 self/cparse/parse.c
#
# One method for a .j10 file and a .c file.  A comment is removed, and a
# blank line that remains is dropped.  Each line that remains keeps its
# indentation, and the count of characters includes one newline after it.
# A word is text separated by spaces.  An argument REV:PATH is that file
# as the commit REV stored it.  With no arguments, the current parser and
# the C parser are measured.

cd "$(dirname "$0")/.." || exit 2

if [ "$#" -eq 0 ]; then
    set -- self/parse.j10 self/cparse/parse.c
fi

python3 - "$@" << 'PY'
import pathlib, re, subprocess, sys

def strip_j(text):
    out = []
    for line in text.splitlines(True):
        s = line
        i = 0
        quote = False
        esc = False
        cut = None
        while i < len(s):
            c = s[i]
            if quote:
                if esc:
                    esc = False
                elif c == "\\":
                    esc = True
                elif c == '"':
                    quote = False
            else:
                if c == '"':
                    quote = True
                elif c == "#":
                    cut = i
                    break
            i += 1
        if cut is not None:
            s = s[:cut]
            if not s.endswith("\n"):
                s = s.rstrip(" \t") + ("\n" if line.endswith("\n") else "")
        out.append(s)
    return "".join(out)

def strip_c(text):
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    text = re.sub(r"//.*?$", "", text, flags=re.M)
    return text

def load(spec):
    if ":" in spec and not spec.startswith("/"):
        rev, path = spec.split(":", 1)
        data = subprocess.check_output(["git", "show", spec])
        return spec, data.decode("utf-8"), path
    text = pathlib.Path(spec).read_text()
    return spec, text, spec

def stats(text):
    lines = [ln.rstrip("\n") for ln in text.splitlines() if ln.strip()]
    blob = "\n".join(lines) + ("\n" if lines else "")
    return len(lines), len(blob.split()), len(blob)

for spec in sys.argv[1:]:
    label, text, path = load(spec)
    if path.endswith(".c"):
        text = strip_c(text)
    else:
        text = strip_j(text)
    lines, words, chars = stats(text)
    print(f"{label}  lines {lines}  words {words}  chars {chars}")
PY

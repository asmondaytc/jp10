#!/usr/bin/env python3
"""bench/dupes/fstat.py - what hash_file's two fstat calls cost in dupes

  python3 bench/dupes/fstat.py [--quick]

hash_file opens a file with file_open, which calls fstat to note its size,
times and link count, and checks them again with file_same, a second
fstat, before it closes it: FILE_CHANGED if the file changed while it was
read.  This builds, in bench/dupes/build/fstat, a copy of jp10 whose
lib/hash.j10 also has hash_file_quick, the same with a plain open and no
fstat, and three copies of dupes, each built with that jp10:

  now     as tests/dupes.j10: both fstat calls for every file hashed
  heads   no fstat for the first 4096 bytes, which always take one read;
          both still for the whole files
  none    no fstat at all

Each must print what dupes prints.  The data is run.py's, made by it if it
is not in /dev/shm.  Nothing in lib/ or tests/ is changed.  Results:
bench/dupes/FSTAT.md."""
import os, shutil, statistics, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import run                                          # its paths, measure and data

QUICK = "--quick" in sys.argv
REPS = 3 if QUICK else 10
F = os.path.join(run.BUILD, "fstat")

QUICK_FN = '''
# hash_file without file_open's fstat and file_same's: for bench/dupes/fstat.py
function hash_file_quick {
    stack outp : *u64
    regs  rbx fd   : i32
          r12 left : i64
          r13 ask  : i64
          r14 got  : i64
          rax v    : u64
          rdx hp   : *Hash
          rsi q    : *u8
          r8  op   : *u64

    preserve rbx, r12-r14 {
        mov out, outp
        mov limit, left
        mov open(path, O_RDONLY), fd
        cmp 0, fd
        jge {                          # opened: skip
            mov fd, status
            return
        }
        lea state, hp
        call hash_start(hp)
        loop {
            mov CHUNK, ask
            if left >= 0 && left < ask { mov left, ask }
            cmp 0, ask
            je break                   # as many as were wanted
            lea chunk, q
            mov file_read_full(fd, q, ask), got
            cmp 0, got
            jge {                      # read: skip
                call close(fd)
                mov got, status
                return
            }
            lea state, hp
            lea chunk, q
            call hash_add(hp, q, got)
            if left >= 0 { sub got, left }
            cmp ask, got
            jl break                   # the end of the file
        }
        call close(fd)
        lea state, hp
        mov hash_end(hp), v
        mov outp, op
        mov v, op[0]
        mov 0, status
    }
}
'''
QUICK_DECL = '''    public hash_file_quick(rdi path: reads *u8, rsi limit: i64, rdx out: *u64)
        returns rax status: i64
        changes rcx, rdx, rsi, rdi, r8-r11
        changes chunk, state
'''

def change(text, old, new):
    if text.count(old) != 1:
        sys.exit(f"fstat.py: expected one {old!r}")
    return text.replace(old, new)

def build():
    shutil.rmtree(F, ignore_errors=True)
    os.makedirs(os.path.join(F, "lib"))
    for f in os.listdir(os.path.join(run.ROOT, "src")):
        shutil.copy(os.path.join(run.ROOT, "src", f), F)
    for f in os.listdir(os.path.join(run.ROOT, "lib")):
        shutil.copy(os.path.join(run.ROOT, "lib", f), os.path.join(F, "lib"))
    h = os.path.join(F, "lib", "hash.j10")
    t = open(h).read()
    t = change(t, "\n    # ---- the library's own ----\n", "\n" + QUICK_DECL + "\n    # ---- the library's own ----\n")
    open(h, "w").write(t + QUICK_FN)
    sources = [os.path.join(F, f) for f in os.listdir(F) if f.endswith(".c")]
    run.sh("gcc", "-std=c99", "-O1", f'-DJP10_SYSCALLS="{F}/lib/syscalls.j10"', "-o", os.path.join(F, "jp10"), *sources)
    d = open(os.path.join(run.ROOT, "tests", "dupes.j10")).read()
    head = "mov hash_file(f.path, HEAD, hp), s"
    whole = "mov hash_file(f.path, -1, hp), s"
    variants = {"now": d,
                "heads": change(d, head, head.replace("hash_file", "hash_file_quick")),
                "none": change(change(d, head, head.replace("hash_file", "hash_file_quick")),
                               whole, whole.replace("hash_file", "hash_file_quick"))}
    for name, text in variants.items():
        os.makedirs(os.path.join(F, name))
        src = os.path.join(F, name, "dupes.j10")
        open(src, "w").write(text)
        run.sh(os.path.join(F, "jp10"), "build", src)
        run.sh(run.PY, os.path.join(HERE, "stages.py"), src, os.path.join(F, name, "stages.j10"))
        run.sh(os.path.join(F, "jp10"), "build", os.path.join(F, name, "stages.j10"))

def main():
    print("building ...")
    run.build()
    build()
    if not os.path.isdir(os.path.join(run.DATA, "mixed")):
        print("making the data ...")
        run.sh(run.PY, os.path.join(HERE, "gen_data.py"), run.DATA)
    names = ("now", "heads", "none")
    L = ["# hash_file's two fstat calls in dupes", "",
         "Written by bench/dupes/fstat.py" + (" --quick" if QUICK else "") + f"; median of {REPS} runs after one "
         "warm-up, data in /dev/shm. now: both fstat calls for every file hashed, as dupes is. heads: none for "
         "the first 4096 bytes, which always take one read. none: no fstat at all. The hashing column is the "
         "stage time from a copy that times its stages (stages.py).", "",
         "| Data | now | heads | none | hashing: now | heads | none |", "|---|---|---|---|---|---|---|"]
    for ds in run.SETS[1:]:
        d = os.path.join(run.DATA, ds)
        ref = None
        wall, hashing = {}, {}
        for name in names:
            exe = os.path.join(F, name, "dupes")
            r = run.run_once([exe, "-p", d])
            got = open(run.OUTF, "rb").read()
            if ref is None:
                ref = got
            elif got != ref:
                sys.exit(f"fstat.py: {name} on {ds} printed something else")
            print(f"  {ds:5}  {name}")
            wall[name] = run.measure([exe, "-p", d], REPS)["wall"]
            v = run.measure([os.path.join(F, name, "stages"), "-p", d], REPS)
            hashing[name] = statistics.median(
                int(dict(x.split("=") for x in r["err"].split("stages ", 1)[1].split())["hash"]) for r in v["runs"]) / 1e9
        L.append(f"| {ds} | " + " | ".join(run.ms(wall[n]) for n in names) + " | "
                 + " | ".join(run.ms(hashing[n]) for n in names) + " |")
    text = "\n".join(L) + "\n"
    open(os.path.join(HERE, "FSTAT.md"), "w").write(text)
    print()
    print(text)
    for f in (run.OUTF, run.STATS, run.STATS + ".err"):
        if os.path.exists(f):
            os.unlink(f)

if __name__ == "__main__":
    main()

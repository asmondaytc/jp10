#!/usr/bin/env python3
"""bench/dupes/run.py - dupes in JP10, nasmkit, C++ and Python, one thread each

  python3 bench/dupes/run.py [--quick] [--keep-data]

A copy of nasmkit's benchmark (bench/run.py there; gen_data.py,
cpp/dupes.cpp, cpp/hashspeed.cpp and python/dupes.py are its files, as
they are), with JP10 added and SHA-256 left out, since JP10's dupes has
none.  Python hashes with hashlib's SHA-256, which is C code: its xxh64 in
plain Python takes minutes.  nasmkit's dupes is found as the tests find it:
NASMKIT_DUPES, else dupes in PATH.

It builds everything, makes the data in /dev/shm (2.4 GB, so the disk is
not measured; removed afterwards), checks that every program prints
exactly the same, then measures each with bench/measure (the kernel's own
accounting, from a launcher with no C library, so its own memory does not
count).  The tables give the median of the runs after one warm-up run.

Then for JP10 alone:
  where dupes spends its time  a copy that times its own stages (stages.py)
  shifts against rol           a copy of jp10 whose lib/hash.j10 rotates
                               with rol (rol.py), in dupes and on 1 GiB in
                               memory (hashspeed.j10)
Results: bench/dupes/RESULTS.md.  Run it with nothing else running."""
import os, re, shutil, statistics, subprocess, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
BUILD = os.path.join(HERE, "build")
JP10 = os.path.join(ROOT, "jp10")
DATA = "/dev/shm/jp10-bench"
OUTF = "/dev/shm/jp10-bench-out"
STATS = "/dev/shm/jp10-bench-stats"
QUICK = "--quick" in sys.argv
REPS = {"empty": 30 if QUICK else 200, "small": 3 if QUICK else 10,
        "mixed": 3 if QUICK else 10, "large": 2 if QUICK else 5}
SETS = ("empty", "small", "mixed", "large")
DESCR = {"empty": "an empty folder: starting up and exiting",
         "small": "40,000 files of 0-8 KiB: the cost per file",
         "mixed": "8,000 files, about 690 MiB, sizes as found on a real disk",
         "large": "24 files of 64 MiB, all hashed in full: throughput"}

def sh(*cmd, **kw):
    return subprocess.run(cmd, check=True, capture_output=True, text=True, **kw).stdout

def b(*p):
    return os.path.join(BUILD, *p)

# ---- building ---------------------------------------------------------------------
NK = os.environ.get("NASMKIT_DUPES") or shutil.which("dupes")
PY = shutil.which("python3")

def build():
    shutil.rmtree(BUILD, ignore_errors=True)
    os.makedirs(b("stages"))
    sh("make", "-s", "-C", ROOT, "jp10")
    sh("gcc", "-O2", "-static", "-nostdlib", "-fno-stack-protector", "-o", b("measure"),
       os.path.join(ROOT, "bench", "measure.c"))
    # JP10: dupes, its copy that times its stages, and hashspeed
    shutil.copy(os.path.join(ROOT, "tests", "dupes.j10"), b("dupes.j10"))
    sh(JP10, "build", b("dupes.j10"))
    sh(PY, os.path.join(HERE, "stages.py"), b("dupes.j10"), b("stages", "dupes.j10"))
    sh(JP10, "build", b("stages", "dupes.j10"))
    shutil.copy(os.path.join(HERE, "hashspeed.j10"), b("hashspeed.j10"))
    sh(JP10, "build", b("hashspeed.j10"))
    # the same three with a jp10 whose lib/hash.j10 rotates with rol
    r = b("rol")
    os.makedirs(os.path.join(r, "lib"))
    os.makedirs(os.path.join(r, "stages"))
    for f in os.listdir(os.path.join(ROOT, "src")):
        shutil.copy(os.path.join(ROOT, "src", f), r)
    for f in os.listdir(os.path.join(ROOT, "lib")):
        shutil.copy(os.path.join(ROOT, "lib", f), os.path.join(r, "lib"))
    sh(PY, os.path.join(HERE, "rol.py"), os.path.join(ROOT, "lib", "hash.j10"), os.path.join(r, "lib", "hash.j10"))
    sources = [os.path.join(r, f) for f in os.listdir(r) if f.endswith(".c")]
    sh("gcc", "-std=c99", "-O1", f'-DJP10_SYSCALLS="{r}/lib/syscalls.j10"', "-o", os.path.join(r, "jp10"), *sources)
    for f in ("dupes.j10", "hashspeed.j10"):
        shutil.copy(b(f), r)
        sh(os.path.join(r, "jp10"), "build", os.path.join(r, f))
    shutil.copy(b("stages", "dupes.j10"), os.path.join(r, "stages"))
    sh(os.path.join(r, "jp10"), "build", os.path.join(r, "stages", "dupes.j10"))
    # C++, as nasmkit's benchmark builds it
    for f in ("dupes", "hashspeed"):
        sh("g++", "-O2", "-std=c++20", "-o", b(f + "_cpp"), os.path.join(HERE, "cpp", f + ".cpp"), "-lcrypto")

DUPES = [   # name, command for a folder
    ("JP10",                lambda d: [b("dupes"), "-j", "1", "-p", d]),
    ("nasmkit, 1 thread",   lambda d: [NK, "-j", "1", "-p", d]),
    ("C++ -O2",             lambda d: [b("dupes_cpp"), "--hash", "xxh64", "-p", d]),
    ("Python (hashlib SHA-256)", lambda d: [PY, os.path.join(HERE, "python", "dupes.py"), "-p", d]),
    ("nasmkit, all threads", lambda d: [NK, "-p", d]),
    ("JP10 with rol",       lambda d: [b("rol", "dupes"), "-j", "1", "-p", d]),
]
ONE = 4     # the first four: one thread each; the rest are extra columns

# ---- measuring ----------------------------------------------------------------------
def run_once(argv):
    subprocess.run([b("measure"), STATS, OUTF, *argv], check=True)
    wall, user, sys_, rss, flt, code = map(int, open(STATS).read().split())
    return {"wall": wall / 1e9, "user": user / 1e6, "sys": sys_ / 1e6, "rss": rss,
            "flt": flt, "exit": code, "err": open(STATS + ".err").read()}

def measure(argv, reps):
    run_once(argv)                                  # warm-up
    runs = [run_once(argv) for _ in range(reps)]
    med = lambda k: statistics.median(r[k] for r in runs)
    return {"wall": med("wall"), "lo": min(r["wall"] for r in runs), "hi": max(r["wall"] for r in runs),
            "user": med("user"), "sys": med("sys"), "rss": med("rss"), "flt": med("flt"),
            "exit": runs[-1]["exit"], "runs": runs}

def ms(s):
    return f"{s * 1e3:.2f} ms" if s < 1 else f"{s:.2f} s"

def mib(kib):
    return "under 0.3 MiB" if kib == 0 else f"{kib / 1024:.1f} MiB"

# ---- sizes and lines -------------------------------------------------------------------
def stripped(exe):
    tmp = b("stripped")
    shutil.copy(exe, tmp)
    sh("strip", "-s", tmp)
    return os.path.getsize(tmp)

def with_libs(exe):
    total = os.path.getsize(exe)
    out = subprocess.run(["ldd", exe], capture_output=True, text=True).stdout
    for line in out.splitlines():
        parts = line.split("=>")
        p = parts[1].split()[0] if len(parts) > 1 and "/" in parts[1] else line.split()[0] if line.strip().startswith("/") else None
        if p:
            total += os.path.getsize(os.path.realpath(p))
    return total

def code_lines(paths, comment):
    """lines that hold code: not blank, not only a comment"""
    n = total = 0
    for p in paths:
        for line in open(p, errors="replace"):
            total += 1
            s = line.strip()
            if s and not s.startswith(comment):
                n += 1
    return n, total

def jp10_libs():
    """the libraries dupes.j10 uses, from its use lines"""
    names = re.findall(r"^use (\w+)", open(os.path.join(ROOT, "tests", "dupes.j10")).read(), re.M)
    return [os.path.join(ROOT, "lib", n + ".j10") for n in names]

def nasmkit_sources():
    """apps/dupes in nasmkit's tree, and the library files it includes"""
    app = os.path.dirname(os.path.dirname(os.path.realpath(NK)))
    root = os.path.dirname(os.path.dirname(app))
    if not os.path.isdir(os.path.join(app, "src")):
        return None, None
    own = [os.path.join(app, d, f) for d in ("src", "include") for f in sorted(os.listdir(os.path.join(app, d)))]
    incs = set()
    for p in own:
        incs |= set(re.findall(r'^%include "(\w+)\.inc"', open(p).read(), re.M))
    lib = []
    for name in sorted(incs - {"dupes"}):
        for f in (os.path.join(root, "include", name + ".inc"), os.path.join(root, "lib", name + ".asm")):
            if os.path.exists(f):
                lib.append(f)
    return own, lib

# ---- the run -----------------------------------------------------------------------
def main():
    if not NK:
        sys.exit("run.py: nasmkit's dupes is needed: set NASMKIT_DUPES, or put dupes in PATH")
    t_start = time.time()
    print("building ...")
    build()
    if not os.path.isdir(os.path.join(DATA, "mixed")):
        print("making the data ...")
        sh(PY, os.path.join(HERE, "gen_data.py"), DATA)
    L = []
    cpu = next(l.split(":", 1)[1].strip() for l in open("/proc/cpuinfo") if l.startswith("model name"))
    gcc = sh("g++", "--version").splitlines()[0]
    jv = sh(JP10, "--version").strip()
    L += ["# dupes: JP10, nasmkit, C++ and Python", "",
          f"{cpu}, Linux {os.uname().release}; {jv}; {gcc}; Python {sys.version.split()[0]}. "
          f"Written by bench/dupes/run.py{' --quick' if QUICK else ''}.", "",
          "Data in /dev/shm (memory), so the disk is not measured. Each program was checked to print exactly "
          "what JP10's dupes prints before it was timed. Median of the measured runs after one warm-up run; "
          "the range is the fastest and slowest. Peak memory is the kernel's (wait4), counted in steps of "
          "64 pages, so a very small program shows as under 0.3 MiB. One thread each; nasmkit on all its "
          f"threads ({os.cpu_count()} here) and JP10 with rol are extra columns. Python hashes with hashlib's "
          "SHA-256 (C code), as nasmkit's benchmark does: xxh64 in plain Python takes minutes.", ""]

    print("checking that every program agrees ...")
    groups = {}
    for ds in SETS[1:]:
        ref = None
        for name, cmd in DUPES:
            r = run_once(cmd(os.path.join(DATA, ds)))
            got = open(OUTF, "rb").read()
            if r["exit"] != 0:
                sys.exit(f"run.py: {name} on {ds} exited with {r['exit']}: {r['err']}")
            if ref is None:
                ref = got
            elif got != ref:
                sys.exit(f"run.py: {name} on {ds} printed something else than JP10")
        groups[ds] = ref.count(b"\n")
    # the stage copies print the same too
    for ds in SETS[1:]:
        for exe in (b("stages", "dupes"), b("rol", "stages", "dupes")):
            run_once([exe, "-p", os.path.join(DATA, ds)])
            if open(OUTF, "rb").read().count(b"\n") != groups[ds]:
                sys.exit(f"run.py: {exe} on {ds} printed something else")

    res = {}
    L += ["## The duplicate finder", ""]
    for ds in SETS:
        res[ds] = {}
        g = f" ({groups[ds]} lines of output)" if ds in groups else ""
        L += [f"### {ds}: {DESCR[ds]}{g}", "",
              "| Program | Wall time | vs JP10 | User CPU | System CPU | Peak memory | Page faults |",
              "|---|---|---|---|---|---|---|"]
        for name, cmd in DUPES:
            print(f"  {ds:5}  {name}")
            v = res[ds][name] = measure(cmd(os.path.join(DATA, ds)), REPS[ds])
            base = res[ds]["JP10"]["wall"]
            L.append(f"| {name} | {ms(v['wall'])} ({ms(v['lo'])}-{ms(v['hi'])}) | {v['wall'] / base:.2f}x | "
                     f"{ms(v['user'])} | {ms(v['sys'])} | {mib(v['rss'])} | {int(v['flt'])} |")
        L.append("")
    L += ["Start-up is the empty folder: everything a run costs before it has a file to look at.", ""]

    # where JP10's dupes spends its time
    print("  stages ...")
    names = ["walk", "sort", "group_sort_path", "group_sort", "hash", "compare", "other", "report", "free"]
    label = {"walk": "walking the folders (getdents64, newfstatat)",
             "sort": "sorting: by inode twice, by key three times, the groups",
             "group_sort_path": "sort_by_group: its pass over the paths",
             "group_sort": "sort_by_group: its other three passes",
             "hash": "hashing: the first 4096 bytes, then whole files",
             "compare": "comparing byte by byte",
             "other": "the rest of matching: links, runs, groups",
             "report": "the report: printing", "free": "giving the memory back"}
    L += ["## Where JP10's dupes spends its time", "",
          "A copy of dupes.j10 that reads the clock between its stages (bench/dupes/stages.py) and prints the "
          f"same; median of {REPS['small']} runs for each stage. Sorting by group is split in two to show the "
          "pass over the paths, which takes every file, also the ones in no group.", "",
          "| Stage | small | mixed | large |", "|---|---|---|---|"]
    st = {}
    for ds in SETS[1:]:
        v = measure([b("stages", "dupes"), "-p", os.path.join(DATA, ds)], REPS["small"])
        per = {k: [] for k in names}
        for r in v["runs"]:
            m = dict(x.split("=") for x in r["err"].split("stages ", 1)[1].split())
            for k in names:
                per[k].append(int(m[k]))
        st[ds] = {k: statistics.median(per[k]) / 1e9 for k in names}
        st[ds]["_wall"] = v["wall"]
    for k in names:
        L.append(f"| {label[k]} | " + " | ".join(f"{ms(st[ds][k])} ({100 * st[ds][k] / st[ds]['_wall']:.0f}%)"
                                               for ds in SETS[1:]) + " |")
    L.append("| the whole run, start to exit | " + " | ".join(ms(st[ds]["_wall"]) for ds in SETS[1:]) + " |")
    L.append("")

    # shifts against rol
    print("  hash speed ...")
    hs = {}
    for name, exe in (("JP10, shifts (as lib/hash.j10)", b("hashspeed")), ("JP10, rol", b("rol", "hashspeed")),
                      ("C++ -O2", b("hashspeed_cpp"))):
        best, h = 0, None
        for _ in range(1 if QUICK else 5):
            out = sh(exe)
            for line in out.splitlines():
                w = line.split()
                if w[0] == "xxh64":
                    h = w[1].lstrip("0")
                    best = max(best, int(w[2]))
        hs[name] = (best, h)
    agree = len({h for _, h in hs.values()}) == 1
    vr = {}
    for ds in ("mixed", "large"):
        vr[ds] = measure([b("rol", "stages", "dupes"), "-p", os.path.join(DATA, ds)], REPS["small"])
        vr[ds]["hash"] = statistics.median(
            int(dict(x.split("=") for x in r["err"].split("stages ", 1)[1].split())["hash"]) for r in vr[ds]["runs"]) / 1e9
    L += ["## The hash: shifts against rol", "",
          "JP10 has no rol, so lib/hash.j10 turns each number with two shifts and an or. bench/dupes/rol.py "
          "writes a copy with rolq in an asm block instead, built into a copy of jp10.", "",
          "| Hashing 1 GiB in memory | xxh64 |", "|---|---|"]
    for name, (rate, _) in hs.items():
        L.append(f"| {name} | {rate / 1000:.2f} GB/s |")
    L += ["", f"All three gave the same hash: {'yes' if agree else 'NO'}.", "",
          "| In dupes | Hashing, shifts | Hashing, rol | Whole run, shifts | Whole run, rol |", "|---|---|---|---|---|"]
    for ds in ("mixed", "large"):
        L.append(f"| {ds} | {ms(st[ds]['hash'])} | {ms(vr[ds]['hash'])} | {ms(res[ds]['JP10']['wall'])} | "
                 f"{ms(res[ds]['JP10 with rol']['wall'])} |")
    L.append("")

    # sizes and lines
    print("  sizes ...")
    L += ["## Size and lines of code", "",
          "Lines of code: lines that are not blank and not only a comment; all lines in brackets.", "",
          "| Program | The program file | Stripped | With what it needs to run | Lines of code |", "|---|---|---|---|---|"]
    jl = code_lines([os.path.join(ROOT, "tests", "dupes.j10")], "#")
    jlib = code_lines(jp10_libs(), "#")
    own, lib = nasmkit_sources()
    rows = [("JP10", b("dupes"), "static: nothing else",
             f"{jl[0]} ({jl[1]}); with the {len(jp10_libs())} libraries it uses: {jl[0] + jlib[0]} ({jl[1] + jlib[1]})")]
    if own:
        nl = code_lines(own, ";")
        nlib = code_lines(lib, ";")
        rows.append(("nasmkit", NK, "static: nothing else",
                     f"{nl[0]} ({nl[1]}); with the {len(lib)} library files it includes: {nl[0] + nlib[0]} ({nl[1] + nlib[1]})"))
    else:
        rows.append(("nasmkit", NK, "static: nothing else", "its source was not found beside it"))
    cl = code_lines([os.path.join(HERE, "cpp", "dupes.cpp")], "//")
    rows.append(("C++ -O2", b("dupes_cpp"), "with its shared libraries (ldd)", f"{cl[0]} ({cl[1]})"))
    for name, exe, note, lines in rows:
        total = with_libs(exe) if "ldd" in note else os.path.getsize(exe)
        L.append(f"| {name} | {os.path.getsize(exe) / 1024:.1f} KiB | {stripped(exe) / 1024:.1f} KiB | "
                 f"{total / 1048576:.2f} MiB ({note}) | {lines} |")
    pyf = os.path.join(HERE, "python", "dupes.py")
    pt = int(sh(PY, pyf, "--footprint"))
    pl = code_lines([pyf], "#")
    L.append(f"| Python | {os.path.getsize(pyf) / 1024:.1f} KiB (the script) | - | {pt / 1048576:.2f} MiB "
             f"(python3, its libraries and every module it loaded) | {pl[0]} ({pl[1]}) |")
    L += ["", "nasmkit's dupes is the whole app: it also deletes, links and asks (-D, -L, -i) and runs threads, "
          "which JP10's dupes parses and refuses. C++ and Python do report mode only, with no options.", "",
          f"The whole benchmark took {round(time.time() - t_start)} s."]
    text = "\n".join(L) + "\n"
    open(os.path.join(HERE, "RESULTS.md"), "w").write(text)
    print()
    print(text)
    if "--keep-data" not in sys.argv:
        shutil.rmtree(DATA, ignore_errors=True)
    for f in (OUTF, STATS, STATS + ".err"):
        if os.path.exists(f):
            os.unlink(f)

if __name__ == "__main__":
    main()

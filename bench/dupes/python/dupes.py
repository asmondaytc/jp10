#!/usr/bin/env python3
"""dupes.py - the duplicate-file finder of apps/dupes, report mode (-p), in
idiomatic Python: os.scandir, sorted(), bytes ==. Same algorithm as the
assembly version: size, then a hash of the first 4 KiB, then of the whole
file, then a byte comparison; same output ("GROUP SIZE PATH" lines).

  dupes.py [--hash sha256|xxh64] [-j N [--processes]] -p DIR
    sha256: hashlib (C code inside Python: fast)
    xxh64:  XXH64 written in Python (the same hash as the other versions,
            and what pure Python costs)
-j N: hash and compare with N workers (0 = os.cpu_count()), threads from
concurrent.futures (the interpreter lock lets only one run Python code at a
time; hashlib releases it while it hashes), or --processes for separate
processes (no lock, but starting them costs). Also: --footprint prints the bytes of every file this process has mapped
or imported (the interpreter, its libraries and modules)."""
import hashlib, os, stat, sys

HEAD, BUF = 4096, 65536
M = (1 << 64) - 1
P1, P2, P3, P4, P5 = (0x9E3779B185EBCA87, 0xC2B2AE3D27D4EB4F, 0x165667B19E3779F9,
                      0x85EBCA77C2B2AE63, 0x27D4EB2F165667C5)

def rotl(x, r):
    return ((x << r) | (x >> (64 - r))) & M

def rnd(acc, v):
    return rotl((acc + v * P2) & M, 31) * P1 & M

class Xxh64:
    """XXH64, streaming, in plain Python."""
    def __init__(self):
        self.v = [(P1 + P2) & M, P2, 0, (-P1) & M]
        self.total = 0
        self.mem = b""
    def update(self, data):
        self.total += len(data)
        data = self.mem + data
        n = len(data) - len(data) % 32
        v1, v2, v3, v4 = self.v
        lanes = memoryview(data)[:n].cast("Q")
        for i in range(0, len(lanes), 4):
            v1 = rotl((v1 + lanes[i] * P2) & M, 31) * P1 & M
            v2 = rotl((v2 + lanes[i + 1] * P2) & M, 31) * P1 & M
            v3 = rotl((v3 + lanes[i + 2] * P2) & M, 31) * P1 & M
            v4 = rotl((v4 + lanes[i + 3] * P2) & M, 31) * P1 & M
        self.v = [v1, v2, v3, v4]
        self.mem = data[n:]
    def digest(self):
        v1, v2, v3, v4 = self.v
        if self.total >= 32:
            h = (rotl(v1, 1) + rotl(v2, 7) + rotl(v3, 12) + rotl(v4, 18)) & M
            for v in (v1, v2, v3, v4):
                h = ((h ^ rnd(0, v)) * P1 + P4) & M
        else:
            h = (v3 + P5) & M
        h = (h + self.total) & M
        p, n = self.mem, len(self.mem)
        i = 0
        while i + 8 <= n:
            h = (rotl(h ^ rnd(0, int.from_bytes(p[i:i + 8], "little")), 27) * P1 + P4) & M
            i += 8
        if i + 4 <= n:
            h = (rotl(h ^ (int.from_bytes(p[i:i + 4], "little") * P1 & M), 23) * P2 + P3) & M
            i += 4
        while i < n:
            h = rotl(h ^ (p[i] * P5 & M), 11) * P1 & M
            i += 1
        h ^= h >> 33; h = h * P2 & M; h ^= h >> 29; h = h * P3 & M; h ^= h >> 32
        return h

def hash_file(path, limit, use_sha):
    h = hashlib.sha256() if use_sha else Xxh64()
    left = limit
    with open(path, "rb", buffering=0) as f:
        while left:
            chunk = f.read(min(BUF, left))
            if not chunk:
                break
            h.update(chunk)
            left -= len(chunk)
    return int.from_bytes(h.digest()[:8], "little") if use_sha else h.digest()

def same_content(a, b):
    with open(a, "rb", buffering=0) as fa, open(b, "rb", buffering=0) as fb:
        while True:
            x, y = fa.read(BUF), fb.read(BUF)
            if x != y:
                return False
            if not x:
                return True

JOBS, PROCESSES = 1, False

def compare_run(paths):
    """Equal files among paths (same size and hashes): lists of indexes."""
    taken, classes = set(), []
    for a in range(len(paths)):
        if a in taken:
            continue
        mates = [b for b in range(a + 1, len(paths)) if b not in taken and same_content(paths[a], paths[b])]
        if mates:
            classes.append([a] + mates)
            taken.update(mates)
    return classes

def run_jobs(func, args):
    """func(*a) for every a in args, in order; on JOBS workers."""
    if JOBS <= 1 or len(args) <= 1:
        return [func(*a) if isinstance(a, tuple) else func(a) for a in args]
    import concurrent.futures           # only when used: importing it costs ~15 ms
    pool = concurrent.futures.ProcessPoolExecutor if PROCESSES else concurrent.futures.ThreadPoolExecutor
    # processes: send work in chunks (each task crosses a pipe), but enough
    # chunks that every worker gets some; threads: one task at a time
    chunk = max(1, len(args) // (JOBS * 4)) if PROCESSES else 1
    with pool(max_workers=JOBS) as ex:
        if isinstance(args[0], tuple):
            return list(ex.map(func, *zip(*args), chunksize=chunk))
        return list(ex.map(func, args, chunksize=chunk))

def walk(top, out):
    stack = [top]
    while stack:
        d = stack.pop()
        try:
            it = os.scandir(d)
        except OSError:
            continue
        with it:
            for e in it:
                st = e.stat(follow_symlinks=False)
                if stat.S_ISDIR(st.st_mode):
                    stack.append(e.path)
                elif stat.S_ISREG(st.st_mode) and st.st_size >= 1:
                    out.append([os.fsencode(e.path), st.st_size, st.st_dev, st.st_ino, 0, 0, False, 0])

PATH, SIZE, DEV, INO, H1, H2, OUT, GROUP = range(8)

def main():
    args, use_sha, root = sys.argv[1:], True, None
    if "--footprint" in args:
        return footprint()
    i = 0
    while i < len(args):
        if args[i] == "--hash":
            use_sha = args[i + 1] == "sha256"; i += 1
        elif args[i] == "-j":
            global JOBS
            JOBS = int(args[i + 1]) or os.cpu_count(); i += 1
        elif args[i] == "--processes":
            global PROCESSES
            PROCESSES = True
        elif args[i] != "-p":
            root = args[i]
        i += 1
    if root is None:
        sys.exit("usage: dupes.py [--hash sha256|xxh64] -p DIR")
    files = []
    walk(root, files)
    # hard links: one file, the first name by path
    files.sort(key=lambda f: (f[DEV], f[INO], f[PATH]))
    for a, b in zip(files, files[1:]):
        if (a[DEV], a[INO]) == (b[DEV], b[INO]):
            b[OUT] = True
    groups = 0
    for level in range(3):
        key = lambda f: (f[OUT], f[SIZE], f[H1] if level > 0 else 0, f[H2] if level > 1 else 0)
        files.sort(key=lambda f: (f[OUT], f[SIZE], f[H1], f[H2]))
        todo, runs = [], []
        i = 0
        while i < len(files) and not files[i][OUT]:
            j = i + 1
            while j < len(files) and not files[j][OUT] and key(files[j]) == key(files[i]):
                j += 1
            run = files[i:j]
            if len(run) == 1:
                run[0][OUT] = True
            elif level == 2:
                runs.append(run)
            else:
                for f in run:
                    if level == 1 and f[SIZE] <= HEAD:
                        f[H2] = f[H1]
                    else:
                        todo.append(f)
            i = j
        if level < 2:
            slot = H1 if level == 0 else H2
            limit = lambda f: HEAD if level == 0 else f[SIZE] + 1
            hashes = run_jobs(hash_file, [(f[PATH], limit(f), use_sha) for f in todo])
            for f, h in zip(todo, hashes):
                f[slot] = h
        else:
            classes = run_jobs(compare_run, [[f[PATH] for f in run] for run in runs])
            for run, cls in zip(runs, classes):
                for members in cls:
                    groups += 1
                    for k in members:
                        run[k][GROUP] = groups
                for k, f in enumerate(run):
                    if not f[GROUP]:
                        f[OUT] = True
    byg = {}
    for f in files:
        if f[GROUP]:
            byg.setdefault(f[GROUP], []).append(f)
    gs = sorted((sorted(g, key=lambda f: f[PATH]) for g in byg.values()),
                key=lambda g: (-g[0][SIZE] * (len(g) - 1), g[0][PATH]))
    out = bytearray()
    for n, g in enumerate(gs, 1):
        for f in g:
            out += b"%d %d %s\n" % (n, f[SIZE], f[PATH])
    sys.stdout.buffer.write(out)

def footprint():
    seen, total = set(), 0
    with open("/proc/self/maps") as m:
        for line in m:
            parts = line.split(maxsplit=5)
            if len(parts) == 6 and parts[5].startswith("/"):
                seen.add(parts[5].strip())
    for mod in list(sys.modules.values()):
        for p in (getattr(mod, "__file__", None), getattr(getattr(mod, "__spec__", None), "cached", None)):
            if p and os.path.isfile(p):
                seen.add(p)
    seen.add(os.path.abspath(__file__))
    for p in seen:
        try:
            total += os.path.getsize(p)
        except OSError:
            pass
    print(total)

if __name__ == "__main__":
    main()

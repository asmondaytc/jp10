#!/usr/bin/env python3
"""gen_data.py ROOT - build the benchmark data sets under ROOT (best on
/dev/shm, so the disk is not measured). Always the same files (fixed seed).
  empty/   no files at all: measures starting up
  small/   40,000 files of 0-8 KiB in 400 folders, ~25 % duplicates:
           the cost per file (directory reading, stat, small reads)
  large/   24 files of 64 MiB: duplicates and same-size files that differ
           only in their last byte, so everything is hashed in full:
           throughput
  mixed/   8,000 files, sizes from a few bytes to 16 MiB (log-normal,
           median ~24 KiB), ~600 MiB, duplicates, look-alikes, hard links
"""
import os, random, shutil, sys

root = sys.argv[1]
SMALL_ONLY = "--small" in sys.argv[2:]          # a quick set for make test
R = random.Random(20261216)
MiB = 1 << 20

def noise(n, rnd=R):
    return rnd.randbytes(n)

def write(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)

if os.path.isdir(root):
    shutil.rmtree(root)
os.makedirs(os.path.join(root, "empty"))

# small
NSMALL = 2000 if SMALL_ONLY else 40000
pool = [noise(R.randint(0, 8192)) for _ in range(NSMALL * 3 // 4)]
for i in range(NSMALL):
    d = os.path.join(root, "small", f"d{i % 400:03d}")
    data = pool[R.randrange(len(pool))] if R.random() < 0.25 else noise(R.randint(1, 8192))
    write(os.path.join(d, f"f{i:05d}.bin"), data)

if SMALL_ONLY:
    sys.exit(0)

# large: 8 distinct contents of 64 MiB; copies and last-byte look-alikes
bases = [noise(64 * MiB) for _ in range(8)]
names = 0
for b in bases:
    for kind in ("orig", "copy", "lookalike"):
        data = b if kind != "lookalike" else b[:-1] + bytes([b[-1] ^ 1])
        write(os.path.join(root, "large", f"{kind}{names:02d}.dat"), data)
        names += 1

# mixed
contents = []
total = 0
for i in range(8000):
    if contents and R.random() < 0.2:
        data = R.choice(contents)                       # a duplicate
        if R.random() < 0.2 and data:                   # ... or a look-alike
            data = data[:-1] + bytes([data[-1] ^ 0x55])
    else:
        n = min(int(R.lognormvariate(10.1, 1.6)), 16 * MiB)
        data = noise(n)
        contents.append(data)
    p = os.path.join(root, "mixed", f"dir{i % 97:02d}", f"sub{i % 13}", f"file{i:04d}.dat")
    write(p, data)
    total += len(data)
for i in range(0, 8000, 400):                            # a few hard links
    src = os.path.join(root, "mixed", f"dir{i % 97:02d}", f"sub{i % 13}", f"file{i:04d}.dat")
    os.link(src, src + ".hardlink")
print(f"data in {root}: small 40000 files, large 24 x 64 MiB, mixed 8000 files ({total / MiB:.0f} MiB)")

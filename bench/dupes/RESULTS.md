# dupes: JP10, nasmkit, C++ and Python

AMD Ryzen 5 5600X 6-Core Processor, Linux 7.3.6+deb14-amd64; JP10 1.0.1; g++ (Debian 16.2.0-8) 16.2.0; Python 3.14.11. Written by bench/dupes/run.py.

Data in /dev/shm (memory), so the disk is not measured. Each program was checked to print exactly what JP10's dupes prints before it was timed. Median of the measured runs after one warm-up run; the range is the fastest and slowest. Peak memory is the kernel's (wait4), counted in steps of 64 pages, so a very small program shows as under 0.3 MiB. One thread each; nasmkit on all its threads (12 here) and JP10 with rol are extra columns. Python hashes with hashlib's SHA-256 (C code), as nasmkit's benchmark does: xxh64 in plain Python takes minutes.

## The duplicate finder

### empty: an empty folder: starting up and exiting

| Program | Wall time | vs JP10 | User CPU | System CPU | Peak memory | Page faults |
|---|---|---|---|---|---|---|
| JP10 | 0.24 ms (0.21 ms-0.47 ms) | 1.00x | 0.20 ms | 0.00 ms | under 0.3 MiB | 18 |
| nasmkit, 1 thread | 0.33 ms (0.30 ms-0.73 ms) | 1.41x | 0.29 ms | 0.00 ms | 2.0 MiB | 19 |
| C++ -O2 | 1.53 ms (1.18 ms-2.40 ms) | 6.49x | 1.44 ms | 0.00 ms | 7.8 MiB | 304 |
| Python (hashlib SHA-256) | 13.33 ms (12.06 ms-14.95 ms) | 56.64x | 9.23 ms | 4.25 ms | 18.7 MiB | 1391 |
| nasmkit, all threads | 0.67 ms (0.57 ms-0.91 ms) | 2.85x | 1.10 ms | 0.00 ms | 2.0 MiB | 47 |
| JP10 with rol | 0.25 ms (0.20 ms-0.39 ms) | 1.07x | 0.21 ms | 0.00 ms | under 0.3 MiB | 18 |

### small: 40,000 files of 0-8 KiB: the cost per file (2761 lines of output)

| Program | Wall time | vs JP10 | User CPU | System CPU | Peak memory | Page faults |
|---|---|---|---|---|---|---|
| JP10 | 464.99 ms (461.32 ms-483.92 ms) | 1.00x | 275.29 ms | 190.92 ms | 9.8 MiB | 10196 |
| nasmkit, 1 thread | 255.94 ms (254.76 ms-258.44 ms) | 0.55x | 90.44 ms | 165.58 ms | 12.8 MiB | 2756 |
| C++ -O2 | 294.05 ms (291.84 ms-295.41 ms) | 0.63x | 120.88 ms | 170.94 ms | 15.8 MiB | 2672 |
| Python (hashlib SHA-256) | 530.65 ms (524.66 ms-534.35 ms) | 1.14x | 324.72 ms | 204.36 ms | 36.1 MiB | 6119 |
| nasmkit, all threads | 69.75 ms (67.97 ms-71.66 ms) | 0.15x | 134.87 ms | 318.61 ms | 12.1 MiB | 4093 |
| JP10 with rol | 466.50 ms (458.26 ms-475.89 ms) | 1.00x | 257.11 ms | 206.80 ms | 9.8 MiB | 10196 |

### mixed: 8,000 files, about 690 MiB, sizes as found on a real disk (2441 lines of output)

| Program | Wall time | vs JP10 | User CPU | System CPU | Peak memory | Page faults |
|---|---|---|---|---|---|---|
| JP10 | 165.82 ms (164.90 ms-168.22 ms) | 1.00x | 85.65 ms | 80.07 ms | 2.1 MiB | 6959 |
| nasmkit, 1 thread | 106.43 ms (105.51 ms-107.22 ms) | 0.64x | 37.25 ms | 69.53 ms | 3.8 MiB | 769 |
| C++ -O2 | 114.19 ms (113.15 ms-116.47 ms) | 0.69x | 48.14 ms | 66.70 ms | 9.2 MiB | 861 |
| Python (hashlib SHA-256) | 271.80 ms (271.01 ms-274.09 ms) | 1.64x | 180.56 ms | 90.64 ms | 23.0 MiB | 2460 |
| nasmkit, all threads | 35.25 ms (33.12 ms-38.40 ms) | 0.21x | 84.44 ms | 177.84 ms | 4.8 MiB | 1735 |
| JP10 with rol | 161.78 ms (161.31 ms-168.19 ms) | 0.98x | 80.06 ms | 81.24 ms | 2.1 MiB | 6959 |

### large: 24 files of 64 MiB, all hashed in full: throughput (16 lines of output)

| Program | Wall time | vs JP10 | User CPU | System CPU | Peak memory | Page faults |
|---|---|---|---|---|---|---|
| JP10 | 335.10 ms (333.82 ms-337.66 ms) | 1.00x | 155.97 ms | 177.78 ms | 0.1 MiB | 91 |
| nasmkit, 1 thread | 287.78 ms (285.34 ms-288.32 ms) | 0.86x | 124.10 ms | 164.14 ms | 2.0 MiB | 52 |
| C++ -O2 | 281.16 ms (280.56 ms-283.03 ms) | 0.84x | 112.20 ms | 168.30 ms | 7.9 MiB | 340 |
| Python (hashlib SHA-256) | 921.01 ms (919.41 ms-922.99 ms) | 2.75x | 750.27 ms | 172.64 ms | 19.0 MiB | 1455 |
| nasmkit, all threads | 74.01 ms (73.41 ms-74.19 ms) | 0.22x | 174.53 ms | 540.19 ms | 2.4 MiB | 576 |
| JP10 with rol | 314.28 ms (313.47 ms-316.48 ms) | 0.94x | 136.62 ms | 176.80 ms | 0.1 MiB | 91 |

Start-up is the empty folder: everything a run costs before it has a file to look at.

## Where JP10's dupes spends its time

A copy of dupes.j10 that reads the clock between its stages (bench/dupes/stages.py) and prints the same; median of 10 runs for each stage. Sorting by group is split in two to show the pass over the paths, which takes every file, also the ones in no group.

| Stage | small | mixed | large |
|---|---|---|---|
| walking the folders (getdents64, newfstatat) | 62.47 ms (14%) | 27.15 ms (17%) | 0.09 ms (0%) |
| sorting: by inode twice, by key three times, the groups | 143.09 ms (32%) | 26.50 ms (17%) | 0.18 ms (0%) |
| sort_by_group: its pass over the paths | 14.42 ms (3%) | 3.17 ms (2%) | 0.01 ms (0%) |
| sort_by_group: its other three passes | 18.88 ms (4%) | 4.02 ms (3%) | 0.02 ms (0%) |
| hashing: the first 4096 bytes, then whole files | 197.03 ms (44%) | 62.47 ms (39%) | 217.27 ms (68%) |
| comparing byte by byte | 12.01 ms (3%) | 32.59 ms (21%) | 103.23 ms (32%) |
| the rest of matching: links, runs, groups | 0.36 ms (0%) | 0.09 ms (0%) | 0.01 ms (0%) |
| the report: printing | 2.02 ms (0%) | 1.82 ms (1%) | 0.02 ms (0%) |
| giving the memory back | 0.72 ms (0%) | 0.15 ms (0%) | 0.04 ms (0%) |
| the whole run, start to exit | 452.60 ms | 158.30 ms | 321.25 ms |

## The hash: shifts against rol

JP10 has no rol, so lib/hash.j10 turns each number with two shifts and an or. bench/dupes/rol.py writes a copy with rolq in an asm block instead, built into a copy of jp10.

| Hashing 1 GiB in memory | xxh64 |
|---|---|
| JP10, shifts (as lib/hash.j10) | 8.85 GB/s |
| JP10, rol | 17.12 GB/s |
| C++ -O2 | 12.62 GB/s |

All three gave the same hash: yes.

| In dupes | Hashing, shifts | Hashing, rol | Whole run, shifts | Whole run, rol |
|---|---|---|---|---|
| mixed | 62.47 ms | 58.55 ms | 165.82 ms | 161.78 ms |
| large | 217.27 ms | 198.65 ms | 335.10 ms | 314.28 ms |

## Size and lines of code

Lines of code: lines that are not blank and not only a comment; all lines in brackets.

| Program | The program file | Stripped | With what it needs to run | Lines of code |
|---|---|---|---|---|
| JP10 | 47.9 KiB | 34.0 KiB | 0.05 MiB (static: nothing else) | 1368 (1524); with the 7 libraries it uses: 6341 (7227) |
| nasmkit | 128.5 KiB | 78.0 KiB | 0.13 MiB (static: nothing else) | 1781 (2017); with the 21 library files it includes: 9038 (10804) |
| C++ -O2 | 72.5 KiB | 62.6 KiB | 13.59 MiB (with its shared libraries (ldd)) | 216 (247) |
| Python | 8.7 KiB (the script) | - | 22.21 MiB (python3, its libraries and every module it loaded) | 215 (234) |

nasmkit's dupes is the whole app: it also deletes, links and asks (-D, -L, -i) and runs threads, which JP10's dupes parses and refuses. C++ and Python do report mode only, with no options.

The whole benchmark took 85 s.

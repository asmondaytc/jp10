# dupes: JP10, nasmkit, C++ and Python

AMD Ryzen 5 5600X 6-Core Processor, Linux 7.3.6+deb14-amd64; JP10 1.0.1; g++ (Debian 16.2.0-8) 16.2.0; Python 3.14.11. Written by bench/dupes/run.py, now run.sh, which makes other data of the same kind.

Data in /dev/shm (memory), so the disk is not measured. Each program was checked to print exactly what JP10's dupes prints before it was timed. Median of the measured runs after one warm-up run; the range is the fastest and slowest. Peak memory is the kernel's (wait4), counted in steps of 64 pages, so a very small program shows as under 0.3 MiB. One thread each; nasmkit on all its threads (12 here) is an extra column. Python hashes with hashlib's SHA-256 (C code), as nasmkit's benchmark does: xxh64 in plain Python takes minutes.

## The duplicate finder

### empty: an empty folder: starting up and exiting

| Program | Wall time | vs JP10 | User CPU | System CPU | Peak memory | Page faults |
|---|---|---|---|---|---|---|
| JP10 | 0.23 ms (0.22 ms-0.32 ms) | 1.00x | 0.20 ms | 0.00 ms | under 0.3 MiB | 18 |
| nasmkit, 1 thread | 0.33 ms (0.30 ms-0.55 ms) | 1.42x | 0.29 ms | 0.00 ms | 2.0 MiB | 19 |
| C++ -O2 | 1.53 ms (1.26 ms-1.77 ms) | 6.54x | 1.46 ms | 0.00 ms | 7.8 MiB | 304 |
| Python (hashlib SHA-256) | 13.27 ms (12.12 ms-14.64 ms) | 56.93x | 9.58 ms | 3.86 ms | 18.7 MiB | 1391 |
| nasmkit, all threads | 0.65 ms (0.56 ms-0.91 ms) | 2.78x | 1.08 ms | 0.00 ms | 2.0 MiB | 47 |

### small: 40,000 files of 0-8 KiB: the cost per file (2761 lines of output)

| Program | Wall time | vs JP10 | User CPU | System CPU | Peak memory | Page faults |
|---|---|---|---|---|---|---|
| JP10 | 320.88 ms (319.24 ms-326.04 ms) | 1.00x | 129.37 ms | 190.36 ms | 7.1 MiB | 3434 |
| nasmkit, 1 thread | 258.95 ms (256.49 ms-260.95 ms) | 0.81x | 88.74 ms | 170.13 ms | 12.9 MiB | 2756 |
| C++ -O2 | 293.83 ms (290.77 ms-296.42 ms) | 0.92x | 123.99 ms | 170.43 ms | 15.9 MiB | 2581 |
| Python (hashlib SHA-256) | 533.14 ms (526.04 ms-545.95 ms) | 1.66x | 344.35 ms | 187.10 ms | 36.1 MiB | 6119 |
| nasmkit, all threads | 70.87 ms (68.76 ms-73.49 ms) | 0.22x | 140.07 ms | 318.05 ms | 12.0 MiB | 4090 |

### mixed: 8,000 files, about 690 MiB, sizes as found on a real disk (2441 lines of output)

| Program | Wall time | vs JP10 | User CPU | System CPU | Peak memory | Page faults |
|---|---|---|---|---|---|---|
| JP10 | 130.27 ms (129.84 ms-133.04 ms) | 1.00x | 48.88 ms | 81.13 ms | 1.6 MiB | 3322 |
| nasmkit, 1 thread | 104.47 ms (103.58 ms-106.89 ms) | 0.80x | 41.96 ms | 62.05 ms | 3.8 MiB | 769 |
| C++ -O2 | 113.77 ms (112.87 ms-114.93 ms) | 0.87x | 36.65 ms | 76.94 ms | 9.1 MiB | 862 |
| Python (hashlib SHA-256) | 270.52 ms (269.58 ms-274.44 ms) | 2.08x | 190.34 ms | 79.31 ms | 22.9 MiB | 2460 |
| nasmkit, all threads | 32.78 ms (31.41 ms-36.42 ms) | 0.25x | 78.08 ms | 168.34 ms | 4.7 MiB | 1734 |

### large: 24 files of 64 MiB, all hashed in full: throughput (16 lines of output)

| Program | Wall time | vs JP10 | User CPU | System CPU | Peak memory | Page faults |
|---|---|---|---|---|---|---|
| JP10 | 335.37 ms (334.39 ms-336.46 ms) | 1.00x | 135.32 ms | 199.00 ms | 0.1 MiB | 74 |
| nasmkit, 1 thread | 307.31 ms (304.38 ms-307.66 ms) | 0.92x | 116.96 ms | 190.26 ms | 2.0 MiB | 51 |
| C++ -O2 | 299.82 ms (299.14 ms-301.31 ms) | 0.89x | 107.88 ms | 193.05 ms | 8.0 MiB | 339 |
| Python (hashlib SHA-256) | 944.71 ms (942.60 ms-949.91 ms) | 2.82x | 731.89 ms | 212.70 ms | 19.0 MiB | 1456 |
| nasmkit, all threads | 87.87 ms (87.00 ms-89.56 ms) | 0.26x | 166.84 ms | 645.58 ms | 2.4 MiB | 576 |

Start-up is the empty folder: everything a run costs before it has a file to look at.

## Where JP10's dupes spends its time

A copy of dupes.j10 that reads the clock between its stages (bench/dupes/stages.py, now stages.sh) and prints the same; median of 10 runs for each stage. Sorting by group is shown on its own, as it takes every file, also those in no group, which nasmkit's compare skips.

| Stage | small | mixed | large |
|---|---|---|---|
| walking the folders (getdents64, newfstatat) | 63.72 ms (20%) | 27.13 ms (21%) | 0.08 ms (0%) |
| sorting: by inode twice, by key three times, the groups | 33.07 ms (10%) | 5.18 ms (4%) | 0.09 ms (0%) |
| sorting by group: every file, also those in no group | 17.62 ms (5%) | 3.26 ms (3%) | 0.01 ms (0%) |
| hashing: the first 4096 bytes, then whole files | 196.67 ms (60%) | 58.11 ms (45%) | 207.84 ms (65%) |
| comparing byte by byte | 12.10 ms (4%) | 31.85 ms (25%) | 112.58 ms (35%) |
| the rest of matching: links, runs, groups | 0.35 ms (0%) | 0.09 ms (0%) | 0.01 ms (0%) |
| the report: printing | 1.90 ms (1%) | 1.72 ms (1%) | 0.02 ms (0%) |
| giving the memory back | 0.73 ms (0%) | 0.16 ms (0%) | 0.03 ms (0%) |
| the whole run, start to exit | 326.68 ms | 127.81 ms | 320.96 ms |

## The hash: xxh64 over 1 GiB in memory

| Program | xxh64 |
|---|---|
| JP10 | 17.12 GB/s |
| C++ -O2 | 12.63 GB/s |

Both gave the same hash: yes.

## Size and lines of code

Lines of code: lines that are not blank and not only a comment; all lines in brackets.

| Program | The program file | Stripped | With what it needs to run | Lines of code |
|---|---|---|---|---|
| JP10 | 52.4 KiB | 38.2 KiB | 0.05 MiB (static: nothing else) | 1369 (1528); with the 7 libraries it uses: 6421 (7342) |
| nasmkit | 128.5 KiB | 78.0 KiB | 0.13 MiB (static: nothing else) | 1781 (2017); with the 21 library files it includes: 9038 (10804) |
| C++ -O2 | 72.5 KiB | 62.6 KiB | 13.59 MiB (with its shared libraries (ldd)) | 216 (247) |
| Python | 8.7 KiB (the script) | - | 22.21 MiB (python3, its libraries and every module it loaded) | 215 (234) |

nasmkit's dupes is the whole app: it also deletes, links and asks (-D, -L, -i) and runs threads, which JP10's dupes parses and refuses. C++ and Python do report mode only, with no options.

The whole benchmark took 63 s.

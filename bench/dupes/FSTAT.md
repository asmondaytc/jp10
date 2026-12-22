# hash_file's two fstat calls in dupes

Written Dec 20, 2026 by bench/dupes/fstat.py, which is gone: the question is settled, as hash_file now checks only files that take more than one read, and "now" below is how it was. Median of 10 runs after one warm-up, data in /dev/shm. now: both fstat calls for every file hashed, as dupes is. heads: none for the first 4096 bytes, which always take one read. none: no fstat at all. The hashing column is the stage time from a copy that times its stages (stages.py).

| Data | now | heads | none | hashing: now | heads | none |
|---|---|---|---|---|---|---|
| small | 321.04 ms | 281.34 ms | 282.95 ms | 196.44 ms | 156.16 ms | 153.98 ms |
| mixed | 134.63 ms | 131.70 ms | 130.19 ms | 60.03 ms | 56.64 ms | 54.24 ms |
| large | 345.30 ms | 343.31 ms | 342.16 ms | 214.04 ms | 213.71 ms | 211.94 ms |

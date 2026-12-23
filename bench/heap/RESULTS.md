# heap: JP10's heap beside C's malloc

COUNT pieces of 1 to SIZE bytes are made, 2 * COUNT times one of them is
freed and another made in its place, in a scattered order, and all are
freed; both programs print the same sum.  `sh bench/heap/run.sh` on an AMD
Ryzen 5 5600X, Linux 7.3.9, gcc 16.2.0, with nothing else running
(2026-12-23).  The processor's time, the median of 5 runs, in milliseconds:
the program's own, then the system's.  "Before" is the heap up to `12f0649`,
which searched all its blocks for one with room, and for a piece's own.

| pieces | up to, bytes | before | now | malloc |
|-------:|-------------:|-------:|----:|-------:|
|     1,000 |     100 |       0.4 + 0.0 |     0.4 + 0.0 |     0.6 + 0.0 |
|   100,000 |     100 |      34.5 + 4.4 |    19.4 + 4.2 |     6.3 + 3.2 |
| 1,000,000 |     100 |  1,498.2 + 44.0 |  421.9 + 42.8 |  223.9 + 27.9 |
|   100,000 |   2,000 |    188.4 + 56.1 |   55.6 + 55.6 |   29.1 + 41.6 |
|    20,000 |  30,000 |    109.8 + 89.4 |   20.2 + 82.8 |   16.0 + 32.0 |
|    10,000 | 200,000 |   211.6 + 199.6 |  32.2 + 189.1 |   15.7 + 52.4 |

Peak memory is the same before and now: 105,696 KiB for the million small
pieces, where malloc takes 75,560, and 202,240 for the 20,000 of up to
30,000 bytes, where malloc takes 90,252.  A slot is a power of two, so
part of it is not used.

The JP10 checker written in JP10, on `apps/mdedit/mdtext.j10`: 21.6 s
before, 16.6 s now, the same output.  A fifth of its time was the search for
a block with room, when it allocates; what is left is nearly all its own
search for names.

`dupes` and `primes` take the same time before and now.

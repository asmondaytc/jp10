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
|     1,000 |     100 |       0.4 + 0.0 |     0.4 + 0.0 |     0.5 + 0.0 |
|   100,000 |     100 |      34.5 + 4.4 |    22.3 + 4.4 |     7.4 + 3.7 |
| 1,000,000 |     100 |  1,498.2 + 44.0 |  428.4 + 36.0 |  212.3 + 27.6 |
|   100,000 |   2,000 |    188.4 + 56.1 |   51.6 + 51.7 |   30.8 + 45.6 |
|    20,000 |  30,000 |    109.8 + 89.4 |   28.6 + 85.9 |   16.2 + 41.0 |
|    10,000 | 200,000 |   211.6 + 199.6 |  24.1 + 206.8 |   15.5 + 58.2 |

Peak memory is the same before and now: 105,680 KiB for the million small
pieces, where malloc takes 75,652, and 202,368 for the 20,000 of up to
30,000 bytes, where malloc takes 90,348.  A slot is a power of two, so
part of it is not used.

The JP10 checker written in JP10, on `apps/mdedit/mdtext.j10`: 21.6 s
before, 17.0 s now, the same output.  A fifth of its time was the search for
a block with room, when it allocates; what is left is nearly all its own
search for names.

`dupes` (`bench/dupes`), old and new in turn on the same data, 9 runs each:
the same time on all three sets of files (344 and 343 ms, 130 and 132, 299
and 299), and 0.27 and 0.31 ms on an empty folder.  `primes`: 40 and 39 ms.

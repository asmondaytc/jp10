# turns: is the new translator slower than the old one?

`sh bench/turns/run.sh OLD NEW` measures `check`, `asm` and `build` of five programs with two translators by turns: wall time, processor time and peak memory, with the spread. Each of the two is a commit, or `COMMIT:self` for its `self/check`. It takes some 12 minutes, and wants a computer with nothing else to do; `run.sh` says at its top how each number is made.

**Two runs at different times cannot be compared to the millisecond.** `build` of `hello` took 5.5 ms beside other work and 6.4 ms on a quiet computer. So both are measured in the same run, and the last table has the difference of each round.

| Tried with `hello`, `build` | Difference |
|---|---:|
| the same commit twice, 30 rounds | 0.06 ms |
| a `jp10` that waits 1 ms at its start, 90 rounds, 11 of 12 cores busy | 1.47 ms |

- **A millisecond shows on `hello`,** and on `dupes` when the computer is quiet. On the large programs it is lost: there the halves of one run are 2 to 80 ms apart.
- **For the translator's own memory look at `translate`.** The largest process of a real `build` of `hello` is one of the tools.

## December 26, 2026

`jp10` of `d7134d4` and `self/check` of `ce4f872`, on an AMD Ryzen 5 5600X, Linux 7.3.9, with nothing else running. The middle of 12 runs for the first two programs, 30 for jpterm, 100 for `dupes`, 300 for `hello`. Both translators make the same code and data.

| Program | Translator | `check`, ms | `asm`, ms | `build`, ms | Peak of `build`, MB |
|---|---|---:|---:|---:|---:|
| `self/check.j10` | `jp10` | 329 | 611 | 1,139 | 362 |
|  | `self/check` | 1,647 | 2,275 | 2,676 | 580 |
| mdedit | `jp10` | 593 | 589 | 760 | 285 |
|  | `self/check` | 6,894 | 6,822 | 7,735 | 221 |
| jpterm | `jp10` | 86 | 102 | 166 | 95 |
|  | `self/check` | 246 | 262 | 350 | 161 |
| `dupes` | `jp10` | 31 | 35 | 57 | 33 |
|  | `self/check` | 91 | 100 | 125 | 63 |
| `hello` | `jp10` | 1.0 | 1.0 | 6.4 | 4.6 |
|  | `self/check` | 1.3 | 1.4 | 6.8 | 4.6 |

The middle half of the runs is within about 3%, but for `hello` (10%) and `jp10` on mdedit, which takes from 437 to 619 ms in `check`. Nearly all of that is system time.

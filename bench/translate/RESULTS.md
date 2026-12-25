# translate: what the two translators cost

`make bench` builds `jp10` (in C) and `self/check` (in JP10) as they are now, lets both translate the same programs, and compares with `BASELINE`. It takes a minute and a half, and wants a computer with nothing else to do. `run.sh` says at its top how each number is made.

| What | When it is more than the baseline |
|---|---|
| Peak memory, the most of 3 runs | over the limit in `BASELINE`, it fails with status 1. The limit is 5% above what was measured, and at least 512 KB above. Between runs it moves by less than 1% |
| Processor time, the best of 3 | a warning from 10%, on the same computer only. Between runs it moves by up to 4% |
| Bytes of assembly, code and line map | a warning at the first byte. When one shrinks, a note |

**The programs are fixed.** `BASELINE` names a commit, and `self/check.j10`, jpterm, mdedit, the test files and `lib/` are taken from it. So a new test or a longer `self/check.j10` changes nothing here, and any change is the translator's own. When a language change makes it refuse one of the old programs, it says so; then a new baseline is needed, `sh bench/translate/run.sh --baseline`, with the reason in the commit.

**Only the translator is measured.** `as`, `ld` and `gcc` run once before, and stand-ins then copy what they made. The test files are one run of `jp10 asm` over all of them, those with mistakes too.

## The baseline of December 24, 2026

Before any language work for 2.0: the programs and both translators of `1ccc5ae`, on an AMD Ryzen 5 5600X, Linux 7.3.9, gcc 16.2.0.

| Translated | Memory in MB, C | JP10 | Time in ms, C | JP10 | Assembly, bytes | Code and data | Line map |
|---|---:|---:|---:|---:|---:|---:|---:|
| `self/check.j10` | 1035 | 533 | 1,289 | 1,980 | 4,798,842 | 562,149 | 1,041,087 |
| jpterm | 250 | 160 | 218 | 295 | 1,378,606 | 149,463 | 228,939 |
| mdedit | 434 | 219 | 675 | 7,569 | 972,302 | 94,253 | 233,532 |
| 919 test files | 130 | 104 | 2,955 | 5,125 | 1,059,375 |  |  |

Both write the same assembly, programs and line maps, so the sizes are given once.

- **`self/check` takes less memory than `jp10`:** about half for itself and mdedit, two thirds for jpterm, and four fifths for the test files.
- **It is slower everywhere, and on mdedit by far.** There it spends its time looking for names one after another (`eq` and `find_decl` in `perf`): mdedit uses `gtk3`, whose declarations are many.

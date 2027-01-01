# translate: what the two translators cost

`make bench` builds `jp10-seed` (in C) and `self/check` (in JP10, installed as `jp10`) as they are now, lets both translate the same programs, and compares with `BASELINE`. It takes a minute, and wants a computer with nothing else to do. `run.sh` says at its top how each number is made.

| What | When it is more than the baseline |
|---|---|
| Peak memory, the most of 3 runs | over the limit in `BASELINE`, it fails with status 1. The limit is 5% above what was measured, and at least 512 KB above. Between runs it moves by up to 2% |
| Processor time, the best of 3 | a warning from 10%, on the same computer only. Between runs it moves by up to 4%, and by up to 10% for the C translator on mdedit |
| Bytes of assembly, code and line map | a warning at the first byte. When one shrinks, a note |

**The programs are fixed.** `BASELINE` names a commit, and `self/check.j10`, jpterm, mdedit, the test files and `lib/` are taken from it. So a new test or a longer `self/check.j10` changes nothing here, and any change is the translator's own. When a language change makes it refuse one of the old programs, it says so; then a new baseline is needed, `sh bench/translate/run.sh --baseline`, with the reason in the commit.

**Only the translator is measured.** `as`, `ld` and `gcc` run once before, and stand-ins then copy what they made. The test files are one run of `jp10 asm` over all of them, those with mistakes too.

## The baseline of January 1, 2027

Before the release of 2.1: the programs and both translators of `c9945e8`, on the same computer, with Linux 7.3.11 and gcc 16.2.0. There are two reasons:

- **The old programs are refused.** The translators of 2.1 want the libraries of 2.1, and the old baseline had those of its own commit.
- **The C translator has another name.** Since 2.0, `jp10` is the one written in JP10, and the one in C is `jp10-seed`. `run.sh` still took `jp10` for the one in C, so it would have measured the same translator twice. Now it takes `jp10-seed`, and stops when the two are one program.

| Translated | Memory in MB, C | JP10 | Time in ms, C | JP10 | Assembly, bytes | Code and data | Line map |
|---|---:|---:|---:|---:|---:|---:|---:|
| `self/check.j10` | 447 | 851 | 1,507 | 1,592 | 7,300,410 | 771,844 | 1,648,432 |
| jpterm | 92 | 175 | 137 | 259 | 1,400,880 | 153,304 | 232,641 |
| mdedit | 281 | 233 | 782 | 672 | 972,643 | 96,306 | 232,076 |
| 1,422 test files | 92 | 107 | 2,973 | 4,949 | 1,756,031 |  |  |

The programs are newer than those of December 25, so the two tables differ by the programs and by the translators together.

- **`self/check` is faster on everything,** though every program but mdedit gives more assembly. mdedit went from 7,271 ms to 672: names are no longer looked for one after another.
- **`jp10-seed` is slower on everything:** 21% on jpterm and 32% on mdedit, whose assembly grew by 2% and by nothing. It also takes 6% and 3% more memory there.
- **`self/check.j10` gives 38% more assembly.** For it, memory grew by 38% in C and by 47% in JP10.
- **mdedit's time in C is a high one.** Three more runs gave 732, 763 and 708 ms, so the warning for it comes late.

## The baseline of December 25, 2026

A new one after main was merged into `selfhost`: the programs and both translators of `3823895`, on the same computer. There are three reasons:

- **`jp10` takes much less memory.** What only a call needs is no longer in every statement, a step of the assembly is packed, and a line is read into a buffer of its own size. The old limits would let most of that be lost again without a word.
- **Loops in loops.** `tests/loops18.j10`, 18 loops in each other, is among the test files now. Before the fix of that day it took a translator minutes.
- **`self/check.j10` grew,** from 36,972 lines to 41,865: struct values, `trap`, `else if`, calls in tests, notes and `ask`, all behind switches, and the limits on nesting.

| Translated | Memory in MB, C | JP10 | Time in ms, C | JP10 | Assembly, bytes | Code and data | Line map |
|---|---:|---:|---:|---:|---:|---:|---:|
| `self/check.j10` | 323 | 577 | 872 | 2,321 | 5,302,201 | 619,101 | 1,150,952 |
| jpterm | 86 | 160 | 113 | 296 | 1,378,606 | 149,463 | 228,939 |
| mdedit | 274 | 219 | 593 | 7,271 | 972,302 | 94,253 | 233,532 |
| 931 test files | 89 | 105 | 1,814 | 5,187 | 1,074,791 |  |  |

- **`jp10` now takes less memory than `self/check`,** but for mdedit. For `self/check.j10` it went from 1,035 MB to 323, though the file is 13% longer.
- **`self/check` is as it was** on jpterm, mdedit and the test files, to 1% in memory and 4% in time. On itself it takes 8% more memory and 17% more time, as there is more of it.
- **The sizes for jpterm and mdedit are the same,** to the byte, as in the baseline before.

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

# wide: the high half of a multiply, beside one mulq

`sh bench/wide/run.sh` on an AMD Ryzen 5 5600X at 4.5 GHz, Linux 7.3.9, gcc 16.2.0, with no test running (December 27, 2026). Cycles for each result, the middle of 21 rounds. Each kind of work runs once in a round, by turns; `run.sh` says at its top how each number is made.

| Cycles for each | each waits for the last | middle half | independent | middle half |
|---|---:|---:|---:|---:|
| `mulq`, from C | 4.0 | 3.9 to 4.1 | 1.9 | 1.9 to 1.9 |
| `mul_high_u64` | 10.0 | 9.9 to 10.0 | 7.3 | 7.3 to 7.5 |
| `imulq`, from C | 4.0 | 3.9 to 4.0 | 1.8 | 1.8 to 1.9 |
| `mul_high_i64` | 10.0 | 9.8 to 10.0 | 7.1 | 7.1 to 7.3 |
| `div 10` | 14.9 | 14.7 to 15.0 | 9.0 | 8.9 to 9.0 |
| by 10 with `mul_high_u64` and `shr` | 11.0 | 10.8 to 11.3 | 7.5 | 7.4 to 7.6 |
| by 10 with `mulq` and `shrq`, from C | 5.0 | 4.9 to 5.2 | 2.0 | 2.0 to 2.1 |

A second run straight after gave the same within 0.3 cycles.

- **The library takes 2.5 times as long as the instruction** when each result waits for the last, and 4 times when they are independent. That is with the call; it is 21 instructions, 4 of them `imul`.
- **Signed costs the same as unsigned.**
- **Dividing by 10 with the library is faster than `div`,** by 4 cycles and by 1.5. The numbers divided here use all 64 bits.
- The "independent" columns have two adds for each result in them, which are not taken off.

**Said before it was measured:** 10 to 12 cycles against 3 or 4, and 6 to 7 against 1; and by 10, about as fast as `div`. The first was right. The library's own part of the second was a little low, and one `mulq` takes nearly 2 here, not 1. The third was wrong: the library wins.

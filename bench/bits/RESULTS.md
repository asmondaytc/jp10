# bits: each function of lib/bitops.j10, beside the instruction it stands for

`sh bench/bits/run.sh` on an AMD Ryzen 5 5600X at 4.3 GHz, Linux 7.3.9, gcc 16.2.0, with no test running (December 28, 2026). Cycles for each result, the middle of 21 rounds. Each kind of work runs once in a round, by turns; `run.sh` says at its top how each number is made.

| Cycles for each | each waits for the last | middle half | independent | middle half |
|---|---:|---:|---:|---:|
| `popcnt` | 1.1 | 1.0 to 1.2 | 0.9 | 0.8 to 0.9 |
| `count_bits` | 12.7 | 12.2 to 13.0 | 6.6 | 6.3 to 6.7 |
| `lzcnt` | 1.2 | 0.9 to 1.3 | 0.9 | 0.8 to 1.0 |
| `leading_zeros` | 25.5 | 24.6 to 25.9 | 11.6 | 11.4 to 11.8 |
| `tzcnt` | 2.1 | 2.0 to 2.3 | 1.1 | 1.0 to 1.2 |
| `trailing_zeros` | 15.9 | 15.0 to 16.5 | 10.6 | 10.5 to 10.7 |
| `bt, setc` | 2.1 | 1.8 to 2.3 | 1.3 | 1.2 to 1.4 |
| `bit_test` | 4.0 | 3.5 to 4.2 | 4.5 | 4.4 to 4.5 |
| `bts` | 2.0 | 1.8 to 2.1 | 1.1 | 1.1 to 1.2 |
| `bit_set` | 5.0 | 4.7 to 5.3 | 5.6 | 5.4 to 5.8 |
| `btr` | 2.1 | 2.0 to 2.3 | 1.1 | 1.1 to 1.1 |
| `bit_clear` | 3.9 | 3.7 to 4.1 | 4.5 | 4.4 to 4.7 |
| `btc` | 2.0 | 1.8 to 2.1 | 1.1 | 1.1 to 1.3 |
| `bit_flip` | 3.8 | 3.7 to 4.1 | 4.5 | 4.4 to 4.6 |

A second run straight after gave the same within 0.6 cycles.

- **One bit by its number takes 4 to 5 cycles,** with the call, where the instruction takes 2 when each result waits for the last, and about 1 when they are independent.
- **Counting takes much longer than the instruction:** some 13 cycles for `count_bits`, 16 for `trailing_zeros` and 25 for `leading_zeros`, where the instructions take 1 or 2. The last two make a number first and then call `count_bits`.
- `bit_set` came out about a cycle slower than `bit_clear` in both runs, though it has one instruction less. Why has not been looked for.
- The "independent" columns have two adds for each result in them, which are not taken off.

**Said before it was measured,** for the functions (each waits for the last; independent):

| | said | measured |
|---|---|---|
| `count_bits` | 13 to 15; 5 to 7 | 12.7; 6.6 |
| `leading_zeros` | 26 to 29; 10 to 13 | 25.5; 11.6 |
| `trailing_zeros` | 16 to 18; 6 to 8 | 15.9; 10.6 |
| `bit_test` | 2 to 4; 2 to 3 | 4.0; 4.5 |
| `bit_set`, `bit_clear`, `bit_flip` | 1 to 3; 2 to 3 | 3.8 to 5.0; 4.5 to 5.6 |

The counts were right or a little high where each waits for the last, and `trailing_zeros` was too low where they are independent. For one bit it was too low: the steps inside were counted, and too little for the call and the return.

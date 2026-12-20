# primes: JP10, C and Python

The primes below 20,000,000 (1,270,607, the same from all three), written
the same plain way in each: a table and two loops.  `sh bench/primes/run.sh`
on an AMD Ryzen 5 5600X, Linux 7.3.6, gcc 16.2.0, Python 3.14.11, with
nothing else running (2026-12-19).  Time: best of 5.  Memory: the kernel's
peak, from bench/measure.  Start-up: N = 2, the average of 200 runs.  Lines:
not blank and not only a comment.

|         | time ms | memory KiB | start-up ms | size bytes | lines |
|---------|--------:|-----------:|------------:|-----------:|------:|
| JP10    |      38 |     19,548 |        0.16 |     17,128 |    72 |
| C -O2   |      21 |     21,176 |        0.43 |     16,200 |    40 |
| C, no vectors or built-ins | 25 | 21,096 | 0.43 | 16,184 |    40 |
| Python  |   1,738 |     32,180 |        9.96 |        980 |    27 |

Why JP10 is slower than C without vectors (measured on copies, nothing
changed): the counting loop's `if table[j] = 0 { inc count }` is a branch
on every byte, mispredicted around each prime, where gcc counts with
`cmpb`/`adcq` and no branch: counting with `xor 1` and `add` instead takes
JP10 from 37 to 32 ms.  `n` is on the stack and each loop compares with
memory: in a register, 2 to 3 ms.  The rest, about 7 ms, is not measured;
likely the zeroing loop (one byte a turn; gcc does two, and with built-ins
calls memset) and loops tested at the top with a jump back, two branches a
turn where gcc has one.

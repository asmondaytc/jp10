# jpterm beside xterm

`sh bench/jpterm/run.sh FOLDER` on an AMD Ryzen 5 5600X, Linux 7.3.9, xterm
414, with nothing else running (2026-12-23). Both in one Xvfb, 80 by 24, in
the font 9x18, xterm with its settings as they come. The middle one of 5,
with the least and the most.

| What | jpterm | xterm |
| --- | --- | --- |
| Until the program runs (ms) | 2 (2 to 2) | 28 (27 to 30) |
| 10 MB of text (ms) | 99 (87 to 122) | 311 (300 to 322) |
| Its processor time for that (ms), text | 80 (80 to 110) | 320 (310 to 330) |
| 10 MB of colour (ms) | 127 (114 to 162) | 5496 (5487 to 5650) |
| Its processor time for that (ms), colour | 110 (100 to 150) | 2260 (2210 to 2270) |
| 10 MB of jumps (ms) | 93 (91 to 99) | 749 (699 to 781) |
| Its processor time for that (ms), jumps | 80 (80 to 90) | 500 (430 to 520) |
| Memory of its own, before anything has scrolled (KB) | 316 (316 to 320) | 5188 (5180 to 5240) |
| Memory of its own, after 10 MB of text (KB) | 11516 (11516 to 11516) | 6992 (6960 to 7060) |
| Memory with what is shared, then (KB) | 11516 (11516 to 11516) | 13804 (13712 to 13884) |
| Memory of its own, after 50 MB of text (KB) | 33176 (33176 to 33180) | 6984 (6960 to 7056) |
| A minute of nothing: processor time (ms) | 0 | 0 |
| A minute of nothing: times awake | 0 | 0 |

jpterm keeps 32 MB of lines above the screen, here all 158,259 of the 10 MB,
and xterm 1,024. Told to keep 160,000 (`-sl 160000`), xterm takes 428 ms for
the text and 363 MB.

## What wrapping long lines again costs

The program just before it (a4ba6ed) and with it, taking turns, the middle one
of 9 (of 3 for the memory at the start and when full). Another program was
testing at the same time, so all are slower than above.

| What | Before | With it |
| --- | --- | --- |
| 10 MB of text (ms) | 118 (97 to 141) | 110 (97 to 117) |
| 10 MB of colour (ms) | 161 (151 to 170) | 155 (137 to 167) |
| 10 MB of jumps (ms) | 116 (110 to 123) | 112 (104 to 135) |
| Memory before anything has scrolled (KB) | 320 | 320 |
| Memory after 10 MB of text (KB) | 11520 | 11524 |
| Memory when they are full (KB) | 33176 | 33180 |
| A notch of the wheel up, its picture too (processor time, ms) | 0.15 | 0.15 |
| The same in one line of 1 MB (ms) | 0.1 | 0.6 |
| The program (bytes) | 188688 | 195760 |

`sizes.sh` gives the processor time for another width, the mean of 40:

| Saved lines | At the bottom (ms) | Scrolled back to the oldest (ms) | Memory before and after (KB) |
| --- | --- | --- | --- |
| 10 MB of text | 0.2 to 0.5 | 2.8 | 11520, 12076 |
| 32 MB, full, of the docs' long lines | 0.2 | 10.5 | 33184, 33744 |

Scrolled back, all rows below are counted again for the number in the corner:
580,000 lines at 18 ns. The processor's time is counted in steps of 10 ms, so
the smallest numbers are no better than 0.25 ms. The memory after is with a
window that was 1,000 rows high for a while.

## What the lines above the screen cost

The program just before them (d68d08c), with them, and with `--back 0`, taking
turns, the middle one of 7.

| What | Before | With them | `--back 0` |
| --- | --- | --- | --- |
| 10 MB of text (ms) | 82 (71 to 88) | 99 (86 to 127) | 80 (74 to 84) |
| 10 MB of colour (ms) | 108 (104 to 126) | 133 (116 to 153) | 107 (91 to 146) |
| 10 MB of jumps (ms) | 104 (101 to 112) | 96 (92 to 109) | 102 (94 to 122) |
| 50 MB of text, which fills them (ms) | 388 (372 to 428) | 484 (434 to 553) | 411 (386 to 470) |
| Memory before anything has scrolled (KB) | 288 | 316 | 304 |
| Memory after 10 MB of text (KB) | 336 | 11516 | 352 |
| Memory when they are full (KB) | 336 | 33176 | 352 |
| The program (bytes) | 176280 | 188456 | |

## What the clipboard cost

jpterm as it was in part 5 (689cce1, measured then), just before the clipboard
(d6c0c00) and with it (be54272), the last two one after the other on the same
day, after an upgrade of the system (glibc 2.43 to 2.44).

| What | Part 5 | Before the clipboard | With it |
| --- | --- | --- | --- |
| Until the program runs (ms) | 1 (1 to 2) | 1 (1 to 1) | 2 (2 to 2) |
| 10 MB of text (ms) | 78 (74 to 86) | 78 (71 to 81) | 79 (71 to 80) |
| 10 MB of colour (ms) | 95 (90 to 101) | 100 (88 to 112) | 94 (90 to 101) |
| 10 MB of jumps (ms) | 103 (102 to 108) | 92 (88 to 93) | 95 (92 to 104) |
| Memory of its own (KB) | 304 (304 to 308) | 316 (312 to 320) | 336 (336 to 340) |
| A minute of nothing: times awake | 0 | 0 | 0 |
| The program (bytes) | 148288 | 149704 | 173280 |

What it does not say:

- jpterm draws at most 60 pictures a second and leaves out what was gone
  before the next one. xterm draws far more of it, which is most of the
  difference with colours: it waits for the server there.
- xterm does much that jpterm does not: telling programs about the mouse,
  input methods, fonts of every kind. Its memory has that in it.
- "Until the program runs" is not until the window can be seen.
- Xvfb draws in memory. On a real screen the server's part is another.

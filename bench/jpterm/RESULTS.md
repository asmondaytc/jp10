# jpterm beside xterm

`sh bench/jpterm/run.sh FOLDER` on an AMD Ryzen 5 5600X, Linux 7.3.9, xterm
414, with nothing else running (2026-12-23). Both in one Xvfb, 80 by 24, in
the font 9x18, xterm with its settings as they come. The middle one of 5,
with the least and the most.

| What | jpterm | xterm |
| --- | --- | --- |
| Until the program runs (ms) | 2 (2 to 2) | 29 (28 to 30) |
| 10 MB of text (ms) | 79 (71 to 80) | 308 (287 to 314) |
| Its processor time for that (ms), text | 60 (50 to 60) | 310 (290 to 320) |
| 10 MB of colour (ms) | 94 (90 to 101) | 5134 (5114 to 5168) |
| Its processor time for that (ms), colour | 90 (80 to 90) | 2140 (2120 to 2170) |
| 10 MB of jumps (ms) | 95 (92 to 104) | 690 (668 to 696) |
| Its processor time for that (ms), jumps | 90 (80 to 90) | 440 (430 to 460) |
| Memory of its own (KB) | 336 (336 to 340) | 6972 (6960 to 7048) |
| Memory with what is shared (KB) | 336 (336 to 340) | 13792 (13644 to 13824) |
| A minute of nothing: processor time (ms) | 0 | 0 |
| A minute of nothing: times awake | 0 | 0 |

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
- xterm does much that jpterm does not: scrolling back, telling programs about
  the mouse, input methods, fonts of every kind. Its memory has that in it.
- "Until the program runs" is not until the window can be seen.
- Xvfb draws in memory. On a real screen the server's part is another.

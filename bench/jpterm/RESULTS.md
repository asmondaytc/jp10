# jpterm beside xterm

`sh bench/jpterm/run.sh FOLDER` on an AMD Ryzen 5 5600X, Linux 7.3.9, xterm
414, with nothing else running (2026-12-23). Both in one Xvfb, 80 by 24, in
the font 9x18, xterm with its settings as they come. The middle one of 5,
with the least and the most.

| What | jpterm | xterm |
| --- | --- | --- |
| Until the program runs (ms) | 1 (1 to 2) | 30 (28 to 47) |
| 10 MB of text (ms) | 78 (74 to 86) | 305 (296 to 316) |
| Its processor time for that (ms), text | 60 (50 to 70) | 310 (300 to 320) |
| 10 MB of colour (ms) | 95 (90 to 101) | 5256 (5230 to 5324) |
| Its processor time for that (ms), colour | 80 (80 to 90) | 2180 (2160 to 2210) |
| 10 MB of jumps (ms) | 103 (102 to 108) | 706 (695 to 713) |
| Its processor time for that (ms), jumps | 90 (90 to 90) | 450 (440 to 460) |
| Memory of its own (KB) | 304 (304 to 308) | 6876 (6844 to 6900) |
| Memory with what is shared (KB) | 304 (304 to 308) | 13420 (13340 to 13496) |
| A minute of nothing: processor time (ms) | 0 | 0 |
| A minute of nothing: times awake | 0 | 0 |

What it does not say:

- jpterm draws at most 60 pictures a second and leaves out what was gone
  before the next one. xterm draws far more of it, which is most of the
  difference with colours: it waits for the server there.
- xterm does much that jpterm does not: scrolling back, the clipboard, the
  mouse, input methods, fonts of every kind. Its memory has that in it.
- "Until the program runs" is not until the window can be seen.
- Xvfb draws in memory. On a real screen the server's part is another.

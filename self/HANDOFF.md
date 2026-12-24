# Handoff

Claude CLI takes over `selfhost` from here. The worktree is `/home/ted/development/jp10-self`. Do not push. New translator code stays under `self/`. Do not change `src/`, `lib/`, `docs/`, or `tests/` except by merging main. Build with this tree's `./jp10`. Do not rebuild `./jp10` while `make check` or `make test` is running.

## Where slice 4 stands

Piece 1, the library loader, is done.

Piece 2 is straight-line programs, the listing, and the `.s`. Its stop is 37,960 words, four times the 9,490 C words, measured by `sh self/size.sh` from `1143b7a`. Comments are out, blank lines are dropped, and a word is text separated by spaces. Count `self/check.j10` and `self/sh.j10` together. Do not use `wc`.

Piece 3, control flow, is done: `if`, loops, the conditional jumps, `break`, `continue`, calls of JP10 functions, `print`, `preserve` and `restore`, and `asm` blocks. Its stop is 6,700 words, measured from `b431843`, and 4,962 are used. Fixes to piece 2 made since are their own commits, and count to piece 2, which is at 14,568 with calls of C. Linking a C program with gcc, 516 words, counts to piece 6. The listing: 1009 files, 988 matched, 21 later, none failed; 744 of the matched are files `./jp10` refuses. The `.s`: 154 matched, to the byte, and 12 built-later.

`self/SLICE4.md` has the milestone write-ups. The scratch folder is ignored by `b3557ba`.

## Still later

Only decimals are later: an instruction on one, and a call that takes or gives one.

`return`, and the `ret` at the end of a function that returns, are in, as of `d2b4365`. `start` still has no `ret`. A function marked `never` has no `ret`. A bare `return` at the end of the body is only the label and `ret`. A `return` that is not last is `jmp .Lname_exit`. A value moves into the result register first. A named stack is given back with `addq` before that `ret`.

The frame is the slots of C's arguments, those of `preserve`, and then the named stack, rounded up to 8 bytes. In a program that uses C, `start` is `main`, and every frame is 8 past a multiple of 16.

Decimals (`addsd` and the rest) are piece 4. `--check` and the test build are piece 5. The rest of the build driver is piece 6. `self/check build` still uses `system`, as the C tool does.

## What blocks the most files

Of the 186 files C accepts and that were later before control flow, 134 are programs and 52 libraries. A program's `.s` also has every library function it reaches, so the first construct in the file says little. Taking one more construct at a time, the files whose listing and `.s` could match are:

| With | Programs | Programs, listing only | Libraries |
|---|---|---|---|
| control flow (in) | 10 | 10 | 2 |
| + calls of JP10 functions (in) | 22 | 65 | 4 |
| + `preserve` (in) | 27 | 80 | 6 |
| + `imul`, `fit`, `div` (in) | 64 | 108 | 35 |
| + C calls and `asm` (in) | 74 | 121 | 43 |
| + decimals | 134 | 134 | 52 |

This was read from the source, not run. The first three rows came out exactly.

## Traps

`self/check.j10`'s `lowers` decides whether a function is emitted. `is_lowered` in `self/atest.sh` must allow the same lines. A file the harness compares, and the emitter skips, comes out as an empty function and fails. `lowers` does not see decimals in an `if`; the harness leaves those files out. A function of a library that `lowers` refuses is missing from the `.s`, so `ld` fails; `libs_lowered` in `self/atest.sh` finds those programs, and counts them as `built-later`.

A `regs` or `stack` line may continue on the next line. The harness also skips any code line that contains `:`. That is wider than a real continuation.

`mov name(` is a call, not a `mov`.

Register numbers in this checker are not the C enum. `rax` is 0, then `rbx`, `rcx`, `rdx`, `rsi`, `rdi`, `rbp`, `rsp`, then `r8` through `r15`.

There is no `else if`. `cmp a, b` then `jge break` breaks when `b >= a`. `jge { }` skips the block when the condition is true.

`neg` and `fit` are reserved. A local cannot use those names.

`via rdx` is required on many stack-to-stack moves. The checker also rejects a `via` the line does not need.

`start` has no `changes` line. A preserved register must not also be listed in `changes`. A global that is read belongs in `uses`, and one that is written in `changes`, for the function and every caller.

A named result is `returns rax n: i64`. The statement is then a bare `return`, after `mov VALUE, n`. `returns rax i64`, with no name, allows `return 9`. A value that is already in the result register, at the same width, emits no `mov`.

The last `return` emits no `jmp`: `drop_jump` takes it back, and the `.loc` with it when nothing else is on that line.

`idiv` is the signed division and `div` the unsigned one.

A function that calls itself only gets a warning for a register in `changes` that nothing but that call destroys: `preserve` it instead.

`gas_on` is 0 for a listing printed at once, 1 for a `.s` in `gasb`, 2 for a listing in `gasb`.

Set `TMPDIR` to the relative path `self/scratch`. An absolute path under the repo makes `where` look later: C strips a prefix of the current directory, and this checker does not. Do not put scratch in `/tmp`. Do not write `tests/out/` or `/tmp` while `make check` or `make test` runs. `self/scratch/` is gitignored.

`sh self/test.sh` is the gate before every commit that stays under `self/`. It runs `rtest.sh`, `ptest.sh`, `ctest.sh` and `atest.sh`, the last two in parts, 4 at once; `JP10_JOBS=2` while the other CLI runs its tests. The totals are the same for any number of jobs. `sh self/broken.sh` breaks one line at a time, and each has to fail its test; run it before the last commit of each piece, and after changing a function it names, and report its count. `sh self/fuzz.sh c 3000` and `sh self/fuzz.sh math 3000` compare random programs, in a few seconds each; run them after a change to what a call or an instruction becomes. `self/check.j10` must build with nothing on stderr. `make check` is for a merge of main or a commit outside `self/`, with `JP10_JOBS=4` and file descriptors 3 through 255 closed. `make test` is before the last commit of a slice and before every push or tag. A skip is not a pass. The usual skips are the three nasmkit dupe tests.

Commits are one sentence, plus a why paragraph when it helps. No `Co-Authored-By` line. The author on this branch is Ted, `asmonday.tc@gmail.com`.

A piece that passes its stop is reported and not committed.

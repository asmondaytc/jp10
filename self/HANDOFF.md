# Handoff

Claude CLI takes over `selfhost` from here. The worktree is `/home/ted/development/jp10-self`. Do not push. New translator code stays under `self/`. Do not change `src/`, `lib/`, `docs/`, or `tests/` except by merging main. Build with this tree's `./jp10`. Do not rebuild `./jp10` while `make check` or `make test` is running.

## Where slice 4 stands

Piece 1, the library loader, is done.

Piece 2 is straight-line programs, the listing, and the `.s`. Its stop is 37,960 words, four times the 9,490 C words, measured by `sh self/size.sh` from `1143b7a`. Comments are out, blank lines are dropped, and a word is text separated by spaces. Count `self/check.j10` and `self/sh.j10` together. Do not use `wc`.

Milestone 3 of that piece is `23b656f` (`self: WIP assemble a straight-line program`). At that commit the growth was 2,860 lines, 10,433 words, 82,132 characters in `self/check.j10`, plus `self/sh.j10` at 23 words: 10,456 words, under the stop by 27,504. The listing then was 974 files, 479 matched, 495 later, 28 built, none failed.

HEAD is `d2b4365` (`self: WIP assemble a return`), one commit later. `sh self/size.sh` now: `self/check.j10` is 30,536 lines, 122,118 words, 912,749 characters, against 27,489 lines, 110,982 words, 824,635 characters at `1143b7a`. That is 3,047 lines, 11,136 words, 88,114 characters. `self/sh.j10` is still 5 lines, 23 words, 170 characters. Together 11,159 words, under the stop by 26,801. The listing after that commit: 974 files, 532 matched, 442 later, 28 built, none failed. Checker 974 matched, later-accept 0, regs later 0.

`self/SLICE4.md` has the milestone write-ups. The scratch folder is ignored by `b3557ba`.

## Still later

`imul`, `div`, and `fit` are later. An odd index already emits `imulq $scale, %reg, %reg`. That is not the `imul` instruction.

A call that is not a system call is later, including `mov name(...)`.

`return`, and the `ret` at the end of a function that returns, are in, as of `d2b4365`. `start` still has no `ret`. A function marked `never` has no `ret`. A bare `return` at the end of the body is only the label and `ret`. A `return` that is not last is `jmp .Lname_exit`. A value moves into the result register first. A named stack is given back with `addq` before that `ret`.

`preserve` and `restore` are later. The frame is only the named stack, rounded up to 8 bytes. The C call's outgoing area is not in the frame, and neither are preserve slots. `stack_base` is treated as 0.

Control flow is later. `if`, `loop`, `break`, `continue`, and the conditional jumps are piece 3 in `self/SLICE4.md` (`lower.c` lines 2121–2632, stop 6,700), not started. `return` was brought forward into piece 2. The plan still lists it in piece 3.

Decimals (`addsd` and the rest) are piece 4. `--check` and the test build are piece 5. The rest of the build driver is piece 6. `self/check build` still uses `system`, as the C tool does.

## What blocks the most files

This is the count of the 495 later files at `23b656f`, the first disallowed line in each file. No new run was made for this note.

A non-syscall `call` is first in 88 files. `return` was first in 85, and `d2b4365` then matched the 53 of those whose code was otherwise straight and which call a system call. The listing went from 495 later to 442 later. `loop` is first in 47, `mov` of a call in 36, `if` in 35, `je` in 29, `preserve` in 29, `idiv` in 29, `asm` in 24, `imul` in 14, `fit` in 11. `div` is first in 3. Eleven files are libraries rather than programs. Three have no system call in the body.

Of those, 86 files contain no disallowed construct beyond a non-syscall `call` or `mov name(...)`. Twenty-nine of them assemble. Most of those 29 call a library function whose own body has loops (`print` is the common one). Turning `call` on in `self/atest.sh` before those bodies are lowered makes the comparison fail. Sixteen of the 86 call only a function in the same file.

Taken one construct at a time, the non-syscall call is the largest item still later. Taken as a group, `if`, `loop`, and the jumps are first in more files than `call` alone: `loop` 47, `if` 35, `je` 29, plus the smaller jumps. The C outgoing area was not counted on its own.

## Traps

`self/check.j10`'s `syscall_only` decides whether a function is emitted. The name is historical. It allows a system call, the straight-line instructions, and `return`. `self/atest.sh` must allow the same lines. A file the harness compares, and the emitter skips, comes out as an empty function and fails.

The harness requires a program and at least one system call. A library stays later. A straight file with no system call stays later.

A `regs` or `stack` line may continue on the next line. The harness also skips any code line that contains `:`. That is wider than a real continuation.

`mov name(` is a call, not a `mov`.

Register numbers in this checker are not the C enum. `rax` is 0, then `rbx`, `rcx`, `rdx`, `rsi`, `rdi`, `rbp`, `rsp`, then `r8` through `r15`.

There is no `else if`. `cmp a, b` then `jge break` breaks when `b >= a`. `jge { }` skips the block when the condition is true.

`neg` and `fit` are reserved. A local cannot use those names.

`via rdx` is required on many stack-to-stack moves. The checker also rejects a `via` the line does not need.

`start` has no `changes` line. A preserved register must not also be listed in `changes`. A global that is read belongs in `uses`, and one that is written in `changes`, for the function and every caller.

A named result is `returns rax n: i64`. The statement is then a bare `return`, after `mov VALUE, n`. `returns rax i64`, with no name, allows `return 9`. A value that is already in the result register, at the same width, emits no `mov`.

The last `return` emits no `jmp`. `gas_func` must not print `.loc` for a line whose only statement is that bare final `return`. The `.s` would otherwise have a `.loc` and no instruction. That skip is the `quiet` loop in `gas_func`.

`idiv` showed up as a source word (29 files, and 2 of the 24 that have nothing else assemble: `tests/checks/div_overflow.j10` and `tests/checks/div_overflow8.j10`). The instruction in the language is `div`. Look at one of those files before treating `idiv` as `div`.

Set `TMPDIR` to the relative path `self/scratch`. An absolute path under the repo makes `where` look later: C strips a prefix of the current directory, and this checker does not. Do not put scratch in `/tmp`. Do not write `tests/out/` or `/tmp` while `make check` or `make test` runs. `self/scratch/` is gitignored.

`sh self/test.sh` is the gate before every commit that stays under `self/`. `self/check.j10` must build with nothing on stderr. `make check` is for a merge of main or a commit outside `self/`, with `JP10_JOBS=4` and file descriptors 3 through 255 closed. `make test` is before the last commit of a slice and before every push or tag. A skip is not a pass. The usual skips are the three nasmkit dupe tests.

Commits are one sentence, plus a why paragraph when it helps. No `Co-Authored-By` line. The author on this branch is Ted, `asmonday.tc@gmail.com`.

A piece that passes its stop is reported and not committed.

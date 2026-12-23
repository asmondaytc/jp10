# Slice 4

The lowering, the writer and the build driver. `src/lower.c` is 14,358 words with comments and 10,391 without. `src/write.c` is 3,645 with comments and 2,594 without. The stops below use `sh self/size.sh`: a comment is removed, a blank line is dropped, and a word is text separated by spaces. Four times that count is the stop. The language stays as it is. Awkward rules are counted in each piece, not proposed as changes.

Main `d6c0c00` is merged as `011af68`. `make check` after that merge: 2607 passed, 0 failed, 4 skipped. The three nasmkit dupes skips, and `apps/jpterm/jpwide.j10`, which needs the glibc locale data `widths.sh` was made from. A skip is not a pass. `make test` was not run.

A file's assembly matches only when every construct in it is lowered and spelled. The smallest programs in the suite are a string and two system calls, as in `tests/hello.j10`. The straight-line work is one piece for that reason. Declaration-only files are its first matches, then the system-call programs, then the rest. Each of those is a milestone: a WIP commit, and a line here saying what matches and what is next.

`jp10 run` matches the C. The C runs the program with `system`. `lib/process` would wait for the process group and stop it when JP10 is stopped, which is what `build` already does. That change goes into the C on main first. Until then the JP10 version uses the same `system` path.

## Pieces

1. The library loader, `main.c` lines 60–397. 1,227 words. The stop is 4,908. The 13 loader errors, and the 21 where and public runs, match here. The stack-size file stays later.
2. Straight-line programs, the listing, and the `.s`. `lower.c` lines 1–434, 560–1182, 1504–2120 and 2634–3102, `write.c` except lines 435–524, and the `asm` command at `main.c` lines 1153–1203. 9,490 words. The stop is 37,960. Milestones: declaration-only files, then `tests/hello.j10` and the other system-call programs, then the rest. The stack-size error matches in this piece, because `jp10 check` runs the lowerer.
3. `if`, loops, `break`, `continue`, `preserve` and `return`. `lower.c` lines 2121–2632. 1,675 words. The stop is 6,700.
4. Decimals. `lower.c` lines 1183–1502. 1,253 words. The stop is 5,012.
5. `--check` and the test build. `lower.c` lines 436–558 and `write.c` lines 435–524. 727 words. The stop is 2,908. The `test_build` and `check_build` arms inside earlier functions are counted with those functions in piece 2. This piece turns the flags on.
6. The build driver. `main.c` lines 399–417, 419–873 and 1205–1243. 2,047 words. The stop is 8,188. The work folder is `jp10-build-XXXXXX`. A program is written beside the source only when that path is missing or is a program JP10 made. The folder goes on the normal way out, on an error, and on every signal that stops JP10. `as`, `ld` and `gcc` are waited for as a group, through `lib/process`.

Together 16,419 words. Four times that is 65,676. Pieces 2 through 5 are all of `lower.c` and all of `write.c`.

## The comparison

`self/test.sh` compares `./jp10 asm` with the JP10 translator on every file the checker uses: stdout, stderr, status, and the `.s` a build writes. The `.s` is copied by a stand-in `as` at the front of `PATH`, which then runs the real `as`. A file that needs a construct this piece has not lowered is later. A file whose constructs are in the piece, and which differs, is a failure. The slice is finished when nothing is later, the translator builds itself, and for that source `asm` and the `.s` match the C translator.

## Piece 1

The loader is in. A library already being read is the cycle error. A name with a copy in the program's folder and a different copy that comes with JP10 is the two-libraries error. A name in neither place is the missing-library error, and `ncurses` has its own text. A program found in the program's folder is not a library. After the uses of a program, a library reached only through another library is the "needs use" error. `where` and `names` still refuse a library before reading its uses. `check`, `public` and `regs` still accept one.

The growth since `d63b51e` is 507 lines, 2,054 words, 14,604 characters. That is 1.67 times the 1,227-word slice. The stop is 4,908 words, so this piece is under it by 2,854. The whole checker is 27,489 lines, 110,982 words, 824,635 characters.

`./jp10 check self/check.j10` and `./jp10 build self/check.j10` both finished with nothing on stderr. `sh self/test.sh`: reader 1012 files, parser 965, checker 968 files, 967 matched, none failed, strict 229, later-accept 1, later-differ 0, padding-only 0, later-warn 0. The one later file is the stack-size error. where and public: none failed, none later. regs: none failed, 1 later, the same stack-size file.

No `else if`. The tests for "both files exist" and "neither file exists" are two nested `if`s where C writes `&&`.

## Piece 2 milestones

Declaration-only files: not started.

`tests/hello.j10` and the other system-call programs: not started.

The rest of the straight-line files: not started.

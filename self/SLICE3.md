# Slice 3

The checks are `src/check.c` and `src/regcheck.c`. Each piece is measured with `sh self/size.sh` against its own C, comments left out. The language stays as it is. Awkward rules are counted here, not proposed as changes.

## Pieces

1. Names, types, declarations, c and callback lines, locals. Done below.
2. Constants and struct layout. Done below.
3. Places. Done below.
4. Instructions. Done below.
5. Decimals. Done below.
6. if and calls. Done below.
7. print, return, preserve, asm and blocks. Done below.
8. uses, changes, library and reached warnings. Library names and the uses walk are below. Reached warnings are 8b, below, with their own stop.
9. jp10 names, where, places and public. Names are below. A later shorten of that walk is under the names stop. Where and public are 9b, below, with their own stop.
10. The register walk. Notes, the merge, the flag check, stack places, preserve and restore, one instruction, an asm block, a test, a call, the two sides of a jump, one statement, and the walk of a whole function are below. place_funcs calls it after check_vars. A c function gets the result register and the caller-saved changes. The checker part is done. Fourteen checker files and twenty-one where and public runs are left for the slices that port `main.c` and `lower.c`.
11. The register report. The state as text, and the report of one line or every line, are below. `note_keep` records a line and the walk does not call it. The words on a jump are the short form.

## Piece 1

`self/check.j10` against `src/check.c` from the type helpers through `collect_locals` (lines 37–1054).

| | lines | words | characters |
|---|---:|---:|---:|
| `self/check.j10` | 3,664 | 13,874 | 104,176 |
| the C slice | 804 | 4,187 | 34,668 |

That is 3.31 times the words. Four times this slice is about 16,700 words, so the piece is under the stop by about 2,900 words.

The parser now lives in the library `self/ptree.j10`: 8,094 lines, 31,217 words, 237,783 characters. The stop for that file is about 40,500 words or 353,000 characters. `self/parse` is the dump program, 114 words.

`sh self/ctest.sh` compared 913 files with `./jp10 check`. 460 matched and none failed. 435 files the C rejects belong to later pieces. Three differ and are later: two missing libraries, and one public name that clashes with `lib/print.j10`. Fifteen accepted files are left out of the strict set. Two warn only about struct padding. Thirteen warn only about a later check: a use or change the body never touches, a line that cannot run, or a pointer stepped by the wrong number of bytes.

## Awkward counts

These are counts inside `self/check.j10`, comments left out. The one-operation lines are the logic. The contract, register and `preserve` lines sit outside that. The last two rows are inside the logic, so their words are also in the one-operation row.

| | count | words |
|---|---:|---:|
| one operation a line | 2,091 lines | 8,703 |
| `regs` and `stack` | 369 lines | 1,363 |
| `uses`, `changes`, `returns` | 171 lines | 829 |
| `preserve` | 76 lines | 394 |
| a call moved into a name, then tested | 94 pairs | 942 |
| `if` where C would write `else if` | 44 in 20 chains | |

There is no `else if`. The C slice has 4. The checker adds no parallel arrays. The word tables stay in the parser library.

## Piece 2

The growth of `self/check.j10` since piece 1, against `src/check.c` from `make_num` through `check_consts_and_data` (lines 1070–1664).

| | lines | words | characters |
|---|---:|---:|---:|
| the growth since piece 1 | 1,417 | 6,168 | 44,339 |
| the C slice | 503 | 2,613 | 21,985 |

That is 2.36 times the words. Four times this slice is about 10,500 words, so the piece is under the stop by about 4,300 words.

The whole checker is 5,081 lines, 20,042 words, 148,515 characters.

The parser library `self/ptree.j10` is 8,108 lines, 31,246 words, 238,122 characters. The checker fields sit at the end of the public structs, and the dump prints the same fields as before. The stop for that file is about 40,500 words or 353,000 characters. `sh self/ptest.sh` agreed on 946 files.

`sh self/ctest.sh` compared 913 files with `./jp10 check`. 508 matched and none failed. 389 files the C rejects belong to later pieces. Three differ and are later: two missing libraries, and one public name that clashes with `lib/print.j10`. Thirteen accepted files are left out of the strict set. Each warns only about a later check: a use or change the body never touches, a line that cannot run, or a pointer stepped by the wrong number of bytes. Struct padding matches the C checker.

### Awkward counts

These are counts inside the whole `self/check.j10`, comments left out, by the same reading as piece 1. The one-operation lines are the logic. The contract, register and `preserve` lines sit outside that. The last two rows are inside the logic, so their words are also in the one-operation row.

| | count | words |
|---|---:|---:|
| one operation a line | 2,967 lines | 13,167 |
| `regs` and `stack` | 532 lines | 1,939 |
| `uses`, `changes`, `returns` | 209 lines | 988 |
| `preserve` | 96 lines | 491 |
| a call moved into a name, then tested | 127 pairs | 1,260 |
| `if` where C would write `else if` | 85 in 41 chains | |

The growth since piece 1, same reading:

| | count | words |
|---|---:|---:|
| one operation a line | 876 lines | 4,464 |
| `regs` and `stack` | 163 lines | 576 |
| `uses`, `changes`, `returns` | 38 lines | 159 |
| `preserve` | 20 lines | 97 |
| a call moved into a name, then tested | 33 pairs | 318 |
| `if` where C would write `else if` | 41 in 21 chains | |

There is no `else if`. This C slice has none. The checker adds no parallel arrays. The word tables stay in the parser library.

## Piece 3

The growth of `self/check.j10` since piece 2, against `src/check.c` from `add_use` through `resolve` (lines 1671–2337).

| | lines | words | characters |
|---|---:|---:|---:|
| the growth since piece 2 | 2,582 | 10,150 | 75,550 |
| the C slice | 561 | 2,855 | 22,468 |

That is 3.56 times the words. Four times this slice is about 11,400 words, so the piece is under the stop by about 1,300 words.

The whole checker is 7,663 lines, 30,192 words, 224,065 characters.

`sh self/ctest.sh` compared 913 files with `./jp10 check`. 556 matched and none failed. Of the files the C accepts, 158 are in the strict set. 339 files the C rejects belong to later pieces. Five differ and are later: a minus sign in front of a text name in a call, an undeclared name in a call, two missing libraries, and one public name that clashes with `lib/print.j10`. Thirteen accepted files are left out of the strict set. Each warns only about a later check: a use or change the body never touches, a line that cannot run, or a pointer stepped by the wrong number of bytes. Struct padding matches the C checker.

### Awkward counts

These are counts inside the whole `self/check.j10`, comments left out, by the same reading as piece 1. The one-operation lines are the logic. The contract, register and `preserve` lines sit outside that. The last two rows are inside the logic, so their words are also in the one-operation row.

| | count | words |
|---|---:|---:|
| one operation a line | 4,559 lines | 20,248 |
| `regs` and `stack` | 874 lines | 3,102 |
| `uses`, `changes`, `returns` | 280 lines | 1,302 |
| `preserve` | 129 lines | 648 |
| a call moved into a name, then tested | 184 pairs | 1,857 |
| `if` where C would write `else if` | 124 in 65 chains | |

The growth since piece 2, same reading:

| | count | words |
|---|---:|---:|
| one operation a line | 1,592 lines | 7,081 |
| `regs` and `stack` | 342 lines | 1,163 |
| `uses`, `changes`, `returns` | 71 lines | 314 |
| `preserve` | 33 lines | 157 |
| a call moved into a name, then tested | 57 pairs | 597 |
| `if` where C would write `else if` | 39 in 24 chains | |

There is no `else if`. This C slice has 4. The checker adds no parallel arrays. The word tables stay in the parser library.

## Piece 4

The growth of `self/check.j10` since piece 3, against `src/check.c` from `constant_too_big` through `assign_scratch` (lines 2338–2982).

| | lines | words | characters |
|---|---:|---:|---:|
| the growth since piece 3 | 2,036 | 9,381 | 66,173 |
| the C slice | 534 | 3,235 | 26,390 |

That is 2.90 times the words. Four times this slice is about 12,900 words, so the piece is under the stop by about 3,600 words.

The whole checker is 9,699 lines, 39,573 words, 290,238 characters. `self/ptree.j10` was not edited.

`sh self/ctest.sh` compared 920 files with `./jp10 check`. 643 matched and none failed. Of the files the C accepts, 161 are in the strict set. 255 files the C rejects belong to later pieces. Ten differ and are later: a minus sign in front of a text name in a call, an undeclared name in a call, seven missing libraries (markdown three times, and mdundo, mdfile, wallgrid and mylib), and one public name that clashes with `lib/print.j10`. Twelve accepted files are left out of the strict set. Each warns only about a later check: a use or change the body never touches, or a line that cannot run. A pointer stepped by the wrong number of bytes matches the C checker, and so does struct padding.

### Awkward counts

These are counts inside the whole `self/check.j10`, comments left out, by the same reading as piece 1. The one-operation lines are the logic. The contract, register and `preserve` lines sit outside that. The last two rows are inside the logic, so their words are also in the one-operation row.

| | count | words |
|---|---:|---:|
| one operation a line | 5,933 lines | 27,803 |
| `regs` and `stack` | 1,086 lines | 3,830 |
| `uses`, `changes`, `returns` | 319 lines | 1,488 |
| `preserve` | 149 lines | 741 |
| a call moved into a name, then tested | 276 pairs | 2,880 |
| `if` where C would write `else if` | 174 in 97 chains | |

The growth since piece 3, same reading:

| | count | words |
|---|---:|---:|
| one operation a line | 1,374 lines | 7,555 |
| `regs` and `stack` | 212 lines | 728 |
| `uses`, `changes`, `returns` | 39 lines | 186 |
| `preserve` | 20 lines | 93 |
| a call moved into a name, then tested | 92 pairs | 1,023 |
| `if` where C would write `else if` | 50 in 32 chains | |

There is no `else if`. This C slice has 4. The checker adds no parallel arrays. The word tables stay in the parser library.

## Piece 5

The growth of `self/check.j10` since piece 4, against `src/check.c` from `sse_size` through `check_decimal_op` (lines 2977–3275).

| | lines | words | characters |
|---|---:|---:|---:|
| the growth since piece 4 | 769 | 3,639 | 27,633 |
| the C slice | 252 | 1,673 | 13,446 |

That is 2.18 times the words. Four times this slice is about 6,700 words, so the piece is under the stop by about 3,100 words.

The whole checker is 10,468 lines, 43,212 words, 317,871 characters. `self/ptree.j10` was not edited.

`sh self/ctest.sh` compared 920 files with `./jp10 check`. 670 matched and none failed. Of the files the C accepts, 161 are in the strict set. 228 files the C rejects belong to later pieces. Ten differ and are later: a minus sign in front of a text name in a call, an undeclared name in a call, seven missing libraries (markdown three times, and mdundo, mdfile, wallgrid and mylib), and one public name that clashes with `lib/print.j10`. Twelve accepted files are left out of the strict set. Each warns only about a later check: a use or change the body never touches, or a line that cannot run. A pointer stepped by the wrong number of bytes matches the C checker, and so does struct padding.

### Awkward counts

These are counts inside the whole `self/check.j10`, comments left out, by the same reading as piece 1. The one-operation lines are the logic. The contract, register and `preserve` lines sit outside that. The last two rows are inside the logic, so their words are also in the one-operation row.

| | count | words |
|---|---:|---:|
| one operation a line | 6,481 lines | 30,822 |
| `regs` and `stack` | 1,141 lines | 4,024 |
| `uses`, `changes`, `returns` | 329 lines | 1,532 |
| `preserve` | 154 lines | 762 |
| a call moved into a name, then tested | 311 pairs | 3,249 |
| `if` where C would write `else if` | 186 in 103 chains | |

The growth since piece 4, same reading:

| | count | words |
|---|---:|---:|
| one operation a line | 548 lines | 3,019 |
| `regs` and `stack` | 55 lines | 194 |
| `uses`, `changes`, `returns` | 10 lines | 44 |
| `preserve` | 5 lines | 21 |
| a call moved into a name, then tested | 35 pairs | 369 |
| `if` where C would write `else if` | 12 in 6 chains | |

There is no `else if`. This C slice has 10. The checker adds no parallel arrays. The word tables stay in the parser library.

## Piece 6

The growth of `self/check.j10` since piece 5, against `src/check.c` from the if pass through `check_dest` (lines 3277–3761).

| | lines | words | characters |
|---|---:|---:|---:|
| the growth since piece 5 | 1,408 | 6,936 | 47,984 |
| the C slice | 412 | 2,522 | 21,323 |

That is 2.75 times the words. Four times this slice is about 10,100 words, so the piece is under the stop by about 3,150 words. The call driver at lines 4300–4381 is 293 words and is what runs these checks. Print, the shape of a return, stack arguments and carry stay for the next piece. Four times the slice and that driver together is about 11,300 words, and the piece is under that stop too.

The whole checker is 11,876 lines, 50,148 words, 365,855 characters. `self/ptree.j10` was not edited.

`sh self/ctest.sh` compared 942 files with `./jp10 check`. 768 matched and none failed. Of the files the C accepts, 191 are in the strict set. 158 files the C rejects belong to later pieces. Four differ and are later: `start` cannot return, `printf` takes at least one argument, a return of no value from a function with no result, and one public name that clashes with `lib/print.j10`. Twelve accepted files are left out of the strict set. Each warns only about a later check: a use or change the body never touches, or a line that cannot run. A pointer stepped by the wrong number of bytes matches the C checker, and so does struct padding. A library that lives in `apps/` or `games/`, including the libraries of `apps/mdedit`, is copied beside the program for both checkers. None is left missing.

### Awkward counts

These are counts inside the whole `self/check.j10`, comments left out, by the same reading as piece 1. The one-operation lines are the logic. The contract, register and `preserve` lines sit outside that. The last two rows are inside the logic, so their words are also in the one-operation row.

| | count | words |
|---|---:|---:|
| one operation a line | 7,417 lines | 36,349 |
| `regs` and `stack` | 1,331 lines | 4,664 |
| `uses`, `changes`, `returns` | 357 lines | 1,650 |
| `preserve` | 166 lines | 819 |
| a call moved into a name, then tested | 343 pairs | 3,570 |
| `if` where C would write `else if` | 210 in 118 chains | |

The growth since piece 5, same reading:

| | count | words |
|---|---:|---:|
| one operation a line | 936 lines | 5,527 |
| `regs` and `stack` | 190 lines | 640 |
| `uses`, `changes`, `returns` | 28 lines | 118 |
| `preserve` | 12 lines | 57 |
| a call moved into a name, then tested | 32 pairs | 321 |
| `if` where C would write `else if` | 24 in 15 chains | |

There is no `else if`. This C slice has none. The call driver has one. The checker adds no parallel arrays. The word tables stay in the parser library.

## Piece 7

The growth of `self/check.j10` since piece 6, against the new work in `src/check.c`: print through `check_carry` (lines 3765–4298) and `check_return_form` through `check_block` (lines 4385–4726). The call driver between them was counted in piece 6.

| | lines | words | characters |
|---|---:|---:|---:|
| the growth since piece 6 | 2,497 | 10,345 | 81,164 |
| print through `check_carry` | 441 | 2,067 | 17,257 |
| `check_return_form` through `check_block` | 297 | 1,497 | 12,993 |
| the two slices together | 738 | 3,564 | 30,250 |

That is 2.90 times the words. Four times these slices is about 14,300 words, so the piece is under the stop by about 3,900 words. The call driver at lines 4300–4381 is 293 words and stays in piece 6. The piece was kept whole.

The whole checker is 14,373 lines, 60,493 words, 447,019 characters. `self/ptree.j10` was not edited.

`sh self/ctest.sh` compared 942 files with `./jp10 check`. 816 matched and none failed. Of the files the C accepts, 191 are in the strict set. 113 files the C rejects belong to later pieces. One differs and is later: a public name that clashes with `lib/print.j10`. The three differences piece 6 left now match: `start` cannot return, `printf` takes at least one argument, and a return of no value from a function with no result. Twelve accepted files are left out of the strict set. Each warns only about a later check: a use or change the body never touches, or a line that cannot run. A pointer stepped by the wrong number of bytes matches the C checker, and so does struct padding.

### Awkward counts

These are counts inside the whole `self/check.j10`, comments left out, by the same reading as piece 1. The one-operation lines are the logic. The contract, register and `preserve` lines sit outside that. The last two rows are inside the logic, so their words are also in the one-operation row.

| | count | words |
|---|---:|---:|
| one operation a line | 9,004 lines | 43,962 |
| `regs` and `stack` | 1,633 lines | 5,690 |
| `uses`, `changes`, `returns` | 417 lines | 1,927 |
| `preserve` | 194 lines | 965 |
| a call moved into a name, then tested | 400 pairs | 4,182 |
| `if` where C would write `else if` | 247 in 139 chains | |

The growth since piece 6, same reading:

| | count | words |
|---|---:|---:|
| one operation a line | 1,587 lines | 7,613 |
| `regs` and `stack` | 302 lines | 1,026 |
| `uses`, `changes`, `returns` | 60 lines | 277 |
| `preserve` | 28 lines | 146 |
| a call moved into a name, then tested | 57 pairs | 612 |
| `if` where C would write `else if` | 37 in 21 chains | |

There is no `else if`. The print-through-carry slice has 13. The return-through-block slice has none. The call driver, counted in piece 6, has one. The checker adds no parallel arrays. The word tables stay in the parser library.

## Piece 8, library names

Piece 8 is the uses and changes of each function, public names of libraries, a private struct in a public type, and a library warning only when the program reaches that function. In `src/check.c` that is lines 4728–5304. Writing all of it was 9,570 words. Four times this slice is about 8,220 words, so the piece is split here. This commit is the library-name half: `find_global` and `public_clash` (lines 5008–5051) and `private_struct` and `check_public_types` (lines 5157–5200). The uses and changes walk and the reached warnings wait.

The growth of `self/check.j10` since piece 7, against those functions:

| | lines | words | characters |
|---|---:|---:|---:|
| the growth since piece 7 | 861 | 3,158 | 27,264 |
| `find_global` through `public_clash`, and `private_struct` through `check_public_types` | 75 | 414 | 3,575 |
| the whole piece, lines 4728–5304 | 457 | 2,055 | 18,337 |

That is 7.63 times the words of these functions. Four times these functions is about 1,660 words, and this half is past that. It stays: the stop for the piece is four times the whole slice, about 8,220 words, and this half is under that by about 5,060 words. The two `else if` in the C slice are in the uses walk, which waits.

The whole checker is 15,234 lines, 63,651 words, 474,283 characters. `self/ptree.j10` was not edited.

`sh self/ctest.sh` compared 942 files with `./jp10 check`. 822 matched and none failed. Of the files the C accepts, 191 are in the strict set. 108 files the C rejects belong to later pieces. No file differs. The public-name clash with `lib/print.j10` now matches, and so do a name published by two libraries and a private struct in a public type. Twelve accepted files are left out of the strict set. Each warns only about a later check: a use or change the body never touches, or a line that cannot run.

`make check` before the commit: 2062 passed, 0 failed, 3 skipped.

### Awkward counts

These are counts inside the whole `self/check.j10`, comments left out, by the same reading as piece 1. The one-operation lines are the logic. The contract, register and `preserve` lines sit outside that. The last two rows are inside the logic, so their words are also in the one-operation row.

| | count | words |
|---|---:|---:|
| one operation a line | 9,586 lines | 46,267 |
| `regs` and `stack` | 1,719 lines | 5,991 |
| `uses`, `changes`, `returns` | 433 lines | 2,002 |
| `preserve` | 208 lines | 1,033 |
| a call moved into a name, then tested | 419 pairs | 4,359 |
| `if` where C would write `else if` | 252 in 142 chains | |

The growth since piece 7, same reading:

| | count | words |
|---|---:|---:|
| one operation a line | 582 lines | 2,305 |
| `regs` and `stack` | 86 lines | 301 |
| `uses`, `changes`, `returns` | 16 lines | 75 |
| `preserve` | 14 lines | 68 |
| a call moved into a name, then tested | 19 pairs | 177 |
| `if` where C would write `else if` | 5 in 3 chains | |

There is no `else if`. The C slice has two, both in the uses walk, which waits. The checker adds no parallel arrays. The word tables stay in the parser library.

### The finders, instead of a second scan

`seek_name` was a second copy of `find_const`, `find_shape`, `find_var`, `find_memo`, `find_lit` and `find_decl`. It now calls those and keeps the entry when the pointer lies in this file's own array, or in a library before the one being accepted. A hit in a later library is left out, so a library does not see itself. The eight `at_` helpers stay. A cursor that has to land in a stack slot still cannot use one typed register, and splitting the library walk into six functions would cost the words back. The uses walk will want the same shape for an argument and a listed name. Later pieces should keep a register destination, which the finders and the importers already do.

The growth of `self/check.j10` since piece 7 is now 802 lines, 3,086 words, 24,482 characters. That is 7.45 times the 414 words, down from 7.63. Calling the finders removed 72 words. The glue that says which array a pointer belongs to costs almost as much as the twelve loops it replaced. `clash_imports` (the library walk) and the public-type check were not part of that duplicate, and they stay. The whole checker is 15,175 lines, 63,579 words, 471,501 characters. `self/ptree.j10` was not edited.

`sh self/ctest.sh` again: 942 files, 822 matched, none failed, strict 191, later-accept 108, later-differ 0, padding-only 0, later-warn 12. `make check` was not run again. It does not compile `self/check.j10`, and it was already green for `1317fef`.

| | count | words |
|---|---:|---:|
| one operation a line | 9,482 lines | 45,968 |
| `regs` and `stack` | 1,718 lines | 5,997 |
| `uses`, `changes`, `returns` | 444 lines | 2,040 |
| `preserve` | 212 lines | 1,051 |
| a call moved into a name, then tested | 422 pairs | 4,417 |
| `if` where C would write `else if` | 263 in 144 chains | |

The first five rows are the walk that matches the published half on every cell. The else-if cell is that published 252 in 142 chains, plus 11 stand-ins in the two kind switches. One switch is the six kinds and the test of the base. The other is the six kinds. The same walk, on its own, reads 256 links on the half and 267 here.

The growth since piece 7, same reading:

| | count | words |
|---|---:|---:|
| one operation a line | 478 lines | 2,006 |
| `regs` and `stack` | 85 lines | 307 |
| `uses`, `changes`, `returns` | 27 lines | 113 |
| `preserve` | 18 lines | 86 |
| a call moved into a name, then tested | 22 pairs | 235 |
| `if` where C would write `else if` | 16 in 5 chains | |

### Uses and changes

The walk follows `var_block` and `check_vars` (`src/check.c` lines 4859–4980). A place is resolved again. `check_op` is not called a second time. `regcheck` is not called. `start`, and a function that never returns, may use any variable. A read is listed in uses or in changes. A write is listed in changes. What a call uses and changes is required of the caller, except a call of itself, a system call, or a function that never returns. A name handed to C is treated as called there. `print` and `eprint` are not calls in the tree: the statements they become are kept on the statement, and the walk reads those.

A warning of the file being checked is printed. A library's warning is kept and not printed. Which of those functions the program reaches does not fit in what this piece has left: the growth since piece 7 is 2,036 lines, 7,929 words, 60,223 characters, and four times the whole slice is about 8,220 words. The reached-warning half was about 1,300 words on its own. It waits. `tests/warnings/uses_never_read.j10`, `tests/warnings/changes_var_never_written.j10` and `tests/libs/warning/print.j10` match the C checker. `tests/libs7/reach/main.j10` does not, because the warning is in the library, and that half waits. The comparison still counts every "never reads" warning as later, so that reach file is not asked to match yet.

`sh self/ctest.sh` on 942 files: 833 matched, none failed, strict 191, later-accept 97, later-differ 0, padding-only 0, later-warn 12. The same numbers after `owns` gained the uses and changes error lines. Eleven files the C rejects for a use or a change now match. The whole checker is 16,409 lines, 68,422 words, 507,242 characters. `self/ptree.j10` was not edited. `make check` was not run again.

The same awkward walk as the section above, on this file:

| | count | words |
|---|---:|---:|
| one operation a line | 10,239 lines | 49,270 |
| `regs` and `stack` | 1,881 lines | 6,559 |
| `uses`, `changes`, `returns` | 487 lines | 2,237 |
| `preserve` | 233 lines | 1,150 |
| a call moved into a name, then tested | 445 pairs | 4,666 |
| `if` where C would write `else if` | 274 in 190 chains | |

The first five rows are that walk. It read 9,482 / 45,968, 1,718 / 5,997, 444 / 2,040, 212 / 1,051 and 422 pairs / 4,417 at `fd1d1dd`. The else-if cell is the same walk, which read 267 links in 183 chains there and reads 274 in 190 here.

The growth since piece 7, adding this walk's delta to the `fd1d1dd` growth:

| | count | words |
|---|---:|---:|
| one operation a line | 1,235 lines | 5,308 |
| `regs` and `stack` | 248 lines | 869 |
| `uses`, `changes`, `returns` | 70 lines | 310 |
| `preserve` | 39 lines | 185 |
| a call moved into a name, then tested | 45 pairs | 484 |
| `if` where C would write `else if` | the walk reads 274 in 190 chains | |

### Reached warnings

This piece is `mark_reached` (`src/check.c` lines 5202–5225) and the reach driver in `check_program` (lines 5254–5304). `hold_warnings` is already what `note_warn` does, and it is not in this count.

| | lines | words | characters |
|---|---:|---:|---:|
| the growth since `141693e` | 233 | 832 | 6,359 |
| the C slice | 57 | 216 | 1,975 |

That is 3.85 times the words. Four times this slice is 864 words, so the piece is under the stop by 32 words.

A call, and a function handed to C, is recorded while the uses walk runs. `start`, and a function that never returns, still records those calls, and still does not warn about its own uses. After the libraries are checked, every function of the program is reached, and then every function those calls reach, including one reached only through another library function. A kept warning is printed only for a reached function. A library checked as the program prints every warning, because each of its functions is reached from its own body. `tests/libs7/reach/main.j10` matches: the warning is `quiet.j10:8`, and `unused` is silent. A pointer stepped by the wrong number of bytes is still printed as the body is checked. Holding that warning for a library function the program never reaches does not fit in the 32 words left.

The uses section above left `make check` unrun. On `141693e`, before this piece, it was 2062 passed, 0 failed, 3 skipped. The three skips are nasmkit dupes (`dupes` is not in PATH, and `NASMKIT_DUPES` is unset). A skip is not a pass. `make check` does not compile `self/check.j10`.

`sh self/ctest.sh` on 942 files: 838 matched, none failed, strict 196, later-accept 97, later-differ 0, padding-only 0, later-warn 7. Five files that only warn about a use or a change moved into the strict set and matched, including `tests/libs7/reach/main.j10`. The seven that remain warn about a register, a line that cannot run, or preserve putting a register back. The whole checker is 16,642 lines, 69,254 words, 513,601 characters. `self/ptree.j10` was not edited.

The awkward walk is the one that matched piece 7. It read 247 in 139 chains there, and it reads 272 in 157 chains at `141693e` and here. The uses section above prints 274 in 190 from its own reading. This piece added no else-if. The one-operation lines are the logic. The contract, register and `preserve` lines sit outside that. The last two rows are inside the logic, so their words are also in the one-operation row.

| | count | words |
|---|---:|---:|
| one operation a line | 10,358 lines | 49,724 |
| `regs` and `stack` | 1,906 lines | 6,650 |
| `uses`, `changes`, `returns` | 506 lines | 2,323 |
| `preserve` | 238 lines | 1,173 |
| a call moved into a name, then tested | 452 pairs | 4,736 |
| `if` where C would write `else if` | 272 in 157 chains | |

The growth since `141693e`, same reading. These rows overlap, and they do not sum to 832.

| | count | words |
|---|---:|---:|
| one operation a line | 119 lines | 454 |
| `regs` and `stack` | 25 lines | 91 |
| `uses`, `changes`, `returns` | 19 lines | 86 |
| `preserve` | 5 lines | 23 |
| a call moved into a name, then tested | 7 pairs | 70 |
| `if` where C would write `else if` | the walk reads 272 in 157 chains, before and after | |

### Names

This piece is `names_report` and the walk under it (`src/check.c` lines 5306–5555). Where a name is declared, and what a library makes public, are 9b. Squeezing this half under a names-only stop would have meant a shorter walk, and the walk stays.

| | lines | words | characters |
|---|---:|---:|---:|
| the growth since `c083d83` | 1,261 | 4,252 | 33,048 |
| the C slice | 214 | 880 | 7,502 |

That is 4.83 times the words. Four times this slice is 3,520 words, so the piece is past that stop by 732 words. The whole of names, where and public together is past its stop as well, so where and public are their own piece.

`jp10 names FILE` prints `path:line: name` for each name the code uses that nothing declares, once for each line. A program that declares every name prints nothing. `tests/errors/check_name_unknown.j10` prints `tests/errors/check_name_unknown.j10:8: usage`. A call of a library function does not list that function. The check path is unchanged.

`sh self/test.sh` after the edits: reader 978 files, parser 953 files, checker 942 files, 838 matched, none failed, strict 196, later-accept 97, later-differ 0, padding-only 0, later-warn 7. `make check` was not run. It does not compile `self/check.j10`, and this commit stays under `self/`. The whole checker is 17,903 lines, 73,506 words, 546,649 characters. `self/ptree.j10` was not edited.

The awkward walk is the one that matched piece 7. It read 272 in 157 chains at `c083d83`, and it reads 285 in 164 here. The one-operation lines are the logic. The contract, register and `preserve` lines sit outside that. The last two rows are inside the logic, so their words are also in the one-operation row.

| | count | words |
|---|---:|---:|
| one operation a line | 11,079 lines | 52,152 |
| `regs` and `stack` | 2,025 lines | 7,100 |
| `uses`, `changes`, `returns` | 580 lines | 2,691 |
| `preserve` | 266 lines | 1,308 |
| a call moved into a name, then tested | 488 pairs | 5,084 |
| `if` where C would write `else if` | 285 in 164 chains | |

The growth since `c083d83`, same reading. These rows overlap, and they do not sum to 4,252.

| | count | words |
|---|---:|---:|
| one operation a line | 721 lines | 2,428 |
| `regs` and `stack` | 119 lines | 450 |
| `uses`, `changes`, `returns` | 74 lines | 368 |
| `preserve` | 28 lines | 135 |
| a call moved into a name, then tested | 36 pairs | 348 |
| `if` where C would write `else if` | the walk reads 285 in 164 chains; it read 272 in 157 at `c083d83` | |

`e81c58f` is 4.83 times its C because each category scan, and each walk over one top-level array, is its own function. The C keeps the scans inside `is_global_name` and `is_local_name`, and it keeps those walks inside `names_report`. A JP10 register holds one type for the whole function, so the scans and the walks were split, and each one has a `regs` line, a `stack` line, a `preserve` line and a `uses` / `changes` signature. Those prologues are the 732 words past 3,520.

A later shorten keeps one scan, `has_row`, for every array whose first field is the name. A regs row keeps the register number first, so that scan starts eight bytes in and steps a whole `RegEntry`. A register word is already reserved, so `name_used` relies on `is_reserved`. The finders stay out of this walk. They also search the names imported from libraries, and those arrays are filled while the file is read. The C fills them while it checks. `has_public_decl`, `has_lib_name` and `has_param_name` stay. A public flag, a nested library and a result name are not the first field of one uniform row.

Growth of the names piece since `c083d83`, after this shorten, is 1,007 lines, 3,423 words, 27,138 characters. That is 3.89 times the 880 words. Four times this slice is 3,520 words, so the shorten is under the stop by 97 words. `e81c58f` itself remains past the stop. Where and public stay the growth recorded in the next section. The whole checker, including where and public, is 18,957 lines, 77,357 words, 578,863 characters. On the 942 files the checker comparison uses, this shorten prints the same stdout, stderr and status as the checker from `e81c58f`.

`sh self/test.sh` after the edits: reader 978 files (C 0.651 seconds, JP10 0.388 seconds), parser 953 files (C 1.006 seconds, JP10 0.750 seconds), checker 942 files, 838 matched, none failed, strict 196, later-accept 97, later-differ 0, padding-only 0, later-warn 7. The checker built with no warnings. `make check` was not run. It does not compile `self/check.j10`, and this commit stays under `self/`.

A piece that passes its stop stops and is reported before it is committed. This shorten is that report for the names walk.

The awkward walk is the one that matched piece 7. After the shorten the names piece reads 284 in 163 chains. It read 285 in 164 at `e81c58f`, and 272 in 157 at `c083d83`. The one-operation lines are the logic. The contract, register and `preserve` lines sit outside that. The last two rows are inside the logic, so their words are also in the one-operation row.

| | count | words |
|---|---:|---:|
| one operation a line | 10,957 lines | 51,816 |
| `regs` and `stack` | 2,012 lines | 7,035 |
| `uses`, `changes`, `returns` | 561 lines | 2,585 |
| `preserve` | 257 lines | 1,263 |
| a call moved into a name, then tested | 478 pairs | 5,011 |
| `if` where C would write `else if` | 284 in 163 chains | |

The growth since `c083d83`, same reading. These rows overlap, and they do not sum to 3,423.

| | count | words |
|---|---:|---:|
| one operation a line | 599 lines | 2,092 |
| `regs` and `stack` | 106 lines | 385 |
| `uses`, `changes`, `returns` | 55 lines | 262 |
| `preserve` | 19 lines | 90 |
| a call moved into a name, then tested | 26 pairs | 275 |
| `if` where C would write `else if` | the walk reads 284 in 163 chains; it read 272 in 157 at `c083d83` | |

### Where and public

This piece is where a name is declared (`src/check.c` lines 5556–5658), what a library makes public (lines 5733–5875), and the notes printed when no name is selected (`src/users.c` lines 420–469). The register report is piece 11. A note's detail, the lines printed for one name, is not in this piece.

| | lines | words | characters |
|---|---:|---:|---:|
| the growth since `e81c58f` | 1,308 | 4,680 | 38,124 |
| the C slice | 247 | 1,182 | 9,793 |

That is 3.96 times the words. Four times this slice is 4,728 words, so the piece is under the stop by 48 words.

Where is 81 lines, 440 words, 3,649 characters. Public is 119 lines, 544 words, 4,610 characters. The notes are 47 lines, 198 words, 1,534 characters. The usage text is in the growth. It is 132 words, from `main.c`, so it is not in that C count.

`jp10 where FILE LINE NAME` prints the file and the line of the declaration, or `-`, then the free registers of every function whose lines contain that line. A library that comes with JP10 is shown with its whole path, which is built in. A syscall uses the file the C checker was built with. A constant of the program is found before a syscall of the same name. A library is searched after the libraries it uses, and the first declaration wins. `jp10 public FILE` refuses a program. On a library it checks, then prints one line for each of that file's own public declarations, then `note DATE NAME` for each dated line under `##  Changes`.

Compared by hand with `./jp10`, on the same stdout, stderr and exit: `where` on `tests/wc.j10` for `27 c`, `27 fd`, `27 lines`, `66 exit`, `27 print_text`, `8 n` and `0 c`; `where` with too few arguments; `public` on `tests/wc.j10`, `lib/strings.j10`, `lib/arena.j10`, `lib/print.j10`, `lib/files.j10`, `lib/heap.j10` and `lib/strbuf.j10`. `self/test.sh` did not compare that stdout.

`self/test.sh` now does. Every file the checker comparison uses is run as `public`, and as `where` for a sample of up to four names from that file: a declaration, a function, a regs or stack name, and one more. Stdout, stderr and the exit status are compared with `./jp10`. A sibling `.syscalls` file is `JP10_SYSCALLS` for `./jp10` and the last argument of `./self/check`. `where` on a library prints the same error `./jp10` prints, and no declaration. A file `./jp10` rejects while loading a library, or while checking a register, is counted as later. Those messages are not this piece.

`sh self/test.sh` after these edits: reader 978 files (C 0.654 seconds, JP10 0.389 seconds), parser 953 files (C 1.005 seconds, JP10 0.752 seconds), checker 942 files, 838 matched, none failed, strict 196, later-accept 97, later-differ 0, padding-only 0, later-warn 7. where and public: none failed, 22 later. The checker built with no warnings. `make check` was not run. It does not compile `self/check.j10`, and this commit stays under `self/`.

A note's detail is a known difference, left for a decision. `jp10 where` prints no notes. `jp10 public` passes no name, and it already matches `./jp10`, including `note DATE NAME`. The other form is six spaces, the date, two spaces, the name, then the was, now, fix and why lines with ten spaces in front. `jp10 users` prints that form when an error is on a line that uses the selected name (`src/users.c` lines 450–460 and 553–557). That command is not this piece, so those lines are not ported.

`sh self/test.sh` after the edits: reader 978 files, parser 953 files, checker 942 files, 838 matched, none failed, strict 196, later-accept 97, later-differ 0, padding-only 0, later-warn 7. The checker built with no warnings. `make check` was not run. It does not compile `self/check.j10`, and this commit stays under `self/`. The whole checker is 19,211 lines, 78,186 words, 584,773 characters. `self/ptree.j10` was not edited.

The awkward walk is the one that matched piece 7. It read 285 in 164 chains on the names tree, and it reads 296 in 171 here. The one-operation lines are the logic. The contract, register and `preserve` lines sit outside that. The last two rows are inside the logic, so their words are also in the one-operation row.

| | count | words |
|---|---:|---:|
| one operation a line | 11,938 lines | 55,372 |
| `regs` and `stack` | 2,183 lines | 7,643 |
| `uses`, `changes`, `returns` | 615 lines | 2,853 |
| `preserve` | 282 lines | 1,381 |
| a call moved into a name, then tested | 525 pairs | 5,492 |
| `if` where C would write `else if` | 296 in 171 chains | |

The growth since `e81c58f`, same reading. These rows overlap, and they do not sum to 4,680.

| | count | words |
|---|---:|---:|
| one operation a line | 859 lines | 3,220 |
| `regs` and `stack` | 158 lines | 543 |
| `uses`, `changes`, `returns` | 35 lines | 162 |
| `preserve` | 16 lines | 73 |
| a call moved into a name, then tested | 37 pairs | 408 |
| `if` where C would write `else if` | the walk reads 296 in 171 chains; it read 285 in 164 on the names tree | |

### Register walk

This piece is the path walk in `src/regcheck.c`: through `jump_sides` (lines 1–2013) and `regcheck_function` (from line 2053). The text of `jp10 regs` (lines 2014–2052) is piece 11. The helpers that only format that text are empty calls. Together the C is 1,657 lines, 8,012 words, 63,363 characters. Four times that is 32,048 words.

The notes are in, and `place_funcs` does not call them. A note says whether a register is empty, holds a name, or lost that name. The merge of two paths follows the C field for field. Reading a name prints the first error. A jump is refused when the flags it needs were never set, were destroyed, or came from the wrong instruction. The jump bits are literals, because a variable shift is refused. A stack number or pointer has a note. An address reads the pointer and the index it is made from, and a stack address may only be stored on the stack. A preserve block records the registers it saved, because the parser does not keep that list. Restoring checks that every path saved them on the same line, and a return checks the result and the registers the function changes. One instruction reads and writes the registers the C walk does. Its scratches are worked out again, because the checker's own scratch pass prints and it clears via. An asm block reads the registers it lists and destroys the ones it changes. The result's name is the function's one name for that register, worked out again, because the statement does not keep it. A test reads both sides, and tests joined with && or || read each part. A call reads every argument before it writes a parameter register. The declaration, the values, and the r11 carry are worked out again, because the statement does not keep them. A call of the same function does not count as a change. The two sides of a jump start from the same notes. After fit, the side where the value fitted keeps the written destination. One statement copies those notes and then walks a call, an instruction, an asm block, a jump, a loop, a break or continue, an if, a return, or a preserve. A loop is walked until the notes at its first line stop changing, then once more so the errors are reported. print walks its body. An if counts r11 and xmm15 again, because the checker's own test prints. A break finds its loop by name, because the statement does not keep the target. The words on a jump, such as which lines it skips, wait for piece 11. The walk of one function is in. On entry every register holds its starting value, and each parameter holds its name. Arrays, structs, and print copies have no stack note. Reaching the closing brace is an error for start, for a function declared returns never, and for an unnamed result. A changes entry the function never writes, or that preserve and restore put back on every way out, is a warning outside a library. place_funcs calls the walk after check_vars, where check_body does, so a library warning stays held. A c function is given its result register and the caller-saved changes, which that declaration check had left empty. The register report is still ahead.

| | lines | words | characters |
|---|---:|---:|---:|
| the growth since `4d87203` | 5,268 | 20,913 | 154,273 |
| the C slice | 1,657 | 8,012 | 63,363 |

The growth so far is 2.61 times that C. The stop is 32,048 words, so this slice is under it by 11,135. The whole checker is 24,244 lines, 98,388 words, 733,890 characters.

`./jp10 check self/check.j10` and `./jp10 build self/check.j10` both finished with nothing on stderr. A register the function never changes, one that preserve and restore put back, and a line that can never run, are compared. `sh self/test.sh`: reader 978 files (C 0.664 seconds, JP10 0.397 seconds), parser 953 files (C 1.065 seconds, JP10 0.807 seconds), checker 942 files, 928 matched, none failed, strict 203, later-accept 14, later-differ 0, padding-only 0, later-warn 0. where and public: none failed, 21 later. `make check` was not run. `self/ptree.j10` was not edited. The awkward walk was not re-run. The checker part of this piece is done.

Fourteen checker files still differ, and twenty-one where and public runs still differ. Thirteen of the checker files, and all twenty-one where and public runs, are the library loader in `src/main.c`: libraries that use each other, ncurses, a missing library, two libraries of one name, a library the program does not name, and a program used as a library. The other checker file is the stack-size error in `src/lower.c`: the stack names of start take too many bytes. Those files belong to the slices that port `main.c` and `lower.c`. Those slices must bring them to matches. They are not piece 11.

`sh self/test.sh` with `JP10_BUILD_CHECK=1` builds `self/check` by `jp10 build --check`. Reader 978 files (C 0.623 seconds, JP10 0.396 seconds), parser 953 files, checker 942 files, 922 matched, 6 failed, strict 203, later-accept 14, later-differ 0, padding-only 0, later-warn 0. where and public: 26 failed, 24 later. The six checker failures are `apps/mdedit/mdedit.j10`, `mdpreview.j10`, `mdtext.j10`, `mdwindow.j10`, `games/lightwall/lightwall.j10`, and `self/check.j10`. Each exits 133. stderr is the guard-mode mapping limit (`heap_alloc`, `/proc/sys/vm/max_map_count`) and then `Trace/breakpoint trap`. where and public fail on those same files for the same stop. The ordinary build does not. `make check` was not run.

### Register report

This piece is the text of `jp10 regs` in `src/regcheck.c`: `regs_request` and `regs_set_top`, `note_state`, the jump wording through `note_never`, and `state_text`, `report_line` and `regs_report`. The C is 395 lines, 2,103 words, 15,664 characters. Four times that is 8,412 words.

This slice is the state as text and the report of one line or every line. `note_keep` records a line. Nothing calls it. `note_state`, `note_jump` and `note_never` return at once, so a check prints the same lines. The words on a jump are the short form the walk already prints. `jp10 regs` is not a command here. The `use` lines and `regs_places` belong to the slices that port `main.c` and `lower.c`.

| | lines | words | characters |
|---|---:|---:|---:|
| the growth since `8b40d15` | 780 | 2,891 | 21,585 |
| the C slice | 395 | 2,103 | 15,664 |

The growth so far is 1.37 times that C. The stop is 8,412 words, so this slice is under it by 5,521. The whole checker is 25,024 lines, 101,279 words, 755,475 characters.

`./jp10 check self/check.j10` and `./jp10 build self/check.j10` both finished with nothing on stderr. `sh self/test.sh`: reader 978 files (C 2.251 seconds, JP10 1.858 seconds), parser 953 files (C 3.194 seconds, JP10 2.787 seconds), checker 942 files, 928 matched, none failed, strict 203, later-accept 14, later-differ 0, padding-only 0, later-warn 0. where and public: none failed, 21 later. `make check` was not run. `self/ptree.j10` was not edited. The awkward walk was not re-run. A `--check` build of this slice was not run.

The use lines, the stack places, and the regs command are in. `self/check regs` prints what `./jp10 regs` prints, and `self/test.sh` compares them. The stop above counted `src/regcheck.c` alone. The lines those three print also come from `src/main.c` and `src/lower.c`, counted the same way: a comment is removed, a blank line is dropped, and a word is text separated by spaces.

The command is `main.c` lines 1026–1066, including the `--text` branch. The comparison passes a file and, when a sibling `.syscalls` file is there, that path as the last argument. The command reads the file, prints one `use` line for each library, then the places, then the report. The use lines follow `load_uses` (lines 149–163): each library is read before the file that uses it. A library already read stays the one already in the list (`load_library` lines 168–183 and 202–206). The path is the built-in file when that file exists, and the program's file otherwise (line 227), and the file is read at lines 235–237. The library is added after the libraries it uses (lines 246–270). `folder_of` (lines 83–89), `file_exists` (lines 128–136), and `join` (lines 138–143) build that path. A program that uses C reads `print_c.j10` for `use print` (`load_libraries` lines 272–306 and 310–326).

The stack places are the frame the lowerer stores. `assign_slots` (`lower.c` lines 2638–2653) counts the preserve slots. `out_slots` (lines 2677–2693) counts the slots a C call takes. The frame numbers are `lower_function` lines 2705–2715, 2720–2727, and 2731–2738: the stack names rounded up to 8 bytes, then 8 more when that sum is a multiple of 16, so the frame is 8 past one. `uses_c` is taken from the program (lines 3069–3070). A program that uses C lowers `start` under the name `main` (lines 2964–2966), so the place list has no lines for `start`. `regs_places` in `src/check.c` (lines 5663–5730, 45 lines, 251 words, 1,983 characters) prints the lines from those numbers. The count added here is the `main.c` and `lower.c` text.

| | lines | words | characters |
|---|---:|---:|---:|
| `main.c` | 143 | 607 | 5,289 |
| `lower.c` | 47 | 208 | 1,521 |
| the C added | 190 | 815 | 6,810 |
| `regcheck.c`, as above | 395 | 2,103 | 15,664 |
| the C of this piece | 585 | 2,918 | 22,474 |

Four times 2,918 words is 11,672 words.

The cycle, two libraries of one name, ncurses, a missing library, a program used as a library, a library the program does not name, the `print_c` header check, the `_check.j10` path, and the stack-size error stay with the slices that port `main.c` and `lower.c`. `jp10 regs --probes` stays out, and so does the test-build slot. Together that left-out text is 465 words.

| | lines | words | characters |
|---|---:|---:|---:|
| the growth since `8b40d15` | 2,738 | 10,540 | 76,141 |
| the C of this piece | 585 | 2,918 | 22,474 |

The growth is 3.61 times that C. The stop is 11,672 words, so this slice is under it by 1,132. Since `8b69bf9` the checker grew 1,958 lines, 7,649 words, 54,556 characters. The whole checker is 26,982 lines, 108,928 words, 810,031 characters.

`./jp10 check self/check.j10` and `./jp10 build self/check.j10` both finished with nothing on stderr. `sh self/test.sh`: reader 978 files (C 1.200 seconds, JP10 0.778 seconds), parser 953 files (C 1.836 seconds, JP10 1.517 seconds), checker 942 files, 928 matched, none failed, strict 203, later-accept 14, later-differ 0, padding-only 0, later-warn 0. where and public: none failed, 21 later. regs: none failed, 14 later. `make check` was not run. `self/ptree.j10` was not edited. The awkward walk was not re-run.

`sh self/test.sh` with `JP10_BUILD_CHECK=1` builds `self/check` by `jp10 build --check`. Reader 978 files (C 0.604 seconds, JP10 0.394 seconds), parser 953 files (C 1.040 seconds, JP10 0.859 seconds), checker 942 files, 922 matched, 6 failed, strict 203, later-accept 14, later-differ 0, padding-only 0, later-warn 0. where and public: 26 failed, 24 later. regs: 6 failed, 14 later. The six failures are `apps/mdedit/mdedit.j10`, `mdpreview.j10`, `mdtext.j10`, `mdwindow.j10`, `games/lightwall/lightwall.j10`, and `self/check.j10`. Each exits 133. stderr is the guard-mode mapping limit (`heap_alloc`, `/proc/sys/vm/max_map_count`) and then `Trace/breakpoint trap`. where, public, and regs fail on those same files for the same stop. The ordinary build does not.

A table rewrite of the jump phrases, about 760 words, is left for the code audit after the translator is done. On this source the phrase tables save 587 words, the `via` scan saves 66, and `has_jump` saves 68, together 721. The rewrite waits for that audit.

`make test`: 2154 passed, 0 failed, 3 skipped. The three skips are nasmkit dupes (`dupes` is not in PATH, and `NASMKIT_DUPES` is unset). A skip is not a pass. `make check` was not run.

This closes slice 3.

## From main

`jp10 build` must never overwrite or delete a file it did not make (`0fec239` on main). The JP10 translator needs the same when it reaches the build driver.

## Later

On gtk3.j10 (2.3 MB) the JP10 parser is slower than the C (0.093 s against 0.067 s), while on a 20,000-line library it is 7 times faster.

The 20,000-line file was one section of the same tiny text entry, repeated. gtk3.j10 is the other shape. It is a library with a pkg-config link, then about 6,500 lines of distinct public integer constants (lines 13–6523), then public structs (from 6524), then public text constants (from 11535), then public c declarations (from 11900) and no code. Not chased now.

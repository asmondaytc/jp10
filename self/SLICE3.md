# Slice 3

The checks are `src/check.c` and `src/regcheck.c`. Each piece is measured with `sh self/size.sh` against its own C, comments left out. The language stays as it is. Awkward rules are counted here, not proposed as changes.

## Pieces

1. Names, types, declarations, c and callback lines, locals. Done below.
2. Constants and struct layout.
3. Places.
4. Instructions.
5. Decimals.
6. if and calls.
7. print, return, preserve, asm and blocks.
8. uses, changes, library and reached warnings.
9. jp10 names, where, places and public.
10. The register walk.
11. The register report.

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

## Later

On gtk3.j10 (2.3 MB) the JP10 parser is slower than the C (0.093 s against 0.067 s), while on a 20,000-line library it is 7 times faster.

The 20,000-line file was one section of the same tiny text entry, repeated. gtk3.j10 is the other shape. It is a library with a pkg-config link, then about 6,500 lines of distinct public integer constants (lines 13–6523), then public structs (from 6524), then public text constants (from 11535), then public c declarations (from 11900) and no code. Not chased now.

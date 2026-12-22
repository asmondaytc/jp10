# Slice 2

The parser is `self/parse.j10`. The C parser it matches is `self/cparse/parse.c`, a copy of `src/parse.c`. Counts are `sh self/size.sh`: comments removed, blank lines dropped, one newline after each line that remains, a word split on spaces.

## Size

| | lines | words | characters |
|---|---:|---:|---:|
| `self/parse.j10` | 8,027 | 30,942 | 235,604 |
| `self/cparse/parse.c` | 2,187 | 10,178 | 88,883 |

That is 3.04 times the words and 2.65 times the characters. The extra is 20,764 words and 146,721 characters. The stop for this file is about 40,500 words or 353,000 characters, four times `parse.c`. This file is under it by about 9,600 words and 117,000 characters.

`return f()` added 141 words after the system-call piece (30,801 words, 234,341 characters).

## Where the words go

Every kept line of `self/parse.j10` is in one row. The words add up to 30,942. String words are the ones a quote touched.

| kind | words | of which, inside strings |
|---|---:|---:|
| logic, one operation a line | 17,811 | 2,408 |
| dumper | 3,862 | 352 |
| error functions | 1,974 | 659 |
| `changes` | 1,254 | 0 |
| `regs` and `stack` | 1,164 | 0 |
| text constants | 987 | 820 |
| signatures | 895 | 0 |
| `uses` | 670 | 0 |
| `preserve` | 553 | 0 |
| word tables | 428 | 232 |
| struct definitions | 402 | 0 |
| `returns` | 342 | 0 |
| other data | 290 | 0 |
| `program`, `use`, `const` | 192 | 0 |
| `start` | 118 | 12 |

`parse.c` has 6,424 code words and 3,754 words inside strings.

The extra 20,764 words are 20,035 code words and 729 string words (4,483 against 3,754). The messages are close. The tables are smaller here (428 words) than the arrays in `parse.c` (778 words).

Code that `parse.c` does not contain:

| kind | code words |
|---|---:|
| contracts (`uses` 670, `changes` 1,254, `returns` 342) | 2,266 |
| `regs` and `stack` | 1,164 |
| `preserve` (126 lines; the parser has no `restore` statement) | 553 |
| dumper (`self/cparse/dump.c` is 1,687 words beside `parse.c`) | 3,510 |
| struct definitions (`src/jp10.h` is 5,561 words beside `parse.c`) | 402 |

The logic functions are 15,403 code words. All of `parse.c`'s code is 6,424 words, tables and signatures included. The gap, about 9,000 code words, is the same decisions written one operation to a line. Error-function code is another 1,315 words on top of the strings.

## Would one change shrink it a lot

No. The extra is spread across the contracts, the register and stack lines, the dumper, and the one-operation lines. Removing the largest single one of those still leaves the file a long way from `parse.c`.

Three holes were already on the list. Each was counted in this parser.

**Struct starting values.** Three tables, because a row cannot be a struct with a starting value: `word_names` / `word_kinds` (145), `type_names` / `type_kinds` (11), `instead_names` / `instead_hints` (4). The names and the kinds would still be written. The tables are 428 words, and `parse.c`'s arrays are 778, so this hole is not where the extra went.

**`else if`.** `parse.c` has 37 `else if`. This parser has 10 lines of `if done = 0 {`, the chain in `parse_statement`, and 142 lines of `if name = 0 {` (835 words) for a test that failed. An `else if` removes the wrapper line. That is a few hundred words.

**`return f(x)`.** Eleven times, a function's result name is filled by one call, 34 words:

```
mov tok_kind(pos), k
```

Sixty-four functions name the result (`returns rax name: type`). `return f(x)` is for a result with no name, so those eleven stay as they are. Dropping the names would save a handful of words.

The change that shows up most often inside the logic is a call as an operand of a test. A call is an operand of `mov` and of `return` only, so a test is a `mov` into a register and then an `if`. That pair occurs 336 times. The `mov` lines are 1,130 words. Another 186 lines are `mov 0, name` (558 words), a flag so several calls can be joined. About 1,700 words.

`parse_return_stmt` asks whether the next word is a call. `parse.c` is one test:

```
t->kind == T_WORD && !is_word(t, "sizeof") && !is_word(t, "offsetof")
    && is_punct(peek_at(p, 1), '(')
```

The JP10 parser stores the same test as:

```
mov 0, flag
mov cur_kind(), k
if k = T_WORD {
    mov is_word("sizeof"), y
    if y = 0 {
        mov is_word("offsetof"), y
        if y = 0 {
            mov punct_at(1, '('), y
            if y = 1 { mov 1, flag }
        }
    }
}
```

Allowing `if is_word("sizeof") = 0 && punct_at(1, '(') = 1` would collapse that pair. It would not remove the contracts, the `regs` lines, or the dumper.

Inferring `uses` and `changes` would remove 1,924 words, the largest single deletion on this list. The `returns` lines are another 342. Together that is about a tenth of the extra.

## Time

`sh self/ptest.sh` parses the same files with both parsers, then times a second run with the output thrown away. The C parser is `gcc -O2`. The JP10 parser is `./jp10 build self/parse.j10`.

933 files: the 900 `.j10` files under `lib/`, `self/` and `tests/` except `tests/out`, the 32 `tests/errors/*.syscalls` files with `--syscalls`, and `lib/syscalls.j10` again with `--syscalls`.

| | seconds |
|---|---:|
| C parser | 0.720 |
| JP10 parser | 0.442 |

The comparison run on those 933 files matched: same dump, same stderr, same exit code. `sh self/test.sh` runs the reader first (930 `.j10` files, the whole tree except `tests/out`), then `self/ptest.sh`.

## The awkward list

These are the rules that shaped the parser. The checker enforces them.

- One operation a line. A call is an operand of `mov` and of `return` only. Calls do not nest. `cur_line()` inside a call's argument is a nested call, so the line number is saved first.
- `if` has `else`, and no `else if`. Tests join with `&&` and `||`, and the operands are values already in registers.
- A struct has no starting values. Fill it in code, or use parallel arrays. The `}` of an array value shares the line with the last value. One section keyword covers every entry.
- `return f(x)` needs a result with no name. A named result is `mov f(x), name` and then `return`.
- Every function lists `uses`, `changes` and `returns`, except `start`, which lists nothing, and a `returns never` helper, which lists nothing. A caller lists the globals its callees change, so two functions that call each other list the union. The result register is not a change. A register that `preserve` puts back is not a change. An extra global or register is a warning. A missing one is an error. A text constant is not a `uses` entry. A caller does not list another library's private variables.
- `regs` and `stack` come once, at the top. One register can have two names, and writing one drops the other. A stack name cannot hide a data, const, text or function name, and it cannot match a parameter. The result's name cannot be declared again. `regs` is not a stack name. `text` and `neg` are words the language keeps.
- `preserve` saves registers across a call and restores them on every way out. A call result kept in a preserved register has to be read on every path before that restore. Passing an argument writes that parameter register. A result moved out of `rax` writes `rax`, unless the destination is `rax`.
- `r11` is the address scratch. `via` names a second. A shift's count is `rcx`, so `via rcx` is refused there. An odd-sized element indexed into a stack slot needs a third scratch, and three memory operands are refused. A stack index into a data pointer needs `via`. Two registers need none.
- `inc` is for a number. A pointer moves with `add`. `shr` is unsigned and `sar` is signed. `cmp a, b` compares `b` with `a`.
- `reads` is not a field. `as` can add `reads` and cannot drop it. An `i64` cannot be narrowed to a `u8` with `as`. A `reads` pointer cannot be an integer index. A token's spelling is a `reads` pointer, so a name that is kept is copied. `grow` cannot take a `*reads *u8`, so a raw line is copied into its own bytes first.
- A field that does not start on its alignment gets a warning, and the padding is written by hand (`_pad: u32`). The translator does not insert it. A struct with no warning has C's layout.
- `describe` reads the current word, so the word is still there when the error is printed.
- A link name is the rest of the source line, and the spaces before a comment stay.
- A bare register name is not an operand. It belongs to `regs`, `changes`, `preserve` and `restore`.
- The checker stops at the first error. A warning still builds. A line after `exit` can never run, and the name check still reads it.

## For the checks

Slice 3 is `src/check.c` (4,750 lines, 24,920 words, 207,833 characters) and `src/regcheck.c` (1,688 lines, 8,138 words, 64,335 characters). Together that is 33,058 words, 3.2 times `parse.c`. The same 3.0 times expansion measured here would be about 100,000 words. The contracts, the `regs` lines and the one-operation lines will be paid again, on a walk of every path.

The tree this parser builds is the checker's input.

- `return f()` is two statements: a call whose destination kind is `A_RESULT`, then a return of that same argument. `check.c` already handles `A_RESULT` (`check_stmt`, `check_dest`): a function that never returns, a function with no result, then the ordinary result check. The inserted call is not a second return.
- `uses` and `changes` are stored here and enforced there, including through calls.
- Offsets follow the hand-written padding. A quiet struct matches C, which the tests already compare.
- The first error wins, and the text has to match `check.c`. The warnings that still build have to match too.
- `regcheck.c` is the path walk: empty registers, values destroyed by a call, and a preserved result read before the restore.

Nothing in this file changes the language. A hole that shows up in the checker is a stop, the same as in the parser.

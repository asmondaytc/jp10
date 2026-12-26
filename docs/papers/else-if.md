# else if

A design paper for 2.0, of December 24, 2026. It is built, on both sides. The last section has what Ted decided.

Decided already: `else if` is exactly `else { if }`. A chain of 5 or more branches that compare one register with constants, only to set one place to a constant, gets a warning, which suggests a table.

```
if n < 0 {
    mov LOW, r
} else if n = 0 {
    mov NONE, r
} else {
    mov SOME, r
}
```

## How it is written

- **After the `}` of an `if`**, on the same line: `} else if TEST {`. As often as wanted, and at the end an `else { ... }`, or none.
- **After the `}` of a jump's block too:** `je { ... } else if n = 2 { ... }`. That block may have an `else` today, and `else { if }` works there.
- **`TEST`** is what an `if` takes: one test, or several with `&&`, `||` and parentheses.
- **Only `if` may follow `else`** without a brace: not a loop, a jump or a call.
- **One `}` closes each block.** A chain by hand ends in `} } }`, and this does not.
- `if` and `else` are kept words already, so no word becomes a keyword and no program stops building.

## What it means

`A else if B` is read as `A else { if B }`, with the `{` where the `if` stands, and the `}` where the chain ends. After reading, nothing knows which of the two was written. So all of today's rules hold for it, and none is new:

- The flags are destroyed after each test, and in every block of the chain.
- A register has a value after the chain if it has one on every way through. Without a last `else`, one way is that no test was true.
- If a test needs `r11` or `xmm15`, that is lost for all branches after it too.
- `break`, `continue`, `return` and `trap` in a branch leave as they do in any `if`.

## What is written to the `.s`

What `else { if }` writes today, to the byte, when the words stand on the same lines. No new instruction, label or name.

- **Labels:** `.LNAME_ifN_else` and `.LNAME_ifN_end`, as today. Each `if` of the chain has a number of its own, from the one count of the function: the first `if`, then those inside its block, then the `else if`.
- **`.LNAME_ifN_else`** stands before the test of the `else if`. The last `if` of a chain has none if there is no last `else`.
- **`jmp .LNAME_ifN_end`** ends each block that does not leave by itself. It goes straight to the end of the whole chain, never to another jump: all the `_end` labels stand together there, the innermost first.
- **Lines:** the test of an `else if` belongs to its own line, and that line begins there. The `jmp` before it belongs to the block it ends ("Stepping through a chain", below). All `_end` labels are at the line of the last `}`.

This function

```
function f {
    regs rax r : i64

    mov 0, r
    if n = 1 {
        mov 10, r
    } else if n = 2 {
        if r = 0 { mov 20, r }
    } else if n = 3 {
        return 30
    } else {
        mov 40, r
    }
    return r
}
```

gives, between its `mov 0, r` and its `return`:

```
	cmpq	$1, %rdi
	jne	.Lf_if1_else
	movl	$10, %eax
	jmp	.Lf_if1_end
.Lf_if1_else:
	cmpq	$2, %rdi
	jne	.Lf_if2_else
	cmpq	$0, %rax
	jne	.Lf_if3_end
	movl	$20, %eax
.Lf_if3_end:
	jmp	.Lf_if2_end
.Lf_if2_else:
	cmpq	$3, %rdi
	jne	.Lf_if4_else
	movl	$30, %eax
	jmp	.Lf_exit
.Lf_if4_else:
	movl	$40, %eax
.Lf_if4_end:
.Lf_if2_end:
.Lf_if1_end:
```

That is what `jp10 asm` shows today for the same function with `} else { if n = 2 {` and `} } }`.

**The line map** has no new kind of entry. The line of an `else if` has one range, its test: here 6 bytes. The `jmp` counts for the line above it.

`--check` and the test build do nothing of their own here.

## Stepping through a chain

*Added on December 25, 2026, after `else if` was built, and approved by Ted the same day. It is in C on main, as a commit of its own.*

**What was wrong.** The `jmp` that ends a block had the line of the `else`. So the line `} else if n = 2 {` began with the end of the branch above it, and gdb only sees where a line begins:

- A breakpoint on it stopped when the branch above was done, and never when its own test was reached.
- `next` did not show the tests. In the function above, as it stands in `tests/elseif/paper.j10`, the first `if` is on line 14, and the `else if`s are on 16 and 18. With `n = 3`, `next` went 14, 19.

It was so for a hand-written `else { if }` too, and for every `else`.

**The rule: the `jmp` that ends a block has the line of the instruction before it.** So it never has a `.loc` of its own, and the line of the `else` begins at what the `else` does. It holds for each `else`, after an `if` and after a jump's block, and so for both ways of writing a chain.

| The block ends with | The `jmp` has the line of |
|---|---|
| a statement | that statement |
| nothing: the block is empty | the test, or the jump, before the block |
| a loop | the jump at the bottom of the loop |
| another `if` | the last instruction in it |
| `preserve { ... }` | its `}`, where the registers are put back |
| an `asm` block | its last line; in a test build its `}`, where `rsp` is tested |

**Both ways were tried in gdb,** on the function above, called with 1 to 4, with breakpoints on lines 16 and 18:

| | `next` with `n = 3` | Breakpoints stop with `n = 3` | with `n = 1` |
|---|---|---|---|
| before | 14, 19 | nowhere | at 16, though its test does not run |
| (a) a second `.loc` at the test | 14, 16, 18, 19 | nowhere: gdb takes the first of the two places | at 16, as before |
| **(b) the rule above** | **14, 16, 18, 19** | **once at 16, once at 18, at their tests** | nowhere |

Written by hand with `else { if }`, each gives the same.

(b) was also tried with branches that end as in the table before this one, after a jump's block, and in all four builds: a breakpoint stops once at each test that is reached, and `next` shows it.

**What changes, in both translators:**

- **No instruction and no address.** 46 programs with an `else` were built both ways, in all four builds. Without the debug information they are the same to the byte.
- **The `.s`:** one `.loc` less for most of these jumps. A text that `print` uses in the last line of a block is written after the `jmp`, and not before it.
- **`jp10 asm`** shows the `jmp` under the last line of the block, and no longer under `} else {`:

  ```
    15          mov 10, r
                    movl     $10, %eax
                    jmp      .Lf_if1_end
    16      } else if n = 2 {
                .Lf_if1_else:
                    cmpq     $2, %rdi
                    jne      .Lf_if2_else
  ```
- **The line map:** those bytes, 2 or 5 for each jump, count for the line above.
- **A breakpoint on `} else {`** stops at the first statement of that block, when it runs. It stopped when the branch above was done.
- **When a branch is done,** `next` goes straight to what follows the chain.

**What stays:** a statement on the same line as the next test, as in `mov 6, r } else if n = 7 {`. The line begins at that statement, so a breakpoint stops there and not at the test. The same goes for a chain on one line. To step through it, give each branch a line of its own.

## The warning

```
FILE:LINE: warning: N branches here compare REG with a constant, only to set PLACE
    A table in data does it in one line, as in: mov table[REG], PLACE
```

It comes for a chain of 5 or more branches when **every** branch is of this kind:

- **Its test** compares a register with a constant, with `=`. A test of several will do if they are all that, for the same register, joined with `||`: `c = 'k' || c = 'K'`.
- **Its block** is one `mov` of a constant, and nothing else: `{ mov 31, long }`. The constant may be a decimal.
- **All tests** compare the same register, and **all blocks** set the same place: a register, or a variable or field in memory, written the same way.

One branch that is otherwise, and the whole chain gets no warning: another test, a block that calls something, sets two things, has a `return`, or is empty.

- **A chain** is an `if` with all its `else if`s. A hand-written `else { if }`, with nothing else in the `else`, is the same thing and counts the same. Separate `if`s below each other are no chain. After a jump's block, the chain begins at the first `if`.
- **The last `else`** is not a branch, as it tests nothing. What it does makes no difference: it is what a program with a table does when the value is not in it.
- **The register** that is compared is a whole number, not a pointer and not a decimal. It is the register that must be the same, not its name. With `as` it is the same register.
- **A constant** is a number, a character, a `const`, `.len` or a sum. In a test it may stand on either side.
- **It comes once for a chain.** `N` is how many branches it has, without the last `else`. `LINE` is the line of the first test, `REG` the name used there, and `PLACE` what the first `mov` sets, as written.
- It comes when the whole chain has been checked, so after any warning about a chain inside one of its blocks. A mistake in the chain stops the translator first, without it.
- In a library it is as every warning: only for a function the program reaches.
- The program is still built, and its `.s` has nothing different.

**None in the project gets it today.** In 356 files (`lib/`, `apps/`, `games/`, `learn/`, `docs/`, `tests/` and `self/`, without the failing programs) 9,387 `if`s begin a chain. 9,329 have one branch, 56 two, one three, and one four: `self/ptree.j10`, line 1391, `k` with four constants. Those with many tests of one value are written as separate `if`s, 76 in part 3 of stage 12. Made into chains, only the 27 of them that just set or add something could get the warning, and of those only the ones that set.

**There is no way to switch it off,** and none is needed: where it comes, a table does the same in one line. Branches that do work of their own never get it.

## A long chain must not crash

**`./jp10` crashes today when `if`s are nested 48 deep:** `Segmentation fault`, status 139, no message. 46 are taken. It is the same with plain `if`s inside each other, and with `else { if }`. The translator keeps a whole statement, and later the state of every register, on its own stack for each level. That takes about 170 KB a level, of the 8 MB Linux gives.

Nobody nests 48 `if`s by hand. But each `else if` is one level, and a chain of 48 is ordinary. So this is mended first, as a fix of its own, before `else if`:

- What is large goes from the stack to the heap, in the parser (`parse_statement`), and in the register check (`walk_stmt`), and wherever else the tests find it.
- **5,000 is the limit, in both translators.** Blocks, parentheses, signs and the operators of a sum count together. Each `else if` counts as one level, as the `else { if }` it stands for. So a chain has 5,000 branches at most, and fewer inside other blocks. Up to there `check`, `asm`, `build` and `--check` give an ordinary answer.
- **One more gives this,** on the line where it gets too deep:

  ```
  FILE:LINE: error: this is nested more than 5000 deep
      Blocks, parentheses, signs and the operators of a sum count together.  Move some of it to a function or a constant of its own.
  ```
- The answers are the same as before for every program that builds.

The fix was being made in main as this was written. A trial of it took 5,000 nested `if`s, and a chain of 5,000 `else { if }`, and refused 5,001 of each. `self/check` took a chain of 5,000 in 0.3 s, and has no limit yet: it gets the same one, with the same message. At 40 the two give the same listing, to the byte.

## The messages

**Changed.** Its first line said `expected { after else`:

```
FILE:LINE: error: expected { or if after else, found ...
    Write it as: } else { ... }, or: } else if a = 1 { ... }
```

It comes for `else loop {`, `else jg {`, and an `else` at the end of a line with the `if` on the next one (`found the end of the line`).

**Of today, now also for `else if`:**

| Written | Message |
|---|---|
| `else if` on a line of its own, under the `}` | `else must follow the } of a jump block or an if`, and `Write it on the same line: } else {` |
| `} else { ... } else if`, `} elif n = 2 {`, `} elseif` | `expected the end of the line after }, found ...` |
| `} else if {` | `expected a value to compare, found '{'` |
| `} else if n = 2` without a `{` | `expected { after the test, found ...`, and `Write it as: if a = 1 \|\| b = 2 { ... }` |
| a `}` too few | `the { of ... on this line has no closing }`, with the block that is left open: most often that of the function |

All that is wrong inside a test or a block has its message of today, at its own line.

## asm blocks

- **Inside an `asm` block** `else if` is nothing of JP10. `.if`, `.else` and `.elseif` of `as` are its own, and go through as written.
- **An `asm` block may stand in any branch.** An `else` belongs to an `if` or a jump, so none follows an `asm` block. `} else if` below its lines does not end it: the message is that a `{` has no closing `}`, as today for `} else {`.
- **The `.L` labels are not for an `asm` block.** One more `else if` moves the numbers of every `if` after it in the function.
- **A block that leaves a section open** in one branch: the labels and tests of the next branches then stand in that section, as for `else { if }` today. The line map has its rules for it.

## The tools around it

- **`jp10 regs`** shows the state at an `else if` as before its test, on the way that comes there.
- **`jp10 names`, `users`, `where`, `public`, `header`** need nothing. Neither does the editor: both words are in its list.
- **`jp10 learn`** still writes `} else {` with an `if` inside, and does not change. If C it is given has 5 such branches that set one register, `jp10 check` of its output now warns. Its tests ask for no warnings, so they show it if one of the lessons does.

## The documentation

- `docs/reference.md`: `if` in section 7, and the warning. `docs/cheatsheet.md`: one line. `docs/getting-started.md`: where `else` is first used.
- **`docs/why.md`, a new part: tables, assembly's answer to `switch`.** What it should say:
  - A chain asks one question after another. The tenth branch waits for nine tests, and each can be guessed wrong by the processor.
  - A table asks none. The value is the index, and the answer is one `mov`, however long the table is.
  - It is data, so it is read, checked and changed as a list and not as code. Structs with starting values make one line of it several answers.
  - The index is tested before: `if n >= COUNT`, with an unsigned `n`. `--check` tests it too.
  - When a chain is right: few branches, tests of different things, ranges, or work of its own in each.
  - Values far apart: a table of 256 bytes for a character, or a short list to search.
- `docs/ai-start.md`: trap 12 says "There is no `else if`": now, that there is, and when the warning comes. Trap 4 gets `} else if`.
- `PLAN.md`: chapter 4 ("There is no `else if`"), the count under "Questions for the language", and the notes for the version.

## The tests

### The C side, in `tests/`

1. **Equal to the byte:** a script writes each program twice, with `else if` and with `else { if }` on the same lines, and compares the `.s`, the program and the map, plain, with `--check` and in the test build. Chains of 1 to 12, with and without a last `else`, in a loop, in a `preserve` block, inside each other, after a jump's block, with branches that leave, with memory that needs `r11`, and with decimals.
2. **A program that runs,** `elseif.j10`: every branch taken, the last `else`, and none, with the results printed.
3. **Against the register check:** its tools, `pathcheck` and `contract`, make chains too. **`tests/tools/cgen` does not.** It writes C for `jp10 learn`, and `learn` does not write `else if`: it writes `} else {` with an `if` inside, as before. In C, `else if` is no more than an `else` with an `if` in it, which `cgen` makes already, and gcc writes the same instructions for both. So a chain there would test nothing of this.
4. **Failing programs:** each row of the table above, the changed message for `else loop` and for `else` at the end of a line, a register with no value after a chain without a last `else`, and flags used after a chain. No `.expected` of today changes.
5. **Warnings,** in `tests/warnings/`: a chain of 5; of 5 by hand with `else { if }`; of 12, once; one with `||`; one with a constant on the left; one inside a branch of another; one that sets a variable in `data`, one a field, one a decimal; one whose last `else` calls a function.
6. **No warning:** 4 branches; 6 with another test in the middle, and 6 with it at the end; 5 of memory; 5 of a pointer; 5 of a decimal; 5 with `<`; 5 with `&&`; 5 separate `if`s; two registers in turn; 6 where the third, or the last, calls a function, sets another register, sets two, sets a register to a register, adds, returns a constant, or is empty.
7. **Long ones:** 1,000 branches, 1,000 nested `if`s, and 1,000 nested jump blocks, each in `check`, `asm` and `build --check`, with 8 MB of stack. Then 5,000 of each, taken, and 5,001, refused with the message of the limit. All but the chain with `else if` come with the fix.
8. **`regs`, `names`** on the program of point 2, as section 19 does for all. **gdb,** on the function above, with `else if` and by hand: a breakpoint on lines 16 and 18, with `n` from 1 to 4, stops once at each test that is reached, and nowhere else; and `next` with `n = 3` shows 14, 16, 18, 19. The same for a chain whose branches end in each of the ways of "Stepping through a chain", in all four builds. Three marks in `tests/forms/` move with the `jmp`.
9. **The documentation's examples** in section 18, with the changed traps of `ai-start.md`.
10. **Broken copies,** each caught: the `jmp` at the end of a block left out; the `jmp` to its own `_else`; a chain that ends at its first `else if`; the warning at 4, and at 6; the warning once for each branch; the warning when only 5 of the 6 branches just set; memory counted as a register; an `else if` not counted as a level; the blocks not looked at; the place they set not compared; the name compared instead of the register; the `jmp` with the line of the `else`; a second `.loc` at the test; an empty block's `jmp` with the line of the `else`.
11. **Once, by hand:** the `.s` and the warnings of every program in the project, before and after, are the same.

### The JP10 side, in `self/`

1. `self/cparse/` gets the C side's reading. **The dump does not change:** `else LINE`, a block, and the `if` in it, as for `else { if }`. The block's `close` is the line of the last `}`.
2. `ptest.sh` and `ctest.sh` take the new programs, the failing ones and the warnings by themselves.
3. `self/asm/elseif.j10`, with the forms of point 1 of the C side, for `atest.sh`: the `.s`, the program and the map in all four modes. Also both ways of writing it, against each other.
4. The long ones of point 7, for both, with the same listing, and at 5,001 the same message on the same line. `mtest.sh` for the memory.
5. `fuzz.sh`: `else if` among what it makes, with chains of 3 to 7 tests of one register that set one place, now and then with one that does not, so that the count is tried on both sides of 5.
6. `broken.sh`: a row for each broken copy of point 10.

The order: the fix for deep nesting, into main; `else if` in C, into main, after `trap`; the lines of the `jmp` in C, as a commit of its own; then `self/`, with both. `self/atest.sh` compares the `.s`, so the two translators change in the same merge. `self/` does not use `else if` in its own source until main is merged into `selfhost`. When it does, `make` must show how many of its chains get the warning.

## Decided by Ted

1. **Only `=` counts for the warning.** A table answers a value, not a range.
2. **It comes only when every branch just sets the same register or variable to a constant.** That is when a table is the better answer. Branches that do other work get no warning.
3. **`else if` after a jump's block** is taken, as it follows from "exactly `else { if }`".
4. **The fix for deep nesting goes into main first,** as a change of its own.
5. **The limit is 5,000 in both translators.**

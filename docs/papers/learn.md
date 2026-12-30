# jp10 learn, in JP10

A design paper for 2.1, of December 29, 2026. Approved, for 2.1, by Ted that day; the last section has what he decided. Steps 1 to 3 of "The order" are written: the repairs in the C, which are in 2.0.1; `self/learnread.j10`, what gcc and objdump say; and the first half of `self/learn.j10`, the table, the blocks and the values. The rest is not begun.

Decided already: `jp10 learn` moves from the C translator, `src/learn.c` and `src/learn_read.c`, into `self/check`. It uses the instruction table, `self/instr.j10`. The seven known faults are repaired with it. Until then `jp10 learn` says that it comes in 2.1, and `jp10-seed learn` does the work.

What this paper says of the faults was tried on this computer, with gcc 16.2 and objdump 2.47.50. The repairs were first made in a throwaway copy of the C, and the numbers in "The seven faults" are from there. "Found while repairing it" has what came after.

**Found while writing this: learn can be wrong without saying so.** For some divisions `jp10-seed learn` writes JP10 that gives another result than the C, and prints it as right. That is in 2.0 as released. It has the same cause as one of the seven, `r269`. See "The one that says nothing".

## What it does

`jp10 learn FILE.c` shows each function of a C file as gcc compiled it, written in JP10, with the C line beside the first instruction that came from it. It is for reading. It is not a C compiler, it never runs the C, and the translator uses nothing it prints. `docs/learn.md` is the page for users, and stays as it is but for the first paragraph.

Its promise: a function it cannot write exactly gets no JP10, only its C line, gcc's instruction and the reason. It never prints what it is not sure of.

| Step | What it does | In C today |
|---|---|---|
| 1. Read | runs gcc with fixed options, then objdump five times: the instructions, the functions with their variables and types, where each variable lives, the texts, the C line of each address | `learn_read.c` |
| 2. Blocks | cuts the instructions at the jumps | `make_blocks` |
| 3. Values | follows each register: one value, from where it is written to where it is read, gets one name | `values`, `make_webs` |
| 4. Types | gives each value a type, from the C and from how gcc uses it | `assign_types` |
| 5. Shape | makes `loop`, `if`, `else`, `break` and `return` of the jumps | `loops`, `emit_seq` |
| 6. Text | writes the lines and their comments | `emit_insn` |
| 7. Contract | works out `returns` and `changes` | `contracts` |
| 8. Check | runs `jp10 check` on the whole. A function it refuses is refused by learn too, and so is each one that calls it; then once more, until nothing is refused | `check_text` |

None of this changes with the move.

## How it is used

```
jp10 learn FILE.c                  every function of the file
jp10 learn FILE.c NAME             only that one
jp10 learn FILE.c [NAME] -- -DDEBUG=1 -Iinclude
```

As today. What follows `--` goes to gcc, before learn's own options, so learn's own win. The JP10 goes to standard output, and messages go to standard error. The status is 0 when every function asked for was written, and 1 when one was refused or something went wrong.

It needs gcc and objdump. `self/check` itself still contains no C.

## What it refuses

This list stays as it is. The move is not the time to make learn write more.

| Kind | Examples |
|---|---|
| C's silent cut to a smaller type (decision 1, stays for good) | `return x & 1;` as an `int` from a `long` |
| What learn does not write yet | variables on the stack, global variables, `main`, more than six parameters |
| C types with no match | a struct with no name, a struct given as a value, a union |
| Calls | a C function that neither `cstd` nor `cmath` declares, one that takes a function, a format that is not a text in the call |
| Instructions and jumps with no JP10 form | `cmov`, `js`, `jns` |
| Shapes | a loop entered in two places, a jump that would need a label |
| Addresses | an item a fixed number of places from an index, one pointer taken from another |
| What it writes and `jp10 check` refuses | a mistake in learn, caught before it is printed |

The last kind should not happen. It is where the seven faults show.

## The messages

They keep their words, so that the two translators can be compared to the byte. The reasons inside the output are some 70, in the form `docs/learn.md` shows. These stop learn:

| When | The message |
|---|---|
| wrong use | `usage: jp10 learn FILE.c [NAME] [-- OPTIONS]`, and what it does |
| not a `.c` | `FILE is not a C file` |
| no such file | `cannot open FILE` |
| a `'` in the name or an option | `a ' in the file name`, `a ' in the gcc option OPTION` |
| a name JP10 cannot have | `FILE.c: a library's name is the file's, and FILE is not a JP10 name`, or `FILE is a JP10 word, so it cannot be the library's name` |
| no such function | `FILE.c has no function NAME` |
| gcc refuses the C | gcc's own messages, then `jp10 learn: gcc could not compile FILE.c` |
| gcc is not there | `jp10 learn: gcc could not be started`, and `Is gcc installed?` |
| Linux refuses a process, for gcc, objdump or the check | `jp10 learn: TOOL could not be started`, and `Linux refused to start a process. Try it again.` |
| a command of more than 131,072 bytes, the longest word Linux takes | `jp10 learn: the gcc options are too long` |
| objdump fails | `jp10 learn: objdump -d failed`, and `Is objdump (binutils) installed?` |
| objdump writes something new | `jp10 learn: objdump wrote something it does not expect, in WHAT:`, and the line |
| functions were refused | `jp10 learn: 1 of 4 functions not written in JP10: parity` |

**One reason is new,** for the fault in `r191`:

```
#   gcc:  ret
#   why:  the function gives the low 32 bits of rax, last written as 64 bits: C cuts a value to a smaller type without a word here.  JP10 reads a smaller part of a register only through fit, so this is refused (docs/history.md, jp10 learn, decision 1)
```

**Two old faults of the messages** are on the changeover list, and are repaired in both, in the C by jpterm:

- When Linux refuses to start a process, learn says that gcc could not compile the file, and that gcc's messages are above. There are none. It says that gcc could not be started. The same holds for each run of objdump and for the check, where a refusal passed without a word.
- With a `TMPDIR` of about 1,000 bytes or more the commands are cut, and learn says that objdump failed. Now a command is made as long as it is, up to what Linux takes.

`jp10: error: jp10 learn is not in 2.0` goes.

## The seven faults

All seven are random C functions, in `~/.local/share/jp10/learn-faults/learn_faults.c`. learn writes them wrong, its own check refuses them, and so the user sees a refusal with a strange reason. Nothing wrong was printed for these seven.

They are not seven causes. They are six, and one of the seven is repaired already:

| Function | What was wrong | Cause |
|---|---|---|
| `r042` | `r11` is changed and not listed | 1 and 2 |
| `r208` | the same | 1 and 2 |
| `r182` | the same | 1 |
| `r269` | `b was destroyed by x2` | 3 |
| `r159` | `the remainder (i64) does not fit in v12 (u64)` | 4 |
| `r191` | `x2 (u64) does not fit in the result of r191 (i32)` | 5 |
| `r114` | `rdx has two names` | none left: it was the `asm` block that learn wrote for a multiply, and learn calls `lib/wide` since December 27 |
| `group`, found later | `jg after comparing unsigned values` | 6 |

**The causes, and the repairs:**

1. **How wide a division reads.** gcc writes `movl $10, %eax` and then `divq %rcx`. learn sees that 32 bits are written, and does not see that a division reads all 64 of `rax`. So the number becomes a `u32`, and JP10 widens in `r11`, which no contract names. *Repair:* a division, and a multiply with one operand, read their operand and `rax` at the width of the instruction.
2. **A large constant.** `and $0xfffffffffffffffe, %rdx` is one instruction for gcc. For a `u64` JP10 puts that number in `r11` first, and learn does not say so. *Repair:* `r11` goes in `changes`.
3. **A copy that is moved too far.** gcc copies `b` into `rax`, changes `b`'s register, and then divides `rax`. learn leaves the copy out and writes `div x1, b`, which reads `b` after the change. *Repair:* the copy is left out only when its register is not written in between.
4. **The sign of what a division leaves.** `idiv` leaves signed numbers. learn lets the C name they are combined with decide, and that may be unsigned. *Repair:* the instruction decides, and where the C goes on with the other sign the line says it, with `as`.
5. **A cut in the `return`.** The function gives an `int`, made from an `unsigned long`. This is C's silent cut, which learn refuses everywhere else. *Repair:* it refuses it here too, with the reason above. So `r191` is still not written, and that is right.
6. **Two jumps after one compare.** gcc compares a `char` once, and then has `je` and `jg`. learn looks at the first jump only, which has no sign. *Repair:* the first jump that has a sign decides, and the line is `cmp 83, letter as i8`. To write `ja` would be wrong for a letter over 127.

With them `jp10 check` accepts all that learn writes of the 500 functions in that file. Of the seven, `r191` is refused with its reason, and the other six are written.

`r114`, `r208`, `r269` and `group` were compared with their C on 256 inputs each: the same. `r042` and `r182` divide by zero for every input, so C gives no result to compare with. `r159` is still to be compared.

### The one that says nothing

Cause 3 is the dangerous one. In `r269` the changed register has a new name, so the check sees that `b` is gone. When the C changes the *same* variable, the name stays, and nothing sees it:

```
unsigned t007(unsigned b, unsigned c)
{
    unsigned x1 = b * b;
    unsigned old = b;
    b <<= 20;
    return (old / c) * b + x1;
}
```

```
    shl 20, b
    div c, b -> v2                      # gcc: movl %edi, %eax; movl $0, %edx; divl %esi
```

The division has to read the old `b`. For 1001 and 7 the C gives 4068428305, and what learn writes gives 1002001.

I wrote 240 small functions of this shape. learn wrote 232 of them, and **70 gave another result than their C** for one pair of numbers, 1001 and 7. With the repair it writes all 240, and all give what their C gives.

The random functions of the tests did not find it. In ten new files of 500, everything learn wrote agreed with its C, so they hardly ever have this shape.

### There are more than seven

Ten other files of 500 random functions, from other seeds, show 74 more that only learn's own check refuses:

| | Refused by its own check | Written |
|---|---|---|
| today | 74 of 5,000 | 1,834 |
| with the six repairs | 39 | 1,867 |
| with two more | 19 | 1,891 |

The two more are as small as the others:

7. **A register read by its old name.** For `add %rdi, %rdi` learn gives the register its new name, and then reads it by the old one. The bits are the same, and the check refuses it for nothing.
8. **A sign that is not said** when a new name takes over a register with the other sign: `mov b as u64, x1`.

All that was written agreed with its C, on up to 300 random inputs for each function. I tested that for today's learn and for the last line, not for the one between. On the twelve lessons, the seven files of `tests/learn/` and the 79 files of `src/` and `tests/tools/`, all eight repairs change nothing: not a byte of the first two, and the same 103 functions of the last.

The 19 that are left have many small causes: a decimal kept in `r14`, an argument C cuts, a shift of a byte. They are refused, so nothing wrong is printed.

### Found while repairing it

Cause 3 was not the only one that says nothing. The repair was tested with C that the random functions never had, and three more came out, all in 2.0:

| The C | What learn wrote | Now |
|---|---|---|
| `x = it[n].price; n += 3;` | reads `it[n]` after the change | refused |
| `b & 0xFFFFFF00` | `mov 0`: all of `b` is lost | refused |
| `(long)(unsigned)c`, for a negative `signed char` | a negative number | refused, or written with `as u32` |

- **An index that has changed.** gcc copies the index and scales the copy by 16. learn leaves both steps out and reads the index itself. *Repair:* it asks the same question as for a division, `copy_outlives`: is the register written on any way from the copy to its use, over blocks and loops too?
- **A register written in part.** `movb $0, %dil` changes 8 bits and keeps the rest, and JP10 gives a name a whole new value. *Repair:* refused when more is read later than was written.
- **Zeros above a signed number.** A 32-bit instruction leaves zeros in the upper half, and JP10 widens a signed number by its sign. *Repair:* refused, but for a plain `mov`, which can say `as u32`. An unsigned division leaves zeros in JP10 too, and is written.

`tests/learn/faults.c` and `moved.c` have a function for each cause. `cgen DIR 500 1 copies` makes functions that copy a value, change what was copied, and use the copy. `jp10-seed learn` of 2.0 gets functions wrong in each of the six such files it was tried on.

One thing is left, and says itself: gcc works out `x % 7` with `8 * q - q`, which may wrap on the way. A `--check` build stops there for a very large number. The normal build is right.

## How it uses the instruction table

Cause 1 came from knowing one thing in two places. The function `effects` in `learn.c` knew that a division reads `rax`. The list of widths, 500 lines further down, did not. `learn.c` compares instruction names in quotes all over, as `self/check` did before the table.

In JP10 each fact stands once:

- **`self/instr.j10`** says what a JP10 instruction does: whether its last operand is read, written or both (`second`), what it does to the flags (`flags`), and the sign it is for (`sign`). For a jump it says which is its opposite and which is the same test for the other sign, so learn's own lists of jumps go.
- **A second, small table in `self/learn.j10`** says what gcc's names mean. The paper on the instruction table left these to a table of machine instructions, which comes with the disassembler. learn needs only the names gcc uses, some 60:

| Field | What | For `divq` |
|---|---|---|
| `name` | gcc's name, without the letter for the size | `div` |
| `instr` | the JP10 instruction, by its place in `instrs`, or none | `I_DIV` |
| `form` | which part of learn writes it | a division |
| `also_reads` | registers it reads that are not in its operands | `rax`, `rdx` |
| `also_writes` | the same, for those it writes | `rax`, `rdx` |

**One function, `reads_of`,** gives what an instruction reads: each register, and how many of its bits. The values, the widths, the signs, the silent cuts and the contract all ask it. No other place knows that a division reads `rax`.

**One function decides whether a line may move,** `can_move`. learn leaves copies out in four places: before a division, a multiply, a call, and after a call. Each has rules of its own today, and the division lacked one. In JP10 all four ask `can_move`, which looks at every line between.

`src/` keeps its own lists. That is how the two check each other.

## How it is built

- **Two new libraries:** `self/learnread.j10`, what gcc and objdump say, and `self/learn.j10`, the rest. `check.j10` gets the command.
- **How large:** `header.c` has 2,482 lines and `header.j10` 5,336; `users` went from 699 to 1,435. learn has 6,531 lines of C, so it will be about 14,000 lines of JP10. It is the largest piece since the checker.
- **It works under the guardian,** as `header` and `users` do. gcc and objdump are started the same way, a signal leaves nothing behind, and the folder in `TMPDIR` goes on every way out.
- **It checks by starting itself,** `jp10 check` on the file in its folder, as the C does. So the check is exactly the user's.
- **Refusing a function in the middle.** The C jumps out with `longjmp`, over all the functions in between. JP10 has no such hidden way out. Each function that can refuse returns whether it did, and its caller asks: `if place(...) = 0 { return 0 }`. The reason and the instruction are kept in one place, and the first one stays. `jp10 check` lets a caller forget to ask, as `call place(...)` alone is no mistake in JP10. So `self/learntest.sh` looks for that: a function that can refuse may stand only in a test or a `mov`.
- **Everything is made first and printed at the end,** and a failed write is an error with status 1.

## The tests

### Against jp10-seed learn

`self/learntest.sh`, a new part of the gate. Both programs get the same command, and standard output, standard error and the status have to be the same to the byte. `self/allowed.list` gets no line for learn, and its three lines go.

- the twelve lessons and `tests/learn/*.c`
- the 79 files of `src/` and `tests/tools/`
- the 500 random functions of the tests, and 500 each from three more seeds
- one function by name, options after `--`, and every message that stops learn
- gcc and objdump replaced by scripts: one that fails, one that is not there, one that writes a line nobody expects, and the real output cut off in many places. No answer may be a crash

The gcc of the computer does not matter here, as both read the same output.

### Against the C

Two programs with the same fault agree. So the comparison is not enough, and the C decides:

- **Section 24 of `make test`** runs `jp10 learn` in place of `jp10-seed learn`: what it writes is built in the three ways, and run against its C on random inputs.
- **`tests/learn/faults.c`,** new: the seven, `group` and `t007`, each under a name that says what it is for. What is written agrees with its C, and `r191` is refused with its reason.
- **`tests/learn/moved.c`,** new: divisions, multiplies and calls whose number is changed after it was copied, in the shapes of the 240. This is what the random functions never had.
- **`cgen` gets the shape too,** with the word `copies`: a copy, a change of the variable, and a use of the copy. The 500 functions without it stay the same.
- **learn's own check refuses nothing** of the 500 that section 24 uses, as now. For the three more seeds the gate has the number, and it may only go down.

### Broken copies

`self/broken.sh` gets rows for learn: one at least for each of the repairs, for each rule of `can_move`, for each kind of reason, and for each way objdump's text can be wrong. Each has to be caught by a line that says `FAIL`.

### What it costs

The seed takes 1.7 seconds for 500 functions and about 10 for the 79 files. I expect the new part of the gate to stay under a minute of work, in parts that run side by side. Rig gets the measured numbers.

## The documents

- `docs/learn.md`: the first paragraph goes, as `jp10` has learn again. The section on tests gets the new files.
- `docs/reference.md`, `docs/cheatsheet.md`, `PLAN.md`, `self/HANDOFF.md` and the usage text of `jp10`.
- The notes for 2.1 say that learn could be wrong for some divisions in 2.0, and that it is repaired.

## The order

I stop and report after each step.

1. **The repairs in the C,** with `faults.c` and `moved.c`. A commit of its own, before any JP10. From then on `jp10-seed learn` is right, and it is what the JP10 is compared with.
2. **`learnread.j10`:** what gcc and objdump say.
3. **The table, the blocks and the values.**
4. **The types.**
5. **The shape and the text.**
6. **The contract, the check and the command,** under the guardian. The gate compares everything from here on.
7. **The broken copies and the documents.**

To compare steps 2 to 5 before the command is there, small programs print what was found after each, one in C and one in JP10. `self/learnshow.j10` does it for step 2 and `self/learnwork.j10` for steps 3 and 4, and `self/cparse/` has the same two, made of `src/learn_read.c` and `src/learn.c` themselves. `self/learntest.sh` compares them. Where the C one has no answer, because it crashes, the test compares what it wrote before that, prints the reason and counts the case.

## Decided by Ted

On December 29, 2026:

1. **The C first,** as a commit of its own. The translator writes it, jpterm reviews it as the owner of `src/`, and then it goes to Rig.
2. **All eight repairs.** The three found later are of the same kind and went with them.
3. **What only `jp10 check` refuses may stay refused,** each with its reason. That was 19 of 5,000, and is 16 with all the repairs.
4. **The release notes of 2.0 say that learn can be wrong.** Whether the repair goes out before 2.1 is decided after its full round.

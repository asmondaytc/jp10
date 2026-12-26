# The instruction table

A design paper for 2.0, of December 24, 2026. Nothing in it is built. The last section has what Ted decided.

Decided already: one table, for the JP10 side only. `self/` uses it, and later `learn`, the disassembler, the optimizer and the editor's syntax list. `src/` keeps its own lists, so the C translator stays an independent check: the same output from both proves the table right. A second table, of machine instructions with their opcodes, comes when the disassembler starts.

Nothing changes for a program: not a message, not an instruction, not a byte. This is about how the translator knows what it knows.

## Why

What `self/` knows of an instruction is spread over the code as names in quotes. `self/check.j10` compares a name with one of the 38 instructions or 16 jumps on 238 lines, in 30 functions. Five lists of names stand beside them. A few of the functions are only a list, written as code:

```
mov is_op(s0, "shl"), y
if y != 0 { mov 1, ans }
mov is_op(s0, "shr"), y
if y != 0 { mov 1, ans }
...
```

A tool that needs the same facts would have to write them again. With a table each fact stands once, on the line of its instruction, and can be read there.

Speed is not the reason. The comparing of instruction names is a small part of the time `self/check` takes; most of what it spends on names goes to finding constants and functions.

## Where it is

**`self/instr.j10`,** a library with `public` entries and no code: `const`, `struct` and `data`. Its four lists:

| Name | Items | What |
|---|---|---|
| `instrs` | 38 `Instr` | the instructions |
| `jumps` | 16 `Jump` | the jumps |
| `left_out` | 5 `LeftOut` | instructions JP10 refuses, with what to write: `cvttsd2si` and its family of four, and `ud2`, from the paper on `trap` |
| `foreign_jumps` | 18 `reads *u8` | jumps that JP10 has not: `jmp`, `js`, `jna` and so on |

It uses starting values for structs. So it waits until those are in both translators, and main is merged into `selfhost`. In the build order that is after `ask`, and before the profiler.

Keywords, types and registers are not instructions. They stay in `self/ptree.j10`.

## An instruction

```
struct  Instr {
            name      : reads *u8,      # as written, and as GAS has it
            decimal   : reads *u8,      # for the hint: "add" makes addsd or addss
            if_signed : u16,            # the jumps that may follow, for a signed value
            if_not    : u16,            # and for any other
            id        : u8,             # its own place in the list
            kind      : u8,             # which part of the translator does it
            operands  : u8,             # 1 or 2
            second    : u8,             # what it does with its last operand
            sign      : u8,             # which numbers it takes
            pointers  : u8,             # 1: it takes a pointer
            from      : u8,             # a decimal it reads: 64 or 32, else 0
            to        : u8,             # a decimal it ends in: 64 or 32, else 0
            flags     : u8,             # what it does to the flags
            _pad      : u8[3] }
```

32 bytes, so the list is 1,216 bytes of data.

**The names of the numbers,** all `public` in `const`:

| Field | Values |
|---|---|
| `kind` | `IK_MOVE` 1, `IK_ADDRESS` 2, `IK_FIT` 3, `IK_ONE` 4, `IK_ARITH` 5, `IK_COMPARE` 6, `IK_SHIFT` 7, `IK_MULTIPLY` 8, `IK_DIVIDE` 9, `IK_DECIMAL` 10, `IK_CONVERT` 11 |
| `second` | `S_READ` 1, `S_WRITE` 2, `S_BOTH` 3 |
| `sign` | `ANY_SIGN` 0, `ONLY_SIGNED` 1, `ONLY_UNSIGNED` 2 |
| `flags` | `F_KEEP` 0: as they were. `F_LOSE` 1: destroyed. `F_SET` 2: set, and `if_signed` and `if_not` say for which jumps |
| the jumps | the sums of today: `J_EQUAL` 15, `J_SIGNED` 240, `J_UNSIGNED` 3840, `J_OVERFLOW` 12288, `J_FIT` 3, `J_ABOVE` 3072, `J_PARITY` 49152, `J_ORDERED` 783 |

`K_` is taken in `self/`, by the kinds of words in `ptree.j10` and the types in `header.j10`, so the kinds here start with `IK_`. Should another name clash, the program does not build.

**`I_NAME` is an instruction's place:** `I_INC` 0, `I_DEC` 1, up to `I_CVTSD2SS` 37. They are for a rule that is about one instruction, and there are few.

### All of it

The order is that of `src/parse.c`, those with one operand first. `E`, `S`, `U`, `O` are `J_EQUAL`, `J_SIGNED`, `J_UNSIGNED`, `J_OVERFLOW`. An empty place is 0.

| `name` | `kind` | `operands` | `second` | `sign` | `pointers` | `from` | `to` | `flags` | `if_signed` | `if_not` | `decimal` |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `inc` | one | 1 | both | any | | | | set | E S O | E | |
| `dec` | one | 1 | both | any | | | | set | E S O | E | |
| `neg` | one | 1 | both | any | | | | set | E S O | E U | |
| `not` | one | 1 | both | any | | | | keep | | | |
| `mov` | move | 2 | write | any | 1 | | | keep | | | |
| `add` | arith | 2 | both | any | 1 | | | set | E S O | E U | `add` |
| `sub` | arith | 2 | both | any | 1 | | | set | E S O | E U | `sub` |
| `and` | arith | 2 | both | any | | | | set | E S | E U | |
| `or` | arith | 2 | both | any | | | | set | E S | E U | |
| `xor` | arith | 2 | both | any | | | | set | E S | E U | |
| `cmp` | compare | 2 | read | any | 1 | | | set | E S | E U | `ucomi` |
| `test` | compare | 2 | read | any | | | | set | E S | E U | `ucomi` |
| `shl` | shift | 2 | both | any | | | | lose | | | |
| `shr` | shift | 2 | both | unsigned | | | | lose | | | |
| `sar` | shift | 2 | both | signed | | | | lose | | | |
| `rol` | shift | 2 | both | any | | | | lose | | | |
| `ror` | shift | 2 | both | any | | | | lose | | | |
| `imul` | multiply | 2 | both | any | | | | set | O | none | `mul` |
| `fit` | fit | 2 | write | any | | | | set | `J_FIT` | `J_FIT` | |
| `lea` | address | 2 | write | any | 1 | | | keep | | | |
| `div` | divide | 2 | read | unsigned | | | | lose | | | `div` |
| `idiv` | divide | 2 | read | signed | | | | lose | | | `div` |
| `addsd` `subsd` `mulsd` `divsd` | decimal | 2 | both | any | | 64 | 64 | keep | | | |
| `sqrtsd` | decimal | 2 | write | any | | 64 | 64 | keep | | | |
| `ucomisd` | decimal | 2 | read | any | | 64 | 64 | set | `J_ABOVE` + `J_PARITY` | the same | |
| `addss` `subss` `mulss` `divss` | decimal | 2 | both | any | | 32 | 32 | keep | | | |
| `sqrtss` | decimal | 2 | write | any | | 32 | 32 | keep | | | |
| `ucomiss` | decimal | 2 | read | any | | 32 | 32 | set | `J_ABOVE` + `J_PARITY` | the same | |
| `cvtsi2sd` | convert | 2 | write | any | | | 64 | keep | | | |
| `cvtsi2ss` | convert | 2 | write | any | | | 32 | keep | | | |
| `cvtss2sd` | convert | 2 | write | any | | 32 | 64 | keep | | | |
| `cvtsd2ss` | convert | 2 | write | any | | 64 | 32 | keep | | | |

- **`set` with no jump at all** means that what is there cannot be used: `imul` on an unsigned value. The message is that of destroyed flags, as today.
- **A division's two answers** are not operands. They are written, and `second` is about the number divided.
- **`mov`, `fit` and `lea`** take decimals too, or their address, by rules of their own. So `from` and `to` are 0.

**Tried against `./jp10`:** 1,434 small programs, each instruction with up to six types, and each one that is taken with all 16 jumps behind it. The rows for `sign`, `pointers`, `from`, `to` and the flags are right for all, but for one fault in `./jp10` itself: see "Found on the way".

### As it is written

One line for each row, so that a change to one shows as one line. For example:

```
{ name = "inc", id = I_INC, kind = IK_ONE, operands = 1, second = S_BOTH, flags = F_SET, if_signed = J_EQUAL + J_SIGNED + J_OVERFLOW, if_not = J_EQUAL },
{ name = "shr", id = I_SHR, kind = IK_SHIFT, operands = 2, second = S_BOTH, sign = ONLY_UNSIGNED, flags = F_LOSE },
{ name = "cvtss2sd", id = I_CVTSS2SD, kind = IK_CONVERT, operands = 2, second = S_WRITE, from = 32, to = 64 },
```

A field that is not given is 0, and each 0 is the plain case: no pointer, any sign, no decimal, flags kept. `kind`, `operands` and `second` have no 0, so a forgotten one shows.

## A jump

```
struct  Jump { name: reads *u8, id: u8, opposite: u8, other: u8, same: u8, _pad: u32 }
```

`id` is the jump's place, and `1 << id` its bit in the sums above. `opposite` is taken when this one is not. `other` is the same test for the other sign, or `NO_JUMP`, 255. `same` is the jump it is another name of: itself for all but `jz` and `jnz`.

| `id` | `name` | `opposite` | `other` | `same` |
|---|---|---|---|---|
| 0 | `je` | `jne` | | `je` |
| 1 | `jne` | `je` | | `jne` |
| 2 | `jz` | `jnz` | | `je` |
| 3 | `jnz` | `jz` | | `jne` |
| 4 | `jl` | `jge` | `jb` | `jl` |
| 5 | `jle` | `jg` | `jbe` | `jle` |
| 6 | `jg` | `jle` | `ja` | `jg` |
| 7 | `jge` | `jl` | `jae` | `jge` |
| 8 | `jb` | `jae` | `jl` | `jb` |
| 9 | `jbe` | `ja` | `jle` | `jbe` |
| 10 | `ja` | `jbe` | `jg` | `ja` |
| 11 | `jae` | `jb` | `jge` | `jae` |
| 12 | `jo` | `jno` | | `jo` |
| 13 | `jno` | `jo` | | `jno` |
| 14 | `jp` | `jnp` | | `jp` |
| 15 | `jnp` | `jp` | | `jnp` |

`JMP_JE` to `JMP_JNP` are the names of the places. The list for `if`, `rel_jumps`, stays in `check.j10`: it is about the six signs a test is written with. It holds places, not texts.

## How self/ uses it

- **The parser looks a word up once.** `Stmt` gets `instr`, `jump_id` and `bottom_id`, an `i32` each, or -1. The names `op`, `jump` and `bottom` stay beside them, for the messages and the listing. After the parser nobody compares a name to know what a line is.
- **A rule for a group asks the row:** `is_shift` becomes `kind = IK_SHIFT`.
- **A rule for one instruction asks its place:** `if id = I_SUB`.

| Today, in `check.j10` | With the table |
|---|---|
| `sse_size`, `is_cvt_op` | `from`, `to`, `kind` |
| `is_shift`, `is_ucomi` | `kind`; `from` with `flags` |
| `writes_only`, `keeps_flags` | `second`, `flags` |
| `flags_after_op` | `flags`, `if_signed`, `if_not`. What stays is which type decides, for `cmp` and `test`, and the 8-bit `imul` |
| `jump_bit`, `jump_pairs`, `other_kind` | the jump's `id`, `opposite`, `other` |
| `check_jump`, `jump_condition`, `jump_sides` | jumps by place |
| `walk_op`, `var_op` | `second`: is the last operand read, written, or both |
| `check_pointer_op` | `pointers`; `add`, `sub` and `cmp` by place |
| `decimal_hint` | `decimal`; the text for `neg` stays |
| `emit_op`, `scratch_needed`, `check_op_types` | `kind` |
| what `jp10 notes` counts as a read: the nine instructions that change a variable and set the flags | `second` is `S_BOTH`, `flags` is `F_SET` |
| `word_names`, `word_kinds`, `instead_names`, `instead_hints` | the four lists, and the rest of the words in `ptree.j10` |

### What stays code

A table holds what is the same question for every instruction. These are rules, and stay where they are, with the instruction's place in the `if`:

- the flags after an 8-bit `imul` are destroyed, though it is signed;
- which scratch registers a line needs;
- that a division uses `rax` and `rdx`, and a shift `rcx`;
- what adding to a pointer means, and the texts of all messages;
- which GAS lines come out of `fit`, `div`, `imul`, `lea` and `mov`. For the others the line is `name`, with `b`, `w`, `l` or `q` when `from` and `to` are 0.

### Two rules for the table

1. **No field without a reader.** A field that nothing in `self/` reads is not tested by the gate, and would be wrong one day without anyone knowing. A tool that needs a new fact adds the field, and its test, with itself.
2. **No name in quotes decides anything.** After the last step no line of `self/` outside `instr.j10` compares a word with the name of an instruction or a jump. Names in quotes stay where text is written, as in `emit_sized("mov", bits)`. The parser's test for `mov f(...)` asks for `I_MOV`, so there is no exception.

## The editor

`editor/lite-xl/jp10/syntax.lua` has five lists of its own: keywords, instructions, jumps, types and registers.

- **`self/words.j10`,** a small program, prints them from the translator's own lists: instructions, jumps and `left_out` from `instr.j10`, the others from `ptree.j10`. `sh self/words.sh` writes the output to `editor/lite-xl/jp10/words.lua`, and `sh self/words.sh check` compares.
- **`words.lua` is committed.** The editor needs no `self/` to run. `make install` copies it with the others.
- **`syntax.lua`** reads it with `dofile`, from its own folder, as `jp10.lua` reads the parts, and keeps everything else. `J.syntax_words` stays, with the same five names.

The file, to the byte, with `...` for the rest of a line:

```
-- Written by sh self/words.sh, from the translator's own lists.  Do not edit.
return {
  keywords = { "program", "const", "struct", ... },
  instructions = { "inc", "dec", "neg", "not", "mov", ... },
  jumps = { "je", "jne", "jz", "jnz", ... },
  types = { "i8", "i16", "i32", "i64", ... },
  registers = { "rax", "rbx", "rcx", "rdx", ... },
}
```

- **`keywords`** are the words of `ptree.j10`, up to `trap`, and then the five of `left_out`, up to `ud2`: the list of `src/parse.c`, which `tests/editor` wants to the word.
- **Words that are coloured but not reserved,** `ask` and `asks`, are in no list of the translator's kept words, and so not in this file. They stay in `syntax.lua`, by hand, outside `J.syntax_words`.
- The order in each list is that of `src/parse.c`. `_` is left out, and so is `callback` among the types, as it is a keyword. `foreign_jumps` is left out.
- **The test in `tests/editor` that compares the lists with `src/parse.c` stays.** Until now it checked that a copy was not forgotten. From now on it compares the table with the C side's own lists.

## What comes later

Nothing here is built for these. It says why the table will do.

- **`learn`** stays in C for 2.0, and keeps its own lists. When it is ported it needs two things. From this table: what a gcc instruction is called in JP10, and whether its last operand is read, written or both. From the second table: the names gcc uses that JP10 has not, such as `movslq`, `cltq`, `sal`, `mul`, `cmov` and `push`.
- **The second table,** of machine instructions, has a row for each form with its opcode, and in it the `I_` place of the JP10 instruction it belongs to, or none. So nothing of this table is written twice there. `trap` is a statement and `ud2` its machine instruction, so that pair belongs there too. In this table `ud2` is only a word that is refused.
- **The disassembler** reads bytes with the second table and writes the names of the first.
- **The optimizer** asks what an instruction reads, writes and does to the flags: `second`, `flags`. It will want the registers a division and a shift use without naming them. That is a field to add then, with its reader.

## asm blocks

The lines of an `asm` block are GAS, and `jp10` does not read them as instructions. The table has no part in them. An instruction the table lacks is written there as today.

## Adding an instruction

1. In C, in `src/`, as today, with its tests. Into main.
2. In `self/`: one row and its `I_` name, at the place `src/parse.c` has it. The places after it move, and only their names are used.
3. A new `kind` only if no part of the translator does it yet.
4. `sh self/words.sh`. The gate says so if it was forgotten.

## The messages

No message is new, gone or changed. One stays that no program can reach: `internal error: the register check does not know the jump J`. With the table a jump is known or it is none, so it goes from `self/`. C keeps it.

## The order of the work

Each step is a commit with the gate passed, and changes no output.

1. `instr.j10`, and the test of the table by itself. Nothing uses it.
2. The parser: the lists in `ptree.j10`, and the three new fields of `Stmt`.
3. The checks of types and pointers.
4. The register check and the variables: flags, jumps, what is read and written.
5. The lowering and the listing.
6. The editor's file. This one leaves `self/`, so the sections it touches are run alone first, and then the full `make test`, which must pass on exactly the version that is committed.
7. The search for names in quotes joins the gate.

## The tests

### The C side

Nothing in `src/` changes, and no test of it. `tests/editor` keeps its three checks of the lists. That is the point: what the table is tested against has not moved.

### The JP10 side, in `self/`

1. **The table by itself,** `self/itable.j10`, a program in the gate: every `id` is the item's own place; no name twice, in all four lists together and the keywords; `kind`, `operands` and `second` within their values; `if_signed` and `if_not` 0 unless `flags` is `F_SET`; `opposite` of the `opposite` is the jump itself, and so is `other` of the `other`; a jump and its `opposite` are in the same group; `from` and `to` are 0, 32 or 64.
2. **The grid,** `self/grid.sh`, in the gate. For each instruction: every one of the ten types, and a pointer, as its last operand, and as its first the same type, a constant, and a smaller type. For each that is taken: all 16 jumps after it. For each jump: a jump of its own, a block, a loop's bottom and `break`. `./jp10` and `self/check` have to say the same, to the byte: message, `.s` and status. The trial of 1,434 took about a second for one translator.
3. **All of the gate** as it is: `ptest.sh`, `ctest.sh`, `atest.sh` in four modes, `dtest.sh`, `utest.sh`. No expected file changes. `dtest.sh` has `jp10 notes`. `ptest.sh` prints names, so the new fields do not show.
4. **`regs`** on the grid's programs, for the texts of `jump_condition`.
5. **`fuzz.sh`,** `c`, `math` and `dec`, 3,000 each, in all four modes, after steps 3, 4 and 5.
6. **Every cell is needed,** `self/cells.sh`, beside `broken.sh` and not in the gate. It changes one field of one row to another value it may have, builds a copy, and runs points 1 and 2 on it. One of them has to fail. For 38 rows that is about 400 copies, of 3 seconds each to build, 4 at once. Cells that cannot matter are listed in the file, each with why: `if_signed` of `shr`, which no signed value reaches. Run at the end of steps 5 and 7, and whenever a row changes.
7. **No name in quotes:** a search in `self/*.j10` for a comparison with one of the 54 names, from step 7 on in the gate. The script takes the names from the table itself.
8. **The editor:** `sh self/words.sh check` in the gate, and `make test`'s section 20 with the real editor.
9. **Size and time:** `mtest.sh` for the memory. `self/check check self/check.j10` takes no longer than before.
10. **`broken.sh`:** the rows that name a line that is gone get the new line, and `ftest.sh` says which those are. New rows: the parser gives the place of the next instruction; `other` used for `opposite`; `if_not` used for a signed value; the 8-bit `imul` forgotten.

## Found on the way

**`div` takes decimals, in both translators.** The trial found it. `div` asks for an unsigned number, and a decimal is not signed, so it passes. What `./jp10 check` says nothing about:

| Written, `b` and `q` an `f64` | What happens |
|---|---|
| `div a, b -> q, _` with `a` an `f64` | `as could not assemble this line`, and `This is a bug in jp10` |
| `div n, b -> q, _` with `n` a `u64` | it is built, and divides the bits of the decimal: a wrong answer, and no message |
| `div 2, b -> q, _` | the same: `7.5` by `2` prints `2.89010703334008e-154` |
| `idiv a, b -> q, _` | refused, with `Use div`, which is wrong advice |

It should say, for both instructions and an `f32` too, in the words the other instructions have already:

```
FILE:LINE: error: div works on whole numbers, and b is f64
    For decimals, use divsd.
```

It is a fault in a released version, and a fix of its own: in `src/`, with a program in `tests/errors/` for each row, into main, and then in `self/`. It should not wait for the table. In the table `div` and `idiv` are right as they stand: `from` and `to` are 0.

## Decided by Ted

1. **It waits for the starting values of structs,** in both translators.
2. **No field without a reader in `self/`.** Nothing is put in for the disassembler or the optimizer now.
3. **The jumps, the left-out instructions and the foreign jumps** are in the same file.
4. **The editor gets all five lists from the translator,** in a file that is written by a script and committed.
5. **Rules about a single instruction stay code.**
6. **The `div` fault** is fixed in main as a change of its own, before the table.

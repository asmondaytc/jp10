# The instruction table

A design paper for 2.0, of December 24, 2026, changed on December 26: the table is also printed, by `jp10 instructions`, and what the editor and the documentation say of the instructions is made from that. Ted approved it on December 26. The table and the command are built, and the editor and the two documents have what is made from them; what is left is to commit `self/words.sh`, the script that writes it, with its test and its place in the gate. What it says of “today” is how things were before. The last section has what Ted decided.

Decided already: one table, for the JP10 side only. `self/` uses it, and later `learn`, the disassembler, the optimizer and the editor's syntax list. `src/` keeps its own lists, so the C translator stays an independent check: the same output from both proves the table right. A second table, of machine instructions with their opcodes, comes when the disassembler starts.

Nothing changes for a program: not a message, not an instruction, not a byte. This is about how the translator knows what it knows, and how others can ask it. There is one new command, `jp10 instructions`.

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

Five places outside the translator have written them again already, or lack them:

| Place | Today |
|---|---|
| The editor's colours, `syntax.lua` | five lists by hand, held against `src/parse.c` by a test |
| The editor's completion | the system calls after `ask`, and no instruction |
| The cheat sheet, "Instructions" and "Jumps" | by hand, and nothing checks them |
| The reference, "6. Instructions" | by hand, and nothing checks it |
| The words JP10 keeps for itself | in no document: a program finds out when it is refused |

With `jp10 instructions` all of them come from the table.

Speed is not the reason. The comparing of instruction names is a small part of the time `self/check` takes; most of what it spends on names goes to finding constants and functions.

## Where it is

**`self/instr.j10`,** a library with `public` entries and no code: `const`, `struct` and `data`. Its lists:

| Name | Items | What |
|---|---|---|
| `instrs` | 38 `Instr` | the instructions |
| `jumps` | 16 `Jump` | the jumps |
| `left_out` | 5 `LeftOut` | instructions JP10 refuses, with what to write: `cvttsd2si` and its family of four, and `ud2`, from the paper on `trap` |
| `foreign_jumps` | 18 `reads *u8` | jumps that JP10 has not: `jmp`, `js`, `jna` and so on |

It uses starting values for structs, which are in both translators, and merged into `selfhost`. In the build order it comes after `ask` and after C is out of `self/check`, and before the profiler.

Keywords, types and registers are not instructions. They stay in `self/ptree.j10`, and `jp10 instructions` prints them from there.

## An instruction

```
struct  Instr {
            name      : reads *u8,      # as written, and as GAS has it
            decimal   : reads *u8,      # for the hint: "add" makes addsd or addss
            does      : reads *u8,      # what it does, in a few words: "b = b + a"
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

40 bytes, so the list is 1,520 bytes of data, and the texts.

**`does`** is for people: `jp10 instructions` prints it, and the completion, the reference and the cheat sheet's jumps show it. `a` is the first operand and `b` the last, as in the reference. It has no tab, no `|` and no line end, and at most 60 characters.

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

**What `does` says:**

| `name` | `does` |
|---|---|
| `inc` `dec` `neg` `not` | `b = b + 1`, `b = b - 1`, `b = -b`, `every bit of b the other way` |
| `mov` | `b = a` |
| `add` `sub` `and` `or` `xor` | `b = b + a`, `b = b - a`, `b = b and a, bit by bit`, `b = b or a, bit by bit`, `b = b xor a, bit by bit` |
| `cmp` `test` | `compares b with a, for the jump after it`, `looks at b and a, bit by bit, for the jump after it` |
| `shl` `shr` `sar` | `moves the bits of b left by a`, `moves the bits of b right by a, zeros in`, `moves the bits of b right by a, the sign stays` |
| `rol` `ror` | `turns the bits of b left by a`, `turns the bits of b right by a` |
| `imul` | `b = b * a` |
| `fit` | `b = a, if a fits in b; the jump after it asks` |
| `lea` | `b = the address of a` |
| `div` `idiv` | `b / a -> quotient, remainder: unsigned`, `b / a -> quotient, remainder: signed` |
| `addsd` `subsd` `mulsd` `divsd` `sqrtsd` | `b = b + a, f64`, `b = b - a, f64`, `b = b * a, f64`, `b = b / a, f64`, `b = the square root of a, f64`; with `ss`, `f32` |
| `ucomisd` `ucomiss` | `compares b with a, f64, for the jump after it`; `f32` |
| `cvtsi2sd` `cvtsi2ss` | `b = a, from a whole number to f64, rounded`; `f32` |
| `cvtss2sd` `cvtsd2ss` | `b = a, from f32 to f64`, `b = a, from f64 to f32, rounded` |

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
struct  Jump { name: reads *u8, does: reads *u8, id: u8, opposite: u8, other: u8, same: u8, _pad: u32 }
```

`does` is its test, as in `b less than a, signed`. `id` is the jump's place, and `1 << id` its bit in the sums above. `opposite` is taken when this one is not. `other` is the same test for the other sign, or `NO_JUMP`, 255. `same` is the jump it is another name of: itself for all but `jz` and `jnz`.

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

**What `does` says:**

| `name` | `does` |
|---|---|
| `je` `jne` | `b equal to a`, `b not equal to a` |
| `jz` `jnz` | `the answer is zero`, `the answer is not zero` |
| `jl` `jle` `jg` `jge` | `b less than a, signed`, `b less than or equal to a, signed`, `b greater than a, signed`, `b greater than or equal to a, signed` |
| `jb` `jbe` `ja` `jae` | the same four, with `unsigned` |
| `jo` `jno` | `the signed answer did not fit`, `the signed answer fitted` |
| `jp` `jnp` | `a or b is not a number`, `a and b are both numbers` |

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

1. **No field without a reader.** A field that nothing in `self/` reads is not tested by the gate, and would be wrong one day without anyone knowing. A tool that needs a new fact adds the field, and its test, with itself. `does` is read by `jp10 instructions`.
2. **No name in quotes decides anything.** After the last step no line of `self/` outside `instr.j10` compares a word with the name of an instruction or a jump. Names in quotes stay where text is written, as in `emit_sized("mov", bits)`. The parser's test for `mov f(...)` asks for `I_MOV`, so there is no exception.

## The command: jp10 instructions

`jp10 instructions` prints what the translator knows of its words, for programs to read. It takes no file, reads none and writes none. The status is 0, and with anything after it the usage is printed, with 2. When it cannot write, as on a full disk, the status is 1 and it says:

```
jp10: error: cannot write the instructions
    Check that the disk is not full.
```

Its line in the usage comes after that of `jp10 asks`:

```
       jp10 instructions                       the words of JP10, for programs to read
```

One thing on a line, and a tab between the fields. The first line is the format and its number. `|` stands for a tab here, and is never in the output:

```
jp10-instructions|1
instruction|inc|one|1|both|any|-|0|0|set|E,S,O|E|b = b + 1
instruction|add|arith|2|both|any|pointer|0|0|set|E,S,O|E,U|b = b + a
instruction|cvtss2sd|convert|2|write|any|-|32|64|keep|-|-|b = a, from f32 to f64
jump|jl|jge|jb|jl|S|b less than a, signed
instead|ud2|trap, which is that instruction.
foreign|jmp
keyword|program
statement|ask
type|i8
register|rax
```

| First field | Then | How many |
|---|---|---|
| `instruction` | name, kind, operands, what it does with the last one (`read`, `write`, `both`), sign (`any`, `signed`, `unsigned`), `pointer` or `-`, the decimal it reads, the one it ends in (64, 32 or 0), flags (`keep`, `lose`, `set`), the groups of jumps for a signed value, the groups for any other, what it does | 38 |
| `jump` | name, its opposite, the same test for the other sign or `-`, the jump it is another name of, its group, what it tests | 16 |
| `instead` | a word that is refused, and what to write | 5 |
| `foreign` | a jump of the processor that JP10 has not | 18 |
| `keyword` | a word JP10 keeps for itself, without the five of `instead` | 38 |
| `statement` | a word that is the language's only where it stands: `ask`, `asks` | 2 |
| `type` | | 10 |
| `register` | | 32 |

- **The groups of jumps** have the letters `E` equal, `S` signed, `U` unsigned, `O` overflow, `P` parity, with a comma between them. When only a part of any group may follow, all the jumps of that field stand by name, as for `fit` and `ucomisd`: `je,jne` and `ja,jae,jp,jnp`. `none` is `imul` on an unsigned value: set, and no jump may follow. `-` is that the flags are kept or destroyed.
- **The order** is that of `src/parse.c`: the kinds of lines as in the table above, and in each as the translator has them.
- **`_` is a keyword,** and is printed. `callback` is one too, and so not a type.

### The number of the format

As in the line map, `jplmap 1`, the number says whether a program can trust what it reads.

- **It stays the same** when an instruction, a jump or a word is added; when a new kind of line comes; and when a field is added at the end of a line, after what is there. So a reader passes over a line whose first field it does not know, and over fields after the last one it knows. The text of `does` may change too.
- **It goes up** when a field goes, moves or means something else, when a value a field may have is added or changed, and when a kind of line goes.
- **A reader looks at the number first,** and stops with a message at one it does not know. All of ours do.

The version of JP10 is not in it. `jp10 --version` says that, and with it here the files below would change at each release with nothing new in them.

### In both translators, or in one

`./jp10` is what people install, until 2.0 is `self/check`. So a command that only `self/check` has cannot be used by a plugin, or by anyone else. **Both have it,** as with every other command, and the gate compares the two to the byte.

The C side has no table, and gets none. It prints from what it has: the lists in `src/parse.c`, and for the other fields what its own functions answer (`flags_after_op`, `writes_only`, `sse_size`, the pairs of jumps). Only `does` has to be written there a second time, beside the lists. So the C side stays an independent check, and a better one than before: it says right away that a field is wrong, and which. That is about 200 lines of C.

## When a command cannot write

Decided by Ted on December 26, 2026, for every command that writes, in both translators. A failed write is said, with status 1:

```
jp10: error: cannot write to standard output
    Check that it is open, and that the disk is not full.
```

- **A full disk, only a part written, a closed output:** the same message. What was written stays. A write that failed counts, also when a later one works.
- **Nothing to write:** no message, and the status is what it was, also when everything is closed.
- **Standard error cannot be written,** and a warning or a message is lost: status 1, and nothing is said. The usage ends with 1 then too, not 2.
- **`jp10 upgrade`** changes the file before it writes its report. When the file was changed and the report cannot be written, there is a third line, with `FILE` as it was given:

  ```
      FILE was upgraded; the list of changes could not be written.
  ```

- **`jp10 instructions`** keeps its own message, above.
- **`jp10 run`:** a write that fails in the program is the program's own business.
- **When 0, 1 or 2 is closed,** `jp10` holds it with `/dev/null`, opened the wrong way round: 0 for writing, 1 and 2 for reading. Reading or writing it gives `EBADF` as before, and no file opened later gets the number. The program of `jp10 run` gets it so too: it sees the same errors, and can only notice that the number is taken.

## What is made from it

`sh self/words.sh` reads the output of `self/check instructions` and writes five things. `sh self/words.sh check` compares, writes nothing, and names what is old. It is shell and awk. What is written is committed, so that nobody needs `self/` to read a document or use the editor. This replaces `self/words.j10`, a program of its own for the same lists, which the first version of this paper had.

| What | Where | How much of the file |
|---|---|---|
| The plugin's word lists | `editor/lite-xl/jp10/words.lua` | all |
| The completions | the same file | |
| The cheat sheet | `docs/cheatsheet.md`, "Instructions" and "Jumps" | between two marks |
| The table of instructions | `docs/reference.md`, "6. Instructions" | between two marks |
| The words JP10 keeps for itself | `docs/reference.md`, "2. Names" | between two marks |

### The word lists

`syntax.lua` reads `words.lua` with `dofile`, from its own folder, as `jp10.lua` reads the parts, and keeps everything else. `J.syntax_words` stays, with the same five names. `make install` copies the file with the others.

The file, to the byte, with `...` for the rest of a line:

```
-- Written by sh self/words.sh, from jp10 instructions.  Do not edit.
return {
  format = 1,
  keywords = { "program", "const", "struct", ... },
  statements = { "ask", "asks" },
  instructions = { "inc", "dec", "neg", "not", "mov", ... },
  jumps = { "je", "jne", "jz", "jnz", ... },
  types = { "i8", "i16", "i32", "i64", ... },
  registers = { "rax", "rbx", "rcx", "rdx", ... },
  about = {
    ["inc"] = "b = b + 1",
    ["jl"] = "b less than a, signed",
    ["ud2"] = "write trap, which is that instruction.",
    ...
  },
}
```

- **`keywords`** are the words of `ptree.j10`, up to `trap`, and then the five of `instead`, up to `ud2`: the list of `src/parse.c`, which `tests/editor` wants to the word. `_` is left out. `foreign` is not in the file.
- **`ask` and `asks`** come from the translator now too, and are no longer written in `syntax.lua` by hand.
- **The test in `tests/editor` that compares the lists with `src/parse.c` stays.** Until now it checked that a copy was not forgotten. From now on it compares the table with the C side's own lists.

### The completions

Lite XL's own completion shows words once three letters are typed. As `ask.lua` does for the system calls, a new part, `complete.lua`, gives it the words of `about`, with that text beside each.

- **Only where an instruction or a jump can stand:** as the first word of a line, after `{`, and after `}` for the jump at a loop's bottom. Not in a comment, a text or an `asm` block, and not outside a function.
- **Three letters** are Lite XL's rule, and `add`, `mov` and `jle` have no more than that. So it is of use for the long ones, `ucomisd` and `cvtsi2sd`, and to read what one does. No setting of Lite XL is changed.
- **Switched off with the autocomplete plugin,** as the system calls are.

### The cheat sheet

Between these two lines, which GitHub does not show, the file is written by the script, and all the rest by hand:

```
<!-- from jp10 instructions: instructions.  sh self/words.sh writes it. -->
<!-- end -->
```

- **"Instructions"** keeps its form, the names and no more, so that the cheat sheet stays one page. The names stand in lines, grouped in families by `kind`, in the order of the table. `(signed)` or `(unsigned)` follows a name whose `sign` is not `any`. The two with `sd` and `ss` that do the same stand together. The division, `fit` and `trap` keep their examples, by hand, below it.
- **"Jumps"** gets its table of tests from the `jump` lines, in the form it has now.

### The table in the reference

"6. Instructions" gets the full table between two such marks, in place of the one there now and of the one under "Decimals": a row for each instruction, with how it is written, what it does, and which jumps may follow. The two with `sd` and `ss` that do the same share a row, so the 38 instructions are 31 rows. What those two tables say beyond that, such as the flags after an 8-bit `imul` and `fit` from a decimal, stays, by hand, in the text below the table.

### The words JP10 keeps for itself

"2. Names" of the reference gets a list of five lines between two such marks, under "No name may be one of these words": the keywords, the instructions, the jumps, the jumps of the processor that JP10 has not, and the registers, a line for each. Then, by hand, that a type is not kept, and that `ask` and `asks` may be names. It is the same question `is_reserved_word` answers, so a test asks the translator, below.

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
2. In `self/`: one row and its `I_` name, at the place `src/parse.c` has it, with its `does`. The places after it move, and only their names are used.
3. A new `kind` only if no part of the translator does it yet.
4. `sh self/words.sh`. The gate says so if it was forgotten. The editor, the cheat sheet and the reference's table have it then. What the reference says beyond the table is by hand.

## The messages

No message of an existing command is new, gone or changed, but for the usage, which has a line more. One stays that no program can reach: `internal error: the register check does not know the jump J`. With the table a jump is known or it is none, so it goes from `self/`. C keeps it.

## The order of the work

It starts after C is out of `self/check`. Each step is a commit with the gate passed, and changes no output.

1. `instr.j10`, and the test of the table by itself. Nothing uses it.
2. The parser: the lists in `ptree.j10`, and the three new fields of `Stmt`.
3. The checks of types and pointers.
4. The register check and the variables: flags, jumps, what is read and written.
5. The lowering and the listing.
6. The search for names in quotes joins the gate.
7. `jp10 instructions` in C, in main, with its tests and its line in the usage, the reference and the cheat sheet. Then merged, and in `self/check`.
8. `self/words.sh`, `words.lua`, and `syntax.lua` that reads it. The colours are the same as before.
9. The parts of the cheat sheet and the reference.
10. The completions.

Steps 7 to 10 leave `self/`, so the sections they touch are run alone first, and then the full `make test`, which must pass on exactly the version that is committed. `editor/` and `docs/` are main's: for 8, 9 and 10 the translator writes the script, and jpterm takes what it makes into main.

## The tests

### The C side

What `src/` knows of the instructions stays as it is, and so do the tests of it. `tests/editor` keeps its three checks of the lists. That is the point: what the table is tested against has not moved. New is only the command:

- **`jp10 instructions`:** the first line, the number of lines of each kind, and that each line has its number of fields. Its words against the lists in `src/parse.c`.
- **What it says is held against what the translator does,** by a script: for each instruction, type and jump, a small program, taken or refused as the line says. That is the trial of 1,434, kept as a test. A wrong line and a wrong rule are then not wrong together.
- **The words:** each one that is printed as kept is refused as a name, and each type, `ask` and `asks` is taken.
- **The usage** with a word too many, and a full disk.

### The JP10 side, in `self/`

1. **The table by itself,** `self/itable.j10`, a program in the gate: every `id` is the item's own place; no name twice, in all four lists together and the keywords; `kind`, `operands` and `second` within their values; `if_signed` and `if_not` 0 unless `flags` is `F_SET`; `opposite` of the `opposite` is the jump itself, and so is `other` of the `other`; a jump and its `opposite` are in the same group; `from` and `to` are 0, 32 or 64.
2. **The grid,** `self/grid.sh`, in the gate. For each instruction: every one of the ten types, and a pointer, as its last operand, and as its first the same type, a constant, and a smaller type. For each that is taken: all 16 jumps after it. For each jump: a jump of its own, a block, a loop's bottom and `break`. `./jp10` and `self/check` have to say the same, to the byte: message, `.s` and status. The trial of 1,434 took about a second for one translator.
3. **All of the gate** as it is: `ptest.sh`, `ctest.sh`, `atest.sh` in four modes, `dtest.sh`, `utest.sh`. No expected file changes. `dtest.sh` has `jp10 notes`. `ptest.sh` prints names, so the new fields do not show.
4. **`regs`** on the grid's programs, for the texts of `jump_condition`.
5. **`fuzz.sh`,** `c`, `math` and `dec`, 3,000 each, in all four modes, after steps 3, 4 and 5.
6. **Every cell is needed,** `self/cells.sh`, beside `broken.sh` and not in the gate. It changes one field of one row to another value it may have, builds a copy, and runs points 1 and 2 on it. One of them has to fail. For 38 rows that is about 400 copies, of 3 seconds each to build, 4 at once. Cells that cannot matter are listed in the file, each with why: `if_signed` of `shr`, which no signed value reaches. Run at the end of steps 5 and 6, and whenever a row changes.
7. **No name in quotes:** a search in `self/*.j10` for a comparison with one of the 54 names, from step 6 on in the gate. The script takes the names from the table itself.
8. **What is made from it:** `sh self/words.sh check` in the gate. A copy of each of the three files with one word changed, in each part that is written, has to be found. A format with another number is refused. A `words.sh` that does not end is stopped, by a limit on its processor time, its time on the clock and what it writes: that is a failure, and the gate goes on. Three copies that never end, broken on purpose, show it. `make test`'s section 20 with the real editor: the colours as today; the completion offers `ucomisd` with its text at the start of a line in a function, and nothing in a comment, a text, an `asm` block or in `data`. Section 18 reads the two documents as before.
9. **The command:** `self/check instructions` and `./jp10 instructions`, to the byte.
10. **Size and time:** `mtest.sh` for the memory. `self/check check self/check.j10` takes no longer than before.
11. **`broken.sh`:** the rows that name a line that is gone get the new line, and `ftest.sh` says which those are. New rows: the parser gives the place of the next instruction; `other` used for `opposite`; `if_not` used for a signed value; the 8-bit `imul` forgotten; a field of `jp10 instructions` that is the one beside it.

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

It was a fault in a released version, and is fixed since, in both translators, as a change of its own. In the table `div` and `idiv` are right as they stand: `from` and `to` are 0.

## Decided by Ted

1. **It waits for the starting values of structs,** in both translators.
2. **No field without a reader in `self/`.** Nothing is put in for the disassembler or the optimizer now.
3. **The jumps, the left-out instructions and the foreign jumps** are in the same file.
4. **The editor gets all its lists from the translator,** in a file that is written by a script and committed.
5. **Rules about a single instruction stay code.**
6. **The `div` fault** is fixed in main as a change of its own, before the table.
7. **The table is printed by `jp10 instructions`,** in a format with a number, and from that come the editor's completions, the plugin's word lists, the cheat sheet and the words JP10 keeps for itself (December 26).
8. **The command is in both translators,** the C side printing from its own lists and functions (December 26).
9. **The cheat sheet stays one page:** name lines, written by the script, with the families grouped. The full table of 31 rows, with what each does, is in the reference (December 26).
10. **The texts of `does`** are as above (December 26).
11. **The number of the format is in the promise for 2.0:** what a program reads today it can read later, or the number tells it that it cannot (December 26).
12. **The order:** after C is out of `self/check`, and before the profiler (December 26).

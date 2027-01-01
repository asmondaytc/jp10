# JP10 reference

This covers JP10 for x86-64 Linux. The newest release is 2.0.2; `main` is on the way to 2.1, and its `jp10 --version` prints `JP10 2.1-dev`. This page describes `main`, and says where 2.0.2 differs. `PLAN.md` is the design; where the two disagree, `PLAN.md` wins and this needs fixing.

**Code you have written keeps building, and keeps doing the same.** `jp10 --version` says which version you have. A change that affects existing code is rare, and then:

- **It is in the release notes,** each one.
- **`jp10 upgrade` finds every place it touches.** It fixes the ones that need no thought, and where judgment is needed it points to the line.
- **It has one of three reasons:** a new reserved word, a bug in the translator that let wrong code through, or security.

A new reserved word: `trap` and `ud2` are words of the language from 2.0 on, so a variable named `trap` needs another name. A bug: `idiv 5, n -> cells[2 + 1], cells[3]` was taken, and gave a wrong answer, as both answers went to one place.

**`asm` blocks are the one exception.** They are deprecated from 2.0 on, and a later release removes them. The promise covers neither the blocks nor their removal: `jp10 upgrade` does not change them, and they get no fixes.

**2.0 makes one planned change.** The 1.x promise held for all of 1.x, apart from new system call names that clashed with a program's own functions. `PLAN.md` listed that from the start, and `ask` ends it for good. From 2.0 on, a system call is written with `ask`: `ask write(1, text, n)`, and no longer `call write(1, text, n)`. JP10 now shows what a program asks of the kernel, and so the line that asks says so. `jp10 upgrade FILE` makes the change for you. `call exit(0)` stays as it is: it is the program's exit.

## 1. Files and sections

A program is a file ending in `.j10`, together with the libraries it uses (section 15). A comment runs from `#` to the end of the line. A file has these parts, in this order: the `program` or `library` line, the `use` lines, then the sections, each at most once:

| Section | Holds | Becomes |
| --- | --- | --- |
| `program NAME` | The first line, always present (`library NAME` in a library) | Nothing |
| `use NAME` | One library to a line | The library functions you call |
| `const` | Named numbers | Nothing, they are written into the code |
| `struct` | Struct types | Nothing |
| `data` | Numbers and pointers with a starting value, and arrays and structs of them with values in braces | `.data` |
| `buffers` | Anything that starts as zeros, such as arrays and structs | `.bss` |
| `text` | Named strings | `.rodata`, those the program uses |
| `functions` | The declaration of every function | Nothing |
| `code` | The function bodies | `.text` |

More entries go on the lines below, without repeating the section's name.

## 2. Names

- Constants, variables, text, structs, functions and `start` share one set of names. No name hides another.
- Names in `regs`, `stack` and a function's arguments belong to that function. Two functions can use the same one.
- System calls have a set of their own, as `ask` comes before them (section 14). A function or a variable may be called `connect` or `write`: `call connect(...)` is the function, and `ask connect(...)` the kernel. Only `exit` cannot be a function's name.
- `ask` and `asks` are words of the language only where they stand in front of a name. Anything may be called `ask`.
- The public names of every library a program uses join its names. A clash is an error that names both files. A library's private names never clash with anything.

<!-- from jp10 instructions: kept.  sh self/words.sh writes it. -->
No name may be one of these words:

- Keywords: `program` `const` `struct` `data` `buffers` `text` `functions` `code` `function` `regs` `call` `loop` `if` `else` `break` `continue` `via` `use` `returns` `uses` `changes` `never` `reads` `syscall` `except` `_` `sizeof` `as` `return` `preserve` `restore` `stack` `asm` `library` `public` `callback` `offsetof` `trap` `cvttsd2si` `cvttss2si` `cvtsd2si` `cvtss2si` `ud2`
- Instructions: `inc` `dec` `neg` `not` `mov` `add` `sub` `and` `or` `xor` `cmp` `test` `shl` `shr` `sar` `rol` `ror` `imul` `fit` `lea` `div` `idiv` `addsd` `subsd` `mulsd` `divsd` `sqrtsd` `ucomisd` `addss` `subss` `mulss` `divss` `sqrtss` `ucomiss` `cvtsi2sd` `cvtsi2ss` `cvtss2sd` `cvtsd2ss`
- Jumps: `je` `jne` `jz` `jnz` `jl` `jle` `jg` `jge` `jb` `jbe` `ja` `jae` `jo` `jno` `jp` `jnp`
- Jumps of the processor that JP10 has not: `jmp` `js` `jns` `jc` `jnc` `jpe` `jpo` `jna` `jnae` `jnb` `jnbe` `jnl` `jnle` `jng` `jnge` `jecxz` `jrcxz` `jcxz`
- Registers: `rax` `rbx` `rcx` `rdx` `rsi` `rdi` `rbp` `rsp` `r8` `r9` `r10` `r11` `r12` `r13` `r14` `r15` `xmm0` `xmm1` `xmm2` `xmm3` `xmm4` `xmm5` `xmm6` `xmm7` `xmm8` `xmm9` `xmm10` `xmm11` `xmm12` `xmm13` `xmm14` `xmm15`
<!-- end -->

The names of the types are not among them: a variable may be called `i8`. Nor are `ask` and `asks`.

## 3. Types

| Type | Range |
| --- | --- |
| `i8`, `u8` | -128 to 127, 0 to 255 |
| `i16`, `u16` | -32,768 to 32,767, 0 to 65,535 |
| `i32`, `u32` | About ±2.1 billion, 0 to about 4.3 billion |
| `i64`, `u64` | About ±9.2 quintillion, 0 to about 18.4 quintillion |
| `*T` | A pointer to a `T`, 8 bytes. `reads *T` is never written through |
| `T[N]` | An array of `N` items, one dimension. `*u8[4]` is four pointers |
| A struct name | The fields, in the order written |
| `f64`, `f32` | Decimals of 8 and 4 bytes, in the `xmm` registers (section 6) |

### Mixing sizes

- If every value of one type fits the other, the smaller is extended for you. `u8` into `i32` works.
- If not, the line is refused. Use `fit`.
- Neither `i32` with `u32` nor `i64` with `u64` can be mixed, because neither holds the other.
- The result never goes into the smaller one. `add big, small` is refused.
- A constant must fit the type it is used with.

### as

`X as T` reads the same bits as another type of the same size: `n as u64`, or `p as *Item`. It never changes the size, and it cannot remove `reads`, at any level: a `*reads *u8` cannot become a `**u8`, nor a number. It may add one below the outermost pointer, as in `list as *reads *u8` for a `**u8`. That is the one way to hand an ordinary list of texts to something that takes read-only ones. Whoever writes it promises that nothing stores a read-only text into the list.

## 4. Constants and strings

- Numbers are decimal or hex, such as `100` and `0xFF`.
- A decimal has a point and digits on both sides: `0.5`, `3.0`, `-2.0`, `1.5e-9`. No `.5`, `5.` or `1e5`, and at most 399 characters, not counting a minus sign. It is rounded once, to the type it goes into. Sums of decimals are not supported.
- Characters are numbers: `'a'`, `'\n'`.
- Sums use `+ - * /` and parentheses. `sizeof(Type)`, `offsetof(Struct, field)` and `NAME.len` can appear in them. They work anywhere a number goes. `offsetof` is where the field starts, in bytes; the struct must be written with its fields.
- Blocks, parentheses, signs and the operators of a sum may be 5,000 deep in each other, counted together. More is an error. Constants and structs that need one written further down count too, each such step and the operators between them. Written above the ones that need them, there may be as many as wanted.
- Escapes are `\n` `\t` `\r` (back to the start of the line) `\0` `\\` `\"` `\'`.
- Every string has a zero byte after it, which `.len` does not count.
- `lea usage, p` gives the address of a text entry, a `reads *u8`, since text cannot be changed. `p` must be `reads *u8`.

### Arrays with starting values

An array in `data` gives one value for each item, in braces: `primes : i32[4] = { 2, 3, 5, 7 }`. The count must match the length.

- An array of numbers takes numbers, characters and constants, each of which must fit the item type.
- An array of `reads *u8` takes strings and text names, whose addresses are stored: `names : reads *u8[2] = { "one", two }`.
- A `reads` pointer may also be a variable in `data`, a `stack` entry, or a struct field. In `data`, a `reads *u8` starts as a string, a name from `text` or `0`: `title : reads *u8 = "untitled"`. Every other pointer starts as `0`. Writing through it, or copying it into a pointer without `reads`, is refused as everywhere else.
- The address of something that holds `reads` pointers is a `*reads *u8`: `lea names, list` needs `list : *reads *u8`, and so does a function that takes `names`. The list's items may be moved and replaced, but the texts they point to cannot be changed through it.
- An array of structs takes a struct's values for each item, and `{ }` for one of zeros (section 5).
- Arrays of other pointers cannot have starting values: put them in `buffers` and fill them in code.

## 5. Structs

- Fields are numbers, pointers, arrays or other structs.
- Each field should start at a multiple of its alignment: its own size for a number, 8 for a pointer, its item's alignment for an array, and its largest field's for a struct. If one does not, you get a warning, and you add the padding: `_pad: u32`.
- The whole size should be a multiple of the largest alignment among its fields. That gives a warning too.
- A struct with no warning has the same layout as in C.

### Structs with starting values (2.0)

In `data`, a struct's values go in braces, each after the name of its field and a `=`:

```
struct  Corner { x: i16, y: i16 }
        Option { name: reads *u8, kind: u32, most: i32, near: Corner, sizes: u8[4] }

data    options : Option[2] = {
            { name = "size", most = 100, near = { x = 3, y = -1 } },
            { name = help_name, sizes = { 1, 2, 4, 8 } } }
        origin  : Corner = { }
```

- The fields come in any order, each at most once. One left out is zero, and `{ }` is a struct of zeros.
- An array needs a value for each item, also inside a struct. Its values have no names.
- A field takes what a variable of its type takes. A `reads *u8` takes a string, a name from `text` or `0`, and any other pointer only `0`. `NAME.len` may stand alone in a field, and not in the braces of an array.
- A new line may start after a `{` or a `,`, so the last `}` stands on the line of the last value. There is no `,` before a `}`.
- `as` is refused in a field, and the address of a variable or function is not a starting value. `stack` and `buffers` take no values.
- Afterwards it is a struct as in `buffers`: `options[i].most` reads and writes it.

## 6. Instructions

All of them are source first. Either side may be in memory; when both are, `r11` carries the value across.

<!-- from jp10 instructions: table.  sh self/words.sh writes it. -->
| Instruction | Does | Jumps after it: signed `b` | Any other `b` |
| --- | --- | --- | --- |
| `inc b` | b = b + 1 | equal, signed, overflow | equal |
| `dec b` | b = b - 1 | equal, signed, overflow | equal |
| `neg b` | b = -b | equal, signed, overflow | equal, unsigned |
| `not b` | every bit of b the other way | flags unchanged | flags unchanged |
| `mov a, b` | b = a | flags unchanged | flags unchanged |
| `add a, b` | b = b + a | equal, signed, overflow | equal, unsigned |
| `sub a, b` | b = b - a | equal, signed, overflow | equal, unsigned |
| `and a, b` | b = b and a, bit by bit | equal, signed | equal, unsigned |
| `or a, b` | b = b or a, bit by bit | equal, signed | equal, unsigned |
| `xor a, b` | b = b xor a, bit by bit | equal, signed | equal, unsigned |
| `cmp a, b` | compares b with a, for the jump after it | equal, signed | equal, unsigned |
| `test a, b` | looks at b and a, bit by bit, for the jump after it | equal, signed | equal, unsigned |
| `shl a, b` | moves the bits of b left by a | flags destroyed | flags destroyed |
| `shr a, b` | moves the bits of b right by a, zeros in | refused | flags destroyed |
| `sar a, b` | moves the bits of b right by a, the sign stays | flags destroyed | refused |
| `rol a, b` | turns the bits of b left by a | flags destroyed | flags destroyed |
| `ror a, b` | turns the bits of b right by a | flags destroyed | flags destroyed |
| `imul a, b` | b = b * a | overflow | none |
| `fit a, b` | b = a, if a fits in b; the jump after it asks | `je` `jne` | `je` `jne` |
| `lea a, b` | b = the address of a | flags unchanged | flags unchanged |
| `div a, b -> q, r` | b / a -> quotient, remainder: unsigned | refused | flags destroyed |
| `idiv a, b -> q, r` | b / a -> quotient, remainder: signed | flags destroyed | refused |
| `addsd a, b`, `addss a, b` | b = b + a, f64 or f32 | flags unchanged | flags unchanged |
| `subsd a, b`, `subss a, b` | b = b - a, f64 or f32 | flags unchanged | flags unchanged |
| `mulsd a, b`, `mulss a, b` | b = b * a, f64 or f32 | flags unchanged | flags unchanged |
| `divsd a, b`, `divss a, b` | b = b / a, f64 or f32 | flags unchanged | flags unchanged |
| `sqrtsd a, b`, `sqrtss a, b` | b = the square root of a, f64 or f32 | flags unchanged | flags unchanged |
| `ucomisd a, b`, `ucomiss a, b` | compares b with a, f64 or f32, for the jump after it | `ja` `jae` `jp` `jnp` | `ja` `jae` `jp` `jnp` |
| `cvtsi2sd a, b`, `cvtsi2ss a, b` | b = a, from a whole number to f64 or f32, rounded | flags unchanged | flags unchanged |
| `cvtss2sd a, b` | b = a, from f32 to f64 | flags unchanged | flags unchanged |
| `cvtsd2ss a, b` | b = a, from f64 to f32, rounded | flags unchanged | flags unchanged |

The jumps that may follow, by group: equal: `je` `jne` `jz` `jnz`; signed: `jl` `jle` `jg` `jge`; unsigned: `jb` `jbe` `ja` `jae`; overflow: `jo` `jno`; not a number: `jp` `jnp`.
<!-- end -->

- **`mov`, `add` and the others with two operands** end in `b`, and `a` stays as it is. The flags are for the next jump: it may be one of the groups named, and `refused` means that `b` cannot be of that kind.
- **`imul`** on an `i8` leaves no jump either: `jo` and `jno` are for `i16`, `i32` and `i64`.
- **`test`** is `and` without keeping the result.
- **`rol` and `ror`:** the bits that leave at one end come back at the other. The count is as for `shl`.

Running a function or system call also destroys the flags. So does any line that uses a variable index into an item whose size is not 1, 2, 4 or 8.

**Multiplying: use `imul`.** `shl 2, x` then `add` for times 5 is allowed, but `imul 5, x` is better: it says what it means, and on an `i16`, `i32` or `i64` the next line can test it with `jo`, while nothing can test a shift for overflow. Shifting to multiply is a trick from when multiplying was slow; today it saves a cycle at most, often nothing, so measure before using it. Shifts are the normal tool for working with bits: moving a field into place, building a mask, reading one bit, as `bits` does. To count bits, or for a bit whose number is a variable, use `bitops` (section 28). Hashes turn their numbers with `rol`, as `lib/hash.j10` does. For the high half of a 64 by 64 bit product, use `wide` (section 27).

**`lea` is for addresses.** `lea x + x*4, y` with `x` a number is refused: `lea` never sets the flags, so a result too big would be wrong with nothing to test. Use `imul`, then `jo`. `lea` on pointers works as above.

### The scratch register

`r11` is used, and destroyed, when:

- both sides are in memory
- a small value is extended to meet a larger one, except by a mov into a register
- `lea` or `imul` stores into memory
- a constant too large for 32 bits with its sign goes to memory, or meets a 64-bit value in `add`, `sub`, `and`, `or`, `xor`, `cmp`, `test` or `imul`
- a decimal constant goes to an `f64` in memory
- `cvtsi2sd` or `cvtsi2ss` turns a constant, a `u32`, or a value smaller than 32 bits
- an index is smaller than 64 bits, is not in a register, or the item has an odd size
- a pointer is read from memory to reach what it points to
- `fit` checks a value, and a division takes a constant divisor

Add `via rax` to a line to use another register instead. A line that needs two scratch registers is refused until you name the second one with `via`. The address then uses the `via` register, and the work uses `r11`.

### Decimals

`f64` and `f32` live in `xmm0` to `xmm15`, and those registers hold nothing else. The instructions are the processor's own, source first, and stand in the table above: those in `sd` are for `f64`, and those in `ss` for `f32`.

- `mov` copies a decimal to a place of the same type. A decimal and a whole number, or an `f32` and an `f64`, never meet in one instruction: convert first.
- To change a sign, `mulsd -1.0, x`.
- A constant comes first, never second: `addsd 1.0, x`.
- `cvtsi2sd` takes every whole type but `u64`.
- `fit x, n` turns a decimal into a whole number: it drops the fraction, and stores the rest if it fits. `n` may be of every whole type but `u64`. Not a number never fits.
- `cvttsd2si` and its family are refused, with a pointer to `fit`.
- `as` reads the bits: `x as u64` for an `f64`, `x as u32` for an `f32`.
- Those bits move only at their own size: `mov x as u32, n` needs `n` to be 32 bits, and to widen them, move them into one first. An argument is the exception: `call g(x as i32)` with an `i64` parameter puts the bits in the parameter's register, then widens them there.
- `cmp` on decimals is refused: use `ucomisd`.

**The scratch register for decimals is `xmm15`.** Decimal arithmetic must end in a register, so with the result in memory, as in `addsd x, mean`, the work is done in `xmm15`, which loses its value. `via xmm3` names another. A `mov` of a decimal from memory to memory goes through `r11`.

### fit

```
fit big, small
je { call exit(1) }          # it fit: skip
```

If the value does not fit, nothing is stored. A `je` or `jne` must come next. When every value would fit anyway, `fit` is an error and you use `mov`. The result is a whole number: `fit` into an `f32` or `f64` is refused, and `cvtsi2sd` or `cvtsi2ss` turns a whole number into a decimal.

### Division

- `b` itself does not change. Use `_` for an answer you do not want.
- The two answers need two places. `cells[2 + 1]` and `cells[3]` are one place, so that pair is refused; `cells[2 + 1]` and `cells[2 + 2]` are two. Two pointers that hold the same address are not found.
- The quotient is cut toward zero, and the remainder keeps the sign of `b`.
- The quotient has `b`'s type. The remainder has the smaller of the two types.
- `rax` and `rdx` are destroyed, unless they are where the answers go. So is `r11` when it is needed.
- Dividing by 0 stops the program. So does the lowest `i32` or `i64` divided by -1. In `i8` and `i16` that one wraps instead.

### Shifts

A constant count must be smaller than the type. A variable count goes through `rcx`, which is destroyed unless the count is already there. So a line with a variable count cannot name `via rcx` for its address: `shl n, b[i] via rcx` is refused, as a division refuses `via rax` and `via rdx`. Name another register. A constant count does not use `rcx`, so `shl 1, b[i] via rcx` is allowed. An index in `rcx` is read before the count goes in `cl` when it is first copied into a scratch register: an `i32` index widened (`rol n, b[i] via r8`), or an index into items whose size is not 1, 2, 4 or 8. `rcx` is lost after the line, as with any register a line destroys. A pointer in `rcx`, or an `i64` index into items of 1, 2, 4 or 8 bytes, is part of the address the shift itself uses, so it is refused. The processor uses only the low 5 bits of the count, or 6 for 64-bit values.

## 7. Jumps and blocks

| Jumps | Use after |
| --- | --- |
| `jl` `jle` `jg` `jge` | Signed values |
| `jb` `jbe` `ja` `jae` | Unsigned values and pointers |
| `je` `jne` | Anything |
| `jz` `jnz` | The same two, for use after `test` |
| `jo` `jno` | Signed `add` `sub` `neg` `inc` `dec` `imul` |
| `ja` `jae` | `ucomisd` and `ucomiss` |
| `jp` `jnp` | `ucomisd` and `ucomiss`: one of the two is not a number, or both are numbers |
| `jb` `jbe` `je` `jne` | After `ucomisd`, only inside `jp { }` or after `jp break` |

The wrong kind for the type is an error. So is a jump whose flags were destroyed on any path that reaches it.

**Not a number.** When either value of a decimal compare is not a number, no `ja` or `jae` jumps, so the block after it runs. `jb`, `jbe` and `je` would jump as if true, which is why they wait until a `jp` has dealt with it.

| Form | Does |
| --- | --- |
| `J { A }` | Skips `A` when true |
| `J { A } else { B }` | Runs `B` when true, `A` when not |
| `loop { A }` | Repeats `A` |
| `loop { A } J` | Runs `A`, then goes back while true |
| `J loop { A } K` | Skips the whole loop when `J` is true |
| `break`, `J break` | Leaves the nearest loop |
| `continue`, `J continue` | Goes to the first line of the loop. It does not run the jump at the bottom |
| `loop NAME { A }` | A named loop, for `break NAME` and `continue NAME` |

**Indenting.** The braces decide what belongs together, so the translator ignores indenting: tabs, spaces or none. That leaves it free for the reader. Indent the lines inside each pair of braces one step further, and the shape of the program shows at a glance: which lines a loop repeats, and which ones an `if` skips. Tabs or spaces, as you like; nothing is refused for mixing them.

### if

`if` takes one test, or several joined with `&&` and `||`, and runs its block when the whole test is **true**. It may have an `else`, or an `else if` with a test of its own. Tests use `=` `!=` `<` `<=` `>` `>=`. Mixing `&&` with `||` needs parentheses.

`if` and a jump before a block are opposites: `if` names when the block runs, a jump names when it is skipped. `if n < 0 { ... }` does what `cmp 0, n` and `jge { ... }` do.

With decimals, `if` works as in C: every test is false when a value is not a number, except `!=`, which is true. Both sides must be the same decimal type.

```
if month = 2 {
    mov 28, days
} else if month = 4 || month = 6 || month = 9 || month = 11 {
    mov 30, days
} else {
    mov 31, days
}
```

- `} else if TEST {` is exactly `} else { if TEST {`, with one `}` at the end instead of two (2.0). It goes on the line of the `}`, as often as wanted, and a last `else` may follow or not. It may also follow the block of a jump.
- Without a last `else`, one way through is that no test was true. A register the branches set has no value after that, unless it had one before.
- Each `else if` counts as one level of nesting, of the 5000 there may be.
- **A warning** comes for 5 branches or more that compare one register with constants, by `=` (several joined with `||` too), only to set one place to a constant: `5 branches here compare n with a constant, only to set r`. A table in `data` does that in one line, `mov table[n], r`. The first `if` counts as a branch, so four `else if`s are enough. A last `else` does not count, and does not stop the warning, whatever it does. A chain with one other branch that does anything else gets none. The program is built all the same.

**One side of a test may be a call** (2.0), of any function with a result: your own, a library's, `print`, or one of C; or an `ask` (section 14).

```
if days_in(4) = 30 && big > days_in(2) {
    call f()
}
```

- `if f(a) = b { ... }` is `mov f(a), r` and `if r = b { ... }`, with `r` in the register the result comes back in: the same instructions, and nothing is kept. `f(a) as T` reads the result as another type of the same size.
- The call comes first, on either side, and the other side is read after it. So `total = f(a)` compares the `total` that `f` left. A register the call destroys cannot be the other side, nor be in its address.
- With `&&` and `||`, a call whose test is not reached is not made. What it changes counts all the same, on every way out of the test: in the block, in the `else` and after the `if`.
- Only one side can be a call, a call always has a comparison (`!= 0`, too), and calls do not nest.

### trap

`trap` says that a case cannot happen, and stops the program there if it does (2.0). It stands alone, wherever a statement does:

```
fit big, small
je { trap }                 # it always fits, big is a digit: skip
```

- It is the processor's `ud2`, in every build, with `--check` and in a test build. The program ends with `SIGILL`, status 132 in a shell and from `jp10 run`. JP10 writes no message; a debugger stops on the line, with every register as it was.
- No path goes on past it, as after `call exit(1)`: a function with a result needs no `return` there, and a register changed only on the way to it need not be in `changes`. Variables have to be listed as always.
- jp10 never takes it as proof. After `if n > 9 { trap }`, `n` is still any `i64`, and the test and the `ud2` are always written.
- Nothing is cleaned up: what `print_text` still holds is not written, and C's `exit` does not run. For a mistake of the user, a full disk or a missing file, write a message and `call exit(1)`. `trap` is for a mistake in the program.
- `trap` and `ud2` are words JP10 keeps for itself.

## 8. Functions

```
functions
    NAME(REG arg: TYPE, REG arg: TYPE)
        returns REG name: TYPE
        uses    variables it reads
        changes registers and variables it changes
        asks    system calls it makes
```

| Line | Rule |
| --- | --- |
| Arguments | Any registers except `rsp`, each a different one |
| `returns` | One result. With a name, fill it and use a bare `return`. Without one, use `return VALUE`, or `return f(a)`, on every way out |
| `returns never` | The function ends the program. No path may reach its closing brace: each ends in `trap`, or in a call of such a function. It has no `uses` and no `changes`: like `start`, it may read and write any register and variable |
| `uses` | Variables it reads, including through functions it calls |
| `changes` | Registers and variables it changes, including through functions it calls |
| `asks` | The system calls it makes, including through functions it calls (2.0, section 14) |

- Do not list the result register under `changes`.
- A register that `preserve` or `restore` puts back at every exit need not be listed. They are the only way jp10 can tell: `mov n, n`, `inc n` then `dec n`, or a copy moved back, still count as changes.
- Listing something that is never touched gives a warning. A call of the function itself is no reason to list something, and neither are calls in a circle, of functions that call each other: what none of them touches has to come off all their lists together, and the warning names them. A register in the `changes` of a library's function gives no warning, as a library may reserve one for later.
- `start` takes nothing, an `i64` (the count), or an `i64` and a `**u8` (the count and the list). It has no other lines, and it must end the program on every path.

### Calling

- `mov f(a, b), place` keeps the result. `call f(a, b)` throws it away. `if f(a, b) = c { ... }` only tests it (section 7).
- All arguments are read before any argument register is written, so `f(b, a)` is safe.
- Arguments may read each other's registers in a circle that joins an `xmm` register and a whole-number one. An example is `g(x as u64, p[0])`, with `x` in `xmm0` going to `rdi`, and `p` in `rdi`. One value is then carried through `r11`: that call changes `r11`, which may not hold one of its arguments.
- `return f(a, b)` returns the call's result (1.2). It is the same as `mov f(a, b), r` and then `return r`, with the same instructions: the result must fit the function's `returns` as it would for `mov`, and `return f(a) as T` reads it as another type of the same size. The function's result must have no name, as for any `return VALUE`; with a name, write `mov f(a, b), result` and then `return`.
- Calls do not nest: `f(g(a))` and `return f(g(a))` are errors.
- An argument can be a number, a variable, a string, a text name or an array, which is passed as its address.
- In a system call declaration, `len: i64 = buf.len` lets the caller leave the length out for a string or text name.

### What a call destroys

| A call of | Destroys, besides the flags |
| --- | --- |
| a JP10 function | The registers and variables in its `changes`, and the register of its result. `jp10 public LIBRARY` shows them |
| `print`, `eprint` | `rax`, `rcx`, `rdx`, `rsi`, `rdi`, `r8`-`r11`, and `xmm0` when they print a decimal |
| the kernel, with `ask` | `rax`, `rcx`, `r11`, and the registers its arguments go in |
| a C function | `rax`, `rcx`, `rdx`, `rsi`, `rdi`, `r8`-`r11`, and every `xmm` register |

- **The registers the arguments go in are written before every call,** so what they held before is gone, whatever the function lists.
- **A function lists what its calls destroy** in its own `changes`, as if it did it itself.
- **A call in a test destroys them on every path,** also when `&&` or `||` skips it.
- **To keep a value across a call,** put it in a register the call leaves alone, or put `preserve` around the call (section 9). `print`, the kernel and C all leave `rbx`, `rbp` and `r12`-`r15` alone. A JP10 function does when it doesn't list them.
- **A result in `rax` is lost at the next call** that destroys `rax` or gives its own result there. Read it, or move it, first.

## 9. Registers and the stack

```
function f {
    regs  r12 left : i64
          rax sent : i64
    stack keep   : i64
          digits : u8[24]
```

Both go at the top of the function, before any code, in either order.

**Every register starts out empty.** Reading one before it has a value is an error. Reading one after something destroyed it is also an error ([what a call destroys](#what-a-call-destroys)). The check follows every path, and goes round loops until nothing changes.

**One register can have two names.** Writing one name destroys the value under the other.

**Lists of registers may use ranges** of the numbered ones: `changes rax, r8-r11, xmm0-xmm3`. A range runs upward, within `r8`-`r15` or within `xmm0`-`xmm15`. It works in `changes`, `preserve` and `restore`.

**Numbers and pointers on the stack** are checked the same way. Arrays and structs are not. Once you take the address of a stack number into a pointer without `reads`, it counts as having a value; into a `reads` pointer, it must already have one.

### preserve and restore

| Form | Does |
| --- | --- |
| `preserve rcx, rdx { ... }` | Saves, and restores on every way out |
| `preserve rcx, rdx` | Saves now |
| `preserve` | Saves every register this function names |
| `restore` | Restores everything the last `preserve` saved |
| `restore rcx` | Restores that one only |
| `restore except rax` | Restores all but that one |

- `restore` never uses the copy that belongs to a block.
- Restoring over a function's result that nothing has read yet is an error. It is one when the result was stored after the copy was made, and every path to the restore loses it.

## 10. Pointers and addresses

- A name means the value. `lea` gives the address.
- `p[0]` is what `p` points to. There is no `*p`.
- One constant can go with a variable index, after it, added or taken away: `ways[k - 1]`, `files[n + 2].size`, `row[x + WIDE]`. It goes into the address itself, so it takes no instruction and no register, and `k` keeps its value. Nothing else goes in an index with a variable. The sum is worked out in 64 bits: with a `u8` of 0, `p[b - 1]` is the item before `p`.
- Indexes count items. `add` and `sub` on a pointer count bytes. A constant that is not a whole number of items gives a warning.
- `lea p + n*8, q` is plain byte arithmetic. The factor is 1, 2, 4 or 8.
- 0 is the only number a pointer can hold or be compared with.
- Each place can have one variable index and one pointer loaded from memory. Split longer ones into two lines.
- Writing through a `reads` pointer is an error. So is copying it to a pointer without `reads`.
- Taking a variable's address counts as changing it, unless it goes into a `reads` pointer.
- A pointer to the function's own stack cannot be returned, or stored where it would outlive the function.

## 11. Raw assembly

`asm { ... }` puts raw assembly in a function. It is deprecated, outside the promise, and will be removed. Don't use it.

## 12. Printing: use print

`print` and `eprint` take up to 32 arguments of any mix, and write the line with one system call. `eprint` goes to standard error.

| Argument | Shows |
| --- | --- |
| A number or constant | The number, even for a `u8` |
| A string or text name | The text |
| A `*u8` | The text up to its zero byte |
| `char(c)` | The character with that code |
| `width(n, 8)` | The number lined up to the right. The width is a constant from 1 to 64 |
| `hex(n)` | The number in hexadecimal, without `0x` |
| A decimal | The fewest digits that read back as the same number: `0.1`, `3.0`, `1e+21`, `-0.0`, `inf`, `nan` |
| `places(x, 4)` | A decimal with exactly that many places, 0 to 17, rounded as C's `printf` does |

- `mov print(...), status` gives 0, or a negative error number if the line could not be written.
- Both destroy `rax`, `rcx`, `rdx`, `rsi`, `rdi` and `r8`-`r11`, and `xmm0` when they print a decimal.
- A decimal prints plainly from 1e-6 up to 1e21, and with an exponent outside that.
- A line longer than 4,096 bytes is written in pieces.
- A write that a signal interrupts is tried again, and one that takes only a part goes on with the rest. Any other error stops the line and is given back, also when the output is only full for now (`EAGAIN`).

### Building a line in steps

`print` is made of these, and you can call them yourself. Each adds to the line without writing it, until `print_end` or the next `print`.

| Function | Does | Gives |
| --- | --- | --- |
| `print_text(s)` | Adds text | Nothing |
| `print_i64(n)`, `print_u64(n)` | Adds a number | Nothing |
| `print_i64_width(n, cols)`, `print_u64_width(n, cols)` | Adds a number lined up to the right | Nothing |
| `print_hex(n)` | Adds a `u64` in hexadecimal | Nothing |
| `print_char(c)` | Adds the low byte of a `u64` | Nothing |
| `print_f64(x)`, `print_f32(x)` | Adds a decimal, plainly | Nothing |
| `print_f64_places(x, n)`, `print_f32_places(x, n)` | Adds a decimal with `n` places | Nothing |
| `print_bytes(p, n)` | Adds `n` bytes from `p`, zero bytes too; none if `n` is 0 or less | Nothing |
| `print_end()` | Writes the line | `i64`: 0, or the first error |
| `print_failed()` | Writes nothing. Text still in the line is not counted, so call `print_end` first | `i64`: 0, or the first error of `print` since the program started |

Each has an `eprint_` twin. Use these inside a loop, where `print` would make a system call every time round.

## 13. Text: use strings

Text here means bytes ending with a zero byte.

| Function | Does | Gives |
| --- | --- | --- |
| `str_length(s)` | Counts the bytes before the zero byte | `i64`: the length |
| `str_compare(a, b)` | Compares two texts | `i32`: -1, 0 or 1 |
| `str_copy(from, to, size)` | Copies a text. Never writes past `size` bytes, and always ends the text | `i64`: the bytes copied, or -1 if it did not all fit |
| `str_find(s, c)` | Looks for the first byte `c` in `s` | `i64`: its position from 0, or -1 |
| `str_to_i64(s, out)` | Reads a whole number into `out`, a `*i64` | `i32`: 0 worked, -1 not a number, -2 too big |
| `str_to_u64(s, out)` | The same, with a `*u64` | `i32`: the same |
| `str_to_f64(s, out)` | Reads a decimal into `out`, a `*f64`. It reads what plain `print` writes, and agrees with C's `strtod` to the bit | `i32`: 0 worked, -1 not a number, -2 too large for an `f64` |
| `bytes_equal(a, b, n)` | Compares the first `n` bytes of `a` and `b`, zero bytes included | `i32`: 1 if they are the same, else 0 |

Text to number allows a `-` for `i64`, then digits only. If it fails, `out` is left alone. All of these destroy `rcx`, `rdx`, `rsi`, `rdi` and `r8`-`r11`.

## 14. System calls

A program asks the kernel with `ask` (2.0). `call` is for functions.

```
mov ask read(fd, buf, 4096), n
if n < 0 { return n }
if ask write(1, buf, n) != n { return -1 }
mov ask close(fd), _
```

| Write | Does |
| --- | --- |
| `mov ask NAME(...), place` | Asks, and keeps the result. `as T` before the comma reads it as another type of the same size |
| `if ask NAME(...) < 0 { ... }` | Compares it, as a call in a test (section 7) |
| `return ask NAME(...)` | Returns it |
| `mov ask NAME(...), _` | Drops the result on purpose |
| `ask NAME(...)` | Drops it too, with a warning |
| `call exit(status)` | Ends the program, in every program. This one goes by `call` |

- **It does nothing of its own:** no second try after `-EINTR` or a short `write`. An `ask` inside another call or in an `add` is refused, as a call is.
- **A result that nothing reads,** on any path, gives a warning: `nothing checks the result of close`. A test, an argument, `return`, or a place in memory all count as reading it. Writing over it, or a call that destroys it, does not.
- **`ask exit(status)`** is the kernel's, and refused in a program that uses C (section 23).

**`asks` lists them.** A function has a line with the system calls it makes, by itself and through the functions it calls:

```
    copy(rbx fd: i32)
        returns rax i64
        changes rcx, rdx, rsi, rdi, r11, r12, r13
        changes buf
        asks    read, write
```

- **It must be complete,** also for a path that ends in `trap` or `exit`; a name left out is an error. A name nothing asks for gives a warning.
- **What JP10's own libraries ask for is not listed:** a function that prints needs no `asks write`. Neither is `exit`, nor `exit_group`. `jp10 asks` shows everything (section 24).
- **`start`, and a function that never returns,** have no `asks`.
- **A callback** counts as called where it is handed to C.
- **Functions that call each other** are looked at together, as for `uses` and `changes` (section 8).

A system call written the old way, `call write(...)`, is an error, and `jp10 upgrade` changes a whole file (section 24).

| Call | Does | Gives |
| --- | --- | --- |
| `read(fd, buf, count)` | Reads up to `count` bytes | `i64`: bytes read, 0 at the end |
| `write(fd, buf, len)` | Writes up to `len` bytes | `i64`: bytes written |
| `open(path, flags)` | Opens a file | `i32`: a file number |
| `close(fd)` | Closes a file | `i32`: 0 |
| `dup(fd)` | Gives an open file a second number | `i32`: that number |
| `getpid()`, `getppid()` | Asks for the id of this process, or of its parent | `i32`: the id |
| `getuid()` | Asks for the user's id | `u32`: the id |
| `exit(status)` | Ends the program, with `call` | It does not come back |
| `creat(path, mode)` | Makes a new, empty file, open for writing; an old one is emptied. To save over a file someone would miss, use `file_replace` (section 18). `mode` is an `i32` with the permission bits, such as `0x1A4` for rw-r--r--; one in a `u32` goes in with `as`: `info.mode as i32` | `i32`: a file number |
| `openat(dirfd, path, flags, mode)` | Opens a file. `mode` as for `creat`, for a file that `flags` say to make; `dirfd` as for `unlinkat` | `i32`: a file number |
| `fchmod(fd, mode)` | Sets the permissions of an open file. `mode` as for `creat`: `info.mode as i32` | `i32`: 0 |
| `unlink(path)` | Deletes a file | `i32`: 0 |
| `unlinkat(dirfd, path, flags)` | Deletes a file, or the link itself; with `0x200` in `flags`, an empty folder. `dirfd` is an open folder `path` starts from, or -100 for the current one | `i32`: 0 |
| `mkdir(path, mode)` | Makes a folder. `mode` as for `creat`: `0x1C0` for rwx------, or `info.mode as i32` | `i32`: 0 |
| `access(path, how)` | Asks whether `path` may be used so. `how` is 0 for "is it there", or the sum of 4 to read, 2 to write and 1 to run | `i32`: 0 if it may |
| `rename(from, to)` | Gives `from` the name `to`, in one step, in the place of a file that was there | `i32`: 0 |
| `lseek(fd, offset, whence)` | Moves to a position in a file. `whence` is `SEEK_SET`, `SEEK_CUR` or `SEEK_END` | `i64`: the new position |
| `mmap(addr, len, prot, flags, fd, offset)` | Maps memory | `i64`: the address, or below 0. Read it with `as *u8` after the test |
| `munmap(addr, len)` | Gives mapped memory back | `i32`: 0 |
| `mprotect(addr, len, prot)` | Sets what may be done with mapped memory | `i32`: 0 |
| `mremap(addr, old_len, new_len, flags)` | Gives mapped memory a new size | `i64`: the address, maybe moved with `MREMAP_MAYMOVE` |
| `ioctl(fd, request, arg)` | Asks a device for something, or tells it | `i32`: what the request says |
| `poll(fds, count, timeout_ms)` | Waits until one of several files is ready | `i32`: how many are, 0 when the time is up |
| `fork()` | Makes a copy of this process. To run another program, use `process` (section 22) | `i32`: 0 in the copy, its process id in this program |
| `execve(path, args, env)` | Puts another program in the place of this one | `i32`: only an error; else it does not come back |
| `wait4(pid, status, options, usage)` | Waits for a child | `i32`: the child that ended |
| `pipe2(fds, flags)` | Makes a pipe: two file numbers in `fds` | `i32`: 0 |
| `dup2(fd, new_fd)` | Gives an open file the number `new_fd` too | `i32`: `new_fd` |
| `fcntl(fd, command, arg)` | Asks about an open file, or changes it | `i32`: what the command says |
| `setsid()` | Starts a session of its own | `i32`: its id |
| `rt_sigaction(signal, action, old, mask_size)` | Says what a signal does | `i32`: 0 |
| `kill(pid, signal)` | Sends a signal to a process, or to the group `-pid`. Signal 0 sends none, and says whether it could | `i32`: 0 |
| `setpgid(pid, group)` | Puts a process in a group; 0 is itself, and a group of its own | `i32`: 0 |
| `prctl(what, a, b, c, d)` | Sets one thing of this process: with 1, `a` is the signal it gets when its parent ends. What is not used is 0 | `i32`: 0 |
| `socket(domain, kind, protocol)` | Makes a socket | `i32`: a file number |
| `connect(fd, address, length)` | Connects it | `i32`: 0 |
| `sendto(fd, buf, count, flags, address, length)` | Sends bytes. `MSG_NOSIGNAL` (0x4000) in `flags` makes a connection whose other end has gone `-EPIPE`, and no signal | `i64`: how many bytes went |
| `uname(names)` | Fills six texts of 65 bytes; the second is the computer's name | `i32`: 0 |
| `clock_gettime(clock, time)` | Puts seconds in `time[0]` and nanoseconds in `time[1]`; clock 1 never goes back | `i32`: 0 |
| `rt_sigprocmask(how, set, old, size)` | Holds signals back: a set is one `u64`, bit N - 1 for signal N, and `size` is 8 | `i32`: 0 |
| `signalfd4(fd, set, size, flags)` | Makes a file that gives the signals held back, for `poll`. C calls it `signalfd` | `i32`: a file number |
| `perf_event_open(attr, pid, cpu, group, flags)` | Makes a file that counts what a process does, or takes samples of it, as Linux's `perf_event_attr` in `attr` says | `i32`: a file number; -1 or -13 when Linux does not allow it to a user |
| `exit_group(status)` | Ends the program. In a program that uses C, `exit` is C's, and this one is not | It does not come back |

Failure is a negative error number. Each one destroys `rax`, `rcx` and `r11`, plus the argument registers it loads. The flags for `open` are `O_RDONLY`, `O_WRONLY`, `O_RDWR` and `O_APPEND`; for `mmap`, `PROT_NONE`, `PROT_READ`, `PROT_WRITE`, `MAP_PRIVATE` and `MAP_ANONYMOUS`.

**The rule for failing.** A function that gives a pointer gives 0 when it fails. Every other function that can fail gives a negative number, the system's error number where there is one, such as -12 for no memory. `str_compare`'s -1 is the one exception: it means "before".

They are declared in `lib/syscalls.j10`. To add one, add its declaration there: a new one never clashes with a function.

## 15. Libraries, and programs of several files

A library is a file that starts with `library NAME` instead of `program NAME`. It has the same sections as a program, but no `start`, and it may have no code at all.

- `use NAME` looks for `NAME.j10` in the program's folder, and among the libraries that come with JP10. So a program split over several files is the program and its own libraries. The same name in both places is an error.
- `public` marks what a program may use: a function, or an entry of `const`, `struct`, `data`, `buffers` or `text`, such as `data public seen : i64 = 0`. Everything else is private. `public` in a program is an error.
- A public declaration may only use public structs.
- A function that touches a public variable, itself or through a function it calls, lists it in `uses` or `changes`. A library's private variables never appear in its callers' lists.
- A library has its own `use` lines, and sees only the libraries it names, never the program's names.
- The program names every library it ends up with, including those its libraries use. A missing one is an error that says which library needs it. Libraries that use each other are an error.
- A shared declarations file is a library with public entries and no code.
- Every function of every library is checked. Only those the program reaches go into it, and only those give warnings. `jp10 check` and `jp10 asm` take a library on its own, and then check and list all of it.
- Only the texts a program uses go into it, once each, its own as well as a library's: `lib/sdl2.j10` has 212, and a program that names one hint carries one. A text is used when code that goes into the program has its address, or when a variable in `data` holds it. `NAME.len` alone is only a number and brings no text.
- In the output a public name keeps its own name; a private one gets the library's name in front, such as `print.buf`.

## 16. Memory: use arena, use heap

Both hand out pieces from memory they map with `mmap`. A piece starts at a multiple of 16 and is not cleared. Each piece has a check number in front and at least 8 guard bytes after it.

| Function | Does | Gives |
| --- | --- | --- |
| `heap_alloc(size)` | Hands out a piece | `*u8`: the piece, or 0 for a size of 0 or less, one too big, or no memory |
| `heap_resize(p, size)` | Gives a piece a new size, and keeps its contents up to the smaller size | `*u8`: the piece, maybe moved; or 0, and `p` untouched |
| `heap_free(p)` | Takes the piece back. Stops the program unless `p` is a piece in use | Nothing |
| `heap_size(p)` | Looks up a piece | `i64`: the size `p` was given |
| `heap_in_use()` | Counts the pieces not yet freed | `i64`: how many |
| `heap_mapped()` | Counts the bytes held from the system | `i64`: how many |

| Function | Does | Gives |
| --- | --- | --- |
| `arena_init(a, block)` | Starts an arena with blocks of that size. `a` is a `*Arena`, made with `lea` from `buffers pieces : Arena` | `i64`: 0, or -22 for a block size of 0 or less, or more than 64 TiB |
| `arena_alloc(a, size)` | Hands out a piece of the current block | `*u8`: the piece, or 0 |
| `arena_reset(a)` | Takes every piece back, and keeps the first block | Nothing |
| `arena_free(a)` | Gives every block back to the system | `i64`: 0, or a negative error |
| `arena_mapped(a)` | Counts the bytes held from the system | `i64`: how many |

- Freeing a piece twice, or a pointer the heap never gave out (0 too), stops the program with a message on standard error, then `int3`: gdb stops there, and without gdb the status is 133. So does a piece whose guard bytes were overwritten, when it is freed or resized, and a damaged arena piece at `arena_reset` and `arena_free`.
- All of them destroy `rcx`, `rdx`, `rsi`, `rdi` and `r8`-`r11`, and `rax` when they give nothing.
- **Guard mode.** `jp10 build --check` uses `lib/heap_check.j10` for the heap: each piece ends against a page that cannot be touched, so writing past the end crashes on that line, and so does using a freed piece. New pieces of the heap and the arena hold junk. Up to 16,000 pieces in use have a page of their own, because Linux limits a program's memory mappings, often to 65,530.
- **Guard mode with more pieces than that** says so once, on standard error. New pieces up to 32,744 bytes then share blocks until there is room again. For those, writing past the end is caught when the piece is freed or resized, not on the line that does it, and so is freeing one twice. Writing to a freed one is caught when its place is about to be used again, after at least 1,000 others of its size. Reading past the end is not caught, nor is reading a freed one, which gives junk. If the limit is reached all the same, the program stops and says so, with both numbers.

## 17. Full-screen programs: use term

`term` needs `use print` too; its output goes through print's line, and `term_flush` writes it.

| Function | Does | Gives |
| --- | --- | --- |
| `term_start()` | Turns on raw keys and the terminal's other screen | `i64`: 0, or -25 if not in a terminal |
| `term_end()` | Puts everything back. Safe to call twice | `i64`: 0, or a negative error |
| `term_exit(status)` | Puts everything back, then exits | It does not come back |
| `term_fail(message, status)` | Puts everything back, prints the message on standard error, then exits | It does not come back |
| `term_clear()` | Clears the screen | Nothing |
| `term_move(row, col)` | Moves the cursor, from 0, 0 at the top left | `i64`: 0, or -22 for a row or column below 0 |
| `term_color(fg, bg)` | Sets the colors of what follows: `COLOR_BLACK` to `COLOR_WHITE`, `+ COLOR_BRIGHT`, or `COLOR_DEFAULT` | `i64`: 0, or -22 for one that is no color |
| `term_style_reset()` | Goes back to the terminal's own colors | Nothing |
| `term_cursor_hide()`, `term_cursor_show()` | Hides the cursor, or shows it | Nothing |
| `term_size(rows, cols)` | Puts the window's size into two `*i32` | `i64`: 0, or a negative error |
| `term_flush()` | Writes the screen | `i64`: 0, or the first error since the last flush |
| `term_key()` | Waits for one key | `i32`: a byte, a `KEY_` value, or a negative error |

- The keys with names are `KEY_UP`, `KEY_DOWN`, `KEY_LEFT`, `KEY_RIGHT`, `KEY_HOME`, `KEY_END`, `KEY_INSERT`, `KEY_DELETE`, `KEY_PAGE_UP`, `KEY_PAGE_DOWN`, `KEY_F1` to `KEY_F12`, `KEY_ENTER`, `KEY_ESCAPE`, `KEY_BACKSPACE`, `KEY_TAB` and `KEY_CTRL_C`. `KEY_RESIZE` means the window changed size; `KEY_UNKNOWN` is a sequence `term` does not know.
- Ctrl+C is a key, not a signal. Put the terminal back on every way out: call `term_end` once, in `start`, after the function that runs the screen returns.
- The functions with a result destroy `rcx`, `rdx`, `rsi`, `rdi` and `r8`-`r11`; the others destroy `rax` too.

## 18. Files and folders: use files

What a file is, a whole file read or written at once, a folder walked a step at a time, path names, and an error number in words. Only system calls and the heap: no C.

| Function | Does | Gives |
| --- | --- | --- |
| `file_info(path, info)` | Fills a `FileInfo`: `size`, `mtime`, `ctime` (and `_ns`), `dev`, `ino`, `nlink`, `mode`, and `kind`: `KIND_FILE`, `KIND_FOLDER`, `KIND_LINK` or `KIND_OTHER`. A link is described, not followed | `i64`: 0, or -errno |
| `file_info_follow(path, info)` | The same for what a link points to | `i64`: 0, or -errno |
| `file_read_all(path, out, size)` | Reads a whole file. Puts in `*out` a piece from the heap holding the file and a zero byte after it, and its size in `*size`. `heap_free` the piece | `i64`: 0, -errno, or `FILE_CHANGED` |
| `file_write_all(path, p, n)` | Writes a whole file: makes it, or replaces it | `i64`: 0, or -errno. -22 for `n` below 0, and the file is left as it was |
| `file_replace(path, p, n)` | The same, and the old file is never lost: see below | `i64`: 0, or -errno |
| `file_open(path, info)` | Opens a file to read in pieces, and fills `info`. `close` it at the end | `i32`: a file number, or -errno |
| `file_read_full(fd, p, n)` | Reads the next `n` bytes, as often as needed | `i64`: `n`, fewer only at the end, or -errno. -22 for `n` below 0 |
| `file_same(fd, info)` | Asks whether the file changed since `file_open` | `i64`: 0, `FILE_CHANGED`, or -errno |
| `walk_start(w, root)` | Starts a walk through a folder and everything below it. `w` is a `*Walk` made with `lea` | `i64`: 0, or -12 for no memory |
| `walk_next(w)` | Goes to the next entry, which `w.path`, `w.name` and `w.depth` describe | `i64`: the entry's `KIND_`, 0 at the end, or -errno for a folder it could not read. `w.path` says which, and the walk goes on |
| `walk_skip(w)` | Leaves out what is in the folder that `walk_next` gave last | Nothing |
| `walk_end(w)` | Gives the walk's memory back. Safe to call twice | Nothing |
| `path_join(dir, name)` | Joins them to `dir/name`, a piece from the heap | `*u8`: the piece, or 0 |
| `path_base(path)` | Looks for the part after the last `/` | `reads *u8`: that part, inside `path` |
| `path_dir_length(path)` | Counts the bytes before the last `/` | `i64`: how many, 0 if there is no `/` |
| `path_match(pattern, name)` | Compares `name` with a pattern, as the shell matches `*`, `?`, `[a-z]`, `[!a]` and `\x` | `i32`: 1 if it matches, else 0 |
| `error_text(err)` | Looks up the words for a -errno: C's own for all from 1 to 134. For 41, 58 and any other, "Unknown error" | `reads *u8`: the words, such as "Permission denied", or "File changed while being read" |

- The walk goes depth first, each folder's entries in the folder's own order, and never follows a symbolic link, so a loop of links cannot trap it. A path may be any length Linux takes; folders more than 512 deep are not entered (-40). `walk_next` reuses `w.path`: copy what you keep.
- **`file_replace`** is for a file someone would miss. `file_write_all` empties the old file first, so a full disk or a power cut in the middle loses it. `file_replace` writes a new file beside the old one (`.jp10-` and a number), waits until it is on the disk, and renames it over the old one. If anything goes wrong, the old one is as it was and the new one is gone. A program stopped in the middle can leave the new one behind. The permissions stay, and a link stays a link: the file it leads to is replaced. A read-only file is refused, though a rename would work, and so is anything but a regular file (-22). Another name of the same file (a hard link) keeps the old text, and extra attributes (ACLs) are not copied.
- **`FILE_CHANGED`** (-5000) means the size, the modification or change time, or the number of names was different at the end of reading than at the start. The times come from the file system's clock, which moves in ticks, often of a few milliseconds: a change within one tick of the first look can be missed. A smaller change that leaves the size, times and names alone cannot be seen at all.
- All of them destroy `rcx`, `rdx`, `rsi`, `rdi` and `r8`-`r11`, and `rax` when they give nothing.

This program lists the libraries' guard-mode twins:

```
program findcheck
use print
use heap
use files
use sort

const   MAX = 64                       # names it keeps, at most
buffers walk : Walk

functions
    start()

code
# The libraries' guard-mode twins: every NAME_check.j10 under lib, in
# byte order.  The walk gives entries in the folder's own order, so they
# are kept, then sorted.
function start {
    regs  rbx list    : **u8
          r12 count   : i64
          r13 i       : i64
          rax status  : i64
          rax matches : i32
          rax piece   : *u8
          rcx walk_at : *Walk
          rdx name    : *u8

    mov heap_alloc(MAX * 8), piece
    if piece = 0 { call exit(1) }
    mov piece as **u8, list
    mov 0, count
    lea walk, walk_at
    mov walk_start(walk_at, "lib"), status
    if status < 0 { call exit(1) }
    loop {
        lea walk, walk_at
        mov walk_next(walk_at), status
        cmp 0, status
        je break                       # the end of the walk
        if status = KIND_FILE && count < MAX {
            mov walk.name, name
            mov path_match("*_check.j10", name), matches
            if matches = 1 {
                mov walk.name, name
                mov path_join("", name), piece     # a copy: the walk reuses its path
                if piece = 0 { call exit(1) }
                mov piece, list[count]
                inc count
            }
        }
    }
    lea walk, walk_at
    call walk_end(walk_at)
    mov sort_text(list, count), status
    mov 0, i
    loop {
        cmp count, i
        jge break
        call print(list[i], "\n")
        call heap_free(list[i])
        inc i
    }
    call heap_free(list as *u8)
    call exit(0)
}
```

## 19. Sorting: use sort

Every sort is stable: equal items keep their order. It is a merge sort, so a list in order, backwards or all the same takes at most n log n steps. It needs scratch space from the heap, once for each sort.

| Function | Does | Gives |
| --- | --- | --- |
| `sort_i64(p, n)`, `sort_u64(p, n)`, `sort_f64(p, n)` | Sorts `n` numbers from `p`. For decimals, -0.0 and 0.0 are equal and not a number comes last | `i64`: 0, -12 or -22 |
| `sort_text(p, n)`, `sort_text_reads(p, n)` | Sorts a list of `n` texts, a `**u8` or a `*reads *u8`, byte by byte, the bytes unsigned | `i64`: 0, -12 or -22 |
| `sort_records(p, n, bytes, keys, nkeys)` | Sorts `n` records of `bytes` bytes from `p`, by `nkeys` keys | `i64`: 0, -12 or -22 |

All destroy `rcx`, `rdx`, `rsi`, `rdi`, `r8`-`r11` and `xmm0`-`xmm2`.

**What they give:** 0 when the list is sorted, -12 when there is no memory, and -22 for `n` below 0. `sort_records` gives -22 also for:

- `bytes` below 1, or `n` times `bytes` above the largest `i64`;
- `nkeys` below 1, or more than `bytes`;
- a kind that is not one, or a key that starts outside the bounds below.

**Keys.** `keys` is a list of two numbers for each key: where the key is in a record, `offsetof(Person, age)`, and its kind: `SORT_I32`, `SORT_U32`, `SORT_I64`, `SORT_U64`, `SORT_F64` or `SORT_TEXT` (a pointer to text), with `+ SORT_DOWN` for largest first. The first key decides; the next only between records the first finds equal. A list in `data` can hold them, as `by_age` below.

| Kind | Bytes it reads | Where the key may start |
| --- | ---: | --- |
| `SORT_I32`, `SORT_U32` | 4 | 0 to `bytes` - 4 |
| `SORT_I64`, `SORT_U64`, `SORT_F64` | 8 | 0 to `bytes` - 8 |
| `SORT_TEXT` | 8, the pointer | 0 to `bytes` - 8 |

Both ends are allowed, and `SORT_DOWN` changes neither column. Anything else gives -22, before a record is moved. There is no kind for a field of 1 or 2 bytes, nor for an `f32`.

**The kind must match the field, and jp10 cannot check it.** The offset is only a number: it says nothing of the field's type. A mistake builds, runs, and gives a wrong order with no message:

```
struct  Person { name: reads *u8, age: i32, _pad: u32 }
data    wrong  : i64[2] = { offsetof(Person, age), SORT_I64 }   # age is an i32
...
```

Here the sort reads eight bytes from `age`: the age and the four bytes after it, which belong to `_pad`. If `_pad` held anything but zeros, the order would be wrong. Read each key next to its field when you write the list.

**A list of texts on the heap.** The heap gives bytes, a `*u8`. To sort them as texts, read the piece as a `*reads *u8` with `as`: a list the sort may reorder, of texts it only reads. Keep the `*u8` for `heap_free`. This program shows both:

```
program ages
use print
use heap
use sort

const   COUNT = 4
struct  Person {
            name: reads *u8
            age:  i32
            _pad: u32
        }
data    names  : reads *u8[COUNT] = { "Ada", "Bea", "Cy", "Dan" }
        years  : i32[COUNT] = { 36, 41, 36, 29 }
        # oldest first, then by name: two numbers for each key
        by_age : i64[4] = { offsetof(Person, age),  SORT_I32 + SORT_DOWN,
                            offsetof(Person, name), SORT_TEXT }
buffers people : Person[COUNT]
text    pear   = "pear"
        fig    = "fig"
        apple  = "apple"

functions
    start()

code
function start {
    regs  rbx i         : i64
          r12 raw       : *u8
          r13 list      : *reads *u8
          rax status    : i64
          rcx word      : reads *u8
          rdx age       : i32
          rsi person_at : *Person
          rdi bytes     : *u8

    # the records, filled in code
    mov 0, i
    loop {
        cmp COUNT, i
        jge break
        mov names[i], word
        mov word, people[i].name
        mov years[i], age
        mov age, people[i].age
        inc i
    }
    lea people, person_at
    mov person_at as *u8, bytes
    mov sort_records(bytes, COUNT, sizeof(Person), by_age, 2), status
    if status < 0 { call exit(1) }
    mov 0, i
    loop {
        cmp COUNT, i
        jge break
        lea people[i], person_at
        call print(person_at.name, " ", person_at.age, "\n")
        inc i
    }

    # a list of texts on the heap: the heap gives bytes, and as makes them
    # a *reads *u8, a list it may reorder of texts it only reads; raw is
    # kept for heap_free
    mov heap_alloc(3 * 8), raw
    if raw = 0 { call exit(1) }
    mov raw as *reads *u8, list
    lea pear, word
    mov word, list[0]
    lea fig, word
    mov word, list[1]
    lea apple, word
    mov word, list[2]
    mov sort_text_reads(list, 3), status
    call print(list[0], " ", list[1], " ", list[2], "\n")
    call heap_free(raw)
    call exit(0)
}
```

## 20. Text that grows: use strbuf

A `StrBuf` holds text in a piece from the heap that doubles when it is full, so adding a little at a time never copies the whole text each time. There is always a zero byte after the text: `line.p` goes straight to `print`, and `line.length` is the number of bytes.

| Function | Does | Gives |
| --- | --- | --- |
| `strbuf_init(b)` | Starts it empty | `i64`: 0, or -12 |
| `strbuf_free(b)` | Gives the memory back. Safe to call twice | Nothing |
| `strbuf_add(b, s)` | Adds a text | `i64`: 0, or -12 |
| `strbuf_add_bytes(b, s, n)` | Adds `n` bytes, zeros too | `i64`: 0, -12, or -22 for `n` below 0 |
| `strbuf_add_i64(b, n)`, `strbuf_add_u64(b, n)` | Adds a number in decimal | `i64`: 0, or -12 |
| `strbuf_insert(b, at, s)` | Puts `s` before byte `at` | `i64`: 0, -12, or -22 when `at` is outside the text |
| `strbuf_remove(b, at, n)` | Takes `n` bytes out from `at` | `i64`: 0, or -22 when they are not all inside the text |
| `strbuf_find(b, s, from)` | Looks for `s`, at `from` or later | `i64`: where it first starts, or -1 |
| `strbuf_replace(b, old, new)` | Replaces every `old`, left to right | `i64`: how many, -12, or -22 if `old` is empty |
| `strbuf_compare(b, s)` | Compares it with a text, as `str_compare` | `i32`: -1, 0 or 1 |

Those that can grow the piece give 0, or -12 when the heap has no room, and the text is then as it was. A text being added must not lie inside the `StrBuf` itself, because growing may move it. Positions count bytes from 0. All destroy `rcx`, `rdx`, `rsi`, `rdi` and `r8`-`r11`.

```
program line
use print
use heap
use strbuf

buffers line : StrBuf

functions
    start()

code
function start {
    regs  rbx line_at  : *StrBuf
          r12 i        : i64
          r13 replaced : i64           # how many
          rax status   : i64
          rax position : i64

    lea line, line_at
    mov strbuf_init(line_at), status
    if status < 0 { call exit(1) }
    mov 1, i
    loop {                             # "1 2 3" up to 10: it grows as it goes
        call strbuf_add_i64(line_at, i)
        if i < 10 { call strbuf_add(line_at, " ") }
        inc i
        cmp 10, i
    } jle
    call print(line.p, " (", line.length, " bytes)\n")
    mov strbuf_replace(line_at, " ", ","), replaced
    call strbuf_insert(line_at, 0, "count: ")
    call print(line.p, " (", replaced, " replaced)\n")
    mov strbuf_find(line_at, "10", 0), position
    call print("10 starts at ", position, "\n")
    call strbuf_free(line_at)
    call exit(0)
}
```

## 21. Hashing: use hash

XXH64 with seed 0: 64 bits from any number of bytes, fast, and not for secrets. It is the hash nasmkit's `dupes` uses.

| Function | Does | Gives |
| --- | --- | --- |
| `hash_bytes(p, n)` | Hashes `n` bytes from `p`; for `n` below 0, no bytes | `u64`: the hash |
| `hash_start(h)` | Starts a hash that is made a piece at a time, in a `Hash` made with `lea` | Nothing |
| `hash_add(h, p, n)` | Adds the next `n` bytes. How the bytes are split makes no difference | Nothing |
| `hash_end(h)` | Works out the hash so far, and leaves `h` as it was, so more can be added | `u64`: the hash |
| `hash_file(path, limit, out)` | Puts in `*out` the hash of the first `limit` bytes of a file, or of all of it if `limit` is below 0 | `i64`: 0, -errno, or `FILE_CHANGED` (section 18), only for a file that takes more than one read |

All destroy `rcx`, `rdx`, `rsi`, `rdi` and `r8`-`r11`, and `rax` when they give nothing.

**What `hash_file` checks.** It reads 64 KiB at a time. A file it reads in one go, up to 64 KiB or up to `limit` bytes, is taken as it comes: it is not looked at, and a change while it is read is not noticed. When a second read is needed, it looks at the file (its size, times and names), and at the end checks that they are the same: `FILE_CHANGED` if not. So it can miss a change in a file read in one go, and in a longer file a change during its first 64 KiB, before it is looked at. As always, it can also miss a change within one tick of the file system's clock. This saves two system calls for every small file, which is most of them when finding duplicates. To be sure of a small file, read it with `file_read_all`, which always checks.

```
program hashes
use print
use heap
use files
use hash

buffers state : Hash

functions
    start()

code
function start {
    stack of_file    : u64
    regs  rbx state_at   : *Hash
          rax value      : u64
          rax status     : i64
          rcx of_file_at : *u64

    mov hash_bytes("hello world", 11), value
    call print("all at once: ", hex(value), "\n")
    lea state, state_at                          # the same bytes in two pieces
    call hash_start(state_at)
    call hash_add(state_at, "hello ", 6)
    call hash_add(state_at, "world", 5)
    mov hash_end(state_at), value
    call print("in pieces:   ", hex(value), "\n")
    lea of_file, of_file_at
    mov hash_file("docs/examples/hello.out", -1, of_file_at), status
    if status < 0 { call exit(1) }
    call print("hello.out:   ", hex(of_file), "\n")
    call exit(0)
}
```

## 22. Running other programs: use process

| Function | Does | Gives |
| --- | --- | --- |
| `run_wait(args)` | Runs a program on this one's own input and output, and waits for it | `i64`: how it ended |
| `run_capture(args, input, length, out, errors)` | Gives it `length` bytes to read, waits, and adds what it writes to the `StrBuf` `out`, and its standard error to `errors` | `i64`: how it ended |
| `run_forget(args)` | Starts it and goes on. It lives on when this program ends, reads nothing, and what it writes is thrown away | `i64`: 0 |
| `run_exec(args, env)` | This program becomes the other one: the same process, files and folder. `env` is a list like `args`; its `PATH` is searched. For a copy that `fork` made, after its own `setsid` or `dup2` | `i32`, and only when it cannot: below 0 |
| `run_error_text(err)` | The words for an answer below 0: "the environment could not be read (/proc)" for -256, and what `error_text` in `files` says for any other | `reads *u8` |

**How it ended:** 0 to 255 is the program's own exit status, and 128 + n says that signal n ended it. Below 0 it never started: -2 when there is no such program, -13 when it may not be run, and -256 when the environment cannot be read (the library's own number; Linux's stop at 133). `run_error_text` has the words for each. `run_capture` also gives -12 when a `StrBuf` cannot grow, with the first part in it, and -22 for a `length` below 0 or no `out`.

**`args`** is the program's name and then its arguments, and ends in 0. That 0 cannot stand in the list in `data`: leave a place for it, and put it there with `mov`. A `**u8`, such as part of `argv`, goes in with `as reads *reads *u8`. A name with a `/` in it is a path; any other is looked for in the folders of `PATH`. No shell reads the list, so a space or a `*` in an argument stays what it is. A file that is a script needs its `#!` line.

- `errors` may be the same `StrBuf` as `out`, which then takes both as they come, or 0, which leaves standard error where this program's own goes. `input` may be 0 when `length` is 0.
- `run_capture` can give and take any amount at once. It waits until everything that writes there has ended, also a program the other one left running.
- Ctrl+C while `run_wait` waits stops the other program, not this one.
- The other program gets the environment this one was started with, read from `/proc/self/environ`; what C's `setenv` changed since is not in it. It is not taken from the stack, after `argv`: only `start` is given `argv`, so each call would have to hand it over. Sometimes `/proc` is not mounted, as in a bare `chroot`, or may not be read, as in a program whose file may be run but not read. Then nothing is started, and the answer is -256.
- Text that `print` still holds comes out after what the other program writes, so call `print_end` first.
- No zombie is left, and no file open. The first three are for a program with one thread.

All destroy `rcx`, `rdx`, `rsi`, `rdi` and `r8`-`r11`.

```
program sorted
use print
use heap
use files
use strbuf
use process

data    sort : reads *u8[3] = { "sort", "-r", "" }
        none : reads *u8[2] = { "no-such-program", "" }

buffers out : StrBuf

functions
    start()

code
function start {
    regs  rbx out_at : *StrBuf
          rax status : i64
          rax reason : reads *u8

    mov 0, sort[2]                     # each list ends in 0
    mov 0, none[1]
    lea out, out_at
    mov strbuf_init(out_at), status
    if status < 0 { call exit(1) }
    mov run_capture(sort, "one\ntwo\nsix\n", 12, out_at, 0), status
    call print(out.p, "status ", status, "\n")
    call strbuf_free(out_at)
    mov run_wait(none), status
    if status < 0 {
        mov run_error_text(status), reason
        call print("no-such-program: ", reason, "\n")
    }
    call exit(0)
}
```

## 23. Calling C

**Description files.** A C library comes in as a library whose `functions` section holds `c` lines. `lib/cstd.j10` covers C's standard library (`printf`, `qsort`, `strcmp`, `malloc` ...) and `lib/cmath.j10` its math (`link lib m`). Only a library may have `c` and `link` lines; for C of your own, put a small one in the program's folder.

```text
library zlib
link    pkg-config zlib                  # or: link lib m, for -lm

const   public Z_OK = 0
struct  public z_stream { ... }
        public internal_state             # C's own: only pointers to it

functions
    public c crc32(crc: u64, buf: reads *u8, len: u32) returns u64
    public c printf(format: reads *u8, ...) returns i32
    public c qsort(base: *u8, count: u64, size: u64, compare: callback)
    public c abort() returns never
```

| Write | Means |
| --- | --- |
| `link pkg-config NAME`, `link lib NAME` | Straight after the `use` lines: what `gcc` links with |
| `c NAME(arg: TYPE, ...) returns TYPE` | A C function. No registers: C fixes them. No `uses` or `changes`: it destroys `rax`, `rcx`, `rdx`, `rsi`, `rdi`, `r8`-`r11` and every `xmm` register |
| `, ...)` | More arguments may follow, as for `printf` |
| `callback` | The type of an argument that takes a function C will call, or `0` for none |
| `struct public NAME` with no braces | A struct whose contents only C knows; only pointers to it |

C's types: `int` is `i32`, `unsigned` `u32`, `long` `i64`, `size_t` `u64`, `char` `i8`, `_Bool` `u8`, an enum `i32`, `float` `f32`, `double` `f64`, `const char *` `reads *u8`, `void *` `*u8`. A struct passed whole is refused: only pointers to structs go to C.

**Calling.** A C function is called like any function. Whole numbers below 32 bits are widened to 32, as C wants, and arguments past six whole numbers or eight decimals go on the stack. After `...`, a whole-number constant is an `i32` (an `i64` if it does not fit), a decimal constant an `f64`, and an `f32` is refused: convert it with `cvtss2sd`.

**Callbacks.** `callback NAME(...)` declares a function C may call. Its arguments are in C's registers, in C's order: `rdi`, `rsi`, `rdx`, `rcx`, `r8`, `r9`, and `xmm0` to `xmm7`. Its result is in `rax` or `xmm0`, and it may not list `rbx`, `rbp` or `r12`-`r15` in `changes`. Its name is a value only as an argument of type `callback`. Such an argument takes a plain `0` too, C's `NULL`: no callback. Nothing else goes there. A function that hands a callback to C lists what it uses and changes.

**A program that uses C** (one that ends up with a `c` line): `start` is C's `main`, `call exit` is C's `exit`, `use print` reads `lib/print_c.j10`, which empties C's buffers before it writes, and `gcc -no-pie` links it. A function named `main` is an error there. The program's own names stay local, so they never meet C's.

**`call exit(...)` is right in every program,** and in every library, whichever program uses it. `ask` is always the kernel, so `ask exit(...)` is refused in a program that uses C: what `printf` still holds would be lost. `ask exit_group(...)` is taken, and ends at once: a child after `ask fork()` needs it, or C's output would come twice. A `c` line may have a system call's name: `call close(fd)` is then C's, which gives -1, and `ask close(fd)` the kernel's, which gives the error number.

**`jp10 header NAME HEADER [PKG]`** writes a description file to standard output: `jp10 header zlib zlib.h zlib > zlib.j10`. Only what belongs to the library comes out:

- **Enum values** become constants, with the values the compiler gives them.
- **Each union, and each struct it cannot lay out,** gets a constant `SIZEOF_NAME` with its size, so you can set aside room for one. A union is a struct with C's size and alignment that holds only numbers: `buffers event : SDL_Event` is room for one, and `p as *SDL_KeyboardEvent` reads what it holds.
- **A `#define`** becomes a constant when its value is a whole number the compiler knows. A string written out becomes an entry in `text`, so `SDL_HINT_RENDER_DRIVER` is a name like any other. However many a library has, a program carries only those it uses.
- **What it cannot turn into a line** is listed at the end: a macro that looks like a function, a decimal, an inline function, a struct passed whole, a `va_list`, or a name JP10 keeps for itself.
- **A header it can take nothing from** is refused, with what it has and why each is left out, and no file is written.

Lines you write by hand go in a second library that uses the generated one, so running it again replaces nothing of yours.

**Versions.** The file says which version of the library it was made from, and how (`# Made from:` and `# Made by:` near its top). `jp10 header --again FILE` makes it again for the version installed, and a program built with a file made from another version gets a warning with that command. A program that uses a C library that is not installed gets one error, at the link line, naming the library and saying that its development package is needed.

**SDL.** `use sdl2` brings in `lib/sdl2.j10`: windows, keys and sound. [sdl.md](sdl.md) works through a small program and shows what a game needs.

**A window with no C.** [jpterm.md](jpterm.md): a terminal with system calls only, and its small window library, for colored areas, text and keys.

**GTK.** `use gtk3` brings in `lib/gtk3.j10`: windows, buttons, text boxes and dialogs, with GLib, Pango and Cairo. [gtk.md](gtk.md) works through a small program, and shows how signals, casts and GTK's memory look in JP10.

## 24. Commands

| Command | Does |
| --- | --- |
| [`jp10 build FILE`](#jp10-build) | Makes the program beside the source |
| [`jp10 run FILE ARGS...`](#jp10-run) | Builds and runs |
| [`jp10 time FILE ARGS...`](#jp10-time) | Builds, runs, and shows where the time went, line by line |
| [`jp10 asm FILE`](#jp10-asm) | Shows each line with its assembly |
| [`jp10 check FILE`](#jp10-check) | Reports mistakes without building |
| [`jp10 notes FILE`](#jp10-notes) | Lists what the program has and does not need |
| [`jp10 asks FILE`](#jp10-asks) | Lists all a program may ask the kernel for |
| [`jp10 upgrade FILE`](#jp10-upgrade) | Writes `ask` for the system calls in an older file |
| [`jp10 public LIBRARY`](#jp10-public) | Lists a library's public declarations |
| [`jp10 users NAME [FOLDER ...]`](#jp10-users) | Finds every line that uses a library's public name |
| [`jp10 header NAME HEADER [PKG]`](#jp10-header) | Writes a description file for a C library |
| [`jp10 learn FILE.c`](#jp10-learn) | Shows C as gcc compiled it, in JP10 |
| [`jp10 instructions`](#jp10-instructions) | Prints the words of JP10, for programs to read |
| [`jp10 regs`, `names` and `where`](#jp10-regs-names-and-where) | Answer an editor's questions |
| `jp10 --version` | Prints the version: `JP10 2.0.2` in the newest release, `JP10 2.1-dev` in a build of `main` |

**Status.** A command ends with 0 when it did its work, also when it gave warnings or notes. It ends with 1 when there is a mistake in the file, or a file cannot be read or written, and with 2 when the command itself is written wrongly. `jp10` then prints the list of commands. Where a command does otherwise, its entry says so.

**When what it prints cannot be written,** as on a full disk, every command says `cannot write to standard output` and ends with 1, and so does one whose warnings are lost. A file that `jp10 upgrade` has changed by then stays changed, and it says that too.

**When standard input, output or error is closed,** `/dev/null` takes its place, the wrong way round: reading and writing still fail, also in the program of `jp10 run`, and no file opened later gets the number.

### jp10 build

Makes the program, beside the source and named after it without the `.j10`.

```text
jp10 build FILE            the program
jp10 build --check FILE    the same, with tests that stop it on a mistake
```

It prints nothing when all is well. A mistake stops it, and nothing is built:

```text
$ jp10 build count.j10
count.j10:14: error: number is in rcx, which print_end on line 13 destroys
    Put it in a register print_end keeps, such as rbx, or preserve it first.
```

**Only an error stops the build.** A warning does not, and neither does a line such as `3 notes` (see [jp10 notes](#jp10-notes)).

**`--check`** adds tests to the program. A test that fails names the line, and the program ends with status 101:

```text
$ jp10 run --check over.j10
5
6
7
over.j10:16: check: index 3 is outside list, which has 3 items
```

It tests variable indexes into arrays of known length, signed overflow you do not test yourself, shift and rotate counts, and division. What a `shl` pushes out of its register isn't tested: the program goes on with a wrong number, and no message. It also puts the heap in guard mode (section 16). `--check` works with `run`, `time`, `asm` and `asks` too.

It makes two files: the program, and its line map, `NAME.jplmap` (section 26). A file of either name that `jp10` did not make is refused, never written over. So is a program whose symbols `strip` removed, as nothing says any more who made it.

### jp10 run

Builds the program as `jp10 build` does, and runs it. What stands after FILE goes to the program.

```text
$ jp10 run cat.j10 list.txt
milk
bread
```

**Status:** the program's own, or 128 and the signal's number if a signal ended it. It is 1 when the build failed; a 1 can also be the program's own.

### jp10 time

Builds the program, runs it, and shows which lines the processor worked on. `jp10-seed`, the translator in C, does not have it.

```text
jp10 time FILE ARGS...            lines and loops from 0.1%, functions from 1%
jp10 time --all FILE ARGS...      every line of each file that has a sample
jp10 time --check FILE ARGS...    with the tests of --check
```

```text
$ jp10 time tests/wc.j10 < big.txt
3596800 73565600 406073600
wc ran for 0.74 seconds and worked for 0.74: 3413 samples, one for each 1000000 cycles.

 share   Linux
100.0%    3.7%  tests/wc.j10
 96.3%            count
 96.3%              loop count_loop1
 12.3%                27          cmp '\n', c
  9.6%                28          jne { add 1, lines }           # not a new line: skip
 20.7%                29          if c = ' ' || (c >= 9 && c <= 13) {
 28.8%                30              mov 0, inside
                     ...
  5.7%                33              jne {                      # already in a word: skip
  0.1%                34                  mov 1, inside
                     ...
  7.0%                38          add 1, at
 11.0%                39          sub 1, left
  1.1%                40      } jne                              # more bytes: go back
  3.7%    3.7%    start
  3.7%    3.7%      loop start_loop1
  3.7%    3.7%        58          mov ask read(fd, buf, BUFSIZE), got
```

- **A sample** is taken each time the program has used 1,000,000 cycles of the processor, and a share is of all samples. Waiting, for a key or the disk, uses none.
- **`Linux`** is the part of the share that was spent in Linux, for the line that asked. It is in the share, not added to it.
- **Read a line together with its neighbors.** The processor works on many instructions at once, so a line's time can show at a line near it. The share of a loop or a function is right: with 1,000 samples, 10% is good to 2%. Below 1,000 the report says that they are too few; give the program more work.
- **Compare on a quiet computer.** What else runs changes the shares too.
- **Libraries** have a block of their own, and C's functions stand under their file, such as `libc.so.6`.
- **Only the program itself is measured,** in its first thread, and no program that it starts. If it started others and waited for them, the first line gives their time by itself: `worked for 0.98, and the programs it started for 0.87`. In 2.0.2 the line gives the sum of the two.
- **The program is left alone.** Its input and output are its own, and the report goes to standard error after it has ended. Ctrl+C ends the program, and the report still comes.
- **Status:** the program's own, or 128 and the signal's number if a signal ended it, as with `jp10 run`. It is 1 instead in two cases. In the first the program was not run: the build failed, Linux allows no samples, or the program could not be started. In the second it was run, whatever it ended with, but a warning or the report could not be written whole, as on a full disk or without memory. A 1 can also be the program's own; the message on standard error tells them apart.
- **With `--check`** the tests are in the times, and the report says so.

Linux has to allow it: `/proc/sys/kernel/perf_event_paranoid` has to be 2 or less. At 2 the report comes without the time in Linux. Above 2, as on Debian and Ubuntu, `jp10 time` builds the program, does not run it, and prints a command that allows it until the next restart.

### jp10 asm

Shows each of the program's lines with its assembly under it. FILE may be a library.

```text
jp10 asm FILE            as jp10 build makes it
jp10 asm --check FILE    with the tests of --check
```

Part of what it shows:

```text
$ jp10 asm high.j10
...
  12      mov mul_high_u64(0xFFFFFFFFFFFFFFFF, 10), top
                movabsq  $18446744073709551615, %rdi
                movl     $10, %esi
                call     mul_high_u64
...
```

The assembly is GNU's, which also goes from, to. It changes nothing.

### jp10 check

Reports mistakes and warnings, as `jp10 build` does, and builds nothing. FILE may be a library.

```text
$ jp10 check lost.j10
lost.j10:13: error: botom is not declared
    Check the spelling, or declare it in regs, data, buffers, stack or const.
```

It stops at the first mistake, and prints nothing when there is none. It changes nothing.

### jp10 notes

Lists what the program has and does not need, one to a line. FILE may be a library.

```text
$ jp10 notes spare.j10
spare.j10:3: library unneeded: strings
spare.j10:5: data never read: unused
spare.j10:9: function never called: never_called
```

Each line is `FILE:LINE: KIND: NAME`: the program's own file first, then the libraries in its folder, by line. After `jp10 build`, a line such as `3 notes` says how many there are. With none, neither prints anything.

A note is no mistake and no warning, and whether it should go is for you. It changes nothing.

| Kind | Means |
| --- | --- |
| `function never called` | `start` does not reach it, not through other functions either. It is in the program all the same |
| `library function unreached` | The same, in a library in the program's folder. It is not in the program, and another program may use it |
| `uses never read`, `changes never written`, `asks never asked` | What the warnings about these lists name |
| `data never read` | A variable in `data` or `buffers` that no function reads. `inc total` alone is no read; with a jump that tests its flags it is, and so is `lea total, p`. Public ones of a library are not listed |
| `name never used` | A name in `regs` or `stack` that nothing in its function names |
| `library unneeded` | A `use` line that can go: the file has none of the library's public names, and no other library needs it |

A library given on its own is looked at as `jp10 check` does: its public functions are called from outside. JP10's own libraries are left out, unless one is the FILE.

### jp10 asks

Lists every system call the program can make, with its number and where: in its own file, in the libraries it reaches, JP10's own among them, and `exit` too. A filter for the program can be made from it.

```text
jp10 asks FILE            a program, or a library
jp10 asks --check FILE    the same, as built with --check
```

```text
$ jp10 asks cat.j10
exit 60: 3 in cat.j10
open 2: 1 in cat.j10
read 0: 1 in cat.j10
write 1: 2 in cat.j10
```

Read the first line as: `exit` is system call number 60, and `cat.j10` makes it in 3 places. It changes nothing.

**What it cannot see,** it says last: what C asks for, and an `asm` block with a `syscall` and no `asks`.

### jp10 upgrade

Writes `ask` for the system calls in FILE, a program or a library. In 1.x a system call was written with `call` or `mov`, as a function is, and from 2.0 that is an error.

```text
$ jp10 upgrade count.j10
count.j10:5: new line: asks    read
count.j10:21: mov read(...) is now mov ask read(...)
count.j10: 1 call is ask now, and 1 function has a new asks line
```

It is the one command that changes a file you wrote. It does these two things to it, and nothing else:

- `ask` before each system call, but not before `exit`: `call write(` becomes `ask write(`, `mov read(` becomes `mov ask read(`, and so in `return` and in a test.
- An `asks` line for each function that needs one, or one more below those it has.

**Libraries go first,** each file on its own. While a library that FILE uses still needs it, FILE is refused and left as it was, and the message names the library. So the order never changes the result.

It prints every change with its line, then how many there were. The new text is checked before the file is replaced, and the old file or the new one is there whole, whatever happens. A mistake in the file stops it, with the message of `jp10 check`. A result that was thrown away still is, and `jp10 check` then warns about it: whether it matters is for you. Where a function has the name of a system call, a call of it stays, and it prints a line that says so.

**A `fit` from a whole number into a decimal** is for you to change. JP10 1.4 took it and copied the bits, so 7 became 3.5e-323; from 2.0 on it is an error. `jp10 upgrade` cannot know what was meant, so it shows every such line in FILE, changes nothing and ends with 1. Write `cvtsi2sd` or `cvtsi2ss`, without the `je`, and run it again. A `u64` goes into an `i64` by `fit` first.

### jp10 public

Lists a library's public declarations, one to a line, and its change notes. LIBRARY is its file.

```text
$ jp10 public lib/wide.j10
function mul_high_u64(rdi: u64, rsi: u64) returns rax: u64 changes rcx, rdx, rsi, rdi, r8
function mul_high_i64(rdi: i64, rsi: i64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8
```

A program is refused. It changes nothing.

### jp10 users

Finds every line that uses a library's public NAME, in the folders given, or in this one.

```text
jp10 users NAME [FOLDER ...]            the lines
jp10 users --check NAME [FOLDER ...]    the same, and each such file checked
```

```text
$ jp10 users --check mul_high_u64 .
mul_high_u64: a public function of the wide library, lib/wide.j10 line 27
  ./high.j10:12:  mov mul_high_u64(0xFFFFFFFFFFFFFFFF, 10), top
    ./high.j10: checks without error
  1 line in 1 file
```

With `--check`, the library's change notes stand beside an error that a change caused. It changes nothing. **Status:** 0 also when no line uses the name, or `--check` found a mistake in a file. It is 1 when no library declares the name.

### jp10 header

Writes a description file for a C library, to standard output.

```text
jp10 header NAME HEADER [PKG]    a new one; PKG is the name pkg-config knows
jp10 header --again FILE         that file again, for the version installed
```

```text
$ jp10 header zlib zlib.h zlib > zlib.j10
```

`--again` writes FILE itself, and leaves it as it was when something goes wrong. What goes into the file, and what is left out, is in section 23. It needs gcc.

### jp10 learn

Shows each function of a C file as gcc compiled it, in JP10, with its C beside it: for reading. [learn.md](learn.md) works through one, and shows what it prints. In 2.0.2 it is `jp10-seed learn`.

```text
jp10 learn FILE.c                    every function
jp10 learn FILE.c NAME               only that one
jp10 learn FILE.c [NAME] -- OPTIONS  the same; OPTIONS go to gcc
```

`jp10 learn` checks what it wrote, as `jp10 check` does, and refuses a function that has a mistake. With `JP10_LEARN_DEBUG` set in the environment, to any value, it also shows on standard error what it gave to that check, each time it checks. `jp10-seed learn` reads the same variable. No other command does.

```text
$ JP10_LEARN_DEBUG=1 jp10 learn count.c > count.j10
```

**Status:** 1 also when it refused a function. What it did write is still printed, with the reason where the function would be. It changes nothing, and needs gcc and objdump.

### jp10 instructions

Prints the words of JP10 and what the translator knows of each, for editors and other tools: one thing on a line, and a tab between the fields. The first line is `jp10-instructions` and the number of the format, 1. `-` stands for none.

| First field | The fields after it |
| --- | --- |
| `instruction` | Its name; its kind; how many operands; whether the last is `read`, `write` or `both`; `any`, `signed` or `unsigned`; `pointer` if it takes one; the decimal it reads and the one it ends in, 64, 32 or 0; whether the flags are kept, lost or set: `keep`, `lose`, `set`; the jumps that may follow for a signed value, and for any other; what it does |
| `jump` | Its name; its opposite; the same test for the other sign; the jump it is another name of; its group; what it tests |
| `instead` | A word that is refused, and what to write |
| `foreign` | A jump of the processor that JP10 does not have |
| `keyword`, `statement`, `type`, `register` | The word. `ask` and `asks` are the two of `statement`: they may be names |

The jumps that may follow are groups: `E` for `je` `jne` `jz` `jnz`, `S` for the signed ones, `U` for the unsigned ones, `O` for `jo` and `jno`, `P` for `jp` and `jnp`. Where only a part of a group may, the jumps stand by name, and `none` says that the flags are set but no jump can use them. An 8-bit `imul` is as an unsigned one.

The number stays the same when a word, a new kind of line or a field at the end of a line is added, or when a text changes. So pass over what you do not know. It goes up when anything else changes. A program that reads this looks at the number first, and stops at one it does not know.

### jp10 regs, names and where

Three commands for an editor. The plugin for Lite XL uses them.

| Command | Gives |
| --- | --- |
| `jp10 regs FILE [LINE]` | What each register, stack number and the flags hold right before that line runs, or before every line |
| `jp10 names FILE` | Every name the code uses that nothing declares, with its line |
| `jp10 where FILE LINE NAME` | The file and line where NAME is declared, as LINE sees it, or `-`. A second line lists the registers that function has no name for |

```text
$ jp10 names lost.j10
lost.j10:13: botom
```

`jp10 regs --text FILE` reads the text from standard input instead of the file, for text that is not saved yet. `jp10 asm` and `jp10 where` take `--text` too. They change nothing.

## 25. Limits and weak spots

- A function can have 64 numbers and pointers on its stack. Arrays do not count.
- One array or struct can be up to 1 GiB, and so can `data` and `buffers` together.
- An index through a plain pointer is never checked, because a pointer does not know its length.
- The translator trusts declarations of system calls and `asm` blocks.
- It cannot follow a stack pointer that leaves through `as`, or a function that keeps it.
- Pointers cannot be subtracted from each other. Keep positions as numbers, as `tac` does.
- A crash, a `trap` or `kill` can leave a `term` program's terminal in a bad state. Typing `reset` repairs it.
- `cvtsi2sd` from a `u64` and `fit` from a decimal into a `u64` are not supported yet, and neither are sums of decimal constants.
- The translator trusts description files, as it trusts system calls: `reads` and the types are your word.
- A callback C keeps and runs later, as GTK does, can change variables while some other C call runs. Only the function that hands it to C lists them ([gtk.md](gtk.md), section 3).
- Nothing checks that a callback has the arguments its GTK signal gives.
- Nothing checks that an event's kind and the struct it is read as belong together ([sdl.md](sdl.md), section 3).
- A library's unused `data` and `buffers` still go into the program; its unused functions and texts do not.

## 26. The line map

`jp10 build sum.j10` makes the program `sum`, and beside it `sum.jplmap`: a text file that says which addresses came from which line, for `jp10 time` (section 24), another profiler or a tool of your own. `jp10 run` and `jp10 time` build, so they write one too. There is no option to leave it out.

One entry to a line, one space between the fields:

```text
jplmap 1
id 78ba684a06f8aba6d1e30e7fc02cbe7b7dfc731f
build plain
file 1 394 6c0c89d3b1937034 sum.j10
file 2 38690 97f2b79fa8a61d07 /home/me/jp10/lib/print.j10
func 401000 40100e 1 11 17 total
loop 401005 40100d 1 13 16 total_loop1
loop 401013 40103b 1 24 28 start_loop1 rounds
line 401000 401005 1 12
end 132
```

| Entry | Fields |
| --- | --- |
| `jplmap` | The version of the format; always the first line |
| `id` | The program's build ID, 40 hex digits |
| `build` | `plain`, `check`, `test` or `check test` |
| `file` | Its number, its size in bytes, its checksum, its path |
| `func` | From, to, file, first line, last line, name |
| `loop` | From, to, file, first line, last line, label, and its own name if it has one |
| `line` | From, to, file, line |
| `end` | How many entries there are between `build` and this one. Without it the map is cut short |

- **Addresses** are hex without `0x`, as `objdump` and `nm` print them, and the ones the program runs at. The first is in the range and the last is not. All other numbers are decimal.
- **Order:** `file` by number, then `func`, `loop` and `line`, each by its first address. A loop inside another comes after it. No two `line` ranges share an address, and no two `func` ranges. One line may have several ranges; one without code has none.
- **The build ID** is also in the program (`readelf -n`). If the two differ, the map is of another program.
- **The checksum** is XXH64 of the whole file, as `hash_file` gives it (section 21). It shows a source that changed since the build, also where the program did not.
- **A path** is whole for JP10's own libraries. For the program, and any other library, it is the name alone, as they are in the folder of the map. It may have spaces, as a name may: it is the last field. A line end in it is `\n`, and a `\` is `\\`.
- **A loop's range** begins where it is repeated from, after a jump at its top.
- **Names** are the program's symbols, such as `print.flush`. `start` is `start`, also in a program that uses C, where the symbol is `main`. A loop has its label as `jp10 asm` shows it, so there it is `main_loop1`.
- **`asm` blocks:** each line has its entry. But a block may have a directive that is not one of those below. Then all of it counts as its first line, and what it puts in another section is in no entry. These are known to be harmless: `.byte` `.2byte` `.4byte` `.8byte` `.short` `.word` `.hword` `.value` `.int` `.long` `.quad` `.octa` `.float` `.single` `.double` `.ascii` `.asciz` `.string` `.zero` `.skip` `.space` `.align` `.balign` `.p2align` `.globl` `.global` `.local` `.weak` `.hidden` `.type` `.size`, and those that begin with `.cfi_`. A `/*` in a block, or a string over two lines, counts as one that is not. What a block opens for a later one to close (a section, an `.if`, a macro, a repeat, a comment) takes the lines between them with it. All of it counts as the first line of the block that opens it, and a loop that begins or ends there is in no entry. A section is closed by what makes `as` go on in `.text`: also by the `.text` jp10 writes itself after a text for `print` or `--check`.
- **With `--check`** the code of a test that fails is after the function, so its line has two ranges. The routine they all go to is a function of file 0, `jp10.check_fail`, and has no lines.
- **C's own code** is not in it: an address in no `func` is not JP10's.
- **A reader** passes over an entry whose first word it does not know. The version goes up only when an old reader would read something wrong.

A file `sum.jplmap` that jp10 did not make stops the build before anything is written. A source that jp10 or `as` refuses leaves the old program and its map alone. The old two go together, right before `ld` or `gcc` starts, so when it fails, or a signal stops it, neither is left. So a program always has its own map beside it. If the map cannot be written, the build fails, and leaves no program either.

## 27. The high half of a multiply: use wide

Two 64-bit numbers multiply to 128 bits. `imul` keeps the low 64 of them; these give the high 64, which the processor's `mul` and `imul` with one operand put in `rdx`.

| Function | Does | Gives |
| --- | --- | --- |
| `mul_high_u64(a, b)` | Multiplies two unsigned numbers | `u64`: the high half of `a * b` |
| `mul_high_i64(a, b)` | Multiplies two signed numbers | `i64`: the high half of `a * b` |

Every pair of numbers has an answer. Both destroy `rcx`, `rdx`, `rsi`, `rdi` and `r8`.

**The low half** is a `mov` and an `imul`, the same for signed and unsigned:

```
mov a, low
imul b, low                 # a, b and low are u64
```

For signed numbers read both as `u64`, as in the program below. An `i64` `imul` that overflows stops a program built with `--check`, and here it is meant to.

**What it costs:** some ten cycles, where the one instruction takes four. To divide by a constant, use `div`: the high half and a shift do it in about eleven cycles instead of fifteen, seldom worth a line that says less (`bench/wide/RESULTS.md`).

```
program product
use print
use wide

functions
    start()

code
function start {
    regs  rbx big  : u64
          rbp low  : u64
          r12 one  : i64
          r13 two  : i64
          rax high : u64
          rax top  : i64

    mov 0xFFFFFFFFFFFFFFFF, big
    mov big, low
    imul 10, low
    mov mul_high_u64(big, 10), high
    call print(big, " * 10: high half ", high, ", low half ", low, "\n")

    mov -5, one
    mov 3, two
    mov one as u64, low                  # the low half: read as u64
    imul two as u64, low
    mov mul_high_i64(one, two), top
    call print(one, " * ", two, ": high half ", top, ", low half ", low as i64, "\n")
    call exit(0)
}
```

## 28. Bits: use bitops

What the processor has an instruction for and JP10 does not; the table names it in parentheses. `x` is a `u64`, and `bit` an `i64`.

| Function | Does | Gives |
| --- | --- | --- |
| `count_bits(x)` | Counts the bits that are 1 (`popcnt`) | `i64`: how many |
| `leading_zeros(x)` | Counts the 0 bits above the highest 1 (`lzcnt`) | `i64`: how many, 64 when `x` is 0 |
| `trailing_zeros(x)` | Counts the 0 bits below the lowest 1 (`tzcnt`) | `i64`: how many, 64 when `x` is 0 |
| `bit_test(x, bit)` | Looks at that bit (`bt`) | `i64`: 1 if it is 1, else 0 |
| `bit_set(x, bit)` | Sets that bit (`bts`) | `u64`: `x` with that bit 1 |
| `bit_clear(x, bit)` | Clears that bit (`btr`) | `u64`: `x` with that bit 0 |
| `bit_flip(x, bit)` | Turns that bit round (`btc`) | `u64`: `x` with that bit the other way round |

The first three destroy `rcx` and `rdi`, and the other four nothing but `rax`: `x` is in `rdi` and `bit` in `rcx`, and both are still there after the call.

**When the bit's number is known, no call is needed:** `test 8, flags` asks for bit 3, and `or 8, flags` sets it.

**A bit's number is 0 to 63,** 0 the lowest. For any other the rule is that of `shl` and `shr`: only its low 6 bits count, so 65 is bit 1, and -1 is bit 63. A program built with `--check` stops there. The line it names is the library's, not that of the call:

```text
lib/bitops.j10:142: check: shift count 65 is too large for a u64
```

To find the call, give gdb that line and a condition, `break bitops.j10:142 if (unsigned long)$rcx > 63`; after `run`, `bt` shows the line that called.

**What it costs,** with the call: some 13 cycles for `count_bits`, 16 for `trailing_zeros` and 25 for `leading_zeros`, and 4 or 5 for the other four. The instructions take 1 or 2 (`bench/bits/RESULTS.md`).

```
program flags
use print
use bitops

functions
    start()

code
function start {
    regs  rbx flags   : u64
          rbp bit     : i64
          rax changed : u64
          rax count   : i64

    mov 0, flags
    mov 3, bit
    mov bit_set(flags, bit), changed
    mov changed, flags
    mov bit_set(flags, 40), changed
    mov changed, flags
    if bit_test(flags, bit) = 1 { call print("bit ", bit, " is on\n") }
    mov count_bits(flags), count
    call print(count, " bits are on\n")
    mov trailing_zeros(flags), count
    call print("the lowest is ", count, "\n")
    mov 63, bit                           # the highest is 63 less the zeros above it
    mov leading_zeros(flags), count
    sub count, bit
    call print("the highest is ", bit, "\n")
    mov bit_clear(flags, bit), changed
    call print("without it: ", changed, "\n")
    call exit(0)
}
```

# JP10 reference

This covers JP10 as it stands after stage 5, for x86-64 Linux. `PLAN.md` is the design; where the two disagree, `PLAN.md` wins and this needs fixing.

## 1. Files and sections

A program is one file ending in `.j10`. A comment runs from `#` to the end of the line. A file has these parts, in this order: the `program` line, the `use` lines, then the sections, each at most once:

| Section | Holds | Becomes |
| --- | --- | --- |
| `program NAME` | The first line, always present | Nothing |
| `use NAME` | One library to a line | The library functions you call |
| `const` | Named numbers | Nothing, they are written into the code |
| `struct` | Struct types | Nothing |
| `data` | Numbers and pointers with a starting value | `.data` |
| `buffers` | Anything that starts as zeros, such as arrays and structs | `.bss` |
| `text` | Named strings | `.rodata` |
| `functions` | The declaration of every function | Nothing |
| `code` | The function bodies | `.text` |

More entries go on the lines below, without repeating the section’s name.

## 2. Names

- Constants, variables, text, structs, functions and `start` share one set of names. No name hides another.
- Names in `regs`, `stack` and a function’s arguments belong to that function. Two functions can use the same one.
- System calls are outside the set, because a call is always followed by `(`. A variable may be called `write`. A function may not.
- Register names, instruction names, jump names, keywords and `_` cannot be used as names.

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

`f32` and `f64` arrive in stage 8.

### Mixing sizes

- If every value of one type fits the other, the smaller is extended for you. `u8` into `i32` works.
- If not, the line is refused. Use `fit`.
- Neither `i32` with `u32` nor `i64` with `u64` can be mixed, because neither holds the other.
- The result never goes into the smaller one. `add big, small` is refused.
- A constant must fit the type it is used with.

### as

`X as T` reads the same bits as another type of the same size: `n as u64`, or `p as *Item`. It never changes the size, and it cannot remove `reads`.

## 4. Constants and strings

- Numbers are decimal or hex, such as `100` and `0xFF`.
- Characters are numbers: `'a'`, `'\n'`.
- Sums use `+ - * /` and parentheses. `sizeof(Type)` and `NAME.len` can appear in them. They work anywhere a number goes.
- Escapes are `\n` `\t` `\0` `\\` `\"` `\'`.
- Every string has a zero byte after it, which `.len` does not count.

## 5. Structs

- Fields are numbers, pointers, arrays or other structs.
- Each field should start at a multiple of its alignment: its own size for a number, 8 for a pointer, its item’s alignment for an array, and its largest field’s for a struct. If one does not, you get a warning, and you add the padding: `_pad: u32`.
- The whole size should be a multiple of the largest alignment among its fields. That gives a warning too.
- A struct with no warning has the same layout as in C.
- There is no way yet to give a struct or array starting values. Fill it in code.

## 6. Instructions

All of them are source first. Either side may be in memory; when both are, `r11` carries the value across.

| Instruction | Does | Flags afterwards |
| --- | --- | --- |
| `mov a, b` | Copies `a` to `b` | Unchanged |
| `lea place, p` | Puts the address of `place` in `p` | Unchanged |
| `add a, b` | `b` = `b` + `a` | Set |
| `sub a, b` | `b` = `b` - `a` | Set |
| `inc b`, `dec b` | Adds or subtracts 1 | Set, but not for `jb` `jbe` `ja` `jae` |
| `neg b` | Changes the sign | Set |
| `and` `or` `xor` | Bit by bit, result in `b` | Set |
| `not b` | Flips every bit | Unchanged |
| `shl n, b` | Shifts left | Destroyed |
| `shr n, b` | Shifts right, unsigned types only | Destroyed |
| `sar n, b` | Shifts right, signed types only | Destroyed |
| `imul a, b` | `b` = `b` × `a` | `jo` and `jno` only, for signed types; destroyed for unsigned and 8-bit |
| `idiv a, b -> q, r` | Signed division | Destroyed |
| `div a, b -> q, r` | Unsigned division | Destroyed |
| `cmp a, b` | Compares `b` with `a` | Set |
| `test a, b` | `and` without keeping the result | Set |
| `fit a, b` | Stores `a` in the smaller `b` if it fits | `je` and `jne` only |

Running a function or system call also destroys the flags. So does any line that uses a variable index into an item whose size is not 1, 2, 4 or 8.

### The scratch register

`r11` is used, and destroyed, when:

- both sides are in memory
- a small value is extended to meet a larger one, except by a mov into a register
- `lea` or `imul` stores into memory
- a constant too large for 32 bits with its sign goes to memory, or meets a 64-bit value in `add`, `sub`, `and`, `or`, `xor`, `cmp`, `test` or `imul`
- an index is smaller than 64 bits, is not in a register, or the item has an odd size
- a pointer is read from memory to reach what it points to
- `fit` checks a value, and a division takes a constant divisor

Add `via rax` to a line to use another register instead. A line that needs two scratch registers is refused until you name the second one with `via`. The address then uses the `via` register, and the work uses `r11`.

### fit

```
fit big, small
je { call exit(1) }          # it fit: skip
```

If the value does not fit, nothing is stored. A `je` or `jne` must come next. When every value would fit anyway, `fit` is an error and you use `mov`.

### Division

- `b` itself does not change. Use `_` for an answer you do not want.
- The quotient is cut toward zero, and the remainder keeps the sign of `b`.
- The quotient has `b`’s type. The remainder has the smaller of the two types.
- `rax` and `rdx` are destroyed, unless they are where the answers go. So is `r11` when it is needed.
- Dividing by 0 stops the program. So does the lowest `i32` or `i64` divided by -1. In `i8` and `i16` that one wraps instead.

### Shifts

A constant count must be smaller than the type. A variable count goes through `rcx`, which is destroyed unless the count is already there. The processor uses only the low 5 bits of the count, or 6 for 64-bit values.

## 7. Jumps and blocks

| Jumps | Use after |
| --- | --- |
| `jl` `jle` `jg` `jge` | Signed values |
| `jb` `jbe` `ja` `jae` | Unsigned values and pointers |
| `je` `jne` | Anything |
| `jz` `jnz` | The same two, for use after `test` |
| `jo` `jno` | Signed `add` `sub` `neg` `inc` `dec` `imul` |

The wrong kind for the type is an error. So is a jump whose flags were destroyed on any path that reaches it.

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

### if

`if` joins two or more tests with `&&` and `||`, and runs its block when the whole test is **true**. It may have an `else`. Tests use `=` `!=` `<` `<=` `>` `>=`. Mixing `&&` with `||` needs parentheses. One test alone is an error: use `cmp` and a jump.

## 8. Functions

```
functions
    NAME(REG arg: TYPE, REG arg: TYPE)
        returns REG name: TYPE
        uses    variables it reads
        changes registers and variables it changes
```

| Line | Rule |
| --- | --- |
| Arguments | Any registers except `rsp`, each a different one |
| `returns` | One result. With a name, fill it and use a bare `return`. Without one, use `return VALUE` on every way out |
| `returns never` | The function ends the program. No path may reach its closing brace |
| `uses` | Variables it reads, including through functions it calls |
| `changes` | Registers and variables it changes, including through functions it calls |

- Do not list the result register under `changes`.
- A register that holds its starting value again at every exit need not be listed.
- Listing something that is never touched gives a warning.
- `start` takes nothing, an `i64` (the count), or an `i64` and a `**u8` (the count and the list). It has no other lines, and it must end the program on every path.

### Calling

- `mov f(a, b), place` keeps the result. `call f(a, b)` throws it away.
- All arguments are read before any argument register is written, so `f(b, a)` is safe.
- Calls do not nest.
- An argument can be a number, a variable, a string, a text name or an array, which is passed as its address.
- In a system call declaration, `len: i64 = buf.len` lets the caller leave the length out for a string or text name.

## 9. Registers and the stack

```
function f {
    regs  r12 left : i64
          rax sent : i64
    stack keep   : i64
          digits : u8[24]
```

Both go at the top of the function, before any code, in either order.

**Every register starts out empty.** Reading one before it has a value is an error. Reading one after something destroyed it is also an error. The check follows every path, and goes round loops until nothing changes.

**One register can have two names.** Writing one name destroys the value under the other.

**Numbers and pointers on the stack** are checked the same way. Arrays and structs are not. Once you take the address of a stack number into a pointer without `reads`, it counts as having a value; into a `reads` pointer, it must already have one.

### preserve and restore

| Form | Does |
| --- | --- |
| `preserve rcx, rdx { ... }` | Saves, and restores on every way out |
| `preserve rcx, rdx` | Saves now |
| `preserve` | Saves every register this function names |
| `restore` | Restores everything the last `preserve` saved |
| `restore rcx` | Restores just that one |
| `restore except rax` | Restores all but that one |

- `restore` never uses the copy that belongs to a block.
- Restoring over a function’s result that nothing has read yet is an error, when the result was stored after the copy was made and every path to the restore loses it.

## 10. Pointers and addresses

- A name means the value. `lea` gives the address.
- `p[0]` is what `p` points to. There is no `*p`.
- Indexes count items. `add` and `sub` on a pointer count bytes. A constant that is not a whole number of items gives a warning.
- `lea p + n*8, q` is plain byte arithmetic. The factor is 1, 2, 4 or 8.
- 0 is the only number a pointer can hold or be compared with.
- Each place can have one variable index and one pointer loaded from memory. Split longer ones into two lines.
- Writing through a `reads` pointer is an error. So is copying it to a pointer without `reads`.
- Taking a variable’s address counts as changing it, unless it goes into a `reads` pointer.
- A pointer to the function’s own stack cannot be returned, or stored where it would outlive the function.

## 11. Raw assembly

```
asm reads rdi returns rax changes rcx {
    popcntq %rdi, %rax
}
```

The lines inside are plain GAS. The clauses come in the order `reads`, `returns`, `uses`, `changes`, and each is optional. JP10 trusts what they say. The `returns` register needs exactly one name in `regs`, and that name then holds the value.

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

- `mov print(...), status` gives 0, or a negative error number if the line could not be written.
- Both destroy `rax` `rcx` `rdx` `rsi` `rdi` and `r8`-`r11`.
- A line longer than 4,096 bytes is written in pieces.

### Building a line in steps

`print` is made of these, and you can call them yourself. Each adds to the line without writing it, until `print_end` or the next `print`.

| Function | Adds |
| --- | --- |
| `print_text(s)` | Text |
| `print_i64(n)`, `print_u64(n)` | A number |
| `print_i64_width(n, cols)`, `print_u64_width(n, cols)` | A number lined up to the right |
| `print_hex(n)` | A `u64` in hexadecimal |
| `print_char(c)` | The low byte of a `u64` |
| `print_end()` | Nothing: it writes the line, and gives 0 or the first error |

Each has an `eprint_` twin. Use these inside a loop, where `print` would make a system call every time round.

## 13. Text: use strings

Text here means bytes ending with a zero byte.

| Function | Result |
| --- | --- |
| `str_length(s)` | `i64`: the length |
| `str_compare(a, b)` | `i32`: -1, 0 or 1 |
| `str_copy(from, to, size)` | `i64`: the bytes copied, or -1 if it did not all fit. Never writes past `size` bytes, and always ends the text |
| `str_find(s, c)` | `i64`: the position from 0, or -1 |
| `str_to_i64(s, out)` | `i32`: 0 worked, -1 not a number, -2 too big. `out` is a `*i64` |
| `str_to_u64(s, out)` | The same, with a `*u64` |

Text to number allows a `-` for `i64`, then digits only. If it fails, `out` is left alone. All of these destroy `rcx` `rdx` `rsi` `rdi` and `r8`-`r11`.

## 14. System calls

| Call | Result |
| --- | --- |
| `read(fd, buf, count)` | `i64`: bytes read, 0 at the end |
| `write(fd, buf, len)` | `i64`: bytes written |
| `open(path, flags)` | `i32`: a file number |
| `close(fd)`, `dup(fd)` | `i32` |
| `getpid()`, `getppid()` | `i32` |
| `getuid()` | `u32` |
| `exit(status)` | Never returns |

Failure is a negative error number. Each one destroys `rax`, `rcx` and `r11`, plus the argument registers it loads. The flags for `open` are `O_RDONLY`, `O_WRONLY` and `O_RDWR`.

They are declared in `lib/syscalls.j10`. To add one, add its declaration there.

## 15. Writing a library

A library is a file in `lib` that starts with `library NAME` instead of `program NAME`. Functions marked `public` can be called by programs. Everything else in it is private, so its names never clash with a program’s.

For now, a library cannot use another library. Stage 7 adds that, and the program will have to name every one.

## 16. Commands

| Command | Does |
| --- | --- |
| `jp10 build FILE` | Makes the program beside the source, without the `.j10` |
| `jp10 build --check FILE` | Adds tests that stop the program, name the line, and exit with status 101 |
| `jp10 run FILE ARGS...` | Builds, runs, and passes on the exit status |
| `jp10 asm FILE` | Shows each of the program’s lines with its assembly |
| `jp10 check FILE` | Reports mistakes without building |

`--check` also works with `run` and `asm`. It tests variable indexes into arrays of known length, signed overflow you do not test yourself, shift counts, and division.

## 17. Limits and weak spots

- A function can have 64 numbers and pointers on its stack. Arrays do not count.
- One array or struct can be up to 1 GiB, and so can `data` and `buffers` together.
- An index through a plain pointer is never checked, because a pointer does not know its length.
- The translator trusts declarations of system calls and `asm` blocks.
- It cannot follow a stack pointer that leaves through `as`, an `asm` block, or a function that keeps it.

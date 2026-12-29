# JP10: project map

Dec 16, 2026 · Ted

**Using this file.** This is the design JP10 is built from. Chapter 2 holds the settled decisions, and chapter 11 gives the order to build in. Build one stage at a time. Where this file and the code disagree, or something is missing, ask Ted; do not guess or change the language.

## 1. Goal and core rule

JP10 is assembly language with its worst habits fixed, for writing Linux programs. You write real instructions, without the labels, bookkeeping and silent mistakes. It is built for one person’s work on x86-64 Linux. Others are welcome to use it, but portability never shapes a decision.

**The core rule**

> A statement only touches registers you named, or ones its published contract lists. Reading a value that a contract destroyed is an error.

Every feature has to pass that rule. JP10 has one published scratch register, `r11`, for steps the processor cannot do in one instruction (chapter 4). A statement that would need a second one is refused, with a message saying why.

**Out of scope**

- Other processors or operating systems
- An optimizer, or automatic choice of registers
- Classes, garbage collection, exceptions
- A package manager or a large standard library
- Whole formulas on one line, such as `total = a*b + c*d`. A formula worth reusing becomes a function in a library

Our framework is open to changes, what it is not open to is being changed. The core purpose is to allow a person who wants to learn assembly, or who already knows it to use the language to have less errors when they compile and allow them to see the inner working of the cpu and kernel. The leverages are because they naturally pop up as potential from the framework so those that fit we will fit those that don't get dropped. Leverages are not a check list.

## 2. Decisions

**Settled**

**The project**

- The language is JP10, the command is `jp10`, and source files end in `.j10`
- It is its own project, separate from nasmkit
- The translator outputs GAS in AT&T format. Since 2.0 it is written in JP10 (`self/check.j10`); the one in C, `jp10-seed`, builds it, and the gate compares the two
- Lite XL and the debugger work with it
- It covers plain terminal, SDL (graphics, input and sound) and GTK programs. ncurses is not supported: `term` does what full-screen programs need
- Calling C is there to reach what already exists. A library that programs use often is written in JP10 in time, and when a JP10 library replaces a C one, the C one becomes its test
- **The promise** (Ted, Dec 25, 2026, for 2.0): code that is written keeps building and behaves the same with every later version. A change that affects existing code is in the release notes; `jp10 upgrade` finds every place it touches, fixes the mechanical ones, and points to the line where judgement is needed. Such changes come only for a new reserved word, a bug in the translator that let wrong code through, or security (chapter 11). `asm` blocks are the one exception: deprecated from 2.0 on, and neither they nor their removal are covered (Ted, Dec 27, 2026). `jp10 --version` says which version it is
- Something belongs in the core language only if a library could not do it. A feature goes in when a real program needed it, not before

**How it reads**

- Real instruction names, source first as in AT&T format: `mov from, to`
- A function’s result is moved like any other value: `mov count(buf, n), left`. Use `call` when there is no result to keep
- Blocks use braces `{ }`, and comments start with `#`
- A jump at the top of a block skips it; a jump at the bottom repeats it
- `loop` must be followed by `{ }`, and the translator makes the labels
- `if` runs its block when its test is true; a jump before a block skips it when the jump is taken. The two are opposites. `if` may have one test, or several joined with `&&` or `||` (stage 8)
- Memory to memory just works: `mov x, y` copies `x` to `y`, checks both types, and uses `r11` to do it
- Conversions use `as`: `mov q as *Item, p`
- Adding to a pointer adds plain bytes: `add sizeof(Item), p`
- A large value never goes into a smaller place unless `fit` has checked it. `as` cannot override this
- The translator explains problems and stops. It never changes your code
- Made-up instruction names are kept to a minimum. So far there is one: `fit`. Real instruction names do only what the processor does
- Any list of registers may use ranges of numbered registers: `r8-r11`, `xmm0-xmm15` (stage 8)
- All declarations stay at the top of the file, in the fixed section order, each section once. Code never mixes with declarations. This is for clear, clean source, and the editor makes up for the scrolling (chapter 7). A function's own `regs` and `stack` stay at the top of that function, before its first line of code

**Data and registers**

- A number type is a letter and a size: `i` signed, `u` unsigned, `f` decimal. If every value fits, it just works; if not, use `fit`
- Programs have separate sections, and every variable is declared with its size
- Short strings can be written right in the code; reusable ones go in the read-only `text` section
- Every register that holds a value is declared with a name and a type, register first: `r12 left : i64`. No exceptions, `rax` included
- Only registers you named, or ones a contract lists, are touched
- Every function is declared once, in the `functions` section: what it takes, returns, uses and changes. You write it, and the translator checks it
- A program split over several files is a program and its own libraries, found by `use` in the program's folder. There is no second way to bring in a file (stage 7)
- Registers are saved only when you say so, with `preserve` and `restore`, as a pair or as a block
- Linux system calls are part of the language. `ask` makes one, and each function lists those it makes (2.0)
- Memory is only requested where you can see the call
- Division names both answers: `idiv 5, total -> answer, left_over`
- Printing and strings are libraries written in JP10, ready before `wc` in stage 5
- Overflow is tested with the real jumps `jo` and `jno`, and `--check` tests signed arithmetic for you
- A register can have two names, but writing one name destroys the other
- A declaration marks a pointer it only reads through with `reads`
- Decimal arithmetic uses the real instruction names, such as `addsd`. Decimals live in the `xmm` registers, and `xmm15` is the published scratch register for decimals, as `r11` is for whole numbers
- In a `term` program, Ctrl+C arrives as an ordinary key
- An array in `data` may take its starting values in braces (stage 7), and so may a struct, which names its fields (2.0)
- A library function that gives a pointer gives 0 when it fails; every other function that can fail gives a negative number

**The one exception to "a large value never goes into a smaller place unless `fit` has checked it"** is `cvtsd2ss`, from `f64` to `f32`. It rounds to the nearest `f32`, and gives infinity when the value is too large, as the processor does. Rounding is what decimals do on every step anyway, an `f32` holds no exact count that could be lost, and `cvtsd2ss` is its own instruction that says what it does, not a `mov` (stage 8).

**Still open**

Library versions. This map assumes SDL2 and GTK 3, because nasmkit already works with both. SDL3 and GTK 4 can be added later as separate library files.

**Known weak areas**

- A pointer that runs past the end of its data is only caught in the heap, and only with `--check` (chapter 8).
- Taking the address of a stack number or pointer into a pointer without `reads` makes it count as holding a value from then on, because other code may fill it in. If nothing does, it holds junk.
- A pointer into a function's own stack is caught when it is returned or stored outside that stack, but not when it is hidden through `as` as a number, passed through an `asm` block, or kept by a function it was passed to.
- Arrays and structs on the stack are not tracked: reading an item before anything wrote it reads junk.
- Ctrl+C cannot stop a `term` program stuck in a loop that never reads keys. Use `kill` from another terminal.
- A crash or `kill` can leave the terminal in a bad state. Typing `reset` repairs it.
- A callback that C keeps and runs later, as GTK does with signal handlers, can change variables while some other C call runs. Only a function that hands a callback to C lists what it uses and changes (chapter 9), so such a later call is not covered.
- Heap guard mode (`--check`) gives at most 16,000 pieces in use a page of their own, because Linux limits how many mappings a program may have. While there are more, new small pieces share blocks, and it says so once: an overrun is then found when the piece is freed, not on its line (chapter 8).
- `reads` is a promise the translator cannot check for system calls, `asm` blocks and C libraries.
- An `asm` block can lose a `reads`, at any level: what it returns is taken at the type its register is named with. `asm` is trusted, as before.
- A pointer to a struct that has a `reads` field can be read with `as` as `*u8` or `*u64`, and then the field is a number that can be read back as a pointer without `reads`: the `reads` is lost in three lines. It stays allowed, because the heap and `sort_records` take records as bytes. (`as *u64` on a `*reads *u8` is refused: a list of reads pointers never becomes a list of numbers.)

## 3. Program layout and types

Each section of the source maps to one section of the finished program.

```
program count

const   BUFSIZE = 65536              # a number, no storage
struct  Item { id: u32, flags: u32 }
data    total : u64 = 0              # .data
buffers buf   : u8[BUFSIZE]          # .bss
text    usage = "usage: count FILE"  # .rodata, usage.len is known

functions                            # what each function does (chapter 5)
    start(r14 argc: i64, r15 argv: **u8)

code                                 # .text
function start {
    mov ask write(1, "Hello World\n"), _
    call exit(0)
}
```

**Sections** come in the order shown: `const`, `struct`, `data`, `buffers`, `text`, `functions`, `code`. Each one appears at most once. A section with several entries continues on the lines below without repeating its keyword:

```
text    usage = "usage: count FILE"
        hello = "hi\n"
```

**Program arguments** are the parameters of `start`. The translator loads the count and the list from the stack into the registers you name: an `i64` and a `**u8`, in any registers but `rsp`, with any names, as in `start(r14 argc: i64, r15 argv: **u8)`. `argv[i]` is a `*u8`. Leave them out if the program takes none, and write `start()`; a program may also take just the count, `start(r14 argc: i64)`. `start` never returns, so it has no `uses`, `changes` or `return`, and it may read and write any variable. No path may reach its closing `}`: every path must end in a call declared `returns never`, such as `exit` (chapter 5).

**A number type is one letter and a size in bits.** There are only three letters.

| Letter | Means | Sizes |
| --- | --- | --- |
| `i` | Whole number, signed | `i8` `i16` `i32` `i64` |
| `u` | Whole number, unsigned | `u8` `u16` `u32` `u64` |
| `f` | Decimal, always signed | `f32` `f64` |

Most programs need only four: `i32` for ordinary numbers, `i64` for sizes and totals, `f64` for decimals, and `u8` for bytes. The others are there when you want them, or when a library or file needs an exact size.

| Size | `i` holds | `u` holds |
| --- | --- | --- |
| 8 | -128 to 127 | 0 to 255 |
| 16 | -32,768 to 32,767 | 0 to 65,535 |
| 32 | About ±2.1 billion | 0 to about 4.3 billion |
| 64 | About ±9.2 quintillion | 0 to about 18.4 quintillion |

`f32` keeps about 7 digits and `f64` about 15. Both live in `xmm` registers, and only there: an `xmm` register holds only `f32` and `f64`.

**Decimal constants** (stage 8) are written with a point: `0.5`, `3.0`, `1.5e-9`, `-2.0`. There is no `.5`, `5.` or hex form. A whole number such as `0` where a decimal goes is an error: write `0.0`. The translator rounds the text exactly once, to the type it goes into, so `0.1` in an `f32` is the nearest `f32`. They may be in `const`, as starting values in `data` (arrays in braces too) and as operands. Sums of decimal constants wait until a program needs them.

**Built from those**

| Kind | Example | Notes |
| --- | --- | --- |
| Pointer | `*Item`, `*u8`, `**u8` | 8 bytes; knows what it points to |
| Array | `u8[64]` | Fixed size, in `data`, `buffers` or a struct |
| Struct | `Item` | Fields stay in the order written |

**Type rules**

- **If every possible value fits, it just works. If not, use `fit`.** A `u8` always fits in an `i32`, so that is automatic. An `i32` may not fit in a `u8` or a `u32`, so that needs `fit`.
- A constant that is out of range is an error: 255 does not go into an `i8`, and the message says what does.
- Comparing follows the same rule: the smaller range is extended to the larger. `i64` against `u64` is refused, because neither holds the other.
- `as` never changes the size. It only says to read the same bits another way, such as one pointer type as another, or a `u32` as an `i32`.
- Struct padding is never added silently. A misaligned field gives a warning, and you add the padding.

**Structs** are written on one line, as above, or with their fields on several lines between the braces. A field is a number, a pointer, an array or another struct. Padding is an ordinary field you add, such as `_pad: u8[3]`.

- Each field is aligned to its own size. An array is aligned like its item, a struct like its largest field, and a pointer to 8.
- A field that is not aligned gives a warning, and so does a struct whose size is not a multiple of its alignment: the padding C adds at the end. A struct with no warning has the same layout as in C.

**Arrays** have one dimension: `u8[64]`, `Item[COUNT]`. Depth comes from arrays of structs and structs holding arrays.

- The length applies to everything written before it: `*u8[4]` is an array of four pointers. A pointer to a whole array is not supported; point to the item type, or to a struct that holds the array.
- Named variables live at fixed low addresses, below 2 GiB. So an array or struct may be at most 1 GiB, and `data` and `buffers` together may be at most 1 GiB too. Anything larger is an error.

- An array passed where a pointer to its item type is expected gives its address, as in `ask read(fd, buf, BUFSIZE)`. `lea buf, at` with `buf : u8[N]` gives a `*u8`.

**Variables in `data`** hold numbers, pointers, and arrays and structs of them; a pointer starts as `0`, but a `reads *u8` may start as a string or a name from `text` (2.0). What starts as zero goes in `buffers`, where everything starts as zero, or on a function's `stack`.

**An array in `data`** gives its starting values in braces, one for each item (stage 7):

```
const   COUNT = 4
data    primes : i32[5]          = { 2, 3, 5, 7, 11 }
        fruit  : reads *u8[COUNT] = { "Apple", "Banana", "Cherry", grape }
text    grape  = "Grape"
```

- A value is a number, a constant or a sum of constants, as for any starting value; or, in an array of `reads *u8`, a string or a name from `text`, whose address is stored.
- The count must match the length: too few or too many values is an error that gives both numbers.
- An array of strings and text names is an array of `reads` pointers: its type must say `reads *u8`, because a string cannot be changed.
- **`reads` in more places (1.1).** A `data` variable (starting at 0), a `stack` entry and a struct field may be a `reads` pointer, so a function or a struct can keep a path it only reads. Every rule stays: nothing is written through it, and it is never copied into a pointer without `reads`.
- **A list of `reads` pointers is a `*reads *u8` (1.1).** The address of anything that holds `reads` pointers (an array in `data`, a stack entry, a data variable, a struct field) is a pointer to `reads` pointers, written `*reads *u8`: its items may be moved and replaced, but what they point to cannot be changed through it. A `**u8` does not hold it. `as` may add this inner `reads` (`p as *reads *u8` for a `**u8`) but never take it away, at any level, and never read such a pointer as a number. Adding it has a hole: the list's owner still has a `**u8`, so the one who writes `as` promises that nothing stores a read-only text into the list. The sort library is the one place that does, to share one routine between `sort_text` and `sort_text_reads`.
- **A bug fix that can stop a program from building (1.1).** Until 1.0.1, `lea names, list` with `list : **u8`, and passing `names` to a parameter `**u8`, were taken: the inner `reads` was lost, and writing through `list[0]` changed read-only text and crashed. Both are refused now, with a message that says to declare `list` as `*reads *u8`. This was never safe, so it is fixed even though it refuses programs that built before; it is listed in the notes for the version. No library, test or docs example relied on it.
- Structs, and arrays of structs, have starting values since 2.0: see "A struct in `data`" below. An array of other pointers can only start as zeros: use `buffers`.
- The values may run over several lines after the `{`; each line still ends in a comma or the `}`.

**Pointers.** There is no `*p`: write `p[0]`, `p[i]` or `p.field`, which work through a pointer in a register or in memory.

- `0` is the only constant a pointer can hold or be compared with. Pointers compare with each other and with `0`, using the unsigned jumps.
- Subtracting one pointer from another is refused for now.
- `as` can read a pointer as a `u64` or `i64`, and a 64-bit number as a pointer.

**`as`** may follow any source: an operand, an argument, a returned value or a call's result: `mov q as *Item, p`. The sizes must be the same. `as` cannot drop `reads`: a `reads` pointer read as another pointer type is still `reads`.

**`sizeof`** takes any type: a number, a pointer, an array or a struct. It does not take a variable.

**A struct in `data`** gives its starting values in braces, each after its field's name (2.0; the paper is `docs/papers/struct-values.md`):

```
struct  Option { name: reads *u8, kind: u32, most: i32 }
data    options : Option[2] = { { name = "size", most = 100 }, { } }
```

- `=` and not `:`, as in the rest of `data`. The fields come in any order, each at most once, and one left out is zero. An array still needs all its items.
- A word before a `=` in braces is a field's name, whatever the type is, and no word became a keyword: every program that built before builds the same.
- The values go into the program in the order of the struct, a line for each field, and `.zero` for one left out. `jp10` adds no padding, as everywhere.
- `jp10 names` looks in the braces, of arrays too, and `jp10 users` does not take a field before a `=` for a use.

**`offsetof(STRUCT, field)`** (1.1) is where a field starts in a struct, in bytes: a constant, like `sizeof`, so it goes in sums and anywhere a number goes. It takes a struct written with its fields and the name of one of them; a struct with no braces (only C knows its fields), any other type, or a field the struct does not have, is an error. `offsetof` is a word JP10 keeps for itself. `dupes` showed the need: its 13 sort keys each went through `as reads *u8`, which hides the field's type.

**Numbers** are written in decimal or in hex: `0xFF` or `0XFF`, with hex digits in either case. There is no binary form.

**Character constants** such as `'\n'` are numbers and fit any integer type. Each holds one plain ASCII character or one of the seven escapes strings use. `''`, `'ab'` and `'é'` are errors.

**Constants** can be worked out from others, as in `100 * sizeof(Item)`. The translator does the sum, so the program only sees the answer.

- `const LAST = 100` has no type. A constant acts exactly like the number written, and is checked wherever it is used.
- Its value is a number, a character constant or another constant, with an optional minus sign, or a sum of them.
- Sums use `+`, `-`, `*` and `/` with parentheses, in the usual order. `/` cuts toward zero, and dividing by 0 is an error, as is a result beyond 64 bits. They may use constants, character constants, `.len`, `sizeof` and `offsetof`.
- A constant, or a sum of constants, can go anywhere a number can: in instructions, as a starting value in `data`, as an array length and as a call argument.

**Variables in `data`** always have a starting value: `total : i64 = 0`. Space without one goes in `buffers`. Each variable is aligned to its own size.

**Names.** Constants, variables, text entries and functions share one set of names, and no name may hide another.

- System call names are not in that set: they are a set of their own, which only `ask` and `asks` look in (2.0). A variable or a function may be called `write` or `connect`; `call connect(...)` is the function, and `ask connect(...)` the kernel.
- Names in a function's `regs` belong to that function, so two functions can use the same one. They still cannot hide a `const`, `data` or `text` name.
- Names of parameters and named results belong to their function, like names in `regs`. None of these can match a `const`, `data` or `text` name, or the name of a function.
- The one name a function cannot have is `exit`, as `call exit(...)` ends the program, in every one.
- `ask` and `asks` are not kept words: `ask` is the statement in front of a name and a `(`, `asks` the line in front of a name in a contract.
- Keywords, instruction names, jump names and register names cannot be used as names, and neither can `_`.
- A library's private names are not in this set (chapter 5); its public names are.

**Strings**

- Every string is stored with a zero byte after it, which `usage.len` does not count. Linux and C need that byte: without it, opening a named file fails.
- Escapes are `\n`, `\t`, `\r`, `\0`, `\\`, `\"` and `\'`. Any other backslash is an error, and so is a line break inside a string.
- Bytes outside plain ASCII, such as UTF-8 letters, are stored as they are. Outside strings and comments they are an error.
- Where a function takes a text pointer followed by its length, one string fills both: `ask write(1, "Hello\n")`. The function’s declaration marks the pair, with `= buf.len` on the length (chapter 5).
- If the length is left out, it comes from a quoted string or a name in the `text` section. If it is written, what was written is used: `ask write(1, usage, 5)`. Leaving it out for anything else is an error.
- Taking the address of a name in `text`, with `lea` or by passing it, gives a `reads *u8`. Putting it in a pointer without `reads` is an error: `lea usage, p` needs `p : reads *u8`.

## 4. Instructions, jumps and loops

JP10 uses the real instruction names in AT&T order, source first: `mov from, to`. The output, raw `asm` blocks and gdb’s own display all read the same way. Most lines become exactly one instruction. In these examples `p` is in `rdi`, `n` (a `u64`) in `rsi`, `r` (an `i64`) in `rax`, and `flags` (a `u32`) is at offset 4.

| You write | It becomes |
| --- | --- |
| `mov 0, r` | `movl $0, %eax` |
| `mov p.flags, r` | `movl 4(%rdi), %eax` |
| `mov argv[n], r` | `movq (%r15,%rsi,8), %rax`, with `argv` in `r15` |
| `add 1, r` | `addq $1, %rax` |
| `lea p + n*8, r` | `leaq (%rdi,%rsi,8), %rax` |
| `cmp 0, n` | `cmpq $0, %rsi` |
| `test 1, p.flags` | `testl $1, 4(%rdi)` |
| `mov x, y` | With both in memory, two `mov`s: `x` to `r11`, then `r11` to `y` |
| `mov ask read(…), left` | Load the arguments, make the call, then move `rax` to `left` |

**Constants into 64-bit registers.** A constant from 0 to 4294967295 moved into a 64-bit register is written as `movl` to its 32-bit half, because that clears the top half too. That is why `mov 0, r` becomes `movl $0, %eax` while `add 1, r` becomes `addq $1, %rax`, and why `mov p.flags, r` is a `movl`. A negative constant down to -2147483648 uses `movq`, and anything larger `movabsq`.

**Variables in the output** are written relative to the instruction pointer: `total(%rip)`.

**Reading `cmp` and `sub`.** Both work on the second value. `cmp 0, n` then `jg` jumps if **n** is greater than 0. `sub a, b` takes `a` away from `b`.

**Instructions in version 1:** `mov`, `lea`, `add`, `sub`, `inc`, `dec`, `neg`, `and`, `or`, `xor`, `not`, `shl`, `shr`, `sar`, `imul`, `div`, `idiv`, `cmp`, `test`. After 1.0.1: `rol` and `ror` (see "Shifting by a variable" below).

JP10 adds one of its own: `fit`, for storing a value in a smaller place safely, and from stage 8 for turning a decimal into a whole number.

`imul` is used for signed and unsigned alike, because the part that is kept is the same. The processor’s separate `mul` is left out.

### Memory to memory

The processor cannot use two memory operands in one instruction, so JP10 does it in two, through `r11`. This works for `mov`, `add`, `sub`, `cmp`, `test`, `and`, `or` and `xor`, with the same rules for all of them.

```
data    fromInt : i32 = 5
        toInt   : i32 = 0
        big     : i64 = 0

mov fromInt, toInt           # movl fromInt(%rip), %r11d ; movl %r11d, toInt(%rip)
add fromInt, toInt           # movl fromInt(%rip), %r11d ; addl %r11d, toInt(%rip)
mov fromInt, big             # the sign is extended to 64 bits
mov big, toInt               # error: toInt is too small. Use fit
mov fromInt, toInt via rax   # use rax instead of r11
```

| From and to | Result |
| --- | --- |
| Same type | Copied |
| Every value fits: `i32` to `i64`, `u8` to `i32` | Extended automatically |
| Some values do not fit: `i64` to `i32`, `i32` to `u32` | Refused. Use `fit` |
| Same size, read another way: `u32` to `i32` | Allowed with `as` (stage 4; until then, use `fit`) |
| Whole number to decimal, or back | Refused: whole to decimal is `cvtsi2sd`; decimal to whole is `fit`, which checks it (stage 8) |
| Whole struct or array | Refused: copy the fields, or use a loop |

**Mixed sizes use the same scratch register.** When a small value meets a large one, the small one is extended in `r11` first. This is also true when one of them is already in a register.

| You write | What happens |
| --- | --- |
| `add small, big` | `small` is extended in `r11`, then added to `big` |
| `cmp small, big` | `small` is extended in `r11`, then compared |
| `cmp big, small` | The same: nothing is stored, so either order is safe |
| `add big, small` | Refused: the answer would have to go into `small` |

The scratch is used only when the answer is sure to be right. The variables themselves never change size.

- `mov` into a register extends straight into it, in one instruction: `movslq fromInt(%rip), %r12`. `mov` uses `r11` only when the destination is in memory.
- `add`, `sub`, `cmp`, `test`, `and`, `or`, `xor` and `imul` extend in `r11` as the table says, even when both values are in registers.
- A signed source is sign-extended and an unsigned one zero-extended. Two types work together only if one holds every value of the other: `i32` with `u32` is refused, and `u8` with `i16` works.
- After a compare, the larger type decides between signed and unsigned jumps.

**Why `r11`.** This is the published contract for every memory-to-memory instruction, so the core rule still holds. Every system call already destroys `r11`, so it is a poor place to keep a value anyway. The function’s `changes` line must list it, and using it while it holds something you still need is an error.

### Large to small: fit

No instruction writes a large value into a smaller place. The only way to make a value smaller is `fit`, which checks the value first.

```
fit big, toInt
je { call exit(1) }          # it fitted: skip the error
```

- If the value fits, it is stored and `je` is taken.
- If it does not fit, **nothing is written** and `jne` is taken.
- A `je` or `jne` must follow, so the failure cannot be ignored. Leaving it out is an error.
- A constant that is too big, such as `mov 300, oneByte`, is caught by the translator.

From i64 to i32 it becomes four instructions, plus the jump you write. Other sizes are similar, and all use only `r11`:

```
movslq big(%rip), %r11       # the low half, sign extended
cmpq   %r11, big(%rip)       # still the same number?
jne    skip
movl   %r11d, toInt(%rip)
```

- `fit` works for every pair where not every value fits, including a sign change such as `i32` to `u32`. If every value fits, `fit` is an error: use `mov`. A constant source is an error too, and so is a decimal as the destination of a whole number (from 2.0 on): that is `cvtsi2sd` or `cvtsi2ss`.
- From a decimal (stage 8), `fit` drops the fraction first, toward zero; see "Decimal arithmetic" below.
- Only `je` or `jne` may follow, not `jz` or `jnz`.
- From one signed type to a smaller one, the check sign-extends and compares, as shown above. From an unsigned type to a smaller unsigned one, it zero-extends and compares.
- Where the sign changes, the check shifts a copy in `r11` instead. From an unsigned type to a signed type of the same size or smaller, the shift is by the destination's bits less 1. From a signed type to an unsigned one, it is by the destination's bits, or by the source's bits less 1 if that is smaller. A compare would wrongly accept values such as `u16` 65408 into `i8`. Then the value is loaded again and stored.

**To cut a number down on purpose,** for example to keep only the low byte, say so with `and 0xFF, x` first. After that, `fit` into a `u8` always succeeds.

### Jumps and blocks

The jump is taken when its condition is true. **At the top it goes past the block. At the bottom it goes back to the start.** The jump you write is the jump you get.

| You write | What it does |
| --- | --- |
| `jg { … }` | May skip the block; runs it at most once |
| `jg { … } else { … }` | The jump goes to the `else` block |
| `loop { … }` | Repeats until something leaves it |
| `loop { … } jg` | Runs once, then repeats while greater |
| `jle loop { … } jg` | May skip it entirely, otherwise repeats |

```
functions
    count_done(rdi p: *Item, rsi n: u64)
        returns rax found: u64
        changes rdi, rsi

code
function count_done {
    mov 0, found
    cmp 0, n
    je loop {                # nothing to count: skip the loop
        test 1, p.flags
        jz { add 1, found }  # bit not set: skip the add
        add sizeof(Item), p
        sub 1, n
    } jne                    # more items: go back
}
```

**`loop` is a keyword and must be followed by `{ }`.** The translator makes the labels, numbering them in each function: `.Lcount_done_loop1`, `.Lcount_done_loop2`. You never write or see a label, except in the output of `jp10 asm`.

Every generated label starts with `.L`, so it can never match a name of yours, and it stays out of the symbol table:

| Label | Marks |
| --- | --- |
| `.Lstart_loop1`, `.Lstart_loop1_end` | The first line of a loop, and the line after it |
| `.Lstart_skip1` | The line after a block that a jump skips |
| `.Lstart_else1` | An `else` block |
| `.Lstart_if1_then`, `.Lstart_if1_else`, `.Lstart_if1_end` | The parts of an `if` |
| `.Lstart_if1_part1` | Inside the test of an `if`: the end of a group in parentheses |
| `.Lstart_fit1` | The line after `fit`, where it goes when the value does not fit |
| `.Ladd_tax_exit` | A function's one way out, where every `return` goes |

A loop name is only for `break` and `continue`; the labels are always numbered. It is unique within its function and cannot match a variable name.

**Leaving a loop**

- `break` leaves the nearest loop. `continue` goes back to its first line, even in `loop { … } jne`, where it skips the test at the bottom (unlike C's `do … while`).
- A jump can do either: `jle break`, `je continue`.
- To leave an outer loop, name it: `loop outer { … }`, then `je break outer`. `continue outer` works the same way.
- Any jump can be used in every form: `J { }`, `J { } else { }`, `J loop { } J2`, `J break` and `J continue`.
- Lines after `break`, `continue`, `trap` or a call declared `returns never`, in the same block, can never run. The translator gives a warning and still builds the program.

**`trap`** (2.0; the paper is `docs/papers/trap.md`) says that a case cannot happen, and stops the program there if it does, as in `je { trap }` after a `fit` that always fits. It is a statement, alone, and always one `ud2`, in every build: status 132 (`SIGILL`), and no message. The path ends at it, as after a call declared `returns never`, but nothing is ever concluded from it: the test before it is always written, and a value it tested is still any value of its type. `ud2` itself is refused outside `asm` blocks, with a message that says to use `trap`.

**The jumps** are `jl`, `jle`, `jg`, `jge`, `jb`, `jbe`, `ja`, `jae`, `je`, `jne`, `jz`, `jnz`, `jo` and `jno`. `jmp`, `js`, `jc` and the rest are not part of JP10: use `break` and `continue`. `jp` comes in stage 8.

**Signed or unsigned.** Use `jl`, `jle`, `jg`, `jge` for signed values, and `jb`, `jbe`, `ja`, `jae` for unsigned ones and pointers. `je` and `jne` suit both, and `jz` and `jnz` are the same two jumps under names that read better after `test`. The translator knows each type, so the wrong kind is an error.

**`if`** runs its block when its test is **true**. A jump before a block is the opposite: it skips the block when the jump is taken. `if` takes one test, or several joined with `&&` or `||` (one test from stage 8). Here `=` means equal and `!=` not equal.

```
if c = ' ' || c = 9 { mov 0, inword }
```

It compares with `=`, `!=`, `<`, `<=`, `>` and `>=`, can use parentheses, and can have an `else`. The types decide between signed and unsigned.

- `if n < 0 { … }` and `cmp 0, n` then `jge { … }` do the same thing: the `if` names when the block runs, the jump names when it is skipped.
- Mixing `&&` and `||` needs parentheses, so nobody has to remember which binds tighter.
- A constant may be on either side of a test, but two constants is an error. Sizes and signs follow the rules for `cmp`.
- The flags count as destroyed inside and after an `if`.
- `} else if TEST {` (2.0) is exactly `} else { if TEST {`, with one `}` at the end: the same assembly to the byte, on the same lines. It also follows a jump's block. Each counts as one level of nesting.
- One side of a test may be a call (2.0): `if f(a) = b` is `mov f(a), r` and `if r = b`, the same instructions, with `r` in the result's register. The call comes first, and the other side is read after it. Two calls in one test, a call with no comparison and calls in calls are errors (`docs/papers/call-in-test.md`).
- A chain of 5 or more branches that all compare one register with constants, by `=`, only to set one place to a constant, gets a warning that suggests a table. So does one written by hand with `else { if }`. Nothing else about chains is said (`docs/papers/else-if.md`).

**Flags** are tracked like a register. A jump must follow something that set them, with nothing in between that changes them.

| Instruction | Flags afterwards |
| --- | --- |
| `cmp`, `test`, `add`, `sub`, `and`, `or`, `xor`, `neg` | Set, ready for a jump |
| `fit` | Set for `je` and `jne` only |
| `inc`, `dec` | Set, but not for `jb`, `jbe`, `ja` or `jae` |
| `mov`, `lea`, `not`, `preserve`, `restore` | Left alone |
| `imul` | Set for `jo` and `jno` only |
| `div`, `idiv`, shifts, `rol` and `ror`, running a function | Destroyed: a jump after them is an error |
| Any line with a variable index into an odd-sized item | Destroyed first, because finding the item takes an `imul` |

The last row matters. Such a line between a `cmp` and its jump gave the wrong answer in a test, so the translator must refuse it.

- After `test`, `and`, `or` and `xor`, as after `cmp`, the operand types decide between signed and unsigned jumps.
- Where two paths meet, the flags stay usable only if every path arrives with flags set by the same instruction. Otherwise they count as destroyed.

### Overflow

A signed result that does not fit its type wraps around: the largest `i32` plus 1 becomes a large negative number. `jo` jumps if that happened, and `jno` jumps if it did not.

```
add price, total
jno { call exit(1) }         # it fit: skip the exit
```

- Both must follow a signed `add`, `sub`, `neg`, `inc`, `dec` or `imul`. Anywhere else they are an error.
- `jp10 build --check` tests every one of those instructions whose flags no `jo` or `jno` uses, even with lines between them that leave the flags alone; the flag tracking decides. An overflow stops the program and prints the file and line. The test does not change the flags.
- A normal build adds no test.
- Unsigned arithmetic is never tested, because code such as a hash wraps it on purpose.
- `imul` on `i8` is a special case. The processor does it in a larger size and reports no overflow, so `jo` is refused there and `--check` compares the result instead. The same goes for `u8`: an 8-bit `imul` is done in 32 bits and keeps the low byte, and afterwards the flags count as destroyed.

### Decimal arithmetic, stage 8

Decimals use the processor’s own instruction names, because these behave differently from `add` and `cmp`. Plain `mov` still copies a decimal to a place of the same type. Source first, as everywhere: `addsd x, total` adds `x` to `total`, and `divsd n, avg` divides `avg` by `n`.

| Job | `f64` | `f32` |
| --- | --- | --- |
| Arithmetic | `addsd`, `subsd`, `mulsd`, `divsd` | `addss`, `subss`, `mulss`, `divss` |
| Square root | `sqrtsd` | `sqrtss` |
| Compare | `ucomisd` | `ucomiss` |
| From a whole number | `cvtsi2sd` | `cvtsi2ss` |
| Between the two sizes | `cvtsd2ss` (to `f32`) | `cvtss2sd` (to `f64`) |
| To a whole number | `fit` | `fit` |

- **Registers.** `xmm0` to `xmm15` hold decimals, declared like any other: `regs xmm1 d : f64`, `f(xmm0 x: f64)`, `returns xmm0 r: f64`, `changes xmm2`. An `xmm` register holds only `f32` and `f64`, and those types live only there. `preserve` saves the low 8 bytes of an `xmm` register, all a decimal uses.
- **The scratch register.** The destination of decimal arithmetic must be a register on the processor, so with the destination in memory, as in `addsd x, mean` with `mean` in `data`, JP10 loads it into `xmm15`, works there and stores it: `xmm15` is the published scratch register for decimals. `via xmm3` names another. A plain `mov` of a decimal from memory to memory copies its bits through `r11`, as for whole numbers.
- **Constants** go in read-only memory, and an instruction reads them from there: `addsd 1.0, x`.
- **Mixing sizes** is refused: `f32` with `f64` in one instruction, or a decimal with a whole number. Convert first.
- **Changing sign:** `mulsd -1.0, x`. It is exact for every number: `+0` becomes `-0`, and an infinity changes sign. Not a number stays not a number.
- **`as`** reads the same bits as another type of the same size, as always: `x as u64` for an `f64`, `x as u32` for an `f32`. That is how to see the sign bit.
- **`cvtsi2sd`** takes any whole number type but `u64`. It needs no check: rounding is what it means. **`cvtsd2ss`** rounds too (chapter 2: the one exception).
- **Decimal to whole number: `fit x, n`.** It drops the fraction, stores the result only if it fits `n`, and a `je` or `jne` must follow, exactly as for whole numbers. Not a number never fits, and neither does infinity. `n` may be `i8` to `i64` or `u8` to `u32`; `u64` is refused until a program needs it. Writing `cvttsd2si` is an error that points to `fit`: real instruction names only do what the processor does, and its "integer indefinite" answer is easy to miss.
- Decimal arithmetic leaves the flags alone, so a jump needs a compare first. `cmp` on decimals is refused: use `ucomisd`.

**Not a number.** A decimal can be “not a number”, the result of 0 divided by 0. Comparing one makes `jb`, `jbe` and `je` jump as if true, and no `ja` or `jae` jumps.

- After `ucomisd` or `ucomiss`, `ja` and `jae` are always allowed. When either value is not a number, they do not jump, so the block after them runs.
- `jb`, `jbe`, `je` and `jne` are allowed only where every path arrives past a `jp` that was not taken: inside `jp { … }`, or after `jp break`, with no other flag change in between. Swapping the two values lets you use `ja` or `jae` instead.
- `jp` jumps when one of the values is not a number, and `jnp` when both are numbers. They are allowed only after a decimal compare.
- `jl`, `jle`, `jg`, `jge`, `jo` and `jno` are refused after a decimal compare.
- **`if` with decimals** works as in C: every relation is false when one side is not a number, except `!=`, which is true. Both sides must be the same decimal type.

`--check` adds no tests for decimals: infinity and not a number are values, not mistakes.

### Addresses

- **Indexing:** `argv[1]` and `at[n]` count items. Any item size works; sizes other than 1, 2, 4 and 8 use r11.
- **Pointer steps:** `add` on a pointer adds exactly the number written. A constant that is not a multiple of the item size gives a warning, which catches a forgotten `sizeof`.
- **An index of any integer type** works. One smaller than 64 bits is extended first, because the top half of its register may hold junk: a signed index is sign-extended and an unsigned one zero-extended, into `r11`, the way mixed sizes are. A 64-bit index already in a register needs no `r11`, unless the item size is odd.
- **One constant can go with a variable index** (stage 10): `ways[k - 1]`, `files[n + 2].size`, `row[x + WIDE]`. A number or a name from `const`, after the variable, added or taken away, and nothing else: no second variable, no second constant, no `*`, no constant first. It goes into the address itself (`small-1(,%rbx,1)`), so it takes no instruction and no register, and the variable keeps its value. The sum is worked out in 64 bits, after a smaller index is extended: with a `u8` of 0, `p[b - 1]` is the item before `p`. The constant is at most 1,073,741,823, and so are the bytes it stands for. `--check` tests the sum, and says it as written: `index 14 + 2 is outside buf, which has 16 items`.
- **`lea`** has two forms. `lea PLACE, dst` gives the address of any place: `lea buf, at`, `lea items[i].flags, p`. `lea p + n*S + K, dst`, with `S` being 1, 2, 4 or 8 and `+ K` optional, is plain byte arithmetic on a pointer and gives the same pointer type. `lea` into memory goes through `r11`.
- **At most one variable index, and one pointer loaded from memory, in each place.** To reach `a[i].b[j]`, make a pointer to `a[i]` first with `lea`.
- **Two scratch registers:** when the address needs one and the line's own work needs one, the address uses the `via` register and the line's own work uses `r11`.
- **A pointer into the function's own stack** may not be returned, and may not be stored in `data`, `buffers` or through a pointer. Storing it in a named variable or struct on the same function's stack is allowed. A copy left in a register is harmless: a register in `changes` counts as destroyed for the caller.

### Array limits

- A constant index past the end, such as `buf[70000]`, is always an error.
- A variable index is not checked in a normal build, because that would add code you did not write.
- `jp10 build --check` adds a test before each variable index into an array whose length is known: a named array, an array on the stack, or an array field, also one reached through a pointer. A bad one stops the program and prints the file, line and index. The test saves and restores the flags, so your jumps still work.
- An index through a plain pointer cannot be checked, because a pointer does not know its length.

### Refused, with the reason

- `mov x, y` in memory while `r11` holds a value you still need: name another register with `via`.
- `cmp left, 0`: a constant cannot come second. Write `cmp 0, left`.
- `jb` after comparing signed values: use `jl`.
- `test x, 1`: the constant comes first, as for `cmp`.
- A constant that does not fit the other value's type, masks included: `and 0xFFFFFFFF, x` with `x` an `i32` (write `-1`), or `cmp 300, small` with `small` a `u8`.
- `mov total, small` when `total` is the larger type: use `fit`.
- `lea x + x*4, y` with `x` a number: `lea` does no arithmetic on numbers, on purpose. It would hide an overflow, because `lea` never sets the flags. It was measured too: in a real loop turning text into a number, it was no faster than `imul`. Only something drastic reopens this. The message says why, and what to write instead: `x is a number, and lea only works on addresses`, then `It would hide an overflow.  Use imul, then jo to test for one.` (for an unsigned or 8-bit number just `Use imul.`, as `jo` cannot follow `imul` there), and still `For the address of x, write: lea x, p`. `lea` on pointers stays as it is.
- Not refused: shifting to multiply (`shl 2`, then `add`, for times 5) stays allowed, with no error and no warning. The docs recommend `imul`: it says what it means; `jo` can test it for overflow on `i32` and `i64`, and nothing can test a shift; and the shift is a trick from when multiplying was slow, which today saves a cycle at most, often nothing, so measure before using it. Shifts for working with bits are normal use.

### Other steps done through r11

These also have no single instruction. Each one uses `r11` and nothing else, under the same contract.

| You write | Why it needs help |
| --- | --- |
| `imul rate, total` | `imul` cannot store its result in memory |
| `lea buf, first` | `lea` cannot either |
| `mov 0x123456789AB, big` | A 64-bit constant cannot go straight to memory |
| `mov items[n].flags, r` | An index scales only by 1, 2, 4 or 8, and an `Item` can be any size |

**The limit is one scratch register.** If `r11` alone is enough, the line works. If it needs two, it is refused until you name the second with `via`. Examples are `mov x, items[n].flags` with `x` in memory and an odd-sized item, or `items[n]` when both `items` and `n` are in memory.

- On a line that needs one scratch register, `via` names the one to use instead of `r11`. On a line that needs two, they are `r11` and the `via` register.
- `via` on a line that needs no scratch register is an error, and so are `via rsp` and `via r11`.
- `imul` into memory needs only one: the source is loaded or extended into `r11` (a 64-bit constant too), `r11` is multiplied by the destination, and `r11` is stored. An 8-bit `imul` with both values in memory does need two, because each is extended first. JP10 never reads past an 8-bit variable to avoid that.

### Division

Dividing whole numbers gives two answers, so `idiv` names both:

```
idiv 5, total -> answer, left_over     # both: 17 / 5 gives 3 and 2
idiv 5, total -> answer                # quotient only
idiv 5, total -> _, left_over          # remainder only
```

- It divides `total` by 5, in the same order as `sub 5, total`. `total` itself does not change.
- The first place is always the quotient and the second is always the remainder. `_` means that answer is not wanted.
- The answer is cut toward zero, and the remainder keeps the sign of the number divided: -17 / 5 gives -3 and -2.
- Use `idiv` for signed types and `div` for unsigned ones. The wrong one is an error.
- It uses `rax` and `rdx`, plus `r11` for a constant, and all of them count as changed. The translator prepares `rdx`, which is the step people forget.
- Dividing by a constant 0 is an error. Dividing by a variable that is 0 stops the program, so test it first. So does dividing the lowest possible number by -1. The answers follow the same size rules as mov.
- Both values must be signed, or both unsigned. A constant takes the type of the other value. The division is done at the larger of the two sizes, and at least 32 bits, because the 8-bit form splits its answer between `al` and `ah`.
- The quotient has the type of the number divided. The remainder has the smaller of the two types, because it always fits in both. Each is then stored with the size rules of `mov`.
- For `i32` and `i64`, dividing the lowest number by -1 stops the program with the processor's error (SIGFPE, status 136), as does dividing by 0. For `i8` and `i16` the division is done in 32 bits, so it does not stop: the quotient wraps to -128 or -32768, and the remainder is 0. `--check` stops on all of these (chapter 6).
- A divisor in `rax` or `rdx` would be overwritten while `rdx` is prepared, so it is moved to `r11` first, like a constant, or to the register named with `via`. So is a divisor whose address uses `rax` or `rdx`: it is loaded into the scratch register before the number divided is loaded.
- The answers may go anywhere, also into `rax`, `rdx` and `r11`: the translator orders the stores so neither overwrites the other, swapping with `xchg` when the quotient goes to `rdx` and the remainder to `rax`. An answer whose address uses `rax`, `rdx` or the scratch register is an error, because the division has destroyed it. Two answers in the same place, `-> _, _`, and a missing `->` are errors.
- `_` is a reserved word: it only means "not wanted", after `->`.

**Shifting by a variable** needs the count in `cl`, so `shl n, x` counts `rcx` as changed. Shifting by a constant does not.

- `shr` and `sar` follow the type, like `div` and `idiv`: `sar` for signed types, `shr` for unsigned ones, and the wrong one is an error. `shl` works on both.
- A constant count runs from 0 to the size less 1.
- A variable count can be any integer type. Its low byte goes into `cl`, so `rcx` counts as changed unless the count is already in it.
- A variable count of the type's size or more follows the processor's rule: only the low 5 bits of the count are used, or the low 6 for a 64-bit value. So shifting a `u8` left by 20 gives 0, and shifting an `i64` by 65 shifts it by 1. In stage 4, `--check` will stop the program on such a count.

**Rotating (1.1, decided with Ted).** `rol n, x` and `ror n, x` turn `x` left or right: the bits that leave at one end come back at the other. The count follows the rules for `shl` in every way: a constant from 0 to the size less 1, a variable count in `cl` (so `rcx` counts as changed), the processor's rule for a variable count of the size or more (an 8- or 16-bit value then turns by what is left after the mask, modulo its size), and `--check` stops on such a count with `check: rotate count 40 is too large for a u32`. Both work on signed and unsigned types alike. Every flag counts as destroyed afterwards, as after a shift: the processor sets the carry, and the overflow only for a count of 1, which is too little to be worth a rule. `lib/hash.j10` turns XXH64's numbers with `rol`; it had two shifts and an `or` for each, and ran at half the speed in memory (8.85 against 17.12 GB/s).

## 5. Registers and contracts

Every function is declared once, in the `functions` section at the top of the program. The declaration says what goes in, what comes out, and everything it touches. System calls, library functions and raw assembly use the same form.

```
data    rate  : i64 = 8
        sales : i64 = 0

functions
    add_tax(rdi price: i64)
        returns rax result: i64
        uses    rate             # reads this variable
        changes rdi, sales       # changes this register and this variable

code
function add_tax {
    mov price, result
    imul rate, price
    add price, result
    add 1, sales
}
```

**Using it**

```
mov add_tax(cost), total         # keep the result
call exit(0)                     # no result to keep
```

- The result follows the same size rules as any `mov`.
- **`return f(x)`** (1.2) calls `f` and returns its result, the same as `mov f(x), r` and then `return r`. The result must fit the function's `returns`, as for `mov`; `return f(x) as T` reads it as `T`, as `mov f(x) as T, r` does. An `f` with no result, or one that never returns, is an error, and so is a function whose own result has a name, as for any `return VALUE`.
- Functions cannot be nested: `mov f(g(x)), y` is refused, and `return f(g(x))`, because the inner result would need a hidden place to wait.
- The body does not repeat the declaration. It is just `function add_tax { … }`, using the names declared above.
- Parameters may be in any register except `rsp`, each in a different one. The result may share a parameter's register; the two are then two names for one register.
- `call f()` on a function with a result throws the result away; its register still counts as changed. `mov f(), x` on a function with no result, or on one declared `returns never`, is an error. Calling `start` is an error.
- Your own functions may be declared `returns never`, such as one that prints a message and exits. They work like `start`: they may take parameters, no path may reach the closing `}`, and `return` is an error. They may read and write any register and variable, so they have no `uses` or `changes`, and a caller's lists ignore them, since nothing comes back.

**Arguments.** All arguments are read before any parameter register is written, so `f(b, a)` with `a` and `b` in each other's registers swaps them.

- Moves from one register to another come first. A circle of them is turned with `xchg`, which needs no extra register, and an argument that must be extended is extended in its new register afterwards. Then come loads from memory and constants, which read no registers. For a system call the number goes into `rax` last.
- **A circle that joins an `xmm` register and a whole-number register** (1.1), such as `g(x as u64, p[0])` for `g(rdi a: u64, xmm0 b: f64)` with `x` in `xmm0` and `p` in `rdi`, cannot be turned with `xchg`, which takes no `xmm` register. One value is carried through `r11` instead: copied there, and read from there. That call line then changes `r11`, so a value kept in `r11` is lost across it, and `r11` may not hold one of its arguments or be one of its parameters; each is an error that says so. 1.0 and 1.0.1 wrote an `xchg` that did not assemble.
- Loading a parameter register destroys any other name in it, unless the argument is that same name.
- **A call in a test** (2.0) follows the rules of `mov f(), r`. When `&&` or `||` may skip it, what it destroys and changes counts all the same, for the later tests, the block, the `else` and what follows. The other side may not be in a register the call destroys.
- After the call, a parameter register that the function does not list in `changes` still holds the argument. If the argument was the caller's own name in that register, the name stays good.
- Extending an argument in its own register counts as changing that register, when deciding whether it still holds its starting value.

**Notes** (2.0, `docs/papers/notes.md`). `jp10 notes FILE` lists eight kinds of things without a use: functions never called, functions of the program's own libraries that it does not reach, entries of `uses` never read and of `changes` never written, data never read, names in `regs` and `stack` never used, and `use` lines that can go. They are no mistakes and change nothing. The ones on `uses` and `changes` come from the same tests as the warnings, so the two cannot disagree. After `jp10 build` there is only their number.

**What each line means**

| Line | Lists |
| --- | --- |
| `returns` | The register and type of the result, with a name if you want one |
| `uses` | Variables in `data` and `buffers` that it only reads |
| `changes` | Registers and variables it may change, including through functions it runs |
| `asks` | The system calls it makes, including through functions it runs, but not through the libraries that come with JP10 (2.0) |

**System calls and raw assembly**

```
syscall 1 write(rdi fd: i32, rsi buf: reads *u8, rdx len: i64 = buf.len)
    returns rax i64
    changes rcx, r11

syscall 60 exit(rdi status: i32)
    returns never

asm reads rdi returns rax changes rcx {
    popcntq %rdi, %rax           # raw GAS
}
```

**`asm` blocks** (deprecated in 2.0, and outside the promise: chapter 11) list what they touch, in this order, each part optional: `reads` registers, `returns` one register, `uses` variables, `changes` registers and variables, and `asks` system calls (2.0). Then `{`, the raw GAS lines, and `}` alone on its line.

- The registers in `reads` must hold a value.
- After the block, the name `regs` gives the `returns` register holds a value. If that register has no name, or two, it is an error.
- The flags are destroyed. What the block changes counts toward the function's own `changes`.
- Comments are removed before GAS sees the lines: everything from `#` to the end of the line, except a `#` inside a `"..."` string or in a GAS character constant such as `$'#`, because a `#` line can mean something to GAS.

**Pointers that only read.** `reads` before a pointer type means the function never writes through it. Passing `buf` to `write` then counts as using `buf`, not changing it.

- Without `reads`, the pointer may change what it points to. Forgetting the mark causes a needless complaint, never a missed change.
- In your own functions, writing through a `reads` pointer is an error. So is copying it, or passing it on, to a pointer without the mark.
- For system calls, `asm` blocks and C libraries, the translator takes your word for it.
- Moving the pointer itself, as in `add sizeof(Item), p`, is allowed: it changes the register, not what it points to.
- Taking a variable's address counts as changing it, unless the address goes into a `reads` pointer, which counts as using it. So writing through a pointer made from a named variable is covered.

**Failure.** A function that gives back a pointer gives 0 when it fails, as `heap_alloc` does. Every other function that can fail says so with a negative result: negative means it failed, and the libraries give the system's error number, such as -12 for no memory. System calls already work this way, and so do the libraries. `str_compare`'s -1 is the one documented exception: it means "before", not failure.

**Naming a result.** A result can have a name, like `result` above, and is then used like any other variable. Without a name, the value comes from `return`, and reaching the end without one is an error.

- With an unnamed result, every way out is `return VALUE`, or `return f(x)`. The value follows the size rules of `mov`.
- With a named result, a bare `return` leaves early, and reaching `}` returns the result. `return VALUE` is an error: write `mov VALUE, result`, then `return`.
- With no result, a bare `return`, or reaching `}`.

**Plain register names** appear only where the register itself is the subject: declarations, `changes`, `preserve`, `restore`, `via` and `asm` blocks. Everywhere else you use the name you gave it. A register used with `via` counts as changed.

**Ranges** (stage 8). Any list of registers may name a range of numbered registers: `changes rax, rcx, r8-r11, xmm0-xmm15`, `preserve r12-r15`. A range runs from the first to the last, both included, and both ends must be `r8` to `r15`, or both `xmm0` to `xmm15`. `rax-rdx` is an error: those are not numbered.

**Declaring registers.** `regs` comes once, at the top of a function, before its first statement, with more entries on the lines below. It may name any register except `rsp`, and `xmm0` to `xmm15` for decimals (stage 8). Naming `r11` is allowed: a line that needs the scratch register destroys its value, and reading it after that is an error, as for any other register.

**Two names for one register.** `regs` may give a register more than one name. Writing through one name destroys the value under the others, and reading a destroyed one is an error. The names may have different types, and writing through an 8-bit name destroys the others too. A parameter or result name and a `regs` name may share a register in the same way.

```
regs  rax count : i64
      rax sent  : i64

mov 10, count
mov 0, sent                  # count is now destroyed
add 1, count                 # error: count was destroyed by sent, one line up
```

**You write the declaration, and the translator holds you to it.** If the code touches something that is not listed, it names it and stops. It never adds it for you. Something listed but never touched gives a warning. The result register is not listed under changes, because returns already names it. A caller of a library does not list the library’s private variables; the library’s own functions do.

- Reading a variable needs it in `uses` or in `changes`; writing it needs it in `changes`. A variable in both gets a warning, because `changes` is enough. This holds through the functions it runs: what they use or change must be in its own lists.
- Listing the result register in `changes` is an error.
- **A register that `preserve` or `restore` puts back at every exit does not need to be listed in `changes`**, wherever the `preserve` was. Only they count, because they are the only way jp10 can tell: `mov n, n`, `inc n` then `dec n`, or a copy kept in another register and moved back, are changes, and the register must be listed (a failing program shows `mov n, n`). Writing a register that is not listed is an error only if some exit finds it changed; the error is on the line that changed it, and names that exit.
- Writing a variable that is not in `changes` is an error at once: memory has no `restore`.
- Warnings for things listed but never touched: a `uses` variable nothing reads, a `changes` entry nothing changes, and a register in `changes` that `preserve` or `restore` puts back at every exit, which can come off the list. What a function's own list says of a call to itself does not count: a `changes` entry needs a real change somewhere. Loading the arguments of that call is one, and so is the `r11` that two of them may change places through (fixed for 2.0: the warning came for those too, and without the entry the program was refused). The same holds for functions that call each other in a circle (2.0): what they really change is worked out for all of them together, and the warning names every list the entry has to leave, as one alone would be refused.

**What it can be sure of**

- Every register, and every variable used by name.
- Taking a variable’s address, with `lea` or by passing it, counts as changing it, because the code that receives it could write there. A pointer marked `reads` counts as using it instead.

**What it cannot see**

- Where a pointer handed in from outside leads. The function that passed it has already listed that variable as changed.
- A pointer that runs past the end of its data.
- The inside of an `asm` block, or of a C library.

| Contract on | Who checks it |
| --- | --- |
| A function | The translator, against the body |
| A system call | Written once in a table, from the kernel’s rules |
| A library routine | You, when you describe it |
| An `asm` block | Nobody: the translator trusts what you wrote |

**How the check works.** The translator follows each register through the function and marks it good or destroyed. Where two paths meet, it counts as destroyed if either path destroyed it. Loops are repeated until nothing changes. A register starts out empty, so reading one before giving it a value is an error too.

- A path is any way through the code, taking every jump either way whatever the values, and going round every loop any number of times. Lines no path reaches get the warning of chapter 4 and are not checked.
- `fit` is the one place where the jump says what happened. After `je`, the path where it is taken counts the destination as written; after `jne`, the path where it is not taken does. The other path keeps the destination as it was.
- The error is on the line that reads the value, and names the line that destroyed it (chapter 6).

**System calls**

- The number goes in `rax`; arguments go in `rdi`, `rsi`, `rdx`, `r10`, `r8`, `r9`.
- The kernel always destroys `rcx` and `r11`.
- Arguments and results are whole numbers and pointers. A declaration with `f32` or `f64` is an error (stage 8), since Linux passes nothing in the `xmm` registers.
- Failure comes back as a negative error number in `rax`. Nothing is checked for you.
- Lengths and counts are `i64`, the same type their results come back in, so a count from `read` can go straight to `write`.
- The declarations file may also hold `const` lines, such as `const O_RDONLY = 0`. They are visible in every program and belong to the shared set of names, so a program cannot declare its own `O_RDONLY`. `open(rdi path: reads *u8, rsi flags: i32)` takes a path and flags. Stage 7 adds `creat` (path and mode), `unlink`, `lseek` with `SEEK_SET`, `SEEK_CUR` and `SEEK_END`, and for the libraries `mmap`, `munmap`, `mremap`, `mprotect`, `ioctl` and `poll`, with their constants.
- File numbers and process ids are `i32`, because `cat` and `wc` keep them in an `i32`: `close`, `dup`, `getpid` and `getppid` return `rax i32`, and `getuid` returns `rax u32`.
- The table of calls, and constants such as `O_RDONLY`, live in one file that comes with JP10: `lib/syscalls.j10`. It has no header line and is loaded for every program. The Makefile builds its path into `jp10`; the environment variable `JP10_SYSCALLS` can point at another file, which the tests use. Adding a call means adding its declaration there.
- `len: i64 = buf.len` marks a length as the length of an earlier `*u8` argument. Only a length marked this way can be left out of a call (chapter 3). A pointer and a length without the mark are never paired.
- `returns never` marks a call that does not come back, such as `exit`. It has no result and no `changes` line. `exit` is system call 60, not `exit_group` (231); for a program with one thread they do the same.

**Asking the kernel (2.0, `docs/papers/ask.md`).** `ask NAME(...)` makes a system call, wherever a call may stand: alone, in `mov`, after `return`, and on one side of a test. `mov ask NAME(...), _` drops the result on purpose.

- `call` never means the kernel, but for `call exit(...)`: C's exit in a program that uses C, and the kernel's in every other. `ask exit(...)` is refused where C would lose what it holds.
- `asks` must be complete, on every path, and true, as `uses` and `changes` are, also for functions that call each other. What `lib/` asks for goes no further than `lib/`, and `exit` and `exit_group` are not listed. `start` and a function that never returns have no `asks`.
- A result that no path reads gives a warning. In memory it counts as read.
- An `asm` block with a `syscall` and no `asks` gives a warning.
- `jp10 upgrade FILE` rewrites a file of 1.x, in place and whole or not at all. While a library it uses still needs `upgrade`, the file is refused and the library named: the result does not depend on the order. It is the only command that changes a source file. It shows every `fit` from a whole number into a decimal, for the programmer to change, and leaves the file as it was until then.
- `jp10 asks FILE` lists all a program may ask for, and says what it cannot see: C, and such `asm` blocks.

**The trap to solve early: argument order.** In `ask write(a, b, c)`, a value you pass may already sit in a register that another argument needs. The translator has to order the moves safely. A true swap uses the processor’s xchg, which needs no extra register.

**Stack.** Locals that do not fit in registers go in a `stack` section of the function. Its size is known, and the pointer is restored at every exit. Calls into C libraries also need 16-byte alignment, which chapter 9 covers.

- `stack` and `regs` come at the top of the function, before its first line of code, in either order, each once.
- A `stack` entry may be of any type. Each is aligned like its type, in the same stack space as the `preserve` copies.
- A number or pointer on the stack starts out empty, like a register: reading it before it has a value is an error. Arrays and structs on the stack are not tracked.
- The check follows every number and pointer on a function's stack, up to 64 of them. More than 64 is an error, never a silent gap.
- Taking the address of a stack number or pointer into a pointer without `reads` makes it count as holding a value from then on, because other code may fill it in. Taking it into a `reads` pointer while it is still empty is an error.
- The test build fills stack numbers and pointers with junk on entry.

```
function show {
    stack digits : u8[24]
          saved  : i64
    regs  r9 at  : *u8
    ...
}
```

### Preserve and restore

`preserve` copies registers to memory, and `restore` copies them back. Each register costs one plain `mov` in each direction.

```
preserve rcx, rdx            # the pair: restore where you choose
mov ask write(1, at, left), n
restore rcx, rdx

preserve rcx, rdx {          # the block: restored at the closing brace
    mov ask write(1, at, left), n
}
```

| Form | Saves or restores |
| --- | --- |
| `preserve rcx, rdx` | Just those registers |
| `preserve` | Every register named in this function |
| `restore rcx` | Just that one, from its last `preserve` |
| `restore` | Everything the last `preserve` saved |
| `restore except rax` | The same, but leaves `rax` alone |
| `preserve … { }` | Saves at the start, restores on every way out |

- `preserve` with no list saves every register named in `regs`, the parameters, and a named result.
- `restore` with no list, and `restore rcx`, use the latest plain `preserve` line that saved them. Every path must arrive with the same one; otherwise it is an error.
- `restore except rax, rdx` may list several registers.
- A copy made by a plain `preserve` may be restored more than once. A `preserve` that is never restored gives no message.
- `restore` only uses copies made by a plain `preserve` line. It never uses the copy belonging to a `preserve` block, inside the block or after it: the block restores itself.

**The block form** can be any length. It also restores on an early `return`, `break` or `continue`. Blocks can sit inside each other, and each keeps its own copies.

**Where the copies live.** In the function’s own stack space, so nested calls, recursion and threads never overwrite each other’s copies. Each function reserves one block of stack at entry for all its copies, a multiple of 8 bytes, and every way out goes through one closing step that gives it back. `start` reserves its block the same way. The call stack information for gdb follows every change to the stack pointer.

**What the translator checks**

- Restoring a register that was not preserved on every path to that line is an error.
- Restoring over a result you have not used yet is an error. This includes a returned value at the end of a block. Only results are protected: a value stored from a call, and a value being returned. A restore loses a result only if the result was stored after the copy was made and nothing has read it since. It is an error only when every path reaching the restore loses an unread result; using a result on one branch only is normal. Each register is judged on its own. Any `return` from inside a block that preserves the result register is an error. Other writes that are never read are fine, because the last step of a loop counter is never read.
- A restored register counts as good again, if it was good when preserved.
- A register that `preserve` or `restore` puts back at every exit can be left out of `changes`, wherever it was preserved. Nothing else counts: `mov n, n` is a change.

### Printing and strings

Assembly has no way to print a number, so JP10 comes with two small libraries written in JP10 itself.

```
use print
use strings

call print("count: ", count, "\n")
```

**How `print` works.** It is the one function that takes any number of arguments of any type, so the translator turns it into a series of ordinary calls, chosen by type:

```
print_text("count: ")        # text
print_i64(count)             # a signed number, extended to i64
print_text("\n")
print_end()                  # write the whole line with one system call
```

`jp10 asm` shows these calls, and all of them are JP10 code in the library. Unsigned numbers use `print_u64`. A hand-written test printed 0, negative numbers, and the largest and smallest `i64` correctly.

**Every argument is read before anything is destroyed,** as for any other call. Before the first call, each later argument that an earlier call would destroy is copied to the function's own stack, the way `preserve` copies are: one in `rax`, `rcx`, `rdx`, `rsi`, `rdi` or `r8`-`r11`, or one whose address uses those registers. Its own call then loads it from there. These are plain moves into memory, not hidden registers, and `jp10 asm` shows them on the print line. For `print("count: ", count)` with `count` in `rcx`:

```
movq  %rcx, 8(%rsp)          # count, before anything is destroyed
leaq  .Lstr1(%rip), %rdi
call  print_text
movq  8(%rsp), %rdi
call  print_i64
call  print_end
```

**Noticing that it could not write.** `print` and `eprint` give back the result of `print_end`, an `i64`, so they can be used with `mov`: 0 when everything was written, or the negative error number from `write`. It is the first error, even if a later write works, and the next `print` starts fresh. `call print(...)` throws the result away.

```
mov print(width(lines, 8), "\n"), status
cmp 0, status
jge { call exit(1) }         # no error: skip this exit
```

**Choosing how a value looks**

| Inside `print` | Shows |
| --- | --- |
| `count` | The number, always as a number, even for a `u8` |
| `char(c)` | The character with that code: 65 shows as `A` |
| `width(count, 8)` | The number lined up to the right in 8 columns |
| `hex(address)` | The number in hexadecimal |

These words mean something only inside `print`.

- `print` takes numbers and constants, printed as numbers; strings and text names; and `*u8` or `reads *u8`, such as `argv[1]`, printed as text up to the zero byte. Arrays, structs, other pointers (write `hex(p as u64)`), an empty `print()` and more than 32 arguments are errors.
- `width(n, cols)` takes a constant from 1 to 64 for `cols` and pads with spaces on the left; a longer number is printed whole. `char`, `width` and `hex` do not nest.
- `char(c)` becomes `print_char(c as uN)`, where N is the size of `c`; `print_char` takes a `u64` and prints its low byte. `hex(n)` becomes `print_hex(n as uN)`, so an `i8` of -1 shows as `ff`: lowercase, with no `0x`. `jp10 asm` shows the `as`.
- `print` changes `rax`, `rcx`, `rdx`, `rsi`, `rdi` and `r8`-`r11`, so list them in `changes`.
- The library keeps the line in a 4096-byte buffer, written when it fills and at `print_end`, so a longer line is written in pieces.
- `eprint` does the same for error messages, on standard error, with its own buffer.

```
library print

functions
    public print_text(rdi s: reads *u8)
        changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
    public print_i64(rdi n: i64)
        changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
    public print_u64(rdi n: u64)
        changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
    public print_char(rdi c: u64)                # prints the low byte
        changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
    public print_hex(rdi n: u64)
        changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
    public print_i64_width(rdi n: i64, rsi cols: i64)
        changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
    public print_u64_width(rdi n: u64, rsi cols: i64)
        changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
    public print_bytes(rdi p: reads *u8, rsi n: i64)   # n bytes, zero bytes included
        changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
    public print_end()
        returns rax status: i64                  # 0, or the first -errno from write
        changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
```

`eprint_text` to `eprint_end` are the same, writing to standard error, and so is `eprint_bytes`.
- `print_bytes` (stage 7) adds `n` bytes to the line, zero bytes included, as they are. With `n` of 0 or less it adds nothing. Like the others it writes only when the buffer fills, so a program that prints many short pieces makes few system calls; the first failed write shows in `print_end`.
- **Decimals (stage 8).** Plain `print(x)` gives the shortest digits that read back as exactly the same number: plain notation from 1e-6 up to 1e21, otherwise with an exponent, such as `1.5e+300`; always a point or an exponent, so 3 prints as `3.0`; and `-0.0`, `inf`, `-inf` and `nan`. An `f32` gets its own shortest form, so `0.1` prints `0.1`. `places(x, 4)` prints exactly 4 places, 0 to 17, rounded like C's printf; like `width`, it does not nest. Both work from the exact binary value with big-number arithmetic (Steele and White, as in Dragon4), with no tables and no shortcuts, and a tie at fixed places rounds half to even on the exact value, as glibc does. The functions are `print_f64`, `print_f32`, `print_f64_places` and `print_f32_places`, with their `eprint` twins.

**`strings`** covers length, compare, copy, find a character, and turning text into a number.

```
library strings

functions
    public str_length(rdi s: reads *u8)
        returns rax n: i64
    public str_compare(rdi a: reads *u8, rsi b: reads *u8)
        returns rax order: i32                   # -1, 0 or 1, bytes compared unsigned
    public str_copy(rdi from: reads *u8, rsi to: *u8, rdx size: i64)
        returns rax n: i64                       # bytes copied, or -1 if it did not all fit
    public str_find(rdi s: reads *u8, rsi c: u8)
        returns rax at: i64                      # the position from 0, or -1
    public str_to_i64(rdi s: reads *u8, rsi out: *i64)
        returns rax status: i32                  # 0 worked, -1 not a number, -2 too big
    public str_to_u64(rdi s: reads *u8, rsi out: *u64)
        returns rax status: i32
    public str_to_f64(rdi s: reads *u8, rsi out: *f64)       # stage 8
        returns rax status: i32                  # 0 worked, -1 not a number, -2 too big
```

- Each lists the registers it changes in its `changes` line, the same for all of them: `rcx`, `rdx`, `rsi`, `rdi`, `r8`-`r11`.
- `str_copy` takes the source first, like `mov`. It never writes past `size` bytes: it copies what fits, ends it with a zero byte, and returns the bytes copied, not counting the zero byte, or -1 if the text did not all fit. With a size of 0 or less it writes nothing and returns -1.
- `str_to_f64` (stage 8) reads an optional `-`, digits, an optional `.` with digits after it, and an optional exponent, `e` with an optional sign and digits; or `inf`, `-inf` or `nan`, as print writes them. No `+` in front, no spaces, no hex, no `.5`. A number beyond the largest `f64` gives -2. Very small numbers round as C's strtod does, down to 0. It agrees with strtod bit for bit on everything it accepts, and what plain print writes reads back as the same bits, except not a number, which reads back as not a number.
- `str_to_i64` reads an optional `-`, then at least one digit, and nothing else: no spaces, no `+`, no hex. `str_to_u64` takes no `-`. A number already too big gives -2 even if something that is not a digit comes later. When it fails, the number at `out` is left unchanged.

```
mov str_to_i64(argv[1], n_at), status        # n_at: a *i64 made with lea
cmp 0, status
jge { call exit(2) }                         # a number: skip this exit
```

**Libraries.** A library is a JP10 file that starts with `library NAME` instead of `program`. It has the same sections as a program and no `start`; it may have no functions or code at all, such as a file of shared declarations. `print` and `strings` live beside the built-in `syscalls.j10`, as `lib/print.j10`; when `JP10_SYSCALLS` points at another file, libraries still come from the built-in folder.

- `use NAME` lines come straight after the `program` or `library` line, one library each, each once. An unknown name is an error that lists the libraries there are.
- **Where `use` looks (stage 7).** In the folder the program is in, for `NAME.j10`, and in the built-in folder. So a program split over several files is a program and its own libraries; there is no second way to bring in a file. The same library name in both folders is an error that names both files, except when the two are the same file, as when the program is in the built-in folder itself. (Standard C cannot ask whether two paths are one file, so two files with exactly the same text count as one.) A file in the program's folder with the right name that does not start with `library NAME` is an error: "it is a program, not a library". A library a library uses is looked up the same way, from the program's folder.
- **`public`** marks what a program may use. It stands in front of a function's declaration, and (stage 7) in front of any entry of `const`, `struct`, `data`, `buffers` and `text`, also on the keyword's own line:

```
library keys
const   public KEY_UP = 256
        public KEY_DOWN = 257
        LIMIT = 9                  # private
struct  public Pair { a: i64, b: i64 }
data    public presses : i64 = 0
```

- Everything without `public` is private: functions, data, buffers, structs, constants and text. `public` in a program is an error.
- Private names are not in the program's set of names, so they never clash with a program's names, even when the library grows. In the output they carry the library's name in front, such as `print.buf`. Public names keep their own name in the output.
- **Public names join the program's names.** A public name that matches one of the program's names, or a public name of another library, is an error that names both files and both lines.
- A public declaration may only name public types: a public function, variable or struct that uses a private struct is an error, because the program could not name that type. Make the struct public, or keep the function private.
- A library's private variables stay out of its callers' `uses` and `changes`. A public variable is listed like any other, also through the functions that touch it: a function that calls a library function changing `presses` lists `presses` in its own `changes`.
- Inside a library, a register in `changes` that is never changed gives no warning, so a contract can stay the same while the library grows. The program still lists every one.
- **A library sees only itself, the system calls, and the public names of the libraries it uses itself,** not everything the program uses. A library can never see the program's names, so in a program split over several files, data the parts share lives in a library that both use, and a library cannot call back into the program.
- **Where a struct lives.** A struct belongs to the library whose functions work on it. Plain shapes that several libraries need go in a small shared library with no code. Nothing is defined twice.
- **Changes to what is public.** A change to anything public in a library needs a dated note in a Changes banner at the top of the file, newest first: was, now, fix, why. Adding something new needs none, and neither does a change nobody can see.
- **The public list (stage 9).** `tests/public.list` holds what `jp10 public` gives for each library in `lib/`: each public declaration in one form (a function's registers and types, its `changes` registers in register order, and only the library's public variables, since callers never list the private ones), and each Changes note as `note DATE NAME`. `make test` fails when a declaration in the list has changed or gone and its library has no new note for that name, one the list does not have yet; it names each, with what it was and is. A new note is one more note for that name than the list has, so a second change on the same day needs a second note, even with the same date. Something new passes, and the test says so. `make public-list` runs the same check first and writes nothing if it fails, so it is no way round it; otherwise it accepts lib/ as it is. A file `jp10 header` wrote (`# Made by: jp10 header`), such as `lib/sdl2.j10`, stays out of the list, as it changes with the C library: `hdrcheck` holds it instead (stage 10).
- **Finding a name's users (stage 9).** `jp10 users` reads the words of the code, so a name in a comment, a string, after a dot (a field), before a colon (a name being declared) or as `offsetof`'s field is not a use. A file uses a library when its `use` line brings in that very library: the one in its own folder, or else the one that comes with JP10 (two files with the same text are one). Two libraries that declare the same name are shown each with its own uses; a `NAME_check.j10` twin is named as read by `--check` builds. A file or folder it cannot read is reported, and it exits with 1. jp10 itself stays standard C: `jp10 users` lists folders by running `find`, as it runs `as` and `ld`.
- **Checking (stage 7).** Every function of every library is checked, so a mistake in a function nothing calls yet still shows. Only the functions the program reaches are written to the output, and only those give warnings. Of the `text` entries, only those it uses are written. Errors and warnings in a library name the library's file. gdb steps into library code on its own source lines. `jp10 asm` lists the program's own lines.
- `jp10 check LIB.j10` checks a library on its own, every function, with warnings, and `jp10 asm LIB.j10` lists all its lines. `jp10 build` and `jp10 run` still refuse a library, as it is not a program.

**Libraries that use libraries (stage 7).**

- A library may use another library, with its own `use` line straight after its `library` line.
- The program must name every library it ends up with, including the ones its libraries use. A missing one is an error on the program's `use` line that brought it in, saying which library needs it: "the term library uses print, so this program needs use print too". The translator never adds it.
- So the `use` lines at the top of a program always show everything in it.
- Two libraries that use each other are an error, and so is a longer loop. The message lists the whole loop: "a uses b, b uses c, c uses a".
- The editor's declare key may offer to add the line, but only when you press it.

## 6. Translator

One C program reads the source and writes a `.s` file. `as` and `ld` do the rest.

1. **Read:** split the text into words, numbers and strings, each with its line number.
2. **Parse:** build the program as a tree, and report mistakes at the right line.
3. **Check:** names, types, sizes, then registers against contracts.
4. **Lower:** turn each statement into simple steps such as “load this field into that register”.
5. **Write:** print those steps as GAS. This is the only file that knows how GAS spells things.

Each step is its own C file and uses only the output of the step before it. Changing assembler later means replacing step 5 and nothing else. Step 3 is the one exception to one file: `check.c` checks names, types and contracts, and `regcheck.c` follows every path for registers and flags. Both belong to step 3, and nothing else uses them.

**Commands**

| Command | Does |
| --- | --- |
| `jp10 build FILE` | Translate, assemble and link |
| `jp10 build --check FILE` | The same, with array limits, signed overflow, shift counts and heap overruns tested while the program runs |
| `jp10 run FILE ARGS...` | Build, then run, passing on the arguments after the file |
| `jp10 time [--all] [--check] FILE ARGS...` | Build, run, and show each line's share of the processor time, on standard error (2.0, `docs/papers/profiler.md`). Not in `jp10-seed`, the translator in C |
| `jp10 asm FILE` | Show each source line with the assembly it became |
| `jp10 check FILE` | Report mistakes without building; the editor uses this. FILE may be a library (stage 7) |
| `jp10 regs FILE [LINE]` | What each register, stack number and the flags hold just before that line runs, or before every line (stage 6) |
| `jp10 names FILE` | Every name the code uses that nothing declares, with its line (stage 6) |
| `jp10 where FILE LINE NAME` | The file and line of the declaration NAME means when used on LINE (stage 6, for the jump key) |
| `jp10 users [--check] NAME [FOLDER ...]` | Where a library declares the public NAME, and every line below the folders (the current one if none) that uses it; with `--check`, each file that uses it checked, and the library's Changes notes for NAME beside an error that is on, or names, a line using it (stage 9). It never edits |
| `jp10 public LIBRARY` | Every public declaration of a library, one to a line in one form, and the notes of its Changes banner (stage 9) |
| `jp10 notes FILE` | What the program has and does not need, one to a line, `FILE:LINE: KIND: NAME` (2.0, chapter 5). FILE may be a library |
| `jp10 upgrade FILE` | Writes `ask` and the `asks` lines into a program or a library of 1.x (2.0, chapter 5) |
| `jp10 asks [--check] FILE` | Every system call the program may make, `NAME NUMBER: COUNT in FILE` (2.0, chapter 5). FILE may be a library |
| `jp10 instructions` | The words of JP10 and what the translator knows of each, for programs to read, with a number for the format (2.0, `docs/papers/instructions.md`) |

- `jp10 build tests/hello.j10` makes the program `tests/hello`, next to the source and named after the file. The `.s` and `.o` files go in a folder of their own in `$TMPDIR` or `/tmp`, deleted afterwards, also after a mistake or a signal, because gdb only needs the `.j10`; when `as` or a linker fails they are kept, and the message says where. **A build never overwrites or deletes a file it did not make** (Ted, Dec 22, 2026; until then it wrote `FILE.s` and `FILE.o` beside the source, over any that were there, and deleted them): a file where the program goes is refused unless its symbol table names a `.j10` source. So a program that was stripped has to be deleted before it is built again. The name after `program` does not have to match the file name.
- The program starts at the symbol `start`: `ld -e start`. Strings written in the code get local labels, `.Lstr1`, `.Lstr2`; text entries keep their own names.
- `jp10 run` ends with the program's exit status.
- With `--check`, a library NAME is read from `NAME_check.j10` instead, when the built-in folder has one: `heap_check.j10` is the heap's guard mode, and `arena_check.j10` fills new pieces with junk (chapter 8). Its first line is still `library NAME`, and it declares the same public names; a test checks that.
- `--check` works with `build`, `run`, `time` and `asm`. A failed test prints, on stderr, a line such as `count.j10:14: check: index -1 is outside buf, which has 65536 items`, `count.j10:9: check: add overflows an i32` or `count.j10:20: check: shift count 40 is too large for an i32`, and exits with status 101.
- It tests signed `add`, `sub`, `neg`, `inc`, `dec` and `imul` whose flags no `jo` or `jno` uses (an `i8` `imul` by comparing its result), variable indexes into arrays whose length is known, and variable shift counts that are negative or not below the type's size.
- It also tests division: `count.j10:12: check: division by 0`, and for `idiv` the lowest number divided by -1, `count.j10:12: check: idiv overflows an i32`, naming the type of the number divided.
- The tests change no register, flag or stack value the program can see: the flags are kept with `pushfq` and `popfq`, stack operands allow for those bytes, and the call stack information for gdb follows them.
- Named arrays with a variable index are written as absolute addresses, such as `items+4(,%r11,1)`, because programs are linked at a fixed low address. Stage 8 links C programs with `-no-pie` for the same reason.
- `jp10 check` prints nothing when there is nothing wrong.
- `jp10 asm` prints each source line with its number, followed by the assembly it became, indented. `.file` and `.loc` are left out, because they only repeat the line numbers. A string written in a call is stored straight after that line's instructions, in `.rodata`, and the code goes on in `.text`; the listing shows both section lines:

```
   8      mov ask write(1, "Hello World\n"), _
                movl     $1, %edi
                leaq     .Lstr1(%rip), %rsi
                movl     $12, %edx
                movl     $1, %eax
                syscall
                .section .rodata
            .Lstr1:
                .asciz   "Hello World\n"
                .text
```

**Error messages** use `file:line: error: message`, the form Lite XL and most other tools already understand. Each one should say what to do next:

```
count.j10:14: error: n is in rcx, which write on line 12 destroys
    Put it in a register write keeps, such as rbx, or preserve it first.
```

The error is on the line that reads the value. It names the line that destroyed it, and the registers the destroying line keeps.

A warning uses `file:line: warning: message`. It is printed, and the program is still built.

The translator reports the first error and stops. A word from a later stage gives an error saying it is not supported yet, and a word it does not know gives a different one.

**The translator never changes your code.** It explains the problem and stops. An error is often a sign that the line was not doing what you meant, and a quiet fix would hide that. There is no “apply fix” key in the editor either.

A size error shows both declarations, so you can see which one is wrong:

```
count.j10:14: error: big does not fit in toInt
    big   : i64   declared on line 3
    toInt : i32   declared on line 4, also used on lines 9 and 22
    Widen toInt, or use fit to check the value.
```

### Building it on a new computer

`jp10` is JP10 written in JP10, `self/check`, and uses no C (`docs/papers/drop-c.md`). A translator that is written in its own language needs one from before to build it. Here that is its own assembly, `self/check.s`:

1. `sh self/first.sh write`, after a `make`, makes `self/check.s`, with `./jp10-seed` or another translator. It is exactly what `as` receives.
2. `sh self/first.sh build`, on the new computer, puts that folder's `lib/` in, and assembles and links a first translator. That one builds `self/check.j10`, and the result builds it again. The two have to be the same to the byte, or it fails.

The new computer needs `as`, `ld` and `sh`, and `sed`, `cmp`, `cp`, `mv`, `rm`, `mkdir`, `chmod` and `dirname`. No C compiler, no `make` and no earlier `jp10`.

`self/check.s` is not committed, as `write` makes it again at any time. **Each release includes it,** in the tarball of the source, which `sh self/release.sh FOLDER` packs (`docs/papers/drop-c.md`, "The 2.0 switch").

## 7. Debugger and Lite XL

gdb can debug the new language directly, without a plugin or a custom debugger. A hand-written sample of the expected GAS output was tested in gdb 15. Breakpoints, stepping over and into functions, and the call stack all showed lines of the original source.

**What the translator must write for that**

- `.file` and `.loc`: which source line each instruction came from
- `.type` and `.size`: where each function starts and ends
- `.cfi_startproc` and `.cfi_endproc`: the call stack (plus stack changes once functions push or reserve space)

**Names instead of registers.** `jp10 regs FILE LINE` answers what the editor needs, at any line, so there is no separate map file. The register panel can then show `n (r12) = 42`, and mark destroyed registers as such. Teaching gdb itself the names is possible later, but is much more work.

**`jp10 regs` (stage 6)**

- It shows the state **just before that line runs**, which is also where the debugger stops on it. A line with no statement, such as a blank line, a comment or a `}` that closes nothing to run, shows the state at the next statement. A line no path reaches says it never runs.
- For each register: its name in that function (or none), its type, and whether it is good, empty or destroyed, with the line that wrote or destroyed it and why. Where paths differ, it gives one line it knows and says "on some paths". Then the function's stack numbers and pointers the same way, then the flags: set by which line and good for which jumps, destroyed by which line, or different on different paths.
- The output is one entry per line, for the editor to read. Without LINE it gives every line at once, so the editor asks once per change and the cursor can move without asking again. `jp10 regs --text FILE` reads the text from standard input instead of the file, so unsaved text can be asked about; `jp10 asm --text FILE` and `jp10 where --text FILE LINE NAME` do the same. These are options of the commands, not a change to the language.
- If the file has a mistake, `jp10 regs` reports the mistake instead.

- On a line with a jump, it adds `jump` and what the jump will do, in words worked out from the statement that set the flags and its operands as written there, never from a comment: `jge: skips lines 41-44 when fd is 0 or more`, `jne: goes back to line 30 when left is not 0`, `je: leaves the loop when c is 0`, `jae: goes to the else, line 42, when u is 3 or above`. There is none where the flags are not set by one line on every path. The register panel shows it as one more row; while debugging, stopped on that line, it adds whether the jump will happen this time, from the flags.
- First it gives `use LIB FILE` for every library the program ends up with, with the file it was read from (stage 7), so the editor knows a full-screen `term` program and where each library is.
- Before the lines, it gives where the debugger finds each function's numbers: `stackat FUNC NAME TYPE OFFSET` for a stack number or pointer, OFFSET bytes from the frame's CFA (gdb's "Previous frame's sp"), and `data FUNC NAME TYPE SYMBOL` for each number or pointer in `data` the function lists in `uses` or `changes` (every one, for `start` and functions that never return). Arrays and structs are left out, as they are not one value.

**`jp10 names FILE` (stage 6)** lists every name the code uses that no declaration covers, with its line, because `jp10 check` stops at the first mistake.

**`jp10 where FILE LINE NAME` (stage 6)** prints the file and line of the declaration NAME means when it is used on LINE: the names of the function holding that line first, then the program's, the system calls' and the libraries'. It prints `-` when nothing declares it. A second line, `free` and a list, gives the registers that no name of that function uses, for the declare key's `regs` entries. It reads only the parsed file, so it works while the file still has a mistake, such as the very name being declared.

**From the nasmkit plugin**

| Part | Reuse |
| --- | --- |
| Panels, output, run with a time limit | As it is |
| Error marks and F4 | Nearly as it is; the message format matches |
| Debugger session, registers, breakpoints | Mostly; step over uses gdb’s own `next` |
| Build, hover, rename, outline | Rewritten: they are tied to `.asm` files and NASM syntax |
| Snippets | The engine stays; the snippets are new |

**Disassembly style.** The nasmkit debugger tells gdb to use Intel format. Leave that setting out here, so gdb shows AT&T and matches the source.

Copy what is needed into the new project first. Pull out a shared core only after both plugins work, when it is clear what they really share.

**Let the translator answer the editor’s questions.** Hover, go to definition and error marks should call `check` and `regs`, not work it out again in Lua. Then the editor and the language cannot disagree.

**The editor plugin (stage 6)** is Lua, for Lite XL, with nothing to install except Lite XL, gdb and `jp10`. JP10's commands apply only to `.j10` files and JP10's own panels, and go in front of others on their keys; in any other file the keys are left alone.

| Key | Does |
| --- | --- |
| F7 | Build |
| Shift+F7 | Build with `--check` |
| F5 | Run, with the last arguments |
| Ctrl+Shift+F5 | Run, asking for the arguments first |
| Shift+F5 | Stop the program, or the debugger |
| Ctrl+Alt+I | Type a line of input for the program |
| F4, Shift+F4 | Next and previous mistake |
| F2 | Declare the name under the cursor |
| F12 | Jump to its declaration; again to go back |
| Ctrl+Alt+H | Show or hide the registers with no name |
| F8 | Breakpoint on or off |
| F9 | Start debugging, or continue |
| F10 | Next line, while debugging |
| Shift+F10 | Step into |
| Ctrl+Shift+F10 | Step out |
| Ctrl+Shift+F9 | Pause |

- Xfce takes Ctrl+F1 to F12, the Alt+F keys, and Ctrl+Alt with D, F, L, T, Delete, Escape, Home, End, the arrows and the keypad, so none of those is used. Lite XL's own F10 (line wrapping) still works outside a debugging session.
- Build, run and debug save the file first.
- The register panel is docked on the right, always open. The output panel is at the bottom and opens when something is built or run.
- **Output.** There is no time limit; Shift+F5 stops a program. The output panel keeps only the last 10,000 lines, and says when it has dropped some, so a program that prints without end neither slows the editor nor fills memory.
- **Input.** Arguments may end with `< FILE`, and then standard input comes from that file. Otherwise the program reads from a pipe: Ctrl+Alt+I opens a one-line prompt, Enter sends the line, and Ctrl+D in the prompt ends the input. The same works while debugging. Panels never take typing; Enter on a panel line that names a place goes there.
- **Mistakes** are marked when a file is saved: `jp10 check`'s error and warnings, and every name `jp10 names` lists. A red mark sits in the gutter, and when the cursor is on the line the whole message shows in a box under it, with the line that says what to do. F4 and Shift+F4 go through them.
- **Colours** follow the theme: instructions, jumps, keywords, types, registers, numbers, strings and comments. The raw lines of an `asm` block show on a slightly tinted background, coloured as AT&T GAS.
- **Stepping into a library** opens its source, such as `lib/print.j10`, read-only.
- Nothing is left running when the editor closes. A missing `jp10` or `gdb` gives one clear message.

**Register panel (stage 6).** It stays open beside the code at all times.

- While editing, it lists what `jp10` knows at the cursor's line: each register's name and type, and whether it is good, empty or destroyed, and by which line.
- While debugging, it also shows each register's value. The ones the last step changed stand out.
- Registers with a name in the current function come first. The rest can be shown or hidden.

Lights, at the top of the panel:

- One row for the flags: zero, sign, carry and overflow, and from stage 8 parity, which `jp` and `jnp` read. Beside it, the jumps that would be taken right now.
- One row for the selected register: one light per bit, as wide as its type, in groups of four, highest bit on the left. Beside it, the name, register, type, and the value in decimal and hex. 64 bits take two rows.
- The lights are drawn as lights: round, lit or dark. Not 0 and 1.
- An `xmm` register with a name (stage 8) shows its decimal value, as plain `print` writes it, and its bits in hex. Its lights are split into the sign, the exponent and the fraction, each named, with a line that says them in words, such as `sign +  exponent 1023 (2^0)  fraction 0x8000000000000`. Only the low 64 bits, which hold the decimal, are read and flipped.
- Select a register by clicking it in the list, or by putting the cursor on its name in the code. It stays selected while stepping.
- While the program is stopped, clicking a light flips that bit or flag in the running program.

Stepping is one key, and the panel updates without taking the cursor out of the code.

A line in the panel shows the real instructions for the line the cursor is on, also while debugging.

**Variables (second half of stage 6).** Below the registers, the panel lists the function's stack numbers, and the numbers and pointers in `data` that the function uses. Their values and changes show the same way as the registers', and selecting one shows it in the lights.

- While editing, the panel follows the cursor using the unsaved text, through `jp10 regs --text`. If the file has a mistake, it shows the last information it had, greyed, under a heading that says it is old.
- When the flags are destroyed or a register has no value, the panel says so, and never shows a number as if it meant something.

**Declaring and finding names (stage 6).** Declarations stay at the top of the file (chapter 2), so the editor brings them to you instead of making you scroll.

- **Declare key (F2).** With the cursor on a name that is not declared, it opens a one-line prompt. You type the whole entry, and its first word says where it goes: `const N = 5`, `data total : i64 = 0`, `buffers buf : u8[64]`, `text usage = "..."`, `use print`, `regs r12 n : i64`, `stack keep : i64`, `uses rate` or `changes rcx`. It goes into the right place while your cursor and view stay where they are: at the end of its section, indented like the entries above it. If the section does not exist yet, it is created in the right place in the order. `regs`, `stack`, `uses` and `changes` go to the function the cursor is in.
- The name under the cursor shows in the prompt as a hint, not as typed text. Tab fills it in. For `regs` the prompt shows which registers are free.
- `struct` is left out, because a struct often takes several lines.
- It never guesses a type, a value or a register, and it never adds anything you did not type.
- One undo removes the whole declaration.
- **Jump key.** It goes to the declaration of the name under the cursor, or to the top sections if there is none. The same key goes back.
- Names that are not declared are marked when the file is saved.

**Debugging (second half of stage 6).**

- F9 saves, builds and starts the program under gdb with the arguments of the last run. It stops at the first breakpoint, or at `start`'s first line when there is none. While stopped, F9 continues.
- F10 is gdb's `next`, Shift+F10 its `step` (into a library too), Ctrl+Shift+F10 its `finish`, which stops just after the call; that instruction may belong to the next line. Ctrl+Shift+F9 pauses a running program where it is. Shift+F5 ends the session.
- The stop's line has a bar, and the cursor goes to it. The register panel then shows the state of that line, the instructions line still follows the cursor, and stepping never moves the focus out of the code.
- A value shows only where `jp10 regs` says the register or number holds one. What the last step changed has a bar at its left and bright text. A flip is not a step: it does not change what is marked.
- Stopped in a library, its source opens read-only, and the panel shows the library's own names, states and lights: `jp10 regs` reads a library file too (`jp10 check` still refuses one, as it is not a program). Only if that fails does the panel show the registers as they are, and say so; the `xmm` registers are shown too, each as an `f64` with its bits (stage 8).
- The flags' lights are lit only where the flags are set; destroyed or mixed flags leave them dark and say so. Clicking a flag light flips that flag; clicking a bit flips it in the chosen register, stack number or data number. Nothing flips where there is no value.
- The program's input and output go through two named pipes: Ctrl+Alt+I's prompt and Ctrl+D work as for F5, and `< FILE` gives it a file.
- Breakpoints move with their lines while editing, and are not kept after the editor closes.

**Full-screen programs (stage 7).** A program that uses `term` cannot run in the output panel, so F5 and F9 run it in a real terminal window. The plugin knows from the `use` lines of `jp10 regs`.

- F5 opens a terminal window and runs the program there with the last arguments; at the end the window shows the exit status and waits for Enter. The output panel says where the program is running and gives its status.
- F9 opens a terminal window that only shows the program's input and output, tied to gdb with `-inferior-tty-set`. gdb stays in the editor, so breakpoints, stepping, the register panel and the lights work as always. Ending the session closes the window.
- The terminal program is `config.plugins.jp10.terminal`. By default it is the first of `xfce4-terminal`, `x-terminal-emulator` and `xterm` that is installed; if there is none, one clear message. A terminal set there is given the command and its words after `-e`, as `xterm` takes them; `xfce4-terminal` gets them after `-x`.
- `< FILE` in the arguments is refused for a `term` program, which reads keys from the terminal.
- **1.0.1:** a row too long for the register panel, and a line too long for the mistake box, wraps at a space, the rest indented, instead of being cut off. A breakpoint's dot sits in the gutter's padding beside the line number, not on it. Under F9 the window's shell runs `notty` (`editor/lite-xl/jp10/notty.j10`, built once into Lite XL's user folder) with SIGHUP ignored: it gives up the terminal (TIOCNOTTY), so gdb can make it the program's controlling terminal and gives no warning in the window, and it ends when the window closes.
- **Found by the tests in a real window (after stage 8):** the terminal's own messages go to `/dev/null` through `sh`, as Lite XL's way of throwing output away closes it instead, and the terminal then wrote its warnings into its X connection and hung; the F5 window that waits for Enter is kept until it closes, as Lite XL kills a process whose object is thrown away; and while a program the plugin started runs, Lite XL looks at it 20 times a second even when another window has the focus, so a stop or an end shows at once.

**Fix in nasmkit before copying.** JP10's plugin does these in its own copy, and nasmkit is left as it is:

- [ ] Panels truly read-only, with Enter jumping to the result
- [ ] Breakpoints that follow edits (second half)
- [ ] A Pause command (second half)

Rename, snippets, hover and the outline stay out, and so do breakpoints kept after the editor closes.

## 8. Memory

Linux hands out memory in whole pages through the `mmap` system call. Anything finer is a library written in JP10, not part of the language.

| Need | Use | Who frees it |
| --- | --- | --- |
| Size known in advance | `data` or `buffers` | Nobody; it lasts the whole run |
| Small and temporary | `stack` in a function | Automatic at exit |
| One big block | `mmap` and `munmap` directly | You |
| Many pieces, finished with together | `arena` library | You, all at once |
| Pieces that come and go separately | `heap` library | You, one at a time |

```
use heap

mov heap_alloc(100 * sizeof(Item)) as *Item, items
cmp 0, items
jne { call exit(1) }         # got memory: skip the exit
...
call heap_free(items as *u8)
```

**Arena first.** It takes one big block and hands out the next piece each time. Most command-line tools need nothing more.

**Then the heap,** with `heap_alloc`, `heap_resize` and `heap_free`. Freeing the same piece twice is caught, as in nasmkit.

**Rules**

- Nothing allocates out of sight. A program only gets memory through a call you can see.
- Failure returns 0: a size of 0 or less, a size so large that adding the library's bookkeeping would overflow, or no memory. `mmap` itself returns a negative error number, so the library converts it.
- New pieces are not cleared, and each starts at a multiple of 16. In `--check` builds new pieces are filled with junk, so a program that counts on zeros fails early.
- Memory goes back to whoever gave it. GTK and SDL memory is freed with their own calls, never with JP10's `heap_free`.
- The heap and the arena use only the `mmap` family of system calls (`mmap`, `munmap`, `mremap`, `mprotect`), so they can sit beside C's own heap. There is no `brk` and no C.
- One thread only at first. An SDL sound callback must not allocate.
- The names start with `arena_` and `heap_`, like `str_` and `print_`.

**Stopping, never freeing quietly.** Freeing the same piece twice, freeing or resizing a pointer the heap never gave out (0 included), or finding a piece's guard bytes damaged stops the program. A message such as `heap: heap_free: 0x7f2a1c000010 is not a piece in use` goes to standard error, then the library runs `int3`. Under the debugger, gdb stops right there and step out shows the guilty line; without one, the program ends with SIGTRAP, status 133. A library cannot know its caller's line.

**Guard bytes, in every build.** Each piece has 8 check bytes in front of it and at least 8 after its end, up to the next multiple of 16. Freeing or resizing a piece checks them, and the arena checks all of its pieces at `arena_reset` and `arena_free`. So a run past the end is caught in every build, later than guard mode catches it.

```
library arena
struct  public Arena { first: *u8, last: *u8, next: *u8, end: *u8, block: i64, mapped: i64 }  # the library's fields

functions
    public arena_init(rdi a: *Arena, rsi block: i64)      # block: bytes in each block it maps
        returns rax status: i64                          # 0, or negative
    public arena_alloc(rdi a: *Arena, rsi size: i64)
        returns rax p: *u8                               # 0 if it cannot
    public arena_reset(rdi a: *Arena)                    # every piece gone; the first block kept
    public arena_free(rdi a: *Arena)                     # every block given back
        returns rax status: i64
    public arena_mapped(rdi a: reads *Arena)             # bytes it holds from the system
        returns rax n: i64

library heap
functions
    public heap_alloc(rdi size: i64)
        returns rax p: *u8                               # 0: size <= 0, too big, or no memory
    public heap_resize(rdi p: *u8, rsi size: i64)
        returns rax q: *u8                               # contents kept; on failure 0, and p untouched
    public heap_free(rdi p: *u8)                         # stops the program unless p is a piece in use
    public heap_size(rdi p: reads *u8)
        returns rax n: i64                               # the size asked for
    public heap_in_use()
        returns rax n: i64                               # pieces given out and not freed
    public heap_mapped()
        returns rax n: i64                               # bytes held from the system
```

- Each function changes `rcx`, `rdx`, `rsi`, `rdi` and `r8`-`r11`, plus `rax` when it gives no result.
- `heap_resize` keeps what was in the piece, up to the smaller of the two sizes. A size of 0 or less is a failure that leaves the piece as it was.
- A program keeps an arena in `buffers`, as `ar : Arena`, and passes a pointer made with `lea`. `arena_init` rounds the block size up to whole pages; a piece larger than a block gets a block of its own.
- Small pieces come from blocks of one size each, and a piece's address leads to its block without a search; a block with no piece in use goes back to the system at once. A large piece has a mapping of its own, and grows with `mremap`, without copying. So after everything is freed, `heap_mapped` gives 0.

**Guard mode.** With `jp10 build --check`, `use heap` reads `lib/heap_check.j10`, whose first line is still `library heap`. Each piece gets its own mapping and ends against a page of memory that cannot be touched. Running past the end crashes on that line (SIGSEGV), and gdb stops there.

- A freed piece becomes untouchable and its address is never reused, so using a piece after freeing it crashes too.
- It can miss an overrun of a few bytes, because pieces start on 16-byte boundaries. The guard bytes catch those at `heap_free`.
- **Big programs.** Linux limits how many separate mappings a program may have (`/proc/sys/vm/max_map_count`, often 65,530), and a piece with a page of its own takes two until it is freed. So at most 16,000 pieces in use have one (a quarter of the limit, if that is less). While there are so many, a new piece of up to 32,744 bytes shares a block with others, and a note on standard error says so, once. A larger piece always has a page of its own.
- What it still catches for a piece that shares a block: running past its end, by its guard bytes, when it is freed or resized (not on the line that does it, and not a read); freeing it twice; and writing to it after freeing it. Its place waits, filled with junk, until 1,000 other freed ones of its slot size wait too; if the junk has changed by the time the place is to be used again, the program stops. Reading it after freeing it gives junk and is not caught. Once its place is used again, an old pointer to it looks like the new piece.
- When the limit is reached all the same, by the program's own mappings or very many large pieces, it stops with a message that says so, how many mappings there are and how many are allowed, instead of returning 0 as if memory had run out.
- It uses at least a page of memory for a piece with a page of its own, and is slower, so it is for testing only.
- It does not cover `data`, `buffers`, `stack` or the arena. Use an array index there, which `--check` tests.

## 9. Terminal and graphics libraries

The translator learns how to call C once. Each library is then a description file it reads, not code built into it. A program names what it needs, and one that names nothing stays tiny.

From stage 7 a library may use another library, and the program must name every library it ends up with, including those (chapter 5). The translator never adds a missing one: the error says which library needs it.

```
program snake
use sdl2
```

| Library | Gives you | Needs C? | Built from |
| --- | --- | --- | --- |
| `term` | Colours, cursor, single keys, window size | No | JP10 code: escape codes and system calls |
| `ncurses` | Full-screen text, windows, menus | Yes | Not supported, and not planned (Ted, Dec 22, 2026): `term` does it |
| `sdl2` | Windows, drawing, keyboard, mouse, game controllers, sound, timers | Yes | Description file |
| `gtk3` | Desktop windows, buttons, menus, dialogs, and Cairo drawing | Yes | Description file |

### Description files

These hold the same contracts as chapter 5, without register names, because C fixes those.

```
library sdl2
link    pkg-config sdl2

const   public SDL_INIT_VIDEO = 0x20
        public SDL_INIT_AUDIO = 0x10
struct  public SDL_Rect { x: i32, y: i32, w: i32, h: i32 }
        public SDL_Window               # contents unknown: only pointers to it

functions
    public c SDL_Init(flags: u32) returns i32
    public c SDL_Delay(ms: u32)
```

**Where the lines go (stage 8).** `link` lines come straight after the `use` lines. `c` lines go in the `functions` section, beside ordinary declarations, and follow the library rules of chapter 5: with `public` a program may call it, without it only the library itself can, as `print_c` calls `fflush`. Only a library may have `c` and `link` lines; in a program they are an error that says to put them in a small library in the program's folder and use it.

**Most of each file can be generated.** `gcc -aux-info` lists every function a C header declares. A test on `ncurses.h` gave 552 in one run. A small `jp10 header` tool would turn that list into `c` lines, and add constants and struct layouts. That is how all of SDL gets covered without typing it in.

**`jp10 header NAME HEADER [PKG]`** (stage 8) writes a whole description file to standard output, such as `jp10 header sdl2 SDL2/SDL.h sdl2 > sdl2.j10`:

- the `library NAME` line, and a `link pkg-config PKG` line when PKG is given;
- a public `const` for each `#define` whose value is a whole number, also one that is another name, a sum or a macro called (stage 10), and for each value of an enum, as the compiler gives it;
- a public `const SIZEOF_NAME` with the size of each union, and of each struct it cannot lay out, so that a program can set aside room for one: `buffers event : u8[SIZEOF_SDL_Event]`;
- a public `text` for each `#define` that is a string written out (stage 10), also one that is another name or several strings side by side: what an array of `char` can start as, asked of the compiler, and asked again in a file of another name, so `__FILE__` is none;
- a public struct for each union (stage 10), of C's size and alignment, that holds only numbers: `SDL_Event { bytes: u64[7] }`. So `buffers event : SDL_Event` is room for one, a pointer to it is a `*SDL_Event`, and `as *SDL_KeyboardEvent` reads what it holds;
- a public struct for each struct whose fields all have JP10 types, and an opaque one (no braces) for the others;
- a public `c` line for each function.

Only what belongs to the library itself comes out. `SDL.h` pulls in the standard C headers, and their functions, constants and structs stay out: a line is kept only when it was declared in HEADER itself, or in a file under HEADER's folder or under one of PKG's include folders (`pkg-config --cflags-only-I`). A folder the C compiler searches on its own, such as `/usr/include`, never counts as one of these, so for `zlib.h` only `zlib.h` itself is read. A header that is itself in such a folder, such as `math.h` or `string.h`, declares much of itself in the C library's `bits/` files (`math.h`'s functions are in `bits/mathcalls.h`): every file in a `bits/` folder that HEADER includes, itself or through other such files, belongs too, but not what comes through another header such as `stdlib.h`.

Names the C implementation keeps for itself, starting with `__` or with `_` and a capital, are left out of the constants and functions, and counted at the end. A parameter's name loses its leading `_`s (`__dest` is `dest`), as it is only a name.

Some C names cannot be used in JP10 because they are instructions, keywords or section names, such as C's own `div`. Those functions, constants and structs are left out and listed at the end with the reason. A parameter with such a name gets a safe one instead, with `_` after it, such as `loop_`. Everything else it cannot turn into a line (a struct passed whole, `long double`, a union passed whole, a bitfield, an inline function, a macro that looks like a function, and each `#define` that is no whole number, with its text) is listed at the end too, for a person to write by hand.

**Versions (after 1.0).** A file `jp10 header` writes says which version of the library it was made from (`# Made from: zlib 1.3.2`, from `pkg-config --modversion`, or `# Made from: glibc 2.43`, from `getconf`, for a header with no pkg-config name), and how (`# Made by: jp10 header zlib zlib.h zlib`). `jp10 header --again FILE` makes the file again, the same way, for the version installed. When a program is built and the version installed is not the one a file was made from, a warning at that line says so, with that command. `lib/cstd.j10` and `lib/cmath.j10` are written by hand: they say the glibc they were written for, and `make test` checks them against the headers installed with `tests/tools/hdrcheck`.

**Asking the compiler on every gcc (1.0.1).** gcc before 14 (Ubuntu 24.04 has gcc 13) does not take a type in `__builtin_classify_type`, so there a probe written that way did not compile, and a callback typedef came out as `*u8`. Whether a pointer type `T` points to a function is asked as `_Generic(*(T)0, __typeof__(*(T)0) *: 1, default: 0)`, which works on every gcc: a function becomes a pointer to itself there, and nothing else does. Where the compiler cannot say, `jp10 header` lists the function at the end and never guesses; `hdrcheck` says it could not tell. A test checks that neither passes a type to `__builtin_classify_type`.

**A C library that is not installed (after 1.0).** Before a program that uses C is linked, every library its link lines name is looked for: with `pkg-config --exists`, or by linking an empty C program with `-lNAME`. A missing one gives one error at its link line, naming the library and saying that its development package is needed. If `pkg-config` itself is missing, the error says to install it.

**What you write by hand survives running it again** because it lives in a second, small library that uses the generated one, such as `mysdl.j10` with `use sdl2`. `jp10 header` writes only its own file, so running it again replaces nothing you wrote. A program that needs the extra lines uses both libraries, as chapter 5 asks.

**Some things need a hand-written line.** A few common calls, such as `SDL_LoadWAV` and `g_signal_connect`, are C macros and not real functions. Call the function under the macro, as its header shows: a `c` line cannot name another function than its own.

### What the translator must handle

- **Registers:** every C call destroys `rax`, `rcx`, `rdx`, `rsi`, `rdi`, `r8`-`r11` and all `xmm` registers. It keeps `rbx`, `rbp` and `r12`-`r15`.
- **Stack:** lined up to 16 bytes at every C call.
- **More than six arguments:** the rest go on the stack.
- **`f64` and `f32`:** needed first, because Cairo draws with them.
- **Variable arguments:** `printf` and `printw` also need the number of `xmm` arguments in `rax`.
- **Callbacks:** GTK and SDL call your functions. A function marked `callback` must leave `rbx`, `rbp` and `r12`-`r15` as it found them, and the translator checks that.
- **Start and finish:** C has to start first and shut down last. In a program that uses C, `start` runs as C’s `main`, and `exit` becomes C’s `exit`. In a test, the plain system call lost everything `printf` had not yet written.

### Settled for stage 8 (the second half)

- **`c` lines:** `c NAME(arg: TYPE, …) returns TYPE`; `, ...)` for a variable number of arguments; `returns never`. A parameter that takes a function has the type `callback`. A `c` line with a struct passed or returned whole is an error (it moved to "Later, if needed", chapter 11): SDL2 has a few (SDL_ttf's colours), GTK 3 and Cairo almost none, and `jp10 header` lists them.
- **`link` lines:** `link pkg-config NAME`, or `link lib NAME` for `-lNAME`.
- **Types C uses:** `int` is `i32`, `unsigned` `u32`, `long` and `long long` `i64`, `size_t` `u64`, `char` `i8`, `_Bool` `u8`, an enum `i32`, `float` `f32`, `double` `f64`, `const char *` `reads *u8`, another `const T *` `reads *T`, `void *` `*u8`, a function pointer `callback`. `jp10 header` works out typedefs by compiling a small C file that asks the compiler (`sizeof`, the sign, `_Generic`), never by guessing. `long double`, `__int128`, complex numbers, structs passed whole, bitfields and unions are not turned into `c` lines: they are listed for a person to write by hand.
- **Structs with unknown contents:** `struct SDL_Window` with no braces. Only pointers to one are allowed, and two different ones never mix.
- **Callbacks:** `callback` in front of a declaration: `callback compare(rdi a: reads *u8, rsi b: reads *u8) returns rax order: i32`. Its registers must be the ones C uses, in C's order (`rdi`, `rsi`, `rdx`, `rcx`, `r8`, `r9`, then `xmm0` to `xmm7`; the result in `rax` or `xmm0`), and it may not list `rbx`, `rbp` or `r12`-`r15` in `changes`. A callback's name is a value only where a `c` parameter of type `callback` takes it. A plain `0` may go there too and means none (Dec 22, 2026, for GTK).
- **Callbacks and the lists:** a function that hands a callback to C lists what that callback uses and changes, as if it called it. A callback C keeps and runs later is a known weak area (chapter 2).
- **Names:** no prefix. The output exports only `main` (the program's `start`) and what C must see, so the program's own names stay local and cannot clash with a C library's, even names such as `write`, `malloc` or `count`. A function called `main` is an error in a program that uses C. A program that does not use C comes out exactly as before.
- **`print` and C's `printf`:** in a program that uses C, `use print` reads `lib/print_c.j10`. It empties C's buffer with `fflush` before print writes, and then print writes as it always does, so a failed write is still noticed and the lines come out in order. Its contract is the same as without C: it saves any `xmm` register `fflush` would destroy.
- **The stack:** in a program that uses C, every frame is sized so that `rsp` is a multiple of 16 at every call; arguments after the sixth go into an area at the bottom of the frame, not through pushes. A result smaller than 64 bits leaves junk in the rest of its register; JP10 reads it at its declared size, and the junk build puts junk there to prove it.
- **Linking:** only a program that uses C is linked with `gcc -no-pie`, with the libraries its `link` lines name.
- **Names that are also C's (decided while building):** in the one `.s` file a local name would catch a call meant for C, so a name of the program's that is also the name of a C function some `c` line declares (or `main` or `exit`) goes out as `program.NAME`, and a library's as `LIB.NAME`. The program sees no difference; only `jp10 asm` and gdb show it.
- **After `...` (decided while building):** a whole-number constant is an `i32`, or an `i64` (`u64`) if it does not fit; a decimal constant an `f64`; a string a `reads *u8`; an array a pointer to its items; a variable keeps its type, but `i8`, `u8`, `i16` and `u16` widen to `i32`, as C does. An `f32` is refused: C wants a double, so convert it with `cvtss2sd`. `al` gets the number of decimal arguments in `xmm` registers.
- **Small whole numbers to C** are widened to 32 bits in their register or stack slot, as compilers expect.
- **Arguments on the stack** are stored before any register is loaded; a value not already in a register (or a small constant) goes through `r11`, so no argument may be read from `r11` in such a call.
- **`jp10 header` (decided while building):** a declaration that is `static` (an inline function) has no symbol and is left out; a packed struct, whose fields are not lined up, stays opaque; a pointer to a struct from the system's own headers (such as `FILE *`) is `*u8`; a typedef of a pointer is read as what it stands for (`z_streamp` is `*z_stream`); a struct's tag and its typedef are one struct, under the typedef's name.
- **Where they live:** `lib/cstd.j10` (C's standard library: printf, qsort, strcmp, fflush, malloc, free and so on) and `lib/cmath.j10` (`link lib m`).

### Sound

- **Start with queued sound:** load or make the samples and hand them to `SDL_QueueAudio`. No callback is needed.
- **Callback sound comes later.** SDL runs an audio callback on another thread, so data it shares with the rest of the program needs `SDL_LockAudioDevice` around it.

### The term library (stage 7)

`term` is JP10 code: escape codes and system calls, no C. It uses `print`, so a program that uses `term` has `use print` too, and its output goes through print's buffer: a whole screen goes out in a few `write` calls, not one for each move or colour. `term_flush` writes it.

```
library term
use print

const   public KEY_CTRL_C = 3         public KEY_TAB = 9          public KEY_ENTER = 13
        public KEY_ESCAPE = 27        public KEY_BACKSPACE = 127
        public KEY_UP = 256           public KEY_DOWN = 257       public KEY_RIGHT = 258
        public KEY_LEFT = 259         public KEY_HOME = 260       public KEY_END = 261
        public KEY_INSERT = 262       public KEY_DELETE = 263     public KEY_PAGE_UP = 264
        public KEY_PAGE_DOWN = 265    public KEY_F1 = 266  ...    public KEY_F12 = 277
        public KEY_RESIZE = 300       public KEY_UNKNOWN = 301
        public COLOR_BLACK = 0  COLOR_RED = 1  COLOR_GREEN = 2  COLOR_YELLOW = 3
        public COLOR_BLUE = 4   COLOR_MAGENTA = 5  COLOR_CYAN = 6  COLOR_WHITE = 7
        public COLOR_BRIGHT = 8       public COLOR_DEFAULT = 16

functions
    public term_start()  returns rax status: i64         # raw keys, its own screen; -25 if not a terminal
    public term_end()    returns rax status: i64         # everything put back; safe to call twice
    public term_exit(rdi status: i32)                    returns never
    public term_fail(rdi message: reads *u8, rsi status: i32)   returns never
    public term_clear()                                  # the whole screen, cursor to the top left
    public term_move(rdi row: i32, rsi col: i32)         # from 0, 0 at the top left
        returns rax status: i64                          # -22 for a negative row or column
    public term_color(rdi fg: i32, rsi bg: i32)          # COLOR_ values, + COLOR_BRIGHT
        returns rax status: i64                          # -22 for a colour that is not one
    public term_style_reset()
    public term_cursor_hide()
    public term_cursor_show()
    public term_size(rdi rows: *i32, rsi cols: *i32)     returns rax status: i64
    public term_flush()  returns rax status: i64         # print_end
    public term_key()    returns rax key: i32            # a byte, a KEY_ value, or negative
```

(The lines are shortened here: in the file, each `public` entry is on its own line, and each function lists what it changes, `rcx`, `rdx`, `rsi`, `rdi` and `r8`-`r11`, plus `rax` when it gives no result.)

- `term_start` keeps the terminal's settings, then turns off echo, line editing and the signal keys, and switches to the terminal's other screen. A program not run in a terminal gets -25.
- The constants are `KEY_` and `COLOR_`, not `TERM_`. ncurses has its own `KEY_UP`, and a program that brings its own description file for it would use one of the two libraries, not both.
- **Keys.** `term_key` waits for one key. A plain byte comes back as it is: letters, digits, Ctrl+C as 3, Ctrl+Z as 26, Enter as 13, Backspace as 127. The arrows, Home, End, Insert, Delete, Page Up, Page Down and F1 to F12 come back as their `KEY_` value, with or without Shift or Ctrl held. A negative number is an error from `read` or `poll`.
- **Escape against an arrow.** Escape alone and an arrow key both start with byte 27. After a 27, `term_key` waits up to 100 ms for more, as vim does. Once `ESC [` or `ESC O` has arrived, it waits up to 1 second for the rest, so a slow connection still gives an arrow. A sequence it does not know gives `KEY_UNKNOWN`, never stray letters. Escape followed at once by another key gives `KEY_ESCAPE`, and the other key comes next.
- **Resizing.** No signals are needed: while it waits, `term_key` looks at the window size every 100 ms, and gives `KEY_RESIZE` when it has changed. The program then asks `term_size` and draws again.

### Leaving the terminal as you found it

`term` and `ncurses` both change terminal settings, so a program must put them back before it ends.

- **One way out.** A full-screen program says it once: `start` calls `term_start`, then one function that runs the whole screen and returns a status, then `term_end`, and only then prints any message and exits. Every way out the program controls goes through that one line. The docs teach this, and `menu` is written this way.
- **From deep inside,** `term_exit(status)` and `term_fail(message, status)` put the terminal back first, then exit; `term_fail` prints the message on standard error after the screen is normal again.
- **Ctrl+C:** `term` turns off the signal, so it arrives as an ordinary key, byte 3. Your loop sees it, cleans up and exits; by custom with status 130, the shell's own value for Ctrl+C. In ncurses, calling `raw` does the same.
- **Later:** Linux can deliver signals through a file you read, called `signalfd`. Signals are on the "Later, if needed" list (chapter 11): `term` needs none. Threads were to come in stage 10, with SDL's sound callback; stage 10 uses queued sound only, in one thread, so both are moved to later (Ted, Dec 21, 2026), and are on that list too. Until then no syntax reaches either.
- **Not covered:** a crash or `kill`. Typing `reset` repairs the shell.

## 10. Testing

A translator bug gives a wrong program that looks right, so tests start with the first statement, not at the end.

- **Runs correctly:** small programs with known output and exit status.
- **Translates as promised:** the assembly for each statement compared with the table in chapter 4. This is what keeps “predictable” true.
- **Refuses correctly:** one small program per error, checking the line and the message. These matter most, because the language’s value is in what it refuses.
- **Agrees with C:** random arithmetic, comparisons and size changes, run in both and compared. Signed and unsigned edge cases hide here.
- **Debugs correctly:** a scripted gdb session that stops at set lines. This includes stepping with `next` through `if`, `else`, a nested loop and `fit`, where several labels share a line.

`make test` runs `tests/run_tests.sh`. It needs only what building JP10 needs (`gcc`, `make`, `as` and `ld`) and the commands every Linux has (`sh`, `cmp`, `diff`, `grep`, `awk`, `sed`, `sort`, `tac`, `wc` and the basic file commands). Everything else is optional (see "On other computers" below). Each failing program in `tests/errors` has its exact message in a matching `.expected` file, and a `.syscalls` file when it tests the declarations file.

**What tools are written in (Ted, Dec 22, 2026).** Committed tools are written in JP10, unless they judge JP10's own output: those stay in C, shell or system tools, so they cannot share JP10's bugs. No Python in the repo. Python for throwaway scratch work is fine, but delete it after, and never commit it. **The one exception:** `bench/dupes/python/dupes.py` and `bench/primes/primes.py` stay (Ted, Dec 22, 2026). They are the Python side of the speed comparisons: what is measured there is Python, so only Python can stand for it. Nothing else in the repo needs them.

**A test-only build.** With the environment variable `JP10_TEST_BUILD=1`, `jp10` makes a build for the tests, and says so on stderr every time, so it can never be left on without notice. It fills with junk every register a call or system call may change, except the result, right after the call; `r11` after each line that uses it; and at a function's start, the registers the check calls empty that are in its `changes` (in `start`, every register but `rsp`). Around each call to your own functions it checks `rsp` and every register the function's contract keeps, and stops the program with status 99 if one changed. Results must be the same with and without the junk.

**The register check in both directions.** `tests/tools/pathcheck` writes thousands of small functions with branches, `else`, `if` with `&&` and `||`, loops with and without names, `break`, `continue`, `return`, calls and kept results, `fit` with `je` and `jne`, two names, and `preserve` and `restore` in every form, of one register or several. It works out on its own, sharing no code with `jp10`, whether each must be accepted or refused: it walks every path, going round each loop up to four times. `jp10` must agree on every one. `make test` uses 5,000; a run of 20,000 agreed on all of them. `tests/tools/contract` writes functions with random contracts and runs each one twice, with different junk in the registers it must keep: after each run every register and variable the function does not list must be as it was, and both runs must give the same results. One in five also reads a register it must keep, which `jp10` must refuse. The functions also keep values in a number and an array on their stack and in a buffer, through pointers in the registers they list.

**Data against C.** `tests/tools/layout` compares struct layouts with C's. `tests/tools/memagree` checks reads and writes of items of every size, through every kind of place and index, against a model in C, with guard bytes on both sides. `tests/tools/ptragree` checks `lea p + n*S + K` and pointer compares with every unsigned jump and every relation of `if`. A gdb script steps through `cat`, into `copy` and back.

**Stage 5 against C.** `tests/tools/divagree` checks `div` and `idiv` of every size and sign, with values and answers in registers (`rax`, `rdx` and `r11` among them) and memory, all three forms of `->`, and edge values. `tests/tools/printagree` checks `print` and `eprint` against `printf`, for every type, `width`, `hex` and `char`, arguments in every register, and lines longer than the buffer. `tests/tools/stragree` checks the strings library against a model in C, with guard bytes around every copy. Each runs in the normal, test and `--check` builds; a generated program exits with the number of its first wrong case, so it keeps below 256 cases. A copy of `jp10` built with a folder of faulty libraries checks that errors and warnings in a library name its file. A gdb script steps from a program into `print_text`, on the library's own lines.

`tests/tools/argorder` checks every order of up to four arguments already in each other's registers, and calls mixing sizes, memory and constants, against C.

**Broken copies.** `make test` builds copies of `jp10` with one deliberate mistake each, made by a small C tool that replaces one exact piece of text, and expects the tests to catch every one. A later change to the source may need these replacements updated.

**wc against the system's wc.** Retired as a section on Dec 26, 2026 (Ted): nothing was covered by it alone. Section 12 still builds `wc` with each broken copy of the translator, and compares its lines and bytes with the system's `wc` (`LC_ALL=C`) and its words with `tests/tools/words` (1.0.1), as older versions of GNU wc do not count a word with no printable ASCII byte in it. The files are every `.c`, `.h`, `.j10`, `.md` and `.expected` file in the project.

**The editor (stage 6).** The tests start the real Lite XL with the plugin and no visible window (SDL's offscreen video driver, and a user folder of their own), and check what the panels and the text hold. `LITE_XL` names the program; without it, `lite-xl` or a Lite XL AppImage is looked for in `PATH`, and without one those tests are skipped (see "On other computers" below). `jp10 regs` is checked against the register check on every line of every program in `tests/`, and against the separate path checker on random functions.

**Stage 7.** `tac` is compared with the system's `tac` on every text file in the project, an empty file, a file with no newline at the end, one line of 10 MB and a million short lines, which must take fewer than 10,000 `write` calls (counted with gdb). `tests/tools/heapagree` sends 100,000 random requests to a JP10 driver program and checks its answers against a model in C: pieces never overlap, contents survive, sizes are right, guard bytes surround each piece, and everything is given back at the end; the same for the arena. `tests/tools/ptyrun` runs `menu` in a pseudo-terminal: it sends keys with delays, resizes the window, and compares the terminal settings before and after, byte for byte. Each library rule has a small folder of files in `tests/libs7`. Broken copies include a heap that hands out the same piece twice, a resize that forgets the contents, and a `term` that does not put one setting back. The editor's tests run full-screen programs in `tests/editor/fake-term`, a stand-in terminal that runs the window's command through `ptyrun`, with F5, F9, the register panel and the lights, and step into a library of the program's own folder.

**Stage 8, first half.** `tests/tools/decagree` checks decimal arithmetic, compares, conversions and every jump, taken and not taken, against C, bit for bit, in both sizes, with values in registers and memory. `printagree` checks decimal printing against printf for 100,000 random values and the edge cases at 0 to 17 places; `stragree` checks `str_to_f64` against strtod bit for bit, and that plain print reads back the same. `stats` is compared with the same program in C. pathcheck, `jp10 regs`, the junk build and `--check` cover the `xmm` registers. Broken copies include a compare that ignores not a number, an `xmm` register not marked destroyed, and printing that cuts off instead of rounding.

**Stage 8, second half.** `tests/tools/cagree` writes programs, their description files and their C functions: C functions with 1 to 12 arguments of every type, from constants, registers, stack names and data, so some go on the stack; callbacks C calls with up to six whole numbers and six decimals; and calls with `...`. Every C function also checks that the stack was lined up to 16 bytes. Each runs in the three builds. `csort` is compared with `sort -n`, from a file and standard input, with ties, `-0`, no final newline and 200,000 lines. `tests/cexit.j10` checks that `exit` writes `printf`'s buffer, and a test checks that `print_c.j10` differs from `print.j10` only by the `fflush`. `jp10 header` is run on `tests/header`'s own small library (with a `.pc` file), whose output is compared line for line and then used by a program, with a hand-written second library, in the three builds; and on zlib, SDL2, ncurses and GTK 3 when pkg-config knows them, where `jp10` must take every line. pathcheck has an `f32`, and the contract tests keep `xmm` registers with `preserve`. Broken copies include a frame not lined up, `al` left 0, the seventh decimal on the stack, `exit` left as the system call, `print_c` without its `fflush`, and callbacks that may change `rbx` or whose lists are not followed.

**After stage 8.** `tests/tools/hdrcheck` checks what `jp10 header` writes for `math.h`, `string.h`, `zlib.h`, `ncurses.h` and `SDL.h` against the real headers, sharing no code with `jp10`. It compiles a C file that calls every function with an argument of a struct type it cannot take, so that gcc's own errors name each argument's type, and a second that does the same for the result; the compiler is then asked what each type is (whole number, decimal or pointer, its size and its sign), and that must be what the JP10 type says, with the same number of arguments. Every struct's size and every field's place and size, worked out from the JP10 types by C's rules, are checked with `offsetof` and `sizeof`, and every constant with its value. `ncurses.h` stays among them: it is a hard case, and it keeps the door open. A gdb test stops in `csort`'s `compare` and checks that `bt` goes through C's `qsort` to the line of `start` that called it (gdb names that frame `main`, as a program that uses C starts as `main`). `tests/widen` checks that 8- and 16-bit arguments reach C widened to 32 bits, from constants, registers and data, in registers and on the stack: a function in assembly gives back the whole register or stack slot.

**The editor in a real window (after stage 8).** `Xvfb` and `xdotool` are installed. `tests/editor/x11.sh` starts an X display of its own with `Xvfb` (which picks a free display number) and runs Lite XL on it, never on the screen in use: every program it starts gets that display and no Wayland display, no session bus, and settings folders of its own. `tests/editor/x11.lua` runs inside Lite XL, presses keys and clicks with `xdotool`, and takes pictures of the screen with `xwd`; `tests/tools/xwdpng` turns them into PNG files to look at, in `tests/out/x11/pictures`, and PPM files the test reads pixels from. It checks that each kind of word is drawn in its theme colour and that an `asm` block's lines are tinted; that a mistake saved with Ctrl+S has its gutter mark, the line under it and the box with the message; that F9, F10 and F8 from the keyboard debug, a click on a register's row chooses it for the lights, a click on a bit's light or on ZF flips it in the program and the light then shows lit; that dragging the line beside the register panel makes the panel wider, and it stays so; and that F5 and F9 on `menu` open a real `xfce4-terminal` window, keys typed there reach the program, the F5 window shows the status and waits for Enter, and the F9 window closes when the session ends, by itself or by Shift+F5. If `Xvfb`, `xdotool`, `xwd`, `xmodmap` or `xfce4-terminal` is missing, these tests are skipped with one message.

**On other computers (after 1.0).** Building and testing JP10 needs x86-64 Linux, `gcc`, `make`, `as` and `ld`. From 2.0 on `jp10` itself needs only `as` and `ld`, but for programs that use C and for `jp10 header`, which need `gcc`. Everything else is optional, and the README says what each optional part gives. `make test` skips a part that needs something not installed: `gdb` (the debugging tests), `pkg-config` (the tests' own C library `mylib`, `jp10 header --again`), a C library's development package (`jp10 header` and its checks on zlib, SDL2, ncurses and GTK 3), Lite XL with `gdb` (the editor), and `Xvfb`, `xdotool`, `xwd`, `xmodmap` and `xfce4-terminal` (the editor in a real window). A skip is never counted as a pass: it prints `skip`, the summary gives the number, and the end lists each skipped part with what to install for it. With `JP10_NO_SKIP=1`, every skip is a failure instead; that is how `make test` runs on the computer where JP10 is made. No path of one computer appears in the code, tests or docs: Lite XL is found in `PATH` (or `LITE_XL`). `make install DIR=FOLDER` builds `jp10` again to find its libraries in `FOLDER/lib`, and copies it there with `lib` and the editor plugin. This is tested in an empty home folder, with only the needed tools in `PATH`.

**Tests write only into `tests/out` (1.0.1).** No test writes into `lib/`, not even for a moment: `regsagree` makes its copies in a folder of its own under `tests/out`, with a copy of the file's folder, so a run that is stopped leaves nothing behind there. The last test checks that `lib/` is as it was. The gdb test through `qsort` accepts any frames of the C library between `compare` and `main` (their names differ between versions), as long as there is one and none is in `csort.j10`.

**Testing rule (Ted, Dec 26, 2026; from Dec 25, the touched sections alone and then a full run; before, `make check` for each commit).** Before each commit, one full `make test` with the sections the change touches first (`JP10_FIRST="7 36" make test`). It must run every section with nothing failed, on exactly the version that is committed. The order is: the sections that failed last time, those of `JP10_FIRST`, then the rest, each after the sections it needs (`tests/order.sh`). The run stops after the first section with a failure: that section is finished, as its failures often have one cause, and as some have programs of their own running that they stop themselves. Only section 12 starts no more broken copies after one that failed. `JP10_GO_ON=1` goes on to the end. What failed is remembered in the git directory of the worktree (`$(git rev-parse --git-dir)/jp10-failed-sections`), so one worktree's failures never change the order in another, and a section goes out of it when it passes in full. That the order does not matter was tried with two whole runs, one shuffled and one backwards. Sections never run side by side: they use the same names in `tests/out`. `make check` is still there, for a quick look.

**Two runs, and the cores (Dec 21, 2026).** `make test` runs everything and is the test before a push; `make check` (`JP10_QUICK=1`) is the quick run for everyday work: every program and failing program once, the random tests with small counts (each count is chosen by `q QUICK FULL` at the top of `run_tests.sh`), the `jp10 regs` comparison on the first and every 20th statement of each file and every 50th line, and only the broken copies of what changed since the last commit (the file a copy's `file` line names, or the `.mut` itself), or a note that none belongs. Where tests do not depend on each other they run side by side, `JP10_JOBS` at a time (`nproc` if not set; 1 runs them one after another): the broken copies, each job in a copy of the project with a copy of `tests/out` (the checks build their programs beside their sources), taking the next copy not yet taken; and the `jp10 regs` comparison, its files split into groups of about as many lines. Each such step waits for all its jobs, so a timed test never runs beside them, and the output keeps its order. A broken copy tries first the checks for the file it breaks (`learn` for `learn.c`, `libs`, `heap`, `term` and `c` for `lib/`), then the rest: the order saves time only. `jp10 regs --probes FILE` (for the tests) reads `LINE<tab>TEXT` lines and checks FILE with each line put in, reading FILE and its libraries once and checking each copy in a forked process; `regsagree` uses it with one `jp10 regs FILE` for every line, and asks every 50th line on its own and checks its copies one run each, which must agree. Measured before (Dec 21): 63 minutes on one core, 54% the `regs` comparison (81,000 runs of jp10) and 40% the broken copies (about 38 s each for those caught late). After, on this computer's 12 cores: `make test` 9 min 7 s, `make check` 3 min 3 s; with `JP10_JOBS=2`: 14 min 51 s and 3 min 21 s.

**What keeps a test from passing without testing (the audit, Dec 22, 2026).** An audit broke one thing in each section on purpose; three sections passed all the same, as a tool that failed left an empty list and a loop that never ran. So:

- `tests/checks.count` holds how many checks each section runs, in `make check` and in `make test`. A section that ran fewer fails. A skip counts as the checks it stands for. A run that did more says which lines to raise. The lists some checks go through (the files `wc` and `tac` are compared on, the programs of the `jp10 regs` comparison, the broken copies) have a least length there too.
- A tool of the tests is run through `writes` or `numbers` in `run_tests.sh`: one that fails, or says nothing where it should give a count, fails its section by name. A tool whose status is the answer must also say what it compared.
- `jbuild` removes a program before building it. `jp10 build` leaves the old program when it fails, and in 28 places the tests never looked whether it had, and ran whatever was there.
- The broken copies start with one that has no mistake, which must pass every check. Without it, a check that failed for another reason, such as a file missing from a job's folder, "caught" all of them.
- `make sabotage` (`tests/sabotage.sh`) replaces each tool in turn by one that fails, and by one that says nothing with status 0, and runs the section that uses it, which must fail. It is for when the tests themselves change, not part of `make test`; a new tool gets a line in it.
- **No test hangs the run.** `tests/tools/timelimit` watches every program the tests start. One that has gone on for 300 seconds by itself (180 in `make check`; `JP10_TIME_LIMIT` changes it) is stopped, and the test it was in fails, with the program's command under its FAIL line. A shell or tool that keeps running others is never stopped. After three the run ends, as what hangs once usually hangs in every test. A broken copy that hangs is caught, as before.
- `tests/tools/stopat` stops or fails a program at any one of its system calls, and with `child` first (Dec 26, 2026) those of the first process it starts, while the program itself runs on. `tests/loudcheck.sh` lets a first write fail in the program or in a child of it (`strace -f`). Both are for `self/check`, whose work a child will do (`docs/papers/drop-c.md`).
- `JP10_SECTIONS="11 18"` runs only those sections, with the ones they need. A number that is no section is refused.

`make sanitize` runs every test with a copy of `jp10` built with the address and undefined-behaviour sanitizers. Leak reports are turned off: `jp10` runs once and exits, so it never frees its memory, on purpose.

## 11. Build order

Stage 5 is the decision point: if `wc` is not clearly nicer to write than the nasmkit version, stop or rethink the design.

| Stage | Adds | Finished when |
| --- | --- | --- |
| 0. On paper | Chapter 2 decided; `hello`, `cat` and `wc` written by hand in the language | They read well, with no rule bent to make them work |
| 1. Hello | Sections, the functions list with just start, strings, system calls, line information | Hello World runs, and gdb stops on its source lines |
| 2. Numbers | Integer types, `const`, `data` and `regs`, instructions, memory to memory, `fit`, jumps, `loop`, `if` | A counting loop matches the same code in C |
| 3. Contracts | Functions, calls, the destroyed-register check, preserve and restore | Every refusal in chapters 4 and 5 has a passing test |
| 4. Data | Structs, pointers, arrays, `as`, `stack`, `asm` blocks, program arguments, `--check` | `cat` copies any file correctly |
| 5. Real tool | `use`, the `print` and `strings` libraries, division | `wc` matches the system’s `wc` on real files |
| 6. Editor | Build, error marks, debugger, named registers, the declare and jump keys | A bug in `wc` can be found without leaving Lite XL |
| 7. First libraries | Several source files and shared declarations, as a program's own libraries; public entries; libraries that use libraries; arrays with starting values; the term, arena and heap libraries; heap guard mode; full-screen programs in the editor | `tac` matches the system's `tac` and a full-screen `menu` works, with the terminal the same afterwards, byte for byte (chapter 10) |
| 8. Calling C | First half: f64 and f32, decimal arithmetic, compares and conversions, printing and reading decimals, `if` with one test, register ranges. Second half: C calls, callbacks, description files, jp10 header | First half: `stats` agrees with the same program in C, and decimals agree with C bit for bit. Second half: `csort` agrees with `sort -n`, and C functions and callbacks with up to 12 arguments get the right values |
| 9. Everyday libraries | Libraries written in JP10: files and folders, sorting, text that grows, and hashing | `dupes` finds duplicate files, as nasmkit's does. Ted writes `dupes` |
| learn | `jp10 learn FILE.c [NAME]`: each C function as gcc compiled it, in JP10, with its C beside it. A tool for reading, not a C compiler; nothing it prints is used by the translator. In four parts (see "jp10 learn: where it stands") | The lessons' output builds with no edits and agrees with the C on 10,000 inputs each, in the three builds; so do 500 random functions; it never crashes or hangs on JP10's own source |
| 10. SDL | The sdl2 description file: graphics, input and sound | A small game runs with sound effects |
| 11. GTK | The gtk3 description file, and a markdown editor, `mdedit`, with it | The editor works; its styles, preview and saved file are what the markdown library says; and everything GTK gave is handed back. Cairo draws its icons |

**Dropped: ncurses (Ted, Dec 22, 2026).** It is out of JP10's plans, not postponed. `term` does what full-screen programs need, in JP10 and without C. `use ncurses` says that it is not supported, and to use `term`. The tests still run `jp10 header` on `ncurses.h`, as one more large C header to read.

**Later, if needed.** These are left out until a program needs them, and nothing stops them coming later:

- **Signals.** `term` turns Ctrl+C into a key, and a program that needs to clean up does so on its own way out. When a program needs signals, Linux's `signalfd` delivers them through a file to read, which needs no new syntax.
- **Threads, and callback sound** (moved here from stage 10, Ted, Dec 21, 2026). SDL runs an audio callback on a thread of its own; `SDL_QueueAudio` needs none of the program's code there, and lightwall uses only that. They come when a program needs sound worked out as it plays.
- **A struct passed whole to C** (moved here from stage 10, Ted, Dec 21, 2026). SDL needs it for 10 functions, for joystick ids and controller bindings, and lightwall uses none of them. It comes when a program needs one.
- **A faster `jp10 asm` for very large programs** (Ted, Dec 25, 2026): a job for the profiler. It takes 45 s on a table of 100,000 structs in `data`, which `jp10 build` builds in 0.65 s. The listing looks through all of the output again for each line of the source.
- **The window library in `lib/`** (decided after stage 12: not yet). `xwin` and what it uses stay in `apps/jpterm/` until a second program uses them, not counting the demo and the example in the docs. With one user it cannot be told what belongs in a library and what is only jpterm's own need.
- **An options library** (decided in stage 9: not yet). `dupes` reads its options in about 400 lines: three tables (long names, short letters, what each takes), a size and a number reader, unique starts of long names with the ambiguous ones listed, clusters such as `-qs` and `-m10k`, `--NAME=VALUE` and `--NAME VALUE`, `--` and options mixed with operands, and messages that name the option as typed (`--pref`, not `-K`). A library would take a table of option descriptions and fill a struct; the kinds dupes needed were flag, size, number, word, choice, help, and a word that may be given up to N times. Wait for a second program that needs it. (lightwall's `wallopts` was the second to read options, in stage 10: 10 of them in about 130 lines, with none of the harder kinds.)
- **A growing-list library** (decided in stage 9: not yet). `dupes` keeps its files in one heap piece that doubles when full: about ten lines in `add_file`, with `heap_resize` and one `as *File`. A library would need the item size and would hand back `*u8`, so every use would need `as`; for one list that costs more than it saves.
- **Leaving out a library's unused `data` and `buffers`** (Ted, Dec 21, 2026). A library's unused data and buffers still go into the program, though its unused functions and texts do not. What it would save today, measured on eight programs (every variable no instruction and no array in `data` refers to): in the file, 40 to 108 bytes of `data` (`wc`, `tac`, `menu` and `csort` 40, `sdlshow` and lightwall 56, `dupes` 72, `walltext` 108); in memory while it runs, 5.6 to 9.7 KB of `buffers` (`wc`, `tac`, `menu` 5,600, lightwall and `sdlshow` 8,481, `walltext` 8,505, `dupes` 8,553, `csort` 9,720), which are zeros and take no room in the file. Nearly all of it is what `print` and `strings` need for decimals (`print.big`, `strings.bigA` and the like, 800 to 1,040 bytes each), and `print.out` or `print.err` where a program uses only one of the two. lightwall is 60,240 bytes, so it is worth little until a library has large tables.
- **The wheel in programs that ask for the mouse, in jpterm** (Ted, Dec 23, 2026). They get nothing from it for now. First try what Claude Code and Grok do with arrows and with Page Up, then decide.
- **Telling a program about the mouse, in jpterm** (Ted, Dec 23, 2026). If it is ever added, it is off by default. And Shift with a drag, and Shift with the middle button, always use jpterm's own selection and PRIMARY, even when a program asks for the mouse. Claude Code and Grok's CLI both ask for it (part 8).
- **Three things about jpterm's keys that Xlib does otherwise** (Ted, Dec 23, 2026; compared key by key with Xlib, `docs/jpterm.md` has the characters). Turkish `i` with Caps Lock gives I, not İ: the table of capitals is Unicode's and knows no language. Polish AltGr+q with Caps Lock gives Π, not Ω: the capital of what the key has, where Xlib takes the key's next character. Romanian Shift+AltGr on a key with nothing for the two gives what AltGr alone does, not nothing.

- **mdshow collects what it prints before it writes** (Ted, Dec 24, 2026). For the megabyte `rows` of section 26 it makes 2.3 million small writes, 63 MB in all, which is most of its time; 1.8 million for `items`. `docs/ai-start.md`, trap 11, is the way: `print_text` and `print_i64`, and `print_end` once. A good first test for the profiler: it should show this by itself.

**The promise, and what may change** (Ted, Dec 25, 2026). Code that is written keeps building and behaves the same. A change that affects existing code is listed in the notes for its version, `jp10 upgrade` finds every place it touches and fixes the mechanical ones, and where judgement is needed it points to the line. There are three reasons for one, and no other:

- *A new reserved word,* as `trap` and `ud2` in 2.0. A new public name in a library that a program uses can clash with a name of the program in the same way. So could a new name in `lib/syscalls.j10`; with `ask`, a system call no longer can, and only a new constant there still may. The error says so, and the fix is to rename the program's one.
- *A bug in the translator that let wrong code through,* as `idiv 5, n -> cells[2 + 1], cells[3]`, whose two answers went to one place.
- *Security.*

**`asm` blocks are the one exception** (Ted, Dec 27, 2026). They are deprecated from 2.0 on, and a later release removes them. The promise covers neither the blocks nor their removal: `jp10 upgrade` does not change them, and there will be no fix for them. Two things stand before the removal: 6 blocks in `lib/` need a pointer's address as a number, and 5 need `int3`. `jp10 learn` writes none any more: the top half of a 128-bit multiply is a call to `lib/wide.j10`.

*Before 2.0 it was "nothing already written may break".* The 1.x promise held for all of 1.x, apart from new system call names that clashed with a program's own functions (listed in this chapter from the start); `ask` ends that for good. 2.0 makes one planned change: system calls are written with `ask`, because JP10 now shows what a program asks of the kernel. `call exit` stays, as the program's exit. `jp10 upgrade` makes the change.

**Notes for version 1.1 (released Dec 21, 2026, tagged `v1.1`; `jp10 --version` prints `JP10 1.1`).** It is 1.1, not 1.0.2, because it adds to the language: `rol` and `ror`, `offsetof`, `reads` pointers in more places and `*reads *u8`, besides the fixes.

- New: `rol` and `ror` (chapter 4). They are instruction names now, so a program that used `rol` or `ror` as a name stops building; none in the project or its tests did.
- New: `offsetof(STRUCT, field)`, a constant (chapter 3). `offsetof` is now a word JP10 keeps for itself, so a program that used it as a name stops building; none in the project or its tests did.
- Fixed: arguments that read each other's registers in a circle joining an `xmm` register and a whole-number one gave an `xchg` that did not assemble (1.0 and 1.0.1). One value is now carried through `r11` (chapter 5, "Arguments"). New errors, each with a failing program: a value kept in `r11` across such a call, an argument in `r11`, and a parameter in `r11`.
- Fixed messages: a constant whose name `lib/syscalls.j10` already takes, such as `O_RDONLY`, now names that file and the program's own line; before, it gave the program's file with the declarations file's line number. A program whose name is taken by a folder is now refused before building, with a message; before, `ld` failed and jp10 called it a bug of its own.
- Every list jp10 looks things up in stops it with an internal error when an entry is missing (instructions, jumps, relations, flags after an instruction), instead of carrying on with a guess, as `opposite_jump` did.
- Fixed: `jp break`, `jnp break`, `break NAME` and `continue` after `jp` or `jnp`, inside a `preserve` block, jumped the wrong way (1.0 and 1.0.1). Leaving a `preserve` block with a conditional jump is made as the opposite jump over the putting back of its registers, and jp and jnp had no opposite. A jump with no opposite now stops jp10 with an internal error, and a test runs every conditional jump with `break`, `break NAME` and `continue`, inside and outside `preserve`, taken and not taken.
- Changed words, not rules: only `preserve` and `restore` put a register back as far as jp10 can tell, so a register changed and set back any other way (`mov n, n` too) must be listed in `changes`. The docs said "holds its starting value again", which promised more than the check does. The message now says "nothing puts rbx back before the closing } on line 12".
- Refused now (a bug fix): taking the address of a list of `reads` pointers, or passing it, as a pointer without the inner `reads`. Declare the pointer `*reads *u8`.
- New: `reads` pointers on the stack, in `data` and in struct fields; the type `*reads *u8`.
- Fixed: a decimal's bits read as a narrower whole number and passed to a wider parameter, such as `call one(f as i32)` with `f` in `xmm0` and an `i64` parameter, gave `movslq %xmm0, %rdi`, which did not assemble (1.0 and 1.0.1). The bits now go into the whole-number register first (`movd`), and are widened there; in a register and on the stack, to JP10 and to C, `as i32` and `as u32` (`tests/xmmbits`). Fixed message: `mov f as i32, w` with `w` an `i64` said "Change the size with cvtss2sd"; it now says that bits in an `xmm` register move only at their own size, and to `mov` them into an `i32` first (or `fit`, to narrow), with a failing program for each direction.
- Fixed: `arena_init` with a block near the largest `i64` overflowed when it rounded the block up to whole pages, and returned 0 (1.0 and 1.0.1). A block of more than 64 TiB (the arena's `MAX_SIZE`, which `arena_alloc` already refuses for a piece) now gives -22; the note is in `arena.j10`'s Changes banner. Found while looking for `sort_records`' mistake in `strbuf`, `files`, `heap` and `arena`: `heap` compares with `MAX_SIZE` before adding, `strbuf` checks each sum with `jno`, and `files` only adds lengths of texts and bytes it has read.
- **dupes: one directory entry reached by two spellings is one name (Dec 21, 2026, after nasmkit 8fe01ab).** `r/a` and `./r/a` are one entry, not a hard link: two names of one file are one entry when their folders are the same folder (device and inode, the folder not followed if it is a link) and their last names are the same, as nasmkit's `same_dirent`: the folder part as its `path_dir` gives it (up to the last `/`, its trailing slashes taken off unless it is only slashes, `.` when there is none, cut to 4095 bytes). Each name is compared with every earlier name of its file in inode order, so the spelling that sorts first is kept and the later ones are set aside (REPEAT): not "also named", and not counted in "files compared" or in `-v`. A real hard link is still "also named". Both exceptions for nasmkit's old bug are out: the random folders no longer skip a run where it could apply, and `options.sh` no longer lets "also named" lines differ; every case is compared byte for byte (standard output, standard error and status) with no options, `-v`, `-p`, `-q` and `-z` on the random folders, and with all of `options.sh`'s options. New: the random folders and `options.sh` also name a folder as `./d` and `d/`; a test names `r`, `./r` and `r/` in 15 orders, with `b` a hard link of `a`: one "also named", 3 files compared, the answer script's `-p` (which keeps one name for each file, the smallest, so treats two spellings as one already) and nasmkit's output byte for byte. With the dupes of before this change, `options.sh` finds 8 differences in 1,500 sets. With nasmkit's dupes here (`NASMKIT_DUPES`), no test is skipped.
- Fixed (the other AI's third round, Dec 21, 2026): a shift by a variable count whose place had its index in `rcx` was refused even where the index is read in time (`holes/rcx_i32.j10`, `rcx_odd.j10` in jp10-grok3). The register check marked `rcx` lost before it read the place; it now reads the place first, as `lower.c` works out the address first (`prepare_place`: an `i32` index widened into a scratch register, an index into items of an odd size multiplied into one), then marks `rcx` lost and reads again only the registers the shift names in its own address: the base, and a 64-bit index into items of 1, 2, 4 or 8 bytes. So `rcx_i64` and `rcx_ptr` are still refused, with the same message, and reading the index after the line is an error, as for any register a line destroys. The two holes as written had a mistake of their own, which the check now names: `rol n, v` on the line before puts `n` in `cl` and destroys `i`. Tests: `tests/shiftindex.j10` (both forms, in a copy with that line moved, run and compared), and failing programs for an `i64` index, a pointer, and the index read after the line; a broken copy that reads the whole place after `cl` is written.
- Fixed (the other AI's third round, Dec 21, 2026): `sort_records` with 2^62 keys or more doubled the count into a negative one, so no key was checked (`holes/nkey.j10` in jp10-grok3). Now -22 when `nkeys` is above `bytes` (a key takes at least a byte), before any arithmetic, and also when `n` times `bytes` is above the largest `i64` (each record's place is its number times `bytes`, which would wrap). Looked for other counts doubled or multiplied before they are checked: `sort`'s scratch sizes and `strbuf_replace` test theirs with `jno`; `heap`'s and `files`' doublings are of their own tables and buffers, bounded by memory already in hand; `hash`, `print`, `strings` and `term` multiply values, not counts. sort was never released, so no Changes note. Tests: `sortbad` with 17 keys in 16 bytes, 2^62 keys, the largest `i64` of keys, and 2^59 records of 16 bytes.
- `files` and `sort` (new in 1.1): a count below 0 gives -22. `file_read_full` gave 0; `file_write_all` gave 0 after `creat` had emptied the file, and now leaves it as it was. `sort_i64`, `sort_u64`, `sort_f64`, `sort_text` and `sort_text_reads` gave 0, as if sorted; `sort_records` already gave -22. Every other public function that takes a count says what one below 0 does: `print_bytes`, `eprint_bytes`, `hash_add` and `hash_bytes` do nothing, `bytes_equal` gives 1, `strbuf_add_bytes` and `strbuf_remove` give -22, and `heap_alloc`, `heap_resize` and `arena_alloc` give 0.
- Fixed: a copy of the project (with `cp -a` or `cp -p`, which keep the times) kept the jp10 of the first folder, which reads that folder's `lib/`, and `make` found it up to date (1.0 and 1.0.1). `make` now keeps the folder jp10 was built for in `.jp10-folder`, and builds jp10 again when it is another; the tests stop at once when the jp10 they test was built for another folder, and section 23 copies the project and checks that `make` builds it again, once.
- Refused now (a bug fix): a shift or rotate by a variable count with `via rcx`, such as `shl n, b[i] via rcx` (1.0 and 1.0.1). The address was put in `rcx`, then the count overwrote `cl`, and the line shifted the wrong item. The message is "via rcx is the register the count goes through", also when the count is already in `rcx`. A constant count does not use `rcx`, so `via rcx` stays allowed with one. The only other instruction with registers of its own is division, which already refuses `via rax` and `via rdx`.
- New names, which can clash with a program's own (the fix is to rename the program's one):
  - system calls: `getdents64`, `newfstatat`, `fstat`;
  - `strings`: `bytes_equal`;
  - `files`: `KIND_FILE`, `KIND_FOLDER`, `KIND_LINK`, `KIND_OTHER`, `FILE_CHANGED`, `FileInfo`, `Walk`, `file_info`, `file_info_follow`, `file_read_all`, `file_write_all`, `file_read_full`, `file_open`, `file_same`, `walk_start`, `walk_next`, `walk_skip`, `walk_end`, `path_join`, `path_base`, `path_dir_length`, `path_match`, `error_text`;
  - `sort`: `SORT_I32`, `SORT_U32`, `SORT_I64`, `SORT_U64`, `SORT_F64`, `SORT_TEXT`, `SORT_DOWN`, `sort_i64`, `sort_u64`, `sort_f64`, `sort_text`, `sort_text_reads`, `sort_records`;
  - `strbuf`: `StrBuf`, `strbuf_init`, `strbuf_add`, `strbuf_add_bytes`, `strbuf_add_i64`, `strbuf_add_u64`, `strbuf_insert`, `strbuf_remove`, `strbuf_find`, `strbuf_replace`, `strbuf_compare`, `strbuf_free`;
  - `hash`: `Hash`, `hash_bytes`, `hash_start`, `hash_add`, `hash_end`, `hash_file`.

**Notes for version 1.1.1 (released Dec 21, 2026, tagged `v1.1.1`; `jp10 --version` prints `JP10 1.1.1`).** What running 1.1 on Ubuntu 24.04 with gcc 13 found (1,269 passed, 4 failed, all jp10 learn). Nothing in the language changes.

- Fixed (jp10 learn): a lea that writes the register it reads, where the register goes in under one name and comes out under another (gcc 13's `leaq (%rdx,%rdx,4), %rdx`, `v4` in and `x1` out), was written as `mov v4, x1`, `shl`, then `add v4, x1`, reading `v4` after `x1` had destroyed it; jp10 check refused it, so it was never printed. It is now written by the register: `mov v4, x1` then `imul 5, x1`; with a shift and another register (`leaq (%rdx,%rsi,4), %rdx`) learn refuses it itself, with its reason. gcc 16 does the same in `tests/learn/inplace.c` (new), which section 24 runs as a lesson.
- Tests: the lessons' text (`tests/learn/*.expected`) is gcc 16's, and `LEARN_GCC` in `run_tests.sh` says so. With another gcc major version, each such comparison is skipped with a line naming both; the agreement with the C, in the three builds, and jp10 check still run. gcc 13 writes `months`, `fib` and `primes` differently, and they agree with their C. Three learn broken copies are caught only by that text (`%f` in the wrong register, the switch mask's comment one bit off, `r11` left out of `changes`); with another gcc they are skipped the same way, and the skips of the broken copies, which run in shells of their own, are now counted and listed.
- Tests: a pass line of more than one line has every line after the first indented, as a failure's already had: a broken copy's caught message with a line starting `FAIL` looked like a failure, and the count of failures after the broken copies counted it as one.
- Tried with gcc 16.2 (1,682 passed, 0 failed) and gcc 13.5 (Debian's, unpacked: 1,663 passed, 21 skipped, and 1 failed, the editor's "2 processes named menu", which passed in the run before it: see below).

*Later (Ted, Dec 21, 2026; not now):*

1. The three learn broken copies that only the lessons' text catches: give each a check that does not depend on gcc where one is possible, starting with `r11` left out of `changes`.
2. The editor test "2 processes named menu" (editor in a real window, under F9): make it wait for the earlier process to exit instead of counting while it closes. (Done in stage 10: it waits, and it counts only programs in its own run's folder, by `/proc/PID/exe`, so another copy of the project running its tests cannot make it fail. A `menu` and a `notty` of another folder run beside it all the time, to hold this.)

**Stage 9: where it stands** (kept up to date during the stage; enough to carry on from).

*What Ted asked for.* Libraries written in JP10, with no C: files and folders, sorting, text that grows (`strbuf`) and hashing (nasmkit's XXH64). `jp10 users NAME [FOLDER...]` with `--check`. A list of every public declaration in `lib/`, kept by `make test` (`jp10 public FILE`, `make public-list`). The target program `tests/dupes.j10`: nasmkit's dupes in report mode with one thread, same options, order and output byte for byte, reading as little as it can, and reading as well as `tac` and `menu`. Scripts that fill a difficult folder and work out the right answer with standard commands. JP10 added to a copy of nasmkit's benchmark in `bench/` (nasmkit's own repository is left alone). Threads, SDL, GTK and signals stay out.

*Finished when `make test` shows:* every earlier test passes; dupes is right on the difficult folder and byte-identical to nasmkit's on it and on 3 random folders, in the normal, junk and `--check` builds, and gives back all its memory; walking agrees with `find`, and sizes, dates and kinds with `stat`; sorting agrees with C on random and bad input, 0 to 1M items, within a time limit; `strbuf` agrees with a C model over 100k steps with guard bytes and leaks nothing; the hash agrees for every length 0 to 1000 and a large file; whole-file reading and writing handles empty, large, no permission, a full disk and a folder; `jp10 users` finds every use and no false ones (comments, strings); every new refusal has a failing program; the docs explain each library with examples that are built and run; broken copies include a sort that loses one item, a walk that stops at the first unreadable folder, a hash that skips the last bytes, and text that forgets its ending zero. After that: the benchmark with nothing else running (JP10, nasmkit, C++ and Python, one thread: start-up, small files, large files, hash speed, program size, lines of code; all four must give the same answer first; anywhere JP10 is slower, find out why and tell Ted before changing anything). Then a final report: totals and failures, dupes.j10's source, the public declarations, things to try by hand, what the tests do not cover.

*Decided with Ted.*

- `sort_records(p, n, bytes, at: i64, how)`: `at` is where the key is in each record, `offsetof(Item, size)`. At first the key was the address of the field in the first record, read as `reads *u8`; dupes then had 14 `as reads *u8`, all sort keys, and Ted decided on `offsetof` (now 0 `as reads *u8` in dupes, 24 `as` in all, from 38). `SORT_I32` and `SORT_U32` exist; `-22` if `at` is below 0 or the key does not fit in the record, the kind is not one, or `n` or `bytes` is below 0. The docs must say that the offset says nothing of the field's type, so a 32-bit field sorted as `SORT_I64` reads past it. sort was never in a released version, so the change needs no Changes note.
- **Several keys (after the benchmark).** `sort_records(p, n, bytes, keys: reads *i64, nkeys)`: `keys` holds two numbers for each key, where it is (`offsetof`) and its kind, the first key deciding. A list of numbers, not of structs, because an array of structs in `data` cannot have starting values yet; dupes keeps each list in `data`, `by_key : i64[8] = { offsetof(File, state), SORT_U64, ... }`. Inside, a merge sort of the records' numbers (as good as pointers, and no pointer subtraction is needed), then each record moved once along the cycles of the order, with one held aside; one piece of scratch (two lists and one record). `-22` also for `nkeys` below 1, and for any bad key. `sort_i64`, `sort_u64` and `sort_f64` go the same way with one key, which made them 10 to 25% slower on a million items (i64 random 161 to 198 ms; still far under the test's 3 s). If a place is named twice (only a broken sort does that), `place` stops the cycle instead of going round for ever, so a broken copy fails the tests and does not hang them. sort_records' change had a note in sort.j10's Changes banner, as the public list asks; it was taken out before main was pushed, as sort was never released.
- `sort_text(p: **u8)` and `sort_text_reads(p: *reads *u8)` share one private routine that takes `*reads *u8`, as does its scratch space; the scratch comes from the heap as `*u8`, kept for `heap_free`, and is made a `*reads *u8` with `as`. The docs show this for anyone making a list of texts on the heap.
- Only the system calls the libraries need are added (`open` is enough; no `openat`). New names are listed in each version's notes.
- Links are not followed (following them can come later as a new function). `FILE_CHANGED` is -5000: a file whose size, modification time or change time (seconds and nanoseconds) or link count differs between opening and the end of reading; the docs say that a change within one tick of the file system's clock can be missed. `FileInfo` has `ctime` and `ctime_ns`.
- `bytes_equal` goes in `strings`. No SHA-256: `--hash sha256` is checked, then dupes says "dupes: --hash sha256 is not in this version" and exits 2. `-D`, `-i` and `-L` are parsed and checked as nasmkit does, then "dupes: -D, -i and -L are not in this version", exit 2. `--help` is byte-identical.
- dupes checks `heap_in_use` at the end; measure what freeing everything costs and give it beside the benchmark.
- nasmkit's dupes is found through `NASMKIT_DUPES`, else `dupes` in `PATH`. Only `bench/dupes` needs it: the tests that compared with it were retired on Dec 26, 2026 (Ted).
- A library's Changes banner: `##` lines after its title banner, `##  Changes, newest first`, `##  2026-12-20  NAME`, `##      was: … now: … fix: … why: …`.
- `jp10 users`: with `--check`, show the change note when the error, or any line its message names, is a use, and test that case; a file jp10 cannot read is reported, never skipped in silence; if two libraries declare the same name, show each with its own uses.
- Measure the hash's rotates done with shifts against `rol`. Suggest `rol` only if it shows in dupes itself (see the benchmark below). It did, on large files; Ted decided to add `rol` and `ror` to the language (chapter 4), and `hash.j10` uses `rol`.
- No options library and no growing-list library in this stage (both in "Later, if needed").
- dupes' style: values that must last across calls in `rbx` and `r12`-`r15` inside `preserve`; pointers loaded once from `data` in each function; a record's address in two lines (`mov files, ref` / `lea ref[first], ref`). The option settings are one struct, `options : Options`, in `buffers`; `start` sets the two that do not start at 0.
- Messages that name the option name it as typed, as nasmkit does (`option --pref given more than 16 times`).
- **A hard link was lost from the report when its file was named twice** (`dupes a a b c`, with `b` a hard link of `a`, did not show "also named b"; `dupes a b c` did). In `match_files`, after the second `sort_by_inode`, `p` moved onto the REPEAT, which is in no group, and the link took its group 0. Fixed: `p` does not move onto a REPEAT. nasmkit has the same bug and will be fixed there too. Until then the comparison with nasmkit leaves out the runs where it can apply (a path found twice, followed in byte order by another name of the same file), and the case is tested alone (`tests/dupes-scripts/twice.expected`). **Both exceptions come out of the tests as soon as nasmkit is fixed:** in `tests/run_tests.sh`, the random folders that are `risky` (where only the answer script is compared, not nasmkit), and in `tests/dupes-scripts/options.sh`, the allowed difference of the missing "also named" line. Then the random folders and the options are compared with nasmkit's dupes everywhere, with no difference allowed.
- dupes reads what nasmkit reads, so that `-v`'s bytes-read count is the same: the first 4096 bytes of each file that shares its size with another, the whole of each that also shares that hash and is larger than 4096 bytes, then byte by byte.

*Built so far.* `lib/files.j10`, `lib/sort.j10`, `lib/strbuf.j10`, `lib/hash.j10` and `bytes_equal` in `lib/strings.j10`, each tested in section 23 against something independent: the walk against `find` on the difficult folder, `file_info` against `stat`, whole files read and written in every case above, `path_match` against `fnmatch` (`tests/tools/globagree`), sorting against C (`tests/tools/sortagree`, timed), `strbuf` against a C model in normal and `--check` builds (`tests/tools/strbufagree`), the hash against an XXH64 in C that checks itself against the published values (`tests/tools/hashagree`). `check_libs` runs quick versions of these for the broken copies; the four broken copies above are caught. dupes in section 23: `tests/dupes-scripts/answer.sh` works out the right answer with `find`, `cmp` and `awk` alone (one name for each file, the smallest; groups as `-p` prints them), and dupes is compared with it and, byte for byte (standard output, standard error, status), with nasmkit's `dupes -j 1`: on the difficult folder (`tests/dupes-scripts/make-folder.sh`) with 7 sets of options in the normal, junk and `--check` builds and a build where every hash is 0 or 1 (`tests/dupes-scripts/hash01.mut`, applied to a copy of `lib/hash.j10`), so only the byte-by-byte compare keeps different files apart; and on 60 random folders from `tests/tools/dupesfolder` with fixed seeds (copies, one byte changed at the start, at 4096 and at the end, empty files, hard links, links, pipes, an unreadable file and folder, odd names, and the same place named twice), all in the normal build and a quarter in the other three. 6,000 random sets of options agree with nasmkit (`tests/dupes-scripts/options.sh`). dupes exits with 3 if it has not given back all its memory, so the status compare checks that too.

"No memory" (after the benchmark, asked by Ted): `tests/nomem/nomem.j10` runs under `ulimit -v 65536`. Sorts too large for the limit give -12 and leave the list as it was; with the heap used up, `sort_i64`, `sort_text_reads`, `sort_records`, `strbuf_init`, `strbuf_add`, `strbuf_insert`, `strbuf_replace`, `walk_start` and `walk_next` give -12, `path_join` 0 and `file_read_all` -12, each changing nothing, while `hash_file` needs no memory and works; given the memory back, each works, and nothing is left on the heap.

`jp10 users` and the public list are in section 23: the uses of `area` and `SIDES` in `tests/users` (two libraries named `shapes`, and names that only look like uses), `--check` with `tests/users/changed-shapes.j10` in place of one, a file and a folder it cannot read, `lib/` against `tests/public.list`, and in a copy a changed constant and a removed function that fail without notes and pass with them; `make public-list` refusing a change with no note and leaving the list as it was; and a second change to the same name on the same day, refused without its own note and accepted with it (before, a second note with the same date and name was not counted).

*The benchmark (done, 2026-12-19; nothing in JP10 or dupes changed, Ted decides).* `bench/dupes/run.sh` (`run.py` until Dec 22, 2026) is nasmkit's benchmark with JP10 added (its `cpp/` and `python/` as they are, its data made again in JP10 by `gen_data.j10`; SHA-256 left out), launched by `bench/measure.c` (no C library, so its own memory does not count); results in `bench/dupes/RESULTS.md`. `bench/primes/run.sh` gives time, memory, start-up, size and lines; results and causes in `bench/primes/RESULTS.md`. One thread, against nasmkit: start-up 0.24 ms against 0.33; memory always less (under 0.3 to 9.8 MiB against 2.0 to 12.8); file 48 KiB against 129 (nasmkit's is the whole app); 1,368 lines of code against 1,781. JP10 is clearly slower on files: small 465 ms against 256 (C++ 294), mixed 166 against 106, large 335 against 288. Why, measured with `bench/dupes/stages.py` (a copy that times its stages) and gdb samples:

- **Sorting** (32% of small). `sort_records` takes one key, so dupes sorts with 24 stable passes (inode 3 x 2, key 4 x 3, group 4, groups 2), each moving whole 88-byte records 8 bytes at a time through a merge sort, with new scratch from the heap each time (10,196 page faults against nasmkit's 2,756). nasmkit sorts a list of pointers 6 times, each with one compare function over all the keys. `sort_by_group`'s pass over the paths takes every file, also those in no group, which nasmkit's compare skips: 14 ms on small (3%).
- **Hashing per file** (44% of small). `hash_file` opens, `fstat`s (`file_open`), reads, `fstat`s again (`file_same`, for `FILE_CHANGED`) and closes: two system calls more than nasmkit's open, read, close, for every one of 40,000 files.
- **The two `fstat`s, measured (results in `FSTAT.md`; its script is gone, as the question is settled; nothing changed).** Without them: small 321 to 283 ms (12%), mixed 135 to 130 (3%), large 345 to 342 (1%). Leaving them out only for the first 4096 bytes, which always take one read, saves nearly all of it: small 281 ms. What that would lose, for a file read in one go: `FILE_CHANGED` for a file that changes between open and close, which now makes dupes report it and exit 1; and a file whose size changed between the walk and the read would no longer be noticed there. No wrong group could come of it: files are grouped only after the byte-by-byte compare, which reads both files again and treats a difference in length as different files. At worst two copies, one of them changing while dupes runs, are not shown, and no error says why. nasmkit does no such check at all. `hash_file` is public, so changing what it promises needs a note. **Decided with Ted: check only files that take more than one read.** `hash_file` now opens with a plain `open`; when a second read is needed it looks at the file by its path (`file_info_follow`, as `open` follows a link) and checks it with `file_same` at the end. What can be missed is said in its comment and in the docs (section 21): a change in a file read in one go, and in a longer one a change during its first 64 KiB. hash was never released, so no note. A test: a 20 MB file that grows while it is hashed gives `FILE_CHANGED`.
- **The rotates.** In memory, shifts 8.85 GB/s, `rol` 17.12 (C++ 12.62): the shift loop is held by its extra ALU work (two shifts, an `or` and a `movabsq` before each `imul` with a 64-bit constant), `rol` by `imul`. In dupes it shows only on large files: large 335 against 314 ms (6%), mixed 166 against 162, small none. So `rol` would show, a little, where files are large.
- **primes**: JP10 38 ms, C 21, C without vectors or built-ins 25: a branch per byte in the counting loop where gcc has none (5 ms), `n` compared in memory (2 to 3 ms), the rest not measured (see its RESULTS.md).

*Done since the benchmark:* several keys in `sort_records`; `rol` and `ror` (chapter 4); hash_file's two `fstat`s measured in a copy, then (decided) only for files that take more than one read (see above); the primes loops stay as they are, written the plain way on purpose; "no memory" tested under `ulimit -v`; the docs: `docs/reference.md` sections 18 to 21, files, sort, strbuf and hash, each with a whole program that the tests build, run and compare with `docs/examples/NAME.out`, `bytes_equal` in section 13, and the cheatsheet (the `as`/scratch example and the key lists are in `ages`, the wrong kind is shown and said plainly, the `FILE_CHANGED` tick is in section 18; doccheck now also reads `lib/*.j10`, so a name a library declares is no placeholder); the final report, `REPORT.md`.

*main pushed without a tag (Ted, Dec 2026), then tagged 1.1 (Dec 21, 2026, with both things left done):* ahead of 1.0.1, on its way to 1.1; the README says so, and that jp10 learn is unfinished. The never-released note in `sort.j10` is out (it was the only note), and the public list has none. *Left.* 1. jp10 learn, parts 3 and 4 (done Dec 21, 2026; the next things for it are in "jp10 learn: where it stands"). 2. nasmkit's fix of its hard-link bug, then its two exceptions out of the tests (see above): done Dec 21, 2026, below.

*The other AI's second hunt (Dec 20, its programs in `holes/` of a copy):* five faults, each fixed with a failing program or a test, and in the notes for 1.1: a shift by a variable count `via rcx` (refused now, a commit of its own); `f as i32` into a wider parameter, which did not assemble (a commit of its own), and the wrong advice for `mov f as i32, w`; `sort_records`' offset near the largest `i64`, and the same overflow in `arena_init`; a count below 0 in `files` and the sorts (-22, and `file_write_all` no longer empties the file); and a copy of the project that kept the first folder's jp10.

*Known faults found during the stage.* All fixed (see the notes for version 1.1): the circle of an xmm and a whole-number register (now through `r11`, tested by `tests/tools/argmix` with a fixed seed: 1,500 calls whose whole-number and decimal arguments, `as u64` and `as f64`, and loads through argument registers read each other's registers, in the normal and test builds); the lookups that carried on (`step_kind`, which also covers `lower_decimal`'s filter; `flags_after_op` and `walk_op`; `jump_bit` and `other_kind`, with `NJUMPS` from the table; the relation functions and `lower_dec_test`; an `xchg` between the two kinds of register in write.c); and the two messages. write.c's switch over step kinds has no `default`, so `gcc -Wall` names a missing one.

*Running the tests.* The last test, that the tests wrote nothing into `lib/`, compares `ls -la lib`, whose `..` is the project's own folder: it fails when something is built in the root folder while the tests run, so it fails if Ted builds there during a run (Dec 20: Ted rebuilt `bits` at 07:47 to show someone, during a run, and the check failed; no test builds in the root, and a fresh clone passed). A failure of this check alone, with something built in the root folder at the time, is not a fault of the tests. `JP10_NO_SKIP=1 make test`, with `NASMKIT_DUPES` set to nasmkit's built dupes (`apps/dupes/build/dupes` in nasmkit) unless `dupes` is in `PATH`. The tests never run nasmkit's dupes with `-D`, `-i` or `-L` on anything but a fresh copy, and always without a terminal.


**jp10 learn: where it stands** (between stage 9 and stage 10; kept up to date, enough to carry on from).

*What Ted asked for.* `jp10 learn count.c` shows every function of a C file in JP10, as gcc compiled it, with the C line beside the first instruction that came from it; `jp10 learn count.c NAME` only that function; the output can be built and changed. For reading and learning: it shows what gcc really did. Not a C compiler; nothing it prints is used by the translator. It only compiles the C, never runs it. Being honest matters more than covering everything: a function it cannot translate exactly gets no JP10, only the C line, gcc's instruction and the reason, and the others go on; at the end it says how many were refused, and exits with an error status. It never prints what it is not sure of, and never leaves an instruction out without saying so. C names are kept (a JP10 word or register name changed a little, and said so); a value with no name is `v1`, `v2` with a comment; `reads` for a pointer to const; `returns`, `uses` and `changes` from what the code does, and jp10's own check must agree; blocks, `else`, `loop`, `break`, `return` as Ted would write them; a jump out of several blocks is `break NAME`, or a loop that runs once where there is no loop to leave (counted); `preserve` as gcc saved registers, naming which; only the sections needed at the top; where JP10 has no instruction for gcc's, the JP10 steps that do the same, with gcc's instruction in the comment ("gcc: sete"). No labels, no new syntax, no language change without Ted: what the tool lacks is reported, with how often it came up. Out: programs without their C, optimised code such as -O2, C++, threads.

*gcc's options* (Ted's; all 806 functions of JP10's source and test tools can be written without labels with them): `-Og -g -fno-jump-tables -fcf-protection=none -fno-stack-protector -fno-if-conversion -fno-if-conversion2 -fno-optimize-sibling-calls -mno-red-zone -ffixed-r11 -ffixed-xmm15`. The last two keep gcc off JP10's scratch registers almost everywhere; a function that still uses one is refused. Suggested in part 1, each tried on the lessons: `-fno-pie` (plain addresses and calls, as JP10 links with `-no-pie`), `-fno-builtin` (a call in the C stays that call: `printf` is not turned into `puts`, nor `strlen` into a loop), `-fno-inline` (each C function stays a function), `-fno-shrink-wrap` (registers are saved at the entry, so one `preserve` block covers the function), `-fno-stack-clash-protection` (Debian's gcc probes large frames by default), `-U_FORTIFY_SOURCE` (Ubuntu's gcc would call `__printf_chk`). Not suggested: `-fno-bit-tests`, which turns lesson 6's 13-line bit test into a 40-line tree of compares. `-mmove-max=64`, to keep struct copies out of the `xmm` registers, is refused by gcc 16 (only 128, 256, 512).

*The four parts*, each committed and then stopped, each with its own tests and the broken copies that fit it; until a part is built, what it covers is refused with a reason. 1. On paper (done; Ted's answers awaited, below). 2. The tool, for whole numbers, pointers, text, `if`, loops and calls: lessons 1, 2, 4, 5, 9, 10, 11, 12. 3. Decimals, structs, arrays of structs, `switch`, calls to the C library: lessons 3, 6, 7, 8. 4. 500 random C functions from a script with a fixed seed, the run on JP10's own source (counts translated and refused, the five most common reasons), and the docs (`docs/`, with one lesson worked through).

*Finished when `make test` shows:* every earlier test, and every skip rule; each lesson's output builds with no edits, errors or warnings; each lesson function gives the same result as the C and leaves the same memory, for 10,000 random inputs and the difficult ones (0, -1, the largest and smallest numbers, empty text, an empty array), in the normal, junk and `--check` builds; the same for at least 500 random functions (inputs where C has no defined answer left out); on JP10's own source it never crashes or hangs, and each function is translated and accepted by `jp10 check`, or refused with a reason; C that does not compile shows gcc's own message and gives an error status; it works with the gcc here (which versions were tried, and what happens with others); broken copies include at least a jump turned round, a flag-changing instruction moved, a missing widening, a register left out of `changes`, and a refused function printed anyway. The final report: totals and failures, the full output for the linked list and for the file with five functions, the counts from JP10's own source, things to try by hand, what the tests do not cover. Commit only when Ted says so at the end.

*Part 1: the files that change.*

- `src/learn.c` (new): runs gcc and objdump, reads their output, and holds the function as blocks of gcc's instructions with the C lines and variable locations. `src/learn_shape.c` (new): finds the loops and blocks in gcc's jumps and turns them into `loop`, `break NAME`, `else` and `return`, or refuses. `src/learn_write.c` (new): names, types, the contract lines and the JP10 text. Before printing a function, `learn` runs jp10's own parse and check on what it wrote; a function the check refuses is refused, with the check's message, never printed. These three use the translator; the translator never uses them.
- `src/main.c`: the `learn` command and its usage line. `Makefile`: the new files.
- `learn/` (new): the twelve lessons, C and JP10, and `README.md`. The hand-written JP10 is what part 2 and 3 compare the tool's output with: a difference is either a mistake in the tool or in the hand version, and is reported.
- `tests/run_tests.sh`: a section for `learn`. `tests/learn/` (new): refused C with the expected reasons, a C file that does not compile, the lessons' expected output. `tests/tools/learnagree.c` (new): for each lesson function, random and difficult inputs run through the C and through the JP10 (a JP10 driver program per lesson), results and memory compared, in the three builds. `tests/tools/cgen.c` (new, part 4): the 500 random C functions. `tests/mutants/`: the five broken copies.
- `docs/learn.md` (part 4) and a line in `docs/reference.md`'s commands table.

*Part 1: how it reads gcc.* `gcc -c -g FLAGS -o TMP.o FILE.c` (a failure shows gcc's message, status 1); `objdump -d -r --no-show-raw-insn -w TMP.o` for the instructions in AT&T form, with the relocations that name what a call or a global is; `objdump --dwarf=info,loc` for each function, its parameters and variables, their types (base types, pointers, `const`, structs with each field's offset, arrays) and where each lives over which addresses (a register, the frame, or nowhere: removed by gcc); `objdump --dwarf=decodedline` for the C line of each address; the C file itself for the text of the lines. Tried on `fib.c`: `n` is in `rdi` until 0x11 and in `rbx` after it, as the hand-written lesson says. Needed: gcc and binutils (objdump), which jp10 already needs (`as` and `ld` are binutils). Tried here: gcc 16.2, binutils 2.47.50. objdump's text is read strictly: output it does not expect is refused with a message, never guessed at. An option the gcc does not have (older gccs lack some) is left out and said so on standard error; a missing `-ffixed-r11` or `-ffixed-xmm15` is an error.

*Part 1: what gcc does, and how it is shown* (from the twelve lessons; the hand-written JP10 does this):

- gcc's loops jump to their test at the bottom first. JP10 shows `loop { test; J break; ... }`, J being the jump that leaves; where gcc jumps back at the bottom instead, J is its opposite and the comment says so ("gcc: jne back").
- gcc's `if` jumps over the C's block, the opposite of the C's test; JP10's jump at the top of a block does the same, so the jump is gcc's own: `cmp c, v1` / `jne { add 1, n }`. Where the jump goes to a block placed elsewhere (a shared `return -1`, the else part), JP10 writes the block where the jump is, with the opposite jump, and the comment names gcc's.
- A small block reached from two places, such as a `return` or one line, is written in both (3 times in the lessons); a loop that runs once was not needed in the lessons.
- A variable keeps its C name in the register it starts in; in another register it is `n2`, `n3` with a comment ("n, kept across the calls"). One register may hold several variables: JP10's two names for one register.
- A value's JP10 type follows its use: gcc's `movzbl` into `eax` then `testb %al` is a `u8`, and JP10 writes `movb`. The comment says "gcc: movzbl". A wider or narrower form of gcc's instruction is written only where every bit read later and every flag a jump reads is the same; otherwise the function is refused.
- `lea` for arithmetic becomes `mov` and `add`/`sub`/`shl` or `imul`, naming gcc's `lea`; only if no jump after it reads flags those set, else refused. `lea` for the address of an item becomes JP10's `lea items[i], p`, which uses `r11` when the item size is not 1, 2, 4 or 8 (`r11` then in `changes`; gcc's `salq`/`addq` named).
- `movq %rdi, %rax` / `cqto` / `idivq` is one `idiv b, a -> q, r`, gcc's three instructions named.
- `sete` and the like: `mov 0, z` / `jne { mov 1, z }` (mov leaves the flags), naming gcc's.
- `pxor %xmm0, %xmm0` before `cvtsi2sd` only breaks a wait on the old value: not written, said in the comment.
- `testq` on a pointer is `cmp 0, p`: JP10 refuses `test` on pointers; the flags for `je` and `jne` are the same.
- `comisd` is `ucomisd` (the same flags; it only also signals for a quiet not a number). `jbe` after it, which JP10 allows only past a `jp`, gets `jp { jbe { ... } }`, which is gcc's meaning: its `jbe` is taken for not a number too.
- A rotate count the C masks (`k & 63`) and gcc leaves to the processor gets the C's `and 63` back: `--check` stops on a count of 64 or more.
- A variable that takes over another's register (`j = n - 1` in `rsi`) needs `mov n, j`, which JP10 writes as `movq %rsi, %rsi`: one instruction more than gcc, said in the comment.
- Recursion and calls between functions of the file: contracts worked out from the callees first, and round again for a loop of calls until nothing changes.
- `push`/`pop` of `rbx`, `rbp`, `r12`-`r15` is `preserve REGS { ... }`, gcc's registers in gcc's order in the comment; gcc's `subq $8, %rsp` to line up the stack is JP10's own business, said once.
- The hand-written lessons pass `jp10 check`, and a driver run on a few inputs each agrees with the C in the normal, junk and `--check` builds.

*Decided with Ted (part 1).* All eight suggestions, and the suggested options, with three additions:

1. C's silent cut of a `long` to an `int` (gcc's 32-bit instruction reading the low half of a register written as 64 bits): refused for now, counted on JP10's own source and the random functions in part 4, then decided. No language change yet. **Decided (Ted, Dec 21, 2026): it stays as it is, refused.** Counted in part 4: 29 of the 1,031 refusals on JP10's own source, 174 of the 307 in the 500 random functions; 29 on real code is too few to change the language for.
2. The top half of a 128-bit multiply (division by a constant): a call to `mul_high_u64` or `mul_high_i64` of `lib/wide.j10` (until Dec 27, 2026 an `asm` block with gcc's one instruction), and a comment explaining the division. **Below it, a comment with the way one would write it in JP10** (`div 10, x -> q, r`), saying that gcc's one instruction is faster and that `div` is the one to use unless one has measured.
3. `if` where JP10's `if` gives exactly gcc's instructions: gcc's `cmp X, Y` and a jump over a block is `if Y REL X { ... }`, REL being when the block runs (`cmpb %sil, %al` / `jne` is `if v1 = c`); `test` stays `test` and a jump, as `if` would write `cmp $0`. **Every jump that reads backwards, such as `je { return 31 }`, gets its meaning in words**: "only when m is not 2: skip this if it is".
4. No `main`: `library NAME`, every function `public`. `main` becomes `start`; `return X` is `call exit(X)`.
5. C library calls: `use cstd` or `use cmath`, only what those declare; another C function is refused, naming it.
6. `char` and `char *` are `u8` and `*u8`; `signed char` is `i8`; a plain `char` gcc sign-extends is read `as i8` there, with a comment.
7. Struct copies through `xmm0`: two 8-byte `mov`s through `r11` for each 16 bytes, naming gcc's instructions.
8. **The hand-written lessons are the expected output.** Where the tool writes something different that is just as good, both are shown to Ted; the tool is not bent to match.

The hand-written lessons have these changes since part 1: `if` where it gives gcc's instructions, the words beside each jump that reads backwards, the `div` comment in `divide.j10`, and two mistakes fixed (`primes.j10` has six functions, not five; `cheapest`'s comment had `jbe` the wrong way round).

*Part 2: where it stands* (whole numbers, pointers, text, `if`, loops, calls; lessons 1, 2, 4, 5, 9, 10, 11 and 12). Done, with the full `make test` passing; committed a lesson or two at a time.

- **The files.** `src/learn_read.c` runs gcc with the options above and objdump three times, and reads the instructions, the debugging information (functions, parameters, variables, types, location lists) and the line table. `src/learn.c` does the rest, in the steps its head comment lists: blocks, values, types, shape, text, contract; then `jp10 check` on the whole file, run as a separate process (jp10 stops at an error, so it cannot check in-process). `src/learn.h` holds their types. Two files, not the three planned: the shape and the text share too much to part well. `main.c` has `jp10 learn FILE.c [NAME]`.
- **How a value becomes a name.** Each register's values are "webs": from where gcc writes it to where it is read, joined where paths meet if it is still to be read. An instruction that reads and writes one register (two-address, and `lea k(%r), %r`) keeps one web, unless the debugging information gives the two values different C names; then JP10 copies first (`mov n, j`, "gcc: none; j takes over n's register"). A web's C name is the variable the location lists put in that register where it is written or read. **When the register has two names at once** (gcc 13 and 16.2 both list `b` and `t` for `rdx` in `gcd` just after the `idiv`), the one the writing instruction's C line gives a value to (`long t = a % b;`: before `=`, a compound assignment, `++` or `--`); otherwise the one in no other register there (decided with Ted after part 2). A second web with the same C name is `n2`, and its comment says why when the code shows it: "n, kept across the calls" (a register calls leave alone, holding it at a call), "a, where idiv wants it", "where idiv leaves the remainder" or "the quotient", "n, where mulq leaves the top half", "rest, out of rdx, which idiv uses" (copied out of `rax` or `rdx` with a division to come); else "n, here too"; a C name JP10 keeps for itself gets `_` and says so on the declaration. Its type: the C's type (`char` is `u8`, `signed char` `i8`, `const T *` `reads *T`); a named value read wider than its type is the widened copy (`i, widened to 64 bits`); webs joined by a move, arithmetic or a compare share a type, the C's name deciding, then the jumps, shifts and divisions that read them; a byte with nothing to say is `u8`, another number signed.
- **The shape.** Dominators give the loops (a back edge into a block that does not dominate it is refused: a loop with two ways in); a loop's follow is where its head leaves to. Post-dominators in each loop give where the two ways of a jump meet. A jump to a short way to a `ret` (at most three lines) gets the return written where the jump is. `loop { ...; J continue; break }` and `loop { ...; J break }` become `loop { ... } J`. A block reached twice is refused; no loop that runs once was needed yet. `if` where JP10's `if` gives gcc's `cmp` and jump; else the jump, and the words when it reads backwards.
- **Folded into one line.** A call's argument moves and the move of its result; the move into `rax` before a `ret` (`return X`, widened the way gcc widened it); `movq %rdi, %rax` / `cqto` / `idivq` and a store of the remainder (`idiv b, a -> q, rest2[0]`).
- **What JP10 has no instruction for.** `lea` arithmetic: `mov`, `shl`, `add`, `sub` or `imul`, naming gcc's `lea`. `sete`: `mov 0, z` / `jne { mov 1, z }`. `xor %eax, %eax`: `mov 0`. `testq` on a pointer: `cmp 0, p`. One-operand `mulq`/`imulq`: a call to `lib/wide.j10` since Dec 27, 2026; before, an `asm` block with gcc's instruction, and the `movabsq` of its constant inside it when nothing else reads it (JP10 wants one name for an `asm` block's result register, and gcc may load the constant into that register); below it the division it stands for, worked out from the constant and checked, and "Written by hand: div 10, n -> q. gcc's way is faster; div is the one to use unless you have measured." A rotate by a count: `and 63, count` first, as `--check` wants it said.
- **The flags.** gcc's last flag-setting instruction before a jump must be the last one in the JP10 too; JP10 written for gcc's `lea` or `xor` changes them, and a jump after that is refused.
- **The contract.** `changes`: what the function's lines write, what JP10's own steps write (`idiv`: `rax`, `rdx`), an argument register only where a call loads it, and the callees' changes, round again until nothing changes; less the result register and what `preserve` puts back. In a library jp10 check does not warn of a register listed and never changed, so this must be exact on its own (found on `lcm`: `rdi` was listed).
- **Refused in part 2, with the reason:** decimals, structs, arrays of structs, a `switch` (its C line), calls to functions not in the file (the C library), globals, variables on the stack, `main` (it becomes `start` in part 3), a jump out of the function, C's silent cut (decision 1: gcc reads part of a register written whole), an instruction it does not know, and whatever jp10 check refuses (its message, and every caller is refused too).
- **The tests (section 24).** Each lesson: the output is `tests/learn/LESSON.expected` (the tool's own output; see the differences below), it builds and checks with nothing to say, and `tests/tools/learnagree` runs each function on 10,000 random inputs and the difficult ones through its C and its JP10, in the normal, junk and `--check` builds; results and the memory left behind must be the same. Inputs where C has no defined answer are left out (a division by 0, `INT64_MIN / -1`, `-k` for `k = INT_MIN`, `%` of `INT64_MIN`, overflowing `lcm`), and so are those that take too long (`fib` above 25, `sum_primes` above 300). `tests/learn/widen.c` holds three widenings gcc does each way; `tests/learn/inplace.c` a lea that writes the register it reads under a new name (written by the new name, or with a shift refused by learn: found with gcc 13, where a random function had `v4 and x1 are two names for rdx` from jp10 check). `bits` exits with 1: `parity` is refused (decision 1), and a test checks its C line, gcc's instruction and the reason. C that does not compile shows gcc's message, status 1; `jp10 learn FILE.c NAME` shows one function; a name the file does not have is an error. Broken copies (`tests/mutants/learn_*.mut`, caught by `check_learn`): a jump turned round, the compare written one line early (a flag-changing instruction between it and its jump), a missing widening (`as u8` left out), `rdx` left out of every `changes`, a refusal that does not stop.
- **Differences from the hand-written lessons**, to show Ted (decision 8; the tool is not bent to match): no lesson title or prose at the top; "no name in the C" where the hand version says what the value is (`d * d`); "n, here too" where it says why, now only where the code does not show why (`to2` in `copy`, `j2` in `pairs`); a new `v` name for each value where the hand version reused one; the C line beside gcc's first instruction for it, where the hand version sometimes moved it to the line that reads better; "gcc: jne back" on the jump, not on the compare; the constant of a 128-bit multiply as an argument of the call to `wide`. `gcd`'s remainder is `t`, as in the hand version, since the rule above. The JP10 instructions are the same in every lesson but these: `copy`, `reverse` and others have the same lines; `lcm`'s `changes` matched once `rdi` was taken out.
- **Tried with** gcc 16.2.0 and GNU objdump 2.47.50 (Debian), and in 1.1 with gcc 13 (Ubuntu 24.04). The `.expected` texts are gcc 16's: `LEARN_GCC` in `run_tests.sh` names it, and with another gcc major version that comparison is skipped with a line naming both (gcc 13 writes `months`, `fib` and `primes` differently, and they still agree with their C); everything else runs. Other versions: an option the gcc lacks would stop gcc with its own message (part 4 leaves out the optional ones and says so).

*Part 3: where it stands* (decimals, structs, `switch`, the C library; lessons 7, 3, 8, 6, then `use cstd`/`use cmath`, in Ted's order, each committed and then stopped). Each lesson: the output is `tests/learn/LESSON.expected`, the lesson is in the three loops of section 24 and in `check_learn` (section 12), learnagree has its functions, and broken copies that fit it.

- **Lesson 7, structs: done.** The `xmm` registers are followed like the general ones (`NR` 32, `NG` 16 the general ones): a decimal's type is the C's, or `f64`/`f32` from gcc's instruction; parameters take `rdi`... and `xmm0`... each in turn (`param_reg`), a decimal result comes in `xmm0`, and a call changes every `xmm`. `pxor x, x` is `mov 0.0, x`, or nothing when only `cvtsi2sd` follows it ("gcc: pxor ... first"); `movsd`/`movapd` are `mov`; `comisd` is `ucomisd` ("which sets the same flags"). After a decimal compare a written `jb`, `jbe` or `je` gets `jp { ... }` around its block, or `jp break` before it; with an `else`, or to a return, it is refused for now. A pointer to a struct is `*NAME`, and the struct is declared at the top (`struct  public NAME { ... }`, C's padding as `_pad: u8[N]` fields); a field is `p.count`, `items[i].price`, `items[2].id`; a struct as a value, an array variable, a field inside a field are refused. gcc's own scaling of an index into items of 16 bytes or more (`movq %rdx, %rax; salq $4, %rax`) is folded: with `addq %rdi, %rax` after it, `lea items[i], p`; as an index scaled by 1, `items[i].price`, the line naming gcc's two steps. An index into items whose size is not 1, 2, 4 or 8 puts `r11` in `changes`. A block of one line that goes straight on to where two ways meet is written in both (`lea items[i], best` in `cheapest`). An `if`/`else` whose jump goes to the block placed first in gcc's code writes that block first; `testq %rax, %rax` on a pointer can be `if best = 0`. Fixed on the way: `learn_read.c` read every field's offset as 0 (objdump writes `DW_AT_data_member_location:` with no space). Learnagree: 16 `struct item` in a 256-byte slot (prices with 0, -0, both infinities, not a number, the largest and smallest), a decimal result compared bit for bit, `cheapest`'s pointer as the item's number. Broken copies: `learn_no_jp` (no `jp { }`), `learn_field_wrong` (the next field's name), `learn_r11_forgotten`.
- **Lesson 7's differences from the hand version**, to show Ted: the same JP10 instructions and contracts; the differences are those of part 2 (`v1`/`v2` where the hand says `p` and what the value is, the C line beside gcc's first instruction for it, `jbe { lea items[i], best }` on one line), and two new ones: the `ucomisd` line names gcc's `movq %rdx, %rcx; shlq $4, %rcx` that it folds (the hand leaves them unsaid), and gcc's instructions keep objdump's spelling (`shlq`, where the hand has `salq`).
- **Lesson 3, decimals: done.** Both functions were written once lesson 7 was in; two changes for it. gcc's `pxor %xmm0, %xmm0` giving the result straight to a `ret` is `return 0.0` (so `jne { return 0.0 }`, as in the hand version). A widening move from memory names gcc's instruction (`mov a[i], v1  # gcc: movslq`), as the hand versions do; the earlier lessons' output does not change. Learnagree: `largest` and `average` on 64 `int` and `n` from 0 to 64, `average` bit for bit. Broken copies: `learn_divsd_swapped` (a decimal instruction's operands the wrong way round), `learn_zero_dropped` (every `pxor` taken for one that only breaks a wait). Differences from the hand version, all of part 2's kinds: `v1`, `v2`, `v3` with "no name in the C" where the hand has `r` and says "n as a decimal", "the answer"; the `regs` in the order first used; `return 0.0`'s note says "gcc: je to it   gcc: pxor %xmm0, %xmm0" where the hand says "gcc: je to a pxor %xmm0, %xmm0 at the end".
- **Lesson 8, the linked list: done**, with no change to the tool: the same JP10 instructions as the hand version. Differences, all of part 2's kinds: `p2` ("p, here too") where the hand has `last` ("p, one step behind"); the jump's note "gcc: jne back" on `je break`, not on the compare; `testq %rdi, %rdi` in full; no `return p;` beside `return p2`, as gcc's line table gives that `ret` the loop's line (the hand moved it). Learnagree: 16 nodes in a 256-byte slot, each `next` the number of the node it points to, then the first node's number; the C and the driver turn them into pointers; lists of 0 to 16 nodes in a random order, `list_last`'s pointer as the node's number. Broken copies: `learn_loop_jump_same` (`} je` where `} jne` is right), `learn_copy_dropped` (`mov p, p2` left out as a copy of the same C name).
- **Lesson 6, switch: done.** A `switch` line is no longer refused (jump tables are off in gcc's options, so gcc writes compares and jumps). gcc's bit test is kept: `testl $5546, %eax` on a value written as 64 bits is written `test 5546, v1` on the whole register, "gcc: testl, on the low 32 bits: the same flags", allowed only for a mask whose top bit is clear (`narrow_test`; then ZF comes from the same bits and SF, CF and OF are 0 both ways), and the value tested by the mask is `u64`. The mask is explained where gcc built it as `mov $1, %rax; mov %edi, %ecx; shl %cl, %rax` (`bit_test_of`): "only when month is 1, 3, 5, 7, 8, 10 or 12: skip this for the others". Learnagree: `days_in_month` on months mostly from -3 to 16 and any `int`, `leap` 0, 1 or any. Broken copies: `learn_switch_signed` (`if month > 12` without `as u32`), `learn_mask_words_off` (the months one bit off). Differences from the hand version: the same instructions, but the end, where the tool follows gcc's order, `jne { return 28 }` / `return 29`, and the hand has `je { return 29 }` / `return 28`: just as good, to show Ted. The rest are part 2's kinds: `v1`, `v2` where the hand has `bits` and `count`; the C lines as gcc's line table gives them (line 4, `switch (month) {`, for the bit tests, where the hand writes `case 1: case 3: ... case 12:`).
- **Calls to the C library: done** (decision 5), tried on `tests/learn/clib.c`: `sqrt`, `strlen`, `strcmp`, `printf`, and `perror`, which is refused. The tool reads the `c` lines of `lib/cstd.j10` and `lib/cmath.j10` from the folder jp10's own libraries are in, and only those: a call to another C function is refused, naming it ("a call to perror, which is neither in this file nor declared by use cstd or use cmath"); so is a `callback` argument, and arguments on the stack. A call is `mov sqrt(v1), v3` or `call printf(...)`, and `use cmath` / `use cstd` go under `library NAME`. A function that calls C lists in `changes` all C destroys (`rax`, `rcx`, `rdx`, `rsi`, `rdi`, `r8`-`r11`, every `xmm`), less its result. Text constants: `learn_read.c` reads the `.rodata` sections (`objdump -s`) and a relocation's added number, and a `mov $.rodata..., %edi` is the text itself, `"n is %ld, d is %f\n"` (a byte JP10 has no escape for is refused). After `...`, the arguments come from the format, which must be a text in the call (`format_args`: `%f` and its kin a decimal, the rest whole numbers, `*` one more); gcc's `movl $1, %eax` must give the count of decimals, and is folded into the call, said ("which JP10 puts in al itself"). gcc's `subq $8, %rsp` before a call with nothing pushed is said in a comment line at the top. `(long)strlen(s)` is `return v1 as i64` ("the same bits, read as C's cast to i64 reads them"). A decimal instruction that ends a variable's place in its register (`mulsd %xmm0, %xmm0` for `x * x`: gcc's location list ends `x` there) writes a new value: `mov x, v1` / `mulsd v1, v1` (one copy more than gcc, said); whole numbers are left as they were, so part 2's output does not change. Learnagree: `distance` on two decimals (0, -0, the infinities, not a number, huge and tiny ones), `text_length`, `same_text` (a third of them the same text), `show`, whose `printf` output is compared too; the Makefile links learnagree with `-lm`, and a driver whose lesson uses `cmath` or `cstd` uses them too. Broken copies: `learn_c_changes_forgotten`, `learn_format_all_whole` (`%f` read as a whole number), `learn_text_newline_lost`. No hand-written lesson to compare with. The refusals that said "part 3" for globals, variables on the stack and `main` now say "not yet"; **left for Ted:** `main` as `start` (decision 4) was not on the list for this part and is still refused.
- **Part 3 is done** with that. Next is part 4 (the 500 random functions, the run on JP10's own source, the docs).

*Part 4: where it stands* (Ted's order, each step committed and then stopped: 1. the 500 random functions, 2. JP10's own source, 3. the docs). All three done.

- **1. The 500 random functions: done.** `tests/tools/cgen DIR [COUNT [SEED]]` writes `DIR/rnd.c`, 500 functions from a fixed seed with what the lessons use: `long`, `int`, `unsigned long`, `unsigned`, `unsigned char`, `signed char` and `double` values, arithmetic, shifts, division by a constant and by a value, compares as numbers, `?:`, `if`/`else`, loops over an array of `int`, over text, over `struct item`s, down a linked list, a count, or a number that shrinks, `break`, `continue`, `switch`, calls to the functions before it and to `abs`, `labs`, `strlen`, `sqrt`, `fabs`, `floor`. Each function keeps mostly to one type, so not every one is C's silent cut. Every loop ends whatever the numbers are. `DIR/rnd_wrap.c` holds a twin of each function that does the same steps but notes where C has no defined answer (a signed overflow, a division by 0, a shift past the top, a decimal too large for a whole number), and the table learnagree needs; learnagree built with `-DLEARN_RANDOM -IDIR` leaves out those inputs, and its JP10 driver now shares one variable for each kind of argument in each place (500 functions had more than 64 on its stack). Section 24: the 500 must be 500 written or refused, every refusal with a reason (`why:`), the JP10 checks with nothing to say, and each function written agrees with its C on 1,000 inputs (100 in `make check`; fewer where C has no answer: 148,875 in all) in the normal, junk and `--check` builds. The reasons, counted, are in `tests/out/learn/random/reasons`. `check_learn` runs them too, 100 inputs each.
  - **Counts (gcc 16.2):** 168 written, all agreeing with their C; 332 refused: C's silent cut (decision 1) 167; variables on the stack 65; jp10 check refused what learn wrote 31; a call to a refused function 13; a global (a decimal constant other than 0) 8; a decimal compare to a return 7; `js` and `jns` 7; a shift whose sign is the other way 12; `cvtsi2sd` on an unsigned 4; two ways into one place 4; and a few others.
  - **Found and fixed in learn:** two structs gave two `struct` sections (now one: `struct  public item {...}` then `        public node {...}`); a call's argument was looked for past the call before it (a second `labs` call got the first one's `0`); C's silent cut was missed where a one-operand instruction reads the register (`divl %esi` on an `unsigned long`; `div` and `mul` reading `rax` at 32 bits too), and where every read of a 64-bit value is 32 bits wide. The lessons' output did not change. Broken copies: `learn_call_arg_earlier`, `learn_div_cut_missed`.
  - **For Ted:** the 31 refusals by jp10's own check are learn's mistakes caught before printing (never printed, so honest, but worth a look); decision 1 is now counted on 500 functions: 167 of the 332 refusals.
  - **The 31, after Ted's review (fixed before step 2):** 24 are now written and agree with their C; 7 are refused by learn itself, with a reason, before the check. By cause: C's cast between signed and unsigned of one size, where gcc writes nothing (`as` now on moves, arithmetic, compares, `lea` steps, call arguments, both operands of `div`/`idiv`, and a compare whose jump or `set` reads the other sign), 15; `div`'s 0 in `rdx` written as its own `mov 0`, which took a second name for `rdx` (now folded into `div`, which puts it there itself), 1, and with it the `asm` block of a 128-bit multiply, whose result register needs one name in the function (every value in `rdx` now shares one name when they are of one type; refused with a reason when not), 5; a signed value widened into an unsigned type (`(unsigned long)i`; now through a second, signed name in the same register, `wide`, then `as`), 3; `seta` after a decimal compare (now inside `jp { }`, as jumps are), 2; a decimal's bits kept in a whole-number register across a call (`movq %xmm1, %r14`; now `as`), 1; a callee's `changes` taken from the registers it writes, not its contract (it leaked what `preserve` puts back and left out what its C calls destroy), 1; and 32-bit `leal` reading 64-bit registers, C's silent cut that the decision-1 check missed (5 now refused), and a 32-bit `leal` whose sum is read as 64 bits (refused: JP10's 64-bit steps would keep the carry), 6. Found on the way, and only by the agreement runs: a second division by a constant in one function got the first one's constant. With all this, 193 of the 500 written, all agreeing, and section 24 now fails if jp10 check refuses any of them. Broken copies: `learn_mul_constant_first`, `learn_no_sign_cast`, `learn_callee_contract_raw`; four older ones rewritten for the changed code, the same mistakes.
- **2. JP10's own source: done.** Section 24 runs `jp10 learn` on every file of `src/` and `tests/tools/` (44 files, 1,109 functions), 60 s each: none crashes or hangs; 78 functions written, each passing `jp10 check` with nothing to say; 1,031 refused, each with a reason; jp10 check refuses none. Each file is compiled as the Makefile compiles it, through `--` (below): `-std=c99` (gcc 16 compiles as C23, whose `stddef.h` has an `unreachable` that `regcheck.c` clashes with) and the `JP10_SYSCALLS` that `learn.c` needs. Also found and fixed: a text constant as a result (`return "is";`) and one pointer taken from another were written and then refused by the check (now refused by learn, with the reason); two jumps on one compare (gcc's `je` then `jg`) had the first turned into an `if`, whose compare is gone by the second; a `set` after a compare of the other sign lacked its `as`. The reasons, counted on the source beside the 500, are in `tests/out/learn/own/reasons` (`learn_reasons` in `run_tests.sh` takes the names and numbers out).
  - **Counts on the source (the 500 beside it):** a parameter that is a struct with no name (`typedef struct { ... } Name`) 382 (0); variables on the stack, learn's gap 123 (67), counted apart; a struct given as a value 54 (0); an instruction learn does not know, nearly all a global read through `%rip` 40 (3); a parameter of a C type JP10 has no match for (a union, an enum, a function) 36 (0); a function giving a struct with no name 36 (0); `main` (decision 4) 33 (0); C's silent cut (decision 1) 29 (174); a call to a refused function 26 (11); a call to C outside `cstd`/`cmath` 24 (0); globals 19 (8). The rest are in the file.
  - **For Ted:** what real code hits is not what the random functions hit: on the source, structs are most of it (a struct with no name alone is 382 of 1,031), and decision 1 is 29; in the 500 it is decision 1, 174. The cheapest large gain would be a `typedef`'s name for a struct with none. Decision 1: decided, it stays (decision 1 above).
- **`jp10 learn FILE.c [NAME] -- OPTIONS` (Ted, after step 2): done.** Everything after `--` goes to gcc, before learn's own options, so where one says otherwise (`-O2`) learn's own win and the code is still the `-Og` code learn reads; `-D`, `-I` and `-std` work as given. The header's "Made by" line shows them. An option with a `'` is refused (they are quoted for the shell). The run on JP10's own source uses `-- -std=c99 -DJP10_SYSCALLS=...` instead of edited copies: 79 written, 1,030 refused (`-std=c99` changed one function). Tests: the options reach gcc and do not change the code, the header shows them, the `'` refusal, the usage line.
- **3. The docs: done.** `docs/learn.md`: what jp10 learn is and is not, running it (with `--`), lesson 1 (`count.c`) worked through part by part, what the comments say, a refused function (`parity`) and what is not written yet, and how it is tested. Its two output blocks are what jp10 learn prints (section 24 compares them), its C blocks are fenced as `c` and its output as `text`, so doccheck lists them as other. `docs/reference.md` has the command in its table, and the README's paragraph on jp10 learn says what it does now and points to the docs. The decision-1 refusal no longer says "for now" (decided: it stays).

*Next for jp10 learn* (Ted, Dec 21, 2026: in this order, each its own part, with the counts from part 4 to measure it by; the source count is of 1,030 refusals on `src/` and `tests/tools/`, the random one of 307 in the 500):

1. **A struct with no name takes its `typedef`'s name** (`typedef struct { ... } Point;` is `struct Point`). Today it is refused as "a struct with no name": 382 parameters, 36 results and 11 variables on the source; 0 in the 500, which have only named structs (cgen should gain a `typedef`).
2. **Globals through `%rip`**: a `data` or `buffers` entry for each global the function reads or writes, and gcc's `mov X(%rip)` as the global's name. Today "a global variable" (19 on the source, 8 in the 500: those are decimal constants other than 0, which gcc keeps in `.rodata`) and most of the 40 "instruction jp10 learn does not know" on the source, which are reads through `%rip`.
3. **Variables on the stack**: JP10's `stack` section for gcc's frame, arrays inside a function included. Today 123 on the source, 67 in the 500. Learn's gap, not JP10's.
4. **Structs by value**: given or taken as a value, which a JP10 function does as a pointer (54 results and 32 parameters on the source, 10 variables; 0 in the 500).

**Notes for version 1.2 (released Dec 21, 2026, tagged `v1.2`; `jp10 --version` prints `JP10 1.2`).** It is 1.2, not 1.1.2, because it adds to the language: `return f(x)`, a constant with a variable index, `\r`, and SDL.

*Every program 1.1.1 built that 1.2 refuses.* Looked for in the changes to `src/` and `lib/` since `v1.1.1`, and by giving both versions the 5,508 `.j10` files on this computer (the project's at both versions, its tests, and the copies other work made): the first below is the only one found there.

- A program with a library of its own called `sdl2`, whatever is in it: JP10 has one now, and two libraries of one name are refused (`there are two sdl2 libraries`). Rename yours and its `library` line, or delete a file `jp10 header` wrote and use JP10's.
- Only if a description file is made again, with `jp10 header --again` or by moving to JP10's `sdl2`; a file already made works as before:
  - a pointer to a union was `**u8` and is now the union's own pointer, so `e as **u8` in a call is refused: write `e as *SDL_Event`, or pass a `*SDL_Event`;
  - a union named by a typedef has that name (`GdkEvent`, where it was `_GdkEvent`);
  - the file has more public names (constants, texts, unions), and one may be a name of the program's own: rename that one.

Nothing else: no public name was added to a library 1.1.1 had, no system call, no word JP10 keeps for itself. (The texts change refused one more until it was looked for here: a text whose name only an assembler macro makes was left out, and `ld` failed. A block with a `\` or an `.include` keeps every text now, `tests/libs7/textmacro`.)

*Everything since 1.1.1.*

- New (LANGUAGE, Ted): `return f(x)`, the same as `mov f(x), r` and then `return r` (chapter 5). The parser makes the two statements of it, so every rule of `mov` and of `return` holds, in the register check too. `tests/returncall.j10` has ten pairs of functions, one written each way, held to the same instructions, in all three builds; 14 failing programs; three broken copies. Used in lightwall (6 calls), `sdlshow`, `box`, `sort`, `strbuf`, `term`, `hash`, `dupes`, `csort`, `menu` and `hashcheck`, where the result's name was there only for the last `mov`; those functions' results have no name now, which no caller sees.

- Fixed (`jp10 header`): a pointer to a union came out as `**u8`, a pointer to a pointer: `SDL_PollEvent(event: **u8)`. Each union is now a struct of C's size and alignment, and a pointer to it says so: `event: *SDL_Event`. `SIZEOF_SDL_Event` stays. A description file already made works as before; one made again asks for the union's own pointer where a program wrote `as **u8`. A union that has a typedef is named by it (`GdkEvent`, where it was `_GdkEvent`), and a struct that holds a union now has its fields.
- Fixed (`jp10 header`): a `#define` whose value is not a plain number, such as `SDL_WINDOWPOS_CENTERED` or `SDL_INIT_EVERYTHING`, was left out without a word. The compiler is asked for the value of each (what a case label takes, and the same on every line), 69 more constants for SDL, and every other `#define` is listed at the end with its text and the reason, as are inline functions.
- Fixed (the test build only, `JP10_TEST_BUILD=1`): an `if` on memory whose address needs `r11`, such as `if grid[at] != 0` with an `i32` index, or a field of items of 24 bytes, filled `r11` with junk before the compare that used it, and the program crashed. A normal build was never wrong. Found by lightwall; `tests/ifmem.j10` holds it.
- Fixed: a folder given to `jp10 build`, `run`, `check` or `asm`, or found where a library is looked for, was read as an empty file ("the file must start with: program NAME"). jp10 says it is a folder and stops.
- New (`jp10 header`): a `#define` that is a string written out becomes a public `text`; before, it was only listed. Bytes above 127 go as they are; a text with a byte JP10 has no escape for, a pointer to a text (`__func__`, a cast such as GTK's `GTK_STOCK_` names, a variable) and `__FILE__` are listed with the reason. A file made again has more public names. `hdrcheck` checks each text against the header, its length and its bytes.
- New: only the texts a program uses go into it, once each (Ted, Dec 21, 2026), its own as well as a library's, as only the functions it reaches do. A text is used when an instruction that goes out has its address, when an array in `data` holds it, or when an `asm` block names it (as a word anywhere in the line, so too much is kept rather than too little); `NAME.len` is a number by then. `jp10 asm` shows no line for a text left out; a library on its own keeps all of them. `leave_out_texts` in `src/lower.c`, held by `tests/libs7/texts` and four broken copies. Measured: `sdlshow` was 20,792 bytes with one text written by hand, 36,744 with SDL's 212, and is 20,752 now; lightwall went from 76,312 to 60,328. `data` and `buffers` of a library still go in whole.
- New: `lib/sdl2.j10`, SDL2 as `jp10 header` writes it (`use sdl2`). A program with a library of its own called `sdl2` in its folder, from another version, is refused as any two libraries of one name are: use JP10's, or rename it.
- Fixed (`jp10 learn`): a struct refused for one of its fields, such as a pointer to a struct only declared, stayed at the top of the output with `(null)` for that field's type, and the last struct its other fields had brought in went instead. jp10's own check caught it, so nothing wrong was shown as right, but learn ended with "This is a bug in jp10 learn". Found on `tests/tools/sdlcount.c`.
- New: `\r`, the byte 13, in strings and character constants, as `jp10 learn` now writes it too.
- New (LANGUAGE): one constant with a variable index, `ways[k - 1]` and `files[n + 2]`, written into the address itself (chapter 4). It was an error before, so nothing already written changes. `tests/tools/memagree` uses it in half of its variable indexes; used in lightwall (3 places) and dupes (2).
- `hdrcheck` also asks what each pointer points to, which finds the first fault, and checks unions; the tests check that every `#define` of zlib, SDL and ncurses is in the file jp10 header wrote for it.

**Notes for version 1.3 (released Dec 22, 2026, tagged `v1.3`; `jp10 --version` prints `JP10 1.3`).** It is 1.3, not 1.2.1, because it adds to the language (`0` for a callback) and has two new libraries, `gtk3` and `process`.

*Every program 1.2 built that 1.3 refuses.* Looked for in the changes to `src/` and `lib/` since `v1.2`, and by giving both versions the 911 `.j10` files outside `lib/` at `v1.2`: 1.2 passes 207 of them, and 1.3 all of those.

- A program with a library of its own called `gtk3` or `process`: JP10 has them now, and two libraries of one name are refused. Rename yours and its `library` line, or use JP10's.
- A program with a function of its own named as one of the 15 new system calls in `lib/syscalls.j10` (listed below), or as `file_replace` if it uses `files`: rename the program's one.

`jp10 build` also refuses to write over a file it did not make, whatever the program is: see below.

*Everything since 1.2.*

- New (stage 11): `use gtk3`, GTK 3 from `lib/gtk3.j10`, and [docs/gtk.md](docs/gtk.md). A program with a library of its own called `gtk3` is refused: use JP10's, or rename yours.

- Fixed: `jp10 build`, `learn`, `header` and `users` left their folder in `/tmp` when a signal such as Ctrl+C stopped them, and `build` and `learn` also when a tool they ran failed. Now it goes on every way out but KILL, and the tool that was running is stopped too. `jp10 header` still keeps it, and names it, when its own test programs do not compile or run.

- Fixed: `jp10 header --again FILE` left half a `FILE.new` beside the file when it failed or was stopped. Now only `FILE` is there, as it was.

- Fixed (tests, found on Ubuntu, whose `awk` is `mawk`): a `>=` without brackets in a `printf` of `tests/mdedit/x11.sh`, which `mawk` reads as writing to a file; section 29 failed. The whole suite was then run with `mawk` as `awk`.

- Fixed (tests, found on Ubuntu, with the suite under `nohup`): the process library seemed to put an ignored SIGHUP back to its default. The library was right: it puts back only the four signals it changes, to what they were. `timeout` lost it: before coreutils 9.10 it resets HUP, INT, QUIT and TERM for what it runs, and the test ran only JP10's side through it. The test now ignores them again after `timeout`. New: what each of the three functions starts ignores HUP, INT and QUIT when this program was started so (`trap ''`, and `nohup`), and a broken copy that resets them. The check with SIGCHLD ignored had tested nothing, as neither `sh`'s `trap` nor `timeout` passes that on; now `env` does.

- Changed: `jp10 build` refuses to write over a file that it did not make, or a program whose symbols `strip` removed, and never deletes one.

- New (Dec 22, 2026, Ted): the library `process`, for running other programs: `run_wait`, `run_capture`, `run_forget` and `run_error_text` (reference, section 22), and the system calls they are built on: `fork`, `execve`, `wait4`, `pipe2`, `dup2`, `fcntl`, `setsid`, `rt_sigaction` and `exit_group`. New names can clash with a program's own function of the same name: jp10 says so, and the program's one is renamed. Decided while writing: the child ends by `exit_group`, because in a program that uses C `exit` is C's and would write out the parent's text again; why `execve` failed comes back through a pipe that closes when it works; a pipe gets at most 4096 bytes when `poll` says it can take some, which never blocks; and pipes are moved above 2, so that a program started with its input closed works. Tested against `sh` and against `env`, which uses C's `execvp`. Not in it, for a shell to come: pipelines, Ctrl+Z and jobs in the background. The environment is read from `/proc/self/environ`, not from the stack after `argv`: only `start` is given `argv`, and only if it asks, so a library would need it handed over in every call; nothing hidden keeps it. What C's `setenv` changed is not in it. When it cannot be read the answer is -256, a number of the library's own (Ted; Linux's errors stop at 133), and not -2, which says there is no such program; with no memory or no file left it is still -12, -24 or -23. `run_error_text` has the words for -256, and gives any other code to `error_text`, so `process` uses `files`. A version that is given the environment can come later. **Counted for the language:** a list of texts in `data` cannot hold 0 ("Questions for the language, while it is frozen").

- New (stage 11): `file_replace` in `files`, which saves a file without ever losing the old one, and the system calls `openat`, `rename`, `fsync`, `fchmod`, `fchown` and `readlink`. New names can clash with a program's own function of the same name: jp10 says so, and the program's one is renamed.

- Fixed (tests, found by 1.2 on Ubuntu with gcc 13 and no SDL headers): `jp10 learn` on JP10's own source failed on `tests/tools/sdltimes.c`, and lost gcc's message. A file whose C header gcc cannot find is now skipped, naming the header (one of the project's own headers missing still fails); a failure shows the first lines of stderr; and one bad file no longer fails the check after it too.
- Fixed (tests, found by the same run, as root): root can read everything, so tests of what cannot be read passed without testing it, and the broken copy "A walk that stops at the first folder it cannot read" was not caught. As root these are now skipped, each with its name and one reason (`NEED_USER`): the walk's unreadable folder and that broken copy, reading a file with no permission, `jp10 users` with a file and a folder it cannot read, and the unreadable files and folders in the `dupes` tests. Everything else in those tests still runs. Tried with `unshare -r make test`, which is root over one's own files (there the editor's AppImage cannot mount, so its three tests fail; that is `unshare`'s doing, not root's).

- Fixed (tests, found by the audit of Dec 22, 2026): hollow passes. Sections 11, 18 and 20 passed when their tool failed or said nothing. The same pattern was in others: section 8 built only as many of the agreement programs as there are decimal programs, 25 of 108; in 28 places a test ran the program of an earlier build when its own failed; the sorts and `strbuf` could be compared with the files of the round before; and nothing showed that a broken copy was caught for its mistake. What holds it now is in chapter 10.

- Tests (the same audit): a division with `via`. `&&` made `||` in its check (`src/check.c`, "a register this line reads") was not caught, because no program that builds had `via` on a division; what jp10 writes for one had never been run. `tests/divvia.j10` now runs it, with one and two scratch registers and answers in registers and memory; `check_div_via_answer` refuses a `via` that an answer's address uses; and the audit's change is a broken copy.

- Tests (the same audit): a program that hung stopped the whole run for good. Now it fails its test in minutes (chapter 10).

- Fixed (tests, the same audit): with `JP10` given as a full path (`JP10=/home/me/jp10/jp10`, as the audit's coverage run did), 15 tests failed, on any build: `jp10 header --again`, and the editor's builds and marks. `jp10` was right; three test scripts put the project's folder in front of a path that was already full. `--again` is now tested by a full and by a relative path.

- Tests (the same audit): seven functions of `jp10` never ran in any test. Three have a test now: `owner_of` and `renamed` (`tests/cnames`: a library whose public data is named `main` and whose private names are `strlen` and `puts`, in a program that uses C), and `bad_objdump` (an `objdump` that writes a line `jp10 learn` does not know). Four could not be reached by any program or command. Three are gone (Ted, Dec 22, 2026): `sse_type`, `learn_tool_versions` with the version text only it gave, and `stage_of` with its empty list of later statements. The fourth, `unknown_rel`, is now a one-line internal error in the four places that turn a relation into a jump: an `if` with a relation the parser takes and they do not know stops `jp10` and names it.

- Tests (the same audit): the comparison of `jp10 regs` with the register check on every line is a queue of pieces now, 60 lines of a file each, which `JP10_JOBS` workers take from. Before, the files were dealt out once, one job each, and one long file (`tests/dupes.j10`) kept a job busy long after the others were done: 242 s with 4 jobs, and no faster with 12. Now 180 s with 4. The same 71,888 lines are compared.

- New (Dec 22, 2026, Ted's answer to question 1 of stage 11; the only change to the language while it is frozen): `0` where a `c` line takes a `callback` means none, C's `NULL`, as `g_signal_connect_data` and 190 functions of GTK need. Only a plain `0`: not a constant that is 0, `0x0`, `-0`, a sum or a pointer. The register, or the slot on the stack, gets a 64-bit 0, and a function that hands over 0 has nothing to list for it. In `src/check.c` (`check_value`); the parser also keeps the sign of `-0` in the number's text, for this check and for messages. Tests: `tests/nocallback`, `check_callback_not_function`, `_named_zero`, `_hex_zero`, `_minus_zero`, `_sum_zero`, `_pointer`, and two broken copies.

- Fixed (found while planning stage 11): `jp10 header` did not see that a typedef such as GTK's `gchar` is C's `char`, so `const gchar *` came out as `reads *i8`, and no text could be given to it. The compiler gives `char` the class of any whole number; it is asked by type now (`_Generic`). `signed char`, as in `gint8`, stays `*i8`. The files in `lib/` are the same as before. Tests: two functions more in the tests' own C library, with a program that gives one a text, and a broken copy.

- Faster (found while planning stage 11): names are found through a table (`name_at` in `src/check.c`), not by going through the lists one by one. A program with `use gtk3`, 19,000 names, is checked in 0.14 s; before, 2.6 s here. `jp10` writes the same assembly and the same messages as before.

**Notes for version 1.4 (released Dec 24, 2026, tagged `v1.4`; `jp10 --version` prints `JP10 1.4`).** It is 1.4, not 1.3.1, because it has jpterm, new system calls and a new public function. The language is the same.

*Every program 1.3 built that 1.4 refuses.* Looked for in the changes to `src/` and `lib/` since `v1.3`, and by giving both versions the 963 `.j10` files outside `lib/` at `v1.3`: 1.3 passes 234 of them, and 1.4 all but four, which are mdedit's, for its function named `connect` (`attach` now).

- A program or library with a function of its own named as one of the 7 new system calls, `socket`, `connect`, `sendto`, `uname`, `clock_gettime`, `rt_sigprocmask` or `signalfd4`, or that declares C's function of that name itself.
- A program with `use process` and a function of its own named `run_exec`.

Rename the program's one; the message names it. Only a function clashes with a system call: a variable, a constant, a struct or a register may have such a name. Each of the eight was tried in a small program, which 1.3 takes and 1.4 refuses. No library is new in `lib/`, so none of a program's own is refused for its name.

*Everything since 1.3.*

- Fixed (found by the generator of the translator written in JP10, Dec 24, 2026): an `if` that compares decimals whose addresses need two scratch registers, such as `if a[j] < b[j]` with `j` an `i32`, or `p[j]` with `p` in memory, stopped jp10 with an internal error (1.0 to 1.3). It is refused now as the same test on whole numbers is: "this test needs two scratch registers, and if has no via". It could be translated, by reading the first value before the second address is made; so could the one on whole numbers, and neither is, as that would be a change to the language.

- New (stage 12): **jpterm,** a terminal window that talks to the X server with system calls only, in `apps/jpterm`, and [docs/jpterm.md](docs/jpterm.md), which also works through a small program with its window library, `xwin`. bash, less, vi and the programs with `use term` are tested in it. `xwin` is not in `lib/` yet ("Later, if needed"). Beside xterm (`bench/jpterm`): 10 MB of text in 99 ms, where xterm takes 311, and no processor time with nothing to do.

- jpterm, **the clipboard:** the left button selects characters, a double click words, a triple click lines. The middle button and Shift+Insert paste what was selected last; Ctrl+Shift+C copies to the clipboard and Ctrl+Shift+V pastes it. A line too long for its row is copied as one. A paste goes in brackets when the program asks for that, and control characters other than tabs are left out of it. A paste may be 64 MB. Tested with xclip, xsel, xterm and another jpterm.

- jpterm, **a double click on a web address** takes all of it, without the `.`, `:` or `?` that ends a sentence. Brackets that are pairs belong to it, as in `https://en.wikipedia.org/wiki/Mercury_(planet)`, but end every other word. This is on purpose, whatever xterm does.

- jpterm, **lines above the screen:** what goes off the top is kept, 32 MB of it, or what `--back MB` says, from 0 (none) to 4,096. 32 MB are about 660,000 lines of source code. Shift+Page Up, Shift+Page Down and the wheel go through them, a key that goes to the program returns to the bottom, and a selection may begin up there. The memory is taken only as lines come, and when it is full the oldest go.

- jpterm, **the wheel on the other screen,** as in less, man or vi: five Up or Down arrow keys for each notch. `ESC [?1007l` turns that off and `ESC [?1007h` on. A program that asks for the mouse gets nothing from the wheel ("Later, if needed").

- jpterm, Caps Lock gives every small letter up to U+FFFF its capital, from Unicode 17's own table. Where keys differ from Xlib's, as with the Turkish `i`, is in `docs/jpterm.md`.

- Fixed (found on Ubuntu in a container whose init collects no orphans): when a signal stopped `jp10 build`, `learn`, `header` or `users`, the `as`, `ld`, `gcc`, `pkg-config` or `find` it ran was stopped, but jp10 waited only for the `sh` between them. The tool went to init, and stayed there as a zombie. Now what `sh` leaves comes to jp10 (`PR_SET_CHILD_SUBREAPER`, set only when it is being stopped), which waits for all of it, on every signal, before it ends. A tool that has not ended after 2 seconds is killed; before, it went on alone. Tests: `tests/tools/noreap`, a parent that collects nobody's children and tells what was left; a zombie counts as stopped, but jp10 may not leave one; a tool that ignores TERM; two broken copies.

- **New system calls,** in `lib/syscalls.j10`: `socket`, `connect`, `sendto`, `uname`, `clock_gettime`, `rt_sigprocmask` and `signalfd4` (which C calls `signalfd`; the names are the kernel's, as `rt_sigaction` is). **A program or library with a function of its own of one of these names has to rename it,** and so has one that declares C's `clock_gettime` or the like itself. mdedit's `connect` was one.

- New in the library `process`: `run_exec(args, env)` (Ted, Dec 23, 2026), the search of `PATH` and the `execve` that the other three always used, now public. This program becomes the other one; for a copy that `fork` made. **A program that has `use process` and a function of its own named `run_exec` has to rename it.**

- Fixed (Dec 22, 2026): `jp10 learn` left two kinds of function to its own check to refuse. A pointer C passes, returns or takes as another kind without a word, a struct's to `memset` or `malloc`'s to a struct's, now gets its `as`, and the function is written. A division of which C keeps only a part, `(int)(x / y)` with 64-bit numbers, is refused by decision 1 as every other silent cut, with the reason and gcc's instruction. `tests/learn/casts.c` has both. A pointer from `reads` to one that may be written through is still refused.

- Fixed (found by Grok's `--check` run, Dec 23, 2026): the heap's guard mode stopped big programs with status 133, at Linux's limit on mappings. The JP10 checker written in JP10 stopped so on `mdedit`, `mdpreview`, `mdtext`, `mdwindow`, `lightwall` and itself, even with a limit of 1,048,576: a piece that is freed took mappings too, as Linux does not join memory that was written to with its neighbours. A freed piece now gets a fresh mapping in its place, which is joined, and above 16,000 pieces in use small ones share blocks (chapter 8, "Guard mode"). The checker now goes through all six, with at most 34,804 mappings, and `tests/heap/crowd.j10` has 200,000 pieces in use at once with 32,011. The table of pieces is found by address now, not searched from the start.

- The heap no longer searches its list of blocks (Ted, Dec 23, 2026). `heap_free`, `heap_resize` and `heap_size` find a piece's block by its address, as guard mode does, and `heap_alloc` takes the first block from a list of those with room, one list for each slot size; that search, not the one in `heap_free`, was a fifth of the JP10 checker's time on `mdtext` (21.6 s before, 16.6 s now). The key is the 256 KB stretch of memory a block starts in, as no other can start there, or a large piece's own address. (For a day a block had to start at a multiple of 256 KB, which took more or fewer system calls as Linux placed it: the tests that stop a program at its Nth call saw that.) What the heap promises, catches and says is the same. `bench/heap` measures it beside `malloc`; `tests/heap/blocks.j10` has 46,000 pieces in use; six more broken copies.

- Fixed in the tests (found on Ubuntu 24.04 as root, Dec 23, 2026): `screenagree` gave `realpath` a buffer of 600 bytes, less than the `PATH_MAX` it may fill, and Ubuntu's gcc, which has `_FORTIFY_SOURCE` on by itself, stopped it. Every C tool of the tests is now built with `-U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=2`, and a test checks that. bash's prompt in jpterm's tests is set with `PS1`, as root's own has a `#`.
- Settled (Ted, Dec 23, 2026): Shift and the number pad in jpterm. With Num Lock on, xterm follows the keyboard data (`xkeyboard-config`): before 2.48, as in Ubuntu 24.04's 2.41, Shift turns the pad's digits into Home, Up and so on; from 2.48 on it changes nothing. jpterm always does the second, and stays so: the old table of keys it reads does not hold that rule, and following it would take the XKB key types. The 22 keys that differ with older data are in `tests/jpterm/pad.older`, and the layout tests take them for right only with such a version.

**Notes for version 2.0 (released Dec 28, 2026, tagged `v2.0`; `jp10 --version` prints `JP10 2.0`).**

*The 2.0 note.* The 1.x promise held for all of 1.x, apart from new system call names that clashed with a program's own functions (listed in `PLAN.md` from the start); `ask` ends that for good. 2.0 makes one planned change: a system call is written with `ask`, and `call` on one is an error, but for `call exit`. JP10 now shows what a program asks of the kernel. `jp10 upgrade` makes the change for you. From 2.0 on the promise is the one in chapter 2.

*Every program 1.4 built that it refuses:* one that makes a system call with `call`, `mov`, `return` or in a test, without `ask` (`jp10 upgrade` changes it, the libraries first; `call exit` stays); one that has `trap` or `ud2` as a name; one whose `div` or `idiv` puts both answers in one place, written in two ways; and one with a `fit` from a whole number into an `f32` or `f64`. None in the project did. Rename the second; give the third two places. **The fourth is a mistake of the translator,** in 1.4 and before: `fit n, d` built, and copied the bits, so with 7 in `n`, `d` was 3.5e-323. Write `cvtsi2sd n, d`, or `cvtsi2ss` for an `f32`, without the `je`; a `u64` goes into an `i64` by `fit` first. `jp10 upgrade` shows every such line and changes none, as only you know what was meant (chapter 4).

- **Deprecated: `asm` blocks.** They still work in 2.0, and a later release removes them. They are outside the compatibility promise: there is no upgrade path and no fix. `check`, `build`, `run` and `asm` end with one note that says how many a program has and where. JP10's own `lib/` still has 11, in `heap`, `heap_check`, `arena` and `arena_check`. They wait for two language forms, a pointer's address as a number and `int3`, and are not in the note. `jp10 learn` writes none any more: for a one-operand `mul` or `imul` it calls `lib/wide.j10`, and preserves what the call destroys beside gcc's instruction, where it is still needed. So some functions it refused are written now.
- New: the library `wide`, with `mul_high_u64` and `mul_high_i64`: the high 64 bits of a 64 by 64 bit multiply, in plain JP10, for what a one-operand `mul` or `imul` in an `asm` block did. **A program that has a library of its own called `wide` is refused** ("there are two wide libraries"): use JP10's, or rename yours and its `library` line. `sdl2` did the same in 1.2.
- New: the library `bitops`, in plain JP10, for the bit instructions JP10 does not have: `count_bits` (`popcnt`), `leading_zeros` and `trailing_zeros` (`lzcnt` and `tzcnt`, so 64 for 0), and `bit_test`, `bit_set`, `bit_clear` and `bit_flip` for a bit whose number is a variable (`bt`, `bts`, `btr`, `btc`). **A program that has a library of its own called `bitops` is refused** ("there are two bitops libraries"): use JP10's, or rename yours and its `library` line.
- New: starting values for structs in `data`, and a text for a `reads *u8` there (chapter 3).
- New: `trap` (chapter 4). The messages about a path that reaches a closing `}` and about a line that can never run name it too.
- Fixed: in a function that calls itself, jp10 warned that a register is never changed, and to take it off `changes`, when only the arguments of that call were loaded into it. Off the list, the program was refused (chapter 5).
- New: the warnings for what a list does not need also come for functions that call each other in a circle, whose lists were each other's reason until now (chapter 5).
- New: `else if`, and the warning that suggests a table for a long chain (chapter 4). The message for what may follow `else` changed: `expected { or if after else`. No program stops building.
- New: a call on one side of a test, `if f(a) = b` (chapters 4 and 5). The messages about two types that cannot be compared say `the result of f` for one. No program stops building.
- New: `jp10 notes FILE` lists what a program has and does not need, and `jp10 build` ends with how many there are, such as `3 notes`, on standard error (chapter 5). A script that wants nothing there from a build sees one more line.
- New: `ask` and `asks` (chapters 3 and 5, `docs/papers/ask.md`). A system call is made with `ask`, and a function lists those it makes. A function may have the name of a system call, but for `exit`. `lib/`, the apps, the games and every program here were changed by `jp10 upgrade`, with the same instructions as before. A result of the kernel that nothing reads gives a warning, and so does an `asm` block with a `syscall` that does not say what it asks for.
- New: `jp10 upgrade FILE` and `jp10 asks FILE` (chapter 5), and in `jp10 notes` the kind `asks never asked`. `jp10 public` shows `asks` last on a function's line.
- New: `jp10 instructions` (`docs/papers/instructions.md`) prints what `jp10` knows of its instructions, jumps and other words. It has no table: `src/instr.c` asks the lists of `src/parse.c` and the functions the checks use themselves. On a full disk it says so and ends with 1.
- New: `jp10 time FILE ARGS...` (`docs/papers/profiler.md`) builds and runs a program, and shows the share of the processor time that each function, loop and line had, with the part spent in Linux. It takes samples with `perf_event_open` and finds their lines in the `.jplmap`; it does not need the `perf` program. It is in `self/check.j10` only: `jp10-seed`, the translator in C, does not have it. Its first use was the name lookup of `self/check`: `check` of `mdedit` went from 6.5 s of processor time to 0.5.
- Fixed (Dec 26, 2026): a command whose output could not be written, on a full disk or with it closed, ended with 0 and said nothing, so a listing or a description file in a file could be cut short unseen. Now each says so and ends with 1 (`check_output` in `src/common.c`, at every way out, as GNU's `close_stdout`). `jp10 upgrade` adds that the file was upgraded all the same. A standard file that is closed, 0, 1 or 2, is held by `/dev/null`, opened the wrong way round: reading or writing it gives `EBADF` as before, and no other file takes its number. The program of `jp10 run` gets it so too; what it can notice is that the number is taken.
- Fixed (Dec 26, 2026): `jp10 header` wrote a library with nothing in it, and ended with 0, for a header it took nothing from. Now it refuses, and writes nothing; `--again` keeps the old file. A header found through a folder without its whole name, such as `CPATH=.`, is one of them, and the message says what to give instead.
- New: `print_failed()` and `eprint_failed()` in `print`: the first error since the program started, or 0, which no later print sets back. So a program can ask once, at its end, whether all it printed was written. A program that uses `print` and has a function of its own with one of these names has to rename it.
- Changed (Dec 26, 2026, Ted): `print` tries a write again when a signal interrupted it (`EINTR`), as GNU's `safe_write` does. Until now it gave that as an error, and dropped the rest of the line.
- New system calls, in `lib/syscalls.j10`: `access`, `kill`, `setpgid`, `prctl`, `mkdir` and `unlinkat`, for `self/check` without C (`docs/papers/drop-c.md`), and `perf_event_open`, for the profiler (`docs/papers/profiler.md`). A program may still have functions with these names.
- **`jp10` is the translator written in JP10,** `self/check` in the project (Ted, Dec 28, 2026; `docs/papers/drop-c.md`, "The 2.0 switch"). The one in C is installed beside it as `jp10-seed`: it is there to build `jp10`, and takes every program and command it took. `self/allowed.list` has all that the two do differently, and the gate allows nothing else. **`jp10` is slower than `jp10-seed` on programs with very many names:** 20,000 variables take 1.2 s and 20,000 functions 6.5 s of the processor, where 1,000 take under 0.05 s. 2.1 mends that.
- **`jp10 learn` is not in 2.0.** It comes in 2.1; `jp10-seed learn` does it until then.
- **The tarball of the program works only when it is unpacked in `/usr/local`,** as `jp10` has the path of its `lib/` built in. Anywhere else it says `cannot open .../lib/syscalls.j10`: for another folder, use `make install DIR=FOLDER` from the source. In 2.1 `jp10` looks for `lib/` beside itself.
- Changed: `make install` without `DIR` puts `jp10` and `jp10-seed` in `/usr/local/bin`, and `lib/`, the editor plugin and the source of `jp10` in `/usr/local/share/jp10`. With `DIR=FOLDER` all of it goes in that folder, as before. A `DIR` that is not the path built into `jp10` is refused, such as one with a space in it.
- `jp10` uses no C, and `sh self/first.sh build` makes it on a new computer from `self/check.s` with `as` and `ld` (chapter 6, `docs/papers/drop-c.md`). **A release has to include `self/check.s`,** made by `sh self/first.sh write` from the version that is released: it is not in the repository.
- Changed (Dec 26, 2026): `error_text` in `files` has C's words for every error from 1 to 134, but for 41 and 58, which C has none for. It had 62 of them, and said "Unknown error" for the others. **So what a program prints can change:** where it said "Unknown error" for a full quota, it says "Disk quota exceeded" now. A program or a test that looks for the old words has to look at the number instead.
- New: in Lite XL, the names of the system calls are offered after `ask`.
- Fixed (Dec 27, 2026): `jp10 learn`, `header` and `users` left their folder in `TMPDIR` when Linux refused to start a process, as they started `rm` to remove it. Now `jp10` removes the files itself.
- Changed (Dec 27, 2026): the message for `js` and `jns` says how to test a sign, and no longer how to leave a loop. In `jp10 asm --check`, the labels at the end of the listing have their colon.
- Changed: the jump that ends a block before an `else` has the line of the instruction before it, and no longer that of the `else`. So in gdb a breakpoint on an `else if` stops once, when its test is reached, and `next` shows each test. No instruction changes; `jp10 asm`, the debug information and the line map have the jump at the block above (`docs/papers/else-if.md`, "Stepping through a chain").
- Fixed (Dec 26, 2026): 1,000 loops inside each other took 7 s to check, and now 0.02 s. The walk that reports settled each inner loop's notes once more, though they were known. Every message and listing is as before.
- Fixed (Dec 27, 2026): a message of `jp10` was cut after 2,047 bytes, and what to do about it, which stands at its end, was lost. Seen with a very long `TMPDIR`. Now it is written whole, and so is a warning, and the list of libraries that use each other in a circle.
- Fixed (Dec 27, 2026): a decimal constant was read from its first 399 characters, and nothing was said: 400 zeros and then `1.5` was 0. One of more than 399 characters is refused now. The minus sign does not count: it took the room of the last digit.
- Fixed (Dec 27, 2026): `jp10 check` cut long names in its messages, and the list "also used on lines 12, 13, ..." after some 50 lines, with no sign of either. Names are whole now, and the list has the first 20 lines and then "and 60 more".
- **A ceiling for what `jp10 build` costs (Dec 27, 2026).** Section 39 builds one large generated program, always the same (`tests/costs.awk`, 39,500 lines in 9 files), with stand-ins for `as` and `ld`, and fails at 5% more memory or 5% more instructions than `tests/costs.limits` says. That file names the gcc and C library it was measured on; with another of either the limit is 25%, which the tests count as a skip. Not the time, which doubles beside other tests. A commit that raises a limit says the old number, the new one and why.
- Fixed (Dec 26, 2026): `jp10 build` took more memory since `jp10 notes`: 29 MB of 362 for `self/check.j10`. For the count at its end it split every file into tokens again, though the first ones are still there. Now it uses those. What it prints is as before.
- Fixed (Dec 26, 2026): `jp10 asm` was slow on a long file: for each line of the source it went through all of the assembly. For 100,000 variables it took 47 s, and now 0.6 s; for `self/check.j10` in the test build 143 s, and now 1.9 s. Every listing is as before, and `jp10 build` never did this.
- Fixed (Dec 26, 2026): `return 5` where the result is a pointer had a message that was cut short.
- Tests (Dec 26, 2026, Ted's choice): `dupes` is no longer compared with nasmkit's, which ends the skips on a computer without it; it is still compared with what `find`, `cmp` and `awk` work out, and has to give back all its memory there. What only that comparison covered is not tested any more: the output with `-v`, `-q`, `-z` and `-s`, and the messages about options. Section 15, `wc` against the system's, is gone too: section 12 has that comparison.
- Tests (Dec 26, 2026, Ted's choice): the editor's tests run with JP10's plugin alone, and no longer a second time beside nasmkit and pascalkit. The six checks that were only about the two went with it; the rest were the same checks twice. The test of `.lite_project.lua` no longer has a limit of 1,500 files, which the project outgrew: it looks whether `tests/out` and `tests/errors` are left out.
- Tests (Dec 25, 2026, Ted's choice): a broken copy in a window waits 10 seconds, as the others do, and no longer 2 to 4: one that is only slow is not caught for that. It stops at the first thing that is wrong, also within a check of many parts (`tell`), so the first failure says what caught it. Tried with each of the 134: the same check catches it as before. A program that may be gone before its window is seen has 2 seconds for that, and it is no failure.

- Fixed (tests, Dec 24, 2026): two tests failed on a busy computer. The declare key's (section 20) gave the view 0.4 s to scroll, and Lite XL scrolls a step with each picture: they now wait until the view stands where it is going, 20 s at most. mdedit's and gtkshow's (sections 29 and 27) typed `é` with xdotool, which lends it a key and takes it back at once; a program that looks the key up later finds nothing on it, so the letter was lost before mdedit had it. `é` now has a key of its own (`xmodmap`, which those sections need now). Counted on two cores with 30 and 60 busy programs beside: the view was wrong 32 times of 36, and 0 of 72 since; the key was empty in 1 of 10 runs, and with mdedit stopped while it is pressed always, and since then not.

- Fixed (tests, Dec 24, 2026, Ted's choice): two tests of speed measured the computer's other work too. "The editor does not freeze while a program prints without end" still allows 0.25 s, but takes off the time the editor stood in line for a core (`/proc/self/schedstat`): with 60 busy programs a turn was 0.46 to 0.84 s by the clock, and is 0.02 to 0.13 s so; a freeze of 0.3 s, whether it works or only waits, is still caught on a quiet and on a busy computer. The megabyte of marks (section 26) still has 10 s, but of the processor, and 2 minutes by the clock for one that hangs: `rows` had been stopped after 10 s in which it had 0.6 s of the processor.
- Fixed (tests, Dec 24, 2026): on a busy computer the test of jpterm's saved lines let a broken jpterm pass, the one that wraps a bar of colour as text (section 34). Until jpterm has drawn again after another size, the window has the old picture, cut, and that was what the test looked for. It now waits until the program's terminal has the new size, and the program then writes one more character, which only a new picture can have. So does each other size in that file wait. The wheel's checks where nothing may come waited 0.3 s: now they end with a key that is typed, and begin with the terminal's answer to `ESC [ 5 n`. Tried with a jpterm that is held still (`kill -STOP`) after each size, or each turn of the wheel: before, a good one failed and the broken one passed; now each is told right.
- Fixed (tests, Dec 25, 2026): on a busy computer the test of a server that takes nothing for 12 seconds let a broken jpterm pass, the one that gives up after ten (section 32). jpterm waits for the server only in one picture that is more than its own buffer (512 KB) and the socket's (208 KB) hold. The test's picture is 900 KB, but came from the program in pieces, and when the first of them was drawn alone no picture was that large. Now the picture is on the screen before the server stops, and the other screen comes and goes, which draws all of it at once; the 12 seconds begin when jpterm is seen to wait. With 30 busy programs on two cores the broken one passed 2 times of 4 before, and 0 of 11 since; a good one passed 10 of 10. The saved lines' test was tried the same way, and each was told right. That showed another one: a broken copy got 2 seconds for Xvfb to start as well, and one whose Xvfb was late counted as caught. In every window test a broken copy without a display is now a failure, "was not tested", and all get 20 seconds for Xvfb to start. So is one that a time limit stopped (`timeout`, `tests/tools/timelimit`, or ten seconds for the end of a program in a window, `tests/gone.sh`), which counted as caught before (Ted's choice). Only where the end itself is tested, `ends_*`, a program that does not end is caught, and lightwall's, whose pause never ends, by 5 seconds of the processor: a good game takes 0.06, and a busy computer adds nothing to it. Two of xwin's had only been caught by a limit as well: a program let in with another display's cookie is now seen by what it draws, and a connection that is not closed by the window it leaves. And two of `make test`'s: a `run_capture` that waits for a program that waits for it is seen by both being asleep with nobody left to wake them (`tests/tools/bothwait`), and a jp10 that never kills a tool by its 1,000 naps, where a good one has 400.
- Fixed (Dec 24, 2026): `jp10` crashed without a message at 47 `if`s in each other, and at some 100,000 parentheses. The register check, the parser and the writer kept what they know of each open block on `jp10`'s own stack, 170 KB a level; now it is on the heap, and a level takes less than 1 KB. Blocks, parentheses, signs and the operators of a sum may be 5,000 deep, counted together, and more is refused: "this is nested more than 5000 deep". That takes 4 of the 8 MB of stack Linux gives.
- Fixed (Dec 25, 2026): `jp10` took far too much memory for a long program, and the kernel ended Ted's desktop. The test build of `tests/out/args/argmix.j10` (68,567 lines) needed 3.1 GB, and 9.0 GB of addresses; the broken copies of section 12 build it on every core, and two runs were going. Every statement had room for 32 arguments (16 KB), each string reserved the rest of its file, and the whole assembly was made and kept twice. It now takes 0.93 GB, and 1.2 GB of addresses, with the same output to the byte. The tests give each translator 2 GB at most (`ulimit -v`), and run no more at once than one for each 2 GB that is available.
- Fixed (Dec 24, 2026): `div` took decimals. `div 2, b -> q, _` with `b` an `f64` was built, and divided its bits: a wrong answer, and no message; with two decimals `as` failed, and `jp10` said that is a bug in it. `idiv` advised `div`. Both now say: "div works on whole numbers, and b is f64", and "For decimals, use divsd". A decimal's bits (`b as u64`) are refused there too, as in every other instruction but `mov`.
- Fixed (Dec 25, 2026): 100,000 constants, each worked out from the next one down, crashed `jp10` without a message, and so did structs that each hold the next. Constants, structs and the operators of a sum may now be 5,000 deep, counted together, when each needs one further down; more is refused: "C5000 is nested more than 5000 deep". In the other order, each below the one it needs, nothing is deep, and 100,000 are fine.
- Fixed (Dec 25, 2026): each loop inside another doubled the time of the register check, or worse: 18 took minutes. A loop is walked until the notes at its first line stay the same, and once more to report; a loop inside it did all that again in each of those passes. Now the last pass is left out while a loop outside still looks for its notes, as nothing is reported then; and a loop that is entered with the same notes as before starts from what it ended with. 18 loops take 0.04 s and 40 about 0.3 s, and every message and listing is as before (compared on the 1,023 programs here and 46,000 random ones). `tests/loops18.j10` is the case to time.

- New (jpterm, Dec 24, 2026): long lines flow to the new width when the window gets another size, on the screen and above it. What is marked stays on its text, and scrolled back the first character in view stays in the first row. The line the cursor is in is cut, for bash and fish to draw again.

- Fixed (tests, Dec 24, 2026): the editor's test of `.lite_project.lua` counted built programs with the project's files, and could pass its limit of 1,500 in a folder with many of them. It now leaves out what git ignores.

- Fixed (tests, found on Ubuntu, Dec 24, 2026): tmux 3.4 ends at once with `set -g window-size manual` among its settings, and that counted as a fault of jpterm's. The line is out, as `resize-window` makes a window's size manual itself. In sections 33 and 34 a tmux that does not start is now a skip that gives what tmux said. Both sections pass with tmux 3.4, built from its source, and with 3.8.

- New (Dec 24, 2026; the paper is `self/LINEMAP.md` on the `selfhost` branch, approved by Ted): `jp10 build` writes a line map, `NAME.jplmap`, beside the program: which addresses came from which file, function, loop and line, for a profiler. Every program has a build ID, and the map names it. The format is in the reference, section 26. No instruction moves; a program without C is about 88 bytes larger. **A possible clash:** a file `NAME.jplmap` that jp10 did not make stops the build. `tests/mapcheck.sh` takes the translator as its first argument, so that the same check runs on `self/check`. The paper then settled three points another way than the C first had them, and the C follows it: `.previous` is the section before the last change, and the `.text` jp10 writes after a text of its own brings the code back; `.section ".text"`, in quotes, is `.text`; and the old map goes just before `ld`, so that when `as` refuses the program, the old one keeps its map. The old program goes with it (Ted: the map on disk must always belong to the program on disk); `tests/build-files.sh` has 44 ways a build stops.

**A question for Ted, not a task: unions.** A union (with enums and function types, "a C type JP10 has no match for") stops 36 parameters, 20 results and 3 variables on the source. JP10 has no union; whether learn should write one as a struct of bytes, as one of its fields, or keep refusing is Ted's to decide.

**Stage 10: where it stands** (kept up to date during the stage; enough to carry on from).

*What Ted asked for.* SDL, tested with a game called lightwall: each rider drives across a grid and leaves a wall behind; running into any wall or the edge ends its run; the last one still moving wins the round. One player against 1 to 3 drones, or two players on one keyboard; a steady speed set at the start; 90 degree turns only; rounds, a score for each rider, a pause key; a short sound for a turn, a crash and a round won; our own name, colours and art. Six parts, each committed and then stopped: 1. on paper; 2. the game with no window; 3. SDL itself; 4. the game in the window, with sound; 5. the test that the window game is the same game; 6. the docs. The testing rule of chapter 10, nothing pushed until Ted says. One thread and no callback on SDL's audio thread; SDL's memory goes back through SDL's calls; the wait uses `SDL_Delay` or a timer; what the language lacks is reported with how often it came up, and no syntax is invented.

*Part 1 (on paper): done, and Ted answered every question as suggested (the end of this section).*

*The `jp10 header` faults part 1 found: fixed, in a commit of their own* ("Notes for version 1.2").

*Part 2 (the game with no window): done.* `games/lightwall/walltext` plays drones against each other, or players from a list of key presses, and prints each round; `--moves` prints every step and `--grid` the grid. `tests/tools/wallcheck` has rules of its own and plays the game again from the moves. What is not as the contracts below had it:

- In three games of four drones, 26 of 61 rounds were draws, as two of them went for the same square. A drone now avoids a square another rider can reach in the same step when it has a choice nearly as good: 10 of 290 rounds, with two, three and four drones.
- `wallgame`'s data is `round_no`, `frame`, `paused`, `winner`, `doing`, `steps` and `crashes`; `wallgrid` has `place_of(x, y)`; `walldrone` has `drone_drawn(n)`, the last random number, for the tests; `wallopts` has `keys_open`, `keys_left` and `keys_close`. `--record` comes with the window (part 4). A press between two rounds does nothing.
- `walltext` stops when its list of keys ends in a pause, as nobody is there to end it.
- The 1,000 seeds run in the normal and the junk build; the `--check` build, 15 times slower, plays 200.

*What the language lacked in part 2, and how often* (nothing was added):

- A table of structs in `data` cannot have starting values: once (the 21 positions, written as six arrays side by side). On the list for after stage 10 ("Later, if needed").
- An index could not be a variable and a constant, `ways[k - 1]`: 3 times, each a line or two more. Added since (Ted): see "Notes for version 1.2".
- "This line needs two scratch registers" for a text from a table of names as an argument of `print`: 3 times, each a `mov` into a register first.
- A drone's `if` with four ways to go on nests, as there is no `else if`: once.

*Between parts 2 and 3 (Ted, Dec 21, 2026): done, a commit each:* a folder given to `jp10` is refused as one; `\r`; the editor tests count only their own processes; an index with a constant (`ways[k - 1]`). Each is in "Notes for version 1.2".

*Part 3 (SDL itself): done.*

- `lib/sdl2.j10` is what `jp10 header sdl2 SDL2/SDL.h sdl2` wrote for SDL 2.32.74, 818 functions; never edited by hand. `sdl2` is in the list of libraries that come with JP10, and "comes in stage 10" is gone. Where another SDL version is installed, the check of the file against the header is a skip that says so, and a build gives chapter 9's warning. The tests of `jp10 header` itself call their copy `sdl2_h`, as two different libraries of one name are refused.
- `lib/sdl2_extra.j10`, which held one text, `SDL_HINT_FRAMEBUFFER_ACCELERATION`, is gone (Ted, after part 3): `jp10 header` writes SDL's 212 texts itself, in a commit of their own, and nothing was left to write by hand. For a few commits every program that uses sdl2 carried them all; now only those it uses (Ted): "Notes for version 1.2".
- `tests/sdl/sdlshow.j10` (375 lines): a window, a square the arrows move, a tone for Space, and everything handed back. It draws on the window's surface with the hint at `0`, sends only the two squares that changed, and tells a held key's repeats from a press.
- Its tests, section 25, in the normal, junk and `--check` builds: with SDL's dummy and offscreen drivers, with no sound device (one line, and it goes on) and no display (one line, status 1); and in an Xvfb of its own (`tests/sdl/x11.sh`) with real keys, the picture compared on every pixel three times (at the start, after the keys, and after the window was hidden and shown), and the sound on every sample, from the file SDL's disk driver writes (`tests/sdl/tones.sh`). Five broken copies in `tests/sdl/broken`, all caught.
- `tests/tools/sdlcount.c` counts what is opened and closed (`tests/sdl/counts.sh`). SDL keeps 4 more pieces of memory once sound was started, in a C program too, so the C program it is compared with opens a sound device as well as a window; the number itself (118 or so) changes with the environment, so both run with the same one.
- `jp10 learn` failed on `sdlcount.c`: see "Notes for version 1.2". `tests/learn/closed.c` holds it.

*What the language lacked in part 3, and how often* (nothing was added): the result of a call cannot be returned straight away (`return f(x)`), so a function that ends in a call names its result and moves it there: 4 times, one line each and no worse to read. No `else if`: once, for the kinds of event.

*Part 4 (the game in the window, with sound): done.* `games/lightwall/lightwall`: you against two drones unless the options say otherwise, `--two` for two players, another game every time unless `--seed` says so. What is not as the contracts below had it:

- `wallsay.j10` is new: the lines that tell a game were `walltext`'s own, and both programs print them now, so a game in the window and the same game as text give the same bytes.
- `draw_open(with)` is told how many riders are players, for the names in the bar (P1, D1). `run_window` is as planned; `send_keys` puts the presses of `--keys` into SDL's own queue, so they come in the way real ones do. `keys_note` became `record_open`, `record_key` and `record_close`; the list begins with the settings as a comment, seed too.
- The crash that wins a round is heard first and then the win, one after the other in the queue; with two riders a crash would else be heard only in a draw. A turn is heard only when nothing else waits, so quick turns do not lag behind.
- When someone has won the game the window stays until Escape. With `--keys` it closes after a second and a half, as nobody may be there.
- The clock starts from here when a frame is more than 1/8 s late (the plan had 1/10): a shift in place of a division. Tried by stopping the program for two seconds: it went on where it was.

*Its tests:* games of 1 and of 20 rounds or more with SDL's dummy drivers and a clock that goes on by itself (`tests/tools/sdltimes.c`), line for line the text game's, `sdlcount` the same as C's after both; no sound device, no display, a list that cannot be written, the window closed. In an Xvfb of its own (`tests/lightwall/x11.sh`): every pixel of the grid, the scores and PAUSED, after a round and after the window was hidden (`tests/tools/wallsee.c`); every sample of the sounds; real keys kept with `--record` and played again by `walltext`; frames a second, the work in a frame, the CPU. Nine broken copies in `tests/lightwall/window`. SDL keeps a piece of memory for each environment variable, so the C program it is compared with gets the same ones.

*Measured under Xvfb:* 60.0 frames a second, 0.5 to 0.7% of a core, about 30 us of work in a frame, the worst 0.4 to 1.2 ms. A real screen will differ.

*What the language lacked in part 4, and how often* (nothing was added): `return f(x)` 5 times; `else if` twice. And one that is no gap but came up 6 times while writing: `mov -1, status` before the test of a result that is also in `rax`; `jp10` refused each, with the line and the reason.

*Part 5 (the window game is the same game): done.* Nothing in the game had to change.

- **Random games** (`wall_same` in `run_tests.sh`): 240 seeds with every mix of riders and speed, one round or a game to 2 points, and a list of random presses (`wallcheck --keys`; in every fourth game Escape too). `--keys` puts them into SDL's own queue, on the clock that goes on by itself. The window's lines, `--moves` and `--grid` on, must be the text game's, byte for byte, and the list `--record` kept, played by the text game, must give them a second time. In the three builds, 36 games in the `--check` build; `make check` plays 48 and 12. About 800,000 frames and 96,000 presses in each of the other two.
- **Real keys** (`tests/lightwall/play.sh`): two players in an Xvfb, 200 random keys from `xdotool` (60 in `make check`), up to four within a few milliseconds, then Escape. Every key is in the kept list, in order; the text game plays the same from it; and the referee, which skips comments in a list now, agrees.
- Four broken copies in `tests/lightwall/same`: a list played a frame late, a key kept with the frame before, one key read in a frame, D and A changed over. The last is caught only by real keys, as `--keys` uses the same table both ways.
- SDL takes a key released and pressed again within about 2 ms for a key held down, so the second press is lost; at 4 ms apart all arrive. No finger does that, `xdotool` can.

*Part 6 (the docs): done, and stage 10 with it.* `docs/sdl.md` is new, the SDL chapter: a whole small program (`box`), events and keys, SDL's 2 ms between two presses, drawing, time, sound, testing without a screen, what is awkward, and lightwall. Its other pieces are lines of lightwall itself, so section 18 of the tests now looks for pieces in `games/lightwall` too, and runs a docs program that uses sdl2 with SDL's dummy drivers, telling it to end after a second. `README.md` has "Since 1.1.1, not released yet"; the reference, the cheat sheet and the guide point to the chapter.

*After stage 10 (Ted, Dec 21, 2026):* `return f(x)` is added ("Notes for version 1.2"). `else if` waits, and is still counted: 4 times so far (part 2 once, part 3 once, part 4 twice), none since. Another AI looks at where the time of `make test` goes. 1.2 is released: tagged `v1.2` and pushed, Dec 21, 2026. Tests by the testing rule of chapter 10; the full run is `JP10_NO_SKIP=1 NASMKIT_DUPES=$HOME/development/nasmkit/apps/dupes/build/dupes make test`.

*Rules from Ted for the whole stage:* one thread, no callback on SDL's audio thread; SDL's memory goes back through SDL's calls, never `heap_free`, and at the end JP10's heap has nothing in use; the frame wait is `SDL_Delay` or a timer, never a loop that spins; what the language lacks is told, with how often, and no syntax is invented; our own name, colours and art, no film names anywhere; `bits`, `bits.j10`, `later.md` and `surprise.md` are left alone. *At the end of the stage Ted wants to see:* the files and their line counts, a picture of a round from the Xvfb test, how much CPU the game takes, the frame times, what SDL made awkward in JP10, and a list of things to try by hand.

*Measured for part 1* (SDL 2.32.74, which on this computer is a wrapper over SDL 3.4; small programs outside the project, one of them in JP10):

- `jp10 header sdl2 SDL2/SDL.h sdl2` gives 818 functions in 2,787 lines, `jp10 check` takes 0.02 s over it, and none of its public names clashes with a library in `lib/`. A JP10 program opened a window, drew, queued sound, read real keys sent by `xdotool` under Xvfb, and closed everything, in the normal, junk and `--check` builds.
- (fixed) **A pointer to a union comes out as `**u8`:** `SDL_PollEvent(event: **u8)`, 8 functions in SDL (5 for events, 3 for haptics). It should not look like a list of texts.
- (fixed) **69 whole-number constants are left out and not listed at the end**, against chapter 9's promise that everything left out is: a `#define` whose value is another name or a sum, such as `SDL_WINDOWPOS_CENTERED`, `AUDIO_S16SYS`, `SDL_INIT_EVERYTHING`. Text ones (`SDL_HINT_...`) are not listed either.
- (solved by the union's own struct) `u8[SIZEOF_SDL_Event]` in `buffers` can start at any address (tried: an odd one), and C wants a multiple of 8.
- **Drawing.** 960 x 720, four squares drawn 15 times a second under Xvfb, 60 frames a second: the window's surface with only the changed rectangles sent, 0.3% of a core, worst frame 0.2 ms, but only with the hint `SDL_FRAMEBUFFER_ACCELERATION` set to `0`; without it SDL goes through OpenGL, 13%. A renderer with a texture that keeps the picture: 10% (OpenGL) and 14% (software). Xvfb has no graphics card, so a real screen will differ.
- `SDL_GetNumAllocations` gives -1 with this SDL. Counted through `SDL_SetMemoryFunctions`, SDL itself leaves 111 pieces after `SDL_Quit`, the same for the probe and for a C program that only opens a window.
- A held key repeats (`repeat` is 1). Several keys can arrive in one frame: six did.
- `SDL_AUDIODRIVER=disk` with `SDL_DISKAUDIOFILE` writes what was played to a file.

*The files.*

| File | What it does |
| --- | --- |
| `lib/sdl2.j10` (new) | Written by `jp10 header`, never by hand |
| `src/header.c` | Unions, and the constants left out (done) |
| `src/main.c` | `sdl2` joins the libraries that come with JP10 |
| `src/check.c`, `src/header.c` | "comes in stage 10" for a struct passed whole (done: moved to later) |
| `games/lightwall/wallgrid.j10` (new) | The grid, the riders, one step of the rules |
| `games/lightwall/walldrone.j10` (new) | The drones' brain and their random numbers |
| `games/lightwall/wallgame.j10` (new) | Frames, the queue of turns, pause, rounds, scores |
| `games/lightwall/wallopts.j10` (new) | The options, and the list of key presses read and written |
| `games/lightwall/wallsay.j10` (new) | A game told as text, for both programs |
| `games/lightwall/walltext.j10` (new) | Program: the game as text |
| `games/lightwall/walldraw.j10`, `wallfont.j10` (new) | The window's picture; our own 5 x 7 letters |
| `games/lightwall/wallsound.j10` (new) | The three sounds, made in code, and queued |
| `games/lightwall/lightwall.j10` (new) | Program: the window, the keys, the frame wait |
| `tests/lightwall/` (new) | Hand-made positions, key lists, the Xvfb script |
| `tests/sdl/sdlshow.j10` (new) | Part 3's small program |
| `tests/tools/wallcheck.c` (new) | A referee in C with its own rules |
| `tests/tools/sdlcount.c` (new) | Loaded in front of SDL: counts what is opened and closed |
| `tests/tools/sdltimes.c` (new) | Loaded in front of SDL: measures the frames, or makes the clock run by itself |
| `tests/tools/wallsee.c` (new) | The window's picture and sound against the text game |
| `tests/run_tests.sh`, `tests/mutants/`, `Makefile`, `.gitignore` | Section 25, broken copies, the new tools |
| `docs/sdl.md` (new), `docs/reference.md`, `README.md` | The SDL chapter, and what points to it |

*What goes where in SDL.* `sdl2.j10` holds everything the tool can write: the constants (scancodes, event kinds, flags), the structs (`SDL_Rect`, `SDL_AudioSpec`, `SDL_KeyboardEvent`), and the functions. Its texts, such as the hint above, are there too since part 3. `SDL_LoadWAV` (a macro) is not added: the sounds are made in code. What the tool cannot write, listed at the file's end: macros that look like functions, 10 functions with a struct passed whole (joystick ids and controller bindings), 4 that take a `va_list`, 6 structs kept closed. lightwall uses none of them.

*The game's parts.* `ALL` below stands for `rax, rcx, rdx, rsi, rdi, r8-r11`, and `ALL + xmm` adds `xmm0-xmm15`, which every C call destroys. Bodies that need more registers use `preserve`.

```
library wallgrid
const   COLS = 80   ROWS = 56   WIDE = COLS + 2   CELLS = WIDE * (ROWS + 2)   RIDERS = 4
        OPEN = 0    (1 to 4: that rider's wall)    EDGE = 255
        UP = 0  RIGHT = 1  DOWN = 2  LEFT = 3
struct  Rider { at: i32, way: i32, playing: i32, moving: i32 }
data    ahead   : i32[4] = { 0 - WIDE, 1, WIDE, -1 }     # what one square adds to a place
buffers grid    : u8[CELLS]        riders : Rider[RIDERS]
functions
    grid_clear()                                         # every square open, the edge all round, nobody playing
        changes ALL, grid, riders
    rider_place(rdi n: i64, rsi at: i32, rdx way: i32)   # playing, moving, its first square a wall
        returns rax status: i64                          # 0, or -22: not a rider, or the square is taken
        changes rcx, rdx, rsi, rdi, r8-r11, grid, riders
    riders_step()                                        # every moving rider one square, all at once
        returns rax crashed: i64                         # one bit for each rider that crashed in this step
        uses ahead
        changes rcx, rdx, rsi, rdi, r8-r11, grid, riders
    free_ahead(rdi at: i32, rsi way: i32, rdx most: i64) # open squares in a line, at most `most`
        returns rax n: i64
        uses grid, ahead
        changes rcx, rdx, rsi, rdi, r8-r11

library walldrone
functions
    drones_start(rdi seed: u64, rsi round: i64)          # each drone's random numbers and its step, for a round
        changes ALL
    drone_turn(rdi n: i64)                               # what drone n does in this step
        returns rax turn: i32                            # -1 left, 0 straight on, 1 right
        uses grid, riders, ahead
        changes rcx, rdx, rsi, rdi, r8-r11
    drone_step(rdi n: i64)  returns rax step: i32        # for the text program and the tests

library wallgame
struct  Setup { seed: u64, players: i64, drones: i64, frames: i64, points: i64 }   # frames in a step
const   DID_STEP = 1  DID_TURN = 2  DID_CRASH = 4  DID_WIN = 8  DID_DRAW = 16  DID_START = 32  DID_END = 64
data    round, frame, paused, winner : i64
buffers scores : i64[RIDERS]
functions
    game_start(rdi setup: reads *Setup)
        returns rax status: i64                          # 0, or -22 for settings that are not allowed
        changes rcx, rdx, rsi, rdi, r8-r11, grid, riders, scores, round, frame, paused, winner
    game_press(rdi n: i64, rsi way: i32)                 # a player's key: queued, at most 3 waiting
        changes rax, rcx, rdx, rsi, rdi
    game_pause()                                         # on, or off again
        changes paused
    game_frame()                                         # one frame of 1/60 s
        returns rax did: i64                             # the DID_ bits
        uses ahead
        changes rcx, rdx, rsi, rdi, r8-r11, grid, riders, scores, round, frame, paused, winner

library wallopts
functions
    options_read(rdi argc: i64, rsi argv: **u8, rdx setup: *Setup)
        returns rax status: i64                          # 0, or 2 after a message on standard error
        changes rcx, rdx, rsi, rdi, r8-r11
    keys_play(rdi frame: i64)                            # every press the list has for this frame
        returns rax status: i64                          # 0, or -22: a line that is not FRAME KEY
        changes rcx, rdx, rsi, rdi, r8-r11, paused
    keys_note(rdi frame: i64, rsi key: i64)              # a real press, added to the list (--record)
        returns rax status: i64
        changes rcx, rdx, rsi, rdi, r8-r11

library walldraw
functions
    draw_open()                                          # the window and its surface
        returns rax status: i64                          # 0, or -1: SDL_GetError says why
        changes rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15
    draw_frame(rdi did: i64)                             # only the squares and texts this frame changed
        returns rax status: i64
        uses grid, riders, scores, round, paused, winner
        changes rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15
    draw_again()                                         # everything: a new round, or the window uncovered
        (as draw_frame)
    draw_close()                                         # safe to call twice
        changes ALL + xmm

library wallsound
functions
    sound_open()                                         # makes the three sounds, opens the device
        returns rax status: i64                          # 0, or -1: the game goes on without sound
        changes rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15
    sound_play(rdi did: i64)                             # the one sound this frame calls for, if any
        changes ALL + xmm
    sound_close()                                        # safe to call twice
        changes ALL + xmm
```

`lightwall.j10` has `start` and one function that runs the window and returns a status, as `menu` does with `term`: `start` opens, runs, closes everything, checks `heap_in_use`, and only then prints and exits. `run_window(rdi setup: reads *Setup)` returns `rax status: i64`; `read_keys()` empties SDL's events into `game_press` and `game_pause`, and returns 1 to stop; `wait_frame()` waits.

*One step of the rules.* The place each moving rider goes to is worked out for all of them first; a rider crashes if that square is not open, or if another moving rider goes to the same one; only then are the squares of the others marked. So the order of the riders never matters. Two riders face to face, side by side, each run into the other's wall and both crash; with one square between them they reach it at once and both crash. The edge is a ring of squares that are never open, so nothing tests for it. A round ends when at most one rider moves; with none left nobody scores.

*Frames.* The game counts frames and never looks at a clock: 60 a second, and a step of the grid every 3 to 8 frames, by the speed. `game_frame` takes one waiting turn for each player at a step. The window's loop: read every event, `game_frame`, draw what changed, play a sound, wait. Frame n is due at the start plus n/60 of a second, by `SDL_GetPerformanceCounter`, so rounding never adds up; the wait is one `SDL_Delay` of the whole milliseconds left. More than 100 ms late (the computer slept, the window was moved): the start is moved and the game goes on from there, slower and never in a jump. No vsync: on a 144 Hz screen it would change the speed. Pause keeps counting frames, so a list of keys means the same in both programs.

*The drones.* Each has a step, as in a PLC: a number that says what it is doing now, one function for each, which acts and says which step is next. CRUISE: straight on, now and then a turn. AVOID: something is near ahead: turn to the side with more room. CUT: another rider is near: go for the square in front of it. FILL: no other rider can be reached: stay alive as long as possible, along the walls. In every step the last word is the same: never into a wall while an open square is beside it. It looks at the grid; the open squares ahead, left and right, up to 12; the open squares that can be reached from each of the three, counted by flooding; and where the other riders are and which way they go. It never sees the presses waiting in a queue, and all drones decide before anyone moves. Its random numbers come from the seed, the round and its own number, one drawn at every step whether it is used or not.

*How each part is tested with no one watching.*

- **Part 2.** Hand-made positions, each a small program with the grid afterwards as text: head-on with 0, 1 and 2 squares between, three reaching one square, a rider boxed in, the edge on each side, its own wall, all orders of the riders. The same seed twice gives the same bytes; 1,000 seeds in the normal, junk and `--check` builds. `walltext --moves` prints every step, and `wallcheck`, in C with rules of its own, plays the moves again and must agree on every crash, winner and score, and that no drone hit a wall with an open square beside it. A player's presses in the list never change which random numbers a drone gets.
- **Part 3.** `hdrcheck` on `lib/sdl2.j10`; `jp10 header --again` gives the same file when the version is the same; `sdlshow` with the dummy drivers in the three builds, and in an Xvfb display of its own with real keys (`xdotool`), a picture (`xwd`) whose pixels are compared, and the sound read back from the disk driver's file.
- **Part 4.** The picture against the grid the text program prints, square by square, after a round; two turns pressed in one frame both happen; no window, no sound device and no display each give one message or go on without sound; `sdlcount`: everything opened is closed, and SDL's own leftover is that of a program that only starts and stops SDL, after 1 round and after 20; `heap_in_use` is 0. CPU use and frame times measured, with a wide limit.
- **Part 5.** The same seed and list of keys through both programs, the presses going into SDL's own event queue with `SDL_PushEvent`; and a game played in Xvfb with real keys and `--record`, whose list the text program then plays: the rounds must be the same.
- **Broken copies:** riders moved one after another instead of at once, the same square not noticed, a queue of one, a random number drawn only when used, a surface never sent, a device not closed, a frame wait that spins.

*Found while planning: a test program in `tests/` cannot `use` a library in `games/lightwall/`, as `use` looks only in the program's folder and `lib/`.* The tests copy the game's folder into `tests/out` and build there, as other tests do. No change is asked for.

*Decided by Ted (Dec 21, 2026): all as suggested.* For the keys, one for each direction; and a crashed rider's wall stays for now, as it makes the game our own. The questions as they were asked:

1. LANGUAGE. **A struct passed whole to C** is promised for stage 10 (chapter 9, the reference, two messages). SDL needs it for 10 functions, lightwall for none. Suggested: not now; it moves to "Later, if needed", and the words change.
2. LANGUAGE (what `jp10 header` writes; no new syntax). **Unions.** Suggested: each union comes out as a struct of C's size and alignment that holds only bytes, `SDL_Event { bytes: u64[7] }`; so `buffers event : SDL_Event`, `SDL_PollEvent(event: *SDL_Event)`, and `as *SDL_KeyboardEvent` to read a key. `SIZEOF_SDL_Event` stays. A description file already made keeps working; one made again asks for `*SDL_Event` where it took `**u8`.
3. **The constants left out without a word.** Suggested: `jp10 header` asks the compiler for the value of every macro that is a whole number, and lists the others.
4. **`lib/sdl2.j10` and the public list.** It has 2,136 public lines against 263 for all of `lib/` today, and changes whenever SDL does. Suggested: it lives in `lib/`, and files written by `jp10 header` stay out of `tests/public.list`; `hdrcheck` holds them instead. With another SDL version every build that uses it gives chapter 9's warning, as designed.
5. **Drawing.** Suggested: the window's surface with the hint above, not a renderer. A renderer can come when a game needs turned or scaled pictures, as the tanks may.
6. **Keys.** Suggested: a key for each direction, arrows for player 1 and W A S D for player 2; a press for the way you are going, or straight back, does nothing. The other reading is two keys each, turn left and turn right. P pauses, Escape ends.
7. **"A player's presses never change what a drone does."** A drone looks at the player's wall, so what it does must change. Suggested meaning: presses never change the random numbers a drone gets.
8. **Rounds.** Suggested: a crashed rider's wall stays; everyone crashed is a draw and nobody scores; the first to 5 points wins the match (`--points`); the next round starts by itself after a second and a half.
9. **Settings.** Suggested: options (`--drones 3`, `--two`, `--speed 1..5`, `--seed N`), with no start screen; one can come later.
10. **Sound.** Suggested: a turn sounds only for players, and a crash or a win cuts off what is playing, as one queue plays one sound after another.
11. **Chapter 11's "finished when" for stage 10** says only that a small game runs with sound effects. Suggested: also that the window game's rounds are the text version's, and that everything SDL gave is handed back.

**Stage 11: where it stands** (kept up to date during the stage; enough to carry on from).

*What Ted asked for.* GTK, tested with a markdown editor for people who don't remember markdown, `mdedit`. One window: a toolbar, the text, and a preview beside it that follows as you type. The toolbar inserts or wraps the selection: headings 1 to 3, bold, italic, inline code, code block, bullet list, numbered list, quote, link, horizontal rule, table; each button's tooltip shows the markdown it writes. In the text the markdown is styled as you type, its symbols still there and editable. New, open, save, save as, with a question before unsaved work is lost; the title has the file name and a mark when changed; undo and redo; Ctrl+B, Ctrl+I, Ctrl+S, Ctrl+Z. Our own name and icons. It understands headings, paragraphs, bold, italic, inline code, fenced code blocks, bullet and numbered lists two deep, quotes, links, horizontal rules and pipe tables; and math, `$...$` and `$$...$$`, in its own colour and a fixed-width font, in the text and the preview, exactly as written, with nothing inside read as markdown (drawing it as math is for later). Anything else is plain text. Six parts, each committed and then stopped: 1. on paper; 2. the markdown with no window; 3. GTK itself; 4. the editor; 5. the test that the editor does what the library says; 6. the docs.

*Rules from Ted for the whole stage.* One thread, everything in GTK's main loop. GTK memory goes back through GTK's calls, never `heap_free`; at the end JP10's heap has nothing in use. Saving writes a new file beside the old one and renames it over. Only the texts a program uses go into it. What the language lacks is told, with how often, and no syntax is invented; `else if` is still counted (4 in stage 10, 9 in part 2 of this one). The testing rule of chapter 10; nothing is pushed until Ted says. `bits`, `bits.j10`, `later.md` and `surprise.md` are left alone. *At the end Ted wants to see:* the files and their line counts, a screenshot from the Xvfb test, the CPU it takes idle and while typing, what GTK made awkward in JP10, and things to try by hand.

*Part 1 (on paper): done, and Ted answered the questions (Dec 22, 2026): all as suggested, at the end of this section.*

*The order of work from here (Ted, Dec 22, 2026).* The test audit's fixes; then 0 where C takes a callback, alone in its commit and in main before slice 3 of the JP10 translator; then the `jp10 header` fault, the name lookup, and part 2. The language is frozen while the translator is written, in a worktree of its own: 0 for a callback is the only change to it. Both worktrees run tests on this computer, so each uses `JP10_JOBS=4`.

*Questions for the language, while it is frozen* (nothing is added until Ted decides; each is counted where a program needed it):

- `else if`: 23 times (4 in stage 10, 12 in stage 11, 7 in stage 12); 26 with the 3 of a later part. **Decided and built for 2.0** (chapter 4, and `docs/papers/else-if.md`).
- `0` in a list of texts in `data`, for a list that must end in 0: 1 so far, the `args` of the `process` library. It takes a place left for it, `""`, and a line `mov 0, args[n]` in the code.

*For 2.0* (Ted decides; the counts are from stage 12's parts 2 to 4, about 6,500 lines):

- **A system call has a name of its own (Ted, Dec 22, 2026).** The new system call `connect` clashed with a function of mdedit's, the third such clash. With `ask`, system calls get their own names and can never clash with a program's functions.
- **`ask` / `asks`:** 10 places make a system call, and the result of 2 is not checked, both `close`. Part 3 makes none. Part 4: 35 places, and 10 not checked; 45 and 12 in all. Part 5: two fewer, as jpterm uses `run_exec`; 43 and 12.
- **`fit` with a way out that can't happen:** 45 times. **Could the checker accept a `fit` it can prove, such as after `and 0xFF`? (Ted, Dec 23, 2026.)** Each of the 45 was read, for what a proof would need:

  | What it would need | Times | Which |
  | --- | --- | --- |
  | The lines just before it: `and` with a constant, or the remainder of a division by one | 3 | `byte_put`; the digits in `name_it` and `say_number` |
  | Those, and what an `if` before it leaves: `if v > 32767 { mov 32767, v }` | 1 | `from_i64` |
  | Also how large a function's result can be (`u16_at` gives 0 to 65535) | 3 | the sizes in `read_setup` |
  | What callers pass, what `data` or a struct holds, or how a loop runs | 38 | pixels from columns, a request's length, what is left of a second |

  So yes, it could, and it would be sure of 4 of the 45, or 7. The 38 are true by reasoning that no line near them shows. The next item is for those.
- **A way to state that a case cannot happen (Ted, Dec 23, 2026): decided and built, as `trap`, the same in every build (chapter 4, and `docs/papers/trap.md`).** The question as it was: 38 `fit`s in stage 12 need it. Today each has a way out that never runs and does something harmless, such as `je { mov 0, x }`, so a mistake in the reasoning would go on with a wrong value and say nothing. Stated, a normal build would cost no more than now, and `--check` would stop on the line. Open: how it is written; whether it is for `fit` only or for any place; what a normal build does if it happens after all.
- **A `*u8` read as a struct,** which takes two lines and a second name: 19 times.
- **Long `uses` lists:** 2 with more than 10 names, the longest 14, both in the demo; 9 with more than 5; 37 in all. Part 3 passes one struct along instead, and has none with more than 5. Part 4: 22 lists, 4 with more than 10, the longest 14; and one `changes` of 28 names, as what `data` holds goes up through every caller.
- **Many tests of one value** (`switch` in C): 76 in part 3, a line and a block each (single tests, not chains; they stand in 9 functions). Ted asked which a table could replace; each was read:

  | Function | Tests | A table of data | A table of functions | Neither |
  | --- | --- | --- | --- | --- |
  | `csi` | 21 | | 19 | 2 |
  | `colors` | 15 | 11 | | 4 |
  | `move` | 11 | 7 | 4 | |
  | `esc` | 10 | 2 | 7 | 1 |
  | `mode` | 6 | 3 | 3 | |
  | `use_other`, `byte_in` | 5 and 5 | 3 | | 7 |
  | `control`, `put` | 2 and 1 | 1 | 2 | |
  | **All** | **76** | **27** | **35** | **14** |

  *Data:* the block only sets or adds something, so a line of numbers can say it. Tried for 15 of the 27 in a copy (styles 21 to 29; the cursor's A to F, a and e): every check of section 31 passes, and the copy is 2 lines shorter. JP10 can do these today, and trap 12 of `docs/ai-start.md` says to. *Functions:* the block does work of its own. The 35 are 4 tables, by the last letter of `CSI` (`csi` and `move` together, 23), by the letter after `ESC` (7), by the mode's number (3) and by the control character (2). *Neither:* a test inside a block (`c = 'F'` within A or F), or one that asks a second thing too. The search that found the 76 missed tests written another way (`c = BS`, a range, `params[0] = 1`), so this is a sample, not all. Part 4 adds 3, all of the function kind (what happened to the window).

  *What it says about a call through a table:* two places would gain from it, `csi` with `move`, and `esc`; nothing needs it. Most of the 35 blocks are 1 to 6 lines, and as functions each also needs a declaration with its `changes`. A `switch` inside one function, a jump through a table with the blocks where they are, would serve the same 35, and the 14 partly, with no new functions. Ted decides.
- **A function with two results:** 1 in part 3 and 1 in part 4 (what a cell looks like: two colours and a style, left in `data`).
- **A pointer to a struct or a number given as `*u8`** to a system call that fills or reads it: 11 in part 4, `p as *u8` each.

*Part 2, the markdown library: done (Dec 22, 2026).* `markdown.j10` and `mdshow.j10` in `apps/mdedit/`; section 26 of the tests.

- It reads a line at a time, as CommonMark's own description does, then the text of each paragraph, heading and cell once. A megabyte of anything tried takes under 0.1 s: 26 kinds of marks are in the tests.
- **What cmark 0.30.2 has wrong.** In about 3 random documents of 1,000 it pairs `*` and `_` as CommonMark does not, or keeps spaces at the start of a line that goes on. pandoc, which has a reader of its own, sides with mdshow in every one, so where the two differ `mdagree` asks pandoc.
- **What pandoc before 3.10 has otherwise (Dec 22, 2026, found on Ubuntu 24.04, which has 3.1.3).** It lets a `$` before a digit close math, so `$x$5` is math there. commonmark-extensions 0.2.7 ended that, and pandoc 3.10 is the first that needs it. `pandoc-math.txt` has what an older one makes of the two lines this is about; from 3.10 on that is a failure, and any other difference is one in every version.
- **`.lite_project.lua` (Dec 22, 2026).** Lite XL's settings for this folder: `tests/out/` and `tests/errors/` are not indexed, so it lists under a thousand files, not tens of thousands after a full run. `tests/errors/` stays one file for each case (Ted).
- **`jp10 learn` removes its folder in `/tmp` on every way out (Dec 22, 2026).** It stayed when gcc refused the C file.
- **`jp10 build` removes its folder in `/tmp` on every way out (Dec 22, 2026; Ted).** It was kept on purpose when `as`, `ld` or `gcc` failed; the 16 folders found in `/tmp` were all programs `ld` could not link, from the broken copies of the tests. A signal left it too. Now HUP, INT, QUIT, PIPE and TERM stop the tool first, then remove the folder and any half-written program, and end jp10 by that signal; only KILL cannot be caught. `jp10 learn`, `header` and `users` do the same (one function, `own_folder`, makes and removes the folder of all three), and `jp10 header --again` leaves no `FILE.new` when it fails or is stopped. When `as` fails, the message shows the line, two before it, two after it and the JP10 line it came from; for a line of an `asm` block it says which block has the mistake, and otherwise that it is a bug in jp10.
- **Decided while writing:** pictures stay text; a table's top row may be the last line of a longer paragraph, and a row needs no bars, as on GitHub (pandoc takes neither); a line of dashes needs a `|` or a `:`; a `$$` block may stand right under a paragraph; an address holds brackets 32 deep at most; `\|` is a bar in a cell even inside code and math.
- **What the tests found:** an empty item's inside lay after its end; the inside of code whose last mark starts a line ended a line early; `\|` in math in a cell kept its backslash.
- **A gap in `jp10 learn`, found by its test on JP10's own source, not mended:** an array inside a struct handed to a C function, such as `strcmp(x->kind, k)`. gcc turns `x` itself into the array's address, `add 8, x`, or leaves it as it is for the first field; learn writes that without the `as` or the `lea` it needs, so its own check refuses the function, with the reason. Nothing wrong is written. `mdplaces.c` is written so that it does not meet it.
- **What the language lacked, and how often** (nothing was added): `else if` 9 times. Item sizes other than 1, 2, 4 and 8 need the list in a register before `lea list[k], item`: everywhere the library uses its structs.

*Part 3, GTK itself: done (Dec 22, 2026).* `lib/gtk3.j10`, written by `jp10 header` and never by hand; `tests/gtk/gtkshow.j10`, with one of each thing the editor needs (a toolbar with an icon drawn by Cairo, a text box with styles, shortcuts, and callbacks for a signal, a key, a time and for when nothing else is to be done); section 27 of the tests.

- `use gtk3` works like `use sdl2`. `hdrcheck` holds the file against GTK's headers, and `--again` must give the same bytes; with another version of GTK both are skipped, with the command that makes the file again. It is not in the public list.
- `tests/tools/gtksee.c` is loaded in front of GTK. At a signal it writes down the title, each widget's place and tooltip, the text and each stretch of each style; at the end, what the program made and what is gone again. It does nothing by itself, so the program is as idle as without it. `jp10 learn` is given GTK's folders for it (section 24).
- `gtkshow` is 33 KB. With nothing to do it takes under 5 % of a processor (the test's limit; a blinking cursor alone was under one tick of 10 ms in 4 s).
- No `gtk3_extra` was needed.
- **What GTK made awkward in JP10, and how often** (nothing was added): a widget is used as its own kind and as a `*GtkWidget`, a `*GtkContainer` or a `*u8` for `g_signal_connect_data`, so nearly every call has an `as`: 22 in `gtkshow`. A call's result comes in `rax` and is needed after the next call, so each new widget is two lines, the call and a `mov` to a register that is kept: 12 times. Each callback lists `xmm0-xmm15` and all that the functions it calls may change; the lists are long, but jp10 found every mistake in them. `else if`: none.

*Part 4, the editor: done (Dec 22, 2026).* `mdedit` in `apps/mdedit/`, twelve files with the two of part 2; sections 28 (what knows no GTK) and 29 (the window) of the tests.

- **Two libraries more than planned.** `mdlook.j10` says how each byte of the text and of the preview looks, as a mask with a bit for each style, and knows no GTK; `mdstyle.j10` makes the tags. So the window only compares masks, and the looks are tested with no window, against a model in C (`mdlooks`).
- **Only what changed is styled again,** but not by comparing blocks, as planned: `on_insert` and `on_delete` keep how many letters at each end were not touched, and from there inwards the masks are compared. A style can not be left behind, as everything between the two ends is cleared first.
- `on_idle` runs before GTK draws (`G_PRIORITY_HIGH_IDLE`), so a letter is never seen without its style.
- **Contracts that changed:** `undo_join` (typing over what is selected is one step), and places in letters in `mdundo`; `doc_save` does not say that another program wrote the file, `doc_changed` is asked first; `text_buffer` and `text_view` for the window, which takes the `*` in the title from GTK's own "modified-changed".
- After the last `|` of a table row there is no cell, so nine of the buttons do nothing there.
- Letters twice as wide, as in Chinese, count as one in a table's columns, so those do not line up.
- **Processor:** idle, 1 tick of 10 ms in 4 s. Typing 20 letters a second: 1.4 ms for each in a small file, 14 ms in one of 100 KB.
- **What the tests found:** a list in a quote had the bullet of an inner list; spaces at the end of code before a line's end were taken for spaces of the line; the bars in a table's top row did not have its style.
- **Found by the full test alone:** with only `http` of `http://x` selected, the link button took what came after it for part of an address. And 40,000 cases in one check build take minutes, as the heap of that build keeps every piece and looks through them at each free: it gets them in lots of 2,000.
- **Xvfb starts afresh when its last client leaves,** and refuses one that comes just then: 2 of 574 starts of GTK while `xdotool` was asking for windows, 0 of 3,853 with `-noreset`, which every window test now has.
- **GVfs and the session bus.** GTK's file dialog loads GVfs, which complains on standard error when there is no session bus. The test gives it none, and sets `GIO_USE_VFS=local`, so that standard error can be checked whole (Ted: stopped at the source, not filtered).
- **What GTK made awkward in JP10, and how often** (nothing was added): an `as` for a widget that is wanted as another kind, 56 times. **The lists of a function that hands a callback to C:** it has to list all that the callback may read and change, and so does the callback that asks for another one. In `mdtext` `text_new`, `ask`, `on_changed` and `on_cursor` each repeat the ten variables of `on_idle`, most of which they never touch: 4 long lists. jp10 names one missing variable at a time. `else if`: 3 times (`mdtools`, `mdfile`, `mdwindow`), so 16 since stage 10 began.

*Part 5, lists of actions, and typing that does not depend on the file: done (Dec 22, 2026).*

- **What a letter costs.** After each letter the whole text was read, styled in memory and compared, and so was the preview: 1.5 ms a letter in 1 KB, 7 ms in 100 KB and 31 ms in 1 MB (the 14 ms told for part 4 was measured while the tests were running beside it). Now it is 0.8 to 1.3 ms in all three, near the start and near the end.
- **How:** a new library, `mdlive.j10`, which knows no GTK. The text lies in parts, and a part starts at a block that is in no other and has a blank line before it, so markdown reads it as it would by itself. A change reads its part again, with the one before and the one after. When the next part still starts where it did, all behind it is as it was; if not, twice as much is read, and so on. The text, the preview and how each byte of both looks are kept with a gap at the last change, so nothing goes through the whole text. `mdtext` and `mdpreview` no longer ask GTK for the text; the buttons still do, once for each press.
- **What it still depends on:** the block. A list, a quote or a code block is read whole: 4 ms a letter in one list of 100 KB, 23 ms in one of 1 MB. A ``` that is typed and not closed changes how all behind it looks, so all of that is done again.
- **Opening** 1 MB takes 3 s, of which 0.03 s is reading it and working out its looks; the rest is GTK, putting in text and tags.
- **Tests of it.** `mdedits` (in C) changes random texts again and again, does to its own copy only what `mdlive` says to, and holds that against the whole text read afresh, to the byte and the style; and against `mdlooks` through that. And it times a letter in 10 KB and in 1 MB, where one may not cost much more than the other.
- **Lists of actions.** `mdacts` (in C) plays a list on the real window with `xdotool`: keys, clicks on the buttons, cut, copy and paste, also from the preview, undo, saving. After each action the text, the cursor, every style and the preview have to be the model's; at the end the file, byte for byte, and the same file opened afresh. Three lists by hand, and random ones with a seed.
- **Found by the lists:** every save after the first one asked "Another program has changed this file" (`doc_save` looked the file up by a name it had given back; a commit of its own). And what was copied stayed with GTK's clipboard at the end, with the text it came from.
- **Clearing the clipboard is not harmless.** `gtk_clipboard_clear` empties it also when another program has copied last, so it is done only when the window that has it is no foreign one. A test with two editors holds that.
- **Processor and memory:** the test lets a letter in 0.9 MB take 10 ms at most, as other tests run beside it. 20 files of 228 KB, one after another, take 3 MB more than two.
- **`gtksee` could end the program it looks at:** it took its signal only once the main loop ran, and a file of 0.9 MB is still being read when the window is there. It takes it from the start now.
- **`xdotool type` loses a new line** at the start or the end of what it types: `mdacts` presses Return instead.
- **What GTK made awkward** (nothing was added): an answer that is not what its name says, once (`gdk_selection_owner_get` also gives the windows of other programs). `else if`: none, so still 16.

*Part 6, the docs: done (Dec 22, 2026), and stage 11 with it.* `docs/gtk.md` is new, the GTK chapter: a whole small program (`words`), signals and callbacks, casts, GTK's memory, styles, shortcuts, dialogs, drawing, testing, what is awkward, and mdedit with the markdown it knows. The README has "Since 1.2, not released yet"; the reference and the cheat sheet point to the chapter.

- Section 18 also looks for pieces in `apps/mdedit` and `gtkshow`, and runs a docs program that uses gtk3 with a script of its own: `tests/gtk/words.sh` types in `words`, clicks its button and reads its label, on an X display of its own, after trying it with no display. Two broken copies by hand, one that counts letters and one that misspells "clicked", were both noticed.
- `doccheck` read at most 64 examples and left out the rest without a word. It takes 128 now, and stops when there are more.
- **A new widget needs one line, not two:** `mov gtk_label_new("x"), w` with `w` in a register the call keeps. `gtkshow` writes it as two; mdedit and `words` as one.
- **Processor, at the end:** idle, 1 tick of 10 ms in 10 s; 20 letters a second in a small file, 1 ms for each.

*After stage 11: the text and the preview scroll together (Ted, Dec 22, 2026).* Scroll one, with the wheel, the bar or the keys, and the other goes along.

- **Level by blocks, not by share.** `live_pair` in `mdlive` says which stretch of the text is which of the preview, from one block or table row to the next, for a letter of either. Inside a stretch it is by proportion.
- **At which height they are level:** at the top of the window when the leader is at its start, at the bottom at its end, and in between in proportion. So both ends meet, with no jump on the way.
- **`mdscroll.j10`, new,** does it for both ways, from `on_idle`, before the window is drawn. It takes the place of `preview_follow`: writing makes the text lead, and what the cursor is in is still brought into view when it is not.
- **GTK scrolls by itself too,** when lines turn out taller than it took them for, or are gone. That must not lead, or the preview would pull the text away under the one who writes: a scroll counts as someone's when GTK is dealing with an event, or when the text is as tall as it was.
- **Tests:** `mdedits` holds `live_pair` against the whole text read afresh; `x11.sh` turns the wheel over both, writes, and measures where a link is on both sides. Two broken copies were not caught at first, as a key that scrolls makes the text lead anyway; the tests now also write where nothing scrolls.

*A page for AI agents (Ted, Dec 22, 2026).* `docs/ai-start.md`: what goes wrong when JP10 is written from habit, a wrong and a right example for each. `AGENTS.md` and `CLAUDE.md` point at it, and hold Ted's standing rules. The docs test (section 18) builds every right example, and sees each wrong one, a program in `docs/examples/wrong/`, go wrong as its first line says. Whoever trips on something new adds it there in the same session.

*Measured for part 1* (GTK 3.24.52, small programs outside the project):

- `jp10 header gtk3 gtk/gtk.h gtk+-3.0` takes 13 s and gives 10,935 functions, 6,510 constants, 564 structs and 364 texts, with GLib, Pango and Cairo in it: 31,996 lines, 2.3 MB (0.25 MB compressed), of which 9,160 lines are the list of what was left out. `hdrcheck` finds 0 differences, in 14 s; `make test` does not run it on GTK yet.
- **A fault in `jp10 header`: no text can be given to GTK.** GTK writes `gchar`, a typedef of `char`, and `const gchar *` comes out as `reads *i8`, where chapter 9 says `reads *u8`. `gtk_label_new("hi")` is refused, and `as` cannot follow a string. 1,351 lines have it. The cause: `__builtin_classify_type` never answers "char", so `K_CHAR` is never met. GTK's headers have no pointer to a true `gint8`.
- **Any program with `use gtk3` takes 1.4 to 2 s to check,** even an empty one, against 0.02 s with sdl2: half of it is `find_global`, which goes through the list of names one by one. The editor plugin asks `jp10 regs` after each change, so this would be felt.
- With the texts put right by hand in a copy, a JP10 program opened a window under Xvfb with a toolbar, a text box, four kinds of callback, a tag with a decimal after `...`, real keys and a real click, and ended up at 19 KB. No window manager was needed.
- An idle window with a blinking cursor used less than one tick (10 ms) of CPU in 4 s.
- **Styling everything again at each key is too slow.** 1,000 lines (62 KB): 5 ms for the tags and 51 ms for GTK's work after them; 10,000 lines: 56 and 430 ms. One line again: 0.02 and 0.1 ms at any size. So only what changed may be styled again.
- The 0 that ends GTK's `...` lists is a whole 8 bytes when it goes on the stack, as C needs.
- cmark 0.30.2 is here. It has no tables and no math. pandoc 3.11 is here too, and reads both.

*Where Ted's prompt and this file disagree.*

1. Chapter 11 said stage 11 is finished when "a window with a menu, a text box and a drawing area works", with Cairo drawing. The prompt has a toolbar, and no menu and no drawing area (question 5; chapter 11 now says what was agreed).
2. The prompt wants cmark's HTML to match for the whole subset; cmark knows no tables and no math, and reads `$a*b*c$` as emphasis (question 9).
3. Both speak of a hand-written library for macros such as `g_signal_connect`. JP10 cannot write that one: `callback` is a type only for a `c` line's argument, so no JP10 function can be handed a callback to pass on (questions 1 and 2).

*Unclear, missing or contradicting in this file* (chapters 5 and 9 are now put right).

- Chapter 9 said "the description file points them at the function underneath", but a `c` line has no way to name another function: its name is C's.
- Nothing says whether 0 may go where C takes a callback. It may not today: "takes a callback, but the argument is not a function". 190 functions in GTK take a function that hands data back, which C programs nearly always leave as NULL. (A struct's field is a `*u8`, so SDL's `mov 0, wanted.callback_` works.)
- Chapter 5 said "A library's own private variables are not listed either". That is so for its callers; its own functions must list them, and jp10 holds them to it.
- Chapter 2 says a kept callback is not covered. What it does not say is that a function cannot even list such a change honestly: `dirty is in the changes of g, but g never changes it` is a warning (question 3).

*How callbacks work with the contracts.*

- **What jp10 checks.** A callback's arguments are in C's registers, and it may not change `rbx`, `rbp` or `r12`-`r15` unless `preserve` puts them back. Every variable it touches is in its own `uses` and `changes`. The function that hands it to C lists all of that too, as if it called it.
- **What jp10 cannot check.** GTK keeps the function. It runs later from `gtk_main`, from `gtk_dialog_run`, or in the middle of a call of ours: `gtk_text_buffer_insert` sends "changed" before it comes back. The function making that call does not list what the callback changes.
- **How the editor lives with it.** Each callback is in the library that holds the data it changes, and that data is private, so no caller's list is wrong. The ones GTK may run in the middle of our own calls ("changed", "insert-text", "delete-range") only note what happened and ask for the real work with `g_idle_add`, once until it is done; that work runs from the main loop, never inside another function. A comment at each such call names the callback it sets off.
- **How a callback reaches the program's data.** Through named variables, in `data` and `buffers`, as any function does. A library cannot see the program's names, so the data is in libraries and the program is only `start`. The pointer GTK hands to a callback is used for a small number only: which toolbar button it was.

*GTK's memory.* A text from `gtk_text_buffer_get_text` or a file chooser goes back with `g_free`, a `GError` with `g_error_free`, a pixbuf or a surface with `g_object_unref` or `cairo_surface_destroy`, a dialog with `gtk_widget_destroy`; widgets go with their window. What the editor keeps (blocks, spans, undo) is copied into JP10's heap, and `start` checks `heap_in_use` at the end.

*What goes where in GTK.* `gtk3.j10` holds everything the tool can write: 10,935 functions, the constants (`GDK_KEY_b`, `GTK_RESPONSE_ACCEPT`), and the structs whose fields C shows, `GtkTextIter` among them. What it cannot write, and what the editor does about it:

| C has | The editor |
| --- | --- |
| `g_signal_connect`, a macro | Calls the function under it, `g_signal_connect_data`, with two more zeros |
| `GTK_WINDOW(w)` and the other casts | `w as *GtkWindow`: the bits as they are, without GTK's check while running |
| `GTK_TYPE_...`, known only when running | Calls `gtk_..._get_type()`; not needed so far |
| `GdkEventKey`, closed because of a bitfield | `gdk_event_get_keyval` and `gdk_event_get_state`; most keys go through an accelerator group and need neither |
| `PANGO_SCALE_X_LARGE` and other decimals, `GTK_STOCK_...` | Numbers of our own; our own icons |

*The files.*

| File | What it does |
| --- | --- |
| `lib/gtk3.j10` (new) | Written by `jp10 header`, never by hand |
| `src/header.c` | A pointer to a typedef of `char` is a text, `*u8` |
| `src/check.c` | Names found through a table instead of one by one; 0 for a callback |
| `src/main.c` | `gtk3` joins the libraries that come with JP10; "comes in stage 11" goes |
| `lib/syscalls.j10`, `lib/files.j10` | `rename`, `fsync`, `fchmod`, `readlink`, and `file_replace` over them (question 7) |
| `apps/mdedit/markdown.j10` (new) | Reads markdown: the blocks and the spans |
| `apps/mdedit/mdshow.j10` (new) | Program: what was found, as text, or as HTML (`--html`) for the comparison |
| `apps/mdedit/mdtools.j10` (new) | What each toolbar button writes, as a change to a text |
| `apps/mdedit/mdundo.j10` (new) | The list of changes, back and forward |
| `apps/mdedit/mdfile.j10` (new) | The file: opened, checked, saved |
| `apps/mdedit/mdlook.j10` (new, part 4) | How each letter of the text and the preview looks; no GTK |
| `apps/mdedit/mdstyle.j10` (new, part 4) | The styles as GTK's tags |
| `apps/mdedit/mdtext.j10` (new) | The text box, its styles and its callbacks |
| `apps/mdedit/mdpreview.j10` (new) | The preview |
| `apps/mdedit/mdscroll.j10` (new, after part 6) | The two scroll together |
| `apps/mdedit/mdicons.j10` (new) | The toolbar's icons, drawn with Cairo |
| `apps/mdedit/mdwindow.j10` (new) | The window, toolbar, shortcuts, title and dialogs |
| `apps/mdedit/mdedit.j10` (new) | Program: `start` |
| `tests/gtk/gtkshow.j10`, `tests/gtk/x11.sh` (new) | Part 3's small program, and its Xvfb |
| `tests/mdedit/` (new) | Hand-made documents, lists of actions, the Xvfb script, broken copies |
| `tests/tools/mdagree.c`, `mdref.c`, `mdplaces.c` (new) | Random documents from a seed: against cmark; against the referee for tables and math; and where each block and span lies |
| `tests/tools/gtksee.c` (new) | Loaded in front of GTK: writes down every text box's text and styles, the title, and where each button is |
| `tests/run_tests.sh`, `Makefile`, `.gitignore` | Section 26, the new tools |
| `docs/gtk.md` (new), `docs/reference.md`, `README.md` | The GTK chapter, the editor and the markdown rules |

The first five libraries, `markdown` to `mdfile`, know no GTK, so most of the editor is tested with no window.

*The parts and their contracts.* `ALL` stands for `rax, rcx, rdx, rsi, rdi, r8-r11`, and `ALL + xmm` adds `xmm0-xmm15`, which every C call destroys; a function with a result leaves `rax` out. Private variables are not shown. Positions are bytes from the start of the text.

```
library markdown
const   MD_PARAGRAPH  MD_HEADING  MD_CODE  MD_LIST  MD_ITEM  MD_QUOTE  MD_RULE  MD_TABLE  MD_ROW  MD_CELL  MD_MATH
        MD_BOLD  MD_ITALIC  MD_CODE_SPAN  MD_LINK  MD_MATH_SPAN  MD_ESCAPE
        MD_LOOSE  MD_LEFT  MD_RIGHT  MD_CENTER           # flags of a list, and of a cell
struct  Block { kind: i32, depth: i32, from: i64, upto: i64, inner: i64, inner_upto: i64,
                info: i64, info_upto: i64,               # the words after ```
                number: i64, flags: i64,
                parent: i64, after: i64,                 # the block it is in; the first one not inside it
                piece: i64, pieces: i64 }                # a leaf's text, line by line
        Span  { kind: i32, block: i64, from: i64, upto: i64, inner: i64, inner_upto: i64, to: i64, to_upto: i64 }
        Piece { from: i64, upto: i64, at: i64 }          # at: where it starts in the leaf's text
        Markdown { blocks: *Block, nblocks: i64, spans: *Span, nspans: i64, pieces: *Piece, npieces: i64, room for all three }
functions
    md_read(rdi out: *Markdown, rsi src: reads *u8, rdx n: i64)    # its lists come from the heap
        returns rax status: i64                          # 0, -12, or -22 for n below 0
        changes ALL, xmm0-xmm2
    md_free(rdi out: *Markdown)                          # safe to call twice
        changes ALL

library mdtools
struct  Edit { at: i64, remove: i64, add: StrBuf, select: i64, select_upto: i64 }
functions
    tool_edit(rdi tool: i64, rsi text: reads *u8, rdx n: i64, rcx from: i64, r8 upto: i64, r9 out: *Edit)
        returns rax status: i64                          # 0, -12, or -22: no such tool
        changes ALL
    tool_tip(rdi tool: i64)  returns rax tip: reads *u8  # the markdown it writes

library mdundo
functions
    undo_note(rdi at: i64, rsi bytes: reads *u8, rdx n: i64, rcx added: i32)   # one change, copied
        returns rax status: i64
        changes ALL
    undo_group(rdi open: i32)                            # what lies between is one step
    undo_back(rdi out: *Change)   returns rax more: i64  # the next change to take back; 0: none left
    undo_forward(rdi out: *Change)  returns rax more: i64
    undo_saved()   undo_changed() returns rax yes: i64   # different from the saved text?
    undo_free()

library mdfile
functions
    doc_open(rdi path: reads *u8, rsi out: **u8, rdx size: *i64)
        returns rax status: i64                          # 0, -errno, or DOC_NOT_TEXT
        changes ALL
    doc_save(rdi path: reads *u8, rsi p: reads *u8, rdx n: i64)
        returns rax status: i64                          # 0, -errno, or FILE_CHANGED: another program wrote it
        changes ALL
    doc_name()  returns rax name: reads *u8

library mdtext
functions
    callback on_insert(rdi b: *GtkTextBuffer, rsi at: *GtkTextIter, rdx s: reads *u8, rcx n: i32, r8 data: *u8)
    callback on_delete(rdi b: *GtkTextBuffer, rsi from: *GtkTextIter, rdx upto: *GtkTextIter, rcx data: *u8)
    callback on_changed(rdi b: *GtkTextBuffer, rsi data: *u8)              # asks for on_idle, once
    callback on_idle(rdi data: *u8)  returns rax more: i32                 # reads, styles, shows; 0: not again
    text_new()                 returns rax w: *GtkWidget
    text_set(rdi p: reads *u8, rsi n: i64)                                 # another file; undo starts empty
    text_get(rdi n: *i64)      returns rax p: *u8                          # g_free it
    text_tool(rdi tool: i64)   text_undo()   text_redo()   text_close()
        (each: changes ALL + xmm)

library mdpreview
functions
    preview_new()              returns rax w: *GtkWidget
    preview_show(rdi m: reads *Markdown, rsi text: reads *u8, rdx first: i64, rcx last: i64, r8 cursor: i64)
    preview_close()
        (each: changes ALL + xmm)

library mdicons
functions
    icon_new(rdi tool: i64)    returns rax w: *GtkWidget                   # changes ALL + xmm

library mdwindow
functions
    callback on_tool(rdi w: *GtkWidget, rsi tool: *u8)
    callback on_key(rdi g: *GtkAccelGroup, rsi w: *u8, rdx key: u32, rcx mods: u32, r8 data: *u8)  returns rax done: i32
    callback on_close(rdi w: *GtkWidget, rsi e: *GdkEvent, rdx data: *u8)  returns rax stay: i32
    window_open(rdi path: reads *u8)  returns rax status: i64              # 0, or -1: no display
    window_close()
        (each: changes ALL + xmm)
```

`start` reads the one argument, a file to open, then `window_open`, `gtk_main`, `window_close`, and only then checks `heap_in_use`, prints and exits.

*One change in the text.* GTK runs `on_insert` or `on_delete`, which give the change to `mdundo`, then `on_changed`, which asks for `on_idle`. When the keys are dealt with, `on_idle` reads the whole text with `md_read`, compares the blocks with the last ones from both ends, styles again only the blocks between, and gives the same range to the preview. So ten keys at once are one piece of work. GTK counts characters and the library bytes, and GTK ends lines at some characters that markdown does not, so places go to GTK as characters from the start, never as lines.

*The markdown rules.* CommonMark's, for what is on the list; anything else stays as the text it is.

- Headings are 1 to 6 `#` and a space. A paragraph runs until a blank line or the start of another block.
- Bold and italic with `*` and with `_`, one inside the other, by CommonMark's rules for which marks open and close. Inline code with any number of backticks. A backslash before a mark makes it plain.
- Code blocks between lines of three or more backticks or `~`; one that is never closed runs to the end.
- Lists with `-`, `*`, `+`, `1.` and `1)`, two deep; a third level is text in the second. An item may hold paragraphs, a code block and the second list. Quotes hold everything but another quote.
- Links are `[text](address)`. Rules are three or more `-`, `*` or `_`. **`---` right under a paragraph is plain text, not a rule,** as other programs read it as a heading; the toolbar puts a blank line first.
- A table is a row, a line of dashes with optional `:`, and more rows, as on GitHub. `\|` is a bar inside a cell.
- Math: `$` opens before a character that is not a space, and closes after one that is not a space and not before a digit, so "$5 and $10" is text. `$$` runs to the next `$$`, over several lines, but not past a blank line; without its end it is text. Math and code go before everything else inside a paragraph. **Code wins (Ted, Dec 22, 2026): a `$` inside backticks never opens or closes math,** nor does a `$$` line inside code that began in a line before; pandoc lets a `$` pair with one inside code, and `tests/mdedit/pandoc-math.txt` lists where that shows. `\$` is a dollar.
- Plain text: HTML, `&amp;`, pictures, links by reference or in `<...>`, titles in links, headings underlined with `=`, code by four spaces, footnotes.

*How each part is tested with no one watching.*

- **Part 2.** Hand-made documents with the answer beside them, one for each rule. Random documents with a fixed seed: those with no table and no math (`mdagree`), `mdshow --html` against cmark, byte for byte; those with them, against `mdref`, in C with rules of its own. Random bytes, cut-off documents and very long lines: no crash, every block and span inside the text and inside its parent, in the normal, junk and `--check` builds. `heap_in_use` 0. 1 MB of any document in a time that grows with its size, `*` and `[` a hundred thousand times included.
- **Part 3.** `hdrcheck` on `lib/gtk3.j10`; `gtkshow` in an Xvfb of its own, with real keys and clicks, in the three builds; with no display, one line and status 1. The test's programs get a home folder of their own and no session bus, so Ted's settings and recent files are never touched.
- **Part 4.** `mdtools`, `mdundo` and `mdfile` by themselves: every tool on every kind of selection; 100,000 random changes, undone to the start and redone to the end, against a model in C; saving with a full disk, a folder that cannot be written, a link, a read-only file, and a process killed in the middle: the old file or the new one is there whole, always.
- **Part 5.** Lists of actions, typed and clicked with `xdotool` at the places `gtksee` gives, hand-made and random with a seed. Then the text is the one the same actions give in a model with no GTK; the styles in the text box are the ones `mdshow` gives for that text, at every character; so is the preview; and the saved file is the text, byte for byte. Afterwards the same text is opened fresh and must look the same, which finds a style left behind. The CPU idle and while typing, with a wide limit, and memory after 1 and after 20 files.
- **Broken copies:** a style left on text no longer bold, a place counted in bytes given as characters, math read as markdown, an undo one change short, a save written over the old file, `g_free` left out, a callback that keeps no `rbx`.

*The questions, each with the answer suggested. Ted took every one as suggested (Dec 22, 2026), with these notes:*

- 1: yes, and it is the only change to the language during the freeze. As small as possible: 0 only, nothing else in a callback's place. Its own commit, with tests, and a note under "Notes for version 1.3" (not in `tests/public.list`, which holds `lib/` only).
- 2 and 3: no, as suggested.
- 6: yes, `lib/gtk3.j10` is kept the same way as `lib/sdl2.j10`. The `gchar` fault and the slow lookup are faults of the tool, each fixed in a commit of its own.
- 16: the name is `mdedit`, in `apps/mdedit/`.


1. LANGUAGE. **0 where C takes a callback.** `g_signal_connect` is `g_signal_connect_data` with 0 for one of its two functions, and jp10 refuses that. Suggested: yes, 0 may go to a `c` line's `callback` argument and means none, as with a pointer. It was an error before, so nothing written changes. Without it, each such call needs a callback of ours that does nothing.
2. LANGUAGE. **A JP10 function that takes a callback,** or a `c` line that names another function than its own, so that `g_signal_connect` could be written by hand. Suggested: neither. With question 1 the call is one line; I count how often it hurts. Chapter 9's sentence about pointing a macro at a function is then changed to say: call the function under it.
3. LANGUAGE. **What a kept callback changes during our own calls.** Suggested: no new rule. Private data in the callback's library, as above, keeps every list true for its callers, and chapter 2 and the docs say how. The other way would be to let a function that calls C list a variable some callback changes, without the warning.
4. **The hand-written library.** I have found nothing yet that must go in one, once question 1 is a yes: all that is left is a few decimal constants. Suggested: `gtk3_extra.j10` only if part 3 finds something for it, as `sdl2_extra` ended up empty.
5. **Chapter 11's "finished when".** Suggested: "the markdown editor works, its styles, preview and saved file are what the markdown library says, and everything GTK gave is handed back". No menu. Cairo is used for the icons, so drawing is tested.
6. **`lib/gtk3.j10` in the project.** Suggested: yes, as for SDL: 2.3 MB, held by `hdrcheck`, not in the public list. And first the slow lookup is fixed, in a commit of its own, as is the `gchar` fault.
7. **Saving.** Suggested: a new function in `files`, `file_replace(path, p, n)`, for any program: a new file in the same folder, written, `fsync`, given the old one's permissions, renamed over it. A link is followed, so it stays a link. A file you may not write is refused, though a rename would work. A file with two names (a hard link) loses the tie: said in the docs. The four new system calls are new names, which can clash with a program's own function: in the notes for the version.
8. **A file another program changed since it was opened.** The prompt does not say. Suggested: ask before saving over it.
9. **The reference.** Suggested: cmark for everything it knows; `mdref`, in C, for tables and math; and pandoc on the hand-made tables and math as a third opinion, skipped where it is not installed.
10. **Math.** Suggested: the rules above, the dollars shown in the preview too ("exactly as written"), and no toolbar button, as none is asked for.
11. **More than the list, because people type it.** Suggested: headings 4 to 6, `_` for bold and italic, and the backslash; else a document from elsewhere looks wrong, and nobody could write a plain `*`.
12. **Pressing a button again.** Suggested: it takes the mark off; another heading replaces the first. With nothing selected, bold writes `**text**` with "text" selected, so typing replaces it.
13. **The preview.** Suggested: a second text box that cannot be edited, which scrolls to the block the cursor is in. Tables in a fixed-width font with their columns lined up. A link shows its address as a tooltip and does not open a browser.
14. **What it opens.** Suggested: UTF-8 text only, up to 64 MB; anything else is refused with a message and not touched. Line ends and a missing last newline are saved as they were.
15. **More shortcuts.** Suggested: Ctrl+N, Ctrl+O, Ctrl+Shift+S, Ctrl+Q, Ctrl+K for a link, and Ctrl+Shift+Z and Ctrl+Y for redo.
16. **Where it lives.** Suggested: `apps/mdedit/`, beside `games/`. Its libraries start with `md`, so another name would change one file and one text.

**Stage 12: where it stands** (kept up to date during the stage; enough to carry on from).

*What Ted asked for (Dec 22, 2026).* A terminal window written in JP10, `jpterm`, talking to the X server over its socket with system calls only: no Xlib, no XCB, no GTK, no C library. It runs a shell, shows what programs write, and sends them the keys. If the window side works, it becomes the start of a small JP10 window library for simple programs; rich programs like mdedit stay on GTK. *The finish line:* bash runs in it; the JP10 `term` programs (`tests/menu.j10` and friends) work in it; less and vi are usable in it; `cat` of a large file is quick; idle, it uses almost no processor.

*Rules from Ted for the whole stage.* The language is frozen: nothing is added to it. Anything awkward goes in each part's report with a count. Each report also counts the system calls the code makes, and how many of their results are not checked: evidence for the 2.0 round (`ask` / `asks`). The X11 code starts as a library beside the program, not in `lib/`; it moves there only when Ted decides it has proved itself. Window tests only in an Xvfb of their own. Stop after each part and report. *Not in this stage,* each on the later list: register lights and a memory view in the window, the clipboard, scrollback search, Unicode beyond what the font has, input methods, Wayland.

*Part 1 (on paper): done, and Ted answered the questions.* The rest of this section is it. It has no code, so no system calls to count.

*Part 2 (the window library and its demo): done.* In `apps/jpterm/`: `xconn` (the connection), `xkeys` and `xsyms` (from a key to bytes), `jpfont` and `jpglyphs` (the font), `xwin` (the window; what a program uses) and `xdemo`. The tests are section 30 and `tests/jpterm/`.

- *How it is checked:* `fontpaint` draws the same scene itself from X's font files, and every pixel is compared (24 and 16 bits, two screens). Every key of nine layouts is compared with Xlib, and 382 presses of the other keys with what xterm sent (`keys.xterm`, made by `record-keys.sh`). `xfake` is a server that refuses, says nothing, sends other bytes, or goes away after N bytes; and Xvfb is killed while the demo draws. Eleven broken copies.
- *Found by comparing:* Ctrl+C under a Russian layout has to come from the other layout; Caps Lock changes Czech's letters on the number row; Shift does nothing to the number pad with today's layouts.
- *Known limits:* with two layouts, the server's old table (GetKeyboardMapping) does not say whose the AltGr characters are when only one layout has them, so the other layout gets them too. The XKEYBOARD extension would say. Dead keys and Compose give nothing (no input methods, as planned). A time limit counts from the last thing that came or went, as JP10 has no clock call. A server that takes or answers nothing for ten seconds counts as gone, also once the window is open: another program that holds the server that long would end a terminal, so part 4 should wait longer there.
- *Awkward in JP10:* `else if` 6 more, 22 in all. New: `fit` with an empty way out, where the value always fits, 25 times. A `*u8` read as a struct takes two lines and a second name, 18 times. `uses` lists: 37, of which 9 have more than 5 names and 2 more than 10 (the longest 14); mostly the library's own tables passed up through every caller. (The first report said 38 long ones: that was every list.)
- *Found on the way:* mdedit had a function named `connect`, which is `attach` now. `jp10 learn` left two kinds of function to its own check to refuse; mended after this part (notes for the next version).
- *System calls:* 10 places, all in `xconn`: `uname`, `socket`, `connect`, `poll`, `sendto`, `read`, `fcntl` twice, `close` twice. **Not checked: 2**, both `close`. (`exit` is not counted: it does not come back.)
- *For the notes of the version after 1.3:* four new system call names, `socket`, `connect`, `sendto` and `uname`.

*Part 3 (the screen model): done (Dec 23, 2026).* `apps/jpterm/jpscreen.j10`, which knows no window, and `jpwide.j10`, made from glibc's table by `font/widths.sh`. The tests are section 31.

- *First, the recordings.* `tests/jpterm/record-programs.sh` runs bash, less and vi with a home folder made for it and removed after, no other variables, no startup files or history, and no network (Ted's limits). All they sent was in the list in 5, or is dropped as planned. vi sends `CSI > 4;2 m` and `CSI ? 4 m`, which must not be taken for styles.
- *How it is checked:* `screenagree` gives the same bytes to tmux 3.8 and compares every character, colour and style, the cursor, the modes, the title and the answers: 217 sequences by hand, the recordings stopped at 144 places, and 4,000 random sequences in each of the three builds. A random one that goes wrong is made shorter by itself. The 217 are also compared with what xterm 414 showed (`record-screens.sh`; no colours there). The bytes in pieces of 1, 2, 3 and 7 give the same screen; each row that changes is marked; 90 changes of size while bytes come; every character's width; twelve broken copies.
- *Where tmux and xterm differ, it does as xterm,* since TERM says xterm. `screens.differ` has the 64 cases where one of the two is not followed, each with its reason: 52 tmux, 11 xterm, 1 both. The commonest: after a full row tmux's cursor stands one past the last column. tmux also moves lines outside the rows that scroll, and leaves half a wide character. One is a fault in xterm 414: on a row that has scrolled it does not insert or delete characters.
- *Other than the plan:* the three programs that only the tests use are in `tests/jpterm/`. `CSI ? 1049 l` puts the cursor back even outside the other screen, as xterm does. More than 32 numbers in a sequence are passed over.
- *Speed:* 10 MB of text goes through the model in 0.02 to 0.04 seconds, without a window.
- *tmux before 3.8* (Ubuntu 24.04 has 3.4) does other things in other ways, so there the tmux checks are skipped by name, and those against xterm's record run.
- *Awkward in JP10:* `else if` 1 more, 23 in all. New: 76 tests of one letter or number (`if c = 'K' { ... }`), where C has `switch`. `fit` with an empty way out 3 more, 28. `*u8` read as a struct 1 more, 19; a cell read as two `u64` to copy it, 8. A function that needs two results, 1: the second goes in the struct. A call's result that a way out does not need has to be read all the same, or the call moved: 3 times. No long `uses` list (9, at most 5 names), as the screen is one struct whose pointer goes along in `rbx`.
- *System calls:* **none** in the library; memory comes from `heap`. The test program has 1, `read`, and its result is checked.

*Part 4 (the terminal): done (Dec 23, 2026).* `apps/jpterm/jppty.j10`, a program in a terminal of its own, and `jpterm.j10`, the loop, the colours and the drawing. The tests are section 32 and `tests/jpterm/term.sh`.

- *How it waits:* one `poll` for the X socket, the pseudo-terminal and `signalfd4`'s file (Ted), with no handler: SIGCHLD when the shell ends, SIGTERM and SIGHUP. So the window closes when the shell ends, also while a program it started still has the terminal open, where reading would never give `EIO`. The program starts with no signal held back or ignored. Started by `nohup`, a HUP is nothing to jpterm.
- *How it ends:* with the program's status, or 128 and the signal that ended it; 0 for the close button; 143 and 129 for TERM and HUP; 1 with a line when the X server goes or the program cannot be run. The kernel gives what runs there HUP; one that takes no notice is left after a second.
- *What it draws:* only rows that changed and those the cursor left and came to, 60 times a second at most, and never while the last picture still waits to go out. With nothing to do it does not wake.
- *How it is checked:* `termscene`, in C, makes the scene from the model's dump with xterm's 256 colours worked out by itself, and `fontpaint` compares every pixel: recordings, random streams, styles, wide characters, both cursors, four sizes. `xfake log` writes down what goes to the server, and `xfake freeze` takes nothing for a while. Signals, files, environment, memory and what is left are looked at from outside. Eighteen broken copies; four were not caught at first, and those tests were made to look closer.
- *Changed in part 2's library:* `x_patience`. Once the window is open the server may take as long as it likes: before, one that took nothing for ten seconds counted as gone.
- *Other than the plan:* an italic is drawn underlined, as planned, and a dim one half way to its background. What `process` does to find a program in PATH was private there, so `jppty` had it again (about 90 lines); since then it is `run_exec` there, and jpterm uses it (Ted).
- *Awkward in JP10:* `else if` none, 23 in all. The other counts are in "For 2.0".
- *System calls:* 35 places, 32 in `jppty` and 3 in `jpterm`. **Not checked: 10:** `close` 3, `rt_sigprocmask` 2, and `clock_gettime`, `rt_sigaction`, `setsid`, `poll` and `write` 1 each. Only the `write` could matter: it tells why a program did not start, and were it lost, jpterm would end with 127 and no words.

*Part 5 (real programs, and measured): done (Dec 23, 2026).* `tests/jpterm/real.sh`, with a file of keys for each program in `tests/jpterm/sessions/`; in section 32.

- *How it is checked:* the same keys go to the program twice: from `ptyrun`, which has a terminal and no window, and as real key presses in jpterm's window. At each place where nothing more comes, the window has to show what the screen model makes of all the program sent `ptyrun` up to there, every pixel; and at the end both have the same status. bash: 26 places (editing, history, completion, `Ctrl+R`, jobs with `Ctrl+Z` and `fg`, `Ctrl+C` in `yes`, colours, two other sizes). less: 20 (pages, searching, long lines, help, two sizes). vi: 26 (typing, undo, two windows, colours, two sizes, saving, a command). `menu`, and `keys` and `fail`, with `lib/term`: 9 and 2. In the three builds.
- *Also:* 10 MB at once, with limits; and the window closed while `yes`, a pipe, `menu`, `cat`, vi or less runs in bash: nothing is left. Three more broken copies, 21 in all.
- *Found:* no fault in jpterm. bash takes a terminal that is not its own by itself, so a broken copy that does not give it one is not seen with bash; the check of what a program hears when the window closes sees it.
- *Ted's limits for the recordings hold here too:* a home folder made for it, no variables but a few, no startup files or history, and no network where `unshare` may take it away.
- *Measured beside xterm* (`bench/jpterm/RESULTS.md`): 10 MB of text in 78 ms (xterm 305), of colours in 95 ms (5,256), 304 KB of memory (6,876 of its own), and in a minute of nothing not awake once (nor is xterm). The targets were a second, 10 MB, and nothing. After part 7 (the clipboard) measured again: the same speed, 20 KB more memory, 23.6 KB more program, and still not awake.
- *Awkward in JP10:* nothing new, as no JP10 was written but a move: `jppty`'s own search of PATH is gone (107 lines), and `run_exec` in `process` does it.
- *System calls:* none new. `jppty` has two places less, both `execve`, both checked. So the stage has 43 places, and 12 not checked.

*Part 6 (the docs): done (Dec 23, 2026), and stage 12 with it.* `docs/jpterm.md` is new: when to take SDL, GTK or this; how to use `jpterm`, and what it does not do; a whole small program with the window library (`typed`); the library's calls; how the parts fit together; how it is tested.

- *How it is checked:* `tests/jpterm/typed.sh` runs the page's program without a display, types in its window, makes it larger and compares every pixel (section 18).
- *Found on the way:* the tests took the new program for one that "only shows a form", and passed without building it, as its constants stand in a column (`PAPER  =`). `doccheck` reads that now, and a new check fails when a program in `docs/examples/run.txt` was not found in `docs/`. A new trap is on `docs/ai-start.md`: a text cannot be moved into a register.
- *Awkward in JP10:* in `typed`, about 140 lines: one `fit` with a way out that cannot happen, and two long `uses` lists (11 names), for the font's tables. *System calls:* none of its own.
- *Decided (Ted, Dec 23, 2026):* the window library stays in `apps/jpterm/` until a second program uses it ("Later, if needed", chapter 11).
- *Still open:* section 32 has not run with Ubuntu's older tools yet.

*Part 7 (the clipboard): on paper first (Dec 23, 2026). Ted: all seven answers as suggested. What was done is after the questions.*

*What was tried here first* (xterm 414, xclip 0.13, xsel 1.2.1, in an Xvfb):

- xterm asks for UTF8_STRING, then TEXT, COMPOUND_TEXT and STRING, with the time of the click. It turns `\n` into `\r` and `\r\n` into two `\r`, keeps tabs, and writes ESC, 3, 4, backspace and 127 as spaces, but lets 1, 2 and U+009B through.
- A selection in xterm takes a wrapped line as one line, ends other lines with `\n`, keeps spaces that were written at the end of a line, and takes a wide character whole from either half. It is still handed out after its text on the screen is overwritten. When xterm is killed, the server says that nobody has it.
- xterm does nothing special with Ctrl+Shift+C and V (it sends 3 and 22), and Shift+Insert pastes PRIMARY.
- 1 MB comes from xclip as INCR in 2 pieces, the larger 1,048,575 bytes; from xsel in 263, of 4,000 at most. xterm takes 1 MB in 106 ms.
- jpterm has no lines above the screen, so 1 MB can only be selected from a very large window: 1000 by 350 characters of 3 bytes each is 1.05 MB. jpterm opens at that size in an Xvfb of 9000 by 6300, which takes 289 MB, or 181 with 16-bit colours.

*What in jpterm has to change first*

| Now | Then |
| --- | --- |
| Any request the server refuses ends jpterm. A program that asks for text and closes would do that | Requests on another program's window are marked, by their number, as ones that may fail; those errors are passed over. All others still end it |
| `win_event` takes any DestroyNotify for its own window's | It looks at which window |
| `type_in` drops what does not fit in 64 KB, and `send_typed` moves the rest to the front each time | A queue on the heap that grows, with a place it is read from. Keys typed after a paste go behind it |
| An answer from the server is at most 32 KB | Stays: text is read 32,000 bytes at a time, however large the pieces are |
| The screen does not know which rows were wrapped | One mark for each row, kept through scrolling, erasing, the other screen and a new size |
| `?2004` is dropped | Kept in `Screen`; off again after `ESC c` |

*Selecting.* The left button and moving selects, by characters, in reverse; the text is copied when the button is let go, and jpterm then owns PRIMARY. A click alone takes the highlight away. The highlight also goes when a row under it changes or another program takes PRIMARY; in the first case the text stays available, as in xterm. A wrapped line comes out as one line. Programs that ask for the mouse still do not get it, so selecting works in them too. Only movement with the button down is asked of the server, so idle still means no waking.

*Pasting.* The middle button asks for PRIMARY, Ctrl+Shift+V for CLIPBOARD: as UTF8_STRING, and if that is refused as STRING, which is Latin-1. The whole text is gathered first and then goes to the program, so an owner that ends halfway leaves nothing behind instead of half a command. `\n` and `\r\n` become one `\r`. Tabs stay; every other control character, U+0080 to U+009F included, is left out, so no text can hold the `ESC [ 201 ~` that ends a bracketed paste. Bytes that are not UTF-8 become U+FFFD. The brackets go around it if the program has them on when it is sent. With them off, a line end runs the command, as in every terminal.

*Handing out.* TARGETS, TIMESTAMP, MULTIPLE, UTF8_STRING, `text/plain;charset=utf-8`, TEXT, and STRING with `?` for what Latin-1 has not. Up to 64 KB at once, more by INCR in pieces of 64 KB, each when the other program has taken the last. Up to 8 at a time; a ninth is refused. A transfer keeps the text it began with if something else is selected meanwhile. PRIMARY and CLIPBOARD are two copies. A request that names jpterm's own window is refused, and jpterm pastes its own text without the server: asking for events on "the other window" would otherwise replace its own.

*Time.* Ownership is taken and given up with the time of the click or key, never 0, as X's rules ask. A transfer where nothing happens for 10 seconds is dropped; only while one runs does `poll` have a time limit for it.

*The files*

| File | What | Lines, about |
| --- | --- | --- |
| `jpselect.j10` (new) | From two places on the screen to text; knows no window | 200 |
| `xclip.j10` (new) | Owning, handing out, asking, INCR both ways; knows no terminal | 600 |
| `xconn`, `xwin` | Requests that may fail; the mouse; events of other windows | 120 more |
| `jpscreen` | Wrap marks, `?2004` | 60 more |
| `jpterm` | Highlight, the two keys, the queue, cleaning what is pasted | 250 more |

**System calls:** no new one. Everything goes over the socket that is there, and `clock_gettime` is in `lib/syscalls.j10` already.

*The tests,* section 33, each in an Xvfb of its own

| What | How |
| --- | --- |
| Rows to text | `jpselect` alone, against `tmux capture-pane -J` for wrapping, and random screens against a model in C |
| The same drag in xterm and jpterm | The same text shown in both, `xclip -o` compared; differences by decision are listed |
| Copy and paste | jpterm to xterm, xterm to jpterm, jpterm to jpterm, to itself; PRIMARY and CLIPBOARD; xclip and xsel both ways |
| 1 MB in | From xclip (2 large pieces), xsel (263 small ones) and another jpterm: every byte |
| 1 MB out | From the 1000 by 350 window to xclip, xsel, xterm and jpterm |
| Bracketed paste | On, off, turned off by `ESC c`, and a text that holds the end mark; bash gets a line and does not run it |
| Owners and askers that end | A small C program that stops at each step: before answering, between pieces, after asking, with a window already gone, with nonsense for a property. jpterm goes on, and gives its memory back |
| Rules | The same C program: every target, old times, MULTIPLE, nine at once, a new selection in the middle of a transfer |
| Idle | Still no waking with a selection held |

In the three builds, with broken copies of its own. xterm to jpterm with 1 MB needs a selection reaching back through xterm's saved lines; tried with 14 KB only so far. If 1 MB cannot be made reliable, a very large xterm window is used instead.

*It will not do:* scroll while selecting, `OSC 52` (a program writing or reading the clipboard), COMPOUND_TEXT, pictures, or keep the text after jpterm ends. A clipboard manager, if one runs, may keep it.

*The questions, each with the answer suggested*

1. **Double and triple click** for a word and a line? Suggested: yes, with xterm's idea of a word (letters, digits, `_`), and a triple click taking the whole wrapped line, as far as the screen has it.
2. **Spaces at the end of a line.** The screen does not know written spaces from empty cells. Suggested: leave them out, unless the line goes on in the next row. xterm keeps written ones.
3. **Control characters in a paste.** Suggested: left out, as above. xterm writes some as spaces and lets others through.
4. **Shift+Insert** pastes PRIMARY, as in xterm? Suggested: yes; it sends `ESC [ 2 ; 2 ~` to the program now.
5. **The most a paste may be.** Suggested: 64 MB; more is not pasted at all.
6. **Ctrl+Shift+C with nothing selected.** Suggested: CLIPBOARD stays as it is, and the program gets nothing.
7. **Right button** makes the selection longer, as in xterm? Suggested: not in this part.

*Part 7: done (Dec 23, 2026).* As on paper, with all seven answers as suggested. `xclip` came to 1,230 lines instead of 600 and `jpselect` to 360. The tests are section 33 and `tests/jpterm/clip.sh`, with `clipside` (a program that has a text or asks for one, and does it wrong when told to) and `selagree` (a model of selecting).

- *How it is checked:* 44 drags and clicks are done in xterm and in jpterm, and `clipside` compares what is selected; random parts of random screens against the model; wrapped lines against `tmux capture-pane -J`. 1,051,615 bytes go from jpterm to xclip, xsel, xterm and another jpterm, and from xclip, xsel and xterm to jpterm, every byte. 64 MB are pasted, and of one byte more nothing is.
- *Changed since (Ted, Dec 23, 2026): a web address is one word,* whatever xterm does. Words are letters, digits and `: / . ? = & - _ % + ~ # @`, without a trailing `. : ?`. Brackets end a word, but in an address (`://` in it, or `www.` at its start) those that are pairs join. `tests/jpterm/words.cases` has 108 cases, and `selagree` a model of it. *Why xterm 390 on Ubuntu took all of `http://a.b/c_d-e?f=1&g=2`:* a patch of Ubuntu's, `950_ubuntu_charclass_highlight.diff`, turns on the `charClass` line in `/etc/X11/app-defaults/XTerm`, which xterm ships as a comment and Debian leaves so (seen in the package 390-1ubuntu3). xterm's built-in classes are the same. The comparison with xterm now sets its own classes, so that it is the same on every system.
- *Otherwise than xterm, on purpose:* no spaces at the end of a line; a double click goes on past a row that ended early because a wide character did not fit.
- *Learnt from xterm by comparing:* a wide character is taken once the mouse is past it, and a drag that begins right of a line's end does not take that line's end.
- *Found by the tests in the new code:* a program that asks for a long text and is gone at once kept its place among the eight for ten seconds. The window is looked at first now, after its events were asked for. A window that is there and takes nothing, such as the root window, still keeps its place that long.
- *Known limits:* what is on the screen is all that can be selected, and there is no scrolling while selecting. The other limits are in the paper above.
- *Awkward in JP10:* `else if` 3 more, 26 in all. Tests of one letter or number where C has `switch`: 44 more, 23 of them in `xclip`. `fit` with a way out that cannot happen: 2. A `*u8` read as another pointer: 15, all in `xclip`. `uses` lists: 32 more, of which 5 have more than 5 names; the longest is `jpterm`'s, 16 (it was 14). One pointer cannot be taken from another, so a count goes along: now in `docs/ai-start.md`.
- *System calls:* no new one, and no new place that makes one, so no more results that are not checked.

*Part 8 (scrollback): done (Dec 23, 2026). The paper comes first, and what was found and measured after it.*

*What Ted asked for.* Lines that scroll off the top are kept, by memory and not by count: 32 MB, adjustable, stored compactly. Shift+Page Up, Shift+Page Down and the wheel move through them, and a key that goes to the program returns to the bottom. Selecting and copying work there too. The other screen keeps none. The store is a small library of its own, a ring of lines with a memory limit. The cost is measured beside part 5's numbers.

*How many lines 32 MB hold* (counted by a trial of the format below, rows of 80 columns)

| What | Characters | Colour changes | Bytes a line | Lines in 32 MB |
| --- | --- | --- | --- | --- |
| JP10 source, all of it | 42 | 0 | 51 | 659,000 |
| `git log -p --color` | 21 | 0.9 | 42 | 791,000 |
| The docs, long lines over several rows | 49 | 0 | 58 | 583,000 |
| `ls -l --color /usr/bin` | 57 | 1.1 | 79 | 424,000 |
| `ls --color` in columns | 46 | 3 | 91 | 369,000 |
| `grep --color -n` | 46 | 6.3 | 131 | 256,000 |
| 80 plain characters in each | 80 | 0 | 88 | 381,000 |
| A colour of its own for every cell | 80 | 80 | 1,048 | 32,000 |

So about 250,000 to 800,000 typical lines, and 32,000 at the worst here. As cells, 16 bytes each, a line of 80 takes 1,280 bytes, and 32 MB would hold 26,000. xterm keeps 1,024 lines unless told otherwise.

*What was tried here first* (xterm 414, in an Xvfb)

- It saves what leaves row 1 on the main screen: also when only rows 1 to 5 scroll, for `CSI S`, and for `CSI M` in row 1. Rows that scroll lower down are not saved, and `CSI 2 J` saves nothing.
- `CSI 3 J` empties what is saved, and so does `ESC c`. `clear` sends `CSI 3 J` (terminfo's `E3`).
- The other screen adds nothing and cannot be scrolled; coming back, the saved lines are there.
- Shift+Page Up moves half a screen, a notch of the wheel five lines. New output goes back to the bottom, unless `scrollTtyOutput` is off; then the same lines stay in view.
- Made taller, it takes saved lines back onto the screen. Made shorter, the rows that go off the top are saved.

*The store, `linering.j10`.* It knows lines as bytes, and nothing of characters, colours or terminals.

- `ring_start(r, limit)`, `ring_add(r, p, n)`, `ring_get(r, number)`, `ring_cut(r, n)` (the newest n go), `ring_clear`, `ring_end`. A line keeps its number for good, from 0 on; the ring says which is its first and how many it has.
- Blocks of 128 KB, taken from the heap as they are needed, so an empty store costs nothing. At the limit the oldest block is used again: about 2,000 lines go at once, and no system call is made. The blocks' own overhead counts towards the limit.
- One block of 32 MB would be simpler, but this system gives large pages (2 MB) to large pieces, so one line could cost 2 MB.
- A line is found by its number: its block by halving, then along the block. No list of all lines, which would cost 8 bytes for each.
- With no memory for a block, the oldest is used again; with none at all, the line is not kept. jpterm goes on.

*A line, `jpline.j10`.* From a row of cells to bytes and back. In front 8 bytes: how many bytes, colour changes and cells, and the wrap marks. Then 12 bytes for each change of colour or style, with the column where it begins, and then the characters in UTF-8. Empty cells at the end are left out unless they have a colour. A line of 1,000 columns at its worst takes 16 KB, so it always fits a block. `Cell` and its `CELL_` numbers move here from `jpscreen`, which uses it.

*In jpterm*

- **What is shown** starts at a line's number, not so many lines above the bottom, so output does not move it. If that line is dropped, it goes to the oldest there is.
- **The cursor** is drawn only where its row is in view.
- **What returns to the bottom:** a key that sends bytes, and a paste. Not Shift alone, not Ctrl+Shift+C, and not the answers jpterm gives a program.
- **Selecting** goes by line numbers too. So the highlight moves up with its text and stays while output goes on; now it is lost at the first scroll. It goes when its text is changed, or dropped. For that a row's "written" mark moves with the row, beside `changed`, which says what to draw.
- **While the button is down** the wheel and Shift+Page Up work, so more than a screen can be taken. Double and triple clicks go on into the saved lines.
- **Another size:** rows that go off the top are saved, and come back when it is made taller, as in xterm. Lines are not wrapped again (answer 7 of part 1): one that is wider than the window is shown cut, but is kept whole, and copying past its edge takes all of it.
- **With 32 MB full of plain text** a selection of everything is about 30 MB, which goes out by INCR as now.

*The size* is an option before the command: `jpterm --back 64 vi`, in MB, 0 for none, 4,096 at most. Anything else is a message and exit status 2.

*What it should cost,* to be measured

| What | Part 5 | With the clipboard | Expected |
| --- | --- | --- | --- |
| 10 MB of text (ms) | 78 | 79 | about 90: 158,000 lines at 70 ns, tried in C |
| 10 MB of colour (ms) | 95 | 94 | about 105 |
| 10 MB of jumps (ms) | 103 | 95 | the same: nothing scrolls |
| Memory, before anything scrolled (KB) | not measured | not measured | about 30 more than now |
| Memory after 10 MB of text (KB) | 304 | 336 | about 11,500, as all 158,000 lines are kept |
| Memory when full | | | 32 MB and what there is now |
| A minute of nothing: times awake | 0 | 0 | 0 |

The memory after 10 MB is the number that will look worse, and is what was asked for. So these are added: before anything scrolled, when full, with `--back 0`, speed once the ring is full, and a step back at the oldest end. Beside xterm as it comes, and with `-sl 158000`, which keeps the same lines.

*The files*

| File | What | Lines, about |
| --- | --- | --- |
| `linering.j10` (new) | The ring of lines | 250 |
| `jpline.j10` (new) | A row of cells to bytes and back | 200 |
| `jpscreen` | Rows that leave go to the store; `CSI 3 J`; another size | 120 more |
| `jpselect` | Rows by line number, from the screen or the store | 80 more |
| `jpterm` | What is shown, keys, wheel, `--back` | 200 more |

The clipboard came to twice what its paper said, so this may too. `linering` stays in `apps/jpterm/` like `xwin`, until a second program uses it.

**System calls:** no new one. The heap's `mmap` gives the blocks.

*The tests,* a new section 34, in the three builds, with broken copies of its own

| What | How |
| --- | --- |
| The ring | Random adding, reading, cutting and emptying, with limits from one block up, against a model in C; memory never above the limit; no memory at each block |
| A line there and back | Random rows: every width, wide characters on the edge, a colour in every cell, coloured spaces at the end |
| What is kept | All the recordings and random screens of section 31: the whole of it against `tmux capture-pane -S -`, and the differences listed |
| What is shown | The same steps with keys and wheel in xterm and jpterm, and the text on top compared; pixels for colours |
| Selecting | `selagree` with lines above the screen; 1 MB from an ordinary window, which part 7 needed a huge one for |
| While output runs | The view and the highlight stay; the oldest lines dropped under them |
| The other screen, `CSI 3 J`, `ESC c`, sizes | Each as tried above |
| Idle | No waking when scrolled back |

*It will not do:* a scroll bar, searching, wrapping saved lines again, saving them to a file, or telling a program about the wheel.

*The questions, each with the answer suggested*

1. **New output while scrolled back.** Suggested: the view stays where it is. xterm goes to the bottom, so reading while something runs is not possible there. It would be a listed difference.
2. **How far.** Suggested: as xterm, half a screen for the keys and five lines for a notch of the wheel.
3. **Shift+Page Up on the other screen.** Suggested: it goes to the program, as now, since there is nothing to scroll. The wheel does nothing there.
4. **`clear` empties the saved lines,** as in xterm, because it sends `CSI 3 J`. Suggested: yes. Ctrl+L in bash does not.
5. **Dragging above or below the window** scrolls while the button is held. Suggested: yes, a line every 50 ms, with a timer only for that time.
6. **The option's name and range.** Suggested: `--back MB`, 0 to 4,096, 32 without it.
7. **A sign that you are scrolled back.** Suggested: none, as in xterm; the cursor is not to be seen, and any key returns.

*Ted's answers:* 1, 2, 3, 5 and 6 as suggested. 7: yes, a small count of the lines below, in the top right corner, only while scrolled back. 4: first see what Claude Code and Grok's CLI send.

*What the two send* (Claude Code 2.1.357, Grok 1.0.116; a question, an answer of 60 lines, two other sizes of the window, `/clear` and the end, recorded with `script` inside jpterm; each also kept off the other screen by its own setting)

| | Other screen | `ESC [3J` | `ESC c` | Asks for the mouse |
| --- | --- | --- | --- | --- |
| Claude Code | yes | no | no | yes |
| Claude Code, on the main screen | no | no | no | no |
| Grok | yes | no | no | yes |
| Grok, on the main screen | no | no | no | yes |

Neither sent the code that empties saved lines, so by Ted's rule `CSI 3 J` and `ESC c` empty them, as in xterm. Both programs have `[3J` in their files, so they may send it at another time. As they draw on the other screen and get no mouse from jpterm, the wheel does nothing in them.

*What came out*

- 10 MB of text: 99 ms, where it was 82 on the same day; colour 133, was 108; jumps the same. Memory: 316 KB before anything has scrolled (288 before this part), 11.5 MB after those 10 MB, 33.2 MB when full. With `--back 0` 304 and 352 KB, and the old speed. `bench/jpterm/RESULTS.md` has all of it. The step at the oldest end was not measured.
- xterm with as many lines takes 363 MB.
- `written` moves with its row, and the numbers of the lines written before they went are one range, from the first to the last. So the highlight may go though its own line did not change, when others around it did; it never stays when its text is another.
- A selection may come from lines that were wider than the window is now: they come whole.
- tmux differs from xterm in one thing: it also keeps rows that scroll out of a region lower down.
- Known differences from xterm: new output does not go to the bottom, a key does (xterm's `scrollKey`), the count in the corner, and turning the wheel while the button is held goes on selecting from where it began.
- `linering` and `jpline` came to 420 and 370 lines, with 250 and 200 on paper; the changes to the other three to about 1,000, with 400 on paper.

*Part 8b (the wheel on the other screen): done (Dec 23, 2026). The paper comes first, and Ted's answers and what was done after it.*

*What Ted asked for.* On the other screen the wheel sends Up and Down arrow keys, three for each notch, as xterm's `alternateScroll`, when the program has not been given the mouse, which in jpterm is always.

*What xterm sends* (414, tried in an Xvfb with a real wheel, the bytes the program gets)

| | One notch up |
| --- | --- |
| As it comes | Nothing: `alternateScroll` is off |
| `alternateScroll` on, or after `CSI ? 1007 h` | `ESC [ A` five times, not three: as many as the wheel's lines on the main screen |
| The same after `CSI ? 1 h` (arrows for applications) | `ESC O A` five times |
| Down | The same with `B` |
| With Shift or Alt | The same five |
| With Ctrl | Twelve: half a screen |
| While the left button is held | The same five |
| The main screen | Nothing: it scrolls |
| After `CSI ? 1007 l` | Nothing |
| After `ESC c` | As before it: a reset does not touch it |
| The program asked for the mouse (1000 and 1006) | A mouse report, `ESC [ < 64 ; 17 ; 8 M`, and no arrows |
| Shift+Page Up on the other screen | Twelve Up arrows; jpterm sends `ESC [ 5 ; 2 ~`, as decided in part 8 |

*What programs do with it* (in the same xterm, told to send three, then five; 200 numbered lines, the screen read from what the program wrote)

| | One notch down | Ten more, after one back up | |
| --- | --- | --- | --- |
| `less`, 3 | The text moves 3 lines | Line 34 is first | `ESC O B`: it asks for application arrows |
| `less`, 5 | 5 lines | Line 56 is first | |
| `vi` (vim 9.2 with no settings), 3 | The cursor goes from line 1 to 4, the text stays | The cursor is on line 34, line 12 is first | The text moves only when the cursor is at the edge |
| `vi`, 5 | The cursor goes to line 6 | On line 56, line 34 is first | |
| `nano`, 3 | The cursor, as in vi | The cursor is on line 34 | |
| `man`, 3 | 3 lines, as `less` | Line 34 | |
| `top`, `less -X` | Nothing | Nothing | They stay on the main screen, where the wheel goes through the saved lines |

None of them, nor Claude Code or Grok in the recordings of part 8, sends `CSI ? 1007`.

*What jpterm would do*

- On the other screen a notch puts three arrows in the queue for the program, together, as `ESC [ A` or `ESC O A`, whichever the arrow keys send then. On the main screen nothing changes.
- Shift, Ctrl and Alt make no difference. `--back 0` makes none either.
- While the left button is held nothing is sent: the program would draw again and the marked part would go.
- It is in `mouse` in `jpterm.j10`, with one more number in `Screen` if question 2 is yes: about 40 lines. No new system call.

*The tests*

- `less.keys` and `vi.keys` get a step `wheel up 2` or `wheel down 2`: the program gets the arrows in the terminal without a window and the wheel in jpterm's window, and both have to show the same, every pixel, as at each look now.
- Section 34: the exact bytes, in both arrow modes, up and down; none on the main screen, none with the button held; the case in it now that says "the wheel does nothing there" changes.
- Beside xterm told to send three: the same bytes.
- Broken copies: the other direction, always `ESC [`, sent on the main screen too, sent while the button is held.

*The questions, each with the answer suggested*

1. **Three or five.** xterm sends five; it is not xterm's number that is three. Suggested: three, as Ted said. In less a notch then moves 3 lines, and on the main screen 5.
2. **`CSI ? 1007 l` and `h`,** by which a program turns this off and on. Suggested: yes, on at first and again after `ESC c`. xterm is off at first.
3. **Programs that ask for the mouse,** as Claude Code and Grok do. xterm sends them reports; jpterm would send arrows, by the rule above. In a box where one types, Up often means the prompt before this one and not a line up, so there the wheel may change what is typed. This was not tried. Suggested: send nothing to a program that has asked for the mouse, until that is tried.

*Ted's answers:* 1: five, the same as on the main screen. 2: yes, `ESC [?1007l` and `h`, on at the start. 3: a program that asked for the mouse gets nothing from the wheel for now; what Claude Code and Grok do with arrows and Page Up is to be tried first ("Later, if needed").

*What was done*

- `wheel_keys` in `jpterm.j10`, and two numbers in `Screen`, for `?1007` and for a mouse mode (9, 1000 to 1003). No new system call.
- 16 states against the exact bytes, 11 of them also against xterm with `alternateScroll` on. In the other five jpterm differs on purpose or xterm starts otherwise.
- `less.keys` and `vi.keys` turn the wheel, and every pixel is compared.

*Found first: a test that failed once on Ubuntu* (vi, place 13, junk build). The test was wrong, not jpterm. Without a window the recording of vi is cut at each look after 200 ms of silence. At `:syntax on` vim reads its syntax files; when the disk takes longer than that, the recording ends before the colours, and the window, which has them, is compared with a picture without. The first cell vim colours is the pixel in the message.

| 25 runs, junk build, the file made to take 400 ms and the window compared 0.2 s later | Failed |
| --- | --- |
| The test as it was | 25, each with Ubuntu's message |
| With the fix | 0 |

As it comes it failed in 0 of 50 runs here before the fix, and in 0 of 50 after it. Now the recording waits for the colour itself (`comes` in a file of keys).

*What part 8 reads before it is set:* one thing, and not the cause. `screen_start` read `kept` before anything had set it, which is 0 in `buffers` and so did no harm in jpterm; a `Screen` in other memory would have crashed. It sets all its fields now, the test drivers start with junk in the screen and the ring, and a broken copy holds it. jpterm with junk in all its buffers at the start passed the window tests, and valgrind found nothing on the stack.

*Part 9 (wrapping again at another size): done (Dec 24, 2026). The paper comes first, and Ted's answers and what was done after it.*

*What Ted asked for.* When the window gets narrower or wider, long lines on the screen and in the saved lines flow to the new width, as in tmux and most modern terminals.

*What jpterm does now.* A line is cut at the new edge. What is cut off the screen is gone, also when the window is made wide again; a saved line is kept whole, but shown cut. A selection goes at any new size.

*What the others do* (xterm 414, tmux 3.8, xfce4-terminal with VTE 0.84, kitty 0.48; the same text at 40, 30, 55 and 40 columns, in an Xvfb)

| | xterm | tmux | VTE | kitty |
| --- | --- | --- | --- | --- |
| Long lines on the screen | Cut, and there again when wider | Wrapped again | Wrapped again | Wrapped again |
| A line that just fills its row | Stays one line | The same | The same | The same |
| A wide character that does not fit | (not wrapped) | Goes to the next row | The same | The same |
| A bar of colour up to the edge, narrower | Cut | The colour goes, after the text | Goes on in the next row | Cut after the text |
| The other screen | Cut | not tried | Cut | Cut |
| The main screen, after a new size on the other | Cut | not tried | Wrapped again | Wrapped again |
| A selection | not tried | Goes | Stays on its text | Goes |
| Scrolled back | not tried | not tried | About the same text in view | Moves by some lines |

*The line one is typing on is the hard part.* bash and fish were tried with a command that takes two rows and output above it. After a new size they go up as many rows as the command had **before**, and draw it again from there: bash at once, fish at the next key. When the terminal has wrapped that line again, it has another number of rows, and they start in the wrong place.

| The command after a new size | bash | fish, after a key |
| --- | --- | --- |
| xterm, which wraps nothing | Right | Right |
| VTE | Narrower: a piece of the old prompt stays, one more each time. Wider: **the line of output above is wiped out** | The same, both |
| tmux | The same, both | not tried |
| kitty, without its additions to the shell | The same, both | Right |

fish marks its prompt for the terminal (`OSC 133`), and kitty leaves a marked prompt as it is. bash sends no marks by itself.

*What jpterm would do*

- **On the screen** every line is wrapped again at once, but for the one the cursor is in, which is treated as now (question 1).
- **Saved lines are not touched.** They stay as they were written, and are cut into rows when they are shown (question 2). A line is all the rows that are marked as going on, and that mark is there since part 8.
- **A line that is partly saved** and partly on the screen comes back from the ring to be wrapped with the rest, up to 1,000 rows of it.
- **Fewer or more rows than before:** as in part 8. Rows go off the top only when the cursor would be below the window; saved ones come back when there is room.
- **The other screen** is cut, as in the others. The main one behind it is wrapped at the same time.
- **A selection** stays on its text. Saved lines keep their numbers, so its ends there do not move at all; ends on the screen are moved with their characters. It goes only when some of it is cut off, in the cursor's line.
- **Scrolled back,** the first character in view stays in the first row. So `top` becomes a line and a place in it.
- **The count in the corner** is of rows at the new width. It is counted once for a new size, from the number of cells in front of each line, and then goes up and down with what is written. Lines with wide characters are looked at whole, as such a character may leave a place empty.
- **The mouse** finds its line through a list of what is in each row of the window, made when it is drawn: 300 rows at most, 5 KB.

*The cost.* Tried in C with part 8's format, 32 MB of saved lines from 80 columns; the best of three runs.

| 32 MB of | Lines | All wrapped at once, to 60 (ms) | Only counted (ms) |
| --- | --- | --- | --- |
| JP10 and C source | 690,000 | 38 | 2.0 |
| The docs | 582,000 | 56 | 1.9 |
| `git log -p --color` | 753,000 | 24 | 1.8 |
| Lines of 300 characters | 404,000 | 53 | 1.3 |
| A colour for every cell | 38,000 | 17 | 0.2 |

The others, for one new size with 10 MB of text in them (the processor's time, the mean of ten): tmux 71 ms, kitty about 130, VTE and xterm none that shows.

| | Part 8 | Expected |
| --- | --- | --- |
| 10 MB of text, colour, jumps (ms) | 99, 133, 96 | The same: nothing is done for each character or line |
| Memory, before anything has scrolled (KB) | 316 | about 5 more |
| Memory after 10 MB, and when full (KB) | 11,516 and 33,176 | The same, and 5 |
| A new size, 32 MB full, at the bottom | not measured | under 1 ms, as only the screen is wrapped |
| The same, scrolled back | not measured | 2 to 5 ms, for the count |
| A picture while scrolled back | not measured | a little more; to be measured |
| A minute of nothing: times awake | 0 | 0 |

*The files:* `jpscreen` about 250 lines more (the screen, the cursor, the ends of a selection), `jpterm` 200 (rows of the window, scrolling, the count), `jpselect` 50. `linering` and `jpline` stay as they are, or nearly. Parts 7 and 8 came to twice their paper, so this may too. **System calls:** no new one.

*The tests,* in section 34, in the three builds, with broken copies

| What | How |
| --- | --- |
| The rows | Random text, colours and wide characters at random sizes, with the cursor on an empty line: every row against `tmux capture-pane`; and against a model in C, which also has the cursor's line |
| Nothing is lost | Narrower and wider many times, with room in the ring: every line that is not the cursor's is what it was |
| bash and fish | A command of several rows, output above it, four sizes, a key after each: the text in the window against xterm's. fish only where it is installed |
| Selection, view, count | At each size the text selected is the same, the first character in view too, and the count is what the model says |
| The other screen, and a size while on it | As in the table above |
| No memory | At the new size: all stays as it is |
| Cost | The numbers above, in `bench/jpterm/` |

*It will not do:* read `OSC 133`, or wrap by words.

*The questions, each with the answer suggested*

1. **The line the cursor is in.** Suggested: leave it as it is now, not wrapped, so bash and fish draw it right and never wipe out output. The price: with a program that does not draw its line again, that one line is cut when the window gets narrower, and what is cut is lost, as now. In fish it looks cut until the next key. The other way is as VTE and tmux: always wrapped, with the mess above.
2. **Saved lines: when shown, or all at once.** Suggested: when shown. All at once is simpler, and as tmux does it, but costs up to about 60 ms for every step while the window's edge is dragged, and takes more memory when narrower, so with a full ring each time some of the oldest lines would go for good.
3. **Scrolled back: what stays in place.** Suggested: the first character in view stays in the first row, so what one reads from is still there.
4. **A selection.** Suggested: it stays on its text, as in VTE. tmux and kitty drop it.
5. **A bar of colour up to the edge.** Suggested: empty coloured cells at a line's end are cut and never wrapped. So a bar stays one row high; VTE makes it two.

*Ted's answers (Dec 24, 2026):* all five as suggested.

*What was done*

- `jpscreen` has two halves of it. `screen_down`, `screen_up`, `screen_row_of`, `screen_along` and `screen_show` cut the lines in the ring into rows of any width, from a "spot": a line's number and a cell of it. `wrap` makes the screen's rows anew at another size, and moves spots with their characters: the cursors, both ends of what is marked, where the button went down, and the first in view.
- `jpterm` draws, scrolls, counts and finds the mouse by spots. `jpselect` has less in it than before, as a place in a line no longer depends on the window's width.
- Measured (`bench/jpterm/RESULTS.md`): speed and memory as in part 8. Another width costs 0.2 to 0.5 ms at the bottom. Scrolled back to the oldest of 32 MB it is 10.5 ms, where the paper had 2 to 5: the 2 ms tried in C went straight through the memory, and jpterm asks the ring for each line.
- One line of 1 MB took 15.6 ms for each notch of the wheel, as its start was looked for each time. The start is remembered now: 0.6 ms.
- `jpscreen` got about 1,200 lines more, `jpterm` 270, `jpline` 40, and `jpselect` 45 fewer, with 500 for all on paper: three times as many.

*Found by the tests*

- A mark that ended on the cell a wide character had left empty took one character too many at another width (2 of 450 random ones). Now 0 of 2,400.
- tmux 3.8 breaks lines with wide characters at other places when they are wrapped a second time, so wide ones are compared with the model (`tests/tools/wrapagree.c`), and plain ones with tmux.
- In the picture for `sizes`, no row began in the middle of a line, so a broken copy went by; now it does.
- As in part 8, when the count in the corner covers the right half of a wide character, half its box is seen beside it.

- With less and less memory a new size either wraps all, or leaves all as it was, and gives back what it took (65 limits).

*Known differences from the others:* the cursor's line is cut (xterm keeps what it cuts, and shows it when wider). A new size on the other screen drops what is marked there when it is narrower.


*Found since, for part 2:* every glyph in the two BDF files (font-misc-misc 1.1.3) is exactly 9 by 18, so the tool can refuse anything else; only the glyphs used need to be in the repo, about 340 KB instead of 970. Xvfb's own visual is TrueColor. Writing to a server that has gone raises SIGPIPE, which would end the program: so requests go out with `sendto` and `MSG_NOSIGNAL`, a fourth new system call, and a dead server comes back as -EPIPE (Ted).

"Looked up" means tried or read on this computer; "expected" means not tried yet.

*Ted's answers (Dec 22, 2026): all as suggested*

1. The name is `jpterm`: `apps/jpterm/`, `docs/jpterm.md`.
2. `socket`, `connect` and `uname`, and later `sendto`, go into `lib/syscalls.j10`. A program with a function of its own of one of these names has to rename it: for the notes of the version after 1.3.
3. `TERM` is `xterm-256color`.
4. The font is X's `9x18` and `9x18B`.
5. `ChangeGC` and `GetModifierMapping` are used too.
6. A table of widths; a wide character is an empty box two columns wide.
7. On resize lines are cut or padded, not wrapped again. tmux wraps them, so the normal screen is compared only after the program has drawn afresh.
8. No scrolling back in this stage; the screen model leaves room for it.

*1. X11 requests and events*

| Request | For |
| --- | --- |
| Connection setup | Screen, root, visual, depth, ids, order of bits and bytes, longest request |
| CreateWindow, MapWindow | The window |
| CreateGC, ChangeGC | Foreground and background |
| PolyFillRectangle | Empty areas and the cursor |
| PutImage | Text |
| InternAtom, ChangeProperty | The title, WM_PROTOCOLS, WM_DELETE_WINDOW |
| GetKeyboardMapping, GetModifierMapping | Keys |

`GetImage` is used by the tests only.

**Events:** Expose, KeyPress, ConfigureNotify, ClientMessage, FocusIn, FocusOut. **MappingNotify** comes without being asked for, when the keyboard layout changes: the keys are read again. Any other event is passed over. An error is kept, with the request it belongs to.

**Text as one-bit pictures.** PutImage can send one bit per pixel, and the server fills in the GC's two colours. A row of 80 characters is about 1.7 KB that way, and 52 KB with four bytes per pixel. It also stays far below the limit of 262,140 bytes per request that holds without the BIG-REQUESTS extension. One request goes out for each run of characters of one colour.

**Colours** need a TrueColor visual, whose masks give the pixel. On any other screen it says so and ends.

**No deadlock:** the socket never blocks. `poll` watches it for reading always, and for writing only while something is waiting to go.

*2. Finding the server*

- `DISPLAY` is `:N` or `:N.S`, or `unix:N`. The socket is `/tmp/.X11-unix/XN`. A name of another computer (`host:0`, as `ssh -X` gives) is refused with a message that says so: that needs TCP, which is not in this stage.
- The cookie comes from `$XAUTHORITY`, else `~/.Xauthority`: records of family, address, display number, name and data, with two-byte lengths, high byte first. The one taken is `MIT-MAGIC-COOKIE-1` with this display's number (or none), for this computer's name or for any. A file cut short ends the search and is never read past its end.
- **With no cookie it still tries,** with empty authorisation, since a server may let the user in without one. If refused, it prints the server's own reason and which file it looked in, and ends with status 1.
- No `DISPLAY`, no socket, or a refusal: one line on standard error each, before any shell is started.

*3. The font*

| Font | Bold | Box drawing | Licence |
| --- | --- | --- | --- |
| **X `9x18`, `9x18B`** | yes | all 128 | "Public domain font. Share and enjoy." |
| X `10x20` | no | all 128 | the same |
| X `8x13`, `8x13B` | yes | all 128 | the same |

Looked up in the files installed here. 80 by 24 is 720 by 432 pixels. The bold has 15 of the 128 box characters, so those come from the regular one.

**Stored** in `jpfont.j10` as an array in `data`: 18 numbers of 16 bits for each glyph, and a table of ranges for finding one. Taken: Latin, Greek, Cyrillic, punctuation, arrows, maths, box drawing, blocks and braille: 1,387 regular and 533 bold glyphs, about 70 KB. Tried with 4,766 made-up glyphs: jp10 builds that in 0.06 s, so size is no problem.

A small JP10 tool turns the BDF files into it. The BDF files are kept in the repo with their public domain line. A character that is not in the font is an empty box.

*4. Keys*

Keysym from the keycode's row in the mapping: Shift takes the second column, Caps Lock only for letters, Num Lock only for the number pad, AltGr the third level.

| Key | Bytes |
| --- | --- |
| A character | UTF-8 |
| Ctrl with `@ A-Z [ \ ] ^ _` or space | 0 to 31; Ctrl+? is 127 |
| Alt with a key | ESC, then the key's bytes |
| Enter, Tab, Shift+Tab, Escape, Backspace | 13, 9, `ESC [ Z`, 27, 127 |
| Arrows, Home, End | `ESC [ A`, or `ESC O A` in application mode |
| Insert, Delete, Page Up, Page Down | `ESC [ 2 ~`, `3 ~`, `5 ~`, `6 ~` |
| F1 to F4, F5 to F12 | `ESC O P` to `S`, `ESC [ 15 ~` to `24 ~` |
| Those with Shift, Alt or Ctrl | xterm's form, such as `ESC [ 1 ; 5 C` |

**No input methods leaves out** dead keys (´ then e), the Compose key, and typing Chinese, Japanese or Korean. AltGr characters work.

*5. Escape codes*

**TERM is `xterm-256color`:** it is known on nearly every computer reached by `ssh`, and has the other screen, 256 colours and the keys above. `linux` has no other screen in terminfo; `vt220` has no colours; `tmux-256color` is missing on older systems. The price: some programs then ask xterm questions, so those must be answered or passed over cleanly.

| Kind | Codes |
| --- | --- |
| All `lib/term` sends | `CSI ?1049h/l`, `H` with and without numbers, `2J`, `m`, `?25h/l` |
| Control | BEL (nothing), BS, TAB, LF, VT, FF, CR, SO, SI |
| Cursor | `A B C D E F G H d f`, `ESC 7 8`, `CSI s u` |
| Erase, insert, delete | `J K X @ P L M`; erased cells take the background colour |
| Scroll | `r S T`, `ESC D E M` |
| Repeat, tabs | `b`; `ESC H`, `CSI g I Z` |
| Styles | bold, dim, italic (drawn as underlined), underline, blink (drawn steady), reverse, hidden, struck out; 16, 256 and 24-bit colours |
| Modes | `4`, `?1 ?6 ?7 ?25 ?47 ?1047 ?1048 ?1049`, `ESC = >` |
| Character sets | `ESC ( 0`, `ESC ( B`, and `)`: the line drawing set |
| Answers | `CSI c` (a VT100 with extras), `5n`, `6n` |
| Whole | `ESC c`, `CSI ! p`, `ESC # 8`; `OSC 0` and `2` set the title |

**Read to their end and dropped:** every other CSI, OSC, DCS, APC and PM, however long. That covers the mouse, bracketed paste, `OSC 52` (which writes the clipboard) and colour questions. The title can never be read back, so no program can have text typed for it.

**It does not do** sixel or other pictures, the mouse, blinking, double-size lines, 132 columns, right-to-left text or combining accents (dropped).

This list is from terminfo and from what I know of these programs. I haven't recorded bash, less and vi sending it: that is the first job of part 3, and whatever is missing is added then.

*6. The pseudo-terminal*

1. Open `/dev/ptmx` (`O_RDWR`, `O_NOCTTY`, closed at exec); `TIOCSPTLCK` with 0; `TIOCGPTN` for the number; `TIOCSWINSZ`.
2. `fork`. The child: `setsid`; opens `/dev/pts/N`; `TIOCSCTTY`; `dup2` onto 0, 1 and 2; signals back to their defaults; `execve`.
3. Runs `$SHELL`, else `/bin/sh`; or a command given after the name.
4. Each ConfigureNotify with a new number of rows or columns sends `TIOCSWINSZ`; the kernel then signals the program.
5. Reading gives `EIO` when the last program there has ended: then `wait4`, the window closes, and it ends with the shell's status. Closing the window closes `/dev/ptmx`, and the kernel sends HUP to what runs there.

**The process library doesn't fit here.** Its three functions give the child this program's own files, pipes or `/dev/null`, never a terminal of its own, and its way of starting a program is private. So this has its own child, about 60 lines.

The environment is no problem: this is a program, not a library, so `start` has `argv`, and the environment lies right after it. `TERM` is replaced; `LINES` and `COLUMNS` are left out.

*7. The referee: tmux*

The same bytes go to both. tmux runs on a socket of its own, with no settings file, 80 by 24 and other sizes.

- **Characters and colours:** `capture-pane -p -e -N`. Tried: it gives colours, styles, and coloured empty cells to the end of the line. A checker in C, `tests/tools/panesame.c`, turns that and the terminal's dump into cells and compares each one: character, both colours, styles.
- **Cursor and modes:** `display-message -p` with `cursor_x`, `cursor_y`, `cursor_flag`, `alternate_on`, the scroll region, and the insert, wrap, origin and keypad flags. Tried: with the last column just written, tmux gives column 80, so that state is compared too.
- **Known differences** go in one file, each with its reason, and a difference that never happens fails the test. Expected: resizing, combining accents, italics, and codes only tmux knows.
- **Random sequences:** the generator uses the list in 5, and junk that both must drop. A failing one is made shorter by itself until it is a few bytes.
- tmux 3.8 is here; Ubuntu 24.04 has an older one. Without tmux these are skipped by name.

*The files*

| File | What | Lines, about |
| --- | --- | --- |
| `xconn.j10` | Socket, cookie, setup, requests out, events in, errors | 700 |
| `xkeys.j10` | Keycode and modifiers to keysym, to bytes | 350 |
| `xwin.j10` | Window, rectangles, text, title, closing | 400 |
| `jpfont.j10` | The glyphs, written by the tool | 2,000, made |
| `bdffont.j10` | The tool | 200 |
| `xdemo.j10` | Part 2's demo | 150 |
| `jpscreen.j10` | The screen model; knows no window | 1,100 |
| `jpshow.j10` | Bytes in, dump of the screen out | 150 |
| `jppty.j10` | The pseudo-terminal | 200 |
| `jpterm.j10` | The loop, what to redraw, `start` | 400 |

The libraries know only what is above them in this order, so `jpscreen` and `xkeys` are tested without a window. No C library anywhere: a test looks for `libc` in the finished program.

**A cell** is 16 bytes: character, foreground, background, styles. Each row has a mark for "changed".

**The loop:** `poll` on the X socket and the terminal. It reads up to 64 KB from the program, looks at the keys, and draws at most 60 times a second, only the changed rows. Keys are looked at every round, so Ctrl+C gets through while a program prints forever. With nothing to do it sleeps in `poll` with no time limit, as the cursor doesn't blink.

*The parts and their tests*

| Part | Tests |
| --- | --- |
| 2. Window library | Xvfb of its own. Pixels read back and compared with the font. Keys by xdotool. Made to fail: no `DISPLAY`, no server, wrong cookie, no cookie, a cookie file cut short, the server ending at start and in the middle, a server that answers in small pieces (a small C program as the server) |
| 3. Screen model | Every code by hand against tmux; recordings; random sequences and junk; the same bytes cut at every place give the same screen; the three builds; nothing written outside the screen (guard pages) |
| 4. Terminal | The shell's `stty size` after a resize; only changed rows sent, counted; the window against the dump, pixel by pixel; no child, file or memory left |
| 5. Real programs | bash, menu and the other `term` programs, less, vi, a large cat, Ctrl+C on a program that prints forever, closing while one runs. Measured beside xterm in the same Xvfb |
| 6. Docs | Every example built; GTK, SDL and this one: what each is for |

Each part has its own broken copies and its line in `make sabotage`.

**Suggested targets, for you to change:** `cat` of 10 MB in under a second; no processor time at all in a minute idle; under 10 MB of memory.

*What may go wrong*

- **vi asks more questions than expected** as `xterm-256color`. Then the answer is added, or TERM changes.
- **tmux is right only in its own way.** Where it differs from xterm, I say so and you decide.
- **The language:** no change is needed that I can see. Expected to be awkward and counted: many byte offsets in requests, and `else if` in the parser of codes, where a table does most of it.

**Version 1.0 (after stage 8).** `jp10 --version` printed `JP10 1.0`, and the commit is tagged `v1.0`. **1.0.1** fixes what running the GitHub copy on Ubuntu 24.04 with gcc 13 found, and the editor's look (chapters 7, 9 and 10); `jp10 --version` prints `JP10 1.0.1`, tagged `v1.0.1`. JP10 is under the MIT license (`LICENSE`). From here on, nothing already written may break: every program and library that builds with 1.0 builds and runs the same with every later version. A change that would break one is not made; a new form comes beside the old one instead. The tests are what holds this: a program that passes today must pass in every later version. **1.1** (Dec 21, 2026) adds to the language and the libraries, and has jp10 learn; `jp10 --version` prints `JP10 1.1`, tagged `v1.1`. Its notes are "Notes for version 1.1". **1.1.1** (Dec 21, 2026) fixes what running 1.1 with gcc 13 found; `jp10 --version` prints `JP10 1.1.1`, tagged `v1.1.1`. Its notes are "Notes for version 1.1.1". **1.2** adds SDL and `return f(x)`; `jp10 --version` prints `JP10 1.2`. Its notes are "Notes for version 1.2". **1.3** (Dec 22, 2026) adds GTK and the library `process`, tagged `v1.3`. **1.4** (Dec 24, 2026) adds jpterm, tagged `v1.4`. **2.0** (Dec 28, 2026) is the current version, tagged `v2.0`: `jp10` is written in JP10, and system calls are written with `ask`. Each has its notes too. What is said here of 1.0, that nothing already written may break, was the promise of 1.x; from 2.0 on it is the one in chapter 2.

**Stage 1 limits.** Constants are plain decimal numbers, with an optional minus sign, checked against the type of the parameter they go into. Hex numbers and character constants such as `'\n'` come in stage 2. Registers are not checked against contracts until stage 3: in stage 1 every argument is a constant or an address, so the order of the loads cannot overwrite anything.

**Stage 4 limits.** A place has at most one variable index, and at most one pointer loaded from memory (chapter 4, settled). Still refused as not supported yet, naming their stage: `use`, `print`, `strings`, division, decimals, heap guard mode and C calls.

**Stage 5 limits.** `use term`, `use arena` and `use heap` are not supported yet: stage 7. So are `use ncurses` (stage 9 then; now dropped), `use sdl2` (stage 10) and `use gtk3` (stage 11), and a `c` line in a library (stage 8). Several source files and the shared declarations file have no syntax yet.

**Stage 3 limits.** Functions take and return numbers only; pointers, and so `reads` on your own functions, come in stage 4. Still refused as not supported yet, naming their stage: pointers, arrays, structs, `buffers`, `stack`, `lea`, `as`, `asm` blocks, program arguments, `--check`, division, `use`, `print` and decimals.

**Stage 2 limits** (replaced in stage 3).

- Until stage 3 adds the full destroyed-register check, a line that destroys a register the function names in `regs` is refused, unless the line is storing its own result there. That covers `r11` and the `via` register, `rcx` for a variable shift, and a system call that returns: `rcx`, `r11`, `rax` (its result, which stage 2 cannot keep) and the argument registers it loads. The message says that stage 3 will allow the safe cases.
- Reading a register before it has a value is left to the stage 3 check.
- The last top-level line of `start` must still call something declared `returns never`; a loop at the end does not count. Stage 3 replaces this rule.
- Still refused as not supported yet: functions other than `start`, results from calls, variables as call arguments, two names for one register, `preserve` and `restore`, pointers, arrays, structs, `buffers`, `stack`, `lea`, `as`, `asm` blocks, `--check`, division and decimals.

**Stage 7: several files.** A program split over several files is the program and its own libraries, found by `use` in the program's folder (chapter 5). A shared declarations file is a library with public entries and no code. A single file always stays enough for a whole program.

**Stage 7 limits.** Still refused as not supported yet, naming their stage: decimals (8), a `c` line in a library and C calls (8), `use ncurses` (9 then; now dropped), `use sdl2` (10) and `use gtk3` (11). Structs in `data` with starting values wait until a program needs them.

Basic syntax colours and F7 can come as early as stage 1. The full editor waits until stage 6, because the syntax will still be changing.

**Main risks**

- **It grows into a weaker C.** The core rule is the defence: any feature that needs a hidden register stays out.
- **The kit becomes the hobby.** Stage 5 is a tool to use, not a demo.
- **The syntax is fixed too early.** Stage 0 costs an evening; changing it after stage 6 costs a rewrite.

## 12. Sample program: cat

This is the reference for how the language should read. A hand translation to GAS copied a large binary and a long pipe exactly.

```
#########################
##  cat: copy a file   ##
#########################
program cat

const   BUFSIZE = 65536
buffers buf : u8[BUFSIZE]

functions
    copy(rbx fd: i32)
        returns rax i64
        changes rcx, rdx, rsi, rdi, r11, r12, r13
        changes buf
        asks    read, write

    start(r14 argc: i64, r15 argv: **u8)

code
function copy {
    regs  r12 left : i64
          r13 at   : *u8
          rax sent : i64

    loop {
        mov ask read(fd, buf, BUFSIZE), left
        cmp 0, left
        jg { return left }         # got data: skip the return
        lea buf, at
        loop {
            mov ask write(1, at, left), sent
            cmp 0, sent
            jge { return sent }    # no error: skip the return
            add sent, at
            sub sent, left
        } jg                       # more to write: go back
    }
}

function start {
    regs  rbx fd     : i32
          rax result : i64

    mov 0, fd                      # standard input
    cmp 2, argc
    jl {                           # no file named: skip the open
        mov ask open(argv[1], O_RDONLY), fd
        cmp 0, fd
        jge {                      # opened: skip the error
            mov ask write(2, "cat: cannot open file\n"), _
            call exit(1)
        }
    }
    mov copy(fd), result
    cmp 0, result
    jge { call exit(1) }           # no error: skip this exit
    call exit(0)
}
```

## 13. Sample program: wc

This is the stage 5 target. A hand translation to GAS gave the same counts as the system’s `wc` on all 989 source and text files it was tried on.

```
###############################################
##  wc: count lines, words and bytes in a file
###############################################
program wc
use print

const   BUFSIZE = 65536
data    lines  : i64 = 0
        words  : i64 = 0
        bytes  : i64 = 0
        inside : i32 = 0               # 1 while inside a word
buffers buf    : u8[BUFSIZE]

functions
    count(rsi at: reads *u8, rcx left: i64)  # left must be above 0
        changes rax, rcx, rsi
        changes lines, words, inside

    start(r14 argc: i64, r15 argv: **u8)

code
function count {
    regs  rax c : i32

    loop {
        mov at[0], c
        cmp '\n', c
        jne { add 1, lines }           # not a new line: skip
        if c = ' ' || (c >= 9 && c <= 13) {
            mov 0, inside
        } else {
            cmp 0, inside
            jne {                      # already in a word: skip
                mov 1, inside
                add 1, words
            }
        }
        add 1, at
        sub 1, left
    } jne                              # more bytes: go back
}

function start {
    regs  rbx fd  : i32
          r12 got : i64

    mov 0, fd                          # standard input
    cmp 2, argc
    jl {                               # no file named: skip the open
        mov ask open(argv[1], O_RDONLY), fd
        cmp 0, fd
        jge {                          # opened: skip the error
            call eprint("wc: cannot open ", argv[1], "\n")
            call exit(1)
        }
    }
    loop {
        mov ask read(fd, buf, BUFSIZE), got
        cmp 0, got
        jle break                      # end of file, or an error
        add got, bytes
        call count(buf, got)
    }
    cmp 0, got
    jge { call exit(1) }               # no error: skip this exit
    mov print(width(lines, 7), " ", width(words, 7), " ", width(bytes, 7), "\n"), got
    cmp 0, got
    jge { call exit(1) }               # no error: skip this exit
    call exit(0)
}
```

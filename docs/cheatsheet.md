# JP10 cheat sheet

*For `main` (2.1-dev). It says where 2.0.2 differs.*

JP10 is source first: `mov from, to`. A jump at the top of a block **skips** it. A pointer of 0 means something failed; so does a negative number, except from `str_compare`.

## A file, top to bottom

Sections come in this order, each once. Leave out the ones you don't need.

```
program tool                         # always the first line
use print                            # libraries, one to a line

const   SIZE  = 4096                 # a number, takes no space
struct  Item { id: u32, flags: u32 }
data    total : i64 = 0              # needs a starting value
buffers buf   : u8[SIZE]             # starts as zeros
text    usage = "usage: tool FILE\n" # read only

functions                            # every function, declared once
    start(r14 argc: i64, r15 argv: **u8)

code
function start {
    regs  r12 n : i64                # name every register you use
    ...
    call exit(0)
}
```

## Types

| Kind | Write |
| --- | --- |
| Signed | `i8` `i16` `i32` `i64` |
| Unsigned | `u8` `u16` `u32` `u64` |
| Pointer | `*u8`, `*Item`, `reads *u8` if it is only read through |
| Array | `u8[64]`, and `*u8[4]` is four pointers |

## Value or address

| Write | Get |
| --- | --- |
| `mov total, x` | The value in `total` |
| `lea total, p` | The address of `total` |
| `mov p[0], x` | The value `p` points to |
| `mov p.flags, x` | A field of what `p` points to |
| `mov buf[i], x` | Item `i`, counted in items |
| `add 8, p` | Moves `p` by 8 bytes |

## Instructions

<!-- from jp10 instructions: instructions.  sh self/words.sh writes it. -->
- `inc` `dec` `neg` `not`
- `mov` `add` `sub` `and` `or` `xor`
- `cmp` `test`
- `shl` `shr` (unsigned) `sar` (signed) `rol` `ror`
- `imul` `fit` `lea` `div` (unsigned) `idiv` (signed)
- `addsd` `addss` `subsd` `subss` `mulsd` `mulss` `divsd` `divss` `sqrtsd` `sqrtss` `ucomisd` `ucomiss`
- `cvtsi2sd` `cvtsi2ss` `cvtss2sd` `cvtsd2ss`
<!-- end -->

```
idiv 5, total -> answer, left_over   # signed; div for unsigned
idiv 5, total -> _, left_over        # remainder only
fit big, small                       # large into small, if it fits
je { call exit(1) }                  # it fit: skip
```

The two answers of a division go to two different places.

`je { trap }` instead says that it always fits: `trap` stops the program there (`SIGILL`, status 132) if it does not.

## Decimals

`f64` and `f32`, in `xmm0`-`xmm15`. `xmm15` is their scratch register.

```
mov 2.5, x                       # a decimal always has a point
cvtsi2sd i, n                    # whole number to decimal
addsd x, n                       # n = n + x; also subsd mulsd divsd
sqrtsd n, n
mulsd -1.0, x                    # change the sign
addsd x, mean                    # mean is in memory: through xmm15
cvtsd2ss x, f                    # f64 to f32, rounded
ucomisd 1.0, x                   # compare x with 1.0
jae { call print("below\n") }    # x is 1.0 or above: skip
fit x, whole                     # drops the fraction, if it fits
jne { call print(whole, "\n") }  # did not fit: skip
```

After `ucomisd`: `ja` `jae` always. Not a number makes neither jump, so the block runs. `jp` jumps when one is not a number; `jb` `jbe` `je` `jne` only inside `jp { }`:

```
jp {                             # not a number: skip
    jne { call print("one\n") }  # not 1.0: skip
}
```

## Jumps

Read `cmp 0, n` then `jg` as "jump if **n** is greater than 0".

<!-- from jp10 instructions: jumps.  sh self/words.sh writes it. -->
| After `cmp a, b` | Signed | Unsigned, pointers |
| --- | --- | --- |
| b equal to a | `je` | `je` |
| b not equal to a | `jne` | `jne` |
| b less than a | `jl` | `jb` |
| b less than or equal to a | `jle` | `jbe` |
| b greater than a | `jg` | `ja` |
| b greater than or equal to a | `jge` | `jae` |
<!-- end -->

After `test`: `jz` `jnz`. After a signed `add`, `sub`, `neg`, `inc`, `dec` or `imul`, and nothing else: `jo` `jno` (overflow). Not after an `imul` on an `i8`.

| Write | Does |
| --- | --- |
| `jge { ... }` | Skips the block when true |
| `jge { ... } else { ... }` | Goes to `else` when true |
| `loop { ... }` | Repeats until `break` |
| `loop { ... } jne` | Goes back when true |
| `je loop { ... } jne` | May skip it all, then repeats |
| `je break`, `jg continue` | Leaves, or starts the next round |
| `loop outer { ... }`, `je break outer` | Leaves a named loop |
| `if a = 1 && b < 2 { ... }` | Runs when **true**: the opposite of a jump. One test or more |
| `if a = 1 { ... } else if a = 2 { ... } else { ... }` | Runs the first whose test is true, or the last |

**The check you will write most:**

```
cmp 0, n
jge { call exit(1) }                 # no error: skip the exit
```

## Functions

```
functions
    add_tax(rdi price: i64)
        returns rax result: i64      # named: fill it, then a bare return
        uses    rate                 # variables it reads
        changes rdi, sales           # registers and variables it changes
```

```
mov add_tax(100), total              # keep the result
call add_tax(100)                    # throw it away
if add_tax(100) > 900 { ... }        # only test it; on one side of a test
preserve rcx, rdx { ... }            # put back at every way out
```

- A result with no name needs `return VALUE`, or `return f(x)` to pass on a call's result.
- What each kind of call destroys is in the reference: [what a call destroys](reference.md#what-a-call-destroys). `rbx`, `rbp` and `r12`-`r15` are safe across `print`, `ask` and C; across a JP10 function, when it does not list them.
- `r11` is the scratch register for memory to memory, so a function that uses it lists it in `changes`.
- Lists of registers may use ranges: `changes rax, r8-r11, xmm0-xmm3`.

## Asking the kernel

```
mov ask open(path, O_RDONLY), fd     # keep the result
if ask close(fd) < 0 { ... }         # only test it
mov ask close(fd), _                 # drop it on purpose
ask close(fd)                        # drop it, with a warning
mov ask creat(path, info.mode as i32), fd
```

- The mode of `creat`, `mkdir`, `fchmod` and `openat` is an `i32`; the `mode` of a `FileInfo` is a `u32`, so it goes in with `as i32`.
- `creat` empties an old file at once. To save over one, use `file_replace`, which never loses the old one.
- The function lists what it asks for, after `changes`: `asks    open, close`. What JP10's own libraries ask for is not listed, nor `exit`.
- To end the program, `call exit(0)`. `jp10 upgrade FILE` writes `ask` into an older file.

## Printing and text

```
call print("n is ", n, "\n")         # any mix, one write
call eprint("no such file\n")        # standard error
call print(width(n, 8), hex(n), char(c))
call print_text("*")                 # adds to the line, no write yet
```

Decimals print with the fewest digits that read back the same, or with `places`:

```
call print(x, " ", places(n, 3), "\n")
```

| `use strings` | Gives |
| --- | --- |
| `str_length(s)` | Length |
| `str_compare(a, b)` | -1, 0 or 1 |
| `str_copy(from, to, size)` | Bytes copied, -1 if cut short |
| `str_find(s, c)` | Position from 0, or -1 |
| `str_to_i64(s, out)`, `str_to_u64(s, out)` | 0 worked, -1 not a number, -2 too big |
| `str_to_f64(s, out)` | The same, for a decimal |
| `bytes_equal(a, b, n)` | 1 if the first `n` bytes are the same |

## Libraries, memory and the screen

| Write | Means |
| --- | --- |
| `use tally` | `tally.j10` in the program's folder, or a library that comes with JP10 |
| `library tally` | The first line of a library |
| `public` before a function or an entry | A program may use it; it joins the program's names |
| `names : reads *u8[2] = { "a", b }` | An array in `data` with starting values |
| `one : Item = { size = 4, name = "a" }` | A struct in `data`; a field left out is zero, and `{ }` is all zeros |
| `heap_alloc(n)`, `heap_resize(p, n)`, `heap_free(p)` | Pieces that come and go; 0 means no memory |
| `arena_init(a, size)`, `arena_alloc(a, n)`, `arena_free(a)` | Many pieces, given back at once |
| `term_start()` ... `term_key()` ... `term_end()` | A full screen and single keys; `term_end` once, in `start` |
| `print_bytes(p, n)` | `n` bytes into the line, zero bytes too |
| `file_info(path, info)`, `file_read_all(path, out, size)`, `file_write_all(path, p, n)` | `use files` and `use heap`: what a file is; a whole file at once |
| `file_replace(path, p, n)` | Saves a file without ever losing the old one |
| `walk_start(w, root)`, `walk_next(w)`, `walk_end(w)` | Every entry below a folder, one at a time; links not followed |
| `sort_i64(p, n)`, `sort_text(p, n)`, `sort_records(p, n, bytes, keys, nkeys)` | `use sort` and `use heap`: stable; `keys` is pairs of `offsetof` and `SORT_` kind, the first deciding |
| `strbuf_init(b)`, `strbuf_add(b, s)`, `strbuf_free(b)` | `use strbuf` and `use heap`: text that grows; `b.p` is ready to print |
| `hash_bytes(p, n)`, `hash_file(path, limit, out)` | `use hash`, `use files` and `use heap`: XXH64 |
| `mul_high_u64(a, b)`, `mul_high_i64(a, b)` | `use wide`: the high 64 bits of a multiply; `imul` gives the low 64 |
| `count_bits(x)`, `leading_zeros(x)`, `trailing_zeros(x)` | `use bitops`: how many bits of a `u64` are 1, or 0 above or below all the 1s; 64 zeros in 0 |
| `bit_test(x, bit)`, `bit_set(x, bit)`, `bit_clear(x, bit)`, `bit_flip(x, bit)` | `use bitops`: bit 0 to 63 of a `u64`; `bit_test` gives 1 or 0, the others the new value |
| `run_wait(args)`, `run_capture(args, input, length, out, errors)`, `run_forget(args)`, `run_error_text(err)` | `use process`, `use strbuf`, `use files` and `use heap`: another program; `args` ends in 0. Gives its exit status, below 0 if it never started; `run_error_text` says why. `run_exec(args, env)` puts it in this program's place |

## Calling C

```text
use cstd                                 # printf, qsort, strcmp, malloc ...
use cmath                                # sqrt, sin, pow ...
use sdl2                                 # a window, keys, sound: docs/sdl.md
use gtk3                                 # windows, buttons, text: docs/gtk.md
```

```
    return strcmp(x.line, y.line)       # the same number: by the text
```

```
    callback compare(rdi a: reads *u8, rsi b: reads *u8)
```

| Write | Means |
| --- | --- |
| `public c NAME(arg: TYPE, ...) returns TYPE` | In a library: a C function; no registers |
| `link pkg-config NAME`, `link lib m` | What `gcc` links with |
| `callback NAME(rdi a: ..., xmm0 x: ...)` | C may call it; C's registers; keeps `rbx`, `rbp`, `r12`-`r15` |
| a C call | Destroys `rax`, `rcx`, `rdx`, `rsi`, `rdi`, `r8`-`r11`, every `xmm` |
| `jp10 header z zlib.h zlib > z.j10` | Writes a description file |

## Commands

| Command | Does |
| --- | --- |
| `jp10 build FILE` | Makes the program beside the source, and its line map, `NAME.jplmap` |
| `jp10 build --check FILE` | The same, and stops on bad indexes, overflow, shift and rotate counts and division; the heap in guard mode |
| `jp10 run FILE ARGS...` | Builds and runs |
| `jp10 time FILE ARGS...` | Builds, runs, and shows where the time went, line by line; `--all` shows every line |
| `jp10 asm FILE` | Shows the assembly under each line |
| `jp10 check FILE` | Only reports mistakes; FILE may be a library |
| `jp10 notes FILE` | What the program has and does not need: the `3 notes` after a build |
| `jp10 users NAME [FOLDER ...]` | Where a library's public NAME is used |
| `jp10 public LIBRARY` | A library's public declarations |
| `jp10 instructions` | Its instructions, jumps and other words, for programs to read |
| `jp10 learn FILE.c` | C as gcc compiled it, in JP10. In 2.0.2 it is `jp10-seed learn`. `JP10_LEARN_DEBUG=1` before either also shows what was checked |
| `jp10 header NAME HEADER [PKG]` | A description file for a C library |
| `jp10 header --again FILE` | That description file again, for the version installed |
| `jp10 --version` | `JP10 2.0.2` in the newest release, `JP10 2.1-dev` in a build of `main`. Code you have written keeps building; `jp10 upgrade` handles the rare change that affects it |

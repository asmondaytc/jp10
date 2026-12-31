# Getting started with JP10

*For JP10 2.0.2 and for `main` (2.1-dev).*

This page builds eleven programs, each adding a few ideas. It assumes you have seen some assembly language before, but not JP10. It goes with the version of JP10 it comes with (`jp10 --version`); older ones refuse some of it, such as `ask` and a call in a test. What you write here keeps building with later versions; the [reference](reference.md) says what happens when a change does affect it.

The longer programs are not all printed here: the text names their files, such as `tests/cat.j10`. They are in the project's folder and in the source tarball of a release (`jp10-VERSION-source.tar.gz`). The tarball of the program alone (`x86_64-linux`) does not have them, and `make install` does not copy them.

## 1. Hello

First get `jp10`: in the JP10 folder, `make`, then `sudo make install`. Or `make install DIR=$HOME/jp10`, and add that folder to `PATH`. The README says what you need, and what is optional.

Type this into `hello.j10`:

```
program hello

functions
    start()

code
function start {
    mov ask write(1, "Hello World\n"), _
    call exit(0)
}
```

Run it with `jp10 run hello.j10`.

- **`program hello`** is always the first line.
- **`functions`** lists every function in the file. `start` is where a program begins.
- **`code`** holds the functions themselves.
- **`ask`** is how a program asks Linux for something: a system call. `write` is one. The 1 means standard output. It also needs a length, and JP10 fills it in from the string.
- **`mov ask ..., _`** says that you do not want the answer, which is how many bytes were written. A plain `ask write(...)` does the same, with a warning that nothing checks the result. Section 5 does check it.
- **`call exit(0)`** ends the program. `call` is for functions, and `exit` goes with them.
- **`start` must end the program itself.** Leave out `call exit(0)` and you get an error instead of a crash.

Now run `jp10 asm hello.j10`. You see each of your lines with the real assembly under it. Nothing else is in this program.

## 2. Counting

This adds the numbers 1 to 100:

```
program sum

const   LAST = 100
data    total : i64 = 0

functions
    start()

code
function start {
    regs  r12 number : i64

    mov 1, number
    loop {
        add number, total
        inc number
        cmp LAST, number
    } jle                      # 100 or less: go back

    cmp 5050, total
    je { call exit(1) }        # right answer: skip the error
    call exit(0)
}
```

**Everything goes from, to.** `mov 1, number` puts 1 into `number`, and `add number, total` adds `number` to `total`.

**Registers get names.** `regs r12 number : i64` says that `r12` is called `number` here and holds a signed 64-bit number. From then on you write `number`. You never write a size such as `movq`, because the type already says it.

**Compare, then jump.** `cmp LAST, number` compares `number` with `LAST`. Read the jump as being about the second one: `jle` jumps if `number` is less than or equal to 100.

**Indenting.** The braces decide what belongs together, so the translator ignores indenting: tabs, spaces or none. That leaves it free for the reader. Indent the lines inside each pair of braces one step further, and the shape of the program shows at a glance: which lines a loop repeats, and which ones an `if` skips. Tabs or spaces, as you like; nothing is refused for mixing them.

### Where a jump goes

This is the one rule to learn by heart:

- **At the bottom** of a block, the jump goes back to the top. `loop { ... } jle` goes round again while it is true.
- **At the top** of a block, the jump goes past it. `je { call exit(1) }` skips the exit when the two are equal.

So at the top, name the case where you do *not* want the block. The programs here put a comment on each one, such as "right answer: skip the error". It is a good habit.

**`if` is the opposite.** `if` names when its block runs; a jump names when it is skipped. These two do the same thing:

```
    if toolong = 1 {
        mov 0, toolong
    }
```

```
    cmp 1, toolong
    jne {                               # not too long: skip
        mov 0, toolong
    }
```

`if` may have one test, or several joined with `&&` and `||`. Jumps before a block stay as they are: use whichever reads better, but the two are opposites.

In `je { call exit(1) }` the jump is not going to code somewhere else. It is only going past the next little block. Here are the last lines of `sum` beside the same thing in plain assembly, as `jp10 asm` shows it. The assembly needs a label after the exit, for the jump to land on; JP10's `}` is that label:

```text
JP10                          plain assembly
cmp 5050, total               cmpq  $5050, total(%rip)
je {                          je    .Lstart_skip1
    call exit(1)              movl  $1, %edi
                              movl  $60, %eax
                              syscall
}                         .Lstart_skip1:
call exit(0)                  movl  $0, %edi
                              movl  $60, %eax
                              syscall
```

When the two are equal, `je` jumps to the label, past the exit, and the program goes on with `call exit(0)`. When they differ, it does not jump, and the exit inside the block runs.

**The editor says it in words.** Put the cursor on a jump in Lite XL, and the register panel adds one row saying what the jump will do. For the `je` above it says `je: skips the rest of line 21 when total is 5050`; for the `jle` at the bottom of the loop, `jle: goes back to line 15 when number is LAST or less`. The words come from `jp10`, worked out from the compare that set the flags, never from your comment, so when the two disagree, believe the panel. While debugging, stopped on the jump, the row also says whether it will happen this time.

## 3. Bits: a small real tool

`bits 4096` prints a number as a row of lights, one for each bit:

```
program bits
use print
use strings

functions
    start(r14 argc: i64, r15 argv: **u8)

code
function start {
    regs  rbx number : u64
          r12 bit    : u64
          r13 count  : i64
          rsi at     : *u64
    stack value : u64

    cmp 2, argc
    jge {                               # a number was given: skip the usage
        call eprint("usage: bits NUMBER\n")
        call exit(1)
    }
    lea value, at
    mov str_to_u64(argv[1], at), count
    cmp 0, count
    jge {                               # it is a number: skip the error
        cmp -2, count
        jne {                           # not too big: use the other message
            call eprint("bits: too big\n")
        } else {
            call eprint("bits: not a number\n")
        }
        call exit(1)
    }
    mov value, number
    mov 63, count
    loop {
        mov number, bit
        shr count, bit                  # this bit, down in the low place
        and 1, bit
        je { call print_text("*") } else { call print_text(".") }
        cmp 0, count
        je break                        # the last light: leave
        test 3, count
        jne { call print_text(" ") }    # mid-group: skip the space
        dec count
    }
    call print("\n")
    call exit(0)
}
```

**Arguments.** `argc` is how many words were typed, counting the program's own name. `argv[1]` is the first word after it.

**Libraries.** `use print` and `use strings` bring in functions written in JP10. Only the ones your program reaches end up in it.

**`else`, and `else if`.** `} else {` goes on one line. With more than two ways, `} else if number = 2 {` asks the next question, and only the first block whose test is true runs.

**A place on the stack.** `str_to_u64` has two things to give back: whether it worked, and the number. The first is its result. The second goes where you point it. `stack value : u64` makes the place, and `lea value, at` takes its address.

**Checking for failure.** Every function that can fail gives a negative number when it does. So the check always looks the same: `cmp 0, count`, then `jge` to skip the error.

**Choosing registers.** A system call destroys `rcx` and `r11`, and printing destroys more. `number`, `bit` and `count` must last across a print, so they sit in `rbx`, `r12` and `r13`. Try moving `count` to `rcx`. `jp10` refuses it and tells you which line destroys it.

**One write, not eighty.** `print` writes to the screen every time. `print_text` only adds to the line. The last `print` sends the whole row at once.

## 4. Functions of your own

```
program calls

data    rate  : i64 = 8
        sales : i64 = 0

functions
    add_tax(rdi price: i64)
        returns rax result: i64
        uses    rate
        changes rdi, sales

    factorial(rdi number: i64)     # gives rdi back as it found it
        returns rax i64

    start()

code
function add_tax {
    mov price, result
    imul rate, price
    add price, result
    add 1, sales
}

function factorial {
    regs  rax rest : i64

    cmp 1, number
    jg { return 1 }                # more than 1: skip the return
    preserve rdi {
        sub 1, number
        mov factorial(number), rest
    }
    imul number, rest              # number is back to what it was
    return rest
}

function start {
    regs  r12 answer : i64

    mov add_tax(100), answer
    cmp 900, answer
    je { call exit(1) }            # right answer: skip the error
    mov factorial(20), answer
    cmp 2432902008176640000, answer
    je { call exit(2) }
    cmp 1, sales
    je { call exit(3) }
    call exit(0)
}
```

**The declaration is a promise.** It says what goes in and in which register, what comes out, and everything the function touches. You write it, and `jp10` holds you to it. Take `sales` out of the `changes` line and the program is refused.

**Callers rely on that promise.** After `add_tax`, `jp10` knows `rdi` is destroyed, `rax` holds the result, and everything else is safe.

**`preserve` puts registers back.** `factorial` calls itself, and the inner call needs `rdi` for its own argument. The block saves `rdi` on the way in and restores it on every way out. Because `rdi` ends as it began, `factorial` does not have to list it.

**A result can be tested straight away.** When the number is not needed afterwards, `if factorial(5) = 120 { ... }` does without a name for it. `mov` keeps it, as above.

**Two kinds of result.** `add_tax` names its result, so you fill it like a variable and the closing brace returns it. `factorial` does not, so it says `return rest`.

## 5. Cat: files and buffers

The whole program is `tests/cat.j10`. This is the part that does the work:

```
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
```

**`mov ask read(...), left`** keeps the answer. `read` fills `buf` and says how many bytes it got. Zero is the end of the file, and a negative number is an error. Both leave through the same `return`.

**`write` may not take everything.** A pipe can accept part of it. So the inner loop moves `at` forward by what was sent, takes that off `left`, and goes back if any remains. `sub` sets the flags, so the jump needs no `cmp`.

**`copy` says what it asks for.** Its declaration has a line `asks read, write`, beside `changes`. Leave a name out and `jp10` tells you which.

**An array's name is its address** when a function expects a pointer. That is why `read` can be given `buf` directly.

## 6. Wc: putting it together

The whole program is `tests/wc.j10`, about 70 lines. The heart of it looks at one byte at a time:

```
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
```

**`if` says it the other way round.** Its block runs when the test is true. It takes one test or more, joined with `&&` or `||`, and one side of a test may be a call. For joined tests and calls it is the only way; for one plain test, a `cmp` and a jump do the same. That is the opposite of a jump at the top, so watch for it.

**A small value goes into a larger one by itself.** `at[0]` is a `u8` and `c` is an `i32`. Every `u8` fits in an `i32`, so `mov` extends it. Going the other way needs `fit`. When you know it always fits, write `je { trap }` after it: `trap` stops the program there if you were wrong.

## 7. Tac: memory that grows

`tac` prints the lines of a file, last line first. It cannot know how big the file is, so it asks the heap for memory as it goes. The whole program is `tests/tac.j10`. First, the heap on its own:

```
program grow
use print
use heap

functions
    start()

code
function start {
    regs  rbx piece  : *u8
          r12 grown  : *u8
          r13 amount : i64

    mov heap_alloc(10), piece
    cmp 0, piece
    jne { call exit(1) }               # got it: skip the exit
    mov 'J', piece[0]
    mov heap_resize(piece, 100000), grown
    cmp 0, grown
    jne { call exit(1) }               # it grew: skip the exit
    mov grown, piece                   # the old place is gone now
    mov heap_size(piece), amount
    call print("size ", amount, ", first byte ", char(piece[0]), "\n")
    call heap_free(piece)
    mov heap_in_use(), amount
    call print("pieces in use: ", amount, "\n")
    call exit(0)
}
```

**A function that gives a pointer gives 0 when it fails.** Every other function that can fail gives a negative number, as `read` and `write` do. So after `heap_alloc` the test is `cmp 0, piece`, and after `read` it is `cmp 0, got` with `jge` or `jg`.

**`heap_resize` keeps what was in the piece,** up to the smaller size, but the piece may move. Use the pointer it gives back, never the old one. If it fails, it gives 0 and the old piece is untouched.

**New pieces are not cleared,** and each starts at a multiple of 16. Write before you read.

**Freeing goes wrong loudly.** Freeing a piece twice, or a pointer the heap never gave out, stops the program with a message such as `heap: heap_free: 0x00007f2a1c000010 was freed already`. Under the debugger it stops right there; step out to see your line. Nothing is ever freed quietly.

`tac` keeps the whole file in one piece that doubles when it is full:

```
        mov room, got
        sub used, got                  # room left
        cmp CHUNK, got
        jge {                          # room for a whole chunk: skip the growing
            mov room, got
            shl 1, got
            mov heap_resize(whole, got), at
            cmp 0, at
            jne { return -12 }         # it grew: skip the failure
            mov at, whole
            mov got, room
        }
```

It notes where each line starts in a second piece, then prints the lines from the last to the first:

```
        mov whole, at
        lea at + from*1, at
        call print_bytes(at, n)
```

**`print_bytes` adds bytes to the line** without writing them yet, zero bytes included. The library writes 4,096 bytes at a time, so a million short lines take under 2,000 `write` calls. `print_end` at the very end writes the rest and gives back the first error, so one test covers every write:

```
    mov print_end(), s                 # the first failed write, if any
    cmp 0, s
    jge { call exit(1) }               # all written: skip this exit
```

**`jp10 build --check` puts the heap in guard mode.** Each piece then ends against a page of memory that cannot be touched. So a loop that writes one item too many crashes on that very line, and gdb shows it. New pieces are filled with junk, so a program that counts on zeros fails early. Guard mode is slow and uses a lot of memory, so it is for testing only. With more than 16,000 pieces in use it says that new small ones share pages: writing past the end of one of those is caught when it is freed instead.

## 8. A menu: full-screen programs

`tests/menu.j10` shows four fruit and lets you choose one with the arrow keys. It uses `term`, which takes over the terminal, so the most important part is giving it back. Say it once, in `start`:

```
    mov term_start(), status
    cmp 0, status
    jge {                                      # a terminal: skip the error
        call eprint("menu: this needs a terminal\n")
        call exit(1)
    }
    mov choose(), got                          # the one way out of full-screen
    call term_end()
```

**Every way out goes through that one line.** `choose` runs the whole screen and returns a number: the item, or why it stopped. Only after `term_end` does `start` print a message or exit, so the shell is always left as it was. From deep inside, `term_exit` and `term_fail` put the terminal back first, then exit.

**Keys are numbers.** A letter is its own code. The arrows and the other special keys have names, such as `KEY_UP` and `KEY_F1`. Ctrl+C is not a signal here but the key `KEY_CTRL_C`, so the loop can clean up:

```
        cmp KEY_ENTER, key
        je break                               # chosen
        cmp 'q', key
        jne {                                  # not q: skip
            mov -1, result
            return
        }
```

**Escape alone and an arrow both start with the same byte.** `term_key` waits a tenth of a second after an Escape for more, and up to a second once an arrow has begun. So both come out right over a slow connection too. When the window changes size, `term_key` gives `KEY_RESIZE`, and the menu draws itself again.

**Drawing goes out together.** `term_move`, `term_color` and `print_text` only add to print's line. `term_flush` writes the whole screen at once:

```
    return term_flush()                        # the whole screen in one go
```

**In the editor,** F5 and F9 notice that the program uses `term` and run it in a terminal window of its own. While debugging, gdb, the register panel and the lights stay in Lite XL.

## 9. A program in several files

A program can grow into several files. The other files are libraries of your own, kept in the program's folder; `use` finds them there, as it finds `print` among the libraries that come with JP10. This one keeps a tally:

```
library tally

const   public MOST = 3
data    public seen  : i64 = 0                 # how many were added
        public names : reads *u8[MOST] = { "none", "one", "two" }

functions
    # Count one more, unless MOST were already counted.
    public tally_add()
        changes rax, seen
    tally_full()
        returns rax full: i64
        uses    seen

code
function tally_add {
    regs  rax full : i64

    mov tally_full(), full
    cmp 0, full
    je { return }                              # room left: skip the return
    add 1, seen
}

function tally_full {
    mov 0, full
    cmp MOST - 1, seen
    jl { mov 1, full }                         # below the most: skip
}
```

```
program count
use print
use tally

functions
    start()

code
function start {
    regs  r12 word  : reads *u8
          r13 index : i64

    call tally_add()
    call tally_add()
    mov seen, index
    mov names[index], word
    call print("seen: ", word, "\n")
    call exit(0)
}
```

Put both in one folder, as `tally.j10` and `count.j10`, and `jp10 run count.j10` prints `seen: two`.

**`public` marks what the program may use:** a function, as before, and now also a constant, a variable, a buffer, a struct or a text entry. Public names join the program's own names, so a clash is an error that names both files. Everything else in a library stays private: `tally_full` here, and any name the library adds later.

**A function that touches a public variable lists it.** `tally_add` changes `seen`, so a function of yours that calls `tally_add` lists `seen` in its `changes`, beside `rax`. `start` needs no lists.

**Starting values in braces.** `names` is an array in `data` with one value for each item. Strings and text names give an array of `reads *u8`, since text cannot be changed. A struct names its fields: `{ name = "Ada", age = 36 }`, and a field left out is zero. An array of structs has such braces for each item.

**A shared declarations file** is a library with public entries and no code: constants, structs and variables that every part of a program uses.

**The rules for libraries:**

- A library sees only itself, the system calls and the libraries it uses itself. It never sees the program's names, so it cannot call back into the program.
- A library may use another library. The program must then name that one too, so its `use` lines show everything in it. A missing one is an error that says which library needs it.
- Two libraries that use each other are an error, and so is a library of your own with the name of one that comes with JP10.
- Every function of a library is checked, even one nothing calls yet. Only the ones the program reaches go into it, and only those give warnings.

## 10. Decimals: stats

`stats` reads one number a line and prints how many there were, the smallest, the largest, the average and the standard deviation:

```text
$ printf '1.5\n2.5\n3.0\n4\n' | ./stats
count    4
smallest 1.5000
largest  4.0000
average  2.7500
std dev  1.0408
```

Its whole source is `tests/stats.j10`. Here are the new parts.

**Decimals are `f64` and `f32`,** and they live in the `xmm` registers, `xmm0` to `xmm15`. A decimal constant always has a point: `0.0`, `1.5`, `2.5e-9`. `0` where a decimal belongs is an error, because it is a whole number.

```
        mean   : f64 = 0.0              # the average so far
```

```
    regs  xmm1 d  : f64                 # x less the old average
          xmm2 n  : f64                 # how many, as a decimal
          xmm3 d2 : f64
```

**Decimal arithmetic uses the processor's own names,** source first as always: `addsd`, `subsd`, `mulsd`, `divsd` and `sqrtsd` for `f64`, and the same ending in `ss` for `f32`. `cvtsi2sd` turns a whole number into a decimal. This is how `stats` keeps its average up to date, one number at a time:

```
    cvtsi2sd count, n
    mov x, d
    subsd mean, d
    mov d, d2
    divsd n, d2
    addsd d2, mean                      # through xmm15: mean is in memory
```

The result of decimal arithmetic must be in a register. When it is in memory, as `mean` is, JP10 works on it in `xmm15`, the scratch register for decimals, as `r11` is for whole numbers. So `xmm15` loses its value on that line.

**Comparing decimals: `ucomisd`, then `ja` or `jae`.** A decimal can be "not a number", the answer to 0 divided by 0. Compared with anything, it is neither above nor below nor equal. When a value is not a number, no `ja` or `jae` jumps, so the block after it runs. That makes these two the safe ones, and JP10 allows `jb`, `jbe`, `je` and `jne` only inside `jp { }`, where both values are known to be numbers.

```
    ucomisd least, x
    jae { mov x, least }                # not below the smallest: skip
```

`jp` jumps when one of the two is not a number. `stats` uses it to turn one away; comparing a value with itself is the usual test:

```
    ucomisd v, v
    jp {                                # "nan": skip, it is not a number to count
        call add_value(v)
        return
    }
```

**`if` with decimals** works as in C: every test is false when a value is not a number, except `!=`, which is true.

**Printing.** `print(x)` writes the fewest digits that read back as exactly the same number, such as `0.1` or `2.75`. `places(x, 4)` writes exactly 4 places after the point, rounded. `stats` uses that:

```
    call print("average  ", places(mean, 4), "\n")
```

**Reading.** `str_to_f64(text, at)` reads a decimal, as `str_to_i64` reads a whole number: 0 when it worked, -1 when the text is not a number, and -2 when it is too large for an `f64`.

```
    mov str_to_f64(word, at), status
```

**To a whole number: `fit`.** `fit x, n` drops the fraction and stores what is left in `n` only if it fits, so a `je` or `jne` must follow, as for any `fit`. Not a number never fits.

Here is a whole program with all of it, a circle's area to 2 places:

```
program circle
use print

functions
    start()

code
function start {
    regs  xmm1 radius : f64
          xmm2 area   : f64
          rbx  whole  : i64

    mov 1.5, radius
    mov radius, area
    mulsd radius, area                  # radius squared
    mulsd 3.141592653589793, area
    call print("area ", places(area, 2), ", about ", area, "\n")
    fit area, whole
    jne {                               # it did not fit: skip
        call print("whole part ", whole, "\n")
    }
    call exit(0)
}
```

It prints `area 7.07, about 7.0685834705770345` and then `whole part 7`.

**In the editor,** the `xmm` registers appear in the register panel with their names, and a decimal shows its value as `print` writes it. Its lights are split into its three parts: the sign, the exponent and the fraction.

## 11. Calling C: csort

`csort` sorts the lines of a file by the numbers on them, with C's own `qsort`, and prints them with C's `printf`. It agrees with `sort -n`:

```text
$ printf '10\n-2.5\n1.50\n3\n1.5\n' | ./csort
-2.5
1.5
1.50
3
10
```

Its whole source is `tests/csort.j10`. Here are the new parts.

**C comes in through a description file.** `use cstd` takes in `lib/cstd.j10`, which describes C's standard library. Each of its lines says what a C function takes and gives, with no registers, because C fixes those:

```text
    public c printf(format: reads *u8, ...) returns i32
    public c qsort(base: *u8, count: u64, size: u64, compare: callback)
```

`lib/cmath.j10` does the same for C's math library (`sqrt`, `sin`, `pow` and the rest). For any other C library, `jp10 header` writes the description file for you (see the reference).

**Using C changes a few things.** A program that ends up with a description file uses C: `start` becomes C's `main`, `exit` becomes C's `exit` (so `printf`'s buffer is written), `use print` empties C's buffer before it writes, and the program is linked by `gcc`. A program that does not use C is built exactly as before.

**A C function is called like any other.** Its result is kept with `mov`, or returned straight away, as here:

```
    return strcmp(x.line, y.line)       # the same number: by the text
```

```
        call printf("%s\n", e.line)
```

**Every C call destroys** `rax`, `rcx`, `rdx`, `rsi`, `rdi`, `r8`-`r11` and every `xmm` register. So a function that calls C lists them in its `changes`. What it needs after the call goes in `rbx`, `rbp` or `r12`-`r15`, which C keeps.

**A callback is a function C calls.** `qsort` calls `compare` to put two lines in order. `callback` in front of its declaration lets C call it, and its registers must be the ones C uses: `rdi`, `rsi`, `rdx`, `rcx`, `r8` and `r9` for whole numbers and pointers, `xmm0` to `xmm7` for decimals, and the result in `rax` or `xmm0`. It may not change `rbx`, `rbp` or `r12`-`r15`.

```
    callback compare(rdi a: reads *u8, rsi b: reads *u8)
        returns rax i32
        changes rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15
```

Its name is handed over where C takes a callback:

```
    call qsort(entries as *u8, count as u64, sizeof(Entry), compare)
```

A function that hands a callback to C lists what the callback uses and changes, as if it called it. Where C lets you leave a callback out (`NULL` in its documentation), write `0`.

Here is a whole program that calls C twice, and prints with both `printf` and `print`:

```
program angle
use print
use cstd
use cmath

functions
    start()

code
function start {
    regs  rbx  size : i32
          xmm8 long : f64

    mov hypot(3.0, 4.0), long
    call printf("the long side is %.1f\n", long)
    mov abs(-7), size
    call print("abs gives ", size, "\n")
    call exit(0)
}
```

It prints `the long side is 5.0`, then `abs gives 7`, in that order: `print` writes what `printf` still holds first.

For a window, keys and sound, go on with [SDL](sdl.md): it calls C in the same way. [jpterm](jpterm.md) shows a window with system calls only.

## When something is wrong

**`jp10` refuses it.** Read the second line of the message as well, which says what to do. It never changes your code.

**It builds, but gives the wrong answer.** Try `jp10 build --check`. It stops on a bad index, an overflow, a shift that is too large or a division that cannot work, and names the line.

**It says `2 notes`.** The program is built, and nothing is wrong. Two things in it have no use, such as a function that nothing calls or a variable that nothing reads. `jp10 notes tool.j10` lists them, each with its line.

**It is right, but slow.** `jp10 time` runs a program and shows which lines the processor worked on. Give it enough work, such as a large file for `wc`:

```text
$ jp10 time tests/wc.j10 < big.txt
```

The first column of the report is each line's share of the time:

```text
 96.3%            count
 96.3%              loop count_loop1
 12.3%                27          cmp '\n', c
  9.6%                28          jne { add 1, lines }           # not a new line: skip
 20.7%                29          if c = ' ' || (c >= 9 && c <= 13) {
 28.8%                30              mov 0, inside
```

So nearly all of it is in the loop of `count`, and that is the place to work on. Trust the share of a loop more than that of one line: a line's time can show at the line beside it. If Linux does not allow it, the message says what to do.

**It still makes no sense.** Run `gdb ./tool`, then `break tool.j10:20` and `run`. `next` goes one line of your source at a time, and `info registers` shows the registers.

Now write something of your own. Keep the cheat sheet beside you.

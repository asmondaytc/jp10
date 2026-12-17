# Getting started with JP10

This guide builds six programs, each adding a few ideas. It assumes you have seen some assembly language before, but not JP10.

## 1. Hello

Type this into `hello.j10`:

```
program hello

functions
    start()

code
function start {
    call write(1, "Hello World\n")
    call exit(0)
}
```

Run it with `jp10 run hello.j10`.

- **`program hello`** is always the first line.
- **`functions`** lists every function in the file. `start` is where a program begins.
- **`code`** holds the functions themselves.
- **`write` and `exit`** are Linux system calls. The 1 means standard output. `write` also needs a length, and JP10 fills it in from the string.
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
    regs  r12 n : i64

    mov 1, n
    loop {
        add n, total
        inc n
        cmp LAST, n
    } jle                      # n is 100 or less: go back

    cmp 5050, total
    je { call exit(1) }        # right answer: skip the error
    call exit(0)
}
```

**Everything goes from, to.** `mov 1, n` puts 1 into `n`, and `add n, total` adds `n` to `total`.

**Registers get names.** `regs r12 n : i64` says that `r12` is called `n` here and holds a signed 64-bit number. From then on you write `n`. You never write a size such as `movq`, because the type already says it.

**Compare, then jump.** `cmp LAST, n` compares `n` with `LAST`. Read the jump as being about the second one: `jle` jumps if `n` is less than or equal to 100.

### Where a jump goes

This is the one rule to learn by heart:

- **At the bottom** of a block, the jump goes back to the top. `loop { ... } jle` goes round again while it is true.
- **At the top** of a block, the jump goes past it. `je { call exit(1) }` **skips** the exit when the two are equal.

So at the top, name the case where you do *not* want the block. The programs here put a comment on each one, such as “right answer: skip the error”. It is a good habit.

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
    regs  rbx n     : u64
          r12 bit   : u64
          r13 count : i64
          rsi at    : *u64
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
    mov value, n
    mov 63, count
    loop {
        mov n, bit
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

**Arguments.** `argc` is how many words were typed, counting the program’s own name. `argv[1]` is the first word after it.

**Libraries.** `use print` and `use strings` bring in functions written in JP10. Only the ones your program reaches end up in it.

**A place on the stack.** `str_to_u64` has two things to give back: whether it worked, and the number. The first is its result. The second goes where you point it. `stack value : u64` makes the place, and `lea value, at` takes its address.

**Checking for failure.** Every function that can fail gives a negative number when it does. So the check always looks the same: `cmp 0, count`, then `jge` to skip the error.

**Choosing registers.** A system call destroys `rcx` and `r11`, and printing destroys more. `n`, `bit` and `count` must last across a print, so they sit in `rbx`, `r12` and `r13`. Try moving `count` to `rcx`. The translator refuses and tells you which line destroys it.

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

    fact(rdi n: i64)               # gives rdi back as it found it
        returns rax i64

    start()

code
function add_tax {
    mov price, result
    imul rate, price
    add price, result
    add 1, sales
}

function fact {
    regs  rax rest : i64

    cmp 1, n
    jg { return 1 }                # more than 1: skip the return
    preserve rdi {
        sub 1, n
        mov fact(n), rest
    }
    imul n, rest                   # n is back to what it was
    return rest
}

function start {
    regs  r12 answer : i64

    mov add_tax(100), answer
    cmp 900, answer
    je { call exit(1) }            # right answer: skip the error
    mov fact(20), answer
    cmp 2432902008176640000, answer
    je { call exit(2) }
    cmp 1, sales
    je { call exit(3) }
    call exit(0)
}
```

**The declaration is a promise.** It says what goes in and in which register, what comes out, and everything the function touches. You write it, and the translator holds you to it. Take `sales` out of the `changes` line and the program is refused.

**Callers rely on that promise.** After `add_tax`, the translator knows `rdi` is destroyed, `rax` holds the result, and everything else is safe.

**`preserve` puts registers back.** `fact` calls itself, and the inner call needs `rdi` for its own argument. The block saves `rdi` on the way in and restores it on every way out. Because `rdi` ends as it began, `fact` does not have to list it.

**Two kinds of result.** `add_tax` names its result, so you fill it like a variable and the closing brace returns it. `fact` does not, so it says `return rest`.

## 5. Cat: files and buffers

The whole program is `tests/cat.j10`. This is the part that does the work:

```
function copy {
    regs  r12 left : i64
          r13 at   : *u8
          rax sent : i64

    loop {
        mov read(fd, buf, BUFSIZE), left
        cmp 0, left
        jg { return left }         # got data: skip the return
        lea buf, at
        loop {
            mov write(1, at, left), sent
            cmp 0, sent
            jge { return sent }    # no error: skip the return
            add sent, at
            sub sent, left
        } jg                       # more to write: go back
    }
}
```

**`read` fills `buf`** and says how many bytes it got. Zero is the end of the file, and a negative number is an error. Both leave through the same `return`.

**`write` may not take everything.** A pipe can accept part of it. So the inner loop moves `at` forward by what was sent, takes that off `left`, and goes back if any remains. `sub` sets the flags, so the jump needs no `cmp`.

**An array’s name is its address** when a function expects a pointer. That is why `read` can be given `buf` directly.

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

**`if` is for joined tests.** One test is a `cmp` and a jump. Two or more joined with `&&` or `||` are an `if`, and its block runs when the test is **true**. That is the opposite of a jump at the top, so watch for it.

**A small value goes into a larger one by itself.** `at[0]` is a `u8` and `c` is an `i32`. Every `u8` fits in an `i32`, so `mov` extends it. Going the other way needs `fit`.

## When something is wrong

**The translator refuses it.** Read the second line of the message as well, which says what to do. It never changes your code.

**It builds, but gives the wrong answer.** Try `jp10 build --check`. It stops on a bad index, an overflow, a shift that is too large or a division that cannot work, and names the line.

**It still makes no sense.** Run `gdb ./tool`, then `break tool.j10:20` and `run`. `next` goes one line of your source at a time, and `info registers` shows the registers.

Now write something of your own. Keep the cheat sheet beside you.

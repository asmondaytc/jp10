# Why JP10 is the way it is

JP10 exists to make assembly pleasant to write without hiding the machine. Almost every choice below follows from one rule.

> A statement only touches registers you named, or ones its published contract lists. Reading a value that something destroyed is an error.

JP10 should be judged by how well it serves the programmer working close to the machine, not by how successfully it imitates the conveniences of a high-level language. (from an outside review, Dec 2026)

The name is a play on “gas”, the GNU assembler, as fuel. JP-10 is a jet fuel.

## Why that rule

The worst mistakes in assembly are quiet. You keep a value in `rcx`, a system call destroys it, and the program carries on with the wrong number. Nothing tells you.

Most languages solve this by taking the registers away. JP10 leaves them with you and checks the work. The check exists only while building and adds nothing to the program.

## Why it looks the way it does

**Real instruction names.** You learn the processor, not a replacement for it. Two are made up. `fit` is one, because no instruction does that job. `trap` is the other, and is only a name: it is the processor's `ud2`.

**Source first.** `mov from, to` is the order GAS, gdb and the disassembly all use. One order everywhere means nothing has to be turned around in your head.

**No sizes, no `$`, no `%`.** In plain GAS those marks say what the assembler cannot know. Here the declarations already say it. If `total` grows from `i32` to `i64`, you change one line instead of every line that touches it.

**Names for registers, and every one declared.** There are no exceptions, not even `rax`. A register with no name is one nobody is keeping track of.

**Everything declared at the top.** You can see what a program uses before reading its code. It costs some scrolling, and fixing that is the editor’s job.

**A jump skips its block.** In assembly, `jg` goes somewhere when it is true. With braces, the place it goes is past the block. So the jump you write is the jump you get. It takes some getting used to, which is why the programs comment each one.

**Loops without labels.** Inventing `loop1`, `loop2` and `loop3` is bookkeeping. The translator does it.

**`if` and jumps are opposites.** `if` runs its block when its test is true; a jump before a block skips it. `if` takes a single test too, since stage 8, for when that reads better. The jumps stay exactly as they were, so both ways are there, and each says what it means.

**The kernel has a word of its own.** `call` goes to a function, whose lines you can read. `ask` leaves your program: it can wait, fail, or do half of what you wanted, and nobody but you can say what then. So it looks different, its result is not thrown away without a word, and each function lists what it asks for. A new system call can no longer take a name that a program already uses.

**`ask` tries nothing again.** Many languages quietly repeat a `read` that a signal broke off, or a `write` that took only a part. That is sometimes wrong, and always hidden. Here the number the kernel gave is the number you get. `call exit` is the exception that goes by `call`: ending is something the program does, and with C it is C that does it.

## Tables: assembly's answer to `switch`

JP10 has `else if`, and no `switch`. For many values, it has something better than either.

**A chain asks one question after another.** The tenth branch waits for nine tests, and the processor can guess wrong at each of them.

**A table asks none.** The value is the index, and the answer is one `mov`, however long the table is:

```
mov days[month], long
```

**A table is data.** It is read, checked and changed as a list, and not as code. When each value has several answers, a table of structs has them side by side, one line for each value.

**The index is tested before,** as `if n >= COUNT`, with an unsigned `n`, so that one test does for both ends. `--check` tests it too.

**Values far apart** fit too. For a character, a table of 256 bytes says what each one is. For a few large numbers, search a short list.

**A chain is right** when there are few branches, when the tests ask about different things or about ranges, or when each branch does work of its own. So the translator says something in one case only: 5 branches or more that turn a value into another and do nothing else.

## Why the translator behaves the way it does

**It never fixes your code.** An error is often a sign that the line was not doing what you meant. A quiet fix would hide that. So it explains and stops, and there is no key to apply a fix.

**It never writes a large value into a small place.** Not even if asked. `fit` checks first, and the next line has to deal with the answer.

**It shows everything.** `jp10 asm` prints the real assembly under each line. The one register it borrows, `r11`, is published, and Linux system calls destroy that one anyway.

**Decimals keep the processor's names.** `addsd` is not `add`: it leaves the flags alone, rounds, and works only in an `xmm` register. One name for both would hide that. Real names do only what the processor does, so `cvttsd2si`, whose answer for a value that does not fit is a large negative number nobody notices, is refused in favour of `fit`, which makes the next line deal with it. `xmm15` is published as the decimal scratch register, as `r11` is for whole numbers.

**Not a number gets a rule of its own.** A compare with "not a number" makes `jb`, `jbe` and `je` jump as if true. `ja` and `jae` never jump then, so they are the safe ones, and the others wait until a `jp` has dealt with it. The rule costs a line, and it removes a mistake that hides until the data is unusual.

**Decimals print exactly.** `print` and `str_to_f64` work with big whole numbers, not tables or shortcuts, so printing a value and reading it back gives the same bits, and both agree with C to the bit.

**It makes assembly, not machine code.** GCC works the same way. The result can be read, checked by hand, and debugged with ordinary tools.

**It has `--check`.** Tests for overflow and bad indexes are worth having while you work. They are not worth carrying in the finished program, because you did not write them.

## Why functions make promises

A function’s declaration says what it takes, gives back, reads and changes. You write it, and the translator checks it. It never fills it in, because a contract that changes itself to match the code is not a contract.

**A call that may be skipped counts as made.** In `if a = 1 && f(b) = 2`, `f` runs only when `a` is 1. What `f` changes counts as changed either way, in the block, in the `else` and after. A register that is good on one path and gone on another is a bug that shows on some days only, so you put it where `f` keeps it, once, and it is good on every path.

**Failure always looks the same.** A function that gives a pointer gives 0 when it fails, as `heap_alloc` does: no pointer can be 0, and a negative pointer would be a valid-looking address. Every other function gives a negative number, from system calls, `print` and the string functions alike. So there are two checks to learn, and the type tells you which. The one exception is `str_compare`, which cannot fail: its -1 means “comes before”.

**The heap stops instead of guessing.** Freeing a piece twice, or a pointer it never gave out, stops the program with a message. Ignoring it would hide a bug that later breaks something far away.

## Why it stays small

**Something goes in the language only if a library could not do it.** Jumps, loops and the register check have to be built in. Printing a number does not.

**A feature goes in when a real program needed it.** Not when someone can imagine one that might. Every addition looks reasonable on its own day, and that is how programs grow to hundreds of megabytes.

**You pay only for what you call.** A library function you do not use never reaches your program.

**A program names every library in it,** including the ones its libraries use. It stops one small `use` line from bringing in ten things nobody chose.

**There is one way to split a program.** The other files are libraries of its own, found by `use` in its folder. A shared declarations file is just a library with no code. Nothing new to learn, and every file reads the same way.

**The terminal is put back in one place.** JP10 will not run hidden code at every `exit`, so a full-screen program says it once: `term_end` in `start`, after the function that runs the screen returns.

**C is described, never built in.** The translator learns to call C once. Each C library is then a file of `c` lines, most of it written by `jp10 header`, so all of SDL or GTK comes in without the language growing.

**C's rules are C's.** A C call destroys what C says it may, and a callback keeps what C expects kept. The translator holds you to both, just as it holds you to your own contracts.

**A program that uses C starts in C.** `start` runs as C's `main` and `exit` is C's `exit`, because C has buffers to empty. A program that does not use C is built exactly as before, and stays small.

**Your names stay yours.** Only `main` is exported, so a function called `count` or `write` never meets C's.

**`lea` is for addresses, `imul` for multiplying.** `lea x + x*4, y` on a number is refused. `lea` never sets the flags, so a result too big would be wrong with nothing to test, and that is the kind of quiet mistake JP10 is built to stop. It was measured too: in a real loop turning text into a number, it was no faster than `imul`. Shifting to multiply (`shl 2`, then `add`, for times 5) stays allowed, with no warning, but the docs recommend `imul`: it says what it means, `jo` can test it for overflow on `i32` and `i64` while nothing can test a shift, and the shift is a trick from when multiplying was slow, which today saves a cycle at most and often nothing. Shifts for working with bits are what they are for.

## Ideas that were turned down

| Idea | Why not |
| --- | --- |
| A key that applies the suggested fix | It hides the mistake |
| Letting a large value be cut down to fit, if you ask | Too easy to lose part of a number |
| `=` and `==` in place of `mov` and `cmp` | Easy to mix up, and `mov` is clearer |
| Declarations next to the code that uses them | There would be no one place to look |
| Writing sizes, as in `movq` | It repeats the declaration, and can disagree with it |
| Whole formulas on one line | They need hidden registers. A formula worth reusing can be a library function |
| Guessing a missing length from the types | It would hide a forgotten argument |
| Making it run everywhere | It is built for one kind of machine and one person’s work. Others are welcome to it |

## Why the testing is so heavy

A translator bug gives a wrong program that looks right. So the tests do not trust the translator:

- **C works out the answers** for random programs, and `jp10` has to agree.
- **A second checker** judges thousands of random functions by walking every path. It shares no code with `jp10`, and the two must agree on what to refuse and what to accept.
- **A junk build** fills every destroyed register with garbage. If an answer changes, the check missed something.
- **Broken copies** of `jp10` are built on purpose. If the tests do not notice one, the tests get fixed.

## What is still open

- **`fit` when you already know it fits.** It still needs a block that never runs. `je { trap }` is that block, and stops the program if you were wrong.

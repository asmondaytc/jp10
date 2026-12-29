# ask, and the asks line

A design paper for 2.0, of December 24, 2026, changed on December 25: `ask` is required. It is built, on both sides: the C side in `b084e30`, and the JP10 side for good in `34395b9`. The last section has what Ted decided.

The kernel is a partner, and not one more library. A program asks it with a statement of its own, `ask write(...)`, beside `call`. A function says in its contract what it asks for, in an `asks` line. **A system call without `ask` is an error.** The one exception is `call exit(...)`, which is the program's exit, in every program and library. An `ask` whose result is never checked gets a warning, and `mov ask NAME(...), _` ignores it on purpose. `jp10 upgrade FILE` rewrites the old form, only when it is run. `jp10 asks FILE` shows all that a whole program may ask for.

This is the one planned change of 2.0 that stops programs of 1.4 from building. The note for 2.0 covers it, so it is no new exception to the promise.

```
functions
    copy(rdi fd: i32)
        returns rax status: i64
        changes rcx, rdx, rsi, rdi, r11, buf
        asks    close, read, write
```
```
mov ask read(fd, buf, 4096), n
if n < 0 { call exit(1) }
if ask write(1, buf, n) != n { call exit(1) }
mov ask close(fd), _                # nothing was written to it
```

## How it is written

| Written | Means |
|---|---|
| `ask NAME(...)` | asks, and drops the result. A warning, unless NAME never returns |
| `mov ask NAME(...), place` | keeps the result |
| `mov ask NAME(...) as T, place` | the same, read as another type of the same size |
| `mov ask NAME(...), _` | drops the result on purpose. No warning |
| `return ask NAME(...)` | returns it, `as T` too |
| `if ask NAME(...) < 0 {` | compares it: a call in a test, see below |

- **NAME is a system call** of `lib/syscalls.j10`, and nothing else. Functions, `print` and C functions are for `call`.
- **The arguments** are those of `call` today, with the length that may be left out for a string.
- **Nowhere else.** `add ask f(), x`, `call g(ask f())` and `cmp 0, ask f()` are refused, as with a call.
- **`_` is only for `ask`.** `mov f(...), _` stays refused for a function: `call f(...)` says the same.
- **It does nothing of its own.** No second try after `-EINTR` or a short `write`, and no `errno`.
- **To end the program: `call exit(0)`,** everywhere. `ask exit(0)` is taken too, but not in a program that uses C. See "exit" below.

**`ask` and `asks` are not reserved.** `ask` is the statement when a name and a `(` follow it, and `asks` is the line when a name follows it in a contract. Neither can stand there today, so no program changes its meaning or stops building. `call ask()` still calls a function named `ask`.

## Names

**System calls have names of their own.** A function may be called `connect`, in a program, in a library, private or public. `ask connect(...)` is always the kernel, and `call connect(...)` the function.

- **`call NAME`, `mov NAME(...)`, `return NAME(...)` and a test** look for a function, and never mean the kernel. When there is no such function and NAME is a system call, that is the error below. `call exit(...)` is the one exception.
- **When NAME is both,** `call close(fd)` is the function and `ask close(fd)` the kernel. Neither can be taken for the other, so there is no warning. Only `jp10 upgrade` can meet an old call that such a function took over, and it says so.
- **`exit` is the one name a function cannot have,** as `call exit` is the program's exit everywhere. The message is today's: `exit is the name of a system call` / `Give the function another name.`
- **A new system call** in `lib/syscalls.j10` can so never break a program again. `connect`, in 1.4, was the third that did.
- **The constants** of `lib/syscalls.j10`, such as `O_RDONLY`, stay in the one set of names, and can still clash.
- **`lib/` gets no public function** with the name of a system call, as it would take over the old calls of a program that is not upgraded yet. A test holds `lib/` to that.
- **A `c` line** may have such a name too, `c close(fd: i32) returns i32`, written by hand. `call close(fd)` is then C's, which gives -1 and not the error number. A `c` line `exit` stays refused, as `call exit` is C's exit already. `jp10 header` goes on leaving these names out, for the same reason as `lib/`, so no description file changes.

**In the `.s`** a function has the label it would have with any other name: `connect:`. It is not global, so C's own `connect` is not touched.

## exit

**`call exit(status)` ends the program, whichever it is,** and is right in every program and every library:

- **In a program that uses C** it is C's exit, which first writes out what C still holds. It is `call exit` in the `.s`, as today.
- **In every other** it is the kernel's, as today.
- **So a library need not know** which program it is in. `heap`, `arena` and `term` end a program this way.
- **`upgrade` leaves it,** and every message that shows how to end a program shows `call exit(...)`, as today.
- **Only as a statement.** `mov exit(0), n`, `return exit(0)` and a test with it stay refused, as it never returns.

**`ask exit(status)` is always the kernel's.** In a program without C it does the same as `call exit`. In a program that uses C it is refused, as it would lose what C still holds. `ask exit_group(status)` is taken there, and ends at once: a child after `ask fork()` needs it, or what C holds would be written twice. `call exit_group(...)` is an error like every other call of a system call.

## What is written to the `.s`

**The same instructions as for `call` on a system call in 1.4, to the byte.** No new label and no new name. For the program above:

```
	movq	%rbx, %rdi
	movl	$3, %eax
	syscall
```

for `ask close(fd)` and `mov ask close(fd), _` alike, with `fd` in `rbx`.

- **`mov ask` and `return ask`** are what `mov` and `return` with a call write.
- **What is destroyed** is the same: `rax`, `rcx`, `r11`, the registers the arguments go into, and the flags. With `_` too, so a name in `rax` is gone.
- **`--check`** tests an index in an argument, as in a call. It has no test for the result.
- **The test build** writes nothing around it, as today: it trusts the declaration of a system call.
- **`call exit(0)` in a program that uses C** writes `call exit`, as today.
- **`asks`** writes nothing, in any build.
- **`.loc` and the line map** only change where a line moved, as when `asks` lines were added above.
- **`jp10 asm`** shows the source line as it is written.

## asks

**What it says:** what the kernel may be asked for once this function is called, by itself or by the functions it calls, on any path. A path that ends in `trap` or in an `exit` counts like every other:

```
if n < 0 {
    ask write(2, sorry, 6)          # write is listed, though this never comes back
    call exit(1)
}
```

- **Like `uses` and `changes`,** it is a list with commas, and the three lines may come in any order, each more than once. `asks` is written last, by hand and by `upgrade`.
- **It must be complete.** An `ask` whose name is not listed is an error. So is a call of a function whose `asks` has a name that is not listed here.
- **It must be true.** A name that nothing asks for gives a warning, and is a note.
- **It passes on by the lists,** as `uses` does. The translator reads the list of the function that is called, and not its lines.
- **Three things stay out of the caller's list,** as they do for `uses`: what a function that never returns asks for, as it has no list, what a function asks for by calling itself, and what the libraries of JP10 ask for.
- **So `call print(...)` needs no `asks write`,** and a function that fills a `strbuf` no `mmap`. The functions of `lib/` have `asks` lines of their own, complete and true by the same rules, and `jp10 public` shows them. Between two libraries of `lib/` nothing passes on either: `strbuf` does not list the `mmap` of `heap`. `jp10 asks` shows the whole.
- **A library in the program's folder** does pass on, public and private functions alike.
- **A callback** handed to C counts as called there. A callback has an `asks` line like any function.
- **`start`, and a function that never returns,** have no `asks`, as they have no other list.
- **`exit` and `exit_group` are not listed.** They do not come back, and every program must be able to end. `jp10 asks` shows them.
- **A function that no one calls** is checked the same, as for `uses`.

**Beside `uses` and `changes`** it changes nothing. `asks read` does not say that `rax`, `rcx` and `r11` are destroyed, nor that `buf` is filled: `changes` does, as today. The three are checked apart. For one line with several faults the messages come in this order: variables, then `asks`, then registers.

### Functions that call each other

**They are one group, by the rule for `uses` and `changes`** in the paper on `jp10 notes`. If `even` and `odd` call each other, both list `close`, and nobody asks for it, each list would be the reason for the other. So:

- **What counts** is what a function of the group asks for itself, in an `asm` block too, and what the functions outside the group list that it calls. A call inside the group counts only for what the called function was found to ask for, worked out again and again until nothing is added.
- **Both get the warning,** and it names every list that has the entry without need, as the program is refused when only one of them loses it. The words are below.
- **What is missing stays an error,** inside a group as anywhere: a name in the list of `odd` has to be in that of `even`, which calls it.
- **`upgrade` needs no rule for it.** It starts from what is asked, and adds to the lists until none grows.

**Where the warnings come.** For each function: its `uses`, the variables in its `changes`, its `asks`, its registers, and then the results nothing checks. A group gives the first four when the last of its functions has been checked, function by function in the order of the file. The results of each function come when that function has been checked. `jp10 notes` has an order of its own, by kind.

**What it cannot see:** what C asks for. A `c` line has no `asks`, and a function that calls C says nothing about it.

## A result that is checked

**It is checked when, on at least one path, something reads it.** The warning is for one that no path reads.

- **Reading** is what the register check calls reading: an operand, an argument, an index, a value in a test, `return n`. A named result that is returned is read there.
- **What does not count:** writing over it, destroying it with a call, and the end of the function.
- **Kept in memory is checked:** a variable in `data`, a field, a place on the stack, an item of an array. Nothing follows it from there.
- **`if ask ...` and `return ask ...`** are checked by what they are.
- **An `asm` block** that `reads` the register reads it.
- **Two branches with an `ask` each,** and one test after them, check both.
- **Every system call counts,** `getpid` too. Only those that never return have no result.
- **After `upgrade`** an old `call close(fd)` is `ask close(fd)`, and has this warning.
- **Today's error stays:** a `restore` or the end of a `preserve` that throws away a result nothing has read.

It says that the result is looked at, not that it is looked at well. `mov ask write(1, p, n), got` and then `print(got)` is enough.

## In a test

The paper on a call in a test leaves `ask` to this one. **It is taken, and every rule there holds:** `if ask write(1, p, n) != n {`, `} else if ask close(fd) < 0 {`, on either side of the relation, only one in a test, several joined with `&&` and `||`.

- **First the ask, then the other side is read.** The other side in `rax`, `rcx`, `r11` or a register an argument goes into is refused.
- **Asked or not, it counts:** what it destroys is destroyed on every path, its name must be in `asks`, and its result is checked.
- **`trap`:** `if ask close(fd) != 0 { trap }` always asks, in every build.
- **`_` cannot stand in a test.**
- **`if write(1, p, n) != n {`** is the error for a system call without `ask`, when there is no function `write`.

```
	cmpq	%rbx, %rax
	je	.Lcopy_if2_end
```

after the `syscall`, for `if ask write(1, p, n) != n {` with `n` in `rbx`: what a test with a call writes.

## asm blocks

- **A block with a system call of its own says so:** `asm reads rdi returns rax changes rcx, r11 asks getpid {`. The clause comes last, after `changes`. It is trusted, as the others are, and its names must be in the `asks` of the function.
- **A block with `syscall` in it and no `asks`** gives a warning, not an error, as `upgrade` cannot write the clause: only the programmer knows what the block asks for. `sysenter` and `int $0x80` count as well. A comment or a string in the block does not.
- **An `asks` clause without a `syscall`** in the lines is taken: a macro or a jump may lead to one.
- **A system call JP10 does not know** gets its declaration in `lib/syscalls.j10` first. Then the block can name it, and will often not be needed any more.
- **`asks exit`** is taken in a block's clause, and only there, so that a block that ends the program can say so. It goes no further.
- **In `start`, and in a function that never returns,** the clause is taken and goes nowhere, as these have no list. There a block without it gets no warning.
- **The result of a block** is not looked at: `returns` has a name in `regs`, and nothing says that it came from the kernel.
- **`call write` in a block** is the label of a function named `write`. It has nothing to do with the system call, and `upgrade` leaves it.
- **A block that leaves a section open** changes nothing for `ask`: its instructions go where a call's would.

One `.j10` file in the project has such a block: `now` in `bench/dupes/hashspeed.j10`, for `clock_gettime`, from before that was declared. It would get the warning, and `mov ask clock_gettime(1, p), r` does the same now. Two programs that `self/dtest.sh` writes have one in `start`.

## Libraries, and programs that use C

- **Every file is upgraded on its own,** the libraries first. A library that is not upgraded yet stops every program that uses it, with the error at the library's own line. The second line names the library's file, for `jp10 upgrade`.
- **Every function of a library counts,** whether the program reaches it or not, as with every error.
- **When a library got `asks` lines,** the functions of the program that call it need them too. The message has the line to add, and `upgrade` on the program writes them. It is what happens today when a library's function gets one more `uses`.
- **`lib/` is all `ask`,** but for `exit`. A program never sees a message about a file that came with JP10.
- **`--check` puts `heap_check` in the place of `heap`,** and it asks for `mprotect`, `open`, `read` and `close` too. As `lib/` passes nothing on, no program's list depends on how it is built.
- **In a program that uses C,** `ask write(1, p, n)` is the kernel's: it goes past what `printf` still holds, and gives `-EBADF` where C's `write` gives -1. This is as today.
- **`ask exit(...)` in a library** is taken, but refused when a program that uses C reaches it. The message is on the library's line, and `call exit(...)` is right in both. A library that has a `c` line itself, or uses one that has, is refused by itself.
- **What `--check` and the test build write by themselves,** the message and the end of the program, is in no list.

**For later:** a filter can be made from what `jp10 asks` shows. It is the whole program and not the lists. What it cannot see, it says.

## The messages

`F` and `G` are functions, `NAME` a system call. The second line is after four spaces, as always.

**A system call without `ask`,** an error:

```
count.j10:24: error: write is a system call, and call is for functions
    Write: ask write(...).  jp10 upgrade count.j10 changes every one in this file.
```

The first line is the same for all four forms. The second repeats the form:

| Written | The second line starts with |
|---|---|
| `call write(1, p, n)` | `Write: ask write(...).` |
| `mov write(1, p, n), x` | `Write: mov ask write(...), x.` |
| `return write(1, p, n)` | `Write: return ask write(...).` |
| `if write(1, p, n) != n {`, on either side, `else if` too | `Write: if ask write(...).` |

- **The rest of the line** is always `  jp10 upgrade FILE changes every one in this file.` FILE is the file of the message, written as in its first line: for a library the library's. `x` stands for any place, as in the messages of today.
- **With `as T`** the hint leaves the type out.
- **Where it comes:** where the name is looked up, which is where `nope is not declared` comes today. So it is before anything about the arguments, the result or the registers of that line, and a mistake in how the file is written, in its declarations, or on an earlier line comes first.
- **Which one:** the first in the order functions are checked: the program's, in the order of the file, then each library's. Only one is shown, as with every error, and there is no count.
- **Every command that checks a file** gives it: `check`, `build`, `run`, `asm`, `notes`, `asks` and the others. Only `upgrade` does not, for the file it changes.
- **A message made before the names are known** repeats the call as it was written. `add getpid(), n` gets `Write: mov getpid(...), x, and then use x.`, as today, and then the error above.

So for a program whose library `store.j10` is not upgraded yet:

```
store.j10:12: error: close is a system call, and call is for functions
    Write: ask close(...).  jp10 upgrade store.j10 changes every one in this file.
```

**`ask exit` in a program that uses C,** an error:

```
FILE:LINE: error: ask exit would lose what C has not written out yet
    This program uses C.  Write: call exit(...), which is C's exit and flushes C's output first.
```

It comes for `mov ask exit(0), n` and in a test too, before the messages below.

**The warning for a result:**

```
FILE:LINE: warning: nothing checks the result of NAME
    Below 0 is an error.  Test it, or drop it on purpose: mov ask NAME(...), _
```

**The lists.** Errors, but for the last:

```
FILE:LINE: error: F asks for NAME, which is not in its asks
    Add NAME to the asks of F.
```
```
FILE:LINE: error: F calls G, which asks for NAME, but NAME is not in the asks of F
    Add NAME to the asks of F.
```
```
FILE:LINE: error: F hands G to C_NAME, which may call it, and G asks for NAME, but NAME is not in the asks of F
    Add NAME to the asks of F: a callback counts as called where it is handed to C.
```
```
FILE:LINE: warning: NAME is in the asks of F, but F never asks for it
    Remove it from the list.  What JP10's own libraries ask for is not listed.
```

The last is a note too, as the same warnings for `uses` and `changes` are. For functions that call each other, its second line names the lists, by the rule for names in the paper on `jp10 notes`:

```
FILE:LINE: warning: close is in the asks of even, but even never asks for it
    Remove it from the lists of even and odd together, as they call each other.  What JP10's own libraries ask for is not listed.
```

When `F` has no `asks` at all, the second line of the first two is `Add a line to F: asks NAME`, and that of the third `Add a line to F: asks NAME.  A callback counts as called where it is handed to C.` An `ask` in the clause of an `asm` block gives the first.

**Reading a list:**

| Written | Message, and its second line |
|---|---|
| `asks 5` | `expected a system call in asks, found the number 5` / `List what the function asks the kernel for, such as: asks read, write` |
| `asks read write` | `expected the end of the line after the list, found 'write'` / `Separate them with commas, as in: asks read, write` |
| `asks read, read` | `read is listed twice in the asks of F` / `Remove one of them.` |
| `asks nope` | `nope is not a system call JP10 knows` / `The system calls are: ...` |
| `asks exit`, but for an `asm` block | `exit never returns, so it is not listed in asks` / `Remove it.` |
| below `start` | `start has no asks line` / `start never returns, and may ask for anything.  Remove the line.` |
| below one that never returns | `F never returns, so it has no asks` / `Like start, it may ask for anything.  Remove the line.` |
| below a `c` line | `a c line has no asks line below it` / `JP10 cannot see what C asks the kernel for.  Remove the line.` |
| first in the section, with no function above it | `an asks line must follow a function's declaration` / `Write the declaration first, as in: add_tax(rdi price: i64)` |
| in `lib/syscalls.j10` | that of `uses` there today: `expected syscall or const, found 'asks'` |

**The statement:**

| Written | Message, and its second line |
|---|---|
| `ask f(1)`, a function and no system call | `f is a function, not a system call` / `Write: call f(...)` |
| `ask print("a")`, `ask eprint("a")` | `print is a function, not a system call` / `Write: call print(...)`, with the name as written |
| `ask nope(1)` | `nope is not a system call JP10 knows` / `Check the spelling, or declare it in lib/syscalls.j10.  The system calls are: ...` |
| `ask`, `ask 5` | `expected a system call after ask, found the end of the line`, `found the number 5` / `Write it as: ask write(1, text, length)` |
| `ask write` | `expected ( after write, found the end of the line` / `Write it as: ask write(...), even with no arguments.` |
| `ask(1)` | `expected a system call after ask, found '('` / `Write it as: ask write(1, text, length), or for a function named ask: call ask(...)` |
| `call ask write(...)` | `ask stands in the place of call` / `Write: ask write(...)` |
| `ask mov read(...), n` | `mov comes before ask` / `Write: mov ask read(...), n` |
| `mov f(1), _`, `mov print("a"), _` | `_ is only for the result of an ask` / `Write: call f(...)` |
| `mov write(1, p, n), _` | `_ is only for the result of an ask` / `Write: mov ask write(...), _` |
| `mov ask close(fd) as u32, _` | `a result that is dropped has no type` / `Write: mov ask close(...), _` |
| `mov ask exit(0), n`, `mov ask exit(0), _` | `exit never returns, so it has no result to keep` / `Write: call exit(...)`. For `exit_group`: `Write: ask exit_group(...)` |
| `return ask exit(0)` | `exit never returns, so it has no result to return` / the same |
| `call f(ask getpid())`, `ask close(ask getpid())` | `ask getpid(...) cannot be used inside a call` / `Keep its result first: mov ask getpid(...), x` |
| `add ask getpid(), n` | `only mov can keep the result of an ask` / `Write: mov ask getpid(...), x, and then use x.` |
| `if ask exit(0) = 1 {` | `exit never returns, so it has no result to compare` / as for `mov` |
| `if ask getpid() = ask getppid() {` | `a test can have a call on one side only, not ask getpid(...) and ask getppid(...)` / `The first result would need a hidden place to wait.  Keep it: mov ask getpid(...), x` |
| `if f(a) = ask getpid() {` | `a test can have a call on one side only, not f(...) and ask getpid(...)` / `The first result would need a hidden place to wait.  Keep it: mov f(...), x` |
| `if ask getpid() = f(a) {` | `a test can have a call on one side only, not ask getpid(...) and f(...)` / `The first result would need a hidden place to wait.  Keep it: mov ask getpid(...), x` |
| `if getpid() = f(a) {`, of old | the error for a system call without `ask` |

The hint for an `ask` inside a call is shorter than today's for a call inside a call, on purpose: it leaves out the line on why.

**Of today, changed:** the list of system calls in `nope is not declared` goes, as `call` is not for them any more. `NAME is the name of a system call` is gone for a function, but for `exit`, and for a `c` line. A `c` line `exit` gets `exit is C's exit already` / `Leave this line out, and write: call exit(...)`. The message for an `asm` block's clauses ends in `reads, returns, uses, changes or asks`, and the one for their order is `Write the parts in this order, each once: reads, returns, uses, changes, asks.` A hint that shows a system call shows it with `ask`: `ask getpid()` for a wrong count, `mov ask getpid(...), x` for a result that goes into a constant, and `as in: ask write(1, "Hello\n")` for a length left out.

**Messages that show `call exit`:** 21 files in `tests/errors/` have one, and **none of them changes.** `call exit(...)` is right in every program, so `start never returns: every path must end in trap, or in a call declared returns never, such as: call exit(0)` stays as it is. So do the hints of `call trap()` and `mov trap(), x`.

**Of today, unchanged:** all about arguments, the types of a result, and registers: `n is in rcx, which write on line 12 destroys`.

**An `asm` block:**

```
FILE:LINE: warning: this asm block has a syscall, but no asks
    Say what it asks for, after changes: asks write
```

`write` is an example, and always the same word.

## jp10 upgrade FILE

It changes FILE itself, and only FILE: a program or a library. No other command starts it, and no message runs it.

**What it changes,** and nothing else, to the byte:

1. **`call`, `mov` and `return` on a system call** get `ask`, but for `call exit`, which stays everywhere: `call write(` becomes `ask write(`, `mov read(` becomes `mov ask read(`, and `return read(` becomes `return ask read(`. A test in an `if` too.
2. **The `asks` lines** that are then needed. A new line below the last of the function's contract, written `asks    NAME, NAME`, as far in as the lines above it, or four spaces more than the function when it has none. The names are in the order of the alphabet. A line longer than 100 characters goes on in a second `asks` line. A function that has an `asks` line gets another below it with what is missing: no line that is there is changed.

- **It leaves** comments, texts, `asm` blocks, spaces and line ends. A comment behind a `call` moves one place to the left.
- **It never writes `_`,** and takes out nothing. Where a result was dropped, `ask close(fd)` stands there, and the warning says so. Whether it matters is for the programmer.
- **A `call close(fd)` where a function `close` is visible** is a call of that function, and stays. In an old file it may have meant the kernel, before there was such a function, so `upgrade` prints a line for it.
- **An `asm` block with a `syscall`** is not changed: only the programmer knows what it asks for.
- **It still reads the old form,** in FILE only. A system call without `ask` and a missing name in `asks` are no mistakes there. Every other mistake stops it.
- **Libraries first.** The lists of the libraries it uses are read as they are, so a program that calls an upgraded library gets its lines from one run. A library that is not upgraded yet stops it, with the error at the library's line, whose second line says what to run first. The result does not depend on the order. While a library that `FILE` uses still needs `upgrade`, `FILE` is refused and left as it was, and the second line names the library. For an old system call it is the line above, `jp10 upgrade low.j10 changes every one in this file.` For a library whose functions only lack `asks` lines it is `Upgrade the library first: jp10 upgrade mid.j10`; `jp10 check` still says which line to add.
- **A new line ends as the line above it does,** in `\n` or `\r\n`. A last line without an end stays without one.
- **A second run** changes nothing.
- **It changes the file in place, by `file_replace`** of `lib/files.j10`. `self/` calls it, and the C side does the same steps: a new file beside the old one, with its permissions, then `fsync`, then the rename, then `fsync` of the folder. The old file is there whole, or the new one is. A link stays a link, and the file it leads to is changed. A file that is read-only is refused. If `upgrade` is killed in the middle, a `.jp10-` file may stay behind, as with `file_replace` today.
- **Before that the new text is checked,** and must pass. No copy of the old file is kept.

**What it says,** on standard output, with status 0: every change, one to a line, and then the count.

```
count.j10:5: new line: asks    close, read, write
count.j10:21: mov read(...) is now mov ask read(...)
count.j10:24: call write(...) is now ask write(...)
count.j10:30: return close(...) is now return ask close(...)
count.j10: 3 calls are ask now, and 1 function has a new asks line
```

- **The line numbers** are those of the new file, so that an editor goes to the right place. The order is by line, and in a line from left to right.
- **In a test** the line is `if write(...) is now if ask write(...)`. It starts with `if` for every call in a test, after `&&` and `else` too.
- **It is printed when the file is in its place,** and not before. So what it says is true.
- **The last line:** `1 call is ask now`, `2 functions have a new asks line`; a part that is 0 is left out. With no change it is `count.j10: nothing to change`.
- **For a call that a function took over** it prints a line in its place among the others: `count.j10:24: call close(...) stays: close is a function here`. It is no change, and is not counted. It comes on every run, as `upgrade` cannot know what was meant.
- **The new text may have warnings,** such as a result nothing checks. `upgrade` does not print them. `jp10 check` does.

When a public function of a library got a line:

```
    Programs that use it may need asks lines too: run jp10 upgrade on them.
```

**When it cannot,** status 1, and the file is as it was:

- a mistake in the file, or in a library it uses: the message of `jp10 check`;
- the new text does not pass:

```
jp10: error: count.j10 would not pass the check any more, so it was not changed
    This is a bug in jp10.
```

- it cannot be written, or `fsync` fails: `jp10: error: cannot write count.j10` and `Check that you can write to that folder.`

`--check` before FILE gives the message of today, with status 1. `asks` takes `--check`, so it is now among the commands named, for every command that does not:

```
jp10: error: --check works with build, run, asm and asks, not upgrade
    Write it as: jp10 build --check FILE
```

The usage text has `jp10 notes FILE` after `jp10 public`, from that paper. These two lines come after it, in the same columns:

```
       jp10 upgrade FILE                       write ask for the system calls in it
       jp10 asks [--check] FILE                all a program may ask the kernel for
```

## jp10 asks FILE

It shows what the whole program may ask the kernel for. The `asks` lines stop at `lib/`, and leave out `exit`. This report has everything, and so is what a filter can be made from.

```
$ jp10 asks cat.j10
exit 60: 3 in cat.j10
open 2: 1 in cat.j10
read 0: 1 in cat.j10
write 1: 2 in cat.j10
```

- **One line for each system call,** `NAME NUMBER: COUNT in FILE, COUNT in FILE`. The names are in the order of the alphabet. The program's file comes first, then the libraries in the order the `use` lines bring them in, those of `lib/` among them. A file is written as in a warning, and one of `lib/` as `lib/print.j10`.
- **What counts:** each `ask`; each `call exit`, in a program that does not use C; and each name in the clause of an `asm` block. It is counted where it stands, not where it is passed on.
- **In which functions:** those that go into the program. That is every function of the program's file, called or not, and those of the libraries that are reached. `start` and functions that never return count here.
- **So it can show more than one run asks for,** and never less, but for what it says it cannot see.
- **What it cannot see** comes last, one line for each. The two lines about C are for a program that uses C, and `call exit` there is part of them. The first names every library with a `c` line, `print` too when it is `lib/print_c.j10`: `in third`, `in sdl2 and cstd`, `in print, cstd and third`.

```
not seen: what C asks for, in sdl2 and cstd
not seen: what C asks for before start and in exit
not seen: the asm block in now.j10:30, which has a syscall and no asks
```

- **`jp10 asks --check FILE`** shows the program as `--check` builds it: with `heap_check` in the place of `heap`, and with what the tests ask for when they fail, `write` and `exit`, as `2 in --check` and `1 in --check`, the last on their lines.
- **`jp10 asks LIBRARY`** shows every function of the library, and what those reach.
- **A program the kernel starts from it,** by `execve`, is another program and not in it. A filter stays on across `execve`, so it would have to allow what that program asks for too.
- **On standard output,** with status 0, `not seen` or not. A program that asks for nothing at all, such as an empty library, prints nothing.
- **Warnings are not printed.** A mistake in the program gives the message of `jp10 check`, status 1, and no list. Nothing is written to disk, and no `as`, `ld` or `gcc` is started.

## What it would change in the project

The counts here are from `0cc997d`, made on December 25, 2026, before `ask` was built; they are not kept up to date. They come from a trial script outside the project, which follows calls as the rules above do. A number may move by a few when the translator counts. "To `ask`" is what `upgrade` rewrites. The other places are `call exit`, and stay.

| | places | to `ask` | result kept | result dropped | functions with a new `asks` | names in them |
|---|---:|---:|---:|---:|---:|---:|
| `self/` | 568 | 47 | 19 | 27 | 46 of 1,053 | 184 |
| `self/asm/` | 66 | 31 | 2 | 29 | 16 of 145 | 17 |
| `apps/jpterm` | 58 | 44 | 31 | 12 | 71 of 259 | 208 |
| `apps/mdedit` | 14 | 0 | 0 | 0 | 0 of 265 | 0 |
| `games/` | 12 | 3 | 2 | 1 | 7 of 75 | 12 |
| `lib/` | 122 | 115 | 75 | 38 | 138 of 269 | 241 |
| `docs/examples` | 22 | 6 | 5 | 1 | 1 of 14 | 2 |
| `bench/`, `editor/` | 24 | 3 | 3 | 0 | 0 of 14 | 0 |
| `tests/`, but for `tests/errors/` | 489 | 61 | 38 | 23 | 16 of 430 | 24 |

- **A dropped result** is one new warning, to be looked at by hand: 27 in `self/`, 13 in the apps and games, 38 in `lib/`. Most are `close` and `unlink`. A few that are kept are never read either, such as the `ioctl` in `jppty.j10`, line 260.
- **The numbers for jpterm** are those counted by hand for stage 12: 43 places without `exit`, and 12 not checked.
- **The longest lists:** 11 names, in `header_again` of `self/header.j10`; 8, in `win_open` of `xwin.j10`; 12, in `file_replace` of `lib/files.j10`.
- **82 public functions of `lib/`** get a line, those of `heap_check`, `arena_check` and `print_c` among them.
- **The failing programs:** 63 of the 880 in `tests/errors/` have a system call without `ask`, other than `exit`. Those whose mistake is found after the names are looked up would now stop at that error, and `upgrade` refuses a file with a mistake. So they get `ask` by hand, and keep their message. Counted by a script on December 25.
- **The docs:** 54 lines with a `call`, `mov` or `return` on a system call, 27 of them in `getting-started.md`.
- **310 of the 1,375 places** become `ask`. The other 1,065 are `call exit`, and stay: 440 of them in `self/check.j10`.
- **No function in the project** has the name of a system call today, so `upgrade` leaves no call for that reason.
- **Different system calls in a whole program,** as `jp10 asks` would show them: 27 in `jpterm`; 22 in `self/check.j10` and 17 in `mdedit`, and with these what C asks for.
- **`self/check` can only be upgraded** once main, with the C side, is merged.

**If everything passed on, `lib/` too:**

| | functions with `asks` | names in them | the longest |
|---|---:|---:|---:|
| `self/` | 645, not 46 | 2,533, not 184 | 19 |
| `apps/jpterm` | 117, not 71 | 397, not 208 | 13 |
| `apps/mdedit` | 140, not 0 | 564, not 0 | 17 |
| `games/` | 20, not 7 | 53, not 12 | 8 |

628 of the 645 ask for nothing themselves: they build a text, and the heap maps memory.

## The tools around it

- **`jp10 public`** shows `asks` last, after `uses`, the names in the order of the alphabet. `tests/public-list.sh` leaves it out when it compares: what `lib/` asks for passes to no one, so a change of it breaks no program and needs no note.
- **`jp10 users NAME`** does not count `ask NAME`: that is the kernel's.
- **`jp10 names`** lists the name after an `ask` when it is no system call.
- **`jp10 regs`** shows `ask` as it shows a call today. **The debugger:** no change, as `step` has nothing to go into.
- **`jp10 learn` and `jp10 header`** write the same as today.
- **The editor:** `ask` and `asks` in its list of words, and what it offers after `ask`: the system calls.

### One more kind in jp10 notes

`jp10 notes` has the seven kinds of its own paper. `ask` adds one, which makes eight:

| Kind | Name | Line |
|---|---|---|
| `asks never asked` | the system call | where the list has it |

```
count.j10:5: asks never asked: read
```

- **`asks never asked`** comes after `changes never written` in the order of the kinds. It is what the warning finds, to the letter. The warning stays, and is a note as well, as with `uses` and `changes`.
- **In a group,** each function's entry is a note of its own, on its own line.
- **In a library** only functions the program reaches are looked at. The libraries of `lib/` are left out.
- **There is no kind for a system call without `ask`,** as such a program does not pass the check, and `jp10 notes` gives the error.

## The documentation

- `docs/reference.md`: section 14 is rewritten; 2 (names), 7 (tests), 8 (`asks`), 11 (`asm`), 23 (C, with `call exit`), 24 (`upgrade`, `asks`, `notes`). `docs/cheatsheet.md`. The programs in `docs/` by `upgrade`, the lines in the text by hand.
- `docs/ai-start.md`: see below.
- `docs/getting-started.md`: `ask` where the first program says `Hello`. `docs/why.md`: why the kernel has a word of its own, and why nothing is tried again by itself.
- `PLAN.md`: chapters 3, 5 and 9, the table of commands, and the notes for the version.
- `lib/cstd.j10`: what its top says is left out.

**`docs/ai-start.md`** stays one page, with its 19 traps. `ask` gets no trap of its own. It shares trap 7 with a call in a test, whose paper changes the same lines, so this is the text for when both are there. The one built first leaves out the other's line:

~~~
**7. Only `mov` and a test keep a result,** of a `call` or of an `ask`. They do not nest. A system call goes by `ask`, and the function that asks lists it: `asks getpid`.

mov twice(4), x
add x, sum
if twice(4) > 7 { inc sum }
mov ask getpid(), pid
~~~

The wrong example there stays. The two lines more come out of the wrong example of trap 12, which keeps two of its four `if`s, and which `else if` rewrites as well. `je { call exit(1) }` in traps 1 and 15 stays.

## The tests

### The C side, in `tests/`

1. **The same bytes:** every system call there is, by `ask`, against the `.s` that 1.4 wrote for `call`: the same but for `.loc`. As a statement, with `mov` into a register, a wider one, `data`, a field and the stack, with `as`, with `return`, and with `_`.
2. **A program that runs,** `ask.j10`: files, a pipe, a child, a socket; each result kept, tested and dropped. Plain, with `--check` and in the test build.
3. **In a test:** on both sides, with `&&`, `||`, `else if`, a constant and a variable, and the other side in each register that is destroyed, refused. The same as `mov ask` and an `if`, to the byte, when the result stays in `rax`.
4. **Names:** a function `connect` in a program, in a library, private and public, called beside `ask connect`; one for every name in `lib/syscalls.j10`; a function `exit`, refused, in a program and in a library; a `c close` line, against C's own answer, -1; a `c exit` line, refused; no warning for a name that is both; `lib/` has no public function with such a name.
5. **`asks`, complete:** an `ask` not listed; one only on a path that ends in `trap`, in `call exit`, or in a function that never returns; one through a function, through two, through a library in the folder; through a callback; in a function no one calls. Refused with its message, each in `tests/errors/`.
6. **`asks`, not needed:** through `print`, `heap` and `files`; through one that never returns; by calling itself; `exit`. No message.
7. **`asks`, true:** the warning for one never asked for; none when an `asm` clause or a function in the list needs it. In a group: two and more functions, a name one of them asks for, one that only a function outside lists, a callback for C, a call in a test; random circles as in `tests/lists/`; the order among the other warnings of a group.
8. **A result that is checked:** each way to read it, no warning; each way to lose it, one: dropped, written over, destroyed by a call, the end of the function. Read on one path of two; only in the next round of a loop; two `ask`s and one test; only in another branch. None for `_` and `exit`.
9. **A system call without `ask`:** each of the four forms, with `as`, on both sides of a test, after `&&` and in an `else if`; in the program, in a library that is reached and in a function of one that is not; two libraries, and which comes first; before a wrong argument on its own line, and after a mistake on an earlier one; from each command. `call exit` as a statement in every sort of file, no message.
10. **Each message** in the tables, in `tests/errors/`; the 21 files that show `call exit` as they were. A test with a function on one side and an `ask` on the other, both ways round.
11. **`asm`:** the clause; its name not in the function's `asks`; no clause, with `syscall`, `sysenter`, `int $0x80`, one in a comment, in a string and after a `;`; a label `write` that is called.
12. **`upgrade`:** every program and library of the project, copied, libraries first. Each passes; a second run changes nothing; the instructions in the `.s` are the same as before; the text is the same but for the word `ask` and the new lines, by a script that takes them out again. Then by hand-made files: several calls on a line, `call write(` in a comment, a text and an `asm` block, a function `close` with its line, tabs, `\r\n`, no line end at the end, a link, a file that cannot be written, a mistake, a library that is not upgraded, a read-only file, a full disk, and a stop by a signal at each step: the old file or the new one, whole. `strace` shows both `fsync`s and the rename between them. What it prints, to the byte: each line it names has in the new file what it says, and the count is that of the lines; nothing is printed when the file was not changed.
13. **Old and new together:** an old program with a new library, and a new program with an old one: the error, in the right file. Every program of 1.4 builds after `upgrade`, libraries first, with the same instructions.
14. **`public`, `users`, `names`, `regs`** on these, and the editor's list of words.
15. **`exit` and C:** `ask exit` refused in a program with C, as a statement, with `mov` and in a test; `call exit` there, with no warning, writing out what `printf` holds; `ask exit_group`, which does not. A library with `call exit` in both sorts of program; one with `ask exit`, taken in one and refused in the other, and taken when not reached; one that uses C, refused alone. `upgrade` leaves `call exit` in all of these.
16. **`jp10 asks`:** each way to ask, in `start`, in a function that never returns, in one that no one calls, in a library's function reached and not reached; `call exit` with C and without; an `asm` clause; each `not seen` line; `--check`; a library alone; a mistake; no file. For every program that the tests run, `strace` shows no system call that is not in the list, for those without C. For every program without C, the `syscall`s in the `.s` with their numbers are those of the list, by a script.
17. **`jp10 notes`:** `asks never asked`: the programs of point 7, each with its warning and its note on the same line. The order of all eight kinds on one line and over a file, and the count after a build.
18. **Random programs:** those of `tests/tools/` with `ask` in them, and right and wrong lists.
19. **Broken copies,** each caught: `call connect` taken for the kernel's; `ask connect` for the function's; a function `exit` taken; `call exit` as the kernel's in a program with C, or as an error; a list not looked at through a library, or a callback; `lib/` passed on; one that never returns passed on; `exit` asked for in a list; a result counted as read when it is written over, or only when every path reads it; `_` with a warning; a system call without `ask` taken, in the program, in a test, or in a library function that is not reached; its error after one about the arguments; `upgrade` named for the wrong file; `rax` not destroyed with `_`; two functions that call each other and keep a name nobody asks for; `ask exit` taken in a program with C, or refused in one without; `call exit` changed by `upgrade`; an old call in a library taken by `upgrade`; no line for a call that a function took over; `jp10 asks` without `lib/`, without `start`, without `call exit`, or with a library function that is not reached; an `asm` block it cannot see left out; a name nothing asks for with a warning and no note; an `ask` before a `trap` or an `exit` that need not be listed; a change that `upgrade` does not print, or one with the old line number; no `fsync`; `upgrade` changing a comment, an `asm` block or the call of a function; an `asks` line one function too high; names listed twice; the file written when the check fails.
20. **Once, by hand:** the `.s`, the program and the map of every program, before and after the C side is changed, are the same.

### The JP10 side, in `self/`

1. `self/cparse/` gets the C side's reading. In both dumps an `ask` is written `ask LINE NAME` where a call has `call LINE NAME`, `_` as the place `drop`, and a contract has `asks NAME` for each name.
2. `ptest.sh`, `ctest.sh`: the new programs and the failing ones by themselves, and the warnings.
3. `self/asm/ask.j10` with a library, `self/asm/askc.j10` with C, and `self/asm/asknames.j10` with functions named as system calls, for `atest.sh`: the `.s`, the program and the map in all four modes.
4. `dtest.sh`: `asks`, with and without `--check`, and `notes` on every file. `upgrade` on a copy of every file, against `./jp10`: the new file to the byte, both outputs and the status, and what is left when it is stopped. `utest.sh`: `users` and `public`.
5. `fuzz.sh`: `ask` in every place it may stand, results read or not, lists with a name too many or too few, functions named as system calls.
6. `mtest.sh`: the memory and time of `upgrade` on `check.j10`. `make bench`: no number moves by more than its limit.
7. `broken.sh`: a row for each broken copy of point 19.
8. `jp10 upgrade` on every file of `self/`, `check.j10` too, the libraries first, and each dropped result looked at by hand. The programs written inside the test scripts are changed by hand. `self/check` has to build itself, and that copy itself again, to the same bytes.

**The order of the commits:**

1. **On main,** the C side with the error on, and in the same commit `lib/`, the apps, the games, the tests and the docs upgraded. It comes after `jp10 notes`.
2. **On `selfhost`,** the commit that merges it: the error on in `self/check`, `JP10_ASK` gone, and all of `self/` upgraded.

## Decided by Ted

1. **What `lib/` asks for does not pass on to its callers.** Its functions declare their own `asks`, and `jp10 asks FILE` shows a program's whole set, for a filter later too.
2. **A missing `asks` is an error, and `upgrade` writes the lines.** It prints every change it makes.
3. **`ask` is required from 2.0** (December 25). A system call by `call`, `mov`, `return` or in a test is an error. The one exception is `call exit(...)`, which is the program's exit everywhere: C's in a program that uses C, and the kernel's in every other. This replaces one warning for each file, with a count.
4. **`ask` and `asks` are not reserved.**
5. **`ask exit(0)` as well,** but not in a program that uses C. `ask` is always the kernel, so it is refused there, and the message says that `call exit` is C's exit and flushes C's output.
6. **`upgrade` changes the file in place,** by `file_replace` with `fsync`.
7. **A name that is a function and a system call gets no warning.** `call NAME(...)` is the function and `ask NAME(...)` the kernel, so a new function never takes over a call unseen. Where `upgrade` finds a `call` that such a function took over, it says so in a line of its own: `stays: close is a function here`.
8. **`jp10 notes` is built before `ask`.** A name in `asks` that nothing asks for is a note as well as a warning.
9. **An `ask` on a path that ends in `trap` or `exit` is listed** in `asks`.
10. **`asks` follows the rule for functions that call each other** (December 25), as `uses` and `changes` do.

**Approved by Ted** (December 28), and built so in both translators:

- **The error's words,** its four hints, and that it comes where the name is looked up.
- **No function may be named `exit`.** In the first version of this paper one could, with a warning. But then `call exit` would not be the program's exit everywhere.
- **The warning for a name that is both goes.** `upgrade` prints `stays: close is a function here` in its place.
- **`ask exit` stays as it was decided in point 5,** though `call exit` does the same in a program without C.
- **The hint for a callback** when the function has no `asks` line at all.
- From before: the name and the form of `jp10 asks`, the words `asks never asked`, and that a note comes once for a line.

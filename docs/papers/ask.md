# ask, and the asks line

A design paper for 2.0, of December 24, 2026. Nothing in it is built. The last section has what Ted decided.

Decided already: the kernel is a partner, and not one more library. A program asks it with a statement of its own, `ask write(...)`, beside `call`. A function says in its contract what it asks for, in an `asks` line. `call` on a system call keeps working, with a warning. An `ask` whose result is never checked gets a warning, and `mov ask NAME(...), _` ignores it on purpose. `jp10 upgrade FILE` rewrites `call` to `ask`, only when it is run. `jp10 asks FILE` shows all that a whole program may ask for.

```
functions
    copy(rdi fd: i32)
        returns rax status: i64
        changes rcx, rdx, rsi, rdi, r11, buf
        asks    close, read, write
```
```
mov ask read(fd, buf, 4096), n
if n < 0 { ask exit(1) }
if ask write(1, buf, n) != n { ask exit(1) }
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
- **`ask exit(0)`** as well, but not in a program that uses C: there `call exit(0)` is C's exit, see below.

**`ask` and `asks` are not reserved.** `ask` is the statement when a name and a `(` follow it, and `asks` is the line when a name follows it in a contract. Neither can stand there today, so no program changes its meaning or stops building. `call ask()` still calls a function named `ask`.

## Names

**System calls have names of their own.** A function may be called `connect`, in a program, in a library, private or public. `ask connect(...)` is always the kernel, and `call connect(...)` the function.

- **`call NAME`, `mov NAME(...)` and `return NAME(...)`** look for a function first, as today. Only when there is none do they mean the system call, with the warning for that.
- **When NAME is both,** it is the function, and each such call gets a warning that says so. A function `close`, added to a file with an old `call close(fd)` in it, can so never take that call over unseen. It holds for every function that is visible there: the program's, a library's public one, a `c` line. The warning is on each line, with no count, and stays until the function has another name: there is no way to write "I mean the function".
- **A new system call** in `lib/syscalls.j10` can so never break a program again. At most there is a new warning. `connect`, in 1.4, was the third that did.
- **The constants** of `lib/syscalls.j10`, such as `O_RDONLY`, stay in the one set of names, and can still clash.
- **`lib/` gets no public function** with the name of a system call, as every program that calls it would have a warning it cannot remove. A test holds `lib/` to that.
- **A `c` line** may have such a name too, `c close(fd: i32) returns i32`, written by hand. `call close(fd)` is then C's, which gives -1 and not the error number, with the warning for a name that is both. A `c` line `exit` stays refused, as `call exit` is C's exit already. `jp10 header` goes on leaving these names out, for the same reason as `lib/`, so no description file changes.

**In the `.s`** a function has the label it would have with any other name: `connect:`. It is not global, so C's own `connect` is not touched. In a program that uses C, a function named `exit` goes out as `program.exit`, or `LIB.exit` in a library, as the label `exit` is C's there.

## What is written to the `.s`

**The same instructions as for `call` on a system call today, to the byte.** No new label and no new name. For the program above:

```
	movq	%rbx, %rdi
	movl	$3, %eax
	syscall
```

for `call close(fd)`, `ask close(fd)` and `mov ask close(fd), _` alike, with `fd` in `rbx`.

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
    ask exit(1)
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
- **An old `call write(...)`** needs no `asks`, or every program of today would stop building. It has its warning. When the name is listed, it counts as asked for.
- **A function that no one calls** is checked the same, as for `uses`.

**Beside `uses` and `changes`** it changes nothing. `asks read` does not say that `rax`, `rcx` and `r11` are destroyed, nor that `buf` is filled: `changes` does, as today. The three are checked apart. For one line with several faults the messages come in this order: variables, then `asks`, then registers.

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
- **Only for `ask`.** An old `call close(fd)` has its own warning, and one is enough. After `upgrade` the line is `ask close(fd)`, and this warning comes in its place.
- **Today's error stays:** a `restore` or the end of a `preserve` that throws away a result nothing has read.

It says that the result is looked at, not that it is looked at well. `mov ask write(1, p, n), got` and then `print(got)` is enough.

## In a test

The paper on a call in a test leaves `ask` to this one. **It is taken, and every rule there holds:** `if ask write(1, p, n) != n {`, `} else if ask close(fd) < 0 {`, on either side of the relation, only one in a test, several joined with `&&` and `||`.

- **First the ask, then the other side is read.** The other side in `rax`, `rcx`, `r11` or a register an argument goes into is refused.
- **Asked or not, it counts:** what it destroys is destroyed on every path, its name must be in `asks`, and its result is checked.
- **`trap`:** `if ask close(fd) != 0 { trap }` always asks, in every build.
- **`_` cannot stand in a test.**
- **`if write(1, p, n) != n {`** means the system call too when there is no function `write`, and gets the warning for `call`.

```
	cmpq	%rbx, %rax
	je	.Lcopy_if2_end
```

after the `syscall`, for `if ask write(1, p, n) != n {` with `n` in `rbx`: what a test with a call writes.

## asm blocks

- **A block with a system call of its own says so:** `asm reads rdi returns rax changes rcx, r11 asks getpid {`. The clause comes last, after `changes`. It is trusted, as the others are, and its names must be in the `asks` of the function.
- **A block with `syscall` in it and no `asks`** gives a warning, not an error, as such blocks build today. `sysenter` and `int $0x80` count as well. A comment or a string in the block does not.
- **An `asks` clause without a `syscall`** in the lines is taken: a macro or a jump may lead to one.
- **A system call JP10 does not know** gets its declaration in `lib/syscalls.j10` first. Then the block can name it, and will often not be needed any more.
- **`asks exit`** is taken in a block's clause, and only there, so that a block that ends the program can say so. It goes no further.
- **In `start`, and in a function that never returns,** the clause is taken and goes nowhere, as these have no list. There a block without it gets no warning.
- **The result of a block** is not looked at: `returns` has a name in `regs`, and nothing says that it came from the kernel.
- **`call write` in a block** is the label of a function named `write`. It has nothing to do with the system call, and `upgrade` leaves it.
- **A block that leaves a section open** changes nothing for `ask`: its instructions go where a call's would.

One `.j10` file in the project has such a block: `now` in `bench/dupes/hashspeed.j10`, for `clock_gettime`, from before that was declared. It would get the warning, and `mov ask clock_gettime(1, p), r` does the same now. Two programs that `self/dtest.sh` writes have one in `start`.

## Libraries, and programs that use C

- **Every file is on its own.** An old library with a new program works, and a new library with an old program too, but for one thing: when a library in the folder gets `asks` lines, the functions of the program that call it need them. The message has the line to add. It is what happens today when a library's function gets one more `uses`.
- **An old library passes nothing on,** as it has no lists. The warning on it says that it is old.
- **`lib/` is all `ask`,** but for `exit`, and gives no warning. A program never sees a warning about a file that came with JP10.
- **`--check` puts `heap_check` in the place of `heap`,** and it asks for `mprotect`, `open`, `read` and `close` too. As `lib/` passes nothing on, no program's list depends on how it is built.
- **In a program that uses C,** `ask write(1, p, n)` is the kernel's: it goes past what `printf` still holds, and gives `-EBADF` where C's `write` gives -1. This is as today.
- **`ask exit(0)` there is refused.** `ask` is always the kernel, and the kernel's exit would lose what C still holds. `call exit(0)` is C's exit, which writes that out first. It is `call exit` in the `.s`, as today, and gets no warning, as `exit` is a C function there. `upgrade` leaves it.
- **`ask exit_group(0)`** is taken there, and ends at once. A child after `ask fork()` needs it, or what C holds would be written twice.
- **In a library, `call exit(...)` ends the program, whichever it is:** by C's exit when the program uses C, and by the kernel's when not. The library cannot know, so there it gets no warning, and `upgrade` leaves it. `heap`, `arena` and `term` have it for this reason.
- **`self/check` is a program that uses C** today: `self/sh.j10` declares 15 C functions, such as `system`, `mkdtemp` and `execl`. While it does, its `call exit` stays everywhere. It is to do without C before 2.0, which has a paper of its own. Then `call exit` becomes `ask exit` throughout `self/`.
- **`ask exit(...)` in a library** is taken, but refused when a program that uses C reaches it. The message is on the library's line, and `call exit(...)` is right in both. A library that has a `c` line itself, or uses one that has, is refused by itself.
- **What `--check` and the test build write by themselves,** the message and the end of the program, is in no list.

**For later:** a filter can be made from what `jp10 asks` shows. It is the whole program and not the lists. What it cannot see, it says.

## The messages

`F` and `G` are functions, `NAME` a system call. The second line is after four spaces, as always.

**The warning for `call`,** one for each file, on the line of the first:

```
FILE:LINE: warning: NAME is a system call, and call is for functions
    Write: ask NAME(...).  jp10 upgrade FILE changes the 12 in this file, and jp10 notes FILE lists them.
```

With one in the file the second line is `Write: ask NAME(...).  jp10 upgrade FILE changes it for you.` It comes after all else about that file. So a program with a mistake in it shows only the mistake, as today. The number is that of the calls, which is what `upgrade` changes. In a library, only functions the program reaches are counted, as with every warning.

**The warning for a name that is both,** on each call, in its place among the others:

```
FILE:LINE: warning: NAME is a function and a system call, and this calls the function
    For the system call write: ask NAME(...).  For the function, give it a name of its own.
```

For `exit` in a program that uses C, where a function has that name:

```
FILE:LINE: warning: exit is a function here and C's exit too, and this calls the function
    To reach C's exit, give the function another name.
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

The last is a note too, as the same warnings for `uses` and `changes` are.

When `F` has no `asks` at all, the second line of the first two is `Add a line to F: asks NAME`. An `ask` in the clause of an `asm` block gives the first.

**Reading a list:**

| Written | Message, and its second line |
|---|---|
| `asks 5` | `expected a system call in asks, found '5'` / `List what the function asks the kernel for, such as: asks read, write` |
| `asks read write` | `expected the end of the line after the list, found 'write'` / `Separate them with commas, as in: asks read, write` |
| `asks read, read` | `read is listed twice in the asks of F` / `Remove one of them.` |
| `asks nope` | `nope is not a system call JP10 knows` / `The system calls are: ...` |
| `asks exit`, but for an `asm` block | `exit never returns, so it is not listed in asks` / `Remove it.` |
| below `start` | `start has no asks line` / `start never returns, and may ask for anything.  Remove the line.` |
| below one that never returns | `F never returns, so it has no asks` / `Like start, it may ask for anything.  Remove the line.` |
| below a `c` line | `a c line has no asks line below it` / `JP10 cannot see what C asks the kernel for.  Remove the line.` |
| in `lib/syscalls.j10` | that of `uses` there today: `expected syscall or const, found 'asks'` |

**The statement:**

| Written | Message, and its second line |
|---|---|
| `ask f(1)`, a function and no system call | `f is a function, not a system call` / `Write: call f(...)` |
| `ask print("a")` | `print is a function, not a system call` / `Write: call print(...)` |
| `ask nope(1)` | `nope is not a system call JP10 knows` / `Check the spelling, or declare it in lib/syscalls.j10.  The system calls are: ...` |
| `ask`, `ask 5` | `expected a system call after ask, found ...` / `Write it as: ask write(1, text, length)` |
| `ask write` | `expected ( after write, found ...` / `Write it as: ask write(...), even with no arguments.` |
| `ask(1)` | `expected a system call after ask, found '('` / `Write it as: ask write(1, text, length), or for a function named ask: call ask(...)` |
| `call ask write(...)` | `ask stands in the place of call` / `Write: ask write(...)` |
| `ask mov read(...), n` | `mov comes before ask` / `Write: mov ask read(...), n` |
| `mov f(1), _` | `_ is only for the result of an ask` / `Write: call f(...)` |
| `mov write(1, p, n), _` | `_ is only for the result of an ask` / `Write: mov ask write(...), _` |
| `mov ask close(fd) as u32, _` | `a result that is dropped has no type` / `Write: mov ask close(...), _` |
| `mov ask exit(0), n`, `mov ask exit(0), _` | `exit never returns, so it has no result to keep` / `Write: ask exit(...)` |
| `call f(ask getpid())` | `ask getpid(...) cannot be used inside a call` / `Keep its result first: mov ask getpid(...), x` |
| `add ask getpid(), n` | `only mov can keep the result of an ask` / `Write: mov ask getpid(...), x, and then use x.` |
| `if ask exit(0) = 1 {` | `exit never returns, so it has no result to compare` / `Write: ask exit(...)` |
| `if ask getpid() = ask getppid() {` | `a test can have a call on one side only, not ask getpid(...) and ask getppid(...)` / `The first result would need a hidden place to wait.  Keep it: mov ask getpid(...), x` |
| `if f(a) = ask getpid() {` | `a test can have a call on one side only, not f(...) and ask getpid(...)` / `The first result would need a hidden place to wait.  Keep it: mov f(...), x` |
| `if ask getpid() = f(a) {` | `a test can have a call on one side only, not ask getpid(...) and f(...)` / `The first result would need a hidden place to wait.  Keep it: mov ask getpid(...), x` |
| `if getpid() = f(a) {`, of old | the same, with `getpid(...)` as it is written, and `Keep it: mov ask getpid(...), x` |

**Of today, changed:** the list of system calls in `nope is not declared` goes, as `call` is not for them any more. `NAME is the name of a system call` is gone for functions, and for a `c` line. A `c` line `exit` gets `exit is C's exit already` / `Leave this line out, and write: call exit(...)`. The message for an `asm` block's clauses ends in `reads, returns, uses, changes or asks`.

**Messages that show `call exit`.** 20 files in `tests/errors/` have one. None of these programs uses C or is a library, so 19 change, and one stays. `trap` came first: it changed three of them and added five, so its words are in here:

| Files | The second line, then |
|---|---|
| `check_no_exit`, `check_empty_start`, `check_trap_one_path`, `check_trap_asm` | `start never returns: every path must end in trap, or in a call or an ask declared returns never, such as: ask exit(0)` |
| `check_never_reaches_end` | `fail is declared returns never: every path must end in trap, or in a call or an ask declared returns never, such as: ask exit(1)` |
| `check_trap_one_path_never` | the same, with the function's name, `f` |
| `check_never_return` | `It is declared returns never: end it with a call or an ask that never returns, such as ask exit(1).` |
| `check_return_start`, `check_return_call_start` | `start never returns: end the program with ask exit(...).` |
| `check_dest_never`, `check_return_call_never` | `Write: ask exit(...)` |
| `check_fit_last`, `check_fit_no_jump` | `The jump decides what happens when the value does not fit, as in: je { ask exit(1) }` |
| `check_no_code`, `check_start_no_body` | the small program shown has `ask exit(0)` |
| `parse_call_no_name`, `parse_call_register`, `check_trap_call`, `check_trap_mov` | `Write it as: call print("Hello\n")`, as `call` is for functions |
| `parse_call_no_paren` | stays: `Write it as: call exit(...), even with no arguments.` It repeats the name that was written, and cannot know yet what it is |

- **"Declared returns never"** still fits: `exit` is declared so in `lib/syscalls.j10`, as a function is in its contract. Only "a call" had to become "a call or an ask".
- **In a library, or a program that uses C,** each of them says `call exit` where the table has `ask exit`. The rest is the same, so the words are right for both.
- **`call trap()` and `mov trap(), x`** have the hint of `parse_call_register` in the paper on `trap`, and change with it.
- **`tests/hello.asm.expected`** shows a line of `hello.j10`, and changes when that program does.

**Of today, unchanged:** all about arguments, the types of a result, and registers: `n is in rcx, which write on line 12 destroys`.

**An `asm` block:**

```
FILE:LINE: warning: this asm block has a syscall, but no asks
    Say what it asks for, after changes: asks write
```

## jp10 upgrade FILE

It changes FILE itself, and only FILE: a program or a library. No other command starts it, and no message runs it.

**What it changes,** and nothing else, to the byte:

1. **`call`, `mov` and `return` on a system call** get `ask`, but for `exit` in a library or a program that uses C: `call write(` becomes `ask write(`, `mov read(` becomes `mov ask read(`, and `return read(` becomes `return ask read(`. A test in an `if` too.
2. **The `asks` lines** that are then needed. A new line below the last of the function's contract, written `asks    NAME, NAME`, as far in as the lines above it, or four spaces more than the function when it has none. The names are in the order of the alphabet. A line longer than 100 characters goes on in a second `asks` line. A function that has an `asks` line gets another below it with what is missing: no line that is there is changed.

- **It leaves** comments, texts, `asm` blocks, spaces and line ends. A comment behind a `call` moves one place to the left.
- **It never writes `_`,** and takes out nothing. Where a result was dropped, `ask close(fd)` stands there, and the warning says so. Whether it matters is for the programmer.
- **A `call close(fd)` where a function `close` is visible** is a call of that function, and stays. `jp10 check` has the warning.
- **An `asm` block with a `syscall`** is not changed: only the programmer knows what it asks for.
- **Libraries first.** The lists of the libraries it uses are read as they are, so a program that calls an upgraded library gets its lines from one run. FILE may lack `asks` lines before it; every other mistake stops it.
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
- **The last line:** `1 call is ask now`, `2 functions have a new asks line`; a part that is 0 is left out. With no change it is the only one: `count.j10: nothing to change`.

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

- **One line for each system call,** `NAME NUMBER: COUNT in FILE, COUNT in FILE`. The names are in the order of the alphabet. The files are in the order of `jp10 notes`, the program first, written as in a warning; one of `lib/` is written `lib/print.j10`.
- **What counts:** each `ask`; each `call`, `mov`, `return` or test that still means a system call; and each name in the clause of an `asm` block. It is counted where it stands, not where it is passed on.
- **In which functions:** those that go into the program. That is every function of the program's file, called or not, and those of the libraries that are reached. `start` and functions that never return count here.
- **So it can show more than one run asks for,** and never less, but for what it says it cannot see.
- **What it cannot see** comes last, one line for each. The two lines about C are for a program that uses C, and `call exit` there is part of them:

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

Counted in `0cc997d` by a trial script outside the project, which follows calls as the rules above do. A number may move by a few when the translator counts. "To `ask`" is what `upgrade` rewrites. The other places are `call exit` in a library or a program that uses C, and stay.

| | places | to `ask` | of them `exit` | result kept | result dropped | functions with a new `asks` | names in them |
|---|---:|---:|---:|---:|---:|---:|---:|
| `self/` | 568 | 52 | 5 | 19 | 27 | 46 of 1,053 | 184 |
| `self/asm/` | 66 | 60 | 29 | 2 | 29 | 16 of 145 | 17 |
| `apps/jpterm` | 58 | 58 | 14 | 31 | 12 | 71 of 259 | 208 |
| `apps/mdedit` | 14 | 10 | 10 | 0 | 0 | 0 of 265 | 0 |
| `games/` | 12 | 7 | 4 | 2 | 1 | 7 of 75 | 12 |
| `lib/` | 122 | 115 | 0 | 75 | 38 | 138 of 269 | 241 |
| `docs/examples` | 22 | 22 | 16 | 5 | 1 | 1 of 14 | 2 |
| `bench/`, `editor/` | 24 | 19 | 16 | 3 | 0 | 0 of 14 | 0 |
| `tests/`, but for `tests/errors/` | 489 | 466 | 405 | 38 | 23 | 16 of 430 | 24 |

- **A dropped result** is one new warning, to be looked at by hand: 27 in `self/`, 13 in the apps and games, 38 in `lib/`. Most are `close` and `unlink`. A few that are kept are never read either, such as the `ioctl` in `jppty.j10`, line 260.
- **The numbers for jpterm** are those counted by hand for stage 12: 43 places without `exit`, and 12 not checked.
- **The longest lists:** 11 names, in `header_again` of `self/header.j10`; 8, in `win_open` of `xwin.j10`; 12, in `file_replace` of `lib/files.j10`.
- **82 public functions of `lib/`** get a line, those of `heap_check`, `arena_check` and `print_c` among them.
- **The failing programs:** 647 of the 719 in `tests/errors/` call `exit`. But for the 14 above their messages do not change, as the mistake stops the translator before the warning.
- **The docs:** 54 lines with a `call`, `mov` or `return` on a system call, 27 of them in `getting-started.md`.
- **809 of the 1,375 places** become `ask`, 499 of them `ask exit`. `call exit` stays in 566: 502 in files that use C, themselves or through a library, and 64 in other libraries, 7 of them in `lib/`. 516 of the 566 are in `self/`. When `self/check` does without C, all 516 become `ask exit`: the 440 in `check.j10` by `upgrade`, and the 76 in its libraries by hand, as no program with C uses these.
- **No function in the project** has the name of a system call today, so no call gets the warning for a name that is both.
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

### Two more kinds in jp10 notes

`jp10 notes` has the seven kinds of its own paper before `ask` is built, as the warning for `call` points to it. `ask` adds two, which makes nine:

| Kind | Name | Line |
|---|---|---|
| `asks never asked` | the system call | where the list has it |
| `system call without ask` | the system call | the `call`, `mov`, `return` or test |

```
count.j10:5: asks never asked: read
count.j10:24: system call without ask: write
```

- **`asks never asked`** comes after `changes never written` in the order of the kinds. It is what the warning finds, to the letter. The warning stays, and is a note as well, as with `uses` and `changes`.
- **`system call without ask`** comes last. It lists the calls that the warning counts. `call exit` in a library or a program that uses C is none.
- **Each is listed once,** as in that paper: the same system call twice on one line is one note. The warning and `upgrade` count both. Only a test with `&&` or `||` can have that, and no line of the project does.
- **In a library** only functions the program reaches are looked at. The libraries of `lib/` are left out.
- **The count after a build** has them in it. So an old program shows a count until it is upgraded.
- **A name that is both** gives a warning only, and no note.

## The documentation

- `docs/reference.md`: section 14 is rewritten; 2 (names), 7 (tests), 8 (`asks`), 11 (`asm`), 23 (C), 24 (`upgrade`, `asks`, `notes`). `docs/cheatsheet.md`. The programs in `docs/` by `upgrade`, the lines in the text by hand.
- `docs/ai-start.md`: see below.
- `docs/getting-started.md`: `ask` where the first program says `Hello`. `docs/why.md`: why the kernel has a word of its own, and why nothing is tried again by itself.
- `PLAN.md`: chapters 3, 5 and 9, the table of commands, and the notes for the version.
- `lib/cstd.j10`: what its top says is left out.

**`docs/ai-start.md`** stays one page, with its 18 traps. `ask` gets no trap of its own. It shares trap 7 with a call in a test, whose paper changes the same lines, so this is the text for when both are there. The one built first leaves out the other's line:

~~~
**7. Only `mov` and a test keep a result,** of a `call` or of an `ask`. They do not nest. A system call goes by `ask`, and the function that asks lists it: `asks getpid`.

mov twice(4), x
add x, sum
if twice(4) > 7 { inc sum }
mov ask getpid(), pid
~~~

The wrong example there stays. The two lines more come out of the wrong example of trap 12, which keeps two of its four `if`s, and which `else if` rewrites as well. In traps 1 and 15 `je { call exit(1) }` becomes `je { ask exit(1) }`, in the same line that `trap` adds its words to.

## The tests

### The C side, in `tests/`

1. **The same bytes:** every system call there is, by `call` and by `ask`: the `.s` is the same but for `.loc`. As a statement, with `mov` into a register, a wider one, `data`, a field and the stack, with `as`, with `return`, and with `_`.
2. **A program that runs,** `ask.j10`: files, a pipe, a child, a socket; each result kept, tested and dropped. Plain, with `--check` and in the test build.
3. **In a test:** on both sides, with `&&`, `||`, `else if`, a constant and a variable, and the other side in each register that is destroyed, refused. The same as `mov ask` and an `if`, to the byte, when the result stays in `rax`.
4. **Names:** a function `connect` in a program, in a library, private and public, called beside `ask connect`; one for every name in `lib/syscalls.j10`; `exit` in a program with C and one without; a `c close` line, against C's own answer, -1; a `c exit` line, refused; the warning for a name that is both, on each call, by `call`, `mov`, `return` and in a test, for a function of the program, of a library and of C, and none for `ask` or a label in an `asm` block; an old `call close(fd)` before and after a function `close` is added; `lib/` has no public function with such a name.
5. **`asks`, complete:** an `ask` not listed; one only on a path that ends in `trap`, in `ask exit`, or in a function that never returns; one through a function, through two, through a library in the folder; through a callback; in a function no one calls. Refused with its message, each in `tests/errors/`.
6. **`asks`, not needed:** through `print`, `heap` and `files`; through one that never returns; by calling itself; `exit`; an old `call`. No message.
7. **`asks`, true:** the warning for one never asked for; none when an old `call`, an `asm` clause or a function in the list needs it.
8. **A result that is checked:** each way to read it, no warning; each way to lose it, one: dropped, written over, destroyed by a call, the end of the function. Read on one path of two; only in the next round of a loop; two `ask`s and one test; only in another branch. None for `_`, `exit` and an old `call`.
9. **The warning for `call`:** one and several in a file, the count equal to what `upgrade` changes, and to the lines of `jp10 notes` but for two of a kind on one line; a program and two libraries; one library not reached; a program with a mistake, which shows only that; the order after other warnings.
10. **Each message** in the tables, in `tests/errors/`; the 19 changed files, and `parse_call_no_paren` as it was; each message with `call exit` in a program that uses C and in a library too. A test with a function on one side and an `ask` on the other, both ways round.
11. **`asm`:** the clause; its name not in the function's `asks`; no clause, with `syscall`, `sysenter`, `int $0x80`, one in a comment, in a string and after a `;`; a label `write` that is called.
12. **`upgrade`:** every program and library of the project, copied, libraries first. Each passes; a second run changes nothing; the instructions in the `.s` are the same as before; the text is the same but for the word `ask` and the new lines, by a script that takes them out again. Then by hand-made files: several calls on a line, `call write(` in a comment, a text and an `asm` block, a function `close`, tabs, no line end at the end, a link, a file that cannot be written, a mistake, a read-only file, a full disk, and a stop by a signal at each step: the old file or the new one, whole. `strace` shows both `fsync`s and the rename between them. What it prints, to the byte: each line it names has in the new file what it says, and the count is that of the lines; nothing is printed when the file was not changed.
13. **Old and new together:** an old program with a new library and the other way; every program of 1.4 still builds, with the same `.s` and at most the new warning.
14. **`public`, `users`, `names`, `regs`** on these, and the editor's list of words.
15. **`exit` and C:** `ask exit` refused in a program with C, as a statement, with `mov` and in a test; `call exit` there, with no warning, writing out what `printf` holds; `ask exit_group`, which does not. A library with `call exit` in both sorts of program, no warning in either; one with `ask exit`, taken in one and refused in the other, and taken when not reached; one that uses C, refused alone. `upgrade` leaves `call exit` in all of these.
16. **`jp10 asks`:** each way to ask, in `start`, in a function that never returns, in one that no one calls, in a library's function reached and not reached; an old `call`; an `asm` clause; each `not seen` line; `--check`; a library alone; a mistake; no file. For every program that the tests run, `strace` shows no system call that is not in the list, for those without C. For every program without C, the `syscall`s in the `.s` with their numbers are those of the list, by a script.
17. **`jp10 notes`:** `system call without ask`, each form, two of a kind on a line and two different ones, in a library reached and not, `exit` with and without C. `asks never asked`: the programs of point 7, each with its warning and its note on the same line. The order of all nine kinds on one line and over a file, and the count after a build.
18. **Random programs:** those of `tests/tools/` with `ask` in them, and right and wrong lists.
19. **Broken copies,** each caught: `call connect` taken for the kernel's; `ask connect` for the function's; `call exit` bound to a function `exit` in a program with C; a list not looked at through a library, or a callback; `lib/` passed on; one that never returns passed on; `exit` asked for in a list; a result counted as read when it is written over, or only when every path reads it; `_` with a warning; the warning for each call, not for each file; the warning before a mistake; `rax` not destroyed with `_`; a call of a name that is both without a warning; `ask exit` taken in a program with C, or refused in one without; `call exit` in a library with a warning, or changed by `upgrade`; `jp10 asks` without `lib/`, without `start`, without an old `call`, or with a library function that is not reached; an `asm` block it cannot see left out; one call missing from `jp10 notes`, or listed twice for a line; a name nothing asks for with a warning and no note; an `ask` before a `trap` or an `exit` that need not be listed; a change that `upgrade` does not print, or one with the old line number; no `fsync`; `upgrade` changing a comment, an `asm` block or the call of a function; an `asks` line one function too high; names listed twice; the file written when the check fails.
20. **Once, by hand:** the `.s`, the program and the map of every program, before and after the C side is changed, are the same.

### The JP10 side, in `self/`

1. `self/cparse/` gets the C side's reading. In both dumps an `ask` is written `ask LINE NAME` where a call has `call LINE NAME`, `_` as the place `drop`, and a contract has `asks NAME` for each name.
2. `ptest.sh`, `ctest.sh`: the new programs and the failing ones by themselves, and the warnings.
3. `self/asm/ask.j10` with a library, `self/asm/askc.j10` with C, and `self/asm/asknames.j10` with functions named as system calls, for `atest.sh`: the `.s`, the program and the map in all four modes.
4. `dtest.sh`: `asks`, with and without `--check`, and `notes` on every file. `upgrade` on a copy of every file, against `./jp10`: the new file to the byte, both outputs and the status, and what is left when it is stopped. `utest.sh`: `users` and `public`.
5. `fuzz.sh`: `ask` in every place it may stand, results read or not, lists with a name too many or too few, functions named as system calls.
6. `mtest.sh`: the memory and time of `upgrade` on `check.j10`. `make bench`: no number moves by more than its limit.
7. `broken.sh`: a row for each broken copy of point 19.
8. Then, in a commit of its own, `jp10 upgrade` on the files of `self/`, and each dropped result looked at by hand. In the libraries of `self/` `call exit` becomes `ask exit` by hand, as `upgrade` leaves it there.

The C side goes first, into main. It comes after `jp10 notes`, which comes after `trap`, `else if`, a call in a test and the starting values of a struct. `lib/` is upgraded in the same change, as its own warnings would show in every program.

## Decided by Ted

1. **What `lib/` asks for does not pass on to its callers.** Its functions declare their own `asks`, and `jp10 asks FILE` shows a program's whole set, for a filter later too.
2. **A missing `asks` is an error, and `upgrade` writes the lines.** It prints every change it makes.
3. **One warning for each file, with the count.** `jp10 notes` lists them all.
4. **`ask` and `asks` are not reserved.**
5. **`ask exit(0)` as well,** but not in a program that uses C. `ask` is always the kernel, so it is refused there, and the message says that `call exit` is C's exit and flushes C's output.
6. **`upgrade` changes the file in place,** by `file_replace` with `fsync`.
7. **A call of a name that is a function and a system call gets a warning,** so that a new function never takes over a call unseen.
8. **`jp10 notes` is built before `ask`,** and gets `system call without ask` from it. A name in `asks` that nothing asks for is a note as well as a warning.
9. **An `ask` on a path that ends in `trap` or `exit` is listed** in `asks`.

These follow from the nine, and are mine: `call exit` in a library has no warning, as the same library serves programs with C and without; the name and the form of `jp10 asks`; the words `asks never asked`; that a note comes once for a line; and that the warning in point 7 stays until the function is renamed.

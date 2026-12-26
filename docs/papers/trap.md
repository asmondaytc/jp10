# trap

A design paper for 2.0, of December 24, 2026. It is built, on both sides. The last section has what Ted decided.

Decided already: `trap` is always a `ud2`, in every build, and the translator never assumes it.

```
fit n, small                # n goes into a smaller type
je { trap }                 # it always fits: n is a digit
```

`trap` says "this cannot happen", and stops the program there if it does. Today such a place has a way out that does something harmless, `je { mov 0, small }`, and a mistake in the reasoning goes on with a wrong value and says nothing. Stage 12 has 45 `fit`s with a way out that cannot happen.

## How it is written

`trap` is a statement: the word, alone. It takes no value, no condition and no message. It goes wherever a statement goes, so a condition is written with what is there already:

```
if n > 9 { trap }           # traps when n is above 9
jno { trap }                # traps when the sum before it overflowed
je { trap }                 # after fit: traps when it did not fit
```

A block after a jump is skipped when the jump is taken, as always, so the jump names the good case. There is no `jo trap`.

`trap` becomes a word JP10 keeps for itself, as `rol` and `offsetof` did in 1.1. A program that has it as a name stops building. None in the project does, in `lib/`, `apps/`, `games/`, `tests/`, `learn/`, `docs/` or `self/`. It goes in the notes for 2.0.

**`ud2` becomes one too,** as `cvttsd2si` is: an instruction JP10 leaves out on purpose, with what to write instead. No program in the project has it as a name. In an `asm` block it stays allowed.

## What it does

`ud2` is an instruction the processor always refuses. Linux then ends the program with signal 4, `SIGILL`.

- **The status** is 132 in a shell, and `jp10 run` gives 132 too. The shell writes `Illegal instruction`. JP10 writes nothing: no message, no line number.
- **Where it was:** the debugger stops on the line of the `trap`, with every register and variable as it was, since `ud2` changes nothing. Without a debugger, the address in the kernel's log or a core file is in the line map.
- **It cannot be passed by.** A program that ignores or blocks `SIGILL` is ended all the same. If it has a handler that returns, the same `ud2` runs again. Tried in C, all three. A handler that sets another address to go on from can leave it. JP10 does not see that, as it does not see any signal handler.
- **Nothing is cleaned up.** What `print_text` still holds is not written, C's `exit` does not run, a `term` program leaves the terminal as it was (`reset` repairs it), and temporary files stay. For a mistake of the user, a full disk or a missing file, `call exit(1)` with a message is right. `trap` is for a mistake in the program.

## What the translator does with it

**The path ends there.** It is as after `call exit(1)`: no path goes on past a `trap`. So:

- After `fit n, small` and `je { trap }`, `small` holds its value, as the only path that goes on is the one that stored it.
- `start`, and a function declared `returns never`, may end in `trap`. A function with a result needs no `return` on that path.
- Registers a `preserve` saved need not be put back, and a register changed only on that path need not be in `changes`.
- **Variables and system calls are listed all the same.** A variable that is read or written only on a path that ends in `trap` has to be in `uses` or `changes`, and a system call asked for only there in `asks`. That is so today for a variable and `call exit(1)`, also on a line that can never run.
- A line after it, in the same block, gets the warning that it can never run.
- `trap` itself reads and changes nothing, and is in no list.

This is no assumption. The `ud2` is there, and the processor does not go past it.

**It never assumes that the `trap` is not reached.** What a C compiler does with `__builtin_unreachable` is what this must never become:

- The `ud2` is always written. So is the test before it, also when it can never be true, such as `if n < 0` with an unsigned `n`.
- Nothing is concluded from it. After `if n > 9 { trap }`, `n` is any `i64`. A `mov n, small` is still refused, `fit` still needs its `je`, and an index still gets its test with `--check`.
- No line anywhere is left out, moved or written in another way because there is a `trap`.
- A `trap` that can never be reached gets no message of its own.

**`--check` changes nothing about it.** It is a `ud2` with status 132, not a message with status 101. One thing follows from a rule of today: `--check` tests signed overflow only where the program does not. `add 1, n` with `jno { trap }` is tested by the program, so it ends in the `ud2` in both builds.

**The test build** writes the same `ud2`. It is not a broken contract, which has status 99.

## What is written to the `.s`

One line, for each `trap` in the source:

```
	ud2
```

- It is two bytes, `0f 0b`. It has no operand and no suffix.
- **No label and no name is invented**, nor any text. The labels around it are those of the block it is in.
- Before it there is a `.loc` for its line if the instruction before was of another line, as for every instruction.
- What follows is as after a call that never returns. When `trap` is the last statement of a block, no jump over the `else` is written, and no putting back at the end of a `preserve` block.
- A function that ends in `trap` still has its `.LNAME_exit:` and `ret`, as one that ends in `call exit(1)` has. `start`, and a function that `returns never`, have neither.
- A `trap` after a line that already leaves the block gets the warning, and is written.

This function, which has `returns rax i32` and `changes r11`,

```
function small {
    regs rax s : i32

    fit n, s
    je { trap }
    return s
}
```

gives

```
small:
	.cfi_startproc
	movslq	%edi, %r11
	cmpq	%r11, %rdi
	jne	.Lsmall_fit1
	movl	%r11d, %eax
.Lsmall_fit1:
	je	.Lsmall_skip1
	ud2
.Lsmall_skip1:
.Lsmall_exit:
	ret
	.cfi_endproc
```

All but the `ud2` is what `jp10 asm` shows today with a call in its place. Run by hand: with 5 it returns 5, and with 4294967301 it ends with 132.

**The line map** needs nothing new. The `ud2` is an instruction, so its line has a `line` entry, two bytes long if nothing else is on that line: `line 401012 401014 1 17`. No new kind of entry, and no new version.

**From the address to the line,** for a later `jp10 at PROGRAM ADDRESS`. A `trap` prints nothing, but its address is known afterwards, from a core file, a debugger or the kernel's log, and the map turns it into a line. What that command needs is there already:

- The address is that of the `ud2` itself, not the one after it, so it is looked up as it is. (The address a call returns to is the one after the call, and is looked up less 1.)
- JP10's programs are at fixed addresses, with C too, so nothing is subtracted from it.
- The `line` entry whose range holds it gives the file and the line, and the `func` entry the function.
- The program's build ID must be the map's `id`, or the map is of another program. The checksum in `file` says whether the source is still the one it was built from.
- In a part of an `asm` block that has no labels, and after a block that left a section open, the map gives the first line of that block, or nothing. An address outside every `func` is not JP10's.

The command itself is not part of this paper.

## The messages

**New.** `trap` needs none of its own, but this one for who writes the processor's name. It is the message of the left-out instructions, and `ud2` one more line in their list (`instead_of` in `src/parse.c`):

```
FILE:LINE: error: ud2 is not part of JP10
    Use trap, which is that instruction.
```

**Of today, now also for `trap`:**

| Written | Message |
|---|---|
| `trap 1`, `trap()`, `trap "no"` | `expected the end of the line after trap, found ...`, and `Put each statement on a line of its own.` |
| `call trap()`, `mov trap(), x` | `trap is not a function`, and `Write it as: call exit(0)` |
| `jo trap` | `expected {, loop, break or continue after jo, found 'trap'`, and `A jump goes past a block, as in: jo { ... }` |
| `trap` or `ud2` as a name | `trap is a word JP10 keeps for itself`, and its second line |

**Changed,** as a path may now end in a `trap` too. The first lines stay. The new second lines:

```
FILE:LINE: error: start can reach its closing }
    start never returns: every path must end in trap, or in a call declared returns never, such as: call exit(0)
```
```
FILE:LINE: error: NAME can reach its closing }
    NAME is declared returns never: every path must end in trap, or in a call declared returns never, such as: call exit(1)
```
```
FILE:LINE: warning: this line can never run
    The lines before it always leave the block: a break, a continue, a return, an exit, a trap or a loop that never ends.
```

**Once `ask` is built,** the two about a closing `}` say `in a call or an ask declared returns never`, and `ask exit` where they have `call exit`. The paper on `ask` has them as they are then, with the tests that change.

Messages that suggest `call exit(1)`, such as that of a `fit` without its `je`, stay: for most programs it is the better advice.

## asm blocks

- **`trap` in an `asm` block** is not this statement. The block goes to `as` as it is, and `as` has no such instruction: `as could not assemble this line: no such instruction: 'trap'`. That is so today.
- **`ud2` in an `asm` block** works, as today, though it is a kept word outside. The translator does not read the block, so for it the path goes on: `asm { ud2 }` does not let `start` end there.
- **A block after a `trap`** in the same block of code gets the warning, and is written.
- **A jump in an `asm` block to a label after a `trap`** is not seen, as no jump in one is. The lines after the `trap` still get their warning.
- **A block that leaves a section open.** A `trap` after it goes where the block left off, as any instruction does, and the line map has no label there.
- A macro called `trap` that a block defines is only for `asm` blocks. The statement is always written as `ud2`.

## The tools around it

- **`jp10 regs`** shows the registers before a `trap` as before any line. After it there is no state, as after an exit.
- **`jp10 names`, `users`, `where`, `public`** need nothing: `trap` is no name.
- **`jp10 header`** writes a field or an argument named `trap` as `trap_`, and `ud2` as `ud2_`, and lists a C function of that name as left out, as with every word JP10 keeps. It asks the same list.
- **The editor:** `trap` and `ud2` in the list of keywords of `syntax.lua`, at the places they have in `src/parse.c`: `trap` after `offsetof`, `ud2` after `cvtss2si`. `tests/editor` compares the two lists. The debugger's panel says `Illegal instruction` at the line already.
- **`jp10 learn`** does not change. C with `__builtin_trap` is not written in JP10 today (`the code runs past the end of the function`), and stays so. It could be `trap` later.

## The documentation

- `docs/reference.md`: a section beside `if` and the jumps, the words JP10 keeps, `returns never`, and in section 25 that a `trap` leaves the terminal as a crash does.
- `docs/cheatsheet.md`: a line beside `fit`. `docs/ai-start.md`: trap 1 shows `fit` with `je { call exit(1) }`; one line on when `trap` is right instead.
- `PLAN.md`: chapter 4, the open entry under "For 2.0", and the notes for the version.

The `fit`s of stage 12 are not changed with it. That is work of its own: each needs its reasoning read again.

## The tests

### The C side, in `tests/`

1. **The form,** in `tests/forms/`: `trap` is `ud2`, alone and in each kind of block: `if`, both sides of an `else`, after each conditional jump, a loop, and a `preserve`.
2. **Programs that trap,** plain, with `--check` and in the test build: after a `fit` that does not fit, after an overflow, in an `if`, in a function called from another, in a library, in a program that uses C, and in one that ignores `SIGILL`. Each ends with 132, writes nothing, and what was written before is there.
3. **Programs that do not,** beside each of them: the same with good values gives the right result.
4. **`jp10 run`** gives 132.
5. **Never assumed:** `if n < 0 { trap }` with an unsigned `n` is in the `.s`, test and all: the number of `ud2`s is the number of `trap`s. After `if n > 9 { trap }`, `mov n, small` is refused, and an index of `n` has its test with `--check`.
6. **The path ends:** `start` and a `returns never` function that end in `trap`; a function with a result; `small` read after `fit` and `je { trap }`; a register not put back on that path only. And refused, when the `trap` is on one path only. A variable read, and one written, only on the path of a `trap`: refused if not listed, and no warning if listed. A register changed only there: taken without.
7. **Failing programs,** in `tests/errors/`: `ud2`, `trap 1`, `call trap()`, `jo trap`, and `trap` and `ud2` as the name of a constant, a function, a register's name and a loop.
8. **Warnings,** in `tests/warnings/`: a line after `trap`.
9. **Changed `.expected` files:** `check_never_reaches_end`, `check_no_exit`, `check_empty_start`; `after_break`, `after_continue`, `after_exit`, `after_endless_loop`.
10. **`regs`:** the register check and `jp10 regs` agree on the new programs, as section 19 does for all.
11. **The line map** of one of them, with `tests/mapcheck.sh`. **gdb** stops at its line.
12. **Broken copies,** each caught: `trap` written as nothing; as `int3`; left out with `--check`; the path going on after it; a jump over the `else` written after it; the test before it left out; a variable on its path not looked at; `ud2` taken as a name, or refused in an `asm` block.
13. **Once, by hand:** the `.s` of every program in the project, before and after, is the same.

### The JP10 side, in `self/`

1. `self/cparse/` gets the C side's reading. Both dumps write `trap LINE` for it, in the form of a `restore` without a list.
2. `ptest.sh` and `ctest.sh` take the new programs, the failing ones and the warnings by themselves.
3. `self/asm/trap.j10`, with every block of point 1 of the C side, a `trap` in a library, one after an `asm` block that leaves a section open, and one in a program that uses C, for `atest.sh`: the `.s`, the program and the map in all four modes.
4. `dtest.sh`: `run` of a program that traps gives 132 and the same output as `./jp10`. It has one with `ud2` in an `asm` block already.
5. `fuzz.sh`: `trap` among the statements it makes.
6. `broken.sh`: a row for each broken copy of point 12.

It comes after starting values for structs, and before `else if`. The C side goes first, into main. `self/` does not use `trap` in its own source until main is merged into `selfhost`.

## Decided by Ted

1. **The path ends at a `trap`,** as after `call exit(1)`. "Never assumes it" means that the translator never assumes a `trap` is not reached.
2. **`trap` is a word JP10 keeps for itself.**
3. **`ud2` outside an `asm` block gets a message that points to `trap`.** Inside one it stays allowed.
4. **`--check` stays silent about it.** The `ud2` is the same in every build.
5. **`ud2` is a kept word,** like the other left-out instructions. `asm` blocks may still use it.
6. **What a path that ends in `trap` or `exit` asks for has to be listed** in `asks`, as a variable has to be in `uses` or `changes`.

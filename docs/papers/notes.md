# jp10 notes

A design paper for 2.0, of December 24, 2026. Both sides are built, the JP10 one behind a switch until the two are compared. The last sections have what was settled while building it, and what Ted decided.

Decided already: after a build there is only a count, `5 notes`. `jp10 notes FILE` lists them, one to a line, as `file:line: kind: name`. There are seven kinds, and two more come with `ask`: functions never called, library functions brought in but unreached, names in `uses` never read, names in `changes` never written, data never read, names in `regs` and `stack` never used, and libraries used but unneeded. It reports only, and changes nothing.

```
$ jp10 build count.j10
3 notes
$ jp10 notes count.j10
count.j10:2: data never read: total
count.j10:4: function never called: helper
count.j10:6: changes never written: rcx
```

A note is not a mistake, and not a warning. It says that something is there and has no use in this program. Whether it should go is for the programmer.

The numbers in this paper come from a trial version, made outside the project and thrown away. It read 167 programs of the project and of `self/`.

## The kinds

The words are these, to the letter:

| Kind | Name | Line |
|---|---|---|
| `function never called` | the function | its declaration, in `functions` |
| `library function unreached` | the function | its declaration, in the library's file |
| `uses never read` | the variable | where the list has it |
| `changes never written` | the register or variable | where the list has it |
| `data never read` | the variable | its declaration, in `data` or `buffers` |
| `name never used` | the name | its line in `regs` or `stack` |
| `library unneeded` | the library | the `use` line |

**With `ask` come two more.** `asks never asked`, below, stands after `changes never written`. `system call without ask` names a system call that is still made with `call`, `mov`, `return` or a test and no `ask`. Its rules are in the paper on `ask`, and it stands last.

**In which files.** The program's file, and every library in the program's folder that it ends up with. The files that come with JP10, in `lib/`, are left out: nobody is to change them because of one program. A `use print` that is not needed is in the program's own file, so it is listed.

### function never called

A function of the program that `start` does not reach: not itself, and not through the functions it calls.

- So a function that only an uncalled one calls is listed too, and so are two that only call each other, or one that only calls itself.
- A callback handed to C counts as called where it is handed over.
- A function an `asm` block names counts as called, if the block is in a function that is reached. A name in the block's `asks` is a system call, and not a function. If such a block, in a function that is reached, has a `\` or an `.include`, it may make names of its own. Then every function counts as called, as every text stays in for such a block today.
- `start` is never listed.
- These functions go into the program today, and still do.

### library function unreached

A function of a library in the program's folder, public or private, that the program does not reach from `start`.

- It is not in the program: only what is reached goes in, as today. The one exception is a library function that only an uncalled function of the program calls. That one is in the program, and is listed too. Its lists and its names are looked at as well, as it goes into the program and gives its warnings.
- **Another program may use it.** `xdemo` has 7, and `jpterm` reaches all of them. This kind is the only one that is about this program and not about the file.
- **Not for `lib/`.** Every program that uses a library of JP10 leaves functions of it unreached: 89 of the 167 programs do, from 2 to 103 functions, 37 on average. A program with `use print` alone would have 24 or more notes, and the count would say nothing.
- A `c` line of a description file has no body, and is never listed.

### uses never read, changes never written

What two warnings of today find: `rate is in the uses of f, but f never reads it`, and `rcx is in the changes of f, but f never changes it`. The rules are those of the warnings, to the letter, so the two can never disagree:

- a name in both lists that is never read gives the warning about both lists, and no note;
- a register that `preserve` or `restore` puts back was written, so it has its own warning, and no note;
- what a called function uses or changes counts for the caller, but inside a circle of calls only what is really touched (below);
- the lists of an `asm` block are trusted, and give no note;
- in a library, only for functions the program reaches. For these, and for `name never used`, that is from any function of the program, called or not, as for the warnings: what goes into the program;
- **a register in the `changes` of a library's function gives no note,** as it gives no warning, in a library that is used and in one named alone. A library may reserve a register for later: its callers then keep nothing in it, and a later version can use it without breaking them. A variable in the `changes` of a library, and one in its `uses`, do give one: they are the library's own, and no caller is held to them.

**The warnings stay.** They are printed by `check`, `build`, `run` and `asm` as today, and the note is counted as well.

#### Functions that call themselves, and each other

*Built for the two warnings on December 25, 2026. The notes follow the same rules.*

When `f` calls `g`, what `g` lists counts for `f`. When `g` calls `f` as well, each list would be the reason for the other, and an entry that nobody needs would never be found. So such functions are looked at together.

- **A group** is every function that can reach the others and be reached by them, through calls, inside one file. A function that calls itself, and one in no circle, is a group of one. These make a path from `f`: a `call`, a `mov` or a `return` with a call, a call in a test, and a callback of the program handed to C. A call of a function that never returns makes none.
- **What a function does itself counts:** its instructions, its `asm` blocks, and its calls out of the group, with all that those functions list.
- **A call inside the group,** of the function itself too, counts for less. Its own work does count: loading an argument into its register, unless it is there already; making one wider in its register; the `r11` that carries one between an `xmm` register and a whole-number one; and the register the result comes back in. What the called function *lists* counts only where that function was found to touch it.
- **It is worked out from below:** first what each does itself, then what comes through the calls inside the group, again and again, until nothing is added. This is for registers in `changes`, for variables in `changes`, for variables in `uses`, and with `ask` for the system calls in `asks`, each apart. What is left over is not needed, and all of it can come off together.
- **What is an error stays one.** An entry that a called function lists has to be in the caller's list, inside a group as anywhere else.
- **A register that `preserve` or `restore` puts back** gets that warning as before, when it is touched at all. When it is not, it gets this one.

**The words.** The first line of each warning is as always. The second names every function of the group that has the entry without need, as the program is refused when only one list loses it:

```text
rcx is in the changes of even, but even never changes it
    Remove it from the lists of even and odd together, as they call each other.
total is in the changes of even, but even never changes it
    Remove it from the lists of even and odd together, as they call each other, or move it to uses if even only reads it.
rate is in the uses of even, but even never reads it
    Remove it from the lists of even and odd together, as they call each other.
```

- The names are in the order of the file: `X and Y`, `X, Y and Z`, `W, X, Y and Z`. With more than four, the first four and how many are left: `f1, f2, f3, f4 and 3 more`.
- When only one function of the group has it without need, the line is today's: `Remove it from the list.`

**The order.** A group of one gives its warnings where it always did. A larger group gives them when the last of its functions has been checked: function by function in the order of the file, and for each its `uses`, then the variables in its `changes`, then its registers. A program with a mistake stops at it, so a group that is not finished says nothing. In a library, each function keeps its own warnings until the program is known to reach it.

The tests are `tests/warnings/changes_self_call_args.j10`, `changes_mutual.j10` and `tests/lists/`: `random.awk` writes functions in circles, and works out by paths what may come off.

### asks never asked

It comes with `ask`, and not before. A system call in the `asks` of a function that the function never asks for: `count.j10:8: asks never asked: write`. The name is the system call, and the line is where the list has it.

The rules are those of the warning in the paper on `ask`, `NAME is in the asks of F, but F never asks for it`, to the letter. The warning stays, and the note is counted as well, as for `uses` and `changes`.

**Functions that call each other** follow the rule for groups above. A name in `asks` counts where the function asks for it itself, or calls a function outside the group that lists it. A call inside the group counts only where the called function was found to ask for it. So when `even` and `odd` call each other, both list `close` and nobody asks for it, both are listed, and each warning names both lists. Its second line is that of the paper on `ask`: `Remove it from the lists of even and odd together, as they call each other.  What JP10's own libraries ask for is not listed.`

### data never read

A variable in `data` or `buffers` that no function reads.

- **Reading** is what the instruction does with it: the source of a `mov`, either side of a `cmp` or of a test, an argument, an index, a pointer that is followed.
- **Its address counts as read:** `lea total, p`, or an array passed to a function. Nothing follows where the pointer goes. So a buffer that is only filled through a pointer is not listed.
- **Changing it does not count by itself.** `add 1, total`, `inc total`, `dec total`, `neg total`, `xor` or `shl` read it only to write it again. So a counter that nobody looks at is listed.
- **Changing it counts when a jump tests the flags,** as the jump looks at the result. That is for every instruction that sets them: `add`, `sub`, `inc`, `dec`, `neg`, `and`, `or`, `xor` and `imul`. And for every jump that may follow it, `jo` and `jno` too: `dec left` and `jne { ... }`, `sub 1, left` and `jl break`. It need not be the next line: the register check already knows, at each jump, which instruction set the flags it tests, and that one is marked. One jump on one path is enough. With `--check`, the tests `jp10` itself adds are no jump of the program, and do not count.
- **In an `asm` block,** a name in its `uses` or `changes`, or in its lines, counts as read. With a `\` or an `.include` in a block, everything does. This holds for a block in any function, reached or not, as any read does.
- **A read in any function counts,** called or not, in the program as in a library. So `data never read` is true of the file as it stands.
- **A public variable of a library is not listed,** as another program may read it. `record_path` in lightwall's `wallopts.j10` is one that `walltext` never reads and `lightwall` does.
- It is there because it is written, often. Then the writes have to go with it.

### name never used

A name in the `regs` or the `stack` of a function that nothing in the function names again: `jppty.j10:88: name never used: rest`. The words are the same for both, and the line shows which it is.

- **Any use counts:** read or written, in an address, with `lea`, one field or one item of it, in `NAME.len`, and as a whole word in the lines of an `asm` block. A `\` or an `.include` there makes no name used.
- **A register is not its name.** `preserve r12` and the `reads` and `changes` of an `asm` block have registers, and say nothing about the names in them. So `all` in `r12`, in `mdscroll.j10`, is listed though its function preserves `r12`.
- **One exception: the register an `asm` block `returns`.** It has to have exactly one name in `regs`, or the program is refused. So that name is used.
- **A character or a string is never a use.** In `if was = 'm'` stands a character, and in `g_object_set(o, "weight", ...)` a text, not the names `m` and `weight`. A comment is none either. Only the lines of an `asm` block are read as whole words.
- **Only a name of its own.** The arguments and the result belong to the contract, and are not listed.
- **Two names for one register** are looked at apart. The register may well be in use under the other.
- **In a library** only functions the program reaches, as for `uses` and `changes`. In `jp10 notes LIBRARY`, every function of it.
- **In `stack` it costs room** in the frame, and with a large array much of it. Written and never read is not listed, in either: the checker does not know what a pointer to it does.
- **In `regs` it costs nothing in the program.** But a name that is there and unused says that something is kept which is not. And when a `mov f(...), y` becomes a call in a test, this finds the `y` that is left.
- **Counted by a script on December 25, 2026:** in `regs` 46 in `apps/`, 2 in `games/`, 36 in the programs of `self/`; in `stack` 1 in `apps/`, 28 in the programs of `self/`, and 11 in the test files of `self/asm/`. In `lib/`, which is not listed, 7 in `regs`.

### library unneeded

A `use` line that could go: none of the library's public names stands anywhere in the file, and no other library the file names needs it.

- **A name** is a function, a callback, a `const`, a `struct`, a variable or a text. Anywhere is anywhere: in a type, a sum, a list, or a function that is never called. For `print`, `print(...)` and `eprint(...)` count.
- **The lines of an `asm` block count,** as whole words. A `\` or an `.include` makes no library needed.
- **A name of the file's own counts too:** an argument, a result, a name in `regs` or anything else that is spelled like a public name of the library. Then a note is missing, and none is wrong.
- **A comment, a character or a string does not count.**
- **What only looks like one does not count:** the name of a field, where a struct declares it, after a `.`, in `offsetof`, and before the `=` of a starting value; and the name of a system call, after `ask` and in `asks`. So `{ size = 1 }` does not need a library that has a constant `size`, and `ask connect(...)` none that has a function `connect`.
- **In the program's file,** a library that another library of the program uses is needed, since a program must name every library it ends up with. So with `use strbuf` and `use heap`, and neither used, only `strbuf` is listed. When its line is gone, `heap` is.
- **In a library's file,** only the library's own names count, as a library need not name what its libraries use.
- **A library without any public name** is not listed: it may be there for its `link` line.
- So each line listed can be taken out alone, or all of them at once, and the program still builds. If that leaves a library in the program that no `use` line of a library asks for any more, the next `jp10 notes` says so.
- **Tried:** all listed `use` lines were taken out of `jpterm` (23), `mdedit` (11), `lightwall` (12) and `walltext` (4). All four built, and each program was the same to the byte.

## What is printed

### jp10 notes FILE

- **On standard output,** one line for each note, and nothing else: `FILE:LINE: KIND: NAME`. No heading, no count, no advice. `FILE` is written as in a warning: as given on the command line, and for a library with the folder of the program in front.
- **The order:** the program's file first, then its libraries in the order the translator has them, each after the libraries it uses. In a file by line. For one line, in the order of the table above; in `changes`, registers before variables, each as written.
- **Each is listed once,** also when several libraries use the same file. So the same system call without `ask`, twice on one line, is one note.
- **No notes:** nothing is printed. The exit status is 0, with notes or without.
- **Warnings are not printed.** `jp10 check` has them.
- **A mistake in the program** gives the message of `jp10 check`, on standard error, status 1, and no notes. All of the program is checked before the first line is printed.
- **Nothing is written to disk,** and no `as`, `ld` or `gcc` is started. The C libraries need not be installed.

**`jp10 notes LIBRARY`** is taken, as `check` takes one:

- `function never called`: a private function that no public one reaches. A library's own public functions are what is called from outside.
- `uses`, `changes`, `data never read` and `name never used`: as above, for every function, public or private, called or not. Of `changes`, only the variables. `library unneeded`: for its own `use` lines.
- `library function unreached`: never, as there is no program.
- Libraries it uses are not listed. A library of JP10 is taken too when it is the file named.

**Too many or too few words** give the usage text, status 2. It gets one line, straight after `jp10 public`. The lines that `ask` adds come after it:

```
       jp10 notes FILE                         what the program has and does not need
```

`--check` before `FILE` gives the message of today, with status 1:

```
jp10: error: --check works with build, run and asm, not notes
    Write it as: jp10 build --check FILE
```

This is the text until `ask`, whose paper adds `asks` to the commands in it.

A file that does not end in `.j10`, or is not there, gives the messages of `jp10 check`. **No new message is needed.**

### After a build

`jp10 build` prints one line on standard error, the last one, after any warnings and when the program is in its place:

```
5 notes
```

- One is `1 note`. With none, nothing is printed, as today.
- It is the number of lines `jp10 notes` prints for the same file.
- **`build --check` and the test build** print the same number. The libraries they put in the place of others are JP10's own, and those are not counted.
- **`run`, `check` and `asm` print no count,** and neither does the profiler's `jp10 time`. What `run` shows is the program's.
- **A build that fails** prints none.
- The exit status does not change.

## What is written to the `.s`

Nothing changes: not the `.s`, not the program, not the line map. No label is made. What a note names is in the program or not exactly as before: an uncalled function goes in, and a library's unused data too.

## asm blocks

A block's lines are read for names only as the texts are looked for today: a whole word that is the name. That can miss nothing, but it can count a name that only looks like one, such as a label `total:` in a block. Then a note is missing, and none is wrong. A register in the block's `changes` that its lines never write is not listed.

**One name in two files.** A private function or variable of a library may be named as one of the program, or of another library. A block that has the name counts for every one of them, in all files that can have notes. `tools.helper`, as the assembly calls one of the library `tools`, holds the word `helper`.

## With the other features of 2.0

- **`ask`:** it comes after this, and adds its two kinds itself. An old program then has a note for each system call it makes with `call`, until `jp10 upgrade` has changed it.
- **Struct starting values:** a text a field points to is no variable. A variable is read when one of its fields is.
- **`trap`:** what stands after it on a path is still read as part of the function. A call there counts.
- **A call inside a test** counts as any call, with its arguments.
- **`else if`:** its warning for chains stays a warning. It is about how something is written, not about something without a use.

## What it says of the project today

130 of the 167 programs have none, and 37 have some: 6 in `apps/` and `games/`, 3 in `self/`, and 28 small test and example programs, with 1 to 14 each. The largest that are not tests:

| Program | Notes | never called | unreached | never read | unneeded |
|---|---|---|---|---|---|
| `self/check.j10` | 35 | 5 | 27 | | 3 |
| `apps/jpterm/jpterm.j10` | 27 | | 3 | 1 | 23 |
| `games/lightwall/lightwall.j10` | 14 | | 2 | | 12 |
| `apps/mdedit/mdedit.j10` | 12 | | | 1 | 11 |
| `games/lightwall/walltext.j10` | 9 | | 5 | | 4 |

- Never called in `self/check.j10`: `loading`, `find_lib`, `place_cond`, `known_size` and `loop_state`.
- Never read: `first_code` in `xkeys.j10`, line 42, and `closed` in `mdwindow.j10`, line 38. Both are only written.
- Only one program has a name in `uses` or `changes` that it does not need, two in `self/asm/keep.j10`: the warnings have seen to the rest.

The trial counted every `dec` as a read, and no `add` or `sub` with a jump, so a count may move by a few. It did not know the kind `name never used`, which adds its own. None of it is changed by this work.

## The acceptance examples

The trial found these. They stay in the project as they are, until the real tool has found them. It is done when `jp10 notes` lists every one, in both translators. Only then are they cleaned up, and never before.

**Two variables that are written and never read:**

```
apps/jpterm/xkeys.j10:42: data never read: first_code
apps/mdedit/mdwindow.j10:38: data never read: closed
```

**The `use` lines.** 50 notes in four programs. `walltext` has the four of `wallsay.j10` that `lightwall` has too, so they are 46 lines in 10 files:

| Program | File | Lines and libraries |
|---|---|---|
| `jpterm` (23) | `apps/jpterm/xconn.j10` | 20 `print`, 23 `strbuf` |
| | `apps/jpterm/xwin.j10` | 22 `print`, 23 `heap`, 24 `files`, 25 `strbuf`, 30 `jpcaps` |
| | `apps/jpterm/jpselect.j10` | 20 `print`, 22 `files`, 23 `strbuf`, 24 `strings`, 25 `xsyms`, 26 `jpcaps`, 30 `jpwide` |
| | `apps/jpterm/xclip.j10` | 22 `print`, 24 `files`, 25 `strbuf`, 26 `strings`, 27 `jpglyphs`, 28 `jpfont`, 29 `xsyms`, 30 `jpcaps`, 31 `xkeys` |
| `mdedit` (11) | `apps/mdedit/mdfile.j10` | 12 `strings` |
| | `apps/mdedit/mdlive.j10` | 23 `strbuf` |
| | `apps/mdedit/mdtext.j10` | 15 `strbuf`, 16 `sort` |
| | `apps/mdedit/mdwindow.j10` | 12 `strings`, 13 `strbuf`, 15 `sort`, 16 `files`, 17 `markdown`, 20 `mdundo`, 22 `mdlook` |
| `lightwall` (12) | `games/lightwall/wallsay.j10` | 10 `strings`, 11 `heap`, 12 `files`, 13 `strbuf` |
| | `games/lightwall/walldraw.j10` | 15 `print`, 16 `strings`, 17 `heap`, 18 `files`, 19 `strbuf`, 21 `walldrone` |
| | `games/lightwall/wallsound.j10` | 12 `wallgrid`, 13 `walldrone` |
| `walltext` (4) | `games/lightwall/wallsay.j10` | the same four |

The line numbers are those of `842317f`. If one of these files is changed for another reason first, the numbers move and the names stay.

## The tools around it

- **The editor** shows what `jp10 build` prints in its output panel, so the count appears there, before its own line `built NAME`. It looks for `FILE:LINE:` in it, which the count has not. A key that lists the notes can come later: the lines have the form its panels open.
- **`make`** and scripts that build programs see one more line on standard error. A test that wants nothing there from a build must have a program without notes.
- **`jp10 names`, `users` and `public`** do not change. `users NAME` answers the next question: whether another program calls a library function that is unreached here.

## The documentation

- `docs/reference.md`: the command in section 24, and a short section with the kinds. `docs/cheatsheet.md`: one line.
- `docs/getting-started.md`: what `2 notes` after a build means.
- `PLAN.md`: the table of commands, chapter 5 beside `uses` and `changes`, and the notes for the version.
- The programs in `docs/` whose build is shown must have no notes, or show the count. `ai_start.j10` has 2, `cheatsheet.j10` and `decimals.j10` one each.

## The tests

### The C side, in `tests/`

1. **Each kind,** in `tests/notes/`, a program with its `.expected`: the whole output to the byte, standard error empty, status 0.
2. **Never called:** a chain of three; two that call each other; one that calls itself; a callback handed over, and one that is not; one that only an `asm` block names; a block with `\`.
3. **Unreached:** a public and a private one; one that only an uncalled function calls; a function of `lib/` left out; a description file of the program's own.
4. **uses and changes:** the programs of `tests/warnings/` for the two warnings give a note for each warning, on the same line; the others there give none of these kinds. Several names on one line, registers and variables mixed, in the order written.
5. **Data:** one row for every instruction that writes, on a variable nothing else touches, listed; each way to read, not listed: `mov`, `cmp`, `test`, a test of an `if`, an argument, a returned value, an index, a pointer followed, `div`, `lea`, an array passed, an `asm` block. Each of the nine that set the flags, on a variable nothing else touches: alone, listed; followed by a jump, not; by a jump after a `mov`; by a jump on one of two paths; by a `cmp` before the jump, listed. A variable read only in an uncalled function. A public and a private one of a library.
6. **Names in `regs` and in `stack`,** each point for both: one never named, listed; one only written, only read, only in an address, only as what an `asm` block `returns`, only in its lines: not. One whose register stands only in `preserve`, or in the `reads` or `changes` of a block: listed. Two names for one register, one of them unused. In `stack` also an array and a struct, used only with `lea`, only by an item, only by a field: not listed. An argument and a result that nothing uses: not listed. In a library, reached and not. And a name that stands again only in a character, in a string or in a comment: listed. The first is `m` in `csi`, `apps/jpterm/jpscreen.j10:2041`, with `if was = 'm'` in line 2065, which the script that counted took for a use; the second is `weight` in `apps/mdedit/mdstyle.j10:188`. Both stand in the output of `jp10 notes` for `jpterm` and `mdedit`.
7. **Libraries:** needed for one name only, for each sort of name: a function, a `const` in a sum, a `struct` in a type, a variable in a list, a text, `print(...)`. Needed only by another library. `strbuf` and `heap`, before and after. One in a library's own `use` lines. One without public names. Listed all the same: a library whose public name stands in the file only as a field, in each of the four places. With `ask`, also one whose function has the name of a system call that is only asked for.
8. **Taking out is safe:** a script takes out each listed `use` line and each listed name of `regs` and `stack` alone, then all, and builds. The program is the same to the byte. After a name from `stack` it may differ, as the frame is smaller: there it has to build, and to pass the tests of its program. For every program of the project.
9. **The count:** `5 notes`, `1 note` and nothing, on standard error, after the warnings; in all four builds the same, and equal to the number of lines of `jp10 notes`. None from `run`, `check`, `asm` or a failed build.
10. **A library** on its own, and one of JP10. The order over three files. One library used by two others, once.
11. **Mistakes:** a program that does not check: its message, status 1, and nothing on standard output. No file, a wrong name, `--check`, too many words.
12. **It changes nothing:** the folder is the same before and after, to the byte and the time. It works with no `as`, `ld` or `gcc` to be found.
13. **Broken copies,** each caught: an uncalled function's calls counted as reached; an unreached one of `lib/` listed; the address of a variable not counted as read; `inc` alone counted as read; `add` and a jump not counted; only a jump on the very next line counted; a jump that tests a later `cmp` counted for the `add` before it; a library another one needs listed; a name in a type not counted; a field's name counted; an argument listed as a name never used; one in `stack` not looked at; one used only with `lea` listed; a register in `preserve` counted as a use of its name; the name of what an `asm` block `returns` listed; one in a character or in a string counted as a use; the count made before the build is done; the count on standard output; the order by name instead of by line; a warning printed by `jp10 notes`.
14. **The acceptance examples:** every line of the section above is in the output of `jp10 notes`, for the four programs. When they have been cleaned up, copies of the files as they are now would be needed to go on testing this. They are not kept: points 1 to 8 have each kind.
15. **Once, by hand:** the `.s`, the program and the map of every program in the project, before and after, are the same.

### The JP10 side, in `self/`

1. `self/` has the command and the count, with the walk that already marks the functions a program reaches.
2. `dtest.sh`: `jp10 notes` for every program and library the gate has, against `./jp10`: standard output, standard error and status the same. The count after a build, in the four modes. The acceptance examples, from `self/check` too.
3. `ctest.sh`: `notes` on the failing programs, with the messages of `check`.
4. `fuzz.sh`: functions that nothing calls, variables that nothing reads and `use` lines that nothing needs among what it makes, and the notes compared as well.
5. `mtest.sh`: the memory and the time of `notes` on `check.j10`, the largest program there is.
6. `broken.sh`: a row for each broken copy of point 13.

The C side goes first, into main. It comes after starting values for structs, `trap`, `else if` and a call in a test, as it has to know what they read and call. It comes before `ask`, whose warning sends people to `jp10 notes`. So the acceptance examples are found before `jp10 upgrade` moves any line.

With `ask`, in the same change: a program for `asks never asked` in point 1, one with several names on a line in point 4, `asks` lines in what `fuzz.sh` makes, and two broken copies, the kind left out, and a name counted that a called function asks for.

## Settled while building it

On December 25, 2026, from the review of the papers. Ted asked for it to be as `self/` does, unless there was a reason against it.

1. A register in the `changes` of a library is no note, as it is no warning.
2. "Reached" is from `start` for `library function unreached`, and from any function of the program for the lists and names of a library.
3. `jp10 notes LIBRARY` looks at the names of every function.
4. A `\` or an `.include`: for functions in a block that is reached, for data in any block, and never for names in `regs` and `stack` or for libraries.
5. What "anywhere in the file" takes in, for `library unneeded`.
6. A name that two files have counts in both.
7. `asks` follows the rule for groups.
8. Not in the review: a register in `preserve`, or in the `reads` or `changes` of a block, is no use of its name, as in `self/`. The paper said it was, but the counts it gives (46 and 1 in `apps/`, 7 in `lib/`) are those without. The name of what a block `returns` is used, which `self/` did not have: without it the program is refused.

## Decided by Ted

1. **Functions of `lib/` are not listed as unreached.** Only libraries in the program's own folder count.
2. **The two warnings stay warnings,** and are notes too.
3. **The count comes after `jp10 build` only,** not after `run`, on standard error.
4. **`buffers` belong to "data never read",** under the same kind.
5. **Arithmetic followed by a jump that tests its flags is a read,** whatever the instruction. Without such a jump it is none, so a forgotten counter is listed.
6. **The trial's findings are the acceptance examples,** and are not fixed before the real tool has found them.
7. **A name in `asks` that nothing asks for is a note too,** and stays a warning.
8. **A name in `regs` or `stack` that nothing uses** is a kind of its own, one for both: `name never used`.

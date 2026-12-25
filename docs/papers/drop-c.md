# self/check without C

A design paper for 2.0, of December 25, 2026. Nothing in it is built. The last section has what Ted decided.

Decided already: `self/check` stops using C before 2.0 is released. To consider: a guardian, a parent that blocks the signals, waits, and removes the work folder however the child that does the work has ended. **It is what this paper proposes,** and it was tried: see "The trial".

## Why

- **2.0 has to start with `as` and `ld` alone.** Each release has the `.s` of `self/check`. A program that uses C also needs gcc, or C's own files, to be linked.
- **`ask exit`** is refused in a program that uses C. So `call exit` stays in all of `self/`, 516 places in the count of the paper on `ask`.
- **Contracts get shorter.** C may destroy all 16 `xmm` registers, so they stand in the `changes` of what calls it, and of what calls that.

Nothing changes for who uses it: not a message, not a status, not a byte that is written. `./jp10` stays as it is, with its own way of doing this. So the gate goes on comparing two that work differently.

## What there is today

`self/sh.j10` declares 15 functions of C, called in 25 places. Twelve are simple:

| Of C | Places | Instead |
|---|---|---|
| `execl` | 1 | `run_exec` of `lib/process`, with the list `/bin/sh`, `-c`, the command |
| `system` | 1 | "Running the program", below |
| `getenv` | 2 | `env_text` reads the list Linux gives a program after its arguments |
| `strerror` | 1 | `error_text` of `lib/files`, with the words it lacks |
| `atoi` | 4 | `number_of`, a function of `drive.j10` |
| `mkdtemp`, `mkstemp`, `umask` | 1, 1, 2 | "Names for new files", below |
| `access`, `rmdir`, `setpgid`, `prctl` | 1, 2, 2, 1 | the system call of that name |

Three are not, and are what the guardian is for:

| Of C | Places | What it does |
|---|---|---|
| `atexit` | 2 | runs a function at every `call exit`: the work folder goes |
| `signal` | 2 | runs a function when a signal comes: the tool is stopped, the folder goes, and the program ends by the same signal |
| `kill` | 3 | part of that |

JP10 has callbacks for C only. A handler of Linux's own would need an `asm` block for the way back, and would run in the middle of any line. And `ask exit` runs nothing before it ends, so each of the hundreds of ways out would have to clear the folder itself.

## The guardian

**Two processes.** The first one, the guardian, does nothing but wait. Its child does all the work as today, and may end in any way and at any line: `ask exit(1)`, a `trap`, a crash, or killed. Then the guardian removes what is left, and ends as the child did.

So the child needs no handler, and nothing at its exits. That is the whole gain: the cleaning stands in one place, in a process that has nothing else to go wrong.

**Which commands have one:** those that make a folder or a file that could be left.

| Command | Guarded |
|---|---|
| `build` | all of it |
| `run`, `time` | the build. The program runs after that |
| `header`, `header --again` | all of it |
| `users --check` | all of it |
| the others: `check`, `asm`, `regs`, `names`, ... | no: they leave nothing |

### The start

In `start`, when the command is known and before a file is read:

1. **A page of memory that both see:** `mmap` with `MAP_SHARED` (1) and `MAP_ANONYMOUS`. It has what is to be removed, below.
2. **The signals are held back:** HUP, INT, QUIT, PIPE and TERM, with `rt_sigprocmask`, and CHLD with them. **One that is ignored is left out,** as `nohup` does with HUP: asked with `rt_sigaction`. A signal that is held back is not thrown away, even when it is ignored, and the guardian would stop for it.
3. **`signalfd4`** makes a file from which they can be read, closed at `execve`.
4. **`prctl(36, 1)`**: who loses its parent below here gets the guardian for one. That is how it can wait for a tool whose `sh`, or whose `jp10`, has gone.
5. **`fork`.** It comes this early because the process is still small. Later it would be hundreds of megabytes, and each page the child wrote would be copied.

**In the child:** `prctl(1, 9)`, so that it is killed when the guardian is. Then `getppid`: if that is not the guardian any more, it ends. Then the signals as they were at the start. From here on it is the translator of today.

**When `mmap`, `signalfd4` or `fork` is refused,** the work goes on without a guardian, up to the place where the folder would be made. There it stops with the message for `as` that could not be started, which `./jp10` gives in the same case, as it cannot `fork` either. So a program with a mistake in it still shows its mistake.

### The page

```
struct  Shared {
            made   : i32               # the folder is there
            keep   : i32               # it stays, for a person to look at
            tool   : i32               # the group of the tool that runs, or 0
            half_on, map_on, new_on, again_on : i32
            folder : u8[4096]
            half   : u8[4096]          # the program that ld writes
            map    : u8[4096]
            new    : u8[4096]          # the map before its rename
            again  : u8[4096] }        # header --again: NAME.new
```

(Each field on a line of its own; shortened here.) 4,096 is the longest path Linux takes, with its zero. A longer one is refused by the call that would make the file, so it is never set.

- **The text first, then its flag,** and the flag before the file is made. x86 keeps the order, and JP10 moves nothing. So a flag that is set always has a whole name.
- **But for the folder:** `made` is set after `mkdir`, or a folder of someone else could be removed. The child holds the signals back between the two, as today. Only `kill -9` in just that moment leaves an empty folder.
- **The other way round when it is done:** the flag goes to 0 when the program has its map, and the program stays.

### Waiting

The guardian reads the file of signals, 128 bytes each time, the number in the first four.

- **CHLD:** `wait4(-1, status, WNOHANG)` until there is no more. If the child is among them, its status is kept, and the waiting is over.
- **Any other:** the first one is remembered. The child is killed with signal 9 and waited for. It has nothing to save.

A Ctrl+C goes to both, as both are in the group of the terminal. The child ends by it, or by the guardian's 9. It makes no difference.

### The end

1. **The tools.** As long as there is a process left, `wait4(-1)` says so, since all have become children of the guardian. The group in `tool` gets TERM, and after 2 seconds 9, looked at every 5 ms: as today. If `tool` is still 0, one was started just before the child ended, and has not said its group yet. It does so before anything else, so the next look finds it.
2. **The files.** The tool is gone, so nothing is written any more.
   - ended by a signal: the half program goes, if its flag is set;
   - ended by itself: it goes only when its map was begun too. Otherwise `ld` failed, and what is there may be the program of an earlier build;
   - the map and its new file, if their flags are set;
   - `NAME.new` of `header --again`, always;
   - the folder, if `made` is set and `keep` is not, with everything in it. Nothing of value can be there, as it is `jp10`'s own and for its owner only. Today `self/` removes the names it knows, and a file that a tool adds would keep the folder there. `./jp10` removes all.
3. **How it ends:**
   - a signal the guardian read: by that signal;
   - the child ended by a signal: by the same one;
   - otherwise with the child's status.

   By a signal means: it sends it to itself, and then lets it through. It has no handler, so it ends as `./jp10` does, and a shell or `make` sees the same.

**`run` and `time` go on** when the status is 0: the guardian closes the file, sets `prctl(36, 0)`, and lets the signals through again. One that came meanwhile ends it there. Then it runs the program itself.

### Without the guardian

**`JP10_NO_GUARD=1`** in the environment leaves it out, for debugging: `gdb`, `strace` and `jp10 time` then see the process that does the work. Only the value `1` counts. Anything else, and an empty one, is as if it were not there.

- `start` reads it with `env_text`, before step 1. Then there is no page shared, no signal held back, no `prctl` and no `fork`. The page is an ordinary one, so that the rest of the code is the same.
- **A build that goes well** clears up itself, with the guardian's own function, and `run` and `time` go on to the program in the same process.
- **Any other end leaves everything there:** the folder, a half program, a map. That is of use when something is being looked for. The next build writes over a half program only if it knows it as its own, as today, so it may have to be deleted by hand.
- **A tool stays in the group of `jp10`,** without `setpgid`, so that Ctrl+C reaches it too. Nothing waits for it.
- **It prints nothing,** and changes no message, no status of a command that ends by itself, and no file that a good build writes.
- `./jp10` does not know it and has no use for it, as it has one process. It is for those who work on `self/`, so it stands in `self/HANDOFF.md` and not in the reference.

### Tools

`run_stoppable` stays, in the child. Its own child does, in this order: `setpgid(0, 0)`, its number into `tool`, TTOU ignored, the signals as they were, `run_exec`, and `ask exit_group(127)` if that comes back. The parent sets `tool` to 0 when `wait4` has given the tool. `stop_tool`, `remove_work`, `stopped`, `at_end`, `clear_work` and `catch_stops` go, or move to the guardian.

### What is not the same, and cannot be seen in what it prints

- **There are two processes.** `kill` with the number a shell gives reaches the guardian, and works. `kill -9` on it ends the child too, and leaves the folder, as today.
- **After a crash the folder is gone.** `./jp10` leaves it there.
- **gdb, `strace` and `jp10 time`** on `self/check build` see the guardian, which only waits. `JP10_NO_GUARD=1` takes it away. Without that, gdb needs `set follow-fork-mode child`, and `strace` needs `-f`. For `jp10 time` it is `check` or `asm` that should be measured. The first target of the profiler is `check`, so it is not touched.

## Running the program

`jp10 run` calls C's `system` today. The same in JP10, in the guardian, when the build is done:

1. INT and QUIT are ignored, and CHLD is held back, while the program runs.
2. `fork`. The child sets INT and QUIT as they were at the start, and the signals held back too, and runs `/bin/sh`, `-c`, the same line as today, with each argument in quotes. If that cannot be done: `ask exit_group(127)`.
3. The parent waits, puts the signals back, and gives the status, or 128 and the signal.

**The terminal and the program.** `jp10`, `sh` and the program are in one group, the one the shell made, as today. Nobody calls `setpgid` here, or gives the terminal to another group. So the keys reach the program with nothing in between:

- **Ctrl+C and Ctrl+\** go to all three. `jp10` ignores them, and the program does with them what it wants.
- **Ctrl+Z** stops all three, and the shell sees that `jp10` has stopped. So TSTP, TTIN and TTOU are never held back or ignored. `fg` and `bg` wake all three.
- **PIPE** must not be held back or ignored in the program, unless it was at the start. Otherwise `jp10 run prog | head` would never end, as `print` would only give back an error.

`fork` refused gives today's `could not run NAME`. The line still goes through `sh`: what `sh` says when the program is gone is then the same, and so is what it makes of a signal.

## The small ones

**`env_text(NAME)`.** The list starts after the arguments and their 0. `start` keeps where it is. The first `NAME=` counts, as in C. Not `/proc/self/environ`, as `lib/process` does it: that need not be there.

**`number_of(TEXT)`.** What C's `atoi` gives on this system, as `./jp10` uses it: blanks before it are passed over (space, `\t`, `\n`, `\v`, `\f`, `\r`), then one `+` or `-`, then digits up to the first that is none. No digit gives 0. It is worked out in 64 bits, stops at the largest and the smallest there, and the low 32 bits are the answer. So `4294967297` is 1.

**`error_text`** has the words of C for the numbers up to 40, for 88 to 111 and for 113 to 115, but for five: 94, 96, 102, 108 and 109. For all others it says `Unknown error`. `jp10 users` prints what C says for a file it cannot read, and 75, 116 and 122 can come there, from a file that is too large, a network disk and a full quota. So `lib/files` gets the rest, up to 133. For 41, 58 and numbers above 133 C says `Unknown error 41`, with the number. `error_text` gives a fixed text, so there `users` adds the number itself.

**Names for new files.** `mkdtemp` and `mkstemp` put six characters for `XXXXXX`, each one of 62. `fresh_letters` in `drive.j10` makes them from the clock and the number of the process. They need not be secret: `mkdir`, and `openat` with `O_EXCL`, refuse a name that is there, and then the next is tried, 100 times.

- The folder: `mkdir(path, 0x1C0)`, for its owner only. Its name stays `jp10-build-`, `jp10-header-` or `jp10-users-` and the six. Any other error than "it is there" gives today's `cannot make a folder in DIR`.
- The new map: `openat` with 0x1B6, read and write for all. Linux takes the umask off by itself. So `umask` and `fchmod` go, which are there only because `mkstemp` makes a file for its owner alone.

## The system calls

Six are missing in `lib/syscalls.j10`:

```
syscall 21 access(rdi path: reads *u8, rsi how: i32)
syscall 62 kill(rdi pid: i32, rsi signal: i32)
syscall 83 mkdir(rdi path: reads *u8, rsi mode: i32)
syscall 84 rmdir(rdi path: reads *u8)
syscall 109 setpgid(rdi pid: i32, rsi group: i32)
syscall 157 prctl(rdi what: i32, rsi a: u64, rdx b: u64, r10 c: u64, r8 d: u64)
```

Each with `returns rax i32` and `changes rcx, r11`. They come after `ask`, so no program's own `kill` or `access` clashes with them. `MAP_SHARED` is a constant, and constants can still clash, so it stands in `drive.j10` and not there.

**`asks`:** the lines in `drive.j10` get these names, up to `check.j10`. `jp10 asks self/check.j10` then shows all there is, and has no `not seen: what C asks for`.

## The exits

- `sh.j10` goes, and `use sh` with it. `cstd` was never used.
- **`call exit` becomes `ask exit`:** in `check.j10`, `parse.j10` and `read.j10` by `jp10 upgrade`. In the libraries `upgrade` leaves it, as a library cannot know who uses it. There it is done by hand, with a search, and the check of each program shows one that is wrong.
- **Nothing is held back by C** any more. What `print_text` holds is written by `print_end`, as today, before each exit that needs it.

## Building it on a new computer

This is what it is all for, so it is part of this piece:

1. `make` on the project's own computer writes `check.s`, plain, with `./jp10` and with `self/check`: the same to the byte.
2. On the new one: `as -o check.o check.s`, `ld -e start -o jp10 check.o`.
3. That one builds `self/check.j10`, and the result builds it again. The two are the same.

**The folder of `lib/` is in the `.s`,** as a text of `where.j10`: two lines, `.asciz "/home/.../lib/"` and the one with `syscalls.j10`. On another computer it is another folder. So a script in shell puts the right one in before step 2, with `sed`, on just those two lines, and fails if it does not find two. The debug information of that first one names the old folder. The one of step 3 is right.

How the release is packed is not in this paper.

## The messages

**None is new, gone or changed.** One is given at another time: when Linux refuses a process, see "The start".

## asm blocks

There is none in this, and none is needed: `signalfd4` is there so that no handler is. An `asm` block in a program that is translated has nothing to do with it.

## The trial

A small program in C did what "The guardian" says, and was thrown away. Its child made a folder and a file, and started a tool.

| Tried | Status | Folder | Tools left |
|---|---|---|---|
| the child ends with 3; with 0 | 3; 0 | gone | |
| the child runs into a `ud2` | 132 | gone | |
| the child is killed 0.3 s before its tool has a group | 137 | gone | none |
| HUP, INT, QUIT, TERM to the group, as from the keyboard | by that signal | gone, in 20 ms | none |
| the same four to the guardian alone | by that signal | gone, in 20 ms | none |
| TERM, and a tool that ignores it and has children | by TERM | gone, after 2.2 s | none |
| HUP, ignored from the start | goes on | | |
| `kill -9` to the guardian | 137 | **left** | one, as today |

**A second one,** on the same day, was for `jp10 run`: a guardian that waited for a build by `./jp10`, and then ran the program as "Running the program" says. The keys were typed into a terminal of the test, in `bash`, three times over. `./jp10`, `self/check` of today and the trial gave the same each time:

| Typed, while the program reads its input | What came |
|---|---|
| Ctrl+C | `$?` is 130 |
| Ctrl+\ | 131 |
| Ctrl+Z | `Stopped`, 148 |
| `fg`, and a line | the program reads it |
| Ctrl+Z, `bg` | it goes on, wants to read, and is stopped again |
| `fg`, a line, Ctrl+D | it reads it, and ends with its own status, 7 |
| `jp10 run flood.j10 \| head -2`, which prints without end | it ends, and `jp10` gives 141 |
| the same, with PIPE ignored from the start | it goes on, as it should |

When `bash` says `Stopped` after `bg` is by chance, also with `./jp10`: once before the next prompt, once after `jobs`. A test must not go by that.

Two things came out of the first one that are in the text above: a signal that is ignored has to be left out, and `wait4(-1)` finds a tool whose group nobody knows.

## With the other papers

- **`ask`:** its paper says that `self/check` uses C for `execl` only. It is 15 functions. Until this piece is done `call exit` stays, as that paper has it.
- **The profiler:** its child ends with `ask exit_group(127)`, which stays right. The reason given there, that `self/check` uses C, falls away. `jp10 time` builds under a guardian, and measures without one.
- **The audit:** its step for this goes. A `trap` in the child leaves nothing behind, as the guardian clears up.
- **`jp10 upgrade`** has no guardian. If it is killed, `file_replace` may leave a `.jp10-` file, as its paper says.

## The documentation

- `self/HANDOFF.md`: two processes, how to debug the child, and `JP10_NO_GUARD=1`.
- `docs/reference.md`: the six system calls in section 14, and `error_text`.
- `PLAN.md`: the bootstrap, and the notes for the version.
- `lib/files.j10`: a note in its banner for `error_text`, as a public function that says more.

## The tests

### The C side, in main

1. The six system calls: declared, called and answered, in `tests/`, each right and refused. `tests/public-list.sh` as always.
2. **`error_text`** for every number from 1 to 133 against C's `strerror`, but for 41 and 58.
3. `src/` does not change.

### The JP10 side, in `self/`

1. **No C:** `readelf -d self/check` shows no library, and there is no `c` line in what it uses.
2. **The gate as it is.** `ltest.sh`, `dtest.sh` and `tests/build-files.sh` already stop a build by each signal before and after each tool, in both translators. Their results do not change.
3. **Stopped anywhere:** `stopat kill N` on the child of a `build`, for every N there is. Never a folder, never half a program, never a program without its map. `stopat` has to follow the child for this. That is a change of a tool in `tests/`, so it goes in through main.
4. **Stopped by each of the five signals,** at 50 moments over a build: to the group, and to the guardian alone. The status is `./jp10`'s.
5. **Ignored:** each of the five ignored from the start. The build ends as if nothing had come.
6. **A build in a terminal of the tests:** Ctrl+C, Ctrl+\, and Ctrl+Z with `fg` and with `bg`, after which it ends as if nothing had been.
7. **`jp10 run` of an interactive program, in a terminal of the tests,** under a shell with job control, against `./jp10`. Each line of the table of the second trial, with the status, what the program read, and `ps` for the state of all processes of the group. Also:
   - one that catches INT, and goes on: `jp10` must still be there, and give its status in the end;
   - one that sets the terminal to raw and draws on the whole screen: Ctrl+C comes to it as a byte, its size and its keys are right, and after it the terminal is as before;
   - a program in the background that never reads: `bg` lets it run to its end.

   The terminal is made by a small tool of the tests, in C or JP10. The place in time of the shell's `Stopped` does not count.
8. **PIPE:** `jp10 run flood.j10 | head -2` ends within a second with 141 from `jp10`, and no process is left. The same with PIPE ignored from the start: it goes on until it is stopped. `jp10 build`, `check` and `asm` with a reader that has gone, on standard output and on standard error: by PIPE, as `./jp10`, and nothing left.
9. **A tool that ignores TERM,** one that starts another and ends, and one that writes into the folder when it is asked to end.
10. **Refused:** `mmap`, `signalfd4`, `fork`, `mkdir`, `prctl`, each by `stopat fail`, for a good program and one with a mistake: the message and status of `./jp10` where it has the same call, and what "The start" says for the others. Never something left.
11. **`run`:** status, output and input as with `./jp10`, for a program that ends by each signal, one that is gone, one with quotes in its arguments, one that leaves another running. INT and QUIT ignored from the start stay so in the program.
12. **The small ones:** `number_of` against C's `atoi`, 10,000 random texts and the edges; `env_text` with a name twice, an empty value, a name that is the start of another, none at all; a folder name that is there already, 1 time and 100.
13. **`JP10_NO_GUARD=1`:** the whole of `dtest.sh` but for what stops a build, with the same results. One process, by `strace -f`. After a good build nothing is left; after a refused `as`, a `kill` and a crash the folder is there. `0`, `2` and an empty value: a guardian.
14. **The new computer:** steps 2 and 3 above, in another folder, with a `PATH` that has `as`, `ld` and `sh` only.
15. **The triple** of the audit's plan: `./jp10` builds the first, which builds the second, and that the third, all the same.
16. **The benchmark:** no more than 1 ms for the `fork`, and the memory of the largest process as before.
17. **`broken.sh`:** an ignored signal not left out; the page not shared; `tool` set by the parent and not by the tool; the half program removed after `ld` failed; the folder removed though `keep` is set; `made` set before `mkdir`; the status of the child lost; ended with 128 and the number and not by the signal; `prctl(36, 0)` forgotten, so that `run` waits for what the program left; PIPE still held back in the program of `run`; TSTP held back in the guardian; the program put in a group of its own; `JP10_NO_GUARD=0` taken for 1; the signals not put back for a tool.

## The order of the work

After `ask` is in both translators and main is merged into `selfhost`, and before the instruction table and the profiler. Each is a commit, or more, with the gate passed:

1. In main: the six system calls, the words of `error_text`, and `stopat`. A full `make test`.
2. The small ones, still with C: `atoi`, `strerror`, `getenv`, the names, `access`, `rmdir`, `umask`.
3. The guardian, with `atexit` and `signal` gone. This is the large one.
4. `system` and `execl`.
5. `sh.j10` out, `call exit` to `ask exit`, and the `xmm` registers out of the contracts.
6. The new computer.

`broken.sh` at the end of 3 and of 6.

## Decided by Ted

1. **A guardian,** and no handler. `JP10_NO_GUARD=1` leaves it out, for debugging.
2. **Only for commands that make something:** `build`, `run`, `time`, `header`, `users --check`.
3. **When Linux refuses the process for the guardian,** the work goes on, and stops before the folder is made with the message for `as`.
4. **`error_text` gets all of C's words,** in `lib/files`.
5. **The place in the build order:** after the merge into `selfhost`, before the instruction table.
6. **The folder of `lib/` is put into the `.s` by a script.**
7. **Tests for `jp10 run`** of an interactive program, with Ctrl+C, Ctrl+Z, `fg` and `bg`, and for PIPE.

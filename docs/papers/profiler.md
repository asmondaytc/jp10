# The profiler: jp10 time

A design paper for 2.0, of December 24, 2026. Nothing in it is built. The last section has what Ted decided.

Decided already: it takes samples with `perf_event_open`, without the `perf` program. It reads the `.jplmap`. It shows each `.j10` line with its share of the time, a library's lines under their own file, and loops with their names from the map. It is written in the 2.0 language and uses `ask`. Its first real target is `self/check` translating `mdedit`, many times slower than `./jp10`.

**What waits for the paper on `ask`** is marked **[ask]** and listed in a section of its own. The rest does not depend on it.

What this paper says of Linux and the processor was tried, on this computer (Ryzen 5 5600X, Linux 7.3): with a trial in C, and its core, the reading of the samples, in today's JP10. Both were thrown away. They got the same number of samples, but for the few percent two runs differ.

The shares here are the trial's, laid out by hand:

```
$ jp10 time k.j10
k ran for 0.61 seconds and worked for 0.61: 2869 samples, one for each 1000000 cycles.

 share   Linux
 99.9%    0.1%  k.j10
 72.6%    0.1%    one
 72.6%    0.1%      loop one_loop1
 71.9%    0.1%        16          dec n
  0.7%                17      } jne
 27.3%            slow
 27.3%              loop crawl
 21.4%                28          div b, x -> q, _
                     ...
  2.2%                30          and 0xFFFFFF, x
  1.6%                31          add 1, x
  2.2%                32          dec n
```

## How it is used

`jp10 time [--all] [--check] FILE ARGS...` builds the program, as `run` does, runs it with the arguments, and reports when it has ended.

- **It always builds.** So the program, its map and the source belong together.
- **The program is left alone:** its input, output, status and terminal are its own. It runs at its own speed: with 4,600 samples a second, `self/check` on `jpterm` took 0.02 s of processor time more than its 0.17 at most.
- **The report goes to standard error,** after the program has ended. So `jp10 time wc.j10 < a > b` works.
- **The exit status** is the program's, and 128 and the signal's number if a signal ended it, as for `run`.
- **Ctrl+C** ends the program, not `jp10`: what was measured is reported.
- **`--check`** and the test build are allowed, and the report says so, as their tests take time too.
- **It writes no file** of its own.

**It is a command of the JP10 translator only.** `src/` does not get it: `./jp10 time` gives the usage text, status 2, as today. The usage text of `self/check` gets a line, after `run`:

```
       jp10 time FILE    build, run, and show where the time went, line by line
```

`--check` with a command that does not take it names `time` too, in `self/check` only:

```
jp10: error: --check works with build, run, asm, asks and time, not notes
    Write it as: jp10 build --check FILE
```

**That is the one documented difference between the messages of the two translators.** The gate allows exactly it, and nothing else: it takes the one usage line out of what `self/check` says, by its whole text, and puts `asm and asks, not` for `asm, asks and time, not` in the one message. Both have to be there, once each. After that the two are compared to the byte, as everything is.

The code is a library, `self/time.j10`, with `self/samples.j10` for the part that talks to Linux. `self/check.j10` calls it.

**It prints no count of notes,** as `run` does not. Warnings come as with `run`, before the program starts.

## What is measured

**Work, not waiting.** A sample is taken each time the program has used 1,000,000 cycles of the processor. A program that waits for a key or the disk uses none, and gets none. The first line has both: how long it ran, and how long it worked.

**The program's own first thread.** Programs it starts are not counted: `as` and `ld` are not in the time of `self/check build`. JP10 has no threads; those that GTK or SDL start are not counted either.

**Time in Linux** counts for the line that made the system call, and is shown beside it as its own column. It is a part of the share, not added to it. In 2.0 that is mostly the lines with `ask` **[ask]**. A page of memory that is touched for the first time is time in Linux too, for the line that touched it: 274 samples of `heap.set_head` in the target below.

**C's functions** and anything else outside the map are shown by the file they are in, such as `libc.so.6`. Which line called them is not known.

### How exact it is

| Program | What it does | Measured |
|---|---|---|
| `k.j10` | one loop with an `add`, one with a `div` | functions and loops within 1% of all in five runs |
| a program that reads a byte 300,000 times | `mov read(fd, ch, 1), r` | that line 96%, nearly all in Linux |

- **A function's or a loop's share is right.** With 1,000 samples a share of 10% is good to 2%, and with 40,000 to 0.3%. That is chance, and more samples help.
- **A line's share can belong to the line before it.** The processor works on many instructions at once, and says it was at the one that had to wait. In `one` all the time shows at `dec n`, and none at the `add 1, s` before it. In `slow` the `div` and the `mov` after it are one line, so it is right. More samples do not help.
- **The processor's "precise" mode is not used.** On this one it marks each instruction that goes by, not the one that takes long: `div` got 4% where it takes most of the time. It is also refused for a user who may not see Linux's own time.

So the report shows loops and functions with the lines. The reference says to read a line together with its neighbours.

## The report

All of it, in this order. A share is of all samples.

**1. The first line:**

```
NAME ran for S seconds and worked for S: N samples, one for each 1000000 cycles.
```

- `NAME` is the program without its folder. `S` has two decimals, rounded. The first is from `clock_gettime`, from just before the program may start until it has ended. The second is what `wait4` says, the program's own time and Linux's for it.
- With the clock in place of the cycles, it ends `one for each 0.25 ms.`

**2. What to know of the numbers,** each on a line of its own, only when it is so:

```
It was built with --check: the tests are in the times.
It is a test build: its own checks are in the times.
Time in Linux is not in it: /proc/sys/kernel/perf_event_paranoid is 2, and has to be 1 or less.
This computer lets no program count cycles, so a clock is used: the line after a system call gets some of its time.
Only N samples: too few to say much.  Give the program more work.
N samples were lost: this computer was too busy to take them all.
```

"Too few" is below 1,000.

**3. The files,** the largest share first. In each the functions, the largest first. In each function its loops and lines, in the order of the source.

- **A function** is shown when it has 1% or more. In it, each line and each loop with 0.1% or more.
- **`...`** stands where lines between two shown ones are left out.
- **A loop** stands before its first line, with the share of everything in it, loops inside it too. Its name is its own, as in `loop crawl {`, or the label from the map, `one_loop1`. The label is what `jp10 asm` shows. A function that a loop calls has its own share, and is not in the loop's: a loop that only calls has little.
- **The text** of a line is as in the source, spaces too.
- **A library** has its own block, as any file: `lib/print.j10`, or the program's own `apps/mdedit/mdtext.j10`. The path is written as `jp10 asks` has it: the program as given on the command line, a library beside it with the program's folder in front, and one of JP10's own as `lib/NAME.j10`, where the map has the whole path.
- **A file's share** is of all its functions, shown or not.

**4. The rest:**

```
  0.3%            libc.so.6
  4.0%            133 more functions, each below 1%: jp10 time --all shows them
```

First what is outside the map, one line for each file, the largest first, from 0.1%. `[vdso]` stands as Linux calls it. An address in none is `outside the program`. The routine all tests of `--check` go to has no file and no line in the map: it is `jp10.check_fail` here, from one sample on. The last line is left out when there is nothing more. With one it is `1 more function, below 1%: ...`.

**`--all`** shows every file that has a sample, whole: each line of the source, with its share if it has 0.1% or more, and `...` never. Functions and loops have their lines there too. Files stand in the same order.

**The columns:** the share in 6 places, two spaces, Linux in 6, two spaces, then the text: a file at once, a function 2 further, a loop 4 further. A line has its number in 8 places, two spaces, and its text. A share is rounded to one decimal, half up, in whole numbers: `(count * 1000 + all / 2) / all`. Linux is left empty below 0.1%, and the whole column when Linux is not counted. Nothing is coloured, and no line is cut.

## The first target

`self/check check apps/mdedit/mdedit.j10`, as the trial saw it on December 24, 2026, with `self/` of `1ccc5ae`: 43,196 samples. `asm` of the same file took 7.4 s, and `./jp10` 0.57. Ted measured 11 times; that day it was 13.

| Share | Function | Its loop | Lines |
|---|---|---|---|
| 64.0% | `eq`, `self/drive.j10` | `eq_loop1` 57.0% | 1285-1290 |
| 14.2% | `find_const`, `self/check.j10` | `find_const_loop2` 13.9% | 4716-4727 |
| 14.0% | `find_decl`, `self/check.j10` | `find_decl_loop2` 12.9% | 4954-4966 |
| 2.6% | `find_shape` | `find_shape_loop2` 2.5% | 4763-4774 |
| 1.2% | `find_lit` | `find_lit_loop2` 1.2% | 4904-4915 |

96% is looking up names, one by one: five functions, and all the others together have 4%. The second loop of each `find_` goes through the names of the libraries, and `gtk3` has 19,163. `./jp10` has a table for that (`name_at` in `src/check.c`).

**This is the acceptance example.** The tool is right when it shows these five first, in this order, with shares within 2% of all. As with `jp10 notes`, `self/` is not made faster before the tool has shown it. Then the same command measures the cure.

**It runs on a checkout of `1ccc5ae`,** a worktree of its own, on disk. `make` there first writes `self/where.j10`, with the path of that checkout's `lib/`, so the program that is measured reads the old `lib/` and the old `apps/`. The 2.0 `jp10 time` builds it, with the libraries of 2.0. By the time there is a profiler, `self/` has had `ask`, other line numbers and the instruction table, and neither the shares nor the lines above would hold for it. The old source should still build in 2.0, with the warnings for `call`: no program of today is to stop building, but for the names `trap` and `ud2`, which it does not have. So the example can be run at any later time, also after the cure.

For `jpterm`, without `gtk3`, the picture is another: `heap.set_head` 20%, nearly all of it Linux giving memory; `eq` 11%; `copy_bytes` 10%.

## How it works

### Starting

1. `jp10` builds, reads the map, and compares the build ID in it with the one in the program.
2. It makes two pipes and a child. The child waits for a byte from the first pipe.
3. The parent opens the counter for the child, switched off, to start by itself when the child becomes the program. It maps the memory where Linux writes the samples.
4. It sends the byte. The child becomes the program with `execve`. The path has no shell between, and the arguments and the environment go as they are. If that fails, it sends the error through the second pipe, which closes by itself when it does not, and ends with `ask exit_group(127)` **[ask]**. `exit_group` is right whether `self/check` still uses C or not (`drop-c.md`).
5. The parent reads samples whenever half the memory is full, and once more when the program has ended.

The parent ignores Ctrl+C and Ctrl+\ from step 4 on. The child does not. If the parent dies before step 4, the child's `read` gives 0, and it ends.

### What is asked of Linux

The `perf_event_attr` that goes to `perf_event_open`, 96 bytes, and every field not named is 0:

| Field | Value | Why |
|---|---|---|
| `type`, `config` | 0, 0 | the processor's cycles |
| `size` | 96 | the version of the struct that has all this |
| `sample_period` | 1000000 | the same for each sample, so each counts the same |
| `sample_type` | 0x1003 | the address, the thread, and registers of the program |
| the flags | 0x805101 | off at first (0x1), on at `execve` (0x1000), wake at so many bytes (0x4000), and say which files of code are mapped (0x100, 0x800000) |
| `wakeup_watermark` | 262144 | half the memory |
| `sample_regs_user` | 0x104 | `rcx` and the address in the program |

The call: `pid` is the child, `cpu` -1, `group` -1, `flags` 8 (closed at `execve`).

**When it is refused:**

| Answer | Then |
|---|---|
| -13 or -1 | again without Linux's own time (flag 0x20); if that is refused too, the message below |
| -2, -95 or -19 | the processor's counter is not there, as in many virtual machines: again with `type` 1 and `sample_period` 250000, a clock of 0.25 ms. Then as above |
| any other | the message |

**The clock is second best.** In a program's own code it gives the same shares as the cycles: 27.6% and 27.3% for `slow`. But it cannot interrupt the way out of Linux. So in the program that reads bytes, 47% went to the line after the `read`.

### The samples

`mmap` gives one page that says where Linux writes, and 128 pages of records, together the 516 KB that Linux allows every user (`perf_event_mlock_kb`). At 48 bytes each that is 10,900 samples, over two seconds of work. In the trial none was lost.

- `data_head`, at byte 1024, is how far Linux has written, and `data_tail`, at 1032, how far `jp10` has read. Both only grow, and the place is what is left after 524288. A record may go over the end, so it is read 8 bytes at a time.
- `data_head` is read before the records, and `data_tail` written after them. The processor keeps that order, and so does JP10, which moves no instruction.

| Record | Used for |
|---|---|
| 9, a sample | its address, or in Linux that of the program |
| 2, lost | the count in it goes to "samples were lost" |
| 10, mapped | from, length and name: what is outside the map |
| others | passed over, by their size |

**A sample in Linux** has the program's registers. The address is that of the instruction Linux goes back to. After a `syscall` that is the next one, which may be on the next line. The processor puts the same address in `rcx` at a `syscall`, and nowhere else. So when `rcx` and the address are equal, one byte before it is in the `syscall`, and that is what counts. In any other case, such as a page of memory, the address is right as it is. A sample without registers is from the start or end of the program, and counts as `starting and ending`, a line among "the rest".

### From addresses to lines

The map is read into arrays of `func`, `loop` and `line`, which it has in order. Each sample is found by halves in the lines, the functions and the loops: about 45 steps for a map of 37,000 entries, and it counts one up. A loop's count goes to the loops around it at the end. The samples themselves are not kept, so a long run takes no more memory than a short one.

A line with several ranges is one line in the report.

## The core of it, in JP10

As the trial had it, but with starting values for structs, a call in a test, and `ask`. It is not built: no translator knows these yet.

```
struct  Attr { kind: u32, size: u32, config: u64, period: u64, sample: u64,
               read_format: u64, bits: u64, wake: u32, bp_kind: u32, bp1: u64, bp2: u64,
               branch: u64, wanted: u64, deep: u32, clock: i32 }

data    cycles : Attr = { size = sizeof(Attr), period = 1000000, sample = 0x1003,
                          bits = 0x805101, wake = RING_BYTES / 2, wanted = 0x104 }

# open_counter(rsi pid: i32)
#     returns rax i32
#     uses    cycles
#     changes rcx, rdx, rsi, rdi, r8, r10, r11
#     asks    perf_event_open                                   # [ask]
function open_counter {
    regs  rsi pid  : i32
          rdi a    : *Attr
          rbx fd   : i32

    preserve rbx {
        lea cycles, a
        mov ask perf_event_open(a as *u8, pid, -1, -1, 8), fd       # [ask]
        return fd
    }
}
```
```
mov ring as *u64, page
mov page[128], head                 # data_head
mov tail, t
loop {
    cmp head, t
    jae break
    mov word(t), top                # what it is, and its size
    mov top, kind
    and 0xFFFFFFFF, kind
    if kind = 9 {
        call take_sample(t, top)
    } else if kind = 2 {
        call take_lost(t)
    } else if kind = 10 {
        call take_mapped(t)
    }
    shr 48, top
    add top, t
}
mov t, tail
mov ring as *u64, page
mov t, page[129]                    # data_tail
```

## What waits for the paper on ask

**[ask]** Each of these is written here as `later.md` has it, and follows the paper if that says otherwise.

1. **How it is spelled:** `mov ask NAME(...), x`, and `mov ask NAME(...), _` where the result does not matter. Here that is each `close` at the end.
2. **How a system call is declared.** Today it would be this, in `lib/syscalls.j10`:

   ```
   syscall 298 perf_event_open(rdi attr: *u8, rsi pid: i32, rdx cpu: i32, r10 group: i32, r8 flags: u64)
       returns rax i32
       changes rcx, r11
   ```

   It is the only one that is missing. `fork`, `execve`, `wait4`, `pipe2`, `mmap`, `munmap`, `poll`, `read`, `write`, `close`, `rt_sigaction` and `clock_gettime` are there.
3. **Whether a new name there can clash** with a program's function. With `ask` it should not. Until then `perf_event_open` could, and it would also change the list of system calls in a message of both translators, and the expected files with it.
4. **`ask` in a test:** `if ask read(fd, one, 1) != 1 { ... }`. If it is not allowed, a `mov` goes before it.
5. **A pointer to a struct** for a `*u8`: `a as *u8` here. It is among the things `later.md` keeps as possible.
6. **The Linux column** and the lines with `ask`: nothing in the tool needs the word, only the address.
7. **The `asks` lines.** `self/` is not `lib/`, so what `samples.j10` asks for goes up through every function that calls it, to `start`: those of `time.j10` too.
8. **How the child ends:** `ask exit_group(127)`, as above.
9. **`time` in the message about `--check`,** which has `asks` in it from that paper.

If the tool is wanted before `ask` is in both translators, the same calls are written as today, and nothing else changes.

## The messages

All on standard error, status 1. `X` is the program. **Building** gives the messages of `jp10 build`, and then nothing is run.

```
jp10: error: Linux does not let you take samples: /proc/sys/kernel/perf_event_paranoid is N
    To allow it until the computer starts again: sudo sysctl kernel.perf_event_paranoid=1
```

That is for N above 2, which Debian and Ubuntu have. If it is 2 or less and still refused, something else forbids it:

```
jp10: error: Linux does not let you take samples: TEXT
    Inside a container this is often forbidden.  Run it outside.
```
```
jp10: error: cannot take samples: TEXT
    This computer or its Linux cannot do it.  jp10 run runs the program without.
```
```
jp10: error: cannot get memory for the samples: TEXT
    Another profiler may have taken what Linux allows.  Try again when it has ended.
```
```
jp10: error: X.jplmap is not the line map of X
    Something else built it at the same time.  Try again.
```
```
jp10: error: X.jplmap cannot be read as a line map, at line N
    Build it again; if it stays so, this is a bug in jp10.
```
```
jp10: error: could not run X
    Check that the file was built.
```

- `TEXT` is what `error_text` of `lib/files` says of the number. The last message is that of `jp10 run`.
- **The program has not run** when any of these comes.
- **A source file that changed while the program ran:** its checksum is not that of the map. Then its lines are shown with their numbers and shares, and in the place of the text stands `(changed since the build)`, once, beside the file's name.
- **A program without one sample** gets the first line, `Only 0 samples: ...`, and no table.
- **Wrong use** gives the usage text, status 2. **A library** gives the message of `jp10 build`.

## asm blocks

- A harmless block has its lines in the map, so each has its share. `rep movsb`, or a loop written in GAS, shows at its line.
- Any other block counts as its first line, as the map says.
- A loop inside a block is not in the map, so it has no name.
- A `syscall` in a block is as any other: its time in Linux is at its line, if the block is harmless.
- A block that changes `rcx` just so that it is the address of the next instruction can fool the rule for system calls by one line. Nothing else can go wrong: the tool reads registers and changes none.

## What it does not do

- **Who called.** `eq` has 64%, but not for whom. In the target it is plain from the rest. In another program it may not be. It can be had: Linux can give the top of the stack with each sample, and the program's `.eh_frame` says where the return address is. That is a reader of that table and a second count, so it is left for later.
- **How often** a line ran. That is counting, not taking samples.
- **Other processors.** On one with two kinds of cores the counter may see only one kind. That could not be tried here.
- **What to do about it.** That is for the optimizer, and for the reader.

## The documentation

- `docs/reference.md`: the command in section 24, and a short section with the report and how exact it is.
- `docs/getting-started.md`: one example, `k.j10`.
- `PLAN.md`: the table of commands, and the notes for the version.
- Section 26 of the reference, on the line map, names it as a reader.

## The tests

### The C side

Nothing in `src/` changes. If the declaration in `lib/syscalls.j10` comes before `ask`, the messages that list the system calls get a name more, and so do their expected files. `./jp10 time` stays a wrong use, with a test. No message of `src/` names `time`.

### The JP10 side, in `self/`

1. **The records, exactly:** a program that fills the memory by hand and calls the reader: one of each kind, an unknown one, a record over the end, one that ends just there, an empty one, `data_head` past 4 GB, a sample in Linux with `rcx` equal and not equal, one without registers.
2. **The report, exactly:** a program that sets the counts by hand for a small map and compares the text to the byte: the limits of 1% and 0.1% from both sides, `...` in the middle and none at an end, loops in loops, two ranges for a line, a tie in the order, rounding, `--all`, each line of "what to know", `jp10.check_fail`, the path of a library of each sort, one and several more functions, a changed source, no samples.
3. **The search:** for each address of the map of `self/check`, from the first to one after the last, the line, function and loops found by halves are those found one by one.
4. **Known truths, run for real:** `k.j10`, where the two functions and loops are within 5% of what a `clock_gettime` around each says; the program that reads bytes, 80% or more on its line and in Linux; one that sleeps, with nearly no samples; one with a function in a library; one that uses C, with `libc.so.6` in the report. The limits are wide, as a busy computer moves them. A failure is run again alone before it counts.
5. **The program is left alone:** its output, input and status are those of `jp10 run`, for `wc`, `tac`, one ended by a signal, and one that fails. Arguments with spaces, quotes, and none. A `term` program in a terminal of the tests.
6. **Ctrl+C** in a terminal of the tests: the program ends, and the report comes.
7. **`--check` and the test build:** the line that says so. The counts for a line are of all its ranges.
8. **What is refused:** `perf_event_open`, `mmap`, `fork`, `pipe2` and `execve` fail one at a time, made to by the tests' `stopat`. The message, the status, and no child left. The answers -13, -2 and -22 lead where the table says. The map of another program, half a map, and a map of version 2. When `execve` fails, nothing is written twice.
9. **By hand, with Ted,** as it needs `sudo`: `perf_event_paranoid` at 2, 3 and 4.
10. **The acceptance example,** on the checkout of `1ccc5ae`: the five functions, first and in order, within 2%. It takes ten seconds and a worktree, so it is not in the gate.
11. **The one difference:** the usage text and the message about `--check`, as said above. A second line more, another word, or the line missing, and the gate fails: tried with a copy of each. No count of notes after `time`.
12. **Its own cost:** `self/check` on `jpterm`, with and without, best of five: at most 5% more processor time. On `mdedit` none lost.
13. **`broken.sh`:** one byte before the address left out; Linux's samples counted twice; `data_tail` not written; a record over the end read past it; the end of a range taken as in it; a loop's count not given to the one around it; the limit of 1% for lines; the lost not counted; the parent ended by Ctrl+C.

Where Linux does not allow samples, points 4, 6, 10 and 12 are skipped, and the gate says so. A skip is not a pass.

**The order:** the declaration; `samples.j10` with point 1; the reading of the map with point 3; the report with point 2; the command with the rest. The build order of 2.0, by Ted: the two fixes (`div`, deep nesting), starting values for structs, `trap`, `else if`, a call in a test, `jp10 notes`, `ask`, main merged into `selfhost`, `self/check` without C, the instruction table, the profiler.

## Decided by Ted

1. **`jp10 time` is in the JP10 translator only,** and `src/` stays without it. It is the one documented difference between the messages of the two, and the gate allows exactly that.
2. **It builds each time,** and does not take a program that is there already.
3. **What is shown:** functions from 1%, lines from 0.1%, and all with `--all`. On standard error, when the program has ended.
4. **Time in Linux is counted for the line that asked,** in a column of its own.
5. **Cycles, and a clock only where there are none.**
6. **Who called is left for later.**
7. **`self/` is not made faster before the tool has shown the five functions.** They are looked for in a checkout of `1ccc5ae`.

# The profiler: jp10 time

A design paper for 2.0, of December 24, 2026, brought up to date on December 28. It is built: every step of "The order" is done, and so is the cure of its first target. The last section has what Ted decided.

Decided already: it takes samples with `perf_event_open`, without the `perf` program. It reads the `.jplmap`. It shows each `.j10` line with its share of the time, a library's lines under their own file, and loops with their names from the map. It is written in the 2.0 language and uses `ask`. Its first real target was `self/check` translating `mdedit`, many times slower than `./jp10`.

What this paper says of Linux and the processor was tried, on this computer (Ryzen 5 5600X, Linux 7.3): with a trial in C, and its core, the reading of the samples, in the JP10 of that day. Both were thrown away. They got the same number of samples, but for the few percent two runs differ.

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
- **The exit status** is the program's, and 128 and the signal's number if a signal ended it, as for `run`. It is 1, whatever the program ended with, when a warning of the build or a part of the report could not be written: the rule of `docs/papers/instructions.md`, "When a command cannot write".
- **Ctrl+C** ends the program, not `jp10`: what was measured is reported.
- **`--check`** and the test build are allowed, and the report says so, as their tests take time too.
- **It writes no file** of its own: the program and its map, as `run` does, and no more.

**It is a command of the JP10 translator only.** `src/` does not get it: `./jp10 time` gives the usage text, status 2, as today. The usage text of `self/check` gets a line, after `run`:

```
       jp10 time FILE    build, run, and show where the time went, line by line
```

`--check` with a command that does not take it names `time` too, in `self/check` only:

```
jp10: error: --check works with build, run, asm, asks and time, not notes
    Write it as: jp10 build --check FILE
```

**That is the one documented difference between the messages of the two translators that stays.** (Until `learn` is ported, `self/check` also says that it does not have it yet.) The gate allows exactly it, and nothing else: it takes the one usage line out of what `self/check` says, by its whole text, and puts `asm and asks, not` for `asm, asks and time, not` in the one message. Both have to be there, once each. After that the two are compared to the byte, as everything is.

The code is a library, `self/time.j10`, with `self/samples.j10` for the part that talks to Linux, `self/readmap.j10` for the reading of the map and `self/report.j10` for the report. `self/check.j10` calls it. Every way out goes through `leave`, as in all of `self/`.

**It prints no count of notes,** as `run` does not. Warnings, and the note on `asm` blocks, come as with `run`, before the program starts.

## What is measured

**Work, not waiting.** A sample is taken each time the program has used 1,000,000 cycles of the processor. A program that waits for a key or the disk uses none, and gets none. The first line has both: how long it ran, and how long it worked. The time of the programs it started comes after that, by itself.

**The program's own first thread.** Programs it starts are not counted: `as` and `ld` are not in the samples of `self/check build`, nor in the time it worked; the first line gives their time by itself. JP10 has no threads; those that GTK or SDL start are not counted either.

**So for `self/check build`, `run`, `header` and `users` it is the guardian that is measured,** which only waits (`drop-c.md`). With `JP10_NO_GUARD=1` in the environment there is one process, and that is the one that works. `check` and `asm` have no guardian.

**Time in Linux** counts for the line that made the system call, and is shown beside it as its own column. It is a part of the share, not added to it. That is mostly the lines with `ask`. A page of memory that is touched for the first time is time in Linux too, for the line that touched it.

**C's functions** and anything else outside the map are shown by the file they are in, such as `libc.so.6`. Which line called them is not known.

### How exact it is

| Program | What it does | Measured |
|---|---|---|
| `k.j10` | one loop with an `add`, one with a `div` | functions and loops within 1% of all in five runs |
| a program that reads a byte 300,000 times | `mov read(fd, ch, 1), r` | that line 96%, nearly all in Linux |

- **A function's or a loop's share is right.** With 1,000 samples a share of 10% is good to 2%, and with 40,000 to 0.3%. That is chance, and more samples help.
- **A line's share can belong to the line before it.** The processor works on many instructions at once, and says it was at the one that had to wait. In `one` all the time shows at `dec n`, and none at the `add 1, s` before it. In `slow` the `div` and the `mov` after it are one line, so it is right. More samples do not help.
- **A busy computer changes the numbers, and the shares too.** Two threads that share a core hold each other up, and the waiting counts as cycles. The target below took 32,046 to 33,587 samples on a quiet computer, and 57,567 to 58,276 beside a `make test` that kept 12 of 12 threads busy. `eq` had 73 to 75% on the quiet one and 60 to 61% on the busy one, and `find_const` 9 to 10% and 16 to 17%. So before and after are compared on a quiet computer, or by turns.
- **The processor's "precise" mode is not used.** On this one it marks each instruction that goes by, not the one that takes long: `div` got 4% where it takes most of the time. It is also refused for a user who may not see Linux's own time.

So the report shows loops and functions with the lines. The reference says to read a line together with its neighbours.

## The report

All of it, in this order. A share is of all samples.

**1. The first line:**

```
NAME ran for S seconds and worked for S: N samples, one for each 1000000 cycles.
NAME ran for S seconds and worked for S, and the programs it started for S: N samples, one for each 1000000 cycles.
```

- `NAME` is the program without its folder. `S` has two decimals, rounded. The first is from `clock_gettime`, from just before the program may start until it has ended. The second is the program's own time and Linux's for it, from the program's own processor clock (`clock_gettime`), read when it has ended and before `wait4` collects it. All its threads are in it; the samples have only the first.
- The third is the time of the programs it started and waited for: `wait4` gives one sum for all of them, and the program's own time is taken off. It is there from 0.005 seconds on. A program that it did not wait for is not in it.
- With the clock in place of the cycles, it ends `one for each 0.25 ms.`

**2. What to know of the numbers,** each on a line of its own, only when it is so:

```
It was built with --check: the tests are in the times.
It is a test build: its own checks are in the times.
Time in Linux is not in it: /proc/sys/kernel/perf_event_paranoid is 2, and has to be 1 or less.
This computer lets no program count cycles, so a clock is used: the line after a system call gets some of its time.
Only N samples: too few to say much.  Give the program more work.
N samples were lost: this computer was too busy to take them all.
Samples may be lost at the end: this computer was too busy, and this Linux does not say how many.
```

"Too few" is below 1,000. With one it is `1 sample`, here and in the first line, and `1 sample was lost: ...`. The last line is only for a Linux before 6.0; "The samples" says why.

**3. The files,** the largest share first. In each the functions, the largest first. In each function its loops and lines, in the order of the source.

- **A function** is shown when it has 1% or more. In it, each line and each loop with 0.1% or more.
- **`...`** stands where lines between two shown ones are left out.
- **A loop** stands before its first line, with the share of everything in it, loops inside it too. Its name is its own, as in `loop crawl {`, or the label from the map, `one_loop1`. The label is what `jp10 asm` shows. A function that a loop calls has its own share, and is not in the loop's: a loop that only calls has little.
- **The text** of a line is as in the source, spaces too.
- **A library** has its own block, as any file: `lib/print.j10`, or the program's own `apps/mdedit/mdtext.j10`. The path is written as `jp10 asks` has it: the program as given on the command line, a library beside it with the program's folder in front, and one of JP10's own as `lib/NAME.j10`, where the map has the whole path.
- **A file's share** is of all its functions, shown or not. A file with no function of 1% has no block: its functions are among the "more functions" of the rest.

**4. The rest:**

```
  0.3%            libc.so.6
  4.0%            133 more functions, each below 1%: jp10 time --all shows them
```

First what is outside the map, one line for each file, the largest first, from 0.1%. `[vdso]` stands as Linux calls it. An address in none is `outside the program`. `Linux, for no known line` is time in Linux that Linux gives no line for ("The samples"): its share stands in both columns. The routine all tests of `--check` go to has no file and no line in the map: it is `jp10.check_fail` here, from one sample on. The last line is left out when there is nothing more. With one it is `1 more function, below 1%: jp10 time --all shows it`. All of these stand where functions do.

**`--all`** shows every file that has a sample, whole: each line of the source, with its share if it has 0.1% or more, and `...` never. Functions and loops have their lines there too. Files stand in the same order.

**The columns:** the share in 6 places, two spaces, Linux in 6, two spaces, then the text: a file at once, a function 2 further, a loop 4 further. A line has its number in 8 places, two spaces, and its text. A share is rounded to one decimal, half up, in whole numbers: `(count * 1000 + all / 2) / all`. Linux is left empty below 0.1%, and the whole column when Linux is not counted. Nothing is coloured, and no line is cut.

## The first target

`self/check check apps/mdedit/mdedit.j10`, with everything of `eccec42`. On December 26 it took 6.9 s, and `./jp10` 0.59: 11.6 times as long.

**The reference** was taken with the `perf` program on December 27, 2026, on a quiet computer: three runs, a sample each 1,000,000 cycles, and each address looked up in the `.jplmap`. `perf` is only what the tool is held against. Nothing in the tool uses it.

| Function | Run 1 | Run 2 | Run 3 | Middle | Its largest loop | Lines |
|---|---:|---:|---:|---:|---|---|
| `eq`, `self/drive.j10` | 74.9% | 74.6% | 73.4% | 74.6% | `eq_loop1`, 66.2% | 1485-1490 |
| `find_const`, `self/check.j10` | 9.3% | 9.3% | 9.5% | 9.3% | `find_const_loop2`, 9.0% | 5179-5190 |
| `find_decl` | 8.3% | 8.4% | 9.7% | 8.4% | `find_decl_loop2`, 7.3% | 5417-5429 |
| `find_shape` | 1.6% | 1.7% | 1.8% | 1.7% | `find_shape_loop2`, 1.5% | 5226-5237 |
| `find_lit` | 0.5% | 0.5% | 0.5% | 0.5% | | |
| all five | 94.8% | 94.6% | 94.9% | 94.8% | | |
| samples | 32,046 | 32,333 | 33,587 | | | |
| other programs, in cores | 0.04 | 0.16 | 0.19 | | | |

These five functions look up names, one by one. The second loop of each `find_` goes through the names of the libraries, and `gtk3` has 19,163. `./jp10` has a table for that (`name_at` in `src/check.c`).

**This is the acceptance example.** The tool is right when

- `eq` is first, `find_const` and `find_decl` are the next two in either order, and `find_shape` is fourth. In run 3 `find_decl` came before `find_const`;
- each of the five has a share within 2% of all of the middle one. `find_lit` needs no place of its own: `check_functions` has about as much.

As with `jp10 notes`, `self/` is not made faster before the tool has shown it. Then the same command measures the cure.

**It runs on a checkout of `eccec42`,** a worktree of its own, on disk, and that commit does not change. The `apps/` are those of `eccec42` too. `make` there first writes its `self/where.j10`, with the path of its own `lib/`.

**The target builds against the `lib/` of `eccec42`, and not today's,** so a later change to `lib/` cannot move the reference. Two things have to name that folder, and both do it by the `where.j10` of the checkout:

- **the program that is measured,** for what it reads: `lib/gtk3.j10` and the others that `mdedit` uses;
- **the `jp10 time` that builds it,** for the libraries that go into it, such as `lib/heap.j10`. A translator takes them from the `lib/` of its own `where.j10`, not from beside the file it builds. So the tool for this example is a copy of the day's `self/` with the `where.j10` of the checkout in the place of its own, built by the `./jp10` of the day.

What can still move it is the translator, when it makes other instructions for the same source. Then `perf` on the same program shows it, as below.

The source uses `ask` and no C, so 2.0 takes it as it is, and the example can be run at any later time, also after the cure.

**It is measured on a quiet computer,** as the reference was: on a busy one `eq` alone is 14% of all away. When a share is off by more than 2%, `perf` is run again on the very program that `jp10 time` built, by turns with it, before the tool is called wrong.

**The first version of this paper had `1ccc5ae` here.** 2.0 refuses that source, as its system calls go by `call`. The five functions, `gtk3.j10` and `mdedit` are the same in both commits. Its trial had 43,196 samples, more than fit into the 7.4 s that `asm` of the same file took, even at the processor's top speed. What else ran then was not written down. A partly busy computer would explain it: the samples, the 64.0% of `eq` and the 14.2% of `find_const` all lie between those of the quiet and the busy runs. It is not proved.

For `jpterm`, without `gtk3`, the picture was another in the trial, on `1ccc5ae`: `heap.set_head` 20%, nearly all of it Linux giving memory; `eq` 11%; `copy_bytes` 10%.

## How it works

### Starting

1. `jp10` builds, in the child of the guardian, as for `run`. The child sets `ready` and ends.
2. The guardian clears up. When it read a signal, or refused a path, nothing is run, and it ends as it does for `run`. Otherwise it lets the signals through, and turns off `prctl(36, 1)` with `prctl(36, 0)` before the program is started, as for `run`. So what the program leaves behind does not become its child, and it does not wait for it. Then it goes on as `jp10 time`, and the rest is its work.
3. It reads the map, and compares the build ID in it with the one in the program. What the build knew went with the child, so all the report needs comes from the map: the files, and whether it was built with `--check` or is a test build.
4. It makes two pipes, closed at `execve`, and a child. The child waits for a byte from the first pipe.
5. The parent opens the counter for the child, switched off, to start by itself when the child becomes the program. It maps the memory where Linux writes the samples.
6. It sends the byte. The child sets INT, QUIT and the signals held back as they were before `jp10` began, as for `run`, and becomes the program with `execve`. There is no shell between, and the arguments and the environment go as they are. If that fails, it sends the error through the second pipe, which closes by itself when it does not, and ends with `ask exit_group(127)`.
7. The parent reads samples whenever half the memory is full, and once more when the program has ended.

The parent ignores Ctrl+C and Ctrl+\ from step 6 on. The child does not. If the parent dies before step 6, the child's `read` gives 0, and it ends: each of the two closes the ends of the pipes that are the other's.

**In `self/`:** `start_guard` gets a `TO_TIME` beside `TO_RUN`, with the same names to remove. The guardian gives back 1, or 2 when a warning could not be written, and then `jp10 time` ends with 1. With `JP10_NO_GUARD=1` the build and the rest are one process, as for `run`.

**The program inherits `JP10_NO_GUARD`** with the rest of the environment. That is how `JP10_NO_GUARD=1 jp10 time self/check.j10 build FILE` measures the process that builds.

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
| `read_format` | 0x10 | the counter says how many were lost, from Linux 6.0 on |
| `sample_regs_user` | 0x104 | `rcx` and the address in the program |

`perf_event_open` was the one system call that was missing. It is in `lib/syscalls.j10` now:

```
syscall 298 perf_event_open(rdi attr: *u8, rsi pid: i32, rdx cpu: i32, r10 group: i32, r8 flags: u64)
    returns rax i32
    changes rcx, r11
```

It cannot clash with a program's function, as only `ask` calls it. What `samples.j10` asks for goes up through the `asks` lines to `start`, as `self/` is not `lib/`.

The call: `pid` is the child, `cpu` -1, `group` -1, `flags` 8 (closed at `execve`).

**When it is refused:**

| Answer | Then |
|---|---|
| -13 or -1 | again without Linux's own time (flag 0x20); if that is refused too, the message below |
| -2, -95 or -19 | the processor's counter is not there, as in many virtual machines: again with `type` 1 and `sample_period` 250000, a clock of 0.25 ms. Then as above |
| -22 | again without `read_format`, which a Linux before 6.0 does not know; if that is refused too, the message |
| any other | the message |

**The clock is second best.** In a program's own code it gives the same shares as the cycles: 27.6% and 27.3% for `slow`. But it cannot interrupt the way out of Linux. So in the program that reads bytes, 47% went to the line after the `read`.

### The samples

`mmap` gives one page that says where Linux writes, and 128 pages of records, together the 516 KB that Linux allows every user (`perf_event_mlock_kb`). At 48 bytes each that is 10,900 samples, over two seconds of work. In the trial none was lost.

- `data_head`, at byte 1024, is how far Linux has written, and `data_tail`, at 1032, how far `jp10` has read. Both only grow, and the place is what is left after 524288. A record may go over the end, so it is read 8 bytes at a time.
- `data_head` is read before the records, and `data_tail` written after them. The processor keeps that order, and so does JP10, which moves no instruction.

| Record | Used for |
|---|---|
| 9, a sample | its address, or in Linux that of the program |
| 2, lost | the count in it goes to "samples were lost", when the counter itself cannot say |
| 10, mapped | from, length and name: what is outside the map |
| others | passed over, by their size |

**What is lost at the end:** Linux writes how many it lost with the next record it has room for. When the program ends while the memory is full, no record comes, and the report first said nothing at all. So `jp10 time` reads the counter once, after the program's end, and it gives the number of all that were lost (`PERF_FORMAT_LOST`). A Linux before 6.0 cannot do that. There the last look at the memory decides: when so much was unread that a record may have had no room, less than 4,608 bytes, and nothing came after it, the report says that samples may be lost.

**A sample in Linux** has the program's registers. The address is that of the instruction Linux goes back to. After a `syscall` that is the next one, which may be on the next line. The processor puts the same address in `rcx` at a `syscall`, and nowhere else. So when `rcx` and the address are equal, one byte before it is in the `syscall`, and that is what counts. In any other case, such as a page of memory, the address is right as it is. **Some samples in Linux have no registers of the program:** at its start and end, and in some instants of any system call, all through the run. In a program that only reads bytes they were 2 to 3% of all. Linux does not say for which line they are, and nothing is guessed: they count as `Linux, for no known line`, a line among "the rest". So do those before the program's file is mapped, whose registers are still those of `jp10`.

### From addresses to lines

The map is read into arrays of `func`, `loop` and `line`, which it has in order. Each sample is found by halves in the lines, the functions and the loops: about 40 steps for the map of `self/check`, which has 42,000 entries, and it counts one up. A loop's count goes to the loops around it at the end. The samples themselves are not kept, so a long run takes no more memory than a short one.

A line with several ranges is one line in the report.

## The core of it, in JP10

As the trial had it, but with starting values for structs, `else if` and `ask`, which both translators have now. It is built, in `self/samples.j10`; what stands here is the draft it was made from.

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
#     asks    perf_event_open
function open_counter {
    regs  rsi pid  : i32
          rdi a    : *Attr
          rbx fd   : i32

    preserve rbx {
        lea cycles, a
        mov ask perf_event_open(a as *u8, pid, -1, -1, 8), fd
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
```
jp10: error: out of memory
    Close other programs and try again.
```

- `TEXT` is what `error_text` of `lib/files` says of the number. The one that X could not be run is that of `jp10 run`.
- **A report that cannot be written** has no message, as it goes to standard error itself: status 1.
- **Out of memory** is what `jp10` says everywhere. It can come when the map is read, and then the program has not run. It can also come while the program runs, as `jp10 time` notes each file that is mapped. Then the program runs to its end, no report is given, and the message comes in its place, with status 1 whatever the program ended with.
- **The program has not run** when any other of these comes. It is built, and stays, with its map.
- **A source file that changed while the program ran:** its checksum is not that of the map. Then its lines are shown with their numbers and shares, and in the place of the text stands `(changed since the build)`, once, beside the file's name. With `--all` too, such a file has only the lines with a share, as the others are not known; its functions and loops are all there.
- **A program without one sample** gets the first line, `Only 0 samples: ...`, and no table.
- **Wrong use** gives the usage text, status 2. **A library** gives the message of `jp10 build`.

## asm blocks

They are deprecated. As long as they are in the language:

- A harmless block has its lines in the map, so each has its share. `rep movsb`, or a loop written in GAS, shows at its line.
- Any other block counts as its first line, as the map says.
- A loop inside a block is not in the map, so it has no name.
- A `syscall` in a block is as any other: its time in Linux is at its line, if the block is harmless.
- A block that changes `rcx` just so that it is the address of the next instruction can fool the rule for system calls by one line. Nothing else can go wrong: the tool reads registers and changes none.

## What it does not do

- **Who called.** `eq` has 75%, but not for whom. In the target it is plain from the rest. In another program it may not be. It can be had: Linux can give the top of the stack with each sample, and the program's `.eh_frame` says where the return address is. That is a reader of that table and a second count, so it is left for later.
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

Nothing in `src/` changes. The declaration goes into `lib/syscalls.j10` in main. Three messages list the system calls and get a name more: `ask_unknown`, `asks_unknown` and `asks_asm_unknown` in `tests/errors/`. `tests/ask/every.j10` asks for each one, so it gets a function too, and its expected file with it. `./jp10 time` stays a wrong use, with a test. No message of `src/` names `time`.

`tests/loudcheck.sh` stays as it is. It wants the commands of its list and those of the usage to be the same, and `./jp10` has no `time`. So `self/wtest.sh` takes the line of `time` out of the usage it hands over, as it does for `learn`, and tests a report that cannot be written itself.

### The JP10 side, in `self/`

1. **The records, exactly:** a program that fills the memory by hand and calls the reader: one of each kind, an unknown one, a record over the end, one that ends just there, an empty one, `data_head` past 4 GB, a sample in Linux with `rcx` equal and not equal, one without registers.
2. **The report, exactly:** a program that sets the counts by hand for a small map and compares the text to the byte: the limits of 1% and 0.1% from both sides, `...` in the middle and none at an end, loops in loops, two ranges for a line, a tie in the order, rounding, `--all`, each line of "what to know", `jp10.check_fail`, `Linux, for no known line`, the path of a library of each sort, one and several more functions, a changed source, no samples.
3. **The search:** for each address of the map of `self/check`, from the first to one after the last, the line, function and loops found by halves are those of a picture made without a search: each range is painted over its own addresses, one after another, and a loop inside another over it. (This paper first said found one by one. For 461,969 addresses and 42,000 entries that is some ten thousand million steps, and painting is as independent of the search, in 0.06 s.)
4. **Known truths, run for real:** `k.j10`, where the two functions and loops are within 5% of what a `clock_gettime` around each says; the program that reads bytes, 80% or more on its line and in Linux, and some in each quarter of the run under `Linux, for no known line`, which the report shows by that name; one that sleeps, with nearly no samples; one with a function in a library; one that uses C, with `libc.so.6` in the report. The limits are wide, as a busy computer moves them. A failure is run again alone before it counts.
5. **The program is left alone:** its output, input and status are those of `jp10 run`, for `wc`, `tac`, one ended by a signal, and one that fails. Arguments with spaces, quotes, and none. INT, QUIT and PIPE ignored from the start are so in the program. A `term` program in a terminal of the tests.
6. **Ctrl+C** in a terminal of the tests: the program ends, and the report comes.
7. **`--check` and the test build:** the line that says so. The counts for a line are of all its ranges.
8. **What is refused:** `perf_event_open`, `mmap`, `fork`, `pipe2` and `execve` fail one at a time, made to by the tests' `stopat`. The message, the status, and no child left. The answers -13, -2 and -22 lead where the table says. The map of another program, half a map, and a map of version 2. When `execve` fails, nothing is written twice. `fork` is refused twice over: the guardian's, which stops at the first tool as `drop-c.md` says, and that of `jp10 time`.
9. **`perf_event_paranoid`** at 2, 3 and 4: in the gate a file of the test stands in its place, in a namespace of its own, and `perf_event_open` is refused by `strace`. A real change of the setting needs `sudo`, so that was one short check by hand, by Ted, on December 28, 2026: at 2, a report without Linux's own time that says so; at 3 and 4, the message above with the number; and back at 1, the whole report. Done.
10. **The acceptance example,** on the checkout of `eccec42`, as "The first target" says. It takes ten seconds, a quiet computer and a worktree, so it is not in the gate.
11. **The one difference:** the usage text and the message about `--check`, as said above. A second line more, another word, or the line missing, and the gate fails: tried with a copy of each. No count of notes after `time`.
12. **Its own cost:** `self/check` on `jpterm`, with and without, best of five: at most 5% more processor time. On `mdedit` none lost.
13. **Under the guardian,** what `drop-c.md` left for `time`: stopped at every call and by each of the five signals during the build, as `run` in `self/jtest.sh`, and nothing is left and nothing is run; `ready` as 2 and -1; a refused path; a warning that could not be written, and then the program runs, the report comes and the status is 1. A program that leaves a process running for 60 seconds: the report and the end come within a second of the program's own end, and that process runs on, until the test ends it. The same without a guardian.
14. **What cannot be written:** the report on a full disk, with room for a part, and with standard error closed: status 1, also for a program that ends with 5, and the program's own output is whole.
15. **What is lost:** `jp10 time` is stopped by a signal while a program fills the memory, once until it is full and once until the program has ended. Both times the report says so, the second time with all of them, and as not known for a Linux that refuses `read_format`.
16. **`broken.sh`:** one byte before the address left out; Linux's samples counted twice; `data_tail` not written; a record over the end read past it; the end of a range taken as in it; a loop's count not given to the one around it; the limit of 1% for lines; the lost not counted; the parent ended by Ctrl+C; the program run though a signal was read; `prctl(36, 0)` forgotten, so that `jp10 time` waits for what the program left; the 1 for what could not be written forgotten; the signals not put back for the program; the pipe's other end left open, so that the child waits for ever.

Where Linux does not allow samples, points 4, 6, 10 and 12 are skipped, and the gate says so. A skip is not a pass.

**The order:**

1. The reference, with `perf`. Done.
2. This paper.
3. The declaration, in main, by jpterm. Done.
4. `samples.j10` with point 1. Done.
5. The reading of the map with point 3, in `readmap.j10`. Done.
6. The report with point 2, in `report.j10`. Done.
7. The command under the guardian, with the rest, in `time.j10`, and with the build ID of the map compared with that of the program. Done, and so is the check by hand of point 9.
8. The acceptance example. Done on December 28, 2026, on a quiet computer: in three runs `eq` had 75.4%, 73.6% and 74.6%, `find_const` 9.0%, 9.8% and 9.4%, `find_decl` 8.3%, 9.4% and 8.7%, and `find_shape` 1.6%, 1.7% and 1.7%, in that order each time. `find_lit` is under the 1% from which the report shows a function, as in the reference.

Then the cure, which is step 2 of `audit.md`. Done, in 7b9be73: `self/check` finds a name through a hash table, and `check` of `mdedit` takes 0.5 s of processor time, where it took 6.5.

## Decided by Ted

1. **`jp10 time` is in the JP10 translator only,** and `src/` stays without it. It is the one documented difference between the messages of the two that stays, and the gate allows exactly that.
2. **It builds each time,** and does not take a program that is there already.
3. **What is shown:** functions from 1%, lines from 0.1%, and all with `--all`. On standard error, when the program has ended.
4. **Time in Linux is counted for the line that asked,** in a column of its own.
5. **Cycles, and a clock only where there are none.**
6. **Who called is left for later.**
7. **`self/` is not made faster before the tool has shown the five functions.** They are looked for in a checkout of `eccec42`, which is fixed (December 27; it was `1ccc5ae`).
8. **The order of the five:** `eq` first, `find_const` and `find_decl` next in either order, `find_shape` fourth, and `find_lit` only within the 2% (December 27).
9. **The reference is three runs on a quiet computer** (December 27).
10. **The target builds against the `lib/` of `eccec42`,** and not today's (December 27).
11. **Steps 1 to 6 go on beside the instruction table,** and step 7 waits until it is in `self/` (December 27).

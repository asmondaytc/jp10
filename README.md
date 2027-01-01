# JP10

JP10 is a structured assembly language for x86-64 Linux. You write real
instructions, with names for registers, declared functions, and blocks
instead of labels; `jp10` checks what you wrote and turns it into GNU
assembly, line for line, with nothing hidden. It is at version 2.1:
code you have written keeps building and keeps doing the same. The rare
change that affects it is in the release notes, and `jp10 upgrade` finds
each place: see the [reference](docs/reference.md#24-commands). 2.0 made one:
system calls are written with `ask`.

JP10 should be judged by how well it serves the programmer working close to
the machine, not by how successfully it imitates the conveniences of a
high-level language. (from an outside review, Dec 2026)

JP10 is checked assembly, not a memory-safe language. What `jp10` does not
catch is in [PLAN.md](PLAN.md#2-decisions), chapter 2, under "Known weak
areas".

Since 2.0 `jp10` is written in JP10 itself: `self/check.j10`. It uses no C.

```
program count
use print

functions
    start()

code
function start {
    regs  rbx number : i64

    mov 1, number
    loop {
        call print(number, "\n")
        inc number
        cmp 3, number
    } jle                              # 3 or less: go back
    call exit(0)
}
```

`jp10 run count.j10` prints 1, 2 and 3. Keep `number` in `rcx` instead, and
`jp10` refuses it, because printing destroys `rcx`:

```text
count.j10:14: error: number is in rcx, which print_end on line 13 destroys
    Put it in a register print_end keeps, such as rbx, or preserve it first.
```

## New in 2.1

- **`jp10 learn FILE.c`** shows C as gcc compiled it, in JP10. Before, only
  `jp10-seed` had it. [docs/learn.md](docs/learn.md)
- **`jp10` finds its libraries beside itself,** so the program from a release
  works in any folder.
- **`--check` tests an index in the argument of a call too,** as in
  `call print(list[i])`.
- Messages say more: which line leaves a value empty, and what borrows `r11`.
- `jpterm` rarely shows a half drawn picture, and every clear red stays red
  with `--palette green` or `amber`.
- Many repairs, listed in PLAN.md under "Notes for version 2.1".

What 2.0.2 builds, 2.1 builds.

## New in 2.0

- **`jp10` is written in JP10.** The translator in C comes with it as
  `jp10-seed`: it is there to build `jp10`, and the two are tested against
  each other. `as` and `ld` alone can build `jp10` too, from the
  `self/check.s` of a release.
- **`ask`,** for system calls: `ask write(1, text, length)`. A function lists
  those it makes after `asks`, and `jp10 asks FILE` lists those of a whole
  program. `jp10 upgrade FILE` changes a program of 1.x.
- **`jp10 time FILE`** runs a program and shows which lines took the time.
- **`jp10 notes FILE`** lists what a program has and does not need, and
  `jp10 instructions` the words of JP10, for programs to read.
- In the language: `else if`, a call on one side of a test, `trap`, and
  starting values for structs.
- New libraries: `wide` and `bitops`.
- **`jp10 learn` is not in 2.0:** there it is `jp10-seed learn`. Since 2.1
  `jp10` has it.
- `asm` blocks are deprecated, and a later release removes them.

What 1.4 built and 2.0 refuses, and all the rest, is in PLAN.md under "Notes
for version 2.0".

## New in 1.4

- **jpterm,** a terminal window that talks to the X server with system
  calls only, no C library: `apps/jpterm`. [docs/jpterm.md](docs/jpterm.md)
  says how to use it, and works through a small program with its window
  library. It has:
  - copy and paste, with the mouse and with Ctrl+Shift+C and Ctrl+Shift+V;
  - a double click that takes a whole web address;
  - the lines that went off the top: 32 MB of them, or what `--back MB` says;
  - long lines that flow to the new width when the window gets another size;
  - the wheel, which goes through those lines, and in less, man or vi sends
    arrow keys.
- `run_exec` in `process`, for a copy that `fork` made: it finds a program
  in `PATH` and becomes it.
- New system calls: `socket`, `connect`, `sendto`, `uname`,
  `clock_gettime`, `rt_sigprocmask` and `signalfd4`.
- `--check` works on big programs: the heap's guard mode no longer runs into
  Linux's limit on memory mappings. Above 16,000 pieces in use it says what it
  then catches later than on the guilty line.
- The heap is faster with many pieces: in `bench/heap`, the program's own
  time is down to as little as a sixth.
- An `if` on two decimals that needs two scratch registers, such as
  `if a[j] < b[j]` with `j` an `i32`, says so; it stopped with an internal
  error.
- Other fixes, listed in PLAN.md under "Notes for version 1.4".

One kind of program that 1.3 built is refused: one with a function of its
own named as one of those seven system calls or, with `use process`,
`run_exec`. Rename yours.

## New in 1.3

- **GTK.** `use gtk3`: windows, buttons, text boxes and dialogs, through
  GTK 3. [docs/gtk.md](docs/gtk.md) works through a small program, and
  `apps/mdedit` is a whole one: a markdown editor with a preview.
- **Other programs.** `use process`: `run_wait` runs one and waits,
  `run_capture` gives it text and takes what it writes, and `run_forget`
  starts it and goes on.
- `0` where a C function takes a callback, for none.
- `file_replace` in `files` saves a file without ever losing the old one.
- `jp10 build` never writes over or deletes a file it did not make.
- `jp10 build`, `learn`, `header` and `users` leave nothing in `/tmp` when
  they fail or a signal such as Ctrl+C stops them, and stop the `gcc`, `as`
  or other tool they were running.
- `jp10 header --again FILE` leaves no `FILE.new` when it fails or is
  stopped; `FILE` stays as it was.
- `jp10 header` gives a C library's own names for `char`, such as GTK's
  `gchar`, as text; and names are found faster in a large library.
- [docs/ai-start.md](docs/ai-start.md), one page for AI agents.

Two kinds of program that 1.2 built are refused: one with a library of its
own called `gtk3` or `process`, and one with a function named as a new one
it now gets, such as `rename`, `fsync` or `fork` in `syscalls`. Rename yours.
The notes are in PLAN.md under "Notes for version 1.3".

## New in 1.2

- **SDL.** `use sdl2`: windows, keys and sound, through SDL2.
  [docs/sdl.md](docs/sdl.md) works through a small program, and
  `games/lightwall` is a whole game, with a version that plays as text.
- `return f(x)`: a call's result returned straight away.
- One constant with a variable index, `ways[k - 1]`, and `\r` in strings.
- `jp10 header` writes unions, every whole-number `#define` and every one
  that is a string; what it leaves out it lists, with the reason.
- Only the texts a program uses go into it.
- Fixes, listed in PLAN.md under "Notes for version 1.2".

One kind of program that 1.1.1 built is refused: one with a library of its
own called `sdl2`, as JP10 now has one of that name. Use JP10's, or rename
yours. A description file made again with `jp10 header --again` can also ask
for changes; the notes say which.

## New in 1.1

What it has that 1.0.1 has not:

- `rol` and `ror`; `offsetof(STRUCT, field)`; `reads` pointers on the
  stack, in `data` and in struct fields, and the type `*reads *u8`.
- The libraries `files`, `sort`, `strbuf` and `hash`, and `bytes_equal` in
  `strings` (docs/reference.md, sections 18 to 21).
- `jp10 users` and `jp10 public`, and the list of every public declaration
  that `make test` keeps.
- Fixes, listed in PLAN.md under "Notes for version 1.1". One of them
  refuses something that was never safe and that 1.0.1 took: taking the
  address of a list of `reads` pointers as a pointer without the inner
  `reads`.

**`jp10 learn`** (from 2.1; in 2.0 it is `jp10-seed learn`).
`jp10 learn FILE.c [NAME] [-- OPTIONS]` shows each function of a C file as
gcc compiled it (`-Og`), in JP10, with the C beside it: for reading, not a
C compiler. The lessons in `learn/` show it, and
[docs/learn.md](docs/learn.md) works through one.

- It writes whole numbers, decimals, pointers, text, structs and arrays of
  them, `if`, loops and `switch`. It also writes calls between the functions
  of the file, and calls to the C library through `use cstd` and `use cmath`.
- It refuses what it cannot write exactly, and shows the C line, gcc's
  instruction and the reason. Among these are structs with no name or given
  as values, global variables, variables on the stack, `main`, and C's
  silent cut of a `long` to an `int`.
- A refused function gets no JP10, and `jp10 learn` then exits with 1.

**1.1.1** fixes two things that running 1.1 on Ubuntu 24.04 with gcc 13
found. The notes are in PLAN.md under "Notes for version 1.1.1".

- `jp10 learn` wrote a `lea` that writes the register it reads, under a new
  name, in a way `jp10 check` refused.
- The lessons' expected text is gcc 16's, so it is compared only with
  gcc 16. With another gcc that comparison is skipped, with a line that
  names both versions, and the rest still runs.

The tags `v1.0`, `v1.0.1`, `v1.1`, `v1.1.1`, `v1.2`, `v1.3`, `v1.4`,
`v2.0`, `v2.0.1`, `v2.0.2` and `v2.1` are the releases.

JP10 is free software under the MIT license: see [LICENSE](LICENSE).

[docs/from-the-designer.md](docs/from-the-designer.md) is an introduction
from JP10's designer. To learn the language, start with
[docs/getting-started.md](docs/getting-started.md). AI agents start with
[docs/ai-start.md](docs/ai-start.md).

| Page | About |
| --- | --- |
| [Reference](docs/reference.md) | The whole language, the libraries and the commands |
| [Cheat sheet](docs/cheatsheet.md) | The same in short |
| [docs/sdl.md](docs/sdl.md) | Windows, keys and sound |
| [docs/gtk.md](docs/gtk.md) | Desktop programs |
| [docs/jpterm.md](docs/jpterm.md) | A window with no C at all |
| [docs/learn.md](docs/learn.md) | C as gcc compiled it, in JP10 |
| [docs/why.md](docs/why.md) | Why JP10 is the way it is |
| [PLAN.md](PLAN.md) | The design |
| [docs/history.md](docs/history.md) | How it was built |

## What you need

- x86-64 Linux
- gcc, make, as and ld (on Debian and Ubuntu: `apt install gcc make binutils`;
  on Fedora: `dnf install gcc make binutils`)
- the commands every Linux has: sh, cat, grep, sed, awk, sort, diff and so on

That is all `make test` needs. To build programs `jp10` itself needs only as
and ld; gcc builds `jp10-seed`, reads C headers for `jp10 header`, and links
programs that use C.

## Building and installing

```text
make                        # builds jp10-seed and jp10 here; they find their libraries in lib/
make test                   # every test, before a push (about 45 minutes on a quiet machine)
make check                  # the quick run, for everyday work (6 to 8 minutes)
make apps                   # jpterm and mdedit, in apps/ (mdedit needs GTK 3)
sudo make install           # jp10 and jp10-seed in /usr/local/bin, lib/ in /usr/local/share/jp10
make install DIR=$HOME/jp10 # or all of it in a folder of your own
export PATH="$HOME/jp10:$PATH"
```

`jp10` looks for `lib/` beside itself, then in `../share/jp10/lib`, and then in
the path built into it. So the folder of `make install DIR=FOLDER` can be moved,
and the program from a release works in any folder. It takes only a `lib/` of its
own version. `jp10-seed` knows only the built-in path, and so does the `jp10`
of 2.0.2, so leave those two where they are. In the project's folder
`./jp10` is `self/check`, which `jp10-seed` builds from `self/check.j10`.

`make test` and `make check` use every core (`nproc`) where tests can run
side by side, but no more than one for each 2 GB of memory that is available:
each translator a test starts may take 2 GB. They say how many at the start.
`JP10_JOBS=2 make test` uses at most two, and `JP10_JOBS=1` runs everything
one after another.

The tests are in numbered sections, and a run stops after the first section
with a failure. `JP10_FIRST="7 36" make test` runs those two before the rest,
`JP10_SECTIONS="7 36"` runs only those, and `JP10_GO_ON=1` goes on after a
failure.

## What is optional, and what each gives you

| Install | Gives you | Debian and Ubuntu |
| --- | --- | --- |
| gdb | Debugging: gdb shows your JP10 source lines, steps through them and shows the call stack. The editor's debugger uses it. The tests of debugging need it | `gdb` |
| pkg-config | Programs that use C libraries found through pkg-config (`link pkg-config NAME`), and `jp10 header NAME HEADER PKG` | `pkg-config` |
| A C library's development package | Calling that library from JP10, through a description file `jp10 header` writes. The tests check it on zlib, SDL2, ncurses and GTK 3 when they are installed | `zlib1g-dev`, `libsdl2-dev`, `libncurses-dev`, `libgtk-3-dev` |
| Lite XL 2.1 | The editor plugin: build, run, error marks, the register panel and its lights, debugging, declaring names (`editor/lite-xl`) | from lite-xl.com, as `lite-xl` or an AppImage in PATH, or `LITE_XL` set to it |
| xfce4-terminal or xterm | Full-screen programs (those that `use term`) run from the editor in a terminal window | `xfce4-terminal` or `xterm` |
| Xvfb, xdotool, xwd and xmodmap | The tests of the editor, SDL, lightwall, GTK and mdedit in a real window, on an X display of their own, with pictures of it | `xvfb xdotool x11-apps x11-xserver-utils` |
| Xvfb, xdotool and Xlib's headers | The tests of jpterm and its window library. With tmux 3.8 or newer the screen model is compared with it too, and with less and Vim those are typed at in the window | `xvfb xdotool libx11-dev tmux less vim-tiny` |
| cmark and pandoc | The tests of mdedit's markdown against theirs | `cmark pandoc` |

C's own library and its math library (`use cstd`, `use cmath`) come with
gcc and need nothing more.

## The tests

`make test` runs every test it can. A part that needs something that is
not installed is skipped, never counted as a pass, and listed at the end
with what to install for it:

```text
996 passed, 0 failed, 16 skipped

Skipped, because something they need is not installed here ...
  - gdb: source lines, stepping and the call stack (section 3)
      it needs gdb (Debian and Ubuntu: apt install gdb; Fedora: dnf install gdb)
```

With `JP10_NO_SKIP=1 make test`, every skip is a failure instead, for a
computer where everything should run. `make sanitize` runs the same tests
with a copy of `jp10` built with gcc's address and undefined-behavior
sanitizers.

## C libraries

A C library comes into JP10 as a description file, which
`jp10 header` writes from the library's header:

```text
jp10 header zlib zlib.h zlib > zlib.j10
```

The file says which version of the library it was made from, and how. If
the version installed is a different one, a program that uses the file
gets a warning with the command that makes it again for that version:

```text
jp10 header --again zlib.j10
```

SDL2 comes with JP10 that way: `lib/sdl2.j10`, for `use sdl2`, is what
`jp10 header` wrote for SDL 2.32.76. With another version installed, the
same warning says how to make it again. [docs/sdl.md](docs/sdl.md) shows
how to use it. GTK 3 comes in the same way: `lib/gtk3.j10`, made from GTK
3.24.52, for `use gtk3`, and [docs/gtk.md](docs/gtk.md).

A program that uses a C library that is not installed gets one message,
at the library's link line, naming the library and saying that its
development package is needed.

`lib/cstd.j10` and `lib/cmath.j10` are written by hand, for C's own
library, which keeps these functions the same in every version; `make
test` checks them against the headers installed.

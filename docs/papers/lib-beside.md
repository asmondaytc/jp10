# jp10 finds its lib/ beside itself

A design paper for 2.1, of December 29, 2026. Approved by Ted that day, with the version of `lib/` added. The last section has what he decided. It is built, for 2.1.

Decided already: `jp10` looks beside itself first, and then in the path built into it. So the tarball of the program works from any folder.

Before 2.1 only the built-in path counted. The tarball of 2.0, unpacked in another folder:

```
jp10: error: cannot open /usr/local/share/jp10/lib/syscalls.j10
    Check the file name and that you can read it.
```

`jp10 users read .` was worse there: it said that no library declares `read`, as if it had looked.

## How jp10 finds itself

**It asks Linux: `readlink("/proc/self/exe")`.** The answer is the whole path of the program that runs, with every link followed. LLVM, Rust and Zig do the same on Linux. Tried with a small C program:

| Started as | `/proc/self/exe` | the first argument |
|---|---|---|
| `./link`, a link to `d/bin/l` | `.../d/bin/l` | `./link` |
| `link`, found through `PATH` | `.../d/bin/l` | `link` |
| after its file was removed | `.../d/bin/l (deleted)` | `./link` |

- **The first argument is not used.** It is what the caller chose to write, and would need a search through `PATH` and the links followed by hand.
- **Only the folder is kept,** up to the last `/`. That also takes away the ` (deleted)` of a `jp10` that is replaced while it runs.
- **When there is no answer** (no `/proc`, or a path of 4,096 bytes or more), only the built-in path is left. It is never cut short and used.

A link such as `~/bin/jp10` to the unpacked program works. A copy of `bin/jp10` alone, without its `share/`, has only the built-in path.

## The order

`HERE` is the folder of the program.

1. **`HERE/lib`:** what `make install DIR=FOLDER` makes.
2. **`HERE/../share/jp10/lib`:** the tarball, and a plain `make install`. The `..` is worked out first, so no message or debug information has it.
3. **The built-in path:** the project's own folder, where `./jp10` is a link to `self/check` and nothing is beside it, and a copy of the program alone.

**A folder counts when `syscalls.j10` is in it.** That any `lib` is there is not enough: many folders have one. The first that counts is used for everything, and the three are never mixed.

**Only "it is not there" goes on to the next place.** If the file is there and cannot be opened, `jp10` stops with today's message and that path. Going on could silently take the libraries of another version.

`JP10_SYSCALLS` stays as it is: it names another file of declarations, and says nothing about where the libraries are.

## The version of lib/

**`lib/` says which JP10 it belongs to, and `jp10` refuses one that is not its own.** So a 2.1 `bin/jp10` copied alone does not work with the libraries of another version in `/usr/local`, as it would today.

**The stamp is a line in the comment at the head of `lib/syscalls.j10`:**

```
# This lib/ is of JP10 2.1
```

- **It is in that file, and not in one of its own,** because a folder counts by that file already. It is opened anyway, whoever copies `lib/*.j10` copies the stamp too, and there is no folder that counts and has lost it by accident.
- **The version has to be the same to the letter** as what `jp10 --version` prints. 2.1 and 2.1.1 are two.
- **It holds for each of the three places,** the built-in path too. A folder of another version is not passed over: `jp10` stops there, as for a file it cannot read.

```
jp10: error: this jp10 is 2.1, and its libraries are of 2.2
    The libraries are in /usr/local/share/jp10/lib
    Keep bin/ and share/ of one release together, or run make install in the source.
```

Without a stamp the first line ends in `of 2.0.1 or older`, as 2.0.1 and all before it have none. The status is 1.

`JP10_SYSCALLS` does not change this: the stamp is read in the `lib/` that was found, never in the file it names.

**What it does not catch:** two states of the source between two releases, which have the same version, and a single library of another version copied into a `lib/`.

## When there is no lib/

```
jp10: error: jp10 cannot find its libraries
    It looked for syscalls.j10 in:
        /home/ann/tools/bin/lib
        /home/ann/tools/share/jp10/lib
        /usr/local/share/jp10/lib
    Keep bin/ and share/ of the release in one folder, or run make install in the source.
```

The status is 1, as now. Every command that reads `lib/` says it, `users` too. `--version`, the usage and `instructions` go on working without `lib/`.

## make install

**It puts everything where it does now, and still builds the path in.** Four things are new:

- **A folder made with `DIR=FOLDER` can be moved,** and its `jp10` goes on working. Its `jp10-seed` does not.
- **An old `lib/` in the way is refused.** If `/usr/local/bin/lib/syscalls.j10` is there, from a `DIR=/usr/local/bin` of before, it would win over the new one. A plain `make install` stops before it writes anything, and names it.
- **Over another version in the same place** it works as before: `syscalls.j10` is written over too, and with it the stamp.
- **A `DIR` with a space or a `~` stays refused:** `jp10-seed` and `make` still need the path. The message says so.

## The release tarball

**Its files and folders stay the same:** `bin/jp10` and `share/jp10/lib`. It still works in `/usr/local`, and now in any other folder, also one with a space in its name:

```
mkdir ~/jp10
tar -C ~/jp10 -xzf jp10-2.1-x86_64-linux.tar.gz
~/jp10/bin/jp10 run hello.j10
```

It is still built for `/usr/local/share/jp10`, so `self/first.sh build` and `make install` go on giving the same program to the byte. `self/release.sh` gets one step more: it unpacks the finished tarball in a folder with a space in its name, with an empty `/usr/local`, and builds and runs a program there. It also stops when the stamp is not the version that is packed.

The path of `lib/` stands in the debug information of the programs `jp10` builds, as today. So one source built with two unpacked copies differs there. Quotes, spaces, backslashes and line ends in a folder's name are written correctly already: tried with both translators.

## The seed

**The seed does not get it, for good** (Ted): how a tool finds its files is not the language.

- `self/check.j10` uses no new feature of the language, so the seed still builds it. The stamp is a comment to it.
- It touches no contract, no `asks` and no register check.
- `jp10-seed` is not in the tarball. It is built from the source, for the folder it is in.

In the project both use the same `lib/`, so the gate sees no difference. Still, it is one, and it goes in `self/allowed.list` **as a permanent difference, with that reason beside it.** What the C one catches up on at each release is lines for the language and for checks, and never those for commands or tooling (`drop-c.md`, "The seed rule"); this one stays. So it gets a kind of its own, and `self/allowtest.sh` checks that it still holds: beside a `lib/` with one library more, `jp10` finds that library and `jp10-seed` does not, and of a `lib/` with another version `jp10` says so and `jp10-seed` does not.

## What changes in the code

- **`self/where.j10`,** which `make` and `self/first.sh` write, keeps the built-in path under another name.
- **One new function in `self/`** looks in the three places, once, when `lib/` is first needed. `lib_dir` becomes what it found. The 4 files that use `lib_dir` go on using it, also to tell JP10's own files from the user's. `sys_file` follows it.
- **The version** is written once in `self/`, for `--version` and for this.
- **`lib/syscalls.j10`** gets the stamp. A release changes it together with the version, and a test holds it against `--version` of both translators.
- **`jp10 learn`,** when it comes to `self/`, reads the libraries from there too.
- **Documents:** `README.md`, the notes for 2.1 in `PLAN.md`, and the comments in the `Makefile` and `self/release.sh` that say the path is built in.

## How it is tested

In `self/findtest.sh`, a part of the gate, and what needs an installation in `self/itest.sh`, in a `/usr/local` that only the test sees. Each place gets a library that says which one it is, so a test sees which was used, not only that something was.

| Case | What has to happen |
|---|---|
| Each of the three places alone | it is used |
| All three; then without the first; then without the second | the first, the second, the third |
| Started by its whole path, by a relative one, through `PATH`, through a link, and through a link to a link | the same `lib/` each time |
| A folder with a space, a quote, a backslash or a line end in its name | it builds, and the program runs |
| The whole folder moved after `make install DIR=FOLDER` | `jp10` still works |
| A `lib/` without `syscalls.j10` beside it | it goes on to the next place |
| A `syscalls.j10` that cannot be read | it stops and names it, and does not go on |
| No `/proc`; a path that is too long | the built-in path |
| The stamp of another version, a longer one that begins the same (2.1 and 2.1.1), and none, in each of the three places | refused, with both versions and the folder, and the next place is not used |
| A copy of `bin/jp10` alone, with this version in `/usr/local`, and with another | it works; it is refused |
| `JP10_SYSCALLS` set, and a `lib/` of another version | refused |
| The stamp in the project, and `--version` of both translators | the same |
| No `lib/` anywhere, for each command that reads it | the message above, word for word, and status 1 |
| `--version`, the usage and `instructions` with no `lib/` | as always |
| `make install` with an old `lib/` in `/usr/local/bin` | refused, and nothing written |

`self/broken.sh` gets a broken copy for each rule: the order turned round, a place left out, any `lib` taken, a file that cannot be read or a `lib/` of another version passed over, a version compared only at its beginning, a missing stamp taken as good, a path cut short, and ` (deleted)` or a link not dealt with. Each has to be caught.

Then `self/release.sh` runs on the commit and packs its three files in a scratch folder. Nothing of it is published.

## Decided by Ted

1. **Approved,** with the version of `lib/` added: `jp10` refuses a `lib/` that is not of its own version, and names both.
2. **It stays out of the seed for good,** as tooling is not the language. `self/allowed.list` has it as a permanent difference, with that reason.
3. **Who builds it:** the translator the code in `self/`, and jpterm the `Makefile`, `self/release.sh` and the tests of the installation. Both test what they touch, and it goes to Rig as one batch.

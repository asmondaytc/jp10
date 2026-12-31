# self/check without C

A design paper for 2.0, of December 25, 2026, brought up to date on December 26, after `ask` and the failed writes were built, and again on that day after four reviews. All of it is built, also "The 2.0 switch", of December 28. What it says of “today” is how things were before. The last section has what Ted decided.

Decided already: `self/check` stops using C before 2.0 is released. To consider: a guardian, a parent that blocks the signals, waits, and removes the work folder however the child that does the work has ended. **It is what this paper proposes,** and it was tried: see "The trial".

## Why

- **2.0 has to start with `as` and `ld` alone.** Each release has the `.s` of `self/check`. A program that uses C also needs gcc, or C's own files, to be linked.
- **`jp10 asks` can answer for all of it.** What C asks the kernel for is `not seen` today.
- **Contracts get shorter.** C may destroy all 16 `xmm` registers, so they stand in the `changes` of what calls it, and of what calls that: 32 lines in five files.

Nothing changes for who uses it, but for the few cases in "What is not the same": not a message, not a status, not a byte that is written. `./jp10` stays as it is, with its own way of doing this. So the gate goes on comparing two that work differently.

## What there is today

`self/sh.j10` declares 15 functions of C, called in 26 places. Twelve are simple:

| Of C | Places | Instead |
|---|---|---|
| `execl` | 1 | `ask execve`, with the path `/bin/sh`, the list `sh`, `-c`, the command, and the environment `jp10` was given |
| `system` | 1 | "Running the program", below |
| `getenv` | 2 | `env_text`, which calls it today, reads the list Linux gives a program after its arguments |
| `strerror` | 1 | `error_text` of `lib/files`, with the words it lacks |
| `atoi` | 4 | `number_of`, a function of `drive.j10` |
| `mkdtemp`, `mkstemp`, `umask` | 1, 1, 2 | "Names for new files", below |
| `access`, `setpgid`, `prctl` | 1, 2, 1 | the system call of that name |
| `rmdir` | 2 | `unlinkat` with `AT_REMOVEDIR` |

Three are not, and are what the guardian is for:

| Of C | Places | What it does |
|---|---|---|
| `atexit` | 2 | runs a function at every `call exit`: the work folder goes |
| `signal` | 2 | runs a function when a signal comes: the tool is stopped, the folder goes, and the program ends by the same signal |
| `kill` | 3 | part of that |

JP10 has callbacks for C only. A handler of Linux's own would need an `asm` block for the way back, and would run in the middle of any line. And without C an exit runs nothing before it ends. Since December 26 every way out goes through one function, `leave`, which could clear the folder. But a crash, a `trap` and `kill -9` do not go through it, and neither does the heap when there is no memory left.

## The guardian

**Two processes.** The first one, the guardian, does nothing but wait. Its child does all the work as today, and may end in any way and at any line: `call exit(1)`, a `trap`, a crash, or killed. Then the guardian removes what is left, and ends as the child did.

So the child needs no handler, and nothing at its exits. That is the whole gain: the cleaning stands in one place, in a process that has nothing else to go wrong.

**Which commands have one:** those that make a folder or a file that could be left.

| Command | Guarded |
|---|---|
| `build` | all of it |
| `run`, `time` | the build. The program runs after that |
| `header`, `header --again` | all of it |
| `users`, `users --check` | all of it |
| the others: `check`, `asm`, `regs`, `names`, ... | no: they leave nothing |

### The start

In `start`, when the command is known and before a file is read. `hold_closed` comes before all of it, as it does now: otherwise the file of signals could get the number of a standard file that is closed, and so be closed or written to.

1. **A page of memory that both see:** `mmap` with `MAP_SHARED` (1) and `MAP_ANONYMOUS`. It says what is there to be removed, below.
2. **The signals are held back:** HUP, INT, QUIT, PIPE and TERM, with `rt_sigprocmask`, and CHLD with them. **One that is ignored is left out,** as `nohup` does with HUP: asked with `rt_sigaction`. A signal that is held back is not thrown away, even when it is ignored, and the guardian would stop for it.

   **CHLD that is ignored is set back** to what Linux does by itself, first of all in `start`, before any child, and in both translators. Otherwise no CHLD comes and the status of a child is lost: the guardian would wait for ever, every tool would seem to have failed, and `jp10 upgrade` would write a new text that did not pass its check. Until 2.1 only the guardian set it back, and the child ignored it again.
3. **`signalfd4`** makes a file from which they can be read, closed at `execve`.
4. **Which children there are already** is read from `/proc/self/task/N/children`, N its own number, and kept. The guardian never signals those, and never waits for them, but for the one exception at the end of "What still runs": when there are any, it does not go by the list at the end, but by the group of the tool alone. `jp10 build x.j10 2> >(tee log)` has `tee` for a child in `bash`, and `server & exec jp10 build x.j10` has the server.
5. **`prctl(36, 1)`**: who loses its parent below here gets the guardian for one. That is how it can wait for a tool whose `sh`, or whose `jp10`, has gone.
6. **Every name that may be removed** is worked out from the command line, `TMPDIR`, the clock and the number of the process, and kept in memory of the guardian's own, which the child cannot write. See "What it may remove".
7. **`fork`.** It comes this early because the process is still small. Later it would be hundreds of megabytes, and each page the child wrote would be copied.

**In the child:** `prctl(1, 9)`, so that it is killed when the guardian is. Then `getppid`: if that is not the guardian any more, it ends. Then the signals as they were at the start. From here on it is the translator of today. When Linux refuses the `prctl`, the child works on: it is only for a guardian that is killed with 9.

**When `mmap`, `signalfd4`, `prctl(36, 1)` or `fork` is refused,** the work goes on without a guardian, and no folder is made. It stops at the first tool, with the message that this one could not be started, as in `./jp10`, which cannot `fork` either. So a program with a mistake in it still shows its mistake. Tried with both translators of today, with every new process refused; each ends with 1:

| Command | What it says |
|---|---|
| `build`, `run`, `time` | `as was stopped before it was done (signal 0)` |
| the same, for a program whose library asks `pkg-config` | `pkg-config is not installed, and this line needs it to find the C library ...`, on that line |
| `header`, `header --again` | `gcc did not run` |
| the same with a `PKG`, or a line `# Made by:` that has one | `pkg-config is not installed`, and `jp10 header asks it where` its headers are |
| `users`, `users --check` | `jp10 users could not run find` |

**When the folder for temporary files or that of `FILE` cannot be opened** before the `fork`, nothing is said yet, as a mistake in the program comes first. The child makes nothing in a folder that the guardian could not open, and gives today's message in that place: `cannot make a folder in DIR`, or that the program cannot be written.

### The page

```
struct  Shared {
            made   : i32               # the folder is there
            at     : i32               # which of its 100 names it has: 1 to 100
            keep   : i32               # it stays, for a person to look at
            tool   : i32               # the group of the tool that runs, or 0
            ready  : i32               # run, time: the program is built, and is to be run
            output : i32               # the program and its map are not whole yet
            new_on : i32               # the map before its rename is there
            new_at : i32               # which of its 100 names it has, or of the 1,000 of again
            again  : i32 }             # header --again: its new file is there
```

(Each field on a line of its own.) **There is no path in it.** The guardian has worked out every name itself before the `fork`, and the page only says which of them are there. So the child cannot name a file or a folder of someone else, not even another build's of the same user, and no path can be too long for its place.

**A flag is set and cleared so that no moment lies in between:**

- **The folder, and the map's new file:** the number first, then the call that makes it, then the flag. The child holds the signals back over the last two, as today. Before the call the name may be someone else's, so the flag must not be set yet. They are held back for one try at a time, and let through between two.
- **The program and its map have one flag,** `output`, as they come and go together. It is set before the old program is removed, with the signals held back, and is 0 again if that one cannot be removed and stays. Holding them back here has no row in `broken.sh`: with it taken out, every test still passes, as the flag stands before anything is removed, and a signal at any place after that finds it set. When the new program and its map are both there, one write clears it. So there is no moment with a program and no map.
- **The new file of `header --again`** is one that nobody has, beside `FILE`, and is renamed over `FILE` at the end. Its name is `.jp10-` and 19 digits, the number of the child times 1,000 and a try from 0 to 999, as `file_replace` and `./jp10` have it. It is made with `O_CREAT` and `O_EXCL`, in the same order as the two above: the number, the call, the flag, with the signals held back over the last two. **A `FILE.new` of the user's is never opened, written or removed,** whatever it is: before December 27 it was written over, and removed when it could not be written.

x86 keeps the order of these writes, and JP10 moves nothing. **Only a 9 between `mkdir` or `openat` and its flag leaves something,** an empty folder or an empty file. There are four ways to that: `kill -9` to the child; `kill -9` to the guardian, with which the child goes too; the guardian's own 9, when one of these calls takes longer than 2 seconds, as it may on a network disk; and that 9 after a second signal, when it comes during one of these calls.

### What it may remove

The page is written by the child, and the child may have a mistake in it or have crashed while it wrote. So the guardian removes only names it worked out itself:

| Command | The folder, in `TMPDIR` or `/tmp` | Beside `FILE` |
|---|---|---|
| `build`, `run`, `time FILE.j10` | `jp10-build-` and six letters or digits | `FILE`, `FILE.jplmap`, and `FILE.jplmap.` and six |
| `header` | `jp10-header-` and six | |
| `header --again FILE` | the same | `.jp10-` and 19 digits |
| `users` | `jp10-users-` and six | |

**The six** come from a start value that is drawn before the `fork`, from the clock and the number of the process. The guardian and the child get the same 100 names for the folder from it, and 100 for the map's new file, in the same order. The value need not be secret: `mkdir`, and `openat` with `O_EXCL`, refuse a name that is there. So the name that was made is ours, and that is the proof. The child tries them in order and writes the number of the one that worked.

**The 19 digits** come from the number of the child, which the guardian has from its own `fork`, and the number of the try, 1 to 1,000 in the page. So here too the child gives only a number, and the guardian works out the name. `O_EXCL` is the proof that the file is ours.

**Then the folder is looked at,** after it was opened as below. All of this has to be so:

- it is a folder, and not a symbolic link to one;
- it belongs to the user who runs `jp10`: `fstat` against `getuid`. **Or to the owner of the folder for temporary files,** as on a disk that gives everything to one owner, but only when nobody but its owner may write to that folder (neither 0x10, its group, nor 0x2, everyone, in its mode). In `/tmp`, and in any other that a group or everyone may write to, it has to be the user's.

**How it removes,** so that no symbolic link leads it anywhere else:

1. Before the `fork` it opens the folder for temporary files and the folder of `FILE`, with `O_PATH`, `O_DIRECTORY` and `O_CLOEXEC`. These two are the user's own words, so a link is allowed there: `/tmp` may be one.
2. From then on it goes by those two open folders and a name without a `/`, never by a whole path.
3. The work folder is opened from there by `openat` with `O_DIRECTORY` and `O_NOFOLLOW`. The kind and the owner are asked of what was opened, with `fstat`, so it cannot be changed for another in between.
4. What is in it is read with `getdents64`, and each name goes by `unlinkat` from the open folder. That removes a symbolic link itself, never what it leads to. A folder in it is opened in the same way, with `O_NOFOLLOW`, and emptied first.
5. The folder itself goes by `unlinkat` with `AT_REMOVEDIR`, which takes only an empty folder.

**A page that cannot be right is refused:** a flag that is neither 0 nor 1, a number that is not 1 to 100, or for `again` 1 to 1,000, where its flag is set, and something at the name that is no folder. Nothing there is touched, the others are still removed, and it is said, since it can only be a mistake in `jp10`:

```
jp10: error: will not remove PATH: it is not what this command makes
    This is a bug in jp10.  Nothing was removed there.
```

**An owner that does not pass has a message of its own,** as it need not be a mistake in `jp10`: a disk that gives everything to one owner, and lets everyone write, is refused too. That is the safe side.

```
jp10: error: will not remove PATH: it belongs to another user, and others can write to DIR
    Set TMPDIR to a folder of yours that only you can write to.  Nothing was removed there.
```

In a private folder, where a third owner is refused, the first line ends after `another user`, and the second is the same.

**`ready` is a flag like the others.** With another value than 0 or 1, for `run` and `time`, all that the page says of the program is in doubt: the message has the name of the program, once, also when `output` is wrong too. The program and its map are not touched, and nothing is run.

PATH is the whole name. Where the number is wrong there is none, and the six, or the 19 digits, are shown as `X`. The fields of what a command never makes, such as `again` in a `build`, are not looked at.

**`tool` is looked at too,** as a wrong number there would stop programs of someone else, and 1 would stop all of the user's. **Two rules, whatever the page says:**

1. **No signal goes to a process or a group of 1 or less.** Every `kill` of the guardian goes through one function, `send_signal`, and that is the first thing it does. No other place in `self/` asks for `kill`: `self/ftest.sh` refuses one, and refuses a row of `broken.sh` that names `send_signal`. So no broken copy is without this rule. It is tested itself, in the small program of test 20.
2. **No signal goes to what `jp10` did not start,** but for the one exception at the end of "What still runs". The number in `tool` is looked at once, when the child has ended: the tool itself, the process with that number, has to be a child of the guardian now, running or ended, and not one of those at the start, where the list could be read then, also when it cannot be read any more. Otherwise it is passed over without a word: a tool that has just ended looks the same. When it passes, the guardian keeps the number itself, and goes by the group from then on, and not by whether the tool still runs.

**The number of the group cannot come to mean another one meanwhile:** Linux gives a number to nobody as long as a process has it, also one that has ended and was not waited for. So the guardian waits for the tool itself last, when its group is empty. No row of `broken.sh` is for this order: as long as one process of the group is left, the number stays taken and a signal still works, also when the tool was waited for first. It counts only after the group is empty, if Linux gave the number out again in the 5 ms before the next look, and no test can bring that about.

**It is always printed, but it changes only a status of 0,** which becomes 1:

- ended by a signal, one the guardian read or the child's: still by that signal;
- a status that is not 0 stays as it was;
- `run` and `time` do not run the program, and end with 1.

A folder or a file that is gone already is no mistake, and nothing is said. What Linux does not let go stays, as today.

A build without a guardian uses the same functions, with the same checks.

### Waiting

**While the child works, the guardian waits as long as it does:** that is the work. After that no wait is without a limit, and the signals are read in each of them.

The guardian reads the file of signals, 128 bytes each time, the number in the first four.

- **CHLD:** `wait4(child, status, WNOHANG)`. If it has ended, its status is kept, and the waiting is over. It does not ask for -1, as that takes a child that was there before too.
- **Any other:** the first one is remembered, and **the child gets the same signal.** It has no handler, so it ends at once, or at the end of a stretch in which it holds signals back. That is why the stretches in "The page" are safe. After 2 seconds it gets 9, or at once when a second signal comes, and is waited for 2 seconds more.

It is not 9 from the start: that one cannot be held back, and would leave a folder that no flag speaks of. Tried, with the return of `mkdir` delayed by 0.4 seconds: after TERM nothing is left, by both translators of today, and after 9 the folder is.

A Ctrl+C goes to both, as both are in the group of the terminal. The child ends by it, or by the one the guardian sends. It makes no difference.

### The end

1. **How it went.** The first of these that is so:
   - the guardian read a signal: a bad end, whatever the child did, also when `ready` is set;
   - the child ended by a signal: a bad end;
   - `ready` is set, or the status is 0: a good end. A status of 1 with `ready` is a warning that could not be written: the program is run, and `jp10` ends with 1;
   - any other status: a bad end.
2. **What still runs.**
   - **After a good end nothing is waited for.** A process that outlived its tool runs on, as today: such a build takes 13 ms, and not until that process ends.
   - **After a bad end every process that is left is stopped.** The group in `tool` gets TERM, and so does each process whose parent is now the guardian, also one in a session of its own. Linux lists them in `/proc/self/task/N/children`. After 2 seconds they get 9, the whole group too, also when the tool itself has long ended: one that it started may ignore TERM. After 2 more the guardian goes on without them.
   - **It looks every 5 ms,** and reads the list again each time: when one ends, its children come to the guardian. **One that has ended stays in the list until it is waited for.** So each in the list gets `wait4` with its own number and `WNOHANG`, but for the tool itself. The group is empty when no other in the list has it, by its group in `/proc/NUMBER/stat`, the third field after the last `)` in the line. Not the fifth by spaces: the second is the program's name in brackets, which may have spaces and brackets of its own. A process of the group whose parent still runs is below one that is in the list, so it need not be there itself. Then the tool is waited for, as the last one: only when it had ended before the list was read, and nothing else was waited for in that look. What a tool started comes to the guardian when the tool ends, so a list read just before that does not have it.
   - **A second signal** cuts the first 2 seconds short: 9 at once. It changes nothing else.
   - **When there were children at the start,** only the group in `tool` is stopped, as today, with TERM, and 9 after 2 seconds. Of the list, only the tool and what has its group are looked at and waited for, by their numbers. One of those at the start may start another later, and if that one loses its parent it comes to the guardian too. Nothing tells it from one that a tool left. Tried: a server that was there first, and a process of it, 0.2 seconds later.
   - **As process 1 of a container** the same: only the group in `tool` is stopped. The orphans of everyone in the container come to process 1, also of what someone else started there, and nothing tells theirs from ours. Tried: a process started with `nsenter`, whose parent had ended, got TERM after a failed `as`.
   - **Without that list,** when there is no `/proc` or Linux was built without it, only the group in `tool` is stopped too, whether there were children at the start or not. `wait4` of the tool's own number says whether it is a child of the guardian, and takes it when it has ended. Then the group gets a signal only right after `wait4` for the group has said that a child of the guardian is still in it: as long as that is so, the number is nobody else's. Those at the start are not known here.
   - **So a tool that runs is always stopped,** with children at the start, as process 1, without the list, or all of these: whenever `tool` is not 0 and the tool was not waited for by the child, its group gets TERM and then 9.
   - **What a tool left that has ended is not always:** the child sets `tool` to 0 when it has waited for the tool. With the list, what that one left is found all the same. When only the group counts, it runs on, as today: what a failed tool left, and what an earlier tool left when a signal comes during a later one.
   - **The one exception, where something that `jp10` did not start can be stopped.** It takes a mistake in `jp10` that writes a wrong number into `tool`, and that number has to be a child of the guardian that leads a group of its own. That can be:
     - without the list from the start on, a server that was there then;
     - with the list, a process that such a server, or in a container anyone, started later and that lost its parent, as nothing tells it from a tool.

     How likely a wrong number is to be just that one depends on how many numbers Linux gives out, `/proc/sys/kernel/pid_max`. It is often 32,768 or 4,194,304, and may be set lower. A server that a script starts with `&` alone is in the group of the script, and so it is not one of them. With `setsid`, with `set -m` in the script, or when it makes a group for itself, it is.
3. **The files,** as "What it may remove" says. What wrote them is gone, but for four cases: after a good end nothing was stopped; when only the group was stopped, one in a session of its own may be left; then also what a tool left that had ended before; and one that Linux does not end within the 4 seconds. If such a process puts a file into the folder while it is emptied, the folder stays, as today.
   - the program and its map, when `output` is set, whatever the end was. The old program was removed before `ld` began, so what is there is half of this one. **The program first, and the map only when the program is gone;**
   - the map's new file, if its flag is set;
   - the new file of `header --again`, if its flag is set;
   - the folder, if `made` is set and `keep` is not, with everything in it. Nothing of value can be there, as it is `jp10`'s own. `./jp10` does so for `header` and `users`. For `build` both translators remove the three names they know and then the folder, so a file that a tool adds keeps it there. That is the one thing that gets better here.
4. **The signals during the clean-up.** The guardian asks the file of signals before each thing it removes, and once more when all is removed, without waiting. What it finds counts as read. It does not go back to step 2 for it.
   - **So it ends by the one that came first,** as `./jp10` does. Only when two come between two looks does the lower number win, since Linux gives them in that order. `./jp10` has a handler, so for it that is within one system call. The guardian makes a few between two looks, so its stretch is a little longer. Tried with both, twice: TERM, and INT in a later call of the clean-up, gives 143 with `./jp10` and 130 with `self/check` of today; both in the same call, 130 with both.
   - **It does not go by what Linux does when a signal is let through:** process 1 of a container has no handler for it, so there Linux drops it. Tried: 143 in the open, and 0 as process 1.
5. **How it ends:**
   - **a signal the guardian read, also in the last look: by the first one it read.** Only that one is let through, and then it sends it to itself. The other four stay held back: with all five let through, Linux takes the one with the lowest number first. Tried: TERM was read, INT came after it, and all five let through gave 130; this way it is 143;
   - the child ended by a signal: by the same one, let through and sent to itself;
   - otherwise with the child's status; a 0 becomes 1 when a path was refused. The five are let through before it, so that one that comes after the last look still ends it. Nothing is left to do then.

   **Let through means unblocked, and not "as at the start":** one that was blocked from the start is unblocked too, as in both translators today. The program of `run` still gets them as they were at the start.

   **Before that it asks for no core file of its own,** with `prctl(4, 0)`. The child ended by the same signal, and its core file is the one that says something. Without this there would be two, and where core files have no number in their name the guardian's would replace the child's.

   It has no handler, so it ends as `./jp10` does, and a shell or `make` sees the same. **If it is still there after that,** it ends with 128 and the number, which a shell shows for the signal too. That can be when the signal was ignored from the start: a crash of the child by ILL ends the child even then, but not one who sends it to itself. And as process 1 of a container, which no signal of its own ends, and to which `send_signal` sends none.

**`run` and `time` go on** when the child has ended by itself, `ready` is set, and the guardian read no signal. The child sets it last of all, when the program and its map are there, and then ends with `leave(0)`.

**Not when the status is 0.** The child ends with 1 when a warning could not be written (`docs/papers/instructions.md`, "When a command cannot write"), and the program is built all the same. `./jp10` then runs it, and ends with 1 whatever the program ended with. So the guardian keeps that 1, runs the program, and ends with 1 too. Tried with both translators of today, with a program that ends with 5:

| `jp10 run warn.j10`, which has a warning | Runs | Status |
|---|---|---|
| as it is | yes | 5 |
| messages to a full disk, or standard error closed | yes | 1 |
| standard output to a full disk, or closed | yes | 5: the program's own business |

The guardian clears up first and looks for a signal, steps 1 to 4 above, lets the five through, closes the file of signals, and sets `prctl(36, 0)`. Then it runs the program itself.

### Without the guardian

**`JP10_NO_GUARD=1`** in the environment leaves it out, for debugging: `gdb`, `strace` and `jp10 time` then see the process that does the work. Only the value `1` counts. Anything else, and an empty one, is as if it were not there.

- `start` reads it with `env_text`, before step 1. Then there is no page shared, no signal held back, no `prctl` and no `fork`. The page is an ordinary one, and the names are worked out in the same way, so that the rest of the code is the same.
- **A build that goes well** clears up itself, with the guardian's own function, and `run` and `time` go on to the program in the same process.
- **Any other end leaves everything there:** the folder, a half program, a map. That is of use when something is being looked for. The next build writes over a half program only if it knows it as its own, as today, so it may have to be deleted by hand.
- **A tool stays in the group of `jp10`,** without `setpgid`, so that Ctrl+C reaches it too. Nothing waits for it.
- **It prints nothing,** and changes no message, no status of a command that ends by itself, and no file that a good build writes.
- `./jp10` does not know it and has no use for it, as it has one process. It is for those who work on `self/`, so it stands in `self/HANDOFF.md` and not in the reference.

### Tools

`run_stoppable` stays, in the child. Its own child does, in this order: `setpgid(0, 0)`, its number into `tool`, the look at its parent below, TTOU ignored, the signals as they were, `ask execve("/bin/sh", ...)`, and `ask exit_group(127)` if that comes back. The list starts with `sh`, as C's does, since the shell starts its messages with that word: `sh: 1: ./gone: not found`. `run_exec` of `lib/process` takes the first word for the path too, so it cannot be used here: the message would start with `/bin/sh:`. The parent sets `tool` to 0 when `wait4` has given the tool. `stop_tool`, `remove_work`, `stopped`, `at_end`, `clear_work` and `catch_stops` go, or move to the guardian.

**A tool that has just started** when the child ends must not be missed, as `tool` may still be 0 when the guardian reads it. So a tool takes three steps before it runs anything, and their order counts:

1. it gets a group of its own, by `setpgid`;
2. it writes its number into `tool`;
3. it asks for its parent, by `getppid`. If that is not the child that started it, whose number it knows from before the `fork`, it ends with `ask exit_group(127)`.

Linux gives it another parent before the guardian can learn that the child has ended. So either the look finds the child still there, and then the number was in the page before the guardian read it. Or it does not, and nothing is run. No wait is needed for this, and no flag.

**The guardian may read 0, and the tool write its number after that.** Then the tool ends at step 3. That may be a moment after the guardian has ended, when Linux is slow to let it take its steps, but nothing is run in that moment, and no process is left behind: the guardian waits for it, or, when that one has ended, the nearest process above that takes in orphans: `systemd --user` on many desktops, and otherwise process 1. In a container whose process 1 waits for nobody, such a tool stays in the list of processes as ended, as every orphan there does.

### What is not the same

- **There are two processes.** `kill` with the number a shell gives reaches the guardian, and works. `kill -9` on it ends the child too, and leaves the folder, as today.
- **`kill -STOP` with that number** stops only the guardian, and the child works on. `./jp10` stands still, but for a tool that runs. After `kill -CONT` the guardian ends as if nothing had been. Ctrl+Z reaches both, as said below.
- **What a failed tool left running is stopped,** as after any bad end: a signal, or a status that is not 0. Today it runs on, in both translators. It still does after a good end; when there were children at the start, as with `2> >(tee log)`; as process 1 of a container; and when the list of children cannot be read. What was there before `jp10` always runs on.
- **Two signals during a build** end `self/check` by the first, as `./jp10`. Today `self/check` ends by the lower number when the second comes during its clean-up: TERM and then HUP gives 129, and 143 with `./jp10`.
- **As process 1 of a container,** which no signal of its own ends, it ends with 128 and the number of the signal: 143 after TERM. Today both translators go on there. Tried, with TERM while `as` works: they say that `as` was stopped, and end with 1.
- **A disk that gives everything to one owner,** who is not the user, for `TMPDIR`, and where others may write to that folder too. Today a build there works as anywhere. With the guardian it ends with 1 and the message on another owner, its folder stays, and `run` does not run the program. The program itself is built. A `TMPDIR` that only its owner may write to works as before.
- **After a crash the folder is gone.** `./jp10` leaves it there.
- **After a crash, or Ctrl+\, the shell does not say `(core dumped)`,** also when there is a core file: that word is for the process the shell started, the guardian, and the file is the child's. `Illegal instruction` and the status are the same.
- **gdb, `strace` and `jp10 time`** on `self/check build` see the guardian, which only waits. `JP10_NO_GUARD=1` takes it away. Without that, gdb needs `set follow-fork-mode child`, and `strace` needs `-f`. For `jp10 time` it is `check` or `asm` that should be measured. The first target of the profiler is `check`, so it is not touched.

## Running the program

`jp10 run` calls C's `system` today. The same in JP10, in the guardian, when the build is done:

1. INT and QUIT are ignored, and CHLD is held back, while the program runs.
2. `fork`. The child sets INT and QUIT as they were at the start, and the signals held back too, and runs `/bin/sh` with the list `sh`, `-c`, the same line as today, with each argument in quotes. If that cannot be done: `ask exit_group(127)`.
3. The parent waits, puts the signals back, and gives the status, or 128 and the signal.

**The terminal and the program.** `jp10`, `sh` and the program are in one group, the one the shell made, as today. Nobody calls `setpgid` here, or gives the terminal to another group. So the keys reach the program with nothing in between:

- **Ctrl+C and Ctrl+\** go to all three. `jp10` ignores them, and the program does with them what it wants.
- **Ctrl+Z** stops all three, and the shell sees that `jp10` has stopped. So TSTP, TTIN and TTOU are never held back or ignored. `fg` and `bg` wake all three.
- **PIPE** must not be held back or ignored in the program, unless it was at the start. Otherwise `jp10 run prog | head` would never end, as `print` would only give back an error.

`fork` refused gives today's `could not run NAME`, through `leave`, as every message of the guardian. The line still goes through `sh`: what `sh` says when the program is gone is then the same, and so is what it makes of a signal.

## The small ones

**`env_text(NAME)`.** The list starts after the arguments and their 0. `start` keeps where it is. The first `NAME=` counts, as in C. Not `/proc/self/environ`, as `lib/process` does it: that need not be there.

**`number_of(TEXT)`.** What C's `atoi` gives on this system, as `./jp10` uses it: blanks before it are passed over (space, `\t`, `\n`, `\v`, `\f`, `\r`), then one `+` or `-`, then digits up to the first that is none. No digit gives 0. It is worked out in 64 bits, stops at the largest and the smallest there, and the low 32 bits are the answer. So `4294967297` is 1.

**`error_text`** has the words of C for the numbers up to 40, for 88 to 111 and for 113 to 115, but for five: 94, 96, 102, 108 and 109. For all others it says `Unknown error`. `jp10 users` prints what C says for a file it cannot read, and 75, 116 and 122 can come there, from a file that is too large, a network disk and a full quota. So `lib/files` gets the rest, up to 133. For 41, 58 and numbers above 133 C says `Unknown error 41`, with the number. `error_text` gives a fixed text, so there `users` adds the number itself.

**Names for new files.** `mkdtemp` and `mkstemp` put six characters for `XXXXXX`, each one of 62. `fresh_letters` in `drive.j10` makes them from the clock and the number of the process. They need not be secret: `mkdir`, and `openat` with `O_EXCL`, refuse a name that is there, and then the next is tried, 100 times. From step 3 on, the clock and the number are asked once, before the `fork`, and all 200 names follow from that.

- The folder: `mkdir(path, 0x1C0)`, for its owner only. Its name stays `jp10-build-`, `jp10-header-` or `jp10-users-` and the six. Any other error than "it is there" gives today's `cannot make a folder in DIR`.
- The new map: `openat` with 0x1B6, read and write for all. Linux takes the umask off by itself. So `umask` and `fchmod` go, which are there only because `mkstemp` makes a file for its owner alone.

## The system calls

Six are missing in `lib/syscalls.j10`:

```
syscall 21 access(rdi path: reads *u8, rsi how: i32)
syscall 62 kill(rdi pid: i32, rsi signal: i32)
syscall 83 mkdir(rdi path: reads *u8, rsi mode: i32)
syscall 109 setpgid(rdi pid: i32, rsi group: i32)
syscall 157 prctl(rdi what: i32, rsi a: u64, rdx b: u64, r10 c: u64, r8 d: u64)
syscall 263 unlinkat(rdi dirfd: i32, rsi path: reads *u8, rdx flags: i32)
```

Each with `returns rax i32` and `changes rcx, r11`. They come after `ask`, so no program's own `kill` or `access` clashes with them. `MAP_SHARED` is a constant, and constants can still clash, so it stands in `drive.j10` and not there.

**`asks`:** the lines in `drive.j10` get these names, up to `check.j10`. `jp10 asks self/check.j10` then shows all there is, and has no `not seen: what C asks for`.

## The exits

- `sh.j10` goes, and `use sh` with it. `cstd` was never used.
- **`call exit` stays.** `ask` was decided so: it is the one that may stay, and without C it is the same instruction as `ask exit`. `jp10 upgrade` does not touch it either. There are three left in `self/check`, all in `leave`, and one each in `lib/heap.j10` and `lib/arena.j10`. The first version of this paper changed all of the 516 there were then.
- **`leave` stays the way out,** in the child as in the guardian. The child reports what it could not write, and the guardian ends as the child did. The guardian has written nothing itself, so its own `leave` finds nothing.
- **`jp10 header --again`** puts its file in the place of standard output in the child only. The guardian's own is left alone.
- **Nothing is held back by C** any more. What `print_text` holds is written by `print_end`, which `leave` calls too.

## Building it on a new computer

This is what it is all for, so it is part of this piece:

1. `sh self/first.sh write` on the project's own computer writes `self/check.s`, plain, with `./jp10` or with `self/check`: the same to the byte.
2. `sh self/first.sh build` on the new one: `as -o first.o first.s`, `ld -e start -o first first.o`, where `first.s` is `check.s` with the folder below put in.
3. That one builds `self/check.j10`, and the result builds it again. The two are the same, and the script fails if they are not.
4. Only then does the result get the name `self/check`.

**A `build` never takes away a `self/check` that works, and never leaves a doubtful one in its place.** It works in a folder of its own, `self/first.tmp`, and moves the map and the program to their names at the end, by a rename each. When anything fails before that, `self/check`, its map and `where.j10` are as they were. When the two builds differ, they stay as `self/check.1` and `self/check.2`, each with its map, and the message says so, and whether `self/check` is the one from before or there is none. The next good build removes them.

**What is built there is what would be built in place, to the byte.** One thing would differ: `as` writes the folder it runs in into the debug information. So a stand-in before `as` goes to the project's folder first.

**The environment does not get in.** `JP10_TEST_BUILD` makes a test build, and `JP10_SYSCALLS` names another list of system calls. `LDEMULATION`, `GNUTARGET` and `LD_RUN_PATH` are for `ld`, and `JP10_NO_GUARD` leaves the folder of a build that fails. The script clears all six, for `write` and for `build`, and says in one line which of them were set. `LC_ALL` is `C`. `jp10` reads only `PWD` and `TMPDIR` besides, and a test fails when it starts to read another.

**How `check.s` is written:** a small stand-in is found before `as`, keeps the `.s` it is given, and then starts the real one. So it is exactly what `as` receives, and there is no second way to write it: `jp10` does not change. `jp10 asm` does not do for this: it gives a listing to read, which `as` cannot take.

**What the new computer needs:** `as`, `ld` and `sh`, and `sed`, `cmp`, `cp`, `mv`, `rm`, `mkdir`, `chmod` and `dirname`: POSIX tools that any Linux has. No C, and no `make`. The script writes `where.j10` itself.

**`check.s` is not committed day to day.** It is 5.4 MB, 0.7 MB packed, and `write` makes it again at any time. **Each release includes it,** as decided: a new computer needs only `as` and `ld`, and no `jp10` from before.

**The folder of `lib/` is in the `.s`,** as a text of `where.j10`: one line, `.asciz "/home/.../lib/"`. On another computer it is another folder. So the script puts the right one in before step 2, with `sed`, on just that line. If it does not find one, or finds more, it fails before it has touched anything. A folder with a `"` or a `\` in its name is refused too, as it would end or change the text. The debug information of that first one names the old folder. The one of step 3 is right.

How the release is packed is in "The 2.0 switch".

## The messages

**One is new,** `will not remove PATH`, in "What it may remove": for a mistake in `jp10` itself, and in other words for a folder of another owner. No other is new, gone or changed, those for what cannot be written too. Some are given at another time: when Linux refuses a process, see "The start".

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

**Small ones after the reviews,** on December 26, in a guardian of 40 lines and in both translators:

| Tried | What came |
|---|---|
| CHLD ignored from the start | no signal comes, and `wait4` says there is no child. With CHLD set back: the signal, and status 3 |
| a tool that ignores TERM, stopped while the return of `fork` is delayed in the child | `tool` set by the child: 0, and the tool still runs after 0.8 seconds. Set by the tool: gone, by 9 |
| a process in a session of its own that ignores TERM, after its parent has crashed | by `tool` alone: still there. By the list of children: gone |
| children at the start, in `bash`: with `2> >(tee log)`; after `server & exec`; alone | 1; 1; none |
| a process of that server, started later, that loses its parent | it becomes a child of the guardian |
| read TERM, then INT comes, and both are let through; or TERM alone | 130; 143 |
| the guardian as process 1 of a namespace, ended by its own signal | it goes on, so 128 and the number are needed |
| TERM held back, and then let through: in the open; as process 1 | 143; 0, it is dropped |
| the child killed while its tool takes the three steps, delayed before the first; after the third | it never runs; its group is found, and stopped |
| the same without the third step | it runs on, both times |
| the same with the second and the third changed round | it never runs; it runs on |
| the first of these, with a guardian that ends before the tool goes on | the tool ends by itself, nothing is run, and no process is left |
| two signals: the first while `as` works, the second in the clean-up; or in two calls of the clean-up | `./jp10`: the first one. `self/check`: the lower number |
| both in one call of the clean-up | both translators: the lower number |
| a group whose leader was waited for, with one in it that ignores TERM | 9 to the group still ends it |
| `/proc/NUMBER/stat` of a program named `a ) b` | by spaces the fifth field is `S`; after the last `)` the group is right |
| a tool that leaves a process and then fails, in both translators | it runs on |
| a process that has ended, in the list of children | it is there until it is waited for |
| a tool that ends by TERM, and one it started that ignores it, in both translators | both gone, after 2 seconds |

## With the other papers

- **`ask`** is built. Its paper says that `self/check` uses C for `execl` only; it is 15 functions. `call exit` stays, as that paper has it.
- **`instructions`:** `self/check` gets the table after this. That paper has what a command says when it cannot write, and what a closed 0, 1 or 2 gets. Both stay as they are.
- **The profiler:** its child ends with `ask exit_group(127)`, which stays right. The reason given there, that `self/check` uses C, falls away. `jp10 time` builds under a guardian, and measures without one.
- **The audit:** its step for this goes. A `trap` in the child leaves nothing behind, as the guardian clears up.
- **`jp10 upgrade` and `jp10 regs --probes`** make a second process of their own already, joined by a pipe, and have no guardian: they make no folder. If `jp10 upgrade` is killed, `file_replace` may leave a `.jp10-` file, as its paper says.

## The documentation

- `self/HANDOFF.md`: two processes, how to debug the child, and `JP10_NO_GUARD=1`.
- `docs/reference.md`: the six system calls in section 14, and `error_text`.
- `PLAN.md`: the bootstrap, and the notes for the version: a release has `check.s`.
- `lib/files.j10`: a note in its banner for `error_text`, as a public function that says more.

## The tests

### The C side, in main

1. The six system calls: declared, called and answered, in `tests/`, each right and refused. `tests/public-list.sh` as always.
2. **`error_text`** for every number from 1 to 133 against C's `strerror`, but for 41 and 58.
3. `tests/loudcheck.sh` follows children: `strace -f` where it lets the first write fail. With a guardian it is the child that writes, and without `-f` nothing would fail and the test would say so. Tried with `-f` on both translators of today: it passes.
4. `src/` does not change.

### The JP10 side, in `self/`

1. **No C:** `readelf -d self/check` shows no library, and there is no `c` line in what it uses.
2. **The gate as it is.** `ltest.sh`, `dtest.sh` and `tests/build-files.sh` already stop a build by each signal before and after each tool, in both translators. Their results do not change.
3. **Stopped anywhere:** `stopat child kill N` for every N there is, for `build`, `run`, `header`, `header --again`, `users` and `users --check`. `time` comes in with the profiler, as there is no `jp10 time` yet. Never a folder, never half a program, never a program without its map, never a `.jp10-` file. With an old program there: it is whole with its map, or both are gone, or the new one is whole with its map.
4. **Stopped by each of the five signals,** at 50 moments over a build: to the group, and to the guardian alone. The status is `./jp10`'s.

   **And in the stretches where the child holds them back,** which no system call divides: `strace` delays the return of `mkdir`, of the `openat` of the map's new file, and of the call that removes the old program, by 0.4 seconds each, and each of the five comes meanwhile, to the guardian. Nothing is left.

   **And in the clean-up:** `unlinkat` of the guardian is delayed, and TERM comes: 143, the folder gone, the program and its map whole.

   **Two of them,** INT and TERM, TERM and INT, HUP and TERM, TERM and HUP. `strace` delays each `unlinkat` of the guardian by 0.9 seconds, so that each moment is known:

   | The first comes | The second comes | The end |
   |---|---|---|
   | while `as` works | during the first `unlinkat` | by the first |
   | during the first `unlinkat`, after a good build | during the second | by the first |
   | during the first `unlinkat`, after a good build | during the same one | by the lower number |

   Each as `./jp10`, whose `unlink` and `rmdir` are delayed in the same way: it removes three names and then the folder, so the two signals come in different calls. The calls that remove an old program and its map, before `ld`, are delayed then too, also when there is none. So the test does not count from the start. It sends the first signal when the map of the new program is there and the first removal of the clean-up has begun, or while `as` works. The second one comes 0.2 seconds after the first where both come in one call, and a second after it where they come in two. After one while `as` works it comes 0.5 seconds later: the child has ended by then, and the first removal is at work. The test starts them with INT set back, as a shell ignores it in what runs in the background. In each, all is gone.

   **A child that does not end:** it is stopped by STOP while `as` works, and TERM goes to the guardian. After 2 seconds the child has got 9, nothing is left, and the status is 143. With a second TERM 0.3 seconds later: the same, at once.

   **While the `openat` of the new file of `header --again` is late,** each of the five: nothing is left, and `FILE` is as it was.

   **9 to the child** while the return of the call that removes the old program is delayed: the old program and its map are both gone, never the map alone.
5. **Ignored:** each of the five ignored from the start. The build ends as if nothing had come. **CHLD ignored** from the start: message and status of `./jp10` for each guarded command, for a good program and one with a mistake, within a second. **ILL ignored** from the start, and a child that crashes by it: 132, and nothing left. **Blocked** from the start, each of the five, and then sent to the guardian: by that signal, as `./jp10`. The same as process 1 of a namespace: 128 and the number, for a signal while `as` works and for one while the last `unlinkat` of the guardian is delayed, that of the folder itself. No other look comes after that one but the last. The second for `run` too: the program is not run. And a process that someone else started in that container, by `nsenter`, and whose parent has ended: `as` fails, and it gets no signal. **A crash with core files allowed:** the child leaves one, and the guardian none, by `strace`.
6. **A build in a terminal of the tests:** Ctrl+C, Ctrl+\, and Ctrl+Z with `fg` and with `bg`, after which it ends as if nothing had been.
7. **`jp10 run` of an interactive program, in a terminal of the tests,** under a shell with job control, against `./jp10`. Each line of the table of the second trial, with the status, what the program read, and `ps` for the state of all processes of the group. Also:
   - one that catches INT, and goes on: `jp10` must still be there, and end as `./jp10`. With `dash` as `sh` that is 130, also when the program ends with 7: the `sh` between them is in the same group and gets the INT too. It waits for the program, and then ends by that INT;
   - one that sets the terminal to raw and draws on the whole screen: Ctrl+C comes to it as a byte, its size and its keys are right, and after it the terminal is as before;
   - a program in the background that never reads: `bg` lets it run to its end.

   The terminal is made by a small tool of the tests, in C or JP10. The place in time of the shell's `Stopped` does not count.
8. **PIPE:** `jp10 run flood.j10 | head -2` ends within a second with 141 from `jp10`, and no process is left. The same with PIPE ignored from the start: it goes on until it is stopped. `jp10 build`, `check` and `asm` with a reader that has gone, on standard output and on standard error: by PIPE, as `./jp10`, and nothing left.
9. **What a tool leaves.** Each of these stands in for `as`, and what it leaves runs for 60 seconds if nothing stops it:

   - A: it ignores TERM itself;
   - B: it leaves a process in its group that does not ignore TERM, and ends;
   - C: it leaves one in a session of its own, and ends;
   - D: it runs on, ends by TERM, and has started one in its group that ignores TERM;
   - E: it writes into the folder when it is asked to end;
   - F: as D, and both programs are named `a ) b`.

   | | Alone, with the list | A server at the start; the list refused; both |
   |---|---|---|
   | the build is good (B, C) | ends within 1 second, and what was left runs on | the same |
   | the tool fails, and has left B or C | gone, and the end is there within 1 second | it runs on, as today; the end is there within 1 second |
   | `as` has left B or C and is done, and TERM comes while `ld` runs, which sleeps | all gone, and the end within 1 second | `ld` is gone, and what `as` left runs on, as today; the end within 1 second |
   | TERM to the guardian while the tool runs (A, D, E, F) | all gone, and the end within 3 seconds | the same |
   | a second TERM, 0.3 seconds after the first (A, D) | all gone, and the end within 1 second | the same |

   Each time the status is right, the folder is gone, and the server still runs. **What is meant to run on, the test ends itself** when it has seen it run, and the server too, each by its own number.

   **What was there before is left alone,** after a mistake in the program, a failed tool, a crash of the child, and TERM to the guardian: `jp10 build x.j10 2> >(tee log)`, where `log` is whole and `tee` ends by itself; `server & exec jp10 build x.j10`, where the server still runs, and so does a process it starts while the build works and which loses its parent.

   Where the list of children cannot be read, the cases that need it say so through `self/skip.sh`. The same with the list refused by `strace`: with the results of the second column.
10. **Refused:** `mmap`, `signalfd4`, `fork`, `mkdir`, and each of the two `prctl`, by `stopat fail` and `stopat child fail`, for every guarded command but `time`, which comes with the profiler, for `header` and `header --again` with a `PKG` too, and for a program with a mistake and one that asks `pkg-config`: the message and status in the table of "The start". For the child's own `prctl` the number of the refused call is looked at, and a trace shows that it is the child's first one. A `TMPDIR` that is not there, one that is a file, and a folder of `FILE` that cannot be written: as `./jp10`. Never something left.
11. **`run`:** status, output and input as with `./jp10`, for a program that ends by each signal, one that is gone, one with quotes in its arguments, one that leaves another running. INT and QUIT ignored from the start stay so in the program.
12. **The small ones:** `number_of` against C's `atoi`, 10,000 random texts and the edges; `env_text` with a name twice, an empty value, a name that is the start of another, none at all; a name for the folder, and one for the map, that is there already, 1 time, 99 and 100.

   **What is there already is not touched:** a small program in `self/` uses a start value it knows. The first name is a folder with a file in it, and for the map a file with a text. The return of `mkdir`, and of `openat`, is delayed, and TERM comes: both are still there, whole. And without TERM the second name is taken. **All 100 names taken,** by folders with a file in each, and by files: `jp10` stops with its message, and afterwards all 100 are there, whole.
13. **`JP10_NO_GUARD=1`:** the whole of `dtest.sh` but for what stops a build, with the same results. One process, by `strace -f`. After a good build nothing is left; after a refused `as`, a `kill` and a crash the folder is there. `0`, `2` and an empty value: a guardian.
14. **The new computer:** the steps above, all but the first in another folder, whose name has a space, a `&`, a `,` and a `|`, with a `PATH` that has the eleven tools only. Each of the six variables set, for `write` and for `build`: the same `check.s` and the same `self/check`. `as` that fails, the first, second and third time; `ld` that fails; no `as`; builds that differ: with a `self/check` there and with none. The result is what `./jp10` builds there, it builds and runs a program, and by `strace` nobody looks in the old folder. **Refused, and nothing touched:** a `check.s` with one such line, or three, or none there, and a folder with a `"` or a `\`. `broken.sh` breaks the script too.
15. **The triple** of the audit's plan: `./jp10` builds the first, which builds the second, and that the third, all the same.
16. **The benchmark:** no more than 1 ms for the `fork`, and the memory of the largest process as before.
17. **What cannot be written, under a guardian:** `self/wtest.sh`, all of it, and the table under "The end" against `./jp10`. A build with a mistake and lost messages: 1, and nothing is run. A program that is ended by a signal after messages were lost: 1.
18. **A closed 0, 1 or 2,** each alone and all three, for `build`, `run`, `header`, `users` and `users --check`, stopped by a signal too: the file of signals never has one of those numbers, by `strace`.
19. **Nothing is left out in silence.** What needs `strace`, a terminal or a user other than root says so through `self/skip.sh`, and the gate skips nothing on the project's own computer. A script that uses `strace`, `gdb`, `objcopy`, `objdump`, `readelf` or `nm` and does not ask for it is found by `ftest.sh`.
20. **A page that is wrong is refused.** A small program in `self/`, with the guardian's own function, fills the page as a broken child would. Each time the message, and status 1 where it would have been 0:
    - the numbers 0, 101, -1 and the largest and smallest there are, for the folder and for the map's new file; the flags 2 and -1, `ready` among them, alone and together with an `output` that is right and one that is wrong. A whole `run` with `ready` as 2 and -1: the message, 1, and the program is not run;
    - at the right name: a file, and a symbolic link to a folder;
    - **garbage:** 1,000 pages for each command, in which each flag is 0 or 1 and all else is random: half of them from all 32 bits, and half from -1 to 102, so that the checks after the first are reached. Beside the names of this command stand a folder of another build, one that was kept to be looked at, a program and a map of others, and two programs of the test, one in a group of its own and one that was there before. Nothing goes but names the guardian worked out itself, and both programs still run;
    - **`tool`** as 1, 0, -1, the smallest number there is, the group of the test itself, and those of the two programs: all still run. `send_signal` with 1, 0 and -1: it sends nothing, and says so to its caller;
    - **the list that goes:** it can be read at the start and is refused by `strace` at the end, and `tool` is the number of a server of the start that leads a group: the server still runs;
    - **the owner:** the function that decides is given the numbers, as the test is not run as root. The folder is the user's: passes. It has another owner, who has the folder for temporary files too, and that is private: passes. The same with one that everyone may write to, as `/tmp`, with root as the owner: refused. The same with one that only its group may write to: refused. A third owner: refused in both. Each with its message.

    **And whole commands with another owner:** `strace` has `getuid` give another number, so that the folder belongs to someone else than the user, and to the owner of `TMPDIR`. With a `TMPDIR` of mode 0700: `build` ends with 0, `run` runs the program and gives its status, and nothing is left. With 0777, and with 0770: `build` ends with 1, the message is there, the folder is there with all that is in it, and the program and its map are whole; `run` ends with 1 and does not run it.

    **Everything with a wrong number for a tool runs in a user and pid namespace of its own,** by `unshare --user --map-current-user --pid --fork --kill-child --mount-proc`: these tests, whole, and each copy of `broken.sh` that is tried by them. There even `kill(-1, 9)` reaches only the test. The script first looks whether it is in one, by its own number, and does nothing of this when it is not. Where Linux does not allow `unshare`, these cases say so through `self/skip.sh`, which tries it and does not only look for the tool.

    And with a copy of `self/check` whose child writes a wrong number: `build` refuses it, and removes all the rest. The message comes each time, and the end is:

    | The child, after it wrote the wrong number | `build` ends |
    |---|---|
    | ends with 0 | with 1 |
    | ends with 1; with 2 | with 1; with 2 |
    | is ended by a signal: `ud2`, `kill -9` | by the same signal |
    | works on, and the guardian gets HUP, INT, QUIT, PIPE or TERM | by that signal |

    `run` after a refused path: 1, and the program is not run.
21. **A symbolic link in the folder is not followed:** one to a file, one to a folder with files in it, one to the folder above, one that leads nowhere, and the same in a folder inside the folder. The links go, the folder goes, and what they lead to is there, whole. A `TMPDIR` that is a link itself works as before.
22. **Long names:** a path of `FILE` of 4,070 to 4,100 bytes, a name in it of 235 to 255, and a `TMPDIR` as long, so that `.new`, `.jplmap` or the six go over what Linux takes: message and status of `./jp10`, and nothing left. The whole message is compared.
23. **`FILE.new`:** one of the user's own stays, whole, and is not touched: when `header --again` refuses `FILE`, and beside a build that goes well, a file, a link, a pipe that nobody reads, a file for reading only and a folder. That is in main's `tests/loudcheck.sh`, which `self/wtest.sh` runs. **The names of its new file:** in a namespace of its own the child has number 2, so they are known. Two that are taken, by a file and by a link, stay, and the third is used. With all 1,000 taken: `cannot write FILE`, status 1, and all are there, whole. With 990 taken it works. In the small program of test 20 the numbers 0, 1,001, -1, the largest and the smallest are refused, and the files with the number before and after are left alone.
24. **The program stays, and so does its map:** the guardian's own call that removes the half program is refused by `strace`, that one alone, after a failed `ld`. The map is still there.
25. **The tool says its group itself:** the return of `fork` is delayed in the child, the list of children is refused, and TERM comes. A tool that ignores TERM, and would run for 60 seconds, is gone when the guardian has ended, within 5.

    **And a tool that has just started:** the child gets 9 while its tool is delayed by 0.5 seconds, before its `setpgid`, in another run when `getpid` comes back, and in a third when `getppid` does. A server is there from the start, so only the group can be found. `as` is a script that leaves a file as the first thing it does, and then runs for 60 seconds. After the delay before `setpgid` there is no such file, though the guardian had read 0. Nor is there one after the delay of `getpid`, as the number is written before the look at the parent, and that look finds the parent gone. After that of `getppid` the file may be there, and `as` is gone when the guardian has ended, within 5 seconds. What a tool says goes into the work folder, so a late tool cannot start when that is gone: each is run a second time with the folder's removal refused by `strace`, and only there would a tool that does not look run on. **After each, a second after the guardian has ended, no process of the tool is left,** neither one that runs nor one that ended and was not waited for. The test starts it all under a small process that takes in orphans and waits for them, so that it does not depend on process 1.
26. **`broken.sh`,** at the end of step 3. Each of these has to be caught. Where a test of its own is needed to hit it, that is said:
    - **the page:** a number of 0, one of 101, and a flag of 2 not refused, `ready` too; the folder's owner not asked; the owner's refusal that leaves a status of 0, by the whole commands of test 20; the second owner allowed where everyone may write, allowed where a group may, and not allowed in a private folder; `O_NOFOLLOW` left out for the work folder, and for a folder inside it; `tool` not compared with the children, nor with those of the start (both in the namespace of test 20); the page not shared;
    - **a refused path:** it turns the end by a signal into 1, one row for a signal of the child and one for a signal of the guardian; it turns a status of 2 into 1; it leaves a 0 as it is; it is not printed after a signal;
    - **the flags:** `made` set before `mkdir`, and `new_on` before `openat`: by all 100 names taken, in test 12, as the last of them is then removed; signals not held back over each: by the delayed returns of test 4; `output` set after the old program is removed: by 9 to the child in that delay, in test 4, which leaves the old map alone; `output` cleared before the rename; the map removed when the program stays: by test 24; the half program left after `ld` failed; the new file of `header --again` removed without its flag; made without `O_EXCL`; its flag set though the call was refused, or with signals not held back; its name one try off, or with the number of the guardian; the folder removed though `keep` is set; `tool` set by the parent and not by the tool: by test 25; the look at the parent left out, and the number written after it and not before: by test 25 too, with the folder's removal refused, the second by the delay of `getpid`. That of `getppid` cannot show it: `strace` then gives the parent as it is after the delay;
    - **signals:** the child gets 9 at once; `hold_closed` after the file of signals; an ignored signal not left out; CHLD left ignored, and set back only after the first child; the signals not put back for a tool; not let through after the clean-up; all five let through when one was read; one that was blocked from the start left so; the last signal taken and not the first; TSTP held back in the guardian; the status of the child lost; ended with 128 and the number and not by the signal; no end at all when the signal is ignored;
    - **waiting:** a good build waits for what a tool left; a process in its own session not stopped; the list used though there were children at the start, by the server of test 9, which is stopped then; the group given up when the tool itself has ended, by D; the group read by spaces, by F with a server at the start; the group not stopped when there is a server and no list, by A and D; one that has ended not waited for, by B after a tool that fails, which then takes 4 seconds and not 1; no look for signals before each removal, by the second line of the table for two signals, TERM and then HUP; the guardian's own core file; the last look for signals left out, by process 1 in test 5, where the signal comes in the last removal; no 9 after 2 seconds, for the child by the one that is stopped, and for what is left; no end after 2 more; a second signal not read, in each of the two; process 1 taken for one that has all orphans for its own; `JP10_NO_GUARD=0` taken for 1.

    **At the end of step 4,** with the program of `run` in the guardian: the program run though a signal was read; the program run only when the status is 0; run after a refused path; the 1 for lost messages forgotten; `ready` set before the map is there; `prctl(36, 0)` forgotten, so that `run` waits for what the program left; PIPE still held back in the program; the program put in a group of its own.

## The order of the work

All six steps are done. They came after `ask`, and before the instruction table and the profiler. Each was a commit, or more. The parts of the gate it touched ran alone before it, and the gate, `broken.sh` and `make test` on the last commit of a push:

1. In main, by jpterm: the six system calls, the words of `error_text`, `stopat`, and `-f` in `tests/loudcheck.sh`. A full `make test`. **Done:** `d654fda` and `efff3e3`.
2. Main is merged first. Then the small ones, still with C: `atoi`, `strerror`, `getenv`, the names, `access`, `rmdir`, `umask`. **Done:** `9d89290`.
3. The guardian, with `atexit` and `signal` gone, and `kill`, `setpgid` and `prctl` as system calls. This is the large one. **Done:** `a0cb229`.
4. `system` and `execl`: the program of `run`. Tests 7, 8 and 11 come with it. **Done:** `91a0e88`.
5. `sh.j10` out, and the `xmm` registers out of the contracts. C's `exit` and `fflush`, and its start of the program, go with `sh.j10` by themselves: the translator puts them in only when a program uses C. Tried: without `system`, `execl` and `use sh`, `self/check` is static, with nothing undefined. **Done:** `eccec42`.
6. The new computer. **Done:** `a14351e`, and `c3e7bda` for what a review of `first.sh` found.

`broken.sh` at the end of 3, of 4 and of 6.

## The 2.0 switch

Decided by Ted on December 28, 2026, and built that day, in the order at the end.

**From 2.0, `jp10` is the translator written in JP10,** `self/check`. The one in C is installed beside it as `jp10-seed`. It is there to build `self/check`, and for nothing else. The gate goes on comparing the two.

**In the project's folder the names are the same:** `./jp10` is `self/check`, and `./jp10-seed` the C one. So `make test` tests what people get. What this paper and the others call `./jp10` until here is the seed.

**The seed refuses nothing,** as the gate compares every command of the two. Its usage and the documentation say what it is for.

**What people got in 2.0 was slower on very many names.** `jp10` looked for a variable, a buffer or a constant name by name: 80,000 buffers took 9.9 s of the processor in `jp10 asm`, and the seed 0.5. 1,000 took under 0.05 s. **Mended for 2.1** (`77061ce`, December 29, 2026): every name is found through a hash table, and the 80,000 buffers take 0.35 s. The test allows `jp10` 10 s again, as it does the seed.

**Both print `JP10 2.0`** for `--version`.

**`jp10 learn` is not in 2.0.** The seed keeps it, and its tests run on the seed. The release notes list it, and `jp10` says, with status 2:

```
jp10: error: jp10 learn is not in 2.0
    It comes in 2.1.
```

### The seed rule

**The seed's job is trust.** It is a second witness that gives the same `.s` to the byte, and not a second translator with every option (Ted, December 30, 2026).

- **A new feature may be in `self/check` alone,** if the source of `self/check` does not use it. So the seed can always build it, and the gate, which does so first of all, shows it.
- **What touches `asks`, contracts or the register check goes into both.** There a mistake is a wrong program or a missing message, and two translators that check each other are worth the work.
- **One file lists what `self/check` has and the C one has not.** The gate allows what is in it, and nothing else. It is `self/allowed.list`, with a test that every line of it still holds. In it are `jp10 time`, and `jp10 learn` the other way round.
- **The C one gets features of the language and checks:** contracts, `asks`, the register checks. A line of the list for one of these is caught up on at each release, from 2.1 on.
- **It never gets commands or tooling,** such as `jp10 time` (Ted, December 30, 2026; until then this was open). Their lines in `self/allowed.list` stay for good.
- **A fault in a command it already has is repaired,** in both translators (Ted, December 31, 2026). `header`, `learn` and `users` are such commands. A repair is a bug fix and gives the seed nothing new.
- **On that day the list has no line that the C one has to catch up on.** `jp10 time` and how `jp10` finds its `lib/` stay. The lines of `learn` were the other way round, as the seed had it and `jp10` had not. They went when `jp10` got it, in `b8bd95e` (`learn.md`).

### The release

A tag, and a release on GitHub with three files:

| File | What it is |
|---|---|
| the source, a tarball | the project at the tag, with `self/check.s` in it |
| the program, a tarball for x86-64 Linux | `bin/jp10` and `share/jp10/lib`, to be unpacked in `/usr/local`. `jp10` is static: it needs no library of C on the computer, only its own `lib/`, and `as` and `ld` to build |
| `SHA256SUMS` | the checksums of the two |

**It is built for one folder, `/usr/local/share/jp10`,** with the libraries in `/usr/local/share/jp10/lib`, as a plain `make install` puts them. That puts `jp10` and `jp10-seed` in `/usr/local/bin`, and `lib/`, the editor plugin and the source of `jp10` in `/usr/local/share/jp10`.

**`make install DIR=FOLDER`** puts everything in one folder of your own, and builds both programs again for it, as the whole path of `lib/` is built in. Before it writes anything it compares that path with the folder that `lib/` goes in. When they are not the same, as with a space in the name or a `~` that the shell left alone, it is refused, with both paths and the reason: that `jp10` could not find its `lib/`.

`jp10` has the whole path of its `lib/` in it, and so has its debug information. Tried on December 28: moved to another folder it says `cannot open .../lib/syscalls.j10`, and two builds of one source in two folders have different bytes. So the tarball goes there, and the release notes say so. That `jp10` looks for `lib/` beside itself waits for 2.1.

**`sh self/release.sh FOLDER` packs the three,** and sends nothing anywhere. It builds the program from the source tarball alone, with `self/first.sh build`, in a `/usr/local` that only it sees. Before it packs, that program and the one `make install` puts in `/usr/local/bin` have to be the same to the byte. The same commit gives the same three files each time. It prints the versions of `as` and `ld` for the release notes.

**Anyone can build it again** from `check.s`, with `as` and `ld` and no `jp10` from before, as in "Building it on a new computer", in the same folder, and compare the bytes. They depend on `as` and `ld` too, so the release notes give the version of both.

### The order

1. This section, approved. **Done.**
2. The one file of allowed differences, and the gate that reads it. No output changes. **Done.**
3. The names, the version, `learn`, `make install`, and the tests and documents that name them. This is the commit after which `jp10` is `self/check`. **Done.**
4. The script that packs the release, tried from its tarballs alone, with nothing of the project beside them. **Done.**
5. The gate, `broken.sh` and a full `make test`, on the last commit. Then a report, and the push, the tag and the release on GitHub, each at a word of Ted's. **Done:** `v2.0` is `e9091e2`.

## Decided by Ted

1. **A guardian,** and no handler. `JP10_NO_GUARD=1` leaves it out, for debugging.
2. **Only for commands that make something:** `build`, `run`, `time`, `header`, `users`, with `--check` and without.
3. **When Linux refuses the process for the guardian,** the work goes on, makes no folder, and stops with the message of its first tool.
4. **`error_text` gets all of C's words,** in `lib/files`.
5. **The place in the build order:** after the merge into `selfhost`, before the instruction table. Said again on December 26.
6. **The folder of `lib/` is put into the `.s` by a script.**
7. **Tests for `jp10 run`** of an interactive program, with Ctrl+C, Ctrl+Z, `fg` and `bg`, and for PIPE.
8. **`jp10 run` runs the program when it was built,** also when a warning could not be written, and then ends with 1. This is what both translators do today; the first version of this paper would have changed it.
9. **`call exit` stays** in `self/` and in the libraries, and is not made `ask exit`.
10. **`tests/loudcheck.sh` gets `strace -f`,** in main.
11. **The guardian removes only what it named itself,** and never follows a symbolic link. The page has no path, only flags and numbers. What it refuses is always printed, and changes only a status of 0, to 1.
12. **The child gets the signal that came,** and 9 only after 2 seconds.
13. **No wait without a limit.** After a good end nothing is waited for. After a bad one every process that is left gets TERM and then 9, also one in a session of its own, but nothing that `jp10` did not start, except when a mistake in `jp10` writes just the wrong number: the exception at the end of "What still runs". With children at the start, or without the list, only the group of the tool, as today: always when the tool runs, and never what an ended tool left. A tool says its group and then looks for its parent before it runs anything.
14. **No signal to a process or a group of 1 or less,** in one function that `broken.sh` may not touch. Tests with wrong numbers run in a namespace of their own, or say that they cannot.
15. **A signal the guardian read decides the end,** the first of them. It asks again before each removal and after the last, so that two signals end it as they end `./jp10`. With `ready`, a status of 1 is a good end.
16. **CHLD ignored from the start:** all is as it always is, in both translators (2.1).
17. **A guardian that outlives its own signal** ends with 128 and the number.
18. **The owner of the folder for temporary files is allowed** for the work folder, but only when nobody but that owner may write there. One owner for everything in a folder that others may write to stays refused, and the message says why.
19. **The start value of the names is no secret:** clock and number of the process, drawn before the `fork`.
20. **After a review of the code, on December 27:** as process 1 only the group of the tool is stopped. `header --again` writes a new `.jp10-` file, made with `O_CREAT` and `O_EXCL`, removes only that one, and renames it into place at the end, in `./jp10` too. `ready` is checked like the other flags. What was there at the start is left alone also when the list cannot be read any more. The guardian leaves no core file. A second signal gives the child 9 at once.

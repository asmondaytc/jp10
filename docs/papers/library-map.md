# The library map

Which layers the coming apps need, which of them they share, what is there already, and in what order to build them. A paper of December 29, 2026, approved by Ted. Nothing is built or moved yet. It is based on `later.md` of that day, and on `PLAN.md`, `lib/` and `apps/` at `4c72b21`. The last section has what Ted decided.

Decided already, by Ted: system calls first, and C only where the kernel cannot reach. Libraries grow from the apps. File formats come when a need shows up, not before. The key bar is one shared module for every app. X11 only.

## In short

- **The apps need 25 layers that are not in `lib/`.** 24 of them have two or more apps waiting; `jphandover` has one, and is here because the threads paper waits for it.
- **11 of the 25 exist in JP10, in part or whole,** inside `apps/jpterm`, `apps/mdedit` or `self/`.
- **Text mode comes first.** The file manager, jpscript, jpshell and the IDE stand on the same few layers, and the only library there today, `term`, is used by no app yet.
- **The window manager cannot use `xwin` as it is:** it holds one window. What it shares with jpterm is `xconn`, `xkeys` and the font.
- **Two of Ted's wishes meet something in the way:** the key bar that follows a held key, and the system with no C (see "What is in the way").

## The apps

| When | Apps |
| --- | --- |
| 2.x | In jpterm the asks panel, its own seccomp filter and palettes as settings; the system monitor; scratch-pad mode in mdedit; the tools `jp10 at`, `jp10 stale` and the filter generator |
| 3.0, in `later.md`'s order, with jpshell after jpscript | Musashi index, scratch pad, file manager, jpscript, jpshell, IDE, window manager and panel, jpcrpg, network applet |
| 3.0, services | Supervisor, sandbox runner, network monitor, log daemon, sensor watcher, message server |
| No date | Tanks, the LyX-style editor, jpdump |

## What is in lib/ today

| Library | Ready for the apps? |
| --- | --- |
| `print`, `strings`, `heap`, `strbuf`, `sort`, `hash`, `bitops`, `wide` | Yes |
| `arena` | Yes. Only tests use it so far |
| `files` | Yes. `file_replace` already waits with `fsync` for the file and then for its folder, so that line of `later.md` is done in the code. I found no test of an `fsync` that fails |
| `process` | For running a program and waiting for it. Not for pipes between programs, job control or several children at once |
| `term` | In part. It drops which of Shift, Ctrl and Alt was held, has no mouse, and `term_key` waits for the keyboard alone |
| `sdl2`, `gtk3`, `cstd`, `cmath` | C. lightwall and mdedit use them. The new apps in the list are to do without |

## The layers

An app in *italics* is my reading; for the others `later.md` names the need. "Now" says where the code is today.

### Text mode

| Layer | What it does | Apps | Now |
| --- | --- | --- | --- |
| `jputf8` | Bytes to characters and back, and how many columns one takes | jpterm, *file manager, jpscript, jpshell, IDE, monitor* | In pieces: `xwin`, `xkeys`, `jpscreen`, `jpwide` |
| `jpwait` | One place to wait for keys, files, signals and a time | jpterm, *jpscript, jpshell, IDE, monitor, all the services* | In pieces: `poll` and its struct are written out in 7 files; `clock_ms` and the signals are in `jppty` |
| `jpkeys` | One set of names for keys, with Shift, Ctrl and Alt, for a terminal and a window | Every app with a key bar | Two sets that do not agree: `term` and `xkeys` |
| `jpkeybar` | The bar, drawn from the keymap itself, and the F9 menu | Every app, by Ted's word | Nothing |
| `jppanes` | Areas of a text screen; only what changed is written | File manager (two panes), IDE, *jpscript, monitor* | Nothing |
| `jplineedit` | One line being typed, with history and completion | jpshell, jpscript (Up brings back the last), *file manager, IDE* | Nothing |
| `jpedittext` | A longer text being edited, with undo | Scratch pad, IDE, *LyX-style editor* | In part: `mdundo` in mdedit, which counts places as GTK does |

### Programs and the kernel

| Layer | What it does | Apps | Now |
| --- | --- | --- | --- |
| `jppty` | A program in a terminal of its own | jpterm, *IDE, jpscript* | Whole: `jppty`. One program at a time |
| `jpchildren` | Start, watch, restart and reap several programs, with pipes and job control | jpshell, supervisor, *sandbox runner, Tanks* | In part: `process`, `self/guard`, `jppty` |
| `jptracer` | `ptrace`: each system call as it happens, with its answer, and the registers | Asks panel, jpscript, jpshell, monitor | Nothing |
| `jplights` | Registers, flags and asks as lights | jpscript, IDE, asks panel, Tanks | In Lua only, in the Lite XL plugin |
| `jplinemap` | From an address to its line, function and loop | `jp10 at`, `jp10 stale`, *jpscript, IDE* | Whole: `self/readmap` |
| `jpconfine` | Locks the program to its asks (seccomp) and its folders (Landlock) | jpterm, file manager, sandbox runner, network applet, jpcrpg | Nothing |
| `jpprocinfo` | Reads `/proc` and `/sys`: programs, memory, temperatures | Monitor, network monitor, sensor watcher, *panel* | Nothing |

### Windows, pictures and sound

| Layer | What it does | Apps | Now |
| --- | --- | --- | --- |
| `jpxconn`, with `jpxkeys` and `jpfont` | The talk with the X server, its keys, its letters | jpterm, window manager, panel, *jpcrpg, Tanks, LyX-style editor* | Whole, in `apps/jpterm` |
| `jpxwin` | One window: areas, text, events | jpterm, jpcrpg, *panel, Tanks, LyX-style editor* | Whole, in `apps/jpterm`. One window, no pictures |
| `jpxclip` | Copy and paste | jpterm, *LyX-style editor* | Whole, in `apps/jpterm` |
| `jpxshare` | Pictures through shared memory (MIT-SHM), with PutImage when there is none | jpcrpg, *Tanks* | Nothing |
| `jphandover` | Threads that pass buffers through a futex | jpcrpg | Nothing. It needs the threads paper and a change in the checker |
| `jpsound` | ALSA | Tanks, *jpcrpg* | Nothing. lightwall has SDL's |

### Data and the network

| Layer | What it does | Apps | Now |
| --- | --- | --- | --- |
| `jpfields` | Lines with fields between tabs or bars | Musashi index, *monitor, message server, `jp10 stale`* | Nothing |
| `jpsettings` | A file of settings, read with the line of each mistake | jpterm (palettes), window manager, sandbox runner (its manifest), *key bar, supervisor* | Nothing. jpterm has a table in the code |
| `jpdates` | From seconds to a date and a time of day here | *File manager, log daemon, panel* | Nothing |
| `jpsockets` | Unix and network sockets, both ends, and who is at the other one | Message server, network applet, log daemon | In part: `xconn` has its own Unix connection |
| `jpnetlink` | The kernel's own socket for network and devices | Sensor watcher, *network monitor, network applet* | Nothing |

**`jputf8`, `jpwait`, `jpkeys`, `jppanes`, `jpdates` and `jpprocinfo` were not on Ted's list;** they come out of the apps. Three more are seen but not mapped, as only one app is waiting for each, or none: drawing in memory with letters of any size (jpcrpg and the LyX-style editor want different things), JSON (the message server, later), and an options library, which `PLAN.md` leaves until a program needs the hard kinds.

`markdown`, in `apps/mdedit`, is a layer too when the LyX-style editor begins. It needs no window already.

## What is in the way

- **A key bar that follows a held key does not work in any terminal, jpterm included.** jpterm sends F1 with Shift as its own code, but nothing for Shift alone. `xwin` sees Shift go down and never sees it come up, as it does not ask the server for that. It needs a private message from jpterm to the app, and the bar shows only F1 to F10 elsewhere, as Ted wants.
- **`term` is under the promise already.** `term_key` has to go on giving `KEY_F1` for Shift+F1. Held keys and waiting for several things are new functions beside it, not changes.
- **`xwin`, `xconn` and `jppty` keep one of each** in their own variables: one window, one connection, one program. For the window manager and the IDE that is a change of the interface, and so the best reason not to freeze them yet.
- **"No C in user space at all" and jpterm do not go together:** jpterm talks to an X server, and that is C. The small system needs the kernel's own console, or a jpterm that draws without X.
- **jpshell stood in 2.1, on the foundation of jpscript, which is fourth in 3.0.** jpscript comes first, so jpshell leaves 2.1.
- **System calls that `lib/syscalls.j10` does not have yet:** `ptrace`; Landlock's three; `memfd_create`, `sendmsg` and `recvmsg`; `bind`, `listen`, `accept4`, `recvfrom` and `getsockopt`; `futex` and `clone`; `statx`, `renameat2` and `copy_file_range`. `prctl` is there, and can set a seccomp filter.

## The order

By what stands on what, and small to large. Each step is an app that is used, with the layers it needs first. "Second use" is where a layer would be frozen by the rule below.

| Step | App | New layers | Second use |
| --- | --- | --- | --- |
| 1 | Musashi index | `jpfields` | |
| 2 | Scratch pad, in text mode | `jputf8`, `jpwait`, `jpkeys`, `jpkeybar`, `jpedittext` | `jputf8` and `jpwait`, when jpterm uses them too |
| 3 | File manager | `jppanes`, `jpdates`, `jpconfine` | `jpkeys`, `jpkeybar` |
| 4 | jpscript | `jptracer`, `jplights`, `jplineedit`, `jplinemap` | `jppanes`, `jppty` |
| 5 | jpshell | `jpchildren` | `jplineedit`, `jptracer` |
| 6 | Asks panel in jpterm, and the system monitor | `jpprocinfo`, `jpsettings` | `jplights`, `jpconfine`, `jpfields` |
| 7 | IDE | | `jpedittext`, `jplinemap` |
| 8 | Supervisor, then message server and log daemon | `jpsockets` | `jpchildren`, `jpdates`, `jpsockets`, `jpsettings` |
| 9 | Window manager and panel | | `jpxconn`, `jpxkeys` and `jpfont`, `jpxwin`, `jpprocinfo` |
| 10 | jpcrpg, Tanks in a window | `jphandover`, `jpxshare`, `jpsound` | `jpxshare`, `jpsound` |
| 11 | Sensor watcher, network applet, network monitor | `jpnetlink` | `jpnetlink` |

- **It keeps `later.md`'s order of the 3.0 apps,** with jpshell, the panel and the services put in where their layers are ready.
- **Steps 1 and 2 have no hard part,** and give the text-mode ground for the steps up to 7.
- **Step 3 needs a change of the language first:** the paths declaration, and the build option that applies the filters. The file manager can be used without them, but they are what it is to prove.
- **Step 10 waits for the threads paper.** Nothing before it needs threads.
- **Step 8 needs only `jpchildren`, `jpdates` and `jpsettings` from the steps before it,** so it can move forward and bring them itself.
- **The scratch pad is an app of its own, in text mode.** mdedit can still get a mode like it.
- **`jpxclip` and `jphandover` have no second use in this order.** The LyX-style editor would be the one for `jpxclip`. They stay provisional until one comes.

## The names

**Every new library in `lib/` has a name that starts with `jp`, with no underscore:** `jpwait`, `jpkeys`, `jpdates`. jpterm has names like that already: `jppty`, `jpscreen`, `jpwide`.

**The reason: a new library must not take a name that a program uses already.** Tried at `4c72b21`: a program with a `sort.j10` of its own and `use sort` is refused, as there are two. So is one with a `heap.j10` of its own that uses only `sort`, because `sort` uses `heap`. Nothing goes wrong without a word, but a program that was built stops building, and its owner has to rename a library. The notes for 1.2, 1.3 and 2.0 each had to say so. The map brings 25 more, some with very ordinary names: a game may well have a `sound` of its own, and hardly a `jpsound`.

- **The libraries that are in `lib/` keep their names.** They are under the promise of 2.0: `use print` stays `use print`. So there are two styles, and the prefix also says which libraries came after 2.0.
- **What moves in from an app gets the prefix then.** `xconn`, `xkeys`, `xwin` and `xclip` become `jpxconn`, `jpxkeys`, `jpxwin` and `jpxclip`. `jppty` and `jpfont` have it.
- **It costs two letters** in each `use` line, and needs no change of the language.
- **An app of the project may have `jp` names of its own,** as jpterm has. So a new name in `lib/` is looked for in `apps/` first.

## The rule

> **A layer on this map goes into a library of its own from its first use. Its interface is marked provisional. It is frozen when a second app uses it.**

It takes the place of the rule in `PLAN.md` ("Later, if needed") and `later.md`, that a library moves to `lib/` when a second program needs it. The reason for that one stays true: with one user it cannot be told what belongs in the library. The new rule keeps the interface open for just that time, and no longer hides the code in an app.

What each word means:

- **On this map:** two or more apps need it. What only one app needs stays in that app's folder. A layer is added to the map with Ted's yes.
- **A library of its own, in `lib/`:** `use` looks in the program's folder and in `lib/`, and nowhere else. A second app can only reach it there; today `docs/jpterm.md` tells the reader to copy seven files.
- **Provisional:** a line in the comment at the head of the file, `# Provisional: first used by jpterm, 2.1`. The compatibility promise does not cover its public names. They may change in any release, and each change has its note under "Changes", as now.
- **A second app:** another program that is used. A demo, an example in the docs, a test and a benchmark do not count, as `PLAN.md` has it now, and two programs in one folder, such as lightwall and walltext, are one.
- **Frozen:** the line goes, and the promise holds from then on: names may be added, and none changed. That happens in the commit that brings the second app to `main`, after what it needed has been changed, and with Ted's yes. Public names that neither app uses are made private first.

What comes with the first provisional library, and not before:

- **The promise in `PLAN.md` and the reference** gets this second exception, beside `asm` blocks.
- **`tests/public-list.sh`** lets a provisional library change, and still says what changed. When the line goes, it holds the library to the list.
- **`jp10 public` says that a library is provisional.** In `self/check` only, as it is tooling and not the language: a line in `self/allowed.list`.
- **No change to the language,** in either translator.

What it costs: a program of somebody else that uses a provisional library can stop building with the next release. A new library in `lib/` also takes a name, which is what the prefix is for.

## What Ted decided

On December 29, 2026:

1. **The rule,** as written above. The change of the promise and of `tests/public-list.sh` comes with the first provisional library.
2. **jpterm's libraries** that are on the map (`xconn`, `xkeys`, the font, `xwin`, `xclip`, `jppty`) move to `lib/` each when its second app begins. New layers follow the rule from the start.
3. **`jp10 public` shows "provisional",** in `self/check` only, as it is tooling. Nothing is said at a build.
4. **jpscript before jpshell,** so jpshell leaves 2.1.
5. **The scratch pad** is its own app, in text mode.
6. **The small system without C** stays open until the services exist. jpterm needs an X server, which is C.
7. **A common prefix for new libraries in `lib/`:** `jp`, as in "The names". Decided the same night, before the first library.

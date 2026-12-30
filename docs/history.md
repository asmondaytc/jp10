# JP10: the build history

## Where it began

JP10 began in nasmkit, Ted's project of macros and tools for NASM. After the last set of macros, Ted said that nasmkit had probably gone as far as it should. Claude agreed: anything more would be making a new language. Ted asked how hard that would be.

The first commit of JP10, "Stage 1: Hello World", is from December 16, 2026, and was written by jpterm, one of the Claude sessions that build JP10 with Ted. nasmkit's release 0.5.0 was committed at 22:42 that evening, and JP10's first commit followed 37 minutes later. The terminal window `jpterm` came later.

## The stages

How JP10 was built, stage by stage, from December 2026 on. Until Dec 29, 2026 this was part of [PLAN.md](../PLAN.md), in chapter 11, "Build order". A chapter named here is one of PLAN.md's. The promise, "Later, if needed" and the notes for each version are still there, in chapter 11.

Stage 5 is the decision point: if `wc` is not clearly nicer to write than the nasmkit version, stop or rethink the design.

| Stage | Adds | Finished when |
| --- | --- | --- |
| 0. On paper | Chapter 2 decided; `hello`, `cat` and `wc` written by hand in the language | They read well, with no rule bent to make them work |
| 1. Hello | Sections, the functions list with just start, strings, system calls, line information | Hello World runs, and gdb stops on its source lines |
| 2. Numbers | Integer types, `const`, `data` and `regs`, instructions, memory to memory, `fit`, jumps, `loop`, `if` | A counting loop matches the same code in C |
| 3. Contracts | Functions, calls, the destroyed-register check, preserve and restore | Every refusal in chapters 4 and 5 has a passing test |
| 4. Data | Structs, pointers, arrays, `as`, `stack`, `asm` blocks, program arguments, `--check` | `cat` copies any file correctly |
| 5. Real tool | `use`, the `print` and `strings` libraries, division | `wc` matches the system’s `wc` on real files |
| 6. Editor | Build, error marks, debugger, named registers, the declare and jump keys | A bug in `wc` can be found without leaving Lite XL |
| 7. First libraries | Several source files and shared declarations, as a program's own libraries; public entries; libraries that use libraries; arrays with starting values; the term, arena and heap libraries; heap guard mode; full-screen programs in the editor | `tac` matches the system's `tac` and a full-screen `menu` works, with the terminal the same afterwards, byte for byte (chapter 10) |
| 8. Calling C | First half: f64 and f32, decimal arithmetic, compares and conversions, printing and reading decimals, `if` with one test, register ranges. Second half: C calls, callbacks, description files, jp10 header | First half: `stats` agrees with the same program in C, and decimals agree with C bit for bit. Second half: `csort` agrees with `sort -n`, and C functions and callbacks with up to 12 arguments get the right values |
| 9. Everyday libraries | Libraries written in JP10: files and folders, sorting, text that grows, and hashing | `dupes` finds duplicate files, as nasmkit's does. Ted writes `dupes` |
| learn | `jp10 learn FILE.c [NAME]`: each C function as gcc compiled it, in JP10, with its C beside it. A tool for reading, not a C compiler; nothing it prints is used by the translator. In four parts (see "jp10 learn: where it stands") | The lessons' output builds with no edits and agrees with the C on 10,000 inputs each, in the three builds; so do 500 random functions; it never crashes or hangs on JP10's own source |
| 10. SDL | The sdl2 description file: graphics, input and sound | A small game runs with sound effects |
| 11. GTK | The gtk3 description file, and a markdown editor, `mdedit`, with it | The editor works; its styles, preview and saved file are what the markdown library says; and everything GTK gave is handed back. Cairo draws its icons |

**Dropped: ncurses (Ted, Dec 22, 2026).** It is out of JP10's plans, not postponed. `term` does what full-screen programs need, in JP10 and without C. `use ncurses` says that it is not supported, and to use `term`. The tests still run `jp10 header` on `ncurses.h`, as one more large C header to read.

**Stage 9: where it stands** (kept up to date during the stage; enough to carry on from).

*What Ted asked for.* Libraries written in JP10, with no C: files and folders, sorting, text that grows (`strbuf`) and hashing (nasmkit's XXH64). `jp10 users NAME [FOLDER...]` with `--check`. A list of every public declaration in `lib/`, kept by `make test` (`jp10 public FILE`, `make public-list`). The target program `tests/dupes.j10`: nasmkit's dupes in report mode with one thread, same options, order and output byte for byte, reading as little as it can, and reading as well as `tac` and `menu`. Scripts that fill a difficult folder and work out the right answer with standard commands. JP10 added to a copy of nasmkit's benchmark in `bench/` (nasmkit's own repository is left alone). Threads, SDL, GTK and signals stay out.

*Finished when `make test` shows:* every earlier test passes; dupes is right on the difficult folder and byte-identical to nasmkit's on it and on 3 random folders, in the normal, junk and `--check` builds, and gives back all its memory; walking agrees with `find`, and sizes, dates and kinds with `stat`; sorting agrees with C on random and bad input, 0 to 1M items, within a time limit; `strbuf` agrees with a C model over 100k steps with guard bytes and leaks nothing; the hash agrees for every length 0 to 1000 and a large file; whole-file reading and writing handles empty, large, no permission, a full disk and a folder; `jp10 users` finds every use and no false ones (comments, strings); every new refusal has a failing program; the docs explain each library with examples that are built and run; broken copies include a sort that loses one item, a walk that stops at the first unreadable folder, a hash that skips the last bytes, and text that forgets its ending zero. After that: the benchmark with nothing else running (JP10, nasmkit, C++ and Python, one thread: start-up, small files, large files, hash speed, program size, lines of code; all four must give the same answer first; anywhere JP10 is slower, find out why and tell Ted before changing anything). Then a final report: totals and failures, dupes.j10's source, the public declarations, things to try by hand, what the tests do not cover.

*Decided with Ted.*

- `sort_records(p, n, bytes, at: i64, how)`: `at` is where the key is in each record, `offsetof(Item, size)`. At first the key was the address of the field in the first record, read as `reads *u8`; dupes then had 14 `as reads *u8`, all sort keys, and Ted decided on `offsetof` (now 0 `as reads *u8` in dupes, 24 `as` in all, from 38). `SORT_I32` and `SORT_U32` exist; `-22` if `at` is below 0 or the key does not fit in the record, the kind is not one, or `n` or `bytes` is below 0. The docs must say that the offset says nothing of the field's type, so a 32-bit field sorted as `SORT_I64` reads past it. sort was never in a released version, so the change needs no Changes note.
- **Several keys (after the benchmark).** `sort_records(p, n, bytes, keys: reads *i64, nkeys)`: `keys` holds two numbers for each key, where it is (`offsetof`) and its kind, the first key deciding. A list of numbers, not of structs, because an array of structs in `data` cannot have starting values yet; dupes keeps each list in `data`, `by_key : i64[8] = { offsetof(File, state), SORT_U64, ... }`. Inside, a merge sort of the records' numbers (as good as pointers, and no pointer subtraction is needed), then each record moved once along the cycles of the order, with one held aside; one piece of scratch (two lists and one record). `-22` also for `nkeys` below 1, and for any bad key. `sort_i64`, `sort_u64` and `sort_f64` go the same way with one key, which made them 10 to 25% slower on a million items (i64 random 161 to 198 ms; still far under the test's 3 s). If a place is named twice (only a broken sort does that), `place` stops the cycle instead of going round for ever, so a broken copy fails the tests and does not hang them. sort_records' change had a note in sort.j10's Changes banner, as the public list asks; it was taken out before main was pushed, as sort was never released.
- `sort_text(p: **u8)` and `sort_text_reads(p: *reads *u8)` share one private routine that takes `*reads *u8`, as does its scratch space; the scratch comes from the heap as `*u8`, kept for `heap_free`, and is made a `*reads *u8` with `as`. The docs show this for anyone making a list of texts on the heap.
- Only the system calls the libraries need are added (`open` is enough; no `openat`). New names are listed in each version's notes.
- Links are not followed (following them can come later as a new function). `FILE_CHANGED` is -5000: a file whose size, modification time or change time (seconds and nanoseconds) or link count differs between opening and the end of reading; the docs say that a change within one tick of the file system's clock can be missed. `FileInfo` has `ctime` and `ctime_ns`.
- `bytes_equal` goes in `strings`. No SHA-256: `--hash sha256` is checked, then dupes says "dupes: --hash sha256 is not in this version" and exits 2. `-D`, `-i` and `-L` are parsed and checked as nasmkit does, then "dupes: -D, -i and -L are not in this version", exit 2. `--help` is byte-identical.
- dupes checks `heap_in_use` at the end; measure what freeing everything costs and give it beside the benchmark.
- nasmkit's dupes is found through `NASMKIT_DUPES`, else `dupes` in `PATH`. Only `bench/dupes` needs it: the tests that compared with it were retired on Dec 26, 2026 (Ted).
- A library's Changes banner: `##` lines after its title banner, `##  Changes, newest first`, `##  2026-12-20  NAME`, `##      was: … now: … fix: … why: …`.
- `jp10 users`: with `--check`, show the change note when the error, or any line its message names, is a use, and test that case; a file jp10 cannot read is reported, never skipped in silence; if two libraries declare the same name, show each with its own uses.
- Measure the hash's rotates done with shifts against `rol`. Suggest `rol` only if it shows in dupes itself (see the benchmark below). It did, on large files; Ted decided to add `rol` and `ror` to the language (chapter 4), and `hash.j10` uses `rol`.
- No options library and no growing-list library in this stage (both in "Later, if needed").
- dupes' style: values that must last across calls in `rbx` and `r12`-`r15` inside `preserve`; pointers loaded once from `data` in each function; a record's address in two lines (`mov files, ref` / `lea ref[first], ref`). The option settings are one struct, `options : Options`, in `buffers`; `start` sets the two that do not start at 0.
- Messages that name the option name it as typed, as nasmkit does (`option --pref given more than 16 times`).
- **A hard link was lost from the report when its file was named twice** (`dupes a a b c`, with `b` a hard link of `a`, did not show "also named b"; `dupes a b c` did). In `match_files`, after the second `sort_by_inode`, `p` moved onto the REPEAT, which is in no group, and the link took its group 0. Fixed: `p` does not move onto a REPEAT. nasmkit has the same bug and will be fixed there too. Until then the comparison with nasmkit leaves out the runs where it can apply (a path found twice, followed in byte order by another name of the same file), and the case is tested alone (`tests/dupes-scripts/twice.expected`). **Both exceptions come out of the tests as soon as nasmkit is fixed:** in `tests/run_tests.sh`, the random folders that are `risky` (where only the answer script is compared, not nasmkit), and in `tests/dupes-scripts/options.sh`, the allowed difference of the missing "also named" line. Then the random folders and the options are compared with nasmkit's dupes everywhere, with no difference allowed.
- dupes reads what nasmkit reads, so that `-v`'s bytes-read count is the same: the first 4096 bytes of each file that shares its size with another, the whole of each that also shares that hash and is larger than 4096 bytes, then byte by byte.

*Built so far.* `lib/files.j10`, `lib/sort.j10`, `lib/strbuf.j10`, `lib/hash.j10` and `bytes_equal` in `lib/strings.j10`, each tested in section 23 against something independent: the walk against `find` on the difficult folder, `file_info` against `stat`, whole files read and written in every case above, `path_match` against `fnmatch` (`tests/tools/globagree`), sorting against C (`tests/tools/sortagree`, timed), `strbuf` against a C model in normal and `--check` builds (`tests/tools/strbufagree`), the hash against an XXH64 in C that checks itself against the published values (`tests/tools/hashagree`). `check_libs` runs quick versions of these for the broken copies; the four broken copies above are caught. dupes in section 23: `tests/dupes-scripts/answer.sh` works out the right answer with `find`, `cmp` and `awk` alone (one name for each file, the smallest; groups as `-p` prints them), and dupes is compared with it and, byte for byte (standard output, standard error, status), with nasmkit's `dupes -j 1`: on the difficult folder (`tests/dupes-scripts/make-folder.sh`) with 7 sets of options in the normal, junk and `--check` builds and a build where every hash is 0 or 1 (`tests/dupes-scripts/hash01.mut`, applied to a copy of `lib/hash.j10`), so only the byte-by-byte compare keeps different files apart; and on 60 random folders from `tests/tools/dupesfolder` with fixed seeds (copies, one byte changed at the start, at 4096 and at the end, empty files, hard links, links, pipes, an unreadable file and folder, odd names, and the same place named twice), all in the normal build and a quarter in the other three. 6,000 random sets of options agree with nasmkit (`tests/dupes-scripts/options.sh`). dupes exits with 3 if it has not given back all its memory, so the status compare checks that too.

"No memory" (after the benchmark, asked by Ted): `tests/nomem/nomem.j10` runs under `ulimit -v 65536`. Sorts too large for the limit give -12 and leave the list as it was; with the heap used up, `sort_i64`, `sort_text_reads`, `sort_records`, `strbuf_init`, `strbuf_add`, `strbuf_insert`, `strbuf_replace`, `walk_start` and `walk_next` give -12, `path_join` 0 and `file_read_all` -12, each changing nothing, while `hash_file` needs no memory and works; given the memory back, each works, and nothing is left on the heap.

`jp10 users` and the public list are in section 23: the uses of `area` and `SIDES` in `tests/users` (two libraries named `shapes`, and names that only look like uses), `--check` with `tests/users/changed-shapes.j10` in place of one, a file and a folder it cannot read, `lib/` against `tests/public.list`, and in a copy a changed constant and a removed function that fail without notes and pass with them; `make public-list` refusing a change with no note and leaving the list as it was; and a second change to the same name on the same day, refused without its own note and accepted with it (before, a second note with the same date and name was not counted).

*The benchmark (done, 2026-12-19; nothing in JP10 or dupes changed, Ted decides).* `bench/dupes/run.sh` (`run.py` until Dec 22, 2026) is nasmkit's benchmark with JP10 added (its `cpp/` and `python/` as they are, its data made again in JP10 by `gen_data.j10`; SHA-256 left out), launched by `bench/measure.c` (no C library, so its own memory does not count); results in `bench/dupes/RESULTS.md`. `bench/primes/run.sh` gives time, memory, start-up, size and lines; results and causes in `bench/primes/RESULTS.md`. One thread, against nasmkit: start-up 0.24 ms against 0.33; memory always less (under 0.3 to 9.8 MiB against 2.0 to 12.8); file 48 KiB against 129 (nasmkit's is the whole app); 1,368 lines of code against 1,781. JP10 is clearly slower on files: small 465 ms against 256 (C++ 294), mixed 166 against 106, large 335 against 288. Why, measured with `bench/dupes/stages.py` (a copy that times its stages) and gdb samples:

- **Sorting** (32% of small). `sort_records` takes one key, so dupes sorts with 24 stable passes (inode 3 x 2, key 4 x 3, group 4, groups 2), each moving whole 88-byte records 8 bytes at a time through a merge sort, with new scratch from the heap each time (10,196 page faults against nasmkit's 2,756). nasmkit sorts a list of pointers 6 times, each with one compare function over all the keys. `sort_by_group`'s pass over the paths takes every file, also those in no group, which nasmkit's compare skips: 14 ms on small (3%).
- **Hashing per file** (44% of small). `hash_file` opens, `fstat`s (`file_open`), reads, `fstat`s again (`file_same`, for `FILE_CHANGED`) and closes: two system calls more than nasmkit's open, read, close, for every one of 40,000 files.
- **The two `fstat`s, measured (Dec 20, 2026; the table and its script are no longer in the project, as the question is settled; nothing changed).** Without them: small 321 to 283 ms (12%), mixed 135 to 130 (3%), large 345 to 342 (1%). Leaving them out only for the first 4096 bytes, which always take one read, saves nearly all of it: small 281 ms. What that would lose, for a file read in one go: `FILE_CHANGED` for a file that changes between open and close, which now makes dupes report it and exit 1; and a file whose size changed between the walk and the read would no longer be noticed there. No wrong group could come of it: files are grouped only after the byte-by-byte compare, which reads both files again and treats a difference in length as different files. At worst two copies, one of them changing while dupes runs, are not shown, and no error says why. nasmkit does no such check at all. `hash_file` is public, so changing what it promises needs a note. **Decided with Ted: check only files that take more than one read.** `hash_file` now opens with a plain `open`; when a second read is needed it looks at the file by its path (`file_info_follow`, as `open` follows a link) and checks it with `file_same` at the end. What can be missed is said in its comment and in the docs (section 21): a change in a file read in one go, and in a longer one a change during its first 64 KiB. hash was never released, so no note. A test: a 20 MB file that grows while it is hashed gives `FILE_CHANGED`.
- **The rotates.** In memory, shifts 8.85 GB/s, `rol` 17.12 (C++ 12.62): the shift loop is held by its extra ALU work (two shifts, an `or` and a `movabsq` before each `imul` with a 64-bit constant), `rol` by `imul`. In dupes it shows only on large files: large 335 against 314 ms (6%), mixed 166 against 162, small none. So `rol` would show, a little, where files are large.
- **primes**: JP10 38 ms, C 21, C without vectors or built-ins 25: a branch per byte in the counting loop where gcc has none (5 ms), `n` compared in memory (2 to 3 ms), the rest not measured (see its RESULTS.md).

*Done since the benchmark:* several keys in `sort_records`; `rol` and `ror` (chapter 4); hash_file's two `fstat`s measured in a copy, then (decided) only for files that take more than one read (see above); the primes loops stay as they are, written the plain way on purpose; "no memory" tested under `ulimit -v`; the docs: `docs/reference.md` sections 18 to 21, files, sort, strbuf and hash, each with a whole program that the tests build, run and compare with `docs/examples/NAME.out`, `bytes_equal` in section 13, and the cheatsheet (the `as`/scratch example and the key lists are in `ages`, the wrong kind is shown and said plainly, the `FILE_CHANGED` tick is in section 18; doccheck now also reads `lib/*.j10`, so a name a library declares is no placeholder); the final report, `REPORT.md` (no longer in the project).

*main pushed without a tag (Ted, Dec 2026), then tagged 1.1 (Dec 21, 2026, with both things left done):* ahead of 1.0.1, on its way to 1.1; the README says so, and that jp10 learn is unfinished. The never-released note in `sort.j10` is out (it was the only note), and the public list has none. *Left.* 1. jp10 learn, parts 3 and 4 (done Dec 21, 2026; the next things for it are in "jp10 learn: where it stands"). 2. nasmkit's fix of its hard-link bug, then its two exceptions out of the tests (see above): done Dec 21, 2026, below.

*The other AI's second hunt (Dec 20, its programs in `holes/` of a copy):* five faults, each fixed with a failing program or a test, and in the notes for 1.1: a shift by a variable count `via rcx` (refused now, a commit of its own); `f as i32` into a wider parameter, which did not assemble (a commit of its own), and the wrong advice for `mov f as i32, w`; `sort_records`' offset near the largest `i64`, and the same overflow in `arena_init`; a count below 0 in `files` and the sorts (-22, and `file_write_all` no longer empties the file); and a copy of the project that kept the first folder's jp10.

*Known faults found during the stage.* All fixed (see the notes for version 1.1): the circle of an xmm and a whole-number register (now through `r11`, tested by `tests/tools/argmix` with a fixed seed: 1,500 calls whose whole-number and decimal arguments, `as u64` and `as f64`, and loads through argument registers read each other's registers, in the normal and test builds); the lookups that carried on (`step_kind`, which also covers `lower_decimal`'s filter; `flags_after_op` and `walk_op`; `jump_bit` and `other_kind`, with `NJUMPS` from the table; the relation functions and `lower_dec_test`; an `xchg` between the two kinds of register in write.c); and the two messages. write.c's switch over step kinds has no `default`, so `gcc -Wall` names a missing one.

*Running the tests.* The last test, that the tests wrote nothing into `lib/`, compares `ls -la lib`, whose `..` is the project's own folder: it fails when something is built in the root folder while the tests run, so it fails if Ted builds there during a run (Dec 20: Ted rebuilt `bits` at 07:47 to show someone, during a run, and the check failed; no test builds in the root, and a fresh clone passed). A failure of this check alone, with something built in the root folder at the time, is not a fault of the tests. `JP10_NO_SKIP=1 make test`, with `NASMKIT_DUPES` set to nasmkit's built dupes (`apps/dupes/build/dupes` in nasmkit) unless `dupes` is in `PATH`. The tests never run nasmkit's dupes with `-D`, `-i` or `-L` on anything but a fresh copy, and always without a terminal.


**jp10 learn: where it stands** (between stage 9 and stage 10; kept up to date, enough to carry on from).

*What Ted asked for.* `jp10 learn count.c` shows every function of a C file in JP10, as gcc compiled it, with the C line beside the first instruction that came from it; `jp10 learn count.c NAME` only that function; the output can be built and changed. For reading and learning: it shows what gcc really did. Not a C compiler; nothing it prints is used by the translator. It only compiles the C, never runs it. Being honest matters more than covering everything: a function it cannot translate exactly gets no JP10, only the C line, gcc's instruction and the reason, and the others go on; at the end it says how many were refused, and exits with an error status. It never prints what it is not sure of, and never leaves an instruction out without saying so. C names are kept (a JP10 word or register name changed a little, and said so); a value with no name is `v1`, `v2` with a comment; `reads` for a pointer to const; `returns`, `uses` and `changes` from what the code does, and jp10's own check must agree; blocks, `else`, `loop`, `break`, `return` as Ted would write them; a jump out of several blocks is `break NAME`, or a loop that runs once where there is no loop to leave (counted); `preserve` as gcc saved registers, naming which; only the sections needed at the top; where JP10 has no instruction for gcc's, the JP10 steps that do the same, with gcc's instruction in the comment ("gcc: sete"). No labels, no new syntax, no language change without Ted: what the tool lacks is reported, with how often it came up. Out: programs without their C, optimised code such as -O2, C++, threads.

*gcc's options* (Ted's; all 806 functions of JP10's source and test tools can be written without labels with them): `-Og -g -fno-jump-tables -fcf-protection=none -fno-stack-protector -fno-if-conversion -fno-if-conversion2 -fno-optimize-sibling-calls -mno-red-zone -ffixed-r11 -ffixed-xmm15`. The last two keep gcc off JP10's scratch registers almost everywhere; a function that still uses one is refused. Suggested in part 1, each tried on the lessons: `-fno-pie` (plain addresses and calls, as JP10 links with `-no-pie`), `-fno-builtin` (a call in the C stays that call: `printf` is not turned into `puts`, nor `strlen` into a loop), `-fno-inline` (each C function stays a function), `-fno-shrink-wrap` (registers are saved at the entry, so one `preserve` block covers the function), `-fno-stack-clash-protection` (Debian's gcc probes large frames by default), `-U_FORTIFY_SOURCE` (Ubuntu's gcc would call `__printf_chk`). Not suggested: `-fno-bit-tests`, which turns lesson 6's 13-line bit test into a 40-line tree of compares. `-mmove-max=64`, to keep struct copies out of the `xmm` registers, is refused by gcc 16 (only 128, 256, 512).

*The four parts*, each committed and then stopped, each with its own tests and the broken copies that fit it; until a part is built, what it covers is refused with a reason. 1. On paper (done; Ted's answers awaited, below). 2. The tool, for whole numbers, pointers, text, `if`, loops and calls: lessons 1, 2, 4, 5, 9, 10, 11, 12. 3. Decimals, structs, arrays of structs, `switch`, calls to the C library: lessons 3, 6, 7, 8. 4. 500 random C functions from a script with a fixed seed, the run on JP10's own source (counts translated and refused, the five most common reasons), and the docs (`docs/`, with one lesson worked through).

*Finished when `make test` shows:* every earlier test, and every skip rule; each lesson's output builds with no edits, errors or warnings; each lesson function gives the same result as the C and leaves the same memory, for 10,000 random inputs and the difficult ones (0, -1, the largest and smallest numbers, empty text, an empty array), in the normal, junk and `--check` builds; the same for at least 500 random functions (inputs where C has no defined answer left out); on JP10's own source it never crashes or hangs, and each function is translated and accepted by `jp10 check`, or refused with a reason; C that does not compile shows gcc's own message and gives an error status; it works with the gcc here (which versions were tried, and what happens with others); broken copies include at least a jump turned round, a flag-changing instruction moved, a missing widening, a register left out of `changes`, and a refused function printed anyway. The final report: totals and failures, the full output for the linked list and for the file with five functions, the counts from JP10's own source, things to try by hand, what the tests do not cover. Commit only when Ted says so at the end.

*Part 1: the files that change.*

- `src/learn.c` (new): runs gcc and objdump, reads their output, and holds the function as blocks of gcc's instructions with the C lines and variable locations. `src/learn_shape.c` (new): finds the loops and blocks in gcc's jumps and turns them into `loop`, `break NAME`, `else` and `return`, or refuses. `src/learn_write.c` (new): names, types, the contract lines and the JP10 text. Before printing a function, `learn` runs jp10's own parse and check on what it wrote; a function the check refuses is refused, with the check's message, never printed. These three use the translator; the translator never uses them.
- `src/main.c`: the `learn` command and its usage line. `Makefile`: the new files.
- `learn/` (new): the twelve lessons, C and JP10, and `README.md`. The hand-written JP10 is what part 2 and 3 compare the tool's output with: a difference is either a mistake in the tool or in the hand version, and is reported.
- `tests/run_tests.sh`: a section for `learn`. `tests/learn/` (new): refused C with the expected reasons, a C file that does not compile, the lessons' expected output. `tests/tools/learnagree.c` (new): for each lesson function, random and difficult inputs run through the C and through the JP10 (a JP10 driver program per lesson), results and memory compared, in the three builds. `tests/tools/cgen.c` (new, part 4): the 500 random C functions. `tests/mutants/`: the five broken copies.
- `docs/learn.md` (part 4) and a line in `docs/reference.md`'s commands table.

*Part 1: how it reads gcc.* `gcc -c -g FLAGS -o TMP.o FILE.c` (a failure shows gcc's message, status 1); `objdump -d -r --no-show-raw-insn -w TMP.o` for the instructions in AT&T form, with the relocations that name what a call or a global is; `objdump --dwarf=info,loc` for each function, its parameters and variables, their types (base types, pointers, `const`, structs with each field's offset, arrays) and where each lives over which addresses (a register, the frame, or nowhere: removed by gcc); `objdump --dwarf=decodedline` for the C line of each address; the C file itself for the text of the lines. Tried on `fib.c`: `n` is in `rdi` until 0x11 and in `rbx` after it, as the hand-written lesson says. Needed: gcc and binutils (objdump), which jp10 already needs (`as` and `ld` are binutils). Tried here: gcc 16.2, binutils 2.47.50. objdump's text is read strictly: output it does not expect is refused with a message, never guessed at. An option the gcc does not have (older gccs lack some) is left out and said so on standard error; a missing `-ffixed-r11` or `-ffixed-xmm15` is an error.

*Part 1: what gcc does, and how it is shown* (from the twelve lessons; the hand-written JP10 does this):

- gcc's loops jump to their test at the bottom first. JP10 shows `loop { test; J break; ... }`, J being the jump that leaves; where gcc jumps back at the bottom instead, J is its opposite and the comment says so ("gcc: jne back").
- gcc's `if` jumps over the C's block, the opposite of the C's test; JP10's jump at the top of a block does the same, so the jump is gcc's own: `cmp c, v1` / `jne { add 1, n }`. Where the jump goes to a block placed elsewhere (a shared `return -1`, the else part), JP10 writes the block where the jump is, with the opposite jump, and the comment names gcc's.
- A small block reached from two places, such as a `return` or one line, is written in both (3 times in the lessons); a loop that runs once was not needed in the lessons.
- A variable keeps its C name in the register it starts in; in another register it is `n2`, `n3` with a comment ("n, kept across the calls"). One register may hold several variables: JP10's two names for one register.
- A value's JP10 type follows its use: gcc's `movzbl` into `eax` then `testb %al` is a `u8`, and JP10 writes `movb`. The comment says "gcc: movzbl". A wider or narrower form of gcc's instruction is written only where every bit read later and every flag a jump reads is the same; otherwise the function is refused.
- `lea` for arithmetic becomes `mov` and `add`/`sub`/`shl` or `imul`, naming gcc's `lea`; only if no jump after it reads flags those set, else refused. `lea` for the address of an item becomes JP10's `lea items[i], p`, which uses `r11` when the item size is not 1, 2, 4 or 8 (`r11` then in `changes`; gcc's `salq`/`addq` named).
- `movq %rdi, %rax` / `cqto` / `idivq` is one `idiv b, a -> q, r`, gcc's three instructions named.
- `sete` and the like: `mov 0, z` / `jne { mov 1, z }` (mov leaves the flags), naming gcc's.
- `pxor %xmm0, %xmm0` before `cvtsi2sd` only breaks a wait on the old value: not written, said in the comment.
- `testq` on a pointer is `cmp 0, p`: JP10 refuses `test` on pointers; the flags for `je` and `jne` are the same.
- `comisd` is `ucomisd` (the same flags; it only also signals for a quiet not a number). `jbe` after it, which JP10 allows only past a `jp`, gets `jp { jbe { ... } }`, which is gcc's meaning: its `jbe` is taken for not a number too.
- A rotate count the C masks (`k & 63`) and gcc leaves to the processor gets the C's `and 63` back: `--check` stops on a count of 64 or more.
- A variable that takes over another's register (`j = n - 1` in `rsi`) needs `mov n, j`, which JP10 writes as `movq %rsi, %rsi`: one instruction more than gcc, said in the comment.
- Recursion and calls between functions of the file: contracts worked out from the callees first, and round again for a loop of calls until nothing changes.
- `push`/`pop` of `rbx`, `rbp`, `r12`-`r15` is `preserve REGS { ... }`, gcc's registers in gcc's order in the comment; gcc's `subq $8, %rsp` to line up the stack is JP10's own business, said once.
- The hand-written lessons pass `jp10 check`, and a driver run on a few inputs each agrees with the C in the normal, junk and `--check` builds.

*Decided with Ted (part 1).* All eight suggestions, and the suggested options, with three additions:

1. C's silent cut of a `long` to an `int` (gcc's 32-bit instruction reading the low half of a register written as 64 bits): refused for now, counted on JP10's own source and the random functions in part 4, then decided. No language change yet. **Decided (Ted, Dec 21, 2026): it stays as it is, refused.** Counted in part 4: 29 of the 1,031 refusals on JP10's own source, 174 of the 307 in the 500 random functions; 29 on real code is too few to change the language for.
2. The top half of a 128-bit multiply (division by a constant): a call to `mul_high_u64` or `mul_high_i64` of `lib/wide.j10` (until Dec 27, 2026 an `asm` block with gcc's one instruction), and a comment explaining the division. **Below it, a comment with the way one would write it in JP10** (`div 10, x -> q, r`), saying that gcc's one instruction is faster and that `div` is the one to use unless one has measured.
3. `if` where JP10's `if` gives exactly gcc's instructions: gcc's `cmp X, Y` and a jump over a block is `if Y REL X { ... }`, REL being when the block runs (`cmpb %sil, %al` / `jne` is `if v1 = c`); `test` stays `test` and a jump, as `if` would write `cmp $0`. **Every jump that reads backwards, such as `je { return 31 }`, gets its meaning in words**: "only when m is not 2: skip this if it is".
4. No `main`: `library NAME`, every function `public`. `main` becomes `start`; `return X` is `call exit(X)`.
5. C library calls: `use cstd` or `use cmath`, only what those declare; another C function is refused, naming it.
6. `char` and `char *` are `u8` and `*u8`; `signed char` is `i8`; a plain `char` gcc sign-extends is read `as i8` there, with a comment.
7. Struct copies through `xmm0`: two 8-byte `mov`s through `r11` for each 16 bytes, naming gcc's instructions.
8. **The hand-written lessons are the expected output.** Where the tool writes something different that is just as good, both are shown to Ted; the tool is not bent to match.

The hand-written lessons have these changes since part 1: `if` where it gives gcc's instructions, the words beside each jump that reads backwards, the `div` comment in `divide.j10`, and two mistakes fixed (`primes.j10` has six functions, not five; `cheapest`'s comment had `jbe` the wrong way round).

*Part 2: where it stands* (whole numbers, pointers, text, `if`, loops, calls; lessons 1, 2, 4, 5, 9, 10, 11 and 12). Done, with the full `make test` passing; committed a lesson or two at a time.

- **The files.** `src/learn_read.c` runs gcc with the options above and objdump three times, and reads the instructions, the debugging information (functions, parameters, variables, types, location lists) and the line table. `src/learn.c` does the rest, in the steps its head comment lists: blocks, values, types, shape, text, contract; then `jp10 check` on the whole file, run as a separate process (jp10 stops at an error, so it cannot check in-process). `src/learn.h` holds their types. Two files, not the three planned: the shape and the text share too much to part well. `main.c` has `jp10 learn FILE.c [NAME]`.
- **How a value becomes a name.** Each register's values are "webs": from where gcc writes it to where it is read, joined where paths meet if it is still to be read. An instruction that reads and writes one register (two-address, and `lea k(%r), %r`) keeps one web, unless the debugging information gives the two values different C names; then JP10 copies first (`mov n, j`, "gcc: none; j takes over n's register"). A web's C name is the variable the location lists put in that register where it is written or read. **When the register has two names at once** (gcc 13 and 16.2 both list `b` and `t` for `rdx` in `gcd` just after the `idiv`), the one the writing instruction's C line gives a value to (`long t = a % b;`: before `=`, a compound assignment, `++` or `--`); otherwise the one in no other register there (decided with Ted after part 2). A second web with the same C name is `n2`, and its comment says why when the code shows it: "n, kept across the calls" (a register calls leave alone, holding it at a call), "a, where idiv wants it", "where idiv leaves the remainder" or "the quotient", "n, where mulq leaves the top half", "rest, out of rdx, which idiv uses" (copied out of `rax` or `rdx` with a division to come); else "n, here too"; a C name JP10 keeps for itself gets `_` and says so on the declaration. Its type: the C's type (`char` is `u8`, `signed char` `i8`, `const T *` `reads *T`); a named value read wider than its type is the widened copy (`i, widened to 64 bits`); webs joined by a move, arithmetic or a compare share a type, the C's name deciding, then the jumps, shifts and divisions that read them; a byte with nothing to say is `u8`, another number signed.
- **The shape.** Dominators give the loops (a back edge into a block that does not dominate it is refused: a loop with two ways in); a loop's follow is where its head leaves to. Post-dominators in each loop give where the two ways of a jump meet. A jump to a short way to a `ret` (at most three lines) gets the return written where the jump is. `loop { ...; J continue; break }` and `loop { ...; J break }` become `loop { ... } J`. A block reached twice is refused; no loop that runs once was needed yet. `if` where JP10's `if` gives gcc's `cmp` and jump; else the jump, and the words when it reads backwards.
- **Folded into one line.** A call's argument moves and the move of its result; the move into `rax` before a `ret` (`return X`, widened the way gcc widened it); `movq %rdi, %rax` / `cqto` / `idivq` and a store of the remainder (`idiv b, a -> q, rest2[0]`).
- **What JP10 has no instruction for.** `lea` arithmetic: `mov`, `shl`, `add`, `sub` or `imul`, naming gcc's `lea`. `sete`: `mov 0, z` / `jne { mov 1, z }`. `xor %eax, %eax`: `mov 0`. `testq` on a pointer: `cmp 0, p`. One-operand `mulq`/`imulq`: a call to `lib/wide.j10` since Dec 27, 2026; before, an `asm` block with gcc's instruction, and the `movabsq` of its constant inside it when nothing else reads it (JP10 wants one name for an `asm` block's result register, and gcc may load the constant into that register); below it the division it stands for, worked out from the constant and checked, and "Written by hand: div 10, n -> q. gcc's way is faster; div is the one to use unless you have measured." A rotate by a count: `and 63, count` first, as `--check` wants it said.
- **The flags.** gcc's last flag-setting instruction before a jump must be the last one in the JP10 too; JP10 written for gcc's `lea` or `xor` changes them, and a jump after that is refused.
- **The contract.** `changes`: what the function's lines write, what JP10's own steps write (`idiv`: `rax`, `rdx`), an argument register only where a call loads it, and the callees' changes, round again until nothing changes; less the result register and what `preserve` puts back. In a library jp10 check does not warn of a register listed and never changed, so this must be exact on its own (found on `lcm`: `rdi` was listed).
- **Refused in part 2, with the reason:** decimals, structs, arrays of structs, a `switch` (its C line), calls to functions not in the file (the C library), globals, variables on the stack, `main` (it becomes `start` in part 3), a jump out of the function, C's silent cut (decision 1: gcc reads part of a register written whole), an instruction it does not know, and whatever jp10 check refuses (its message, and every caller is refused too).
- **The tests (section 24).** Each lesson: the output is `tests/learn/LESSON.expected` (the tool's own output; see the differences below), it builds and checks with nothing to say, and `tests/tools/learnagree` runs each function on 10,000 random inputs and the difficult ones through its C and its JP10, in the normal, junk and `--check` builds; results and the memory left behind must be the same. Inputs where C has no defined answer are left out (a division by 0, `INT64_MIN / -1`, `-k` for `k = INT_MIN`, `%` of `INT64_MIN`, overflowing `lcm`), and so are those that take too long (`fib` above 25, `sum_primes` above 300). `tests/learn/widen.c` holds three widenings gcc does each way; `tests/learn/inplace.c` a lea that writes the register it reads under a new name (written by the new name, or with a shift refused by learn: found with gcc 13, where a random function had `v4 and x1 are two names for rdx` from jp10 check). `bits` exits with 1: `parity` is refused (decision 1), and a test checks its C line, gcc's instruction and the reason. C that does not compile shows gcc's message, status 1; `jp10 learn FILE.c NAME` shows one function; a name the file does not have is an error. Broken copies (`tests/mutants/learn_*.mut`, caught by `check_learn`): a jump turned round, the compare written one line early (a flag-changing instruction between it and its jump), a missing widening (`as u8` left out), `rdx` left out of every `changes`, a refusal that does not stop.
- **Differences from the hand-written lessons**, to show Ted (decision 8; the tool is not bent to match): no lesson title or prose at the top; "no name in the C" where the hand version says what the value is (`d * d`); "n, here too" where it says why, now only where the code does not show why (`to2` in `copy`, `j2` in `pairs`); a new `v` name for each value where the hand version reused one; the C line beside gcc's first instruction for it, where the hand version sometimes moved it to the line that reads better; "gcc: jne back" on the jump, not on the compare; the constant of a 128-bit multiply as an argument of the call to `wide`. `gcd`'s remainder is `t`, as in the hand version, since the rule above. The JP10 instructions are the same in every lesson but these: `copy`, `reverse` and others have the same lines; `lcm`'s `changes` matched once `rdi` was taken out.
- **Tried with** gcc 16.2.0 and GNU objdump 2.47.50 (Debian), and in 1.1 with gcc 13 (Ubuntu 24.04). The `.expected` texts are gcc 16's: `LEARN_GCC` in `run_tests.sh` names it, and with another gcc major version that comparison is skipped with a line naming both (gcc 13 writes `months`, `fib` and `primes` differently, and they still agree with their C); everything else runs. Other versions: an option the gcc lacks would stop gcc with its own message (part 4 leaves out the optional ones and says so).

*Part 3: where it stands* (decimals, structs, `switch`, the C library; lessons 7, 3, 8, 6, then `use cstd`/`use cmath`, in Ted's order, each committed and then stopped). Each lesson: the output is `tests/learn/LESSON.expected`, the lesson is in the three loops of section 24 and in `check_learn` (section 12), learnagree has its functions, and broken copies that fit it.

- **Lesson 7, structs: done.** The `xmm` registers are followed like the general ones (`NR` 32, `NG` 16 the general ones): a decimal's type is the C's, or `f64`/`f32` from gcc's instruction; parameters take `rdi`... and `xmm0`... each in turn (`param_reg`), a decimal result comes in `xmm0`, and a call changes every `xmm`. `pxor x, x` is `mov 0.0, x`, or nothing when only `cvtsi2sd` follows it ("gcc: pxor ... first"); `movsd`/`movapd` are `mov`; `comisd` is `ucomisd` ("which sets the same flags"). After a decimal compare a written `jb`, `jbe` or `je` gets `jp { ... }` around its block, or `jp break` before it; with an `else`, or to a return, it is refused for now. A pointer to a struct is `*NAME`, and the struct is declared at the top (`struct  public NAME { ... }`, C's padding as `_pad: u8[N]` fields); a field is `p.count`, `items[i].price`, `items[2].id`; a struct as a value, an array variable, a field inside a field are refused. gcc's own scaling of an index into items of 16 bytes or more (`movq %rdx, %rax; salq $4, %rax`) is folded: with `addq %rdi, %rax` after it, `lea items[i], p`; as an index scaled by 1, `items[i].price`, the line naming gcc's two steps. An index into items whose size is not 1, 2, 4 or 8 puts `r11` in `changes`. A block of one line that goes straight on to where two ways meet is written in both (`lea items[i], best` in `cheapest`). An `if`/`else` whose jump goes to the block placed first in gcc's code writes that block first; `testq %rax, %rax` on a pointer can be `if best = 0`. Fixed on the way: `learn_read.c` read every field's offset as 0 (objdump writes `DW_AT_data_member_location:` with no space). Learnagree: 16 `struct item` in a 256-byte slot (prices with 0, -0, both infinities, not a number, the largest and smallest), a decimal result compared bit for bit, `cheapest`'s pointer as the item's number. Broken copies: `learn_no_jp` (no `jp { }`), `learn_field_wrong` (the next field's name), `learn_r11_forgotten`.
- **Lesson 7's differences from the hand version**, to show Ted: the same JP10 instructions and contracts; the differences are those of part 2 (`v1`/`v2` where the hand says `p` and what the value is, the C line beside gcc's first instruction for it, `jbe { lea items[i], best }` on one line), and two new ones: the `ucomisd` line names gcc's `movq %rdx, %rcx; shlq $4, %rcx` that it folds (the hand leaves them unsaid), and gcc's instructions keep objdump's spelling (`shlq`, where the hand has `salq`).
- **Lesson 3, decimals: done.** Both functions were written once lesson 7 was in; two changes for it. gcc's `pxor %xmm0, %xmm0` giving the result straight to a `ret` is `return 0.0` (so `jne { return 0.0 }`, as in the hand version). A widening move from memory names gcc's instruction (`mov a[i], v1  # gcc: movslq`), as the hand versions do; the earlier lessons' output does not change. Learnagree: `largest` and `average` on 64 `int` and `n` from 0 to 64, `average` bit for bit. Broken copies: `learn_divsd_swapped` (a decimal instruction's operands the wrong way round), `learn_zero_dropped` (every `pxor` taken for one that only breaks a wait). Differences from the hand version, all of part 2's kinds: `v1`, `v2`, `v3` with "no name in the C" where the hand has `r` and says "n as a decimal", "the answer"; the `regs` in the order first used; `return 0.0`'s note says "gcc: je to it   gcc: pxor %xmm0, %xmm0" where the hand says "gcc: je to a pxor %xmm0, %xmm0 at the end".
- **Lesson 8, the linked list: done**, with no change to the tool: the same JP10 instructions as the hand version. Differences, all of part 2's kinds: `p2` ("p, here too") where the hand has `last` ("p, one step behind"); the jump's note "gcc: jne back" on `je break`, not on the compare; `testq %rdi, %rdi` in full; no `return p;` beside `return p2`, as gcc's line table gives that `ret` the loop's line (the hand moved it). Learnagree: 16 nodes in a 256-byte slot, each `next` the number of the node it points to, then the first node's number; the C and the driver turn them into pointers; lists of 0 to 16 nodes in a random order, `list_last`'s pointer as the node's number. Broken copies: `learn_loop_jump_same` (`} je` where `} jne` is right), `learn_copy_dropped` (`mov p, p2` left out as a copy of the same C name).
- **Lesson 6, switch: done.** A `switch` line is no longer refused (jump tables are off in gcc's options, so gcc writes compares and jumps). gcc's bit test is kept: `testl $5546, %eax` on a value written as 64 bits is written `test 5546, v1` on the whole register, "gcc: testl, on the low 32 bits: the same flags", allowed only for a mask whose top bit is clear (`narrow_test`; then ZF comes from the same bits and SF, CF and OF are 0 both ways), and the value tested by the mask is `u64`. The mask is explained where gcc built it as `mov $1, %rax; mov %edi, %ecx; shl %cl, %rax` (`bit_test_of`): "only when month is 1, 3, 5, 7, 8, 10 or 12: skip this for the others". Learnagree: `days_in_month` on months mostly from -3 to 16 and any `int`, `leap` 0, 1 or any. Broken copies: `learn_switch_signed` (`if month > 12` without `as u32`), `learn_mask_words_off` (the months one bit off). Differences from the hand version: the same instructions, but the end, where the tool follows gcc's order, `jne { return 28 }` / `return 29`, and the hand has `je { return 29 }` / `return 28`: just as good, to show Ted. The rest are part 2's kinds: `v1`, `v2` where the hand has `bits` and `count`; the C lines as gcc's line table gives them (line 4, `switch (month) {`, for the bit tests, where the hand writes `case 1: case 3: ... case 12:`).
- **Calls to the C library: done** (decision 5), tried on `tests/learn/clib.c`: `sqrt`, `strlen`, `strcmp`, `printf`, and `perror`, which is refused. The tool reads the `c` lines of `lib/cstd.j10` and `lib/cmath.j10` from the folder jp10's own libraries are in, and only those: a call to another C function is refused, naming it ("a call to perror, which is neither in this file nor declared by use cstd or use cmath"); so is a `callback` argument, and arguments on the stack. A call is `mov sqrt(v1), v3` or `call printf(...)`, and `use cmath` / `use cstd` go under `library NAME`. A function that calls C lists in `changes` all C destroys (`rax`, `rcx`, `rdx`, `rsi`, `rdi`, `r8`-`r11`, every `xmm`), less its result. Text constants: `learn_read.c` reads the `.rodata` sections (`objdump -s`) and a relocation's added number, and a `mov $.rodata..., %edi` is the text itself, `"n is %ld, d is %f\n"` (a byte JP10 has no escape for is refused). After `...`, the arguments come from the format, which must be a text in the call (`format_args`: `%f` and its kin a decimal, the rest whole numbers, `*` one more); gcc's `movl $1, %eax` must give the count of decimals, and is folded into the call, said ("which JP10 puts in al itself"). gcc's `subq $8, %rsp` before a call with nothing pushed is said in a comment line at the top. `(long)strlen(s)` is `return v1 as i64` ("the same bits, read as C's cast to i64 reads them"). A decimal instruction that ends a variable's place in its register (`mulsd %xmm0, %xmm0` for `x * x`: gcc's location list ends `x` there) writes a new value: `mov x, v1` / `mulsd v1, v1` (one copy more than gcc, said); whole numbers are left as they were, so part 2's output does not change. Learnagree: `distance` on two decimals (0, -0, the infinities, not a number, huge and tiny ones), `text_length`, `same_text` (a third of them the same text), `show`, whose `printf` output is compared too; the Makefile links learnagree with `-lm`, and a driver whose lesson uses `cmath` or `cstd` uses them too. Broken copies: `learn_c_changes_forgotten`, `learn_format_all_whole` (`%f` read as a whole number), `learn_text_newline_lost`. No hand-written lesson to compare with. The refusals that said "part 3" for globals, variables on the stack and `main` now say "not yet"; **left for Ted:** `main` as `start` (decision 4) was not on the list for this part and is still refused.
- **Part 3 is done** with that. Next is part 4 (the 500 random functions, the run on JP10's own source, the docs).

*Part 4: where it stands* (Ted's order, each step committed and then stopped: 1. the 500 random functions, 2. JP10's own source, 3. the docs). All three done.

- **1. The 500 random functions: done.** `tests/tools/cgen DIR [COUNT [SEED]]` writes `DIR/rnd.c`, 500 functions from a fixed seed with what the lessons use: `long`, `int`, `unsigned long`, `unsigned`, `unsigned char`, `signed char` and `double` values, arithmetic, shifts, division by a constant and by a value, compares as numbers, `?:`, `if`/`else`, loops over an array of `int`, over text, over `struct item`s, down a linked list, a count, or a number that shrinks, `break`, `continue`, `switch`, calls to the functions before it and to `abs`, `labs`, `strlen`, `sqrt`, `fabs`, `floor`. Each function keeps mostly to one type, so not every one is C's silent cut. Every loop ends whatever the numbers are. `DIR/rnd_wrap.c` holds a twin of each function that does the same steps but notes where C has no defined answer (a signed overflow, a division by 0, a shift past the top, a decimal too large for a whole number), and the table learnagree needs; learnagree built with `-DLEARN_RANDOM -IDIR` leaves out those inputs, and its JP10 driver now shares one variable for each kind of argument in each place (500 functions had more than 64 on its stack). Section 24: the 500 must be 500 written or refused, every refusal with a reason (`why:`), the JP10 checks with nothing to say, and each function written agrees with its C on 1,000 inputs (100 in `make check`; fewer where C has no answer: 148,875 in all) in the normal, junk and `--check` builds. The reasons, counted, are in `tests/out/learn/random/reasons`. `check_learn` runs them too, 100 inputs each.
  - **Counts (gcc 16.2):** 168 written, all agreeing with their C; 332 refused: C's silent cut (decision 1) 167; variables on the stack 65; jp10 check refused what learn wrote 31; a call to a refused function 13; a global (a decimal constant other than 0) 8; a decimal compare to a return 7; `js` and `jns` 7; a shift whose sign is the other way 12; `cvtsi2sd` on an unsigned 4; two ways into one place 4; and a few others.
  - **Found and fixed in learn:** two structs gave two `struct` sections (now one: `struct  public item {...}` then `        public node {...}`); a call's argument was looked for past the call before it (a second `labs` call got the first one's `0`); C's silent cut was missed where a one-operand instruction reads the register (`divl %esi` on an `unsigned long`; `div` and `mul` reading `rax` at 32 bits too), and where every read of a 64-bit value is 32 bits wide. The lessons' output did not change. Broken copies: `learn_call_arg_earlier`, `learn_div_cut_missed`.
  - **For Ted:** the 31 refusals by jp10's own check are learn's mistakes caught before printing (never printed, so honest, but worth a look); decision 1 is now counted on 500 functions: 167 of the 332 refusals.
  - **The 31, after Ted's review (fixed before step 2):** 24 are now written and agree with their C; 7 are refused by learn itself, with a reason, before the check. By cause: C's cast between signed and unsigned of one size, where gcc writes nothing (`as` now on moves, arithmetic, compares, `lea` steps, call arguments, both operands of `div`/`idiv`, and a compare whose jump or `set` reads the other sign), 15; `div`'s 0 in `rdx` written as its own `mov 0`, which took a second name for `rdx` (now folded into `div`, which puts it there itself), 1, and with it the `asm` block of a 128-bit multiply, whose result register needs one name in the function (every value in `rdx` now shares one name when they are of one type; refused with a reason when not), 5; a signed value widened into an unsigned type (`(unsigned long)i`; now through a second, signed name in the same register, `wide`, then `as`), 3; `seta` after a decimal compare (now inside `jp { }`, as jumps are), 2; a decimal's bits kept in a whole-number register across a call (`movq %xmm1, %r14`; now `as`), 1; a callee's `changes` taken from the registers it writes, not its contract (it leaked what `preserve` puts back and left out what its C calls destroy), 1; and 32-bit `leal` reading 64-bit registers, C's silent cut that the decision-1 check missed (5 now refused), and a 32-bit `leal` whose sum is read as 64 bits (refused: JP10's 64-bit steps would keep the carry), 6. Found on the way, and only by the agreement runs: a second division by a constant in one function got the first one's constant. With all this, 193 of the 500 written, all agreeing, and section 24 now fails if jp10 check refuses any of them. Broken copies: `learn_mul_constant_first`, `learn_no_sign_cast`, `learn_callee_contract_raw`; four older ones rewritten for the changed code, the same mistakes.
- **2. JP10's own source: done.** Section 24 runs `jp10 learn` on every file of `src/` and `tests/tools/` (44 files, 1,109 functions), 60 s each: none crashes or hangs; 78 functions written, each passing `jp10 check` with nothing to say; 1,031 refused, each with a reason; jp10 check refuses none. Each file is compiled as the Makefile compiles it, through `--` (below): `-std=c99` (gcc 16 compiles as C23, whose `stddef.h` has an `unreachable` that `regcheck.c` clashes with) and the `JP10_SYSCALLS` that `learn.c` needs. Also found and fixed: a text constant as a result (`return "is";`) and one pointer taken from another were written and then refused by the check (now refused by learn, with the reason); two jumps on one compare (gcc's `je` then `jg`) had the first turned into an `if`, whose compare is gone by the second; a `set` after a compare of the other sign lacked its `as`. The reasons, counted on the source beside the 500, are in `tests/out/learn/own/reasons` (`learn_reasons` in `run_tests.sh` takes the names and numbers out).
  - **Counts on the source (the 500 beside it):** a parameter that is a struct with no name (`typedef struct { ... } Name`) 382 (0); variables on the stack, learn's gap 123 (67), counted apart; a struct given as a value 54 (0); an instruction learn does not know, nearly all a global read through `%rip` 40 (3); a parameter of a C type JP10 has no match for (a union, an enum, a function) 36 (0); a function giving a struct with no name 36 (0); `main` (decision 4) 33 (0); C's silent cut (decision 1) 29 (174); a call to a refused function 26 (11); a call to C outside `cstd`/`cmath` 24 (0); globals 19 (8). The rest are in the file.
  - **For Ted:** what real code hits is not what the random functions hit: on the source, structs are most of it (a struct with no name alone is 382 of 1,031), and decision 1 is 29; in the 500 it is decision 1, 174. The cheapest large gain would be a `typedef`'s name for a struct with none. Decision 1: decided, it stays (decision 1 above).
- **`jp10 learn FILE.c [NAME] -- OPTIONS` (Ted, after step 2): done.** Everything after `--` goes to gcc, before learn's own options, so where one says otherwise (`-O2`) learn's own win and the code is still the `-Og` code learn reads; `-D`, `-I` and `-std` work as given. The header's "Made by" line shows them. An option with a `'` is refused (they are quoted for the shell). The run on JP10's own source uses `-- -std=c99 -DJP10_SYSCALLS=...` instead of edited copies: 79 written, 1,030 refused (`-std=c99` changed one function). Tests: the options reach gcc and do not change the code, the header shows them, the `'` refusal, the usage line.
- **3. The docs: done.** `docs/learn.md`: what jp10 learn is and is not, running it (with `--`), lesson 1 (`count.c`) worked through part by part, what the comments say, a refused function (`parity`) and what is not written yet, and how it is tested. Its two output blocks are what jp10 learn prints (section 24 compares them), its C blocks are fenced as `c` and its output as `text`, so doccheck lists them as other. `docs/reference.md` has the command in its table, and the README's paragraph on jp10 learn says what it does now and points to the docs. The decision-1 refusal no longer says "for now" (decided: it stays).

*Next for jp10 learn* (Ted, Dec 21, 2026: in this order, each its own part, with the counts from part 4 to measure it by; the source count is of 1,030 refusals on `src/` and `tests/tools/`, the random one of 307 in the 500):

1. **A struct with no name takes its `typedef`'s name** (`typedef struct { ... } Point;` is `struct Point`). Today it is refused as "a struct with no name": 382 parameters, 36 results and 11 variables on the source; 0 in the 500, which have only named structs (cgen should gain a `typedef`).
2. **Globals through `%rip`**: a `data` or `buffers` entry for each global the function reads or writes, and gcc's `mov X(%rip)` as the global's name. Today "a global variable" (19 on the source, 8 in the 500: those are decimal constants other than 0, which gcc keeps in `.rodata`) and most of the 40 "instruction jp10 learn does not know" on the source, which are reads through `%rip`.
3. **Variables on the stack**: JP10's `stack` section for gcc's frame, arrays inside a function included. Today 123 on the source, 67 in the 500. Learn's gap, not JP10's.
4. **Structs by value**: given or taken as a value, which a JP10 function does as a pointer (54 results and 32 parameters on the source, 10 variables; 0 in the 500).

**A question for Ted, not a task: unions.** A union (with enums and function types, "a C type JP10 has no match for") stops 36 parameters, 20 results and 3 variables on the source. JP10 has no union; whether learn should write one as a struct of bytes, as one of its fields, or keep refusing is Ted's to decide.

**Stage 10: where it stands** (kept up to date during the stage; enough to carry on from).

*What Ted asked for.* SDL, tested with a game called lightwall: each rider drives across a grid and leaves a wall behind; running into any wall or the edge ends its run; the last one still moving wins the round. One player against 1 to 3 drones, or two players on one keyboard; a steady speed set at the start; 90 degree turns only; rounds, a score for each rider, a pause key; a short sound for a turn, a crash and a round won; our own name, colours and art. Six parts, each committed and then stopped: 1. on paper; 2. the game with no window; 3. SDL itself; 4. the game in the window, with sound; 5. the test that the window game is the same game; 6. the docs. The testing rule of chapter 10, nothing pushed until Ted says. One thread and no callback on SDL's audio thread; SDL's memory goes back through SDL's calls; the wait uses `SDL_Delay` or a timer; what the language lacks is reported with how often it came up, and no syntax is invented.

*Part 1 (on paper): done, and Ted answered every question as suggested (the end of this section).*

*The `jp10 header` faults part 1 found: fixed, in a commit of their own* ("Notes for version 1.2").

*Part 2 (the game with no window): done.* `games/lightwall/walltext` plays drones against each other, or players from a list of key presses, and prints each round; `--moves` prints every step and `--grid` the grid. `tests/tools/wallcheck` has rules of its own and plays the game again from the moves. What is not as the contracts below had it:

- In three games of four drones, 26 of 61 rounds were draws, as two of them went for the same square. A drone now avoids a square another rider can reach in the same step when it has a choice nearly as good: 10 of 290 rounds, with two, three and four drones.
- `wallgame`'s data is `round_no`, `frame`, `paused`, `winner`, `doing`, `steps` and `crashes`; `wallgrid` has `place_of(x, y)`; `walldrone` has `drone_drawn(n)`, the last random number, for the tests; `wallopts` has `keys_open`, `keys_left` and `keys_close`. `--record` comes with the window (part 4). A press between two rounds does nothing.
- `walltext` stops when its list of keys ends in a pause, as nobody is there to end it.
- The 1,000 seeds run in the normal and the junk build; the `--check` build, 15 times slower, plays 200.

*What the language lacked in part 2, and how often* (nothing was added):

- A table of structs in `data` cannot have starting values: once (the 21 positions, written as six arrays side by side). On the list for after stage 10 ("Later, if needed").
- An index could not be a variable and a constant, `ways[k - 1]`: 3 times, each a line or two more. Added since (Ted): see "Notes for version 1.2".
- "This line needs two scratch registers" for a text from a table of names as an argument of `print`: 3 times, each a `mov` into a register first.
- A drone's `if` with four ways to go on nests, as there is no `else if`: once.

*Between parts 2 and 3 (Ted, Dec 21, 2026): done, a commit each:* a folder given to `jp10` is refused as one; `\r`; the editor tests count only their own processes; an index with a constant (`ways[k - 1]`). Each is in "Notes for version 1.2".

*Part 3 (SDL itself): done.*

- `lib/sdl2.j10` is what `jp10 header sdl2 SDL2/SDL.h sdl2` wrote for SDL 2.32.74, 818 functions; never edited by hand. `sdl2` is in the list of libraries that come with JP10, and "comes in stage 10" is gone. Where another SDL version is installed, the check of the file against the header is a skip that says so, and a build gives chapter 9's warning. The tests of `jp10 header` itself call their copy `sdl2_h`, as two different libraries of one name are refused.
- `lib/sdl2_extra.j10`, which held one text, `SDL_HINT_FRAMEBUFFER_ACCELERATION`, is gone (Ted, after part 3): `jp10 header` writes SDL's 212 texts itself, in a commit of their own, and nothing was left to write by hand. For a few commits every program that uses sdl2 carried them all; now only those it uses (Ted): "Notes for version 1.2".
- `tests/sdl/sdlshow.j10` (375 lines): a window, a square the arrows move, a tone for Space, and everything handed back. It draws on the window's surface with the hint at `0`, sends only the two squares that changed, and tells a held key's repeats from a press.
- Its tests, section 25, in the normal, junk and `--check` builds: with SDL's dummy and offscreen drivers, with no sound device (one line, and it goes on) and no display (one line, status 1); and in an Xvfb of its own (`tests/sdl/x11.sh`) with real keys, the picture compared on every pixel three times (at the start, after the keys, and after the window was hidden and shown), and the sound on every sample, from the file SDL's disk driver writes (`tests/sdl/tones.sh`). Five broken copies in `tests/sdl/broken`, all caught.
- `tests/tools/sdlcount.c` counts what is opened and closed (`tests/sdl/counts.sh`). SDL keeps 4 more pieces of memory once sound was started, in a C program too, so the C program it is compared with opens a sound device as well as a window; the number itself (118 or so) changes with the environment, so both run with the same one.
- `jp10 learn` failed on `sdlcount.c`: see "Notes for version 1.2". `tests/learn/closed.c` holds it.

*What the language lacked in part 3, and how often* (nothing was added): the result of a call cannot be returned straight away (`return f(x)`), so a function that ends in a call names its result and moves it there: 4 times, one line each and no worse to read. No `else if`: once, for the kinds of event.

*Part 4 (the game in the window, with sound): done.* `games/lightwall/lightwall`: you against two drones unless the options say otherwise, `--two` for two players, another game every time unless `--seed` says so. What is not as the contracts below had it:

- `wallsay.j10` is new: the lines that tell a game were `walltext`'s own, and both programs print them now, so a game in the window and the same game as text give the same bytes.
- `draw_open(with)` is told how many riders are players, for the names in the bar (P1, D1). `run_window` is as planned; `send_keys` puts the presses of `--keys` into SDL's own queue, so they come in the way real ones do. `keys_note` became `record_open`, `record_key` and `record_close`; the list begins with the settings as a comment, seed too.
- The crash that wins a round is heard first and then the win, one after the other in the queue; with two riders a crash would else be heard only in a draw. A turn is heard only when nothing else waits, so quick turns do not lag behind.
- When someone has won the game the window stays until Escape. With `--keys` it closes after a second and a half, as nobody may be there.
- The clock starts from here when a frame is more than 1/8 s late (the plan had 1/10): a shift in place of a division. Tried by stopping the program for two seconds: it went on where it was.

*Its tests:* games of 1 and of 20 rounds or more with SDL's dummy drivers and a clock that goes on by itself (`tests/tools/sdltimes.c`), line for line the text game's, `sdlcount` the same as C's after both; no sound device, no display, a list that cannot be written, the window closed. In an Xvfb of its own (`tests/lightwall/x11.sh`): every pixel of the grid, the scores and PAUSED, after a round and after the window was hidden (`tests/tools/wallsee.c`); every sample of the sounds; real keys kept with `--record` and played again by `walltext`; frames a second, the work in a frame, the CPU. Nine broken copies in `tests/lightwall/window`. SDL keeps a piece of memory for each environment variable, so the C program it is compared with gets the same ones.

*Measured under Xvfb:* 60.0 frames a second, 0.5 to 0.7% of a core, about 30 us of work in a frame, the worst 0.4 to 1.2 ms. A real screen will differ.

*What the language lacked in part 4, and how often* (nothing was added): `return f(x)` 5 times; `else if` twice. And one that is no gap but came up 6 times while writing: `mov -1, status` before the test of a result that is also in `rax`; `jp10` refused each, with the line and the reason.

*Part 5 (the window game is the same game): done.* Nothing in the game had to change.

- **Random games** (`wall_same` in `run_tests.sh`): 240 seeds with every mix of riders and speed, one round or a game to 2 points, and a list of random presses (`wallcheck --keys`; in every fourth game Escape too). `--keys` puts them into SDL's own queue, on the clock that goes on by itself. The window's lines, `--moves` and `--grid` on, must be the text game's, byte for byte, and the list `--record` kept, played by the text game, must give them a second time. In the three builds, 36 games in the `--check` build; `make check` plays 48 and 12. About 800,000 frames and 96,000 presses in each of the other two.
- **Real keys** (`tests/lightwall/play.sh`): two players in an Xvfb, 200 random keys from `xdotool` (60 in `make check`), up to four within a few milliseconds, then Escape. Every key is in the kept list, in order; the text game plays the same from it; and the referee, which skips comments in a list now, agrees.
- Four broken copies in `tests/lightwall/same`: a list played a frame late, a key kept with the frame before, one key read in a frame, D and A changed over. The last is caught only by real keys, as `--keys` uses the same table both ways.
- SDL takes a key released and pressed again within about 2 ms for a key held down, so the second press is lost; at 4 ms apart all arrive. No finger does that, `xdotool` can.

*Part 6 (the docs): done, and stage 10 with it.* `docs/sdl.md` is new, the SDL chapter: a whole small program (`box`), events and keys, SDL's 2 ms between two presses, drawing, time, sound, testing without a screen, what is awkward, and lightwall. Its other pieces are lines of lightwall itself, so section 18 of the tests now looks for pieces in `games/lightwall` too, and runs a docs program that uses sdl2 with SDL's dummy drivers, telling it to end after a second. `README.md` has "Since 1.1.1, not released yet"; the reference, the cheat sheet and the guide point to the chapter.

*After stage 10 (Ted, Dec 21, 2026):* `return f(x)` is added ("Notes for version 1.2"). `else if` waits, and is still counted: 4 times so far (part 2 once, part 3 once, part 4 twice), none since. Another AI looks at where the time of `make test` goes. 1.2 is released: tagged `v1.2` and pushed, Dec 21, 2026. Tests by the testing rule of chapter 10; the full run is `JP10_NO_SKIP=1 NASMKIT_DUPES=$HOME/development/nasmkit/apps/dupes/build/dupes make test`.

*Rules from Ted for the whole stage:* one thread, no callback on SDL's audio thread; SDL's memory goes back through SDL's calls, never `heap_free`, and at the end JP10's heap has nothing in use; the frame wait is `SDL_Delay` or a timer, never a loop that spins; what the language lacks is told, with how often, and no syntax is invented; our own name, colours and art, no film names anywhere; `bits`, `bits.j10`, `later.md` and `surprise.md` are left alone. *At the end of the stage Ted wants to see:* the files and their line counts, a picture of a round from the Xvfb test, how much CPU the game takes, the frame times, what SDL made awkward in JP10, and a list of things to try by hand.

*Measured for part 1* (SDL 2.32.74, which on this computer is a wrapper over SDL 3.4; small programs outside the project, one of them in JP10):

- `jp10 header sdl2 SDL2/SDL.h sdl2` gives 818 functions in 2,787 lines, `jp10 check` takes 0.02 s over it, and none of its public names clashes with a library in `lib/`. A JP10 program opened a window, drew, queued sound, read real keys sent by `xdotool` under Xvfb, and closed everything, in the normal, junk and `--check` builds.
- (fixed) **A pointer to a union comes out as `**u8`:** `SDL_PollEvent(event: **u8)`, 8 functions in SDL (5 for events, 3 for haptics). It should not look like a list of texts.
- (fixed) **69 whole-number constants are left out and not listed at the end**, against chapter 9's promise that everything left out is: a `#define` whose value is another name or a sum, such as `SDL_WINDOWPOS_CENTERED`, `AUDIO_S16SYS`, `SDL_INIT_EVERYTHING`. Text ones (`SDL_HINT_...`) are not listed either.
- (solved by the union's own struct) `u8[SIZEOF_SDL_Event]` in `buffers` can start at any address (tried: an odd one), and C wants a multiple of 8.
- **Drawing.** 960 x 720, four squares drawn 15 times a second under Xvfb, 60 frames a second: the window's surface with only the changed rectangles sent, 0.3% of a core, worst frame 0.2 ms, but only with the hint `SDL_FRAMEBUFFER_ACCELERATION` set to `0`; without it SDL goes through OpenGL, 13%. A renderer with a texture that keeps the picture: 10% (OpenGL) and 14% (software). Xvfb has no graphics card, so a real screen will differ.
- `SDL_GetNumAllocations` gives -1 with this SDL. Counted through `SDL_SetMemoryFunctions`, SDL itself leaves 111 pieces after `SDL_Quit`, the same for the probe and for a C program that only opens a window.
- A held key repeats (`repeat` is 1). Several keys can arrive in one frame: six did.
- `SDL_AUDIODRIVER=disk` with `SDL_DISKAUDIOFILE` writes what was played to a file.

*The files.*

| File | What it does |
| --- | --- |
| `lib/sdl2.j10` (new) | Written by `jp10 header`, never by hand |
| `src/header.c` | Unions, and the constants left out (done) |
| `src/main.c` | `sdl2` joins the libraries that come with JP10 |
| `src/check.c`, `src/header.c` | "comes in stage 10" for a struct passed whole (done: moved to later) |
| `games/lightwall/wallgrid.j10` (new) | The grid, the riders, one step of the rules |
| `games/lightwall/walldrone.j10` (new) | The drones' brain and their random numbers |
| `games/lightwall/wallgame.j10` (new) | Frames, the queue of turns, pause, rounds, scores |
| `games/lightwall/wallopts.j10` (new) | The options, and the list of key presses read and written |
| `games/lightwall/wallsay.j10` (new) | A game told as text, for both programs |
| `games/lightwall/walltext.j10` (new) | Program: the game as text |
| `games/lightwall/walldraw.j10`, `wallfont.j10` (new) | The window's picture; our own 5 x 7 letters |
| `games/lightwall/wallsound.j10` (new) | The three sounds, made in code, and queued |
| `games/lightwall/lightwall.j10` (new) | Program: the window, the keys, the frame wait |
| `tests/lightwall/` (new) | Hand-made positions, key lists, the Xvfb script |
| `tests/sdl/sdlshow.j10` (new) | Part 3's small program |
| `tests/tools/wallcheck.c` (new) | A referee in C with its own rules |
| `tests/tools/sdlcount.c` (new) | Loaded in front of SDL: counts what is opened and closed |
| `tests/tools/sdltimes.c` (new) | Loaded in front of SDL: measures the frames, or makes the clock run by itself |
| `tests/tools/wallsee.c` (new) | The window's picture and sound against the text game |
| `tests/run_tests.sh`, `tests/mutants/`, `Makefile`, `.gitignore` | Section 25, broken copies, the new tools |
| `docs/sdl.md` (new), `docs/reference.md`, `README.md` | The SDL chapter, and what points to it |

*What goes where in SDL.* `sdl2.j10` holds everything the tool can write: the constants (scancodes, event kinds, flags), the structs (`SDL_Rect`, `SDL_AudioSpec`, `SDL_KeyboardEvent`), and the functions. Its texts, such as the hint above, are there too since part 3. `SDL_LoadWAV` (a macro) is not added: the sounds are made in code. What the tool cannot write, listed at the file's end: macros that look like functions, 10 functions with a struct passed whole (joystick ids and controller bindings), 4 that take a `va_list`, 6 structs kept closed. lightwall uses none of them.

*The game's parts.* `ALL` below stands for `rax, rcx, rdx, rsi, rdi, r8-r11`, and `ALL + xmm` adds `xmm0-xmm15`, which every C call destroys. Bodies that need more registers use `preserve`.

```
library wallgrid
const   COLS = 80   ROWS = 56   WIDE = COLS + 2   CELLS = WIDE * (ROWS + 2)   RIDERS = 4
        OPEN = 0    (1 to 4: that rider's wall)    EDGE = 255
        UP = 0  RIGHT = 1  DOWN = 2  LEFT = 3
struct  Rider { at: i32, way: i32, playing: i32, moving: i32 }
data    ahead   : i32[4] = { 0 - WIDE, 1, WIDE, -1 }     # what one square adds to a place
buffers grid    : u8[CELLS]        riders : Rider[RIDERS]
functions
    grid_clear()                                         # every square open, the edge all round, nobody playing
        changes ALL, grid, riders
    rider_place(rdi n: i64, rsi at: i32, rdx way: i32)   # playing, moving, its first square a wall
        returns rax status: i64                          # 0, or -22: not a rider, or the square is taken
        changes rcx, rdx, rsi, rdi, r8-r11, grid, riders
    riders_step()                                        # every moving rider one square, all at once
        returns rax crashed: i64                         # one bit for each rider that crashed in this step
        uses ahead
        changes rcx, rdx, rsi, rdi, r8-r11, grid, riders
    free_ahead(rdi at: i32, rsi way: i32, rdx most: i64) # open squares in a line, at most `most`
        returns rax n: i64
        uses grid, ahead
        changes rcx, rdx, rsi, rdi, r8-r11

library walldrone
functions
    drones_start(rdi seed: u64, rsi round: i64)          # each drone's random numbers and its step, for a round
        changes ALL
    drone_turn(rdi n: i64)                               # what drone n does in this step
        returns rax turn: i32                            # -1 left, 0 straight on, 1 right
        uses grid, riders, ahead
        changes rcx, rdx, rsi, rdi, r8-r11
    drone_step(rdi n: i64)  returns rax step: i32        # for the text program and the tests

library wallgame
struct  Setup { seed: u64, players: i64, drones: i64, frames: i64, points: i64 }   # frames in a step
const   DID_STEP = 1  DID_TURN = 2  DID_CRASH = 4  DID_WIN = 8  DID_DRAW = 16  DID_START = 32  DID_END = 64
data    round, frame, paused, winner : i64
buffers scores : i64[RIDERS]
functions
    game_start(rdi setup: reads *Setup)
        returns rax status: i64                          # 0, or -22 for settings that are not allowed
        changes rcx, rdx, rsi, rdi, r8-r11, grid, riders, scores, round, frame, paused, winner
    game_press(rdi n: i64, rsi way: i32)                 # a player's key: queued, at most 3 waiting
        changes rax, rcx, rdx, rsi, rdi
    game_pause()                                         # on, or off again
        changes paused
    game_frame()                                         # one frame of 1/60 s
        returns rax did: i64                             # the DID_ bits
        uses ahead
        changes rcx, rdx, rsi, rdi, r8-r11, grid, riders, scores, round, frame, paused, winner

library wallopts
functions
    options_read(rdi argc: i64, rsi argv: **u8, rdx setup: *Setup)
        returns rax status: i64                          # 0, or 2 after a message on standard error
        changes rcx, rdx, rsi, rdi, r8-r11
    keys_play(rdi frame: i64)                            # every press the list has for this frame
        returns rax status: i64                          # 0, or -22: a line that is not FRAME KEY
        changes rcx, rdx, rsi, rdi, r8-r11, paused
    keys_note(rdi frame: i64, rsi key: i64)              # a real press, added to the list (--record)
        returns rax status: i64
        changes rcx, rdx, rsi, rdi, r8-r11

library walldraw
functions
    draw_open()                                          # the window and its surface
        returns rax status: i64                          # 0, or -1: SDL_GetError says why
        changes rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15
    draw_frame(rdi did: i64)                             # only the squares and texts this frame changed
        returns rax status: i64
        uses grid, riders, scores, round, paused, winner
        changes rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15
    draw_again()                                         # everything: a new round, or the window uncovered
        (as draw_frame)
    draw_close()                                         # safe to call twice
        changes ALL + xmm

library wallsound
functions
    sound_open()                                         # makes the three sounds, opens the device
        returns rax status: i64                          # 0, or -1: the game goes on without sound
        changes rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15
    sound_play(rdi did: i64)                             # the one sound this frame calls for, if any
        changes ALL + xmm
    sound_close()                                        # safe to call twice
        changes ALL + xmm
```

`lightwall.j10` has `start` and one function that runs the window and returns a status, as `menu` does with `term`: `start` opens, runs, closes everything, checks `heap_in_use`, and only then prints and exits. `run_window(rdi setup: reads *Setup)` returns `rax status: i64`; `read_keys()` empties SDL's events into `game_press` and `game_pause`, and returns 1 to stop; `wait_frame()` waits.

*One step of the rules.* The place each moving rider goes to is worked out for all of them first; a rider crashes if that square is not open, or if another moving rider goes to the same one; only then are the squares of the others marked. So the order of the riders never matters. Two riders face to face, side by side, each run into the other's wall and both crash; with one square between them they reach it at once and both crash. The edge is a ring of squares that are never open, so nothing tests for it. A round ends when at most one rider moves; with none left nobody scores.

*Frames.* The game counts frames and never looks at a clock: 60 a second, and a step of the grid every 3 to 8 frames, by the speed. `game_frame` takes one waiting turn for each player at a step. The window's loop: read every event, `game_frame`, draw what changed, play a sound, wait. Frame n is due at the start plus n/60 of a second, by `SDL_GetPerformanceCounter`, so rounding never adds up; the wait is one `SDL_Delay` of the whole milliseconds left. More than 100 ms late (the computer slept, the window was moved): the start is moved and the game goes on from there, slower and never in a jump. No vsync: on a 144 Hz screen it would change the speed. Pause keeps counting frames, so a list of keys means the same in both programs.

*The drones.* Each has a step, as in a PLC: a number that says what it is doing now, one function for each, which acts and says which step is next. CRUISE: straight on, now and then a turn. AVOID: something is near ahead: turn to the side with more room. CUT: another rider is near: go for the square in front of it. FILL: no other rider can be reached: stay alive as long as possible, along the walls. In every step the last word is the same: never into a wall while an open square is beside it. It looks at the grid; the open squares ahead, left and right, up to 12; the open squares that can be reached from each of the three, counted by flooding; and where the other riders are and which way they go. It never sees the presses waiting in a queue, and all drones decide before anyone moves. Its random numbers come from the seed, the round and its own number, one drawn at every step whether it is used or not.

*How each part is tested with no one watching.*

- **Part 2.** Hand-made positions, each a small program with the grid afterwards as text: head-on with 0, 1 and 2 squares between, three reaching one square, a rider boxed in, the edge on each side, its own wall, all orders of the riders. The same seed twice gives the same bytes; 1,000 seeds in the normal, junk and `--check` builds. `walltext --moves` prints every step, and `wallcheck`, in C with rules of its own, plays the moves again and must agree on every crash, winner and score, and that no drone hit a wall with an open square beside it. A player's presses in the list never change which random numbers a drone gets.
- **Part 3.** `hdrcheck` on `lib/sdl2.j10`; `jp10 header --again` gives the same file when the version is the same; `sdlshow` with the dummy drivers in the three builds, and in an Xvfb display of its own with real keys (`xdotool`), a picture (`xwd`) whose pixels are compared, and the sound read back from the disk driver's file.
- **Part 4.** The picture against the grid the text program prints, square by square, after a round; two turns pressed in one frame both happen; no window, no sound device and no display each give one message or go on without sound; `sdlcount`: everything opened is closed, and SDL's own leftover is that of a program that only starts and stops SDL, after 1 round and after 20; `heap_in_use` is 0. CPU use and frame times measured, with a wide limit.
- **Part 5.** The same seed and list of keys through both programs, the presses going into SDL's own event queue with `SDL_PushEvent`; and a game played in Xvfb with real keys and `--record`, whose list the text program then plays: the rounds must be the same.
- **Broken copies:** riders moved one after another instead of at once, the same square not noticed, a queue of one, a random number drawn only when used, a surface never sent, a device not closed, a frame wait that spins.

*Found while planning: a test program in `tests/` cannot `use` a library in `games/lightwall/`, as `use` looks only in the program's folder and `lib/`.* The tests copy the game's folder into `tests/out` and build there, as other tests do. No change is asked for.

*Decided by Ted (Dec 21, 2026): all as suggested.* For the keys, one for each direction; and a crashed rider's wall stays for now, as it makes the game our own. The questions as they were asked:

1. LANGUAGE. **A struct passed whole to C** is promised for stage 10 (chapter 9, the reference, two messages). SDL needs it for 10 functions, lightwall for none. Suggested: not now; it moves to "Later, if needed", and the words change.
2. LANGUAGE (what `jp10 header` writes; no new syntax). **Unions.** Suggested: each union comes out as a struct of C's size and alignment that holds only bytes, `SDL_Event { bytes: u64[7] }`; so `buffers event : SDL_Event`, `SDL_PollEvent(event: *SDL_Event)`, and `as *SDL_KeyboardEvent` to read a key. `SIZEOF_SDL_Event` stays. A description file already made keeps working; one made again asks for `*SDL_Event` where it took `**u8`.
3. **The constants left out without a word.** Suggested: `jp10 header` asks the compiler for the value of every macro that is a whole number, and lists the others.
4. **`lib/sdl2.j10` and the public list.** It has 2,136 public lines against 263 for all of `lib/` today, and changes whenever SDL does. Suggested: it lives in `lib/`, and files written by `jp10 header` stay out of `tests/public.list`; `hdrcheck` holds them instead. With another SDL version every build that uses it gives chapter 9's warning, as designed.
5. **Drawing.** Suggested: the window's surface with the hint above, not a renderer. A renderer can come when a game needs turned or scaled pictures, as the tanks may.
6. **Keys.** Suggested: a key for each direction, arrows for player 1 and W A S D for player 2; a press for the way you are going, or straight back, does nothing. The other reading is two keys each, turn left and turn right. P pauses, Escape ends.
7. **"A player's presses never change what a drone does."** A drone looks at the player's wall, so what it does must change. Suggested meaning: presses never change the random numbers a drone gets.
8. **Rounds.** Suggested: a crashed rider's wall stays; everyone crashed is a draw and nobody scores; the first to 5 points wins the match (`--points`); the next round starts by itself after a second and a half.
9. **Settings.** Suggested: options (`--drones 3`, `--two`, `--speed 1..5`, `--seed N`), with no start screen; one can come later.
10. **Sound.** Suggested: a turn sounds only for players, and a crash or a win cuts off what is playing, as one queue plays one sound after another.
11. **Chapter 11's "finished when" for stage 10** says only that a small game runs with sound effects. Suggested: also that the window game's rounds are the text version's, and that everything SDL gave is handed back.

**Stage 11: where it stands** (kept up to date during the stage; enough to carry on from).

*What Ted asked for.* GTK, tested with a markdown editor for people who don't remember markdown, `mdedit`. One window: a toolbar, the text, and a preview beside it that follows as you type. The toolbar inserts or wraps the selection: headings 1 to 3, bold, italic, inline code, code block, bullet list, numbered list, quote, link, horizontal rule, table; each button's tooltip shows the markdown it writes. In the text the markdown is styled as you type, its symbols still there and editable. New, open, save, save as, with a question before unsaved work is lost; the title has the file name and a mark when changed; undo and redo; Ctrl+B, Ctrl+I, Ctrl+S, Ctrl+Z. Our own name and icons. It understands headings, paragraphs, bold, italic, inline code, fenced code blocks, bullet and numbered lists two deep, quotes, links, horizontal rules and pipe tables; and math, `$...$` and `$$...$$`, in its own colour and a fixed-width font, in the text and the preview, exactly as written, with nothing inside read as markdown (drawing it as math is for later). Anything else is plain text. Six parts, each committed and then stopped: 1. on paper; 2. the markdown with no window; 3. GTK itself; 4. the editor; 5. the test that the editor does what the library says; 6. the docs.

*Rules from Ted for the whole stage.* One thread, everything in GTK's main loop. GTK memory goes back through GTK's calls, never `heap_free`; at the end JP10's heap has nothing in use. Saving writes a new file beside the old one and renames it over. Only the texts a program uses go into it. What the language lacks is told, with how often, and no syntax is invented; `else if` is still counted (4 in stage 10, 9 in part 2 of this one). The testing rule of chapter 10; nothing is pushed until Ted says. `bits`, `bits.j10`, `later.md` and `surprise.md` are left alone. *At the end Ted wants to see:* the files and their line counts, a screenshot from the Xvfb test, the CPU it takes idle and while typing, what GTK made awkward in JP10, and things to try by hand.

*Part 1 (on paper): done, and Ted answered the questions (Dec 22, 2026): all as suggested, at the end of this section.*

*The order of work from here (Ted, Dec 22, 2026).* The test audit's fixes; then 0 where C takes a callback, alone in its commit and in main before slice 3 of the JP10 translator; then the `jp10 header` fault, the name lookup, and part 2. The language is frozen while the translator is written, in a worktree of its own: 0 for a callback is the only change to it. Both worktrees run tests on this computer, so each uses `JP10_JOBS=4`.

*Questions for the language, while it is frozen* (nothing is added until Ted decides; each is counted where a program needed it):

- `else if`: 23 times (4 in stage 10, 12 in stage 11, 7 in stage 12); 26 with the 3 of a later part. **Decided and built for 2.0** (chapter 4, and `docs/papers/else-if.md`).
- `0` in a list of texts in `data`, for a list that must end in 0: 1 so far, the `args` of the `process` library. It takes a place left for it, `""`, and a line `mov 0, args[n]` in the code.

*For 2.0* (Ted decides; the counts are from stage 12's parts 2 to 4, about 6,500 lines):

- **A system call has a name of its own (Ted, Dec 22, 2026).** The new system call `connect` clashed with a function of mdedit's, the third such clash. With `ask`, system calls get their own names and can never clash with a program's functions.
- **`ask` / `asks`:** 10 places make a system call, and the result of 2 is not checked, both `close`. Part 3 makes none. Part 4: 35 places, and 10 not checked; 45 and 12 in all. Part 5: two fewer, as jpterm uses `run_exec`; 43 and 12.
- **`fit` with a way out that can't happen:** 45 times. **Could the checker accept a `fit` it can prove, such as after `and 0xFF`? (Ted, Dec 23, 2026.)** Each of the 45 was read, for what a proof would need:

  | What it would need | Times | Which |
  | --- | --- | --- |
  | The lines just before it: `and` with a constant, or the remainder of a division by one | 3 | `byte_put`; the digits in `name_it` and `say_number` |
  | Those, and what an `if` before it leaves: `if v > 32767 { mov 32767, v }` | 1 | `from_i64` |
  | Also how large a function's result can be (`u16_at` gives 0 to 65535) | 3 | the sizes in `read_setup` |
  | What callers pass, what `data` or a struct holds, or how a loop runs | 38 | pixels from columns, a request's length, what is left of a second |

  So yes, it could, and it would be sure of 4 of the 45, or 7. The 38 are true by reasoning that no line near them shows. The next item is for those.
- **A way to state that a case cannot happen (Ted, Dec 23, 2026): decided and built, as `trap`, the same in every build (chapter 4, and `docs/papers/trap.md`).** The question as it was: 38 `fit`s in stage 12 need it. Today each has a way out that never runs and does something harmless, such as `je { mov 0, x }`, so a mistake in the reasoning would go on with a wrong value and say nothing. Stated, a normal build would cost no more than now, and `--check` would stop on the line. Open: how it is written; whether it is for `fit` only or for any place; what a normal build does if it happens after all.
- **A `*u8` read as a struct,** which takes two lines and a second name: 19 times.
- **Long `uses` lists:** 2 with more than 10 names, the longest 14, both in the demo; 9 with more than 5; 37 in all. Part 3 passes one struct along instead, and has none with more than 5. Part 4: 22 lists, 4 with more than 10, the longest 14; and one `changes` of 28 names, as what `data` holds goes up through every caller.
- **Many tests of one value** (`switch` in C): 76 in part 3, a line and a block each (single tests, not chains; they stand in 9 functions). Ted asked which a table could replace; each was read:

  | Function | Tests | A table of data | A table of functions | Neither |
  | --- | --- | --- | --- | --- |
  | `csi` | 21 | | 19 | 2 |
  | `colors` | 15 | 11 | | 4 |
  | `move` | 11 | 7 | 4 | |
  | `esc` | 10 | 2 | 7 | 1 |
  | `mode` | 6 | 3 | 3 | |
  | `use_other`, `byte_in` | 5 and 5 | 3 | | 7 |
  | `control`, `put` | 2 and 1 | 1 | 2 | |
  | **All** | **76** | **27** | **35** | **14** |

  *Data:* the block only sets or adds something, so a line of numbers can say it. Tried for 15 of the 27 in a copy (styles 21 to 29; the cursor's A to F, a and e): every check of section 31 passes, and the copy is 2 lines shorter. JP10 can do these today, and trap 12 of `docs/ai-start.md` says to. *Functions:* the block does work of its own. The 35 are 4 tables, by the last letter of `CSI` (`csi` and `move` together, 23), by the letter after `ESC` (7), by the mode's number (3) and by the control character (2). *Neither:* a test inside a block (`c = 'F'` within A or F), or one that asks a second thing too. The search that found the 76 missed tests written another way (`c = BS`, a range, `params[0] = 1`), so this is a sample, not all. Part 4 adds 3, all of the function kind (what happened to the window).

  *What it says about a call through a table:* two places would gain from it, `csi` with `move`, and `esc`; nothing needs it. Most of the 35 blocks are 1 to 6 lines, and as functions each also needs a declaration with its `changes`. A `switch` inside one function, a jump through a table with the blocks where they are, would serve the same 35, and the 14 partly, with no new functions. Ted decides.
- **A function with two results:** 1 in part 3 and 1 in part 4 (what a cell looks like: two colours and a style, left in `data`).
- **A pointer to a struct or a number given as `*u8`** to a system call that fills or reads it: 11 in part 4, `p as *u8` each.

*Part 2, the markdown library: done (Dec 22, 2026).* `markdown.j10` and `mdshow.j10` in `apps/mdedit/`; section 26 of the tests.

- It reads a line at a time, as CommonMark's own description does, then the text of each paragraph, heading and cell once. A megabyte of anything tried takes under 0.1 s: 26 kinds of marks are in the tests.
- **What cmark 0.30.2 has wrong.** In about 3 random documents of 1,000 it pairs `*` and `_` as CommonMark does not, or keeps spaces at the start of a line that goes on. pandoc, which has a reader of its own, sides with mdshow in every one, so where the two differ `mdagree` asks pandoc.
- **What pandoc before 3.10 has otherwise (Dec 22, 2026, found on Ubuntu 24.04, which has 3.1.3).** It lets a `$` before a digit close math, so `$x$5` is math there. commonmark-extensions 0.2.7 ended that, and pandoc 3.10 is the first that needs it. `pandoc-math.txt` has what an older one makes of the two lines this is about; from 3.10 on that is a failure, and any other difference is one in every version.
- **`.lite_project.lua` (Dec 22, 2026).** Lite XL's settings for this folder: `tests/out/` and `tests/errors/` are not indexed, so it lists under a thousand files, not tens of thousands after a full run. `tests/errors/` stays one file for each case (Ted).
- **`jp10 learn` removes its folder in `/tmp` on every way out (Dec 22, 2026).** It stayed when gcc refused the C file.
- **`jp10 build` removes its folder in `/tmp` on every way out (Dec 22, 2026; Ted).** It was kept on purpose when `as`, `ld` or `gcc` failed; the 16 folders found in `/tmp` were all programs `ld` could not link, from the broken copies of the tests. A signal left it too. Now HUP, INT, QUIT, PIPE and TERM stop the tool first, then remove the folder and any half-written program, and end jp10 by that signal; only KILL cannot be caught. `jp10 learn`, `header` and `users` do the same (one function, `own_folder`, makes and removes the folder of all three), and `jp10 header --again` leaves no `FILE.new` when it fails or is stopped. When `as` fails, the message shows the line, two before it, two after it and the JP10 line it came from; for a line of an `asm` block it says which block has the mistake, and otherwise that it is a bug in jp10.
- **Decided while writing:** pictures stay text; a table's top row may be the last line of a longer paragraph, and a row needs no bars, as on GitHub (pandoc takes neither); a line of dashes needs a `|` or a `:`; a `$$` block may stand right under a paragraph; an address holds brackets 32 deep at most; `\|` is a bar in a cell even inside code and math.
- **What the tests found:** an empty item's inside lay after its end; the inside of code whose last mark starts a line ended a line early; `\|` in math in a cell kept its backslash.
- **A gap in `jp10 learn`, found by its test on JP10's own source, not mended:** an array inside a struct handed to a C function, such as `strcmp(x->kind, k)`. gcc turns `x` itself into the array's address, `add 8, x`, or leaves it as it is for the first field; learn writes that without the `as` or the `lea` it needs, so its own check refuses the function, with the reason. Nothing wrong is written. `mdplaces.c` is written so that it does not meet it.
- **What the language lacked, and how often** (nothing was added): `else if` 9 times. Item sizes other than 1, 2, 4 and 8 need the list in a register before `lea list[k], item`: everywhere the library uses its structs.

*Part 3, GTK itself: done (Dec 22, 2026).* `lib/gtk3.j10`, written by `jp10 header` and never by hand; `tests/gtk/gtkshow.j10`, with one of each thing the editor needs (a toolbar with an icon drawn by Cairo, a text box with styles, shortcuts, and callbacks for a signal, a key, a time and for when nothing else is to be done); section 27 of the tests.

- `use gtk3` works like `use sdl2`. `hdrcheck` holds the file against GTK's headers, and `--again` must give the same bytes; with another version of GTK both are skipped, with the command that makes the file again. It is not in the public list.
- `tests/tools/gtksee.c` is loaded in front of GTK. At a signal it writes down the title, each widget's place and tooltip, the text and each stretch of each style; at the end, what the program made and what is gone again. It does nothing by itself, so the program is as idle as without it. `jp10 learn` is given GTK's folders for it (section 24).
- `gtkshow` is 33 KB. With nothing to do it takes under 5 % of a processor (the test's limit; a blinking cursor alone was under one tick of 10 ms in 4 s).
- No `gtk3_extra` was needed.
- **What GTK made awkward in JP10, and how often** (nothing was added): a widget is used as its own kind and as a `*GtkWidget`, a `*GtkContainer` or a `*u8` for `g_signal_connect_data`, so nearly every call has an `as`: 22 in `gtkshow`. A call's result comes in `rax` and is needed after the next call, so each new widget is two lines, the call and a `mov` to a register that is kept: 12 times. Each callback lists `xmm0-xmm15` and all that the functions it calls may change; the lists are long, but jp10 found every mistake in them. `else if`: none.

*Part 4, the editor: done (Dec 22, 2026).* `mdedit` in `apps/mdedit/`, twelve files with the two of part 2; sections 28 (what knows no GTK) and 29 (the window) of the tests.

- **Two libraries more than planned.** `mdlook.j10` says how each byte of the text and of the preview looks, as a mask with a bit for each style, and knows no GTK; `mdstyle.j10` makes the tags. So the window only compares masks, and the looks are tested with no window, against a model in C (`mdlooks`).
- **Only what changed is styled again,** but not by comparing blocks, as planned: `on_insert` and `on_delete` keep how many letters at each end were not touched, and from there inwards the masks are compared. A style can not be left behind, as everything between the two ends is cleared first.
- `on_idle` runs before GTK draws (`G_PRIORITY_HIGH_IDLE`), so a letter is never seen without its style.
- **Contracts that changed:** `undo_join` (typing over what is selected is one step), and places in letters in `mdundo`; `doc_save` does not say that another program wrote the file, `doc_changed` is asked first; `text_buffer` and `text_view` for the window, which takes the `*` in the title from GTK's own "modified-changed".
- After the last `|` of a table row there is no cell, so nine of the buttons do nothing there.
- Letters twice as wide, as in Chinese, count as one in a table's columns, so those do not line up.
- **Processor:** idle, 1 tick of 10 ms in 4 s. Typing 20 letters a second: 1.4 ms for each in a small file, 14 ms in one of 100 KB.
- **What the tests found:** a list in a quote had the bullet of an inner list; spaces at the end of code before a line's end were taken for spaces of the line; the bars in a table's top row did not have its style.
- **Found by the full test alone:** with only `http` of `http://x` selected, the link button took what came after it for part of an address. And 40,000 cases in one check build take minutes, as the heap of that build keeps every piece and looks through them at each free: it gets them in lots of 2,000.
- **Xvfb starts afresh when its last client leaves,** and refuses one that comes just then: 2 of 574 starts of GTK while `xdotool` was asking for windows, 0 of 3,853 with `-noreset`, which every window test now has.
- **GVfs and the session bus.** GTK's file dialog loads GVfs, which complains on standard error when there is no session bus. The test gives it none, and sets `GIO_USE_VFS=local`, so that standard error can be checked whole (Ted: stopped at the source, not filtered).
- **What GTK made awkward in JP10, and how often** (nothing was added): an `as` for a widget that is wanted as another kind, 56 times. **The lists of a function that hands a callback to C:** it has to list all that the callback may read and change, and so does the callback that asks for another one. In `mdtext` `text_new`, `ask`, `on_changed` and `on_cursor` each repeat the ten variables of `on_idle`, most of which they never touch: 4 long lists. jp10 names one missing variable at a time. `else if`: 3 times (`mdtools`, `mdfile`, `mdwindow`), so 16 since stage 10 began.

*Part 5, lists of actions, and typing that does not depend on the file: done (Dec 22, 2026).*

- **What a letter costs.** After each letter the whole text was read, styled in memory and compared, and so was the preview: 1.5 ms a letter in 1 KB, 7 ms in 100 KB and 31 ms in 1 MB (the 14 ms told for part 4 was measured while the tests were running beside it). Now it is 0.8 to 1.3 ms in all three, near the start and near the end.
- **How:** a new library, `mdlive.j10`, which knows no GTK. The text lies in parts, and a part starts at a block that is in no other and has a blank line before it, so markdown reads it as it would by itself. A change reads its part again, with the one before and the one after. When the next part still starts where it did, all behind it is as it was; if not, twice as much is read, and so on. The text, the preview and how each byte of both looks are kept with a gap at the last change, so nothing goes through the whole text. `mdtext` and `mdpreview` no longer ask GTK for the text; the buttons still do, once for each press.
- **What it still depends on:** the block. A list, a quote or a code block is read whole: 4 ms a letter in one list of 100 KB, 23 ms in one of 1 MB. A ``` that is typed and not closed changes how all behind it looks, so all of that is done again.
- **Opening** 1 MB takes 3 s, of which 0.03 s is reading it and working out its looks; the rest is GTK, putting in text and tags.
- **Tests of it.** `mdedits` (in C) changes random texts again and again, does to its own copy only what `mdlive` says to, and holds that against the whole text read afresh, to the byte and the style; and against `mdlooks` through that. And it times a letter in 10 KB and in 1 MB, where one may not cost much more than the other.
- **Lists of actions.** `mdacts` (in C) plays a list on the real window with `xdotool`: keys, clicks on the buttons, cut, copy and paste, also from the preview, undo, saving. After each action the text, the cursor, every style and the preview have to be the model's; at the end the file, byte for byte, and the same file opened afresh. Three lists by hand, and random ones with a seed.
- **Found by the lists:** every save after the first one asked "Another program has changed this file" (`doc_save` looked the file up by a name it had given back; a commit of its own). And what was copied stayed with GTK's clipboard at the end, with the text it came from.
- **Clearing the clipboard is not harmless.** `gtk_clipboard_clear` empties it also when another program has copied last, so it is done only when the window that has it is no foreign one. A test with two editors holds that.
- **Processor and memory:** the test lets a letter in 0.9 MB take 10 ms at most, as other tests run beside it. 20 files of 228 KB, one after another, take 3 MB more than two.
- **`gtksee` could end the program it looks at:** it took its signal only once the main loop ran, and a file of 0.9 MB is still being read when the window is there. It takes it from the start now.
- **`xdotool type` loses a new line** at the start or the end of what it types: `mdacts` presses Return instead.
- **What GTK made awkward** (nothing was added): an answer that is not what its name says, once (`gdk_selection_owner_get` also gives the windows of other programs). `else if`: none, so still 16.

*Part 6, the docs: done (Dec 22, 2026), and stage 11 with it.* `docs/gtk.md` is new, the GTK chapter: a whole small program (`words`), signals and callbacks, casts, GTK's memory, styles, shortcuts, dialogs, drawing, testing, what is awkward, and mdedit with the markdown it knows. The README has "Since 1.2, not released yet"; the reference and the cheat sheet point to the chapter.

- Section 18 also looks for pieces in `apps/mdedit` and `gtkshow`, and runs a docs program that uses gtk3 with a script of its own: `tests/gtk/words.sh` types in `words`, clicks its button and reads its label, on an X display of its own, after trying it with no display. Two broken copies by hand, one that counts letters and one that misspells "clicked", were both noticed.
- `doccheck` read at most 64 examples and left out the rest without a word. It takes 128 now, and stops when there are more.
- **A new widget needs one line, not two:** `mov gtk_label_new("x"), w` with `w` in a register the call keeps. `gtkshow` writes it as two; mdedit and `words` as one.
- **Processor, at the end:** idle, 1 tick of 10 ms in 10 s; 20 letters a second in a small file, 1 ms for each.

*After stage 11: the text and the preview scroll together (Ted, Dec 22, 2026).* Scroll one, with the wheel, the bar or the keys, and the other goes along.

- **Level by blocks, not by share.** `live_pair` in `mdlive` says which stretch of the text is which of the preview, from one block or table row to the next, for a letter of either. Inside a stretch it is by proportion.
- **At which height they are level:** at the top of the window when the leader is at its start, at the bottom at its end, and in between in proportion. So both ends meet, with no jump on the way.
- **`mdscroll.j10`, new,** does it for both ways, from `on_idle`, before the window is drawn. It takes the place of `preview_follow`: writing makes the text lead, and what the cursor is in is still brought into view when it is not.
- **GTK scrolls by itself too,** when lines turn out taller than it took them for, or are gone. That must not lead, or the preview would pull the text away under the one who writes: a scroll counts as someone's when GTK is dealing with an event, or when the text is as tall as it was.
- **Tests:** `mdedits` holds `live_pair` against the whole text read afresh; `x11.sh` turns the wheel over both, writes, and measures where a link is on both sides. Two broken copies were not caught at first, as a key that scrolls makes the text lead anyway; the tests now also write where nothing scrolls.

*A page for AI agents (Ted, Dec 22, 2026).* `docs/ai-start.md`: what goes wrong when JP10 is written from habit, a wrong and a right example for each. `AGENTS.md` and `CLAUDE.md` point at it, and hold Ted's standing rules. The docs test (section 18) builds every right example, and sees each wrong one, a program in `docs/examples/wrong/`, go wrong as its first line says. Whoever trips on something new adds it there in the same session.

*Measured for part 1* (GTK 3.24.52, small programs outside the project):

- `jp10 header gtk3 gtk/gtk.h gtk+-3.0` takes 13 s and gives 10,935 functions, 6,510 constants, 564 structs and 364 texts, with GLib, Pango and Cairo in it: 31,996 lines, 2.3 MB (0.25 MB compressed), of which 9,160 lines are the list of what was left out. `hdrcheck` finds 0 differences, in 14 s; `make test` does not run it on GTK yet.
- **A fault in `jp10 header`: no text can be given to GTK.** GTK writes `gchar`, a typedef of `char`, and `const gchar *` comes out as `reads *i8`, where chapter 9 says `reads *u8`. `gtk_label_new("hi")` is refused, and `as` cannot follow a string. 1,351 lines have it. The cause: `__builtin_classify_type` never answers "char", so `K_CHAR` is never met. GTK's headers have no pointer to a true `gint8`.
- **Any program with `use gtk3` takes 1.4 to 2 s to check,** even an empty one, against 0.02 s with sdl2: half of it is `find_global`, which goes through the list of names one by one. The editor plugin asks `jp10 regs` after each change, so this would be felt.
- With the texts put right by hand in a copy, a JP10 program opened a window under Xvfb with a toolbar, a text box, four kinds of callback, a tag with a decimal after `...`, real keys and a real click, and ended up at 19 KB. No window manager was needed.
- An idle window with a blinking cursor used less than one tick (10 ms) of CPU in 4 s.
- **Styling everything again at each key is too slow.** 1,000 lines (62 KB): 5 ms for the tags and 51 ms for GTK's work after them; 10,000 lines: 56 and 430 ms. One line again: 0.02 and 0.1 ms at any size. So only what changed may be styled again.
- The 0 that ends GTK's `...` lists is a whole 8 bytes when it goes on the stack, as C needs.
- cmark 0.30.2 is here. It has no tables and no math. pandoc 3.11 is here too, and reads both.

*Where Ted's prompt and this file disagree.*

1. Chapter 11 said stage 11 is finished when "a window with a menu, a text box and a drawing area works", with Cairo drawing. The prompt has a toolbar, and no menu and no drawing area (question 5; chapter 11 now says what was agreed).
2. The prompt wants cmark's HTML to match for the whole subset; cmark knows no tables and no math, and reads `$a*b*c$` as emphasis (question 9).
3. Both speak of a hand-written library for macros such as `g_signal_connect`. JP10 cannot write that one: `callback` is a type only for a `c` line's argument, so no JP10 function can be handed a callback to pass on (questions 1 and 2).

*Unclear, missing or contradicting in this file* (chapters 5 and 9 are now put right).

- Chapter 9 said "the description file points them at the function underneath", but a `c` line has no way to name another function: its name is C's.
- Nothing says whether 0 may go where C takes a callback. It may not today: "takes a callback, but the argument is not a function". 190 functions in GTK take a function that hands data back, which C programs nearly always leave as NULL. (A struct's field is a `*u8`, so SDL's `mov 0, wanted.callback_` works.)
- Chapter 5 said "A library's own private variables are not listed either". That is so for its callers; its own functions must list them, and jp10 holds them to it.
- Chapter 2 says a kept callback is not covered. What it does not say is that a function cannot even list such a change honestly: `dirty is in the changes of g, but g never changes it` is a warning (question 3).

*How callbacks work with the contracts.*

- **What jp10 checks.** A callback's arguments are in C's registers, and it may not change `rbx`, `rbp` or `r12`-`r15` unless `preserve` puts them back. Every variable it touches is in its own `uses` and `changes`. The function that hands it to C lists all of that too, as if it called it.
- **What jp10 cannot check.** GTK keeps the function. It runs later from `gtk_main`, from `gtk_dialog_run`, or in the middle of a call of ours: `gtk_text_buffer_insert` sends "changed" before it comes back. The function making that call does not list what the callback changes.
- **How the editor lives with it.** Each callback is in the library that holds the data it changes, and that data is private, so no caller's list is wrong. The ones GTK may run in the middle of our own calls ("changed", "insert-text", "delete-range") only note what happened and ask for the real work with `g_idle_add`, once until it is done; that work runs from the main loop, never inside another function. A comment at each such call names the callback it sets off.
- **How a callback reaches the program's data.** Through named variables, in `data` and `buffers`, as any function does. A library cannot see the program's names, so the data is in libraries and the program is only `start`. The pointer GTK hands to a callback is used for a small number only: which toolbar button it was.

*GTK's memory.* A text from `gtk_text_buffer_get_text` or a file chooser goes back with `g_free`, a `GError` with `g_error_free`, a pixbuf or a surface with `g_object_unref` or `cairo_surface_destroy`, a dialog with `gtk_widget_destroy`; widgets go with their window. What the editor keeps (blocks, spans, undo) is copied into JP10's heap, and `start` checks `heap_in_use` at the end.

*What goes where in GTK.* `gtk3.j10` holds everything the tool can write: 10,935 functions, the constants (`GDK_KEY_b`, `GTK_RESPONSE_ACCEPT`), and the structs whose fields C shows, `GtkTextIter` among them. What it cannot write, and what the editor does about it:

| C has | The editor |
| --- | --- |
| `g_signal_connect`, a macro | Calls the function under it, `g_signal_connect_data`, with two more zeros |
| `GTK_WINDOW(w)` and the other casts | `w as *GtkWindow`: the bits as they are, without GTK's check while running |
| `GTK_TYPE_...`, known only when running | Calls `gtk_..._get_type()`; not needed so far |
| `GdkEventKey`, closed because of a bitfield | `gdk_event_get_keyval` and `gdk_event_get_state`; most keys go through an accelerator group and need neither |
| `PANGO_SCALE_X_LARGE` and other decimals, `GTK_STOCK_...` | Numbers of our own; our own icons |

*The files.*

| File | What it does |
| --- | --- |
| `lib/gtk3.j10` (new) | Written by `jp10 header`, never by hand |
| `src/header.c` | A pointer to a typedef of `char` is a text, `*u8` |
| `src/check.c` | Names found through a table instead of one by one; 0 for a callback |
| `src/main.c` | `gtk3` joins the libraries that come with JP10; "comes in stage 11" goes |
| `lib/syscalls.j10`, `lib/files.j10` | `rename`, `fsync`, `fchmod`, `readlink`, and `file_replace` over them (question 7) |
| `apps/mdedit/markdown.j10` (new) | Reads markdown: the blocks and the spans |
| `apps/mdedit/mdshow.j10` (new) | Program: what was found, as text, or as HTML (`--html`) for the comparison |
| `apps/mdedit/mdtools.j10` (new) | What each toolbar button writes, as a change to a text |
| `apps/mdedit/mdundo.j10` (new) | The list of changes, back and forward |
| `apps/mdedit/mdfile.j10` (new) | The file: opened, checked, saved |
| `apps/mdedit/mdlook.j10` (new, part 4) | How each letter of the text and the preview looks; no GTK |
| `apps/mdedit/mdstyle.j10` (new, part 4) | The styles as GTK's tags |
| `apps/mdedit/mdtext.j10` (new) | The text box, its styles and its callbacks |
| `apps/mdedit/mdpreview.j10` (new) | The preview |
| `apps/mdedit/mdscroll.j10` (new, after part 6) | The two scroll together |
| `apps/mdedit/mdicons.j10` (new) | The toolbar's icons, drawn with Cairo |
| `apps/mdedit/mdwindow.j10` (new) | The window, toolbar, shortcuts, title and dialogs |
| `apps/mdedit/mdedit.j10` (new) | Program: `start` |
| `tests/gtk/gtkshow.j10`, `tests/gtk/x11.sh` (new) | Part 3's small program, and its Xvfb |
| `tests/mdedit/` (new) | Hand-made documents, lists of actions, the Xvfb script, broken copies |
| `tests/tools/mdagree.c`, `mdref.c`, `mdplaces.c` (new) | Random documents from a seed: against cmark; against the referee for tables and math; and where each block and span lies |
| `tests/tools/gtksee.c` (new) | Loaded in front of GTK: writes down every text box's text and styles, the title, and where each button is |
| `tests/run_tests.sh`, `Makefile`, `.gitignore` | Section 26, the new tools |
| `docs/gtk.md` (new), `docs/reference.md`, `README.md` | The GTK chapter, the editor and the markdown rules |

The first five libraries, `markdown` to `mdfile`, know no GTK, so most of the editor is tested with no window.

*The parts and their contracts.* `ALL` stands for `rax, rcx, rdx, rsi, rdi, r8-r11`, and `ALL + xmm` adds `xmm0-xmm15`, which every C call destroys; a function with a result leaves `rax` out. Private variables are not shown. Positions are bytes from the start of the text.

```
library markdown
const   MD_PARAGRAPH  MD_HEADING  MD_CODE  MD_LIST  MD_ITEM  MD_QUOTE  MD_RULE  MD_TABLE  MD_ROW  MD_CELL  MD_MATH
        MD_BOLD  MD_ITALIC  MD_CODE_SPAN  MD_LINK  MD_MATH_SPAN  MD_ESCAPE
        MD_LOOSE  MD_LEFT  MD_RIGHT  MD_CENTER           # flags of a list, and of a cell
struct  Block { kind: i32, depth: i32, from: i64, upto: i64, inner: i64, inner_upto: i64,
                info: i64, info_upto: i64,               # the words after ```
                number: i64, flags: i64,
                parent: i64, after: i64,                 # the block it is in; the first one not inside it
                piece: i64, pieces: i64 }                # a leaf's text, line by line
        Span  { kind: i32, block: i64, from: i64, upto: i64, inner: i64, inner_upto: i64, to: i64, to_upto: i64 }
        Piece { from: i64, upto: i64, at: i64 }          # at: where it starts in the leaf's text
        Markdown { blocks: *Block, nblocks: i64, spans: *Span, nspans: i64, pieces: *Piece, npieces: i64, room for all three }
functions
    md_read(rdi out: *Markdown, rsi src: reads *u8, rdx n: i64)    # its lists come from the heap
        returns rax status: i64                          # 0, -12, or -22 for n below 0
        changes ALL, xmm0-xmm2
    md_free(rdi out: *Markdown)                          # safe to call twice
        changes ALL

library mdtools
struct  Edit { at: i64, remove: i64, add: StrBuf, select: i64, select_upto: i64 }
functions
    tool_edit(rdi tool: i64, rsi text: reads *u8, rdx n: i64, rcx from: i64, r8 upto: i64, r9 out: *Edit)
        returns rax status: i64                          # 0, -12, or -22: no such tool
        changes ALL
    tool_tip(rdi tool: i64)  returns rax tip: reads *u8  # the markdown it writes

library mdundo
functions
    undo_note(rdi at: i64, rsi bytes: reads *u8, rdx n: i64, rcx added: i32)   # one change, copied
        returns rax status: i64
        changes ALL
    undo_group(rdi open: i32)                            # what lies between is one step
    undo_back(rdi out: *Change)   returns rax more: i64  # the next change to take back; 0: none left
    undo_forward(rdi out: *Change)  returns rax more: i64
    undo_saved()   undo_changed() returns rax yes: i64   # different from the saved text?
    undo_free()

library mdfile
functions
    doc_open(rdi path: reads *u8, rsi out: **u8, rdx size: *i64)
        returns rax status: i64                          # 0, -errno, or DOC_NOT_TEXT
        changes ALL
    doc_save(rdi path: reads *u8, rsi p: reads *u8, rdx n: i64)
        returns rax status: i64                          # 0, -errno, or FILE_CHANGED: another program wrote it
        changes ALL
    doc_name()  returns rax name: reads *u8

library mdtext
functions
    callback on_insert(rdi b: *GtkTextBuffer, rsi at: *GtkTextIter, rdx s: reads *u8, rcx n: i32, r8 data: *u8)
    callback on_delete(rdi b: *GtkTextBuffer, rsi from: *GtkTextIter, rdx upto: *GtkTextIter, rcx data: *u8)
    callback on_changed(rdi b: *GtkTextBuffer, rsi data: *u8)              # asks for on_idle, once
    callback on_idle(rdi data: *u8)  returns rax more: i32                 # reads, styles, shows; 0: not again
    text_new()                 returns rax w: *GtkWidget
    text_set(rdi p: reads *u8, rsi n: i64)                                 # another file; undo starts empty
    text_get(rdi n: *i64)      returns rax p: *u8                          # g_free it
    text_tool(rdi tool: i64)   text_undo()   text_redo()   text_close()
        (each: changes ALL + xmm)

library mdpreview
functions
    preview_new()              returns rax w: *GtkWidget
    preview_show(rdi m: reads *Markdown, rsi text: reads *u8, rdx first: i64, rcx last: i64, r8 cursor: i64)
    preview_close()
        (each: changes ALL + xmm)

library mdicons
functions
    icon_new(rdi tool: i64)    returns rax w: *GtkWidget                   # changes ALL + xmm

library mdwindow
functions
    callback on_tool(rdi w: *GtkWidget, rsi tool: *u8)
    callback on_key(rdi g: *GtkAccelGroup, rsi w: *u8, rdx key: u32, rcx mods: u32, r8 data: *u8)  returns rax done: i32
    callback on_close(rdi w: *GtkWidget, rsi e: *GdkEvent, rdx data: *u8)  returns rax stay: i32
    window_open(rdi path: reads *u8)  returns rax status: i64              # 0, or -1: no display
    window_close()
        (each: changes ALL + xmm)
```

`start` reads the one argument, a file to open, then `window_open`, `gtk_main`, `window_close`, and only then checks `heap_in_use`, prints and exits.

*One change in the text.* GTK runs `on_insert` or `on_delete`, which give the change to `mdundo`, then `on_changed`, which asks for `on_idle`. When the keys are dealt with, `on_idle` reads the whole text with `md_read`, compares the blocks with the last ones from both ends, styles again only the blocks between, and gives the same range to the preview. So ten keys at once are one piece of work. GTK counts characters and the library bytes, and GTK ends lines at some characters that markdown does not, so places go to GTK as characters from the start, never as lines.

*The markdown rules.* CommonMark's, for what is on the list; anything else stays as the text it is.

- Headings are 1 to 6 `#` and a space. A paragraph runs until a blank line or the start of another block.
- Bold and italic with `*` and with `_`, one inside the other, by CommonMark's rules for which marks open and close. Inline code with any number of backticks. A backslash before a mark makes it plain.
- Code blocks between lines of three or more backticks or `~`; one that is never closed runs to the end.
- Lists with `-`, `*`, `+`, `1.` and `1)`, two deep; a third level is text in the second. An item may hold paragraphs, a code block and the second list. Quotes hold everything but another quote.
- Links are `[text](address)`. Rules are three or more `-`, `*` or `_`. **`---` right under a paragraph is plain text, not a rule,** as other programs read it as a heading; the toolbar puts a blank line first.
- A table is a row, a line of dashes with optional `:`, and more rows, as on GitHub. `\|` is a bar inside a cell.
- Math: `$` opens before a character that is not a space, and closes after one that is not a space and not before a digit, so "$5 and $10" is text. `$$` runs to the next `$$`, over several lines, but not past a blank line; without its end it is text. Math and code go before everything else inside a paragraph. **Code wins (Ted, Dec 22, 2026): a `$` inside backticks never opens or closes math,** nor does a `$$` line inside code that began in a line before; pandoc lets a `$` pair with one inside code, and `tests/mdedit/pandoc-math.txt` lists where that shows. `\$` is a dollar.
- Plain text: HTML, `&amp;`, pictures, links by reference or in `<...>`, titles in links, headings underlined with `=`, code by four spaces, footnotes.

*How each part is tested with no one watching.*

- **Part 2.** Hand-made documents with the answer beside them, one for each rule. Random documents with a fixed seed: those with no table and no math (`mdagree`), `mdshow --html` against cmark, byte for byte; those with them, against `mdref`, in C with rules of its own. Random bytes, cut-off documents and very long lines: no crash, every block and span inside the text and inside its parent, in the normal, junk and `--check` builds. `heap_in_use` 0. 1 MB of any document in a time that grows with its size, `*` and `[` a hundred thousand times included.
- **Part 3.** `hdrcheck` on `lib/gtk3.j10`; `gtkshow` in an Xvfb of its own, with real keys and clicks, in the three builds; with no display, one line and status 1. The test's programs get a home folder of their own and no session bus, so Ted's settings and recent files are never touched.
- **Part 4.** `mdtools`, `mdundo` and `mdfile` by themselves: every tool on every kind of selection; 100,000 random changes, undone to the start and redone to the end, against a model in C; saving with a full disk, a folder that cannot be written, a link, a read-only file, and a process killed in the middle: the old file or the new one is there whole, always.
- **Part 5.** Lists of actions, typed and clicked with `xdotool` at the places `gtksee` gives, hand-made and random with a seed. Then the text is the one the same actions give in a model with no GTK; the styles in the text box are the ones `mdshow` gives for that text, at every character; so is the preview; and the saved file is the text, byte for byte. Afterwards the same text is opened fresh and must look the same, which finds a style left behind. The CPU idle and while typing, with a wide limit, and memory after 1 and after 20 files.
- **Broken copies:** a style left on text no longer bold, a place counted in bytes given as characters, math read as markdown, an undo one change short, a save written over the old file, `g_free` left out, a callback that keeps no `rbx`.

*The questions, each with the answer suggested. Ted took every one as suggested (Dec 22, 2026), with these notes:*

- 1: yes, and it is the only change to the language during the freeze. As small as possible: 0 only, nothing else in a callback's place. Its own commit, with tests, and a note under "Notes for version 1.3" (not in `tests/public.list`, which holds `lib/` only).
- 2 and 3: no, as suggested.
- 6: yes, `lib/gtk3.j10` is kept the same way as `lib/sdl2.j10`. The `gchar` fault and the slow lookup are faults of the tool, each fixed in a commit of its own.
- 16: the name is `mdedit`, in `apps/mdedit/`.


1. LANGUAGE. **0 where C takes a callback.** `g_signal_connect` is `g_signal_connect_data` with 0 for one of its two functions, and jp10 refuses that. Suggested: yes, 0 may go to a `c` line's `callback` argument and means none, as with a pointer. It was an error before, so nothing written changes. Without it, each such call needs a callback of ours that does nothing.
2. LANGUAGE. **A JP10 function that takes a callback,** or a `c` line that names another function than its own, so that `g_signal_connect` could be written by hand. Suggested: neither. With question 1 the call is one line; I count how often it hurts. Chapter 9's sentence about pointing a macro at a function is then changed to say: call the function under it.
3. LANGUAGE. **What a kept callback changes during our own calls.** Suggested: no new rule. Private data in the callback's library, as above, keeps every list true for its callers, and chapter 2 and the docs say how. The other way would be to let a function that calls C list a variable some callback changes, without the warning.
4. **The hand-written library.** I have found nothing yet that must go in one, once question 1 is a yes: all that is left is a few decimal constants. Suggested: `gtk3_extra.j10` only if part 3 finds something for it, as `sdl2_extra` ended up empty.
5. **Chapter 11's "finished when".** Suggested: "the markdown editor works, its styles, preview and saved file are what the markdown library says, and everything GTK gave is handed back". No menu. Cairo is used for the icons, so drawing is tested.
6. **`lib/gtk3.j10` in the project.** Suggested: yes, as for SDL: 2.3 MB, held by `hdrcheck`, not in the public list. And first the slow lookup is fixed, in a commit of its own, as is the `gchar` fault.
7. **Saving.** Suggested: a new function in `files`, `file_replace(path, p, n)`, for any program: a new file in the same folder, written, `fsync`, given the old one's permissions, renamed over it. A link is followed, so it stays a link. A file you may not write is refused, though a rename would work. A file with two names (a hard link) loses the tie: said in the docs. The four new system calls are new names, which can clash with a program's own function: in the notes for the version.
8. **A file another program changed since it was opened.** The prompt does not say. Suggested: ask before saving over it.
9. **The reference.** Suggested: cmark for everything it knows; `mdref`, in C, for tables and math; and pandoc on the hand-made tables and math as a third opinion, skipped where it is not installed.
10. **Math.** Suggested: the rules above, the dollars shown in the preview too ("exactly as written"), and no toolbar button, as none is asked for.
11. **More than the list, because people type it.** Suggested: headings 4 to 6, `_` for bold and italic, and the backslash; else a document from elsewhere looks wrong, and nobody could write a plain `*`.
12. **Pressing a button again.** Suggested: it takes the mark off; another heading replaces the first. With nothing selected, bold writes `**text**` with "text" selected, so typing replaces it.
13. **The preview.** Suggested: a second text box that cannot be edited, which scrolls to the block the cursor is in. Tables in a fixed-width font with their columns lined up. A link shows its address as a tooltip and does not open a browser.
14. **What it opens.** Suggested: UTF-8 text only, up to 64 MB; anything else is refused with a message and not touched. Line ends and a missing last newline are saved as they were.
15. **More shortcuts.** Suggested: Ctrl+N, Ctrl+O, Ctrl+Shift+S, Ctrl+Q, Ctrl+K for a link, and Ctrl+Shift+Z and Ctrl+Y for redo.
16. **Where it lives.** Suggested: `apps/mdedit/`, beside `games/`. Its libraries start with `md`, so another name would change one file and one text.

**Stage 12: where it stands** (kept up to date during the stage; enough to carry on from).

*What Ted asked for (Dec 22, 2026).* A terminal window written in JP10, `jpterm`, talking to the X server over its socket with system calls only: no Xlib, no XCB, no GTK, no C library. It runs a shell, shows what programs write, and sends them the keys. If the window side works, it becomes the start of a small JP10 window library for simple programs; rich programs like mdedit stay on GTK. *The finish line:* bash runs in it; the JP10 `term` programs (`tests/menu.j10` and friends) work in it; less and vi are usable in it; `cat` of a large file is quick; idle, it uses almost no processor.

*Rules from Ted for the whole stage.* The language is frozen: nothing is added to it. Anything awkward goes in each part's report with a count. Each report also counts the system calls the code makes, and how many of their results are not checked: evidence for the 2.0 round (`ask` / `asks`). The X11 code starts as a library beside the program, not in `lib/`; it moves there only when Ted decides it has proved itself. Window tests only in an Xvfb of their own. Stop after each part and report. *Not in this stage,* each on the later list: register lights and a memory view in the window, the clipboard, scrollback search, Unicode beyond what the font has, input methods, Wayland.

*Part 1 (on paper): done, and Ted answered the questions.* The rest of this section is it. It has no code, so no system calls to count.

*Part 2 (the window library and its demo): done.* In `apps/jpterm/`: `xconn` (the connection), `xkeys` and `xsyms` (from a key to bytes), `jpfont` and `jpglyphs` (the font), `xwin` (the window; what a program uses) and `xdemo`. The tests are section 30 and `tests/jpterm/`.

- *How it is checked:* `fontpaint` draws the same scene itself from X's font files, and every pixel is compared (24 and 16 bits, two screens). Every key of nine layouts is compared with Xlib, and 382 presses of the other keys with what xterm sent (`keys.xterm`, made by `record-keys.sh`). `xfake` is a server that refuses, says nothing, sends other bytes, or goes away after N bytes; and Xvfb is killed while the demo draws. Eleven broken copies.
- *Found by comparing:* Ctrl+C under a Russian layout has to come from the other layout; Caps Lock changes Czech's letters on the number row; Shift does nothing to the number pad with today's layouts.
- *Known limits:* with two layouts, the server's old table (GetKeyboardMapping) does not say whose the AltGr characters are when only one layout has them, so the other layout gets them too. The XKEYBOARD extension would say. Dead keys and Compose give nothing (no input methods, as planned). A time limit counts from the last thing that came or went, as JP10 has no clock call. A server that takes or answers nothing for ten seconds counts as gone, also once the window is open: another program that holds the server that long would end a terminal, so part 4 should wait longer there.
- *Awkward in JP10:* `else if` 6 more, 22 in all. New: `fit` with an empty way out, where the value always fits, 25 times. A `*u8` read as a struct takes two lines and a second name, 18 times. `uses` lists: 37, of which 9 have more than 5 names and 2 more than 10 (the longest 14); mostly the library's own tables passed up through every caller. (The first report said 38 long ones: that was every list.)
- *Found on the way:* mdedit had a function named `connect`, which is `attach` now. `jp10 learn` left two kinds of function to its own check to refuse; mended after this part (notes for the next version).
- *System calls:* 10 places, all in `xconn`: `uname`, `socket`, `connect`, `poll`, `sendto`, `read`, `fcntl` twice, `close` twice. **Not checked: 2**, both `close`. (`exit` is not counted: it does not come back.)
- *For the notes of the version after 1.3:* four new system call names, `socket`, `connect`, `sendto` and `uname`.

*Part 3 (the screen model): done (Dec 23, 2026).* `apps/jpterm/jpscreen.j10`, which knows no window, and `jpwide.j10`, made from glibc's table by `font/widths.sh`. The tests are section 31.

- *First, the recordings.* `tests/jpterm/record-programs.sh` runs bash, less and vi with a home folder made for it and removed after, no other variables, no startup files or history, and no network (Ted's limits). All they sent was in the list in 5, or is dropped as planned. vi sends `CSI > 4;2 m` and `CSI ? 4 m`, which must not be taken for styles.
- *How it is checked:* `screenagree` gives the same bytes to tmux 3.8 and compares every character, colour and style, the cursor, the modes, the title and the answers: 217 sequences by hand, the recordings stopped at 144 places, and 4,000 random sequences in each of the three builds. A random one that goes wrong is made shorter by itself. The 217 are also compared with what xterm 414 showed (`record-screens.sh`; no colours there). The bytes in pieces of 1, 2, 3 and 7 give the same screen; each row that changes is marked; 90 changes of size while bytes come; every character's width; twelve broken copies.
- *Where tmux and xterm differ, it does as xterm,* since TERM says xterm. `screens.differ` has the 64 cases where one of the two is not followed, each with its reason: 52 tmux, 11 xterm, 1 both. The commonest: after a full row tmux's cursor stands one past the last column. tmux also moves lines outside the rows that scroll, and leaves half a wide character. One is a fault in xterm 414: on a row that has scrolled it does not insert or delete characters.
- *Other than the plan:* the three programs that only the tests use are in `tests/jpterm/`. `CSI ? 1049 l` puts the cursor back even outside the other screen, as xterm does. More than 32 numbers in a sequence are passed over.
- *Speed:* 10 MB of text goes through the model in 0.02 to 0.04 seconds, without a window.
- *tmux before 3.8* (Ubuntu 24.04 has 3.4) does other things in other ways, so there the tmux checks are skipped by name, and those against xterm's record run.
- *Awkward in JP10:* `else if` 1 more, 23 in all. New: 76 tests of one letter or number (`if c = 'K' { ... }`), where C has `switch`. `fit` with an empty way out 3 more, 28. `*u8` read as a struct 1 more, 19; a cell read as two `u64` to copy it, 8. A function that needs two results, 1: the second goes in the struct. A call's result that a way out does not need has to be read all the same, or the call moved: 3 times. No long `uses` list (9, at most 5 names), as the screen is one struct whose pointer goes along in `rbx`.
- *System calls:* **none** in the library; memory comes from `heap`. The test program has 1, `read`, and its result is checked.

*Part 4 (the terminal): done (Dec 23, 2026).* `apps/jpterm/jppty.j10`, a program in a terminal of its own, and `jpterm.j10`, the loop, the colours and the drawing. The tests are section 32 and `tests/jpterm/term.sh`.

- *How it waits:* one `poll` for the X socket, the pseudo-terminal and `signalfd4`'s file (Ted), with no handler: SIGCHLD when the shell ends, SIGTERM and SIGHUP. So the window closes when the shell ends, also while a program it started still has the terminal open, where reading would never give `EIO`. The program starts with no signal held back or ignored. Started by `nohup`, a HUP is nothing to jpterm.
- *How it ends:* with the program's status, or 128 and the signal that ended it; 0 for the close button; 143 and 129 for TERM and HUP; 1 with a line when the X server goes or the program cannot be run. The kernel gives what runs there HUP; one that takes no notice is left after a second.
- *What it draws:* only rows that changed and those the cursor left and came to, 60 times a second at most, and never while the last picture still waits to go out. With nothing to do it does not wake.
- *How it is checked:* `termscene`, in C, makes the scene from the model's dump with xterm's 256 colours worked out by itself, and `fontpaint` compares every pixel: recordings, random streams, styles, wide characters, both cursors, four sizes. `xfake log` writes down what goes to the server, and `xfake freeze` takes nothing for a while. Signals, files, environment, memory and what is left are looked at from outside. Eighteen broken copies; four were not caught at first, and those tests were made to look closer.
- *Changed in part 2's library:* `x_patience`. Once the window is open the server may take as long as it likes: before, one that took nothing for ten seconds counted as gone.
- *Other than the plan:* an italic is drawn underlined, as planned, and a dim one half way to its background. What `process` does to find a program in PATH was private there, so `jppty` had it again (about 90 lines); since then it is `run_exec` there, and jpterm uses it (Ted).
- *Awkward in JP10:* `else if` none, 23 in all. The other counts are in "For 2.0".
- *System calls:* 35 places, 32 in `jppty` and 3 in `jpterm`. **Not checked: 10:** `close` 3, `rt_sigprocmask` 2, and `clock_gettime`, `rt_sigaction`, `setsid`, `poll` and `write` 1 each. Only the `write` could matter: it tells why a program did not start, and were it lost, jpterm would end with 127 and no words.

*Part 5 (real programs, and measured): done (Dec 23, 2026).* `tests/jpterm/real.sh`, with a file of keys for each program in `tests/jpterm/sessions/`; in section 32.

- *How it is checked:* the same keys go to the program twice: from `ptyrun`, which has a terminal and no window, and as real key presses in jpterm's window. At each place where nothing more comes, the window has to show what the screen model makes of all the program sent `ptyrun` up to there, every pixel; and at the end both have the same status. bash: 26 places (editing, history, completion, `Ctrl+R`, jobs with `Ctrl+Z` and `fg`, `Ctrl+C` in `yes`, colours, two other sizes). less: 20 (pages, searching, long lines, help, two sizes). vi: 26 (typing, undo, two windows, colours, two sizes, saving, a command). `menu`, and `keys` and `fail`, with `lib/term`: 9 and 2. In the three builds.
- *Also:* 10 MB at once, with limits; and the window closed while `yes`, a pipe, `menu`, `cat`, vi or less runs in bash: nothing is left. Three more broken copies, 21 in all.
- *Found:* no fault in jpterm. bash takes a terminal that is not its own by itself, so a broken copy that does not give it one is not seen with bash; the check of what a program hears when the window closes sees it.
- *Ted's limits for the recordings hold here too:* a home folder made for it, no variables but a few, no startup files or history, and no network where `unshare` may take it away.
- *Measured beside xterm* (`bench/jpterm/RESULTS.md`): 10 MB of text in 78 ms (xterm 305), of colours in 95 ms (5,256), 304 KB of memory (6,876 of its own), and in a minute of nothing not awake once (nor is xterm). The targets were a second, 10 MB, and nothing. After part 7 (the clipboard) measured again: the same speed, 20 KB more memory, 23.6 KB more program, and still not awake.
- *Awkward in JP10:* nothing new, as no JP10 was written but a move: `jppty`'s own search of PATH is gone (107 lines), and `run_exec` in `process` does it.
- *System calls:* none new. `jppty` has two places less, both `execve`, both checked. So the stage has 43 places, and 12 not checked.

*Part 6 (the docs): done (Dec 23, 2026), and stage 12 with it.* `docs/jpterm.md` is new: when to take SDL, GTK or this; how to use `jpterm`, and what it does not do; a whole small program with the window library (`typed`); the library's calls; how the parts fit together; how it is tested.

- *How it is checked:* `tests/jpterm/typed.sh` runs the page's program without a display, types in its window, makes it larger and compares every pixel (section 18).
- *Found on the way:* the tests took the new program for one that "only shows a form", and passed without building it, as its constants stand in a column (`PAPER  =`). `doccheck` reads that now, and a new check fails when a program in `docs/examples/run.txt` was not found in `docs/`. A new trap is on `docs/ai-start.md`: a text cannot be moved into a register.
- *Awkward in JP10:* in `typed`, about 140 lines: one `fit` with a way out that cannot happen, and two long `uses` lists (11 names), for the font's tables. *System calls:* none of its own.
- *Decided (Ted, Dec 23, 2026):* the window library stays in `apps/jpterm/` until a second program uses it ("Later, if needed", chapter 11).
- *Still open:* section 32 has not run with Ubuntu's older tools yet.

*Part 7 (the clipboard): on paper first (Dec 23, 2026). Ted: all seven answers as suggested. What was done is after the questions.*

*What was tried here first* (xterm 414, xclip 0.13, xsel 1.2.1, in an Xvfb):

- xterm asks for UTF8_STRING, then TEXT, COMPOUND_TEXT and STRING, with the time of the click. It turns `\n` into `\r` and `\r\n` into two `\r`, keeps tabs, and writes ESC, 3, 4, backspace and 127 as spaces, but lets 1, 2 and U+009B through.
- A selection in xterm takes a wrapped line as one line, ends other lines with `\n`, keeps spaces that were written at the end of a line, and takes a wide character whole from either half. It is still handed out after its text on the screen is overwritten. When xterm is killed, the server says that nobody has it.
- xterm does nothing special with Ctrl+Shift+C and V (it sends 3 and 22), and Shift+Insert pastes PRIMARY.
- 1 MB comes from xclip as INCR in 2 pieces, the larger 1,048,575 bytes; from xsel in 263, of 4,000 at most. xterm takes 1 MB in 106 ms.
- jpterm has no lines above the screen, so 1 MB can only be selected from a very large window: 1000 by 350 characters of 3 bytes each is 1.05 MB. jpterm opens at that size in an Xvfb of 9000 by 6300, which takes 289 MB, or 181 with 16-bit colours.

*What in jpterm has to change first*

| Now | Then |
| --- | --- |
| Any request the server refuses ends jpterm. A program that asks for text and closes would do that | Requests on another program's window are marked, by their number, as ones that may fail; those errors are passed over. All others still end it |
| `win_event` takes any DestroyNotify for its own window's | It looks at which window |
| `type_in` drops what does not fit in 64 KB, and `send_typed` moves the rest to the front each time | A queue on the heap that grows, with a place it is read from. Keys typed after a paste go behind it |
| An answer from the server is at most 32 KB | Stays: text is read 32,000 bytes at a time, however large the pieces are |
| The screen does not know which rows were wrapped | One mark for each row, kept through scrolling, erasing, the other screen and a new size |
| `?2004` is dropped | Kept in `Screen`; off again after `ESC c` |

*Selecting.* The left button and moving selects, by characters, in reverse; the text is copied when the button is let go, and jpterm then owns PRIMARY. A click alone takes the highlight away. The highlight also goes when a row under it changes or another program takes PRIMARY; in the first case the text stays available, as in xterm. A wrapped line comes out as one line. Programs that ask for the mouse still do not get it, so selecting works in them too. Only movement with the button down is asked of the server, so idle still means no waking.

*Pasting.* The middle button asks for PRIMARY, Ctrl+Shift+V for CLIPBOARD: as UTF8_STRING, and if that is refused as STRING, which is Latin-1. The whole text is gathered first and then goes to the program, so an owner that ends halfway leaves nothing behind instead of half a command. `\n` and `\r\n` become one `\r`. Tabs stay; every other control character, U+0080 to U+009F included, is left out, so no text can hold the `ESC [ 201 ~` that ends a bracketed paste. Bytes that are not UTF-8 become U+FFFD. The brackets go around it if the program has them on when it is sent. With them off, a line end runs the command, as in every terminal.

*Handing out.* TARGETS, TIMESTAMP, MULTIPLE, UTF8_STRING, `text/plain;charset=utf-8`, TEXT, and STRING with `?` for what Latin-1 has not. Up to 64 KB at once, more by INCR in pieces of 64 KB, each when the other program has taken the last. Up to 8 at a time; a ninth is refused. A transfer keeps the text it began with if something else is selected meanwhile. PRIMARY and CLIPBOARD are two copies. A request that names jpterm's own window is refused, and jpterm pastes its own text without the server: asking for events on "the other window" would otherwise replace its own.

*Time.* Ownership is taken and given up with the time of the click or key, never 0, as X's rules ask. A transfer where nothing happens for 10 seconds is dropped; only while one runs does `poll` have a time limit for it.

*The files*

| File | What | Lines, about |
| --- | --- | --- |
| `jpselect.j10` (new) | From two places on the screen to text; knows no window | 200 |
| `xclip.j10` (new) | Owning, handing out, asking, INCR both ways; knows no terminal | 600 |
| `xconn`, `xwin` | Requests that may fail; the mouse; events of other windows | 120 more |
| `jpscreen` | Wrap marks, `?2004` | 60 more |
| `jpterm` | Highlight, the two keys, the queue, cleaning what is pasted | 250 more |

**System calls:** no new one. Everything goes over the socket that is there, and `clock_gettime` is in `lib/syscalls.j10` already.

*The tests,* section 33, each in an Xvfb of its own

| What | How |
| --- | --- |
| Rows to text | `jpselect` alone, against `tmux capture-pane -J` for wrapping, and random screens against a model in C |
| The same drag in xterm and jpterm | The same text shown in both, `xclip -o` compared; differences by decision are listed |
| Copy and paste | jpterm to xterm, xterm to jpterm, jpterm to jpterm, to itself; PRIMARY and CLIPBOARD; xclip and xsel both ways |
| 1 MB in | From xclip (2 large pieces), xsel (263 small ones) and another jpterm: every byte |
| 1 MB out | From the 1000 by 350 window to xclip, xsel, xterm and jpterm |
| Bracketed paste | On, off, turned off by `ESC c`, and a text that holds the end mark; bash gets a line and does not run it |
| Owners and askers that end | A small C program that stops at each step: before answering, between pieces, after asking, with a window already gone, with nonsense for a property. jpterm goes on, and gives its memory back |
| Rules | The same C program: every target, old times, MULTIPLE, nine at once, a new selection in the middle of a transfer |
| Idle | Still no waking with a selection held |

In the three builds, with broken copies of its own. xterm to jpterm with 1 MB needs a selection reaching back through xterm's saved lines; tried with 14 KB only so far. If 1 MB cannot be made reliable, a very large xterm window is used instead.

*It will not do:* scroll while selecting, `OSC 52` (a program writing or reading the clipboard), COMPOUND_TEXT, pictures, or keep the text after jpterm ends. A clipboard manager, if one runs, may keep it.

*The questions, each with the answer suggested*

1. **Double and triple click** for a word and a line? Suggested: yes, with xterm's idea of a word (letters, digits, `_`), and a triple click taking the whole wrapped line, as far as the screen has it.
2. **Spaces at the end of a line.** The screen does not know written spaces from empty cells. Suggested: leave them out, unless the line goes on in the next row. xterm keeps written ones.
3. **Control characters in a paste.** Suggested: left out, as above. xterm writes some as spaces and lets others through.
4. **Shift+Insert** pastes PRIMARY, as in xterm? Suggested: yes; it sends `ESC [ 2 ; 2 ~` to the program now.
5. **The most a paste may be.** Suggested: 64 MB; more is not pasted at all.
6. **Ctrl+Shift+C with nothing selected.** Suggested: CLIPBOARD stays as it is, and the program gets nothing.
7. **Right button** makes the selection longer, as in xterm? Suggested: not in this part.

*Part 7: done (Dec 23, 2026).* As on paper, with all seven answers as suggested. `xclip` came to 1,230 lines instead of 600 and `jpselect` to 360. The tests are section 33 and `tests/jpterm/clip.sh`, with `clipside` (a program that has a text or asks for one, and does it wrong when told to) and `selagree` (a model of selecting).

- *How it is checked:* 44 drags and clicks are done in xterm and in jpterm, and `clipside` compares what is selected; random parts of random screens against the model; wrapped lines against `tmux capture-pane -J`. 1,051,615 bytes go from jpterm to xclip, xsel, xterm and another jpterm, and from xclip, xsel and xterm to jpterm, every byte. 64 MB are pasted, and of one byte more nothing is.
- *Changed since (Ted, Dec 23, 2026): a web address is one word,* whatever xterm does. Words are letters, digits and `: / . ? = & - _ % + ~ # @`, without a trailing `. : ?`. Brackets end a word, but in an address (`://` in it, or `www.` at its start) those that are pairs join. `tests/jpterm/words.cases` has 108 cases, and `selagree` a model of it. *Why xterm 390 on Ubuntu took all of `http://a.b/c_d-e?f=1&g=2`:* a patch of Ubuntu's, `950_ubuntu_charclass_highlight.diff`, turns on the `charClass` line in `/etc/X11/app-defaults/XTerm`, which xterm ships as a comment and Debian leaves so (seen in the package 390-1ubuntu3). xterm's built-in classes are the same. The comparison with xterm now sets its own classes, so that it is the same on every system.
- *Otherwise than xterm, on purpose:* no spaces at the end of a line; a double click goes on past a row that ended early because a wide character did not fit.
- *Learnt from xterm by comparing:* a wide character is taken once the mouse is past it, and a drag that begins right of a line's end does not take that line's end.
- *Found by the tests in the new code:* a program that asks for a long text and is gone at once kept its place among the eight for ten seconds. The window is looked at first now, after its events were asked for. A window that is there and takes nothing, such as the root window, still keeps its place that long.
- *Known limits:* what is on the screen is all that can be selected, and there is no scrolling while selecting. The other limits are in the paper above.
- *Awkward in JP10:* `else if` 3 more, 26 in all. Tests of one letter or number where C has `switch`: 44 more, 23 of them in `xclip`. `fit` with a way out that cannot happen: 2. A `*u8` read as another pointer: 15, all in `xclip`. `uses` lists: 32 more, of which 5 have more than 5 names; the longest is `jpterm`'s, 16 (it was 14). One pointer cannot be taken from another, so a count goes along: now in `docs/ai-start.md`.
- *System calls:* no new one, and no new place that makes one, so no more results that are not checked.

*Part 8 (scrollback): done (Dec 23, 2026). The paper comes first, and what was found and measured after it.*

*What Ted asked for.* Lines that scroll off the top are kept, by memory and not by count: 32 MB, adjustable, stored compactly. Shift+Page Up, Shift+Page Down and the wheel move through them, and a key that goes to the program returns to the bottom. Selecting and copying work there too. The other screen keeps none. The store is a small library of its own, a ring of lines with a memory limit. The cost is measured beside part 5's numbers.

*How many lines 32 MB hold* (counted by a trial of the format below, rows of 80 columns)

| What | Characters | Colour changes | Bytes a line | Lines in 32 MB |
| --- | --- | --- | --- | --- |
| JP10 source, all of it | 42 | 0 | 51 | 659,000 |
| `git log -p --color` | 21 | 0.9 | 42 | 791,000 |
| The docs, long lines over several rows | 49 | 0 | 58 | 583,000 |
| `ls -l --color /usr/bin` | 57 | 1.1 | 79 | 424,000 |
| `ls --color` in columns | 46 | 3 | 91 | 369,000 |
| `grep --color -n` | 46 | 6.3 | 131 | 256,000 |
| 80 plain characters in each | 80 | 0 | 88 | 381,000 |
| A colour of its own for every cell | 80 | 80 | 1,048 | 32,000 |

So about 250,000 to 800,000 typical lines, and 32,000 at the worst here. As cells, 16 bytes each, a line of 80 takes 1,280 bytes, and 32 MB would hold 26,000. xterm keeps 1,024 lines unless told otherwise.

*What was tried here first* (xterm 414, in an Xvfb)

- It saves what leaves row 1 on the main screen: also when only rows 1 to 5 scroll, for `CSI S`, and for `CSI M` in row 1. Rows that scroll lower down are not saved, and `CSI 2 J` saves nothing.
- `CSI 3 J` empties what is saved, and so does `ESC c`. `clear` sends `CSI 3 J` (terminfo's `E3`).
- The other screen adds nothing and cannot be scrolled; coming back, the saved lines are there.
- Shift+Page Up moves half a screen, a notch of the wheel five lines. New output goes back to the bottom, unless `scrollTtyOutput` is off; then the same lines stay in view.
- Made taller, it takes saved lines back onto the screen. Made shorter, the rows that go off the top are saved.

*The store, `linering.j10`.* It knows lines as bytes, and nothing of characters, colours or terminals.

- `ring_start(r, limit)`, `ring_add(r, p, n)`, `ring_get(r, number)`, `ring_cut(r, n)` (the newest n go), `ring_clear`, `ring_end`. A line keeps its number for good, from 0 on; the ring says which is its first and how many it has.
- Blocks of 128 KB, taken from the heap as they are needed, so an empty store costs nothing. At the limit the oldest block is used again: about 2,000 lines go at once, and no system call is made. The blocks' own overhead counts towards the limit.
- One block of 32 MB would be simpler, but this system gives large pages (2 MB) to large pieces, so one line could cost 2 MB.
- A line is found by its number: its block by halving, then along the block. No list of all lines, which would cost 8 bytes for each.
- With no memory for a block, the oldest is used again; with none at all, the line is not kept. jpterm goes on.

*A line, `jpline.j10`.* From a row of cells to bytes and back. In front 8 bytes: how many bytes, colour changes and cells, and the wrap marks. Then 12 bytes for each change of colour or style, with the column where it begins, and then the characters in UTF-8. Empty cells at the end are left out unless they have a colour. A line of 1,000 columns at its worst takes 16 KB, so it always fits a block. `Cell` and its `CELL_` numbers move here from `jpscreen`, which uses it.

*In jpterm*

- **What is shown** starts at a line's number, not so many lines above the bottom, so output does not move it. If that line is dropped, it goes to the oldest there is.
- **The cursor** is drawn only where its row is in view.
- **What returns to the bottom:** a key that sends bytes, and a paste. Not Shift alone, not Ctrl+Shift+C, and not the answers jpterm gives a program.
- **Selecting** goes by line numbers too. So the highlight moves up with its text and stays while output goes on; now it is lost at the first scroll. It goes when its text is changed, or dropped. For that a row's "written" mark moves with the row, beside `changed`, which says what to draw.
- **While the button is down** the wheel and Shift+Page Up work, so more than a screen can be taken. Double and triple clicks go on into the saved lines.
- **Another size:** rows that go off the top are saved, and come back when it is made taller, as in xterm. Lines are not wrapped again (answer 7 of part 1): one that is wider than the window is shown cut, but is kept whole, and copying past its edge takes all of it.
- **With 32 MB full of plain text** a selection of everything is about 30 MB, which goes out by INCR as now.

*The size* is an option before the command: `jpterm --back 64 vi`, in MB, 0 for none, 4,096 at most. Anything else is a message and exit status 2.

*What it should cost,* to be measured

| What | Part 5 | With the clipboard | Expected |
| --- | --- | --- | --- |
| 10 MB of text (ms) | 78 | 79 | about 90: 158,000 lines at 70 ns, tried in C |
| 10 MB of colour (ms) | 95 | 94 | about 105 |
| 10 MB of jumps (ms) | 103 | 95 | the same: nothing scrolls |
| Memory, before anything scrolled (KB) | not measured | not measured | about 30 more than now |
| Memory after 10 MB of text (KB) | 304 | 336 | about 11,500, as all 158,000 lines are kept |
| Memory when full | | | 32 MB and what there is now |
| A minute of nothing: times awake | 0 | 0 | 0 |

The memory after 10 MB is the number that will look worse, and is what was asked for. So these are added: before anything scrolled, when full, with `--back 0`, speed once the ring is full, and a step back at the oldest end. Beside xterm as it comes, and with `-sl 158000`, which keeps the same lines.

*The files*

| File | What | Lines, about |
| --- | --- | --- |
| `linering.j10` (new) | The ring of lines | 250 |
| `jpline.j10` (new) | A row of cells to bytes and back | 200 |
| `jpscreen` | Rows that leave go to the store; `CSI 3 J`; another size | 120 more |
| `jpselect` | Rows by line number, from the screen or the store | 80 more |
| `jpterm` | What is shown, keys, wheel, `--back` | 200 more |

The clipboard came to twice what its paper said, so this may too. `linering` stays in `apps/jpterm/` like `xwin`, until a second program uses it.

**System calls:** no new one. The heap's `mmap` gives the blocks.

*The tests,* a new section 34, in the three builds, with broken copies of its own

| What | How |
| --- | --- |
| The ring | Random adding, reading, cutting and emptying, with limits from one block up, against a model in C; memory never above the limit; no memory at each block |
| A line there and back | Random rows: every width, wide characters on the edge, a colour in every cell, coloured spaces at the end |
| What is kept | All the recordings and random screens of section 31: the whole of it against `tmux capture-pane -S -`, and the differences listed |
| What is shown | The same steps with keys and wheel in xterm and jpterm, and the text on top compared; pixels for colours |
| Selecting | `selagree` with lines above the screen; 1 MB from an ordinary window, which part 7 needed a huge one for |
| While output runs | The view and the highlight stay; the oldest lines dropped under them |
| The other screen, `CSI 3 J`, `ESC c`, sizes | Each as tried above |
| Idle | No waking when scrolled back |

*It will not do:* a scroll bar, searching, wrapping saved lines again, saving them to a file, or telling a program about the wheel.

*The questions, each with the answer suggested*

1. **New output while scrolled back.** Suggested: the view stays where it is. xterm goes to the bottom, so reading while something runs is not possible there. It would be a listed difference.
2. **How far.** Suggested: as xterm, half a screen for the keys and five lines for a notch of the wheel.
3. **Shift+Page Up on the other screen.** Suggested: it goes to the program, as now, since there is nothing to scroll. The wheel does nothing there.
4. **`clear` empties the saved lines,** as in xterm, because it sends `CSI 3 J`. Suggested: yes. Ctrl+L in bash does not.
5. **Dragging above or below the window** scrolls while the button is held. Suggested: yes, a line every 50 ms, with a timer only for that time.
6. **The option's name and range.** Suggested: `--back MB`, 0 to 4,096, 32 without it.
7. **A sign that you are scrolled back.** Suggested: none, as in xterm; the cursor is not to be seen, and any key returns.

*Ted's answers:* 1, 2, 3, 5 and 6 as suggested. 7: yes, a small count of the lines below, in the top right corner, only while scrolled back. 4: first see what Claude Code and Grok's CLI send.

*What the two send* (Claude Code 2.1.357, Grok 1.0.116; a question, an answer of 60 lines, two other sizes of the window, `/clear` and the end, recorded with `script` inside jpterm; each also kept off the other screen by its own setting)

| | Other screen | `ESC [3J` | `ESC c` | Asks for the mouse |
| --- | --- | --- | --- | --- |
| Claude Code | yes | no | no | yes |
| Claude Code, on the main screen | no | no | no | no |
| Grok | yes | no | no | yes |
| Grok, on the main screen | no | no | no | yes |

Neither sent the code that empties saved lines, so by Ted's rule `CSI 3 J` and `ESC c` empty them, as in xterm. Both programs have `[3J` in their files, so they may send it at another time. As they draw on the other screen and get no mouse from jpterm, the wheel does nothing in them.

*What came out*

- 10 MB of text: 99 ms, where it was 82 on the same day; colour 133, was 108; jumps the same. Memory: 316 KB before anything has scrolled (288 before this part), 11.5 MB after those 10 MB, 33.2 MB when full. With `--back 0` 304 and 352 KB, and the old speed. `bench/jpterm/RESULTS.md` has all of it. The step at the oldest end was not measured.
- xterm with as many lines takes 363 MB.
- `written` moves with its row, and the numbers of the lines written before they went are one range, from the first to the last. So the highlight may go though its own line did not change, when others around it did; it never stays when its text is another.
- A selection may come from lines that were wider than the window is now: they come whole.
- tmux differs from xterm in one thing: it also keeps rows that scroll out of a region lower down.
- Known differences from xterm: new output does not go to the bottom, a key does (xterm's `scrollKey`), the count in the corner, and turning the wheel while the button is held goes on selecting from where it began.
- `linering` and `jpline` came to 420 and 370 lines, with 250 and 200 on paper; the changes to the other three to about 1,000, with 400 on paper.

*Part 8b (the wheel on the other screen): done (Dec 23, 2026). The paper comes first, and Ted's answers and what was done after it.*

*What Ted asked for.* On the other screen the wheel sends Up and Down arrow keys, three for each notch, as xterm's `alternateScroll`, when the program has not been given the mouse, which in jpterm is always.

*What xterm sends* (414, tried in an Xvfb with a real wheel, the bytes the program gets)

| | One notch up |
| --- | --- |
| As it comes | Nothing: `alternateScroll` is off |
| `alternateScroll` on, or after `CSI ? 1007 h` | `ESC [ A` five times, not three: as many as the wheel's lines on the main screen |
| The same after `CSI ? 1 h` (arrows for applications) | `ESC O A` five times |
| Down | The same with `B` |
| With Shift or Alt | The same five |
| With Ctrl | Twelve: half a screen |
| While the left button is held | The same five |
| The main screen | Nothing: it scrolls |
| After `CSI ? 1007 l` | Nothing |
| After `ESC c` | As before it: a reset does not touch it |
| The program asked for the mouse (1000 and 1006) | A mouse report, `ESC [ < 64 ; 17 ; 8 M`, and no arrows |
| Shift+Page Up on the other screen | Twelve Up arrows; jpterm sends `ESC [ 5 ; 2 ~`, as decided in part 8 |

*What programs do with it* (in the same xterm, told to send three, then five; 200 numbered lines, the screen read from what the program wrote)

| | One notch down | Ten more, after one back up | |
| --- | --- | --- | --- |
| `less`, 3 | The text moves 3 lines | Line 34 is first | `ESC O B`: it asks for application arrows |
| `less`, 5 | 5 lines | Line 56 is first | |
| `vi` (vim 9.2 with no settings), 3 | The cursor goes from line 1 to 4, the text stays | The cursor is on line 34, line 12 is first | The text moves only when the cursor is at the edge |
| `vi`, 5 | The cursor goes to line 6 | On line 56, line 34 is first | |
| `nano`, 3 | The cursor, as in vi | The cursor is on line 34 | |
| `man`, 3 | 3 lines, as `less` | Line 34 | |
| `top`, `less -X` | Nothing | Nothing | They stay on the main screen, where the wheel goes through the saved lines |

None of them, nor Claude Code or Grok in the recordings of part 8, sends `CSI ? 1007`.

*What jpterm would do*

- On the other screen a notch puts three arrows in the queue for the program, together, as `ESC [ A` or `ESC O A`, whichever the arrow keys send then. On the main screen nothing changes.
- Shift, Ctrl and Alt make no difference. `--back 0` makes none either.
- While the left button is held nothing is sent: the program would draw again and the marked part would go.
- It is in `mouse` in `jpterm.j10`, with one more number in `Screen` if question 2 is yes: about 40 lines. No new system call.

*The tests*

- `less.keys` and `vi.keys` get a step `wheel up 2` or `wheel down 2`: the program gets the arrows in the terminal without a window and the wheel in jpterm's window, and both have to show the same, every pixel, as at each look now.
- Section 34: the exact bytes, in both arrow modes, up and down; none on the main screen, none with the button held; the case in it now that says "the wheel does nothing there" changes.
- Beside xterm told to send three: the same bytes.
- Broken copies: the other direction, always `ESC [`, sent on the main screen too, sent while the button is held.

*The questions, each with the answer suggested*

1. **Three or five.** xterm sends five; it is not xterm's number that is three. Suggested: three, as Ted said. In less a notch then moves 3 lines, and on the main screen 5.
2. **`CSI ? 1007 l` and `h`,** by which a program turns this off and on. Suggested: yes, on at first and again after `ESC c`. xterm is off at first.
3. **Programs that ask for the mouse,** as Claude Code and Grok do. xterm sends them reports; jpterm would send arrows, by the rule above. In a box where one types, Up often means the prompt before this one and not a line up, so there the wheel may change what is typed. This was not tried. Suggested: send nothing to a program that has asked for the mouse, until that is tried.

*Ted's answers:* 1: five, the same as on the main screen. 2: yes, `ESC [?1007l` and `h`, on at the start. 3: a program that asked for the mouse gets nothing from the wheel for now; what Claude Code and Grok do with arrows and Page Up is to be tried first ("Later, if needed").

*What was done*

- `wheel_keys` in `jpterm.j10`, and two numbers in `Screen`, for `?1007` and for a mouse mode (9, 1000 to 1003). No new system call.
- 16 states against the exact bytes, 11 of them also against xterm with `alternateScroll` on. In the other five jpterm differs on purpose or xterm starts otherwise.
- `less.keys` and `vi.keys` turn the wheel, and every pixel is compared.

*Found first: a test that failed once on Ubuntu* (vi, place 13, junk build). The test was wrong, not jpterm. Without a window the recording of vi is cut at each look after 200 ms of silence. At `:syntax on` vim reads its syntax files; when the disk takes longer than that, the recording ends before the colours, and the window, which has them, is compared with a picture without. The first cell vim colours is the pixel in the message.

| 25 runs, junk build, the file made to take 400 ms and the window compared 0.2 s later | Failed |
| --- | --- |
| The test as it was | 25, each with Ubuntu's message |
| With the fix | 0 |

As it comes it failed in 0 of 50 runs here before the fix, and in 0 of 50 after it. Now the recording waits for the colour itself (`comes` in a file of keys).

*What part 8 reads before it is set:* one thing, and not the cause. `screen_start` read `kept` before anything had set it, which is 0 in `buffers` and so did no harm in jpterm; a `Screen` in other memory would have crashed. It sets all its fields now, the test drivers start with junk in the screen and the ring, and a broken copy holds it. jpterm with junk in all its buffers at the start passed the window tests, and valgrind found nothing on the stack.

*Part 9 (wrapping again at another size): done (Dec 24, 2026). The paper comes first, and Ted's answers and what was done after it.*

*What Ted asked for.* When the window gets narrower or wider, long lines on the screen and in the saved lines flow to the new width, as in tmux and most modern terminals.

*What jpterm does now.* A line is cut at the new edge. What is cut off the screen is gone, also when the window is made wide again; a saved line is kept whole, but shown cut. A selection goes at any new size.

*What the others do* (xterm 414, tmux 3.8, xfce4-terminal with VTE 0.84, kitty 0.48; the same text at 40, 30, 55 and 40 columns, in an Xvfb)

| | xterm | tmux | VTE | kitty |
| --- | --- | --- | --- | --- |
| Long lines on the screen | Cut, and there again when wider | Wrapped again | Wrapped again | Wrapped again |
| A line that just fills its row | Stays one line | The same | The same | The same |
| A wide character that does not fit | (not wrapped) | Goes to the next row | The same | The same |
| A bar of colour up to the edge, narrower | Cut | The colour goes, after the text | Goes on in the next row | Cut after the text |
| The other screen | Cut | not tried | Cut | Cut |
| The main screen, after a new size on the other | Cut | not tried | Wrapped again | Wrapped again |
| A selection | not tried | Goes | Stays on its text | Goes |
| Scrolled back | not tried | not tried | About the same text in view | Moves by some lines |

*The line one is typing on is the hard part.* bash and fish were tried with a command that takes two rows and output above it. After a new size they go up as many rows as the command had **before**, and draw it again from there: bash at once, fish at the next key. When the terminal has wrapped that line again, it has another number of rows, and they start in the wrong place.

| The command after a new size | bash | fish, after a key |
| --- | --- | --- |
| xterm, which wraps nothing | Right | Right |
| VTE | Narrower: a piece of the old prompt stays, one more each time. Wider: **the line of output above is wiped out** | The same, both |
| tmux | The same, both | not tried |
| kitty, without its additions to the shell | The same, both | Right |

fish marks its prompt for the terminal (`OSC 133`), and kitty leaves a marked prompt as it is. bash sends no marks by itself.

*What jpterm would do*

- **On the screen** every line is wrapped again at once, but for the one the cursor is in, which is treated as now (question 1).
- **Saved lines are not touched.** They stay as they were written, and are cut into rows when they are shown (question 2). A line is all the rows that are marked as going on, and that mark is there since part 8.
- **A line that is partly saved** and partly on the screen comes back from the ring to be wrapped with the rest, up to 1,000 rows of it.
- **Fewer or more rows than before:** as in part 8. Rows go off the top only when the cursor would be below the window; saved ones come back when there is room.
- **The other screen** is cut, as in the others. The main one behind it is wrapped at the same time.
- **A selection** stays on its text. Saved lines keep their numbers, so its ends there do not move at all; ends on the screen are moved with their characters. It goes only when some of it is cut off, in the cursor's line.
- **Scrolled back,** the first character in view stays in the first row. So `top` becomes a line and a place in it.
- **The count in the corner** is of rows at the new width. It is counted once for a new size, from the number of cells in front of each line, and then goes up and down with what is written. Lines with wide characters are looked at whole, as such a character may leave a place empty.
- **The mouse** finds its line through a list of what is in each row of the window, made when it is drawn: 300 rows at most, 5 KB.

*The cost.* Tried in C with part 8's format, 32 MB of saved lines from 80 columns; the best of three runs.

| 32 MB of | Lines | All wrapped at once, to 60 (ms) | Only counted (ms) |
| --- | --- | --- | --- |
| JP10 and C source | 690,000 | 38 | 2.0 |
| The docs | 582,000 | 56 | 1.9 |
| `git log -p --color` | 753,000 | 24 | 1.8 |
| Lines of 300 characters | 404,000 | 53 | 1.3 |
| A colour for every cell | 38,000 | 17 | 0.2 |

The others, for one new size with 10 MB of text in them (the processor's time, the mean of ten): tmux 71 ms, kitty about 130, VTE and xterm none that shows.

| | Part 8 | Expected |
| --- | --- | --- |
| 10 MB of text, colour, jumps (ms) | 99, 133, 96 | The same: nothing is done for each character or line |
| Memory, before anything has scrolled (KB) | 316 | about 5 more |
| Memory after 10 MB, and when full (KB) | 11,516 and 33,176 | The same, and 5 |
| A new size, 32 MB full, at the bottom | not measured | under 1 ms, as only the screen is wrapped |
| The same, scrolled back | not measured | 2 to 5 ms, for the count |
| A picture while scrolled back | not measured | a little more; to be measured |
| A minute of nothing: times awake | 0 | 0 |

*The files:* `jpscreen` about 250 lines more (the screen, the cursor, the ends of a selection), `jpterm` 200 (rows of the window, scrolling, the count), `jpselect` 50. `linering` and `jpline` stay as they are, or nearly. Parts 7 and 8 came to twice their paper, so this may too. **System calls:** no new one.

*The tests,* in section 34, in the three builds, with broken copies

| What | How |
| --- | --- |
| The rows | Random text, colours and wide characters at random sizes, with the cursor on an empty line: every row against `tmux capture-pane`; and against a model in C, which also has the cursor's line |
| Nothing is lost | Narrower and wider many times, with room in the ring: every line that is not the cursor's is what it was |
| bash and fish | A command of several rows, output above it, four sizes, a key after each: the text in the window against xterm's. fish only where it is installed |
| Selection, view, count | At each size the text selected is the same, the first character in view too, and the count is what the model says |
| The other screen, and a size while on it | As in the table above |
| No memory | At the new size: all stays as it is |
| Cost | The numbers above, in `bench/jpterm/` |

*It will not do:* read `OSC 133`, or wrap by words.

*The questions, each with the answer suggested*

1. **The line the cursor is in.** Suggested: leave it as it is now, not wrapped, so bash and fish draw it right and never wipe out output. The price: with a program that does not draw its line again, that one line is cut when the window gets narrower, and what is cut is lost, as now. In fish it looks cut until the next key. The other way is as VTE and tmux: always wrapped, with the mess above.
2. **Saved lines: when shown, or all at once.** Suggested: when shown. All at once is simpler, and as tmux does it, but costs up to about 60 ms for every step while the window's edge is dragged, and takes more memory when narrower, so with a full ring each time some of the oldest lines would go for good.
3. **Scrolled back: what stays in place.** Suggested: the first character in view stays in the first row, so what one reads from is still there.
4. **A selection.** Suggested: it stays on its text, as in VTE. tmux and kitty drop it.
5. **A bar of colour up to the edge.** Suggested: empty coloured cells at a line's end are cut and never wrapped. So a bar stays one row high; VTE makes it two.

*Ted's answers (Dec 24, 2026):* all five as suggested.

*What was done*

- `jpscreen` has two halves of it. `screen_down`, `screen_up`, `screen_row_of`, `screen_along` and `screen_show` cut the lines in the ring into rows of any width, from a "spot": a line's number and a cell of it. `wrap` makes the screen's rows anew at another size, and moves spots with their characters: the cursors, both ends of what is marked, where the button went down, and the first in view.
- `jpterm` draws, scrolls, counts and finds the mouse by spots. `jpselect` has less in it than before, as a place in a line no longer depends on the window's width.
- Measured (`bench/jpterm/RESULTS.md`): speed and memory as in part 8. Another width costs 0.2 to 0.5 ms at the bottom. Scrolled back to the oldest of 32 MB it is 10.5 ms, where the paper had 2 to 5: the 2 ms tried in C went straight through the memory, and jpterm asks the ring for each line.
- One line of 1 MB took 15.6 ms for each notch of the wheel, as its start was looked for each time. The start is remembered now: 0.6 ms.
- `jpscreen` got about 1,200 lines more, `jpterm` 270, `jpline` 40, and `jpselect` 45 fewer, with 500 for all on paper: three times as many.

*Found by the tests*

- A mark that ended on the cell a wide character had left empty took one character too many at another width (2 of 450 random ones). Now 0 of 2,400.
- tmux 3.8 breaks lines with wide characters at other places when they are wrapped a second time, so wide ones are compared with the model (`tests/tools/wrapagree.c`), and plain ones with tmux.
- In the picture for `sizes`, no row began in the middle of a line, so a broken copy went by; now it does.
- As in part 8, when the count in the corner covers the right half of a wide character, half its box is seen beside it.

- With less and less memory a new size either wraps all, or leaves all as it was, and gives back what it took (65 limits).

*Known differences from the others:* the cursor's line is cut (xterm keeps what it cuts, and shows it when wider). A new size on the other screen drops what is marked there when it is narrower.


*Found since, for part 2:* every glyph in the two BDF files (font-misc-misc 1.1.3) is exactly 9 by 18, so the tool can refuse anything else; only the glyphs used need to be in the repo, about 340 KB instead of 970. Xvfb's own visual is TrueColor. Writing to a server that has gone raises SIGPIPE, which would end the program: so requests go out with `sendto` and `MSG_NOSIGNAL`, a fourth new system call, and a dead server comes back as -EPIPE (Ted).

"Looked up" means tried or read on this computer; "expected" means not tried yet.

*Ted's answers (Dec 22, 2026): all as suggested*

1. The name is `jpterm`: `apps/jpterm/`, `docs/jpterm.md`.
2. `socket`, `connect` and `uname`, and later `sendto`, go into `lib/syscalls.j10`. A program with a function of its own of one of these names has to rename it: for the notes of the version after 1.3.
3. `TERM` is `xterm-256color`.
4. The font is X's `9x18` and `9x18B`.
5. `ChangeGC` and `GetModifierMapping` are used too.
6. A table of widths; a wide character is an empty box two columns wide.
7. On resize lines are cut or padded, not wrapped again. tmux wraps them, so the normal screen is compared only after the program has drawn afresh.
8. No scrolling back in this stage; the screen model leaves room for it.

*1. X11 requests and events*

| Request | For |
| --- | --- |
| Connection setup | Screen, root, visual, depth, ids, order of bits and bytes, longest request |
| CreateWindow, MapWindow | The window |
| CreateGC, ChangeGC | Foreground and background |
| PolyFillRectangle | Empty areas and the cursor |
| PutImage | Text |
| InternAtom, ChangeProperty | The title, WM_PROTOCOLS, WM_DELETE_WINDOW |
| GetKeyboardMapping, GetModifierMapping | Keys |

`GetImage` is used by the tests only.

**Events:** Expose, KeyPress, ConfigureNotify, ClientMessage, FocusIn, FocusOut. **MappingNotify** comes without being asked for, when the keyboard layout changes: the keys are read again. Any other event is passed over. An error is kept, with the request it belongs to.

**Text as one-bit pictures.** PutImage can send one bit per pixel, and the server fills in the GC's two colours. A row of 80 characters is about 1.7 KB that way, and 52 KB with four bytes per pixel. It also stays far below the limit of 262,140 bytes per request that holds without the BIG-REQUESTS extension. One request goes out for each run of characters of one colour.

**Colours** need a TrueColor visual, whose masks give the pixel. On any other screen it says so and ends.

**No deadlock:** the socket never blocks. `poll` watches it for reading always, and for writing only while something is waiting to go.

*2. Finding the server*

- `DISPLAY` is `:N` or `:N.S`, or `unix:N`. The socket is `/tmp/.X11-unix/XN`. A name of another computer (`host:0`, as `ssh -X` gives) is refused with a message that says so: that needs TCP, which is not in this stage.
- The cookie comes from `$XAUTHORITY`, else `~/.Xauthority`: records of family, address, display number, name and data, with two-byte lengths, high byte first. The one taken is `MIT-MAGIC-COOKIE-1` with this display's number (or none), for this computer's name or for any. A file cut short ends the search and is never read past its end.
- **With no cookie it still tries,** with empty authorisation, since a server may let the user in without one. If refused, it prints the server's own reason and which file it looked in, and ends with status 1.
- No `DISPLAY`, no socket, or a refusal: one line on standard error each, before any shell is started.

*3. The font*

| Font | Bold | Box drawing | Licence |
| --- | --- | --- | --- |
| **X `9x18`, `9x18B`** | yes | all 128 | "Public domain font. Share and enjoy." |
| X `10x20` | no | all 128 | the same |
| X `8x13`, `8x13B` | yes | all 128 | the same |

Looked up in the files installed here. 80 by 24 is 720 by 432 pixels. The bold has 15 of the 128 box characters, so those come from the regular one.

**Stored** in `jpfont.j10` as an array in `data`: 18 numbers of 16 bits for each glyph, and a table of ranges for finding one. Taken: Latin, Greek, Cyrillic, punctuation, arrows, maths, box drawing, blocks and braille: 1,387 regular and 533 bold glyphs, about 70 KB. Tried with 4,766 made-up glyphs: jp10 builds that in 0.06 s, so size is no problem.

A small JP10 tool turns the BDF files into it. The BDF files are kept in the repo with their public domain line. A character that is not in the font is an empty box.

*4. Keys*

Keysym from the keycode's row in the mapping: Shift takes the second column, Caps Lock only for letters, Num Lock only for the number pad, AltGr the third level.

| Key | Bytes |
| --- | --- |
| A character | UTF-8 |
| Ctrl with `@ A-Z [ \ ] ^ _` or space | 0 to 31; Ctrl+? is 127 |
| Alt with a key | ESC, then the key's bytes |
| Enter, Tab, Shift+Tab, Escape, Backspace | 13, 9, `ESC [ Z`, 27, 127 |
| Arrows, Home, End | `ESC [ A`, or `ESC O A` in application mode |
| Insert, Delete, Page Up, Page Down | `ESC [ 2 ~`, `3 ~`, `5 ~`, `6 ~` |
| F1 to F4, F5 to F12 | `ESC O P` to `S`, `ESC [ 15 ~` to `24 ~` |
| Those with Shift, Alt or Ctrl | xterm's form, such as `ESC [ 1 ; 5 C` |

**No input methods leaves out** dead keys (´ then e), the Compose key, and typing Chinese, Japanese or Korean. AltGr characters work.

*5. Escape codes*

**TERM is `xterm-256color`:** it is known on nearly every computer reached by `ssh`, and has the other screen, 256 colours and the keys above. `linux` has no other screen in terminfo; `vt220` has no colours; `tmux-256color` is missing on older systems. The price: some programs then ask xterm questions, so those must be answered or passed over cleanly.

| Kind | Codes |
| --- | --- |
| All `lib/term` sends | `CSI ?1049h/l`, `H` with and without numbers, `2J`, `m`, `?25h/l` |
| Control | BEL (nothing), BS, TAB, LF, VT, FF, CR, SO, SI |
| Cursor | `A B C D E F G H d f`, `ESC 7 8`, `CSI s u` |
| Erase, insert, delete | `J K X @ P L M`; erased cells take the background colour |
| Scroll | `r S T`, `ESC D E M` |
| Repeat, tabs | `b`; `ESC H`, `CSI g I Z` |
| Styles | bold, dim, italic (drawn as underlined), underline, blink (drawn steady), reverse, hidden, struck out; 16, 256 and 24-bit colours |
| Modes | `4`, `?1 ?6 ?7 ?25 ?47 ?1047 ?1048 ?1049`, `ESC = >` |
| Character sets | `ESC ( 0`, `ESC ( B`, and `)`: the line drawing set |
| Answers | `CSI c` (a VT100 with extras), `5n`, `6n` |
| Whole | `ESC c`, `CSI ! p`, `ESC # 8`; `OSC 0` and `2` set the title |

**Read to their end and dropped:** every other CSI, OSC, DCS, APC and PM, however long. That covers the mouse, bracketed paste, `OSC 52` (which writes the clipboard) and colour questions. The title can never be read back, so no program can have text typed for it.

**It does not do** sixel or other pictures, the mouse, blinking, double-size lines, 132 columns, right-to-left text or combining accents (dropped).

This list is from terminfo and from what I know of these programs. I haven't recorded bash, less and vi sending it: that is the first job of part 3, and whatever is missing is added then.

*6. The pseudo-terminal*

1. Open `/dev/ptmx` (`O_RDWR`, `O_NOCTTY`, closed at exec); `TIOCSPTLCK` with 0; `TIOCGPTN` for the number; `TIOCSWINSZ`.
2. `fork`. The child: `setsid`; opens `/dev/pts/N`; `TIOCSCTTY`; `dup2` onto 0, 1 and 2; signals back to their defaults; `execve`.
3. Runs `$SHELL`, else `/bin/sh`; or a command given after the name.
4. Each ConfigureNotify with a new number of rows or columns sends `TIOCSWINSZ`; the kernel then signals the program.
5. Reading gives `EIO` when the last program there has ended: then `wait4`, the window closes, and it ends with the shell's status. Closing the window closes `/dev/ptmx`, and the kernel sends HUP to what runs there.

**The process library doesn't fit here.** Its three functions give the child this program's own files, pipes or `/dev/null`, never a terminal of its own, and its way of starting a program is private. So this has its own child, about 60 lines.

The environment is no problem: this is a program, not a library, so `start` has `argv`, and the environment lies right after it. `TERM` is replaced; `LINES` and `COLUMNS` are left out.

*7. The referee: tmux*

The same bytes go to both. tmux runs on a socket of its own, with no settings file, 80 by 24 and other sizes.

- **Characters and colours:** `capture-pane -p -e -N`. Tried: it gives colours, styles, and coloured empty cells to the end of the line. A checker in C, `tests/tools/panesame.c`, turns that and the terminal's dump into cells and compares each one: character, both colours, styles.
- **Cursor and modes:** `display-message -p` with `cursor_x`, `cursor_y`, `cursor_flag`, `alternate_on`, the scroll region, and the insert, wrap, origin and keypad flags. Tried: with the last column just written, tmux gives column 80, so that state is compared too.
- **Known differences** go in one file, each with its reason, and a difference that never happens fails the test. Expected: resizing, combining accents, italics, and codes only tmux knows.
- **Random sequences:** the generator uses the list in 5, and junk that both must drop. A failing one is made shorter by itself until it is a few bytes.
- tmux 3.8 is here; Ubuntu 24.04 has an older one. Without tmux these are skipped by name.

*The files*

| File | What | Lines, about |
| --- | --- | --- |
| `xconn.j10` | Socket, cookie, setup, requests out, events in, errors | 700 |
| `xkeys.j10` | Keycode and modifiers to keysym, to bytes | 350 |
| `xwin.j10` | Window, rectangles, text, title, closing | 400 |
| `jpfont.j10` | The glyphs, written by the tool | 2,000, made |
| `bdffont.j10` | The tool | 200 |
| `xdemo.j10` | Part 2's demo | 150 |
| `jpscreen.j10` | The screen model; knows no window | 1,100 |
| `jpshow.j10` | Bytes in, dump of the screen out | 150 |
| `jppty.j10` | The pseudo-terminal | 200 |
| `jpterm.j10` | The loop, what to redraw, `start` | 400 |

The libraries know only what is above them in this order, so `jpscreen` and `xkeys` are tested without a window. No C library anywhere: a test looks for `libc` in the finished program.

**A cell** is 16 bytes: character, foreground, background, styles. Each row has a mark for "changed".

**The loop:** `poll` on the X socket and the terminal. It reads up to 64 KB from the program, looks at the keys, and draws at most 60 times a second, only the changed rows. Keys are looked at every round, so Ctrl+C gets through while a program prints forever. With nothing to do it sleeps in `poll` with no time limit, as the cursor doesn't blink.

*The parts and their tests*

| Part | Tests |
| --- | --- |
| 2. Window library | Xvfb of its own. Pixels read back and compared with the font. Keys by xdotool. Made to fail: no `DISPLAY`, no server, wrong cookie, no cookie, a cookie file cut short, the server ending at start and in the middle, a server that answers in small pieces (a small C program as the server) |
| 3. Screen model | Every code by hand against tmux; recordings; random sequences and junk; the same bytes cut at every place give the same screen; the three builds; nothing written outside the screen (guard pages) |
| 4. Terminal | The shell's `stty size` after a resize; only changed rows sent, counted; the window against the dump, pixel by pixel; no child, file or memory left |
| 5. Real programs | bash, menu and the other `term` programs, less, vi, a large cat, Ctrl+C on a program that prints forever, closing while one runs. Measured beside xterm in the same Xvfb |
| 6. Docs | Every example built; GTK, SDL and this one: what each is for |

Each part has its own broken copies and its line in `make sabotage`.

**Suggested targets, for you to change:** `cat` of 10 MB in under a second; no processor time at all in a minute idle; under 10 MB of memory.

*What may go wrong*

- **vi asks more questions than expected** as `xterm-256color`. Then the answer is added, or TERM changes.
- **tmux is right only in its own way.** Where it differs from xterm, I say so and you decide.
- **The language:** no change is needed that I can see. Expected to be awkward and counted: many byte offsets in requests, and `else if` in the parser of codes, where a table does most of it.

**Version 1.0 (after stage 8).** `jp10 --version` printed `JP10 1.0`, and the commit is tagged `v1.0`. **1.0.1** fixes what running the GitHub copy on Ubuntu 24.04 with gcc 13 found, and the editor's look (chapters 7, 9 and 10); `jp10 --version` prints `JP10 1.0.1`, tagged `v1.0.1`. JP10 is under the MIT license (`LICENSE`). From here on, nothing already written may break: every program and library that builds with 1.0 builds and runs the same with every later version. A change that would break one is not made; a new form comes beside the old one instead. The tests are what holds this: a program that passes today must pass in every later version. **1.1** (Dec 21, 2026) adds to the language and the libraries, and has jp10 learn; `jp10 --version` prints `JP10 1.1`, tagged `v1.1`. Its notes are "Notes for version 1.1". **1.1.1** (Dec 21, 2026) fixes what running 1.1 with gcc 13 found; `jp10 --version` prints `JP10 1.1.1`, tagged `v1.1.1`. Its notes are "Notes for version 1.1.1". **1.2** adds SDL and `return f(x)`; `jp10 --version` prints `JP10 1.2`. Its notes are "Notes for version 1.2". **1.3** (Dec 22, 2026) adds GTK and the library `process`, tagged `v1.3`. **1.4** (Dec 24, 2026) adds jpterm, tagged `v1.4`. **2.0** (Dec 28, 2026) is the current version, tagged `v2.0`: `jp10` is written in JP10, and system calls are written with `ask`. Each has its notes too. What is said here of 1.0, that nothing already written may break, was the promise of 1.x; from 2.0 on it is the one in chapter 2.

**Stage 1 limits.** Constants are plain decimal numbers, with an optional minus sign, checked against the type of the parameter they go into. Hex numbers and character constants such as `'\n'` come in stage 2. Registers are not checked against contracts until stage 3: in stage 1 every argument is a constant or an address, so the order of the loads cannot overwrite anything.

**Stage 4 limits.** A place has at most one variable index, and at most one pointer loaded from memory (chapter 4, settled). Still refused as not supported yet, naming their stage: `use`, `print`, `strings`, division, decimals, heap guard mode and C calls.

**Stage 5 limits.** `use term`, `use arena` and `use heap` are not supported yet: stage 7. So are `use ncurses` (stage 9 then; now dropped), `use sdl2` (stage 10) and `use gtk3` (stage 11), and a `c` line in a library (stage 8). Several source files and the shared declarations file have no syntax yet.

**Stage 3 limits.** Functions take and return numbers only; pointers, and so `reads` on your own functions, come in stage 4. Still refused as not supported yet, naming their stage: pointers, arrays, structs, `buffers`, `stack`, `lea`, `as`, `asm` blocks, program arguments, `--check`, division, `use`, `print` and decimals.

**Stage 2 limits** (replaced in stage 3).

- Until stage 3 adds the full destroyed-register check, a line that destroys a register the function names in `regs` is refused, unless the line is storing its own result there. That covers `r11` and the `via` register, `rcx` for a variable shift, and a system call that returns: `rcx`, `r11`, `rax` (its result, which stage 2 cannot keep) and the argument registers it loads. The message says that stage 3 will allow the safe cases.
- Reading a register before it has a value is left to the stage 3 check.
- The last top-level line of `start` must still call something declared `returns never`; a loop at the end does not count. Stage 3 replaces this rule.
- Still refused as not supported yet: functions other than `start`, results from calls, variables as call arguments, two names for one register, `preserve` and `restore`, pointers, arrays, structs, `buffers`, `stack`, `lea`, `as`, `asm` blocks, `--check`, division and decimals.

**Stage 7: several files.** A program split over several files is the program and its own libraries, found by `use` in the program's folder (chapter 5). A shared declarations file is a library with public entries and no code. A single file always stays enough for a whole program.

**Stage 7 limits.** Still refused as not supported yet, naming their stage: decimals (8), a `c` line in a library and C calls (8), `use ncurses` (9 then; now dropped), `use sdl2` (10) and `use gtk3` (11). Structs in `data` with starting values wait until a program needs them.

Basic syntax colours and F7 can come as early as stage 1. The full editor waits until stage 6, because the syntax will still be changing.

**Main risks**

- **It grows into a weaker C.** The core rule is the defence: any feature that needs a hidden register stays out.
- **The kit becomes the hobby.** Stage 5 is a tool to use, not a demo.
- **The syntax is fixed too early.** Stage 0 costs an evening; changing it after stage 6 costs a rewrite.

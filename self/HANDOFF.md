# Handoff

Claude CLI takes over `selfhost` from here. The worktree is `/home/ted/development/jp10-self`. Do not push. New translator code stays under `self/`. Do not change `src/`, `lib/`, `docs/`, or `tests/` except by merging main. Build with this tree's `./jp10`. Do not rebuild `./jp10` while `make check` or `make test` is running.

## Where slice 4 stands

Piece 1, the library loader, is done.

Piece 2 is straight-line programs, the listing, and the `.s`. Its stop is 37,960 words, four times the 9,490 C words, measured by `sh self/size.sh` from `1143b7a`. Comments are out, blank lines are dropped, and a word is text separated by spaces. Count `self/check.j10` and `self/sh.j10` together. Do not use `wc`.

Piece 3, control flow, is done: `if`, loops, the conditional jumps, `break`, `continue`, calls of JP10 functions, `print`, `preserve` and `restore`, and `asm` blocks. Its stop is 6,700 words, measured from `b431843`, and 4,962 are used. Fixes to piece 2 made since are their own commits, and count to piece 2, which was at 14,568 with calls of C, and 1,976 more came with piece 5. Piece 4, decimals, is done: 3,040 words, and its stop is 5,012. Piece 5, `--check` and the test build, is done: 2,026 words, and its stop is 2,908. Piece 6, the build driver, is done: 5,656 words, with the 516 that link a C program by gcc, and its stop is 8,188. That is the last piece of slice 4. The listing: 1017 files, all matched; 744 of them are files `./jp10` refuses. The `.s`: 183 programs, all matched, to the byte. With `--check` and in the test build: 1378 comparisons, all matched.

`self/SLICE4.md` has the milestone write-ups. The scratch folder is ignored by `b3557ba`.

## Still later

Nothing of the language is later: every function is lowered.

`return`, and the `ret` at the end of a function that returns, are in, as of `d2b4365`. `start` still has no `ret`. A function marked `never` has no `ret`. A bare `return` at the end of the body is only the label and `ret`. A `return` that is not last is `jmp .Lname_exit`. A value moves into the result register first. A named stack is given back with `addq` before that `ret`.

The frame is the slots of C's arguments, those of `preserve`, and then the named stack, rounded up to 8 bytes. In a program that uses C, `start` is `main`, and every frame is 8 past a multiple of 16.

`jp10 learn` is not in `self/check`. It is in its usage, and says so with status 2; it waits until after 2.0.

What `self/` knows of an instruction or a jump stands in `self/instr.j10`, one line for each; the paper is `docs/papers/instructions.md`. The parser looks a word up once, and after it a line is known by its place: `instr`, `jump_id` and `bottom_id` of `Stmt`, asked with `is_op(s, I_NAME)` and `row_of(s)`. No line compares a word with such a name: `self/names.awk` finds one that does. `self/itable.j10` tests the tables by themselves, and `self/grid.sh` runs a small program for each instruction, type, first operand and jump through both translators. When a row changes, `sh self/cells.sh ROW` says whether a test needs each of its cells. The last section of `self/SLICE4.md` has what else is open.

`self/linemap.j10` is the line map and the build ID of `self/LINEMAP.md`. Every build writes one, as `./jp10` does. `self/atest.sh` compares the program and the map of both byte for byte, for every program in all four modes. Where they differ the paper decides. `tests/mapcheck.sh` checks a map against tools that know nothing of it: `make test` runs it on `./jp10`, and `self/ltest.sh` on `self/check` for a few programs. `self/ltest.sh` also has what is left when a build stops. `sh tests/build-files.sh self/check DIR` runs main's checks of the files a build leaves; what `jp10 learn` leaves fails there until it is ported.

Starting values for structs, `data options : Option[2] = { { name = "x" }, ... }`, are in for good, as in `./jp10`; the paper is `docs/papers/struct-values.md`. `parse_start` in `self/ptree.j10` reads every array, struct and `reads *u8` of `data` into `DataEntry.top`, a `Value` with those in its braces under it; a number or another pointer is still in `init`. `check_start` in `self/check.j10` holds them to the type, and `start_walk` goes through them in the order of the struct three times: to number the strings, to write the lines, and to write the strings. `self/vtest.sh` has the example of the paper to the byte, every message, `names` and `users`, and random structs against gcc, each held against `./jp10` too, and `sh self/fuzz.sh vals 3000` compares the two on random values, right and wrong. `self/cparse` has main's reading of them, but not its limit of 5,000 deep. `self/` may use them in its own source now.

`trap`, a `ud2` that ends the path, is in for good, as in `./jp10`; the paper is `docs/papers/trap.md`. To the translator it is what a call that never returns is, but for the `ud2`. `self/ttest.sh` gives both every program of the project with a `trap` for each `call exit(...)`, and has how a program with a trap ends, in the four builds, and every message. `self/asm/forms.j10` and `self/asm/cforms.j10` have it in every kind of block, for `atest.sh`, and `self/fuzz.sh` makes some. `self/` may use it in its own source now.

`else if`, and the warning about 5 branches or more that a table could replace, are in for good, as in `./jp10`; the paper is `docs/papers/else-if.md`. `parse_else` in `self/ptree.j10` reads `else if` as a block with one `if` in it, so nothing after the parser knows of it; the warning is `check_chain` in `self/check.j10`, which wants two places to be one address (`same_place`) and written the same way. The `jmp` that ends a block before an `else` has the line of the instruction before it, `lo.loc` in `lower_branch`, so that gdb sees each test. `self/etest.sh` gives both translators main's programs in `tests/elseif` and random chains of `self/elseif/chains.awk`, in the four builds, and `./jp10` the same with `else { if }`: the `.s`, the program, the debug information, the map and what they say. `self/fuzz.sh` makes chains. `self/` may use it in its own source now.

A call inside a test, `if f(n) = 1 { ... }`, is in for good, as in `./jp10`; the paper is `docs/papers/call-in-test.md`. The parser keeps it as an operand of kind `A_CALL` with a whole call statement in it, and `resolve` gives such an operand as the register the function returns in, so the checks of a test and its assembly see an ordinary register. Three places go to the call itself, before the other side is looked at: `place_test_call`, `walk_test_call` and the start of `lower_test`. `print` is the calls it became, and the last one has the result. `self/qtest.sh` gives both translators the random programs of `self/calltest/two.awk` and `tests/calltest/random.awk` and every message, and `./jp10` the same with `mov f(n), r` and `if r = 1`; it also runs programs whose answers `self/calltest/truth.awk` works out. `self/fuzz.sh` puts calls in tests, and `self/cparse` has main's reading of them. `self/` may use it in its own source now.

Functions that call each other are one group when their lists are held to what they do, by the rule for groups in `docs/papers/notes.md`: a call inside the group counts for what the called one was found to do, not for what its lists say. `find_groups` in `self/check.j10` finds the groups from the calls that `find_calls` sees, those in tests too, and each function has a `Member` while it is checked. The walks of `check_vars` and `regcheck_function` leave in it what the function does itself and which calls stay in the group; `solve_group` passes the first along the second until nothing is added, and `warn_group` makes the warnings, those of a library in the order of its file. `same_place` says whether two places are one by their address, for the two answers of a `div`; the warning about a chain of `else if`s also wants them written the same way. `self/stest.sh` has both, against `./jp10`, with the circles of `tests/lists/random.awk`.

`jp10 notes FILE` and the count after `jp10 build` are in for good, as in `./jp10`; the paper is `docs/papers/notes.md`. The notes on `uses` and `changes` are made where their warnings are (`check_vars`, `regcheck_function`), so the two cannot disagree; the others are made by `take_notes`, once everything is checked. What `start` reaches is marked by `mark_called` over the edges `check_vars` leaves, with the functions an `asm` block names. `reach_from` is not that: it starts from every function of the program. What is read is found by the walk for `uses` with `UsesWalk.marks` on, and a read-modify-write counts when `check_jump` has marked its `flags_used`. Unused names and unneeded libraries come from the walk of `jp10 names`, with `name_mode` saying what `name_used` does with a name. The name of the register an `asm` block returns counts as used, `name_returned`, as the program is refused without it. `HOLD_NONE` in `hold_on` drops the warnings. `self/ntest.sh` has what the paper says of each kind, gives every case to `./jp10` too, and runs main's `tests/notescheck.sh`; `self/ctest.sh` compares the notes of every file, and `self/fuzz.sh` those of what it makes.

The note on asm blocks is the last thing `check`, `asm`, `build` and `run` say (`asm_note` in `self/check.j10`), and an error has none. A test that wants no messages, or reads the last line, has to set it aside when its program has an `asm` block: `ntest.sh` and `ttest.sh` cut from `jp10: note: N asm block` on.

`ask NAME(...)` is in for good, as in `./jp10`, and a system call through `call` is an error; the paper is `docs/papers/ask.md`. The parser gives a call `is_ask`, and `dropped` for `_`; from there it is a call like any other, but for `callee_of`, which looks only among the system calls for an `ask`. Every place that wants to know what a call calls goes through `callee_of`, so a function may now have the name of a system call. What the kernel is asked is written by the same lines as for `call`. `verb` chooses between `ask` and `call` in the messages. The error is `old_call`, which leaves `call exit(...)` alone. An `ask exit` in a library is kept in `exit_list` until `reach_from` knows whether a program that uses C has it. `self/ktest.sh` runs main's `tests/askcheck.sh`, and holds the messages of `tests/errors/ask*.j10` against `./jp10`. `jp10 users` skips a name after `ask` or in an `asks` line, in `uses_in`. `self/cparse` has main's reading of both.

`asks` is a list of its own in `Decl`, `asked`, read by `ask_list` for a contract and for an `asm` block. `check_asks` holds it to what the function asks for, after `check_vars` and before the registers. It walks the body by itself, as it needs only the calls and the `asm` blocks. The warnings come from `warn_asks`: functions that call each other are one group there too, with `asked_at` and `ask_calls` in `Member`. What a function of `lib/` asks for stops at `ask_apply`, by where its file is.

A result that nothing checks: each register's note, `RegInfo`, has the set of asks whose result it may hold, `asks`. `merge_reg` joins the sets of two paths, and `same_reg` compares them, so a loop goes round until they are whole. `read_name` marks every ask of a set as read, and `check_results` says which were never marked. `asm_asks` looks for a `syscall` in the lines of an `asm` block. A `Stmt` has its yes and no in one byte each, as one of over 1,000 bytes takes twice the room in the heap.

`jp10 upgrade FILE` checks the file as it is, with one difference: `growing` is that file, and then a name that is missing in an `asks` line is put in the list by `grow_asks`, with line 0. That is done until no list grows. The changes are the calls that `old_call` gives to `add_change` instead of refusing them, whose name has its place in the text from `scan.j10` through `Stmt.at`, and the names with line 0, which `asks_lines` makes lines of. `changed_text` writes the new text and what was done. Before anything is read, `start_checker` makes a second process, which waits for the new text on a pipe and checks it as a file that it never saw; only then does `file_replace` run. `jp10 asks` counts in the bodies, by `count_block`, in the program's file and in what `reach_from` marked. With `--check` it makes the assembly as well, as only that knows whether there is a test in it. A call that stays, as a function of the file has the name, is in the same list with `tail` 1. `self/gtest.sh` runs main's `tests/askcheck.sh`, makes two copies of the project as it was before `ask` with `self/asktest/old.awk`, has `./jp10` upgrade one and `self/check` the other, and compares all of it, and `jp10 asks` too.

Blocks, parentheses, signs and the operators of a sum may be 5,000 deep in each other, as in main: `deeper` and `join` in `self/ptree.j10` count them in `nesting`, and braces of struct values and each `else if` count too. Constants and structs that need one further down are counted by `work_on` in `self/check.j10`. A loop inside another is walked from what it settled on before, when it is entered with the same notes: `start_settled`. The ages of results and copies are not part of the same notes, and are taken from now. Without the comparison, `equal_state`, a message can name the wrong line: `self/asm/settled_line.j10`. Most of the single fields it compares have no row, as no program was found that needs them. `self/xtest.sh` has all three, with `div` of decimals. 1,000 loops in each other still take 8 s in `./jp10`, and a tenth of a second here: a top that `start_settled` knows is not settled again, only reported on. 5,000 `preserve` blocks take 11 s here.

A command that cannot write what it prints says so and ends with 1, as in `./jp10`; the paper is `docs/papers/instructions.md`, "When a command cannot write". Every way out goes through `leave` in `self/scan.j10`, which asks `print_failed` and `eprint_failed`: write `call leave(...)` and never `call exit(...)`, and `self/wtest.sh` refuses the other. `hold_closed`, first in `start`, gives a closed 0, 1 or 2 `/dev/null` the wrong way round. `jp10 header --again` looks at its own file and sets `output_done`; `upgrade_report` sets `upgraded`, for the line that says the file was changed anyway.

`jp10 header` writes the library into `made` in `self/header.j10` and prints it at the end, so that `nothing_made` can refuse a header it can take nothing from before anything is printed.

`self/check` has the command line of `./jp10`, and `self/drive.j10` runs the tools and makes the work folder.

`build`, `run`, `header` and `users` work in a child, and its parent is the guardian, `self/guard.j10`: the paper is `docs/papers/drop-c.md`. The parent holds the signals back, waits, stops what a tool left, removes what is to be removed, and ends as the child did. `start_guard` in `self/drive.j10` names all of that before the `fork`, in `removable`. The child only sets flags and numbers in `page`, which the two share: a flag goes in after the call it is about, with the signals held back over both, and the number of the name before it. Whatever is made has to be named and flagged in this way, or it is left behind. A way out of the child needs no cleaning up of its own.

`self/check` has no C: it is static, no file of it declares a function of C, and `self/btest.sh` looks for that. One `public c` that is called brings back C's start of the program, and with it the `xmm` registers in every contract up to `start`.

`self/first.sh` is for a computer without `jp10`: `write` makes `self/check.s` here, and `build` makes `self/check` from it there, with `as`, `ld`, `sh` and five small tools. `self/check.s` is not committed; each release has it. `self/ytest.sh` tests the script, and rows of `broken.sh` with the test `first` break it: their function is one of the script, and the translator stays whole.

Only `send_signal` sends a signal, and it refuses 1 and less: `self/ftest.sh` finds any other `kill`, and `self/broken.sh` refuses a row that names it. Everything in `self/jtest.sh` that puts a wrong number in the page runs in a namespace of its own. Keep both so: a wrong number could stop every program of the user.

A message is whole, however long, as in `./jp10`: no name is cut, and `fail_text` in `self/drive.j10` only puts in the four spaces. Of the lines that use a variable 20 are named, `LINES_NAMED` in `self/check.j10`, and then how many more. A decimal of more than 399 characters is refused where the reader meets it, `DECIMAL_MOST` in `self/scan.j10`; a minus sign is not one of them. `self/wtest.sh` runs main's `tests/loudcheck.sh`, which has most of it.

What a tool started belongs to the guardian only when the tool has ended, so `stop_left` sees whether it had ended *before* it reads the list of children, and is done when nothing was waited for in a whole look. As process 1 of a container it goes by the group of the tool alone: the orphans of everyone there come to it.

The new file of `header --again` has the name `file_replace` in `lib/files` would give it, `.jp10-` and 19 digits, from the number of the child and the try. The child writes only the try into the page, and `beside_name` works the name out in both. A `FILE.new` is the user's and is never touched.

For `run`, `start_guard` comes back in the parent when all is cleared up, and that process runs the program, by `run_line`. `fork_shell` starts the shell for a tool and for the program: a tool gets a group of its own, and the program stays in the group of `jp10`, with every signal as it was before `jp10` began.

`JP10_NO_GUARD=1` works without a child, for a debugger or `strace`. Then a build that is stopped leaves its folder. With `strace`, use `-f`, and count the calls of each process on their own: `when=` does too.

`self/samples.j10` is the first part of `jp10 time`, whose paper is `docs/papers/profiler.md`: it asks Linux for samples and reads them, one with each `next_sample`. No command uses it yet, so `check.j10` does not. `self/ztest.sh` tests it by records written by hand, with the heap in guard mode too, by real ones, and with `perf_event_open` refused. What a sample's address means is for who calls.

`self/readmap.j10` is the second part: it reads a `.jplmap`, and finds the line, the function and the innermost loop of an address by halves. A search by halves goes wrong without a word where the order is not right, so the order is checked while it reads, and a map that breaks a rule of `LINEMAP.md` is refused with the number of its line. `self/maptest.sh` tests it: on each address of the map of `self/check`, on a map cut off after each byte, and on one with each byte changed.

`self/report.j10` is the third part: `add_sample` counts, and `write_report` writes the report to standard error. The text is made whole first, so with no memory for a part of it nothing is written. Each function has the report in `rbx`. `self/reptest.sh` sets the counts by hand and compares the report to the byte with texts that were held against the paper line by line: after a change to the paper, change them by hand, and do not copy what came out.

## What blocks the most files

Of the 186 files C accepts and that were later before control flow, 134 are programs and 52 libraries. A program's `.s` also has every library function it reaches, so the first construct in the file says little. Taking one more construct at a time, the files whose listing and `.s` could match are:

| With | Programs | Programs, listing only | Libraries |
|---|---|---|---|
| control flow (in) | 10 | 10 | 2 |
| + calls of JP10 functions (in) | 22 | 65 | 4 |
| + `preserve` (in) | 27 | 80 | 6 |
| + `imul`, `fit`, `div` (in) | 64 | 108 | 35 |
| + C calls and `asm` (in) | 74 | 121 | 43 |
| + decimals (in) | 134 | 134 | 52 |

This was read from the source, not run. The first three rows came out exactly.

## Traps

`mov name(` is a call, not a `mov`.

Register numbers in this checker are not the C enum. `rax` is 0, then `rbx`, `rcx`, `rdx`, `rsi`, `rdi`, `rbp`, `rsp`, then `r8` through `r15`.

`cmp a, b` then `jge break` breaks when `b >= a`. `jge { }` skips the block when the condition is true.

`neg` and `fit` are reserved. A local cannot use those names.

`via rdx` is required on many stack-to-stack moves. The checker also rejects a `via` the line does not need.

`start` has no `changes` line. A preserved register must not also be listed in `changes`. A global that is read belongs in `uses`, and one that is written in `changes`, for the function and every caller.

A named result is `returns rax n: i64`. The statement is then a bare `return`, after `mov VALUE, n`. `returns rax i64`, with no name, allows `return 9`. A value that is already in the result register, at the same width, emits no `mov`.

The last `return` emits no `jmp`: `drop_jump` takes it back, and the `.loc` with it when nothing else is on that line.

`idiv` is the signed division and `div` the unsigned one.

A function that calls itself only gets a warning for a register in `changes` that nothing but that call destroys: `preserve` it instead.

`gas_on` is 0 for a listing printed at once, 1 for a `.s` in `gasb`, 2 for a listing in `gasb`.

With `--check` a string takes its number when it is lowered, among the messages: do not number strings ahead.

A path in a message is without the folder `self/check` runs in, as `./jp10` shows it. Do not put scratch in `/tmp`. Do not write `tests/out/` or `/tmp` while `make check` or `make test` runs. `self/scratch/` is gitignored.

`sh self/test.sh` is the gate before every commit that stays under `self/`. It runs `rtest.sh`, `ptest.sh`, `dtest.sh` (the command line, `build` and `run`), `itest.sh` (`make install`), `utest.sh` (`users` and `regs --probes`), `htest.sh` (`header`), `ftest.sh` (every row of `broken.sh` can still be applied), `mtest.sh` (the memory for `self/check.j10`, 1 GB at most), `ltest.sh` (the line map), `vtest.sh` (starting values for structs), `etest.sh` (`else if`), `qtest.sh` (a call in a test), `ntest.sh` (`jp10 notes`), `ktest.sh` (`ask` and `asks`), `xtest.sh` (loops in loops, 5,000 deep, and `div` with decimals), `btest.sh` (`self/check` builds itself, and that copy builds itself again), `stest.sh` (functions that call each other, and two places that are one), `wtest.sh` (what cannot be written), `otest.sh` (what C did before, against C), `ztest.sh` (the samples of `jp10 time`), `maptest.sh` (the line map, read), `reptest.sh` (the report of `jp10 time`), `jtest.sh` (the guardian, a part at a time: `sh self/jtest.sh self/check leaves`; a new part goes into `PARTS` there and `JPARTS` in `self/test.sh`), `gtest.sh` (`jp10 upgrade` and `jp10 asks`), `grid.sh` (every instruction and every jump, and the table they are in), `ttest.sh` (`trap`), `ctest.sh` and `atest.sh`, the last five in parts, 4 at once, which is the default: do not lower it because another agent is testing. It and `broken.sh` lower it themselves when there is little memory: one job for each 2 GB available when they start (`self/jobs.sh`), and the number is printed first. Do not run the two side by side: neither counts what the other will take. A failure while another agent tests too is rerun alone before it counts. The totals are the same for any number of jobs. `sh self/broken.sh` breaks one line at a time, and each has to fail its test (a copy that does not build, or that a time limit stopped, is `NOT TESTED`, a failure, and `self/ftest.sh` holds it to that; a row `152:TEST` is for a mistake that spins or is far too much work, and its copy must end with 152, the limit on its processor time, which without `152:` is `NOT TESTED` too); run it before the last commit of each piece, and after changing a function it names, and report its count. `sh self/fuzz.sh c 3000`, and the same with `math`, `dec` and `vals`, compare random programs, in a few seconds each, and `FUZZ_MODE=check`, `test` or `both` does it with `--check` and in the test build; run them after a change to what a call or an instruction becomes. `sh self/cmdfuzz.sh args`, `run`, `tool` and `file` do it for the command line and the build, and `users`, `probes` and `header` for those three commands. To run the project's own tests with it, build `self/check` and use `JP10=./self/check JP10_QUICK=1 JP10_GO_ON=1 sh tests/run_tests.sh`, which without `JP10_GO_ON=1` stops after the first section with a failure: only what needs `learn` fails. `self/check.j10` must build without a warning: only the count of its notes is there, 30, all functions of `ptree.j10` that `self/parse` needs. `self/ntest.sh` refuses any other note about `check.j10`, `parse.j10` and `read.j10`: a name, a function or a `use` line that is not needed goes. `make check` is for a merge of main or a commit outside `self/`, with the default number of jobs and file descriptors 3 through 255 closed. To push this branch, the gate is enough when only `self/` changed, with `broken.sh` at the end of a piece. `make test` is before the last commit of a slice, any push to main, any tag, and any merge of selfhost into main. A skip is not a pass. The usual skips are the three nasmkit dupe tests. In the gate, a check that cannot run says so through `self/skip.sh` (`has TOOL WHAT`, `not_root WHAT`): it is counted, listed again at the gate's end after `skipped in all`, and with `JP10_NO_SKIP=1` it is a failure. `self/ftest.sh` refuses a script that looks for a tool or for root in another way. With gdb, strace and pkg-config there, and not as root, the gate skips nothing.

Commits are one sentence, plus a why paragraph when it helps. No `Co-Authored-By` line. The author on this branch is Ted, `asmonday.tc@gmail.com`.

A piece that passes its stop is reported and not committed.

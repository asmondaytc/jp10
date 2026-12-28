# The code audit of self/

A plan for after 2.0, of December 24, 2026. The audit has not begun, but two parts of it are done already: step 2, finding names (`7b9be73`), and of step 1 what `jp10 notes` found in `check.j10` (`1b4aa72`). What it calls `./jp10` is `./jp10-seed` from 2.0 on: the names change with the switch, in `drop-c.md`. The last section has what Ted decided.

Decided already: it comes when all features of 2.0 are in. Another agent does it. The output of the translator stays identical. It rewrites `self/` in the language of 2.0, works through `jp10 notes`, puts the parser's state in a few structs, and does what was left for it on the way.

The numbers are of `0cc997d`, before any feature of 2.0, counted by a script outside the project. The features change them, so step 0 counts again. Line numbers move too: the names of the functions hold.

## What has to stay the same

**Everything `self/check` writes,** to the byte, for every file and in all four modes (plain, `--check`, the test build, both):

- the `.s`, the program and its `.jplmap`;
- what `check`, `asm`, `regs`, `regs --probes`, `names`, `where`, `users`, `public`, `header`, `notes`, `asks` and `upgrade` print, on standard output and standard error, with the status;
- the files that are left when a build stops.

**What may change** is `self/check` itself: its source, its size and its speed. And one thing it says: a place that cannot be reached ends in a `trap`, after its message (step 3).

**Two referees:**

1. `./jp10`. It is independent, and has all commands but `jp10 time`. It is not frozen: it catches up with `self/check` at each release from 2.1 on, by the seed rule of `drop-c.md`.
2. **The old `self/check`,** of the commit the audit starts from, built once and kept. It is the only referee for `jp10 time`, and for what the two translators are allowed to say differently. It is no proof by itself: a fault it has, it has.

**A fault found on the way** is written down and reported. Then it is mended **in both translators,** `src/` first, in a commit of its own on each side, with a test. It is never part of a commit of the audit, as it changes the output. The old `self/check` gets the same mending and is built again, or it would be no referee any more.

## How a step is proved

| Proof | What | When |
|---|---|---|
| **The gate** | `sh self/test.sh` | before each commit |
| **The triple** | below | before each commit |
| **Its own code** | below | each commit of a step that says so |
| **`broken.sh`** | every row caught | at the end of each step |
| **`fuzz.sh`** | `c`, `math` and `dec`, 3,000 each, and `cmdfuzz.sh` | at the end of steps 2, 5, 7, 8 and 9 |
| **The benchmark** | `make bench`, on a quiet computer | at the end of each step |
| **The old one** | below | at the end of each step |
| **`make test`** | all of it | at the end of the audit, before a merge into `main` |

**The triple.** `./jp10` builds `self/check`: the first. The first builds the second, and the second the third. All three are the same to the byte, and so are their maps. They are built in the same folder and under the same name, as the folder is in the debug information. The first against the second shows that both translators still agree on the new source, and the second against the third that the new translator, at work, makes itself again. It holds today, on a copy of `0cc997d`, and takes 16 seconds with the building of `./jp10`. For `--check` and the test build, `./jp10` and the first made the same program too.

**Its own code.** Some rewrites give the same instructions, by the papers on them. Then the `.s` of `self/check.j10`, built before and after by `./jp10`, is the same but for what counts lines: `.loc`, the labels `.Ljp10_mapN` and the table of the map. That is a far stronger proof than any test, as it leaves nothing to try. **So a commit has rewrites of this sort only, or none of them.**

**The old one.** A script runs the old and the new `self/check` on every file of the gate, with every command named above, and compares. For `jp10 time` it compares the report made from the same counts (point 2 of the profiler's tests), as two runs never have the same samples.

**`broken.sh` is in the way, and has to be.** It had 423 rows at `0cc997d` and has 1,170 at `37e883c`, and each names a line of a function by its text. A rewrite takes that line away, and `ftest.sh` then says which rows no longer apply.

- A row gets the new line, broken **in the same way**: the same mistake, and the same test that catches it. That is work by hand, and the largest part of some steps.
- A row goes only when its function is gone, or the mistake can no longer be made. The commit says which, and why. The number of rows is in each report.
- The rows are changed in the commit that changes the lines.

**The benchmark** translates fixed programs, so what it shows is the translator's own. Memory over its limit fails. Time from 10% more is a warning, and here a reason to stop and look. The bytes of the assembly must not move at all.

## The steps

Each is one or more commits, and ends with a report to Ted.

| Step | What | Waits for | Its own code |
|---|---|---|---|
| 0 | the start | all of 2.0 in both translators | |
| 1 | `jp10 notes` | notes | changes |
| 2 | finding names | the profiler, and its acceptance example | changes |
| 3 | `trap` | `trap`; the instruction table for one of its places | changes |
| 4 | `ask`, what is left | `ask`, and `upgrade` run on `self/` | the same, but for new tests |
| 5 | tables, and the jump phrases | starting values for structs; the instruction table, all its steps | changes |
| 6 | `else if` | `else if` | **the same** for most |
| 7 | the parser's state, the first half | nothing more | changes |
| 8 | the state of `header.j10` | step 7, and Ted's answer to it | changes |
| 9 | calls in tests | a call in a test | **the same** for a part |
| 10 | the end | | |

Why in this order:

- **What goes is taken out first,** so that nobody rewrites it.
- **Finding names comes early,** as it makes every later run of the gate shorter: `mdedit` takes 7.6 s of processor time in `self/check`, and 0.7 in `./jp10`.
- **Tables before `else if`,** since a chain that becomes a table is no chain any more.
- **The parser's state before the calls in tests.** It is the one step that needs thought in every function it touches, and should not have to be read among a thousand small changes.
- **Calls in tests late:** the most places, the least thought, and lines that every other step moves.

**`self/check` uses no C any more** when the audit starts. That is a piece of its own, before 2.0, with its own paper: `drop-c.md`.

### Step 0: the start

1. The commit is named in the first report. That commit has both translators as they are. Its `self/check` is built and kept, outside the worktree.
2. The triple, the comparison of its own code, and the comparison with the old one, become scripts in shell: `self/triple.sh`, `self/owncode.sh` and `self/oldnew.sh`. The first joins the gate. Each is tried with something wrong: a `self/check` with one line broken has to fail the first and the third, and one changed instruction the second.
3. `broken.sh` and the full gate pass before anything is changed.
4. A new baseline for the benchmark, with "the start of the audit" as its reason. Until then the baseline is of before 2.0, and the features would hide what the audit costs.
5. The numbers of this plan are counted again.

### Step 1: jp10 notes

**First the acceptance examples of the notes paper have to have been found by the tool.** Then `self/check.j10` has, as the trial saw it, 35 notes:

| Kind | Notes | What to do |
|---|---|---|
| function never called | 5: `loading`, `find_lib`, `place_cond`, `known_size`, `loop_state` | out |
| library function unreached | 27 | look, see below |
| library unneeded | 3 | the `use` line out |

- **Unreached is about one program.** `self/parse.j10` and `self/read.j10` use `ptree` and `scan` too, and the gate needs them. A function goes only when none of the three programs reaches it: `jp10 notes` of all three has to list it.
- **A function that is taken out may leave others** that only it called. So `jp10 notes` is run again, until it says nothing new.
- **What stays is written down,** with its reason, in the report. There is no way to silence a note, and none is wanted.
- **Names in `regs` and `stack` that nothing uses** are notes too: `name never used`. In the programs of `self/` there were 36 and 28 before 2.0. They go here. Taking one out of `stack` may make a frame smaller, so its own code changes. Step 9 makes many more.

The output of a program does not depend on any of this. The gate shows it.

### Step 2: finding names

The profiler's first target. On `mdedit` 96% of the time is in `eq`, `find_const`, `find_decl`, `find_shape` and `find_lit`, which go through all names one by one, and `gtk3` has 19,163.

- **It starts when `jp10 time` has shown the five,** on the checkout of `eccec42`.
- `./jp10` has a table for each list, `name_at` in `src/check.c`. The rule that has to hold is **which entry is found when a name is there twice**: the first, as today. A test has two of one name in each list, and one that a library and the program both have.
- **Proof:** the gate, a broken copy that gives the last of two, `jp10 time` before and after in the report, and the benchmark. The memory of the tables counts, and has its limit there.
- **Nothing else is made faster** without `jp10 time` having shown it first.

### Step 3: trap

**The internal errors.** `self/check.j10` has seven messages that begin with `internal error`. They are counted again when the audit starts. All are in the register check:

| Function | What it does not know | |
|---|---|---|
| `jump_bit` | a jump | goes with the instruction table |
| `other_kind` | the twin of a jump | may go with it too |
| the flags after an instruction | the instruction | may go with it too |
| the walk, with one operand | the instruction | |
| the walk, with two | the instruction | |
| the walk of a call | its declaration | |
| the walk of a call | its arguments | |

What the table has not taken keeps its message, and gets a `trap` in the place of the `call exit(1)` after it. So the user reads what it was, and the program stops there with status 132, where a debugger or the line map finds it. **Each is shown to be out of reach first:** who calls it, and what was tested on the way there, in a comment of one line above the `trap`. "It never happened" is no reason: the second translator once found a program that brought `./jp10` to an internal error of its own.

- **Other messages say `This is a bug in jp10` too,** without `internal error`: when `as` refuses a line, when `ld` cannot link, when a header's probe does not run, and when the line map cannot be made. They are about another program that gave an answer nobody expected, so they can be reached, and stay. So does the one of `jp10 upgrade`, from the paper on `ask`.
- **The registers** are then those after the printing. What was in one that `print` destroys is gone, but the message has the names and the lines.
- **`trap` cleans nothing up,** and need not: the guardian of `drop-c.md` removes the work folder.

**The `fit`s that cannot fail.** `self/` has three, and in two the way out never runs:

| Where | Today | Then |
|---|---|---|
| `add_char`, `check.j10` (line 4467 today, 4577 in Ted's note) | `and 0xFF, ch`, `fit ch, byte`, `je { call stop() }`: it would say `out of memory`, which is wrong | `je { trap }` |
| `header.j10`, line 3778 | `je { break }`, with `always fits: it is two digits` beside it | `je { trap }` |

The third, `fit k, err` in `users.j10`, can fail and has a right way out.

**`call stop()` stands 105 times in `check.j10`** and means "out of memory". Each is looked at once: is that what happened there? One that was wrong is a reason to look.

**Proof:** the gate, and a copy for each `trap` with the test before it turned round. It has to end with status 132 in some test. That shows that the test is there and does run.

### Step 4: ask, what is left

The paper on `ask` runs `jp10 upgrade` on the files of `self/`, in a commit of its own. The audit does not do that again. It checks that it is done, and looks at what `upgrade` leaves to a person:

- **The dropped results,** 27 in the count of that paper. For each: does it matter? A `close` of a file that was only read does not, and is `mov ask close(fd), _` with why beside it. A `close` after writing does, as it can be the first to say that the disk is full.
- **A result that is kept and then not looked at well.** The warning only asks that something reads it.
- **`call exit`** stays, by `drop-c.md`, and is not made `ask exit`. There is nothing to do.
- **The `asks` lines** are complete by the checker. Nobody has to read them.

**A result that is now tested is a new way out,** with a message, and `./jp10` has to say the same there. Where it does not test it either, both get the test and the same message: `src/` first, then `self/`, in commits of their own, with a program for which the call fails, by `stopat`. The rest of this step is `_`, which writes the same instructions: its own code is the same.

### Step 5: tables, and the jump phrases

**The instruction table is done by then,** by its own paper, and with it `jump_pairs`, `rel_jumps`, `signed_ops`, `instead_names`, `instead_hints`, and the comparing of names in quotes. The audit finishes what stands beside it:

| Today | Becomes |
|---|---|
| `word_names` and `word_kinds` in `ptree.j10`: what is left of them, the keywords and registers, two lists side by side | one list of `{ name = "rax", kind = 100 }` |
| `type_names` and `type_kinds` in `ptree.j10`, the same | one list of structs |
| `check_code` in `check.j10`: an instruction, then its operands, by turns in one list | one list of `{ op = "movq", rest = "%rsi, %r12" }` |
| lists with one column: `type_words`, `qualifiers`, `harmless`, `header_files`, `keep_order` | stay |

A struct is right where two lists have to be changed together. A list with one column has nothing to gain.

**The jump phrases,** left for the audit by `SLICE3.md`. `jump_condition` in `check.j10` is 284 lines. It writes for `jp10 regs` what a jump means: `n is less than 5`, `n has none of the bits of 5`. Each phrase is three lines of code: which jump, which words, `return`.

```
struct  Phrase { before: reads *u8, between: reads *u8, after: reads *u8 }

data    after_cmp : Phrase[16] = {
            { between = " is " },                       # je
            { between = " is not " },                   # jne
```

- One list for each way the flags were set: by a compare, by `test`, by a result, by `fit`, and the overflow and the "not a number" of any. A jump's `same` is the place in it, so `je` and `jz` have one row.
- **A place that no program reaches** has a row of zeros, and a `trap` for it.
- What stays code is which list it is, and the two texts for `jp` where both values are one.
- `SLICE3.md` has two more: the scan for `via` (66 words), and `has_jump` (68). The table itself saves 587 of its words.
- **`src/` has the same phrases as code,** and keeps them. So the two stay independent, as with the instruction table.

**Proof:** `regs` on the programs of `self/grid.sh`, every instruction with every jump, against `./jp10`; and a copy for each row with one word changed, which has to be caught.

### Step 6: else if

- **27 places have `} else {` with an `if` on the next line.** In 19 the `if` is all there is in the block: that is `else if`, to the letter. The other eight stay, unless reading them says otherwise.
- **7 runs of five or more separate `if`s,** 48 in all, test one value for one constant after another. For each: a table, if every line just sets one thing; `else if`, if no block changes the value that is tested; or it stays.
- **`if y = 0 { mov eq(op, "..."), y }`** below each other, 18 times, is an "or" by hand. That is for step 9.
- **At the end `make` gives no warning** about a chain of five branches. Where it does, a table is what the warning asks for.

**Proof:** for the 19 its own code is the same, as `else if` and `else { if }` write the same. They are a commit of their own. The runs of separate `if`s are another, with the gate.

### Step 7: the parser's state, the first half

`ptree.j10` keeps what it has read in 51 variables, 29 of them public. `reset_tree` has 50 names in its `changes`, and 132 of the 190 functions have at least one. Three functions of `check.j10` that only read a file have 45 each.

**What is done:** they become three structs, each one variable in `data`. The scanner's state comes along.

| Variable | Where | What is in it |
|---|---|---|
| `tree` | `ptree.j10` | what has been read, 49 of the 51: the lists with their counts and their room, the lines of the sections, `is_library`, `prog_name` and so on |
| `tokens` | `scan.j10` | its 18 variables, from `toks` and `ntoks` to `line_room`, and `pos` of `ptree.j10`: how far the parser is |
| `errors` | `ptree.j10` | what a message is made with: `file`, and the buffers `shown`, `arg_buf` and `op_buf` |

`nconsts` is `tree.nconsts` in the code, and `pos` is `tokens.pos`. Nothing else changes, and it is a rewrite by search and replace, one struct after the other: `errors`, `tokens`, `tree`. Each is a commit or more.

**Why three.** A list still says which part it is about. A function that only goes on to the next word has `changes tokens`, and so does not touch what was read. One that makes a text for a message has `changes errors`. What is lost is inside `tree`: the list of `parse_struct` says today that it changes `structs` and `fields`, and so not `funcs`.

**What stays outside:** the tables, which never change (words, types, `class`, `syscall_arg`), and the buffers `info` and `out`. What `check.j10` keeps is not the parser's, and stays.

**Not all of it starts anew for each file.** `reset_tree` sets `tree` and `tokens.pos`. The scanner sets its own part, and `stdin_path`, `stdin_text`, `stdin_n`, `tok_room` and the two of the line buffer live on from file to file. So `tokens` is never set to zero as a whole.

**Then it stops, and reports to Ted.** The question is whether the second half is worth losing the precise lists. The report has: the lists before and after, by length; what a list still says, and what it said before; the time and the memory; and for the second half, how many functions would need the pointer, and how many of them have no register free.

#### The second half, if Ted wants it

A pointer to the `Tree` goes along, and nothing names `tree` any more. `tokens` and `errors` stay as they are: there is only ever one file being read, and one message.

- **The caller makes it:** `read_one` in `check.j10`, one for each file. Today it is read into the same variables again and again, and `snapshot` copies what is needed into a `Prog` before the next. With a `Tree` for each file a `Prog` keeps it. That copy goes, and with it the danger of reading what the next file has written over.
- **The pointer is the last argument, in one register that every function keeps,** and always the same. An argument that is in its register already costs no instruction, so handing it on is free. `rbp` is the one to take: 50 functions of `ptree.j10` have a name in it, and all others of its sort are in more. Those 50 have to get another.

**The contracts say nothing about it then.** What a function changes through a pointer is in no list: only the one who takes the address with `lea` names it. That is the price: a list that is precise is lost, and one that is short has been won in the first half already.

It goes function by function from the leaves up, each commit with the gate passed. `snapshot` goes last.

**Proof, for both halves:** the gate; the dump of the parser in `ptest.sh`; a program with ten libraries, two of which use the same third, in all four modes; and broken copies: a field not set at the start, one that `reset_tree` forgets, `tokens.pos` not set back, and `tokens` set to zero as a whole, which loses what came on standard input. For the first half its own code is nearly the same: only the names of the places differ, so the number of instructions of each function must not change. For the second also `mtest.sh`, as state that stays for each file is memory that stays, and `jp10 time`.

### Step 8: the state of header.j10

`header_run` has 79 variables in its `changes`, and 26 of them are the parser's, which step 7 has made two or three. The others are `header.j10`'s own. They get the same treatment as far as Ted has said yes to it in step 7: a few structs in `data`, by what they are for (the header's functions, its types, its macros, its probes), and not one.

**Proof:** the gate, where `htest.sh` has the headers; `jp10 header` on every library that is installed, the old one and the new; `header --again` on each description file in `lib/`; and the same count of instructions.

### Step 9: calls in tests

`self/` keeps the result of a call 3,467 times. In 1,488 of them an `if` on the very next line tests it. (The paper on calls in a test says 1,463: it counted a little otherwise.) By file: `check` 891, `ptree` 326, `header` 152, `users` 35, `drive` 33, `linemap` 29, `scan` 22.

**Not all of them can go.** The `mov` has to stay where the result is read again:

| | Places |
|---|---|
| the name is not in the function again, or is written first | 1,208 |
| it is read further down, by the text alone. On some of these paths it was written again | 280 |

**The danger is an old value.** If the `mov` goes and the name is read again further down, the checker says `y has no value here`, but only when nothing wrote it before. `y` is mostly one name for every test of a function, so it has an older value, and the program builds and does the wrong thing. So:

- **A script finds the places,** and says for each whether the name is read again before it is written, on any path. It follows the blocks, and does not go by the text alone. What it is not sure of it lists, for a person. It changes nothing by itself.
- **A name that is left without a use goes from `regs` or `stack`** in the same commit, and a register from the `preserve` with it. Then an old value cannot be read by mistake: the name is not there. This is the best test there is, and the checker does it. **So the rewrite goes function by function, and first in those where the name goes away altogether.**

**In the order of proof:**

1. **The result is tested in the register it comes in,** 332 places: `rax`, or `xmm0`. The instructions are the same, so its own code is the same. A commit for each file.
2. **It was moved to another register,** 508, **or to the stack,** 648. The `mov` goes, so the code gets shorter. A commit for each file, the small ones first: `scan`, `linemap`, `drive`, `users`, `header`, `ptree`, and `check` in parts of about 100.
3. **An "or" by hand** becomes one: `if eq(op, "cmp") = 1 || eq(op, "test") = 1 {`. The second is still only called when the first said no.

**What stays a `mov`:** a result that is read again; two results compared with each other; and where the other side of the test is in a register the call destroys, which the checker says.

**Proof:** for 1 its own code. For 2 and 3 the gate, the triple, and the benchmark, which should say less time and not more. And a broken copy for each file: one `mov` taken out where the name is read again, which the gate has to catch. If it does not, the tests do not reach that function, and that is a finding.

### Step 10: the end

1. `jp10 notes` for the three programs: nothing that is not in the list of what stays, with its reason. No warnings.
2. All the proofs of the table, and `make test`.
3. A last report: lines, words, `mov f(...)` that are left, names in `changes`, rows in `broken.sh`, memory, time and size, each before and after.
4. A new baseline for the benchmark, with "the end of the audit" as its reason.
5. **The faults found on the way are mended in both.** `src/` is not frozen after it: the seed rule of `drop-c.md` says what goes into it.
6. `self/HANDOFF.md` says how `self/` is built now, and `PLAN.md` gets its notes.

## What waits for what

| | Steps that wait |
|---|---|
| **`jp10 notes`** | 1, and 10 for the last look |
| **The instruction table** | 5; in 3 the messages of `jump_bit`, `other_kind` and the flags; the runs of `if`s in 6 that compare names of instructions |
| **The profiler** | 2; and the second half of 7 |
| **None of them** | 4, 6 in part, 7, 8, 9 |

As the audit comes after all of 2.0, nothing waits in fact. If one of the three is late, 4, 7 and 9 can go first, in that order.

## For the agent that does it

- **Read first:** `AGENTS.md`, `docs/ai-start.md`, `self/HANDOFF.md`, the reference, and the papers on the features. What `HANDOFF.md` says of traps holds.
- **Where:** in a worktree and on a branch of its own, from `selfhost`. `audit` is taken, by the test audit of December 22. Only `self/` changes, so pushing needs the gate, and `broken.sh` at the end of a step. A fault that is mended in both is the exception: it goes through main, with a full `make test`. Ted says when.
- **Only the language of 2.0.** `./jp10` has to be able to build `self/check`, always, so nothing may be used that it does not have.
- **One sort of change in a commit,** and nothing else that looked wrong on the way. That goes in the report.
- **No fault is mended silently,** and none in one translator alone. Same output means the same wrong output too, until both are mended.
- **Scripts** that stay are in shell or JP10.
- **Stop after each step, and report:** what changed, the numbers before and after, which proofs ran, what was found, which rows of `broken.sh` went.

## What is not in it

- `src/` and `lib/`, but for faults that are mended in both; and `learn`, which stays in C for 2.0.
- New features, new messages, new notes.
- `*u8` where a type would be better: 290 casts in `self/`. That waits for typed lists.
- Making anything faster that `jp10 time` has not shown.

## Decided by Ted

1. **`self/check` without C** comes before 2.0, with its own paper.
2. **Seven internal errors,** counted again during the audit.
3. **The message is printed, and then `trap`.**
4. **The parser's state: the first half only, and in three structs,** `tree`, `tokens` and `errors`, not in one. Then a report on whether the pointer is worth losing the precise lists.
5. **`header.j10` gets the same,** as a step of its own.
6. **Finding names** is part of the audit, as step 2.
7. **A fault is mended in both translators.** C is not frozen, also not after the audit (December 28).
8. **Names in `regs` and `stack` that nothing uses** are a kind of note, in the paper on `jp10 notes`.

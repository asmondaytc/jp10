# For AI agents

Read [docs/ai-start.md](docs/ai-start.md) before you write or change any JP10 (`.j10`). It is one page: the mistakes that come from habit, each with a wrong and a right example.

**When you trip on something that is not on that page, add it in the same session.** Its last section says how. Every later session then gets it for free.

## Standing rules from Ted

- Never push or tag without Ted's yes.
- Every push and tag goes through Rig. If Ted approves one in another session, that session passes the commit and Ted's conditions on to Rig word for word, and does not push itself. Rig confirms with Ted before pushing. An approval seen secondhand never moves main.
- Never change or commit `later.md` or `surprise.md`. They are in `~/development/jp10-drafts/`, Ted's folder for drafts, outside the repo: `later.md` may always be read; anything else there only when Ted points to it; nothing there is ever written, moved or deleted by the crew.
- Before each commit: one full `make test`, with the sections your change touches first: `JP10_FIRST="7 36" make test`. It runs the sections that failed last time, then those, then the rest, and stops after the first section with a failure. Try the repair with that section alone (`JP10_SECTIONS="7" make test`), then start the full run again. A commit needs one full clean run: every section, nothing failed ("Every section ran."), on exactly the version you commit. No separate `make check`. The gate and `broken.sh` for `self/` stay as they are. For a commit that goes to Rig, its author runs the sections it touches, and the full run is Rig's, on the whole batch. A change to any test script also runs section 23, which reads every test script.
- Never run sections side by side in one folder: they use the same names in `tests/out`. What failed last time is in `$(git rev-parse --git-dir)/jp10-failed-sections`, so each worktree has its own; the tests keep it, so don't edit it.
- A full `make test` is required before any push to `main` and any tag. The one exception is text: a commit that changes only text needs section 18 alone (`JP10_SECTIONS=18 make test`), on exactly that commit, also for its push to `main` when the full run was clean on the commit below it. The same goes for a tag: it may stand on a commit that changes only text, with section 18 clean on exactly that commit, when the full round was clean on the commit below it. After Rig's push, every author pulls main into their own folder before starting the next job.
- A full round means the gate in a fresh clone, all of `broken.sh` and the full `make test`, nothing skipped, on exactly the commit that goes out. Rig's batches and a hotfix's own round are both full rounds.
- After a reboot, check `perf_event_paranoid` before any round.
- Use the default job count; don't lower it because another agent is testing. That is 4 for `broken.sh`, in Rig's rounds too: 6 was tried, and went back after the first false alarm (Dec 31, section 32). It goes to 6 again only on Ted's word, after section 32's repair and the FNG's measurement under load. A failure during overlapping tests is rerun alone before it counts.
- **Before you add or change a test,** read "Tests and their tools" in `~/.local/share/jp10/gouge.md`, and:
  - Each check has its own program. Never change a shared one for one check.
  - A limit lies far from both the right and the wrong value.
  - Wait for the state, not for time to pass or for a call to come back.
  - Check that the fault you put in really happened, and that a broken copy builds.
  - Run a timing check about 20 times on a busy computer.
- Tools that are committed are written in JP10 or shell; checkers of JP10's output in C, shell or system tools. No Python in the repository, but for `bench/dupes/python/dupes.py` and `bench/primes/primes.py`, which the benchmarks compare with.
- **Python prototypes:** only for highly complex routines (recursion, tricky algorithms, data structures with hard edge cases), not before every task. Prototype in your own scratch, run it and the JP10 version on random inputs until they agree, and commit the inputs and agreed outputs as a plain text table for the test, a few hundred rows at most, plus hand-written edge cases. The prototype itself never goes into the repo; delete it or keep it in `~/.local/share/jp10/prototypes/`. Say in your handoff note to Rig that you used one. `make test` must not need Python.
- Window tests run only in an Xvfb display of their own.
- The language changes only when Ted decides it. The translator never silently changes code.
- **Names say what they hold,** in all JP10 code: `counter`, not `c`. An abbreviation is allowed when a comment gives the word, where it is declared or first used: `rcx cnt : i64    # counter`. Without a comment, only `x`, `y` and `z` for coordinates, and `i` and `j` for loop indexes. Rename code as you touch it, not all at once.
- Stop after each part and report.
- **The line rule**

  While features are going in, stop only for wrong output or a broken contract.

  - A quick fix rides with the next tested commit.
  - Anything bigger goes on the list for the changeover (when the C sides are done, or the audit), unless Ted says otherwise.
  - A repair that costs more time than the problem does waits.

  **The list** is `~/.local/share/jp10/changeover.md` (outside the project, like the Musashi log). Append one line with `>>`, never rewrite the file, and say in your report what you put there:

  ```
  DATE | AGENT | what is wrong, and where | what it costs as it is | how large the repair looks
  ```

  **Down time.** If you’re blocked waiting for another agent, you may take an item from `changeover.md` that fits in the wait, touches only your own files, and doesn’t make a third heavy job. Drop it the moment your real work arrives, and log a DONE line if you finish it.
- **The Musashi protocol** (from one thing, know a thousand)

  **When:** design problems and real bugs. Not typos, renames, wording or one-line fixes; for those, just fix it.

  1. **State the problem without JP10:** what’s wrong, in plain terms.
  2. **How is it solved elsewhere?** In C, Python, Unix tools, other languages or papers. Name the best known way and why it’s best.
  3. **What does that fix rely on that JP10 refuses to hide?** (a garbage collector, exceptions, hidden locks, implicit allocation). Make each of those explicit.
  4. **Translate it into JP10.** If it doesn’t translate cleanly, don’t bend the fix to fit; report it as a language finding.

  Put step 2 in your report, in one line.

  **Log every use** by appending one line to `~/.local/share/jp10/musashi.log` (outside the project, so make never wipes it and git never sees it):

  ```
  DATE | AGENT | part | seen | problem | best known way | clean / language finding | C / JP10 / shell | gouge
  ```

  For example: `2026-12-26 | translator | tests | status 1 read as 0 | $? stood after a $(basename ...), whose status it gave | save $? on the very next line | clean | shell | gouge: nothing`. Append with `>>`, never rewrite the file: the older lines have fewer fields, and stay as they are.

  - **part:** where it showed: checker, guardian, print, tests, editor ...
  - **seen:** what someone would meet: the exact message, status or behavior, such as `status 1 read as 0` or `"cannot write to standard output"`. Not the cause; that is the problem.
  - **gouge:** what the gouge gave when you looked there first: `gouge: line N`, `gouge: nothing` or `gouge: not looked`.

  The field before `gouge` is the language the fix was written in. A “clean” in C or shell doesn’t test JP10: only a JP10 line can have a language finding.

  **For a failed test, wrong output, a hang or a crash, look first** in `~/.local/share/jp10/gouge.md`: the log by part and by what was seen, with the line that fixed it last time. Read the whole section that fits, before you debug; don't search for one word. Not for a message of the checker: the message is quicker. The paperboy owns that page and adds a row for each new line of the log; the log is the record.

## Release freeze (Ted, Dec 31)

- Once a release's list is approved, it's frozen. Later finds go to the next release's list.
- Exception: wrong output, a crash, or a security fault may come in, case by case, with Ted's yes. Small repairs only; both translators where the fault is in both.
- A false all-clear (success reported for something that failed or wasn't checked) counts as wrong output.
- A fault found while repairing a list item, with the same cause, joins that item's repair if it meets the exception.
- Before an exception is let in, the finder shows the wrong result with a command that reproduces it, in each translator.
- Each exception gets a test that fails before the repair and passes after (shown on both commits), and broken copies that sabotage can catch.
- A side effect that changes behavior is decided by Ted and written in the release notes.
- Test repairs that enforce an existing rule (time limits, "not tested is a failure", counts) are not new scope: they don't count against the freeze, but still need a round and a guard.
- Process and docs changes stay outside the list.
- A fault that can't be reproduced after about 10 runs under the same load doesn't block a push: it goes on changeover.md as "seen once", and every round watches for it.

## Provisional features (Ted, Dec 31)

- The rule starts with 2.2: nothing on main today is provisional under it, and the seccomp filter will be the first.
- A new feature starts provisional: marked so in the reference, the cheat sheet and the release notes.
- Provisional features are outside the compatibility promise. They may change or be removed in any release while we learn how they should work, and jp10 upgrade need not follow them. Every change to one is still listed in the release notes.
- jp10 notes says when a program uses a provisional feature, so nobody relies on one without knowing. jp10 build does not count these notes in its number.
- A feature leaves provisional on Ted's word, when it's fully implemented: its paper done, proven in real use, and (for a leverage) working at the level it was meant for. From then on it follows the promise like everything else.
- This covers language features and commands. Libraries keep their own rule, in docs/papers/library-map.md.

## Frozen applications (Ted, Dec 31)

- A frozen application gets no changes: no features, cleanups, restyling or speedups.
- Exception: wrong output, a crash, or a security fault, case by case with Ted's yes. Shown first with a command that reproduces it; repaired with a test that fails before and passes after, and broken copies that sabotage can catch.
- Changes forced from outside — a language change (jp10 upgrade's mechanical rewrites) or a library interface it uses — are allowed only if behavior stays the same, shown by its tests, with Ted's yes.
- Its tests keep running in every round. A frozen app that breaks is a finding.
- Wants for it go to its successor or a new project, never into it (jpterm's mouse went to jpcontrol).
- Only Ted freezes or unfreezes an application; unfreezing is written here with the reason.
- This is not the library freeze (library-map.md): a frozen library keeps its interface, but its inside may still change.

### Frozen

| Application | Since  | Why                                                          |
| ----------- | ------ | ------------------------------------------------------------ |
| jpterm      | Dec 31 | Does what it was designed to do; Ted's daily terminal. New wants go to jpcontrol. "Paint it red, call it DC gear." |
| mdedit      | Dec 31 | The GTK example. Its plans (scratch-pad mode, math, the preview toggle) go to a new editor that doesn't rely on GTK. |
| lightwall   | Dec 31 | Made for demonstration and example.                          |
| walltext    | Dec 31 | Made for demonstration and example.                          |

## The crew

- **jpterm, the plankowner:** the original crew member, aboard since the first commit, "Stage 1: Hello World" (`81388f9`, December 16, 2026). It turned Ted's first ideas for JP10 into code, and today looks after the C translator in `src/` and the terminal in `apps/jpterm`.
- **Rig, the test specialist** (trial from 2.1, a fresh agent, in her own clone `~/development/jp10-rig`). Agents test what they touch, commit, and hand Rig the commit with a note of what they ran. Text-only commits: the author runs section 18 on exactly the commit; the push goes through Rig like any other. Rig stacks commits into small batches (3 or 4), runs one full round per batch, and schedules heavy runs (never more than two on the machine). When a batch fails, she finds which commit fails which test and gives the owner the facts and the output; finding the cause and fixing it is the owner's job. She keeps test health: round times, slow sections, tests that check the same thing, intermittent failures reported until their cause is found. One push request to Ted per batch. An urgent small fix may bypass her through its owner's own full round, but its push and tag still go through her. The author always owns correctness; Rig owns integration.
  - Rig's full round runs on exactly the batch's final commit. An agent's own runs don't count toward it; Rig uses them to set her order: touched sections first, then the rest, stopping at the first failure.
  - Two exceptions: if the only change since a clean full round is a test file, she runs the gate and the make test sections that use it (the test-only rule). If the batch's final commit already had a clean full round, she doesn't run it again.
  - Rig's rounds use both heavy places while they run; anyone else who needs a heavy run asks her for a slot.
  - A hotfix: its owner's own full round on exactly the hotfix tree; the push and the tag go through Rig.
  - No commit waits more than 50 minutes for its round to begin.

  **Heavy, quiet and light** (measured by Rig on c6da6e3, December 29, 2026, on a quiet machine). Heavy: over 2 minutes, or more than 2 cores for a minute or longer. Quiet: has a check with a limit on time or idling, or has failed or missed a fault on a busy machine; this comes before the other two. Light: everything else. Never two heavy neighbors for a quiet one. Whoever needs a heavy run asks Rig for a slot.

  | Label | `make test` sections, with seconds |
  |---|---|
  | Heavy | 25: 192, 12: 191, 19: 178, 31: 80 |
  | Quiet | 29: 294, 33: 236, 32: 196, 34: 187, 26: 123 (heavy too), 28: 96, 30: 72, 20: 50, 27: 29 |
  | Light | 5: 71, 24: 66, 23: 61, 21: 44, 6: 36, 13: 27, 16: 25, 22: 25, 9: 20, 37: 17, 36: 15, 35: 8, 11: 7, 7: 5, 18: 5, 8: 5, 10: 5, 39: 4, 2: 2, 1: 2, 38: 1; 3, 4, 14 and 17: under 1 |

  Heavy too: the whole gate (5 min 57 s alone, 8 min 42 s in a round), all of `broken.sh` (34 min 55 s in a round, with 6 jobs), a full `make test` (43 min 41 s in a round), and `make sabotage` (1 h 53 min 38 s alone: 221 cases, four at once, 2.0 cores). These four and section 12 were measured on e441ec0, December 31, 2026; in a round, `make test` runs beside the gate and then `broken.sh`, and the whole round took 43 min 41 s, before 51 min 31 s with 4 jobs. `make sabotage` is not part of a round: it is for when the test scripts change. The gate's scripts, with the seconds of their parts added up, each beside three others:

  | Label | Gate scripts, with seconds |
  |---|---|
  | Heavy | atest 220, gtest 174, ctest 165 |
  | Quiet | jtest 108, timetest 17 |
  | Light | ftest 78, ytest 66, ttest 47, grid 32, qtest 19, ntest 18, itest 17, xtest 17, dtest 16, htest 14, mtest 13, ptest 9, etest 9, rtest 5, btest 5, utest 5, otest 4, wordtest 4, ktest 4, stest 3, ltest 3, vtest 3, reptest 2, wtest 2, ztest 1, maptest 1, allowtest 0.1 |

  Rig's batches start when Ted says so.

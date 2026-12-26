# For Claude Code

@AGENTS.md
@docs/ai-start.md

## Standing rules from Ted

- Never push or tag without Ted's yes.
- Never change or commit `bits`, `bits.j10`, `later.md` or `surprise.md` in the root folder.
- `make check` before each commit. `make test` before a part's last commit.
- A full `make test` is required before any push to `main`, any tag, and any merge of `selfhost` into `main`. Pushing the `selfhost` branch needs the gate (and `broken.sh` at a piece's end) when only `self/` changed.
- Use the default job count; don't lower it because another agent is testing. A failure during overlapping tests is rerun alone before it counts.
- Tools that are committed are written in JP10 or shell; checkers of JP10's output in C, shell or system tools. No Python in the repository.
- Window tests run only in an Xvfb display of their own.
- The language changes only when Ted decides it. The translator never silently changes code.
- Stop after each part and report.
- **The Musashi protocol** (from one thing, know a thousand)

  **When:** design problems and real bugs. Not typos, renames, wording or one-line fixes; for those, just fix it.

  1. **State the problem without JP10:** what’s wrong, in plain terms.
  2. **How is it solved elsewhere?** In C, Python, Unix tools, other languages or papers. Name the best known way and why it’s best.
  3. **What does that fix rely on that JP10 refuses to hide?** (a garbage collector, exceptions, hidden locks, implicit allocation). Make each of those explicit.
  4. **Translate it into JP10.** If it doesn’t translate cleanly, don’t bend the fix to fit; report it as a language finding.

  Put step 2 in your report, in one line.

  **Log every use** by appending one line to `~/.local/share/jp10/musashi.log` (outside the project, so make never wipes it and git never sees it):

  ```
  DATE | AGENT | problem in a few words | best known way | clean / language finding | C / JP10 / shell
  ```

  For example: `2026-12-25 | translator | test hit time limit counted as caught | a timeout is a failure | clean | shell`. Append with `>>`, never rewrite the file.

  The last field is the language the fix was written in. A “clean” in C or shell doesn’t test JP10: only a JP10 line can have a language finding.

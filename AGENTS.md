# For AI agents

Read [docs/ai-start.md](docs/ai-start.md) before you write or change any JP10 (`.j10`). It is one page: the mistakes that come from habit, each with a wrong and a right example.

**When you trip on something that is not on that page, add it in the same session.** Its last section says how. Every later session then gets it for free.

## Standing rules from Ted

- Never push or tag without Ted's yes.
- Never change or commit `later.md` or `surprise.md` in the root folder.
- Before each commit: one full `make test`, with the sections your change touches first: `JP10_FIRST="7 36" make test`. It runs the sections that failed last time, then those, then the rest, and stops after the first section with a failure. Try the repair with that section alone (`JP10_SECTIONS="7" make test`), then start the full run again. A commit needs one full clean run: every section, nothing failed ("Every section ran."), on exactly the version you commit. No separate `make check`. The gate and `broken.sh` for `self/` stay as they are.
- Never run sections side by side in one folder: they use the same names in `tests/out`. What failed last time is in `$(git rev-parse --git-dir)/jp10-failed-sections`, so each worktree has its own; the tests keep it, so don't edit it.
- A full `make test` is required before any push to `main`, any tag, and any merge of `selfhost` into `main`. Pushing the `selfhost` branch needs the gate (and `broken.sh` at a piece's end) when only `self/` changed. The one exception is text: a commit that changes only text needs section 18 alone (`JP10_SECTIONS=18 make test`), on exactly that commit, also for its push to `main` when the full run was clean on the commit below it.
- Use the default job count; don't lower it because another agent is testing. A failure during overlapping tests is rerun alone before it counts.
- Tools that are committed are written in JP10 or shell; checkers of JP10's output in C, shell or system tools. No Python in the repository.
- Window tests run only in an Xvfb display of their own.
- The language changes only when Ted decides it. The translator never silently changes code.
- Stop after each part and report.

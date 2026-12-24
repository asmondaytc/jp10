# For AI agents

Read [docs/ai-start.md](docs/ai-start.md) before you write or change any JP10 (`.j10`). It is one page: the mistakes that come from habit, each with a wrong and a right example.

**When you trip on something that is not on that page, add it in the same session.** Its last section says how. Every later session then gets it for free.

## Standing rules from Ted

- Never push or tag without Ted's yes.
- Never change or commit `bits`, `bits.j10`, `later.md` or `surprise.md` in the root folder.
- `make check` before each commit. `make test` before a part's last commit, and before any push or tag. Use `JP10_JOBS=4`.
- Tools that are committed are written in JP10 or shell; checkers of JP10's output in C, shell or system tools. No Python in the repository.
- Use the default job count; don't lower it because another agent is testing. A failure during overlapping tests is rerun alone before it counts.
- Window tests run only in an Xvfb display of their own.
- The language changes only when Ted decides it. The translator never silently changes code.
- Stop after each part and report.

# The benchmarks

Each folder is one benchmark: `run.sh` runs it and says in its first lines what it measures and what it needs, and `RESULTS.md` has the last numbers. Run one with nothing else running.

- `bench/dupes` needs nasmkit: it compares JP10's `dupes` with nasmkit's, which `run.sh` finds through `NASMKIT_DUPES`, or as `dupes` in `PATH`. Without it, it stops and says so.
- `bench/dupes` and `bench/primes` also compare with Python, so each has a Python file. These two are the only ones in the project.

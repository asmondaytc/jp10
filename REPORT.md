# JP10 stage 9: final report

Dec 20, 2026

Stage 9 adds four libraries written in JP10 (files, sort, strbuf, hash, and `bytes_equal` in strings), `jp10 users`, `jp10 public` with the public list, and `dupes`, written in JP10 against nasmkit's. Since the benchmark it also has `sort_records` with a list of keys, and `rol` and `ror` in the language. The appendices hold dupes.j10's source and every public declaration.

## The tests

`JP10_NO_SKIP=1 make test`, with nasmkit's dupes in `NASMKIT_DUPES`: **1,550 passed, 0 failed, 0 skipped** (the last run, after the "no memory" tests). Nothing is skipped: with `JP10_NO_SKIP=1` a skip counts as a failure.

What stage 9 added to them:

- Each library is checked against something independent: the walk against `find` on a difficult folder, `file_info` against `stat`, `path_match` against `fnmatch`, sorting against C's `qsort` (every kind, 15 ways for records, 3 of them with several keys; 0 to 1,000 items in 7 patterns, then a million in under 3 s), `strbuf` against a C model over 100,000 steps with guard bytes, the hash against an XXH64 in C checked against the published values.
- dupes against an answer worked out with `find`, `cmp` and `awk` alone, and byte for byte against nasmkit's `dupes -j 1` (standard output, standard error, status): the difficult folder with 7 sets of options in the normal, junk and `--check` builds and a build where every hash is 0 or 1; 60 random folders; 6,000 random sets of options. dupes exits with 3 if it has not given back all its memory.
- `jp10 users` finds every use and no false ones; the public list refuses a change without a note, and `make public-list` cannot get round it.
- Broken copies are caught: a sort that loses one item, a walk that stops at the first folder it cannot read, a hash that skips the last bytes, text that forgets its zero byte.
- `rol` and `ror`: 1,084 cases against C in the agreement programs, every type and count, the processor's rule for large counts; two refusals; `--check` on a count too large; their forms.
- The docs: each library has a whole program in `docs/reference.md` that is built, run and compared with its output.
- "No memory": `tests/nomem/nomem.j10` runs under `ulimit -v 65536`. Sorts too large for the limit give -12 and leave the list as it was; with the heap used up, the sorts, strbuf, the walk, `path_join` and `file_read_all` say so and change nothing; given the memory back, each works.
- `hash_file` on a 20 MB file that grows while it is read gives `FILE_CHANGED`.

## The benchmark

AMD Ryzen 5 5600X, Linux 7.3.6, gcc 16.2.0, Python 3.14.11. Data in memory (`/dev/shm`), so the disk is not measured; every program must print exactly what JP10's dupes prints before it is timed. Median of 10 runs (5 for large), one thread each. Peak memory is the kernel's count, from a launcher with no C library. `python3 bench/dupes/run.py` gives it all again (results in `bench/dupes/RESULTS.md`).

### dupes

| | JP10 | nasmkit | C++ -O2 | Python (hashlib SHA-256) | nasmkit, all 12 threads |
|---|---|---|---|---|---|
| start-up (an empty folder) | 0.24 ms | 0.33 ms | 1.53 ms | 13.3 ms | 0.65 ms |
| small: 40,000 files of 0-8 KiB | 321 ms | 259 ms | 294 ms | 533 ms | 71 ms |
| mixed: 8,000 files, 690 MiB | 130 ms | 104 ms | 114 ms | 271 ms | 33 ms |
| large: 24 files of 64 MiB | 335 ms | 307 ms | 300 ms | 945 ms | 88 ms |
| peak memory, small / mixed / large | 7.1 / 1.6 / 0.1 MiB | 12.9 / 3.8 / 2.0 MiB | 15.9 / 9.1 / 8.0 MiB | 36.1 / 22.9 / 19.0 MiB | 12.0 / 4.7 / 2.4 MiB |
| program file (stripped) | 52 KiB (38) | 129 KiB (78) | 73 KiB (63) | 8.7 KiB script | |
| with what it needs to run | 0.05 MiB | 0.13 MiB | 13.6 MiB | 22.2 MiB | |
| lines of code | 1,369; 6,421 with its 7 libraries | 1,781; 9,038 with its library files | 216 | 215 | |

nasmkit's file is the whole app: it also deletes, links, asks (-D, -L, -i) and runs threads. C++ and Python are report mode only.

**How JP10 got here.** At the first run JP10 took 465, 166 and 335 ms. Then:

| JP10 | small | mixed | large |
|---|---|---|---|
| first run | 465 ms | 166 ms | 335 ms |
| `sort_records` with a list of keys | 322 ms | 136 ms | 359 ms * |
| `rol` in the hash | 321 ms | 130 ms | 335 ms |

\* That run was about 6% slower for every program on large (nasmkit 288 to 306 ms): large has almost nothing to sort.

**Where it spends its time now** (a copy that reads the clock between its stages):

| Stage | small | mixed | large |
|---|---|---|---|
| walking the folders | 63 ms (19%) | 28 ms (21%) | 0.1 ms |
| sorting, all but by group | 33 ms (10%) | 5 ms (4%) | 0.1 ms |
| sorting by group (every file, also those in no group) | 17 ms (5%) | 3 ms (2%) | 0 |
| hashing | 197 ms (60%) | 58 ms (45%) | 208 ms (65%) |
| comparing byte by byte | 12 ms (4%) | 32 ms (24%) | 111 ms (32%) |
| the report, matching, giving memory back | 3 ms | 2 ms | 0 |

**What is still slower, and why.** Against nasmkit, small is 1.24x, mixed 1.25x and large 1.09x.

- Hashing on small is mostly system calls: `hash_file` calls `fstat` twice for each file, for `FILE_CHANGED`. Measured in a copy (`bench/dupes/fstat.py`): without them small takes 283 ms instead of 321, mixed 130 instead of 135, large 342 instead of 345. Leaving them out only for the first 4,096 bytes, which always take one read, saves nearly all of it (281 ms). That would lose `FILE_CHANGED` for a file read in one go: a file changing while dupes reads it would no longer be reported, and a file whose size changed since the walk would not be noticed there. No wrong group could come of it, because files are grouped only after the byte-by-byte compare, which reads both again. nasmkit does no such check at all. **Decided and done since:** `hash_file` checks only files that take more than one read, so dupes' times above, measured before, would be about 40 ms lower on small (281 ms in the copy); the benchmark has not been run again. What can be missed is in its comment and in docs section 21.
- Sorting by group still sorts the files that are in no group (17 ms on small); nasmkit's compare skips them.
- `sort_i64`, `sort_u64` and `sort_f64` now go through the list of numbers too: 10 to 25% slower on a million items than before (i64, random: 161 to 198 ms).

**The hash in memory**, 1 GiB: JP10 17.1 GB/s (8.9 with two shifts and an `or` for each rotate), C++ -O2 12.6, nasmkit's assembly 17.2 (its own benchmark).

### primes

The primes below 20 million with a table and two loops, written the same plain way in each (`sh bench/primes/run.sh`; results in `bench/primes/RESULTS.md`). The loops stay as written, on purpose.

| | time | peak memory | start-up | program file | lines of code |
|---|---|---|---|---|---|
| JP10 | 38 ms | 19.1 MiB | 0.16 ms | 17 KiB | 72 |
| C -O2 | 21 ms | 20.7 MiB | 0.43 ms | 16 KiB | 40 |
| C without vectors or built-ins | 25 ms | 20.6 MiB | 0.43 ms | 16 KiB | 40 |
| Python | 1,738 ms | 31.4 MiB | 9.96 ms | 1 KiB script | 27 |

JP10 is slower than C because its counting loop branches on every byte where gcc does not (5 ms), and compares `n` in memory (2 to 3 ms); the rest, about 7 ms, is likely the byte-at-a-time zeroing and loops tested at the top.

## Things to try by hand

- `tests/dupes` on a real disk, cold, with and without `-v`, against nasmkit's `dupes -j 1`: the tests use memory and small folders.
- dupes on a folder that changes while it runs (copy files into it): files larger than 64 KiB that change should be reported as "File changed while being read", with status 1; smaller ones are taken as read; none should be put in a wrong group.
- dupes on `/proc` or `/sys`, where sizes lie: no group should come of it.
- In Lite XL: open `tests/dupes.j10`, step into `sort_records` and `hash_file` with F9 and Shift+F10, and watch a `rol` in `lib/hash.j10` turn a value in the register panel's lights.
- `jp10 users sort_records` over your own folders, and `jp10 users --check SORT_DOWN`.
- Change a public declaration in a library of `lib/` without a note: `make test` and `make public-list` should both refuse it; add a note and both pass.
- Read `docs/reference.md` sections 18 to 21 as someone new to them.

## What the tests do not cover

- Files that change while dupes reads them: `FILE_CHANGED` is tested through `file_read_all` and `hash_file` while another process writes the file, not inside a dupes run. A change to a file `hash_file` reads in one go is not noticed, by design.
- A real disk, a cold page cache, slow or network file systems, and running out of memory or file descriptors halfway through a walk or a sort. "No memory" is tested by using the heap up before a call (`tests/nomem`), not by running out in the middle of one, and file descriptors not at all.
- `/proc`, `/sys` and other file systems whose sizes are not true.
- dupes' `-D`, `-i`, `-L` and `--hash sha256`: parsed and refused, not done. Threads.
- Two runs of dupes on one folder at the same time.
- The places where the tests skip nasmkit because of its hard-link bug (a path named twice); dupes itself is tested there against the answer script. Both exceptions come out when nasmkit is fixed.
- The benchmark is not part of `make test`; its numbers depend on the machine.
- `docs/reference.md`'s `findcheck` example lists `lib/*_check.j10`; a new guard-mode twin changes its output, and the test then says so.

## Left before the push of 1.1

The next release is 1.1, not 1.0.2, because it adds to the language (`rol` and `ror`, `offsetof`, `reads` pointers in more places).

- The other AI's findings.
- The note in `sort.j10`: take out the Changes note for `sort_records`, as sort was never released; then `make public-list`.
- nasmkit's fix of its hard-link bug, then its two exceptions out of the tests.

## Appendix A: tests/dupes.j10

```
######################################################################
##  dupes: find files with identical contents
######################################################################
# Stage 9's target: the report mode of nasmkit's dupes (apps/dupes), with
# one thread.  Same options, same output, byte for byte.  Deleting,
# linking, the full-screen chooser and SHA-256 are not in this version:
# their options are checked as nasmkit checks them, then refused.
#
# Cheapest test first, reading as little as it can: files are grouped by
# size, and only files that share a size are opened, for a hash of their
# first 4096 bytes; only those that share that too are hashed whole; and
# only those whose whole hashes agree are compared byte by byte, so a
# hash collision can never put two different files in one group.  Each
# step sorts the files by (state, size, h1, h2) and looks at runs of
# equal keys: a file alone in its run cannot have a copy.  Hard links are
# one file under several names.  Symbolic links are not followed.
program dupes
use print
use strings
use heap
use arena
use files
use sort
use hash

const   HEAD       = 4096              # the first hash covers this much
        CHUNK      = 65536             # bytes read at a time when comparing
        NOPTIONS   = 18
        HELP_LINES = 37
        # File.state; candidates sort first
        CANDIDATE  = 0                 # may still have a copy
        UNIQUE     = 1                 # no other file like it
        LINK       = 2                 # another name (hard link) of a file
        UNREADABLE = 3                 # could not be read
        REPEAT     = 4                 # the same path found twice: ignored
        # the three steps: what makes a run, and what is done with it
        BY_SIZE    = 1                 # same size: hash the first HEAD bytes
        BY_HEAD    = 2                 # and the same h1: hash the whole file
        BY_WHOLE   = 3                 # and the same h2: compare byte by byte
        # what an option takes
        FLAG       = 0
        SIZE       = 1
        NUMBER     = 2
        WORD       = 3
        CHOICE     = 4
        HELP       = 5
        # the options, in the order of the tables below
        O_MIN      = 0
        O_EMPTY    = 1
        O_NAME     = 2
        O_DEPTH    = 3
        O_HIDDEN   = 4
        O_PORCELAIN = 5
        O_QUIET    = 6
        O_VERBOSE  = 7
        O_JOBS     = 8
        O_HASH     = 9
        O_DELETE   = 10
        O_CHOOSE   = 11
        O_LINK     = 12
        O_KEEP     = 13
        O_PREFER   = 14
        O_DRY      = 15
        O_YES      = 16
        O_HELP     = 17

struct  File {
            path:  *u8                 # in the arena, with a zero byte
            prim:  *u8                 # the path of its first name: its own, or
                                       # for a hard link the name it belongs to
            size:  i64
            dev:   u64
            ino:   u64
            h1:    u64                 # hash of the first HEAD bytes
            h2:    u64                 # hash of the whole file
            state: u64                 # CANDIDATE ... REPEAT
            group: u64                 # 1, 2 ...: in that group; 0: in none
            order: u64                 # group - 1, so files in no group sort last
            err:   i64                 # an error to report after this step, or 0
        }
        Options {                      # what the options said; start sets the two
                                       # that do not start at 0
            min_size:    i64           # -m, -z; 1 at first
            depth_limit: i64           # -d; -1 at first: no limit
            name_glob:   *u8           # -n
            skip_hidden: i32           # -s
            porcelain:   i32           # -p
            quiet:       i32           # -q
            verbose:     i32           # -v
            use_sha:     i32           # --hash sha256: not in this version
            want_delete: i32           # -D, -i and -L: not in this version
            want_choose: i32
            want_link:   i32
            dry_run:     i32           # --dry-run
            say_yes:     i32           # --yes
            nprefer:     i64           # how many -K
        }
        Group {
            size:  i64                 # bytes in each file
            count: i64                 # how many different files
            first: i64                 # its first item in files
            total: i64                 # its items in files, hard links included
            waste: u64                 # (count - 1) * size
            path:  *u8                 # its first file's path
        }

data    long_names  : reads *u8[NOPTIONS] = { "min-size", "empty", "name", "depth",
            "skip-hidden", "porcelain", "quiet", "verbose", "jobs", "hash",
            "delete", "interactive", "link", "keep", "prefer", "dry-run", "yes",
            "help" }
        short_names : u8[NOPTIONS] = { 'm', 'z', 'n', 'd', 's', 'p', 'q', 'v', 'j', 0,
            'D', 'i', 'L', 'k', 'K', 0, 0, 'h' }
        takes       : u8[NOPTIONS] = { SIZE, FLAG, WORD, NUMBER, FLAG, FLAG, FLAG,
            FLAG, NUMBER, CHOICE, FLAG, FLAG, FLAG, CHOICE, WORD, FLAG, FLAG, HELP }
        help_lines  : reads *u8[HELP_LINES] = {
            "usage: dupes [options] [DIR|FILE ...]",
            "Find files with identical contents below each DIR (default: the current",
            "folder) and report them, most space wasted first.",
            "",
            "Options:",
            "  -m, --min-size=SIZE      only files of at least SIZE bytes (10k, 2M, 1G); default 1",
            "  -z, --empty              include empty files (all empty files are identical)",
            "  -n, --name=GLOB          only files whose name matches GLOB ('*.jpg', 'IMG_????.*')",
            "  -d, --depth=DEPTH        go at most DEPTH folders down (0: only the files named",
            "                           or those in the folders named)",
            "  -s, --skip-hidden        skip hidden files and folders (names starting with '.')",
            "  -p, --porcelain          machine-readable: one line per file, \"GROUP SIZE PATH\"",
            "  -q, --quiet              only the summary",
            "  -v, --verbose            also statistics on stderr (files, hard links, bytes read)",
            "  -j, --jobs=N             hash and compare with N threads (default: one per CPU;",
            "                           -j 1 for a spinning hard disk, where parallel reads seek)",
            "      --hash=xxh64|sha256  xxh64 (default, fast) or sha256 (for comparison; same results)",
            "  -D, --delete             delete the extra copies, keeping one file of each group",
            "  -i, --interactive        choose on a full screen which copies to delete or link",
            "  -L, --link               replace the extra copies with hard links to the one kept",
            "                           (frees the space, every name stays; same file system only)",
            "  -k, --keep=oldest|newest|shortest|first",
            "                           which copy to keep (default oldest)",
            "  -K, --prefer=DIR         prefer keeping copies inside DIR (up to 16 times)",
            "      --dry-run            show the plan and stop",
            "      --yes                do not ask (for scripts)",
            "  -h, --help               show this help and exit",
            "",
            "Without -D, -i or -L nothing is changed on disk. With them the plan is",
            "always shown first, then you are asked (unless --yes). Just before a copy",
            "is removed it is checked again: it must still be the same file, unchanged",
            "since the scan, with the same bytes as the copy kept. Anything else is",
            "left alone.",
            "Files are compared by size, then by a hash of their start, then of all of",
            "their contents, and finally byte by byte. Hard links count as one file.",
            "Symbolic links are not followed.",
            "Exit status: 0, 1 if a file or folder could not be read, 2 a bad option." }
        units       : reads *u8[6] = { "KiB", "MiB", "GiB", "TiB", "PiB", "EiB" }
        here        : u8[2] = { '.', 0 }      # the current folder, when none is named
        # the keys of each sort: where each is in the record, and its
        # kind; the first decides, the next only between equals
        by_inode    : i64[6] = { offsetof(File, dev),   SORT_U64,
                                 offsetof(File, ino),   SORT_U64,
                                 offsetof(File, path),  SORT_TEXT }
        by_key      : i64[8] = { offsetof(File, state), SORT_U64,
                                 offsetof(File, size),  SORT_I64,
                                 offsetof(File, h1),    SORT_U64,
                                 offsetof(File, h2),    SORT_U64 }
        by_group    : i64[8] = { offsetof(File, order), SORT_U64,   # files in no group last
                                 offsetof(File, prim),  SORT_TEXT,
                                 offsetof(File, state), SORT_U64,
                                 offsetof(File, path),  SORT_TEXT }
        by_waste    : i64[4] = { offsetof(Group, waste), SORT_U64 + SORT_DOWN,
                                 offsetof(Group, path),  SORT_TEXT }
        # the command line, and the folders and files it names
        nargs       : i64 = 0
        args        : **u8 = 0
        roots       : **u8 = 0         # from the heap
        nroots      : i64 = 0
        # what was found
        files       : *File = 0        # from the heap, doubled when full
        nfiles      : i64 = 0
        room        : i64 = 0          # files it has room for
        groups      : *Group = 0       # from the heap
        ngroups     : i64 = 0
        last_group  : u64 = 0          # group numbers handed out
        errors      : i64 = 0          # files and folders that could not be read
        links       : i64 = 0          # extra names of a file: hard links
        repeats     : i64 = 0          # paths found twice
        bytes_read  : i64 = 0          # bytes hashed, for -v
        bad_path    : *u8 = 0          # same_content: the file it could not read

buffers options     : Options
        paths       : Arena            # every path, until the end
        walk        : Walk
        info        : FileInfo
        short_name  : u8[3]            # "-m", for a message
        bufa        : u8[CHUNK]
        bufb        : u8[CHUNK]

text    usage_line  = "usage: dupes [options] [DIR|FILE ...]   (dupes -h: help)\n"

functions
    # ---- the options ----
    usage_fail()                       # the usage line, then exit 2
        returns never
    fail(rdi message: reads *u8)       # "dupes: MESSAGE", the usage line, exit 2
        returns never
    fail_option(rdi name: reads *u8, rsi n: i64, rdx why: reads *u8)
        returns never                  # "dupes: option NAME WHY", NAME n bytes
    fail_value(rdi name: reads *u8, rsi n: i64, rdx value: reads *u8, rcx why: reads *u8)
        returns never                  # "dupes: option NAME: 'VALUE' WHY"
    show_help()
        returns never
    parse_size(rdi s: reads *u8, rsi out: *u64)
        returns rax i32                # 0, or -1: not a size
        changes rcx, rdx, r8, r9, r11
    parse_number(rdi s: *u8, rsi out: *u64, rdx name: *u8, rcx n: i64)
        changes rax, rcx, rdx, rsi, rdi, r8-r11
    apply(rdi index: i64, rsi value: *u8, rdx name: *u8, rcx n: i64)
        changes rax, rcx, rdx, rsi, rdi, r8-r11
        changes options
    is_prefix(rdi name: reads *u8, rsi n: i64, rdx word: reads *u8)
        returns rax i64                # 2: WORD is exactly the n bytes at NAME;
                                       # 1: it starts with them; 0: neither
        changes rcx, r8
    find_long(rdi name: *u8, rsi n: i64)
        returns rax i64                # the option; -1: none; -2: more than one
        changes rcx, rdx, rsi, rdi, r8
        uses    long_names
    list_ambiguous(rdi name: *u8, rsi n: i64)   # " --a --b": what NAME starts
        changes rax, rcx, rdx, rsi, rdi, r8-r11
        uses    long_names
    long_option(rdi arg: *u8, rsi next: i64)
        returns rax i64                # the argument after it
        changes rcx, rdx, rsi, rdi, r8-r11
        changes options
        uses    long_names, takes, nargs, args
    short_options(rdi arg: *u8, rsi next: i64)
        returns rax i64                # the argument after them
        changes rcx, rdx, rsi, rdi, r8-r11
        changes options, short_name
        uses    short_names, takes, nargs, args
    parse_options()
        changes rax, rcx, rdx, rsi, rdi, r8-r11
        changes options, short_name, nroots
        uses    long_names, short_names, takes, nargs, args, roots

    # ---- finding the files ----
    complain(rdi path: reads *u8, rsi err: i64)    # "dupes: PATH: words"
        changes rax, rcx, rdx, rsi, rdi, r8-r11
        changes errors
    out_of_memory()
        returns never
    add_file(rdi path: reads *u8)
        changes rax, rcx, rdx, rsi, rdi, r8-r11
        changes files, nfiles, room, paths
        uses    info
    consider(rdi path: reads *u8, rsi kind: i64, rdx depth: i64)
        returns rax i32                # 1: do not go into this folder
        changes rcx, rdx, rsi, rdi, r8-r11
        changes files, nfiles, room, paths, info, errors
        uses    options
    scan_root(rdi root: reads *u8)
        changes rax, rcx, rdx, rsi, rdi, r8-r11
        changes files, nfiles, room, paths, info, errors, walk
        uses    options

    # ---- sorting: stable, by a list of keys ----
    by_keys(rdi keys: reads *i64, rsi n: i64)  # the files, by n keys
        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0, xmm1, xmm2
        uses    files, nfiles
    sort_by_inode()                    # device, inode, path
        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0, xmm1, xmm2
        uses    files, nfiles, by_inode
    sort_by_key()                      # state, size, h1, h2
        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0, xmm1, xmm2
        uses    files, nfiles, by_key
    sort_by_group()                    # group (none last), first name, state, path
        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0, xmm1, xmm2
        uses    files, nfiles, by_group
    sort_groups()                      # most bytes wasted first, then by path
        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0, xmm1, xmm2
        uses    groups, ngroups, by_waste

    # ---- narrowing them down ----
    run_end(rdi i: i64, rsi step: i64)
        returns rax end: i64           # the first file after i whose key differs
        changes r8, r9, r10, r11
        uses    files, nfiles
    hash_run(rdi first: i64, rsi end: i64, rdx step: i64)
        changes rax, rcx, rdx, rsi, rdi, r8-r11
        changes bytes_read
        uses    files
    same_content(rdi pa: *u8, rsi pb: *u8)
        returns rax same: i64          # 1, 0, or -errno for the file in bad_path
        changes rcx, rdx, rsi, rdi, r8-r11
        changes bufa, bufb, bad_path
    verify_run(rdi first: i64, rsi end: i64)
        changes rax, rcx, rdx, rsi, rdi, r8-r11
        changes bufa, bufb, bad_path, last_group
        uses    files
    report_errors()
        changes rax, rcx, rdx, rsi, rdi, r8-r11
        changes errors
        uses    files, nfiles
    narrow(rdi step: i64)
        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0, xmm1, xmm2
        changes bufa, bufb, bad_path, last_group, bytes_read, errors
        uses    files, nfiles, by_key
    match_files()
        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0, xmm1, xmm2
        changes bufa, bufb, bad_path, last_group, bytes_read, errors, links, repeats
        changes groups, ngroups
        uses    files, nfiles, by_inode, by_key, by_group, by_waste

    # ---- the report ----
    print_size(rdi n: u64)             # "1.5 KiB", added to the line
        changes rax, rcx, rdx, rsi, rdi, r8-r11
        uses    units
    report()
        changes rax, rcx, rdx, rsi, rdi, r8-r11
        uses    groups, ngroups, files, nfiles, repeats, options, units

    start(r14 argc: i64, r15 argv: **u8)

code
# ---- the options ---------------------------------------------------------------
function usage_fail {
    call eprint(usage_line)
    call exit(2)
}

function fail {
    call eprint("dupes: ", message, "\n")
    call usage_fail()
}

function fail_option {
    regs  rbx at     : reads *u8
          r12 count  : i64
          r13 reason : reads *u8

    mov name, at
    mov n, count
    mov why, reason
    call eprint_text("dupes: option ")
    call eprint_bytes(at, count)
    call eprint(" ", reason, "\n")
    call usage_fail()
}

function fail_value {
    regs  rbx at     : reads *u8
          r12 count  : i64
          r13 given  : reads *u8
          r14 reason : reads *u8

    mov name, at
    mov n, count
    mov value, given
    mov why, reason
    call eprint_text("dupes: option ")
    call eprint_bytes(at, count)
    call eprint(": '", given, "' ", reason, "\n")
    call usage_fail()
}

function show_help {
    regs  rbx i    : i64
          rax line : reads *u8

    mov 0, i
    loop {
        mov help_lines[i], line
        call print(line, "\n")
        inc i
        cmp HELP_LINES, i
    } jl                               # more lines: go back
    call print_end()
    call exit(0)
}

# Digits, then at most one of c k m g t (or K M G T): bytes, KiB ... TiB
function parse_size {
    regs  r8  n     : u64
          r9  at    : i64
          rcx shift : u8               # a variable shift count goes in cl
          rax c     : u8
          rdx limit : u64

    mov 0, n
    mov 0, at
    loop {
        mov s[at], c
        if c < '0' || c > '9' { break }
        # n * 10 + the digit must stay within 64 bits
        if n > 1844674407370955161 || (n = 1844674407370955161 && c > '5') { return -1 }
        imul 10, n
        sub '0', c
        add c, n
        inc at
    }
    if at = 0 { return -1 }            # no digits
    mov 0, shift
    if c = 'k' || c = 'K' { mov 10, shift }
    if c = 'm' || c = 'M' { mov 20, shift }
    if c = 'g' || c = 'G' { mov 30, shift }
    if c = 't' || c = 'T' { mov 40, shift }
    if c != 0 {
        if shift = 0 && c != 'c' { return -1 }
        inc at
        if s[at] != 0 { return -1 }    # something after the suffix
    }
    mov 0xFFFFFFFFFFFFFFFF, limit
    shr shift, limit
    if n > limit { return -1 }         # too big to shift
    shl shift, n
    mov n, out[0]
    return 0
}

function parse_number {
    regs  rbx digits : *u8
          r12 typed  : *u8
          r13 count  : i64
          rax got    : i32

    preserve rbx, r12, r13 {
        mov s, digits
        mov name, typed
        mov n, count
        mov str_to_u64(digits, out), got
        if got < 0 { call fail_value(typed, count, digits, "is not a number") }
    }
}

function apply {
    stack number : u64
    regs  rbx which : i64
          r12 given : *u8
          r13 typed : *u8
          r14 count : i64
          rax ok    : i32
          rsi at    : *u64

    preserve rbx, r12-r14 {
        mov index, which
        mov value, given
        mov name, typed
        mov n, count
        if which = O_MIN {
            lea number, at
            mov parse_size(given, at), ok
            if ok < 0 { call fail_value(typed, count, given, "is not a size (like 4096, 10k, 2M, 1G)") }
            mov number as i64, options.min_size    # compared as a signed number, as nasmkit does
        }
        if which = O_EMPTY { mov 0, options.min_size }
        if which = O_NAME { mov given, options.name_glob }
        if which = O_DEPTH {
            lea number, at
            call parse_number(given, at, typed, count)
            mov number as i64, options.depth_limit # 2^63 and above: no limit, as nasmkit
        }
        if which = O_JOBS {                # checked, as nasmkit does; one thread anyway
            lea number, at
            call parse_number(given, at, typed, count)
        }
        if which = O_HIDDEN { mov 1, options.skip_hidden }
        if which = O_PORCELAIN { mov 1, options.porcelain }
        if which = O_QUIET { mov 1, options.quiet }
        if which = O_VERBOSE { mov 1, options.verbose }
        if which = O_HASH {
            mov 0, options.use_sha
            mov str_compare(given, "xxh64"), ok
            if ok != 0 {
                mov str_compare(given, "sha256"), ok
                if ok != 0 { call fail_value(typed, count, given, "is not one of: xxh64, sha256") }
                mov 1, options.use_sha
            }
        }
        if which = O_KEEP {                # checked as nasmkit does; only -D, -i and -L use it
            mov str_compare(given, "oldest"), ok
            if ok != 0 { mov str_compare(given, "newest"), ok }
            if ok != 0 { mov str_compare(given, "shortest"), ok }
            if ok != 0 { mov str_compare(given, "first"), ok }
            if ok != 0 {
                call fail_value(typed, count, given, "is not one of: oldest, newest, shortest, first")
            }
        }
        if which = O_DELETE { mov 1, options.want_delete }
        if which = O_CHOOSE { mov 1, options.want_choose }
        if which = O_LINK { mov 1, options.want_link }
        if which = O_DRY { mov 1, options.dry_run }
        if which = O_YES { mov 1, options.say_yes }
        if which = O_PREFER {
            inc options.nprefer
            if options.nprefer > 16 { call fail_option(typed, count, "given more than 16 times") }
        }
        if which = O_HELP { call show_help() }
    }
}

function is_prefix {
    regs  rcx k : i64
          r8  c : u8

    mov 0, k
    loop {
        cmp n, k
        jge break                      # all of NAME matched
        mov name[k], c
        if word[k] != c { return 0 }
        inc k
    }
    if word[k] = 0 { return 2 }        # WORD ends here too
    return 1
}

# The option whose long name starts with the n bytes at NAME: an exact
# match wins; otherwise there must be only one
function find_long {
    regs  rbx i     : i64
          r12 found : i64
          r13 many  : i64              # how many names it starts
          r14 at    : *u8
          r15 count : i64
          rdx word  : reads *u8
          rax how   : i64

    if n = 0 { return -1 }             # "--=x" names nothing
    preserve rbx, r12-r15 {
        mov name, at
        mov n, count
        mov -1, found
        mov 0, many
        mov 0, i
        loop {
            cmp NOPTIONS, i
            jge break                  # every option tried
            mov long_names[i], word
            mov is_prefix(at, count, word), how
            if how = 2 { return i }
            if how = 1 {
                mov i, found
                inc many
            }
            inc i
        }
        if many > 1 { return -2 }
        return found
    }
}

function list_ambiguous {
    regs  rbx i     : i64
          r12 at    : *u8
          r13 count : i64
          rdx word  : reads *u8
          rax how   : i64

    preserve rbx, r12, r13 {
        mov name, at
        mov n, count
        mov 0, i
        loop {
            cmp NOPTIONS, i
            jge break                  # every option tried
            mov long_names[i], word
            mov is_prefix(at, count, word), how
            if how != 0 { call eprint(" --", word) }     # (is_prefix leaves rdx alone)
            inc i
        }
    }
}

# --NAME, --NAME=VALUE, or --NAME VALUE; a unique start of a name will do
function long_option {
    regs  rbx a     : *u8              # the argument
          r12 typed : i64              # its length up to an =
          r13 index : i64
          r14 value : *u8
          r15 i     : i64              # the next argument
          rdi nm    : *u8
          rsi k     : i64
          rcx kind  : u8
          rdx list  : **u8

    preserve rbx, r12-r15 {
        mov arg, a
        mov next, i
        mov 2, typed
        loop {
            if a[typed] = 0 || a[typed] = '=' { break }
            inc typed
        }
        lea a + 2, nm
        mov typed, k
        sub 2, k
        mov find_long(nm, k), index
        if index = -1 {
            call eprint_text("dupes: unknown option ")
            call eprint_bytes(a, typed)
            call eprint("\n")
            call usage_fail()
        }
        if index = -2 {
            call eprint_text("dupes: option ")
            call eprint_bytes(a, typed)
            call eprint_text(" is ambiguous:")
            lea a + 2, nm
            mov typed, k
            sub 2, k
            call list_ambiguous(nm, k)
            call eprint("\n")
            call usage_fail()
        }
        mov takes[index], kind
        mov a, value                   # (a flag's value is not used)
        if a[typed] = '=' {
            if kind = FLAG || kind = HELP { call fail_option(a, typed, "takes no value") }
            lea a + typed*1, value
            add 1, value
        } else {
            if kind != FLAG && kind != HELP {
                if i >= nargs { call fail_option(a, typed, "needs a value") }
                mov args, list
                mov list[i], value
                inc i
            }
        }
        call apply(index, value, a, typed)
        return i
    }
}

# A cluster of short options: -qs, -m10k or -m 10k
function short_options {
    regs  rbx a     : *u8              # the argument
          r12 at    : i64              # the letter being read
          r13 index : i64
          r14 value : *u8
          r15 i     : i64              # the next argument
          rax c     : u8
          rcx kind  : u8
          rdi nm    : *u8
          rdx list  : **u8

    preserve rbx, r12-r15 {
        mov arg, a
        mov next, i
        mov 1, at
        loop {
            mov a[at], c
            if c = 0 { break }         # the end of the cluster
            mov '-', short_name[0]
            mov c, short_name[1]
            mov 0, short_name[2]
            mov 0, index
            loop {
                cmp NOPTIONS, index
                jge break              # not one of them
                if short_names[index] = c { break }
                inc index
            }
            if index = NOPTIONS {
                lea short_name, nm
                call eprint("dupes: unknown option ", nm, "\n")
                call usage_fail()
            }
            mov takes[index], kind
            if kind = FLAG || kind = HELP {
                lea short_name, nm
                call apply(index, a, nm, 2)
                inc at
                continue
            }
            # it takes a value: the rest of the cluster, or the next argument
            inc at
            if a[at] != 0 {
                lea a + at*1, value
            } else {
                if i >= nargs {
                    lea short_name, nm
                    call fail_option(nm, 2, "needs a value")
                }
                mov args, list
                mov list[i], value
                inc i
            }
            lea short_name, nm
            call apply(index, value, nm, 2)
            break
        }
        return i
    }
}

# Options and the folders and files named may come in any order; after
# -- everything is a folder or file
function parse_options {
    regs  rbx a    : *u8
          r12 i    : i64
          r13 only : i32               # 1 after --
          rdx list : **u8
          rcx n    : i64

    preserve rbx, r12, r13 {
        mov 1, i
        mov 0, only
        loop {
            cmp nargs, i
            jge break                  # every argument read
            mov args, list
            mov list[i], a
            inc i
            if only = 1 || a[0] != '-' || a[1] = 0 {
                mov roots, list
                mov nroots, n
                mov a, list[n]
                inc nroots
                continue
            }
            if a[1] = '-' && a[2] = 0 {
                mov 1, only
                continue
            }
            if a[1] = '-' {
                mov long_option(a, i), i
            } else {
                mov short_options(a, i), i
            }
        }
    }
}

# ---- finding the files -----------------------------------------------------------
function complain {
    regs  rbx where : reads *u8
          rax words : reads *u8

    preserve rbx {
        mov path, where
        mov error_text(err), words
        call eprint("dupes: ", where, ": ", words, "\n")
        inc errors
    }
}

function out_of_memory {
    call eprint("dupes: out of memory\n")
    call exit(1)
}

# A file found: its path into the arena, and what file_info said into files
function add_file {
    regs  rbx where : reads *u8
          r12 copy  : *u8              # the path in the arena
          r13 n     : i64
          rax p     : *u8
          rcx f     : *File
          rdx a     : *Arena
          rsi m     : i64
          rdi raw   : *u8

    preserve rbx, r12, r13 {
        mov path, where
        mov nfiles, m
        if m >= room {                 # full: twice the room
            mov room, m
            imul 2 * sizeof(File), m
            mov files, f
            mov f as *u8, raw
            mov heap_resize(raw, m), p
            if p = 0 { call out_of_memory() }
            mov p as *File, files
            shl 1, room
        }
        mov str_length(where), n
        inc n                          # and its zero byte
        lea paths, a
        mov arena_alloc(a, n), copy
        if copy = 0 { call out_of_memory() }
        call str_copy(where, copy, n)
        mov files, f
        mov nfiles, m
        lea f[m], f
        mov copy, f.path
        mov copy, f.prim
        mov info.size, f.size
        mov info.dev, f.dev
        mov info.ino, f.ino
        mov 0, f.h1
        mov 0, f.h2
        mov CANDIDATE, f.state
        mov 0, f.group
        mov 0, f.order
        mov 0, f.err
        inc nfiles
    }
}

# Each entry of a walk, as nasmkit's on_entry: 1 if it is a folder not to
# go into
function consider {
    regs  rbx where : reads *u8
          r12 what  : i64
          r13 level : i64
          rax name  : reads *u8
          rcx s     : i64
          rdx i     : *FileInfo
          rsi glob  : *u8

    preserve rbx, r12, r13 {
        mov path, where
        mov kind, what
        mov depth, level
        if what < 0 {                  # a folder that could not be read
            call complain(where, what)
            return 0
        }
        if options.skip_hidden = 1 && level > 0 {
            mov path_base(where), name
            if name[0] = '.' {
                if what = KIND_FOLDER { return 1 }
                return 0
            }
        }
        if what = KIND_FOLDER {
            if options.depth_limit >= 0 && level > options.depth_limit { return 1 }   # deeper than -d
            return 0
        }
        if what != KIND_FILE { return 0 }    # links, devices, pipes: not files
        if options.name_glob != 0 {
            mov path_base(where), name
            mov options.name_glob, glob
            mov path_match(glob, name), s
            if s = 0 { return 0 }
        }
        lea info, i
        mov file_info(where, i), s
        if s < 0 {
            call complain(where, s)
            return 0
        }
        if info.size >= options.min_size { call add_file(where) }
        return 0
    }
}

# A folder or file named: a file is taken as it is; a folder is walked
function scan_root {
    regs  rbx where : reads *u8
          r12 w     : *Walk
          r13 kind  : i64
          rax s     : i64
          rcx i     : *FileInfo

    preserve rbx, r12, r13 {
        mov root, where
        lea info, i
        mov file_info(where, i), s
        if s < 0 {
            call complain(where, s)
            return
        }
        if info.kind = KIND_FILE {
            call consider(where, KIND_FILE, 0)
            return
        }
        lea walk, w
        mov walk_start(w, where), s
        if s < 0 { call out_of_memory() }
        loop {
            mov walk_next(w), kind
            if kind = 0 { break }      # the end of the walk
            mov consider(w.path, kind, w.depth), s
            if s = 1 { call walk_skip(w) }
        }
        call walk_end(w)
    }
}

# ---- sorting ---------------------------------------------------------------------------
# A key is a field's place in File, with the kind of that field: the
# offset says nothing of its type, so each kind in the lists must match
# its field.
function by_keys {
    regs  rax s   : i64
          r9  f   : *File
          r9  raw : *u8

    mov files, f
    mov f as *u8, raw
    mov sort_records(raw, nfiles, sizeof(File), keys, n), s
    if s < 0 { call out_of_memory() }
}

function sort_by_inode {
    call by_keys(by_inode, 3)
}

function sort_by_key {
    call by_keys(by_key, 4)
}

function sort_by_group {
    call by_keys(by_group, 4)
}

function sort_groups {
    regs  rax s   : i64
          rcx g   : *Group
          rdi raw : *u8

    mov groups, g
    mov g as *u8, raw
    mov sort_records(raw, ngroups, sizeof(Group), by_waste, 2), s
    if s < 0 { call out_of_memory() }
}

# ---- narrowing them down ----------------------------------------------------------
function run_end {
    regs  r8  a    : *File             # the run's first file
          r9  b    : *File
          r10 base : *File

    mov files, base
    mov base, a
    lea a[i], a
    mov i, end
    loop {
        inc end
        cmp nfiles, end
        jge break                      # no more files
        mov base, b
        lea b[end], b
        if b.state != CANDIDATE { break }    # the rest are out
        if b.size != a.size { break }        # another size
        if step >= BY_HEAD && b.h1 != a.h1 { break }   # another start
        if step = BY_WHOLE && b.h2 != a.h2 { break }   # other contents
    }
}

# Hash every file of a run: its first HEAD bytes, or all of it
function hash_run {
    regs  rbx f     : *File
          r12 stop  : *File            # just after the run
          r13 which : i64
          rax s     : i64
          rcx n     : i64
          rdx hp    : *u64

    preserve rbx, r12, r13 {
        mov step, which
        mov files, f
        lea f[first], f
        mov files, stop
        lea stop[end], stop
        loop {
            cmp stop, f
            jae break                  # the whole run hashed
            if which = BY_SIZE {
                mov f.size, n
                if n > HEAD { mov HEAD, n }
                add n, bytes_read
                lea f.h1, hp
                mov hash_file(f.path, HEAD, hp), s
            } else {
                if f.size <= HEAD {
                    mov f.h1, f.h2     # the first hash saw it all
                    add sizeof(File), f
                    continue
                }
                mov f.size, n
                add n, bytes_read
                lea f.h2, hp
                mov hash_file(f.path, -1, hp), s
            }
            if s < 0 {                 # reported after this step
                mov s, f.err
                mov UNREADABLE, f.state
            }
            add sizeof(File), f
        }
    }
}

# 1 if the two files have the same bytes, 0 if not, or -errno with the
# file that could not be read in bad_path
function same_content {
    stack answer : i64
    regs  rbx fa  : i32
          r12 fb  : i32
          r13 got : i64
          r14 a   : *u8
          r15 b   : *u8
          rax n   : i64
          rax e   : i32
          rsi qa  : *u8
          rdx qb  : *u8

    preserve rbx, r12-r15 {
        mov pa, a
        mov pb, b
        mov open(a, O_RDONLY), fa
        if fa < 0 {
            mov a, bad_path
            mov fa, same
            return
        }
        mov open(b, O_RDONLY), fb
        if fb < 0 {
            call close(fa)
            mov b, bad_path
            mov fb, same
            return
        }
        loop {
            lea bufa, qa
            mov file_read_full(fa, qa, CHUNK), got
            if got < 0 {
                mov got, answer
                mov a, bad_path
                break
            }
            lea bufb, qb
            mov file_read_full(fb, qb, CHUNK), n
            if n < 0 {
                mov n, answer
                mov b, bad_path
                break
            }
            if n != got {              # one is longer: changed meanwhile
                mov 0, answer
                break
            }
            if n = 0 {                 # both ended together: the same
                mov 1, answer
                break
            }
            lea bufa, qa
            lea bufb, qb
            mov bytes_equal(qa, qb, got), e
            if e = 0 {
                mov 0, answer
                break
            }
        }
        call close(fa)
        call close(fb)
        mov answer, same
    }
}

# Files of equal size and hashes: compare their bytes; each set of truly
# identical files becomes a group
function verify_run {
    regs  rbx ref     : *File          # the file the others are compared with
          r12 other   : *File
          r13 stop    : *File          # just after the run
          r14 group   : u64
          r15 matches : i64
          rax s       : i64

    preserve rbx, r12-r15 {
        mov files, ref
        lea ref[first], ref
        mov files, stop
        lea stop[end], stop
        loop {
            cmp stop, ref
            jae break                  # every file of the run done
            if ref.group = 0 && ref.state = CANDIDATE {
                inc last_group         # a new group number
                mov last_group, group
                mov 0, matches
                mov ref, other
                loop {
                    add sizeof(File), other
                    cmp stop, other
                    jae break          # compared with all the others
                    if other.group = 0 && other.state = CANDIDATE {
                        mov same_content(ref.path, other.path), s
                        if s = 1 {
                            mov group, other.group
                            inc matches
                        }
                        if s < 0 {
                            if bad_path = ref.path {
                                # the reference itself cannot be read: drop
                                # it, and compare the others again
                                mov UNREADABLE, ref.state
                                mov s, ref.err
                                break
                            }
                            mov UNREADABLE, other.state
                            mov s, other.err
                        }
                    }
                }
                if ref.state = UNREADABLE {
                    mov ref, other     # undo this group
                    loop {
                        add sizeof(File), other
                        cmp stop, other
                        jae break
                        if other.group = group { mov 0, other.group }
                    }
                } else {
                    if matches = 0 {
                        mov UNIQUE, ref.state      # no copy after all
                    } else {
                        mov group, ref.group
                    }
                }
            }
            add sizeof(File), ref
        }
    }
}

# After a step: the files that could not be read
function report_errors {
    regs  rbx f    : *File
          r12 stop : *File
          rcx n    : i64
          rsi e    : i64

    preserve rbx, r12 {
        mov files, f
        mov nfiles, n
        mov files, stop
        lea stop[n], stop
        loop {
            cmp stop, f
            jae break                  # every file looked at
            if f.err != 0 {
                mov f.err, e
                mov 0, f.err
                call complain(f.path, e)
            }
            add sizeof(File), f
        }
    }
}

# One step: sort, then in every run of equal keys a file alone is unique;
# the others are hashed, or for the last step compared byte by byte
function narrow {
    regs  rbx i     : i64
          r12 end   : i64
          r13 which : i64
          r14 f     : *File
          rcx n     : i64

    preserve rbx, r12-r14 {
        mov step, which
        call sort_by_key()
        mov 0, i
        loop {
            cmp nfiles, i
            jge break                  # every file looked at
            mov files, f
            lea f[i], f
            if f.state != CANDIDATE { break }    # the rest are out
            mov run_end(i, which), end
            mov end, n
            sub i, n
            if n = 1 {
                mov UNIQUE, f.state
            } else {
                if which = BY_WHOLE {
                    call verify_run(i, end)
                } else {
                    call hash_run(i, end, which)
                }
            }
            mov end, i
        }
        call report_errors()
    }
}

# From every file found to the groups of identical ones, most space
# wasted first
function match_files {
    regs  rbx f    : *File
          r12 p    : *File             # the one before
          r13 stop : *File             # just after the last file
          r14 g    : *Group
          r15 i    : i64
          rax s    : i32
          rax raw  : *u8
          rcx n    : i64
          rdx id   : u64

    preserve rbx, r12-r15 {
        mov nfiles, n
        if n < 1 { mov 1, n }
        imul sizeof(Group), n
        mov heap_alloc(n), raw
        if raw = 0 { call out_of_memory() }
        mov raw as *Group, groups
        mov 0, ngroups
        if nfiles < 2 { return }

        # 1. hard links: the same file under several names is one file
        call sort_by_inode()
        mov files, p
        mov p.path, p.prim             # the first file's first name is its own
        mov files, f
        lea f[1], f
        mov files, stop
        mov nfiles, n
        lea stop[n], stop
        loop {
            cmp stop, f
            jae break                  # every file looked at
            mov f.path, f.prim         # its own first name, so far
            if f.dev = p.dev && f.ino = p.ino {
                mov str_compare(f.path, p.path), s
                mov p.prim, f.prim
                if s = 0 {
                    mov REPEAT, f.state    # the very same path again
                    inc repeats
                } else {
                    mov LINK, f.state
                    inc links
                }
            }
            mov f, p
            add sizeof(File), f
        }

        # 2. sizes, 3. the first 4096 bytes, 4. the whole file, 5. the bytes
        call narrow(BY_SIZE)
        call narrow(BY_HEAD)
        call narrow(BY_WHOLE)

        # hard links join the group of their file: in inode order the first
        # name comes first, and its other names right after it.  A path
        # named twice (REPEAT) is in no group, so p stays on the file
        # before it: nasmkit moved onto it, and lost the link (dupes a a b,
        # with b a hard link of a).
        call sort_by_inode()
        mov files, p
        mov files, f
        lea f[1], f
        loop {
            cmp stop, f
            jae break
            if f.state = LINK { mov p.group, f.group }
            if f.state != REPEAT { mov f, p }
            add sizeof(File), f
        }

        # the groups, in order: files in no group (0) go last
        mov files, f
        loop {
            cmp stop, f
            jae break
            mov f.group, id
            dec id
            mov id, f.order
            add sizeof(File), f
        }
        call sort_by_group()
        mov groups, g
        mov files, f
        mov 0, i
        loop {
            cmp stop, f
            jae break                  # every file looked at
            if f.group = 0 { break }   # the rest are in no group
            inc ngroups
            mov i, g.first
            mov f.size, g.size
            mov f.path, g.path
            mov 0, g.count
            mov 0, g.total
            mov f.group, id
            loop {
                if f.state != LINK { inc g.count }
                inc g.total
                inc i
                add sizeof(File), f
                cmp stop, f
                jae break              # no more files
                cmp id, f.group
                jne break              # the next group
            }
            mov g.count, n
            dec n
            imul g.size, n
            mov n as u64, g.waste
            add sizeof(Group), g
        }
        call sort_groups()
    }
}

# ---- the report --------------------------------------------------------------------------
# Below 1024 "N B"; else one decimal and the largest unit with at most
# 1023 of them: KiB, MiB ... EiB, rounded to the nearest tenth
function print_size {
    regs  rbx keep  : u64
          r12 unit  : i64
          rcx shift : u8               # a variable shift count goes in cl
          rsi top   : u64
          r9  size  : u64              # the unit, in bytes
          r10 q     : u64
          rdx r     : u64
          rax t     : u64
          rdi word  : reads *u8

    if n < 1024 {
        call print(n, " B")
        return
    }
    preserve rbx, r12 {
        mov n, keep
        mov 10, shift
        mov 0, unit
        loop {
            cmp 5, unit
            jge break                  # EiB is the largest
            mov keep, top
            shr shift, top
            shr 10, top
            cmp 0, top
            je break                   # below 1024 of this unit
            add 10, shift
            inc unit
        }
        mov 1, size
        shl shift, size
        mov keep, t
        div size, t -> q, r
        imul 10, q
        imul 10, r
        mov size, t
        shr 1, t
        add t, r
        div size, r -> t, _
        add q, t                       # tenths, rounded
        if t >= 10240 {                # 1024.0 of these: one of the next
            inc unit
            mov 10, t
        }
        div 10, t -> q, r
        mov units[unit], word
        call print(q, ".", r, " ", word)
    }
}

function report {
    regs  rbx g      : *Group
          r12 stop   : *Group          # just after the last group
          r13 f      : *File
          r14 last   : *File           # just after the group's files
          r15 copies : i64             # extra copies
          rbp number : i64             # the group's number, for -p
          rax n      : i64
          rcx w      : u64
    stack wasted : u64                 # bytes the extra copies take

    preserve rbx, rbp, r12-r15 {
        mov 0, copies
        mov 0, wasted
        mov 0, number
        mov groups, g
        mov ngroups, n
        mov groups, stop
        lea stop[n], stop
        loop {
            cmp stop, g
            jae break                  # every group shown
            inc number
            mov g.count, n
            dec n
            add n, copies
            mov g.waste, w
            add w, wasted
            if options.quiet = 0 {
                if options.porcelain = 0 {
                    if number != 1 { call print("\n") }
                    call print(g.count, " identical files, ")
                    call print_size(g.size as u64)
                    call print(" each (")
                    call print_size(g.waste)
                    call print(" wasted):\n")
                }
                mov g.first, n
                mov files, f
                lea f[n], f
                add g.total, n
                mov files, last
                lea last[n], last
                loop {
                    cmp last, f
                    jae break          # every file of the group shown
                    if options.porcelain != 0 {
                        if f.state != LINK { call print(number, " ", g.size, " ", f.path, "\n") }
                    } else {
                        if f.state = LINK {
                            call print("      also named ", f.path, " (a hard link: the same file)\n")
                        } else {
                            call print("  ", f.path, "\n")
                        }
                    }
                    add sizeof(File), f
                }
            }
            add sizeof(Group), g
        }
        if options.porcelain != 0 { return }
        mov nfiles, n
        sub repeats, n
        if ngroups = 0 {
            call print("No duplicate files (", n, " files compared).\n")
            return
        }
        if options.quiet = 0 { call print("\n") }
        call print(ngroups, " groups of identical files: ", copies, " extra copies, ")
        call print_size(wasted)
        mov nfiles, n
        sub repeats, n
        call print(" wasted (", n, " files compared).\n")
    }
}

# ---- start --------------------------------------------------------------------------------
function start {
    regs  rbx i     : i64
          r12 list  : **u8
          r13 s     : i64
          rax p     : *u8
          rax modes : i32
          rcx a     : *Arena
          rdi raw   : *u8
          rsi fp    : *File
          rsi gp    : *Group

    mov 1, options.min_size            # the two options that do not start at 0
    mov -1, options.depth_limit
    mov argc, nargs
    mov argv, args
    mov argc, s
    shl 3, s                           # a pointer for every argument, at most
    mov heap_alloc(s), p
    if p = 0 { call out_of_memory() }
    mov p as **u8, roots
    mov 1024, s
    imul sizeof(File), s
    mov heap_alloc(s), p
    if p = 0 { call out_of_memory() }
    mov p as *File, files
    mov 1024, room
    lea paths, a
    mov arena_init(a, 1048576), s
    if s < 0 { call out_of_memory() }

    call parse_options()
    # what the option tables cannot say: which options go together
    mov options.want_delete, modes
    add options.want_choose, modes
    add options.want_link, modes
    if modes > 1 { call fail("-D, -i and -L do not mix") }
    if options.porcelain != 0 && options.quiet != 0 { call fail("-p and -q do not mix") }
    if modes != 0 {
        if options.porcelain != 0 || options.quiet != 0 {
            call fail("-p and -q do not go with -D, -i or -L (the plan is always shown in full)")
        }
    } else {
        if options.dry_run != 0 || options.say_yes != 0 || options.nprefer != 0 {
            call fail("--dry-run, --yes and -K need -D, -i or -L")
        }
    }
    # checked as nasmkit checks them, but not in this version
    if modes != 0 {
        call eprint("dupes: -D, -i and -L are not in this version\n")
        call exit(2)
    }
    if options.use_sha != 0 {
        call eprint("dupes: --hash sha256 is not in this version\n")
        call exit(2)
    }
    if nroots = 0 {                    # nothing named: the current folder
        lea here, p
        mov roots, list
        mov p, list[0]
        mov 1, nroots
    }

    mov roots, list
    mov 0, i
    loop {
        cmp nroots, i
        jge break                      # every one scanned
        call scan_root(list[i])
        inc i
    }
    call match_files()
    call report()
    if options.verbose != 0 {
        mov nfiles, s
        sub repeats, s
        call eprint("dupes: ", s, " files, ", links, " extra names (hard links) counted once, ")
        call eprint(bytes_read, " bytes read, ", errors, " errors\n")
    }
    call print_end()

    # every piece of memory back, which the tests check
    lea paths, a
    call arena_free(a)
    mov files, fp
    mov fp as *u8, raw
    call heap_free(raw)
    mov groups, gp
    mov gp as *u8, raw
    call heap_free(raw)
    mov roots, list
    mov list as *u8, raw
    call heap_free(raw)
    mov heap_in_use(), s
    if s != 0 {
        call eprint("dupes: memory was not all given back\n")
        call exit(3)
    }
    if errors != 0 { call exit(1) }
    call exit(0)
}
```

## Appendix B: the public declarations (tests/public.list)

Each line is a library, a tab, and what `jp10 public` gives.

```
lib/arena.j10	struct Arena { first: *u8, last: *u8, next: *u8, end: *u8, block: i64, mapped: i64 }
lib/arena.j10	function arena_init(rdi: *Arena, rsi: i64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/arena.j10	function arena_alloc(rdi: *Arena, rsi: i64) returns rax: *u8 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/arena.j10	function arena_reset(rdi: *Arena) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/arena.j10	function arena_free(rdi: *Arena) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/arena.j10	function arena_mapped(rdi: reads *Arena) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/arena_check.j10	struct Arena { first: *u8, last: *u8, next: *u8, end: *u8, block: i64, mapped: i64 }
lib/arena_check.j10	function arena_init(rdi: *Arena, rsi: i64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/arena_check.j10	function arena_alloc(rdi: *Arena, rsi: i64) returns rax: *u8 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/arena_check.j10	function arena_reset(rdi: *Arena) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/arena_check.j10	function arena_free(rdi: *Arena) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/arena_check.j10	function arena_mapped(rdi: reads *Arena) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/cmath.j10	c sqrt(f64) returns f64
lib/cmath.j10	c cbrt(f64) returns f64
lib/cmath.j10	c pow(f64, f64) returns f64
lib/cmath.j10	c exp(f64) returns f64
lib/cmath.j10	c exp2(f64) returns f64
lib/cmath.j10	c log(f64) returns f64
lib/cmath.j10	c log2(f64) returns f64
lib/cmath.j10	c log10(f64) returns f64
lib/cmath.j10	c hypot(f64, f64) returns f64
lib/cmath.j10	c sin(f64) returns f64
lib/cmath.j10	c cos(f64) returns f64
lib/cmath.j10	c tan(f64) returns f64
lib/cmath.j10	c asin(f64) returns f64
lib/cmath.j10	c acos(f64) returns f64
lib/cmath.j10	c atan(f64) returns f64
lib/cmath.j10	c atan2(f64, f64) returns f64
lib/cmath.j10	c sinh(f64) returns f64
lib/cmath.j10	c cosh(f64) returns f64
lib/cmath.j10	c tanh(f64) returns f64
lib/cmath.j10	c floor(f64) returns f64
lib/cmath.j10	c ceil(f64) returns f64
lib/cmath.j10	c round(f64) returns f64
lib/cmath.j10	c trunc(f64) returns f64
lib/cmath.j10	c fabs(f64) returns f64
lib/cmath.j10	c fmod(f64, f64) returns f64
lib/cmath.j10	c fmin(f64, f64) returns f64
lib/cmath.j10	c fmax(f64, f64) returns f64
lib/cmath.j10	c sqrtf(f32) returns f32
lib/cmath.j10	c sinf(f32) returns f32
lib/cmath.j10	c cosf(f32) returns f32
lib/cmath.j10	c atan2f(f32, f32) returns f32
lib/cmath.j10	c floorf(f32) returns f32
lib/cmath.j10	c fabsf(f32) returns f32
lib/cstd.j10	c printf(reads *u8, ...) returns i32
lib/cstd.j10	c snprintf(*u8, u64, reads *u8, ...) returns i32
lib/cstd.j10	c puts(reads *u8) returns i32
lib/cstd.j10	c putchar(i32) returns i32
lib/cstd.j10	c fflush(*u8) returns i32
lib/cstd.j10	c qsort(*u8, u64, u64, c64)
lib/cstd.j10	c bsearch(reads *u8, reads *u8, u64, u64, c64) returns *u8
lib/cstd.j10	c strlen(reads *u8) returns u64
lib/cstd.j10	c strcmp(reads *u8, reads *u8) returns i32
lib/cstd.j10	c strncmp(reads *u8, reads *u8, u64) returns i32
lib/cstd.j10	c strchr(reads *u8, i32) returns *u8
lib/cstd.j10	c strstr(reads *u8, reads *u8) returns *u8
lib/cstd.j10	c strcpy(*u8, reads *u8) returns *u8
lib/cstd.j10	c strncpy(*u8, reads *u8, u64) returns *u8
lib/cstd.j10	c strcat(*u8, reads *u8) returns *u8
lib/cstd.j10	c strdup(reads *u8) returns *u8
lib/cstd.j10	c memcpy(*u8, reads *u8, u64) returns *u8
lib/cstd.j10	c memmove(*u8, reads *u8, u64) returns *u8
lib/cstd.j10	c memset(*u8, i32, u64) returns *u8
lib/cstd.j10	c memcmp(reads *u8, reads *u8, u64) returns i32
lib/cstd.j10	c malloc(u64) returns *u8
lib/cstd.j10	c calloc(u64, u64) returns *u8
lib/cstd.j10	c realloc(*u8, u64) returns *u8
lib/cstd.j10	c free(*u8)
lib/cstd.j10	c atoi(reads *u8) returns i32
lib/cstd.j10	c atol(reads *u8) returns i64
lib/cstd.j10	c strtol(reads *u8, **u8, i32) returns i64
lib/cstd.j10	c strtoul(reads *u8, **u8, i32) returns u64
lib/cstd.j10	c strtod(reads *u8, **u8) returns f64
lib/cstd.j10	c abs(i32) returns i32
lib/cstd.j10	c labs(i64) returns i64
lib/cstd.j10	c toupper(i32) returns i32
lib/cstd.j10	c tolower(i32) returns i32
lib/cstd.j10	c rand() returns i32
lib/cstd.j10	c srand(u32)
lib/cstd.j10	c time(*i64) returns i64
lib/cstd.j10	c getenv(reads *u8) returns *u8
lib/cstd.j10	c abort() returns never
lib/files.j10	const KIND_FILE = 1
lib/files.j10	const KIND_FOLDER = 2
lib/files.j10	const KIND_LINK = 3
lib/files.j10	const KIND_OTHER = 4
lib/files.j10	const FILE_CHANGED = -5000
lib/files.j10	struct FileInfo { size: i64, mtime: i64, mtime_ns: i64, ctime: i64, ctime_ns: i64, dev: u64, ino: u64, nlink: u64, mode: u32, kind: i32 }
lib/files.j10	struct Walk { path: *u8, name: *u8, depth: i64, length: i64, room: i64, levels: *u8, nlevels: i64, lroom: i64, kind: i64, skip: i32, state: i32 }
lib/files.j10	function file_info(rdi: reads *u8, rsi: *FileInfo) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/files.j10	function file_info_follow(rdi: reads *u8, rsi: *FileInfo) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/files.j10	function file_read_all(rdi: reads *u8, rsi: **u8, rdx: *i64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/files.j10	function file_write_all(rdi: reads *u8, rsi: reads *u8, rdx: i64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/files.j10	function file_read_full(rdi: i32, rsi: *u8, rdx: i64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/files.j10	function file_open(rdi: reads *u8, rsi: *FileInfo) returns rax: i32 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/files.j10	function file_same(rdi: i32, rsi: reads *FileInfo) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/files.j10	function walk_start(rdi: *Walk, rsi: reads *u8) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/files.j10	function walk_next(rdi: *Walk) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/files.j10	function walk_skip(rdi: *Walk) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/files.j10	function walk_end(rdi: *Walk) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/files.j10	function path_join(rdi: reads *u8, rsi: reads *u8) returns rax: *u8 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/files.j10	function path_base(rdi: reads *u8) returns rax: reads *u8 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/files.j10	function path_dir_length(rdi: reads *u8) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/files.j10	function path_match(rdi: reads *u8, rsi: reads *u8) returns rax: i32 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/files.j10	function error_text(rdi: i64) returns rax: reads *u8 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/hash.j10	struct Hash { v1: u64, v2: u64, v3: u64, v4: u64, total: i64, kept: i64, rest: u8[32] }
lib/hash.j10	function hash_bytes(rdi: reads *u8, rsi: i64) returns rax: u64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/hash.j10	function hash_start(rdi: *Hash) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/hash.j10	function hash_add(rdi: *Hash, rsi: reads *u8, rdx: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/hash.j10	function hash_end(rdi: reads *Hash) returns rax: u64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/hash.j10	function hash_file(rdi: reads *u8, rsi: i64, rdx: *u64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/heap.j10	function heap_alloc(rdi: i64) returns rax: *u8 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/heap.j10	function heap_resize(rdi: *u8, rsi: i64) returns rax: *u8 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/heap.j10	function heap_free(rdi: *u8) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/heap.j10	function heap_size(rdi: reads *u8) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/heap.j10	function heap_in_use() returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/heap.j10	function heap_mapped() returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/heap_check.j10	function heap_alloc(rdi: i64) returns rax: *u8 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/heap_check.j10	function heap_resize(rdi: *u8, rsi: i64) returns rax: *u8 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/heap_check.j10	function heap_free(rdi: *u8) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/heap_check.j10	function heap_size(rdi: reads *u8) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/heap_check.j10	function heap_in_use() returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/heap_check.j10	function heap_mapped() returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function print_text(rdi: reads *u8) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function print_i64(rdi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function print_u64(rdi: u64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function print_char(rdi: u64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function print_hex(rdi: u64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function print_i64_width(rdi: i64, rsi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function print_u64_width(rdi: u64, rsi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function print_end() returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function print_bytes(rdi: reads *u8, rsi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function eprint_text(rdi: reads *u8) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function eprint_i64(rdi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function eprint_u64(rdi: u64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function eprint_char(rdi: u64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function eprint_hex(rdi: u64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function eprint_i64_width(rdi: i64, rsi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function eprint_u64_width(rdi: u64, rsi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function eprint_end() returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function eprint_bytes(rdi: reads *u8, rsi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function print_f64(xmm0: f64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function print_f64_places(xmm0: f64, rdi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function print_f32(xmm0: f32) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function print_f32_places(xmm0: f32, rdi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function eprint_f64(xmm0: f64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function eprint_f64_places(xmm0: f64, rdi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function eprint_f32(xmm0: f32) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print.j10	function eprint_f32_places(xmm0: f32, rdi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function print_text(rdi: reads *u8) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function print_i64(rdi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function print_u64(rdi: u64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function print_char(rdi: u64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function print_hex(rdi: u64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function print_i64_width(rdi: i64, rsi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function print_u64_width(rdi: u64, rsi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function print_end() returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function print_bytes(rdi: reads *u8, rsi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function eprint_text(rdi: reads *u8) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function eprint_i64(rdi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function eprint_u64(rdi: u64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function eprint_char(rdi: u64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function eprint_hex(rdi: u64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function eprint_i64_width(rdi: i64, rsi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function eprint_u64_width(rdi: u64, rsi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function eprint_end() returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function eprint_bytes(rdi: reads *u8, rsi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function print_f64(xmm0: f64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function print_f64_places(xmm0: f64, rdi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function print_f32(xmm0: f32) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function print_f32_places(xmm0: f32, rdi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function eprint_f64(xmm0: f64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function eprint_f64_places(xmm0: f64, rdi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function eprint_f32(xmm0: f32) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/print_c.j10	function eprint_f32_places(xmm0: f32, rdi: i64) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/sort.j10	const SORT_I32 = 1
lib/sort.j10	const SORT_U32 = 2
lib/sort.j10	const SORT_I64 = 3
lib/sort.j10	const SORT_U64 = 4
lib/sort.j10	const SORT_F64 = 5
lib/sort.j10	const SORT_TEXT = 6
lib/sort.j10	const SORT_DOWN = 16
lib/sort.j10	function sort_i64(rdi: *i64, rsi: i64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11, xmm0, xmm1, xmm2
lib/sort.j10	function sort_u64(rdi: *u64, rsi: i64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11, xmm0, xmm1, xmm2
lib/sort.j10	function sort_f64(rdi: *f64, rsi: i64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11, xmm0, xmm1, xmm2
lib/sort.j10	function sort_text(rdi: **u8, rsi: i64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/sort.j10	function sort_text_reads(rdi: *reads *u8, rsi: i64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/sort.j10	function sort_records(rdi: *u8, rsi: i64, rdx: i64, rcx: reads *i64, r8: i64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11, xmm0, xmm1, xmm2
lib/sort.j10	note 2026-12-19 sort_records
lib/strbuf.j10	struct StrBuf { p: *u8, length: i64, room: i64 }
lib/strbuf.j10	function strbuf_init(rdi: *StrBuf) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/strbuf.j10	function strbuf_add(rdi: *StrBuf, rsi: reads *u8) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/strbuf.j10	function strbuf_add_bytes(rdi: *StrBuf, rsi: reads *u8, rdx: i64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/strbuf.j10	function strbuf_add_i64(rdi: *StrBuf, rsi: i64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/strbuf.j10	function strbuf_add_u64(rdi: *StrBuf, rsi: u64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/strbuf.j10	function strbuf_insert(rdi: *StrBuf, rsi: i64, rdx: reads *u8) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/strbuf.j10	function strbuf_remove(rdi: *StrBuf, rsi: i64, rdx: i64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10
lib/strbuf.j10	function strbuf_find(rdi: reads *StrBuf, rsi: reads *u8, rdx: i64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10
lib/strbuf.j10	function strbuf_replace(rdi: *StrBuf, rsi: reads *u8, rdx: reads *u8) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/strbuf.j10	function strbuf_compare(rdi: reads *StrBuf, rsi: reads *u8) returns rax: i32 changes rcx, rdx, rdi, r8
lib/strbuf.j10	function strbuf_free(rdi: *StrBuf) changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/strings.j10	function str_length(rdi: reads *u8) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/strings.j10	function str_compare(rdi: reads *u8, rsi: reads *u8) returns rax: i32 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/strings.j10	function str_copy(rdi: reads *u8, rsi: *u8, rdx: i64) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/strings.j10	function str_find(rdi: reads *u8, rsi: u8) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/strings.j10	function bytes_equal(rdi: reads *u8, rsi: reads *u8, rdx: i64) returns rax: i32 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/strings.j10	function str_to_i64(rdi: reads *u8, rsi: *i64) returns rax: i32 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/strings.j10	function str_to_u64(rdi: reads *u8, rsi: *u64) returns rax: i32 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/strings.j10	function str_to_f64(rdi: reads *u8, rsi: *f64) returns rax: i32 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/term.j10	const KEY_CTRL_C = 3
lib/term.j10	const KEY_TAB = 9
lib/term.j10	const KEY_ENTER = 13
lib/term.j10	const KEY_ESCAPE = 27
lib/term.j10	const KEY_BACKSPACE = 127
lib/term.j10	const KEY_UP = 256
lib/term.j10	const KEY_DOWN = 257
lib/term.j10	const KEY_RIGHT = 258
lib/term.j10	const KEY_LEFT = 259
lib/term.j10	const KEY_HOME = 260
lib/term.j10	const KEY_END = 261
lib/term.j10	const KEY_INSERT = 262
lib/term.j10	const KEY_DELETE = 263
lib/term.j10	const KEY_PAGE_UP = 264
lib/term.j10	const KEY_PAGE_DOWN = 265
lib/term.j10	const KEY_F1 = 266
lib/term.j10	const KEY_F2 = 267
lib/term.j10	const KEY_F3 = 268
lib/term.j10	const KEY_F4 = 269
lib/term.j10	const KEY_F5 = 270
lib/term.j10	const KEY_F6 = 271
lib/term.j10	const KEY_F7 = 272
lib/term.j10	const KEY_F8 = 273
lib/term.j10	const KEY_F9 = 274
lib/term.j10	const KEY_F10 = 275
lib/term.j10	const KEY_F11 = 276
lib/term.j10	const KEY_F12 = 277
lib/term.j10	const KEY_RESIZE = 300
lib/term.j10	const KEY_UNKNOWN = 301
lib/term.j10	const COLOR_BLACK = 0
lib/term.j10	const COLOR_RED = 1
lib/term.j10	const COLOR_GREEN = 2
lib/term.j10	const COLOR_YELLOW = 3
lib/term.j10	const COLOR_BLUE = 4
lib/term.j10	const COLOR_MAGENTA = 5
lib/term.j10	const COLOR_CYAN = 6
lib/term.j10	const COLOR_WHITE = 7
lib/term.j10	const COLOR_BRIGHT = 8
lib/term.j10	const COLOR_DEFAULT = 16
lib/term.j10	function term_start() returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/term.j10	function term_end() returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/term.j10	function term_exit(rdi: i32) returns never
lib/term.j10	function term_fail(rdi: reads *u8, rsi: i32) returns never
lib/term.j10	function term_clear() changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/term.j10	function term_move(rdi: i32, rsi: i32) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/term.j10	function term_color(rdi: i32, rsi: i32) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/term.j10	function term_style_reset() changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/term.j10	function term_cursor_hide() changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/term.j10	function term_cursor_show() changes rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/term.j10	function term_size(rdi: *i32, rsi: *i32) returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/term.j10	function term_flush() returns rax: i64 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
lib/term.j10	function term_key() returns rax: i32 changes rcx, rdx, rsi, rdi, r8, r9, r10, r11
```

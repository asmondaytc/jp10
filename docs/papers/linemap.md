# The line map and the build ID

Approved by Ted on December 24, 2026. It is in C on main, in `f3ac36d`, `eacf0bf` and `842317f`, and in `self/check`. Nothing in it is open.

`jp10 build sum.j10` makes the program `sum`, and beside it `sum.jplmap`: a text file that says which addresses came from which line. `jp10 run` builds, so it writes one too.

## The format

One entry to a line. Fields have one space between. The first word says what the entry is. A name or a path is the last field and goes on to the end of the line, so it may have spaces.

This is the whole map of `tests/sum.j10`:

```
jplmap 1
id a0fbc8d9fc8acc41ce7f4a29b6f2c9557e88093f
build plain
file 1 365 74135985782b0bf2 sum.j10
func 401000 40103b 1 10 23 start
loop 401006 401016 1 14 18 start_loop1
line 401000 401006 1 13
line 401006 40100d 1 15
line 40100d 401010 1 16
line 401010 401014 1 17
line 401014 401016 1 18
line 401016 401021 1 20
line 401021 40102f 1 21
line 40102f 40103b 1 22
end 11
```

`tests/map/loops.j10` also has a library and loops with names of their own. Some of its lines:

```
file 2 40547 bc6e56a88d98865a /home/me/jp10/lib/print.j10
func 4010a4 4010b9 2 221 227 print_text
loop 401005 401027 1 20 33 count_loop1 outer
```

| Entry | Fields |
|---|---|
| `jplmap` | the version of the format, always the first line |
| `id` | the program's build ID, 40 hex digits |
| `build` | `plain`, `check`, `test` or `check test` |
| `file` | its number, its size in bytes, its checksum, its path |
| `func` | from, to, file, first line, last line, name |
| `loop` | from, to, file, first line, last line, label, and its own name if it has one |
| `line` | from, to, file, line |
| `end` | how many entries there are between `build` and this one |

- **Addresses** are hex, small letters, no `0x`: as `objdump`, `nm` and `perf` print them. Numbers of any other kind are decimal. A range has its first address in it and its last one not. They are the addresses the program runs at: JP10's programs are at fixed addresses, with C too.
- **Order:** `file` by number, then `func`, `loop` and `line`, each by its first address. A loop inside another comes after it. No two `line` ranges share an address, and no two `func` ranges, so a reader can search by halves.
- **A line may have several ranges.** A range with nothing in it is left out.
- **The checksum** is XXH64 of the whole file, 16 hex digits. `lib/hash` has it, so a JP10 program checks a file with one call of `hash_file`. It is of the bytes the translator read, not of the file read again.
- **A path** is whole for a library in JP10's own `lib/`. For the program, and for any other library, it is the name alone, since they are in the folder of the map. So a folder can be moved. A newline in a path is `\n`, and a `\` is `\\`.
- **`end`** is there so that half a map is not taken for a map.
- **The start of a loop** is where it is repeated from. A jump at the top of a loop runs once, before that, and is not in its range.
- **A name in a library** is as in the program's symbols: `print.flush`. `start` is `start`, also in a program that uses C, where the symbol is `main`. A loop has its label as `jp10 asm` shows it, so there it is `main_loop1`.
- **New entries** may come later under the same version. A reader passes over a first word it does not know. The version goes up only when an old reader would read something wrong.

## The build ID

`ld --build-id=sha1`, and `gcc -Wl,--build-id=sha1` for a program that uses C: gcc has it on in some systems and not in others. The translator reads the ID back from the program and writes it in the map. A profiler compares the two, and refuses a map that is of another program.

Measured on `sum`: 88 bytes more, and no address moves. The same source, built twice in the same folder, has the same ID. In another folder it has another one, since the folder is in the debug information.

The ID is of the program, and the checksums are of the source. Changing a word in a comment gives a program with the same ID. The checksum is what shows it.

## How the addresses are found

The translator does not know them: `as` and `ld` decide. It puts labels of its own in the `.s`, and at the end a table of how far each is from the first function. `ld` leaves the table out. After linking the translator reads the table from the `.o`, and the address of `start` (or `main`) from the program.

**The labels** are `.Ljp10_map1` and up, in one count for the whole `.s`:

- one after each `.loc`, but where an `asm` block has none (below);
- one at the end of each function, before its `.cfi_endproc`;
- one after the routine of `--check`.

**The table** stands just before `.section .note.GNU-stack`:

```
	.section	.jplmap,"e"
	.long	LABEL-FIRSTFUNCTION
```

Its entries are four bytes each, in this order:

1. the start and the end of each function, as they are in the `.s`;
2. the start and the end of `--check`'s routine, `.Ljp10_check_fail`, if it is there;
3. the start and the end of each loop, `.LNAME_loopN` and `.LNAME_loopN_end`, in the order their first labels stand;
4. each label that is after a `.loc`.

A loop that is left out of the map has no entry. A line goes on to the next label of its function, or to the function's end.

Tried by hand with a script on `sum`, `tests/csort.j10`, which uses C, and `self/check.j10`: the program is byte for byte the one without the table. `as` takes 0.13 s for `self/check` where it took 0.11.

`jp10 asm` does not show the labels or the table, as it does not show `.loc`. Nor does a message about a line `as` refused.

The other way is to read `.debug_line`. It needs no table, but a reader of that packed format in both translators, for each version of it that `as` writes, and it has no loops.

## asm blocks

`as` cannot write the distance between two sections as a number, and a label in lines it skips or repeats is not there, or is there twice. So a label in the wrong place would stop a program that builds today.

**A harmless block** has a label at each of its lines. In it, each directive is one of these, or begins with `.cfi_`:

```
.byte .2byte .4byte .8byte .short .word .hword .value .int .long .quad .octa
.float .single .double .ascii .asciz .string .zero .skip .space
.align .balign .p2align .globl .global .local .weak .hidden .type .size
```

A directive stands first in a statement: at the start of a line or after a `;`, and after any labels. What is in a string, or a character such as `$';'`, is none. A comment with `/*`, or a string that goes on over the end of a line, makes a block not harmless.

**Any other block** has one label, at its first line inside the braces, and all of it counts as that line. What it puts in another section is in no entry.

**A block that leaves something open:** a section other than `.text`, an `.if`, a `.macro`, `.rept` or `.irp`, or a comment. From there to the end of the block that closes it there is no label, and all of it counts as the first line of the block that opened it. A loop that begins or ends in between is not in the map. Each function starts with nothing open.

What follows the section, one directive at a time:

| Directive | It is |
|---|---|
| `.text`, `.subsection` | `.text`, but with a number other than 0 after it another section |
| `.section NAME`, `.pushsection NAME` | `.text` if NAME is `.text` itself, with or without quotes |
| `.data`, `.bss` | another section |
| `.popsection` | what it was before `.pushsection` |
| `.previous` | the section before the last change |

The translator's own changes count too. After a text of its own, for `print` or `--check`, it writes `.text`. So what follows is in `.text`, also when an `asm` block had left it, and `.previous` then means `.rodata`.

A section directive inside a `.macro` or `.rept` is passed over: it comes and goes with what repeats it.

**Data and `.balign`** in a harmless block belong to the line that wrote them. `objdump` has those bytes at the line before, and both map checkers allow for that.

## --check and test builds

They write a map like any other, and `build` says which they are. Profiling one measures the tests too, so a profiler should say so.

With `--check` a test that fails goes to code after the function. It has the line it tests, so the line has two ranges, as 15 and 16 of `tests/sum.j10` do:

```
line 401006 40100f 1 15
line 40100f 401014 1 16
line 401014 401018 1 17
line 401018 40101a 1 18
line 40101a 401025 1 20
line 401025 401033 1 21
line 401033 40103f 1 22
line 40103f 40104f 1 15
line 40104f 40105f 1 16
```

The routine they all go to has no line. It is a function of file 0, `func ... ... 0 0 0 jp10.check_fail`, and has no `line` entries.

A test build's own code counts for the line it stands at, as in the debug information.

## Libraries

- Each library the program uses is a `file`, also one whose functions are not in the program. `lib/syscalls.j10` is none: it has no code.
- Its functions, loops and lines are there as the program's are. Only what the program reaches is in it, so only that is in the map.
- C's own libraries, and what gcc puts in front of `main`, are not in the map. An address outside every `func` is not JP10's: a profiler looks at the caller, or says "outside JP10".
- `jp10 check` of a library writes no map, as it makes no program.

## Writing it

- **It never writes over a file it did not make**, as the program does not. A `sum.jplmap` that does not start with `jplmap ` stops the build before anything is written. So does a folder, a pipe, or a link to nothing. A link to a map is replaced by the new map.
- **A program is never left without its map,** nor a map beside another program.
  - A source that `jp10` or `as` refuses leaves the old program and its map as they were. So does a signal while `as` works.
  - The old program and its map are removed together, just before `ld` starts, or `gcc` for a program that uses C. The program goes first, as a map alone does no harm.
  - From there until the new map is in its place, whatever stops the build leaves neither, also when `ld` had already written the program: it fails, is missing or is killed, a signal stops `jp10`, or the map cannot be made.
- The new one is written beside it under another name, `sum.jplmap.XXXXXX`, and then renamed. Its permissions are those of any new file.
- There is no option to leave it out. On December 29, 2026 `self/check`'s is 1.2 MB, for a program of 0.8 MB and 2.2 MB of source with its libraries. `sum`'s is 372 bytes.

## The messages

`X` is the program's path, as other messages show it. The status is 1.

```
jp10: error: cannot make the line map X.jplmap: there is a file of that name, and jp10 did not make it
    The map goes beside X.j10, named after it.  Rename that file, or delete it if you do not need it.
```
```
jp10: error: cannot make the line map X.jplmap: there is a folder of that name
    The map goes beside X.j10, named after it.  Rename the folder, or the .j10 file.
```
```
jp10: error: cannot write X.jplmap
    Check that you can write to that folder, and that the disk is not full.
```

When the old map cannot be removed, the second line of that one is only `Check that you can write to that folder.`

```
jp10: error: cannot make the line map: X has no build ID
    The program needs as and ld from binutils; if they are, this is a bug in jp10.
```

The same message has the path of the `.o` or the program, and one of these, for what no `as` or `ld` from binutils does: `is not there`, `is not a 64-bit ELF file`, `is cut short`, `has no symbol for start`, `has not the table of its lines`.

## What else changes

- `.gitignore`: `*.jplmap`.
- The tests that list a folder after a build, and `tests/build-files.sh`: a map written by hand is kept, and none is left after a failure or a signal.
- The reference: a chapter with the format, and the build ID.
- `self/`: its reader of symbols and files is there already, and so is XXH64 in `lib/hash`. In C the hash is new, about 50 lines.

## How the gate proves the two are the same

1. **The same bytes.** `self/atest.sh` builds every program with both translators, plain, with `--check`, in the test build, and with `--check` in the test build. It compares the `.s`, the program and the map, byte for byte. Both build in the same folder under the same name, so the ID is the same too, or something is wrong.
2. **The right bytes.** Two translators can agree and both be wrong. `tests/mapcheck.sh` compares a map with tools that know nothing of it: lines with `objdump --dwarf=decodedline`, functions with `nm -S`, loops with the labels of `as --keep-locals`, the ID with `readelf -n`, and checksums with the XXH64 in C of `tests/tools/hashagree`. It also looks at the order, that no two ranges share an address, and that a function's lines cover it. It runs in `make check` and `make test` on `./jp10`, which is `self/check` since 2.0, `make test` with many more programs. The gate runs it on `self/check` too, on a few programs, and point 1 holds the map of `./jp10-seed` to the same bytes.
3. **When it goes wrong.** A map written by hand, a folder that cannot be written to, a failing `as` and `ld`, a signal, and an `asm` block that changes section: the same files left, the same message and the same status from both.
4. **That the tests can fail.** Rows in `self/broken.sh` and `.mut` files in `tests/`: an end one too far, a loop's label for another's, a library's file number, a checksum of one byte less, the ID of the program before.

Point 2 was tried by hand on `self/check` too, on December 29, 2026, in all four builds: its map has 41,685 `line`, 1,364 `func` and 1,075 `loop` entries in the plain build, and all agree. `tests/mapcheck.sh` still ends with a failure there, "the .s without the table still has some of it": the translator has the names of the labels and of the table in texts of its own.

## Decided by Ted

1. **Addresses are hex.** They match every other tool. `lib/strings` reads decimal only, so a JP10 reader needs a loop of about ten lines.
2. **There is no option to leave the map out.**
3. **A build whose map cannot be written fails,** and leaves neither the program nor the map.
4. **An `asm` block that leaves `.text` without returning** puts no labels until the block that returns.
5. **Data and `.balign` bytes belong to the line that wrote them,** and both map checkers allow for it.

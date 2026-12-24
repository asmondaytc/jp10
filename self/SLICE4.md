# Slice 4

The lowering, the writer and the build driver. `src/lower.c` is 14,358 words with comments and 10,391 without. `src/write.c` is 3,645 with comments and 2,594 without. The stops below use `sh self/size.sh`: a comment is removed, a blank line is dropped, and a word is text separated by spaces. Four times that count is the stop. The language stays as it is. Awkward rules are counted in each piece, not proposed as changes.

Main `d6c0c00` is merged as `011af68`. `make check` after that merge: 2607 passed, 0 failed, 4 skipped. The three nasmkit dupes skips, and `apps/jpterm/jpwide.j10`, which needs the glibc locale data `widths.sh` was made from. A skip is not a pass. `make test` was not run.

A file's assembly matches only when every construct in it is lowered and spelled. The smallest programs in the suite are a string and two system calls, as in `tests/hello.j10`. The straight-line work is one piece for that reason. Declaration-only files are its first matches, then the system-call programs, then the rest. Each of those is a milestone: a WIP commit, and a line here saying what matches and what is next.

`jp10 run` matches the C. The C runs the program with `system`. `lib/process` would wait for the process group and stop it when JP10 is stopped, which is what `build` already does. That change goes into the C on main first. Until then the JP10 version uses the same `system` path.

## Pieces

1. The library loader, `main.c` lines 60–397. 1,227 words. The stop is 4,908. The 13 loader errors, and the 21 where and public runs, match here. The stack-size file stays later.
2. Straight-line programs, the listing, and the `.s`. `lower.c` lines 1–434, 560–1182, 1504–2120 and 2634–3102, `write.c` except lines 435–524, and the `asm` command at `main.c` lines 1153–1203. 9,490 words. The stop is 37,960. Milestones: declaration-only files, then `tests/hello.j10` and the other system-call programs, then the rest. The stack-size error matches in this piece, because `jp10 check` runs the lowerer.
3. `if`, loops, `break`, `continue`, `preserve` and `return`. `lower.c` lines 2121–2632. 1,675 words. The stop is 6,700.
4. Decimals. `lower.c` lines 1183–1502. 1,253 words. The stop is 5,012.
5. `--check` and the test build. `lower.c` lines 436–558 and `write.c` lines 435–524. 727 words. The stop is 2,908. The `test_build` and `check_build` arms inside earlier functions are counted with those functions in piece 2. This piece turns the flags on.
6. The build driver. `main.c` lines 399–417, 419–873 and 1205–1243. 2,047 words. The stop is 8,188. The work folder is `jp10-build-XXXXXX`. A program is written beside the source only when that path is missing or is a program JP10 made. The folder goes on the normal way out, on an error, and on every signal that stops JP10. `as`, `ld` and `gcc` are waited for as a group, through `lib/process`.

Together 16,419 words. Four times that is 65,676. Pieces 2 through 5 are all of `lower.c` and all of `write.c`.

## The comparison

`self/test.sh` compares `./jp10 asm` with the JP10 translator on every file the checker uses: stdout, stderr, status, and the `.s` a build writes. The `.s` is copied by a stand-in `as` at the front of `PATH`, which then runs the real `as`. A file that needs a construct this piece has not lowered is later. A file whose constructs are in the piece, and which differs, is a failure. The slice is finished when nothing is later, the translator builds itself, and for that source `asm` and the `.s` match the C translator.

## Piece 1

The loader is in. A library already being read is the cycle error. A name with a copy in the program's folder and a different copy that comes with JP10 is the two-libraries error. A name in neither place is the missing-library error, and `ncurses` has its own text. A program found in the program's folder is not a library. After the uses of a program, a library reached only through another library is the "needs use" error. `where` and `names` still refuse a library before reading its uses. `check`, `public` and `regs` still accept one.

The growth since `d63b51e` is 507 lines, 2,054 words, 14,604 characters. That is 1.67 times the 1,227-word slice. The stop is 4,908 words, so this piece is under it by 2,854. The whole checker is 27,489 lines, 110,982 words, 824,635 characters.

`./jp10 check self/check.j10` and `./jp10 build self/check.j10` both finished with nothing on stderr. `sh self/test.sh`: reader 1012 files, parser 965, checker 968 files, 967 matched, none failed, strict 229, later-accept 1, later-differ 0, padding-only 0, later-warn 0. The one later file is the stack-size error. where and public: none failed, none later. regs: none failed, 1 later, the same stack-size file.

No `else if`. The tests for "both files exist" and "neither file exists" are two nested `if`s where C writes `&&`.

## Piece 2 milestones

Declaration-only files: in. A file with no function body. `self/check asm FILE` prints the same listing as `./jp10 asm`: the numbered source, then data, buffers and text, then `.section .note.GNU-stack,"",@progbits`. A private name in a library is `library.name`. A string written in a data value is `.LstrN`.

`tests/hello.j10` and the other system-call programs: in. A program whose code is only calls of system calls. The listing matches `./jp10 asm`, and `self/check build FILE` writes the same `.s` and assembles it: stdout, stderr, status, and the assembly text. Three of them assemble: `tests/hello.j10`, `tests/text.j10`, and `tests/libs7/notlib/helper.j10`. A file that needs another construct is later. `self/sh.j10` holds `system`, `getenv`, and `mkdtemp`, because a program cannot have a c line.

Growth of `self/check.j10` since `1143b7a` is 1,637 lines, 5,652 words, 46,195 characters. `self/sh.j10` is 5 lines, 23 words, 170 characters. The piece stop is 37,960 words, so this milestone is under it by 32,285. `sh self/test.sh`: reader 1019 files, parser 968, checker 974 files, 973 matched, none failed, later-accept 1, where and public none failed and none later, regs none failed and 1 later. The one later file is the stack-size error. The listing: 974 files, 266 matched, 708 later, 3 built, none failed. `./jp10 build self/check.j10` finished with nothing on stderr.

`.len` is the text-length operator, so the field is read as `name[0].len`. There is no `else if`. A large value is addressed with `via rdx`. A private name is printed as two pieces with a dot between them. The bytes of a string are quoted by hand, and an unprintable byte is three octal digits counted down by 64 and by 8. A global a function reads is named in its `uses`, and one it writes in its `changes`, and every caller repeats that.

The rest of the straight-line instructions: in, for a program whose code is `mov`, `add`, `sub`, `and`, `or`, `xor`, `cmp`, `test`, `inc`, `dec`, `neg`, `not`, `lea`, `shl`, `shr`, `sar`, `rol`, `ror`, and calls of system calls. A regs or stack line may continue on the next line. An argument of a system call may be a register or a memory place. A named stack slot is addressed from `%rsp`, and the frame is that named area: `subq` at the start of the function. The listing matches `./jp10 asm`. When both builds succeed, the `.s` matches too: stdout, stderr, status, and the assembly text. Twenty-eight files assemble, among them `tests/escapes.j10`, `tests/pointers.j10`, `tests/forms/count.j10`, `tests/forms/table.j10`, `tests/checks/shift_negative.j10`, and `tests/checks/index_stack.j10`. The stack-size error matches, on `check`, `asm`, and `regs`. It is `tests/errors/check_stack_too_big.j10`, the file that was later for the checker and for the register walk.

`imul`, `div`, and `fit` stay later. So does a call that is not a system call, including `mov name(...)`, and the `ret` at the end of a function that returns. A preserve, and the outgoing area of a C call, are not in the frame yet. An odd index is multiplied with `imulq $scale, %reg, %reg`.

Growth of `self/check.j10` since `1143b7a` is 2,860 lines, 10,433 words, 82,132 characters. `self/sh.j10` is still 5 lines, 23 words, 170 characters. Together that is 10,456 words. The piece stop is 37,960 words, so this milestone is under it by 27,504. `sh self/test.sh`: reader 1019 files, parser 968, checker 974 files, 974 matched, none failed, later-accept 0, where and public none failed and none later, regs none failed and none later. The listing: 974 files, 479 matched, 495 later, 28 built, none failed. `./jp10 build self/check.j10` finished with nothing on stderr.

Of those 495, the first construct that leaves the file later: `call` of something other than a system call 88, `return` 85, `loop` 47, `mov` of a call 36, `if` 35, `je` 29, `preserve` 29, `idiv` 29, `asm` 24, `imul` 14, `fit` 11, a library rather than a program 11, `jg` 8, `addsd` 7, `ucomisd` 5, `mulsd` 4, `div` 3, `jl` 3, `jo` 3, `cvtsi2sd` 3, no system call in the body 3, `jge` 2, `jne` 2, `jb` 2, `restore` 2, and one each of `break`, `jmp`, `jp`, `cvtss2sd`, `cvttsd2si`, `getpid()`, `hello`, `print("Hello\n")`, `5`, and `}`.

`return`: in. A bare return at the end of a function is the `ret` under the closing brace. A return that is not last is `jmp .Lname_exit`, and the label and `ret` are on the closing brace. A `return` of a value moves that value into the result register first. A named stack slot is given back with `addq` before the `ret`. Fifty-three files whose code was straight except for `return`, and which call a system call, now match. A file with no system call stays later. Growth of `self/check.j10` since `1143b7a` is 3,047 lines, 11,136 words, 88,114 characters. With `self/sh.j10` that is 11,159 words, under the stop by 26,801. `sh self/test.sh`: reader 1019 files, parser 968, checker 974 matched, none failed, later-accept 0, where and public none later, regs none later. The listing: 974 files, 532 matched, 442 later, 28 built, none failed.

The harness compares every file `./jp10` refuses, whatever is in it, since nothing of it is lowered, and a library whose code is in the piece. That took later from 442 to 186 with no change to the translator: 250 refused files and 6 libraries. Each build starts with no `.s` left from the file before, and a program's own libraries are copied beside it.

## Piece 3

`if` with `&&` and `||`, `else`, loops, named loops, the conditional jumps, `break` and `continue`: in. `preserve` and `restore` are the rest of the piece, and stay later. So does a function with decimals, whose tests are piece 4.

The steps of a function are no longer found again for each line of the listing. `lower_func` walks the function once, in the order the steps run, and writes them into `gasb`; `step_line` notes the source line of each piece and where it starts. The `.s` is `gasb` as it is. The listing puts each piece under its line. A return's jump to the way out is taken back by `drop_jump` when only labels follow it, as `drop_jump_to` does in C. Each string argument gets its number once, in `number_texts`.

Faults of piece 2 are fixed. No file the comparison had reached them. A place reached through a pointer in memory, as in `head.val`, was written as nothing. `add`, `inc`, `cmp` and the others did not extend a small index, or multiply an odd-sized one. An odd-sized item indexed by a 64-bit register was multiplied from the scratch register, not from the index. `cmp` with a larger first operand was extended the wrong way round. A private name of a library is `library.name` where it is used, not only where it is defined.

`self/asm/` has three programs for `self/atest.sh`: every form of control flow, the same as a library, and addresses that need scratch registers.

No language change was needed.

Growth of `self/check.j10` since the harness commit `b431843` is 661 lines, 2,399 words, 17,362 characters, and `self/ptree.j10` has one field more, 2 words. The piece stop is 6,700 words. `sh self/test.sh`: reader 1022 files, parser 971, checker 977 files, 977 matched, none failed, later-accept 0, where and public none later, regs none later. The listing: 977 files, 803 matched, 174 later, 40 built, none failed.

## Piece 2, a fault found after piece 3 began

The arguments of a system call were loaded from left to right. `write(c, b, a)` wrote `rdi` before it read it. `emit_args` is C's `load_arguments` now, without decimals and C's own arguments: a load waits until no other one reads its register, `xchg` turns a circle, and a value extended in its own register comes last. A name from a library's text is `library.name`. `self/asm/args.j10` has the cases. Growth 514 words, counted to piece 2: its stop is 37,960, and with the 11,159 before piece 3 it is at 11673.

The data section was wrong in the same way: in a program's `.s`, a text or a string in an array became a number, and a text that nothing uses was written. The listing and the `.s` had a writer each for the three sections. There is one now, in `gasb`, as for the functions, and it numbers the strings of data first. The functions are lowered once and thrown away, to see which texts they use. `self/asm/data.j10` has the cases. This made the checker 1,139 words shorter, so piece 2 is at 10,534. `sh self/test.sh`: checker 979 files, listing 979 files, 805 matched, 739 refused, 174 later, 42 built, none failed.

`start`'s arguments were never loaded: the count is at the stack pointer, and the list 8 bytes after it. `emit_open` does it now, and `self/asm/entry.j10` has the case. That is 100 words more, so piece 2 is at 10634. `sh self/test.sh`: checker 980 files, listing 980 files, 806 matched, 739 refused, 174 later, 43 built, none failed.

## Piece 3, calls of JP10 functions

`call f(...)`, `mov f(...), place` and `return f(...)`: in, for functions of the file, of a library, and system calls. So are `print` and `eprint`, which are the calls the checker makes of them. The result is extended into its place, through `r11` when that is in memory. A call that never returns ends its block, so no jump comes after it. A call of C, a file that uses C, and a call that takes or gives a decimal stay later.

A `.s` has the libraries now: a `.file` for each, after those it uses, then the data of every file, the buffers, the texts that something uses, and the functions the program reaches. A listing has only the file asked about.

The harness counts the two apart. `later` is a file whose listing is not compared. `built-later` is a program whose listing matches, and whose `.s` has a library function that is later, such as `print.put_text`, which has a `preserve`. It is read from the source of the functions in C's `.s`, and not asked of the translator. `./jp10` has the whole path of `lib/` built in, and `self/check` says `lib/`, so the harness takes the folder off in the `.file` lines of C's `.s`.

The test programs are `self/asm/calls.j10` and `reach.j10`, with `callslib.j10` and `calldeep.j10`. Six mutants of the new code were tried, and all six fail: the library's name left off, the libraries in the wrong order, a result not sign-extended, a call that never returns forgotten, every library function written out, and the wrong register stored.

Growth of `self/check.j10` since `c871cf3` is 260 lines, 992 words. The stop for calls was 2,735: what control flow left of piece 3's 6,700, less 1,564 for `preserve`. Piece 3 is at 3,393.

`sh self/test.sh`: reader 1029 files, parser 978, checker 984 files, all matched. Listing: 984 files, 867 matched, 739 refused, 117 later. `.s`: 56 matched, 44 built-later. None failed.

## The fixes to piece 2, each with a test that fails without it

The translator from before each fix was built again and run on that fix's test: `3e2786c` on `args.j10`, `ea30ed7` on `data.j10`, `c3c2dbf` on `entry.j10`. Each gives another listing than `./jp10`. With the fix, each agrees.

A fix has more than one part, so `sh self/broken.sh` breaks them one line at a time: 25 lines, in copies of `self/check.j10`, each compared with `./jp10` on the listing and the `.s` of its test. The first run missed three. `args.j10` had no circle through memory, no 32-bit register that moves whole, and no register that goes before a number; it has now. `entry1.j10` is new: a `start` with no stack names. So is `argslib.j10`: a library shown on its own, with private names. All 25 are caught. The script first checks that the copy with nothing broken agrees. It takes about 15 seconds, and is not part of the gate.

`sh self/test.sh`: listing 986 files, 869 matched, 739 refused, 117 later; `.s` 57 matched, 44 built-later. None failed.

## Settled: the path of lib/ in a .s

For each library that comes with JP10, `./jp10` wrote `.file 2 "/home/.../lib/print.j10"` and `self/check` wrote `.file 2 "lib/print.j10"`. The frozen C check needs the same bytes. `./jp10` has the whole path built in by the Makefile; `self/check` had `lib/` written in it, so it also found its libraries only from the top of the tree.

Now `make` writes `self/where.j10`, a small library with two public texts: the whole path of the `lib/` folder, and of `syscalls.j10` in it. Git ignores the file, and the harness makes it before it builds `self/check`. `./jp10` has not changed. The `sed` in `self/atest.sh` that took the folder off is gone, and the `.s` files are compared as they are, to the byte. What `check.j10` did to put the folder back, from `.jp10-folder`, is gone too: it is 787 words shorter. A message still names a library `lib/NAME.j10`, through `show_path`, as C's `shown_path` does.

`make` builds `self/check` too. `make install DIR=FOLDER` copies `self/`'s files to `FOLDER/self`, writes a `where.j10` there with the installed folder, and has the installed `jp10` build `FOLDER/self/check`. `self/itest.sh`, part of the gate, installs in a scratch folder and builds from another one: the `.s` files and the listings are those of the installed `jp10`, and name its `lib/`.

## Piece 2, the largest frame, in the libraries too

A frame has to fit in a signed 32-bit size. `./jp10` refuses a larger one in any function that goes out, and `self/check` looked only at the file asked about, so it took a program that reaches such a function in a library. `libs_limit` looks at them now, each library after those it uses, once it is known what the program reaches. `self/asm/big.j10` and `small.j10` have the cases, with `biglib.j10` and `bigdeep.j10`, and `self/broken.sh` has three rows for it. That is 92 words more, so piece 2 is at 10,726.

## Piece 3, preserve and restore

In, both the block and the plain line, for the registers named or for all the function names. Each preserve has its own stack slots, in the order of the source, under the stack names. `FuncDef.kept` is their size, and `lay_slots` puts the names above it.

A block puts its registers back at its closing brace, unless its last line leaves. A `return` puts back every block it is in, the innermost first, after the value is in its register. A `break` or `continue` puts back the blocks inside the loop it goes to. With a jump, the opposite jump goes round that, so the registers go back only if the jump is taken. The blocks are in the same chain as the loops, `LoopAt`.

A plain `restore` needs to know which preserve each register comes from. The checker's walk knows, and writes it on the statement, in `Stmt.from`. Decimal registers are saved with `movsd`, as in C; that was tried by hand, since a file with decimals is later for the harness.

The largest frame counts these slots too: `keepbig.j10` is refused only because of one. `keep.j10`, `keep2.j10` and `keeplib.j10` are the other tests. `self/broken.sh` has 14 rows for this part, and catches all 42 of its rows.

Growth is 744 words, with `self/ptree.j10`; the stop was 1,564. `number_saves` and `list_saved` took the place of three older functions that only counted. Piece 3 is at 4137 of 6,700, and is done.

`sh self/test.sh`: reader 1039 files, parser 988, checker 994 files, all matched. Listing: 994 files, 894 matched, 743 refused, 100 later. `.s`: 65 matched, 54 built-later. None failed.

## Piece 3, the numbers of a call's texts

`./jp10` numbers the strings of a call as it loads them: `f(n, "a", "b")` loads `n`, then `"b"`, then `"a"`, so `"b"` has the lower number. `self/check` numbered them as written. No test compared yet had such a call; `self/ptree.j10` does, and was the first, once `imul` was in. `emit_args` gives the numbers now, and `next_text` finds them in order. `self/asm/texts.j10` is the test, with three rows in `self/broken.sh`. That is 127 words more, so piece 3 is at 4,264 of 6,700.

## Piece 2, imul, fit, div and idiv

In, for whole numbers, so piece 2 has all its instructions. An `imul` of two 8-bit numbers is done in 32 bits. `fit` compares the low part, extended back, or shifts a copy right when the sign changes; its label is `.Lname_fitN`. A division moves the divisor into its scratch register when it has to, stores the answers that go to memory first, and changes `rax` and `rdx` over when each answer goes where the other is.

`check_div` already worked out the scratch registers, the size and the types of the answers. It writes them on the statement now (`Stmt.own`, `scratch`, `div_bits`, `answer_type`), and `emit_div` reads them.

`self/asm/math.j10` has every way through, and `self/broken.sh` has 28 rows for it. The first run missed two: an address of the divisor and one of the number in the same line, and a `u32` constant above 31 bits. The test has both now. 23,000 programs of one random line each, in all sizes and places, with and without `via`, also came out the same as C, the listing or the error; 6,483 of those were accepted. That generator is not kept.

Growth is 1,686 words, with `self/ptree.j10`. Piece 2 is at 12,412 of 37,960.

`sh self/test.sh`: reader 1041 files, parser 990, checker 996 files, all matched. Listing: 996 files, 952 matched, 743 refused, 44 later. `.s`: 105 matched, 44 built-later. None failed. `sh self/broken.sh`: 73 of 73 caught.

## Decimal registers in preserve

These are gated now that decimals are in: `self/asm/dec.j10` has a block and a plain `preserve` with `xmm` registers, and `self/broken.sh` has a row for it.

## Piece 3, asm blocks

In. Each line of a block goes out as it is written, without its indent, under its own source line. `lower.c` lowers a block among the statements, so it counts to piece 3.

A block may name a text, and only the texts a program uses go into it. `asm_all` looks at the blocks of every function that goes out, and marks each text a line names, in any file. A line with a `\` or an `.include` may make names of its own, so then every text goes in. `line_has` looks for a whole name.

Growth is 698 words. Piece 3 is at 4,962 of 6,700. `self/asm/raw.j10`, `rawlib.j10` and `rawall.j10` are the tests, with 8 rows in `self/broken.sh`; the first run missed two, both about a name that is part of another.

`sh self/test.sh`: listing 1003 files, 968 matched, 743 refused, 35 later. `.s`: 149 matched, 7 built-later. The `.s` went up by 44, since the libraries most programs reach have a block. `sh self/broken.sh`: 81 of 81 caught.

## Piece 2, the arguments after `...`, for `jp10 regs`

`jp10 regs` gives the place of each stack name, and that depends on the slots a call of C takes. `out_slots_n` counted only the arguments the description names, not those after a `...`, so the places were 8 bytes off when the count came out odd or even the other way. It counts them all now. `self/asm/dots.j10` has the case: without the fix, both of its places are wrong. The random programs of `self/fuzz.sh` found it.

## Piece 2, calls of C

In, for whole numbers, pointers, texts and callbacks. The C code is `lower.c` 1504-2120 and 2634-3102, which is piece 2.

A program that uses C has `main` for `start`, with the count in `edi` and the list in `rsi`. Every frame in it is 8 past a multiple of 16. The arguments C takes on the stack have slots at the bottom of the frame, below those of `preserve`, and are stored first, through `r11`. A whole number below 32 bits is widened to 32. `al` has the number of `xmm` arguments when the description has `...`. `exit` is C's. A name of ours that C has too goes out as `program.NAME`, or `library.NAME`. `use print` reads `print_c.j10`, in every library that uses it. Every file knows that the program uses C through `is_c`, and C's names through `c_fns`.

gcc links the program, with the libraries its `link` lines name. A library that is not installed stops the build at its line, with C's message. These four functions, 516 words, belong to the build driver, so they count to piece 6, whose stop is 8,188. Not in: the warning that a description was made for another version of the library, which belongs with `jp10 header`.

Growth is 2,618 words, with `self/ptree.j10`: 2,102 to piece 2, which is at 14,568 of 37,960, with the 54 of the fix above, and 516 to piece 6.

The tests are `self/asm/ccalls.j10` with `clib.j10` and `clib2.j10`, `cbig.j10` (a frame that is too large by C's slots) and `cmany.j10` (more arguments than a function of ours can have). `self/broken.sh` has 15 rows for them and for `dots.j10`. `self/atest.sh` compares files that use C now.

`sh self/test.sh`: listing 1009 files, 988 matched, 744 refused, 21 later. `.s`: 154 matched, 12 built-later. `sh self/broken.sh`: 96 of 96 caught.

## The random programs

`sh self/fuzz.sh c|math [COUNT] [SEED]` writes random programs and gives each to both translators: the status, the listing and the messages have to be the same. `c` is calls of C, with arguments of every size and from every place, up to 23 of them, with `...`, callbacks and texts. `math` is `imul`, `fit`, the divisions and the plain instructions. A seed always makes the same programs. The `.s` is not compared, and nothing is run. Programs that differ are kept in `self/scratch/fuzz`.

It found two faults in calls of C that no file of ours had: the arguments after a `...` were not counted in the frame, and a call with more than 15 arguments wrote past its table. `dots.j10` and `cmany.j10` have them now. After that, seed 3: `c` 20,000 programs, 12,758 accepted by `./jp10` and 7,242 refused; `math` 10,000, 2,740 accepted and 7,260 refused. None differs. Decimals are to be a third kind, with piece 4.

## Piece 2, the bits of a decimal constant

The checker made an `f32` of a constant through an `f64`, so it was rounded twice. It refused `340282356779733661637539395458142568447.0` as an `f32`, which C takes. `decimal_bits` rounds the digits once now, straight to the size asked for, and does not use `str_to_f64`. It is one word longer. 38,800 random constants, with ties and the smallest numbers, came out as C's. `self/asm/round.j10` has the hard ones, with 6 rows in `self/broken.sh`.

## Piece 4, decimals

In. The C code is `lower.c` 1183-1502, with the decimal parts of the moves, the calls and the tests elsewhere.

A decimal constant is read from read-only memory. `float_place` puts its bits in a list, `Low.floats`, and makes the operand the place `.LfN`; `put_floats` writes the list after the texts of each file. `emit_move` picks `movsd`, `movss`, `movq` or `movd`. `emit_decimal` has the instructions, `emit_fit_decimal` the `fit` from a decimal, with its two bounds from `fit_bound`, and `dec_test` a test in an `if`. Arguments that wait for each other in a circle are changed over with three `xorpd`, or go through `r11` when only one of the two is an `xmm` register. A decimal moved to where it already is takes no instruction, and then no `.loc`.

Every function is lowered now, so `lowers` and `plain_call` are gone, and `self/atest.sh` compares every file. It has no `later` or `built-later` any more.

Growth is 3,040 words. The stop is 5,012.

`self/asm/dec.j10`, `decif.j10` and `deccall.j10` with `decclib.j10` are the tests, and `self/broken.sh` has 26 rows for them. Five were missed at first, and the tests have those cases now. The three programs were also run, from both builds, with the same output.

`sh self/fuzz.sh dec` is the third kind of random program: instructions, tests, `preserve`, and calls of C and of our own with decimals. Seed 4: 20,000 programs, 9,748 accepted by `./jp10` and 10,252 refused, and none differs.

It found a fault in `./jp10`, not fixed here: an `if` on two decimals that need two registers for their addresses, as in `if a[i] < b[j]` with `i32` indexes, stops with "internal error ... This is a bug in jp10". A test on whole numbers says "this test needs two scratch registers, and if has no via". `self/check` stops with the words of `./jp10`, until `./jp10` has a better message.

`sh self/test.sh`: listing 1014 files, all matched, 744 of them refused. `.s`: 181 built, all matched. `sh self/broken.sh`: 128 of 128 caught. `self/check` builds `self/check.j10`, and the program is the same, byte for byte, as the one `./jp10` builds.

## Piece 5, --check and the test build

In. `self/check asm --check FILE` and `self/check build --check FILE` test what `./jp10` tests: an index into an array of known length, the count of a shift, a division, and an overflow the program does not test itself. `JP10_TEST_BUILD=1` makes the test build: junk in every register that an instruction or a call may destroy, and a test after each call that the callee kept the registers it has to keep. The two work together.

A test is a compare and a jump to a place after the function, which loads its message and goes on to `.Lcheck`. That routine is in the program once, from the table `check_code`. The strings of a function get their numbers as they are lowered now, since a message of `--check` takes a number too. So `number_texts`, `next_text` and `texts_in` are gone.

Growth is 4,105 words, with `self/ptree.j10`. By the C line ranges above, 2,026 of them are piece 5, whose stop is 2,908. The junk, the counts, the division and the calls are arms in functions of the other pieces: 1,976 words to piece 2, 40 to piece 3, 18 to piece 4 and 45 to piece 1.

`self/atest.sh` compares each file `./jp10` accepts three more times: with `--check`, in the test build, and with both. One comparison is left out, the listing of `self/check.j10` in the test build, alone and with `--check`: `./jp10` takes 100 seconds for each. Its `.s` is compared in every mode.

`self/asm/checks.j10` is the test, with 48 rows in `self/broken.sh`, which can name a mode: `check:NAME`, `test:NAME` or `both:NAME`. The programs of `tests/checks` were also built both ways in every mode and run: the same output and the same status.

Random programs found one fault: the result of a call of C that goes to an array was widened before its index was tested, and `./jp10` does it after. `self/asm/ccalls.j10` has the case. `FUZZ_MODE=check`, `test` or `both` sets the mode of `self/fuzz.sh`. Seed 11: 2,000 programs of each kind in each mode, 18,000 in all, and none differs.

Found in `./jp10`, not changed: `--check` does not test an index in an argument, as in `call print(list[i])`. With `i` past the end it prints what lies after the array. `docs/reference.md` says that variable indexes are tested. `self/check` does the same as `./jp10`.

`sh self/test.sh`: listing 1015 files, all matched, 744 of them refused. `.s`: 182 built, all matched. In the other modes: 1369 comparisons, all matched. With 2 jobs it takes 9 minutes. `sh self/broken.sh`: 176 of 176 caught.

## Piece 1, where the libraries are

With a file of system calls of its own, in `JP10_SYSCALLS`, `self/check` looked for JP10's libraries beside that file. They are in `lib/`, wherever the declarations are. `self/asm/ownsys.j10` has the case. The random command lines found it.

## Piece 6, the build driver

In. `self/check` has the command line of `./jp10`: the same commands, options, messages and statuses. `JP10_SYSCALLS` names the declarations, where they were an argument before.

`self/drive.j10` is a new library, with what `src/common.c` and `src/main.c` do around the tools. A tool runs in a process group of its own, through `sh`, and a signal that stops `self/check` stops the tool first: it is asked, and killed after 2 seconds. The handlers are set with C's `signal`, since a callback goes only to a C function, and then changed with `rt_sigaction`: the five signals are held while one is handled. The work folder goes on every way out: at the end, with `atexit` at an error, and in the handler. `lib/process` is not used, as it has no group and no handler of that kind.

A program is written only where nothing is, or where the symbol table names a `.j10` file. `as_refused` shows the line of the `.s` that `as` names, with those around it and the source line it came from. For that, each piece of the lowering keeps its file and the line of its `asm` block.

`jp10 run` uses `system`, as the C does. `regs`, `where` and `asm` take `--text`: `source_bytes` in `self/scan.j10` reads standard input for the file named. A description made for another version of its C library has its warning.

Growth is 5,656 words, with the 516 for the link by gcc from before. The stop is 8,188.

`self/dtest.sh` is the test: 402 command lines, each run by both, with the program compared too, and then `tests/build-files.sh` with `self/check`, whose 45 checks of `build` and `run` all pass. It is part of the gate. `self/broken.sh` has 60 rows for it.

`self/cmdfuzz.sh` is the generator for this piece: random command lines, arguments for `run`, faults that `as` says it found, and changed bytes in the file where the program goes. Seed 11: 1,000 of each kind, and none differs.

`sh self/fuzz.sh`, seed 23, 1,500 programs of each kind in each mode: 18,000, and none differs. `sh self/broken.sh`: 236 of 236 caught.

`sh self/test.sh`: listing 1017 files, all matched, 744 of them refused. `.s`: 183 built, all matched. In the other modes: 1378 comparisons, all matched. The command line: 402 cases, all the same.

The project's own tests, with `JP10=./self/check JP10_QUICK=1 sh tests/run_tests.sh`: sections 1 to 28 pass 2,070 and fail 86, and every failure needs `learn`, `header`, `users` or `regs --probes`, which were not in yet; sections 29 to 33 pass 518 and fail none. That is the quick run, not all of `make test`.

## regs --probes

In, for `tests/tools/regsagree`: `jp10 regs --probes FILE` reads lines of `LINE<tab>TEXT`, and says for each if FILE is accepted with TEXT put in at that line. FILE and its libraries are read and checked once; each probe is a child that reads the file again and checks only that. `./jp10` works the same way.

`eq`, `buf_add`, `fail_text`, `is_reserved` and what finds a text in another moved from `self/check.j10` to `self/drive.j10`, where a library can use them.

Growth is 1,089 words, and the stop was 1,416. `self/utest.sh` is the test, and `sh self/cmdfuzz.sh probes` the generator. `sh self/broken.sh`: 241 of 241 caught.

## users

In: `jp10 users [--check] NAME [FOLDER ...]`. `self/users.j10` is `src/users.c`, and the notes of `jp10 public` come from it too. Growth is 4,405 words, and the stop was 9,524.

`self/utest.sh` has its cases, and `sh self/cmdfuzz.sh users` makes files of random words with libraries and notes among them. `sh self/broken.sh`: 277 of 277 caught.

## header

In: `jp10 header NAME HEADER [PKG]` and `jp10 header --again FILE`. `self/header.j10` is `src/header.c`: it asks gcc the same questions, with the same programs of probes. Growth is 19,356 words, and the stop was 36,272.

`self/htest.sh` is the test: a header with a case of each thing `header.c` decides, those of the tests, ten of the system's, the tools missing or failing, and `--again`. `sh self/cmdfuzz.sh header` makes random headers. Once, by hand: the 302 headers in `/usr/include` and its `sys`, SDL's and GTK's (31,996 lines), all the same. GTK's takes 14.5 seconds, and `./jp10`'s 13.8. `sh self/broken.sh`: 341 of 341 caught.

## The project's own tests, with header in

`JP10=./self/check JP10_QUICK=1 sh tests/run_tests.sh`, all sections: 2,711 pass and 52 fail, and each of the 52 needs `learn`. `sh self/test.sh`: listing 1021 files, all matched, 746 of them refused. `.s`: 183 built, all matched. In the other modes: 1384 comparisons, all matched.

## Memory

`self/check regs self/check.j10` took 11 GB, and `asm` and `check` of it 3 GB. Now it is 0.64, 0.52 and 0.50 GB, where `./jp10` takes 1.07, 1.0 and 0.98. The output is the same.

- 7.7 GB was the report's list of notes: each note copied the whole list to a new one. It doubles now.
- 2.2 GB was the register walk's states, which C has on its stack. `pool_take`, `pool_mark` and `pool_back` in `self/drive.j10` do the same: `walk_block` gives back what a statement took, but for its result. What lives longer is written in place: a loop's states for `break` and `continue`, and the state at its top. The one of `fit` is the walk's own.
- The rest was the moves of `needs_carrier`, on the stack now, and the lists of open loops and blocks.

`self/mtest.sh` runs the three, and `check` of a function of 30,000 lines, with 1 GB of addresses. It is part of the gate. Once, by hand: a build that fills each state with junk as it goes back, on 1,048 files with `check`, `regs`, `asm` and `asm --check`: nothing reads one afterwards. `sh self/broken.sh`: 347 of 347 caught.

## regs of a program with too large a stack

`./jp10 regs` prints its `use` lines and then works out the stack, so a program refused for its stack still has them. `self/check` tested the stack first, and printed none. `regs_run` has the C order now. `self/broken.sh` has `regs:NAME` for `regs` on a test.

`self/ctest.sh` had seen the difference, and called it later: while the port was half done, a refused file only failed when its message was in a list of those that were in. The lists are gone. Every file has to match on all it prints and its status, refused or not, with `check`, `where`, `public` and `regs`.

## What self/check does not do yet

| Command | What it is in C | Size |
|---|---|---|
| `jp10 learn FILE.c [NAME] [-- OPTIONS]` | `src/learn.c`, `src/learn_read.c` | 26,628 words |

It says "the JP10 translator has no learn yet", with status 2. It is not in the pieces of slice 4, and waits until after 2.0.

Also open:

- Messages with very long paths are cut in C, at 2,047 bytes for the text and 600 or less for some paths. Only the messages about `as` are cut here.

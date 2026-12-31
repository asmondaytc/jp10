# JP10 for AI agents: lessons from long sessions

*For JP10 2.0.2 and for `main` (2.1-dev).*

Read [ai-start.md](ai-start.md) first: this page holds what it and the [reference](reference.md) do not say. Each lesson cost time while a terminal, an editor and several libraries were written in JP10. `make test` builds every example here: a right one runs, and a wrong one gives the message quoted with it.

**Before anything else, run `make`.** Pulling new sources does not rebuild `./jp10`, nor `./jp10-seed`, which builds it. An old one fails inside a library nobody touched, with something like `lib/print.j10:60: error: expected ( after asks, found 'write'`. That is the old translator and not your program.

## Contracts

**1. List too much first, then take off what the checker names.** It stops at the first error, so a short list costs a run for each register missing from it. Warnings come all at once. For a new function, start with everything a call can destroy ([the table](reference.md#what-a-call-destroys)):

```j10 wrong draft_lists
triple(rdi number: i64)
    returns rax i64
    changes rcx, rdx, rsi, rdi, r8-r11
```

One run gives seven warnings such as `rdx is in the changes of triple, but triple never changes it`, and the list is right:

```j10
triple(rdi number: i64)
    returns rax i64
    changes rcx
```

Do take them off. Every register left there is one its callers cannot use. The register most often forgotten in a list written by hand was `r11`, which no line of yours names.

**2. A variable goes in one list.** If the function writes it, that is `changes`, also when it reads it. A name from `text` goes in none.

```j10 wrong both_lists
tally(rdi number: i64)
    uses    total
    changes total
```

The warning is `total is in both the uses and the changes of tally`. It came some 25 times. When a function that only read a variable begins to write it, move the name, don't add it.

```j10
tally(rdi number: i64)
    changes total
```

```j10 wrong text_listed
greet()
    uses    hello
```

That one is an error: `hello is a text string, so it cannot be in uses`.

**3. A small helper that changes little is worth more than a kept register.** C's habit is that a call destroys `rcx`, `rdx`, `rsi` and `rdi`. In JP10 it destroys what its lists say. This one has no `changes`:

```j10
is_digit(rdi letter: u8)
    returns rax i64
```

So its caller keeps a pointer in `rsi`, a count in `rdx` and an index in `rcx` across the call, with no `preserve`:

```j10
loop {
    mov letters[i], letter
    if letter = 0 { break }
    mov is_digit(letter), yes   # i, letters and found live on
    add yes, found
    inc i
}
```

Write the small helpers first, and choose the registers of the callers afterwards. A `print` added to such a helper later breaks the callers that rely on this, and the checker shows where.

**4. Keep the state of a part in one struct, and pass its pointer in `rbx` everywhere.** With a variable for each thing, every name goes up through the lists of all callers. The terminal's screen is one struct, and none of its functions uses more than five variables; the program around it kept separate ones, and has lists of 16. When caller and callee both have the pointer in `rbx`, passing it takes no instruction, and a call seldom destroys it.

```j10
scroll(rbx view: *Page)
show(rbx view: reads *Page)
    changes rax, rcx, rdx, rsi, rdi, r8-r11
```

Write `reads` on every pointer a function only looks through, from the first day. The lists no longer say who writes the state, so `reads` is what does:

```j10 wrong through_reads
function show {
    inc view.top
```

The error is `view is a reads pointer, so nothing can be written through it`.

**5. The lists do not show what is written through a pointer kept in a variable.** Here `keep` has stored the address of `total` in `where`. `bump` writes `total`, its lists don't say so, and the checker is silent. The program prints 5:

```j10 wrong unseen_write
bump()
    uses    where
    changes rcx                 # and total, which no list says
```

So when a value changes and no list explains it, look for a variable that holds a pointer. Hand the pointer over as an argument where you can.

**6. `return` goes inside the `preserve` block.** The block restores on the way out, so nothing has to come after it. Which registers a call needs it for is in [the table](reference.md#what-a-call-destroys). With the `return` below the block, the value is gone by then:

```j10 wrong return_after
preserve rbx {
    mov triple(number), tripled
}
return tripled
```

The error is `restoring rbx here would throw away the result of triple from line 27, which nothing has read`.

```j10
preserve rbx {
    mov triple(number), tripled
    add 1, tripled
    return tripled
}
```

## Names

**7. The words of the sections are taken, and so is every function's name.** The names that come to mind first are the ones refused: `text`, `code`, `data`, `use`, `add`. Write `words`, `letter`, `bytes`. `jp10 instructions` lists them all, as `keyword` and `instruction`.

```j10 wrong taken_word
regs  rsi text : reads *u8
```

The error is `text is a word JP10 keeps for itself`. A function named `first`, `list` or `size` also takes that name from every `regs` in the file, so give functions two words, such as `first_row`:

```j10 wrong taken_name
regs  rbx first : i64
```

The error is `first is already declared, on line 5`.

## Addresses

**8. To pass a struct as bytes, use two names for one register.** `lea` gives a pointer of the struct's own type, and `as` cannot stand in the `lea`:

```j10 wrong lea_other
lea page, bytes
```

The error is `this address is *Page, which does not fit in bytes (*u8)`. No second register is needed, as the first name is done when the second begins:

```j10
rdi spot    : *Page
rdi bytes   : *u8
```

```j10
lea page, spot
mov spot as *u8, bytes
call clear(bytes, sizeof(Page))
```

**9. In a table of structs, take the row's address once.** An index into items that are not 1, 2, 4 or 8 bytes needs a scratch register each time, and an argument may not:

```j10 wrong row_argument
call print("does ", keys[i].does, "\n")
```

The error is `argument 1 of print_i64 is reached through a scratch register`. The number is the argument's place in the function `print` calls for it, not in your line.

```j10
lea keys[i], key
if key.symbol = 'o' { call print("does ", key.does, "\n") }
```

**10. `if` can run out of scratch registers.** It happens with an `i32` index on both sides, as each has to be widened:

```j10 wrong two_scratch
if grid[j] < best[j] { call print("less\n") }
```

The error is `this test needs two scratch registers, and if has no via`. Load one side first, or make indexes `i64` from the start, and it doesn't come up.

```j10
mov grid[j], value
if value < best[j] { call print("less\n") }
```

**11. Put the wide fields of a struct first.** One narrow field too early moves all those after it, and each gives a warning. Only the first counts: mend that one and check again. One `i32` too many near the top of a large struct gave nine.

```j10 wrong narrow_first
struct  Shape { sides: i32, name: reads *u8, area: i64, color: u32 }
```

The first warning is `name starts at byte 4 of Shape, which is not a multiple of its alignment, 8`. This order needs no padding:

```j10
struct  Shape { name: reads *u8, area: i64, sides: i32, color: u32 }
```

## Tables

**12. One table of structs, not a list for each column.** The editor's shortcuts are three arrays: the key, what is held with it, and what it does. Each has the right count, so a value in the wrong place is an error nobody reports. As structs (2.0), what belongs together stands on one line:

```j10
keys  : Key[3] = {
    { symbol = 's', held = 4, does = 1 },
    { symbol = 'o', held = 4, does = 2 },
    { symbol = 'z', held = 5, does = 3 } }
```

**13. Look up by letter with the first letter in the index.** The range test goes in front, and the subtraction costs no instruction and leaves `letter` alone:

```j10
if letter >= '0' && letter <= '9' { mov worth[letter - '0'], value }
```

## Instructions you will reach for

**14. There is no jump on the sign, and no bit test.** Compare with 0 instead, and ask `bitops` for a bit:

```j10 wrong sign_jump
test number, number
jns { call print("below 0\n") }
```

The error is `jns is not part of JP10`, and says to write `cmp 0, n` and `jge`, or an `if`.

```j10
cmp 0, number
jge { call print("below 0\n") }
```

For a bit whose number is a variable, `use bitops`, which also sets, clears, flips and counts bits (section 28 of the [reference](reference.md)). The value has to be a `u64`:

```j10 wrong bit_test
bt place, bits
```

The error is `bt is not part of JP10`, and names the function to call.

```j10
if bit_test(bits, place) = 1 { call print("bit ", place, " is on\n") }
```

When the number is known, no call is needed: `test 8, bits` asks for bit 3.

## From writing the translator in JP10

These come from a program of 60,000 lines, `self/check.j10` and its libraries, which translates JP10 and calls nothing of C.

**15. Functions that call each other in a circle share their lists.** What one of them writes, all of them change. The checker names one function a run, so give a new name to the whole circle at once:

```j10 wrong circle
even(rdi number: i64)
    returns rax i64
    changes rdi
odd(rdi number: i64)
    returns rax i64
    changes rdi, calls
```

The error is `even calls odd, which changes calls, but calls is not in the changes of even`. A walk over a tree is such a circle as soon as it has a function for statements and one for blocks.

```j10
even(rdi number: i64)
    returns rax i64
    changes rdi, calls
```

**16. Comparing two places in memory costs the callers `r11`.** It carries one side, so a helper that seemed to change nothing changes it:

```j10 wrong hidden_r11
if left.key = right.key { return 1 }
```

The error is `line 17 changes r11, which is not in the changes of same`. In a helper called from everywhere, load one side into a register you list anyway:

```j10
mov left.rows, rows
if rows = right.rows { return 1 }
```

**17. One call of C deep down is in every contract above it.** C destroys nine whole-number registers and all 16 `xmm` ones, and each caller lists them, up to `start`:

```j10 wrong c_below
mov rand(), value
```

The error is `line 16 changes xmm0, which is not in the changes of pick`, and `xmm1` is next. With C gone, 696 entries came out of the lists of the translator. Look for a system call or a JP10 library first. This one destroys two registers besides its answer:

```j10
whoami()
    returns rax i32
    changes rcx, r11
    asks    getpid
```

**18. Contracts make no code, so a change of them alone can be proved harmless.** `jp10 asm` is no help, as its comments give line numbers. Compare the machine code: `objcopy -O binary -j .text PROGRAM FILE` for both versions, and then `cmp`. If the program has the path of its own folder in it, as the translator does, build both with the same one.

**19. Give a named result its value last.** C's habit is to start with `yes = 0`. In `rax` it is lost at the next call, whose answer comes there too ([what a call destroys](reference.md#what-a-call-destroys)):

```j10 wrong early_default
mov 0, yes
mov is_small(number), small
```

The error is `yes was destroyed by small on line 22`. Set it on each way out:

```j10
if is_small(number) = 0 {
    mov 0, yes
    return
}
mov 1, yes
```

The default first is right for a register no call comes near, and is the short way to choose between two texts:

```j10
lea many_files, word
if number = 1 { lea one_file, word }
call print(number, word)
```

**20. What `print_text` holds is lost at `call exit`, and doubled by `fork`.** Nothing warns of either. This prints `begin` only:

```j10 wrong held_lost
call print("begin\n")
call print_text("end\n")
call exit(0)
```

And here both processes have the text, so it comes out twice:

```j10 wrong fork_twice
call print_text("ready ")
mov ask fork(), child
```

End every way out with `print_end`, best in one function of your own that also looks at `print_failed()`, and call it before a `fork`:

```j10
call print_end()                # before the fork: nothing is held
mov ask fork(), child
```

**21. Step the index right after reading the item.** `continue` goes to the top and skips what stands at the end, so with `inc i` there the first item passed over is read for ever. The checker cannot see it.

```j10
mov some[i], item
inc i                       # here, and not at the end
if item = 0 { continue }
add item, added
```

## Libraries

**22. A program lists every library its libraries use, and all their public names are one set.** `sort` uses `heap`, so `use sort` alone is refused:

```j10 wrong use_missing
use sort
```

The error is `the sort library uses heap, so this program needs use heap too`. It names one at a time, so there may be another after it:

```j10
use sort
use heap
```

A function of yours can't have the public name of a library in the list, nor can two libraries share one:

```j10 wrong public_name
file_info(rdi number: i64)
```

The error is `file_info is also a public name of the files library`, with the place. Give yours another name. `jp10 public lib/files.j10` lists a library's names before you choose.

## Adding a lesson

A trap that anyone meets on the first day belongs in `ai-start.md`. One that takes a longer program to meet belongs here, if the reference does not have it. The wrong program goes in `docs/examples/wrong/NAME.j10`, as for `ai-start.md`, and its first line may also be `# warns: ` and words from the warning. The right one goes in `docs/examples/ai_lessons.j10`. Then run `JP10_SECTIONS=18 make test`.

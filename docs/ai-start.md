# JP10 for AI agents: start here

*For JP10 2.0.2 and for `main` (2.1-dev).*

JP10 looks like C and is assembly: every register is named, and nothing is hidden. Below is what goes wrong when it is written from habit. `make test` builds every example: a right one runs, and a wrong one fails as it says here.

**Work like this.** Run `jp10 check FILE.j10` after each function, not at the end. It stops at the first mistake, says what to write instead, and is nearly always right. The [cheat sheet](cheatsheet.md) has the whole language on one page, and the [reference](reference.md) every rule. Never write an `asm` block: it is deprecated and will be removed. If JP10 has no way to say something, stop and tell the user. Before a program of more than a page, read the [lessons](ai-lessons.md) of longer sessions.

To read the assembly, use `jp10 asm FILE.j10`.

## The traps

**1. Use `if`. A jump before a block skips it when true.** This one builds, and does the opposite of what it seems to:

```j10 wrong jump
mov 5, number
cmp 0, number
jg { call print("above 0\n") }      # true, so it is skipped: prints nothing
```

```j10
mov 5, number
if number > 0 { call print("above 0\n") }
```

`fit` is the one that has to have a jump. Its block runs when the value did not fit:

```j10
fit number, small           # number goes into a smaller type, if it fits
je { call exit(1) }         # it fit: skip
```

When it always fits, write `je { trap }`: `trap` stops the program there if you were wrong. It is for a mistake in the program, never for one of the user.

**2. The type picks the instruction.** Signed (`i64`): `idiv`, `sar`, `jl` `jg`. Unsigned (`u64`) and pointers: `div`, `shr`, `jb` `ja`. A shift's count goes by its name; there is no `cl`.

```j10 wrong kind_divide
idiv 7, size -> size, _     # size is a u64
```

```j10 wrong kind_shift
sar 1, size
```

```j10 wrong shift_count
shr cl, size
```

```j10 wrong kind_jump
cmp 10, size
jg { call print("small\n") }
```

```j10
div 7, size -> size, _
shr 1, size
shr bits, size              # bits goes through rcx
cmp 10, size
ja { call print("small\n") }
```

**3. One statement a line.** There is no `;`.

```j10 wrong one_line
mov 1, width; mov 2, height
```

```j10
mov 1, width
mov 2, height
```

**4. `} else {` goes on one line,** and so does `} else if TEST {`. There is no `elif`.

```j10 wrong else_line
}
else {
    call print("not zero\n")
}
```

```j10
} else if number < 0 {
    call print("below zero\n")
} else {
    call print("not zero\n")
}
```

**5. Each section comes once,** in this order: `const`, `struct`, `data`, `buffers`, `text`, `functions`, `code`.

```j10 wrong sections
data    count : i64 = 0
data    total : i64 = 0
```

```j10
data    count  : i64 = 0
        total  : i64 = 0
```

**6. Step a pointer with `add`, in bytes.** Not `inc`. An index counts items: `item[1]`. One pointer cannot be taken from another: keep a count.

```j10 wrong pointers
lea primes, item
inc item
```

```j10
lea primes, item
add sizeof(i64), item
```

```j10 wrong apart
lea primes, first
lea primes[2], item
sub first, item
```

```j10
mov 2, i                    # how far it is, as a number
mov primes[i], prime
```

**7. Only `mov` and a test keep a result,** of a `call` or of an `ask`. They do not nest. A system call goes by `ask`, and the function that asks lists it: `asks getpid`.

```j10 wrong results
add twice(4), total
```

```j10
mov twice(4), doubled
add doubled, sum
if twice(4) > 7 { inc sum }
mov ask getpid(), pid       # process id
```

**8. A named result is filled; an unnamed one is returned.** `returns rax product: i64` wants `mov VALUE, product` and a bare `return`. `returns rax i64` wants `return VALUE`. Fill a result in `rax` after the last call: the next one destroys it.

```j10 wrong named
mov number, product
add number, product
return product
```

```j10
mov number, product
imul 3, product
return
```

**9. Keep a value across a call in a register the call keeps,** such as `rbx`, `rbp` or `r12`-`r15`, or put `preserve rcx { ... }` around the call. The reference has [what a call destroys](reference.md#what-a-call-destroys), for each kind of call. A function that uses `rbx` has to preserve it, or list it in `changes`.

```j10 wrong kept
loop {
    call print(left, "\n")
    dec left                # print destroyed rcx
```

```j10
rbx left    : i64
```

**10. List what your calls destroy.** They count as changed by your function too. This one calls `print`; the [table](reference.md#what-a-call-destroys) has the other kinds:

```j10 wrong lists
show(rdi number: i64)
    changes rax
```

```j10
show(rdi number: i64)
    changes rax, rcx, rdx, rsi, rdi, r8-r11
```

**11. `print` writes once per call.** In a loop, add to the line with `print_i64` and `print_text`, and write it once with `print_end`. The first one here works, but makes a system call each time round:

```j10 wrong prints
loop {
    call print(primes[i], " ")      # a system call each time round
```

```j10
loop {
    call print_i64(primes[i])
    call print_text(" ")
    inc i
    cmp 3, i
} jl
call print_text("\n")
call print_end()
```

**12. Use a table, not a long chain.** There is no `switch`. A chain works, of `if`s or of `else if`s; the table is one line, however long it gets. A chain of 5 branches or more, counting the first `if`, gets a warning when it compares one register with constants only to set one place.

```j10 wrong chain
if month = 0 { mov 31, long }
if month = 1 { mov 28, long }
```

```j10
days   : i64[4] = { 31, 28, 31, 30 }
```

```j10
mov days[month], long
```

**13. Two names for one register are one value.** Writing one destroys the other, so give values that live at the same time registers of their own. And a name in `regs` cannot be one from `const`, `data` or `buffers`. Not as names: `text`, `code`, `data`, `use`, `program`, `add`, `dec`.

```j10 wrong shared
    regs  rax sum  : i64
          rax next : i64

    mov 5, sum
    mov 2, next
    add next, sum
```

```j10
    mov 1, sum
    mov twice(4), doubled
    add doubled, sum
```

**14. End a list of texts in code.** `0` cannot stand in the list, and `use process` needs it at the end.

```j10 wrong list_end
data    args : reads *u8[3] = { "sort", "-u", 0 }  # the command name, then its words
```

```j10
        args   : reads *u8[3] = { "sort", "-u", "" }  # the command name, then its words
```

```j10
mov 0, args[2]
```

**15. `as` never changes a size.** It is not C's cast: it reads the same bits as another type. `mov` makes a value wider, and `fit` narrower.

```j10 wrong sizes
mov number as i32, small
```

```j10
fit number, small           # number goes into a smaller type, if it fits
je { call exit(1) }         # it fit: skip
```

**16. Read a call's result on every way out of a `preserve`.** Put the way out before the call, when it can go there.

```j10 wrong unread
mov twice(number), doubled
if number > 10 { return }
```

```j10
if number > 10 { return }
mov twice(number), doubled
```

**17. The escapes are `\n` `\t` `\r` `\0` `\\` `\"` `\'`.** Any other character goes by its number.

```j10 wrong escapes
call print("\e[1mbold\n")
```

```j10
call print(char(27), "[1mbold\n")
```

**18. In code, a text goes straight to a call only.** To keep its address, name it in `text` and use `lea`, or start a `reads *u8` in `data` with it.

```j10 wrong text_value
mov "no memory", why
```

```j10
text    no_memory = "no memory"
```

```j10
lea no_memory, why
```

**19. A struct's starting values have names,** with `=`. No `.x`, no bare list as in C, and no `,` before the `}`. A field left out is zero.

```j10 wrong struct_values
data    here : Point = { 3, 4 }
```

```j10
        here   : Point = { x = 3, y = 4 }
```

## Tripped on something new?

Put it on this page in the same session, so that every later one gets it for free: a line that says what to do, a wrong example and a right one. The wrong one is a small program, `docs/examples/wrong/NAME.j10`, shown here in a fence that starts with `j10 wrong NAME`. Its first line says how it goes wrong: `# refused: ` and words from the message, or `# prints: ` and what it prints. The right one goes in `docs/examples/ai_start.j10`. Then run `JP10_SECTIONS=18 make check`. Keep it to one page: join two traps, or cut the weakest, before adding a long one.

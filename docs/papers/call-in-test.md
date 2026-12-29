# A call inside a test

A design paper for 2.0, of December 24, 2026. It is built, on both sides. The last section has what Ted decided.

Decided already: a test may have a call in it, only when the function declares its result in `returns`. After the `if`, what the function changes counts as changed on every path, even where `&&` or `||` skipped the call.

```
if same(name, "size") = 1 { mov 1, kind }

if m > 2 && same(n, 5) = 1 {
    call exit(1)
}
```

Today this takes a `mov` and a name for a value that is looked at once. In `self/`, 1,463 of the 3,482 results kept with `mov` are tested by an `if` on the very next line, and 354 of 1,026 in `lib/`, `apps/` and `games/`.

## How it is written

- **A call stands where a value to compare stands,** in the test of an `if` or an `else if`: `f(a, b) = 1`, `f(a) < n`, `0 != f()`. The test keeps its `=`, `!=`, `<`, `<=`, `>` or `>=`. There is no `if f(a) {`.
- **On one side only.** `f(a) = g(b)` is refused: the first result would need a hidden place to wait.
- **More than one in an `if`** is fine, in tests joined with `&&` or `||`: each result is compared before the next call.
- **What may be called** is what `mov f(...), x` takes: a function of the program or of a library, a system call, a C function. It must have a result, a whole number, a pointer or a decimal.
- **`print` and `eprint` too,** as `mov print(...), x` is taken: the result is an `i64`, 0 or a negative error number if the line could not be written. So `if print(n, "\n") < 0 { call exit(1) }`.
- **The arguments** are written and checked as in any call. A call in an argument stays refused.
- **`f(a) as T = 5`** reads the result as another type of the same size, as with `mov`.
- **Nowhere else.** `cmp 1, f(a)`, `add f(a), x` and the rest stay refused. No word becomes a keyword, and no program that builds today stops building.

## What it means

**First the call, then the compare.** A test with a call does what these two lines do, with `r` in the register the function returns in:

```
mov f(a, b), r
if r = n { ... }
```

- **The other side is read after the call,** on whichever side it stands. In `total = f(a)`, where `f` changes `total`, the new `total` is compared.
- **The other side in a register the call destroys is refused by the checker.** That is a register in `f`'s `changes`, one an argument goes into, or the one the result comes back in. The value is gone when the compare comes, on whichever side it is written. The same holds for a register in its address, such as the `i` of `total[i]`. With `n` in `rcx`, which `f` changes:

  ```
  if f(m) = n { ... }         # refused, and so is: if n = f(m)
  ```
  ```
  FILE:LINE: error: n is in rcx, which f on line LINE destroys
      Put it in a register f keeps, such as rbx, or preserve it first.
  ```

  The two lines are the same, as it is one line of the program. Nothing is saved behind the programmer's back.
- **The result has no name.** It is there for the one compare, and gone after it. Who needs it in the block keeps it with `mov`. If a name of the caller is in the register of the result, that name is destroyed.
- **The rules for sizes and signs** are those of any test. An `i32` result compared with an `i64` is extended through `r11`; a constant must fit the result's type; a pointer is compared with `0` or a pointer of the same type.

**`&&` and `||` go from left to right, and stop when the answer is known.** So a call may not happen. In `if m > 2 && same(n, 5) = 1`, `same` is only called when `m` is above 2. That is often the point: `if p != 0 && ready(p) = 1`.

**What the calls change is counted for the whole `if`, called or not:**

- The registers in the function's `changes`, the registers its arguments go into, and that of its result are destroyed after the test: in the block, in the `else`, in every later `else if`, and after the `if`. For a system call or a C function it is what a `call` of it destroys.
- **Inside the test too,** in the order written. After `m > 2 && f(n) = 1 && ...` a register that `f` changes cannot be read in what follows. In `(a = 1 || f(n) = 1) && c = 2`, `c` is refused if `f` changes its register, though `f` is not called when `a` is 1. What stands before the call can be read there.
- **The caller's own promises:** its `changes` must list them, unless `preserve` puts them back, and its `uses` and `changes` the variables the function lists. The same as for a `call` in a block that may not run.
- The flags are destroyed after the `if`, as always.

So whether a register still has its value never depends on which test decided. One set of rules holds on every way out, and the message about a register names the function and the line.

## What is written to the `.s`

What a `call` writes, then what a test writes. No new label or name, and no instruction that is in neither of the two.

For each test with a call, at the place of the test:

1. the arguments, as in every call;
2. `call NAME`, or for a system call its number and `syscall`; for `print` the calls it is made of, the last one `print_end`, whose result is compared;
3. the address of the other side, if it needs `r11`;
4. `cmp`, or `ucomisd` or `ucomiss`, with the result's register, extended first if it is the smaller;
5. the jump, as in a test without a call: to `.LNAME_ifN_end`, `_else` or `_partM`.

The example's second `if`, with `n` in `rbx` and `m` in `r12`, where `same` takes `rdi` and `rsi` and `returns rax i32`:

```
	cmpq	$2, %r12
	jle	.Lstart_if1_end
	movq	%rbx, %rdi
	movl	$5, %esi
	call	same
	cmpl	$1, %eax
	jne	.Lstart_if1_end
	movl	$1, %edi
	movl	$60, %eax
	syscall
.Lstart_if1_end:
```

Run by hand with `m` above 2 and not: `same` is called once, or not at all.

- **Beside today's two lines:** when `r` is the result's own register and type, the instructions are the same. When it is another, the `mov` to it is gone.
- **Strings and decimals** in the arguments, `.LstrN` and `.LfN`, have their numbers from the same count, in the order of the tests, and stand after or among the lines of the `if` as today for a call.
- **The line map and `.loc`:** all of it belongs to the line of the `if`, with one range. No new entry.
- **The frame:** in a program that uses C, the place for arguments that C takes on the stack counts the calls in tests too.
- **What goes into the program:** a function, or a library's text, that only a test names is reached.

**`--check`** tests what it tests in any call: an index in an argument. If the call is skipped, so is its test. `--check` has no test for the result.

**The test build** does around the call what it does around every call: it keeps a copy of every register the function must keep, compares them after it, and fills what the function changes with junk, but not the result. Then comes the compare. When a call is skipped, it writes no junk: what was in the register is still there. That such a register is not read is for the register check, and the tests below are for that.

## The messages

**New.** `F` is the name of the function. The line is that of the `if`.

Two calls in one test:

```
FILE:LINE: error: a test can have a call on one side only, not F(...) and G(...)
    The first result would need a hidden place to wait.  Keep it: mov F(...), x
```

A function with no result:

```
FILE:LINE: error: F has no result to compare
    Write: call F(...)
```
```
FILE:LINE: error: F never returns, so it has no result to compare
    Write: call F(...)
```

A function that returns in `r11` or `xmm15`, in an `if` that needs that register itself:

```
FILE:LINE: error: this if needs r11 as its scratch register, but the result of F is in r11
    Keep the result in another register first: mov F(...), x
```
```
FILE:LINE: error: this if uses xmm15 as its scratch register, but the result of F is in xmm15
    Keep the result in another register first: mov F(...), x
```

A result and a value of which neither holds the other:

```
FILE:LINE: error: the result of F (TYPE) and NAME (TYPE) cannot be compared
    Neither type holds every value of the other.  Keep the result with mov, and use fit to put one into a type that holds both.
```

The two stand in the order they are written in.

**Of today, with `the result of F` where the name of a variable stands:**

```
N does not fit in the result of F, which is TYPE, so the test would always give the same answer
the result of F (TYPE) and NAME (TYPE) cannot be compared
the result of F and NAME cannot be compared: one is a decimal and the other is not
the result of F is TYPE and NAME is TYPE
```

The second line of each is that of today. The second is the one for pointers, and the last the one for `f32` with `f64`.

**Of today, unchanged:**

| Written | Message |
|---|---|
| `if f(n) {`, `if (f(n)) = 1 {`, `if f(n) + 1 = 2 {`, `if f(n).size = 1 {` | `expected =, !=, <, <=, > or >= in the test, found ...` |
| `if f(g(n)) = 1 {` | `g(...) cannot be used inside another call` |
| `cmp 1, f(n)`, `add f(n), x` | `only mov can keep the result of a call` |
| `if nope(n) = 1 {`, `if start() = 1 {` | `nope is not declared`, `start cannot be called` |
| an argument too many, or of the wrong type | that of any call |
| the other side in a register `f` changes | `n is in rcx, which f on line 21 destroys`, and `Put it in a register f keeps, such as rbx, or preserve it first.` |
| the other side where `f` takes an argument | `n is in rdi, which loading the arguments of f on line 21 destroys`, and its second line |
| a register read after the `if`, though the call may have been skipped | the same two |
| a register not in the caller's `changes` | that of any call |
| two scratch registers needed | `this test needs two scratch registers, and if has no via`, and its second line |

**In which order:** in a test, first the call with its arguments, then whether it has a result, then the other side, then the types. The tests go from left to right. What the register check finds comes after all of these, as today.

## asm blocks

- **An `asm` block is not a call,** and cannot stand in a test. Its result goes to the register in its `returns`, which has a name, and the test compares that.
- **A function made of an `asm` block** can be called in a test as any other. What its declaration says is trusted, as today: a register the block changes and does not list is not seen as changed after the `if`.
- **A block that leaves a section open** before the `if`: the call and the compare stand in that section, as every instruction does.
- **The labels** `.LNAME_ifN_partM` are not for an `asm` block. A test more in an `if` moves their numbers.
- A block that jumps into the middle of a test from outside is not seen, as today.

## With the other features of 2.0

- **`else if`:** `} else if f(n) = 2 {` is taken. What the calls of the tests before it change is destroyed there. So `if f(n) = 1 { } else if f(n) = 2 { }` with `n` in `rdi` is refused at the second, which is as well: it would call `f` twice. One `mov` before the chain is right.
- **The warning for chains** counts only tests of a register, so a chain with a call in a test gets none.
- **`trap`:** `if close(fd) != 0 { trap }` always calls, in every build, as no test is ever left out.
- **`ask`:** when system calls get it, whether `if ask write(...) < 0` is written, and that it counts as a checked result, belongs in the paper on `ask`. So do the messages above when one of the calls is an `ask`, as in `if f(a) = ask getpid()`.
- **The limit on nesting,** 5,000, counts a test's parentheses, with calls in it or not.

## The tools around it

- **`jp10 regs`** shows the state before the `if`, and after it with the function's registers as destroyed.
- **`jp10 names`** goes through the arguments of a call in a test, and lists a function that nothing declares. **`jp10 users`** finds the name already.
- **The debugger:** `next` goes over the calls of the line, and `step` into the first of them.
- **The editor** and `jp10 learn` need no change.

## The documentation

- `docs/reference.md`: `if` in section 7, and "Calling" in section 8. `docs/cheatsheet.md`: one line.
- `docs/ai-start.md`, trap 7: a test may ask for a result too, but nothing else. `ask` changes the same trap, so the text of both is in one place: under "The documentation" in the paper on `ask`. This one is built first, and leaves out the lines about `ask`. Trap 9 or 10: that a call in a test changes its registers on every path.
- `docs/getting-started.md`: where a result is first tested. `PLAN.md`: chapters 4 and 5, and the notes for the version.
- `docs/why.md`: why a skipped call counts.

## The tests

### The C side, in `tests/`

1. **The form,** to the byte: the example here, a system call, `print` and `eprint`, a C function, a decimal, an `i32` result with an `i64`, a constant on the left, and a field reached through `r11` on the other side.
2. **Equal to the two lines:** a script writes each test with a call, and as `mov f(...), r` with the `if` below it. The instructions are the same when `r` is the result's register.
3. **A program that runs,** `tests/calltest/calltest.j10`: functions that count their calls, in tests joined with `&&`, `||` and parentheses, up to four, each true and false. The branch and the number of calls are printed, plain, with `--check` and in the test build.
4. **Against C:** the tools that make random functions (`tests/tools/cgen`, `contract`, `pathcheck`) put calls in tests. C gives the same results and the same calls in the same order. This does not apply to `cgen`: it turns C into JP10 through `learn`, which writes no call in a test. `tests/calltest/random.awk` writes the same random tests in JP10 and in C instead.
5. **Changed on every path:** a register that `f` changes, read in the block, in the `else`, after the `if`, in a later test, in a later `else if`, and after a skipped call. Each is refused, with the call first, last and in parentheses. And taken: read before the call in the same test, or put back by a `preserve` around the `if`.
6. **The other side in a register the call destroys,** each refused with its message, in `tests/errors/`: one in `f`'s `changes`; one an argument goes into; that of the result; an index and a pointer in the other side's address; a system call's `rcx` and `r11`; a decimal in an `xmm` register. Each with the call on the left and on the right, alone and as the second test after `&&`. And taken, with the right branch in the test build: the same in a register `f` keeps, and a variable in `data` that `f` changes, which gives the new value.
7. **The caller's lists:** a register, and a variable, that only a call in a test changes, not listed: refused. Listed: no warning. A variable only it reads, in `uses`.
8. **Failing programs,** in `tests/errors/`: each new message, each of today's with `the result of F`, and each row of the table.
9. **C:** a test with a call that puts arguments on the stack, and no other call in the function; an `i8`, an `i16` and a `bool` result with junk above it.
10. **Reached:** a library function and a text that only a test names are in the program. A callback handed over in a test counts as called.
11. **A function that calls itself** in a test. A call in a test in a loop, with `break`. A call in the test of an `if` inside a `preserve`.
12. **`regs` and `names`** on these programs, and **gdb**: `next` and `step` on a line with two calls.
13. **Broken copies,** each caught: the other side read before the call; the other side's register not looked at after the call, when the call is on the right, and when it is on the left; changes counted only when the call is first in the test; changes not counted in the `else`; not counted after the `if`; arguments' registers not counted; the caller's variables not counted; the frame without the calls in tests; the function not reached; the junk written over the result; the size of the other side used for the result.
14. **Once, by hand:** the `.s` of every program in the project, before and after, is the same.

### The JP10 side, in `self/`

1. `self/cparse/` gets the C side's reading. Both dumps write a call in a test as `call LINE NAME` in the place of the `arg`, with its `as` and its arguments one step further in, as for the statement.
2. `ptest.sh` and `ctest.sh` take the new programs and the failing ones by themselves.
3. `tests/calltest/calltest.j10`, `reached.j10` with the library `onlylib.j10`, and `ccalls.j10`, which uses C, beside it, for `atest.sh`, which reads `tests/` too: the `.s`, the program and the map in all four modes. `--check` numbers its messages with the strings, so an index in an argument of a skipped call is in it.
4. `fuzz.sh`: calls in tests, up to three in one, right and wrong, with names in registers that the function changes.
5. `dtest.sh`: `names`. `mtest.sh`: the memory, as a test now holds a whole call.
6. `broken.sh`: a row for each broken copy of point 13.

The C side goes first, into main, after the fix for deep nesting and after `else if`: a call is the largest thing the translator keeps, and a test must not put it on the stack. `self/` does not use it in its own source until main is merged into `selfhost`.

## Decided by Ted

1. **Only one call in a test.** `f(a) = g(b)` would need a place for the first result, and JP10 does not choose one silently.
2. **The call may stand on either side,** and the other side is always read after it. So `total = f(a)` compares the `total` that `f` left.
3. **A relation is always written:** no `if f(a) {` for "not 0".
4. **System calls and C functions too,** as each declares its result in the same way.
5. **The other side in a register the call destroys** is refused by the checker, with a test for it.

# jp10 learn: C as gcc compiled it, in JP10

*For `main` (2.1-dev).* **In 2.0.2, write `jp10-seed learn`,** with the same words after it as below. It refuses some functions that 2.1 writes: see the notes for 2.1 in [PLAN.md](../PLAN.md).

`jp10 learn FILE.c` shows each function of a C file as gcc compiled it, written in JP10, with the C line beside the first instruction that came from it. It is for reading: it shows what gcc really did with your C, in a language you can build and change. It is not a C compiler, and the translator uses nothing it prints. It never runs your C.

It is honest before it is complete. A function it cannot write exactly gets no JP10: only its C line, gcc's instruction and the reason, and the others go on. It never prints what it is not sure of, and never leaves an instruction out without saying so.

## 1. Running it

```text
jp10 learn FILE.c                  every function of the file
jp10 learn FILE.c NAME             only that one
jp10 learn FILE.c -- -DDEBUG=1 -Iinclude -std=c99
```

Everything after `--` goes to gcc, as you would give it to build the file: `-D`, `-I`, `-std`. It goes before learn's own options, so the code is always gcc's `-Og` code, which is the code learn reads; a `-O2` there changes nothing.

- It needs gcc, which `jp10` itself needs only for C from 2.0 on, and objdump, which comes with `as` and `ld`. It was made with gcc 16.2 and objdump 2.47.50.
- C that does not compile shows gcc's own messages, and the status is 1. When gcc is not there, or Linux refuses to start it, `learn` says that gcc could not be started.
- With `JP10_LEARN_DEBUG` set in the environment, it also shows on standard error what it gave to `jp10 check`: see [Commands](reference.md#24-commands) in the reference.
- When it refuses a function, it says so at the end, names them, and the status is 1. Everything it did write is still printed.
- What it prints is a library, `library count` for `count.c`, as the C has no `start`. It passes `jp10 check` with nothing to say.

gcc's options are chosen so that JP10 can write the code without labels:

- `-Og -fno-jump-tables -fno-if-conversion` and others like them keep the jumps plain.
- `-fno-inline` keeps each function a function.
- `-ffixed-r11 -ffixed-xmm15` keep gcc off JP10's scratch registers.

[history.md](history.md), under "jp10 learn", has the whole list and the reasons.

## 2. A lesson worked through: counting a letter

The folder `learn/` holds twelve lessons, each a small C file with the JP10 written by hand beside it; `learn/README.md` lists them. This is the first, `learn/count.c`:

```c
/* 1. Count a letter in some text */
long count_char(const char *s, char c)
{
    long n = 0;

    while (*s != 0) {
        if (*s == c)
            n++;
        s++;
    }
    return n;
}
```

`jp10 learn learn/count.c` prints this:

```text
######################################################################
##  count.c, as gcc compiled it, in JP10: for reading
##  Made by: jp10 learn count.c, from gcc's -Og code
######################################################################
library count

functions
    public count_char(rdi s: reads *u8, rsi c: u8)
        returns rax i64
        changes rdx, rdi

code
function count_char {
    regs  rdx n  : i64
          rax v1 : u8                   # no name in the C

    mov 0, n                            # long n = 0;
    loop {
        mov s[0], v1                    # while (*s != 0) {    gcc: movzbl
        test v1, v1
        je break
        if v1 = c { add 1, n }          #     if (*s == c) n++;    gcc: cmpb %sil, %al; jne
        add 1, s                        #     s++;
    }
    return n                            # return n;
}
```

Take it a part at a time.

**The contract.** The C's parameters arrive where the C calling convention puts them, `s` in `rdi` and `c` in `rsi`, and JP10 names those registers in the declaration. `const char *` is `reads *u8`: JP10 refuses any line that writes through `s`, which is what `const` promised. A `char` is `u8`. The result is a `long` in `rax`. `changes rdx, rdi` is worked out from what the code writes: `n` lives in `rdx`, and `s` moves along in `rdi`. `rax` is not listed, because it holds the result. `jp10 check` checks all of this, so a wrong contract is refused, not printed.

**The registers.** `n` keeps its C name, in the register gcc gave it. The byte read from the text has no name in the C (`*s` is an expression), so learn calls it `v1` and says so. A C name JP10 keeps for itself gets a `_` added, and the comment says that too.

**The loop.** In the C, the test is at the top: `while (*s != 0)`. gcc puts its test at the top here too, and JP10 writes it as `loop { ...; je break; ... }`. The `je break` leaves the loop when the byte is 0, which is gcc's own jump, unchanged. Where gcc jumps back from the bottom instead, the comment says "gcc: jne back".

**Reading a byte.** gcc's `movzbl (%rdi), %eax` reads one byte and fills the rest of the register with zeros. In JP10 that is `mov s[0], v1`, as `v1` is a `u8`; the comment names gcc's instruction, `movzbl`, so you can find it in gcc's own output.

**The `if`.** gcc compares and jumps over the `n++` when the byte is not `c`: `cmpb %sil, %al` then `jne`. JP10's `if v1 = c { add 1, n }` turns into exactly those two instructions, so learn writes the `if`, and puts gcc's two in the comment. Where an `if` would not give gcc's own instructions, learn writes the compare and the jump instead. A jump that reads backwards gets its meaning in words, such as "only when m is not 2: skip this if it is".

**Building it.** The output is a library you can use. Lesson 1's hand-written `learn/count.j10` has the same instructions. The tests build both, and compare `count_char` with the C on 10,000 random texts and letters. They do that in three builds: the normal one, one with `--check`, and a test build that fills with junk what a call destroys.

**With `--check`, an overflow in a multiply may be missed.** gcc often turns a multiply by a constant, such as `x * 7`, into shifts and adds. learn keeps them, and `--check` doesn't test what a shift loses. It can also stop a multiply whose result fits, when a step on the way doesn't. To have the multiply tested, write it as `imul` in the JP10.

## 3. What the comments say

| Comment | Means |
| --- | --- |
| `# long n = 0;` | The C line this instruction came from, on its first instruction |
| `gcc: movzbl` | gcc's instruction, where JP10's has another name or form |
| `gcc: none; j takes over n's register` | A step JP10 needs and gcc did not write |
| `no name in the C` | A value the C never named, such as `*s` or `a + b` |
| `n, here too` | The same C variable, in a second register |
| `n, kept across the call` | Copied into a register a call leaves alone |
| `the same bits, read as C's cast to u32 reads them` | C's cast between signed and unsigned, written with `as` |
| `only when x is 0: skip this if it is not` | What a jump at the top of a block means, where it reads backwards |

Where gcc multiplies to divide by a constant, learn writes a call to JP10's library `wide` for gcc's multiply. The comment says which division it stands for, and gives the JP10 you would write by hand, `div 10, n -> q`. The call destroys more registers than gcc's instruction, so a `preserve` around it keeps those still needed. A C file named `wide.c` that needs it is refused, as its library would have the same name.

## 4. When it refuses

`learn/bits.c` has four functions. learn writes three of them and refuses one, with the C line, gcc's instruction and the reason where the function would be:

```text
# parity: not written in JP10
#   bits.c:21:  return x & 1;
#   gcc:  andl $1, %eax
#   why:  gcc: andl $1, %eax reads the low 32 bits of rax, last written as 64 bits: C cuts a value to a smaller type without a word here.  JP10 reads a smaller part of a register only through fit, so this is refused (docs/history.md, jp10 learn, decision 1)
```

`parity` returns an `int` made from an `unsigned long`. C cuts the value to 32 bits without a word in the code, and gcc does it by reading half the register. JP10 does that only through `fit`, which says it, so learn refuses rather than write something else.

What it does not write yet, and why:

- **C's silent cut** of a wider value to a smaller type, as above. It stays refused: it is a choice JP10 makes on purpose.
- **A struct with no name** (`typedef struct { ... } Point;`), a struct given or taken as a value, a union.
- **Global variables**, and **variables on the stack**: arrays inside a function, or more values than registers.
- **`main`**, and more than six parameters.
- **A call to C** that neither `use cstd` nor `use cmath` declares.
- **A few instructions** with no JP10 form, such as `cmov` and `js`.

Calls between the functions of one file work, and a function that calls a refused one is refused too. On JP10's own C source, the most common reasons are structs: a struct with no name alone stops 382 of about 1,100 functions. The full counts are in [history.md](history.md), under "jp10 learn: where it stands".

## 5. How it is tested

- Each lesson's output is fixed in `tests/learn/`, and `jp10 check` has nothing to say about it. It agrees with its C on 10,000 random inputs and the difficult ones, in the three builds.
- `self/cmdtest.sh` compares `jp10 learn` with `jp10-seed learn`, the one in C. It does so on the lessons, on random functions, and with the output of gcc and objdump cut off or damaged. The output, the messages and the status have to be the same there, to the byte.
- 500 random C functions, from a fixed seed, use what the lessons use. Each one learn writes agrees with its C; each one it does not write is refused with a reason.
- learn runs on every file of JP10's own C source without crashing or hanging, and `jp10 check` refuses none of what it writes.

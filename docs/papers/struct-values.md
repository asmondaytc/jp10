# Starting values for structs

A design paper for 2.0, of December 24, 2026. It is built, on both sides. The last section has what Ted decided.

Decided already: only in `data`, the fields are named, a field that is not given is zero, and arrays of structs too.

With it comes one thing for a single variable: `p : reads *u8 = "a"`, which is refused today. See "A single pointer to text".

```
const   NUMBER = 1
        WORD   = 2

struct  Option { name: reads *u8, letter: u8, kind: u8, _pad: u16, most: i32 }
        Corner { x: i16, y: i16 }
        Screen { near: Corner, far: Corner, scale: f32, colour: u8[4],
                 title: reads *u8, next: *Screen }

data    options : Option[3] = {
            { name = "size", letter = 's', kind = NUMBER, most = 100 },
            { name = help, kind = WORD },
            { } }
        first   : Screen = { near = { x = 3, y = -1 }, scale = 0.5,
                             colour = { 1, 2, 0xFF, 0 }, title = "first" }

text    help = "help"
```

Once it is built, such a variable is as any other struct in memory. `options[i].kind`, `lea options[i], p`, `uses options` and `changes first` work as they do for a struct in `buffers`. It can be written to. No rule of the code section changes.

## How it is written

- **A struct's values** are `{ FIELD = VALUE, ... }`: `=`, as in the rest of `data`. The fields come in any order, each at most once. `{ }` is a struct of zeros.
- **An array's values** are as today: `{ VALUE, ... }`, without names, exactly one for each item. So a struct of zeros in an array is written, as `{ }`. Only fields can be left out.
- **Braces go inside braces** as the type does: a struct in a struct, an array in a struct, structs in an array. Braces count towards the 5,000 that blocks, parentheses, signs and sums may be deep in each other, and more gives that message.
- **Lines** are as today: a new line may start after a `{` or a `,`, and nowhere else. So the last `}` stands on the line of the last value. There is no `,` before a `}`.
- **The name of a field is only that.** In `{ size = size }` the first is the field, and the second a constant. A constant, a variable or a system call of the same name does not matter.
- `stack`, `buffers`, and `mov` do not take braces. No word becomes a keyword, so no program that builds today stops building.

### What a field takes

| The field is | It takes |
|---|---|
| a whole number | what `n : i64 = ` takes: a number, a character, a constant, a sum, `NAME.len`. It must fit the type |
| `f32`, `f64` | a decimal or a decimal constant, rounded once |
| `reads *u8` | a string, a name from `text`, or `0` |
| any other pointer | `0` |
| an array | braces, one value for each item, as an array in `data` takes today |
| a struct | braces with named fields |

- `NAME.len` may stand alone in a field. In the braces of an array it is still refused, as today, but there `NAME.len + 0` is a sum and is taken.
- `as` is refused in a field, as in an array. (`n : i64 = 5 as u64` is taken today, and the `as` does nothing. That does not change.)
- A `u8[16]` field does not take a string.
- An array of `reads *u8` still does not take `0`, in a struct either. That is the other open question in `PLAN.md`.
- The address of a variable or a function is not a starting value.

### A single pointer to text

A variable `reads *u8` in `data` takes what a field of that type takes: a string, a name from `text`, or `0`.

```
data    title : reads *u8 = "untitled"
        shown : reads *u8 = help
```

Today only `0` is taken, and no reason for it was found: the first pointers in `data` could only start as `0`, and arrays of texts came later. What is stored is the same address in both, and `reads` keeps the text from being written through it.

- It is written as today, with `.quad LABEL` in the place of `.quad 0`. The label and its number are as in "Labels and names", and the text counts as used.
- `as` after a string or a name from `text` is refused. `0 as u64` is taken today, and stays so.
- A string for any other type keeps the message of today, `the value of NAME must be a number, not a string`. Any other pointer still starts as `0`.
- Anything else for a `reads *u8` gives C11 below, with `NAME` for `PATH`, in the place of `a pointer in data starts as 0`.

## What is written to the `.s`

For each variable, in the place where a number or an array of `data` stands today:

```
	.balign	ALIGN
	.type	NAME, @object
	.size	NAME, SIZE
NAME:
```

`ALIGN` is the largest alignment among the struct's fields, and `SIZE` its size, times the count for an array: the same two numbers as for that type in `buffers`. `.data` stands before the first variable of the program, as today.

Then come the values, **in the order of the struct, not the order written**. Every field has its own lines:

| The field | Lines |
|---|---|
| a whole number, given | one: `.byte N`, `.short N`, `.long N` or `.quad N`, decimal, with `-` if negative |
| `f32`, `f64`, given | one: `.long BITS` or `.quad BITS`, the bits as a decimal number without a sign |
| a pointer, given as `0` | `.quad 0` |
| a pointer to text | `.quad LABEL` |
| an array, given | the lines of each item, in order |
| a struct, given | the lines of each of its fields, by these same rules |
| any field **not** given | one: `.zero SIZE`, with the size of the whole field |

- So a number given as `0` is `.long 0`, and one left out is `.zero 4`. The bytes are the same, and the listing shows which it was.
- `.zero` lines are never joined. `{ }` is one `.zero` for each field.
- **No padding is ever added**, between fields, at the end, or between items. A struct with a field out of line gets its warning, as today, and its bytes stand exactly where `offsetof` says. `as` takes a `.long`, or a `.quad` with a label, at any address.
- No comment and no other directive is written.

The example gives this:

```
	.balign	8
	.type	options, @object
	.size	options, 48
options:
	.quad	.Lstr1
	.byte	115
	.byte	1
	.zero	2
	.long	100
	.quad	help
	.zero	1
	.byte	2
	.zero	2
	.zero	4
	.zero	8
	.zero	1
	.zero	1
	.zero	2
	.zero	4
	.balign	8
	.type	first, @object
	.size	first, 32
first:
	.short	3
	.short	-1
	.zero	4
	.long	1056964608
	.byte	1
	.byte	2
	.byte	255
	.byte	0
	.quad	.Lstr2
	.zero	8
```

Tried by hand: `as` takes it, and the bytes are those gcc gives the same structs in C, apart from the addresses of the two strings, which point to the right text.

### Labels and names

- The translator invents one kind of label, and it is there already: **`.LstrN`**, for a string in braces. It is written in `.rodata` as today, after the texts of the same file, with `.asciz`.
- **The number** is from the one count of the whole program. A file's strings in `data` get theirs before those in its code, as today: variable by variable, and inside a variable **in the order of the `.quad` lines**. So `{ b = "x", a = "y" }` gives `y` the lower number if `a` comes first in the struct.
- The same string written twice is stored twice, as today.
- The variable has its own name, `LIB.NAME` for a private one of a library, and `program.NAME` or `LIB.NAME` where C has a function of that name: as every variable.
- A text that a field holds is used, so it goes into the program. `NAME.len` in a field is a number, and does not bring the text in.

### What does not change

- The `.s` of every program that builds today is the same, byte for byte.
- `--check` and the test build write the same `data`.
- The line map: it has nothing about `data`.
- `jp10 asm` shows all of a variable's lines under the line its name is on, and nothing under the lines its values go on to, as for an array today.
- `jp10 regs` leaves the variable out: it is not one value. `jp10 public` shows a public one as `data options : Option[3]`.
- `data` and `buffers` together are at most 1 GiB, with the message of today. A struct counts as an array does.

## The messages

All have status 1, and stop at the first mistake. The translator reads the whole file first, so a mistake in how something is written comes before one in what it means, wherever they stand.

`NAME` is the variable. `PATH` is the value the message is about, as it would be written in code, with items counted from 0: `options[1].kind`, `first.near.x`. For a value of the variable itself, `PATH` is `NAME`. `FIRST` is the struct's first field. `TYPE` is a type as messages show it today.

### While reading

These are of today, unchanged, with `NAME`, also inside inner braces:

```
expected , or } after a value of NAME, found ...
expected a value, found ...
a starting value of NAME must be a number, a constant, a string or a name from text
```

`NAME has no values between the braces` now comes while reading only if `NAME` is not a struct. New:

**R1, R2.** Names on some values, and not on others. The line is that of the value.

```
FILE:LINE: error: a value of NAME has no field name, but the one before it has
    Name every field of a struct, as in: { x = 1, y = 2 }.  The values of an array have no names.
```
```
FILE:LINE: error: a value of NAME has a field name, but the one before it has none
    Name every field of a struct, as in: { x = 1, y = 2 }.  The values of an array have no names.
```

**R3.** A `:` after the first word of a value.

```
FILE:LINE: error: expected = after the field FIELD of NAME, found ':'
    Write it as: FIELD = 1.  The type is in the struct already.
```

A word followed by `=` at the start of a value is a field's name. That is decided without knowing the type.

**The order,** for each value:

- If no value starts there, but a `}`, a `,` or the end of the file stands there, the message is `expected a value, found ...`, and not R1 or R2.
- R3 is checked before R1 and R2. So in `{ x = 1, y : 2 }` the message is about the `:`, and not about a missing name.

### While checking

First the type, with the messages of today: not a type, C's own struct, a struct that holds itself, and the warnings about alignment. Then the values, **in the order written**. For each pair of braces: first whether it is of the right kind (C1 to C6), then how many (C7), then each value in turn; for a field first its name (C8, C9), and then its value.

The line is that of the value, or of the field's name for C8 and C9. The line of a value in braces is that of its `{`.

**C1.** A struct with a value that is not in braces: `one : Item = 0`, or `pairs : Pair[2] = { 1, 2 }`, where `PATH` is `pairs[0]`.

```
FILE:LINE: error: PATH is a struct, so its starting values go in braces
    Name its fields, as in: { FIRST = ... }.  A field left out is zero.
```

**C2.** A struct with values without names.

```
FILE:LINE: error: PATH is a struct, so each value needs the name of its field
    Name its fields, as in: { FIRST = ... }.  A field left out is zero.
```

**C3.** An array with names.

```
FILE:LINE: error: PATH is an array, so its values have no names
    Write one for each item, in order, as in: { 1, 2, ... }
```

**C4.** A number or a pointer in braces. The second line has its end only when `PATH` is `NAME`.

```
FILE:LINE: error: PATH is TYPE, so it has one starting value, not braces
    Only an array or a struct takes its values in braces.  Write it as: NAME : TYPE = 0
```

This is a message of today, which says "Only an array takes".

**C5.** An array in a struct, without braces, and with nothing in them. For a variable the two messages of today stay.

```
FILE:LINE: error: PATH is an array, so its starting values go in braces
    Write one for each item, as in: { 1, 2, ... }.  Leave the field out if all are zero.
```
```
FILE:LINE: error: PATH has no values between the braces
    Give one value for each item, or leave the field out if all are zero.
```

**C6.** An array in a struct, of pointers other than `reads *u8`. For a variable the message of today stays.

```
FILE:LINE: error: an array of TYPE in data can only start as zeros
    Leave PATH out.  Only an array of reads *u8 takes strings and text names.
```

**C7.** The count: the message of today, with `PATH`. Its line is that of the last value, or of the first one too many.

```
FILE:LINE: error: PATH has N items but M starting values
    Give exactly one value for each item.
```

**C8.** A field the struct does not have, in the words of today for `p.zz`.

```
FILE:LINE: error: STRUCT has no field named FIELD
    Check the spelling in struct STRUCT.
```

**C9.** A field given twice, on the line of the second. `PATH` ends in the field.

```
FILE:LINE: error: PATH already has a starting value, on line N
    Give each field one value.
```

**C10.** A pointer other than `reads *u8`, with anything but `0`. A constant that is 0 is refused too, as it is for a variable today.

```
FILE:LINE: error: PATH is TYPE, and a pointer in data starts as 0
    Write 0, or leave the field out.
```

**C11.** A `reads *u8`, in a field or a single variable, with something else. A name that nothing declares gives `X is not declared`, with `Check the spelling, or add it to the text section.`, as today.

```
FILE:LINE: error: PATH must start as a string, a name from text, or 0
    It is reads *u8, a pointer to text.
```

**C12.** A whole number with a string. A decimal has its own message, below.

```
FILE:LINE: error: PATH must start as a number, not a string
    It is TYPE.  A field that holds a string is reads *u8.
```

**The rest** are the messages of today for a single variable, with `PATH` in the place of its name, and the line of the value:

```
the starting value of PATH must be a decimal, such as 0.0
the starting value of PATH must be a constant, but X is not one
X is not a text string, so it has no .len
X is not declared
N does not fit in PATH, which is TYPE
```

The values of an array in a struct have those of today for an array, with `PATH` for its name: `300 does not fit in an item of first.colour, which is u8`.

**Gone:** `NAME is a struct, and data holds numbers, pointers and arrays of them`, and `NAME is an array of structs, which cannot have starting values yet`. No new message is a warning.

## asm blocks

An `asm` block sees the variable as one in `buffers`: bytes under a name. It needs nothing new.

- It names it as `options` or `options+16(%rip)`, and must have it in `uses` or `changes`. The block writes its own numbers for the offsets. If the struct changes, they are wrong, and nothing says so: as for `buffers`.
- **A field left out has no label**, and neither has any other field.
- **`.LstrN` is not for an `asm` block.** A string added to `data` moves the number of every string after it. A block that needs the text should have it in `text`, and name that.
- A text that only an `asm` block or only a field names goes into the program. The rule that a `\` or an `.include` in a block keeps every text stays.
- A block that goes to `.data` itself adds its bytes after all variables of all files. Nothing stands behind them, and nothing aligns them.
- `.previous` in the first function means the section before `.text`: `.rodata`, or else `.bss`, or else `.data`. A program that moves its only buffer to `data` has no `.bss` any more. The line map's rules hold: it takes that section for "another" one, whichever it is.
- A label in a block with the name of the variable is refused by `as`, as today.

## The tools around it

- **`jp10 names`** goes through the values in braces, and never lists a field's name. It does not go through the braces of an array today: `{ nope }` is not listed, though `jp10 check` refuses it. Both are mended together.
- **`jp10 users`** works on words, not on the meaning. In the `data` section a word before a `=` is a field, and not a use, unless a `:` or a `*` stands before it: that is the type, as in `one : Item = {`. Without this, a library's public constant `size` would seem to be used by every `size = 1`.
- **`jp10 where`** does not know fields, and still does not.
- The editor needs no change. `jp10 learn` neither.

## The documentation

- `docs/reference.md`: the table of section 1; "Arrays with starting values" in section 4, which also says that a `reads` variable starts at 0; the last line of section 5.
- `docs/cheatsheet.md`, a line beside the one for arrays. `docs/getting-started.md`, after "Starting values in braces".
- `docs/why.md`: structs are no longer among what waits.
- `PLAN.md`: chapter 3, and the entry under "Later, if needed".
- `docs/ai-start.md`: trap 18 says that a text goes straight to a call only, and to use `lea` for its address; `data` is now a second way. Besides that, one new trap at most, `.x = 1` or `{ 1, 2 }` as in C, if there is room.

## The tests

### The C side, in `tests/`

1. **A program that runs,** `tests/values/values.j10`: every type of field at its smallest and largest value; fields out of order; fields left out at the start, in the middle and at the end; `{ }`; a struct in a struct; arrays of numbers, texts and structs in a struct; an array of structs, read with a variable index, for a size of 16 and one of 24; `NAME.len`, `offsetof` and `sizeof` in a field; a field, a constant and a variable of one name; writing to a field afterwards. Plain, with `--check`, and in the test build.
2. **The `.s`, to the byte:** the example here, against a file written by hand.
3. **Against C:** a tool makes random structs, nested and with padding, and random values for some fields. It writes them in JP10 and in C, and compares the bytes; a pointer to text by its text. Also with fields out of line, against `__attribute__((packed))`. Its count of variables is checked, so that it cannot pass on none.
4. **Failing programs,** in `tests/errors/`: one for each of R1 to R3 and C1 to C12, and for each message of "the rest", once with a `PATH` two deep. One with two mistakes, to fix the order; one with a mistake on the third line of the values; one with the wrong count of structs. Three `.expected` files change: `check_data_struct`, `check_data_array_structs` and `check_data_braces_not_array`.
5. **Libraries:** a private and a public variable; a struct from another library; a text from another library; a public variable whose struct is private, which is refused as today; a name that C has too.
6. **Texts:** one only a field holds is in the program; one with only `.len` in a field is not.
7. **An `asm` block** that reads a field and writes another, by offset.
8. **A single `reads *u8`:** with a string, a text and `0`, printed, and changed afterwards; from a library; a text only it holds is in the program; and C11, `as`, and a string for `*u8` and for `i64`, refused.
9. **`names` and `users`:** a name nothing declares, in a struct and in an array; a field named as a public constant is not a use, its value is, and so is the type before the `=`.
10. **1,000 braces deep** gives an ordinary message, and 5,001 the one of the limit, in both translators: `this is nested more than 5000 deep`.
11. **Broken copies** (`tests/mutants/`), each caught: values in the order written; a field left out as nothing; `.zero` one byte short; strings numbered in the order written; the text of a field, and of a single variable, not seen as used; a field given twice taken; the alignment of the first field for the struct's; a line of the variable for the value's.
12. **Once, by hand:** the `.s` of every program in the project, before and after, is the same.

`tests/checks.count` goes up for each section that gains checks, by what the run says.

### The JP10 side, in `self/`

1. `self/cparse/` gets the C side's reading, and both dumps the same form for values in braces. An array of plain values keeps `item`. New lines, each one step further in for each pair of inner braces: `field NAME LINE` before a named value, and `open LINE` and `close` around the values in inner braces.
2. `ptest.sh` and `ctest.sh` take the new programs and all failing ones of `tests/` by themselves. The dump, the message and the status are the same.
3. `self/vals/vals.j10`, with everything in point 1 of the C side and a library, `valslib.j10`, for `atest.sh`; the one that uses C is `tests/values/cvalues.j10`: the `.s`, the program and the map, in all four modes.
4. `utest.sh`: `users` as in point 9 above. `dtest.sh`: `names`, the same.
5. `fuzz.sh`: values in braces, right and wrong, nested up to five deep. Both say the same, or write the same.
6. `broken.sh`: a row for each broken copy of point 11.
7. `mtest.sh`: an array of 100,000 structs, for the memory and the time.

It is the first of the features, after the two fixes, `div` and deep nesting. The C side goes first, into main. `self/` does not use the new values in its own source until main is merged into `selfhost`, as `./jp10` builds it.

## Decided by Ted

1. **`=` for a field,** `{ x = 1 }`. In `data` a `:` gives a type, and the value comes after `=`.
2. **`{ }` is taken,** also for a whole variable.
3. **An array needs all its items,** though a struct does not need all its fields. A table with a line missing is then found.
4. **`NAME.len` may stand alone in a field.** A text and its length side by side are what a table is often for.
5. **`.zero` for what is left out,** and a line for each field, so that the listing shows what was written.
6. **`jp10 names` for arrays** is mended in the same change.
7. **A field and a single variable of `reads *u8` take the same:** both, or a reason. There is none, so both do.

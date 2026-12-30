# How the documentation is written

A style guide for the pages people read, approved by Ted on December 29, 2026. The cleanup it describes has not begun: it comes after the papers for 2.1. The guide is based on the docs at `e8c9348`; the numbers are counts made there. The last section has what Ted decided.

Decided already, by Ted: plain Markdown with ordinary relative links. One index page for each level: beginner, working, advanced. A small header on every lesson: level, read first, read next. "See also" links at the bottom. The reference stays one complete page. `PLAN.md` and the papers stay whole. Code follows "Names say what they hold".

## What this covers

| Page | The reader wants | Today |
| --- | --- | --- |
| Lesson | To learn one idea, by doing it | The 11 parts of `getting-started.md`; section 2 of `sdl.md`, `gtk.md` and `learn.md`; section 3 of `jpterm.md` |
| How-to | To get one thing done now | None. Pieces are in the reference, `sdl.md` and `gtk.md` |
| Reference entry | To look up one fact | `reference.md`, and `cheatsheet.md` in short |
| Command page | To know what a command does, prints and ends with | `reference.md`, section 24 |

It does not cover `why.md` and `from-the-designer.md`, which explain and are read whole; `ai-start.md` and `ai-lessons.md`, which have a form of their own that the tests check; the papers, `PLAN.md` and `history.md`. The language rules below are good for those too.

**One page, one kind.** A lesson does not list every case, and a reference entry does not teach. Each links to the other.

## What the docs do well today

These are kept, and the rest is measured by them:

- **Every whole program in `docs/` is built and run by the tests,** and its output compared. Other pieces of JP10 have to appear in a program that builds.
- **The bold first sentence says the point.** "**An array's name is its address** when a function expects a pointer." A reader who reads only the bold words gets the lesson.
- **Sentences are short:** 11 to 13 words on average, on all seven pages counted.
- **The program comes first, and then what to notice in it.**
- **A jump that skips has a comment that says so:** `# right answer: skip the error`.
- **Limits are said plainly:** "The kind must match the field, and jp10 cannot check it."
- **What it costs is a number,** with the file that measured it.

## Where they disagree today

| What | The differences | The rule below |
| --- | --- | --- |
| The second column of a function table | `Gives`, `Result`, `Does`, `Adds`, `Sorts`, in the reference alone. Only `process` has both what it does and what it gives | Reference entry |
| Where the type of a result stands | In front in most tables (`i64`: the length); `term` gives none, `arena` and `heap` only some | Reference entry |
| Lists of destroyed registers | With commas (`rax`, `rcx`) and without (`rax` `rcx`), often in one page | Reference entry |
| The fence of a terminal example | ` ```text ` in `docs/`, a bare fence in the README, where JP10 has a bare fence too | Examples |
| The `$` before a command | 6 with it, in getting-started and the reference. `sdl.md`, `gtk.md`, `jpterm.md`, `learn.md` and the README without | Examples |
| What a page calls itself | "This guide", "This chapter", "this page". The reference says "section", and once "chapter 7" for the same thing | Words |
| Quote marks | `’` and `'` in the same page: 19 and 60 times in the reference | Words |
| Exit status | Said for `run` and `time`, and for some cases of `upgrade`. Not for `notes`, `asks` or `public` | Command page |
| Short names in code | 100 of the 128 lines counted that declare a name of 1 to 3 letters, in seven pages, have no comment. `ai-start.md` and `ai-lessons.md` are done already | Names |
| Length of a lesson | From 146 to 475 words. "Counting" has five ideas: from and to, names for registers, jumps, `if`, and the editor's panel | Lesson |

The 128 lines were found by a pattern, which also counts `x`, `y`, `i` and `j`: a size, not an exact list.

## The lesson

One idea, done in one sitting. In this order:

1. **The header:** level, read first, read next (below).
2. **The title:** the idea, not the program: "Counting with a loop", not "sum".
3. **What you will have at the end,** in one or two sentences.
4. **The program, whole.** It can be typed in and run. A longer one is named with its path, and only the part that matters is shown.
5. **How to run it, and what it prints.**
6. **What to notice:** 3 to 5 points, each with a bold first sentence. A point about something else belongs in another lesson.
7. **Try this:** one to three changes to make. At least one is refused by `jp10`, and its message is shown: learning to read messages is part of every lesson.
8. **See also:** two to four links.

About 200 to 350 words, not counting code. A lesson uses only what lessons before it have explained; anything else gets a link or half a sentence.

This is a whole one:

````markdown
---
level: beginner
---

# Counting with a loop

Read first: [Hello](01-hello.md). Read next: [Bits](03-bits.md).

This program adds the numbers 1 to 100. You will see how a register gets a name, and how a loop ends.

```
program sum
use print

const   LAST = 100

functions
    start()

code
function start {
    regs  rbx number : i64
          r12 total  : i64

    mov 0, total
    mov 1, number
    loop {
        add number, total
        inc number
        cmp LAST, number
    } jle                              # 100 or less: go back
    call print("total ", total, "\n")
    call exit(0)
}
```

```text
$ jp10 run sum.j10
total 5050
```

## What to notice

**Everything goes from, to.** `add number, total` adds `number` to `total`.

**Registers get names.** `rbx number : i64` calls `rbx` `number`, and says that it holds a signed 64-bit number.

**A jump at the bottom goes back.** Read `cmp LAST, number` and `jle` as "if `number` is less than or equal to `LAST`".

## Try this

Print each number too. Put `call print(number, "\n")` first in the loop, and keep `number` in `rcx` instead of `rbx`. JP10 refuses it:

```text
sum.j10:18: error: number is in rcx, which print_end on line 17 destroys
    Put it in a register print_end keeps, such as rbx, or preserve it first.
```

Do what the second line says, and it runs.

## See also

- [Jumps and blocks](../reference.md#7-jumps-and-blocks) in the reference
- [Why it looks the way it does](../why.md#why-it-looks-the-way-it-does)
````

### The lesson header

Ted's plan has three things in it, which Obsidian shows as properties and GitHub as a table. That needs a block between two `---` lines at the top of the file. A link inside that block probably shows as text only, on GitHub and in Obsidian; that has not been tried. So:

- **`level` goes in the block,** as `beginner`, `working` or `advanced`. Obsidian can then sort and find by it.
- **Read first and read next go in one line under the title,** as ordinary links. They work everywhere, and stand in one place only, so they cannot disagree.
- The first lesson has no "Read first", and the last of a level reads on to the index of the next level.

The tests' reader of `docs/` passes over such a block: tried with a small page. mdedit does not know the block, and shows it as two lines across with text between them.

**File names** are a number and the idea: `02-counting.md`. The number is the order of reading. The title has no number, so a new lesson in between changes file names and links, but no text.

## The how-to page

The reader knows JP10 a little and has a task. No teaching, no history. In this order:

1. **The title is the task,** as the reader would say it: "Read a whole file".
2. **One sentence:** when to use this, and what to use instead when it does not fit.
3. **The code:** a whole program, as short as it can be, that also handles the failure.
4. **How it is run,** with what it prints when it works and when it fails.
5. **What can go wrong:** at most five points.
6. **See also:** the reference entry first.

It fits on one screen or two. It has no header with levels.

````markdown
# Read a whole file

For a file that fits in memory. For a larger one, read it in pieces: [file_open and file_read_full](../reference.md#18-files-and-folders-use-files).

```
program show
use print
use heap
use files

functions
    start()

code
function start {
    stack whole : *u8                  # where the file's text will be
          size  : i64
    regs  rdi whole_at : **u8
          rsi size_at  : *i64
          rbx status   : i64
          r12 text_at  : *u8
          rax why      : reads *u8

    lea whole, whole_at
    lea size, size_at
    mov file_read_all("notes.txt", whole_at, size_at), status
    if status < 0 {
        mov error_text(status), why
        call eprint("show: notes.txt: ", why, "\n")
        call exit(1)
    }
    mov whole, text_at
    call print(text_at)
    call heap_free(text_at)
    call exit(0)
}
```

```text
$ jp10 run show.j10
milk
bread
```

With no such file it prints this, and the status is 1:

```text
show: notes.txt: No such file or directory
```

## What can go wrong

- **A zero byte in the file ends the text** for `print`. Use `print_bytes` with `size`.
- **The piece is yours to free,** with `heap_free`, and only when the call gave 0.

## See also

- [Files and folders](../reference.md#18-files-and-folders-use-files) in the reference
````

## The reference entry

For looking something up. It is complete, and says each thing once. The entry of a library, in this order:

1. **The heading:** `## 21. Hashing: use hash`, as today.
2. **One or two sentences:** what it is for, and what it is not for.
3. **The table,** always with these three columns:

   | Function | Does | Gives |
   | --- | --- | --- |
   | `str_find(text, letter)` | Looks for the first `letter` in `text` | `i64`: its position from 0, or -1 |

   `Gives` starts with the type. A function that gives nothing has "Nothing". Arguments have whole words for names.
4. **What it destroys,** in one sentence right under the table, always in this form: "All destroy `rcx`, `rdx`, `rsi`, `rdi` and `r8`-`r11`." With commas.
5. **The rules,** a list, each with a bold start.
6. **What it cannot check,** in bold, when there is something.
7. **What it costs,** when it has been measured, with the file that has the numbers.
8. **A whole program,** at the end, with its output checked by the tests.

An entry of the language (a word, a kind of block) has the same order, with "Write" and "Does" as the columns of its table.

- **No teaching words:** no "let us", no "remember".
- **A mark such as `(2.0)`** says since when. It stands after the first sentence of what is new, and goes when 3.0 comes out.
- **The cheat sheet repeats the reference in fewer words,** and never says something the reference does not.
- What `self/words.sh` writes between its two comment lines is not edited by hand.

## The command page

Every command has an entry of the same form. Today the table of section 24 has one line for each, and only some have more text below it. In this order:

1. **The heading** is the command, without its options: `### jp10 asks`.
2. **One sentence:** what it does.
3. **The forms,** one to a line, each with what it is for.
4. **An example:** the command, and exactly what it printed.
5. **How to read it,** when that is not plain.
6. **What it changes on the disk,** or "It changes nothing."
7. **The status it ends with,** each number and when.
8. **What it does not see or do.**

````markdown
### jp10 asks

Lists every system call a program can make, with its number and where.

```text
jp10 asks FILE            a program, or a library
jp10 asks --check FILE    the same, as built with --check
```

```text
$ jp10 asks cat.j10
exit 60: 3 in cat.j10
open 2: 1 in cat.j10
read 0: 1 in cat.j10
write 1: 2 in cat.j10
```

Read the first line as: `exit` is system call number 60, and `cat.j10` makes it in 3 places.

It changes nothing. **Status:** 0 when the list is written, 1 when there is a mistake in the file, or it cannot be read.

**What it cannot see,** it says last: what C asks for, and an `asm` block with a `syscall` and no `asks`.
````

A command is described in four places: what `jp10` prints when it is used wrongly, the reference, the cheat sheet, and the page it belongs to. **The reference is the whole one.** The others are shorter and may not say anything else. `jp10 regs`, `jp10 names` and `jp10 where` are printed by `jp10`, as "for the editor", and are not in the table of section 24: they get a line there.

## How examples are shown

| What | Fence | Checked by section 18 |
| --- | --- | --- |
| JP10 | ` ``` ` alone | Yes: built and run, or found in a program that builds |
| JP10 that is wrong on purpose | ` ```j10 wrong NAME ` | Yes, on the two pages for agents only |
| A terminal, output, a message, a file format | ` ```text ` | No |
| C | ` ```c ` | No |

- **A command that is typed has `$ ` in front** when its output follows. A list of forms, with what each does beside it, has none.
- **Output is copied, never written by hand.** What is left out is shown as `...` on a line of its own.
- **Whole programs where possible.** A piece is for showing one line of a program the page has named.
- **A program's name is used once in all of `docs/`:** the tests write each one to a file with its name.
- **Comments in code say why, or what is skipped.** They do not repeat the instruction.
- **No example has an `asm` block.**
- **The README is not checked by section 18,** so its programs are kept few and short.

## How messages are shown

- **Whole:** both lines, exactly as `jp10` prints them, in a ` ```text ` block. The second line says what to do, and is the one the reader needs.
- **With the short file name,** `sum.j10:18:`, as it is when run in the program's folder.
- **In a sentence, exact words in backticks,** and only as many as are needed to know it again: `is in rcx, which print_end on line 17 destroys`.
- **Say which kind it is:** an error (nothing is built), a warning (it is built), a note (nothing is wrong).
- **Then say what to do.** A message shown without its cure is half an example.
- **A message in a page can grow old,** as section 18 checks messages on the two pages for agents only.

## Plain language

**Sentences**

- One thought in each. Over 30 words, cut it in two: the reference has 23 such sentences today, the others 0 to 5.
- Say what to do, not what to avoid, where both are possible.
- "You" is the reader. "JP10" is the language, and `jp10` the command.
- Present tense: "`print` writes", not "will write".

**Words**

- American spelling, on every page: color, behavior, center, math.
- The short word: "use", not "utilize"; "so", not "consequently".
- No "simply", "just", "easy" or "obviously" about what the reader has to do. What is easy for the writer may not be for the reader.
- A technical word is explained where it is first used on a page: "a system call, a request to Linux".
- One word for one thing: "destroys" for a register that is lost, "gives" for a result, "refuses" for an error, "places" for digits after the point. The docs do this well already.
- "For example" and "such as", not "e.g."; "and so on", not "etc."
- A page is a "page", and a part with a number a "section". "Chapter" is for `PLAN.md`.

**Form**

- A bold sentence starts a paragraph that has a point. No more than one in a paragraph.
- A list for things of the same kind, a table for things with the same two or three facts, and sentences for reasons.
- Straight quotes, `'` and `"`: they are what the keyboard gives, and what a search finds.
- Numbers with their unit and how they were measured: "13% of a core, for a 960 by 720 window at 60 frames a second".
- A link says where it goes: "[Sorting](reference.md#19-sorting-use-sort)", not "[here]".

## Names in examples

The rule of `AGENTS.md`, "Names say what they hold", is for every line of JP10 in a page. A reader copies the example, names and all.

- **Whole words:** `number`, `total`, `letter`. Not `n`, `t`, `c`.
- **An abbreviation has a comment with the word,** where it is declared or first used: `rcx cnt : i64    # counter`.
- **With no comment, only** `x`, `y` and `z` for coordinates, and `i` and `j` for loop indexes.
- **The arguments in a table of functions too:** `str_find(text, letter)`, not `str_find(s, c)`. Those are the library's own names, so the library changes with the table: a code change, which goes to Rig.
- **The first lesson that uses `i` says why** it is allowed.
- **Names from C stay C's:** `argc`, `argv`, `SDL_Event`.

The names change as each page is cleaned, not all at once. The programs under `docs/examples` and `tests/` that the pages show change with them, so that part is no text-only commit.

## What the tests need first

Three things stand in the way of pages in folders of their own. They are facts from `tests/run_tests.sh` and `tests/tools/doccheck.c`:

- **Section 18 reads `docs/*.md` only.** A page in `docs/lessons/` would not be checked at all, and nothing would say so.
- **A wrong example has to be on `ai-start.md` or `ai-lessons.md`.** On any other page the tests fail, saying that it is not shown.
- **No test follows the links between pages.** With many small pages, a renamed one leaves dead links.

**The first two are changed before any file moves to those folders.** Section 18 also learns to check the messages in the "Try this" of a lesson. The third is an idea.

## What goes where

The cleanup comes after the papers for 2.1, in this order. Each step can be a batch of its own.

1. Section 18 reads `docs/lessons/` and `docs/howto/`, wrong examples and the messages of "Try this" too. No file moves before that.
2. `docs/lessons/`: the 11 parts of getting-started become lessons, the long ones cut up, with the three index pages. "Counting" becomes at least two: the loop, and where a jump goes with `if` beside it. `getting-started.md` stays as a short page that leads to them, as other pages link to it.
3. `docs/howto/`: a first few, from what the docs have already: read a whole file, save a file safely, sort records, run another program, test a window without a screen.
4. The reference: the tables, the lists of registers, the names, the commands. The arguments' names in the libraries change with it, as code, through Rig.
5. `sdl.md`, `gtk.md`, `jpterm.md` and `learn.md`: the worked program of each becomes a lesson, and the rest stays.
6. The spelling, on each page as it is cleaned.

## What Ted decided

On December 29, 2026:

1. **The header:** only `level` between the `---` lines, with "Read first" and "Read next" as links under the title.
2. **Folders:** `docs/lessons/` and `docs/howto/`, with the reference and the rest where they are. Section 18 learns to read both before any file moves there.
3. **Spelling:** American, everywhere, as that is what Ted writes.
4. **The function tables:** always `Function`, `Does`, `Gives`.
5. **The arguments' names in the libraries** change with the tables, such as `str_find(text, letter)`. It is a code change, and goes through Rig. A name of an argument is not part of a call, so no program changes.
6. **Messages:** section 18 also checks the messages shown in the "Try this" of each lesson, as it does for the two agent pages.

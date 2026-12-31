# jpterm: a terminal, and a window with no C at all

*For `main` (2.1-dev). The `jpterm` of 2.0.2 does not have "Whole pictures", and keeps only the two reds of the 16 basic colors.*

`jpterm` is a terminal window written in JP10. It talks to the X server over its socket, with system calls only: no Xlib, no GTK, no C library. This page says how to use it, works through a small program with the same window library, and shows how the parts fit together. All of it is in `apps/jpterm`.

## 1. SDL, GTK, or this

| | For | Needs |
| --- | --- | --- |
| [SDL](sdl.md) | Games: pictures, sound, a clock, many keys at once | SDL2 |
| [GTK](gtk.md) | Desktop programs: buttons, text boxes, menus, dialogs, every script and input method | GTK 3 |
| `xwin`, here | Small tools: colored areas, text in one fixed font, and keys | An X server, and nothing to install or link |

`xwin` has no pictures and no widgets, and has one window. The mouse's buttons come as events, and copy and paste are a file beside it, `xclip`. A program that uses it is one file that runs on any x86-64 Linux with an X server. It is not in `lib/` yet: copy `xwin`, `xconn`, `xkeys`, `xsyms`, `jpcaps`, `jpfont` and `jpglyphs` from `apps/jpterm` into your program's folder.

## 2. jpterm

```text
jp10 build apps/jpterm/jpterm.j10
apps/jpterm/jpterm                    your shell: $SHELL, or /bin/sh
apps/jpterm/jpterm less notes.md      another program, with its arguments
apps/jpterm/jpterm --back 100 ...     100 MB for the lines above the screen, not 32
apps/jpterm/jpterm --palette green    all in shades of green; amber is the other one
```

It starts with 80 columns and 24 rows, and the program is told of each new size. The cursor is a full block while the window has the keys, and an outline when it has not.

**How it ends.** When the program ends, the window closes, and `jpterm` exits with the program's status, or 128 and the number of the signal that ended it. The close button closes the terminal, so what runs in it gets the signal SIGHUP, and `jpterm` exits with 0. If there is no display, or the program cannot be run, it says so in one line and exits with 1.

**What it knows.** `TERM` is `xterm-256color`: colors, 256 and exact ones; bold, dim, underlined, reversed, hidden and struck out (an italic is underlined); the other screen that full-screen programs use; the title. bash, less, vi and the programs with `use term` are tested in it, key by key.

**Whole pictures.** A program can mark each picture it draws, with `CSI ? 2026 h` before and `CSI ? 2026 l` behind it (a synchronized update). `CSI` is `ESC [`. `jpterm` then shows it only when it is whole, but waits at most 150 ms, so one that never ends does not stop the window. Asked with `CSI ? 2026 $ p`, it says that it can. For a program without marks it waits until nothing has come for 2 ms, and at most 4 ms.

**Palettes.** `--palette green` and `--palette amber` draw everything in shades of one color, as on an old phosphor screen: a color shows as how bright it is, and bright white is the brightest. Only a clear red stays as it is, so that an error stands out: the two reds of the 16 basic colors, and any other color, out of the 256 or exact, for which all three of these hold:

- its red is at least 128 of 255;
- its weakest part is at most 55% of its red;
- its hue is at most 20 degrees from pure red towards pink, or at most 10 towards orange. (A limit itself still counts as red.)

The two sides differ because of Claude Code: it draws its errors in color 211, which is 20 degrees towards pink, and its logo in an orange that is 15 degrees from red. So the errors stay red, and the logo becomes a shade. Without the option, or with `--palette plain`, the colors are xterm's. The palettes are the table `themes` in `apps/jpterm/jpterm.j10`, one entry each: the brightest shade, the text, the background and the 16 basic colors.

**Lines above the screen.** What goes off the top is kept, with its colors, and with the text on the screen it is one: a selection may begin up there and end below, or be longer than the window.

| | |
| --- | --- |
| Shift+Page Up, Shift+Page Down | Half a screen up or down |
| The wheel | Five lines |
| Drag above or below the window | A line further every 50 ms, while the button is held |
| Any key that goes to the program, or a paste | Back to the bottom |

While you are up there, a small number in the top right corner says how many lines are below the window. New output does not move what you look at; only the number grows.

They are kept by memory, not by count: 32 MB, or what `--back MB` says, from 0 (none) to 4,096. A line takes its characters, 12 bytes for each change of color or style, and 8 more. So 32 MB hold about 660,000 lines of source code, 420,000 of `ls -l --color`, or 32,000 with a color of its own for every character. The memory is taken as it is needed, and when it is full the oldest lines go.

**When the window gets narrower or wider,** long lines flow to the new width, on the screen and above it. What is marked stays on its text, and while you are scrolled back the first character in view stays in the first row. A bar of color up to the edge is cut and stays one row high. The line the cursor is in is not wrapped again but cut. bash and fish draw it again themselves, from as many rows up as it had. With another number of rows they would write over the output above it. With a program that does not draw it again, what is cut off that one line is gone. The other screen is cut too, as in other terminals.

A program on the other screen, such as vi or less, has none above it, as in xterm. There the program gets Shift+Page Up itself, and for each notch of the wheel five Up or Down arrow keys: less and man move five lines, and in vi and nano the cursor does. Nothing is sent while the left button is held. A program turns that off with `ESC [?1007l` and on with `h`; one that asks for the mouse gets nothing from the wheel. `clear` empties them (`ESC [3J`), and so does a reset (`ESC c`). A window with more rows takes lines back from above.

Four things xterm does otherwise, unless it is told: new output takes it to the bottom, a key does not, it keeps 1,024 lines, and the wheel sends no arrows.

**Copy and paste.**

| | |
| --- | --- |
| Drag with the left button | Selects. The text can be pasted at once |
| Double click, triple click | A word or a web address, or a whole line, however many rows it has. Drag on to take more of them |
| Middle button, or Shift+Insert | Pastes what was selected last, here or in another program |
| Ctrl+Shift+C | Copies the selection to the clipboard. With nothing selected, the clipboard stays as it is |
| Ctrl+Shift+V | Pastes the clipboard |

**A word** is made of letters, digits and `: / . ? = & - _ % + ~ # @`, so a double click anywhere in `http://a.b/c_d-e?f=1&g=2` takes all of it. What ends a sentence is left off: `. : ?` at the end, as many as there are; and `, ; !` and quotes are in no word. So `see http://a.b/c.` gives the address without the period.

**Brackets** end a word: a double click on `write` in `call write(1, "x")` gives `write`. Only in a web address, a word with `://` in it or `www.` at its start, do `( )` and `[ ]` join, where they are pairs. So `https://en.wikipedia.org/wiki/Mercury_(planet)` is taken whole, and `(see https://a.b/x_(y))` gives `https://a.b/x_(y)`.

A click on something left off, or on any other sign, takes that sign and equal ones beside it. This is on purpose, whatever xterm does. Its own words are letters, digits and `_`. Ubuntu sets its xterm to take addresses too, with what follows them, in `/etc/X11/app-defaults/XTerm` (`charClass`); Debian has that line as a comment.

Ctrl+C and Ctrl+V go to the program, as in every terminal. A line that is too long for its row is copied as one line, and spaces at the end of a line are left out. In a paste, a line end is Enter, and control characters other than tabs are left out. A program that asks for it, as bash does, gets a paste in brackets (`ESC [200~` and `ESC [201~`). A pasted command then waits for Enter; without the brackets each line runs at once. The text is there for others while `jpterm` runs, and goes with it. A paste of more than 64 MB is not pasted at all.

**What it does not do:**

- Tell a program about the mouse. A program that asks for it gets nothing from the wheel here, nor from a click. For Claude Code and Grok's CLI, see [Agent CLIs in jpterm](#agent-clis-in-jpterm).
- Dead keys, the Compose key, and typing Chinese, Japanese or Korean. AltGr works.
- Characters the font has not: they are an empty box, two columns wide for wide ones. It has Latin, Greek, Cyrillic, arrows, math, box drawing, blocks and braille, in one size, 9 by 18 pixels. Combining accents are dropped.
- Shift on the number pad with Num Lock on: it gives the digits, as without Shift. xterm does what the system's keyboard data says, and before `xkeyboard-config` 2.48 (Ubuntu 24.04 has 2.41) that is Home, Up and the like.
- Three things about keys that Xlib, and so xterm, does otherwise:
  - Turkish, Caps Lock with the `i` that has a dot: I, where Xlib gives İ. With Shift as well it is İ, where Xlib gives i.
  - Polish, Caps Lock with AltGr: q gives Π and with Shift Ω, where Xlib gives Ω and π.
  - Romanian, Shift and AltGr on a key that has nothing for the two: the character it has with AltGr alone, where Xlib gives nothing.
- Another computer's screen, as with `ssh -X`: the X server has to be on this one.

**Speed.** `bench/jpterm/RESULTS.md` has the numbers, and what they do not say:

- 10 MB of text take 99 ms here, and 311 ms in xterm.
- Another width of the window takes 0.5 ms or less, or 9 to 11 ms when you are scrolled back to the oldest of 32 MB.
- It uses about 320 KB of memory before anything has scrolled, and at most 32 MB more when the lines above the screen are full.
- With nothing to do it does not wake at all.

### Agent CLIs in jpterm

Two things about `jpterm` are so by design, and an agent's program that runs in a terminal meets both:

- **It keeps only lines that go off the top of the main screen.** A program that uses the other screen, or draws its whole screen again each time, leaves nothing above it.
- **It passes no mouse.** Such a program cannot scroll its own view by the wheel either.

Started as they are, Claude Code and Grok's CLI both use the other screen. Each can be told to write its lines one after another. Then the whole conversation is above the screen, for the wheel and Shift+Page Up, as far as the memory for lines goes (`--back`).

| Program | Start it with | In fish, for good |
| --- | --- | --- |
| Claude Code | `CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN=1 claude` | `set -Ux CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN 1` |
| Grok's CLI | `grok --minimal` | `alias --save grok 'command grok --minimal'` |

Grok's `--no-alt-screen` is not enough: it leaves the other screen, but still draws everything again. This was tried with Claude Code 2.1.358 and Grok 1.0.122.

## 3. A window: typed

It shows what you type. Backspace takes the last character away; Escape or closing the window ends it, and the text is printed.

```
program typed
use print
use heap
use files
use strbuf
use strings
use jpglyphs
use jpfont
use xsyms
use jpcaps
use xkeys
use xconn
use xwin

const   PAPER  = 0x202830
        INK    = 0xF0F0E0
        ESCAPE = 0xFF1B                # a key's number: its keysym
        ERASE  = 127                   # what Backspace gives
        NO_MEMORY = -12

data    wide  : i32 = 400              # the window now
        high  : i32 = 100

buffers event : WinEvent
        line  : StrBuf                 # what was typed

functions
    draw()                             # the whole window
        changes rax, rcx, rdx, rsi, rdi, r8-r11
        uses    wide, high, line, x_screen, plain_first, plain_last, plain_glyph, bold_first, bold_last, bold_glyph, glyph_rows
        asks    poll, read, sendto
    key(rbx pressed: reads *WinEvent)  # one went down
        returns rax i64                # below 0: no memory
        changes rcx, rdx, rsi, rdi, r8-r11, line
    follow()                           # until Escape, or the window is closed
        returns rax i64                # 0, or below 0: something is wrong
        changes rcx, rdx, rsi, rdi, r8-r11, event, line, wide, high
        uses    keysym_from, keysym_char, x_screen, plain_first, plain_last, plain_glyph, bold_first, bold_last, bold_glyph, glyph_rows
        asks    poll, read, sendto
    start(r14 argc: i64, r15 argv: **u8)

code
function draw {
    regs  rax edge : i64               # where the text ends
          rdi x    : i32

    call win_fill(0, 0, wide, high, PAPER)
    call win_text(10, 10, "Type, and Escape ends:", 0x80C0FF, PAPER, STYLE_BOLD)
    mov win_text(10, 40, line.p, INK, PAPER, 0), edge   # in characters
    imul FONT_WIDE, edge
    add 10, edge                       # after the last character
    fit edge, x
    je { mov 0, x }                    # it fit: skip
    call win_fill(x, 40, 2, FONT_HIGH, 0xFFC040)
}

function key {
    regs  rdi line_at : *StrBuf
          rcx last    : i64
          rax byte    : u8

    if pressed.n = 0 { return 0 }      # Shift, or one that gives nothing
    mov pressed.bytes[0], byte
    if byte = ERASE && line.length > 0 {
        mov line.length, last
        loop {                         # a character may be several bytes
            dec last
            mov line.p[last], byte
            and 0xC0, byte
            if last = 0 || byte != 0x80 { break }
        }
        mov last, line.length
        mov 0, line.p[last]
        return 0
    }
    if byte < ' ' || byte = ERASE { return 0 }
    lea line, line_at
    return strbuf_add_bytes(line_at, pressed.bytes, pressed.n)
}

function follow {
    regs  rbx happened : reads *WinEvent
          r12 kind     : i64
          rdi event_at : *WinEvent
          rax status   : i64
          rax size     : i32

    preserve rbx, r12 {
        lea event, happened
        loop {
            lea event, event_at
            mov win_event(event_at, -1), kind      # -1: however long it takes
            if kind < 0 { return kind }
            if kind = WIN_CLOSE { return 0 }
            if kind = WIN_SIZE {
                mov happened.wide, size
                mov size, wide
                mov happened.high, size
                mov size, high
            }
            if kind = WIN_KEY {
                if happened.key = ESCAPE { return 0 }
                mov key(happened), status
                if status < 0 { return status }
            }
            if kind != WIN_FOCUS { call draw() }
        }
    }
}

function start {
    regs  rbx status      : i64
          rcx after       : **u8
          rdi environment : reads *reads *u8
          rdi line_at     : *StrBuf
          rax result      : i64
          rax why         : reads *u8

    lea line, line_at
    mov strbuf_init(line_at), result
    if result < 0 { call exit(1) }
    lea argv[argc + 1], after          # the environment, after the arguments
    mov after as reads *reads *u8, environment
    mov win_open(environment, "typed", 400, 100, PAPER), result
    if result = 0 { mov follow(), result }
    mov result, status
    if status = 0 { call print(line.p, "\n") }
    if status = NO_MEMORY { call eprint("typed: too little memory\n") }
    if status < 0 && status != NO_MEMORY {
        mov win_why(), why
        call eprint("typed: ", why, "\n")
    }
    call win_close()
    lea line, line_at
    call strbuf_free(line_at)
    if status < 0 { call exit(1) }
    call exit(0)
}
```

What to notice:

- **The environment comes from `start`.** It lies right after the arguments. `win_open` finds `DISPLAY` and the server's cookie in it.
- **Everything is an event.** `win_event` waits, sends what was drawn, and says what happened: `WIN_KEY`, `WIN_DRAW`, `WIN_SIZE`, `WIN_FOCUS`, `WIN_CLOSE`, a mouse button in `WIN_PRESS`, `WIN_RELEASE` and `WIN_DRAG`, or `WIN_NOTHING` when the time you gave is over. Below 0 the connection is gone, and `win_why` says why.
- **The server keeps no picture.** On `WIN_DRAW` a part of the window has to be drawn again. `typed` draws all of it each time, which is fine at this size; the event says which part, in `x`, `y`, `wide` and `high`.
- **A key comes twice:** `key` is its number (a keysym: `0xFF1B` is Escape, whatever the layout), and `bytes` with `n` what a terminal would send, in UTF-8. Shift alone has an `n` of 0.
- **Drawing never fails.** Once the server has gone, what you draw is thrown away, and the next `win_event` or `win_show` says so. So only those two are looked at.
- **Long `uses` lists.** The font's tables are in `data`, and a function that draws names them all, and so does every function that calls it.

## 4. The window library

| Call | Does |
| --- | --- |
| `win_open(env, title, wide, high, color)` | Opens the window. 0, or below 0 |
| `win_event(ev, ms)` | The next thing that happened, into a `WinEvent`. Waits `ms`: 0 not at all, -1 for ever |
| `win_fill(x, y, wide, high, color)` | A filled area |
| `win_text(x, y, text, color, behind, style)` | UTF-8 text, 9 by 18 pixels a character. Gives how many characters it drew |
| `win_chars(x, y, chars, n, color, behind, style)` | The same from a list of `u32` characters |
| `win_show()` | Sends what was drawn now. 0, or below 0 |
| `win_title(title)`, `win_arrows(on)` | Another title; the arrows as `ESC O A`, as some programs ask for |
| `win_id()`, `win_wants(events)`, `win_atom(name, n)` | For `xclip`: the window's number, more kinds of events, and the number of a name |
| `win_why()` | What went wrong, in words |
| `win_close()` | Closes it. Safe twice |

A color is `0xRRGGBB`, a place is in pixels from the top left, and what lies outside the window is left out. A style is `STYLE_BOLD`, `STYLE_UNDER` and `STYLE_STRIKE`, added together. The screen has to be a TrueColor one, as all are today.

**Copy and paste** are in `xclip.j10`, beside it:

| Call | Does |
| --- | --- |
| `clip_start()`, `clip_end()` | After `win_open`, and before `win_close` |
| `clip_take(which, p, n, time)` | This text is the selection now: `CLIP_PRIMARY` or `CLIP_CLIPBOARD`. `time` is the one in the event that asked for it |
| `clip_copy(time)` | What is in PRIMARY goes to CLIPBOARD too |
| `clip_ask(which, time)` | Asks for the text. `CLIP_NOTHING`: it comes later; `CLIP_TEXT`: it is there at once |
| `clip_event(ev)` | For each `WIN_OTHER`. Gives `CLIP_TEXT` when the text is there, `CLIP_REFUSED` when it will not come, `CLIP_LOST` when another program has PRIMARY |
| `clip_text(n)`, `clip_done()` | The text that came, and its bytes in `n`; then that it was used |
| `clip_busy()`, `clip_wait(now)` | Is a text on its way, and how long `poll` may wait |

**To wait for something else too,** `poll` it beside `x_socket()`, as `jpterm` does. Call `win_event` with 0 until it gives `WIN_NOTHING`, and only then `poll`: an event may have been read already. Watch for writing as well while `x_unsent()` is above 0.

## 5. How it works

| File | What it does |
| --- | --- |
| `xconn.j10` | The connection: the socket, the cookie, requests out, answers and events in |
| `xkeys.j10`, `xsyms.j10` | From a key to its number, and to bytes |
| `jpcaps.j10` | The capital of every small letter up to U+FFFF, from Unicode's table |
| `jpfont.j10`, `jpglyphs.j10` | X's font `9x18`, as numbers |
| `xwin.j10` | The window |
| `xclip.j10` | Copy and paste with other programs, large texts in pieces |
| `linering.j10` | A ring of lines with a limit in memory: it knows nothing of terminals, and any program can use it |
| `jpline.j10` | A row of the screen as a few bytes, and back |
| `jpselect.j10` | From two places, on the screen or above it, to the text between them |
| `jpscreen.j10`, `jpwide.j10` | What is on a terminal's screen: it reads the bytes a program sends, and knows no window |
| `jppty.j10` | A program in a terminal of its own |
| `jpterm.j10` | One loop between them |
| `xdemo.j10` | What `xwin` can do, in one window |

**One loop, no handler, no thread.** `jpterm` waits in one `poll` for three files: the X server's socket, the pseudo-terminal, and a `signalfd`, through which SIGCHLD, SIGTERM and SIGHUP come as something to read. A signal then cannot arrive in the middle of anything.

**A picture is what is there now,** not what was sent. The bytes change the screen model, which marks the rows that changed. At most 60 times a second those rows are drawn, and not before the last picture has gone out. That is why a program that prints for ever costs little.

**A line has a number,** from the first one on, and keeps it when it goes off the top. The window, the selection and the mouse speak of lines by number, so none of them moves when the program writes. A line that is dropped takes its number with it.

**Neither side waits for the other.** No socket or terminal blocks. While something waits to be sent, what comes in is read too, and Ctrl+C gets through while a program prints.

**A dead server is an error, not a signal:** `sendto` with `MSG_NOSIGNAL` gives -EPIPE where `write` would end the program.

## 6. Testing

The tests start an X display of their own (`Xvfb`) and press keys with `xdotool`. `tests/jpterm/typed.sh` is the shortest, and tests the program above.

- **Every pixel is compared.** `tests/tools/fontpaint.c` draws the same picture from X's own font files and knows nothing of `jpfont`.
- **The screen model is compared with tmux and xterm,** on sequences made by hand, recordings and thousands of random ones. Where the two differ, it does as xterm; `tests/jpterm/screens.differ` has each case with its reason.
- **Real programs are typed at twice,** without a window and in one, and have to show the same (`tests/jpterm/real.sh`).
- **Copy and paste go through xclip, xsel and xterm,** and `tests/tools/clipside.c` is a program that has a text and ends, says nothing, or breaks the rules (`tests/jpterm/clip.sh`).
- **The lines above the screen are compared with tmux and xterm,** and the ring with a model in C, `tests/tools/ringagree.c` (`tests/jpterm/back.sh`).
- `tests/tools/xfake.c` is a server that goes wrong: it refuses, says nothing, stops taking anything, or goes away after so many bytes.

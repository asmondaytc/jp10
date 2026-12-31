# GTK: windows, buttons and text

*For JP10 2.0.2 and for `main` (2.1-dev).*

GTK 3 is a C library for desktop programs: windows, buttons, text boxes, dialogs. JP10 comes with its description file, `lib/gtk3.j10`, so a program says `use gtk3` and calls it like any C library ([reference](reference.md), section 23). This chapter works through a small program, then shows what a real one does with the rest: the markdown editor mdedit, in `apps/mdedit`.

## 1. What you need

GTK 3's development package: `libgtk-3-dev` on Debian and Ubuntu, `gtk3-devel` on Fedora, and `pkg-config`. `lib/gtk3.j10` is what `jp10 header` wrote for GTK 3.24.52: 10,935 functions, 564 structs, 6,510 constants and 364 texts, with GLib, Pango and Cairo among them. With another version installed, a build gives a warning with the command that makes the file again. Never change that file by hand; lines of your own go in a library of your own.

Size is no worry: a program carries none of the constants, and of the texts only those it uses. `words` below is about 20 KB, and checking it takes 0.15 s.

GTK's own documentation, for C, is what to read beside this: names, arguments and order are the same.

## 2. A window: words

A text box, the number of words in it, and a button that empties it. Ctrl+Q or closing the window ends it, and it prints the last count.

```
program words
use print
use strings
use gtk3

data    window : *GtkWidget     = 0
        buffer : *GtkTextBuffer = 0
        label  : *GtkLabel      = 0
        asked  : i32 = 0               # on_idle is on its way
        many   : i64 = 0               # the words, as last counted

functions
    count(rdi s: reads *u8)            # the words in s
        returns rax n: i64
        changes rcx, rdx, rdi
    fill(rdi box: *GtkBox)             # what is in the window
        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15, buffer, label, asked, many
    add_keys()                         # Ctrl+Q
        uses window
        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15

    callback on_changed(rdi b: *GtkTextBuffer, rsi data_: *u8)
        uses buffer, label
        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15, asked, many
    callback on_idle(rdi data_: *u8)
        returns rax i32                # 0: not again
        uses buffer, label
        changes rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15, asked, many
    callback on_clear(rdi button: *GtkButton, rsi data_: *u8)
        uses buffer
        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15
    callback on_quit(rdi group: *GtkAccelGroup, rsi object: *GObject, rdx key: u32, rcx held: u32, r8 data_: *u8)
        returns rax i32                # 1: the key is dealt with
        uses window
        changes rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15
    callback on_destroy(rdi w: *GtkWidget, rsi data_: *u8)
        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15

    start()

code
function count {
    regs  rcx c      : u8
          rdx inside : i64             # 1: in the middle of a word

    mov 0, n
    mov 0, inside
    loop {
        mov s[0], c
        if c = 0 { return }
        if c <= ' ' {
            mov 0, inside
        } else {
            if inside = 0 { inc n }
            mov 1, inside
        }
        add 1, s
    }
}

# ---- the callbacks ----------------------------------------------------

# GTK runs this one in the middle of its own work, so it only asks.
function on_changed {
    if asked = 1 { return }
    mov 1, asked
    call g_idle_add(on_idle, 0)
}

function on_idle {
    stack from : GtkTextIter
          upto : GtkTextIter
    regs  rsi a : *GtkTextIter
          rdx z : *GtkTextIter
          rbx t : *u8
          rax n : i64

    preserve rbx {
        mov 0, asked
        lea from, a
        lea upto, z
        call gtk_text_buffer_get_bounds(buffer, a, z)
        lea from, a
        lea upto, z
        mov gtk_text_buffer_get_text(buffer, a, z, 0), t
        mov count(t), n
        mov n, many
        call g_free(t)                 # GTK's memory, so GTK's way
        mov g_strdup_printf("%ld words", many), t
        call gtk_label_set_text(label, t)
        call g_free(t)
    }
    return 0
}

function on_clear {
    call gtk_text_buffer_set_text(buffer, "", 0)
}

function on_quit {
    call gtk_window_close(window as *GtkWindow)
    return 1
}

function on_destroy {
    call gtk_main_quit()
}

# ---- the window -------------------------------------------------------

function fill {
    regs  rbx whole : *GtkBox
          r12 w     : *GtkWidget

    preserve rbx, r12 {
        mov box, whole
        mov gtk_text_view_new(), w
        call gtk_box_pack_start(whole, w, 1, 1, 0)       # it gets the room
        mov gtk_text_view_get_buffer(w as *GtkTextView), buffer   # it goes with the text box
        call g_signal_connect_data(buffer as *u8, "changed", on_changed, 0, 0, 0)
        mov gtk_label_new("0 words"), w
        mov w as *GtkLabel, label
        call gtk_box_pack_start(whole, w, 0, 0, 6)
        mov gtk_button_new_with_label("Clear"), w
        call gtk_box_pack_start(whole, w, 0, 0, 0)
        call g_signal_connect_data(w as *u8, "clicked", on_clear, 0, 0, 0)
    }
}

function add_keys {
    regs  rbx group : *GtkAccelGroup
          rax c     : *GClosure

    preserve rbx {
        mov gtk_accel_group_new(), group
        mov g_cclosure_new(on_quit, 0, 0), c
        call gtk_accel_group_connect(group, GDK_KEY_q, GDK_CONTROL_MASK, GTK_ACCEL_VISIBLE, c)
        call gtk_window_add_accel_group(window as *GtkWindow, group)
        call g_object_unref(group as *u8)        # the window has its own hold on it
    }
}

function start {
    regs  rbx box : *GtkWidget
          rax ok  : i32

    mov gtk_init_check(0, 0), ok
    if ok = 0 {
        call eprint("words: there is no display to open a window on\n")
        call exit(1)
    }
    mov gtk_window_new(GTK_WINDOW_TOPLEVEL), window
    call gtk_window_set_title(window as *GtkWindow, "words")
    call gtk_window_set_default_size(window as *GtkWindow, 420, 260)
    call g_signal_connect_data(window as *u8, "destroy", on_destroy, 0, 0, 0)
    mov gtk_box_new(GTK_ORIENTATION_VERTICAL, 0), box
    call gtk_container_add(window as *GtkContainer, box)
    call fill(box as *GtkBox)
    call add_keys()
    call gtk_widget_show_all(window)
    call gtk_main()                    # until gtk_main_quit
    call print(many, " words\n")
    call exit(0)
}
```

What to notice:

- **`gtk_main` is the program's loop.** `start` makes the window and hands over; from then on GTK calls the callbacks, one at a time, until `gtk_main_quit`. Everything runs on one thread.
- **`gtk_init_check`, not `gtk_init`.** It gives 0 when there is no display, so the program can say so itself.
- **A new widget goes straight into a register the call keeps:** `mov gtk_text_view_new(), w` with `w` in `r12`. Left in `rax`, it is gone at the next call.
- **Every C call destroys** `rax`, `rcx`, `rdx`, `rsi`, `rdi`, `r8`-`r11` and all of `xmm0`-`xmm15`, so an address such as `a` is loaded again before each call that takes it. `jp10` refuses the line if you forget.

## 3. Signals and callbacks

A signal is GTK telling you something happened: "clicked", "changed", "destroy". C programs use `g_signal_connect`, which is a macro; call the function under it, with two more zeros. This is how mdedit connects each of its buttons:

```
                call g_signal_connect_data(item as *u8, "clicked", on_tool, which as *u8, 0, 0)
```

**Nothing checks a callback's arguments against its signal.** The name is only a text, so GTK's documentation says what the callback is given, and in what order. A misspelt name is a message on standard error, and no callback.

**What a callback answers** depends on the signal. For "delete-event", when someone closes the window, 0 lets it close and 1 keeps it open. For a function given to `g_idle_add` or `g_timeout_add`, 0 means not again, and 1 means again.

**The pointer after the callback is yours,** or 0. GTK hands it to the callback untouched. mdedit's buttons all have one callback, and that pointer is the button's number: `which as *u8` here, and `which: i64` in the callback's own declaration.

**Where C takes a callback you do not need,** give `0`: none. The first of the two zeros here is one, for a function that would free your pointer.

**A callback may run in the middle of your own call.** `gtk_text_buffer_insert` sends "changed" before it comes back, and `jp10` cannot see that. Two habits keep it safe:

- The callback only notes what happened and asks for the work with `g_idle_add`, as `on_changed` does. The work then runs from GTK's loop, never inside another function, and once for many changes.
- The variables a callback changes are private to one library, so no other function can rely on them.

**Lists.** A function that hands a callback to C lists all that the callback uses and changes, as if it called it. That is why `fill` lists `asked` and `many`, though it touches neither.

## 4. One widget, several types

C writes `GTK_CONTAINER(window)`. JP10 writes `window as *GtkContainer`: the same address, called something else. GTK's macro also checks, while the program runs, that the widget is one; `as` does not, but GTK's functions check what they are given and complain on standard error. So read standard error, and let a test fail on it.

| C | JP10 |
| --- | --- |
| `GTK_WINDOW(w)` and the other casts | `w as *GtkWindow` |
| `g_signal_connect(w, "x", f, p)` | `g_signal_connect_data(w as *u8, "x", f, p, 0, 0)` |
| `GTK_TYPE_LABEL` | `gtk_label_get_type()` |
| `event->keyval`, in a struct C keeps closed to JP10 | `gdk_event_get_keyval`, `gdk_event_get_state` |
| `PANGO_SCALE_X_LARGE` and other decimals | The number itself |

## 5. Memory

What GTK gave goes back through GTK, never through `heap_free`. Its documentation says who owns a result: "transfer full" means you give it back.

| From | Goes back with |
| --- | --- |
| `gtk_text_buffer_get_text`, a file chooser's file name, `g_strdup_printf` | `g_free` |
| A `GError` | `g_error_free` |
| An accelerator group, a pixbuf, a text buffer you made | `g_object_unref`, once the widget has its own hold on it |
| A Cairo surface, and the `cairo_t` that draws on it | `cairo_surface_destroy`, `cairo_destroy` |
| A dialog | `gtk_widget_destroy` |
| A widget inside another | Nothing: it goes with its window |

A place in the text, a `GtkTextIter`, is a struct in your own `stack` or `buffers`, so nothing gives it back. But every change to the text makes all of them stale. Keep numbers, and ask again: that is why this inserts at the end first, and then makes a new iterator from `f`:

```
        lea upto, a
        call gtk_text_buffer_insert(buffer, a, "**", 2)
        lea from, a
        call gtk_text_buffer_get_iter_at_offset(buffer, a, f)
        lea from, a
        call gtk_text_buffer_insert(buffer, a, "**", 2)
```

**Letters and bytes.** `GtkTextIter` counts letters, and the length you give with a text is in bytes. `é` is one letter and two bytes. To go from one to the other, count the bytes that are not `10xxxxxx`.

## 6. Styles, shortcuts, dialogs, drawing

**Styles** in a text box are tags: made once, then put on a stretch of text. The names and values end with a 0, and a decimal goes in the `...` as it is. This and the shortcut below are from `tests/gtk/gtkshow.j10`:

```
        mov gtk_text_buffer_create_tag(buffer, "bold", "weight", 700, 0), tag
        mov tag, bold
        mov gtk_text_buffer_create_tag(buffer, "large", "scale", 1.5, "weight", 700, 0), tag
```

Styling a whole text again at each key is too slow: 10,000 lines took GTK half a second. Style what changed.

**A shortcut** is a closure in an accelerator group, as in `words`. Its data can say which one it was:

```
        mov CTRL_B, what
        mov g_cclosure_new(on_key, what as *u8, 0), c
        call gtk_accel_group_connect(group, GDK_KEY_b, GDK_CONTROL_MASK, GTK_ACCEL_VISIBLE, c)
```

**A dialog** runs a loop of its own inside `gtk_dialog_run`, so callbacks go on running until it answers. Words that came from outside go in through `"%s"`, never as the format itself:

```
        mov gtk_message_dialog_new(window as *GtkWindow, GTK_DIALOG_MODAL, kind, GTK_BUTTONS_NONE, "%s", words), box
```

Escape, and the dialog's own close button, answer with a number below 0.

**Drawing** is Cairo's, on a surface that becomes a picture in a widget:

```
        call cairo_move_to(cr, 14.0, 12.0)
        call cairo_line_to(cr, 15.5, 8.5)
        call cairo_line_to(cr, 13.5, 5.0)
        call cairo_line_to(cr, 6.5, 5.0)
        call cairo_stroke(cr)
        call cairo_destroy(cr)
        mov gtk_image_new_from_surface(surface), image
        preserve rax { call cairo_surface_destroy(surface) }    # the image has its own hold on it
```

## 7. Testing

GTK has no driver that shows nothing, so the tests start an X display of their own (`Xvfb`) and type and click with `xdotool`. The program gets a home folder of its own and no session bus, so it reads and changes no settings of yours. `tests/gtk/words.sh` is the shortest example, and tests the program above.

- Start `Xvfb` with `-noreset`. Without it the display starts afresh when its last program leaves, and turns away one that comes just then.
- `tests/tools/gtksee.c` is loaded in front of GTK. At a signal it writes down what the window shows: the title, every widget's place and tooltip, the text and its styles. At the end it says what the program made and gave back.
- Put what you can in libraries that know no GTK, and test those with no window. Six of mdedit's twelve libraries are like that.

## 8. What is awkward

- **An `as` in most calls,** as a widget is wanted as several types: about 55 times in mdedit.
- **Long lists.** A function that connects a callback repeats everything the callback touches, and a callback that asks for another one does too. In mdedit four functions repeat all that `on_idle` changes, though they only ask for it.
- **An address is lost at every call,** so `lea from, a` is there again and again.
- **Nothing checks a signal's callback** (section 3).

## 9. mdedit

A markdown editor for people who do not remember markdown. The toolbar writes it, the text shows what it means as you type, and the preview beside it shows it without the marks. Scroll either one and the other goes along, level block by block, so both reach their start and their end together.

```text
jp10 build apps/mdedit/mdedit.j10
apps/mdedit/mdedit                    an empty text
apps/mdedit/mdedit notes.md           this file; it is made when saved, if it is not there
```

**The buttons** work on what is selected. With nothing selected they write an example, with the word to replace selected. Pressed again, a button for a mark takes it off. The tooltip shows what it writes:

| Button | Writes | Key |
| --- | --- | --- |
| Heading 1, 2, 3 | `# text`, `## text`, `### text` | |
| Bold | `**text**` | Ctrl+B |
| Italic | `*text*` | Ctrl+I |
| Code | `` `text` `` | |
| Link | `[text](address)` | Ctrl+K |
| Bullet list | `- text` | |
| Numbered list | `1. text` | |
| Quote | `> text` | |
| Code block | ` ``` ` on the line before and the line after | |
| Table | `\| Column 1 \| Column 2 \|`, and the lines under it | |
| Line across | `---` | |

New, open, save and save as are Ctrl+N, Ctrl+O, Ctrl+S and Ctrl+Shift+S; undo is Ctrl+Z, redo Ctrl+Y or Ctrl+Shift+Z, and Ctrl+Q ends. A `*` in the title says there are changes that are not saved, and mdedit asks before they are lost. It also asks before it writes over a file that another program changed.

**Saving never loses a file.** The text goes into a new file beside the old one, which then takes its place (`file_replace` in `files`). Only UTF-8 text up to 64 MB is opened; anything else is refused, and left as it is.

**The markdown it knows** is read as CommonMark says:

| Kind | Notes |
| --- | --- |
| Headings | `#` to `######` |
| Bold, italic | `**` or `__`, `*` or `_` |
| Code | In backticks; blocks between ` ``` ` or `~~~` lines |
| Lists | `-`, `*` or `+`; `1.` or `1)`; two deep, with paragraphs and blocks in them |
| Quotes | `>` |
| Links | `[text](address)`; the preview shows the address under the mouse |
| Line across | `---`, `***` or `___` |
| Tables | As on GitHub, with `:` for left, right and centre |
| Math | `$x^2$` in a line, `$$` around a block: shown as written, in a colour of its own. Nothing in it is markdown, and a `$` in backticks is no math |
| Backslash | Before a mark, it makes the mark plain |

Everything else stays the text it is: HTML, pictures, headings underlined with `===`, code by four spaces, links with a title or by reference, bare addresses, `&amp;`, two spaces or a backslash for a line's end, `~~`, task lists, and a third list level.

**Typing costs the same in any file:** about 1.3 ms of processor for a letter in 1 KB and in 1 MB, as only the blocks around the change are read again. One block is read whole, so a letter in a single list of 1 MB takes 23 ms, and a ` ``` ` with no end changes the look of all that follows it. Opening 1 MB takes 3 s, nearly all of it GTK's.

| File | What it does |
| --- | --- |
| `markdown.j10` | Reads markdown: the blocks, and what is in them |
| `mdlook.j10` | How each letter looks, in the text and in the preview |
| `mdlive.j10` | What a change changes |
| `mdtools.j10` | What each button writes |
| `mdundo.j10` | Undo and redo |
| `mdfile.j10` | The file: opened, checked, saved |
| `mdstyle.j10` | The styles, as GTK's tags |
| `mdicons.j10` | The icons, drawn with Cairo |
| `mdtext.j10`, `mdpreview.j10` | The text box, and the preview |
| `mdscroll.j10` | The two scroll together |
| `mdwindow.j10` | The window, its toolbar, keys and questions |
| `mdedit.j10`, `mdshow.j10` | The two programs |

The first six know no GTK. `mdshow FILE` prints what `markdown` found, and `mdshow --html FILE` the text as HTML; both need no window.

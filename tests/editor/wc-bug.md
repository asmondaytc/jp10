# Finding a bug in wc without leaving the editor

The bug: in `count`, the jump that skips the word count when already inside a
word was written `je` instead of `jne`:

```
            cmp 0, inside
            je {                       # already in a word: skip
                mov 1, inside
                add 1, words
            }
```

`tests/editor/debug.lua` follows these steps with the editor's own keys.

1. Open `wcbug.j10` (the copy with the bug). Press **Ctrl+Shift+F5** and give
   the arguments `< two.txt`. The file holds `one two` and a new line.
2. The output panel shows `1 0 8`: one line and eight bytes are right, but
   there are two words, not none.
3. Put the cursor on the line `cmp 0, inside` and press **F8**: a breakpoint.
4. Press **F9**. The program stops on that line, at the first letter. The
   register panel shows `c = 111` (the `o`) and, under the variables,
   `inside = 0`: not in a word yet, so this letter starts one.
5. Press **F10**. The program stops on the `je` line. The flags light row says
   `taken: je ...`: the jump is taken, so the block that counts the word is
   skipped.
6. Press **F10** again: it lands on `add 1, at`. The word was not counted,
   and `inside` is still 0. The jump is the wrong way round.
7. Press **Shift+F5** to stop. Change `je` to `jne` on that line, press **F8**
   on the `cmp 0, inside` line to remove the breakpoint, and press **F5**: the
   output is now `1 2 8`.

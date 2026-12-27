#!/bin/sh
# x11.sh - mdedit in a real window, on an X display of its own (stage 11).
#
#   sh tests/mdedit/x11.sh DIR KIND
#
# DIR holds mdedit, lookrun and toolrun, built already, and gtksee.so (from
# tests/tools/gtksee.c).  Types and clicks with xdotool, reads what the
# window shows through gtksee, and compares: the text with what those keys
# give, a button's work with what mdtools says, and every style in the text
# and in the preview with what mdlook says of the same text.  Nothing runs
# on the screen in use, as in tests/gtk/x11.sh.  Prints "pass WHAT", or
# "FAIL WHAT" and the details.
[ -n "$1" ] && [ -n "$2" ] || { echo "usage: sh tests/mdedit/x11.sh DIR KIND" >&2; exit 2; }
. "$(dirname "$0")/window.sh"

# ---- a file, typing, and every button ----

cp "$HERE/window.txt" "$W/files/notes.md"
cd "$W/files" || exit 1
cp notes.md "$W/want"
if ! open_editor notes.md; then
    fail "it opens a window" "$(cat "$W/out")" "$(tail -3 "$W/err")"
    exit 0
fi
shown "a file" "$W/want" && title "notes.md - mdedit"
ok "a file is shown as mdlook says, every style in the text and in the preview, and its name is the title"
if [ "$(grep -c '^widget GtkToolButton ' "$W/see")" = 19 ] && [ "$(grep '^widget GtkToolButton ' "$W/see" | cut -d' ' -f7- | grep -c .)" = 19 ]; then
    pass "a toolbar with 19 buttons, each with a tooltip"
else
    fail "a toolbar with 19 buttons, each with a tooltip" "$(grep '^widget GtkToolButton ' "$W/see")"
fi

# the preview's link: the mouse on it, and off it
see
set -- $(awk '/^widget GtkTextView / { n++ } n == 2 && /^link / { print $2, $3 }' "$W/see")
if [ $# = 2 ] && xdotool mousemove $(($1 - 3)) "$2" mousemove "$1" "$2" && await asks_now "http://a.b/_c"; then
    pass "a link in the preview shows its address when the mouse is on it"
else
    fail "a link in the preview shows its address" "at $*" "$(grep '^words ' "$W/see")"
fi
xdotool mousemove 5 690
await no_box

xdotool key ctrl+End
type_it '## New '
xdotool key eacute
type_it 't **bold** $a*b*c$'
xdotool key Return Return
type_it '- one `x`'
xdotool key Return
type_it '> q [l](u)'
xdotool key Return Return
type_it '| a | b |'
xdotool key Return
type_it '|---|:-:|'
xdotool key Return
type_it '| **c** | d |'
printf '## New \303\251t **bold** $a*b*c$\n\n- one `x`\n> q [l](u)\n\n| a | b |\n|---|:-:|\n| **c** | d |' >> "$W/want"
shown "typing" "$W/want" && title "*notes.md - mdedit"
ok "what is typed is styled as it comes, and shown in the preview, and the title has a * before it" || exit 0

# in the middle, where styles are all around: a mark goes and comes back
cp "$W/want" "$W/typed"
xdotool key ctrl+Home Delete
tail -c +2 "$W/typed" > "$W/want"
shown "a mark taken out" "$W/want" && {
    type_it '#'
    shown "a mark put back" "$W/typed"
}
ok "a heading's # taken out and put back changes how the line looks, there and back"

# each button on two places, against toolrun, and Ctrl+Z after it
wrong= seen=0 idle=0
chosen_now() { see && [ "$(sed -n '/^chars /{s/^chars [0-9]*, select //p;q;}' "$W/see")" = "$1" ]; }
all=$(iconv -f UTF-8 -t UTF-32LE "$W/typed" | wc -c)
all=$((all / 4))
for place in 1 2 3; do
    case $place in      # two words; nothing, in a table; and the lines of a list
        1) keys='ctrl+Home Down Down shift+ctrl+Right shift+ctrl+Right' chosen='16 24' ;;
        2) keys='ctrl+End' chosen="$all $all" ;;
        3) keys='ctrl+Home Down Down Down Down Down Down shift+Down shift+Down' chosen='122 134' ;;
    esac
    for tool in 0 1 2 3 4 5 6 7 8 9 10 11 12; do
        case $tool in
            0) tip='Heading 1' ;; 1) tip='Heading 2' ;; 2) tip='Heading 3' ;; 3) tip='Bold' ;;
            4) tip='Italic' ;; 5) tip='Code:' ;; 6) tip='Code block' ;; 7) tip='Bullet' ;;
            8) tip='Numbered' ;; 9) tip='Quote' ;; 10) tip='Link' ;; 11) tip='Line across' ;; 12) tip='Table' ;;
        esac
        xdotool key $keys
        if ! await chosen_now "$chosen"; then
            fail "the keys select $chosen" "$(grep -m1 '^chars ' "$W/see")"
            exit 0
        fi
        from=$(letters_to_bytes "$W/typed" ${chosen% *})
        upto=$(letters_to_bytes "$W/typed" ${chosen#* })
        size=$(wc -c < "$W/typed")
        { echo "$tool $from $upto $size"; cat "$W/typed"; echo; } > "$W/case"
        "$DIR/toolrun" "$W/case" > "$W/case.out" 2> /dev/null
        read -r status _ _ _ _ after < "$W/case.out"
        tail -n +2 "$W/case.out" | head -c "$after" > "$W/want"
        click "$tip" || wrong="$wrong no button $tip;"
        shown "the button '$tip'" "$W/want" || wrong="$wrong $tip;"
        seen=$((seen + 1))
        # After a table some buttons do nothing, and then there is no step to
        # take back; the next one would see a change.
        if cmp -s "$W/want" "$W/typed"; then
            idle=$((idle + 1))
        else
            xdotool key ctrl+z
            shown "Ctrl+Z after the button '$tip'" "$W/typed" || wrong="$wrong $tip, back;"
        fi
        [ -z "$wrong" ] || break 2      # the rest would only wait
    done
done
if [ -z "$wrong" ] && [ $seen = 39 ] && [ $idle = 9 ]; then
    pass "each of 13 buttons writes in 3 places what mdtools says ($idle times nothing, after the last | of a table), and one Ctrl+Z takes it back"
else
    fail "the buttons" "$wrong" "$seen tried, $idle did nothing"
    exit 0
fi

# ---- shortcuts, undo to the start, saving ----

many() { k=0; while [ $k -lt $2 ]; do printf '%s ' "$1"; k=$((k + 1)); done; }

xdotool key ctrl+Home Down Down ctrl+Right shift+ctrl+Right ctrl+k
see
cp "$W/typed" "$W/before"
xdotool key $(many ctrl+z 120)
shown "undone to the start" "$HERE/window.txt" && title "notes.md - mdedit" && {
    xdotool key $(many ctrl+shift+z 60) $(many ctrl+y 60)
    see
    xdotool key ctrl+z
    shown "done again, but for the link" "$W/typed" && title "*notes.md - mdedit"
}
ok "Ctrl+Z goes back to the file as it was, where the * goes, and Ctrl+Shift+Z and Ctrl+Y come all the way back"

xdotool key ctrl+a
type_it 'word'
printf 'word' > "$W/want"
shown "typed over everything" "$W/want" && {
    xdotool key ctrl+z
    shown "one step back" "$W/typed"
}
ok "typing over what is selected is one step to undo with its first letter"

xdotool key ctrl+a ctrl+b
xdotool key ctrl+z
xdotool key ctrl+End
type_it ' end'
{ cat "$W/typed"; printf ' end'; } > "$W/want"
chmod 640 notes.md
xdotool key ctrl+s
shown "saved" "$W/want" && await title "notes.md - mdedit" && cmp -s notes.md "$W/want" && [ "$(stat -c %a notes.md)" = 640 ]
ok "Ctrl+S saves the text to the byte, keeps the file's permissions, and the * goes" || fail "Ctrl+S" "$(cmp notes.md "$W/want" 2>&1)" "$(grep ^window "$W/see")"
xdotool key ctrl+s
type_it '!'
printf '!' >> "$W/want"
xdotool key ctrl+s
if await title "notes.md - mdedit" && await cmp -s notes.md "$W/want" && no_box; then
    pass "Ctrl+S again, and again after a letter, saves with no question"
else
    fail "Ctrl+S again and again" "$(grep '^window\|^words' "$W/see")"
fi

# ---- another program, another name, another file ----

printf 'theirs\n' > notes.md
type_it 'x'
printf x >> "$W/want"
xdotool key ctrl+s
if asks "Another program has changed this file" && xdotool key Escape && await no_box && [ "$(cat notes.md)" = theirs ] \
   && xdotool key ctrl+s && asks "Another program has changed this file" && answer "Save anyway" && await no_box \
   && await cmp -s notes.md "$W/want" && await title "notes.md - mdedit"; then
    pass "a file another program has changed is saved over only when asked: Escape leaves it"
else
    fail "a file another program has changed" "$(head -3 notes.md)" "$(grep '^window\|^words' "$W/see")"
fi

xdotool key ctrl+shift+s
if asks "Cancel" && xdotool key ctrl+a && type_it 'second.md' && xdotool key Return && await no_box \
   && await cmp -s second.md "$W/want" && await title "second.md - mdedit"; then
    pass "Ctrl+Shift+S saves under another name, which is the document's from then on"
else
    fail "saving under another name" "$(ls)" "$(grep '^window\|^words' "$W/see")"
fi

printf 'bad \377 bytes\n' > bad.md
printf 'line\r\nend' > crlf.md
xdotool key ctrl+o
if asks "Cancel" && type_it "$W/files/bad.md" && xdotool key Return && asks "This file cannot be opened" \
   && answer "Close" && await no_box && shown "the old text" "$W/want" && title "second.md - mdedit"; then
    pass "a file that is not UTF-8 is refused in a box, and the document stays"
else
    fail "a file that is not UTF-8" "$(grep '^window\|^words' "$W/see")"
fi
xdotool key ctrl+o
if asks "Cancel" && type_it "$W/files/crlf.md" && xdotool key Return && await title "crlf.md - mdedit" && await no_box \
   && xdotool key ctrl+End && type_it '.' && xdotool key ctrl+s && printf 'line\r\nend.' > "$W/want" && await cmp -s crlf.md "$W/want"; then
    pass "another file is opened with Ctrl+O, and its line ends are saved as they were"
else
    fail "another file" "$(od -c crlf.md | head -3)" "$(grep '^window\|^words' "$W/see")"
fi

# ---- unsaved work ----

type_it 'lost?'
xdotool key ctrl+n
if asks "Save the changes first?" && xdotool key Escape && await no_box && title "*crlf.md - mdedit" \
   && xdotool key ctrl+n && asks "Save the changes first?" && answer "Do not save" && await title "Untitled - mdedit" \
   && await no_box && : > "$W/want" && shown "a new text" "$W/want" && [ "$(tail -c 4 crlf.md)" = end. ]; then
    pass "Ctrl+N asks before unsaved work is lost: Escape keeps it, and Do not save leaves the file as it was"
else
    fail "unsaved work and Ctrl+N" "$(grep '^window\|^words' "$W/see")"
fi
type_it 'kept'
xdotool key ctrl+q
if asks "Save the changes first?" && answer "Save" && asks "Cancel" && xdotool key ctrl+a && type_it 'kept.md' && xdotool key Return \
   && await test -f kept.md; then
    ended "closing asks too, and saves under a name first; then it ends with status 0, no complaint from GTK, and everything GTK gave is handed back"
    [ "$(cat kept.md)" = kept ] || fail "what was saved when it closed" "$(cat kept.md)"
else
    fail "closing with unsaved work" "$(grep '^window\|^words' "$W/see")"
    kill $editor 2> /dev/null
fi

# ---- a long text: the preview goes where the cursor is ----

k=0
while [ $k -lt 300 ]; do k=$((k + 1)); printf '## Part %d\n\nSome words.\n\n' $k; done > long.md
down() { see && awk -v N="$1" '/^widget GtkTextView / { n++ } n == 2 && /^scroll / { exit !(N == "end" ? $2 + $3 >= $4 - 60 : $2 <= 12) }' "$W/see"; }
if open_editor long.md && shown "a long text" long.md && await down 0 && xdotool key ctrl+End && await down end \
   && xdotool key ctrl+Home && await down 0; then
    pass "the preview shows the part of a long text the cursor is in: at its end, and at its start"
else
    fail "the preview goes where the cursor is" "$(grep '^scroll ' "$W/see")"
fi
xdotool key ctrl+q
# (nothing was typed, so it never had to ask GTK for the text)
ended "with nothing changed it closes without a question" text

# ---- the two scroll together ----

# Every code block has two lines less in the preview, and all of them stand
# before the link.  So where the link is on each side says whether the two are
# level, or only as far down in proportion.
{
    k=0
    while [ $k -lt 60 ]; do k=$((k + 1)); printf 'Part %d\n\n```\ncode\n```\n\n' $k; done
    printf 'Here is [the link](http://x/y).\n\n'
    while [ $k -lt 200 ]; do k=$((k + 1)); printf 'Part %d\n\n' $k; done
} > level.md
# sides: of the text and then of the preview, how far down it is (0 top, 2 end,
# or 1; the cursor leaves the margin of 12 dots out, and there is some
# rounding) and how far below the top of the box the link is
sides() {
    see && awk '/^widget GtkTextView / { y = $4 }
        /^scroll / { printf "%d ", ($2 <= 14 ? 0 : ($2 + $3 >= $4 - 14 ? 2 : 1)) }
        /^link / { printf "%d ", $3 - y }' "$W/see"
}
at_ends() { [ "$(sides | cut -d' ' -f1,3)" = "$1 $1" ]; }
# level SIDE: turned there, the wheel brings the link to the middle of SIDE (2:
# the text, 4: the preview), and it is as high on the other one
level() {
    turns=0
    while y=$(sides | cut -d' ' -f$1); [ "$y" -gt 330 ] || [ "$y" -lt 230 ]; do
        turns=$((turns + 1))
        [ $turns -lt 120 ] || return 1
        way=5; [ "$y" -gt 330 ] || way=4
        many=1; [ "$y" -lt 1200 ] && [ "$y" -gt -600 ] || many=8
        xdotool click --repeat $many --delay 5 $way
    done
    await even
}
even() { set -- $(sides); [ $1$3 = 11 ] && [ $(($2 - $4)) -le 60 ] && [ $(($4 - $2)) -le 60 ]; }
turn() { xdotool click --repeat $2 --delay 2 $1; }
if open_editor level.md && shown "a text to scroll" level.md && await at_ends 0; then
    xdotool mousemove 250 400
    level 2 && turn 5 300 && await at_ends 2 && turn 4 300 && await at_ends 0
    ok "the wheel over the text takes the preview along: level at a link, and to both ends" \
        || fail "the wheel over the text takes the preview along" "$(sides)"
    xdotool mousemove 750 400
    level 4 && turn 5 300 && await at_ends 2 && turn 4 300 && await at_ends 0
    ok "the wheel over the preview takes the text along, in the same way" \
        || fail "the wheel over the preview takes the text along" "$(sides)"
    # Empty lines high up in the window: the preview does not get them, so one
    # of the two has to move, and it is not the one that is written in.
    turn 5 60
    text_at() { see && sed -n 's/^scroll \([0-9]*\) .*/\1/p' "$W/see" | head -1; }
    sleep 0.3
    stood=$(text_at)
    y=$(awk '/^widget GtkTextView / { print $4; exit }' "$W/see")
    xdotool mousemove 250 $((y + 60)) click 1 key End Return Return Return Return Return
    sleep 0.5
    now=$(text_at)
    [ "$stood" -gt 1000 ] && [ "$now" = "$stood" ]
    ok "the text stays where it is while something is typed in it" || fail "the text stays while it is typed in" "$stood, then $now"
    xdotool mousemove 750 400
    # the preview led last; what is typed leads again, and nothing pulls it back
    turn 5 40
    xdotool key ctrl+End Return Return
    type_it 'the last line'
    await at_ends 2 && sleep 0.3 && at_ends 2
    ok "typing leads, though the preview was scrolled last" || fail "typing leads" "$(sides)"
else
    fail "a text to scroll" "$(sides)"
fi
xdotool key ctrl+q
asks "Save the changes first?" && answer "Do not save"
ended "scrolled, it closes, and gives everything back" text

# All of the text is in the window, and not all of the preview, which has a
# line between two headings: it goes where the cursor is.
k=0
while [ $k -lt 20 ]; do k=$((k + 1)); printf '## Part %d\n' $k; done > short.md
open_editor short.md && shown "a text that is shorter than its preview" short.md && await down 0 && xdotool key ctrl+End && await down end \
    && xdotool key ctrl+Home && await down 0
ok "the preview shows what the cursor is in, though the text does not have to scroll" \
    || fail "the preview shows what the cursor is in" "$(grep '^scroll ' "$W/see")"
xdotool key ctrl+q
ended "and that one closes too" text

# ---- a file that is not there yet, and nothing to do ----

if open_editor new.md && : > "$W/want" && shown "an empty text" "$W/want" && title "new.md - mdedit" && [ ! -e new.md ]; then
    ticks() { sed 's/.*) //' "/proc/$editor/stat" | cut -d' ' -f12,13 | tr ' ' '+'; }
    sleep 0.5
    before=$(($(ticks)))
    sleep 2
    used=$(($(ticks) - before))
    if [ $used -le 10 ]; then
        pass "with nothing to do it takes no more than 5 % of a processor"
    else
        fail "with nothing to do it takes no time" "$used ticks of 10 ms in 2 s"
    fi
    type_it 'hello'
    xdotool key ctrl+s
    await test -f new.md && title "new.md - mdedit" && [ "$(cat new.md)" = hello ]
    ok "a name that is no file yet is made by the first save" || fail "a new file" "$(ls)"
    xdotool key ctrl+q
    ended "saved, it closes without a question"
else
    fail "a file that is not there yet" "$(cat "$W/err")" "$(grep '^window' "$W/see")"
fi

# ---- the clipboard: two editors, and the first one ends ----

printf 'mine' > one.md
printf 'theirs' > two.md
if open_editor one.md && xdotool key ctrl+a ctrl+c; then
    "$DIR/mdedit" two.md > "$W/two.out" 2>&1 &
    second=$!
    trap 'kill $xvfb $editor $second 2> /dev/null' EXIT
    await sh -c "xdotool search --onlyvisible --name '^two.md - mdedit\$' | grep ."
    other=$(xdotool search --onlyvisible --name '^two.md - mdedit$' | head -1)
    xdotool windowfocus --sync "$other" key ctrl+a ctrl+c
    sleep 0.3                           # (nothing on the screen says it is done)
    xdotool windowfocus --sync "$main" key ctrl+q
    ended "it ends with everything given back when another program has copied since" text
    xdotool windowfocus --sync "$other" key ctrl+End ctrl+v ctrl+s
    printf 'theirstheirs' > "$W/want"
    await cmp -s two.md "$W/want"
    ok "what another program has copied is still there when the editor has ended" || fail "the other program's clipboard" "$(cat two.md)" "$(cat "$W/two.out")"
    kill $second 2> /dev/null
    wait $second 2> /dev/null
else
    fail "a file to copy from" "$(cat "$W/err")"
fi
if open_editor one.md; then
    xdotool key ctrl+a ctrl+c
    sleep 0.3
    xdotool key ctrl+q
    ended "what was copied in it is given back at the end" text
else
    fail "the file to copy from, again" "$(cat "$W/err")"
fi

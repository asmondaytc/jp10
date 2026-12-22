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
DIR=$(cd "$1" && pwd)
KIND=$2
HERE=$(cd "$(dirname "$0")" && pwd)
W="$DIR/x11"
rm -rf "$W"
mkdir -p "$W/home" "$W/run" "$W/files"
chmod 700 "$W/run"

pass() { echo "pass mdedit: $1 ($KIND build)"; }
fail() {
    echo "FAIL mdedit: $1 ($KIND build)"
    shift
    printf '%s\n' "$@" | sed 's/^/      /'
    [ "$JP10_BROKEN" != 1 ] || exit 0   # a broken copy: that is enough
}

# -noreset: Xvfb starts afresh when its last client leaves, and one that comes
# just then, such as mdedit while xdotool looks for its window, is refused.
Xvfb -noreset -displayfd 3 -screen 0 1000x700x24 -nolisten tcp 3> "$W/display" > "$W/xvfb.log" 2>&1 &
xvfb=$!
editor=
trap 'kill $xvfb $editor 2> /dev/null' EXIT
trap 'exit 1' HUP INT TERM
TRIES=200                               # of 0.05 s
[ "$JP10_BROKEN" = 1 ] && TRIES=40
await() {
    waited=0
    until "$@" > /dev/null 2>&1; do
        waited=$((waited + 1))
        [ $waited -lt $TRIES ] || return 1
        sleep 0.05
    done
}
await test -s "$W/display"
number=$(cat "$W/display")
case "$number" in
    ''|*[!0-9]*)
        fail "Xvfb starts a display of its own" "$(tail -3 "$W/xvfb.log")"
        exit 0 ;;
esac
unset WAYLAND_DISPLAY XDG_SESSION_TYPE GTK_THEME GTK_MODULES
export DISPLAY=":$number" GDK_BACKEND=x11 HOME="$W/home" XDG_CONFIG_HOME="$W/home/.config" \
    XDG_DATA_HOME="$W/home/.local/share" XDG_CACHE_HOME="$W/home/.cache" XDG_RUNTIME_DIR="$W/run" \
    DBUS_SESSION_BUS_ADDRESS=disabled: NO_AT_BRIDGE=1 GSETTINGS_BACKEND=memory GTK_IM_MODULE=gtk-im-context-simple
# The file dialog loads GVfs, which looks for the session bus and complains
# that there is none; GLib's own files need no bus.  So standard error has to
# stay empty, and all of it is checked.
export GIO_USE_VFS=local

# ---- the window ----

# see: what is shown now, in $W/see; the text box's part and the preview's in
# $W/text.see and $W/preview.see, their styles in order
see() {
    rm -f "$W/see"
    kill -USR1 $editor 2> /dev/null || return 1
    looked=0
    until [ -f "$W/see" ]; do
        looked=$((looked + 1))
        [ $looked -lt 100 ] || return 1
        sleep 0.02
    done
    awk -v T="$W/text.raw" -v P="$W/preview.raw" '
        BEGIN { printf "" > T; printf "" > P }
        /^widget GtkTextView / { n++ }
        /^style |^line / { print > (n == 1 ? T : P) }' "$W/see"
    in_order "$W/text.raw" > "$W/text.see"
    in_order "$W/preview.raw" > "$W/preview.see"
}
# letters_to_bytes FILE N: where letter N of the file starts
letters_to_bytes() { iconv -f UTF-8 -t UTF-32LE "$1" | head -c $(($2 * 4)) | iconv -f UTF-32LE -t UTF-8 | wc -c; }
in_order() { grep -a '^style ' "$1" | LC_ALL=C sort; grep -a '^line ' "$1"; }
title() { see && [ "$(sed -n 's/^window \(.* - mdedit\)$/\1/p' "$W/see")" = "$1" ]; }

# shown WHAT FILE: the text box holds FILE to the byte, and it and the
# preview look as mdlook says
shown_now() {
    see && cmp -s "$W/text.see" "$W/text.want" && cmp -s "$W/preview.see" "$W/preview.want"
}
shown() {
    if ! "$DIR/lookrun" --seen "$2" > "$W/look" 2> "$W/look.err"; then
        fail "$1" "lookrun: $(cat "$W/look.err")"
        return 1
    fi
    sed -n '/^preview$/,$p' "$W/look" > "$W/look.2"
    sed '/^preview$/,$d' "$W/look" > "$W/look.1"
    in_order "$W/look.1" > "$W/text.want"
    in_order "$W/look.2" > "$W/preview.want"
    tries=0
    until shown_now; do
        tries=$((tries + 1))
        if [ $tries -ge $((TRIES / 10)) ]; then
            fail "$1" "$(diff "$W/text.want" "$W/text.see" | head -5)" "preview:" \
                "$(diff "$W/preview.want" "$W/preview.see" | head -5)"
            return 1
        fi
        sleep 0.05
    done
    return 0
}
ok() { [ $? = 0 ] && pass "$1"; }

# click TEXT: on the button of the toolbar whose tooltip begins with TEXT;
# answer TEXT: on the button of a box that says TEXT
click() { press "$1" tip; }
answer() { press "$1" words; }
press() {
    see
    set -- $(awk -v T="$1" -v HOW=$2 '
        /^widget Gtk(Tool)?Button / {
            x = $3; y = $4; w = $5; h = $6
            tip = $0; sub(/^widget [^ ]* [^ ]* [^ ]* [^ ]* [^ ]* /, "", tip)
            if (HOW == "tip" && index(tip, T) == 1) { print x + int(w / 2), y + int(h / 2); exit }
        }
        /^words / { if (HOW == "words" && substr($0, 7) == T && w > 0) { print x + int(w / 2), y + int(h / 2); exit } }' "$W/see")
    [ $# = 2 ] || return 1
    xdotool mousemove "$1" "$2" click 1
}
# asks TEXT: is there a box with these words?  Then it has the keys, as a
# window manager would give them.
asks_now() { see && grep -aq "^words $1" "$W/see"; }
asks() {
    await asks_now "$1" || return 1
    for id in $(xdotool search --onlyvisible --class mdedit); do
        [ "$id" = "$main" ] || xdotool windowfocus --sync "$id"
    done
}
answered() { [ "$(grep -c '^window ' "$W/see")" = 1 ]; }
no_box() { see && answered && xdotool windowfocus "$main"; }

open_editor() {     # FILE...
    rm -f "$W/see" "$W/see.count"
    GTKSEE="$W/see" LD_PRELOAD="$DIR/gtksee.so" "$DIR/mdedit" "$@" > "$W/out" 2> "$W/err" &
    editor=$!
    await sh -c "xdotool search --onlyvisible --name ' - mdedit\$' | grep ." || return 1
    main=$(xdotool search --onlyvisible --name ' - mdedit$' | head -1)
    xdotool windowfocus --sync "$main"
    await see
}
# ended WHAT: by itself, with status 0, GTK had no complaint, and everything
# was given back
ended() {
    if await sh -c "! kill -0 $editor 2> /dev/null"; then
        wait $editor
        status=$?
    else
        kill $editor
        status="still running"
    fi
    editor=
    uneven=$(awk '$2 != $3 || ($2 == 0 && $1 != "name")' "$W/see.count" 2>&1)
    if [ "$status" = 0 ] && [ ! -s "$W/err" ] && [ ! -s "$W/out" ] && [ -z "$uneven" ] && [ -s "$W/see.count" ]; then
        pass "$1"
    else
        fail "$1" "status $status" "$(tail -5 "$W/err")" "made and given back: $(tr '\n' ';' < "$W/see.count")"
    fi
}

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

type_it() { printf %s "$1" | xdotool type --delay 4 --file -; }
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
down() { see && awk -v N="$1" '/^widget GtkTextView / { n++ } n == 2 && /^scroll / { exit !(N == "end" ? $2 + $3 >= $4 - 60 : $2 <= 5) }' "$W/see"; }
if open_editor long.md && shown "a long text" long.md && await down 0 && xdotool key ctrl+End && await down end \
   && xdotool key ctrl+Home && await down 0; then
    pass "the preview shows the part of a long text the cursor is in: at its end, and at its start"
else
    fail "the preview goes where the cursor is" "$(grep '^scroll ' "$W/see")"
fi
xdotool key ctrl+q
ended "with nothing changed it closes without a question"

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

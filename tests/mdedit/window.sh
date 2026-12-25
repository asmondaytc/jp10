# window.sh - what tests/mdedit/x11.sh and actions.sh both need: an X display
# of their own, and a mdedit in it, to look at, type to and click on.  They
# read it in with ".", with the arguments DIR and KIND.
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
DIR=$(cd "$1" && pwd)
KIND=$2
HERE=$(cd "$(dirname "$0")" && pwd)
W="$DIR/${WORK:-x11}"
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

. "$(dirname "$0")/../gone.sh"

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
# (20 seconds, for a broken copy too: a late Xvfb is no fault of the program's)
waited=0
until [ -s "$W/display" ] || [ $waited -ge 400 ] || ! kill -0 $xvfb 2> /dev/null; do waited=$((waited + 1)); sleep 0.05; done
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

# xdotool lends a key to a letter the layout has not, and takes it back at once:
# a program that looks the key up a little later, on a busy computer, finds
# nothing on it.  So é has a key of its own, before the program starts.
if ! xmodmap -e 'keycode 97 = eacute' 2> "$W/xmodmap"; then
    fail "a key for é" "$(head -3 "$W/xmodmap")"
    exit 0
fi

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

type_it() { printf %s "$1" | xdotool type --delay 4 --file -; }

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
# ended WHAT [KIND]: by itself, with status 0, GTK had no complaint, and
# everything was given back; of KIND there may have been none
ended() {
    if gone $editor; then
        wait $editor
        status=$?
    else
        kill $editor
        status="still running"
    fi
    editor=
    uneven=$(awk -v NONE="$2" '$2 != $3 || ($2 == 0 && $1 != "name" && $1 != NONE)' "$W/see.count" 2>&1)
    if [ "$status" = 0 ] && [ ! -s "$W/err" ] && [ ! -s "$W/out" ] && [ -z "$uneven" ] && [ -s "$W/see.count" ]; then
        pass "$1"
    else
        fail "$1" "status $status" "$(tail -5 "$W/err")" "made and given back: $(tr '\n' ';' < "$W/see.count")"
    fi
}

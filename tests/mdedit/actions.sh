#!/bin/sh
# actions.sh - lists of actions, done to mdedit in a window and to a model
# (stage 11, part 5).
#
#   sh tests/mdedit/actions.sh DIR KIND lists SEED COUNT ACTIONS
#   sh tests/mdedit/actions.sh DIR KIND costs
#
# DIR as for x11.sh, and mdshow and mdlooks in it.  lists: the ones made by
# hand, tests/mdedit/actions/*.txt, then COUNT random ones of ACTIONS actions
# from the seed on.  tests/tools/mdacts does each, and says what is compared.
# Then the editor is closed, and the file opened afresh has to look the same:
# that finds a style that was left behind.  costs: the processor's time while
# someone types in a long file, and the memory after one file and after 20.
[ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ] || { echo "usage: sh tests/mdedit/actions.sh DIR KIND lists SEED COUNT ACTIONS, or: DIR KIND costs" >&2; exit 2; }
WORK=$3
. "$(dirname "$0")/window.sh"
TOOLS=$(cd "$HERE/../tools" && pwd)
cd "$W/files" || exit 1

# one LIST FILE WHAT
one() {
    if ! open_editor "$2"; then
        fail "$3" "no window" "$(tail -3 "$W/err")"
        return 1
    fi
    if ! timeout 100 "$TOOLS/mdacts" play "$1" "$2" "$DIR" "$W/see" $editor > "$W/said" 2>&1; then
        fail "$3" "$(tail -40 "$W/said")" "the list is $1"
        kill $editor 2> /dev/null
        wait $editor 2> /dev/null
        editor=
        return 1
    fi
    if ! grep -q '^[1-9][0-9]* actions, 0 wrong$' "$W/said"; then
        fail "$3" "mdacts did not say how many it did"
        kill $editor 2> /dev/null
        return 1
    fi
    cp "$2" "$W/last"
    xdotool key ctrl+s ctrl+q
    ended "$3" > "$W/ended"
    if ! grep -q '^pass ' "$W/ended"; then
        cat "$W/ended"
        return 1
    fi
    if ! open_editor "$2" || ! shown "$3, opened afresh" "$W/last"; then
        kill $editor 2> /dev/null
        return 1
    fi
    xdotool key ctrl+q
    ended "$3, opened afresh" text > "$W/ended"
    grep -q '^pass ' "$W/ended" || { cat "$W/ended"; return 1; }
    actions=$((actions + $(sed -n 's/ actions, 0 wrong$//p' "$W/said")))
}
ticks() { echo $(($(sed 's/.*) //' "/proc/$editor/stat" | cut -d' ' -f12,13 | tr ' ' '+'))); }
QUIET_TURNS=300     # (about 95 s: a right editor needs up to 44 looks for a megabyte, and "never-quiet" in tests/sabotage.sh takes 5 minutes)
quiet() {           # until it has nothing to do any more
    was=-1
    turns=0
    until now=$(ticks); [ "$now" = "$was" ]; do
        turns=$((turns + 1))
        if [ $turns -gt $QUIET_TURNS ]; then
            fail "it rests when it has nothing to do" "it still uses the processor after $QUIET_TURNS looks, 0.3 seconds apart"
            exit 0
        fi
        was=$now
        sleep 0.3
    done
}

case $WORK in
lists)
    actions=0 n=0
    for list in "$HERE"/actions/*.txt; do
        name=$(basename "$list" .txt)
        sed -n '/^file$/,/^actions$/{/^file$/d;/^actions$/d;p}' "$list" > "$name.md"
        sed '1,/^actions$/d' "$list" > "$name.list"
        one "$W/files/$name.list" "$name.md" "the actions by hand '$name'" || exit 0
        n=$((n + 1))
    done
    pass "$n lists of actions made by hand, $actions actions: after each one the text, the cursor, every style and the preview are the model's; so is the file, and it looks the same opened afresh"
    [ "$5" -gt 0 ] || exit 0
    actions=0 n=0
    while [ $n -lt "$5" ]; do
        seed=$(($4 + n))
        "$TOOLS/mdacts" make $seed "$6" > "random$seed.list"
        [ -s "random$seed.list" ] || { fail "mdacts makes a list"; exit 0; }
        [ $((n % 3)) = 0 ] && cp "$HERE/window.txt" "random$seed.md" || : > "random$seed.md"
        one "$W/files/random$seed.list" "random$seed.md" "random actions, seed $seed" || exit 0
        n=$((n + 1))
    done
    pass "$n random lists of actions, $actions actions, and the same holds after each one"
    ;;
costs)
    # A letter in a megabyte.  It takes about 1.3 ms; 31 ms when all of the
    # text was read again.  The limit is wide: other tests run beside this one.
    k=0
    while [ $k -lt 1000 ]; do k=$((k + 1)); printf '## Part %d\n\nSome *words*, `code`, [a](b).\n\n- one\n- two\n\n' $k; done > part
    k=0
    while [ $k -lt 16 ]; do k=$((k + 1)); cat part; done > long.md
    if ! open_editor long.md; then
        fail "a long file opens" "$(tail -3 "$W/err")"
        exit 0
    fi
    xdotool key ctrl+Home Down Down
    quiet
    before=$(ticks)
    printf 'some more words typed here, one after another, sixty of them' | xdotool type --delay 40 --file -
    quiet
    used=$(($(ticks) - before))
    see
    size=$(wc -c < long.md)
    if [ $used -le 60 ] && grep -aq 'sixty of them' "$W/text.see"; then
        pass "a letter typed in a file of $size bytes takes less than 10 ms of a processor"
    else
        fail "a letter typed in a file of $size bytes takes less than 10 ms of a processor" "60 letters took $used ticks of 10 ms"
    fi
    xdotool key ctrl+z ctrl+z
    kill $editor
    wait $editor 2> /dev/null
    editor=

    # 20 files one after another, and the memory of one
    k=0
    while [ $k -lt 4 ]; do k=$((k + 1)); cat part; done > a.md
    { cat a.md; echo end; } > b.md
    open_editor a.md
    memory() { awk '/^RssAnon/ { print $2 }' "/proc/$editor/status"; }
    k=1
    while [ $k -lt 20 ]; do
        k=$((k + 1))
        [ $((k % 2)) = 0 ] && next=b.md || next=a.md
        xdotool key ctrl+o
        asks "Cancel" && type_it "$W/files/$next" && xdotool key Return && await title "$next - mdedit" && await no_box || {
            fail "file number $k opens" "$(grep '^window\|^words' "$W/see")"
            exit 0
        }
        quiet
        [ $k != 2 ] || first=$(memory)  # (after the first file dialog, which stays in memory)
    done
    last=$(memory)
    echo "$first $last" > "$W/memory"
    if [ $((last - first)) -le 10000 ]; then
        pass "20 files of $(wc -c < a.md) bytes, opened one after another, take no more memory than a few"
    else
        fail "20 files opened one after another" "$first kB after the second, $last kB after the last"
    fi
    xdotool key ctrl+q
    ended "it ends after them with everything given back"
    ;;
esac

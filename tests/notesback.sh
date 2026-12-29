#!/bin/sh
# What jp10 notes once found in jpterm, mdedit, lightwall and walltext, put back
# into a copy of them: docs/papers/notes.md names these lines, and they are gone
# from the programs since.
#
#   sh tests/notesback.sh FOLDER
#
# FOLDER, a new one, gets apps/jpterm, apps/mdedit and games/lightwall, and for
# each of the four programs FOLDER/PROGRAM.want: the notes there must be when
# jp10 notes is run in FOLDER, sorted, but for "library function unreached".
[ -n "$1" ] || { echo "usage: sh tests/notesback.sh FOLDER" >&2; exit 2; }
export SHELL=/bin/sh LC_ALL=C
[ ! -e "$1" ] || { echo "$1 is there already"; exit 1; }
mkdir -p "$1/apps" "$1/games" && cp -r apps/jpterm apps/mdedit "$1/apps/" && cp -r games/lightwall "$1/games/" || exit 1
cd "$1" || exit 1

# change FILE FROM TO: the one line FROM becomes TO, which may be two lines.
change() {
    [ "$(grep -cxF -e "$2" "$1")" = 1 ] || { echo "$1 has not one line \"$2\""; exit 1; }
    from=$2 to=$3 awk '$0 == ENVIRON["from"] { print ENVIRON["to"]; next } { print }' "$1" > back.new && mv back.new "$1"
}
# listed PROGRAM FILE KIND NAME LINE: the note on the one line that is LINE.
listed() {
    at=$(grep -nxF -e "$5" "$2" | cut -d: -f1)
    case $at in ''|*[!0-9]*) echo "$2 has not one line \"$5\""; exit 1 ;; esac
    echo "$2:$at: $3: $4" >> "$1.want"
}

while read -r programs file names; do
    last="library $(basename "$file" .j10)"
    for name in $names; do
        change "$file" "$last" "$last
use $name"
        last="use $name"
    done
    for program in $(echo "$programs" | tr , ' '); do
        for name in $names; do listed "$program" "$file" "library unneeded" "$name" "use $name"; done
    done
done <<'END' || exit 1
jpterm apps/jpterm/xconn.j10 print strbuf
jpterm apps/jpterm/xwin.j10 print heap files strbuf jpcaps
jpterm apps/jpterm/jpselect.j10 print files strbuf strings xsyms jpcaps jpwide
jpterm apps/jpterm/xclip.j10 print files strbuf strings jpglyphs jpfont xsyms jpcaps xkeys
mdedit apps/mdedit/mdfile.j10 strings
mdedit apps/mdedit/mdlive.j10 strbuf
mdedit apps/mdedit/mdtext.j10 strbuf sort
mdedit apps/mdedit/mdwindow.j10 strings strbuf sort files markdown mdundo mdlook
lightwall,walltext games/lightwall/wallsay.j10 strings heap files strbuf
lightwall games/lightwall/walldraw.j10 print strings heap files strbuf walldrone
lightwall games/lightwall/wallsound.j10 wallgrid walldrone
END

# Two variables that are written and never read ...
f=apps/jpterm/xkeys.j10
change $f "data    mod_alt    : u32 = 8           # until keys_mods says so" "data    first_code : i32 = 0
        mod_alt    : u32 = 8           # until keys_mods says so"
change $f "        changes rax, rcx, rdx, rsi, rdi, r8-r11, syms" "        changes rax, rcx, rdx, rsi, rdi, r8-r11, first_code, syms"
change $f "    mov first, kc" "    mov first, first_code
    mov first, kc"
listed jpterm $f "data never read" first_code "data    first_code : i32 = 0"
f=apps/mdedit/mdwindow.j10
change $f "data    window : *GtkWidget = 0" "data    window : *GtkWidget = 0
        closed : i32 = 0"
change $f "        changes rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15, window" "        changes rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15, window, closed"
change $f "    callback on_destroy(rdi w: *GtkWidget, rsi data_: *u8)" "    callback on_destroy(rdi w: *GtkWidget, rsi data_: *u8)
        changes closed"
change $f "    call gtk_main_quit()" "    mov 1, closed
    call gtk_main_quit()"
listed mdedit $f "data never read" closed "        closed : i32 = 0"
# ... and two names in regs that nothing uses.
f=apps/jpterm/jpscreen.j10
change $f "          r13 was  : u32" "          r13 was  : u32
          rdi m    : u32"
listed jpterm $f "name never used" m "          rdi m    : u32"
f=apps/mdedit/mdstyle.j10
change $f "          rdx margin : i32" "          rdx margin : i32
          rdx weight : i32"
listed mdedit $f "name never used" weight "          rdx weight : i32"

for program in jpterm mdedit lightwall walltext; do sort -o $program.want $program.want; done

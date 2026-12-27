#!/bin/sh
# x11.sh - jpterm's window library on an X display of its own (stage 12).
#
#   sh tests/jpterm/x11.sh DIR KIND PART
#
# DIR holds xdemo and keydrive, built already, and xside, xfake and
# fontpaint (tests/tools).  PART is one of
#   look    what the window shows, and what happens to it
#   keys    every key, against Xlib and xterm
#   allowed no display, no server, and the cookies
#   wrong   servers that say something wrong
#   gone    servers that go away
# Each starts an Xvfb on a display no one else uses, with a home folder of
# its own; nothing runs on the screen in use.  Prints "pass WHAT", or
# "FAIL WHAT" and the details.
[ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ] || { echo "usage: sh tests/jpterm/x11.sh DIR KIND PART" >&2; exit 2; }
WHO=xwin
T=$(cd "$(dirname "$0")" && pwd)
. "$T/display.sh"
. "$T/../gone.sh"
only_one() {    # is there one window of xdemo's, in $id?  The last one's may be on its way out
    id=$(timeout 5 xdotool search --name '^xdemo')
    [ -n "$id" ] && [ "$(echo "$id" | wc -l)" = 1 ]
}
find_window() { await only_one; }
demo() {        # xdemo's arguments: starts it, and waits for its window, in $id
    "$D/xdemo" "$@" > "$W/out" 2>&1 &
    show=$!
    await grep -q '^draw ' "$W/out"
    [ "$1" = error ] || find_window     # that one ends by itself
}
ended() {       # STATUS: did xdemo end, so?  What it said is in out
    if gone $show; then
        wait $show
        status=$?
    else
        status="still running"
        kill -9 $show
        wait $show 2> /dev/null
    fi
    show=
    [ "$status" = "$1" ]
}
# Does the window show SCENE?  It has two seconds to: what is wrong is in seen
shows() {
    k=0
    while :; do
        "$D/xside" picture "$id" "$W/seen.ppm" 2> /dev/null
        "$D/fontpaint" "$T/../../apps/jpterm/font" "$1" "$W/seen.ppm" > "$W/seen" 2>&1 && return 0
        k=$((k + 1))
        [ $k -lt 20 ] || return 1
        sleep 0.1
    done
}
looks() {       # WHAT SCENE
    if shows "$2"; then pass "$1: $(sed 's/^right: //' "$W/seen")"; else fail "$1" "$(cat "$W/seen")" "$(tail -3 "$W/out")"; fi
}
said() {        # WHAT STATUS LINES: xdemo ended so, and wrote these lines and no others
    want=$(printf '%b\n' "$3")
    if ended "$2" && [ "$(cat "$W/out")" = "$want" ]; then
        pass "$1"
    else
        fail "$1" "status $status, not $2" "$(cat "$W/out")"
    fi
}
refuses() {     # WHAT WORDS NUMBER, xdemo's environment before it: cannot open, and says so
    ( ulimit -t 20; exec env $4 "$D/xdemo" ) > "$W/out" 2>&1 &
    show=$!
    tries=0
    while kill -0 $show 2> /dev/null; do
        # (one that draws was let in: that is what is wrong, and it would go on)
        if grep -q '^draw ' "$W/out"; then kill -9 $show; break; fi
        tries=$((tries + 1))
        if [ $tries -ge 1500 ]; then
            kill -9 $show
            [ -z "$JP10_STOPPED" ] || echo "stopped in x11.sh: 15 seconds without an answer: $1" >> "$JP10_STOPPED"
        fi
        sleep 0.01
    done
    wait $show 2> /dev/null
    status=$?
    show=
    if [ $status = 1 ] && [ "$(cat "$W/out")" = "xdemo: $2 ($3)
end, 0 pieces of the heap in use" ]; then
        return 0
    fi
    echo "$1: status $status: $(cat "$W/out")" >> "$W/refusals"
    [ "$JP10_BROKEN" != 1 ] || fail "$1: status $status: $(head -1 "$W/out")"
}
all_refused() { # WHAT
    if [ -s "$W/refusals" ]; then fail "$1" "$(head -6 "$W/refusals")"; else pass "$1"; fi
    rm -f "$W/refusals"
}
gone="the X server has gone"
NONE=-6001 NOBODY=-6002 REFUSED=-6003 BROKEN=-6004 STRANGE=-6006
END="end, 0 pieces of the heap in use"

# ----------------------------------------------------------------------
if [ "$PART" = look ]; then
server main -screen 0 6000x480x24 -screen 1 640x480x16
export DISPLAY=":$number"

demo
looks "colours, regular and bold text, lines through and under it, a character with no picture and bytes that are not UTF-8, cut off on four sides, every pixel" "$T/scene"
if [ "$("$D/xside" title "$id")" = "WM_NAME STRING 8  7864656d6f20e2809320c2bd
_NET_WM_NAME UTF8_STRING 8  7864656d6f20e2809320c2bd
WM_CLASS STRING 8  7864656d6f20e2809320c2bd007864656d6f20e2809320c2bd00
WM_PROTOCOLS ATOM 32 1 WM_DELETE_WINDOW" ]; then
    pass "its title for old and new window managers, its class, and that it wants to be asked to close"
else
    fail "its title, class and protocols" "$("$D/xside" title "$id")"
fi
xdotool windowsize --sync "$id" 500 260 2> /dev/null
sed 's/^size .*/size 500 260 202830/; s/^\(fill 170\) .*/\1 0 30 5 ffffff/' "$T/scene" > "$W/larger"
looks "made larger, it is drawn again" "$W/larger"
xdotool windowsize --sync "$id" 300 100 2> /dev/null
sed 's/^size .*/size 300 100 202830/' "$T/scene" > "$W/smaller"
looks "made smaller" "$W/smaller"
"$D/xside" noise "$id"
sleep 0.2
kill -0 $show 2> /dev/null && still=open || still="closed by them"
"$D/xside" quit "$id"
ended 0
if [ "$status" = 0 ] && [ "$still" = open ] && grep -qx 'size 500 260' "$W/out" && grep -qx 'size 300 100' "$W/out" \
   && [ "$(tail -2 "$W/out")" = "close
$END" ] && [ "$(grep -c '^close' "$W/out")" = 1 ]; then
    pass "it hears of each size, takes no notice of messages it did not ask for, and the close button ends it"
else
    fail "sizes, messages and the close button" "status $status, after the messages $still" "$(cat "$W/out")"
fi

demo wide
{ echo "size 5400 24 202830"
  echo "text 3 3 f0f0e0 702020 0 $(awk 'BEGIN { for (i = 0; i < 590; i++) printf "%c", 97 + i % 26 }')"; } > "$W/wide"
looks "590 characters in a line, more than one request takes" "$W/wide"
"$D/xside" take "$id"
said "a window that another program takes away is closed" 0 "open\ndraw 0 0 5400 24\nclose\n$END"

demo error
said "a request the server refuses comes back with its name" 1 \
    "open\ndraw 0 0 420 200\nxdemo: the X server refused a request: BadWindow for request 8 (-6005)\n$END"

demo again
looks "opened again after it was closed twice" "$T/scene"
ticks() { sed 's/.*) //' "/proc/$show/stat" | cut -d' ' -f12,13 | tr ' ' '+'; }
sleep 0.2
before=$(($(ticks)))
sleep 1
used=$(($(ticks) - before))
files=$(ls "/proc/$show/fd" | wc -l)
if [ $used -le 2 ] && [ "$files" = 4 ]; then
    pass "with nothing to do it takes no time, and of three connections one is open"
else
    fail "with nothing to do it takes no time, and one connection is open" "$used ticks of 10 ms in 1 s; $files files open"
fi
# (with a window left of a connection that was closed, the button could be that one's)
if only_one; then
    "$D/xside" quit "$id"
    ended 0
else
    fail "of three connections one window is left" "$(echo "$id" | wc -l) windows"
    kill -9 $show
    wait $show 2> /dev/null
    show=
fi

DISPLAY=":$number.1"
demo
{ echo "bits 5 6 5"; cat "$T/scene"; } > "$W/bits16"
looks "the second screen, which has 65,536 colours" "$W/bits16"
"$D/xside" quit "$id"
ended 0
DISPLAY="unix:$number.0" "$D/xdemo" > "$W/out" 2>&1 &
show=$!
await grep -q '^draw ' "$W/out"
DISPLAY=":$number"                     # xdotool knows no other way to write it
find_window
"$D/xside" quit "$id"
said "DISPLAY as unix:N.0 is that display" 0 "open\ndraw 0 0 420 200\nclose\n$END"
fi

# ----------------------------------------------------------------------
if [ "$PART" = keys ]; then
server main -screen 0 640x480x24
export DISPLAY=":$number"
# States: Shift 1, Lock 2, Ctrl 4, Num Lock 16, AltGr 128, the second layout
# 8192.  Left out: keys 93, 107, 127, 201 and 202, which have a type of
# their own (Print, Pause and the like) and nothing to send; and AltGr with
# two layouts, which the server's old table of keys does not tell apart.
one="0 1 2 3 4 5 16 17 18 19 20 128 129 132 144 148"
# Romanian has its own letters behind AltGr, so with Caps Lock there too.  Not
# with Shift and AltGr: where a key has nothing for the two, Xlib gives
# nothing, and jpterm what it has for AltGr.  Nor the number pad's point, 91,
# which has a type of its own there in older keyboard data.
romanian="0 1 2 3 4 5 16 17 18 19 20 128 130 132 144 146"
# Older keyboard data, and an older Xlib, give something else for a few keys,
# which jpterm does not follow: with them, exactly the lines of pad.older and
# of caps.older differ.
version_of() { pkg-config --modversion "$1" 2> /dev/null; }
older() {       # FILE VERSION: is it before the one the file names?
    since=$(sed -n 's/^before //p' "$T/$1")
    [ "$since" != never ] || return 0
    case $2 in
        [0-9]*) [ "$2" != "$since" ] && [ "$(printf '%s\n' "$2" "$since" | sort -V | head -1)" = "$2" ] ;;
        *) return 1 ;;
    esac
}
known() {       # FILE VERSION WORDS: puts its lines in the place of jpterm's in $W/got
    older "$1" "$2" || return 0
    awk 'NR == FNR { if (/^[0-9].* = /) { split($0, half, " = "); to[half[1]] = half[2] } next }
        $0 in to { $0 = to[$0]; n++ }
        { print }
        END { print n + 0 > "'"$W/known"'" }' "$T/$1" "$W/got" > "$W/got.older"
    mv "$W/got.older" "$W/got"
    [ "$(cat "$W/known")" = 0 ] && return
    if [ -z "$note" ]; then note=", but for"; else note="$note, and for"; fi
    note="$note the $(cat "$W/known") $3 $2 has otherwise"
}
xkb=$(version_of xkeyboard-config)
xlib=$(version_of x11)
for layout in us de fr es cz gb vn tr ro "ro -variant std" us,gr us,ru ru,us; do
    case $layout in *,*) states="0 1 2 3 4 5 16 18 20 8192 8193 8194 8195 8196 8197 8208" ;; ro*) states=$romanian ;; *) states=$one ;; esac
    without="93|107|127|201|202"
    case $layout in ro*) without="$without|91" ;; esac
    if ! setxkbmap $layout 2> "$W/setxkbmap"; then
        fail "setxkbmap sets the layout $layout" "$(head -3 "$W/setxkbmap")"
        continue
    fi
    timeout 20 "$D/keydrive" $states 2>&1 | grep -v -E "^($without) " > "$W/got"
    note=
    known pad.older "$xkb" "of the number pad that xkeyboard-config"
    known caps.older "$xlib" "with Caps Lock that libX11"
    [ "$layout" != tr ] || known turkish.differ "$xlib" "with Caps Lock and i that libX11"
    timeout 20 "$D/xside" keys $states 2>&1 | grep -v -E "^($without) " > "$W/want"
    # xterm gives Ctrl and ? as 7f; Xlib leaves it as it is
    sed 's/ 3f 3f 3f$/ 3f 3f 7f/' "$W/want" > "$W/want.xterm"
    if [ "$(wc -l < "$W/want")" -gt 3000 ] && cmp -s "$W/got" "$W/want.xterm"; then
        pass "layout $layout: every key with $(echo $states | wc -w) sets of Shift, Lock, Ctrl, Num Lock and AltGr gives the character Xlib does$note"
    else
        fail "layout $layout: every key gives the character Xlib does" "$(wc -l < "$W/want") lines, xkeyboard-config ${xkb:-with no version}, libX11 ${xlib:-with no version}, different: $(diff "$W/got" "$W/want.xterm" | grep -c '^<')" \
            "$(diff "$W/got" "$W/want.xterm" | head -6)"
    fi
done
setxkbmap us
demo
xdotool windowfocus "$id"
xdotool key 29
await grep -q '^key 79 0: 79 ' "$W/out"
setxkbmap de
xdotool key 29
if await grep -q '^key 7a 0: 7a ' "$W/out" && [ "$(grep -c '^key ' "$W/out")" = 2 ]; then
    pass "the layout is changed while it runs: the same key is y, and then z"
else
    fail "the layout is changed while it runs" "$(tail -4 "$W/out")"
fi
"$D/xside" quit "$id"
ended 0
# Caps Lock with each small letter of Latin-1, and the i without a dot, alone
# on its key: the capital's keysym, exactly.  Three capitals are beyond
# Latin-1, so theirs is 1000000 and the number; the last is within it.
"$D/xside" letters 0 > "$W/letters"
demo
xdotool windowfocus "$id"
xdotool key Caps_Lock keydown shift
for code in $(cut -d' ' -f1 "$W/letters"); do xdotool key $code; done
xdotool keyup shift key Caps_Lock
awk '{ up = $2 == "b5" ? "100039c ce 9c" : $2 == "df" ? "1001e9e e1 ba 9e" : $2 == "ff" ? "1000178 c5 b8" : $2 == "2b9" ? "49 49" : ""
       if (up == "") { hex = "0123456789abcdef"; high = index(hex, substr($2, 1, 1)) - 2
                       up = substr(hex, high, 1) substr($2, 2) " c3 " substr(hex, high - 4, 1) substr($2, 2) }
       sub(" ", " 3: ", up); print "key " up " " }' "$W/letters" > "$W/capitals"
await sh -c "[ \$(grep -c '^key [0-9a-f]* 3: ' '$W/out') -ge 34 ]"
grep '^key [0-9a-f]* 3: ' "$W/out" > "$W/pressed"
if [ "$(wc -l < "$W/capitals")" = 34 ] && cmp -s "$W/capitals" "$W/pressed"; then
    pass "Caps Lock with a letter alone on its key: the 34 capitals and their keysyms, those of \302\265, \303\237 and \303\277 beyond Latin-1 too"
else
    fail "Caps Lock with a letter alone on its key gives its capital" "$(diff "$W/capitals" "$W/pressed" | head -8)"
fi
# And each character from U+017F to U+024F, against Unicode's own list of
# capitals: 47 keys at a time.  Romanian and Vietnamese have letters there.
awk 'function value(s,  k, n) { for (k = 1; k <= length(s); k++) n = n * 16 + index("0123456789ABCDEF", substr(s, k, 1)) - 1; return n }
    !/^#/ { up[value($1)] = $2 }
    END { for (c = 383; c <= 591; c++) { here = sprintf("%04X", c); print here, c in up ? up[c] : here } }' "$T/case.txt" > "$W/case"
xdotool key Caps_Lock keydown shift
: > "$W/pressed"
for first in 17F 1AE 1DD 20C 23B; do
    "$D/xside" letters $first > "$W/letters"
    before=$(grep -c '^key ' "$W/out")
    xdotool key $(cut -d' ' -f1 "$W/letters")
    await sh -c "[ \$(grep -c '^key ' '$W/out') -ge $((before + 47)) ]"
    grep '^key ' "$W/out" | tail -n +$((before + 1)) >> "$W/pressed"
done
xdotool keyup shift key Caps_Lock
awk 'function value(s,  k, n) { for (k = 1; k <= length(s); k++) n = n * 16 + index("0123456789ABCDEF", substr(s, k, 1)) - 1; return n }
    { c = value($2)
      if (c < 128) printf "key %x 3: %02x \n", c, c
      else if (c < 2048) printf "key 1%06x 3: %02x %02x \n", c, 192 + int(c / 64), 128 + c % 64
      else printf "key 1%06x 3: %02x %02x %02x \n", c, 224 + int(c / 4096), 128 + int(c / 64) % 64, 128 + c % 64 }' "$W/case" > "$W/capitals"
head -209 "$W/pressed" > "$W/first"
if [ "$(wc -l < "$W/capitals")" = 209 ] && cmp -s "$W/capitals" "$W/first"; then
    pass "Caps Lock with each of the 209 characters from U+017F to U+024F gives the capital Unicode has for it"
else
    fail "Caps Lock with each character from U+017F to U+024F gives Unicode's capital" "$(diff "$W/capitals" "$W/first" | head -8)"
fi
"$D/xside" quit "$id"
ended 0
# And every letter that has a capital, 47 at a time on the keys, read as keys
# are but not pressed (keydrive writes 1 for a keysym beyond Latin-1)
grep -v '^#' "$T/case.txt" > "$W/all"
split -l 47 "$W/all" "$W/some."
: > "$W/got"
for some in "$W"/some.*; do
    cut -d' ' -f1 "$some" | "$D/xside" letters - > "$W/letters"
    timeout 20 "$D/keydrive" 3 2>&1 | awk 'NR == FNR { on[$1] = 1; next } $1 in on { print $3, $4 }' "$W/letters" - >> "$W/got"
done
awk 'function value(s,  k, n) { for (k = 1; k <= length(s); k++) n = n * 16 + index("0123456789ABCDEF", substr(s, k, 1)) - 1; return n }
    { c = value($2)
      if (c < 128) printf "%x %02x\n", c, c
      else if (c < 2048) printf "%s %02x%02x\n", (c < 256 ? sprintf("%x", c) : "1"), 192 + int(c / 64), 128 + c % 64
      else printf "1 %02x%02x%02x\n", 224 + int(c / 4096), 128 + int(c / 64) % 64, 128 + c % 64 }' "$W/all" > "$W/want"
if [ "$(wc -l < "$W/want")" = 1199 ] && cmp -s "$W/want" "$W/got"; then
    pass "Caps Lock with each of the 1199 letters up to U+FFFF that have a capital in Unicode gives that"
else
    fail "Caps Lock with each letter that has a capital in Unicode gives that" "$(diff "$W/want" "$W/got" | head -8)"
fi
sh "$T/record-keys.sh" "$D/xdemo" > "$W/keys" 2>&1
if [ "$(wc -l < "$T/keys.xterm")" -gt 300 ] && cmp -s "$W/keys" "$T/keys.xterm"; then
    pass "$(wc -l < "$T/keys.xterm") presses of arrows, F1 to F12, Enter and the like, with Shift, Alt and Ctrl, give the bytes xterm sends"
else
    fail "the bytes xterm sends for arrows, F1 to F12 and the like" "$(diff "$T/keys.xterm" "$W/keys" | head -8)"
fi
fi

# ----------------------------------------------------------------------
if [ "$PART" = allowed ]; then
refuses unset "DISPLAY is not set, so there is no X server to draw on" $NONE
refuses empty "DISPLAY is empty, so there is no X server to draw on" $NONE DISPLAY=
for d in far:0 192.168.1.1:0 0 tcp/x:1; do
    refuses "$d" "DISPLAY names an X server on another computer: only one on this computer will do" $NONE "DISPLAY=$d"
done
for d in : :x :1x :0. :.0 :0.0.0 :-1 :123456 unix: ; do
    refuses "$d" "DISPLAY is not understood: it is like :0 or :0.0" $NONE "DISPLAY=$d"
done
refuses "no server" "no X server answers at /tmp/.X11-unix/X31999" $NOBODY DISPLAY=:31999
all_refused "no DISPLAY, one that is no display of this computer, or no server there: a line that says which"

# Who may use it: the cookie, from XAUTHORITY or ~/.Xauthority
right=00112233445566778899aabbccddeeff
other=ffeeddccbbaa99887766554433221100
xauth -f "$W/server.auth" add :0 . $right 2> /dev/null
server main -screen 0 640x480x24 -auth "$W/server.auth"
N=$number
no="the X server let nobody in: Authorization required, but no authorization protocol specified"
bad="the X server let nobody in: Invalid MIT-MAGIC-COOKIE-1 key"
A="$W/auth"
refuses "no file" "$no (there is no cookie for it in $W/home/.Xauthority)" $REFUSED "DISPLAY=:$N"
refuses "XAUTHORITY names no file" "$no (there is no cookie for it in $W/none)" $REFUSED "DISPLAY=:$N XAUTHORITY=$W/none"
refuses "no HOME" "$no (no cookie file: neither XAUTHORITY nor HOME is set)" $REFUSED "-u HOME DISPLAY=:$N"
xauth -f "$A.wrong" add ":$N" . $other 2> /dev/null
refuses "the wrong cookie" "$bad (with the cookie in $A.wrong)" $REFUSED "DISPLAY=:$N XAUTHORITY=$A.wrong"
xauth -f "$A.else" add ":$((N + 1))" . $right 2> /dev/null
xauth -f "$A.else" add "elsewhere:$N" . $right 2> /dev/null
refuses "only cookies for others" "$no (there is no cookie for it in $A.else)" $REFUSED "DISPLAY=:$N XAUTHORITY=$A.else"
all_refused "no cookie, the wrong one, or only those of other displays: it says so, and names the file"

xauth -f "$A.good" add ":$((N + 1))" . $other 2> /dev/null
xauth -f "$A.good" add "elsewhere:$N" . $other 2> /dev/null
xauth -f "$A.good" add ":$N" . $right 2> /dev/null
cp "$A.good" "$W/home/.Xauthority"
DISPLAY=":$N"
export DISPLAY
at_home=yes
demo error
ended 1
grep -qx open "$W/out" || at_home="$(cat "$W/out")"
XAUTHORITY="$A.good"
export XAUTHORITY
rm -f "$W/home/.Xauthority"
demo error
ended 1
grep -qx open "$W/out" || at_home="$(cat "$W/out")"
# as XDM writes it: for any computer (family FFFF) and any display
{ printf '\377\377\0\0\0\0\0\022MIT-MAGIC-COOKIE-1\0\020'; tail -c 16 "$A.good"; } > "$A.any"
XAUTHORITY="$A.any"
demo error
ended 1
grep -qx open "$W/out" || at_home="$(cat "$W/out")"
if [ "$at_home" = yes ]; then
    pass "the right cookie is found among others, in ~/.Xauthority, where XAUTHORITY says, and in an entry for any display"
else
    fail "the right cookie is found" "$at_home"
fi
size=$(wc -c < "$A.good")
n=0
while [ $n -lt "$size" ]; do
    head -c $n "$A.good" > "$A.cut"
    refuses "cut after $n of $size bytes" "$no (there is no cookie for it in $A.cut)" $REFUSED "DISPLAY=:$N XAUTHORITY=$A.cut"
    n=$((n + ${STEP:-1}))
done
all_refused "a cookie file cut short anywhere, $size places: the same words, and no fault"
fi

# ----------------------------------------------------------------------
# Servers that go wrong (tests/tools/xfake).  One that says nothing is given
# ten seconds, while the others are tried.
if [ "$PART" = wrong ]; then
server main -screen 0 640x480x24
N=$number
fake silent
( DISPLAY=":$fake" "$D/xdemo" > "$W/silent.out" 2>&1; echo $? > "$W/silent.status" ) &
fake refuse "Maximum number of clients reached"
refuses "a server that is full" "the X server let nobody in: Maximum number of clients reached (there is no cookie for it in $W/none)" $REFUSED "DISPLAY=:$fake XAUTHORITY=$W/none"
fake refuse ""
refuses "one with no reason" "the X server let nobody in: (there is no cookie for it in $W/none)" $REFUSED "DISPLAY=:$fake XAUTHORITY=$W/none"
fake more "Prove it"
refuses "one that asks for more" "the X server let nobody in: Prove it (there is no cookie for it in $W/none)" $REFUSED "DISPLAY=:$fake XAUTHORITY=$W/none"
fake hangup
refuses "one that hangs up" "$gone" $BROKEN "DISPLAY=:$fake"
all_refused "a server that says no, asks for more or hangs up: its own reason, in full"

# The first answer, changed AT a place, or a whole one that is cut short
short="the X server's first answer is cut short"
while read -r at hex number words; do
    fake change $at $hex "$N"
    refuses "byte $at as $hex" "$words" $number "DISPLAY=:$fake"
done <<LIST
30 01 $STRANGE the X server has its bits in an order jpterm does not know
31 01 $STRANGE the X server has its bits in an order jpterm does not know
33 07 $STRANGE the X server wants its pictures in a way jpterm does not know
26 0100 $STRANGE the X server takes less in one request than the protocol says it must
28 00 $NONE DISPLAY names a screen this X server does not have
24 ffff $BROKEN $short
6 0100 $BROKEN $short
6 1000 $BROKEN $short
LIST
refuses "a second screen, where there is one" "DISPLAY names a screen this X server does not have" $NONE "DISPLAY=:$N.1"
( server table -screen 0 640x480x8; echo "$number $xvfb" > "$W/table"; trap - EXIT; wait ) &
await test -s "$W/table"
read -r number xvfb < "$W/table"
servers="$servers $xvfb"
refuses "a screen of 256 colours" "the screen has a table of colours, and jpterm needs one without (TrueColor)" $STRANGE "DISPLAY=:$number"
all_refused "a first answer that is cut short, or has what jpterm cannot use: it says what"

# Any bytes there: an end with words, or none, but never a fault or a wait
wrong=
n=0
while [ $n -lt ${ODD:-60} ]; do
    n=$((n + 1))
    set -- $(awk -v n=$n 'BEGIN { srand(n); printf "%d ", 1 + rand() * 250; for (i = 0; i < 1 + n % 5; i++) printf "%02x", rand() * 256 }')
    fake change $1 $2 "$N"
    DISPLAY=":$fake" timeout 15 "$D/xdemo" error > "$W/out" 2>&1
    status=$?
    [ $status = 1 ] && grep -q '^xdemo: ' "$W/out" && [ "$(tail -1 "$W/out")" = "$END" ] || tell "$1 $2: status $status $(tail -1 "$W/out")"
done
if [ -z "$wrong" ]; then
    pass "$n first answers with other bytes in them: each ends with words or a window, and nothing left on the heap"
else
    fail "first answers with other bytes in them" "${wrong#|}"
fi


# (a broken copy is not given the time)
if [ "$JP10_BROKEN" = 1 ]; then :
elif (TRIES=300; await test -s "$W/silent.status") && [ "$(cat "$W/silent.status")" = 1 ] && [ "$(cat "$W/silent.out")" = "xdemo: the X server does not answer ($BROKEN)
$END" ]; then
    pass "a server that says nothing: after ten seconds it says so"
else
    fail "a server that says nothing" "$(cat "$W/silent.status" "$W/silent.out" 2>&1)"
fi
fi

# ----------------------------------------------------------------------
if [ "$PART" = gone ]; then
server main -screen 0 640x480x24
N=$number
# A server that goes away: after N bytes of all it sends, at any moment
wrong=
n=0
opened=0
for at in 0 1 7 8 9 40 41 100 ${CUTS:-500 1000 1500 2000 2032 2033 2064 2096 2100 2128 2160 2500 5000 9000}; do
    fake cut $at "$N"
    DISPLAY=":$fake" timeout 15 "$D/xdemo" > "$W/out" 2>&1
    status=$?
    n=$((n + 1))
    grep -q '^open$' "$W/out" && opened=$((opened + 1))
    [ $status = 1 ] && [ "$(tail -2 "$W/out")" = "xdemo: $gone ($BROKEN)
$END" ] || tell "$at: status $status $(tail -2 "$W/out")"
done
if [ -z "$wrong" ]; then
    pass "a server that goes after any number of bytes, $n of them: it says so, and ends with status 1"
else
    fail "a server that goes after any number of bytes" "${wrong#|}"
fi
# and while a program draws as fast as it can, so that it goes in the middle
# of what is being sent: words, and no signal (141 would be SIGPIPE)
wrong=
for at in 5000 100000 2000000; do
    fake stall $at "$N"
    DISPLAY=":$fake" timeout 15 "$D/xdemo" flood > "$W/out" 2>&1
    status=$?
    [ $status = 1 ] && [ "$(cat "$W/out")" = "open
xdemo: $gone ($BROKEN)
$END" ] || tell "after $at bytes: status $status $(tail -2 "$W/out")"
done
server doomed "$(own_number)" -screen 0 640x480x24
DISPLAY=":$number" "$D/xdemo" flood > "$W/out" 2>&1 &
show=$!
await grep -q '^open' "$W/out"
sleep 0.3
kill -9 $xvfb
ended 1
[ "$status" = 1 ] && [ "$(cat "$W/out")" = "open
xdemo: $gone ($BROKEN)
$END" ] || tell "Xvfb killed: status $status $(tail -2 "$W/out")"
rm -f "/tmp/.X$number-lock" "/tmp/.X11-unix/X$number"      # which it could not remove
if [ -z "$wrong" ]; then
    pass "a server killed while the program sends to it: -EPIPE and words, not a signal"
else
    fail "a server killed while the program sends to it" "${wrong#|}"
fi

# All that comes and goes in pieces of 1 and of 7 bytes
for piece in 1 7; do
    fake pieces $piece "$N"
    DISPLAY=":$fake" "$D/xdemo" > "$W/out" 2>&1 &
    show=$!
    await grep -q '^draw ' "$W/out"
    DISPLAY=":$N"
    export DISPLAY
    find_window
    looks "all that comes and goes in pieces of $piece" "$T/scene"
    "$D/xside" quit "$id"
    ended 0
    unset DISPLAY
done
fi

#!/bin/sh
# x11.sh - the editor's tests in a real window, on an X display of its own
# (stage 8).
#
#   sh tests/editor/x11.sh JP10 OUT
#
# Starts Xvfb on a display no one else uses (Xvfb picks a free one), and
# Lite XL on it with the JP10 plugin and tests/editor/x11.lua, which sends
# keys and clicks with xdotool and takes pictures with xwd.  Nothing runs on
# the screen in use: every program here gets DISPLAY of the new display and
# no Wayland display.  Prints "pass WHAT", or "FAIL WHAT" and the details,
# and "pictures DIR NAME..." for the pictures in OUT/pictures.
#
# If something it needs is missing, prints one line, "skip WHAT -- WHAT IT
# NEEDS", and nothing else.  LITE_XL names the Lite XL program (else it is
# looked for in PATH: tests/editor/find-lite-xl.sh).
[ -n "$1" ] && [ -n "$2" ] || { echo "usage: sh tests/editor/x11.sh JP10 OUT" >&2; exit 2; }
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
JP10=$1
OUT=$2
ROOT=$(pwd)
case $JP10 in /*) ;; *) JP10=$ROOT/${JP10#./} ;; esac    # Lite XL runs in another folder
. "$ROOT/tests/editor/find-lite-xl.sh"

if [ -z "$LITE_XL" ] || [ ! -x "$LITE_XL" ]; then
    echo "skip its tests -- $NEED_LITE_XL"
    exit 0
fi
missing=""
for tool in gdb Xvfb xdotool xwd xmodmap xfce4-terminal; do
    command -v $tool > /dev/null 2>&1 || missing="$missing $tool"
done
if [ -n "$missing" ]; then
    echo "skip its tests, on an X display of their own --$missing (Debian and Ubuntu: apt install gdb xvfb xdotool x11-apps x11-xserver-utils xfce4-terminal)"
    exit 0
fi

rm -rf "$OUT"
mkdir -p "$OUT/user/plugins" "$OUT/work" "$OUT/pictures" "$OUT/config" "$OUT/cache"
OUT=$(cd "$OUT" && pwd)

# The display: Xvfb writes the number it chose to the file.
Xvfb -noreset -displayfd 3 -screen 0 1280x860x24 -nolisten tcp 3> "$OUT/display" > "$OUT/xvfb.log" 2>&1 &
xvfb=$!
waited=0
while [ ! -s "$OUT/display" ] && kill -0 $xvfb 2> /dev/null && [ $waited -lt 100 ]; do
    sleep 0.1
    waited=$((waited + 1))
done
number=$(cat "$OUT/display" 2> /dev/null)
case "$number" in
    ''|*[!0-9]*)
        kill $xvfb 2> /dev/null
        echo "FAIL Xvfb starts a display of its own"
        echo "      $(tail -3 "$OUT/xvfb.log")"
        exit 0 ;;
esac

ln -s "$ROOT/editor/lite-xl/jp10.lua" "$OUT/user/plugins/jp10.lua"
cat > "$OUT/user/init.lua" <<EOF
local core = require "core"
local config = require "core.config"
config.plugins.jp10 = { jp10 = "$JP10" }
if rawget(_G, "JP10_EDITOR_TESTS") then return end
rawset(_G, "JP10_EDITOR_TESTS", true)
core.add_thread(function()
  local ok, err = xpcall(dofile, debug.traceback, "$ROOT/tests/editor/x11.lua")
  if not ok then
    local f = io.open("$OUT/results.txt", "a")
    f:write("FAIL the tests ran to their end\n      ", tostring(err):gsub("\n", "\n      "), "\n")
    f:close()
    core.quit(true)
  end
end)
EOF

# Only the new display: no Wayland, no session bus (xfce4-terminal would
# otherwise open its window through the terminal already running), and
# settings of its own.
env -u WAYLAND_DISPLAY DISPLAY=":$number" GDK_BACKEND=x11 SDL_VIDEODRIVER=x11 \
    DBUS_SESSION_BUS_ADDRESS="unix:path=$OUT/no-bus" \
    XDG_CONFIG_HOME="$OUT/config" XDG_CACHE_HOME="$OUT/cache" \
    JP10_EDITOR_OUT="$OUT/results.txt" JP10_EDITOR_WORK="$OUT/work" JP10_EDITOR_ROOT="$ROOT" \
    JP10_X11_PICTURES="$OUT/pictures" LITE_USERDIR="$OUT/user" \
    "$LITE_XL" "$OUT/work" > "$OUT/lite-xl.log" 2>&1 &
lite=$!

# A menu and a notty that are not this test's, as another copy of the
# project running its tests has: they must not be counted.
other="$OUT-other"
rm -rf "$other"
mkdir -p "$other"
cp "$(command -v sleep)" "$other/menu"
cp "$other/menu" "$other/notty"
"$other/menu" 300 &
menu=$!
"$other/notty" 300 &
notty=$!

# At most three minutes.
waited=0
while kill -0 "$lite" 2> /dev/null; do
    sleep 1
    waited=$((waited + 1))
    if [ "$waited" -ge 180 ]; then
        kill -9 "$lite" 2> /dev/null
        echo "FAIL Lite XL finished the tests in a real window within three minutes"
        break
    fi
done
# The display goes, and with it every window left on it.
kill $xvfb 2> /dev/null
wait $xvfb 2> /dev/null
for p in $menu $notty; do
    kill "$p" 2> /dev/null || echo "FAIL the menu and the notty of another folder ran until the end"
done

grep -v '^pictures ' "$OUT/results.txt" 2> /dev/null
if ! grep -q '^done$' "$OUT/results.txt" 2> /dev/null; then
    echo "FAIL the tests in a real window ran to their end"
    echo "      $(tail -5 "$OUT/lite-xl.log")"
fi
names=$(sed -n 's/^pictures //p' "$OUT/results.txt" 2> /dev/null)
[ -n "$names" ] && echo "pictures $OUT/pictures $names"
exit 0

#!/bin/sh
# run.sh - run the editor's tests in the real Lite XL, with no visible window
# (stage 6).
#
#   sh tests/editor/run.sh JP10 OUT
#
# Lite XL runs with SDL's offscreen video driver and a user folder of its own
# under OUT, holding only the JP10 plugin.
# tests/editor/tests.lua runs inside it and writes its results to
# OUT/results.txt: "pass WHAT", or "FAIL WHAT" and the details.  Afterwards,
# the program it left running must have been stopped when the editor closed.
#
# LITE_XL names the Lite XL program (else it is looked for in PATH:
# tests/editor/find-lite-xl.sh).
# What cannot run here gives one line, "skip WHAT -- WHAT IT NEEDS".
[ -n "$1" ] && [ -n "$2" ] || { echo "usage: sh tests/editor/run.sh JP10 OUT" >&2; exit 2; }
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
JP10=$1
OUT=$2
ROOT=$(pwd)
case $JP10 in /*) ;; *) JP10=$ROOT/${JP10#./} ;; esac    # Lite XL runs in another folder
. "$ROOT/tests/editor/find-lite-xl.sh"

rm -rf "$OUT"
mkdir -p "$OUT/user/plugins" "$OUT/work"
OUT=$(cd "$OUT" && pwd)         # Lite XL works in the project folder
if [ -z "$LITE_XL" ] || [ ! -x "$LITE_XL" ]; then
    echo "skip its tests in Lite XL -- $NEED_LITE_XL"
    exit 0
fi
if ! command -v gdb > /dev/null 2>&1; then
    echo "skip its tests in Lite XL, which debug with gdb -- gdb"
    exit 0
fi
ln -s "$ROOT/editor/lite-xl/jp10.lua" "$OUT/user/plugins/jp10.lua"
# Lite XL's settings plugin loads the user folder a second time, so this
# file runs twice: the tests must start only once.
cat > "$OUT/user/init.lua" <<EOF
local core = require "core"
local config = require "core.config"
config.plugins.jp10 = { jp10 = "$JP10" }
-- (Lite XL's strict mode refuses a global it does not know: rawget)
if rawget(_G, "JP10_EDITOR_TESTS") then return end
rawset(_G, "JP10_EDITOR_TESTS", true)
core.add_thread(function()
  local ok, err = xpcall(dofile, debug.traceback, "$ROOT/tests/editor/tests.lua")
  if not ok then
    local f = io.open("$OUT/results.txt", "a")
    f:write("FAIL the tests ran to their end\n      ", tostring(err):gsub("\n", "\n      "), "\n")
    f:close()
    core.quit(true)
  end
end)
EOF

JP10_FAKE_SCREEN="$OUT/fake-screen" JP10_FAKE_KEYS="$OUT/fake-keys" \
JP10_EDITOR_OUT="$OUT/results.txt" JP10_EDITOR_WORK="$OUT/work" JP10_EDITOR_ROOT="$ROOT" \
JP10_EDITOR_ONLY=$JP10_EDITOR_ONLY \
LITE_USERDIR="$OUT/user" SDL_VIDEODRIVER=offscreen \
    "$LITE_XL" "$OUT/work" > "$OUT/lite-xl.log" 2>&1 &
lite=$!

# At most three minutes.
waited=0
while kill -0 "$lite" 2> /dev/null; do
    sleep 1
    waited=$((waited + 1))
    if [ "$waited" -ge 180 ]; then
        kill -9 "$lite" 2> /dev/null
        echo "FAIL Lite XL finished the tests within three minutes"
        break
    fi
done

cat "$OUT/results.txt" 2> /dev/null | grep -v '^pid \|^files '
if ! grep -q '^done$' "$OUT/results.txt" 2> /dev/null; then
    echo "FAIL the tests ran to their end"
    echo "      $(tail -5 "$OUT/lite-xl.log")"
fi
# Every program the tests left running (a program, a program under gdb,
# gdb itself) must have been stopped when the editor closed.
pids=$(sed -n 's/^pid //p' "$OUT/results.txt" 2> /dev/null)
if [ -n "$pids" ]; then
    sleep 1
    left=""
    for pid in $pids; do
        if kill -0 "$pid" 2> /dev/null; then
            kill -9 "$pid"
            left="$left $pid"
        fi
    done
    if [ -n "$left" ]; then
        echo "FAIL nothing is left running when the editor closes"
        echo "      still running:$left"
    else
        echo "pass nothing is left running when the editor closes ($(echo $pids | wc -w) programs)"
    fi
fi

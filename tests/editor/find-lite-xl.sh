# find-lite-xl.sh - where Lite XL is, for tests/editor/run.sh and x11.sh.
#
# Sourced, not run.  Sets LITE_XL: as it was given, or else lite-xl from
# PATH, or else the first Lite XL AppImage (LiteXL*.AppImage,
# lite-xl*.AppImage) in a folder of PATH.  Empty if there is none.
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
if [ -z "$LITE_XL" ]; then
    LITE_XL=$(command -v lite-xl 2> /dev/null)
fi
if [ -z "$LITE_XL" ]; then
    old_ifs=$IFS
    IFS=:
    for dir in $PATH; do
        for f in "$dir"/LiteXL*.AppImage "$dir"/lite-xl*.AppImage; do
            if [ -z "$LITE_XL" ] && [ -x "$f" ]; then
                LITE_XL=$f
            fi
        done
    done
    IFS=$old_ifs
fi
NEED_LITE_XL="Lite XL 2.1 (lite-xl or a Lite XL AppImage in PATH, or LITE_XL set to the program)"

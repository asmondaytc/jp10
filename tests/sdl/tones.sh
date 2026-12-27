#!/bin/sh
# tones.sh - what SDL's disk driver wrote, against sdlshow's tone (stage 10)
#
#   sh tests/sdl/tones.sh FILE N
#
# FILE holds 16-bit samples, on one channel or two.  Silence aside, it must
# be N tones and nothing else: each 88 half waves of 50 samples, 6000 then
# -6000 in turn.  Prints what it found; exit status 1 if it is not that.
[ -n "$1" ] && [ -n "$2" ] || { echo "usage: sh tests/sdl/tones.sh FILE N" >&2; exit 2; }
export SHELL=/bin/sh             # a test never runs the shell of whoever started it
[ -f "$1" ] || { echo "there is no $1"; exit 1; }
od -An -v -w2 -td2 "$1" | awk -v tones="$2" '
    function half() {
        if (last == 0) return
        if (count == 0) long = n
        if (n != long || (long != 50 && long != 100)) bad = bad " half wave " count + 1 " has " n " samples;"
        if (last != (count % 2 == 0 ? 6000 : -6000)) bad = bad " half wave " count + 1 " is at " last ";"
        count++
    }
    NR == 1 { last = $1; n = 0 }
    $1 != last { half(); last = $1; n = 0 }
    { n++ }
    END {
        half()
        if (count != 88 * tones || bad != "") {
            print count + 0 " half waves, not " 88 * tones ":" substr(bad, 1, 300)
            exit 1
        }
        print "the sound played is the tone, " tones (tones == 1 ? " time" : " times") ", every sample"
    }'

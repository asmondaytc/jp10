#!/bin/sh
# self/worktest.sh - self/learntest.sh for what self/learn.j10 works out of a C file
#
#   sh self/worktest.sh [LEARNWORK]
#
# A name of its own, so that self/test.sh can give its parts and add them up.
exec sh "$(dirname "$0")/learntest.sh" work "$@"

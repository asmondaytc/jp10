#!/bin/sh
# self/cmdtest.sh - jp10 learn against jp10-seed learn: self/learntest.sh, of the command
#
#   sh self/cmdtest.sh [TRANSLATOR]
#
# A name of its own, so that self/test.sh can give its parts and add them up.
exec sh "$(dirname "$0")/learntest.sh" command "$@"

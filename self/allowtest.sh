#!/bin/sh
# self/allowtest.sh - is every line of self/allowed.list still so, and is it all?
#
#   sh self/allowtest.sh [TRANSLATOR]
#
# The list says what self/check and the C one may do differently.  Each line is tried on
# both, so one that no longer holds is found; the usage and the message of --check, with
# the list taken into account, have to be those of the C one; and what is not in the list
# has to stay visible.  No other script may allow a difference by itself.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR="$PWD/self/scratch" LC_ALL=C
J=$PWD/${1:-self/check}
C=$PWD/jp10-seed
if [ $# -eq 0 ] && [ -z "${JP10_BUILT:-}" ]; then
    make -s jp10-seed self/where.j10 || exit 2
    ./jp10-seed build self/check.j10 || exit 2
fi
unset JP10_TEST_BUILD
t=$(mktemp -d "$TMPDIR/a.XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
n=0
fail=0
. self/allowed.sh
is() {      # WHAT WANT GOT
    n=$((n + 1))
    [ "$2" != "$3" ] || return 0
    fail=$((fail + 1))
    printf 'FAIL %s\n    wanted: %s\n    got:    %s\n' "$1" "$2" "$3"
    [ -z "${DTEST_FIRST:-}" ] || exit 1
}
tab=$(printf '\t')

# The form: a kind that is known, with its fields, and no line twice.
grep -v '^#' "$allowed_list" > "$t/rows"
is "the lines have their form" "" "$(awk -F '\t' '
    BEGIN { want["more"] = 2; want["usage"] = 3; want["words"] = 5; want["less"] = 4; want["gone"] = 4; want["apart"] = 3 }
    !($1 in want) || NF != want[$1] || seen[$0]++ { print; next }
    { for (k = 1; k <= NF; k++) if ($k == "") { print; next } }' "$t/rows")"
is "a line belongs to a command that only one of the two has" "" \
    "$(awk -F '\t' '$1 == "apart" { next } $1 == "more" { more[$2] = 1; next } $1 == "less" { less[$2] = 1; next }
        $1 == "gone" ? !($2 in less) && $2 != "seed" : !($2 in more)' "$t/rows" "$t/rows")"

# The usage: each line once here, and not in the C one; without them the two are the same.
"$C" > "$t/c.out" 2> "$t/c.usage"; cs=$?
"$J" > "$t/j.out" 2> "$t/j.usage"; js=$?
is "the usage, but for the list" "$cs $(cat "$t/c.out" "$t/c.usage")" "$js $(cat "$t/j.out"; sed "$allowed" "$t/j.usage")"

# Every command of the usage says the same of a file that is not there, but for those
# that only one of the two has.
mkdir "$t/empty"
{ allowed_names more; allowed_names less; } > "$t/one"
grep -o 'jp10 [a-z][a-z]* ' "$t/c.usage" | cut -d ' ' -f 2 | sort -u | grep -vxF -f "$t/one" > "$t/commands"
while read -r name; do
    (cd "$t/empty" && "$C" "$name" no.one) > "$t/c.out" 2>&1; cs=$?
    (cd "$t/empty" && "$J" "$name" no.one) > "$t/j.out" 2>&1; js=$?
    is "jp10 $name, which both have" "$cs $(cat "$t/c.out")" "$js $(sed "$allowed" "$t/j.out")"
done < "$t/commands"
is "there are 14 commands that both have, or more" 14 "$(($(wc -l < "$t/commands") < 14 ? $(wc -l < "$t/commands") : 14))"

# What a translator that does not know the word COMMAND says of it.
unknown() {     # TRANSLATOR COMMAND
    [ "$("$1" "$2" x.j10 2>&1; echo $?)" = "$("$1" nosuch x.j10 2>&1 | sed "s/nosuch/$2/g"; "$1" nosuch x.j10 > "$t/no" 2>&1; echo $?)" ]
}
# Only jp10 looks beside itself: for a library more, and at the version of that lib/.
lib_beside() {
    mkdir "$t/beside"
    cp -r lib "$t/beside/lib"
    cp "$J" "$t/beside/jp10" && cp "$C" "$t/beside/jp10-seed" || exit 2
    printf 'library onlyhere\n\ntext    public word = "found"\n' > "$t/beside/lib/onlyhere.j10"
    printf 'program x\nuse print\nuse onlyhere\n\nfunctions\n    start()\n\ncode\nfunction start {\n    call print(word)\n    call exit(0)\n}\n' > "$t/x.j10"
    is "jp10 finds a library beside it" "0 " "$("$t/beside/jp10" check "$t/x.j10" > "$t/said" 2>&1; echo "$? $(cat "$t/said")")"
    is "the C one does not" "1 there is no library named onlyhere" \
        "$("$t/beside/jp10-seed" check "$t/x.j10" > "$t/said" 2>&1; echo "$? $(grep -o 'there is no library named .*' "$t/said")")"
    sed -i 's/^# This lib\/ is of JP10 .*/# This lib\/ is of JP10 0.1/' "$t/beside/lib/syscalls.j10"
    grep -v onlyhere "$t/x.j10" | sed 's/print(word)/print("x")/' > "$t/y.j10"
    is "jp10 refuses a lib/ of another version" "1 and its libraries are of 0.1" \
        "$("$t/beside/jp10" check "$t/y.j10" > "$t/said" 2>&1; echo "$? $(grep -o 'and its libraries are of .*' "$t/said")")"
    is "the C one does not look at it" "0 " "$("$t/beside/jp10-seed" check "$t/y.j10" > "$t/said" 2>&1; echo "$? $(cat "$t/said")")"
}

while IFS="$tab" read -r kind name one two three; do
    case $kind in
        more)
            unknown "$C" "$name" && got=unknown || got=known
            is "the C one has no jp10 $name" unknown "$got"
            unknown "$J" "$name" && got=unknown || got=known
            is "self/check has jp10 $name" known "$got" ;;
        usage)
            is "the usage here has, once: $one" 1 "$(grep -cxF -- "$one" "$t/j.usage")"
            is "the usage of the C one has not: $one" 0 "$(grep -cxF -- "$one" "$t/c.usage")" ;;
        gone)
            is "the usage of the C one has, once: $two" 1 "$(grep -cxF -- "$two" "$t/c.usage")"
            is "the usage here has not: $two" 0 "$(grep -cxF -- "$two" "$t/j.usage")" ;;
        words)
            # (the arguments are words without spaces in them)
            "$C" $one > "$t/c.out" 2> "$t/c.err"; cs=$?
            "$J" $one > "$t/j.out" 2> "$t/j.err"; js=$?
            is "jp10 $one: how it begins here" 1 "$(awk -v s="$two" 'index($0, s) == 1' "$t/j.err" | wc -l)"
            is "jp10 $one: how it begins in C" 1 "$(awk -v s="$three" 'index($0, s) == 1' "$t/c.err" | wc -l)"
            is "jp10 $one, but for the list" "$cs $(cat "$t/c.out" "$t/c.err")" "$js $(cat "$t/j.out"; sed "$allowed" "$t/j.err")" ;;
        less)
            is "jp10 $name, which only the C one has" "2 $one
$two" "$("$J" "$name" x.c > "$t/said" 2>&1; echo "$? $(cat "$t/said")")"
            unknown "$C" "$name" && got=unknown || got=known
            is "the C one has jp10 $name" known "$got" ;;
        apart)
            case $name in
                lib-beside) lib_beside ;;
                *) is "a test for what stays apart" "" "$name has none" ;;
            esac ;;
    esac
done < "$t/rows"

# What is not in the list is not taken away, however near it is.
{ sed -n 's/^usage\t[^\t]*\t//p' "$t/rows" | sed 's/$/ too/; p; s/ too$//; s/^/ /'
  sed -n 's/^words\t[^\t]*\t[^\t]*\t\([^\t]*\).*/ \1/p' "$t/rows"; } > "$t/near"
is "what is near a line of the list stays as it is" "$(cat "$t/near")" "$(sed "$allowed" "$t/near")"
is "there is something near" 3 "$(($(wc -l < "$t/near") < 3 ? 0 : 3))"

# One list: a script that leaves out a command by its name would be a second one.
is "no other script allows a difference by itself" "" \
    "$(for name in $(allowed_names more; allowed_names less); do grep -n "grep -v.*jp10 $name\|sed .*jp10 $name" self/*.sh | grep -v '^self/allowtest.sh:'; done)"

echo "allowed $n"
echo "fail $fail"
[ "$fail" -eq 0 ] && echo ok || { echo failed; exit 1; }

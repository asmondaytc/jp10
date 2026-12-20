#!/bin/sh
# options.sh - random sets of options for dupes, against nasmkit's dupes
#
#   sh tests/dupes-scripts/options.sh JP10_DUPES NASMKIT_DUPES DIR COUNT SEED
#
# Makes a small folder DIR/base/d, then tries COUNT sets of options and
# operands, worked out from SEED, on both programs: the exit status,
# standard output and standard error must be the same.  The one allowed
# differences are what this version leaves out: when nasmkit accepts -D,
# -i, -L or --hash sha256, JP10's dupes says that is not in this version
# and exits 2; and nasmkit's hard-link bug: when a file's path is found
# twice (d named twice, and d/b.hard is a hard link of d/b), nasmkit leaves
# out the "also named" line of its other name, and nothing else changes.
# Prints each difference and exits 1 if there is any.
#
# nasmkit's dupes can delete or link files (-D, -L with --yes) and can ask
# on the terminal, so it runs on a fresh copy of the folder each time,
# without a terminal (setsid, input from /dev/null), and under timeout.
JD=$1
ND=$2
DIR=$3
COUNT=$4
SEED=$5
set -f                                 # the globs are for dupes, not the shell
mkdir -p "$DIR" || exit 1
DIR=$(cd "$DIR" && pwd)                # each run changes folder: absolute paths
case $JD in /*) ;; *) JD=$PWD/$JD ;; esac
case $ND in /*) ;; *) ND=$PWD/$ND ;; esac

mkdir -p "$DIR/base/d/sub" "$DIR/base/d/.h" || exit 1
cd "$DIR/base" || exit 1
printf 'one\n' > d/a1
printf 'one\n' > d/a2
printf 'two two\n' > d/b
printf 'two two\n' > d/sub/c
printf 'one\n' > d/.h/h1
printf 'pic' > d/x.jpg
printf 'pic' > d/sub/y.jpg
: > d/e1
: > d/sub/e2
ln d/b d/b.hard 2> /dev/null
ln -s a1 d/link 2> /dev/null
cd "$DIR" || exit 1

awk -v count="$COUNT" -v seed="$SEED" '
function pick(n) { return int(rand() * n) + 1 }
function value(kind,   v) {
    if (kind == "size") { split("0 1 4 100 4k 4K 10k 2M 1G 1t 5c x 10x 99999999999999999999 1k2 -1 k", v, " "); return v[pick(17)] }
    if (kind == "num")  { split("0 1 2 5 abc -1 +5 18446744073709551615 18446744073709551616 007", v, " "); return v[pick(10)] }
    if (kind == "glob") { split("*.jpg a? * [ab]* x \\* [!a]* *1", v, " "); return v[pick(8)] }
    if (kind == "hash") { split("xxh64 sha256 md5 xxh xxh64x", v, " "); return v[pick(5)] }
    if (kind == "keep") { split("oldest newest shortest first bad old", v, " "); return v[pick(6)] }
    return "d"
}
function option(   r, k, n, i, s) {
    r = pick(30)
    if (r <= 8) {                      # a flag, short, long, cut short or clustered
        split("-z -s -p -q -v -h --empty --skip-hidden --porcelain --quiet --verbose --help --e --s --p --qu --v --dry-run --yes -D -i -L --delete --link --interactive --del --li --in -zs -qv -pz -sv -vz -zsv -x --x --nothing --dry --ye --ha --he -", k, " ")
        return k[pick(44)]
    }
    if (r <= 12) { split("-m --min-size --min --m", k, " "); n = k[pick(4)]; return n (n == "-m" && rand() < 0.5 ? "" : (rand() < 0.5 ? "=" : " ")) value("size") }
    if (r <= 15) { split("-n --name --na", k, " "); n = k[pick(3)]; return n (rand() < 0.5 && n != "-n" ? "=" : " ") value("glob") }
    if (r <= 18) { split("-d --depth --dep", k, " "); n = k[pick(3)]; return n (rand() < 0.5 && n != "-d" ? "=" : " ") value("num") }
    if (r <= 20) { split("-j --jobs", k, " "); n = k[pick(2)]; return n (rand() < 0.5 && n != "-j" ? "=" : " ") value("num") }
    if (r <= 22) { split("--hash --has", k, " "); n = k[pick(2)]; return n (rand() < 0.5 ? "=" : " ") value("hash") }
    if (r <= 24) { split("-k --keep --ke", k, " "); n = k[pick(3)]; return n (rand() < 0.5 && n != "-k" ? "=" : " ") value("keep") }
    if (r <= 26) {                     # -K, as many as 20 times
        split("-K --prefer --pref --prefer=", k, " "); n = k[pick(4)]
        s = ""
        for (i = pick(20); i > 0; i--)
            s = s (s == "" ? "" : " ") n (n ~ /=$/ ? "" : " ") "d"
        return s
    }
    if (r <= 27) return "--"
    if (r <= 28) { split("-m -n -d -j -k -K --min-size --name --hash --keep", k, " "); return k[pick(10)] }   # no value after it
    split("d d/sub d/a1 nothing d/link", k, " ")
    return k[pick(5)]
}
BEGIN {
    srand(seed)
    for (c = 0; c < count; c++) {
        line = ""
        for (n = pick(5) - 1; n > 0; n--)
            line = line " " option()
        if (rand() < 0.8)
            line = line " d"
        print line
    }
}' > sets

n=0
bad=0
linkbug=0
while IFS= read -r set; do
    n=$((n + 1))
    rm -rf run
    cp -a base run
    (cd run && setsid timeout 10 "$ND" -j 1 $set < /dev/null > ../nk.out 2> ../nk.err)
    ns=$?
    (cd base && timeout 10 "$JD" $set < /dev/null > ../jp.out 2> ../jp.err)
    js=$?
    if [ $ns = $js ] && cmp -s nk.out jp.out && cmp -s nk.err jp.err; then
        continue
    fi
    # what this version leaves out: nasmkit accepted the options, JP10 refuses
    if [ $js = 2 ] && [ $ns != 2 ] && [ ! -s jp.out ] \
       && { grep -qx 'dupes: -D, -i and -L are not in this version' jp.err \
            || grep -qx 'dupes: --hash sha256 is not in this version' jp.err; }; then
        continue
    fi
    # nasmkit's hard-link bug: the same but for "also named" lines, and
    # every one nasmkit shows, JP10 shows too
    if [ $ns = $js ] && cmp -s nk.err jp.err; then
        grep -v '^      also named ' nk.out > nk.rest
        grep -v '^      also named ' jp.out > jp.rest
        grep '^      also named ' nk.out > nk.links
        grep '^      also named ' jp.out > jp.links
        if cmp -s nk.rest jp.rest && ! grep -Fxvf jp.links nk.links > /dev/null; then
            linkbug=$((linkbug + 1))
            continue
        fi
    fi
    bad=$((bad + 1))
    echo "set $n:$set"
    echo "    nasmkit exit $ns, JP10 exit $js"
    diff nk.out jp.out | head -4 | sed 's/^/    /'
    diff nk.err jp.err | head -4 | sed 's/^/    /'
    [ $bad -ge 10 ] && break
done < sets
echo "$n sets, $bad different, $linkbug where only nasmkit's hard-link bug made a difference"
[ $bad = 0 ]

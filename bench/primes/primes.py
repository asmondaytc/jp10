# primes: how many primes there are below N, by a table and two loops
# (the sieve of Eratosthenes).  The same plain program as primes.j10 and
# primes.c, for the benchmark: plain loops, no slices or libraries.
#
#   python3 primes.py N
import sys

def main():
    if len(sys.argv) != 2:
        print("usage: primes N", file=sys.stderr)
        return 2
    n = int(sys.argv[1])
    if n < 2:
        print("primes: N must be a number of 2 or more", file=sys.stderr)
        return 2
    table = bytearray(n)            # every number starts as a prime
    i = 2
    while i * i < n:                # the multiples of each prime are not
        if table[i] == 0:
            j = i * i
            while j < n:
                table[j] = 1
                j += i
        i += 1
    count = 0                       # and the rest are counted
    j = 2
    while j < n:
        if table[j] == 0:
            count += 1
        j += 1
    print(count)
    return 0

sys.exit(main())

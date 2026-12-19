/*
 * hashagree.c - XXH64 in C, from the published description, for checking
 * the hash library (stage 9).  It shares no code with jp10, lib/hash.j10
 * or nasmkit.  Before anything else it checks itself against XXH64's
 * published values for "" and "abc".
 *
 *   hashagree DIR             writes DIR/hash.data (1000 bytes, every value
 *                             0 to 255 among them) and DIR/hash.want: one
 *                             line per length 0 to 1000, the hash of the
 *                             first LENGTH bytes in hex
 *   hashagree FILE --file     the hash of FILE, all of it, in hex
 *   hashagree FILE --first N  the hash of its first N bytes
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const uint64_t P1 = 11400714785074694791ULL;
static const uint64_t P2 = 14029467366897019727ULL;
static const uint64_t P3 = 1609587929392839161ULL;
static const uint64_t P4 = 9650029242287828579ULL;
static const uint64_t P5 = 2870177450012600261ULL;

static uint64_t rotl(uint64_t x, int r) { return (x << r) | (x >> (64 - r)); }

static uint64_t read64(const unsigned char *p)
{
    uint64_t v = 0;
    int k;
    for (k = 7; k >= 0; k--)
        v = (v << 8) | p[k];
    return v;
}

static uint64_t read32(const unsigned char *p)
{
    return (uint64_t)p[0] | (uint64_t)p[1] << 8 | (uint64_t)p[2] << 16 | (uint64_t)p[3] << 24;
}

static uint64_t round1(uint64_t acc, uint64_t input)
{
    acc += input * P2;
    acc = rotl(acc, 31);
    return acc * P1;
}

static uint64_t merge(uint64_t acc, uint64_t v)
{
    acc ^= round1(0, v);
    return acc * P1 + P4;
}

static uint64_t xxh64(const unsigned char *p, size_t n)
{
    const unsigned char *end = p + n;
    uint64_t h;

    if (n >= 32) {
        uint64_t v1 = P1 + P2, v2 = P2, v3 = 0, v4 = 0 - P1;
        while (end - p >= 32) {
            v1 = round1(v1, read64(p));
            v2 = round1(v2, read64(p + 8));
            v3 = round1(v3, read64(p + 16));
            v4 = round1(v4, read64(p + 24));
            p += 32;
        }
        h = rotl(v1, 1) + rotl(v2, 7) + rotl(v3, 12) + rotl(v4, 18);
        h = merge(h, v1);
        h = merge(h, v2);
        h = merge(h, v3);
        h = merge(h, v4);
    } else
        h = P5;
    h += (uint64_t)n;
    while (end - p >= 8) {
        h ^= round1(0, read64(p));
        h = rotl(h, 27) * P1 + P4;
        p += 8;
    }
    if (end - p >= 4) {
        h ^= read32(p) * P1;
        h = rotl(h, 23) * P2 + P3;
        p += 4;
    }
    while (p < end) {
        h ^= *p++ * P5;
        h = rotl(h, 11) * P1;
    }
    h ^= h >> 33;
    h *= P2;
    h ^= h >> 29;
    h *= P3;
    h ^= h >> 32;
    return h;
}

int main(int argc, char **argv)
{
    char path[1024];
    unsigned char data[1000];
    FILE *f;
    int k;

    if (xxh64((const unsigned char *)"", 0) != 0xEF46DB3751D8E999ULL
        || xxh64((const unsigned char *)"abc", 3) != 0x44BC2CF5AD770999ULL) {
        fprintf(stderr, "hashagree: XXH64 here does not give the published values\n");
        return 1;
    }
    if (argc == 2) {
        uint64_t s = 0x2545F4914F6CDD1DULL;
        for (k = 0; k < 1000; k++) {
            s ^= s >> 12;
            s ^= s << 25;
            s ^= s >> 27;
            data[k] = k < 256 ? (unsigned char)k : (unsigned char)((s * 2685821657736338717ULL) >> 56);
        }
        snprintf(path, sizeof path, "%s/hash.data", argv[1]);
        f = fopen(path, "wb");
        if (f == NULL || fwrite(data, 1, 1000, f) != 1000 || fclose(f) != 0) {
            fprintf(stderr, "hashagree: cannot write %s\n", path);
            return 1;
        }
        snprintf(path, sizeof path, "%s/hash.want", argv[1]);
        f = fopen(path, "w");
        if (f == NULL)
            return 1;
        for (k = 0; k <= 1000; k++)
            fprintf(f, "%016llx\n", (unsigned long long)xxh64(data, (size_t)k));
        fclose(f);
        return 0;
    }
    if (argc >= 3) {
        long first = argc == 4 && strcmp(argv[2], "--first") == 0 ? atol(argv[3]) : -1;
        unsigned char *all;
        long size;
        f = fopen(argv[1], "rb");
        if (f == NULL || fseek(f, 0, SEEK_END) != 0 || (size = ftell(f)) < 0)
            return 1;
        rewind(f);
        all = malloc((size_t)size + 1);
        if (all == NULL || fread(all, 1, (size_t)size, f) != (size_t)size)
            return 1;
        fclose(f);
        if (first >= 0 && first < size)
            size = first;
        printf("%016llx\n", (unsigned long long)xxh64(all, (size_t)size));
        return 0;
    }
    fprintf(stderr, "usage: hashagree DIR | hashagree FILE --file | hashagree FILE --first N\n");
    return 2;
}

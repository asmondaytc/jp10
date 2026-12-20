/*
 * sortagree.c - inputs for the sort library, and the answers C gives
 * (stage 9).  It shares no code with jp10 or lib/sort.j10.
 *
 *   sortagree DIR KIND N PATTERN SEED
 *
 * KIND is i64, u64, f64, text or rec.  PATTERN is random, sorted,
 * reversed, equal, few (four values), pipe (up, then down) or saw (runs of
 * 100 going up).  It writes DIR/sort.in and DIR/sort.want:
 *
 *   i64 u64 f64  in: N values of 8 bytes.  want: them in order.
 *   text         in: N texts, each ending in a zero byte.  want: the same,
 *                in order.
 *   rec          in: N, then N records of 40 bytes (id i64, i i32, u u32,
 *                s i64, x f64, t 8 bytes of 0), then N texts, the i-th
 *                record's, each ending in a zero byte.  want: N ids in
 *                order for each of 12 sorts: i as SORT_I32, u as SORT_U32,
 *                s as SORT_I64, s as SORT_U64, x as SORT_F64 and t (set by
 *                the program to point at the record's text) as SORT_TEXT,
 *                each rising and then with SORT_DOWN.
 *
 * The order: numbers by value; decimals by value with -0.0 = 0.0 and not
 * a number last, both ways; texts byte by byte, unsigned.  Equal items
 * keep their order: qsort is not stable, so the index breaks ties.  "down"
 * is largest first, still keeping equal items in order and not a number
 * still last.
 */
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint64_t seed;

static uint64_t rnd(void)
{
    seed ^= seed >> 12;
    seed ^= seed << 25;
    seed ^= seed >> 27;
    return seed * 2685821657736338717ULL;
}

struct rec {
    int64_t id;
    int32_t i;
    uint32_t u;
    int64_t s;
    double x;
    uint64_t t;
};

static int kind;            /* 1 i32 2 u32 3 i64 4 u64 5 f64 6 text */
static int down;
static struct rec *recs;
static char **texts;
static int64_t *ivals;
static uint64_t *uvals;
static double *fvals;

/* -1, 0, 1 for a against b in the rising order; not a number is handled
   by the caller */
static int cmp_f64(double a, double b)
{
    return a < b ? -1 : a > b ? 1 : 0;
}

/* -1, 0, 1 for items a and b by one key: kind and down */
static int compare_one(long a, long b)
{
    int c = 0;

    switch (kind) {
    case 1: c = recs[a].i < recs[b].i ? -1 : recs[a].i > recs[b].i; break;
    case 2: c = recs[a].u < recs[b].u ? -1 : recs[a].u > recs[b].u; break;
    case 3: c = recs[a].s < recs[b].s ? -1 : recs[a].s > recs[b].s; break;
    case 4: c = (uint64_t)recs[a].s < (uint64_t)recs[b].s ? -1
              : (uint64_t)recs[a].s > (uint64_t)recs[b].s; break;
    case 5: {
        double x = recs[a].x, y = recs[b].x;
        if (isnan(x) || isnan(y)) {
            if (isnan(x) && isnan(y)) c = 0;
            else return isnan(x) ? 1 : -1;      /* last either way */
        } else
            c = cmp_f64(x, y);
        break;
    }
    case 6: c = strcmp(texts[a], texts[b]); c = c < 0 ? -1 : c > 0; break;
    case 13: c = ivals[a] < ivals[b] ? -1 : ivals[a] > ivals[b]; break;
    case 14: c = uvals[a] < uvals[b] ? -1 : uvals[a] > uvals[b]; break;
    case 15: {
        double x = fvals[a], y = fvals[b];
        if (isnan(x) || isnan(y)) {
            if (isnan(x) && isnan(y)) c = 0;
            else return isnan(x) ? 1 : -1;
        } else
            c = cmp_f64(x, y);
        break;
    }
    }
    if (down)
        c = -c;
    return c;
}

/* the keys of a record sort: kind and down for each; the first decides */
static int nkeys;
static int keykind[3], keydown[3];

static int compare(const void *pa, const void *pb)
{
    long a = *(const long *)pa, b = *(const long *)pb;
    int c = 0;

    for (int i = 0; i < nkeys && c == 0; i++) {
        kind = keykind[i];
        down = keydown[i];
        c = compare_one(a, b);
    }
    if (c != 0)
        return c;
    return a < b ? -1 : a > b;          /* stable */
}

/* the value for item k of n under the pattern, from 0 to range-1 */
static uint64_t pattern_value(const char *pattern, long k, long n, uint64_t range)
{
    double step = (double)range / (double)(n + 1);   /* never 0, however large n */

    if (strcmp(pattern, "sorted") == 0)
        return (uint64_t)((double)k * step);
    if (strcmp(pattern, "reversed") == 0)
        return (uint64_t)((double)(n - k) * step);
    if (strcmp(pattern, "equal") == 0)
        return range / 2;
    if (strcmp(pattern, "few") == 0)
        return (rnd() % 4) * (range / 4);
    if (strcmp(pattern, "pipe") == 0)
        return (uint64_t)((double)(k < n / 2 ? k : n - k) * step);
    if (strcmp(pattern, "saw") == 0)
        return (uint64_t)(k % 100) * (range / 101);
    return rnd() % range;
}

static double decimal(const char *pattern, long k, long n)
{
    uint64_t r = rnd() % 16;

    if (strcmp(pattern, "random") == 0 && r < 4) {
        static const double odd[4] = { 0.0, -0.0, INFINITY, -INFINITY };
        return odd[r];
    }
    if (strcmp(pattern, "random") == 0 && r < 6) {
        uint64_t bits = 0x7FF8000000000000ULL | (rnd() & 0xFFFFF);   /* a numbered NaN */
        double d;
        if (r == 5)
            bits |= 0x8000000000000000ULL;
        memcpy(&d, &bits, 8);
        return d;
    }
    return ((double)pattern_value(pattern, k, n, 2000001) - 1000000.0) / 8.0;
}

static char *text(const char *pattern, long k, long n)
{
    static const char letters[] = "aab\x80\xff zZ";
    char *t = malloc(24);
    uint64_t v = pattern_value(pattern, k, n, 1000000);
    int len = (int)(rnd() % 6), j;

    if (strcmp(pattern, "random") != 0) {           /* the value, then a little */
        snprintf(t, 24, "%07llu", (unsigned long long)v);     /* in the same order */
        return t;
    }
    for (j = 0; j < len; j++)
        t[j] = letters[rnd() % (sizeof letters - 1)];
    t[len] = '\0';
    return t;
}

int main(int argc, char **argv)
{
    char path[1024];
    const char *what, *pattern;
    FILE *in, *want;
    long n, k, *order;

    if (argc != 6) {
        fprintf(stderr, "usage: sortagree DIR KIND N PATTERN SEED\n");
        return 2;
    }
    what = argv[2];
    n = atol(argv[3]);
    pattern = argv[4];
    seed = 0x9E3779B97F4A7C15ULL ^ (uint64_t)atol(argv[5]) * 0x100000001B3ULL;
    if (seed == 0)
        seed = 1;
    snprintf(path, sizeof path, "%s/sort.in", argv[1]);
    in = fopen(path, "wb");
    snprintf(path, sizeof path, "%s/sort.want", argv[1]);
    want = fopen(path, "wb");
    order = malloc((size_t)(n + 1) * sizeof *order);
    if (in == NULL || want == NULL || order == NULL) {
        fprintf(stderr, "sortagree: cannot write in %s\n", argv[1]);
        return 1;
    }
    for (k = 0; k < n; k++)
        order[k] = k;

    if (strcmp(what, "i64") == 0 || strcmp(what, "u64") == 0) {
        ivals = malloc((size_t)(n + 1) * 8);
        uvals = (uint64_t *)ivals;
        for (k = 0; k < n; k++)       /* across the whole range, both signs */
            uvals[k] = pattern_value(pattern, k, n, 1000003) * 18446000000000ULL;
        fwrite(ivals, 8, (size_t)n, in);
        nkeys = 1; keydown[0] = 0; keykind[0] = what[0] == 'i' ? 13 : 14;
        qsort(order, (size_t)n, sizeof *order, compare);
        for (k = 0; k < n; k++)
            fwrite(&ivals[order[k]], 8, 1, want);
    } else if (strcmp(what, "f64") == 0) {
        fvals = malloc((size_t)(n + 1) * 8);
        for (k = 0; k < n; k++)
            fvals[k] = decimal(pattern, k, n);
        fwrite(fvals, 8, (size_t)n, in);
        nkeys = 1; keydown[0] = 0; keykind[0] = 15;
        qsort(order, (size_t)n, sizeof *order, compare);
        for (k = 0; k < n; k++)
            fwrite(&fvals[order[k]], 8, 1, want);
    } else if (strcmp(what, "text") == 0) {
        texts = malloc((size_t)(n + 1) * sizeof *texts);
        for (k = 0; k < n; k++) {
            texts[k] = text(pattern, k, n);
            fwrite(texts[k], 1, strlen(texts[k]) + 1, in);
        }
        nkeys = 1; keydown[0] = 0; keykind[0] = 6;
        qsort(order, (size_t)n, sizeof *order, compare);
        for (k = 0; k < n; k++)
            fwrite(texts[order[k]], 1, strlen(texts[order[k]]) + 1, want);
    } else if (strcmp(what, "rec") == 0) {
        int64_t count = n;
        recs = calloc((size_t)(n + 1), sizeof *recs);
        texts = malloc((size_t)(n + 1) * sizeof *texts);
        for (k = 0; k < n; k++) {
            uint64_t v = pattern_value(pattern, k, n, 1000003);
            recs[k].id = k;
            recs[k].i = (int32_t)((int64_t)v * 4294 - 2147483647LL)     /* both signs */
                        - (int32_t)(rnd() % 2);
            recs[k].u = (uint32_t)(v * 4294);
            recs[k].s = (int64_t)(v * 18446000000000ULL);
            recs[k].x = decimal(pattern, k, n);
            texts[k] = text(pattern, k, n);
        }
        fwrite(&count, 8, 1, in);
        fwrite(recs, sizeof *recs, (size_t)n, in);
        for (k = 0; k < n; k++)
            fwrite(texts[k], 1, strlen(texts[k]) + 1, in);
        /* fields i u s(as i64) s(as u64) x t, each up then down; then
           several keys: u, i down; x down, t, s; t down, u */
        static const int multi[3][4][2] = {
            { {2, 0}, {1, 1} },
            { {5, 1}, {6, 0}, {3, 0} },
            { {6, 1}, {2, 0} } };
        static const int nmulti[3] = { 2, 3, 2 };
        for (int sort = 0; sort < 15; sort++) {
            if (sort < 12) {
                nkeys = 1;
                keykind[0] = sort / 2 + 1;
                keydown[0] = sort % 2;
            } else {
                nkeys = nmulti[sort - 12];
                for (int i = 0; i < nkeys; i++) {
                    keykind[i] = multi[sort - 12][i][0];
                    keydown[i] = multi[sort - 12][i][1];
                }
            }
            for (k = 0; k < n; k++)
                order[k] = k;
            qsort(order, (size_t)n, sizeof *order, compare);
            for (k = 0; k < n; k++)
                fwrite(&recs[order[k]].id, 8, 1, want);
        }
    } else {
        fprintf(stderr, "sortagree: no kind %s\n", what);
        return 2;
    }
    fclose(in);
    fclose(want);
    return 0;
}

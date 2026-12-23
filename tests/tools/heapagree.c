/*
 * heapagree.c - the heap and the arena against a model in C (stage 7).
 *
 *   heapagree DRIVER SEED COUNT [check|crowd]
 *
 * Writes COUNT random requests for tests/heapdrive.j10 (built as DRIVER),
 * runs it once on all of them, and checks every answer against a model:
 *
 *   - a size of 0 or less, or too big, gives 0, and a failed resize
 *     leaves the piece as it was
 *   - every piece starts at a multiple of 16, and never overlaps another
 *     piece in use, of the heap or the arena
 *   - what was written in a piece is still there when it is resized,
 *     looked at or freed: the driver counts the wrong bytes
 *   - heap_size gives the size asked for
 *   - guard bytes surround each piece: the check number in front, and
 *     GUARD bytes after (not read in a --check build, where the page
 *     after the piece cannot be touched)
 *   - in a --check build ("check"), new pieces hold junk; "crowd" is one
 *     too, where so many pieces are in use first that these share blocks
 *   - at the end nothing is in use, and in a normal build every byte is
 *     given back to the system
 *
 * It prints one line, "pass ..." or "FAIL ...", and exits with 0 or 1.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MAXID 8192
#define HEAP_USED  0x4A50313055534544ULL     /* "JP10USED" */
#define ARENA_USED 0x4A50313041524E41ULL     /* "JP10ARNA" */
#define GUARDS     0xFDFDFDFDFDFDFDFDULL

typedef struct { long long op, id, size; } Req;
typedef struct { unsigned long long a, b, c, d; } Res;

/* The model: each piece number, its size, where it is, and whose. */
typedef struct {
    int live;           /* 0 free, 1 heap, 2 arena */
    long long size;
    unsigned long long at;
} Piece;

static Piece piece[MAXID];
static Req *reqs;
static int nreq, maxreq;
static unsigned long long rnd_state;

static unsigned long long rnd(void)
{
    rnd_state ^= rnd_state << 13;
    rnd_state ^= rnd_state >> 7;
    rnd_state ^= rnd_state << 17;
    return rnd_state;
}

static void add(long long op, long long id, long long size)
{
    if (nreq == maxreq) {
        maxreq = maxreq ? maxreq * 2 : 1024;
        reqs = realloc(reqs, (size_t)maxreq * sizeof *reqs);
        if (reqs == NULL) {
            perror("heapagree");
            exit(2);
        }
    }
    reqs[nreq].op = op;
    reqs[nreq].id = id;
    reqs[nreq].size = size;
    nreq++;
}

/* A size: mostly small, some larger, now and then a multiple of 16. */
static long long some_size(void)
{
    unsigned long long r = rnd() % 1000;
    long long s;

    if (r < 700)
        s = 1 + (long long)(rnd() % 256);
    else if (r < 900)
        s = 257 + (long long)(rnd() % 8000);
    else if (r < 985)
        s = 8193 + (long long)(rnd() % 100000);
    else
        s = 100001 + (long long)(rnd() % 1000000);
    if (rnd() % 5 == 0)
        s = (s + 15) & ~15LL;
    return s;
}

/* A size that must fail. */
static long long bad_size(void)
{
    switch (rnd() % 4) {
    case 0: return 0;
    case 1: return -1 - (long long)(rnd() % 1000);
    case 2: return 0x7FFFFFFFFFFFFFF0LL;
    default: return 0x400000000001LL;     /* just above 64 TiB */
    }
}

/* Write the requests: the model only decides which piece numbers are
 * free; where pieces go comes from the answers. */
static void make_requests(int count, int check)
{
    int heap_live = 0, arena_live = 0, id;
    int sim[MAXID];
    long long sim_size[MAXID];          /* an arena piece's size */

    memset(sim, 0, sizeof sim);
    add(0, 0, check);
    add(6, 0, 65536);                   /* arena_init */
    while (nreq < count) {
        unsigned long long r = rnd() % 1000;

        if (r < 380 || heap_live < 4) {             /* heap_alloc */
            id = -1;
            if (heap_live + arena_live < 2000) {
                int t;

                for (t = 0; t < 64 && id < 0; t++) {
                    int c = (int)(rnd() % MAXID);

                    if (sim[c] == 0)
                        id = c;
                }
            }
            if (id < 0)
                continue;
            if (rnd() % 50 == 0) {
                add(1, id, bad_size());
                continue;
            }
            add(1, id, some_size());
            sim[id] = 1;
            heap_live++;
        } else if (r < 580) {                       /* heap_resize */
            int t;

            id = -1;
            for (t = 0; t < 64 && id < 0; t++) {
                int c = (int)(rnd() % MAXID);

                if (sim[c] == 1)
                    id = c;
            }
            if (id < 0)
                continue;
            add(2, id, rnd() % 40 == 0 ? bad_size() : some_size());
        } else if (r < 880) {                       /* heap_free */
            int t;

            id = -1;
            for (t = 0; t < 64 && id < 0; t++) {
                int c = (int)(rnd() % MAXID);

                if (sim[c] == 1)
                    id = c;
            }
            if (id < 0)
                continue;
            add(3, id, 0);
            sim[id] = 0;
            heap_live--;
        } else if (r < 920) {                       /* heap_size */
            int t;

            id = -1;
            for (t = 0; t < 64 && id < 0; t++) {
                int c = (int)(rnd() % MAXID);

                if (sim[c] == 1)
                    id = c;
            }
            if (id >= 0)
                add(4, id, 0);
        } else if (r < 985) {                       /* arena_alloc */
            int t;

            id = -1;
            for (t = 0; t < 64 && id < 0; t++) {
                int c = (int)(rnd() % MAXID);

                if (sim[c] == 0)
                    id = c;
            }
            if (id < 0 || heap_live + arena_live >= 2000)
                continue;
            if (rnd() % 50 == 0) {
                add(7, id, bad_size());
                continue;
            }
            sim_size[id] = some_size() % 20000 + 1;
            add(7, id, sim_size[id]);
            sim[id] = 2;
            arena_live++;
        } else if (r < 995) {                       /* look at an arena piece */
            int t;

            id = -1;
            for (t = 0; t < 64 && id < 0; t++) {
                int c = (int)(rnd() % MAXID);

                if (sim[c] == 2)
                    id = c;
            }
            if (id >= 0)
                add(8, id, sim_size[id]);
        } else {                                    /* arena_reset */
            int k;

            add(9, 0, 0);
            for (k = 0; k < MAXID; k++)
                if (sim[k] == 2)
                    sim[k] = 0;
            arena_live = 0;
        }
    }
    /* Everything back. */
    for (id = 0; id < MAXID; id++)
        if (sim[id] == 1)
            add(3, id, 0);
    add(10, 0, 0);
    add(5, 0, 0);
}

static int fail(int i, const char *what, unsigned long long got, unsigned long long want)
{
    printf("FAIL request %d (op %lld, piece %lld, size %lld): %s: got %#llx, want %#llx\n",
           i, reqs[i].op, reqs[i].id, reqs[i].size, what, got, want);
    return 1;
}

/* A new piece: aligned, not overlapping one in use, with its guards. */
static int new_piece(int i, const Res *r, int kind, int check, int self)
{
    long long size = reqs[i].size;
    int k;

    if (r->a == 0)
        return fail(i, "no piece for a good size", 0, 1);
    if (r->a % 16 != 0)
        return fail(i, "a piece that does not start at a multiple of 16", r->a, 0);
    if (r->b != (kind == 2 ? ARENA_USED : HEAP_USED))
        return fail(i, "the check number in front of the piece", r->b,
                    kind == 2 ? ARENA_USED : HEAP_USED);
    if ((kind == 2 || !check) && r->c != GUARDS)
        return fail(i, "the 8 guard bytes after the piece", r->c, GUARDS);
    if (check && reqs[i].op != 2 && r->d != 0)
        return fail(i, "bytes of a new piece that are not junk", r->d, 0);
    for (k = 0; k < MAXID; k++) {
        const Piece *p = &piece[k];

        if (!p->live || k == self)
            continue;
        if (r->a < p->at + (unsigned long long)p->size
            && p->at < r->a + (unsigned long long)size)
            return fail(i, "a piece that overlaps another one in use", r->a, p->at);
    }
    return 0;
}

int main(int argc, char **argv)
{
    const char *driver;
    int count, check, i, failed = 0;
    int allocs = 0, resizes = 0, frees = 0, arenas = 0;
    char cmd[4096];
    FILE *f;
    Res *res;

    if (argc != 4 && argc != 5) {
        fprintf(stderr, "usage: heapagree DRIVER SEED COUNT [check|crowd]\n");
        return 2;
    }
    driver = argv[1];
    rnd_state = strtoull(argv[2], NULL, 10) * 2654435761ULL + 88172645463325252ULL;
    count = atoi(argv[3]);
    check = argc != 5 ? 0 : strcmp(argv[4], "check") == 0 ? 1 : strcmp(argv[4], "crowd") == 0 ? 2 : -1;
    if (check < 0) {
        fprintf(stderr, "heapagree: %s is not check or crowd\n", argv[4]);
        return 2;
    }

    make_requests(count, check);
    f = fopen("heapagree.req", "wb");
    if (f == NULL || fwrite(reqs, sizeof *reqs, (size_t)nreq, f) != (size_t)nreq
        || fclose(f) != 0) {
        perror("heapagree.req");
        return 2;
    }
    snprintf(cmd, sizeof cmd, "'%s' < heapagree.req > heapagree.res", driver);
    if (system(cmd) != 0) {
        printf("FAIL the driver did not finish: %s\n", cmd);
        return 1;
    }
    res = malloc((size_t)nreq * sizeof *res + 1);
    f = fopen("heapagree.res", "rb");
    if (f == NULL || res == NULL || fread(res, sizeof *res, (size_t)nreq, f) != (size_t)nreq) {
        printf("FAIL the driver gave too few answers\n");
        return 1;
    }
    fclose(f);

    for (i = 0; i < nreq && !failed; i++) {
        const Req *q = &reqs[i];
        const Res *r = &res[i];
        Piece *p = &piece[q->id];
        int good = q->size > 0 && q->size < 0x400000000000LL;

        switch (q->op) {
        case 1:
        case 7:
            if (!good) {
                if (r->a != 0)
                    failed = fail(i, "a piece for a bad size", r->a, 0);
                break;
            }
            failed = new_piece(i, r, q->op == 1 ? 1 : 2, check, -1);
            p->live = q->op == 1 ? 1 : 2;
            p->size = q->size;
            p->at = r->a;
            if (q->op == 1)
                allocs++;
            else
                arenas++;
            break;
        case 2:
            resizes++;
            if (!good) {
                if (r->a != 0)
                    failed = fail(i, "a resize to a bad size that worked", r->a, 0);
                break;
            }
            failed = new_piece(i, r, 1, check, (int)q->id);
            if (!failed && r->d != 0)
                failed = fail(i, "bytes lost when the piece was resized", r->d, 0);
            p->size = q->size;
            p->at = r->a;
            break;
        case 3:
            frees++;
            if ((long long)r->a != p->size)
                failed = fail(i, "heap_size before the free", r->a, (unsigned long long)p->size);
            else if (r->d != 0)
                failed = fail(i, "bytes changed in a piece before it was freed", r->d, 0);
            p->live = 0;
            break;
        case 4:
            if ((long long)r->a != p->size)
                failed = fail(i, "heap_size", r->a, (unsigned long long)p->size);
            break;
        case 6:
            if (r->a != 0)
                failed = fail(i, "arena_init", r->a, 0);
            break;
        case 8:
            if (r->d != 0)
                failed = fail(i, "bytes changed in an arena piece", r->d, 0);
            break;
        case 9:
        case 10: {
            int k;

            if (q->op == 10 && (r->a != 0 || r->b != 0))
                failed = fail(i, "arena_free: its status, and what it still holds", r->a | r->b, 0);
            for (k = 0; k < MAXID; k++)
                if (piece[k].live == 2)
                    piece[k].live = 0;
            break;
        }
        case 5:
            if (r->a != 0)
                failed = fail(i, "pieces in use at the end", r->a, 0);
            else if (!check && r->b != 0)
                failed = fail(i, "bytes still held from the system at the end", r->b, 0);
            break;
        default:
            break;
        }
    }
    remove("heapagree.req");
    remove("heapagree.res");
    if (failed)
        return 1;
    printf("pass %d requests: %d heap pieces, %d resizes, %d frees, %d arena pieces\n",
           nreq, allocs, resizes, frees, arenas);
    return 0;
}

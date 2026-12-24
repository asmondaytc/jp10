/* ringagree.c - the ring of lines, and lines packed and unpacked, against a model
 *
 *   ringagree ring DRIVER SEED COUNT [short]
 *           COUNT random requests for tests/jpterm/ringdrive.j10, built as
 *           DRIVER, with limits from nothing to 40 blocks: which lines are
 *           there, every byte of them, their numbers, and the memory.  short:
 *           the driver has too little memory, so more lines may be gone
 *   ringagree lines DRIVER SEED COUNT
 *           COUNT random rows of cells, packed and unpacked again to another
 *           width: every cell, and how many bytes the packed line took
 *
 * The model of the ring has whole blocks too, as what is dropped goes by the
 * block; it knows lines by their length and seed only.  One line is printed,
 * "pass ..." or "FAIL ...".
 */
#define _DEFAULT_SOURCE
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

typedef long long i64;
enum { BLOCK = 131072, ROOM = BLOCK - 32, LONGEST = ROOM - 4, MANY = 4000000 };

static unsigned long long state;
static int any(int k)
{
    state = state * 6364136223846793005ULL + 1442695040888963407ULL;
    return (int) ((state >> 33) % (unsigned) k);
}

static int to, from;                                    /* the driver's input and output */
static pid_t child;
static void fail(const char *what, i64 a, i64 b)
{
    printf("FAIL %s (%lld, and not %lld)\n", what, a, b);
    exit(1);
}
static void put(const void *p, size_t n)
{
    const char *c = p;
    while (n) {
        ssize_t r = write(to, c, n);
        if (r <= 0) fail("the driver takes requests", r, (i64) n);
        c += r;
        n -= (size_t) r;
    }
}
static void get(void *p, size_t n)
{
    char *c = p;
    while (n) {
        ssize_t r = read(from, c, n);
        if (r <= 0) fail("the driver answers", r, (i64) n);
        c += r;
        n -= (size_t) r;
    }
}
static void ask(i64 op, i64 a, i64 b)
{
    i64 r[3];
    r[0] = op;
    r[1] = a;
    r[2] = b;
    put(r, sizeof r);
}
static void run(const char *driver)
{
    int in[2], out[2];
    if (pipe(in) || pipe(out)) exit(2);
    signal(SIGPIPE, SIG_IGN);
    child = fork();
    if (child == 0) {
        dup2(in[0], 0);
        dup2(out[1], 1);
        close(in[0]); close(in[1]); close(out[0]); close(out[1]);
        execl(driver, driver, (char *) NULL);
        _exit(127);
    }
    close(in[0]);
    close(out[1]);
    to = in[1];
    from = out[0];
}
static void over(void)
{
    int status;
    close(to);
    if (waitpid(child, &status, 0) != child || status != 0) fail("the driver ends well", status, 0);
}

/* the ring */
static int *sizes;                                      /* of each line, by number */
static unsigned char *seeds;
static i64 first, next_;
static struct { i64 first; i64 used; } blocks[64];
static int nblocks, most;
static i64 dropped;

static void look(i64 number)
{
    static unsigned char bytes[BLOCK];
    i64 size, k;
    ask(2, number, 0);
    get(&size, sizeof size);
    if (number < first || number >= next_) {
        if (size != -1) fail("a line that is not there is not given", size, -1);
        return;
    }
    if (size != sizes[number]) fail("a line is as long as it was", size, sizes[number]);
    get(bytes, (size_t) size);
    for (k = 0; k < size; k++)
        if (bytes[k] != (unsigned char) (seeds[number] + 7 * k)) fail("a line's bytes are as they were", bytes[k], (unsigned char) (seeds[number] + 7 * k));
}
static void check(int tight)
{
    i64 r[3];
    ask(5, 0, 0);
    get(r, sizeof r);
    if (r[1] != next_) fail("the next line's number", r[1], next_);
    if (r[2] > (i64) most * BLOCK) fail("no more memory than it may have", r[2], (i64) most * BLOCK);
    if (tight) {
        if (r[0] < first || r[0] > next_) fail("the first line, with little memory", r[0], first);
        if (r[0] > first) dropped++;
        first = r[0];
        return;
    }
    if (r[0] != first) fail("the first line's number", r[0], first);
    if (r[2] != (i64) nblocks * BLOCK) fail("the memory it has", r[2], (i64) nblocks * BLOCK);
}
static void add(int size)
{
    int seed = any(256), takes = 4 + (size + 3) / 4 * 4;
    ask(1, size, seed);
    sizes[next_] = size;
    seeds[next_] = (unsigned char) seed;
    if (most == 0) { first = ++next_; return; }
    if (nblocks == 0 || blocks[nblocks - 1].used + takes > ROOM) {
        if (nblocks == most) {
            memmove(blocks, blocks + 1, sizeof *blocks * (size_t) --nblocks);
            first = nblocks ? blocks[0].first : next_;
        }
        blocks[nblocks].first = next_;
        blocks[nblocks++].used = 0;
    }
    blocks[nblocks - 1].used += takes;
    next_++;
}
static void cut(i64 n)
{
    i64 at, k;
    ask(3, n, 0);
    if (n <= 0) return;
    at = next_ - n;
    if (at <= first) {
        if (at < first) at = first;
        nblocks = 0;
        first = next_ = at;
        return;
    }
    next_ = at;
    while (blocks[nblocks - 1].first >= at) nblocks--;
    blocks[nblocks - 1].used = 0;
    for (k = blocks[nblocks - 1].first; k < at; k++) blocks[nblocks - 1].used += 4 + (sizes[k] + 3) / 4 * 4;
}
static int some_size(void)
{
    switch (any(12)) {
        case 0: return 0;
        case 1: return any(5);
        case 2: return any(4000);
        case 3: return any(3) ? any(20000) : LONGEST - any(3) * any(3);
        default: return any(120);
    }
}
static void ring(int count, int tight)
{
    i64 k, r, seen = 0;
    int j;
    sizes = malloc(MANY * sizeof *sizes);
    seeds = malloc(MANY);
    if (sizes == NULL || seeds == NULL) fail("memory for the model itself", 0, 1);
    while (count > 0) {
        i64 limit = any(5) ? (i64) (1 + any(40)) * BLOCK + any(BLOCK) : any(3) * (i64) any(BLOCK);
        int steps = 200 + any(3000);
        if (tight) limit = 40 * (i64) BLOCK;
        most = limit <= 0 ? 0 : limit < BLOCK ? 1 : (int) (limit / BLOCK);
        first = next_ = 0;
        nblocks = 0;
        ask(0, limit, 0);
        get(&r, sizeof r);
        if (r != 0) fail("ring_start", r, 0);
        for (j = 0; j < steps && count > 0; j++, count--) {
            int what = any(100);
            if (what < 70) {
                int many = any(8) ? 1 + any(4) : any(1500);
                while (many-- > 0) add(some_size() % (many > 20 ? 200 : BLOCK));
            } else if (what < 90) {
                if (tight) check(tight);
                k = any(6) ? first + (next_ > first ? ((i64) any(1 << 30) * 4 + any(4)) % (next_ - first) : 0) : first - 2 + any(4);
                for (r = any(4) ? 1 : any(300); r > 0; r--) look(k++);      /* and those after it */
                seen++;
            } else if (what < 93 && !tight) cut(any(3) ? any(40) : any((int) (next_ - first) + 3));
            else if (what < 94 && any(4) == 0) {
                ask(4, 0, 0);
                first = next_;
                nblocks = 0;
            } else check(tight);
        }
        check(tight);
        for (k = first; k < next_; k += 1 + any(9)) look(k);
        ask(6, 0, 0);
        get(&r, sizeof r);
        if (r != 0) fail("all memory goes back", r, 0);
    }
    over();
    if (tight && dropped == 0) fail("there was too little memory", 0, 1);
    printf("pass %lld looks, each line as the model has it\n", seen);
}

/* lines */
struct cell { unsigned ch, fore, back, style; };
enum { WIDE = 256, TAIL = 512, JOINED = 1024, SKIP = 2048 };
static unsigned some_letter(void)
{
    static const unsigned edges[] = { ' ', '~', 0x80, 0x7FF, 0x800, 0xFFFF, 0x10000, 0x10FFFF, 0x3FFFF, 0x40000 };
    switch (any(8)) {
        case 0: return edges[any(10)];
        case 1: return 0xA0 + (unsigned) any(0x700);
        case 2: return 0x2500 + (unsigned) any(0x100);
        case 3: return 0x1F600 + (unsigned) any(60);
        default: return ' ' + (unsigned) any(95);
    }
}
static unsigned some_color(void) { return any(3) ? 0 : any(2) ? 0x1000000u + (unsigned) any(256) : 0x2000000u + (unsigned) any(0x1000000); }
static void rows(int count)
{
    static struct cell row[1000], got[1000], want[1000];
    static const struct cell nothing = { ' ', 0, 0, 0 };
    int done;
    for (done = 0; done < count; done++) {
        int cols = any(20) ? 1 + any(any(3) ? 100 : 1000) : 1000, wide = any(3) ? cols : 1 + any(1000), k, n, busy = any(4), bytes = 4;
        struct cell look = nothing, so = nothing;
        unsigned marks = 0;
        i64 r[3];
        for (k = 0; k < cols; k++) {
            if (any(busy == 3 ? 1 : busy == 2 ? 4 : 30) == 0 && busy) {
                look.fore = some_color();
                look.back = some_color();
                look.style = any(2) ? 0 : (unsigned) any(256);
            }
            row[k] = look;
            row[k].ch = some_letter();
            if (any(10) == 0 && k + 1 < cols) {
                row[k].ch = 0x4E00 + (unsigned) any(1000);
                row[k].style |= WIDE;
                k++;
                row[k] = look;
                row[k].ch = 0;
                row[k].style |= TAIL;
            }
        }
        if (any(3)) for (k = any(cols + 1); k < cols; k++) {        /* nothing at the end, or only a colour */
            if (row[k].style & TAIL) row[k - 1] = nothing;
            row[k] = nothing;
            if (any(200) == 0) row[k].back = some_color();
            if (any(4) == 0) row[k].ch = 0;
            if (any(6) == 0) row[k].fore = some_color();
        }
        if (any(4) == 0) { marks = JOINED; if (any(3) == 0 && !(row[cols - 1].style & TAIL)) { row[cols - 1] = nothing; marks |= SKIP; } }
        row[cols - 1].style |= marks;
        ask(7, cols, wide);
        put(row, sizeof *row * (size_t) cols);
        get(r, sizeof r);
        get(got, sizeof *got * (size_t) wide);
        row[cols - 1].style &= ~marks;
        n = cols;                                       /* what cannot be seen at the end is not kept */
        if (!marks) while (n && (row[n - 1].ch == 0 || row[n - 1].ch == ' ') && !row[n - 1].back && !row[n - 1].style) n--;
        for (k = 0; k < n; k++) {
            unsigned c = row[k].ch ? row[k].ch : ' ';
            if (row[k].style & TAIL) continue;
            bytes += c < 0x80 ? 1 : c < 0x800 ? 2 : c < 0x10000 ? 3 : 4;
            if (row[k].fore != so.fore || row[k].back != so.back || row[k].style != so.style) bytes += 12;
            so = row[k];
        }
        for (k = 0; k < wide; k++) {
            want[k] = k < n ? row[k] : nothing;
            if (k < n && !want[k].ch && !(want[k].style & TAIL)) want[k].ch = ' ';
        }
        if (n > wide && (want[wide - 1].style & WIDE)) { want[wide - 1].ch = ' '; want[wide - 1].style = 0; }
        if (r[0] != bytes) fail("how many bytes a line takes", r[0], bytes);
        if (r[1] != n) fail("how many cells a line has", r[1], n);
        if (r[2] != (i64) marks) fail("a line's marks", r[2], marks);
        for (k = 0; k < wide; k++) if (memcmp(got + k, want + k, sizeof *got)) {
            printf("FAIL line %d, %d columns of %d, cell %d is %X %X %X %X, and not %X %X %X %X\n", done, wide, cols, k,
                got[k].ch, got[k].fore, got[k].back, got[k].style, want[k].ch, want[k].fore, want[k].back, want[k].style);
            exit(1);
        }
    }
    over();
    printf("pass %d lines there and back\n", done);
}

int main(int argc, char **argv)
{
    if (argc < 5) { fprintf(stderr, "usage: ringagree ring|lines DRIVER SEED COUNT [short]\n"); return 2; }
    state = strtoull(argv[3], NULL, 0);
    run(argv[2]);
    if (!strcmp(argv[1], "ring")) ring(atoi(argv[4]), argc > 5);
    else rows(atoi(argv[4]));
    return 0;
}

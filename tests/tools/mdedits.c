/*
 * mdedits.c - is a text that is changed a little at a time what it would be
 * read afresh? (stage 11, apps/mdedit/mdlive.j10)
 *
 *   mdedits write SEED TEXTS FILE      what liverun is to do
 *   mdedits check SEED TEXTS OUTPUT    what it printed
 *   mdedits grow LIVERUN FILE          what a letter costs in a long text
 *
 * Each text is made of pieces of markdown, then changed again and again:
 * something put in, something taken out, now and then a lot.  This keeps
 * the letters itself, and two texts with a look for each byte, as GTK does:
 * what is put in looks like nothing known.  After every few changes, what
 * liverun says to change is done to them, and nothing else; then both must
 * be, to the byte and the look, what liverun prints for the whole text read
 * afresh (which tests/tools/mdlooks holds against a model of its own).
 * check makes the same changes as write, from the same seed.
 *
 * grow has liverun type letters into 10 KB and into 1 MB of text, and is
 * wrong when one costs much more in the long text: it has to depend on what
 * is changed, not on how long the rest is.  FILE is for what liverun does.
 */
#define _POSIX_C_SOURCE 200809L
#define _DEFAULT_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <unistd.h>

#define MOST 60000
#define UNKNOWN 0xFFFFFFFFu

static unsigned long long state;

static unsigned rnd(unsigned n)
{
    state ^= state << 13;
    state ^= state >> 7;
    state ^= state << 17;
    return (unsigned)((state >> 20) % n);
}

typedef struct {
    unsigned char s[MOST];
    unsigned look[MOST];
    int n;
} Shown;

static Shown text, preview, all, want;
static long place_src[MOST], place_at[MOST];
static long link_from[MOST], link_upto[MOST];
static char link_to[2000][300];
static FILE *f;
static int checking, nplaces, nlinks, text_no;
static long npairs, nrefresh, nblocks, nfound, restyled, total;

static const char *const pieces[] = {
    "word", "two words", "é", "a ü b", " ", "  ", "    ", "\t", "\n", "\n", "\n\n", "\n\n", "\n\n",
    "\n\n\n", "\r\n", "\r\n\r\n", "\r", "\n \t\n", "# ", "\n\n# One", "## two\n", "- ", "\n- a", "\n- a\n- b\n",
    "\n  - in", "* c", "1. ", "\n1. one\n2. two\n", "7) x", "> ", "\n> q", ">\n", "\n>\n\n", "```", "\n```\n", "\n```c\nint x;\n\ny\n```\n",
    "~~~\n", "$$", "\n$$\na^2\n$$\n", "$x$", "$", "`", "``", "`c`", "**", "**b**", "*", "*i*", "_", "__",
    "[t](http://a/b)", "[", "](u)", "]", "(", "\\", "\\*", "|", "\na | b\n--|:-:\nc | d\n", "|--|", "\n---\n",
    "***\n", "---", "-", "\n\npara one\nstill one\n\npara two\n\n", "http://x.y", "[one](a) [two](b) [three](c)", "\n\n[a link](http://c/d) and [é](e)\n\n", "\xEF\xBB\xBF", "\xEF\xBC\x81", "x\n\n- l\n\n  more\n\nend\n\n"
};
#define NPIECES ((int)(sizeof pieces / sizeof pieces[0]))

static void die(const char *what)
{
    int i;

    printf("text %d, after %ld times: %s\n--- the text\n", text_no, nrefresh, what);
    for (i = 0; i < text.n && i < 1500; i++)
        putchar(text.s[i]);
    printf("\n---\n");
    exit(1);
}

static int letters(const unsigned char *s, int from, int upto)
{
    int n = 0;

    for (; from < upto; from++)
        n += (s[from] & 0xC0) != 0x80;
    return n;
}

static int byte_of(const Shown *t, long letter)
{
    int i;

    for (i = 0; i < t->n; i++)
        if ((t->s[i] & 0xC0) != 0x80 && letter-- == 0)
            break;
    return i;
}

static void put(Shown *t, int at, const unsigned char *s, const unsigned *look, int n)
{
    int i;

    if (t->n + n > MOST)
        die("too long for mdedits");
    memmove(t->s + at + n, t->s + at, (size_t)(t->n - at));
    memmove(t->look + at + n, t->look + at, (size_t)(t->n - at) * sizeof(unsigned));
    memcpy(t->s + at, s, (size_t)n);
    for (i = 0; i < n; i++)
        t->look[at + i] = look != NULL ? look[i] : UNKNOWN;
    t->n += n;
}

static void take(Shown *t, int at, int n)
{
    memmove(t->s + at, t->s + at + n, (size_t)(t->n - at - n));
    memmove(t->look + at, t->look + at + n, (size_t)(t->n - at - n) * sizeof(unsigned));
    t->n -= n;
}

static void insert(int at, const char *s)
{
    int n = (int)strlen(s);

    if (!checking)
        fprintf(f, "i %d %d\n%s\n", letters(text.s, 0, at), n, s);
    put(&text, at, (const unsigned char *)s, NULL, n);
}

static void delete(int at, int upto)
{
    if (!checking)
        fprintf(f, "d %d %d\n", letters(text.s, 0, at), letters(text.s, at, upto));
    take(&text, at, upto - at);
}

/* A place where a letter starts, sometimes where a line does. */
static int some_place(void)
{
    int k = (int)rnd((unsigned)text.n + 1), i;

    while (k > 0 && k < text.n && (text.s[k] & 0xC0) == 0x80)
        k--;
    if (rnd(3) == 0) {
        for (i = k; i > 0 && text.s[i - 1] != '\n'; i--)
            ;
        k = i;
    }
    return k;
}

static void change(void)
{
    int at = some_place(), upto, k;

    if (text.n > 0 && rnd(5) < 2) {
        k = rnd(12) == 0 ? (int)rnd((unsigned)text.n + 1) : 1 + (int)rnd(6);
        upto = at + k;
        if (rnd(8) == 0)        /* a whole line */
            for (upto = at; upto < text.n && text.s[upto++] != '\n';)
                ;
        if (upto > text.n)
            upto = text.n;
        while (upto < text.n && (text.s[upto] & 0xC0) == 0x80)
            upto++;
        if (upto > at)
            delete(at, upto);
        return;
    }
    if (text.n < 4000)
        insert(at, pieces[rnd((unsigned)NPIECES)]);
}

static void line(const char *form, long *a, long *b, long *c)
{
    char buf[400];
    long x = 0, y = 0, z = 0;
    int got, want_got = (a != NULL) + (b != NULL) + (c != NULL);

    if (fgets(buf, sizeof buf, f) == NULL)
        die("the output ends");
    got = sscanf(buf, form, &x, &y, &z);
    if (got != want_got) {
        printf("liverun printed: %s", buf);
        die(form);
    }
    if (a != NULL) *a = x;
    if (b != NULL) *b = y;
    if (c != NULL) *c = z;
}

static void looks(unsigned *look, long n)
{
    long i;

    for (i = 0; i < n; i++)
        if (fscanf(f, "%u", &look[i]) != 1)
            die("a look is missing");
    while ((i = getc(f)) == ' ')
        ;
    if (i != '\n')
        die("too many looks");
}

static void raw(unsigned char *s, long n)
{
    if (n < 0 || n > MOST || fread(s, 1, (size_t)n, f) != (size_t)n || getc(f) != '\n')
        die("a text is missing");
}

static void same(const Shown *a, const Shown *b, const char *what)
{
    int i;
    char said[200];

    if (a->n != b->n || memcmp(a->s, b->s, (size_t)a->n) != 0) {
        printf("--- it would show\n%.*s\n--- read afresh\n%.*s\n", a->n, a->s, b->n, b->s);
        sprintf(said, "the %s is another one than read afresh", what);
        die(said);
    }
    for (i = 0; i < a->n; i++)
        if (a->look[i] != b->look[i]) {
            sprintf(said, "byte %d of the %s looks like %x, and like %x read afresh", i, what,
                    a->look[i], b->look[i]);
            die(said);
        }
}

static int line_of(const Shown *t, long letter)
{
    int i, n = 0, upto = byte_of(t, letter);

    for (i = 0; i < upto; i++)
        n += t->s[i] == '\n';
    return n;
}

/* The end of the line some letter is in. */
static long line_end(const Shown *t, long letter)
{
    int k = byte_of(t, letter);

    while (k < t->n && t->s[k] != '\n')
        k++;
    return letters(t->s, 0, k);
}

/* live_pair against the places of the whole text.  What counts is the line:
 * the first block of a part is given from the start of its line, or from the
 * empty lines, empty quotes and marks of a list before it. */
static void see_pair(int side)
{
    long letter, is[4], a = 0, b = 0, c = 0, d = 0;
    char buf[200];
    int k, i;

    /* what the preview is, the writing side does not know */
    letter = side ? (long)rnd(rnd(2) ? 60 : 600) : line_end(&text, rnd((unsigned)letters(text.s, 0, text.n) + 1));
    if (!checking) {
        fprintf(f, "p %ld %d\n", letter, side);
        return;
    }
    if (fgets(buf, sizeof buf, f) == NULL)
        die("the output ends");
    if (sscanf(buf, "pair %ld %ld %ld %ld", &a, &b, &c, &d) != 4) {
        if (text.n > 0 || strcmp(buf, "no pair\n") != 0)
            die("live_pair finds none");
        return;
    }
    i = byte_of(side ? &preview : &text, letter);
    for (k = 0; k < nplaces && (side ? place_at[k] : place_src[k]) <= i; k++)
        ;
    if (side && k < nplaces && line_of(&preview, letters(preview.s, 0, (int)place_at[k])) == line_of(&preview, letter))
        return;                 /* on the mark of a list, before its block */
    is[0] = k == 0 ? 0 : letters(text.s, 0, (int)place_src[k - 1]);
    is[2] = k == 0 ? 0 : letters(preview.s, 0, (int)place_at[k - 1]);
    is[1] = letters(text.s, 0, k < nplaces ? (int)place_src[k] : text.n);
    is[3] = letters(preview.s, 0, k < nplaces ? (int)place_at[k] : preview.n);
    npairs++;
    for (i = byte_of(&text, b); i < byte_of(&text, is[1]) && strchr(" \t\r\n>-+*0123456789.)", text.s[i]) != NULL; i++)
        ;
    if (b > a && b < is[1] && line_of(&text, letters(text.s, 0, i)) == line_of(&text, is[1]))
        b = is[1];
    if (a > b || c > d || line_of(&text, a) != line_of(&text, is[0]) || line_of(&text, b) != line_of(&text, is[1])
        || line_of(&preview, c) != line_of(&preview, is[2]) || line_of(&preview, d) != line_of(&preview, is[3])) {
        printf("letter %ld of the %s: %s    is in %ld %ld, shown at %ld %ld\n", letter, side ? "preview" : "text",
               buf, is[0], is[1], is[2], is[3]);
        die("live_pair is wrong");
    }
}

static void refresh(void)
{
    long a, b, c;
    int at, i, k;

    nrefresh++;
    if (!checking) {
        fprintf(f, "r %d\n", text.n);
        fwrite(text.s, 1, (size_t)text.n, f);
        putc('\n', f);
        for (i = 0; i < 3; i++)
            fprintf(f, "b %u\n", rnd((unsigned)letters(text.s, 0, text.n) + 1));
        for (i = 0; i < 3; i++)
            fprintf(f, "l %u\n", rnd(rnd(2) ? 60 : 600));
        for (i = 0; i < 4; i++)
            see_pair(i % 2);
        return;
    }
    line("text %ld %ld", &a, &b, NULL);
    at = byte_of(&text, a);
    if (b < 0 || at + b > text.n)
        die("it changes looks outside the text");
    looks(text.look + at, b);
    restyled += b;
    total += text.n;
    line("put %ld %ld %ld", &a, &b, &c);
    raw(want.s, c);
    looks(want.look, c);
    at = byte_of(&preview, a);
    k = byte_of(&preview, a + b);
    if (a + b > letters(preview.s, 0, preview.n))
        die("it takes out more of the preview than there is");
    take(&preview, at, k - at);
    put(&preview, at, want.s, want.look, (int)c);

    line("all %ld", &a, NULL, NULL);
    if (a != text.n)
        die("liverun read another text");
    memcpy(all.s, text.s, (size_t)text.n);
    all.n = text.n;
    looks(all.look, a);
    same(&text, &all, "text");
    line("shown %ld", &a, NULL, NULL);
    raw(all.s, a);
    all.n = (int)a;
    looks(all.look, a);
    same(&preview, &all, "preview");
    line("places %ld", &a, NULL, NULL);
    nplaces = (int)a;
    for (i = 0; i < nplaces; i++)
        line("%ld %ld", &place_src[i], &place_at[i], NULL);
    line("links %ld", &a, NULL, NULL);
    nlinks = (int)a;
    for (i = 0; i < nlinks; i++) {
        char buf[400];
        int used;

        if (i >= 2000 || fgets(buf, sizeof buf, f) == NULL
            || sscanf(buf, "%ld %ld %n", &link_from[i], &link_upto[i], &used) != 2)
            die("a link is missing");
        buf[strcspn(buf, "\n")] = '\0';
        snprintf(link_to[i], sizeof link_to[i], "%s", buf + used);
    }
    for (i = 0; i < 3; i++) {
        long letter = rnd((unsigned)letters(text.s, 0, text.n) + 1), is = -1;

        at = byte_of(&text, letter);
        for (k = 0; k < nplaces && place_src[k] <= at; k++)
            is = letters(preview.s, 0, (int)place_at[k]);
        line("block %ld", &a, NULL, NULL);
        nblocks += is > 0;
        if (a != is) {
            printf("letter %ld, byte %d, is in the block at %ld of the preview, not %ld; blocks:", letter, at, is, a);
            for (k = 0; k < nplaces; k++)
                printf(" %ld>%d", place_src[k], letters(preview.s, 0, (int)place_at[k]));
            printf("\n");
            die("live_block is wrong");
        }
    }
    for (i = 0; i < 3; i++) {
        long letter = rnd(rnd(2) ? 60 : 600);
        const char *to = NULL;
        char buf[400], is[400];

        at = byte_of(&preview, letter);
        for (k = 0; k < nlinks; k++)
            if (at >= link_from[k] && at < link_upto[k]) {
                to = link_to[k];
                break;
            }
        if (to != NULL)
            snprintf(is, sizeof is, "link %s\n", to);
        else
            strcpy(is, "no link\n");
        nfound += to != NULL;
        if (fgets(buf, sizeof buf, f) == NULL || strcmp(buf, is) != 0) {
            printf("letter %ld of the preview: %s, not %s", letter, buf, is);
            die("live_link is wrong");
        }
    }
    for (i = 0; i < 4; i++)
        see_pair(i % 2);
}

/* The processor's time of liverun, in seconds, with so many bytes of text and
 * so many letters typed: some at one place, then some at the next. */
static double typed(const char *liverun, const char *file, long size, int count)
{
    static const char block[] = "## A part\n\nSome *words* and `code` in it, [a](b).\n\n- one\n- two\n\n";
    struct rusage before, after;
    long n = 0, blocks = size / (long)(sizeof block - 1);
    int i, status;
    pid_t child;

    f = fopen(file, "wb");
    if (f == NULL) {
        fprintf(stderr, "mdedits: cannot write %s\n", file);
        exit(2);
    }
    fprintf(f, "i 0 %ld\n", blocks * (long)(sizeof block - 1));
    for (n = 0; n < blocks; n++)
        fputs(block, f);
    fputs("\nu\n", f);
    for (i = 0; i < count; i++) {       /* at the start, in the middle, at the end */
        n = (i / (count / 3 + 1)) * (blocks / 2 - 1) * (long)(sizeof block - 1) + 16;
        fprintf(f, "i %ld 1\nx\nu\nb %ld\n", n, n);
    }
    fclose(f);
    getrusage(RUSAGE_CHILDREN, &before);
    child = fork();
    if (child == 0) {
        int null = open("/dev/null", O_WRONLY);

        dup2(null, 1);
        execl(liverun, liverun, file, (char *)NULL);
        _exit(127);
    }
    if (child < 0 || waitpid(child, &status, 0) != child || status != 0) {
        printf("liverun did not end well with %ld bytes\n", size);
        exit(1);
    }
    getrusage(RUSAGE_CHILDREN, &after);
    return (double)(after.ru_utime.tv_sec - before.ru_utime.tv_sec)
        + (double)(after.ru_utime.tv_usec - before.ru_utime.tv_usec) / 1e6
        + (double)(after.ru_stime.tv_sec - before.ru_stime.tv_sec)
        + (double)(after.ru_stime.tv_usec - before.ru_stime.tv_usec) / 1e6;
}

static int grow(const char *liverun, const char *file)
{
    enum { COUNT = 600 };
    double small = (typed(liverun, file, 10000, COUNT) - typed(liverun, file, 10000, 0)) / COUNT * 1e6;
    double large = (typed(liverun, file, 1000000, COUNT) - typed(liverun, file, 1000000, 0)) / COUNT * 1e6;

    /* Reading all of it again would be 100 times as much.  50 us more is
     * nothing anyone sees, and more than the clock is wrong by. */
    printf("a letter costs %.0f us in 10 KB and %.0f us in 1 MB\n", small, large);
    return large > 5 * small + 50;
}

int main(int argc, char **argv)
{
    int texts, i, k, times;

    if (argc == 4 && strcmp(argv[1], "grow") == 0)
        return grow(argv[2], argv[3]);

    if (argc != 5 || (strcmp(argv[1], "write") != 0 && strcmp(argv[1], "check") != 0)) {
        fprintf(stderr, "usage: mdedits write|check SEED TEXTS FILE, or mdedits grow LIVERUN FILE\n");
        return 2;
    }
    checking = argv[1][0] == 'c';
    state = 88172645463325252ull + (unsigned long long)atol(argv[2]) * 7919;
    texts = atoi(argv[3]);
    f = fopen(argv[4], checking ? "rb" : "wb");
    if (f == NULL) {
        fprintf(stderr, "mdedits: cannot open %s\n", argv[4]);
        return 2;
    }
    for (text_no = 0; text_no < texts; text_no++) {
        static char start[MOST];

        text.n = preview.n = 0;
        start[0] = '\0';
        for (i = (int)rnd(rnd(4) == 0 ? 120 : 25); i > 0; i--)
            strcat(start, pieces[rnd((unsigned)NPIECES)]);
        if (start[0] != '\0')
            insert(0, start);
        refresh();
        for (times = 4 + (int)rnd(16); times > 0; times--) {
            for (k = rnd(3) == 0 ? 1 + (int)rnd(5) : 1; k > 0; k--)
                change();
            refresh();
        }
        if (!checking)
            fprintf(f, "n\n");
    }
    if (checking) {
        if (getc(f) != EOF)
            die("there is more output");
        printf("%d texts, read again %ld times, 0 wrong: %ld%% of the bytes were given a look, %ld blocks, %ld links and %ld pairs found\n",
               texts, nrefresh, total > 0 ? 100 * restyled / total : 0, nblocks, nfound, npairs);
    }
    return fclose(f) != 0;
}

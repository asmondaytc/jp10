/*
 * mdplaces.c - are the places mdshow gives the right ones? (stage 11)
 *
 *   mdplaces FILE < LIST               LIST: what mdshow FILE printed
 *   mdplaces --random MDSHOW OUT COUNT SEED
 *                                      COUNT files of random bytes, or cut-off
 *                                      and spoilt markdown
 *
 * Every block and span has to lie inside the file and inside its parent, in
 * order, none across another; and its marks have to stand in the file where
 * the list says: # before a heading, ** around bold, ( before an address.
 */
#define _POSIX_C_SOURCE 200809L

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>

#define MOST_BLOCKS 1500000

struct block {
    long parent, after, from, upto, inner, inner_upto, info, info_upto, number, flags, piece, pieces;
    const char *kind;                       /* one of kinds */
};
struct piece {
    long from, upto, at;
};

static const char *const kinds[] = {
    "paragraph", "heading", "code", "list", "item", "quote", "rule", "table", "row", "cell", "math"
};
static struct block b[MOST_BLOCKS];
static struct piece pc[MOST_BLOCKS];
static long nb, np, ns, n;
static char *t;
static const char *name;

#define NEED(what) do { if (!(what)) { \
        printf("%s: %s %ld: not so: %s\n", name, thing, k, #what); return 1; } } while (0)

static int run(long at, char c, long count)
{
    while (count-- > 0)
        if (at < 0 || at >= n || t[at++] != c)
            return 0;
    return 1;
}

static int is(const struct block *x, const char *kind)
{
    return strcmp(x->kind, kind) == 0;
}

static int leaf(const struct block *x)
{
    return is(x, "paragraph") || is(x, "heading") || is(x, "cell");
}

static int check_blocks(void)
{
    const char *thing = "block";
    long k, i, end_piece = 0;
    int depth;

    for (k = 0; k < nb; k++) {
        struct block *x = &b[k], *up = x->parent < 0 ? NULL : &b[x->parent];

        NEED(0 <= x->from && x->from <= x->inner && x->inner <= x->inner_upto);
        NEED(x->inner_upto <= x->upto && x->upto <= n);
        NEED(x->after > k && x->after <= nb && x->parent < k);
        NEED(k == 0 || x->from >= b[k - 1].from);
        if (up != NULL) {
            NEED(x->after <= up->after && k < up->after);
            NEED(x->from >= up->from && x->upto <= up->upto);
            NEED(is(up, "list") || is(up, "item") || is(up, "quote") || is(up, "table") || is(up, "row"));
            NEED(is(up, "list") == is(x, "item"));
            NEED(is(up, "table") == is(x, "row"));
            NEED(is(up, "row") == is(x, "cell"));
        } else {
            NEED(!is(x, "item") && !is(x, "row") && !is(x, "cell"));
        }
        /* the block before it at the same level ends before it starts */
        for (depth = 0, i = x->parent; i >= 0; i = b[i].parent)
            depth++;
        NEED(depth <= 6);
        if (k > 0 && b[k - 1].after == k)
            for (i = k - 1; i >= 0 && b[i].after == k; i = b[i].parent)
                if (b[i].parent == x->parent)
                    NEED(b[i].upto <= x->from);

        NEED(strcmp(x->kind, "a kind that is not known") != 0);
        NEED(x->pieces >= 0 && x->piece >= 0);
        if (x->pieces > 0) {
            NEED(leaf(x) || is(x, "code") || is(x, "math"));
            NEED(x->piece == end_piece);
            end_piece += x->pieces;
            NEED(end_piece <= np);
            for (i = x->piece; i < end_piece; i++) {
                NEED(pc[i].from <= pc[i].upto && pc[i].from >= x->from && pc[i].upto <= x->upto);
                NEED(memchr(t + pc[i].from, '\n', (size_t)(pc[i].upto - pc[i].from)) == NULL);
                NEED(pc[i].at == (i == x->piece ? 0 : pc[i - 1].at + pc[i - 1].upto - pc[i - 1].from + 1));
                NEED(i == x->piece || pc[i].from > pc[i - 1].upto);
            }
        }
        if (is(x, "heading")) {
            NEED(x->number >= 1 && x->number <= 6 && run(x->from, '#', x->number));
            NEED(!run(x->from + x->number, '#', 1) && x->pieces <= 1);
        }
        if (is(x, "code")) {
            NEED(run(x->from, '`', 3) || run(x->from, '~', 3));
            NEED(x->info <= x->info_upto && x->info >= x->from && x->info_upto <= x->upto);
        }
        if (is(x, "math"))
            NEED(run(x->from, '$', 2) && run(x->upto - 2, '$', 2) && x->upto - x->from >= 5);
        if (is(x, "quote"))
            NEED(run(x->from, '>', 1));
        if (is(x, "item"))
            NEED(strchr("-+*0123456789", t[x->from]) != NULL
                 && x->number == (k == x->parent + 1 ? 0 : x->number) && x->number >= 0);
        if (is(x, "list"))
            NEED(x->number >= 0 ? strchr("0123456789", t[x->from]) != NULL
                                : strchr("-+*", t[x->from]) != NULL);
        if (is(x, "rule"))
            NEED(strchr("-_*", t[x->from]) != NULL && x->upto - x->from >= 3);
        if (is(x, "cell"))
            NEED(x->number >= 0 && x->number < b[b[x->parent].parent].number && x->flags >= 0
                 && x->flags <= 3);
    }
    return 0;
}

/* The spans, read one by one */
static int check_spans(FILE *f)
{
    const char *thing = "span";
    long open[512], open_in[512], k, no, in, from, upto, inner, inner_upto, to, to_upto;
    long block = -1, before = -1;
    int depth = 0;
    char kind[16];

    for (k = 0; fscanf(f, " span %ld %15s in %ld at %ld %ld %ld %ld to %ld %ld", &no, kind, &in,
                       &from, &upto, &inner, &inner_upto, &to, &to_upto) == 9; k++) {
        NEED(no == k && in >= block && in < nb);
        if (in != block) {
            block = in;
            before = -1;
            depth = 0;
            NEED(leaf(&b[in]));
        }
        NEED(from < inner && inner <= inner_upto && inner_upto <= upto);
        NEED(from >= b[in].from && upto <= b[in].upto && from > before);
        before = from;
        while (depth > 0 && open[depth - 1] <= from)
            depth--;
        NEED(depth == 0 || upto <= open_in[depth - 1]);
        if (strcmp(kind, "bold") == 0)
            NEED(inner == from + 2 && upto == inner_upto + 2 && (run(from, '*', 2) || run(from, '_', 2))
                 && run(inner_upto, t[from], 2));
        else if (strcmp(kind, "italic") == 0)
            NEED(inner == from + 1 && upto == inner_upto + 1 && (run(from, '*', 1) || run(from, '_', 1))
                 && run(inner_upto, t[from], 1));
        else if (strcmp(kind, "code") == 0)
            NEED(run(from, '`', inner - from) && run(inner_upto, '`', upto - inner_upto)
                 && inner - from == upto - inner_upto && inner < inner_upto
                 && !run(inner, '`', 1) && !run(upto, '`', 1));
        else if (strcmp(kind, "math") == 0)
            NEED(run(from, '$', inner - from) && run(inner_upto, '$', upto - inner_upto)
                 && inner - from == upto - inner_upto && inner < inner_upto && inner - from <= 2);
        else if (strcmp(kind, "escape") == 0)
            NEED(run(from, '\\', 1) && upto == from + 2 && inner == from + 1 && inner_upto == upto);
        else if (strcmp(kind, "link") == 0)
            NEED(run(from, '[', 1) && inner == from + 1 && t[inner_upto] == ']' && t[inner_upto + 1] == '('
                 && t[upto - 1] == ')' && to >= inner_upto + 2 && to <= to_upto && to_upto < upto);
        else
            NEED(!"a kind that is known");
        if (depth < 512) {
            open[depth] = upto;
            open_in[depth++] = inner_upto;
        }
    }
    ns = k;
    NEED(feof(f));
    return 0;
}

static const char *known_kind(const char *kind)
{
    size_t i;

    for (i = 0; i < sizeof kinds / sizeof kinds[0]; i++)
        if (strcmp(kinds[i], kind) == 0)
            return kinds[i];
    return "a kind that is not known";
}

static int check(FILE *f)
{
    char kind[16];
    long no;

    nb = np = ns = 0;
    while (nb < MOST_BLOCKS
           && fscanf(f, " block %ld %15s in %ld to %ld at %ld %ld %ld %ld info %ld %ld number %ld "
                     "flags %ld pieces %ld %ld", &no, kind, &b[nb].parent, &b[nb].after,
                     &b[nb].from, &b[nb].upto, &b[nb].inner, &b[nb].inner_upto, &b[nb].info,
                     &b[nb].info_upto, &b[nb].number, &b[nb].flags, &b[nb].piece, &b[nb].pieces) == 14)
        b[nb++].kind = known_kind(kind);
    while (np < MOST_BLOCKS
           && fscanf(f, "piece %ld %ld %ld %ld ", &no, &pc[np].from, &pc[np].upto, &pc[np].at) == 4)
        np++;
    return check_blocks() || check_spans(f);
}

static unsigned long long state;

static unsigned rnd(unsigned most)
{
    state ^= state << 13;
    state ^= state >> 7;
    state ^= state << 17;
    return (unsigned)((state >> 11) % most);
}

/* Bytes with no plan; or marks that mean something, then some bytes spoilt */
static void make(void)
{
    static const char *const marks[] = {
        "\n", "\n", "\n", "\n\n", "> ", "- ", "  - ", "1. ", "   ", "\t", "# ", "```", "~~~", "***",
        "*", "**", "_", "__", "`", "``", "[", "](", ")", "](u)", "![", "$", "$$", "|", "\\|", "\\",
        "|-|-|\n", ":-:|--", "a", "b c", " ", "\r\n", "é", "\xf0\x9f\x98\x80", "5", "-", "\n---\n",
        "$$\n", "| a | b |\n|--|:-:|\n"
    };
    long want = rnd(8) == 0 ? rnd(3000) : rnd(200), i;
    unsigned plan = rnd(4);

    n = 0;
    while (n < want)
        if (plan == 0) {
            t[n++] = (char)rnd(256);
        } else {
            const char *m = marks[rnd(sizeof marks / sizeof marks[0])];

            memcpy(t + n, m, strlen(m));
            n += (long)strlen(m);
        }
    if (plan == 1)
        for (i = rnd(6); i > 0 && n > 0; i--)
            t[rnd((unsigned)n)] = (char)rnd(256);
    if (n > 0)
        n -= rnd(2) ? 0 : rnd((unsigned)(n < 9 ? n : 9));       /* cut off anywhere */
}

int main(int argc, char **argv)
{
    char file[600], cmd[1400];
    long i, count, blocks = 0, spans = 0;
    FILE *f;

    t = malloc(1 << 24);
    if (t == NULL)
        return 2;
    if (argc == 2) {
        f = fopen(argv[1], "rb");
        if (f == NULL)
            return 2;
        n = (long)fread(t, 1, (1 << 24) - 1, f);
        t[n] = '\0';
        fclose(f);
        name = argv[1];
        if (check(stdin))
            return 1;
        printf("%s: %ld blocks and %ld spans are where they should be\n", name, nb, ns);
        return 0;
    }
    if (argc != 6 || strcmp(argv[1], "--random") != 0) {
        fprintf(stderr, "usage: mdplaces FILE < LIST | mdplaces --random MDSHOW OUT COUNT SEED\n");
        return 2;
    }
    count = atol(argv[4]);
    state = strtoull(argv[5], NULL, 10) * 0x9E3779B97F4A7C15ull + 88172645463325252ull;
    for (i = 0; i < count; i++) {
        int bad, st;

        make();
        t[n] = '\0';
        snprintf(file, sizeof file, "%s/places%ld.md", argv[3], i);
        f = fopen(file, "wb");
        if (f == NULL || (long)fwrite(t, 1, (size_t)n, f) != n || fclose(f) != 0)
            return 2;
        snprintf(cmd, sizeof cmd, "exec '%s' '%s'", argv[2], file);
        f = popen(cmd, "r");
        if (f == NULL)
            return 2;
        name = file;
        bad = check(f);
        while (fgetc(f) != EOF)
            ;
        st = pclose(f);
        if (st != 0)
            printf("%s: mdshow's status is %d\n", file, WIFEXITED(st) ? WEXITSTATUS(st) : -WTERMSIG(st));
        if (bad || st != 0)
            return 1;
        /* as HTML it only has to end well */
        snprintf(cmd, sizeof cmd, "exec '%s' --html '%s' > /dev/null", argv[2], file);
        st = system(cmd);
        if (st != 0) {
            printf("%s: mdshow --html's status is %d\n", file, WIFEXITED(st) ? WEXITSTATUS(st) : -1);
            return 1;
        }
        blocks += nb;
        spans += ns;
        remove(file);
    }
    printf("%ld files: all of their %ld blocks and %ld spans are where they should be\n", count,
           blocks, spans);
    return 0;
}

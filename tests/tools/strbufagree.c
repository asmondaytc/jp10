/*
 * strbufagree.c - random steps for the strbuf library, and what a plain C
 * model of it gives (stage 9).  It shares no code with jp10 or
 * lib/strbuf.j10.
 *
 *   strbufagree DIR STEPS SEED
 *
 * writes DIR/steps: one step after another, each field ending in a zero
 * byte, and DIR/want: what tests/strbuf/strbufdrive must print for them.
 *
 *   add T          strbuf_add            -> "add STATUS LENGTH"
 *   bytes T N      strbuf_add_bytes      -> "bytes STATUS LENGTH" (N may be -1)
 *   i64 N, u64 N   strbuf_add_i64/_u64   -> "i64 STATUS LENGTH"
 *   ins AT T       strbuf_insert         -> "ins STATUS LENGTH"
 *   rem AT N       strbuf_remove         -> "rem STATUS LENGTH"
 *   find T FROM    strbuf_find           -> "find AT LENGTH"
 *   rep OLD NEW    strbuf_replace        -> "rep COUNT LENGTH"
 *   cmp T          strbuf_compare        -> "cmp ORDER LENGTH"
 *   free           strbuf_free, then strbuf_init -> "free STATUS LENGTH"
 *   show           -> "[TEXT]"
 *
 * Texts are short, from few letters, so finds and replaces often hit,
 * with bytes above 127 so that comparing must treat bytes as unsigned.
 */
#include <inttypes.h>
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

static char *text;          /* the model: text, length */
static long length;

static void make_text(char *t, int most)
{
    static const char letters[] = "abab-c\xc3\xa9\xff";
    int n = (int)(rnd() % (uint64_t)(most + 1)), k;

    for (k = 0; k < n; k++)
        t[k] = letters[rnd() % (sizeof letters - 1)];
    t[n] = '\0';
}

static void add_bytes(const char *s, long n)
{
    text = realloc(text, (size_t)(length + n + 1));
    memcpy(text + length, s, (size_t)n);
    length += n;
    text[length] = '\0';
}

static long find(const char *s, long from)
{
    long m = (long)strlen(s), i;

    if (from < 0 || from > length)
        return -1;
    for (i = from; i + m <= length; i++)
        if (memcmp(text + i, s, (size_t)m) == 0)
            return i;
    return -1;
}

static void field(FILE *f, const char *s)
{
    fwrite(s, 1, strlen(s) + 1, f);
}

static void number(FILE *f, long long n)
{
    char b[32];
    snprintf(b, sizeof b, "%lld", n);
    field(f, b);
}

int main(int argc, char **argv)
{
    char path[1024], t[64], u[64], b[64];
    FILE *steps, *want;
    long count, i;

    if (argc != 4) {
        fprintf(stderr, "usage: strbufagree DIR STEPS SEED\n");
        return 2;
    }
    count = atol(argv[2]);
    seed = 0x9E3779B97F4A7C15ULL ^ ((uint64_t)atol(argv[3]) * 0x100000001B3ULL);
    snprintf(path, sizeof path, "%s/steps", argv[1]);
    steps = fopen(path, "wb");
    snprintf(path, sizeof path, "%s/want", argv[1]);
    want = fopen(path, "wb");
    if (steps == NULL || want == NULL) {
        fprintf(stderr, "strbufagree: cannot write in %s\n", argv[1]);
        return 1;
    }
    text = calloc(1, 1);
    for (i = 0; i < count; i++) {
        int op = (int)(rnd() % 20);
        if (length > 3000 && op < 8)   /* keep it from growing for ever */
            op = 12;
        if (i % 100 == 99) {
            field(steps, "show");
            fprintf(want, "[");
            fwrite(text, 1, (size_t)length, want);
            fprintf(want, "]\n");
            continue;
        }
        switch (op) {
        case 0: case 1: case 2:
            make_text(t, op == 2 ? 40 : 8);
            field(steps, "add");
            field(steps, t);
            add_bytes(t, (long)strlen(t));
            fprintf(want, "add 0 %ld\n", length);
            break;
        case 3: {
            long n;
            make_text(t, 8);
            n = (long)(rnd() % (strlen(t) + 1));
            if (rnd() % 10 == 0)
                n = -1;
            field(steps, "bytes");
            field(steps, t);
            number(steps, n);
            if (n < 0)
                fprintf(want, "bytes -22 %ld\n", length);
            else {
                add_bytes(t, n);
                fprintf(want, "bytes 0 %ld\n", length);
            }
            break;
        }
        case 4: {
            static const long long edges[] = { 0, -1, 1, INT64_MIN, INT64_MAX, 10, -10, 99 };
            long long n = (rnd() % 2) ? (long long)rnd() : edges[rnd() % 8];
            field(steps, "i64");
            number(steps, n);
            snprintf(b, sizeof b, "%lld", n);
            add_bytes(b, (long)strlen(b));
            fprintf(want, "i64 0 %ld\n", length);
            break;
        }
        case 5: {
            uint64_t n = (rnd() % 2) ? rnd() : (rnd() % 2 ? UINT64_MAX : rnd() % 1000);
            field(steps, "u64");
            snprintf(b, sizeof b, "%" PRIu64, n);
            field(steps, b);
            add_bytes(b, (long)strlen(b));
            fprintf(want, "u64 0 %ld\n", length);
            break;
        }
        case 6: case 7: {
            long at = (long)(rnd() % (uint64_t)(length + 3)) - 1;    /* -1 to length+1 */
            make_text(t, 6);
            field(steps, "ins");
            number(steps, at);
            field(steps, t);
            if (at < 0 || at > length)
                fprintf(want, "ins -22 %ld\n", length);
            else {
                long m = (long)strlen(t);
                text = realloc(text, (size_t)(length + m + 1));
                memmove(text + at + m, text + at, (size_t)(length - at + 1));
                memcpy(text + at, t, (size_t)m);
                length += m;
                fprintf(want, "ins 0 %ld\n", length);
            }
            break;
        }
        case 8: case 9: case 12: {
            long at = (long)(rnd() % (uint64_t)(length + 3)) - 1;
            long n = (long)(rnd() % 12) - 1;
            if (op == 12)
                n = (long)(rnd() % (uint64_t)(length / 2 + 2));
            field(steps, "rem");
            number(steps, at);
            number(steps, n);
            if (at < 0 || n < 0 || at > length || n > length - at)
                fprintf(want, "rem -22 %ld\n", length);
            else {
                memmove(text + at, text + at + n, (size_t)(length - at - n + 1));
                length -= n;
                fprintf(want, "rem 0 %ld\n", length);
            }
            break;
        }
        case 10: case 11: {
            long from = (long)(rnd() % (uint64_t)(length + 3)) - 1;
            make_text(t, 3);
            if (rnd() % 3 == 0)
                from = 0;
            field(steps, "find");
            field(steps, t);
            number(steps, from);
            fprintf(want, "find %ld %ld\n", from < 0 ? -1L : find(t, from), length);
            break;
        }
        case 13: case 14: {
            long n = 0, at = 0, put = 0, m;
            char *out;
            make_text(t, 3);
            make_text(u, 4);
            field(steps, "rep");
            field(steps, t);
            field(steps, u);
            m = (long)strlen(t);
            if (m == 0) {
                fprintf(want, "rep -22 %ld\n", length);
                break;
            }
            out = malloc((size_t)(length * (long)(strlen(u) + 1) + 1));
            for (;;) {
                long found = find(t, at);
                if (found < 0)
                    break;
                memcpy(out + put, text + at, (size_t)(found - at));
                put += found - at;
                memcpy(out + put, u, strlen(u));
                put += (long)strlen(u);
                at = found + m;
                n++;
            }
            if (n > 0) {
                memcpy(out + put, text + at, (size_t)(length - at));
                put += length - at;
                out[put] = '\0';
                free(text);
                text = out;
                length = put;
            } else
                free(out);
            fprintf(want, "rep %ld %ld\n", n, length);
            break;
        }
        case 15: case 16: {
            int c;
            if (rnd() % 2 && length < 60)
                snprintf(t, sizeof t, "%s", text);     /* often the same */
            else
                make_text(t, 6);
            field(steps, "cmp");
            field(steps, t);
            c = strcmp(text, t);
            fprintf(want, "cmp %d %ld\n", c < 0 ? -1 : c > 0, length);
            break;
        }
        case 17:
            if (rnd() % 4 == 0) {
                field(steps, "free");
                length = 0;
                text[0] = '\0';
                fprintf(want, "free 0 0\n");
                break;
            }
            /* fall through */
        default:
            make_text(t, 5);
            field(steps, "add");
            field(steps, t);
            add_bytes(t, (long)strlen(t));
            fprintf(want, "add 0 %ld\n", length);
            break;
        }
    }
    field(steps, "show");
    fprintf(want, "[");
    fwrite(text, 1, (size_t)length, want);
    fprintf(want, "]\n");
    fclose(steps);
    fclose(want);
    return 0;
}

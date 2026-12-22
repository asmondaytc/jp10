/*
 * mdsteps.c - a model of mdundo, the editor's undo (stage 11).
 *
 *   mdsteps OPS ANSWERS SEED COUNT
 *
 * Writes COUNT random changes, steps back and forward, groups and saves for
 * tests/mdedit/undorun.j10, and what the text must be after each one: its
 * length, a sum of its bytes, and whether it is another one than the saved
 * one.  mdundo keeps the changes; this keeps a copy of the whole text after
 * every step, so that they have nothing in common but the rules:
 *
 * Places are in letters.  A letter is one byte or two: \351 stands for the two
 * of an e with an acute accent in here.
 *
 *   - one letter typed right after the one before is in its step, unless
 *     the one before is a space or a new line and it is not a space, or it
 *     is a new line itself
 *   - one letter deleted right before or at the last one deleted is in its step
 *   - undo_join: the next ones are in the step of the last one
 *   - what is in a group is one step, and nothing after it joins it
 *   - a change after steps back forgets them, and starts a step
 *   - nothing joins a step the text was saved after
 *
 * Every 5,000th line all is taken back, and done again.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MOST 400                        /* of a text */
static unsigned long long state;
static int rnd(int n)
{
    state ^= state << 13;
    state ^= state >> 7;
    state ^= state << 17;
    return (int)((state >> 11) % (unsigned long long)n);
}

struct step { int len; char t[MOST + 40]; };
static struct step *steps;              /* steps[0] is the text at the start */
static long nsteps = 1, room, now, saved;
static char t[MOST + 40];
static int len;
/* the last change, when the next one could join it: 1 came, 0 went, -1 none */
static int last = -1, last_at, last_n, last_c;
static int group;                       /* 1: open; 2: with a change in it */
static int was_join;                    /* it is no group: the next ones join the last */

static void put_step(int joins)
{
    if (!joins) {
        now++;
        if (saved >= now)
            saved = -1;
    } else if (saved == now) {
        saved = -1;                     /* in a group: no step ends there */
    }
    nsteps = now + 1;
    if (nsteps > room) {
        room = nsteps * 2;
        steps = realloc(steps, (size_t)room * sizeof *steps);
        if (steps == NULL)
            exit(2);
    }
    steps[now].len = len;
    memcpy(steps[now].t, t, sizeof t);
}

static void answer(FILE *f)
{
    unsigned long long sum = 0;
    int k, bytes = len;

    for (k = 0; k < len; k++)
        if ((unsigned char)t[k] == 0xE9) {
            sum = (sum << 5 | sum >> 59) ^ 0xC3;
            sum = (sum << 5 | sum >> 59) ^ 0xA9;
            bytes++;
        } else {
            sum = (sum << 5 | sum >> 59) ^ (unsigned char)t[k];
        }
    fprintf(f, "%d %llu %d\n", bytes, sum, saved != now);
}

static void go(long to)
{
    now = to;
    len = steps[now].len;
    memcpy(t, steps[now].t, sizeof t);
}

int main(int argc, char **argv)
{
    FILE *f, *g;
    long k, count;
    int cursor = 0;

    if (argc != 5 || (f = fopen(argv[1], "w")) == NULL || (g = fopen(argv[2], "w")) == NULL) {
        fprintf(stderr, "usage: mdsteps OPS ANSWERS SEED COUNT\n");
        return 2;
    }
    state = strtoull(argv[3], NULL, 10) * 0x9E3779B97F4A7C15ull + 88172645463325252ull;
    count = atol(argv[4]);
    room = 1000;
    steps = calloc((size_t)room, sizeof *steps);
    if (steps == NULL)
        return 2;
    for (k = 0; k < count; k++) {
        int what = rnd(100), n, i, joins;

        if (k % 5000 >= 4998) {         /* never in a group: it is closed below */
            fprintf(f, k % 5000 == 4998 ? "U\n" : "R\n");
            go(k % 5000 == 4998 ? 0 : nsteps - 1);
            last = -1;
        } else if (k % 5000 == 4997) {
            fprintf(f, "e\n");
            group = 0;
            last = -1;
        } else if (what < 48 && len < MOST) {
            char s[40];

            n = rnd(4) == 0 ? 1 + rnd(30) : 1;
            if (rnd(5) == 0)
                cursor = rnd(len + 1);
            if (cursor > len)
                cursor = len;
            for (i = 0; i < n; i++)
                s[i] = " \nabcdefgh\351\351"[rnd(12)];
            s[n] = '\0';
            fprintf(f, "a %d ", cursor);
            for (i = 0; i < n; i++)
                if ((unsigned char)s[i] == 0xE9)
                    fputs("\xc3\xa9", f);
                else
                    fputc(s[i], f);
            fputs("_\n", f);
            joins = group == 2 || (group == 0 && now > 0 && now != saved && n == 1 && last == 1
                                   && cursor == last_at + last_n && !((last_c == ' ' || last_c == '\n') && s[0] != ' ')
                                   && s[0] != '\n');
            memmove(t + cursor + n, t + cursor, (size_t)(len - cursor));
            memcpy(t + cursor, s, (size_t)n);
            len += n;
            last = 1;
            last_at = cursor;
            last_n = n;
            last_c = s[n - 1];
            cursor += n;
            put_step(joins);
            group = group ? 2 : 0;
        } else if (what < 75 && len > 0) {
            n = rnd(5) == 0 ? 1 + rnd(20) : 1;
            if (rnd(6) == 0)
                cursor = rnd(len);
            if (cursor > len)
                cursor = len;
            i = rnd(3) == 0 ? cursor : cursor - n;      /* Delete, or Backspace */
            if (i < 0)
                i = 0;
            if (i + n > len)
                n = len - i;
            if (n > 0) {
                fprintf(f, "d %d %d\n", i, n);
                joins = group == 2 || (group == 0 && now > 0 && now != saved && n == 1 && last == 0
                                       && (i == last_at || i + n == last_at));
                memmove(t + i, t + i + n, (size_t)(len - i - n));
                len -= n;
                last = 0;
                last_at = i;
                last_n = n;
                cursor = i;
                put_step(joins);
                group = group ? 2 : 0;
            } else {
                fprintf(f, "s\n");
                saved = now;
            }
        } else if (what < 85 && group == 0) {
            fprintf(f, "u\n");
            if (now > 0)
                go(now - 1);
            last = -1;
        } else if (what < 92 && group == 0) {
            fprintf(f, "r\n");
            if (now < nsteps - 1)
                go(now + 1);
            last = -1;
        } else if (what < 94) {
            fprintf(f, "s\n");
            saved = now;
        } else if (group == 0 && what < 96) {   /* two changes of one key */
            fprintf(f, "j\n");
            group = 2;
            was_join = 1;
        } else if (group == 0) {
            fprintf(f, "g\n");
            group = 1;
            was_join = 0;
            last = -1;
        } else if (group == 2 && was_join) {
            fprintf(f, "k\n");
            group = 0;
        } else {
            fprintf(f, "e\n");
            group = 0;
            last = -1;
        }
        answer(g);
    }
    return fclose(f) != 0 || fclose(g) != 0;
}

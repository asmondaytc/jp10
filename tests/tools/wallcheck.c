/* wallcheck.c - a referee for lightwall (stage 10): it plays the game that
 * walltext --moves printed again, with rules of its own, and says where the
 * two disagree.
 *
 *     walltext --moves ... | wallcheck [KEYS]
 *     wallcheck --keys SEED PLAYERS        write a list of random presses
 *
 * It shares nothing with the JP10 code: a grid of [x][y] with the edge
 * tested as numbers, its own queue of turns, its own frames, pause and
 * rounds, its own splitmix64.  Only where a drone turned is taken from the
 * text, and then judged: never straight back, never into a wall while a
 * square beside it was open, and with the random number it should have
 * drawn, which the presses must never change.
 */
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define COLS 80
#define ROWS 56

static const char *ways[4] = { "up", "right", "down", "left" };
static const int dx[4] = { 0, 1, 0, -1 }, dy[4] = { -1, 0, 1, 0 };
static const char *keys[10] = { "up", "right", "down", "left", "w", "d", "s", "a", "pause", "end" };

static struct { long frame; int key; } press[100000];
static int npress;

static int wall[COLS][ROWS];
static struct rider { int x, y, way, alive, nq, q[3]; uint64_t rnd; } r[4];
static long line;
static char text[256];

static void wrong(const char *format, ...)
{
    va_list ap;

    printf("line %ld: ", line);
    va_start(ap, format);
    vprintf(format, ap);
    va_end(ap);
    printf("\n    the line is: %s\n", text);
    exit(1);
}

static void next_line(void)
{
    line++;
    if (!fgets(text, sizeof text, stdin))
        strcpy(text, "(the end)");
    text[strcspn(text, "\n")] = 0;
}

/* the next line must be exactly this */
static void want(const char *format, ...)
{
    char buf[256];
    va_list ap;

    va_start(ap, format);
    vsnprintf(buf, sizeof buf, format, ap);
    va_end(ap);
    next_line();
    if (strcmp(buf, text) != 0)
        wrong("the referee has: %s", buf);
}

static uint64_t mix(uint64_t z)
{
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9u;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBu;
    return z ^ (z >> 31);
}

static int is_open(int x, int y)
{
    return x >= 0 && x < COLS && y >= 0 && y < ROWS && wall[x][y] == 0;
}

static void read_keys(const char *name)
{
    char word[32], l[256];
    FILE *f = fopen(name, "r");

    if (f == NULL) {
        perror(name);
        exit(2);
    }
    while (npress < 100000 && fgets(l, sizeof l, f)) {
        int k = 0;

        if (sscanf(l, "%ld %31s", &press[npress].frame, word) != 2)
            continue;           /* a comment, such as --record's first line */
        while (k < 10 && strcmp(word, keys[k]) != 0)
            k++;
        press[npress++].key = k;
    }
    fclose(f);
}

static void write_keys(uint64_t seed, int players)
{
    long frame = 1;
    int i;

    for (i = 0; i < 2000; i++) {
        uint64_t v = mix(seed + 0x9E3779B97F4A7C15u * (uint64_t)(i + 1));

        /* often several in one frame, sometimes a long way apart */
        frame += (v & 3) == 0 ? 0 : (long)((v >> 2) % 23);
        if ((v >> 20) % 97 == 0)
            printf("%ld pause\n%ld pause\n", frame, frame + 7);
        printf("%ld %s\n", (v >> 20) % 97 == 0 ? frame + 7 : frame, keys[(v >> 32) % (4u * (unsigned)players)]);
        if ((v >> 20) % 97 == 0)
            frame += 7;
    }
}

int main(int argc, char **argv)
{
    static const int sx[4] = { 10, 69, 45, 34 }, sy[4] = { 24, 31, 7, 48 }, sw[4] = { 1, 3, 2, 0 };
    unsigned long long seed;
    long frame = 0, tick = 0, steps = 0, round = 0, nround = 0;
    int players, drones, every, points, n, i, at = 0, paused = 0, resting = 0, score[4] = { 0 };
    int start = 1;

    if (argc == 4 && strcmp(argv[1], "--keys") == 0) {
        write_keys(strtoull(argv[2], NULL, 10), atoi(argv[3]));
        return 0;
    }
    if (argc > 1)
        read_keys(argv[1]);
    next_line();
    if (sscanf(text, "game seed %llu players %d drones %d frames %d points %d",
               &seed, &players, &drones, &every, &points) != 5)
        wrong("not the first line of walltext --moves");
    n = players + drones;

    for (;;) {
        if (start) {
            start = resting = 0;
            tick = steps = 0;
            round++;
            memset(wall, 0, sizeof wall);
            want("start %ld", round);
            for (i = 0; i < n; i++) {
                r[i].x = sx[i];
                r[i].y = sy[i];
                r[i].way = sw[i];
                r[i].alive = 1;
                r[i].nq = 0;
                wall[sx[i]][sy[i]] = i + 1;
                r[i].rnd = mix(seed + (uint64_t)round * 0xD1342543DE82EF95u
                               + (uint64_t)(i + 1) * 0x632BE59BD9B4E019u);
                want("rider %d at %d %d %s", i + 1, sx[i], sy[i], ways[sw[i]]);
            }
        }
        /* the presses that come just before the next frame */
        while (at < npress && press[at].frame == frame + 1) {
            int k = press[at++].key;

            if (k == 9) {
                want("stopped at frame %ld", frame);
                goto end;
            }
            if (k == 8)
                paused = !paused;
            else if (!resting && k / 4 < players && r[k / 4].alive && r[k / 4].nq < 3) {
                struct rider *p = &r[k / 4];
                int last = p->nq > 0 ? p->q[p->nq - 1] : p->way;

                if (k % 4 != last && k % 4 != (last + 2) % 4)
                    p->q[p->nq++] = k % 4;
            }
        }
        frame++;
        if (paused)
            continue;
        tick++;
        if (resting) {
            if (tick == 90)
                start = 1;
            continue;
        }
        if (tick < every)
            continue;
        tick = 0;
        steps++;
        want("step %ld frame %ld", steps, frame);
        {
            int tx[4], ty[4], crash[4] = { 0 }, blind[4] = { 0 }, left = 0, last = -1, k;
            char said[4][256];
            long said_at[4];

            for (i = 0; i < n; i++) {
                char way[32], step[32], tail[32] = "";
                unsigned long long drawn;
                int id;

                if (!r[i].alive)
                    continue;
                next_line();
                strcpy(said[i], text);
                said_at[i] = line;
                if (i < players) {
                    if (r[i].nq > 0) {
                        r[i].way = r[i].q[0];
                        memmove(r[i].q, r[i].q + 1, 2 * sizeof(int));
                        r[i].nq--;
                    }
                } else {
                    r[i].rnd += 0x9E3779B97F4A7C15u;
                    if (sscanf(text, " %d %31s %31s %llu %31s", &id, way, step, &drawn, tail) < 4 || id != i + 1)
                        wrong("drone %d's line was due", i + 1);
                    if (drawn != mix(r[i].rnd))
                        wrong("drone %d should have drawn %llu", i + 1, (unsigned long long)mix(r[i].rnd));
                    for (k = 0; k < 4 && strcmp(way, ways[k]) != 0; k++)
                        ;
                    if (k == 4 || k == (r[i].way + 2) % 4)
                        wrong("drone %d cannot go %s from %s", i + 1, way, ways[r[i].way]);
                    for (id = 3; id <= 5; id++)      /* left, ahead, right */
                        if (is_open(r[i].x + dx[(r[i].way + id) % 4], r[i].y + dy[(r[i].way + id) % 4]))
                            blind[i] = 1;
                    r[i].way = k;
                }
                tx[i] = r[i].x + dx[r[i].way];
                ty[i] = r[i].y + dy[r[i].way];
            }
            for (i = 0; i < n; i++) {
                if (!r[i].alive)
                    continue;
                if (!is_open(tx[i], ty[i])) {
                    crash[i] = 1;
                    if (i >= players && blind[i]) {
                        strcpy(text, said[i]);
                        line = said_at[i];
                        wrong("drone %d drove into a wall beside an open square", i + 1);
                    }
                }
                for (k = 0; k < n; k++)
                    if (k != i && r[k].alive && tx[k] == tx[i] && ty[k] == ty[i])
                        crash[i] = 1;
            }
            for (i = 0; i < n; i++) {
                char buf[64];
                size_t len;

                if (!r[i].alive)
                    continue;
                strcpy(text, said[i]);
                line = said_at[i];
                snprintf(buf, sizeof buf, "  %d %s", i + 1, ways[r[i].way]);
                len = strlen(buf);
                if (strncmp(text, buf, len) != 0 || (text[len] != 0 && text[len] != ' '))
                    wrong("the referee has rider %d going %s", i + 1, ways[r[i].way]);
                if ((strstr(text, " crash") != NULL) != crash[i])
                    wrong("rider %d %s", i + 1, crash[i] ? "crashed" : "did not crash");
                if (crash[i]) {
                    r[i].alive = 0;
                } else {
                    r[i].x = tx[i];
                    r[i].y = ty[i];
                    wall[tx[i]][ty[i]] = i + 1;
                    left++;
                    last = i;
                }
            }
            if (left <= 1) {
                char buf[256];
                int len;

                nround++;
                resting = 1;
                if (left == 1) {
                    score[last]++;
                    len = snprintf(buf, sizeof buf, "round %ld: %ld steps, rider %d wins; scores", round, steps, last + 1);
                } else {
                    len = snprintf(buf, sizeof buf, "round %ld: %ld steps, a draw; scores", round, steps);
                }
                for (i = 0; i < n; i++)
                    len += snprintf(buf + len, sizeof buf - (size_t)len, " %d", score[i]);
                want("%s", buf);
                if (left == 1 && score[last] == points) {
                    want("rider %d wins the game in %ld rounds, %ld frames", last + 1, round, frame);
                    break;
                }
            }
        }
    }
end:
    next_line();
    if (strcmp(text, "(the end)") != 0)
        wrong("nothing more was due");
    printf("%ld rounds agree\n", nround);
    return 0;
}

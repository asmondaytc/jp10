/* wallsee.c - what lightwall's window shows and plays, against the game as
 * text (stage 10).
 *
 *     wallsee picture FILE.ppm TEXT
 *     wallsee sound FILE.raw TURNS CRASHES WINS     each a number, or LEAST-MOST
 *
 * TEXT is what walltext --moves --grid printed for the same game, up to the
 * same frame.  Every pixel of the grid must be what its last grid says: the
 * lines, the walls in their colours, and the riders with their lights on or
 * out, where the moves have taken them; and in the bar the scores, and that the game is paused.
 *
 * FILE.raw is what SDL's disk driver wrote: 16-bit samples, two channels.
 * Silence aside it must be lightwall's three sounds, made again here, and
 * nothing else; each may be cut off by the next.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { COLS = 80, ROWS = 56, SIDE = 12, TOP = 48, W = COLS * SIDE, H = ROWS * SIDE + TOP };

static unsigned char pic[H][W][3];
static const unsigned char floor_[3] = { 13, 16, 28 }, line_[3] = { 24, 29, 46 }, bar_[3] = { 27, 32, 52 },
    pale[3] = { 190, 198, 214 }, light[3] = { 255, 255, 245 }, burnt[3] = { 20, 20, 26 },
    bright[4][3] = { { 255, 176, 32 }, { 32, 205, 220 }, { 255, 84, 150 }, { 150, 226, 60 } },
    rim[4][3] = { { 130, 84, 10 }, { 12, 98, 108 }, { 125, 32, 68 }, { 66, 104, 24 } };
static const char *digit[10] = {
    ".###.#..###.#.##.#.##.#.###..#.###.", "..#...##....#....#....#....#...###.",
    ".###.#...#....#..##..#...#....#####", "####.....#....#.###.....#....#####.",
    "#..#.#..#.#..#.#####...#....#....#.", "######....####.....#....##...#.###.",
    ".###.#....#....####.#...##...#.###.", "#####....#...#....#...#....#....#..",
    ".###.#...##...#.###.#...##...#.###.", ".###.#...##...#.####....#....#.###."
};

static int wrong(int x, int y, const char *what)
{
    printf("the pixel at %d %d is %d %d %d, not %s\n", x, y, pic[y][x][0], pic[y][x][1], pic[y][x][2], what);
    return 1;
}

static int picture(const char *ppm, const char *text)
{
    static char grid[ROWS][256], l[256];
    int w, h, most, x, y, n, k, rows = 0, walls = 0;
    int at[4][3] = { { 0 } }, score[4], riders = 0;     /* x, y, moving */
    FILE *f = fopen(ppm, "rb");

    if (f == NULL || fscanf(f, "P6 %d %d %d", &w, &h, &most) != 3 || w != W || h != H || fgetc(f) == EOF
        || fread(pic, 1, sizeof pic, f) != sizeof pic) {
        printf("%s is not a picture of %d by %d\n", ppm, W, H);
        return 1;
    }
    fclose(f);
    f = fopen(text, "r");
    while (f != NULL && fgets(l, sizeof l, f)) {
        char way[16], *s;

        if (sscanf(l, "rider %d at %d %d", &n, &x, &y) == 3) {
            at[n - 1][0] = x, at[n - 1][1] = y, at[n - 1][2] = 1;
            riders = n;
        } else if (l[0] == ' ' && sscanf(l, " %d %15s", &n, way) == 2) {
            if (strstr(l, " crash"))
                at[n - 1][2] = 0;
            else {
                at[n - 1][0] += (way[0] == 'r') - (way[0] == 'l');
                at[n - 1][1] += (way[0] == 'd') - (way[0] == 'u');
            }
        } else if ((s = strstr(l, "; scores")) != NULL) {
            for (n = 0, s += 8; n < riders; n++)
                score[n] = (int)strtol(s, &s, 10);
            rows = 0;
        } else if (strspn(l, ".1234") == COLS && rows < ROWS)
            strcpy(grid[rows++], l);
    }
    if (rows != ROWS) {
        printf("%s has no grid\n", text);
        return 1;
    }
    fclose(f);
    for (y = 0; y < ROWS * SIDE; y++)
        for (x = 0; x < W; x++) {
            int gx = x / SIDE, gy = y / SIDE, i = x % SIDE, j = y % SIDE, c = grid[gy][gx];
            const unsigned char *want = i == 0 || j == 0 ? line_ : floor_;
            const char *what = "a line or the floor";

            if (c != '.') {
                k = c - '1';
                walls += i == 0 && j == 0;
                want = i == 0 || j == 0 || i == SIDE - 1 || j == SIDE - 1 ? rim[k] : bright[k];
                what = "a wall";
                if (gx == at[k][0] && gy == at[k][1] && i >= 3 && i < 9 && j >= 3 && j < 9) {
                    want = at[k][2] ? light : burnt;
                    what = at[k][2] ? "a rider's light" : "a light that is out";
                }
            }
            if (memcmp(pic[y + TOP][x], want, 3) != 0)
                return wrong(x, y + TOP, what);
        }
    for (n = 0; n < riders; n++)
        for (y = 0; y < 21; y++)
            for (x = 0; x < 15; x++) {
                int px = 14 + 112 * n + 45 + x, py = 14 + y;
                int on = digit[score[n]][y / 3 * 5 + x / 3] == '#';
                const unsigned char *p = pic[py][px];

                if (on ? memcmp(p, pale, 3) && memcmp(p, light, 3) : memcmp(p, bar_, 3))
                    return wrong(px, py, "the score");
            }
    /* the round is held by a pause, and the bar says so: a P in the middle */
    for (y = 0; y < 21; y++)
        for (x = 0; x < 15; x++)
            if (memcmp(pic[14 + y][474 + x], "####.#...##...#####.#....#....#...."[y / 3 * 5 + x / 3] == '#'
                       ? light : bar_, 3) != 0)
                return wrong(474 + x, 14 + y, "the P of PAUSED");
    printf("every pixel of the grid, %d squares of wall, %d riders and their scores\n", walls, riders);
    return 0;
}

enum { TURN = 1764, CRASH = 13230, NOTE = 5292 };
static int16_t made[3][CRASH + NOTE];
static const int size[3] = { TURN, CRASH, 3 * NOTE };

static void note(int16_t *to, int n, int half, int loud)
{
    int i;

    for (i = 0; i < n; i++)
        to[i] = (int16_t)((i / half % 2 ? -1 : 1) * (loud * (n - i) / n));
}

static int sound(char **limits)
{
    static int16_t s[44100 * 120][2];
    int count[3] = { 0 }, cut = 0, n, i, k, bad = 0;
    uint32_t r = 1;
    FILE *f = fopen(limits[0], "rb");

    if (f == NULL) {
        printf("there is no %s\n", limits[0]);
        return 1;
    }
    n = (int)fread(s, 4, sizeof s / 4, f);
    fclose(f);
    note(made[0], TURN, 33, 2500);
    for (i = 0, k = 0; i < CRASH; i++) {
        if ((CRASH - i) % 8 == 0) {
            r = (r * 1103515245u + 12345u) & 0x7FFFFFFF;
            k = (int)(r >> 16 & 255) - 128;
        }
        made[1][i] = (int16_t)((int64_t)7000 * k * (CRASH - i) / CRASH >> 7);
    }
    note(made[2], NOTE, 42, 7000);
    note(made[2] + NOTE, NOTE, 33, 7000);
    note(made[2] + 2 * NOTE, NOTE, 21, 7000);

    for (i = 0; i < n;) {
        int best = -1, most = 0;

        if (s[i][0] == 0) {
            i++;
            continue;
        }
        for (k = 0; k < 3; k++) {
            int first = 0, m;

            while (made[k][first] == 0)
                first++;
            for (m = first; m < size[k] && i + m - first < n; m++)
                if (s[i + m - first][0] != made[k][m] || s[i + m - first][1] != made[k][m])
                    break;
            if (m - first > most) {
                most = m - first;
                best = k;
                if (m == size[k])
                    most = size[k] - first;
            }
        }
        if (most < 60) {
            printf("sample %d is %d, in none of the three sounds\n", i, s[i][0]);
            return 1;
        }
        count[best]++;
        cut += most < size[best] - 40;
        i += most;
    }
    for (k = 0; k < 3; k++) {
        int low = atoi(limits[1 + k]), high = low;
        char *dash = strchr(limits[1 + k], '-');

        if (dash != NULL)
            high = atoi(dash + 1);
        bad |= count[k] < low || count[k] > high;
    }
    printf("the sound played: %d turns, %d crashes and %d wins, %d cut off, every sample%s\n",
           count[0], count[1], count[2], cut, bad ? ": not what the game had" : "");
    return bad;
}

int main(int argc, char **argv)
{
    if (argc == 4 && strcmp(argv[1], "picture") == 0)
        return picture(argv[2], argv[3]);
    if (argc == 6 && strcmp(argv[1], "sound") == 0)
        return sound(argv + 2);
    fprintf(stderr, "usage: wallsee picture PPM TEXT | wallsee sound RAW TURNS CRASHES WINS\n");
    return 2;
}

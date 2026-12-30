/* termscene.c - what jpterm's window has to show, as a scene for fontpaint
 *
 *   termscene WIDE HIGH block|outline|bare < DUMP > SCENE
 *
 * DUMP is what tests/jpterm/jpshow prints of the screen.  The window is WIDE
 * by HIGH pixels; block is the cursor of a window that has the keys, outline
 * that of one that has not, and bare leaves it out.  It works out xterm's
 * 256 colours itself, and knows nothing of how jpterm draws. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { W = 9, H = 18, PAPER = 0 };
enum { BOLD = 1, UNDER = 2, STRIKE = 4, DIM = 8, ITALIC = 16, REVERSE = 64, HIDDEN = 128, WIDE = 256, TAIL = 512 };
typedef struct { unsigned ch, fore, back, style; } Cell;

/* jpterm's palettes.  In green and amber the 16 colours are shares of the glow, in
   256ths (-1 and -2: the two reds), a clear red stays as it is, and any other is
   as bright as half the sum of its luma (77, 150 and 29 of 256) and its strongest part. */
static unsigned GLOW = 0, INK = 0xE5E5E5;

static unsigned share(unsigned of256)
{
    return ((GLOW >> 16) * of256 >> 8) << 16 | ((GLOW >> 8 & 255) * of256 >> 8) << 8 | (GLOW & 255) * of256 >> 8;
}

/* docs/jpterm.md, "Palettes": at least 128, a weakest part of at most 55%, and a hue from
   20 degrees towards pink (-20) to 10 towards orange */
static int clear_red(int r, int g, int b)
{
    int least = g < b ? g : b, most = r > g ? r : g;
    double hue;
    if (b > most) most = b;
    if (r != most || r < 128 || least * 100 > r * 55) return 0;
    hue = 60.0 * (g - b) / (r - least);
    return hue >= -20 && hue <= 10;
}

static unsigned glowing(unsigned v)
{
    unsigned r = v >> 16, g = v >> 8 & 255, b = v & 255, most = r > g ? r : g;
    if (!GLOW || clear_red((int) r, (int) g, (int) b)) return v;
    if (b > most) most = b;
    return share((((77 * r + 150 * g + 29 * b) >> 8) + most) / 2 + 1);
}

static unsigned color(unsigned c, unsigned none)
{
    static const char *const first = "000000cd000000cd00cdcd000000eecd00cd00cdcde5e5e5"
                                     "7f7f7fff000000ff00ffff005c5cffff00ff00ffffffffff";
    static const int shares[16] = { 0, -1, 161, 193, 129, 145, 177, 209, 113, -2, 225, 241, 185, 201, 233, 256 };
    unsigned n = c & 0xFFFFFF, v;
    int k;
    if (c == 0) return none;
    if (c >> 24 == 2) return glowing(n);
    if (n < 16 && GLOW) return shares[n] < 0 ? (shares[n] == -1 ? 0xE03030 : 0xFF5050) : share((unsigned) shares[n]);
    if (n < 16) { sscanf(first + 6 * n, "%6x", &v); return v; }
    if (n >= 232) return glowing((8 + 10 * (n - 232)) * 0x010101);
    for (n -= 16, v = 0, k = 36; k; k /= 6) { unsigned d = n / (unsigned) k % 6; v = v << 8 | (d ? 55 + 40 * d : 0); }
    return glowing(v);
}

static void utf8(unsigned c)
{
    if (c < 0x80) { if (c == '\\') printf("\\x5c"); else putchar((int) c); }
    else if (c < 0x800) printf("%c%c", 0xC0 | c >> 6, 0x80 | (c & 63));
    else if (c < 0x10000) printf("%c%c%c", 0xE0 | c >> 12, 0x80 | (c >> 6 & 63), 0x80 | (c & 63));
    else printf("%c%c%c%c", 0xF0 | c >> 18, 0x80 | (c >> 12 & 63), 0x80 | (c >> 6 & 63), 0x80 | (c & 63));
}

static void box(int x, int y, int w, int h, unsigned c)
{
    printf("fill %d %d %d 1 %06x\nfill %d %d %d 1 %06x\n", x, y, w, c, x, y + h - 1, w, c);
    printf("fill %d %d 1 %d %06x\nfill %d %d 1 %d %06x\n", x, y, h, c, x + w - 1, y, h, c);
}

int main(int argc, char **argv)
{
    static char line[1 << 20];
    static Cell row[2001];
    int cx = -1, cy = -1, wrapped, visible = 0, y, rows = 0;
    char kind = argc > 3 ? argv[3][0] : 0;
    if (!kind) { fprintf(stderr, "termscene: WIDE HIGH block|outline|bare [green|amber]\n"); return 2; }
    if (argc > 4) { GLOW = argv[4][0] == 'g' ? 0x33FF33 : 0xFFB000; INK = share(209); }
    printf("size %s %s %06x\n", argv[1], argv[2], PAPER);
    while (fgets(line, sizeof line, stdin)) {
        char *p;
        int n = 0, x, used, many;
        if (sscanf(line, "cursor %d %d %d %d", &cx, &cy, &wrapped, &visible) == 4) continue;
        if (sscanf(line, "row %d%n", &y, &used) != 1) continue;
        rows++;
        for (p = line + used; ; p += used) {
            Cell c;
            if (sscanf(p, " %d*%x/%x/%x/%x%n", &many, &c.ch, &c.fore, &c.back, &c.style, &used) != 5) break;
            while (many-- && n < 2000) row[n++] = c;
        }
        if (y == cy && cx < n && row[cx].style & TAIL) cx--;
        for (x = 0; x < n; x++) {
            Cell c = row[x];
            unsigned ink = color(c.fore, INK), behind = color(c.back, PAPER), t;
            int at = visible && x == cx && y == cy, wide = c.style & WIDE ? 2 : 1;
            int style = (int) (c.style & (BOLD | UNDER | STRIKE)) | (c.style & ITALIC ? UNDER : 0);
            if (!(c.style & REVERSE) != !(at && kind == 'b' && argv[3][1] == 'l')) { t = ink; ink = behind; behind = t; }
            if (c.style & DIM)
                ink = (ink >> 1 & 0x7F7F7F) + (behind >> 1 & 0x7F7F7F);
            if (c.style & HIDDEN) ink = behind;
            if (wide == 2) {
                printf("fill %d %d %d %d %06x\n", x * W, y * H, 2 * W, H, behind);
                box(x * W + 1, y * H + 3, 2 * W - 2, 11, ink);
                if (style & UNDER) printf("fill %d %d %d 1 %06x\n", x * W, y * H + 15, 2 * W, ink);
                if (style & STRIKE) printf("fill %d %d %d 1 %06x\n", x * W, y * H + 9, 2 * W, ink);
            } else {
                printf("text %d %d %06x %06x %d ", x * W, y * H, ink, behind, style);
                utf8(c.ch ? c.ch : ' ');
                putchar('\n');
            }
            if (at && kind == 'o') box(x * W, y * H, wide * W, H, INK);
            x += wide - 1;
        }
    }
    if (!rows) { fprintf(stderr, "termscene: no rows\n"); return 1; }
    return 0;
}

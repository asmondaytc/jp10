/* fontpaint.c - is this picture what should have been drawn?
 *
 *   fontpaint FONTS SCENE PICTURE.ppm
 *
 * Draws SCENE itself, with the font files as X has them (FONTS/9x18.bdf and
 * 9x18B.bdf), and compares every pixel with PICTURE.  It knows nothing of
 * jpterm's own font table.  A scene is lines like these; colours are in
 * hexadecimal, and a style is 1 for bold, 2 underlined, 4 struck through,
 * added together:
 *
 *   bits 5 6 5                             a colour's on this screen; first, if not 8 8 8
 *   size 420 200 202830                    width, height, background
 *   fill 10 10 30 20 ff0000                x, y, width, height, colour
 *   text 10 40 f0f0e0 202830 0 The words   x, y, ink, behind, style, UTF-8
 *
 * In a text \xNN is one byte.  A character neither font has is a box.
 * Prints "right: ..." and ends with 0, or the first pixel that is wrong,
 * and 1. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define WIDE 9
#define HIGH 18
#define ASCENT 14

typedef struct { int have; unsigned short row[HIGH]; } Glyph;   /* bit 15 is the left pixel */
static Glyph font[2][0x110000];
static unsigned char *want;
static int width, height, bits[3] = { 8, 8, 8 };

static void die(const char *what, const char *more)
{
    fprintf(stderr, "fontpaint: %s %s\n", what, more);
    exit(2);
}

static void load(const char *folder, const char *name, Glyph *to)
{
    char path[4096], line[512];
    long code = -1;
    int w = 0, h = 0, left = 0, below = 0, row = -1, many = 0;
    FILE *f;
    snprintf(path, sizeof path, "%s/%s", folder, name);
    if (!(f = fopen(path, "r"))) die("cannot read", path);
    while (fgets(line, sizeof line, f)) {
        if (sscanf(line, "ENCODING %ld", &code) == 1) continue;
        if (sscanf(line, "BBX %d %d %d %d", &w, &h, &left, &below) == 4) continue;
        if (!strncmp(line, "BITMAP", 6)) { row = 0; continue; }
        if (!strncmp(line, "ENDCHAR", 7)) { row = -1; continue; }
        if (row >= 0 && code >= 0 && code < 0x110000) {
            int y = ASCENT - (h + below) + row;
            unsigned bits = (unsigned) strtoul(line, NULL, 16);
            if (w <= 8) bits <<= 8;
            if (y < 0 || y >= HIGH || w + left > WIDE || left < 0) die("a glyph outside its cell in", path);
            if (!to[code].have) many++;
            to[code].have = 1;
            to[code].row[y] = (unsigned short) (bits >> left);
            row++;
        }
    }
    fclose(f);
    if (many < 100) die("too few glyphs in", path);
}

static void dot(long x, long y, unsigned long color)
{
    unsigned char *p;
    int i;
    if (x < 0 || y < 0 || x >= width || y >= height) return;
    p = want + 3 * (y * width + x);
    for (i = 0; i < 3; i++) {          /* the nearest the screen has */
        int most = (1 << bits[i]) - 1, v = (int) (color >> (16 - 8 * i) & 255);
        v = (v * most * 2 + 255) / 510;
        p[i] = (unsigned char) ((v * 255 + most / 2) / most);
    }
}

static void glyph(long x, long y, unsigned long ink, unsigned long behind, int style, long c)
{
    Glyph box, *g = &font[style & 1][c];
    int i, j;
    if (!g->have) g = &font[0][c];
    if (!g->have) {
        memset(&box, 0, sizeof box);
        for (j = 3; j <= 13; j++) box.row[j] = j == 3 || j == 13 ? 0x7F00 : 0x4100;
        g = &box;
    }
    for (j = 0; j < HIGH; j++)
        for (i = 0; i < WIDE; i++) {
            int on = g->row[j] >> (15 - i) & 1;
            if ((style & 2 && j == 15) || (style & 4 && j == 9)) on = 1;
            dot(x + i, y + j, on ? ink : behind);
        }
}

/* The next character at *s; what is not UTF-8 is U+FFFD, a byte at a time. */
static long next(const unsigned char **s)
{
    static const long least[4] = { 0, 0x80, 0x800, 0x10000 };
    const unsigned char *p = *s;
    int n = *p < 0x80 ? 0 : (*p & 0xE0) == 0xC0 ? 1 : (*p & 0xF0) == 0xE0 ? 2 : (*p & 0xF8) == 0xF0 ? 3 : -1, i;
    long c;
    *s = p + 1;
    if (n == 0) return *p;
    if (n < 0) return 0xFFFD;
    c = *p & (0x3F >> n);
    for (i = 1; i <= n; i++) {
        if ((p[i] & 0xC0) != 0x80) return 0xFFFD;
        c = c << 6 | (p[i] & 0x3F);
    }
    if (c < least[n] || c > 0x10FFFF || (c >= 0xD800 && c < 0xE000)) return 0xFFFD;
    *s = p + n + 1;
    return c;
}

int main(int argc, char **argv)
{
    char line[8192];
    FILE *f;
    int w, h, most;
    long i, lit = 0;
    unsigned long back = 0, b0 = 0;
    unsigned char *got, first[3];
    if (argc != 4) die("usage: fontpaint FONTS SCENE PICTURE.ppm", "");
    load(argv[1], "9x18.bdf", font[0]);
    load(argv[1], "9x18B.bdf", font[1]);
    if (!(f = fopen(argv[2], "r"))) die("cannot read", argv[2]);
    while (fgets(line, sizeof line, f)) {
        long x, y, a, b;
        unsigned long color, behind;
        int style, at = 0;
        line[strcspn(line, "\n")] = 0;
        if (sscanf(line, "bits %d %d %d", &bits[0], &bits[1], &bits[2]) == 3) continue;
        if (sscanf(line, "size %d %d %lx", &width, &height, &back) == 3) {
            if (width < 1 || height < 1 || width > 20000 || height > 20000) die("a strange size:", line);
            want = malloc((size_t) width * height * 3);
            for (y = 0; y < height; y++) for (x = 0; x < width; x++) dot(x, y, back);
        } else if (want && sscanf(line, "fill %ld %ld %ld %ld %lx", &x, &y, &a, &b, &color) == 5) {
            for (i = 0; i < a * b; i++) dot(x + i % a, y + i / a, color);
        } else if (want && sscanf(line, "text %ld %ld %lx %lx %d%n", &x, &y, &color, &behind, &style, &at) == 5) {
            unsigned char text[8192];
            const unsigned char *t = text;
            unsigned byte;
            char *p = line + at + (line[at] == ' ');
            int n = 0;
            while (*p) {
                if (sscanf(p, "\\x%2x", &byte) == 1) { text[n++] = (unsigned char) byte; p += 4; }
                else text[n++] = (unsigned char) *p++;
            }
            text[n] = 0;
            for (; *t; x += WIDE) glyph(x, y, color, behind, style, next(&t));
        } else if (line[0]) die("a line that is not understood:", line);
    }
    fclose(f);
    if (!want) die("no size in", argv[2]);
    if (!(f = fopen(argv[3], "rb"))) die("cannot read", argv[3]);
    if (fscanf(f, "P6 %d %d %d", &w, &h, &most) != 3 || most != 255) die("not a picture:", argv[3]);
    fgetc(f);
    if (w != width || h != height) {
        printf("the picture is %d by %d, not %d by %d\n", w, h, width, height);
        return 1;
    }
    got = malloc((size_t) w * h * 3);
    if (fread(got, 3, (size_t) w * h, f) != (size_t) w * h) die("a picture cut short:", argv[3]);
    memcpy(first, want, 3);
    dot(0, 0, back);                   /* its colour as the screen has it */
    b0 = (unsigned long) want[0] << 16 | want[1] << 8 | want[2];
    memcpy(want, first, 3);
    for (i = 0; i < (long) w * h; i++) {
        unsigned char *a = got + 3 * i, *b = want + 3 * i;
        if (memcmp(a, b, 3)) {
            printf("the pixel at %ld, %ld is %02x%02x%02x, not %02x%02x%02x\n", i % w, i / w, a[0], a[1], a[2], b[0], b[1], b[2]);
            return 1;
        }
        lit += (((unsigned long) b[0] << 16 | b[1] << 8 | b[2]) != b0);
    }
    printf("right: %d pixels, %ld of them not the background\n", w * h, lit);
    return 0;
}

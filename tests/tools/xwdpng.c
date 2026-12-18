/*
 * xwdpng.c - turn a picture from xwd into a PNG, and a PPM for the tests
 * (stage 8, the tests on a separate X display).
 *
 *   xwdpng IN.xwd OUT.png [OUT.ppm]
 *
 * xwd writes the screen of the Xvfb display the editor's window tests run
 * on.  The PNG is for people to look at; the PPM (P6, 8 bits a colour) is
 * for tests/editor/x11.lua, which reads pixels from it.  Only the kind of
 * picture Xvfb gives is read: ZPixmap, 3 or 4 bytes a pixel, true or direct
 * colour (Xvfb's own visual is direct colour: each part of a pixel is looked
 * up in the colour map that comes with the picture).
 * The PNG is not compressed (deflate's "stored" blocks), so no library is
 * needed; the pictures are a few megabytes.
 *
 * Exit status 0, or 1 with a message.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static unsigned long be32(const unsigned char *p)
{
    return ((unsigned long)p[0] << 24) | ((unsigned long)p[1] << 16)
         | ((unsigned long)p[2] << 8) | p[3];
}

/* ---- PNG writing: CRC-32 for the chunks, Adler-32 for the zlib stream ---- */

static unsigned long crc_table[256];

static void make_crc_table(void)
{
    for (unsigned long n = 0; n < 256; n++) {
        unsigned long c = n;
        for (int k = 0; k < 8; k++)
            c = (c & 1) ? 0xedb88320UL ^ (c >> 1) : c >> 1;
        crc_table[n] = c;
    }
}

static unsigned long crc_add(unsigned long crc, const unsigned char *p, size_t n)
{
    for (size_t i = 0; i < n; i++)
        crc = crc_table[(crc ^ p[i]) & 0xff] ^ (crc >> 8);
    return crc;
}

static void put32(FILE *f, unsigned long v)
{
    fputc((int)((v >> 24) & 0xff), f);
    fputc((int)((v >> 16) & 0xff), f);
    fputc((int)((v >> 8) & 0xff), f);
    fputc((int)(v & 0xff), f);
}

/* One chunk: length, type, data, and the CRC of type and data. */
static void chunk(FILE *f, const char *type, const unsigned char *data, size_t n)
{
    put32(f, (unsigned long)n);
    fwrite(type, 1, 4, f);
    if (n > 0)
        fwrite(data, 1, n, f);
    unsigned long crc = crc_add(0xffffffffUL, (const unsigned char *)type, 4);
    crc = crc_add(crc, data, n);
    put32(f, crc ^ 0xffffffffUL);
}

/* RGB rows (W*3 bytes each) as a PNG. */
static int write_png(const char *path, const unsigned char *rgb, int w, int h)
{
    FILE *f = fopen(path, "wb");
    if (f == NULL)
        return 0;
    static const unsigned char sig[8] = { 137, 'P', 'N', 'G', 13, 10, 26, 10 };
    fwrite(sig, 1, 8, f);

    unsigned char ihdr[13];
    ihdr[0] = (unsigned char)(w >> 24); ihdr[1] = (unsigned char)(w >> 16);
    ihdr[2] = (unsigned char)(w >> 8);  ihdr[3] = (unsigned char)w;
    ihdr[4] = (unsigned char)(h >> 24); ihdr[5] = (unsigned char)(h >> 16);
    ihdr[6] = (unsigned char)(h >> 8);  ihdr[7] = (unsigned char)h;
    ihdr[8] = 8;        /* bits a colour */
    ihdr[9] = 2;        /* RGB */
    ihdr[10] = 0; ihdr[11] = 0; ihdr[12] = 0;
    chunk(f, "IHDR", ihdr, sizeof ihdr);

    /* The raw data: each row is a filter byte (0, none) and the row. */
    size_t row = (size_t)w * 3 + 1;
    size_t raw_n = row * (size_t)h;
    unsigned char *raw = malloc(raw_n);
    if (raw == NULL) { fclose(f); return 0; }
    for (int y = 0; y < h; y++) {
        raw[y * row] = 0;
        memcpy(raw + y * row + 1, rgb + (size_t)y * w * 3, (size_t)w * 3);
    }

    /* A zlib stream of stored blocks, at most 65535 bytes each. */
    size_t blocks = raw_n / 65535 + 1;
    size_t z_n = 2 + raw_n + blocks * 5 + 4;
    unsigned char *z = malloc(z_n);
    if (z == NULL) { free(raw); fclose(f); return 0; }
    size_t at = 0;
    z[at++] = 0x78;
    z[at++] = 0x01;
    unsigned long a = 1, b = 0;
    for (size_t done = 0; done < raw_n || done == 0; ) {
        size_t n = raw_n - done > 65535 ? 65535 : raw_n - done;
        int last = done + n == raw_n;
        z[at++] = (unsigned char)last;
        z[at++] = (unsigned char)(n & 0xff);
        z[at++] = (unsigned char)(n >> 8);
        z[at++] = (unsigned char)(~n & 0xff);
        z[at++] = (unsigned char)((~n >> 8) & 0xff);
        memcpy(z + at, raw + done, n);
        for (size_t i = 0; i < n; i++) {
            a = (a + raw[done + i]) % 65521;
            b = (b + a) % 65521;
        }
        at += n;
        done += n;
        if (last)
            break;
    }
    unsigned long adler = (b << 16) | a;
    z[at++] = (unsigned char)(adler >> 24);
    z[at++] = (unsigned char)(adler >> 16);
    z[at++] = (unsigned char)(adler >> 8);
    z[at++] = (unsigned char)adler;
    chunk(f, "IDAT", z, at);
    chunk(f, "IEND", NULL, 0);
    free(z);
    free(raw);
    return fclose(f) == 0;
}

/* The lowest bit of MASK, to shift a colour down by. */
static int shift_of(unsigned long mask)
{
    int s = 0;
    while (mask != 0 && (mask & 1) == 0) {
        mask >>= 1;
        s++;
    }
    return s;
}

int main(int argc, char **argv)
{
    if (argc != 3 && argc != 4) {
        fprintf(stderr, "usage: xwdpng IN.xwd OUT.png [OUT.ppm]\n");
        return 1;
    }
    FILE *in = fopen(argv[1], "rb");
    if (in == NULL) {
        fprintf(stderr, "xwdpng: cannot open %s\n", argv[1]);
        return 1;
    }
    /* The whole file: Xvfb's screens are a few megabytes. */
    size_t cap = 1 << 22, n = 0;
    unsigned char *buf = malloc(cap);
    size_t got;
    while (buf != NULL && (got = fread(buf + n, 1, cap - n, in)) > 0) {
        n += got;
        if (n == cap) {
            cap *= 2;
            buf = realloc(buf, cap);
        }
    }
    fclose(in);
    if (buf == NULL || n < 100) {
        fprintf(stderr, "xwdpng: %s is not a picture from xwd\n", argv[1]);
        return 1;
    }
    unsigned long header_size = be32(buf), format = be32(buf + 8);
    int w = (int)be32(buf + 16), h = (int)be32(buf + 20);
    unsigned long byte_order = be32(buf + 28), bpp = be32(buf + 44);
    unsigned long line = be32(buf + 48), visual = be32(buf + 52);
    unsigned long rmask = be32(buf + 56), gmask = be32(buf + 60), bmask = be32(buf + 64);
    unsigned long ncolors = be32(buf + 76);
    size_t start = header_size + ncolors * 12;
    /* xwd may say 24 bits a pixel while each pixel takes 4 bytes */
    if (w > 0 && (bpp == 24 || bpp == 32) && line >= (unsigned long)w * 4)
        bpp = 32;
    if (format != 2 || (bpp != 24 && bpp != 32) || (visual != 4 && visual != 5)
        || w <= 0 || h <= 0 || start + line * (size_t)h > n
        || (visual == 5 && ncolors < 256)) {
        fprintf(stderr, "xwdpng: %s is not a 24- or 32-bit true colour picture\n", argv[1]);
        return 1;
    }

    unsigned char *rgb = malloc((size_t)w * h * 3);
    if (rgb == NULL) {
        fprintf(stderr, "xwdpng: out of memory\n");
        return 1;
    }
    int rs = shift_of(rmask), gs = shift_of(gmask), bs = shift_of(bmask);
    /* Direct colour: the colour map's entry for each part's value.  An
       entry is the pixel (4 bytes), then red, green and blue (2 bytes each,
       the high byte first), then 2 bytes of flags and padding. */
    unsigned char map[3][256];
    for (int i = 0; i < 256; i++)
        map[0][i] = map[1][i] = map[2][i] = (unsigned char)i;
    if (visual == 5) {
        for (unsigned long e = 0; e < ncolors; e++) {
            const unsigned char *c = buf + header_size + e * 12;
            unsigned long pixel = be32(c);
            unsigned long r = (pixel & rmask) >> rs, g = (pixel & gmask) >> gs;
            unsigned long b = (pixel & bmask) >> bs;
            if (r < 256) map[0][r] = c[4];
            if (g < 256) map[1][g] = c[6];
            if (b < 256) map[2][b] = c[8];
        }
    }
    for (int y = 0; y < h; y++) {
        const unsigned char *p = buf + start + (size_t)y * line;
        for (int x = 0; x < w; x++, p += bpp / 8) {
            unsigned long v = 0;
            for (unsigned long i = 0; i < bpp / 8; i++) {
                unsigned long byte = p[i];
                v |= byte_order == 0 ? byte << (8 * i) : byte << (8 * (bpp / 8 - 1 - i));
            }
            unsigned char *o = rgb + ((size_t)y * w + x) * 3;
            o[0] = map[0][((v & rmask) >> rs) & 0xff];
            o[1] = map[1][((v & gmask) >> gs) & 0xff];
            o[2] = map[2][((v & bmask) >> bs) & 0xff];
        }
    }

    make_crc_table();
    if (!write_png(argv[2], rgb, w, h)) {
        fprintf(stderr, "xwdpng: cannot write %s\n", argv[2]);
        return 1;
    }
    if (argc == 4) {
        FILE *f = fopen(argv[3], "wb");
        if (f == NULL) {
            fprintf(stderr, "xwdpng: cannot write %s\n", argv[3]);
            return 1;
        }
        fprintf(f, "P6\n%d %d\n255\n", w, h);
        fwrite(rgb, 1, (size_t)w * h * 3, f);
        if (fclose(f) != 0) {
            fprintf(stderr, "xwdpng: cannot write %s\n", argv[3]);
            return 1;
        }
    }
    free(rgb);
    free(buf);
    return 0;
}

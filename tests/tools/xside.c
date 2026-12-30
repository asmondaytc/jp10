/* xside.c - what another program on the display does, with Xlib
 *
 *   xside keys STATE...  what Xlib makes of every key, with these states:
 *                        a line for each with its code, state, keysym (1 for
 *                        a letter that has two), its character in UTF-8, and with Ctrl the byte
 *   xside letters 0      gives keys an asterisk and with Shift one small letter,
 *                        and says which: the key's number and the keysym
 *   xside letters - < L  the same with the characters in L, a hexadecimal
 *                        number on each line, 47 at most
 *   xside letters N      the same with as many characters as there are keys, from U+N on
 *   xside quit ID        presses the window's close button
 *   xside noise ID       sends it messages it did not ask for
 *   xside take ID        takes the window away
 *   xside focus root     no window has the keys
 *   xside picture ID FILE.ppm    what the window shows
 *   xside title ID       its names and its classes, as others read them
 *   xside time 0         the server's clock, in ms: what it stamps on every click
 *   xside after TIME MS  waits until more than MS have passed on it since TIME
 */
#define _DEFAULT_SOURCE        /* usleep */
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/Xatom.h>
#include <X11/XKBlib.h>
#include <locale.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static void message(Display *d, Window w, const char *type, const char *what, int bits)
{
    XEvent e;
    memset(&e, 0, sizeof e);
    e.xclient.type = ClientMessage;
    e.xclient.window = w;
    e.xclient.message_type = XInternAtom(d, type, False);
    e.xclient.format = bits;
    if (bits == 32) e.xclient.data.l[0] = (long) XInternAtom(d, what, False);
    XSendEvent(d, w, False, NoEventMask, &e);
}

static void hex(const char *s, int n)
{
    putchar(' ');
    if (n == 0) putchar('-');
    while (n-- > 0) printf("%02x", (unsigned char) *s++);
}

static void property(Display *d, Window w, const char *name)
{
    Atom type;
    int bits;
    unsigned long n, left;
    unsigned char *p = NULL;
    XGetWindowProperty(d, w, XInternAtom(d, name, False), 0, 100, False, AnyPropertyType, &type, &bits, &n, &left, &p);
    printf("%s ", name);
    if (type == None) printf("none");
    else {
        char *t = XGetAtomName(d, type);
        printf("%s %d ", t, bits);
        if (bits == 32) { char *a = XGetAtomName(d, ((Atom *) p)[0]); printf("%lu %s", n, a); }
        else hex((char *) p, (int) n);
    }
    putchar('\n');
}

/* One part of a pixel, 0 to 255 whatever the number of its bits. */
static int part(unsigned long pixel, unsigned long mask)
{
    unsigned v, most;
    while (!(mask & 1)) { mask >>= 1; pixel >>= 1; }
    v = (unsigned) (pixel & mask);
    most = (unsigned) mask;
    return (int) ((v * 255 + most / 2) / most);
}

static int picture(Display *d, Window w, const char *name)
{
    XWindowAttributes a;
    XImage *i;
    int x, y;
    FILE *f = fopen(name, "wb");
    if (!f || !XGetWindowAttributes(d, w, &a) || !(i = XGetImage(d, w, 0, 0, (unsigned) a.width, (unsigned) a.height, AllPlanes, ZPixmap)))
        return 1;
    fprintf(f, "P6\n%d %d\n255\n", a.width, a.height);
    for (y = 0; y < a.height; y++)
        for (x = 0; x < a.width; x++) {
            unsigned long p = XGetPixel(i, x, y);
            fputc(part(p, a.visual->red_mask), f);
            fputc(part(p, a.visual->green_mask), f);
            fputc(part(p, a.visual->blue_mask), f);
        }
    return fclose(f) != 0;
}

/* The server's clock now: it stamps the news of a changed property with it. */
static unsigned server_time(Display *d, Window mine)
{
    XEvent e;
    XChangeProperty(d, mine, XA_WM_NAME, XA_STRING, 8, PropModeAppend, (const unsigned char *) "", 0);
    XWindowEvent(d, mine, PropertyChangeMask, &e);
    return (unsigned) e.xproperty.time;
}

int main(int argc, char **argv)
{
    Display *d;
    Window w = argc > 2 ? strtoul(argv[2], NULL, 0) : 0;
    setlocale(LC_ALL, "C.UTF-8");
    if (argc < 3 || !(d = XOpenDisplay(NULL))) { fprintf(stderr, "xside: no display, or no arguments\n"); return 2; }
    if (!strcmp(argv[1], "quit")) message(d, w, "WM_PROTOCOLS", "WM_DELETE_WINDOW", 32);
    else if (!strcmp(argv[1], "noise")) {
        message(d, w, "WM_PROTOCOLS", "WM_TAKE_FOCUS", 32);
        message(d, w, "XSIDE", "WM_DELETE_WINDOW", 32);
        message(d, w, "WM_PROTOCOLS", "", 8);
    } else if (!strcmp(argv[1], "picture") && argc > 3) return picture(d, w, argv[3]);
    else if (!strcmp(argv[1], "take")) XDestroyWindow(d, w);
    else if (!strcmp(argv[1], "focus")) XSetInputFocus(d, PointerRoot, RevertToNone, CurrentTime);
    else if (!strcmp(argv[1], "title")) {
        property(d, w, "WM_NAME");
        property(d, w, "_NET_WM_NAME");
        property(d, w, "WM_CLASS");
        property(d, w, "WM_PROTOCOLS");
    } else if (!strcmp(argv[1], "time") || (!strcmp(argv[1], "after") && argc > 3)) {
        Window mine = XCreateSimpleWindow(d, DefaultRootWindow(d), 0, 0, 1, 1, 0, 0, 0);
        unsigned since = (unsigned) strtoul(argv[2], NULL, 10), passed;
        XSelectInput(d, mine, PropertyChangeMask);
        if (!strcmp(argv[1], "time")) printf("%u\n", server_time(d, mine));
        else {
            unsigned ms = (unsigned) atoi(argv[3]);
            while ((passed = server_time(d, mine) - since) <= ms) usleep((ms + 1 - passed) * 1000);
        }
    } else if (!strcmp(argv[1], "keys")) {
        int code, low, high, i;
        XDisplayKeycodes(d, &low, &high);
        XkbSetXlibControls(d, XkbLC_ForceLatin1Lookup, 0);
        for (code = low; code <= high; code++)
            for (i = 2; i < argc; i++) {
                XKeyEvent e;
                char text[64];
                KeySym sym;
                KeySym plain;
                int n;
                memset(&e, 0, sizeof e);
                e.type = KeyPress;
                e.display = d;
                e.keycode = (unsigned) code;
                e.state = (unsigned) atoi(argv[i]);
                e.state &= ~4u;
                n = XLookupString(&e, text, sizeof text, &sym, NULL);
                plain = sym;
                if (sym > 0xff && (sym < 0xfd00 || sym > 0x1000000) && n > 1) sym = 1;     /* one of two numbers for it */
                printf("%d %s %lx", code, argv[i], sym);
                if (n == 1 && ((unsigned char) text[0] < 32 || text[0] == 127)) n = 0;     /* Enter and the like */
                if (sym >= 0xfe50 && sym <= 0xfe93) n = 0;     /* a dead key: Xlib gives its accent alone */
                hex(text, n);
                if (atoi(argv[i]) & 4 && plain < 0xfd00) {
                    e.state |= 4;
                    n = XLookupString(&e, text, sizeof text, &sym, NULL);
                    if (n == 1 && !(text[0] & 0x80)) hex(text, n);
                    else printf(" .");     /* Ctrl with a letter beyond ASCII */
                } else printf(" .");
                putchar('\n');
            }
    } else if (!strcmp(argv[1], "letters")) {
        KeySym pair[2] = { XK_asterisk, 0 };
        int code = 10, sym;
        unsigned long next = strtoul(argv[2], NULL, 16);
        int listed = !strcmp(argv[2], "-");
        for (; (next || listed) && code < 62; code++) {
            if (code == 22 || code == 23 || code == 36 || code == 37 || code == 50) continue;
            if (listed && scanf("%lx", &next) != 1) break;
            pair[1] = next < 0x100 ? next : 0x1000000 + next;       /* Latin-1's are their own */
            next++;
            XChangeKeyboardMapping(d, code, 2, pair, 1);
            printf("%d %lx\n", code, next - 1);
        }
        for (sym = 0xb5; !next && !listed && sym <= 0x100; sym++) {
            if (sym > 0xb5 && sym < 0xdf) sym = 0xdf;
            if (sym == 0xf7) continue;              /* the division sign */
            while (code == 22 || code == 23 || code == 36 || code == 37) code++;    /* not Shift and the like */
            pair[1] = sym == 0x100 ? XK_idotless : (KeySym) sym;
            XChangeKeyboardMapping(d, code, 2, pair, 1);
            printf("%d %lx\n", code++, pair[1]);
        }
    } else return 2;
    XCloseDisplay(d);
    return 0;
}

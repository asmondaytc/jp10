/* clipside.c - another program that copies and pastes, with Xlib, and not
 * always a good one
 *
 *   clipside ask SELECTION TARGET FILE [WAIT]   its text into FILE, and how it came: a
 *                 line "at once TYPE BYTES" or "INCR TYPE BYTES PIECES", or
 *                 "refused".  With WAIT it stops after the first piece until
 *                 there is a file of that name.
 *   clipside owner SELECTION    the number of the window that has it, 0 for none
 *   clipside own FILE HOW    has PRIMARY and CLIPBOARD, and says "ready", what
 *                 it is asked for, and "lost" when another takes one.  HOW is
 *                 whole     all of it at once
 *                 latin     only as STRING
 *                 other     as UTF8_STRING, but a list of numbers comes
 *                 pieces=N  INCR, N bytes at a time
 *                 dies=N    INCR in pieces of 1,000 bytes, and it ends after N of them;
 *                           with 0 before it has given anything
 *                 silent    never answers
 *                 late      answers half a second later, whoever has it by then
 *                 slow      INCR, 100 bytes at a time, 20 of those in a second
 *                 endless   INCR that does not end
 *   clipside rules WINDOW FILE       what the owner of PRIMARY, which is WINDOW, has
 *                 to give: FILE's text, in every way there is; a line for each fault
 *   clipside nine FILE    nine windows ask for PRIMARY, a long text, at once:
 *                 "8 right, 1 refused"
 *   clipside rude WINDOW  asks as programs do that end too early, or are wrong
 */
#define _DEFAULT_SOURCE
#include <X11/Xlib.h>
#include <X11/Xatom.h>
#include <locale.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static Display *d;
static Atom incr, targets;
static int broken;              /* the errors the server gave */

static int on_error(Display *x, XErrorEvent *e) { (void) x; (void) e; broken++; return 0; }
static Atom a(const char *name) { return XInternAtom(d, name, False); }
static Window new_window(void)
{
    Window w = XCreateSimpleWindow(d, DefaultRootWindow(d), 0, 0, 1, 1, 0, 0, 0);
    XSelectInput(d, w, PropertyChangeMask);
    return w;
}
static void die(const char *s) { fprintf(stderr, "clipside: %s\n", s); exit(2); }
static char *slurp(const char *name, long *n)
{
    FILE *f = fopen(name, "rb");
    char *p = malloc(1 << 27);
    if (!f || !p) die("no such file");
    *n = (long) fread(p, 1, 1 << 27, f);
    fclose(f);
    return p;
}

struct got { char *p; long n, pieces, largest; Atom type; int refused, format, in_pieces; Atom property; Time time; };

/* the next event of one kind for w; the others stay where they are */
struct wanted { Window w; int kind; };
static Bool is_it(Display *x, XEvent *e, XPointer p)
{
    struct wanted *v = (struct wanted *) p;
    (void) x;
    return e->type == v->kind && e->xany.window == v->w;
}
static XEvent next(Window w, int kind)
{
    XEvent e;
    struct wanted v;
    v.w = w;
    v.kind = kind;
    XIfEvent(d, &e, is_it, (XPointer) &v);
    return e;
}
static unsigned long take(Window w, Atom p, Atom *type, int *format, unsigned char **q)
{
    unsigned long n, left;
    if (XGetWindowProperty(d, w, p, 0, 1L << 24, True, AnyPropertyType, type, format, &n, &left, q) != Success) die("no property");
    return n;
}
/* the rest of what comes to w in p after its INCR has been taken */
static void pieces(Window w, Atom p, struct got *g, const char *wait)
{
    for (;;) {
        unsigned char *q;
        unsigned long n;
        XEvent e = next(w, PropertyNotify);
        if (e.xproperty.atom != p || e.xproperty.state != PropertyNewValue) continue;
        if (g->pieces == 1 && wait && access(wait, F_OK)) {
            puts("half");       /* the text is on its way, and waits for us */
            fflush(stdout);
            while (access(wait, F_OK)) usleep(20000);
        }
        n = take(w, p, &g->type, &g->format, &q);
        if (g->type == None) continue;      /* news of what was taken before */
        if (n == 0) return;
        g->p = realloc(g->p, (size_t) (g->n + (long) n));
        memcpy(g->p + g->n, q, n);
        g->n += (long) n;
        g->pieces++;
        if ((long) n > g->largest) g->largest = (long) n;
        XFree(q);
    }
}
static struct got ask(Window w, Atom which, Atom target, Atom p, Time t, const char *wait)
{
    struct got g;
    unsigned char *q;
    XEvent e;
    memset(&g, 0, sizeof g);
    XConvertSelection(d, which, target, p, w, t);
    e = next(w, SelectionNotify);
    g.property = e.xselection.property;
    g.time = e.xselection.time;
    if (g.property == None) { g.refused = 1; return g; }
    g.n = (long) take(w, g.property, &g.type, &g.format, &q);
    if (g.type == incr) {
        g.in_pieces = 1;
        g.n = 0;
        pieces(w, g.property, &g, wait);
    } else {
        long bytes = g.n * (g.format == 32 ? (long) sizeof(long) : g.format / 8);
        g.p = malloc((size_t) bytes + 1);
        memcpy(g.p, q, (size_t) bytes);
    }
    return g;
}

/* ---- it has them itself ------------------------------------------------ */
static void answer(XSelectionRequestEvent *r, Atom p)
{
    XEvent e;
    memset(&e, 0, sizeof e);
    e.xselection.type = SelectionNotify;
    e.xselection.requestor = r->requestor;
    e.xselection.selection = r->selection;
    e.xselection.target = r->target;
    e.xselection.property = p;
    e.xselection.time = r->time;
    XSendEvent(d, r->requestor, False, NoEventMask, &e);
    XFlush(d);
}
static int own(const char *file, const char *how)
{
    long n, at = 0, given = 0, piece = 1000;
    char *p = slurp(file, &n);
    Window w = new_window(), to = 0;
    Atom in = 0, as = 0, clipboard = a("CLIPBOARD"), utf8 = a("UTF8_STRING");
    int dies = !strncmp(how, "dies=", 5) ? atoi(how + 5) : -1, endless = !strcmp(how, "endless"), slow = !strcmp(how, "slow");
    int slowly = dies >= 0 || endless || slow || !strncmp(how, "pieces=", 7);
    if (!strncmp(how, "pieces=", 7)) piece = atol(how + 7);
    if (slow) piece = 100;
    XSetSelectionOwner(d, XA_PRIMARY, w, CurrentTime);
    XSetSelectionOwner(d, clipboard, w, CurrentTime);
    if (XGetSelectionOwner(d, XA_PRIMARY) != w) die("another has it");
    puts("ready");
    for (;;) {
        XEvent e;
        fflush(stdout);
        XNextEvent(d, &e);
        if (e.type == SelectionClear) puts("lost");
        else if (e.type == SelectionRequest) {
            XSelectionRequestEvent *r = &e.xselectionrequest;
            char *name = XGetAtomName(d, r->target);
            printf("asked %s %s\n", r->selection == clipboard ? "CLIPBOARD" : "PRIMARY", name);
            if (!strcmp(how, "silent")) continue;
            if (dies == 0) return 0;
            if (!strcmp(how, "late")) { fflush(stdout); usleep(500000); }
            if (r->target != (!strcmp(how, "latin") ? XA_STRING : utf8)) { answer(r, None); continue; }
            if (!strcmp(how, "other")) {
                long numbers[2] = { 1, 2 };
                XChangeProperty(d, r->requestor, r->property, XA_INTEGER, 32, PropModeReplace, (unsigned char *) numbers, 2);
            } else if (slowly) {
                long size = n;
                to = r->requestor;
                in = r->property;
                as = r->target;
                at = 0;
                XSelectInput(d, to, PropertyChangeMask);
                XChangeProperty(d, to, in, incr, 32, PropModeReplace, (unsigned char *) &size, 1);
            } else XChangeProperty(d, r->requestor, r->property, r->target, 8, PropModeReplace, (unsigned char *) p, (int) n);
            answer(r, r->property);
        } else if (e.type == PropertyNotify && e.xproperty.window == to && e.xproperty.atom == in && e.xproperty.state == PropertyDelete) {
            long k = n - at < piece ? n - at : piece;
            if (given++ == dies) return 0;
            if (slow) usleep(50000);
            if (endless && k == 0) { at = 0; k = piece; }
            XChangeProperty(d, to, in, as, 8, PropModeReplace, (unsigned char *) p + at, (int) k);
            at += k;
            if (k == 0) { to = 0; puts("given"); }
        }
    }
}

/* ---- the rules ---------------------------------------------------------- */
static int faults;
static void check(int ok, const char *what) { if (!ok) { printf("wrong: %s\n", what); faults++; } }
static int same(struct got *g, const char *p, long n) { return !g->refused && g->format == 8 && g->n == n && !memcmp(g->p, p, (size_t) n); }

/* asks the owner itself, as the server would, but for a window it would not take */
static void pretend(Window owner, Window asker, Atom target, Atom property)
{
    XEvent e;
    memset(&e, 0, sizeof e);
    e.xselectionrequest.type = SelectionRequest;
    e.xselectionrequest.owner = owner;
    e.xselectionrequest.requestor = asker;
    e.xselectionrequest.selection = XA_PRIMARY;
    e.xselectionrequest.target = target;
    e.xselectionrequest.property = property;
    XSendEvent(d, owner, False, NoEventMask, &e);
    XFlush(d);
}
static int rules(Window owner, const char *file)
{
    static const char *const kinds[] = { "TARGETS", "TIMESTAMP", "MULTIPLE", "UTF8_STRING", "text/plain;charset=utf-8", "TEXT", "STRING" };
    long n, k, m = 0;
    char *p = slurp(file, &n), *latin = malloc((size_t) n);
    Window w = new_window();
    Atom q = a("CLIPSIDE"), utf8 = a("UTF8_STRING"), pair = a("ATOM_PAIR");
    Atom want[6];
    struct got g;
    Time since;
    XEvent e;
    unsigned char *r;
    int format;
    Atom type;
    for (k = 0; k < n; k++) {           /* C2 and C3 begin what Latin-1 has */
        unsigned char c = (unsigned char) p[k];
        if (c < 0x80) latin[m++] = (char) c;
        else if (c == 0xC2 || c == 0xC3) { latin[m++] = (char) (c == 0xC2 ? p[k + 1] : p[k + 1] | 0x40); k++; }
        else { latin[m++] = '?'; while (k + 1 < n && (p[k + 1] & 0xC0) == 0x80) k++; }
    }
    check(XGetSelectionOwner(d, XA_PRIMARY) == owner, "the window has PRIMARY");
    g = ask(w, XA_PRIMARY, targets, q, CurrentTime, NULL);
    check(!g.refused && g.type == XA_ATOM && g.format == 32 && g.n == 7, "TARGETS is a list of 7 atoms");
    if (!g.refused && g.format == 32)
        for (k = 0; k < 7; k++) {
            long j, there = 0;
            for (j = 0; j < g.n; j++) there |= ((Atom *) g.p)[j] == a(kinds[k]);
            check((int) there, kinds[k]);
        }
    g = ask(w, XA_PRIMARY, a("TIMESTAMP"), q, CurrentTime, NULL);
    check(!g.refused && g.type == XA_INTEGER && g.format == 32 && g.n == 1, "TIMESTAMP is a number");
    since = g.refused ? 0 : (Time) *(long *) g.p;
    check(since != 0, "the time it is had since is the click's, not 0");
    for (k = 3; k < 6; k++) {
        g = ask(w, XA_PRIMARY, a(kinds[k]), q, CurrentTime, NULL);
        check(same(&g, p, n) && g.type == (k == 5 ? utf8 : a(kinds[k])), kinds[k]);
    }
    g = ask(w, XA_PRIMARY, XA_STRING, q, CurrentTime, NULL);
    check(same(&g, latin, m) && g.type == XA_STRING, "STRING is Latin-1, with ? for the rest");
    g = ask(w, XA_PRIMARY, a("image/png"), q, CurrentTime, NULL);
    check(g.refused, "a picture is refused");
    g = ask(w, XA_PRIMARY, utf8, q, since, NULL);
    check(same(&g, p, n) && g.time == since, "asked with the time it has it since, and told so");
    g = ask(w, XA_PRIMARY, utf8, q, since - 1, NULL);
    check(g.refused, "asked for the time before, when another had it: refused");
    /* an old program names no property: the target's name is it.  Xlib's own
     * call will not do for that; the server passes it on */
    XConvertSelection(d, XA_PRIMARY, utf8, None, w, CurrentTime);
    e = next(w, SelectionNotify);
    check(e.xselection.property == utf8, "no property given: the target's name");
    if (e.xselection.property == utf8) check((long) take(w, utf8, &type, &format, &r) == n && !memcmp(r, p, (size_t) n), "and the text in it");
    /* MULTIPLE: three at once, one of them nonsense */
    want[0] = utf8;        want[1] = a("ONE");
    want[2] = a("NONSENSE"); want[3] = a("TWO");
    want[4] = XA_STRING;   want[5] = a("THREE");
    XChangeProperty(d, w, q, pair, 32, PropModeReplace, (unsigned char *) want, 6);
    XConvertSelection(d, XA_PRIMARY, a("MULTIPLE"), q, w, CurrentTime);
    e = next(w, SelectionNotify);
    check(e.xselection.property == q, "MULTIPLE is answered");
    if (e.xselection.property == q) {
        k = (long) take(w, q, &type, &format, &r);
        check(k == 6 && format == 32 && ((Atom *) r)[1] == a("ONE") && ((Atom *) r)[3] == None && ((Atom *) r)[5] == a("THREE"),
              "MULTIPLE says which of them it does not have");
        check((long) take(w, a("ONE"), &type, &format, &r) == n && !memcmp(r, p, (size_t) n) && type == utf8, "MULTIPLE's first");
        check((long) take(w, a("THREE"), &type, &format, &r) == m && !memcmp(r, latin, (size_t) m) && type == XA_STRING, "MULTIPLE's third");
    }
    XConvertSelection(d, XA_PRIMARY, a("MULTIPLE"), a("NOT_THERE"), w, CurrentTime);
    e = next(w, SelectionNotify);
    check(e.xselection.property == None, "MULTIPLE with no list is refused");
    check(broken == 0, "no error from the server");
    printf("%d wrong\n", faults);
    return faults != 0;
}
static int nine(const char *file)
{
    Window w[9];
    Atom said[9], type, q = a("CLIPSIDE");
    unsigned char *r;
    long n;
    char *p = slurp(file, &n);
    int k, format, right = 0, refused = 0;
    for (k = 0; k < 9; k++) w[k] = new_window();
    for (k = 0; k < 9; k++) XConvertSelection(d, XA_PRIMARY, a("UTF8_STRING"), q, w[k], CurrentTime);
    for (k = 0; k < 9; k++) said[k] = next(w[k], SelectionNotify).xselection.property;
    for (k = 0; k < 9; k++) {
        struct got g;
        memset(&g, 0, sizeof g);
        if (said[k] == None) { refused++; continue; }
        take(w[k], q, &type, &format, &r);
        if (type != incr) continue;
        pieces(w[k], q, &g, NULL);
        right += g.format == 8 && g.n == n && !memcmp(g.p, p, (size_t) n);
    }
    printf("%d right, %d refused\n", right, refused);
    return 0;
}

static int rude(Window owner)
{
    Atom q = a("CLIPSIDE"), utf8 = a("UTF8_STRING"), type;
    unsigned char *r;
    int format, k;
    Window w;
    XEvent e;
    for (k = 0; k < 3; k++) {           /* it ends before, or after, a piece */
        w = new_window();
        XConvertSelection(d, XA_PRIMARY, utf8, q, w, CurrentTime);
        if (k > 0) {
            next(w, SelectionNotify);
            take(w, q, &type, &format, &r);
            if (k == 2) {
                do e = next(w, PropertyNotify); while (e.xproperty.state != PropertyNewValue);
                take(w, q, &type, &format, &r);
            }
        }
        XDestroyWindow(d, w);
        XSync(d, False);
        usleep(50000);
    }
    w = new_window();
    XSync(d, False);
    pretend(owner, 0x1234567, utf8, q);             /* no such window */
    pretend(owner, 0x1234567, a("MULTIPLE"), q);
    pretend(owner, 0x1234567, targets, q);
    pretend(owner, w, utf8, 0x1ffffff0);            /* no such property */
    pretend(owner, w, 0x1ffffff0, q);
    pretend(owner, owner, utf8, q);                 /* it asks itself */
    pretend(owner, DefaultRootWindow(d), utf8, q);
    memset(&e, 0, sizeof e);                        /* an answer to nothing, and news of others */
    e.xselection.type = SelectionNotify;
    e.xselection.requestor = owner;
    e.xselection.selection = XA_PRIMARY;
    e.xselection.target = utf8;
    e.xselection.property = q;
    XSendEvent(d, owner, False, NoEventMask, &e);
    memset(&e, 0, sizeof e);
    e.xdestroywindow.type = DestroyNotify;
    e.xdestroywindow.event = owner;
    e.xdestroywindow.window = w;
    XSendEvent(d, owner, False, NoEventMask, &e);
    memset(&e, 0, sizeof e);
    e.xproperty.type = PropertyNotify;
    e.xproperty.window = owner;
    e.xproperty.atom = q;
    XSendEvent(d, owner, False, NoEventMask, &e);
    for (k = 0; k < 4; k++) XConvertSelection(d, XA_PRIMARY, utf8, q, new_window(), CurrentTime);
    XSync(d, False);
    usleep(100000);
    puts("done");
    fflush(stdout);
    _exit(0);                                       /* with four on their way */
}

int main(int argc, char **argv)
{
    setlocale(LC_ALL, "C.UTF-8");
    if (argc < 3 || !(d = XOpenDisplay(NULL))) { fprintf(stderr, "clipside: no display, or no arguments\n"); return 2; }
    XSetErrorHandler(on_error);
    alarm(60);
    incr = a("INCR");
    targets = a("TARGETS");
    if (!strcmp(argv[1], "ask") && argc > 4) {
        struct got g = ask(new_window(), a(argv[2]), a(argv[3]), a("CLIPSIDE"), CurrentTime, argc > 5 ? argv[5] : NULL);
        FILE *f = fopen(argv[4], "wb");
        if (!f) die("the file cannot be written");
        if (g.refused) puts("refused");
        else {
            fwrite(g.p, 1, (size_t) g.n, f);
            printf(g.in_pieces ? "INCR %s %ld %ld\n" : "at once %s %ld\n", XGetAtomName(d, g.type), g.n, g.pieces);
        }
        return fclose(f) != 0;
    }
    if (!strcmp(argv[1], "owner")) return printf("%lu\n", XGetSelectionOwner(d, a(argv[2]))) < 0;
    if (!strcmp(argv[1], "own") && argc > 3) return own(argv[2], argv[3]);
    if (!strcmp(argv[1], "rules") && argc > 3) return rules(strtoul(argv[2], NULL, 0), argv[3]);
    if (!strcmp(argv[1], "nine")) return nine(argv[2]);
    if (!strcmp(argv[1], "rude")) return rude(strtoul(argv[2], NULL, 0));
    return 2;
}

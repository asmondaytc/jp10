/* xfake.c - an X server that goes wrong
 *
 *   xfake HOW ... > number &
 *
 * Listens as a display no one else uses, writes its number on a line, takes
 * one connection, treats it as told, and ends.  REAL is the number of a real
 * display, which it stands in front of.
 *
 *   refuse TEXT          says no, for this reason
 *   more TEXT            asks for more proof of who it is
 *   silent               takes the connection and says nothing
 *   hangup               closes it at once
 *   say HEX              sends these bytes, and then waits
 *   change AT HEX REAL   the real one, with other bytes AT its first answer
 *   pieces N REAL        the real one, N bytes at a time both ways
 *   cut N REAL           the real one, and closes after N bytes of answers
 *   stall N REAL         the real one; after N bytes of requests it reads no
 *                        more, waits half a second, and closes
 *   log FILE REAL        the real one; what is asked of it, a line each into
 *                        FILE: the request's number, and for a filled part
 *                        (70) or a picture (72) x, y, width, height, bytes
 *   raw FILE REAL        the real one; what is asked of it, byte for byte, into FILE
 *   freeze FILE REAL     the real one; while FILE is there it reads nothing */
#define _GNU_SOURCE
#include <errno.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

static char mine[108];

static void gone(int sig) { unlink(mine); _exit(sig == SIGALRM ? 3 : 1); }
static void bye(int status) { unlink(mine); exit(status); }

static void path(struct sockaddr_un *a, int n)
{
    static const struct sockaddr_un none;
    *a = none;
    a->sun_family = AF_UNIX;
    snprintf(a->sun_path, sizeof a->sun_path, "/tmp/.X11-unix/X%d", n);
}

static int all(int fd, const unsigned char *p, long n)
{
    while (n > 0) {
        ssize_t k = send(fd, p, (size_t) n, MSG_NOSIGNAL);
        if (k <= 0) return -1;
        p += k;
        n -= k;
    }
    return 0;
}

static long hex(const char *s, unsigned char *to)
{
    long n = 0;
    unsigned b;
    while (*s && sscanf(s, "%2x", &b) == 1) { to[n++] = (unsigned char) b; s += 2; }
    return n;
}

static void answer(int fd, int kind, const char *text)
{
    unsigned char b[300] = { 0 };
    long n = (long) strlen(text), k;
    k = (n + 3) / 4;
    b[0] = (unsigned char) kind;
    b[1] = kind == 0 ? (unsigned char) n : 0;
    b[2] = 11;
    b[6] = (unsigned char) k;
    memcpy(b + 8, text, (size_t) n);
    all(fd, b, 8 + 4 * k);
}

/* n more bytes of what the program sends: the requests that are whole */
static void note(FILE *f, const unsigned char *p, long n)
{
    static unsigned char kept[1 << 19];
    static long have, begun;
    long at = 0, bytes;
    if (have + n > (long) sizeof kept) bye(2);
    memcpy(kept + have, p, (size_t) n);
    have += n;
    if (!begun) {                       /* the first message is of another kind */
        if (have < 12) return;
        at = 12 + (kept[6] + 256 * kept[7] + 3) / 4 * 4 + (kept[8] + 256 * kept[9] + 3) / 4 * 4;
        if (have < at) return;
        begun = 1;
    }
    for (; have - at >= 4; at += bytes) {
        const unsigned char *r = kept + at;
        bytes = 4 * (r[2] + 256L * r[3]);
        if (bytes < 4 || have - at < bytes) break;
#define TWO(i) (r[i] + 256 * r[(i) + 1])
        if (r[0] == 70) fprintf(f, "70 %d %d %d %d %ld\n", TWO(12), TWO(14), TWO(16), TWO(18), bytes);
        else if (r[0] == 72) fprintf(f, "72 %d %d %d %d %ld\n", TWO(16), TWO(18), TWO(12), TWO(14), bytes);
        else fprintf(f, "%d\n", r[0]);
    }
    memmove(kept, kept + at, (size_t) (have - at));
    have -= at;
    fflush(f);
}

int main(int argc, char **argv)
{
    static unsigned char buf[1 << 16];
    unsigned char other[256];
    const char *how = argc > 1 ? argv[1] : "";
    long most = sizeof buf, stop = -1, stall = -1, at = -1, n_other = 0, down = 0, up = 0;
    struct sockaddr_un a;
    FILE *log = NULL, *raw = NULL;
    int s, n, fd, real, i;
    if (argc < 2) return 2;
    signal(SIGALRM, gone); signal(SIGTERM, gone); signal(SIGHUP, gone); signal(SIGINT, gone);
    alarm(60);
    s = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    for (n = 4000 + (int) getpid() % 20000; ; n++) {
        path(&a, n);
        if (bind(s, (struct sockaddr *) &a, sizeof a) == 0) break;
        if (errno != EADDRINUSE || n > 30000) { perror("xfake: bind"); return 2; }
    }
    strcpy(mine, a.sun_path);
    if (listen(s, 1)) bye(2);
    printf("%d\n", n);
    fflush(stdout);
    fd = accept(s, NULL, NULL);
    if (fd < 0) bye(2);
    if (!strcmp(how, "hangup")) bye(0);
    if (!strcmp(how, "refuse") || !strcmp(how, "more") || !strcmp(how, "say")) {
        long k = read(fd, buf, sizeof buf);
        if (k <= 0 || argc < 3) bye(2);
        if (how[0] == 's') all(fd, buf, hex(argv[2], buf));
        else answer(fd, how[0] == 'r' ? 0 : 2, argv[2]);
    }
    if (strcmp(how, "change") && strcmp(how, "pieces") && strcmp(how, "cut") && strcmp(how, "stall")
        && strcmp(how, "log") && strcmp(how, "raw") && strcmp(how, "freeze")) {
        while (read(fd, buf, sizeof buf) > 0) ;
        bye(0);
    }
    if (argc < (how[0] == 'c' && how[1] == 'h' ? 5 : 4)) bye(2);
    if (!strcmp(how, "change")) { at = atol(argv[2]); n_other = hex(argv[3], other); }
    if (!strcmp(how, "pieces")) most = atol(argv[2]);
    if (!strcmp(how, "cut")) stop = atol(argv[2]);
    if (!strcmp(how, "stall")) stall = atol(argv[2]);
    if (!strcmp(how, "log") && !(log = fopen(argv[2], "w"))) bye(2);
    if (!strcmp(how, "raw") && !(raw = fopen(argv[2], "w"))) bye(2);
    path(&a, atoi(argv[argc - 1]));
    real = socket(AF_UNIX, SOCK_STREAM, 0);
    if (connect(real, (struct sockaddr *) &a, sizeof a)) { perror("xfake: connect"); bye(2); }
    if (stop == 0) bye(0);
    for (;;) {
        struct pollfd p[2] = { { fd, POLLIN, 0 }, { real, POLLIN, 0 } };
        while (how[0] == 'f' && access(argv[2], F_OK) == 0) usleep(20000);
        if (poll(p, 2, how[0] == 'f' ? 50 : -1) < 0) bye(2);
        if (p[0].revents) {
            long k = read(fd, buf, (size_t) most);
            if (k <= 0 || all(real, buf, k)) bye(0);
            if (log) note(log, buf, k);
            if (raw) { fwrite(buf, 1, (size_t) k, raw); fflush(raw); }
            up += k;
            if (stall >= 0 && up >= stall) { usleep(500000); bye(0); }
        }
        if (p[1].revents) {
            long k = read(real, buf, (size_t) most);
            if (k <= 0) bye(0);
            if (stop >= 0 && down + k > stop) k = stop - down;
            for (i = 0; i < n_other; i++)
                if (at + i >= down && at + i < down + k) buf[at + i - down] = other[i];
            if (all(fd, buf, k)) bye(0);
            down += k;
            if (down == stop) bye(0);
        }
    }
}

/*
 * ptyrun.c - run a program in a pseudo-terminal, as a person at a
 * terminal would (stage 7's tests of term and menu).
 *
 *   ptyrun OUTPUT SCRIPT PROGRAM [ARGS...]
 *
 * The program gets a new pseudo-terminal of 24 rows and 80 columns as its
 * standard input, output and error, and as its controlling terminal.
 * SCRIPT is a file of steps, one on each line:
 *
 *   send TEXT       type TEXT; \e is Escape, \r Enter, \n, \t, \\ and
 *                   \xNN any byte
 *   wait MS         wait MS milliseconds
 *   expect TEXT     wait (up to 20 s) until the output since the last
 *                   expect holds TEXT, with the same escapes
 *   resize R C      make the window R rows and C columns
 *   count TEXT      print how many times TEXT is in the output so far
 *   quiet MS        wait until nothing has come for MS milliseconds (20 s at
 *                   most), and print "at N": the bytes of output so far
 *
 * Afterwards it waits (up to 5 s) for the program to end, and writes all
 * it printed to OUTPUT.  On standard output it says:
 *
 *   status N             the exit status, or 128 + the signal
 *   settings same        the terminal's settings afterwards are the same
 *                        as before it started, byte for byte
 *   settings differ: ... or which field is not
 *
 * It exits with 0, or 3 if an expect or the wait for the end timed out.
 * It uses POSIX calls, so it asks for them below.
 */
#define _XOPEN_SOURCE 600
#define _DEFAULT_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

static char *out;               /* everything the program printed */
static size_t nout, room_out;
static FILE *saved;             /* OUTPUT, written as it comes: whoever runs
                                   ptyrun may stop it at any time */
static size_t mark;             /* where the last expect found its text */
static int master = -1;

static long now_ms(void)
{
    struct timeval tv;

    gettimeofday(&tv, NULL);
    return tv.tv_sec * 1000L + tv.tv_usec / 1000;
}

/* Read what the program printed, for up to ms milliseconds. */
static void drain(int ms)
{
    long end = now_ms() + ms;

    for (;;) {
        struct pollfd p;
        long left = end - now_ms();
        char buf[4096];
        ssize_t n;

        if (left < 0)
            left = 0;
        p.fd = master;
        p.events = POLLIN;
        if (poll(&p, 1, (int)left) <= 0)
            return;
        n = read(master, buf, sizeof buf);
        if (n <= 0)
            return;
        if (nout + (size_t)n > room_out) {
            room_out = (nout + (size_t)n) * 2;
            out = realloc(out, room_out);
            if (out == NULL) {
                perror("ptyrun");
                exit(2);
            }
        }
        memcpy(out + nout, buf, (size_t)n);
        nout += (size_t)n;
        fwrite(buf, 1, (size_t)n, saved);
        fflush(saved);
        if (left == 0)
            return;
    }
}

/* TEXT with its escapes worked out; returns its length. */
static size_t unescape(const char *s, char *to)
{
    size_t n = 0;

    while (*s != '\0' && *s != '\n') {
        if (*s != '\\') {
            to[n++] = *s++;
            continue;
        }
        s++;
        switch (*s) {
        case 'e': to[n++] = 27; s++; break;
        case 'r': to[n++] = '\r'; s++; break;
        case 'n': to[n++] = '\n'; s++; break;
        case 't': to[n++] = '\t'; s++; break;
        case '\\': to[n++] = '\\'; s++; break;
        case 'x': {
            char hex[3] = { s[1], s[2], 0 };

            to[n++] = (char)strtol(hex, NULL, 16);
            s += 3;
            break;
        }
        default:
            fprintf(stderr, "ptyrun: unknown escape \\%c\n", *s);
            exit(2);
        }
    }
    return n;
}

static int find(const char *text, size_t len, size_t from, size_t *at)
{
    size_t i;

    for (i = from; i + len <= nout; i++)
        if (memcmp(out + i, text, len) == 0) {
            *at = i;
            return 1;
        }
    return 0;
}

int main(int argc, char **argv)
{
    struct termios before, after;
    struct winsize ws;
    FILE *script;
    char line[4096], text[4096];
    int slave, status = 0, timed_out = 0;
    pid_t pid;
    long end;

    if (argc < 4) {
        fprintf(stderr, "usage: ptyrun OUTPUT SCRIPT PROGRAM [ARGS...]\n");
        return 2;
    }
    saved = fopen(argv[1], "wb");
    if (saved == NULL) {
        perror(argv[1]);
        return 2;
    }
    master = posix_openpt(O_RDWR | O_NOCTTY);
    if (master < 0 || grantpt(master) != 0 || unlockpt(master) != 0) {
        perror("ptyrun: a pseudo-terminal");
        return 2;
    }
    slave = open(ptsname(master), O_RDWR | O_NOCTTY);
    if (slave < 0) {
        perror("ptyrun: its other end");
        return 2;
    }
    ws.ws_row = 24;
    ws.ws_col = 80;
    ws.ws_xpixel = ws.ws_ypixel = 0;
    ioctl(master, TIOCSWINSZ, &ws);
    if (tcgetattr(slave, &before) != 0) {
        perror("ptyrun: tcgetattr");
        return 2;
    }

    pid = fork();
    if (pid == 0) {
        setsid();
        ioctl(slave, TIOCSCTTY, 0);
        dup2(slave, 0);
        dup2(slave, 1);
        dup2(slave, 2);
        close(master);
        if (slave > 2)
            close(slave);
        execv(argv[3], argv + 3);
        perror("ptyrun: exec");
        _exit(127);
    }

    script = fopen(argv[2], "r");
    if (script == NULL) {
        perror(argv[2]);
        return 2;
    }
    drain(100);                     /* let it start */
    while (fgets(line, sizeof line, script) != NULL) {
        if (strncmp(line, "send ", 5) == 0) {
            size_t n = unescape(line + 5, text);

            if (write(master, text, n) != (ssize_t)n)
                perror("ptyrun: send");
            drain(20);
        } else if (strncmp(line, "wait ", 5) == 0) {
            drain(atoi(line + 5));
        } else if (strncmp(line, "expect ", 7) == 0) {
            size_t n = unescape(line + 7, text), at;

            end = now_ms() + 20000;
            while (!find(text, n, mark, &at) && now_ms() < end)
                drain(50);
            if (!find(text, n, mark, &at)) {
                printf("expect timed out: %s", line + 7);
                timed_out = 1;
                break;
            }
            mark = at + n;
        } else if (strncmp(line, "resize ", 7) == 0) {
            int r, c;

            if (sscanf(line + 7, "%d %d", &r, &c) == 2) {
                ws.ws_row = (unsigned short)r;
                ws.ws_col = (unsigned short)c;
                ioctl(master, TIOCSWINSZ, &ws);
            }
            drain(20);
        } else if (strncmp(line, "quiet ", 6) == 0) {
            size_t was;

            end = now_ms() + 20000;
            do {
                was = nout;
                drain(atoi(line + 6));
            } while (nout != was && now_ms() < end);
            printf("at %lu\n", (unsigned long)nout);
        } else if (strncmp(line, "count ", 6) == 0) {
            size_t n = unescape(line + 6, text), at, from = 0;
            int count = 0;

            drain(50);
            while (find(text, n, from, &at)) {
                count++;
                from = at + 1;
            }
            printf("count %d\n", count);
        }
    }
    fclose(script);

    /* Wait for the end, still reading what it prints. */
    end = now_ms() + 5000;
    for (;;) {
        pid_t w = waitpid(pid, &status, WNOHANG);

        if (w == pid)
            break;
        if (now_ms() > end) {
            printf("the program did not end\n");
            kill(pid, SIGKILL);
            waitpid(pid, &status, 0);
            timed_out = 1;
            break;
        }
        drain(20);
    }
    drain(50);

    if (WIFEXITED(status))
        printf("status %d\n", WEXITSTATUS(status));
    else
        printf("status %d\n", 128 + WTERMSIG(status));
    tcgetattr(slave, &after);
    if (memcmp(&before, &after, sizeof before) == 0)
        printf("settings same\n");
    else {
        printf("settings differ:");
        if (before.c_iflag != after.c_iflag) printf(" iflag");
        if (before.c_oflag != after.c_oflag) printf(" oflag");
        if (before.c_cflag != after.c_cflag) printf(" cflag");
        if (before.c_lflag != after.c_lflag) printf(" lflag");
        if (memcmp(before.c_cc, after.c_cc, sizeof before.c_cc) != 0) printf(" cc");
        printf("\n");
    }

    if (fclose(saved) != 0) {
        perror(argv[1]);
        return 2;
    }
    return timed_out ? 3 : 0;
}

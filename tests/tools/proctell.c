/*
 * proctell.c - what a program finds when it is started, for the tests of
 * the process library: the same started by sh and by processdrive must say
 * the same.
 *
 *   proctell tell [ARGUMENTS]   its arguments, its environment, the files
 *                               it has open, the signals it was given
 *                               ignored or blocked
 *   proctell where FILE         into FILE: "leader" when it is the first
 *                               of a session of its own or "member", its
 *                               parent, and what files 0, 1 and 2 are
 *   proctell flood N M          N bytes to standard output and to standard
 *                               error, in turns, before it reads a byte;
 *                               then it reads all, and writes M bytes and
 *                               how many it read
 *   proctell end N              ends by signal N
 */
#define _DEFAULT_SOURCE
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

extern char **environ;

static void fill(int fd, long n)
{
    char block[1000];

    memset(block, fd == 1 ? 'o' : 'e', sizeof block);
    while (n > 0) {
        long k = n < 1000 ? n : 1000;

        if (write(fd, block, (size_t)k) != k)
            exit(9);
        n -= k;
    }
}

int main(int argc, char **argv)
{
    int i;

    if (argc >= 2 && strcmp(argv[1], "tell") == 0) {
        sigset_t blocked;

        for (i = 0; i < argc; i++)
            printf("argument %d [%s]\n", i, argv[i]);
        for (i = 0; environ[i] != NULL; i++)
            if (strncmp(environ[i], "_=", 2) != 0)
                printf("environment [%s]\n", environ[i]);
        for (i = 0; i < 1024; i++)
            if (fcntl(i, F_GETFD) != -1)
                printf("file %d\n", i);
        sigprocmask(SIG_BLOCK, NULL, &blocked);
        for (i = 1; i < 32; i++) {
            struct sigaction now;

            if (sigaction(i, NULL, &now) == 0 && now.sa_handler == SIG_IGN)
                printf("ignored %d\n", i);
            if (sigismember(&blocked, i) == 1)
                printf("blocked %d\n", i);
        }
        return 7;
    }
    if (argc == 3 && strcmp(argv[1], "where") == 0) {
        char name[64], what[200], tmp[4096];     /* (two of these can run at once) */
        FILE *f;

        snprintf(tmp, sizeof tmp, "%s.%ld", argv[2], (long)getpid());
        f = fopen(tmp, "w");
        if (f == NULL)
            return 9;
        /* the one in the middle has gone when this one's parent changes */
        for (i = 0; i < 500 && getppid() == getsid(0); i++)
            usleep(10000);
        fprintf(f, "%s\n", getsid(0) == getsid(getppid()) ? "member" : "apart");
        for (i = 0; i < 3; i++) {
            ssize_t n;

            snprintf(name, sizeof name, "/proc/self/fd/%d", i);
            n = readlink(name, what, sizeof what - 1);
            what[n > 0 ? n : 0] = '\0';
            fprintf(f, "%d %s\n", i, what);
        }
        fclose(f);
        return rename(tmp, argv[2]) == 0 ? 0 : 9;
    }
    if (argc == 4 && strcmp(argv[1], "flood") == 0) {
        long n = atol(argv[2]), m = atol(argv[3]), got = 0, k, done;
        char block[1000];

        for (done = 0; done < n; done += 1000) {
            fill(1, n - done < 1000 ? n - done : 1000);
            fill(2, n - done < 1000 ? n - done : 1000);
        }
        while ((k = (long)read(0, block, sizeof block)) > 0)
            got += k;
        fill(1, m);
        printf("read %ld\n", got);
        return 0;
    }
    if (argc == 3 && strcmp(argv[1], "end") == 0) {
        raise(atoi(argv[2]));
        return 9;
    }
    fprintf(stderr, "usage: proctell tell|where|flood|end ...\n");
    return 2;
}

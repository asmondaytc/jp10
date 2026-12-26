/*
 * bothwait.c - end programs that wait for each other for ever.
 *
 *   bothwait COMMAND [ARGUMENTS]
 *
 * Runs COMMAND, and ends with its status, 128 + N for signal N.  When COMMAND
 * and all it started have been asleep for two seconds, and none was awake once,
 * it looks at what each of their threads waits for.  They are stuck when every
 * one waits, with no time limit, for the end of a program it started, or for
 * pipes that nobody else holds: then nobody is left to wake them.  They are
 * killed, it says so on standard error, and the status is 99.
 *
 * Anything else may still wake up, and is left alone: a sleep, a wait with a
 * time limit, a terminal, a socket, a lock.  Only an alarm cannot be seen from
 * outside: COMMAND must not wait for a pipe and count on one.  None of this
 * depends on how busy the computer is: a program that waits for its turn, or
 * for a disk, is not asleep.
 */
#define _DEFAULT_SOURCE
#include <ctype.h>
#include <dirent.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#define MOST 4096
static int pids[MOST], parents[MOST], ours[MOST];
static char states[MOST];
static int n;

static void look(void)
{
    DIR *d = opendir("/proc");
    struct dirent *e;

    n = 0;
    while (d != NULL && (e = readdir(d)) != NULL && n < MOST) {
        char path[300], line[600], *end;
        FILE *f;

        if (!isdigit((unsigned char)e->d_name[0]))
            continue;
        snprintf(path, sizeof path, "/proc/%s/stat", e->d_name);
        if ((f = fopen(path, "r")) == NULL)
            continue;
        end = fgets(line, sizeof line, f) != NULL ? strrchr(line, ')') : NULL;
        fclose(f);
        if (end == NULL || sscanf(end + 1, " %c %d", &states[n], &parents[n]) != 2)
            continue;
        pids[n] = atoi(e->d_name);
        ours[n++] = 0;
    }
    if (d != NULL)
        closedir(d);
}

/* Marks what this program started, and what that did */
static void mark(void)
{
    int i, j, more = 1;

    while (more)
        for (more = i = 0; i < n; i++) {
            if (ours[i])
                continue;
            for (j = 0; j < n && !(ours[j] && pids[j] == parents[i]); j++)
                ;
            if (parents[i] == getpid() || j < n)
                ours[i] = more = 1;
        }
}

/* A number that changes when a thread of theirs wakes, starts or ends; 0 when
 * one is awake */
static unsigned long asleep(void)
{
    unsigned long sum = 1;
    int i;

    look();
    mark();
    for (i = 0; i < n; i++) {
        char path[300], line[200];
        struct dirent *e;
        DIR *d;

        if (!ours[i] || states[i] == 'Z')
            continue;
        snprintf(path, sizeof path, "/proc/%d/task", pids[i]);
        if ((d = opendir(path)) == NULL)
            return 0;
        while ((e = readdir(d)) != NULL) {
            unsigned long times;
            FILE *f;

            if (!isdigit((unsigned char)e->d_name[0]))
                continue;
            sum = sum * 1000003 + strtoul(e->d_name, NULL, 10);
            snprintf(path, sizeof path, "/proc/%d/task/%.20s/status", pids[i], e->d_name);
            if ((f = fopen(path, "r")) == NULL) {
                closedir(d);
                return 0;
            }
            while (fgets(line, sizeof line, f) != NULL) {
                if (strncmp(line, "State:", 6) == 0 && line[6 + strspn(line + 6, " \t")] != 'S')
                    sum = 0;
                if (strstr(line, "voluntary_ctxt_switches:") != NULL
                    && sscanf(strchr(line, ':') + 1, "%lu", &times) == 1)
                    sum = sum * 1000003 + times;
                if (sum == 0)
                    break;
            }
            fclose(f);
            if (sum == 0) {
                closedir(d);
                return 0;
            }
        }
        closedir(d);
    }
    return sum;
}

/* Is descriptor FD of process PID a pipe that only they hold?  Then nobody else
 * writes to it, reads it or closes it.  A process whose descriptors cannot be
 * seen is another user's. */
static int only_theirs(int pid, long fd)
{
    char path[300], pipe[64], other[64];
    ssize_t k;
    int i;

    snprintf(path, sizeof path, "/proc/%d/fd/%ld", pid, fd);
    k = readlink(path, pipe, sizeof pipe - 1);
    if (k < 0 || strncmp(pipe, "pipe:", 5) != 0)
        return 0;
    pipe[k] = 0;
    for (i = 0; i < n; i++) {
        struct dirent *e;
        DIR *d;

        if (ours[i])
            continue;
        snprintf(path, sizeof path, "/proc/%d/fd", pids[i]);
        if ((d = opendir(path)) == NULL)
            continue;
        while ((e = readdir(d)) != NULL) {
            snprintf(path, sizeof path, "/proc/%d/fd/%.20s", pids[i], e->d_name);
            k = readlink(path, other, sizeof other - 1);
            if (k < 0)
                continue;
            other[k] = 0;
            if (strcmp(pipe, other) == 0) {
                closedir(d);
                return 0;
            }
        }
        closedir(d);
    }
    return 1;
}

/* Are all the descriptors of a poll pipes that only they hold? */
static int polls_theirs(int pid, unsigned long at, unsigned long count)
{
    struct pollfd p[16];
    char path[64];
    unsigned long i;
    ssize_t got;
    int mem;

    if (count > sizeof p / sizeof *p)
        return 0;
    snprintf(path, sizeof path, "/proc/%d/mem", pid);
    if ((mem = open(path, O_RDONLY)) < 0)
        return 0;
    got = pread(mem, p, count * sizeof *p, (off_t)at);
    close(mem);
    if (got != (ssize_t)(count * sizeof *p))
        return 0;
    for (i = 0; i < count; i++)
        if (p[i].fd >= 0 && !only_theirs(pid, p[i].fd))
            return 0;
    return 1;
}

/* Does this thread wait for something only they can do? */
static int waits_for_them(int pid, const char *thread)
{
    char path[300];
    unsigned long a[4];
    long call;
    int got;
    FILE *f;

    snprintf(path, sizeof path, "/proc/%d/task/%.20s/syscall", pid, thread);
    if ((f = fopen(path, "r")) == NULL)
        return 0;
    got = fscanf(f, "%ld %lx %lx %lx %lx", &call, &a[0], &a[1], &a[2], &a[3]);
    fclose(f);
    if (got != 5)
        return 0;                   /* "running" */
    switch (call) {
    case SYS_read: case SYS_write: case SYS_readv: case SYS_writev:
        return only_theirs(pid, (long)a[0]);
    case SYS_splice:                /* cat */
        return only_theirs(pid, (long)a[0]) && only_theirs(pid, (long)a[2]);
    case SYS_poll:
        return (int)a[2] < 0 && polls_theirs(pid, a[0], a[1]);
    case SYS_ppoll:
        return a[2] == 0 && polls_theirs(pid, a[0], a[1]);
    case SYS_wait4: case SYS_waitid:
        return 1;
    }
    return 0;
}

static int stuck(void)
{
    int i;

    for (i = 0; i < n; i++) {
        char path[64];
        struct dirent *e;
        DIR *d;

        if (!ours[i] || states[i] == 'Z')
            continue;
        snprintf(path, sizeof path, "/proc/%d/task", pids[i]);
        if ((d = opendir(path)) == NULL)
            return 0;
        while ((e = readdir(d)) != NULL)
            if (isdigit((unsigned char)e->d_name[0]) && !waits_for_them(pids[i], e->d_name)) {
                closedir(d);
                return 0;
            }
        closedir(d);
    }
    return 1;
}

int main(int argc, char **argv)
{
    unsigned long was = 0, now;
    int status, same = 0, i;
    pid_t pid, got;

    if (argc < 2 || prctl(PR_SET_CHILD_SUBREAPER, 1, 0, 0, 0) != 0) {
        fprintf(stderr, "usage: bothwait COMMAND [ARGUMENTS]\n");
        return 125;
    }
    pid = fork();
    if (pid == 0) {
        execvp(argv[1], argv + 1);
        _exit(127);
    }
    while ((got = waitpid(-1, &status, WNOHANG)) != pid) {
        if (got > 0)
            continue;               /* one that COMMAND left behind */
        now = asleep();
        same = now != 0 && now == was ? same + 1 : 0;
        was = now;
        if (same >= 200 && !stuck())
            same = 0;               /* look again in two seconds */
        if (same >= 200) {          /* of 10 ms and more */
            for (i = 0; i < n; i++)
                if (ours[i])
                    kill(pids[i], SIGKILL);
            fprintf(stderr, "all of them sleep, and nobody is left to wake them\n");
            return 99;
        }
        usleep(10000);
    }
    return WIFSIGNALED(status) ? 128 + WTERMSIG(status) : WEXITSTATUS(status);
}

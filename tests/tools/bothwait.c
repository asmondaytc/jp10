/*
 * bothwait.c - end programs that wait for each other for ever.
 *
 *   bothwait COMMAND [ARGUMENTS]
 *
 * Runs COMMAND, which must not wait for a time, and ends with its status,
 * 128 + N for signal N.  When COMMAND and all it started have been asleep for
 * two seconds, and none was awake once, nobody is left to wake them: they are
 * killed, it says so on standard error, and the status is 99.  This does not
 * depend on how busy the computer is: a program that waits for its turn, or
 * for a disk, is not asleep.
 */
#define _DEFAULT_SOURCE
#include <ctype.h>
#include <dirent.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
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

/* A number that changes when one of them wakes, starts or ends; 0 when one is awake */
static unsigned long asleep(void)
{
    unsigned long sum = 1;
    int i;

    look();
    mark();
    for (i = 0; i < n; i++) {
        char path[64], line[200];
        unsigned long times;
        FILE *f;

        if (!ours[i] || states[i] == 'Z')
            continue;
        if (states[i] != 'S')
            return 0;
        sum = sum * 1000003 + (unsigned long)pids[i];
        snprintf(path, sizeof path, "/proc/%d/status", pids[i]);
        if ((f = fopen(path, "r")) == NULL)
            return 0;
        while (fgets(line, sizeof line, f) != NULL)
            if (strstr(line, "voluntary_ctxt_switches:") != NULL
                && sscanf(strchr(line, ':') + 1, "%lu", &times) == 1)
                sum = sum * 1000003 + times;
        fclose(f);
    }
    return sum;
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

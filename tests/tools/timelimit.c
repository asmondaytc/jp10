/*
 * timelimit.c - stop what hangs in the tests (tests/run_tests.sh)
 *
 *   timelimit PID SECONDS FILE
 *
 * Looks at every program started under PID, once a second, until PID is
 * gone.  One that has run for SECONDS without starting or finishing a
 * program of its own hangs: it is killed, so that whatever waits for it goes
 * on, and a line that says what it was is added to FILE.  A shell or a tool
 * that keeps running other programs is never stopped, however long it
 * takes: what it waits for would be.  Nor is Xvfb, which is there for as
 * long as the test in it.
 *
 * With JP10_STOPPED set in its environment the program belongs to a broken
 * copy, and its line goes to the file named there: that copy was not tested.
 * With only JP10_BROKEN it goes to FILE.broken.
 *
 * FILE.watched is made at the start, for the tests to see that it runs.
 *
 * Everything comes from /proc.  Nothing outside PID's own family is touched.
 */
#define _DEFAULT_SOURCE

#include <ctype.h>
#include <dirent.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

typedef struct {
    int pid, ppid;
    unsigned long long start;       /* when it started: a pid is used again */
    unsigned long long waited;      /* what its finished children did */
    char comm[32];
    int child_alive, ours;
    time_t since;                   /* when it last started or finished one */
} Proc;

static Proc *now_list, *was_list;
static int nnow, nwas, cnow;

/* Process PID from /proc/PID/stat; 0 if it is gone */
static int read_proc(int pid, Proc *p, char *state)
{
    char path[64], buf[1024], *open, *close;
    FILE *f;
    size_t n;
    unsigned long long cminflt, cutime, cstime;

    snprintf(path, sizeof path, "/proc/%d/stat", pid);
    f = fopen(path, "r");
    if (f == NULL)
        return 0;
    n = fread(buf, 1, sizeof buf - 1, f);
    fclose(f);
    buf[n] = '\0';
    open = strchr(buf, '(');
    close = strrchr(buf, ')');      /* a name may hold a ) of its own */
    if (open == NULL || close == NULL)
        return 0;
    memset(p, 0, sizeof *p);
    p->pid = pid;
    *close = '\0';
    snprintf(p->comm, sizeof p->comm, "%s", open + 1);
    if (sscanf(close + 2, "%c %d %*d %*d %*d %*d %*u %*u %llu %*u %*u %*u %*u %llu %llu "
               "%*d %*d %*d %*d %llu", state, &p->ppid, &cminflt, &cutime, &cstime,
               &p->start) != 6)
        return 0;
    p->waited = cminflt + cutime + cstime;
    return 1;
}

static Proc *find(Proc *list, int n, int pid)
{
    int i;

    for (i = 0; i < n; i++)
        if (list[i].pid == pid)
            return &list[i];
    return NULL;
}

/* A file of /proc/PID with zeros between its parts, joined by spaces */
static void joined(int pid, const char *name, char *out, size_t size)
{
    char path[64];
    FILE *f;
    size_t n = 0, i;

    snprintf(path, sizeof path, "/proc/%d/%s", pid, name);
    f = fopen(path, "r");
    if (f != NULL) {
        n = fread(out, 1, size - 1, f);
        fclose(f);
    }
    out[n] = '\0';
    for (i = 0; i + 1 < n; i++)
        if (out[i] == '\0' || out[i] == '\n')
            out[i] = ' ';
}

/* The file for what is said of process PID */
static const char *file_for(int pid, const char *file, const char *broken)
{
    static char env[1 << 17];
    char path[64], *p;
    const char *to = file;
    size_t n = 0;
    FILE *f;

    snprintf(path, sizeof path, "/proc/%d/environ", pid);
    f = fopen(path, "r");
    if (f != NULL) {
        n = fread(env, 1, sizeof env - 1, f);
        fclose(f);
    }
    env[n] = '\0';
    for (p = env; p < env + n; p += strlen(p) + 1) {
        if (strncmp(p, "JP10_STOPPED=", 13) == 0 && p[13] != '\0')
            return p + 13;
        if (strcmp(p, "JP10_BROKEN=1") == 0)
            to = broken;
    }
    return to;
}

int main(int argc, char **argv)
{
    int top, limit, i, changed;
    char broken[4096];

    if (argc != 4 || (top = atoi(argv[1])) <= 1 || (limit = atoi(argv[2])) < 1) {
        fprintf(stderr, "usage: timelimit PID SECONDS FILE\n");
        return 2;
    }
    snprintf(broken, sizeof broken, "%s.watched", argv[3]);
    {
        FILE *f = fopen(broken, "w");       /* it has started: the tests look */

        if (f == NULL) {
            fprintf(stderr, "timelimit: cannot write %s\n", broken);
            return 2;
        }
        fclose(f);
    }
    snprintf(broken, sizeof broken, "%s.broken", argv[3]);

    for (;; sleep(1)) {
        DIR *d = opendir("/proc");
        struct dirent *e;
        struct timespec ts;
        Proc one, *p;
        char state;

        if (d == NULL)
            return 2;
        clock_gettime(CLOCK_MONOTONIC, &ts);
        nnow = 0;
        while ((e = readdir(d)) != NULL) {
            if (!isdigit((unsigned char)e->d_name[0]))
                continue;
            if (!read_proc(atoi(e->d_name), &one, &state) || state == 'Z')
                continue;
            if (nnow == cnow) {
                cnow = cnow ? cnow * 2 : 1024;
                now_list = realloc(now_list, sizeof *now_list * (size_t)cnow);
                if (now_list == NULL)
                    return 2;
            }
            now_list[nnow++] = one;
        }
        closedir(d);

        p = find(now_list, nnow, top);
        if (p == NULL)
            return 0;               /* the tests have ended */
        p->ours = 1;
        do {                        /* a child is ours if its parent is */
            changed = 0;
            for (i = 0; i < nnow; i++) {
                Proc *parent = find(now_list, nnow, now_list[i].ppid);

                if (parent != NULL && parent->ours) {
                    parent->child_alive = 1;
                    if (!now_list[i].ours)
                        now_list[i].ours = changed = 1;
                }
            }
        } while (changed);

        for (i = 0; i < nnow; i++) {
            Proc *was;

            p = &now_list[i];
            p->since = ts.tv_sec;
            if (!p->ours || p->pid == top || p->child_alive || strcmp(p->comm, "Xvfb") == 0)
                continue;
            was = find(was_list, nwas, p->pid);
            if (was != NULL && was->start == p->start && was->waited == p->waited
                && was->ours && !was->child_alive)
                p->since = was->since;
            if (ts.tv_sec - p->since >= limit) {
                char cmd[600];
                FILE *f;

                joined(p->pid, "cmdline", cmd, sizeof cmd);
                f = fopen(file_for(p->pid, argv[3], broken), "a");
                if (f != NULL) {
                    fprintf(f, "stopped after %d s without an end: %s\n", limit,
                            cmd[0] != '\0' ? cmd : p->comm);
                    fclose(f);
                }
                kill(p->pid, SIGKILL);      /* after the line: the test looks for it */
            }
        }
        {
            Proc *t = was_list;

            was_list = realloc(t, sizeof *t * (size_t)(nnow ? nnow : 1));
            if (was_list == NULL)
                return 2;
            memcpy(was_list, now_list, sizeof *t * (size_t)nnow);
            nwas = nnow;
        }
    }
}

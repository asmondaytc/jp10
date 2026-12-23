/*
 * noreap.c - a parent that collects nobody's children, for the tests of
 * how jp10 is stopped.
 *
 *   noreap FILE COMMAND [ARGUMENTS]
 *
 * Runs COMMAND and ends with its status, 128 + N for signal N.  What the
 * command started and did not wait for becomes a child of this program,
 * as it would of init, and is told in FILE: "ended" for one that nobody
 * has waited for (a zombie), "running" when one still runs.  FILE is empty
 * when nothing was left.
 */
#define _DEFAULT_SOURCE
#include <errno.h>
#include <stdio.h>
#include <sys/prctl.h>
#include <sys/wait.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    int status, other;
    pid_t pid, left;
    FILE *f;

    if (argc < 3 || prctl(PR_SET_CHILD_SUBREAPER, 1, 0, 0, 0) != 0
        || (f = fopen(argv[1], "we")) == NULL) {
        fprintf(stderr, "usage: noreap FILE COMMAND [ARGUMENTS]\n");
        return 125;
    }
    pid = fork();
    if (pid == 0) {
        execvp(argv[2], argv + 2);
        _exit(127);
    }
    while (waitpid(pid, &status, 0) < 0)
        if (errno != EINTR)
            return 125;
    while ((left = waitpid(-1, &other, WNOHANG)) > 0)
        fprintf(f, "ended %ld\n", (long)left);
    if (left == 0)
        fprintf(f, "running\n");
    fclose(f);
    return WIFSIGNALED(status) ? 128 + WTERMSIG(status) : WEXITSTATUS(status);
}

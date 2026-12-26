/*
 * stopat.c - runs a program and stops it, or fails it, at one system call
 * (stage 11).
 *
 *   stopat kill N PROGRAM ARGS...     killed just before its Nth system call
 *   stopat fail N ERRNO PROGRAM ...   the Nth one is not done, and gives -ERRNO
 *   stopat count PROGRAM ARGS...      only counts them
 *
 * The calls are counted from the first one of the program itself.  On
 * standard error, at the end: "call NUMBER of N, status S", with the number
 * of the system call at N, or -1 if there were fewer; S is what the program
 * ended with, or -1 if it was killed.  Ends with 0 if all that worked, or 99.
 *
 * For each N from 1 on, this tries a program that saves a file with every
 * way it can be stopped in the middle.
 */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ptrace.h>
#include <sys/types.h>
#include <sys/user.h>
#include <sys/wait.h>
#include <unistd.h>

static void give_up(const char *what)
{
    fprintf(stderr, "stopat: %s: %s\n", what, strerror(errno));
    exit(99);
}

int main(int argc, char **argv)
{
    int do_kill = argc > 1 && strcmp(argv[1], "kill") == 0;
    int do_fail = argc > 1 && strcmp(argv[1], "fail") == 0;
    int first = do_kill ? 3 : do_fail ? 4 : 2;
    long at = do_kill || do_fail ? atol(argc > 2 ? argv[2] : "0") : 0;
    long err = do_fail && argc > 3 ? atol(argv[3]) : 0;
    long calls = 0, number = -1;
    int entering = 1, status, sig = 0;
    pid_t pid;

    if (argc <= first || (!do_kill && !do_fail && strcmp(argv[1], "count") != 0)) {
        fprintf(stderr, "usage: stopat kill N | fail N ERRNO | count  PROGRAM ARGS...\n");
        return 99;
    }
    pid = fork();
    if (pid < 0)
        give_up("fork");
    if (pid == 0) {
        if (ptrace(PTRACE_TRACEME, 0, NULL, NULL) != 0)
            _exit(98);
        execv(argv[first], argv + first);
        _exit(98);
    }
    if (waitpid(pid, &status, 0) != pid || !WIFSTOPPED(status)) {
        errno = ECHILD;
        give_up(argv[first]);
    }
    if (ptrace(PTRACE_SETOPTIONS, pid, NULL, (void *)(PTRACE_O_TRACESYSGOOD | PTRACE_O_EXITKILL | PTRACE_O_TRACEEXEC)) != 0)
        give_up("ptrace");
    for (;;) {
        struct user_regs_struct r;

        if (ptrace(PTRACE_SYSCALL, pid, NULL, (void *)(long)sig) != 0)
            give_up("ptrace");
        if (waitpid(pid, &status, 0) != pid)
            give_up("waitpid");
        if (WIFEXITED(status) || WIFSIGNALED(status))
            break;
        sig = 0;
        if (status >> 8 == (SIGTRAP | (PTRACE_EVENT_EXEC << 8)))
            continue;                   /* it started another program in its place, as a script does */
        if (WSTOPSIG(status) != (SIGTRAP | 0x80)) {
            sig = WSTOPSIG(status);     /* its own signal: handed on */
            continue;
        }
        if (ptrace(PTRACE_GETREGS, pid, NULL, &r) != 0)
            give_up("ptrace");
        if (entering && ++calls == at) {
            number = (long)r.orig_rax;
            if (do_kill) {
                kill(pid, SIGKILL);
                if (waitpid(pid, &status, 0) != pid)
                    give_up("waitpid");
                break;
            }
            r.orig_rax = (unsigned long long)-1;
            if (ptrace(PTRACE_SETREGS, pid, NULL, &r) != 0)
                give_up("ptrace");
        } else if (!entering && do_fail && calls == at) {
            r.rax = (unsigned long long)-err;
            if (ptrace(PTRACE_SETREGS, pid, NULL, &r) != 0)
                give_up("ptrace");
        }
        entering = !entering;
    }
    fprintf(stderr, "call %ld of %ld, status %d\n", number, calls, WIFEXITED(status) ? WEXITSTATUS(status) : -1);
    return 0;
}

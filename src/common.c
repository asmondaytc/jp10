/*
 * common.c - helpers used by every step: errors and warnings, memory and
 * the table of register names.
 */
#define _POSIX_C_SOURCE 200809L    /* fork, waitpid, sigprocmask: run_stoppable */
#include <errno.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

#include "jp10.h"

/*
 * Make the text of a message from fmt.  The first line follows "error: ",
 * and every later line (what to do next) is indented by four spaces.
 */
static void make_message(char *out, size_t size, const char *fmt, va_list ap)
{
    char text[2048];
    const char *p;
    size_t n = 0;

    vsnprintf(text, sizeof text, fmt, ap);
    for (p = text; *p != '\0' && n + 6 < size; p++) {
        out[n++] = *p;
        if (*p == '\n' && p[1] != '\0') {
            memcpy(out + n, "    ", 4);
            n += 4;
        }
    }
    if (p == text || p[-1] != '\n')
        out[n++] = '\n';
    out[n] = '\0';
}

static void print_message(const char *fmt, va_list ap)
{
    char text[4096];

    make_message(text, sizeof text, fmt, ap);
    fputs(text, stderr);
}

void error_at(const char *file, int line, const char *fmt, ...)
{
    va_list ap;

    fprintf(stderr, "%s:%d: error: ", file, line);
    va_start(ap, fmt);
    print_message(fmt, ap);
    va_end(ap);
    exit(1);
}

/* Warnings held back (stage 7): while this is set, warning_at adds its
 * text here instead of printing it. */
static char **held_warnings;

void hold_warnings(char **into)
{
    held_warnings = into;
}

void warning_at(const char *file, int line, const char *fmt, ...)
{
    char head[1024], text[4096];
    va_list ap;

    snprintf(head, sizeof head, "%s:%d: warning: ", file, line);
    va_start(ap, fmt);
    make_message(text, sizeof text, fmt, ap);
    va_end(ap);
    if (held_warnings != NULL) {
        size_t old = *held_warnings != NULL ? strlen(*held_warnings) : 0;

        *held_warnings = xrealloc(*held_warnings, old + strlen(head) + strlen(text) + 1);
        (*held_warnings)[old] = '\0';
        strcat(*held_warnings, head);
        strcat(*held_warnings, text);
        return;
    }
    fputs(head, stderr);
    fputs(text, stderr);
}

void error_plain(const char *fmt, ...)
{
    va_list ap;

    fputs("jp10: error: ", stderr);
    va_start(ap, fmt);
    print_message(fmt, ap);
    va_end(ap);
    exit(1);
}

/* A path for the text of a message: shorter when it is inside the folder
 * jp10 runs in (PWD), so messages stay the same on every machine.  Only
 * for reading; the file:line in front of a message stays as it is. */
static const char *builtin_dir;     /* the built-in libraries' folder, with its / */

void set_builtin_dir(const char *dir)
{
    builtin_dir = dir;
}

const char *shown_path(const char *path)
{
    const char *here = getenv("PWD");
    size_t n = here != NULL ? strlen(here) : 0;

    /* A library that comes with JP10: by its folder's own name, such as
     * lib/print.j10, wherever that folder is (a copy of jp10 for the tests
     * has its own). */
    if (builtin_dir != NULL && strncmp(path, builtin_dir, strlen(builtin_dir)) == 0) {
        size_t d = strlen(builtin_dir);
        const char *last = builtin_dir + d - 1;
        char *shown;

        while (last > builtin_dir && last[-1] != '/')
            last--;
        shown = xmalloc((size_t)(builtin_dir + d - last) + strlen(path + d) + 1);
        memcpy(shown, last, (size_t)(builtin_dir + d - last));
        strcpy(shown + (builtin_dir + d - last), path + d);
        return shown;
    }

    if (n > 0 && strncmp(path, here, n) == 0 && path[n] == '/')
        return path + n + 1;
    return path;
}

void *xmalloc(size_t size)
{
    void *p = malloc(size == 0 ? 1 : size);

    if (p == NULL)
        error_plain("out of memory\nClose other programs and try again.");
    return p;
}

void *xrealloc(void *old, size_t size)
{
    void *p = realloc(old, size == 0 ? 1 : size);

    if (p == NULL)
        error_plain("out of memory\nClose other programs and try again.");
    return p;
}

/* Room for one more item in an array that only ever grows one item at a
 * time, by this function alone.  Its room doubles, so N items are copied
 * about 2N times in all rather than N squared / 2, which matters for a
 * file of 10,000 data values.  The room is not stored: it is 8, or the
 * next power of two above COUNT. */
void *grow_one(void *p, size_t count, size_t size)
{
    if (count == 0)
        return xrealloc(p, 8 * size);
    if (count >= 8 && (count & (count - 1)) == 0)
        return xrealloc(p, 2 * count * size);
    return p;
}

char *xstrndup(const char *s, size_t n)
{
    char *p = xmalloc(n + 1);

    memcpy(p, s, n);
    p[n] = '\0';
    return p;
}

char *xstrdup(const char *s)
{
    return xstrndup(s, strlen(s));
}

/* In the same order as the Reg enum in jp10.h. */
const char *const reg_names[REG_COUNT] = {
    "rax", "rbx", "rcx", "rdx", "rsi", "rdi", "rbp", "rsp",
    "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15",
    "xmm0", "xmm1", "xmm2", "xmm3", "xmm4", "xmm5", "xmm6", "xmm7",
    "xmm8", "xmm9", "xmm10", "xmm11", "xmm12", "xmm13", "xmm14", "xmm15"
};

Reg reg_lookup(const char *name)
{
    int i;

    for (i = 0; i < REG_COUNT; i++)
        if (strcmp(reg_names[i], name) == 0)
            return (Reg)i;
    return REG_NONE;
}

/* ------------------------------------------------------------------ */
/* Commands that stop when jp10 is stopped                            */
/* ------------------------------------------------------------------ */

const int stop_signals[NSTOP_SIGNALS] = { SIGHUP, SIGINT, SIGQUIT, SIGPIPE, SIGTERM };

static volatile sig_atomic_t running;       /* the command's process, or 0 */

void hold_stop_signals(int hold)
{
    sigset_t set;
    int i;

    sigemptyset(&set);
    for (i = 0; i < NSTOP_SIGNALS; i++)
        sigaddset(&set, stop_signals[i]);
    sigprocmask(hold ? SIG_BLOCK : SIG_UNBLOCK, &set, NULL);
}

int run_stoppable(const char *cmd)
{
    int status = 0;
    pid_t pid;

    fflush(stdout);
    fflush(stderr);
    hold_stop_signals(1);
    pid = fork();
    if (pid == 0) {
        setpgid(0, 0);
        signal(SIGTTOU, SIG_IGN);   /* it may write to the terminal */
        hold_stop_signals(0);
        execl("/bin/sh", "sh", "-c", cmd, (char *)NULL);
        _exit(127);
    }
    if (pid > 0) {
        setpgid(pid, pid);          /* whichever of the two is first */
        running = (sig_atomic_t)pid;
    }
    hold_stop_signals(0);
    if (pid < 0)
        return -1;
    while (waitpid(pid, &status, 0) < 0)
        if (errno != EINTR) {
            running = 0;
            return -1;
        }
    running = 0;
    return WIFSIGNALED(status) ? 128 + WTERMSIG(status) : WEXITSTATUS(status);
}

void stop_running(void)
{
    pid_t pid = (pid_t)running;

    if (pid == 0)
        return;
    kill(-pid, SIGTERM);
    waitpid(pid, NULL, 0);
}

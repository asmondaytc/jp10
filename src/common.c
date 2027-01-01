/*
 * common.c - helpers used by every step: errors and warnings, memory and
 * the table of register names.
 */
#define _POSIX_C_SOURCE 200809L    /* fork, waitpid, sigprocmask: run_stoppable */
#define _DEFAULT_SOURCE            /* syscall */
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

#include "jp10.h"

/* ------------------------------------------------------------------ */
/* What jp10 prints is written, or it says so                         */
/* ------------------------------------------------------------------ */

static int output_checked = 0;
static const char *output_file = NULL;  /* jp10 upgrade: the file it has changed */

void output_after(const char *path)
{
    output_file = path;
}

void output_done(void)
{
    output_checked = 1;
}

/* At every way out: a write that failed, now or before, is a mistake to report,
 * as nobody would know that a listing in a file was cut short. */
static void check_output(void)
{
    if (!output_checked && (fflush(stdout) != 0 || ferror(stdout))) {
        fputs("jp10: error: cannot write to standard output\n"
              "    Check that it is open, and that the disk is not full.\n", stderr);
        if (output_file != NULL)
            fprintf(stderr, "    %s was upgraded; the list of changes could not be written.\n",
                    output_file);
        _exit(1);
    }
    if (ferror(stderr))         /* a message is lost, and there is no place to say it */
        _exit(1);
}

/* First of all in main, so that its check is the last thing done.  A standard
 * file that is closed gets /dev/null, opened the wrong way round: writing still
 * fails, and no file jp10 opens takes its number and gets what is printed. */
void watch_output(void)
{
    int fd;

    for (fd = 0; fd <= 2; fd++)
        if (fcntl(fd, F_GETFD) == -1)
            open("/dev/null", fd == 0 ? O_WRONLY : O_RDONLY);
    atexit(check_output);
}

/*
 * Make the text of a message from fmt.  The first line follows "error: ",
 * and every later line (what to do next) is indented by four spaces.
 * It is as long as it has to be: what to write instead stands at its end.
 */
static char *make_message(const char *fmt, va_list ap)
{
    static char no_memory[2048];        /* then the start of it, and no indent */
    va_list again;
    char *text, *out;
    const char *p;
    size_t n = 0, lines = 0;
    int length;

    va_copy(again, ap);
    length = vsnprintf(no_memory, sizeof no_memory - 1, fmt, again);
    va_end(again);
    text = length < 0 ? NULL : malloc((size_t)length + 1);
    if (text != NULL) {
        vsnprintf(text, (size_t)length + 1, fmt, ap);
        for (p = text; *p != '\0'; p++)
            lines += *p == '\n';
    }
    out = text == NULL ? NULL : malloc((size_t)length + 4 * lines + 2);
    if (out == NULL) {
        free(text);
        n = strlen(no_memory);
        if (n == 0 || no_memory[n - 1] != '\n')
            strcpy(no_memory + n, "\n");
        return no_memory;
    }
    for (p = text; *p != '\0'; p++) {
        out[n++] = *p;
        if (*p == '\n' && p[1] != '\0') {
            memcpy(out + n, "    ", 4);
            n += 4;
        }
    }
    if (p == text || p[-1] != '\n')
        out[n++] = '\n';
    out[n] = '\0';
    free(text);
    return out;                 /* (never given back: few, and jp10 ends soon) */
}

static void print_message(const char *fmt, va_list ap)
{
    fputs(make_message(fmt, ap), stderr);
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

/* An error that others may follow: whoever calls it ends jp10 later. */
void error_goes_on(const char *file, int line, const char *fmt, ...)
{
    va_list ap;

    fprintf(stderr, "%s:%d: error: ", file, line);
    va_start(ap, fmt);
    print_message(fmt, ap);
    va_end(ap);
}

/* Warnings held back (stage 7): while this is set, warning_at adds its
 * text here instead of printing it. */
static char **held_warnings;

char **hold_warnings(char **into)
{
    char **before = held_warnings;

    held_warnings = into;
    return before;
}

static int no_warnings;

void quiet_warnings(void)
{
    no_warnings = 1;
}

void warning_at(const char *file, int line, const char *fmt, ...)
{
    char *text, *all;
    size_t old, size;
    va_list ap;

    if (no_warnings)
        return;

    va_start(ap, fmt);
    text = make_message(fmt, ap);
    va_end(ap);
    if (held_warnings != NULL) {
        old = *held_warnings != NULL ? strlen(*held_warnings) : 0;
        size = strlen(file) + strlen(text) + 40;
        all = xrealloc(*held_warnings, old + size);
        snprintf(all + old, size, "%s:%d: warning: %s", file, line, text);
        *held_warnings = all;
        return;
    }
    fprintf(stderr, "%s:%d: warning: %s", file, line, text);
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

int is_builtin(const char *path)
{
    return builtin_dir != NULL && strncmp(path, builtin_dir, strlen(builtin_dir)) == 0;
}

int from_jp10(const char *path)
{
    struct stat a, b;
    char *folder;
    int same;

    if (builtin_dir == NULL || is_builtin(path))
        return builtin_dir != NULL;
    folder = folder_of(path);
    same = stat(folder[0] != '\0' ? folder : ".", &a) == 0 && stat(builtin_dir, &b) == 0
           && a.st_dev == b.st_dev && a.st_ino == b.st_ino;
    free(folder);
    return same;
}

const char *shown_path(const char *path)
{
    const char *here = getenv("PWD");
    size_t n = here != NULL ? strlen(here) : 0;

    /* A library that comes with JP10: by its folder's own name, such as
     * lib/print.j10, wherever that folder is (a copy of jp10 for the tests
     * has its own). */
    if (is_builtin(path)) {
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

char *folder_of(const char *path)
{
    const char *slash = strrchr(path, '/');

    return xstrndup(path, slash != NULL ? (size_t)(slash - path + 1) : 0);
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

/* The text of FMT, as long as it has to be: printf into new memory. */
char *textf(const char *fmt, ...)
{
    va_list ap;
    char *text;
    int length;

    va_start(ap, fmt);
    length = vsnprintf(NULL, 0, fmt, ap);
    va_end(ap);
    text = xmalloc((size_t)length + 1);
    va_start(ap, fmt);
    vsnprintf(text, (size_t)length + 1, fmt, ap);
    va_end(ap);
    return text;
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

/* Whoever started jp10 may ignore CHLD, and jp10 is born so too.  Linux then
 * does not say how a process ended that jp10 started. */
void hear_of_children(void)
{
    signal(SIGCHLD, SIG_DFL);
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

int run_tool(const char *command, const char *tool, const char *cmd)
{
    int status = run_stoppable(cmd);

    if (status == -1)
        error_plain("%s%s%s could not be started\nLinux refused to start a process. Try it again.",
                    command != NULL ? command : "", command != NULL ? ": " : "", tool);
    return status;
}

/* The tool is this process's own child, as sh becomes it (exec).  What the tool
 * started itself becomes a child of this process when the tool ends first (not
 * of init, which in a container may never collect it), so all of the group can
 * be waited for.  One that does not end within 2 seconds is killed. */
void stop_running(void)
{
    pid_t pid = (pid_t)running, got;
    int waited = 0;

    if (pid == 0)
        return;
    prctl(PR_SET_CHILD_SUBREAPER, 1, 0, 0, 0);
    kill(-pid, SIGTERM);
    while ((got = waitpid(-pid, NULL, WNOHANG)) >= 0 || errno == EINTR) {
        if (got != 0)
            continue;               /* one has ended: the next */
        if (waited == 2000)
            kill(-pid, SIGKILL);
        poll(NULL, 0, 5);
        waited += 5;
    }
}

static void (*volatile clean_up)(void);
static const char *volatile half_file;

void half_written(const char *path)
{
    half_file = path;
}

int file_beside(const char *path, int mode, char **name)
{
    const char *slash = strrchr(path, '/');
    int folder = slash == NULL ? 0 : (int)(slash + 1 - path), i, fd = -1;

    *name = xmalloc((size_t)folder + 40);
    catch_stops(NULL);
    for (i = 0; fd < 0 && i < 1000; i++) {
        sprintf(*name, "%.*s.jp10-%019ld", folder, path, (long)getpid() * 1000 + i);
        hold_stop_signals(1);
        fd = open(*name, O_WRONLY | O_CREAT | O_EXCL, mode);
        if (fd >= 0)
            half_written(*name);
        hold_stop_signals(0);
        if (fd < 0 && errno != EEXIST)
            break;
    }
    return fd;
}

static void stopped(int sig)
{
    stop_running();             /* first, or it could write there again */
    if (half_file != NULL)
        unlink(half_file);
    if (clean_up != NULL)
        clean_up();
    signal(sig, SIG_DFL);
    raise(sig);                 /* held back until this returns */
}

void catch_stops(void (*clean)(void))
{
    struct sigaction catch, old;
    int i;

    clean_up = clean;
    memset(&catch, 0, sizeof catch);
    catch.sa_handler = stopped;
    sigemptyset(&catch.sa_mask);
    for (i = 0; i < NSTOP_SIGNALS; i++)
        sigaddset(&catch.sa_mask, stop_signals[i]);
    for (i = 0; i < NSTOP_SIGNALS; i++)     /* one ignored, as by nohup, stays so */
        if (sigaction(stop_signals[i], NULL, &old) == 0 && old.sa_handler != SIG_IGN)
            sigaction(stop_signals[i], &catch, NULL);
}

static char *folder_made;       /* by mkdtemp, or NULL: nothing to remove */

/* What getdents64 gives for each name in a folder. */
struct entry {
    unsigned long long inode;
    long long next;
    unsigned short length;
    unsigned char type;
    char name[];
};

/* Deletes the files in FOLDER; the commands make no folder in it.  Starts no
 * process, as Linux may refuse one, and calls only what a signal handler may:
 * so no opendir.  Until a pass deletes nothing, as a name may be passed over
 * while others go. */
static void remove_files(int folder)
{
    union { struct entry first; char bytes[4096]; } room;
    long n, at;
    int gone;

    do {
        gone = 0;
        lseek(folder, 0, SEEK_SET);
        while ((n = syscall(SYS_getdents64, folder, &room, sizeof room)) > 0)
            for (at = 0; at < n; ) {
                struct entry *e = (struct entry *)(void *)(room.bytes + at);

                at += e->length;
                if (unlinkat(folder, e->name, 0) == 0)
                    gone = 1;
            }
    } while (gone);
}

/* In a signal handler too. */
static void remove_own_folder(void)
{
    char *dir = folder_made;
    sigset_t set, before;
    int i, folder;

    if (dir == NULL)
        return;
    sigemptyset(&set);              /* a signal now would stop it halfway */
    for (i = 0; i < NSTOP_SIGNALS; i++)
        sigaddset(&set, stop_signals[i]);
    sigprocmask(SIG_BLOCK, &set, &before);
    folder_made = NULL;
    folder = open(dir, O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    if (folder >= 0) {
        remove_files(folder);
        close(folder);
    }
    rmdir(dir);
    sigprocmask(SIG_SETMASK, &before, NULL);
}

const char *own_folder(const char *command)
{
    const char *base = getenv("TMPDIR");
    char *dir;

    if (base == NULL || base[0] == '\0')
        base = "/tmp";
    dir = xmalloc(strlen(base) + strlen(command) + 20);
    sprintf(dir, "%s/jp10-%s-XXXXXX", base, command);
    hold_stop_signals(1);
    if (strchr(dir, '\'') != NULL || mkdtemp(dir) == NULL)
        error_plain("cannot make a folder in %s\nCheck that you can write there, or set TMPDIR "
                    "to another folder, without a ' in its name.", base);
    folder_made = dir;
    atexit(remove_own_folder);
    catch_stops(remove_own_folder);
    /* what gcc writes for itself goes there too, and so goes with the folder when gcc is stopped */
    if (setenv("TMPDIR", dir, 1) != 0)
        error_plain("out of memory\nClose other programs and try again.");
    hold_stop_signals(0);
    return dir;
}

void keep_own_folder(void)
{
    folder_made = NULL;
}

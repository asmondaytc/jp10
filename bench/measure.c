/* measure.c - start a program and report what the kernel counted for it
 *
 *   measure STATS OUT PROGRAM [ARGS...]
 *
 * Runs PROGRAM with standard input from /dev/null, standard output into the
 * file OUT and standard error into STATS.err, waits for it with wait4, and
 * writes one line into STATS:
 *     wall_ns user_us sys_us maxrss_kib minor_faults exit
 * The same job as nasmkit's bench/asm/measure.asm.  Linux counts a child's
 * peak memory from the process it was started from, so the launcher must
 * be tiny: this one has no C library, only system calls, and is built with
 *     gcc -O2 -static -nostdlib -fno-stack-protector -o measure measure.c */
typedef long i64;

static i64 sys(i64 n, i64 a, i64 b, i64 c, i64 d)
{
    i64 r;
    register i64 r10 __asm__("r10") = d;
    __asm__ volatile("syscall" : "=a"(r) : "a"(n), "D"(a), "S"(b), "d"(c), "r"(r10)
                     : "rcx", "r11", "memory");
    return r;
}

struct timespec { i64 sec, nsec; };
struct timeval { i64 sec, usec; };
struct rusage { struct timeval utime, stime; i64 maxrss, ixrss, idrss, isrss, minflt, rest[9]; };

static char line[256], err[4096];
static int len;

static void put(const char *s) { while (*s) line[len++] = *s++; }
static void num(i64 n)
{
    char d[24];
    int k = 0;
    do d[k++] = '0' + n % 10; while ((n /= 10) > 0);
    while (k > 0) line[len++] = d[--k];
}
static void fail(const char *s)
{
    put(s);
    sys(1, 2, (i64)line, len, 0);
    sys(60, 2, 0, 0, 0);
}

__attribute__((used)) void run(i64 *sp)
{
    i64 argc = sp[0];
    char **argv = (char **)(sp + 1), **envp = argv + argc + 1;
    if (argc < 4)
        fail("usage: measure STATS OUT PROGRAM [ARGS...]\n");
    int n = 0;
    for (const char *s = argv[1]; *s && n < 4000; s++) err[n++] = *s;
    err[n++] = '.'; err[n++] = 'e'; err[n++] = 'r'; err[n++] = 'r'; err[n] = 0;
    struct timespec t0, t1;
    sys(228, 1, (i64)&t0, 0, 0);
    i64 pid = sys(57, 0, 0, 0, 0);                         /* fork */
    if (pid == 0) {
        i64 in = sys(2, (i64)"/dev/null", 0, 0, 0);
        i64 out = sys(2, (i64)argv[2], 01 | 0100 | 01000, 0644, 0);   /* O_WRONLY|O_CREAT|O_TRUNC */
        i64 e = sys(2, (i64)err, 01 | 0100 | 01000, 0644, 0);
        if (in < 0 || out < 0 || e < 0)
            sys(60, 127, 0, 0, 0);
        sys(33, in, 0, 0, 0);
        sys(33, out, 1, 0, 0);
        sys(33, e, 2, 0, 0);
        sys(59, (i64)argv[3], (i64)(argv + 3), (i64)envp, 0);
        sys(60, 127, 0, 0, 0);
    }
    int status = 0;
    struct rusage ru;
    if (pid < 0 || sys(61, pid, (i64)&status, 0, (i64)&ru) != pid)
        fail("measure: cannot start or wait\n");
    sys(228, 1, (i64)&t1, 0, 0);
    num((t1.sec - t0.sec) * 1000000000 + t1.nsec - t0.nsec); put(" ");
    num(ru.utime.sec * 1000000 + ru.utime.usec); put(" ");
    num(ru.stime.sec * 1000000 + ru.stime.usec); put(" ");
    num(ru.maxrss); put(" ");
    num(ru.minflt); put(" ");
    num((status & 0x7f) == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f)); put("\n");
    i64 f = sys(2, (i64)argv[1], 01 | 0100 | 01000, 0644, 0);
    if (f < 0 || sys(1, f, (i64)line, len, 0) != len)
        fail("measure: cannot write STATS\n");
    sys(60, 0, 0, 0, 0);
}

__asm__(".globl _start\n_start:\n  movq %rsp, %rdi\n  andq $-16, %rsp\n  call run\n");

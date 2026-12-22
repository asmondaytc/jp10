/* sdltimes.c - the clock between a game and SDL (stage 10).
 *
 *   gcc -shared -fPIC -o sdltimes.so sdltimes.c ... -ldl
 *
 * Loaded in front of SDL with LD_PRELOAD.  It stands before SDL_Delay and
 * the performance counter.
 *
 * SDLTIMES=FILE: when the program ends, one line in FILE: the frames (a
 * frame ends where it calls SDL_Delay), frames a second, the work in each
 * frame (from one wait to the next: the middle one, the 99th of 100, the
 * worst) in microseconds, and how much of one core the program used.
 *
 * SDLFAST=1: the clock is not real.  It goes on only when the program
 * waits, and the wait takes no time, so a game of ten minutes is over in a
 * moment.  A program that waits by asking the clock again and again never
 * gets anywhere.
 */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE         /* RTLD_NEXT */
#endif
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/resource.h>
#include <time.h>
#include <SDL2/SDL.h>

enum { MOST = 100000 };
static int work[MOST];
static int frames;
static double first, back, cpu;     /* the ends of the first wait and of the last */
static Uint64 fake = 1000;
static int fast = -1;

static double now(void)
{
    struct timespec t;

    clock_gettime(CLOCK_MONOTONIC, &t);
    return (double)t.tv_sec + (double)t.tv_nsec / 1e9;
}

static double used(void)
{
    struct rusage u;

    getrusage(RUSAGE_SELF, &u);
    return (double)(u.ru_utime.tv_sec + u.ru_stime.tv_sec)
         + (double)(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6;
}

static int is_fast(void)
{
    if (fast < 0)
        fast = getenv("SDLFAST") != NULL;
    return fast;
}

void SDLCALL SDL_Delay(Uint32 ms)
{
    static void (SDLCALL *real)(Uint32);
    double t = now();

    if (is_fast()) {
        fake += ms * (Uint64)1000000;
        return;
    }
    if (real == NULL)
        *(void **)&real = dlsym(RTLD_NEXT, "SDL_Delay");
    if (first > 0 && frames < MOST)
        work[frames++] = (int)((t - back) * 1e6);
    real(ms);
    back = now();
    if (first == 0) {
        first = back;
        cpu = used();
    }
}

Uint64 SDLCALL SDL_GetPerformanceCounter(void)
{
    static Uint64 (SDLCALL *real)(void);

    if (is_fast())
        return fake;
    if (real == NULL)
        *(void **)&real = dlsym(RTLD_NEXT, "SDL_GetPerformanceCounter");
    return real();
}

Uint64 SDLCALL SDL_GetPerformanceFrequency(void)
{
    static Uint64 (SDLCALL *real)(void);

    if (is_fast())
        return 1000000000;
    if (real == NULL)
        *(void **)&real = dlsym(RTLD_NEXT, "SDL_GetPerformanceFrequency");
    return real();
}

static int by_size(const void *a, const void *b)
{
    return *(const int *)a - *(const int *)b;
}

__attribute__((destructor)) static void end(void)
{
    const char *path = getenv("SDLTIMES");
    FILE *f = path != NULL ? fopen(path, "w") : NULL;

    if (f == NULL)
        return;
    if (frames > 0) {
        double time = back - first;

        cpu = used() - cpu;
        qsort(work, (size_t)frames, sizeof work[0], by_size);
        fprintf(f, "frames %d rate %.2f middle %d most %d worst %d cpu %.2f\n", frames, frames / time,
                work[frames / 2], work[frames * 99 / 100], work[frames - 1], 100 * cpu / time);
    }
    fclose(f);
}

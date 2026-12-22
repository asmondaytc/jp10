/*
 * sdlcount.c - counts what a program opens in SDL and closes again
 * (stage 10).
 *
 * It is two things, built by tests/run_tests.sh when SDL2's development
 * files are installed:
 *
 *   gcc -shared -fPIC -o sdlcount.so sdlcount.c ... -ldl
 *       Loaded in front of SDL with LD_PRELOAD.  It stands between the
 *       program and SDL's functions that make and destroy something, and
 *       between SDL and malloc.  When the program ends it writes one line
 *       for each kind to the file SDLCOUNT names: NAME MADE DESTROYED;
 *       then "quit N", the calls of SDL_Quit; then "pieces N", the memory
 *       SDL asked for and did not give back.
 *
 *   gcc -DPROGRAM -o sdlwindow sdlcount.c ...
 *       A C program that only opens a window and a sound device, and
 *       closes them.  SDL itself keeps some pieces after SDL_Quit (more
 *       when sound was started); the ones this program leaves are SDL's
 *       own, and a program that leaves more has forgotten something.
 */
#ifndef PROGRAM
#ifndef _GNU_SOURCE
#define _GNU_SOURCE         /* RTLD_NEXT */
#endif
#include <dlfcn.h>
#endif
#include <stdio.h>
#include <stdlib.h>
#include <SDL2/SDL.h>

#ifdef PROGRAM

int main(void)
{
    SDL_Window *w;
    SDL_AudioSpec want = { 0 };
    SDL_AudioDeviceID sound;

    SDL_SetHint(SDL_HINT_FRAMEBUFFER_ACCELERATION, "0");
    if (SDL_Init(SDL_INIT_VIDEO) != 0)
        return 1;
    if (SDL_InitSubSystem(SDL_INIT_AUDIO) != 0)
        return 1;
    want.freq = 44100;
    want.format = AUDIO_S16LSB;
    want.channels = 1;
    want.samples = 512;
    sound = SDL_OpenAudioDevice(NULL, 0, &want, NULL, 0);
    if (sound == 0)
        return 1;
    w = SDL_CreateWindow("sdlwindow", SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED, 320, 240, 0);
    if (w == NULL || SDL_GetWindowSurface(w) == NULL || SDL_UpdateWindowSurface(w) != 0)
        return 1;
    SDL_CloseAudioDevice(sound);
    SDL_DestroyWindow(w);
    SDL_Quit();
    return 0;
}

#else

static long pieces;                 /* SDL's threads count too: atomic */
static long quits;

enum { WINDOW, AUDIO, SURFACE, RENDERER, TEXTURE, KINDS };
static const char *const kind_names[KINDS] = { "window", "audio", "surface", "renderer", "texture" };
static long made[KINDS], destroyed[KINDS];

static void *next(const char *name)
{
    void *f = dlsym(RTLD_NEXT, name);

    if (f == NULL) {
        fprintf(stderr, "sdlcount: SDL has no %s\n", name);
        exit(99);
    }
    return f;
}

static void *SDLCALL count_malloc(size_t n)
{
    void *p = malloc(n);

    if (p != NULL)
        __sync_fetch_and_add(&pieces, 1);
    return p;
}

static void *SDLCALL count_calloc(size_t n, size_t size)
{
    void *p = calloc(n, size);

    if (p != NULL)
        __sync_fetch_and_add(&pieces, 1);
    return p;
}

static void *SDLCALL count_realloc(void *old, size_t n)
{
    void *p = realloc(old, n);

    if (old == NULL && p != NULL)
        __sync_fetch_and_add(&pieces, 1);
    return p;
}

static void SDLCALL count_free(void *p)
{
    if (p != NULL)
        __sync_fetch_and_sub(&pieces, 1);
    free(p);
}

/* Before the program's first line, so before SDL asks for anything it
 * could give back later. */
__attribute__((constructor)) static void begin(void)
{
    if (SDL_SetMemoryFunctions(count_malloc, count_calloc, count_realloc, count_free) != 0) {
        fprintf(stderr, "sdlcount: %s\n", SDL_GetError());
        exit(99);
    }
}

__attribute__((destructor)) static void end(void)
{
    const char *path = getenv("SDLCOUNT");
    FILE *f = path != NULL ? fopen(path, "w") : NULL;
    int k;

    if (f == NULL)
        return;
    for (k = 0; k < KINDS; k++)
        fprintf(f, "%s %ld %ld\n", kind_names[k], made[k], destroyed[k]);
    fprintf(f, "quit %ld\npieces %ld\n", quits, pieces);
    fclose(f);
}

/* One function that makes something, and one that destroys it.  The
 * window's own surface belongs to the window: it is not counted. */
#define MAKES(kind, type, name, params, args)                               \
    type SDLCALL name params                                                \
    {                                                                       \
        type (SDLCALL *real) params;                                        \
        type thing;                                                         \
                                                                            \
        *(void **)&real = next(#name);                                      \
        thing = real args;                                                  \
        if (thing != 0)                                                     \
            made[kind]++;                                                   \
        return thing;                                                       \
    }
#define DESTROYS(kind, type, name)                                          \
    void SDLCALL name(type thing)                                           \
    {                                                                       \
        void (SDLCALL *real)(type);                                         \
                                                                            \
        *(void **)&real = next(#name);                                      \
        if (thing != 0)                                                     \
            destroyed[kind]++;                                              \
        real(thing);                                                        \
    }

MAKES(WINDOW, SDL_Window *, SDL_CreateWindow,
      (const char *title, int x, int y, int w, int h, Uint32 flags), (title, x, y, w, h, flags))
DESTROYS(WINDOW, SDL_Window *, SDL_DestroyWindow)
MAKES(AUDIO, SDL_AudioDeviceID, SDL_OpenAudioDevice,
      (const char *device, int capture, const SDL_AudioSpec *want, SDL_AudioSpec *have, int changes),
      (device, capture, want, have, changes))
DESTROYS(AUDIO, SDL_AudioDeviceID, SDL_CloseAudioDevice)
MAKES(SURFACE, SDL_Surface *, SDL_CreateRGBSurface,
      (Uint32 flags, int w, int h, int depth, Uint32 r, Uint32 g, Uint32 b, Uint32 a),
      (flags, w, h, depth, r, g, b, a))
MAKES(SURFACE, SDL_Surface *, SDL_CreateRGBSurfaceWithFormat,
      (Uint32 flags, int w, int h, int depth, Uint32 format), (flags, w, h, depth, format))
DESTROYS(SURFACE, SDL_Surface *, SDL_FreeSurface)
MAKES(RENDERER, SDL_Renderer *, SDL_CreateRenderer,
      (SDL_Window *w, int index, Uint32 flags), (w, index, flags))
DESTROYS(RENDERER, SDL_Renderer *, SDL_DestroyRenderer)
MAKES(TEXTURE, SDL_Texture *, SDL_CreateTexture,
      (SDL_Renderer *r, Uint32 format, int access, int w, int h), (r, format, access, w, h))
DESTROYS(TEXTURE, SDL_Texture *, SDL_DestroyTexture)

void SDLCALL SDL_Quit(void)
{
    void (SDLCALL *real)(void);

    *(void **)&real = next("SDL_Quit");
    quits++;
    real();
}

#endif

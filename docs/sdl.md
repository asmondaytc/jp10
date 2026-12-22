# SDL: a window, keys and sound

SDL is a C library for games: a window to draw in, the keyboard, sound, a clock. JP10 comes with its description file, `lib/sdl2.j10`, so a program says `use sdl2` and calls it like any C library ([reference](reference.md), section 22). This chapter works through a small program, then shows what a real game does with the rest: lightwall, in `games/lightwall`.

## 1. What you need

SDL2's development package: `libsdl2-dev` on Debian and Ubuntu, `SDL2-devel` on Fedora, and `pkg-config`. `lib/sdl2.j10` is what `jp10 header` wrote for SDL 2.32.74: 818 functions, 64 structs, 1,304 constants and 212 texts. With another version installed, a build gives a warning with the command that makes the file again. Never change that file by hand; lines of your own go in a library of your own.

Size is no worry: a program carries none of the constants, and of the texts only those it uses. `box` below is about 20 KB.

## 2. A window: box

The arrows move a box, and Escape or closing the window ends it.

```
program box
use print
use strings
use sdl2

const   WIDTH  = 480
        HEIGHT = 320
        SIDE   = 32                    # the box, and one step of it

data    window : *SDL_Window = 0
        x      : i32 = 224             # the box's corner
        y      : i32 = 144
        done   : i64 = 0               # 1: Escape, or the window was closed

buffers event  : SDL_Event
        place  : SDL_Rect

functions
    draw()                             # the whole picture, and send it
        returns rax status: i32        # 0, or below 0: SDL_GetError says why
        uses    window, x, y
        changes rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15, place
    key(rdi sym: i32)                  # a key went down
        changes x, y, done
    read_events()                      # every one that waits
        changes rax, rcx, rdx, rsi, rdi, r8-r11, xmm0-xmm15, event, x, y, done
    start()

code
function draw {
    regs  rbx to : *SDL_Surface
          rax s  : *SDL_Surface
          rsi r  : *SDL_Rect
          rax v  : i32

    preserve rbx {
        mov SDL_GetWindowSurface(window), s
        mov s, to
        if to = 0 {
            mov -1, status
            return
        }
        call SDL_FillRect(to, 0, 0x101420)     # no rectangle: all of it
        mov x, v
        mov v, place.x
        mov y, v
        mov v, place.y
        mov SIDE, place.w
        mov SIDE, place.h
        lea place, r
        call SDL_FillRect(to, r, 0xF0B428)
        mov SDL_UpdateWindowSurface(window), status
    }
}

function key {
    if sym = SDLK_ESCAPE { mov 1, done }
    if sym = SDLK_LEFT && x >= SIDE { sub SIDE, x }
    if sym = SDLK_RIGHT && x < WIDTH - SIDE { add SIDE, x }
    if sym = SDLK_UP && y >= SIDE { sub SIDE, y }
    if sym = SDLK_DOWN && y < HEIGHT - SIDE { add SIDE, y }
}

function read_events {
    regs  rax got : i32
          rdi e   : *SDL_Event
          rsi k   : reads *SDL_KeyboardEvent
          rcx t   : u32

    loop {
        lea event, e
        mov SDL_PollEvent(e), got
        if got = 0 { return }          # no more
        lea event, e
        mov e as *SDL_KeyboardEvent, k
        mov k.type, t                  # every event starts with its type
        if t = SDL_QUIT { mov 1, done }
        if t = SDL_KEYDOWN {
            if k.repeat = 0 { call key(k.keysym.sym) }
        }
    }
}

function start {
    regs  rbx status : i32
          rax got    : i32
          rax w      : *SDL_Window
          rax why    : reads *u8

    mov 1, status
    mov SDL_Init(SDL_INIT_VIDEO), got
    if got = 0 {
        call SDL_SetHint(SDL_HINT_FRAMEBUFFER_ACCELERATION, "0")
        mov SDL_CreateWindow("box", SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED, WIDTH, HEIGHT, 0), w
        mov w, window
        if window != 0 { mov 0, status }
    }
    if status = 0 {
        loop {
            call read_events()
            mov draw(), got
            if got < 0 { mov 1, status }
            if done = 1 || status = 1 { break }
            call SDL_Delay(16)
        }
    }
    if status = 1 {
        mov SDL_GetError(), why
        call eprint("box: ", why, "\n")
    }
    if window != 0 { call SDL_DestroyWindow(window) }
    call SDL_Quit()
    call exit(status)
}
```

What to notice:

- **`start` has one way out.** It opens, runs, and then gives back what was opened, whether or not something went wrong. SDL's memory goes back through SDL's own calls (`SDL_DestroyWindow`, `SDL_Quit`), never `heap_free`.
- **SDL answers below 0, or with an empty pointer, when it fails,** and `SDL_GetError` says why. Read that text before `SDL_Quit`. With no display, `box` prints `box: ` and SDL's reason, and exits with 1.
- **Every C call destroys** `rax`, `rcx`, `rdx`, `rsi`, `rdi`, `r8`-`r11` and all of `xmm0`-`xmm15`. So `draw` keeps its surface in `rbx`, and addresses such as `e` are loaded again after a call. `jp10` refuses the line if you forget.
- **`SDL_Delay` waits, a loop does not.** A loop that asks the clock again and again uses a whole core.

## 3. Events and keys

`SDL_PollEvent` fills in one event and returns 1, or returns 0 when none waits. Read all of them in every frame, as several can arrive at once.

**An event is a union.** `event : SDL_Event` in `buffers` is room for any of them. Every kind starts with its `type`; when that says which kind it is, `e as *SDL_KeyboardEvent` or `e as *SDL_WindowEvent` reads the rest. The translator cannot check that the kind and the struct belong together: test `type` first.

**A held key repeats.** The first press has `repeat` 0, the ones after it 1. A game wants the first only, as in `box`.

**Two presses within 2 ms are one.** SDL takes a key that is released and pressed again within about 2 ms for a key held down: the second press arrives as a repeat, so a program that skips repeats never sees it. Measured under X11 with SDL 2.32.74: at 1 and 2 ms apart about half of the presses were lost, from 4 ms on none. No finger is that fast, but a test can be: with `xdotool`, leave at least 4 ms between two presses of the same key (`--delay 12`, its usual value, is fine). Different keys can come as close together as they like.

**Closing the window** gives `SDL_QUIT`. SDL makes the same event of Ctrl+C and of `kill`, so one test ends the program well in all three cases.

**A window that was hidden or covered** may have lost its picture. SDL says so with a window event, and the program draws everything again. In lightwall:

```
                mov e as *SDL_WindowEvent, w
                if w.event = SDL_WINDOWEVENT_EXPOSED {     # it was covered
                    mov draw_again(), got
```

## 4. Drawing

`box` draws on the window's surface: plain memory that `SDL_UpdateWindowSurface` sends to the screen. Colours are `0xRRGGBB` on the usual screens; `SDL_MapRGB` gives the right number on any. `SDL_FillRect` with 0 for the rectangle fills it all.

**The hint matters.** Without `SDL_HINT_FRAMEBUFFER_ACCELERATION` set to `"0"` before the window is made, SDL sends the surface through OpenGL. For a 960 by 720 window at 60 frames a second, on a display with no graphics card, that took 13% of a core; with the hint it took 0.3%.

**Send only what changed.** A game that changes a few squares in a frame draws those, keeps their rectangles in an array, and sends only them:

```
        mov nplaces, many
        if many > 0 {
            lea places, r
            mov SDL_UpdateWindowSurfaceRects(window, r, many), status
        }
```

## 5. Time

`SDL_Delay(16)` in every frame gives a little less than 60 frames a second, and what each frame is off by adds up. lightwall works out when frame n is due, counted from the start, and waits for what is left:

```
function wait_frame {
    regs  rax now  : u64
          rax ms   : u64
          rcx due  : u64
          rsi late : u64
          rdi wait : u32

    inc waits
    mov SDL_GetPerformanceCounter(), now
    sub began, now
    mov waits, due
    imul speed, due
    mov now, late                      # kept from the division
    div FPS, due -> ms, _
    mov ms, due
    if late >= due {
        sub due, late
        mov speed, due
        shr 3, due
        if late > due { add late, began }       # more than an eighth of a second
        return
    }
    sub late, due
    imul 1000, due
    div speed, due -> ms, _
    fit ms, wait
    je { return }                      # it always fits
    if wait > 0 { call SDL_Delay(wait) }        # the rest is under a millisecond
}
```

`SDL_GetPerformanceFrequency` gives `speed`, the clock's ticks in a second. The game itself counts frames and never looks at the clock, so the same keys at the same frames are always the same game.

## 6. Sound

Queue the samples, and SDL plays them. No callback is needed, and none of your code runs on SDL's sound thread. The device is opened with `callback_` 0 (the name ends in `_` because `callback` is a word JP10 keeps for itself):

```
    mov RATE, wanted.freq
    mov AUDIO_S16LSB, wanted.format
    mov 1, wanted.channels
    mov 512, wanted.samples
    mov 0, wanted.callback_            # none: the samples are queued
    lea wanted, w
    mov SDL_OpenAudioDevice(0, 0, w, 0, 0), d
    mov d, device
    mov -1, status
    if device = 0 { return }
    call SDL_PauseAudioDevice(device, 0)   # it starts paused
```

Then a sound is one call. The samples are 16-bit numbers and `SDL_QueueAudio` takes bytes, hence the `as`; the length is in bytes too:

```
            lea crash, p
            call SDL_QueueAudio(device, p as reads *u8, sizeof(i16[CRASH]))
```

- One queue plays one sound after another. `SDL_ClearQueuedAudio` drops what waits, for a sound that must be heard now.
- A computer may have no sound device. Start sound on its own with `SDL_InitSubSystem(SDL_INIT_AUDIO)`, after the window's `SDL_Init`, so that its failure is only a game without sound.
- 44,100 samples a second went to the device unchanged in the tests; 22,050 was converted by SDL.
- Closing the device cuts off what is still playing. Wait until `SDL_GetQueuedAudioSize` is 0 if the end must be heard.

## 7. Testing without a screen

SDL has drivers that show and play nothing, chosen in the environment:

```text
SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy ./box
SDL_AUDIODRIVER=disk SDL_DISKAUDIOFILE=sound.raw ./box      # the samples, in a file
```

`make test` uses these, and for real keys and pictures an X display of its own (`Xvfb`, `xdotool`, `xwd`), never the one in use. `tests/tools/sdlcount.c` counts what a program opens and closes, and `tests/tools/sdltimes.c` measures its frames, or runs the clock so fast that a long game is over in a moment. SDL keeps about 115 pieces of memory after `SDL_Quit`, in a C program as well, so compare with C and not with 0.

## 8. What is awkward

- **A failure and a result in one register.** C results are in `rax`, and so is a function's own `status`. `mov -1, status` before the test of a C result destroys that result. `jp10` refuses it and names both lines; test first, then set.
- **An address is lost at every call,** so `lea event, e` is there twice in `read_events`.
- **A C function's result cannot be returned straight away.** Name the result and move the call into it, as the last line of `draw` does with `status`.
- **Many variables in `uses` and `changes`.** A function that draws lists what everything under it touches. That is the price of knowing it.

## 9. lightwall

Every rider leaves a wall behind. Whoever runs into a wall or the edge is out, and the last one moving wins the round.

```text
jp10 build games/lightwall/lightwall.j10
games/lightwall/lightwall                         you against two drones
games/lightwall/lightwall --drones 3 --speed 5    three of them, fast
games/lightwall/lightwall --two                   two players on one keyboard
```

The arrows are player 1's and W A S D player 2's; P pauses, Escape ends. `--help` lists the rest. `--record FILE` keeps the keys, with the settings on the file's first line, and `--keys FILE` with the same settings plays them again. `games/lightwall/walltext` is the same game as text, with no window; both print the same lines, which is how the window is tested.

| File | What it does |
| --- | --- |
| `wallgrid.j10` | The grid, the riders, one step of the rules |
| `walldrone.j10` | The drones |
| `wallgame.j10` | Frames, turns, pause, rounds, scores |
| `wallopts.j10` | The options, and the lists of keys |
| `wallsay.j10` | The game told as text |
| `walldraw.j10`, `wallfont.j10` | The picture, and its letters |
| `wallsound.j10` | The three sounds, made in code |
| `lightwall.j10`, `walltext.j10` | The two programs |

Only `walldraw`, `wallsound` and `lightwall` know SDL. Keeping the rules apart from the window is what lets a game of ten minutes be tested in a moment.

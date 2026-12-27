/* screenagree.c - is jpscreen's screen the one tmux makes of the same bytes?
 *
 *   screenagree SHOW WORK cases FILE DIFFER         the cases written by hand, against tmux
 *   screenagree SHOW WORK xterm FILE DIFFER XTERM   the same against what xterm showed
 *   screenagree SHOW WORK recorded FILE...          recordings, stopped at many places
 *   screenagree SHOW WORK random SEED HOW-MANY      random sequences
 *   screenagree feed IN OUT [print]                 used by itself, in the terminal
 *   screenagree list FILE DIR                       a case to a file, for record-screens.sh
 *   screenagree mix SEED                            one random sequence, nothing left out
 *   screenagree bytes SEED HOW-MANY                 many of them, as they are
 *
 * SHOW is jpshow, and WORK an empty folder.  tmux runs on a socket of its
 * own, with no settings, and in each new session this program itself writes
 * the bytes, asks a question and waits for the answer, so that tmux has read
 * everything; then it asks tmux for the screen.  Compared are each cell's
 * character, colours and styles, the cursor, the modes, the title and the
 * answers.
 *
 * FILE has a case on each line: a name, COLUMNSxROWS, and the bytes, with \e
 * \r \n \t \b \\ and \xNN.  XTERM is what xterm showed for them
 * (record-screens.sh): the characters, the cursor and the answers.  Where the
 * two differ jpscreen does as xterm, for TERM says xterm.  DIFFER lists the
 * cases where one of them is not followed, "NAME tmux|xterm|both the reason".
 * One listed there that is no difference is a failure too.
 *
 * A random sequence that goes wrong is made shorter for as long as it still
 * does, and printed as a case. */
#define _GNU_SOURCE
#include <errno.h>
#include <limits.h>
#include <poll.h>
#include <signal.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

#define MOSTC 200
#define MOSTR 100
#define BATCH 24

typedef struct { uint32_t ch, fore, back, style; } Cell;
typedef struct {
    int cols, rows, x, y, wrapped, visible;
    int other, top, bottom, insert, autowrap, origin, cursor, pad;
    char title[512], answer[2048];
    Cell at[MOSTR][MOSTC];
} Seen;
typedef struct { char *p; size_t n; int cols, rows; char name[64]; } Case;

static const char *show, *work, *self;
static char sock[64], place[120];   /* tmux's socket, in a folder made for it */

static void die(const char *f, ...)
{
    va_list ap;

    va_start(ap, f);
    fprintf(stderr, "screenagree: ");
    vfprintf(stderr, f, ap);
    fprintf(stderr, "\n");
    va_end(ap);
    exit(2);
}

static char *slurp(const char *path, size_t *n)
{
    FILE *f = fopen(path, "rb");
    char *p = NULL;
    size_t have = 0, room = 0, k;

    if (f == NULL)
        return NULL;
    do {
        if (room - have < 4096)
            p = realloc(p, room = room * 2 + 8192);
        k = fread(p + have, 1, room - have - 1, f);
        have += k;
    } while (k > 0);
    fclose(f);
    p[have] = 0;
    if (n != NULL)
        *n = have;
    return p;
}

static void spill(const char *path, const char *p, size_t n)
{
    FILE *f = fopen(path, "wb");

    if (f == NULL || fwrite(p, 1, n, f) != n || fclose(f) != 0)
        die("cannot write %s", path);
}

/* --- in the terminal --- */

static int feed(char **a, int print)
{
    struct termios t;
    struct pollfd in = { 0, POLLIN, 0 };
    char got[65536], path[600], cmd[2048];
    size_t n, off = 0, m = 0;
    char *p = slurp(a[0], &n), *end;
    FILE *f;

    if (p == NULL || tcgetattr(0, &t) != 0)
        return 2;
    cfmakeraw(&t);
    tcsetattr(0, TCSANOW, &t);
    while (off < n) {
        ssize_t k = write(1, p + off, n - off);
        if (k <= 0)
            return 2;
        off += (size_t)k;
    }
    /* CAN and ESC \\ end what the bytes may have left open (tmux needs the
     * second for a string).  Then, which terminal it is: no case asks that,
     * so its answer is the last */
    if (write(1, print ? "\030\033\\\033[6n\033[>q" : "\030\033\\\033[>q", print ? 11 : 7) < 0)
        return 2;
    got[0] = 0;
    while ((end = strstr(got, "\033P>|")) == NULL || strstr(end, "\033\\") == NULL) {
        ssize_t k;
        if (poll(&in, 1, 10000) <= 0 || (k = read(0, got + m, sizeof got - 1 - m)) <= 0)
            return 2;
        m += (size_t)k;
        got[m] = 0;
    }
    if (print) {                        /* xterm's printer; then it is asked again, so that it is done */
        if (write(1, "\033[?19h\033[i\033[5n", 13) < 0 || poll(&in, 1, 10000) <= 0)
            return 2;
        usleep(20000);
    } else {
        snprintf(cmd, sizeof cmd, "tmux -u capture-pane -p -e -N -t \"$TMUX_PANE\" > '%s.pane' && "
                 "tmux -u display-message -p -t \"$TMUX_PANE\" '#{cursor_x} #{cursor_y} #{cursor_flag} "
                 "#{alternate_on} #{scroll_region_upper} #{scroll_region_lower} #{insert_flag} #{wrap_flag} "
                 "#{origin_flag} #{keypad_cursor_flag} #{keypad_flag} #{pane_title}' > '%s.state'", a[1], a[1]);
        if (system(cmd) != 0)
            return 2;
    }
    snprintf(path, sizeof path, "%s.%ld", a[1], (long)getpid());
    f = fopen(path, "wb");
    fwrite(got, 1, (size_t)(end - got), f);
    fclose(f);
    return rename(path, a[1]) != 0;
}

/* --- reading what each has --- */

static uint32_t drawn(uint32_t c)       /* the line drawing set */
{
    static const uint16_t t[] = {
        ' ', 0x25C6, 0x2592, 0x2409, 0x240C, 0x240D, 0x240A, 0xB0, 0xB1, 0x2424, 0x240B, 0x2518,
        0x2510, 0x250C, 0x2514, 0x253C, 0x23BA, 0x23BB, 0x2500, 0x23BC, 0x23BD, 0x251C, 0x2524,
        0x2534, 0x252C, 0x2502, 0x2264, 0x2265, 0x3C0, 0x2260, 0xA3, 0xB7 };

    return c >= '_' && c <= '~' ? t[c - '_'] : c;
}

static uint32_t next_char(const char **s)
{
    const unsigned char *p = (const unsigned char *)*s;
    int n = p[0] < 0x80 ? 1 : p[0] < 0xE0 ? 2 : p[0] < 0xF0 ? 3 : 4, k;
    uint32_t c = n == 1 ? p[0] : p[0] & (0xFFu >> (n + 1));

    for (k = 1; k < n; k++)
        c = c << 6 | (p[k] & 0x3F);
    *s += n;
    return c;
}

static void colors(const char *p, Cell *pen)
{
    static const int style[] = { 0, 1, 8, 16, 2, 32, 0, 64, 128, 4 };
    int v[32], n = 0, k;

    while (*p != 'm') {
        v[n] = (int)strtol(p, (char **)&p, 10);
        if (*p == ':') {                /* 4:2 is an underline of another kind; 58:... its colour */
            if (v[n] != 4)
                v[n] = 53;              /* 5:3 is a line above */
            while (*p == ':' || (*p >= '0' && *p <= '9'))
                p++;
        }
        if (n < 31)
            n++;
        if (*p == ';')
            p++;
        else if (*p != 'm')
            die("tmux wrote a sequence this does not know: %.20s", p);
    }
    for (k = 0; k < n; k++) {
        int c = v[k];
        uint32_t *to = c == 38 || (c >= 30 && c <= 39) || (c >= 90 && c <= 97) ? &pen->fore : &pen->back, dummy;

        if (c == 58)
            to = &dummy;
        if (c == 0)
            memset(pen, 0, sizeof *pen);
        else if (c <= 9)
            pen->style |= (uint32_t)style[c];
        else if (c == 38 || c == 48 || c == 58) {
            if (v[k + 1] == 5) {
                *to = 0x1000000u | (uint32_t)v[k + 2];
                k += 2;
            } else {
                *to = 0x2000000u | (uint32_t)(v[k + 2] << 16 | v[k + 3] << 8 | v[k + 4]);
                k += 4;
            }
        } else if (c == 39 || c == 49)
            *to = 0;
        else if ((c >= 30 && c <= 37) || (c >= 40 && c <= 47))
            *to = 0x1000000u | (uint32_t)(c % 10);
        else if ((c >= 90 && c <= 97) || (c >= 100 && c <= 107))
            *to = 0x1000000u | (uint32_t)(c % 10 + 8);
    }
}

#define TAB 0xFFFFFFFFu
#define ACCENT(c) (((c) >= 0x300 && (c) <= 0x36F) || (c) == 0x200B || (c) == 0x200D || ((c) >= 0xFE00 && (c) <= 0xFE0F))

/* tmux's rows, as what follows what: a tab is one thing here, and a wide
 * character one, for how wide they are is not said */
static int pane_rows(const char *p, int cols, int rows, Cell (*to)[MOSTC + 1], int *len)
{
    Cell pen = { 0, 0, 0, 0 };
    int y, lines = 0;

    for (y = 0; y < rows; y++) {
        len[y] = 0;
        if (*p == 0)
            break;
        while (*p != '\n' && *p != 0) {
            if (*p == '\033' && p[1] == '[') {
                colors(p + 2, &pen);
                p = strchr(p, 'm') + 1;
            } else if (*p == '\016' || *p == '\017') {
                lines = *p++ == '\016';
            } else {
                Cell c = pen;

                c.ch = *p == '\t' ? (p++, TAB) : next_char(&p);
                if (lines)
                    c.ch = drawn(c.ch);
                if (ACCENT(c.ch))
                    continue;           /* jpscreen drops these; so must this */
                if (len[y] >= cols + 1)
                    return -1;
                to[y][len[y]++] = c;
            }
        }
        if (*p == '\n')
            p++;
    }
    return 0;
}

static Seen *dump(char *p)
{
    Seen *s = calloc(1, sizeof *s);
    char *q;
    int y, at = 0;

    if (sscanf(p, "size %d %d\ncursor %d %d %d %d\nmodes %d %d %d %d %d %d %d %d", &s->cols, &s->rows, &s->x, &s->y,
               &s->wrapped, &s->visible, &s->other, &s->top, &s->bottom, &s->insert, &s->autowrap,
               &s->origin, &s->cursor, &s->pad) != 14)
        die("jpshow said: %.80s", p);
    q = strstr(p, "\ntitle ") + 7;
    snprintf(s->title, sizeof s->title, "%.*s", (int)strcspn(q, "\n"), q);
    q = strstr(q, "\nanswer") + 7;
    while (*q == ' ')
        s->answer[at++] = (char)strtol(q, &q, 16);
    for (y = 0; y < s->rows; y++) {
        int x = 0;

        q = strstr(q, "\nrow ") + 5;
        q += strcspn(q, " \n");
        while (*q == ' ') {
            int n = (int)strtol(q, &q, 10);
            Cell c;

            c.ch = (uint32_t)strtoul(q + 1, &q, 16);
            c.fore = (uint32_t)strtoul(q + 1, &q, 16);
            c.back = (uint32_t)strtoul(q + 1, &q, 16);
            c.style = (uint32_t)strtoul(q + 1, &q, 16);
            while (n-- > 0 && x < MOSTC)
                s->at[y][x++] = c;
        }
        if (x != s->cols)
            die("jpshow's row %d has %d cells", y, x);
    }
    return s;
}

/* Does row have what tmux has from t on, when it is at column x? */
static int row_same(const Cell *row, int cols, int x, const Cell *t, int n, int *far)
{
    static const Cell none = { ' ', 0, 0, 0 };

    if (x > *far)
        *far = x;
    if (n == 0) {
        for (; x < cols; x++)
            if (memcmp(&row[x], &none, sizeof none) != 0) {
                *far = x;
                return 0;
            }
        return 1;
    }
    if (x >= cols)
        return 0;
    if (t->ch == TAB) {                 /* as wide as fits */
        while (x < cols && row[x].ch == ' ')
            if (row_same(row, cols, ++x, t + 1, n - 1, far))
                return 1;
        return 0;
    }
    if (row[x].style & 256) {
        if (row[x].ch != t->ch || row[x].fore != t->fore || row[x].back != t->back || (row[x].style & 255) != t->style
            || x + 1 >= cols || (row[x + 1].style & 512) == 0)
            return 0;
        return row_same(row, cols, x + 2, t + 1, n - 1, far);
    }
    if (memcmp(&row[x], t, sizeof *t) != 0)
        return 0;
    return row_same(row, cols, x + 1, t + 1, n - 1, far);
}

/* What is different, or NULL */
static char *against_tmux(const Seen *s, const char *pane, const char *state, const char *answer)
{
    static Cell rows[MOSTR][MOSTC + 1];
    static char why[1200];
    int len[MOSTR], y, v[11], used = 0, x;
    char title[512], said[500], *q;

    if (pane_rows(pane, s->cols, s->rows, rows, len) != 0)
        return strcpy(why, "tmux's rows are longer than the screen");
    for (y = 0; y < s->rows; y++) {
        int far = 0;

        if (!row_same(s->at[y], s->cols, 0, rows[y], len[y], &far)) {
            const Cell *c = &s->at[y][far < s->cols ? far : s->cols - 1];
            int i = far, k;

            for (k = 0, x = 0; k < len[y] && x < far; k++)
                x += rows[y][k].ch == TAB ? 8 - x % 8 : s->at[y][x].style & 256 ? 2 : 1;
            i = k;
            sprintf(why, "row %d column %d: here %x/%x/%x/%x, tmux ", y, far, c->ch, c->fore, c->back, c->style);
            if (i < len[y])
                sprintf(why + strlen(why), "%x/%x/%x/%x", rows[y][i].ch, rows[y][i].fore, rows[y][i].back, rows[y][i].style);
            else
                strcat(why, "nothing");
            return why;
        }
    }
    if (sscanf(state, "%d %d %d %d %d %d %d %d %d %d %d %n", &v[0], &v[1], &v[2], &v[3], &v[4], &v[5], &v[6],
               &v[7], &v[8], &v[9], &v[10], &used) != 11)
        die("tmux said: %s", state);
    snprintf(title, sizeof title, "%.*s", (int)strcspn(state + used, "\n"), state + used);
    x = s->wrapped && s->autowrap ? s->cols : s->x;    /* tmux counts one more then */
#define DIFF(what, here, there) if ((here) != (there)) { sprintf(why, "%s: here %d, tmux %d", what, here, there); return why; }
    DIFF("the cursor's column", x, v[0])
    DIFF("the cursor's row", s->y, v[1])
    DIFF("the cursor is seen", s->visible, v[2])
    DIFF("the other screen", s->other, v[3])
    DIFF("the first row that scrolls", s->top, v[4])
    DIFF("the last row that scrolls", s->bottom, v[5])
    DIFF("inserting", s->insert, v[6])
    DIFF("going on in the next row", s->autowrap, v[7])
    DIFF("rows from the first that scrolls", s->origin, v[8])
    DIFF("the arrows' other codes", s->cursor, v[9])
    DIFF("the number pad's other codes", s->pad, v[10])
    if (s->title[0] != 0 && strcmp(s->title, title) != 0) {
        snprintf(why, sizeof why, "the title: here %s, tmux %s", s->title, title);
        return why;
    }
    /* tmux says it can show pictures (4) as well */
    snprintf(said, sizeof said, "%s", answer);
    while ((q = strstr(said, "\033[?1;2;4c")) != NULL)
        memmove(q + 6, q + 8, strlen(q + 8) + 1);
    if (strcmp(said, s->answer) != 0) {
        snprintf(why, sizeof why, "the answers: here %s, tmux %s", s->answer[0] ? s->answer + 1 : "none", said[0] ? said + 1 : "none");
        return why;
    }
    return NULL;
}

/* --- running both --- */

static Seen *ours(const Case *c, const char *more, char *raw_answer)
{
    char cmd[2048], path[600];
    FILE *f;
    char *p;
    size_t n;
    Seen *s;
    int st;

    (void)raw_answer;
    snprintf(path, sizeof path, "%s/ours.in", work);
    f = fopen(path, "wb");
    fwrite(c->p, 1, c->n, f);
    fputs(more, f);
    fclose(f);
    snprintf(cmd, sizeof cmd, "'%s' %d %d < '%s/ours.in' > '%s/ours.out' 2> '%s/ours.err'", show, c->cols, c->rows, work, work, work);
    st = system(cmd);
    snprintf(path, sizeof path, "%s/ours.out", work);
    p = slurp(path, &n);
    if (st != 0) {
        char *e;

        snprintf(path, sizeof path, "%s/ours.err", work);
        e = slurp(path, NULL);
        printf("jpshow ended with %d: %s\n", WIFEXITED(st) ? WEXITSTATUS(st) : -WTERMSIG(st), e);
        free(e);
        free(p);
        return NULL;
    }
    s = dump(p);
    free(p);
    return s;
}

static int tmux(const char *args)
{
    char cmd[4096];

    snprintf(cmd, sizeof cmd, "tmux -u -L %s -f /dev/null %s", sock, args);
    return system(cmd);
}

static void end_tmux(void)
{
    char path[200];

    tmux("kill-server 2> /dev/null");
    snprintf(path, sizeof path, "%s/tmux-%d/%s", place, (int)getuid(), sock);
    unlink(path);
    *strrchr(path, '/') = 0;
    rmdir(path);
    rmdir(place);
}

static void stopped(int sig)
{
    exit(128 + sig);
}

static void start_tmux(void)
{
    char *none[] = { "TMUX", "TMUX_PANE", "TMUX_TMPDIR", NULL };
    const char *tmp = getenv("TMPDIR");
    int k;

    for (k = 0; none[k] != NULL; k++)
        unsetenv(none[k]);
    setenv("HOME", work, 1);
    /* A socket's name has 107 characters at most, so not in a folder that is
     * far down: then in /tmp, for as long as this runs. */
    if (tmp == NULL || tmp[0] != '/' || strlen(tmp) > 65)
        tmp = "/tmp";
    snprintf(place, sizeof place, "%s/jpscreen-XXXXXX", tmp);
    if (mkdtemp(place) == NULL)
        die("no folder in TMPDIR");
    setenv("TMUX_TMPDIR", place, 1);
    strcpy(sock, "screens");
    signal(SIGHUP, stopped);
    signal(SIGINT, stopped);
    signal(SIGTERM, stopped);
    atexit(end_tmux);
    if (tmux("new-session -d -s keep 'sleep 1000' \\; set -g default-shell /bin/sh \\; set -g history-limit 10") != 0)
        die("tmux does not start");
}

/* All of cs through tmux: what is different for each, or NULL */
static void agree(const Case *cs, int n, char **why)
{
    int from, k;

    for (from = 0; from < n; from += BATCH) {
        int many = n - from < BATCH ? n - from : BATCH;
        char path[700], args[800];
        FILE *f;
        time_t end;

        snprintf(path, sizeof path, "%s/start", work);
        f = fopen(path, "w");
        for (k = 0; k < many; k++) {
            const Case *c = &cs[from + k];

            snprintf(args, sizeof args, "%s/%d.in", work, k);
            spill(args, c->p, c->n);
            snprintf(args, sizeof args, "%s/%d.out", work, k);
            unlink(args);
            fprintf(f, "new-session -d -x %d -y %d \"exec '%s' feed '%s/%d.in' '%s/%d.out'\"\n", c->cols, c->rows, self,
                    work, k, work, k);
        }
        fclose(f);
        snprintf(args, sizeof args, "source-file '%s/start'", work);
        if (tmux(args) != 0)
            die("tmux does not take the cases");
        end = time(NULL) + 15;
        for (k = 0; k < many; k++) {
            const Case *c = &cs[from + k];
            char *pane, *state, *answer, *w;
            Seen *s;

            snprintf(path, sizeof path, "%s/%d.out", work, k);
            while (access(path, F_OK) != 0) {
                if (time(NULL) > end)
                    die("tmux says nothing (%s)", path);
                usleep(1000);
            }
            answer = slurp(path, NULL);
            snprintf(path, sizeof path, "%s/%d.out.pane", work, k);
            pane = slurp(path, NULL);
            snprintf(path, sizeof path, "%s/%d.out.state", work, k);
            state = slurp(path, NULL);
            s = ours(c, "\030", NULL);
            w = s == NULL ? "jpshow failed" : against_tmux(s, pane, state, answer);
            why[from + k] = w == NULL ? NULL : strdup(w);
            free(s);
            free(pane);
            free(state);
            free(answer);
        }
    }
}

/* --- the cases by hand --- */

static size_t unescape(const char *s, char *to)
{
    size_t n = 0;

    while (*s != 0 && *s != '\n') {
        const char *e = "e\033r\rn\nt\tb\b\\\\", *q;
        char hex[3] = { 0, 0, 0 };

        if (*s != '\\') {
            to[n++] = *s++;
            continue;
        }
        s++;
        if (*s == 'x') {
            hex[0] = s[1];
            hex[1] = s[2];
            to[n++] = (char)strtol(hex, NULL, 16);
            s += 3;
            continue;
        }
        for (q = e; *q != 0 && *q != *s; q += 2)
            ;
        if (*q == 0)
            die("unknown escape \\%c", *s);
        to[n++] = q[1];
        s++;
    }
    return n;
}

static void say(const char *p, size_t n)
{
    size_t k;

    for (k = 0; k < n; k++) {
        unsigned char c = (unsigned char)p[k];

        if (c == 27) printf("\\e");
        else if (c == '\\') printf("\\\\");
        else if (c < 32 || c >= 127) printf("\\x%02x", c);
        else putchar(c);
    }
}

static int read_cases(const char *path, Case **out)
{
    char *p = slurp(path, NULL), *line, *rest;
    Case *cs = NULL;
    int n = 0;

    if (p == NULL)
        die("cannot read %s", path);
    for (rest = p; (line = strsep(&rest, "\n")) != NULL;) {
        Case c;
        int at = 0;

        if (line[0] == 0 || line[0] == '#')
            continue;
        if (sscanf(line, "%63s %dx%d %n", c.name, &c.cols, &c.rows, &at) != 3 || at == 0)
            die("a case is wrong: %s", line);
        c.p = malloc(strlen(line) + 1);
        c.n = unescape(line + at, c.p);
        cs = realloc(cs, (size_t)(n + 1) * sizeof *cs);
        cs[n++] = c;
    }
    *out = cs;
    return n;
}

/* the line of a file that begins with name and a space, or NULL */
static const char *line_of(const char *text, const char *name)
{
    size_t n = strlen(name);

    while (text != NULL && *text != 0) {
        if (strncmp(text, name, n) == 0 && text[n] == ' ')
            return text + n + 1;
        text = strchr(text, '\n');
        text = text == NULL ? NULL : text + 1;
    }
    return NULL;
}

/* xterm's line is: the answers in hexadecimal, a space, and the rows with a |
 * after each and the empty cells at their ends left out.  It prints # for the
 * U+FFFD its font has not. */
static char *against_xterm(const Case *c, const char *want)
{
    static char why[4000], got[2 * sizeof ((Seen *)0)->answer + MOSTR * (4 * MOSTC + 1) + 2];
    Seen *s = ours(c, "\030\033[6n", NULL);
    size_t n = 0, k;
    int x, y;

    if (s == NULL)
        return strcpy(why, "jpshow failed");
    for (k = 0; s->answer[k] != 0; k++)
        n += (size_t)sprintf(got + n, "%02x", (unsigned char)s->answer[k]);
    got[n++] = ' ';
    for (y = 0; y < s->rows; y++) {
        size_t last = n;

        for (x = 0; x < s->cols; x++) {
            uint32_t ch = s->at[y][x].ch;

            if (s->at[y][x].style & 512)
                continue;
            if (ch == 0xFFFD)
                ch = '#';
            if (ch < 0x80) got[n++] = (char)ch;
            else if (ch < 0x800) n += (size_t)sprintf(got + n, "%c%c", 0xC0 | ch >> 6, 0x80 | (ch & 63));
            else if (ch < 0x10000) n += (size_t)sprintf(got + n, "%c%c%c", 0xE0 | ch >> 12, 0x80 | (ch >> 6 & 63), 0x80 | (ch & 63));
            else n += (size_t)sprintf(got + n, "%c%c%c%c", 0xF0 | ch >> 18, 0x80 | (ch >> 12 & 63), 0x80 | (ch >> 6 & 63), 0x80 | (ch & 63));
            if (ch != ' ')
                last = n;
        }
        n = last;
        got[n++] = '|';
    }
    got[n] = 0;
    free(s);
    if (strlen(got) == strcspn(want, "\n") && strncmp(got, want, strlen(got)) == 0)
        return NULL;
    snprintf(why, sizeof why, "here %s, xterm %.*s", got, (int)strcspn(want, "\n"), want);
    return why;
}

static int by_hand(char **a, int with_xterm)
{
    Case *cs;
    int n = read_cases(a[0], &cs), k, bad = 0, listed = 0;
    char *differ = slurp(a[1], NULL), *xterm = with_xterm ? slurp(a[2], NULL) : NULL, **why = calloc((size_t)n, sizeof *why);
    const char *q, *who = with_xterm ? "xterm" : "tmux";

    if (differ == NULL || (with_xterm && xterm == NULL))
        die("cannot read %s", differ == NULL ? a[1] : a[2]);
    if (!with_xterm)
        agree(cs, n, why);
    for (k = 0; k < n; k++) {
        const char *d = line_of(differ, cs[k].name);
        int in_list = 0;

        if (d != NULL) {
            size_t len = strcspn(d, " ");

            if (strncmp(d, "tmux ", 5) != 0 && strncmp(d, "xterm ", 6) != 0 && strncmp(d, "both ", 5) != 0)
                die("%s: tmux, xterm or both?", cs[k].name);
            in_list = strncmp(d, "both ", 5) == 0 || (len == strlen(who) && strncmp(d, who, len) == 0);
        }
        if (with_xterm) {
            const char *x = line_of(xterm, cs[k].name);

            why[k] = x == NULL ? "xterm's answer is not in the file: run record-screens.sh" : against_xterm(&cs[k], x);
        }
        listed += in_list;
        if ((why[k] != NULL) != in_list) {
            printf("%s: %s%s\n", cs[k].name, why[k] != NULL ? why[k] : "listed as different, and it is not, from ",
                   why[k] != NULL ? "" : who);
            bad++;
        }
    }
    for (q = differ; q != NULL && *q != 0; q = strchr(q, '\n'), q = q == NULL ? NULL : q + 1) {
        char name[64];
        int found = 0;

        if (*q == '#' || *q == '\n' || sscanf(q, "%63s", name) != 1)
            continue;
        for (k = 0; k < n; k++)
            found |= strcmp(cs[k].name, name) == 0;
        if (!found) {
            printf("%s is listed as different, and there is no such case\n", name);
            bad++;
        }
    }
    if (bad == 0)
        printf("%d cases, as %s but for the %d listed\n", n, who, listed);
    return bad != 0;
}

static int recorded(char **a, int na)
{
    int bad = 0, k, i, all = 0;

    for (i = 0; i < na; i++) {
        size_t n, at;
        char *p = slurp(a[i], &n), *why[64];
        Case cs[64];
        int m = 0;

        if (p == NULL)
            die("cannot read %s", a[i]);
        for (k = 1; k <= 48; k++) {     /* not in the middle of a sequence */
            at = n * (size_t)k / 48;
            while (at < n && p[at] != '\033' && p[at] != '\r')
                at++;
            cs[m].p = p;
            cs[m].n = at;
            cs[m].cols = 80;
            cs[m].rows = 24;
            snprintf(cs[m++].name, 64, "%s", strrchr(a[i], '/') ? strrchr(a[i], '/') + 1 : a[i]);
        }
        agree(cs, m, why);
        for (k = 0; k < m; k++)
            if (why[k] != NULL) {
                printf("%s, its first %zu bytes: %s\n", cs[k].name, cs[k].n, why[k]);
                bad++;
                break;
            }
        all += m;
        free(p);
    }
    if (bad == 0)
        printf("%d recordings, stopped at %d places\n", na, all);
    return bad != 0;
}

/* --- random sequences --- */

static uint64_t seed;

static int rnd(int n)
{
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return (int)(seed >> 20 & 0x7FFFFFFF) % n;
}

/* The generator knows what tmux does in another way (the file DIFFER says
 * what and why), and with careful set keeps away from it:
 *  - tmux's cursor goes one past the last column, so what moves or erases
 *    from there comes only when the column is known not to be the last;
 *  - it goes back to the row before with a backspace at the first column;
 *  - inserting and deleting lines leaves its column alone, and works outside
 *    the rows that scroll;
 *  - it has no CSI a, e, I, ?1048 and !p, and keeps one saved cursor, not two;
 *  - it leaves halves of wide characters, or empties them without the colour
 *    that is set;
 *  - it empties the other screen without the colour that is set, and opening
 *    many places in a row leaves some of what was there, and the new row
 *    when a line goes on below the last one;
 *  - CSI r with rows counted from the first that scrolls goes to the first
 *    of all, and CSI b stops at the end of the row;
 *  - ESC c stays on the other screen, and ?1049l does nothing outside it, and
 *    it does not put back the character sets and the counting of rows;
 *  - CSI b goes on after some sequences, and not after what is not UTF-8;
 *  - inserting letters does not work where the line goes on below. */
typedef struct { char *p[400]; size_t n[400]; int many; } Mix;

static int careful, col, gcols, grows, gtop, gbottom, gorigin, gother, gwrap, gsaved, ginsert, gwide;

static void piece(Mix *m, const char *f, ...)
{
    va_list ap;
    char b[600];
    int n;

    va_start(ap, f);
    n = vsnprintf(b, sizeof b, f, ap);
    va_end(ap);
    m->p[m->many] = memcpy(malloc((size_t)n + 1), b, (size_t)n + 1);
    m->n[m->many++] = (size_t)n;
}

/* the column has to be known, and is below limit afterwards */
static const char *known(void)
{
    static char b[2][20];
    static int k;

    k ^= 1;
    b[k][0] = 0;
    if (careful && (col < 1 || col >= gcols)) {
        col = 1 + rnd(gcols - 1);
        snprintf(b[k], 20, "\033[%dG", col + 1);
    }
    return b[k];
}

static void wrote(int n)
{
    if (col >= 0)
        col += n;
    if (col > gcols || (col == gcols && gwrap == 0))
        col = -1;
}

static void letters(Mix *m)
{
    static const char *odd[] = { "é", "ž", "€", "─", "│", "█", "Ж", "λ", "→", "½" };
    static const char *wide[] = { "中", "文", "한", "😀", "ア" };
    char b[300] = "";
    int n = rnd(4) == 0 ? 1 + rnd(gcols + 3) : 1 + rnd(8), k, w = 0, kind = rnd(5);

    if (n > 60)
        n = 60;
    if (careful && gwrap) {             /* colour only where it does not go on below */
        if (col < 0 || col + 2 * n >= gcols)
            strcpy(b, "\033[49m");
    }
    if (careful && ginsert) {
        strcat(b, known());
        if (n > (gcols - col) / 2)
            n = (gcols - col) / 2;
    }
    for (k = 0; k < n; k++) {
        if (kind == 0 && rnd(3) == 0) {
            strcat(b, odd[rnd(10)]);
            w++;
        } else if (kind == 1 && gwide && (gwrap || !careful) && rnd(3) == 0) {
            strcat(b, wide[rnd(5)]);
            w += 2;
            if (col >= 0 && col + w > gcols)
                col = -1;               /* it may leave a place empty */
        } else {
            char one[2] = { (char)(' ' + rnd(95)), 0 };
            strcat(b, one);
            w++;
        }
    }
    piece(m, "%s", b);
    wrote(w);
}

static void sgr(Mix *m)
{
    static const char *some[] = { "", "0", "1", "2", "3", "4", "5", "7", "8", "9", "21", "22", "23", "24", "25", "27", "28",
        "29", "39", "49", "31", "42", "95", "106", "38;5;200", "48;5;17", "38;2;1;2;3", "48;2;250;251;252", "38:5:99",
        "48:2::9:8:7", "38:2:4:5:6", "4:3", "4:0", "1;31;44", "0;7", "58;5;3", "38;5;1;1", "53", "10", "99", "1;22;3" };

    piece(m, "\033[%sm", some[rnd(careful && gwide ? 21 : sizeof some / sizeof *some)]);
}

static void mixed(Mix *m, int how_many)
{
    int k;

    m->many = 0;
    col = 0;
    gtop = 0;
    gbottom = grows - 1;
    gorigin = gother = gsaved = ginsert = 0;
    gwrap = 1;
    gwide = rnd(4) == 0;
    for (k = 0; k < how_many && m->many < 380; k++) {
        int a = 1 + rnd(4), b = rnd(8) == 0 ? rnd(200) : a, x, y;
        int half = careful && gwide;    /* nothing that could halve a wide character */
        const char *pre;

        switch (rnd(46)) {
        default: letters(m); break;
        case 8: case 9: case 10: case 11: sgr(m); break;
        case 12: piece(m, "\r\n"); col = 0; break;
        case 13: piece(m, "\r"); col = 0; break;
        case 14: pre = known(); piece(m, "%s%c", pre, "\n\013\014"[rnd(3)]); break;
        case 15:
            pre = known();
            piece(m, "%s\b", pre);
            if (col > 0) col--;
            break;
        case 16:                        /* tmux keeps a tab as one thing, but not over letters */
            pre = known();
            if (careful && !ginsert && col + 9 < gcols)
                piece(m, "%s%s\033[%dG\t", pre, "tab-stops", col + 1);
            else if (!careful)
                piece(m, "\t");
            col = -1;
            break;
        case 17: case 18: case 19:
            x = rnd(gcols);
            y = rnd(grows);
            piece(m, rnd(5) == 0 ? "\033[%d;%df" : "\033[%d;%dH", y + 1, x + 1);
            col = x;
            break;
        case 20: pre = known(); piece(m, "%s\033[%d%c", pre, b, "ABCD"[rnd(4)]); col = -1; break;
        case 21: piece(m, "\033[%d%c", b, "EF"[rnd(2)]); col = 0; break;
        case 22: x = rnd(gcols); piece(m, "\033[%d%c", x + 1, "G`"[rnd(2)]); col = x; break;
        case 23: pre = known(); piece(m, "%s\033[%dd", pre, 1 + rnd(grows)); break;
        case 24: case 25:
            if (half) break;
            pre = known();
            piece(m, "%s\033[%.*sK", pre, rnd(2), "012" + rnd(3));
            break;
        case 26:
            if (half) break;
            pre = known();
            piece(m, "%s\033[%.*sJ", pre, rnd(2), "0123" + rnd(4));
            break;
        case 27: case 28:
            if (half) break;
            pre = known();
            if (careful && col < gcols - 2 && rnd(3) == 0)
                piece(m, "%s\033[%d@", pre, 1 + rnd((gcols - col) / 2));
            else
                piece(m, "%s\033[%d%c", pre, b, careful ? "PX"[rnd(2)] : "@PX"[rnd(3)]);
            break;
        case 29: case 30:
            y = gtop + rnd(gbottom - gtop + 1);
            if (careful)
                piece(m, "\033[%d;%dH\033[%d%c\r", y + 1 - (gorigin ? gtop : 0), 1 + rnd(gcols), b, "LM"[rnd(2)]);
            else
                piece(m, "\033[%d%c", b, "LM"[rnd(2)]);
            col = careful ? 0 : -1;
            break;
        case 31: pre = known(); piece(m, "%s\033[%d%c", pre, b, "ST"[rnd(2)]); break;
        case 32:
            x = rnd(grows - 1);
            y = x + 1 + rnd(grows - x - 1);
            if (rnd(3) == 0) {
                piece(m, "\033[r");
                x = 0;
                y = grows - 1;
            } else
                piece(m, "\033[%d;%dr", x + 1, y + 1);
            gtop = x;
            gbottom = y;
            if (careful && gorigin)
                piece(m, "\033[H");
            col = 0;
            break;
        case 33: pre = known(); piece(m, "%s\033%c", pre, "DM"[rnd(2)]); break;
        case 34: piece(m, "\033E"); col = 0; break;
        case 35:
            pre = known();
            if (careful && b >= gcols - col)
                b = 1;
            piece(m, "%s\033[%db", pre, b);
            col = -1;
            if (!half && rnd(2)) {
                char last = (char)('a' + rnd(26));

                pre = known();
                x = 1 + rnd(5);
                if (careful && x >= gcols - col - 1)
                    x = 1;
                if (!careful || col < gcols - 2)
                    piece(m, "%s%c\033[%db", pre, last, x);
                col = -1;
            }
            break;
        case 36:
            pre = known();
            x = rnd(careful ? 3 : 4);
            piece(m, "%s%s", pre, x == 0 ? "\033H" : x == 1 ? "\033[g" : x == 2 ? "\033[3g" : "\033[2I");
            if (x == 3) col = -1;
            break;
        case 37: pre = known(); piece(m, "%s\033[%dZ", pre, a); col = -1; break;
        case 38:
            x = rnd(2);
            if (rnd(2)) { piece(m, "\033[4%c", x ? 'h' : 'l'); ginsert = x && !half; if (half) piece(m, "\033[4l"); }
            else { piece(m, "\033[?6%c", x ? 'h' : 'l'); gorigin = x; col = 0; }
            break;
        case 39:
            x = rnd(3) != 0;
            pre = known();
            piece(m, "%s\033[?7%c", pre, x ? 'h' : 'l');
            gwrap = x;
            break;
        case 40: piece(m, "\033[?%d%c", rnd(2) ? 25 : 1, "hl"[rnd(2)]); break;
        case 41: piece(m, "\033%s", (const char *[]){ "=", ">", "(0", "(B", ")0", ")B", "(A" }[rnd(6)]); break;
        case 42: piece(m, "%c", rnd(2) ? 14 : 15); break;
        case 43:
            pre = known();
            if (rnd(2) || (careful && !gsaved)) { piece(m, "%s%s", pre, rnd(2) ? "\0337" : "\033[s"); gsaved = 1; }
            else { piece(m, rnd(2) ? "\0338" : "\033[u"); col = -1; if (careful) piece(m, "\033[?6%c", gorigin ? 'h' : 'l'), col = 0; }
            break;
        case 44:
            pre = known();
            piece(m, "%s%s\033[?%d%c", pre, careful ? "\033[49m" : "", careful ? 1049 : (int[]){ 47, 1047, 1049 }[rnd(3)],
                  "hl"[careful ? gother : rnd(2)]);
            gother ^= 1;
            if (careful && !gother) {
                piece(m, "\033[m\033(B\033)B\017\033[?6l");
                gorigin = 0;
            }
            col = -1;
            gsaved = 0;
            break;
        case 45:
            switch (rnd(16)) {
            case 0: piece(m, "\033#8"); gtop = 0; gbottom = grows - 1; col = 0; if (careful) piece(m, "\033[r"); break;
            case 1: piece(m, careful && gother ? "\033[?1049l\033c" : "\033c"); gtop = 0; gbottom = grows - 1; col = 0; gorigin = ginsert = gsaved = gother = 0; gwrap = 1; break;
            case 2: piece(m, "\033]0;name %d\a", rnd(100)); break;
            case 3: piece(m, "\033]2;žluť %d\033\\", rnd(100)); break;
            case 4: piece(m, "\033]52;c;AAAA\a"); break;
            case 5: piece(m, "\033P1$r0m\033\\"); break;
            case 6: piece(m, "\033^what\aever\033\\"); break;
            case 7: piece(m, "\033[?2004h\033[>4;2m\033[?4m\033[?1006l"); break;
            case 8: piece(m, "\033[1;2;3;4$x\033[2 q\033[1$q"); break;
            case 9: piece(m, "\033[5n\033[c"); break;
            case 10: pre = known(); piece(m, "%s\033[3\0301", pre); wrote(1); break;
            case 11: piece(m, "\a\177%c", 0x05); break;
            case 12: piece(m, "\xff\xc0\a"); wrote(2); break;
            case 13: piece(m, "\033[1;?2h\033[4;<3m\033[1 2h"); break;
            case 14: piece(m, "\033%%G\033*0\033+B\033 F\a"); break;
            case 15: piece(m, "\033[2\033[1;1H"); col = 0; break;
            }
            break;
        }
    }
}

static void join(const Mix *m, const char *out, Case *c)
{
    int k;

    c->n = 0;
    c->p = malloc(400 * 600);
    for (k = 0; k < m->many; k++)
        if (out == NULL || !out[k]) {
            memcpy(c->p + c->n, m->p[k], m->n[k]);
            c->n += m->n[k];
        }
}

/* What is different, without the numbers: a shorter sequence has to go wrong
 * in the same way, or it may only meet what the generator keeps away from */
static const char *kind(const char *why)
{
    static char b[80];
    size_t n = 0;

    for (; *why != 0 && *why != ':' && n < sizeof b - 1; why++)
        if (*why < '0' || *why > '9')
            b[n++] = *why;
    b[n] = 0;
    return b;
}

static int randoms(uint64_t first, int n)
{
    Mix *ms = calloc((size_t)n, sizeof *ms);
    Case *cs = calloc((size_t)n, sizeof *cs);
    char **why = calloc((size_t)n, sizeof *why);
    int k, bad = 0;
    size_t bytes = 0;

    careful = 1;
    for (k = 0; k < n; k++) {
        static const int sizes[][2] = { { 10, 4 }, { 20, 6 }, { 80, 24 }, { 33, 3 }, { 9, 12 } };
        const int *z = sizes[rnd(1) + k % 5];

        seed = (first + (uint64_t)k) * 0x9E3779B97F4A7C15ull + 1;
        gcols = cs[k].cols = z[0];
        grows = cs[k].rows = z[1];
        mixed(&ms[k], 5 + rnd(80));
        join(&ms[k], NULL, &cs[k]);
        bytes += cs[k].n;
    }
    agree(cs, n, why);
    for (k = 0; k < n && bad < 3; k++) {
        char out[400] = { 0 }, first_kind[80];
        int size, at;

        if (why[k] == NULL)
            continue;
        bad++;
        strcpy(first_kind, kind(why[k]));
        printf("random %llu: %s\n", (unsigned long long)first + (unsigned long long)k, why[k]);
        /* shorter, by leaving out pieces, more at a time first */
        for (size = ms[k].many / 2; size > 0; size /= 2)
            for (at = 0; at < ms[k].many; at += size) {
                char try[400], *w;
                Case c = cs[k];
                int i;

                memcpy(try, out, sizeof try);
                for (i = at; i < at + size && i < ms[k].many; i++)
                    try[i] = 1;
                if (memcmp(try, out, sizeof try) == 0)
                    continue;
                join(&ms[k], try, &c);
                agree(&c, 1, &w);
                free(c.p);
                if (w != NULL && strcmp(kind(w), first_kind) == 0) {
                    memcpy(out, try, sizeof out);
                    why[k] = w;
                }
            }
        join(&ms[k], out, &cs[k]);
        printf("  shorter: %s\n  wrong %dx%d ", why[k], cs[k].cols, cs[k].rows);
        say(cs[k].p, cs[k].n);
        printf("\n");
    }
    if (bad == 0)
        printf("%d random sequences, %zu bytes\n", n, bytes);
    return bad != 0;
}

int main(int argc, char **argv)
{
    static char me[PATH_MAX], dir[PATH_MAX];      /* what realpath may write */

    if (argc >= 4 && strcmp(argv[1], "feed") == 0)
        return feed(argv + 2, argc > 4);
    if (argc == 4 && strcmp(argv[1], "list") == 0) {
        Case *cs;
        int n = read_cases(argv[2], &cs), k;

        for (k = 0; k < n; k++) {
            snprintf(me, sizeof me, "%s/%s.in", argv[3], cs[k].name);
            spill(me, cs[k].p, cs[k].n);
            printf("%s %dx%d\n", cs[k].name, cs[k].cols, cs[k].rows);
        }
        return 0;
    }
    if (argc >= 3 && (strcmp(argv[1], "mix") == 0 || strcmp(argv[1], "bytes") == 0)) {
        int text = argv[1][0] == 'm', n = argc > 3 ? atoi(argv[3]) : 1, k;

        for (k = 0; k < n; k++) {
            Mix m;
            Case c;

            seed = (strtoull(argv[2], NULL, 10) + (uint64_t)k) * 0x9E3779B97F4A7C15ull + 1;
            gcols = text ? 10 : 80;
            grows = text ? 4 : 24;
            mixed(&m, 5 + rnd(20));
            join(&m, NULL, &c);
            if (text) {
                say(c.p, c.n);
                printf("\n");
            } else
                fwrite(c.p, 1, c.n, stdout);
            free(c.p);
        }
        return 0;
    }
    if (argc < 4)
        die("see the top of screenagree.c");
    if (realpath(argv[0], me) == NULL || realpath(argv[2], dir) == NULL)
        die("no folder %s", argv[2]);
    self = me;
    show = argv[1];
    work = dir;
    setvbuf(stdout, NULL, _IOLBF, 0);
    if (strcmp(argv[3], "xterm") == 0 && argc == 7)
        return by_hand(argv + 4, 1);
    start_tmux();
    if (strcmp(argv[3], "cases") == 0 && argc == 6)
        return by_hand(argv + 4, 0);
    if (strcmp(argv[3], "recorded") == 0)
        return recorded(argv + 4, argc - 4);
    if (strcmp(argv[3], "random") == 0 && argc == 6)
        return randoms(strtoull(argv[4], NULL, 10), atoi(argv[5]));
    die("see the top of screenagree.c");
    return 2;
}

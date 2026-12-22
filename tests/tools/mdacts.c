/*
 * mdacts.c - a list of actions, done to mdedit in its window, and to a model
 * that knows no GTK (stage 11, part 5).
 *
 *   mdacts make SEED COUNT                    a list, on standard output
 *   mdacts play LIST FILE DIR SEE PID         play it
 *
 * FILE is open in the editor PID, and the model starts with
 * what is in it.  DIR holds lookrun, toolrun, mdshow and mdlooks, and SEE is
 * the file tests/tools/gtksee.c writes.  Keys and clicks go through
 * xdotool.  After every action
 *
 *   - the text box holds the model's text, and has its cursor or selection;
 *   - every style in it and in the preview, and the preview's text, are what
 *     lookrun says of that text, and lookrun is held to the list of blocks
 *     mdshow prints by tests/tools/mdlooks;
 *   - after "save" the file is the text, byte for byte.
 *
 * What a button writes the model asks toolrun (mdtools, held by mdpress).
 * How far one step of undo goes is mdsteps' business: here the text after it
 * has to be one that was there before, and in the end the first one.
 *
 * A list has one action on each line (N is how often):
 *     start N, end N   Ctrl+Home and N times Right; Ctrl+End and Left
 *     select N         Shift+Right          all     Ctrl+A
 *     type TEXT        \n is Return         back N, del N
 *     button K, key K  the button's click, or its shortcut (3, 4 and 10)
 *     copy, cut, paste, copy_shown (the preview's text, to paste)
 *     undo N, redo N, save, first (undo until it is the first text, and
 *     redo until it is the last)
 */
#define _POSIX_C_SOURCE 200809L

#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define MOST 15000                      /* bytes of text; mdlooks takes 20,000 */

static unsigned long long state;
static int rnd(int n)
{
    state ^= state << 13;
    state ^= state >> 7;
    state ^= state << 17;
    return (int)((state >> 11) % (unsigned long long)n);
}

/* ---- a list ---- */

static void make(long seed, int count)
{
    static const char *const words[] = {
        "a", "word", "two words ", " ", "*", "**", "`", "```\\n", "$", "$x$", "$$\\n", "\\n", "\\n\\n", "\\n\\n",
        "# ", "\\n## ", "- ", "\\n- ", "\\n  - ", "1. ", "\\n2. ", "> ", "\\n> ", "[", "](u)", "[l](h)", "|", "| a | b |\\n|---|--:|\\n| c | d |",
        "---\\n", "\\\\", "**b**", "*i*", "`c`", "_", "\\n\\n~~~\\nx\\n\\ny\\n~~~\\n"
    };
    int k;

    state = 88172645463325252ull + (unsigned long long)seed * 7919;
    for (k = 0; k < count; k++)
        switch (rnd(20)) {
        case 0: case 1: case 2: printf("start %d\n", rnd(rnd(2) ? 10 : 120)); break;
        case 3: case 4: printf("end %d\n", rnd(rnd(2) ? 10 : 120)); break;
        case 5: case 6: printf("select %d\n", 1 + rnd(rnd(3) ? 12 : 90)); break;
        case 7: case 8: case 9: case 10: case 11:
            printf("type %s\n", words[rnd((int)(sizeof words / sizeof words[0]))]); break;
        case 12: printf("back %d\n", 1 + rnd(8)); break;
        case 13: printf("del %d\n", 1 + rnd(8)); break;
        case 14: case 15: printf("button %d\n", rnd(13)); break;
        case 16: printf("key %d\n", rnd(3) == 0 ? 10 : 3 + rnd(2)); break;
        case 17: printf("%s\n", rnd(5) == 0 ? "copy_shown" : rnd(3) == 0 ? "cut" : "copy"); printf("start %d\npaste\n", rnd(100)); k += 2; break;
        case 18: printf("undo %d\n", 1 + rnd(9)); break;
        default: printf(rnd(4) == 0 ? "save\n" : "redo %d\n", 1 + rnd(9)); break;
        }
    printf("save\nfirst\nsave\n");
}

/* ---- what the window shows ---- */

struct shown { char *text; size_t n; char *styles[20000]; int nstyles; long from, upto; char *all; };
static struct shown is[2], want[2];
static const char *dir, *see_file;
static pid_t pid;
static int buttons[13][2];

static char t[MOST + 5000];             /* the model */
static int n, from, upto;               /* the selection, in bytes */
static char clip[MOST];
static char *was[20000];                /* the texts there were, and where it is */
static int nwas, at_was;
static char line[2000];
static int line_no;
static char path[2000];

static void nap(void)
{
    struct timespec s = { 0, 10000000 };

    nanosleep(&s, NULL);
}

static void fail(const char *what)
{
    printf("line %d of the list, %s: %s\n", line_no, line, what);
    exit(1);
}

static char *read_all(const char *file)
{
    FILE *f = fopen(file, "rb");
    size_t room = 1000, k = 0, got;
    char *p = malloc(room);

    if (f == NULL || p == NULL) {
        free(p);
        return NULL;
    }
    while ((got = fread(p + k, 1, room - k - 1, f)) > 0) {
        k += got;
        if (room - k < 2 && (p = realloc(p, room *= 2)) == NULL)
            exit(2);
    }
    fclose(f);
    p[k] = '\0';
    return p;
}

static int by_text(const void *a, const void *b)
{
    return strcmp(*(char *const *)a, *(char *const *)b);
}

/* The two boxes in p: each begins with a line that starts with one of the
 * heads.  Points into p. */
static int read_boxes(char *p, struct shown *to, const char *const heads[2])
{
    char *s = p, *end, *out = NULL;
    int box = -1, k;

    for (k = 0; k < 2; k++) {
        to[k].n = 0;
        to[k].nstyles = 0;
        to[k].from = to[k].upto = -1;
        to[k].text = "";
    }
    for (; s != NULL && *s != '\0'; s = end) {
        end = strchr(s, '\n');
        if (end != NULL)
            *end++ = '\0';
        if (box < 1 && strncmp(s, heads[box + 1], strlen(heads[box + 1])) == 0) {
            box++;
            out = NULL;
        } else if (box >= 0 && strncmp(s, "style ", 6) == 0) {
            if (to[box].nstyles == 20000)
                fail("too many styles for mdacts");
            to[box].styles[to[box].nstyles++] = s + 6;
        } else if (box >= 0 && strncmp(s, "chars ", 6) == 0) {
            sscanf(s, "chars %*d, select %ld %ld", &to[box].from, &to[box].upto);
        } else if (box >= 0 && strncmp(s, "line ", 5) == 0) {
            size_t len = strlen(s + 5);

            if (out == NULL)            /* the lines are put together in place */
                to[box].text = out = s + 5;
            else
                *out++ = '\n';
            memmove(out, s + 5, len);
            out += len;
            *out = '\0';
            to[box].n = (size_t)(out - to[box].text);
        }
    }
    for (k = 0; k < 2; k++)
        qsort(to[k].styles, (size_t)to[k].nstyles, sizeof(char *), by_text);
    return box == 1;
}

static int look(void)
{
    static const char *const heads[2] = { "widget GtkTextView ", "widget GtkTextView " };
    static char *p;
    int k;

    unlink(see_file);
    if (kill(pid, SIGUSR1) != 0)
        fail("the editor is gone");
    for (k = 0; k < 500 && access(see_file, R_OK) != 0; k++)
        nap();
    free(p);
    p = read_all(see_file);
    if (p == NULL)
        fail("the editor does not answer");
    return read_boxes(p, is, heads);
}

/* DIR/PROGRAM with more words after it: what it prints. */
static char *run(const char *program, const char *more)
{
    static char *p;
    static char command[9000], out[2100];

    snprintf(out, sizeof out, "%s.out", path);
    snprintf(command, sizeof command, "'%s/%s' %s '%s' > '%s' 2>&1", dir, program, more, path, out);
    free(p);
    if (system(command) != 0) {
        p = read_all(out);
        printf("%s: %.900s\n", program, p != NULL ? p : "");
        fail("a program of the test did not end well");
    }
    p = read_all(out);
    if (p == NULL)
        fail("no output");
    return p;
}

static void put_file(const char *head)
{
    FILE *f = fopen(path, "wb");

    if (f == NULL)
        exit(2);
    fputs(head, f);
    fwrite(t, 1, (size_t)n, f);
    if (*head != '\0')
        putc('\n', f);
    fclose(f);
}

static int same(const struct shown *a, const struct shown *b)
{
    int k;

    if (a->n != b->n || memcmp(a->text, b->text, a->n) != 0 || a->nstyles != b->nstyles)
        return 0;
    for (k = 0; k < a->nstyles; k++)
        if (strcmp(a->styles[k], b->styles[k]) != 0)
            return 0;
    return 1;
}

static void differ(const char *box, const struct shown *a, const struct shown *b)
{
    int k, j;

    printf("--- the %s is\n%.*s\n--- and should be\n%.*s\n---\n", box, (int)a->n, a->text, (int)b->n, b->text);
    for (k = j = 0; k < a->nstyles || j < b->nstyles; ) {
        int c = k == a->nstyles ? 1 : j == b->nstyles ? -1 : strcmp(a->styles[k], b->styles[j]);

        if (c != 0)
            printf("%s: %s\n", c < 0 ? "too much" : "missing", c < 0 ? a->styles[k] : b->styles[j]);
        k += c <= 0;
        j += c >= 0;
    }
}

static int letters(int k)
{
    int i, c = 0;

    for (i = 0; i < k; i++)
        c += (t[i] & 0xC0) != 0x80;
    return c;
}

static void check(void)
{
    static const char *const heads[2] = { "text", "preview" };
    static char programs[5000];
    char *p;
    int tries;

    put_file("");
    snprintf(programs, sizeof programs, "'%s/mdshow' '%s/lookrun'", dir, dir);
    if (strcmp(run("mdlooks", programs), "1 document, 0 wrong\n") != 0)
        fail("mdlooks did not say that it is right");
    p = run("lookrun", "--seen");
    if (!read_boxes(p, want, heads))
        fail("lookrun said nothing");
    for (tries = 0; ; tries++) {
        if (look() && same(&is[0], &want[0]) && same(&is[1], &want[1])
            && is[0].from == letters(from) && is[0].upto == letters(upto))
            return;
        if (tries == (getenv("JP10_BROKEN") != NULL ? 60 : 300))
            break;
        nap();
    }
    if (!same(&is[0], &want[0])) {
        differ("text", &is[0], &want[0]);
        fail("the text box is not as the model");
    }
    if (!same(&is[1], &want[1])) {
        differ("preview", &is[1], &want[1]);
        fail("the preview is not as the model");
    }
    printf("selected %ld to %ld, not %d to %d\n", is[0].from, is[0].upto, letters(from), letters(upto));
    fail("the cursor is not where the model has it");
}

/* ---- the model ---- */

static int back_one(int k) { while (k > 0 && (t[--k] & 0xC0) == 0x80) ; return k; }
static int on_one(int k) { if (k < n) k++; while (k < n && (t[k] & 0xC0) == 0x80) k++; return k; }

static void remember(void)              /* the text, if it is another one */
{
    if (nwas > 0 && strcmp(was[at_was], t) == 0)
        return;
    while (nwas > at_was + 1)
        free(was[--nwas]);
    if (nwas == 20000)
        fail("too many texts for mdacts");
    was[nwas] = strdup(t);
    at_was = nwas++;
}

static void change(int a, int z, const char *s, int len)
{
    if (n - (z - a) + len > MOST)
        fail("the text is too long for mdacts");
    memmove(t + a + len, t + z, (size_t)(n - z));
    memcpy(t + a, s, (size_t)len);
    n += len - (z - a);
    t[n] = '\0';
    from = upto = a + len;
    remember();
}

/* ---- the hands ---- */

static void command(const char *form, const char *a, int k)
{
    char buf[400];

    snprintf(buf, sizeof buf, form, a, k);
    if (system(buf) != 0)
        fail("xdotool failed");
}

static void key(const char *name, int times)
{
    if (times > 0)
        command("xdotool key --delay 2 --repeat-delay 2 --repeat %2$d %1$s", name, times);
}

/* (xdotool type loses a new line at the start or at the end) */
static void type(const char *s)
{
    while (*s != '\0') {
        size_t len = strcspn(s, "\n");

        if (len > 0) {
            FILE *f = popen("xdotool type --delay 3 --file -", "w");

            if (f == NULL)
                fail("no xdotool");
            fwrite(s, 1, len, f);
            if (pclose(f) != 0)
                fail("xdotool failed");
            s += len;
        }
        len = strspn(s, "\n");
        key("Return", (int)len);
        s += len;
    }
}

static void find_buttons(void)
{
    static const char *const tips[13] = { "Heading 1", "Heading 2", "Heading 3", "Bold", "Italic", "Code:", "Code block",
                                          "Bullet", "Numbered", "Quote", "Link", "Line across", "Table" };
    char *p, *s;
    int k, x, y, w, h, used;

    look();
    p = read_all(see_file);
    for (s = p; s != NULL; s = strchr(s, '\n'), s = s != NULL ? s + 1 : NULL)
        if (sscanf(s, "widget GtkToolButton %d %d %d %d %n", &x, &y, &w, &h, &used) == 4)
            for (k = 0; k < 13; k++)
                if (strncmp(s + used, tips[k], strlen(tips[k])) == 0) {
                    buttons[k][0] = x + w / 2;
                    buttons[k][1] = y + h / 2;
                }
    free(p);
    for (k = 0; k < 13; k++)
        if (buttons[k][0] == 0)
            fail(tips[k]);
}

static void tool(int k, int by_key)
{
    char head[100], *p, *body;
    int status, select, select_upto, len;

    snprintf(head, sizeof head, "%d %d %d %d\n", k, from, upto, n);
    put_file(head);
    p = run("toolrun", "");
    if (sscanf(p, "%d %*d %*d %d %d %d", &status, &select, &select_upto, &len) != 4 || len > MOST)
        fail("toolrun said something else");
    if (by_key)
        key(k == 3 ? "ctrl+b" : k == 4 ? "ctrl+i" : "ctrl+k", 1);
    else {
        char buf[100];

        snprintf(buf, sizeof buf, "xdotool mousemove %d %d click 1", buttons[k][0], buttons[k][1]);
        command("%s", buf, 0);
    }
    if (status != 0)                    /* it does nothing here */
        return;
    body = strchr(p, '\n') + 1;
    memcpy(t, body, (size_t)len);
    n = len;
    t[n] = '\0';
    from = select;
    upto = select_upto;
    remember();
}

/* Back, or forward: to one of the texts there were.  Ctrl+A is a fence: all
 * is selected only when the keys before it are dealt with. */
static void step(int way, int times)
{
    int k, tries, empty = n == 0;

    key("ctrl+Home", 1);
    key(way < 0 ? "ctrl+z" : "ctrl+y", times);
    key("ctrl+a", 1);
    for (tries = 0; tries < 500; tries++) {
        look();
        k = (int)is[0].n;
        if (k > MOST)
            fail("the text is too long for mdacts");
        memcpy(t, is[0].text, (size_t)k);
        t[k] = '\0';
        if (is[0].from == 0 && is[0].upto == letters(k) && (k > 0 || !empty || tries > 30))
            break;
        nap();
    }
    if (tries == 500)
        fail("the keys are not dealt with");
    key("ctrl+Home", 1);
    for (k = at_was; k >= 0 && k < nwas; k += way)
        if (strcmp(was[k], t) == 0)
            break;
    if (k < 0 || k >= nwas) {
        printf("--- the text\n%s\n", t);
        fail("this text was never there");
    }
    at_was = k;
    n = (int)strlen(t);
    from = upto = 0;
}

static void play(const char *list, const char *file)
{
    FILE *f = fopen(list, "r");
    char word[50], raw[1000], *p;
    int k, i, len;

    if (f == NULL || (p = read_all(file)) == NULL || strlen(p) > MOST)
        fail("no list, or no file");
    strcpy(t, p);
    free(p);
    n = (int)strlen(t);
    snprintf(path, sizeof path, "%s.model", see_file);
    remember();
    find_buttons();
    check();
    while (fgets(line, sizeof line, f) != NULL) {
        line_no++;
        line[strcspn(line, "\n")] = '\0';
        if (line[0] == '#' || line[0] == '\0')
            continue;
        k = 1;
        if (sscanf(line, "%49s %d", word, &k) < 1)
            continue;
#define DO(name) (strcmp(word, name) == 0)
        if (DO("start")) {
            key("ctrl+Home", 1);
            key("Right", k);
            for (from = 0; k > 0; k--)
                from = on_one(from);
            upto = from;
        } else if (DO("end")) {
            key("ctrl+End", 1);
            key("Left", k);
            for (from = n; k > 0; k--)
                from = back_one(from);
            upto = from;
        } else if (DO("select")) {      /* from where the cursor is; "start" goes before it */
            if (from != upto)
                continue;
            key("shift+Right", k);
            for (; k > 0; k--)
                upto = on_one(upto);
        } else if (DO("all")) {
            key("ctrl+a", 1);
            from = 0;
            upto = n;
        } else if (DO("type")) {
            for (i = 5, len = 0; line[i] != '\0'; i++)
                if (line[i] == '\\' && line[i + 1] != '\0')
                    raw[len++] = line[++i] == 'n' ? '\n' : line[i];
                else
                    raw[len++] = line[i];
            raw[len] = '\0';
            type(raw);
            for (i = 0; i < len; i++)
                change(i == 0 ? from : upto, upto, raw + i, 1);
        } else if (DO("back") || DO("del")) {
            key(DO("back") ? "BackSpace" : "Delete", k);
            for (; k > 0; k--)
                if (from != upto)
                    change(from, upto, "", 0);
                else if (DO("back"))
                    change(back_one(from), from, "", 0);
                else
                    change(from, on_one(from), "", 0);
        } else if (DO("button") || DO("key")) {
            tool(k, DO("key"));
        } else if (DO("copy") || DO("cut")) {
            key(DO("copy") ? "ctrl+c" : "ctrl+x", 1);
            if (from != upto) {
                memcpy(clip, t + from, (size_t)(upto - from));
                clip[upto - from] = '\0';
                if (DO("cut"))
                    change(from, upto, "", 0);
            }
        } else if (DO("copy_shown")) {
            /* the mouse in the preview, everything, and back to the text */
            char buf[200];
            int x = 0, y = 0, w = 0, h = 0, views = 0;

            p = read_all(see_file);
            for (char *s = p; s != NULL; s = strchr(s, '\n'), s = s != NULL ? s + 1 : NULL)
                if (sscanf(s, "widget GtkTextView %d %d %d %d", &x, &y, &w, &h) == 4 && ++views == 2)
                    break;
            free(p);
            snprintf(buf, sizeof buf, "xdotool mousemove %d %d click 1 key ctrl+a ctrl+c key ctrl+Home", x + w / 2, y + h - 5);
            command("%s", buf, 0);
            if (is[1].n >= MOST)
                fail("the preview is too long for mdacts");
            if (is[1].n > 0)
                strcpy(clip, is[1].text);
            views = 0;
            p = read_all(see_file);
            for (char *s = p; s != NULL; s = strchr(s, '\n'), s = s != NULL ? s + 1 : NULL)
                if (sscanf(s, "widget GtkTextView %d %d %d %d", &x, &y, &w, &h) == 4 && ++views == 1)
                    break;
            free(p);
            snprintf(buf, sizeof buf, "xdotool mousemove %d %d click 1 key ctrl+Home", x + w / 2, y + h / 2);
            command("%s", buf, 0);
            from = upto = 0;
        } else if (DO("paste")) {
            key("ctrl+v", 1);
            if (clip[0] != '\0')
                change(from, upto, clip, (int)strlen(clip));
        } else if (DO("undo")) {
            step(-1, k);
        } else if (DO("redo")) {
            step(1, k);
        } else if (DO("first")) {
            step(-1, 2 * nwas + 5);
            if (at_was != 0 && strcmp(t, was[0]) != 0)
                fail("undo does not come back to the first text");
            check();
            step(1, 2 * nwas + 5);
            if (strcmp(t, was[nwas - 1]) != 0)
                fail("redo does not come back to the last text");
        } else if (DO("save")) {
            int tries;

            key("ctrl+s", 1);
            for (tries = 0, p = NULL; tries < 300; tries++) {
                free(p);
                p = read_all(file);
                if (p != NULL && strcmp(p, t) == 0)
                    break;
                nap();
            }
            free(p);
            if (tries == 300)
                fail("the file is not the text");
        } else {
            fail("no such action");
        }
        check();
    }
    fclose(f);
    printf("%d actions, 0 wrong\n", line_no);
}

int main(int argc, char **argv)
{
    if (argc == 4 && strcmp(argv[1], "make") == 0) {
        make(atol(argv[2]), atoi(argv[3]));
        return 0;
    }
    if (argc != 7 || strcmp(argv[1], "play") != 0) {
        fprintf(stderr, "usage: mdacts make SEED COUNT, or mdacts play LIST FILE DIR SEE PID\n");
        return 2;
    }
    dir = argv[4];
    see_file = argv[5];
    pid = (pid_t)atol(argv[6]);
    play(argv[2], argv[3]);
    return 0;
}

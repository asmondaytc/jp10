/*
 * gtksee.c - writes down what a GTK program shows, and what it hands back
 * (stage 11).
 *
 *   gcc -shared -fPIC -o gtksee.so gtksee.c $(pkg-config --cflags --libs gtk+-3.0) -ldl
 *
 * It is loaded in front of GTK with LD_PRELOAD.  When the program gets the
 * signal SIGUSR1 it writes to the file GTKSEE names, from GTK's main loop:
 *
 *   window TITLE
 *   widget TYPE X Y WIDTH HEIGHT TOOLTIP     each one that is shown; places
 *                                            are on the screen
 *   words TEXT                               what a label says, a line's end
 *                                            in it as \\n
 *   chars N, select FROM UPTO                of a text box, in characters
 *   scroll AT PAGE ALL                       how far down it is, in dots
 *   link X Y                                 on the screen: the start of the
 *                                            first stretch of the tag "link"
 *   style NAME FROM UPTO                     each stretch of each tag, by name
 *   line TEXT                                each line of the text
 *
 * The file is there only when it is whole.  When the program ends it writes
 * to GTKSEE.count one line for each kind of thing the program made: NAME MADE GONE
 * ("tags" and "name", which not every program has, only if it made some).
 * The texts are those of gtk_text_buffer_get_text, which go back with g_free.
 * A name is what GLib and the file dialog hand out as a file's name.
 * Nothing here runs by itself, so the program is as idle as without it.
 */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE         /* RTLD_NEXT */
#endif
#include <dlfcn.h>
#include <glib-unix.h>
#include <gtk/gtk.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

enum { WINDOW, VIEW, BUFFER, KEYS, SURFACE, TEXT, TAGS, NAME, KINDS };
static const char *const names[KINDS] = {
    "window", "view", "buffer", "keys", "surface", "text", "tags", "name"
};
static int made[KINDS], gone[KINDS];
static struct { void *p; int kind; } texts[1000];       /* handed out, and not back yet */

static void *next(const char *name)
{
    void *f = dlsym(RTLD_NEXT, name);

    if (f == NULL) {
        fprintf(stderr, "gtksee: there is no %s\n", name);
        exit(99);
    }
    return f;
}

/* Did the program itself make this call?  GTK makes windows, text boxes and
 * pictures of its own, and keeps some. */
static int ours(void *caller)
{
    Dl_info from;

    return dladdr(caller, &from) != 0 && strstr(from.dli_fname, ".so") == NULL;
}
#define OURS ours(__builtin_return_address(0))

static void is_gone(gpointer kind, GObject *was)
{
    (void)was;
    gone[GPOINTER_TO_INT(kind)]++;
}

static void follow(gpointer object, int kind)
{
    made[kind]++;
    g_object_weak_ref(G_OBJECT(object), is_gone, GINT_TO_POINTER(kind));
}

/* ---- what is shown ---- */

struct stretch {
    FILE *f;
    GtkTextBuffer *b;
};

static void see_tag(GtkTextTag *tag, gpointer data)
{
    struct stretch *s = data;
    GtkTextIter at;
    char *name;
    int from = -1;

    g_object_get(tag, "name", &name, NULL);
    gtk_text_buffer_get_start_iter(s->b, &at);
    do {
        if (from < 0 && gtk_text_iter_starts_tag(&at, tag)) {
            from = gtk_text_iter_get_offset(&at);
        } else if (from >= 0 && gtk_text_iter_ends_tag(&at, tag)) {
            fprintf(s->f, "style %s %d %d\n", name != NULL ? name : "-", from,
                    gtk_text_iter_get_offset(&at));
            from = gtk_text_iter_starts_tag(&at, tag) ? gtk_text_iter_get_offset(&at) : -1;
        }
    } while (gtk_text_iter_forward_to_tag_toggle(&at, tag));
    if (from >= 0)
        fprintf(s->f, "style %s %d %d\n", name != NULL ? name : "-", from,
                gtk_text_buffer_get_char_count(s->b));
    g_free(name);
}

static void see_place(FILE *f, GtkTextView *v, int x, int y)
{
    GtkAdjustment *a = gtk_scrollable_get_vadjustment(GTK_SCROLLABLE(v));
    GtkTextBuffer *b = gtk_text_view_get_buffer(v);
    GtkTextTag *link = gtk_text_tag_table_lookup(gtk_text_buffer_get_tag_table(b), "link");
    GtkTextIter at;

    if (a != NULL)
        fprintf(f, "scroll %d %d %d\n", (int)gtk_adjustment_get_value(a),
                (int)gtk_adjustment_get_page_size(a), (int)gtk_adjustment_get_upper(a));
    gtk_text_buffer_get_start_iter(b, &at);
    if (link != NULL && (gtk_text_iter_starts_tag(&at, link) || gtk_text_iter_forward_to_tag_toggle(&at, link))) {
        GdkRectangle r;
        int wx, wy;

        gtk_text_view_get_iter_location(v, &at, &r);
        gtk_text_view_buffer_to_window_coords(v, GTK_TEXT_WINDOW_WIDGET, r.x + r.width / 2,
                                              r.y + r.height / 2, &wx, &wy);
        fprintf(f, "link %d %d\n", x + wx, y + wy);
    }
}

static void see(GtkWidget *w, gpointer data)
{
    FILE *f = data;
    GtkAllocation a;
    int x = 0, y = 0, wx = 0, wy = 0;
    char *tip;

    if (!gtk_widget_get_mapped(w))
        return;
    gtk_widget_get_allocation(w, &a);
    gtk_widget_translate_coordinates(w, gtk_widget_get_toplevel(w), 0, 0, &x, &y);
    gdk_window_get_origin(gtk_widget_get_window(gtk_widget_get_toplevel(w)), &wx, &wy);
    tip = gtk_widget_get_tooltip_text(w);
    fprintf(f, "widget %s %d %d %d %d %s\n", G_OBJECT_TYPE_NAME(w), wx + x, wy + y, a.width, a.height,
            tip != NULL ? tip : "");
    g_free(tip);
    if (GTK_IS_LABEL(w)) {
        const char *t = gtk_label_get_text(GTK_LABEL(w));

        fprintf(f, "words ");
        for (; *t != '\0'; t++)
            if (*t == '\n')
                fprintf(f, "\\n");
            else
                fputc(*t, f);
        fputc('\n', f);
    }
    if (GTK_IS_TEXT_VIEW(w)) {
        struct stretch s;
        GtkTextIter from, upto;
        char *t, *line;

        s.f = f;
        s.b = gtk_text_view_get_buffer(GTK_TEXT_VIEW(w));
        gtk_text_buffer_get_selection_bounds(s.b, &from, &upto);
        fprintf(f, "chars %d, select %d %d\n", gtk_text_buffer_get_char_count(s.b),
                gtk_text_iter_get_offset(&from), gtk_text_iter_get_offset(&upto));
        see_place(f, GTK_TEXT_VIEW(w), wx + x, wy + y);
        gtk_text_tag_table_foreach(gtk_text_buffer_get_tag_table(s.b), see_tag, &s);
        gtk_text_buffer_get_bounds(s.b, &from, &upto);
        t = gtk_text_iter_get_text(&from, &upto);
        for (line = t; line != NULL; ) {
            char *end = strchr(line, '\n');

            fprintf(f, "line %.*s\n", end != NULL ? (int)(end - line) : (int)strlen(line), line);
            line = end != NULL ? end + 1 : NULL;
        }
        g_free(t);
    }
    if (GTK_IS_CONTAINER(w))
        gtk_container_forall(GTK_CONTAINER(w), see, f);
}

static gboolean write_down(gpointer data)
{
    const char *name = getenv("GTKSEE");
    char *part = g_strdup_printf("%s.%ld", name, (long)getpid());
    GList *all = gtk_window_list_toplevels(), *l;
    FILE *f = fopen(part, "w");

    (void)data;
    if (f != NULL) {
        for (l = all; l != NULL; l = l->next)
            if (gtk_widget_get_mapped(GTK_WIDGET(l->data))) {
                const char *title = gtk_window_get_title(GTK_WINDOW(l->data));

                fprintf(f, "window %s\n", title != NULL ? title : "");
                see(GTK_WIDGET(l->data), f);
            }
        if (fclose(f) == 0)
            rename(part, name);
    }
    g_list_free(all);
    g_free(part);
    return G_SOURCE_CONTINUE;
}

static void at_end(void)
{
    char file[1000];
    FILE *f;
    int k;

    snprintf(file, sizeof file, "%s.count", getenv("GTKSEE"));
    f = fopen(file, "w");
    if (f == NULL)
        return;
    for (k = 0; k < KINDS; k++)
        if (k < TAGS || made[k] > 0)
            fprintf(f, "%s %d %d\n", names[k], made[k], gone[k]);
    fclose(f);
}

/* ---- in front of GTK ---- */

gboolean gtk_init_check(int *argc, char ***argv)
{
    static gboolean (*real)(int *, char ***);

    if (getenv("GTKSEE") != NULL) {
        unsetenv("LD_PRELOAD");         /* for this program only */
        atexit(at_end);
        /* from here on, so that the signal does not end a program that shows
         * its window and is not in the main loop yet: that answers it later */
        g_unix_signal_add(SIGUSR1, write_down, NULL);
    }
    if (real == NULL)
        *(void **)&real = next("gtk_init_check");
    return real(argc, argv);
}

GtkWidget *gtk_window_new(GtkWindowType type)
{
    static GtkWidget *(*real)(GtkWindowType);
    GtkWidget *w;

    if (real == NULL)
        *(void **)&real = next("gtk_window_new");
    w = real(type);
    if (OURS)
        follow(w, WINDOW);
    return w;
}

GtkWidget *gtk_text_view_new(void)
{
    static GtkWidget *(*real)(void);
    GtkWidget *w;

    if (real == NULL)
        *(void **)&real = next("gtk_text_view_new");
    w = real();
    if (OURS) {
        follow(w, VIEW);
        follow(gtk_text_view_get_buffer(GTK_TEXT_VIEW(w)), BUFFER);
    }
    return w;
}

GtkWidget *gtk_text_view_new_with_buffer(GtkTextBuffer *b)
{
    static GtkWidget *(*real)(GtkTextBuffer *);
    GtkWidget *w;

    if (real == NULL)
        *(void **)&real = next("gtk_text_view_new_with_buffer");
    w = real(b);
    if (OURS)
        follow(w, VIEW);
    return w;
}

GtkTextBuffer *gtk_text_buffer_new(GtkTextTagTable *t)
{
    static GtkTextBuffer *(*real)(GtkTextTagTable *);
    GtkTextBuffer *b;

    if (real == NULL)
        *(void **)&real = next("gtk_text_buffer_new");
    b = real(t);
    if (OURS)
        follow(b, BUFFER);
    return b;
}

GtkTextTagTable *gtk_text_tag_table_new(void)
{
    static GtkTextTagTable *(*real)(void);
    GtkTextTagTable *t;

    if (real == NULL)
        *(void **)&real = next("gtk_text_tag_table_new");
    t = real();
    if (OURS)
        follow(t, TAGS);
    return t;
}

GtkAccelGroup *gtk_accel_group_new(void)
{
    static GtkAccelGroup *(*real)(void);
    GtkAccelGroup *g;

    if (real == NULL)
        *(void **)&real = next("gtk_accel_group_new");
    g = real();
    if (OURS)
        follow(g, KEYS);
    return g;
}

static void surface_gone(void *data)
{
    (void)data;
    gone[SURFACE]++;
}

cairo_surface_t *cairo_image_surface_create(cairo_format_t format, int width, int height)
{
    static cairo_surface_t *(*real)(cairo_format_t, int, int);
    static cairo_user_data_key_t key;
    cairo_surface_t *s;

    if (real == NULL)
        *(void **)&real = next("cairo_image_surface_create");
    s = real(format, width, height);
    if (OURS) {
        made[SURFACE]++;
        cairo_surface_set_user_data(s, &key, s, surface_gone);
    }
    return s;
}

/* A piece that is to go back with g_free. */
static void hand_out(void *p, int kind)
{
    int k;

    if (p == NULL)
        return;
    for (k = 0; k < 1000 && texts[k].p != NULL; k++)
        ;
    if (k < 1000) {
        texts[k].p = p;
        texts[k].kind = kind;
    }
    made[kind]++;
}

#define A_NAME(call, params, args)              \
    char *call params                           \
    {                                           \
        static char *(*real) params;            \
        char *p;                                \
                                                \
        if (real == NULL)                       \
            *(void **)&real = next(#call);      \
        p = real args;                          \
        if (OURS)                               \
            hand_out(p, NAME);                  \
        return p;                               \
    }
A_NAME(g_filename_display_name, (const char *name), (name))
A_NAME(g_canonicalize_filename, (const char *name, const char *to), (name, to))
A_NAME(g_path_get_dirname, (const char *name), (name))
A_NAME(gtk_file_chooser_get_filename, (GtkFileChooser *c), (c))

gchar *gtk_text_buffer_get_text(GtkTextBuffer *b, const GtkTextIter *from, const GtkTextIter *upto,
                                gboolean hidden)
{
    static gchar *(*real)(GtkTextBuffer *, const GtkTextIter *, const GtkTextIter *, gboolean);
    gchar *t;

    if (real == NULL)
        *(void **)&real = next("gtk_text_buffer_get_text");
    t = real(b, from, upto, hidden);
    if (OURS)
        hand_out(t, TEXT);
    return t;
}

#undef g_free
void g_free(gpointer p)
{
    static void (*real)(gpointer);
    int k;

    if (real == NULL)
        *(void **)&real = next("g_free");
    for (k = 0; p != NULL && made[TEXT] + made[NAME] > gone[TEXT] + gone[NAME] && k < 1000; k++)
        if (texts[k].p == p) {
            texts[k].p = NULL;
            gone[texts[k].kind]++;
            break;
        }
    real(p);
}

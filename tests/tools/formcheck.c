/*
 * formcheck.c - check that each line becomes the assembly it should
 * (chapter 10, "Translates as promised").
 *
 *   formcheck FILE.j10 LISTING
 *
 * FILE.j10 marks the expected assembly of a line with a comment that
 * starts with #= and separates instructions with ;
 *
 *     mov fromInt, toInt     #= movl fromInt(%rip), %r11d ; movl %r11d, toInt(%rip)
 *
 * The expectations are written by hand from the tables in chapter 4,
 * never copied from jp10.  LISTING is the output of "jp10 asm FILE.j10".
 * Under each source line it holds the instructions and labels that line
 * became; directives (.text, .cfi_startproc ...) are left out of the
 * comparison.  Spaces do not matter.  Exit status 1 if any line differs.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>

#define MAX_LINES 4000

static char *actual[MAX_LINES];     /* what each source line became */

/* Collapse runs of spaces to one, and trim both ends. */
static void normalize(char *s)
{
    char *in = s, *out = s;
    int space = 1;

    for (; *in != '\0'; in++) {
        if (isspace((unsigned char)*in)) {
            if (!space)
                *out++ = ' ';
            space = 1;
        } else {
            *out++ = *in;
            space = 0;
        }
    }
    if (out > s && out[-1] == ' ')
        out--;
    *out = '\0';
}

/* Add one item to the text of a line: "a ; b ; c". */
static void append(char **dst, const char *item)
{
    size_t old = *dst ? strlen(*dst) : 0;
    char *p = realloc(*dst, old + strlen(item) + 4);

    if (p == NULL)
        exit(2);
    if (old == 0)
        strcpy(p, item);
    else {
        strcpy(p + old, " ; ");
        strcat(p, item);
    }
    *dst = p;
}

/* Is this a line of the listing that starts a source line: "  12  ..." */
static int source_number(const char *s)
{
    int i, n = 0, digits = 0;

    for (i = 0; i < 4; i++) {
        if (isdigit((unsigned char)s[i])) {
            n = n * 10 + (s[i] - '0');
            digits++;
        } else if (s[i] != ' ' || digits > 0) {
            return 0;
        }
    }
    return digits > 0 && s[4] == ' ' && s[5] == ' ' ? n : 0;
}

int main(int argc, char **argv)
{
    char buf[4096];
    FILE *f;
    int current = 0, line = 0, bad = 0, checked = 0;

    if (argc != 3) {
        fprintf(stderr, "usage: formcheck FILE.j10 LISTING\n");
        return 2;
    }

    /* What jp10 made of each line. */
    f = fopen(argv[2], "r");
    if (f == NULL) {
        fprintf(stderr, "formcheck: cannot open %s\n", argv[2]);
        return 2;
    }
    while (fgets(buf, sizeof buf, f) != NULL) {
        int n = source_number(buf);

        if (n > 0) {
            current = n;
            continue;
        }
        normalize(buf);
        if (buf[0] == '\0' || current <= 0 || current >= MAX_LINES)
            continue;
        /* Keep instructions and labels; leave out directives. */
        if (buf[0] == '.' && buf[strlen(buf) - 1] != ':')
            continue;
        append(&actual[current], buf);
    }
    fclose(f);

    /* What each marked line should have become. */
    f = fopen(argv[1], "r");
    if (f == NULL) {
        fprintf(stderr, "formcheck: cannot open %s\n", argv[1]);
        return 2;
    }
    while (fgets(buf, sizeof buf, f) != NULL) {
        char *mark, *want = NULL, *item;

        line++;
        mark = strstr(buf, "#=");
        if (mark == NULL)
            continue;
        for (item = strtok(mark + 2, ";\n"); item != NULL; item = strtok(NULL, ";\n")) {
            normalize(item);
            append(&want, item);
        }
        checked++;
        if (actual[line] == NULL || strcmp(actual[line], want) != 0) {
            printf("%s:%d:\n    expected: %s\n    got:      %s\n", argv[1], line, want,
                   actual[line] ? actual[line] : "(nothing)");
            bad = 1;
        }
        free(want);
    }
    fclose(f);

    if (checked == 0) {
        printf("%s: no lines marked with #=\n", argv[1]);
        return 1;
    }
    if (!bad)
        printf("%d marked lines agree\n", checked);
    return bad;
}

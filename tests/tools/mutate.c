/*
 * mutate.c - make a broken copy of jp10 for the tests (chapter 10).
 *
 *   mutate MUTATION DIR
 *
 * MUTATION is a file in tests/mutants that describes one deliberate
 * mistake:
 *
 *     # what the broken copy does wrong
 *     file regcheck.c
 *     old
 *     ...the exact lines to replace...
 *     new
 *     ...the lines to put in their place...
 *     end
 *
 * DIR holds a copy of src/.  The old text must appear exactly once in
 * DIR/file; otherwise the mutation no longer fits the source and mutate
 * says so and fails, so that a stale mutation cannot pass unnoticed.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static char *read_file(const char *path)
{
    FILE *f = fopen(path, "rb");
    char *text;
    long size;

    if (f == NULL)
        return NULL;
    fseek(f, 0, SEEK_END);
    size = ftell(f);
    fseek(f, 0, SEEK_SET);
    text = malloc((size_t)size + 1);
    if (text == NULL || fread(text, 1, (size_t)size, f) != (size_t)size) {
        fclose(f);
        return NULL;
    }
    text[size] = '\0';
    fclose(f);
    return text;
}

/* Append a line to a growing text. */
static void append(char **text, size_t *len, const char *line)
{
    size_t n = strlen(line);

    *text = realloc(*text, *len + n + 1);
    if (*text == NULL)
        exit(2);
    memcpy(*text + *len, line, n + 1);
    *len += n;
}

int main(int argc, char **argv)
{
    FILE *m;
    char line[4096], file[4096] = "", path[8192];
    char *old = NULL, *new_text = NULL, *src, *at, *out;
    size_t old_len = 0, new_len = 0;
    int part = 0;       /* 0 before old, 1 in old, 2 in new, 3 after end */

    if (argc != 3) {
        fprintf(stderr, "usage: mutate MUTATION DIR\n");
        return 2;
    }
    m = fopen(argv[1], "r");
    if (m == NULL) {
        fprintf(stderr, "mutate: cannot open %s\n", argv[1]);
        return 2;
    }
    old = calloc(1, 1);
    new_text = calloc(1, 1);
    while (fgets(line, sizeof line, m) != NULL) {
        if (part == 0) {
            if (strncmp(line, "file ", 5) == 0) {
                snprintf(file, sizeof file, "%s", line + 5);
                file[strcspn(file, "\n")] = '\0';
            } else if (strcmp(line, "old\n") == 0) {
                part = 1;
            }
        } else if (part == 1) {
            if (strcmp(line, "new\n") == 0)
                part = 2;
            else
                append(&old, &old_len, line);
        } else if (part == 2) {
            if (strcmp(line, "end\n") == 0)
                part = 3;
            else
                append(&new_text, &new_len, line);
        }
    }
    fclose(m);
    if (part != 3 || file[0] == '\0' || old_len == 0) {
        fprintf(stderr, "mutate: %s is not a mutation: it needs file, old, new and end\n",
                argv[1]);
        return 2;
    }

    snprintf(path, sizeof path, "%s/%s", argv[2], file);
    src = read_file(path);
    if (src == NULL) {
        fprintf(stderr, "mutate: cannot read %s\n", path);
        return 2;
    }
    at = strstr(src, old);
    if (at == NULL || strstr(at + 1, old) != NULL) {
        fprintf(stderr, "mutate: the old text of %s is %s in %s: update the mutation\n",
                argv[1], at == NULL ? "not" : "more than once", file);
        return 1;
    }

    out = malloc(strlen(src) - old_len + new_len + 1);
    if (out == NULL)
        return 2;
    memcpy(out, src, (size_t)(at - src));
    memcpy(out + (at - src), new_text, new_len);
    strcpy(out + (at - src) + new_len, at + old_len);

    m = fopen(path, "wb");
    if (m == NULL || fputs(out, m) == EOF) {
        fprintf(stderr, "mutate: cannot write %s\n", path);
        return 2;
    }
    fclose(m);
    return 0;
}

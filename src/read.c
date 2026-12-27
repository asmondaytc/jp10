/*
 * read.c - step 1: split the source text into tokens.
 *
 * A token is a word, a number, a string, a punctuation sign or the end
 * of a line.  Numbers are decimal (100) or hex (0xFF); a character
 * constant such as 'a' is read as the number of that character.  Each
 * one keeps its line number, so later steps can report errors at the
 * right line.  Comments (# to the end of the line) are dropped here.
 *
 * The lines of an asm block are kept whole, as raw tokens: from the line
 * after "asm ... {" to the line holding only "}".  Their comments are
 * removed, except a # inside "..." or straight after a ', which GAS
 * reads as a character.
 */
#include <ctype.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "jp10.h"

/* ------------------------------------------------------------------ */
/* Loading the file                                                   */
/* ------------------------------------------------------------------ */

/*
 * The text that "--text" gives instead of the file (stage 6): the
 * editor sends text that is not saved yet on standard input.  NULL for
 * none.
 */
static const char *text_for = NULL;

void source_use_stdin(const char *path)
{
    text_for = path;
}

/* The text "jp10 regs --probes" gives instead of the file: a copy of it
 * with one line put in, checked without writing it anywhere.  NULL for
 * none. */
static const char *given_path = NULL, *given_text = NULL;

void source_use_text(const char *path, const char *text)
{
    given_path = path;
    given_text = text;
}

/* Linux opens a folder for reading as it does a file, and only the first
 * read fails.  Stop if path is one; anything else is left to the caller. */
void refuse_folder(const char *path)
{
    FILE *f = fopen(path, "rb");
    int folder;

    if (f == NULL)
        return;
    errno = 0;
    folder = fgetc(f) == EOF && ferror(f) && errno == EISDIR;
    fclose(f);
    if (folder)
        error_plain("%s is a folder, not a file\n"
                    "Name the .j10 file to use, such as %s%sNAME.j10.", path, path,
                    path[strlen(path) - 1] == '/' ? "" : "/");
}

Source *source_load(const char *path)
{
    FILE *f;
    Source *src;
    char *text = NULL;
    size_t size = 0, cap = 0, n;
    char chunk[4096];
    char *p, *start;
    int from_stdin = text_for != NULL && strcmp(text_for, path) == 0;

    int given = given_path != NULL && strcmp(given_path, path) == 0;

    if (!given && !from_stdin)
        refuse_folder(path);
    f = given ? NULL : from_stdin ? stdin : fopen(path, "rb");
    if (f == NULL && !given)
        error_plain("cannot open %s\nCheck the file name and that you can read it.",
                    path);
    if (given) {
        size = strlen(given_text);
        cap = size + 1;
        text = xmalloc(cap);
        memcpy(text, given_text, size);
    }

    /* Read the whole file, however long it is. */
    while (!given && (n = fread(chunk, 1, sizeof chunk, f)) > 0) {
        if (size + n + 1 > cap) {
            cap = (size + n + 1) * 2;
            text = xrealloc(text, cap);
        }
        memcpy(text + size, chunk, n);
        size += n;
    }
    if (!from_stdin && !given)
        fclose(f);
    if (text == NULL)
        text = xmalloc(1);
    text[size] = '\0';

    src = xmalloc(sizeof *src);
    src->path = path;
    src->text = text;
    src->size = size;
    src->nlines = 0;
    src->lines = NULL;

    /* Keep a copy of every line, for the listing made by "jp10 asm". */
    start = text;
    for (p = text; ; p++) {
        if (*p == '\n' || (p == text + size && p > start)) {
            src->lines = xrealloc(src->lines, (src->nlines + 1) * sizeof *src->lines);
            src->lines[src->nlines++] = xstrndup(start, (size_t)(p - start));
            start = p + 1;
        }
        if (p >= text + size)
            break;
    }
    return src;
}

/* ------------------------------------------------------------------ */
/* Making tokens                                                      */
/* ------------------------------------------------------------------ */

/* The punctuation characters the language uses, in this stage or later. */
static const char punctuation[] = "(){}[],:=.*-+/<>!&|";

static int is_word_start(int c)
{
    return isalpha(c) || c == '_';
}

static int is_word_char(int c)
{
    return isalnum(c) || c == '_';
}

static void add_token(TokenList *list, Token t)
{
    list->tok = grow_one(list->tok, (size_t)list->count, sizeof *list->tok);
    list->tok[list->count++] = t;
}

static Token new_token(TokenKind kind, int line)
{
    Token t;

    memset(&t, 0, sizeof t);
    t.kind = kind;
    t.line = line;
    return t;
}

/*
 * Read a string starting at the opening quote *p.  Works out the escapes,
 * moves p past the closing quote, and returns the token.
 */
static Token read_string(const char *path, const char **pp, int line)
{
    const char *p = *pp + 1;      /* skip the opening quote */
    Token t = new_token(T_STRING, line);
    char *bytes = xmalloc(strcspn(p, "\n") + 1);    /* a string ends on its line */
    int len = 0;

    for (;;) {
        unsigned char c = (unsigned char)*p;

        if (c == '"')
            break;
        if (c == '\n' || c == '\0')
            error_at(path, line, "this string has no closing \"\n"
                     "Add a \" at the end of the string, on the same line.\n"
                     "To put a line break inside a string, write \\n.");
        if (c == '\\') {
            char e = p[1];

            switch (e) {
            case 'n':  bytes[len++] = '\n'; break;
            case 't':  bytes[len++] = '\t'; break;
            case 'r':  bytes[len++] = '\r'; break;
            case '0':  bytes[len++] = '\0'; break;
            case '\\': bytes[len++] = '\\'; break;
            case '"':  bytes[len++] = '"';  break;
            case '\'': bytes[len++] = '\''; break;
            default:
                if (e == '\n' || e == '\0')
                    error_at(path, line, "this string has no closing \"\n"
                             "Add a \" at the end of the string, on the same line.\n"
                             "To put a line break inside a string, write \\n.");
                error_at(path, line, "\\%c is not an escape JP10 knows\n"
                         "Use one of \\n \\t \\r \\0 \\\\ \\\" \\'.  "
                         "To write a backslash itself, use \\\\.", e);
            }
            p += 2;
            continue;
        }
        bytes[len++] = (char)c;
        p++;
    }

    t.bytes = bytes;
    t.len = len;
    t.text = "a string";
    *pp = p + 1;                  /* skip the closing quote */
    return t;
}

static int hex_digit(int c)
{
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

/*
 * Read a number starting at *pp: decimal such as 100, or hex such as
 * 0xFF.  Move pp past it.
 */
static Token read_number(const char *path, const char **pp, int line)
{
    const char *start = *pp, *p = *pp;
    Token t = new_token(T_NUMBER, line);
    unsigned long long value = 0;
    int too_big = 0;

    if (p[0] == '0' && (p[1] == 'x' || p[1] == 'X')) {
        p += 2;
        if (hex_digit((unsigned char)*p) < 0 && !is_word_char((unsigned char)*p))
            error_at(path, line, "%.*s must be followed by hex digits\n"
                     "Write a hex number such as 0xFF.", (int)(p - start), start);
        while (hex_digit((unsigned char)*p) >= 0) {
            if (value > 0x0FFFFFFFFFFFFFFFULL)
                too_big = 1;
            value = value * 16 + (unsigned long long)hex_digit((unsigned char)*p);
            p++;
        }
    } else {
        while (isdigit((unsigned char)*p)) {
            int d = *p - '0';

            /* Would value * 10 + d go past the largest 64-bit number? */
            if (value > (18446744073709551615ULL - (unsigned long long)d) / 10)
                too_big = 1;
            value = value * 10 + (unsigned long long)d;
            p++;
        }
        /* A decimal (stage 8): digits, a point, digits, and an exponent
         * if wanted: 1.5, 2.0e-9.  The translator rounds it once it knows
         * the type it goes into. */
        if (*p == '.' && isdigit((unsigned char)p[1])) {
            p++;
            while (isdigit((unsigned char)*p))
                p++;
            if ((*p == 'e' || *p == 'E')
                && (isdigit((unsigned char)p[1])
                    || ((p[1] == '-' || p[1] == '+') && isdigit((unsigned char)p[2])))) {
                p += 2;
                while (isdigit((unsigned char)*p))
                    p++;
            }
            if (is_word_char((unsigned char)*p) || *p == '.') {
                while (is_word_char((unsigned char)*p) || *p == '.')
                    p++;
                error_at(path, line, "%.*s is not a decimal\n"
                         "Write a decimal as digits, a point and digits, with an exponent "
                         "if you want one: 1.5, 2.0e-9.", (int)(p - start), start);
            }
            if (p - start > DECIMAL_MOST)
                error_at(path, line, "this decimal has %d characters, and the limit is %d\n"
                         "Write it with fewer digits: 17 significant digits are enough for any f64.",
                         (int)(p - start), DECIMAL_MOST);
            t.kind = T_DECIMAL;
            t.text = xstrndup(start, (size_t)(p - start));
            *pp = p;
            return t;
        }
        if (*p == '.' && !isdigit((unsigned char)p[1]) && !is_word_char((unsigned char)p[1]))
            error_at(path, line, "%.*s. needs a digit after the point\n"
                     "Write it as %.*s.0", (int)(p - start), start, (int)(p - start), start);
        if ((*p == 'e' || *p == 'E') && (isdigit((unsigned char)p[1]) || p[1] == '-'))
            error_at(path, line, "a decimal needs a point before its exponent\n"
                     "Write it as %.*s.0e...", (int)(p - start), start);
    }

    if (is_word_char((unsigned char)*p)) {
        while (is_word_char((unsigned char)*p))
            p++;
        if (start[0] == '0' && (start[1] == 'b' || start[1] == 'B'))
            error_at(path, line, "%.*s: JP10 has no binary numbers\n"
                     "Write the number in decimal, or in hex such as 0xFF.",
                     (int)(p - start), start);
        error_at(path, line, "%.*s is not a number or a name\n"
                 "A name must start with a letter or _.  A number holds only digits, "
                 "or 0x and hex digits.", (int)(p - start), start);
    }

    if (too_big)
        error_at(path, line, "%.*s is too large for any type\n"
                 "The largest number JP10 holds is 18446744073709551615 "
                 "(0xFFFFFFFFFFFFFFFF), in a u64.",
                 (int)(p - start), start);

    t.text = xstrndup(start, (size_t)(p - start));
    t.value = value;
    *pp = p;
    return t;
}

/*
 * Read a character constant such as 'a' or '\n' starting at the opening
 * quote.  It becomes a number token whose value is the character's code.
 */
static Token read_char(const char *path, const char **pp, int line)
{
    const char *start = *pp, *p = *pp + 1;
    Token t = new_token(T_NUMBER, line);
    static const char hint[] =
        "A character constant holds one plain ASCII character, such as 'a', "
        "or one of the escapes \\n \\t \\r \\0 \\\\ \\\" \\'.";
    unsigned char c = (unsigned char)*p;

    if (c == '\'')
        error_at(path, line, "'' is an empty character constant\n%s", hint);
    if (c == '\n' || c == '\0')
        error_at(path, line, "this character constant has no closing '\n%s", hint);

    if (c == '\\') {
        switch (p[1]) {
        case 'n':  t.value = '\n'; break;
        case 't':  t.value = '\t'; break;
        case 'r':  t.value = '\r'; break;
        case '0':  t.value = 0;    break;
        case '\\': t.value = '\\'; break;
        case '"':  t.value = '"';  break;
        case '\'': t.value = '\''; break;
        default:
            if (p[1] == '\n' || p[1] == '\0')
                error_at(path, line, "this character constant has no closing '\n%s", hint);
            error_at(path, line, "\\%c is not an escape JP10 knows\n"
                     "Use one of \\n \\t \\r \\0 \\\\ \\\" \\'.  "
                     "To write a backslash itself, use '\\\\'.", p[1]);
        }
        p += 2;
    } else if (c >= 128) {
        error_at(path, line, "a character constant holds only plain ASCII\n%s", hint);
    } else {
        t.value = c;
        p++;
    }

    if (*p != '\'') {
        const char *end = p;

        while (*end != '\'' && *end != '\n' && *end != '\0')
            end++;
        if (*end != '\'')
            error_at(path, line, "this character constant has no closing '\n%s", hint);
        error_at(path, line, "%.*s holds more than one character\n%s",
                 (int)(end + 1 - start), start, hint);
    }
    p++;

    t.text = xstrndup(start, (size_t)(p - start));
    *pp = p;
    return t;
}

/*
 * One line of an asm block, without its comment: everything from # to the
 * end of the line goes, except a # inside a "..." string or straight after
 * a ', as in GAS's character constant $'#.  Trailing spaces go too.
 */
static char *raw_line(const char *start, const char *end)
{
    char *out = xstrndup(start, (size_t)(end - start));
    char *q = out;
    int in_string = 0;
    size_t n;

    for (; *q != '\0'; q++) {
        if (in_string) {
            if (*q == '\\' && q[1] != '\0')
                q++;
            else if (*q == '"')
                in_string = 0;
        } else if (*q == '"') {
            in_string = 1;
        } else if (*q == '\'') {
            /* A character constant: the next character is the character. */
            if (q[1] == '\\' && q[2] != '\0')
                q += 2;
            else if (q[1] != '\0')
                q++;
        } else if (*q == '#') {
            *q = '\0';
            break;
        }
    }
    n = strlen(out);
    while (n > 0 && (out[n - 1] == ' ' || out[n - 1] == '\t' || out[n - 1] == '\r'))
        out[--n] = '\0';
    return out;
}

TokenList read_tokens(const Source *src)
{
    TokenList list;
    const char *p = src->text;
    int line = 1;

    list.path = src->path;
    list.tok = NULL;
    list.count = 0;

    int line_start = 1;         /* no token yet on this line */
    int asm_line = 0;           /* this line starts with asm */

    for (;;) {
        unsigned char c = (unsigned char)*p;

        /*
         * After a line that starts with asm and ends with {, the lines up
         * to one holding only } are raw GAS, not JP10.
         */
        if (c == '\n' && asm_line && list.count > 0
            && list.tok[list.count - 1].kind == T_PUNCT
            && strcmp(list.tok[list.count - 1].text, "{") == 0) {
            add_token(&list, new_token(T_NEWLINE, line));
            line++;
            p++;
            for (;;) {
                const char *end = p, *q;
                Token t;

                while (*end != '\n' && *end != '\0')
                    end++;
                for (q = p; q < end && (*q == ' ' || *q == '\t' || *q == '\r'); q++)
                    ;
                if (q < end && *q == '}') {
                    const char *after = q + 1;

                    while (after < end && (*after == ' ' || *after == '\t' || *after == '\r'))
                        after++;
                    if (after == end || *after == '#')
                        break;      /* the closing }: back to JP10 */
                }
                if (*end == '\0' && end == p)
                    break;          /* the end of the file */
                t = new_token(T_RAW, line);
                t.text = raw_line(p, end);
                if (t.text[0] != '\0' && strspn(t.text, " \t") != strlen(t.text)) {
                    add_token(&list, t);
                    add_token(&list, new_token(T_NEWLINE, line));
                }
                if (*end == '\0')
                    { p = end; break; }
                p = end + 1;
                line++;
            }
            asm_line = 0;
            line_start = 1;
            continue;
        }
        if (c == '\n') {
            line_start = 1;
            asm_line = 0;
        } else if (c != ' ' && c != '\t' && c != '\r' && c != '#' && line_start) {
            line_start = 0;
            asm_line = strncmp(p, "asm", 3) == 0 && !is_word_char((unsigned char)p[3]);
        }

        if (c == '\0' && p == src->text + src->size) {
            add_token(&list, new_token(T_NEWLINE, line));
            add_token(&list, new_token(T_EOF, line));
            break;
        }

        if (c == '\n') {
            add_token(&list, new_token(T_NEWLINE, line));
            line++;
            p++;
        } else if (c == ' ' || c == '\t' || c == '\r') {
            p++;
        } else if (c == '#') {
            /* A comment runs to the end of the line. */
            while (*p != '\n' && *p != '\0')
                p++;
        } else if (is_word_start(c)) {
            const char *start = p;
            Token t = new_token(T_WORD, line);

            while (is_word_char((unsigned char)*p))
                p++;
            t.text = xstrndup(start, (size_t)(p - start));
            t.at = (size_t)(start - src->text);
            add_token(&list, t);
        } else if (isdigit(c)) {
            add_token(&list, read_number(src->path, &p, line));
        } else if (c == '"') {
            add_token(&list, read_string(src->path, &p, line));
        } else if (c == '\'') {
            add_token(&list, read_char(src->path, &p, line));
        } else if ((c == '&' && p[1] == '&') || (c == '|' && p[1] == '|')
                   || ((c == '!' || c == '<' || c == '>') && p[1] == '=')
                   || (c == '-' && p[1] == '>')) {
            /* The two-character signs of if, && || != <= >=, and the -> of
             * division */
            Token t = new_token(T_PUNCT, line);

            t.text = xstrndup(p, 2);
            add_token(&list, t);
            p += 2;
        } else if (c != '\0' && strchr(punctuation, c) != NULL) {
            /* (strchr would also find the zero that ends the list) */
            Token t = new_token(T_PUNCT, line);

            t.text = xstrndup(p, 1);
            add_token(&list, t);
            p++;
        } else if (c > 32 && c < 127) {
            error_at(src->path, line, "the character %c has no meaning here\n"
                     "Remove it.  Comments start with #.", c);
        } else {
            error_at(src->path, line, "a byte 0x%02X that is not plain text was found outside a string\n"
                     "Remove it.  Letters outside plain ASCII may only appear inside \"...\" or a # comment.",
                     c);
        }
    }
    return list;
}

/*
 * dump.c - print the words read.c produces, one per line.
 *
 * read.c keeps the words for the next step and never prints them.
 * This file is the only new C here.  read.c, common.c and jp10.h are
 * copies, left as they are in src/.
 *
 * One word a line, so a JP10 reader can be compared byte for byte:
 *
 *     LINE word TEXT
 *     LINE number TEXT VALUE
 *     LINE decimal TEXT
 *     LINE string LEN HEX
 *     LINE punct TEXT
 *     LINE raw TEXT
 *     LINE newline
 *     LINE eof
 *
 * VALUE is the number in decimal.  HEX is the string's bytes after
 * escapes, two lowercase digits each, and is left off when LEN is 0.
 * A broken file makes read.c stop before any of this is printed.
 */
#include <stdio.h>
#include <stdlib.h>

#include "jp10.h"

static void usage(void)
{
    fputs("jp10: error: read needs one file\n"
          "    Write it as: read FILE\n", stderr);
    exit(1);
}

static void put_hex(const char *bytes, int len)
{
    static const char hex[] = "0123456789abcdef";
    int i;

    for (i = 0; i < len; i++) {
        unsigned char c = (unsigned char)bytes[i];

        putchar(hex[c >> 4]);
        putchar(hex[c & 15]);
    }
}

static const char *kind_name(TokenKind kind)
{
    if (kind == T_WORD) return "word";
    if (kind == T_NUMBER) return "number";
    if (kind == T_DECIMAL) return "decimal";
    if (kind == T_STRING) return "string";
    if (kind == T_PUNCT) return "punct";
    if (kind == T_NEWLINE) return "newline";
    if (kind == T_RAW) return "raw";
    if (kind == T_EOF) return "eof";
    return "?";
}

int main(int argc, char **argv)
{
    Source *src;
    TokenList list;
    int i;

    if (argc != 2)
        usage();
    src = source_load(argv[1]);
    list = read_tokens(src);
    for (i = 0; i < list.count; i++) {
        Token *t = &list.tok[i];

        printf("%d %s", t->line, kind_name(t->kind));
        if (t->kind == T_WORD || t->kind == T_PUNCT
            || t->kind == T_DECIMAL || t->kind == T_RAW) {
            printf(" %s", t->text);
        } else if (t->kind == T_NUMBER) {
            printf(" %s %llu", t->text, t->value);
        } else if (t->kind == T_STRING) {
            printf(" %d", t->len);
            if (t->len > 0) {
                putchar(' ');
                put_hex(t->bytes, t->len);
            }
        }
        putchar('\n');
    }
    return 0;
}

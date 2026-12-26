/*
 * words.c - count words the way tests/wc.j10 does, for the comparison
 * of wc in section 12 (chapter 13).  It shares no code with jp10.
 *
 *   words [FILE]        (standard input without FILE)
 *
 * A word is a run of bytes that are not a space or one of 9 to 13 (tab,
 * newline, vertical tab, form feed, carriage return): every such run,
 * whatever bytes it holds.  The system's wc is not used for words, as
 * older versions of GNU wc do not count a word with no printable ASCII
 * byte in it (the bytes of UTF-8 text, for example), and newer ones do.
 * Lines and bytes are still compared with wc.
 */
#include <stdio.h>

int main(int argc, char **argv)
{
    FILE *f = argc > 1 ? fopen(argv[1], "rb") : stdin;
    long long words = 0;
    int c, inside = 0;

    if (f == NULL) {
        fprintf(stderr, "words: cannot open %s\n", argv[1]);
        return 1;
    }
    while ((c = getc(f)) != EOF) {
        if (c == ' ' || (c >= 9 && c <= 13)) {
            inside = 0;
        } else if (!inside) {
            inside = 1;
            words++;
        }
    }
    printf("%lld\n", words);
    return 0;
}

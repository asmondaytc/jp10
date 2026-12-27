/*
 * errwords.c - what error_text of lib/files.j10 has to say, from C's strerror.
 *
 *   errwords        a line for each number from 1 to 134: the number and the words
 *
 * C has no words for 41 and 58 and says the number: there, and past the last one
 * (133), error_text says "Unknown error".
 */
#include <stdio.h>
#include <string.h>

int main(void)
{
    int n;

    for (n = 1; n <= 134; n++) {
        const char *words = strerror(n);

        if (n == 134 || strncmp(words, "Unknown error", 13) == 0)
            words = "Unknown error";
        printf("%d %s\n", n, words);
    }
    return ferror(stdout) || fclose(stdout) != 0;
}

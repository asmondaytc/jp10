/*
 * errwords.c - what error_text of lib/files.j10 has to say, from C's strerror.
 *
 *   errwords        a line for each number from 1 to 135: the number and the words
 *
 * C has no words for 41 and 58 and says the number: there, and past the last one
 * (134), error_text says "Unknown error".  An older C library has no words for
 * 134 either, which newer ones have: they are here.
 */
#include <stdio.h>
#include <string.h>

int main(void)
{
    int n;

    for (n = 1; n <= 135; n++) {
        const char *words = strerror(n);

        if (n == 134)
            words = "Inappropriate file type or format";
        else if (n == 135 || strncmp(words, "Unknown error", 13) == 0)
            words = "Unknown error";
        printf("%d %s\n", n, words);
    }
    return ferror(stdout) || fclose(stdout) != 0;
}

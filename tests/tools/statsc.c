/*
 * statsc.c - tests/stats.j10 written in C, for the tests to compare with
 * (stage 8).  It shares no code with jp10.
 *
 *   statsc [FILE]
 *
 * The same rules: one number a line, as chapter 5 says str_to_f64 reads
 * it, read here with strtod; empty lines skipped; a line that is not a
 * number, too large for an f64, or longer than LONGEST bytes reported on
 * standard error with its line number, and the exit status then 1.  The
 * average and spread are updated as stats.j10 does (Welford's way), in
 * the same order, so the answers agree to the bit.  The standard deviation
 * divides by n - 1.
 */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define LONGEST 255

static long count, bad, lineno = 1;
static double mean, spread, least, most;

/* The grammar of str_to_f64: -? digits (. digits)? ([eE] [+-]? digits)?,
 * or inf, -inf, nan. */
static int grammar(const char *s)
{
    const char *p = s;

    if (strcmp(s, "inf") == 0 || strcmp(s, "-inf") == 0 || strcmp(s, "nan") == 0)
        return 1;
    if (*p == '-')
        p++;
    if (*p < '0' || *p > '9')
        return 0;
    while (*p >= '0' && *p <= '9')
        p++;
    if (*p == '.') {
        p++;
        if (*p < '0' || *p > '9')
            return 0;
        while (*p >= '0' && *p <= '9')
            p++;
    }
    if (*p == 'e' || *p == 'E') {
        p++;
        if (*p == '+' || *p == '-')
            p++;
        if (*p < '0' || *p > '9')
            return 0;
        while (*p >= '0' && *p <= '9')
            p++;
    }
    return *p == '\0';
}

static void add_value(double x)
{
    double d, d2, n;

    count++;
    if (count == 1) {
        least = x;
        most = x;
    }
    if (x < least)
        least = x;
    if (most < x)
        most = x;
    n = (double)count;
    d = x - mean;
    d2 = d / n;
    mean = mean + d2;
    d2 = x - mean;
    d2 = d2 * d;
    spread = spread + d2;
}

static void take_line(const char *word, int toolong)
{
    double v;

    if (toolong) {
        fprintf(stderr, "stats: line %ld is too long\n", lineno);
        bad++;
        return;
    }
    if (word[0] == '\0')
        return;
    if (!grammar(word)) {
        fprintf(stderr, "stats: line %ld is not a number\n", lineno);
        bad++;
        return;
    }
    v = strtod(word, NULL);
    if (isinf(v) && strcmp(word, "inf") != 0 && strcmp(word, "-inf") != 0) {
        fprintf(stderr, "stats: line %ld is too large for an f64\n", lineno);
        bad++;
        return;
    }
    if (v != v) {
        fprintf(stderr, "stats: line %ld is not a number\n", lineno);
        bad++;
        return;
    }
    add_value(v);
}

/* places(x, 4): printf's, but not a number has no sign */
static void put4(const char *label, double x)
{
    if (x != x)
        printf("%snan\n", label);
    else
        printf("%s%.4f\n", label, x);
}

int main(int argc, char **argv)
{
    FILE *in = stdin;
    char word[LONGEST + 1];
    int c, used = 0, toolong = 0;

    if (argc >= 2 && (in = fopen(argv[1], "rb")) == NULL) {
        fprintf(stderr, "stats: cannot open %s\n", argv[1]);
        return 1;
    }
    while ((c = getc(in)) != EOF) {
        if (c == '\n') {
            word[used] = '\0';
            take_line(word, toolong);
            used = 0;
            toolong = 0;
            lineno++;
        } else if (used < LONGEST) {
            word[used++] = (char)c;
        } else {
            toolong = 1;
        }
    }
    word[used] = '\0';
    take_line(word, toolong);
    printf("count    %ld\n", count);
    if (count == 0)
        return bad != 0;
    put4("smallest ", least);
    put4("largest  ", most);
    put4("average  ", mean);
    if (count < 2) {
        printf("std dev  needs two numbers\n");
    } else {
        double sd = spread / (double)(count - 1), root;

        __asm__("sqrtsd %1, %0" : "=x"(root) : "x"(sd));   /* the processor's, as stats does */
        put4("std dev  ", root);
    }
    return bad != 0;
}

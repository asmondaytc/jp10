/*
 * stragree.c - check the strings library against a model in C (chapter
 * 5).  It shares no code with jp10.
 *
 *   stragree DIR COUNT
 *
 * writes DIR/strN.j10 and DIR/strN.cases for N = 1 ... COUNT, and prints
 * how many cases it wrote.  Each program calls str_length, str_compare,
 * str_copy, str_find, str_to_i64 and str_to_u64 on random and edge texts:
 * empty ones, bytes above 127, numbers at and past the limits, signs,
 * spaces and other junk.  str_copy writes into the middle of a zone of
 * guard bytes, with sizes from -2 up to past the text, and every byte of
 * the zone is compared with the model afterwards.  str_to_i64 and
 * str_to_u64 write to a number that starts as a sentinel, which must stay
 * when they fail.  A program exits with 0, or the number of the first
 * case that disagrees; line N of strN.cases says what case N was.
 *
 * Stage 8 adds str_to_f64, against strtod bit for bit: the shortest text
 * of random and edge values, as plain print writes it (so what print
 * writes reads back as the same number), numbers with many digits, the
 * exact halfway points between two neighbouring f64s and just either side,
 * long exponents, and texts it must refuse.
 */
#include <inttypes.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint64_t seed = 0x1234ABCD9876ULL;

static unsigned rnd(unsigned n)
{
    seed ^= seed >> 12;
    seed ^= seed << 25;
    seed ^= seed >> 27;
    return (unsigned)((seed * 2685821657736338717ULL) >> 33) % n;
}

static FILE *f, *cases;
static int ncases, total;

#define ZONE 64
#define AT 16           /* where str_copy writes, inside the zone */
#define GUARD 0x5A

/* A random text: printable bytes, and now and then bytes above 127.  No
 * quote, backslash or zero, which a string cannot hold as they are. */
static void random_text(char *s, int max)
{
    int n = (int)rnd((unsigned)max + 1), i;

    for (i = 0; i < n; i++) {
        int c;

        do {
            c = rnd(6) == 0 ? 128 + (int)rnd(127) : 32 + (int)rnd(95);
        } while (c == '"' || c == '\\');
        s[i] = (char)c;
    }
    s[n] = '\0';
}

/* A number-like text: digits, signs, limits, and junk. */
static void number_text(char *s)
{
    static const char *const edges[] = {
        "0", "-0", "1", "-1", "9223372036854775807", "9223372036854775808",
        "-9223372036854775808", "-9223372036854775809", "18446744073709551615",
        "18446744073709551616", "99999999999999999999", "", "-", "+5", " 5", "5 ",
        "12a", "0x10", "007", "-007", "4294967296"
    };

    if (rnd(2)) {
        strcpy(s, edges[rnd(sizeof edges / sizeof edges[0])]);
    } else {
        int n = 1 + (int)rnd(20), i = 0;

        if (rnd(3) == 0)
            s[i++] = '-';
        while (n-- > 0)
            s[i++] = (char)('0' + rnd(10));
        s[i] = '\0';
    }
}

/* The model of str_to_i64 and str_to_u64: 0 worked, -1 not a number,
 * -2 too big. */
static int to_number(const char *s, int is_signed, uint64_t *out)
{
    uint64_t limit = is_signed ? INT64_MAX : UINT64_MAX, v = 0;
    int neg = 0, i = 0;

    if (is_signed && s[0] == '-') {
        neg = 1;
        limit = (uint64_t)INT64_MAX + 1;
        i = 1;
    }
    if (s[i] == '\0')
        return -1;
    for (; s[i] != '\0'; i++) {
        unsigned d = (unsigned char)s[i] - '0';

        if (d > 9)
            return -1;
        if (v > limit / 10 || (v == limit / 10 && d > limit % 10))
            return -2;
        v = v * 10 + d;
    }
    *out = neg ? 0 - v : v;
    return 0;
}

static void write_string(const char *s)
{
    fputc('"', f);
    fputs(s, f);
    fputc('"', f);
}

static void check_result(const char *what, long long want)
{
    fprintf(f, "    cmp %lld, r\n    je { call exit(%d) }\n", want, ++ncases);
    fprintf(cases, "%s should give %lld\n", what, want);
}

static void one_case(void)
{
    char a[64], b[64], what[200];
    int k = (int)rnd(6);

    switch (k) {
    case 0:
        random_text(a, 40);
        fprintf(f, "    mov str_length(");
        write_string(a);
        fprintf(f, "), r\n");
        snprintf(what, sizeof what, "str_length of %d bytes", (int)strlen(a));
        check_result(what, (long long)strlen(a));
        break;
    case 1: {
        int c;

        random_text(a, 20);
        if (rnd(2)) {
            strcpy(b, a);
            if (rnd(2) && strlen(b) > 0)
                b[rnd((unsigned)strlen(b))] = (char)(32 + rnd(95));
            if (strchr(b, '"') || strchr(b, '\\'))
                strcpy(b, a);
        } else {
            random_text(b, 20);
        }
        c = strcmp(a, b);   /* C compares unsigned bytes */
        fprintf(f, "    mov str_compare(");
        write_string(a);
        fprintf(f, ", ");
        write_string(b);
        fprintf(f, "), r32\n    mov r32, r\n");
        snprintf(what, sizeof what, "str_compare(\"%s\", \"%s\")", a, b);
        check_result(what, c < 0 ? -1 : c > 0 ? 1 : 0);
        break;
    }
    case 2: {
        unsigned char zone[ZONE];
        int size = (int)rnd(50) - 2, len, i, copied;

        random_text(a, 40);
        len = (int)strlen(a);
        memset(zone, GUARD, sizeof zone);
        if (size <= 0) {
            copied = -1;
        } else if (len <= size - 1) {
            memcpy(zone + AT, a, (size_t)len + 1);
            copied = len;
        } else {
            memcpy(zone + AT, a, (size_t)size - 1);
            zone[AT + size - 1] = 0;
            copied = -1;
        }
        if (AT + (size > 0 ? size : 0) > ZONE)
            return;     /* the model's zone is too small for this size */
        fprintf(f, "    call fill_zone()\n    lea zone[%d], at\n    mov str_copy(", AT);
        write_string(a);
        fprintf(f, ", at, %d), r\n", size);
        snprintf(what, sizeof what, "str_copy of %d bytes, size %d", len, size);
        check_result(what, copied);
        /* Every byte of the zone, as one case: a program exits with an
         * 8-bit status, so it keeps below 256 cases. */
        ++ncases;
        for (i = 0; i < ZONE; i++)
            fprintf(f, "    cmp %d, zone[%d]\n    je { call exit(%d) }\n", zone[i], i, ncases);
        fprintf(cases, "%s: a byte of the zone differs from the model\n", what);
        break;
    }
    case 3: {
        int c, at;
        const char *p;

        random_text(a, 30);
        if (rnd(3) == 0 || a[0] == '\0')
            c = rnd(4) == 0 ? 0 : 32 + (int)rnd(95);
        else
            c = (unsigned char)a[rnd((unsigned)strlen(a))];
        p = strchr(a, c);
        at = p == NULL ? -1 : (int)(p - a);
        fprintf(f, "    mov str_find(");
        write_string(a);
        fprintf(f, ", %d), r\n", c);
        snprintf(what, sizeof what, "str_find of %d in \"%s\"", c, a);
        check_result(what, at);
        break;
    }
    default: {
        int is_signed = k == 4, status;
        uint64_t value = 0x5151515151515151ULL;

        number_text(a);
        status = to_number(a, is_signed, &value);
        fprintf(f, "    mov 5859553999884210513, num\n    lea num, num_at\n");
        if (is_signed)
            fprintf(f, "    mov str_to_i64(");
        else
            fprintf(f, "    mov str_to_u64(");
        write_string(a);
        fprintf(f, ", num_at%s), r32\n    mov r32, r\n", is_signed ? "" : " as *u64");
        snprintf(what, sizeof what, "%s(\"%s\")", is_signed ? "str_to_i64" : "str_to_u64", a);
        check_result(what, status);
        /* A constant beyond 32 bits needs a scratch register: rcx. */
        fprintf(f, "    cmp %" PRId64 ", num%s\n    je { call exit(%d) }\n", (int64_t)value,
                (int64_t)value < INT32_MIN || (int64_t)value > INT32_MAX ? " via rcx" : "",
                ++ncases);
        fprintf(cases, "%s: the number should be %" PRId64 "\n", what, (int64_t)value);
        break;
    }
    }
}

/* ---- str_to_f64 (stage 8) ---------------------------------------- */

static uint64_t f64_seed = 0xF64F64F64F64ULL;

static uint64_t rnd64(void)
{
    f64_seed ^= f64_seed << 13;
    f64_seed ^= f64_seed >> 7;
    f64_seed ^= f64_seed << 17;
    return f64_seed;
}

static double dbl(uint64_t u) { double d; memcpy(&d, &u, 8); return d; }
static uint64_t dbits(double d) { uint64_t u; memcpy(&u, &d, 8); return u; }

/* The grammar of chapter 5: -? digits (. digits)? ([eE] [+-]? digits)?,
 * or inf, -inf, nan.  1 if S follows it. */
static int f64_grammar(const char *s)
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

/* The shortest text of V, as plain print writes it. */
static void shortest_text(char *out, double v)
{
    char buf[64], digits[32];
    int p, i, n, e10, o = 0;

    if (v != v) { strcpy(out, "nan"); return; }
    if (isinf(v)) { strcpy(out, v < 0 ? "-inf" : "inf"); return; }
    if (v == 0) { strcpy(out, signbit(v) ? "-0.0" : "0.0"); return; }
    for (p = 1; p <= 17; p++) {
        snprintf(buf, sizeof buf, "%.*e", p - 1, v);
        if (strtod(buf, NULL) == v)
            break;
    }
    n = 0;
    for (i = buf[0] == '-'; buf[i] != 'e'; i++)
        if (buf[i] != '.')
            digits[n++] = buf[i];
    while (n > 1 && digits[n - 1] == '0')
        n--;
    e10 = atoi(buf + i + 1);
    if (v < 0)
        out[o++] = '-';
    if (e10 < -6 || e10 >= 21) {
        out[o++] = digits[0];
        if (n > 1) {
            out[o++] = '.';
            for (i = 1; i < n; i++)
                out[o++] = digits[i];
        }
        sprintf(out + o, "e%c%02d", e10 < 0 ? '-' : '+', e10 < 0 ? -e10 : e10);
        return;
    }
    if (e10 < 0) {
        out[o++] = '0';
        out[o++] = '.';
        for (i = -1; i > e10; i--)
            out[o++] = '0';
        for (i = 0; i < n; i++)
            out[o++] = digits[i];
    } else {
        for (i = 0; i <= e10; i++)
            out[o++] = i < n ? digits[i] : '0';
        out[o++] = '.';
        if (n > e10 + 1)
            for (i = e10 + 1; i < n; i++)
                out[o++] = digits[i];
        else
            out[o++] = '0';
    }
    out[o] = '\0';
}

static uint64_t f64_value(void)
{
    static const uint64_t edges[] = {
        0, 0x8000000000000000ULL, 1, 2, 0x000FFFFFFFFFFFFFULL, 0x0010000000000000ULL,
        0x0010000000000001ULL, 0x7FEFFFFFFFFFFFFFULL, 0x7FEFFFFFFFFFFFFEULL,
        0x3FF0000000000000ULL, 0x3FEFFFFFFFFFFFFFULL, 0x3FF0000000000001ULL,
        0x3FB999999999999AULL, 0x4340000000000000ULL, 0x4340000000000001ULL,
    };

    switch (rnd64() % 4) {
    case 0: return edges[rnd64() % (sizeof edges / sizeof edges[0])] | (rnd64() % 2) << 63;
    case 1: return dbits((double)(int64_t)(rnd64() % 2000001 - 1000000) / 1000.0);
    default: {
        uint64_t u = rnd64();

        if (((u >> 52) & 0x7FF) == 0x7FF)
            u &= ~(1ULL << 62);            /* a finite number */
        return u;
    }
    }
}

/* A text for str_to_f64 to read: K says which kind. */
static void f64_text(char *t, size_t size, int k)
{
    static const char *const bad[] = {
        "", "-", ".5", "5.", "+1", " 1", "1 ", "1e", "1e+", "1e-", "1x", "0x10", "infinity",
        "Inf", "NaN", "-nan", "1.5.2", "--1", "1.e5", "e5", "-.5", "1e5.0", "nan1", "in",
    };
    int i, n;

    switch (k) {
    case 0: case 1:                     /* the shortest text: the round trip */
        shortest_text(t, dbl(f64_value()));
        break;
    case 2: {                           /* a halfway point, or just beside one */
        uint64_t u = f64_value() & ~(1ULL << 63);
        long double a, b, mid;
        int side = (int)(rnd64() % 3);

        if (((u >> 52) & 0x7FF) >= 0x7FE)
            u = 0x3FF0000000000000ULL;
        a = dbl(u);
        b = dbl(u + 1);
        mid = (a + b) / 2;
        /* a millionth of the gap either side: still exact in a long double */
        if (side == 1)
            mid -= (b - a) / 1048576.0L;
        else if (side == 2)
            mid += (b - a) / 1048576.0L;
        snprintf(t, size, "%s%.*Le", rnd64() % 2 ? "-" : "", 780, mid);
        /* drop the zeros at the end of the digits, before the e */
        {
            char *e = strchr(t, 'e'), *z = e;

            while (z[-1] == '0' && z[-2] != '.')
                z--;
            memmove(z, e, strlen(e) + 1);
        }
        break;
    }
    case 3:                             /* many random digits */
        n = 1 + (int)(rnd64() % 40);
        i = 0;
        if (rnd64() % 2)
            t[i++] = '-';
        while (n-- > 0)
            t[i++] = (char)('0' + rnd64() % 10);
        if (rnd64() % 2) {
            t[i++] = '.';
            n = 1 + (int)(rnd64() % 30);
            while (n-- > 0)
                t[i++] = (char)('0' + rnd64() % 10);
        }
        if (rnd64() % 2)
            i += snprintf(t + i, size - (size_t)i, "e%s%d", rnd64() % 2 ? "-" : "",
                          (int)(rnd64() % 400));
        t[i] = '\0';
        break;
    case 4:                             /* far past the limits, and zeros */
        switch (rnd64() % 6) {
        case 0: snprintf(t, size, "1.0e%d", 300 + (int)(rnd64() % 20)); break;
        case 1: snprintf(t, size, "1.0e-%d", 320 + (int)(rnd64() % 40)); break;
        case 2: snprintf(t, size, "0.%0*d1", (int)(rnd64() % 400), 0); break;
        case 3: snprintf(t, size, "1%0*de-%d", (int)(rnd64() % 300) + 1, 0,
                         (int)(rnd64() % 600)); break;
        case 4: snprintf(t, size, "%se%s99999999999", rnd64() % 2 ? "0.0" : "7.5",
                         rnd64() % 2 ? "-" : ""); break;
        default: snprintf(t, size, "000%d.%d000", (int)(rnd64() % 1000),
                          (int)(rnd64() % 1000)); break;
        }
        break;
    default:
        snprintf(t, size, "%s", bad[rnd64() % (sizeof bad / sizeof bad[0])]);
        break;
    }
}

static void f64_case(void)
{
    char t[1024], what[200];
    int status = 0;
    uint64_t want = 0x5151515151515151ULL;     /* stays when it fails */

    f64_text(t, sizeof t, (int)(rnd64() % 6));
    if (!f64_grammar(t)) {
        status = -1;
    } else {
        double d = strtod(t, NULL);

        if (strcmp(t, "nan") != 0 && isinf(d) && strcmp(t, "inf") != 0 && strcmp(t, "-inf") != 0)
            status = -2;
        else
            want = dbits(d);
    }
    fprintf(f, "    mov 5859553999884210513, fnum as u64\n    lea fnum, f_at\n"
               "    mov str_to_f64(");
    write_string(t);
    fprintf(f, ", f_at), r32\n    mov r32, r\n");
    snprintf(what, sizeof what, "str_to_f64(\"%.60s%s\")", t, strlen(t) > 60 ? "..." : "");
    check_result(what, status);
    fprintf(f, "    mov fnum as u64, fbits\n    cmp 0x%llx, fbits%s\n"
               "    je { call exit(%d) }\n", (unsigned long long)want,
            want > 0x7FFFFFFF ? " via rcx" : "", ++ncases);
    fprintf(cases, "%s: the bits should be 0x%llx\n", what, (unsigned long long)want);
}

int main(int argc, char **argv)
{
    int count, n, k;
    char path[512];

    if (argc != 3) {
        fprintf(stderr, "usage: stragree DIR COUNT\n");
        return 2;
    }
    count = atoi(argv[2]);
    for (n = 1; n <= count; n++) {
        snprintf(path, sizeof path, "%s/str%d.j10", argv[1], n);
        f = fopen(path, "w");
        snprintf(path, sizeof path, "%s/str%d.cases", argv[1], n);
        cases = fopen(path, "w");
        if (f == NULL || cases == NULL) {
            fprintf(stderr, "stragree: cannot write in %s\n", argv[1]);
            return 2;
        }
        fprintf(f, "program str%d\nuse strings\n\nbuffers zone : u8[%d]\n\n", n, ZONE);
        fprintf(f, "functions\n    fill_zone()\n        changes rcx, zone\n\n    start()\n\n");
        fprintf(f, "code\nfunction fill_zone {\n    regs  rcx i : i64\n\n    mov 0, i\n"
                   "    loop {\n        mov %d, zone[i]\n        inc i\n        cmp %d, i\n"
                   "    } jl\n}\n\n", GUARD, ZONE);
        fprintf(f, "function start {\n    regs  rbx r   : i64\n          rbx r32 : i32\n"
                   "          r12 at  : *u8\n          r13 num_at : *i64\n"
                   "          r14 f_at : *f64\n          r15 fbits : u64\n"
                   "    stack num : i64\n          fnum : f64\n\n");
        ncases = 0;
        for (k = 0; k < 80; k++)
            one_case();
        for (k = 0; k < 40; k++)
            f64_case();
        total += ncases;
        fprintf(f, "    call exit(0)\n}\n");
        fclose(f);
        fclose(cases);
    }
    printf("%d\n", total);
    return 0;
}

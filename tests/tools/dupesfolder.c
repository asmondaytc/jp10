/*
 * dupesfolder.c - a random folder for testing dupes (stage 9).  It
 * shares no code with jp10 or nasmkit.
 *
 *   dupesfolder DIR SEED
 *
 * makes DIR/d, from SEED: files with the same contents (copies), files of
 * the same size with one byte changed at the start, at byte 4096 or at
 * the end, empty files, hard links (in other folders too), symbolic links
 * to files, to folders and to nothing, pipes, a file and a folder that
 * cannot be read, and odd names: spaces, a new line, a tab, a leading
 * dash, glob characters, bytes that are not UTF-8, 200 bytes.  The sizes
 * sit around the 4096 bytes of the first hash and the 65536-byte reads.
 *
 * It prints the folders and files to name to dupes, on one line, each a
 * plain word relative to DIR: usually d, sometimes parts of it, sometimes
 * a file, a link or a name that does not exist, and sometimes the same
 * place twice, as itself or inside another one named.
 */
#define _DEFAULT_SOURCE
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static uint64_t seed;

static uint64_t rnd(void)
{
    seed ^= seed >> 12;
    seed ^= seed << 25;
    seed ^= seed >> 27;
    return seed * 2685821657736338717ULL;
}

static int pick(int n) { return (int)(rnd() % (uint64_t)n); }

#define MAXFILES 80

typedef struct {
    long size;
    uint64_t seed;              /* the bytes, worked out from it */
    long changed;               /* -1, or the byte that differs from its seed's */
} Content;

static Content contents[MAXFILES];
static int ncontents;
static char files[MAXFILES][400];   /* the files made, for links */
static int nfiles;

static const char *const folders[] = { "d", "d/a", "d/b", "d/a/x", "d/odd dir", "d/.hid" };
#define NFOLDERS 6

static void fail(const char *what, const char *path)
{
    fprintf(stderr, "dupesfolder: %s %s\n", what, path);
    exit(1);
}

static void write_content(const char *path, const Content *c)
{
    static unsigned char buf[65536];
    uint64_t s = c->seed;
    long done = 0;
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);

    if (fd < 0)
        fail("cannot make", path);
    while (done < c->size) {
        long n = c->size - done < (long)sizeof buf ? c->size - done : (long)sizeof buf, k;

        for (k = 0; k < n; k++) {
            s ^= s >> 12;
            s ^= s << 25;
            s ^= s >> 27;
            buf[k] = (unsigned char)((s * 2685821657736338717ULL) >> 56);
            if (done + k == c->changed)
                buf[k] ^= 0x5A;
        }
        if (write(fd, buf, (size_t)n) != n)
            fail("cannot write", path);
        done += n;
    }
    close(fd);
}

static long some_size(void)
{
    static const long sizes[] = { 1, 2, 100, 4095, 4096, 4097, 8192, 65535, 65536, 65537,
                                  70000, 200000 };
    return pick(3) == 0 ? 1 + pick(150000) : sizes[pick(12)];
}

static void name_for(char *out, size_t room, const char *folder)
{
    static const char *const odd[] = { "a b", "new\nline", "tab\tname", "-dash", "*star?",
                                       "not\377utf8", "[x]", "it's" };
    int r = pick(10);

    if (r < 6) {
        snprintf(out, room, "%s/f%d", folder, nfiles);
    } else if (r < 9) {
        snprintf(out, room, "%s/%s%d", folder, odd[pick(8)], nfiles);
    } else {
        char longname[201];
        memset(longname, 'n', 200);
        longname[200] = '\0';
        longname[0] = (char)('a' + nfiles % 26);
        snprintf(out, room, "%s/%s", folder, longname);
    }
}

int main(int argc, char **argv)
{
    char path[600], top[600];
    int i, count;

    if (argc != 3) {
        fprintf(stderr, "usage: dupesfolder DIR SEED\n");
        return 2;
    }
    seed = 0x9E3779B97F4A7C15ULL ^ ((uint64_t)atol(argv[2]) * 0x100000001B3ULL);
    if (chdir(argv[1]) != 0)
        fail("cannot go into", argv[1]);
    for (i = 0; i < NFOLDERS; i++)
        if (mkdir(folders[i], 0755) != 0)
            fail("cannot make", folders[i]);
    mkdir("d/locked", 0755);

    /* the files: new contents, copies, one byte changed, empty */
    count = 20 + pick(40);
    for (i = 0; i < count && nfiles < MAXFILES - 1; i++) {
        Content c;
        int r = pick(20);

        if (ncontents == 0 || r < 8) {
            c.size = some_size();
            c.seed = rnd();
            c.changed = -1;
            contents[ncontents++] = c;
        } else if (r < 14) {
            c = contents[pick(ncontents)];              /* a copy */
        } else if (r < 19) {
            c = contents[pick(ncontents)];              /* one byte changed */
            {
                int where = pick(3);
                long at = where == 0 ? 0 : where == 1 ? 4096 : c.size - 1;
                if (at >= c.size)
                    at = c.size - 1;
                c.changed = c.changed == at ? -1 : at;
            }
            if (ncontents < MAXFILES)
                contents[ncontents++] = c;
        } else {
            c.size = 0;
            c.seed = 1;
            c.changed = -1;
        }
        name_for(path, sizeof path, pick(8) == 0 ? "d/locked" : folders[pick(NFOLDERS)]);
        write_content(path, &c);
        strcpy(files[nfiles++], path);
    }

    /* hard links, in the same folder or another */
    for (i = 0; i < 1 + pick(5); i++) {
        const char *from = files[pick(nfiles)];

        snprintf(path, sizeof path, "%s/hard%d", folders[pick(NFOLDERS)], i);
        if (link(from, path) == 0 && nfiles < MAXFILES)
            strcpy(files[nfiles++], path);
    }

    /* symbolic links, which dupes does not follow, and pipes */
    snprintf(top, sizeof top, "../%s", files[pick(nfiles)] + 2);
    if (symlink(top, "d/a/to-file") != 0)
        fail("cannot make", "d/a/to-file");
    if (symlink("../a", "d/b/to-folder") != 0)
        fail("cannot make", "d/b/to-folder");
    if (symlink("nothing", "d/to-nothing") != 0)
        fail("cannot make", "d/to-nothing");
    if (symlink("loop2", "d/loop1") != 0 || symlink("loop1", "d/loop2") != 0)
        fail("cannot make", "d/loop1");
    if (mkfifo("d/pipe", 0644) != 0)
        fail("cannot make", "d/pipe");

    /* a file that cannot be read, maybe a copy of another; and a folder */
    if (pick(2) == 0) {
        const char *from = files[pick(nfiles)];
        int in = open(from, O_RDONLY), out;
        char buf[4096];
        ssize_t n;

        snprintf(path, sizeof path, "d/b/unreadable");
        out = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (in < 0 || out < 0)
            fail("cannot copy", from);
        while ((n = read(in, buf, sizeof buf)) > 0)
            if (write(out, buf, (size_t)n) != n)
                fail("cannot write", path);
        close(in);
        close(out);
        chmod(path, 0);
    }
    chmod("d/locked", 0);

    /* what to name: usually d; sometimes parts, a file, a link, a name
     * that is not there, or the same place twice, spelled the same or not */
    {
        int r = pick(10);
        const char *f = files[pick(nfiles)];
        int plain = strchr(f, ' ') == NULL && strchr(f, '\n') == NULL && strchr(f, '\t') == NULL
                    && strchr(f, '\'') == NULL && strchr(f, '*') == NULL && strchr(f, '?') == NULL
                    && strchr(f, '[') == NULL && strchr(f, '\377') == NULL && f[0] != '-';

        if (r < 3)
            printf("d\n");
        else if (r == 3) {
            /* one folder spelled two ways: each file is one entry, counted
             * once, and its hard links are still other names */
            static const char *const spelt[] = { "./d d", "d/ ./d/a", "d ./d d/" };

            printf("%s\n", spelt[pick(3)]);
        }
        else if (r == 4)
            printf("d/a d/b\n");
        else if (r == 5)
            printf("d d/a\n");                          /* inside it, again */
        else if (r == 6)
            printf("d d\n");                            /* the same, twice */
        else if (r == 7)
            printf("d %s\n", plain ? f : "d/to-nothing");
        else if (r == 8)
            printf("d/b/to-folder d/a/to-file d/b nothing\n");
        else
            printf("%s d/a %s\n", plain ? f : "d/a", plain ? f : "d/x");
    }
    return 0;
}

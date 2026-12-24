/*
 * map.c - the line map: which addresses came from which line.
 *
 * "jp10 build sum.j10" makes sum, and beside it sum.jplmap, a text file for
 * a profiler or another tool.  Section 26 of the reference has its format.
 *
 * as and ld decide the addresses.  So write.c puts a label at each place
 * the map has to know, and at the end of the .s a table, in a section
 * .jplmap that ld leaves out, of how far each label is from the first
 * function.  Here that table is read from the .o, and the address of start
 * (main, in a program that uses C) and the build ID from the program.
 */
#define _DEFAULT_SOURCE         /* mkstemp and fchmod */
#include <elf.h>
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "jp10.h"

/* ------------------------------------------------------------------ */
/* XXH64, the checksum of a source file, as in lib/hash.j10           */
/* ------------------------------------------------------------------ */

#define P1 11400714785074694791ULL
#define P2 14029467366897019727ULL
#define P3 1609587929392839161ULL
#define P4 9650029242287828579ULL
#define P5 2870177450012600261ULL

static uint64_t turn(uint64_t x, int by)
{
    return x << by | x >> (64 - by);
}

/* n bytes as a number, the lowest first */
static uint64_t number_at(const unsigned char *p, int n)
{
    uint64_t v = 0;

    while (n-- > 0)
        v = v << 8 | p[n];
    return v;
}

static uint64_t mix(uint64_t sum, uint64_t v)
{
    return turn(sum + v * P2, 31) * P1;
}

static uint64_t xxh64(const char *text, size_t size)
{
    const unsigned char *p = (const unsigned char *)text;
    uint64_t h = P5, v[4];
    size_t left = size;
    int i;

    if (size >= 32) {
        v[0] = P1 + P2;
        v[1] = P2;
        v[2] = 0;
        v[3] = 0 - P1;
        for (; left >= 32; left -= 32)
            for (i = 0; i < 4; i++, p += 8)
                v[i] = mix(v[i], number_at(p, 8));
        h = turn(v[0], 1) + turn(v[1], 7) + turn(v[2], 12) + turn(v[3], 18);
        for (i = 0; i < 4; i++)
            h = (h ^ mix(0, v[i])) * P1 + P4;
    }
    h += size;
    for (; left >= 8; left -= 8, p += 8)
        h = turn(h ^ mix(0, number_at(p, 8)), 27) * P1 + P4;
    if (left >= 4) {
        h = turn(h ^ number_at(p, 4) * P1, 23) * P2 + P3;
        left -= 4;
        p += 4;
    }
    for (; left > 0; left--, p++)
        h = turn(h ^ *p * P5, 11) * P1;
    h = (h ^ h >> 33) * P2;
    h = (h ^ h >> 29) * P3;
    return h ^ h >> 32;
}

/* ------------------------------------------------------------------ */
/* Reading the .o and the program                                     */
/* ------------------------------------------------------------------ */

typedef struct {
    const char *path;
    char *bytes;
    size_t size;
} Elf;

/* What went wrong is not in the program's text: ld or as is another than
 * jp10 knows, or jp10 is wrong. */
static void no_map(const char *path, const char *why)
{
    error_plain("cannot make the line map: %s %s\n"
                "The program needs as and ld from binutils; if they are, this is a bug in jp10.",
                shown_path(path), why);
}

static Elf elf_load(const char *path)
{
    Elf e = { NULL, NULL, 0 };
    FILE *f = fopen(path, "rb");
    size_t room = 65536, n;

    e.path = path;
    if (f == NULL)
        no_map(path, "is not there");
    e.bytes = xmalloc(room);
    while ((n = fread(e.bytes + e.size, 1, room - e.size, f)) > 0) {
        e.size += n;
        if (e.size == room)
            e.bytes = xrealloc(e.bytes, room *= 2);
    }
    fclose(f);
    if (e.size < sizeof(Elf64_Ehdr) || memcmp(e.bytes, ELFMAG, SELFMAG) != 0
        || e.bytes[EI_CLASS] != ELFCLASS64)
        no_map(path, "is not a 64-bit ELF file");
    return e;
}

/* The header of section number i; what it holds is in the file. */
static Elf64_Shdr elf_section(const Elf *e, size_t i)
{
    Elf64_Ehdr eh;
    Elf64_Shdr sh;

    memcpy(&eh, e->bytes, sizeof eh);
    if (i >= eh.e_shnum || eh.e_shoff > e->size
        || (e->size - eh.e_shoff) / sizeof sh <= i)
        no_map(e->path, "is cut short");
    memcpy(&sh, e->bytes + eh.e_shoff + i * sizeof sh, sizeof sh);
    if (sh.sh_type != SHT_NOBITS
        && (sh.sh_offset > e->size || sh.sh_size > e->size - sh.sh_offset))
        no_map(e->path, "is cut short");
    return sh;
}

/* Is this the name at 'at' of the names in str? */
static int elf_named(const Elf *e, const Elf64_Shdr *str, size_t at, const char *name)
{
    size_t n = strlen(name) + 1;

    return at < str->sh_size && n <= str->sh_size - at
           && memcmp(e->bytes + str->sh_offset + at, name, n) == 0;
}

/* The bytes of the section of this name, or NULL. */
static const char *elf_find(const Elf *e, const char *name, size_t *size)
{
    Elf64_Ehdr eh;
    Elf64_Shdr names;
    size_t i;

    memcpy(&eh, e->bytes, sizeof eh);
    names = elf_section(e, eh.e_shstrndx);
    for (i = 1; i < eh.e_shnum; i++) {
        Elf64_Shdr sh = elf_section(e, i);

        if (sh.sh_type != SHT_NOBITS && elf_named(e, &names, sh.sh_name, name)) {
            *size = sh.sh_size;
            return e->bytes + sh.sh_offset;
        }
    }
    return NULL;
}

/* The address of a global name of the program. */
static uint64_t elf_address(const Elf *e, const char *name)
{
    Elf64_Ehdr eh;
    size_t i, k;

    memcpy(&eh, e->bytes, sizeof eh);
    for (i = 1; i < eh.e_shnum; i++) {
        Elf64_Shdr sh = elf_section(e, i), str;

        if (sh.sh_type != SHT_SYMTAB)
            continue;
        str = elf_section(e, sh.sh_link);
        for (k = 0; k + sizeof(Elf64_Sym) <= sh.sh_size; k += sizeof(Elf64_Sym)) {
            Elf64_Sym s;

            memcpy(&s, e->bytes + sh.sh_offset + k, sizeof s);
            if (ELF64_ST_BIND(s.st_info) == STB_GLOBAL && s.st_shndx != SHN_UNDEF
                && elf_named(e, &str, s.st_name, name))
                return s.st_value;
        }
    }
    no_map(e->path, "has no symbol for start");
    return 0;
}

/* ------------------------------------------------------------------ */
/* Writing the map                                                    */
/* ------------------------------------------------------------------ */

static const char *volatile half_map;   /* the new map, until it has its name */

void remove_half_map(void)
{
    if (half_map != NULL)
        unlink(half_map);
}

/* A path as the map has it: one line, whatever is in it. */
static void put_path(FILE *f, const char *path)
{
    for (; *path != '\0'; path++) {
        if (*path == '\n')
            fputs("\\n", f);
        else if (*path == '\\')
            fputs("\\\\", f);
        else
            putc(*path, f);
    }
}

/* Nothing is there, or a map jp10 made: else stop. */
void check_map(const char *map, const char *path)
{
    static const char first[] = "jplmap ";
    char start[sizeof first] = "";
    struct stat st;
    FILE *f;
    int made = 0;

    if (lstat(map, &st) != 0 && errno == ENOENT)
        return;
    if (stat(map, &st) == 0 && S_ISDIR(st.st_mode))
        error_plain("cannot make the line map %s: there is a folder of that name\n"
                    "The map goes beside %s, named after it.  Rename the folder, or the "
                    ".j10 file.", shown_path(map), shown_path(path));
    if (stat(map, &st) == 0 && S_ISREG(st.st_mode) && (f = fopen(map, "rb")) != NULL) {
        made = fread(start, 1, sizeof first - 1, f) == sizeof first - 1
               && memcmp(start, first, sizeof first - 1) == 0;
        fclose(f);
    }
    if (!made)
        error_plain("cannot make the line map %s: there is a file of that name, and jp10 did not "
                    "make it\nThe map goes beside %s, named after it.  Rename that file, or "
                    "delete it if you do not need it.", shown_path(map), shown_path(path));
}

void clear_map(const char *map)
{
    half_map = map;
    if (unlink(map) != 0 && errno != ENOENT)
        error_plain("cannot write %s\nCheck that you can write to that folder.", shown_path(map));
}

static void cannot_write(const char *map)
{
    error_plain("cannot write %s\nCheck that you can write to that folder, and that the disk is "
                "not full.", shown_path(map));
}

/* The table of the .o, and where the program has it. */
typedef struct {
    const unsigned char *table;
    uint64_t base;
} Places;

static uint64_t place(const Places *at, int i)
{
    return at->base + number_at(at->table + 4 * (size_t)i, 4);
}

/* Write MAP for PROGRAM, made of low through the .o; both files are whole.
 * done, called with the signals held back, says that all is well. */
void write_map(const char *map, const char *program, const char *o_file, const Lowered *low,
               const char *kind, void (*done)(void))
{
    Elf o = elf_load(o_file), p = elf_load(program);
    MapMarks marks = map_marks(low);
    const char *id, *lib = folder_of(JP10_SYSCALLS);
    int nfuncs = low->nfuncs + (low->checks != 0), nloops = 0, entries = 0;
    int i, k, n, entry = 0, fd;
    Places at;
    size_t size;
    char *half;
    mode_t mask;
    FILE *f;

    for (i = 0; i < low->nfuncs; i++) {
        for (k = 0; k < low->funcs[i].nloops; k++)
            nloops += !low->funcs[i].loops[k].left_out;
        if (low->funcs[i].is_entry)
            entry = i;
    }
    at.table = (const unsigned char *)elf_find(&o, ".jplmap", &size);
    if (at.table == NULL || size != 4 * (size_t)(2 * nfuncs + 2 * nloops + marks.count))
        no_map(o_file, "has not the table of its lines");
    at.base = 0;
    at.base = elf_address(&p, low->funcs[entry].name) - place(&at, 2 * entry);

    id = elf_find(&p, ".note.gnu.build-id", &size);
    if (id == NULL || size != 36 || memcmp(id, "\4\0\0\0\24\0\0\0\3\0\0\0GNU", 16) != 0)
        no_map(program, "has no build ID");

    /* Beside the map, so that it only has to be renamed, and under a name
     * that is no other file's. */
    half = xmalloc(strlen(map) + 8);
    sprintf(half, "%s.XXXXXX", map);
    hold_stop_signals(1);
    fd = mkstemp(half);
    if (fd >= 0)
        half_map = half;
    hold_stop_signals(0);
    if (fd < 0)
        cannot_write(map);
    mask = umask(0);
    umask(mask);
    f = fchmod(fd, 0666 & ~mask) == 0 ? fdopen(fd, "w") : NULL;
    if (f == NULL)
        cannot_write(map);

    fprintf(f, "jplmap 1\nid ");
    for (i = 16; i < 36; i++)
        fprintf(f, "%02x", (unsigned char)id[i]);
    fprintf(f, "\nbuild %s\n", kind);

    for (i = 0; i < low->nfiles; i++, entries++) {
        const Source *src = low->srcs[i];
        const char *path = src->path, *slash = strrchr(path, '/');

        /* JP10's own whole; the program and those beside it from there */
        if (slash != NULL && (i == 0 || strncmp(path, lib, strlen(lib)) != 0))
            path = slash + 1;
        fprintf(f, "file %d %lu %016llx ", i + 1, (unsigned long)src->size,
                (unsigned long long)xxh64(src->text, src->size));
        put_path(f, path);
        putc('\n', f);
    }

    for (i = 0; i < nfuncs; i++) {
        uint64_t from = place(&at, 2 * i), to = place(&at, 2 * i + 1);

        if (from == to)
            continue;
        entries++;
        fprintf(f, "func %llx %llx ", (unsigned long long)from, (unsigned long long)to);
        if (i == low->nfuncs)
            fprintf(f, "0 0 0 jp10.check_fail\n");
        else
            fprintf(f, "%d %d %d %s\n", low->funcs[i].file, low->funcs[i].line,
                    low->funcs[i].end_line, i == entry ? "start" : low->funcs[i].name);
    }

    n = 2 * nfuncs;                     /* where the loops are in the table */
    for (i = 0; i < low->nfuncs; i++)
        for (k = 0; k < low->funcs[i].nloops; k++) {
            const MapLoop *l = &low->funcs[i].loops[k];
            uint64_t from, to;

            if (l->left_out)
                continue;
            from = place(&at, n);
            to = place(&at, n + 1);
            n += 2;
            if (from == to)
                continue;
            entries++;
            fprintf(f, "loop %llx %llx %d %d %d %s%s%s\n", (unsigned long long)from,
                    (unsigned long long)to, low->funcs[i].file, l->line, l->end_line, l->label,
                    l->name != NULL ? " " : "", l->name != NULL ? l->name : "");
        }

    /* A line goes on to the next mark, and the last of a function to its end. */
    for (i = 0; i < marks.count; i++) {
        const MapMark *m = &marks.mark[i];
        uint64_t from = place(&at, n + i), to;

        to = i + 1 < marks.count && m[1].func == m->func ? place(&at, n + i + 1)
                                                         : place(&at, 2 * m->func + 1);
        if (from == to)
            continue;
        entries++;
        fprintf(f, "line %llx %llx %d %d\n", (unsigned long long)from, (unsigned long long)to,
                low->funcs[m->func].file, m->line);
    }
    fprintf(f, "end %d\n", entries);

    if (ferror(f) | fclose(f))
        cannot_write(map);
    hold_stop_signals(1);
    if (rename(half, map) != 0)
        cannot_write(map);
    half_map = NULL;
    done();
    hold_stop_signals(0);
    free(half);
    free(o.bytes);
    free(p.bytes);
}

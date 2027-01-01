/*
 * main.c - the jp10 command.
 *
 *   jp10 build FILE   translate, assemble and link
 *   jp10 run FILE ARGS...   build, then run it with ARGS
 *   jp10 asm FILE     show each source line with the assembly it became
 *   jp10 check FILE   report mistakes without building
 *   jp10 regs FILE [LINE]   what the registers, stack numbers and flags
 *                         hold just before that line runs, or before
 *                         every line (for the editor)
 *   jp10 names FILE   every name the code uses that nothing declares
 *   jp10 where FILE LINE NAME   the file and line that declare NAME, as
 *                         it is used on LINE (for the editor's jump key)
 *   jp10 header NAME HEADER [PKG]   a description file for a C library,
 *                         to standard output (stage 8, header.c)
 *   jp10 notes FILE   what the program has and does not need (notes.c)
 *   jp10 upgrade FILE   ask for its system calls, written into FILE (asks.c)
 *   jp10 asks FILE    all the program may ask the kernel for (asks.c)
 *
 * regs and asm take --text before FILE: the text comes from standard
 * input instead of the file, so the editor can ask about unsaved text.
 *
 *   jp10 regs --probes FILE   for the tests (tests/tools/regsagree): reads
 *                         "LINE<tab>TEXT" lines on standard input, and for
 *                         each, checks FILE with TEXT put in before LINE
 *                         and prints "LINE<tab>refused" when the check
 *                         refuses that very line, else "LINE<tab>accepted".
 *                         FILE and its libraries are read once; each copy
 *                         is checked in a process of its own (fork), as
 *                         the check stops at its first error.
 *
 * build, run, asm and asks also take --check before the file: array limits,
 * signed overflow and shift counts are then tested while the program
 * runs (chapter 6).
 *
 * The five steps run in order: read, parse, check, lower, write.  Then
 * "as" and "ld" turn the .s file into a program.  The .s and the .o are in
 * a temporary folder, and the program never takes the place of a file that
 * jp10 did not make.  Beside the program goes its line map (map.c).
 *
 * The system calls are declared in one file that comes with JP10.  Its
 * path is built in by the Makefile (JP10_SYSCALLS), and the environment
 * variable of the same name can point somewhere else; the tests use
 * that to try broken declaration files.
 */
#define _POSIX_C_SOURCE 200809L    /* fork, pipe, waitpid: jp10 regs --probes; mkdtemp */
#include <elf.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

#include "jp10.h"
#include "learn.h"

#ifndef JP10_SYSCALLS
#define JP10_SYSCALLS "lib/syscalls.j10"
#endif

/* The libraries that come with JP10 */
static const char *const libraries[] = { "print", "strings", "arena", "heap", "term", "files", "sort",
                                         "strbuf", "hash", "process", "wide", "bitops", "cstd",
                                         "cmath", "sdl2", "gtk3", NULL };

/* --check (chapter 6): a library NAME is read from NAME_check.j10 when the
 * built-in folder has one, such as the heap's guard mode (chapter 8). */
static int check_build = 0;
static int test_build = 0;      /* JP10_TEST_BUILD (chapter 10) */

/* Every library read so far, by name, so each is read once. */
typedef struct {
    const char *name;
    Program *prog;
    int loading;        /* its own use lines are being read: a loop */
    int top_use;        /* the program's use line it was first reached through */
    const char *needed_by;      /* the library that uses it, or NULL: the program */
} Loaded;

static Loaded *loaded;
static int nloaded;
static const char **loading_chain;  /* the libraries being read, outermost first */
static int nchain;

/* The whole of a file, or NULL if it cannot be read. */
static char *read_file(const char *path, long *size)
{
    FILE *f = fopen(path, "rb");
    char *text = NULL;
    long n = 0;
    int c;

    if (f == NULL)
        return NULL;
    while ((c = getc(f)) != EOF) {
        if ((n & 4095) == 0)
            text = xrealloc(text, (size_t)n + 4097);
        text[n++] = (char)c;
    }
    fclose(f);
    if (text == NULL)
        text = xmalloc(1);
    text[n] = '\0';
    *size = n;
    return text;
}

/* Two files hold the same text: the same file, found from two folders
 * (a program in the built-in folder itself).  Standard C cannot ask the
 * system whether two paths are one file, so the text decides. */
static int same_text(const char *a, const char *b)
{
    long na, nb;
    char *ta = read_file(a, &na), *tb = read_file(b, &nb);
    int same = ta != NULL && tb != NULL && na == nb && memcmp(ta, tb, (size_t)na) == 0;

    free(ta);
    free(tb);
    return same;
}

static int file_exists(const char *path)
{
    FILE *f = fopen(path, "rb");

    if (f == NULL)
        return 0;
    fclose(f);
    return 1;
}

static char *join(const char *dir, const char *name, const char *ending)
{
    char *s = xmalloc(strlen(dir) + strlen(name) + strlen(ending) + 1);

    sprintf(s, "%s%s%s", dir, name, ending);
    return s;
}

/* The program's folder, and the built-in folder beside syscalls.j10. */
static char *program_dir, *builtin_dir;

static Program *load_library(const char *name, const char *from, int line, int top_use,
                             const char *needed_by, const char *decl_path, Program *top);

/* Read the libraries one file's use lines name, each before the file that
 * uses it, and add them to the program's list (stage 7). */
static void load_uses(Program *p, const char *decl_path, Program *top, int top_use)
{
    int i;

    p->used = xmalloc((size_t)(p->nuses + 1) * sizeof *p->used);
    for (i = 0; i < p->nuses; i++)
        p->used[i] = load_library(p->uses[i], p->src->path, p->use_lines[i],
                                  p == top ? i : top_use, p == top ? NULL : p->name,
                                  decl_path, top);
}

/*
 * Find and read one library (chapter 5): in the program's folder and in
 * the built-in folder.  FROM and LINE are the use line that names it.
 */
static Program *load_library(const char *name, const char *from, int line, int top_use,
                             const char *needed_by, const char *decl_path, Program *top)
{
    char *mine = join(program_dir, name, ".j10");
    char *built = join(builtin_dir, name, ".j10");
    char *path;
    int in_mine, in_built, i, k;
    Source *src, *dsrc;
    TokenList toks, dtoks;
    Program *lib;

    /* Read once; a library met again while its own use lines are being
     * read is a loop. */
    for (i = 0; i < nloaded; i++) {
        if (strcmp(loaded[i].name, name) != 0)
            continue;
        if (loaded[i].loading) {
            size_t room = 1;
            char *msg;
            int first;

            for (k = 0; k < nchain && strcmp(loading_chain[k], name) != 0; k++)
                ;
            first = k;
            for (; k < nchain; k++)     /* each is named twice, " uses " and ", " */
                room += 2 * strlen(loading_chain[k]) + 8;
            msg = xmalloc(room);
            msg[0] = '\0';
            for (k = first; k < nchain; k++) {
                strcat(msg, loading_chain[k]);
                strcat(msg, " uses ");
                strcat(msg, k + 1 < nchain ? loading_chain[k + 1] : name);
                if (k + 1 < nchain)
                    strcat(msg, ", ");
            }
            error_at(from, line, "these libraries use each other: %s\n"
                     "A library cannot use itself, even through others.  Move what they "
                     "share into a library of its own that both use.", msg);
        }
        return loaded[i].prog;
    }

    in_mine = file_exists(mine);
    in_built = file_exists(built);
    if (in_mine && in_built && !same_text(mine, built))
        error_at(from, line, "there are two %s libraries: %s and %s\n"
                 "One is in the program's folder and one comes with JP10.  Rename yours, "
                 "and its library line.", name, shown_path(mine), shown_path(built));
    if (!in_mine && !in_built) {
        if (strcmp(name, "ncurses") == 0)
            error_at(from, line, "the ncurses library is not supported\n"
                     "Use the term library instead: it does what full-screen programs need.");
        {
            char list[512] = "";

            for (k = 0; libraries[k] != NULL; k++) {
                strcat(list, k > 0 ? ", " : "");
                strcat(list, libraries[k]);
            }
            error_at(from, line, "there is no library named %s\n"
                     "The libraries are: %s.  Your own go in the program's folder, "
                     "as %s.j10.", name, list, name);
        }
    }
    path = in_built ? built : mine;
    if (in_built && check_build) {
        char *checked = join(builtin_dir, name, "_check.j10");

        if (file_exists(checked))
            path = checked;
    }

    src = source_load(path);
    toks = read_tokens(src);
    lib = parse_program(src, &toks);
    if (!lib->is_library && path == mine)
        error_at(from, line, "%s is a program, not a library\n"
                 "use %s found it in the program's folder.  A library starts with: "
                 "library %s.  Rename the program, or use another name.", mine, name, name);
    if (!lib->is_library || strcmp(lib->name, name) != 0)
        error_at(path, lib->line, "this file must start with: library %s\n"
                 "It is the %s library.", name, name);

    /* A library has the system calls too. */
    dsrc = source_load(decl_path);
    dtoks = read_tokens(dsrc);
    parse_syscalls(lib, &dtoks);

    loaded = xrealloc(loaded, (size_t)(nloaded + 1) * sizeof *loaded);
    loaded[nloaded].name = name;
    loaded[nloaded].prog = lib;
    loaded[nloaded].loading = 1;
    loaded[nloaded].top_use = top_use;
    loaded[nloaded].needed_by = needed_by;
    nloaded++;

    loading_chain = xrealloc(loading_chain, (size_t)(nchain + 1) * sizeof *loading_chain);
    loading_chain[nchain++] = name;
    load_uses(lib, decl_path, top, top_use);
    nchain--;
    for (i = 0; i < nloaded; i++)
        if (loaded[i].prog == lib)
            loaded[i].loading = 0;

    /* After the libraries it uses. */
    top->libs = xrealloc(top->libs, (size_t)(top->nlibs + 1) * sizeof *top->libs);
    top->libs[top->nlibs++] = lib;
    return lib;
}

/*
 * Read every library a program ends up with.  A program names them all
 * (chapter 5): a library another library needs is an error until the
 * program has its own use line for it.
 */
static void load_libraries(Program *prog, const char *path, const char *decl_path)
{
    int i, k;

    program_dir = folder_of(path);
    builtin_dir = folder_of(JP10_SYSCALLS);
    set_builtin_dir(builtin_dir);
    load_uses(prog, decl_path, prog, 0);
    if (prog->is_library)
        return;     /* a library read on its own names only its own */

    /* A program that ends up with a c line uses C (chapter 9).  Then
     * use print reads print_c.j10, which empties C's buffer first. */
    for (i = 0; i < prog->nlibs; i++)
        if (prog->libs[i]->uses_c)
            prog->uses_c = 1;
    for (i = 0; i < prog->nlibs && prog->uses_c; i++) {
        Program *old = prog->libs[i], *lib;
        char *with_c = join(builtin_dir, "print", "_c.j10");
        Source *src;
        TokenList toks;
        int j;

        if (strcmp(old->name, "print") != 0 || !file_exists(with_c)
            || strncmp(old->src->path, builtin_dir, strlen(builtin_dir)) != 0)
            continue;
        src = source_load(with_c);
        toks = read_tokens(src);
        lib = parse_program(src, &toks);
        if (!lib->is_library || strcmp(lib->name, "print") != 0)
            error_at(with_c, lib->line, "this file must start with: library print\n"
                     "It is the print library for programs that use C.");
        src = source_load(decl_path);
        toks = read_tokens(src);
        parse_syscalls(lib, &toks);
        load_uses(lib, decl_path, prog, 0);
        /* Every list that holds the old one holds this one now. */
        prog->libs[i] = lib;
        for (j = 0; j < prog->nuses; j++)
            if (prog->used[j] == old)
                prog->used[j] = lib;
        for (k = 0; k < prog->nlibs; k++)
            for (j = 0; j < prog->libs[k]->nuses; j++)
                if (prog->libs[k]->used[j] == old)
                    prog->libs[k]->used[j] = lib;
        for (k = 0; k < nloaded; k++)
            if (loaded[k].prog == old)
                loaded[k].prog = lib;
    }

    for (i = 0; i < nloaded; i++) {
        int named = 0;

        for (k = 0; k < prog->nuses; k++)
            if (strcmp(prog->uses[k], loaded[i].name) == 0)
                named = 1;
        if (!named)
            error_at(prog->src->path, prog->use_lines[loaded[i].top_use],
                     "the %s library uses %s, so this program needs use %s too\n"
                     "Add a line: use %s.  The use lines of a program show every library "
                     "in it.", loaded[i].needed_by, loaded[i].name, loaded[i].name,
                     loaded[i].name);
    }
}

/* jp10 regs reads a library file too (stage 6): the debugger stops in
 * libraries. */
static int allow_library = 0;

/* Steps 1 to 4: from a file name to the lowered program. */
static Lowered *translate(const char *path, Source **src_out, Program **prog_out)
{
    Program *prog = read_program(path, src_out);

    *prog_out = prog;
    check_program(prog);                /* step 3 */
    return lower_program(prog);         /* step 4 */
}

Program *read_program(const char *path, Source **src_out)
{
    const char *decl_path = getenv("JP10_SYSCALLS");
    Source *src, *decl_src;
    TokenList toks, decl_toks;
    Program *prog;

    if (decl_path == NULL || decl_path[0] == '\0')
        decl_path = JP10_SYSCALLS;

    /* The test-only build (chapter 10).  It says so every time, so it can
     * never be left on without notice. */
    {
        const char *test = getenv("JP10_TEST_BUILD");

        if (test != NULL && strcmp(test, "1") == 0) {
            fprintf(stderr, "jp10: note: JP10_TEST_BUILD is set: this is a test build, "
                    "with junk in registers and contract checks\n");
            lower_set_test_build(1);
            test_build = 1;
        }
    }

    /* Step 1 and 2 for the program itself, then for the declarations. */
    src = source_load(path);
    toks = read_tokens(src);
    prog = parse_program(src, &toks);
    if (prog->is_library && !allow_library)
        error_at(path, prog->line, "%s is a library, not a program\n"
                 "A program starts with program NAME and has use %s.  jp10 check and "
                 "jp10 asm take a library.", path, prog->name);

    decl_src = source_load(decl_path);
    decl_toks = read_tokens(decl_src);
    parse_syscalls(prog, &decl_toks);
    load_libraries(prog, path, decl_path);
    if (src_out != NULL)
        *src_out = src;
    return prog;
}

/* Run a shell command; return its exit status, or -1 if it did not run. */
static int run_command(const char *cmd)
{
    int status;

    fflush(stdout);
    fflush(stderr);
    status = system(cmd);
    if (status == -1)
        return -1;
    /*
     * On Linux the status holds the exit code in its second byte, and a
     * signal number in its low seven bits if the program was killed.
     * (sys/wait.h has macros for this, but it is not standard C.)
     */
    if ((status & 0x7F) != 0)
        return 128 + (status & 0x7F);
    return (status >> 8) & 0xFF;
}

/* The program's name: the source path without ".j10". */
static char *output_name(const char *path)
{
    size_t n = strlen(path);

    refuse_folder(path);
    if (n <= 4 || strcmp(path + n - 4, ".j10") != 0)
        error_plain("%s does not end in .j10\nJP10 source files end in .j10.", path);
    if (strchr(path, '\'') != NULL)
        error_plain("the file name %s contains a ' character\n"
                    "Rename the file without it.", path);
    return xstrndup(path, n - 4);
}

/*
 * The words of a description file's "# Made by: jp10 header NAME HEADER
 * [PKG]" line, among its first lines (written by jp10 header): NAME,
 * HEADER and PKG go into WORDS.  Returns how many, or 0 if there is no
 * such line.
 */
static int made_by(const char *path, char **words)
{
    long size;
    char *text = read_file(path, &size), *line, *next;
    int k;

    if (text == NULL)
        error_plain("cannot read %s\nCheck the name.", path);
    for (line = text, k = 0; line != NULL && *line && k < 12; line = next, k++) {
        const char *key = "# Made by: jp10 header ";
        int n = 0;
        char *w;

        next = strchr(line, '\n');
        if (next != NULL)
            *next++ = '\0';
        if (strncmp(line, key, strlen(key)) != 0)
            continue;
        for (w = strtok(line + strlen(key), " \t\r"); w != NULL && n < 4;
             w = strtok(NULL, " \t\r"))
            words[n++] = xstrdup(w);
        return n >= 2 && n <= 3 ? n : 0;
    }
    return 0;
}

/* The "# Made from:" line of a description file: the version it was
 * made from, or NULL. */
static char *made_from(const char *path, int *at)
{
    long size;
    char *text = read_file(path, &size), *line, *next;
    int k;

    for (line = text, k = 0; line != NULL && *line && k < 12; line = next, k++) {
        const char *key = "# Made from: ";

        next = strchr(line, '\n');
        if (next != NULL)
            *next++ = '\0';
        if (strncmp(line, key, strlen(key)) == 0) {
            *at = k + 1;
            return xstrdup(line + strlen(key));
        }
    }
    return NULL;
}

/*
 * Before a program that uses C is linked: every C library its libraries'
 * link lines name must be installed, or one message says which, at the
 * link line.  And a description file jp10 header wrote for another
 * version than the one installed gets a warning, with the command that
 * makes it again (stage 8, after 1.0).
 */
static void check_c_libraries(Program *prog, const char *scratch)
{
    char *cmd;
    int i, k, have_pkg_config = -1;

    for (k = 0; k < prog->nlibs; k++) {
        Program *lib = prog->libs[k];
        char *words[4], *from, *now;
        int nwords, from_line = 1;

        for (i = 0; i < lib->nlinks; i++) {
            const char *link = lib->links[i];

            cmd = xmalloc(strlen(link) + strlen(scratch) + 200);
            if (strncmp(link, "pkg-config ", 11) == 0) {
                if (have_pkg_config < 0)
                    have_pkg_config = run_tool(NULL, "pkg-config",
                                               "exec pkg-config --version > /dev/null 2>&1") == 0;
                if (!have_pkg_config)
                    error_at(lib->src->path, lib->link_lines[i],
                             "pkg-config is not installed, and this line needs it to find the C "
                             "library %s\nInstall pkg-config, and the development package of %s.",
                             link + 11, link + 11);
                sprintf(cmd, "exec pkg-config --exists '%s'", link + 11);
                if (run_tool(NULL, "pkg-config", cmd) != 0)
                    error_at(lib->src->path, lib->link_lines[i],
                             "the C library %s is not installed\nInstall its development package "
                             "(usually named after it, with -dev on Debian and Ubuntu, -devel on "
                             "Fedora).", link + 11);
            } else {
                /* link lib NAME: can gcc link a program with it? */
                sprintf(cmd, "exec gcc -x c - -o '%s' %s > /dev/null 2>&1 << 'END'\n"
                        "int main(void) { return 0; }\nEND\n", scratch, link);
                if (run_tool(NULL, "gcc", cmd) != 0)
                    error_at(lib->src->path, lib->link_lines[i],
                             "the C library %s is not installed\nInstall its development package "
                             "(usually named after it, with -dev on Debian and Ubuntu, -devel on "
                             "Fedora).", strncmp(link, "-l", 2) == 0 ? link + 2 : link);
                remove(scratch);
            }
            free(cmd);
        }

        /* made by jp10 header for another version? */
        nwords = made_by(lib->src->path, words);
        from = nwords >= 2 ? made_from(lib->src->path, &from_line) : NULL;
        if (from == NULL)
            continue;
        now = jp10_library_version(NULL, nwords == 3 ? words[2] : NULL, scratch);
        if (now != NULL && strcmp(now, from) != 0)
            warning_at(lib->src->path, from_line, "this file was made from %s, and %s is installed\n"
                       "Make it again for the version installed: jp10 header --again %s",
                       from, now, lib->src->path);
    }
}

/* Is there a folder at this path?  Standard C has no stat: a folder opens
 * for reading on Linux, but reading it fails. */
static int is_folder(const char *path)
{
    FILE *f = fopen(path, "r");
    int folder;

    if (f == NULL)
        return 0;
    folder = fgetc(f) == EOF && ferror(f);
    fclose(f);
    return folder;
}

/*
 * Did jp10 make the program at this path?  Its symbol table then names a
 * source file that ends in .j10, from the .file line at the top of the .s:
 * so not a script, a text, or what another compiler made.
 */
static int made_by_jp10(const char *path)
{
    long n;
    char *p = read_file(path, &n);
    size_t size = (size_t)n, i, k;
    Elf64_Ehdr eh;
    int made = 0;

    if (p == NULL || n < (long)sizeof eh || memcmp(p, ELFMAG, SELFMAG) != 0
        || p[EI_CLASS] != ELFCLASS64) {
        free(p);
        return 0;
    }
    memcpy(&eh, p, sizeof eh);
    for (i = 0; i < eh.e_shnum && !made; i++) {
        Elf64_Shdr sym, str;
        size_t at = eh.e_shoff + i * sizeof sym;

        if (eh.e_shoff > size || at + sizeof sym > size)
            break;
        memcpy(&sym, p + at, sizeof sym);
        if (sym.sh_type != SHT_SYMTAB || sym.sh_link >= eh.e_shnum)
            continue;
        at = eh.e_shoff + sym.sh_link * sizeof str;
        if (at + sizeof str > size)
            break;
        memcpy(&str, p + at, sizeof str);
        if (sym.sh_offset > size || sym.sh_size > size - sym.sh_offset
            || str.sh_offset > size || str.sh_size > size - str.sh_offset)
            break;
        for (k = 0; k + sizeof(Elf64_Sym) <= sym.sh_size && !made; k += sizeof(Elf64_Sym)) {
            Elf64_Sym one;
            const char *name, *end;

            memcpy(&one, p + sym.sh_offset + k, sizeof one);
            if (ELF64_ST_TYPE(one.st_info) != STT_FILE || one.st_name >= str.sh_size)
                continue;
            name = p + str.sh_offset + one.st_name;
            end = memchr(name, '\0', str.sh_size - one.st_name);
            made = end != NULL && end - name > 4 && memcmp(end - 4, ".j10", 4) == 0;
        }
    }
    free(p);
    return made;
}

/* The program may go to base: nothing is there, or a program jp10 made. */
static void check_output(const char *base, const char *path)
{
    const char *slash = strrchr(base, '/');
    char *folder = xstrdup(base);
    FILE *f;

    if (is_folder(base))
        error_plain("cannot make the program %s: there is a folder of that name\n"
                    "The program goes beside %s, named after it.  Rename the folder, or the "
                    ".j10 file.", shown_path(base), shown_path(path));
    if (slash == NULL)
        strcpy(folder, ".");
    else
        folder[slash == base ? 1 : slash - base] = '\0';
    if (access(folder, W_OK | X_OK) != 0)
        error_plain("cannot write %s\nCheck that you can write to that folder.",
                    shown_path(base));
    free(folder);

    f = fopen(base, "r");
    if (f == NULL && errno == ENOENT)
        return;
    if (f != NULL)
        fclose(f);
    if (f == NULL || !made_by_jp10(base))
        error_plain("cannot make the program %s: there is a file of that name, and jp10 did not "
                    "make it\nThe program goes beside %s, named after it.  Rename that file, or "
                    "delete it if you do not need it.", shown_path(base), shown_path(path));
}

/* The build's own folder, for the .s and the .o, so they are never written
 * over a file beside the source.  It goes on every way out: at the end, at
 * an error (atexit), and when a signal stops jp10. */
static char *work_folder, *work_s, *work_o, *work_check;
/* The program, from when the linker may write it until its line map is there
 * too: it goes as well, so that no program is left without its map. */
static const char *volatile work_program;

/* Only what a signal handler may call. */
static void remove_work(void)
{
    unlink(work_s);
    unlink(work_o);
    unlink(work_check);
    rmdir(work_folder);
    if (work_program != NULL)
        unlink(work_program);
    remove_half_map();
}

static void clear_work(void)
{
    if (work_folder == NULL)
        return;
    remove_work();
    work_folder = NULL;
}

/* For a signal handler. */
static void stop_work(void)
{
    if (work_folder != NULL)
        remove_work();
}

static void make_work(const char *base)
{
    const char *tmp = getenv("TMPDIR"), *slash = strrchr(base, '/');
    const char *name = slash != NULL ? slash + 1 : base;
    char *folder;

    if (tmp == NULL || tmp[0] == '\0')
        tmp = "/tmp";
    folder = join(tmp, "/jp10-build-XXXXXX", "");
    hold_stop_signals(1);
    if (strchr(folder, '\'') != NULL || mkdtemp(folder) == NULL)
        error_plain("cannot make a folder in %s\nCheck that you can write there, or set TMPDIR "
                    "to another folder, without a ' in its name.", tmp);
    work_s = xmalloc(strlen(folder) + strlen(name) + 4);
    sprintf(work_s, "%s/%s.s", folder, name);
    work_o = xmalloc(strlen(folder) + strlen(name) + 4);
    sprintf(work_o, "%s/%s.o", folder, name);
    work_check = xmalloc(strlen(folder) + 10);
    sprintf(work_check, "%s/check", folder);
    work_folder = folder;
    atexit(clear_work);
    catch_stops(stop_work);
    hold_stop_signals(0);
}

/* A tool that is not there, or that a signal ended, is no mistake in the
 * program or in jp10. */
static void check_tool_ran(const char *tool, int status)
{
    if (status == 127)
        error_plain("%s is not installed\nInstall it: %s", tool,
                    strcmp(tool, "gcc") == 0 ? "a program that uses C is linked by it."
                                             : "it is part of binutils.");
    if (status > 128)
        error_plain("%s was stopped before it was done (signal %d)\nBuild the program again.",
                    tool, status - 128);
}

/* Does the program, or a library of its own, have an asm block?  as or ld
 * may then stop at a line far from the mistake. */
static int has_asm(const Lowered *low)
{
    char *lib = folder_of(JP10_SYSCALLS);
    int i, k;

    for (i = 0; i < low->nfuncs; i++) {
        const LFunc *f = &low->funcs[i];

        if (strncmp(low->files[f->file - 1], lib, strlen(lib)) == 0)
            continue;
        for (k = 0; k < f->nsteps; k++)
            if (f->steps[k].kind == L_RAW)
                return 1;
    }
    return 0;
}

/* as refused the .s file: said is what it wrote.  The line it names, or
 * the first of an asm block's, with those around it and where it came from. */
static void as_refused(const Lowered *low, char *said)
{
    const char *see = check_build ? "jp10 asm --check" : "jp10 asm";
    size_t n = strlen(work_s);
    char *at = said, *why = NULL;
    GasPlace place = { NULL, 0, 0, NULL };
    Source *src;
    const char *text;

    while (at != NULL && *at != '\0') {
        char *next = strchr(at, '\n'), *end, *error;
        long line;

        if (next != NULL)
            *next++ = '\0';
        if (strncmp(at, work_s, n) == 0 && at[n] == ':'
            && (line = strtol(at + n + 1, &end, 10)) > 0
            && (error = strstr(end, "Error: ")) != NULL) {
            GasPlace p = gas_place(low, (int)line);

            if (p.around != NULL && (why == NULL || (p.asm_line > 0 && place.asm_line == 0))) {
                place = p;
                why = error + 7;
            }
        }
        at = next;
    }
    if (why == NULL)
        error_plain("as could not assemble the program: %.900s\nThis is a bug in jp10%s; "
                    "%s %s shows all of it.", said,
                    has_asm(low) ? ", unless an asm block led to it" : "", see,
                    shown_path(low->path));
    if (place.asm_line > 0)
        error_at(place.path, place.line, "as could not assemble this line: %.300s\n%s\n"
                 "The mistake is in the asm block on line %d.", why, place.around,
                 place.asm_line);
    if (place.path == NULL)
        error_plain("as could not assemble this line: %.300s\n%s\n"
                    "This is a bug in jp10%s; %s %s shows all of it.", why, place.around,
                    has_asm(low) ? ", unless an asm block led to it" : "", see,
                    shown_path(low->path));
    src = source_load(place.path);
    text = place.line <= src->nlines ? src->lines[place.line - 1] : "";
    text += strspn(text, " \t");
    error_plain("as could not assemble this line: %.300s\n%s\nIt came from %s:%d: %.200s\n"
                "This is a bug in jp10%s; %s %s shows all of it.", why, place.around,
                shown_path(place.path), place.line, text,
                has_asm(low) ? ", unless an asm block led to it" : "", see,
                shown_path(place.path));
}

/* The program and its line map are both there. */
static void all_written(void)
{
    work_program = NULL;
}

/* The old program and its line map go together, before the linker starts:
 * whatever happens from here on, neither is left without the other.  The
 * program goes first, as a map alone does no harm. */
static void clear_old(const char *base, const char *map)
{
    struct stat st;

    hold_stop_signals(1);
    if (unlink(base) != 0 && errno != ENOENT && lstat(map, &st) == 0)
        error_plain("cannot write %s\nCheck that you can write to that folder.", shown_path(map));
    work_program = base;
    clear_map(map);
    hold_stop_signals(0);
}

/* Translate, assemble and link.  Returns the program's path. */
static char *build(const char *path, Program **prog_out)
{
    Program *prog = read_program(path, NULL);
    Lowered *low;
    char *base = output_name(path);
    char *map = join(base, ".jplmap", "");
    size_t n = strlen(base);
    char *s_file, *o_file, *cmd;
    int status;
    FILE *f;

    *prog_out = prog;
    check_program(prog);                /* step 3 */
    check_output(base, path);
    check_map(map, path);
    low = lower_program(prog);          /* step 4 */
    make_work(base);
    if (low->uses_c)
        check_c_libraries(prog, work_check);
    s_file = work_s;
    o_file = work_o;
    n += strlen(s_file) + strlen(o_file) + strlen(work_check);
    cmd = xmalloc(n + 100);

    f = fopen(s_file, "w");
    if (f == NULL)
        error_plain("cannot write %s\nCheck that you can write to that folder.", s_file);
    write_gas(f, low);                  /* step 5 */
    if (ferror(f) | fclose(f))
        error_plain("cannot write %s\nCheck that the disk is not full.", s_file);

    /*
     * No -g for as: the .loc lines already say which source line each
     * instruction came from, and -g would point gdb at the .s file.
     * LC_ALL: its messages are read below.
     */
    sprintf(cmd, "LC_ALL=C; export LC_ALL; exec as --64 -o '%s' '%s' 2> '%s'", o_file, s_file,
            work_check);
    status = run_tool(NULL, "as", cmd);
    {
        long size;
        char *said = read_file(work_check, &size);

        check_tool_ran("as", status);
        if (status != 0)
            as_refused(low, said != NULL ? said : xstrdup(""));
        if (said != NULL)
            fputs(said, stderr);        /* its warnings */
        free(said);
    }

    clear_old(base, map);
    if (!low->uses_c) {
        sprintf(cmd, "exec ld --build-id=sha1 -e start -o '%s' '%s'", base, o_file);
        status = run_tool(NULL, "ld", cmd);
        check_tool_ran("ld", status);
        if (status != 0)
            error_plain(has_asm(low)
                        ? "ld could not link the program\nIts message above names what is missing.  "
                          "If an asm block uses that, the mistake is there; if not, this is a bug "
                          "in jp10.  jp10 asm %s shows all of it."
                        : "ld could not link the program\nThis is a bug in jp10; jp10 asm %s shows "
                          "all of it.", shown_path(path));
    } else {
        /* A program that uses C (chapter 9): gcc links it with the C
         * library and the libraries its link lines name.  -no-pie keeps
         * the program at its fixed low addresses. */
        size_t size = n + 100;
        int i;

        for (i = 0; i < low->nlinks; i++)
            size += strlen(low->links[i]) + 40;
        cmd = xrealloc(cmd, size);
        sprintf(cmd, "exec gcc -no-pie -Wl,--build-id=sha1 -o '%s' '%s'", base, o_file);
        for (i = 0; i < low->nlinks; i++) {
            if (strncmp(low->links[i], "pkg-config ", 11) == 0) {
                sprintf(cmd + strlen(cmd), " $(pkg-config --libs '%s')", low->links[i] + 11);
            } else {
                sprintf(cmd + strlen(cmd), " '%s'", low->links[i]);
            }
        }
        status = run_tool(NULL, "gcc", cmd);
        check_tool_ran("gcc", status);
        if (status != 0)
            error_plain("gcc could not link the program\nCheck that the C libraries the link "
                        "lines name are installed.");
    }
    write_map(map, base, o_file, low, check_build ? test_build ? "check test" : "check"
                                      : test_build ? "test" : "plain", all_written);

    clear_work();
    free(map);
    free(cmd);
    return base;
}

static void regs_probe(const char *path, Source *src, char *line);

/* jp10 regs --probes FILE: see the head of this file */
static void regs_probes(const char *path)
{
    Source *src;
    char line[4096];

    allow_library = 1;
    {
        /* the file and its libraries, read and checked once: each copy
         * below finds the libraries already read */
        Program *prog = read_program(path, NULL);

        check_program(prog);
    }
    src = source_load(path);
    /* every probe read before the first copy runs: a copy that stops at
     * an error leaves through exit, which would move the standard input
     * the two processes share back to where its own buffer stood */
    {
        char **all = NULL;
        int nall = 0, q;

        while (fgets(line, sizeof line, stdin) != NULL) {
            all = xrealloc(all, sizeof *all * (size_t)(nall + 1));
            all[nall++] = xstrdup(line);
        }
        for (q = 0; q < nall; q++)
            regs_probe(path, src, all[q]);
    }
}

/* One probe of jp10 regs --probes: "LINE<tab>TEXT" */
static void regs_probe(const char *path, Source *src, char *line)
{
    {
        char *tab = strchr(line, '\t'), *text, want[1200], out[8192];
        size_t before = 0, n = 0;
        int at, k, fd[2], status;
        ssize_t got;
        pid_t pid;

        if (tab == NULL)
            error_plain("jp10 regs --probes: a line without a tab on standard input\n"
                        "Write each as: LINE<tab>TEXT");
        at = atoi(line);
        if (at < 1 || at > src->nlines + 1)
            error_plain("jp10 regs --probes: %d is not a line of %s", at, path);
        tab++;
        tab[strcspn(tab, "\n")] = '\0';
        /* the copy: the lines before AT, the text, then the rest */
        for (k = 0; k < at - 1; k++)
            before += strlen(src->lines[k]) + 1;
        text = xmalloc(src->size + strlen(tab) + 2);
        memcpy(text, src->text, before < src->size ? before : src->size);
        n = before < src->size ? before : src->size;
        if (n > 0 && text[n - 1] != '\n')
            text[n++] = '\n';
        memcpy(text + n, tab, strlen(tab));
        n += strlen(tab);
        text[n++] = '\n';
        if (before < src->size) {
            memcpy(text + n, src->text + before, src->size - before);
            n += src->size - before;
        }
        text[n] = '\0';
        fflush(stdout);
        fflush(stderr);
        if (pipe(fd) != 0)
            error_plain("jp10 regs --probes: cannot make a pipe for a copy");
        pid = fork();
        if (pid < 0)
            error_plain("jp10 regs --probes: cannot start a process for a copy");
        if (pid == 0) {
            Program *copy;

            close(fd[0]);
            dup2(fd[1], 2);
            source_use_text(path, text);
            copy = read_program(path, NULL);
            check_program(copy);
            fflush(stderr);
            _exit(0);
        }
        close(fd[1]);
        n = 0;
        while ((got = read(fd[0], out + n, sizeof out - 1 - n)) > 0)
            n += (size_t)got;
        out[n] = '\0';
        while ((got = read(fd[0], want, sizeof want)) > 0)
            ;                               /* the rest, unread */
        close(fd[0]);
        /* 0 is accepted and 1 refused: a copy that ends in any other way was not checked */
        if (waitpid(pid, &status, 0) != pid || !WIFEXITED(status) || WEXITSTATUS(status) > 1)
            error_plain("jp10 regs --probes: the copy with \"%s\" at line %d was not checked to its end",
                        tab, at);
        free(text);
        snprintf(want, sizeof want, "%s:%d: error:", path, at);
        printf("%d\t%s\n", at, strstr(out, want) != NULL ? "refused" : "accepted");
    }
}

/* jp10 header --again: the new file, until it is in the old one's place */
static const char *half_again;

static void remove_half_again(void)
{
    if (half_again != NULL)
        remove(half_again);
}

static void usage(void)
{
    fputs("usage: jp10 build FILE   translate, assemble and link\n"
          "       jp10 run FILE     build, then run; arguments after FILE go to it\n"
          "       jp10 asm FILE     show each source line with its assembly\n"
          "       jp10 check FILE   report mistakes without building\n"
          "       for the editor: jp10 regs FILE [LINE], jp10 names FILE,\n"
          "       jp10 where FILE LINE NAME\n"
          "       jp10 header NAME HEADER [PKG]   a description file for a C library\n"
          "       jp10 header --again FILE        that file again, for the version installed\n"
          "       jp10 users [--check] NAME [FOLDER ...]   where a library's public NAME is used\n"
          "       jp10 public LIBRARY                      a library's public declarations\n"
          "       jp10 notes FILE                         what the program has and does not need\n"
          "       jp10 upgrade FILE                       write ask for the system calls in it\n"
          "       jp10 asks [--check] FILE                all a program may ask the kernel for\n"
          "       jp10 instructions                       the words of JP10, for programs to read\n"
          "       jp10 learn FILE.c [NAME] [-- OPTIONS]  each C function as gcc compiled\n"
          "                         it, in JP10; OPTIONS go to gcc\n"
          "       jp10 --version    which JP10 this is\n"
          "       build, run and asm take --check before FILE: tests while it runs\n"
          "       This is jp10-seed, the translator in C: it is there to build jp10.\n",
          stderr);
    exit(2);
}

int main(int argc, char **argv)
{
    const char *cmd, *path;

    int first_arg;      /* run: where the program's own arguments start */

    hear_of_children();                 /* before any process is started */
    watch_output();

    /* What a new version may change: the promise, in chapter 11. */
    if (argc == 2 && strcmp(argv[1], "--version") == 0) {
        puts("JP10 2.1-dev");
        return 0;
    }

    /* jp10 learn FILE.c [NAME]: C as gcc compiled it, in JP10 (after stage 9) */
    if (argc >= 2 && strcmp(argv[1], "learn") == 0)
        return learn_main(argc, argv);

    /* jp10 regs --probes FILE: many copies of FILE, each with one line put
     * in, checked in one run (for tests/tools/regsagree) */
    if (argc == 4 && strcmp(argv[1], "regs") == 0 && strcmp(argv[2], "--probes") == 0) {
        regs_probes(argv[3]);
        return 0;
    }
    /* jp10 regs [--text] FILE [LINE] (stage 6): without LINE, every line */
    if (argc >= 2 && strcmp(argv[1], "regs") == 0) {
        int text = argc >= 3 && strcmp(argv[2], "--text") == 0;
        int at = text ? 3 : 2;      /* where FILE is */
        long line = 0;

        if (argc != at + 1 && argc != at + 2)
            usage();
        path = argv[at];
        if (argc == at + 2) {
            char *end;

            line = strtol(argv[at + 1], &end, 10);
            if (*end != '\0' || line < 1)
                error_plain("%s is not a line number\nWrite it as: jp10 regs FILE 12",
                            argv[at + 1]);
        }
        free(output_name(path));
        if (text)
            source_use_stdin(path);
        regs_request((int)line);
        allow_library = 1;
        {
            Program *prog = read_program(path, NULL);

            regs_set_top(prog);
            check_program(prog);
            /* every library it ends up with, and where it was read from
             * (stage 7): the editor runs a term program in a terminal */
            {
                int k;

                for (k = 0; k < prog->nlibs; k++)
                    printf("use\t%s\t%s\n", prog->libs[k]->name, prog->libs[k]->src->path);
            }
            /* where the debugger finds the numbers, then the lines */
            regs_places(prog, lower_program(prog), stdout);
            regs_report(prog, stdout);
        }
        return 0;
    }
    /* jp10 header NAME HEADER [PKG] (stage 8) */
    if (argc >= 2 && strcmp(argv[1], "header") == 0) {
        const char *decl_path = getenv("JP10_SYSCALLS");

        if (decl_path == NULL || decl_path[0] == '\0')
            decl_path = JP10_SYSCALLS;
        /* jp10 header --again FILE: the file again, for the version
         * installed, from its "# Made by:" line */
        if (argc == 4 && strcmp(argv[2], "--again") == 0) {
            char *words[4], *tmp;
            int nwords = made_by(argv[3], words), fd;

            if (nwords < 2)
                error_plain("%s was not written by jp10 header\nIt has no \"# Made by: jp10 "
                            "header ...\" line near its top, so there is nothing to make again.",
                            argv[3]);
            /* under a name of its own, so that no file of the user's is touched */
            fd = file_beside(argv[3], 0666, &tmp);
            if (fd >= 0) {
                half_again = tmp;
                atexit(remove_half_again);
            }
            if (fd < 0 || dup2(fd, 1) < 0)
                error_plain("cannot write %s\nCheck that you can write to that folder.", argv[3]);
            close(fd);
            jp10_header(words[0], words[1], nwords == 3 ? words[2] : NULL, decl_path);
            output_done();
            if ((ferror(stdout) | fclose(stdout)) || rename(tmp, argv[3]) != 0) {
                remove(tmp);
                error_plain("cannot write %s\nCheck that you can write to that folder.", argv[3]);
            }
            half_written(NULL);
            half_again = NULL;
            return 0;
        }
        if (argc != 4 && argc != 5)
            usage();
        jp10_header(argv[2], argv[3], argc == 5 ? argv[4] : NULL, decl_path);
        return 0;
    }
    /* jp10 users [--check] NAME [FOLDER ...] (stage 9): never edits */
    if (argc >= 2 && strcmp(argv[1], "users") == 0) {
        char *lib = folder_of(JP10_SYSCALLS);

        set_builtin_dir(lib);
        jp10_users(argc, argv, argv[0], lib);
        return 0;
    }
    /* jp10 public LIBRARY (stage 9): its public declarations, one to a
     * line, and the notes in its Changes banner */
    if (argc == 3 && strcmp(argv[1], "public") == 0) {
        Program *prog;

        free(output_name(argv[2]));
        allow_library = 1;
        prog = read_program(argv[2], NULL);
        if (!prog->is_library)
            error_plain("%s is a program, not a library\n"
                        "jp10 public lists what a library makes public.", shown_path(argv[2]));
        check_program(prog);
        public_report(prog, stdout);
        change_notes(argv[2], NULL, stdout);
        return 0;
    }
    /* jp10 instructions (2.0): what jp10 knows of its words */
    if (argc >= 2 && strcmp(argv[1], "instructions") == 0) {
        if (argc != 2)
            usage();
        instructions_report(stdout);
        output_done();
        if (fflush(stdout) != 0 || ferror(stdout))
            error_plain("cannot write the instructions\nCheck that the disk is not full.");
        return 0;
    }
    /* jp10 names FILE (stage 6) */
    if (argc == 3 && strcmp(argv[1], "names") == 0) {
        free(output_name(argv[2]));
        names_report(read_program(argv[2], NULL), stdout);
        return 0;
    }
    /* jp10 where [--text] FILE LINE NAME (stage 6) */
    if (argc >= 2 && strcmp(argv[1], "where") == 0) {
        int text = argc == 6 && strcmp(argv[2], "--text") == 0;
        int at = text ? 3 : 2;
        char *end;
        long line;

        if (argc != at + 3)
            usage();
        line = strtol(argv[at + 1], &end, 10);
        if (*end != '\0' || line < 1)
            error_plain("%s is not a line number\nWrite it as: jp10 where FILE 12 NAME",
                        argv[at + 1]);
        free(output_name(argv[at]));
        if (text)
            source_use_stdin(argv[at]);
        where_report(read_program(argv[at], NULL), (int)line, argv[at + 2], stdout);
        return 0;
    }
    /* jp10 asm --text FILE (stage 6) */
    if (argc == 4 && strcmp(argv[1], "asm") == 0 && strcmp(argv[2], "--text") == 0) {
        Program *prog;
        Source *src;
        Lowered *low;

        free(output_name(argv[3]));
        source_use_stdin(argv[3]);
        allow_library = 1;
        low = translate(argv[3], &src, &prog);
        write_listing(stdout, low, src);
        asm_note(prog);
        return 0;
    }

    if (argc >= 4 && strcmp(argv[2], "--check") == 0) {
        cmd = argv[1];
        path = argv[3];
        first_arg = 4;
        if (strcmp(cmd, "build") != 0 && strcmp(cmd, "run") != 0 && strcmp(cmd, "asm") != 0
            && strcmp(cmd, "asks") != 0)
            error_plain("--check works with build, run, asm and asks, not %s\n"
                        "Write it as: jp10 build --check FILE", cmd);
        lower_set_check(1);
        check_build = 1;
    } else if (argc >= 3) {
        cmd = argv[1];
        path = argv[2];
        first_arg = 3;
    } else {
        usage();
        return 2;
    }
    if (argc > first_arg && strcmp(cmd, "run") != 0)
        usage();
    free(output_name(path));    /* refuses a name not ending in .j10 */

    /* check and asm take a library too (stage 7); build and run do not */
    if (strcmp(cmd, "check") == 0) {
        Program *prog;

        allow_library = 1;
        translate(path, NULL, &prog);
        asm_note(prog);
        return 0;
    }

    /* What the program has and does not need: when nothing is wrong in it. */
    if (strcmp(cmd, "notes") == 0) {
        Program *prog;

        allow_library = 1;
        prog = read_program(path, NULL);
        quiet_warnings();
        check_program(prog);
        lower_program(prog);
        notes_report(prog, stdout);
        return 0;
    }

    if (strcmp(cmd, "upgrade") == 0) {
        allow_library = 1;
        upgrade_file(path);
        return 0;
    }

    /* All a program may ask the kernel for, as it is built with these words */
    if (strcmp(cmd, "asks") == 0) {
        Program *prog;

        allow_library = 1;
        prog = read_program(path, NULL);
        quiet_warnings();
        check_program(prog);
        asks_report(prog, lower_program(prog), stdout);
        return 0;
    }

    if (strcmp(cmd, "asm") == 0) {
        Program *prog;
        Source *src;
        Lowered *low;

        allow_library = 1;
        low = translate(path, &src, &prog);

        write_listing(stdout, low, src);
        asm_note(prog);
        return 0;
    }

    if (strcmp(cmd, "build") == 0) {
        Program *prog;
        int n;

        build(path, &prog);
        n = notes_report(prog, NULL);
        if (n > 0)
            fprintf(stderr, "%d note%s\n", n, n == 1 ? "" : "s");
        asm_note(prog);
        return 0;
    }

    if (strcmp(cmd, "run") == 0) {
        Program *built;
        char *prog = build(path, &built);
        size_t size = strlen(prog) + 10;
        char *line;
        int status, i;

        for (i = first_arg; i < argc; i++)
            size += 4 * strlen(argv[i]) + 3;
        line = xmalloc(size);
        /* A name without a / would be looked up in PATH, not here. */
        sprintf(line, strchr(prog, '/') != NULL ? "'%s'" : "'./%s'", prog);
        /* Each argument in single quotes, a ' in it written as '\'' */
        for (i = first_arg; i < argc; i++) {
            const char *c;
            char *end = line + strlen(line);

            *end++ = ' ';
            *end++ = '\'';
            for (c = argv[i]; *c != '\0'; c++) {
                if (*c == '\'') {
                    memcpy(end, "'\\''", 4);
                    end += 4;
                } else {
                    *end++ = *c;
                }
            }
            *end++ = '\'';
            *end = '\0';
        }
        asm_note(built);
        status = run_command(line);
        if (status < 0)
            error_plain("could not run %s\nCheck that the file was built.", prog);
        return status;
    }

    usage();
    return 2;
}

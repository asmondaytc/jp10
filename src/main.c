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
 *
 * regs and asm take --text before FILE: the text comes from standard
 * input instead of the file, so the editor can ask about unsaved text.
 *
 * build, run and asm also take --check before the file: array limits,
 * signed overflow and shift counts are then tested while the program
 * runs (chapter 6).
 *
 * The five steps run in order: read, parse, check, lower, write.  Then
 * "as" and "ld" turn the .s file into a program.
 *
 * The system calls are declared in one file that comes with JP10.  Its
 * path is built in by the Makefile (JP10_SYSCALLS), and the environment
 * variable of the same name can point somewhere else; the tests use
 * that to try broken declaration files.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "jp10.h"

#ifndef JP10_SYSCALLS
#define JP10_SYSCALLS "lib/syscalls.j10"
#endif

/* The libraries JP10 has, and those that come later (chapter 11). */
static const char *const libraries[] = { "print", "strings", NULL };
static const struct { const char *name; int stage; } later_libraries[] = {
    { "term", 7 }, { "arena", 7 }, { "heap", 7 }, { "ncurses", 9 }, { "sdl2", 10 },
    { "gtk3", 11 }, { NULL, 0 }
};

/*
 * Read the libraries a program uses (chapter 5).  They live beside the
 * built-in syscalls.j10, in the folder the Makefile builds in, even when
 * JP10_SYSCALLS points somewhere else.
 */
static void load_libraries(Program *prog, const char *decl_path)
{
    int i, k;

    for (i = 0; i < prog->nuses; i++) {
        const char *name = prog->uses[i];
        const char *slash = strrchr(JP10_SYSCALLS, '/');
        size_t dir = slash != NULL ? (size_t)(slash - JP10_SYSCALLS + 1) : 0;
        char *path = xmalloc(dir + strlen(name) + 8);
        Source *src, *dsrc;
        TokenList toks, dtoks;
        Program *lib;
        int known = 0;

        for (k = 0; later_libraries[k].name != NULL; k++)
            if (strcmp(later_libraries[k].name, name) == 0)
                error_at(prog->src->path, prog->use_lines[i], "the %s library is not "
                         "supported yet\nIt comes in stage %d.", name,
                         later_libraries[k].stage);
        for (k = 0; libraries[k] != NULL; k++)
            if (strcmp(libraries[k], name) == 0)
                known = 1;
        if (!known)
            error_at(prog->src->path, prog->use_lines[i], "there is no library named %s\n"
                     "The libraries are: print, strings.", name);

        memcpy(path, JP10_SYSCALLS, dir);
        sprintf(path + dir, "%s.j10", name);
        src = source_load(path);
        toks = read_tokens(src);
        lib = parse_program(src, &toks);
        if (!lib->is_library || strcmp(lib->name, name) != 0)
            error_at(path, lib->line, "this file must start with: library %s\n"
                     "It is the %s library.", name, name);

        /* A library has the system calls too. */
        dsrc = source_load(decl_path);
        dtoks = read_tokens(dsrc);
        parse_syscalls(lib, &dtoks);

        prog->libs = xrealloc(prog->libs, (size_t)(prog->nlibs + 1) * sizeof *prog->libs);
        prog->libs[prog->nlibs++] = lib;
    }
}

/* Steps 1 and 2, with the declarations file and the libraries. */
static Program *read_program(const char *path, Source **src_out);

/* jp10 regs reads a library file too (stage 6): the debugger stops in
 * libraries. */
static int allow_library = 0;

/* Steps 1 to 4: from a file name to the lowered program. */
static Lowered *translate(const char *path, Source **src_out)
{
    Program *prog = read_program(path, src_out);

    check_program(prog);                /* step 3 */
    return lower_program(prog);         /* step 4 */
}

static Program *read_program(const char *path, Source **src_out)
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
        }
    }

    /* Step 1 and 2 for the program itself, then for the declarations. */
    src = source_load(path);
    toks = read_tokens(src);
    prog = parse_program(src, &toks);
    if (prog->is_library && !allow_library)
        error_at(path, prog->line, "%s is a library, not a program\n"
                 "A program starts with program NAME and has use %s.", path, prog->name);

    decl_src = source_load(decl_path);
    decl_toks = read_tokens(decl_src);
    parse_syscalls(prog, &decl_toks);
    load_libraries(prog, decl_path);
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

    if (n <= 4 || strcmp(path + n - 4, ".j10") != 0)
        error_plain("%s does not end in .j10\nJP10 source files end in .j10.", path);
    if (strchr(path, '\'') != NULL)
        error_plain("the file name %s contains a ' character\n"
                    "Rename the file without it.", path);
    return xstrndup(path, n - 4);
}

/* Translate, assemble and link.  Returns the program's path. */
static char *build(const char *path)
{
    Lowered *low = translate(path, NULL);
    char *base = output_name(path);
    size_t n = strlen(base);
    char *s_file = xmalloc(n + 3), *o_file = xmalloc(n + 3);
    char *cmd = xmalloc(3 * n + 100);
    FILE *f;

    sprintf(s_file, "%s.s", base);
    sprintf(o_file, "%s.o", base);

    f = fopen(s_file, "w");
    if (f == NULL)
        error_plain("cannot write %s\nCheck that you can write to that folder.", s_file);
    write_gas(f, low);                  /* step 5 */
    if (fclose(f) != 0)
        error_plain("cannot write %s\nCheck that the disk is not full.", s_file);

    /*
     * No -g for as: the .loc lines already say which source line each
     * instruction came from, and -g would point gdb at the .s file.
     */
    sprintf(cmd, "as --64 -o '%s' '%s'", o_file, s_file);
    if (run_command(cmd) != 0)
        error_plain("as could not assemble %s\nThis is a bug in jp10.  "
                    "The file has been kept, so you can look at it.", s_file);

    sprintf(cmd, "ld -e start -o '%s' '%s'", base, o_file);
    if (run_command(cmd) != 0)
        error_plain("ld could not link %s\nThis is a bug in jp10.  "
                    "The files have been kept, so you can look at them.", o_file);

    remove(s_file);
    remove(o_file);
    free(s_file);
    free(o_file);
    free(cmd);
    return base;
}

static void usage(void)
{
    fputs("usage: jp10 build FILE   translate, assemble and link\n"
          "       jp10 run FILE     build, then run; arguments after FILE go to it\n"
          "       jp10 asm FILE     show each source line with its assembly\n"
          "       jp10 check FILE   report mistakes without building\n"
          "       for the editor: jp10 regs FILE [LINE], jp10 names FILE,\n"
          "       jp10 where FILE LINE NAME\n"
          "       build, run and asm take --check before FILE: tests while it runs\n",
          stderr);
    exit(2);
}

int main(int argc, char **argv)
{
    const char *cmd, *path;

    int first_arg;      /* run: where the program's own arguments start */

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
            /* where the debugger finds the numbers, then the lines */
            regs_places(prog, lower_program(prog), stdout);
            regs_report(prog, stdout);
        }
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
        Source *src;
        Lowered *low;

        free(output_name(argv[3]));
        source_use_stdin(argv[3]);
        low = translate(argv[3], &src);
        write_listing(stdout, low, src);
        return 0;
    }

    if (argc >= 4 && strcmp(argv[2], "--check") == 0) {
        cmd = argv[1];
        path = argv[3];
        first_arg = 4;
        if (strcmp(cmd, "build") != 0 && strcmp(cmd, "run") != 0 && strcmp(cmd, "asm") != 0)
            error_plain("--check works with build, run and asm, not %s\n"
                        "Write it as: jp10 build --check FILE", cmd);
        lower_set_check(1);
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

    if (strcmp(cmd, "check") == 0) {
        translate(path, NULL);
        return 0;
    }

    if (strcmp(cmd, "asm") == 0) {
        Source *src;
        Lowered *low = translate(path, &src);

        write_listing(stdout, low, src);
        return 0;
    }

    if (strcmp(cmd, "build") == 0) {
        build(path);
        return 0;
    }

    if (strcmp(cmd, "run") == 0) {
        char *prog = build(path);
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
        status = run_command(line);
        if (status < 0)
            error_plain("could not run %s\nCheck that the file was built.", prog);
        return status;
    }

    usage();
    return 2;
}

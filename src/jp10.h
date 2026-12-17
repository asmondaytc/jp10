/*
 * jp10.h - the types shared by the five steps of the JP10 translator.
 *
 * The translator runs in five steps, each in its own file:
 *
 *   read.c   source text      -> list of tokens
 *   parse.c  list of tokens   -> Program (a tree)
 *   check.c  Program          -> the same Program, with every call resolved
 *   lower.c  checked Program  -> Lowered (simple steps such as "load this
 *                                constant into that register")
 *   write.c  Lowered          -> GAS text, or the listing for "jp10 asm"
 *
 * Each step only uses what the step before it produced.  Only write.c
 * knows how GAS spells things, so changing assembler means replacing
 * write.c and nothing else.
 *
 * common.c holds the small helpers every step uses: error messages,
 * memory, and the table of register names.
 */
#ifndef JP10_H
#define JP10_H

#include <stdio.h>
#include <stddef.h>

/* ------------------------------------------------------------------ */
/* common.c                                                           */
/* ------------------------------------------------------------------ */

/*
 * Report an error in a source file and stop with exit status 1.
 *
 * The text made from fmt holds the message, then a newline, then one or
 * more lines that say what to do next.  It is printed as
 *
 *     file:line: error: message
 *         what to do next
 *
 * The translator never tries to carry on or to repair the code.
 */
void error_at(const char *file, int line, const char *fmt, ...);

/* An error that belongs to no source line, such as a missing file. */
void error_plain(const char *fmt, ...);

/* malloc, realloc and strdup that stop the program if memory runs out. */
void *xmalloc(size_t size);
void *xrealloc(void *old, size_t size);
char *xstrdup(const char *s);
char *xstrndup(const char *s, size_t n);

/*
 * The 64-bit general registers, by their JP10 names (rax, rdi, r11 ...).
 * These names are part of the language: they appear in declarations.
 * How GAS spells them (%rax, %edi ...) is only known by write.c.
 */
typedef enum {
    REG_NONE = -1,
    RAX, RBX, RCX, RDX, RSI, RDI, RBP, RSP,
    R8, R9, R10, R11, R12, R13, R14, R15,
    REG_COUNT
} Reg;

extern const char *const reg_names[REG_COUNT];

/* Find a register by name; REG_NONE if the word is not a register. */
Reg reg_lookup(const char *name);

/* ------------------------------------------------------------------ */
/* read.c - step 1                                                    */
/* ------------------------------------------------------------------ */

/* A whole source file, kept so "jp10 asm" can show its lines. */
typedef struct {
    const char *path;   /* the path as it was given */
    char *text;         /* the whole file, ending with a zero byte */
    size_t size;        /* bytes in the file, not counting that zero */
    int nlines;
    char **lines;       /* lines[0] is line 1, without its newline */
} Source;

typedef enum {
    T_WORD,     /* a name or keyword: start, call, write, i64, rdi ... */
    T_NUMBER,   /* a whole number written in decimal */
    T_STRING,   /* "..." with its escapes already worked out */
    T_PUNCT,    /* one character: ( ) { } , : = . * - and so on */
    T_NEWLINE,  /* the end of a line */
    T_EOF       /* the end of the file */
} TokenKind;

typedef struct {
    TokenKind kind;
    int line;
    char *text;                 /* the word, digits or character */
    unsigned long long value;   /* T_NUMBER: its value */
    char *bytes;                /* T_STRING: the bytes, after escapes */
    int len;                    /* T_STRING: how many bytes */
} Token;

typedef struct {
    const char *path;
    Token *tok;
    int count;
} TokenList;

Source *source_load(const char *path);
TokenList read_tokens(const Source *src);

/* ------------------------------------------------------------------ */
/* parse.c - step 2                                                   */
/* ------------------------------------------------------------------ */

/* A type: a number type such as i32, or a pointer such as *u8. */
typedef struct Type {
    char letter;        /* 'i', 'u' or 'f' for a number, '*' for a pointer */
    int bits;           /* 8, 16, 32 or 64; a pointer is 64 */
    int reads;          /* pointer marked "reads": never written through */
    struct Type *to;    /* pointer: what it points to */
} Type;

/* One parameter of a system call: rdi fd: i32
 *
 * A length can be marked as the length of an earlier text pointer:
 *     rsi buf: reads *u8, rdx len: i64 = buf.len
 * Then a call may leave it out when it passes a string for buf. */
typedef struct {
    Reg reg;
    char *name;
    Type *type;
    int line;
    int length_of;      /* index of the pointer it is the .len of, or -1 */
} Param;

#define MAX_PARAMS 6    /* Linux passes at most six system call arguments */

/* One system call from the declarations file, as in chapter 5:
 *
 *   syscall 1 write(rdi fd: i32, rsi buf: reads *u8, rdx len: i64 = buf.len)
 *       returns rax i64
 *       changes rcx, r11
 */
typedef struct {
    const char *file;           /* the declarations file */
    int line;
    char *name;
    unsigned long long number;  /* the system call number */
    Param params[MAX_PARAMS];
    int nparams;
    int has_result;
    int never_returns;          /* "returns never", as exit is declared */
    Reg result_reg;
    Type *result_type;
    Reg changes[REG_COUNT];
    int nchanges;
} SysDecl;

/* An entry of the text section: usage = "usage: count FILE" */
typedef struct {
    char *name;
    int line;
    char *bytes;
    int len;            /* not counting the zero byte stored after it */
} TextEntry;

/* An argument as written in a call. */
typedef enum {
    A_NUMBER,   /* 1, -1 */
    A_STRING,   /* "Hello World\n" */
    A_NAME,     /* usage */
    A_LEN       /* usage.len */
} ArgKind;

typedef struct {
    ArgKind kind;
    int negative;               /* A_NUMBER: written with a minus sign */
    unsigned long long value;   /* A_NUMBER: the number without its sign */
    char *bytes;                /* A_STRING */
    int len;                    /* A_STRING */
    char *name;                 /* A_NAME and A_LEN */
} Arg;

/*
 * The value that goes into one parameter of a call.  check.c works these
 * out from the arguments, because one string can fill two parameters.
 */
typedef enum {
    V_NUMBER,   /* a constant */
    V_TEXT,     /* the address of an entry in the text section */
    V_INLINE    /* the address of a string written in the call */
} ValueKind;

typedef struct {
    ValueKind kind;
    int negative;               /* V_NUMBER */
    unsigned long long value;   /* V_NUMBER, without its sign */
    TextEntry *text;            /* V_TEXT */
    Arg *arg;                   /* V_INLINE: the A_STRING argument */
} Value;

#define MAX_ARGS 16     /* more than any call could use; checked in parse.c */

/* One statement.  In stage 1 the only statement is "call name(args)". */
typedef struct {
    int line;
    char *callee;
    Arg args[MAX_ARGS];
    int nargs;

    /* Filled in by check.c: */
    SysDecl *decl;
    Value values[MAX_PARAMS];   /* one for each parameter of decl */
} Stmt;

/* A function body in the code section: function start { ... } */
typedef struct {
    char *name;
    int line;           /* the line of "function name {" */
    int end_line;       /* the line of the closing } */
    Stmt *stmts;
    int nstmts;
} FuncDef;

/* A declaration in the functions section.  Stage 1 only has start(). */
typedef struct {
    char *name;
    int line;
} FuncDecl;

typedef struct {
    const Source *src;
    char *name;                 /* from "program name" */
    int line;

    int functions_line;         /* 0 if there is no functions section */
    int code_line;              /* 0 if there is no code section */

    TextEntry *texts;
    int ntexts;
    FuncDecl *decls;
    int ndecls;
    FuncDef *funcs;
    int nfuncs;

    SysDecl *sys;               /* from the declarations file */
    int nsys;
} Program;

Program *parse_program(const Source *src, const TokenList *toks);
void parse_syscalls(Program *prog, const TokenList *toks);

/* ------------------------------------------------------------------ */
/* check.c - step 3                                                   */
/* ------------------------------------------------------------------ */

void check_program(Program *prog);

/* ------------------------------------------------------------------ */
/* lower.c - step 4                                                   */
/* ------------------------------------------------------------------ */

typedef enum {
    L_LOAD_NUMBER,  /* put a constant into a register */
    L_LOAD_ADDRESS, /* put the address of a data item into a register */
    L_SYSCALL       /* make the system call */
} StepKind;

typedef struct {
    StepKind kind;
    int line;                   /* the source line it came from */
    Reg reg;                    /* L_LOAD_*: the register to load */
    int bits;                   /* L_LOAD_NUMBER: size of the value */
    int negative;               /* L_LOAD_NUMBER */
    unsigned long long value;   /* L_LOAD_NUMBER, without its sign */
    int data;                   /* L_LOAD_ADDRESS: index into Lowered.data */
} Step;

/* A string in read-only memory, stored with a zero byte after it. */
typedef struct {
    char *name;         /* a text section name, or NULL for a string
                           written in the code */
    int number;         /* strings written in the code are numbered 1, 2 ... */
    int line;           /* where it was written */
    char *bytes;
    int len;
} DataItem;

typedef struct {
    char *name;
    int line;           /* "function name {" */
    int end_line;       /* "}" */
    int is_entry;       /* the program starts here; it never returns */
    Step *steps;
    int nsteps;
} LFunc;

typedef struct {
    const char *path;   /* the source file, for line information */
    LFunc *funcs;
    int nfuncs;
    DataItem *data;
    int ndata;
} Lowered;

Lowered *lower_program(const Program *prog);

/* ------------------------------------------------------------------ */
/* write.c - step 5: the only file that knows GAS                     */
/* ------------------------------------------------------------------ */

/* The whole .s file. */
void write_gas(FILE *out, const Lowered *low);

/* Each source line followed by the assembly it became ("jp10 asm"). */
void write_listing(FILE *out, const Lowered *low, const Source *src);

#endif

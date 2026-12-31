/*
 * jp10.h - the types shared by the five steps of the JP10 translator.
 *
 * The translator runs in five steps, each in its own file:
 *
 *   read.c   source text      -> list of tokens
 *   parse.c  list of tokens   -> Program (a tree)
 *   check.c  Program          -> the same Program, with every name, type
 *                                and jump worked out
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
void error_goes_on(const char *file, int line, const char *fmt, ...);  /* does not end jp10 */

/*
 * Report a warning: "file:line: warning: message", with the same layout
 * as an error.  The translator carries on and still builds the program.
 */
void warning_at(const char *file, int line, const char *fmt, ...);

/* Gives back where they went before.
 * Hold back warnings (stage 7): until hold_warnings(NULL), each one is
 * added to the text at *into instead of being printed. */
char **hold_warnings(char **into);
void quiet_warnings(void);              /* jp10 notes prints none */

/* An error that belongs to no source line, such as a missing file. */
void error_plain(const char *fmt, ...);

/* What is printed is checked at every way out, unless output_done says that it
 * has been. */
void watch_output(void);
void output_done(void);
void output_after(const char *path);    /* jp10 upgrade has changed this file */

/* The folder of a path, with its / at the end, or "" for no folder. */
char *folder_of(const char *path);

/* A path as messages show it: relative to the folder jp10 runs in. */
const char *shown_path(const char *path);

/* From here on Linux tells how each process ended that jp10 started. */
void hear_of_children(void);

/* Run a shell command; its exit status, 128 and more if a signal ended it,
 * or -1 if it did not run.  It is a process group of its own, which
 * stop_running, for a signal handler, stops, and waits for all of. */
int run_stoppable(const char *cmd);
/* The same for a command that runs TOOL, but when Linux refuses the process it says
 * so and jp10 ends: that says nothing about the tool, or about what it was asked.
 * COMMAND, such as "jp10 users", goes before it, or NULL.  CMD begins with exec
 * where it can, so that sh starts no process of its own, which could be refused too. */
int run_tool(const char *command, const char *tool, const char *cmd);
void stop_running(void);

/* Hold back the signals that stop jp10, or let them come again. */
#define NSTOP_SIGNALS 5
extern const int stop_signals[NSTOP_SIGNALS];
void hold_stop_signals(int hold);

/* From now on such a signal stops the command that runs, removes the file
 * half_written names, if any, calls clean, and then ends jp10.  clean may
 * be NULL, and may only call what a signal handler may. */
void catch_stops(void (*clean)(void));
void half_written(const char *path);

/* A new file in the folder of PATH, open for writing, under a name no file
 * has; -1 if it cannot be made.  It is half_written's, and for a rename. */
int file_beside(const char *path, int mode, char **name);

/* A folder of COMMAND's own in TMPDIR, jp10-COMMAND-XXXXXX, one in a run.
 * It goes when jp10 ends, on every way out, unless keep_own_folder. */
const char *own_folder(const char *command);
void keep_own_folder(void);
void set_builtin_dir(const char *dir);   /* main.c: where the libraries are */
int is_builtin(const char *path);         /* a file that comes with JP10 */
int from_jp10(const char *path);          /* the same, by any way to its folder */

/* malloc, realloc and strdup that stop the program if memory runs out. */
void *xmalloc(size_t size);
void *xrealloc(void *old, size_t size);
char *textf(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
void *grow_one(void *p, size_t count, size_t size);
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
    /* stage 8: the registers for decimals, f32 and f64 only */
    XMM0, XMM1, XMM2, XMM3, XMM4, XMM5, XMM6, XMM7,
    XMM8, XMM9, XMM10, XMM11, XMM12, XMM13, XMM14, XMM15,
    REG_COUNT
} Reg;

/* A register for decimals (xmm0 ... xmm15), not for whole numbers. */
#define IS_XMM(r) ((int)(r) >= (int)XMM0 && (int)(r) <= (int)XMM15)

extern const char *const reg_names[REG_COUNT];

/* Find a register by name; REG_NONE if the word is not a register. */
Reg reg_lookup(const char *name);

/* ------------------------------------------------------------------ */
/* read.c - step 1                                                    */
/* ------------------------------------------------------------------ */

#define DECIMAL_MOST 399        /* characters of a decimal constant, but its minus sign */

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
    T_NUMBER,   /* a whole number: 100, 0xFF, or a character such as 'a' */
    T_DECIMAL,  /* a decimal (stage 8): 1.5, 2.0e-9; text holds it as written */
    T_STRING,   /* "..." with its escapes already worked out */
    T_PUNCT,    /* ( ) { } , : = . * - and so on, and && || != <= >= */
    T_NEWLINE,  /* the end of a line */
    T_RAW,      /* one line of an asm block, as GAS will see it */
    T_EOF       /* the end of the file */
} TokenKind;

typedef struct {
    TokenKind kind;
    int line;
    size_t at;                  /* T_WORD: where it starts in the file's text */
    char *text;                 /* the word, number or punctuation as written */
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
void refuse_folder(const char *path);     /* stops if path is a folder */

/* --text (stage 6): the file at PATH is read from standard input. */
void source_use_stdin(const char *path);
void source_use_text(const char *path, const char *text);
TokenList read_tokens(const Source *src);

/* ------------------------------------------------------------------ */
/* parse.c - step 2                                                   */
/* ------------------------------------------------------------------ */

/* A type: a number type such as i32, or a pointer such as *u8. */
struct Expr;
struct StructDef;

/*
 * A type: a number such as i32, a pointer such as *u8, an array such as
 * u8[64], or a struct such as Item.
 */
typedef struct Type {
    char letter;        /* 'i', 'u' or 'f' for a number, '*' for a pointer,
                           'a' for an array, 's' for a struct, 'c' for a
                           callback (stage 8: only in a c line) */
    int bits;           /* numbers: 8, 16, 32 or 64; a pointer is 64 */
    int reads;          /* pointer marked "reads": never written through */
    struct Type *to;    /* pointer: what it points to; array: its item */
    struct Expr *count_expr;    /* array: its length as written */
    long long count;    /* array: its length, worked out by check.c */
    char *sname;        /* struct: its name */
    struct StructDef *sdef;     /* struct: found by check.c */
    int line;
} Type;

/* A constant sum (chapter 3): 100 * sizeof(Item) */
typedef enum {
    E_NUM,      /* 100, 0xFF, 'a' */
    E_NAME,     /* a constant's name */
    E_LEN,      /* usage.len */
    E_SIZEOF,   /* sizeof(Item) */
    E_OFFSETOF, /* offsetof(Item, size): name is the struct, field the field */
    E_NEG,      /* -a */
    E_ADD, E_SUB, E_MUL, E_DIV
} ExprKind;

typedef struct Expr {
    ExprKind kind;
    int line;
    unsigned long long value;   /* E_NUM */
    char *text;                 /* E_NUM: as written */
    char *name;                 /* E_NAME, E_LEN */
    Type *type;                 /* E_SIZEOF */
    const char *field;          /* E_OFFSETOF */
    struct Expr *a, *b;
    int depth;                  /* how many of a and b are in each other below it */
} Expr;

/* A field of a struct, and its place, worked out by check.c. */
typedef struct {
    char *name;
    Type *type;
    int line;
    long long offset;
    long long size;
} Field;

/* struct Item { id: u32, flags: u32 } */
typedef struct StructDef {
    char *name;
    int line;
    Field *fields;
    int nfields;

    int opaque;         /* stage 8: written with no braces, as C's
                           struct SDL_Window: only pointers to it */

    /* Libraries (stage 7) */
    int is_public;      /* in a library: marked public */
    const char *lib;    /* a copy of another library's public struct: that
                           library's name; else NULL */
    struct StructDef *origin;   /* that copy's original, which types point to */
    const char *file;   /* the file it is written in */

    /* Filled in by check.c: */
    int state;          /* 0 not laid out, 1 laying out, 2 done */
    long long size;
    int align;
} StructDef;

/* One parameter of a function or system call: rdi fd: i32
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
    int stack_slot;     /* a C function's argument that C passes on the stack
                           (reg is REG_NONE): its 8-byte slot, 0 first */
} Param;

/* How deep blocks, parentheses, signs and the like may be in each other.  Each
 * level takes a little of jp10's own stack, less than 1 KB in every step, and
 * Linux gives 8 MB. */
#define MAX_DEPTH 5000
/* For a function with much on the stack that is called from one that calls
 * itself: gcc would put it all into that one. */
#define OWN_FRAME __attribute__((noinline))

#define MAX_SYSCALL_PARAMS 6    /* Linux passes at most six system call arguments */
#define MAX_PARAMS 15           /* a function: one in each register but rsp */
#define MAX_ARGS 32             /* print takes at most 32 (chapter 5), and so does
                                   a C function, ... included; checked in parse.c */

/* A name in a uses or changes line, with the line it is on. */
typedef struct {
    char *name;
    int line;
} Listed;

/*
 * A function's contract (chapter 5): a system call from the declarations
 * file, or one of the program's own functions from its functions section.
 *
 *   syscall 1 write(rdi fd: i32, rsi buf: reads *u8, rdx len: i64 = buf.len)
 *       returns rax i64
 *       changes rcx, r11
 *
 *   add_tax(rdi price: i64)
 *       returns rax result: i64
 *       uses    rate
 *       changes rdi, sales
 */
struct FuncDef;

typedef struct Decl {
    const char *file;           /* where it was declared */
    int line;
    char *name;
    int is_syscall;
    unsigned long long number;  /* a system call's number */
    Param params[MAX_ARGS];
    int nparams;

    /* Calling C (stage 8) */
    int is_c;                   /* a c line of a description file: C fixes the
                                   registers, and check.c fills them in */
    int varargs;                /* c NAME(..., ...): more arguments may follow */
    int nstack;                 /* a C function: 8-byte stack slots it takes */
    int nxmm;                   /* a call with ...: decimal arguments in xmm
                                   registers, which C wants in al */
    int is_callback;            /* callback NAME(...): C may call it */
    const struct Decl *c_of;    /* a call with ...: the c line it was made from */
    int has_result;
    int never_returns;          /* "returns never", as exit is declared */
    Reg result_reg;
    char *result_name;          /* a named result, or NULL */
    Type *result_type;
    int result_line;
    Reg reads[REG_COUNT];       /* asm blocks: the registers in reads */
    int nreads;
    Reg changes[REG_COUNT];     /* the registers in changes */
    int change_line[REG_COUNT]; /* the line each one is listed on */
    int nchanges;
    Listed *change_vars;        /* the variables in changes */
    int nchange_vars;
    Listed *uses;               /* the variables in uses */
    int nuses;
    Listed *asks;               /* the system calls in asks (docs/papers/ask.md).
                                   Line 0: jp10 upgrade put it there */
    int nasks;
    int last_line;              /* the last line of its contract, or its own */
    int nlines;                 /* how many lines the contract has below its own */
    int asks_line;              /* the last asks line, or 0 */
    int has_lists;              /* start: had a returns, uses or changes line */
    int list_line;

    struct FuncDef *def;        /* its body; filled in by check.c */

    /* Libraries (chapter 5) */
    int is_public;              /* in a library: a program may call it */
    const char *lib;            /* a library's public function, as the program
                                   sees it: the library's name, else NULL */
    struct Decl *origin;        /* that copy's original, in its library */
    int reached;                /* in a library: a program reaches it */
    int called;                 /* start reaches it (notes.c) */
} Decl;

/* An entry of the text section: usage = "usage: count FILE" */
typedef struct {
    char *name;
    int line;
    char *bytes;
    int len;            /* not counting the zero byte stored after it */
    int is_public;      /* in a library: marked public (stage 7) */
    const char *lib;    /* a copy of another library's public entry: that
                           library's name; else NULL */
    const char *file;   /* the file it is written in */
} TextEntry;

/* An argument of a call, or an operand of an instruction, as written. */
typedef enum {
    A_NUMBER,   /* 1, -1, 0xFF, 'a' */
    A_STRING,   /* "Hello World\n" */
    A_NAME,     /* usage, total, n, LAST, -LAST; with a path: items[i].id */
    A_LEN,      /* usage.len */
    A_EXPR,     /* a constant sum: 100 * sizeof(Item) */
    A_BYTES,    /* lea's byte form: p + n*8 + 4 */
    A_RESULT,   /* return f(x): the result of the function it is in */
    A_CALL,     /* a call in a test: the result of what it calls (Cond.call) */
    A_DECIMAL   /* a decimal constant (stage 8): text as written, and negative */
} ArgKind;

struct Arg;

/* One step along a place: .field or [index] */
typedef struct {
    int is_index;
    char *field;                /* .field */
    struct Arg *index;          /* [index]: a number, a constant or a variable */
    int line;
} Access;

typedef struct Arg {
    ArgKind kind;
    int line;
    int negative;               /* written with a minus sign */
    unsigned long long value;   /* A_NUMBER: the number without its sign */
    char *text;                 /* A_NUMBER: as written, such as 0xFF or 'a' */
    char *bytes;                /* A_STRING */
    int len;                    /* A_STRING */
    char *name;                 /* A_NAME and A_LEN; A_BYTES: the pointer */
    Access *path;               /* A_NAME: the steps after the name */
    int npath;
    Expr *expr;                 /* A_EXPR; A_BYTES: the + K, or NULL */
    struct Arg *index;          /* A_BYTES: the n of n*S, or NULL */
    int scale;                  /* A_BYTES: S */
    Type *as_type;              /* X as T: the type it is read as, or NULL */
    char format;                /* inside print: 'c' char(x), 'w' width(x, n),
                                   'h' hex(x), or 0 */
    Expr *cols;                 /* width(x, n): the n */
    int name_plus;              /* an index written NAME + K or NAME - K, K a
                                   number or a constant's name: NAME may be a
                                   variable (stage 10) */
} Arg;

/*
 * Where an operand lives, worked out by check.c: a constant, a register
 * named in regs, or a variable in memory.
 */
typedef enum { P_CONST, P_REG, P_MEM } PlaceKind;

/* Where an address starts. */
typedef enum {
    AB_SYM,     /* a variable in data or buffers: name(%rip) */
    AB_REG,     /* a pointer in a register */
    AB_STACK,   /* the function's own stack: offset(%rsp) */
    AB_LOAD     /* a pointer in memory, loaded into a scratch register */
} AddrBase;

struct Place;

/*
 * The address of a place in memory: where it starts, plus a constant
 * offset, plus a variable index times the item size.
 */
typedef struct {
    AddrBase base;
    const char *sym;            /* AB_SYM */
    Reg reg;                    /* AB_REG */
    const char *reg_name;       /* AB_REG: the pointer's name */
    int stack;                  /* AB_STACK: which stack entry */
    struct Place *load;         /* AB_LOAD: where the pointer is */
    long long disp;             /* bytes added */
    struct Place *index;        /* a variable index, or NULL */
    long long index_plus;       /* the constant added to the variable index, as
                                   in buf[n - 1]: it is in disp already
                                   (--check) */
    long long index_length;     /* the length of the array the variable index
                                   counts in, or -1 if not known (--check) */
    const char *index_array;    /* its name, for --check's message */
    int odd;                    /* the index counts items of an odd size: an
                                   imul finds them, which destroys the flags */
    long long scale;            /* the item size the index counts */
    long long length;           /* the array's length, or -1 if not known */
    const char *array;          /* the array's name, for --check */
    int needs;                  /* scratch registers this address needs */
    int reads;                  /* reached through a reads pointer */
} Addr;

typedef struct Place {
    PlaceKind kind;
    Type *type;                 /* NULL for a constant */
    Reg reg;                    /* P_REG */
    const char *name;           /* P_REG and P_MEM: the variable's name */
    int negative;               /* P_CONST */
    unsigned long long value;   /* P_CONST, without its sign */
    int is_decimal;             /* P_CONST: a decimal constant (stage 8) */
    const char *dtext;          /* its text as written, without the sign */
    unsigned long long dbits;   /* its bits once rounded to the type it goes
                                   into (check.c) */
    int decl_line;              /* P_REG and P_MEM: where it was declared */

    /* P_MEM */
    Addr addr;
    int whole;                  /* the whole variable, not a part of it */
    int is_stack;               /* a stack entry (addr.base == AB_STACK) */
    int is_array;               /* an array or struct used as an address (a
                                   pointer argument, or lea) */
    int is_text;                /* lea of a text name (stage 7) */

    /* Filled in by lower.c: the address, ready to use. */
    int ready;
    Reg base_reg, index_reg;    /* REG_NONE if not used */
    int index_scale;
} Place;

/*
 * The value that goes into one parameter of a call.  check.c works these
 * out from the arguments, because one string can fill two parameters.
 */
typedef enum {
    V_NUMBER,   /* a constant */
    V_TEXT,     /* the address of an entry in the text section */
    V_INLINE,   /* the address of a string written in the call */
    V_PLACE,    /* a variable: in a register or in memory */
    V_ADDRESS,  /* the address of an array, for a pointer to its item */
    V_DECIMAL,  /* a decimal constant (stage 8): place.dbits */
    V_FUNC      /* a callback's address, for a c parameter of type callback
                   (stage 8) */
} ValueKind;

typedef struct {
    ValueKind kind;
    int negative;               /* V_NUMBER */
    unsigned long long value;   /* V_NUMBER, without its sign */
    TextEntry *text;            /* V_TEXT */
    Arg *arg;                   /* V_INLINE: the A_STRING argument */
    Place place;                /* V_PLACE */
    struct Decl *func;          /* V_FUNC */
} Value;

/* const LAST = 100 */
typedef struct {
    char *name;
    int line;
    const char *file;           /* the program, or the declarations file */
    Arg value;                  /* a number, or the name of another const */
    int is_decimal;             /* a decimal constant (stage 8): dtext, with
                                   negative for its sign */
    const char *dtext;
    int is_public;              /* in a library: marked public (stage 7) */
    const char *lib;            /* a copy of another library's public entry:
                                   that library's name; else NULL */

    /* Filled in by check.c: */
    int state;                  /* 0 not worked out, 1 working, 2 done */
    int negative;
    unsigned long long number;
} ConstEntry;

/* A starting value in data: one value, or those between a pair of braces, of
 * an array or a struct.  A struct names the field before each: { x = 1 } */
typedef struct DataValue {
    int line;                   /* of the value, or of its { */
    char *field;                /* the name before its =, or NULL */
    int in_braces;
    struct DataValue *values;   /* the values in braces */
    int nvalues;
    Arg arg;                    /* or the one value */

    /* Filled in by check.c: */
    int place;                  /* which field of the struct it is */
    int negative;
    unsigned long long number;
    TextEntry *text;            /* a string (which has no name) or a text name */
} DataValue;

/* data total : i64 = 0, or an array or a struct with its starting values in
 * braces: data fruit : reads *u8[2] = { "Apple", pear } */
typedef struct {
    char *name;
    int line;
    Type *type;
    DataValue value;
    int is_public;              /* in a library: marked public (stage 7) */
    const char *lib;            /* a copy of another library's public entry:
                                   that library's name; else NULL */
    const char *file;           /* the file it is written in */

    /* Filled in by check.c: */
    long long size;
    int align;
} DataEntry;

int is_reads_text(const Type *t);      /* reads *u8 (check.c) */

/* regs r12 n : i64 */
typedef struct {
    Reg reg;
    char *name;
    Type *type;
    int line;
} RegEntry;

/* buffers buf : u8[64]  and  stack digits : u8[24] */
typedef struct {
    char *name;
    int line;
    Type *type;
    long long offset;   /* stack: bytes from the start of the function's stack
                           names (check.c) */
    long long size;     /* bytes (check.c) */
    int align;          /* the alignment of its type (check.c) */
    int file;           /* which source file (lower.c) */
    int hidden;         /* a copy print made: not followed by the check */
    int is_public;      /* in a library: marked public (stage 7) */
    const char *lib;    /* a copy of another library's public entry: that
                           library's name; else NULL */
    const char *path;   /* the file it is written in */
} BufEntry;


struct Stmt;

typedef struct {
    struct Stmt *stmts;
    int n;
    int close_line;             /* the line of its } */
} Block;

/* The test of an if: a compare, or tests joined with && or ||. */
typedef enum { C_TEST, C_AND, C_OR } CondKind;

typedef struct Cond {
    CondKind kind;
    int line;
    struct Cond **kids;         /* C_AND and C_OR */
    int nkids;
    Arg left, right;            /* C_TEST: left REL right */
    char *rel;                  /* C_TEST: = != < <= > >= */
    Block *call[2];             /* C_TEST: the call on the left and on the right,
                                   a block of that one statement, or NULL
                                   (docs/papers/call-in-test.md) */

    /* Filled in by check.c, for C_TEST: */
    Place pleft, pright;
    int is_signed;              /* signed or unsigned compare */
    int bits;                   /* the size the compare is done in */
    int is_decimal;             /* decimals (stage 8): ucomisd, as C compares */
    int takes_r11, takes_xmm15; /* it needs them as scratch registers */
} Cond;

typedef enum {
    S_CALL,         /* call write(1, "Hello\n") */
    S_OP,           /* an instruction such as add n, total, or fit */
    S_JUMP,         /* J { ... }  or  J { ... } else { ... } */
    S_LOOP,         /* [J] loop [name] { ... } [J] */
    S_IF,           /* if TEST { ... } [else { ... }] */
    S_BREAK,        /* [J] break [name] */
    S_CONTINUE,     /* [J] continue [name] */
    S_RETURN,       /* return  or  return VALUE */
    S_PRESERVE,     /* preserve [regs]  or  preserve [regs] { ... } */
    S_RESTORE,      /* restore [regs]  or  restore except regs */
    S_ASM,          /* asm reads ... returns ... changes ... { raw lines } */
    S_TRAP,         /* trap: a ud2, where the program stops */
    S_PRINT         /* print(...) or eprint(...): check.c fills body with its
                       copies and calls (chapter 5) */
} StmtKind;

typedef struct Stmt {
    StmtKind kind;
    int line;

    /* S_CALL: call f(...), or mov f(...), place when has_dest */
    char *callee;
    size_t callee_at;           /* where the name is in the file's text */
    int is_ask;                 /* ask NAME(...): NAME is a system call */
    int dropped;                /* mov ask NAME(...), _ */
    int in_test;                /* it is the call of a test */
    int was_call;               /* jp10 upgrade: an ask that is not written so */
    int took_over;              /* ... a function's call, by a system call's name */
    int asked;                  /* an ask: 1 when a path comes to it, 2 when its
                                   result is read on one (regcheck.c) */
    Type *result_as;            /* mov f(...) as T, place: the result read as T */
    const char *shown_as;       /* a call print made: the name in messages */
    Arg *args;                  /* nargs of them.  (Every statement has a Stmt, so
                                   what only a call needs is not in it.) */
    int nargs;
    int has_dest;
    Arg dest;

    /* S_RETURN */
    int has_value;
    Arg value;

    /* S_PRESERVE and S_RESTORE */
    Reg regs[REG_COUNT];
    int nregs;
    int all;                    /* preserve or restore with no list */
    int except;                 /* restore except ... */
    int has_block;              /* preserve ... { } */

    /* S_OP: the instruction and its one or two operands */
    char *op;
    Arg ops[2];
    int nops;
    Reg via;                    /* REG_NONE if there is no via */

    /* div and idiv: div SRC, TOTAL -> QUOTIENT, REMAINDER, each answer a
     * place or _ (not wanted) */
    int is_div;
    Arg answer[2];
    int has_answer[2];

    /* S_JUMP, S_LOOP, S_BREAK, S_CONTINUE */
    char *jump;                 /* the jump written first, or NULL */
    char *bottom;               /* S_LOOP: the jump after its }, or NULL */
    char *loop_name;            /* S_LOOP: its name; break/continue: the target */
    Block body;
    Block other;                /* the else block */
    int has_else;
    int else_line;

    /* S_IF */
    Cond *cond;
    int in_chain;               /* all there is in the else of another if: an
                                   else if, or one by hand (check.c) */
    const struct Stmt *chain;   /* of an else if: what its chain starts with, an if
                                   or a jump (regcheck.c) */

    /* Filled in by check.c: */
    Decl *decl;                 /* S_CALL */
    Value *values;              /* S_CALL: one for each parameter */
    Place dest_place;           /* S_CALL with has_dest; S_RETURN: the value */
    Place result_place;         /* S_CALL, S_RETURN: the result register */
    Reg saved[REG_COUNT];       /* S_PRESERVE: the registers it saves */
    int nsaved;
    struct Stmt *from[REG_COUNT];   /* S_RESTORE: the preserve each register
                                       comes back from, by register */
    int slot;                   /* S_PRESERVE: its first stack slot (lower.c) */

    /* S_ASM: what it touches (reads, returns, uses, changes, in a Decl)
     * and its raw GAS lines, with their source lines */
    Decl *asm_decl;
    char **raw;
    int *raw_line;
    int nraw;
    const char *asm_result_name;    /* the regs name of its returns register */

    int overflow_used;          /* a jo or jno uses this line's flags (regcheck.c) */
    int flags_tested;           /* a jump tests this line's flags (regcheck.c) */
    Place places[2];            /* S_OP: where each operand lives */
    int nscratch;               /* how many scratch registers the line needs */
    int nown;                   /* of those, how many its own work needs; the
                                   rest, after them, make addresses */
    Reg scratch[2];             /* which ones: r11, or the via register */
    Reg xscratch;               /* decimals (stage 8): xmm15, the via register,
                                   or REG_NONE */
    int carry_r11;              /* S_CALL: loading the arguments turns a circle
                                   between an xmm and a whole-number register
                                   by carrying one value through r11 */
    Place answers[2];           /* div, idiv: where the quotient and the
                                   remainder go */
    Type *answer_type[2];       /* div, idiv: the quotient's type and the
                                   remainder's */
    int div_bits;               /* div, idiv: the size it is done in */
    int divisor_scratch;        /* div, idiv: the divisor goes into scratch[0]
                                   first */
    struct Stmt *target;        /* S_BREAK, S_CONTINUE: the loop */
    int number;                 /* S_LOOP, S_JUMP, S_IF: numbered for labels */
} Stmt;

/* A function body in the code section: function start { ... } */
typedef struct FuncDef FuncDef;
struct FuncDef {
    char *name;
    int line;           /* the line of "function name {" */
    int end_line;       /* the line of the closing } */
    RegEntry *regs;
    int nregs;
    BufEntry *stack;    /* the stack section */
    int nstack;
    long long stack_size;   /* bytes the stack names take (check.c) */
    int nprint_copies;      /* copies print made of its arguments (check.c) */
    Block body;

    Decl *decl;         /* its declaration; filled in by check.c */
    int checked;        /* checked (every function is, from stage 7) */
    char *warnings;     /* in a library: its warnings, kept until it is
                           known whether a program reaches it */

    /* Functions that call each other in a circle, and each other one alone:
     * what a list of its own group says is no change by itself, so what is
     * not needed in their lists is worked out for all of them together
     * (check.c, "What the lists do not need"). */
    FuncDef *group;         /* the first of its group, in the file's order */
    FuncDef *next;          /* the next one of the group, or NULL */
    int left;               /* the first: how many are not checked yet */
    int touched[REG_COUNT];     /* the registers it changes */
    int put_back[REG_COUNT];    /* ... but has back at every way out */
    int *read_uses;             /* each uses entry: it is read */
    int *wrote_changes;         /* each changes variable: it is written */
    int *asked;                 /* each asks entry: it is asked for */
    FuncDef **reg_calls;    /* the calls inside the group, for registers */
    int nreg_calls;
    FuncDef **var_calls;    /* ... and for variables, callbacks for C too */
    int nvar_calls;
};

/* A table of the names in one of a program's lists, so that check.c finds one
 * without going through the list: lib/ files made by jp10 header have
 * thousands.  Made when first asked, and added to as the list grows. */
typedef struct {
    int *slots;                 /* a place in the list, + 1, or 0 */
    int nslots;                 /* a power of two, and at least twice count */
    int count;                  /* how many of the list are in it */
} NameTable;

int name_at(NameTable *t, const void *list, size_t size, size_t at, int n,
            const char *name);

typedef struct Program {
    const Source *src;
    TokenList toks;             /* all of its tokens: names point into them */
    char *name;                 /* from "program name" or "library name" */
    int line;
    int is_library;             /* the file starts with "library name" */

    char **uses;                /* use lines: the libraries it takes in */
    int *use_lines;
    int nuses;
    char **links;               /* link lines (stage 8): such as "-lm", or
                                   "pkg-config sdl2" */
    int *link_lines;
    int nlinks;
    int uses_c;                 /* it has a c line; the program: it ends up
                                   with a library that has one (main.c) */
    struct Program **libs;      /* the program: every library it ends up with,
                                   each after the libraries it uses (main.c) */
    int nlibs;
    struct Program **used;      /* the libraries its own use lines name, in
                                   order (main.c) */
    int checked_names;          /* a library: its names are checked (check.c) */

    int functions_line;         /* 0 if there is no functions section */
    int code_line;              /* 0 if there is no code section */

    ConstEntry *consts;
    int nconsts;
    StructDef *structs;
    int nstructs;
    DataEntry *datas;
    int ndatas;
    BufEntry *bufs;             /* the buffers section */
    int nbufs;
    TextEntry *texts;
    int ntexts;
    Decl *decls;                /* the functions section */
    int ndecls;
    FuncDef *funcs;
    int nfuncs;

    Decl *sys;                  /* from the declarations file */
    int nsys;

    /* the names of the lists above (check.c, name_at) */
    NameTable const_names, struct_names, data_names, buf_names, text_names, decl_names;
} Program;

Program *parse_program(const Source *src, const TokenList *toks);
void parse_syscalls(Program *prog, const TokenList *toks);

/* The words JP10 keeps for itself, which cannot be used as names. */
int is_reserved_word(const char *word);

/* ------------------------------------------------------------------ */
/* check.c and regcheck.c - step 3                                    */
/* ------------------------------------------------------------------ */

/* check.c: names, types, sizes and contracts; then it runs regcheck. */
void check_program(Program *prog);
int check_upgrade(Program *prog);       /* for jp10 upgrade (asks.c) */
int has_syscall(const Stmt *s);         /* an asm block asks the kernel */
const char *why_r11(const Stmt *s);     /* what of a line borrows r11 */
const char *why_test_r11(const Cond *c);
const Cond *first_borrower(const Cond *c);

/* regcheck.c: follow every path of a function for registers and flags.
 * check.c calls it once for each function, after its own checks. */
void regcheck_function(Program *prog, FuncDef *f);

/* Whether d is in the group of f, and so a call that adds no change itself. */
int in_group(const FuncDef *f, const Decl *d);
void add_group_call(FuncDef ***list, int *n, FuncDef *f);

/* The most numbers and pointers one function may keep on its stack: the
 * check keeps a note on each, in every copy of what it knows. */
#define MAX_STACK_NOTES 64
#define SLOTS (REG_COUNT + MAX_STACK_NOTES)

/* jp10 regs (stage 6): ask for the state just before LINE runs, before
 * check_program; then print what the register check found there. */
void regs_request(int line);
void regs_set_top(const Program *prog);
void regs_report(const Program *prog, FILE *out);

/* A type as it is written, such as *u8 or Item[4]. */
const char *type_text(const Type *t);

/* jp10 names (stage 6): every name the code uses that nothing declares. */
void names_report(const Program *prog, FILE *out);
void public_report(Program *prog, FILE *out);              /* jp10 public (stage 9) */

/* users.c: jp10 users, and a library's Changes notes (stage 9) */
void jp10_users(int argc, char **argv, const char *self, const char *builtin);
int change_notes(const char *path, const char *only, FILE *out);

/* jp10 where (stage 6): the file and line that declare NAME, as used on
 * LINE; nothing if none does. */
void where_report(const Program *prog, int line, const char *name, FILE *out);

/* ------------------------------------------------------------------ */
/* instr.c - jp10 instructions (docs/papers/instructions.md)          */
/* ------------------------------------------------------------------ */

/* Write to out what jp10 knows of its words: the lists of parse.c, and what the
 * functions below answer about them. */
void instructions_report(FILE *out);

/* parse.c: its lists of words, each with a NULL at its end; and what to write
 * instead of a word that is refused, or NULL. */
typedef enum {
    W_ONE_OPERAND, W_TWO_OPERANDS, W_JUMPS, W_FOREIGN_JUMPS, W_KEYWORDS
} WordList;
const char *const *word_list(WordList which);
const char *instead_text(const char *word);

/* check.c: the types an instruction takes. */
typedef struct {
    int sign;                   /* only signed 'i', only unsigned 'u', or 0 */
    int pointers;
    int shifts;
    int converts;               /* cvt...: from one kind of number to another */
    int from, to;               /* the decimal it reads, and ends in, or 0 */
} OpTypes;
void op_types(const char *op, OpTypes *t);

/* regcheck.c: what it does to its last operand and to the flags. */
typedef struct {
    int reads, writes;
    int keeps, sets;            /* the flags; with neither they are destroyed */
    unsigned jumps;             /* the jumps that may follow: 1 << jump_place */
} OpEffects;
void op_effects(const char *op, int nops, int is_signed_value, OpEffects *e);
int jump_place(const char *jump);
unsigned jump_group(char letter);       /* E S U O P: the jumps of a group */
const char *jump_twin(const char *jump);
const char *opposite_jump(const char *j, int line);     /* lower.c */

/* ------------------------------------------------------------------ */
/* notes.c - jp10 notes (docs/papers/notes.md)                        */
/* ------------------------------------------------------------------ */

/* Write to out what the program has and does not need, or only count it
 * when out is NULL; after check_program.  Returns how many there are. */
int notes_report(const Program *prog, FILE *out);

/* One note on standard error, the last thing jp10 says: how many asm blocks
 * the program and its own libraries have, and where.  None for none. */
void asm_note(const Program *prog);

/* uses entry i of f is one the warning about uses names (check.c). */
int uses_unneeded(const FuncDef *f, int i);

/* Shared by check.c and regcheck.c. */
int decl_changes_reg(const Decl *d, Reg r);

/* ------------------------------------------------------------------ */
/* lower.c - step 4                                                   */
/* ------------------------------------------------------------------ */

/* One operand of a step.  A test build of a long program has millions of
 * steps: so what is small (a kind, a register, a size) has a byte here. */
typedef enum { LO_NONE, LO_IMM, LO_REG, LO_MEM, LO_STACK } LOperandKind;

typedef struct {
    const char *name;           /* LO_MEM: the variable, or NULL */
    long long disp;             /* LO_MEM: bytes added */
    unsigned long long value;   /* LO_IMM, without its sign */
    int offset;                 /* LO_STACK: bytes above the stack pointer */
    unsigned char kind;         /* a LOperandKind */
    unsigned char bits;         /* the size it is used at */
    signed char reg;            /* LO_REG: a Reg */
    signed char base, index;    /* LO_MEM: registers of the address, or REG_NONE */
    unsigned char scale;        /* LO_MEM: 1, 2, 4 or 8 */
    unsigned char negative;     /* LO_IMM */
} LOperand;

typedef enum {
    L_MOV,          /* copy src to dst, both of size bits */
    L_MOVSX,        /* sign-extend src (from_bits) into dst (bits) */
    L_MOVZX,        /* zero-extend src (from_bits) into dst (bits) */
    L_ADD, L_SUB, L_AND, L_OR, L_XOR, L_CMP, L_TEST,   /* src, dst */
    L_INC, L_DEC, L_NEG, L_NOT,                         /* dst */
    L_SHL, L_SHR, L_SAR,        /* shift dst by src: a constant or cl */
    L_ROL, L_ROR,               /* rotate dst by src, the same way (after 1.0.1) */
    L_IMUL,         /* dst = dst * src; dst is a register */
    L_IMUL3,        /* dst = src2 * src (a constant); dst is a register */
    L_LOAD_ADDRESS, /* put the address of a string into a register */
    L_SYSCALL,      /* make the system call */
    L_CALL,         /* call the function named by label */
    L_RET,          /* return to the caller */
    L_UD2,          /* trap: the instruction the processor always refuses */
    L_XCHG,         /* swap two registers (a true swap of arguments) */
    L_STACK,        /* reserve stack space (amount > 0) or give it back (< 0) */
    L_JUMP,         /* jump to label if cond, or always if cond is "jmp" */
    L_LABEL,        /* a place jumps can go to */
    L_LEA,          /* put the address of src (memory) into dst */
    L_RAW,          /* a line of an asm block, as written */
    L_DIV, L_IDIV,  /* divide rdx:rax (bits) by dst */
    L_CQO,          /* extend the sign of rax into rdx (bits: 32 or 64) */
    L_PUSHF,        /* --check: keep the flags on the stack */
    L_POPF,         /* --check: bring them back */
    L_SSE,          /* stage 8: an instruction on xmm registers, named in
                       text, such as addsd, ucomisd or cvtsi2sdq: src, dst */
    L_CHECK_FAIL    /* --check: report a failed test and stop (status 101):
                       data is the message before the value, data2 the one
                       after it, src the value (LO_NONE: no value), and
                       bits 1 if it is signed */
} StepKind;

typedef struct {
    unsigned char kind;         /* a StepKind */
    unsigned char bits;         /* the size of the operation */
    unsigned char from_bits;    /* L_MOVSX, L_MOVZX: the size of src */
    int line;                   /* the source line it came from */
    LOperand src, dst;
    LOperand *src2;             /* L_IMUL3 only, else NULL */
    int data;                   /* L_LOAD_ADDRESS: index into Lowered.data */
    const char *cond;           /* L_JUMP: je, jl ... or jmp */
    char *label;                /* L_JUMP, L_LABEL: such as start_loop1;
                                   L_CALL: the function */
    int amount;                 /* L_STACK: bytes; L_RAW: its asm block's line */
    const char *text;           /* L_RAW */
    int data2;                  /* L_CHECK_FAIL */
} Step;

/* A string in read-only memory, stored with a zero byte after it. */
typedef struct {
    char *name;         /* a text section name, or NULL for a string
                           written in the code */
    int number;         /* strings written in the code are numbered 1, 2 ... */
    int line;           /* where it was written */
    char *bytes;
    int len;
    int file;           /* which source file: 1 the program, then libraries */
    int elsewhere;      /* another library's public text: only its name */
    int unused;         /* a text entry nothing in the program names: left out */
    int is_bits;        /* a decimal constant (stage 8): 'size' bytes of
                           'bits', under the label .LfN, N in number */
    int size;
    unsigned long long bits;
    int in_data;        /* a string in an array's starting values: written
                           with the text section */
} DataItem;

/* One line of a variable's values: a number, the label whose address it
 * holds, or zeros for a field that is not given. */
typedef struct {
    int size;                   /* 1, 2, 4 or 8 bytes; 0: zeros */
    int negative;
    unsigned long long value;   /* the number, or how many zeros */
    char *label;                /* or NULL */
    int is_text;                /* label is a name from text, not a string */
} DataLine;

/* A variable from the data section. */
typedef struct {
    char *name;
    int line;
    int file;
    int align;
    long long size;
    DataLine *lines;
    int nlines;
} DataVar;

/* A loop, for the line map: from its label to the label with _end. */
typedef struct {
    char *label;        /* such as start_loop1 */
    const char *name;   /* its own, or NULL */
    int line;           /* "loop {" */
    int end_line;       /* "}" */
    int left_out;       /* write.c: the map cannot have it */
} MapLoop;

typedef struct {
    char *name;
    int line;           /* "function name {" */
    int end_line;       /* "}" */
    int is_entry;       /* the program starts here; it never returns */
    int uses_c;         /* in a program that uses C (stage 8): the entry is
                           C's main, called by C */
    int file;           /* which source file it is in (1: the program) */
    int frame;          /* bytes of stack space it reserves */
    long long stack_base;   /* bytes from the stack pointer (after the
                               frame is reserved) to the first stack name */
    Step *steps;
    int nsteps;
    MapLoop *loops;       /* in the order their labels come */
    int nloops;
} LFunc;

typedef struct {
    const char *path;   /* the source file, for line information */
    const char **files; /* every source file, files[0] the program (.file 1) */
    const Source **srcs;    /* the same files, as they were read */
    int nfiles;
    LFunc *funcs;
    int nfuncs;
    DataItem *data;
    int ndata;
    DataVar *vars;
    int nvars;
    BufEntry *bufs;     /* the buffers section, with sizes */
    int nbufs;
    int nstrings;       /* strings written in the code, numbered across the
                           whole program */
    int nfloats;        /* decimal constants (stage 8), numbered the same way */
    int checks;         /* --check: the shared failure routine is needed */
    int uses_c;         /* stage 8: linked with C, through gcc */
    char **links;       /* its libraries' link lines: "-lm", "pkg-config sdl2" */
    int nlinks;
} Lowered;

Lowered *lower_program(const Program *prog);

/* Does a line of an asm block, or a comment on it, have this name? */
int line_names(const char *line, const char *name);

/* jp10 regs (stage 6): where each function's stack names and data are,
 * for the debugger. */
void regs_places(const Program *prog, const Lowered *low, FILE *out);


/* The test-only build (chapter 10): junk in registers, contract checks. */
void lower_set_test_build(int on);

/* --check (chapter 6): array limits, overflow and shift counts. */
void lower_set_check(int on);

/* ------------------------------------------------------------------ */
/* write.c - step 5: the only file that knows GAS                     */
/* ------------------------------------------------------------------ */

/* The whole .s file. */
void write_gas(FILE *out, const Lowered *low);

/* What line N of that file is, for a message when as refuses it. */
typedef struct {
    const char *path;   /* the source file it came from, or NULL: none */
    int line;           /* and the line there */
    int asm_line;       /* the asm block it is a line of, or 0: jp10's own */
    char *around;       /* the line, marked, with those next to it */
} GasPlace;

GasPlace gas_place(const Lowered *low, int n);

/* The places in the .s where the code of a line begins, in order: each has a
 * label, and the table for map.c has how far it is from the first function.
 * Before them the table has the start and the end of each function (and of
 * --check's routine, as one more), then of each loop. */
typedef struct {
    int func;           /* the function it is in, from 0 */
    int line;
} MapMark;

typedef struct {
    MapMark *mark;
    int count;
} MapMarks;

MapMarks map_marks(const Lowered *low);

/* Each source line followed by the assembly it became ("jp10 asm"). */
void write_listing(FILE *out, const Lowered *low, const Source *src);

/* ------------------------------------------------------------------ */
/* map.c - the line map, sum.jplmap beside the program sum             */
/* ------------------------------------------------------------------ */

/* May it go to map, for the program of path?  Stops if a file is there that
 * jp10 did not make. */
void check_map(const char *map, const char *path);

/* The old map goes, and none is left if the build ends before write_map. */
void clear_map(const char *map);

/* Write it, once the program is linked.  kind is what "build" says. */
void write_map(const char *map, const char *program, const char *o_file, const Lowered *low,
               const char *kind, void (*done)(void));

/* For a way out before it is done, also in a signal handler. */
void remove_half_map(void);

/* ------------------------------------------------------------------ */
/* header.c - jp10 header (stage 8)                                   */
/* ------------------------------------------------------------------ */

/* Write a description file for the C library HEADER (with pkg-config's
 * PKG, or NULL) to standard output. */
void jp10_header(const char *name, const char *header, const char *pkg, const char *decl_path);
char *jp10_library_version(const char *command, const char *pkg, const char *scratch);

/* ------------------------------------------------------------------ */
/* main.c and asks.c - jp10 upgrade and jp10 asks                     */
/* ------------------------------------------------------------------ */

/* Steps 1 and 2: the program, the declarations file and the libraries. */
Program *read_program(const char *path, Source **src_out);

void upgrade_file(const char *path);
void asks_report(const Program *prog, const Lowered *low, FILE *out);

#endif

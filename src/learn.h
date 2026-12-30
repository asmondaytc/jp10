/*
 * learn.h - jp10 learn's own types (shared by learn_read.c and learn.c).
 *
 * jp10 learn shows each function of a C file as gcc compiled it, in JP10.
 * It uses the translator (to check what it writes); the translator never
 * uses it.  learn_read.c runs gcc and objdump and reads what they say:
 * the instructions, the C line of each, and from the debugging
 * information each function's parameters, variables, their types and
 * where each one lives.  learn.c turns that into JP10.
 */
#ifndef LEARN_H
#define LEARN_H

#include "jp10.h"

/* ---- types, from the debugging information ---- */

typedef enum {
    LT_VOID, LT_INT, LT_FLOAT, LT_BOOL, LT_CHAR, LT_POINTER, LT_CONST,
    LT_STRUCT, LT_ARRAY, LT_TYPEDEF, LT_OTHER
} CTKind;

typedef struct CType CType;
typedef struct {
    char *name;
    long offset;
    CType *type;
} CMember;

struct CType {
    CTKind kind;
    long die;               /* its offset in .debug_info */
    char *name;             /* "int", "item" ... */
    long size;              /* bytes */
    int is_signed;          /* LT_INT, LT_CHAR */
    long target_die;        /* pointer, const, typedef, array: what to */
    CType *target;
    CMember *members;       /* struct */
    int nmembers;
    long count;             /* array: items, -1 if unknown */
};

/* ---- where a variable lives ---- */

typedef struct {
    unsigned long lo, hi;   /* addresses [lo, hi) */
    int reg;                /* a Reg, or REG_NONE when not in a register */
} CRange;

typedef struct {
    char *name;
    int is_param;
    long type_die;
    CType *type;
    int nranges;
    CRange *ranges;         /* empty: no place known */
    int whole_function;     /* one location for the whole function */
    int whole_reg;
    int decl_line;          /* the C line that declares it */
} CVar;

/* ---- the functions of the file ---- */

typedef enum { O_NONE, O_REG, O_IMM, O_MEM } OpKind;

typedef struct {
    OpKind kind;
    int reg;                /* O_REG: Reg */
    int bits;               /* O_REG and O_MEM: 8, 16, 32 or 64 (0: unknown) */
    long long imm;          /* O_IMM, as objdump wrote it */
    int base, index, scale; /* O_MEM: Regs or REG_NONE */
    long long disp;
    char *sym;              /* O_MEM and O_IMM: a name from a relocation */
    long long symoff;       /* and the number added to it */
} COp;

typedef struct {
    unsigned long addr, next;
    char mn[24];            /* the mnemonic, as objdump wrote it */
    char *text;             /* gcc's instruction, as gcc's own .s writes it */
    int nops;
    COp op[3];              /* in AT&T order: sources first, destination last */
    int has_target;
    unsigned long target;   /* a jump's address */
    char *callee;           /* a call's function */
    long long symoff;       /* a relocation's number added to its name */
    int line;               /* its C line, 0 if none */
} CInsn;

typedef struct {
    char *name;
    int external;
    unsigned long lo, hi;   /* [lo, hi): its code */
    long type_die;          /* the result; 0 for void */
    CType *type;
    int nparams;
    CVar *params;
    int nvars;
    CVar *vars;             /* parameters too, first */
    int ninsns;
    CInsn *insns;
    int defined;            /* it has code in this file */
} CFunc;

/* a section of constants (.rodata ...), as objdump -s gives it */
typedef struct {
    char *name;
    unsigned char *bytes;
    long size;
} CSection;

typedef struct {
    const char *path;       /* the C file */
    char *base;             /* its name without folder and .c */
    char **lines;           /* the C file's lines; lines[0] is line 1 */
    int nlines;
    CFunc *funcs;
    int nfuncs;
    CType **types;
    int ntypes;
    CSection *secs;
    int nsecs;
} CFile;

/* learn.c: jp10 learn FILE.c [NAME] */
int learn_main(int argc, char **argv);

/* learn_read.c */
CFile *learn_read(const char *cpath, const char *tmpdir);
void learn_not_started(const char *tool);     /* Linux refused the process */
CType *learn_type(CFile *f, long die);
CType *learn_strip(CType *t);           /* without typedefs */

/* the options jp10 learn gives gcc, for the output's header */
extern const char *const learn_gcc_options;
/* the options after -- on the command line, quoted for the shell, or NULL */
extern const char *learn_user_options;

#endif

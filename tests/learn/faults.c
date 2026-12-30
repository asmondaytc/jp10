/* faults.c: one function for each fault jp10 learn had in 2.0 when it worked
 * out how wide a value is and which sign it has, for its tests.  docs/papers/learn.md
 * has the causes; moved.c has the faults with a value that changed too soon. */
#include <stdlib.h>

/* movl $3, %edi and then divq %rdi: the division reads all 64 bits (r182, r208) */
unsigned long small_divisor(unsigned long number, unsigned long other)
{
    return other / (number ? 3UL : 5UL);
}

/* a constant over 32 bits is one instruction for gcc, and two with r11 for JP10 (r042, r208) */
unsigned long large_constant(unsigned long number, unsigned long other)
{
    unsigned long even = (number + other) & 0xFFFFFFFFFFFFFFFEUL;
    return even ^ (number | 0xFFFFFFFFFFFFFFF0UL);
}

/* the remainder is signed, whatever it is combined with (r159) */
long signed_rest(long number, unsigned other)
{
    unsigned sum = other + other;
    return ((100L / number) % labs(number)) ^ (long)sum;
}

/* C's silent cut, at the return: refused by decision 1 (r191) */
int cut_return(unsigned long number)
{
    unsigned long sum = number;
    for (int turn = 0; turn < 3; turn++)
        sum += number ^ sum;
    return (int)sum;
}

/* one compare and two jumps: the one that has a sign decides */
unsigned letter_group(char letter)
{
    return letter == 'E' ? 15 : letter == 'S' ? 240 : letter == 'U' ? 3840 : letter == 'O' ? 12288 : 49152;
}

/* addq %rdi, %rdi, which goes in under one name and comes out under another */
long doubled(long number, long other)
{
    long less = -number;
    long twice = less + less;
    return (twice >> 3) ^ twice ^ other;
}

/* a new name takes over a register, with the other sign */
unsigned long other_sign(long number, unsigned long other)
{
    number >>= 2;
    unsigned long same = (unsigned long)number;
    same >>= 3;
    return other ^ same;
}

/* movb $0, %dil changes 8 bits and keeps the other 24: refused */
unsigned low_cleared(unsigned number, unsigned other)
{
    return (number & 0xFFFFFF00u) + other;
}

/* movsbl fills 32 bits by the sign, and there are zeros above them: refused */
long zeros_above(signed char number, long other)
{
    unsigned wide = (unsigned)number;
    return (long)wide ^ other;
}

/* the same, where the 64 bits are read: refused */
long zeros_read(int number, long other)
{
    number = number ^ 77;
    return other ^ ((long)(unsigned)number + other);
}

/* an unsigned division leaves zeros above its 32 bits, and so does JP10's: right */
unsigned long zeros_divided(unsigned number, unsigned by, unsigned long other)
{
    return (unsigned long)(number / by) + other;
}

/* and what is right, with "as u32" */
long zeros_kept(int number, long other)
{
    unsigned wide = (unsigned)number;
    return (long)wide ^ other;
}

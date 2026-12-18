# whole.s - C functions that give back an argument's whole register, for
# the test that narrow arguments are widened (stage 8, tests/widen).
#
# The C ABI passes an 8- or 16-bit argument with its value widened to 32
# bits: sign-extended for i8 and i16, zero-extended for u8 and u16 (gcc's
# own code relies on it).  Each function returns the register, or the
# stack slot, as it arrived; the program looks at its low 32 bits.
        .text
        .globl  first_i8, first_u8, first_i16, first_u16
        .globl  second_i8, second_u16, seventh_i16, seventh_u8
        .type   first_i8, @function
first_i8:
first_u8:
first_i16:
first_u16:
        movq    %rdi, %rax
        ret
        .type   second_i8, @function
second_i8:
second_u16:
        movq    %rsi, %rax
        ret
        .type   seventh_i16, @function
seventh_i16:
seventh_u8:
        movq    8(%rsp), %rax
        ret
        .section .note.GNU-stack,"",@progbits

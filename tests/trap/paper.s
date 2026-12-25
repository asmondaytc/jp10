small:
.cfi_startproc
movslq %edi, %r11
cmpq %r11, %rdi
jne .Lsmall_fit1
movl %r11d, %eax
.Lsmall_fit1:
je .Lsmall_skip1
ud2
.Lsmall_skip1:
.Lsmall_exit:
ret
.cfi_endproc

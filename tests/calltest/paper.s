	cmpq	$2, %r12
	jle	.Lstart_if1_end
	movq	%rbx, %rdi
	movl	$5, %esi
	call	same
	cmpl	$1, %eax
	jne	.Lstart_if1_end
	movl	$1, %edi
	movl	$60, %eax
	syscall
.Lstart_if1_end:

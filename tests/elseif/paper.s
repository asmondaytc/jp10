	cmpq	$1, %rdi
	jne	.Lf_if1_else
	movl	$10, %eax
	jmp	.Lf_if1_end
.Lf_if1_else:
	cmpq	$2, %rdi
	jne	.Lf_if2_else
	cmpq	$0, %rax
	jne	.Lf_if3_end
	movl	$20, %eax
.Lf_if3_end:
	jmp	.Lf_if2_end
.Lf_if2_else:
	cmpq	$3, %rdi
	jne	.Lf_if4_else
	movl	$30, %eax
	jmp	.Lf_exit
.Lf_if4_else:
	movl	$40, %eax
.Lf_if4_end:
.Lf_if2_end:
.Lf_if1_end:

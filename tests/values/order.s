	.balign	8
	.type	one, @object
	.size	one, 40
one:
	.byte	255
	.zero	3
	.byte	1
	.zero	1
	.short	-2
	.quad	.Lstr1
	.zero	4
	.zero	4
	.quad	.Lstr2
	.quad	13826050856027422720
	.balign	2
	.type	two, @object
	.size	two, 8
two:
	.zero	1
	.zero	1
	.zero	2
	.zero	1
	.byte	98
	.zero	2
	.balign	8
	.type	three, @object
	.size	three, 8
three:
	.quad	.Lstr3
	.balign	8
	.type	four, @object
	.size	four, 16
four:
	.quad	word
	.quad	.Lstr4
	.balign	8
	.type	five, @object
	.size	five, 40
five:
	.zero	1
	.zero	3
	.zero	4
	.zero	8
	.short	1
	.short	65535
	.long	1065353216
	.zero	8
	.zero	8
	.balign	8
	.type	six, @object
	.size	six, 8
six:
	.quad	-7
	.type	word, @object
	.size	word, 5
word:
	.asciz	"word"
.Lstr1:
	.asciz	"stored first"
.Lstr2:
	.asciz	"written first"
.Lstr3:
	.asciz	"third"
.Lstr4:
	.asciz	"fourth"

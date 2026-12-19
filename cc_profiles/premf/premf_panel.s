	.am33_2
/* Our panel's case in the panel switch (0x60bdf1b8.. style): create the panel from our descriptor. */
	.equ	OBJ_ID, 0x60f0
	.text
	.global	premf_case
premf_case:
	call	GetGScreen,[],0
	mov	a0,d1
	mov	(8,sp),a0
	mov	OBJ_ID,d0
	mov	premf_desc,a1
	jmp	CI_TAIL
	.ifndef	EXT_BLOCK
	.balign	4
	.global	premf_desc
premf_desc:
	.space	44
	.endif

/* ram_copy.s — RAM tests only: stands in for the flash read (0x60073bd2, call X,[d2,d3,a2,a3],20; a0 = RAM, a1 = flash,
 * d0 = size): the blocks are in the blank section gap (the first over U_SHELL, both in om-emu's image). d0 = 0 (read), or 1 for any other request. */
	.am33_2
	.text
	.global	ram_copy
ram_copy:
	cmp	0x101,d1
	bne	9f
	cmp	16384,d0
	bne	9f
	cmp	EXT_FLASH,a1
	beq	2f
	mov	a1,d1				/* the second block, in two halves */
	sub	EXT2_FLASH,d1
	beq	3f
	cmp	16384,d1
	bne	9f
3:	mov	RAM_SRC2,a1
	add	d1,a1
	bra	4f
2:	mov	RAM_SRC,a1
4:	lsr	2,d0
1:	mov	(a1),d1
	mov	d1,(a0)
	inc4	a1
	inc4	a0
	add	-1,d0
	bne	1b
	ret	[d2,d3,a2,a3],20
9:	mov	1,d0
	ret	[d2,d3,a2,a3],20

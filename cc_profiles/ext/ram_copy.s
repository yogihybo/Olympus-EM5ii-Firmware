/* ram_copy.s — RAM tests only: stands in for the flash read (0x60073bd2, call X,[d2,d3,a2,a3],20; a0 = RAM, a1 = flash,
 * d0 = size): the block was loaded into the blank section gap over U_SHELL. d0 = 0 (read), or 1 for any other request. */
	.am33_2
	.text
	.global	ram_copy
ram_copy:
	cmp	EXT_FLASH,a1
	bne	2f
	cmp	16384,d0
	bne	9f
	mov	RAM_SRC,a1
	bra	3f
2:	cmp	EXT2_FLASH,a1
	bne	9f
	cmp	4096,d0
	bne	9f
	mov	RAM_SRC2,a1
3:	cmp	0x101,d1
	bne	9f
	lsr	2,d0
1:	mov	(a1),d1
	mov	d1,(a0)
	inc4	a1
	inc4	a0
	add	-1,d0
	bne	1b
	ret	[d2,d3,a2,a3],20
9:	mov	1,d0
	ret	[d2,d3,a2,a3],20

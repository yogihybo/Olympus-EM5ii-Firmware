/* SPDX-License-Identifier: Apache-2.0
 * block2_load.s — in the feature block: loads the second block (block2.s), up to 32 KiB, from flash 0x41420000 (notes/46).
 *
 * scheap_phyalloc gives 16 KiB at most, but its slots lie next to each other, 16448 B apart (16384 and 64 of spacing nothing
 * uses), so two neighbours are one run of 32832 B. Ask for up to 8 slots until two are neighbours, give the others back.
 * Then as flash_ext_loader.s: read, magic, size, CRC-32, relocations through the uncached alias, the cached alias compared,
 * init. Anything wrong: both slots back, and the first block goes on without it. Runs in ext_init, in the first loader's task.
 */
	.am33_2
	.equ	SLOT,		16448
	.equ	NSLOT,		-16448
	.equ	HALF,		16384
	.equ	EXT2_MAX,	32768
	.equ	EXT2_MAGIC,	0x59313145		/* "E11Y" */
	.equ	EXT2_FLASH,	0x41420000
	.equ	EXT2_HALF2,	0x41424000
	.equ	TRIES,		8

	.text
/* a0 = the second block (cached), 0 = none */
	.global	b2_load
b2_load:
	movm	[d2,d3,a2,a3],(sp)
	add	-44,sp				/* (0) the callees' return slot, (4) the lower slot, (12..43) the slots got */
	clr	d2				/* d2 = how many */
1:	mov	HALF,d0
	call	SCHEAP_PHYALLOC,[],4
	cmp	0,a0
	beq	8f
	mov	a0,d3				/* d3 = the new one */
	mov	d2,d0
	asl2	d0
	mov	sp,a1
	add	d0,a1
	mov	d3,(12,a1)
	mov	sp,a2
	add	12,a2
	mov	d2,d1				/* against each earlier one */
	inc	d2
2:	cmp	0,d1
	beq	3f
	mov	(a2),d0
	inc4	a2
	sub	d3,d0
	cmp	SLOT,d0
	beq	9f				/* it is just below that one */
	cmp	NSLOT,d0
	beq	4f
	add	-1,d1
	bra	2b
3:	cmp	TRIES,d2
	bne	1b
8:	clr	d3
	bra	9f
4:	add	NSLOT,d3			/* it is just above that one */
9:	mov	d3,(4,sp)

	mov	sp,a2				/* the others back; all of them if no two were neighbours */
	add	12,a2
5:	cmp	0,d2
	beq	7f
	mov	(a2),a0
	inc4	a2
	add	-1,d2
	mov	a0,d0
	sub	d3,d0
	cmp	0,d3
	beq	6f
	cmp	0,d0
	beq	5b
	cmp	SLOT,d0
	beq	5b
6:	call	SCHEAP_PHYFREE,[],4
	bra	5b
7:	cmp	0,d3
	beq	.Lb2_none

	mov	d3,a0				/* two reads of the size the first loader makes */
	mov	EXT2_FLASH,a1
	mov	HALF,d0
	mov	0x101,d1
	call	BML_FLASH_OP,[d2,d3,a2,a3],20
	exthu	d0
	cmp	0,d0
	bne	.Lb2_free
	mov	(4,sp),a0
	add	HALF,a0
	mov	EXT2_HALF2,a1
	mov	HALF,d0
	mov	0x101,d1
	call	BML_FLASH_OP,[d2,d3,a2,a3],20
	exthu	d0
	cmp	0,d0
	bne	.Lb2_free

	mov	(4,sp),a2			/* a2 = it, uncached: header as the first block's (flash_ext_loader.s) */
	mov	(a2),d0
	cmp	EXT2_MAGIC,d0
	bne	.Lb2_free
	mov	(4,a2),d2
	cmp	32,d2
	bcs	.Lb2_free
	cmp	EXT2_MAX,d2
	bhi	.Lb2_free
	movhu	(8,a2),d0
	movhu	(10,a2),d1
	add	d1,d1
	add	d0,d1
	cmp	d2,d1
	bhi	.Lb2_free

	mov	-1,d0				/* CRC-32 of [16, size) */
	mov	a2,a0
	add	16,a0
	mov	d2,d3
	add	-16,d3
1:	movbu	(a0),d1
	inc	a0
	xor	d1,d0
	mov	8,d1
2:	lsr	1,d0
	bcc	3f
	xor	0xedb88320,d0
3:	add	-1,d1
	bne	2b
	add	-1,d3
	bne	1b
	not	d0
	mov	(12,a2),d1
	cmp	d1,d0
	bne	.Lb2_free

	mov	a2,d3				/* d3 = it, cached */
	add	-0x40000000,d3
	movhu	(10,a2),d2
	movhu	(8,a2),d0
	mov	a2,a3
	add	d0,a3
4:	cmp	0,d2				/* the relocations: offset, and bit 15 = a call or jmp out to stock */
	beq	7f
	movhu	(a3),d0
	and	0x7fff,d0
	cmp	EXT2_MAX - 4,d0
	bhi	.Lb2_free
	mov	a2,a0
	add	d0,a0
	movbu	(3,a0),d1
	asl	8,d1
	movbu	(2,a0),d0
	or	d0,d1
	asl	8,d1
	movbu	(1,a0),d0
	or	d0,d1
	asl	8,d1
	movbu	(a0),d0
	or	d0,d1
	movhu	(a3),d0
	add	2,a3
	and	0x8000,d0
	beq	5f
	sub	d3,d1
	bra	6f
5:	add	d3,d1
6:	movbu	d1,(a0)
	lsr	8,d1
	movbu	d1,(1,a0)
	lsr	8,d1
	movbu	d1,(2,a0)
	lsr	8,d1
	movbu	d1,(3,a0)
	add	-1,d2
	bra	4b

7:	mov	(4,a2),d2			/* no stale line of an earlier owner may show through the cached alias */
	mov	a2,a0
	mov	d3,a1
8:	movbu	(a0),d0
	inc	a0
	movbu	(a1),d1
	inc	a1
	cmp	d0,d1
	bne	.Lb2_free
	add	-1,d2
	bne	8b

	mov	(16,a2),a0
	calls	(a0)				/* its init */
	mov	d3,a0
	ret	[d2,d3,a2,a3],60

.Lb2_free:
	mov	(4,sp),a0
	call	SCHEAP_PHYFREE,[],4
	mov	(4,sp),a0
	add	SLOT,a0
	call	SCHEAP_PHYFREE,[],4
.Lb2_none:
	mov	0,a0
	ret	[d2,d3,a2,a3],60

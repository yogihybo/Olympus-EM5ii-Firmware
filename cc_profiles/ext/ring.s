/* SPDX-License-Identifier: Apache-2.0
 * ring.s — the Color Creator wheel without its colours on a look (notes/54). The graphics chip draws the wheel from a sheet of pictures
 * that C3D_EXE reads from flash each time the wheel opens: 512 x 512, 8 x 8 tiles, bytes A, B, G, R. Its left half has two wheels: the
 * upper one (0xb1, clear centre) is drawn at slot 0, the lower one (0xb2, tinted) at slots 1-29. Here, right after the read, the lower
 * one becomes a grey copy of the upper one. Slot 0's stays as it is, and so does Partial Color's, whose task type is 1.
 *
 * Runs in C3D_EXE, on the other processor (its task table). Both blocks' code was written through the uncached alias, so it is in memory
 * for either; but it must use no variable of .work, which may sit in the first one's cache only. It writes the sheet and nothing else: heap
 * memory, by the uncached address the chip was given too. Only with a pack that fills all 29 slots: an empty slot is stock Color Creator,
 * where the colours mean something.
 *
 * From t_ring (stubs.s) by ext_ring (block.s). Site 0x60b083a6, the end of 0x60b08359(&buffer, &data, d0 = resource, &size): a0 = the resource {data, size}. The frame's ret at
 * 0x60b083ac gives d2, d3, a2, a3 back, so all registers are free here.
 */
	.equ	PACK,		0xa1c18afc		/* LOOKS.BIN in memory (uncached), 0 = none; +24 the number of looks */
	.equ	C3D_TYPE,	0x61b9ca38		/* the task's own: 2 = Color Creator */
	.equ	HALF,		512*256*4		/* from a pixel of the upper wheel to the lower one's */
	.equ	RUN,		256*8			/* the wheel's words in one row of tiles, and as many of the right half's */

	.text
	.global	wheel_grey
wheel_grey:
	mov	(a0),a2				/* the data */
	mov	(4,a0),d0			/* the three instructions the jmp replaced */
	mov	(12,sp),a0
	mov	d0,(a0)
	cmp	0,a2
	beq	9f
	cmp	HALF*2,d0
	bne	9f
	movbu	(C3D_TYPE),d0
	cmp	2,d0
	bne	9f
	mov	(PACK),d0
	cmp	0,d0
	beq	9f
	mov	d0,a0
	mov	(a0),d0
	cmp	0x42375045,d0			/* "EP7B" */
	bne	9f
	movhu	(24,a0),d0
	cmp	29,d0
	bcs	9f
	mov	pk_tab + 0x40000000,a0		/* and every extra pack too (packs.s): the sheet is for all of the rear dial's positions */
	mov	8,d1
1:	mov	(a0),d0
	inc4	a0
	cmp	0,d0
	beq	2f
	mov	d0,a1
	movhu	(24,a1),d0
	cmp	29,d0
	bcs	9f
2:	add	-1,d1
	bne	1b
	mov	a2,a3
	add	HALF,a3				/* where the lower wheel starts, and the upper half ends */
	mov	a3,a1
1:	mov	RUN,d3
2:	mov	(a2),d0				/* R << 24 | G << 16 | B << 8 | A */
	cmp	0,d0
	beq	3f
	mov	d0,d1				/* grey = (2 R + 5 G + B) / 8, near enough to how bright it looks */
	lsr	24,d1
	add	d1,d1
	mov	d0,d2
	lsr	8,d2
	extbu	d2
	add	d2,d1
	mov	d0,d2
	lsr	16,d2
	extbu	d2
	add	d2,d1
	asl2	d2
	add	d2,d1
	lsr	3,d1
	mov	d1,d2				/* the same in all three */
	asl	8,d2
	add	d2,d1
	asl	8,d2
	add	d2,d1
	asl	8,d1
	extbu	d0
	or	d1,d0
3:	mov	d0,(a1)
	inc4	a2
	inc4	a1
	add	-1,d3
	bne	2b
	add	RUN*4,a2			/* past the right half */
	add	RUN*4,a1
	cmp	a3,a2
	bcs	1b
	mov	(-4,a1),d0			/* a read back: the last write has arrived */
9:	jmp	RING_BACK

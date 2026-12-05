/* probe_pbcaller.s: RAM-only diagnostic for notes/26 (never flashed, never in the ladder).
 *
 * Replaces the .pbn section of cc_stub.s (same address, same symbol pb_name_hook, so the
 * L6g GetString site jump lands here). Built by make_pb_probe.py, which splices this file
 * in place of cc_stub.s's .pbn section.
 *
 * id != 1270, or no LOOKS.BIN: exactly the L6f path (jmp osd_name_hook, d0 intact).
 * id == 1270 with LOOKS.BIN loaded:
 *   P+7040  'PRB1'                     (magic)
 *   P+7044  call counter
 *   P+7048  mdr (GetString's caller)
 *   P+7052  sp at entry
 *   P+7056  64 stack words from the entry sp (256 B)
 *   P+7312  label text (UTF-16LE): the first two words of that snapshot that lie in the
 *           image (0x60021020..0x61481020) and differ from mdr, as 7 hex digits each with
 *           the leading '6' dropped ("0C2091A 0C761F1"); "?" if none.
 *   returns a0 = P+7312 through GetString's own exit (ret [d2],8).
 * Like GetString, only d0/d2/a0 change; d1, a1, mdr, d3, a2, a3, sp are kept. Stores go
 * only to P+7040..7345 (heap, not image RAM).
 */
	.equ	PRB_AREA,        7040
	.equ	PRB_TEXT,        272          /* P+7312 */
	.equ	PRB_WORDS,       64
	.equ	IMG_LO,          0x60021020
	.equ	IMG_HI,          0x61481020
	.section .pbn,"ax"
	.global	pb_name_hook, pbn_end
pb_name_hook:
	mov	d0,d2
	exthu	d2
	cmp	OSD_ID_CC,d2
	beq	1f
	jmp	osd_name_hook
1:	mov	(BSS_PACK_PTR),a0
	cmp	0,a0
	bne	2f
	jmp	osd_name_hook                /* no LOOKS.BIN: d0 still 1270 */
2:	movm	[d3,a2,a3],(sp)
	add	-20,sp                       /* (0)found (4)d1 (8)a1 (12)mdr (16)scan */
	mov	d1,(4,sp)
	mov	a1,(8,sp)
	mov	mdr,d0
	mov	d0,(12,sp)
	mov	a0,a2
	add	PRB_AREA,a2                  /* a2 = P+7040 */
	mov	0x31425250,d0                /* 'PRB1' */
	mov	d0,(a2)
	mov	(4,a2),d0
	add	1,d0
	mov	d0,(4,a2)
	mov	(12,sp),d0
	mov	d0,(8,a2)
	mov	sp,a0
	add	32,a0                        /* entry sp = sp + 20 + 12 */
	mov	a0,d0
	mov	d0,(12,a2)
	mov	a2,a1
	add	16,a1
	mov	PRB_WORDS,d3
3:	mov	(a0),d0
	mov	d0,(a1)
	add	4,a0
	add	4,a1
	add	-1,d3
	bne	3b

	mov	a2,a3
	add	PRB_TEXT,a3                  /* a3 = text out */
	mov	a2,a1
	add	16,a1                        /* a1 = snapshot scan */
	clr	d0
	mov	d0,(0,sp)
	mov	PRB_WORDS,d3
4:	mov	(a1),d0
	add	4,a1
	cmp	IMG_LO,d0
	bcs	6f
	cmp	IMG_HI,d0
	bcc	6f
	mov	(8,a2),d1
	cmp	d1,d0
	beq	6f
	mov	(0,sp),d1                    /* separator before the second address */
	cmp	0,d1
	beq	5f
	mov	0x20,d1
	movhu	d1,(a3)
	add	2,a3
5:	mov	d3,(16,sp)
	mov	d0,d1                        /* value */
	mov	24,d3                        /* 7 digits: shifts 24..0 */
7:	mov	d1,d0
	lsr	d3,d0
	and	15,d0
	cmp	10,d0
	bcs	8f
	add	7,d0
8:	add	0x30,d0
	movhu	d0,(a3)
	add	2,a3
	add	-4,d3
	cmp	0,d3
	bge	7b
	mov	(16,sp),d3
	mov	(0,sp),d0
	add	1,d0
	mov	d0,(0,sp)
	cmp	2,d0
	bcc	9f
6:	add	-1,d3
	bne	4b
9:	mov	(0,sp),d0
	cmp	0,d0
	bne	10f
	mov	0x3f,d0                      /* '?' */
	movhu	d0,(a3)
	add	2,a3
10:	clr	d0
	movhu	d0,(a3)                      /* NUL */
	mov	a2,a0
	add	PRB_TEXT,a0
	mov	(12,sp),d0
	mov	d0,mdr
	mov	(8,sp),a1
	mov	(4,sp),d1
	add	20,sp
	movm	(sp),[d3,a2,a3]
	ret	[d2],8
pbn_end:

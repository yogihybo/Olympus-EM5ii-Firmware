/* SPDX-License-Identifier: Apache-2.0
 * edit.s — every setting on the look info panel can be changed for the look it shows (lookinfo.s; notes/53, 55). With grain.s, whose keys
 * and list it shares: UP / DOWN choose the row, RIGHT opens it, UP / DOWN change the value. Some rows have two parts (a tint's colour, then its
 * strength): RIGHT goes to the second, LEFT back. OK keeps the value, LEFT, MENU, INFO or a dial put the old one back.
 *
 * Two copies of the 39 records (29 colour slots, 10 B&W stocks) lie in .work: own_rec as loaded, want_rec as they are to be. The panel
 * shows want_rec. Each step goes from there into the loader's heap copy of LOOKS.BIN at once, so that live view shows it, but only while no
 * photo is in work (gr_apply); until then it waits, grey. The file is never touched; all of it is gone when the camera is turned off.
 *
 * Live view: the matrix (B&W filter), the 12 colours (saturation) and the gamma (tints) are made from the record on every pass, the white
 * balance with every new image job. The tone curve has a key of its own (cc_stub.s cc_tone_tier1, P + 3084): with -1 there it is made anew.
 */
	.equ	TN_KEY,		3084
	.equ	NREC,		64 * NGR		/* want_rec - own_rec */
	.equ	T_MAX,		300			/* the lowest top of a box with two parts */

	.text
/* once: both copies from the pack a0. Uses d0, d1, a1 */
ed_init:
	mov	(ed_ok),d0
	cmp	0,d0
	bne	9f
	mov	1,d0
	mov	d0,(ed_ok)
	mov	own_rec,a1
	add	64,a0
	mov	16 * NCOL,d1
1:	mov	(a0),d0
	inc4	a0
	mov	d0,(a1)
	mov	d0,(NREC,a1)
	inc4	a1
	add	-1,d1
	bne	1b
	mov	(PACK),a0
	add	6400,a0
	mov	160,d1
2:	mov	(a0),d0
	inc4	a0
	mov	d0,(a1)
	mov	d0,(NREC,a1)
	inc4	a1
	add	-1,d1
	bne	2b
9:	retf	[],0

/* a0 = the record of the slot shown, as it is to be / as it was loaded. Uses d0, d1 */
ed_want:
	add	-4,sp
	call	gr_idx,[],0
	asl	6,d0
	mov	want_rec,a0
	add	d0,a0
	ret	[],4
ed_own:
	add	-4,sp
	call	gr_idx,[],0
	asl	6,d0
	mov	own_rec,a0
	add	d0,a0
	ret	[],4

/* a0 := the 64 bytes at a1; d0 = 1 if they differed */
ed_copy:
	movm	[d2,d3],(sp)
	mov	16,d1
	clr	d3
1:	mov	(a1),d0
	inc4	a1
	mov	(a0),d2
	cmp	d0,d2
	beq	2f
	mov	d0,(a0)
	mov	1,d3
2:	inc4	a0
	add	-1,d1
	bne	1b
	mov	d3,d0
	movm	(sp),[d2,d3]
	retf	[],0

/* a0 = the row the bar is on. Uses d0, d1 */
ed_cur:	mov	(li_rows),a0
	mov	(li_sel),d1
1:	movbu	(5,a0),d0
	cmp	d0,d1
	beq	2f
	add	6,a0
	bra	1b
2:	retf	[],0

/* ed_diff(a0 = row): d0 = 1 if the slot's setting there is not the look's own. ed_reset(a0 = row): its own again */
ed_diff:
	mov	(li_ro),d1			/* (the copies are LOOKS.BIN's) */
	cmp	0,d1
	beq	3f
	clr	d0
	retf	[],0
3:	clr	d1
	bra	1f
ed_reset:
	mov	1,d1
1:	movm	[d2,d3,a2,a3],(sp)
	add	-8,sp
	mov	d1,(4,sp)
	mov	a0,a3
	call	ed_own,[],0
	mov	a0,a2
	movbu	(3,a3),d2			/* its first byte in the record */
	movbu	(2,a3),d0
	mov	d0,a1
	add	ed_lens,a1
	movbu	(a1),d3				/* how many */
	add	d2,a2
	cmp	K_GLOW,d0
	bne	2f
	movbu	(47,a0),d0			/* and the glow's tint */
	movbu	(47 + NREC,a0),d1
	cmp	d0,d1
	beq	2f
	mov	(4,sp),d1
	cmp	0,d1
	beq	8f
	movbu	d0,(47 + NREC,a0)
2:	movbu	(a2),d0
	movbu	(NREC,a2),d1
	cmp	d0,d1
	beq	3f
	mov	(4,sp),d1
	cmp	0,d1
	beq	8f
	movbu	d0,(NREC,a2)
3:	inc	a2
	add	-1,d3
	bne	2b
	clr	d0
	ret	[d2,d3,a2,a3],24
8:	mov	1,d0
	ret	[d2,d3,a2,a3],24

/* ed_mark(d0 = y): the bar and the arrow on that row */
ed_mark:
	add	-4,sp
	mov	d0,(li_gy)
	add	4,d0
	or	27 << 16,d0
	mov	W_MARK,d1
	call	li_place,[],0
	mov	(li_gy),d0
	or	32 << 16,d0
	mov	W_ARW,d1
	call	li_place,[],0
	ret	[],4

/* ed_move(d0 = -1 / 1): to the row above or below */
ed_move:
	movm	[d2,a3],(sp)
	add	-4,sp
	mov	d0,d2
	call	ed_cur,[],0
	mov	a0,a3
	cmp	0,d2
	bgt	1f
	mov	(li_rows),d0			/* up */
	mov	a3,d1
	cmp	d0,d1
	beq	9f
	add	-6,a3
	bra	2f
1:	add	6,a3
	movhu	(a3),d0
	cmp	0,d0
	beq	9f
2:	movbu	(5,a3),d0
	mov	d0,(li_sel)
	mov	W_MARK,d0			/* hidden first, so that the old place is redrawn */
	clr	d1
	call	li_vis,[],0
	mov	W_ARW,d0
	clr	d1
	call	li_vis,[],0
	movhu	(a3),d0
	call	ed_mark,[],0
9:	ret	[d2,a3],12

/* RIGHT on a row. In a record without tones (byte 32 not 1: an old pack) saturation and tones are left alone: they lie elsewhere */
tn_open:
	movm	[d2],(sp)
	add	-4,sp
	call	ed_cur,[],0
	mov	a0,(tn_row)
	movbu	(2,a0),d2
	call	ed_want,[],0
	mov	a0,a1
	cmp	K_SAT,d2
	beq	1f
	cmp	K_TONE,d2
	bne	2f
1:	movbu	(32,a1),d0
	cmp	1,d0
	bne	9f
2:	mov	old_rec,a0
	call	ed_copy,[],0
	call	gr_idx,[],0
	mov	sat_d,a0
	add	d0,a0
	movbu	(a0),d0
	extb	d0
	mov	d0,(tn_d)
	mov	d0,(tn_dold)
	clr	d0
	mov	d0,(tn_part)
	inc	d0
	mov	d0,(tn_st)
	inc	d0
	mov	d0,(gr_open)
	call	tn_show,[],0
9:	ret	[d2],8

/* RIGHT in a box: to the second part, if there is one. LEFT: back to the first; d0 = 0 if it was there */
tn_next:
	add	-4,sp
	mov	(tn_two),d0
	cmp	0,d0
	beq	9f
	mov	d0,(tn_part)
	call	tn_bar,[],0
9:	ret	[],4
tn_back:
	mov	(tn_part),d0
	cmp	0,d0
	bne	1f
	retf	[],0
1:	add	-4,sp
	clr	d0
	mov	d0,(tn_part)
	call	tn_bar,[],0
	mov	1,d0
	ret	[],4

/* tn_step(d0 = -1 / 1) */
tn_step:
	movm	[d2,a2,a3],(sp)
	add	-8,sp
	mov	d0,d2
	call	ed_want,[],0
	mov	a0,a2
	mov	d2,d0
	call	ed_step,[],0
	cmp	0,d0
	beq	9f
	mov	(tn_row),a0
	movbu	(2,a0),d0
	cmp	K_SAT,d0
	bne	1f
	call	gr_idx,[],0
	mov	sat_d,a0
	add	d0,a0
	mov	(tn_d),d0
	movbu	d0,(a0)
	bra	4f
1:	mov	li_buf,a3			/* reads as the look's own: then it is that, byte for byte */
	call	tn_fmt,[],0
	clr	d0
	movbu	d0,(a3)
	call	ed_own,[],0
	mov	a0,a2
	mov	own_buf,a3
	call	tn_fmt,[],0
	clr	d0
	movbu	d0,(a3)
	mov	li_buf,a0
	mov	own_buf,a1
2:	movbu	(a0),d0
	inc	a0
	movbu	(a1),d1
	inc	a1
	cmp	d0,d1
	bne	4f
	cmp	0,d0
	bne	2b
	mov	(tn_row),a0
	call	ed_reset,[],0
4:	call	tn_write,[],0
	call	tn_bar,[],0
9:	ret	[d2,a2,a3],20

/* the change into the record now, or as soon as no photo is in work, and the panel's rows with it */
tn_write:
	add	-4,sp
	mov	1,d0
	mov	d0,(gr_pend)
	call	gr_apply,[],0
	call	li_update,[],0
	ret	[],4

/* leave the box with the value there was */
tn_cancel:
	add	-4,sp
	call	gr_close,[],0
	call	gr_idx,[],0
	mov	sat_d,a0
	add	d0,a0
	mov	(tn_dold),d0
	movbu	d0,(a0)
	call	ed_want,[],0
	mov	old_rec,a1
	call	ed_copy,[],0
	cmp	0,d0
	beq	9f
	call	tn_write,[],0
9:	ret	[],4

/* d0 = the byte d0 as -7..7, 0 if it is out of range (cc_stub.s tn_clamp7) */
ed_s7:	extb	d0
	add	7,d0
	cmp	15,d0
	bcs	1f
	mov	7,d0
1:	add	-7,d0
	retf	[],0

/* d0, d1 = A-B, G-M of the record a2 as the engine takes them (cc_stub.s cc_wb_shift): both 0 if it does not */
wb_get:
	movbu	(25,a2),d0
	and	0x81,d0
	cmp	1,d0
	bne	8f
	movbu	(26,a2),d0
	extb	d0
	add	7,d0
	cmp	15,d0
	bcc	8f
	movbu	(27,a2),d1
	extb	d1
	add	7,d1
	cmp	15,d1
	bcc	8f
	add	-7,d0
	add	-7,d1
	retf	[],0
8:	clr	d0
	clr	d1
	retf	[],0

/* d0 = colour d0 = 0..11's saturation in the record a0 (byte 32 = 1), 0 if there is none (cc_stub.s cc_selector_hook). Uses d1, a1 */
sat_get:
	movbu	(44,a0),d1
	cmp	1,d1
	bne	8f
	mov	d0,d1
	lsr	1,d1
	mov	d1,a1
	add	a0,a1
	movbu	(38,a1),d1
	btst	1,d0
	beq	1f
	lsr	4,d1
1:	asl	28,d1
	asr	28,d1
	mov	d1,d0
	add	5,d1
	cmp	11,d1
	bcs	9f
8:	clr	d0
9:	retf	[],0

/* ed_step(a2 = a record, d0 = -1 / 1): one step of the open row's open part; d0 = 1 if there was one to go */
ed_step:
	movm	[d2,d3,a2,a3],(sp)
	add	-20,sp
	mov	d0,d2
	mov	(tn_row),a0
	mov	(tn_part),d3
	movbu	(3,a0),d1
	movbu	(2,a0),d0
	cmp	K_TONE,d0
	beq	.Les_tone
	cmp	K_TINT,d0
	beq	.Les_tint
	cmp	K_WB,d0
	beq	.Les_wb
	cmp	K_GLOW,d0
	beq	.Les_glow
	cmp	K_FILTER,d0
	beq	.Les_filter
	bra	.Les_sat
.Les_ok:
	mov	1,d0
	ret	[d2,d3,a2,a3],36
.Les_no:
	clr	d0
	ret	[d2,d3,a2,a3],36

.Les_tone:
	add	d1,a2
	movbu	(a2),d0
	call	ed_s7,[],0
	add	d2,d0
	mov	d0,d1
	add	7,d1
	cmp	15,d1
	bcc	.Les_no
	movbu	d0,(a2)
	bra	.Les_ok

.Les_wb:
	call	wb_get,[],0
	cmp	0,d3
	bne	1f
	add	d2,d0
	mov	d0,d3
	bra	2f
1:	add	d2,d1
	mov	d1,d3
2:	add	7,d3
	cmp	15,d3
	bcc	.Les_no
	movbu	d0,(26,a2)
	movbu	d1,(27,a2)
	movbu	(25,a2),d0
	and	0x7e,d0
	or	1,d0
	movbu	d0,(25,a2)
	bra	.Les_ok

.Les_filter:	/* None, Yellow, Green, Red, by the red weight */
	movbu	(a2),d1
	mov	filters,a0
	clr	d0
1:	movbu	(a0),d3
	cmp	d1,d3
	beq	2f
	add	3,a0
	inc	d0
	cmp	4,d0
	bne	1b
	clr	d0
2:	add	d2,d0
	cmp	4,d0
	bcc	.Les_no
	mov	d0,d1
	add	d0,d0
	add	d1,d0
	mov	filters,a0
	add	d0,a0
	movbu	(a0),d0
	movbu	d0,(a2)
	movbu	(1,a0),d0
	movbu	d0,(1,a2)
	movbu	(2,a0),d0
	movbu	d0,(2,a2)
	bra	.Les_ok

.Les_glow:	/* Off, Bloom, Halation, Clarity; then 1..5 */
	movbu	(29,a2),d1
	mov	d1,d0
	add	-1,d0
	cmp	5,d0
	bcs	1f
	mov	3,d1				/* no strength yet */
	clr	d0
	movbu	d0,(28,a2)
	movbu	d1,(29,a2)
1:	cmp	0,d3
	bne	3f
	movbu	(28,a2),d0
	cmp	4,d0
	bcs	2f
	clr	d0
2:	add	d2,d0
	cmp	4,d0
	bcc	.Les_no
	movbu	d0,(28,a2)
	mov	d0,d3
	call	ed_own,[],0			/* the look's own kind keeps its tint; another is plain: a red halation, a neutral bloom */
	clr	d0
	movbu	(28,a0),d1
	cmp	d1,d3
	bne	4f
	movbu	(47,a0),d0
4:	movbu	d0,(47,a2)
	bra	.Les_ok
3:	add	d2,d1
	mov	d1,d0
	add	-1,d0
	cmp	5,d0
	bcc	.Les_no
	movbu	d1,(29,a2)
	bra	.Les_ok

.Les_tint:	/* Off and the 12 colours, round and round; then -5..5 without 0 */
	add	d1,a2
	movbu	(a2),d1
	mov	d1,a3
	and	15,d1				/* d1 = colour */
	mov	a3,d0
	asl	24,d0
	asr	28,d0				/* d0 = strength, 0 = off */
	cmp	12,d1
	bcc	1f
	mov	d0,a0
	add	5,a0
	cmp	11,a0
	bcs	2f
1:	clr	d0
2:	cmp	0,d3
	bne	5f
	cmp	0,d0
	beq	3f
	mov	d0,(tn_st)			/* kept over Off */
	inc	d1
	bra	4f
3:	clr	d1
4:	add	d2,d1				/* 0 = off, colour + 1 */
	bge	6f
	mov	12,d1
6:	cmp	13,d1
	bne	7f
	clr	d1
7:	clr	d0
	add	-1,d1
	cmp	-1,d1
	bne	8f
	clr	d1
	bra	9f
8:	mov	(tn_st),d0
9:	asl	4,d0
	or	d1,d0
	movbu	d0,(a2)
	bra	.Les_ok
5:	add	d2,d0
	bne	6f
	add	d2,d0
6:	mov	d0,a0
	add	5,a0
	cmp	11,a0
	bcc	.Les_no
	bra	9b

.Les_sat:	/* all 12 colours by one, each as far as it goes: from the look's own by tn_d */
	mov	(tn_d),d0
	add	d2,d0
	mov	d0,(4,sp)			/* the new shift */
	clr	d0
	mov	d0,(8,sp)			/* any change? */
	call	ed_own,[],0
	mov	a0,(12,sp)
	clr	d3
1:	mov	(12,sp),a0
	mov	d3,d0
	call	sat_get,[],0
	mov	(tn_d),d1
	add	d0,d1
	mov	d1,a3
	mov	(4,sp),d1
	add	d1,d0
	cmp	5,d0				/* new and old value, -5..5 */
	ble	2f
	mov	5,d0
2:	cmp	-5,d0
	bge	2f
	mov	-5,d0
2:	mov	a3,d1
	cmp	5,d1
	ble	2f
	mov	5,d1
2:	cmp	-5,d1
	bge	2f
	mov	-5,d1
2:	cmp	d0,d1
	beq	2f
	mov	1,d1
	mov	d1,(8,sp)
2:	mov	d3,d1
	lsr	1,d1
	mov	d1,a0
	add	sat_new,a0
	and	15,d0
	btst	1,d3
	beq	3f
	asl	4,d0
	movbu	(a0),d1
	or	d1,d0
3:	movbu	d0,(a0)
	inc	d3
	cmp	12,d3
	bne	1b
	mov	(8,sp),d0
	cmp	0,d0
	beq	.Les_no
	mov	(4,sp),d0
	mov	d0,(tn_d)
	add	38,a2
	mov	sat_new,a1
	mov	1,d1
	cmp	0,d0
	bne	4f
	mov	(12,sp),a1			/* no shift: the look's own seven bytes */
	add	38,a1
	movbu	(6,a1),d1
4:	movbu	d1,(6,a2)
	mov	6,d1
5:	movbu	(a1),d0
	inc	a1
	movbu	d0,(a2)
	inc	a2
	add	-1,d1
	bne	5b
	bra	.Les_ok

/* the open row's value in the record a2, as on the panel, at a3 */
tn_fmt:
	movm	[d2],(sp)
	add	-4,sp
	mov	(tn_row),a0
	movbu	(3,a0),d2
	movbu	(2,a0),d0
	asl2	d0
	mov	d0,a0
	add	kinds,a0
	mov	(a0),a0
	calls	(a0)
	ret	[d2],8

/* the open part's value: what comes last is what UP / DOWN change. tn_two = 1 if RIGHT leads on */
tn_text:
	movm	[d2,d3],(sp)
	add	-4,sp
	clr	d0
	mov	d0,(tn_two)
	mov	(tn_part),d3
	mov	(tn_row),a0
	movbu	(2,a0),d0
	cmp	K_WB,d0
	beq	3f
	mov	d0,d2
	call	tn_fmt,[],0
	cmp	K_GLOW,d2
	beq	1f
	cmp	K_TINT,d2
	bne	9f
1:	cmp	0,d0				/* off, or the second part: all of it */
	beq	9f
	cmp	0,d3
	bne	9f
2:	add	-1,a3				/* the first part: without the strength */
	movbu	(a3),d0
	cmp	0x20,d0
	bne	2b
	bra	8f
3:	call	wb_get,[],0
	cmp	0,d3
	bne	4f
	mov	d0,d2
	mov	s_ab - strs,d0
	call	li_cat,[],0
	mov	d2,d0
	call	li_num,[],0
	bra	8f
4:	mov	d1,d2
	mov	s_gm - strs,d0
	call	li_cat,[],0
	mov	d2,d0
	call	li_num,[],0
	bra	9f
8:	mov	s_next,a1
	call	li_cats,[],0
	mov	1,d0
	mov	d0,(tn_two)
9:	ret	[d2,d3],12

/* d0 = 1 if the open row can have two parts */
tn_is2:	mov	(tn_row),a0
	movbu	(2,a0),d0
	cmp	K_GLOW,d0
	beq	1f
	cmp	K_WB,d0
	beq	1f
	cmp	K_TINT,d0
	beq	1f
	clr	d0
	retf	[],0
1:	mov	1,d0
	retf	[],0

/* the box: grain.s's frame, ground and bar, the value with an arrow above and below; with two parts a line more, for the look's own */
tn_show:
	movm	[d2,d3],(sp)
	add	-4,sp
	mov	W_ARW,d0
	clr	d1
	call	li_vis,[],0
	mov	(li_gy),d2
	add	-36,d2
	mov	100 << 16,d3
	call	tn_is2,[],0
	cmp	0,d0
	beq	1f
	mov	130 << 16,d3
	cmp	T_MAX,d2
	ble	1f
	mov	T_MAX,d2
1:	mov	d2,(tn_top)
	mov	d2,d0
	or	d3,d0
	mov	W_PF,d1
	call	li_place,[],0
	mov	d2,d0
	add	2,d0
	or	d3,d0
	sub	4 << 16,d0
	mov	W_PG,d1
	call	li_place,[],0
	mov	d2,d0
	add	36,d0
	or	30 << 16,d0
	mov	W_PS,d1
	call	li_place,[],0
	mov	W_PT,d0
	mov	s_up,a1
	call	li_text,[],0
	mov	W_PT + 2,d0
	mov	s_down,a1
	call	li_text,[],0
	call	tn_bar,[],0
	ret	[d2,d3],12

/* the box's value, and the look's own if that is another: beside it, "+6 (+4)", or on the box's last line; and which arrows there are */
tn_bar:
	movm	[d2,d3,a2,a3],(sp)
	add	-4,sp
	mov	(tn_row),a0
	call	ed_diff,[],0
	mov	d0,d2
	call	tn_is2,[],0
	mov	d0,d3
	call	ed_want,[],0
	mov	a0,a2
	mov	li_buf,a3
	call	tn_text,[],0
	cmp	0,d3
	bne	1f
	cmp	0,d2
	beq	1f
	mov	0x20,d0
	movbu	d0,(a3)
	inc	a3
	call	tn_ownp,[],0
1:	clr	d0
	movbu	d0,(a3)
	mov	34,d0
	mov	W_PT + 1,d1
	call	tn_line,[],0
	cmp	0,d3
	beq	3f
	cmp	0,d2
	beq	2f
	mov	li_buf,a3
	call	tn_ownp,[],0
	clr	d0
	movbu	d0,(a3)
	mov	96,d0
	mov	W_PT + 3,d1
	call	tn_line,[],0
	bra	3f
2:	mov	W_PT + 3,d0
	clr	d1
	call	li_vis,[],0
3:	mov	W_PT,d0
	mov	1,d1
	call	tn_arrow,[],0
	mov	W_PT + 2,d0
	mov	-1,d1
	call	tn_arrow,[],0
	ret	[d2,d3,a2,a3],20

/* tn_line(d0 = how far under the box's top, d1 = widget): li_buf there. Hidden while it changes: what lies under the box may have been redrawn */
tn_line:
	movm	[d2,d3],(sp)
	add	-4,sp
	mov	d0,d2
	mov	d1,d3
	mov	d3,d0
	clr	d1
	call	li_vis,[],0
	mov	d3,d0
	mov	li_buf,a1
	call	li_text,[],0
	mov	(tn_top),d0
	add	d2,d0
	or	32 << 16,d0
	mov	d3,d1
	call	li_place,[],0
	ret	[d2,d3],12

/* "(the look's own)" at a3 */
tn_ownp:
	movm	[a2],(sp)
	add	-4,sp
	mov	0x28,d0
	movbu	d0,(a3)
	inc	a3
	call	ed_own,[],0
	mov	a0,a2
	call	tn_fmt,[],0
	mov	0x29,d0
	movbu	d0,(a3)
	inc	a3
	ret	[a2],8

/* tn_arrow(d0 = widget, d1 = -1 / 1): shown if there is a step that way: tried on a copy */
tn_arrow:
	movm	[d2,d3,a2],(sp)
	add	-8,sp
	mov	d0,d2
	mov	d1,d3
	mov	(tn_d),d0
	mov	d0,(4,sp)
	call	ed_want,[],0
	mov	a0,a1
	mov	try_rec,a0
	call	ed_copy,[],0
	mov	try_rec,a2
	mov	d3,d0
	call	ed_step,[],0
	mov	(4,sp),d1
	mov	d1,(tn_d)
	cmp	0,d0
	bne	1f
	mov	d2,d0
	clr	d1
	call	li_vis,[],0
	ret	[d2,d3,a2],20
1:	mov	(tn_top),d0			/* up: 32 px above the value, down: 32 below */
	add	34,d0
	asl	5,d3
	sub	d3,d0
	or	32 << 16,d0
	mov	d2,d1
	call	li_place,[],0
	ret	[d2,d3,a2],20

ed_lens:	.byte	7, 1, 2, 3, 1, 1, 3		/* by kind (K_*): the bytes a row has in a record, from its offset */
filters:	.byte	38, 76, 14, 58, 66, 4, 24, 94, 10, 96, 30, 2	/* the built-in stocks' own four mixes (cc_stub.s bw_table) */
s_next:		.asciz	" @A02B@"
	.balign	2

	.section .work, "aw", @nobits
	.balign	4
	.global	li_sel, own_rec, want_rec, tn_part, tn_two, sat_d
li_sel:		.space	4			/* the row the bar is on, by its number (ROW): 0 saturation or filter, 1 grain, 2 glow, .. */
ed_ok:		.space	4			/* the copies are made */
tn_row:		.space	4			/* the open row */
tn_part:	.space	4			/* its open part, 0 / 1 */
tn_two:		.space	4
tn_top:		.space	4			/* the box's top */
tn_d:		.space	4			/* the saturation's shift, and as the box opened */
tn_dold:	.space	4
tn_st:		.space	4			/* a tint's strength while it is off */
own_rec:	.space	NREC
want_rec:	.space	NREC
old_rec:	.space	64			/* the slot's record as the box opened */
try_rec:	.space	64
sat_new:	.space	8
own_buf:	.space	32
sat_d:		.space	40			/* per slot */
	.text

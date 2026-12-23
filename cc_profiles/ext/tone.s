/* SPDX-License-Identifier: Apache-2.0
 * tone.s — highlights, midtones and shadows for one look, on the look info panel (lookinfo.s; notes/53). With grain.s, whose keys and
 * waiting it shares: UP / DOWN choose the row, RIGHT opens it, UP / DOWN change the value and each step is written at once, so that live
 * view shows it; OK keeps it, LEFT, MENU, INFO or a dial put the old value back.
 *
 * As the grain: per slot, until the camera is turned off, in the loader's heap copy of LOOKS.BIN only (bytes 35..37), and only while no
 * photo is in work. The look's own value again = no choice. Live view builds its tone curve anew when the slot or Vivid changes, by a
 * key the tone hook keeps in the pack's block (cc_stub.s cc_tone_tier1, P + 3084): with -1 there it does so on its next pass.
 */
	.equ	TN_KEY,		3084
	.equ	TN_DEF,		120			/* tn_def - tn_ovr */
	.equ	TN_HAS,		240
	.equ	NSEL,		4			/* the rows that can be changed: grain, the three tones */

	.text
/* d0 = which of them the row a3 is (0 grain, 1..3), or 255. Uses d1 */
ed_row:	movbu	(2,a3),d1
	clr	d0
	cmp	K_GRAIN,d1
	beq	1f
	mov	255,d0
	cmp	K_TONE,d1
	bne	1f
	movbu	(3,a3),d0
	add	-34,d0
1:	retf	[],0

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

/* ed_move(d0 = -1 / 1): to the row above or below that can be changed */
ed_move:
	movm	[a3],(sp)
	add	-4,sp
	mov	(li_sel),d1
	add	d1,d0
	cmp	NSEL,d0
	bcc	9f
	mov	d0,(li_sel)
	mov	W_MARK,d0			/* hidden first, so that the old place is redrawn */
	clr	d1
	call	li_vis,[],0
	mov	W_ARW,d0
	clr	d1
	call	li_vis,[],0
	mov	(li_rows),a3
1:	movhu	(a3),d0
	cmp	0,d0
	beq	9f
	call	ed_row,[],0
	mov	(li_sel),d1
	cmp	d0,d1
	beq	2f
	add	6,a3
	bra	1b
2:	movhu	(a3),d0
	call	ed_mark,[],0
9:	ret	[a3],8

/* d0 = 40 t + the slot the panel shows, for the tone d0 = t = 0..2. Uses d1, a1 */
tn_pos:	add	-4,sp
	asl	3,d0
	mov	d0,a1
	asl	2,d0
	add	d0,a1
	call	gr_idx,[],0
	add	a1,d0
	ret	[],4

/* d0 = the look's own value for the place d0, whatever was chosen; as tn_want */
tn_own:
	mov	tn_ovr,a1
	add	d0,a1
	bra	1f
/* d0 = the value the place d0 is to have, as the engine takes it (out of range = 0): the choice, else the look's own; a0 = the
   record's byte. Uses d1, a1 */
tn_want:
	mov	tn_ovr,a1
	add	d0,a1
	movbu	(a1),d0
	cmp	0,d0
	beq	1f
	add	-8,d0
	retf	[],0
1:	movbu	(TN_HAS,a1),d1
	cmp	0,d1
	bne	2f
	movbu	(a0),d0
	bra	3f
2:	movbu	(TN_DEF,a1),d0
3:	extb	d0
	mov	d0,d1
	add	7,d1
	cmp	15,d1
	bcs	4f
	clr	d0
4:	retf	[],0

/* the open row: tn_at = its place, a0 = its byte in the record. Uses d0, d1, a1 */
tn_cur:	add	-4,sp
	mov	(li_sel),d0
	add	-1,d0
	call	tn_pos,[],0
	mov	d0,(tn_at)
	call	gr_idx,[],0
	call	gr_rec,[],0
	mov	(li_sel),d0
	add	34,d0
	add	d0,a0
	ret	[],4

/* RIGHT on a tone row. A record without tones (byte 32 not 1: an old pack, whose saturation lies there) is left alone */
tn_open:
	add	-4,sp
	call	gr_idx,[],0
	call	gr_rec,[],0
	movbu	(32,a0),d0
	cmp	1,d0
	bne	9f
	call	tn_cur,[],0
	mov	(tn_at),d0
	mov	tn_ovr,a1
	add	d0,a1
	movbu	(a1),d0
	mov	d0,(tn_old)
	mov	2,d0
	mov	d0,(gr_open)
	call	tn_show,[],0
9:	ret	[],4

/* tn_step(d0 = -1 / 1) */
tn_step:
	movm	[d2,d3,a2],(sp)
	add	-4,sp
	mov	d0,d2
	call	tn_cur,[],0
	mov	a0,a2
	mov	(tn_at),d0
	call	tn_want,[],0
	add	d0,d2				/* d2 = the new value */
	mov	d2,d0
	add	7,d0
	cmp	15,d0
	bcc	9f
	mov	(tn_at),d3
	add	tn_ovr,d3
	mov	d3,a1
	movbu	(TN_HAS,a1),d0
	cmp	0,d0
	bne	1f
	movbu	(a2),d0				/* the look's own, the first time */
	movbu	d0,(TN_DEF,a1)
	mov	1,d0
	movbu	d0,(TN_HAS,a1)
1:	clr	d0				/* the look's own value again is no choice */
	movbu	d0,(a1)
	mov	(tn_at),d0
	mov	a2,a0
	call	tn_want,[],0
	mov	d3,a1
	cmp	d0,d2
	beq	2f
	mov	d2,d0
	add	8,d0
	movbu	d0,(a1)
2:	call	tn_write,[],0
	call	tn_bar,[],0
9:	ret	[d2,d3,a2],16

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
	mov	(tn_at),d0
	mov	tn_ovr,a1
	add	d0,a1
	movbu	(a1),d1
	mov	(tn_old),d0
	cmp	d0,d1
	beq	9f
	movbu	d0,(a1)
	call	tn_write,[],0
9:	ret	[],4

/* gr_apply's part: every tone that was ever changed, then the key that makes live view build its curve anew */
tn_apply:
	movm	[d2,d3,a2],(sp)
	add	-4,sp
	mov	tn_ovr,a2
	clr	d3
1:	clr	d2
2:	movbu	(TN_HAS,a2),d0
	cmp	0,d0
	beq	5f
	mov	d2,d0
	call	gr_rec,[],0
	add	d3,a0
	movbu	(a2),d0
	cmp	0,d0
	beq	3f
	add	-8,d0
	bra	4f
3:	movbu	(TN_DEF,a2),d0
4:	movbu	d0,(35,a0)
5:	inc	a2
	inc	d2
	cmp	40,d2
	bne	2b
	inc	d3
	cmp	3,d3
	bne	1b
	mov	(PACK),a0
	mov	-1,d0
	mov	d0,(TN_KEY,a0)
	ret	[d2,d3,a2],16

/* the box: grain.s's frame, ground and bar, the value on the row with an arrow above and below */
tn_show:
	movm	[d2],(sp)
	add	-4,sp
	mov	W_ARW,d0
	clr	d1
	call	li_vis,[],0
	mov	(li_gy),d2
	mov	d2,d0
	add	-36,d0
	or	100 << 16,d0
	mov	W_PF,d1
	call	li_place,[],0
	mov	d2,d0
	add	-34,d0
	or	96 << 16,d0
	mov	W_PG,d1
	call	li_place,[],0
	mov	d2,d0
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
	ret	[d2],8

/* the box's value, the look's own beside it if that is another: "+6 (+4)"; and which arrows there are */
tn_bar:
	movm	[d2,a3],(sp)
	add	-4,sp
	call	tn_cur,[],0
	mov	(tn_at),d0
	call	tn_want,[],0
	mov	d0,d2
	mov	li_buf,a3
	call	li_num,[],0
	mov	(tn_at),d0
	mov	tn_ovr,a1
	add	d0,a1
	movbu	(a1),d1
	cmp	0,d1
	beq	1f
	mov	0x20,d1
	movbu	d1,(a3)
	inc	a3
	mov	0x28,d1
	movbu	d1,(a3)
	inc	a3
	call	tn_own,[],0
	call	li_num,[],0
	mov	0x29,d0
	movbu	d0,(a3)
	inc	a3
1:	clr	d0
	movbu	d0,(a3)
	mov	W_PT + 1,d0			/* hidden while it changes: what lies under the box may have been redrawn */
	clr	d1
	call	li_vis,[],0
	mov	W_PT + 1,d0
	mov	li_buf,a1
	call	li_text,[],0
	mov	(li_gy),d0
	add	-2,d0
	or	32 << 16,d0
	mov	W_PT + 1,d1
	call	li_place,[],0
	mov	W_PT,d0
	mov	7,d1
	call	tn_arrow,[],0
	mov	W_PT + 2,d0
	mov	-7,d1
	call	tn_arrow,[],0
	ret	[d2,a3],12

/* tn_arrow(d0 = widget, d1 = the limit it points to): shown unless the value d2 is there */
tn_arrow:
	add	-4,sp
	cmp	d1,d2
	bne	1f
	clr	d1
	call	li_vis,[],0
	ret	[],4
1:	mov	d0,d1
	add	-(W_PT + 1),d0			/* -1 / 1: 30 px above or below */
	asl	5,d0
	mov	(li_gy),a0
	add	d0,a0
	mov	a0,d0
	add	-2,d0
	or	32 << 16,d0
	call	li_place,[],0
	ret	[],4

/* a * at a3 if the place d0 has a choice; d0 = 1 then. Uses a0 */
tn_star:
	mov	tn_ovr,a0
	add	d0,a0
	movbu	(a0),d0
	cmp	0,d0
	beq	1f
	mov	0x2a,d0
	movbu	d0,(a3)
	inc	a3
	mov	1,d0
1:	retf	[],0

	.section .work, "aw", @nobits
	.balign	4
	.global	li_sel, tn_ovr
li_sel:		.space	4			/* the row the bar is on: 0 grain, 1 highlights, 2 midtones, 3 shadows */
tn_at:		.space	4			/* the open row's place in the tables */
tn_old:		.space	4			/* its choice as the box opened */
tn_ovr:		.space	120			/* 3 x 40, by tone and slot: 0 = the look's own, else the value + 8 */
tn_def:		.space	120			/* the look's own byte */
tn_has:		.space	120			/* 1 once it was changed: tn_def is set */
	.text

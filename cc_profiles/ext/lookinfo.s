/* SPDX-License-Identifier: Apache-2.0
 * lookinfo.s — the look info panel on the Color Creator wheel (GUI state 0x0202, panel 129; notes/51).
 *
 * INFO shows and hides the settings of the look the wheel is on, from its LOOKS.BIN record. Stock INFO there only closes
 * the wheel, as OK does. Everything on it is a stock label (class 0x8010): the box, the divider lines and the colour bars
 * are labels without text and with a fill colour (descriptor +0x34 = 0, +0x38 = palette index; widget +0xa6, +0xa8).
 *
 * Child 2 of parent 2 serves every Multifunction screen: wheel_enter and wheel_key do the stock thing first, and ours only
 * when the function is Color Creator (5032) and a pack is loaded. All run in the menu task, as the stock handlers.
 * Frames: (0,sp) is always the callees' return slot.
 */
	.am33_2
	.equ	FN_SEL,		0x615f7730		/* u16: the function the state serves */
	.equ	FN_CC,		5032
	.equ	PANEL_NO,	0x615f7be0		/* u16: the panel showing */
	.equ	SET_RECT,	0x60bb4896		/* GControl +0x2c: a1 = {s16 left, top, right, bottom}, inclusive */
	.equ	WHEEL_KEY,	0x60ccd287		/* stock handler 5 */
	.equ	WHEEL_ENTER,	0x60ccd05a		/* stock enter hook of child 2 */
	.equ	WHEEL_CTL,	0x615f7724		/* the wheel's controller: +4 its model, which has a list of functions (+4, 3 of them) that fill the
							   message to the panel (+32: the swatch's, sign's and figure's picture + 1, 0 = hide; ..) */
	.equ	WHEEL_MSG2,	0x60c77436		/* the second of the list */
	.equ	WHEEL_MSG3,	0x60c77482		/* the last */
	.equ	ID0,		0x310
	.equ	TM_WHEEL,	500			/* the GUI timer that closes the wheel: stock starts it again on every key it gets */
	.equ	EV_SHOWN,	0x9749			/* comes a moment after the wheel opens; stock starts its time on it too */
	.equ	TM_STOCK,	8000			/* ms */
	.equ	TM_PANEL,	60000			/* while the panel shows: there is something to read, and our keys never reach stock */
	.equ	X0,		52
	.equ	Y0,		52
	.equ	XT,		X0 + 16
	.equ	WT,		328
	.equ	MID,		144			/* the colour bars' zero line */
	.equ	NBAR,		12
	.equ	NROW,		9
	/* widgets, in drawing order */
	.equ	W_BOX,		0
	.equ	W_MARK,		1			/* the bar on the row that can be changed (grain.s) */
	.equ	W_LINE,		2			/* 4 */
	.equ	W_HEAD,		6
	.equ	W_ZERO,		7
	.equ	W_BAR,		8			/* 12 */
	.equ	W_LAB,		20			/* 9 */
	.equ	W_VAL,		29			/* 9 */
	.equ	W_ARW,		38			/* its arrow */
	.equ	W_HINT,		39
	.equ	W_DF,		40			/* the front and the rear dial's words */
	.equ	W_DR,		41
	.equ	W_PF,		42			/* grain.s's list: frame, ground, bar, 4 words */
	.equ	W_PG,		43
	.equ	W_PS,		44
	.equ	W_PT,		45
	.equ	NWID,		49
	.equ	R_GRAIN,	1			/* rows (ROW) */
	.equ	R_GLOW,		2
	/* kinds of rows */
	.equ	K_SAT,		0
	.equ	K_GRAIN,	1
	.equ	K_GLOW,		2
	.equ	K_WB,		3
	.equ	K_TONE,		4
	.equ	K_TINT,		5
	.equ	K_FILTER,	6
	.equ	DESC,		104			/* a label's descriptor and its two rects */
	.equ	DESC_W,		DESC / 4
	/* text colours: the font draws its edges in the next two palette entries, so these are the heads of such ramps */
	.equ	C_WHITE,	22
	.equ	C_ON,		1			/* (229, 255, 0) */
	.equ	C_OFF,		25			/* light grey (195, 205, 220) */

	.text
strs:	/* the panel's words: named by their offset here, one byte (before the code, so that it is a constant) */
s_bw:		.asciz	"BW "
s_sat:		.asciz	"Saturation"
s_grain:	.asciz	"Grain"
s_glow:		.asciz	"Glow"
s_wb:		.asciz	"WB shift"
s_hi:		.asciz	"Highlights"
s_mid:		.asciz	"Midtones"
s_sh:		.asciz	"Shadows"
s_htint:	.asciz	"Highlight tint"
s_stint:	.asciz	"Shadow tint"
s_filter:	.asciz	"Filter"
s_none:		.asciz	"None"
s_fine:		.asciz	"Fine"
s_film:		.asciz	"Film"
s_bloom:	.asciz	"Bloom"
s_halo:		.asciz	"Halation"
s_clar:		.asciz	"Clarity"
s_ab:		.asciz	"A-B "
s_gm:		.asciz	"G-M "
s_yellow:	.asciz	"Yellow"
s_orange:	.asciz	"Orange"
s_verm:		.asciz	"Vermilion"
s_red:		.asciz	"Red"
s_mag:		.asciz	"Magenta"
s_violet:	.asciz	"Violet"
s_blue:		.asciz	"Blue"
s_azure:	.asciz	"Azure"
s_cyan:		.asciz	"Cyan"
s_teal:		.asciz	"Teal"
s_green:	.asciz	"Green"
s_lime:		.asciz	"Lime"
s_offw:		.asciz	"Off"
s_default:	.asciz	"Default"
strs_end:
	.if	strs_end - strs > 255
	.error	"too many words"
	.endif
	.balign	2

/* enter hook of state 0x0202 */
	.global	wheel_enter
wheel_enter:
	add	-12,sp
	mov	WHEEL_ENTER,a1
	calls	(a1)
	mov	d0,(4,sp)
	clr	d0
	mov	d0,(li_panel)			/* a new panel: its widgets are to make */
	mov	d0,(gr_open)
	mov	d0,(gr_eat)
	call	li_update,[],0
	call	li_stay,[],0
	mov	(4,sp),d0
	ret	[],12

/* every key and event stock handler 5 gets in state 0x0202: d0 = the code, a0 = the machine, d1 / a1 = its arguments */
	.global	wheel_key
wheel_key:
	movm	[d2,d3,a2,a3],(sp)
	add	-16,sp
	mov	d0,d2
	mov	a0,(4,sp)
	mov	a1,(8,sp)
	mov	d1,(12,sp)
	call	li_ours,[],0
	cmp	0,d0
	beq	1f
	mov	d2,d0
	call	gr_key,[],0			/* the panel's own keys (grain.s) */
	cmp	0,d0
	bne	2f
1:	cmp	0x9014,d2			/* INFO, and its release */
	beq	1f
	cmp	0x9015,d2
	bne	3f
1:	call	li_ours,[],0
	cmp	0,d0
	beq	3f				/* another function, or no pack: as stock */
	cmp	0x9014,d2
	bne	2f
	mov	(li_have),d0			/* no look in this slot: nothing to show or hide */
	cmp	0,d0
	beq	2f
	mov	(li_on),d0
	xor	1,d0
	mov	d0,(li_on)
	call	li_update,[],0
2:	mov	d2,d0
	call	li_hold,[],0
	clr	d0
	bra	9f
3:	mov	d2,d0
	mov	(12,sp),d1
	mov	(4,sp),a0
	mov	(8,sp),a1
	mov	WHEEL_KEY,a2
	calls	(a2)
	mov	d0,d3
	exthu	d0
	cmp	0,d0				/* a new state: the wheel is going */
	bne	4f
	call	li_update,[],0
	mov	d2,d0
	call	li_hold,[],0
4:	mov	d3,d0
9:	ret	[d2,d3,a2,a3],32

/* the wheel's own closing time again after the key or dial d0: the long one while the panel shows; the stock one when INFO hides it (the other
 * keys are then stock's, which does that itself). li_stay: the same without a key, as the wheel opens. Uses d0, d1, a0, a1 */
li_hold:
	cmp	EV_SHOWN,d0
	beq	li_stay
	mov	d0,d1
	lsr	8,d1
	cmp	0x90,d1
	bne	9f
	cmp	EV_INFO,d0
	bne	li_stay
	mov	(li_mode),d0
	cmp	0,d0
	bne	li_stay
	mov	TM_STOCK,d1
	bra	1f
li_stay:
	mov	(li_mode),d0
	cmp	0,d0
	beq	9f
	mov	TM_PANEL,d1
1:	add	-8,sp
	mov	d1,(4,sp)
	call	li_ours,[],0			/* li_mode is only ours on this screen */
	cmp	0,d0
	beq	8f
	mov	TM_WHEEL,d0
	mov	(4,sp),d1
	call	TIMER_START,[d2,d3],12
8:	ret	[],8
9:	retf	[],0

/* d0 = 1 on the Color Creator wheel with a pack loaded (then a0 = the pack). Uses d1 */
li_ours:
	movhu	(FN_SEL),d1
	cmp	FN_CC,d1
	bne	8f
	movhu	(PANEL_NO),d1
	cmp	129,d1
	bne	8f
	mov	(PACK),a0			/* set once the loader has checked the file */
	cmp	0,a0
	beq	8f
	mov	1,d0
	retf	[],0
8:	clr	d0
	retf	[],0

/* bring the panel up to date with the wheel and li_on */
li_update:
	movm	[d2,d3,a2,a3],(sp)
	add	-12,sp
	call	li_ours,[],0
	cmp	0,d0
	beq	99f
	mov	a0,(4,sp)
	call	ed_init,[],0
	call	GetGScreen,[],0
	cmp	0,a0
	beq	99f
	mov	(412,a0),a3			/* a3 = the panel */
	cmp	0,a3
	beq	99f
	mov	(li_panel),d0			/* ours are on it already? */
	cmp	d0,a3
	bne	1f
	mov	a3,a0
	mov	ID0,d0
	mov	GPanel_GetChild,a1
	calls	(a1)
	mov	a0,d2
	clr	d0
	call	li_wp,[],0
	cmp	a0,d2
	beq	2f
1:	call	li_build,[],0
	cmp	0,d0
	beq	99f
2:
	/* the record: colour looks from the pack, at Vivid -4 the built-in B&W ones */
	mov	0,a2
	mov	617,d0
	call	GETTER_W,[],4
	mov	d0,d2				/* d2 = slot */
	mov	618,d0
	call	GETTER_W,[],4
	extb	d0
	mov	d0,d3
	clr	d0
	mov	d0,(li_ro)
	cmp	0,d2
	beq	5f
	mov	d3,d0
	call	pk_of,[],0
	cmp	0,a0
	beq	3f
	mov	1,d0				/* an extra pack (packs.s): from its record, and only to look at */
	mov	d0,(li_ro)
	mov	d2,d1
	add	-1,d1
	movhu	(24,a0),d0
	cmp	d0,d1
	bcc	5f
	asl	6,d1
	mov	a0,a2
	add	64,a2
	add	d1,a2
	bra	5f
3:	mov	d2,d0
	add	-1,d0
	mov	d0,d1
	asl	6,d1
	mov	(4,sp),a0
	cmp	-4,d3
	beq	4f
	mov	d0,a1
	movhu	(24,a0),d0			/* how many the pack has */
	cmp	d0,a1
	bcc	5f
	cmp	29,a1
	bcc	5f
	mov	want_rec,a2			/* (edit.s) */
	add	d1,a2
	bra	5f
4:	cmp	10,d0
	bcc	5f
	mov	want_rec + 64 * NCOL,a2
	add	d1,a2
5:	mov	d2,(li_slot)
	call	li_dials,[],0

	clr	d2				/* d2 = the layout: 0 none, 1 colour, 2 B&W */
	cmp	0,a2
	beq	6f
	inc	d2
	movbu	(45,a2),d0
	cmp	1,d0
	bne	6f
	inc	d2
6:	mov	d2,(li_have)
	mov	d2,d1				/* the hint, where there is a look */
	cmp	0,d2
	beq	7f
	mov	s_hide,a1
	mov	(li_on),d0
	cmp	0,d0
	bne	8f
	clr	d2
	mov	s_show,a1
8:	mov	W_HINT,d0
	call	li_text,[],0
	mov	1,d1
7:	mov	W_HINT,d0
	call	li_vis,[],0
	mov	(li_mode),d0			/* (the wheel's own label keeps its name: the camera rewrites it on its own) */
	cmp	d0,d2
	bne	8f
	mov	(li_ro),d0
	mov	(li_rod),d1
	cmp	d0,d1
	beq	7f
8:	call	li_layout,[],0
7:	cmp	0,d2
	beq	99f
	call	li_fill,[],0
99:	ret	[d2,d3,a2,a3],28

/* li_msg(a0 = the wheel's model): the stock function, then, with a look, no swatch, sign or figure: the panel shows them anew on every message */
	.global	li_msg
li_msg:
	movm	[a2],(sp)
	add	-4,sp
	mov	a0,a2
	mov	WHEEL_MSG3,a1
	calls	(a1)
	mov	(24,a2),a0			/* the slot as the wheel has it now */
	mov	(a0),a1
	mov	(4,a1),a1
	calls	(a1)
	exthu	d0
	mov	(24,a2),a0
	mov	(a0),a1
	mov	(16,a1),a1
	calls	(a1)
	cmp	0,d0
	beq	9f
	clr	d0
	movhu	d0,(32,a2)
	movbu	d0,(34,a2)
9:	ret	[a2],8

/* li_dials(d2 = slot, d3 = Vivid): what the two dials do there. With a look they are "Look" and "Color" / "B&W" with the dial's own number (only -4
 * differs: the B&W stocks), in place of stock's pictures "Color" and "Vivid"; slot 0 is stock Color Creator, and keeps those. Keeps d2, d3, a2 */
li_dials:
	movm	[d2,d3,a2,a3],(sp)
	add	-8,sp
	mov	(WHEEL_CTL),a0			/* li_msg in place of the list's last: made anew each time the wheel opens */
	cmp	0,a0
	beq	1f
	mov	(4,a0),a0
	cmp	0,a0
	beq	1f
	mov	(8,a0),d0
	cmp	WHEEL_MSG2,d0
	bne	1f
	mov	(12,a0),d0
	cmp	WHEEL_MSG3,d0
	bne	1f
	mov	li_msg,d0
	mov	d0,(12,a0)
1:
	mov	dial_ids,a2
1:	movhu	(a2),d0
	cmp	0,d0
	beq	3f
	mov	(li_panel),a0
	mov	GPanel_GetChild,a1
	calls	(a1)
	cmp	0,a0
	beq	2f
	clr	d0				/* shown at slot 0 only */
	cmp	0,d2
	bne	4f
	inc	d0
4:	mov	(16,a0),d1			/* only a change: each call draws */
	and	1,d1
	cmp	d0,d1
	beq	2f
	call	SetVisible,[d2,d3,a2],16
2:	add	2,a2
	bra	1b
3:	cmp	0,d2
	beq	8f
	mov	W_DF,d0
	mov	s_look,a1
	call	li_text,[],0
	mov	li_buf,a3
	mov	s_colw,a1
	mov	(pk_num),d0			/* with extra packs on: "Pack 0", "Pack -1".. */
	cmp	0,d0
	beq	2f
	mov	s_packw,a1
	cmp	0,d3
	beq	2f
	mov	d3,d0
	call	pk_of,[],0
	cmp	0,a0
	bne	2f
	mov	s_nopack,a1			/* no file for this position: LOOKS.BIN's looks */
2:	cmp	-4,d3
	bne	1f
	mov	s_bww,a1
1:	movbu	(a1),d0
	inc	a1
	cmp	0,d0
	beq	2f
	movbu	d0,(a3)
	inc	a3
	bra	1b
2:	mov	d3,d0
	call	li_num,[],0			/* (0 without stock's +-: the font has none) */
	clr	d0
	movbu	d0,(a3)
	mov	W_DR,d0
	mov	li_buf,a1
	call	li_text,[],0
8:	mov	W_DF,d2
9:	mov	d2,d0
	clr	d1
	mov	(li_slot),d3
	cmp	0,d3
	beq	1f
	inc	d1
1:	call	li_vis,[],0
	inc	d2
	cmp	W_DR + 1,d2
	bne	9b
	ret	[d2,d3,a2,a3],24

/* li_layout(d2 = layout): all but the hint hidden, then that layout's places and row names. Keeps d2, a2 */
li_layout:
	movm	[d2,d3,a2,a3],(sp)
	add	-8,sp
	mov	d2,(li_mode)
	mov	(li_ro),d0
	mov	d0,(li_rod)
	clr	d3
1:	mov	d3,d0
	clr	d1
	call	li_vis,[],0
2:	inc	d3
	cmp	W_HINT,d3
	beq	2b
	cmp	W_DF,d3
	beq	2b
	cmp	W_DR,d3
	beq	2b
	cmp	NWID,d3
	bne	1b
	clr	d0
	mov	d0,(gr_open)
	cmp	0,d2
	beq	9f
	mov	0x80808080,d0			/* no bar height is known */
	mov	d0,(li_sat)
	mov	d0,(li_sat+4)
	mov	d0,(li_sat+8)
	mov	lay_colour,a3
	cmp	1,d2
	beq	2f
	mov	lay_bw,a3
	mov	(li_sel),d0			/* (no glow, no WB shift there) */
	add	-R_GLOW,d0
	cmp	2,d0
	bcc	2f
	mov	R_GRAIN,d0
	mov	d0,(li_sel)
2:
	clr	d3				/* W_BOX, W_LINE.. */
3:	mov	(a3),d0				/* the box, the lines: {y, height}, 0 = no more */
	inc4	a3
	cmp	0,d0
	beq	4f
	mov	d3,d1
	call	li_place,[],0
	cmp	W_BOX,d3
	bne	1f
	inc	d3				/* (W_MARK: with its row) */
1:	inc	d3
	bra	3b
4:	mov	W_HEAD,d0
	mov	1,d1
	call	li_vis,[],0
	mov	a3,(li_rows)
	clr	d3
5:	movhu	(a3),d0				/* rows: {y, kind, offset, name} */
	cmp	0,d0
	beq	6f
	mov	(li_ro),d0
	cmp	0,d0
	bne	2f
	movbu	(5,a3),d0			/* the bar and its arrow: on the chosen row */
	mov	(li_sel),d1
	cmp	d0,d1
	bne	2f
	mov	W_ARW,d0
	mov	s_arrow,a1
	call	li_text,[],0
	movhu	(a3),d0
	call	ed_mark,[],0
2:
	movhu	(a3),d0
	or	32 << 16,d0
	mov	d3,d1
	add	W_LAB,d1
	call	li_place,[],0
	movhu	(a3),d0
	or	32 << 16,d0
	mov	d3,d1
	add	W_VAL,d1
	call	li_place,[],0
	mov	d3,d0
	add	W_LAB,d0
	movbu	(4,a3),d1
	mov	d1,a1
	add	strs,a1
	call	li_text,[],0
	add	6,a3
	inc	d3
	bra	5b
6:	cmp	1,d2
	bne	9f
	mov	W_ZERO,d0
	mov	1,d1
	call	li_vis,[],0
9:	ret	[d2,d3,a2,a3],24

/* li_name(a2 = record, d2 = layout): "NN: name" or "BW NN: name" at a3, as the wheel's own label. Uses d0, d1, a0, a1 */
li_name:
	add	-4,sp
	cmp	2,d2
	bne	1f
	mov	s_bw - strs,d0
	call	li_cat,[],0
1:	mov	(li_slot),d0
	clr	d1
2:	cmp	10,d0
	bcs	3f
	add	-10,d0
	inc	d1
	bra	2b
3:	add	0x30,d1
	movbu	d1,(a3)
	add	0x30,d0
	movbu	d0,(1,a3)
	mov	0x3a,d0
	movbu	d0,(2,a3)
	mov	0x20,d0
	movbu	d0,(3,a3)
	add	4,a3
	mov	a2,a1
	add	48,a1
	mov	12,d1
4:	movbu	(a1),d0
	inc	a1
	cmp	0x20,d0
	bcs	5f
	cmp	0x7f,d0
	bcc	5f
	movbu	d0,(a3)
	inc	a3
	add	-1,d1
	bne	4b
5:	clr	d0
	movbu	d0,(a3)
	ret	[],4

/* li_fill(a2 = record, d2 = layout): name, values, bars */
li_fill:
	movm	[d2,d3,a2,a3],(sp)
	add	-12,sp
	mov	li_buf,a3
	call	li_name,[],0
	mov	W_HEAD,d0
	mov	li_buf,a1
	call	li_text,[],0

	mov	(li_rows),a0
	mov	a0,(4,sp)
	clr	d3
6:	mov	(4,sp),a0			/* each row's value: li_buf, d0 = 1 if the look sets it */
	movhu	(a0),d0
	cmp	0,d0
	beq	8f
	movbu	(3,a0),d2			/* its offset in the record */
	movbu	(2,a0),d0			/* its kind */
	asl2	d0
	mov	d0,a0
	add	kinds,a0
	mov	(a0),a0
	mov	li_buf,a3
	calls	(a0)
	mov	d0,d2
	mov	(4,sp),a0			/* changed: a *, and grey while it waits */
	call	ed_diff,[],0
	cmp	0,d0
	beq	1f
	mov	0x2a,d0
	movbu	d0,(a3)
	inc	a3
	mov	(gr_pend),d2
	xor	1,d2
1:	mov	d2,d0
	mov	C_OFF,d1
	cmp	0,d0
	beq	7f
	mov	C_ON,d1
7:	clr	d0
	movbu	d0,(a3)
	mov	d3,d0
	add	W_VAL,d0
	call	li_wp,[],0
	mov	d1,(0x84,a0)			/* its text colour; the text differs whenever this does, and redraws */
	mov	d3,d0
	add	W_VAL,d0
	mov	li_buf,a1
	call	li_text,[],0
	mov	(4,sp),a0
	add	6,a0
	mov	a0,(4,sp)
	inc	d3
	bra	6b
8:	mov	(li_mode),d0
	cmp	1,d0
	bne	9f
	call	li_bars,[],0
9:	ret	[d2,d3,a2,a3],28

/* the 12 colour bars from li_cur (k_sat): 5 px a step, up from the zero line or down. Only those that changed */
li_bars:
	movm	[d2,d3,a2,a3],(sp)
	add	-8,sp
	clr	d3
1:	mov	d3,a2
	add	li_cur,a2
	movbu	(a2),d2
	extb	d2
	mov	d3,a3
	add	li_sat,a3
	movbu	(a3),d0
	extb	d0
	cmp	d0,d2
	beq	5f
	movbu	d2,(a3)
	mov	d3,d0				/* hidden first, so that its old place is redrawn */
	add	W_BAR,d0
	clr	d1
	call	li_vis,[],0
	cmp	0,d2
	beq	5f
	mov	d2,d0
	asl2	d0
	add	d2,d0				/* 5 v */
	cmp	0,d0
	blt	2f
	mov	d0,d1				/* up: from MID - 5v, 5v high */
	asl	16,d1
	mov	MID,a0
	sub	d0,a0
	mov	a0,d0
	bra	3f
2:	not	d0				/* down: from MID + 1 */
	inc	d0
	mov	d0,d1
	asl	16,d1
	mov	MID + 1,d0
3:	or	d1,d0
	mov	d3,d1
	add	W_BAR,d1
	call	li_place,[],0
5:	inc	d3
	cmp	NBAR,d3
	bne	1b
	ret	[d2,d3,a2,a3],24

/* li_place(d0 = y | height << 16, d1 = widget): its new top and height, then shown */
li_place:
	movm	[d2,d3,a2],(sp)
	add	-16,sp
	mov	d1,d2
	mov	d0,d3
	mov	d1,d0
	call	li_wp,[],0
	mov	a0,a2
	mov	d3,d0
	mov	d0,d1
	exthu	d0
	movhu	d0,(6,sp)			/* top */
	lsr	16,d1
	add	d1,d0
	add	-1,d0
	movhu	d0,(10,sp)			/* bottom */
	movhu	(8,a2),d0
	movhu	d0,(4,sp)			/* left and right as they are */
	movhu	(12,a2),d1
	add	d1,d0
	add	-1,d0
	movhu	d0,(8,sp)
	mov	a2,a0
	mov	sp,a1
	add	4,a1
	mov	SET_RECT,a2
	calls	(a2)
	mov	d2,d0
	mov	1,d1
	call	li_vis,[],0
	ret	[d2,d3,a2],28

/* a0 = widget d0. Uses d0 */
li_wp:	asl2	d0
	mov	li_w,a0
	add	d0,a0
	mov	(a0),a0
	retf	[],0

/* li_vis(d0 = widget, d1 = 0 / 1) */
li_vis:
	add	-4,sp
	call	li_wp,[],0
	mov	d1,d0
	call	SetVisible,[d2,d3,a2],16
	ret	[],4

/* li_text(d0 = widget, a1 = ASCII): the setter keeps its own copy, and does nothing if the text is the same */
li_text:
	add	-4,sp
	call	li_wp,[],0
	mov	a0,d0
	mov	li_u16,a0
1:	movbu	(a1),d1
	inc	a1
	movhu	d1,(a0)
	add	2,a0
	cmp	0,d1
	bne	1b
	mov	d0,a0
	mov	li_u16,a1
	call	TEXT_SETTER,[d2,d3,a2,a3],24
	ret	[],4

/* li_cat(d0 = word): copied to a3, which ends on its 0. Uses d0, a1 */
li_cat:	mov	d0,a1
	add	strs,a1
li_cats:				/* (the word at a1) */
1:	movbu	(a1),d0
	movbu	d0,(a3)
	cmp	0,d0
	beq	2f
	inc	a1
	inc	a3
	bra	1b
2:	retf	[],0

/* li_num(d0 = -9..9): "0" or its sign and digit, at a3. Uses d0, d1 */
li_num:
	mov	0x2b,d1
	cmp	0,d0
	beq	2f
	bgt	1f
	mov	0x2d,d1
	not	d0
	inc	d0
1:	movbu	d1,(a3)
	inc	a3
2:	add	0x30,d0
	movbu	d0,(a3)
	inc	a3
	retf	[],0

/* the rows' values: a2 = record, d2 = the row's offset, a3 = where to write (left on its end); d0 = 1 if set. May use d0-d2,
   a0, a1 */
k_sat:	/* li_cur := the 12 saturations as the look engine reads them (cc_stub.s cc_selector_hook); the average, one decimal */
	movm	[d3],(sp)
	add	-8,sp
	clr	d3				/* their sum */
	clr	d2
1:	clr	d0
	movbu	(32,a2),d1			/* a v3 pack: one byte each from 33 */
	cmp	0,d1
	bne	2f
	mov	a2,a0
	add	d2,a0
	movbu	(33,a0),d0
	extb	d0
	bra	3f
2:	movbu	(44,a2),d1			/* later ones: nibbles from 38, if there are any */
	cmp	1,d1
	bne	3f
	mov	d2,a0
	mov	d2,d1
	lsr	1,d1
	mov	d1,a0
	add	a2,a0
	movbu	(38,a0),d0
	btst	1,d2
	beq	4f
	lsr	4,d0
4:	asl	28,d0
	asr	28,d0
3:	mov	d0,d1
	add	5,d1
	cmp	11,d1
	bcs	5f
	clr	d0
5:	mov	d2,a0
	add	li_cur,a0
	movbu	d0,(a0)
	add	d0,d3
	inc	d2
	cmp	NBAR,d2
	bne	1b
	mov	0x2b,d2
	cmp	0,d3
	bge	6f
	mov	0x2d,d2
	not	d3
	inc	d3
6:	mov	d3,d0				/* tenths = (10 sum + 6) / 12 */
	asl2	d0
	add	d3,d0
	add	d0,d0
	add	6,d0
	clr	d1
	mov	d1,mdr
	mov	12,d1
	divu	d1,d0
	cmp	0,d0
	beq	8f
	movbu	d2,(a3)
	clr	d1
	mov	d1,mdr
	mov	10,d1
	divu	d1,d0
	add	0x30,d0
	movbu	d0,(1,a3)
	mov	0x2e,d0
	movbu	d0,(2,a3)
	mov	mdr,d0
	add	0x30,d0
	movbu	d0,(3,a3)
	add	4,a3
	mov	1,d0
	bra	9f
8:	mov	0x30,d0
	movbu	d0,(a3)
	inc	a3
	clr	d0
9:	ret	[d3],12

k_grain:
	add	-4,sp
	movbu	(24,a2),d0
	mov	d0,d2
	call	gr_name,[],0
	call	li_cat,[],0
	add	-1,d2
	clr	d0
	cmp	2,d2
	bcc	1f
	inc	d0
1:	ret	[],4
/* k_off, k_word: the ends of the kinds below, in their frame */
k_off:	mov	s_offw - strs,d0
	call	li_cat,[],0
	clr	d0
	ret	[],4
k_word:	call	li_cat,[],0
	mov	1,d0
	ret	[],4

k_glow:	/* colour looks only (cc_stub.s job_init_hook) */
	add	-4,sp
	movbu	(28,a2),d0
	add	-1,d0
	cmp	3,d0
	bcc	k_off
	movbu	(29,a2),d1
	add	-1,d1
	cmp	5,d1
	bcc	k_off
	mov	d0,a1
	add	glows,a1
	movbu	(a1),d0
	call	li_cat,[],0
	mov	0x20,d0
	movbu	d0,(a3)
	movbu	(29,a2),d0
	add	0x30,d0
	movbu	d0,(1,a3)
	add	2,a3
	mov	1,d0
	ret	[],4

k_wb:	/* A-B and G-M, those that are not 0 (cc_stub.s cc_wb_shift) */
	movm	[d3],(sp)
	add	-8,sp
	call	wb_get,[],0			/* (edit.s) */
	mov	d0,d2
	mov	d1,d3
	mov	d2,d0
	or	d3,d0
	bne	2f
	call	li_num,[],0
	clr	d0
	bra	9f
2:	cmp	0,d2
	beq	3f
	mov	s_ab - strs,d0
	call	li_cat,[],0
	mov	d2,d0
	call	li_num,[],0
	cmp	0,d3
	beq	8f
	mov	0x2020,d0
	movbu	d0,(a3)
	movbu	d0,(1,a3)
	add	2,a3
3:	mov	s_gm - strs,d0
	call	li_cat,[],0
	mov	d3,d0
	call	li_num,[],0
8:	mov	1,d0
9:	ret	[d3],12

k_tone:	/* the signed byte at the offset, -7..7, if the look has a tone (cc_stub.s) */
	add	-4,sp
	clr	d0
	movbu	(32,a2),d1
	cmp	1,d1
	bne	1f
	mov	d2,a0
	add	a2,a0
	movbu	(a0),d0
	call	ed_s7,[],0
1:	mov	d0,d2
	call	li_num,[],0
	mov	d2,d0				/* 0 or not */
	ret	[],4

k_tint:	/* split toning at the offset: colour in the low nibble, strength -5..5 in the high (cc_stub.s st_valid) */
	add	-4,sp
	mov	d2,a0
	add	a2,a0
	movbu	(a0),d0
	mov	d0,d2
	asl	24,d2
	asr	28,d2				/* the strength */
	beq	k_off
	mov	d2,d1
	add	5,d1
	cmp	11,d1
	bcc	k_off
	and	15,d0
	cmp	12,d0
	bcc	k_off
	mov	d0,a1
	add	tints,a1
	movbu	(a1),d0
	call	li_cat,[],0
	mov	0x20,d0
	movbu	d0,(a3)
	inc	a3
	mov	d2,d0
	call	li_num,[],0
	mov	1,d0
	ret	[],4

k_filter: /* what the B&W mix does, by its red weight (of 128): the built-in stocks have 24, 38, 58 or 96. A B&W look in a colour slot may have
   none (the three weights do not add up to 128): cc_mtx_mono takes 38, 76, 14 then, the mix without a filter */
	add	-4,sp
	movbu	(a2),d1
	movbu	(1,a2),d0
	add	d0,d1
	movbu	(2,a2),d0
	add	d0,d1
	cmp	128,d1
	bne	k_none
	movbu	(a2),d1
	cmp	38,d1
	beq	k_none
	mov	s_green - strs,d0
	cmp	38,d1
	bcs	k_word
	mov	s_yellow - strs,d0
	cmp	90,d1
	bcs	k_word
	mov	s_red - strs,d0
	bra	k_word
k_none:	mov	s_none - strs,d0
	call	li_cat,[],0
	clr	d0
	ret	[],4

/* li_build(a3 = the wheel's panel): our widgets, hidden but for the hint; their descriptors in the second heap block.
   d0 = 1, or 0 if one could not be made (none are used then) */
li_build:
	movm	[d2,d3,a2,a3],(sp)
	add	-20,sp
	clr	d0
	mov	d0,(li_panel)
	mov	d0,(li_mode)
	mov	li_desc,a2			/* a2 = the descriptor */
	clr	d3				/* d3 = the widget */
	mov	li_items,a0
1:	mov	a0,(4,sp)			/* the item: {x, y, w, h, text colour, align, fill, count - 1} */
	clr	d0
	mov	d0,(8,sp)			/* k of count */
2:	mov	a2,a0
	mov	lab_tmpl,a1			/* a stock label and its rects (block2.s); what differs is set below */
	mov	DESC_W,d0
3:	mov	(a1),d1
	inc4	a1
	mov	d1,(a0)
	inc4	a0
	add	-1,d0
	bne	3b
	mov	d3,d0
	add	ID0,d0
	movhu	d0,(2,a2)
	mov	a2,d0
	add	88,d0
	mov	d0,(4,a2)
	mov	(4,sp),a1
	movbu	(8,a1),d0
	mov	d0,(0x18,a2)
	movbu	(9,a1),d0
	movbu	d0,(0x24,a2)
	movbu	(10,a1),d0
	movhu	(a1),d2				/* x */
	cmp	1,d0				/* 1 = a colour bar: 27 px apart, its own colour */
	bne	4f
	mov	(8,sp),d1
	mov	d1,a0
	add	bar_col,a0
	movbu	(a0),d0
	mov	27,a0
	mov	d0,(12,sp)
	mov	a0,d0
	mulu	d1,d0
	add	d0,d2
	mov	(12,sp),d0
4:	cmp	0,d0
	beq	5f
	mov	d0,(0x38,a2)			/* filled */
	clr	d0
	movhu	d0,(0x34,a2)
5:	movhu	d2,(88,a2)
	movhu	d2,(96,a2)
	movhu	(2,a1),d0
	movhu	d0,(90,a2)
	movhu	d0,(98,a2)
	movhu	(4,a1),d0
	movhu	d0,(92,a2)
	movhu	d0,(100,a2)
	movhu	(6,a1),d0
	movhu	d0,(94,a2)
	movhu	d0,(102,a2)
	mov	a2,a1
	call	create_hud_widget,[],0
	mov	d3,d0
	asl2	d0
	mov	d0,a1
	add	li_w,a1
	mov	a0,(a1)
	clr	d0
	cmp	0,a0
	beq	9f
	cmp	W_HINT,d3
	beq	6f
	mov	d3,d0
	clr	d1
	call	li_vis,[],0
6:	add	DESC,a2
	inc	d3
	mov	(4,sp),a0
	movbu	(11,a0),d1
	mov	(8,sp),d0
	cmp	d1,d0
	beq	7f
	inc	d0
	mov	d0,(8,sp)
	bra	2b
7:	add	12,a0
	cmp	NWID,d3
	bne	1b
	mov	a3,(li_panel)
	mov	1,d0
9:	ret	[d2,d3,a2,a3],36

	.include	"grain.s"
	.include	"edit.s"
	.text
	.balign	4
kinds:	.long	k_sat, k_grain, k_glow, k_wb, k_tone, k_tint, k_filter
	.macro	WORDS w:vararg
	.irp	x, \w
	.byte	s_\x - strs
	.endr
	.endm
glows:	WORDS	bloom, halo, clar
tints:	WORDS	yellow, orange, verm, red, mag, violet, blue, azure, cyan, teal, green, lime
	.balign	2
	.macro	AT y, h
	.hword	\y, \h
	.endm
	/* rows by number: what li_sel holds, the same in both layouts */
	.macro	ROW name, y, kind, offs, no
	.hword	\y
	.byte	\kind, \offs, \name - strs, \no
	.endm
	.balign	4
lay_colour:
	AT	Y0, 378
	AT	88, 1
	AT	175, 1
	AT	265, 1
	AT	355, 1
	.long	0
	ROW	s_sat, 89, K_SAT, 38, 0
	ROW	s_grain, 176, K_GRAIN, 24, 1
	ROW	s_glow, 204, K_GLOW, 28, 2
	ROW	s_wb, 232, K_WB, 25, 3
	ROW	s_hi, 266, K_TONE, 35, 4
	ROW	s_mid, 294, K_TONE, 36, 5
	ROW	s_sh, 322, K_TONE, 37, 6
	ROW	s_htint, 356, K_TINT, 62, 7
	ROW	s_stint, 384, K_TINT, 61, 8
	.hword	0
	.balign	4
lay_bw:
	AT	Y0, 260
	AT	88, 1
	AT	150, 1
	AT	240, 1
	.long	0
	ROW	s_filter, 89, K_FILTER, 0, 0
	ROW	s_grain, 117, K_GRAIN, 24, 1
	ROW	s_hi, 151, K_TONE, 35, 4
	ROW	s_mid, 179, K_TONE, 36, 5
	ROW	s_sh, 207, K_TONE, 37, 6
	ROW	s_htint, 241, K_TINT, 62, 7
	ROW	s_stint, 269, K_TINT, 61, 8
	.hword	0
	.macro	ITEM x, y, w, h, col, align, fill, n
	.hword	\x, \y, \w, \h
	.byte	\col, \align, \fill, \n - 1
	.endm
li_items:
	ITEM	X0, Y0, 360, 378, C_WHITE, 0, 17, 1		/* the box: black, 140 of 255 */
	ITEM	X0 + 6, Y0, 348, 27, C_WHITE, 0, 45, 1		/* the bar on the Grain row */
	ITEM	XT - 2, 88, WT + 4, 1, C_WHITE, 0, 69, 4	/* the lines */
	ITEM	XT, Y0 + 3, WT, 32, C_ON, 0, 0, 1		/* the name */
	ITEM	XT, MID, WT, 1, C_WHITE, 0, 5, 1		/* the bars' zero line */
	ITEM	XT + 5, MID, 21, 1, C_WHITE, 0, 1, NBAR	/* the bars */
	ITEM	XT, 89, 160, 32, C_WHITE, 0, 0, NROW		/* row names */
	ITEM	XT + 128, 89, 200, 32, C_WHITE, 2, 0, NROW	/* values, right-aligned */
	ITEM	XT + WT - 4, 89, 34, 32, C_ON, 0, 0, 1		/* its arrow (the glyph has 12 px of space on its left) */
	ITEM	440, 403, 240, 32, C_WHITE, 1, 0, 1		/* the hint, under the wheel */
	ITEM	540, 83, 100, 32, C_WHITE, 0, 0, 1		/* the dials' words, where stock has pictures of its own */
	ITEM	540, 365, 130, 32, C_WHITE, 0, 0, 1
	ITEM	227, Y0, 185, 130, C_WHITE, 0, 5, 1		/* the grain list: frame, ground, bar, words */
	ITEM	229, Y0, 181, 126, C_WHITE, 0, 16, 1
	ITEM	231, Y0, 177, 30, C_WHITE, 0, 21, 1
	ITEM	231, Y0, 177, 32, C_WHITE, 1, 0, 4
bar_col:	/* yellow, orange, orange-red, red, magenta, violet, blue, blue-cyan, cyan, green-cyan, green, yellow-green */
	.byte	1, 55, 31, 54, 116, 60, 51, 53, 38, 81, 7, 57
s_arrow:	.asciz	"@A02B@"
s_look:		.asciz	"Look"
s_colw:		.asciz	"Color "
s_bww:		.asciz	"B&W "
s_packw:	.asciz	"Pack "
s_nopack:	.asciz	"Empty "
	.balign	2
dial_ids:	.hword	0x909, 0x7d0, 0x90b, 0x90c, 0x90d, 0	/* stock's pictures: Color, its swatch, Vivid, the sign, the figure */
s_up:		.asciz	"@A027@"
s_down:		.asciz	"@A029@"
s_show:		.asciz	"Look info @A028@"
s_hide:		.asciz	"Hide info @A028@"
	.balign	4

	.section .work, "aw", @nobits
	.balign	4
li_on:		.space	4			/* shown; kept until the camera is turned off */
li_have:	.space	4			/* the layout of the slot's look, 0 = none */
li_panel:	.space	4			/* the panel our widgets are on */
li_mode:	.space	4			/* the layout showing */
li_rows:	.space	4
li_slot:	.space	4
li_ro:		.space	4			/* 1 = the look is an extra pack's: nothing to change */
li_rod:		.space	4			/* li_ro as laid out */
	.global	li_ro
li_gy:		.space	4			/* the Grain row's y */
li_sat:		.space	12			/* the bars as drawn */
li_cur:		.space	12
li_buf:		.space	32
li_w:		.space	4 * NWID		/* its widgets */
li_u16:		.space	64			/* its text on the way to a label */
li_desc:	.space	DESC * NWID		/* the labels' descriptors: the camera may keep pointers to them */

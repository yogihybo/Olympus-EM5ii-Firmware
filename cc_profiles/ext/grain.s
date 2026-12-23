/* SPDX-License-Identifier: Apache-2.0
 * grain.s — grain for one look, chosen in the look info panel (lookinfo.s; notes/52): Default, Off, Fine, Film.
 *
 * With the panel showing, RIGHT opens a small list at the Grain row; UP / DOWN choose, OK takes it, LEFT, MENU or INFO leave it, a dial
 * leaves it and turns as ever. The choice is per slot and lasts until the camera is turned off. It is written to the look's record
 * in the loader's heap copy of LOOKS.BIN (byte 24), or the built-in B&W stock's beside it: the engine reads it there for every
 * photo, and the noise filter with it (cc_stub.s). The file is never touched, "Default" puts the look's own value back.
 *
 * A photo's processing reads that byte more than once, so it is only written while no photo is in work: when every unit
 * of the camera's image buffer pool is free. Otherwise the choice waits (gr_pend, tried
 * again on every GUI message). If that test were never met, grain would simply not change.
 */
	.am33_2
	.equ	PACK,		0xa1c18afc		/* the loader's LOOKS.BIN block (uncached) */
	.equ	POOL_USED,	0xa1c29170		/* rec_main_buff_pool 0xa1c2916c: +4 units in use, a bit each */
	.equ	NCOL,		29			/* colour slots, then the 10 B&W stocks */
	.equ	NGR,		39
	.equ	DEF_OFF,	40			/* gr_def - gr_ovr */
	.equ	EV_UP,		0x9004			/* presses; the release is the next code */
	.equ	EV_DOWN,	0x9006
	.equ	EV_LEFT,	0x9008
	.equ	EV_RIGHT,	0x900a
	.equ	EV_OK,		0x900c
	.equ	EV_MENU,	0x900e
	.equ	EV_INFO,	0x9014
	.equ	EV_SUB,		0x9031
	.equ	EV_MAIN,	0x9032
	.equ	EV_REPEAT,	0xf802

	.text
/* d0 = 0..38 for the slot the panel shows (li_mode 1 / 2) */
gr_idx:	mov	(li_slot),d0
	add	-1,d0
	mov	(li_mode),d1
	cmp	2,d1
	bne	1f
	add	NCOL,d0
1:	retf	[],0

/* a0 = the record of d0 = 0..38. Uses d0 */
gr_rec:	mov	(PACK),a0
	cmp	NCOL,d0
	bcs	1f
	add	-NCOL,d0
	add	6400 - 64,a0
1:	asl	6,d0
	add	d0,a0
	add	64,a0
	retf	[],0

/* d0 = the look's own grain for the slot d0, whatever was chosen. Uses d1, a0, a1 */
gr_own:
	add	-4,sp
	mov	gr_ovr,a1
	add	d0,a1
	bra	1f
/* d0 = the grain the slot d0 is to have: the choice, else the look's own. Uses d1, a0, a1 */
gr_want:
	add	-4,sp
	mov	gr_ovr,a1
	add	d0,a1
	movbu	(a1),d1
	cmp	0,d1
	beq	1f
	mov	d1,d0
	bra	2f
1:	movbu	(DEF_OFF,a1),d1
	cmp	0,d1
	beq	3f
	mov	d1,d0
2:	add	-1,d0
	ret	[],4
3:	call	gr_rec,[],0
	movbu	(24,a0),d0
	ret	[],4

/* gr_apply: the waiting choices into the records, if no photo is in work. d0 = 1 if that was done now */
	.global	gr_apply
gr_apply:
	mov	(gr_pend),d0
	cmp	0,d0
	bne	1f
	retf	[],0
1:	mov	(POOL_USED),d0		/* any unit at all: a burst was seen to take the effects' 8 as well (notes/52) */
	cmp	0,d0
	beq	2f
	clr	d0
	retf	[],0
2:	movm	[d2],(sp)
	add	-4,sp
	clr	d2
3:	mov	gr_def,a1
	add	d2,a1
	movbu	(a1),d0
	cmp	0,d0
	beq	4f
	mov	d2,d0
	call	gr_want,[],0
	mov	d0,d1
	mov	d2,d0
	call	gr_rec,[],0
	movbu	d1,(24,a0)
4:	inc	d2
	cmp	NGR,d2
	bne	3b
	call	tn_apply,[],0			/* tone.s */
	clr	d0
	mov	d0,(gr_pend)
	mov	1,d0
	ret	[d2],8

/* the first block calls this on every GUI message, in the task that handles the keys */
	.global	b2_ev
b2_ev:
	mov	(gr_pend),d0
	cmp	0,d0
	bne	1f
	retf	[],0
1:	add	-4,sp
	call	gr_apply,[],0
	cmp	0,d0
	beq	2f
	call	li_update,[],0			/* the row's colour; nothing if the wheel is not showing */
2:	ret	[],4

/* gr_key(d0 = code), the wheel with a pack: d0 = 1 if it was ours */
	.global	gr_key
gr_key:
	movm	[d2,d3],(sp)
	add	-4,sp
	mov	d0,d2
	mov	(gr_eat),d1			/* the release of a press we took, and its repeats */
	cmp	0,d1
	beq	1f
	cmp	EV_REPEAT,d2
	beq	.Lgk_ours
	cmp	d1,d2
	bne	1f
	clr	d0
	mov	d0,(gr_eat)
	bra	.Lgk_ours
1:	mov	(li_mode),d0
	cmp	0,d0
	beq	.Lgk_not
	mov	(gr_open),d3
	cmp	EV_RIGHT,d2
	beq	2f
	cmp	EV_UP,d2
	beq	3f
	cmp	EV_DOWN,d2
	beq	3f
	cmp	EV_LEFT,d2
	beq	3f
	cmp	0,d3
	beq	.Lgk_not
	cmp	EV_OK,d2
	beq	3f
	cmp	EV_MENU,d2
	beq	3f
	cmp	EV_INFO,d2
	beq	3f
	cmp	EV_SUB,d2
	beq	4f
	cmp	EV_MAIN,d2
	bne	.Lgk_not
4:	cmp	2,d3				/* a dial: the list goes, the wheel turns */
	beq	5f
	call	gr_close,[],0
	bra	.Lgk_not
5:	call	tn_cancel,[],0
	bra	.Lgk_not

2:	cmp	0,d3				/* RIGHT: the list */
	bne	.Lgk_took
	mov	(li_sel),d0
	cmp	0,d0
	beq	1f
	call	tn_open,[],0
	bra	.Lgk_took
1:	call	gr_idx,[],0
	mov	gr_ovr,a0
	add	d0,a0
	movbu	(a0),d0
	mov	d0,(gr_pick)
	call	gr_show,[],0
	bra	.Lgk_took

3:	clr	d0				/* UP / DOWN as a step: a row up is -1 */
	cmp	EV_UP,d2
	bne	1f
	mov	-1,d0
1:	cmp	EV_DOWN,d2
	bne	1f
	mov	1,d0
1:	cmp	0,d3
	bne	1f
	cmp	0,d0				/* nothing is open: to another row; LEFT does nothing */
	beq	.Lgk_took
	call	ed_move,[],0
	bra	.Lgk_took
1:	cmp	2,d3
	bne	1f
	cmp	0,d0				/* a tone's box: the value, up is +1 */
	beq	2f
	not	d0
	inc	d0
	call	tn_step,[],0
	bra	.Lgk_took
2:	cmp	EV_OK,d2
	bne	2f
	call	gr_close,[],0			/* OK: it is written already */
	bra	.Lgk_took
2:	call	tn_cancel,[],0			/* LEFT, MENU, INFO */
	bra	.Lgk_took
1:
	mov	(gr_pick),d0
	cmp	EV_UP,d2
	beq	5f
	cmp	EV_DOWN,d2
	beq	6f
	cmp	EV_OK,d2
	bne	7f
	mov	d0,d3				/* OK */
	call	gr_idx,[],0
	mov	d0,d1
	mov	gr_def,a1
	add	d1,a1
	movbu	(a1),d0
	cmp	0,d0
	bne	8f
	mov	d1,d0				/* the look's own value, the first time */
	call	gr_rec,[],0
	movbu	(24,a0),d0
	inc	d0
	movbu	d0,(a1)
8:	mov	d3,d0
	movbu	d0,(-DEF_OFF,a1)
	mov	1,d0
	mov	d0,(gr_pend)
	call	gr_apply,[],0
	call	gr_close,[],0
	call	li_update,[],0
	bra	.Lgk_took
7:	call	gr_close,[],0			/* LEFT, MENU, INFO */
	bra	.Lgk_took
5:	cmp	0,d0
	beq	.Lgk_took
	add	-1,d0
	bra	9f
6:	cmp	3,d0
	beq	.Lgk_took
	inc	d0
9:	mov	d0,(gr_pick)
	call	gr_bar,[],0
.Lgk_took:
	mov	d2,d0
	inc	d0
	mov	d0,(gr_eat)
.Lgk_ours:
	mov	1,d0
	ret	[d2,d3],12
.Lgk_not:
	clr	d0
	ret	[d2,d3],12

/* the list, at the Grain row (li_gy = its y): frame, ground, bar, four words */
gr_show:
	movm	[d2,d3],(sp)
	add	-4,sp
	mov	1,d0
	mov	d0,(gr_open)
	mov	W_ARW,d0			/* the row's arrow goes while the list is there */
	clr	d1
	call	li_vis,[],0
	mov	(li_gy),d2
	mov	d2,d0
	add	-6,d0
	or	130 << 16,d0
	mov	W_PF,d1
	call	li_place,[],0
	mov	d2,d0
	add	-4,d0
	or	126 << 16,d0
	mov	W_PG,d1
	call	li_place,[],0
	call	gr_bar,[],0
	clr	d3
1:	mov	d3,d0
	call	gr_word,[],0
	cmp	0,d3
	bne	2f
	call	gr_defw,[],0
2:	mov	d3,d0
	add	W_PT,d0
	call	li_text,[],0
	mov	d3,d0				/* 30 px apart */
	asl	5,d0
	sub	d3,d0
	sub	d3,d0
	add	d2,d0
	add	-2,d0
	or	32 << 16,d0
	mov	d3,d1
	add	W_PT,d1
	call	li_place,[],0
	inc	d3
	cmp	4,d3
	bne	1b
	ret	[d2,d3],12

/* a1 = the word of the choice d0 (0..3). Uses d0 */
gr_word:
	mov	gr_words,a1
	add	d0,a1
	movbu	(a1),d0
	mov	strs,a1
	add	d0,a1
	retf	[],0

/* a1 = "Default (Fine)": with the look's own grain, as the choice itself does not tell */
gr_defw:
	movm	[a3],(sp)
	add	-4,sp
	mov	li_buf,a3
	mov	s_default - strs,d0
	call	li_cat,[],0
	mov	0x20,d0
	movbu	d0,(a3)
	inc	a3
	mov	0x28,d0
	movbu	d0,(a3)
	inc	a3
	call	gr_idx,[],0
	call	gr_own,[],0
	call	gr_name,[],0
	call	li_cat,[],0
	mov	0x29,d0
	movbu	d0,(a3)
	inc	a3
	clr	d0
	movbu	d0,(a3)
	mov	li_buf,a1
	ret	[a3],8

/* d0 = the word (li_cat's) of the grain byte d0. Uses d1 */
gr_name:
	mov	s_offw - strs,d1
	cmp	1,d0
	bne	1f
	mov	s_fine - strs,d1
1:	cmp	2,d0
	bne	1f
	mov	s_film - strs,d1
1:	mov	d1,d0
	retf	[],0

/* the bar at gr_pick */
gr_bar:
	add	-4,sp
	mov	W_PS,d0
	clr	d1
	call	li_vis,[],0
	mov	(gr_pick),d1
	mov	d1,d0
	asl	5,d0
	sub	d1,d0
	sub	d1,d0
	mov	(li_gy),d1
	add	d1,d0
	or	30 << 16,d0
	mov	W_PS,d1
	call	li_place,[],0
	ret	[],4

	.global	gr_close
gr_close:
	movm	[d2],(sp)
	add	-4,sp
	mov	(gr_open),d0
	cmp	0,d0
	beq	9f
	clr	d0
	mov	d0,(gr_open)
	mov	NWID - 1,d2			/* the words first, the frame last */
1:	mov	d2,d0
	clr	d1
	call	li_vis,[],0
	add	-1,d2
	cmp	W_PF - 1,d2
	bne	1b
	mov	W_ARW,d0
	mov	1,d1
	call	li_vis,[],0
9:	ret	[d2],8

gr_words:	.byte	s_default - strs, s_offw - strs, s_fine - strs, s_film - strs

	.section .work, "aw", @nobits
	.balign	4
	.global	gr_open, gr_eat
gr_open:	.space	4			/* 1: the list is showing; 2: a tone's box (tone.s) */
gr_pick:	.space	4			/* the choice its bar is on */
gr_eat:		.space	4			/* the release to swallow, 0 = none */
gr_pend:	.space	4			/* choices wait to be written */
gr_ovr:		.space	40			/* per slot: 0 Default, 1 Off, 2 Fine, 3 Film */
gr_def:		.space	40			/* the look's own grain + 1, once a choice was made */

/* SPDX-License-Identifier: Apache-2.0
 * stubs.s — what the flashed image keeps of the feature block's hooks (notes/31). STATE (0xa1c18af4) is 0 from
 * power-on, 2 once live view is up (t_gui), 1 when the loader found no block, else the block's cached address. Until it is an address, every hook does
 * what the stock code did. A stub sits in a section loaded no later than its hook's (notes/23): .s1 sec1, .s2 sec2,
 * .text sec4.
 */
	.am33_2
	.equ	CF_FIRST, 2287			/* Custom Features' first row (block.s, notes/49) */
	.macro	GO n				/* entry n of the block, or fall through with nothing changed */
	add	-8,sp
	mov	a0,(4,sp)
	mov	(STATE),a0
	cmp	2,a0
	bls	9f
	add	32+16*\n,a0
	jmp	(a0)
9:	mov	(4,sp),a0
	add	8,sp
	.endm

	.text
	.global	t_gui, t_img, t_str, t_idx, t_lvcode, t_bar, t_case, t_ctor, t_afmenu
	.global	t_ring, t_menu, t_substyle, t_subitems, t_tog0, t_tog1, t_tog2, t_tog3, t_tog4, t_tog5, cf_style
t_gui:	GO	0				/* 0x60bb43dc, in the menu task's loop: its state machine exists here */
	add	-12,sp
	mov	d0,(4,sp)
	mov	a0,(8,sp)
	mov	(STATE),d0
	cmp	0,d0
	bne	1f
	mov	(0x615e9970),a0			/* not cleared at power-on (only .bss is), so read in this task only */
	movhu	(a0),d0
	cmp	0x0801,d0			/* GUI state 0x0108, big-endian: live view */
	bne	1f
	mov	2,d0
	mov	d0,(STATE)
1:	mov	(4,sp),d0
	mov	(8,sp),a0
	add	12,sp
	call	EVENT_FILTER,[d2,a2,a3],168
	jmp	ARROW_POST
t_img:	GO	1				/* 0x60bc57a3: the jmp covers the bne's first byte, so it is done here */
	mov	d0,d1
	exthu	d1
	cmp	0,d1
	bne	1f
	jmp	IMG_BACK
1:	jmp	IMG_ID
t_str:	GO	2				/* 0x60bc57e0: L6's hook */
	jmp	OSD_NEXT
t_idx:	GO	3				/* 0x60cd8fa0: the same with its beq */
	mov	d0,d2
	mov	a0,a2
	cmp	0,a2
	beq	1f
	jmp	IDX_BACK
1:	jmp	IDX_OUT
t_lvcode: GO	4				/* 0x60c53a6c: up to the beq, which a jmp leaves its flags */
	movbu	(a3),d0
	mov	a0,a2
	cmp	0,d0
	jmp	LV_BACK
t_bar:	GO	5				/* 0x60c7df22 */
	mov	0,a0
	clr	d1
	clr	d3
	exthu	d0
	jmp	BAR_BACK
t_case:	mov	(STATE),a0			/* reached only through the block's own GUI state */
	add	32+16*11,a0
	jmp	(a0)
t_ctor:	mov	(STATE),a0
	add	32+16*12,a0
	jmp	(a0)
t_afmenu: GO	14				/* 0x60cddb23: the menu's AF Mode record */
	mov	(8,sp),a0
	mov	d1,(a0)
	mov	d1,(16,sp)
	jmp	AFM_BACK

t_ring:	GO	18				/* 0x60b083a6, the end of the wheel's picture loader (ring.s) */
	mov	(4,a0),d0
	mov	(12,sp),a0
	mov	d0,(a0)
	jmp	RING_BACK

/* Custom Features (notes/49): the hidden Accessory Port tab (4) becomes ours. Its rows are settings CF_FIRST.. (2287-2291; only
   the stock menu's own Accessory Port rows use those ids). Rows CF_FIRST..+2 are Off/On pickers; their choices come here
   through the menu's handler list (make_ext.py) and go to the setter, which the block keeps in property 0x919[2] */
t_menu:	GO	15				/* 0x60c8d569, the main menu's builder: the tab descriptor */
	add	0x60f6fb4c,d0
	jmp	MENU_CONT
t_substyle:					/* 0x60c8e0e0: a picker row's style. Ours: 1, the stock Off/On style */
	mov	(8,sp),d0
	add	-CF_FIRST,d0
	cmp	3,d0
	bcc	1f
	mov	1,d0
	movhu	d0,(30,sp)
	mov	(8,sp),d0
	movhu	d0,(28,sp)
	jmp	SUBSTYLE_HIT
1:	add	SUBSTYLE_TBL,a1
	jmp	SUBSTYLE_CONT
t_subitems:					/* 0x60c6cf67: a picker's items. Ours: [0 = Off, 1 = On] and the setting's value */
	mov	(60,a0),d0
	add	-CF_FIRST,d0
	cmp	3,d0
	bcs	1f
	mov	a0,(4,sp)
	mov	a0,d0
	add	70,d0
	jmp	SUBITEMS_CONT
1:	mov	mdr,d0
	mov	d0,(4,sp)
	mov	a0,a2
	mov	4,d0
	call	MALLOC,[],4
	clr	d0
	mov	d0,(a0)
	mov	a0,(72,a2)
	mov	4,d0
	call	MALLOC,[],4
	mov	0x00010000,d0
	mov	d0,(a0)
	mov	a0,(76,a2)
	mov	2,d0
	movhu	d0,(68,a2)
	mov	(60,a2),d0
	call	GETTER_W,[],4
	movhu	d0,(70,a2)
	clr	d0
	movhu	d0,(80,a2)
	mov	1,d0
	movhu	d0,(82,a2)
	mov	(4,sp),d0
	mov	d0,mdr
	jmp	SUBITEMS_RET
/* the handler list's six entries: (row, value) -> the setter */
t_tog0:	mov	CF_FIRST,d0
	clr	d1
	bra	1f
t_tog1:	mov	CF_FIRST,d0
	mov	1,d1
	bra	1f
t_tog2:	mov	CF_FIRST+1,d0
	clr	d1
	bra	1f
t_tog3:	mov	CF_FIRST+1,d0
	mov	1,d1
	bra	1f
t_tog4:	mov	CF_FIRST+2,d0
	clr	d1
	bra	1f
t_tog5:	mov	CF_FIRST+2,d0
	mov	1,d1
1:	add	-8,sp			/* the call below overwrites mdr, our return address */
	mov	d0,a0
	mov	mdr,d0
	mov	d0,(4,sp)
	mov	a0,d0
	call	t_set,[d2,d3,a2],20	/* the setter's own frame: the block's setter returns with it */
	mov	(4,sp),d0
	mov	d0,mdr
	add	8,sp
	clr	d0
	retf	[],0
	.balign	4
cf_style:					/* tab 4's list A, 12 B each (0x60c469b2 steps 12): (3 = a picker row, its id, 0) */
	.long	3, CF_FIRST, 0, 3, CF_FIRST+1, 0, 3, CF_FIRST+2, 0


	.section .s1a, "ax"
	.global	t_get, t_set, cf_none, cf_ids
t_get:	GO	6				/* 0x602d6bcd */
	mov	d0,d2
	clr	d0
	mov	d0,(4,sp)
	exthu	d2
	jmp	GET_BACK
	.balign	4
cf_none:					/* tab 4's list B: the two status rows, type 0 (nothing to do; notes/49) */
	.long	0, CF_FIRST+3, 0, 15, 2, 0
	.long	0, CF_FIRST+4, 0, 15, 2, 0
cf_ids:	.hword	CF_FIRST, CF_FIRST+1, CF_FIRST+2, CF_FIRST+3, CF_FIRST+4	/* tab 4's row ids (record 0x60f53bd8; notes/49) */
	.section .s1b, "ax"
t_set:	GO	7				/* 0x602d6c2e */
	mov	d1,a2
	mov	d0,d2
	clr	d0
	mov	d0,(4,sp)
	exthu	d2
	jmp	SET_BACK

	.global	t_find
t_find:	GO	19				/* 0x603f8304, find_look: which pack (packs.s) */
	mov	(0xa1c18afc),a0
	jmp	FIND_BACK

	.section .s2, "ax"
	.global	t_lock, t_judge, t_mfs, t_hls, t_touch, t_stack, t_rec
t_lock:	GO	8				/* 0x6047d4f0 */
	mov	(0xa1c1ce60),a0
	clr	d1
	movbu	d0,(5,a0)
	jmp	LOCK_BACK
t_judge: GO	9				/* 0x6047e226 */
	movbu	(6,a0),d1
	cmp	d2,d1
	beq	1f
	jmp	JUDGE_NOT
1:	jmp	JUDGE_MF
t_mfs:	GO	10				/* 0x6076f662 */
	call	IS_MFS,[d2],16
	jmp	MFS_BACK
/* hls_hook's exit, in the HLS event task. Its events start during start-up, when sec4 (the loader, the GUI) may not be in
   RAM yet: this part is in sec2, as the exit's old target was, reads nothing but the state word (.bss, cleared by c_start)
   and goes to sec4 only once t_gui has marked live view as up. So the loader cannot stop the camera from starting. */
t_hls:	add	-12,sp
	mov	d0,(8,sp)
	mov	(STATE),a0
	cmp	2,a0
	bcs	2f
	bne	1f
	clr	d0				/* ext_load runs from 0 only, and sets 1 at once */
	mov	d0,(STATE)
	call	ext_load,[],0
	mov	(STATE),a0
	cmp	2,a0
	bcs	2f
	mov	(8,sp),d0
1:	add	32+16*20,a0			/* the block's part of this event (ext_hls) */
	calls	(a0)
2:	mov	(8,sp),d0
	add	12,sp
	jmp	HLS_NEXT
t_touch: GO	13				/* in place of getTouchAction's call of the settings getter, 0x606e80ef */
	jmp	GETTER_W
/* 0x60413af3, fcs_check_focus_stacking_enable: the lens wasn't found in Olympus's list (Z) or was (NZ). The block may let any
   lens that offers focus bracketing stack (notes/49) */
t_stack: GO	16
	mov	(a1),d0
	cmp	d0,d1
	beq	1f
	mov	1,d0
	jmp	STACK_YES
1:	jmp	STACK_NO
/* 0x60555877: a movie's time limit by type (d0; a0 = where). The block may lift it for types 3, 4 and 6 (notes/49) */
t_rec:	GO	17
	cmp	6,d0
	beq	1f
	cmp	3,d0
	jmp	REC_BACK
1:	jmp	REC_1740

/* SPDX-License-Identifier: Apache-2.0
 * stubs.s — what the flashed image keeps of the feature block's hooks (notes/31). STATE (0xa1c18af4) is 0 from
 * power-on, 2 once live view is up (t_gui), 1 when the loader found no block, else the block's cached address. Until it is an address, every hook does
 * what the stock code did. A stub sits in a section loaded no later than its hook's (notes/23): .s1 sec1, .s2 sec2,
 * .text sec4.
 */
	.am33_2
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
	.global	t_gui, t_img, t_str, t_idx, t_lvcode, t_bar, t_case, t_ctor, t_menu, t_icon, t_substyle, t_subitems, t_dist_off, t_dist_on, t_afmenu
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
t_menu:	mov	(0xa1c18b2c),a0			/* 0x60c8d569: Custom Features menu descriptor */
	cmp	0,a0
	beq	1f
	add	8,a0
	jmp	(a0)
1:	add	0x60f6fb4c,d0
	jmp	MENU_CONT
t_icon:	add	-12,sp				/* 0x60c8d8e9: copy SD icon after icon sheet loads */
	mov	d0,(4,sp)
	mov	a0,(8,sp)
	mov	(0xa1c18b2c),a0
	cmp	0,a0
	beq	1f
	add	20,a0
	calls	(a0)
1:	mov	(4,sp),d0
	mov	(8,sp),a0
	add	12,sp
	mov	(24,sp),a0
	mov	d3,d0
	mov	(a0),a1
	jmp	ICON_BACK
t_substyle:
	mov	(8,sp),d0			/* 0x60c8e0e0: submenu style=1 for 0x8ef (Distance Bar) */
	cmp	0x8ef,d0
	bne	1f
	mov	1,d0
	movhu	d0,(30,sp)
	mov	0x8ef,d0
	movhu	d0,(28,sp)
	jmp	SUBSTYLE_HIT
1:	add	SUBSTYLE_TBL,a1
	jmp	SUBSTYLE_CONT
t_subitems:
	mov	(60,a0),d0			/* 0x60c6cf67: submenu items [0=Off, 1=On] for 0x8ef */
	cmp	0x8ef,d0
	beq	1f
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
	mov	0x8ef,d0
	call	GETTER_W,[],4
	movhu	d0,(70,a2)
	clr	d0
	movhu	d0,(80,a2)
	mov	1,d0
	movhu	d0,(82,a2)
	mov	(4,sp),d0
	mov	d0,mdr
	jmp	SUBITEMS_RET
t_dist_off:
	clr	d1
	bra	1f
t_dist_on:
	mov	1,d1
1:	add	-8,sp
	mov	mdr,d0
	mov	d0,(4,sp)
	mov	0x8ef,d0
	call	t_set,[d2,d3,a2],20
	mov	(4,sp),d0
	mov	d0,mdr
	add	8,sp
	clr	d0
	retf	[],0
t_afmenu:
	GO	14				/* 0x60cddb23: AF Mode menu table */
	mov	(8,sp),a0
	mov	d1,(a0)
	mov	d1,(16,sp)
	jmp	AFM_BACK

	.section .s1a, "ax"
	.global	t_get, t_set
t_get:	GO	6				/* 0x602d6bcd */
	mov	d0,d2
	clr	d0
	mov	d0,(4,sp)
	exthu	d2
	jmp	GET_BACK
	.section .s1b, "ax"
t_set:	GO	7				/* 0x602d6c2e */
	mov	d1,a2
	mov	d0,d2
	clr	d0
	mov	d0,(4,sp)
	exthu	d2
	jmp	SET_BACK

	.section .s2, "ax"
	.global	t_lock, t_judge, t_mfs, t_hls, t_touch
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
t_hls:	mov	(STATE),d1
	cmp	2,d1
	bne	1f
	add	-12,sp
	mov	d0,(8,sp)
	clr	d0				/* ext_load runs from 0 only, and sets 1 at once */
	mov	d0,(STATE)
	call	ext_load,[],0
	mov	(8,sp),d0
	add	12,sp
1:	jmp	HLS_NEXT
t_touch: GO	13				/* in place of getTouchAction's call of the settings getter, 0x606e80ef */
	jmp	GETTER_W

	.am33_2
/* Constructor for panel object 0x60f0: a plain base panel (runs inside CreateInstance's frame, like the stock stubs). */
	.text
	.global	premf_ctor
premf_ctor:
	mov	800,d0
	call	MALLOC,[d2,a2],16
	mov	0,a3
	cmp	a3,a0
	beq	1f
	call	PANEL_INIT,[],4
	mov	a0,a3
	mov	4,d0				/* as Color Creator class init: palette 4 (Shooting) */
	call	SET_PALETTE,[d2],8
	call	DRAWCTRL,[],4			/* and the draw control mode 1 */
	mov	1,d0
	call	DRAW_MODE,[d2],8
1:	cmp	0,a3
	bne	2f
	jmp	CI_EXIT
2:	movbu	(8,sp),d0
	movbu	(9,sp),d1
	mov	a3,a0
	call	OBJ_SETID,[],0
	mov	(4,sp),a1
	mov	a3,a0
	call	OBJ_SETDESC,[a2,a3],12
	mov	a3,a0
	call	BUILD,[],0			/* our items (premf_screen.s) */
	jmp	CI_EXIT

	.am33_2
/* GUI state 0x0205 (SS_REC child 5): SS_REC's descriptor rebuilt with a fifth child. */
	.text
	.global	premf_state
	.global	premf_menu, premf_goto, premf_ok
premf_state:
	.ifndef	EXT_BLOCK			/* the feature block builds its tables at load (ext/block.s) */
ss_desc:					/* layout of the stock descriptor 0x60f871c4 */
	.byte	5, 0
	.hword	35
	.hword	24, 35
	.long	ss_idx, ss_hnd, 0x60f86fb0, ss_enter, ss_exit
	.byte	0, 0, 0, 0
ss_enter:
	.long	0x60ccd78b, 0x60ccd05a, 0x60ccd40c, 0x60ccd60c, premf_enter
ss_exit:
	.long	0x60ccd9cf, 0x60ccd456, 0, 0x60ccd6c0, premf_exit
ss_hnd:
	.space	80				/* stock handlers 0..19, copied */
	.long	premf_menu			/* 20 */
	.long	premf_goto			/* 21: test entry */
	.long	premf_dial			/* 22: main dial (premf_screen.s) */
	.long	premf_ok			/* 23: OK */
ss_idx:
	.space	176				/* [code][child], 35 x 5 */
	.endif

/* enter hook: premf_enter (premf_screen.s) */

/* MENU: back to the live view as the stock exits do (AF bar half-press 0x60cb7cf9):
   tell the camera app (PostEventToCA(14, 3)), then the black screen 0x0104; its reply 0xf000 moves to 0x0108. */
premf_menu:
	add	-4,sp
	mov	14,d0
	mov	3,d1
	call	POST_CA,[d2,d3,a2],48
	mov	(BSS_PACK_PTR),a0		/* no target marker on the live-view bar */
	cmp	0,a0
	beq	1f
	mov	0x10000000,d0
	mov	d0,(7360+132,a0)
1:	mov	0x0104,d0
	ret	[],4

/* OK: the target becomes the saved distance; with an electronic lens it is driven there (an async DST_ABS
   request, as the U_SHELL `lens focus` handler 0x60155b40 posts it: notes/45 §8), then out as MENU */
premf_ok:
	movm	[d2,d3,a2,a3],(sp)
	add	-8,sp
	mov	(BSS_PACK_PTR),a2
	cmp	0,a2
	beq	9f
	mov	(7360+124,a2),d0
	cmp	0x31464d50,d0
	bne	9f
	movhu	(7360+130,a2),d2
	movhu	d2,(7360+128,a2)
	mov	PROP_DESC,d0			/* and into the settings store (property 0xe22, element 3), "PM" + distance */
	mov	PROP_IX,d1
	mov	0,a0
	mov	d2,a1
	add	0x504d0000,a1
	call	PROP_WRITE,[d2],28
9:	add	8,sp
	movm	(sp),[d2,d3,a2,a3]
	bra	premf_menu

/* test: go to 0x0205 */
premf_goto:
	mov	0x0205,d0
	retf	[],0

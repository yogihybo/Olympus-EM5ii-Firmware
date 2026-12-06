/* SPDX-License-Identifier: Apache-2.0
 * shot_try.s — RAM test 2 (notes/27): a button set to "Screenshot" (function 0x3d1) saves the screen.
 *
 * hls_exit (0x603f8158, L6g: jmp AP_POST) is redirected here. On entry d0 = the event Wait_Event
 * returned and a2 = the HLS loop's out pointer; both reach AP_POST unchanged. A key press event
 * 0x0200kkkk whose key kkkk is one of the nine button keys, whose setting holds 0x3d1 and which is still
 * held (a press queued behind a running shot arrives after release) calls shot_bmp.
 */
	.equ	SHOT_FN,      0x3d1

	.global	shot_try
	.text
	.balign	2
shot_try:
	mov	d0,d1
	lsr	16,d1
	cmp	0x0200,d1                    /* key press events only */
	bne	.Lgo
	add	-12,sp
	mov	d0,(4,sp)                    /* the event; (0,sp) stays free for the calls */
	exthu	d0                           /* key code */
	mov	keymap,a0
	mov	9,a1                         /* count in a1: plain movhu loads into data registers only */
1:	movhu	(a0),d1
	cmp	d1,d0
	beq	2f
	add	4,a0
	add	-1,a1
	cmp	0,a1
	bne	1b
	bra	.Lback
2:	mov	d0,(8,sp)                    /* key code */
	movhu	(2,a0),d0                    /* its setting */
	call	SETTING_GET,[],4
	cmp	SHOT_FN,d0
	bne	.Lback
	mov	(8,sp),d0
	call	KEY_STATE,[d2,d3,a2],24      /* 0 = still held (fenykl's ui_key_get_state) */
	cmp	0,d0
	bne	.Lback
	call	shot_bmp,[d2,d3,a2,a3],0x40
.Lback:
	mov	(4,sp),d0
	add	12,sp
.Lgo:
	jmp	AP_POST

	.balign	2
keymap:                                      /* {u16 key, u16 setting}: 0x60824635 pairs them */
	.hword	0x000b, 0x2f                 /* Fn1 */
	.hword	0x1209, 0x31                 /* Fn2 */
	.hword	0x120a, 0x30                 /* REC */
	.hword	0x1224, 0x23b                /* row 4 */
	.hword	0x1225, 0x23c                /* row 5 */
	.hword	0x1227, 0x23d                /* row 6 */
	.hword	0x2004, 0x36                 /* grip B-Fn1 (likely) */
	.hword	0x2005, 0x37                 /* grip B-Fn2 (likely) */
	.hword	0x2202, 0x38                 /* L-Fn */

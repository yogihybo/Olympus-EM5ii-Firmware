/* SPDX-License-Identifier: Apache-2.0
 * shot_try.s — RAM test 1 only (notes/27 §6a): Fn2 set to Off takes a screenshot.
 *
 * hls_exit (0x603f8158, L6g: jmp AP_POST) is redirected here. On entry d0 = the event Wait_Event
 * returned and a2 = the HLS loop's out pointer; both must reach AP_POST unchanged (it continues to
 * HLS_RESUME, which stores d0 at (a2)). A Fn2 press (0x02001209) while setting 0x31 (Fn2) is Off
 * (0x7d0) calls shot_bmp; every other event goes straight on. Placed in front of shot_bmp in the
 * reclaimed "mvr extif" help string (0x6064a676, kept as "mvr\n").
 */
	.equ	EV_FN2_PRESS, 0x02001209
	.equ	SET_FN2,      0x31
	.equ	FN_OFF,       0x7d0
	.equ	KEY_FN2,      0x1209         /* key code of Fn2 (event 0x02001209) */

	.global	shot_try
	.text
	.balign	2
shot_try:
	cmp	EV_FN2_PRESS,d0
	bne	.Lgo
	add	-8,sp
	mov	d0,(4,sp)                    /* keep (0,sp) free for the calls' return PC */
	mov	SET_FN2,d0
	call	SETTING_GET,[],4             /* d0 = Fn2's function */
	cmp	FN_OFF,d0
	bne	.Lback
	mov	KEY_FN2,d0                   /* still held? a press queued behind a shot arrives after release */
	call	KEY_STATE,[d2,d3,a2],24      /* 0 = pressed (fenykl's ui_key_get_state) */
	cmp	0,d0
	bne	.Lback
	call	shot_bmp,[d2,d3,a2,a3],0x40
.Lback:
	mov	(4,sp),d0
	add	8,sp
.Lgo:
	jmp	AP_POST

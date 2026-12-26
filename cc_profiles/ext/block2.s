/* SPDX-License-Identifier: Apache-2.0
 * block2.s — header and start of the second feature block (up to 32 KiB; loaded by block2_load.s; notes/46).
 *
 * Self-contained: nothing here refers to the first block, which finds the entries it needs in the header. New features go
 * here. As in the first block, everything written at run time is in .work and goes through the cached alias.
 */
	.am33_2
	.section .header, "ax"
	.ascii	"E11Y"
	.long	0				/* used size, reloc table, crc: the packer */
	.hword	0, 0
	.long	0
	.long	b2_init				/* +16 */
	.long	wheel_enter			/* +20 the look info panel (lookinfo.s): enter hook of the state 0x0202 */
	.long	wheel_key			/* +24 and its handler for what stock handler 5 gets */
	.long	b2_ev				/* +28 on every GUI message (grain.s) */
	.long	wheel_grey			/* +32 the wheel's pictures without colours (ring.s); on the other processor */
	.long	pk_look				/* +36 which pack (packs.s): find_look's entry; on the other processor too */
	.long	pk_sync				/* +40 on a half-press: the extra packs on or off */
	.long	pk_str				/* +44 GetString for the look's name */
	.long	pk_page				/* +48 the menu page Extra Look Packs (packpage.s) */

	.text
/* every byte of .work is written here first: no stale line can show */
b2_init:
	mov	work2,a0
	mov	work2_words,d1
	clr	d0
1:	mov	d0,(a0)
	inc4	a0
	add	-1,d1
	bne	1b
	retf	[],0

/* a0 = create_hud_widget(a3 = panel, a1 = descriptor), as hud_dof.s's: made, added to the panel, created */
	.global	create_hud_widget
create_hud_widget:
	movm	[a2],(sp)
	add	-4,sp
	movhu	(a1),d0
	mov	a3,d1
	call	CreateInstance,[d2,a2,a3],24
	cmp	0,a0
	beq	1f
	mov	a0,a2
	mov	a0,a1
	mov	a3,a0
	call	GPanel_AddChild,[a2],8
	mov	a2,a0
	mov	a3,a1
	call	GControl_OnCreate,[],0
	mov	a2,a0
1:	ret	[a2],8

/* a stock label's descriptor (88 B, notes/30) and its two rects: what differs is set in a copy of it */
	.balign	4
	.global	lab_tmpl
lab_tmpl:
	.long	0x8010, 0, 9, key_zero2, 2, 0, 0, 0xf, 0xf, 0x100, 0, 0, 1, 0xffff, 7, 1, 0, 0, 0, 100, 1, 0
	.long	0, 0, 0, 0
key_zero2:	.long	0, 0

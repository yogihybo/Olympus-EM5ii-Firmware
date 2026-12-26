/* SPDX-License-Identifier: Apache-2.0
 * packpage.s — the page Custom Features > Extra Look Packs (notes/56): the switch and what is known of each pack's file.
 *
 * It is the stock settings page 0x10 (state 0x0e1f, panel 219), which no menu of the camera opens. The first block hands the menu its
 * record, rows and actions in place of the stock ones (ext_afmenu, ext_subitems, ext_act in block.s).
 */
	.am33_2
	.equ	NPK,		6
	.equ	TXT,		12
	.equ	ROWS,		7			/* one screen; -4, always the built-in B&W looks, has no row */
	.equ	NOSTR,		0x60f8dae4		/* the stock records' empty string */

	.text
/* pk_page() -> a0 = the page: its record, at +20 its rows' ids; a1 = a u16 per row: 1 = grey. The texts are made anew. In the menu's task */
	.global	pk_page
pk_page:
	movm	[d2,d3,a2,a3],(sp)
	add	-4,sp
	mov	pp_grey,a0			/* 16 B, as the first block copies; the switch's stays 0 */
	clr	d0
	mov	d0,(a0)
	mov	d0,(4,a0)
	mov	d0,(8,a0)
	mov	d0,(12,a0)
	clr	d2				/* d2 = the pack, in the page's order */
	mov	pp_txt,a2			/* a2 = its text */
1:	mov	pp_file,a0
	add	d2,a0
	movbu	(a0),d3				/* d3 = its file (packs.s) */
	mov	d3,d0
	asl2	d0
	mov	pk_at,a0
	add	d0,a0
	mov	(a0),a3
	cmp	0,a3
	beq	2f
	movhu	(24,a3),d0			/* it is in memory: "29 looks" */
	mov	a2,a0
	cmp	10,d0
	bcs	4f
	clr	d1
3:	inc	d1
	add	-10,d0
	cmp	10,d0
	bcc	3b
	add	0x30,d1
	movbu	d1,(a0)
	inc	a0
4:	add	0x30,d0
	movbu	d0,(a0)
	inc	a0
	mov	pp_looks,a1
	bra	6f
2:	mov	pp_grey + 2,a0			/* grey */
	mov	d2,d0
	add	d0,d0
	add	d0,a0
	mov	1,d0
	movhu	d0,(a0)
	mov	a2,a0
	mov	pp_notyet,a1
	mov	pk_why,a3
	add	d3,a3
	movbu	(a3),d0
	cmp	0,d0
	beq	6f
	mov	pp_nofile,a1
	cmp	1,d0
	beq	6f
	mov	pp_bad,a1
6:	movbu	(a1),d0				/* the text, with its 0 */
	inc	a1
	movbu	d0,(a0)
	inc	a0
	cmp	0,d0
	bne	6b
	add	TXT,a2
	inc	d2
	cmp	NPK,d2
	bne	1b
	mov	pp_rec,a0
	mov	pp_grey,a1
	ret	[d2,d3,a2,a3],20

	.balign	4
pp_rec:	.long	0x10, pp_rows, ROWS, pp_title, 0x60f93e48	/* as the stock records at 0x60f94328; the last: the page's bottom line */
	.hword	CF_SW, PK_ROW, PK_ROW+1, PK_ROW+2, PK_ROW+3, PK_ROW+4, PK_ROW+5, 0
pp_title: .long	5, pp_s
	.macro	ROW id, name, vals, n
	.long	\id, 5, \name, \vals, \n, 0, NOSTR, \vals, \n
	.endm
pp_rows:
	ROW	CF_SW, pp_n, pp_vsw, 2
	.irp	k, 0, 1, 2, 3, 4, 5
	ROW	PK_ROW+\k, pp_n\k, pp_v\k, 1
	.endr
pp_vsw:	.long	0, 5, pp_off, 1, 5, pp_on
	.irp	k, 0, 1, 2, 3, 4, 5
pp_v\k:	.long	0, 5, pp_txt + TXT * \k
	.endr
pp_file: .byte	5, 4, 3, 0, 1, 2		/* +3, +2, +1, -1, -2, -3 in pk_names */
pp_s:	.asciz	"Extra Look Packs"
pp_n:	.asciz	"Use Rear Dial"
pp_n0:	.asciz	"Pack +3"
pp_n1:	.asciz	"Pack +2"
pp_n2:	.asciz	"Pack +1"
pp_n3:	.asciz	"Pack -1"
pp_n4:	.asciz	"Pack -2"
pp_n5:	.asciz	"Pack -3"
pp_off:	.asciz	"Off"
pp_on:	.asciz	"On"
pp_looks: .asciz	" looks"
pp_notyet: .asciz	"Not loaded"
pp_nofile: .asciz	"No file"
pp_bad:	.asciz	"Not valid"

	.section .work, "aw", @nobits
	.balign	4
	.global	pp_txt, pp_grey
pp_txt:	.space	TXT * NPK
pp_grey: .space	16

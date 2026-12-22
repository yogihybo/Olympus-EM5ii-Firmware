/* SPDX-License-Identifier: Apache-2.0
 * menu_block.s — Custom Features (Tab 4) data, SD-card-with-bolt icon, and menu_open hook (E-M5 II fw 4.1).
 *
 * Linked at 0x0 and loaded from flash tail 0x4141c000 into a 2048 B scheap_phyalloc block by ext_init.
 * +0: "MENU" magic, +4: bra menu_init(a0 = M_cached), +8: jmp menu_open(a0 = M_cached, d2 = idx).
 */
	.am33_2
	.equ	ICON_DST,	0xa2e539e8
	.equ	ICON_SZ_AT,	0xa2e53fdc
	.equ	ICON_SZ_VAL,	0x00000548
	.equ	ICON_BYTES,	1396
	.equ	STOCK_MASTER,	0x60f6fb4c
	.equ	STOCK_TABS,	0x60f6fa5c
	.equ	STOCK_ITEMS,	0x60f6f9b4
	.equ	STOCK_BOTTOM,	0x60f6faec
	.equ	STOCK_HELP,	0x60f6faa4
	.equ	MENU_CONT,	0x60c8d56f
	.equ	BSS_LOOKS_PTR,	0xa1c18afc
	.equ	M_CACHED,	0xa1c18b2c
	.equ	LOOKS_MAGIC,	0x42375045	/* "EP7B" */

	.section .header, "ax"
	.ascii	"MENU"
	.balign	4
	bra	menu_init			/* +4 */
	.balign	4
	bra	menu_open			/* +8 */
	.balign	4
	bra	copy_icon_if_3			/* +12 */
	.balign	4

	.text
/* menu_init(a0 = M_cached): relocate internal pointers, copy stock tab/item tables, patch Tab 4, copy icon. */
menu_init:
	movm	[d2,d3,a2,a3],(sp)
	add	-4,sp
	mov	a0,a2				/* a2 = M_cached */

	/* 1. Relocate all internal pointers listed in relocs[] */
	mov	relocs,d0
	add	a2,d0
	mov	d0,a1
1:	movhu	(a1),d0
	cmp	0xffff,d0
	beq	2f
	mov	(d0,a2),d1
	add	a2,d1
	mov	d1,(d0,a2)
	add	2,a1
	bra	1b

	/* 2. Copy stock m_tabs (72 B) and patch Tab 4 name */
2:	mov	m_tabs,d0
	add	a2,d0
	mov	d0,a0
	mov	STOCK_TABS,a1
	mov	72,d0
	call	mcpy,[],0
	mov	m_tabs+48,d0
	add	a2,d0
	mov	d0,a0
	mov	4,d0				/* tab_id=4 */
	mov	d0,(a0)
	mov	5,d0				/* label type=5 (char*) */
	mov	d0,(4,a0)
	mov	s_title,d0
	add	a2,d0
	mov	d0,(8,a0)

	/* 2b. Copy stock m_help (72 B) and patch Tab 4 help */
	mov	m_help,d0
	add	a2,d0
	mov	d0,a0
	mov	STOCK_HELP,a1
	mov	72,d0
	call	mcpy,[],0
	mov	m_help+48,d0
	add	a2,d0
	mov	d0,a0
	mov	4,d0				/* tab_id=4 */
	mov	d0,(a0)
	mov	5,d0				/* label type=5 (char*) */
	mov	d0,(4,a0)
	mov	s_tab_help,d0
	add	a2,d0
	mov	d0,(8,a0)

	/* 3. Copy stock m_items (168 B) and patch Tab 4 descriptor */
	mov	m_items,d0
	add	a2,d0
	mov	d0,a0
	mov	STOCK_ITEMS,a1
	mov	168,d0
	call	mcpy,[],0
	mov	m_items+112,d0
	add	a2,d0
	mov	d0,a0
	mov	0x00030004,d0			/* tab_id=4, count=3 */
	mov	d0,(a0)
	mov	m_rnames,d0
	add	a2,d0
	mov	d0,(4,a0)
	mov	m_rhelps,d0
	add	a2,d0
	mov	d0,(8,a0)
	mov	3,d0
	mov	d0,(12,a0)			/* sub=3 */
	mov	m_f4,d0
	add	a2,d0
	mov	d0,(16,a0)			/* ext=m_f4 */
	mov	1,d1
	mov	d1,(20,a0)			/* x6=1 (0x8ef has inline picker) */
	mov	d0,(24,a0)			/* f4_ptr=m_f4 */

	call	sync_menu,[d2,a3],12
	ret	[d2,d3,a2,a3],20

/* menu_open(a0 = M_cached, d0 = idx_20, d2 = loop_i): called at 0x60c8d569. */
menu_open:
	cmp	0,d2
	bne	1f
	movm	[d2,d3,a2,a3],(sp)
	add	-4,sp
	mov	(M_CACHED),a2
	call	sync_menu,[d2,a3],12
	mov	m_master,d0
	add	a2,d0
	add	4,sp
	movm	(sp),[d2,d3,a2,a3]
	mov	MENU_CONT,a1
	jmp	(a1)
1:	add	STOCK_MASTER,d0
	mov	MENU_CONT,a1
	jmp	(a1)

/* sync_menu(a2 = M_cached): copy SD icon to 0xa2e539e8 and format Looks Pack string. */
sync_menu:
	mov	ICON_DST,a0
	mov	sd_icon,d0
	add	a2,d0
	mov	d0,a1
	mov	ICON_BYTES,d0
2:	movbu	(a1),d1
	inc	a1
	movbu	d1,(a0)
	inc	a0
	add	-1,d0
	bne	2b
	mov	ICON_SZ_AT,a0
	mov	ICON_SZ_VAL,d0
	mov	d0,(a0)

	/* Format s_looks_buf from *(BSS_LOOKS_PTR) */
	mov	s_looks_buf,d0
	add	a2,d0
	mov	d0,a0				/* dst */
	mov	(BSS_LOOKS_PTR),a1
	cmp	0,a1
	beq	.Lnot_loaded
	mov	(a1),d0
	cmp	LOOKS_MAGIC,d0
	bne	.Lnot_found
	/* Loaded: copy "Loaded (" + decimal count + ")" */
	mov	s_loaded,d0
	add	a2,d0
	mov	a1,a3				/* save P */
	mov	d0,a1
	mov	8,d0				/* "Loaded (" */
	call	mcpy,[],0
	movhu	(24,a3),d0			/* n looks (1..32) */
	mov	10,d1
	clr	d2
1:	cmp	d1,d0
	bcs	2f
	sub	d1,d0
	inc	d2
	bra	1b
2:	cmp	0,d2
	beq	3f
	add	0x30,d2
	movbu	d2,(a0)
	inc	a0
3:	add	0x30,d0
	movbu	d0,(a0)
	inc	a0
	mov	0x29,d0				/* ')' */
	movbu	d0,(a0)
	inc	a0
	clr	d0
	movbu	d0,(a0)
	ret	[d2,a3],12

.Lnot_loaded:
	mov	s_unloaded,d0
	bra	.Lcp_str
.Lnot_found:
	mov	s_missing,d0
.Lcp_str:
	add	a2,d0
	mov	d0,a1
	mov	12,d0
	call	mcpy,[],0
	ret	[d2,a3],12

/* copy_icon_if_3(): called via calls (a0) from GETTER_W(0x8ef); copy SD icon if *(ICON_SZ_AT) == 3. */
copy_icon_if_3:
	mov	ICON_SZ_AT,a0
	mov	(a0),d0
	cmp	3,d0
	bne	1f
	movm	[d2,a2],(sp)
	mov	(M_CACHED),a2
	mov	ICON_DST,a0
	mov	sd_icon,d0
	add	a2,d0
	mov	d0,a1
	mov	ICON_BYTES,d0
2:	movbu	(a1),d1
	inc	a1
	movbu	d1,(a0)
	inc	a0
	add	-1,d0
	bne	2b
	mov	ICON_SZ_AT,a0
	mov	ICON_SZ_VAL,d0
	mov	d0,(a0)
	movm	(sp),[d2,a2]
1:	retf	[],0

/* mcpy(a0 = dst, a1 = src, d0 = len) */
mcpy:
	movbu	(a1),d1
	inc	a1
	movbu	d1,(a0)
	inc	a0
	add	-1,d0
	bne	mcpy
	retf	[],0

	.balign	4
m_master:
	.long	0x00060000			/* flags=0, tab_count=6 */
	.long	m_tabs
	.long	m_help
	.long	m_items
	.long	STOCK_BOTTOM

m_tabs:	.space	72
m_help:	.space	72
m_items:.space	168

m_rnames:
	.long	0x8ef, 5, s_r0
	.long	0x8f0, 5, s_r1
	.long	0x8f1, 5, s_r2

m_rhelps:
	.long	0x8ef, 5, s_h0
	.long	0x8f0, 5, s_h1
	.long	0x8f1, 5, s_h2

m_f4:
	.hword	0x8ef, 2
	.long	m_c0
	.hword	0x8f0, 1
	.long	m_c1
	.hword	0x8f1, 1
	.long	m_c2

m_c0:
	.long	0, 5, s_off
	.long	1, 5, s_on
m_c1:
	.long	0, 5, s_looks_buf
m_c2:
	.long	0, 5, s_build

relocs:
	.hword	m_master + 4
	.hword	m_master + 8
	.hword	m_master + 12
	.hword	m_rnames + 8, m_rnames + 20, m_rnames + 32
	.hword	m_rhelps + 8, m_rhelps + 20, m_rhelps + 32
	.hword	m_f4 + 4, m_f4 + 12, m_f4 + 20
	.hword	m_c0 + 8, m_c0 + 20
	.hword	m_c1 + 8
	.hword	m_c2 + 8
	.hword	0xffff

s_title:	.asciz	"Custom Features"
s_tab_help:	.asciz	"Custom firmware features."
s_r0:		.asciz	"@A022@ Distance Bar"
s_off:		.asciz	"Off"
s_on:		.asciz	"On"
s_r1:		.asciz	"@A07D@ Looks Pack"
s_r2:		.asciz	"@A00A@ Firmware Build"
	.include	"build_str.inc"
s_h0:		.asciz	"Focus distance bar."
s_h1:		.asciz	"LOOKS.BIN pack status."
s_h2:		.asciz	"Custom firmware version."
s_loaded:	.ascii	"Loaded ("
s_unloaded:	.asciz	"Not loaded"
s_missing:	.asciz	"Not found"
s_looks_buf:	.asciz	"Not loaded"
	.space	6

	.balign	4
sd_icon:
	.incbin	"sd_bolt.rle"

/* SPDX-License-Identifier: Apache-2.0
 * block.s — the feature block's header, entry table and load-time setup (E-M5 II fw 4.1; notes/31).
 *
 * One E11X blob (pack_flash_ext.py, flash_ext_loader.s): the live-view distance bar (hud_dof.s) and Preset MF
 * (premf/*.s). The image holds only guarded stubs (stubs.s), which jump to the entry table here once the loader has
 * published the block, and the loader. Everything written at run time is in .work, the part of the 16 KiB heap
 * block after the blob, and only through the cached alias. No stock data is stored in the blob: tables that extend a
 * stock one are built from it at load. Those that nothing but the camera's descriptors points at (B_*) are in a second heap
 * block, big_ptr, the same way.
 */
	.am33_2
	.equ	DELTA_UC,	0x40000000
	.equ	B_P4_IDX,	2704			/* in the second block */
	.equ	B_ICON,		2704 + 1440		/* in the second block: the tab icon (cf_icon) */
	.equ	ICON_BITS,	2048			/* room for one RLE image (ours need about 1.4 KB) */
	/* in the second block: tables only the camera's own descriptors point at. From the next 64 B after the icon, which is
	   written uncached: no cache line holds both */
	.equ	B_TABS,		B_ICON + 64 + 2 * ICON_BITS + 16
	.equ	B_P4_HND,	B_TABS			/* 476 */
	.equ	B_AFREC,	B_P4_HND + 476		/* 384 */
	.equ	B_SS_CODES,	B_AFREC + 384		/* 304 */
	.equ	B_SS_IDX,	B_SS_CODES + 304	/* 192 */
	.equ	B_AFM_TBL,	B_SS_IDX + 192		/* 144 */
	.equ	B_SS_HND,	B_AFM_TBL + 144		/* 100 */
	.equ	B_TA,		B_SS_HND + 100		/* 72 each */
	.equ	B_TB,		B_TA + 72
	.equ	B_TS,		B_TB + 72
	.equ	B_AFM_LIST,	B_TS + 72
	.equ	B_SS_ENT,	B_AFM_LIST + 72		/* 20 */
	.equ	B_M_TABS,	B_SS_ENT + 20		/* 72 */
	.equ	B_M_HELP,	B_M_TABS + 72		/* 72 */
	.equ	B_M_ITEMS,	B_M_HELP + 72		/* 168 */
	.equ	B_M_MASTER,	B_M_ITEMS + 168		/* 20 */
	.equ	B_PDESC,	B_M_MASTER + 20		/* 44 */
	.equ	B_SCPL,		B_PDESC + 44		/* 96 */
	.equ	B_LVL,		B_SCPL + 96		/* 96 */
	.equ	BIG_SIZE,	B_LVL + 96
	.global	B_PDESC, B_SCPL, B_LVL, big_ptr, s_off
	.equ	TABS_WORDS,	(BIG_SIZE - B_TABS) / 4
	.equ	CF_FIRST,	2287			/* Custom Features' rows: 2287-2292 (notes/49) */
	.equ	CF_PROP,	0x9192			/* their store: property 0x919 element 2, u16, "P" + bits */

	.section .header, "ax"
	.ascii	"E11X"
	.long	0				/* used size, reloc table, crc: the packer */
	.hword	0, 0
	.long	0
	.long	ext_init
	.long	0, 0, 0

/* entry table: 16 B each, at 32 + 16 n (stubs.s has the same order). A guarded stub has pushed 8 B and kept a0 at
   (4,sp): undo that, then the handler runs with every register and the stack as at the hook site. */
	.macro	ENTRY h
	.balign	16, 0xcb
	mov	(4,sp),a0
	add	8,sp
	jmp	\h
	.endm
	.macro	PLAIN h
	.balign	16, 0xcb
	jmp	\h
	.endm
	.global	ext_entries
ext_entries:
	ENTRY	premf_ev			/* 0 GUI event filter site (then premf_hook, hud_hook) */
	ENTRY	premf_img			/* 1 image lookup */
	ENTRY	premf_str			/* 2 GetString */
	ENTRY	premf_idx			/* 3 image item set-index */
	ENTRY	premf_lvcode			/* 4 the AF icon's code */
	ENTRY	ext_bar				/* 5 the setting bar's lists */
	ENTRY	premf_get			/* 6 settings getter */
	ENTRY	premf_set			/* 7 settings setter */
	ENTRY	premf_lock			/* 8 the focus task's snapshot */
	ENTRY	premf_judge			/* 9 release judgement */
	ENTRY	premf_mfs			/* 10 startMFsetting */
	PLAIN	premf_case			/* 11 panel 240 */
	PLAIN	premf_ctor			/* 12 object 0x60f0 */
	ENTRY	premf_touch			/* 13 what a tap on live view does */
	ENTRY	ext_afmenu			/* 14 the menu's AF Mode lists (Custom Menu A) */
	ENTRY	ext_menu			/* 15 the main menu's tabs: Custom Features */
	ENTRY	ext_stack			/* 16 focus stacking: Olympus's lens list */
	ENTRY	ext_rec				/* 17 a movie's time limit */
	ENTRY	ext_ring			/* 18 the Color Creator wheel's pictures: the second block's (ring.s) */
	ENTRY	ext_find			/* 19 find_look: the second block's (packs.s) */
	PLAIN	ext_hls				/* 20 an event of the half-press task */
	ENTRY	ext_act				/* 21 the menu's list of actions */
	ENTRY	ext_subitems			/* 22 a menu page's rows, or a picker's choices */

	.text
/* the second block's wheel_grey, or what the site did. On the other processor: the word is written and read uncached */
ext_ring:
	mov	ring_at + 0x40000000,a1
	mov	(a1),a1
	cmp	0,a1
	beq	1f
	jmp	(a1)
1:	mov	(4,a0),d0
	mov	(12,sp),a0
	mov	d0,(a0)
	jmp	RING_BACK
	.balign	4
ring_at:	.long	0
find_at:	.long	0

/* the second block's pk_look, or what the site did. On the other processor too: as ext_ring. a0 and a1 are free here */
ext_find:
	mov	find_at + 0x40000000,a1
	mov	(a1),a1
	cmp	0,a1
	beq	1f
	jmp	(a1)
1:	mov	(0xa1c18afc),a0
	jmp	FIND_BACK

/* called on every event (d0) of the half-press task, after LOOKS.BIN's loader: on a half-press, the extra packs on or off */
ext_hls:
	cmp	0x02000100,d0
	beq	1f
	retf	[],0
1:	add	-4,sp
	mov	(b2_sync),d0
	cmp	0,d0
	beq	2f
	call	cf_bits,[d2,d3],12
	lsr	3,d0
	and	1,d0
	mov	(b2_sync),a0
	calls	(a0)
2:	ret	[],4

/* copy d0 bytes from a1 to a0 (d0 > 0); a0 and a1 end past the data */
cpy:	movbu	(a1),d1
	inc	a1
	movbu	d1,(a0)
	inc	a0
	add	-1,d0
	bne	cpy
	retf	[],0

	.macro	COPY to, from, n
	mov	\to,a0
	mov	\from,a1
	mov	\n,d0
	call	cpy,[],0
	.endm
	.macro	PUT v, at
	mov	\v,d0
	mov	d0,(\at)
	.endm
	/* the same for the second block (a3 = it): to = an offset; MORE goes on where the last copy ended */
	.macro	MORE from, n
	mov	\from,a1
	mov	\n,d0
	call	cpy,[],0
	.endm
	.macro	BCOPY to, from, n
	mov	a3,a0
	add	\to,a0
	MORE	\from, \n
	.endm
	.macro	BPUT v, at			/* a pointer to v in it, at an absolute address */
	mov	a3,d0
	add	\v,d0
	mov	d0,(\at)
	.endm

/* ext_init(d0 = B uncached), called by the loader through the cached alias before it publishes the block: the
   tables in .work. Nothing in the camera points at them yet (ext_attach, entry 5 and premf_idx do that). d0 = 0. */
	.global	ext_init
ext_init:
	movm	[d2,d3,a2,a3],(sp)
	add	-4,sp
	mov	work,a0				/* every byte of .work written here first: no stale line can show */
	mov	work_words,d1
	clr	d0
1:	mov	d0,(a0)
	inc4	a0
	add	-1,d1
	bne	1b

	mov	BIG_SIZE,d0			/* the second block: none = declined, the camera stays stock */
	call	SCHEAP_PHYALLOC,[],4
	cmp	0,a0
	bne	1f
	mov	1,d0
	ret	[d2,d3,a2,a3],20
1:	add	-DELTA_UC,a0
	mov	a0,(big_ptr)
	mov	a0,a3				/* a3 = it, throughout */
	add	B_TABS,a0
	mov	TABS_WORDS,d1
	clr	d0
1:	mov	d0,(a0)
	inc4	a0
	add	-1,d1
	bne	1b

	/* GUI parents (19 of them): 2 (SS_REC) and 4 (the menus over live view) are ours */
	COPY	w_mach, 0x60f39ab4, 76
	PUT	w_ss, w_mach+4
	PUT	w_p4, w_mach+12

	/* parent 2 with a fifth child, state 0x0205: stock handlers 0..19 + ours, 35 codes + the power switch's and the
	   mode dial's, [code][child] with our column */
	COPY	w_ss, ss_desc, 32
	BPUT	B_SS_IDX, w_ss+8
	BPUT	B_SS_HND, w_ss+12
	BPUT	B_SS_CODES, w_ss+16
	BCOPY	B_SS_HND, 0x60f870c8, 80
	MORE	ss_hnd_ours, 16
	BPUT	B_SS_ENT, w_ss+20
	BCOPY	B_SS_ENT, ss_enter, 20
	BCOPY	B_SS_CODES, 0x60f86fb0, 280
	MORE	ss_codes_ours, 24
	mov	a3,a0
	add	B_SS_IDX,a0
	mov	0x60f87118,a1
	mov	ss_col5,a2
	mov	35,d2
2:	mov	4,d0
	call	cpy,[],0
	movbu	(a2),d1
	inc	a2
	movbu	d1,(a0)
	inc	a0
	add	-1,d2
	bne	2b
	mov	a3,a0
	add	B_SS_IDX + 175,a0
	mov	3,d2				/* our three codes: ignored (1) by the stock children, MENU (20) by ours */
3:	mov	0x01010101,d0
	movbu	d0,(a0)
	movbu	d0,(1,a0)
	movbu	d0,(2,a0)
	movbu	d0,(3,a0)
	mov	20,d0
	movbu	d0,(4,a0)
	add	5,a0
	add	-1,d2
	bne	3b

	/* parent 4: INFO (code row 10) in child 7, the setting bar, goes to premf_info */
	COPY	w_p4, 0x60f80e04, 32
	mov	119,d0
	movhu	d0,(w_p4+4)
	mov	a3,d0
	add	B_P4_IDX,d0
	mov	d0,(w_p4+8)
	BPUT	B_P4_HND, w_p4+12
	BCOPY	B_P4_HND, 0x60f805ec, 472
	mov	premf_info,d0
	mov	d0,(a0)
	mov	a3,a0
	add	B_P4_IDX,a0
	mov	0x60f807c4,a1
	mov	1440,d0
	call	cpy,[],0
	mov	118,d0
	movbu	d0,(B_P4_IDX+10*20+6,a3)

	/* the AF group: a sixth record {0, 0, 0, 1} for value 9 */
	COPY	w_afdesc, 0x603ad020, 20
	BPUT	B_AFREC, w_afdesc+4
	PUT	af_vals, w_afdesc+8
	mov	384,d0
	movhu	d0,(w_afdesc+12)
	BCOPY	B_AFREC, 0x6039fa20, 320
	mov	1,d0
	mov	d0,(12,a0)
	COPY	w_afdesc2, w_afdesc, 20		/* 537's group, the Fn lever's second AF mode: its five records are 290's */
	PUT	(0x603ad4bc), w_afdesc2

	/* the setting bar: 52 records of 52 B, numbers 11 and 12 (the AF mode; 12 has its own copy of 11's lists) with a sixth icon and label */
	mov	a3,a0
	mov	0x60f63f48,a1
	mov	2704,d0
	call	cpy,[],0
	BCOPY	B_TA, 0x60f61030, 60
	MORE	row_icon, 12
	BCOPY	B_TB, 0x60f6106c, 60
	MORE	row_icon, 12
	BCOPY	B_TS, 0x60f610a8, 60
	MORE	row_text, 12
	mov	a3,d0
	add	B_TA,d0
	mov	d0,(572+4,a3)
	mov	d0,(624+4,a3)
	mov	a3,d0
	add	B_TB,d0
	mov	d0,(572+8,a3)
	mov	d0,(624+8,a3)
	mov	a3,d0
	add	B_TS,d0
	mov	d0,(572+36,a3)
	mov	d0,(624+36,a3)
	mov	6,d0
	mov	d0,(572+12,a3)
	mov	d0,(624+12,a3)
	mov	d0,(572+40,a3)
	mov	d0,(624+40,a3)

	/* the AF icon's image lists (SCP cell; live view) with a sixth entry, and our panel's descriptor */
	BCOPY	B_SCPL, 0x60ec0b7c, 80
	MORE	ent_scp, 16
	MORE	0x60f02608, 80
	MORE	ent_lv, 16
	BCOPY	B_PDESC, 0x60df33c0, 44
	mov	0x60f0,d0
	movhu	d0,(B_PDESC,a3)

	/* the menu's AF Mode (Custom Menu A; setting group 15: 290, 291, 537, 540): its 20-B record, the four 36-B rows and the
	   value list, with a sixth value (P-MF) for 290 and 537, the Still Picture rows. Each of those rows has two pointers to
	   copies of the same 5-entry list (+12, +28; counts at +16, +32): both get ours. 291 and 540 (Movie) stay stock */
	COPY	w_afm_rec, 0x60f94454, 20
	BPUT	B_AFM_TBL, w_afm_rec+4
	BCOPY	B_AFM_TBL, 0x60f92990, 144
	BCOPY	B_AFM_LIST, 0x60f903b0, 60
	MORE	afm_pmf, 12
	mov	a3,d0
	add	B_AFM_LIST,d0
	mov	6,d1
	.irp	o, 12, 28, 72+12, 72+28
	mov	d0,(B_AFM_TBL+\o,a3)
	mov	d1,(B_AFM_TBL+\o+4,a3)
	.endr

	/* Custom Features: the main menu's tab names, help and row descriptors (6 each), tab 4 (Accessory Port, which the
	   E-M5 II hides) ours. Its rows: cf_names, cf_helps; four Off/On pickers and two of status (notes/49) */
	BCOPY	B_M_TABS, 0x60f6fa5c, 72 + 72		/* the names, then the help: one after the other in the camera too */
	BCOPY	B_M_TABS+48, cf_tab, 12
	BCOPY	B_M_HELP+48, cf_tabhelp, 12
	BCOPY	B_M_ITEMS, 0x60f6f9b4, 168
	BCOPY	B_M_ITEMS+112, cf_items, 28
	mov	0x00060000,d0			/* the main menu: 6 tabs; names, help, rows, the stock bottom line */
	mov	d0,(B_M_MASTER,a3)
	mov	a3,d0
	add	B_M_TABS,d0
	mov	d0,(B_M_MASTER+4,a3)
	add	72,d0
	mov	d0,(B_M_MASTER+8,a3)
	add	72,d0
	mov	d0,(B_M_MASTER+12,a3)
	mov	0x60f6faec,d0
	mov	d0,(B_M_MASTER+16,a3)

	/* the second block, if it loads: state 0x0202 (the Multifunction screens; child 2) gets its enter hook, and what stock
	   handler 5 gets there goes to its wheel_key, handler 24. Without it that state is stock */
	call	b2_load,[],0
	cmp	0,a0
	beq	9f
	mov	(20,a0),d0
	mov	d0,(B_SS_ENT + 4,a3)
	mov	(24,a0),d0
	mov	d0,(B_SS_HND + 96,a3)
	mov	(28,a0),d0
	mov	d0,(b2_msg)
	mov	(32,a0),d0
	mov	d0,(ring_at + 0x40000000)
	mov	(36,a0),d0
	mov	d0,(find_at + 0x40000000)
	mov	(40,a0),d0
	mov	d0,(b2_sync)
	mov	(44,a0),d0
	mov	d0,(b2_str)
	mov	(48,a0),d0
	mov	d0,(b2_page)
	mov	25,d0
	movhu	d0,(w_ss+4)
	mov	a3,a0
	add	B_SS_IDX + 1,a0
	mov	35,d2
4:	movbu	(a0),d0
	cmp	5,d0
	bne	5f
	mov	24,d0
	movbu	d0,(a0)
5:	add	5,a0
	add	-1,d2
	bne	4b
9:	clr	d0
	ret	[d2,d3,a2,a3],20

/* ext_attach: on every GUI event, in the GUI task, before the event is handled: the three pointers the camera keeps in RAM to
   tables of which we have a longer copy. Checked each time, so a rebuild by the camera is followed. Uses d0, d1, a0, a1 */
	.global	ext_attach
ext_attach:
	mov	(0x615e9970),a0			/* the GUI state machine: +4 the parent table */
	cmp	0,a0
	beq	1f
	mov	(4,a0),d0
	cmp	0x60f39ab4,d0
	bne	1f
	mov	w_mach,d0
	mov	d0,(4,a0)
	.macro	NODE node, id, stock, ours	/* a group's node {descriptor, next} in the settings hash */
	mov	(\node),a0
	cmp	0,a0
	bne	3f
	mov	(0x618655ac+4*(\id & 127)),a0
2:	cmp	0,a0
	beq	4f
	mov	(a0),d0
	cmp	\stock,d0
	beq	3f
	mov	(4,a0),a0
	bra	2b
3:	mov	(a0),d0
	cmp	\stock,d0
	bne	4f
	mov	a0,(\node)
	mov	\ours,d0
	mov	d0,(a0)
4:
	.endm
1:	NODE	w_node, 290, 0x603ad020, w_afdesc
	NODE	w_node2, 537, 0x603ad4bc, w_afdesc2
	retf	[],0

/* 0x60c7df22 (call X,[d2,d3,a2],12; d0 = table id, a1 = &count; a0 = the records): table 0 is the setting bar's */
ext_bar:
	exthu	d0
	cmp	0,d0
	bne	1f
	mov	52,d0
	movhu	d0,(a1)
	mov	(big_ptr),a0			/* the bar's records are its start */
	retf	[d2,d3,a2],12
1:	mov	0,a0				/* the 5 bytes the jmp replaced */
	clr	d1
	clr	d3
	jmp	BAR_BACK

/* 0x60cddb23, the menu's lookup of a setting group's record (20 B each from 0x60f94328), at the match: d1 = the record,
   d3 = the group. Group 15, AF Mode, gets our copy. Then the 5 bytes the jmp replaced */
ext_afmenu:
	cmp	15,d3
	bne	2f
	mov	w_afm_rec,d1
	bra	1f
2:	cmp	PAGE_NO,d3			/* a page no stock menu opens: Extra Look Packs (packpage.s) */
	bne	1f
	mov	(b2_page),a0
	cmp	0,a0
	beq	1f
	calls	(a0)
	mov	a0,d1
1:	mov	(8,sp),a0
	mov	d1,(a0)
	mov	d1,(16,sp)
	jmp	AFM_BACK

/* 0x60c8d569, the main menu's builder, at its walk of the menu descriptors (20 B each from 0x60f6fb4c; d2 = the index,
   d0 = 20 d2). The first is the main menu's: ours, with tab 4 replaced. Then the 6 bytes the jmp replaced. d1, a0, a1 free */
ext_menu:
	cmp	0,d2
	bne	1f
	call	cf_looks,[d2,d3],12
	call	cf_icon,[d2,d3,a2,a3],44
	mov	(big_ptr),d0
	add	B_M_MASTER,d0
	jmp	MENU_CONT
1:	add	0x60f6fb4c,d0
	jmp	MENU_CONT

/* 0x60413af3: the lens is in Olympus's list unless (a1) = -1 (d1 = -1). Row 2: any lens (that passed 0x604138f8, as
   focus bracketing asks) may stack */
ext_stack:
	mov	(a1),d0
	cmp	d0,d1
	bne	1f
	call	cf_bits,[d2,d3],12
	btst	2,d0
	beq	2f
1:	mov	1,d0
	jmp	STACK_YES
2:	jmp	STACK_NO

/* 0x60555877: d0 = the movie type, (a0) := its time limit in seconds. Row 3 Off: types 3, 6 (1740) and 4 (7200) get 9 h
   (32400). The files' 4 GB and their count (5) still end a recording, and the camera's heat watch is apart (notes/47) */
ext_rec:
	cmp	6,d0
	beq	1f
	cmp	3,d0
	beq	1f
	cmp	4,d0
	beq	1f
	jmp	REC_OTHER
1:	add	-12,sp
	mov	a0,(4,sp)
	mov	d0,(8,sp)
	call	cf_bits,[d2,d3],12
	mov	d0,d1
	mov	(4,sp),a0
	mov	(8,sp),d0
	add	12,sp
	btst	4,d1
	beq	2f
	mov	32400,d0
	mov	d0,(a0)
	jmp	REC_DONE
2:	cmp	4,d0
	beq	3f
	jmp	REC_1740
3:	jmp	REC_7200

/* cf_bits -> d0 = Custom Features' bits: 1 the distance bar, 2 any lens may stack, 4 no movie time limit, 8 extra look packs. Not saved
   yet: 1. call [d2,d3],12 */
	.global	cf_bits, cf_get, cf_set, cf_area
cf_bits:
	mov	CF_PROP,d0
	mov	2,d1
	mov	0,a0
	call	PROP_READ,[d2,d3],12
	mov	d0,d1
	lsr	8,d1
	and	0xff,d1
	cmp	0x50,d1
	beq	1f
	mov	1,d0
1:	and	0xff,d0
	ret	[d2,d3],12
/* cf_get(d0 = a row's setting) -> d0 = its value: the pickers 0 = Off, 1 = On; the status rows 0. call [d2,d3],12 */
cf_get:
	mov	d0,d2
	call	cf_bits,[d2,d3],12
	add	-CF_FIRST,d2
	cmp	4,d2
	bcs	1f
	bne	4f				/* Looks Pack: its text again, as LOOKS.BIN may have loaded since the menu */
	call	cf_looks,[d2,d3],12		/* was built (the builder runs once: opened before the first half-press, */
4:	clr	d0				/* the row kept "Not loaded") */
	ret	[d2,d3],12
1:	lsr	d2,d0				/* a picker: On = its bit */
	and	1,d0
	ret	[d2,d3],12
/* cf_set(d0 = a picker row's setting, d1 = 0 / 1). call [d2,d3],12 */
cf_set:
	mov	d0,d2
	mov	d1,d3
	call	cf_bits,[d2,d3],12
	add	-CF_FIRST,d2
	cmp	4,d2
	bcc	9f
	mov	1,d1
	asl	d2,d1
	mov	d1,a0
	not	d1
	and	d1,d0
	and	1,d3
	beq	2f
	mov	a0,d1
	or	d1,d0
2:	add	0x5000,d0
	mov	d0,a1
	mov	CF_PROP,d0
	mov	2,d1
	mov	0,a0
	call	PROP_WRITE,[d2],28
9:	ret	[d2,d3],12

/* 0x60c68827(a0 = the page, a1 = its actions, d0 = how many) looks a chosen row or value up. Our tab's record still has the Accessory
   Port's list, which nothing else uses: ours instead (its place in the image is too small). The page Extra Look Packs has none */
ext_act:
	cmp	ACT_STOCK,a1
	bne	2f
	mov	cf_acts,a1
	mov	7,d0
	bra	1f
2:	mov	(72,a0),a2			/* the page's record; a2 is set below */
	cmp	PAGE_KEY,a2
	bne	1f
	mov	cf_acts2,a1
	mov	2,d0
1:	mov	a0,a2				/* the five bytes the jmp replaced */
	mov	a1,(20,sp)
	mov	a0,(8,sp)
	jmp	ACT_BACK
/* 0x60c6cf67(a0 = a new list; 60(a0) = a setting, or a page's list of rows): fills in how many (68), which are grey (72), their ids or
   values (76), the current one (70), the first and last not grey (80, 82). Ours: the four pickers' [0 = Off, 1 = On] and the page Extra
   Look Packs. The site's frame is free but for (0) and its registers are saved */
ext_subitems:
	mov	(60,a0),d0
	cmp	PAGE_ROWS,d0
	beq	2f
	add	-CF_FIRST,d0
	cmp	4,d0
	bcs	1f
8:	mov	a0,(4,sp)			/* what the jmp replaced */
	mov	a0,d0
	add	70,d0
	jmp	SUBITEMS_CONT
1:	mov	mdr,d0
	mov	d0,(4,sp)
	mov	a0,a2
	mov	4,d0
	call	GMALLOC,[],4
	clr	d0
	mov	d0,(a0)
	mov	a0,(72,a2)
	mov	4,d0
	call	GMALLOC,[],4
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
	bra	7f
2:	mov	(b2_page),d1
	cmp	0,d1
	beq	8b
	mov	mdr,d0
	mov	d0,(4,sp)
	mov	a0,a2
	mov	d1,a0
	calls	(a0)				/* a0 = the page, a1 = which rows are grey */
	mov	a0,d2
	mov	a1,d3
	mov	16,d0
	call	GMALLOC,[],4
	mov	a0,(72,a2)
	mov	d3,a1
	mov	16,d0
	call	cpy,[],0
	mov	16,d0
	call	GMALLOC,[],4
	mov	a0,(76,a2)
	mov	d2,a1
	add	20,a1
	mov	16,d0
	call	cpy,[],0
	mov	7,d0
	movhu	d0,(68,a2)
	clr	d0				/* the first row, the switch, is never grey */
	movhu	d0,(70,a2)
	movhu	d0,(80,a2)
	mov	6,d1				/* the last that is not */
	mov	(72,a2),a0
	add	12,a0
3:	movhu	(a0),d0
	cmp	0,d0
	beq	4f
	add	-2,a0
	add	-1,d1
	bne	3b
4:	movhu	d1,(82,a2)
7:	mov	(4,sp),d0
	mov	d0,mdr
	jmp	SUBITEMS_RET
/* an action, called by it with a2 = the entry found: the setting to its value. d0 = 0: the menu goes on as usual */
cf_act:
	add	-4,sp
	movhu	(4,a2),d0
	movhu	(6,a2),d1
	call	cf_set,[d2,d3],12
	clr	d0
	ret	[],4

/* cf_looks: the Looks Pack row's value, from LOOKS.BIN's block (0xa1c18afc: "EP7B", the number of looks at +24), rebuilt
   when the menu is built and each time the row's value is read (cf_get). call [d2,d3],12 */
cf_looks:
	mov	cf_lbuf,a0
	mov	(0xa1c18afc),a1
	cmp	0,a1
	beq	1f
	mov	(a1),d0
	cmp	0x42375045,d0
	bne	1f
	movhu	(24,a1),d0
	cmp	100,d0
	bcc	1f
	clr	d1
2:	cmp	10,d0
	bcs	3f
	add	-10,d0
	inc	d1
	bra	2b
3:	cmp	0,d1
	beq	4f
	add	0x30,d1
	movbu	d1,(a0)
	inc	a0
4:	add	0x30,d0
	movbu	d0,(a0)
	inc	a0
	mov	s_nlooks,a1
	bra	5f
1:	mov	s_notloaded,a1
5:	call	scpy,[],0
	ret	[d2,d3],12
/* copy the string at a1 with its 0 to a0; a0 ends on the 0 */
/* cf_icon: the Custom Features tab's icon (ours: tools/make_cf_icon.py), built from cf_mask the first time the menu
   opens, into the second block (uncached, as the bar's bitmaps): +0 / +20 records of images CF_ICON (bright, rows in
   the stock icons' grey steps) and CF_ICON+1 (dim), +40 / +44 their handle words, +64 / +64+ICON_BITS the RLE
   bitmaps (hud_dof's emit packs the codes). Each row's ink gets a one-pixel rim and its colours from cf_band, as
   the stock icons' edges and shading. cf_area,
   0 until then, is what premf_img hands out. Locals: (12) area, (16) y, (20) the run's colour, (24) its length; (0)
   is the callees' return slot.
   call [d2,d3,a2,a3],44 */
	.include	"cf_icon.inc"		/* cf_mask, CF_Y0, CF_ROWS */
cf_zero:	.long	0, 0
/* the icon's bands {below y, colour, colour 2, rim}: as the stock tab icons, each grey step blends into the next in a
   checkerboard; the rim is one mid grey all round (110: 138 of 255 in the menu's palette; 106, 108, 109 are 122, 38, 182 there,
   which showed as steps on the sides); dim: one grey */
cf_band:	.byte	14, 78, 79, 110,  17, 79, 79, 110,  23, 79, 79, 110,  27, 79, 76, 110,  31, 76, 76, 110
		.byte	35, 76, 75, 110,  39, 75, 75, 110,  255, 75, 75, 110
cf_bandd:	.byte	255, 80, 80, 107
	.equ	ES_LO, 104				/* emit's writer state, as hud_dof's S_LO.. S_PTR */
	.equ	ES_HI, 108
	.equ	ES_K, 112
	.equ	ES_PTR, 116
cf_icon:
	mov	(cf_area),d0
	cmp	0,d0
	bne	9f
	mov	(big_ptr),d0
	add	DELTA_UC + B_ICON,d0
	mov	d0,(12,sp)
	mov	cf_es - ES_LO,a2
	clr	d3				/* d3 = image 0 (bright) / 1 (dim) */
1:	mov	(12,sp),a3			/* a3 = its record, d2 = its bitmap */
	mov	a3,d2
	add	64,d2
	cmp	0,d3
	beq	2f
	add	20,a3
	add	ICON_BITS,d2
2:	mov	0x0E,d0
	movhu	d0,(0,a3)
	mov	64,d0
	movhu	d0,(2,a3)
	mov	58,d0
	movhu	d0,(4,a3)
	mov	8,d0
	movhu	d0,(6,a3)
	clr	d0
	mov	d0,(8,a3)
	mov	d2,(16,a3)
	mov	d2,a0
	mov	0x0303F039,d0			/* fmt 0x03, w 64, h 58 */
	mov	d0,(a0)
	inc4	a0
	mov	a0,(ES_PTR,a2)
	clr	d0
	mov	d0,(ES_K,a2)
	mov	d0,(16,sp)
3:	mov	(16,sp),d0			/* row y: cf_rs = its ink, its rim (ink above, below, left, right), */
	add	-1,d0				/* its ink and rim colours */
	call	cf_row,[],0
	mov	cf_rs,a0
	mov	(a1),d0
	mov	d0,(8,a0)
	mov	(4,a1),d0
	mov	d0,(12,a0)
	mov	(16,sp),d0
	inc	d0
	call	cf_row,[],0
	mov	cf_rs,a0
	mov	(a1),d0
	mov	(8,a0),d1
	or	d1,d0
	mov	d0,(8,a0)
	mov	(4,a1),d0
	mov	(12,a0),d1
	or	d1,d0
	mov	d0,(12,a0)
	mov	(16,sp),d0
	call	cf_row,[],0
	mov	cf_rs,a0
	mov	(a1),d0				/* d0 = lo, (4,a0) = hi */
	mov	d0,(a0)
	mov	(4,a1),d1
	mov	d1,(4,a0)
	mov	(8,a0),d2			/* rim lo |= lo << 1 | lo >> 1 | hi << 31 */
	mov	d0,d1
	asl	1,d1
	or	d1,d2
	mov	d0,d1
	lsr	1,d1
	or	d1,d2
	mov	(4,a0),d1
	asl	31,d1
	or	d1,d2
	mov	d2,(8,a0)
	mov	(12,a0),d2			/* rim hi |= hi << 1 | hi >> 1 | lo >> 31 */
	mov	(4,a0),d1
	asl	1,d1
	or	d1,d2
	mov	(4,a0),d1
	lsr	1,d1
	or	d1,d2
	lsr	31,d0
	or	d0,d2
	mov	d2,(12,a0)
	mov	cf_band,a1			/* colours: the first band below which y lies */
	cmp	0,d3
	beq	5f
	mov	cf_bandd,a1
5:	movbu	(a1),d1
	mov	(16,sp),d0
	cmp	d1,d0
	bcs	12f
	add	4,a1
	bra	5b
12:	movbu	(1,a1),d1
	mov	d1,(16,a0)
	movbu	(2,a1),d1
	mov	d1,(24,a0)
	movbu	(3,a1),d1
	mov	d1,(20,a0)
	and	1,d0
	mov	d0,(28,a0)
	clr	d2				/* d2 = x */
6:	mov	d2,d0
	call	cf_pix,[],0
	mov	d0,(20,sp)
	mov	1,d0
	mov	d0,(24,sp)
7:	mov	(24,sp),d0			/* the run: up to 4 equal pixels in the row */
	cmp	4,d0
	beq	8f
	add	d2,d0
	cmp	64,d0
	beq	8f
	call	cf_pix,[],0
	mov	(20,sp),d1
	cmp	d1,d0
	bne	8f
	mov	(24,sp),d0
	inc	d0
	mov	d0,(24,sp)
	bra	7b
8:	mov	(20,sp),d0			/* code = colour << 2 | run - 1 */
	asl2	d0
	mov	(24,sp),d1
	add	-1,d1
	or	d1,d0
	call	emit,[],0
	mov	(24,sp),d0
	add	d0,d2
	cmp	64,d2
	bcs	6b
	mov	(16,sp),d0
	inc	d0
	mov	d0,(16,sp)
	cmp	58,d0
	bcs	3b
	mov	(ES_K,a2),d0			/* flush a part-filled word pair */
	cmp	0,d0
	beq	11f
	mov	(ES_PTR,a2),a0
	mov	(ES_LO,a2),d0
	mov	d0,(a0)
	mov	(ES_HI,a2),d0
	mov	d0,(4,a0)
	add	8,a0
	mov	a0,(ES_PTR,a2)
11:	mov	(ES_PTR,a2),d0			/* size: the bytes after the header word */
	mov	(16,a3),d1
	sub	d1,d0
	add	-4,d0
	mov	d0,(12,a3)
	inc	d3
	cmp	2,d3
	bcs	1b
	mov	(12,sp),a3			/* the handle words, then it is ready */
	mov	a3,(40,a3)
	mov	a3,d0
	add	20,d0
	mov	d0,(44,a3)
	mov	a3,(cf_area)
9:	ret	[d2,d3,a2,a3],44

/* cf_row(d0 = y) -> a1 = its mask (cf_zero outside it); clobbers d0 */
cf_row:	add	-CF_Y0,d0
	mov	cf_zero,a1
	cmp	CF_ROWS,d0
	bcc	1f
	asl	3,d0
	mov	cf_mask,a1
	add	d0,a1
1:	retf	[],0

/* cf_pix(d0 = x) -> d0 = its colour in the row in cf_rs: ink, rim or 0; clobbers d1, a1 (no calls: retf needs mdr) */
cf_pix:	mov	cf_rs,a1
	mov	d0,d1
	cmp	32,d1
	bcs	1f
	add	-32,d1
	add	4,a1
1:	mov	(a1),d0
	lsr	d1,d0
	btst	1,d0
	bne	2f
	mov	(8,a1),d0
	lsr	d1,d0
	btst	1,d0
	bne	3f
	clr	d0
	retf	[],0
2:	mov	cf_rs,a1			/* ink: the band's two colours in a checkerboard (x + y odd: the second) */
	mov	(28,a1),d0
	add	d1,d0
	btst	1,d0
	bne	4f
	mov	(16,a1),d0
	retf	[],0
4:	mov	(24,a1),d0
	retf	[],0
3:	mov	cf_rs,a1
	mov	(20,a1),d0
	retf	[],0

scpy:	movbu	(a1),d0
	inc	a1
	movbu	d0,(a0)
	cmp	0,d0
	beq	1f
	inc	a0
	bra	scpy
1:	retf	[],0

	.balign	4
cf_tab:		.long	4, 5, s_title
cf_tabhelp:	.long	4, 5, s_tabhelp
cf_items:	.hword	4, 6				/* tab 4, 6 rows */
	.long	cf_names, cf_helps, 6, cf_pick, 4, cf_pick	/* every row's choices; the 4 pickers shown with their value */
cf_names:	.long	CF_FIRST+0, 5, s_r0, CF_FIRST+1, 5, s_r1, CF_FIRST+2, 5, s_r2, CF_FIRST+4, 5, s_r4, CF_FIRST+3, 5, s_r3, CF_FIRST+5, 5, s_r5
cf_helps:	.long	CF_FIRST+0, 5, s_h0, CF_FIRST+1, 5, s_h1, CF_FIRST+2, 5, s_h2, CF_FIRST+4, 5, s_h4, CF_FIRST+3, 5, s_h3, CF_FIRST+5, 5, s_h5
cf_pick:
	.irp	k, 0, 1, 2, 3
	.hword	CF_FIRST+\k, 2
	.long	cf_offon
	.endr
	.hword	CF_FIRST+4, 1
	.long	cf_c3
	.hword	CF_FIRST+5, 1
	.long	cf_c4
cf_acts:	/* what a choice does: (level 2, row, value, cf_act), as the stock lists (24 B each) */
	.irp	k, 0, 1, 2
	.long	2, CF_FIRST+\k, cf_act, 15, 2, 0
	.long	2, CF_FIRST+\k + 0x10000, cf_act, 15, 2, 0
	.endr
	.long	1, CF_SW, 0, 14, PAGE_ST, 0	/* a row that opens a page */
cf_acts2:	/* and on that page */
	.long	2, CF_SW, cf_act, 15, 2, 0
	.long	2, CF_SW + 0x10000, cf_act, 15, 2, 0
cf_offon:	.long	0, 5, s_off, 1, 5, s_on
cf_c3:		.long	0, 5, cf_lbuf
cf_c4:		.long	0, 5, s_build
s_title:	.asciz	"Custom Features"
s_tabhelp:	.asciz	"Features of this firmware."
s_r0:		.asciz	"Distance Bar"
s_r1:		.asciz	"Stacking, Any Lens"
s_r2:		.asciz	"Unlock Movie Time Limit"
s_r3:		.asciz	"Extra Look Packs"
s_r4:		.asciz	"Looks Pack"
s_r5:		.asciz	"Firmware"
s_h0:		.asciz	"The focus distance bar in live view."
s_h1:		.asciz	"Focus stacking with any lens."
s_h2:		.asciz	"On: movies past 29 minutes."
s_h3:		.asciz	"On: more looks on the rear dial."
s_h4:		.asciz	"LOOKS.BIN on the card."
s_h5:		.asciz	"This firmware's version."
s_off:		.asciz	"Off"
s_on:		.asciz	"On"
s_nlooks:	.asciz	" looks"
s_notloaded:	.asciz	"Not loaded"
	.include	"build_str.inc"

	.balign	4
ss_desc:
	.byte	5, 0
	.hword	38, 24, 38
	.long	0, 0, 0, 0, ss_exit		/* the index, handlers, codes and enter hooks: ext_init */
	.long	0, 0
ss_enter:
	.long	0x60ccd78b, 0x60ccd05a, 0x60ccd40c, 0x60ccd60c, premf_enter
ss_exit:
	.long	0x60ccd9cf, 0x60ccd456, 0, 0x60ccd6c0, premf_exit
ss_hnd_ours:
	.long	premf_menu, premf_goto, premf_dial, premf_ok	/* 20 .. 23; 24 is the second block's */
ss_codes_ours:
	.long	0x9033, 35, 0x9030, 36, 0x9734, 37
af_vals:
	.long	0, 1, 2, 3, 5, 9
row_icon:
	.long	9
	.hword	3, PMF_ID
	.long	0x60f5ef74
row_text:
	.long	9
	.hword	4, STR_LABEL
	.long	0x60f5ef74
afm_pmf:	.long	9				/* the menu's P-MF value: as row_text, with the cell's string */
	.hword	4, STR_CELL
	.long	0x60f8dae4
ent_scp:	.hword	0xffff, 0, 7, 0, 7, 0, PMF_ID+1, 0
ent_lv:		.hword	0xffff, 0, 7, 0, 7, 0, PMF_ID, 0
/* state 0x0205's handler per code row: Color Creator's, with MENU 20, the main dial 22, OK 23 (premf/state_poke.mjs) */
ss_col5:
	.byte	1, 3, 4, 1, 1, 6, 1, 1, 1, 1, 1, 23, 1, 20, 1, 22, 7, 8, 13, 9, 12
	.byte	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1
	.balign	4
	.global	hud_ptr
hud_ptr:	.long	w_hud - 7360		/* the bar's BSS_PACK_PTR: its state no longer sits in LOOKS.BIN's block */

	.section .work, "aw", @nobits
	.balign	4
work:
w_hud:		.space	160			/* hud_dof's state + Preset MF's fields (premf_screen.s) */
	.global	b2_msg, b2_str
b2_sync:	.space	4			/* the same: the extra packs on or off, and the look's name */
b2_str:		.space	4
b2_page:	.space	4			/* the page Extra Look Packs (packpage.s) */
b2_msg:		.space	4			/* the second block's call on every GUI message, 0 = no such block */
big_ptr:	.space	4				/* the second block, cached: the bar, then B_* */
w_node:		.space	4
w_node2:	.space	4
w_mach:		.space	76
w_ss:		.space	32
w_p4:		.space	32
w_afdesc:	.space	20
w_afdesc2:	.space	20
w_afm_rec:	.space	20
cf_lbuf:	.space	16
cf_area:	.space	4				/* cf_icon */
cf_es:		.space	16
cf_rs:		.space	32				/* cf_icon's row: ink lo / hi, rim lo / hi, colour, rim colour, colour 2, y & 1 */
work_end:
	.equ	work_words, (work_end - work) / 4

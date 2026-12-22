/* SPDX-License-Identifier: Apache-2.0
 * block.s — the feature block's header, entry table and load-time setup (E-M5 II fw 4.1; notes/31).
 *
 * One E11X blob (pack_flash_ext.py, flash_ext_loader.s): the live-view distance bar (hud_dof.s) and Preset MF
 * (premf/*.s). The image holds only guarded stubs (stubs.s), which jump to the entry table here once the loader has
 * published the block, and the loader. Everything written at run time is in .work, the part of the 16 KiB heap
 * block after the blob, and only through the cached alias. No stock data is stored in the blob: tables that extend a
 * stock one are built from it at load. The two largest (w_bar, w_p4_idx) are in a second heap block, big_ptr, the same way.
 */
	.am33_2
	.equ	DELTA_UC,	0x40000000
	.equ	B_P4_IDX,	2704			/* in the second block */
	.equ	BIG_SIZE,	2704 + 1440
	.equ	EXT2_SIZE,	4096
	.equ	BSS_MENU_BASE,	0xa1c18b2c
	.equ	MENU_MAGIC,	0x554e454d		/* "MENU" */
	.equ	CRC_POLY,	0xedb88320
	.equ	BML_NORMAL_READ, 0x0101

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
	ENTRY	ext_afmenu			/* 14 AF Mode menu (Still Picture) */

	.text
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

/* ext_init(d0 = B uncached), called by the loader through the cached alias before it publishes the block: the
   tables in .work. Nothing in the camera points at them yet (ext_attach, entry 5 and premf_idx do that). d0 = 0. */
	.global	ext_init
ext_init:
	movm	[d2,d3,a2,a3],(sp)
	add	-8,sp
	mov	d1,(4,sp)			/* (4,sp) = ext_flash_read helper */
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
	ret	[d2,d3,a2,a3],24
1:	add	-DELTA_UC,a0
	mov	a0,(big_ptr)
	mov	a0,a3				/* a3 = it, throughout */

	/* GUI parents (19 of them): 2 (SS_REC) and 4 (the menus over live view) are ours */
	COPY	w_mach, 0x60f39ab4, 76
	PUT	w_ss, w_mach+4
	PUT	w_p4, w_mach+12

	/* parent 2 with a fifth child, state 0x0205: stock handlers 0..19 + ours, 35 codes + the power switch's and the
	   mode dial's, [code][child] with our column */
	COPY	w_ss, ss_desc, 32
	COPY	w_ss_hnd, 0x60f870c8, 80
	COPY	w_ss_hnd+80, ss_hnd_ours, 16
	COPY	w_ss_codes, 0x60f86fb0, 280
	COPY	w_ss_codes+280, ss_codes_ours, 24
	mov	w_ss_idx,a0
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
	PUT	w_p4_hnd, w_p4+12
	COPY	w_p4_hnd, 0x60f805ec, 472
	PUT	premf_info, w_p4_hnd+472
	mov	a3,a0
	add	B_P4_IDX,a0
	mov	0x60f807c4,a1
	mov	1440,d0
	call	cpy,[],0
	mov	118,d0
	movbu	d0,(B_P4_IDX+10*20+6,a3)

	/* the AF group: a sixth record {0, 0, 0, 1} for value 9 */
	COPY	w_afdesc, 0x603ad020, 20
	PUT	w_afrec, w_afdesc+4
	PUT	af_vals, w_afdesc+8
	mov	384,d0
	movhu	d0,(w_afdesc+12)
	COPY	w_afrec, 0x6039fa20, 320
	PUT	1, w_afrec+320+12
	COPY	w_afdesc2, w_afdesc, 20		/* 537's group, the Fn lever's second AF mode: its five records are 290's */
	PUT	(0x603ad4bc), w_afdesc2

	/* the setting bar: 52 records of 52 B, number 11 (SCP AF mode) & 12 (Menu AF mode) with a sixth icon and label */
	mov	a3,a0
	mov	0x60f63f48,a1
	mov	2704,d0
	call	cpy,[],0
	COPY	w_ta, 0x60f61030, 60
	COPY	w_ta+60, row_icon, 12
	COPY	w_tb, 0x60f6106c, 60
	COPY	w_tb+60, row_icon, 12
	COPY	w_ts, 0x60f610a8, 60
	COPY	w_ts+60, row_text, 12
	mov	w_ta,d0
	mov	d0,(572+4,a3)
	mov	d0,(624+4,a3)
	mov	w_tb,d0
	mov	d0,(572+8,a3)
	mov	d0,(624+8,a3)
	mov	w_ts,d0
	mov	d0,(572+36,a3)
	mov	d0,(624+36,a3)
	mov	6,d0
	mov	d0,(572+12,a3)
	mov	d0,(624+12,a3)
	mov	d0,(572+40,a3)
	mov	d0,(624+40,a3)

	/* the AF icon's image lists (SCP cell; live view) with a sixth entry, and our panel's descriptor */
	COPY	premf_scpl, 0x60ec0b7c, 80
	COPY	premf_scpl+80, ent_scp, 16
	COPY	premf_lvl, 0x60f02608, 80
	COPY	premf_lvl+80, ent_lv, 16
	COPY	premf_desc, 0x60df33c0, 44
	mov	0x60f0,d0
	movhu	d0,(premf_desc)

	/* AF Mode menu (setting group 15: 290, 291, 537, 540): copy 20B rec + 4x36B table + 60B+12B list */
	COPY	w_afm_rec, 0x60f94454, 20
	PUT	w_afm_tbl, w_afm_rec+4
	COPY	w_afm_tbl, 0x60f92990, 144
	COPY	w_afm_list, 0x60f903b0, 60
	COPY	w_afm_list+60, afm_pmf, 12
	PUT	w_afm_list, w_afm_tbl+12
	PUT	6, w_afm_tbl+16
	PUT	w_afm_list, w_afm_tbl+28
	PUT	6, w_afm_tbl+32
	PUT	w_afm_list, w_afm_tbl+72+12
	PUT	6, w_afm_tbl+72+16
	PUT	w_afm_list, w_afm_tbl+72+28
	PUT	6, w_afm_tbl+72+32

	/* Custom Features menu_block (4096 B at EXT2_FLASH): read, check "MENU" + CRC-32, publish to BSS_MENU_BASE */
	mov	EXT2_SIZE,d0
	call	SCHEAP_PHYALLOC,[],4
	mov	a0,d0
	cmp	0,d0
	beq	9f
	mov	a0,a2				/* a2 = M_uncached */
	mov	EXT2_FLASH,a1
	mov	EXT2_SIZE,d0
	mov	BML_NORMAL_READ,d1
	mov	(4,sp),a3
	calls	(a3)
	exthu	d0
	cmp	0,d0
	bne	8f
	mov	(a2),d0
	cmp	MENU_MAGIC,d0
	bne	8f
	mov	-1,d0				/* CRC-32 over all EXT2_SIZE bytes == MENU_CRC */
	mov	a2,a0
	mov	EXT2_SIZE,d1
	mov	CRC_POLY,d3
5:	movbu	(a0),d2
	inc	a0
	xor	d2,d0
	mov	8,d2
6:	lsr	1,d0
	bcc	7f
	xor	d3,d0
7:	add	-1,d2
	bne	6b
	add	-1,d1
	bne	5b
	not	d0
	cmp	MENU_CRC,d0
	bne	8f
	mov	a2,a0
	sub	DELTA_UC,a0
	mov	a0,(BSS_MENU_BASE)
	mov	a0,a1
	add	4,a1
	calls	(a1)
	bra	9f
8:	mov	a2,a0
	call	SCHEAP_PHYFREE,[],4
9:
	clr	d0
	ret	[d2,d3,a2,a3],24

/* ext_attach: on every GUI event, in the GUI task, before the event is handled: the three pointers the camera keeps in RAM to
   tables of which we have a longer copy. Checked each time, so a rebuild by the camera is followed. Uses d0, d1, a0, a1 */
	.global	ext_attach
ext_attach:
	mov	(0x615e9970),a0			/* the GUI state machine: +4 the parent table */
	cmp	0,a0
	beq	1f
	mov	(4,a0),d0
	cmp	0,d0
	beq	1f
	mov	w_mach,d1
	cmp	d1,d0
	beq	1f
	mov	d1,(4,a0)
	.macro	NODE node, id, stock, ours	/* a group's node {descriptor, next} in the settings hash */
	mov	(\node),a0
	cmp	0,a0
	bne	3f
	mov	(0x618655ac+4*(\id & 127)),a0
2:	cmp	0,a0
	beq	4f
	mov	(a0),a1
	cmp	0,a1
	beq	5f
	movhu	(a1),d0
	cmp	\id,d0
	beq	3f
5:	mov	(4,a0),a0
	bra	2b
3:	mov	(a0),d0
	cmp	0,d0
	beq	4f
	mov	\ours,d1
	cmp	d1,d0
	beq	4f
	mov	a0,(\node)
	mov	d1,(a0)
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
	mov	(big_ptr),a0			/* w_bar is its start */
	retf	[d2,d3,a2],12
1:	mov	0,a0				/* the 5 bytes the jmp replaced */
	clr	d1
	clr	d3
	jmp	BAR_BACK

/* 0x60cddb23 (5 bytes: mov (8,sp),a0; mov d1,(a0); mov d1,(16,sp); d3 = group id): group 15 = AF Mode */
ext_afmenu:
	cmp	15,d3
	bne	1f
	mov	w_afm_rec,d1
1:	mov	(8,sp),a0
	mov	d1,(a0)
	mov	d1,(16,sp)
	jmp	AFM_BACK

	.balign	4
ss_desc:
	.byte	5, 0
	.hword	38, 24, 38
	.long	w_ss_idx, w_ss_hnd, w_ss_codes, ss_enter, ss_exit
	.long	0, 0
ss_enter:
	.long	0x60ccd78b, 0x60ccd05a, 0x60ccd40c, 0x60ccd60c, premf_enter
ss_exit:
	.long	0x60ccd9cf, 0x60ccd456, 0, 0x60ccd6c0, premf_exit
ss_hnd_ours:
	.long	premf_menu, premf_goto, premf_dial, premf_ok	/* 20 .. 23 */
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
afm_pmf:
	.long	9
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
	.global	premf_scpl, premf_lvl, premf_desc
work:
w_hud:		.space	160			/* hud_dof's state + Preset MF's fields (premf_screen.s) */
big_ptr:	.space	4				/* the second block, cached: w_bar, then w_p4_idx */
w_node:		.space	4
w_node2:	.space	4
w_mach:		.space	76
w_ss:		.space	32
w_ss_hnd:	.space	96
w_ss_codes:	.space	304
w_ss_idx:	.space	192
w_p4:		.space	32
w_p4_hnd:	.space	476
w_afdesc:	.space	20
w_afdesc2:	.space	20
w_afrec:	.space	384
w_ta:		.space	72
w_tb:		.space	72
w_ts:		.space	72
premf_scpl:	.space	96
premf_lvl:	.space	96
premf_desc:	.space	44
w_afm_rec:	.space	20
w_afm_tbl:	.space	144
w_afm_list:	.space	72
work_end:
	.equ	work_words, (work_end - work) / 4

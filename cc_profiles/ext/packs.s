/* SPDX-License-Identifier: Apache-2.0
 * packs.s — extra look packs on Color Creator's rear dial (Vivid; notes/56): -3..-1 and +1..+3 may each have a pack of their own, an
 * ordinary LOOKS.BIN of the Control Panel under another name. 0 stays LOOKS.BIN, -4 the built-in B&W stocks. A position without a valid
 * file, and all of them while the option is off, are as without this file: the looks of LOOKS.BIN.
 *
 * pk_look takes over the entry of find_look (cc_stub.s), through which every stage of a photo, live view, EXIF and the names on
 * screen find their record. All pass the Vivid of their own request, so a photo still in work keeps the pack it was taken with.
 *
 * It may run on the other processor: its table is in .text, on cache lines of its own, and only ever used through the uncached alias
 * (.work is first written through the cache, whose lines could be written back over it).
 *
 * The files are read once per power-on, in the half-press task, right after LOOKS.BIN; never written.
 */
	.am33_2
	.equ	PACK,		0xa1c18afc		/* LOOKS.BIN in memory (uncached), 0 = none */
	.equ	POOL_USED,	0xa1c29170		/* image buffers in use, a bit each (grain.s) */
	.equ	TN_KEY,		3084			/* in PACK: the slot and Vivid live view's tone curve was made for */
	.equ	UC,		0x40000000
	.equ	NPK,		6
	.equ	PK_MAX,		2624			/* 64 + 80 * 32: the largest file, and a whole number of cache lines */
	.equ	PK_MAGIC,	0x42375045		/* "EP7B" */
	.equ	P_SLOT,		59633			/* the live Color Creator settings, as osd_name_hook reads them */
	.equ	P_VIVID,	59657
	.equ	ID_ICON_CC,	2323			/* "@A07D@Color Creator"; the other one is 1270 */

	.text
	.balign	64
	.global	pk_tab
pk_tab:	.space	32				/* by Vivid & 7: a pack's address (uncached), 0 = LOOKS.BIN / the B&W stocks */
	.balign	64

/* find_look(d0 = slot, d1 = Vivid) -> a1 = its record or 0, a0 = its pack, d0 = slot - 1. Leaf, call [],4; d0, d1, a0, a1 only */
	.global	pk_look
pk_look:
	mov	d1,a1
	and	7,d1
	asl2	d1
	mov	pk_tab + UC,a0
	mov	(d1,a0),a0
	mov	a1,d1
	cmp	0,a0
	beq	8f
	extbu	d0
	cmp	0,d0				/* slot 0: stock Color Creator */
	beq	9f
	add	-1,d0
	movhu	(24,a0),d1			/* how many looks it has */
	cmp	d1,d0
	bcc	9f
	mov	d0,d1
	asl	6,d1
	mov	a0,a1
	add	64,a1
	add	d1,a1
	ret	[],4
8:	mov	(PACK),a0			/* what the hook replaced */
	jmp	FIND_BACK
9:	mov	0,a1
	ret	[],4

/* a0 = the extra pack at Vivid d0, 0 = none there. Uses d0 */
	.global	pk_of
pk_of:	and	7,d0
	asl2	d0
	mov	pk_tab + UC,a0
	mov	(d0,a0),a0
	retf	[],0

/* GetString (entered by call [d2],8; d0 = d2 = the id) for 1270 and 2323, the look's name: osd_name_hook writes it behind the pack it
   gets from find_look, which with a pack of ours would be the next pack. So these are made here; all else goes on to it */
	.global	pk_str
pk_str:
	movm	[d3,a2,a3],(sp)
	add	-20,sp				/* (0) return slot (4) d0 (8) d1 (12) a1 (16) mdr */
	mov	d0,(4,sp)
	mov	d1,(8,sp)
	mov	a1,(12,sp)
	mov	mdr,d0
	mov	d0,(16,sp)
	mov	P_VIVID,d0
	clr	d1
	mov	0,a0
	call	PROP_READ,[d2,d3],12
	mov	d0,d3
	and	7,d0
	asl2	d0
	mov	pk_tab + UC,a0
	mov	(d0,a0),d0
	cmp	0,d0
	beq	.Lps_next
	mov	P_SLOT,d0
	clr	d1
	mov	0,a0
	call	PROP_READ,[d2,d3],12
	mov	d3,d1
	call	pk_look,[],4
	cmp	0,a1
	beq	.Lps_next
	add	48,a1				/* its name: 12 characters, blanks behind */
	mov	a1,a2
	mov	12,d3
1:	mov	d3,d0				/* d3 = its length */
	add	-1,d0
	mov	a2,a0
	add	d0,a0
	movbu	(a0),d0
	cmp	0x20,d0
	bhi	2f
	add	-1,d3
	bne	1b
	bra	.Lps_next
2:	mov	pk_name,a0
	mov	pk_icon,a1
	mov	6,d1
	mov	ID_ICON_CC,d0
	cmp	d0,d2
	bne	4f
	mov	pk_name2,a0
3:	movbu	(a1),d0
	movhu	d0,(a0)
	inc	a1
	add	2,a0
	add	-1,d1
	bne	3b
4:	movbu	(a2),d0
	cmp	0x20,d0				/* as t2_name_len: printable ASCII only */
	bcs	5f
	cmp	0x7e,d0
	bhi	5f
	movhu	d0,(a0)
	inc	a2
	add	2,a0
	add	-1,d3
	bne	4b
5:	clr	d0
	movhu	d0,(a0)
	mov	pk_name,a0
	mov	ID_ICON_CC,d0
	cmp	d0,d2
	bne	6f
	mov	pk_name2,a0
6:	mov	(16,sp),d0
	mov	d0,mdr
	mov	(12,sp),a1
	mov	(8,sp),d1
	add	20,sp
	movm	(sp),[d3,a2,a3]
	ret	[d2],8
.Lps_next:
	mov	(16,sp),d0
	mov	d0,mdr
	mov	(12,sp),a1
	mov	(8,sp),d1
	mov	(4,sp),d0
	add	20,sp
	movm	(sp),[d3,a2,a3]
	jmp	OSD_NEXT
pk_icon: .ascii	"@A07D@"

/* pk_sync(d0 = the option, 0 / 1), on each half-press, in the task that reads LOOKS.BIN: the packs on or off. Only while no photo is in
   work, or one photo could get two packs; else at the next half-press */
	.balign	2
	.global	pk_sync
pk_sync:
	movm	[d2,d3,a2,a3],(sp)
	add	-4,sp
	mov	d0,d2
	mov	(pk_on),d1
	cmp	d1,d0
	beq	9f
	mov	(PACK),d0			/* no LOOKS.BIN (yet) */
	cmp	0,d0
	beq	9f
	mov	(POOL_USED),d0
	cmp	0,d0
	bne	9f
	mov	(pk_tried),d0
	cmp	0,d0
	bne	1f
	mov	1,d0
	mov	d0,(pk_tried)
	call	pk_load,[],0
1:	mov	d2,(pk_on)
	clr	d0
	mov	d0,(pk_num)
	mov	pk_at,a0
	mov	pk_pos,a1
	mov	NPK,d3
2:	movbu	(a1),d0				/* the position's place in the table */
	inc	a1
	asl2	d0
	mov	pk_tab + UC,a2
	add	d0,a2
	mov	(a0),d1
	inc4	a0
	cmp	0,d2
	bne	3f
	clr	d1
3:	mov	d1,(a2)
	cmp	0,d1
	beq	4f
	mov	(pk_num),d0
	inc	d0
	mov	d0,(pk_num)
4:
	add	-1,d3
	bne	2b
	mov	(PACK),a0			/* live view's tone curve may be of this slot and Vivid, from the other pack */
	mov	-1,d0
	mov	d0,(TN_KEY,a0)
9:	ret	[d2,d3,a2,a3],20

/* the files into one heap slot, one after the other; pk_at = the address of each good one */
pk_load:
	movm	[d2,d3,a2,a3],(sp)
	add	-12,sp				/* (0) return slot (4) one was good (8) the next name */
	clr	d0
	mov	d0,(4,sp)
	mov	pk_names,d0
	mov	d0,(8,sp)
	mov	NPK * PK_MAX,d0
	call	SCHEAP_PHYALLOC,[],4
	cmp	0,a0
	beq	9f
	mov	a0,a2				/* a2 = where the next goes */
	mov	a0,d3				/* d3 = the slot */
	mov	pk_at,a3
	clr	d2
1:	mov	(8,sp),d0
	mov	d0,a0
	add	PK_NAME_LEN,d0
	mov	d0,(8,sp)
	call	pk_read,[],0
	cmp	0,d0
	beq	2f
	mov	a2,(a3)
	mov	1,d0
	mov	d0,(4,sp)
	clr	d0
	mov	d0,(pk_err)
2:	mov	(pk_err),d0			/* for the menu */
	mov	pk_why,a0
	add	d2,a0
	movbu	d0,(a0)
	inc4	a3
	add	PK_MAX,a2
	inc	d2
	cmp	NPK,d2
	bne	1b
	mov	(4,sp),d0
	cmp	0,d0
	bne	9f
	mov	d3,a0				/* none: the memory back */
	call	SCHEAP_PHYFREE,[],4
9:	ret	[d2,d3,a2,a3],28

/* pk_read(a0 = path, a2 = to, uncached) -> d0 = 1 if it is there and valid: the checks of LOOKS.BIN's loader (cc_stub.s) */
pk_read:
	movm	[d2,d3,a2,a3],(sp)
	add	-24,sp				/* (0) return slot (8) size, high (12) size (16) path */
	mov	a0,(16,sp)
	mov	1,d0				/* until its size is known: no such file */
	mov	d0,(pk_err)
	mov	sp,a1
	mov	a1,d0
	add	8,a1
	add	12,d0
	call	FILEIF_FSIZE,[d2,d3,a2,a3],0x2c
	cmp	0,d0
	bne	.Lpr_no
	mov	2,d0				/* there: from here on, not valid */
	mov	d0,(pk_err)
	mov	(8,sp),d0
	cmp	0,d0
	bne	.Lpr_no
	mov	(12,sp),d2			/* d2 = its size */
	cmp	128,d2
	bcs	.Lpr_no
	cmp	PK_MAX,d2
	bhi	.Lpr_no
	mov	(16,sp),a0
	mov	pk_mode,a1
	call	FILEIF_FOPEN,[],4
	cmp	0,a0
	beq	.Lpr_no
	mov	a0,a3
	mov	a2,a0
	mov	1,d0
	mov	d2,d1
	mov	a3,a1
	call	FILEIF_FREAD,[d2,d3,a2,a3],0x18
	mov	d0,d3
	mov	a3,a0
	call	FILEIF_FCLOSE,[d2,a2,a3],0x10
	cmp	d2,d3
	bne	.Lpr_no

	mov	(a2),d0
	cmp	PK_MAGIC,d0
	bne	.Lpr_no
	movhu	(6,a2),d0			/* header and record length */
	cmp	64,d0
	bne	.Lpr_no
	movhu	(26,a2),d0
	cmp	64,d0
	bne	.Lpr_no
	movhu	(24,a2),d3			/* d3 = looks, 1..32 */
	mov	d3,d0
	add	-1,d0
	cmp	32,d0
	bcc	.Lpr_no
	mov	d3,d0
	asl	6,d0
	mov	(12,a2),d1
	cmp	d0,d1
	bne	.Lpr_no
	add	64,d0
	mov	d0,a3				/* a3 = the length without the extension */
	mov	d0,d1
	movhu	(4,a2),d0			/* version */
	cmp	3,d0
	beq	1f
	cmp	4,d0
	bne	.Lpr_no
	movhu	(36,a2),d0
	cmp	16,d0
	bne	.Lpr_no
	mov	d3,d0
	asl	4,d0
	add	d0,d1
1:	cmp	d2,d1
	bne	.Lpr_no

	mov	-1,d0
	mov	a2,a0
	mov	16,d1
	call	pk_crc,[],0
	mov	a2,a0
	add	20,a0
	mov	a3,d1
	add	-20,d1
	call	pk_crc,[],0
	not	d0
	mov	(16,a2),d1
	cmp	d1,d0
	bne	.Lpr_no
	movhu	(4,a2),d0
	cmp	4,d0
	bne	.Lpr_yes
	mov	-1,d0
	mov	a2,a0
	add	a3,a0
	mov	d3,d1
	asl	4,d1
	call	pk_crc,[],0
	not	d0
	mov	(32,a2),d1
	cmp	d1,d0
	bne	.Lpr_no
.Lpr_yes:
	mov	1,d0
	ret	[d2,d3,a2,a3],40
.Lpr_no:
	clr	d0
	ret	[d2,d3,a2,a3],40

/* d0 = CRC-32 of d1 (> 0) more bytes at a0 */
pk_crc:
	movm	[d2,d3],(sp)
	add	-4,sp
1:	movbu	(a0),d2
	inc	a0
	xor	d2,d0
	mov	8,d3
2:	lsr	1,d0
	bcc	3f
	xor	0xedb88320,d0
3:	add	-1,d3
	bne	2b
	add	-1,d1
	bne	1b
	ret	[d2,d3],12

pk_mode: .asciz	"r"
pk_pos:	.byte	7, 6, 5, 1, 2, 3		/* Vivid & 7 of the files below */
	.equ	PK_NAME_LEN,	24
	.macro	PNAME s
	.asciz	"C:\\E118MOD\\LOOKS_\s\().BIN"
	.endm
pk_names:
	PNAME	M1
	PNAME	M2
	PNAME	M3
	PNAME	P1
	PNAME	P2
	PNAME	P3
	.if	(. - pk_names) - NPK * PK_NAME_LEN
	.error	"PK_NAME_LEN"
	.endif

	.section .work, "aw", @nobits
	.balign	4
	.global	pk_on, pk_num, pk_tried, pk_at, pk_why
pk_on:	.space	4
pk_num:	.space	4				/* how many are on */
pk_tried: .space 4
pk_at:	.space	4 * NPK
pk_err:	.space	4
pk_why:	.space	8				/* a byte per file: 0 read, 1 no such file, 2 not valid */
pk_name: .space	64
pk_name2: .space 64
	.text

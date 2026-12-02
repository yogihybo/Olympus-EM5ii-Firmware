/* SPDX-License-Identifier: Apache-2.0
 * cc_stub.s — E-M5 II (0x1180, fw 4.1) Color Creator multi-profile COLOR port
 *             (static hooks + data-only SD profile pack C:\E118MOD\PROFILES.BIN)
 *
 * Architecture (notes/18):
 *   - ZERO runtime writes into loaded code RAM. All three hooks are static in
 *     flash; the only runtime writes go to two zero-ref uncached .bss slots
 *     (BSS_LATCH = 0xa1c18afb, BSS_PACK_PTR = 0xa1c18afc) and an uncached
 *     scheap_phyalloc(2048) data buffer.
 *   - ZERO I-cache invalidation or multi-core code coherency hazards.
 *   - Fail-safe by construction: missing card, missing file, bad magic/version/
 *     count/size/CRC, or OOM leaves BSS_PACK_PTR == 0 -> 100% stock behavior.
 *   - Individual Color Creator dial slots (0..29) can be active (PEN-F 12-sector
 *     COLOR look on a clean Natural base) or inactive (stock Color Creator).
 *
 * Three static hooks patched by build_and_patch.py:
 *   1. 0x606cd4a8 (HLS_EVENT Wait_Event call) -> jmp hls_hook + 2*nop
 *   2. 0x6062cbe0 (Color Creator chroma jump-table slot) -> cc_chroma_hook
 *   3. 0x604df2b6 (12-sector selector hook) -> jmp cc_selector_hook + 4*nop
 *
 * PROFILES.BIN layout (LE, max 2048 B):
 *   +0  magic[4]   "CCPK" (0x4b504343)
 *   +4  crc32      u32  zlib CRC-32 of bytes [8 .. size)
 *   +8  version    u8   = 1
 *   +9  reserved   u8   = 0
 *   +10 n_prof     u16  1..30 (indexed by ucColorCreatorHue = 0..29)
 *   +12 total_size u32  == 16 + 16 * n_prof
 *   +16 records[n_prof], 16 B each:
 *         +0  sat[12]  12 signed bytes (-5..+5) in PEN-F wheel order
 *         +12 flags    u8  bit0 = active (0 -> stock Color Creator)
 *         +13 rsv[3]   0
 */

	.equ	EVENT_HALFPRESS, 0x02000100
	.equ	MODE_CC,         9           /* IMGPRO_PICTURE_MODE Color Creator */
	.equ	REQ_CC_HUE,      0x432       /* ucColorCreatorHue (1074)          */
	.equ	PACK_MAGIC,      0x4b504343  /* "CCPK" LE                         */
	.equ	PACK_VER,        1
	.equ	PACK_HDR,        16
	.equ	PACK_MAX_PROF,   30
	.equ	PACK_MIN_SZ,     32          /* 16 header + >=1 record (16 B)     */
	.equ	PACK_BUF_SZ,     2048        /* scheap_phyalloc middle tier       */
	.equ	CRC_POLY,        0xedb88320

	.text
	.balign	4
	.global	hls_hook, cc_chroma_hook, cc_selector_hook
	.global	builder, gain_ptrs, gain_data, blob_end

/* ==========================================================================
 * 1. hls_hook — entered via jmp from 0x606cd4a8 inside sub_606cd49b.
 *    Replays appevent::Wait_Event, runs loader once on first half-press,
 *    preserves d0 (event) and all callee-saved regs (d2,d3,a2,a3) across it.
 *    Note MN103 ABI: `call` writes return PC to *(sp), so we allocate 8 B
 *    and spill d0 at (4,sp), keeping (0,sp) free for `call loader`.
 * ========================================================================== */
hls_hook:
	call	WAIT_EVENT,[d2,d3,a2,a3],0x54

	movbu	(BSS_LATCH),d1
	cmp	0,d1
	bne	.Lhls_resume

	cmp	EVENT_HALFPRESS,d0
	bne	.Lhls_resume

	mov	1,d1
	movbu	d1,(BSS_LATCH)

	add	-8,sp
	mov	d0,(4,sp)                    /* keep (0,sp) free for call ret PC */
	call	loader,[d2,d3,a2,a3],0x20
	mov	(4,sp),d0
	add	8,sp

.Lhls_resume:
	jmp	HLS_RESUME

/* ==========================================================================
 * loader — read C:\E118MOD\PROFILES.BIN into uncached scheap_phyalloc(2048),
 *          validate header + CRC-32, publish pointer atomically to BSS_PACK_PTR.
 *
 * Frame = 0x20 (32 B):
 *   (28,sp) saved d2   (24,sp) saved d3   (20,sp) saved a2   (16,sp) saved a3
 *   (12,sp) size_lo    (8,sp)  size_hi    (4,sp)  B_spill    (0,sp)  out ret PC
 * ========================================================================== */
loader:
	/* 1) Query file size before allocating:
	 *    fileif_filesize_get(a0=path, a1=&size_hi, d0=&size_lo) -> d0=0 OK */
	mov	pack_path,a0
	mov	sp,a1
	add	8,a1                         /* a1 = &size_hi at (8,sp) */
	mov	sp,a2
	mov	a2,d0
	add	12,d0                        /* d0 = &size_lo at (12,sp) */
	call	FILEIF_FSIZE,[d2,d3,a2,a3],0x2c
	cmp	0,d0
	bne	.Lret                        /* missing file or card not ready */

	mov	(8,sp),d0                    /* size_hi must be 0 */
	cmp	0,d0
	bne	.Lret
	mov	(12,sp),d2                   /* d2 = size_lo */
	cmp	PACK_MIN_SZ,d2
	bcs	.Lret                        /* size < 32 */
	cmp	PACK_BUF_SZ,d2
	bhi	.Lret                        /* size > 2048 */

	/* 2) Allocate uncached 2 KiB buffer (coherent across CPU0/1/2) */
	mov	PACK_BUF_SZ,d0
	call	SCHEAP_PHYALLOC,[],4         /* a0 = uncached B (0xa15d....) */
	cmp	0,a0
	beq	.Lret
	mov	a0,(4,sp)                    /* spill B across fopen (preserves nothing) */

	/* 3) Open C:\E118MOD\PROFILES.BIN mode "r"; handle returns in a0 */
	mov	pack_path,a0
	mov	mode_r,a1
	call	FILEIF_FOPEN,[],4            /* a0 = FILE* (0 on fail) */
	mov	a0,a3                        /* a3 = handle */
	mov	(4,sp),a2                    /* reload B */
	mov	(12,sp),d2                   /* reload size */
	cmp	0,a3
	beq	.LfreeB

	/* 4) Read exact size bytes: fread(a0=buf, d0=1, d1=size, a1=fp) -> d0=items */
	mov	a2,a0
	mov	1,d0
	mov	d2,d1
	mov	a3,a1
	call	FILEIF_FREAD,[d2,d3,a2,a3],0x18
	cmp	d2,d0
	bne	.Lclose

	/* 5) Close file */
	mov	a3,a0
	call	FILEIF_FCLOSE,[d2,a2,a3],0x10

	/* 6) Validate header (B is 4-byte aligned, uncached) */
	mov	(a2),d0                      /* +0 magic == "CCPK" */
	cmp	PACK_MAGIC,d0
	bne	.LfreeB
	movbu	(8,a2),d0                    /* +8 version == 1 */
	cmp	PACK_VER,d0
	bne	.LfreeB
	movhu	(10,a2),d0                   /* +10 n_prof in [1..30] */
	cmp	1,d0
	bcs	.LfreeB
	cmp	PACK_MAX_PROF,d0
	bhi	.LfreeB
	asl	4,d0                         /* n_prof * 16 */
	add	PACK_HDR,d0                  /* + 16 header */
	cmp	d2,d0                        /* == filesize */
	bne	.LfreeB
	mov	(12,a2),d0                   /* +12 total_size == filesize */
	cmp	d2,d0
	bne	.LfreeB

	/* 7) Validate CRC-32 over [B+8 .. B+size) == *(B+4) */
	mov	a2,a0
	add	8,a0
	mov	d2,d1
	add	-8,d1
	call	crc32,[d2,d3,a2],0x0c        /* leaf: 3 regs = 12 B */
	mov	(4,a2),d1
	cmp	d1,d0
	bne	.LfreeB

	/* 8) Publish atomically: single aligned 32-bit store to uncached .bss */
	mov	a2,(BSS_PACK_PTR)
	ret	[d2,d3,a2,a3],0x20

.Lclose:
	mov	a3,a0
	call	FILEIF_FCLOSE,[d2,a2,a3],0x10
.LfreeB:
	mov	a2,a0
	call	SCHEAP_PHYFREE,[],4
.Lret:
	ret	[d2,d3,a2,a3],0x20

/* ==========================================================================
 * crc32 — reflected zlib CRC-32 (poly 0xedb88320). Leaf (no outgoing calls).
 *   In:  a0 = buf, d1 = len.   Out: d0 = crc.
 *   Frame: [d2,d3,a2],0x0c (saves d2, d3, a2; 12 bytes exact for a leaf).
 * ========================================================================== */
crc32:
	mov	0xffffffff,d0
	cmp	0,d1
	beq	.Cfin
.Cbyte:
	movbu	(a0),d2
	xor	d2,d0
	mov	8,d3
.Cbit:
	mov	d0,d2
	and	1,d2
	lsr	1,d0
	cmp	0,d2
	beq	.Cnp
	mov	CRC_POLY,d2
	xor	d2,d0
.Cnp:
	add	-1,d3
	cmp	0,d3
	bne	.Cbit
	add	1,a0
	add	-1,d1
	cmp	0,d1
	bne	.Cbyte
.Cfin:
	mov	0xffffffff,d2
	xor	d2,d0
	ret	[d2,d3,a2],0x0c

/* ==========================================================================
 * 2. cc_chroma_hook — target of jump-table entry 0x6062cbe0 (mode 9 in
 *    sub_604da4d2). Neutralizes Color Creator's global tint when the selected
 *    hue slot has an active PROFILES.BIN profile; otherwise runs stock.
 *    Contract: a3 = request (preserved); d2,d3,a2 untouched; d0,d1,a0,a1 free.
 * ========================================================================== */
	.balign	2
cc_chroma_hook:
	mov	(BSS_PACK_PTR),a1
	cmp	0,a1
	beq	.Lcc_stock
	movbu	(REQ_CC_HUE,a3),d0           /* ucColorCreatorHue (0..29) */
	movhu	(10,a1),d1                   /* n_prof */
	cmp	d1,d0
	bcc	.Lcc_stock                   /* hue >= n_prof -> stock */
	asl	4,d0
	add	PACK_HDR,a1
	add	d0,a1                        /* a1 = &records[hue] */
	movbu	(12,a1),d0                   /* flags */
	btst	1,d0
	beq	.Lcc_stock                   /* inactive -> stock Color Creator */
	jmp	CC_CHROMA_NEUTRAL            /* neutral identity curve (0x605fd9d9) */
.Lcc_stock:
	jmp	CC_CHROMA_STOCK              /* stock Color Creator global tint */

/* ==========================================================================
 * 3. cc_selector_hook — entered via jmp from 0x604df2b6 (12-sector selector).
 *    Contract: a2 = ctx, a3 = request, d2 = request+12 (KEEP!), d3 (DO NOT TOUCH).
 *    d0,d1,a0,a1 are free.
 *    On mode == 9 (Color Creator) with an active profile for ucColorCreatorHue,
 *    runs the statically-relocated PEN-F builder with &records[hue].sat[0].
 *    Otherwise replays the 2 displaced instructions and jumps to RESUME_STOCK.
 * ========================================================================== */
	.balign	2
cc_selector_hook:
	movbu	(8,a3),d1
	asl	24,d1
	movbu	(9,a3),d0
	asl	16,d0
	or	d0,d1
	movhu	(10,a3),d0
	or	d0,d1
	cmp	MODE_CC,d1
	bne	.Lsel_stock

	mov	(BSS_PACK_PTR),a1
	cmp	0,a1
	beq	.Lsel_stock
	movbu	(REQ_CC_HUE,a3),d0
	movhu	(10,a1),d1                   /* n_prof */
	cmp	d1,d0
	bcc	.Lsel_stock
	asl	4,d0
	add	PACK_HDR,a1
	add	d0,a1                        /* a1 = &records[hue].sat[0] */
	movbu	(12,a1),d0                   /* flags */
	btst	1,d0
	beq	.Lsel_stock

	/* Active profile: call PEN-F builder(a0=COLOR_TABLE, a1=sat, d0=0x0fff, d1=(12,a2)) */
	mov	(12,a2),d1
	movhu	(SAT_GAIN_HALFWORD),d0       /* 0x60621ae4 == COLOR_TABLE+3024 == 0x0fff */
	mov	COLOR_TABLE,a0
	call	builder,[d2,d3,a2,a3],96

	mov	(56,a2),d0
	btst	2,d0
	beq	.Lsel_clear_dirty
	jmp	EXIT_CACHE_TAG
.Lsel_clear_dirty:
	jmp	EXIT_CLEAR_DIRTY

.Lsel_stock:
	mov	(56,a2),d0
	btst	0x64202e,d0
	jmp	RESUME_STOCK

/* ==========================================================================
 * Read-only strings + reserved PEN-F builder/gain slots (filled & statically
 * relocated at build time by build_and_patch.py from the owner's PEN-F 3.1).
 * ========================================================================== */
	.balign	4
pack_path:
	.asciz	"C:\\E118MOD\\PROFILES.BIN"
	.balign	4
mode_r:
	.asciz	"r"

	.balign	4
builder:
	.space	504                          /* PEN-F [0x604f7272, 0x604f746a) */
	.balign	4
gain_ptrs:
	.space	48                           /* 12 pointers -> gain_data       */
	.balign	4
gain_data:
	.space	40                           /* PEN-F gain records             */
	.balign	4
blob_end:

/* SPDX-License-Identifier: Apache-2.0
 * cc_stub.s — E-M5 II (0x1180, fw 4.1) Caduceus-compatible LOOKS.BIN (v3 & v4)
 *             Color Creator port.
 *
 * Based on Caduceus for the Olympus PEN E-P7 by cakelesscoder
 * (https://github.com/cakelesscoder/caduceus-ep7).
 *
 * Reads unmodified Caduceus LOOKS.BIN (v3 or v4, exported directly from the
 * Caduceus Control Panel) from C:\E118MOD\LOOKS.BIN on first half-press:
 *   - Color Creator Slot 0  : 100% stock Color Creator (preserved)
 *   - Color Creator Slots 1..29 : Caduceus looks 0..28 (all 29 colour looks!)
 *   - Mono looks (class != 0) or out-of-range slots : stock Color Creator
 *
 * Seven static hooks (ZERO runtime writes to code RAM):
 *   1.  0x606cd4a8 (HLS_EVENT Wait_Event call) -> jmp hls_hook + 2*nop
 *   2.  0x6062cbe0 (Color Creator chroma jtab slot) -> cc_chroma_hook
 *   3.  0x604df2b6 (12-sector selector hook) -> jmp cc_selector_hook + 4*nop
 *   4a. 0x604e3a5d (WB A-B/G-M entry in sub_604e3a24) -> jmp cc_wb_shift_hook + nop
 *   4b. 0x604e3bd6 (CC WB tint branch in sub_604e3a24) -> jmp cc_wb_hook + 2*nop
 *   5.  0x604e0304 (3x3 colour matrix stage call) -> jmp cc_mtx_hook
 *   6.  0x604de05f (gamma_select call in gamma_stage) -> jmp cc_gamma_hook
 *   7.  0x604e036d (tone LUT builder call in stage list) -> jmp cc_tone_hook
 *
 * Caduceus LOOKS.BIN layout (LE, v3 = 64+64*n, v4 = 64+80*n, max 2624 B):
 *   Header (64 B):
 *     +0  magic[4]   "EP7B" (0x42375045)
 *     +4  version    u16   3 (v3) or 4 (v4 with 16-B curve/matrix ext)
 *     +6  hdr_len    u16   == 64
 *     +12 payload    u32   == 64 * n
 *     +16 crc32      u32   zlib CRC-32 of [0..16) || [20..64+64*n)
 *     +24 n          u16   1..32
 *     +26 rec_len    u16   == 64
 *     +32 ext_crc32  u32   (v4) zlib CRC-32 of [64+64*n .. 64+80*n)
 *     +36 ext_len    u16   (v4) == 16
 *   Record j (64 B at +64 + 64*j):
 *     +0..+11   hue[12]   s8 (-7..+7), UI wheel order (v0.36 #63: +1000 * u)
 *     +12..+23  light[12] s8 (-7..+7), UI wheel order
 *     +25       wb_flags  u8 (bit0=1, bit7=0 -> override A-B/G-M)
 *     +26..+27  wb_ab,gm  s8 (-7..+7)
 *     +31       flags     u8 (bit1 = FLAG_HL enabled)
 *     +32       tone_flag u8 (1 -> v0.24+ nibbles at +38..+43 if +44==1;
 *                             0 -> legacy s8 sat[12] at +33..+44)
 *     +45       class     u8 (0 = colour, 1 = mono)
 *   v4 Extension j (16 B at +64 + 64*n + 16*j):
 *     +0        curve     u8
 *     +1..+6    matrix[6] s8 (-64..+64): l01, l02, l10, l12, l20, l21 (1/128)
 */

	.equ	EVENT_HALFPRESS, 0x02000100
	.equ	MODE_CC,         9           /* IMGPRO_PICTURE_MODE Color Creator */
	.equ	REQ_CC_HUE,      0x432       /* ucColorCreatorHue (1074)          */
	.equ	LOOKS_MAGIC,     0x42375045  /* "EP7B" LE                         */
	.equ	LOOKS_HDR,       64
	.equ	LOOKS_REC,       64
	.equ	LOOKS_EXT,       16
	.equ	LOOKS_MAX_N,     32
	.equ	LOOKS_MIN_SZ,    128         /* 64 + 64*1                         */
	.equ	LOOKS_MAX_SZ,    2624        /* 64 + 80*32                        */
	.equ	LOOKS_BUF_SZ,    8192        /* scheap_phyalloc large tier (LOOKS + ST) */
	.equ	ST_STATE_OFF,    3072        /* P+3072: st_src, st_word, st_slot, hue   */
	.equ	ST_SLOT0_OFF,    3088        /* P+3088: 3x512 B RGB split-tone slot 0   */
	.equ	ST_SLOT_STRIDE,  1536        /* P+4624: 3x512 B RGB split-tone slot 1   */
	.equ	GAMMA_FLAT_LUT,  0x60607904  /* E-M5 II native Flat movie gamma curve   */
	.equ	TONE_DIRTY_MASK, 0x02e8063e  /* sub_604df9f9 dirty mask                 */
	.equ	TONE_LUT_PTR,    4656        /* O+4656: active 256x u16 luma LUT ptr    */
	.equ	TONE_LUT_BUF,    4660        /* O+4660: inline 512 B luma LUT buffer    */
	.equ	CRC_POLY,        0xedb88320
	.equ	OUT_HUE_OFF,     694         /* 676 (records) + 18 (rec hue)            */
	.equ	OUT_MTX_OFF,     88          /* O+0x58: 5 packed matrix words           */

	.text
	.balign	4
	.global	hls_hook, cc_chroma_hook, cc_selector_hook
	.global	cc_wb_shift_hook, cc_wb_hook, cc_mtx_hook
	.global	cc_gamma_hook, cc_tone_hook
	.global	cc_gamma_tier1, cc_tone_tier1, tier1_end
	.global	builder, gain_ptrs, gain_data, blob_end, penf_end

/* ==========================================================================
 * 1. hls_hook — entered via jmp from 0x606cd4a8 inside sub_606cd49b.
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
 * loader — read C:\E118MOD\LOOKS.BIN (Caduceus v3 or v4) into uncached
 *          scheap_phyalloc(4096), validate header + CRC-32(s), publish ptr.
 *
 * Frame = 0x20 (32 B):
 *   (28,sp) d2  (24,sp) d3  (20,sp) a2  (16,sp) a3
 *   (12,sp) size_lo  (8,sp) size_hi  (4,sp) B_spill  (0,sp) out ret PC
 * ========================================================================== */
loader:
	mov	looks_path,a0
	mov	sp,a1
	add	8,a1                         /* &size_hi */
	mov	sp,a2
	mov	a2,d0
	add	12,d0                        /* &size_lo */
	call	FILEIF_FSIZE,[d2,d3,a2,a3],0x2c
	cmp	0,d0
	bne	.Lret

	mov	(8,sp),d0                    /* size_hi == 0 */
	cmp	0,d0
	bne	.Lret
	mov	(12,sp),d2                   /* d2 = filesize */
	cmp	LOOKS_MIN_SZ,d2
	bcs	.Lret
	cmp	LOOKS_MAX_SZ,d2
	bhi	.Lret

	mov	LOOKS_BUF_SZ,d0
	call	SCHEAP_PHYALLOC,[],4         /* a0 = uncached B */
	cmp	0,a0
	beq	.Lret
	mov	a0,(4,sp)

	mov	looks_path,a0
	mov	mode_r,a1
	call	FILEIF_FOPEN,[],4
	mov	a0,a3                        /* a3 = fp */
	mov	(4,sp),a2                    /* a2 = B */
	mov	(12,sp),d2                   /* d2 = filesize */
	cmp	0,a3
	beq	.LfreeB

	mov	a2,a0
	mov	1,d0
	mov	d2,d1
	mov	a3,a1
	call	FILEIF_FREAD,[d2,d3,a2,a3],0x18
	cmp	d2,d0
	bne	.Lclose

	mov	a3,a0
	call	FILEIF_FCLOSE,[d2,a2,a3],0x10

	/* Validate Caduceus LOOKS.BIN header (v3 or v4) */
	mov	(a2),d0                      /* +0 magic == "EP7B" */
	cmp	LOOKS_MAGIC,d0
	bne	.LfreeB
	movhu	(6,a2),d0                    /* +6 hdr_len == 64 */
	cmp	LOOKS_HDR,d0
	bne	.LfreeB
	movhu	(26,a2),d0                   /* +26 rec_len == 64 */
	cmp	LOOKS_REC,d0
	bne	.LfreeB
	movhu	(24,a2),d3                   /* d3 = n (1..32) */
	mov	d3,d0
	add	-1,d0
	cmp	LOOKS_MAX_N,d0
	bcc	.LfreeB
	mov	d3,d0
	asl	6,d0                         /* d0 = 64 * n = payload_len */
	mov	(12,a2),d1                   /* +12 payload_len */
	cmp	d0,d1
	bne	.LfreeB
	add	LOOKS_HDR,d0                 /* d0 = v3len = 64 + 64 * n */
	mov	d0,a3                        /* a3 = v3len */

	movhu	(4,a2),d1                    /* +4 version: 3 or 4 */
	cmp	3,d1
	beq	.Lchk_v3_sz
	cmp	4,d1
	bne	.LfreeB
	movhu	(36,a2),d1                   /* v4 +36 ext_len == 16 */
	cmp	LOOKS_EXT,d1
	bne	.LfreeB
	mov	d3,d1
	asl	4,d1                         /* 16 * n */
	add	a3,d1                        /* 64 + 80 * n */
	cmp	d2,d1
	bne	.LfreeB
	bra	.Lchk_crc
.Lchk_v3_sz:
	cmp	d2,a3                        /* filesize == v3len */
	bne	.LfreeB

.Lchk_crc:
	/* v3 CRC-32 over [B+0..B+16) || [B+20..B+v3len) == *(u32*)(B+16) */
	mov	0xffffffff,d0
	mov	a2,a0
	mov	16,d1
	call	crc32_upd,[d2,d3,a2],0x0c
	mov	a2,a0
	add	20,a0
	mov	a3,d1
	add	-20,d1                       /* v3len - 20 */
	call	crc32_upd,[d2,d3,a2],0x0c
	mov	0xffffffff,d1
	xor	d1,d0
	mov	(16,a2),d1
	cmp	d1,d0
	bne	.LfreeB

	/* If v4, also verify ext CRC-32 over [B+v3len..B+v3len+16*n) == *(B+32) */
	movhu	(4,a2),d0
	cmp	4,d0
	bne	.Lpublish
	mov	0xffffffff,d0
	mov	a2,a0
	add	a3,a0                        /* B + v3len */
	mov	d3,d1
	asl	4,d1                         /* 16 * n */
	call	crc32_upd,[d2,d3,a2],0x0c
	mov	0xffffffff,d1
	xor	d1,d0
	mov	(32,a2),d1
	cmp	d1,d0
	bne	.LfreeB

.Lpublish:
	/* Initialize Tier 1 split-tone / tone cache header at B+3072..B+3087 */
	mov	a2,a0
	add	ST_STATE_OFF,a0
	clr	d0
	mov	d0,(a0)                      /* st_src = 0 */
	mov	d0,(4,a0)                    /* st_word = 0 */
	mov	d0,(8,a0)                    /* st_slot = 0 */
	mov	0xffffffff,d0
	mov	d0,(12,a0)                   /* last_tone_hue = -1 */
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
 * crc32_upd — streaming reflected CRC-32 (poly 0xedb88320). Leaf.
 *   In:  d0 = running crc, a0 = buf, d1 = len.   Out: d0 = updated crc.
 * ========================================================================== */
crc32_upd:
	cmp	0,d1
	beq	.Cdone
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
.Cdone:
	ret	[d2,d3,a2],0x0c

/* ==========================================================================
 * find_look — shared slot lookup (leaf: [],4).
 *   In:  d0 = ucColorCreatorHue (0..29)
 *   Out: a1 = &rec[idx] (0 if inactive/Slot 0/mono/out-of-range/no file)
 *        a0 = LOOKS.BIN header base (when a1 != 0)
 *        d0 = look index idx = hue - 1 (when a1 != 0)
 *   Preserves: d2, d3, a2, a3.
 * ========================================================================== */
	.balign	2
find_look:
	mov	(BSS_PACK_PTR),a0
	cmp	0,a0
	beq	.Lfl_none
	cmp	0,d0                         /* Slot 0 = stock Color Creator */
	beq	.Lfl_none
	add	-1,d0                        /* idx = hue - 1 (0..28) */
	movhu	(24,a0),d1                   /* n (1..32) */
	cmp	d1,d0
	bcc	.Lfl_none                    /* idx >= n -> stock */
	mov	d0,d1
	asl	6,d1                         /* idx * 64 */
	mov	a0,a1
	add	LOOKS_HDR,a1
	add	d1,a1                        /* a1 = &rec[idx] */
	movbu	(45,a1),d1                   /* class: 0 = colour, 1 = mono */
	cmp	0,d1
	bne	.Lfl_none                    /* mono look -> stock */
	ret	[],4
.Lfl_none:
	mov	0,a1
	ret	[],4

/* ==========================================================================
 * 2. cc_chroma_hook — jump-table slot 0x6062cbe0 (mode 9 in sub_604da4d2).
 *    Neutralizes Color Creator's Vividness/chroma curve on active looks.
 * ========================================================================== */
	.balign	2
cc_chroma_hook:
	movbu	(REQ_CC_HUE,a3),d0
	add	-4,sp
	call	find_look,[],4
	add	4,sp
	cmp	0,a1
	beq	.Lcc_stock
	jmp	CC_CHROMA_NEUTRAL
.Lcc_stock:
	jmp	CC_CHROMA_STOCK

/* ==========================================================================
 * 3. cc_selector_hook — entered via jmp from 0x604df2b6 (12-sector selector).
 *    Unpacks Caduceus sat[12] -> calls PEN-F builder -> applies Caduceus v0.36
 *    12-sector Hue (+1000*u, rec+18) and Lightness (L_LUT, rec+22).
 *    Contract: a2=ctx, a3=req, d2=req+12 (KEEP), d3 (KEEP).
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

	movbu	(REQ_CC_HUE,a3),d0
	add	-32,sp                       /* (0)ret (4..15)sat[12] (16)rec (20)d2 (24)d3 (28)a3 */
	call	find_look,[],4
	cmp	0,a1
	beq	.Lsel_unstack_stock

	mov	a1,(16,sp)                   /* save rec ptr */
	mov	d2,(20,sp)
	mov	d3,(24,sp)
	mov	a3,(28,sp)

	/* Unpack sat[12] into (4,sp)..(15,sp) */
	mov	sp,a3
	add	4,a3                         /* dst = &sat[0] */
	clr	d2                           /* k = 0..11 */
	movbu	(32,a1),d0                   /* tone_flag */
	cmp	0,d0
	beq	.Lsat_legacy
	movbu	(44,a1),d0                   /* v0.24+ sat_flag */
	cmp	1,d0
	bne	.Lsat_zero

	/* v0.24+ nibble-packed sat[12] at rec[38..43] */
.Lsat_nib:
	mov	d2,d0
	lsr	1,d0
	add	38,d0
	movbu	(d0,a1),d1
	btst	1,d2
	beq	.Lsat_lo
	lsr	4,d1
.Lsat_lo:
	asl	28,d1
	asr	28,d1                        /* sign-extend 4-bit nibble */
	mov	d1,d0
	add	5,d0
	cmp	11,d0
	bcs	.Lsat_nib_ok
	clr	d1
.Lsat_nib_ok:
	movbu	d1,(d2,a3)
	inc	d2
	cmp	12,d2
	bne	.Lsat_nib
	bra	.Lsat_ready

.Lsat_legacy:
	/* Legacy v3 s8 sat[12] at rec[33..44] */
	mov	d2,d0
	add	33,d0
	movbu	(d0,a1),d1
	extb	d1
	mov	d1,d0
	add	5,d0
	cmp	11,d0
	bcs	.Lsat_leg_ok
	clr	d1
.Lsat_leg_ok:
	movbu	d1,(d2,a3)
	inc	d2
	cmp	12,d2
	bne	.Lsat_legacy
	bra	.Lsat_ready

.Lsat_zero:
	clr	d1
.Lsat_zloop:
	movbu	d1,(d2,a3)
	inc	d2
	cmp	12,d2
	bne	.Lsat_zloop

.Lsat_ready:
	/* Call statically-relocated PEN-F builder(a0=COLOR_TABLE, a1=&sat[0], d0=0x0fff, d1=O) */
	mov	a3,a1
	mov	(12,a2),d1
	movhu	(SAT_GAIN_HALFWORD),d0
	mov	COLOR_TABLE,a0
	call	builder,[d2,d3,a2,a3],96

	/* Apply Caduceus v0.36 12-sector Hue (+18) & Lightness (+22) when FLAG_HL (bit1) set */
	mov	(16,sp),a0                   /* a0 = rec */
	movbu	(31,a0),d0
	btst	2,d0
	beq	.Lsel_done_hl

	/* Validate all 24 bytes hue[12], light[12] in -7..+7 */
	clr	d2
.Lhl_val:
	movbu	(d2,a0),d0
	extb	d0
	add	7,d0
	cmp	15,d0
	bcc	.Lsel_done_hl
	inc	d2
	cmp	24,d2
	bne	.Lhl_val

	/* Overwrite rec+18 (Hue) & rec+22 (Lightness) in physical record order */
	mov	(12,a2),a3                   /* output block O */
	add	OUT_HUE_OFF,a3               /* O + 676 + 18 */
	clr	d2                           /* r = 0..11 */
.Lhl_rec:
	mov	perm_tbl,a1
	movbu	(d2,a1),d1                   /* w = perm[r] */
	movbu	(d1,a0),d0                   /* hue[w] */
	extb	d0
	add	7,d0
	add	d0,d0
	mov	hue_lut,a1
	movhu	(d0,a1),d3
	movhu	d3,(a3)                      /* rec+18 = native hue */
	add	12,d1
	movbu	(d1,a0),d0                   /* light[w] */
	extb	d0
	add	7,d0
	add	d0,d0
	mov	light_lut,a1
	movhu	(d0,a1),d3
	movhu	d3,(4,a3)                    /* rec+22 = native lightness */
	add	24,a3
	inc	d2
	cmp	12,d2
	bne	.Lhl_rec

.Lsel_done_hl:
	mov	(20,sp),d2
	mov	(24,sp),d3
	mov	(28,sp),a3
	add	32,sp

	mov	(56,a2),d0
	btst	2,d0
	beq	.Lsel_clear_dirty
	jmp	EXIT_CACHE_TAG
.Lsel_clear_dirty:
	jmp	EXIT_CLEAR_DIRTY

.Lsel_unstack_stock:
	add	32,sp
.Lsel_stock:
	mov	(56,a2),d0
	btst	0x64202e,d0
	jmp	RESUME_STOCK

/* ==========================================================================
 * 4a. cc_wb_shift_hook — jmp from 0x604e3a5d inside sub_604e3a24.
 *     Applies look's wb_ab/wb_gm (-7..+7) when wb_flags & 0x81 == 1, feeding
 *     straight into the camera's own stock A-B/G-M calculator (0x604e3a63).
 * ========================================================================== */
	.balign	2
cc_wb_shift_hook:
	cmp	MODE_CC,a3
	bne	.Lwbs_stock
	movbu	(100,sp),d0
	add	-4,sp
	call	find_look,[],4
	add	4,sp
	cmp	0,a1
	beq	.Lwbs_stock
	movbu	(25,a1),d0                   /* wb_flags */
	and	0x81,d0                      /* bit0=1, bit7=0 */
	cmp	1,d0
	bne	.Lwbs_stock
	movbu	(26,a1),d0                   /* wb_ab */
	extb	d0
	mov	d0,d1
	add	7,d1
	cmp	15,d1
	bcc	.Lwbs_stock
	movbu	(27,a1),d1                   /* wb_gm */
	extb	d1
	mov	d1,a0
	add	7,a0
	cmp	15,a0
	bcc	.Lwbs_stock
	mov	d0,(4,sp)                    /* override A-B */
	mov	d1,d3                        /* override G-M */
	jmp	WB_SHIFT_RESUME
.Lwbs_stock:
	movbu	(40,sp),d0
	extb	d0
	mov	d0,(4,sp)
	jmp	WB_SHIFT_RESUME

/* ==========================================================================
 * 4b. cc_wb_hook — jmp from 0x604e3bd6 inside sub_604e3a24.
 *     Skips stock Color Creator's 30-step WB_RB tint on active looks.
 * ========================================================================== */
	.balign	2
cc_wb_hook:
	cmp	MODE_CC,a3
	bne	.Lwb_skip
	movbu	(100,sp),d0
	add	-4,sp
	call	find_look,[],4
	add	4,sp
	cmp	0,a1
	beq	.Lwb_stock
.Lwb_skip:
	jmp	WB_SKIP
.Lwb_stock:
	jmp	WB_STOCK

/* ==========================================================================
 * 5. cc_mtx_hook — jmp from 0x604e0304 (call 0x604dc4f0,[d2,d3,a2,a3],84).
 *    Applies Caduceus LOOKS.BIN v4 3x3 colour matrix (N = L * M) through the
 *    camera's own stock matrix packer (0x604dc445), keeping greys neutral.
 * ========================================================================== */
	.balign	2
cc_mtx_hook:
	call	MONO_SELECTOR,[d2,d3,a2,a3],84
	movm	[d2,d3,a2,a3,other],(sp)
	/* Stack frame (76 B):
	 *   (0) call ret  (4) ext_ptr  (8) O+88  (12..29) M[9]
	 *   (32..49) N[9] (52..69) packed[9]     (72) scratch            */
	add	-76,sp
	mov	d3,a2                        /* a2 = ctx */
	mov	(4,a2),a3                    /* a3 = request */
	movbu	(8,a3),d1
	asl	24,d1
	movbu	(9,a3),d0
	asl	16,d0
	or	d0,d1
	movhu	(10,a3),d0
	or	d0,d1
	cmp	MODE_CC,d1
	bne	.Lmtx_out

	movbu	(REQ_CC_HUE,a3),d0
	call	find_look,[],4
	cmp	0,a1
	beq	.Lmtx_out
	/* Require LOOKS.BIN version == 4 */
	movhu	(4,a0),d1
	cmp	4,d1
	bne	.Lmtx_out
	/* ext = a0 + 64 + 64*n + 16*idx */
	movhu	(24,a0),d1                   /* n */
	asl	6,d1                         /* 64 * n */
	add	LOOKS_HDR,a0
	add	d1,a0
	asl	4,d0                         /* 16 * idx */
	add	d0,a0                        /* a0 = ext */
	mov	a0,(4,sp)

	/* Validate ext[1..6] in -64..+64 and not all zero */
	add	1,a0
	mov	6,d2
	clr	d3
.Lmtx_val:
	movbu	(a0),d0
	extb	d0
	or	d0,d3
	add	64,d0
	cmp	129,d0
	bcc	.Lmtx_out
	inc	a0
	add	-1,d2
	bne	.Lmtx_val
	cmp	0,d3
	beq	.Lmtx_out

	/* Unpack 5 words at O+88 into M[9] at (12,sp)..(28,sp) */
	mov	(12,a2),a1
	add	OUT_MTX_OFF,a1
	mov	a1,(8,sp)
	mov	sp,a0
	add	12,a0
	mov	4,d2
.Lmtx_unp:
	mov	(a1),d0
	movhu	d0,(a0)
	lsr	16,d0
	movhu	d0,(2,a0)
	add	4,a1
	add	4,a0
	add	-1,d2
	bne	.Lmtx_unp
	mov	(a1),d0
	movhu	d0,(a0)

	/* Verify each row of M sums to 0x80 (mod 2^16) */
	mov	sp,a0
	add	12,a0
	mov	3,d2
.Lmtx_row:
	movhu	(a0),d0
	movhu	(2,a0),d1
	add	d1,d0
	movhu	(4,a0),d1
	add	d1,d0
	exthu	d0
	cmp	128,d0
	bne	.Lmtx_out
	add	6,a0
	add	-1,d2
	bne	.Lmtx_row

	/* Compute 6 off-diagonals N = L * M via compact table (6 x 6 B) */
	mov	mtx_spec,a2
	mov	(4,sp),a3                    /* a3 = ext */
	mov	6,d0
	mov	d0,(72,sp)
.Lmtx_mul:
	movbu	(a2),d0                      /* ij offset on sp */
	mov	sp,a0
	movhu	(d0,a0),d0
	exth	d0                           /* d0 = M_ij */
	movbu	(1,a2),d1                    /* aj offset */
	movhu	(d1,a0),d1
	exth	d1
	sub	d0,d1                        /* M_aj - M_ij */
	movbu	(3,a2),d2                    /* la offset in ext */
	movbu	(d2,a3),d2
	extb	d2
	mul	d2,d1                        /* d1 = la * (M_aj - M_ij) */
	movbu	(2,a2),d3                    /* bj offset */
	movhu	(d3,a0),d3
	exth	d3
	sub	d0,d3                        /* M_bj - M_ij */
	movbu	(4,a2),d2                    /* lb offset in ext */
	movbu	(d2,a3),d2
	extb	d2
	mul	d2,d3                        /* d3 = lb * (M_bj - M_ij) */
	add	d3,d1
	add	64,d1
	asr	7,d1
	add	d1,d0                        /* N_ij */
	movbu	(5,a2),d1                    /* out offset on sp */
	movhu	d0,(d1,a0)
	add	6,a2
	mov	(72,sp),d0
	add	-1,d0
	mov	d0,(72,sp)
	bne	.Lmtx_mul

	/* Pack N -> packed via stock packer 0x604dc445 (enforces row sum=0x80) */
	mov	sp,a0
	add	52,a0
	mov	sp,a1
	add	32,a1
	call	MTX_PACK,[d2,a2,a3],12

	/* Write 5 packed words back to O+88 */
	mov	(8,sp),a1
	mov	sp,a0
	add	52,a0
	mov	4,d2
.Lmtx_wr:
	movhu	(a0),d0
	movhu	(2,a0),d1
	asl	16,d1
	or	d1,d0
	mov	d0,(a1)
	add	4,a0
	add	4,a1
	add	-1,d2
	bne	.Lmtx_wr
	movhu	(a0),d0
	mov	d0,(a1)

.Lmtx_out:
	add	76,sp
	movm	(sp),[d2,d3,a2,a3,other]
	jmp	MTX_RESUME

/* ==========================================================================
 * 6. cc_gamma_hook — entered via jmp from 0x604de05f inside sub_604de045
 *    (gamma_stage). Tiny sec1 trampoline gated by BSS_PACK_PTR != 0 (which
 *    guarantees sec3 is resident since hls_hook runs in sec3).
 * ========================================================================== */
	.balign	2
cc_gamma_hook:
	call	GAMMA_SELECT,[d2,d3,a2,a3],28
	cmp	1,d0
	bne	.Lgam_tramp_ret
	mov	(BSS_PACK_PTR),a0
	cmp	0,a0
	beq	.Lgam_tramp_ret
	jmp	cc_gamma_tier1
.Lgam_tramp_ret:
	jmp	GAMMA_RESUME

/* ==========================================================================
 * 7. cc_tone_hook — entered via jmp from 0x604e036d inside sub_604e02c6
 *    (stage list). Tiny sec1 trampoline gated by BSS_PACK_PTR != 0.
 * ========================================================================== */
	.balign	2
cc_tone_hook:
	mov	(BSS_PACK_PTR),a1
	cmp	0,a1
	beq	.Ltone_tramp_stock
	jmp	cc_tone_tier1
.Ltone_tramp_stock:
	call	TONE_BUILDER,[d2,d3,a2,a3],28
	jmp	TONE_RESUME

/* ==========================================================================
 * Read-only tables + reserved PEN-F builder/gain slots
 * ========================================================================== */
	.balign	4
looks_path:
	.asciz	"C:\\E118MOD\\LOOKS.BIN"
	.balign	4
mode_r:
	.asciz	"r"

	.balign	2
/* Caduceus v0.36 (#63) native hue LUT: +1000 * ui for ui = -7..+7 */
hue_lut:
	.hword	-7000, -6000, -5000, -4000, -3000, -2000, -1000, 0
	.hword	 1000,  2000,  3000,  4000,  5000,  6000,  7000

/* Caduceus native lightness LUT for ui = -7..+7 */
light_lut:
	.hword	-300, -250, -200, -150, -100, -50, -25, 0
	.hword	  25,   50,  100,  150,  200, 250, 300

/* Physical record r -> UI sector index w = 2*(r%6) + r/6 */
perm_tbl:
	.byte	0, 2, 4, 6, 8, 10, 1, 3, 5, 7, 9, 11

/* 3x3 matrix N = L*M off-diagonal spec: (ij, aj, bj, la, lb, out) */
mtx_spec:
	.byte	14, 20, 26, 1, 2, 34
	.byte	16, 22, 28, 1, 2, 36
	.byte	18, 12, 24, 3, 4, 38
	.byte	22, 16, 28, 3, 4, 42
	.byte	24, 12, 18, 5, 6, 44
	.byte	26, 14, 20, 5, 6, 46

	.balign	2
/* st_valid: validate split-tone byte d0 -> valid byte or 0. Leaf ([],4). */
st_valid:
	cmp	0,d0
	beq	.Lsv_zero
	mov	d0,d1
	and	15,d1                        /* colour 0..11 */
	cmp	12,d1
	bcc	.Lsv_zero
	mov	d0,d1
	asl	24,d1
	asr	28,d1                        /* strength s4 (-8..+7) */
	cmp	0,d1
	beq	.Lsv_zero
	add	5,d1                         /* 0..10 for -5..+5 */
	cmp	11,d1
	bcs	.Lsv_ok
.Lsv_zero:
	clr	d0
.Lsv_ok:
	ret	[],4

/* st_kv: d0 = ch (0..2), d1 = valid split byte -> d1 = st_k[col][ch] * str.
 * Preserves a2, a3, d3. Leaf ([],4). */
	.balign	2
st_kv:
	mov	d1,d2
	and	15,d1
	mov	d1,a0
	add	d1,a0
	add	d1,a0                        /* 3 * col */
	add	d0,a0                        /* 3 * col + ch */
	add	st_k,a0
	movbu	(a0),d1
	extb	d1
	asl	24,d2
	asr	28,d2                        /* strength */
	mul	d2,d1
	ret	[],4

/* tn_clamp7 / tn_clamp5: sign-extend u8 d0; if out of range -> 0. Leaf ([],4). */
	.balign	2
tn_clamp7:
	extb	d0
	add	7,d0
	cmp	15,d0
	bcs	1f
	mov	7,d0
1:
	add	-7,d0
	ret	[],4

	.balign	2
tn_clamp5:
	extb	d0
	add	5,d0
	cmp	11,d0
	bcs	1f
	mov	5,d0
1:
	add	-5,d0
	ret	[],4

	.balign	4
/* E-M5 II 4.1 row 0 & row 2 stock default/Auto base gamma curves (6 unique) */
gm_base:
	.long	0x60601504, 0x60601704, 0x60607504
	.long	0x60601904, 0x60601b04, 0x60607704

/* Base curve rows 1..5: standard (0), auto (2), pale (3), light (4), pop (8) */
gm_rows:
	.long	0x6062d328, 0x6062d368, 0x6062d388, 0x6062d3a8, 0x6062d428

/* Caduceus st_k: K per strength step, R G B, for the 12 wheel colours */
st_k:
	.byte	  7,   7, -57                /* 0: Yellow       */
	.byte	 26,  -4, -47                /* 1: Orange       */
	.byte	 37, -12, -33                /* 2: Orange-red   */
	.byte	 43, -18, -18                /* 3: Red          */
	.byte	 39, -26,  29                /* 4: Magenta      */
	.byte	 17, -19,  53                /* 5: Violet       */
	.byte	-11,  -5,  56                /* 6: Blue         */
	.byte	-33,   9,  39                /* 7: Blue-cyan    */
	.byte	-43,  18,  18                /* 8: Cyan         */
	.byte	-45,  24,  -5                /* 9: Green-cyan   */
	.byte	-36,  25, -36                /* 10: Green       */
	.byte	-13,  17, -55                /* 11: Yellow-green */

	.balign	4
blob_end:

/* Placed in section-0 free tail (0x601d6c64..0x601d7000, loads before sec1+) */
	.section .penf,"ax"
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
penf_end:

/* ==========================================================================
 * Tier 1 engines — placed in verified zero-ref sec3 free tail
 * (0x60a5f3b0..0x60a5f800, 1,104 B). Only entered when BSS_PACK_PTR != 0
 * (which proves sec3 is already loaded, because hls_hook runs from sec3).
 *   - cc_gamma_tier1 : Caduceus v4 Base Tone Curve (ext[0]) + Split Toning
 *                      (rec[61..62], 10-bit 0..1023 alternating RAM slots)
 *   - cc_tone_tier1  : Caduceus Per-Look Tone Curve (H/S/M spline via stock
 *                      0x604a6018+0x604a62d9 + Blacks/Whites cubic remap)
 * ========================================================================== */
	.section .tier1,"ax"
	.balign	2
cc_gamma_tier1:
	mov	sp,a1                        /* capture gamma_stage sp before movm */
	movm	[d2,d3,a2,a3,other],(sp)
	add	-48,sp
	mov	a1,(4,sp)                    /* (4,sp) = gamma_sp */

	/* Stock default/Auto path sets R == G == B to one of the 6 gm_base curves */
	mov	(64,a1),d1
	mov	(68,a1),d2
	cmp	d1,d2
	bne	.Lgam_out
	mov	(72,a1),d2
	cmp	d1,d2
	bne	.Lgam_out
	mov	gm_base,a0
	mov	6,d2
.Lgam_chk:
	mov	(a0),d3
	cmp	d3,d1
	beq	.Lgam_isbase
	add	4,a0
	add	-1,d2
	bne	.Lgam_chk
	bra	.Lgam_out

.Lgam_isbase:
	mov	d1,(16,sp)                   /* (16,sp) = active base curve ptr */
	mov	(52,a1),a3                   /* a3 = REQ */
	movbu	(8,a3),d1
	asl	24,d1
	movbu	(9,a3),d0
	asl	16,d0
	or	d0,d1
	movhu	(10,a3),d0
	or	d0,d1
	cmp	MODE_CC,d1
	bne	.Lgam_out

	movbu	(REQ_CC_HUE,a3),d0
	call	find_look,[],4
	cmp	0,a1
	beq	.Lgam_out
	mov	a1,(8,sp)                    /* (8,sp) = rec */

	/* --- Part A: Base Tone Curve (LOOKS.BIN v4 ext[0] in 1..7) --- */
	movhu	(4,a0),d1
	cmp	4,d1
	bne	.Lgam_st
	movhu	(24,a0),d1                   /* n */
	asl	6,d1                         /* 64 * n */
	add	LOOKS_HDR,a0
	add	d1,a0
	asl	4,d0                         /* 16 * idx */
	add	d0,a0                        /* a0 = ext */
	movbu	(a0),d2
	add	-1,d2                        /* curve - 1: 0..6 */
	cmp	7,d2
	bcc	.Lgam_st
	cmp	5,d2
	bcc	.Lgam_flat
	mov	gm_rows,a0
	asl2	d2
	add	d2,a0
	mov	(a0),a2                      /* row table ptr */
	mov	a3,a0                        /* REQ */
	call	GAMMA_VARIANT,[],0           /* d0 = variant u8 */
	movhu	(14,a3),d1                   /* type */
	extbu	d0
	mov	a2,a0
	call	GAMMA_ROWPICK,[d2,d3],8      /* -> a0 = curve ptr */
	mov	a0,d1
	bra	.Lgam_setbase
.Lgam_flat:
	mov	GAMMA_FLAT_LUT,d1
.Lgam_setbase:
	mov	d1,(16,sp)
	mov	(4,sp),a3
	mov	d1,(64,a3)
	mov	d1,(68,a3)
	mov	d1,(72,a3)

	/* --- Part B: Split Toning (rec[61] Shadows, rec[62] Highlights) --- */
.Lgam_st:
	mov	(8,sp),a2                    /* rec */
	movbu	(61,a2),d0
	call	st_valid,[],4
	mov	d0,d2
	movbu	(62,a2),d0
	call	st_valid,[],4
	asl	8,d0
	or	d2,d0                        /* d0 = sh | (hi << 8) */
	cmp	0,d0
	beq	.Lgam_out
	mov	d0,(20,sp)                   /* (20,sp) = st_word */

	mov	(BSS_PACK_PTR),a2
	add	ST_STATE_OFF,a2              /* a2 = P + 3072 */
	mov	(a2),d1                      /* cached st_src */
	mov	(16,sp),d2                   /* current base curve */
	cmp	d2,d1
	bne	.Lgam_build
	mov	(4,a2),d1                    /* cached st_word */
	cmp	d0,d1
	bne	.Lgam_build
	/* Cache hit: reuse active slot */
	mov	(8,a2),d0
	mov	a2,d1
	add	16,d1                        /* P + 3088 (slot 0) */
	cmp	0,d0
	beq	.Lgam_hit0
	add	ST_SLOT_STRIDE,d1            /* P + 4624 (slot 1) */
.Lgam_hit0:
	mov	d1,(24,sp)
	bra	.Lgam_pub

.Lgam_build:
	/* Alternate slot 0 <-> 1 so gamma_stage pointer cache always triggers */
	mov	(8,a2),d0
	xor	1,d0
	mov	d0,(8,a2)
	mov	a2,d1
	add	16,d1
	cmp	0,d0
	beq	.Lgam_bld0
	add	ST_SLOT_STRIDE,d1
.Lgam_bld0:
	mov	d1,(24,sp)                   /* (24,sp) = slot_base */
	clr	d0
	mov	d0,(28,sp)                   /* (28,sp) = ch (0=R, 1=G, 2=B) */

.Lgam_ch:
	mov	(28,sp),d0
	movbu	(20,sp),d1                   /* Shadows byte */
	call	st_kv,[],4
	mov	d1,(32,sp)                   /* Ks */
	mov	(28,sp),d0
	movbu	(21,sp),d1                   /* Highlights byte */
	call	st_kv,[],4
	mov	d1,(36,sp)                   /* Kh */
	mov	(16,sp),a0                   /* src base curve */
	mov	(28,sp),d0
	asl	9,d0                         /* ch * 512 */
	mov	(24,sp),a1
	add	d0,a1                        /* dst channel buffer */
	mov	a1,d0
	add	512,d0
	mov	d0,(44,sp)                   /* dst end */
	clr	d0
	mov	d0,(40,sp)                   /* running max */

.Lgam_px:
	movhu	(a0),d0                      /* t (10-bit 0..1023) */
	cmp	1023,d0
	bls	1f
	mov	1023,d0
1:
	mov	1023,d1
	sub	d0,d1                        /* s = 1023 - t */
	mov	d0,d2
	mul	d1,d2
	lsr	10,d2
	mul	d1,d2
	lsr	10,d2                        /* ws = ((t*s >> 10) * s) >> 10 */
	mov	(32,sp),d3
	mul	d3,d2                        /* Ks * ws */
	mov	d0,d3
	mul	d0,d3
	lsr	10,d3
	mul	d1,d3
	lsr	10,d3                        /* wh = ((t*t >> 10) * s) >> 10 */
	mov	(36,sp),d1
	mul	d1,d3                        /* Kh * wh */
	add	d3,d2
	asr	8,d2
	add	d2,d0
	bge	2f
	clr	d0
2:
	cmp	1023,d0
	ble	3f
	mov	1023,d0
3:
	mov	(40,sp),d1
	cmp	d1,d0
	bge	4f
	mov	d1,d0                        /* keep monotonic rising */
4:
	mov	d0,(40,sp)
	movhu	d0,(a1)
	add	2,a0
	add	2,a1
	mov	(44,sp),d1
	cmp	d1,a1
	bne	.Lgam_px

	mov	(28,sp),d0
	inc	d0
	mov	d0,(28,sp)
	cmp	3,d0
	bne	.Lgam_ch

	mov	(16,sp),d0
	mov	d0,(a2)                      /* commit cached st_src */
	mov	(20,sp),d0
	mov	d0,(4,a2)                    /* commit cached st_word */

.Lgam_pub:
	mov	(4,sp),a3                    /* gamma_sp */
	mov	(24,sp),d0                   /* slot_base */
	mov	d0,(64,a3)                   /* R */
	add	512,d0
	mov	d0,(68,a3)                   /* G */
	add	512,d0
	mov	d0,(72,a3)                   /* B */

.Lgam_out:
	add	48,sp
	movm	(sp),[d2,d3,a2,a3,other]
	jmp	GAMMA_RESUME

/* ==========================================================================
 * cc_tone_tier1 — Per-look H/S/M spline + Blacks/Whites cubic remap on
 * O+4660 (10-bit 0..1023 luminance tone LUT), Live View idempotent.
 * Entered from cc_tone_hook with a0 = stage_ctx, a1 = pack_ptr != 0.
 * ========================================================================== */
	.balign	2
cc_tone_tier1:
	movm	[d2,d3,a2,a3,other],(sp)
	add	-68,sp
	mov	a0,(4,sp)                    /* (4,sp) = stage_ctx */
	mov	a0,a2
	mov	(4,a2),a3                    /* a3 = REQ */
	clr	d0
	mov	d0,(12,sp)                   /* forced_flag = 0 */
	mov	d0,(64,sp)                   /* rebuilt_flag = 0 */

	/* Check picture mode == MODE_CC (9) */
	movbu	(8,a3),d1
	asl	24,d1
	movbu	(9,a3),d0
	asl	16,d0
	or	d0,d1
	movhu	(10,a3),d0
	or	d0,d1
	cmp	MODE_CC,d1
	beq	.Ltn_iscc

	/* Not CC: reset last_tone_hue = -1, run stock TONE_BUILDER, exit */
	mov	(BSS_PACK_PTR),a0
	mov	0xffffffff,d0
	mov	d0,(ST_STATE_OFF+12,a0)
	mov	a2,a0
	call	TONE_BUILDER,[d2,d3,a2,a3],28
	bra	.Ltn_out

.Ltn_iscc:
	mov	(56,a2),d2                   /* saved_dirty */
	mov	d2,(8,sp)
	movbu	(REQ_CC_HUE,a3),d0           /* current cc_hue */
	mov	(BSS_PACK_PTR),a0
	mov	(ST_STATE_OFF+12,a0),d1      /* last_tone_hue */
	mov	d0,(ST_STATE_OFF+12,a0)      /* update last_tone_hue */

	/* Does stock already plan to rebuild this pass? */
	mov	(960,a3),d3
	cmp	0,d3
	bne	.Ltn_willreb
	mov	d2,d3
	and	TONE_DIRTY_MASK,d3
	bne	.Ltn_willreb
	/* No stock dirty bit: if cc_hue changed while O+4656 == O+4660,
	 * temporarily set bit 1 on (56,a2) so TONE_BUILDER rebuilds stock LUT. */
	cmp	d1,d0
	beq	.Ltn_call
	mov	(12,a2),a1                   /* O */
	mov	(TONE_LUT_PTR,a1),d3
	add	TONE_LUT_BUF,a1
	cmp	a1,d3
	bne	.Ltn_call
	mov	d2,d3
	or	2,d3
	mov	d3,(56,a2)
	mov	1,d3
	mov	d3,(12,sp)                   /* forced_flag = 1 */
.Ltn_willreb:
	mov	1,d3
	mov	d3,(64,sp)                   /* rebuilt_flag = 1 */

.Ltn_call:
	mov	a2,a0
	call	TONE_BUILDER,[d2,d3,a2,a3],28
	mov	(12,sp),d0
	cmp	0,d0
	beq	.Ltn_norestore
	mov	(8,sp),d0
	mov	d0,(56,a2)                   /* restore original dirty flags */
.Ltn_norestore:

	/* Verify active LUT pointer O+4656 != 0 and check Live View idempotence */
	mov	(12,a2),a3                   /* a3 = O */
	mov	(TONE_LUT_PTR,a3),d0
	cmp	0,d0
	beq	.Ltn_out
	mov	a3,d1
	add	TONE_LUT_BUF,d1              /* O+4660 */
	cmp	d1,d0
	bne	.Ltn_fresh
	mov	(64,sp),d1
	cmp	0,d1
	beq	.Ltn_out                     /* already bent on previous LV pass */

.Ltn_fresh:
	mov	(4,a2),a0                    /* REQ */
	movbu	(REQ_CC_HUE,a0),d0
	call	find_look,[],4
	cmp	0,a1
	beq	.Ltn_out
	movbu	(32,a1),d0                   /* tone_flag == 1? */
	cmp	1,d0
	bne	.Ltn_out
	mov	a1,(16,sp)                   /* (16,sp) = rec */

	/* Validate Hi/Mid/Sh (rec[35..37] in -7..+7) into in5[5] at (36,sp) */
	clr	d0
	movhu	d0,(36,sp)                   /* in5[0] = 0 */
	movhu	d0,(38,sp)                   /* in5[1] = 0 */
	movbu	(35,a1),d0
	call	tn_clamp7,[],4
	movhu	d0,(40,sp)                   /* in5[2] = Highlights */
	mov	d0,d2
	movbu	(36,a1),d0
	call	tn_clamp7,[],4
	movhu	d0,(42,sp)                   /* in5[3] = Midtones */
	or	d0,d2
	movbu	(37,a1),d0
	call	tn_clamp7,[],4
	movhu	d0,(44,sp)                   /* in5[4] = Shadows */
	or	d0,d2                        /* d2 = Hi | Mid | Sh */

	/* Validate Blacks/Whites (rec[33..34] in -5..+5) */
	movbu	(33,a1),d0
	call	tn_clamp5,[],4
	mov	d0,d3                        /* d3 = B */
	movbu	(34,a1),d0
	call	tn_clamp5,[],4               /* d0 = W */
	mov	d0,d1
	or	d3,d1
	or	d2,d1
	beq	.Ltn_out                     /* all 5 zero -> no copy, no write */

	/* Copy active LUT *(O+4656) into O+4660 if not already there */
	mov	a3,a0
	add	TONE_LUT_BUF,a0              /* a0 = O+4660 */
	mov	(TONE_LUT_PTR,a3),a1
	cmp	a0,a1
	beq	.Ltn_copied
	clr	d1
.Ltn_cp:
	movhu	(d1,a1),d0
	movhu	d0,(d1,a0)
	add	2,d1
	cmp	512,d1
	bne	.Ltn_cp
	mov	a0,(TONE_LUT_PTR,a3)
.Ltn_copied:

	/* Step 1: Apply H/S/M spline via stock 0x604a6018 + 0x604a62d9 */
	cmp	0,d2
	beq	.Ltn_bw
	mov	sp,a0
	add	36,a0                        /* in5[5] */
	mov	sp,a1
	add	48,a1                        /* knots[8] */
	call	TONE_SPLINE_GEN,[],16
	mov	(4,a2),a0                    /* REQ */
	movbu	(1065,a0),d0
	lsr	7,d0
	and	1,d0                         /* (REQ[1065] & 0x80) ? 1 : 0 */
	mov	a3,a0
	add	TONE_LUT_BUF,a0              /* O+4660 */
	mov	sp,a1
	add	48,a1                        /* knots[8] */
	call	TONE_SPLINE_APPLY,[d2,d3,a2,a3],16

	/* Step 2: Apply Blacks/Whites cubic remap (Caduceus tone.s.in exact) */
.Ltn_bw:
	mov	(16,sp),a1                   /* rec */
	movbu	(33,a1),d0
	call	tn_clamp5,[],4
	mov	d0,d2                        /* B */
	movbu	(34,a1),d0
	call	tn_clamp5,[],4
	mov	d0,d1                        /* W */
	mov	d2,d0
	or	d1,d0
	beq	.Ltn_out

	/* d2 = B (-5..+5), d1 = W (-5..+5) */
	mov	d2,d0                        /* d0 = B */
	clr	d2                           /* lo = 8*B (B > 0) */
	clr	d3                           /* cB = -12*B (B < 0) */
	cmp	0,d0
	blt	.Ltn_bneg
	mov	d0,d2
	asl	3,d2
	bra	.Ltn_bdone
.Ltn_bneg:
	mov	-12,d3
	mul	d0,d3
.Ltn_bdone:
	mov	d2,(20,sp)                   /* lo */
	mov	d3,(24,sp)                   /* cB */

	mov	1023,d3                      /* hi = 1023 + 10*W (W < 0) */
	clr	d2                           /* cW = 12*W (W > 0) */
	cmp	0,d1
	blt	.Ltn_wneg
	mov	12,d2
	mul	d1,d2
	bra	.Ltn_wdone
.Ltn_wneg:
	mov	10,d0
	mul	d1,d0
	add	d0,d3
.Ltn_wdone:
	mov	d2,(28,sp)                   /* cW */
	mov	(20,sp),d0
	sub	d0,d3                        /* span = hi - lo */
	mov	1025,d0
	mul	d0,d3
	mov	d3,(32,sp)                   /* K = span * 1025 */

	mov	a3,a0
	add	TONE_LUT_BUF,a0              /* a0 = O+4660 */
	mov	a0,a1
	add	512,a1                       /* end */
	clr	d3                           /* running max */
.Ltn_loop:
	movhu	(a0),d0
	cmp	1023,d0
	bls	1f
	mov	1023,d0
1:
	mov	1023,d1                      /* toe crush */
	sub	d0,d1
	mov	d1,d2
	mul	d1,d2
	lsr	10,d2
	mul	d1,d2
	lsr	10,d2
	mov	(24,sp),d1
	mul	d1,d2
	lsr	10,d2
	sub	d2,d0
	bge	2f
	clr	d0
2:
	mov	d0,d2                        /* shoulder push */
	mul	d0,d2
	lsr	10,d2
	mul	d0,d2
	lsr	10,d2
	mov	(28,sp),d1
	mul	d1,d2
	lsr	10,d2
	add	d2,d0
	cmp	1023,d0
	bls	3f
	mov	1023,d0
3:
	mov	(32,sp),d1                   /* endpoint scale + lo */
	mul	d1,d0
	add	1048575,d0
	lsr	20,d0
	mov	(20,sp),d1
	add	d1,d0
	cmp	d3,d0                        /* running max */
	bcc	4f
	mov	d3,d0
4:
	mov	d0,d3
	movhu	d0,(a0)
	add	2,a0
	cmp	a1,a0
	bne	.Ltn_loop

.Ltn_out:
	add	68,sp
	movm	(sp),[d2,d3,a2,a3,other]
	jmp	TONE_RESUME

	.balign	4
tier1_end:

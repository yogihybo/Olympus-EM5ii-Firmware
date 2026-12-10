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
	.equ	REQ_CC_VIVID,    0x433       /* chColorCreatorVivid (1075, -4..3) */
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

	/* Tier 2: EXIF look name, OSD GetString/Wheel look name, B&W Mono,
	 *         Hardware Film Grain, Bloom/Halation/Clarity, Grain-aware NR */
	.equ	CAP_PIC_MODE,    18531       /* cap+0x4863: u8 PictureMode (9 = CC)     */
	.equ	CAP_CC_HUE,      18534       /* cap+0x4866: u8 ColorCreatorHue (0..29)  */
	.equ	CAP_CC_VIVID,    18535       /* cap+0x4867: s8 ColorCreatorVivid (-4..3)*/
	.equ	CAP_IMG_DESC,    1448        /* cap+0x05a8: 32 B ImageDescription       */
	.equ	CAP_USR_CMT,     2196        /* cap+0x0894: 117 B UserComment ASCII     */
	.equ	PROP_COPYRIGHT,  24305       /* 0x5ef1: Copyright enabled flag          */
	.equ	PROP_PIC_MODE,   38017       /* 0x9481: live PictureMode                */
	.equ	PROP_PIC_MODE2,  40209       /* 0x9d11: Art/Scene sub-mode when 6       */
	.equ	PROP_NOISE_FILT, 38681       /* 0x9719: Noise Filter (-2 Off,-1 Low,0)  */
	.equ	PROP_CC_HUE,     59633       /* 0xe8f1: live ColorCreatorHue (0..29)    */
	.equ	PROP_CC_VIVID,   59657       /* 0xe909: live ColorCreatorVivid (-4..+3) */
	.equ	OSD_ID_CC,       1270        /* "Color Creator"                         */
	.equ	OSD_ID_ICON_CC,  2323        /* "@A07D@Color Creator"                   */
	.equ	OSD_BUF_CC,      6160        /* P+6160: 48 B UTF-16LE buffer (1270)     */
	.equ	OSD_BUF_ICON,    6256        /* P+6256: 48 B UTF-16LE buffer (2323)     */
	.equ	BW_RECS_OFF,     6400        /* P+6400: 10x64 B immutable B&W presets   */
	.equ	BW_PRESET_N,     10          /* 10 Caduceus B&W film stocks (Slots 1-10)*/
	.equ	BW_VIVID_KEY,    -4          /* Color Creator Vivid == -4 -> B&W mode   */
	.equ	WHEEL_STOCK_ID,  1259        /* Screen 129 stock label: "Quit @A025@"   */
	.equ	MODE_SOFT_FOCUS, 0x01010065  /* stock Soft Focus art filter key         */
	.equ	MODE_GRAIN1,     0x01010068  /* stock Grainy Film I mode key            */
	.equ	JOB_CC_HUE,      5718        /* job+36+5682: u8 ColorCreatorHue         */
	.equ	JOB_CC_VIVID,    5719        /* job+36+5683: s8 ColorCreatorVivid       */
	.equ	JOB_GRAIN_TILE,  13732       /* job+13732: cached 0x8001 grain tile ptr */
	.equ	REQ_IN_JOB,      12228       /* embedded kind-3 REQ offset in job       */
	.equ	REQ_JOB_PTR_OFF, 572         /* REQ+572 == job+12060 == REQ - 168       */
	.equ	GRAIN_FILM_GAIN, 512         /* Combiner 36 Film Y gain (2x Fine 256)   */

	.text
	.balign	4
	.global	hls_hook, cc_chroma_hook, cc_selector_hook
	.global	cc_wb_shift_hook, cc_wb_hook, cc_mtx_hook
	.global	cc_gamma_hook, cc_tone_hook
	.global	cc_gamma_tier1, cc_tone_tier1, tier1_end
	.global	exif_hook, osd_name_hook, cc_wheel_hook
	.global	gr_alloc_hook, gr_wl_hook, gr_wl2_hook
	.global	gr_sel_hook, gr_comb_hook, job_init_hook, req_mode_hook, pool_mode_hook, nr_get_hook
	.global	bw_expand, tier2_end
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
	.global	hls_exit
hls_exit:                                    /* build_and_patch rewrites this to jmp HLS_RESUME without the plug group */
	jmp	pl_post                      /* plugin layer (.plug), then HLS_RESUME */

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
	mov	a2,a0                        /* a0 = B (heap base) */
	call	bw_expand,[d2,d3,a2,a3],16   /* populate 10 B&W records at B+6400 */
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
 *   In:  d0 = ucColorCreatorHue (0..29), d1 = chColorCreatorVivid (-4..+3)
 *   Out: a1 = &rec[idx] (0 if inactive/Slot 0/out-of-range/no file)
 *             When vivid == -4 & hue in 1..10: immutable B&W rec at P+6400.
 *             Else: LOOKS.BIN rec[hue-1] (both class 0 colour & class 1 mono).
 *        a0 = LOOKS.BIN header base P (when a1 != 0)
 *        d0 = look index idx = hue - 1 (when a1 != 0)
 *   Preserves: d2, d3, a2, a3.
 * ========================================================================== */
	.balign	2
find_look:
	mov	(BSS_PACK_PTR),a0
	cmp	0,a0
	beq	.Lfl_none
	extbu	d0
	cmp	0,d0                         /* Slot 0 = stock Color Creator */
	beq	.Lfl_none
	add	-1,d0                        /* idx = hue - 1 (0..28) */
	extb	d1
	cmp	BW_VIVID_KEY,d1              /* Vivid == -4 -> B&W Film Mode */
	beq	.Lfl_bw
	movhu	(24,a0),d1                   /* n (1..32) */
	cmp	d1,d0
	bcc	.Lfl_none                    /* idx >= n -> stock */
	mov	d0,d1
	asl	6,d1                         /* idx * 64 */
	mov	a0,a1
	add	LOOKS_HDR,a1
	add	d1,a1                        /* a1 = &rec[idx] */
	ret	[],4
.Lfl_bw:
	cmp	BW_PRESET_N,d0               /* Slots 1..10 (idx 0..9) */
	bcc	.Lfl_none
	mov	d0,d1
	asl	6,d1
	mov	a0,a1
	add	BW_RECS_OFF,a1               /* P + 6400 + 64*idx */
	add	d1,a1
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
	movbu	(REQ_CC_VIVID,a3),d1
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
	movbu	(REQ_CC_VIVID,a3),d1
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
	movbu	(104,sp),d1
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
	movbu	(104,sp),d1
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
	movbu	(REQ_CC_VIVID,a3),d1
	call	find_look,[],4
	cmp	0,a1
	beq	.Lmtx_out
	movbu	(45,a1),d1                   /* class: 0 = colour, 1 = mono */
	cmp	0,d1
	beq	.Lmtx_col
	jmp	cc_mtx_mono                  /* mono look -> linear RGB mixer */
.Lmtx_col:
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
cc_mtx_pack:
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

/* Shared Tier 2 leaf helpers placed in sec1 tail */
	.balign	2
t2_prop0:
	clr	d1
	mov	0,a0
	call	PROP_GET,[d2,d3],12
	ret	[],4

	.balign	2
t2_job_grain:
	/* Full-res stills only: skip LV/small/thumb where job+13732 isn't allocated */
	movhu	(20,a0),d0
	mov	d0,d1
	and	240,d1
	bne	.Ljg_no
	and	3840,d0
	cmp	256,d0
	beq	.Ljg_no
	movbu	(JOB_CC_HUE,a0),d0
	movbu	(JOB_CC_VIVID,a0),d1
	call	find_look,[],4
	cmp	0,a1
	beq	.Ljg_no
	movbu	(24,a1),d0
	add	-1,d0
	cmp	2,d0
	bcc	.Ljg_no
	mov	1,d0
	ret	[],4
.Ljg_no:
	clr	d0
	ret	[],4

	.balign	2
t2_bloom_w:
	.hword	942, 881, 819, 748, 666      /* Caduceus Bloom strength 1..5 */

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

/* --------------------------------------------------------------------------
 * bw_expand — populate 10 immutable 64-byte Caduceus B&W film preset records
 *             at B+6400..B+7039 once at LOOKS.BIN load (before BSS publish).
 *   In:  a0 = B (8192-B uncached heap block).
 *   Frame: [d2,d3,a2,a3],16 (called from hls_hook).
 * -------------------------------------------------------------------------- */
	.balign	2
bw_expand:
	add	BW_RECS_OFF,a0
	mov	a0,a2                        /* a2 = dst = B + 6400 */
	/* Zero 640 B (160 u32s) */
	mov	160,d1
	clr	d0
.Lbwe_z:
	mov	d0,(a0)
	add	4,a0
	add	-1,d1
	bne	.Lbwe_z

	mov	bw_table,a1                  /* a1 = src (10 x 21 B) */
	mov	BW_PRESET_N,d2
.Lbwe_rec:
	/* rec[0..2] = wR, wG, wB */
	movbu	(a1),d0
	movbu	d0,(a2)
	movbu	(1,a1),d0
	movbu	d0,(1,a2)
	movbu	(2,a1),d0
	movbu	d0,(2,a2)
	/* rec[24] = grain */
	movbu	(3,a1),d0
	movbu	d0,(24,a2)
	/* rec[32] = 1 (tone_flag), rec[35..37] = Hi, Mid, Sh */
	mov	1,d0
	movbu	d0,(32,a2)
	movbu	(4,a1),d0
	movbu	d0,(35,a2)
	movbu	(5,a1),d0
	movbu	d0,(36,a2)
	movbu	(6,a1),d0
	movbu	d0,(37,a2)
	/* rec[45] = 1 (class = MONO) */
	mov	1,d0
	movbu	d0,(45,a2)
	/* rec[61..62] = Split Toning (st_sh, st_hi) */
	movbu	(7,a1),d0
	movbu	d0,(61,a2)
	movbu	(8,a1),d0
	movbu	d0,(62,a2)
	/* rec[48..59] = 12-byte ASCII name */
	mov	a2,a0
	add	48,a0
	add	9,a1
	mov	12,d1
.Lbwe_nm:
	movbu	(a1),d0
	movbu	d0,(a0)
	add	1,a1
	add	1,a0
	add	-1,d1
	bne	.Lbwe_nm

	add	64,a2
	add	-1,d2
	bne	.Lbwe_rec
	ret	[d2,d3,a2,a3],16

/* 10 Caduceus B&W film stocks (docs/MONO_PRESETS.md): 21 B/entry = 210 B
 *   [wR, wG, wB, grain, Hi, Mid, Sh, st_sh, st_hi, name[12]]              */
bw_table:
	.byte	24, 94, 10, 1, -1,  0, -2, 0x00, 0x00
	.ascii	"Acros       "
	.byte	58, 66,  4, 2, -1,  0, -3, 0x00, 0x00
	.ascii	"Tri-X 400   "
	.byte	38, 76, 14, 2, -2,  0,  1, 0x00, 0x00
	.ascii	"HP5 Plus    "
	.byte	58, 66,  4, 0,  1,  1, -3, 0x00, 0x00
	.ascii	"Pan F 50    "
	.byte	38, 76, 14, 0, -1,  1,  0, 0x00, 0x00
	.ascii	"T-Max 100   "
	.byte	96, 30,  2, 2,  2,  0, -2, 0x00, 0x00
	.ascii	"SFX 200     "
	.byte	38, 76, 14, 2, -2,  1,  2, 0x00, 0x00
	.ascii	"Delta 3200  "
	.byte	96, 30,  2, 1,  1,  0, -2, 0x00, 0x00
	.ascii	"Red Contrast"
	.byte	38, 76, 14, 1, -1,  0,  1, 0x31, 0x21
	.ascii	"Sepia Print "
	.byte	58, 66,  4, 0,  0,  0, -1, 0x46, 0x37
	.ascii	"Cyanotype   "

/* ==========================================================================
 * 18. pool_mode_hook — entered via jmp from 0x60520b34 (8 B) in sub_6052090d.
 *     Stock gives Pool Mode 1 (196.65 MB Art/i-Enhance SDRAM scratch pool) to
 *     Art Filters (>= 100), i-Enhance (8), and scene 67, leaving Color Creator
 *     (9) in Pool Mode 0 (0 MB) or 2 (73.75 MB), which stalls/OOMs multi-pass
 *     Grain + Bloom/Halation/Clarity stills. Include mode 9 cleanly here.
 * ========================================================================== */
	.balign	2
pool_mode_hook:
	cmp	8,a2
	beq	.Lpm_art
	cmp	MODE_CC,a2
	beq	.Lpm_art
	cmp	67,a3
	bne	.Lpm_next
.Lpm_art:
	jmp	POOL_MODE_ART                /* 0x60520b6c: mov 1,d0 -> 0x6053240b(1) */
.Lpm_next:
	jmp	POOL_MODE_NEXT               /* 0x60520b3c */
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
	movbu	(REQ_CC_VIVID,a3),d1
	call	find_look,[],4
	cmp	0,a1
	beq	.Lgam_out
	mov	a1,(8,sp)                    /* (8,sp) = rec */

	/* --- Part A: Base Tone Curve (LOOKS.BIN v4 ext[0] in 1..7, colour only) --- */
	movbu	(45,a1),d1
	cmp	0,d1
	bne	.Lgam_st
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
	movhu	(REQ_CC_HUE,a3),d0           /* current (vivid<<8 | hue) key */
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
	movbu	(REQ_CC_VIVID,a0),d1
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

/* ==========================================================================
 * 17. req_mode_hook — entered via jmp from 0x604ab138 (8 B) in sub_604ab128.
 *     When job[12] was promoted to 1 for Color Creator (job[14..15] == 9),
 *     keeps REQ[8..9] = 0 so ctx+48 remains 0x00000009 (MODE_CC) everywhere.
 * ========================================================================== */
	.balign	2
req_mode_hook:
	movhu	(2,a3),d0                    /* job[14..15] */
	cmp	MODE_CC,d0
	beq	1f
	movhu	(a3),d0                      /* stock: REQ[8..9] = job[12..13] */
	bra	2f
1:
	clr	d0                           /* Color Creator: REQ[8..9] = 0 */
2:
	mov	8,a2
	add	a1,a2
	movhu	d0,(a2)
	jmp	REQ_MODE_RESUME              /* 0x604ab140 */

	.balign	4
tier1_end:

/* ==========================================================================
 * TIER 2 SECTION (.tier2 @ 0x60fe2200..0x60fe2800, 1,536 B verified 0xFF tail
 * of sec4, zero references in E-M5 II 4.1, loaded contiguously by c_start).
 *
 * Implements:
 *   - Hook 5b (from cc_mtx_hook): B&W Mono linear-RGB channel mixer (N=W*M)
 *   - Hook 8  (0x60537de4): EXIF ImageDescription (0x010E) & UserComment (0x9286)
 *   - Hook 9  (0x60bc57e0): On-Screen Look Name (SCP & Picture Mode menu)
 *   - Hook 9b (0x60c77556): Color Creator Wheel live OSD ("NN: <name>" / "BW NN: <name>")
 *   - Hook 10 (0x604ae733): Hardware Film Grain tile alloc (0x8001, job+13732)
 *   - Hook 11 (0x604ad605): Hardware Film Grain work-list (Block 1 fast path)
 *   - Hook 12 (0x604e35d3): Hardware Film Grain combiner select (35 Fine / 36 Film)
 *   - Hook 13 (0x604d2406): Combiner 36 Film grain + Combiner 11/12 Bloom/Halation/Clarity
 *   - Hook 14 (0x604aa016): Job ctor Hue/Vivid pre-cache & Soft Focus flag 0x80
 *   - Hook 15 (0x604ad9b7): Block 2 composable Grain + Soft Focus work-list
 *   - Hook 16 (0x6023fb30): Grain-aware Noise Filter override (Fine->Low, Film->Off)
 * ========================================================================== */
	.section .tier2, "ax"
	.balign	4

/* --------------------------------------------------------------------------
 * t2_name_len — measure printable ASCII look name in rec[48..59] (max 12 B),
 *               stopping at <0x20 or >0x7e, trimming trailing spaces.
 *   In:  a3 = &rec[48]
 *   Out: d3 = trimmed length (0..12)
 *   Clobbers: d0, a0. Preserves: d1, d2, a1, a2, a3.
 * -------------------------------------------------------------------------- */
t2_name_len:
	mov	a3,a0
	clr	d3
.Lnl_scan:
	cmp	12,d3
	bcc	.Lnl_trim
	movbu	(a0),d0
	cmp	0x20,d0
	bcs	.Lnl_trim
	cmp	0x7e,d0
	bhi	.Lnl_trim
	add	1,a0
	add	1,d3
	bra	.Lnl_scan
.Lnl_trim:
	cmp	0,d3
	beq	.Lnl_ret
	movbu	(-1,a0),d0
	cmp	0x20,d0
	bne	.Lnl_ret
	add	-1,a0
	add	-1,d3
	bra	.Lnl_trim
.Lnl_ret:
	ret	[],4

/* --------------------------------------------------------------------------
 * t2_ascii_to_u16 — widen d1 ASCII bytes at a1 into UTF-16LE halfwords at a0.
 *   In:  a1 = src ASCII, a0 = dst UTF-16LE, d1 = count (>= 0)
 *   Out: a0 advanced by 2*d1, a1 advanced by d1, d1 = 0.
 *   Clobbers: d0. Preserves: d2, d3, a2, a3.
 * -------------------------------------------------------------------------- */
	.balign	2
t2_ascii_to_u16:
	cmp	0,d1
	beq	.Lu16_ret
.Lu16_loop:
	movbu	(a1),d0
	movhu	d0,(a0)
	add	1,a1
	add	2,a0
	add	-1,d1
	bne	.Lu16_loop
.Lu16_ret:
	ret	[],4

	.balign	2
t2_memcpy:
	movbu	(a1),d0
	movbu	d0,(a0)
	add	1,a1
	add	1,a0
	add	-1,d1
	bne	t2_memcpy
	ret	[],4

	.balign	2
t2_vprop:
	add	-8,sp                        /* (0,sp) = calls ret PC, (4,sp) = obj */
	mov	a0,(4,sp)
	mov	(a0),a1
	mov	(4,a1),a1
	calls	(a1)
	mov	(4,sp),a0
	exthu	d0
	mov	(a0),a1
	mov	(16,a1),a1
	calls	(a1)
	add	8,sp
	ret	[],4

/* ==========================================================================
 * 8. exif_hook — entered via jmp from 0x60537de4 (7 B call 0x60076bc6).
 *    Stamps active Caduceus Colour OR B&W look name into JPEG/ORF EXIF:
 *      - ImageDescription (0x010E @ cap+1448, 32 B NUL-padded): "<name>"
 *      - UserComment      (0x9286 @ cap+2196, 117 B space-padded):
 *                         "Caduceus <name>" (leaves cap+2188..2195 intact)
 * ========================================================================== */
	.balign	2
exif_hook:
	mov	(8,sp),a1                    /* cap struct */
	movbu	(CAP_PIC_MODE,a1),d0         /* PictureMode (9 = Color Creator) */
	cmp	MODE_CC,d0
	bne	.Lex_stock

	movm	[d2,d3,a2,a3],(sp)
	add	-4,sp                        /* keep (0,sp) free for calls */
	mov	a1,a2                        /* a2 = cap */
	movbu	(CAP_CC_HUE,a2),d0           /* ColorCreatorHue (0..29) */
	movbu	(CAP_CC_VIVID,a2),d1         /* ColorCreatorVivid (-4..+3) */
	call	find_look,[],4               /* a1 = rec (or 0) */
	cmp	0,a1
	beq	.Lex_done

	mov	a1,a3
	add	48,a3                        /* a3 = &rec[48] */
	call	t2_name_len,[],4             /* d3 = trimmed len (0..12) */
	cmp	0,d3
	beq	.Lex_done

	/* ImageDescription (cap+1448, 32 B): copy d3 bytes, NUL-pad remainder */
	mov	a2,a0
	add	CAP_IMG_DESC,a0
	mov	a3,a1
	mov	d3,d1
	call	t2_memcpy,[],4
	mov	32,d1
	sub	d3,d1
	clr	d0
.Lex_id_pad:
	movbu	d0,(a0)
	add	1,a0
	add	-1,d1
	bne	.Lex_id_pad

	/* UserComment (cap+2196, 117 B): "Caduceus " (9 B) + name + spaces */
	mov	a2,a0
	add	CAP_USR_CMT,a0
	mov	ex_prefix,a1
	mov	9,d1
	call	t2_memcpy,[],4
	mov	a3,a1
	mov	d3,d1
	call	t2_memcpy,[],4

	mov	108,d1                       /* 117 - 9 - d3 */
	sub	d3,d1
	mov	0x20,d0
.Lex_uc_pad:
	movbu	d0,(a0)
	add	1,a0
	add	-1,d1
	bne	.Lex_uc_pad

.Lex_done:
	add	4,sp
	movm	(sp),[d2,d3,a2,a3]

.Lex_stock:
	mov	PROP_COPYRIGHT,d0
	call	t2_prop0,[],4
	jmp	EXIF_RESUME

/* ==========================================================================
 * 9. osd_name_hook — entered via jmp from 0x60bc57e0 (global OSD GetString).
 *    Replaces id 1270 ("Color Creator") and id 2323 ("@A07D@Color Creator")
 *    in SCP / Picture Mode menu with active Colour OR B&W look name.
 * ========================================================================== */
	.balign	2
osd_name_hook:
	mov	d0,d2                        /* stock 0x60bc57e0: save id in d2 */
	exthu	d0
	cmp	OSD_ID_CC,d0
	beq	.Losd_chk
	cmp	OSD_ID_ICON_CC,d0
	beq	.Losd_chk
.Losd_stock:
	movbu	(OSD_LANG_ADDR),d0           /* inline 0x60bc57f7 */
	jmp	OSD_STR_RESUME               /* 0x60bc57e6 */

.Losd_chk:
	mov	(BSS_PACK_PTR),a0
	cmp	0,a0
	beq	.Losd_stock                  /* zero calls during early boot */

	movm	[d3,a2,a3],(sp)
	add	-16,sp                       /* (0)ret (4)d1 (8)a1 (12)mdr */
	mov	d1,(4,sp)
	mov	a1,(8,sp)
	mov	mdr,d0
	mov	d0,(12,sp)

	mov	PROP_CC_HUE,d0               /* live ColorCreatorHue (0..29) */
	call	t2_prop0,[],4                /* preserves d2 (string_id) */
	mov	d0,a3                        /* save hue in a3 */
	mov	PROP_CC_VIVID,d0             /* live ColorCreatorVivid (-4..+3) */
	call	t2_prop0,[],4
	mov	d0,d1                        /* d1 = vivid */
	mov	a3,d0                        /* d0 = hue */
	call	find_look,[],4               /* a0 = P, a1 = rec (or 0) */
	cmp	0,a1
	beq	.Losd_fallback

	mov	a0,a2                        /* a2 = P (heap base) */
	mov	a1,a3
	add	48,a3                        /* a3 = &rec[48] */
	call	t2_name_len,[],4             /* d3 = trimmed len (0..12) */
	cmp	0,d3
	beq	.Losd_fallback

	mov	d2,d0
	exthu	d0
	cmp	OSD_ID_ICON_CC,d0
	beq	.Losd_icon

	/* id 1270: "<name>\0" at P+6160 */
	add	OSD_BUF_CC,a2
	mov	a2,a0
	mov	a3,a1
	mov	d3,d1
	call	t2_ascii_to_u16,[],4
	bra	.Losd_term

.Losd_icon:
	/* id 2323: "@A07D@<name>\0" at P+6256 */
	add	OSD_BUF_ICON,a2
	mov	a2,a0
	mov	osd_icon_pfx,a1
	mov	6,d1
	call	t2_ascii_to_u16,[],4
	mov	a3,a1
	mov	d3,d1
	call	t2_ascii_to_u16,[],4

.Losd_term:
	clr	d0
	movhu	d0,(a0)                      /* UTF-16LE NUL terminator */
	mov	a2,a0                        /* return wchar* in a0 */
	bra	.Losd_exit
.Losd_fallback:
	mov	0,a0
.Losd_exit:
	mov	(12,sp),d0
	mov	d0,mdr
	mov	(8,sp),a1
	mov	(4,sp),d1
	add	16,sp
	movm	(sp),[d3,a2,a3]
	cmp	0,a0
	beq	.Losd_stock
	ret	[d2],8                       /* exit 0x60bc57e0 directly */

/* ==========================================================================
 * 9b. cc_wheel_hook — entered via jmp from 0x60c77556 (6 B) inside Screen 129
 *     Color Creator wheel controller updater 0x60c77482.
 *     Reads live Hue (*(a3-12)) and live Vivid (*(a3-8)):
 *       - Colour look (vivid != -4, 1..29): "NN: <name>"
 *       - B&W look    (vivid == -4, 1..10): "BW NN: <name>"
 *       - B&W OOB     (vivid == -4, 11..29): "BW: Slots 01-10"
 *       - Slot 0 / no LOOKS.BIN: stock kind=4 id=1259 ("Quit @A025@")
 *     Preserves caller's d3 & frame [d2,a2,a3],24.
 * ========================================================================== */
	.balign	2
cc_wheel_hook:
	mov	(BSS_PACK_PTR),a0
	cmp	0,a0
	beq	.Lwh_stock                   /* fast path if no LOOKS.BIN */

	/* Read live Hue (0..29) from *(obj+24) = *(a3-12) */
	mov	(-12,a3),a0
	cmp	0,a0
	beq	.Lwh_stock
	call	t2_vprop,[],4
	mov	d0,d2                        /* d2 = live Hue (0..29) */
	cmp	0,d2
	beq	.Lwh_stock                   /* Slot 0 -> stock "Quit @A025@" */

	/* Read live Vivid (-4..+3) from *(obj+28) = *(a3-8) */
	clr	d1
	mov	(-8,a3),a0
	cmp	0,a0
	beq	.Lwh_got_viv
	call	t2_vprop,[],4
	mov	d0,d1
.Lwh_got_viv:
	extb	d1
	mov	d1,a2                        /* a2 = live Vivid (-4..+3) */
	mov	d2,d0
	call	find_look,[],4               /* a1 = rec (or 0) */
	cmp	0,a1
	bne	.Lwh_have_rec
	/* If Vivid == -4 and hue 11..29 -> show "BW: Slots 01-10" hint */
	cmp	BW_VIVID_KEY,a2
	bne	.Lwh_stock
	mov	a3,a0
	add	8,a0
	mov	wh_bw_hint,a1
	mov	15,d1
	call	t2_ascii_to_u16,[],4
.Lwh_finish:
	clr	d0
	movhu	d0,(a0)
	mov	5,d0
	movhu	d0,(a3)
	mov	2,d0
	movhu	d0,(6,a3)
	ret	[d2,a2,a3],24

.Lwh_have_rec:
	movm	[d3],(sp)                    /* preserve caller's d3! */
	add	-4,sp
	mov	a3,a2                        /* a2 = &msg[4] (74-byte label) */
	mov	a1,a3
	add	48,a3                        /* a3 = &rec[48] */
	call	t2_name_len,[],4             /* d3 = trimmed len (0..12) */
	cmp	0,d3
	beq	.Lwh_restore_stock

	mov	a2,a0
	add	8,a0                         /* a0 = dst = label + 8 */
	/* Prepend "BW " if mono look (rec[45] == 1) */
	movbu	(-3,a3),d0                   /* rec[48 - 3] = rec[45] = class */
	cmp	1,d0
	bne	.Lwh_no_bw_pfx
	mov	wh_bw_pfx,a1
	mov	3,d1
	call	t2_ascii_to_u16,[],4
.Lwh_no_bw_pfx:
	clr	d0                           /* d0 = tens digit (0..2) */
.Lwh_tens:
	cmp	10,d2
	blt	.Lwh_dig
	add	-10,d2
	inc	d0
	bra	.Lwh_tens
.Lwh_dig:
	add	48,d0                        /* '0' + tens */
	movhu	d0,(a0)
	add	48,d2                        /* '0' + ones */
	movhu	d2,(2,a0)
	mov	58,d0                        /* ':' */
	movhu	d0,(4,a0)
	mov	32,d0                        /* ' ' */
	movhu	d0,(6,a0)
	add	8,a0

	mov	a3,a1                        /* &rec[48] */
	mov	d3,d1                        /* name_len (1..12) */
	call	t2_ascii_to_u16,[],4
	mov	a2,a3                        /* a3 = &msg[4] */
	add	4,sp
	movm	(sp),[d3]
	bra	.Lwh_finish

.Lwh_restore_stock:
	mov	a2,a3
	add	4,sp
	movm	(sp),[d3]
.Lwh_stock:
	mov	WHEEL_STOCK_ID,d0
	movhu	d0,(4,a3)
	mov	4,d0
	movhu	d0,(a3)
	mov	2,d0
	movhu	d0,(6,a3)
	ret	[d2,a2,a3],24

/* ==========================================================================
 * 10. gr_alloc_hook — entered via jmp from 0x604ae733 (8 B).
 *     Enables stock Grainy Film 0x8001 tile allocation (job+13732) for Color
 *     Creator (mode 9) Colour OR B&W looks with rec[24] in {1 Fine, 2 Film}.
 * ========================================================================== */
	.balign	2
gr_alloc_hook:
	cmp	MODE_GRAIN1,d0
	beq	.Lga_hit
	cmp	MODE_CC,d0
	bne	.Lga_next
	mov	(4,sp),a0                    /* job */
	add	-4,sp
	call	t2_job_grain,[],4
	add	4,sp
	cmp	0,d0
	beq	.Lga_miss
.Lga_hit:
	jmp	GR_ALLOC_HIT                 /* 0x604ae74e */
.Lga_miss:
	mov	MODE_CC,d0
.Lga_next:
	jmp	GR_ALLOC_NEXT                /* 0x604ae73b */

/* ==========================================================================
 * 15. gr_wl2_hook — entered via jmp from 0x604ad9b7 (8 B, Block 2 composable
 *     path, taken when job flag 0x80 Soft Focus / Bloom / Clarity is set!).
 * ========================================================================== */
	.balign	2
gr_wl2_hook:
	cmp	MODE_CC,d1
	bne	.Lgwl2_stock
	add	-4,sp
	call	t2_job_grain,[],4            /* a0 = job */
	add	4,sp
	cmp	0,d0
	beq	.Lgwl2_default
	jmp	GR_WL2_HIT                   /* 0x604ada02 -> 0x604ade1a -> 0x604adf31 */
.Lgwl2_stock:
	cmp	MODE_GRAIN1,d1
	bcc	.Lgwl2_hash
.Lgwl2_default:
	jmp	GR_WL2_DEFAULT               /* 0x604addd3 -> 0x604adf31 */
.Lgwl2_hash:
	jmp	GR_WL2_HASH                  /* 0x604ad9c2 */

/* ==========================================================================
 * 14. job_init_hook — entered via jmp from 0x604a9ff7 (9 B) inside job ctor.
 *     Entry: a3 = job, a2 = job+12 (category byte), (16,sp) = &job[12192].
 *     Stock skips 0x604aa000..0x604aa185 whenever job[12] != 1, and wl_wrap /
 *     alloc_wrap / free_wrap all gate the Art/Grain/SoftFocus pipeline on
 *     job[12] == 1. When Color Creator (mode 9) has Grain or Bloom/Halation/
 *     Clarity active, promote job[12] = 1, pre-cache Hue/Vivid into job+5718/
 *     5719, set job+16 bit 0x80 if Bloom/Halation/Clarity, and resume at
 *     0x604aa116 (so the stock thumbnail guard clears 0x80 on thumbnails!).
 * ========================================================================== */
	.balign	2
job_init_hook:
	movbu	(a2),d0                      /* stock 0x604a9ff7: job[12] == 1? */
	cmp	1,d0
	beq	.Lji_art_enter
	mov	(16,sp),a0                   /* &job[12192] */
	mov	(a0),d0                      /* packed mode */
	cmp	MODE_CC,d0
	bne	.Lji_skip
	mov	(BSS_PACK_PTR),a0
	cmp	0,a0
	beq	.Lji_skip
	movhu	(SDRAM_POOL_MODE),d0         /* 0xa1c2baec: 196 MB Art pool active? */
	cmp	1,d0
	bne	.Lji_skip                    /* fail-safe: never OOM/stall if pool != 1 */

	mov	PROP_CC_HUE,d0
	call	t2_prop0,[],4
	movbu	d0,(JOB_CC_HUE,a3)
	mov	PROP_CC_VIVID,d0
	call	t2_prop0,[],4
	movbu	d0,(JOB_CC_VIVID,a3)

	mov	d0,d1                        /* d1 = vivid */
	movbu	(JOB_CC_HUE,a3),d0           /* d0 = hue */
	call	find_look,[],4
	cmp	0,a1
	beq	.Lji_skip

	clr	d2                           /* d2 = 0x80 if Bloom/Halation/Clarity */
	movbu	(45,a1),d0                   /* Bloom/Halation/Clarity: colour only */
	cmp	0,d0
	bne	.Lji_chk_gr
	movbu	(28,a1),d0                   /* effect_id: 1, 2, or 3 */
	add	-1,d0
	cmp	3,d0
	bcc	.Lji_chk_gr
	movbu	(29,a1),d0                   /* effect_strength: 1..5 */
	add	-1,d0
	cmp	5,d0
	bcc	.Lji_chk_gr
	mov	128,d2
.Lji_chk_gr:
	cmp	0,d2
	bne	.Lji_promote
	mov	a3,a0                        /* grain-only: full-res stills only (never LV!) */
	call	t2_job_grain,[],4
	cmp	0,d0
	beq	.Lji_skip                    /* clean or LV/thumb -> keep job[12]=0! */
.Lji_promote:
	mov	1,d0
	movbu	d0,(a2)                      /* promote job[12] = 1 */
	mov	16,a2
	add	a3,a2                        /* a2 = job+16 (expected by 0x604aa116) */
	mov	(a2),d0
	and	-393345,d0                   /* clear 0x40000 | 0x20000 | 0x80 */
	or	d2,d0                        /* set 0x80 if Bloom/Halation/Clarity */
	mov	d0,(a2)
	jmp	JOB_INIT_DONE                /* 0x604aa116 (thumbnail guard!) */
.Lji_art_enter:
	jmp	JOB_INIT_ART_ENTER           /* 0x604aa000 */
.Lji_skip:
	jmp	JOB_INIT_SKIP                /* 0x604aa186 */

/* Shared REQ -> look lookup supporting both kind 0 (REQ+1074/1075) and
 * kind 3 (REQ+572 == REQ-168 -> job = REQ-12228 -> job+5718/5719).
 * In: a0 = REQ. Out: a1 = rec (or 0). Preserves d2, d3, a2, a3. */
	.balign	2
t2_req_look:
	movbu	(16,a0),d0
	cmp	0,d0
	beq	.Lrl_k0
	cmp	3,d0
	bne	.Lrl_none
	mov	(REQ_JOB_PTR_OFF,a0),d0      /* REQ+572 == job+12060 == REQ-168? */
	mov	a0,a1
	add	-168,a1
	cmp	a1,d0
	bne	.Lrl_none
	add	-REQ_IN_JOB,a0               /* a0 = job */
	movbu	(JOB_CC_HUE,a0),d0
	movbu	(JOB_CC_VIVID,a0),d1
	jmp	find_look                    /* tail-call leaf (ret [],4) */
.Lrl_k0:
	movbu	(REQ_CC_HUE,a0),d0
	movbu	(REQ_CC_VIVID,a0),d1
	jmp	find_look
.Lrl_none:
	mov	0,a1
	ret	[],4

/* ==========================================================================
 * 12. gr_sel_hook — entered via jmp from 0x604e35d3 (8 B).
 *     On mode == 9 grain pass (REQ+12 == 256, kind 0 or kind 3), returns:
 *       - combiner 35 (stock colour-preserving Y_gain = 256) for Fine (1)
 *       - combiner 36 (our colour-preserving   Y_gain = 512) for Film (2)
 * ========================================================================== */
	.balign	2
gr_sel_hook:
	cmp	MODE_GRAIN1,d0
	beq	.Lgs_stock_grain
	cmp	MODE_CC,d0
	bne	.Lgs_next
	mov	(a2),a0                      /* REQ */
	movhu	(12,a0),d0                   /* stage */
	cmp	256,d0
	bne	.Lgs_miss
	movbu	(16,a0),d0                   /* kind == 0 && REQ+1070 == 2 -> 0 */
	cmp	0,d0
	bne	.Lgs_lookup
	movbu	(1070,a0),d0
	cmp	2,d0
	beq	.Lgs_zero
.Lgs_lookup:
	add	-4,sp
	call	t2_req_look,[],4             /* preserves a2; a1 = rec */
	add	4,sp
	cmp	0,a1
	beq	.Lgs_miss
	movbu	(24,a1),d0                   /* rec[24]: 1=Fine, 2=Film */
	cmp	1,d0
	beq	.Lgs_fine
	cmp	2,d0
	beq	.Lgs_film
.Lgs_miss:
	mov	MODE_CC,d0
.Lgs_next:
	jmp	GR_SEL_NEXT                  /* 0x604e35db */
.Lgs_stock_grain:
	jmp	GR_SEL_STOCK                 /* 0x604e3611 */
.Lgs_zero:
	jmp	GR_SEL_ZERO                  /* 0x604e3776 */
.Lgs_fine:
	mov	35,d0
	ret	[a2],8
.Lgs_film:
	mov	36,d0
	ret	[a2],8

/* ==========================================================================
 * 13. gr_comb_hook — entered via jmp from 0x604d2406 (8 B).
 *     Handles:
 *       - Combiner 36: Film Grain (colour-preserving, Y_gain = 512)
 *       - Combiner 11 (stills) & 12 (LV/small) on mode == 9:
 *           * effect_id 1 (Bloom) & 2 (Red Halation) + bloom_tint 0..4
 *           * effect_id 3 (Clarity unsharp mask on comb 11, neutral on comb 12)
 *     Entry: d0 = comb_id, a2 = ctx, d3 = 1024, frame [d2,d3,a2,a3],20.
 * ========================================================================== */
	.balign	2
gr_comb_hook:
	extbu	d0
	cmp	36,d0
	beq	.Lgc_film_grain
	cmp	11,d0
	beq	.Lgc_bloom_chk
	cmp	12,d0
	beq	.Lgc_bloom_chk
.Lgc_stock:
	cmp	1,d0
	bge	.Lgc_range
	jmp	GR_COMB_DEFAULT              /* 0x604d2b33 */
.Lgc_range:
	jmp	GR_COMB_RANGE                /* 0x604d240e */

.Lgc_film_grain:
	mov	(8,a2),d0
	mov	6056,a2
	add	d0,a2
	mov	a2,a0
	call	GR_COMB_INIT,[d2,d3],8       /* 0x604d20e2 (preserves d3 = 1024) */
	mov	0x00022011,d0                /* Y = add(A,B), Cb = A, Cr = A     */
	mov	d0,(4,a2)
	mov	0x002a0000,d0
	mov	d0,(64,a2)
	mov	0x04000400,d1                /* Input A: Y=1024, Cb=1024 (full!) */
	mov	d1,(68,a2)
	mov	d3,(72,a2)                   /* Input A: Cr=1024 (full colour!)  */
	mov	d0,(108,a2)
	mov	0x0000ffe6,d0                /* Input B: Y_pre = -26 (-mean)     */
	mov	d0,(100,a2)
	mov	0xff80ffe6,d0                /* Input B: Y_min = -26             */
	mov	d0,(124,a2)
	mov	GRAIN_FILM_GAIN,d0           /* Input B: Y_gain = 512, Cb = 0    */
	mov	d0,(112,a2)
	jmp	GR_COMB_TAIL                 /* 0x604d2b2d: Cr_gainB=0 & return  */

/* --- Combiner 11/12 Bloom / Red Halation / Clarity on mode == 9 --- */
.Lgc_bloom_chk:
	mov	d0,d2                        /* d2 = comb_id (11 or 12) */
	mov	(48,a2),d0                   /* ctx->mode */
	cmp	MODE_CC,d0
	bne	.Lgc_bloom_stock
	mov	(4,a2),a0                    /* a0 = REQ */
	call	t2_req_look,[],4             /* a1 = rec (preserves d2,d3,a2) */
	cmp	0,a1
	beq	.Lgc_bloom_stock
	movbu	(45,a1),d0                   /* colour looks only */
	cmp	0,d0
	bne	.Lgc_bloom_stock
	movbu	(29,a1),d0                   /* strength 1..5 -> idx 0..4 */
	add	-1,d0
	cmp	5,d0
	bcc	.Lgc_bloom_stock
	mov	d0,a3                        /* a3 = strength idx (0..4) */
	movbu	(28,a1),d0                   /* effect_id: 1, 2, or 3 */
	cmp	3,d0
	beq	.Lgc_clarity
	cmp	1,d0
	beq	.Lgc_bloom
	cmp	2,d0
	bne	.Lgc_bloom_stock

.Lgc_bloom:
	/* Bloom (1) / Halation (2): w = bloom_w[s], b = 1024 - w */
	mov	a3,d1
	add	d1,d1
	mov	t2_bloom_w,a0
	movhu	(d1,a0),d1                   /* d1 = w */
	add	-20,sp                       /* (0)ret (4)sYC (8)sCr (12)bYC (16)bCr */
	mov	1024,d0
	sub	d1,d0                        /* d0 = b = 1024 - w */
	/* Determine tint (0=neutral, 1=red, 2=amber, 3=warm, 4=cool) */
	movbu	(47,a1),d3                   /* rec[47] = bloom_tint */
	mov	d3,a3
	movbu	(28,a1),d3                   /* effect_id */
	cmp	2,d3
	bne	.Lgc_tint_chk
	cmp	0,a3
	bne	.Lgc_tint_chk
	mov	1,a3                         /* legacy effect 2 -> red tint */
.Lgc_tint_chk:
	mov	a3,d3
	add	-1,d3
	cmp	4,d3
	bcc	.Lgc_neutral_pack            /* tint == 0 or >= 5 -> neutral */

	/* Tinted bloom: B_c = min(k_c * b >> 3, 1024), A_c = 1024 - B_c */
	add	d3,d3                        /* 2 * (tint - 1) */
	mov	t2_tint_k,a1
	add	d3,a1                        /* a1 = &[kcb, kcr] */
	mov	d1,(4,sp)                    /* temp save w */
	mov	d0,(12,sp)                   /* temp save b */

	/* Cr channel */
	movbu	(1,a1),d1                    /* kcr */
	mul	d0,d1                        /* d1 = kcr * b */
	lsr	3,d1
	cmp	1024,d1
	bls	1f
	mov	1024,d1
1:
	mov	d1,(16,sp)                   /* blur_Cr = B_Cr */
	mov	1024,d3
	sub	d1,d3
	mov	d3,(8,sp)                    /* sharp_Cr = 1024 - B_Cr */

	/* Cb channel */
	movbu	(a1),d1                      /* kcb */
	mul	d0,d1                        /* d1 = kcb * b */
	lsr	3,d1
	cmp	1024,d1
	bls	2f
	mov	1024,d1
2:
	mov	d1,d3
	asl	16,d3
	or	d0,d3                        /* blur_YC = (B_Cb << 16) | b */
	mov	d3,(12,sp)
	mov	1024,d3
	sub	d1,d3                        /* A_Cb = 1024 - B_Cb */
	asl	16,d3
	mov	(4,sp),d1                    /* w */
	or	d1,d3                        /* sharp_YC = (A_Cb << 16) | w */
	mov	d3,(4,sp)
	bra	.Lgc_emit

.Lgc_clarity:
	add	-20,sp
	cmp	11,d2
	bne	.Lgc_cl_neutral              /* comb 12 (LV/small): neutral A=0, B=1024 */
	mov	a3,d1
	add	d1,d1
	mov	t2_clarity_w,a0
	movhu	(d1,a0),d1                   /* d1 = w (> 1024) */
	mov	1024,d0
	sub	d1,d0                        /* d0 = b = 1024 - w (< 0 signed!) */
	bra	.Lgc_neutral_pack
.Lgc_cl_neutral:
	mov	1024,d1                      /* sharp = 1024 */
	clr	d0                           /* blur  = 0    */

.Lgc_neutral_pack:
	/* d1 = sharp w (s32), d0 = blur b (s32, may be negative for Clarity!) */
	mov	d1,(8,sp)                    /* sharp_Cr = w */
	mov	d0,(16,sp)                   /* blur_Cr  = b */
	exthu	d1
	mov	d1,d3
	asl	16,d3
	or	d1,d3
	mov	d3,(4,sp)                    /* sharp_YC = (w<<16) | (w&ffff) */
	exthu	d0
	mov	d0,d3
	asl	16,d3
	or	d0,d3
	mov	d3,(12,sp)                   /* blur_YC  = (b<<16) | (b&ffff) */

.Lgc_emit:
	mov	(8,a2),d0                    /* G */
	mov	6056,a2
	add	d0,a2                        /* a2 = bank = G + 6056 */
	mov	a2,a0
	call	GR_COMB_INIT,[d2,d3],8       /* preserves d2 (comb 11/12) */
	mov	0x0eee0001,d0                /* YCbCr weighted blend A*w + B*b */
	mov	d0,(4,a2)
	mov	0x002a0000,d0
	mov	d0,(64,a2)
	mov	d0,(108,a2)
	cmp	11,d2
	bne	.Lgc_emit12
	/* Combiner 11 (stills): Port A = sharp, Port B = blur */
	mov	(4,sp),d0
	mov	d0,(68,a2)
	mov	(8,sp),d0
	mov	d0,(72,a2)
	mov	(12,sp),d0
	mov	d0,(112,a2)
	mov	(16,sp),d0
	mov	d0,(116,a2)
	bra	.Lgc_bloom_ret
.Lgc_emit12:
	/* Combiner 12 (LV/small): Port A = blur, Port B = sharp */
	mov	(12,sp),d0
	mov	d0,(68,a2)
	mov	(16,sp),d0
	mov	d0,(72,a2)
	mov	(4,sp),d0
	mov	d0,(112,a2)
	mov	(8,sp),d0
	mov	d0,(116,a2)
.Lgc_bloom_ret:
	add	20,sp
	ret	[d2,d3,a2,a3],20

.Lgc_bloom_stock:
	mov	d2,d0                        /* restore comb_id (11 or 12) */
	bra	.Lgc_stock

/* Tier 2 read-only tables & ASCII templates */
	.balign	2
t2_clarity_w:
	.hword	1100, 1180, 1260, 1340, 1420 /* Caduceus Clarity strength 1..5 */
ex_prefix:
	.ascii	"Caduceus "                  /* 9 B */
osd_icon_pfx:
	.ascii	"@A07D@"                     /* 6 B */
wh_bw_pfx:
	.ascii	"BW "                        /* 3 B */
wh_bw_hint:
	.ascii	"BW: Slots 01-10"            /* 15 B */

	.balign	4
tier2_end:

/* ==========================================================================
 * TIER 2B SECTION (.tier2b @ 0x61123ea0..0x61124000, 352 B verified 0xFF
 * tail of sec5, zero references in E-M5 II 4.1, loaded at boot by c_start).
 *   - cc_mtx_mono : B&W linear-RGB channel mixer (N = W_mono * M)
 *   - nr_get_hook : Grain-aware Noise Filter override (0x6023fb30)
 * ========================================================================== */
	.section .tier2b, "ax"
	.balign	4

cc_mtx_mono:
	/* Read [wR, wG, wB] from rec[0..2]; fallback to Rec.601 [38, 76, 14] */
	movbu	(a1),d0
	movbu	(1,a1),d1
	movbu	(2,a1),d2
	mov	d0,d3
	add	d1,d3
	add	d2,d3
	cmp	128,d3
	beq	.Lmm_w_ok
	mov	38,d0
	mov	76,d1
	mov	14,d2
.Lmm_w_ok:
	movbu	d0,(4,sp)                    /* wR */
	movbu	d1,(5,sp)                    /* wG */
	movbu	d2,(6,sp)                    /* wB */

	/* Unpack 5 words at O+88 into M[9] at (12,sp)..(28,sp) */
	mov	(12,a2),a1
	add	OUT_MTX_OFF,a1
	mov	a1,(8,sp)
	mov	sp,a0
	add	12,a0
	mov	4,d2
.Lmm_unp:
	mov	(a1),d0
	movhu	d0,(a0)
	lsr	16,d0
	movhu	d0,(2,a0)
	add	4,a1
	add	4,a0
	add	-1,d2
	bne	.Lmm_unp
	mov	(a1),d0
	movhu	d0,(a0)

	/* Compute N_0 (col 0) and N_1 (col 1), rounded & forced even */
	mov	sp,a3
	add	12,a3                        /* a3 = &M[0,0] */
	clr	d3                           /* col index: 0 then 1 */
.Lmm_col:
	movbu	(4,sp),d0                    /* wR */
	movhu	(a3),d1                      /* M[0,j] */
	exth	d1
	mul	d0,d1
	mov	d1,d2                        /* acc = wR * M[0,j] */
	movbu	(5,sp),d0                    /* wG */
	movhu	(6,a3),d1                    /* M[1,j] */
	exth	d1
	mul	d0,d1
	add	d1,d2
	movbu	(6,sp),d0                    /* wB */
	movhu	(12,a3),d1                   /* M[2,j] */
	exth	d1
	mul	d0,d1
	add	d1,d2
	add	64,d2
	asr	7,d2
	and	-2,d2                        /* force even -> bit-identical rows */
	cmp	0,d3
	bne	.Lmm_col1
	mov	d2,a2                        /* save N_0 in a2 */
	add	2,a3                         /* advance a3 -> &M[0,1] */
	mov	1,d3
	bra	.Lmm_col
.Lmm_col1:
	mov	128,d0
	mov	a2,d1
	sub	d1,d0
	sub	d2,d0                        /* d0 = N_2 */
	mov	sp,a0
	add	32,a0
	mov	3,d3
.Lmm_rep:
	movhu	d1,(a0)                      /* N_0 */
	movhu	d2,(2,a0)                    /* N_1 */
	movhu	d0,(4,a0)                    /* N_2 */
	add	6,a0
	add	-1,d3
	bne	.Lmm_rep
	jmp	cc_mtx_pack

	.balign	2
nr_get_hook:
	mov	(BSS_PACK_PTR),a0
	cmp	0,a0
	beq	.Lnr_stock

	mov	PROP_PIC_MODE,d0
	call	t2_prop0,[],4
	cmp	6,d0
	bne	.Lnr_chk_mode
	mov	PROP_PIC_MODE2,d0
	call	t2_prop0,[],4
.Lnr_chk_mode:
	cmp	MODE_CC,d0
	bne	.Lnr_stock

	movm	[a2],(sp)
	add	-4,sp
	mov	PROP_CC_HUE,d0
	call	t2_prop0,[],4
	mov	d0,a2
	mov	PROP_CC_VIVID,d0
	call	t2_prop0,[],4
	mov	d0,d1
	mov	a2,d0
	call	find_look,[],4
	add	4,sp
	movm	(sp),[a2]
	cmp	0,a1
	beq	.Lnr_stock
	movbu	(24,a1),d0                   /* rec[24]: 1=Fine, 2=Film */
	cmp	1,d0
	beq	.Lnr_low
	cmp	2,d0
	beq	.Lnr_off
.Lnr_stock:
	mov	PROP_NOISE_FILT,d0
	call	t2_prop0,[],4
	jmp	NR_GET_RESUME                /* 0x6023fb37 */
.Lnr_low:
	mov	-1,d0                        /* NR Low */
	jmp	NR_GET_RESUME
.Lnr_off:
	mov	-2,d0                        /* NR Off */
	jmp	NR_GET_RESUME

	.balign	2
gr_wl_hook:
	cmp	MODE_CC,d1
	bne	.Lgwl_stock
	add	-4,sp
	call	t2_job_grain,[],4            /* a0 = job */
	add	4,sp
	cmp	0,d0
	beq	.Lgwl_default
	jmp	GR_WL_HIT                    /* 0x604ad651 */
.Lgwl_stock:
	cmp	MODE_GRAIN1,d1
	bcc	.Lgwl_hash
.Lgwl_default:
	jmp	GR_WL_DEFAULT                /* 0x604ad9a5 */
.Lgwl_hash:
	jmp	GR_WL_HASH                   /* 0x604ad610 */

t2_tint_k:
	.byte	 4, 28                       /* 1: Red halation (0.5 / 3.5) */
	.byte	16, 24                       /* 2: Amber        (2.0 / 3.0) */
	.byte	10, 16                       /* 3: Warm         (1.25 / 2.0) */
	.byte	24,  6                       /* 4: Cool         (3.0 / 0.75) */

	.balign	4
tier2b_end:

/* ==========================================================================
 * .plug — SD-card plugin layer (E-M5 II 4.1), modelled on upstream
 * caduceus-ep7 patches/plugin_loader (E-P7) and notes/22.
 *
 * Static code only: nothing here ever stores into the loaded image (the
 * upstream E-P7 test 7a lesson). Runtime state lives in the LOOKS heap block
 * P (uncached scheap_phyalloc, 8192 B, bytes 7040.. unused by the port):
 *   P+8160 u32 'E11T'  plugin load attempted this power-on
 *   P+8164 u32 B       plugin block (uncached)
 *   P+8168 u32 'E11K'  plugin accepted (written last)
 *
 * pl_post  <- hls_hook's resume `jmp` (every HLS event). On the first
 *             half-press with a published LOOKS pack P and no attempt yet:
 *             scheap_phyalloc(8192) = B, read C:\E118MOD\PLUGIN.BIN, check
 *             size / magic / ABI+flags / fw id / size field / CRC-32, then
 *             (ABI v2, notes/35 §4) the handler table: init offset in
 *             [64, size), count <= 16, table inside [64, size), every entry
 *             fn inside [64, size). Then init(a0 = pl_api, d0 = B) through
 *             the CACHED alias B - 0x40000000 + init_off. d0 == 0 accepts.
 *             From the init call on, B is never freed (it has been code).
 *             Any earlier failure frees B. Then resumes stock at HLS_RESUME
 *             with d0 = event.
 *
 * pl_dispatch <- dispatcher stubs (L6j: the GUI filter site; entered with
 *             `call`, ret PC at (sp)). In: d0 = event, d1 = P. Reads B from
 *             P+8164, walks the v2 handler table (first event match wins)
 *             and calls fn(a0 = pl_api, d0 = event, d1 = P) through the
 *             cached alias. Preserves d2, d3, a2, a3 and SP; returns with
 *             d0 = event. No plugin block, no match: silent return. New
 *             events = new table entries in PLUGIN.BIN, no firmware edit.
 *
 * PLUGIN.BIN (LE, ABI v2 — notes/35 §4): +0 "E118" +4 crc32(zlib) of
 *   [8..size) +8 u16 abi=2 +10 u16 flags=0 +12 fwid 0x11800401 +16 u32 size
 *   +20 u32 code_offset (first plugin code; 0 = file start + 64)
 *   +24 u32 handler_count (<= 16) +28 u32 handler_table_off (12-B entries
 *   {u32 event, u32 fn, u32 flags}; fn = file offset) +32 u32 init (file
 *   offset of init).
 * ========================================================================== */
	.equ	PL_TRY_OFF,      8160
	.equ	PL_B_OFF,        8164
	.equ	PL_READY_OFF,    8168
	.equ	PL_TRY_MAGIC,    0x54313145  /* "E11T" */
	.equ	PL_READY_MAGIC,  0x4b313145  /* "E11K" */
	.equ	PLUGIN_MAGIC,    0x38313145  /* "E118" */
	.equ	PLUGIN_ABI_FLAGS, 0x00000002 /* u16 abi 2, u16 flags 0 */
	.equ	PLUGIN_FWID,     0x11800401
	.equ	PLUGIN_MIN_SZ,   34
	.equ	PLUGIN_BUF_SZ,   8192        /* the phyalloc size LOOKS uses live */
	.equ	PLUGIN_CACHED,   0xc0000000  /* + B: uncached -> cached alias */
	.equ	PLUGIN_MIN_CODE, 64          /* v2: header is 64 B; code/table >= 64 */
	.equ	PL_MAX_HANDLERS, 16          /* v2 table cap (notes/35 §8: decided) */

	.section .plug,"ax"
	.global	pl_post, pl_load_plugin, pl_dispatch, pl_api, api_prop_get, api_alloc, plug_end
pl_post:
	cmp	EVENT_HALFPRESS,d0
	bne	.Lpp_out
	mov	(BSS_PACK_PTR),a0            /* P (uncached) or 0 */
	cmp	0,a0
	beq	.Lpp_out
	mov	(PL_TRY_OFF,a0),d1
	cmp	PL_TRY_MAGIC,d1
	beq	.Lpp_out                     /* attempted already */
	mov	PL_TRY_MAGIC,d1
	mov	d1,(PL_TRY_OFF,a0)           /* heap store, not image */
	add	-8,sp
	mov	d0,(4,sp)                    /* keep (0,sp) for call ret PC */
	call	pl_load_plugin,[d2,d3,a2,a3],0x20
	mov	(4,sp),d0
	add	8,sp
.Lpp_out:
	jmp	HLS_RESUME

/* pl_load_plugin — In: a0 = P.
 * Frame 0x20: (28)d2 (24)d3 (20)a2 (16)a3 (12)size_lo (8)size_hi/P (4)B (0)ret */
pl_load_plugin:
	mov	a0,a2                        /* a2 = P (FSIZE keeps a2) */
	mov	plugin_path,a0
	mov	sp,a1
	add	8,a1                         /* &size_hi */
	mov	a1,d0
	add	4,d0                         /* &size_lo */
	call	FILEIF_FSIZE,[d2,d3,a2,a3],0x2c
	cmp	0,d0
	bne	.Lpl_ret
	mov	(8,sp),d0
	cmp	0,d0
	bne	.Lpl_ret
	mov	a2,(8,sp)                    /* spill P (fopen keeps nothing) */
	mov	(12,sp),d2                   /* d2 = size */
	cmp	PLUGIN_MIN_SZ,d2
	bcs	.Lpl_ret
	cmp	PLUGIN_BUF_SZ,d2
	bhi	.Lpl_ret

	mov	PLUGIN_BUF_SZ,d0
	call	SCHEAP_PHYALLOC,[],4         /* a0 = uncached B */
	cmp	0,a0
	beq	.Lpl_ret
	mov	a0,(4,sp)

	mov	plugin_path,a0
	mov	mode_r,a1
	call	FILEIF_FOPEN,[],4
	mov	a0,a3                        /* a3 = fp */
	mov	(4,sp),a2                    /* a2 = B  */
	mov	(12,sp),d2
	cmp	0,a3
	beq	.Lpl_free

	mov	a2,a0
	mov	1,d0
	mov	d2,d1
	mov	a3,a1
	call	FILEIF_FREAD,[d2,d3,a2,a3],0x18
	cmp	d2,d0
	bne	.Lpl_close
	mov	a3,a0
	call	FILEIF_FCLOSE,[d2,a2,a3],0x10

	mov	(a2),d0
	cmp	PLUGIN_MAGIC,d0
	bne	.Lpl_free
	mov	(8,a2),d0
	cmp	PLUGIN_ABI_FLAGS,d0
	bne	.Lpl_free
	mov	(12,a2),d0
	cmp	PLUGIN_FWID,d0
	bne	.Lpl_free
	mov	(16,a2),d0
	cmp	d2,d0
	bne	.Lpl_free

	mov	0xffffffff,d0                /* CRC-32 of [8..size) */
	mov	a2,a0
	add	8,a0
	mov	d2,d1
	add	-8,d1
	call	crc32_upd,[d2,d3,a2],0x0c
	mov	0xffffffff,d1
	xor	d1,d0
	mov	(4,a2),d1
	cmp	d1,d0
	bne	.Lpl_free

	/* ABI v2 (notes/35 §4): init offset, handler table bounds. All offsets
	   are file offsets and must land in [64, size); fail-closed like above. */
	mov	(32,a2),d1                   /* init */
	cmp	PLUGIN_MIN_CODE,d1
	bcs	.Lpl_free
	mov	d2,d3
	add	-1,d3
	cmp	d3,d1
	bhi	.Lpl_free                    /* init >= size */
	mov	(24,a2),d1                   /* handler count */
	cmp	PL_MAX_HANDLERS,d1
	bhi	.Lpl_free
	mov	(28,a2),d3                   /* table offset */
	cmp	PLUGIN_MIN_CODE,d3
	bcs	.Lpl_free
	mov	d3,d0                         /* end = table_off + 12*count */
.Lpl_tb:
	cmp	0,d1
	beq	.Lpl_tbd
	add	12,d0
	add	-1,d1
	bra	.Lpl_tb
.Lpl_tbd:
	cmp	d2,d0
	bhi	.Lpl_free                    /* table runs past EOF */
	mov	(28,a2),a1
	add	a2,a1                        /* a1 = B + table_off */
	mov	(24,a2),d1
.Lpl_el:
	cmp	0,d1
	beq	.Lpl_ec
	mov	(4,a1),d0                   /* entry fn */
	cmp	PLUGIN_MIN_CODE,d0
	bcs	.Lpl_free
	mov	d2,d3
	add	-1,d3
	cmp	d3,d0
	bhi	.Lpl_free                    /* fn >= size */
	add	12,a1
	add	-1,d1
	bra	.Lpl_el
.Lpl_ec:

	mov	a2,d0
	add	PLUGIN_CACHED,d0             /* B - 0x40000000 */
	mov	(32,a2),d1
	add	d1,d0                        /* + init offset */
	mov	d0,a1
	mov	pl_api,a0
	mov	a2,d0
	calls	(a1)                         /* init(a0 api, d0 B) -> d0 */
	cmp	0,d0
	bne	.Lpl_ret                     /* declined: B stays allocated */
	mov	(8,sp),a0                    /* P */
	mov	(4,sp),d0                    /* B (plugin may not keep a2) */
	mov	d0,(PL_B_OFF,a0)
	mov	PL_READY_MAGIC,d0
	mov	d0,(PL_READY_OFF,a0)         /* ready mark last */
.Lpl_ret:
	ret	[d2,d3,a2,a3],0x20
.Lpl_close:
	mov	a3,a0
	call	FILEIF_FCLOSE,[d2,a2,a3],0x10
.Lpl_free:
	mov	a2,a0
	call	SCHEAP_PHYFREE,[],4
	bra	.Lpl_ret

/* API thunks: entered by the plugin with a bare `calls`; each reserves the
 * slots a firmware `call` writes (its ret PC at (sp)) so the plugin's own
 * return address at the thunk's entry (sp) survives for `rets`. */
/* pl_dispatch — fan-out to plugin handlers (notes/35 §3.2). Entered with
 * `call` (ret PC at (sp)); in: d0 = event, d1 = P. First match wins; the
 * handler runs fn(a0 = pl_api, d0 = event, d1 = P) through the cached alias
 * and must keep d2, d3, a2, a3 (author rule) — they are restored here
 * defensively anyway. Returns with d0 = event; no block / no match: silent.
 * Frame 0x24: (32)d2 (28)d3 (24)a2 (20)a3 (16)P (12)event (8)B (4)- (0)ret */
pl_dispatch:
	add	-36,sp
	mov	d2,(32,sp)
	mov	d3,(28,sp)
	mov	a2,(24,sp)
	mov	a3,(20,sp)
	mov	d1,(16,sp)              /* P */
	mov	d0,(12,sp)              /* event */
	mov	d1,a1
	mov	(PL_B_OFF,a1),a1         /* B (uncached) or 0 */
	cmp	0,a1
	beq	.Lpd_out                /* no plugin block: nothing to do */
	mov	a1,(8,sp)
	mov	(24,a1),d3              /* count (loader-validated; re-check) */
	cmp	PL_MAX_HANDLERS,d3
	bhi	.Lpd_out
	cmp	0,d3
	beq	.Lpd_out
	mov	(28,a1),d0
	add	d0,a1                  /* a1 = table (uncached) */
	mov	(12,sp),d1              /* target event */
	clr	d2                      /* i */
.Lpd_loop:
	cmp	d3,d2
	bcs	.Lpd_next
	bra	.Lpd_out                /* walked the table: no match */
.Lpd_next:
	mov	(a1),d0
	cmp	d1,d0
	bne	.Lpd_step
	/* match: call the handler through the cached alias */
	mov	(8,sp),d0
	add	PLUGIN_CACHED,d0
	mov	(4,a1),d1
	add	d0,d1
	mov	d1,a1
	mov	pl_api,a0
	mov	(12,sp),d0             /* event */
	mov	(16,sp),d1             /* P */
	calls	(a1)
	bra	.Lpd_out
.Lpd_step:
	add	12,a1
	add	1,d2
	bra	.Lpd_loop
.Lpd_out:
	mov	(32,sp),d2
	mov	(28,sp),d3
	mov	(24,sp),a2
	mov	(20,sp),a3
	mov	(12,sp),d0
	add	36,sp
	rets

api_prop_get:                                /* d0 = key, d1 = index -> d0 */
	add	-8,sp
	mov	0,a0
	call	PROP_GET,[d2,d3],12
	add	8,sp
	rets

api_alloc:                                  /* d0 = size -> d0 = block, 0 fail */
	add	-8,sp
	cmp	16384,d0
	bhi	.Laa_zero
	call	SCHEAP_PHYALLOC,[],4
	mov	a0,d0
	add	8,sp
	rets
.Laa_zero:
	clr	d0
	add	8,sp
	rets

	.balign	4
pl_api:                                      /* ABI v2 (read-only) */
	.hword	2, 3                         /* abi version, words that follow */
	.long	pl_ver                       /* +4 ASCII build tag */
	.long	api_prop_get                 /* +8 prop_get(d0 key, d1 index) */
	.long	api_alloc                    /* +12 alloc(d0 size) -> d0 block */
pl_ver:
	.asciz	"E-M5II CC plug 2"
plugin_path:
	.asciz	"C:\\E118MOD\\PLUGIN.BIN"
	.balign	4
plug_end:

/* ==========================================================================
 * .pool — gated SDRAM pool hook (hook 18 v2, ladder L6a, notes/23).
 * Placed in the unused sec2 free tail (0x6068f790..0x6068f800), i.e. the same
 * boot-loaded section as its site 0x60520b34 (upstream lesson 5).
 *
 * Replays the stock 8 B (`cmp 8,a2; beq ART; cmp 67,a3; beq ART`) and adds
 * Color Creator (a2 == 9) -> 196 MB pool ONLY once LOOKS.BIN has loaded
 * (pack pointer set: its top byte 0xa1.. has bit 7). At power-on the pointer
 * is 0 (boot-cleared .bss), so boot takes exactly the stock path; the pool
 * switches on the next stock record-mode change (Picture Mode toggle).
 * No register, stack or memory writes; flags only (both targets recompute).
 * The ungated pool_mode_hook in .penf stays unreferenced, so sec0 is unchanged.
 * ========================================================================== */
	.section .pool,"ax"
	.global	pool_gate_hook, pool_end
pool_gate_hook:
	cmp	8,a2
	beq	.Lpg_art
	cmp	67,a3
	beq	.Lpg_art
	cmp	MODE_CC,a2
	bne	.Lpg_next
	btst	0x80,(BSS_PACK_PTR_HI)       /* LOOKS.BIN pointer set? */
	beq	.Lpg_next
.Lpg_art:
	jmp	POOL_MODE_ART                /* 0x60520b6c: mov 1,d0 -> 196 MB pool */
.Lpg_next:
	jmp	POOL_MODE_NEXT               /* 0x60520b3c: stock chain continues */
pool_end:

/* ==========================================================================
 * Entry stubs for the pipeline hooks (ladder L6b-L6d, notes/23).
 *
 * The 8 pipeline hook bodies live in sections the boot loads AFTER their
 * sites (load 4-6 vs 2-3); the flashed L6 hung Live View at boot. Each site
 * now jumps to a stub in a section loaded no later than the site, placed in a
 * reclaimed debug-shell help string (build_and_patch truncates the string).
 * A stub tests the LOOKS.BIN pointer's top byte (btst, no register; .bss is 0
 * at boot): 0 -> replay the site's original instructions exactly (branches
 * re-encoded) and continue stock; set -> jmp to the real hook, by which time
 * every section is loaded. Registers and stack are untouched before the
 * replay/jump; flags are recomputed by the replayed instructions.
 * ========================================================================== */
	.section .stub3,"ax"
	.global	req_mode_stub, job_init_stub, gr_alloc_stub, gr_wl_stub
	.global	gr_wl2_stub, gr_sel_stub, gr_comb_stub, stub3_end
req_mode_stub:                               /* site 0x604ab138 (8 B) */
	btst	0x80,(BSS_PACK_PTR_HI)
	beq	1f
	jmp	req_mode_hook
1:	movhu	(a3),d0
	mov	8,a2
	add	a1,a2
	movhu	d0,(a2)
	jmp	REQ_MODE_RESUME

job_init_stub:                               /* site 0x604a9ff7 (9 B) */
	btst	0x80,(BSS_PACK_PTR_HI)
	beq	1f
	jmp	job_init_hook
1:	movbu	(a2),d0
	cmp	1,d0
	bne	2f
	jmp	JOB_INIT_ART_ENTER
2:	jmp	JOB_INIT_SKIP

gr_alloc_stub:                               /* site 0x604ae733 (8 B) */
	btst	0x80,(BSS_PACK_PTR_HI)
	beq	1f
	jmp	gr_alloc_hook
1:	cmp	0x01010068,d0
	bne	2f
	jmp	GR_ALLOC_HIT
2:	jmp	GR_ALLOC_NEXT

gr_wl_stub:                                  /* site 0x604ad605 (8 B) */
	btst	0x80,(BSS_PACK_PTR_HI)
	beq	1f
	jmp	gr_wl_hook
1:	cmp	0x01010068,d1
	bcc	2f
	jmp	GR_WL_DEFAULT
2:	jmp	GR_WL_HASH

gr_wl2_stub:                                 /* site 0x604ad9b7 (8 B) */
	btst	0x80,(BSS_PACK_PTR_HI)
	beq	1f
	jmp	gr_wl2_hook
1:	cmp	0x01010068,d1
	bcc	2f
	jmp	GR_WL2_DEFAULT
2:	jmp	GR_WL2_HASH

gr_sel_stub:                                 /* site 0x604e35d3 (8 B) */
	btst	0x80,(BSS_PACK_PTR_HI)
	beq	1f
	jmp	gr_sel_hook
1:	cmp	0x01010068,d0
	bne	2f
	jmp	GR_SEL_STOCK
2:	jmp	GR_SEL_NEXT

gr_comb_stub:                                /* site 0x604d2406 (8 B) */
	btst	0x80,(BSS_PACK_PTR_HI)
	beq	1f
	jmp	gr_comb_hook
1:	extbu	d0
	cmp	1,d0
	blt	2f
	jmp	GR_COMB_RANGE
2:	jmp	GR_COMB_DEFAULT
stub3_end:

	.section .stub2,"ax"
	.global	nr_get_stub, stub2_end
nr_get_stub:                                 /* site 0x6023fb30 (7 B), site load 2 */
	btst	0x80,(BSS_PACK_PTR_HI)
	beq	1f
	jmp	nr_get_hook
1:	call	PROP_GET,[d2,d3],12
	jmp	NR_GET_RESUME
stub2_end:

/* ==========================================================================
 * .ap — one-shot automatic SDRAM pool switch (notes/24, ladder L6e).
 *
 * Stock re-runs the pool decision only at power-on and on a record-mode
 * change, by calling api_rec_Notify_Rec_Mode_Change (0x602e7599: debug print,
 * then the pool wrapper 0x6052060d; no arguments). After LOOKS.BIN loads on
 * the first half-press, the pool gate would give Color Creator 196 MB, but
 * nothing asks again until the user changes Picture Mode.
 *
 * ap_post is entered from hls_exit (build rewrite, "autopool" group) after
 * every HLS event. On the first half-press with LOOKS.BIN loaded it marks a
 * heap word (never the image) and, only if Picture Mode is Color Creator and
 * the pool is not already 1, makes the exact stock call. 0x6053240b returns at
 * once when the pool is unchanged. Placed after .stub3 in the reclaimed avm
 * help string (load 3, same section as the HLS site 0x606cd4a8).
 * Live registers at hls_exit: d0 = event (stored by HLS_RESUME via a2), a2.
 * ========================================================================== */
	.equ	AP_TRY_OFF,      8176        /* P+8176: free (PL_READY_OFF ends at 8172) */
	.equ	AP_TRY_MAGIC,    0x50413145  /* "E1AP" */

	.section .ap,"ax"
	.global	ap_post, ap_exit, ap_end
ap_post:
	cmp	EVENT_HALFPRESS,d0
	bne	ap_exit
	mov	(BSS_PACK_PTR),a0            /* P (uncached) or 0 */
	cmp	0,a0
	beq	ap_exit
	mov	(AP_TRY_OFF,a0),d1
	cmp	AP_TRY_MAGIC,d1
	beq	ap_exit                      /* done already this power-on */
	mov	AP_TRY_MAGIC,d1
	mov	d1,(AP_TRY_OFF,a0)           /* heap store, not image */
	add	-8,sp
	mov	d0,(4,sp)                    /* keep (0,sp) for call ret PC */
	call	ap_run,[d2,d3,a2,a3],0x20
	mov	(4,sp),d0
	add	8,sp
ap_exit:                                     /* build_and_patch rewrites this to jmp HLS_RESUME without the plug group */
	jmp	pl_post

ap_run:
	mov	PROP_PIC_MODE,d0             /* the pool decision's own a2 source */
	clr	d1
	mov	0,a0
	call	PROP_GET,[d2,d3],12
	extbu	d0
	cmp	MODE_CC,d0
	bne	1f
	movhu	(SDRAM_POOL_MODE),d0
	cmp	1,d0
	beq	1f                           /* already 196 MB */
	call	API_REC_NOTIFY_MODE,[],4     /* exact stock call form */
1:	ret	[d2,d3,a2,a3],0x20
ap_end:

/*
 * fw_val (ladder L6f, group fwver): Setup > Firmware shows the Body value as
 * "4.1 CC" (the value box shows at most 6 characters; camera, L6f RAM test). The Firmware view 0x60c1964f sets each value with
 * `call TEXT_SETTER,[d2,d3,a2,a3],24` (a0 widget, a1 wide string). The Body
 * call (0x60c198ab, a1 = GUI block + 300, "%X.%X", <= 4 wchars) is redirected
 * here with frame 88: 16 B regs + (0,sp) return slot + 64-B buffer at sp+4.
 * The setter heap-copies any length (wcslen 0x60bb4168, alloc, memcpy), so a
 * stack buffer is enough. An empty or null value passes through unchanged.
 * Only d0/d1/a1/a2/a3/d2 are touched; a0 (widget) goes to the setter as is.
 */
	.equ	FV_FRAME, 88
	.section .fwv,"ax"
	.global fw_val, fw_val_end
fw_val:
	cmp	0,a1
	beq	9f
	movhu	(a1),d0
	cmp	0,d0
	beq	9f
	mov	sp,a2
	add	4,a2                         /* dst = buffer */
	mov	a2,a3                        /* keep its start */
	mov	4,d2                         /* field holds at most 4 wchars */
1:	movhu	(a1),d0
	cmp	0,d0
	beq	2f
	movhu	d0,(a2)
	add	2,a1
	add	2,a2
	add	-1,d2
	bne	1b
2:	mov	fv_sfx,a1
3:	movhu	(a1),d0
	movhu	d0,(a2)
	add	2,a1
	add	2,a2
	cmp	0,d0
	bne	3b                           /* copies the NUL too */
	mov	a3,a1
9:	call	TEXT_SETTER,[d2,d3,a2,a3],24
	ret	[d2,d3,a2,a3],FV_FRAME
	.balign	2
fv_sfx:
	.short	' ','C','C',0               /* value box shows 6 chars: "4.1 CC" */
fw_val_end:

/*
 * pb_name_hook (ladder L6g, group pbname, notes/26): the playback detail screen
 * names a Color Creator photo by its own look, read from the photo's EXIF.
 *
 * The playback detail label comes from the (colour tone, string id) table at
 * 0x60f7a4c0 (Rec_View_Viewer 0x60ca8557; Color Creator = tone 22). The build
 * changes that entry's id from 1270 to PB_CC_ID, an id no stock code uses, and
 * points the GetString hook site (0x60bc57e0) here instead of osd_name_hook.
 * Every other id goes on to osd_name_hook unchanged (d0 intact), so the SCP,
 * menus and wheel keep the live look.
 *
 * For PB_CC_ID: api_play_Get_ExifTag_ASCII(IFD0 = 1, ImageDescription 0x010E)
 * returns a pointer to the photo's text (or 0). A name of 1..12 printable
 * characters (trailing spaces trimmed; exif_hook writes it NUL-padded) is
 * widened into P+7040 and returned. Anything else (no pack yet, no tag, empty,
 * longer than 12 such as stock "OLYMPUS DIGITAL CAMERA", control bytes) gives
 * stock id 1270 "Color Creator" in the current language, never the live look.
 * PB_CC_ID never reaches the stock table lookup (it has no range check).
 *
 * Entered by jmp from the GetString entry: the caller's `call ...,[d2],8` has
 * saved d2. Like stock GetString, only d0/d2/a0 change; d1, a1, mdr, d3, a2, a3
 * and sp are kept. Stores go only to P+7040..7065 (heap, not image RAM).
 */
	.equ	PB_CC_ID,        0x0cc0      /* private playback Color Creator id    */
	.equ	OSD_BUF_PB,      7040        /* P+7040: 26 B UTF-16LE (12 chars + NUL) */
	.equ	EXIF_IFD0,       1           /* api_play IFD number of IFD0          */
	.equ	EXIF_IMG_DESC,   0x010e      /* ImageDescription                     */
	.section .pbn,"ax"
	.global	pb_name_hook, pbn_end
pb_name_hook:
	mov	d0,d2
	exthu	d2
	cmp	PB_CC_ID,d2
	beq	1f
	jmp	osd_name_hook                /* every other id: d0 intact */
1:	mov	(BSS_PACK_PTR),a0
	cmp	0,a0
	beq	.Lpb_stock                   /* no LOOKS.BIN loaded: no buffer */

	movm	[d3,a2,a3],(sp)
	add	-16,sp                       /* (0)ret (4)d1 (8)a1 (12)mdr */
	mov	d1,(4,sp)
	mov	a1,(8,sp)
	mov	mdr,d0
	mov	d0,(12,sp)

	mov	EXIF_IFD0,d0
	mov	EXIF_IMG_DESC,d1
	mov	0,a0                         /* no copy: return the pointer */
	mov	0,a1
	call	API_PLAY_EXIF_ASCII,[d2,d3,a2,a3],52
	mov	0,a2                         /* result: 0 = use stock */
	cmp	0,a0
	beq	.Lpb_out
	mov	a0,a3                        /* a3 = name start */
	mov	a0,a1
	clr	d3                           /* d3 = length */
2:	movbu	(a1),d0
	cmp	0,d0
	beq	3f
	cmp	0x20,d0
	bcs	.Lpb_out                     /* control byte */
	cmp	0x7e,d0
	bhi	.Lpb_out
	add	1,a1
	add	1,d3
	cmp	13,d3
	bcc	.Lpb_out                     /* longer than 12: not our name */
	bra	2b
3:	cmp	0,d3                         /* trim trailing spaces */
	beq	.Lpb_out
	movbu	(-1,a1),d0
	cmp	0x20,d0
	bne	4f
	add	-1,a1
	add	-1,d3
	bra	3b
4:	mov	(BSS_PACK_PTR),a2
	add	OSD_BUF_PB,a2
	mov	a2,a0
	mov	a3,a1
5:	movbu	(a1),d0
	movhu	d0,(a0)
	add	1,a1
	add	2,a0
	add	-1,d3
	bne	5b
	clr	d0
	movhu	d0,(a0)                      /* NUL */
.Lpb_out:
	mov	(12,sp),d0
	mov	d0,mdr
	mov	(8,sp),a1
	mov	(4,sp),d1
	mov	a2,a0
	add	16,sp
	movm	(sp),[d3,a2,a3]
	cmp	0,a0
	beq	.Lpb_stock
	ret	[d2],8                       /* exit GetString with a0 = name */
.Lpb_stock:
	mov	OSD_ID_CC,d2                 /* stock "Color Creator" */
	movbu	(OSD_LANG_ADDR),d0           /* as GetString 0x60bc57e0 */
	jmp	OSD_STR_RESUME
pbn_end:

/* SPDX-License-Identifier: Apache-2.0
 * shot_bmp.s — E-M5 II 4.1: save the screen as C:\SHOTnnnn.BMP (notes/27 §6).
 *
 * 24-bit BMP, 720 x 480 (the LCD's size), rows bottom-up, 1,036,854 B. Each pixel is the live-view
 * pixel of frame A (YCbCr 4:2:2, Y0 Cb Y1 Cr, 3,840 B rows; BT.601 integer, as osd_screenshot.py)
 * with the three OSD planes on top in the order 1, 2, 0: plane pixel (x + x/9, y + y/4) of the 800 x 600
 * canvas from the front buffer, palette {R, G, B, alpha 0..31}, blended (s*a + d*(255-a) + 127)/255.
 *
 * Reads RAM only (no MMIO); writes only its own two scheap_phyalloc buffers and its stack.
 * Standalone for now: assembled and checked in om-emu by verify_shot_bmp.mjs; not in the flash build.
 *
 * Entry:  call shot_bmp,[d2,d3,a2,a3],SHOT_FRAME     ->  d0 = 0 written, 1..6 failed (step)
 */
	.equ	LV_A,        0xbe47d3c0      /* live-view frame A (uncached) */
	.equ	LV_PITCH,    3840
	.equ	OSD_PITCH,   896
	.equ	ROW_B,       2160            /* 720 * 3 */
	.equ	STRIP_ROWS,  6
	.equ	STRIP_B,     12960           /* 6 rows; scheap_phyalloc serves <= 16384 */
	.equ	N_STRIPS,    80
	.equ	PAL_SRC,     0x618c5600      /* VRAM_INFO + live palettes */
	.equ	GPI_STATE,   0x615e8500      /* +0x5c front buffer, +0x78 hide mask */
	.equ	P2B0,        0xbfcec800
	.equ	P2B1,        0xbfd6fc00
	.equ	P1B0,        0xbfdf3000
	.equ	P1B1,        0xbfe76400
	.equ	P0B0,        0xbfef9800
	.equ	P0B1,        0xbff7cc00
	/* ctx block (second buffer): RGBA tables, then the three plane rows */
	.equ	TAB2,        0               /* 256 * 4 */
	.equ	TAB1,        1024            /*  32 * 4 */
	.equ	TAB0,        1152            /*  64 * 4: plane 0 has 64 entries (32.. opaque: battery, Wi-Fi icons) */
	.equ	CTX_P1,      1408
	.equ	CTX_P2,      1412
	.equ	CTX_P0,      1416
	.equ	CTX_LV,      1420            /* live-view base for this shot */
	.equ	DRV_IMG,     0xa1c1ab50      /* driver copies: img1, img2 (+4) addresses */
	.equ	DRV_OSD,     0xa1c1ab70      /* driver copies: shown OSD buffers of planes 2, 1, 0 */
	.equ	DRV_LAYER_EN, 0xa1c1cd08     /* layer enable copy: 0x20 img1, 0x10 img2 (0x27 live view, 0x37 menu) */
	.equ	OB1,         1424            /* plane 1 row copy (800 B, cached) */
	.equ	OB2,         2224            /* plane 2 row copy */
	.equ	OB0,         3024            /* plane 0 row copy */
	.equ	ROWBUF,      3824            /* one BGR output row (2,160 B, cached) */
	.equ	CTX_B,       5984            /* the context lives on the stack (HLS stack 16,360 B) */
	.equ	CTX_FR,      5992            /* + the outgoing-call slot */

	.global	shot_bmp
	.text

/* ==========================================================================
 * shot_bmp — frame 0x40:
 *   (48..63) d2 d3 a2 a3   (44) n   (24..39) name[16]   (20) size_lo/row
 *   (16) size_hi/strip   (12) fp   (8) ctx   (4) buf   (0) out ret PC
 * ========================================================================== */
	.equ	SHOT_FRAME, 0x40
	.balign	2
shot_bmp:                                    /* v2: the context (tables, row copies) on the stack */
	add	-CTX_FR,sp
	mov	sp,a0
	add	4,a0                         /* ctx; (0,sp) stays free for the call */
	call	shot_core,[d2,d3,a2,a3],SHOT_FRAME
	add	CTX_FR,sp
	ret	[d2,d3,a2,a3],SHOT_FRAME

	.balign	2
shot_core:
	mov	a0,(8,sp)                    /* ctx */
	mov	STRIP_B,d0
	call	SCHEAP_PHYALLOC,[],4
	cmp	0,a0
	beq	.Lfail1
	mov	a0,(4,sp)

	/* palettes -> RGBA tables */
	mov	PAL_SRC+0x135,a0
	mov	(8,sp),a1
	add	TAB2,a1
	mov	256,d0
	call	pal_conv,[d2,d3,a2,a3],0x10
	mov	PAL_SRC+0x535,a0
	mov	(8,sp),a1
	add	TAB1,a1
	mov	32,d0
	call	pal_conv,[d2,d3,a2,a3],0x10
	mov	PAL_SRC+0x5b5,a0
	mov	(8,sp),a1
	add	TAB0,a1
	mov	32,d0
	call	pal_conv,[d2,d3,a2,a3],0x10
	mov	PAL_SRC+0x635,a0             /* plane 0 entries 32..63: R G B, opaque (camera 2026-12-06) */
	mov	(8,sp),a1
	add	TAB0+128,a1
	mov	32,d1
1:	movbu	(0,a0),d0
	movbu	d0,(0,a1)
	movbu	(1,a0),d0
	movbu	d0,(1,a1)
	movbu	(2,a0),d0
	movbu	d0,(2,a1)
	mov	255,d0
	movbu	d0,(3,a1)
	add	4,a0
	add	4,a1
	add	-1,d1
	bne	1b

	/* v3: what the display shows (driver copies, camera 2026-12-06; the GPI byte +0x5c is the buffer being
	   drawn): OSD planes 2/1/0 at DRV_OSD +0/+4/+8, hidden planes (GPI hide mask) -> 0; live view from img2
	   when the layer word enables it (menus: their background), else img1; frame A if both are 0 */
	mov	GPI_STATE,a2
	movhu	(0x78,a2),d3                 /* hide mask */
	mov	DRV_OSD,a2
	mov	(8,sp),a1
	mov	(4,a2),d0                    /* plane 1 */
	mov	d3,d1
	and	0x0001,d1
	beq	1f
	clr	d0
1:	mov	d0,(CTX_P1,a1)
	mov	(0,a2),d0                    /* plane 2 */
	mov	d3,d1
	and	0x0010,d1
	beq	1f
	clr	d0
1:	mov	d0,(CTX_P2,a1)
	mov	(8,a2),d0                    /* plane 0 */
	mov	d3,d1
	and	0x0100,d1
	beq	1f
	clr	d0
1:	mov	d0,(CTX_P0,a1)
	mov	(DRV_LAYER_EN),d1
	mov	DRV_IMG,a2
	mov	(0,a2),d0                    /* img1 */
	and	0x10,d1
	beq	1f
	mov	(4,a2),d1                    /* img2 is on: take it only if it is a live-view frame (menus; */
	cmp	LV_A,d1                      /* the colour wheel's img2 holds its own image, another format) */
	beq	3f
	cmp	LV_A+0x3f4800,d1
	beq	3f
	cmp	LV_A+0x7e9000,d1
	bne	1f
3:	mov	d1,d0
1:	cmp	0,d0
	bne	2f
	mov	LV_A,d0
2:	mov	d0,(CTX_LV,a1)

	/* name: first SHOTnnnn.BMP that does not exist */
	mov	shot_name,a0
	mov	sp,a1
	add	24,a1
	mov	(0,a0),d0
	mov	d0,(0,a1)
	mov	(4,a0),d0
	mov	d0,(4,a1)
	mov	(8,a0),d0
	mov	d0,(8,a1)
	mov	(12,a0),d0
	mov	d0,(12,a1)
	clr	d0
	mov	d0,(44,sp)
.Lprobe:
	mov	sp,a0
	add	24,a0
	mov	sp,a1
	add	16,a1                        /* &size_hi */
	mov	sp,a2
	mov	a2,d0
	add	20,d0                        /* &size_lo (as the loader: no mov sp,dn) */
	call	FILEIF_FSIZE,[d2,d3,a2,a3],0x2c
	cmp	0,d0
	bne	.Lfree_name                  /* fsize failed: the name is free */
	mov	(44,sp),d0
	add	1,d0
	mov	d0,(44,sp)
	cmp	10000,d0
	bcc	.Lfail3                      /* SHOT9999 taken */
	/* odometer on the four digits at name+7..10 */
	mov	sp,a0
	add	34,a0                        /* name + 10 */
	mov	4,d1
3:	movbu	(a0),d0
	add	1,d0
	cmp	0x39,d0
	bls	4f
	mov	0x30,d0
	movbu	d0,(a0)
	add	-1,a0
	add	-1,d1
	bne	3b
	bra	.Lprobe
4:	movbu	d0,(a0)
	bra	.Lprobe

.Lfree_name:
	mov	sp,a0
	add	24,a0
	mov	mode_w,a1
	call	FILEIF_FOPEN,[],4
	cmp	0,a0
	beq	.Lfail4
	mov	a0,(12,sp)

	/* header: 54 bytes through the strip buffer */
	mov	bmp_header,a0
	mov	(4,sp),a1
	mov	54,d1
5:	movbu	(a0),d0
	movbu	d0,(a1)
	add	1,a0
	add	1,a1
	add	-1,d1
	bne	5b
	mov	(4,sp),a0
	mov	1,d0
	mov	54,d1
	mov	(12,sp),a1
	call	FILEIF_FWRITE,[d2,d3,a2,a3],0x18
	cmp	54,d0
	bne	.Lfail5

	/* 80 strips of 6 rows, image rows 479 .. 0 */
	clr	d0
	mov	d0,(16,sp)
.Lstrip:
	clr	d0
	mov	d0,(20,sp)
.Lrow:
	mov	(16,sp),d0                   /* y = 479 - (strip * 6 + row) */
	mov	STRIP_ROWS,d1
	mul	d1,d0
	mov	(20,sp),d1
	add	d1,d0
	mov	479,d1
	sub	d0,d1
	mov	d1,d0
	mov	(20,sp),d1                   /* dst = buf + row * 2160 */
	mov	ROW_B,d2
	mul	d2,d1
	mov	(4,sp),a0
	add	d1,a0
	mov	(8,sp),a1
	call	render_row,[d2,d3,a2,a3],0x5c
	mov	(20,sp),d0
	add	1,d0
	mov	d0,(20,sp)
	cmp	STRIP_ROWS,d0
	bne	.Lrow
	mov	(4,sp),a0
	mov	1,d0
	mov	STRIP_B,d1
	mov	(12,sp),a1
	call	FILEIF_FWRITE,[d2,d3,a2,a3],0x18
	cmp	STRIP_B,d0
	bne	.Lfail6
	mov	(16,sp),d0
	add	1,d0
	mov	d0,(16,sp)
	cmp	N_STRIPS,d0
	bne	.Lstrip

	clr	d2                           /* result 0: written */
	bra	.Lclose
.Lfail5:
	mov	5,d2
	bra	.Lclose
.Lfail6:
	mov	6,d2
.Lclose:
	mov	(12,sp),a0
	call	FILEIF_FCLOSE,[d2,a2,a3],0x10
	bra	.Lfree
.Lfail3:
	mov	3,d2
	bra	.Lfree
.Lfail4:
	mov	4,d2
.Lfree:
	mov	(4,sp),a0
	call	SCHEAP_PHYFREE,[],4
	mov	d2,d0
	ret	[d2,d3,a2,a3],SHOT_FRAME
.Lfail1:
	mov	1,d0
	ret	[d2,d3,a2,a3],SHOT_FRAME

/* ==========================================================================
 * pal_conv — a0 = {R,G,B,a5} source, a1 = RGBA table, d0 = count.
 * alpha = 0 for entry 0, the last entry and a5 == 0, else alpha_lut[min(a5, 63)]
 * (round(a5 * 255 / 31), capped at 255: decode_palette in osd_screenshot.py).
 * ========================================================================== */
	.balign	2
pal_conv:
	mov	d0,d3                        /* count */
	clr	d2                           /* i */
.Lpc_loop:
	movbu	(0,a0),d0
	movbu	d0,(0,a1)
	movbu	(1,a0),d0
	movbu	d0,(1,a1)
	movbu	(2,a0),d0
	movbu	d0,(2,a1)
	movbu	(3,a0),d0                    /* a5 */
	cmp	0,d2
	beq	.Lpc_clear
	mov	d3,d1
	add	-1,d1
	cmp	d1,d2
	beq	.Lpc_clear
	cmp	0,d0
	beq	.Lpc_store
	cmp	31,d0
	bls	1f
	mov	31,d0                        /* a5 > 31: 255, as entry 31 */
1:	mov	alpha_lut,a2
	movbu	(d0,a2),d0
	bra	.Lpc_store
.Lpc_clear:
	clr	d0
.Lpc_store:
	movbu	d0,(3,a1)
	add	4,a0
	add	4,a1
	add	1,d2
	cmp	d3,d2
	bne	.Lpc_loop
	ret	[d2,d3,a2,a3],0x10

/* ROWCOPY: plane row = ctx base + sy * 896 (d1), copied as 200 words into ctx + buf; row pointer
   (local off) = the copy, or 0 for a hidden plane. Uses d0, a0, a1 (and copy_words: d0 d1) */
	.macro	ROWCOPY src, buf, off
	mov	(8,sp),a1
	mov	(\src,a1),d0
	cmp	0,d0
	beq	1f
	add	d1,d0
	mov	d0,a0
	add	\buf,a1
	mov	a1,(\off,sp)
	mov	d1,(72,sp)                   /* keep sy * 896 */
	mov	200,d0
	call	copy_words,[],4
	mov	(72,sp),d1
	bra	2f
1:	mov	d0,(\off,sp)
2:
	.endm

/* ==========================================================================
 * render_row — a0 = 2,160-B BGR strip row (uncached), a1 = ctx, d0 = image row y (0..479). Frame 0x5c:
 *   (76..91) d2 d3 a2 a3   (72) sy * 896 spill   (68) Y0   (64) strip row
 *   v2: the OSD rows are copied into ctx (cached) with word loads, the live view is read one word per
 *   pixel pair, and the row is built in ctx + ROWBUF and copied to the strip as words.
 *   (60) groups left   (56..59) R G B -   (52) Y1   (48) db   (44) dg   (40) dr
 *   (36) x mod 9   (32) x / 9   (28) x   (24) plane 0 row   (20) plane 2 row   (16) plane 1 row
 *   (12) live-view pointer   (8) ctx   (4) dst   (0) out ret PC
 * ========================================================================== */
	.balign	2
render_row:
	mov	a0,(64,sp)                   /* the strip row (uncached) */
	mov	a1,(8,sp)
	mov	a1,a0
	add	ROWBUF,a0
	mov	a0,(4,sp)                    /* dst: the cached row buffer */
	mov	d0,d1
	mov	LV_PITCH,d2
	mul	d2,d1
	mov	(CTX_LV,a1),d2
	add	d2,d1
	mov	d1,(12,sp)
	mov	d0,d1                        /* sy = y + y/4 */
	lsr	2,d1
	add	d0,d1
	mov	OSD_PITCH,d2
	mul	d2,d1                        /* d1 = sy * 896 */
	ROWCOPY	CTX_P1, OB1, 16
	ROWCOPY	CTX_P2, OB2, 20
	ROWCOPY	CTX_P0, OB0, 24
	clr	d0
	mov	d0,(28,sp)
	mov	d0,(32,sp)
	mov	d0,(36,sp)
	mov	360,d0
	mov	d0,(60,sp)
.Lgroup:
	mov	(12,sp),a2
	mov	(a2),d3                      /* one uncached word: Y0 Cb Y1 Cr */
	mov	d3,d0
	lsr	16,d0
	and	255,d0
	mov	d0,(52,sp)                   /* Y1 */
	mov	d3,d0
	and	255,d0
	mov	d0,(68,sp)                   /* Y0 */
	mov	d3,d0
	lsr	8,d0
	and	255,d0
	add	-128,d0                      /* u */
	mov	d3,d1
	lsr	24,d1
	add	-128,d1                      /* v */
	mov	91881,d2
	mul	d1,d2
	asr	16,d2
	mov	d2,(40,sp)                   /* dr */
	mov	116130,d2
	mul	d0,d2
	asr	16,d2
	mov	d2,(48,sp)                   /* db */
	mov	-22554,d2
	mul	d0,d2
	mov	-46802,d3
	mul	d1,d3
	add	d3,d2
	asr	16,d2
	mov	d2,(44,sp)                   /* dg */
	mov	(68,sp),d0                   /* Y0 */
	add	4,a2
	mov	a2,(12,sp)
	mov	sp,a3
	call	pixel,[d2,d3,a2,a3],0x10
	mov	(52,sp),d0
	mov	sp,a3
	call	pixel,[d2,d3,a2,a3],0x10
	mov	(60,sp),d0
	add	-1,d0
	mov	d0,(60,sp)
	bne	.Lgroup
	mov	(8,sp),a0                    /* the row buffer -> the strip, 540 words */
	add	ROWBUF,a0
	mov	(64,sp),a1
	mov	540,d0
	call	copy_words,[],4
	ret	[d2,d3,a2,a3],0x5c

/* copy_words — a0 = source, a1 = destination, d0 = word count (> 0); uses d1 */
	.balign	2
copy_words:
1:	mov	(a0),d1
	mov	d1,(a1)
	add	4,a0
	add	4,a1
	add	-1,d0
	bne	1b
	ret	[],4

/* ==========================================================================
 * pixel — d0 = Y, a3 = render_row's sp. RGB from Y + (dr, dg, db), clamped; the planes 1, 2, 0
 * over it; B, G, R stored at dst, which advances by 3; x, x/9 and x mod 9 advance by 1.
 * ========================================================================== */
	.macro	CLAMP8 reg
	cmp	0,\reg
	bge	91f
	clr	\reg
	bra	92f
91:	cmp	255,\reg
	ble	92f
	mov	255,\reg
92:
	.endm

	/* t = d*255 + (s - d)*a + 127; channel = (t + 1 + (t >> 8)) >> 8 == t / 255 */
	.macro	BLEND1 c
	movbu	(\c,a0),d0
	movbu	(56+\c,a3),d1
	sub	d1,d0
	mul	d2,d0
	mov	d1,a1
	asl	8,d1
	sub	a1,d1
	add	d1,d0
	add	127,d0
	mov	d0,d1
	lsr	8,d1
	add	d1,d0
	add	1,d0
	lsr	8,d0
	movbu	d0,(56+\c,a3)
	.endm

	/* plane at row pointer (rowoff,a3), table off tab, count cnt (0 = 256, no range check) */
	.macro	PLANE rowoff, tab, cnt
	mov	(\rowoff,a3),a0
	cmp	0,a0
	beq	98f
	movbu	(d3,a0),d0                   /* palette index */
	.if \cnt
	cmp	\cnt,d0
	bcs	97f
	mov	magenta,a0                   /* index past the palette: opaque magenta (as the PC decoder) */
	bra	96f
97:
	.endif
	asl2	d0
	mov	(8,a3),a0
	add	d0,a0
	add	\tab,a0
96:	call	blend_e,[],4
98:
	.endm

	.balign	2
pixel:
	mov	d0,d3                        /* Y */
	mov	(40,a3),d1
	add	d3,d1
	CLAMP8	d1
	movbu	d1,(56,a3)
	mov	(44,a3),d1
	add	d3,d1
	CLAMP8	d1
	movbu	d1,(57,a3)
	mov	(48,a3),d1
	add	d3,d1
	CLAMP8	d1
	movbu	d1,(58,a3)
	mov	(28,a3),d3                   /* sx = x + x/9 */
	mov	(32,a3),d0
	add	d0,d3
	PLANE	16, TAB1, 32
	PLANE	20, TAB2, 0
	PLANE	24, TAB0, 64
	mov	(4,a3),a0                    /* store B G R */
	movbu	(58,a3),d0
	movbu	d0,(0,a0)
	movbu	(57,a3),d0
	movbu	d0,(1,a0)
	movbu	(56,a3),d0
	movbu	d0,(2,a0)
	add	3,a0
	mov	a0,(4,a3)
	mov	(28,a3),d0                   /* x++ ; x/9, x mod 9 */
	add	1,d0
	mov	d0,(28,a3)
	mov	(36,a3),d0
	add	1,d0
	cmp	9,d0
	bne	1f
	clr	d0
	mov	(32,a3),d1
	add	1,d1
	mov	d1,(32,a3)
1:	mov	d0,(36,a3)
	ret	[d2,d3,a2,a3],0x10

/* blend_e — blend the RGBA entry at a0 into R G B at (56..58,a3); keeps d3, a0, a3; uses d0 d1 d2 a1 */
	.balign	2
blend_e:
	movbu	(3,a0),d2
	cmp	0,d2
	beq	2f
	cmp	255,d2
	bne	1f
	movbu	(0,a0),d0
	movbu	d0,(56,a3)
	movbu	(1,a0),d0
	movbu	d0,(57,a3)
	movbu	(2,a0),d0
	movbu	d0,(58,a3)
	bra	2f
1:	BLEND1	0
	BLEND1	1
	BLEND1	2
2:	ret	[],4

/* ========================================================================== */
	.balign	4
shot_name:
	.ascii	"C:\\SHOT0000.BMP\0"         /* 16 bytes: digits at +7..+10 */
mode_w:
	.asciz	"w"
	.balign	4
magenta:
	.byte	255,0,255,255
	.balign	4
bmp_header:                              /* 'BM', 1,036,854 B, data at 54; 720 x 480, 24 bpp, bottom-up */
	.byte	0x42,0x4d,0x36,0xd2,0x0f,0x00,0x00,0x00,0x00,0x00,0x36,0x00,0x00,0x00,0x28,0x00
	.byte	0x00,0x00,0xd0,0x02,0x00,0x00,0xe0,0x01,0x00,0x00,0x01,0x00,0x18,0x00,0x00,0x00
	.byte	0x00,0x00,0x00,0xd2,0x0f,0x00,0x13,0x0b,0x00,0x00,0x13,0x0b,0x00,0x00,0x00,0x00
	.byte	0x00,0x00,0x00,0x00,0x00,0x00
alpha_lut:                               /* round(a5 * 255 / 31), a5 = 0..31 (larger a5 clamp to 31) */
	.byte	0,8,16,25,33,41,49,58,66,74,82,90,99,107,115,123
	.byte	132,140,148,156,165,173,181,189,197,206,214,222,230,239,247,255

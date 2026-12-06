/* SPDX-License-Identifier: Apache-2.0
 * shot_img2.s — shot v4: the display's img2 layer when it is an overlay (the Color Creator wheel ring),
 * plus shot_bmp's read-only tables (moved here for room). Section .img2, placed in the reclaimed
 * "mvr dump" help string (0x6064ad4e, kept as "mvr\n"; code from 0x6064ad54).
 *
 * img2 on the wheel screen (camera 2026-12-06): 256 x 256 pixels, 4 bytes each in the order A B G R,
 * rows 1,024 B apart. Position and size come from the display controller's window registers (as fenykl
 * reads them; plain loads, which the firmware does all the time): img2 x<<16|w at 0x9c0000b0, y<<16|yend at
 * +4, h at +8; img1 likewise at 0x9c0000a4; img2 stride / 64 at 0x9c000054. The overlay origin is img2's
 * window start minus img1's, in the 720 x 480 live-view grid. Blended over the live view, under the OSD.
 */
	.equ	CTX_LV,      1420
	.equ	I2_BASE,     1424            /* 0: no overlay */
	.equ	I2_X0,       1428
	.equ	I2_X1,       1432
	.equ	I2_Y0,       1436
	.equ	I2_Y1,       1440
	.equ	I2_PITCH,    1444
	.equ	I2_ROW,      1448            /* this row's source + -X0*4, or 0 */
	.equ	I2_TMP,      1452            /* one pixel as R G B A for blend_e */
	.equ	LV_A,        0xbe47d3c0
	.equ	DRV_IMG2,    0xa1c1ab54
	.equ	DRV_LAYER_EN, 0xa1c1cd08
	.equ	W_IMG1,      0x9c0000a4
	.equ	W_IMG2,      0x9c0000b0
	.equ	JUMP_IMG2,   0x9c000054

	.section .img2,"ax"
	.global	img2_setup, img2_row, img2_px, bmp_header, alpha_lut

/* img2_setup — a0 = ctx. call img2_setup,[d2,d3],12 */
	.balign	2
img2_setup:
	clr	d0
	mov	d0,(I2_BASE,a0)
	mov	d0,(I2_X0,a0)
	mov	d0,(I2_Y0,a0)
	mov	(DRV_LAYER_EN),d1
	and	0x10,d1
	beq	9f
	mov	(DRV_IMG2),d1
	cmp	0,d1
	beq	9f
	cmp	LV_A,d1                      /* a live-view frame (menus): handled as the live view */
	beq	9f
	cmp	LV_A+0x3f4800,d1
	beq	9f
	cmp	LV_A+0x7e9000,d1
	beq	9f
	mov	d1,(I2_BASE,a0)
	mov	(W_IMG2),d1                  /* x0 = img2.x - img1.x, x1 = x0 + w */
	mov	d1,d2
	lsr	16,d2
	mov	(W_IMG1),d3
	lsr	16,d3
	sub	d3,d2
	mov	d2,(I2_X0,a0)
	and	0xffff,d1
	add	d2,d1
	mov	d1,(I2_X1,a0)
	mov	(W_IMG2+4),d2                /* y0 = img2.y - img1.y, y1 = y0 + h */
	lsr	16,d2
	mov	(W_IMG1+4),d3
	lsr	16,d3
	sub	d3,d2
	mov	d2,(I2_Y0,a0)
	mov	(W_IMG2+8),d1
	and	0xffff,d1
	add	d2,d1
	mov	d1,(I2_Y1,a0)
	mov	(JUMP_IMG2),d1
	asl	6,d1
	mov	d1,(I2_PITCH,a0)
9:	ret	[d2,d3],12

/* img2_row — a1 = ctx, d0 = y (kept, as a1): I2_ROW = base + (y - y0) * pitch - x0 * 4, or 0. Uses d1 d2 a0 */
	.balign	2
img2_row:
	clr	d1
	mov	(I2_BASE,a1),d2
	cmp	0,d2
	beq	8f
	mov	(I2_Y0,a1),d2
	cmp	d2,d0
	blt	8f
	mov	(I2_Y1,a1),d2
	cmp	d2,d0
	bge	8f
	mov	d0,d1
	mov	(I2_Y0,a1),d2
	sub	d2,d1
	mov	(I2_PITCH,a1),d2
	mul	d2,d1
	mov	(I2_BASE,a1),d2
	add	d2,d1
	mov	(I2_X0,a1),d2
	asl2	d2
	sub	d2,d1
8:	mov	d1,(I2_ROW,a1)
	ret	[],4

/* img2_px — a3 = render_row's sp (x at (28,a3), ctx at (8,a3), R G B at (56..58,a3)). Uses d0-d3 a0 a1 */
	.balign	2
img2_px:
	mov	(8,a3),a1
	mov	(I2_ROW,a1),d1
	cmp	0,d1
	beq	7f
	mov	(28,a3),d0                   /* x inside [x0, x1)? */
	mov	(I2_X0,a1),d2
	cmp	d2,d0
	blt	7f
	mov	(I2_X1,a1),d2
	cmp	d2,d0
	bge	7f
	asl2	d0
	add	d1,d0
	mov	d0,a0
	mov	(a0),d0                      /* A B G R (uncached word) */
	mov	a1,a0
	add	I2_TMP,a0
	movbu	d0,(3,a0)                    /* A */
	lsr	8,d0
	movbu	d0,(2,a0)                    /* B */
	lsr	8,d0
	movbu	d0,(1,a0)                    /* G */
	lsr	8,d0
	movbu	d0,(0,a0)                    /* R */
	call	blend_e,[],4
7:	ret	[],4

	.balign	4
bmp_header:                              /* 'BM', 1,036,854 B, data at 54; 720 x 480, 24 bpp, bottom-up */
	.byte	0x42,0x4d,0x36,0xd2,0x0f,0x00,0x00,0x00,0x00,0x00,0x36,0x00,0x00,0x00,0x28,0x00
	.byte	0x00,0x00,0xd0,0x02,0x00,0x00,0xe0,0x01,0x00,0x00,0x01,0x00,0x18,0x00,0x00,0x00
	.byte	0x00,0x00,0x00,0xd2,0x0f,0x00,0x13,0x0b,0x00,0x00,0x13,0x0b,0x00,0x00,0x00,0x00
	.byte	0x00,0x00,0x00,0x00,0x00,0x00
alpha_lut:                               /* round(a5 * 255 / 31), a5 = 0..31 */
	.byte	0,8,16,25,33,41,49,58,66,74,82,90,99,107,115,123
	.byte	132,140,148,156,165,173,181,189,197,206,214,222,230,239,247,255

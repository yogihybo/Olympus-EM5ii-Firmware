/* SPDX-License-Identifier: Apache-2.0
 * hud_dof.s — Live-view focus distance bar with depth of field (E-M5 II fw 4.1), notes/29 §13.
 * (The earlier text HUD is kept as tag hud-text-build8.)
 *
 *        0.5      1        2.5      5       10            30   ∞        <- labels: factory clock digits, our "."
 *                                                               m        <- and our ∞ over "m" (one image)
 *   [====|=====|=====[#####|#####]======|=======|===========|====]    <- bar: one image item, bitmap built here
 *                           ^ focus (white box), [###] depth of field (blue)
 * Scale: x = (32 log2(s mm) - L0) * SPAN / LSPAN (0.25 m .. 30 m), infinity at INF_X (tools/make_hud_bar_data.py).
 * The bar bitmap (fmt 0x03 RLE, 400 x 12, x 160..560) is written into one of two buffers in a scheap_phyalloc
 * block and given to the image item with its SetHandle (0x60bf0827); alternating buffers make every change a new
 * handle. No card file. The ∞ over "m" and the two "." are our own drawings (cc_profiles/hud_bar_data.inc).
 *
 * Hook site: 0x60bb43dc (`call 0x60cec1d1,[d2,a2,a3],168`) -> `jmp hud_hook` + 2 nops.
 * Code: sec4 "aud ..." (.text, 0x60d94af0) and sec2 "mvr ctrl ..." (.text2, 0x6064ac20); data: sec4 "movp trace"
 * (.rodata, 0x60dabd78), sec2 "mvr out" (.rodata2, 0x6064af08), "mdet ..." (.rodata3, 0x6062fdf4),
 * "---rec write commands---" (.rodata4, 0x6063dc20) and "sync upd osdm ..." (.rodata5, 0x605f96ac).
 *
 * State in P = *(BSS_PACK_PTR) at P + 7360..7483, zeroed once per boot (P is not cleared), marked "HUDB" at +120:
 *   +0 panel, +4 w[12] (bar, ∞ over m, two ".", 8 labels), +52 dist, +56 fl2, +60 av, +64 vis, +68 event code
 *   (saved before the filter), +72 dbg[0] (1 reached, 2 panel found, 4 drawn), +76 current panel, +80 its vtable,
 *   +84 buffer B, +88 flip, +92 x focus, +96 x near, +100 x far, +104 RLE writer {+104 lo, ...} (see S_* below)
 * Buffer B (8192 B): +0 / +20 records A / B, +40 / +44 handle words, +64 / +2176 bitmaps A / B (2112 B each).
 */
	.include "hud_bar_data.inc"

	.equ	HUD_OFF,        7360
	.equ	S_PANEL,        0
	.equ	S_W,            4
	.equ	S_DIST,         52
	.equ	S_FL2,          56
	.equ	S_AV,           60
	.equ	S_VIS,          64
	.equ	S_EVT,          68
	.equ	S_DBG0,         72
	.equ	S_DBG1,         76
	.equ	S_DBG2,         80
	.equ	S_BUF,          84
	.equ	S_FLIP,         88
	.equ	S_XF,           92
	.equ	S_XN,           96
	.equ	S_XR,           100
	.equ	S_LO,           104
	.equ	S_HI,           108
	.equ	S_K,            112
	.equ	S_PTR,          116
	.equ	S_MAGIC,        120
	.equ	STATE_MAGIC,    0x42445548           /* "HUDB" */
	.equ	NW,             12
	.equ	BAR_H,          12
	.equ	BAR_HDR,        ((BAR_H - 1) | ((BW - 1) << 12) | (0x03 << 24))  /* GAS: - binds looser than | and << */
	.equ	BUF_SIZE,       8192
	.equ	BITS_A,         64
	.equ	BITS_STRIDE,    2112                 /* >= 4 + 8 * ceil(12 rows * (BW / 4 + 8) / 6) = 2052 */
	.equ	ID_BAR,         496                  /* our IDs 496..507: stock Panel 10 uses up to 251 */
	.equ	PANEL10_ID,     10
	.equ	PANEL10_VTABLE, 0x60eb5ba0
	.equ	EVT_LV_TICK,    0xf001
	.equ	C_MARK,         4                    /* palette: white (as the firmware's pointer box) */
	.equ	INFO_SCREEN,    28                   /* setting: live view's INFO screen */
	.equ	C_EDGE,         16                   /* black */
	.equ	C_TRACK,        17                   /* black, 140 alpha */
	.equ	C_DOF,          51                   /* blue (20, 116, 248) */

	.ifdef	EXT_BLOCK                    /* in the feature block (ext/): Preset MF draws its marker over colour() */
	.global	pos_of, colour, render, create_hud_widget, set_vis_all, hud_items, emit
	.equ	COLOUR_FN, premf_colour
	.else
	.equ	COLOUR_FN, colour
	.endif

	.section .text
	.balign	2
	.global	hud_hook
hud_hook:
	mov	(BSS_PACK_PTR),a1            /* event code from before the filter (it may consume the record) */
	cmp	0,a1
	beq	1f
	mov	(a3),d1
	mov	d1,(HUD_OFF+S_EVT,a1)
1:	mov	a3,a0
	call	EVENT_FILTER,[d2,a2,a3],168
	mov	(BSS_PACK_PTR),a1
	cmp	0,a1
	beq	.Lhook_done
	movhu	(0x615f7be0),d1
	cmp	PANEL10_ID,d1
	.ifdef	EXT_BLOCK
	beq	2f
	cmp	240,d1                       /* the Preset MF screen, once its bar is built (PMF_FL bit 4): on every */
	bne	.Lhook_done                  /* message, so the focus mark follows the lens there too (notes/45 §39) */
	btst	16,(PMF_FL)
	beq	.Lhook_done
	add	-8,sp
	mov	d0,(4,sp)
	btst	32,(PMF_FL)                  /* the target too, after a half-press and until the dial turns */
	beq	3f
	call	premf_take,[],0
	mov	(BSS_PACK_PTR),a1
3:	bra	4f
2:
	.else
	bne	.Lhook_done
	.endif
	mov	(HUD_OFF+S_EVT,a1),d1
	cmp	EVT_LV_TICK,d1
	bne	.Lhook_done
	add	-8,sp
	mov	d0,(4,sp)
4:	mov	a1,a0
	call	hud_update,[],0
	mov	(4,sp),d0
	add	8,sp
.Lhook_done:
	jmp	EVF_RESUME

/* hud_update(pack_ptr in a0). Frame: (16) scratch, (64) s, (68) fl2, (72) av, (76) N_256, (80) near, (84) H */
hud_update:
	movm	[d2,d3,a2,a3],(sp)
	add	-92,sp
	add	HUD_OFF,a0
	mov	a0,a2                        /* a2 = state */
	mov	(S_MAGIC,a2),d0              /* zero the state once per boot */
	cmp	STATE_MAGIC,d0
	beq	1f
	mov	a2,a0
	mov	S_MAGIC/4,d1
	clr	d0
2:	mov	d0,(a0)
	add	4,a0
	add	-1,d1
	bne	2b
	mov	STATE_MAGIC,d0
	mov	d0,(S_MAGIC,a2)
1:	mov	1,d0
	mov	d0,(S_DBG0,a2)
	.ifdef	EXT_BLOCK
	movhu	(0x615f7be0),d0              /* the Preset MF screen: premf_build made the widgets */
	cmp	240,d0
	beq	.Lwidgets_ok
	.endif

	call	GetGScreen,[],0              /* Panel 10 = GScreen + 412 */
	cmp	0,a0
	beq	.Lret
	mov	(412,a0),a0
	cmp	0,a0
	beq	.Lret
	mov	(a0),d0
	cmp	PANEL10_VTABLE,d0
	bne	.Lret
	mov	a0,a3
	mov	2,d0
	mov	d0,(S_DBG0,a2)

	mov	(S_BUF,a2),d0                /* bar buffers, once per boot */
	cmp	0,d0
	bne	3f
	call	alloc_buffers,[],0
	mov	(S_BUF,a2),d0
	cmp	0,d0
	beq	.Lret
3:
	mov	(S_PANEL,a2),d0              /* same panel only if its child ID_BAR is still ours */
	cmp	d0,a3
	bne	.Lcreate
	mov	a3,a0
	mov	ID_BAR,d0
	mov	GPanel_GetChild,a1
	calls	(a1)
	mov	(S_W,a2),d0
	cmp	d0,a0
	beq	.Lwidgets_ok

.Lcreate:
	mov	a3,(S_PANEL,a2)
	clr	d3
.Lmk:	mov	d3,d0                        /* hud_items: {descriptor, kind, argument} (12 B) */
	mov	d0,d1
	add	d1,d1
	add	d1,d0
	asl2	d0
	add	hud_items,d0
	mov	d0,a0
	mov	(8,a0),d2                    /* argument */
	mov	(4,a0),d1
	mov	d1,(16,sp)                   /* kind: 0 bar, 1 handle, 2 text */
	mov	(0,a0),a1
	call	create_hud_widget,[],0
	mov	d3,d0
	asl2	d0
	add	a2,d0
	mov	d0,a1
	mov	a0,(S_W,a1)
	cmp	0,a0
	beq	5f
	mov	(16,sp),d0
	cmp	1,d0
	bne	4f
	clr	d0                           /* ∞: our static image */
	mov	d2,a1
	call	SetHandle,[],0
	bra	5f
4:	cmp	2,d0
	bne	5f
	mov	d2,a1                        /* label text, once */
	call	SetText8013,[],0
5:	inc	d3
	cmp	NW,d3
	bcs	.Lmk
	clr	d0
	mov	d0,(S_DIST,a2)
	.ifdef	EXT_BLOCK
	mov	-1,d0                        /* new widgets: shown or not unknown, so the first pass sets them either way (Off) */
	.endif
	mov	d0,(S_VIS,a2)

.Lwidgets_ok:
	.ifdef	EXT_BLOCK
	movhu	(0x615f7be0),d0              /* the Preset MF screen's scale is this bar too: it keeps its focus and */
	cmp	240,d0                       /* depth of field whatever the settings below */
	beq	1f
	call	cf_bits,[d2,d3],12           /* Custom Features > Distance Bar Off: hidden in live view (block.s) */
	btst	1,d0
	beq	.Lno_dist
	mov	INFO_SCREEN,d0               /* as the camera's own readouts: on INFO's standard screen only, not on */
	call	GETTER_W,[],4                /* Image Only (0), the histogram (17), the level gauge (18) or keystone (16) */
	exthu	d0
	cmp	1,d0
	bne	.Lno_dist
	call	half_bar,[],4                /* Hide Info on Half-Press, All Screens: hidden while half-pressed */
	cmp	0,d0
	bne	.Lno_dist
1:
	.endif
	clr	d0                           /* lens record, or 0 when no electronic lens is connected */
	call	LensInfoGet,[d2],8           /* (the stock connection flag; a manual lens hides the bar) */
	cmp	0,a0                         /* focus distance (mm), focal length (half-mm), aperture */
	beq	.Lno_dist
	mov	(12,a0),d0
	mov	d0,(64,sp)
	cmp	0,d0
	beq	.Lno_dist
	call	GetEffFocalHalfMm,[a2],8
	mov	d0,(68,sp)
	cmp	0,d0
	beq	.Lno_dist
	mov	0xa03a,d0
	clr	d1
	mov	0,a0
	call	PROP_GET,[d2,d3],12
	mov	d0,(72,sp)

	mov	(S_VIS,a2),d0                /* unchanged and visible: nothing to do */
	cmp	1,d0
	bne	.Lredraw
	mov	(64,sp),d0
	mov	(S_DIST,a2),d1
	cmp	d1,d0
	bne	.Lredraw
	mov	(68,sp),d0
	mov	(S_FL2,a2),d1
	cmp	d1,d0
	bne	.Lredraw
	mov	(72,sp),d0
	mov	(S_AV,a2),d1
	cmp	d1,d0
	beq	.Lret

.Lredraw:
	mov	(64,sp),d0
	mov	d0,(S_DIST,a2)
	mov	(68,sp),d0
	mov	d0,(S_FL2,a2)
	mov	(72,sp),d0
	mov	d0,(S_AV,a2)

	mov	(64,sp),d0                   /* focus, and no depth-of-field span until it is known */
	call	pos_of,[],0
	mov	d0,(S_XF,a2)
	mov	d0,(S_XN,a2)
	mov	d0,(S_XR,a2)
	mov	(72,sp),d0                   /* N_256; H - f = fl2^2 * 4267 / N_256 (c = 0.015 mm) */
	call	AvToF256,[],4
	cmp	0,d0
	beq	.Ldraw
	mov	d0,(76,sp)
	mov	(68,sp),d0
	mulu	d0,d0
	mov	4267,d1
	mulu	d1,d0
	mov	mdr,d1
	mov	(76,sp),a1
	call	div64_32,[],0
	mov	(68,sp),d1
	lsr	1,d1
	mov	d0,a3                        /* a3 = H - f */
	add	d1,d0
	mov	d0,(84,sp)                   /* H */
	mov	(64,sp),d2
	cmp	-1,d2
	bne	6f
	call	pos_of,[],0                  /* focused at infinity: near = H, far = infinity */
	mov	d0,(S_XN,a2)
	mov	INF_X,d0
	mov	d0,(S_XR,a2)
	bra	.Ldraw
6:	mov	a3,d1                        /* near = s (H - f) / (H + s - 2f) */
	mov	d2,d0
	mulu	d1,d0
	mov	mdr,d1
	mov	(84,sp),a1
	add	d2,a1
	mov	(68,sp),d2
	sub	d2,a1
	call	div64_32,[],0
	call	pos_of,[],0
	mov	d0,(S_XN,a2)
	mov	INF_X,d0
	mov	d0,(S_XR,a2)
	mov	(64,sp),d2                   /* far = s (H - f) / (H - s), infinity if s >= H or too large */
	mov	(84,sp),d0
	cmp	d0,d2
	bcc	.Ldraw
	mov	a3,d1
	mov	d2,d0
	mulu	d1,d0
	mov	mdr,d1
	mov	(84,sp),a1
	sub	d2,a1
	cmp	a1,d1
	bcc	.Ldraw
	call	div64_32,[],0
	call	pos_of,[],0
	mov	d0,(S_XR,a2)

.Ldraw:
	call	render,[],0                  /* a0 = handle of the new bitmap */
	mov	a0,a1
	mov	(S_W,a2),a0
	cmp	0,a0
	beq	7f
	clr	d0
	call	SetHandle,[],0
7:	mov	(S_VIS,a2),d0
	cmp	1,d0
	beq	.Lret
	mov	1,d0
	call	set_vis_all,[],0
	mov	1,d0
	mov	d0,(S_VIS,a2)
	mov	4,d0
	mov	d0,(S_DBG0,a2)
	bra	.Lret

.Lno_dist:
	.ifdef	EXT_BLOCK
	movhu	(0x615f7be0),d0              /* the Preset MF screen keeps its bar */
	cmp	240,d0
	beq	.Lret
	.endif
	mov	(S_VIS,a2),d0
	cmp	0,d0
	beq	.Lret
	clr	d0
	call	set_vis_all,[],0
	clr	d0
	mov	d0,(S_VIS,a2)
.Lret:
	ret	[d2,d3,a2,a3],108

/* set_vis_all(d0 = 0 / 1), a2 = state */
set_vis_all:
	movm	[d2,d3],(sp)
	add	-4,sp
	mov	d0,d2
	clr	d3
1:	mov	d3,d0
	asl2	d0
	add	a2,d0
	mov	d0,a0
	mov	(S_W,a0),a0
	mov	d2,d0
	call	SetVisible,[d2,d3,a2],16
	inc	d3
	cmp	NW,d3
	bcs	1b
	ret	[d2,d3],12

/* a0 = create_hud_widget(panel = a3, descriptor = a1); class from the descriptor; preserves a2, a3 */
create_hud_widget:
	movm	[a2],(sp)
	add	-4,sp
	movhu	(a1),d0
	mov	a3,d1
	call	CreateInstance,[d2,a2,a3],24
	cmp	0,a0
	beq	1f
	mov	a0,a2
	mov	a0,a1
	mov	a3,a0
	call	GPanel_AddChild,[a2],8
	mov	a2,a0
	mov	a3,a1
	call	GControl_OnCreate,[],0
	mov	a2,a0
1:	ret	[a2],8

/* alloc_buffers(a2 = state): B = scheap_phyalloc(4096); records A / B and their handle words */
alloc_buffers:
	movm	[d2,a2],(sp)
	add	-4,sp
	mov	BUF_SIZE,d0
	call	SCHEAP_PHYALLOC,[],4
	cmp	0,a0
	beq	9f
	mov	a0,(S_BUF,a2)
	mov	a0,a1                        /* a1 = record, d2 = bitmap */
	mov	a0,d2
	add	BITS_A,d2
	mov	2,d1
1:	mov	0x0E,d0
	movhu	d0,(0,a1)
	mov	BW,d0
	movhu	d0,(2,a1)
	mov	BAR_H,d0
	movhu	d0,(4,a1)
	mov	8,d0
	movhu	d0,(6,a1)
	clr	d0
	mov	d0,(8,a1)
	mov	d0,(12,a1)
	mov	d2,(16,a1)
	add	BITS_STRIDE,d2
	add	20,a1
	add	-1,d1
	bne	1b
	mov	a0,(40,a0)                   /* handle words -> records */
	mov	a0,d0
	add	20,d0
	mov	d0,(44,a0)
9:	ret	[d2,a2],12

/* a0 = render(a2 = state): next bitmap (A / B) of the bar for S_XF / S_XN / S_XR; returns its handle */
render:
	movm	[d2,d3,a2,a3],(sp)
	add	-12,sp
	mov	(S_FLIP,a2),d0
	xor	1,d0
	mov	d0,(S_FLIP,a2)
	mov	(S_BUF,a2),a3
	mov	d0,d1                        /* record = B + 20 flip, bitmap = its +16 */
	asl2	d1
	add	d1,d0
	asl2	d0
	add	a3,d0
	mov	d0,a3
	mov	(16,a3),a0
	mov	BAR_HDR,d0
	mov	d0,(a0)
	add	4,a0
	mov	a0,(S_PTR,a2)
	clr	d0
	mov	d0,(S_K,a2)
	clr	d2                           /* row */
1:	clr	d3                           /* x */
2:	mov	d3,d0
	mov	d2,d1
	call	COLOUR_FN,[],0
	mov	d0,(4,sp)                    /* colour */
	mov	1,d0
	mov	d0,(8,sp)                    /* run */
3:	mov	(8,sp),d0
	cmp	4,d0
	bcc	4f
	add	d3,d0
	cmp	BW,d0
	bcc	4f
	mov	d2,d1
	call	COLOUR_FN,[],0
	mov	(4,sp),d1
	cmp	d1,d0
	bne	4f
	mov	(8,sp),d0
	inc	d0
	mov	d0,(8,sp)
	bra	3b
4:	mov	(4,sp),d0
	asl2	d0
	mov	(8,sp),d1
	add	-1,d1
	or	d1,d0
	call	emit,[],0
	mov	(8,sp),d0
	add	d0,d3
	cmp	BW,d3
	bcs	2b
	inc	d2
	cmp	BAR_H,d2
	bcs	1b
	mov	(S_K,a2),d0                  /* flush a part-filled word pair */
	cmp	0,d0
	beq	5f
	mov	(S_PTR,a2),a0
	mov	(S_LO,a2),d0
	mov	d0,(a0)
	mov	(S_HI,a2),d0
	mov	d0,(4,a0)
	add	8,a0
	mov	a0,(S_PTR,a2)
5:	mov	(S_PTR,a2),d0                /* record size = bytes written */
	mov	(16,a3),d1
	sub	d1,d0
	mov	d0,(12,a3)
	mov	(S_FLIP,a2),d0               /* handle word = B + 40 + 4 flip */
	asl2	d0
	add	40,d0
	mov	(S_BUF,a2),d1
	add	d1,d0
	mov	d0,a0
	ret	[d2,d3,a2,a3],28

/* ---- sec2 cave: scale position and pixel colour ---- */
	.section .text2, "ax"
	.balign	2

/* d0 = pos_of(d0 = mm): bar x (0 .. SPAN, INF_X for 0xffffffff); clobbers d1, a0, mdr: returns with
 * `ret [],0` (the return address the call stored at (sp)), not `retf` (mdr is used by mulu / divu) */
pos_of:
	cmp	-1,d0
	bne	1f
	mov	INF_X,d0
	ret	[],0
1:	cmp	0,d0
	beq	4f
	mov	31,d1                        /* d1 = leading bit, d0 normalised */
2:	cmp	0,d0
	blt	3f
	add	d0,d0
	add	-1,d1
	bra	2b
3:	asl	5,d1                         /* L = 32 m + log_frac[next 5 bits] */
	lsr	26,d0
	and	31,d0
	mov	d0,a0
	add	log_frac,a0
	movbu	(a0),d0
	add	d1,d0
	add	-L0,d0
	blt	4f
	mov	SPAN,d1
	mulu	d1,d0
	clr	d1
	mov	d1,mdr
	mov	LSPAN,d1
	divu	d1,d0
	cmp	SPAN,d0
	bls	5f
	mov	SPAN,d0
5:	ret	[],0
4:	clr	d0
	ret	[],0

/* d0 = colour(d0 = x, d1 = row), a2 = state; clobbers a0 */
colour:
	mov	(S_XF,a2),a0                 /* focus mark: the exposure pointer's box (firmware image 1089): */
	add	-2,a0                        /* 4 px white (xf - 1 .. xf + 2) in rows 3 .. 8, black sides; the */
	sub	a0,d0                        /* track's edge rows 2 and 9 close it: 6 x 8 */
	cmp	6,d0
	bcc	8f
	cmp	3,d1
	bcs	8f
	cmp	BAR_H-4,d1
	bhi	8f
	cmp	0,d0
	beq	3f
	cmp	5,d0
	beq	3f
	mov	C_MARK,d0
	retf	[],0
8:	add	a0,d0
1:	cmp	2,d1
	beq	3f
	cmp	BAR_H-3,d1
	beq	3f
	cmp	2,d1
	bcs	5f
	cmp	BAR_H-3,d1
	bhi	5f
	mov	(S_XN,a2),a0                 /* track rows: depth of field or track */
	cmp	a0,d0
	bcs	2f
	mov	(S_XR,a2),a0
	cmp	a0,d0
	bhi	2f
	mov	C_DOF,d0
	retf	[],0
2:	mov	C_TRACK,d0
	retf	[],0
3:	mov	C_EDGE,d0
	retf	[],0
5:	clr	d0
	retf	[],0

/* emit(d0 = 10-bit code), a2 = state: six codes per little-endian u64 at S_PTR; clobbers d0, d1, a0 */
emit:
	mov	(S_K,a2),d1
	cmp	0,d1
	bne	1f
	mov	d0,(S_LO,a2)
	clr	d0
	mov	d0,(S_HI,a2)
	bra	8f
1:	cmp	1,d1
	bne	2f
	asl	10,d0
	bra	7f
2:	cmp	2,d1
	bne	3f
	asl	20,d0
	bra	7f
3:	cmp	3,d1
	bne	4f
	mov	d0,a0
	asl	30,d0
	mov	(S_LO,a2),d1
	or	d1,d0
	mov	d0,(S_LO,a2)
	mov	a0,d0
	lsr	2,d0
	mov	d0,(S_HI,a2)
	bra	8f
4:	cmp	4,d1
	bne	5f
	asl	8,d0
	bra	6f
5:	asl	18,d0                        /* k = 5: last code, write the pair */
	mov	(S_HI,a2),d1
	or	d1,d0
	mov	(S_PTR,a2),a0
	mov	(S_LO,a2),d1
	mov	d1,(a0)
	mov	d0,(4,a0)
	add	8,a0
	mov	a0,(S_PTR,a2)
	clr	d0
	mov	d0,(S_K,a2)
	retf	[],0
6:	mov	(S_HI,a2),d1                 /* hi |= d0 */
	or	d1,d0
	mov	d0,(S_HI,a2)
	bra	8f
7:	mov	(S_LO,a2),d1                 /* lo |= d0 */
	or	d1,d0
	mov	d0,(S_LO,a2)
8:	mov	(S_K,a2),d0
	inc	d0
	mov	d0,(S_K,a2)
	retf	[],0

	.section .rodata4, "a"
/* div64_32 (code, kept in a data cave: the code caves are full): unsigned (d1:d0) / a1 -> q = d0, r = d1 (needs d1 < a1); clobbers d2, d3 */
div64_32:
	mov	32,d3
1:	add	d0,d0
	addc	d1,d1
	bcs	2f
	cmp	a1,d1
	bcs	3f
2:	sub	a1,d1
	or	1,d0
3:	add	-1,d3
	bne	1b
	retf	[],0

	.balign	4
inf_handle:	.long	inf_record
inf_record:	.hword	0x0E, INF_W, INF_H, 8
	.long	0, INF_SIZE, inf_bits + 0x40000000   /* uncached alias, as the stock records */
key_zero:	.long	0, 0                        /* one 8-B key record shared by our widgets (stock keys are zeros) */
extra:		.long	0, 0xffff0000
list_one:	.hword	0xffff, 0, 7, 0, 7, 0, 1147, 0       /* one entry; our handle replaces the image */

	.section .rodata

/* Layout on Panel 10 (640 x 480): bar at x 160..560, y 398, labels above it (22-px factory digits) */
	.equ	BAR_X0, 160
	.equ	BAR_Y,  398
	.equ	LAB_Y,  374
	.equ	DOT_Y,  16                    /* dot ink rows LAB_Y + 17..19, on the digits' bottom row (SHOT0060) */
	.macro	RECT x, y, w, h
	.hword	\x, \y, \w, \h, \x, \y, \w, \h
	.endm
rect_bar:	RECT BAR_X0, BAR_Y, BW, BAR_H
rect_inf:	RECT BAR_X0 + BW - INF_W / 2, LAB_Y + 1, INF_W, INF_H     /* ∞ over "m", centred over the bar end (x 560) */
rect_dot:	RECT BAR_X0 + DOT0_X, LAB_Y + DOT_Y, DOT_W, DOT_H  /* "0.5", on the digits' baseline */

/* digit widget (24 B), from the stock readouts (shutter id 43; style 0x0e as the clock, id 92): label k at LABk_X */
	.macro	DIGITS id, x, key
	.hword	0x8013, \id
	.long	1f
	.long	1
	.long	\key
	.hword	2, 0, 0x0e, 4                 /* style 0x0e: the clock's digits (no ".": 0.5 is "0", our dot, "5") */
1:	.hword	BAR_X0 + \x, LAB_Y, 40, 22, BAR_X0 + \x, LAB_Y, 40, 22
	.endm
/* image item (88 B), from the stock "ISO-A" item (id 159) */
	.macro	IMAGE id, rect, key
	.hword	0x8003, \id
	.long	\rect
	.hword	9, 5
	.long	\key
	.long	2, 0, 0, 0, 0
	.byte	1, 1, 0, 0
	.long	0, 0, 1
	.byte	2, 1, 0, 0
	.long	list_one
	.long	extra
	.long	0, 0, 100, 1, 0, 0
	.endm
	.balign	4
desc_bar:	IMAGE 496, rect_bar, key_zero
desc_inf:	IMAGE 497, rect_inf, key_zero
	.balign	4
desc_dot:	IMAGE 498, rect_dot, key_zero
	.balign	4
desc_l0a:	DIGITS 500, LAB0A_X, key_zero
	.balign	4
desc_l0b:	DIGITS 501, LAB0B_X, key_zero
	.balign	4
desc_l1:	DIGITS 502, LAB1_X, key_zero
	.balign	4
desc_l2a:	DIGITS 503, LAB2A_X, key_zero
	.balign	4
desc_l2b:	DIGITS 504, LAB2B_X, key_zero
	.balign	4
desc_l3:	DIGITS 505, LAB3_X, key_zero
	.balign	4
desc_l4:	DIGITS 506, LAB4_X, key_zero
	.balign	4
desc_l5:	DIGITS 507, LAB5_X, key_zero

/* sec2 cave 7 ("sync upd osdm ..."): the decimal point of "2.5" */
	.section .rodata5, "a"
	.balign	4
desc_dot2:	IMAGE 499, rect_dot2, key_zero
rect_dot2:	RECT BAR_X0 + DOT2_X, LAB_Y + DOT_Y, DOT_W, DOT_H

	.section .rodata2, "a"
	.balign	4
/* widgets: {descriptor, kind (1 static image handle, 2 digit text), argument}; the bar's handle changes on each render */
hud_items:
	.long	desc_bar, 1, clear_handle        /* the bar: transparent until render's handle */
	.long	desc_inf, 1, inf_handle
	.long	desc_dot, 1, dot_handle
	.long	desc_dot2, 1, dot_handle
	.long	desc_l0a, 2, t_0
	.long	desc_l0b, 2, t_5
	.long	desc_l1, 2, t_1
	.long	desc_l2a, 2, t_2
	.long	desc_l2b, 2, t_5
	.long	desc_l3, 2, t_5
	.long	desc_l4, 2, t_10
	.long	desc_l5, 2, t_30


/* sec2 cave 5 ("mdet debugging tools"): label texts and the decimal point (dot_bits from hud_bar_data.inc) */
	.section .rodata3, "a"
	.balign	4
dot_handle:	.long	dot_record
dot_record:	.hword	0x0E, DOT_W, DOT_H, 8
	.long	0, DOT_SIZE, dot_bits + 0x40000000
t_0:	.hword	0x30, 0
t_1:	.hword	0x31, 0
t_2:	.hword	0x32, 0
t_5:	.hword	0x35, 0
t_10:	.hword	0x31, 0x30, 0
t_30:	.hword	0x33, 0x30, 0
/* the bar's placeholder until its first render: 1 x 1, transparent (palette 0). Without it the bar showed
 * list_one's stock image 1147 (mode letter P) for a moment when it first appeared (2026-12-16) */
	.balign	4
clear_handle:	.long	clear_record
clear_record:	.hword	0x0E, 1, 1, 8
	.long	0, 12, clear_bits + 0x40000000
clear_bits:	.long	0x03000000                   /* h 1, w 1, fmt 0x03 */
	.hword	0                                    /* code 0: colour 0, run 1 */


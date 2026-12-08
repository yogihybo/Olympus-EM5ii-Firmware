/* SPDX-License-Identifier: Apache-2.0
 * hud_dof.s — Live-view focus distance & depth-of-field readout (E-M5 II fw 4.1), notes/29 §11.
 *
 * Per readout three Panel 10 widgets, stacked like fenykl ("FD" / "2.15" / "m"):
 *   header  image item (class 0x8003, as the stock "ISO" label): "FD" / "DoF"
 *   value   digit widget (class 0x8013, as the stock shutter / aperture readouts): factory live-view digits
 *   unit    image item with 5 entries mm / cm / m / km / inf, chosen with SetIndex
 * The letter images are fenykl-style renderings of the camera's own UI font, read once from C:\E118MOD\HUD.BIN
 * (tools/make_hud_bin.py, built from the user's own firmware file) and given to the image items with the image
 * item's own SetHandle (0x60bf0827), the equivalent of fenykl's fw_gui_image_set_handle. Image items and digit
 * widgets are redrawn and erased by the GUI.
 *
 * Hook site: 0x60bb43dc (`call 0x60cec1d1,[d2,a2,a3],168`, 7 B) -> `jmp hud_hook` + 2 nops.
 * Code: sec4 "aud device driver debugging tools" (0x60d94af0, 981 B) and, for the formatter, sec2 "mvr ctrl debug
 * commands" (0x6064ac20, .text2, 301 B). Data: sec4 "movp trace" (0x60dabd78, 910 B) via .rodata.
 *
 * State in P = *(BSS_PACK_PTR) at P + 7360..7431 (zeroed on first use, marked "HUDS" at +68):
 *   +0 panel, +4 w[6] (FD header, FD value, FD unit, DoF header, DoF value, DoF unit; 0 = not created),
 *   +28 last_dist, +32 last_fl2, +36 last_av, +40 vis_state, +44 event code (saved before the filter),
 *   +48 dbg[0] (1 reached, 2 panel found, 3 images loaded, 4 drawn and visible), +52 current panel, +56 its vtable,
 *   +60 HUD.BIN buffer, +64 load state (0 not tried, 1 loaded, 2 failed: no HUD this boot)
 */
	.equ	HUD_OFF,        7360
	.equ	S_PANEL,        0
	.equ	S_W,            4
	.equ	S_DIST,         28
	.equ	S_FL2,          32
	.equ	S_AV,           36
	.equ	S_VIS,          40
	.equ	S_EVT,          44
	.equ	S_DBG0,         48
	.equ	S_DBG1,         52
	.equ	S_DBG2,         56
	.equ	S_BUF,          60
	.equ	S_LOAD,         64
	.equ	S_MAGIC,        68                   /* "HUDS" once the state is zeroed (P is not cleared) */
	.equ	STATE_MAGIC,    0x53445548
	.equ	NW,             6
	.equ	NIMG,           7
	.equ	HUD_MAGIC,      0x31445548           /* "HUD1" */
	.equ	HUD_MAX,        4096
	.equ	ID_FD_HDR,      496                  /* our IDs 496..501: stock Panel 10 uses up to 251 */
	.equ	PANEL10_ID,     10
	.equ	PANEL10_VTABLE, 0x60eb5ba0
	.equ	EVT_LV_TICK,    0xf001

	.section .text
	.balign	2
	.global	hud_hook
hud_hook:
	/* event code from BEFORE the filter (it may consume the record); no register is free across the call */
	mov	(BSS_PACK_PTR),a1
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
	bne	.Lhook_done
	mov	(HUD_OFF+S_EVT,a1),d1
	cmp	EVT_LV_TICK,d1
	bne	.Lhook_done
	add	-8,sp
	mov	d0,(4,sp)
	mov	a1,a0
	call	hud_update,[],0
	mov	(4,sp),d0
	add	8,sp
.Lhook_done:
	jmp	EVF_RESUME

/* hud_update(pack_ptr in a0). Frame: (16..63) value text, (64) s, (68) fl2, (72) av, (76) N_256, (80) near, (84) H */
hud_update:
	movm	[d2,d3,a2,a3],(sp)
	add	-92,sp
	add	HUD_OFF,a0
	mov	a0,a2                        /* a2 = state */
	/* P is not cleared when allocated (camera: old heap bytes in P+7360..): zero the state once per boot */
	mov	(S_MAGIC,a2),d0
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

	call	GetGScreen,[],0              /* Panel 10 = GScreen + 412 (vtable +536 getter) */
	cmp	0,a0
	beq	.Lret
	mov	(412,a0),a0
	mov	a0,(S_DBG1,a2)
	cmp	0,a0
	beq	.Lret
	mov	(a0),d0
	mov	d0,(S_DBG2,a2)
	cmp	PANEL10_VTABLE,d0
	bne	.Lret
	mov	a0,a3                        /* a3 = Panel 10 */
	mov	2,d0
	mov	d0,(S_DBG0,a2)

	mov	(S_LOAD,a2),d0               /* letter images, once per boot */
	cmp	0,d0
	bne	1f
	call	load_images,[],0
1:	mov	(S_LOAD,a2),d0
	cmp	1,d0
	bne	.Lret
	mov	3,d0
	mov	d0,(S_DBG0,a2)

	mov	(S_PANEL,a2),d0              /* same panel only if its child ID_FD_HDR is still ours */
	cmp	d0,a3
	bne	.Lcreate
	mov	a3,a0
	mov	ID_FD_HDR,d0
	mov	GPanel_GetChild,a1
	calls	(a1)
	mov	(S_W,a2),d0
	cmp	d0,a0
	beq	.Lwidgets_ok

.Lcreate:
	mov	a3,(S_PANEL,a2)              /* first: a failed widget is never retried on this panel */
	clr	d3
.Lmk:	mov	d3,d0
	asl	3,d0
	add	hud_items,d0                 /* {descriptor, first image << 8 | image count} */
	mov	d0,a0
	mov	(4,a0),d2
	mov	(0,a0),a1
	call	create_hud_widget,[],0
	mov	d3,d0
	asl2	d0
	add	a2,d0
	mov	d0,a1
	mov	a0,(S_W,a1)
	cmp	0,a0
	beq	3f
	mov	a0,(16,sp)                   /* widget */
	mov	d2,d0
	and	0xff,d0                      /* image count (0 for the digit widget) */
	mov	d0,(20,sp)
	lsr	8,d2                         /* first image */
	clr	d0
2:	mov	(20,sp),d1
	cmp	d1,d0
	bcc	3f
	mov	d0,(24,sp)
	mov	d2,d1                        /* handle = B + 8 + 4 * (first image + entry) */
	add	d0,d1
	asl2	d1
	add	8,d1
	mov	(S_BUF,a2),a1
	add	d1,a1
	mov	(16,sp),a0
	call	SetHandle,[],0               /* a0 item, d0 entry, a1 handle */
	mov	(24,sp),d0
	inc	d0
	bra	2b
3:	inc	d3
	cmp	NW,d3
	bcs	.Lmk
	clr	d0
	mov	d0,(S_DIST,a2)
	mov	d0,(S_VIS,a2)

.Lwidgets_ok:
	mov	(0xa1c00608),a0              /* focus distance (mm), focal length (half-mm), aperture */
	cmp	0,a0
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

	mov	a2,a0                        /* FD: w[1], w[2] */
	add	S_W+4,a0
	mov	(64,sp),d0
	call	show_dist,[],0

	mov	(64,sp),d0                   /* DoF, circle of confusion 0.015 mm */
	cmp	-1,d0
	beq	.Ldof_inf
	mov	(72,sp),d0
	call	AvToF256,[],4
	cmp	0,d0
	beq	.Ldof_inf
	mov	d0,(76,sp)
	mov	(68,sp),d0                   /* H - f = fl2^2 * 4267 / N_256 */
	mulu	d0,d0
	mov	4267,d1
	mulu	d1,d0
	mov	mdr,d1
	mov	(76,sp),a1
	call	div64_32,[],0
	mov	(68,sp),d1
	lsr	1,d1
	mov	d0,a3                        /* a3 = H - f */
	add	d1,d0                        /* H */
	mov	(64,sp),d2
	cmp	d0,d2
	bcc	.Ldof_inf
	mov	d0,(84,sp)
	mov	a3,d1                        /* near = s (H - f) / (H + s - 2f) */
	mov	d2,d0
	mulu	d1,d0
	mov	mdr,d1
	mov	(84,sp),a1
	add	d2,a1
	mov	(68,sp),d2
	sub	d2,a1
	call	div64_32,[],0
	mov	d0,(80,sp)
	mov	(64,sp),d2                   /* far = s (H - f) / (H - s) */
	mov	a3,d1
	mov	d2,d0
	mulu	d1,d0
	mov	mdr,d1
	mov	(84,sp),a1
	sub	d2,a1
	cmp	a1,d1
	bcc	.Ldof_inf
	call	div64_32,[],0
	mov	(80,sp),d1
	sub	d1,d0
	bra	.Ldof_show
.Ldof_inf:
	mov	-1,d0
.Ldof_show:
	mov	a2,a0                        /* DoF: w[4], w[5] */
	add	S_W+16,a0
	call	show_dist,[],0

	mov	(S_VIS,a2),d0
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
	mov	(S_VIS,a2),d0
	cmp	0,d0
	beq	.Lret
	clr	d0
	call	set_vis_all,[],0
	clr	d0
	mov	d0,(S_VIS,a2)
.Lret:
	ret	[d2,d3,a2,a3],108

/* show_dist(a0 = &w[value] (unit item follows), d0 = mm): value text and unit image */
show_dist:
	movm	[d2,d3,a2],(sp)
	add	-36,sp                       /* (4..35) = 16-char UTF-16 buffer */
	mov	a0,a2
	mov	sp,a0
	add	4,a0
	call	fmt_value,[],0               /* d0 = unit index */
	mov	d0,d3
	mov	(0,a2),a0
	cmp	0,a0
	beq	1f
	mov	sp,a1
	add	4,a1
	call	SetText8013,[],0
1:	mov	(4,a2),a0
	cmp	0,a0
	beq	2f
	mov	d3,d0
	call	SetIndex,[],0
2:	ret	[d2,d3,a2],48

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

/* load_images(a2 = state): C:\E118MOD\HUD.BIN -> scheap_phyalloc buffer; fix up records and handle words.
 * Frame: (4) buffer, (8) size_hi, (12) size_lo. Sets S_LOAD = 1 (and S_BUF) or 2. */
load_images:
	movm	[d2,d3,a2,a3],(sp)
	add	-16,sp
	mov	2,d0
	mov	d0,(S_LOAD,a2)
	mov	hud_path,a0
	mov	sp,a1
	add	8,a1
	mov	sp,a3
	mov	a3,d0
	add	12,d0
	call	FILEIF_FSIZE,[d2,d3,a2,a3],0x2c
	cmp	0,d0
	bne	9f
	mov	(8,sp),d0
	cmp	0,d0
	bne	9f
	mov	(12,sp),d2                   /* size */
	cmp	64,d2
	bcs	9f
	cmp	HUD_MAX,d2
	bhi	9f
	mov	HUD_MAX,d0
	call	SCHEAP_PHYALLOC,[],4
	cmp	0,a0
	beq	9f
	mov	a0,(4,sp)
	mov	hud_path,a0
	mov	mode_r,a1
	call	FILEIF_FOPEN,[],4
	mov	a0,a3
	cmp	0,a3
	beq	8f
	mov	(4,sp),a0
	mov	1,d0
	mov	d2,d1
	mov	a3,a1
	call	FILEIF_FREAD,[d2,d3,a2,a3],0x18
	mov	d0,d3
	mov	a3,a0
	call	FILEIF_FCLOSE,[d2,a2,a3],0x10
	cmp	d2,d3
	bne	8f
	mov	(4,sp),a1                    /* a1 = B */
	mov	(a1),d0
	cmp	HUD_MAGIC,d0
	bne	8f
	mov	(4,a1),d0
	cmp	NIMG,d0
	bne	8f
	mov	a1,a0                        /* a0 = record 0, a3 = handle word 0 */
	add	8+4*NIMG,a0
	mov	a1,a3
	add	8,a3
	clr	d3
1:	mov	(16,a0),d0                   /* bitmap offset -> address */
	mov	a1,d1
	add	d1,d0
	mov	d0,(16,a0)
	mov	a0,(a3)
	add	20,a0
	add	4,a3
	inc	d3
	cmp	NIMG,d3
	bcs	1b
	mov	a1,(S_BUF,a2)
	mov	1,d0
	mov	d0,(S_LOAD,a2)
	bra	9f
8:	mov	(4,sp),a0
	call	SCHEAP_PHYFREE,[],4
9:	ret	[d2,d3,a2,a3],32

/* div64_32: unsigned (d1:d0) / a1 -> q = d0, r = d1 (needs d1 < a1); clobbers d2, d3 */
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

/* ---- sec2 cave: number formatting ---- */
	.section .text2, "ax"
	.balign	2

/* fmt_value(buf = a0, mm = d0) -> value text in buf, d0 = unit index (0 mm, 1 cm, 2 m, 3 km, 4 inf).
 * fenykl's main_fmt_dist: < 100 mm "<n>" mm; otherwise three significant digits rounded half up (999.5 carries
 * to the next scale), unit by decade: cm .1, m .01, m .1, m, km .01, km .1, km, km x10. Infinity: empty value. */
fmt_value:
	movm	[d2,d3,a2],(sp)
	add	-4,sp
	mov	d0,d2
	cmp	-1,d2
	bne	3f
	mov	4,d3
	bra	.Lfv_end
3:	cmp	100,d2
	bcc	4f
	mov	d2,d0
	call	append_uint,[],0
	clr	d3
	bra	.Lfv_end
4:	mov	1,d3                         /* step = 10^e */
	mov	0,a2                         /* e */
5:	clr	d1
	mov	d1,mdr
	mov	d2,d0
	divu	d3,d0
	cmp	1000,d0
	bcs	6f
	mov	d3,d1
	asl2	d3
	add	d1,d3
	add	d3,d3
	inc	a2
	bra	5b
6:	mov	mdr,d1                       /* round half up */
	add	d1,d1
	cmp	d3,d1
	bcs	7f
	inc	d0
	cmp	1000,d0
	bne	7f
	mov	100,d0
	inc	a2
7:	mov	a2,d1                        /* a2 = &fmt_tab[e] = {u16 unit, s16 decimals} */
	asl2	d1
	add	fmt_tab,d1
	mov	d1,a2
	movhu	(2,a2),d3
	exth	d3                           /* decimals: 2, 1, 0 or -1 */
	mov	100,d1
	clr	d2
	mov	d2,mdr
	divu	d1,d0
	mov	mdr,d2
	add	0x30,d0
	movhu	d0,(a0)
	add	2,a0
	cmp	2,d3
	bne	8f
	mov	0x2e,d0
	movhu	d0,(a0)
	add	2,a0
8:	mov	d2,d0
	mov	10,d1
	clr	d2
	mov	d2,mdr
	divu	d1,d0
	mov	mdr,d2
	add	0x30,d0
	movhu	d0,(a0)
	add	2,a0
	cmp	1,d3
	bne	9f
	mov	0x2e,d0
	movhu	d0,(a0)
	add	2,a0
9:	add	0x30,d2
	movhu	d2,(a0)
	add	2,a0
	cmp	-1,d3
	bne	10f
	mov	0x30,d0
	movhu	d0,(a0)
	add	2,a0
10:	movhu	(0,a2),d3
.Lfv_end:
	clr	d0
	movhu	d0,(a0)
	mov	d3,d0
	ret	[d2,d3,a2],16

/* a0 = append_uint(a0, d0); clobbers d0, d1, a1 */
append_uint:
	movm	[d2,d3],(sp)
	add	-16,sp
	mov	sp,a1
	mov	10,d2
	clr	d3
1:	clr	d1
	mov	d1,mdr
	divu	d2,d0
	mov	mdr,d1
	add	0x30,d1
	movbu	d1,(a1)
	inc	a1
	inc	d3
	cmp	0,d0
	bne	1b
2:	add	-1,a1
	movbu	(a1),d0
	movhu	d0,(a0)
	add	2,a0
	add	-1,d3
	bne	2b
	ret	[d2,d3],24

	.section .rodata
	.balign	4
fmt_tab:                                     /* by decade above 100 mm: {u16 unit index, s16 decimals} */
	.hword	1, 1, 2, 2, 2, 1, 2, 0, 3, 2, 3, 1, 3, 0, 3, -1

hud_path:
	.asciz	"C:\\E118MOD\\HUD.BIN"
mode_r:
	.asciz	"r"
	.balign	4

hud_items:                                   /* w[0..5]: {descriptor, first image << 8 | image count} */
	.long	desc_fd_hdr, 0 << 8 | 1
	.long	desc_fd_val, 0
	.long	desc_fd_unit, 2 << 8 | 5
	.long	desc_dof_hdr, 1 << 8 | 1
	.long	desc_dof_val, 0
	.long	desc_dof_unit, 2 << 8 | 5

/* Layout on Panel 10 (640 x 480): fenykl's x 100; rows 22 px images, 21-px pitch (fenykl) */
rect_fd_hdr:   .hword 100, 233, 64, 22, 100, 233, 64, 22
rect_fd_val:   .hword 100, 254, 72, 24, 100, 254, 72, 24
rect_fd_unit:  .hword 100, 275, 64, 22, 100, 275, 64, 22
rect_dof_hdr:  .hword 100, 307, 64, 22, 100, 307, 64, 22
rect_dof_val:  .hword 100, 328, 72, 24, 100, 328, 72, 24
rect_dof_unit: .hword 100, 349, 64, 22, 100, 349, 64, 22

key_zero:                                    /* per-widget 8-B key records (stock ones are zeros) */
	.long	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
extra:                                       /* image item extra record, as stock 0x60eb0568 */
	.long	0, 0xffff0000

/* image lists: per entry 8 x u16 {bg 0xFFFF, 0, 7, 0, 7, 0, image id, 0}; the image id only has to be non-zero
 * (our handle in the item's slot is used instead of the lookup), 1147 as fenykl */
	.macro	ENTRY
	.hword	0xffff, 0, 7, 0, 7, 0, 1147, 0
	.endm
list_hdr:  ENTRY
list_unit: ENTRY
	ENTRY
	ENTRY
	ENTRY
	ENTRY

/* Digit widget descriptor (24 B), from the stock shutter-speed readout (id 43, 0x60eb2c48) */
	.macro	DIGITS id, rect, key
	.hword	0x8013, \id
	.long	\rect
	.long	1
	.long	\key
	.hword	2, 0, 0x27, 4
	.endm
desc_fd_val:   DIGITS 497, rect_fd_val, key_zero+8
desc_dof_val:  DIGITS 500, rect_dof_val, key_zero+32

/* Image item descriptor (88 B), from the stock "ISO-A" label item (id 159, 0x60eb3528) */
	.macro	IMAGE id, rect, key, count, list
	.hword	0x8003, \id
	.long	\rect
	.hword	9, 5
	.long	\key
	.long	2, 0, 0, 0, 0
	.byte	1, 1, 0, 0
	.long	0, 0, 1
	.byte	2, \count, 0, 0
	.long	\list
	.long	extra
	.long	0, 0, 100, 1, 0, 0
	.endm
	.balign	4
desc_fd_hdr:   IMAGE 496, rect_fd_hdr, key_zero, 1, list_hdr
desc_fd_unit:  IMAGE 498, rect_fd_unit, key_zero+16, 5, list_unit
desc_dof_hdr:  IMAGE 499, rect_dof_hdr, key_zero+24, 1, list_hdr
desc_dof_unit: IMAGE 501, rect_dof_unit, key_zero+40, 5, list_unit

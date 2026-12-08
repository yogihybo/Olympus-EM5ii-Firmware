/* SPDX-License-Identifier: Apache-2.0
 * hud_dof.s — Live-view focus distance & depth-of-field readout (E-M5 II fw 4.1), hybrid layout (notes/29 §7-8).
 *
 * Per readout three Panel 10 widgets, stacked like fenykl ("FD" / "2.15" / "m"):
 *   header  GLabel (class 0x8010): static "FD" / "DoF", set once (static text never needs erasing)
 *   value   digit widget (class 0x8013, the stock shutter / aperture / EV readouts): factory live-view digits,
 *   unit    digit widget                                                            redrawn and erased by the GUI
 * Digit widget SetText = vtable +0x240 (0x60bef5d0, a0 = widget, a1 = UTF-16 string; no redraw if unchanged).
 *
 * Hook site: 0x60bb43dc (`call 0x60cec1d1,[d2,a2,a3],168`, 7 B) -> `jmp hud_hook` + 2 nops.
 * Code cave: 0x60d94af0 in sec4 ("aud device driver debugging tools", 981 B room).
 * Data: sec4 ("movp trace", 0x60dabd78, 910 B room) via .rodata.
 *
 * State in P = *(BSS_PACK_PTR) at P + 7360..7419:
 *   +0   panel       (Panel 10* the widgets belong to)
 *   +4   w[6]        (FD header, FD value, FD unit, DoF header, DoF value, DoF unit; 0 = not created)
 *   +28  last_dist   (u32 mm, 0xffffffff = infinity)
 *   +32  last_fl2    (u32 half-mm)
 *   +36  last_av     (u32 prop 0xa03a)
 *   +40  vis_state   (0 hidden, 1 visible)
 *   +44  event code  (saved before the filter call)
 *   +48  dbg[0]      (1 reached, 2 Panel 10 found, 4 drawn and visible)
 *   +52  dbg[1]      (GScreen current panel)
 *   +56  dbg[2]      (its vtable)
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
	.equ	NW,             6
	.equ	ID_FD_HDR,      496                  /* our IDs 496..501: stock Panel 10 uses up to 251 */
	.equ	PANEL10_ID,     10
	.equ	PANEL10_VTABLE, 0x60eb5ba0
	.equ	EVT_LV_TICK,    0xf001

	.section .text
	.balign	2
	.global	hud_hook
hud_hook:
	/* Keep the event code from BEFORE the filter (as the EVP2 probe saw it): the filter may consume or reuse
	 * the record. No register is free across the call (d2 is the caller's), so it goes to P. */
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

/* void hud_update(u8 *pack_ptr in a0). Frame: (16..63) spare, (64) s, (68) fl2, (72) av, (76) N_256,
 * (80) D_near, (84) H. */
hud_update:
	movm	[d2,d3,a2,a3],(sp)
	add	-92,sp
	add	HUD_OFF,a0
	mov	a0,a2                        /* a2 = state */
	mov	1,d0
	mov	d0,(S_DBG0,a2)

	/* Panel 10 = GScreen's current panel (vtable +536 getter `mov (412,a0),a0`; camera 2026-12-08) */
	call	GetGScreen,[],0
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

	/* Same panel only if its child ID_FD_HDR is still our header (a new panel can reuse the address) */
	mov	(S_PANEL,a2),d0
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
	mov	a3,(S_PANEL,a2)              /* set first: a failed widget is never retried on this panel */
	clr	d3
.Lmk:	mov	d3,d0
	asl	3,d0
	add	hud_items,d0                 /* {descriptor, initial text or 0} */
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
	beq	1f
	cmp	0,d2
	beq	1f
	mov	d2,a1
	call	TEXT_SETTER,[d2,d3,a2,a3],24 /* GLabel header text, once */
1:	inc	d3
	cmp	NW,d3
	bcs	.Lmk
	clr	d0
	mov	d0,(S_DIST,a2)
	mov	d0,(S_VIS,a2)

.Lwidgets_ok:
	/* focus distance (mm), effective focal length (half-mm), aperture property 0xa03a */
	mov	(0xa1c00608),a0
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

	/* unchanged and visible: nothing to do */
	mov	(S_VIS,a2),d0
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

	mov	a2,a0                        /* FD value + unit (w[1], w[2]) */
	add	S_W+4,a0
	mov	(64,sp),d0
	call	show_dist,[],0

	/* DoF (mm), circle of confusion 0.015 mm */
	mov	(64,sp),d0
	cmp	-1,d0
	beq	.Ldof_inf
	mov	(72,sp),d0                   /* av -> 256 * N */
	call	AvToF256,[],4
	cmp	0,d0
	beq	.Ldof_inf
	mov	d0,(76,sp)
	/* H - f = fl2^2 * 4267 / N_256 (4267 = 256 * 1000 / (4 * 15)) */
	mov	(68,sp),d0
	mulu	d0,d0
	mov	4267,d1
	mulu	d1,d0
	mov	mdr,d1
	mov	(76,sp),a1
	call	div64_32,[],0
	mov	(68,sp),d1
	lsr	1,d1                         /* f */
	mov	d0,a3                        /* a3 = H - f */
	add	d1,d0                        /* H */
	mov	(64,sp),d2
	cmp	d0,d2
	bcc	.Ldof_inf                    /* s >= H: far = infinity */
	mov	d0,(84,sp)
	/* near = s (H - f) / (H + s - 2f) */
	mov	a3,d1
	mov	d2,d0
	mulu	d1,d0
	mov	mdr,d1
	mov	(84,sp),a1
	add	d2,a1
	mov	(68,sp),d2
	sub	d2,a1
	call	div64_32,[],0
	mov	d0,(80,sp)
	/* far = s (H - f) / (H - s) */
	mov	(64,sp),d2
	mov	a3,d1
	mov	d2,d0
	mulu	d1,d0
	mov	mdr,d1
	mov	(84,sp),a1
	sub	d2,a1
	cmp	a1,d1                        /* quotient over 32 bits: infinity */
	bcc	.Ldof_inf
	call	div64_32,[],0
	mov	(80,sp),d1
	sub	d1,d0
	bra	.Ldof_show
.Ldof_inf:
	mov	-1,d0
.Ldof_show:
	mov	a2,a0                        /* DoF value + unit (w[4], w[5]) */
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

/* show_dist(a0 = &w[value] (unit widget follows), d0 = mm): format and set both texts */
show_dist:
	movm	[d2,d3,a2],(sp)
	add	-36,sp                       /* (4..35) = 16-char UTF-16 buffer */
	mov	a0,a2
	mov	sp,a0
	add	4,a0
	call	fmt_value,[],0               /* a1 = unit string */
	mov	a1,d3
	mov	(0,a2),a0
	mov	sp,a1
	add	4,a1
	call	set_text,[],0
	mov	(4,a2),a0
	mov	d3,a1
	call	set_text,[],0
	ret	[d2,d3,a2],48

/* set_text(a0 = digit widget or 0, a1 = UTF-16 string) */
set_text:
	cmp	0,a0
	beq	1f
	jmp	SetText8013                  /* returns to our caller */
1:	ret	[],0

/* set_vis_all(d0 = 0 / 1), a2 = state: SetVisible on every widget (it ignores 0) */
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

/* a0 = create_hud_widget(panel = a3, descriptor = a1): class from the descriptor; preserves a2, a3 */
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

/* fmt_value(buf = a0, mm = d0) -> value text in buf, a1 = unit text. fenykl's main_fmt_dist: 0xffffffff -> "inf";
 * < 100 mm -> "<n>" mm; otherwise three significant digits, rounded half up (999.5 carries to the next scale),
 * unit by decade: cm .1, m .01, m .1, m, km .01, km .1, km, km x10 ("4290" km). */
fmt_value:
	movm	[d2,d3,a2],(sp)
	add	-4,sp
	mov	d0,d2
	cmp	-1,d2
	bne	3f
	mov	0x69,d0                      /* "inf" */
	movhu	d0,(a0)
	mov	0x6e,d0
	movhu	d0,(2,a0)
	mov	0x66,d0
	movhu	d0,(4,a0)
	add	6,a0
	mov	str_none,a1
	bra	.Lfmt_end
3:	cmp	100,d2
	bcc	4f
	mov	d2,d0
	call	append_uint,[],0
	mov	str_mm,a1
	bra	.Lfmt_end
4:	mov	1,d3                         /* step = 10^e */
	mov	0,a2                         /* e */
5:	clr	d1
	mov	d1,mdr
	mov	d2,d0
	divu	d3,d0                        /* q = v / step, mdr = r */
	cmp	1000,d0
	bcs	6f
	mov	d3,d1                        /* step *= 10 */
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
7:	mov	a2,d1                        /* a2 = &fmt_tab[e] = {unit, decimals} */
	asl	3,d1
	add	fmt_tab,d1
	mov	d1,a2
	mov	(4,a2),d3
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
10:	mov	(0,a2),a1
.Lfmt_end:
	clr	d0
	movhu	d0,(a0)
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
	.balign	2
str_fd:
	.hword	0x46, 0x44, 0                /* "FD" */
str_dof:
	.hword	0x44, 0x6f, 0x46, 0          /* "DoF" */
str_mm:
	.hword	0x6d, 0x6d, 0                /* "mm" */
str_cm:
	.hword	0x63, 0x6d, 0                /* "cm" */
str_m:
	.hword	0x6d, 0                      /* "m" */
str_km:
	.hword	0x6b, 0x6d, 0                /* "km" */
str_none:
	.hword	0

	.balign	4
fmt_tab:                                     /* by decade above 100 mm: {unit, decimals} */
	.long	str_cm, 1
	.long	str_m, 2
	.long	str_m, 1
	.long	str_m, 0
	.long	str_km, 2
	.long	str_km, 1
	.long	str_km, 0
	.long	str_km, -1

hud_items:                                   /* w[0..5]: {descriptor, initial GLabel text or 0} */
	.long	desc_fd_hdr, str_fd
	.long	desc_fd_val, 0
	.long	desc_fd_unit, 0
	.long	desc_dof_hdr, str_dof
	.long	desc_dof_val, 0
	.long	desc_dof_unit, 0

/* Layout on Panel 10 (640 x 480): fenykl's x 100; three 32/33-px rows per readout */
rect_fd_hdr:   .hword 100, 200, 72, 32, 100, 200, 72, 32
rect_fd_val:   .hword 100, 232, 72, 33, 100, 232, 72, 33
rect_fd_unit:  .hword 100, 265, 72, 33, 100, 265, 72, 33
rect_dof_hdr:  .hword 100, 300, 72, 32, 100, 300, 72, 32
rect_dof_val:  .hword 100, 332, 72, 33, 100, 332, 72, 33
rect_dof_unit: .hword 100, 365, 72, 33, 100, 365, 72, 33

key_zero:                                    /* per-widget 8-B key record (stock ones are zeros too) */
	.long	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0

/* Digit widget descriptor (24 B), cloned from the stock shutter-speed readout (id 43, 0x60eb2c48):
 * {class 0x8013, id, rect*, 1, key*, plane 2, 0, style 0x27 (LV digits), 4 (as the aperture readout)} */
	.macro	DIGITS id, rect, key
	.hword	0x8013, \id
	.long	\rect
	.long	1
	.long	\key
	.hword	2, 0, 0x27, 4
	.endm
desc_fd_val:   DIGITS 497, rect_fd_val, key_zero+8
desc_fd_unit:  DIGITS 498, rect_fd_unit, key_zero+16
desc_dof_val:  DIGITS 500, rect_dof_val, key_zero+32
desc_dof_unit: DIGITS 501, rect_dof_unit, key_zero+40

/* GLabel descriptor (92 B), cloned from Panel 10 child[124] (0x60eb578c); background 194 (transparent) */
	.macro	LABEL id, rect, key
	.hword	0x8010, \id
	.long	\rect
	.hword	9, 0
	.long	\key
	.hword	2, 0
	.long	194
	.long	22, 15, 15
	.byte	0, 0, 0, 0
	.long	0, 0
	.hword	1, 0, 0xffff, 0, 7, 0, 1, 0
	.long	0, 0, 0
	.hword	100, 0, 1, 0, 0, 0, 0, 0
	.endm
	.balign	4
desc_fd_hdr:   LABEL 496, rect_fd_hdr, key_zero
	.balign	4
desc_dof_hdr:  LABEL 499, rect_dof_hdr, key_zero+24

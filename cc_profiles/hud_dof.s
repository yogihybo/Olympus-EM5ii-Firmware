/* SPDX-License-Identifier: Apache-2.0
 * hud_dof.s — Live-View Stacked Focus Distance & Depth-of-Field HUD Overlay (E-M5 II fw 4.1)
 *
 * Hook site: 0x60bb43dc (`call 0x60cec1d1,[d2,a2,a3],168`, 7 B) -> `jmp hud_hook` + 2 nops.
 * Code cave: 0x60d94af0 in sec4 ("aud device driver debugging tools", 980 B room).
 * Descriptors: placed in sec4 ("movp trace", 0x60dabd78, 910 B room) via .rodata section.
 *
 * State in P = *(BSS_PACK_PTR) at P + 7360..7391:
 *   +0   panel_ptr   (last Panel 10* we attached widgets to)
 *   +4   fd_widget   (GLabel* for FD)
 *   +8   dof_widget  (GLabel* for DoF)
 *   +12  last_dist   (u32 mm, or 0xffffffff = INF)
 *   +16  last_fl2    (u32 half-mm)
 *   +20  last_av     (u32 prop 0xa03a)
 *   +24  vis_state   (u32: 0 = hidden, 1 = visible)
 *   +32  dbg[0]      (1 = hud_update reached, 2 = Panel 10 found, 4 = drawn and made visible)
 *   +36  dbg[1]      (raw GPanel_GetChild(root, 11))
 *   +40  dbg[2]      (its vtable)
 *   +44  event code  (saved before the filter call)
 */
	.equ	HUD_OFF,        7360
	.equ	PANEL10_ID,     10
	.equ	PANEL10_ID_CHILD, 11                 /* Panel 10's own ID (+6); unused: found via GScreen+412 */
	.equ	PANEL10_VTABLE, 0x60eb5ba0
	.equ	EVT_LV_TICK,    0xf001
	.equ	GCLASS_GLABEL,  0x8010
	.equ	STR_BUF_OFF,    16      /* 48-B UTF-16 buffer at (16,sp)..(63,sp) */

	.section .text
	.balign	2
	.global	hud_hook
hud_hook:
	/* Keep the event code from BEFORE the filter (as the EVP2 probe saw it): the filter may consume
	 * or reuse the record. Saved in P + 7404 (no register is free across the call: d2 is the caller's). */
	mov	(BSS_PACK_PTR),a1
	cmp	0,a1
	beq	1f
	mov	(a3),d1
	mov	d1,(HUD_OFF+44,a1)
1:	mov	a3,a0
	call	EVENT_FILTER,[d2,a2,a3],168
	mov	(BSS_PACK_PTR),a1
	cmp	0,a1
	beq	.Lhook_done
	movhu	(0x615f7be0),d1
	cmp	PANEL10_ID,d1
	bne	.Lhook_done
	mov	(HUD_OFF+44,a1),d1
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

/* void hud_update(u8 *pack_ptr in a0) */
hud_update:
	movm	[d2,d3,a2,a3],(sp)
	add	-88,sp                       /* frame = 88 + 16 = 104 */
	add	HUD_OFF,a0
	mov	a0,a2                        /* a2 = P + 7360 */

	/* Resolve live Panel 10 via GetGScreen()->root_panel->GetChild(11) */
	mov	1,d0
	mov	d0,(32,a2)                   /* dbg[0]: reached hud_update */
	call	GetGScreen,[],0
	cmp	0,a0
	beq	.Lret
	/* GScreen's current panel: the field its vtable +536 getter returns (0x60bb6998, `mov (412,a0),a0`).
	 * Camera 2026-12-08: GScreen 0x619bf8dc, +412 = 0x619ce6bc = Panel 10 (vtable 0x60eb5ba0, ID 11).
	 * (GetChild(GScreen + 2080, 11) is the root container: it returned 0 on the camera.) */
	mov	(412,a0),a0
	mov	a0,(36,a2)                   /* dbg[1]: GScreen current panel */
	cmp	0,a0
	beq	.Lret
	mov	(a0),d0
	mov	d0,(40,a2)                   /* dbg[2]: raw vtable */
	cmp	PANEL10_VTABLE,d0
	bne	.Lret
	mov	a0,a3                        /* a3 = Panel 10* */
	mov	2,d0
	mov	d0,(32,a2)                   /* dbg[0]: panel 10 ok */

	/* Lazy-create FD & DoF GLabels if Panel 10 changed. A new panel can reuse the old address (menu /
	 * playback round trip), so a matching address only counts if child 251 is still our FD label. */
	mov	(0,a2),d0
	cmp	d0,a3
	bne	.Lcreate
	mov	a3,a0
	mov	251,d0
	mov	GPanel_GetChild,a1
	calls	(a1)
	mov	(4,a2),d0
	cmp	d0,a0
	beq	.Lwidgets_ok

.Lcreate:
	clr	d0
	mov	d0,(8,a2)                    /* no DoF label until it exists */
	mov	desc_fd,a1
	call	create_hud_label,[],0
	cmp	0,a0
	beq	.Lret
	mov	a0,(4,a2)
	mov	a3,(0,a2)                    /* FD attached: never create it twice for this panel */

	mov	desc_dof,a1
	call	create_hud_label,[],0
	mov	a0,(8,a2)                    /* 0 if it failed: DoF is then skipped */

	clr	d0
	mov	d0,(12,a2)                   /* force redraw */
	mov	d0,(24,a2)                   /* vis_state = 0 */

.Lwidgets_ok:
	/* Read optical state: focus_dist (mm), fl2 (half-mm), prop_0xa03a */
	mov	(0xa1c00608),a0
	cmp	0,a0
	beq	.Lno_dist
	mov	(12,a0),d0
	mov	d0,(64,sp)                   /* s_mm */
	cmp	0,d0
	beq	.Lno_dist

	call	GetEffFocalHalfMm,[a2],8
	mov	d0,(68,sp)                   /* fl2 */
	cmp	0,d0
	beq	.Lno_dist

	mov	0xa03a,d0
	clr	d1
	mov	0,a0
	call	PROP_GET,[d2,d3],12
	mov	d0,(72,sp)                   /* av */

	/* Skip formatting & redraw if (s_mm, fl2, av) unchanged and visible */
	mov	(24,a2),d0
	cmp	1,d0
	bne	.Lredraw
	mov	(64,sp),d0
	mov	(12,a2),d1
	cmp	d1,d0
	bne	.Lredraw
	mov	(68,sp),d0
	mov	(16,a2),d1
	cmp	d1,d0
	bne	.Lredraw
	mov	(72,sp),d0
	mov	(20,a2),d1
	cmp	d1,d0
	beq	.Lret

.Lredraw:
	mov	(64,sp),d0
	mov	d0,(12,a2)
	mov	(68,sp),d0
	mov	d0,(16,a2)
	mov	(72,sp),d0
	mov	d0,(20,a2)

	/* 1. Format & set FD label */
	mov	sp,a0
	add	STR_BUF_OFF,a0
	mov	str_fd_hdr,a1
	mov	(64,sp),d0                   /* s_mm */
	call	fmt_dist,[],0

	mov	(4,a2),a0
	mov	sp,a1
	add	STR_BUF_OFF,a1
	call	TEXT_SETTER,[d2,d3,a2,a3],24

	/* 2. Compute DoF (mm) */
	mov	(64,sp),d0                   /* s_mm */
	cmp	-1,d0
	beq	.Ldof_inf

	mov	(72,sp),d0                   /* av -> N_256 */
	call	AvToF256,[],4
	cmp	0,d0
	beq	.Ldof_inf
	mov	d0,(76,sp)                   /* N_256 */

	/* H_mm = (fl2^2 * 4267) / N_256 + (fl2 >> 1) */
	mov	(68,sp),d0                   /* fl2 */
	mulu	d0,d0
	mov	4267,d1
	mulu	d1,d0
	mov	mdr,d1
	mov	(76,sp),a1
	call	div64_32,[],0
	mov	(68,sp),d1
	lsr	1,d1                         /* f_mm */
	mov	d0,a3                        /* a3 = H - f = Hf */
	add	d1,d0                        /* d0 = H_mm */

	/* If s_mm >= H_mm -> INF */
	mov	(64,sp),d2                   /* s_mm */
	cmp	d0,d2
	bcc	.Ldof_inf

	/* D_near = (s_mm * Hf) / (H_mm + s_mm - fl2) */
	mov	d0,(84,sp)                   /* save H_mm across div64_32 */
	mov	a3,d1
	mov	d2,d0
	mulu	d1,d0
	mov	mdr,d1
	mov	(84,sp),a1
	add	d2,a1
	mov	(68,sp),d2
	sub	d2,a1
	call	div64_32,[],0
	mov	d0,(80,sp)                   /* D_near */

	/* D_far = (s_mm * Hf) / (H_mm - s_mm) */
	mov	(64,sp),d2
	mov	a3,d1
	mov	d2,d0
	mulu	d1,d0
	mov	mdr,d1
	mov	(84,sp),a1
	sub	d2,a1
	cmp	a1,d1                        /* quotient would not fit 32 bits (s near H): far = inf */
	bcc	.Ldof_inf
	call	div64_32,[],0
	mov	(80,sp),d1
	sub	d1,d0                        /* dof_mm = D_far - D_near */
	bra	.Ldof_fmt

.Ldof_inf:
	mov	-1,d0

.Ldof_fmt:
	mov	sp,a0
	add	STR_BUF_OFF,a0
	mov	str_dof_hdr,a1
	call	fmt_dist,[],0

	mov	(8,a2),a0
	cmp	0,a0
	beq	1f
	mov	sp,a1
	add	STR_BUF_OFF,a1
	call	TEXT_SETTER,[d2,d3,a2,a3],24
1:
	/* The label only redraws itself (no erase: RAM test 4 overlaid the digits). Ask Panel 10 to repaint,
	 * as the stock show/hide path does: vtable +168 (Invalidate) with d0 = 1, a1 = 0 (whole panel). */
	mov	(0,a2),a0
	mov	(a0),a3
	mov	(168,a3),a3
	mov	0,a1
	mov	1,d0
	calls	(a3)

	/* Ensure both widgets are visible */
	mov	(24,a2),d0
	cmp	1,d0
	beq	.Lret
	mov	(4,a2),a0
	mov	1,d0
	call	SetVisible,[d2,d3,a2],16
	mov	(8,a2),a0
	cmp	0,a0
	beq	2f
	mov	1,d0
	call	SetVisible,[d2,d3,a2],16
2:	mov	1,d0
	mov	d0,(24,a2)
	mov	4,d0
	mov	d0,(32,a2)                   /* dbg[0]: drawn & visible */
	bra	.Lret

.Lno_dist:
	mov	(24,a2),d0
	cmp	0,d0
	beq	.Lret
	mov	(4,a2),a0
	clr	d0
	call	SetVisible,[d2,d3,a2],16
	mov	(8,a2),a0
	cmp	0,a0
	beq	1f
	clr	d0
	call	SetVisible,[d2,d3,a2],16
1:	clr	d0
	mov	d0,(24,a2)

.Lret:
	ret	[d2,d3,a2,a3],104

/* a0 = create_hud_label(panel=a3, desc=a1); preserves a2, a3 */
create_hud_label:
	movm	[a2],(sp)
	add	-4,sp
	mov	GCLASS_GLABEL,d0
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

/* div64_32: unsigned (d1:d0) / a1 -> q=d0, r=d1; clobbers d2, d3 */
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

/* fmt_dist(buf=a0, hdr=a1, val_mm=d0): fenykl's main_fmt_dist. 0xffffffff -> "inf"; < 100 mm -> "<n>\nmm";
 * otherwise three significant digits, rounded half up (999.5 carries to the next scale), with the unit from
 * fmt_tab by decade: cm .1, m .01, m .1, m, km .01, km .1, km, km x10 ("4290\nkm"). */
fmt_dist:
	movm	[d2,d3,a2],(sp)
	add	-4,sp
	mov	d0,d2                        /* v = val_mm */
1:	movhu	(a1),d0                      /* copy the UTF-16 header */
	add	2,a1
	cmp	0,d0
	beq	2f
	movhu	d0,(a0)
	add	2,a0
	bra	1b
2:	cmp	-1,d2
	bne	3f
	mov	str_inf,a1
	bra	.Lfmt_unit
3:	cmp	100,d2
	bcc	4f
	mov	d2,d0
	call	append_uint,[],0
	mov	str_mm,a1
	bra	.Lfmt_unit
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
7:	mov	a2,d1                        /* a2 = &fmt_tab[e] = {unit*, decimals} */
	asl	3,d1
	add	fmt_tab,d1
	mov	d1,a2
	mov	(4,a2),d3                    /* decimals: 2, 1, 0 or -1 */
	mov	100,d1
	clr	d2
	mov	d2,mdr
	divu	d1,d0                        /* hundreds, mdr = tens and ones */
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
	divu	d1,d0                        /* tens, mdr = ones */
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

.Lfmt_unit:
	movhu	(a1),d0
	add	2,a1
	cmp	0,d0
	beq	.Lfmt_end
	movhu	d0,(a0)
	add	2,a0
	bra	.Lfmt_unit

.Lfmt_end:
	clr	d0
	movhu	d0,(a0)
	ret	[d2,d3,a2],16

/* a0 = append_uint(a0, d0); clobbers d0, d1 */
append_uint:
	movm	[d2,d3],(sp)
	add	-16,sp
	mov	sp,a1                        /* temp ASCII digits reversed on stack */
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
	.balign	2                           /* UTF-16 strings (moved from .text: room) */
str_fd_hdr:
	.hword	0x46, 0x44, 0x0a, 0          /* "FD\n" */
str_dof_hdr:
	.hword	0x44, 0x6f, 0x46, 0x0a, 0    /* "DoF\n" */
str_mm:
	.hword	0x0a, 0x6d, 0x6d, 0          /* "\nmm" */
str_cm:
	.hword	0x0a, 0x63, 0x6d, 0          /* "\ncm" */
str_m:
	.hword	0x0a, 0x6d, 0                /* "\nm" */
str_km:
	.hword	0x0a, 0x6b, 0x6d, 0          /* "\nkm" */
str_inf:
	.hword	0x69, 0x6e, 0x66, 0          /* "inf" */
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

	.balign	4
rect_fd:                                     /* 2 rects, as every stock GLabel on Panel 10; 3 lines x 32 px */
	.hword	100, 200, 72, 96
	.hword	100, 200, 72, 96
rect_dof:                                    /* fenykl: x 100, FD y 233, DoF y 307 (its 2/3-size font) */
	.hword	100, 300, 72, 96
	.hword	100, 300, 72, 96

/* GLabel descriptor template cloned from Panel 10 child[124] (0x60eb578c, 92 B) */
	.balign	4
desc_fd:
	.hword	0x8010, 251
	.long	rect_fd
	.hword	9, 0
	.long	0x60eafe44
	.hword	2, 0
	.long	194                          /* +0x14: background 194 = transparent fill (stock LV labels): erases old text */
	.long	22, 15, 15
	.byte	0, 0, 0, 0                   /* cap+12 = 0 (left), cap+13 = 0 (top) */
	.long	0, 0
	.hword	1, 0, 0xffff, 0, 7, 0, 1, 0  /* font=1, outline=1, line_spacing=2 */
	.long	0, 0, 0
	.hword	100, 0, 1, 0, 0, 0, 0, 0

	.balign	4
desc_dof:
	.hword	0x8010, 252
	.long	rect_dof
	.hword	9, 0
	.long	0x60eafe44
	.hword	2, 0
	.long	194                          /* +0x14: background 194 = transparent fill (stock LV labels): erases old text */
	.long	22, 15, 15
	.byte	0, 0, 0, 0
	.long	0, 0
	.hword	1, 0, 0xffff, 0, 7, 0, 1, 0
	.long	0, 0, 0
	.hword	100, 0, 1, 0, 0, 0, 0, 0

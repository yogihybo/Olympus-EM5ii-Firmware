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
	clr	d1                           /* is_dof = 0 */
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
	mov	1,d1                         /* is_dof = 1 */
	call	fmt_dist,[],0

	mov	(8,a2),a0
	cmp	0,a0
	beq	1f
	mov	sp,a1
	add	STR_BUF_OFF,a1
	call	TEXT_SETTER,[d2,d3,a2,a3],24
1:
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

/* fmt_dist(buf=a0, hdr=a1, val_mm=d0, is_dof=d1) */
fmt_dist:
	movm	[d2,d3,a2],(sp)
	add	-4,sp
	mov	d0,d2                        /* val_mm */
	mov	d1,d3                        /* is_dof */
	/* Copy UTF-16 header */
1:	movhu	(a1),d0
	add	2,a1
	cmp	0,d0
	beq	2f
	movhu	d0,(a0)
	add	2,a0
	bra	1b
2:
	cmp	-1,d2
	bne	3f
	/* "INF\0" */
	mov	0x49,d0
	movhu	d0,(a0)
	mov	0x4e,d0
	movhu	d0,(2,a0)
	mov	0x46,d0
	movhu	d0,(4,a0)
	add	6,a0
	bra	.Lfmt_end

3:	cmp	100,d2
	bcc	4f
	cmp	0,d3
	beq	4f
	/* < 100 mm & DoF -> "<val>\nmm" */
	mov	d2,d0
	call	append_uint,[],0
	mov	str_mm,a1
	bra	.Lfmt_unit

4:	cmp	1000,d2
	bcc	5f
	/* 0.1..99.9 cm -> "<val/10>.<val%10>\ncm" */
	mov	d2,d0
	mov	10,d1
	clr	d2
	mov	d2,mdr
	divu	d1,d0
	mov	mdr,d2
	call	append_uint,[],0
	mov	0x2e,d0
	movhu	d0,(a0)
	add	2,a0
	add	0x30,d2
	movhu	d2,(a0)
	add	2,a0
	mov	str_cm,a1
	bra	.Lfmt_unit

5:	cmp	10000,d2
	bcc	6f
	/* 1.00..9.99 m -> cm = (val+5)/10; "<cm/100>.<2digits>\nm" */
	add	5,d2
	mov	10,d1
	clr	d0
	mov	d0,mdr
	mov	d2,d0
	divu	d1,d0                        /* d0 = cm */
	mov	100,d1
	clr	d2
	mov	d2,mdr
	divu	d1,d0                        /* d0 = m, mdr = frac 00..99 */
	mov	mdr,d2
	call	append_uint,[],0
	mov	0x2e,d0
	movhu	d0,(a0)
	add	2,a0
	mov	10,d1
	clr	d0
	mov	d0,mdr
	mov	d2,d0
	divu	d1,d0
	mov	mdr,d2
	add	0x30,d0
	movhu	d0,(a0)
	add	0x30,d2
	movhu	d2,(2,a0)
	add	4,a0
	mov	str_m,a1
	bra	.Lfmt_unit

6:	cmp	100000,d2
	bcc	7f
	/* 10.0..99.9 m -> dm = (val+50)/100 */
	add	50,d2
	mov	100,d1
	clr	d0
	mov	d0,mdr
	mov	d2,d0
	divu	d1,d0
	mov	10,d1
	clr	d2
	mov	d2,mdr
	divu	d1,d0
	mov	mdr,d2
	call	append_uint,[],0
	mov	0x2e,d0
	movhu	d0,(a0)
	add	2,a0
	add	0x30,d2
	movhu	d2,(a0)
	add	2,a0
	mov	str_m,a1
	bra	.Lfmt_unit

7:	/* >= 100 m -> whole m */
	add	500,d2
	mov	1000,d1
	clr	d0
	mov	d0,mdr
	mov	d2,d0
	divu	d1,d0
	call	append_uint,[],0
	mov	str_m,a1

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

	.balign	4
rect_fd:                                     /* 2 rects, as every stock GLabel on Panel 10 */
	.hword	84, 198, 96, 82
	.hword	84, 198, 96, 82
rect_dof:
	.hword	84, 282, 96, 82
	.hword	84, 282, 96, 82

/* GLabel descriptor template cloned from Panel 10 child[124] (0x60eb578c, 92 B) */
	.balign	4
desc_fd:
	.hword	0x8010, 251
	.long	rect_fd
	.hword	9, 0
	.long	0x60eafe44
	.hword	2, 0
	.long	0                            /* +0x14: 0 as in stock child[124] (was 22 by mistake) */
	.long	22, 15, 15
	.byte	0, 0, 0, 0                   /* cap+12 = 0 (left), cap+13 = 0 (top) */
	.long	0, 0
	.hword	1, 0, 0xffff, 0, 7, 0, 1, 2  /* font=1, outline=1, line_spacing=2 */
	.long	0, 0, 0
	.hword	100, 0, 1, 0, 0, 0, 0, 0

	.balign	4
desc_dof:
	.hword	0x8010, 252
	.long	rect_dof
	.hword	9, 0
	.long	0x60eafe44
	.hword	2, 0
	.long	0                            /* +0x14: 0 as in stock child[124] (was 22 by mistake) */
	.long	22, 15, 15
	.byte	0, 0, 0, 0
	.long	0, 0
	.hword	1, 0, 0xffff, 0, 7, 0, 1, 2
	.long	0, 0, 0
	.hword	100, 0, 1, 0, 0, 0, 0, 0

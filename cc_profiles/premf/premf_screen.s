	.am33_2
/* Preset MF distance screen (GUI state 0x0205). premf_enter: enter hook, shows panel 240.
   premf_build: called by the panel constructor (a0 = the new panel), adds its items, as stock panel classes do. */
	.equ	PANEL,		240
	.equ	FONT,		22			/* the stock label style (Color Creator's "Quit" label) */
/* hud_dof state (P + HUD_OFF), as hud_dof.s */
	.equ	HUD_OFF,	7360
	.equ	S_PANEL,	0
	.equ	S_W,		4
	.equ	S_VIS,		64
	.equ	S_BUF,		84
	.equ	S_MAGIC,	120
	.equ	STATE_MAGIC,	0x42445548
	.equ	NW,		12
/* Preset MF fields after hud_dof's block (P + 7484..; P + 7360..8015 is free, probe_guievt.s) */
	.equ	S_PMF_MAGIC,	124			/* "PMF1" once our fields are set up this boot */
	.equ	S_PMF_SAVED,	128			/* u16, lens 5 mm units, 0xffff = infinity */
	.equ	S_PMF_TGT,	130			/* u16, the target while the screen is open */
	.equ	S_PMF_XT,	132			/* bar x of the target marker, XT_NONE = no marker */
	.equ	PMF_MAGIC,	0x31464d50
	.equ	XT_NONE,	0x10000000
	.equ	C_TGT,		47			/* palette: (229, 255, 0), the stock bars' end arrows */
	.text
	.global	premf_enter
premf_enter:
	add	-12,sp
	bclr	52,(PMF_FL)			/* (4, and 16 + 32: bar built, target follows the lens) PMF_FL: premf_af.s. Bit 2 = the side this screen sets, the AF mode in use */
	call	premf_on,[],4
	cmp	2,d0
	bne	1f
	bset	4,(PMF_FL)
1:	clr	d0				/* AF runs on the half-press: S-AF while the screen is up; premf_exit puts PreMF back */
	call	premf_mode,[d2,d3,a2],20
	bset	2,(PMF_FL)			/* bit 1 = S-AF is ours to undo */
	mov	PANEL,d0
	mov	1,d1
	call	SHOWPANEL,[d2,d3,a2,a3],80
	call	AF_START,[d2,d3,a2,a3],96	/* auto release on (the SCP turned it off): the camera runs AF on S1 */
	ret	[],12

/* premf_mode(d0 = PreMF's flag): the screen's side := S-AF's three zeros and the flag, through the bar's member write
   (0x602a6050: notice + setter). call [d2,d3,a2],20 */
premf_mode:
	mov	d0,d3
	mov	mode_ids,a2
	btst	4,(PMF_FL)
	beq	1f
	add	8,a2
1:	mov	3,d2
2:	movhu	(a2),d0
	add	2,a2
	clr	d1
	call	AF_W,[d2,d3],12
	add	-1,d2
	bne	2b
	movhu	(a2),d0
	mov	d3,d1
	call	AF_W,[d2,d3],12
	ret	[d2,d3,a2],20
	.balign	2
mode_ids:
	.hword	290, 1019, 1024, 2001, 537, 538, 539, 2002

/* premf_side: d0 = the side this screen sets (1 = lever up, 2 = lever down). call [],0 */
	.global	premf_side
premf_side:
	mov	1,d0
	btst	4,(PMF_FL)
	beq	1f
	inc	d0
1:	retf	[],0

/* exit hook (any way out: MENU, OK, the power switch, the mode dial): PreMF again, on the side it was entered from */
	.global	premf_exit
premf_exit:
	add	-12,sp
	call	AF_END,[d2,d3,a2],40		/* auto release off again; live view turns it on itself */
	bclr	57,(PMF_FL)			/* (9 + 16 + 32) re-arm the live-view drive (premf_tick): OK's new distance, or the saved one
					   after MENU (a half-press here may have moved the lens) */
	btst	2,(PMF_FL)
	beq	1f
	bclr	2,(PMF_FL)
	mov	1,d0
	call	premf_mode,[d2,d3,a2],20
1:	clr	d0
	ret	[],12

	.global	premf_build
premf_build:
	movm	[d2,d3,a2,a3],(sp)
	add	-12,sp
	mov	a0,a3
	mov	items,a2
1:	mov	(0,a2),a1			/* {descriptor, kind 0 plain / 1 string id / 2 wide text, argument} */
	cmp	0,a1
	beq	9f
	movhu	(a1),d0
	mov	a3,d1
	call	CreateInstance,[d2,a2,a3],24
	cmp	0,a0
	beq	8f
	mov	a0,d3
	mov	a0,a1
	mov	a3,a0
	call	GPanel_AddChild,[a2],8
	mov	d3,a0
	mov	a3,a1
	call	GControl_OnCreate,[],0
	mov	(4,a2),d0
	cmp	0,d0
	beq	7f
	mov	d3,a0
	mov	0x0101,d1
	movhu	d1,(32,a0)
	mov	FONT,d1
	mov	d1,(132,a0)
	cmp	1,d0
	bne	6f
	mov	(8,a2),d0
	call	SET_STRID,[],0
	bra	7f
6:	mov	(8,a2),a1
	call	TEXT_SETTER,[d2,d3,a2,a3],24
7:	mov	d3,a0
	mov	1,d0
	call	SetVisible,[d2,d3,a2],16
8:	add	12,a2
	bra	1b

/* the distance bar: hud_dof's 12 widgets on this panel, in hud_dof's own state. hud_update rebuilds its own on
   Panel 10 when live view comes back (S_PANEL is no longer Panel 10). Needs the bar's buffers, so nothing is
   drawn before the bar has run once this boot. */
9:	mov	(BSS_PACK_PTR),a2
	cmp	0,a2
	beq	99f
	add	HUD_OFF,a2
	mov	(S_MAGIC,a2),d0
	cmp	STATE_MAGIC,d0
	bne	99f
	mov	(S_BUF,a2),d0
	cmp	0,d0
	beq	99f
	mov	a3,(S_PANEL,a2)
	clr	d3
1:	mov	d3,d0				/* hud_items: {descriptor, kind, argument} (12 B) */
	mov	d0,d1
	add	d1,d1
	add	d1,d0
	asl2	d0
	add	HUD_ITEMS,d0
	mov	d0,a0
	mov	(8,a0),d2
	mov	(4,a0),d1
	mov	d1,(8,sp)
	mov	(0,a0),a1
	call	CREATE_W,[],0
	mov	d3,d0
	asl2	d0
	add	a2,d0
	mov	d0,a1
	mov	a0,(S_W,a1)
	cmp	0,a0
	beq	5f
	mov	(8,sp),d0
	cmp	1,d0
	bne	4f
	clr	d0
	mov	d2,a1
	call	SetHandle,[],0
	bra	5f
4:	cmp	2,d0
	bne	5f
	mov	d2,a1
	call	SetText8013,[],0
5:	inc	d3
	cmp	NW,d3
	bcs	1b
	mov	(S_PMF_MAGIC,a2),d0		/* our fields, once per boot: saved distance = infinity */
	cmp	PMF_MAGIC,d0
	beq	7f
	mov	0xffff,d0
	movhu	d0,(S_PMF_SAVED,a2)
	mov	PMF_MAGIC,d0
	mov	d0,(S_PMF_MAGIC,a2)
7:	call	premf_side,[],0			/* the saved distance of this side, from the settings store */
	call	premf_dist,[],4
	movhu	d0,(S_PMF_SAVED,a2)
	movhu	(S_PMF_SAVED,a2),d0		/* target := saved; marker at its bar x */
	movhu	d0,(S_PMF_TGT,a2)
	call	premf_xt,[],0
	call	RENDER,[],0			/* the bar as last drawn (focus, depth of field) and the marker */
	mov	a0,a1
	mov	(S_W,a2),a0
	cmp	0,a0
	beq	6f
	clr	d0
	call	SetHandle,[],0
6:	mov	1,d0
	call	SET_VIS_ALL,[],0
	mov	1,d0
	mov	d0,(S_VIS,a2)
	bset	16,(PMF_FL)			/* hud_hook keeps it up to date from here on */
99:	ret	[d2,d3,a2,a3],28

/* premf_xt(a2 = state): S_PMF_XT := pos_of(target in mm), infinity for 0xffff. Clobbers d0, d1, a0 */
	.global	premf_xt
premf_xt:
	add	-4,sp				/* own return slot: pos_of's call writes (sp) */
	movhu	(S_PMF_TGT,a2),d0
	cmp	0xffff,d0
	bne	1f
	mov	-1,d0
	bra	2f
1:	mov	d0,d1				/* 5 mm units -> mm */
	asl2	d0
	add	d1,d0
2:	call	POS_OF,[],0
	mov	d0,(S_PMF_XT,a2)
	add	4,sp
	rets

/* premf_colour(d0 = x, d1 = row), a2 = state: the target marker (3 px, full height) over hud_dof's colour();
   called from render in place of colour (om-emu prototype: render's two calls are repointed here) */
	.global	premf_colour
premf_colour:
	movhu	(0x615f7be0),d1			/* only on our panel (the field is not set up before the first visit); */
	cmp	PANEL,d1			/* d1 = y, as both of render's call sites set it from d2 */
	beq	1f
	mov	d2,d1
	jmp	COLOUR
1:	mov	d2,d1
	mov	(S_PMF_XT,a2),a0
	add	-1,a0
	sub	a0,d0
	cmp	3,d0
	bcc	8f
	mov	C_TGT,d0
	retf	[],0
8:	add	a0,d0
	jmp	COLOUR

/* premf_dial (state handler 22, main dial 0x9032; d0 = code, a1 = message): the target one stop farther / nearer
   along `stops`, then the bar redrawn. The direction is the message's +12, set by guiEventFilter::changeEventMainDial
   (-1, 1, or 2 for a fast turn). Returns 0: stay in 0x0205. The handler gets no message in its registers
   (a0 machine, d0 code, d1 0, a1 1). */
	.global	premf_dial
premf_dial:
	mov	(32,sp),a1			/* the message: the dispatcher saved its caller's register there (prototype; the
					   real build takes it from hud_hook) */
	movm	[d2,d3,a2,a3],(sp)
	add	-4,sp
	mov	(a1),d1				/* only if it is this message */
	cmp	d0,d1
	bne	9f
	mov	(12,a1),d2
	not	d2				/* the camera turns the other way (notes/45 §22): clockwise = farther */
	inc	d2
	mov	(BSS_PACK_PTR),a2
	cmp	0,a2
	beq	9f
	add	HUD_OFF,a2
	mov	(S_PMF_MAGIC,a2),d0
	cmp	PMF_MAGIC,d0
	bne	9f
	mov	(S_W,a2),d0			/* the bar is up (premf_build ran) */
	cmp	0,d0
	beq	9f
	movhu	(S_PMF_TGT,a2),d1
	cmp	0,d2
	beq	9f
	blt	3f
	mov	stops,a0			/* farther: the first stop above the target (infinity stays) */
1:	movhu	(a0),d0
	cmp	d1,d0
	bhi	2f
	cmp	0xffff,d0
	beq	2f
	add	2,a0
	bra	1b
3:	mov	stops_last,a0			/* nearer: the last stop below the target (the first stays) */
4:	movhu	(a0),d0
	cmp	d1,d0
	bcs	2f
	cmp	stops,a0
	beq	2f
	add	-2,a0
	bra	4b
2:	bclr	32,(PMF_FL)			/* the dial's target stays */
	movhu	d0,(S_PMF_TGT,a2)
	call	premf_xt,[],0
	call	RENDER,[],0
	mov	a0,a1
	mov	(S_W,a2),a0
	clr	d0
	call	SetHandle,[],0
9:	clr	d0
	ret	[d2,d3,a2,a3],20

/* the dial's stops (notes/45 §12), lens 5 mm units: 0.25 .. 30 m, then infinity */
	.balign	2
stops:	.hword	50, 60, 70, 80, 90, 100, 120, 140, 160, 180, 200, 240, 280, 320, 360, 400
	.hword	500, 600, 700, 800, 1000, 1200, 1400, 1600, 2000, 2400, 3000, 4000, 5000, 6000
stops_last:
	.hword	0xffff

/* premf_hook: at the GUI event filter's hook site in place of hud_hook (om-emu prototype: the site's `jmp hud_hook`
   is repointed here; the real build puts this test at the top of hud_hook). a3 = the message. With our panel up,
   the half-press (0x9000) goes on to the filter, so the camera runs AF (S-AF while the screen is up), and its
   release (0x9001) first takes the lens's distance, where AF left it, then goes on too. */
	.global	premf_hook
premf_hook:
	movhu	(0x615f7be0),d1			/* the panel showing */
	cmp	PANEL,d1
	bne	8f
	mov	(a3),d1
	cmp	0x9000,d1			/* a press: the target waits for its release */
	bne	1f
	bclr	32,(PMF_FL)
	bra	8f
1:	cmp	0x9001,d1
	bne	8f
	bset	32,(PMF_FL)			/* from here the target follows the lens: AF may settle after the release */
	add	-8,sp
	call	premf_take,[],0
	add	8,sp
8:	jmp	HUD_HOOK

/* premf_take: target := the lens's focus distance (record +12, mm; -1 = infinity) in 5 mm units, then the marker
   and the bar redrawn. Nothing without an electronic lens (LensInfoGet(0) = 0) or a distance. */
	.global	premf_take
premf_take:
	movm	[d2,d3,a2,a3],(sp)
	add	-4,sp
	mov	(BSS_PACK_PTR),a2
	cmp	0,a2
	beq	9f
	add	HUD_OFF,a2
	mov	(S_PMF_MAGIC,a2),d0
	cmp	PMF_MAGIC,d0
	bne	9f
	mov	(S_W,a2),d0
	cmp	0,d0
	beq	9f
	clr	d0
	call	LensInfoGet,[d2],8
	cmp	0,a0
	beq	9f
	mov	(12,a0),d0
	cmp	0,d0
	beq	9f
	cmp	-1,d0				/* infinity, as AF on a distant subject leaves it (notes/45 §38) */
	beq	1f
	add	2,d0				/* mm -> 5 mm units, rounded */
	clr	d1
	mov	d1,mdr
	mov	5,d1
	divu	d1,d0
	cmp	0x3fff,d0			/* 82 m and over: infinity too, as premf_save has it for the lever-down side */
	bcs	2f
1:	mov	0xffff,d0
2:	movhu	(S_PMF_TGT,a2),d1
	cmp	d0,d1				/* the same: nothing to draw */
	beq	9f
	movhu	d0,(S_PMF_TGT,a2)
	call	premf_xt,[],0
	call	RENDER,[],0
	mov	a0,a1
	mov	(S_W,a2),a0
	clr	d0
	call	SetHandle,[],0
9:	ret	[d2,d3,a2,a3],20

	.balign	4
items:
	.long	STRIP_DESC, 0, 0		/* the stock bottom strip (its image is 640 px wide) */
	.long	desc_strip2, 0, 0		/* the same image again for x 640..719 */
	.long	desc_exit, 1, 913		/* "Exit [MENU]" */
	.long	desc_set, 1, 197		/* "Set [OK]" */
	.long	desc_title, 2, title_w		/* "Preset MF" */
	.long	desc_hint, 2, hint_w		/* "[rear dial]Distance  [shutter]Lens", stock glyphs */
	.long	0

/* text item (88 B), field by field as the stock label 0x8010 */
	.macro	TEXT id, x, y, w, h
	.hword	0x8010, \id
	.long	1f
	.hword	9, 0
	.long	key_zero
	.long	2, 0, 0, 0xf, 0xf
	.hword	0x100, 0
	.long	0, 0, 1
	.hword	0xffff, 0
	.long	7, 1, 0, 0, 0, 100, 1, 0
1:	.hword	\x, \y, \w, \h, \x, \y, \w, \h
	.endm
/* the stock strip item 0x60e161b0, word for word, with id 0x303 and its own rect */
desc_strip2:
	.hword	0x8003, 0x303
	.long	1f, 0x40009, 0x60e15c70, 1, 0, 0, 0xf, 0xf, 0x101, 0, 0, 1, 0x202, 0x60e15e04, 0x60e15e24, 0, 0, 0x64, 1, 0, 0xf
1:	.hword	640, 439, 80, 42, 640, 439, 80, 42
desc_exit:	TEXT 0x300, 20, 443, 220, 32
desc_set:	TEXT 0x301, 616, 443, 104, 32
	.global	desc_title			/* also lookinfo.s's template */
desc_title:	TEXT 0x302, 20, 20, 400, 32
desc_hint:	TEXT 0x304, 230, 443, 380, 32
key_zero:	.long	0, 0
title_w:	.hword	'P', 'r', 'e', 's', 'e', 't', ' ', 'M', 'F', 0
hint_w:	.hword	'@', 'A', '0', '1', 'D', '@', 'D', 'i', 's', 't', 'a', 'n', 'c', 'e', ' ', ' '
	.hword	'@', 'A', '0', '2', '0', '@', 'L', 'e', 'n', 's', 0

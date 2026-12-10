/* ============================================================================
 * test_plugin.s — "hello v2" proof-of-life plugin for the E-M5 II (0x1180,
 * fw 4.1) Caduceus-port plugin layer (cc_profiles/cc_stub.s .plug, notes/22,
 * ABI v2 per notes/35 §4).
 * ----------------------------------------------------------------------------
 * Follows the upstream caduceus-ep7 plugin rules (docs/PLUGINS.md §4):
 *   - position-independent: own data only through d0 = B (uncached block);
 *   - firmware only through the API table (a0), entered with a bare `calls`;
 *   - no file / flash / settings writes; keeps d2, d3, a2, a3 and the stack.
 *
 * init(a0 = api, d0 = B) -> d0 = 0 accept. Fail-closed handshake (notes/35
 * §4.2): refuses unless the api table is ABI v2 (abi 2, >= 3 words) and its
 * build tag starts with the expected bytes. Effect (read back with U_SHELL
 * `file memdump` at B + result):
 *   +0 u32 'RAN1' (written last)   +4 u32 live PictureMode (prop 38017)
 *   +8 u32 api table pointer seen  +12 u32 api abi/count word
 *
 * handler_lv(a0 = api, d0 = event, d1 = P) — registered for EVT_LV_TICK in
 * plug_table below. Writes to B + result2 (reached via the P+8164 = B
 * contract): +0 'HND1' (last), +4 u32 P, +8 u32 event.
 * ========================================================================== */
	.equ	API_ABI,      0               /* u16 abi, u16 count */
	.equ	API_TAG,      4               /* -> ASCII build tag */
	.equ	API_PROP_GET, 8
	.equ	PROP_PIC_MODE, 38017          /* 0x9481 live PictureMode (9 = Color Creator) */
	.equ	RAN_MAGIC,    0x314e4152      /* "RAN1" */
	.equ	HND_MAGIC,    0x31444e48      /* "HND1" */
	.equ	PL_B_OFF,     8164            /* P+8164 = plugin block B (loader contract) */
	.equ	EVT_LV_TICK,  0xf001          /* live-view tick (GUI filter site, notes/29) */
	.equ	TAG_W0,       0x354d2d45      /* "E-M5" — first word of the build tag */
	.equ	TAG_W1,       0x43204949      /* "II C" — second word (fail-closed, §4.2) */

	.text
	.global	init
init:
	add	-16,sp                       /* (0) calls ret slot, (4) B, (8) api, (12)- */
	mov	d0,(4,sp)
	mov	a0,(8,sp)

	mov	(API_ABI,a0),d1              /* abi 2 and >= 3 words */
	movhu	(API_ABI,a0),d0
	cmp	2,d0
	bne	.decline
	mov	d1,d0
	lsr	16,d0
	cmp	3,d0
	bcs	.decline

	mov	(API_TAG,a0),a1              /* build tag must match (firmware constant) */
	mov	(a1),d0
	cmp	TAG_W0,d0
	bne	.decline
	add	4,a1
	mov	(a1),d0
	cmp	TAG_W1,d0
	bne	.decline

	mov	(API_PROP_GET,a0),a1
	mov	PROP_PIC_MODE,d0
	clr	d1
	calls	(a1)                         /* d0 = PictureMode */

	mov	(4,sp),a0
	add	result,a0                    /* a0 = B + result (uncached) */
	mov	d0,(4,a0)
	mov	(8,sp),d0
	mov	d0,(8,a0)
	mov	(8,sp),a1
	mov	(API_ABI,a1),d0
	mov	d0,(12,a0)
	mov	RAN_MAGIC,d0
	mov	d0,(a0)                      /* marker last */
	clr	d0
	add	16,sp
	rets
.decline:
	mov	1,d0
	add	16,sp
	rets

/* handler_lv — a0 = api, d0 = event, d1 = P; keeps d2, d3, a2, a3 (author
 * rule; pl_dispatch restores them defensively anyway). */
	.global	handler_lv
handler_lv:
	add	-16,sp
	mov	d0,(4,sp)                    /* event */
	mov	d1,(8,sp)                    /* P */
	mov	d1,a1
	mov	(PL_B_OFF,a1),a1             /* B (uncached) */
	add	result2,a1                   /* a1 = B + result2 */
	mov	(8,sp),d0
	mov	d0,(4,a1)                    /* P */
	mov	(4,sp),d0
	mov	d0,(8,a1)                    /* event */
	mov	HND_MAGIC,d0
	mov	d0,(a1)                      /* marker last */
	clr	d0
	add	16,sp
	rets

	.balign	4
result:
	.long	0, 0, 0, 0
result2:
	.long	0, 0, 0

/* ABI v2 handler table (notes/35 §4): {u32 event, u32 fn, u32 flags} entries.
 * build.sh reads plug_table/plug_table_end to fill the header; first match
 * wins in pl_dispatch. */
	.balign	4
	.global	plug_table
plug_table:
	.long	EVT_LV_TICK
	.long	handler_lv
	.long	0                           /* flags */
	.global	plug_table_end
plug_table_end:

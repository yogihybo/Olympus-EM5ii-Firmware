/* ============================================================================
 * test_plugin.s — "hello" proof-of-life plugin for the E-M5 II (0x1180, fw 4.1)
 * Caduceus-port plugin layer (cc_profiles/cc_stub.s .plug, notes/22).
 * ----------------------------------------------------------------------------
 * Follows the upstream caduceus-ep7 plugin rules (docs/PLUGINS.md §4):
 *   - position-independent: own data only through d0 = B (uncached block);
 *   - firmware only through the API table (a0), entered with a bare `calls`;
 *   - no file / flash / settings writes; keeps d2, d3, a2, a3 and the stack.
 *
 * init(a0 = api, d0 = B) -> d0 = 0 accept.
 * Effect (read back with U_SHELL `file memdump` at B + result):
 *   +0 u32 'RAN1' (written last)   +4 u32 live PictureMode (prop 38017)
 *   +8 u32 api table pointer seen  +12 u32 api abi/count word
 * ========================================================================== */
	.equ	API_ABI,      0               /* u16 abi, u16 count */
	.equ	API_PROP_GET, 8
	.equ	PROP_PIC_MODE, 38017          /* 0x9481 live PictureMode (9 = Color Creator) */
	.equ	RAN_MAGIC,    0x314e4152      /* "RAN1" */

	.text
	.global	init
init:
	add	-12,sp                       /* (0) calls ret slot, (4) B, (8) api */
	mov	d0,(4,sp)
	mov	a0,(8,sp)

	mov	(API_ABI,a0),d1              /* abi 1 and >= 2 words */
	movhu	(API_ABI,a0),d0
	cmp	1,d0
	bne	.decline
	mov	d1,d0
	lsr	16,d0
	cmp	2,d0
	bcs	.decline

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
	add	12,sp
	rets
.decline:
	mov	1,d0
	add	12,sp
	rets

	.balign	4
result:
	.long	0, 0, 0, 0

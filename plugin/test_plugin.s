/* ============================================================================
 * test_plugin.s  —  minimal PIC proof-of-life plugin for the E-M5 II loader
 * ----------------------------------------------------------------------------
 * Packaged by plugin/pack.py into PLUGIN.BIN and loaded by stub/hls_loader.s
 * at the first half-press.  On run it writes a marker file
 *   C:\E118MOD\RAN.TXT   ("E118 plugin ran\n")
 * to the card (visible proof needing only the camera) and also drops a line in
 * the debug trace buffer.  No flash writes, no absolute self-references.
 *
 * ABI:  entered via `calls` as  init(a0 = api_table, d0 = B)
 *   B = this block's UNCACHED base (data base); return d0 = 0 to be accepted.
 * PIC:  own data is reached as (B + label); firmware is reached only through
 *   the api_table helper thunks (fixed address) via bare `calls`.  Linked at
 *   0x20 so every `label` already equals its file offset, hence its runtime
 *   address is exactly (B + label) = (d0 + label).
 *
 * api_table layout (stub/hls_loader.s):
 *   +0 u16 abi_ver  +2 u16 count
 *   +8 api_fopen  +12 api_fwrite  +16 api_fclose  +20 api_trace
 * ========================================================================== */
	.equ	API_FOPEN,  8
	.equ	API_FWRITE, 12
	.equ	API_FCLOSE, 16
	.equ	API_TRACE,  20

	.text
	.global init
init:                                    /* a0 = api_table, d0 = B */
	add	-8,sp
	mov	d0,(sp)                      /* (0,sp) = B               */
	mov	a0,(4,sp)                    /* (4,sp) = api_table       */

	/* trace: api_trace(B + msg) — harmless, always-writes buffer */
	mov	d0,a0
	add	msg,a0                       /* a0 = runtime msg ptr     */
	mov	(4,sp),a2
	mov	(API_TRACE,a2),a2
	calls	(a2)

	/* h = fopen(B + path, B + mode) */
	mov	(sp),d0
	mov	d0,a0
	add	path,a0                      /* a0 = runtime path ptr    */
	mov	(sp),d0
	mov	d0,a1
	add	mode,a1                      /* a1 = runtime "wd" ptr    */
	mov	(4,sp),a2
	mov	(API_FOPEN,a2),a2
	calls	(a2)                         /* d0 = handle (0 = fail)   */
	mov	d0,a3                        /* a3 = handle              */
	cmp	0,a3
	beq	.done

	/* fwrite(h, MSGLEN, 1, B + msg) */
	mov	a3,a0                        /* a0 = handle              */
	mov	(sp),d0
	mov	d0,a1
	add	msg,a1                       /* a1 = runtime msg ptr     */
	mov	MSGLEN,d0                    /* d0 = size                */
	mov	1,d1                         /* d1 = count               */
	mov	(4,sp),a2
	mov	(API_FWRITE,a2),a2
	calls	(a2)

	/* fclose(h) */
	mov	a3,a0
	mov	(4,sp),a2
	mov	(API_FCLOSE,a2),a2
	calls	(a2)

.done:
	clr	d0                           /* accept */
	add	8,sp
	rets

/* ---- plugin-local data (loaded with the code; read via B + label) ------- */
	.balign 4
path:
	.asciz	"C:\\E118MOD\\RAN.TXT"
mode:
	.asciz	"wd"
	.balign 4
msg:
	.ascii	"E118 plugin ran\n"
	.equ	MSGLEN, . - msg
msg_end:

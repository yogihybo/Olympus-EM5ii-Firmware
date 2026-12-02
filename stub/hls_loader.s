/* ============================================================================
 * hls_loader.s  —  E-M5 II (0x1180, fw 4.1) SD-card code-loader stub
 * ----------------------------------------------------------------------------
 * Panasonic MN103S / AM33-2 (TruePic VII).  Assemble with mn10300-elf-as,
 * link at the blob base (BLOB_BASE below), then splice into the decoded block
 * image and patch the 7-byte hook.  See stub/README.md and notes/04,05,06,07.
 *
 * WHAT IT DOES
 *   The firmware's HLS_EVENT task fetches each app-event inside
 *   sub_606cd49b via  `call appevent::Wait_Event` at 0x606cd4a8.  We overwrite
 *   that call with `jmp stub`.  The stub replays the exact call, and the FIRST
 *   time the fetched event is a half-press (0x02000100) in a given power-on it
 *   reads C:\E118MOD\PLUGIN.BIN from the card into a 16 KB heap block,
 *   validates magic/fwid/size/CRC-32, and calls the plugin's init().  Then it
 *   resumes the original code path (store event, return) unchanged.
 *
 * WHY THE HOOK NEEDS NO TASK-ID GATE
 *   sub_606cd49b is reached ONLY from the HLS_EVENT task loop
 *   (sub_606cd1ac <- sub_606cd0fe), so context is guaranteed (notes/04).
 *
 * ONE-SHOT LATCH (auto-resets every power-on, no .bss hunt)
 *   `latch` is a byte INSIDE this blob, flash-initialised to 0.  c_start
 *   (sub_60041acf -> sub_60042276) copies the whole block-00 image to RAM in
 *   one contiguous DMA (0x60130000..0x61136000) on every boot, so `latch` is
 *   re-zeroed at each power-on (notes/06).  The stub flips it to 1 via the
 *   UNCACHED alias (+0x40000000) so the write bypasses cache coherency issues.
 * ========================================================================== */

/* ---- external firmware entry points + hook geometry --------------------
 * These are DEFINED IN THE LINKER SCRIPT (stub/em5ii.ld), NOT here: they must
 * stay UNDEFINED to the assembler so `call`/`jmp` emit PC-relative relocations
 * that ld resolves as (target - PC).  A `.equ` here makes them absolute
 * constants and the call encodes the address AS the displacement (wrong).
 *   WAIT_EVENT    0x602d4211  appevent::Wait_Event   [d2,d3,a2,a3],0x54
 *   SCHEAP_ALLOC  0x600233b6  d0=size -> a0=ptr       [],4
 *   SCHEAP_FREE   0x600233f5  a0=ptr                  [],4
 *   FILEIF_FOPEN  0x6058c531  a0=path,a1=mode -> d0=h [],4
 *   FILEIF_FREAD  0x6058c6c3  a0=h,d0=sz,d1=cnt,a1=buf [d2,d3,a2,a3],0x18
 *   FILEIF_FSIZE  0x6058ce3b  a0=h -> d0=size         [d2,d3,a2,a3],0x2c
 *   FILEIF_FCLOSE 0x6058c53a  a0=h                    [d2,a2,a3],0x10
 *   RESUME        0x606cd4af  original next insn (mov d0,(a2))
 *   (HOOK_SITE    0x606cd4a8  the displaced call; used by the patcher only)   */

/* ---- constants ---------------------------------------------------------- */
	.equ	EVENT_HALFPRESS,0x02000100   /* 1st-release PRESS appevent (notes/04) *
	                                     * CONFIRM on first live test; one-line  *
	                                     * change if the live code differs.      */
	.equ	PLUGIN_MAGIC,   0x38313145   /* bytes 'E','1','1','8' read LE         */
	.equ	PLUGIN_FWID,    0x11800401   /* body 0x1180 << 16 | fw 4.1            */
	.equ	HDR_SIZE,       32
	.equ	BUF_SIZE,       16384
	.equ	CRC_POLY,       0xedb88320   /* reflected CRC-32 (zlib)               */

	.text
	.balign 4
	.global stub

/* ==========================================================================
 * stub — entry by `jmp` from HOOK_SITE; runs inside sub_606cd49b's frame.
 *   On entry regs are exactly as at 0x606cd4a8 (jmp preserves everything):
 *   a2 = out_ptr (caller stores *a2 = event at RESUME).
 * ========================================================================== */
stub:
	/* replay the displaced instruction verbatim: d0 <- event code,
	 * d2/d3/a2/a3 preserved by the callee (so a2 still = out_ptr). */
	call	WAIT_EVENT,[d2,d3,a2,a3],0x54

	/* already loaded this power-on?  latch != 0 -> skip. */
	movbu	(latch + 0x40000000),d1      /* uncached read */
	cmp	0,d1
	bne	.Lresume

	/* is this the half-press press event? */
	cmp	EVENT_HALFPRESS,d0
	bne	.Lresume

	/* commit: set latch now so a bad card can't retry every half-press. */
	mov	1,d1
	movbu	d1,(latch + 0x40000000)      /* uncached write */

	/* preserve the event (d0) across the loader; a2 is preserved by the
	 * loader call's [.,.,a2,.] save-list. */
	add	-4,sp
	mov	d0,(sp)
	call	loader,[d2,d3,a2,a3],0x10
	mov	(sp),d0
	add	4,sp

.Lresume:
	jmp	RESUME                        /* -> mov d0,(a2); clr d0; ret */

/* ==========================================================================
 * loader — allocate, read, validate, and call the card plugin.
 *   frame: call loader,[d2,d3,a2,a3],0x10   (local slot at (8,sp) for B)
 *   register roles after fopen:  a2 = B (uncached),  a3 = handle,  d2 = size
 * ========================================================================== */
loader:
	mov	BUF_SIZE,d0
	call	SCHEAP_ALLOC,[],4            /* a0 = B (class-2 pool); 0 = fail */
	cmp	0,a0
	beq	.Lret                        /* nothing allocated */

	/* normalise B to both aliases regardless of which the pool returned:
	 *   phys = B & 0x1fffffff ; uncached = phys|0xa0000000 */
	mov	a0,d0
	and	0x1fffffff,d0
	or	0xa0000000,d0
	mov	d0,a2                        /* a2 = B (uncached) */
	mov	a2,(8,sp)                    /* spill: fopen preserves nothing */

	mov	path,a0
	mov	mode,a1
	call	FILEIF_FOPEN,[],4           /* d0 = handle */
	mov	d0,a3                        /* a3 = handle */
	mov	(8,sp),a2                    /* reload B */
	cmp	0,a3
	beq	.LfreeB                      /* open failed */

	mov	a3,a0
	call	FILEIF_FSIZE,[d2,d3,a2,a3],0x2c   /* d0 = size; a2,a3 kept */
	mov	d0,d2                        /* d2 = size */
	cmp	HDR_SIZE+1,d2
	blt	.Lclose                      /* size < 33 */
	cmp	BUF_SIZE,d2
	bgt	.Lclose                      /* size > 16384 */

	mov	a3,a0
	mov	d2,d0
	mov	1,d1
	mov	a2,a1
	call	FILEIF_FREAD,[d2,d3,a2,a3],0x18   /* d0 = bytes read */
	cmp	d2,d0
	bne	.Lclose                      /* short read */

	mov	a3,a0
	call	FILEIF_FCLOSE,[d2,a2,a3],0x10     /* d2(size),a2(B) kept */

	/* ---- header validation (reads via a2 = uncached B) ---- */
	mov	(a2),d0                      /* [+0] magic */
	cmp	PLUGIN_MAGIC,d0
	bne	.LfreeB
	mov	(12,a2),d0                   /* [+12] fwid */
	cmp	PLUGIN_FWID,d0
	bne	.LfreeB
	mov	(16,a2),d0                   /* [+16] size field */
	cmp	d2,d0
	bne	.LfreeB

	/* ---- CRC-32 over [B+8 .. B+size) == [+4] ---- */
	mov	a2,a0
	add	8,a0
	mov	d2,d1
	add	-8,d1
	call	crc32,[d2,a2],0x8           /* d0 = crc; d2,a2 kept */
	mov	(4,a2),d1
	cmp	d1,d0
	bne	.LfreeB

	/* ---- call plugin init(a0 = api, d0 = B) ; entry = cached(B)+32 ---- */
	mov	a2,d0
	and	0x1fffffff,d0
	or	0x60000000,d0                /* cached alias */
	add	HDR_SIZE,d0
	mov	d0,a1                        /* a1 = entry */
	mov	api_table,a0                 /* a0 = host API table */
	mov	a2,d0                        /* d0 = B (uncached) for plugin data */
	calls	(a1)                         /* d0==0 = accept (B kept either way) */
	ret	[d2,d3,a2,a3],0x10           /* success: B stays allocated (= code) */

.Lclose:
	mov	a3,a0
	call	FILEIF_FCLOSE,[d2,a2,a3],0x10
.LfreeB:
	mov	a2,a0
	call	SCHEAP_FREE,[],4
.Lret:
	ret	[d2,d3,a2,a3],0x10

/* ==========================================================================
 * crc32 — reflected CRC-32 (zlib).  a0 = buf, d1 = len -> d0 = crc.
 *   call crc32,[d2,a2],0x8   (preserves caller's d2,a2)
 * ========================================================================== */
crc32:
	mov	0xffffffff,d0                /* crc = ~0 */
	cmp	0,d1
	beq	.Cfin
.Cbyte:
	movbu	(a0),d2
	xor	d2,d0                        /* crc ^= byte */
	mov	8,d3
.Cbit:
	mov	d0,d2
	and	1,d2
	lsr	1,d0                         /* crc >>= 1 (logical) */
	cmp	0,d2
	beq	.Cnp
	mov	CRC_POLY,d2
	xor	d2,d0
.Cnp:
	add	-1,d3
	cmp	0,d3
	bne	.Cbit
	add	1,a0
	add	-1,d1
	cmp	0,d1
	bne	.Cbyte
.Cfin:
	mov	0xffffffff,d2
	xor	d2,d0                        /* crc ^= ~0 (final) */
	ret	[d2,a2],0x8

/* ==========================================================================
 * API helper thunks — fixed-address trampolines the plugin calls by pointer.
 * The plugin is PIC and cannot `call` a fixed firmware address PC-relatively,
 * nor set up the callee's reg-save/frame via bare `calls`.  These thunks live
 * at fixed addresses, so their PC-relative `call …,regs,imm` is correct, and
 * they are entered from the plugin with a plain `calls`/`rets` (no frame), so
 * the plugin never needs an absolute address of its own.  Args pass straight
 * through (a0/a1/d0/d1); d0 returns.
 * ========================================================================== */
api_fopen:                                   /* a0=path, a1=mode -> d0=handle */
	call	FILEIF_FOPEN,[],4
	rets
api_fwrite:                                  /* a0=h,d0=sz,d1=cnt,a1=buf -> d0=bytes */
	call	FILEIF_FWRITE,[d2,d3,a2,a3],0x18
	rets
api_fclose:                                  /* a0=handle */
	call	FILEIF_FCLOSE,[d2,a2,a3],0x10
	rets
api_trace:                                   /* a0=string -> debug trace buffer */
	call	DBG_TRACE,[d2,a2,a3],0x10
	rets

/* ==========================================================================
 * data (fixed VMA; referenced absolutely — stub/loader are NOT PIC, the
 * PLUGIN is).  Keep word tables 4-aligned (MN103 faults on unaligned loads).
 * ========================================================================== */
	.balign 4
	/* Host API table handed to the plugin as a0.  ABI v1.
	 *   +0 u16 abi_ver=1   +2 u16 count (fn-ptr entries after +4)
	 *   +4  fw_ver (string)
	 *   +8  api_fopen   +12 api_fwrite   +16 api_fclose   +20 api_trace
	 * Append-only; a plugin checks abi_ver/count before reading new fields. */
api_table:
	.short	1                            /* abi_ver  */
	.short	4                            /* count: 4 callable entries */
	.long	fw_ver                       /* +4  */
	.long	api_fopen                    /* +8  */
	.long	api_fwrite                   /* +12 */
	.long	api_fclose                   /* +16 */
	.long	api_trace                    /* +20 */

fw_ver:
	.asciz	"E-M5II 4.1 / E118 loader v0"
	.balign 4

path:
	.asciz	"C:\\E118MOD\\PLUGIN.BIN"
	.balign 4
mode:
	.asciz	"rd"
	.balign 4

	/* one-shot latch; flash value 0 -> re-zeroed by c_start DMA each boot */
latch:
	.byte	0
	.balign 4
	.global	blob_end
blob_end:

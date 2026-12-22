/* SPDX-License-Identifier: Apache-2.0
 * flash_ext_loader.s — Self-contained Flash-to-Heap Extension Loader
 * for Olympus OM-D E-M5 Mark II (0x1180, fw 4.1).
 *
 * Reads a 16 KiB extension blob directly from block 0's flashed tail in
 * logical NAND (0x41418000, payload offset 0x1117FE0) into an uncached
 * scheap_phyalloc(16384) block via the firmware's own mutex-protected
 * BML_NormalRead (sub_60073bd2, mode 0x101), verifies magic + size + CRC-32,
 * applies load-time 32-bit relocations via the uncached alias, checks that the
 * cached alias (B - 0x40000000) reads the same bytes, and calls ext_init there.
 *
 * Call it from one task only: the state word is not a lock.
 *
 * Zero SD card dependency, zero image-RAM stores, fail-closed to stock.
 */
	.am33_2

	/* Firmware entry points are provided as linker symbols (--defsym / .ld)
	 * so `call` emits proper PC-relative relocations resolved by ld:
	 *   SCHEAP_PHYALLOC = 0x60023452
	 *   SCHEAP_PHYFREE  = 0x60023491
	 *   BML_FLASH_OP    = 0x60073bd2                                           */
	.equ	BML_NORMAL_READ,  0x0101       /* BML_NormalRead                             */

	.equ	EXT_FLASH_ADDR,   0x41418000   /* 32 KiB-aligned tail in usr_addr (block 0)  */
	.equ	EXT_ALLOC_SZ,     16384        /* 16 KiB scheap_phyalloc large tier          */
	.equ	EXT_MAGIC,        0x58313145   /* "E11X" LE                                  */
	.equ	CRC_POLY,         0xedb88320   /* IEEE 802.3 / zlib CRC-32                   */
	.equ	UNCACHED_DELTA,   0x40000000   /* uncached 0xA... - 0x40000000 = cached 0x6..*/

	/* One zero-ref .bss word (boot-cleared span 0xa1b83a40..0xa1c55b18), no latch byte:
	 * 0xa1c18afa, afb and afc belong to Preset MF, the LOOKS.BIN latch and its pointer.
	 *   0 = not tried, EXT_TRIED = tried and not loaded, else the cached B      */
	.ifndef BSS_EXT_BASE
	.equ	BSS_EXT_BASE,     0xa1c18af4
	.endif
	.equ	EXT_TRIED,        1

	/* Header offsets (32 B):
	 *   +0  u32 magic ("E11X")
	 *   +4  u32 used_size (32..16384, covers header + code/data + reloc table)
	 *   +8  u16 reloc_off (byte offset of the u16 reloc table)
	 *   +10 u16 reloc_cnt (number of u16 entries: bits 0..14 the word's offset, bit 15 the
	 *           kind: 0 = address inside the blob, += B; 1 = PC-relative to stock, -= B)
	 *   +12 u32 crc32     (zlib CRC-32 of [16 .. used_size))
	 *   +16 u32 entry_init (relocated to B_cached + init_off)
	 *   +20 u32 entry_fn1  (relocated to B_cached + fn1_off)                    */
	.equ	HDR_MAGIC,        0
	.equ	HDR_SIZE,         4
	.equ	HDR_RELOC_OFF,    8
	.equ	HDR_RELOC_CNT,    10
	.equ	HDR_CRC32,        12
	.equ	HDR_ENTRY_INIT,   16
	.equ	HDR_ENTRY_FN1,    20

	.text
	.balign	4
	.global	ext_load, ext_call_fn1, ext_loader_end

/* ==========================================================================
 * ext_load() -> d0 = 0 if loaded (or already loaded), non-zero on failure.
 * Preserves d2, d3, a2, a3 and stack.
 * ========================================================================== */
ext_load:
	movm	[d2,d3,a2,a3],(sp)
	add	-12,sp                         /* (0..3) call/calls slot, (4) B_uncached, (8) B_cached */

	mov	(BSS_EXT_BASE),d0
	cmp	0,d0
	bne	.already

	mov	EXT_TRIED,d0
	mov	d0,(BSS_EXT_BASE)              /* one shot: never retry on failure */

	/* 1. Allocate 16 KiB uncached heap block */
	mov	EXT_ALLOC_SZ,d0
	call	SCHEAP_PHYALLOC,[],4
	mov	a0,d0
	cmp	0,d0
	beq	.fail_oom
	mov	a0,(4,sp)                      /* save B_uncached */
	mov	a0,a2                          /* a2 = B_uncached */

	/* 2. Read 16 KiB from logical NAND tail 0x41418000 via BML_NormalRead */
	mov	EXT_FLASH_ADDR,a1
	mov	EXT_ALLOC_SZ,d0
	mov	BML_NORMAL_READ,d1
	call	ext_flash_read,[],0
	exthu	d0
	cmp	0,d0
	bne	.fail_free

	/* 3. Validate header magic and used_size (32 .. 16384) */
	mov	(HDR_MAGIC,a2),d0
	cmp	EXT_MAGIC,d0
	bne	.fail_free

	mov	(HDR_SIZE,a2),d2               /* d2 = used_size */
	cmp	32,d2
	bcs	.fail_free
	cmp	EXT_ALLOC_SZ,d2
	bhi	.fail_free

	/* 4. Validate reloc table bounds: reloc_off + 2*reloc_cnt <= used_size */
	movhu	(HDR_RELOC_OFF,a2),d0
	movhu	(HDR_RELOC_CNT,a2),d1
	add	d1,d1                          /* d1 = 2 * reloc_cnt */
	add	d0,d1                          /* d1 = reloc_end */
	cmp	d2,d1
	bhi	.fail_free

	/* 5. Verify IEEE 802.3 CRC-32 over [16 .. used_size) */
	mov	-1,d0                          /* crc = 0xFFFFFFFF */
	mov	a2,a0
	add	16,a0                          /* ptr = B_uncached + 16 */
	mov	d2,d3
	add	-16,d3                         /* len = used_size - 16 */
.crc_byte:
	movbu	(a0),d1
	inc	a0
	xor	d1,d0
	mov	8,d1
.crc_bit:
	lsr	1,d0
	bcc	.crc_no_xor
	xor	CRC_POLY,d0
.crc_no_xor:
	add	-1,d1
	bne	.crc_bit
	add	-1,d3
	bne	.crc_byte
	not	d0
	mov	(HDR_CRC32,a2),d1
	cmp	d1,d0
	bne	.fail_free

	/* 6. Compute B_cached = B_uncached - 0x40000000 and apply relocations
	 *    via B_uncached BEFORE any instruction fetch from B_cached. */
	mov	a2,d3
	sub	UNCACHED_DELTA,d3              /* d3 = B_cached */
	mov	d3,(8,sp)

	movhu	(HDR_RELOC_CNT,a2),d2          /* d2 = count */
	cmp	0,d2
	beq	.reloc_done
	movhu	(HDR_RELOC_OFF,a2),d0
	mov	a2,a3
	add	d0,a3                          /* a3 = &reloc_offsets[0] */
.reloc_loop:
	movhu	(a3),d0                        /* bit 15 = kind, bits 0..14 = offset */
	and	0x7fff,d0
	/* bounds check: off <= EXT_ALLOC_SZ - 4 */
	cmp	EXT_ALLOC_SZ - 4,d0
	bhi	.fail_free
	mov	a2,a0
	add	d0,a0                          /* a0 = B_uncached + off (may be unaligned!) */
	movbu	(3,a0),d1
	asl	8,d1
	movbu	(2,a0),d0
	or	d0,d1
	asl	8,d1
	movbu	(1,a0),d0
	or	d0,d1
	asl	8,d1
	movbu	(a0),d0
	or	d0,d1
	movhu	(a3),d0
	add	2,a3
	and	0x8000,d0
	beq	.reloc_abs
	sub	d3,d1                          /* a call / jmp out to stock: the code moved up by B */
	bra	.reloc_put
.reloc_abs:
	add	d3,d1                          /* an address inside the blob */
.reloc_put:
	movbu	d1,(a0)
	lsr	8,d1
	movbu	d1,(1,a0)
	lsr	8,d1
	movbu	d1,(2,a0)
	lsr	8,d1
	movbu	d1,(3,a0)
	add	-1,d2
	bne	.reloc_loop
.reloc_done:

	/* 6b. The cached alias must read what was just written: a stale or dirty line there
	 *     (an earlier owner of this heap block) would run or return old bytes. */
	mov	(HDR_SIZE,a2),d2
	mov	a2,a0
	mov	d3,a1
.same_byte:
	movbu	(a0),d0
	inc	a0
	movbu	(a1),d1
	inc	a1
	cmp	d0,d1
	bne	.fail_free
	add	-1,d2
	bne	.same_byte

	/* 7. Call ext_init(d0 = B_uncached, d1 = ext_flash_read) via cached pointer at HDR_ENTRY_INIT */
	mov	(HDR_ENTRY_INIT,a2),a0
	mov	a2,d0                          /* d0 = B_uncached */
	mov	ext_flash_read,d1              /* d1 = flash read helper for secondary blocks */
	calls	(a0)
	cmp	0,d0
	bne	.fail_keep                     /* declined: keep B allocated (it has run), state stays EXT_TRIED */

	/* 8. Publish B_cached into .bss */
	mov	(8,sp),d0
	mov	d0,(BSS_EXT_BASE)
	clr	d0
	bra	.done

.already:
	cmp	EXT_TRIED,d0
	beq	.fail_oom
	clr	d0
	bra	.done

.fail_free:
	mov	(4,sp),a0
	call	SCHEAP_PHYFREE,[],4
.fail_oom:
.fail_keep:
	mov	1,d0
.done:
	add	12,sp
	ret	[d2,d3,a2,a3],16

ext_flash_read:
	add	-12,sp
	mov	d2,(8,sp)
	mov	mdr,d2
	mov	d2,(4,sp)
	mov	(8,sp),d2
	call	BML_FLASH_OP,[d2,d3,a2,a3],20
	mov	(4,sp),d2
	mov	d2,mdr
	mov	(8,sp),d2
	add	12,sp
	retf	[],0

	.ifndef	EXT_BLOCK                      /* the test suite's example; the feature block has stubs.s */
/* ==========================================================================
 * ext_call_fn1(d0 = arg) -> d0 = result (or -1 if extension not loaded).
 * Example feature trampoline showing zero-overhead dispatch when loaded
 * and clean stock fallback when unloaded.
 * ========================================================================== */
ext_call_fn1:
	add	-8,sp
	mov	(BSS_EXT_BASE),a0
	mov	a0,d1
	cmp	EXT_TRIED,d1
	bls	.fn1_unloaded                  /* 0 or EXT_TRIED */
	mov	(HDR_ENTRY_FN1,a0),a1
	calls	(a1)
	add	8,sp
	ret	[],0
.fn1_unloaded:
	mov	-1,d0
	add	8,sp
	ret	[],0
	.endif

ext_loader_end:

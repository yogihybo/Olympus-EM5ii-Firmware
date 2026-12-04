/* SPDX-License-Identifier: Apache-2.0
 * patch_loader.s — E-M5 II (0x1180, fw 4.1) one-shot SD-card patch loader
 *                  (Track E, notes/22). RAM-test first; never flashed here.
 *
 * On the first half-press after power-on it reads C:\E118MOD\PATCH.BIN,
 * validates the WHOLE file (magic, fw id, size, CRC-32, every record's
 * address window and expected original bytes) before touching any code RAM,
 * then applies all records with interrupts masked and chains straight into
 * the freshly-written Caduceus hls_hook so LOOKS.BIN loads on the same
 * half-press. Any failure frees the buffer and leaves the camera 100% stock.
 *
 * Placement (two pieces, both in block-0 free tail padding):
 *   .pl_main  @ 0xa03f8128  sec1 cave, SAME address as Caduceus hls_hook.
 *             Linked at the UNCACHED alias and entered via the uncached alias
 *             from the HLS site, so no CPU1 I-cache line is ever created for
 *             0x603f8128.. while the loader runs. After apply the bytes there
 *             ARE hls_hook (enforced below), so a stale I-cache copy of the
 *             site jmp (-> 0xa03f8128) still lands on valid code.
 *   .pl_apply @ 0xa068f790  sec2 tail (112 B, unused by Caduceus). The copy
 *             loop runs from here because .pl_main is overwritten by the
 *             records it applies. PATCH.BIN may never write this window.
 *
 * Trigger: HLS site 0x606cd4a8 `call Wait_Event` -> `jmp 0xa03f8128; nop; nop`.
 *
 * PATCH.BIN (all LE):
 *   +0  u32 magic  "E11P"          +4 u16 version (1)   +6 u16 count (1..64)
 *   +8  u32 fw id  0x11804100      +12 u32 file size
 *   +16 u32 crc32  zlib CRC-32 of [0..16) || [20..size)
 *   +20 12 B reserved
 *   +32 records, each 4-aligned:
 *     +0 u32 dst (cached 0x60.. VMA)   +4 u16 len   +6 u16 flags
 *     flags == 1 (CAVE): new[len]           whole range inside one free cave
 *     flags == 0 (HOOK): orig[len] new[len] len <= 16, inside block 0, RAM
 *                        must equal orig[] exactly before anything is written
 */

	.equ	EVENT_HALFPRESS, 0x02000100
	.equ	PL_MAGIC,        0x50313145   /* "E11P" LE                        */
	.equ	PL_VERSION,      1
	.equ	PL_FWID,         0x11804100   /* body 0x1180, fw 4.1.00           */
	.equ	PL_HDR,          32
	.equ	PL_MIN_SZ,       48           /* header + 1 minimal record        */
	.equ	PL_MAX_SZ,       16384
	.equ	PL_BUF_SZ,       16384
	.equ	PL_MAX_REC,      64
	.equ	PL_MAX_LEN,      2048
	.equ	PL_HOOK_MAX,     16
	.equ	PL_F_CAVE,       1
	.equ	UNCACHED,        0x40000000
	.equ	BLK0_LO,         0x60130000   /* c_start boot DMA span            */
	.equ	BLK0_HI,         0x61136000
	.equ	APPLY_LO,        0x6068f790   /* sec2 tail: never patchable       */
	.equ	APPLY_HI,        0x6068f800
	.equ	ENTRY_C,         0x603f8128   /* shared loader / hls_hook entry   */
	.equ	CRC_POLY,        0xedb88320
	.equ	PSW_IE_OFF,      0xf7ff       /* and-mask clearing PSW.IE (bit 11)*/

/* ==========================================================================
 * pl_hook — entered via jmp 0xa03f8128 from the HLS site (0x606cd4a8).
 * ========================================================================== */
	.section .pl_main,"ax"
	.global	pl_hook, pl_load, pl_check, pl_apply, pl_end
pl_hook:
	call	WAIT_EVENT,[d2,d3,a2,a3],0x54

	movbu	(pl_latch),d1                /* uncached: linked at 0xa03f.. */
	cmp	0,d1
	bne	.Lhres
	cmp	EVENT_HALFPRESS,d0
	bne	.Lhres
	mov	1,d1
	movbu	d1,(pl_latch)                /* one shot per power-on        */

	add	-8,sp
	mov	d0,(4,sp)                    /* keep (0,sp) for call ret PC  */
	call	pl_load,[d2,d3,a2,a3],0x20   /* a0 = validated B, or 0       */
	mov	(4,sp),d0
	add	8,sp
	cmp	0,a0
	beq	.Lhres
	jmp	pl_apply                     /* never returns here           */
.Lhres:
	jmp	HLS_RESUME

/* ==========================================================================
 * pl_load — read + fully validate PATCH.BIN. Out: a0 = uncached B or 0.
 * Frame 0x20: (28)d2 (24)d3 (20)a2 (16)a3 (12)size_lo (8)size_hi (4)B (0)ret
 * ========================================================================== */
pl_load:
	mov	pl_path,a0
	mov	sp,a1
	add	8,a1                         /* &size_hi */
	mov	sp,a2
	mov	a2,d0
	add	12,d0                        /* &size_lo */
	call	FILEIF_FSIZE,[d2,d3,a2,a3],0x2c
	cmp	0,d0
	bne	.Lnone
	mov	(8,sp),d0
	cmp	0,d0
	bne	.Lnone
	mov	(12,sp),d2                   /* d2 = filesize */
	cmp	PL_MIN_SZ,d2
	bcs	.Lnone
	cmp	PL_MAX_SZ,d2
	bhi	.Lnone

	mov	PL_BUF_SZ,d0
	call	SCHEAP_PHYALLOC,[],4         /* a0 = uncached B */
	cmp	0,a0
	beq	.Lnone
	mov	a0,(4,sp)

	mov	pl_path,a0
	mov	pl_mode,a1
	call	FILEIF_FOPEN,[],4
	mov	a0,a3                        /* a3 = fp */
	mov	(4,sp),a2                    /* a2 = B  */
	mov	(12,sp),d2
	cmp	0,a3
	beq	.Lfree

	mov	a2,a0
	mov	1,d0
	mov	d2,d1
	mov	a3,a1
	call	FILEIF_FREAD,[d2,d3,a2,a3],0x18
	cmp	d2,d0
	bne	.Lclose
	mov	a3,a0
	call	FILEIF_FCLOSE,[d2,a2,a3],0x10

	/* header */
	mov	(a2),d0
	cmp	PL_MAGIC,d0
	bne	.Lfree
	movhu	(4,a2),d0
	cmp	PL_VERSION,d0
	bne	.Lfree
	movhu	(6,a2),d3                    /* d3 = count */
	mov	d3,d0
	add	-1,d0
	cmp	PL_MAX_REC,d0
	bcc	.Lfree                       /* count-1 >= 64 -> 0 or > 64 */
	mov	(8,a2),d0
	cmp	PL_FWID,d0
	bne	.Lfree
	mov	(12,a2),d0
	cmp	d2,d0
	bne	.Lfree

	/* CRC-32 over [0..16) || [20..size) */
	mov	0xffffffff,d0
	mov	a2,a0
	mov	16,d1
	call	pl_crc,[d2,d3,a2],0x0c
	mov	a2,a0
	add	20,a0
	mov	d2,d1
	add	-20,d1
	call	pl_crc,[d2,d3,a2],0x0c
	mov	0xffffffff,d1
	xor	d1,d0
	mov	(16,a2),d1
	cmp	d1,d0
	bne	.Lfree

	/* every record, before any write */
	mov	a2,a0
	mov	d2,d0
	mov	d3,d1
	call	pl_check,[d2,d3,a2,a3],0x18
	cmp	0,d0
	bne	.Lfree

	mov	a2,a0
	ret	[d2,d3,a2,a3],0x20

.Lclose:
	mov	a3,a0
	call	FILEIF_FCLOSE,[d2,a2,a3],0x10
.Lfree:
	mov	a2,a0
	call	SCHEAP_PHYFREE,[],4
.Lnone:
	mov	0,a0
	ret	[d2,d3,a2,a3],0x20

/* ==========================================================================
 * pl_check — walk all records, read-only. In: a0 = B, d0 = size, d1 = count.
 * Out: d0 = 0 accept, else reject. Leaf.
 * Frame 0x18: (20)d2 (16)d3 (12)a2 (8)a3 (4)rec_dst_end (0)entry_found
 * ========================================================================== */
pl_check:
	mov	a0,a2
	add	PL_HDR,a2                    /* a2 = p   */
	mov	a0,a3
	add	d0,a3                        /* a3 = end */
	mov	d1,d3                        /* d3 = remaining */
	clr	d0
	mov	d0,(0,sp)                    /* entry_found = 0 */

.Lrec:
	mov	a2,d0
	add	8,d0
	mov	a3,d1
	cmp	d1,d0
	bhi	.Lbad                        /* header past end */

	mov	(a2),d2                      /* d2 = dst */
	movhu	(4,a2),d1                    /* d1 = len */
	cmp	0,d1
	beq	.Lbad
	cmp	PL_MAX_LEN,d1
	bhi	.Lbad
	mov	d2,d0
	add	d1,d0
	cmp	d2,d0
	bls	.Lbad                        /* dst + len wrapped */
	mov	d0,(4,sp)                    /* dst_end */
	movhu	(6,a2),d0
	cmp	PL_F_CAVE,d0
	beq	.Lcave
	cmp	0,d0
	bne	.Lbad

	/* ---- HOOK record: in block 0, not in apply window, orig == RAM ---- */
	cmp	PL_HOOK_MAX,d1
	bhi	.Lbad
	cmp	BLK0_LO,d2
	bcs	.Lbad
	mov	(4,sp),d0
	cmp	BLK0_HI,d0
	bhi	.Lbad
	cmp	APPLY_LO,d0                  /* dst_end <= APPLY_LO -> ok   */
	bls	.Lh_win_ok
	cmp	APPLY_HI,d2                  /* dst >= APPLY_HI -> ok       */
	bcs	.Lbad
.Lh_win_ok:
	/* record end = p + 8 + 2*len must be <= end */
	mov	d1,d0
	add	d1,d0
	add	8,d0
	add	a2,d0
	cmp	a3,d0
	bhi	.Lbad
	/* compare RAM (uncached) with orig[] */
	mov	d2,a0
	add	UNCACHED,a0
	mov	a2,a1
	add	8,a1
.Lcmp:
	movbu	(a0),d0
	movbu	(a1),d2
	cmp	d2,d0
	bne	.Lbad
	add	1,a0
	add	1,a1
	add	-1,d1
	bne	.Lcmp
	/* a1 = &new[0]; skip new[len] */
	movhu	(4,a2),d1
	add	d1,a1
	bra	.Lnext

	/* ---- CAVE record: whole range inside one free tail ---- */
.Lcave:
	mov	pl_caves,a0
	mov	(4,sp),d0                    /* dst_end */
.Lcv:
	mov	(a0),d1                      /* lo (0 = table end) */
	cmp	0,d1
	beq	.Lbad
	cmp	d1,d2
	bcs	.Lcv_next                    /* dst < lo */
	mov	(4,a0),d1                    /* hi */
	cmp	d1,d0
	bls	.Lcv_ok                      /* dst_end <= hi */
.Lcv_next:
	add	8,a0
	bra	.Lcv
.Lcv_ok:
	movhu	(4,a2),d1
	mov	a2,a1
	add	8,a1                         /* a1 = &new[0] */
	mov	a1,d0
	add	d1,d0
	cmp	a3,d0
	bhi	.Lbad                        /* new[] past end */
	/* shared-entry invariant: record at ENTRY_C must start with hls_hook's
	 * `call Wait_Event,[d2,d3,a2,a3],0x54` (7 B), so the site jmp is valid
	 * whether or not CPU1 still has the old site bytes cached. */
	cmp	ENTRY_C,d2
	bne	.Lcv_skip
	cmp	7,d1
	bcs	.Lbad
	mov	pl_entry_bytes,a0
	mov	7,d1
.Lent:
	movbu	(a0),d0
	movbu	(a1),d2
	cmp	d2,d0
	bne	.Lbad
	add	1,a0
	add	1,a1
	add	-1,d1
	bne	.Lent
	mov	1,d0
	mov	d0,(0,sp)
	add	-7,a1
	movhu	(4,a2),d1
.Lcv_skip:
	add	d1,a1                        /* a1 = past new[] */

.Lnext:
	mov	a1,d0                        /* p = align4(a1) */
	add	3,d0
	and	0xfffffffc,d0
	mov	d0,a2
	add	-1,d3
	bne	.Lrec

	mov	a3,d0                        /* consumed exactly */
	mov	a2,d1
	cmp	d1,d0
	bne	.Lbad
	mov	(0,sp),d0
	cmp	1,d0
	bne	.Lbad
	clr	d0
	ret	[d2,d3,a2,a3],0x18
.Lbad:
	mov	1,d0
	ret	[d2,d3,a2,a3],0x18

/* pl_crc — streaming reflected CRC-32 (poly 0xedb88320). Leaf.
 *   In: d0 = crc, a0 = buf, d1 = len.  Out: d0. */
pl_crc:
	cmp	0,d1
	beq	.Cdone
.Cbyte:
	movbu	(a0),d2
	xor	d2,d0
	mov	8,d3
.Cbit:
	mov	d0,d2
	and	1,d2
	lsr	1,d0
	cmp	0,d2
	beq	.Cnp
	mov	CRC_POLY,d2
	xor	d2,d0
.Cnp:
	add	-1,d3
	bne	.Cbit
	add	1,a0
	add	-1,d1
	bne	.Cbyte
.Cdone:
	ret	[d2,d3,a2],0x0c

	.balign	4
pl_caves:                                    /* free tails (notes/02); sec2 tail excluded */
	.long	0x601d6c54, 0x601d7000       /* sec0 */
	.long	0x603f8128, 0x603f8800       /* sec1 (this loader lives here) */
	.long	0x60a5f3a0, 0x60a5f800       /* sec3 */
	.long	0x60fe2200, 0x60fe2800       /* sec4 */
	.long	0x61123ea0, 0x61124000       /* sec5 */
	.long	0, 0
pl_entry_bytes:                              /* call 0x602d4211,[d2,d3,a2,a3],0x54 @ 0x603f8128 */
	.byte	0xdd, 0xe9, 0xc0, 0xed, 0xff, 0xf0, 0x54
pl_path:
	.asciz	"C:\\E118MOD\\PATCH.BIN"
pl_mode:
	.asciz	"r"
pl_latch:
	.byte	0                            /* boot DMA re-zeroes it each power-on */
pl_end:

/* ==========================================================================
 * pl_apply — sec2 tail, never overwritten. Entered by jmp from pl_hook with
 *   a0 = validated uncached B, d0 = event, sp/d2/d3/a2/a3 = as at site entry.
 * Writes every record through the uncached alias with PSW.IE masked, frees
 * B, then resumes in the fresh hls_hook right after its Wait_Event call.
 * ========================================================================== */
	.section .pl_apply,"ax"
pl_apply:
	movm	[d2,d3,a2,a3],(sp)
	add	-12,sp                       /* (0,sp) stays free for call ret PC */
	mov	d0,(4,sp)                    /* event */
	mov	a0,(8,sp)                    /* B     */
	movhu	(6,a0),d2                    /* count */
	mov	a0,a2
	add	PL_HDR,a2
	mov	psw,d3
	and	PSW_IE_OFF,psw
.Ar:
	mov	(a2),a3
	add	UNCACHED,a3                  /* uncached dst */
	movhu	(4,a2),d1
	mov	a2,a1
	add	8,a1
	movhu	(6,a2),d0
	cmp	PL_F_CAVE,d0
	beq	.Acp
	add	d1,a1                        /* hook: skip orig[] */
.Acp:
	movbu	(a1),d0
	movbu	d0,(a3)
	add	1,a1
	add	1,a3
	add	-1,d1
	bne	.Acp
	mov	a1,d0
	add	3,d0
	and	0xfffffffc,d0
	mov	d0,a2
	add	-1,d2
	bne	.Ar
	mov	d3,psw

	mov	(8,sp),a0
	call	SCHEAP_PHYFREE,[],4
	mov	(4,sp),d0
	add	12,sp
	movm	(sp),[d2,d3,a2,a3]
	jmp	HLS_CHAIN
pl_apply_end:

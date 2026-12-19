/* SPDX-License-Identifier: Apache-2.0
 * flash_ext_probe.s — read-only camera check for the Flash-to-Heap loader (RAM test only, notes/46).
 *
 * Entered by a jmp that replaces hls_hook's exit jmp (0x603f8158), so it runs in the half-press
 * event task, after LOOKS.BIN, where the loader itself is to run. On the first half-press it
 *   1. takes one 16 KiB heap block B (never freed) and fills it with 0xa5,
 *   2. reads five 2 KiB flash pages into B + 2048 * (1..5) through BML_FLASH_OP, mode 0x0101,
 *   3. runs the real ext_load: the flash tail is blank, so it must fail and fall back to stock,
 *   4. writes the results to B + 0..31, the magic last.
 * B is found in a dump of the large heap by its magic. Every other event passes straight through.
 *   +0 "NPRB"  +4..+23 the five read results  +24 ext_load's result  +28 its state word
 */
	.am33_2
	.equ	BML_NORMAL_READ,  0x0101       /* read; 0x00xx would write, 0x02xx erase     */
	.equ	EVENT_HALFPRESS,  0x02000100
	.equ	BSS_EXT_BASE,     0xa1c18af4   /* ext_load's state: 0 until it has run once  */
	.equ	PROBE_MAGIC,      0x4252504e   /* "NPRB" */

	.text
	.balign	4
	.global	ext_probe
ext_probe:
	cmp	EVENT_HALFPRESS,d0
	bne	.Lstock
	mov	(BSS_EXT_BASE),d1
	cmp	0,d1
	bne	.Lstock
	add	-8,sp
	mov	d0,(4,sp)                      /* (0,sp) stays free for the call's return PC */
	call	probe_run,[d2,d3,a2,a3],20
	mov	(4,sp),d0
	add	8,sp
.Lstock:
	jmp	HLS_NEXT                       /* where the replaced jmp went */

probe_run:                                     /* frame 20: regs in (4..19,sp) */
	mov	16384,d0
	call	SCHEAP_PHYALLOC,[],4
	mov	a0,a2                          /* a2 = B (uncached) */
	cmp	0,a2
	beq	.Lload
	mov	0xa5a5a5a5,d0
	mov	4096,d1
.Lfill:
	mov	d0,(a0)
	inc4	a0
	add	-1,d1
	bne	.Lfill

	mov	pages,a3
	mov	1,d3                           /* d3 = page number */
.Lread:
	mov	d3,d0
	asl	11,d0
	mov	a2,a0
	add	d0,a0                          /* RAM: B + 2048 * n */
	mov	(a3),a1                        /* flash page */
	mov	2048,d0
	mov	BML_NORMAL_READ,d1
	call	BML_FLASH_OP,[d2,d3,a2,a3],20
	exthu	d0
	mov	d3,d1
	asl	2,d1
	mov	a2,a0
	add	d1,a0
	mov	d0,(a0)                        /* result word n */
	inc4	a3
	add	1,d3
	cmp	6,d3
	bne	.Lread

.Lload:
	call	ext_load,[],0                  /* it saves its own registers */
	cmp	0,a2
	beq	.Lprobe_out
	mov	d0,(24,a2)
	mov	(BSS_EXT_BASE),d0
	mov	d0,(28,a2)
	mov	PROBE_MAGIC,d0
	mov	d0,(a2)
.Lprobe_out:
	ret	[d2,d3,a2,a3],20

	.balign	4
	.global	pages
pages:	.long	0x40300000                     /* container header, start of block 0          */
	.long	0x40b00000                     /* the middle of block 0                      */
	.long	0x41410800                     /* tail, just before sec7's slot: blank       */
	.long	0x41418000                     /* where the feature block is to go: blank    */
	.long	0x4175f800                     /* last page: blank, then the 32-byte trailer */

/* SPDX-License-Identifier: Apache-2.0
 * flash_ext_test.s — Test payload for the Flash-to-Heap Extension Loader.
 *
 * Linked at virtual address 0x00000000 with --emit-relocs so pack_flash_ext.py
 * collects the relocations automatically. PROP_GET is a linker symbol (--defsym). Demonstrates:
 *   1. Normal absolute data/string/table pointers relocated at load time.
 *   2. Calling stock functions at fixed addresses: an address in a register (not relocated)
 *      and a direct `call` (PC-relative, so relocated the other way).
 *   3. Run-time state written only through B_uncached. Read it there too: the loader has
 *      already pulled the whole blob through the cached alias.
 *   4. Dispatching a feature handler (ext_fn1) that uses a relocated LUT.
 */
	.am33_2

	/* PROP_GET (0x60076bc6): d0=key, d1=idx, a0=0 -> d0, ret [d2,d3],12 */
	.equ	PROP_PIC_MODE,    38017        /* 0x9481 live PictureMode               */
	.equ	OK_MAGIC,         0x4f313145   /* "E11O" LE                             */

	.section .header,"ax"
	.global	hdr_start
hdr_start:
	.long	0x58313145                     /* +0  magic = "E11X"                    */
	.long	0                              /* +4  used_size (patched by packer)     */
	.short	0                              /* +8  reloc_off (patched by packer)     */
	.short	0                              /* +10 reloc_cnt (patched by packer)     */
	.long	0                              /* +12 crc32     (patched by packer)     */
	.long	ext_init                       /* +16 entry_init (relocated!)           */
	.long	ext_fn1                        /* +20 entry_fn1  (relocated!)           */
	.long	0                              /* +24 entry_fn2                         */
	.long	0                              /* +28 reserved                          */

	.text
	.balign	4
	.global	ext_init, ext_fn1

/* ext_init(d0 = B_uncached) -> d0 = 0 accept.
 * Entered via `calls (a0)` (return PC at (sp)), so we save/restore our own
 * callee-saved regs and return with `rets`. */
ext_init:
	add	-12,sp                         /* (0..3) call/ret slot, (4) saved d2, (8) B_uncached */
	mov	d2,(4,sp)
	mov	d0,(8,sp)

	/* 1. Call stock firmware PROP_GET(38017, 0, 0) directly (ret [d2,d3],12)
	 *    using a relocated return label — zero firmware thunks needed! */
	mov	.after_prop,a0                 /* R_MN10300_32 -> B_cached + .after_prop */
	mov	a0,(sp)                        /* return PC at (sp) */
	movm	[d2,d3],(sp)                   /* sp -= 8 */
	add	-4,sp                          /* total frame = 12 below return PC */
	mov	PROP_PIC_MODE,d0
	clr	d1
	mov	0,a0
	mov	PROP_GET,a1
	jmp	(a1)
.after_prop:
	mov	d0,d2                          /* d2 = PictureMode */

	/* 1b. The same by a plain call, as the features are written */
	mov	PROP_PIC_MODE,d0
	clr	d1
	mov	0,a0
	call	PROP_GET,[d2,d3],12            /* R_MN10300_PCREL32 -> stock */
	mov	result_box,a0
	add	0x40000000,a0
	mov	d0,(16,a0)                     /* +16 PictureMode again */

	/* 2. Read through a relocated absolute pointer (ptr_to_tag -> tag_str) */
	mov	ptr_to_tag,a0                  /* R_MN10300_32 -> B_cached + ptr_to_tag */
	mov	(a0),a1                        /* relocated word -> B_cached + tag_str  */
	mov	(a1),d1                        /* d1 = "FEXT"                           */

	/* 3. Write results into B_uncached + result_box (zero image-RAM stores) */
	mov	result_box,a0                  /* R_MN10300_32 -> B_cached + result_box */
	add	0x40000000,a0                  /* -> B_uncached + result_box            */
	mov	d2,(4,a0)                      /* +4  PictureMode                       */
	mov	d1,(8,a0)                      /* +8  tag word "FEXT"                   */
	mov	a1,d0
	mov	d0,(12,a0)                     /* +12 relocated tag_str address         */
	mov	OK_MAGIC,d0
	mov	d0,(a0)                        /* +0  "E11O" written last               */

	clr	d0
	mov	(4,sp),d2
	add	12,sp
	rets

/* ext_fn1(d0 = index 0..3) -> d0 = lut_table[index] (uses relocated symbol) */
ext_fn1:
	and	3,d0
	add	d0,d0
	add	d0,d0                          /* d0 = index * 4 */
	mov	lut_table,a0                   /* R_MN10300_32 -> B_cached + lut_table */
	add	d0,a0
	mov	(a0),d0
	rets

	.section .rodata
	.balign	4
ptr_to_tag:
	.long	tag_str                        /* R_MN10300_32 inside .rodata!          */
tag_str:
	.ascii	"FEXT"
	.balign	4
lut_table:
	.long	0x11110001
	.long	0x22220002
	.long	0x33330003
	.long	0x44440004

	.data
	.balign	4
	.global	result_box
result_box:
	.long	0, 0, 0, 0, 0

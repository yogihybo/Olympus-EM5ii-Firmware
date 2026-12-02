# SPDX-License-Identifier: Apache-2.0
# COLOR-profile loader plugin for the E-M5 II HLS SD loader (notes/12).
#
# Delivered as PLUGIN.BIN into the loader's persistent buffer B (16 KiB, NOT
# freed on success). init() turns the relocatable image into a resident patch:
# it relocates the PEN-F builder's data refs to B, patches the stub's SAT
# immediate, and installs a jmp at the picture-mode selector hook (0x604df2b6)
# into the resident color_stub. Thereafter, photos in CARRIER_MODE render the
# PEN-F COLOR profile; every other mode replays the stock path untouched.
#
# PIC: the only runtime-variable addresses are plugin-internal (resolved as
# Bc + <elf offset>) and the one hook install. Firmware targets are absolute
# immediates reached via register-indirect jmp (no PC-relative relocation).
# builder/gain/sat are .space, filled by pack_color.py from the owner's PEN-F.
#
# Entry (from loader `calls (a1)`):  d0 = B (uncached),  a0 = api_table (unused).
# CARRIER_MODE is supplied at assemble time via --defsym.

	.text
	.global	init

	.equ	COLOR_TABLE,      0x60620f14
	.equ	SAT_GAIN_HALFWORD,0x606216e4   # COLOR_TABLE + 3024
	.equ	HOOK,             0x604df2b6
	.equ	HOOK_UNCACHED,    0xa04df2b6   # uncached alias (write code here)
	.equ	RESUME_STOCK,     0x604df2bf
	.equ	EXIT_CACHE_TAG,   0x604df2a6
	.equ	EXIT_CLEAR_DIRTY, 0x604df2f5
	.equ	GAINPTR_REF_OFF,  77           # offset in builder of the abs gain-ptr-table ref

# store the 32-bit value in d0 at (\off, a0), LE, byte-wise (handles unaligned);
# clobbers d1, preserves d0 and a0.
	.macro	PUT32 off
	mov	d0,d1
	movbu	d1,(\off,a0)
	lsr	8,d1
	movbu	d1,(\off+1,a0)
	lsr	8,d1
	movbu	d1,(\off+2,a0)
	lsr	8,d1
	movbu	d1,(\off+3,a0)
	.endm

# ---------------------------------------------------------------------------
init:
	# d0 = B (uncached). Keep uncached base in a3 for writes; cached base in a2.
	mov	d0,a3                  # a3 = B (uncached), for writing into B / code
	and	0x1fffffff,d0
	or	0x60000000,d0
	mov	d0,a2                  # a2 = Bc (cached base)

	# (A) stub SAT immediate := Bc + sat   (the stub's `mov imm,a1` operand)
	mov	a2,d0
	add	sat,d0                 # d0 = Bc + sat_off (cached runtime addr of sat)
	mov	a3,a0
	add	stub_sat_imm,a0        # a0 = uncached addr of the imm field in the stub
	PUT32	0

	# (B) builder gain-ptr-table ref := Bc + gain_ptrs
	mov	a2,d0
	add	gain_ptrs,d0
	mov	a3,a0
	add	builder,a0
	PUT32	GAINPTR_REF_OFF

	# (C) relocate the 12 gain pointers: slot[i] += Bc + gain_data
	mov	a2,d0
	add	gain_data,d0
	mov	d0,a1                  # a1 = Bc + gain_data (add-base for each pointer)
	mov	a3,a0
	add	gain_ptrs,a0           # a0 = uncached addr of gain_ptrs[0]
	mov	12,d3
reloc:
	mov	(a0),d0               # d0 = stored relative offset
	mov	a1,d1
	add	d1,d0                 # d0 = (Bc + gain_data) + reloff
	PUT32	0
	add	4,a0
	add	-1,d3
	cmp	0,d3
	bne	reloc

	# (D) install the selector hook: at HOOK_UNCACHED write `dc rel32` + cb*4.
	#     rel32 = (Bc + stub) - HOOK   (PC-relative to the hook instruction).
	mov	a2,d0
	add	stub,d0                # d0 = Bc + stub (cached target)
	mov	HOOK,d1
	sub	d1,d0                 # d0 = rel32
	mov	HOOK_UNCACHED,a0
	mov	0xdc,d1
	movbu	d1,(0,a0)             # opcode: jmp (d32,pc)
	PUT32	1                     # rel32 at HOOK+1
	mov	0xcb,d1
	movbu	d1,(5,a0)             # nop padding to cover the 9 displaced bytes
	movbu	d1,(6,a0)
	movbu	d1,(7,a0)
	movbu	d1,(8,a0)

	clr	d0
	rets

# ---------------------------------------------------------------------------
# Resident selector-hook handler. Entered by the installed jmp from 0x604df2b6
# with firmware context: a2 = processing context, a3 = request (from (4,a2)),
# d2 = request+12, d3 = live (do not touch). d0,d1,a0,a1 are free.
	.balign	2
stub:
	movbu	(8,a3),d1
	asl	24,d1
	movbu	(9,a3),d0
	asl	16,d0
	or	d0,d1
	movhu	(10,a3),d0
	or	d0,d1
	cmp	CARRIER_MODE,d1
	bne	stock

	# COLOR case: same four arguments as the PEN-F builder call site.
	mov	(12,a2),d1
stub_sat_mov:
	mov	0x60000000,a1          # SAT_VALUES — init overwrites this immediate
	movhu	(SAT_GAIN_HALFWORD),d0
	mov	COLOR_TABLE,a0
	call	builder,[d2,d3,a2,a3],96

	mov	(56,a2),d0
	btst	2,d0
	beq	stub_clear_dirty
	mov	EXIT_CACHE_TAG,a0
	jmp	(a0)
stub_clear_dirty:
	mov	EXIT_CLEAR_DIRTY,a0
	jmp	(a0)

stock:
	# The two displaced instructions, then resume at the stock btst's beq.
	mov	(56,a2),d0
	btst	0x64202e,d0
	mov	RESUME_STOCK,a0
	jmp	(a0)

# offset of the 32-bit immediate inside `mov imm,a1` (encoding: fc dd <imm32>).
	.equ	stub_sat_imm, stub_sat_mov + 2

# ---------------------------------------------------------------------------
# Payload data, filled by pack_color.py from the owner's PEN-F 3.1 file.
	.balign	4
	.global	builder, gain_ptrs, gain_data, sat
builder:	.space	504          # PEN-F [0x604f7272,0x604f746a)
gain_ptrs:	.space	48           # 12 pointers; pack stores relative offsets, init relocates
gain_data:	.space	40           # PEN-F gain records
	.balign	4
sat:		.space	16           # 12 signed saturation bytes, padded

# SPDX-License-Identifier: Apache-2.0
# Multi-profile COLOR loader plugin for the E-M5 II HLS SD loader (notes/12,15).
#
# v1 (option A): several named COLOR profiles selected by picture mode, with the
# profile data (carrier mode, saturation, menu name) carried in an SD-editable
# PROFILE PACK appended to PLUGIN.BIN. Editing profiles = re-running the packer;
# the plugin code is NOT reassembled ("no host build" of the firmware).
#
# Delivered as PLUGIN.BIN into the loader's persistent buffer B (16 KiB, NOT
# freed on success). init() turns the relocatable image into a resident patch:
#   - relocates the PEN-F builder's data refs into B,
#   - patches the two stubs' pack-base immediates to Bc + pack,
#   - installs a jmp at the picture-mode selector hook (0x604df2b6) -> color_stub,
#   - installs a jmp at the UI string getter (0x60c012cb) -> relabel_stub.
# Thereafter, a shot taken in a carrier picture mode renders that profile's COLOR
# look; every other mode replays the stock path untouched; and the picture-mode
# menu shows each carrier's profile name instead of the stock label.
#
# PIC: the only runtime-variable addresses are plugin-internal (Bc + <elf off>)
# and the two hook installs. Firmware targets are absolute immediates reached by
# register-indirect jmp (no PC-relative relocation). builder/gain are .space,
# filled by pack_color.py from the owner's PEN-F; the pack is appended by it too.
#
# Entry (from loader `calls (a1)`):  d0 = B (uncached),  a0 = api_table (unused).

	.text
	.global	init

	.equ	COLOR_TABLE,          0x60620f14
	.equ	SAT_GAIN_HALFWORD,    0x606216e4   # COLOR_TABLE + 3024
	.equ	HOOK,                 0x604df2b6   # picture-mode selector (color)
	.equ	HOOK_UNCACHED,        0xa04df2b6
	.equ	RESUME_STOCK,         0x604df2bf
	.equ	EXIT_CACHE_TAG,       0x604df2a6
	.equ	EXIT_CLEAR_DIRTY,     0x604df2f5
	.equ	RELABEL_HOOK,         0x60c012cb   # UI string getter (relabel)
	.equ	RELABEL_HOOK_UNCACHED,0xa0c012cb
	.equ	GAINPTR_REF_OFF,      77           # abs gain-ptr-table ref offset in builder

	# profile pack record layout (see notes/15, profile_pack.py):
	.equ	REC_SIZE,   64
	.equ	REC_CARRIER,0            # u32 carrier picture-mode value
	.equ	REC_LABEL,  4            # u16 label string id
	.equ	REC_FLAGS,  6            # u16 flags
	.equ	REC_SAT,    8            # 16 bytes: 12 signed sat + pad (builder a1)
	.equ	REC_NAME,   24           # 40 bytes UTF-16LE, NUL-terminated
	.equ	PACK_NPROF, 6            # u16 profile count, at pack+6
	.equ	PACK_REC0,  8            # first record at pack+8
	.equ	GETTER_MAXID, 379        # getter bound: id>=379 -> 0
	.equ	GETTER_TBLOFF,792        # getter: a0 = *(table + 792 + 4*id)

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

# install a `jmp (d32,pc)` + 4*0xcb at the uncached hook address held in a0,
# jumping to the cached target in d0. rel32 = target - \hookvma. clobbers d0,d1.
	.macro	INSTALL_JMP hookvma
	mov	\hookvma,d1
	sub	d1,d0                 # d0 = rel32 = target - hook
	mov	0xdc,d1
	movbu	d1,(0,a0)             # opcode: jmp (d32,pc)
	PUT32	1                     # rel32 at hook+1
	mov	0xcb,d1
	movbu	d1,(5,a0)             # nop padding over the displaced bytes
	movbu	d1,(6,a0)
	movbu	d1,(7,a0)
	movbu	d1,(8,a0)
	.endm

# ---------------------------------------------------------------------------
init:
	# d0 = B (uncached). Keep uncached base in a3 for writes; cached base in a2.
	mov	d0,a3                  # a3 = B (uncached)
	and	0x1fffffff,d0
	or	0x60000000,d0
	mov	d0,a2                  # a2 = Bc (cached base)

	# (A) patch both pack-base immediates := Bc + pack
	mov	a2,d0
	add	pack,d0                # d0 = Bc + pack (cached runtime pack base)
	mov	a3,a0
	add	color_packbase_imm,a0
	PUT32	0
	mov	a2,d0
	add	pack,d0
	mov	a3,a0
	add	relabel_packbase_imm,a0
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
	mov	d0,a1                  # a1 = Bc + gain_data
	mov	a3,a0
	add	gain_ptrs,a0           # a0 = uncached &gain_ptrs[0]
	mov	12,d3
reloc:
	mov	(a0),d0
	mov	a1,d1
	add	d1,d0
	PUT32	0
	add	4,a0
	add	-1,d3
	cmp	0,d3
	bne	reloc

	# (D) install the picture-mode selector hook: HOOK_UNCACHED -> Bc + color_stub
	#     (skipped when assembled --defsym NO_COLOR_HOOK=1, for a relabel-only test
	#     build -- notes/16 Stage 4 installs one hook at a time)
	.ifndef NO_COLOR_HOOK
	mov	a2,d0
	add	color_stub,d0
	mov	HOOK_UNCACHED,a0
	INSTALL_JMP HOOK
	.endif

	# (E) install the UI string-getter hook: RELABEL_HOOK_UNCACHED -> Bc + relabel_stub
	#     (skipped when assembled --defsym NO_RELABEL_HOOK=1, for a color-only build)
	.ifndef NO_RELABEL_HOOK
	mov	a2,d0
	add	relabel_stub,d0
	mov	RELABEL_HOOK_UNCACHED,a0
	INSTALL_JMP RELABEL_HOOK
	.endif

	clr	d0
	rets

# ---------------------------------------------------------------------------
# Resident selector-hook handler. Entered by the installed jmp from 0x604df2b6
# with firmware context: a2 = processing context, a3 = request, d2 = request+12,
# d3 = live. d0,d1,a0,a1 are free. Walks the profile pack for a carrier matching
# the picture mode; on a hit, calls the PEN-F builder with that profile's sat.
	.balign	2
color_stub:
	# extract the picture-mode value -> d1
	movbu	(8,a3),d1
	asl	24,d1
	movbu	(9,a3),d0
	asl	16,d0
	or	d0,d1
	movhu	(10,a3),d0
	or	d0,d1

	# walk the pack: a1 = &rec[0], a0 = &rec[n] (end)
color_packbase_mov:
	mov	0x60000000,a1          # Bc + pack   (init overwrites this immediate)
	movhu	(PACK_NPROF,a1),d0     # d0 = n_prof
	asl	6,d0                   # d0 = n_prof * REC_SIZE
	add	PACK_REC0,a1           # a1 = &rec[0]
	mov	a1,a0
	add	d0,a0                  # a0 = &rec[n] (end)
color_walk:
	cmp	a0,a1                  # if a1 >= end -> stock
	bcc	color_stock
	mov	(a1),d0               # d0 = rec.carrier
	cmp	d1,d0
	beq	color_match
	add	REC_SIZE,a1
	bra	color_walk

color_match:
	# COLOR case: same four arguments as the PEN-F builder call site,
	# but a1 = this profile's sat block (rec + REC_SAT).
	add	REC_SAT,a1             # a1 = &rec.sat  (builder a1)
	mov	(12,a2),d1
	movhu	(SAT_GAIN_HALFWORD),d0
	mov	COLOR_TABLE,a0
	call	builder,[d2,d3,a2,a3],96

	mov	(56,a2),d0
	btst	2,d0
	beq	color_clear_dirty
	mov	EXIT_CACHE_TAG,a0
	jmp	(a0)
color_clear_dirty:
	mov	EXIT_CLEAR_DIRTY,a0
	jmp	(a0)

color_stock:
	# the two displaced instructions, then resume at the stock btst's beq.
	mov	(56,a2),d0
	btst	0x64202e,d0
	mov	RESUME_STOCK,a0
	jmp	(a0)

# offset of the 32-bit immediate inside `mov imm,a1` (encoding: fc dd <imm32>).
	.equ	color_packbase_imm, color_packbase_mov + 2

# ---------------------------------------------------------------------------
# Resident UI string-getter (replaces 0x60c012cb). Faithfully reimplements the
# leaf getter, overriding only the carrier label ids with this plugin's profile
# names. In: a0 = string_table, d0 = id. Out: a0 = UTF-16LE wchar* (0 if id>=379).
# Clobbers only d0,d1,a0,a1 (the getter's contract). Uses the stack transiently.
	.balign	2
relabel_stub:
	exthu	d0                     # d0 = id & 0xffff (match key; getter did this)
	add	-4,sp
	mov	a0,(sp)                # spill string_table (free a0 for the walk)

relabel_packbase_mov:
	mov	0x60000000,a1          # Bc + pack   (init overwrites this immediate)
	movhu	(PACK_NPROF,a1),d1     # d1 = n_prof
	asl	6,d1                   # d1 = n_prof * REC_SIZE
	add	PACK_REC0,a1           # a1 = &rec[0]
	mov	a1,a0
	add	d1,a0                  # a0 = &rec[n] (end)
relabel_walk:
	cmp	a0,a1                  # if a1 >= end -> fall back to the stock getter
	bcc	relabel_fallback
	movhu	(REC_LABEL,a1),d1     # d1 = rec.label_id
	cmp	d0,d1
	beq	relabel_hit
	add	REC_SIZE,a1
	bra	relabel_walk

relabel_hit:
	mov	a1,a0
	add	REC_NAME,a0            # a0 = &rec.name (custom UTF-16LE name)
	add	4,sp                  # discard the spill
	retf	[],0

relabel_fallback:
	mov	(sp),a0                # restore string_table
	add	4,sp
	cmp	GETTER_MAXID,d0        # id >= 379 -> 0
	bcc	relabel_zero
	mov	d0,d1
	asl2	d1                    # d1 = id * 4
	add	GETTER_TBLOFF,a0       # a0 = table + 792
	mov	(d1,a0),a0            # a0 = *(table + 792 + 4*id)
	retf	[],0
relabel_zero:
	mov	0,a0
	retf	[],0

	.equ	relabel_packbase_imm, relabel_packbase_mov + 2

# ---------------------------------------------------------------------------
# Payload data, filled by pack_color.py from the owner's PEN-F 3.1 file. The
# profile pack is appended by the packer immediately after `pack` (which it also
# places the Bc+offset of into the two stub immediates above).
	.balign	4
	.global	builder, gain_ptrs, gain_data, pack
builder:	.space	504          # PEN-F [0x604f7272,0x604f746a)
gain_ptrs:	.space	48           # 12 pointers; pack stores relative offsets, init relocates
gain_data:	.space	40           # PEN-F gain records
	.balign	4
pack:                            # profile pack appended here by pack_color.py

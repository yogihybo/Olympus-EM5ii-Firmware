/* SPDX-License-Identifier: Apache-2.0
 * probe_guievt.s — RAM-only probe, never flashed (notes/25 I): log every GUI event.
 *
 * The GUI main loop calls its event filter at 0x60bb43dc: `call 0x60cec1d1,[d2,a2,a3],168` with
 * a0 = a3 = the event record (first word = event code). That call becomes `jmp evprobe`. Once
 * LOOKS.BIN is loaded (pack_ptr != 0) the probe records the code into P (our own heap buffer), then
 * replays the call and returns to 0x60bb43e3. Uses only d0, d1, a0, a1 (scratch at that call) plus
 * d2 saved on the stack; a0 is reloaded from a3 before the call, exactly as the caller set it.
 *
 * P + 7360 ... P + 8015 (free; P + 8176 is the pool-switch marker):
 *   +0  'EVP1'    +4 events seen    +8 ring index    +12 events with a full table (not counted)
 *   +16 ring of the last 64 event codes (u32)
 *   +272 table of up to 48 {u32 code, u32 count}, first come first served
 */
	.equ	EVP_OFF,     7360
	.equ	EVP_MAGIC,   0x31505645      /* "EVP1" */
	.equ	RING_N,      64
	.equ	TAB_OFF,     272
	.equ	TAB_N,       48

	.global	evprobe
	.text
	.balign	2
evprobe:
	mov	(BSS_PACK_PTR),a1
	cmp	0,a1
	beq	.Lcall
	add	-8,sp
	mov	d2,(4,sp)
	add	EVP_OFF,a1
	mov	EVP_MAGIC,d0
	mov	d0,(0,a1)
	mov	(4,a1),d0                    /* events seen */
	add	1,d0
	mov	d0,(4,a1)
	mov	(a3),d2                      /* d2 = event code */
	mov	(8,a1),d1                    /* ring index */
	mov	d1,d0
	asl2	d0
	mov	a1,a0
	add	d0,a0
	mov	d2,(16,a0)
	add	1,d1
	and	RING_N-1,d1
	mov	d1,(8,a1)
	mov	a1,a0                        /* table: find the code or the first empty entry */
	add	TAB_OFF,a0
	mov	TAB_N,d1
1:	mov	(0,a0),d0
	cmp	d2,d0
	beq	2f
	cmp	0,d0
	beq	3f
	add	8,a0
	add	-1,d1
	bne	1b
	mov	(12,a1),d0                   /* table full */
	add	1,d0
	mov	d0,(12,a1)
	bra	4f
3:	mov	d2,(0,a0)                    /* new code */
2:	mov	(4,a0),d0
	add	1,d0
	mov	d0,(4,a0)
4:	mov	(4,sp),d2
	add	8,sp
.Lcall:
	mov	a3,a0
	call	EVENT_FILTER,[d2,a2,a3],168
	jmp	EVF_RESUME

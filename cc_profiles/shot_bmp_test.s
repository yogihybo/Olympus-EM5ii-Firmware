/* SPDX-License-Identifier: Apache-2.0
 * Emulator-only entry for shot_bmp (verify_shot_bmp.mjs): call it as the firmware will, then stop. */
	.global	_start
	.text
_start:
	call	shot_bmp,[d2,d3,a2,a3],0x40
shot_done:
	bra	shot_done
	.global	shot_done

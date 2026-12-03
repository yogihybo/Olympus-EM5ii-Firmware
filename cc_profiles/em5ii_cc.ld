/* em5ii_cc.ld — linker script for E-M5 II (0x1180, fw 4.1) Caduceus-compatible
 * LOOKS.BIN (v3 & v4) Color Creator port.
 *
 * Places the entire static blob (including the PEN-F 12-sector builder,
 * statically-relocated gain tables, Caduceus v0.36.1 H/L LUTs, LOOKS.BIN v3/v4
 * loader, WB shift/bypass, and v4 3x3 colour matrix engine) inside section 1's
 * loaded free tail (0x603f8128..0x603f8800, 1,752 B free). Section 1 (n=2) is
 * confirmed to load strictly before sections 2, 3, and 4.
 *
 * Firmware entry points are linker symbols (not assembler .equ) so `call`/`jmp`
 * emit PC-relative relocations resolved by ld.
 */

WAIT_EVENT        = 0x602d4211;  /* appevent::Wait_Event      [d2,d3,a2,a3],0x54 */
SCHEAP_PHYALLOC   = 0x60023452;  /* d0=size -> a0=uncached B  [],4               */
SCHEAP_PHYFREE    = 0x60023491;  /* a0=uncached B             [],4               */
FILEIF_FOPEN      = 0x6058c531;  /* a0=path,a1=mode -> a0=fp  [],4               */
FILEIF_FREAD      = 0x6058c6c3;  /* a0=buf,d0=sz,d1=n,a1=fp   [d2,d3,a2,a3],0x18 */
FILEIF_FSIZE      = 0x6058ce3b;  /* a0=path,a1=&hi,d0=&lo     [d2,d3,a2,a3],0x2c */
FILEIF_FCLOSE     = 0x6058c53a;  /* a0=fp                     [d2,a2,a3],0x10    */
HLS_RESUME        = 0x606cd4af;  /* mov d0,(a2); clr d0; ret [a2],8              */

CC_CHROMA_STOCK   = 0x604da5b7;  /* stock Color Creator chroma curve handler     */
CC_CHROMA_NEUTRAL = 0x604da5ae;  /* neutral/identity chroma curve (0x605fd9d9)   */

WB_SHIFT_RESUME   = 0x604e3a63;  /* cmp 0,d0 in sub_604e3a24 A-B/G-M block       */
WB_STOCK          = 0x604e3bdd;  /* stock Color Creator 30-step WB tint path     */
WB_SKIP           = 0x604e3f7b;  /* clean camera WB exit inside sub_604e3a24     */

MONO_SELECTOR     = 0x604dc4f0;  /* 3x3 colour matrix stage   [d2,d3,a2,a3],84   */
MTX_PACK          = 0x604dc445;  /* 3x3 matrix stock packer   [d2,a2,a3],12      */
MTX_RESUME        = 0x604e0309;  /* mov d3,a0 after call 0x604dc4f0              */

GAMMA_SELECT      = 0x604ddad9;  /* gamma curve selector      [d2,d3,a2,a3],28   */
GAMMA_RESUME      = 0x604de064;  /* movbu d0,(61,sp) after call 0x604ddad9       */
GAMMA_ROWPICK     = 0x604dda8a;  /* gamma row selector        [d2,d3],8          */
GAMMA_VARIANT     = 0x604e38c9;  /* gamma variant bit         [],0               */

TONE_BUILDER      = 0x604df9f9;  /* luminance tone builder    [d2,d3,a2,a3],28   */
TONE_RESUME       = 0x604e0372;  /* mov d3,a0 after call 0x604df9f9              */
TONE_SPLINE_GEN   = 0x604a6018;  /* 5x s16 -> 8 knot deltas   [],16              */
TONE_SPLINE_APPLY = 0x604a62d9;  /* bend 256x u16 LUT         [d2,d3,a2,a3],16   */

COLOR_TABLE       = 0x60620f14;  /* 3,028-byte PEN-F-identical COLOR table       */
SAT_GAIN_HALFWORD = 0x60621ae4;  /* COLOR_TABLE + 3024 (0xbd0) == 0x0fff         */
RESUME_STOCK      = 0x604df2bf;  /* beq 0x604df2f5 after displaced btst          */
EXIT_CACHE_TAG    = 0x604df2a6;  /* add 52,a2; tag check; ret                    */
EXIT_CLEAR_DIRTY  = 0x604df2f5;  /* add 100,a2; clear bit; ret                   */

/* Verified unused uncached .bss slots inside boot-cleared span
 * 0xa1b83a40..0xa1c55b18 (zero refs in the 21 MB main image):
 *   0xa1c18afb : u8  latch    (0 at boot -> 1 on first half-press)
 *   0xa1c18afc : u32 pack_ptr (0 at boot -> uncached LOOKS.BIN ptr)            */
BSS_LATCH         = 0xa1c18afb;
BSS_PACK_PTR      = 0xa1c18afc;

BLOB_BASE         = 0x603f8128;  /* sec1 free tail: 0x603f8128..0x603f8800 (1752 B) */
PENF_BASE         = 0x601d6c64;  /* sec0 free tail: 0x601d6c64..0x601d7000 ( 924 B) */
TIER1_BASE        = 0x60a5f3b0;  /* sec3 free tail: 0x60a5f3b0..0x60a5f800 (1104 B) */

ENTRY(hls_hook)
SECTIONS
{
  . = BLOB_BASE;
  .text : { *(.text) *(.text.*) *(.rodata) *(.rodata.*) *(.data) *(.data.*) }
  . = PENF_BASE;
  .penf : { *(.penf) }
  . = TIER1_BASE;
  .tier1 : { *(.tier1) }
  /DISCARD/ : { *(.comment) *(.note*) *(.MMN10300*) }
}

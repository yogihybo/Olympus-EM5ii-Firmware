/* em5ii_cc.ld — linker script for E-M5 II (0x1180, fw 4.1) Color Creator
 * static-hook + data-only PROFILES.BIN implementation.
 *
 * Places the entire static blob (~1.1 KB, including the PEN-F builder and
 * statically-relocated gain tables) inside section 1's loaded free tail
 * (0x603f8128..0x603f8800, 1,752 B free). Section 1 (n=2) is confirmed to load
 * strictly before section 2 (selector/chroma), section 3 (HLS_EVENT), and
 * section 4 (UI).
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

CC_CHROMA_STOCK   = 0x604da5b7;  /* stock Color Creator global-tint handler      */
CC_CHROMA_NEUTRAL = 0x604da5ae;  /* neutral/identity chroma curve (0x605fd9d9)   */

COLOR_TABLE       = 0x60620f14;  /* 3,028-byte PEN-F-identical COLOR table       */
SAT_GAIN_HALFWORD = 0x60621ae4;  /* COLOR_TABLE + 3024 (0xbd0) == 0x0fff         */
RESUME_STOCK      = 0x604df2bf;  /* beq 0x604df2f5 after displaced btst          */
EXIT_CACHE_TAG    = 0x604df2a6;  /* add 52,a2; tag check; ret                    */
EXIT_CLEAR_DIRTY  = 0x604df2f5;  /* add 100,a2; clear bit; ret                   */

/* Verified unused uncached .bss slots inside boot-cleared span
 * 0xa1b83a40..0xa1c55b18 (zero refs in the 21 MB main image):
 *   0xa1c18afb : u8  latch    (0 at boot -> 1 on first half-press)
 *   0xa1c18afc : u32 pack_ptr (0 at boot -> uncached PROFILES.BIN ptr)         */
BSS_LATCH         = 0xa1c18afb;
BSS_PACK_PTR      = 0xa1c18afc;

BLOB_BASE         = 0x603f8128;

ENTRY(hls_hook)
SECTIONS
{
  . = BLOB_BASE;
  .text : { *(.text) *(.text.*) *(.rodata) *(.rodata.*) *(.data) *(.data.*) }
  /DISCARD/ : { *(.comment) *(.note*) *(.MMN10300*) }
}

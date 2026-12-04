/* patch_loader.ld — E-M5 II 4.1 SD PATCH.BIN loader (notes/22).
 *
 * Both pieces are linked at their UNCACHED (0xa0..) VMA: the loader executes
 * only through the uncached alias, so it never leaves CPU1 I-cache lines over
 * code that PATCH.BIN replaces. Physical placement = VMA - 0x40000000.
 */

WAIT_EVENT        = 0x602d4211;  /* appevent::Wait_Event      [d2,d3,a2,a3],0x54 */
SCHEAP_PHYALLOC   = 0x60023452;  /* d0=size -> a0=uncached B  [],4               */
SCHEAP_PHYFREE    = 0x60023491;  /* a0=uncached B             [],4               */
FILEIF_FOPEN      = 0x6058c531;  /* a0=path,a1=mode -> a0=fp  [],4               */
FILEIF_FREAD      = 0x6058c6c3;  /* a0=buf,d0=sz,d1=n,a1=fp   [d2,d3,a2,a3],0x18 */
FILEIF_FSIZE      = 0x6058ce3b;  /* a0=path,a1=&hi,d0=&lo     [d2,d3,a2,a3],0x2c */
FILEIF_FCLOSE     = 0x6058c53a;  /* a0=fp                     [d2,a2,a3],0x10    */
HLS_RESUME        = 0x606cd4af;  /* mov d0,(a2); clr d0; ret [a2],8              */
HLS_CHAIN         = 0x603f812f;  /* Caduceus hls_hook + 7 (after Wait_Event)     */

PL_MAIN_BASE      = 0xa03f8128;  /* sec1 free tail (uncached), 1752 B            */
PL_APPLY_BASE     = 0xa068f790;  /* sec2 free tail (uncached),  112 B            */

ENTRY(pl_hook)
SECTIONS
{
  . = PL_MAIN_BASE;
  .pl_main : { *(.pl_main) }
  ASSERT(. <= 0xa03f8800, "pl_main overflows sec1 tail")
  . = PL_APPLY_BASE;
  .pl_apply : { *(.pl_apply) }
  ASSERT(. <= 0xa068f800, "pl_apply overflows sec2 tail")
  /DISCARD/ : { *(.text) *(.data) *(.bss) *(.comment) *(.note*) *(.MMN10300*) }
}

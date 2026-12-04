/* patch_loader.ld — E-M5 II 4.1 SD PATCH.BIN loader v2 (notes/22).
 *
 * The whole loader lives in the unused sec1->sec2 gap (0x603f8800..0x60411000,
 * all 0xFF in the image, no firmware references, RAM-resident via the boot
 * DMA) and runs from the normal CACHED alias. PATCH.BIN may never write here.
 */

WAIT_EVENT        = 0x602d4211;  /* appevent::Wait_Event      [d2,d3,a2,a3],0x54 */
SCHEAP_PHYALLOC   = 0x60023452;  /* d0=size -> a0=uncached B  [],4               */
SCHEAP_PHYFREE    = 0x60023491;  /* a0=uncached B             [],4               */
FILEIF_FOPEN      = 0x6058c531;  /* a0=path,a1=mode -> a0=fp  [],4               */
FILEIF_FREAD      = 0x6058c6c3;  /* a0=buf,d0=sz,d1=n,a1=fp   [d2,d3,a2,a3],0x18 */
FILEIF_FSIZE      = 0x6058ce3b;  /* a0=path,a1=&hi,d0=&lo     [d2,d3,a2,a3],0x2c */
FILEIF_FCLOSE     = 0x6058c53a;  /* a0=fp                     [d2,a2,a3],0x10    */
HLS_RESUME        = 0x606cd4af;  /* mov d0,(a2); clr d0; ret [a2],8              */
HLS_CHAIN         = 0x603f812f;  /* Caduceus-port hls_hook + 7 (after Wait_Event) */

PL_BASE           = 0x60404000;  /* sec1->sec2 gap, 1 KiB window                 */

ENTRY(pl_hook)
SECTIONS
{
  . = PL_BASE;
  .pl_main : { *(.pl_main) }
  ASSERT(. <= 0x60404400, "loader overflows its 1 KiB window")
  /DISCARD/ : { *(.text) *(.data) *(.bss) *(.comment) *(.note*) *(.MMN10300*) }
}

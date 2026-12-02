/* em5ii.ld — link script for the E-M5 II HLS SD-loader stub.
 *
 * Defines the firmware's fixed entry points as (undefined-in-.o) symbols so
 * that `call`/`jmp` to them relocate PC-relatively, and places the blob at the
 * sec1 tail (0x603f8128, 1752 B free — notes/02).  To relocate the blob,
 * change BLOB_BASE and re-run the patcher (patch.py reads blob_end for size).
 */

WAIT_EVENT    = 0x602d4211;
SCHEAP_ALLOC  = 0x600233b6;
SCHEAP_FREE   = 0x600233f5;
FILEIF_FOPEN  = 0x6058c531;
FILEIF_FWRITE = 0x6058c5b7;
FILEIF_FREAD  = 0x6058c6c3;
DBG_TRACE     = 0x60023dfe;
FILEIF_FSIZE  = 0x6058ce3b;
FILEIF_FCLOSE = 0x6058c53a;
RESUME        = 0x606cd4af;

BLOB_BASE = 0x603f8128;

ENTRY(stub)
SECTIONS
{
  . = BLOB_BASE;
  .text : { *(.text) *(.text.*) *(.rodata) *(.rodata.*) *(.data) *(.data.*) }
  /DISCARD/ : { *(.comment) *(.note*) *(.MMN10300*) }
}

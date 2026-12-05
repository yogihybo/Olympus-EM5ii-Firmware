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

/* Tier 2: EXIF look name, OSD GetString look name, Hardware Film Grain */
PROP_GET          = 0x60076bc6;  /* global prop getter        [d2,d3],12         */
EXIF_RESUME       = 0x60537deb;  /* cmp 0,d0 after call 0x60076bc6(24305,0,0)    */
OSD_STR_RESUME    = 0x60bc57e6;  /* extbu d0 inside 0x60bc57e0 GetString         */
OSD_LANG_ADDR     = 0x615e9b08;  /* u8 current UI language index                 */
GR_ALLOC_HIT      = 0x604ae74e;  /* Grainy Film tile filter + 0x604c0b2a alloc   */
GR_ALLOC_NEXT     = 0x604ae73b;  /* cmp 0x01020068,d0 in tile alloc              */
GR_WL_HIT         = 0x604ad651;  /* Grainy Film worklist builder                 */
GR_WL_HASH        = 0x604ad610;  /* cmp 0x0102007b,d1 in worklist builder        */
GR_WL_DEFAULT     = 0x604ad9a5;  /* default worklist exit                        */
GR_SEL_STOCK      = 0x604e3611;  /* Grainy Film branch in combiner selector      */
GR_SEL_NEXT       = 0x604e35db;  /* cmp 0x01020068,d0 in combiner selector       */
GR_SEL_ZERO       = 0x604e3776;  /* clr d0; ret [a2],8 in combiner selector      */
GR_COMB_INIT      = 0x604d20e2;  /* signed YCbCr combiner bank init [d2,d3],8    */
GR_COMB_TAIL      = 0x604d2b2d;  /* clr d0; mov d0,(116,a2); bra 0x604d2b62      */
GR_COMB_RANGE     = 0x604d240e;  /* cmp 156,d0 in combiner dispatcher            */
GR_COMB_DEFAULT   = 0x604d2b33;  /* default pass-through combiner                */
JOB_INIT_ART_ENTER = 0x604aa000; /* stock Art Filter job-init entry              */
JOB_INIT_DONE     = 0x604aa116;  /* thumbnail flag guard in job ctor             */
JOB_INIT_SKIP     = 0x604aa186;  /* stock non-Art post-init path in job ctor     */
REQ_MODE_RESUME   = 0x604ab140;  /* movhu (2,a3),d0 in REQ header builder        */
GR_WL2_HIT        = 0x604ada02;  /* Block 2 composable Grainy Film worklist      */
GR_WL2_HASH       = 0x604ad9c2;  /* Block 2 art hash check                       */
GR_WL2_DEFAULT    = 0x604addd3;  /* Block 2 normal develop -> Soft Focus         */
NR_GET_RESUME     = 0x6023fb37;  /* mov d2,a0; movbu d0,(18518,a0)               */
POOL_MODE_ART     = 0x60520b6c;  /* mov 1,d0 -> 0x6053240b(1) 196 MB Art pool    */
POOL_MODE_NEXT    = 0x60520b3c;  /* movbu (4,sp),d3 after cmp 67,a3 in 0x6052090d */
SDRAM_POOL_MODE   = 0xa1c2baec;  /* u16 live SDRAM pool mode (0=off, 1=196MB, 2=74MB) */
API_REC_NOTIFY_MODE = 0x602e7599; /* api_rec_Notify_Rec_Mode_Change: print, then pool wrapper 0x6052060d [],4 */
TEXT_SETTER       = 0x60bf4071; /* widget text setter: a0 widget, a1 wide string; heap-copies; [d2,d3,a2,a3],24 */

API_PLAY_EXIF_ASCII = 0x602dea00; /* api_play_Get_ExifTag_ASCII: d0 IFD, d1 tag, a0 buf|0, a1 max -> a0 text|0; [d2,d3,a2,a3],52 */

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
BSS_PACK_PTR_HI   = 0xa1c18aff;  /* top byte of pack_ptr: 0 at boot, 0xa1.. once LOOKS.BIN is loaded */
/* Entry stubs in reclaimed debug-shell help strings (notes/23), kept prefix + NUL first:
 *   load 3: "avm debug print tools ..." 0x605f62eb..0x605f66d2 (NUL) -> "avm\n" NUL, stubs @ 0x605f62f0
 *   load 2: "api dbghist size <val> ..." 0x603b9e7c..0x603b9eef (NUL) -> "api\n" NUL, stub @ 0x603b9e84 */
STUB3_BASE        = 0x605f62f0;
STUB2_BASE        = 0x603b9e84;
AP_BASE           = 0x605f63d0;  /* .ap after .stub3 in the same reclaimed avm help string (notes/24) */
FV_BASE           = 0x605f6660;  /* .fwv (Firmware screen Body value suffix) near the end of the same string */
PBN_BASE          = 0x605f6440;  /* .pbn (playback look name, notes/26) between .ap and .fwv in the same string */
POOL_BASE         = 0x6068f790;  /* sec2 free tail: 0x6068f790..0x6068f800 (112 B), same section as the pool site */

BLOB_BASE         = 0x603f8128;  /* sec1 free tail: 0x603f8128..0x603f8800 (1752 B) */
PENF_BASE         = 0x601d6c54;  /* sec0 free tail: 0x601d6c54..0x601d7000 ( 940 B) */
TIER1_BASE        = 0x60a5f3b0;  /* sec3 free tail: 0x60a5f3b0..0x60a5f800 (1104 B) */
TIER2_BASE        = 0x60fe2200;  /* sec4 free tail: 0x60fe2200..0x60fe2800 (1536 B) */
TIER2B_BASE       = 0x61123ea0;  /* sec5 free tail: 0x61123ea0..0x61124000 ( 352 B) */
/* Plugin layer (notes/22): unused sec1->sec2 gap 0x603f8800..0x60411000, all
 * 0xFF, RAM-resident via the single boot DMA, no firmware references. One
 * 1 KiB claim with 16-B 0xFF guards on both sides: 0x60404010..0x604043f0.  */
PLUG_BASE         = 0x60404010;

ENTRY(hls_hook)
SECTIONS
{
  . = BLOB_BASE;
  .text : { *(.text) *(.text.*) *(.rodata) *(.rodata.*) *(.data) *(.data.*) }
  . = PENF_BASE;
  .penf : { *(.penf) }
  . = TIER1_BASE;
  .tier1 : { *(.tier1) }
  . = TIER2_BASE;
  .tier2 : { *(.tier2) }
  . = TIER2B_BASE;
  .tier2b : { *(.tier2b) }
  . = STUB3_BASE;
  .stub3 : { *(.stub3) }
  ASSERT(. <= AP_BASE, ".stub3 runs into .ap")
  . = AP_BASE;
  .ap : { *(.ap) }
  ASSERT(. <= PBN_BASE, ".ap runs into .pbn")
  . = PBN_BASE;
  .pbn : { *(.pbn) }
  ASSERT(. <= FV_BASE, ".pbn runs into .fwv")
  . = FV_BASE;
  .fwv : { *(.fwv) }
  ASSERT(. <= 0x605f66c0, ".fwv overflows the reclaimed avm help string")
  . = STUB2_BASE;
  .stub2 : { *(.stub2) }
  ASSERT(. <= 0x603b9ee0, ".stub2 overflows the reclaimed api help string")
  . = POOL_BASE;
  .pool : { *(.pool) }
  ASSERT(. <= 0x6068f800, ".pool overflows the sec2 free tail")
  . = PLUG_BASE;
  .plug : { *(.plug) }
  ASSERT(. <= 0x604043f0, ".plug overflows its gap claim")
  /DISCARD/ : { *(.comment) *(.note*) *(.MMN10300*) }
}

/* plugin.ld — link a PIC loader plugin at 0x40 so each label equals its file
 * offset (runtime address = B + label).  0x40 is the 64-byte ABI-v2 header the
 * packager prepends (notes/35 §4); the first instruction (init) lands at B+64
 * and the header's init field points there.  The plugin must contain NO
 * absolute self-references and no relocations (it is loaded at a
 * runtime-variable heap address).
 */
ENTRY(init)
SECTIONS
{
  . = 0x40;
  .text : { *(.text) *(.text.*) *(.rodata) *(.rodata.*) *(.data) *(.data.*) }
  /DISCARD/ : { *(.comment) *(.note*) *(.MMN10300*) }
}

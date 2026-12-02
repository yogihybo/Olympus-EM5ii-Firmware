/* plugin.ld — link a PIC loader plugin at 0x20 so each label equals its file
 * offset (runtime address = B + label).  0x20 is the 32-byte header the
 * packager prepends; the first instruction (init) lands at B+32 = the loader's
 * call target.  The plugin must contain NO absolute self-references and no
 * relocations (it is loaded at a runtime-variable heap address).
 */
ENTRY(init)
SECTIONS
{
  . = 0x20;
  .text : { *(.text) *(.text.*) *(.rodata) *(.rodata.*) *(.data) *(.data.*) }
  /DISCARD/ : { *(.comment) *(.note*) *(.MMN10300*) }
}

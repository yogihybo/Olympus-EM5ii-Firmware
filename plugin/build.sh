#!/usr/bin/env bash
# Build the "hello v2" test plugin and package it into PLUGIN.BIN
# (ABI v2, notes/35 §4). Run from repo root.
set -euo pipefail
MN=/c/msys64/opt/mn10300/bin
export PATH="/c/msys64/usr/bin:$MN:$PATH"
OUT=plugin/build
mkdir -p "$OUT"

printf '\t.am33_2\n' | cat - plugin/test_plugin.s > "$OUT/plugin_arch.s"
mn10300-elf-as.exe                 "$OUT/plugin_arch.s" -o "$OUT/plugin.o"
mn10300-elf-ld.exe -T plugin/plugin.ld "$OUT/plugin.o"   -o "$OUT/plugin.elf"
mn10300-elf-objcopy.exe -O binary       "$OUT/plugin.elf" "$OUT/plugin.code.bin"

# fail loudly if the linker had to emit any runtime relocation (plugin must be PIC)
if mn10300-elf-readelf.exe -r "$OUT/plugin.elf" 2>/dev/null | grep -qE 'R_MN10300'; then
  echo "ERROR: plugin has relocations — not position-independent:"
  mn10300-elf-readelf.exe -r "$OUT/plugin.elf"
  exit 1
fi

echo "code: $(stat -c %s "$OUT/plugin.code.bin") bytes"

# ABI v2: the code is linked at 0x40 so each label equals its file offset;
# extract init / plug_table / plug_table_end and hand them to pack.py.
sym() { mn10300-elf-readelf.exe -sW "$OUT/plugin.elf" | awk -v s="$1" '$8 == s { print $2; exit }'; }
INIT=$(sym init); PTAB=$(sym plug_table); PTAB_END=$(sym plug_table_end)
[ -n "$INIT" ] && [ -n "$PTAB" ] && [ -n "$PTAB_END" ] || { echo "ERROR: missing plugin symbols"; exit 1; }
INIT=$((16#$INIT)); PTAB=$((16#$PTAB)); PTAB_END=$((16#$PTAB_END))
COUNT=$(( (PTAB_END - PTAB) / 12 ))
python plugin/pack.py --code "$OUT/plugin.code.bin" --out "$OUT/PLUGIN.BIN" \
  --init "$INIT" --count "$COUNT" --table-off "$PTAB"

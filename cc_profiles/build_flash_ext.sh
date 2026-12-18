#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Assemble and link the Flash-to-Heap Extension Loader (flash_ext_loader.s) and
# test payload (flash_ext_test.s), pack E11X relocations + CRC-32, and run the
# real-ISA om-emu verification suite (verify_flash_ext.mjs).
# Writes outputs only to gitignored cc_profiles/build/flash_ext/; never flashes.
set -euo pipefail
cd "$(dirname "$0")/.."

MN=/c/msys64/opt/mn10300/bin
OUT=cc_profiles/build/flash_ext
LOADER_BASE=${EXT_LOADER_BASE:-0x60d94af0}
mkdir -p "$OUT"

echo "== 1/3  assemble + link flash_ext_loader.s -> $OUT/loader.bin (at $LOADER_BASE) =="
"$MN/mn10300-elf-as.exe" cc_profiles/flash_ext_loader.s -o "$OUT/loader.o"
"$MN/mn10300-elf-ld.exe" -Ttext="$LOADER_BASE" -e ext_load \
  --defsym SCHEAP_PHYALLOC=0x60023452 \
  --defsym SCHEAP_PHYFREE=0x60023491 \
  --defsym BML_FLASH_OP=0x60073bd2 \
  "$OUT/loader.o" -o "$OUT/loader.elf"
"$MN/mn10300-elf-objcopy.exe" -O binary "$OUT/loader.elf" "$OUT/loader.bin"
python -I -c "
import json, subprocess
out = subprocess.check_output([r'C:\msys64\opt\mn10300\bin\mn10300-elf-nm.exe', '$OUT/loader.elf'], text=True)
syms = {p[2]: hex(int(p[0], 16)) for l in out.splitlines() if len(p := l.split()) == 3}
open('$OUT/loader_meta.json', 'w').write(json.dumps({'symbols': syms}, indent=2) + '\n')
"

echo "== 2/3  assemble + link + pack flash_ext_test.s -> $OUT/ext_test.bin =="
cat > "$OUT/ext.ld" <<'EOF'
SECTIONS {
  . = 0x0;
  .header : { *(.header) }
  .text   : { *(.text) *(.text.*) }
  .rodata : { *(.rodata) *(.rodata.*) }
  .data   : { *(.data) *(.data.*) }
}
EOF
"$MN/mn10300-elf-as.exe" cc_profiles/flash_ext_test.s -o "$OUT/ext_test.o"
"$MN/mn10300-elf-ld.exe" --emit-relocs -T "$OUT/ext.ld" "$OUT/ext_test.o" -o "$OUT/ext_test.elf"
"$MN/mn10300-elf-objcopy.exe" -O binary "$OUT/ext_test.elf" "$OUT/ext_test.raw.bin"
python -I cc_profiles/pack_flash_ext.py \
  --elf "$OUT/ext_test.elf" \
  --bin "$OUT/ext_test.raw.bin" \
  --out "$OUT/ext_test.bin" \
  --meta "$OUT/ext_meta.json"

echo "== 3/3  verify in real om-emu MN103 CPU core (K_ROM read-only image) =="
node cc_profiles/verify_flash_ext.mjs

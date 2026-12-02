#!/usr/bin/env bash
# Build the COLOR-profile plugin: assemble color_plugin.s (PIC, zero runtime
# relocations), then fill the PEN-F builder/gain/sat and header via pack_color.py.
# The PEN-F parts are read from your own decoded PEN-F 3.1 main (never committed).
# Profiles (carrier/label/sat/name) come from profiles.json and are appended as
# an SD-editable pack. Run from the repo root. Override: PENF, PROFILES.
set -euo pipefail
cd "$(dirname "$0")/.."
MN=/c/msys64/opt/mn10300/bin
export PATH="/c/msys64/usr/bin:$MN:$PATH"
OUT=plugin/build
mkdir -p "$OUT"

PENF=${PENF:-penf_3.1/00_0100_403a0020.decoded.bin}
PROFILES=${PROFILES:-plugin/profiles.json}

printf '\t.am33_2\n' | cat - plugin/color_plugin.s > "$OUT/color_arch.s"
mn10300-elf-as.exe "$OUT/color_arch.s" -o "$OUT/color.o"
mn10300-elf-ld.exe -e init -Ttext=0x20 "$OUT/color.o" -o "$OUT/color.elf"

# PIC guard: the resident patch is relocated at runtime by init, so the image
# itself must carry no load-time relocations.
if mn10300-elf-readelf.exe -r "$OUT/color.elf" 2>/dev/null | grep -qE 'R_MN10300'; then
  echo "ERROR: color plugin has relocations — not position-independent:"
  mn10300-elf-readelf.exe -r "$OUT/color.elf"; exit 1
fi

mn10300-elf-objcopy.exe -O binary "$OUT/color.elf" "$OUT/color.code.bin"
echo "code: $(stat -c %s "$OUT/color.code.bin") bytes"
python plugin/pack_color.py --code "$OUT/color.code.bin" --elf "$OUT/color.elf" \
  --penf "$PENF" --profiles "$PROFILES" --out "$OUT/COLOR_PLUGIN.BIN" --name COLOR

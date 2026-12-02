#!/usr/bin/env bash
# Build the E-M5 II HLS SD-loader stub and splice it into a patched decoded block.
# Requires the native mn10300-elf binutils (notes/07). Run from the repo root.
set -euo pipefail

MN=/c/msys64/opt/mn10300/bin
export PATH="/c/msys64/usr/bin:$MN:$PATH"

IMG=${IMG:-em5ii_4.1/00_0100_40300020.decoded.bin}
OUT=stub/build
mkdir -p "$OUT"

# AM33-2 mode via directive (this as build exposes no -mam33-2 flag)
printf '\t.am33_2\n' | cat - stub/hls_loader.s > "$OUT/hls_arch.s"

mn10300-elf-as.exe              "$OUT/hls_arch.s"  -o "$OUT/hls_loader.o"
mn10300-elf-ld.exe  -T stub/em5ii.ld "$OUT/hls_loader.o" -o "$OUT/hls_loader.elf"
mn10300-elf-objcopy.exe -O binary    "$OUT/hls_loader.elf" "$OUT/hls_loader.bin"

echo "blob: $(stat -c %s "$OUT/hls_loader.bin") bytes"
python stub/patch.py --image "$IMG" --blob "$OUT/hls_loader.bin" \
    --out "$OUT/$(basename "${IMG%.bin}").patched.bin"

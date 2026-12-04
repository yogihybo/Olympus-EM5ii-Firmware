#!/usr/bin/env bash
# Track E (notes/22): build the SD PATCH.BIN loader, the PATCH.BIN delta and the
# 3 RAM-test slices, then verify in om-emu. Run cc_profiles/build.sh first (it
# produces the Caduceus image this delta targets). Writes NO flashable update.
set -euo pipefail
cd "$(dirname "$0")/.."

MN=/c/msys64/opt/mn10300/bin
OUT=cc_profiles/build

echo "== 1/3  assemble + link patch_loader.s =="
printf '\t.am33_2\n' | cat - cc_profiles/patch_loader.s > "$OUT/patch_loader_arch.s"
"$MN/mn10300-elf-as.exe" "$OUT/patch_loader_arch.s" -o "$OUT/patch_loader.o"
"$MN/mn10300-elf-ld.exe" -T cc_profiles/patch_loader.ld "$OUT/patch_loader.o" -o "$OUT/patch_loader.elf"
"$MN/mn10300-elf-objcopy.exe" -O binary -j .pl_main  "$OUT/patch_loader.elf" "$OUT/pl_main.bin"
"$MN/mn10300-elf-objcopy.exe" -O binary -j .pl_apply "$OUT/patch_loader.elf" "$OUT/pl_apply.bin"

echo "== 2/3  build PATCH.BIN + loader image + RAM slices (Python self-check) =="
LATCH=$("$MN/mn10300-elf-nm.exe" "$OUT/patch_loader.elf" | awk '$3 == "pl_latch" {print $1}')
python -I cc_profiles/make_patch_bin.py --latch "$LATCH"

echo "== 3/3  verify loader in real om-emu MN103 core =="
node cc_profiles/verify_patch_loader.mjs

#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Assemble shot_bmp.s with its emulator entry (shot_bmp_test.s) at a test address. Writes
# cc_profiles/build/shot/{shot.elf,shot.bin,shot.sym}. Not part of the flash build.
set -euo pipefail
cd "$(dirname "$0")/.."
MN=/c/msys64/opt/mn10300/bin
O=cc_profiles/build/shot
BASE=${SHOT_BASE:-0x61f00000}
mkdir -p "$O"
for f in shot_bmp_test shot_bmp; do
  printf '\t.am33_2\n' | cat - "cc_profiles/$f.s" > "$O/${f}_arch.s"
  "$MN/mn10300-elf-as.exe" "$O/${f}_arch.s" -o "$O/$f.o"
done
"$MN/mn10300-elf-ld.exe" -Ttext="$BASE" -e _start \
  --defsym SCHEAP_PHYALLOC=0x60023452 --defsym SCHEAP_PHYFREE=0x60023491 \
  --defsym FILEIF_FOPEN=0x6058c531 --defsym FILEIF_FWRITE=0x6058c5b7 \
  --defsym FILEIF_FCLOSE=0x6058c53a --defsym FILEIF_FSIZE=0x6058ce3b \
  "$O/shot_bmp_test.o" "$O/shot_bmp.o" -o "$O/shot.elf"
"$MN/mn10300-elf-objcopy.exe" -O binary "$O/shot.elf" "$O/shot.bin"
"$MN/mn10300-elf-nm.exe" "$O/shot.elf" > "$O/shot.sym"
echo "shot.bin $(stat -c %s "$O/shot.bin") B at $BASE"

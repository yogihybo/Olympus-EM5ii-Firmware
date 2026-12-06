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
for f in shot_bmp_test shot_bmp shot_img2; do
  printf '\t.am33_2\n' | cat - "cc_profiles/$f.s" > "$O/${f}_arch.s"
  "$MN/mn10300-elf-as.exe" "$O/${f}_arch.s" -o "$O/$f.o"
done
"$MN/mn10300-elf-ld.exe" -Ttext="$BASE" -e _start \
  --defsym SCHEAP_PHYALLOC=0x60023452 --defsym SCHEAP_PHYFREE=0x60023491 \
  --defsym FILEIF_FOPEN=0x6058c531 --defsym FILEIF_FWRITE=0x6058c5b7 \
  --defsym FILEIF_FCLOSE=0x6058c53a --defsym FILEIF_FSIZE=0x6058ce3b \
  "$O/shot_bmp_test.o" "$O/shot_bmp.o" "$O/shot_img2.o" -o "$O/shot.elf"
"$MN/mn10300-elf-objcopy.exe" -O binary "$O/shot.elf" "$O/shot.bin"
"$MN/mn10300-elf-nm.exe" "$O/shot.elf" > "$O/shot.sym"
echo "shot.bin $(stat -c %s "$O/shot.bin") B at $BASE"

# RAM test 2 build (notes/27): shot_bmp alone in the reclaimed "mvr extif" help string (0x6064a680),
# shot_try in "mvr frame" (0x6064a5d8), and an emulator-only entry that calls the cave's shot_bmp.
CAVE=0x6064a680
TRY=0x6064a5d8
FW="--defsym SCHEAP_PHYALLOC=0x60023452 --defsym SCHEAP_PHYFREE=0x60023491 --defsym FILEIF_FOPEN=0x6058c531 --defsym FILEIF_FWRITE=0x6058c5b7 --defsym FILEIF_FCLOSE=0x6058c53a --defsym FILEIF_FSIZE=0x6058ce3b"
IMG2=0x6064ad54
"$MN/mn10300-elf-ld.exe" -Ttext="$CAVE" --section-start=.img2="$IMG2" -e shot_bmp $FW "$O/shot_bmp.o" "$O/shot_img2.o" -o "$O/cave.elf"
"$MN/mn10300-elf-objcopy.exe" -O binary -j .text "$O/cave.elf" "$O/cave.bin"
"$MN/mn10300-elf-objcopy.exe" -O binary -j .img2 "$O/cave.elf" "$O/img2.bin"
echo "img2.bin $(stat -c %s "$O/img2.bin") B at $IMG2 (room to 0x6064aeff: $((0x6064aeff - IMG2)) B)"
"$MN/mn10300-elf-nm.exe" "$O/cave.elf" > "$O/cave.sym"
CAVE_SHOT=0x$(awk '$3=="shot_bmp"{print $1}' "$O/cave.sym")
printf '	.am33_2
' | cat - cc_profiles/shot_try.s > "$O/shot_try_arch.s"
"$MN/mn10300-elf-as.exe" "$O/shot_try_arch.s" -o "$O/shot_try.o"
"$MN/mn10300-elf-ld.exe" -Ttext="$TRY" -e shot_try --defsym shot_bmp="$CAVE_SHOT"   --defsym SETTING_GET=0x602d6bc4 --defsym AP_POST=0x605f63d0 --defsym KEY_STATE=0x60188537   "$O/shot_try.o" -o "$O/try.elf"
"$MN/mn10300-elf-objcopy.exe" -O binary "$O/try.elf" "$O/try.bin"
"$MN/mn10300-elf-nm.exe" "$O/try.elf" > "$O/try.sym"
"$MN/mn10300-elf-ld.exe" -Ttext="$BASE" -e _start --defsym shot_bmp="$CAVE_SHOT"   "$O/shot_bmp_test.o" -o "$O/cave_entry.elf"
"$MN/mn10300-elf-objcopy.exe" -O binary "$O/cave_entry.elf" "$O/cave_entry.bin"
"$MN/mn10300-elf-nm.exe" "$O/cave_entry.elf" > "$O/cave_entry.sym"
echo "cave.bin $(stat -c %s "$O/cave.bin") B at $CAVE (room to 0x6064ac0b: $((0x6064ac0b - CAVE)) B); try.bin $(stat -c %s "$O/try.bin") B at $TRY (room to 0x6064a675: $((0x6064a675 - TRY)) B)"

# RAM-only GUI event probe (notes/25 I) in the reclaimed "mvr trace" help string.
printf '\t.am33_2\n' | cat - cc_profiles/probe_guievt.s > "$O/probe_guievt_arch.s"
"$MN/mn10300-elf-as.exe" "$O/probe_guievt_arch.s" -o "$O/probe_guievt.o"
"$MN/mn10300-elf-ld.exe" -Ttext=0x6064a2c0 -e evprobe \
  --defsym BSS_PACK_PTR=0xa1c18afc --defsym EVENT_FILTER=0x60cec1d1 --defsym EVF_RESUME=0x60bb43e3 \
  "$O/probe_guievt.o" -o "$O/evprobe.elf"
"$MN/mn10300-elf-objcopy.exe" -O binary "$O/evprobe.elf" "$O/evprobe.bin"
echo "evprobe.bin $(stat -c %s "$O/evprobe.bin") B at 0x6064a2c0"

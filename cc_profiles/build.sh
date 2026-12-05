#!/usr/bin/env bash
# Build, patch, pack PROFILES.BIN, verify in real om-emu MN103 ISA, and check
# OE container round-trip (writes NO flashable update and never flashes).
set -euo pipefail
cd "$(dirname "$0")/.."

MN=/c/msys64/opt/mn10300/bin
OUT=cc_profiles/build
mkdir -p "$OUT"

echo "== 1/4  assemble + link cc_stub.s -> $OUT/cc_stub.bin =="
printf '\t.am33_2\n' | cat - cc_profiles/cc_stub.s > "$OUT/cc_stub_arch.s"
"$MN/mn10300-elf-as.exe" "$OUT/cc_stub_arch.s" -o "$OUT/cc_stub.o"
"$MN/mn10300-elf-ld.exe" -T cc_profiles/em5ii_cc.ld "$OUT/cc_stub.o" -o "$OUT/cc_stub.elf"
"$MN/mn10300-elf-objcopy.exe" -O binary "$OUT/cc_stub.elf" "$OUT/cc_stub.bin"

echo "== 2/4  inject PEN-F builder + patch decoded block 0 =="
python cc_profiles/build_and_patch.py \
  --image em5ii_4.1/00_0100_40300020.decoded.bin \
  --penf  penf_3.1/00_0100_403a0020.decoded.bin \
  --elf   "$OUT/cc_stub.elf" \
  --blob  "$OUT/cc_stub.bin" \
  --out   "$OUT/00_0100_40300020.cc.patched.bin" \
  --manifest "$OUT/manifest.json"

echo "== 3/4  pack SD-editable C:\\E118MOD\\PROFILES.BIN =="
python cc_profiles/pack_profiles.py \
  --in  cc_profiles/profiles.json \
  --out "$OUT/PROFILES.BIN"

echo "== 4/4  verify in real om-emu MN103 CPU core (K_ROM image + PEN-F parity) =="
node cc_profiles/verify_om_emu.mjs

echo "== plugin layer: build hello PLUGIN.BIN + verify loader with the image mapped read-only =="
bash plugin/build.sh
node cc_profiles/verify_plugin.mjs
node cc_profiles/verify_fwver.mjs

echo "== entry stubs + gated pool hook: stock-equivalent before LOOKS.BIN, real hooks after =="
node cc_profiles/verify_stubs.mjs
node cc_profiles/verify_pool_hook.mjs cc_profiles/build/00_0100_40300020.cc.patched.bin

echo "== bonus: OE container round-trip check (verify only, writes nothing) =="
python -I encode/repack.py \
  --image firmware/OLY_E_118_4100_0000_0000.BIN \
  --patched "$OUT/00_0100_40300020.cc.patched.bin" \
  --block 0

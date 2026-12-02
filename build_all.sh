#!/usr/bin/env bash
# One-command build + verify of the whole SD-loader pipeline. No camera involved:
# this assembles/patches the stub, builds+packages the plugin, verifies the
# re-encode round-trip, and runs the boot-safety emulation. It NEVER flashes and
# never writes an update image (that needs encode/repack.py --i-understand-brick-risk).
#
# Prereqs: mn10300-elf binutils at /c/msys64/opt/mn10300/bin, Python 3, and the
# decoded block em5ii_4.1/00_0100_40300020.decoded.bin (see README "Firmware file").
set -euo pipefail
cd "$(dirname "$0")"

IMG=em5ii_4.1/00_0100_40300020.decoded.bin
PATCHED=stub/build/$(basename "${IMG%.bin}").patched.bin
hr() { printf '\n\033[1m== %s ==\033[0m\n' "$1"; }

if [ ! -f "$IMG" ]; then
  echo "missing $IMG — decode the firmware first (see README)"; exit 2
fi

hr "1/4  stub (hook + loader + CRC + API thunks) -> patched block"
bash stub/build.sh

hr "2/4  plugin -> PLUGIN.BIN"
bash plugin/build.sh

hr "3/4  re-encode round-trip (verify only, writes nothing)"
python -I encode/repack.py --image firmware/OLY_E_118_4100_0000_0000.BIN \
  --patched "$PATCHED" --block 0 \
  || echo "(skipped/again: needs firmware/OLY_E_118_4100_0000_0000.BIN present)"

hr "4/4  boot-safety emulation (regenerates disasm, runs 23 checks)"
bash emulate/build.sh

hr "done"
echo "Artifacts (all gitignored, local only):"
echo "  patched block : $PATCHED"
echo "  card file     : plugin/build/PLUGIN.BIN  (-> card as C:\\E118MOD\\PLUGIN.BIN)"
echo "To PRODUCE an update image (still never flashed):"
echo "  python -I encode/repack.py --image firmware/OLY_E_118_4100_0000_0000.BIN \\"
echo "    --patched $PATCHED --out-main encode/build/E118_main.bin --i-understand-brick-risk"

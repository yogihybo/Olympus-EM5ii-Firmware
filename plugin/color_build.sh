#!/usr/bin/env bash
# Build the COLOR-profile plugin: assemble color_plugin.s (PIC, zero runtime
# relocations), then fill the PEN-F builder/gain/sat and header via pack_color.py.
# The PEN-F parts are read from your own decoded PEN-F 3.1 main (never committed).
# Profiles (carrier/label/sat/name) come from profiles.json and are appended as
# an SD-editable pack. Run from the repo root. Override: PENF, PROFILES, VARIANT.
#
# VARIANT selects which resident hooks init installs (notes/16 Stage 4 installs
# one hook at a time, lowest-consequence first):
#   both    (default) both hooks  -> COLOR_PLUGIN.BIN   (name COLOR)
#   color   color hook only       -> COLOR_COLOR.BIN    (name COLOR-C)
#   relabel relabel hook only     -> COLOR_RELABEL.BIN  (name COLOR-R)
# Pass VARIANT=all to build all three in one go.
set -euo pipefail
cd "$(dirname "$0")/.."
MN=/c/msys64/opt/mn10300/bin
export PATH="/c/msys64/usr/bin:$MN:$PATH"
OUT=plugin/build
mkdir -p "$OUT"

PENF=${PENF:-penf_3.1/00_0100_403a0020.decoded.bin}
PROFILES=${PROFILES:-plugin/profiles.json}
VARIANT=${VARIANT:-both}

build_one() {
  local variant="$1" defs out name
  case "$variant" in
    both)    defs="";                         out="COLOR_PLUGIN.BIN";  name="COLOR"   ;;
    color)   defs="--defsym NO_RELABEL_HOOK=1"; out="COLOR_COLOR.BIN";   name="COLOR-C" ;;
    relabel) defs="--defsym NO_COLOR_HOOK=1";   out="COLOR_RELABEL.BIN"; name="COLOR-R" ;;
    *) echo "unknown VARIANT: $variant (both|color|relabel|all)"; exit 2 ;;
  esac
  echo "== variant: $variant -> $out =="
  printf '\t.am33_2\n' | cat - plugin/color_plugin.s > "$OUT/color_arch.s"
  # shellcheck disable=SC2086
  mn10300-elf-as.exe $defs "$OUT/color_arch.s" -o "$OUT/color.o"
  mn10300-elf-ld.exe -e init -Ttext=0x20 "$OUT/color.o" -o "$OUT/color.elf"

  # PIC guard: the resident patch is relocated at runtime by init, so the image
  # itself must carry no load-time relocations.
  if mn10300-elf-readelf.exe -r "$OUT/color.elf" 2>/dev/null | grep -qE 'R_MN10300'; then
    echo "ERROR: color plugin has relocations — not position-independent:"
    mn10300-elf-readelf.exe -r "$OUT/color.elf"; exit 1
  fi

  # keep a per-variant ELF: the .ifndef changes init's size, so symbol offsets
  # (color_stub/relabel_stub/pack/...) differ per variant; the harness needs the
  # ELF that matches each BIN.
  cp "$OUT/color.elf" "$OUT/color_$variant.elf"
  mn10300-elf-objcopy.exe -O binary "$OUT/color.elf" "$OUT/color.code.bin"
  echo "code: $(stat -c %s "$OUT/color.code.bin") bytes"
  python plugin/pack_color.py --code "$OUT/color.code.bin" --elf "$OUT/color.elf" \
    --penf "$PENF" --profiles "$PROFILES" --out "$OUT/$out" --name "$name"
}

if [ "$VARIANT" = all ]; then
  for v in both color relabel; do build_one "$v"; done
else
  build_one "$VARIANT"
fi

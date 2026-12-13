#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""make_l6n.py — build ladder step L6n (WB unlocked in RAW Data Edit's Color Creator) from the L6m
recipe, and optionally its RAM-test slice.

L6j lifted the stock "WB only Auto in Color Creator" rule for shooting (restriction record 0x60372e84,
setting 9, gated on picture mode 0x6f). RAW Data Edit's two saved settings sets have their own copies
of that rule, untouched by L6j:

  record 0x60372e98: setting 0x1f1 (WB of set 1), condition picture mode 0x1f9 == 9 (Color Creator)
  record 0x60372eac: setting 0x1f2 (WB of set 2), condition picture mode 0x1fa == 9
  each maps all 13 WB values -> 0 (Auto)

L6n zeroes their group counts (record +8, `0001 -> 0000`), exactly as L6j did for setting 9, so the
rules never match (notes/39). Both bytes sit in the same 512-B sector as L6j's edits (0x60372e00).

  python -I cc_profiles/make_l6n.py                         # write patch/L6n.json, check it
  python -I cc_profiles/make_l6n.py --build build/L6n --ram-slices
      # also the image, DCOLYMP/E1184100.BIN and the slice RWU.BIN (L6n) / RWS.BIN (L6m)
"""
import argparse
import copy
import hashlib
import json
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "cc_profiles"))
import make_wb_unlock as l6j  # noqa: E402  (build(), file paths; its main() is not run)

BASE_STEP, STEP = "L6m", "L6n"
RULES = {0x60372E98: (0x1F1, 0x1F9), 0x60372EAC: (0x1F2, 0x1FA)}   # record: (setting, picture-mode prop)
CC = 9
NOTES = ("L6n = L6m + WB unlocked in RAW Data Edit's Color Creator: the restriction records for the "
         "two RAW Data Edit settings sets (0x60372e98 setting 0x1f1 / prop 0x1f9, 0x60372eac setting "
         "0x1f2 / prop 0x1fa) get group count 0, as L6j did for shooting WB (notes/39).")
sha = lambda b: hashlib.sha256(b).hexdigest()


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, default=ROOT / "patch", help="recipe folder (default patch/)")
    ap.add_argument("--build", type=Path, help="also write the main image and update file here")
    ap.add_argument("--ram-slices", action="store_true", help="with --build: also RWU.BIN / RWS.BIN")
    a = ap.parse_args()

    r = json.loads((ROOT / "patch" / f"{BASE_STEP}.json").read_text())
    base = int(r["base"], 16)
    em5, pf = l6j.EM5II.read_bytes(), l6j.PENF.read_bytes()
    if sha(em5) != r["inputs"]["em5ii"]["sha256"] or sha(pf) != r["inputs"]["penf"]["sha256"]:
        sys.exit("the files in firmware/ are not the official E-M5 II 4.1 / PEN-F 3.1 files")
    block = l6j.repack.parse(em5)[0]
    penf = l6j.repack.parse(pf)[0].payload
    old = l6j.build(r, block, penf)
    assert sha(old) == r["patched_main_sha256"], f"{BASE_STEP} recipe does not rebuild"

    u16 = lambda b, x: struct.unpack_from("<H", b, x - base)[0]
    u32 = lambda b, x: struct.unpack_from("<I", b, x - base)[0]
    for rec, (sid, prop) in RULES.items():
        assert u16(old, rec) == sid and u16(old, rec + 8) == 1, f"record {rec:#x}"
        g = u32(old, rec + 4)
        cond, ncond, nmap = u32(old, g), u16(old, g + 4), u16(old, g + 12)
        assert ncond == 1 and u16(old, cond) == prop and u16(old, cond + 2) == CC and nmap == 13, f"{rec:#x} rule"
        assert old[rec + 8 - base:rec + 10 - base] == block.payload[rec + 8 - base:rec + 10 - base], "not stock"

    r2 = copy.deepcopy(r)
    r2["step"] = STEP
    r2["edits"] += [{"addr": hex(rec + 8), "new": "0000"} for rec in RULES]
    img = l6j.build(r2, block, penf)
    changed = {i for i in range(len(img)) if img[i] != old[i]}
    assert changed == {rec + 8 - base for rec in RULES}, [hex(base + i) for i in sorted(changed)]
    update = l6j.repack.reconstruct([l6j.repack.replace_payload(block, img)])
    assert l6j.repack.parse(update)[0].payload == img, "update file does not read back"
    r2["patched_main_sha256"], r2["update_sha256"] = sha(img), sha(update)
    r2["notes"] = NOTES

    a.out.mkdir(parents=True, exist_ok=True)
    dst = a.out / f"{STEP}.json"
    dst.write_text(json.dumps(r2, indent=1) + "\n")
    print(f"wrote {dst}: {BASE_STEP} + group count 0 at "
          f"{', '.join(hex(rec + 8) for rec in RULES)}; {len(changed)} bytes differ; "
          f"main sha256 {sha(img)[:16]}; update sha256 {sha(update)[:16]}")

    if a.build:
        (a.build / "SD card/DCOLYMP").mkdir(parents=True, exist_ok=True)
        (a.build / "main.decoded.bin").write_bytes(img)
        (a.build / "SD card/DCOLYMP/E1184100.BIN").write_bytes(update)
        print(f"wrote {a.build}/main.decoded.bin and SD card/DCOLYMP/E1184100.BIN")
        if a.ram_slices:
            x = min(RULES) & ~0x1FF
            s = x - base
            (a.build / "RWU.BIN").write_bytes(img[s:s + 512])
            (a.build / "RWS.BIN").write_bytes(old[s:s + 512])
            n = sum(img[s + i] != old[s + i] for i in range(512))
            print(f"RWU.BIN {sha(img[s:s + 512])[:16]} / RWS.BIN {sha(old[s:s + 512])[:16]}: sector {x:#x} "
                  f"(memload at {(x & 0x1FFFFFFF) | 0xA0000000:#x}), {n} bytes differ")
    return 0


if __name__ == "__main__":
    sys.exit(main())

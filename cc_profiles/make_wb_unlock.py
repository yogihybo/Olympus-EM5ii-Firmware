#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""make_wb_unlock.py — build ladder step L6j (white balance unlocked in Color Creator)
from the L6i1 recipe, and optionally its RAM-test slices.

L6j is a data-only step (docs/TECHNICAL.md "White balance in Color Creator (L6j)",
notes/39). Stock firmware 4.1 locks WB, A-B and G-M in Color Creator through three
records of the central setting-restriction table (array 0x60372e34, stride 0x14):
each has one condition group, {picture mode 0x6f == 9 (Color Creator)}, mapping every
value to Auto / 0. L6j sets those records' group count (u16 at record +8) from 1 to 0,
so the rule never matches. Nothing else changes.

  python -I cc_profiles/make_wb_unlock.py                 # write patch/L6j.json, check it
  python -I cc_profiles/make_wb_unlock.py --build build/L6j --ram-slices
      # also the patched main image, DCOLYMP/E1184100.BIN and WBU.BIN / WBS.BIN:
      # 512-B slices of sector 0x60372e00 (L6j / L6i1) for a U_SHELL RAM test:
      #   file memdump W0 a0372e00 512
      #   file memload WBU.BIN a0372e00
      #   file memdump W1 a0372e00 512
      # then W0 must equal WBS.BIN and W1 WBU.BIN.

Needs the official files in firmware/ (OLY_E_118_4100_0000_0000.BIN, OLY_E_122_3101_0000_0000.BIN).
The recipe is checked by rebuilding the update file from the official files.
"""
import argparse
import copy
import hashlib
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "encode"))
import repack  # noqa: E402

EM5II = ROOT / "firmware/OLY_E_118_4100_0000_0000.BIN"
PENF = ROOT / "firmware/OLY_E_122_3101_0000_0000.BIN"
BASE_STEP, STEP = "L6i1", "L6j"
# setting-restriction records whose only group is {picture mode == Color Creator}:
# record address, setting id, what it is. The edit is the group count at record + 8.
RECORDS = [
    (0x60372E84, 0x09, "WB mode"),
    (0x60372EC0, 0x5B, "WB fine-tune A-B"),
    (0x60372ED4, 0x85, "WB fine-tune G-M"),
]
SECTOR = 0x60372E00  # the 512-B sector holding all three edits (memload writes whole sectors)
NOTES = ("L6j = L6i1 + 3 ROM data edits lifting the stock Color Creator lock on WB, A-B and G-M "
         "(restriction-rule nGroups 1->0; notes/39). RAM-tested and flashed 2026-12-12: PASS.")
sha = lambda b: hashlib.sha256(b).hexdigest()


def build(rec, block, penf):
    base = int(rec["base"], 16)
    img = bytearray(block.payload)
    for c in rec["penf_copies"]:
        t, f, n = int(c["to"], 16) - base, int(c["from"], 16) - base, c["len"]
        img[t:t + n] = penf[f:f + n]
    for c in rec.get("stock_copies", []):
        t, f, n = int(c["to"], 16) - base, int(c["from"], 16) - base, c["len"]
        img[t:t + n] = block.payload[f:f + n]
    for e in rec["edits"]:
        o = int(e["addr"], 16) - base
        nb = bytes.fromhex(e["new"])
        img[o:o + len(nb)] = nb
    return bytes(img)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, default=ROOT / "patch", help="recipe folder (default patch/)")
    ap.add_argument("--build", type=Path, help="also write the main image and update file here")
    ap.add_argument("--ram-slices", action="store_true", help="with --build: also WBU.BIN / WBS.BIN")
    a = ap.parse_args()

    r = json.loads((ROOT / "patch" / f"{BASE_STEP}.json").read_text())
    base = int(r["base"], 16)
    em5, pf = EM5II.read_bytes(), PENF.read_bytes()
    if sha(em5) != r["inputs"]["em5ii"]["sha256"] or sha(pf) != r["inputs"]["penf"]["sha256"]:
        sys.exit("the files in firmware/ are not the official E-M5 II 4.1 / PEN-F 3.1 files")
    block = repack.parse(em5)[0]
    penf = repack.parse(pf)[0].payload
    old = build(r, block, penf)
    assert sha(old) == r["patched_main_sha256"], f"{BASE_STEP} recipe does not rebuild"

    r2 = copy.deepcopy(r)
    r2["step"] = STEP
    for rec, sid, _ in RECORDS:
        o = rec - base
        assert int.from_bytes(old[o:o + 2], "little") == sid, f"record {rec:#x} is not setting {sid:#x}"
        assert old[o + 8:o + 10] == b"\x01\x00", f"record {rec:#x}: group count is not 1"
        r2["edits"].append({"addr": hex(rec + 8), "new": "0000"})
    img = build(r2, block, penf)
    update = repack.reconstruct([repack.replace_payload(block, img)])
    assert repack.parse(update)[0].payload == img, "update file does not read back"
    changed = [i for i in range(len(img)) if (i // 4096) in {(rec + 8 - base) // 4096 for rec, _, _ in RECORDS}
               and img[i] != old[i]]
    assert [base + i for i in changed] == [rec + 8 for rec, _, _ in RECORDS], "unexpected byte changes"
    r2["patched_main_sha256"], r2["update_sha256"] = sha(img), sha(update)
    r2["notes"] = NOTES

    a.out.mkdir(parents=True, exist_ok=True)
    dst = a.out / f"{STEP}.json"
    dst.write_text(json.dumps(r2, indent=1) + "\n")
    print(f"wrote {dst}: {BASE_STEP} + {len(RECORDS)} edits; update sha256 {sha(update)[:16]} (rebuilt from the official files)")

    if a.build:
        (a.build / "SD card/DCOLYMP").mkdir(parents=True, exist_ok=True)
        (a.build / "main.decoded.bin").write_bytes(img)
        (a.build / "SD card/DCOLYMP/E1184100.BIN").write_bytes(update)
        print(f"wrote {a.build}/main.decoded.bin and SD card/DCOLYMP/E1184100.BIN")
        if a.ram_slices:
            o = SECTOR - base
            (a.build / "WBU.BIN").write_bytes(img[o:o + 512])
            (a.build / "WBS.BIN").write_bytes(old[o:o + 512])
            print(f"wrote WBU.BIN ({sha(img[o:o + 512])[:16]}) and WBS.BIN ({sha(old[o:o + 512])[:16]}) "
                  f"for sector {SECTOR:#x} (memload at the uncached alias {(SECTOR & 0x1FFFFFFF) | 0xA0000000:#x})")
    return 0


if __name__ == "__main__":
    sys.exit(main())

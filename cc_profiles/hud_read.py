#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Read a hud_session.py run (notes/29): check the before-images D1..D6 against the staged V1..V6, find P
(our heap buffer, which starts with the loaded LOOKS.BIN) in each heap snapshot, and print the HUD state
and debug markers at P + 7360.

  python -I cc_profiles/hud_read.py <dir with D1..D6, A B C, E F G> [--looks <LOOKS.BIN>]
"""
import argparse
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
STAGE = ROOT / "cc_profiles/build/hud_dof/sd_stage"
HEAP = {"A": 0xA1400000, "B": 0xA1480000, "C": 0xA15D0000, "E": 0xA1400000, "F": 0xA1480000, "G": 0xA15D0000}
DBG0 = {0: "never reached hud_update", 1: "reached hud_update, Panel 10 not found",
        2: "Panel 10 found", 3: "HUD.BIN loaded (widgets created / updated, not yet visible)", 4: "drawn and made visible"}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("dir", type=Path)
    ap.add_argument("--looks", type=Path, default=Path("D:/E118MOD/LOOKS.BIN"))
    a = ap.parse_args()
    for i in range(1, 9):
        d, v = a.dir / f"D{i}", STAGE / f"V{i}"
        print(f"D{i}: {'== L6h' if d.exists() and d.read_bytes() == v.read_bytes() else 'DIFFERS or missing'}")
    head = a.looks.read_bytes()[:32]
    for snap in ("ABC", "EFG"):
        found = False
        for letter in snap:
            f = a.dir / letter
            if not f.exists():
                continue
            buf = f.read_bytes()
            i = buf.find(head)
            while i >= 0:
                found = True
                w = struct.unpack_from("<17I", buf, i + 7360)
                print(f"{snap}: P = {HEAP[letter] + i:#x} (file {letter})")
                print(f"  panel {w[0]:#x}  widgets " + " ".join(f"{x:#x}" for x in w[1:7]) +
                      f"  dist {w[7]:#x}  fl2 {w[8]}  av {w[9]:#x}  visible {w[10]}")
                print(f"  dbg[0] {w[12]} = {DBG0.get(w[12], '?')}; current panel {w[13]:#x}; vtable {w[14]:#x};"
                      f" last event code {w[11]:#x}; HUD.BIN buffer {w[15]:#x}, load state {w[16]}")
                i = buf.find(head, i + 1)
        if not found:
            print(f"{snap}: P not found in the snapshot (LOOKS.BIN not loaded, or P outside the dumped ranges)")
    return 0


if __name__ == "__main__":
    sys.exit(main())

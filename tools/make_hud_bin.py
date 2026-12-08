#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Build E118MOD/HUD.BIN: the focus / DoF HUD's letter images (notes/29 §11), rendered in fenykl's live-view
style from the camera's own UI font in YOUR official update file (cc_profiles/lv_text.py). The file is derived from
Olympus artwork: it is written locally (default firmware/hud/HUD.BIN, gitignored) and copied to the card, never
committed or shared.

Layout (little-endian), loaded by hud_dof.s into a scheap_phyalloc buffer B and fixed up in place:
  +0   u32 magic "HUD1"
  +4   u32 n (= 7)
  +8   n x u32 handle words (0 in the file; the HUD stores the address of record i in word i)
  +8+4n  n x 20-B image records {u16 0x0E, u16 w, u16 h, u16 8, u32 0, u32 size, u32 bitmap offset from B}
  then the fmt 0x03 bitmaps (8-byte aligned)
Images: 0 "FD", 1 "DoF", 2 "mm", 3 "cm", 4 "m", 5 "km", 6 "inf"; 22 rows like the factory live-view digits.

  python -I tools/make_hud_bin.py [--out firmware/hud/HUD.BIN]
"""
import argparse
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "cc_profiles"))
import gui_font  # noqa: E402
import lv_text  # noqa: E402

TEXTS = ["FD", "DoF", "mm", "cm", "m", "km", "inf"]
MAGIC = 0x31445548          # "HUD1"
MAX_SIZE = 4096


def build():
    res = gui_font.font_res(gui_font.lang_block(), 0x23)
    font = gui_font.fonts(res)[0]
    n = len(TEXTS)
    imgs = [lv_text.render(t, res, font, None) for t in TEXTS]
    bitmaps = [lv_text.encode_rle(*im) for im in imgs]
    off = 8 + 4 * n + 20 * n
    off = (off + 7) & ~7
    head = bytearray(struct.pack("<II", MAGIC, n) + b"\0" * (4 * n))
    body, recs = bytearray(), bytearray()
    for (w, h, _), bm in zip(imgs, bitmaps):
        recs += struct.pack("<HHHHIII", 0x0E, w, h, 8, 0, len(bm), off + len(body))
        body += bm + b"\0" * (-len(bm) % 8)
    data = bytes(head + recs + b"\0" * (off - len(head) - len(recs)) + body)
    assert len(data) <= MAX_SIZE, f"HUD.BIN {len(data)} B > {MAX_SIZE}"
    for i, (w, h, px) in enumerate(imgs):            # every record decodes back to its image
        _, rw, rh, _, _, size, bo = struct.unpack_from("<HHHHIII", data, 8 + 4 * n + 20 * i)
        assert (rw, rh) == (w, h) and lv_text.decode_rle(data[bo:bo + size]) == (w, h, px)
    return data, imgs


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, default=ROOT / "firmware/hud/HUD.BIN")
    a = ap.parse_args()
    data, imgs = build()
    a.out.parent.mkdir(parents=True, exist_ok=True)
    a.out.write_bytes(data)
    print(f"{a.out}: {len(data)} B, " + ", ".join(f"{t} {w}x{h}" for t, (w, h, _) in zip(TEXTS, imgs)))
    return 0


if __name__ == "__main__":
    sys.exit(main())

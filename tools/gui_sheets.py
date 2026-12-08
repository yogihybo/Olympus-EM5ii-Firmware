#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Contact sheets of every GUI image in the camera's image table (notes/30), from your own RAM dumps.

The sheets contain Olympus artwork: they are written to a local folder (default firmware/gui_catalog, which is
gitignored) and must not be committed or shared. notes/data/gui_images.csv holds the metadata only.

  python -I tools/gui_sheets.py firmware/imgtab_20261208 [--out firmware/gui_catalog]
Sheets: small_<n>.png (h <= 40, w <= 160, actual size), medium_<n>.png (h <= 120, w <= 240, actual size),
large_<n>.png (everything bigger, scaled to fit 240 x 180). Each tile is labelled with its image ID.
"""
import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "cc_profiles"))
import gui_images as g  # noqa: E402


def sheet(imgs, pal, cell_w, cell_h, cols, path, scale_to=None):
    from PIL import Image, ImageDraw
    rows = (len(imgs) + cols - 1) // cols
    s = Image.new("RGBA", (cols * cell_w, rows * cell_h), (90, 90, 110, 255))
    d = ImageDraw.Draw(s)
    for k, (iid, w, h, px) in enumerate(imgs):
        cx, cy = (k % cols) * cell_w + 4, (k // cols) * cell_h + 2
        im = Image.new("RGBA", (w, h))
        im.putdata([pal[c] for c in px])
        if scale_to and (w > scale_to[0] or h > scale_to[1]):
            f = min(scale_to[0] / w, scale_to[1] / h)
            im = im.resize((max(1, int(w * f)), max(1, int(h * f))), Image.LANCZOS)
        s.alpha_composite(im, (cx, cy + 12))
        d.text((cx, cy), f"{iid} ({w}x{h})" if scale_to else str(iid), fill=(255, 255, 0, 255))
    s.save(path)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("dumps", type=Path)
    ap.add_argument("--out", type=Path, default=ROOT / "firmware/gui_catalog")
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    mem, pal = g.Mem(a.dumps), g.palette()
    imgs = [m for i in range(0, 8000) if (m := g.decode(mem, i))]
    small = [m for m in imgs if m[2] <= 40 and m[1] <= 160]
    medium = [m for m in imgs if m not in small and m[2] <= 120 and m[1] <= 240]
    large = [m for m in imgs if m not in small and m not in medium]
    for name, group, cw, ch, cols, per, scale in (("small", small, 168, 56, 12, 240, None),
                                                   ("medium", medium, 248, 136, 8, 80, None),
                                                   ("large", large, 248, 196, 8, 48, (240, 180))):
        for p in range(0, len(group), per):
            part = group[p:p + per]
            path = a.out / f"{name}_{p // per + 1:02d}_{part[0][0]}-{part[-1][0]}.png"
            sheet(part, pal, cw, ch, cols, path, scale)
            print(path.name, len(part))
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Decode the camera's GUI images from RAM dumps (notes/29 §10): image table at *(0x615f553c), each entry ->
record {u16 type 0x0E, u16 w, u16 h, u16 bpp 8, u32 0, u32 size, u32 bitmap}; bitmap = u32 header (bits 0..11
h-1, 12..23 w-1, 24..31 fmt 0x03) + 10-bit codes, six per little-endian u64: colour = code >> 2,
run = (code & 3) + 1, runs never cross a row (fenykl's hud_rle.c format). Pixels are OSD palette indices.

  python -I cc_profiles/gui_images.py <dump dir> --ids 310,1120-1132 --out <dir>      # one PNG per id
  python -I cc_profiles/gui_images.py <dump dir> --sheet <png> [--max-h 40]           # contact sheet
"""
import argparse
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TABLE = 0xA2CC2E58
DUMPS = [("img_" + n, 0xA2480000 + 0x80000 * k) for k, n in enumerate("ABCDEFGHIOPQSUVW")] + \
        [(n, 0xA2C80000 + 0x80000 * k) for k, n in enumerate("JKLMN")]


class Mem:
    def __init__(self, d: Path):
        self.parts = [(base, (d / name).read_bytes()) for name, base in DUMPS if (d / name).exists()]

    def rd(self, a, n=4):
        u = (a & 0x1FFFFFFF) | 0xA0000000
        for base, b in self.parts:
            if base <= u and u + n <= base + len(b):
                return b[u - base:u - base + n]
        return None

    def u32(self, a):
        b = self.rd(a)
        return struct.unpack("<I", b)[0] if b else None


def palette():
    """Plane-2 OSD palette (RGBA) from the live-view capture (osd_screenshot.py layout)."""
    p = (ROOT / "firmware/drv_20261206/lv/P").read_bytes()
    out = []
    for i in range(256):
        r, g, b, a5 = p[0x135 + 4 * i:0x139 + 4 * i]
        a = 0 if (i == 0 or i == 255 or a5 == 0) else min(255, round(a5 * 255 / 31))
        out.append((r, g, b, a))
    return out


def decode(mem: Mem, iid: int):
    e = mem.u32(TABLE + 4 * iid)
    if not e:
        return None
    rec = mem.rd(e, 20)
    if not rec:
        return None
    typ, w, h, bpp, _z, size, bm = struct.unpack("<HHHHIII", rec)
    if typ != 0x0E or bpp != 8 or not (0 < w <= 800 and 0 < h <= 600):
        return None
    data = mem.rd(bm, 4 + size) or mem.rd(bm, 4)
    if not data:
        return None
    hdr = struct.unpack_from("<I", data)[0]
    if hdr >> 24 != 0x03 or (hdr & 0xFFF) + 1 != h or ((hdr >> 12) & 0xFFF) + 1 != w:
        return None
    data = mem.rd(bm, 4 + max(size, 8) + 8) or data
    px = bytearray(w * h)
    x = y = 0
    o = 4
    while y < h and o + 8 <= len(data):
        lo, hi = struct.unpack_from("<II", data, o)
        word = lo | hi << 32
        o += 8
        for k in range(6):
            code = (word >> (10 * k)) & 0x3FF
            col, run = code >> 2, (code & 3) + 1
            for _ in range(run):
                if x < w:
                    px[y * w + x] = col
                    x += 1
            if x >= w:
                x, y = 0, y + 1
                if y >= h:
                    break
    return iid, w, h, bytes(px)


def to_png(img, pal, path, scale=1):
    from PIL import Image
    iid, w, h, px = img
    im = Image.new("RGBA", (w, h))
    im.putdata([pal[c] for c in px])
    if scale > 1:
        im = im.resize((w * scale, h * scale), Image.NEAREST)
    im.save(path)


def ids_arg(s):
    out = []
    for part in s.split(","):
        a, _, b = part.partition("-")
        out += range(int(a), int(b or a) + 1)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("dir", type=Path)
    ap.add_argument("--ids", type=ids_arg)
    ap.add_argument("--out", type=Path)
    ap.add_argument("--sheet", type=Path)
    ap.add_argument("--range", type=ids_arg, default=ids_arg("1-4600"))
    ap.add_argument("--max-h", type=int, default=40)
    ap.add_argument("--max-w", type=int, default=160)
    a = ap.parse_args()
    mem, pal = Mem(a.dir), palette()
    if a.ids:
        a.out.mkdir(parents=True, exist_ok=True)
        for i in a.ids:
            img = decode(mem, i)
            print(i, "-" if not img else f"{img[1]}x{img[2]}")
            if img:
                to_png(img, pal, a.out / f"{i}.png", 4)
    if a.sheet:
        from PIL import Image, ImageDraw
        imgs = [m for i in a.range if (m := decode(mem, i)) and m[2] <= a.max_h and m[1] <= a.max_w]
        cell_w, cell_h, cols = a.max_w + 8, a.max_h + 16, 12
        rows = (len(imgs) + cols - 1) // cols
        sheet = Image.new("RGBA", (cols * cell_w, rows * cell_h), (90, 90, 110, 255))
        d = ImageDraw.Draw(sheet)
        for k, (iid, w, h, px) in enumerate(imgs):
            cx, cy = (k % cols) * cell_w + 4, (k // cols) * cell_h + 2
            im = Image.new("RGBA", (w, h))
            im.putdata([pal[c] for c in px])
            sheet.alpha_composite(im, (cx, cy + 12))
            d.text((cx, cy), str(iid), fill=(255, 255, 0, 255))
        sheet.save(a.sheet)
        print(f"{len(imgs)} images -> {a.sheet}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Extract the camera's UI font glyphs from the official E-M5 II 4.1 update file (notes/30 §5), with the layout
fenykl's py/fenykl/assets.py documents for the E-M10 II (atx/fenykl, MIT):

  lang block = the update block of kind 0x101 (flash 0x41760000, payload from 0x41760020); 16-B directory entries
  {u32 flash address, u32 size}; entry 0x00 = common resource (RAM 0xA24E2C00), entries 0x23.. = per-language
  fonts, each mapped at RAM 0xA3122C00. Font resource: +4 -> list of 16-B records {font_id, key, sets, index},
  ended by a word 0x93; pages = sets[index]; glyphs = pages[page]; glyph c of a page = 8 B, bitmap pointer at +4.
  Bitmap: u32 header (h-1 : 12, w-1 : 12, fmt 0x09 : 8), then bytes: colour = bits 7..6 (0 background, 1-3 ink
  ramp), run - 1 = bits 5..0, row-major.

Glyph pixels are Olympus artwork: output goes to a local folder only (default firmware/gui_font, gitignored).

  python -I cc_profiles/gui_font.py [--dir 0x23] [--text "FD DoF mm cm m km inf"] [--out firmware/gui_font]
"""
import argparse
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "encode"))
import repack  # noqa: E402

FLASH_BASE = 0x41760020
FONT_RAM = 0xA3122C00
LIST_END = 0x93


class Res:
    def __init__(self, body, base):
        self.b, self.base = body, base

    def u32(self, a):
        o = a - self.base
        return struct.unpack_from("<I", self.b, o)[0] if 0 <= o <= len(self.b) - 4 else None


def lang_block():
    data = (ROOT / "firmware/OLY_E_118_4100_0000_0000.BIN").read_bytes()
    for b in repack.parse(data):
        if b.kind == 0x101:
            return b.payload
    raise SystemExit("no lang block (kind 0x101)")


def font_res(lang, d):
    a, s = struct.unpack_from("<II", lang, 16 * d)
    return Res(lang[a - FLASH_BASE:a - FLASH_BASE + s], FONT_RAM)


def fonts(res):
    out, rec = [], res.u32(FONT_RAM + 4)
    while rec is not None and res.u32(rec) not in (None, LIST_END) and len(out) < 64:
        fid, key, sets, index = (res.u32(rec + 4 * k) for k in range(4))
        out.append((fid, key, sets, index))
        rec += 16
    return out


def glyph(res, font, c):
    fid, key, sets, index = font
    pages = res.u32(sets + 4 * index)
    if not pages:
        return None
    g = res.u32(pages + 4 * (c >> 8))
    if not g:
        return None
    bm = res.u32(g + 8 * (c & 0xFF) + 4)
    if not bm:
        return None
    o = bm - res.base
    if not 0 <= o < len(res.b) - 4:
        return None
    head = struct.unpack_from("<I", res.b, o)[0]
    h, w, fmt = (head & 0xFFF) + 1, ((head >> 12) & 0xFFF) + 1, head >> 24
    if fmt != 0x09 or w > 64 or h > 64:
        return None
    px, k = [], o + 4
    while len(px) < w * h and k < len(res.b):
        b = res.b[k]
        k += 1
        px += [b >> 6] * ((b & 0x3F) + 1)
    return w, h, px[:w * h]


def glyph_sheet(res, f, out, cols=16):
    """Render every glyph of one font into a labelled grid PNG.

    Walks all 256 page slots (sparse: the English UI font keeps ASCII on page
    0 and the `@Axxx@` icon glyphs on page 4, codes 0x400+token). Each cell
    shows the glyph plus its hex code (and the character, if printable).
    """
    from PIL import Image, ImageDraw
    fid, key, sets, index = f
    pages = res.u32(sets + 4 * index)
    found = []  # (code, (w, h, px))
    for pg in range(256):
        if not res.u32(pages + 4 * pg):
            continue
        for c in range(pg * 256, pg * 256 + 256):
            g = glyph(res, f, c)
            if g:
                found.append((c, g))
    maxw = max((g[0] for _, g in found), default=1)
    maxh = max((g[1] for _, g in found), default=1)
    cw, ch = maxw + 16, maxh + 22
    rows = (len(found) + cols - 1) // cols
    im = Image.new("RGBA", (cols * cw, rows * ch), (26, 26, 26, 255))
    draw = ImageDraw.Draw(im)
    ramp = [(0, 0, 0, 0), (110, 110, 110, 255), (180, 180, 180, 255), (255, 255, 255, 255)]
    for i, (c, g) in enumerate(found):
        ox, oy = (i % cols) * cw, (i // cols) * ch
        gi = Image.new("RGBA", (g[0], g[1]))
        gi.putdata([ramp[v] for v in g[2]])
        im.alpha_composite(gi, (ox + (cw - g[0]) // 2, oy + 4))
        label = f"{c:#04x}" + (f" {chr(c)!r}" if 0x20 <= c < 0x7f else "")
        draw.text((ox + 4, oy + maxh + 8), label, fill=(200, 200, 200, 255))
    im.save(out)
    print(f"id {fid} key {key}: {len(found)} glyphs (max {maxw}x{maxh}) -> {out}")
    return len(found)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--dir", type=lambda s: int(s, 0), default=0x23)
    ap.add_argument("--text", default="FD DoF mm cm m km inf ISO")
    ap.add_argument("--sheet", action="store_true", help="render all glyphs of every font as a grid")
    ap.add_argument("--out", type=Path, default=ROOT / "firmware/gui_font")
    a = ap.parse_args()
    from PIL import Image, ImageDraw
    res = font_res(lang_block(), a.dir)
    fl = fonts(res)
    print(f"dir {a.dir:#x}: {len(fl)} fonts:", ", ".join(f"id {f[0]} key {f[1]}" for f in fl))
    a.out.mkdir(parents=True, exist_ok=True)
    if a.sheet:
        for f in fl:
            glyph_sheet(res, f, a.out / f"sheet_dir{a.dir:02x}_id{f[0]}_k{f[1]}.png")
        return 0
    ramp = [(0, 0, 0, 0), (110, 110, 110, 255), (180, 180, 180, 255), (255, 255, 255, 255)]
    rows = []
    for f in fl:
        gl = [glyph(res, f, ord(ch)) for ch in a.text]
        if not any(gl):
            continue
        w = sum((g[0] if g else 8) for g in gl) + 120
        h = max((g[1] for g in gl if g), default=8)
        im = Image.new("RGBA", (w, h + 4), (40, 60, 40, 255))
        ImageDraw.Draw(im).text((2, 2), f"id {f[0]} k{f[1]}", fill=(255, 255, 0, 255))
        x = 110
        for g in gl:
            if g:
                gi = Image.new("RGBA", (g[0], g[1]))
                gi.putdata([ramp[c] for c in g[2]])
                im.alpha_composite(gi, (x, 2))
            x += g[0] if g else 8
        rows.append(im)
    sheet = Image.new("RGBA", (max(r.width for r in rows), sum(r.height for r in rows)), (40, 60, 40, 255))
    y = 0
    for r in rows:
        sheet.alpha_composite(r, (0, y))
        y += r.height
    path = a.out / f"fonts_dir{a.dir:02x}.png"
    sheet.save(path)
    print(f"{len(rows)} fonts with these characters -> {path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

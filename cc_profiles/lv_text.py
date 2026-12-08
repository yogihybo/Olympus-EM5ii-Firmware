#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Render text in the camera's live-view style offline (notes/30 §5): letters from the camera's own UI font
(cc_profiles/gui_font.py, from your official update file), processed as fenykl's sdk/lib/hud.c LV style does it
(atx/fenykl, MIT): UI glyph scaled by 2/3 with a 3x3 box filter on a 2x grid (c = (sum + 4) / 9, nothing when
sum <= 9), bold (each ink pixel also inks its right neighbour), 1-px outline (16 black beside ink, 17 translucent
diagonal, 18 faint 2 px down-right). Ink ramp = the factory digit colours (3 -> 4 white, 2 -> 5, 1 -> 6). Digits
and . : + - come from the factory live-view digit images (IDs 1120-1132, 1871) when an image dump is given.

Output is derived from Olympus artwork: it stays local (default firmware/lv_text, gitignored).

  python -I cc_profiles/lv_text.py "FD" "DoF" "mm" "cm" "m" "km" "inf" [--dumps firmware/imgtab_20261208]
"""
import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "cc_profiles"))
import gui_font  # noqa: E402

H = 22                      # factory LV digit height
BASE = 19                   # last body row of the factory digits (row index)
INK = {3: 4, 2: 5, 1: 6}
DIGIT_IDS = {"-": 1120, ":": 1131, "+": 1132, ".": 1871, **{str(d): 1120 + d for d in range(1, 10)}, "0": 1130}


def scale23(w, h, px):
    up = lambda x, y: px[(y // 2) * w + (x // 2)] if 0 <= x < 2 * w and 0 <= y < 2 * h else 0
    ow, oh = (2 * w + 2) // 3, (2 * h + 2) // 3
    out = [0] * (ow * oh)
    for y in range(oh):
        for x in range(ow):
            s = sum(up(3 * x + i, 3 * y + j) for i in range(3) for j in range(3))
            out[y * ow + x] = 0 if s <= 9 else min(3, (s + 4) // 9)
    return ow, oh, out


def bold(w, h, px):
    out = list(px)
    for y in range(h):
        for x in range(w - 1):
            if px[y * w + x]:
                out[y * w + x + 1] = max(out[y * w + x + 1], px[y * w + x])
    return out


class Canvas:
    def __init__(self, w):
        self.w, self.px = w, [0] * (w * H)

    def ink(self, x, y, c):
        if 0 <= x < self.w and 0 <= y < H:
            self.px[y * self.w + x] = c

    def outline(self):
        isink = lambda x, y: 0 <= x < self.w and 0 <= y < H and self.px[y * self.w + x] in (4, 5, 6)
        out = list(self.px)
        for y in range(H):
            for x in range(self.w):
                if self.px[y * self.w + x]:
                    continue
                if any(isink(x + dx, y + dy) for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                    out[y * self.w + x] = 16
                elif any(isink(x + dx, y + dy) for dx, dy in ((1, 1), (-1, -1), (1, -1), (-1, 1))):
                    out[y * self.w + x] = 17
                elif any(isink(x + dx, y + dy) for dx, dy in ((-2, -1), (-1, -2), (-2, -2))):
                    out[y * self.w + x] = 18
        self.px = out


def render(text, res, font, digits=None):
    """-> (w, h, palette-index pixels) of `text` in LV style."""
    cells = []
    fbase = None
    for ch in text:
        if digits is not None and ch in DIGIT_IDS:
            w, h, px = digits[DIGIT_IDS[ch]]
            cells.append(("img", w, h, list(px)))
            continue
        g = gui_font.glyph(res, font, ord(ch))
        if ch == " " or not g:
            cells.append(("space", 8, 0, None))
            continue
        w, h, px = scale23(*g)
        cells.append(("glyph", w, h, bold(w, h, px)))
    if fbase is None:                         # baseline of the scaled font: bottom ink row of a scaled "F"
        gw, gh, gp = scale23(*gui_font.glyph(res, font, ord("F")))
        fbase = max(y for y in range(gh) for x in range(gw) if gp[y * gw + x])
    width = sum((c[1] + 3 if c[0] == "glyph" else c[1]) for c in cells) + 2
    cv = Canvas(width)
    x = 1
    for kind, w, h, px in cells:
        if kind == "img":
            for yy in range(min(h, H)):
                for xx in range(w):
                    if px[yy * w + xx]:
                        cv.ink(x + xx, yy, px[yy * w + xx])
            x += w
        elif kind == "glyph":
            dy = BASE - fbase
            for yy in range(h):
                for xx in range(w):
                    c = px[yy * w + xx]
                    if c:
                        cv.ink(x + 1 + xx, yy + dy, INK[c])
            x += w + 3
        else:
            x += w
    cv.outline()
    return cv.w, H, cv.px


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("texts", nargs="+")
    ap.add_argument("--dumps", type=Path, default=ROOT / "firmware/imgtab_20261208")
    ap.add_argument("--dir", type=lambda s: int(s, 0), default=0x23)
    ap.add_argument("--out", type=Path, default=ROOT / "firmware/lv_text")
    a = ap.parse_args()
    from PIL import Image
    import gui_images
    res = gui_font.font_res(gui_font.lang_block(), a.dir)
    font = gui_font.fonts(res)[0]
    digits = None
    if a.dumps.exists():
        mem = gui_images.Mem(a.dumps)
        digits = {i: gui_images.decode(mem, i)[1:] for i in set(DIGIT_IDS.values())}
    pal = gui_images.palette()
    a.out.mkdir(parents=True, exist_ok=True)
    rows = []
    for t in a.texts:
        w, h, px = render(t, res, font, digits)
        im = Image.new("RGBA", (w, h))
        im.putdata([pal[c] for c in px])
        im.save(a.out / f"{''.join(ch if ch.isalnum() else '_' for ch in t)}.png")
        rows.append(im)
    sheet = Image.new("RGBA", (max(r.width for r in rows) + 8, sum(r.height + 6 for r in rows)), (60, 90, 60, 255))
    y = 3
    for r in rows:
        sheet.alpha_composite(r, (4, y))
        y += r.height + 6
    sheet = sheet.resize((sheet.width * 4, sheet.height * 4), Image.NEAREST)
    sheet.save(a.out / "preview.png")
    print(f"{len(rows)} texts -> {a.out / 'preview.png'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())


def encode_rle(w, h, px):
    """fmt 0x03 bitmap (fenykl hud_rle.c): u32 header {h-1, w-1, 0x03} + 10-bit codes colour << 2 | (run - 1),
    run 1..4, never across a row, six per little-endian u64; unused codes 0. Returns bytes (padded to 8)."""
    import struct
    codes = []
    for y in range(h):
        row, x = px[y * w:(y + 1) * w], 0
        while x < w:
            c, r = row[x], 1
            while x + r < w and r < 4 and row[x + r] == c:
                r += 1
            codes.append(c << 2 | (r - 1))
            x += r
    out = bytearray(struct.pack("<I", (h - 1) | (w - 1) << 12 | 0x03 << 24))
    for i in range(0, len(codes), 6):
        word = 0
        for k, c in enumerate(codes[i:i + 6]):
            word |= c << (10 * k)
        out += struct.pack("<II", word & 0xFFFFFFFF, word >> 32)
    return bytes(out)


def decode_rle(data):
    import struct
    head = struct.unpack_from("<I", data)[0]
    h, w = (head & 0xFFF) + 1, ((head >> 12) & 0xFFF) + 1
    px, o = [], 4
    while len(px) < w * h:
        lo, hi = struct.unpack_from("<II", data, o)
        o += 8
        word = lo | hi << 32
        for k in range(6):
            code = (word >> (10 * k)) & 0x3FF
            if len(px) < w * h:
                px += [code >> 2] * ((code & 3) + 1)
    return w, h, px[:w * h]

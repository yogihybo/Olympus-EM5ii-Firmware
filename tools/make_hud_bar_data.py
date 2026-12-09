#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Generate cc_profiles/hud_bar_data.inc: the distance bar's scale constants, label positions and the infinity
mark (our own drawing: white ring pair with a black outline, in the factory digit style; no Olympus artwork).

Scale (notes/29 §13): x = (L(s) - L0) * SPAN / LSPAN, L(s) = 32 * log2(s mm) from the leading bit and the next
5 bits (FRAC table), L0 = L(250 mm), LSPAN = L(30000 mm) - L0; clamped to [0, SPAN]; infinity at INF_X.
The camera code (hud_bar.s, pos_of) uses exactly this integer function; the labels are placed with it here.

  python -I tools/make_hud_bar_data.py
"""
import math
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "cc_profiles"))
from lv_text import encode_rle  # noqa: E402  (fmt 0x03 encoder; pure code, no artwork)

SPAN, INF_X, BW = 370, 394, 400          # bar: scale 0..SPAN, infinity at INF_X, image width BW (x 160..560:
                                         # 120 px in from both edges of the LCD's live image, x 40..680; in the
                                         # EVF the right-hand icons come in to x ~575, so the bar and its labels end before)
FRAC = [round(32 * math.log2(1 + i / 32)) for i in range(32)]
LABELS = [("0.5", 500), ("1", 1000), ("2.5", 2500), ("5", 5000), ("10", 10000), ("30", 30000)]   # 2.5 for 2 and 3 (crowded)
DIGIT_W = {".": 5}                        # label advance: style 0x0e (the clock) 12 px per digit (camera); our "." image 5 px
DIGIT_W_DEFAULT = 12


def L(s):
    m = s.bit_length() - 1
    f = ((s << 5) >> m) & 31 if m >= 5 else ((s << 5) >> m) & 31
    return 32 * m + FRAC[f]


L0, L1 = L(250), L(30000)
LSPAN = L1 - L0


def pos(s):
    if s == 0xFFFFFFFF:
        return INF_X
    return max(0, min(SPAN, (L(s) - L0) * SPAN // LSPAN))


def inf_mark():
    """17 x 10 lemniscate of Bernoulli drawn with a 2-px pen, 4x4 supersampled; inked like the factory digits
    (4 white body, 5 / 6 anti-alias by coverage) with their outline (16 beside ink, 17 diagonal)."""
    w, h, ss, a, pen = 17, 10, 4, 7.2, 0.95
    cx, cy = w / 2, h / 2 - 0.5
    pts = []
    for i in range(720):                          # (x, y) = a cos t / (1 + sin^2 t), a sin t cos t / (1 + sin^2 t)
        t = 2 * math.pi * i / 720
        d = 1 + math.sin(t) ** 2
        pts.append((cx + a * math.cos(t) / d, cy + a * math.sin(t) * math.cos(t) / d * 1.15))
    cov = [[0.0] * w for _ in range(h)]
    for y in range(h):
        for x in range(w):
            n = 0
            for sy in range(ss):
                for sx in range(ss):
                    px_, py_ = x + (sx + 0.5) / ss, y + (sy + 0.5) / ss
                    if min((px_ - qx) ** 2 + (py_ - qy) ** 2 for qx, qy in pts) <= pen * pen:
                        n += 1
            cov[y][x] = n / (ss * ss)
    ink = [[4 if c >= 0.6 else 5 if c >= 0.35 else 6 if c >= 0.15 else 0 for c in row] for row in cov]
    px = [row[:] for row in ink]
    isink = lambda x, y: 0 <= x < w and 0 <= y < h and ink[y][x] in (4, 5)
    for y in range(h):
        for x in range(w):
            if ink[y][x] in (0, 6):
                if any(isink(x + dx, y + dy) for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                    px[y][x] = 16
                elif any(isink(x + dx, y + dy) for dx, dy in ((1, 1), (-1, -1), (1, -1), (-1, 1))):
                    px[y][x] = 17
    return w, h, [c for row in px for c in row]


def m_mark():
    """12 x 10 unit "m" (our drawing, in the style of the camera's small bold unit letters): 10 x 8 ink, three
    2-px stems joined by a 2-row top, the two arches notched at the top; outline 16 beside ink, 17 diagonal."""
    rows = ["#.###.###.",
            "##########",
            "##..##..##",
            "##..##..##",
            "##..##..##",
            "##..##..##",
            "##..##..##",
            "##..##..##"]
    w, h = 12, 10
    ink = [[0] * w for _ in range(h)]
    for y, r in enumerate(rows):
        for x, c in enumerate(r):
            if c == "#":
                ink[y + 1][x + 1] = 4
    px = [row[:] for row in ink]

    def isink(x, y):
        return 0 <= x < w and 0 <= y < h and ink[y][x]
    for y in range(h):
        for x in range(w):
            if not ink[y][x]:
                if any(isink(x + dx, y + dy) for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                    px[y][x] = 16
                elif any(isink(x + dx, y + dy) for dx, dy in ((1, 1), (-1, -1), (1, -1), (-1, 1))):
                    px[y][x] = 17
    return w, h, [c for row in px for c in row]


def inf_with_m():
    """The infinity mark with the unit "m" centred under it, one image (17 x 21)."""
    iw, ih, ipx = inf_mark()
    mw, mh, mpx = m_mark()
    w, h, oy, ox = iw, ih + 1 + mh, ih + 1, (iw - mw) // 2
    px = [0] * (w * h)
    for y in range(ih):
        for x in range(iw):
            px[y * w + x] = ipx[y * iw + x]
    for y in range(mh):
        for x in range(mw):
            if mpx[y * mw + x]:
                px[(oy + y) * w + ox + x] = mpx[y * mw + x]
    return w, h, px


def dot_mark():
    """5 x 5 decimal point: the bottom dot of the clock font's ":" (camera screenshot: a 3 x 3 dot, white centre and
    edges, grey anti-aliased corners) with the factory outline (16 beside ink, 17 diagonal)."""
    w = h = 5
    ink = [[0] * w for _ in range(h)]
    for y in range(1, 4):
        for x in range(1, 4):
            ink[y][x] = 5 if (x in (1, 3) and y in (1, 3)) else 4
    px = [row[:] for row in ink]

    def isink(x, y):
        return 0 <= x < w and 0 <= y < h and ink[y][x]
    for y in range(h):
        for x in range(w):
            if not ink[y][x]:
                if any(isink(x + dx, y + dy) for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                    px[y][x] = 16
                elif any(isink(x + dx, y + dy) for dx, dy in ((1, 1), (-1, -1), (1, -1), (-1, 1))):
                    px[y][x] = 17
    return w, h, [c for row in px for c in row]


def main():
    lines = ["/* generated by tools/make_hud_bar_data.py: do not edit */",
             f"\t.equ\tSPAN, {SPAN}", f"\t.equ\tINF_X, {INF_X}", f"\t.equ\tBW, {BW}",
             f"\t.equ\tL0, {L0}", f"\t.equ\tLSPAN, {LSPAN}"]
    lines.append("\t.section .rodata4, \"a\"\n\t.balign 4\nlog_frac:\t\t\t\t\t/* round(32 * log2(1 + i / 32)) */")
    lines.append("\t.byte\t" + ", ".join(map(str, FRAC)))
    for k, (text, s) in enumerate(LABELS):        # left edge of label k, centred on its bar position
        wtext = sum(DIGIT_W.get(c, DIGIT_W_DEFAULT) for c in text)
        left = pos(s) - wtext // 2
        if "." in text:                           # the clock font has no ".": two labels and our dot image
            a = text.split(".")[0]
            lines.append(f"\t.equ\tLAB{k}A_X, {left}\t/* \"{text}\" at {s} mm: bar x {pos(s)} */")
            lines.append(f"\t.equ\tDOT{k}_X, {left + DIGIT_W_DEFAULT * len(a)}")
            lines.append(f"\t.equ\tLAB{k}B_X, {left + DIGIT_W_DEFAULT * len(a) + DIGIT_W['.']}")
        else:
            lines.append(f"\t.equ\tLAB{k}_X, {left}\t/* \"{text}\" at {s} mm: bar x {pos(s)} */")
    w, h, px = inf_with_m()
    bm = encode_rle(w, h, px)
    lines.append(f"\t.section .rodata\n\t.equ\tINF_W, {w}\n\t.equ\tINF_H, {h}\n\t.balign 8\ninf_bits:\t\t\t\t\t/* fmt 0x03, {len(bm)} B */")
    padded = bm + bytes(-len(bm) % 4)
    for i in range(0, len(padded), 4):
        lines.append(f"\t.long\t{struct.unpack_from('<I', padded, i)[0]:#010x}")
    lines.append(f"\t.equ\tINF_SIZE, {len(bm)}")
    dw, dh, dpx = dot_mark()
    db = encode_rle(dw, dh, dpx)
    lines.append(f"\t.section .rodata3, \"a\"\n\t.equ\tDOT_W, {dw}\n\t.equ\tDOT_H, {dh}\n\t.balign 8\n"
                 f"dot_bits:\t\t\t\t\t/* fmt 0x03, {len(db)} B */")
    padded = db + bytes(-len(db) % 4)
    for i in range(0, len(padded), 4):
        lines.append(f"\t.long\t{struct.unpack_from('<I', padded, i)[0]:#010x}")
    lines.append(f"\t.equ\tDOT_SIZE, {len(db)}")
    out = ROOT / "cc_profiles/hud_bar_data.inc"
    out.write_text("\n".join(lines) + "\n")
    print(f"{out.relative_to(ROOT)}: L0 {L0}, LSPAN {LSPAN}; labels " +
          ", ".join(f"{t}@{pos(s)}" for t, s in LABELS) + f"; infinity {w}x{h} {len(bm)} B")
    try:
        from PIL import Image
        import gui_images
        pal = gui_images.palette()
        im = Image.new("RGBA", (w, h), (60, 90, 60, 255))
        im.alpha_composite(Image.frombytes("RGBA", (w, h), bytes(c for p in px for c in pal[p])))
        p = ROOT / "firmware/hud_bar/inf.png"
        p.parent.mkdir(parents=True, exist_ok=True)
        im.resize((w * 12, h * 12), Image.NEAREST).save(p)
    except Exception as e:  # preview only
        print("no preview:", e)
    return 0


if __name__ == "__main__":
    sys.exit(main())

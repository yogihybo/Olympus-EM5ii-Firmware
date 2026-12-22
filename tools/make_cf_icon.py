"""Custom Features tab icon (our own drawing): a solid SD card with a lightning bolt cut out, 64 x 58 like the stock tab icons.
Writes cc_profiles/ext/cf_icon.inc: one 64-bit mask per row (two .long, bit x of the pair = pixel x) for rows
CF_Y0..CF_Y0+CF_ROWS-1; block.s turns it into RLE images at run time, with a one-pixel rim (+) round the ink as the stock icons have
(notes/49). --show prints it."""
import sys
from pathlib import Path

W, H = 64, 58
def rounded(pts, r, which):
    """pts with corners in which (indexes) rounded to radius r (5 points per arc)"""
    import math
    out = []
    for i, (x, y) in enumerate(pts):
        if i not in which:
            out.append((x, y))
            continue
        (px, py), (nx, ny) = pts[i - 1], pts[(i + 1) % len(pts)]
        ax, ay = (px - x) / math.hypot(px - x, py - y), (py - y) / math.hypot(px - x, py - y)
        bx, by = (nx - x) / math.hypot(nx - x, ny - y), (ny - y) / math.hypot(nx - x, ny - y)
        cx, cy = x + (ax + bx) * r, y + (ay + by) * r          # right-angle corners: the arc's centre
        a0, a1 = math.atan2(y + ay * r - cy, x + ax * r - cx), math.atan2(y + by * r - cy, x + bx * r - cx)
        if a1 - a0 > math.pi: a1 -= 2 * math.pi
        if a0 - a1 > math.pi: a1 += 2 * math.pi
        out += [(cx + r * math.cos(a0 + (a1 - a0) * k / 4), cy + r * math.sin(a0 + (a1 - a0) * k / 4)) for k in range(5)]
    return out


# a solid card, its top-right corner cut, the other three corners rounded as the stock icons' are
CARD = rounded([(17, 11), (40.5, 11), (47, 17.5), (47, 47), (17, 47)], 3.5, {0, 3, 4})
# the bolt: the upper blade's edges parallel, offset shoulders, a sharp point; the lower right edge at exactly 45 degrees,
# one pixel a row (at another slope a column repeats here and there, which shows as a kink)
BOLT = [(31.5, 15), (40.5, 15), (35.5, 26), (43.5, 26), (25.5, 44), (29.5, 31), (23.5, 31)]


def inside(poly, x, y):
    c = False
    for (x1, y1), (x2, y2) in zip(poly, poly[1:] + poly[:1]):
        if (y1 > y) != (y2 > y) and x < x1 + (y - y1) * (x2 - x1) / (y2 - y1):
            c = not c
    return c


def mask():
    rows = []
    for y in range(H):
        bits = 0
        for x in range(W):
            n = sum(1 for sy in range(4) for sx in range(4)
                    if (lambda px, py: inside(CARD, px, py) and not inside(BOLT, px, py))(
                        x + (sx + .5) / 4, y + (sy + .5) / 4))
            if n >= 8:
                bits |= 1 << x
        rows.append(bits)
    return rows


def main():
    rows = mask()
    used = [y for y, b in enumerate(rows) if b]
    y0, y1 = used[0], used[-1]
    if "--show" in sys.argv:
        for y, b in enumerate(rows):
            n = rows[y - 1] if y else 0
            n |= (rows[y + 1] if y + 1 < H else 0) | b << 1 | b >> 1
            print(f"{y:2} " + "".join("#" if b >> x & 1 else "+" if n >> x & 1 else "." for x in range(W)))
    out = [f"/* tools/make_cf_icon.py: our drawing, rows {y0}..{y1} of 64 x 58 */",
           f"\t.equ\tCF_Y0, {y0}", f"\t.equ\tCF_ROWS, {y1 - y0 + 1}", "\t.balign\t4", "cf_mask:"]
    out += [f"\t.long\t{b & 0xFFFFFFFF:#010x}, {b >> 32:#010x}" for b in rows[y0:y1 + 1]]
    Path(__file__).resolve().parents[1].joinpath("cc_profiles/ext/cf_icon.inc").write_text("\n".join(out) + "\n")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Table of Panel 10's 153 stock child widgets (live-view shooting panel), from the decoded 4.1 image (notes/30).
Writes notes/data/panel10_children.csv: index, class, id, rect, descriptor, and per class: image items (0x8003)
mode / count / image ids, digit widgets (0x8013) style / align, labels (0x8010) background / colour / font."""
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
B = 0x60021020
LIST = 0x601eb608
NAMES = {0x8003: "image", 0x8010: "label", 0x8013: "digits", 0x105: "group", 0xc001: "container"}


def main():
    d = (ROOT / "em5ii_4.1/00_0100_40300020.decoded.bin").read_bytes()
    out = ["index,class,kind,id,x,y,w,h,descriptor,detail"]
    for i in range(153):
        p = struct.unpack_from("<I", d, LIST - B + 4 * i)[0]
        if not (B <= p < B + len(d)):
            out.append(f"{i},,,,,,,,{p:#x},not a descriptor")
            continue
        q = p - B
        cls, cid, rp = struct.unpack_from("<HHI", d, q)
        rect = struct.unpack_from("<4h", d, rp - B) if B <= rp < B + len(d) else ("", "", "", "")
        detail = ""
        if cls == 0x8003:
            n, lp = d[q + 0x35], struct.unpack_from("<I", d, q + 0x38)[0]
            ids = [struct.unpack_from("<H", d, lp - B + 16 * k + 12)[0] for k in range(n)] if B <= lp < B + len(d) else []
            detail = f"mode {d[q + 0x34]} count {n} images " + " ".join(map(str, ids))
        elif cls == 0x8013:
            st, al = struct.unpack_from("<HH", d, q + 20)
            detail = f"style {st:#x} align {al}"
        elif cls == 0x8010:
            bg, col = struct.unpack_from("<II", d, q + 0x14)
            detail = f"background {bg} colour {col} font {struct.unpack_from('<H', d, q + 0x30)[0]}"
        out.append(f"{i},{cls:#x},{NAMES.get(cls, '')},{cid},{','.join(map(str, rect))},{p:#x},{detail}")
    path = ROOT / "notes/data/panel10_children.csv"
    path.write_text("\n".join(out) + "\n")
    print(f"{len(out) - 1} rows -> {path.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

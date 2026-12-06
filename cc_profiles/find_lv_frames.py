#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Find live-view frames (YCbCr 4:2:2, 3,840 B per row) in a memory scan from the camera.

The scan is a run of `file memdump` files covering consecutive addresses (notes/25 G), listed in
a command file such as firmware/lv_test_20261206/scan_cmds.txt. In an image, a byte and the byte
one row (3,840 B) later are vertically neighbouring pixels of the same channel, so they are close.
Each 3,840-B block is scored on a sample of its bytes; runs of image-like blocks are reported and
saved as full-pitch PNGs (1920 x rows), so the frame's own position in the row can be seen.
Standard library only.

    python -I cc_profiles/find_lv_frames.py --cmds firmware/lv_test_20261206/scan_cmds.txt --src D:\\ --png out/
"""
import argparse
import re
import sys
from pathlib import Path

PITCH = 3840


def load_scan(cmds: Path, src: Path) -> tuple[int, bytes]:
    parts, base, nxt = [], None, None
    for line in cmds.read_text().splitlines():
        m = re.match(r"file memdump (\S+) ([0-9a-f]+) (\d+)$", line.strip())
        if not m:
            continue
        name, addr, size = m.group(1), int(m.group(2), 16), int(m.group(3))
        if base is None:
            base = nxt = addr
        if addr != nxt:
            sys.exit(f"{name}: not contiguous (0x{addr:08x}, expected 0x{nxt:08x})")
        data = (src / name).read_bytes()
        if len(data) != size:
            sys.exit(f"{name}: {len(data)} B, expected {size}")
        parts.append(data)
        nxt = addr + size
    return base, b"".join(parts)


def image_like(mem: bytes, start: int, sample: int) -> bool:
    """A 3,840-B block whose bytes are close to those one row later and are not a plain fill."""
    a = mem[start : start + PITCH : sample]
    b = mem[start + PITCH : start + 2 * PITCH : sample]
    if len(b) < len(a):
        return False
    diff = sum(abs(x - y) for x, y in zip(a, b)) / len(a)
    return diff < 14 and len(set(a)) > 24


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--cmds", type=Path, required=True)
    ap.add_argument("--src", type=Path, required=True)
    ap.add_argument("--min-rows", type=int, default=200)
    ap.add_argument("--sample", type=int, default=6, help="score every n-th byte (even: luma/chroma mix)")
    ap.add_argument("--png", type=Path, help="save each run here as a 1920-wide PNG")
    a = ap.parse_args()

    base, mem = load_scan(a.cmds, a.src)
    print(f"scan 0x{base:08x}..0x{base + len(mem):08x} ({len(mem)} B)")
    nblk = len(mem) // PITCH - 1
    flags = [image_like(mem, k * PITCH, a.sample) for k in range(nblk)]
    found, start = [], None
    for k, v in enumerate(flags + [False]):
        if v and start is None:
            start = k
        elif not v and start is not None:
            if k - start >= a.min_rows:
                found.append((start * PITCH, k - start))
            start = None
    for off, rows in found:
        addr = base + off
        print(f"  0x{addr:08x}..0x{addr + rows * PITCH:08x}  {rows} rows of 3840 B")
    if a.png and found:
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        from osd_screenshot import write_png_rgba, yuyv_to_rgba
        a.png.mkdir(parents=True, exist_ok=True)
        for off, rows in found:
            h = min(rows, 1600)
            write_png_rgba(a.png / f"run_{base + off:08x}.png", PITCH // 2, h,
                           yuyv_to_rgba(mem[off : off + h * PITCH], PITCH // 2, h))
        print(f"PNGs in {a.png}")
    return 0 if found else 1


if __name__ == "__main__":
    sys.exit(main())

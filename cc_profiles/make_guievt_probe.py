#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Build the RAM-only GUI event probe image (notes/25 I): the flashed L6g main image plus
  1. the "mvr trace" debug-shell help string 0x6064a2bb kept as "mvr\\n" and evprobe
     (cc_profiles/build/shot/evprobe.bin) placed from 0x6064a2c0 (notes/28), and
  2. the GUI loop's event-filter call 0x60bb43dc (`call 0x60cec1d1,[d2,a2,a3],168`, 7 B)
     -> `jmp evprobe` + 2 nops (evprobe replays the call and returns to 0x60bb43e3).
Asserts the stock bytes, the single reference to the string's start, that the probe fits, and that
nothing else differs from L6g. Writes cc_profiles/build/shot/evprobe_image.bin; stage with
  python -I cc_profiles/make_ram_test_files.py --delta-base <L6g> --delta-target <evprobe_image.bin> \\
      --enable-last 0x60bb43dc --out cc_profiles/build/sd_ram_test_evp
RAM only: never makes a flashable file.
"""
import hashlib
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE = 0x60021020
L6G = ROOT / "cc_profiles/build/ladder/L6g/block0.decoded.bin"
STOCK = ROOT / "em5ii_4.1/00_0100_40300020.decoded.bin"
PROBE = ROOT / "cc_profiles/build/shot/evprobe.bin"
OUT = ROOT / "cc_profiles/build/shot/evprobe_image.bin"

STR, STR_LEN = 0x6064A2BB, 790
STR_HEAD = b"mvr trace debug commands"
KEEP = b"mvr\n\0"
CAVE = 0x6064A2C0
SITE = 0x60BB43DC
SITE_STOCK = bytes.fromhex("ddf57d1300b0a8")      # call 0x60cec1d1,[d2,a2,a3],168


def main():
    base = bytearray(L6G.read_bytes())
    stock = STOCK.read_bytes()
    probe = PROBE.read_bytes()
    o = lambda a: a - BASE
    end = STR + STR_LEN
    assert stock[o(STR):o(STR) + len(STR_HEAD)] == STR_HEAD and stock[o(end)] == 0 and 0 not in stock[o(STR):o(end)]
    assert base[o(STR):o(end) + 1] == stock[o(STR):o(end) + 1], "L6g already changed the string"
    assert stock.count(STR.to_bytes(4, "little")) == 1, "the string's start is referenced more than once"
    assert CAVE == STR + len(KEEP) and CAVE + len(probe) <= end, f"probe ends at {CAVE + len(probe):#x}"
    assert base[o(SITE):o(SITE) + 7] == SITE_STOCK == stock[o(SITE):o(SITE) + 7], "the event-filter call is not stock"

    tgt = bytearray(base)
    tgt[o(STR):o(STR) + len(KEEP)] = KEEP
    tgt[o(CAVE):o(CAVE) + len(probe)] = probe
    tgt[o(SITE):o(SITE) + 7] = bytes([0xDC]) + ((CAVE - SITE) & 0xFFFFFFFF).to_bytes(4, "little") + b"\xcb\xcb"
    diff = [i for i in range(len(base)) if base[i] != tgt[i]]
    allowed = [(o(STR), o(end)), (o(SITE), o(SITE) + 7)]
    assert all(any(lo <= i < hi for lo, hi in allowed) for i in diff), "bytes changed outside the two places"
    OUT.write_bytes(tgt)
    print(f"L6g    sha256 {hashlib.sha256(base).hexdigest()[:16]}")
    print(f"target sha256 {hashlib.sha256(tgt).hexdigest()[:16]} -> {OUT.relative_to(ROOT)}")
    print(f"changed {len(diff)} B: prefix + {len(probe)} B probe at {CAVE:#x}; {SITE:#x} -> jmp {CAVE:#x} + 2 nops")
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Build the RAM test 1 image (notes/27 §6a): the flashed L6g main image plus
  1. the "mvr extif" debug-shell help string 0x6064a676 kept as "mvr\\n" and shot_try + shot_bmp
     (cc_profiles/build/shot/cave.bin, build_shot.sh) placed from 0x6064a680, and
  2. hls_exit 0x603f8158: `jmp AP_POST` (0x605f63d0) -> `jmp shot_try`.
Asserts the stock bytes at both places, that nothing else differs from L6g, and that the code ends
inside the old string. Writes cc_profiles/build/shot/ram_test1.bin, then stage it with
  python -I cc_profiles/make_ram_test_files.py --delta-base <L6g> --delta-target <ram_test1.bin> \\
      --enable-last 0x603f8158 --out cc_profiles/build/sd_ram_test_shot
RAM only: never makes a flashable file.
"""
import hashlib
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE = 0x60021020
L6G = ROOT / "cc_profiles/build/ladder/L6g/block0.decoded.bin"
STOCK = ROOT / "em5ii_4.1/00_0100_40300020.decoded.bin"
CAVE_BIN = ROOT / "cc_profiles/build/shot/cave.bin"
CAVE_SYM = ROOT / "cc_profiles/build/shot/cave.sym"
OUT = ROOT / "cc_profiles/build/shot/ram_test1.bin"

STR = 0x6064A676                      # "mvr extif debug commands\n..." (1,429 B, sec2), notes/28
STR_END = 0x6064AC0B                  # its NUL
STR_HEAD = b"mvr extif debug commands"
PRINT_SITE_IMM = STR                  # referenced once, at its start, by a print call (notes/28)
KEEP = b"mvr\n\0"
CAVE = 0x6064A680
HLS_EXIT = 0x603F8158
AP_POST = 0x605F63D0


def jmp32(src, dst):
    return bytes([0xDC]) + ((dst - src) & 0xFFFFFFFF).to_bytes(4, "little")


def main():
    base = bytearray(L6G.read_bytes())
    stock = STOCK.read_bytes()
    cave = CAVE_BIN.read_bytes()
    sym = {l.split()[2]: int(l.split()[0], 16) for l in CAVE_SYM.read_text().splitlines() if len(l.split()) == 3}
    o = lambda a: a - BASE

    assert stock[o(STR):o(STR) + len(STR_HEAD)] == STR_HEAD, "not the stock mvr extif help string"
    assert base[o(STR):o(STR_END) + 1] == stock[o(STR):o(STR_END) + 1], "L6g already changed the string"
    assert stock[o(STR_END)] == 0 and 0 not in stock[o(STR):o(STR_END)], "string length changed"
    assert sym["shot_try"] == CAVE, "shot_try is not first in cave.bin"
    assert CAVE + len(cave) <= STR_END, f"cave code ends at {CAVE + len(cave):#x}, past the string"
    assert base[o(HLS_EXIT):o(HLS_EXIT) + 5] == jmp32(HLS_EXIT, AP_POST), "hls_exit is not jmp AP_POST (L6g)"
    imm = PRINT_SITE_IMM.to_bytes(4, "little")
    assert stock.count(imm) == 1, "the string's start is referenced more than once in the image"

    tgt = bytearray(base)
    tgt[o(STR):o(STR) + len(KEEP)] = KEEP
    tgt[o(CAVE):o(CAVE) + len(cave)] = cave
    tgt[o(HLS_EXIT):o(HLS_EXIT) + 5] = jmp32(HLS_EXIT, sym["shot_try"])

    diff = [i for i in range(len(base)) if base[i] != tgt[i]]
    allowed = [(o(STR), o(STR_END)), (o(HLS_EXIT), o(HLS_EXIT) + 5)]
    stray = [i for i in diff if not any(lo <= i < hi for lo, hi in allowed)]
    assert not stray, f"bytes changed outside the two places: {[hex(BASE + i) for i in stray[:5]]}"
    OUT.write_bytes(tgt)
    print(f"L6g     sha256 {hashlib.sha256(base).hexdigest()[:16]}…")
    print(f"target  sha256 {hashlib.sha256(tgt).hexdigest()[:16]}…  -> {OUT.relative_to(ROOT)}")
    print(f"changed {len(diff)} B: string prefix + {len(cave)} B cave at {CAVE:#x} (ends {CAVE + len(cave):#x}, "
          f"string NUL {STR_END:#x}); hls_exit {HLS_EXIT:#x} -> jmp {sym['shot_try']:#x}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

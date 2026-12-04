#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""patch_ram_test.py — U_SHELL commands + read-back check for the Track E
PATCH.BIN loader RAM test (notes/22). Never flashes anything.

  --commands       print the memdump read-back commands (run AFTER the half-press)
  --verify DIR     compare dumps copied off the card with the expected image:
                   Caduceus Tier 2 + the dead apply loop in the sec2 tail
"""
import argparse
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from make_ram_test_files import SLICES  # noqa: E402  (23 Caduceus windows)

BASE = 0x60021020
APPLY = (0x6068F790, 0x6068F800)
# Extra window: the apply loop's 512-B sector (must still hold the loader's copy)
WINDOWS = [(vma, n) for *_x, vma, n, _r in SLICES] + [(0x6068F600, 512)]
BSS = (0xA1C18A00, 512, "QZ")      # latch 0xa1c18afb, pack_ptr 0xa1c18afc


def name(i: int) -> str:
    return "Q" + "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"[i]


def commands():
    cmds = [f"file memdump {name(i)} {vma + 0x40000000:08x} {n}" for i, (vma, n) in enumerate(WINDOWS)]
    cmds.append(f"file memdump {BSS[2]} {BSS[0]:08x} {BSS[1]}")
    for c in cmds:
        assert len(c) <= 30, c
    return cmds


def main() -> int:
    root = Path(__file__).resolve().parents[1]
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--commands", action="store_true")
    ap.add_argument("--verify", type=Path)
    ap.add_argument("--patched", type=Path, default=root / "cc_profiles/build/00_0100_40300020.cc.patched.bin")
    ap.add_argument("--loader", type=Path, default=root / "cc_profiles/build/00_0100_40300020.loader.patched.bin")
    a = ap.parse_args()
    if a.commands:
        print("\n".join(commands()))
    if not a.verify:
        return 0

    exp = bytearray(a.patched.read_bytes())
    ldr = a.loader.read_bytes()
    exp[APPLY[0] - BASE:APPLY[1] - BASE] = ldr[APPLY[0] - BASE:APPLY[1] - BASE]
    ok = True
    for i, (vma, n) in enumerate(WINDOWS):
        p = a.verify / name(i)
        if not p.exists():
            print(f"  [MISS] {p.name} ({vma:#x})"); ok = False; continue
        got, want, old = p.read_bytes()[:n], bytes(exp[vma - BASE:vma - BASE + n]), ldr[vma - BASE:vma - BASE + n]
        if got == want:
            print(f"  [PASS] {p.name} {vma:#x}+{n}: matches Caduceus image")
        else:
            d = [j for j in range(min(len(got), n)) if got[j] != want[j]]
            state = "still loader/stock" if got == old else f"{len(d)} B differ, first +{d[0]:#x}" if d else "short"
            print(f"  [FAIL] {p.name} {vma:#x}+{n}: {state}"); ok = False
    z = a.verify / BSS[2]
    if z.exists():
        b = z.read_bytes()
        latch, ptr = b[0xFB], struct.unpack_from("<I", b, 0xFC)[0]
        good = latch == 1 and ptr != 0
        ok &= good
        print(f"  [{'PASS' if good else 'FAIL'}] {z.name}: hls latch={latch} pack_ptr={ptr:#010x}")
    else:
        print(f"  [MISS] {z.name}"); ok = False
    print("ALL PASS — loader installed Caduceus from PATCH.BIN" if ok else "FAILURES — see above")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())

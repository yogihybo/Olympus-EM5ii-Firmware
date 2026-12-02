#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""make_ram_test_files.py — stage the SD-card files for zero-flash RAM-only
on-device testing (cc_profiles/ON_DEVICE_TEST_PLAN.md Stages 1–3).

Outputs into cc_profiles/build/sd_ram_test/ (gitignored — contains PEN-F bytes
inside R_BLOB.BIN). Never flashes anything.

Why 512-byte-aligned slices?
  In E-M5 II 4.1, `file memload` (sub_6058a4f7 @ 0x6058a60a) rounds lengths up
  to whole 512-byte sectors (`(len + 511) / 512`) and transfers full sectors
  into ADR. Each R_*.BIN below is a 512-byte-aligned slice of our verified
  patched image where ONLY the intended patch bytes differ from stock.
"""
import argparse
import shutil
import sys
from pathlib import Path

BASE = 0x60021020

# (filename, aligned_vma_start, byte_len, expected_changed_byte_count_range)
SLICES = [
    ("R_BLOB.BIN", 0x603F8000, 2048, (1, 1100)),  # sec1 tail @ +0x128 (1100 B)
    ("R_HLS.BIN",  0x606CD400,  512, (1,    7)),  # HLS Wait_Event hook @ +0xa8 (7 B)
    ("R_JTAB.BIN", 0x6062CA00,  512, (1,    4)),  # CC chroma jump-table slot @ +0x1e0 (4 B)
    ("R_SEL.BIN",  0x604DF200,  512, (1,    9)),  # 12-sector selector hook @ +0xb6 (9 B)
]


def main() -> int:
    root = Path(__file__).resolve().parents[1]
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--stock", type=Path,
                    default=root / "em5ii_4.1/00_0100_40300020.decoded.bin")
    ap.add_argument("--patched", type=Path,
                    default=root / "cc_profiles/build/00_0100_40300020.cc.patched.bin")
    ap.add_argument("--pack", type=Path,
                    default=root / "cc_profiles/build/PROFILES.BIN")
    ap.add_argument("--out", type=Path,
                    default=root / "cc_profiles/build/sd_ram_test")
    a = ap.parse_args()

    stock = a.stock.read_bytes()
    patched = a.patched.read_bytes()
    assert len(stock) == len(patched), "stock/patched size mismatch"

    (a.out / "PARAMDT").mkdir(parents=True, exist_ok=True)
    (a.out / "E118MOD").mkdir(parents=True, exist_ok=True)

    # Stage 1: Wi-Fi U_SHELL enable CSV (0xF971 = 1)
    csv_path = a.out / "PARAMDT/CP000001.CSV"
    csv_path.write_text("Wifi shell,0xF971,1,1\r\n", encoding="ascii")

    # Stage 3b: SD profile pack
    shutil.copy2(a.pack, a.out / "E118MOD/PROFILES.BIN")

    # Stage 3a–3d: 512-byte-aligned memload slices
    print(f"Staging RAM-only SD test files into {a.out}:")
    print(f"  PARAMDT/CP000001.CSV      (23 B) -> enables U_SHELL (F971=1)")
    print(f"  E118MOD/PROFILES.BIN      ({a.pack.stat().st_size} B)")
    for name, vma, size, (lo, hi) in SLICES:
        assert (vma & 0x1FF) == 0 and (size & 0x1FF) == 0
        off = vma - BASE
        s_blk = stock[off:off + size]
        p_blk = patched[off:off + size]
        diffs = [i for i in range(size) if s_blk[i] != p_blk[i]]
        assert lo <= len(diffs) <= hi, f"{name}: unexpected diff count {len(diffs)}"
        (a.out / name).write_bytes(p_blk)
        unc = (vma & 0x1FFFFFFF) | 0xA0000000
        print(f"  {name:<24} ({size:4d} B) -> file memload {name} {unc:08x} {size}"
              f"  ({len(diffs)} B changed @ +{diffs[0]:#x}..+{diffs[-1]:#x})")
    return 0


if __name__ == "__main__":
    sys.exit(main())

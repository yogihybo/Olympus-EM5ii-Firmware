#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""make_ram_test_files.py — stage SD-card files for zero-flash RAM-only
on-device testing (cc_profiles/ON_DEVICE_TEST_PLAN.md Stages 1–3), and verify
live Stage-2/3a `file memdump` outputs against stock / expected slices.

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
import struct
import sys
from pathlib import Path

BASE = 0x60021020

# (r_filename, d_filename, aligned_vma_start, byte_len, expected_changed_range)
SLICES = [
    ("R_BLOB.BIN", "D_BLOB.BIN", 0x603F8000, 2048, (1, 1100)),  # sec1 tail @ +0x128 (1100 B)
    ("R_HLS.BIN",  "D_HLS.BIN",  0x606CD400,  512, (1,    7)),  # HLS Wait_Event hook @ +0xa8 (7 B)
    ("R_JTAB.BIN", "D_JTAB.BIN", 0x6062CA00,  512, (1,    4)),  # CC chroma jtab slot @ +0x1e0 (4 B)
    ("R_SEL.BIN",  "D_SEL.BIN",  0x604DF200,  512, (1,    9)),  # 12-sector selector hook @ +0xb6 (9 B)
]


def verify_dumps(dump_dir: Path, stock: bytes, patched: bytes, pack: bytes) -> int:
    ok = True
    print(f"Verifying live camera dumps in {dump_dir}:")

    for r_name, d_name, vma, size, _rng in SLICES:
        p = dump_dir / d_name
        if not p.exists():
            print(f"  [MISS] {d_name} not found")
            ok = False
            continue
        got = p.read_bytes()
        off = vma - BASE
        exp = stock[off:off + size]
        if len(got) < size:
            print(f"  [FAIL] {d_name}: length {len(got)} < expected {size}")
            ok = False
        elif got[:size] != exp:
            diffs = [i for i in range(size) if got[i] != exp[i]]
            print(f"  [FAIL] {d_name}: {len(diffs)} bytes differ from stock "
                  f"(first @ +{diffs[0]:#x}: live={got[diffs[0]]:#04x} stock={exp[diffs[0]]:#04x})")
            ok = False
        else:
            print(f"  [PASS] {d_name}: all {size} B ({vma:#x}..{vma+size:#x}) match stock verbatim")

    # Stage 2 D_BSS.BIN (0xa1c18af0)
    bss_p = dump_dir / "D_BSS.BIN"
    if bss_p.exists():
        b = bss_p.read_bytes()
        sec_mask = b[8]
        latch = b[0x0b]
        pack_ptr = struct.unpack_from("<I", b, 0x0c)[0]
        bss_ok = (latch == 0 and pack_ptr == 0)
        ok &= bss_ok
        tag = "PASS" if bss_ok else "FAIL"
        print(f"  [{tag}] D_BSS.BIN: latch(0xa1c18afb)={latch:#04x}, "
              f"pack_ptr(0xa1c18afc)={pack_ptr:#010x}  [info: sec_mask(0xa1c18af8)={sec_mask:#04x}]")
    else:
        print("  [MISS] D_BSS.BIN not found")
        ok = False

    # Optional Stage 3a readback V_BLOB.BIN vs R_BLOB.BIN
    vblob_p = dump_dir / "V_BLOB.BIN"
    if vblob_p.exists():
        got = vblob_p.read_bytes()
        off = 0x603F8000 - BASE
        exp = patched[off:off + 2048]
        match = len(got) >= 2048 and got[:2048] == exp
        ok &= match
        print(f"  [{'PASS' if match else 'FAIL'}] V_BLOB.BIN (Stage 3a): "
              f"{'matches R_BLOB.BIN byte-for-byte' if match else 'MISMATCH vs R_BLOB.BIN'}")

    # Optional Stage 3b readback V_BSS1.BIN & V_PACK.BIN
    vbss_p = dump_dir / "V_BSS1.BIN"
    if vbss_p.exists():
        b = vbss_p.read_bytes()
        latch = b[0x0b]
        pack_ptr = struct.unpack_from("<I", b, 0x0c)[0]
        in_mid = 0xA15D1800 <= pack_ptr <= 0xA15DC540
        v_ok = (latch == 1 and pack_ptr != 0)
        ok &= v_ok
        print(f"  [{'PASS' if v_ok else 'FAIL'}] V_BSS1.BIN (Stage 3b): latch={latch}, "
              f"pack_ptr={pack_ptr:#010x} ({'in scheap_phyalloc mid-pool' if in_mid else 'outside expected mid-pool'})")

    vpack_p = dump_dir / "V_PACK.BIN"
    if vpack_p.exists():
        got = vpack_p.read_bytes()
        match = len(got) >= len(pack) and got[:len(pack)] == pack
        ok &= match
        print(f"  [{'PASS' if match else 'FAIL'}] V_PACK.BIN (Stage 3b): "
              f"{'matches PROFILES.BIN byte-for-byte' if match else 'MISMATCH vs PROFILES.BIN'}")

    return 0 if ok else 1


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
    ap.add_argument("--verify-dumps", type=Path,
                    help="verify Stage-2/3a/3b memdump files in this directory instead of generating")
    a = ap.parse_args()

    stock = a.stock.read_bytes()
    patched = a.patched.read_bytes()
    pack = a.pack.read_bytes()
    assert len(stock) == len(patched), "stock/patched size mismatch"

    if a.verify_dumps:
        return verify_dumps(a.verify_dumps, stock, patched, pack)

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
    print(f"  E118MOD/PROFILES.BIN      ({len(pack)} B)")
    for r_name, _d_name, vma, size, (lo, hi) in SLICES:
        assert (vma & 0x1FF) == 0 and (size & 0x1FF) == 0
        off = vma - BASE
        s_blk = stock[off:off + size]
        p_blk = patched[off:off + size]
        diffs = [i for i in range(size) if s_blk[i] != p_blk[i]]
        assert lo <= len(diffs) <= hi, f"{r_name}: unexpected diff count {len(diffs)}"
        (a.out / r_name).write_bytes(p_blk)
        unc = (vma & 0x1FFFFFFF) | 0xA0000000
        print(f"  {r_name:<24} ({size:4d} B) -> file memload {r_name} {unc:08x} {size}"
              f"  ({len(diffs)} B changed @ +{diffs[0]:#x}..+{diffs[-1]:#x})")
    return 0


if __name__ == "__main__":
    sys.exit(main())

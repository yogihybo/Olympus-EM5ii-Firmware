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

# (r_filename, short_r, d_filename, short_d, aligned_vma_start, byte_len, expected_changed_range)
SLICES = [
    # Plugin layer (.plug) in the sec1->sec2 gap: load BEFORE R_BLOB, whose hls_hook now exits via pl_post
    ("R_PLG.BIN",  "RY", "D_PLG.BIN",  "DY", 0x60404000, 1024, (1, 992)),  # gap claim @ +0x10 (.plug, notes/22)
    # Boot-loaded targets of the flashed design (notes/23): load these BEFORE the site slices
    ("R_POOL.BIN", "RU", "D_POOL.BIN", "DU", 0x6068F600,  512, (1,  31)),  # sec2 tail @ +0x190: pool_gate_hook
    ("R_STB3.BIN", "RV", "D_STB3.BIN", "DV", 0x605F6200,  512, (1, 219)),  # avm help string @ +0xeb: "avm\n"+NUL, 7 stubs @ +0xf0
    ("R_STB2.BIN", "RD", "D_STB2.BIN", "DD", 0x603B9E00,  512, (1,  31)),  # api help string @ +0x7c: "api\n"+NUL, nr_get stub @ +0x84
    ("R_BLOB.BIN", "RB", "D_BLOB.BIN", "B", 0x603F8000, 2048, (1, 1752)),  # sec1 tail @ +0x128
    ("R_PENF.BIN", "RP", "D_PENF.BIN", "P", 0x601D6C00, 1024, (1,  940)),  # sec0 tail @ +0x54 (592 B PEN-F builder + bw + pool)
    ("R_T1.BIN",   "RT", "D_T1.BIN",   "T", 0x60A5F200, 1536, (1, 1104)),  # sec3 tail @ +0x1b0 (Tier 1 gamma/tone/split)
    ("R_HLS.BIN",  "RH", "D_HLS.BIN",  "H", 0x606CD400,  512, (1,    7)),  # HLS Wait_Event hook @ +0xa8 (7 B)
    ("R_JTAB.BIN", "RJ", "D_JTAB.BIN", "J", 0x6062CA00,  512, (1,    4)),  # CC chroma jtab slot @ +0x1e0 (4 B)
    ("R_SEL.BIN",  "RS", "D_SEL.BIN",  "S", 0x604DF200,  512, (1,    9)),  # 12-sector selector hook @ +0xb6 (9 B)
    ("R_WB.BIN",   "RW", "D_WB.BIN",   "W", 0x604E3A00,  512, (1,   13)),  # WB A-B/G-M (+0x5d, 6 B) + CC WB bypass (+0x1d6, 7 B)
    ("R_MTX.BIN",  "RM", "D_MTX.BIN",  "M", 0x604E0200,  512, (1,   10)),  # 3x3 matrix (+0x104, 5 B) + tone LUT (+0x16d, 5 B)
    ("R_GAM.BIN",  "RG", "D_GAM.BIN",  "G", 0x604DE000,  512, (1,    5)),  # gamma_select hook @ +0x5f (5 B)
    # Tier 2: EXIF look name, OSD GetString look name, Hardware Film Grain
    ("R_T2.BIN",   "R2", "D_T2.BIN",   "D2", 0x60FE2200, 1536, (1, 1536)), # sec4 tail @ +0x000 (Tier 2 EXIF/OSD/Wheel/Grain/Bloom)
    ("R_T5.BIN",   "R5", "D_T5.BIN",   "D5", 0x61123E00,  512, (1,  352)), # sec5 tail @ +0x0a0 (Tier 2b B&W Mono mixer + Grain NR)
    ("R_EX.BIN",   "RX", "D_EX.BIN",   "DX", 0x60537C00,  512, (1,    7)), # EXIF ImageDescription/UserComment hook @ +0x1e4 (7 B)
    ("R_OS.BIN",   "RO", "D_OS.BIN",   "DO", 0x60BC5600,  512, (1,    6)), # OSD GetString look-name hook @ +0x1e0 (6 B)
    ("R_WH.BIN",   "RK", "D_WH.BIN",   "DK", 0x60C77400,  512, (1,    6)), # Screen 129 Color Creator wheel label hook @ +0x156 (6 B)
    ("R_GA.BIN",   "RA", "D_GA.BIN",   "DA", 0x604AE600,  512, (1,    8)), # Grain 0x8001 tile alloc hook @ +0x133 (8 B)
    ("R_GW.BIN",   "RL", "D_GW.BIN",   "DL", 0x604AD600,  512, (1,    8)), # Grain worklist hook @ +0x005 (8 B)
    ("R_GS.BIN",   "RE", "D_GS.BIN",   "DE", 0x604E3400,  512, (1,    8)), # Grain combiner selector hook @ +0x1d3 (8 B)
    ("R_GC.BIN",   "RC", "D_GC.BIN",   "DC", 0x604D2400,  512, (1,    8)), # Combiner 36 Film gain + 11/12 Bloom/Halation/Clarity hook @ +0x006 (8 B)
    ("R_JI.BIN",   "RI", "D_JI.BIN",   "DI", 0x604A9E00,  512, (1,    9)), # Job ctor job[12] promote + Hue/Vivid & SoftFocus 0x80 @ +0x1f7 (9 B)
    ("R_RM.BIN",   "RQ", "D_RM.BIN",   "DQ", 0x604AB000,  512, (1,    8)), # REQ header mode keeper (REQ[8..9]=0 for mode 9) @ +0x138 (8 B)
    ("R_W2.BIN",   "R4", "D_W2.BIN",   "D4", 0x604AD800,  512, (1,    8)), # Block 2 composable Grain+SoftFocus worklist hook @ +0x1b7 (8 B)
    ("R_NR.BIN",   "RN", "D_NR.BIN",   "DN", 0x6023FA00,  512, (1,    7)), # Grain-aware Noise Filter override hook @ +0x130 (7 B)
    ("R_PM.BIN",   "R1", "D_PM.BIN",   "D1", 0x60520A00,  512, (1,    8)), # SDRAM pool mode selector (mode 9 -> 196 MB Art pool) @ +0x134 (8 B)
]


def _pick(dump_dir: Path, *names: str) -> Path | None:
    for n in names:
        p = dump_dir / n
        if p.exists():
            return p
    return None


def verify_dumps(dump_dir: Path, stock: bytes, patched: bytes, pack: bytes) -> int:
    ok = True
    print(f"Verifying live camera dumps in {dump_dir}:")

    for _r, _sr, d_name, s_d, vma, size, _rng in SLICES:
        p = _pick(dump_dir, d_name, s_d)
        if p is None:
            print(f"  [MISS] {d_name} / {s_d} not found")
            ok = False
            continue
        got = p.read_bytes()
        off = vma - BASE
        exp = stock[off:off + size]
        if len(got) < size:
            print(f"  [FAIL] {p.name}: length {len(got)} < expected {size}")
            ok = False
        elif got[:size] != exp:
            diffs = [i for i in range(size) if got[i] != exp[i]]
            print(f"  [FAIL] {p.name}: {len(diffs)} bytes differ from stock "
                  f"(first @ +{diffs[0]:#x}: live={got[diffs[0]]:#04x} stock={exp[diffs[0]]:#04x})")
            ok = False
        else:
            print(f"  [PASS] {p.name}: all {size} B ({vma:#x}..{vma+size:#x}) match stock verbatim")

    # Stage 2 D_BSS.BIN / Z (0xa1c18af0)
    bss_p = _pick(dump_dir, "D_BSS.BIN", "Z")
    if bss_p is not None:
        b = bss_p.read_bytes()
        sec_mask = b[8]
        latch = b[0x0b]
        pack_ptr = struct.unpack_from("<I", b, 0x0c)[0]
        bss_ok = (latch == 0 and pack_ptr == 0)
        ok &= bss_ok
        tag = "PASS" if bss_ok else "FAIL"
        print(f"  [{tag}] {bss_p.name}: latch(0xa1c18afb)={latch:#04x}, "
              f"pack_ptr(0xa1c18afc)={pack_ptr:#010x}  [info: sec_mask(0xa1c18af8)={sec_mask:#04x}]")
    else:
        print("  [MISS] D_BSS.BIN / Z not found")
        ok = False

    # Optional Stage 3a readback V_BLOB.BIN / VB vs R_BLOB.BIN
    vblob_p = _pick(dump_dir, "V_BLOB.BIN", "VB")
    if vblob_p is not None:
        got = vblob_p.read_bytes()
        off = 0x603F8000 - BASE
        exp = patched[off:off + 2048]
        match = len(got) >= 2048 and got[:2048] == exp
        ok &= match
        print(f"  [{'PASS' if match else 'FAIL'}] {vblob_p.name} (Stage 3a): "
              f"{'matches R_BLOB.BIN byte-for-byte' if match else 'MISMATCH vs R_BLOB.BIN'}")

    # Optional Stage 3b readback V_BSS1.BIN / VZ & V_PACK.BIN / VP
    vbss_p = _pick(dump_dir, "V_BSS1.BIN", "VZ")
    if vbss_p is not None:
        b = vbss_p.read_bytes()
        latch = b[0x0b]
        pack_ptr = struct.unpack_from("<I", b, 0x0c)[0]
        # Large pool (4096 B) or mid-pool (2048 B)
        in_pool = (0xA140E800 <= pack_ptr <= 0xA14BB400) or (0xA15D1800 <= pack_ptr <= 0xA15DC540)
        v_ok = (latch == 1 and pack_ptr != 0)
        ok &= v_ok
        print(f"  [{'PASS' if v_ok else 'FAIL'}] {vbss_p.name} (Stage 3b): latch={latch}, "
              f"pack_ptr={pack_ptr:#010x} ({'in scheap_phyalloc pool' if in_pool else 'outside expected pool'})")

    vpack_p = _pick(dump_dir, "V_PACK.BIN", "VP")
    if vpack_p is not None:
        got = vpack_p.read_bytes()
        match = len(got) >= len(pack) and got[:len(pack)] == pack
        ok &= match
        print(f"  [{'PASS' if match else 'FAIL'}] {vpack_p.name} (Stage 3b): "
              f"{'matches LOOKS.BIN byte-for-byte' if match else 'MISMATCH vs LOOKS.BIN'}")

    return 0 if ok else 1


def stage_delta(a) -> int:
    """Stage only the 512-B blocks where TARGET differs from BASE (what the camera already runs),
    as Q1, Q2, ... in load order: every block that only holds new code first, the block holding
    --enable-last (the jump into it) last, so nothing can jump into a half-loaded region."""
    base, tgt = a.delta_base.read_bytes(), a.delta_target.read_bytes()
    assert len(base) == len(tgt)
    blocks = sorted({(BASE + i) & ~0x1FF for i in range(len(base)) if base[i] != tgt[i]})
    assert blocks, "images are identical"
    if a.enable_last is not None:
        last = a.enable_last & ~0x1FF
        assert last in blocks, f"{a.enable_last:#x} is not in a changed block"
        blocks = [b for b in blocks if b != last] + [last]
    out = a.out
    out.mkdir(parents=True, exist_ok=True)
    print(f"Delta RAM test: {len(blocks)} block(s) of 512 B, {a.delta_base.name} -> {a.delta_target.name}")
    for n, vma in enumerate(blocks, 1):
        off = vma - BASE
        d = [i for i in range(512) if base[off + i] != tgt[off + i]]
        name = f"Q{n}"
        (out / name).write_bytes(tgt[off:off + 512])
        (out / f"V{n}").write_bytes(base[off:off + 512])     # expected memdump BEFORE the load
        unc = (vma & 0x1FFFFFFF) | 0xA0000000
        print(f"  {name}: file memdump D{n} {vma:x} 512   (expect == base)")
        print(f"      file memload {name} {unc:08x} 512   ({len(d)} B change @ {vma + d[0]:#x}..{vma + d[-1]:#x})")
    return 0


def main() -> int:
    root = Path(__file__).resolve().parents[1]
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--stock", type=Path,
                    default=root / "em5ii_4.1/00_0100_40300020.decoded.bin")
    ap.add_argument("--patched", type=Path,
                    default=root / "cc_profiles/build/00_0100_40300020.cc.patched.bin")
    ap.add_argument("--looks", type=Path,
                    default=root / "caduceus-ep7/releases/v0.36.1/card/EP7MOD/LOOKS.BIN")
    ap.add_argument("--out", type=Path,
                    default=root / "cc_profiles/build/sd_ram_test")
    ap.add_argument("--plugin", type=Path, default=root / "plugin/build/PLUGIN.BIN",
                    help="optional E-M5 II plugin (notes/22); staged as E118MOD/PLUGIN.BIN if present")
    ap.add_argument("--delta-base", type=Path,
                    help="delta mode: the image the camera already runs (e.g. the flashed ladder step)")
    ap.add_argument("--delta-target", type=Path, help="delta mode: the image to reach in RAM")
    ap.add_argument("--enable-last", type=lambda x: int(x, 0),
                    help="delta mode: address whose 512-B block is loaded LAST (the jump that enables new code)")
    ap.add_argument("--verify-dumps", type=Path,
                    help="verify Stage-2/3a/3b memdump files in this directory instead of generating")
    a = ap.parse_args()

    if a.delta_base or a.delta_target:
        return stage_delta(a)
    stock = a.stock.read_bytes()
    patched = a.patched.read_bytes()
    looks = a.looks.read_bytes()
    assert len(stock) == len(patched), "stock/patched size mismatch"

    if a.verify_dumps:
        return verify_dumps(a.verify_dumps, stock, patched, looks)

    (a.out / "PARAMDT").mkdir(parents=True, exist_ok=True)
    (a.out / "E118MOD").mkdir(parents=True, exist_ok=True)

    # Stage 1: Wi-Fi U_SHELL enable CSV (0xF971 = 1)
    csv_path = a.out / "PARAMDT/CP000001.CSV"
    csv_path.write_text("Wifi shell,0xF971,1,1\r\n", encoding="ascii")

    # Stage 3b: Official Caduceus LOOKS.BIN (unmodified!)
    shutil.copy2(a.looks, a.out / "E118MOD/LOOKS.BIN")
    if a.plugin and a.plugin.exists():
        shutil.copy2(a.plugin, a.out / "E118MOD/PLUGIN.BIN")
        print(f"  E118MOD/PLUGIN.BIN        ({a.plugin.stat().st_size} B, E-M5 II plugin layer test)")

    # Stage 3a–3d: 512-byte-aligned memload slices
    print(f"Staging RAM-only SD test files into {a.out}:")
    print(f"  PARAMDT/CP000001.CSV      (23 B) -> enables U_SHELL (F971=1)")
    print(f"  E118MOD/LOOKS.BIN         ({len(looks)} B, Caduceus v0.36.1 Standard 1.3)")
    for r_name, short_r, _d, _sd, vma, size, (lo, hi) in SLICES:
        assert (vma & 0x1FF) == 0 and (size & 0x1FF) == 0
        off = vma - BASE
        s_blk = stock[off:off + size]
        p_blk = patched[off:off + size]
        diffs = [i for i in range(size) if s_blk[i] != p_blk[i]]
        assert lo <= len(diffs) <= hi, f"{r_name}: unexpected diff count {len(diffs)}"
        (a.out / r_name).write_bytes(p_blk)
        (a.out / short_r).write_bytes(p_blk)
        unc = (vma & 0x1FFFFFFF) | 0xA0000000
        print(f"  {r_name:<12} / {short_r:<3} ({size:4d} B) -> file memload {short_r} {unc:08x} {size}"
              f"  ({len(diffs)} B changed @ +{diffs[0]:#x}..+{diffs[-1]:#x})")
    return 0


if __name__ == "__main__":
    sys.exit(main())

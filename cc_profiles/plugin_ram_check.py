#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""plugin_ram_check.py — U_SHELL read-back commands + checker for the E-M5 II
plugin-layer RAM test (notes/22). Reads only; never flashes or writes the card.

  --commands     print the memdump commands to run AFTER the half-press
  --dumps DIR    check the dumps copied off the card (e.g. D:\\)

Dumps: ZZ = .bss window with latch/pack_ptr; I and 0 = the two scheap_phyalloc
pools LOOKS.BIN has landed in on earlier live runs (notes/19, make_ram_test_files).
"""
import argparse
import json
import struct
import sys
from pathlib import Path

BSS = ("ZZ", 0xA1C18A00, 512)                       # latch @+0xfb, pack_ptr @+0xfc
POOLS = [("I", 0xA140E800, 0xA14BB400 - 0xA140E800),  # large tier (seen: 0xa148cd40)
         ("0", 0xA15D1800, 0xA15DC540 - 0xA15D1800)]  # mid tier   (seen: 0xa15d2880)
E11T, E11K, RAN1 = 0x54313145, 0x4B313145, 0x314E4152
RAN_OFF = 0x74


def commands():
    out = [f"file memdump {BSS[0]} {BSS[1]:08x} {BSS[2]}"]
    out += [f"file memdump {n} {a:08x} {ln}" for n, a, ln in POOLS]
    for c in out:
        assert len(c) <= 30, c
    return out


def main() -> int:
    root = Path(__file__).resolve().parents[1]
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--commands", action="store_true")
    ap.add_argument("--dumps", type=Path)
    ap.add_argument("--manifest", type=Path, default=root / "cc_profiles/build/manifest.json")
    ap.add_argument("--plugin", type=Path, default=root / "plugin/build/PLUGIN.BIN")
    a = ap.parse_args()
    if a.commands:
        print("\n".join(commands()))
    if not a.dumps:
        return 0

    pl_api = int(json.loads(a.manifest.read_text())["symbols"]["pl_api"], 16)
    plugin = a.plugin.read_bytes()
    mem = []
    for name, base, ln in [BSS] + POOLS:
        p = a.dumps / name
        if p.exists():
            mem.append((base, p.read_bytes()[:ln]))
        else:
            print(f"  [MISS] dump {name} ({base:#x})")

    def rd(addr: int, n: int):
        for base, data in mem:
            if base <= addr and addr + n <= base + len(data):
                return data[addr - base:addr - base + n]
        return None

    ok = True

    def chk(name, cond, detail=""):
        nonlocal ok
        ok &= bool(cond)
        print(f"  [{'PASS' if cond else 'FAIL'}] {name}{'  ' + detail if detail else ''}")

    b = rd(0xA1C18AFB, 5)
    if b is None:
        print("ALL CHECKS SKIPPED: no ZZ dump"); return 1
    latch, P = b[0], struct.unpack_from("<I", b, 1)[0]
    chk("LOOKS.BIN loaded (port latch = 1, pack_ptr set)", latch == 1 and P != 0, f"latch={latch} P={P:#010x}")
    st = rd(P + 8160, 12)
    chk("P state readable from a pool dump", st is not None, f"P+8160 @ {P + 8160:#x}")
    if st is None:
        print("FAILURES — P outside dumped pools; dump P+8160 directly"); return 1
    t, B, k = struct.unpack("<3I", st)
    chk("plugin load attempted (P+8160 = 'E11T')", t == E11T, f"{t:#010x}")
    chk("plugin accepted (P+8168 = 'E11K')", k == E11K, f"{k:#010x}")
    hdr = rd(B, 32)
    chk("B holds PLUGIN.BIN (header matches the file)", hdr == plugin[:32], f"B={B:#010x}")
    res = rd(B + RAN_OFF, 16)
    if res is None:
        chk("plugin result readable", False, f"B+{RAN_OFF:#x} outside dumps")
    else:
        ran, pic, api, abi = struct.unpack("<4I", res)
        chk("plugin init ran on the camera (B+0x74 = 'RAN1')", ran == RAN1, f"{ran:#010x}")
        chk("api_prop_get returned live PictureMode", pic < 64, f"PictureMode={pic} (9 = Color Creator)")
        chk("plugin saw pl_api and ABI word 0x00020001", api == pl_api and abi == 0x00020001,
            f"api={api:#010x} abi={abi:#010x}")
    print("ALL PASS — plugin layer ran live on the E-M5 II" if ok else "FAILURES — see above")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())

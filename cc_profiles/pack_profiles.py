#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""pack_profiles.py — build C:\\E118MOD\\PROFILES.BIN from profiles.json.

Pure data only: no MN103 assembler and no PEN-F binary required.

Binary format (little-endian, 4-byte aligned, <= 2048 B):
  +0   magic[4]   b"CCPK"
  +4   crc32      u32  zlib CRC-32 of bytes [8 .. total_size)
  +8   version    u8   1
  +9   reserved   u8   0
  +10  n_prof     u16  1..30 (indexed by ucColorCreatorHue = 0..n_prof-1)
  +12  total_size u32  16 + 16 * n_prof
  +16  records[n_prof], 16 bytes each:
         +0  sat[12]  12 signed bytes (-5..+5)
         +12 flags    u8  bit0 = active (0 -> stock Color Creator)
         +13 rsv[3]   0
"""
import argparse
import json
import struct
import sys
import zlib
from pathlib import Path

MAGIC = b"CCPK"
VERSION = 1
HDR_SIZE = 16
REC_SIZE = 16
MAX_SLOTS = 30
MAX_BYTES = 2048


def build_pack(doc) -> bytes:
    entries = doc["profiles"] if isinstance(doc, dict) else doc
    if not entries:
        raise ValueError("profiles list is empty")
    by_slot = {}
    for p in entries:
        slot = int(p["slot"])
        if not 0 <= slot < MAX_SLOTS:
            raise ValueError(f"slot {slot} out of range 0..{MAX_SLOTS - 1}")
        if slot in by_slot:
            raise ValueError(f"duplicate slot {slot}")
        sat = p.get("saturation", [0] * 12)
        if len(sat) != 12 or any(not isinstance(v, int) or not -5 <= v <= 5 for v in sat):
            raise ValueError(f"slot {slot}: saturation must be 12 ints in -5..5")
        active = bool(p.get("active", True))
        by_slot[slot] = (sat, active, p.get("name", f"slot-{slot}"))

    n_prof = max(by_slot) + 1
    total_size = HDR_SIZE + REC_SIZE * n_prof
    if total_size > MAX_BYTES:
        raise ValueError(f"pack {total_size} B exceeds {MAX_BYTES} B")

    body = bytearray()
    body += struct.pack("<BBHI", VERSION, 0, n_prof, total_size)
    for slot in range(n_prof):
        if slot in by_slot:
            sat, active, _name = by_slot[slot]
            flags = 1 if active else 0
        else:
            sat, flags = [0] * 12, 0
        body += struct.pack("<12bBBBB", *sat, flags, 0, 0, 0)

    crc = zlib.crc32(body) & 0xFFFFFFFF
    blob = MAGIC + struct.pack("<I", crc) + bytes(body)
    assert len(blob) == total_size
    return blob


def parse_pack(blob: bytes) -> dict:
    if len(blob) < HDR_SIZE + REC_SIZE or len(blob) > MAX_BYTES:
        raise ValueError(f"bad size {len(blob)}")
    if blob[0:4] != MAGIC:
        raise ValueError(f"bad magic {blob[0:4]!r}")
    crc_hdr = struct.unpack_from("<I", blob, 4)[0]
    crc_got = zlib.crc32(blob[8:]) & 0xFFFFFFFF
    if crc_hdr != crc_got:
        raise ValueError(f"CRC mismatch {crc_got:#010x} != {crc_hdr:#010x}")
    ver, _rsv, n_prof, total_size = struct.unpack_from("<BBHI", blob, 8)
    if ver != VERSION or not (1 <= n_prof <= MAX_SLOTS) or total_size != len(blob):
        raise ValueError(f"bad header ver={ver} n={n_prof} total={total_size}")
    if total_size != HDR_SIZE + REC_SIZE * n_prof:
        raise ValueError("size/count mismatch")
    recs = []
    for i in range(n_prof):
        off = HDR_SIZE + i * REC_SIZE
        sat = list(struct.unpack_from("<12b", blob, off))
        flags = blob[off + 12]
        recs.append({"slot": i, "active": bool(flags & 1), "flags": flags, "saturation": sat})
    return {"version": ver, "n_prof": n_prof, "crc32": crc_hdr, "records": recs}


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--in", dest="inp", type=Path,
                    default=Path(__file__).resolve().parent / "profiles.json")
    ap.add_argument("--out", type=Path,
                    default=Path(__file__).resolve().parent / "build/PROFILES.BIN")
    a = ap.parse_args()

    doc = json.loads(a.inp.read_text(encoding="utf-8"))
    blob = build_pack(doc)
    info = parse_pack(blob)
    a.out.parent.mkdir(parents=True, exist_ok=True)
    a.out.write_bytes(blob)

    print(f"wrote {a.out}: {len(blob)} B, {info['n_prof']} slots, crc {info['crc32']:#010x}")
    for r in info["records"]:
        st = "ACTIVE" if r["active"] else "stock "
        print(f"  slot {r['slot']:2d} [{st}] sat={r['saturation']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

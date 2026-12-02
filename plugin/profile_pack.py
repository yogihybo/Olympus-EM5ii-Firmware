#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""profile_pack.py - the SD-editable COLOR profile pack format (notes/15).

The pack is appended to PLUGIN.BIN right after the plugin's `pack` symbol. The
plugin's init() writes (Bc + pack) into the two stubs; the stubs then walk the
pack at runtime. Everything in the pack is position-independent: records carry no
absolute pointers, only the fixed-stride table the stubs index.

Layout (little-endian), all offsets relative to the pack base:
  +0  magic   b"PCPK"              (4)
  +4  version u8 = 1               (1)
  +5  reserved u8 = 0              (1)
  +6  n_prof  u16                  (2)
  +8  records[n_prof], 64 bytes each:
        +0   carrier  u32   picture-mode value the color stub matches (d1)
        +4   label_id u16   UI string id the relabel stub matches
        +6   flags    u16   bit0 = active (reserved; informational)
        +8   sat      16B   12 signed saturation bytes (-5..5) + 4 pad -> builder a1
        +24  name     40B   UTF-16LE, NUL-terminated (<=19 chars) -> relabel a0

Changing profiles = editing profiles.json and re-running the packer. The plugin
machine code is never reassembled.
"""
import json
import struct
from pathlib import Path

MAGIC = b"PCPK"
VERSION = 1
REC_SIZE = 64
# record field offsets (must match color_plugin.s REC_*)
REC_CARRIER = 0
REC_LABEL = 4
REC_FLAGS = 6
REC_SAT = 8               # 16 bytes: 12 signed sat + pad
REC_NAME = 24             # UTF-16LE name
NAME_BYTES = 40           # 19 UTF-16LE chars + NUL terminator
HDR_SIZE = 8
MAX_PROFILES = 64         # keep the pack well under the 16 KiB buffer B


def _record(p):
    name = p["name"]
    enc = name.encode("utf-16-le")
    if len(enc) + 2 > NAME_BYTES:
        raise ValueError(f"profile name {name!r} too long "
                         f"({len(enc)//2} chars; max {NAME_BYTES//2 - 1})")
    carrier = int(p["carrier"])
    label = int(p["label_id"])
    if not 0 <= carrier <= 0xFFFFFFFF:
        raise ValueError(f"carrier {carrier} out of u32 range ({name!r})")
    if not 0 <= label <= 0xFFFF:
        raise ValueError(f"label_id {label} out of u16 range ({name!r})")
    sat = p["saturation"]
    if len(sat) != 12 or any(not isinstance(v, int) or not -5 <= v <= 5 for v in sat):
        raise ValueError(f"saturation must be twelve ints -5..5 ({name!r})")
    flags = 1  # active
    rec = struct.pack("<IHH", carrier, label, flags)
    rec += struct.pack("<12b", *sat) + b"\0" * 4       # sat padded to 16
    rec += enc.ljust(NAME_BYTES, b"\0")[:NAME_BYTES]   # name, NUL-padded
    assert len(rec) == REC_SIZE, len(rec)
    return rec


def build_pack(profiles):
    """profiles: list of {name, carrier, label_id, saturation[12]} -> pack bytes."""
    if not 1 <= len(profiles) <= MAX_PROFILES:
        raise ValueError(f"need 1..{MAX_PROFILES} profiles, got {len(profiles)}")
    # distinct carriers and label ids (a duplicate would make the first win silently)
    for key in ("carrier", "label_id"):
        seen = {}
        for p in profiles:
            v = int(p[key])
            if v in seen:
                raise ValueError(f"duplicate {key} {v}: {seen[v]!r} and {p['name']!r}")
            seen[v] = p["name"]
    hdr = MAGIC + struct.pack("<BBH", VERSION, 0, len(profiles))
    return hdr + b"".join(_record(p) for p in profiles)


def load_profiles(path):
    doc = json.loads(Path(path).read_text(encoding="utf-8"))
    profiles = doc["profiles"] if isinstance(doc, dict) else doc
    return profiles


def parse_pack(buf, off=0):
    """Inverse of build_pack, for the install-safety harness / inspection."""
    if buf[off:off + 4] != MAGIC:
        raise ValueError("bad pack magic")
    ver, _rsv, n = struct.unpack_from("<BBH", buf, off + 4)
    out = []
    for i in range(n):
        b = off + HDR_SIZE + i * REC_SIZE
        carrier, label, flags = struct.unpack_from("<IHH", buf, b)
        sat = list(struct.unpack_from("<12b", buf, b + 8))
        raw = buf[b + 24:b + 24 + NAME_BYTES]
        name = raw.decode("utf-16-le", "replace").split("\x00")[0]
        out.append(dict(index=i, rec_off=HDR_SIZE + i * REC_SIZE, carrier=carrier,
                        label_id=label, flags=flags, saturation=sat, name=name))
    return dict(version=ver, n=n, profiles=out)


if __name__ == "__main__":
    import sys
    profs = load_profiles(sys.argv[1] if len(sys.argv) > 1 else "plugin/profiles.json")
    pack = build_pack(profs)
    info = parse_pack(pack)
    print(f"pack: {len(pack)} bytes, {info['n']} profiles")
    for p in info["profiles"]:
        print(f"  [{p['index']}] carrier={p['carrier']:<6} label={p['label_id']:<4} "
              f"sat={p['saturation']}  name={p['name']!r}")

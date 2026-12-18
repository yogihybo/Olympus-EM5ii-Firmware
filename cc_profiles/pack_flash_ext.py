#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Pack a 0-based MN10300 ELF (--emit-relocs) into an E11X flash extension blob.

Reads R_MN10300_32 (type 1) relocations from the ELF, appends a u16 offset table,
fills in the 32-byte header (used_size, reloc_off, reloc_cnt, crc32), and writes
the 16 KiB padded binary plus a JSON metadata summary.
"""
import argparse, json, struct, subprocess, zlib

MAX_SZ = 16384


def parse_relocs(elf_path, readelf_bin):
    out = subprocess.check_output([readelf_bin, "-r", elf_path], text=True)
    relocs = []
    for line in out.splitlines():
        parts = line.split()
        if len(parts) >= 3 and parts[2] == "R_MN10300_32":
            off = int(parts[0], 16)
            relocs.append(off)
    return sorted(set(relocs))


def parse_symbols(elf_path, nm_bin):
    out = subprocess.check_output([nm_bin, elf_path], text=True)
    syms = {}
    for line in out.splitlines():
        parts = line.split()
        if len(parts) == 3:
            syms[parts[2]] = int(parts[0], 16)
    return syms


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--elf", required=True)
    ap.add_argument("--bin", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--meta", required=True)
    ap.add_argument("--readelf", default=r"C:\msys64\opt\mn10300\bin\mn10300-elf-readelf.exe")
    ap.add_argument("--nm", default=r"C:\msys64\opt\mn10300\bin\mn10300-elf-nm.exe")
    a = ap.parse_args()

    raw = bytearray(open(a.bin, "rb").read())
    assert len(raw) >= 32 and raw[0:4] == b"E11X", "bad E11X header"

    relocs = parse_relocs(a.elf, a.readelf)
    syms = parse_symbols(a.elf, a.nm)

    # Align reloc table to 2 bytes
    if len(raw) & 1:
        raw.append(0)
    reloc_off = len(raw)
    for r in relocs:
        assert r <= MAX_SZ - 4, f"reloc 0x{r:x} out of range"
        raw.extend(struct.pack("<H", r))
    used_size = len(raw)
    assert used_size <= MAX_SZ, f"blob too large: {used_size} > {MAX_SZ}"

    # Fill header: +4 used_size, +8 reloc_off, +10 reloc_cnt, +12 crc32([16..used_size))
    struct.pack_into("<IHH", raw, 4, used_size, reloc_off, len(relocs))
    crc = zlib.crc32(raw[16:used_size]) & 0xFFFFFFFF
    struct.pack_into("<I", raw, 12, crc)

    # Pad to 16 KiB with 0xFF (matches erased NAND)
    padded = bytes(raw) + b"\xFF" * (MAX_SZ - used_size)
    open(a.out, "wb").write(padded)
    open(a.meta, "w").write(json.dumps({
        "used_size": used_size,
        "reloc_off": reloc_off,
        "reloc_cnt": len(relocs),
        "relocs": [hex(r) for r in relocs],
        "crc32": f"0x{crc:08x}",
        "symbols": {k: hex(v) for k, v in syms.items()},
    }, indent=2) + "\n")
    print(f"packed {a.out}: used={used_size} B, relocs={len(relocs)}, crc=0x{crc:08x}")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Pack a 0-based MN10300 ELF (--emit-relocs) into an E11X flash extension blob.

Reads the ELF's relocations, appends a u16 table of the words to move with the blob,
fills in the 32-byte header (used_size, reloc_off, reloc_cnt, crc32), and writes
the padded binary (--size, 16 KiB; at most 32 KiB, as an offset has 15 bits) plus a JSON metadata summary.
"""
import argparse, json, struct, subprocess, zlib

MAX_SZ = 16384
SHN_UNDEF, SHN_ABS = 0, 0xFFF1
R_NONE, R_32, R_16, R_8, R_PCREL32, R_PCREL16, R_PCREL8, R_24, R_ALIGN = 0, 1, 2, 3, 4, 5, 6, 9, 34  # R_MN10300_*


def parse_relocs(elf_path):
    """The words that depend on where the blob lands, as table entries (offset | kind << 15).

    Symbols inside the blob have a section; stock addresses (--defsym) are SHN_ABS and stay put:
      32-bit absolute  -> blob symbol   kind 0, += B
      32-bit absolute  -> stock symbol  nothing
      32-bit PC-rel.   -> stock symbol  kind 1, -= B (call / jmp out of the blob)
      any PC-relative  -> blob symbol   nothing
    Anything else (a 16-bit field holding a blob address, a short branch to stock) can't work: error.
    """
    e = open(elf_path, "rb").read()
    assert e[:6] == b"\x7fELF\x01\x01", "not a 32-bit LE ELF"
    shoff, = struct.unpack_from("<I", e, 32)
    shentsize, shnum = struct.unpack_from("<HH", e, 46)
    sh = [struct.unpack_from("<10I", e, shoff + i * shentsize) for i in range(shnum)]
    out = {}
    for _name, typ, _fl, _addr, off, size, link, info, _al, _ent in sh:
        if typ == 9:
            raise SystemExit("SHT_REL section: RELA expected")
        if typ != 4 or not sh[info][2] & 2:  # RELA for an allocated section
            continue
        symoff = sh[link][4]
        for o in range(off, off + size, 12):
            r_off, r_info, add = struct.unpack_from("<IIi", e, o)
            kind, (val, shndx) = r_info & 0xFF, (struct.unpack_from("<I", e, symoff + 16 * (r_info >> 8) + 4)[0],
                                                 struct.unpack_from("<H", e, symoff + 16 * (r_info >> 8) + 14)[0])
            if kind in (R_NONE, R_ALIGN):
                continue
            where = f"reloc type {kind} at 0x{r_off:x} (symbol value 0x{val:x} + {add})"
            if shndx == SHN_UNDEF:
                raise SystemExit(f"undefined symbol: {where}")
            stock = shndx == SHN_ABS
            if kind == R_32:
                if not stock:
                    out[r_off] = 0
            elif kind == R_PCREL32:
                if stock:
                    assert val >= 0x60000000, f"PC-relative to a constant: {where}"
                    out[r_off] = 1
            elif kind in (R_PCREL16, R_PCREL8):
                if stock:
                    raise SystemExit(f"short branch out of the blob: {where}")
            elif not (stock and kind in (R_16, R_8, R_24)):
                raise SystemExit(f"can't relocate: {where}")
    return sorted(out.items())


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
    ap.add_argument("--nm", default=r"C:\msys64\opt\mn10300\bin\mn10300-elf-nm.exe")
    ap.add_argument("--size", type=int, default=16384)
    ap.add_argument("--magic", default="E11X")
    a = ap.parse_args()
    global MAX_SZ
    MAX_SZ = a.size
    assert MAX_SZ <= 32768 and not MAX_SZ % 2048

    raw = bytearray(open(a.bin, "rb").read())
    assert len(raw) >= 32 and raw[0:4] == a.magic.encode(), "bad header"

    relocs = parse_relocs(a.elf)
    syms = parse_symbols(a.elf, a.nm)

    # Align reloc table to 2 bytes
    if len(raw) & 1:
        raw.append(0)
    reloc_off = len(raw)
    for r, kind in relocs:
        assert r <= MAX_SZ - 4, f"reloc 0x{r:x} out of range"
        raw.extend(struct.pack("<H", r | kind << 15))
    used_size = len(raw)
    assert used_size <= MAX_SZ, f"blob too large: {used_size} > {MAX_SZ}"

    # Fill header: +4 used_size, +8 reloc_off, +10 reloc_cnt, +12 crc32([16..used_size))
    struct.pack_into("<IHH", raw, 4, used_size, reloc_off, len(relocs))
    crc = zlib.crc32(raw[16:used_size]) & 0xFFFFFFFF
    struct.pack_into("<I", raw, 12, crc)

    # Pad with 0xFF (matches erased NAND)
    padded = bytes(raw) + b"\xFF" * (MAX_SZ - used_size)
    open(a.out, "wb").write(padded)
    open(a.meta, "w").write(json.dumps({
        "used_size": used_size,
        "reloc_off": reloc_off,
        "reloc_cnt": len(relocs),
        "relocs": [hex(r) for r, k in relocs if not k],
        "relocs_to_stock": [hex(r) for r, k in relocs if k],
        "crc32": f"0x{crc:08x}",
        "symbols": {k: hex(v) for k, v in syms.items()},
    }, indent=2) + "\n")
    print(f"packed {a.out}: used={used_size} B, relocs={len(relocs)}, crc=0x{crc:08x}")


if __name__ == "__main__":
    main()

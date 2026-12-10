#!/usr/bin/env python3
"""pack.py - wrap a raw plugin code binary into a PLUGIN.BIN that the E-M5 II
(0x1180, fw 4.1) Caduceus-port plugin layer accepts (cc_profiles/cc_stub.s
`.plug`, notes/22; ABI v2 per notes/35 §4). Layout follows upstream
caduceus-ep7 docs/PLUGINS.md §2, with the E-M5 II magic and firmware id.

Header (little-endian, 64 B — replaces ABI v1's 32 B header):
  +0  magic "E118"
  +4  CRC-32 (zlib) of [8..size)
  +8  u16 abi = 2, u16 flags = 0     (loader compares the word to 0x00000002)
  +12 fwid = 0x11800401              (body 0x1180 / fw 4.1)
  +16 u32 size (== file size)
  +20 u32 code_offset (first plugin code; 0 = file start + 64)
  +24 u32 handler_count (<= 16)
  +28 u32 handler_table_off (12-B entries {u32 event, u32 fn, u32 flags};
      fn = file offset, validated into [64, size))
  +32 u32 init (file offset of init; validated into [64, size))
  +36..63 reserved, 0

The code blob is linked at 0x40 (plugin.ld) so each label equals its file
offset; build.sh extracts init/plug_table/plug_table_end from the ELF and
passes them here. Runs the loader's own checks on the result as a self-test.
"""
import argparse
import struct
import sys
import zlib

MAGIC = b"E118"
FWID = 0x11800401
ABI = 2
HDR = 64
MINSZ = HDR + 4         # header + at least one code word
MAXSZ = 8192            # loader buffer: scheap_phyalloc(8192)
MAX_HANDLERS = 16


def check(blob: bytes) -> bool:
    """Mirror of pl_load_plugin's ABI-v2 header checks."""
    size = len(blob)
    if not (MINSZ <= size <= MAXSZ):
        return False
    if blob[0:4] != MAGIC:
        return False
    if struct.unpack_from("<I", blob, 8)[0] != ABI:          # abi 2, flags 0
        return False
    if struct.unpack_from("<I", blob, 12)[0] != FWID:
        return False
    if struct.unpack_from("<I", blob, 16)[0] != size:
        return False
    if (zlib.crc32(blob[8:]) & 0xFFFFFFFF) != struct.unpack_from("<I", blob, 4)[0]:
        return False
    init = struct.unpack_from("<I", blob, 32)[0]
    count = struct.unpack_from("<I", blob, 24)[0]
    table_off = struct.unpack_from("<I", blob, 28)[0]
    if not 64 <= init < size:
        return False
    if count > MAX_HANDLERS:
        return False
    if not 64 <= table_off or table_off + 12 * count > size:
        return False
    for i in range(count):                        # every entry fn in [64, size)
        fn = struct.unpack_from("<I", blob, table_off + 12 * i + 4)[0]
        if not 64 <= fn < size:
            return False
    return True


def make(code: bytes, init_off: int, count: int, table_off: int, code_offset: int = HDR) -> bytes:
    size = HDR + len(code)
    if size < MINSZ:
        sys.exit("pack: code too small")
    if size > MAXSZ:
        sys.exit(f"pack: too big ({size} > {MAXSZ})")
    if not 64 <= init_off < size:
        sys.exit(f"pack: init offset {init_off} outside [64, {size})")
    if count > MAX_HANDLERS:
        sys.exit(f"pack: handler count {count} > {MAX_HANDLERS}")
    if not 64 <= table_off or table_off + 12 * count > size:
        sys.exit(f"pack: handler table [{table_off}, +{12 * count}) outside the file")
    hdr = bytearray(HDR)
    hdr[0:4] = MAGIC
    struct.pack_into("<HH", hdr, 8, ABI, 0)
    struct.pack_into("<I", hdr, 12, FWID)
    struct.pack_into("<I", hdr, 16, size)
    struct.pack_into("<I", hdr, 20, code_offset)
    struct.pack_into("<I", hdr, 24, count)
    struct.pack_into("<I", hdr, 28, table_off)
    struct.pack_into("<I", hdr, 32, init_off)
    blob = bytearray(hdr) + code
    struct.pack_into("<I", blob, 4, zlib.crc32(bytes(blob[8:])) & 0xFFFFFFFF)
    return bytes(blob)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--code", required=True, help="raw plugin binary (objcopy -O binary, linked at 0x40)")
    ap.add_argument("--out", required=True)
    ap.add_argument("--init", type=lambda x: int(x, 0), required=True, help="file offset of init")
    ap.add_argument("--count", type=lambda x: int(x, 0), default=0, help="handler table entries")
    ap.add_argument("--table-off", type=lambda x: int(x, 0), default=64, help="handler table file offset")
    a = ap.parse_args()
    blob = make(open(a.code, "rb").read(), a.init, a.count, a.table_off)
    open(a.out, "wb").write(blob)
    ok = check(blob)
    print(f"wrote {a.out}: {len(blob)} bytes, crc {struct.unpack_from('<I', blob, 4)[0]:#010x}, fwid {FWID:#010x}")
    print(f"  abi 2, init {a.init:#x}, handlers {a.count} @ {a.table_off:#x}")
    print("loader self-check:", "PASS" if ok else "FAIL")
    return 0 if ok else 2


if __name__ == "__main__":
    sys.exit(main())

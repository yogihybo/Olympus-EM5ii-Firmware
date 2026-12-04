#!/usr/bin/env python3
"""pack.py - wrap a raw plugin code binary into a PLUGIN.BIN that the E-M5 II
(0x1180, fw 4.1) Caduceus-port plugin layer accepts (cc_profiles/cc_stub.s
`.plug`, notes/22). Layout follows upstream caduceus-ep7 docs/PLUGINS.md §2,
with the E-M5 II magic and firmware id.

Header (little-endian):
  +0  magic "E118"
  +4  CRC-32 (zlib) of [8..size)
  +8  u16 abi = 1, u16 flags = 0     (loader compares the word to 0x00000001)
  +12 fwid = 0x11800401               (body 0x1180 / fw 4.1)
  +16 u32 size (== file size)
  +20 8 bytes reserved, 0
  +28 hook word, 0 (reserved for later ABIs)
  +32 code (entry = init)

Runs the loader's own checks on the result as a self-test.
"""
import argparse
import struct
import sys
import zlib

MAGIC = b"E118"
FWID = 0x11800401
ABI = 1
HDR = 32
MINSZ = 34
MAXSZ = 8192          # loader buffer: scheap_phyalloc(8192)


def check(blob: bytes) -> bool:
    """Mirror of pl_load_plugin's header checks."""
    size = len(blob)
    return (
        MINSZ <= size <= MAXSZ
        and blob[0:4] == MAGIC
        and struct.unpack_from("<I", blob, 8)[0] == ABI       # abi 1, flags 0
        and struct.unpack_from("<I", blob, 12)[0] == FWID
        and struct.unpack_from("<I", blob, 16)[0] == size
        and (zlib.crc32(blob[8:]) & 0xFFFFFFFF) == struct.unpack_from("<I", blob, 4)[0]
    )


def make(code: bytes) -> bytes:
    size = HDR + len(code)
    if size < MINSZ:
        sys.exit("pack: code too small")
    if size > MAXSZ:
        sys.exit(f"pack: too big ({size} > {MAXSZ})")
    hdr = bytearray(HDR)
    hdr[0:4] = MAGIC
    struct.pack_into("<HH", hdr, 8, ABI, 0)
    struct.pack_into("<I", hdr, 12, FWID)
    struct.pack_into("<I", hdr, 16, size)
    blob = bytearray(hdr) + code
    struct.pack_into("<I", blob, 4, zlib.crc32(bytes(blob[8:])) & 0xFFFFFFFF)
    return bytes(blob)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--code", required=True, help="raw plugin binary (objcopy -O binary)")
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    blob = make(open(a.code, "rb").read())
    open(a.out, "wb").write(blob)
    ok = check(blob)
    print(f"wrote {a.out}: {len(blob)} bytes, crc {struct.unpack_from('<I', blob, 4)[0]:#010x}, fwid {FWID:#010x}")
    print("loader self-check:", "PASS" if ok else "FAIL")
    return 0 if ok else 2


if __name__ == "__main__":
    sys.exit(main())

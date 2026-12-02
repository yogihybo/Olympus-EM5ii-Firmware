#!/usr/bin/env python3
"""pack.py - wrap a raw plugin code binary into a PLUGIN.BIN the E-M5 II loader
(stub/hls_loader.s) accepts: 32-byte header + code, with the exact magic, fwid,
size and zlib CRC-32 the loader validates. Runs the loader's checks on the
result as a self-test.

Header (little-endian), matching the loader:
  +0  magic "E118"              (loader: *(B) == 0x38313145)
  +4  CRC-32 (zlib) of [8..size)
  +8  u16 abi=1, u16 flags
  +12 fwid = 0x11800401         (body 0x1180 / fw 4.1)
  +16 u32 size (== file size)
  +20 name (12 bytes, informational)
  +32 code (entry = init)
"""
import argparse, struct, zlib, sys

MAGIC = b"E118"
FWID  = 0x11800401
ABI   = 1
HDR   = 32
MAXSZ = 16384


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--code", required=True, help="raw plugin binary (objcopy -O binary)")
    ap.add_argument("--out", required=True)
    ap.add_argument("--name", default="RANTEST")
    a = ap.parse_args()

    code = open(a.code, "rb").read()
    size = HDR + len(code)
    if size <= HDR:
        sys.exit("pack: empty code")
    if size > MAXSZ:
        sys.exit(f"pack: too big ({size} > {MAXSZ})")

    hdr = bytearray(HDR)
    hdr[0:4] = MAGIC
    struct.pack_into("<I", hdr, 4, 0)                 # crc placeholder
    struct.pack_into("<HH", hdr, 8, ABI, 0)           # abi, flags
    struct.pack_into("<I", hdr, 12, FWID)
    struct.pack_into("<I", hdr, 16, size)
    hdr[20:32] = a.name.encode()[:12].ljust(12, b"\0")

    blob = bytearray(hdr) + code
    crc = zlib.crc32(bytes(blob[8:])) & 0xFFFFFFFF    # over [8..size)
    struct.pack_into("<I", blob, 4, crc)
    blob = bytes(blob)
    open(a.out, "wb").write(blob)

    # self-test == the loader's exact validation sequence
    ok = (
        blob[0:4] == MAGIC
        and struct.unpack_from("<I", blob, 12)[0] == FWID
        and struct.unpack_from("<I", blob, 16)[0] == size
        and (zlib.crc32(bytes(blob[8:])) & 0xFFFFFFFF) == struct.unpack_from("<I", blob, 4)[0]
        and HDR < size <= MAXSZ
    )
    print(f"wrote {a.out}: {size} bytes (code {len(code)}), crc {crc:#010x}, fwid {FWID:#010x}")
    print("loader self-check:", "PASS" if ok else "FAIL")
    return 0 if ok else 2


if __name__ == "__main__":
    sys.exit(main())

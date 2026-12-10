#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Extract decoded blocks from an Olympus OE container image.

Writes <out>/NN_KKKK_AAAAAAAA.decoded.bin for every block: NN the block
index, KKKK the kind value (u16le at header+20, e.g. 0x0100 -> "0100") and
AAAAAAA the payload address (u32le at header+8 plus the 32-byte header,
e.g. 0x40300000+0x20 -> "40300020") - the naming established in notes/01
(e.g. em5ii_4.1/00_0100_40300020.decoded.bin). Verified against all four
E-M5 II names in notes/01 and the PEN-F name expected by
cc_profiles/flash_ladder.py.

repack.parse() de-scrambles each block and verifies its sum32 checksum; the
whole container is then round-tripped through reconstruct() and must be
byte-identical before anything is written. Prints a block table (size, raw
container address, SHA-256). Writes extraction files only - it never touches
the source image and emits no update images.

Usage:
  python -I encode/extract.py --image firmware/OLY_E_118_4100_0000_0000.BIN \
      --out em5ii_4.1
"""
import argparse
import hashlib
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import repack  # noqa: E402


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--image", required=True, type=Path, help="original OLY_*.BIN")
    ap.add_argument("--out", required=True, type=Path, help="directory for the decoded blocks")
    a = ap.parse_args()

    data = a.image.read_bytes()
    blocks = repack.parse(data)
    if repack.reconstruct(blocks) != data:
        raise ValueError("round-trip of the original is NOT identical; aborting")
    print(f"{a.image.name}: {len(data):,} B, {len(blocks)} blocks, "
          f"all checksums valid, round-trip identical")

    a.out.mkdir(parents=True, exist_ok=True)
    for b in blocks:
        name = f"{b.index:02d}_{b.kind:04x}_{b.address + 32:08x}.decoded.bin"
        (a.out / name).write_bytes(b.payload)
        print(f"  {name}  {len(b.payload):>12,} B  "
              f"kind {b.kind:#06x}  block addr {b.address:#010x}  "
              f"sha256 {hashlib.sha256(b.payload).hexdigest()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

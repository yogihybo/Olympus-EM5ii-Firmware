#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Re-encode a patched decoded block back into a flashable Olympus OE container.

The container transform, additive sum32 checksum, and the replace-payload /
reconstruct operations are an independent minimal re-implementation of
oly_fw_analysis/tools/oly_container.py (Copyright 2026 fishku, Apache-2.0),
whose transform reference is credited to Altsoph and mx3 (CHDK thread 2471).
Vendored here with attribution so this repacker is self-contained.

This produces update-image BYTES. It does NOT flash anything. Flashing a bad
main image can hang the camera; recovery (OK-held boot from a card) depends on
the bootloader being intact and is NOT established by this tool. The update
contains only the four main components (no bootloader block), so a main-only
flash should not touch the bootloader -- verify the updater's erase scope
before relying on that. Review independently before ever flashing.
"""
import argparse
import hashlib
import struct
import sys
from array import array
from pathlib import Path

DECODE_ORDER = (1, 3, 0, 2, 6, 4, 7, 5, 11, 10, 9, 8, 13, 14, 12, 15)
INVERT = bytes(i ^ 0xFF for i in range(256))


def decode(data):
    if len(data) % 16:
        raise ValueError("payload not a multiple of 16")
    out = bytearray(len(data))
    for o, i in enumerate(DECODE_ORDER):
        out[o::16] = data[i::16].translate(INVERT)
    return bytes(out)


def encode(data):
    if len(data) % 16:
        raise ValueError("payload not a multiple of 16")
    out = bytearray(len(data))
    for i, o in enumerate(DECODE_ORDER):
        out[o::16] = data[i::16].translate(INVERT)
    return bytes(out)


def sum32(data):
    if len(data) % 4:
        raise ValueError("checksum data not a multiple of 4")
    w = array("I")
    w.frombytes(data)
    if sys.byteorder != "little":
        w.byteswap()
    return sum(w) & 0xFFFFFFFF


class Block:
    __slots__ = ("index", "offset", "header", "payload", "trailer")

    def __init__(self, index, offset, header, payload, trailer):
        self.index, self.offset = index, offset
        self.header, self.payload, self.trailer = header, payload, trailer

    @property
    def address(self):
        return struct.unpack_from("<I", self.header, 8)[0]

    @property
    def kind(self):
        return struct.unpack_from("<H", self.header, 20)[0]


def parse(data):
    blocks, offset, model = [], 0, None
    while offset < len(data):
        if len(data) - offset < 64:
            raise ValueError(f"truncated block at {offset:#x}")
        header = data[offset:offset + 32]
        if header[:2] != b"OE":
            raise ValueError(f"bad signature at {offset:#x}")
        if struct.unpack_from("<I", header, 20)[0] == 0:
            raise ValueError(f"unscrambled block at {offset:#x}")
        if model is None:
            model = header[2:4]
        elif model != header[2:4]:
            raise ValueError(f"mixed models at {offset:#x}")
        size = struct.unpack_from("<I", header, 12)[0]
        if not size or size % 16:
            raise ValueError(f"bad payload size at {offset:#x}")
        end = offset + size + 64
        if end > len(data):
            raise ValueError(f"payload exceeds image at {offset:#x}")
        trailer = data[end - 32:end]
        if header[:28] != trailer[:28]:
            raise ValueError(f"header/trailer mismatch at {offset:#x}")
        if header[28:32] != b"\0" * 4:
            raise ValueError(f"unexpected header checksum at {offset:#x}")
        payload = decode(data[offset + 32:end - 32])
        if (sum32(header) + sum32(payload) + sum32(trailer)) & 0xFFFFFFFF:
            raise ValueError(f"checksum mismatch at {offset:#x}")
        blocks.append(Block(len(blocks), offset, header, payload, trailer))
        offset = end
    return blocks


def replace_payload(block, payload):
    if len(payload) != len(block.payload) or len(payload) % 16:
        raise ValueError("replacement must preserve the aligned payload size")
    trailer = bytearray(block.trailer)
    trailer[28:32] = b"\0" * 4
    checksum = -(sum32(block.header) + sum32(payload) + sum32(trailer)) & 0xFFFFFFFF
    struct.pack_into("<I", trailer, 28, checksum)
    return Block(block.index, block.offset, block.header, bytes(payload), bytes(trailer))


def reconstruct(blocks):
    return b"".join(b.header + encode(b.payload) + b.trailer for b in blocks)


def sha(d):
    return hashlib.sha256(d).hexdigest()


def diff_spans(a, b):
    spans, i, n = [], 0, min(len(a), len(b))
    while i < n:
        if a[i] != b[i]:
            j = i
            while j < n and a[j] != b[j]:
                j += 1
            spans.append((i, j))
            i = j
        else:
            i += 1
    return spans


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--image", required=True, type=Path, help="original OLY_*.BIN")
    ap.add_argument("--patched", required=True, type=Path, help="patched decoded block payload")
    ap.add_argument("--block", type=int, default=0, help="block index to replace (default 0)")
    ap.add_argument("--out-main", type=Path, help="write a main-only (block N) update")
    ap.add_argument("--out-full", type=Path, help="write the full container update")
    ap.add_argument("--i-understand-brick-risk", action="store_true",
                    help="required to WRITE any update image")
    a = ap.parse_args()

    data = a.image.read_bytes()
    blocks = parse(data)
    if reconstruct(blocks) != data:
        raise ValueError("round-trip of the original is NOT identical; aborting")
    print(f"image {a.image.name}: {len(data):,} B, {len(blocks)} blocks, round-trip OK")
    for b in blocks:
        print(f"  block {b.index}: kind {b.kind:#06x} addr {b.address:#010x} "
              f"payload {len(b.payload):,} B")

    tgt = blocks[a.block]
    patched = a.patched.read_bytes()
    if len(patched) != len(tgt.payload):
        raise ValueError(f"patched size {len(patched)} != block {a.block} payload {len(tgt.payload)}")
    changed = sum(1 for x, y in zip(patched, tgt.payload) if x != y)
    print(f"block {a.block}: patched payload differs in {changed} of {len(patched):,} bytes "
          f"(unchanged={patched==tgt.payload})")

    new = replace_payload(tgt, patched)
    repl = list(blocks); repl[a.block] = new
    full = reconstruct(repl)
    main_only = reconstruct([new])

    # verify: outputs re-parse to our patched payload; original is untouched elsewhere
    assert parse(full)[a.block].payload == patched, "full re-parse mismatch"
    assert parse(main_only)[0].payload == patched, "main-only re-parse mismatch"
    enc_spans = diff_spans(full, data)
    blk_start, blk_end = tgt.offset, tgt.offset + 32 + len(tgt.payload) + 32
    localized = all(blk_start <= s and e <= blk_end for s, e in enc_spans)
    if enc_spans:
        lo = min(s for s, _ in enc_spans)
        hi = max(e for _, e in enc_spans)
        print(f"full vs original: {len(enc_spans)} changed spans, encoded range "
              f"[{lo:#x}..{hi:#x}]; localized to block {a.block} "
              f"[{blk_start:#x}..{blk_end:#x}]: {localized}")
    else:
        print("full vs original: no changed spans (patched payload identical to "
              "the original; trivially localized)")
    print(f"  checksum {tgt.trailer[-4:].hex()} -> {new.trailer[-4:].hex()}")
    assert localized, "changes escaped the target block!"

    print(f"\nmain-only update: {len(main_only):,} B  sha {sha(main_only)}")
    print(f"full   update:    {len(full):,} B  sha {sha(full)}")

    if a.out_main or a.out_full:
        if not a.i_understand_brick_risk:
            print("\nRefusing to write: pass --i-understand-brick-risk to emit an update image.")
            return 2
        if a.out_main:
            a.out_main.write_bytes(main_only); print(f"wrote {a.out_main}")
        if a.out_full:
            a.out_full.write_bytes(full); print(f"wrote {a.out_full}")
        print("\nThese are UPDATE IMAGES. Do not flash without confirming the SD name/folder,"
              "\nthe updater's erase scope (bootloader must be untouched), and a recovery path.")
    else:
        print("\n(no --out-main/--out-full given: verification only, nothing written)")
    return 0


if __name__ == "__main__":
    sys.exit(main())

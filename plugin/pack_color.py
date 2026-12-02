#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""pack_color.py - fill the COLOR plugin's reserved data from the owner's PEN-F
3.1 firmware and wrap it into a PLUGIN.BIN the E-M5 II loader accepts.

The PEN-F builder routine and its gain data are copyright Olympus/OM. They are
read from your own decoded PEN-F 3.1 main block at pack time, hash-checked, and
written into the plugin image locally. They are NOT committed to this repo.

Inputs:
  --code   raw plugin binary (objcopy -O binary of color.elf)
  --elf    color.elf (for the builder/gain_ptrs/gain_data/sat symbol offsets)
  --penf   decoded PEN-F 3.1 main block (penf_3.1/00_0100_403a0020.decoded.bin)
  --look   look.json ({"saturation":[12 ints -5..5]})
Fills: builder<-PEN-F[0x604f7272,0x604f746a); gain_ptrs<-relative offsets (init
relocates to B); gain_data<-PEN-F records; sat<-12 signed bytes padded to 16.
Then writes the 32-byte loader header (magic/crc/abi/fwid/size/name) and runs
the loader's exact validation as a self-test.
"""
import argparse
import hashlib
import json
import struct
import subprocess
import sys
import zlib
from pathlib import Path

BASE = 0x60021020                       # analysis base for both decoded mains
PENF_BUILDER = (0x604F7272, 0x604F746A)  # 504 bytes, self-contained (notes/12)
PENF_GAIN_POINTERS = 0x6062FEF8          # 12 pointers
GAINPTR_REF_OFF = 77                     # offset of the abs ref inside the builder
PENF_MAIN_SHA256 = "a2eb1d1f"            # decoded PEN-F 3.1 main starts with this (manifest)

MAGIC, FWID, ABI, HDR, MAXSZ = b"E118", 0x11800401, 1, 32, 16384
NM = "C:/msys64/opt/mn10300/bin/mn10300-elf-nm.exe"


def sym_offsets(elf):
    """name -> raw-binary offset (ELF address - 0x20, since .text links at 0x20)."""
    out = subprocess.run([NM, str(elf)], capture_output=True, text=True, check=True).stdout
    syms = {}
    for ln in out.splitlines():
        parts = ln.split()
        if len(parts) == 3:
            addr, _t, name = parts
            syms[name] = int(addr, 16)
    return {k: syms[k] - 0x20 for k in ("builder", "gain_ptrs", "gain_data", "sat") if k in syms}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--code", required=True, type=Path)
    ap.add_argument("--elf", required=True, type=Path)
    ap.add_argument("--penf", required=True, type=Path)
    ap.add_argument("--look", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--name", default="COLOR")
    a = ap.parse_args()

    penf = a.penf.read_bytes()
    dig = hashlib.sha256(penf).hexdigest()
    if not dig.startswith(PENF_MAIN_SHA256):
        sys.exit(f"pack_color: PEN-F main sha256 {dig[:8]} != expected {PENF_MAIN_SHA256}; "
                 f"wrong/undecoded PEN-F file")

    # --- extract the PEN-F parts ---
    builder = bytearray(penf[PENF_BUILDER[0] - BASE:PENF_BUILDER[1] - BASE])
    if len(builder) != 504:
        sys.exit(f"pack_color: builder is {len(builder)} bytes, expected 504")
    ref = struct.pack("<I", PENF_GAIN_POINTERS)
    if builder.count(ref) != 1 or builder.index(ref) != GAINPTR_REF_OFF:
        sys.exit(f"pack_color: builder gain-ptr ref not at offset {GAINPTR_REF_OFF} "
                 f"(count={builder.count(ref)}); PEN-F build mismatch")
    ptrs = struct.unpack_from("<12I", penf, PENF_GAIN_POINTERS - BASE)
    lo, hi = min(ptrs), max(ptrs) + 4
    gain_data = penf[lo - BASE:hi - BASE]
    if len(gain_data) != 40:
        sys.exit(f"pack_color: gain_data is {len(gain_data)} bytes, expected 40")
    rel_ptrs = struct.pack("<12I", *(p - lo for p in ptrs))   # init adds Bc+gain_data

    # --- look ---
    look = json.loads(a.look.read_text())
    sat = look["saturation"]
    if len(sat) != 12 or any(not isinstance(v, int) or not -5 <= v <= 5 for v in sat):
        sys.exit("pack_color: look saturation must be twelve integers from -5 to 5")
    sat_bytes = struct.pack("<12b", *sat) + b"\0" * 4        # padded to 16

    # --- fill the reserved regions ---
    code = bytearray(a.code.read_bytes())
    off = sym_offsets(a.elf)
    for need in ("builder", "gain_ptrs", "gain_data", "sat"):
        if need not in off:
            sys.exit(f"pack_color: symbol {need} missing from {a.elf}")

    def put(name, data):
        o = off[name]
        code[o:o + len(data)] = data

    put("builder", builder)
    put("gain_ptrs", rel_ptrs)
    put("gain_data", gain_data)
    put("sat", sat_bytes)

    # --- loader header ---
    size = HDR + len(code)
    if not (HDR < size <= MAXSZ):
        sys.exit(f"pack_color: size {size} out of (header, {MAXSZ}]")
    hdr = bytearray(HDR)
    hdr[0:4] = MAGIC
    struct.pack_into("<HH", hdr, 8, ABI, 0)
    struct.pack_into("<I", hdr, 12, FWID)
    struct.pack_into("<I", hdr, 16, size)
    hdr[20:32] = a.name.encode()[:12].ljust(12, b"\0")
    blob = bytearray(hdr) + code
    crc = zlib.crc32(bytes(blob[8:])) & 0xFFFFFFFF
    struct.pack_into("<I", blob, 4, crc)
    a.out.write_bytes(bytes(blob))

    ok = (blob[0:4] == MAGIC
          and struct.unpack_from("<I", blob, 12)[0] == FWID
          and struct.unpack_from("<I", blob, 16)[0] == size
          and (zlib.crc32(bytes(blob[8:])) & 0xFFFFFFFF) == struct.unpack_from("<I", blob, 4)[0]
          and HDR < size <= MAXSZ)
    print(f"wrote {a.out}: {size} B (code {len(code)}), crc {crc:#010x}")
    print(f"  builder 504 B, gain_data 40 B @ offsets {off}")
    print(f"  look {a.look.name}: saturation {sat}")
    print("loader self-check:", "PASS" if ok else "FAIL")
    return 0 if ok else 2


if __name__ == "__main__":
    sys.exit(main())

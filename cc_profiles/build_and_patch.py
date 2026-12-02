#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""build_and_patch.py — fill the PEN-F COLOR builder + statically relocated gain
tables into the assembled cc_stub blob, then splice the blob and the 3 static
hooks into a copy of the E-M5 II 4.1 decoded main block.

Does NOT produce a flashable update and does NOT flash a camera.
The PEN-F builder and gain data are copyright Olympus/OM, read from your local
decoded PEN-F 3.1 main block (hash-checked) and never committed to git.
"""
import argparse
import hashlib
import json
import struct
import sys
from pathlib import Path

BASE = 0x60021020
BLOB_BASE = 0x603F8128
TAIL_END = 0x603F8800

# Hook 1: HLS_EVENT `call appevent::Wait_Event,[d2,d3,a2,a3],0x54` (7 B)
HLS_HOOK = 0x606CD4A8
HLS_ORIG = bytes.fromhex("dd696dc0fff054")

# Hook 2: Color Creator chroma jump-table slot in sub_604da4d2 (4 B pointer)
CC_JTAB_SLOT = 0x6062CBE0
CC_JTAB_ORIG = struct.pack("<I", 0x604DA5B7)

# Hook 3: 12-sector picture-mode selector `mov (56,a2),d0; btst 0x64202e,d0` (9 B)
SEL_HOOK = 0x604DF2B6
SEL_ORIG = bytes.fromhex("f80238fcec2e206400")

# PEN-F 3.1 (decoded main block SHA-256 starts with a2eb1d1f)
PENF_SHA_PREFIX = "a2eb1d1f"
PENF_BUILDER = (0x604F7272, 0x604F746A)
PENF_GAIN_PTRS = 0x6062FEF8
GAINPTR_REF_OFF = 77

# E-M5 II COLOR table integrity check (matches em5ii-fw build_stage1.py)
COLOR_TABLE = 0x60620F14
COLOR_TABLE_SHA = "a33d64bdb78ac41ba24ccbff820380f563211a095ac08a12a7c37a51b5c00531"


def read_elf32_syms(path: Path) -> dict[str, int]:
    """Pure-Python ELF32 LE symbol reader (no external nm required)."""
    d = path.read_bytes()
    if d[:4] != b"\x7fELF" or d[4] != 1 or d[5] != 1:
        raise ValueError(f"{path}: not a 32-bit LE ELF")
    e_shoff = struct.unpack_from("<I", d, 32)[0]
    e_shentsize, e_shnum = struct.unpack_from("<HH", d, 46)
    shdrs = [struct.unpack_from("<10I", d, e_shoff + i * e_shentsize) for i in range(e_shnum)]
    syms = {}
    for sh in shdrs:
        sh_type, sh_off, sh_size, sh_link, sh_entsize = sh[1], sh[4], sh[5], sh[6], sh[9]
        if sh_type == 2:  # SHT_SYMTAB
            str_off, str_size = shdrs[sh_link][4], shdrs[sh_link][5]
            strtab = d[str_off:str_off + str_size]
            for pos in range(sh_off, sh_off + sh_size, sh_entsize):
                st_name, st_value = struct.unpack_from("<II", d, pos)
                end = strtab.find(b"\x00", st_name)
                name = strtab[st_name:end].decode("ascii", "replace")
                if name:
                    syms[name] = st_value
    return syms


def sha256(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def jmp_d32(src: int, dst: int, pad_to: int) -> bytes:
    rel = (dst - src) & 0xFFFFFFFF
    out = b"\xdc" + struct.pack("<I", rel) + b"\xcb" * (pad_to - 5)
    assert len(out) == pad_to
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--image", required=True, type=Path)
    ap.add_argument("--penf", required=True, type=Path)
    ap.add_argument("--elf", required=True, type=Path)
    ap.add_argument("--blob", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--manifest", type=Path)
    a = ap.parse_args()

    penf = a.penf.read_bytes()
    penf_sha = sha256(penf)
    if not penf_sha.startswith(PENF_SHA_PREFIX):
        sys.exit(f"PEN-F main sha256 {penf_sha[:8]} != expected {PENF_SHA_PREFIX}")

    syms = read_elf32_syms(a.elf)
    for need in ("hls_hook", "cc_chroma_hook", "cc_selector_hook",
                 "builder", "gain_ptrs", "gain_data", "blob_end"):
        if need not in syms:
            sys.exit(f"missing symbol {need} in {a.elf}")

    blob = bytearray(a.blob.read_bytes())
    assert syms["hls_hook"] == BLOB_BASE, f"hls_hook={syms['hls_hook']:#x} != {BLOB_BASE:#x}"
    assert BLOB_BASE + len(blob) <= TAIL_END, (
        f"blob {len(blob)} B overruns sec1 tail ({BLOB_BASE+len(blob):#x} > {TAIL_END:#x})")
    for aligned in ("builder", "gain_ptrs", "gain_data"):
        assert (syms[aligned] & 3) == 0, f"{aligned} not 4-byte aligned: {syms[aligned]:#x}"

    # --- extract & statically relocate PEN-F builder + gain tables ---
    builder = bytearray(penf[PENF_BUILDER[0] - BASE:PENF_BUILDER[1] - BASE])
    assert len(builder) == 504
    ref = struct.pack("<I", PENF_GAIN_PTRS)
    assert builder.count(ref) == 1 and builder.index(ref) == GAINPTR_REF_OFF
    builder[GAINPTR_REF_OFF:GAINPTR_REF_OFF + 4] = struct.pack("<I", syms["gain_ptrs"])

    ptrs = struct.unpack_from("<12I", penf, PENF_GAIN_PTRS - BASE)
    lo, hi = min(ptrs), max(ptrs) + 4
    gain_data = penf[lo - BASE:hi - BASE]
    assert len(gain_data) == 40
    reloc_ptrs = struct.pack("<12I", *(syms["gain_data"] + (p - lo) for p in ptrs))

    def put_sym(name: str, data: bytes):
        o = syms[name] - BLOB_BASE
        blob[o:o + len(data)] = data

    put_sym("builder", builder)
    put_sym("gain_ptrs", reloc_ptrs)
    put_sym("gain_data", gain_data)

    # --- verify stock E-M5 II image preconditions ---
    img = bytearray(a.image.read_bytes())
    stock_sha = sha256(img)
    assert sha256(bytes(img[COLOR_TABLE - BASE:COLOR_TABLE - BASE + 3028])) == COLOR_TABLE_SHA, (
        "COLOR_TABLE digest mismatch")
    assert bytes(img[HLS_HOOK - BASE:HLS_HOOK - BASE + 7]) == HLS_ORIG, "HLS hook site mismatch"
    assert bytes(img[CC_JTAB_SLOT - BASE:CC_JTAB_SLOT - BASE + 4]) == CC_JTAB_ORIG, "CC jtab slot mismatch"
    assert bytes(img[SEL_HOOK - BASE:SEL_HOOK - BASE + 9]) == SEL_ORIG, "selector hook site mismatch"
    tail_cur = bytes(img[BLOB_BASE - BASE:BLOB_BASE - BASE + len(blob)])
    assert set(tail_cur) <= {0x00, 0xFF}, "section-1 tail window is not free padding"

    # --- apply blob + 3 static hooks ---
    img[BLOB_BASE - BASE:BLOB_BASE - BASE + len(blob)] = blob
    img[HLS_HOOK - BASE:HLS_HOOK - BASE + 7] = jmp_d32(HLS_HOOK, syms["hls_hook"], 7)
    img[CC_JTAB_SLOT - BASE:CC_JTAB_SLOT - BASE + 4] = struct.pack("<I", syms["cc_chroma_hook"])
    img[SEL_HOOK - BASE:SEL_HOOK - BASE + 9] = jmp_d32(SEL_HOOK, syms["cc_selector_hook"], 9)

    a.out.parent.mkdir(parents=True, exist_ok=True)
    a.out.write_bytes(img)

    report = {
        "target": "E-M5 II 4.1 (0x1180) — Color Creator static hooks + data-only PROFILES.BIN",
        "flashable": False,
        "stock_main_sha256": stock_sha,
        "patched_main_sha256": sha256(img),
        "blob_base": hex(BLOB_BASE),
        "blob_bytes": len(blob),
        "tail_bytes_left": TAIL_END - (BLOB_BASE + len(blob)),
        "symbols": {k: hex(syms[k]) for k in (
            "hls_hook", "cc_chroma_hook", "cc_selector_hook",
            "builder", "gain_ptrs", "gain_data", "blob_end",
        )},
        "hooks": {
            "hls_hook": hex(HLS_HOOK),
            "cc_chroma_jtab_slot": hex(CC_JTAB_SLOT),
            "selector_hook": hex(SEL_HOOK),
        },
        "bss": {
            "latch": "0xa1c18afb",
            "pack_ptr": "0xa1c18afc",
        },
    }
    if a.manifest:
        a.manifest.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {a.out} ({len(img):,} B)")
    print(f"  blob: {len(blob)} B @ {BLOB_BASE:#x} ({report['tail_bytes_left']} B free in sec1 tail)")
    print(f"  hooks: HLS {HLS_HOOK:#x} -> {syms['hls_hook']:#x} | "
          f"CC_JTAB {CC_JTAB_SLOT:#x} -> {syms['cc_chroma_hook']:#x} | "
          f"SEL {SEL_HOOK:#x} -> {syms['cc_selector_hook']:#x}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

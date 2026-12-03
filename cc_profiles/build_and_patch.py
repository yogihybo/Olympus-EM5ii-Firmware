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
PENF_BASE = 0x601D6C64
PENF_TAIL_END = 0x601D7000
TIER1_BASE = 0x60A5F3B0
TIER1_TAIL_END = 0x60A5F800

# Hook 1: HLS_EVENT `call appevent::Wait_Event,[d2,d3,a2,a3],0x54` (7 B)
HLS_HOOK = 0x606CD4A8
HLS_ORIG = bytes.fromhex("dd696dc0fff054")

# Hook 2: Color Creator chroma jump-table slot in sub_604da4d2 (4 B pointer)
CC_JTAB_SLOT = 0x6062CBE0
CC_JTAB_ORIG = struct.pack("<I", 0x604DA5B7)

# Hook 3: 12-sector picture-mode selector `mov (56,a2),d0; btst 0x64202e,d0` (9 B)
SEL_HOOK = 0x604DF2B6
SEL_ORIG = bytes.fromhex("f80238fcec2e206400")

# Hook 4a: WB A-B/G-M shift entry `movbu (40,sp),d0; extb d0; mov d0,(4,sp)` (6 B)
WB_SHIFT_HOOK = 0x604E3A5D
WB_SHIFT_ORIG = bytes.fromhex("f8b828104204")

# Hook 4b: Color Creator WB tint branch `cmp 9,a3; beq +5; jmp 0x604e3f7b` (7 B)
WB_HOOK = 0x604E3BD6
WB_ORIG = bytes.fromhex("bf09c805cca103")

# Hook 5: 3x3 colour matrix stage `call 0x604dc4f0,[d2,d3,a2,a3],84` (5 B)
MTX_HOOK = 0x604E0304
MTX_ORIG = bytes.fromhex("cdecc1f054")

# Hook 6: gamma_select call `call 0x604ddad9,[d2,d3,a2,a3],28` in sub_604de045 (5 B)
GAMMA_HOOK = 0x604DE05F
GAMMA_ORIG = bytes.fromhex("cd7afaf01c")

# Hook 7: tone LUT builder call `call 0x604df9f9,[d2,d3,a2,a3],28` in sub_604e02c6 (5 B)
TONE_HOOK = 0x604E036D
TONE_ORIG = bytes.fromhex("cd8cf6f01c")

# PEN-F 3.1 (decoded main block SHA-256 starts with a2eb1d1f)
PENF_SHA_PREFIX = "a2eb1d1f"
PENF_BUILDER = (0x604F7272, 0x604F746A)
PENF_GAIN_PTRS = 0x6062FEF8
GAINPTR_REF_OFF = 77

# E-M5 II COLOR table integrity check (matches em5ii-fw build_stage1.py)
COLOR_TABLE = 0x60620F14
COLOR_TABLE_SHA = "a33d64bdb78ac41ba24ccbff820380f563211a095ac08a12a7c37a51b5c00531"


def read_elf32_sections(path: Path) -> tuple[dict[str, int], dict[str, tuple[int, bytes]]]:
    """Pure-Python ELF32 LE symbol & named section reader."""
    d = path.read_bytes()
    if d[:4] != b"\x7fELF" or d[4] != 1 or d[5] != 1:
        raise ValueError(f"{path}: not a 32-bit LE ELF")
    e_shoff = struct.unpack_from("<I", d, 32)[0]
    e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", d, 46)
    shdrs = [struct.unpack_from("<10I", d, e_shoff + i * e_shentsize) for i in range(e_shnum)]
    shstr_off, shstr_sz = shdrs[e_shstrndx][4], shdrs[e_shstrndx][5]
    shstrtab = d[shstr_off:shstr_off + shstr_sz]
    syms = {}
    secs = {}
    for sh in shdrs:
        sh_name, sh_type, _flags, sh_addr, sh_off, sh_size, sh_link, _info, _align, sh_entsize = sh
        end_n = shstrtab.find(b"\x00", sh_name)
        sname = shstrtab[sh_name:end_n].decode("ascii", "replace")
        if sh_type == 1:  # SHT_PROGBITS
            secs[sname] = (sh_addr, d[sh_off:sh_off + sh_size])
        elif sh_type == 2:  # SHT_SYMTAB
            str_off, str_size = shdrs[sh_link][4], shdrs[sh_link][5]
            strtab = d[str_off:str_off + str_size]
            for pos in range(sh_off, sh_off + sh_size, sh_entsize):
                st_name, st_value = struct.unpack_from("<II", d, pos)
                end = strtab.find(b"\x00", st_name)
                name = strtab[st_name:end].decode("ascii", "replace")
                if name:
                    syms[name] = st_value
    return syms, secs


def read_elf32_syms(path: Path) -> dict[str, int]:
    return read_elf32_sections(path)[0]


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

    syms, secs = read_elf32_sections(a.elf)
    for need in ("hls_hook", "cc_chroma_hook", "cc_selector_hook",
                 "cc_wb_shift_hook", "cc_wb_hook", "cc_mtx_hook",
                 "cc_gamma_hook", "cc_tone_hook",
                 "cc_gamma_tier1", "cc_tone_tier1", "tier1_end",
                 "builder", "gain_ptrs", "gain_data", "blob_end", "penf_end"):
        if need not in syms:
            sys.exit(f"missing symbol {need} in {a.elf}")

    text_addr, text_bytes = secs[".text"]
    penf_addr, penf_bytes = secs[".penf"]
    tier1_addr, tier1_bytes = secs[".tier1"]
    assert text_addr == BLOB_BASE and syms["hls_hook"] == BLOB_BASE
    assert penf_addr == PENF_BASE and syms["builder"] == PENF_BASE
    assert tier1_addr == TIER1_BASE and syms["cc_gamma_tier1"] == TIER1_BASE
    blob = bytearray(text_bytes)
    penf_blob = bytearray(penf_bytes)
    tier1_blob = bytearray(tier1_bytes)
    assert BLOB_BASE + len(blob) <= TAIL_END, (
        f"sec1 blob {len(blob)} B overruns sec1 tail ({BLOB_BASE+len(blob):#x} > {TAIL_END:#x})")
    assert PENF_BASE + len(penf_blob) <= PENF_TAIL_END, (
        f"sec0 penf {len(penf_blob)} B overruns sec0 tail ({PENF_BASE+len(penf_blob):#x} > {PENF_TAIL_END:#x})")
    assert TIER1_BASE + len(tier1_blob) <= TIER1_TAIL_END, (
        f"sec3 tier1 {len(tier1_blob)} B overruns sec3 tail ({TIER1_BASE+len(tier1_blob):#x} > {TIER1_TAIL_END:#x})")
    for aligned in ("builder", "gain_ptrs", "gain_data"):
        assert (syms[aligned] & 3) == 0, f"{aligned} not 4-byte aligned: {syms[aligned]:#x}"

    # --- extract & statically relocate PEN-F builder + gain tables into sec0 .penf ---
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

    def put_penf(name: str, data: bytes):
        o = syms[name] - PENF_BASE
        penf_blob[o:o + len(data)] = data

    put_penf("builder", builder)
    put_penf("gain_ptrs", reloc_ptrs)
    put_penf("gain_data", gain_data)

    # --- verify stock E-M5 II image preconditions ---
    img = bytearray(a.image.read_bytes())
    stock_sha = sha256(img)
    assert sha256(bytes(img[COLOR_TABLE - BASE:COLOR_TABLE - BASE + 3028])) == COLOR_TABLE_SHA, (
        "COLOR_TABLE digest mismatch")
    assert bytes(img[HLS_HOOK - BASE:HLS_HOOK - BASE + 7]) == HLS_ORIG, "HLS hook site mismatch"
    assert bytes(img[CC_JTAB_SLOT - BASE:CC_JTAB_SLOT - BASE + 4]) == CC_JTAB_ORIG, "CC jtab slot mismatch"
    assert bytes(img[SEL_HOOK - BASE:SEL_HOOK - BASE + 9]) == SEL_ORIG, "selector hook site mismatch"
    assert bytes(img[WB_SHIFT_HOOK - BASE:WB_SHIFT_HOOK - BASE + 6]) == WB_SHIFT_ORIG, "WB shift hook site mismatch"
    assert bytes(img[WB_HOOK - BASE:WB_HOOK - BASE + 7]) == WB_ORIG, "WB hook site mismatch"
    assert bytes(img[MTX_HOOK - BASE:MTX_HOOK - BASE + 5]) == MTX_ORIG, "matrix hook site mismatch"
    assert bytes(img[GAMMA_HOOK - BASE:GAMMA_HOOK - BASE + 5]) == GAMMA_ORIG, "gamma hook site mismatch"
    assert bytes(img[TONE_HOOK - BASE:TONE_HOOK - BASE + 5]) == TONE_ORIG, "tone hook site mismatch"
    assert set(img[BLOB_BASE - BASE:BLOB_BASE - BASE + len(blob)]) <= {0x00, 0xFF}, "sec1 tail not free"
    assert set(img[PENF_BASE - BASE:PENF_BASE - BASE + len(penf_blob)]) <= {0x00, 0xFF}, "sec0 tail not free"
    assert set(img[TIER1_BASE - BASE:TIER1_BASE - BASE + len(tier1_blob)]) <= {0x00, 0xFF}, "sec3 tail not free"

    # --- apply sec1 + sec0 + sec3 blobs and all 8 static hook patches ---
    img[BLOB_BASE - BASE:BLOB_BASE - BASE + len(blob)] = blob
    img[PENF_BASE - BASE:PENF_BASE - BASE + len(penf_blob)] = penf_blob
    img[TIER1_BASE - BASE:TIER1_BASE - BASE + len(tier1_blob)] = tier1_blob
    img[HLS_HOOK - BASE:HLS_HOOK - BASE + 7] = jmp_d32(HLS_HOOK, syms["hls_hook"], 7)
    img[CC_JTAB_SLOT - BASE:CC_JTAB_SLOT - BASE + 4] = struct.pack("<I", syms["cc_chroma_hook"])
    img[SEL_HOOK - BASE:SEL_HOOK - BASE + 9] = jmp_d32(SEL_HOOK, syms["cc_selector_hook"], 9)
    img[WB_SHIFT_HOOK - BASE:WB_SHIFT_HOOK - BASE + 6] = jmp_d32(WB_SHIFT_HOOK, syms["cc_wb_shift_hook"], 6)
    img[WB_HOOK - BASE:WB_HOOK - BASE + 7] = jmp_d32(WB_HOOK, syms["cc_wb_hook"], 7)
    img[MTX_HOOK - BASE:MTX_HOOK - BASE + 5] = jmp_d32(MTX_HOOK, syms["cc_mtx_hook"], 5)
    img[GAMMA_HOOK - BASE:GAMMA_HOOK - BASE + 5] = jmp_d32(GAMMA_HOOK, syms["cc_gamma_hook"], 5)
    img[TONE_HOOK - BASE:TONE_HOOK - BASE + 5] = jmp_d32(TONE_HOOK, syms["cc_tone_hook"], 5)

    a.out.parent.mkdir(parents=True, exist_ok=True)
    a.out.write_bytes(img)

    report = {
        "target": "E-M5 II 4.1 (0x1180) — Caduceus-compatible LOOKS.BIN (v3/v4) Color Creator port",
        "flashable": False,
        "stock_main_sha256": stock_sha,
        "patched_main_sha256": sha256(img),
        "blob_base": hex(BLOB_BASE),
        "blob_bytes": len(blob),
        "tail_bytes_left": TAIL_END - (BLOB_BASE + len(blob)),
        "tier1_base": hex(TIER1_BASE),
        "tier1_bytes": len(tier1_blob),
        "tier1_bytes_left": TIER1_TAIL_END - (TIER1_BASE + len(tier1_blob)),
        "symbols": {k: hex(syms[k]) for k in (
            "hls_hook", "cc_chroma_hook", "cc_selector_hook",
            "cc_wb_shift_hook", "cc_wb_hook", "cc_mtx_hook",
            "cc_gamma_hook", "cc_tone_hook",
            "cc_gamma_tier1", "cc_tone_tier1", "tier1_end",
            "builder", "gain_ptrs", "gain_data", "blob_end",
        )},
        "hooks": {
            "hls_hook": hex(HLS_HOOK),
            "cc_chroma_jtab_slot": hex(CC_JTAB_SLOT),
            "selector_hook": hex(SEL_HOOK),
            "wb_shift_hook": hex(WB_SHIFT_HOOK),
            "wb_hook": hex(WB_HOOK),
            "mtx_hook": hex(MTX_HOOK),
            "gamma_hook": hex(GAMMA_HOOK),
            "tone_hook": hex(TONE_HOOK),
        },
        "bss": {
            "latch": "0xa1c18afb",
            "pack_ptr": "0xa1c18afc",
        },
    }
    if a.manifest:
        a.manifest.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {a.out} ({len(img):,} B)")
    print(f"  sec1 blob : {len(blob)} B @ {BLOB_BASE:#x} ({report['tail_bytes_left']} B free)")
    print(f"  sec0 penf : {len(penf_blob)} B @ {PENF_BASE:#x} ({PENF_TAIL_END - (PENF_BASE + len(penf_blob))} B free)")
    print(f"  sec3 tier1: {len(tier1_blob)} B @ {TIER1_BASE:#x} ({report['tier1_bytes_left']} B free)")
    print(f"  hooks: HLS {HLS_HOOK:#x} | JTAB {CC_JTAB_SLOT:#x} | SEL {SEL_HOOK:#x} | "
          f"WBS {WB_SHIFT_HOOK:#x} | WB {WB_HOOK:#x} | MTX {MTX_HOOK:#x} | "
          f"GAM {GAMMA_HOOK:#x} | TONE {TONE_HOOK:#x}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

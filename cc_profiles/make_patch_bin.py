#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""make_patch_bin.py — build the Track E SD patch loader artifacts (notes/22).

Inputs : stock decoded block 0, Caduceus-patched block 0, linked patch loader
         sections (pl_main.bin / pl_apply.bin from patch_loader.elf).
Outputs (all under cc_profiles/build/, gitignored, NOTHING flashable):
  00_0100_40300020.loader.patched.bin  stock + loader + HLS trigger (decoded
                                       block only; the future 1-hook image)
  patch_loader/E118MOD/PATCH.BIN       Caduceus delta the loader applies
  patch_loader/R_PL*.BIN, LM/LA/LT     3 x 512-aligned RAM slices for U_SHELL

The script re-implements the loader's validation + apply rules in Python and
asserts that applying PATCH.BIN to the loader image reproduces the Caduceus
image byte-for-byte, so a build that would not round-trip is never written.
"""
import argparse
import json
import struct
import sys
import zlib
from pathlib import Path

BASE = 0x60021020
MAGIC = 0x50313145            # "E11P"
VERSION = 1
FWID = 0x11804100
HDR = 32
MAX_SZ = 16384
MAX_REC = 64
MAX_LEN = 2048
HOOK_MAX = 16
F_CAVE = 1
BLK0 = (0x60130000, 0x61136000)
APPLY = (0x6068F790, 0x6068F800)
ENTRY_C = 0x603F8128
ENTRY_BYTES = bytes.fromhex("dde9c0edfff054")       # call Wait_Event @ ENTRY_C
CAVES = [(0x601D6C54, 0x601D7000), (0x603F8128, 0x603F8800), (0x60A5F3A0, 0x60A5F800),
         (0x60FE2200, 0x60FE2800), (0x61123EA0, 0x61124000)]

HLS_SITE = 0x606CD4A8
HLS_STOCK = bytes.fromhex("dd696dc0fff054")         # call 0x602d4211,[d2,d3,a2,a3],0x54
PL_MAIN_C = 0x603F8128
PL_APPLY_C = 0x6068F790
PL_MAIN_U = PL_MAIN_C + 0x40000000

# (long name, short name, aligned VMA, length) — memload rounds to 512 B sectors
SLICES = [
    ("R_PLMAIN.BIN", "LM", 0x603F8000, 2048),   # sec1 tail: loader body
    ("R_PLAPPL.BIN", "LA", 0x6068F600, 512),    # sec2 tail: apply loop
    ("R_PLTRIG.BIN", "LT", 0x606CD400, 512),    # HLS site jmp 0xa03f8128 (load LAST)
]


def trigger_bytes() -> bytes:
    disp = (PL_MAIN_U - HLS_SITE) & 0xFFFFFFFF
    return b"\xdc" + struct.pack("<I", disp) + b"\xcb\xcb"   # jmp d32; nop; nop


def put(img: bytearray, vma: int, data: bytes) -> None:
    off = vma - BASE
    img[off:off + len(data)] = data


def get(img: bytes, vma: int, n: int) -> bytes:
    off = vma - BASE
    return bytes(img[off:off + n])


def in_cave(lo: int, hi: int):
    for c in CAVES:
        if c[0] <= lo and hi <= c[1]:
            return c
    return None


def diff_spans(a: bytes, b: bytes, gap: int = 8):
    spans, i, n = [], 0, len(a)
    while i < n:
        if a[i] == b[i]:
            i += 1
            continue
        j = last = i
        while j < n and j - last <= gap:
            if a[j] != b[j]:
                last = j
            j += 1
        spans.append((BASE + i, BASE + last + 1))
        i = last + 1
    return spans


def build_loader_image(stock: bytes, pl_main: bytes, pl_apply: bytes) -> bytes:
    img = bytearray(stock)
    assert get(img, HLS_SITE, 7) == HLS_STOCK, "HLS site is not stock 4.1"
    assert set(get(img, PL_MAIN_C, len(pl_main))) == {0xFF}, "sec1 tail not free"
    assert set(get(img, *APPLY[:1], APPLY[1] - APPLY[0])) == {0xFF}, "sec2 tail not free"
    assert len(pl_main) <= 0x603F8800 - PL_MAIN_C and len(pl_apply) <= APPLY[1] - APPLY[0]
    assert pl_main[:7] != ENTRY_BYTES  # loader's own call is encoded for the uncached VMA
    put(img, PL_MAIN_C, pl_main)
    put(img, PL_APPLY_C, pl_apply)
    put(img, HLS_SITE, trigger_bytes())
    return bytes(img)


def build_records(loader_img: bytes, target: bytes):
    caves, hooks = {}, []
    for lo, hi in diff_spans(loader_img, target):
        c = in_cave(lo, hi)
        if c:
            cur = caves.get(c, (lo, hi))
            caves[c] = (min(cur[0], lo), max(cur[1], hi))
            continue
        if APPLY[0] < hi and lo < APPLY[1]:
            sys.exit(f"target modifies the apply window {lo:#x}..{hi:#x}")
        if not (BLK0[0] <= lo and hi <= BLK0[1]) or hi - lo > HOOK_MAX:
            sys.exit(f"span {lo:#x}..{hi:#x} is neither a cave nor a <=16 B hook")
        hooks.append((lo, hi))
    recs = []
    for c in sorted(caves):
        lo, hi = caves[c]
        if c[0] == ENTRY_C:                 # shared entry must be rewritten from its first byte
            lo = ENTRY_C
        recs.append((lo, F_CAVE, b"", get(target, lo, hi - lo)))
    hooks.sort(key=lambda s: (s[0] == HLS_SITE, s[0]))           # trigger site last
    for lo, hi in hooks:
        recs.append((lo, 0, get(loader_img, lo, hi - lo), get(target, lo, hi - lo)))
    return recs


def pack(recs) -> bytes:
    body = bytearray()
    for dst, flags, orig, new in recs:
        body += struct.pack("<IHH", dst, len(new), flags) + orig + new
        body += b"\0" * (-len(body) % 4)
    size = HDR + len(body)
    hdr = bytearray(struct.pack("<IHHII", MAGIC, VERSION, len(recs), FWID, size) + b"\0" * 16)
    blob = bytes(hdr) + bytes(body)
    crc = zlib.crc32(blob[20:], zlib.crc32(blob[:16])) & 0xFFFFFFFF
    struct.pack_into("<I", hdr, 16, crc)
    return bytes(hdr) + bytes(body)


def check_and_apply(blob: bytes, ram: bytes):
    """Mirror of pl_load/pl_check/pl_apply. Returns patched image or raises."""
    if not (48 <= len(blob) <= MAX_SZ):
        raise ValueError("size")
    magic, ver, count, fwid, size, crc = struct.unpack_from("<IHHIII", blob, 0)
    if magic != MAGIC or ver != VERSION or not (1 <= count <= MAX_REC) or fwid != FWID or size != len(blob):
        raise ValueError("header")
    if zlib.crc32(blob[20:], zlib.crc32(blob[:16])) & 0xFFFFFFFF != crc:
        raise ValueError("crc")
    p, recs, entry = HDR, [], False
    for _ in range(count):
        if p + 8 > size:
            raise ValueError("truncated")
        dst, ln, flags = struct.unpack_from("<IHH", blob, p)
        if not (1 <= ln <= MAX_LEN) or dst + ln > 0xFFFFFFFF:
            raise ValueError("len")
        if flags == F_CAVE:
            if not in_cave(dst, dst + ln) or p + 8 + ln > size:
                raise ValueError(f"cave {dst:#x}")
            new = blob[p + 8:p + 8 + ln]
            if dst == ENTRY_C:
                if ln < 7 or new[:7] != ENTRY_BYTES:
                    raise ValueError("entry")
                entry = True
            p += 8 + ln
        elif flags == 0:
            if ln > HOOK_MAX or not (BLK0[0] <= dst and dst + ln <= BLK0[1]):
                raise ValueError(f"hook {dst:#x}")
            if not (dst + ln <= APPLY[0] or dst >= APPLY[1]):
                raise ValueError("apply window")
            if p + 8 + 2 * ln > size or get(ram, dst, ln) != blob[p + 8:p + 8 + ln]:
                raise ValueError(f"orig {dst:#x}")
            new = blob[p + 8 + ln:p + 8 + 2 * ln]
            p += 8 + 2 * ln
        else:
            raise ValueError("flags")
        recs.append((dst, new))
        p = (p + 3) & ~3
    if p != size or not entry:
        raise ValueError("tail/entry")
    out = bytearray(ram)
    for dst, new in recs:
        put(out, dst, new)
    return bytes(out)


def main() -> int:
    root = Path(__file__).resolve().parents[1]
    b = root / "cc_profiles/build"
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--stock", type=Path, default=root / "em5ii_4.1/00_0100_40300020.decoded.bin")
    ap.add_argument("--patched", type=Path, default=b / "00_0100_40300020.cc.patched.bin")
    ap.add_argument("--pl-main", type=Path, default=b / "pl_main.bin")
    ap.add_argument("--pl-apply", type=Path, default=b / "pl_apply.bin")
    ap.add_argument("--out", type=Path, default=b / "patch_loader")
    ap.add_argument("--latch", type=lambda s: int(s, 16), required=True,
                    help="uncached pl_latch address from `nm patch_loader.elf`")
    a = ap.parse_args()

    stock, target = a.stock.read_bytes(), a.patched.read_bytes()
    assert len(stock) == len(target)
    assert get(target, ENTRY_C, 7) == ENTRY_BYTES, "Caduceus hls_hook is not at the shared entry"
    loader_img = build_loader_image(stock, a.pl_main.read_bytes(), a.pl_apply.read_bytes())
    # The apply loop stays in the sec2 tail after patching (dead, never
    # re-entered); everything else must end up identical to Caduceus.
    target = bytearray(target)
    put(target, APPLY[0], get(loader_img, APPLY[0], APPLY[1] - APPLY[0]))
    target = bytes(target)
    recs = build_records(loader_img, target)
    blob = pack(recs)
    assert len(blob) <= MAX_SZ and len(recs) <= MAX_REC

    if check_and_apply(blob, loader_img) != target:
        sys.exit("FAIL: PATCH.BIN applied to the loader image != Caduceus image")
    for bad_ram in (stock, target):            # wrong base firmware / already patched
        try:
            check_and_apply(blob, bad_ram)
            sys.exit("FAIL: PATCH.BIN accepted on a non-loader base image")
        except ValueError:
            pass

    a.out.mkdir(parents=True, exist_ok=True)
    (a.out / "E118MOD").mkdir(exist_ok=True)
    (a.out / "E118MOD/PATCH.BIN").write_bytes(blob)
    (b / "00_0100_40300020.loader.patched.bin").write_bytes(loader_img)
    for long_n, short_n, vma, n in SLICES:
        data = get(loader_img, vma, n)
        (a.out / long_n).write_bytes(data)
        (a.out / short_n).write_bytes(data)

    pl_main = a.pl_main.read_bytes()
    latch = (a.latch - 0x40000000) if a.latch else None   # pl_latch from `nm`
    assert latch and PL_MAIN_C <= latch < PL_MAIN_C + len(pl_main) and pl_main[latch - PL_MAIN_C] == 0
    (a.out / "manifest.json").write_text(json.dumps({
        "flashable": False,
        "patch_bin_bytes": len(blob), "records": len(recs),
        "crc32": f"{struct.unpack_from('<I', blob, 16)[0]:08x}",
        "pl_main": [f"{PL_MAIN_C:#x}", len(pl_main)],
        "pl_apply": [f"{PL_APPLY_C:#x}", len(a.pl_apply.read_bytes())],
        "pl_latch": f"{latch + 0x40000000:#x}",
        "trigger": {"site": f"{HLS_SITE:#x}", "bytes": trigger_bytes().hex()},
        "slices": [{"file": ln, "short": sn, "memload": f"{v + 0x40000000:08x}", "len": n}
                   for ln, sn, v, n in SLICES],
    }, indent=2) + "\n")

    cave_b = sum(len(r[3]) for r in recs if r[1] == F_CAVE)
    print(f"PATCH.BIN: {len(blob)} B, {len(recs)} records "
          f"({sum(r[1] == F_CAVE for r in recs)} cave = {cave_b} B, "
          f"{sum(r[1] == 0 for r in recs)} hook), crc {struct.unpack_from('<I', blob, 16)[0]:08x}")
    print("self-check: loader image + PATCH.BIN == Caduceus image (byte-exact outside the "
          "112 B sec2 tail that keeps the dead apply loop); "
          "rejected on stock and on already-patched RAM")
    print("U_SHELL RAM test (load in this order, trigger LAST):")
    for _l, short_n, vma, _n in SLICES:
        print(f"  file memload {short_n} {vma + 0x40000000:08x}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

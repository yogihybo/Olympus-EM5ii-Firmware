#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""make_patch_bin.py — build the Track E v2 SD patch loader artifacts (notes/22).

Inputs : stock E-M5 II 4.1 decoded block 0, our E-M5 II Caduceus-port patched
         block 0, and the linked loader (pl_main.bin from patch_loader.elf).
Outputs (all under cc_profiles/build/, gitignored, NOTHING flashable):
  00_0100_40300020.loader.patched.bin  stock + resident loader + HLS trigger
                                       (decoded block only; future 1-hook image)
  patch_loader/E118MOD/PATCH.BIN       E-M5 II port delta the loader applies
  patch_loader/R_PLMAIN.BIN|LM, R_PLTRIG.BIN|LT   2 RAM slices for U_SHELL
  patch_loader/manifest.json

The script re-implements the loader's validation + apply rules in Python and
asserts that applying PATCH.BIN to the loader image gives the E-M5 II port
image byte-for-byte (plus the resident loader in the gap), so a build that
would not round-trip is never written.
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
FWID = 0x11804100             # E-M5 II body 0x1180, fw 4.1
HDR = 32
MAX_SZ = 8192
MAX_REC = 64
MAX_LEN = 2048
HOOK_MAX = 16
F_CAVE = 1
BLK0 = (0x60130000, 0x61136000)
GAP = (0x603F8800, 0x60411000)      # sec1->sec2 gap: loader home, never patchable
ENTRY_C = 0x603F8128                # E-M5 II port hls_hook
ENTRY_BYTES = bytes.fromhex("dde9c0edfff054")       # call Wait_Event @ ENTRY_C
CAVES = [(0x601D6C54, 0x601D7000), (0x603F8128, 0x603F8800), (0x60A5F3A0, 0x60A5F800),
         (0x60FE2200, 0x60FE2800), (0x61123EA0, 0x61124000)]

HLS_SITE = 0x606CD4A8
HLS_STOCK = bytes.fromhex("dd696dc0fff054")         # call 0x602d4211,[d2,d3,a2,a3],0x54
PL_BASE = 0x60404000
PL_WIN = 1024

# (long name, short name, aligned VMA, length) — memload rounds to 512 B sectors
SLICES = [
    ("R_PLMAIN.BIN", "LM", PL_BASE, PL_WIN),    # gap: resident loader
    ("R_PLTRIG.BIN", "LT", 0x606CD400, 512),    # HLS site jmp 0x60404000 (load LAST)
]
GAP_CHECK = (0x60404000, 1024)                  # pre-load dump: must be all 0xFF live


def trigger_bytes() -> bytes:
    disp = (PL_BASE - HLS_SITE) & 0xFFFFFFFF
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


def build_loader_image(stock: bytes, pl_main: bytes) -> bytes:
    img = bytearray(stock)
    assert get(img, HLS_SITE, 7) == HLS_STOCK, "HLS site is not stock 4.1"
    assert set(get(img, *GAP[:1], GAP[1] - GAP[0])) == {0xFF}, "sec1->sec2 gap not erased"
    assert len(pl_main) <= PL_WIN
    put(img, PL_BASE, pl_main)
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
        if GAP[0] < hi and lo < GAP[1]:
            sys.exit(f"target modifies the loader gap {lo:#x}..{hi:#x}")
        if not (BLK0[0] <= lo and hi <= BLK0[1]) or hi - lo > HOOK_MAX:
            sys.exit(f"span {lo:#x}..{hi:#x} is neither a cave nor a <=16 B hook")
        hooks.append((lo, hi))
    recs = []
    for c in sorted(caves):
        lo, hi = caves[c]
        if c[0] == ENTRY_C:                 # chain target must be rewritten from its first byte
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
            if not (dst + ln <= GAP[0] or dst >= GAP[1]):
                raise ValueError("loader gap")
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
    ap.add_argument("--out", type=Path, default=b / "patch_loader")
    ap.add_argument("--state", type=lambda s: int(s, 16), required=True,
                    help="pl_state address from `nm patch_loader.elf`")
    a = ap.parse_args()

    stock, port = a.stock.read_bytes(), a.patched.read_bytes()
    assert len(stock) == len(port)
    assert get(port, ENTRY_C, 7) == ENTRY_BYTES, "E-M5 II port hls_hook is not at 0x603f8128"
    pl_main = a.pl_main.read_bytes()
    assert PL_BASE <= a.state < PL_BASE + len(pl_main) and pl_main[a.state - PL_BASE] == 0
    loader_img = build_loader_image(stock, pl_main)

    # The loader stays resident in the gap; everything else must become the port image.
    target = bytearray(port)
    put(target, PL_BASE, pl_main)
    target = bytes(target)
    recs = build_records(loader_img, target)
    blob = pack(recs)
    assert len(blob) <= MAX_SZ and len(recs) <= MAX_REC, f"PATCH.BIN {len(blob)} B > {MAX_SZ}"

    if check_and_apply(blob, loader_img) != target:
        sys.exit("FAIL: PATCH.BIN applied to the loader image != E-M5 II port image")
    for bad_ram in (stock, target):            # no loader trigger / already patched
        try:
            check_and_apply(blob, bad_ram)
            sys.exit("FAIL: PATCH.BIN accepted on a non-loader base image")
        except ValueError:
            pass

    a.out.mkdir(parents=True, exist_ok=True)
    (a.out / "E118MOD").mkdir(exist_ok=True)
    for stale in ("R_PLAPPL.BIN", "LA"):
        (a.out / stale).unlink(missing_ok=True)
    (a.out / "E118MOD/PATCH.BIN").write_bytes(blob)
    (b / "00_0100_40300020.loader.patched.bin").write_bytes(loader_img)
    for long_n, short_n, vma, n in SLICES:
        data = get(loader_img, vma, n)
        (a.out / long_n).write_bytes(data)
        (a.out / short_n).write_bytes(data)

    crc = struct.unpack_from("<I", blob, 16)[0]
    (a.out / "manifest.json").write_text(json.dumps({
        "body": "E-M5 II (0x1180) fw 4.1", "flashable": False,
        "patch_bin_bytes": len(blob), "records": len(recs), "crc32": f"{crc:08x}",
        "pl_main": [f"{PL_BASE:#x}", len(pl_main)],
        "pl_state": f"{a.state:#x}",
        "trigger": {"site": f"{HLS_SITE:#x}", "bytes": trigger_bytes().hex()},
        "gap_check": {"memdump": f"{GAP_CHECK[0] + 0x40000000:08x}", "len": GAP_CHECK[1]},
        "slices": [{"file": ln, "short": sn, "memload": f"{v + 0x40000000:08x}", "len": n}
                   for ln, sn, v, n in SLICES],
    }, indent=2) + "\n")

    cave_b = sum(len(r[3]) for r in recs if r[1] == F_CAVE)
    print(f"PATCH.BIN: {len(blob)} B, {len(recs)} records "
          f"({sum(r[1] == F_CAVE for r in recs)} cave = {cave_b} B, "
          f"{sum(r[1] == 0 for r in recs)} hook), crc {crc:08x}")
    print("self-check: loader image + PATCH.BIN == E-M5 II port image (+ resident loader "
          "in the gap); rejected on stock and on already-patched RAM")
    print("U_SHELL RAM test (in the Menu): pre-check, then load, trigger LAST:")
    print(f"  file memdump LG {GAP_CHECK[0] + 0x40000000:08x} {GAP_CHECK[1]}   (must be all 0xFF)")
    for _l, short_n, vma, _n in SLICES:
        print(f"  file memload {short_n} {vma + 0x40000000:08x}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

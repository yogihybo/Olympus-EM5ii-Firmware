#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Build the RAM test 2 image (notes/27): a "Screenshot" Button Function on the flashed L6g.

Edits (each place asserted stock first; nothing else may change):
  caves (reclaimed debug-shell help strings, notes/28, each kept as "mvr\\n"):
    0x6064a676 "mvr extif" -> shot_bmp (cave.bin) from 0x6064a680
    0x6064a5d2 "mvr frame" -> shot_try (try.bin) from 0x6064a5d8
    0x6064a2bb "mvr trace" -> name table copy (38 entries), the two texts
    0x603b9ae9 / 0x603b9bf9 (sec1, kept as "api\n") -> the 31- and 30-entry value lists, loaded with the
      setting records they serve (sec1), so a boot-time read of a record never meets an unloaded list
    0x6064afa1 "mvr"       -> help table copy (38 entries)
  9 setting records: vals -> the 30-entry list (the eight 29-entry buttons) or the 31-entry list (L-Fn), bytes + 2
  15 picker key records 0x60f99a80 + 0x1c*k: names* and help* -> the copies, their counts 0x25 -> 0x26
  hls_exit 0x603f8158: jmp AP_POST -> jmp shot_try
The 11 button rows (Custom menu B > Button Function) point at a 41-entry value-cell copy with Screenshot, in
the reclaimed U_SHELL `file` help text (0x6065703f, kept as "file\n"; `file help` prints less, the commands
are unchanged). Writes cc_profiles/build/shot/ram_test2.bin; stage with
  python -I cc_profiles/make_ram_test_files.py --delta-base <L6g> --delta-target <ram_test2.bin> \\
      --enable-last 0x603f8158 --out cc_profiles/build/sd_ram_test_shot2
RAM only: never makes a flashable file.
"""
import hashlib
import json
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE = 0x60021020
L6G = ROOT / "cc_profiles/build/ladder/L6g/block0.decoded.bin"
STOCK = ROOT / "em5ii_4.1/00_0100_40300020.decoded.bin"
SHOT = ROOT / "cc_profiles/build/shot"
OUT = SHOT / "ram_test2.bin"
SHOT_FN = 0x3D1
KEEP = b"mvr\n\0"
CAVES = {  # start: (stock length, stock head)
    0x6064A676: (1429, b"mvr extif debug commands"),
    0x6064A5D2: (163, b"mvr frame debug commands"),
    0x6064A2BB: (790, b"mvr trace debug commands"),
    0x6064AFA1: (467, b"mvr debug commands"),
    0x6064AD4E: (433, b"mvr dump debug commands"),   # shot v4: img2 overlay + BMP header / alpha tables
    0x6065703F: (965, b"FileSystem Debug Command"),  # U_SHELL `file` help text: only `file help` gets shorter
    0x603B9AE9: (112, b"api init prm level"),        # sec1: the 31-entry value list (setting records may be read at boot)
    0x603B9BF9: (111, b"api dbglvl func level"),     # sec1: the 30-entry value list
}
KEEP_OF = {0x6065703F: b"file\n\0", 0x603B9AE9: b"api\n\0", 0x603B9BF9: b"api\n\0"}               # the prefix kept; "mvr\n" for the others
CELLS, ROWS = 0x60F904A0, [0x60F92AD4 + 0x24 * k for k in (0, 1, 2, 3, 4, 5, 6, 7, 9, 10, 11)]
NAMES, HELP, KEYREC = 0x60F995DC, 0x60F99894, 0x60F99A80
RECORDS = {  # setting: (record, stock vals, stock bytes)
    0x2F: (0x603ADAE8, 0x603ABD80, 0x3A), 0x30: (0x603ADAFC, 0x603ABDBA, 0x3A), 0x31: (0x603ADB10, 0x603ABDF4, 0x3A),
    0x36: (0x603ADB60, 0x603ABE8E, 0x3A), 0x37: (0x603ADB74, 0x603ABEC8, 0x3A), 0x23D: (0x603AFAB4, 0x603ACA04, 0x3A),
    0x23B: (0x603AFAC8, 0x603ACA3E, 0x3A), 0x23C: (0x603AFADC, 0x603ACA78, 0x3A), 0x38: (0x603ADB4C, 0x603ABE52, 0x3C),
}
HLS_EXIT, AP_POST = 0x603F8158, 0x605F63D0
NAME_TXT, HELP_TXT = b"Screenshot\0", b"Save image of current screen\0"


def sym(f):
    return {l.split()[2]: int(l.split()[0], 16) for l in (SHOT / f).read_text().splitlines() if len(l.split()) == 3}


def jmp32(src, dst):
    return bytes([0xDC]) + ((dst - src) & 0xFFFFFFFF).to_bytes(4, "little")


def main(argv=None):
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument("--base", type=Path, default=L6G)
    ap.add_argument("--out", type=Path, default=OUT)
    args = ap.parse_args(argv)
    base = args.base.read_bytes()
    stock = STOCK.read_bytes()
    t = bytearray(base)
    o = lambda a: a - BASE
    changed = []

    def put(a, data, why):
        t[o(a):o(a) + len(data)] = data
        changed.append((a, a + len(data), why))

    # caves: stock strings, single reference, untouched by L6g; keep "mvr\n"
    room = {}
    for a, (n, head) in CAVES.items():
        assert stock[o(a):o(a) + len(head)] == head and stock[o(a + n)] == 0 and 0 not in stock[o(a):o(a + n)], hex(a)
        assert base[o(a):o(a + n) + 1] == stock[o(a):o(a + n) + 1], f"L6g changed {a:#x}"
        assert stock.count(a.to_bytes(4, "little")) == 1, f"{a:#x} referenced more than once"
        put(a, KEEP_OF.get(a, KEEP), "prefix")
        keep = KEEP_OF.get(a, KEEP)
        room[a] = (a + len(keep) + 3 & ~3, a + n)   # usable [start, end) after the prefix and its NUL, 4-aligned

    cave, cave_sym = (SHOT / "cave.bin").read_bytes(), sym("cave.sym")
    trybin, try_sym = (SHOT / "try.bin").read_bytes(), sym("try.sym")
    assert cave_sym["shot_bmp"] == 0x6064A680 and 0x6064A680 + len(cave) <= 0x6064A676 + 1429
    assert try_sym["shot_try"] == 0x6064A5D8 and 0x6064A5D8 + len(trybin) <= 0x6064A5D2 + 163
    put(0x6064A680, cave, "shot_bmp")
    put(0x6064A5D8, trybin, "shot_try")
    img2bin = (SHOT / "img2.bin").read_bytes()
    assert cave_sym["img2_setup"] == 0x6064AD54 and 0x6064AD54 + len(img2bin) <= 0x6064AD4E + 433
    put(0x6064AD54, img2bin, "img2 overlay + tables")

    # data cave 1 (mvr trace): name table copy, lists, texts
    d, end = room[0x6064A2BB]
    def table(a, n):
        return [struct.unpack_from("<IHHI", stock, o(a) + 12 * i) for i in range(n)]
    names, helps = table(NAMES, 37), table(HELP, 37)
    assert names[0][:3] == (0x7D9, 4, 0x58D) and names[-1][0] == 0x306 and helps[0][:3] == (0x7D9, 4, 0x959)
    assert all(e[0] != SHOT_FN for e in names + helps)
    names_at = d; d += 38 * 12
    list31_at, list30_at = room[0x603B9AE9][0], room[0x603B9BF9][0]   # sec1: loaded with the records
    assert list31_at + 64 <= room[0x603B9AE9][1] and list30_at + 60 <= room[0x603B9BF9][1]
    name_txt_at = d; d += len(NAME_TXT) + 1 & ~1
    help_txt_at = d; d += len(HELP_TXT)
    assert d <= end, f"data cave 1 overflows by {d - end}"
    copies = [(NAMES, names_at, 37 * 12, "Button Function picker names"),
              (HELP, None, 37 * 12, "Button Function picker help"),       # filled in below (d2)
              (0x603ABD80, list30_at, 0x3A, "button setting value list (29)"),
              (0x603ABE52, list31_at, 0x3C, "L-Fn setting value list (30)"),
              (CELLS, None, 40 * 12, "Button Function row value cells")]  # filled in below (d3)
    put(names_at, b"".join(struct.pack("<IHHI", *e) for e in names) + struct.pack("<IHHI", SHOT_FN, 5, 0, name_txt_at), "names copy")
    l29 = stock[o(0x603ABD80):o(0x603ABD80) + 0x3A]
    l30 = stock[o(0x603ABE52):o(0x603ABE52) + 0x3C]
    assert struct.unpack_from("<H", l29, 0x38)[0] == 0x7D0 and struct.unpack_from("<H", l30, 0x3A)[0] == 0x7D0
    put(list30_at, l29 + struct.pack("<H", SHOT_FN), "list 30")
    put(list31_at, l30 + struct.pack("<H", SHOT_FN), "list 31")
    put(name_txt_at, NAME_TXT, "name text")
    put(help_txt_at, HELP_TXT, "help text")
    # data cave 2 (mvr): help table copy
    d2, end2 = room[0x6064AFA1]
    assert d2 + 38 * 12 <= end2, "help copy does not fit"
    put(d2, b"".join(struct.pack("<IHHI", *e) for e in helps) + struct.pack("<IHHI", SHOT_FN, 5, 0, help_txt_at), "help copy")

    # setting records
    for s, (rec, vals, nbytes) in RECORDS.items():
        rid, f80, v, x, nb, w = struct.unpack_from("<HHIIHH", stock, o(rec))
        assert (rid, f80, v, nb, w) == (s, 0x80, vals, nbytes, 2), hex(s)
        assert stock[o(vals):o(vals) + nbytes] == (l29 if nbytes == 0x3A else l30), hex(s)
        put(rec + 4, struct.pack("<I", list31_at if nbytes == 0x3C else list30_at), f"record {s:#x} vals")
        put(rec + 12, struct.pack("<H", nbytes + 2), f"record {s:#x} bytes")

    # button rows (Custom menu B > Button Function): a 41-entry value-cell copy with Screenshot
    d3, end3 = room[0x6065703F]
    cells = table(CELLS, 40)
    assert cells[0][:3] == (0x7D9, 4, 0x58D) and cells[-1][0] == 0x306 and all(e[0] != SHOT_FN for e in cells)
    assert d3 + 41 * 12 <= end3
    put(d3, b"".join(struct.pack("<IHHI", *e) for e in cells) + struct.pack("<IHHI", SHOT_FN, 5, 0, name_txt_at), "cells copy")
    for r in ROWS:
        sid, kind, lang, aux, cp, cnt = struct.unpack_from("<IHHIII", stock, o(r))
        assert kind == 4 and cp == CELLS and cnt == 0x28, hex(r)
        put(r + 12, struct.pack("<I", d3), f"row {sid:#x} cells*")
        put(r + 16, struct.pack("<I", 0x29), f"row {sid:#x} count")

    # picker key records
    for k in range(15):
        a = KEYREC + 0x1C * k
        key, nn, ni, nh, ptr, pn, pi, ph, pf = struct.unpack_from("<HHHHIIIII", stock, o(a))
        assert (nn, ni, nh, pn, ph) == (0x25, 0x15, 0x25, NAMES, HELP), hex(a)
        put(a + 2, struct.pack("<H", 0x26), "names count")
        put(a + 6, struct.pack("<H", 0x26), "help count")
        put(a + 12, struct.pack("<I", names_at), "names*")
        put(a + 20, struct.pack("<I", d2), "help*")

    # hls_exit
    assert base[o(HLS_EXIT):o(HLS_EXIT) + 5] == jmp32(HLS_EXIT, AP_POST)
    put(HLS_EXIT, jmp32(HLS_EXIT, 0x6064A5D8), "hls_exit")

    diff = [i for i in range(len(base)) if base[i] != t[i]]
    stray = [i for i in diff if not any(lo <= BASE + i < hi for lo, hi, _ in changed)]
    assert not stray, [hex(BASE + i) for i in stray[:5]]
    copies[1] = (HELP, d2, 37 * 12, copies[1][3])
    copies[4] = (CELLS, d3, 40 * 12, copies[4][3])
    for f, to, n, _w in copies:                     # each copy is stock bytes, moved
        assert t[o(to):o(to) + n] == stock[o(f):o(f) + n], hex(to)
    args.out.write_bytes(t)
    # for make_patch.py: stock bytes this build copies (the user recipe ships copy instructions, not them)
    pathlib_out = Path(str(args.out) + ".copies.json")
    pathlib_out.write_text(json.dumps([{"to": hex(to), "from": hex(f), "len": n, "what": w}
                                       for f, to, n, w in copies], indent=1) + chr(10))
    print(f"L6g    sha256 {hashlib.sha256(base).hexdigest()[:16]}")
    print(f"target sha256 {hashlib.sha256(t).hexdigest()[:16]} -> {args.out} ({len(diff)} B changed)")
    print(f"names copy {names_at:#x}, help copy {d2:#x}, lists {list30_at:#x}/{list31_at:#x}, texts {name_txt_at:#x}/{help_txt_at:#x}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

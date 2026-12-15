#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""make_l6n.py — build ladder step L6n (WB unlocked in RAW Data Edit's Color Creator) from the L6m
recipe, and optionally its RAM-test slice.

L6j lifted the stock "WB only Auto in Color Creator" rule for shooting (restriction record 0x60372e84,
setting 9, gated on picture mode 0x6f). RAW Data Edit's two saved settings sets have their own copies
of that rule, untouched by L6j:

  record 0x60372e98: setting 0x1f1 (WB of set 1), condition picture mode 0x1f9 == 9 (Color Creator)
  record 0x60372eac: setting 0x1f2 (WB of set 2), condition picture mode 0x1fa == 9
  each maps all 13 WB values -> 0 (Auto)

L6n zeroes their group counts (record +8, `0001 -> 0000`), exactly as L6j did for setting 9, so the
rules never match (notes/39). Both bytes sit in the same 512-B sector as L6j's edits (0x60372e00).

L6n also gates the distance bar on the lens connection (2026-12-15): hud_update reads the lens record
through the stock lens_info_get(0) (0x6014ff1b), which returns 0 when no electronic lens is connected
(the flag at 0xa1c00364, the same test as api_rec_Get_LensConnection), instead of reading the pointer
at 0xa1c00608 directly. A manual lens then takes the bar's existing "no data" path and hides it. The
bar's .text (sec4 "aud ..." cave) is rebuilt from cc_profiles/hud_dof.s by build_hud_dof.py; its old
edits are dropped and re-emitted, L6l's exit jump at 0x60d94b37 kept.

  python -I cc_profiles/make_l6n.py                         # write patch/L6n.json, check it
  python -I cc_profiles/make_l6n.py --build build/L6n --ram-slices
      # also the image, DCOLYMP/E1184100.BIN and the slices RWU.BIN (L6n) / RWS.BIN (L6m) for the
      # WB sector, and LGnU.BIN / LGnS.BIN for the bar's changed sectors
"""
import argparse
import copy
import hashlib
import json
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "cc_profiles"))
import make_wb_unlock as l6j  # noqa: E402  (build(), file paths; its main() is not run)
import build_hud_dof as hud    # noqa: E402  (build() assembles hud_dof.s into cc_profiles/build/hud_dof)

BASE_STEP, STEP = "L6m", "L6n"
RULES = {0x60372E98: (0x1F1, 0x1F9), 0x60372EAC: (0x1F2, 0x1FA)}   # record: (setting, picture-mode prop)
CC = 9
HUD_TEXT, HUD_ROOM = hud.CAVE1_TEXT, hud.CAVE1_STR + hud.CAVE1_LEN - hud.CAVE1_TEXT   # 0x60d94af0, 981 B
HUD_SECTIONS = {"hud_ro.bin": hud.CAVE2_RO, "hud_text2.bin": hud.CAVE3_TEXT, "hud_ro2.bin": hud.CAVE4_RO,
                "hud_ro3.bin": hud.CAVE5_RO, "hud_ro4.bin": hud.CAVE6_RO, "hud_ro5.bin": hud.CAVE7_RO}
L6L_EXIT, L6L_EXIT_LEN = 0x60D94B37, 5        # hud_hook's exit jmp, sent to arrow_post by L6l
HUD_UPDATE = 0x60D94B3C                       # hud_update: hud_hook before it is unchanged
GATE_AT = 0x60D94C1E                          # the lens_info_get call (2 B longer than the old load)
GATE_TESTED = "d68b742507f419af"              # sha256 of the gated hud .text (om-emu)
# the bar's transparent placeholder: the widget table (.rodata2) and the 1 x 1 image (.rodata3) change
PLACEHOLDER = {"hud_ro2.bin": "f25e8174eff73897", "hud_ro3.bin": "b0fc917a65253bab"}   # sha256 prefixes (camera-tested)
NOTES = ("L6n = L6m + WB unlocked in RAW Data Edit's Color Creator: the restriction records for the "
         "two RAW Data Edit settings sets (0x60372e98 setting 0x1f1 / prop 0x1f9, 0x60372eac setting "
         "0x1f2 / prop 0x1fa) get group count 0, as L6j did for shooting WB (notes/39). Plus the distance "
         "bar gated on the lens connection: hud_update reads the lens record through lens_info_get(0) "
         "(0x6014ff1b, 0 when no electronic lens), so a manual lens hides the bar. The bar widget starts on a 1 x 1 "
         "transparent image (.rodata3) instead of stock image 1147 (the mode letter P) until its first render.")
sha = lambda b: hashlib.sha256(b).hexdigest()


def gate_bar(r2, old, stock, base):
    """Replace the bar's .text edits with the lens-gated build; returns the set of image offsets changed."""
    hud.build()
    d = hud.BUILD
    text = bytearray((d / "hud_text.bin").read_bytes())
    assert sha(text).startswith(GATE_TESTED), f"hud .text {sha(text)[:16]} is not the tested {GATE_TESTED}"
    assert len(text) <= HUD_ROOM, f"hud .text {len(text)} > {HUD_ROOM}"
    ranges = []
    for name, at in HUD_SECTIONS.items():         # every other bar section is unchanged
        b = (d / name).read_bytes()
        if name in PLACEHOLDER:
            want = PLACEHOLDER[name]
            assert want is None or sha(b).startswith(want), f"{name} {sha(b)[:16]} is not the tested {want}"
            ranges.append((at, b))
            continue
        assert old[at - base:at - base + len(b)] == b, f"{name} differs from {BASE_STEP}"
    x = L6L_EXIT - HUD_TEXT
    text[x:x + L6L_EXIT_LEN] = old[L6L_EXIT - base:L6L_EXIT - base + L6L_EXIT_LEN]
    lo, hi = HUD_TEXT, HUD_TEXT + HUD_ROOM
    ranges.append((lo, bytes(text) + bytes(stock[lo + len(text) - base:hi - base])))   # the whole .text cave
    keep, runs, gate = [], [], {HUD_UPDATE - base + k for k in range(hi - HUD_UPDATE)}
    for e in r2["edits"]:
        a, n = int(e["addr"], 16), len(e["new"]) // 2
        inside = [(at, b) for at, b in ranges if at <= a and a + n <= at + len(b)]
        if inside:
            continue                              # an old edit in a rebuilt section: re-emitted below
        for at, b in ranges:
            assert a + n <= at or a >= at + len(b), f"edit {e['addr']} straddles the section at {at:#x}"
        keep.append(e)
    for at, b in ranges:
        s = stock[at - base:at - base + len(b)]
        i = 0
        while i < len(b):                         # only bytes that differ from stock (our bytes)
            if b[i] == s[i]:
                i += 1
                continue
            j = i
            while j < len(b) and b[j] != s[j]:
                j += 1
            runs.append({"addr": hex(at + i), "new": bytes(b[i:j]).hex()})
            i = j
        if at != lo:
            gate |= {at - base + k for k in range(len(b))}
    r2["edits"] = keep + runs
    return gate


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, default=ROOT / "patch", help="recipe folder (default patch/)")
    ap.add_argument("--build", type=Path, help="also write the main image and update file here")
    ap.add_argument("--ram-slices", action="store_true", help="with --build: also RWU.BIN / RWS.BIN")
    a = ap.parse_args()

    r = json.loads((ROOT / "patch" / f"{BASE_STEP}.json").read_text())
    base = int(r["base"], 16)
    em5, pf = l6j.EM5II.read_bytes(), l6j.PENF.read_bytes()
    if sha(em5) != r["inputs"]["em5ii"]["sha256"] or sha(pf) != r["inputs"]["penf"]["sha256"]:
        sys.exit("the files in firmware/ are not the official E-M5 II 4.1 / PEN-F 3.1 files")
    block = l6j.repack.parse(em5)[0]
    penf = l6j.repack.parse(pf)[0].payload
    old = l6j.build(r, block, penf)
    assert sha(old) == r["patched_main_sha256"], f"{BASE_STEP} recipe does not rebuild"

    u16 = lambda b, x: struct.unpack_from("<H", b, x - base)[0]
    u32 = lambda b, x: struct.unpack_from("<I", b, x - base)[0]
    for rec, (sid, prop) in RULES.items():
        assert u16(old, rec) == sid and u16(old, rec + 8) == 1, f"record {rec:#x}"
        g = u32(old, rec + 4)
        cond, ncond, nmap = u32(old, g), u16(old, g + 4), u16(old, g + 12)
        assert ncond == 1 and u16(old, cond) == prop and u16(old, cond + 2) == CC and nmap == 13, f"{rec:#x} rule"
        assert old[rec + 8 - base:rec + 10 - base] == block.payload[rec + 8 - base:rec + 10 - base], "not stock"

    r2 = copy.deepcopy(r)
    r2["step"] = STEP
    r2["edits"] += [{"addr": hex(rec + 8), "new": "0000"} for rec in RULES]
    gate = gate_bar(r2, old, block.payload, base)
    img = l6j.build(r2, block, penf)
    changed = {i for i in range(len(img)) if img[i] != old[i]}
    wb = {rec + 8 - base for rec in RULES}
    assert wb <= changed and changed - wb <= gate, [hex(base + i) for i in sorted(changed - wb - gate)][:8]
    assert not {i for i in changed if HUD_TEXT - base <= i < HUD_UPDATE - base}, "hud_hook changed"
    assert img[GATE_AT - base:GATE_AT - base + 8] == bytes.fromhex("00ddfcb23bff8008"), "the lens_info_get call"
    update = l6j.repack.reconstruct([l6j.repack.replace_payload(block, img)])
    assert l6j.repack.parse(update)[0].payload == img, "update file does not read back"
    r2["patched_main_sha256"], r2["update_sha256"] = sha(img), sha(update)
    r2["notes"] = NOTES

    a.out.mkdir(parents=True, exist_ok=True)
    dst = a.out / f"{STEP}.json"
    dst.write_text(json.dumps(r2, indent=1) + "\n")
    print(f"wrote {dst}: {BASE_STEP} + group count 0 at "
          f"{', '.join(hex(rec + 8) for rec in RULES)} + bar lens gate from {GATE_AT:#x}; {len(changed)} bytes differ; "
          f"main sha256 {sha(img)[:16]}; update sha256 {sha(update)[:16]}")

    if a.build:
        (a.build / "SD card/DCOLYMP").mkdir(parents=True, exist_ok=True)
        (a.build / "main.decoded.bin").write_bytes(img)
        (a.build / "SD card/DCOLYMP/E1184100.BIN").write_bytes(update)
        print(f"wrote {a.build}/main.decoded.bin and SD card/DCOLYMP/E1184100.BIN")
        if a.ram_slices:
            x = min(RULES) & ~0x1FF
            s = x - base
            (a.build / "RWU.BIN").write_bytes(img[s:s + 512])
            (a.build / "RWS.BIN").write_bytes(old[s:s + 512])
            n = sum(img[s + i] != old[s + i] for i in range(512))
            print(f"RWU.BIN {sha(img[s:s + 512])[:16]} / RWS.BIN {sha(old[s:s + 512])[:16]}: sector {x:#x} "
                  f"(memload at {(x & 0x1FFFFFFF) | 0xA0000000:#x}), {n} bytes differ")
            secs = sorted({(base + i) & ~0x1FF for i in changed - wb})
            for k, x in enumerate(secs):          # the bar's sectors, in address order (load last = lowest)
                s = x - base
                n = sum(img[s + i] != old[s + i] for i in range(512))
                (a.build / f"LG{k}U.BIN").write_bytes(img[s:s + 512])
                (a.build / f"LG{k}S.BIN").write_bytes(old[s:s + 512])
                print(f"LG{k}U.BIN {sha(img[s:s + 512])[:16]} / LG{k}S.BIN {sha(old[s:s + 512])[:16]}: "
                      f"sector {x:#x} (memload at {(x & 0x1FFFFFFF) | 0xA0000000:#x}), {n} bytes differ")
    return 0


if __name__ == "__main__":
    sys.exit(main())

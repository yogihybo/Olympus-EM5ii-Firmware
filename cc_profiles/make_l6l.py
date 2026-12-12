#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""make_l6l.py — build ladder step L6l (a factory-style UP arrow over the Color Creator icon)
from the L6k recipe, and optionally its RAM-test slices.

L6k made UP on Color Creator in the Super Control Panel's Picture Mode bar open the wheel, with a
white ▲ appended to the label text. L6l replaces that text hint with the firmware's own yellow-green
▲ image (747, 24 x 10, the colour of the bar's end arrows), drawn under the bar's top line and
directly above the highlighted Color Creator icon, wherever the strip has scrolled it (notes/42).

Changes from L6k:
  - L6k's text hint is removed: GetString 0x60bc57e0 jumps to L6g's 0x605f6440 again and hint_hook's
    228 B at 0x60644900 go back to the stock help text.
  - l6l_arrow.S at 0x60644a00 (in the same imgbuff help text, past the old hint), with seven 88-B
    image-item descriptors copied from the stock 0x60e39d90 (image 747) with ids 0x7a00+k, rects
    and flags 9 (visible: on the camera an image item created hidden never draws; arrow_post hides
    the others straight after creating them).
  - 0x60d94b37: hud_hook's exit `jmp 0x60bb43e3` -> `jmp arrow_post` (creates the arrows once in a
    bar state, then resumes at 0x60bb43e3).
  - 0x60cd8fe9: the set-image-by-id helper's `call 0x60bf082c,[d2,d3,a2,a3],24` (SetHandle's body)
    -> `call sh_hook,[d2,d3,a2,a3],24` (shows arrow k when strip slot k gets the highlighted Color
    Creator icon 3440 in the Picture Mode bar, hides it otherwise, then goes on into 0x60bf082c).

  python -I cc_profiles/make_l6l.py                         # write patch/L6l.json, check it
  python -I cc_profiles/make_l6l.py --build build/L6l --ram-slices
      # also the image, DCOLYMP/E1184100.BIN and 512-B slices <name>U.BIN (L6l) / <name>S.BIN (L6k)
      # for a RAM test over L6k, in load order (GS first: L6k's hint must be unhooked before
      # anything else changes; HX last: it switches the arrows on).

Needs the official files in firmware/ and the MN10300 binutils (C:/msys64/opt/mn10300/bin).
"""
import argparse
import copy
import hashlib
import json
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "cc_profiles"))
import make_wb_unlock as l6j  # noqa: E402  (build(), file paths; its main() is not run)

MN = Path("C:/msys64/opt/mn10300/bin")
BASE_STEP, STEP = "L6k", "L6l"
HELP, HELP_LEN = 0x606447E8, 2663
HINT_AT, HINT_LEN = 0x60644900, 228          # L6k's hint_hook, removed
ARROW_AT = 0x60644A00
GETSTRING, PBN = 0x60BC57E0, 0x605F6440
HUD_EXIT, EVF_RESUME = 0x60D94B37, 0x60BB43E3
SI_CALL, SH_BODY = 0x60CD8FE9, 0x60BF082C
SI_STOCK = bytes.fromhex("dd4378f1fff018")    # call 0x60bf082c,[d2,d3,a2,a3],24
DESC_SRC, DESC_SRC_ID, DESC_SIZE, NARROW, ARROW_ID = 0x60E39D90, 2228, 88, 7, 0x7A00
SYMS = {"GetGScreen": 0x60BDC5F1, "GetChild": 0x60BB9838, "getset": 0x60B923F1,
        "CreateInstance": 0x60BDC608, "AddChild": 0x60BB9761, "OnCreate": 0x60BBB0C3,
        "SetVisible": 0x60CD8F7C, "EVF_RESUME": EVF_RESUME, "SH_BODY": SH_BODY}
# RAM-tested on the camera 2026-12-13 (arrow over Color Creator only, UP opens the wheel): sha256
# prefix of the arrow block as loaded (code + filled descriptors)
TESTED = "5158de8de248a2b9"
# RAM-test load order over L6k: unhook the old hint, its text back, the arrow code, then the hooks
SLICES = [("GS", GETSTRING), ("UP", HINT_AT), ("AA", ARROW_AT), ("AC", ARROW_AT + 0x200),
          ("AE", ARROW_AT + 0x400), ("SI", SI_CALL), ("HX", HUD_EXIT)]
NOTES = ("L6l = L6k with the UP hint as the firmware's yellow-green arrow image above the "
         "highlighted Color Creator icon instead of a text icon in the label (notes/42). "
         "RAM-tested on the camera 2026-12-13: PASS.")
sha = lambda b: hashlib.sha256(b).hexdigest()
jmp = lambda frm, to: b"\xdc" + struct.pack("<i", to - frm)


def assemble(src, at, entry):
    """-> (bytes, {symbol: address})"""
    with tempfile.TemporaryDirectory() as t:
        o, e, b = (str(Path(t) / n) for n in ("a.o", "a.elf", "a.bin"))
        subprocess.run([str(MN / "mn10300-elf-as.exe"), "-o", o, str(ROOT / "cc_profiles" / src)], check=True)
        ds = [f"--defsym={k}={v:#x}" for k, v in SYMS.items()]
        subprocess.run([str(MN / "mn10300-elf-ld.exe"), f"-Ttext={at:#x}", "-e", entry, *ds, "-o", e, o], check=True)
        subprocess.run([str(MN / "mn10300-elf-objcopy.exe"), "-O", "binary", "-j", ".text", e, b], check=True)
        nm = subprocess.run([str(MN / "mn10300-elf-nm.exe"), e], check=True, capture_output=True, text=True).stdout
        syms = {p[2]: int(p[0], 16) for p in (ln.split() for ln in nm.splitlines()) if len(p) == 3}
        return Path(b).read_bytes(), syms


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, default=ROOT / "patch", help="recipe folder (default patch/)")
    ap.add_argument("--build", type=Path, help="also write the main image and update file here")
    ap.add_argument("--ram-slices", action="store_true", help="with --build: also the sector slices")
    a = ap.parse_args()

    r = json.loads((ROOT / "patch" / f"{BASE_STEP}.json").read_text())
    base = int(r["base"], 16)
    em5, pf = l6j.EM5II.read_bytes(), l6j.PENF.read_bytes()
    if sha(em5) != r["inputs"]["em5ii"]["sha256"] or sha(pf) != r["inputs"]["penf"]["sha256"]:
        sys.exit("the files in firmware/ are not the official E-M5 II 4.1 / PEN-F 3.1 files")
    block = l6j.repack.parse(em5)[0]
    stock = block.payload
    penf = l6j.repack.parse(pf)[0].payload
    old = l6j.build(r, block, penf)
    assert sha(old) == r["patched_main_sha256"], f"{BASE_STEP} recipe does not rebuild"
    off = lambda x: x - base

    code, syms = assemble("l6l_arrow.S", ARROW_AT, "arrow_post")
    descs, rects, sh = syms["descs"], syms["rects"], syms["sh_hook"]
    assert syms["arrow_post"] == ARROW_AT and descs + NARROW * DESC_SIZE == ARROW_AT + len(code)
    assert ARROW_AT + len(code) <= HELP + HELP_LEN, "arrow code leaves the help text"

    # stock / L6k checks
    assert all(0x09 <= c < 0x7F for c in stock[off(HELP):off(HELP) + HELP_LEN]), "help string is not plain text"
    assert old[off(GETSTRING):off(GETSTRING) + 5] == jmp(GETSTRING, HINT_AT), "L6k's GetString jump"
    assert old[off(HUD_EXIT):off(HUD_EXIT) + 5] == jmp(HUD_EXIT, EVF_RESUME), "hud_hook's exit jump"
    assert old[off(SI_CALL):off(SI_CALL) + 7] == SI_STOCK, "set-image call"
    d = stock[off(DESC_SRC):off(DESC_SRC) + DESC_SIZE]
    assert struct.unpack_from("<HH", d) == (0x8003, DESC_SRC_ID) and old[off(DESC_SRC):off(DESC_SRC) + DESC_SIZE] == d

    r2 = copy.deepcopy(r)
    r2["step"] = STEP
    # L6k's text hint and its GetString jump (L6g's own edit at GETSTRING stays)
    gone = [{"addr": hex(HINT_AT), "len": HINT_LEN}, {"addr": hex(GETSTRING), "new": jmp(GETSTRING, HINT_AT).hex()}]
    keep = []
    for e in r2["edits"]:
        hit = [g for g in gone if g["addr"] == e["addr"] and g.get("new", e["new"]) == e["new"]
               and len(e["new"]) // 2 == g.get("len", len(e["new"]) // 2)]
        if not hit:
            keep.append(e)
    assert len(r2["edits"]) - len(keep) == 2, "L6k's hint edits not found"
    r2["edits"] = keep
    r2.setdefault("stock_copies", [])
    new_edits = [(ARROW_AT, code[:descs - ARROW_AT])]
    for k in range(NARROW):
        at = descs + DESC_SIZE * k
        r2["stock_copies"].append({"to": hex(at), "from": hex(DESC_SRC), "len": DESC_SIZE, "what": f"UP arrow {k} descriptor (image 747)"})
        new_edits += [(at + 2, struct.pack("<HI", ARROW_ID + k, rects + 16 * k)), (at + 8, struct.pack("<H", 9))]
    new_edits += [(HUD_EXIT, jmp(HUD_EXIT, ARROW_AT)),
                  (SI_CALL, b"\xdd" + struct.pack("<i", sh - SI_CALL) + b"\xf0\x18")]
    r2["edits"] += [{"addr": hex(x), "new": b.hex()} for x, b in new_edits]
    img = l6j.build(r2, block, penf)
    update = l6j.repack.reconstruct([l6j.repack.replace_payload(block, img)])
    assert l6j.repack.parse(update)[0].payload == img, "update file does not read back"

    # results: the arrow block equals the assembled code with the descriptors filled in
    full = bytearray(code)
    for k in range(NARROW):
        o = descs - ARROW_AT + DESC_SIZE * k
        full[o:o + DESC_SIZE] = d
        struct.pack_into("<HHIH", full, o, 0x8003, ARROW_ID + k, rects + 16 * k, 9)
    assert img[off(ARROW_AT):off(ARROW_AT) + len(full)] == bytes(full)
    assert sha(full).startswith(TESTED), f"arrow block {sha(full)[:16]} is not the RAM-tested {TESTED}"
    assert img[off(GETSTRING):off(GETSTRING) + 5] == jmp(GETSTRING, PBN), "GetString is not back on L6g"
    assert img[off(HINT_AT):off(HINT_AT) + HINT_LEN] == stock[off(HINT_AT):off(HINT_AT) + HINT_LEN]
    allowed = set(range(off(GETSTRING), off(GETSTRING) + 5)) | set(range(off(HINT_AT), off(HINT_AT) + HINT_LEN))
    allowed |= set(range(off(ARROW_AT), off(ARROW_AT) + len(full)))
    allowed |= set(range(off(HUD_EXIT), off(HUD_EXIT) + 5)) | set(range(off(SI_CALL), off(SI_CALL) + 7))
    changed = {i for i in range(len(img)) if img[i] != old[i]}
    assert changed <= allowed, f"unexpected changes at {[hex(base + i) for i in sorted(changed - allowed)][:8]}"
    r2["patched_main_sha256"], r2["update_sha256"] = sha(img), sha(update)
    r2["notes"] = NOTES

    a.out.mkdir(parents=True, exist_ok=True)
    dst = a.out / f"{STEP}.json"
    dst.write_text(json.dumps(r2, indent=1) + "\n")
    print(f"wrote {dst}: {BASE_STEP} - text hint + arrow ({len(full)} B at {ARROW_AT:#x}, sh_hook {sh:#x}); "
          f"{len(changed)} bytes differ from {BASE_STEP}; code sha {sha(full)[:16]}; update sha256 {sha(update)[:16]}")

    if a.build:
        (a.build / "SD card/DCOLYMP").mkdir(parents=True, exist_ok=True)
        (a.build / "main.decoded.bin").write_bytes(img)
        (a.build / "SD card/DCOLYMP/E1184100.BIN").write_bytes(update)
        print(f"wrote {a.build}/main.decoded.bin and SD card/DCOLYMP/E1184100.BIN")
        if a.ram_slices:
            for name, x in SLICES:
                s = off(x & ~0x1FF)
                n = sum(img[s + i] != old[s + i] for i in range(512))
                (a.build / f"{name}U.BIN").write_bytes(img[s:s + 512])
                (a.build / f"{name}S.BIN").write_bytes(old[s:s + 512])
                print(f"{name}U.BIN {sha(img[s:s + 512])[:16]}: sector {x & ~0x1FF:#x} "
                      f"(memload at {((x & ~0x1FF) & 0x1FFFFFFF) | 0xA0000000:#x}), {n} bytes differ")
    return 0


if __name__ == "__main__":
    sys.exit(main())

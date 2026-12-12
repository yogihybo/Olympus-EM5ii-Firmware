#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""make_l6k.py — build ladder step L6k (UP opens the Color Creator wheel, with an UP hint)
from the L6j recipe, and optionally its RAM-test slices.

In the Super Control Panel's Picture Mode bar (GUI state 0x0407) with Color Creator
highlighted, UP opens the Color Creator wheel (Screen 129), the way Fn2 does when its
Multifunction choice is Color Creator, and the bar's label reads "Color Creator ▲" (or
"<look name> ▲" with LOOKS.BIN). notes/42 has the key path and how this was found.

Edits on top of L6j (all RAM-tested on the camera 2026-12-13, notes/42):
  1. l6k_up.S  -> 0x60644880  GUI half: fills the direct-select request (0x60ba071a, code 0x2e)
                              and sends EVT_START_DIRECT_SELECT (0x60b93fc7), as Fn2's release does
  2. l6k_hint.S -> 0x60644900 GetString front: appends " @A067@" (UP-key icon) to string 1270
                              in the Picture Mode bar; everything else goes on to 0x605f6440
  3. 0x60dcd018: UP's GUI handler word in table 0x60dccfcc (entry 4), 0 -> 0x60644880
  4. 0x60f80760: the bar's 0x9713 menu slot, 0x60cb81fc (`return 0`) -> 0x60c60b4a (live view's
                 handler: `return 0x0201`, DIRECT_PREPARE)
  5. 0x60bc57e0: GetString's first instruction, L6g's `jmp 0x605f6440` -> `jmp 0x60644900`
  6. 0x606447fa: NUL after "** imgbuff mode **": edits 1-2 sit in the rest of that debug-shell
                 help string (printed by 0x60530dec), so the shell now prints only its title
                 (the same reclaim rule as notes/23). The only edit not in the RAM test.

  python -I cc_profiles/make_l6k.py                         # write patch/L6k.json, check it
  python -I cc_profiles/make_l6k.py --build build/L6k --ram-slices
      # also the patched main image, DCOLYMP/E1184100.BIN and 512-B slices (L6k / L6j)
      # for the five sectors: <name>U.BIN / <name>S.BIN, memload at the uncached alias.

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
BASE_STEP, STEP = "L6j", "L6k"
HELP, HELP_HEAD = 0x606447E8, b"** imgbuff mode **\n"
UP_AT, HINT_AT = 0x60644880, 0x60644900
GUI_WORD, MENU_SLOT = 0x60DCD018, 0x60F80760
BAR_9713, LIVE_9713 = 0x60CB81FC, 0x60C60B4A
GETSTRING, PBN = 0x60BC57E0, 0x605F6440
SYMS = {"getset": 0x60B923F1, "mfa_setup": 0x60BA071A, "gui_goto": 0x60B93FC7, "chain": PBN}
# RAM-tested code (camera, 2026-12-13): sha256 prefixes of the assembled bytes
TESTED = {"l6k_up.S": "b76d27fa9fab5b97", "l6k_hint.S": "6783dc3139093241"}
SLICES = [("UP", UP_AT), ("TB", GUI_WORD), ("MS", MENU_SLOT), ("GS", GETSTRING)]
NOTES = ("L6k = L6j + UP on the Picture Mode bar opens the Color Creator wheel, and the bar's "
         "label shows the UP icon (notes/42). RAM-tested on the camera 2026-12-13: PASS.")
sha = lambda b: hashlib.sha256(b).hexdigest()
jmp = lambda frm, to: b"\xdc" + struct.pack("<i", to - frm)


def assemble(src, at, entry):
    with tempfile.TemporaryDirectory() as t:
        o, e, b = (str(Path(t) / n) for n in ("a.o", "a.elf", "a.bin"))
        subprocess.run([str(MN / "mn10300-elf-as.exe"), "-o", o, str(ROOT / "cc_profiles" / src)], check=True)
        ds = [f"--defsym={k}={v:#x}" for k, v in SYMS.items()]
        subprocess.run([str(MN / "mn10300-elf-ld.exe"), f"-Ttext={at:#x}", "-e", entry, *ds, "-o", e, o], check=True)
        subprocess.run([str(MN / "mn10300-elf-objcopy.exe"), "-O", "binary", e, b], check=True)
        return Path(b).read_bytes()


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
    penf = l6j.repack.parse(pf)[0].payload
    old = l6j.build(r, block, penf)
    assert sha(old) == r["patched_main_sha256"], f"{BASE_STEP} recipe does not rebuild"
    off = lambda x: x - base
    u32 = lambda x: struct.unpack_from("<I", old, off(x))[0]

    up = assemble("l6k_up.S", UP_AT, "up_gui")
    hint = assemble("l6k_hint.S", HINT_AT, "hint_hook")
    for name, code in (("l6k_up.S", up), ("l6k_hint.S", hint)):
        if TESTED[name]:
            assert sha(code).startswith(TESTED[name]), f"{name} is not the RAM-tested code"
    assert UP_AT + len(up) <= HINT_AT and HINT_AT + len(hint) <= (UP_AT | 0x1FF) + 1, "code leaves its sector"

    # stock checks
    h = off(HELP)
    assert old[h:h + len(HELP_HEAD)] == HELP_HEAD and old[h + 2663] == 0, "help string moved"
    assert all(0x09 <= c < 0x7F for c in old[h:h + 2663]), "help string is not plain text"
    assert struct.unpack_from("<4I", old, off(GUI_WORD - 12)) == (0x01000006, 8, 1, 0), "UP's GUI entry"
    assert u32(MENU_SLOT) == BAR_9713, "bar 0x9713 slot"
    assert old[off(BAR_9713):off(BAR_9713) + 4] == bytes.fromhex("00de0000"), "clr d0; retf"
    assert old[off(LIVE_9713):off(LIVE_9713) + 6] == bytes.fromhex("2c0102de0000"), "mov 0x201,d0; retf"
    assert old[off(GETSTRING):off(GETSTRING) + 5] == jmp(GETSTRING, PBN), "L6g's GetString jmp"

    edits = [
        (HELP + len(HELP_HEAD) - 1, b"\x00"),
        (UP_AT, up),
        (HINT_AT, hint),
        (GUI_WORD, struct.pack("<I", UP_AT)),
        (MENU_SLOT, struct.pack("<I", LIVE_9713)),
        (GETSTRING, jmp(GETSTRING, HINT_AT)),
    ]
    r2 = copy.deepcopy(r)
    r2["step"] = STEP
    r2["edits"] += [{"addr": hex(x), "new": b.hex()} for x, b in edits]
    img = l6j.build(r2, block, penf)
    update = l6j.repack.reconstruct([l6j.repack.replace_payload(block, img)])
    assert l6j.repack.parse(update)[0].payload == img, "update file does not read back"
    allowed = set()
    for x, b in edits:
        allowed |= set(range(off(x), off(x) + len(b)))
    changed = {i for i in range(len(img)) if img[i] != old[i]}
    assert changed <= allowed, f"unexpected byte changes at {[hex(base + i) for i in sorted(changed - allowed)][:8]}"
    r2["patched_main_sha256"], r2["update_sha256"] = sha(img), sha(update)
    r2["notes"] = NOTES

    a.out.mkdir(parents=True, exist_ok=True)
    dst = a.out / f"{STEP}.json"
    dst.write_text(json.dumps(r2, indent=1) + "\n")
    print(f"wrote {dst}: {BASE_STEP} + {len(edits)} edits ({len(changed)} bytes); up {len(up)} B sha "
          f"{sha(up)[:16]}, hint {len(hint)} B sha {sha(hint)[:16]}; update sha256 {sha(update)[:16]}")

    if a.build:
        (a.build / "SD card/DCOLYMP").mkdir(parents=True, exist_ok=True)
        (a.build / "main.decoded.bin").write_bytes(img)
        (a.build / "SD card/DCOLYMP/E1184100.BIN").write_bytes(update)
        print(f"wrote {a.build}/main.decoded.bin and SD card/DCOLYMP/E1184100.BIN")
        if a.ram_slices:
            for name, x in SLICES:
                s = off(x & ~0x1FF)
                (a.build / f"{name}U.BIN").write_bytes(img[s:s + 512])
                (a.build / f"{name}S.BIN").write_bytes(old[s:s + 512])
                print(f"{name}U.BIN {sha(img[s:s + 512])[:16]}: sector {x & ~0x1FF:#x} "
                      f"(memload at {((x & ~0x1FF) & 0x1FFFFFFF) | 0xA0000000:#x})")
    return 0


if __name__ == "__main__":
    sys.exit(main())

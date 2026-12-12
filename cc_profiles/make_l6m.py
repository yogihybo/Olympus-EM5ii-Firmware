#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""make_l6m.py — build ladder step L6m (MENU on the Color Creator screen keeps Color Creator) from the
L6l recipe, and optionally its RAM-test slice.

Stock firmware treats MENU on the Color Creator screen (Fn2's wheel, and L6k's UP) as "cancel": it puts
the picture mode back to the one saved in setting 1512 when the screen opened (0x60ccd2bf), or to
Natural (1) if that is not allowed. But the screen saves the mode only when it was not Color Creator
already (0x60ccd899: `cmp 21,d0; beq 0x60ccd8b0`), so opened from Color Creator, MENU restores a stale
1512, usually Natural (two other routines reset 1512 to 1). L6m drops that `beq` (two `nop`s), so the
screen always saves the current mode: opened from Color Creator, MENU leaves Color Creator; opened
from another mode, MENU goes back to it as in stock (notes/42).

It also keeps the stock "Quit [MENU]" hint on the wheel, which hook 9b's look name replaced: the label
reads "Quit [MENU] 01: Velvia". l6m_wheel.S (two stubs in the imgbuff help text after the L6l arrow)
writes the prefix "Quit @A025@ " and is reached by a `jmp` from the hook's two text starts
(0x60fe241e: look name; 0x60fe23ed: "BW: Slots 01-10").

  python -I cc_profiles/make_l6m.py                         # write patch/L6m.json, check it
  python -I cc_profiles/make_l6m.py --build build/L6m --ram-slices
      # also the image, DCOLYMP/E1184100.BIN and the 512-B slices (L6m U / L6l S, in load order):
      # WQ (the stubs, 0x60644e00), PM (MENU fix), WB and WN (the hook's two jmps)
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

BASE_STEP, STEP = "L6l", "L6m"
SKIP_AT = 0x60CCD899                       # cmp 21,d0 ; beq 0x60ccd8b0
SKIP_STOCK, SKIP_NEW = bytes.fromhex("a015c815"), bytes.fromhex("a015cbcb")
WQ_AT, HELP_END = 0x60644EA0, 0x6064524F
NAME_SITE, NAME_BACK, NAME_ORIG = 0x60FE241E, 0x60FE2424, bytes.fromhex("982008f843fd")
BW_SITE, BW_BACK, BW_ORIG = 0x60FE23ED, 0x60FE23F8, bytes.fromhex("9c2008fcddee27fe60850f")
SYMS = {"t2_ascii_to_u16": 0x60FE222A, "WH_BW_HINT": 0x60FE27EE,
        "WQ_NAME_BACK": NAME_BACK, "WQ_BW_BACK": BW_BACK}
MN = Path("C:/msys64/opt/mn10300/bin")
# RAM-tested on the camera 2026-12-13 (label "Quit [MENU] 01: Velvia", MENU keeps Color Creator /
# returns to the earlier mode): sha256 prefix of the assembled stubs
TESTED = "84302633cca044f5"
NOTES = ("L6m = L6l + MENU on the Color Creator screen keeps Color Creator when it was opened from "
         "Color Creator (the screen always saves the current picture mode to setting 1512), and the "
         "wheel keeps the stock \"Quit [MENU]\" hint before the look name (notes/42). "
         "RAM-tested on the camera 2026-12-13: PASS.")
jmp = lambda frm, to: b"\xdc" + struct.pack("<i", to - frm)


def assemble(src, at, entry):
    with tempfile.TemporaryDirectory() as t:
        o, e, b = (str(Path(t) / n) for n in ("a.o", "a.elf", "a.bin"))
        subprocess.run([str(MN / "mn10300-elf-as.exe"), "-o", o, str(ROOT / "cc_profiles" / src)], check=True)
        ds = [f"--defsym={k}={v:#x}" for k, v in SYMS.items()]
        subprocess.run([str(MN / "mn10300-elf-ld.exe"), f"-Ttext={at:#x}", "-e", entry, *ds, "-o", e, o], check=True)
        subprocess.run([str(MN / "mn10300-elf-objcopy.exe"), "-O", "binary", "-j", ".text", e, b], check=True)
        nm = subprocess.run([str(MN / "mn10300-elf-nm.exe"), e], check=True, capture_output=True, text=True).stdout
        return Path(b).read_bytes(), {p[2]: int(p[0], 16) for p in (l.split() for l in nm.splitlines()) if len(p) == 3}
sha = lambda b: hashlib.sha256(b).hexdigest()


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, default=ROOT / "patch", help="recipe folder (default patch/)")
    ap.add_argument("--build", type=Path, help="also write the main image and update file here")
    ap.add_argument("--ram-slices", action="store_true", help="with --build: also PMU.BIN / PMS.BIN")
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
    o = SKIP_AT - base
    assert block.payload[o:o + 4] == SKIP_STOCK and old[o:o + 4] == SKIP_STOCK, "the skip branch"

    code, syms = assemble("l6m_wheel.S", WQ_AT, "wq_name")
    assert syms["wq_name"] == WQ_AT and WQ_AT + len(code) <= HELP_END
    assert sha(code).startswith(TESTED), f"stubs {sha(code)[:16]} are not the RAM-tested {TESTED}"
    off = lambda x: x - base
    assert all(0x09 <= c < 0x7F for c in block.payload[off(WQ_AT):off(WQ_AT) + len(code)]), "not help text"
    assert old[off(WQ_AT):off(WQ_AT) + len(code)] == block.payload[off(WQ_AT):off(WQ_AT) + len(code)]
    assert old[off(NAME_SITE):off(NAME_SITE) + 6] == NAME_ORIG, "the hook's name start"
    assert old[off(BW_SITE):off(BW_SITE) + 11] == BW_ORIG, "the hook's BW-hint start"

    r2 = copy.deepcopy(r)
    r2["step"] = STEP
    r2["edits"] += [{"addr": hex(SKIP_AT + 2), "new": SKIP_NEW[2:].hex()},
                    {"addr": hex(WQ_AT), "new": code.hex()},
                    {"addr": hex(NAME_SITE), "new": (jmp(NAME_SITE, syms["wq_name"]) + b"\xcb").hex()},
                    {"addr": hex(BW_SITE), "new": jmp(BW_SITE, syms["wq_bw"]).hex()}]
    img = l6j.build(r2, block, penf)
    allowed = {o + 2, o + 3} | set(range(off(WQ_AT), off(WQ_AT) + len(code)))
    allowed |= set(range(off(NAME_SITE), off(NAME_SITE) + 6)) | set(range(off(BW_SITE), off(BW_SITE) + 5))
    changed = {i for i in range(len(img)) if img[i] != old[i]}
    assert changed <= allowed, [hex(base + i) for i in sorted(changed - allowed)][:8]
    update = l6j.repack.reconstruct([l6j.repack.replace_payload(block, img)])
    assert l6j.repack.parse(update)[0].payload == img, "update file does not read back"
    r2["patched_main_sha256"], r2["update_sha256"] = sha(img), sha(update)
    r2["notes"] = NOTES

    a.out.mkdir(parents=True, exist_ok=True)
    dst = a.out / f"{STEP}.json"
    dst.write_text(json.dumps(r2, indent=1) + "\n")
    print(f"wrote {dst}: {BASE_STEP} + MENU fix at {SKIP_AT + 2:#x} + Quit stubs ({len(code)} B at {WQ_AT:#x}); "
          f"{len(changed)} bytes differ; stub sha {sha(code)[:16]}; update sha256 {sha(update)[:16]}")

    if a.build:
        (a.build / "SD card/DCOLYMP").mkdir(parents=True, exist_ok=True)
        (a.build / "main.decoded.bin").write_bytes(img)
        (a.build / "SD card/DCOLYMP/E1184100.BIN").write_bytes(update)
        print(f"wrote {a.build}/main.decoded.bin and SD card/DCOLYMP/E1184100.BIN")
        if a.ram_slices:
            for name, x in (("WQ", WQ_AT), ("PM", SKIP_AT), ("WB", BW_SITE), ("WN", NAME_SITE)):
                s = (x & ~0x1FF) - base
                n = sum(img[s + i] != old[s + i] for i in range(512))
                (a.build / f"{name}U.BIN").write_bytes(img[s:s + 512])
                (a.build / f"{name}S.BIN").write_bytes(old[s:s + 512])
                print(f"{name}U.BIN {sha(img[s:s + 512])[:16]}: sector {x & ~0x1FF:#x} "
                      f"(memload at {((x & ~0x1FF) & 0x1FFFFFFF) | 0xA0000000:#x}), {n} bytes differ")
    return 0


if __name__ == "__main__":
    sys.exit(main())

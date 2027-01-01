#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""em5ii_patch.py — build the Caduceus E-M5 Mark II firmware update on your own computer.

You supply the two official Olympus firmware files (this project cannot share them):
  OLY_E_118_4100_0000_0000.BIN   E-M5 Mark II firmware 4.1
  OLY_E_122_3101_0000_0000.BIN   PEN-F firmware 3.1 (544 bytes of its colour code are reused)

Put them next to this script (or in firmware/ or your Downloads folder) and run:
  python em5ii_patch.py                       (Windows: py em5ii_patch.py)
or name them:
  python em5ii_patch.py --em5ii PATH --penf PATH [--looks LOOKS.BIN] [--out FOLDER]

It checks both files, applies patch/<step>.json and writes, in the output folder:
  SD card/DCOLYMP/E1184100.BIN   the patched firmware update  -> copy to the SD card
  SD card/E118MOD/LOOKS.BIN      your looks (if a LOOKS.BIN was found or given)
  restore/E1184100.BIN           the stock firmware            -> keep, to go back to stock
Only Python 3.10+ is needed. Nothing is downloaded and the camera is never touched.
"""
import argparse
import hashlib
import json
import shutil
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / "encode"))
import repack  # noqa: E402

VERSION = "1.4.0-alpha.3"                         # as in CHANGELOG.md; change both together with RECIPE
RECIPE = HERE / "patch" / "L17g.json"


def sha(b):
    return hashlib.sha256(b).hexdigest()


def fail(msg):
    print(f"\nERROR: {msg}\nNothing was written.")
    sys.exit(1)


def find(name, given):
    if given:
        p = Path(given).expanduser()
        if not p.is_file():
            fail(f"{p} not found")
        return p
    for d in (Path.cwd(), HERE, HERE / "firmware", Path.home() / "Downloads"):
        if (d / name).is_file():
            return d / name
    fail(f"could not find {name}. Put it next to this script, in firmware/ or in Downloads, "
         f"or pass its path (see --help).")


def load(path, want, label):
    data = path.read_bytes()
    if len(data) != want["size"] or sha(data) != want["sha256"]:
        fail(f"{path} is not the official {label} file ({want['file']}).\n"
             f"       expected SHA-256 {want['sha256']}\n       got              {sha(data)}")
    print(f"  ok  {label}: {path}")
    return data


def find_looks(given):
    if given:
        p = Path(given).expanduser()
        if not p.is_file():
            fail(f"{p} not found")
        return p
    for p in (Path.cwd() / "LOOKS.BIN", HERE / "LOOKS.BIN"):
        if p.is_file():
            return p
    rel = sorted((HERE / "caduceus-ep7" / "releases").glob("*/card/EP7MOD/LOOKS.BIN"))
    return rel[-1] if rel else None


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--version", action="version", version=f"version {VERSION}, build {RECIPE.stem}")
    ap.add_argument("--em5ii", help="path to OLY_E_118_4100_0000_0000.BIN")
    ap.add_argument("--penf", help="path to OLY_E_122_3101_0000_0000.BIN")
    ap.add_argument("--looks", help="LOOKS.BIN from the Caduceus Control Panel (optional)")
    ap.add_argument("--out", default="E-M5II custom firmware", help="output folder (default: 'E-M5II custom firmware')")
    a = ap.parse_args()

    r = json.loads(RECIPE.read_text())
    print(f"{r['title']}\nversion {VERSION}, build {r['step']} (Setup > Firmware will show '{r['firmware_screen']}')\n")
    print("Checking the official files:")
    em5 = load(find(r["inputs"]["em5ii"]["file"], a.em5ii), r["inputs"]["em5ii"], "E-M5 Mark II 4.1")
    pf = load(find(r["inputs"]["penf"]["file"], a.penf), r["inputs"]["penf"], "PEN-F 3.1")

    print("\nPatching:")
    block = repack.parse(em5)[0]
    penf = repack.parse(pf)[0].payload
    base = int(r["base"], 16)
    if sha(block.payload) != r["stock_main_sha256"]:
        fail("the E-M5 Mark II main firmware does not match the expected stock bytes")
    img = bytearray(block.payload)
    for c in r["penf_copies"]:
        t, f, n = int(c["to"], 16) - base, int(c["from"], 16) - base, c["len"]
        img[t:t + n] = penf[f:f + n]
        print(f"  copied {n} B: {c['what']}")
    for c in r.get("stock_copies", []):          # stock bytes moved within the E-M5 II image itself
        t, f, n = int(c["to"], 16) - base, int(c["from"], 16) - base, c["len"]
        img[t:t + n] = block.payload[f:f + n]
    for e in r["edits"]:
        o = int(e["addr"], 16) - base
        nb = bytes.fromhex(e["new"])
        img[o:o + len(nb)] = nb
    print(f"  applied {len(r['edits'])} edits ({sum(len(e['new']) // 2 for e in r['edits'])} B)")
    if sha(bytes(img)) != r["patched_main_sha256"]:
        fail("the patched firmware does not match the tested build")
    update = repack.reconstruct([repack.replace_payload(block, bytes(img))])
    restore = repack.reconstruct([block])
    if sha(update) != r["update_sha256"] or sha(restore) != r["restore_sha256"]:
        fail("the update or restore file does not match the tested build")
    if repack.parse(update)[0].payload != bytes(img):
        fail("the update file does not read back")
    print(f"  update file matches the camera-tested build ({r['update_sha256'][:16]}...)")

    out = Path(a.out).expanduser().resolve()
    card = out / "SD card"
    (card / "DCOLYMP").mkdir(parents=True, exist_ok=True)
    (out / "restore").mkdir(parents=True, exist_ok=True)
    (card / "DCOLYMP" / "E1184100.BIN").write_bytes(update)
    (out / "restore" / "E1184100.BIN").write_bytes(restore)
    looks = find_looks(a.looks)
    (card / "E118MOD").mkdir(exist_ok=True)      # always: the looks folder the README asks to copy
    if looks:
        shutil.copyfile(looks, card / "E118MOD" / "LOOKS.BIN")

    print(f"\nDone. Wrote {out}:")
    print("  SD card/DCOLYMP/E1184100.BIN   patched firmware update  -> copy DCOLYMP to the SD card")
    if looks:
        print(f"  SD card/E118MOD/LOOKS.BIN      looks from {looks}  -> copy E118MOD to the SD card")
    else:
        print("  SD card/E118MOD/               empty: export LOOKS.BIN from the Caduceus Control Panel\n"
              "                                 and put it in this folder before copying it to the card")
    print("  restore/E1184100.BIN           stock firmware: keep it, flash it to go back to stock")
    print("\nNext: copy the folders inside 'SD card' to the top of the SD card, then flash\n"
          "(camera off, hold OK, switch on). See README > Install.")
    return 0


if __name__ == "__main__":
    sys.exit(main())

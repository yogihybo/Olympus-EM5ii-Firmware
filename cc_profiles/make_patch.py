#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""make_patch.py — turn a camera-tested flash-ladder build into the user patch
recipe (patch/<step>.json) that em5ii_patch.py applies to the official files.

The recipe holds only this project's own bytes. The 544 B that the build copies
from PEN-F 3.1 (12-sector builder + saturation gain table, notes/03) are stored as
copy instructions, so no Olympus code is redistributed. The recipe is checked by
rebuilding the ladder image from the official files and comparing every byte.

  python -I cc_profiles/make_patch.py --step L6h
"""
import argparse
import hashlib
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "encode"))
sys.path.insert(0, str(ROOT / "cc_profiles"))
import repack  # noqa: E402
import build_and_patch as bp  # noqa: E402

BASE = bp.BASE
EM5II = ROOT / "firmware/OLY_E_118_4100_0000_0000.BIN"
PENF = ROOT / "firmware/OLY_E_122_3101_0000_0000.BIN"
sha = lambda b: hashlib.sha256(b).hexdigest()


def runs(a, b):
    out, i, n = [], 0, len(a)
    while i < n:
        if a[i] != b[i]:
            j = i
            while j < n and a[j] != b[j]:
                j += 1
            out.append((i, j))
            i = j
        else:
            i += 1
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--step", default="L6h")
    ap.add_argument("--out", type=Path, default=ROOT / "patch")
    a = ap.parse_args()
    lad = ROOT / "cc_profiles/build/ladder" / a.step
    target = (lad / "block0.decoded.bin").read_bytes()
    man = json.loads((lad / "manifest.json").read_text())
    update = (lad / "DCOLYMP/E1184100.BIN").read_bytes()
    em5, pf = EM5II.read_bytes(), PENF.read_bytes()
    stock = repack.parse(em5)[0].payload
    penf = repack.parse(pf)[0].payload
    assert len(stock) == len(target)

    # PEN-F copies, exactly as build_and_patch places them (syms from the step's manifest)
    syms = {k: int(v, 16) for k, v in man["symbols"].items()}
    ptrs = [int.from_bytes(penf[bp.PENF_GAIN_PTRS - BASE + 4 * k:bp.PENF_GAIN_PTRS - BASE + 4 * k + 4], "little")
            for k in range(12)]
    lo = min(ptrs)
    copies = [
        {"to": hex(syms["builder"]), "from": hex(bp.PENF_BUILDER[0]), "len": bp.PENF_BUILDER[1] - bp.PENF_BUILDER[0],
         "what": "PEN-F 3.1 12-sector table builder"},
        {"to": hex(syms["gain_data"]), "from": hex(lo), "len": max(ptrs) + 4 - lo,
         "what": "PEN-F 3.1 saturation gain table"},
    ]
    base = bytearray(stock)
    for c in copies:
        t, f, n = int(c["to"], 16) - BASE, int(c["from"], 16) - BASE, c["len"]
        base[t:t + n] = penf[f:f + n]
    # stock bytes the build moves (L6h: label tables, value lists): copy instructions, not bytes
    cj = lad / "block0.decoded.bin.copies.json"
    stock_copies = json.loads(cj.read_text()) if cj.exists() else []
    for c in stock_copies:
        t, f, n = int(c["to"], 16) - BASE, int(c["from"], 16) - BASE, c["len"]
        base[t:t + n] = stock[f:f + n]
    edits = [{"addr": hex(BASE + i), "new": target[i:j].hex()} for i, j in runs(base, target)]
    own = sum(len(e["new"]) // 2 for e in edits)

    # every edit byte is ours: none may sit inside a PEN-F copy unless it differs from PEN-F
    recipe = {
        "format": 1,
        "title": "Caduceus film looks for the Olympus OM-D E-M5 Mark II (firmware 4.1)",
        "step": a.step,
        "firmware_screen": "Body 4.1 CC",
        "inputs": {
            "em5ii": {"file": EM5II.name, "size": len(em5), "sha256": sha(em5)},
            "penf": {"file": PENF.name, "size": len(pf), "sha256": sha(pf)},
        },
        "base": hex(BASE),
        "stock_main_sha256": sha(stock),
        "patched_main_sha256": sha(target),
        "update_file": "DCOLYMP/E1184100.BIN",
        "update_sha256": sha(update),
        "restore_sha256": sha(repack.reconstruct([repack.parse(em5)[0]])),
        "penf_copies": copies,
        "stock_copies": stock_copies,
        "edits": edits,
    }

    # check: rebuild the update file from the recipe alone
    img = bytearray(stock)
    for c in copies:
        t, f, n = int(c["to"], 16) - BASE, int(c["from"], 16) - BASE, c["len"]
        img[t:t + n] = penf[f:f + n]
    for c in stock_copies:
        t, f, n = int(c["to"], 16) - BASE, int(c["from"], 16) - BASE, c["len"]
        img[t:t + n] = stock[f:f + n]
    for e in edits:
        o = int(e["addr"], 16) - BASE
        nb = bytes.fromhex(e["new"])
        img[o:o + len(nb)] = nb
    assert bytes(img) == target, "recipe does not rebuild the ladder image"
    cont = repack.reconstruct([repack.replace_payload(repack.parse(em5)[0], bytes(img))])
    assert cont == update, "recipe does not rebuild the update file"

    a.out.mkdir(parents=True, exist_ok=True)
    dst = a.out / f"{a.step}.json"
    dst.write_text(json.dumps(recipe, indent=1) + "\n")
    print(f"wrote {dst}: {len(edits)} edits, {own} B of project code; PEN-F copies "
          f"{sum(c['len'] for c in copies)} B; update sha256 {sha(update)[:16]} (rebuilt byte for byte)")
    return 0


if __name__ == "__main__":
    sys.exit(main())

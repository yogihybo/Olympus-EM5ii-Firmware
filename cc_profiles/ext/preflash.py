#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""preflash.py — the current step's (make_ext.STEP) update file and its checks (notes/23 rules, notes/31). Run make_ext.py first. Never flashes.

Writes build/STEP/SD card/DCOLYMP/E1184100.BIN, "build/STEP/back to PREV/DCOLYMP/..." and "build/STEP/restore stock/...".
With a folder of RAM-tested slices as argument, also lists what differs from them."""
import hashlib
import json
import re
import struct
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import make_ext as X             # noqa: E402
import flash_ladder as F         # noqa: E402
ROOT, OUT = X.ROOT, X.ROOT / "build" / X.STEP
PREV = "L17e"                    # the step on the camera now
repack, sha = X.l6j.repack, X.sha
bad = 0


def chk(name, ok, detail=""):
    global bad
    bad += not ok
    print(f"  [{'PASS' if ok else 'FAIL'}] {name}  {detail}")


def node(script, *a):
    r = subprocess.run(["node", str(ROOT / "cc_profiles" / script), *map(str, a)], capture_output=True, text=True)
    return r.returncode, r.stdout.strip()


def main():
    r = json.loads((X.OUT / f"{X.STEP}.json").read_text())
    old_r = json.loads((ROOT / "patch/L6n.json").read_text())
    prev_p = ROOT / "patch" / f"{PREV}.json"            # a step between releases has its recipe in build/ext only
    prev_r = json.loads((prev_p if prev_p.exists() else X.OUT / f"{PREV}.json").read_text())
    sy = json.loads((X.OUT / "symbols.json").read_text())["image"]
    base = int(r["base"], 16)
    off = lambda a: a - base
    oem = repack.parse(X.l6j.EM5II.read_bytes())[0]
    stock, penf = oem.payload, repack.parse(X.l6j.PENF.read_bytes())[0].payload
    old, img = X.l6j.build(old_r, oem, penf), X.l6j.build(r, oem, penf)
    chk("the recipe rebuilds the image", sha(img) == r["patched_main_sha256"] and img == (X.OUT / "image.bin").read_bytes())
    chk("the base rebuilds as L6n", sha(old) == old_r["patched_main_sha256"])

    prev = X.l6j.build(prev_r, oem, penf)
    chk(f"{PREV} rebuilds as flashed", sha(prev) == prev_r["patched_main_sha256"])
    tail = X.EXT_FLASH - X.FLASH_BASE
    d = [i - tail for i in range(len(img)) if img[i] != prev[i]]
    t2 = X.EXT2_FLASH - X.FLASH_BASE
    d = [i for i in (j + tail for j in d) if not (tail <= i < tail + X.EXT_SIZE or t2 <= i < t2 + X.EXT2_SIZE)]
    ours = [(X.HUD_JMP, X.hud.CAVE1_STR + X.hud.CAVE1_LEN), (X.S1A, X.S1A + X.S1_LEN), (X.S1B, X.S1B + X.S1_LEN), (X.hud.CAVE4_STR, X.hud.CAVE4_STR + X.hud.CAVE4_LEN)] + [(a, a + X.SITE_LEN[a]) for a, _, _ in X.SITES] + \
        [(a, a + (len(w) // 2 if isinstance(w, str) else len(w))) for a, w, _ in X.MENU_EDITS] + [(X.PANEL_SLOT, X.PANEL_SLOT + 4), (X.PANEL_SLOT2, X.PANEL_SLOT2 + 4), (X.TOUCH, X.TOUCH + 5), (X.FTAF, X.FTAF + 5), *[(a, a + len(w) // 2) for a, w, _ in X.PV_EDITS], (0x60DF5210, 0x60DF5218), (sy["t_hls"], X.hud.CAVE3_STR + X.hud.CAVE3_LEN)]   # t_hls and the stubs behind it
    d = [i for i in d if not any(a <= base + i < b for a, b in ours)]
    d = [i for i in d if not ((0x60F4DF4C <= base + i < 0x60F4DFDC or 0x60F510B8 <= base + i < 0x60F510C0) and img[i] == stock[i])]   # the tab's old action list: Olympus's own again
    d = [i for i in d if not (0x60B083A6 <= base + i < 0x60B083AC and img[i] == stock[i])]   # the grey wheel's hook, gone with L14a
    chk(f"against {PREV}, outside the two blocks only the stubs and the jumps to them differ", not d, str([hex(base + i) for i in d[:8]]))

    chk("the grey wheel's hook site is Olympus's own again", img[off(0x60B083A6):off(0x60B083AC)] == stock[off(0x60B083A6):off(0x60B083AC)])

    # every changed byte is one we mean to change
    t = X.EXT_FLASH - X.FLASH_BASE
    spans = [(off(a), off(a) + n) for a, n in [(getattr(X.hud, f"CAVE{i}_STR"), getattr(X.hud, f"CAVE{i}_LEN")) for i in range(1, 8)]]
    spans += [(off(a), off(a) + X.S1_LEN) for a in (X.S1A, X.S1B)] + [(off(a), off(a) + 7) for a, _, _ in X.SITES]
    spans += [(off(a), off(a) + (len(bytes.fromhex(w)) if isinstance(w, str) else len(w))) for a, w, _ in X.MENU_EDITS]
    spans += [(off(X.PANEL_SLOT), off(X.PANEL_SLOT) + 4), (off(X.PANEL_SLOT2), off(X.PANEL_SLOT2) + 4), (off(X.MEMBERS), off(X.MEMBERS) + 4), (off(X.MEMBERS2), off(X.MEMBERS2) + 4), (off(X.TOUCH), off(X.TOUCH) + 5), (off(X.FTAF), off(X.FTAF) + 5), *[(off(a), off(a) + len(w) // 2) for a, w, _ in X.PV_EDITS], (off(0x60DF5210), off(0x60DF5210) + 8), (t, t + X.EXT_SIZE), (t2, t2 + X.EXT2_SIZE)]
    diff = [i for i in range(len(img)) if img[i] != old[i]]
    stray = [hex(base + i) for i in diff if not any(a <= i < b for a, b in spans)]
    chk("only the caves, the hook sites, five table slots, the menu edits and the two blocks in the flash tail differ from L6n", not stray, f"{len(diff)} bytes {stray[:5]}")
    chk("Olympus's own data between the two blocks is untouched", img[t + X.EXT_SIZE:t2] == stock[t + X.EXT_SIZE:t2] and any(b != 255 for b in stock[t + X.EXT_SIZE:t2]))
    chk("the bar's four other caves are stock again", all(img[off(getattr(X.hud, f"CAVE{i}_STR")):][:getattr(X.hud, f"CAVE{i}_LEN")] ==
        stock[off(getattr(X.hud, f"CAVE{i}_STR")):][:getattr(X.hud, f"CAVE{i}_LEN")] for i in (2, 5, 6, 7)))
    a, n, code = X.hud.CAVE4_STR, X.hud.CAVE4_LEN, X.hud.CAVE4_RO
    size = int(re.search(r"\.s4 +([0-9a-f]+)", subprocess.check_output([str(X.MN / "mn10300-elf-objdump.exe"), "-h", str(X.OBJ / "image.elf")], text=True))[1], 16)
    want = bytearray(stock[off(a):off(a) + n])
    want[:len(X.hud.CAVE4_KEEP)] = X.hud.CAVE4_KEEP
    want[code - a:code - a + size] = img[off(code):off(code) + size]
    chk(f"the fourth cave: only its short name and the {size} B of code differ from Olympus's", img[off(a):off(a) + n] == want)
    chk("the section gaps are blank (no RAM-test code)", all(b == 255 for b in img[off(0x603F8800):off(0x60411000)]))

    # hls_hook's exit is in sec1 but runs only from 0x606cd4a8 (sec3, notes/23): judged by that
    when = lambda a: F.load_index(0x606CD4A8 if a == X.HLS_EXIT else a)
    lo = [(hex(a), n) for a, n, _ in X.SITES if F.load_index(sy[n]) > when(a) or F.site_target(img, a) != sy[n]]
    lo += [n for n, a in (("t_ctor", 0x60DF5210), ("t_case", X.PANEL_SLOT)) if F.load_index(sy[n]) > F.load_index(a)]
    chk("boot load order: every hook and slot points into a section loaded no later", not lo, str(lo))
    dis = subprocess.check_output([str(X.MN / "mn10300-elf-objdump.exe"), "-d", str(X.OBJ / "image.elf")], text=True)
    st = {int(m, 16) for m in re.findall(r"\tmov(?:bu|hu)?\t[ad][0-3],\(([0-9a-f]{8}) ?<?", dis)}
    chk("the start-up hook reads only the state word and stays out of sec4 until it is 2", F.load_index(sy["t_hls"]) == 3 and
        img[off(sy["t_hls"]):][:14].hex() == "f8fef44208fca0" + struct.pack("<I", X.STATE).hex() + "b002c4" and     # d0 kept, the word read, below 2: out
        img[off(sy["t_hls"]) + 13 + img[off(sy["t_hls"]) + 14]:][:6].hex() == "5808f8fe0cdc", img[off(sy["t_hls"]):][:15].hex())
    chk("the stubs and loader store only to the state word", st == {X.STATE}, str([hex(x) for x in st]))
    c, o = node("verify_flash_ext.mjs")
    chk("loader suite, with this image's own loader and flash tail", c == 0 and "feature block: loads once" in o, o.splitlines()[-1])

    cont = repack.reconstruct([repack.replace_payload(oem, img)])
    off4 = X.l6j.EM5II.read_bytes()
    restore = repack.reconstruct([oem])
    chk("container: size and round trip", len(cont) == 21364736 and repack.parse(cont)[0].payload == img)
    chk("restore file is the official main block", restore == off4[:len(restore)] and sha(restore) == r["restore_sha256"], sha(restore)[:16])
    back = repack.reconstruct([repack.replace_payload(oem, prev)])
    chk(f"the way back to {PREV} is the file flashed before", sha(back) == prev_r["update_sha256"], sha(back)[:16])
    u = F.updater(cont)
    chk("the camera's updater accepts it", u["ret"] == "0x0000" and u["done"], f"ret {u['ret']}")
    flip = bytearray(cont)
    flip[64 + t + 5000] ^= 1
    chk("the updater rejects one wrong bit in the block", F.updater(bytes(flip))["ret"] == "0x3211")
    flip = bytearray(cont)
    flip[64 + t2 + 1000] ^= 1
    chk("and one in the second block", F.updater(bytes(flip))["ret"] == "0x3211")
    if bad == 0:
        for name, b in (("SD card", cont), (f"back to {PREV}", back), ("restore stock", restore)):
            p = OUT / name / "DCOLYMP"
            p.mkdir(parents=True, exist_ok=True)
            (p / "E1184100.BIN").write_bytes(b)
        c, o = node("verify_updater_write.mjs", OUT / "SD card/DCOLYMP/E1184100.BIN", X.OUT / "image.bin")
        chk("the updater's write request covers the whole block, the flash tail included", c == 0, o[-300:])
        print("update file", sha(cont))

    if len(sys.argv) > 1:
        for line in (X.OUT / "ram/commands.txt").read_text().splitlines():
            _, _, n, a, ln = line.split()
            a = int(a, 16) & 0x1FFFFFFF | 0x60000000
            f = Path(sys.argv[1]) / n
            if f.exists() and not X.RAM_SRC <= a < X.RAM_SRC + 0x4200:
                d = sum(x != y for x, y in zip(f.read_bytes(), img[off(a):]))
                if d:
                    print(f"  differs from the RAM-tested slice {n} ({a:#x}): {d} B")
        blob = img[t:t + X.EXT_SIZE]
        same = all((Path(sys.argv[1]) / f"XC{i}").read_bytes() == (blob + b"")[o:o + n] for i, o, n in ((0, 0, 5120), (1, 5120, 2048), (2, 7168, 2048), (3, 9216, 512)))
        print("  the block in the flash tail equals the RAM-tested one:", same)
    print("ALL PASS" if not bad else f"{bad} FAILED: no files written")
    return bad


if __name__ == "__main__":
    sys.exit(main())

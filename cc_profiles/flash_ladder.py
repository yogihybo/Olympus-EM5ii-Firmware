#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""flash_ladder.py — incremental SD-flash ladder for the E-M5 II (0x1180) fw 4.1
Caduceus port (notes/23), following upstream caduceus-ep7's rules: one feature
group per flash, a stock restore for every package, a harmless probe first,
and "cleared to flash" only after static + emulator checks.

Default run is VERIFY-ONLY: it builds every step's decoded block 0, wraps it as
a main-only OE container IN MEMORY, and checks it. Nothing flashable is written.

  python -I cc_profiles/flash_ladder.py                 # verify all steps
  python -I cc_profiles/flash_ladder.py --step L3       # verify one step
  python -I cc_profiles/flash_ladder.py --emit L3 --i-understand-brick-risk
        # writes cc_profiles/build/ladder/L3/DCOLYMP/E1184100.BIN (every step uses the
        # name the camera accepted in L0) + restore/E1184100.BIN. Flashing is manual.

Checks per step:
  1. build (build_and_patch.py --groups/--canary) with its region/stock-site audit
  2. reference: code bytes equal the live-RAM-tested image (no-plug steps) or
     the current full build (plug steps), byte for byte at every written site
  3. container: payload round-trips through decode(encode()), sum32 == 0
  4. restore: the stock main-only container equals block 0 of the official file
  5. camera updater (om-emu, sub_60b5eea6 mode 2): accepts (0x0000, "USR Gets");
     a 1-bit flip is rejected 0x3211; a header/trailer mismatch is rejected
  6. static store audit: no absolute store from our code into the image range
"""
import argparse
import json
import re
import struct
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "encode"))
import repack  # noqa: E402

BASE = 0x60021020
B = ROOT / "cc_profiles/build"
OUT = B / "ladder"
STOCK = ROOT / "em5ii_4.1/00_0100_40300020.decoded.bin"
PENF = ROOT / "penf_3.1/00_0100_403a0020.decoded.bin"
OFFICIAL = ROOT / "firmware/OLY_E_118_4100_0000_0000.BIN"
OFFICIAL_SHA = "c03050db130b051e446fa08dec1ad6f29afc890308888383428f4938a57edef0"
# The image whose 23 slices ran live in RAM on 2026-12-04 (notes/19), before the plugin layer.
# Rebuild it from commit a5dac41 (cc_stub.s, em5ii_cc.ld, build_and_patch.py) if missing; SHA below.
_RAM_REF = B / "ram_tested/00_0100_40300020.cc.patched.bin"
RAM_TESTED = _RAM_REF if _RAM_REF.exists() else None
RAM_TESTED_SHA = "6de0660be02073298ec5846896779964503c20688fb82fea32cc03763c9b61a3"
MN = Path("C:/msys64/opt/mn10300/bin")
sys.path.insert(0, str(ROOT / "cc_profiles"))
import build_and_patch as bp  # noqa: E402  (constants only; its main() is not run)

# The only places a post-RAM-test build may differ from the RAM-tested image (outside
# hook groups a step leaves out): the 9 hook sites re-routed to entry stubs / the pool gate,
# the two reclaimed help strings that hold the stubs, and the pool gate in the sec2 tail.
# Every hook body (caves) must stay byte-identical to what ran live in RAM.
RAM_DELTA_WINDOWS = [
    *[(site, site + len(orig), name) for name, site, orig in (
        ("gr_alloc", bp.GR_ALLOC_HOOK, bp.GR_ALLOC_ORIG), ("gr_wl", bp.GR_WL_HOOK, bp.GR_WL_ORIG),
        ("gr_sel", bp.GR_SEL_HOOK, bp.GR_SEL_ORIG), ("gr_comb", bp.GR_COMB_HOOK, bp.GR_COMB_ORIG),
        ("job_init", bp.JOB_INIT_HOOK, bp.JOB_INIT_ORIG), ("gr_wl2", bp.GR_WL2_HOOK, bp.GR_WL2_ORIG),
        ("nr_get", bp.NR_GET_HOOK, bp.NR_GET_ORIG), ("req_mode", bp.REQ_MODE_HOOK, bp.REQ_MODE_ORIG),
        ("pool_mode", bp.POOL_MODE_HOOK, bp.POOL_MODE_ORIG))],
    *[(start, start + length, sec) for start, length, _h, _s, _p, sec, _b in bp.RECLAIM],
    (bp.POOL_BASE, bp.POOL_END, ".pool"),
]


def ram_delta_audit(payload, ram, stock, extra=()):
    """Runs of bytes that are new relative to both stock and the RAM-tested image. Returns
    (runs outside RAM_DELTA_WINDOWS, names of windows touched)."""
    runs, i, n = [], 0, len(payload)
    while i < n:
        if payload[i] != stock[i] and payload[i] != ram[i]:
            j = i
            while j < n and payload[j] != stock[j] and payload[j] != ram[j]:
                j += 1
            runs.append((BASE + i, BASE + j))
            i = j
        else:
            i += 1
    stray, touched = [], set()
    for lo, hi in runs:
        w = [name for a, b, name in (*RAM_DELTA_WINDOWS, *extra) if a <= lo and hi <= b]
        if w:
            touched.add(w[0])
        else:
            stray.append(f"{lo:#x}..{hi:#x}")
    return stray, touched

# (id, kind, groups, title, runs before the first half-press)
STEPS = [
    ("L0", "restore", None, "stock main-only package (restore round trip)", "stock only"),
    ("L1", "canary", None, "stock + 32-B markers in the sec2 tail and the gap claim (no code)", "nothing new"),
    ("L2", "restore", None, "stock again: revert from a patched flash", "stock only"),
    ("L3", "code", "core", "core looks: hooks 1-5 (LOOKS loader, 12-sector, WB, matrix)",
     "hls_hook on every HLS event; colour hooks per LV frame, all stock until LOOKS loads"),
    ("L4", "code", "core,tone", "+ tone: hooks 6-7 (base curve, split tone, tone curve)",
     "gamma/tone hooks per LV frame, stock until LOOKS loads"),
    ("L5", "code", "core,tone,ui", "+ UI/EXIF: hooks 8, 9, 9b",
     "OSD GetString / wheel label in every menu draw incl. boot UI, stock until LOOKS loads"),
    # L6 (hooks 10-17 without hook 18) hung Live View at boot on the camera
    # (notes/23); bisect it, pool hook first because every RAM test had it.
    ("L6a", "code", "core,tone,ui,pool",
     "+ gated pool hook (hook 18 v2): stock at boot, 196 MB on a mode change after LOOKS loads",
     "pool_gate_hook in SDRAM pool init at power-on: one bit test, then the stock path (pack pointer 0)"),
    ("L6b", "code", "core,tone,ui,pool,nrreq", "+ NR override + REQ mode keeper (hooks 16, 17)",
     "entry stubs (load 2/3): one bit test, then the stock instructions until LOOKS.BIN loads"),
    ("L6c", "code", "core,tone,ui,pool,nrreq,jobwl", "+ job ctor, grain alloc, worklists (hooks 14, 10, 11, 15)",
     "entry stubs (load 3): one bit test, then the stock instructions until LOOKS.BIN loads"),
    ("L6d", "code", "core,tone,ui,pool,nrreq,jobwl,comb", "+ grain selector, combiner (hooks 12, 13): full RAM-tested set",
     "entry stubs (load 3): one bit test, then the stock instructions until LOOKS.BIN loads"),
    ("L6e", "code", "core,tone,ui,pool,nrreq,jobwl,comb,autopool",
     "+ one-shot auto pool switch (notes/24): stock api_rec_Notify_Rec_Mode_Change after LOOKS.BIN loads",
     "ap_post on every HLS event: event/pointer test only until LOOKS.BIN loads"),
    ("L6f", "code", "core,tone,ui,pool,nrreq,jobwl,comb,autopool,fwver",
     "+ custom-firmware marker: Setup > Firmware Body value \"4.1 CC\" (fw_val on the view's setter call)",
     "nothing new: fw_val runs only when the Firmware screen is drawn"),
    ("L6g", "code", "core,tone,ui,pool,nrreq,jobwl,comb,autopool,fwver,pbname",
     "+ playback look name (notes/26): playback detail label read from the photo's EXIF (pb_name_hook + picmode case 22 immediate)",
     "pb_name_hook on every GetString: one id compare, then osd_name_hook as before"),
    ("L6h", "shot", "core,tone,ui,pool,nrreq,jobwl,comb,autopool,fwver,pbname",
     "+ Screenshot Button Function (notes/27): shot_try on hls_exit, BMP of the screen to the card",
     "shot_try on every HLS event: one event compare (key press), then ap_post as before"),
    ("L6i", "hud", "core,tone,ui,pool,nrreq,jobwl,comb,autopool,fwver,pbname",
     "+ live-view focus distance bar with depth of field (notes/29 §13): hud_hook on the GUI event filter",
     "hud_hook on every GUI event: the stock filter, then a pack-pointer test (0 until LOOKS.BIN loads)"),
    ("L6i1", "hud", "core,tone,ui,pool,nrreq,jobwl,comb,autopool,fwver,pbname",
     "distance bar labels J: 0.5 1 2.5 5 10 30, infinity over 'm' (same code and scale as L6i; data in two more help texts)",
     "as L6i: hud_hook on every GUI event, a pack-pointer test until LOOKS.BIN loads"),
    ("L7", "code", "core,tone,ui,pool,nrreq,jobwl,comb,autopool,fwver,pbname,plug",
     "+ plugin layer [PARKED; also BLOCKED: .plug sits in the gap, which boot never loads (L1b)]",
     "pl_post gate on every HLS event"),
]
STEP_IDS = [s[0] for s in STEPS]


def run(cmd, **kw):
    r = subprocess.run(cmd, capture_output=True, text=kw.pop("text", True), **kw)
    if r.returncode:
        sys.exit(f"command failed: {' '.join(map(str, cmd))}\n{r.stdout}\n{r.stderr}")
    return r


def build_step(sid, kind, groups):
    d = OUT / sid
    d.mkdir(parents=True, exist_ok=True)
    if kind == "restore":
        return STOCK.read_bytes(), {"groups": [], "hooks_applied": [], "canary": False}
    args = ["--canary"] if kind == "canary" else ["--groups", groups]
    run([sys.executable, "-I", str(ROOT / "cc_profiles/build_and_patch.py"),
         "--image", str(STOCK), "--penf", str(PENF), "--elf", str(B / "cc_stub.elf"),
         "--blob", str(B / "cc_stub.bin"), "--out", str(d / "block0.decoded.bin"),
         "--manifest", str(d / "manifest.json"), *args])
    return (d / "block0.decoded.bin").read_bytes(), json.loads((d / "manifest.json").read_text())


# L6h: the flashed L6g (its block 0, exactly) plus make_shot_ram_test.py's edits, which must equal
# the image that ran live in RAM (pinned once the camera passes it; until then L6h is not cleared).
L6G_SHA = "e2e381070acb36e82a515aecd51e6ba983409dee45ea2571a7f6e8e94aa35f17"
_SHOT_REF = B / "ram_tested/shot_L6h.decoded.bin"
SHOT_RAM_TESTED = _SHOT_REF if _SHOT_REF.exists() else None
SHOT_RAM_TESTED_SHA = "21608f0d9ecd52306b4e5bc11052454cc9482d2036af1303cdbd5aee8e596327"  # RAM test PASS 2026-12-06 (sd_ram_test_shot_flash)
SHOT_ELFS = [B / "shot/cave.elf", B / "shot/try.elf"]

# L6i: the RAM-tested L6h plus build_hud_dof.py's edits (cc_profiles/hud_dof.s), which must equal the image that
# ran live in RAM (RAM test 14, 2026-12-08: L6h + the 11 staged blocks, compared byte for byte).
# Each HUD step is pinned to the image of its RAM test. Only the newest is rebuilt from cc_profiles/hud_dof.s;
# older ones (the source has moved on) are checked as their pinned image.
HUD_REFS = {
    "L6i": (B / "ram_tested/hud_L6i.decoded.bin",
            "d85a40c0d48bdea86217935f56518ee81ba834dc737312a7510a70e326e3aafb"),   # RAM test 14 PASS 2026-12-08, flashed
    "L6i1": (B / "ram_tested/hud_L6i1.decoded.bin",
             "9d662312c8a82eb60db06975a54c97b47f0d095f7c326cc5e839d817a63bac6d"),  # RAM test 15 PASS 2026-12-09
}
HUD_CURRENT = "L6i1"
HUD_ELF = B / "hud_dof/hud_dof.elf"
HUD_SITE = 0x60BB43DC               # GUI event filter call -> jmp hud_hook
HUD_TEXT = 0x60D94AF0               # hud_hook (sec4 "aud" cave)
HLS_HOOK_SITE = 0x606CD4A8          # hls_exit is reached only from hls_hook's chain (load 4)


def build_shot(sid, groups):
    base, man = build_step(sid, "code", groups)
    d = OUT / sid
    run([sys.executable, "-I", str(ROOT / "cc_profiles/make_shot_ram_test.py"),
         "--base", str(d / "block0.decoded.bin"), "--out", str(d / "block0.decoded.bin")])
    return base, (d / "block0.decoded.bin").read_bytes(), man


def build_hud(sid, groups):
    """L6h (rebuilt and checked against the RAM-tested shot image) + build_hud_dof.py on top of it (the current
    HUD step), or the step's pinned image (an older HUD step)."""
    base, shot, man = build_shot(sid, groups)
    if sid == HUD_CURRENT:
        run([sys.executable, "-I", str(ROOT / "cc_profiles/build_hud_dof.py")])
        hud = (B / "hud_dof/hud_dof_L6h.bin").read_bytes()
    else:
        hud = HUD_REFS[sid][0].read_bytes()
    (OUT / sid / "block0.decoded.bin").write_bytes(hud)      # the step's image (make_patch.py reads it)
    return shot, hud, man


def pointer_load_audit(base, payload):
    """Every 32-bit image pointer the shot edits replace must point into a section loaded no later than
    the one holding it (setting records -> value lists, key records / rows -> label copies)."""
    bad, seen = [], 0
    caves = [(st, st + ln) for st, ln, _ in RECLAIM]     # cave contents are new code/data, not replaced pointers
    for i in range(0, len(payload) - 3):
        if payload[i:i + 4] == base[i:i + 4] or any(lo <= BASE + i < hi for lo, hi in caves):
            continue
        old, new = (int.from_bytes(x[i:i + 4], "little") for x in (base, payload))
        if not (0x60020000 <= old < 0x61B00000 and 0x60020000 <= new < 0x61B00000):
            continue
        seen += 1
        if load_index(new) > load_index(BASE + i):
            bad.append(f"{BASE + i:#x} (load {load_index(BASE + i)}) -> {new:#x} (load {load_index(new)})")
    return bad, seen


def container_for(block0_payload):
    official = repack.parse(OFFICIAL.read_bytes())[0]
    return repack.reconstruct([repack.replace_payload(official, block0_payload)])


def updater(container):
    r = subprocess.run(["node", str(ROOT / "cc_profiles/verify_updater.mjs")], input=container,
                       capture_output=True)
    if r.returncode:
        sys.exit(f"verify_updater failed:\n{r.stderr.decode(errors='replace')}")
    return json.loads(r.stdout.decode().splitlines()[0])


# Boot load order of block-0 sections (user start loads them one at a time:
# 0x60041da2, 0x60196f43 ... 0x60197e0b; notes/23). Upstream lesson 5: a hook
# must only jump to code in its own or an earlier-loaded section.
LOAD_ORDER = [(1, 0x60130000, 0x601D7000), (2, 0x60218000, 0x603F8800), (3, 0x60411000, 0x6068F800),
              (4, 0x606C6000, 0x60A5F800), (5, 0x60AAA000, 0x60FE2800), (6, 0x61042000, 0x61124000)]
HOOK_SITES = {"hls": (0x606CD4A8, "hls_hook"), "cc_jtab": (0x6062CBE0, "cc_chroma_hook"),
              "sel": (0x604DF2B6, "cc_selector_hook"), "wb_shift": (0x604E3A5D, "cc_wb_shift_hook"),
              "wb": (0x604E3BD6, "cc_wb_hook"), "mtx": (0x604E0304, "cc_mtx_hook"),
              "gamma": (0x604DE05F, "cc_gamma_hook"), "tone": (0x604E036D, "cc_tone_hook"),
              "exif": (0x60537DE4, "exif_hook"), "osd": (0x60BC57E0, "osd_name_hook"),
              "wheel": (0x60C77556, "cc_wheel_hook"), "gr_alloc": (0x604AE733, "gr_alloc_hook"),
              "gr_wl": (0x604AD605, "gr_wl_hook"), "gr_sel": (0x604E35D3, "gr_sel_hook"),
              "gr_comb": (0x604D2406, "gr_comb_hook"), "job_init": (0x604A9FF7, "job_init_hook"),
              "gr_wl2": (0x604AD9B7, "gr_wl2_hook"), "nr_get": (0x6023FB30, "nr_get_hook"),
              "req_mode": (0x604AB138, "req_mode_hook"), "pool_mode": (0x60520B34, "pool_gate_hook"),
              "fw_val": (0x60C198AB, "fw_val")}
# Documented exception: the EXIF writer runs only at capture, after boot has
# loaded every section; camera-proven in L5.
LOAD_ORDER_EXCEPT = {"exif"}


def load_index(addr):
    for n, lo, hi in LOAD_ORDER:
        if lo <= addr < hi:
            return n
    return 99


def site_target(payload, site):
    """Where the patched site actually transfers to (jmp d32, or the jump-table word)."""
    o = site - BASE
    if payload[o] in (0xDC, 0xDD):     # jmp d32 / call d32
        return (site + int.from_bytes(payload[o + 1:o + 5], "little", signed=True)) & 0xFFFFFFFF
    return int.from_bytes(payload[o:o + 4], "little")


def load_order_audit(hooks, payload):
    bad = []
    for h in hooks:
        site, _sym = HOOK_SITES[h]
        tgt = site_target(payload, site)
        s, c = load_index(site), load_index(tgt)
        if c > s and h not in LOAD_ORDER_EXCEPT:
            bad.append(f"{h}: site loads {s}, target {tgt:#x} loads {c}")
    return bad


# Reclaimed help strings (must match build_and_patch.RECLAIM): (start, length, kept prefix length)
RECLAIM = [(0x605F62EB, 999, 4), (0x603B9E7C, 115, 4),
           # L6h: make_shot_ram_test.CAVES (prefix kept: mvr, file or api + newline)
           (0x6064A676, 1429, 4), (0x6064A5D2, 163, 4), (0x6064A2BB, 790, 4), (0x6064AFA1, 467, 4),
           (0x6064AD4E, 433, 4), (0x6065703F, 965, 5), (0x603B9AE9, 112, 4), (0x603B9BF9, 111, 4),
           # L6i: build_hud_dof.CAVE1..5 (prefix kept: aud, movp, mvr, mvr, mdet + newline)
           (0x60D94AE8, 989, 4), (0x60DABD72, 916, 5), (0x6064AC1A, 307, 4), (0x6064AF00, 160, 4),
           (0x6062FDED, 132, 5),
           # L6i.1 (distance bar labels "J"): build_hud_dof.CAVE6, CAVE7 (prefix kept: ---rec, sync + newline)
           (0x6063DC17, 121, 7), (0x605F96A5, 117, 5)]
# Unaligned matches checked by hand (notes/28 "odd"): bytes that only look like pointers into a freed part.
RECLAIM_ODD_OK = {
    0x607661B2: "code: cd 72 65 a0 48 = call (pc+0x6572),[a0],0x48",
    0x60B78ECF: "code: fc dd 78 56 34 12 / cd af 64 a0 08 = call (pc+0x64af),[a0],8",
    0x60D70292: "packed table data (12-bit pattern a6 f8 / a7 64 60 a7 95 ...), 2-aligned only",
    # L6i caves (checked by hand 2026-12-08)
    0x601BB406: "high-entropy packed data (ff f5 c3 9c b1 9e ...), 2-aligned only: 69 c0 da 60",
    0x6053B562: "code: 45 4c d9 a0 00 = inc a1; inc d3; lne; cmp 0,d0 (copy loop)",
    0x6055A9D2: "code: 51 4c d9 a0 04 = inc4 a1; inc d3; lne; cmp 4,d0 (copy loop)",
    0x60724AF3: "code: dd bd da a0 ff 00 0c = call 0x601325b0,[],12 (its displacement)",
}


def reclaim_audit(stock):
    """No 32-bit value at any byte offset of the stock image (either alias) may
    point into a reclaimed string's freed part; its start must be referenced."""
    import struct as _s
    lo_hi = [(st + kp + 1, st + ln) for st, ln, kp in RECLAIM]
    starts = {st: 0 for st, _, _ in RECLAIM}
    inside = []
    for shift in range(4):
        n = (len(stock) - shift) // 4
        for i, (v,) in enumerate(_s.iter_unpack("<I", stock[shift:shift + 4 * n])):
            if (v >> 29) not in (3, 5):
                continue
            c = v & 0x1FFFFFFF | 0x60000000
            if c in starts:
                starts[c] += 1
            for lo, hi in lo_hi:
                if lo <= c < hi and BASE + shift + 4 * i not in RECLAIM_ODD_OK:
                    inside.append(f"{BASE + shift + 4 * i:#x} -> {c:#x}")
    missing = [f"{st:#x}" for st, k in starts.items() if k == 0]
    return inside, missing


def store_audit():
    """Absolute stores from our code into the loaded image range (upstream rule)."""
    dis = "".join(run([str(MN / "mn10300-elf-objdump.exe"), "-d", str(e)]).stdout
                  for e in [B / "cc_stub.elf", *SHOT_ELFS, *([HUD_ELF] if HUD_ELF.exists() else [])])
    bad = []
    for line in dis.splitlines():
        m = re.search(r"\tmov(?:bu|hu)?\t[ad][0-3],\((0x[0-9a-f]{8})\)", line)
        if m:
            v = int(m.group(1), 16) & 0x1FFFFFFF | 0x60000000
            if 0x60020000 <= v < 0x61B00000:
                bad.append(line.strip())
    return bad


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--step", choices=STEP_IDS, action="append")
    ap.add_argument("--emit", choices=STEP_IDS)
    ap.add_argument("--i-understand-brick-risk", action="store_true")
    a = ap.parse_args()
    if a.emit and not a.i_understand_brick_risk:
        sys.exit("Refusing to emit an update image without --i-understand-brick-risk")
    if a.emit and "BLOCKED" in dict((s[0], s[3]) for s in STEPS)[a.emit]:
        sys.exit(f"Refusing to emit {a.emit}: the step is marked BLOCKED (see notes/23)")

    import hashlib
    off = OFFICIAL.read_bytes()
    assert hashlib.sha256(off).hexdigest() == OFFICIAL_SHA, "official E-M5 II 4.1 file hash mismatch"
    stock = STOCK.read_bytes()
    full = (B / "00_0100_40300020.cc.patched.bin").read_bytes()
    ram = RAM_TESTED.read_bytes() if RAM_TESTED else None
    if ram is not None:
        assert hashlib.sha256(ram).hexdigest() == RAM_TESTED_SHA, "RAM-tested reference image changed"
    official0 = repack.parse(off)[0]
    restore = repack.reconstruct([official0])
    assert repack.decode(repack.encode(stock)) == stock and official0.payload == stock

    rc_inside, rc_missing = reclaim_audit(stock)
    print(f"reclaimed help strings: {'PASS' if not rc_inside and not rc_missing else 'FAIL'}  "
          f"({len(rc_inside)} pointers into freed parts; starts unreferenced: {rc_missing or 'none'})")
    for l in rc_inside[:8]:
        print("   ", l)
    bad_stores = store_audit()
    print(f"static store audit: {'PASS' if not bad_stores else 'FAIL'}  "
          f"({len(bad_stores)} absolute stores into image)")
    for l in bad_stores:
        print("   ", l)

    ok_all = not bad_stores and not rc_inside and not rc_missing
    report = []
    steps = [s for s in STEPS if not a.step or s[0] in a.step]
    if a.emit:
        steps = [s for s in STEPS if s[0] == a.emit]
    for sid, kind, groups, title, boot in steps:
        print(f"\n== {sid}: {title}")
        if kind == "shot":
            base, payload, man = build_shot(sid, groups)
        elif kind == "hud":
            base, payload, man = build_hud(sid, groups)
        else:
            payload, man = build_step(sid, kind, groups)
        checks = []

        def chk(name, cond, detail=""):
            checks.append((name, bool(cond), detail))
            print(f"  [{'PASS' if cond else 'FAIL'}] {name}{'  ' + detail if detail else ''}")

        changed = sum(1 for x, y in zip(payload, stock) if x != y)
        chk("build + region/stock-site audit", True,
            f"{changed} B changed; hooks {len(man['hooks_applied'])}: {','.join(man['hooks_applied']) or '-'}")
        if kind == "code":
            if "plug" in man["groups"]:
                ref, refname = full, "current full build"
                diffs = [i for i in range(len(payload)) if payload[i] != stock[i] and payload[i] != ref[i]]
                chk(f"every changed byte equals the {refname}", not diffs,
                    f"{len(diffs)} mismatches" + (f", first {BASE + diffs[0]:#x}" if diffs else ""))
            elif ram is None:
                chk("RAM-tested reference image present (cc_profiles/build/ram_tested/)", False,
                    "rebuild it from commit a5dac41")
            else:
                # Independent of this build: the RAM-tested image plus a fixed list of windows.
                extra = []
                if "autopool" in man["groups"]:     # hls_exit: jmp HLS_RESUME -> jmp ap_post (5 B)
                    he = int(man["symbols"]["hls_exit"], 16)
                    extra.append((he, he + 5, "hls_exit"))
                if "fwver" in man["groups"]:        # Firmware view Body setter call (.fwv is in the .stub3 window)
                    extra.append((bp.FV_HOOK, bp.FV_HOOK + len(bp.FV_ORIG), "fw_val"))
                if "pbname" in man["groups"]:       # GetString site -> pb_name_hook, picmode case 22 immediate (.pbn: .stub3 window)
                    extra.append((bp.OSD_HOOK, bp.OSD_HOOK + len(bp.OSD_ORIG), "osd->pb_name_hook"))
                    extra.append((bp.PB_IMM, bp.PB_IMM + 3, "pb_picmode_imm"))
                stray, touched = ram_delta_audit(payload, ram, stock, extra)
                chk("every changed byte equals the live-RAM-tested image, except the known windows",
                    not stray, (f"windows changed: {','.join(sorted(touched)) or 'none'}" if not stray
                                else f"{len(stray)} runs outside them, first {stray[0]}"))
        if kind == "shot":
            chk("base is the flashed L6g block 0", hashlib.sha256(base).hexdigest() == L6G_SHA)
            if SHOT_RAM_TESTED is None or SHOT_RAM_TESTED_SHA is None:
                chk("every byte equals the live-RAM-tested shot image", False,
                    "RAM-test this exact image, then pin it as build/ram_tested/shot_L6h.decoded.bin")
            else:
                ref = SHOT_RAM_TESTED.read_bytes()
                chk("every byte equals the live-RAM-tested shot image",
                    hashlib.sha256(ref).hexdigest() == SHOT_RAM_TESTED_SHA and payload == ref)
            pl_bad, pl_n = pointer_load_audit(base, payload)
            chk("boot load order: replaced pointers lead to the same or an earlier section", not pl_bad,
                "; ".join(pl_bad[:3]) or f"{pl_n} pointers")
            he = site_target(payload, int(man["symbols"]["hls_exit"], 16))
            chk("boot load order: hls_exit -> shot_try loads no later than hls_hook",
                he == 0x6064A5D8 and load_index(he) <= load_index(HLS_HOOK_SITE),
                f"{he:#x} load {load_index(he)}, hls_hook load {load_index(HLS_HOOK_SITE)}")
            r = subprocess.run(["node", str(ROOT / "cc_profiles/verify_shot_bmp.mjs"), "--cave"],
                               capture_output=True, text=True)
            chk("om-emu: shot_try + shot_bmp from the cave build", r.returncode == 0,
                (r.stdout.strip().splitlines() or ["no output"])[-1])
        if kind == "hud":
            chk("base is the RAM-tested L6h (shot) image", hashlib.sha256(base).hexdigest() == SHOT_RAM_TESTED_SHA)
            ref_path, ref_sha = HUD_REFS[sid]
            if not ref_path.exists():
                chk("every byte equals the live-RAM-tested HUD image", False, f"pin it as {ref_path.relative_to(B)}")
            else:
                ref = ref_path.read_bytes()
                chk(f"every byte equals the live-RAM-tested HUD image ({ref_path.name})"
                    + ("" if sid == HUD_CURRENT else "; pinned, the source has moved on"),
                    hashlib.sha256(ref).hexdigest() == ref_sha and payload == ref)
            ht = site_target(payload, HUD_SITE)
            chk("boot load order: GUI filter site -> hud_hook loads no later than the site",
                ht == HUD_TEXT and load_index(ht) <= load_index(HUD_SITE),
                f"{ht:#x} load {load_index(ht)}, site load {load_index(HUD_SITE)}")
            if sid == HUD_CURRENT:
                r = subprocess.run(["node", str(ROOT / "cc_profiles/verify_hud_dof.mjs")], capture_output=True, text=True)
                chk("om-emu: distance-bar HUD checks", r.returncode == 0, (r.stdout.strip().splitlines() or ["no output"])[-1])
        if kind in ("code", "shot", "hud"):
            lo_bad = load_order_audit(man["hooks_applied"], payload)
            chk("boot load order: no hook jumps into a later-loaded section (upstream lesson 5)",
                not lo_bad, "; ".join(lo_bad))
        cont = container_for(payload)
        blk = repack.parse(cont)[0]
        chk("container round trip + sum32 == 0", blk.payload == payload and len(cont) == 21364736)
        chk("restore file == official block 0 container", restore == off[:len(restore)] and
            repack.parse(restore)[0].payload == stock)
        u = updater(cont)
        chk("camera updater accepts (mode 2)", u["ret"] == "0x0000" and u["done"] and "[firmup]...USR Gets" in u["logs"],
            f"ret {u['ret']} logs {u['logs']}")
        flip = bytearray(cont); flip[64 + len(payload) // 2] ^= 1
        uf = updater(bytes(flip))
        chk("negative: 1-bit payload flip rejected", uf["ret"] == "0x3211", f"ret {uf['ret']}")
        mism = bytearray(cont); mism[-32 + 4] ^= 1
        um = updater(bytes(mism))
        chk("negative: header/trailer mismatch rejected", um["ret"] not in ("0x0000",), f"ret {um['ret']}")
        ok = all(c[1] for c in checks) and not bad_stores
        ok_all &= ok
        sha = hashlib.sha256(cont).hexdigest()
        print(f"  => {'CLEARED (emulator/static)' if ok else 'NOT CLEARED'}  main-only sha256 {sha[:16]}…  "
              f"before first half-press: {boot}")
        report.append({"step": sid, "kind": kind, "groups": man["groups"], "title": title,
                       "boot_time_code": boot, "hooks": man["hooks_applied"], "changed_bytes": changed,
                       "container_sha256": sha, "checks": [{"name": n, "ok": o, "detail": d} for n, o, d in checks],
                       "cleared": ok})
        if a.emit and ok:
            name = "E1184100.BIN"          # same name as the proven L0 file; only one E118* on the card
            dst = OUT / sid / "DCOLYMP" / name
            dst.parent.mkdir(parents=True, exist_ok=True)
            dst.write_bytes(cont)
            (OUT / sid / "restore").mkdir(exist_ok=True)
            (OUT / sid / "restore" / "E1184100.BIN").write_bytes(restore)
            print(f"  wrote {dst} and restore/E1184100.BIN (NOT flashed)")

    (OUT / "LADDER.json").write_text(json.dumps(report, indent=2) + "\n")
    print(f"\n{'ALL STEPS CLEARED' if ok_all else 'SOME STEPS NOT CLEARED'} (static + emulator only; "
          f"camera pass criteria in notes/23)")
    return 0 if ok_all else 1


if __name__ == "__main__":
    sys.exit(main())

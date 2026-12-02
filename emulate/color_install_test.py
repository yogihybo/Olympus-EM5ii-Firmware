#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Install-safety emulation of the multi-profile COLOR plugin (notes/12, 15).

Runs the plugin's init() against the real E-M5 II image + the real
COLOR_PLUGIN.BIN (code + appended profile pack), then asserts BOTH resident
hooks install correctly and behave BOOT/LIVEVIEW-SAFE:

  * selector hook (0x604df2b6): a non-carrier picture mode replays the stock path
    untouched; each carrier mode reaches the PEN-F builder with THAT profile's
    saturation block (so the right look is dispatched per profile);
  * string-getter hook (0x60c012cb): a mapped label id returns that profile's
    custom name; an unmapped id returns the stock string pointer; id>=379 -> 0
    (the getter's own bound). I.e. the relabel never corrupts other UI strings.

This checks the brick-relevant behaviour (hook bytes, relocation into B, pack
dispatch, getter faithfulness). It does NOT check COLOR output correctness --
that needs the image pipeline model (om-emu), separately.
"""
import os
import struct
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "plugin"))
from mn103_trace import CPU, Mem, MemFault, canon, parse_dis  # noqa: E402
from profile_pack import parse_pack, REC_SAT, REC_NAME, HDR_SIZE  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
IMAGE = ROOT / "em5ii_4.1/00_0100_40300020.decoded.bin"
PENF = ROOT / "penf_3.1/00_0100_403a0020.decoded.bin"

# COLOR_VARIANT selects which single-hook / both build to test (notes/16 Stage 4).
# Each variant has its own ELF because the .ifndef changes init's size.
_VARIANTS = {   # variant: (PLUGIN.BIN, color.elf, install_color, install_relabel)
    "both":    ("COLOR_PLUGIN.BIN",  "color_both.elf",    True,  True),
    "color":   ("COLOR_COLOR.BIN",   "color_color.elf",   True,  False),
    "relabel": ("COLOR_RELABEL.BIN", "color_relabel.elf", False, True),
}
VARIANT = os.environ.get("COLOR_VARIANT", "both")
if VARIANT not in _VARIANTS:
    raise SystemExit(f"COLOR_VARIANT must be one of {list(_VARIANTS)}")
_bin, _elf, INSTALL_COLOR, INSTALL_RELABEL = _VARIANTS[VARIANT]
ELF = ROOT / "plugin/build" / _elf
PLUGIN = ROOT / "plugin/build" / _bin
OBJDUMP = "C:/msys64/opt/mn10300/bin/mn10300-elf-objdump.exe"
NM = "C:/msys64/opt/mn10300/bin/mn10300-elf-nm.exe"

BASE = 0x60021020
B_UNC = 0xA1800000
Bc = canon(B_UNC)                 # 0x61800000
HOOK = 0x604DF2B6
RESUME_STOCK = 0x604DF2BF
EXIT_CACHE_TAG = 0x604DF2A6
EXIT_CLEAR_DIRTY = 0x604DF2F5
RELABEL_HOOK = 0x60C012CB
GETTER_TBLOFF = 792               # getter: a0 = *(table + 792 + 4*id)
COLOR_TABLE = 0x60620F14
PENF_GAIN_POINTERS = 0x6062FEF8

A2 = 0x61E00000                   # processing context scratch
A3 = 0x61E01000                   # request scratch
STRTAB = 0x61E05000               # fake UI string table for relabel fallback
STOP = 0x61FFFFF0                 # sentinel return address
GREEN, RED, DIM, RST = "\033[32m", "\033[31m", "\033[2m", "\033[0m"
RES = []


def check(name, ok, detail=""):
    RES.append(ok)
    print(f"  [{GREEN+'PASS'+RST if ok else RED+'FAIL'+RST}] {name}" + (f" {DIM}{detail}{RST}" if detail else ""))


def syms():
    out = subprocess.run([NM, str(ELF)], capture_output=True, text=True, check=True).stdout
    s = {}
    for ln in out.splitlines():
        p = ln.split()
        if len(p) == 3:
            s[p[2]] = int(p[0], 16)
    return s


def load_code():
    txt = subprocess.run([OBJDUMP, "-d", "-m", "am33-2",
                          f"--adjust-vma={Bc:#x}", str(ELF)],
                         capture_output=True, text=True, check=True).stdout
    return parse_dis(txt, reloc=0)


def _redecode(mem, n):
    import tempfile
    patched = bytes(mem.read(B_UNC + i, 1) for i in range(n))
    with tempfile.NamedTemporaryFile(suffix=".bin", delete=False) as f:
        f.write(patched); tmp = f.name
    txt = subprocess.run(
        [OBJDUMP, "-D", "-m", "am33-2", "-b", "binary",
         f"--adjust-vma={Bc:#x}", str(tmp)],
        capture_output=True, text=True, check=True).stdout
    Path(tmp).unlink()
    return parse_dis(txt, reloc=0)


def main():
    for p in (IMAGE, ELF, PLUGIN, PENF):
        if not p.exists():
            print(f"missing {p} -- run plugin/color_build.sh first"); return 2
    S = syms()
    code = load_code()
    plugin = PLUGIN.read_bytes()
    penf = PENF.read_bytes()
    ptrs = struct.unpack_from("<12I", penf, PENF_GAIN_POINTERS - BASE)
    reloff = [p - min(ptrs) for p in ptrs]

    # the appended pack starts at header(32) + code-offset-of-`pack`.
    # In B the pack base is Bc + S['pack']; in PLUGIN.BIN it is at the same offset.
    pack_base_b = Bc + S["pack"]
    pack = parse_pack(plugin, off=S["pack"])
    profs = pack["profiles"]

    mem = Mem(bytearray(IMAGE.read_bytes()))
    mem.add_region(0x61800000, 0x61810000)     # B (plugin + pack)
    mem.add_region(0x61E00000, 0x61E10000)     # a2/a3 scratch + fake string table
    mem.add_region(0x61F00000, 0x61F20000)     # stack
    mem.put(B_UNC, plugin)                      # loader delivered PLUGIN.BIN into B

    raw = IMAGE.read_bytes()

    def orig9(site):
        off = site - BASE
        return list(raw[off:off + 9])

    # ---- run init() ----
    print(f"Install  variant={VARIANT}  run init() (loader-delivered, d0=B)")
    stubs = {canon(Bc + S["builder"]): {"fn": lambda c: None,
             "mask": set("d2 d3 a2 a3".split()), "frame": 96}}
    cpu = CPU(mem, code, stubs)
    cpu.r.update(d0=B_UNC, a0=0x61800000, sp=0x61F18000, pc=Bc + S["init"])
    try:
        cpu.r["sp"] -= 4; mem.write(cpu.r["sp"], 4, STOP)
        cpu.run({STOP}, limit=100000)
        fault = None
    except MemFault as e:
        fault = str(e)
    check("init() ran without fault", fault is None, fault or f"{cpu.steps} steps")
    if fault:
        return _summary()

    # ---- selector hook bytes ----
    if INSTALL_COLOR:
        hook = [mem.read(canon(HOOK) + i, 1) for i in range(9)]
        rel = struct.unpack("<i", bytes(hook[1:5]))[0]
        check("selector hook opcode jmp (0xdc)", hook[0] == 0xDC, f"{hook[0]:#04x}")
        check("selector hook -> Bc+color_stub",
              (HOOK + rel) & 0xFFFFFFFF == (Bc + S["color_stub"]) & 0xFFFFFFFF,
              f"-> {(HOOK+rel)&0xFFFFFFFF:#010x}")
        check("selector hook padded with nops", hook[5:9] == [0xCB] * 4, str(hook[5:9]))
    else:
        now = [mem.read(canon(HOOK) + i, 1) for i in range(9)]
        check("selector site UNTOUCHED (color hook not installed)", now == orig9(HOOK), "")

    # ---- relabel hook bytes ----
    if INSTALL_RELABEL:
        rh = [mem.read(canon(RELABEL_HOOK) + i, 1) for i in range(9)]
        rrel = struct.unpack("<i", bytes(rh[1:5]))[0]
        check("relabel hook opcode jmp (0xdc)", rh[0] == 0xDC, f"{rh[0]:#04x}")
        check("relabel hook -> Bc+relabel_stub",
              (RELABEL_HOOK + rrel) & 0xFFFFFFFF == (Bc + S["relabel_stub"]) & 0xFFFFFFFF,
              f"-> {(RELABEL_HOOK+rrel)&0xFFFFFFFF:#010x}")
        check("relabel hook padded with nops", rh[5:9] == [0xCB] * 4, str(rh[5:9]))
    else:
        now = [mem.read(canon(RELABEL_HOOK) + i, 1) for i in range(9)]
        check("relabel site UNTOUCHED (relabel hook not installed)", now == orig9(RELABEL_HOOK), "")

    # ---- relocations into B ----
    ref = mem.read(canon(B_UNC + S["builder"] + 77), 4)
    check("builder gain-ptr ref relocated to Bc+gain_ptrs", ref == Bc + S["gain_ptrs"], f"{ref:#010x}")
    good = all(mem.read(canon(B_UNC + S["gain_ptrs"] + 4 * i), 4) == Bc + S["gain_data"] + reloff[i]
               for i in range(12))
    check("12 gain pointers relocated into B", good)

    # ---- both pack-base immediates patched to Bc+pack ----
    cpb = mem.read(canon(B_UNC + S["color_packbase_imm"]), 4)
    rpb = mem.read(canon(B_UNC + S["relabel_packbase_imm"]), 4)
    check("color stub pack-base := Bc+pack", cpb == pack_base_b, f"{cpb:#010x}")
    check("relabel stub pack-base := Bc+pack", rpb == pack_base_b, f"{rpb:#010x}")

    # re-decode from patched memory so the executed stubs reflect init's rewrites.
    code = _redecode(mem, len(plugin))

    if INSTALL_COLOR:
        # ---- selector: non-carrier mode -> stock ----
        noncarrier = 5
        assert noncarrier not in {p["carrier"] for p in profs}
        print(f"\nStock passthrough  non-carrier mode ({noncarrier}) -> stock path")
        r = _run_color(mem, code, S, mode=noncarrier)
        check("non-carrier reaches RESUME_STOCK (boot/liveview safe)", r["pc"] == RESUME_STOCK, f"pc={r['pc']:#010x}")
        check("non-carrier did NOT call the builder", not r["builder"], "")

        # ---- selector: each carrier mode -> builder with THAT profile's sat ----
        for p in profs:
            print(f"\nCarrier  mode {p['carrier']} ({p['name']!r}) -> builder with profile sat")
            r = _run_color(mem, code, S, mode=p["carrier"])
            want_sat = pack_base_b + p["rec_off"] + REC_SAT
            check(f"[{p['name']}] carrier reached an exit", r["pc"] in (EXIT_CACHE_TAG, EXIT_CLEAR_DIRTY), f"pc={r['pc']:#010x}")
            check(f"[{p['name']}] builder called once", len(r["builder"]) == 1, str(len(r["builder"])))
            if r["builder"]:
                a0, a1, d0, d1 = r["builder"][0]
                check(f"[{p['name']}] builder a0 == COLOR_TABLE", a0 == COLOR_TABLE, f"{a0:#010x}")
                check(f"[{p['name']}] builder a1 == this profile's sat", a1 == want_sat,
                      f"{a1:#010x} want {want_sat:#010x}")
                check(f"[{p['name']}] builder d1 == (12,a2)", d1 == 0xABCD1234, f"{d1:#010x}")

    if INSTALL_RELABEL:
        # ---- relabel: mapped ids return the profile name pointer ----
        print("\nRelabel  mapped label ids -> profile name pointers")
        for p in profs:
            a0 = _run_relabel(mem, code, S, idv=p["label_id"], table=STRTAB)
            want = pack_base_b + p["rec_off"] + REC_NAME
            check(f"id {p['label_id']} -> {p['name']!r} name ptr", a0 == want, f"{a0:#010x} want {want:#010x}")

        # ---- relabel: an unmapped id returns the STOCK string pointer ----
        print("\nRelabel  unmapped id -> stock getter result (no corruption)")
        unmapped = 310  # Vivid, not a carrier here
        assert unmapped not in {p["label_id"] for p in profs}
        sentinel = 0x60ABCDEF
        mem.write(STRTAB + GETTER_TBLOFF + 4 * unmapped, 4, sentinel)
        a0 = _run_relabel(mem, code, S, idv=unmapped, table=STRTAB)
        check(f"unmapped id {unmapped} -> stock *(table+792+4*id)", a0 == sentinel, f"{a0:#010x}")

        # ---- relabel: out-of-range id -> 0 (the getter's own bound) ----
        a0 = _run_relabel(mem, code, S, idv=500, table=STRTAB)
        check("id>=379 -> 0 (getter bound preserved)", a0 == 0, f"{a0:#010x}")

    return _summary()


def _seed_request(mem, mode):
    mem.write(A3 + 8, 1, (mode >> 24) & 0xFF)
    mem.write(A3 + 9, 1, (mode >> 16) & 0xFF)
    mem.write(A3 + 10, 2, mode & 0xFFFF)


def _run_color(mem, code, S, mode):
    _seed_request(mem, mode)
    mem.write(A2 + 12, 4, 0xABCD1234)        # (12,a2) -> builder d1
    mem.write(A2 + 56, 4, 0x00000000)        # (56,a2) dirty flags; bit2 clear
    calls = []
    stubs = {canon(Bc + S["builder"]): {"fn": lambda c: calls.append(
        (c.r["a0"], c.r["a1"], c.r["d0"], c.r["d1"])),
        "mask": set("d2 d3 a2 a3".split()), "frame": 96}}
    cpu = CPU(mem, code, stubs)
    cpu.r.update(a2=A2, a3=A3, sp=0x61F18000, pc=Bc + S["color_stub"])
    try:
        cpu.run({RESUME_STOCK, EXIT_CACHE_TAG, EXIT_CLEAR_DIRTY}, limit=100000)
    except MemFault as e:
        return {"pc": -1, "builder": calls, "fault": str(e)}
    return {"pc": cpu.r["pc"], "builder": calls, "fault": None}


def _run_relabel(mem, code, S, idv, table):
    cpu = CPU(mem, code, {})
    cpu.r.update(a0=table, d0=idv, sp=0x61F18000, pc=Bc + S["relabel_stub"])
    cpu.r["sp"] -= 4; mem.write(cpu.r["sp"], 4, STOP)   # retf returns here
    try:
        cpu.run({STOP}, limit=100000)
    except MemFault as e:
        return f"FAULT {e}"
    return cpu.r["a0"]


def _summary():
    ok = all(RES)
    print(f"\n{'='*52}\n{sum(RES)}/{len(RES)} checks passed  "
          f"{(GREEN+'COLOR INSTALL SAFE'+RST) if ok else (RED+'INSTALL UNSAFE'+RST)}")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())

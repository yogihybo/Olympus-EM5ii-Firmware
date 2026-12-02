#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Install-safety emulation of the COLOR plugin (notes/12).

Runs the plugin's init() against the real E-M5 II image + the real
COLOR_PLUGIN.BIN, then asserts the resident patch was installed correctly and,
crucially, that the installed selector hook is BOOT/LIVEVIEW-SAFE: a non-carrier
picture mode replays the stock path untouched, and only the carrier mode reaches
the builder, with the four documented arguments.

This checks the brick-relevant behaviour (hook bytes, relocation into B, stock
passthrough). It does NOT check COLOR output correctness -- that needs the image
pipeline model (om-emu), separately.
"""
import struct
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from mn103_trace import CPU, Mem, MemFault, canon, parse_dis  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
IMAGE = ROOT / "em5ii_4.1/00_0100_40300020.decoded.bin"
ELF = ROOT / "plugin/build/color.elf"
PLUGIN = ROOT / "plugin/build/COLOR_PLUGIN.BIN"
PENF = ROOT / "penf_3.1/00_0100_403a0020.decoded.bin"
OBJDUMP = "C:/msys64/opt/mn10300/bin/mn10300-elf-objdump.exe"
NM = "C:/msys64/opt/mn10300/bin/mn10300-elf-nm.exe"

BASE = 0x60021020
B_UNC = 0xA1800000
Bc = canon(B_UNC)                 # 0x61800000
HOOK = 0x604DF2B6
RESUME_STOCK = 0x604DF2BF
EXIT_CACHE_TAG = 0x604DF2A6
EXIT_CLEAR_DIRTY = 0x604DF2F5
COLOR_TABLE = 0x60620F14
PENF_GAIN_POINTERS = 0x6062FEF8
CARRIER = 2

A2 = 0x61E00000                   # processing context scratch
A3 = 0x61E01000                   # request scratch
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
    # --adjust-vma shifts every displayed address -- instructions AND branch/call
    # targets -- so objdump prints the runtime (cached B) addresses directly and
    # no operand relocation is needed. ELF VMA 0x20 + Bc == Bc+0x20 == init entry.
    txt = subprocess.run([OBJDUMP, "-d", "-m", "am33-2",
                          f"--adjust-vma={Bc:#x}", str(ELF)],
                         capture_output=True, text=True, check=True).stdout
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
    lo = min(ptrs)
    reloff = [p - lo for p in ptrs]

    mem = Mem(bytearray(IMAGE.read_bytes()))
    mem.add_region(0x61800000, 0x61810000)     # B (plugin)
    mem.add_region(0x61E00000, 0x61E10000)     # a2/a3 scratch
    mem.add_region(0x61F00000, 0x61F20000)     # stack
    mem.put(B_UNC, plugin)                      # loader delivered PLUGIN.BIN into B

    builder_calls = []
    stubs = {
        # stand in for the PEN-F builder: record args, return like ret [...],96
        canon(Bc + S["builder"]): {"fn": lambda c: builder_calls.append(
            (c.r["a0"], c.r["a1"], c.r["d0"], c.r["d1"])),
            "mask": set("d2 d3 a2 a3".split()), "frame": 96},
    }

    # ---- run init() ----
    print("Install  run init() (loader-delivered, d0=B)")
    cpu = CPU(mem, code, stubs)
    cpu.r.update(d0=B_UNC, a0=0x61800000, sp=0x61F18000, pc=Bc + S["init"])
    try:
        # init ends in rets; seed the return addr on stack to a sentinel stop.
        STOP = 0x61FFFFF0
        cpu.r["sp"] -= 4; mem.write(cpu.r["sp"], 4, STOP)
        cpu.run({STOP}, limit=100000)
        fault = None
    except MemFault as e:
        fault = str(e)
    check("init() ran without fault", fault is None, fault or f"{cpu.steps} steps")
    if fault:
        return _summary()

    # ---- assert the installed hook ----
    hook = [mem.read(canon(HOOK) + i, 1) for i in range(9)]
    rel = struct.unpack("<i", bytes(hook[1:5]))[0]
    tgt = (HOOK + rel) & 0xFFFFFFFF
    check("hook opcode is jmp (0xdc)", hook[0] == 0xDC, f"{hook[0]:#04x}")
    check("hook jumps to resident stub (Bc+stub)", tgt == canon(Bc + S["stub"]) or
          tgt == Bc + S["stub"], f"-> {tgt:#010x} (want {Bc + S['stub']:#010x})")
    check("hook padded with nops (0xcb)", hook[5:9] == [0xCB] * 4, str(hook[5:9]))

    # ---- assert relocations into B ----
    sat_field = mem.read(canon(B_UNC + S["stub_sat_mov"] + 2), 4) if "stub_sat_mov" in S else None
    # builder gain-ptr ref at builder+77
    ref = mem.read(canon(B_UNC + S["builder"] + 77), 4)
    check("builder gain-ptr ref relocated to Bc+gain_ptrs", ref == Bc + S["gain_ptrs"],
          f"{ref:#010x}")
    good = all(mem.read(canon(B_UNC + S["gain_ptrs"] + 4 * i), 4) == Bc + S["gain_data"] + reloff[i]
               for i in range(12))
    check("12 gain pointers relocated into B", good)
    if sat_field is not None:
        check("stub SAT immediate = Bc+sat", sat_field == Bc + S["sat"], f"{sat_field:#010x}")

    # Re-decode the plugin FROM PATCHED MEMORY so the executed stub reflects
    # init's self-modifications (the SAT immediate it rewrote in place). Without
    # this the interpreter would run the link-time placeholder, not the runtime
    # value -- the stub is genuinely self-modified by init.
    code = _redecode(mem, len(plugin))

    # ---- run the installed stub: NON-carrier mode must replay stock ----
    print("\nStock passthrough  non-carrier mode (5) -> stock path")
    _seed_request(mem, mode=5)
    _seed_ctx(mem)
    r = _run_stub(mem, code, S, Bc, stop={RESUME_STOCK, EXIT_CACHE_TAG, EXIT_CLEAR_DIRTY})
    check("non-carrier reaches RESUME_STOCK (boot/liveview safe)",
          r["pc"] == RESUME_STOCK, f"pc={r['pc']:#010x}")
    check("non-carrier did NOT call the builder", not r["builder"], "")

    # ---- carrier mode must reach the builder with the right args ----
    print("\nCarrier  mode 2 -> builder with COLOR args")
    builder_calls.clear()
    _seed_request(mem, mode=CARRIER)
    _seed_ctx(mem)
    r = _run_stub(mem, code, S, Bc, stop={RESUME_STOCK, EXIT_CACHE_TAG, EXIT_CLEAR_DIRTY})
    check("carrier reached an exit (cache-tag/clear-dirty)",
          r["pc"] in (EXIT_CACHE_TAG, EXIT_CLEAR_DIRTY), f"pc={r['pc']:#010x}")
    check("carrier called the builder once", len(r["builder"]) == 1, str(len(r["builder"])))
    if r["builder"]:
        a0, a1, d0, d1 = r["builder"][0]
        check("builder a0 == COLOR_TABLE", a0 == COLOR_TABLE, f"{a0:#010x}")
        check("builder a1 == Bc+sat (relocated SAT_VALUES)", a1 == Bc + S["sat"], f"{a1:#010x}")
        check("builder d1 == (12,a2) request value", d1 == 0xABCD1234, f"{d1:#010x}")

    return _summary()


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


def _seed_request(mem, mode):
    # mode = byte8<<24 | byte9<<16 | halfword10
    mem.write(A3 + 8, 1, (mode >> 24) & 0xFF)
    mem.write(A3 + 9, 1, (mode >> 16) & 0xFF)
    mem.write(A3 + 10, 2, mode & 0xFFFF)


def _seed_ctx(mem):
    mem.write(A2 + 12, 4, 0xABCD1234)    # (12,a2) request param -> builder d1
    mem.write(A2 + 56, 4, 0x00000000)    # (56,a2) dirty flags; bit2 clear -> clear_dirty exit


def _run_stub(mem, code, S, Bc, stop):
    calls = []
    stubs = {canon(Bc + S["builder"]): {"fn": lambda c: calls.append(
        (c.r["a0"], c.r["a1"], c.r["d0"], c.r["d1"])),
        "mask": set("d2 d3 a2 a3".split()), "frame": 96}}
    cpu = CPU(mem, code, stubs)
    cpu.r.update(a2=A2, a3=A3, sp=0x61F18000, pc=Bc + S["stub"])
    try:
        cpu.run(stop, limit=100000)
    except MemFault as e:
        return {"pc": -1, "builder": calls, "fault": str(e)}
    return {"pc": cpu.r["pc"], "builder": calls, "fault": None}


def _summary():
    ok = all(RES)
    print(f"\n{'='*52}\n{sum(RES)}/{len(RES)} checks passed  "
          f"{(GREEN+'COLOR INSTALL SAFE'+RST) if ok else (RED+'INSTALL UNSAFE'+RST)}")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Boot-safety emulation of the half-press hook -> loader -> plugin path.

Executes the ACTUAL patched-image bytes of our stub (hook/latch/loader/CRC/API
thunks) and the ACTUAL PLUGIN.BIN, with every firmware entry stubbed using its
GROUND-TRUTH `ret mask,imm` read from the firmware (see notes/05, notes/08).
Because the stub pops with the real ABI frame -- not the one our call site wrote
-- a wrong call-site frame would desync the stack and fault here instead of on
the camera. We assert the invariants a bad flash would violate:

  1. no access outside declared memory regions (strict fault model);
  2. control returns to RESUME 0x606cd4af with d0 = event and a2 = out-ptr
     intact, and the stack balanced to its entry value (the half-press handler
     continues exactly as if unhooked);
  3. the latch makes the loader run AT MOST once (second half-press skips it);
  4. the loader validates magic / fwid / size / CRC-32 and only then enters the
     plugin, at cached B+32 with a0=api_table and d0=B;
  5. the plugin reaches the firmware only through the API table: trace, then
     fopen/fwrite/fclose, with the right arguments.

This is a mnemonic-level executor, not silicon: it proves control-flow and ABI
safety, NOT that the live event id / heap class / updater erase-scope hold
(those remain the pre-flash checks in notes/09).
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from mn103_trace import (CPU, Mem, MemFault, canon, parse_dis, u32,  # noqa: E402
                         BASE)

ROOT = Path(__file__).resolve().parents[1]
IMAGE = ROOT / "stub/build/00_0100_40300020.decoded.patched.bin"
STUB_DIS = ROOT / "emulate/build/stub.dis"
PLUGIN_DIS = ROOT / "emulate/build/plugin.dis"
PLUGIN_BIN = ROOT / "plugin/build/PLUGIN.BIN"

HOOK_ENTRY = 0x603F8128
RESUME = 0x606CD4AF
LATCH = 0xA03F82D4            # uncached; canon() folds to 0x603f82d4 in the image
API_TABLE = 0x603F8284
PLUGIN_INIT = 0x61800020     # cached B + 32 (entry the loader computes)

EVENT = 0x02000100           # EVENT_HALFPRESS
B_UNCACHED = 0xA1800000      # scheap_alloc result (uncached working buffer)
OUT_PTR = 0x61E08000         # a2 at the hook: the event-output buffer
SP0 = 0x61F18000
HANDLE = 0x00000100

GREEN, RED, DIM, RST = "\033[32m", "\033[31m", "\033[2m", "\033[0m"


def read_cstr(mem, addr, limit=48):
    out = bytearray()
    for i in range(limit):
        b = mem.read(addr + i, 1)
        if b == 0:
            break
        out.append(b)
    return out.decode("latin1")


def build_stubs(mem, plugin_bytes, calls):
    """addr -> {name, fn, mask, frame}; mask/frame are the firmware's real ret."""
    def rec(name):
        calls.append(name)

    def wait_event(c):
        rec("WAIT_EVENT"); c.r["d0"] = EVENT          # returns the pending event
    def scheap_alloc(c):
        rec("SCHEAP_ALLOC"); c.r["a0"] = B_UNCACHED   # working buffer
    def scheap_free(c):
        rec("SCHEAP_FREE")
    def fopen(c):
        rec(f"FOPEN({read_cstr(mem, c.r['a0'])!r},{read_cstr(mem, c.r['a1'])!r})")
        c.r["d0"] = HANDLE
    def filesize(c):
        rec("FILESIZE"); c.r["d0"] = len(plugin_bytes)
    def fread(c):
        n = min(c.r["d0"], len(plugin_bytes))
        mem.put(c.r["a1"], plugin_bytes[:n])          # deliver PLUGIN.BIN to buf
        rec(f"FREAD(buf={c.r['a1']:#010x},n={n})"); c.r["d0"] = n
    def fclose(c):
        rec("FCLOSE"); c.r["d0"] = 0
    def fwrite(c):
        rec(f"FWRITE(h={c.r['a0']:#x},buf={c.r['a1']:#010x},sz={c.r['d0']},n={c.r['d1']})")
        c.r["d0"] = c.r["d0"]
    def trace(c):
        rec(f"TRACE({read_cstr(mem, c.r['a0'])!r})")

    S = lambda fn, mask, frame: {"fn": fn, "mask": set(mask), "frame": frame}
    return {
        0x602D4211: S(wait_event, "d2 d3 a2 a3".split(), 0x54),
        0x600233B6: S(scheap_alloc, [], 4),
        0x600233F5: S(scheap_free, [], 4),
        0x6058C531: S(fopen, [], 4),
        0x6058CE3B: S(filesize, "d2 d3 a2 a3".split(), 0x2C),
        0x6058C6C3: S(fread, "d2 d3 a2 a3".split(), 0x18),
        0x6058C53A: S(fclose, "d2 a2 a3".split(), 0x10),
        0x6058C5B7: S(fwrite, "d2 d3 a2 a3".split(), 0x18),
        0x60023DFE: S(trace, "d2 a2 a3".split(), 0x10),
    }


def fresh_mem(image, plugin_bytes):
    mem = Mem(image)
    mem.add_region(0x61800000, 0x61810000)   # scheap working buffer B (cached)
    mem.add_region(0x61E00000, 0x61E10000)   # event-output buffer (a2)
    mem.add_region(0x61F00000, 0x61F20000)   # stack
    return mem


def load_code():
    code = parse_dis(STUB_DIS.read_text())             # absolute 0x603f8128..
    code.update(parse_dis(PLUGIN_DIS.read_text(), reloc=canon(B_UNCACHED)))
    return code


def new_cpu(mem, code, plugin_bytes, calls, mutate=None):
    stubs = build_stubs(mem, plugin_bytes, calls)
    if mutate:
        mutate(stubs)
    cpu = CPU(mem, code, stubs)
    cpu.r.update(sp=SP0, a2=OUT_PTR, pc=HOOK_ENTRY)
    return cpu


def simulate(image, plugin, latch=0, mutate=None, filesize=None):
    """One half-press. Returns outcome dict (fault / regs / call trace / init ctx)."""
    mem = fresh_mem(image, plugin)
    mem.write(LATCH, 1, latch)
    calls = []
    cpu = new_cpu(mem, code_cache, plugin, calls, mutate)
    if filesize is not None:                           # override reported file size
        cpu.stubs[0x6058CE3B]["fn"] = (lambda n: (lambda c: c.r.__setitem__("d0", n)))(filesize)
    init = {}
    cpu.watch[PLUGIN_INIT] = lambda c: init.update(a0=c.r["a0"], d0=c.r["d0"])
    try:
        cpu.run({RESUME}, limit=200000)
        fault = None
    except MemFault as e:
        fault = str(e)
    return dict(fault=fault, pc=cpu.r["pc"], d0=cpu.r["d0"], a2=cpu.r["a2"],
                sp=cpu.r["sp"], calls=calls, init=init, mem=mem)


def failsafe(out):
    """True iff the camera boots on: no fault, reached RESUME, event/out-ptr
    intact, stack balanced -- regardless of whether the plugin loaded."""
    return (out["fault"] is None and out["pc"] == RESUME and out["d0"] == EVENT
            and out["a2"] == OUT_PTR and out["sp"] == SP0)


RESULTS = []
def check(name, ok, detail=""):
    RESULTS.append(ok)
    tag = f"{GREEN}PASS{RST}" if ok else f"{RED}FAIL{RST}"
    print(f"  [{tag}] {name}" + (f" {DIM}{detail}{RST}" if detail else ""))


def main():
    for p in (IMAGE, STUB_DIS, PLUGIN_DIS, PLUGIN_BIN):
        if not p.exists():
            print(f"missing {p} -- run stub/build.sh, plugin/build.sh, and the "
                  f"objdump dumps first"); return 2
    global code_cache
    image = bytearray(IMAGE.read_bytes())
    plugin = PLUGIN_BIN.read_bytes()
    code = code_cache = load_code()
    print(f"image {len(image):,} B  |  stub insns {sum(1 for a in code if a < 0x60800000)}"
          f"  |  plugin insns {sum(1 for a in code if a >= 0x61800000)}"
          f"  |  PLUGIN.BIN {len(plugin)} B\n")

    # ---- Run 1: first half-press, latch clear -> full load+run path ----
    print("Run 1  first half-press (latch clear)")
    mem = fresh_mem(image, plugin)
    mem.write(LATCH, 1, 0)                    # latch starts clear
    calls = []
    cpu = new_cpu(mem, code, plugin, calls)
    init_ctx = {}
    def on_init(c):
        init_ctx.update(a0=c.r["a0"], d0=c.r["d0"], sp=c.r["sp"])
    cpu.watch[PLUGIN_INIT] = on_init
    try:
        cpu.run({RESUME}, limit=200000)
        faulted = None
    except MemFault as e:
        faulted = str(e)

    check("no memory fault / bad fetch", faulted is None, faulted or f"{cpu.steps} steps")
    if faulted:
        _dump_tail(cpu); _summary(); return 1
    check("control reached RESUME 0x606cd4af", cpu.r["pc"] == RESUME)
    check("d0 == event id on resume", cpu.r["d0"] == EVENT,
          f"d0={cpu.r['d0']:#010x}")
    check("a2 (out-ptr) intact on resume", cpu.r["a2"] == OUT_PTR,
          f"a2={cpu.r['a2']:#010x}")
    check("stack balanced to entry sp", cpu.r["sp"] == SP0,
          f"sp={cpu.r['sp']:#010x} (entry {SP0:#010x})")
    check("latch set after first press", mem.read(LATCH, 1) == 1)

    loader_seq = ["SCHEAP_ALLOC", "FOPEN", "FILESIZE", "FREAD", "FCLOSE"]
    got = [c.split("(")[0] for c in calls]
    check("loader called scheap/fopen/filesize/fread/fclose in order",
          got[:6] == ["WAIT_EVENT"] + loader_seq, " -> ".join(got[:6]))

    check("plugin init reached (CRC-32 + header validated)", bool(init_ctx))
    if init_ctx:
        check("init a0 == api_table", init_ctx["a0"] == API_TABLE,
              f"a0={init_ctx['a0']:#010x}")
        check("init d0 == B (uncached working buffer)", init_ctx["d0"] == B_UNCACHED,
              f"d0={init_ctx['d0']:#010x}")

    tail = [c for c in calls if c.startswith(("TRACE", "FWRITE")) or
            (c.startswith("FOPEN") and "E118MOD" in c)]
    check("plugin ran: trace -> fopen(RAN.TXT) -> fwrite",
          [t.split("(")[0] for t in got[6:]][:4] == ["TRACE", "FOPEN", "FWRITE", "FCLOSE"],
          " -> ".join(got[6:]))
    fw = next((c for c in calls if c.startswith("FWRITE")), "")
    check("plugin fwrite wrote 16 bytes x1", "sz=16,n=1" in fw, fw)

    print(f"  {DIM}fw-call trace: {' , '.join(calls)}{RST}")

    # ---- Run 2: second half-press, latch already set -> loader skipped ----
    print("\nRun 2  second half-press (latch set, same memory)")
    calls2 = []
    cpu2 = CPU(mem, code, build_stubs(mem, plugin, calls2))   # latch still 1 in mem
    cpu2.r.update(sp=SP0, a2=OUT_PTR, pc=HOOK_ENTRY, d0=0, d1=0)
    try:
        cpu2.run({RESUME}, limit=50000)
        f2 = None
    except MemFault as e:
        f2 = str(e)
    check("no fault on second press", f2 is None, f2 or "")
    check("reached RESUME again", cpu2.r["pc"] == RESUME)
    check("d0 == event id (passed through)", cpu2.r["d0"] == EVENT,
          f"d0={cpu2.r['d0']:#010x}")
    check("loader NOT re-entered (latch guard)", "SCHEAP_ALLOC" not in
          [c.split("(")[0] for c in calls2], " , ".join(calls2) or "only WAIT_EVENT")
    check("stack balanced on second press", cpu2.r["sp"] == SP0)

    # ---- Negative controls: prove the test has teeth + the loader is fail-safe ----
    print("\nNegative controls")
    entered = lambda o: any(c.startswith("TRACE") for c in o["calls"])

    bad_crc = bytearray(plugin); bad_crc[8] ^= 0xFF          # body byte -> CRC mismatch
    o = simulate(image, bytes(bad_crc))
    check("corrupt-CRC plugin REJECTED, camera still boots",
          failsafe(o) and not entered(o),
          "rejected+resumed" if failsafe(o) and not entered(o) else str(o["fault"]))

    bad_magic = bytearray(plugin); bad_magic[0] ^= 0xFF      # not 'E118'
    o = simulate(image, bytes(bad_magic))
    check("wrong-magic file REJECTED, camera still boots",
          failsafe(o) and not entered(o))

    bad_fwid = bytearray(plugin); bad_fwid[12] ^= 0x01       # wrong body id
    o = simulate(image, bytes(bad_fwid))
    check("wrong-fwid file REJECTED, camera still boots",
          failsafe(o) and not entered(o))

    o = simulate(image, plugin, filesize=20)                 # < 33-byte minimum
    check("undersize file REJECTED (size gate), camera boots",
          failsafe(o) and not entered(o))
    o = simulate(image, plugin, filesize=0x8000)             # > 16 KiB buffer
    check("oversize file REJECTED (size gate), camera boots",
          failsafe(o) and not entered(o))

    # Teeth: feed the loader's fread a WRONG ABI frame; a real desync must NOT
    # look boot-safe (else our all-green run 1 would be meaningless).
    def wreck(stubs): stubs[0x6058C6C3]["frame"] = 0x10      # true frame is 0x18
    o = simulate(image, plugin, mutate=wreck)
    check("wrong fread ret-frame is DETECTED (not falsely boot-safe)",
          not failsafe(o), o["fault"] or f"pc={o['pc']:#x} sp={o['sp']:#x}")

    return _summary()


def _dump_tail(cpu, n=24):
    print(f"\n  {DIM}last {n} regs/pc: pc={cpu.r['pc']:#010x} sp={cpu.r['sp']:#010x} "
          f"d0={cpu.r['d0']:#010x} a2={cpu.r['a2']:#010x}{RST}")
    print(f"  {DIM}fw calls so far: {cpu.calls}{RST}")


def _summary():
    ok = all(RESULTS)
    print(f"\n{'='*52}\n{sum(RESULTS)}/{len(RESULTS)} checks passed  "
          f"{(GREEN+'BOOT-SAFE (control/ABI)'+RST) if ok else (RED+'INVARIANT VIOLATED'+RST)}")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())

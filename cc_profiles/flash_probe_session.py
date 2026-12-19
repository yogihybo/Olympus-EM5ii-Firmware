#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""The read-only flash probe on the camera (flash_ext_probe.s, notes/46): slices, session, check.

  python flash_probe_session.py slices           cut NP (probe) and NH (hook sector) into OUT
  python flash_probe_session.py run              memload both, wait for OUT/go, dump the large heap to the card
  python flash_probe_session.py check DIR        find the probe's block in the dumps O0..OA and compare the pages
`run` holds the camera's one U_SHELL connection: start it, half-press once, then create OUT/go.
"""
import struct, sys, time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT, MAIN = ROOT / "build/flash-probe", ROOT / "build/L6n-ph2/main.decoded.bin"
EXT = ROOT / "cc_profiles/build/flash_ext"
BASE, FLASH = 0x60021020, 0x40300020
PROBE, HOOK_SEC, HOOK = 0x603FC000, 0x603F8000, 0x603F8158
HEAP, HEAP_END, STEP = 0xA140C800, 0xA14B9600, 65536  # scheap_phyalloc's 16 KiB blocks, sector-aligned
DUMPS = [(f"O{'0123456789A'[i]}", HEAP + i * STEP, min(STEP, HEAP_END - HEAP - i * STEP)) for i in range(11)]
PAGES = [0x40300000, 0x40B00000, 0x41410800, 0x41418000, 0x4175F800]


def slices():
    img, probe = MAIN.read_bytes(), (EXT / "probe.bin").read_bytes()
    entry = int((EXT / "probe_entry.txt").read_text(), 16)
    o = PROBE - BASE
    assert len(probe) <= 1024 and img[o:o + 1024] == b"\xff" * 1024, "gap not blank"
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "NP").write_bytes(probe + b"\xff" * (1024 - len(probe)))
    s = bytearray(img[HOOK_SEC - BASE:HOOK_SEC - BASE + 512])
    h = HOOK - HOOK_SEC
    assert s[h] == 0xDC and (HOOK + struct.unpack_from("<i", s, h + 1)[0]) == 0x6064A5D8, "not L6n's hls_exit jmp"
    struct.pack_into("<i", s, h + 1, entry - HOOK)
    (OUT / "NH").write_bytes(s)
    print(f"NP {len(probe)} B, entry {entry:#x}; NH: the jmp at {HOOK:#x}; dumps {DUMPS[0][1]:#x}..{DUMPS[-1][1] + DUMPS[-1][2]:#x}")


def run():
    import importlib.util, socket
    sp = importlib.util.spec_from_file_location("ushell", ROOT / "cc_profiles/ushell.py")
    u = importlib.util.module_from_spec(sp); sp.loader.exec_module(u)
    go = OUT / "go"
    go.unlink(missing_ok=True)
    loads = ["file memload NP a03fc000 1024", "file memload NH a03f8000 512"]  # the hook last
    dumps = [f"file memdump {n} {a:x} {l}" for n, a, l in DUMPS]
    assert all(len(c) <= 30 for c in loads + dumps)

    def cmd(s, c):
        for i in range(15):
            if "status = 0x0000" in u.send_cmd(s, c, 8.0, 0.8):
                return
            time.sleep(2)
        raise SystemExit(f"ABORT: {c}")

    end = time.time() + 60
    while True:
        try:
            s = socket.create_connection(("192.168.0.10", 23), timeout=5)
            break
        except OSError:
            if time.time() > end:
                raise
            time.sleep(2)
    print(u.recv_idle(s, 3, 0.8, 6).decode("latin1", "replace"), flush=True)
    s.sendall(b"\r\n"); u.recv_idle(s, 3, 0.8, 6)
    for c in loads:
        cmd(s, c)
    print("LOADED: half-press once, then create", go, flush=True)
    end = time.time() + 900
    while not go.exists():
        if time.time() > end:
            raise SystemExit("no go file in 15 min")
        time.sleep(0.5)
    for c in dumps:
        cmd(s, c)
    print("DONE", flush=True)


def check(d):
    heap = b"".join((Path(d) / n).read_bytes() for n, _, _ in DUMPS)
    img = MAIN.read_bytes()
    at = [i for i in range(64, len(heap) - 16383, 64) if heap[i:i + 4] == b"NPRB"] + \
         [i for i in range(0, len(heap) - 12288, 16) if i % 64 and heap[i:i + 4] == b"NPRB"]
    if not at:
        sys.exit("no probe block in the dumps: the probe did not run (or found no heap block)")
    b = heap[at[0]:at[0] + 12288]
    w = struct.unpack_from("<8I", b)
    print(f"block at {HEAP + at[0]:#x}; read results {[hex(x) for x in w[1:6]]}; ext_load {w[6]}, state {w[7]}")
    ok = w[1:6] == (0,) * 5 and w[6] == 1 and w[7] == 1
    for n, p in enumerate(PAGES, 1):
        got, o = b[2048 * n:2048 * n + 2048], p - FLASH
        lo, hi = max(0, -o), min(2048, len(img) - o)
        same = got[lo:hi] == img[o + lo:o + hi]
        ok &= same
        rest = got[:lo] + got[hi:]
        print(f"  {p:#x}: {'matches the flashed build' if same else 'DIFFERS'}" + (f"; {len(rest)} B of container header / trailer: {rest.hex()}" if rest else ""))
    print("PASS" if ok else "FAIL")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    {"slices": slices, "run": run, "check": lambda: check(sys.argv[2])}[sys.argv[1]]()

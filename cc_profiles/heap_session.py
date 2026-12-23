#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""heap_session.py — how much of its 16 KB heap slots and image buffers the camera uses, read over its one U_SHELL connection.

  python -I cc_profiles/heap_session.py run [--minutes 4] [--host 192.168.0.10]   # writes HAnn / HBnn (512 B each) to the card
  python -I cc_profiles/heap_session.py show D:/                                  # the card in the PC: the table

Reads only: `file memdump` of two sectors, again and again while the user works the camera: 0xa1c15c00 (the slots' bitmaps, notes/46) and
0xa1c29000 (the image buffer pool, notes/52). A dump the camera refuses (busy with the card) is tried again. Times go to --log.
"""
import argparse
import socket
import struct
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "cc_profiles"))
import ushell as u  # noqa: E402

SECT = (("HA", 0xA1C15C00), ("HB", 0xA1C29000))


def run(a):
    end = time.time() + 300
    while True:                                   # a connect that fails does not use up the camera's one session
        try:
            s = socket.create_connection((a.host, a.port), timeout=5)
            break
        except OSError:
            if time.time() > end:
                raise SystemExit(f"no camera at {a.host}: is the PC on its Wi-Fi?")
            time.sleep(3)
    a.log.parent.mkdir(exist_ok=True)
    with s, a.log.open("w", encoding="utf8") as log:
        print(u.recv_idle(s, 3, 0.8, 6).decode("latin1", "replace"), flush=True)
        s.sendall(b"\r\n")
        u.recv_idle(s, 3, 0.8, 6)
        t0, n = time.time(), 0
        while time.time() - t0 < a.minutes * 60 and n < 100:
            for pre, adr in SECT:
                c = f"file memdump {pre}{n:02d} {adr:x} 512"
                assert len(c) <= 30, c
                t, tries, ok = time.time() - t0, 0, False
                while not ok and tries < 12:
                    tries += 1
                    ok = "status = 0x0000" in u.send_cmd(s, c, 4.0, 0.4)
                    if not ok:
                        time.sleep(0.3)
                log.write(f"{pre}{n:02d} {t:.1f} {time.time() - t0:.1f} {tries} {'ok' if ok else 'FAILED'}\n")
                log.flush()
            n += 1
            time.sleep(a.every)
    print("DONE", n, "samples", flush=True)


def show(a):
    times = {x[0]: x[1:] for x in map(str.split, a.log.read_text().splitlines())} if a.log.exists() else {}
    worst, lor = 0, 0
    for n in range(100):
        f, g = (Path(a.card) / f"{p}{n:02d}" for p, _ in SECT)
        if not f.exists():
            continue
        b = f.read_bytes()
        phy = (struct.unpack_from("<Q", b, 0x3C)[0]) & ((1 << 43) - 1)
        free, best = 0, 0
        for i in range(43):
            free = 0 if phy >> i & 1 else free + 1
            best = max(best, free)
        used = phy.bit_count()
        worst, lor = max(worst, used), lor | phy
        banks = [struct.unpack_from(k, b, o)[0].bit_count() for k, o in (("<Q", 0x2C), ("<I", 0x34), ("<I", 0x38))]
        pool = ""
        if g.exists():
            p = g.read_bytes()
            inuse, kept = (struct.unpack_from("<I", p, o)[0] for o in (0x170, 0x1AC))
            left, total = (struct.unpack_from("<H", p, o)[0] for o in (0x180, 0x184))
            pool = f"images: in use {inuse:#05x} kept {kept:#05x} free {left}/{total} {'BUSY' if inuse & ~kept else 'idle'}"
        t = times.get(f"HA{n:02d}", ["?"])[0]
        print(f"{n:02d} {t:>6}s  slots {used:2d}/43, longest free run {best:2d} | other pools {banks[0]}/64 {banks[1]}/32 {banks[2]}/32 | {pool}")
    print(f"most slots in use at once: {worst} of 43; ever used: {lor.bit_count()}")


ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument("--log", type=Path, default=ROOT / "build/heap_session.log")
sub = ap.add_subparsers(dest="what", required=True)
r = sub.add_parser("run")
r.add_argument("--host", default="192.168.0.10")
r.add_argument("--port", type=int, default=23)
r.add_argument("--minutes", type=float, default=4)
r.add_argument("--every", type=float, default=1.0)
sub.add_parser("show").add_argument("card")
args = ap.parse_args()
run(args) if args.what == "run" else show(args)

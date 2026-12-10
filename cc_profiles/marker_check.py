#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Empty-space probe readback (notes/34 C1/C2b): one read-only U_SHELL session that dumps the 32 B at
each marker M0..M7 (uncached alias) to the card as U1..U8, or, with --read, checks those files.

  python -I cc_profiles/marker_check.py [--host 192.168.0.10]       # camera session
  python -I cc_profiles/marker_check.py --read D:/                    # card (or a copy of U1..U8)
"""
import argparse
import socket
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ushell  # noqa: E402

BASE = 0x60021020
# payload offsets (notes/34 §1 and §9: M0 moved to 0x66E790 on L6i1)
MARKERS = [0x66E790, 0x3D87E0, 0xA3F7E0, 0x10027E0, 0x1102FE0, 0x1110FE0, 0x1114FE0, 0x111AFE0]
WHERE = ["sec3 tail (control: must load)", "gap 2", "gap 4", "gap 5", "gap 6", "sec7/8 slot", "tail start",
         "tail +24 KiB"]


def expected(i):
    return b"GPM" + bytes([0x30 + i]) + b"0000" + bytes((0xC0 + i + j) & 0xFF for j in range(24))


def session(host):
    t0 = time.monotonic()
    with socket.create_connection((host, 23), timeout=5.0) as s:
        s.setblocking(False)
        banner = ushell.recv_idle(s, first_wait=2.0, idle_wait=0.5, max_wait=4.0)
        if b"USR>" not in banner:
            s.sendall(b"\r\n")
            ushell.recv_idle(s, first_wait=3.0, idle_wait=0.5, max_wait=5.0)
        for i, off in enumerate(MARKERS):
            cmd = f"file memdump U{i + 1} {off + BASE - 0x60000000 + 0xA0000000:x} 32"
            assert len(cmd) <= 30 and not ushell.mmio_address(cmd), cmd
            resp = ushell.send_with_retry(s, cmd, 8.0, 2.0, retries=25)
            print(f"[t={time.monotonic() - t0:5.1f}s] {cmd} -> "
                  f"{'0x0000' if 'status = 0x0000' in resp else 'NO STATUS'}", flush=True)
    return 0


def read(d):
    rc = 0
    for i, off in enumerate(MARKERS):
        f = Path(d) / f"U{i + 1}"
        if not f.exists():
            print(f"M{i}: {f} missing"); rc = 1; continue
        b = f.read_bytes()[:32]
        ok = b == expected(i)
        ff = sum(x == 0xFF for x in b)
        print(f"M{i} @ {off + BASE:#x} ({WHERE[i]}): {'PRESENT' if ok else 'absent'}"
              + ("" if ok else f"  ({ff}/32 bytes 0xFF; first 8: {b[:8].hex(' ')})"))
    return rc


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--host", default="192.168.0.10")
    ap.add_argument("--read", type=Path, help="check U1..U8 in this folder instead of running a session")
    a = ap.parse_args()
    return read(a.read) if a.read else session(a.host)


if __name__ == "__main__":
    sys.exit(main())

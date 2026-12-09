#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""One U_SHELL session for the focus / DoF HUD RAM test (notes/29): check the six blocks are L6h as
flashed (before-images D1..D9), load the HUD (card files H1..H9 = build/hud_dof/sd_stage/Q1..Q9, the
event-filter call site last), then take two timed heap snapshots while the user follows the schedule
printed at the start. RAM only: power-off removes the HUD. Read the result with hud_read.py.

  python -I cc_profiles/hud_session.py [--host 192.168.0.10] [--phase 60]
"""
import argparse
import socket
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ushell  # noqa: E402

BLOCKS = [0x605F9600, 0x6062FC00, 0x6062FE00, 0x6063DC00, 0x6064AC00, 0x6064AE00,
          0x60D94A00, 0x60D94C00, 0x60D94E00, 0x60DABC00, 0x60DABE00, 0x60DAC000, 0x60BB4200]  # site last
HEAP = [(0xA1400000, 524288), (0xA1480000, 524288), (0xA15D0000, 65536)]
PHASES = [("ABC", "half-press once (loads the looks), then live view on the LCD: is the distance bar shown? turn the focus ring"),
          ("EFG", "put your eye to the EVF (is it shown there?), then open MENU and go back to live view")]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--host", default="192.168.0.10")
    ap.add_argument("--phase", type=float, default=60.0, help="seconds per phase")
    a = ap.parse_args()
    t0 = time.monotonic()
    stamp = lambda: f"[t={time.monotonic() - t0:6.1f}s]"
    pre = [f"file memdump D{i + 1} {b:x} 512" for i, b in enumerate(BLOCKS)]
    pre += [f"file memload H{i + 1} {b - 0x60000000 + 0xA0000000:x} 512" for i, b in enumerate(BLOCKS)]
    assert all(len(c) <= 30 for c in pre)
    print("Schedule after 'HUD loaded':")
    for i, (_, what) in enumerate(PHASES):
        print(f"  {i * a.phase:5.0f}-{(i + 1) * a.phase:5.0f} s  {what}")
    with socket.create_connection((a.host, 23), timeout=5.0) as s:
        s.setblocking(False)
        banner = ushell.recv_idle(s, first_wait=2.0, idle_wait=0.5, max_wait=4.0)
        if b"USR>" not in banner:
            s.sendall(b"\r\n")
            ushell.recv_idle(s, first_wait=3.0, idle_wait=0.5, max_wait=5.0)
        for c in pre:
            resp = ushell.send_with_retry(s, c, 8.0, 2.0, retries=25)
            ok = "status = 0x0000" in resp
            print(stamp(), c, "->", "0x0000" if ok else "NO STATUS", flush=True)
            if not ok:          # never load the call site (last block) after a failed step
                print("stopping: the HUD is NOT enabled; power-cycle the camera to clear any partial load")
                return 1
        print(stamp(), "HUD loaded", flush=True)
        t_load = time.monotonic()
        for i, (name, what) in enumerate(PHASES):
            wait = t_load + (i + 1) * a.phase - time.monotonic()
            if wait > 0:
                time.sleep(wait)
            print(stamp(), f"snapshot {name} (end of: {what})", flush=True)
            for letter, (addr, n) in zip(name, HEAP):     # one letter per file: commands stay <= 30 chars
                resp = ushell.send_with_retry(s, f"file memdump {letter} {addr:x} {n}", 8.0, 2.0, retries=25)
                print(stamp(), letter, "0x0000" if "status = 0x0000" in resp else "NO STATUS", flush=True)
            print(stamp(), f"snapshot {name} done", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())

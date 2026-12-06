#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""One U_SHELL session for the GUI event probe (notes/25 I): check the two blocks are L6g as flashed,
load the probe (Q1 code, Q2 the call site last), then take timed snapshots of the heap where P lives
while the user follows the phase schedule printed at the start. Read-only apart from the two memloads
(RAM only; power-off removes the probe). Card files: D1 D2 (before-images), then per snapshot
three heap dumps (A B C, E F G, H I J, K L M) of 0xa1400000..0xa1500000 and 0xa15d0000..0xa15e0000.
Times of every command go to the log, for event rates.

  python -I cc_profiles/evprobe_session.py [--host 192.168.0.10] [--phase 30]
"""
import argparse
import socket
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ushell  # noqa: E402

HEAP = [(0xA1400000, 524288), (0xA1480000, 524288), (0xA15D0000, 65536)]
PHASES = [("ABC", "half-press once (loads the looks), then live view held still, P or A mode"),
          ("EFG", "pan slowly between a bright and a dark area so the shutter speed keeps changing"),
          ("HIJ", "open the Color Creator wheel and turn the dial a few clicks"),
          ("KLM", "back to live view; MF and turn the focus ring near and far")]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--host", default="192.168.0.10")
    ap.add_argument("--phase", type=float, default=30.0, help="seconds per phase")
    a = ap.parse_args()
    t0 = time.monotonic()
    stamp = lambda: f"[t={time.monotonic() - t0:6.1f}s]"
    cmds_pre = ["file memdump D1 6064a200 512", "file memdump D2 60bb4200 512",
                "file memload Q1 a064a200 512", "file memload Q2 a0bb4200 512"]
    print("Schedule after 'probe loaded':")
    for i, (_, what) in enumerate(PHASES):
        print(f"  {i * a.phase:5.0f}-{(i + 1) * a.phase:5.0f} s  {what}")
    with socket.create_connection((a.host, 23), timeout=5.0) as s:
        s.setblocking(False)
        banner = ushell.recv_idle(s, first_wait=2.0, idle_wait=0.5, max_wait=4.0)
        if b"USR>" not in banner:
            s.sendall(b"\r\n")
            ushell.recv_idle(s, first_wait=3.0, idle_wait=0.5, max_wait=5.0)
        for c in cmds_pre:
            print(stamp(), flush=True)
            ushell.send_with_retry(s, c, 4.0, 0.8)
        print(stamp(), "probe loaded", flush=True)
        t_load = time.monotonic()
        for i, (name, what) in enumerate(PHASES):
            wait = t_load + (i + 1) * a.phase - time.monotonic()
            if wait > 0:
                time.sleep(wait)
            print(stamp(), f"snapshot {name} (end of: {what})", flush=True)
            for letter, (addr, n) in zip(name, HEAP):     # one letter per file: commands stay <= 30 chars
                ushell.send_with_retry(s, f"file memdump {letter} {addr:x} {n}", 4.0, 0.8)
            print(stamp(), f"snapshot {name} done", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())

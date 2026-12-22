#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""session.py — RAM test of the feature block on the camera, over its one U_SHELL connection.

Loads build/ext/ram/commands.txt in order and stops at the first slice that does not load (the hooks come after their
code, the loader's trigger last). Then it keeps the connection and waits for build/ext/go (made after the test on the
camera) to save the sector with the loader's state word (0xa1c18af4) to the card as XS1. Never flashes."""
import importlib.util
import socket
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "build/ext"
sp = importlib.util.spec_from_file_location("ushell", ROOT / "cc_profiles/ushell.py")
u = importlib.util.module_from_spec(sp)
sp.loader.exec_module(u)


def cmd(s, c):
    assert len(c) <= 30 and c.startswith(("file memload XC", "file memload XD", "file memdump XS"))
    for _ in range(15):
        if "status = 0x0000" in u.send_cmd(s, c, 8.0, 0.8):
            print("ok  ", c, flush=True)
            return
        time.sleep(2)
    raise SystemExit(f"ABORT: {c}  (power-cycle the camera before another try)")


def main():
    cmds = (OUT / "ram/commands.txt").read_text().split("\n")[:-1]
    assert cmds
    go = OUT / "go"
    go.unlink(missing_ok=True)
    end = time.time() + 60
    while True:
        try:
            s = socket.create_connection(("192.168.0.10", 23), timeout=5)
            break
        except OSError:
            if time.time() > end:
                raise SystemExit("no camera at 192.168.0.10: is the PC on its Wi-Fi?")
            time.sleep(2)
    with s:
        print(u.recv_idle(s, 3, 0.8, 6).decode("latin1", "replace"), flush=True)
        s.sendall(b"\r\n")
        u.recv_idle(s, 3, 0.8, 6)
        for c in cmds:
            cmd(s, c)
        print("LOADED", flush=True)
        while not go.exists():
            time.sleep(1)
        cmd(s, "file memdump XS1 a1c18a00 512")
    print("DONE", flush=True)


if __name__ == "__main__":
    main()

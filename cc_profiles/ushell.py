#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""ushell.py — guarded TCP/telnet client for Olympus E-M5 II U_SHELL (port 23).

E-M5 II 4.1 WIFI WSHELL facts (disasm 0x60ade33c / 0x60ade61b):
  - Line parser requires CRLF (0x0d 0x0a) or CR+NUL (0x0d 0x00) to dispatch.
  - Accept task (0x60ade61b) accepts ONLY ONE TCP connection per power-on!
    Keep one session open (--interactive) or batch commands in one invocation.

Refuses dangerous commands (`flash`, `format`, `rm`, `rmdir`, `umount`, `mem_put*`) and memory reads
of the display controller's registers (0x9c000000.., 0xdc000000..).
"""
import argparse
import re
import select
import socket
import sys
import time

BLOCKED = re.compile(
    r"^\s*(flash|format|formatex|rm|rmdir|umount|mem_put\w*|file\s+(format|formatex|rm|rmdir|umount))\b",
    re.IGNORECASE,
)
# Memory reads by address (system shell mdump*/mem_get*, file memdump): never the display
# controller's registers (0x9c000000.., uncached alias 0xdc000000..); reading MMIO may have effects.
MEM_READ = re.compile(r"^\s*(mdump\w*|mem_get\w*)\s+([0-9a-f]+)|^\s*file\s+memdump\s+\S+\s+([0-9a-f]+)", re.IGNORECASE)


def mmio_address(cmd: str) -> bool:
    m = MEM_READ.match(cmd)
    if not m:
        return False
    a = int(m.group(2) or m.group(3), 16)
    return 0x9C000000 <= a < 0xA0000000 or 0xDC000000 <= a < 0xE0000000


def strip_telnet_iac(data: bytes) -> bytes:
    out = bytearray()
    i, n = 0, len(data)
    while i < n:
        if data[i] == 0xFF and i + 1 < n:
            cmd = data[i + 1]
            if cmd in (0xFB, 0xFC, 0xFD, 0xFE) and i + 2 < n:
                i += 3
                continue
            if cmd == 0xFF:
                out.append(0xFF)
                i += 2
                continue
            i += 2
            continue
        out.append(data[i])
        i += 1
    return bytes(out)


def recv_idle(sock: socket.socket, first_wait: float, idle_wait: float, max_wait: float) -> bytes:
    buf = bytearray()
    t0 = time.monotonic()
    deadline = t0 + first_wait
    while time.monotonic() < t0 + max_wait:
        rem = deadline - time.monotonic()
        if rem <= 0:
            break
        r, _, _ = select.select([sock], [], [], min(rem, 0.2))
        if not r:
            if buf:
                break
            continue
        chunk = sock.recv(4096)
        if not chunk:
            break
        buf += chunk
        deadline = time.monotonic() + idle_wait
    return strip_telnet_iac(bytes(buf))


def send_cmd(sock: socket.socket, cmd: str, wait: float, idle: float) -> str:
    if BLOCKED.search(cmd) or mmio_address(cmd):
        raise SystemExit(f"REFUSED: dangerous command blocked by ushell.py: {cmd!r}")
    if len(cmd) > 30:
        raise SystemExit(f"REFUSED: command >30 chars ({len(cmd)} B) exceeds WIFI WSHELL 32-byte rxd.block_size: {cmd!r}")
    print(f">>> {cmd}", flush=True)
    sock.sendall(cmd.encode("ascii") + b"\r\n")
    resp = recv_idle(sock, first_wait=wait, idle_wait=idle, max_wait=20.0)
    text = resp.decode("latin1", "replace")
    print(text, end="" if text.endswith("\n") else "\n", flush=True)
    return text


def send_with_retry(sock: socket.socket, cmd: str, wait: float, idle: float, retries: int = 5) -> str:
    resp = send_cmd(sock, cmd, wait, idle)
    is_memop = cmd.startswith(("file memload ", "file memdump "))
    if is_memop and "status = 0x0000" not in resp:
        for attempt in range(2, retries + 1):
            print(f"[retrying #{attempt}: {cmd}]", flush=True)
            time.sleep(0.4)
            resp = send_cmd(sock, cmd, wait, idle)
            if "status = 0x0000" in resp:
                break
        if cmd.startswith("file memload ") and "status = 0x0000" not in resp:
            raise SystemExit(f"ABORT: file memload failed after {retries} attempts: {cmd!r}")
    return resp


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--host", default="192.168.0.10", help="camera IP (default 192.168.0.10)")
    ap.add_argument("--port", type=int, default=23)
    ap.add_argument("--timeout", type=float, default=5.0)
    ap.add_argument("--wait", type=float, default=4.0, help="first-byte wait per command (s)")
    ap.add_argument("--idle", type=float, default=0.8, help="idle settle time (s)")
    ap.add_argument("--interactive", action="store_true",
                    help="keep one TCP session open and read commands line-by-line from stdin")
    ap.add_argument("commands", nargs="*")
    a = ap.parse_args()

    for cmd in a.commands:
        if BLOCKED.search(cmd) or mmio_address(cmd):
            sys.exit(f"REFUSED: dangerous command blocked by ushell.py: {cmd!r}")
        # Check the length here, before connecting: the camera accepts one TCP connection per
        # power-on, so a command refused after connecting costs a power cycle.
        if len(cmd) > 30:
            sys.exit(f"REFUSED: command >30 chars ({len(cmd)} B) exceeds WIFI WSHELL 32-byte rxd.block_size: {cmd!r}")

    print(f"Connecting to {a.host}:{a.port} ...", flush=True)
    # The shell starts listening a while after the camera's Wi-Fi comes up. A connect that
    # fails (timeout / refused) does not use the camera's one session, so retry that for a
    # minute. Never probe port 23 with anything else: any accepted connection uses it up.
    deadline = time.time() + 60
    while True:
        try:
            s = socket.create_connection((a.host, a.port), timeout=a.timeout)
            break
        except (TimeoutError, ConnectionRefusedError, OSError) as e:
            if time.time() > deadline:
                raise SystemExit(f"could not connect to {a.host}:{a.port}: {e}")
            print(f"[not listening yet: {e.__class__.__name__}; retrying]", flush=True)
            time.sleep(3)
    with s:
        s.setblocking(False)
        banner = recv_idle(s, first_wait=2.0, idle_wait=0.5, max_wait=4.0)
        if banner:
            print("<<< [banner]", flush=True)
            print(banner.decode("latin1", "replace"),
                  end="" if banner.endswith(b"\n") else "\n", flush=True)
        if b"USR>" not in banner:
            # Wake U_SHELL and wait for the first USR> prompt before real commands
            s.sendall(b"\r\n")
            wake = recv_idle(s, first_wait=3.0, idle_wait=0.5, max_wait=5.0)
            if wake:
                print("<<< [wake]", wake.decode("latin1", "replace").strip(), flush=True)

        for cmd in a.commands:
            send_with_retry(s, cmd, a.wait, a.idle)

        if a.interactive:
            print("[interactive ready — send commands on stdin, 'quit' to close]", flush=True)
            for raw in sys.stdin:
                cmd = raw.strip()
                if not cmd:
                    continue
                if cmd.lower() in ("quit", "exit"):
                    break
                try:
                    send_with_retry(s, cmd, a.wait, a.idle)
                except SystemExit as e:
                    # One TCP connection per power-on: a refused or failed
                    # command must not close the only session.
                    print(f"[skipped] {e}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())

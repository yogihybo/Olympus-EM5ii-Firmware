#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""bootloader_dump.py — one-shot E-M5 II bootloader dump (SINGLE TCP session).

The camera's U_SHELL accept task (disasm 0x60ade61b) handles only ONE TCP
connection per power-on, and does NOT release the slot when the client
closes. Everything must happen in one session:

  1. `flash addr`             — prove the route (partition constants)
  2. `flash p dump 40000000`  — gate: page 0 must be structured data
                                (abort if all-FF / all-00 / near-uniform)
  3. pages 1..191             — only if the gate passes
  4. parse log -> firmware/em5ii_bootloader.bin (+ .spare)

Reuses cc_profiles/ushell.py send_cmd, so the notes/37 §7 allowlist is
enforced per command: only `flash addr` and `flash p dump <aligned
boot-area hex>` can ever leave this process.

Usage:
    python tools/bootloader_dump.py [--host 192.168.0.10] [--wait 6] [--idle 1.5]

Runtime: ~192 pages x ~2-4 s ≈ 7-13 min. Do NOT open a second session.
"""
import argparse
import os
import re
import socket
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, os.path.join(ROOT, "cc_profiles"))
import ushell  # noqa: E402

HEXLINE = re.compile(r"^([0-9a-fA-F]{8})\s*:\s*((?:[0-9a-fA-F]{4}\s*)+)$")


def page_words(text):
    """Extract all 16-bit words from hex dump lines in a page response."""
    words = []
    for line in text.splitlines():
        m = HEXLINE.match(line.strip())
        if m:
            words += [int(w, 16) for w in m.group(2).split()]
    return words


def page0_ok(words):
    """Gate: page 0 must look like structured code/data, not erased/dead flash."""
    if len(words) < 1024:
        return False, f"only {len(words)} words parsed (expected >=1024 for main area)"
    main = words[:1024]  # 128 lines x 8 words = 2048 bytes
    if all(w == 0xFFFF for w in main):
        return False, "all FFFF (erased or controller not responding)"
    if all(w == 0x0000 for w in main):
        return False, "all 0000 (dead read)"
    uniq = len(set(main))
    if uniq < 16:
        return False, f"suspiciously uniform ({uniq} unique words in 1024)"
    return True, f"{uniq} unique words in first 1024 — structured data, proceeding"


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--host", default="192.168.0.10")
    ap.add_argument("--port", type=int, default=23)
    ap.add_argument("--wait", type=float, default=6.0, help="first-byte wait per cmd (s)")
    ap.add_argument("--idle", type=float, default=1.5, help="idle settle per cmd (s)")
    ap.add_argument("--log", default=os.path.join("scratch", "bootloader_dump.log"))
    args = ap.parse_args()

    os.makedirs(os.path.dirname(args.log), exist_ok=True)
    logf = open(args.log, "w", encoding="utf-8")

    def log(s):
        print(s, flush=True)
        logf.write(s + "\n")
        logf.flush()

    log(f"=== one-shot bootloader dump -> {args.host}:{args.port} (ONE session) ===")
    sock = socket.create_connection((args.host, args.port), timeout=10)
    sock.setblocking(False)
    try:
        banner = ushell.recv_idle(sock, 2.0, 0.5, 4.0)
        if b"USR>" not in banner:
            sock.sendall(b"\r\n")
            wake = ushell.recv_idle(sock, 3.0, 0.5, 5.0)
            log(f"[wake] {wake.decode('latin1', 'replace').strip()!r}")
            if b"USR>" not in wake:
                log("ABORT: no USR> prompt — camera not freshly booted, or wrong IP")
                return 1

        # 1. route proof
        resp = ushell.send_cmd(sock, "flash addr", args.wait, args.idle)
        log(resp)
        if "adj_addr" not in resp:
            log("ABORT: flash addr output unexpected")
            return 1

        # 2. page-0 gate
        resp = ushell.send_cmd(sock, "flash p dump 40000000", args.wait, args.idle)
        log(resp)
        ok, why = page0_ok(page_words(resp))
        log(f"[gate] page 0: {why}")
        if not ok:
            log("ABORT: page 0 failed sanity gate — NOT continuing (read-only, safe)")
            return 1

        # 3. remaining pages
        t0 = time.time()
        short = []
        for i in range(1, 192):
            addr = 0x40000000 + i * 0x800
            resp = ushell.send_cmd(sock, f"flash p dump {addr:08X}", args.wait, args.idle)
            log(resp)
            n = len(page_words(resp))
            if n < 1024:
                short.append((i, addr, n))
                log(f"WARNING: page {i} (0x{addr:08X}) parsed only {n} words")
            if i % 16 == 0:
                log(f"[progress] {i + 1}/192 pages, {time.time() - t0:.0f}s elapsed")

        log(f"=== dump complete in {time.time() - t0:.0f}s; short pages: {short or 'none'} ===")
    finally:
        sock.close()
        logf.close()

    # 4. parse
    os.makedirs(os.path.join(ROOT, "firmware"), exist_ok=True)
    out_bin = os.path.join("firmware", "em5ii_bootloader.bin")
    out_spare = os.path.join("firmware", "em5ii_bootloader.spare")
    rc = subprocess.call([sys.executable, os.path.join(HERE, "parse_flash_dump.py"),
                          args.log, "-o", out_bin, "--spare", out_spare])
    print(f"parse exit: {rc}")
    return rc


if __name__ == "__main__":
    sys.exit(main())

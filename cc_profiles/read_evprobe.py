#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Read the GUI event probe's log (probe_guievt.s, notes/25 I) out of the heap snapshots taken by
evprobe_session.py: finds the 'EVP1' block in each snapshot (files A B C, E F G, H I J, K L M), prints the events seen, the
last 64 codes and the table of codes with counts, and what each phase added.

  python -I cc_profiles/read_evprobe.py <dir with the files A B C E F G H I J K L M>
"""
import struct
import sys
from pathlib import Path

HEAP = [(0xA1400000, 524288), (0xA1480000, 524288), (0xA15D0000, 65536)]
MAGIC = b"EVP1"


def find(d, name):
    for letter, (addr, n) in zip(name, HEAP):
        f = d / letter
        if not f.exists():
            continue
        b = f.read_bytes()
        i = b.find(MAGIC)
        while i >= 0:
            if i % 4 == 0 and i + 656 <= len(b):
                return addr + i, b[i:i + 656]
            i = b.find(MAGIC, i + 1)
    return None, None


def main():
    d = Path(sys.argv[1])
    prev = {}
    for name in ("ABC", "EFG", "HIJ", "KLM"):
        addr, blk = find(d, name)
        if blk is None:
            print(f"{name}: no EVP1 block found")
            continue
        seen, idx, full = struct.unpack_from("<III", blk, 4)
        ring = struct.unpack_from("<64I", blk, 16)
        ring = ring[idx:] + ring[:idx]
        tab = {c: n for c, n in (struct.unpack_from("<II", blk, 272 + 8 * i) for i in range(48)) if c}
        print(f"== {name}: P+7360 at 0x{addr:08x} (P = 0x{addr - 7360:08x}); events {seen}, past a full table {full}")
        print("   last 64:", " ".join(f"{c:x}" for c in ring))
        rows = sorted(tab.items(), key=lambda t: -t[1])
        print("   counts :", ", ".join(f"{c:#x}:{n}" + (f" (+{n - prev.get(c, 0)})" if prev else "") for c, n in rows))
        prev = tab
    return 0


if __name__ == "__main__":
    sys.exit(main())

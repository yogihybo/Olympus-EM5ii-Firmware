#!/usr/bin/env python3
"""Pure-Python MN103/AM33 call-graph helper (no objdump).

MN103 `call` = opcode 0xcd + 2-byte signed disp, or 0xdd + 4-byte signed disp,
PC-relative from the opcode byte (same as oly_fw_analysis penf_disasm.refs).
A 0xcd/0xdd byte can also occur inside other instructions/data, so a target is a
*candidate* until confirmed; filtering targets to the loaded code range removes
most noise and is enough to locate function entries (= addresses that are call
targets) and callers.

Usage examples (paths passed as args; read as data, never imported):
  python -I mn103_calls.py <block> entry   0x606fc098 [0x606fc17c ...]
  python -I mn103_calls.py <block> callers 0x606fcXXX
  python -I mn103_calls.py <block> twin    <penf_block> <penf_entry> <penf_len>
"""
import bisect
import collections
import struct
import sys

BASE = 0x60021020
# Loaded code sections (section_tails.py), used to filter call targets.
CODE_RANGES = [
    (0x60130000, 0x601d7000), (0x60218000, 0x603f8800), (0x60411000, 0x6068f800),
    (0x606c6000, 0x60a5f800), (0x60aaa000, 0x60fe2800), (0x61042000, 0x61124000),
]


def in_code(a):
    for lo, hi in CODE_RANGES:
        if lo <= a < hi:
            return True
    return False


def scan_calls(data):
    """Return (sites_by_target, all_targets_sorted, target_count)."""
    sites = collections.defaultdict(list)
    count = collections.Counter()
    n = len(data)
    i = 0
    while i < n:
        b = data[i]
        if b == 0xCD and i + 3 <= n:
            disp = int.from_bytes(data[i + 1:i + 3], "little", signed=True)
            tgt = BASE + i + disp
            if in_code(tgt):
                sites[tgt].append(BASE + i)
                count[tgt] += 1
        elif b == 0xDD and i + 5 <= n:
            disp = int.from_bytes(data[i + 1:i + 5], "little", signed=True)
            tgt = BASE + i + disp
            if in_code(tgt):
                sites[tgt].append(BASE + i)
                count[tgt] += 1
        i += 1
    return sites, sorted(sites.keys()), count


def entry_of(sorted_targets, addr):
    """Nearest call-target <= addr = the function entry that contains addr."""
    j = bisect.bisect_right(sorted_targets, addr) - 1
    return sorted_targets[j] if j >= 0 else None


def window_score(src, src_entry, length, dst):
    """How well a src function twins into dst (10-byte unique-window agreement)."""
    WINDOW = 10
    seg = src[src_entry - BASE:src_entry - BASE + length]
    disp = collections.Counter()
    total = max(0, len(seg) - WINDOW)
    for k in range(total):
        chunk = seg[k:k + WINDOW]
        j = dst.find(chunk)
        if j >= 0 and dst.find(chunk, j + 1) < 0:
            disp[j - k] += 1
    best = disp.most_common(1)
    where, agree = (BASE + best[0][0], best[0][1]) if best else (None, 0)
    return sum(disp.values()), total, where, agree


def main():
    block = open(sys.argv[1], "rb").read()
    cmd = sys.argv[2]
    sites, targets, count = scan_calls(block)
    print(f"[{len(targets)} distinct call targets in code range]")

    if cmd == "entry":
        for a in (int(x, 0) for x in sys.argv[3:]):
            e = entry_of(targets, a)
            ncall = count.get(e, 0)
            print(f"\n{a:#x}: function entry ~ {e:#x}  (called {ncall}x)")
            # span to next entry = rough function length
            j = bisect.bisect_right(targets, e)
            nxt = targets[j] if j < len(targets) else None
            if nxt:
                print(f"    next entry {nxt:#x}  (span {nxt - e} bytes)")
            print(f"    callers: {' '.join(f'{s:#x}' for s in sites.get(e, [])[:12])}")

    elif cmd == "callers":
        e = int(sys.argv[3], 0)
        cs = sites.get(e, [])
        print(f"{e:#x} called from {len(cs)} site(s): {' '.join(f'{s:#x}' for s in cs[:30])}")

    elif cmd == "twin":
        penf = open(sys.argv[3], "rb").read()
        penf_entry = int(sys.argv[4], 0)
        length = int(sys.argv[5], 0)
        hits, total, where, agree = window_score(penf, penf_entry, length, block)
        print(f"PEN-F {penf_entry:#x} (+{length}) -> E-M5 II twin "
              f"{where:#x if where else 0} : {hits}/{total} windows, {agree} agree"
              if where else f"PEN-F {penf_entry:#x}: no unique twin ({hits}/{total})")


if __name__ == "__main__":
    main()

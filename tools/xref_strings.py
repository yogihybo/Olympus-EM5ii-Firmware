#!/usr/bin/env python3
"""Cross-reference strings to their code references in a decoded Olympus main block.

For each string in strings.jsonl whose text matches a target regex, find every
little-endian u32 in the main block equal to that string's in-memory address.
Those u32s are pointer loads (`mov imm32,dN`) inside the function that uses the
string -- i.e. real code call sites, resolved on the E-M5 II image alone
(no PEN-F twin needed).

Usage:
  python -I xref_strings.py <decoded_main.bin> <strings.jsonl> <regex> [--base 0x60021020]

Paths to the decoded block and the strings file are passed as arguments; this
script reads them as data and never imports from their directory.
"""
import argparse
import json
import re
import struct


def load_strings(path, base):
    rows = []
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            try:
                obj = json.loads(line)
            except json.JSONDecodeError:
                continue
            if obj.get("block") != 0:
                continue
            aa = obj.get("analysis_address")
            if aa is None:
                off = int(obj["decoded_offset"], 16)
                aa = base + off
            else:
                aa = int(aa, 16)
            rows.append((aa, obj.get("text", "")))
    return rows


def build_u32_index(data):
    """Map every u32 value -> list of file offsets where it appears (4-byte step)."""
    index = {}
    # Step by 1 to catch unaligned pointer loads too; MN103 imm32 can be unaligned.
    n = len(data) - 3
    unpack = struct.Struct("<I").unpack_from
    for off in range(0, n):
        (val,) = unpack(data, off)
        # Only index values that look like main-block code/data addresses.
        if 0x60000000 <= val < 0x62000000:
            index.setdefault(val, []).append(off)
    return index


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("block")
    ap.add_argument("strings")
    ap.add_argument("regex")
    ap.add_argument("--base", default="0x60021020")
    args = ap.parse_args()

    base = int(args.base, 16)
    data = open(args.block, "rb").read()
    rx = re.compile(args.regex, re.I)

    targets = [(a, t) for (a, t) in load_strings(args.strings, base) if rx.search(t)]
    print(f"{len(targets)} matching strings; indexing pointers (base {base:#x}) ...")
    index = build_u32_index(data)

    for addr, text in sorted(targets):
        sites = index.get(addr, [])
        site_addrs = [base + o for o in sites]
        shown = " ".join(f"{a:#x}" for a in site_addrs[:8])
        more = "" if len(site_addrs) <= 8 else f" (+{len(site_addrs)-8} more)"
        tag = "  <-- referenced" if site_addrs else "  (no direct u32 ref)"
        print(f"\n{addr:#x}  {text!r}{tag}")
        if site_addrs:
            print(f"    ref sites: {shown}{more}")


if __name__ == "__main__":
    main()

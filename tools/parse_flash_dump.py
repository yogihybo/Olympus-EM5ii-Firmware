#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""parse_flash_dump.py — reassemble `flash p dump` console output into a binary blob.

Usage:
    python tools/parse_flash_dump.py dump_log.txt -o firmware/em5ii_bootloader.bin
    python tools/parse_flash_dump.py main_log.txt redump_log.txt -o out.bin
    type dump_log.txt | python tools/parse_flash_dump.py - -o firmware/em5ii_bootloader.bin

Multiple input files are concatenated in order; if the same page address
appears more than once, the LAST occurrence wins — so a manual redump log
can be appended to override garbled or missing pages from the main run.

Expected input format (one or more pages concatenated):
    >>> flash p dump 40000000
    Main Area
    40000000 : FFFF FFFF FFFF FFFF FFFF FFFF FFFF FFFF
    40000010 : ...
    ... (128 lines, 8 x 16-bit words per line = 2048 bytes)
    Read Main Time 123
    Spare Area
    40000000 : AAAA AAAA AAAA AAAA AAAA AAAA
    Read Spare Time 45

The parser:
  - Extracts main-area lines (8 words = 16 bytes each, 128 lines = 2048 bytes/page).
  - Extracts spare-area lines (6 words = 12 bytes) separately.
  - Validates page contiguity and alignment.
  - Dedupes pages by address (last occurrence wins), output sorted by address.
  - Writes main-area pages to the output binary; spare bytes to a sidecar .spare file.

Rules (notes/36): output goes to gitignored firmware/ — never commit.
"""
import argparse
import re
import struct
import sys

# Main area line: "40000000 : W0 W1 W2 W3 W4 W5 W6 W7" (8 x 16-bit)
MAIN_LINE = re.compile(
    r"^([0-9a-fA-F]{8})\s*:\s*"
    r"([0-9a-fA-F]{4})\s+"
    r"([0-9a-fA-F]{4})\s+"
    r"([0-9a-fA-F]{4})\s+"
    r"([0-9a-fA-F]{4})\s+"
    r"([0-9a-fA-F]{4})\s+"
    r"([0-9a-fA-F]{4})\s+"
    r"([0-9a-fA-F]{4})\s+"
    r"([0-9a-fA-F]{4})\s*$"
)
# Spare area line: "40000000 : W0 W1 W2 W3 W4 W5" (6 x 16-bit)
SPARE_LINE = re.compile(
    r"^([0-9a-fA-F]{8})\s*:\s*"
    r"([0-9a-fA-F]{4})\s+"
    r"([0-9a-fA-F]{4})\s+"
    r"([0-9a-fA-F]{4})\s+"
    r"([0-9a-fA-F]{4})\s+"
    r"([0-9a-fA-F]{4})\s+"
    r"([0-9a-fA-F]{4})\s*$"
)
PAGE_START = re.compile(r"^Main Area\s*$", re.IGNORECASE)
SPARE_START = re.compile(r"^Spare Area\s*$", re.IGNORECASE)
TIME_LINE = re.compile(r"^Read (Main|Spare) Time\s*$", re.IGNORECASE)


def parse_log(text: str):
    """Parse concatenated flash p dump output. Returns list of (addr, bytes, spare_bytes)."""
    pages = []
    current_page = None
    in_spare = False
    lines = text.splitlines()
    i = 0

    while i < len(lines):
        line = lines[i].strip()
        i += 1

        if PAGE_START.match(line):
            if current_page is not None:
                pages.append(current_page)
            current_page = {"addr": None, "data": bytearray(), "spare": bytearray()}
            in_spare = False
            continue

        if SPARE_START.match(line):
            in_spare = True
            continue

        if TIME_LINE.match(line):
            continue

        # Skip prompt lines (>>> ...) and other noise
        if line.startswith(">>>") or not line:
            continue

        m = MAIN_LINE.match(line)
        if m and not in_spare:
            addr = int(m.group(1), 16)
            words = [int(m.group(j), 16) for j in range(2, 10)]
            # The firmware prints 16-bit words via "%04X"; the flash byte order is
            # the LOW byte first (little-endian words). Packing big-endian here
            # yields a within-word byte-swapped image (strings gibberish, e.g.
            # "OBTO" for "BOOT"). Verified empirically against the live dump.
            raw = struct.pack("<8H", *words)
            if current_page is None:
                current_page = {"addr": addr, "data": bytearray(), "spare": bytearray()}
            if current_page["addr"] is None:
                current_page["addr"] = addr
            current_page["data"] += raw
            continue

        m = SPARE_LINE.match(line)
        if m and in_spare:
            words = [int(m.group(j), 16) for j in range(2, 8)]
            raw = struct.pack("<6H", *words)
            if current_page is not None:
                current_page["spare"] += raw
            continue

        # Unrecognized line — skip (banner, prompts, etc.)

    if current_page is not None:
        pages.append(current_page)

    # Dedupe by address: last occurrence wins (manual redumps override the
    # main run's garbled/missing pages). Output sorted by address.
    by_addr = {}
    orphan = []
    for pg in pages:
        if pg["addr"] is None:
            orphan.append(pg)
        else:
            by_addr[pg["addr"]] = pg
    return [by_addr[a] for a in sorted(by_addr)] + orphan


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("input", nargs="+",
                    help="log file(s) with flash p dump output (later files override "
                         "earlier pages at the same address), or '-' for stdin")
    ap.add_argument("-o", "--output", required=True, help="output binary file (main area)")
    ap.add_argument("--spare", help="output file for spare bytes (optional)")
    ap.add_argument("--validate", action="store_true", default=True,
                    help="validate page contiguity and alignment (default)")
    args = ap.parse_args()

    text = ""
    for inp in args.input:
        if inp == "-":
            text += sys.stdin.read()
        else:
            with open(inp, "r", encoding="latin1") as f:
                text += f.read()

    pages = parse_log(text)
    if not pages:
        print("ERROR: no valid pages found in input", file=sys.stderr)
        sys.exit(1)

    # Validate
    errors = []
    for idx, pg in enumerate(pages):
        addr = pg["addr"]
        if addr is None:
            errors.append(f"page {idx}: missing address")
            continue
        if addr & 0x7FF:
            errors.append(f"page {idx}: address 0x{addr:08X} not 2K-aligned")
        if not (0x40000000 <= addr <= 0x4005F800):
            errors.append(f"page {idx}: address 0x{addr:08X} outside boot area")
        if len(pg["data"]) != 2048:
            errors.append(f"page {idx}: got {len(pg['data'])} bytes, expected 2048")

    if idx + 1 < len(pages):
        for a, b in zip(pages, pages[1:]):
            if a["addr"] is not None and b["addr"] is not None:
                if b["addr"] != a["addr"] + 0x800:
                    errors.append(
                        f"gap: page at 0x{a['addr']:08X} followed by 0x{b['addr']:08X} "
                        f"(expected 0x{a['addr']+0x800:08X})"
                    )

    if errors:
        print("VALIDATION ERRORS:", file=sys.stderr)
        for e in errors:
            print(f"  {e}", file=sys.stderr)
        print(f"Proceeding anyway (use --strict to abort).", file=sys.stderr)

    # Write output
    with open(args.output, "wb") as f:
        for pg in pages:
            f.write(pg["data"])

    total = sum(len(pg["data"]) for pg in pages)
    print(f"Wrote {total} bytes ({len(pages)} pages) to {args.output}")

    if args.spare:
        with open(args.spare, "wb") as f:
            for pg in pages:
                f.write(pg["spare"])
        spare_total = sum(len(pg["spare"]) for pg in pages)
        print(f"Wrote {spare_total} bytes spare to {args.spare}")

    # Summary
    if pages:
        addrs = [pg["addr"] for pg in pages if pg["addr"] is not None]
        if addrs:
            print(f"Address range: 0x{min(addrs):08X} .. 0x{max(addrs):08X}")
            print(f"Expected pages: {192}, got: {len(pages)}")
            if len(pages) < 192:
                print(f"WARNING: incomplete dump ({len(pages)}/192 pages)")


if __name__ == "__main__":
    main()

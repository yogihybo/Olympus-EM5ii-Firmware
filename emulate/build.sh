#!/usr/bin/env bash
# Regenerate the ground-truth disassembly the emulator reads, then run it.
# Inputs come from stub/build.sh and plugin/build.sh (run those first).
set -euo pipefail
cd "$(dirname "$0")/.."

OBJDUMP=/c/msys64/opt/mn10300/bin/mn10300-elf-objdump.exe
BASE=0x60021020
PATCHED=stub/build/00_0100_40300020.decoded.patched.bin
# blob lives at VMA 0x603f8128..0x603f82d8; with --adjust-vma=$BASE these are
# VMAs, not file offsets.
START=0x603f8128
STOP=0x603f82d8

mkdir -p emulate/build
"$OBJDUMP" -D -b binary -m am33-2 --adjust-vma=$BASE \
  --start-address=$START --stop-address=$STOP "$PATCHED" > emulate/build/stub.dis
"$OBJDUMP" -d -m am33-2 plugin/build/plugin.elf          > emulate/build/plugin.dis

python -I emulate/hls_boot_test.py

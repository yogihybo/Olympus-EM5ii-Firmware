#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""pack_flash_ext.parse_relocs against small assembled cases: what it relocates and what it must refuse."""
import subprocess, sys, tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import pack_flash_ext as p

MN = r"C:\msys64\opt\mn10300\bin\mn10300-elf-"
CASES = [  # name, source, expected [(offset, kind)] or None = refused
    ("address inside the blob", "mov lab,a0\nlab: .long lab", [(2, 0), (6, 0)]),
    ("stock address in a register stays", "mov STOCK,a1\n.long STOCK+4", []),
    ("call and jmp to stock", "call STOCK,[],4\njmp STOCK", [(1, 1), (8, 1)]),
    ("call inside the blob", "call lab,[],4\nlab: nop", []),
    ("small constant from --defsym", "mov SMALL,d0\nmovhu (SMALL,a0),d1", []),
    ("blob address in 16 bits", ".short lab\nlab: nop", None),
    ("undefined symbol", "mov NOWHERE,a0", None),
]
ok = True
with tempfile.TemporaryDirectory() as d:
    d = Path(d)
    for name, src, want in CASES:
        (d / "t.s").write_text(".am33_2\n.text\n" + src + "\n")
        subprocess.run([MN + "as.exe", d / "t.s", "-o", d / "t.o"], check=True)
        subprocess.run([MN + "ld.exe", "--emit-relocs", "--noinhibit-exec", "-Ttext=0", "-e", "0", "--defsym", "STOCK=0x60076bc6",
                        "--defsym", "SMALL=0x1234", d / "t.o", "-o", d / "t.elf"], check=True, capture_output=True)
        try:
            got = p.parse_relocs(d / "t.elf")
        except SystemExit:
            got = None
        good = got == want
        ok &= good
        print(f"  [{'PASS' if good else 'FAIL'}] packer: {name}" + ("" if good else f": got {got}, want {want}"))
sys.exit(0 if ok else 1)

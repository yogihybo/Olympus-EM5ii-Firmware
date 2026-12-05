#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""make_pb_probe.py: build the RAM-only playback-label probe (notes/26). Never flashable.

Splices cc_profiles/probe_pbcaller.s in place of cc_stub.s's .pbn section, assembles and
links it with the normal linker script, and checks that every other section is
byte-identical to the normal build. Then writes a probe image:

    L6f image + probe .pbn + the L6g GetString site jump (the table word stays 1270)

so a delta from L6f has exactly two blocks: the probe code, then the site (load last).
Output: cc_profiles/build/probe_pb/block0.decoded.bin (gitignored).
"""
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CC = ROOT / "cc_profiles"
B = CC / "build"
OUT = B / "probe_pb"
MN = Path("C:/msys64/opt/mn10300/bin")
BASE = 0x60021020
PBN_BASE = 0x605F6440
FV_BASE = 0x605F6660
SITE, SITE_LEN = 0x60BC57E0, 6
TABLE_WORD = 0x60F7A57C


def tool(name, *args):
    subprocess.run([str(MN / f"mn10300-elf-{name}.exe"), *map(str, args)], check=True)


def sections(elf: Path) -> dict:
    """name -> (vma, bytes) for every allocated section."""
    out = subprocess.run([str(MN / "mn10300-elf-objdump.exe"), "-h", str(elf)],
                         check=True, capture_output=True, text=True).stdout
    res = {}
    for line in out.splitlines():
        p = line.split()
        if len(p) >= 7 and p[0].isdigit():
            name, size, vma = p[1], int(p[2], 16), int(p[3], 16)
            if size == 0:
                continue
            tmp = OUT / f"sec{name.replace('.', '_')}.bin"
            tool("objcopy", "-O", "binary", "-j", name, elf, tmp)
            res[name] = (vma, tmp.read_bytes())
            tmp.unlink()
    return res


def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    stub = (CC / "cc_stub.s").read_text(encoding="utf-8")
    cut = stub.index('\t.section .pbn,"ax"')
    probe = (CC / "probe_pbcaller.s").read_text(encoding="utf-8")
    src = OUT / "probe_arch.s"
    src.write_text("\t.am33_2\n" + stub[:cut] + probe, encoding="utf-8")
    tool("as", src, "-o", OUT / "probe.o")
    tool("ld", "-T", CC / "em5ii_cc.ld", OUT / "probe.o", "-o", OUT / "probe.elf")

    ref, new = sections(B / "cc_stub.elf"), sections(OUT / "probe.elf")
    assert set(ref) == set(new), (set(ref) ^ set(new))
    for name in ref:
        if name != ".pbn":
            assert ref[name] == new[name], f"section {name} differs from the normal build"
    vma, code = new[".pbn"]
    assert vma == PBN_BASE and PBN_BASE + len(code) <= FV_BASE, (hex(vma), len(code))
    print(f"probe .pbn: {len(code)} B at {vma:#x}..{vma + len(code):#x} (limit {FV_BASE:#x}); "
          f"all other sections identical to cc_stub.elf")

    l6f = bytearray((B / "ladder/L6f/block0.decoded.bin").read_bytes())
    l6g = (B / "ladder/L6g/block0.decoded.bin").read_bytes()
    img = bytearray(l6f)
    o = PBN_BASE - BASE
    img[o:o + len(code)] = code
    s = SITE - BASE
    img[s:s + SITE_LEN] = l6g[s:s + SITE_LEN]
    assert l6g[s] == 0xDC and l6f[s:s + SITE_LEN] != l6g[s:s + SITE_LEN]   # jmp d32 to pb_name_hook
    t = TABLE_WORD - BASE
    assert img[t:t + 4] == (1270).to_bytes(4, "little")
    diff = [i for i in range(len(img)) if img[i] != l6f[i]]
    blocks = sorted({(BASE + i) & ~0x1FF for i in diff})
    assert blocks == [0x605F6400, 0x60BC5600], [hex(b) for b in blocks]
    (OUT / "block0.decoded.bin").write_bytes(img)
    print(f"probe image: {len(diff)} B differ from L6f, in blocks {[hex(b) for b in blocks]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Assemble & splice hud_dof.s onto L6h block0.decoded.bin (sec4 caves only)."""
import hashlib
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent
BUILD = HERE / "build" / "hud_dof"
MN = Path(r"C:\msys64\opt\mn10300\bin")

BASE = 0x60021020
L6H = HERE / "build/ladder/L6h/block0.decoded.bin"
STOCK = REPO / "em5ii_4.1/00_0100_40300020.decoded.bin"

# sec4 cave 1: "aud device driver debugging tools" (989 B)
CAVE1_STR, CAVE1_LEN = 0x60D94AE8, 989
CAVE1_KEEP = b"aud\n\0"
CAVE1_TEXT = 0x60D94AF0  # 16-aligned

# sec4 cave 2: "movp trace [block] [level]-..." (916 B)
CAVE2_STR, CAVE2_LEN = 0x60DABD72, 916
CAVE2_KEEP = b"movp\n\0"
CAVE2_RO = 0x60DABD78    # 8-aligned

# sec2 cave 3: "mvr ctrl debug commands" (307 B), the number formatter (.text2)
CAVE3_STR, CAVE3_LEN = 0x6064AC1A, 307
CAVE3_KEEP = b"mvr\n\0"
CAVE3_TEXT = 0x6064AC20

# sec2 cave 4: "mvr out debug commands" (160 B), widget table and label texts (.rodata2)
CAVE4_STR, CAVE4_LEN = 0x6064AF00, 160
CAVE4_KEEP = b"mvr\n\0"
CAVE4_RO = 0x6064AF08

# sec2 cave 5: "mdet debugging tools" (132 B), label texts and the decimal point (.rodata3)
CAVE5_STR, CAVE5_LEN = 0x6062FDED, 132
CAVE5_KEEP = b"mdet\n\0"
CAVE5_RO = 0x6062FDF4

# sec2 cave 6: "---rec write commands---" (121 B): log table, small shared records, div64_32 (.rodata4)
CAVE6_STR, CAVE6_LEN = 0x6063DC17, 121
CAVE6_KEEP = b"---rec\n\0"
CAVE6_RO = 0x6063DC20

# sec2 cave 7: "sync upd osdm ..." (117 B): the second decimal point's widget descriptor (.rodata5)
CAVE7_STR, CAVE7_LEN = 0x605F96A5, 117
CAVE7_KEEP = b"sync\n\0"
CAVE7_RO = 0x605F96AC

SITE = 0x60BB43DC
SITE_STOCK = bytes.fromhex("ddf57d1300b0a8")      # call 0x60cec1d1,[d2,a2,a3],168


def build():
    BUILD.mkdir(parents=True, exist_ok=True)
    arch_s = BUILD / "hud_dof_arch.s"
    arch_s.write_text("\t.am33_2\n" + (HERE / "hud_dof.s").read_text())
    obj = BUILD / "hud_dof.o"
    elf = BUILD / "hud_dof.elf"
    text_bin = BUILD / "hud_text.bin"
    ro_bin = BUILD / "hud_ro.bin"
    t2_bin = BUILD / "hud_text2.bin"
    r2_bin = BUILD / "hud_ro2.bin"
    r3_bin = BUILD / "hud_ro3.bin"
    r4_bin = BUILD / "hud_ro4.bin"
    r5_bin = BUILD / "hud_ro5.bin"

    subprocess.run([str(MN / "mn10300-elf-as.exe"), "-I", str(HERE), str(arch_s), "-o", str(obj)], check=True)
    subprocess.run([
        str(MN / "mn10300-elf-ld.exe"),
        "-Ttext", f"{CAVE1_TEXT:#x}",
        "--section-start", f".rodata={CAVE2_RO:#x}",
        "--section-start", f".text2={CAVE3_TEXT:#x}",
        "--section-start", f".rodata2={CAVE4_RO:#x}",
        "--section-start", f".rodata3={CAVE5_RO:#x}",
        "--section-start", f".rodata4={CAVE6_RO:#x}",
        "--section-start", f".rodata5={CAVE7_RO:#x}",
        "-e", "hud_hook",
        "--defsym", "BSS_PACK_PTR=0xa1c18afc",
        "--defsym", "EVENT_FILTER=0x60cec1d1",
        "--defsym", "EVF_RESUME=0x60bb43e3",
        "--defsym", "GetGScreen=0x60bdc5f1",
        "--defsym", "GPanel_GetChild=0x60bb9838",
        "--defsym", "CreateInstance=0x60bdc608",
        "--defsym", "GPanel_AddChild=0x60bb9761",
        "--defsym", "GControl_OnCreate=0x60bbb0c3",
        "--defsym", "GetEffFocalHalfMm=0x60175c01",
        "--defsym", "LensInfoGet=0x6014ff1b",       # lens_info_get(d0 = 0): 0 unless connected
        "--defsym", "PROP_GET=0x60076bc6",
        "--defsym", "AvToF256=0x605d5d9d",
        "--defsym", "TEXT_SETTER=0x60bf4071",
        "--defsym", "SetVisible=0x60cd8f7c",
        "--defsym", "SetText8013=0x60bef5d0",
        "--defsym", "SetHandle=0x60bf0827",
        "--defsym", "SetIndex=0x60bf05cb",
        "--defsym", "SCHEAP_PHYALLOC=0x60023452",
        "--defsym", "SCHEAP_PHYFREE=0x60023491",
        "--defsym", "FILEIF_FOPEN=0x6058c531",
        "--defsym", "FILEIF_FREAD=0x6058c6c3",
        "--defsym", "FILEIF_FSIZE=0x6058ce3b",
        "--defsym", "FILEIF_FCLOSE=0x6058c53a",
        str(obj), "-o", str(elf)
    ], check=True)
    subprocess.run([str(MN / "mn10300-elf-objcopy.exe"), "-O", "binary", "-j", ".text", str(elf), str(text_bin)], check=True)
    subprocess.run([str(MN / "mn10300-elf-objcopy.exe"), "-O", "binary", "-j", ".rodata", str(elf), str(ro_bin)], check=True)
    subprocess.run([str(MN / "mn10300-elf-objcopy.exe"), "-O", "binary", "-j", ".text2", str(elf), str(t2_bin)], check=True)
    subprocess.run([str(MN / "mn10300-elf-objcopy.exe"), "-O", "binary", "-j", ".rodata2", str(elf), str(r2_bin)], check=True)
    subprocess.run([str(MN / "mn10300-elf-objcopy.exe"), "-O", "binary", "-j", ".rodata3", str(elf), str(r3_bin)], check=True)
    subprocess.run([str(MN / "mn10300-elf-objcopy.exe"), "-O", "binary", "-j", ".rodata4", str(elf), str(r4_bin)], check=True)
    subprocess.run([str(MN / "mn10300-elf-objcopy.exe"), "-O", "binary", "-j", ".rodata5", str(elf), str(r5_bin)], check=True)

    tb = text_bin.read_bytes()
    rb = ro_bin.read_bytes()
    t2 = t2_bin.read_bytes()
    r2 = r2_bin.read_bytes()
    r3 = r3_bin.read_bytes()
    r4 = r4_bin.read_bytes()
    r5 = r5_bin.read_bytes()
    for name, data, st, ln, ro in ((".rodata4", r4, CAVE6_STR, CAVE6_LEN, CAVE6_RO), (".rodata5", r5, CAVE7_STR, CAVE7_LEN, CAVE7_RO)):
        room = st + ln - ro
        print(f"{name}: {len(data):3d} B @ {ro:#x} (room {room} B)")
        assert len(data) <= room, f"{name} overflow: {len(data)} > {room}"
    room5 = CAVE5_STR + CAVE5_LEN - CAVE5_RO
    print(f".rodata3: {len(r3):3d} B @ {CAVE5_RO:#x} (room {room5} B)")
    assert len(r3) <= room5, f".rodata3 overflow: {len(r3)} > {room5}"
    room4 = CAVE4_STR + CAVE4_LEN - CAVE4_RO
    print(f".rodata2: {len(r2):3d} B @ {CAVE4_RO:#x} (room {room4} B)")
    assert len(r2) <= room4, f".rodata2 overflow: {len(r2)} > {room4}"
    room3 = CAVE3_STR + CAVE3_LEN - CAVE3_TEXT
    print(f".text2 : {len(t2):4d} B @ {CAVE3_TEXT:#x} (room {room3} B)")
    assert len(t2) <= room3, f".text2 overflow: {len(t2)} > {room3}"
    room1 = CAVE1_STR + CAVE1_LEN - CAVE1_TEXT
    room2 = CAVE2_STR + CAVE2_LEN - CAVE2_RO
    print(f".text  : {len(tb):4d} B @ {CAVE1_TEXT:#x} (room {room1} B)")
    print(f".rodata: {len(rb):4d} B @ {CAVE2_RO:#x} (room {room2} B)")
    assert len(tb) <= room1, f".text overflow: {len(tb)} > {room1}"
    assert len(rb) <= room2, f".rodata overflow: {len(rb)} > {room2}"

    base = bytearray(L6H.read_bytes())
    stock = STOCK.read_bytes()
    o = lambda a: a - BASE

    assert base[o(CAVE1_STR):o(CAVE1_STR)+CAVE1_LEN+1] == stock[o(CAVE1_STR):o(CAVE1_STR)+CAVE1_LEN+1]
    assert base[o(CAVE2_STR):o(CAVE2_STR)+CAVE2_LEN+1] == stock[o(CAVE2_STR):o(CAVE2_STR)+CAVE2_LEN+1]
    assert stock.count(CAVE1_STR.to_bytes(4, "little")) == 1
    assert stock.count(CAVE2_STR.to_bytes(4, "little")) == 1
    assert base[o(CAVE3_STR):o(CAVE3_STR)+CAVE3_LEN+1] == stock[o(CAVE3_STR):o(CAVE3_STR)+CAVE3_LEN+1]
    assert stock[o(CAVE3_STR):o(CAVE3_STR)+8] == b"mvr ctrl" and stock.count(CAVE3_STR.to_bytes(4, "little")) == 1
    assert base[o(CAVE4_STR):o(CAVE4_STR)+CAVE4_LEN+1] == stock[o(CAVE4_STR):o(CAVE4_STR)+CAVE4_LEN+1]
    assert stock[o(CAVE4_STR):o(CAVE4_STR)+7] == b"mvr out" and stock.count(CAVE4_STR.to_bytes(4, "little")) == 1
    assert base[o(CAVE5_STR):o(CAVE5_STR)+CAVE5_LEN+1] == stock[o(CAVE5_STR):o(CAVE5_STR)+CAVE5_LEN+1]
    assert stock[o(CAVE5_STR):o(CAVE5_STR)+20] == b"mdet debugging tools" and stock.count(CAVE5_STR.to_bytes(4, "little")) == 1
    assert base[o(CAVE6_STR):o(CAVE6_STR)+CAVE6_LEN+1] == stock[o(CAVE6_STR):o(CAVE6_STR)+CAVE6_LEN+1]
    assert stock[o(CAVE6_STR):o(CAVE6_STR)+24] == b"---rec write commands---" and stock.count(CAVE6_STR.to_bytes(4, "little")) == 1
    assert base[o(CAVE7_STR):o(CAVE7_STR)+CAVE7_LEN+1] == stock[o(CAVE7_STR):o(CAVE7_STR)+CAVE7_LEN+1]
    assert stock[o(CAVE7_STR):o(CAVE7_STR)+13] == b"sync upd osdm" and stock.count(CAVE7_STR.to_bytes(4, "little")) == 1
    assert base[o(SITE):o(SITE)+7] == SITE_STOCK == stock[o(SITE):o(SITE)+7]

    tgt = bytearray(base)
    tgt[o(CAVE1_STR):o(CAVE1_STR)+len(CAVE1_KEEP)] = CAVE1_KEEP
    tgt[o(CAVE1_TEXT):o(CAVE1_TEXT)+len(tb)] = tb
    tgt[o(CAVE2_STR):o(CAVE2_STR)+len(CAVE2_KEEP)] = CAVE2_KEEP
    tgt[o(CAVE2_RO):o(CAVE2_RO)+len(rb)] = rb
    tgt[o(CAVE3_STR):o(CAVE3_STR)+len(CAVE3_KEEP)] = CAVE3_KEEP
    tgt[o(CAVE3_TEXT):o(CAVE3_TEXT)+len(t2)] = t2
    tgt[o(CAVE4_STR):o(CAVE4_STR)+len(CAVE4_KEEP)] = CAVE4_KEEP
    tgt[o(CAVE4_RO):o(CAVE4_RO)+len(r2)] = r2
    tgt[o(CAVE5_STR):o(CAVE5_STR)+len(CAVE5_KEEP)] = CAVE5_KEEP
    tgt[o(CAVE5_RO):o(CAVE5_RO)+len(r3)] = r3
    tgt[o(CAVE6_STR):o(CAVE6_STR)+len(CAVE6_KEEP)] = CAVE6_KEEP
    tgt[o(CAVE6_RO):o(CAVE6_RO)+len(r4)] = r4
    tgt[o(CAVE7_STR):o(CAVE7_STR)+len(CAVE7_KEEP)] = CAVE7_KEEP
    tgt[o(CAVE7_RO):o(CAVE7_RO)+len(r5)] = r5
    tgt[o(SITE):o(SITE)+7] = bytes([0xDC]) + ((CAVE1_TEXT - SITE) & 0xFFFFFFFF).to_bytes(4, "little") + b"\xcb\xcb"

    diff = [i for i in range(len(base)) if base[i] != tgt[i]]
    allowed = [
        (o(CAVE1_STR), o(CAVE1_STR) + CAVE1_LEN),
        (o(CAVE2_STR), o(CAVE2_STR) + CAVE2_LEN),
        (o(CAVE3_STR), o(CAVE3_STR) + CAVE3_LEN),
        (o(CAVE4_STR), o(CAVE4_STR) + CAVE4_LEN),
        (o(CAVE5_STR), o(CAVE5_STR) + CAVE5_LEN),
        (o(CAVE6_STR), o(CAVE6_STR) + CAVE6_LEN),
        (o(CAVE7_STR), o(CAVE7_STR) + CAVE7_LEN),
        (o(SITE), o(SITE) + 7),
    ]
    assert all(any(lo <= i < hi for lo, hi in allowed) for i in diff)
    out_img = BUILD / "hud_dof_L6h.bin"
    out_img.write_bytes(tgt)
    print(f"L6h    sha256 {hashlib.sha256(base).hexdigest()[:16]}")
    print(f"target sha256 {hashlib.sha256(tgt).hexdigest()[:16]} -> {out_img.name} ({len(diff)} B changed)")

    sd_dir = BUILD / "sd_stage"
    subprocess.run([
        sys.executable, "-I", str(HERE / "make_ram_test_files.py"),
        "--delta-base", str(L6H),
        "--delta-target", str(out_img),
        "--enable-last", hex(SITE),
        "--out", str(sd_dir)
    ], check=True)


if __name__ == "__main__":
    build()

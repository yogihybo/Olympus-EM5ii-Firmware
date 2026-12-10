#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""build_and_patch.py — fill the PEN-F COLOR builder + statically relocated gain
tables into the assembled cc_stub blob, then splice the blob and the 3 static
hooks into a copy of the E-M5 II 4.1 decoded main block.

Does NOT produce a flashable update and does NOT flash a camera.
The PEN-F builder and gain data are copyright Olympus/OM, read from your local
decoded PEN-F 3.1 main block (hash-checked) and never committed to git.
"""
import argparse
import hashlib
import json
import struct
import sys
from pathlib import Path

BASE = 0x60021020
BLOB_BASE = 0x603F8128
TAIL_END = 0x603F8800
PENF_BASE = 0x601D6C54
PENF_TAIL_END = 0x601D7000
TIER1_BASE = 0x60A5F3B0
TIER1_TAIL_END = 0x60A5F800
TIER2_BASE = 0x60FE2200
TIER2_TAIL_END = 0x60FE2800
TIER2B_BASE = 0x61123EA0
TIER2B_TAIL_END = 0x61124000
# Plugin layer claim in the unused sec1->sec2 gap (notes/22), 16-B 0xFF guards each side
PLUG_CLAIM = (0x60404000, 0x60404400)
# Gated pool hook (hook 18 v2) in the unused sec2 free tail, same section as its site
POOL_BASE = 0x6068F790
POOL_END = 0x6068F800
# Reclaimed debug-shell help strings (notes/23): (string start, stock length to NUL,
#  stock head, print site that loads it with `mov imm32,a0`, kept prefix, stub section, base)
RECLAIM = [
    (0x605F62EB, 999, b"avm debug print tools", 0x60486DBD, b"avm" + bytes((10,)), ".stub3", 0x605F62F0),
    (0x603B9E7C, 115, b"api dbghist size <val>", 0x602C9EDC, b"api" + bytes((10,)), ".stub2", 0x603B9E84),
]
STUB_GROUPS = {"nrreq", "jobwl", "comb"}
# One-shot automatic pool switch (notes/24): .ap after .stub3 in the reclaimed avm string
AP_BASE = 0x605F63D0
# Custom-firmware marker (ladder L6f): Setup > Firmware shows the Body value as
# "4.1 CC" (value box: 6 characters max). The Firmware view 0x60c1964f sets each value with
# `call TEXT_SETTER(0x60bf4071),[d2,d3,a2,a3],24`; the Body call (a1 = GUI
# block + 300) is redirected to fw_val (.fwv, end of the reclaimed avm string)
# with frame 88. Same method as upstream patches/fw_version (v0.15 suffix form).
# The version numbers, the updater and its version checks stay stock.
FV_BASE = 0x605F6660
FV_HOOK = 0x60C198AB
FV_ORIG = bytes.fromhex("ddc6a7fdfff018")   # call 0x60bf4071,[d2,d3,a2,a3],24
FV_FRAME = 88
# Playback look name (ladder L6g, group pbname, notes/26): .pbn sits between .ap and
# .fwv in the reclaimed avm help string. The GetString hook site is re-pointed from
# osd_name_hook to pb_name_hook, and the playback detail screen's Picture Mode name
# ("GUI App picmode" 0x60bd9b00, called only by CPlaySingleFrame::showDispDetail_Entry
# for code 22 = Color Creator) returns a private string id instead of 1270. Found by the
# RAM probe of 2026-12-06; the earlier table word (0x60f7a57c) was not this screen.
PBN_BASE = 0x605F6440
PB_IMM = 0x60BD9C4D                  # mov 1270,d3 (2f f6 04): case 22 of the picmode switch
PB_IMM_ORIG = bytes.fromhex("2ff604")
PB_CC_ID = 0x0CC0
PB_IMM_NEW = bytes([0x2F]) + PB_CC_ID.to_bytes(2, "little")   # mov 0x0cc0,d3
PLUG_BASE = PLUG_CLAIM[0] + 16
PLUG_END = PLUG_CLAIM[1] - 16

# Hook 1: HLS_EVENT `call appevent::Wait_Event,[d2,d3,a2,a3],0x54` (7 B)
HLS_HOOK = 0x606CD4A8
HLS_ORIG = bytes.fromhex("dd696dc0fff054")
HLS_RESUME = 0x606CD4AF   # `mov d0,(a2)` after the displaced Wait_Event call

# Hook 2: Color Creator chroma jump-table slot in sub_604da4d2 (4 B pointer)
CC_JTAB_SLOT = 0x6062CBE0
CC_JTAB_ORIG = struct.pack("<I", 0x604DA5B7)

# Hook 3: 12-sector picture-mode selector `mov (56,a2),d0; btst 0x64202e,d0` (9 B)
SEL_HOOK = 0x604DF2B6
SEL_ORIG = bytes.fromhex("f80238fcec2e206400")

# Hook 4a: WB A-B/G-M shift entry `movbu (40,sp),d0; extb d0; mov d0,(4,sp)` (6 B)
WB_SHIFT_HOOK = 0x604E3A5D
WB_SHIFT_ORIG = bytes.fromhex("f8b828104204")

# Hook 4b: Color Creator WB tint branch `cmp 9,a3; beq +5; jmp 0x604e3f7b` (7 B)
WB_HOOK = 0x604E3BD6
WB_ORIG = bytes.fromhex("bf09c805cca103")

# Hook 5: 3x3 colour matrix stage `call 0x604dc4f0,[d2,d3,a2,a3],84` (5 B)
MTX_HOOK = 0x604E0304
MTX_ORIG = bytes.fromhex("cdecc1f054")

# Hook 6: gamma_select call `call 0x604ddad9,[d2,d3,a2,a3],28` in sub_604de045 (5 B)
GAMMA_HOOK = 0x604DE05F
GAMMA_ORIG = bytes.fromhex("cd7afaf01c")

# Hook 7: tone LUT builder call `call 0x604df9f9,[d2,d3,a2,a3],28` in sub_604e02c6 (5 B)
TONE_HOOK = 0x604E036D
TONE_ORIG = bytes.fromhex("cd8cf6f01c")

# Hook 8: EXIF writer `call 0x60076bc6,[d2,d3],12` (7 B)
EXIF_HOOK = 0x60537DE4
EXIF_ORIG = bytes.fromhex("dde2edb3ffc00c")

# Hook 9: global OSD GetString `mov d0,d2; call 0x60bc57f7,[],0` (6 B)
OSD_HOOK = 0x60BC57E0
OSD_ORIG = bytes.fromhex("82cd16000000")

# Hook 9b: Screen 129 Color Creator wheel label `mov 1259,d0; movhu d0,(4,a3)` (6 B)
WHEEL_HOOK = 0x60C77556
WHEEL_ORIG = bytes.fromhex("2ceb04f87304")

# Hook 10: Grain 0x8001 tile alloc `cmp 0x01010068,d0; beq +0x15` (8 B)
GR_ALLOC_HOOK = 0x604AE733
GR_ALLOC_ORIG = bytes.fromhex("fcc868000101c815")

# Hook 11: Grain worklist builder `cmp 0x01010068,d1; bcc +5` (8 B)
GR_WL_HOOK = 0x604AD605
GR_WL_ORIG = bytes.fromhex("fcc968000101c605")

# Hook 12: Grain combiner selector `cmp 0x01010068,d0; beq +0x38` (8 B)
GR_SEL_HOOK = 0x604E35D3
GR_SEL_ORIG = bytes.fromhex("fcc868000101c838")

# Hook 13: Combiner dispatcher `extbu d0; cmp 1,d0; bge +5; jmp 0x604d2b33` (8 B)
GR_COMB_HOOK = 0x604D2406
GR_COMB_ORIG = bytes.fromhex("14a001c205cc2807")

# Hook 14: Job ctor job[12] promotion, Hue/Vivid pre-cache & Soft Focus 0x80 (9 B @ 0x604a9ff7)
JOB_INIT_HOOK = 0x604A9FF7
JOB_INIT_ORIG = bytes.fromhex("f042a001c805cc8901")

# Hook 15: Block 2 composable Grain+SoftFocus worklist `cmp 0x01010068,d1; bcc +5` (8 B)
GR_WL2_HOOK = 0x604AD9B7
GR_WL2_ORIG = bytes.fromhex("fcc968000101c605")

# Hook 16: Grain-aware Noise Filter override `call 0x60076bc6,[d2,d3],12` (7 B)
NR_GET_HOOK = 0x6023FB30
NR_GET_ORIG = bytes.fromhex("dd9670e3ffc00c")

# Hook 17: REQ header mode keeper `movhu (a3),d0; mov 8,a2; add a1,a2; movhu d0,(a2)` (8 B)
REQ_MODE_HOOK = 0x604AB138
REQ_MODE_ORIG = bytes.fromhex("f0639a08f176f072")

# Hook 18: SDRAM pool mode selector `cmp 8,a2; beq +0x36; cmp 67,a3; beq +0x32` (8 B)
# Gives Color Creator (mode 9) Pool Mode 1 (196.65 MB Art/i-Enhance pool) so
# Grainy Film + Soft Focus / Bloom / Clarity intermediate buffers never OOM/stall.
POOL_MODE_HOOK = 0x60520B34
POOL_MODE_ORIG = bytes.fromhex("ba08c836bf43c832")

# PEN-F 3.1 (decoded main block SHA-256 starts with a2eb1d1f)
PENF_SHA_PREFIX = "a2eb1d1f"
PENF_BUILDER = (0x604F7272, 0x604F746A)
PENF_GAIN_PTRS = 0x6062FEF8
GAINPTR_REF_OFF = 77

# E-M5 II COLOR table integrity check (matches em5ii-fw build_stage1.py)
COLOR_TABLE = 0x60620F14
COLOR_TABLE_SHA = "a33d64bdb78ac41ba24ccbff820380f563211a095ac08a12a7c37a51b5c00531"


def read_elf32_sections(path: Path) -> tuple[dict[str, int], dict[str, tuple[int, bytes]]]:
    """Pure-Python ELF32 LE symbol & named section reader."""
    d = path.read_bytes()
    if d[:4] != b"\x7fELF" or d[4] != 1 or d[5] != 1:
        raise ValueError(f"{path}: not a 32-bit LE ELF")
    e_shoff = struct.unpack_from("<I", d, 32)[0]
    e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", d, 46)
    shdrs = [struct.unpack_from("<10I", d, e_shoff + i * e_shentsize) for i in range(e_shnum)]
    shstr_off, shstr_sz = shdrs[e_shstrndx][4], shdrs[e_shstrndx][5]
    shstrtab = d[shstr_off:shstr_off + shstr_sz]
    syms = {}
    secs = {}
    for sh in shdrs:
        sh_name, sh_type, _flags, sh_addr, sh_off, sh_size, sh_link, _info, _align, sh_entsize = sh
        end_n = shstrtab.find(b"\x00", sh_name)
        sname = shstrtab[sh_name:end_n].decode("ascii", "replace")
        if sh_type == 1:  # SHT_PROGBITS
            secs[sname] = (sh_addr, d[sh_off:sh_off + sh_size])
        elif sh_type == 2:  # SHT_SYMTAB
            str_off, str_size = shdrs[sh_link][4], shdrs[sh_link][5]
            strtab = d[str_off:str_off + str_size]
            for pos in range(sh_off, sh_off + sh_size, sh_entsize):
                st_name, st_value = struct.unpack_from("<II", d, pos)
                end = strtab.find(b"\x00", st_name)
                name = strtab[st_name:end].decode("ascii", "replace")
                if name:
                    syms[name] = st_value
    return syms, secs


def read_elf32_syms(path: Path) -> dict[str, int]:
    return read_elf32_sections(path)[0]


def sha256(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def jmp_d32(src: int, dst: int, pad_to: int) -> bytes:
    rel = (dst - src) & 0xFFFFFFFF
    out = b"\xdc" + struct.pack("<I", rel) + b"\xcb" * (pad_to - 5)
    assert len(out) == pad_to
    return out


# Feature groups for the incremental flash ladder (notes/23). Each hook site
# belongs to exactly one group; a build patches only the sites of the groups it
# is given. Code caves are written whenever any code group is selected (they
# are unreachable unless a hook site jumps in); .plug only with "plug".
# The former "pipeline" group (hooks 10-17) hung Live View at boot when flashed
# without the pool hook (ladder L6, notes/23), so it is split for a bisect.
GROUP_ORDER = ("core", "tone", "ui", "pool", "nrreq", "jobwl", "comb", "autopool", "fwver", "pbname", "plug")
HOOK_GROUPS = {
    "core":  ("hls", "cc_jtab", "sel", "wb_shift", "wb", "mtx"),        # hooks 1-5
    "tone":  ("gamma", "tone"),                                          # hooks 6-7
    "ui":    ("exif", "osd", "wheel"),                                   # hooks 8, 9, 9b
    "pool":  ("pool_mode",),                                             # hook 18 (boot time)
    "nrreq": ("nr_get", "req_mode"),                                     # hooks 16, 17
    "jobwl": ("job_init", "gr_alloc", "gr_wl", "gr_wl2"),                # hooks 14, 10, 11, 15
    "comb":  ("gr_sel", "gr_comb"),                                      # hooks 12, 13
    "autopool": (),   # no new site: hls_exit -> ap_post (build rewrite), ladder L6e
    "fwver":  ("fw_val",),  # Firmware screen Body value "4.1 CC", ladder L6f
    "pbname": (),   # no new site: osd hook -> pb_name_hook (build rewrite) + 1 immediate (picmode case 22), ladder L6g
    "plug":  (),
}
# Canary (ladder L1b, notes/23): data-only markers, no code at all. One in the
# unused sec2 free tail (boot-loaded: the T2 read-back equals stock) proves the
# flash was written; one in the gap claim retests whether the gap is loaded.
CANARIES = [
    (0x6068F7C0, b"E-M5II CANARY L1b SEC2 TAIL " + bytes(4)),
    (PLUG_CLAIM[0] + 0x3C0, b"E-M5II CANARY L1b GAP " + bytes(10)),
]


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--image", required=True, type=Path)
    ap.add_argument("--penf", required=True, type=Path)
    ap.add_argument("--elf", required=True, type=Path)
    ap.add_argument("--blob", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--manifest", type=Path)
    ap.add_argument("--groups", default=",".join(GROUP_ORDER),
                    help=f"comma list of feature groups to hook ({','.join(GROUP_ORDER)})")
    ap.add_argument("--canary", action="store_true",
                    help="ladder L1: stock image + a 32-B data marker in the gap claim, no code")
    a = ap.parse_args()
    groups = [g for g in a.groups.split(",") if g]
    for g in groups:
        if g not in HOOK_GROUPS:
            sys.exit(f"unknown group {g!r}; choose from {GROUP_ORDER}")
    if a.canary and groups != list(GROUP_ORDER) and groups:
        sys.exit("--canary takes no --groups")
    if a.canary:
        groups = []
    if "autopool" in groups and not ({"core", "pool"} <= set(groups) and STUB_GROUPS & set(groups)):
        sys.exit("autopool needs core (hls_hook), pool (the gate) and the stub groups (reclaimed avm string)")
    if "fwver" in groups and not STUB_GROUPS & set(groups):
        sys.exit("fwver needs the stub groups (its code sits in the reclaimed avm string)")
    if "pbname" in groups and not ("ui" in groups and STUB_GROUPS & set(groups)):
        sys.exit("pbname needs ui (the osd hook) and the stub groups (reclaimed avm string)")

    penf = a.penf.read_bytes()
    penf_sha = sha256(penf)
    if not penf_sha.startswith(PENF_SHA_PREFIX):
        sys.exit(f"PEN-F main sha256 {penf_sha[:8]} != expected {PENF_SHA_PREFIX}")

    syms, secs = read_elf32_sections(a.elf)
    for need in ("hls_hook", "cc_chroma_hook", "cc_selector_hook",
                 "cc_wb_shift_hook", "cc_wb_hook", "cc_mtx_hook",
                 "cc_gamma_hook", "cc_tone_hook",
                 "cc_gamma_tier1", "cc_tone_tier1", "tier1_end",
                 "exif_hook", "osd_name_hook", "cc_wheel_hook", "gr_alloc_hook",
                 "gr_wl_hook", "gr_wl2_hook", "gr_sel_hook", "gr_comb_hook",
                 "job_init_hook", "req_mode_hook", "pool_mode_hook", "nr_get_hook", "bw_expand", "tier2_end",
                 "builder", "gain_ptrs", "gain_data", "blob_end", "penf_end",
                 "pl_post", "pl_load_plugin", "pl_dispatch", "pl_api", "api_prop_get", "api_alloc", "plug_end", "hls_exit", "pool_gate_hook", "pool_end",
                 "nr_get_stub", "req_mode_stub", "job_init_stub", "gr_alloc_stub", "gr_wl_stub",
                 "gr_wl2_stub", "gr_sel_stub", "gr_comb_stub", "stub2_end", "stub3_end",
                 "ap_post", "ap_exit", "ap_end", "fw_val", "fw_val_end", "pb_name_hook", "pbn_end"):
        if need not in syms:
            sys.exit(f"missing symbol {need} in {a.elf}")

    text_addr, text_bytes = secs[".text"]
    penf_addr, penf_bytes = secs[".penf"]
    tier1_addr, tier1_bytes = secs[".tier1"]
    tier2_addr, tier2_bytes = secs[".tier2"]
    tier2b_addr, tier2b_bytes = secs[".tier2b"]
    plug_addr, plug_bytes = secs[".plug"]
    pool_addr, pool_bytes = secs[".pool"]
    stub_secs = {name: secs[name] for name in (".stub2", ".stub3")}
    ap_addr, ap_bytes = secs[".ap"]
    ap_bytes = bytearray(ap_bytes)
    assert ap_addr == AP_BASE and syms["ap_post"] == AP_BASE
    _s3 = [r for r in RECLAIM if r[5] == ".stub3"][0]
    assert stub_secs[".stub3"][0] + len(stub_secs[".stub3"][1]) <= AP_BASE
    assert AP_BASE + len(ap_bytes) <= FV_BASE, ".ap runs into .fwv"
    fv_addr, fv_bytes = secs[".fwv"]
    assert fv_addr == FV_BASE and syms["fw_val"] == FV_BASE
    assert FV_BASE + len(fv_bytes) <= _s3[0] + _s3[1], ".fwv overruns the reclaimed avm string"
    pbn_addr, pbn_bytes = secs[".pbn"]
    assert pbn_addr == PBN_BASE and syms["pb_name_hook"] == PBN_BASE
    assert AP_BASE + len(ap_bytes) <= PBN_BASE and PBN_BASE + len(pbn_bytes) <= FV_BASE, ".pbn overlaps .ap/.fwv"
    assert pool_addr == POOL_BASE and syms["pool_gate_hook"] == POOL_BASE
    assert POOL_BASE + len(pool_bytes) <= POOL_END, f".pool {len(pool_bytes)} B overruns the sec2 tail"
    assert plug_addr == PLUG_BASE and syms["pl_post"] == PLUG_BASE
    assert PLUG_BASE + len(plug_bytes) <= PLUG_END, f".plug {len(plug_bytes)} B overruns its gap claim"
    assert (syms["pl_api"] & 3) == 0, "pl_api not 4-byte aligned"
    assert text_addr == BLOB_BASE and syms["hls_hook"] == BLOB_BASE
    assert penf_addr == PENF_BASE and syms["builder"] == PENF_BASE
    assert tier1_addr == TIER1_BASE and syms["cc_gamma_tier1"] == TIER1_BASE
    assert tier2_addr == TIER2_BASE
    assert tier2b_addr == TIER2B_BASE
    blob = bytearray(text_bytes)
    penf_blob = bytearray(penf_bytes)
    tier1_blob = bytearray(tier1_bytes)
    tier2_blob = bytearray(tier2_bytes)
    tier2b_blob = bytearray(tier2b_bytes)
    assert BLOB_BASE + len(blob) <= TAIL_END, (
        f"sec1 blob {len(blob)} B overruns sec1 tail ({BLOB_BASE+len(blob):#x} > {TAIL_END:#x})")
    assert PENF_BASE + len(penf_blob) <= PENF_TAIL_END, (
        f"sec0 penf {len(penf_blob)} B overruns sec0 tail ({PENF_BASE+len(penf_blob):#x} > {PENF_TAIL_END:#x})")
    assert TIER1_BASE + len(tier1_blob) <= TIER1_TAIL_END, (
        f"sec3 tier1 {len(tier1_blob)} B overruns sec3 tail ({TIER1_BASE+len(tier1_blob):#x} > {TIER1_TAIL_END:#x})")
    assert TIER2_BASE + len(tier2_blob) <= TIER2_TAIL_END, (
        f"sec4 tier2 {len(tier2_blob)} B overruns sec4 tail ({TIER2_BASE+len(tier2_blob):#x} > {TIER2_TAIL_END:#x})")
    assert TIER2B_BASE + len(tier2b_blob) <= TIER2B_TAIL_END, (
        f"sec5 tier2b {len(tier2b_blob)} B overruns sec5 tail ({TIER2B_BASE+len(tier2b_blob):#x} > {TIER2B_TAIL_END:#x})")
    for aligned in ("builder", "gain_ptrs", "gain_data"):
        assert (syms[aligned] & 3) == 0, f"{aligned} not 4-byte aligned: {syms[aligned]:#x}"

    # --- extract & statically relocate PEN-F builder + gain tables into sec0 .penf ---
    builder = bytearray(penf[PENF_BUILDER[0] - BASE:PENF_BUILDER[1] - BASE])
    assert len(builder) == 504
    ref = struct.pack("<I", PENF_GAIN_PTRS)
    assert builder.count(ref) == 1 and builder.index(ref) == GAINPTR_REF_OFF
    builder[GAINPTR_REF_OFF:GAINPTR_REF_OFF + 4] = struct.pack("<I", syms["gain_ptrs"])

    ptrs = struct.unpack_from("<12I", penf, PENF_GAIN_PTRS - BASE)
    lo, hi = min(ptrs), max(ptrs) + 4
    gain_data = penf[lo - BASE:hi - BASE]
    assert len(gain_data) == 40
    reloc_ptrs = struct.pack("<12I", *(syms["gain_data"] + (p - lo) for p in ptrs))

    def put_penf(name: str, data: bytes):
        o = syms[name] - PENF_BASE
        penf_blob[o:o + len(data)] = data

    put_penf("builder", builder)
    put_penf("gain_ptrs", reloc_ptrs)
    put_penf("gain_data", gain_data)

    # --- verify stock E-M5 II image preconditions ---
    img = bytearray(a.image.read_bytes())
    stock_sha = sha256(img)
    assert sha256(bytes(img[COLOR_TABLE - BASE:COLOR_TABLE - BASE + 3028])) == COLOR_TABLE_SHA, (
        "COLOR_TABLE digest mismatch")
    assert bytes(img[HLS_HOOK - BASE:HLS_HOOK - BASE + 7]) == HLS_ORIG, "HLS hook site mismatch"
    assert bytes(img[CC_JTAB_SLOT - BASE:CC_JTAB_SLOT - BASE + 4]) == CC_JTAB_ORIG, "CC jtab slot mismatch"
    assert bytes(img[SEL_HOOK - BASE:SEL_HOOK - BASE + 9]) == SEL_ORIG, "selector hook site mismatch"
    assert bytes(img[WB_SHIFT_HOOK - BASE:WB_SHIFT_HOOK - BASE + 6]) == WB_SHIFT_ORIG, "WB shift hook site mismatch"
    assert bytes(img[WB_HOOK - BASE:WB_HOOK - BASE + 7]) == WB_ORIG, "WB hook site mismatch"
    assert bytes(img[MTX_HOOK - BASE:MTX_HOOK - BASE + 5]) == MTX_ORIG, "matrix hook site mismatch"
    assert bytes(img[GAMMA_HOOK - BASE:GAMMA_HOOK - BASE + 5]) == GAMMA_ORIG, "gamma hook site mismatch"
    assert bytes(img[TONE_HOOK - BASE:TONE_HOOK - BASE + 5]) == TONE_ORIG, "tone hook site mismatch"
    assert bytes(img[EXIF_HOOK - BASE:EXIF_HOOK - BASE + 7]) == EXIF_ORIG, "EXIF hook site mismatch"
    assert bytes(img[OSD_HOOK - BASE:OSD_HOOK - BASE + 6]) == OSD_ORIG, "OSD hook site mismatch"
    assert bytes(img[PB_IMM - BASE:PB_IMM - BASE + 3]) == PB_IMM_ORIG, "playback picmode case 22 mismatch"
    assert bytes(img[WHEEL_HOOK - BASE:WHEEL_HOOK - BASE + 6]) == WHEEL_ORIG, "wheel hook site mismatch"
    assert bytes(img[GR_ALLOC_HOOK - BASE:GR_ALLOC_HOOK - BASE + 8]) == GR_ALLOC_ORIG, "grain alloc hook mismatch"
    assert bytes(img[GR_WL_HOOK - BASE:GR_WL_HOOK - BASE + 8]) == GR_WL_ORIG, "grain worklist hook mismatch"
    assert bytes(img[GR_SEL_HOOK - BASE:GR_SEL_HOOK - BASE + 8]) == GR_SEL_ORIG, "grain selector hook mismatch"
    assert bytes(img[GR_COMB_HOOK - BASE:GR_COMB_HOOK - BASE + 8]) == GR_COMB_ORIG, "grain combiner hook mismatch"
    assert bytes(img[JOB_INIT_HOOK - BASE:JOB_INIT_HOOK - BASE + 9]) == JOB_INIT_ORIG, "job init hook mismatch"
    assert bytes(img[GR_WL2_HOOK - BASE:GR_WL2_HOOK - BASE + 8]) == GR_WL2_ORIG, "grain wl2 hook mismatch"
    assert bytes(img[NR_GET_HOOK - BASE:NR_GET_HOOK - BASE + 7]) == NR_GET_ORIG, "NR get hook mismatch"
    assert bytes(img[REQ_MODE_HOOK - BASE:REQ_MODE_HOOK - BASE + 8]) == REQ_MODE_ORIG, "REQ mode hook mismatch"
    assert bytes(img[POOL_MODE_HOOK - BASE:POOL_MODE_HOOK - BASE + 8]) == POOL_MODE_ORIG, "pool mode hook mismatch"
    assert set(img[BLOB_BASE - BASE:BLOB_BASE - BASE + len(blob)]) <= {0x00, 0xFF}, "sec1 tail not free"
    assert set(img[PENF_BASE - BASE:PENF_BASE - BASE + len(penf_blob)]) <= {0x00, 0xFF}, "sec0 tail not free"
    assert set(img[TIER1_BASE - BASE:TIER1_BASE - BASE + len(tier1_blob)]) <= {0x00, 0xFF}, "sec3 tail not free"
    assert set(img[TIER2_BASE - BASE:TIER2_BASE - BASE + len(tier2_blob)]) <= {0x00, 0xFF}, "sec4 tail not free"
    assert set(img[TIER2B_BASE - BASE:TIER2B_BASE - BASE + len(tier2b_blob)]) <= {0x00, 0xFF}, "sec5 tail not free"
    # Gap claim: whole claim (guards included) erased, and no abs32 reference to it
    # in the stock image on either alias (upstream CODE_SPACE_MAP rule).
    assert set(img[PLUG_CLAIM[0] - BASE:PLUG_CLAIM[1] - BASE]) == {0xFF}, "gap claim not erased"
    # Data pointers on this firmware are 4-aligned words; instruction operands
    # were scanned separately in disasm/em5ii.raw.s (no operand into the gap
    # except the 0x603f8800 section-end constant). Aligned coincidences below
    # were each checked in the disassembly and are instruction bytes or a byte LUT:
    plug_fp = {
        0x60227790,  # tail of `call 0x6022771d,[],16` + `mov d0,(64,sp)`
        0x6047E4CC,  # `movbu (64,a0),d0`
        0x605D1DA8,  # `movbu (64,a2),d0`
        0x606119DC,  # byte LUT 00 40 40 60 50 60 70 80
        0x606D9CB0,  # `add d3,a0; mov a0,(64,sp); mov d0,(a0)`
        0x60B2BB98,  # `mov 96,a0` operand stream
        0x60B57F20,  # `call 0x60b5bf60,[d2,a2],8` encoding (cd 40 40 a0)
        0x61090974,  # instruction stream after `mov (100,a2),a2`
    }
    raw = bytes(img)
    for off in range((-BASE) % 4, len(raw) - 3, 4):
        v = struct.unpack_from("<I", raw, off)[0]
        if (v >> 29) in (3, 5) and PLUG_CLAIM[0] <= (v & 0x1FFFFFFF | 0x60000000) < PLUG_CLAIM[1]:
            assert BASE + off in plug_fp, f"abs32 ref to gap claim at {BASE + off:#x}"

    # --- hook table: (name, site, length, stock bytes, patch bytes) ---
    hooks = {
        "hls":      (HLS_HOOK, HLS_ORIG, jmp_d32(HLS_HOOK, syms["hls_hook"], 7)),
        "cc_jtab":  (CC_JTAB_SLOT, CC_JTAB_ORIG, struct.pack("<I", syms["cc_chroma_hook"])),
        "sel":      (SEL_HOOK, SEL_ORIG, jmp_d32(SEL_HOOK, syms["cc_selector_hook"], 9)),
        "wb_shift": (WB_SHIFT_HOOK, WB_SHIFT_ORIG, jmp_d32(WB_SHIFT_HOOK, syms["cc_wb_shift_hook"], 6)),
        "wb":       (WB_HOOK, WB_ORIG, jmp_d32(WB_HOOK, syms["cc_wb_hook"], 7)),
        "mtx":      (MTX_HOOK, MTX_ORIG, jmp_d32(MTX_HOOK, syms["cc_mtx_hook"], 5)),
        "gamma":    (GAMMA_HOOK, GAMMA_ORIG, jmp_d32(GAMMA_HOOK, syms["cc_gamma_hook"], 5)),
        "tone":     (TONE_HOOK, TONE_ORIG, jmp_d32(TONE_HOOK, syms["cc_tone_hook"], 5)),
        "exif":     (EXIF_HOOK, EXIF_ORIG, jmp_d32(EXIF_HOOK, syms["exif_hook"], 7)),
        "osd":      (OSD_HOOK, OSD_ORIG, jmp_d32(OSD_HOOK, syms["osd_name_hook"], 6)),
        "wheel":    (WHEEL_HOOK, WHEEL_ORIG, jmp_d32(WHEEL_HOOK, syms["cc_wheel_hook"], 6)),
        "gr_alloc": (GR_ALLOC_HOOK, GR_ALLOC_ORIG, jmp_d32(GR_ALLOC_HOOK, syms["gr_alloc_stub"], 8)),
        "gr_wl":    (GR_WL_HOOK, GR_WL_ORIG, jmp_d32(GR_WL_HOOK, syms["gr_wl_stub"], 8)),
        "gr_sel":   (GR_SEL_HOOK, GR_SEL_ORIG, jmp_d32(GR_SEL_HOOK, syms["gr_sel_stub"], 8)),
        "gr_comb":  (GR_COMB_HOOK, GR_COMB_ORIG, jmp_d32(GR_COMB_HOOK, syms["gr_comb_stub"], 8)),
        "job_init": (JOB_INIT_HOOK, JOB_INIT_ORIG, jmp_d32(JOB_INIT_HOOK, syms["job_init_stub"], 9)),
        "gr_wl2":   (GR_WL2_HOOK, GR_WL2_ORIG, jmp_d32(GR_WL2_HOOK, syms["gr_wl2_stub"], 8)),
        "nr_get":   (NR_GET_HOOK, NR_GET_ORIG, jmp_d32(NR_GET_HOOK, syms["nr_get_stub"], 7)),
        "req_mode": (REQ_MODE_HOOK, REQ_MODE_ORIG, jmp_d32(REQ_MODE_HOOK, syms["req_mode_stub"], 8)),
        "pool_mode": (POOL_MODE_HOOK, POOL_MODE_ORIG, jmp_d32(POOL_MODE_HOOK, syms["pool_gate_hook"], 8)),
        "fw_val":   (FV_HOOK, FV_ORIG, bytes((0xDD,)) + struct.pack("<I", (syms["fw_val"] - FV_HOOK) & 0xFFFFFFFF)
                     + bytes((0xF0, FV_FRAME))),
    }
    assert sorted(hooks) == sorted(h for g in HOOK_GROUPS.values() for h in g)
    for name, (site, orig, patch) in hooks.items():
        assert len(orig) == len(patch), name

    # Without the plug group, hls_hook exits straight to stock (same 5-byte jmp).
    x = syms["hls_exit"] - BLOB_BASE
    assert blob[x] == 0xDC, "hls_exit is not a jmp d32"
    if "autopool" in groups:
        blob[x:x + 5] = jmp_d32(syms["hls_exit"], syms["ap_post"], 5)
    elif "plug" not in groups:
        blob[x:x + 5] = jmp_d32(syms["hls_exit"], HLS_RESUME, 5)
    # .ap leaves the same way: to pl_post with the plug group, else straight to stock
    y = syms["ap_exit"] - AP_BASE
    assert ap_bytes[y] == 0xDC, "ap_exit is not a jmp d32"
    if "plug" not in groups:
        ap_bytes[y:y + 5] = jmp_d32(syms["ap_exit"], HLS_RESUME, 5)

    # --- apply: caves when any code group is selected, then the selected hook sites ---
    applied, regions = [], []
    if groups:
        for base, data in ((BLOB_BASE, blob), (PENF_BASE, penf_blob), (TIER1_BASE, tier1_blob),
                           (TIER2_BASE, tier2_blob), (TIER2B_BASE, tier2b_blob)):
            img[base - BASE:base - BASE + len(data)] = data
            regions.append((base, len(data)))
    if STUB_GROUPS & set(groups):
        for start, length, head, site, prefix, sec, base in RECLAIM:
            sb = bytes(img[start - BASE:start - BASE + length + 1])
            assert sb.startswith(head) and sb[length] == 0 and 0 not in sb[:length], f"{start:#x} not the stock help string"
            assert bytes(img[site - BASE:site - BASE + 6]) == bytes((0xFC, 0xDC)) + struct.pack("<I", start), f"{site:#x} does not load {start:#x}"
            assert b"%" not in prefix
            addr, code = stub_secs[sec]
            assert addr == base and start + len(prefix) + 1 <= base and base + len(code) <= start + length, sec
            img[start - BASE:start - BASE + len(prefix) + 1] = prefix + bytes(1)
            img[base - BASE:base - BASE + len(code)] = code
            regions.append((start, len(prefix) + 1))
            regions.append((base, len(code)))
    if "autopool" in groups:
        img[AP_BASE - BASE:AP_BASE - BASE + len(ap_bytes)] = ap_bytes
        regions.append((AP_BASE, len(ap_bytes)))
    if "fwver" in groups:
        img[FV_BASE - BASE:FV_BASE - BASE + len(fv_bytes)] = fv_bytes
        regions.append((FV_BASE, len(fv_bytes)))
    if "pbname" in groups:
        img[PBN_BASE - BASE:PBN_BASE - BASE + len(pbn_bytes)] = pbn_bytes
        regions.append((PBN_BASE, len(pbn_bytes)))
        img[PB_IMM - BASE:PB_IMM - BASE + 3] = PB_IMM_NEW
        regions.append((PB_IMM, 3))
    if "pool" in groups:
        assert set(img[POOL_BASE - BASE:POOL_END - BASE]) == {0xFF}, "sec2 tail not free"
        img[POOL_BASE - BASE:POOL_BASE - BASE + len(pool_bytes)] = pool_bytes
        regions.append((POOL_BASE, len(pool_bytes)))
    if "plug" in groups:
        img[PLUG_BASE - BASE:PLUG_BASE - BASE + len(plug_bytes)] = plug_bytes
        regions.append((PLUG_BASE, len(plug_bytes)))
    for g in GROUP_ORDER:
        if g not in groups:
            continue
        for name in HOOK_GROUPS[g]:
            site, orig, patch = hooks[name]
            img[site - BASE:site - BASE + len(patch)] = patch
            applied.append(name)
            regions.append((site, len(patch)))
    if "pbname" in groups:      # the GetString site enters pb_name_hook, which falls through to osd_name_hook
        img[OSD_HOOK - BASE:OSD_HOOK - BASE + 6] = jmp_d32(OSD_HOOK, syms["pb_name_hook"], 6)
    if a.canary:
        for addr, data in CANARIES:
            assert len(data) == 32 and set(img[addr - BASE:addr - BASE + 32]) == {0xFF}, hex(addr)
            img[addr - BASE:addr - BASE + 32] = data
            regions.append((addr, 32))

    # --- audit: every changed byte lies in a written region; unselected sites are stock ---
    stock_img = a.image.read_bytes()
    allowed = bytearray(len(img))
    for base, n in regions:
        allowed[base - BASE:base - BASE + n] = bytes((1,)) * n
    stray = [i for i in range(len(img)) if img[i] != stock_img[i] and not allowed[i]]
    assert not stray, f"changed bytes outside written regions, first at {BASE + stray[0]:#x}"
    for name, (site, orig, _p) in hooks.items():
        if name not in applied:
            assert bytes(img[site - BASE:site - BASE + len(orig)]) == orig, f"unselected hook {name} not stock"

    a.out.parent.mkdir(parents=True, exist_ok=True)
    a.out.write_bytes(img)

    report = {
        "target": "E-M5 II 4.1 (0x1180) — Caduceus-compatible LOOKS.BIN (v3/v4) Color Creator port",
        "flashable": False,
        "groups": groups,
        "canary": bool(a.canary),
        "hooks_applied": applied,
        "stock_main_sha256": stock_sha,
        "patched_main_sha256": sha256(img),
        "blob_base": hex(BLOB_BASE),
        "blob_bytes": len(blob),
        "tail_bytes_left": TAIL_END - (BLOB_BASE + len(blob)),
        "tier1_base": hex(TIER1_BASE),
        "tier1_bytes": len(tier1_blob),
        "tier1_bytes_left": TIER1_TAIL_END - (TIER1_BASE + len(tier1_blob)),
        "tier2_base": hex(TIER2_BASE),
        "tier2_bytes": len(tier2_blob),
        "tier2_bytes_left": TIER2_TAIL_END - (TIER2_BASE + len(tier2_blob)),
        "symbols": {k: hex(syms[k]) for k in (
            "hls_hook", "cc_chroma_hook", "cc_selector_hook",
            "cc_wb_shift_hook", "cc_wb_hook", "cc_mtx_hook",
            "cc_gamma_hook", "cc_tone_hook",
            "cc_gamma_tier1", "cc_tone_tier1", "tier1_end",
            "exif_hook", "osd_name_hook", "cc_wheel_hook", "gr_alloc_hook",
            "gr_wl_hook", "gr_wl2_hook", "gr_sel_hook", "gr_comb_hook",
            "job_init_hook", "req_mode_hook", "pool_mode_hook", "nr_get_hook", "bw_expand", "tier2_end",
            "builder", "gain_ptrs", "gain_data", "blob_end",
            "pl_post", "pl_load_plugin", "pl_dispatch", "pl_api", "api_prop_get", "api_alloc", "plug_end", "hls_exit", "pool_gate_hook",
            "nr_get_stub", "req_mode_stub", "job_init_stub", "gr_alloc_stub", "gr_wl_stub", "gr_wl2_stub", "gr_sel_stub", "gr_comb_stub",
            "ap_post", "ap_exit", "fw_val", "pb_name_hook",
        )},
        "plug_claim": [hex(PLUG_CLAIM[0]), hex(PLUG_CLAIM[1])],
        "plug_bytes": len(plug_bytes),
        "hooks": {
            "hls_hook": hex(HLS_HOOK),
            "cc_chroma_jtab_slot": hex(CC_JTAB_SLOT),
            "selector_hook": hex(SEL_HOOK),
            "wb_shift_hook": hex(WB_SHIFT_HOOK),
            "wb_hook": hex(WB_HOOK),
            "mtx_hook": hex(MTX_HOOK),
            "gamma_hook": hex(GAMMA_HOOK),
            "tone_hook": hex(TONE_HOOK),
            "exif_hook": hex(EXIF_HOOK),
            "osd_hook": hex(OSD_HOOK),
            "wheel_hook": hex(WHEEL_HOOK),
            "gr_alloc_hook": hex(GR_ALLOC_HOOK),
            "gr_wl_hook": hex(GR_WL_HOOK),
            "gr_sel_hook": hex(GR_SEL_HOOK),
            "gr_comb_hook": hex(GR_COMB_HOOK),
            "job_init_hook": hex(JOB_INIT_HOOK),
            "gr_wl2_hook": hex(GR_WL2_HOOK),
            "nr_get_hook": hex(NR_GET_HOOK),
            "req_mode_hook": hex(REQ_MODE_HOOK),
            "pool_mode_hook": hex(POOL_MODE_HOOK),
        },
        "bss": {
            "latch": "0xa1c18afb",
            "pack_ptr": "0xa1c18afc",
        },
    }
    if a.manifest:
        a.manifest.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {a.out} ({len(img):,} B)")
    print(f"  sec1 blob : {len(blob)} B @ {BLOB_BASE:#x} ({report['tail_bytes_left']} B free)")
    print(f"  sec0 penf : {len(penf_blob)} B @ {PENF_BASE:#x} ({PENF_TAIL_END - (PENF_BASE + len(penf_blob))} B free)")
    print(f"  sec3 tier1: {len(tier1_blob)} B @ {TIER1_BASE:#x} ({report['tier1_bytes_left']} B free)")
    print(f"  sec4 tier2: {len(tier2_blob)} B @ {TIER2_BASE:#x} ({report['tier2_bytes_left']} B free)")
    print(f"  sec5 t2b  : {len(tier2b_blob)} B @ {TIER2B_BASE:#x} ({TIER2B_TAIL_END - (TIER2B_BASE + len(tier2b_blob))} B free)")
    print(f"  hooks: HLS {HLS_HOOK:#x} | JTAB {CC_JTAB_SLOT:#x} | SEL {SEL_HOOK:#x} | "
          f"WBS {WB_SHIFT_HOOK:#x} | WB {WB_HOOK:#x} | MTX {MTX_HOOK:#x} | "
          f"GAM {GAMMA_HOOK:#x} | TONE {TONE_HOOK:#x} | EXIF {EXIF_HOOK:#x} | "
          f"OSD {OSD_HOOK:#x} | GRAIN {GR_ALLOC_HOOK:#x}/{GR_WL_HOOK:#x}/{GR_SEL_HOOK:#x}/{GR_COMB_HOOK:#x}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

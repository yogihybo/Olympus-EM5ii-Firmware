#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Decode live Olympus E-M5 Mark II (fw 4.1) OSD framebuffer dumps to PNG.

All 6 OSD VRAM buffers (3 planes x 2 double-buffers, 8-bpp indexed, 896x600
pitch with 800x600 visible canvas) live at fixed uncached SDRAM addresses on
E-M5 II 4.1 (verified from 0x6053101f..0x60531082 & 0x60ab0607..0x60ab1bdc):

  0x618c5600 (+0x800): VRAM_INFO structs (+0xa4..+0x103) + all 3 live palettes:
    - Plane 2 (256-colour main GUI): +0x135 (256 x 4 B: R, G, B, A5)
    - Plane 1 (32-colour layer):     +0x535 ( 32 x 4 B: R, G, B, A5)
    - Plane 0 (32-colour layer):     +0x5b5 ( 32 x 4 B: R, G, B, A5)
  0x615e8500 (+0x200): GPI display state (+0x5c front buf idx, +0x78 hide mask)
  0xbfcec800 (+0x83400): Plane 2 buf 0 (256-col)
  0xbfd6fc00 (+0x83400): Plane 2 buf 1 (256-col)
  0xbfdf3000 (+0x83400): Plane 1 buf 0 (32-col)
  0xbfe76400 (+0x83400): Plane 1 buf 1 (32-col)
  0xbfef9800 (+0x83400): Plane 0 buf 0 (32-col)
  0xbff7cc00 (+0x83400): Plane 0 buf 1 (32-col)

Live view (notes/25 G): the panel's live-view frame is not in the OSD planes. The display
controller scans it out as layer img1, YCbCr 4:2:2 (Y0 Cb Y1 Cr), 3,840 B per row, 720 x 480 on
the LCD, 1024 x 768 in the EVF. The display driver keeps the img1 address in RAM at 0xa1c1cd14
(0x60300e62 copies it to the img1 register 0x9c000038; same controller as fenykl's E-M10 II).
That word is read with `mdump4` or `file memdump`, never the controller's registers.
  a. In live view, print the frame commands:   --lv-probe
  b. Read the address (mdump4 output or the dumped C file): --lv-commands <value> | --shadow <C file>
  c. Decode with --src as below; files L, M (N, O for the EVF) are picked up automatically.

Usage:
  1. Print read-only U_SHELL dump commands (all <= 29 chars):
       python cc_profiles/osd_screenshot.py --commands
  2. Convert dumped files from SD card (e.g. D:\\) to PNGs:
       python cc_profiles/osd_screenshot.py --src D:\\ --out osd_shots/ --bg photo.jpg
"""
import argparse
import struct
import zlib
from pathlib import Path

PITCH = 896
WIDTH = 800
HEIGHT = 600
PLANE_SIZE = PITCH * HEIGHT  # 537,600 = 0x83400

# Fixed addresses on E-M5 II 4.1
PAL_DUMP_ADDR = 0x618C5600
PAL_DUMP_LEN = 0x800
STATE_DUMP_ADDR = 0x615E8500
STATE_DUMP_LEN = 0x200

PLANE_ADDRS = {
    (2, 0): 0xBFCEC800,
    (2, 1): 0xBFD6FC00,
    (1, 0): 0xBFDF3000,
    (1, 1): 0xBFE76400,
    (0, 0): 0xBFEF9800,
    (0, 1): 0xBFF7CC00,
}

# Offsets inside the 0x618c5600 (0x800 B) dump
PAL_OFFSETS = {
    2: (0x135, 256),
    1: (0x535, 32),
    0: (0x5B5, 32),
}

# GPI layer -> hardware plane mapping (from 0x60de32b8 = [1, 2, 0])
# Hide mask bits in *(u16*)0x615e8578: bit 0 = layer 0 (plane 1), bit 4 = layer 1 (plane 2), bit 8 = layer 2 (plane 0)
HIDE_BIT = {1: 0x0001, 2: 0x0010, 0: 0x0100}

# Live view (img1) on E-M5 II 4.1
LV_SHADOW_ADDR = 0xA1C1CD14   # display driver's RAM copy of the img1 address (0x60300e62)
LV_SHADOW_DUMP = 0xA1C1CD00   # dump start: 256 B around it
LV_PITCH = 3840               # 64 * 60, set at 0x60302b38
LV_SIZES = {"lcd": (720, 480), "evf": (1024, 768)}
LV_NAMES = ("L", "M", "N", "O")


def lv_uncached(value: int) -> int:
    """Uncached CPU alias of an img1 address as the controller holds it (bit 31 clear)."""
    value &= 0xFFFFFFFF
    if 0x20000000 <= value < 0x40000000:      # bus form, as fenykl reads it (0x3E.. -> 0xBE..)
        return value + 0x80000000
    if 0x60000000 <= value < 0x80000000:      # cached alias
        return value + 0x40000000
    if 0xA0000000 <= value < 0xC0000000:      # already uncached
        return value
    raise ValueError(f"0x{value:08x} is not a DRAM address; not dumping it")


def lv_commands(value: int, screen: str = "lcd") -> list[str]:
    w, h = LV_SIZES[screen]
    base = lv_uncached(value)
    total = h * LV_PITCH
    parts = 2 if screen == "lcd" else 4
    size = total // parts
    assert size * parts == total and size % LV_PITCH == 0
    cmds = [f"file memdump {LV_NAMES[i]} {base + i * size:x} {size}" for i in range(parts)]
    for c in cmds:
        assert len(c) <= 30, f"Command too long ({len(c)}): {c}"
    return cmds


def print_lv_probe() -> None:
    print("# 1. In live view, read the img1 address (one of these; mdump4 prints it, memdump saves it as C):")
    print(f"mdump4 {LV_SHADOW_ADDR:x} 16")
    print(f"file memdump C {LV_SHADOW_DUMP:x} 256")
    print("# 2. Then: python cc_profiles/osd_screenshot.py --lv-commands <first word printed>")
    print("#    (or --shadow <C file> once the card is in the PC), and dump the OSD as usual (--commands).")


def capture(host: str, screen: str, all_planes: bool) -> int:
    """One U_SHELL session (one TCP connection per power-on): read the img1 address with mdump4,
    dump the frame it points to, the address record C and the OSD. Read-only; uses ushell.py's guards."""
    import re
    import socket
    import sys
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import ushell

    def run(sock, cmd):
        return ushell.send_with_retry(sock, cmd, 4.0, 0.8)

    with socket.create_connection((host, 23), timeout=5.0) as s:
        s.setblocking(False)
        banner = ushell.recv_idle(s, first_wait=2.0, idle_wait=0.5, max_wait=4.0)
        if b"USR>" not in banner:
            s.sendall(b"\r\n")
            ushell.recv_idle(s, first_wait=3.0, idle_wait=0.5, max_wait=5.0)
        out = run(s, f"mdump4 {LV_SHADOW_ADDR:x} 16")
        m = re.search(r"a1c1cd14\W*\s+([0-9a-fA-F]{8})\b", out, re.IGNORECASE)
        run(s, f"file memdump C {LV_SHADOW_DUMP:x} 256")
        value = None
        if m:
            try:
                value = int(m.group(1), 16)
                lv_uncached(value)
            except ValueError as e:
                print(f"[mdump4 gave {m.group(1)}: {e}]")
                value = None
        if value is None:
            print("[no img1 address from mdump4: the frame needs a second session with --shadow C]")
        else:
            print(f"[img1 address 0x{value:08x}]")
            for c in lv_commands(value, screen):
                run(s, c)
        n = default_names()
        cmds = [f"file memdump {n['pal']} {PAL_DUMP_ADDR:x} {PAL_DUMP_LEN}",
                f"file memdump {n['state']} {STATE_DUMP_ADDR:x} {STATE_DUMP_LEN}"]
        keys = ["p2b0", "p2b1"] + (["p1b0", "p1b1", "p0b0", "p0b1"] if all_planes else [])
        planes = {"p2b0": (2, 0), "p2b1": (2, 1), "p1b0": (1, 0), "p1b1": (1, 1), "p0b0": (0, 0), "p0b1": (0, 1)}
        cmds += [f"file memdump {n[k]} {PLANE_ADDRS[planes[k]]:x} {PLANE_SIZE}" for k in keys]
        for c in cmds:
            run(s, c)
    return 0 if value is not None else 2


def shadow_value(path: Path) -> int:
    d = path.read_bytes()
    return struct.unpack_from("<I", d, LV_SHADOW_ADDR - LV_SHADOW_DUMP)[0]


def yuyv_to_rgba(buf: bytes, width: int, height: int, pitch: int = LV_PITCH, order: str = "yuyv") -> bytearray:
    """BT.601 full-range YCbCr 4:2:2 to RGBA. order: byte order of a 2-pixel group."""
    iy0, iu, iy1, iv = {"yuyv": (0, 1, 2, 3), "uyvy": (1, 0, 3, 2), "yvyu": (0, 3, 2, 1), "vyuy": (1, 2, 3, 0)}[order]
    clamp = bytes(min(255, max(0, i - 512)) for i in range(1280))   # index v + 512
    out = bytearray(width * height * 4)
    o = 0
    for y in range(height):
        row = buf[y * pitch : y * pitch + width * 2]
        if len(row) < width * 2:
            break
        for x in range(0, width * 2, 4):
            u = row[x + iu] - 128
            v = row[x + iv] - 128
            dr = (91881 * v) >> 16
            dg = (-22554 * u - 46802 * v) >> 16
            db = (116130 * u) >> 16
            for yy in (row[x + iy0], row[x + iy1]):
                out[o] = clamp[yy + dr + 512]
                out[o + 1] = clamp[yy + dg + 512]
                out[o + 2] = clamp[yy + db + 512]
                out[o + 3] = 255
                o += 4
    return out


def scale_nearest(rgba: bytes, w: int, h: int, nw: int, nh: int) -> bytearray:
    out = bytearray(nw * nh * 4)
    xs = [(x * w // nw) * 4 for x in range(nw)]
    o = 0
    for y in range(nh):
        r0 = (y * h // nh) * w * 4
        for sx in xs:
            out[o : o + 4] = rgba[r0 + sx : r0 + sx + 4]
            o += 4
    return out


def load_live_view(src_dir: Path, order: str) -> tuple[bytearray, int, int] | None:
    files = [src_dir / n for n in LV_NAMES if (src_dir / n).exists()]
    if not files:
        return None
    data = b"".join(f.read_bytes() for f in files)
    rows = len(data) // LV_PITCH
    screen = "lcd" if rows <= LV_SIZES["lcd"][1] else "evf"
    w, h = LV_SIZES[screen]
    h = min(h, rows)
    print(f"Live view: {', '.join(f.name for f in files)} = {len(data)} B -> {screen.upper()} {w}x{h} ({order})")
    return yuyv_to_rgba(data, w, h, order=order), w, h


def default_names(tag: str = "") -> dict[str, str]:
    """Return short 1-char SD filenames so every decimal-length U_SHELL command stays <= 30 chars.

    E-M5 II `file memdump` parses length in DECIMAL (537600 = 896*600, 2048 = 0x800).
    With a 1-char filename, `file memdump 2 bfcec800 537600` is exactly 30 chars.
    For multi-shot captures (--tag 0..9 / A..Z), Plane 2 uses `<tag>` (buf0) and
    lowercase/alt or paired 1-char names; use `--p2-only` (default) for fast ~2s wheel grabs.
    """
    if len(tag) > 1:
        raise ValueError("--tag must be empty or a single character")
    if tag:
        # 1-char filenames for fast Plane 2 double-buffer grabs (buf0 = tag, buf1 = next ASCII or pair)
        return {
            "pal": "P",
            "state": "S",
            "p2b0": tag,
            "p2b1": f"{tag}_",
            "p1b0": "4",
            "p1b1": "5",
            "p0b0": "6",
            "p0b1": "7",
        }
    return {
        "pal": "P",
        "state": "S",
        "p2b0": "2",
        "p2b1": "3",
        "p1b0": "4",
        "p1b1": "5",
        "p0b0": "6",
        "p0b1": "7",
    }


def print_commands(tag: str = "", all_planes: bool = False) -> None:
    n = default_names(tag)
    cmds = [
        f"file memdump {n['pal']} {PAL_DUMP_ADDR:x} {PAL_DUMP_LEN}",
        f"file memdump {n['state']} {STATE_DUMP_ADDR:x} {STATE_DUMP_LEN}",
        f"file memdump {n['p2b0']} {PLANE_ADDRS[(2, 0)]:x} {PLANE_SIZE}",
        f"file memdump {n['p2b1']} {PLANE_ADDRS[(2, 1)]:x} {PLANE_SIZE}",
    ]
    if all_planes:
        cmds += [
            f"file memdump {n['p1b0']} {PLANE_ADDRS[(1, 0)]:x} {PLANE_SIZE}",
            f"file memdump {n['p1b1']} {PLANE_ADDRS[(1, 1)]:x} {PLANE_SIZE}",
            f"file memdump {n['p0b0']} {PLANE_ADDRS[(0, 0)]:x} {PLANE_SIZE}",
            f"file memdump {n['p0b1']} {PLANE_ADDRS[(0, 1)]:x} {PLANE_SIZE}",
        ]
    print("# Read-only E-M5 II 4.1 OSD screenshot dump commands (decimal lengths, <= 30 chars):")
    for c in cmds:
        assert len(c) <= 30, f"Command too long ({len(c)}): {c}"
        print(c)
    print(f"\n# Max command length: {max(len(c) for c in cmds)} chars")


def write_png_rgba(path: Path, width: int, height: int, rgba: bytes) -> None:
    """Write an 8-bit RGBA PNG using only the Python standard library."""
    def chunk(ctype: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(ctype + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + ctype + data + struct.pack(">I", crc)

    stride = width * 4
    raw = bytearray()
    for y in range(height):
        raw.append(0)  # filter type None
        raw.extend(rgba[y * stride : (y + 1) * stride])

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(bytes(raw), 6))
        + chunk(b"IEND", b"")
    )
    path.write_bytes(png)


def decode_palette(pal_dump: bytes, plane: int) -> list[tuple[int, int, int, int]]:
    off, count = PAL_OFFSETS[plane]
    out = []
    for i in range(count):
        if off + i * 4 + 4 > len(pal_dump):
            out.append((255, 0, 255, 0 if i in (0, count - 1) else 255))
            continue
        r, g, b, a5 = pal_dump[off + i * 4 : off + i * 4 + 4]
        # TruePic VII OSD alpha is 5-bit (0..31, or 32 from resetTrans): 0 = transparent, >=31 = opaque.
        # Clear index is 0xFF (255) on Plane 2 and 0x1F (31) on Planes 0/1 (also a5 == 0).
        a = 0 if (i == 0 or i == count - 1 or a5 == 0) else min(255, round(a5 * 255 / 31))
        out.append((r, g, b, a))
    return out


def render_plane(buf: bytes, pal: list[tuple[int, int, int, int]], width: int = WIDTH) -> tuple[bytearray, int, int]:
    rows = min(HEIGHT, len(buf) // PITCH)
    rgba = bytearray(width * rows * 4)
    n_vis = 0
    max_idx = len(pal) - 1
    out_i = 0
    for y in range(rows):
        row = buf[y * PITCH : y * PITCH + width]
        for idx in row:
            r, g, b, a = pal[idx] if idx <= max_idx else (255, 0, 255, 255)
            rgba[out_i] = r
            rgba[out_i + 1] = g
            rgba[out_i + 2] = b
            rgba[out_i + 3] = a
            if a:
                n_vis += 1
            out_i += 4
    return rgba, n_vis, rows


def alpha_over(dst: bytearray, src: bytearray) -> None:
    """Porter-Duff src-over-dst compositing in place (8-bit RGBA)."""
    for i in range(0, len(dst), 4):
        sa = src[i + 3]
        if sa == 0:
            continue
        if sa == 255:
            dst[i : i + 4] = src[i : i + 4]
            continue
        da = dst[i + 3]
        inv_sa = 255 - sa
        out_a = sa + (da * inv_sa + 127) // 255
        if out_a == 0:
            continue
        dst[i] = (src[i] * sa + dst[i] * da * inv_sa // 255 + out_a // 2) // out_a
        dst[i + 1] = (src[i + 1] * sa + dst[i + 1] * da * inv_sa // 255 + out_a // 2) // out_a
        dst[i + 2] = (src[i + 2] * sa + dst[i + 2] * da * inv_sa // 255 + out_a // 2) // out_a
        dst[i + 3] = out_a


def load_background(bg_path: Path, width: int, height: int) -> bytearray:
    from PIL import Image, ImageOps  # optional; only needed when --bg is given

    im = Image.open(bg_path).convert("RGBA")
    im = ImageOps.fit(im, (width, height), method=Image.Resampling.LANCZOS)
    return bytearray(im.tobytes())


def decode_dumps(
    src_dir: Path,
    out_dir: Path,
    tag: str = "",
    bg_path: Path | None = None,
    buf_override: int | None = None,
    z_order: tuple[int, ...] = (1, 2, 0),
    full_pitch: bool = False,
    yuv_order: str = "yuyv",
) -> None:
    n = default_names(tag)
    out_dir.mkdir(parents=True, exist_ok=True)
    pal_dump = (src_dir / n["pal"]).read_bytes()
    state_path = src_dir / n["state"]
    if state_path.exists():
        state_dump = state_path.read_bytes()
        front_idx = state_dump[0x5C] & 1
        hide_mask = struct.unpack_from("<H", state_dump, 0x78)[0]
    else:
        front_idx = 0
        hide_mask = 0

    print(f"GPI state: front_buf={front_idx}, hide_mask=0x{hide_mask:04x}")
    # Print VRAM_INFO table from 0x618c56a4 (+0xa4)
    for slot in range(6):
        pdata, pid, w, h = struct.unpack_from("<IIHH", pal_dump, 0xA4 + slot * 16)
        print(f"  VRAM_INFO[{slot}]: pData=0x{pdata:08x} plane={pid} {w}x{h}")

    width = PITCH if full_pitch else WIDTH
    selected_buf = front_idx if buf_override is None else buf_override

    plane_rgba: dict[int, bytearray] = {}
    out_h = HEIGHT
    for plane in (0, 1, 2):
        pal = decode_palette(pal_dump, plane)
        opaque_colors = sum(1 for _, _, _, a in pal if a > 0)
        key = f"p{plane}b{selected_buf}"
        alt_key = f"p{plane}b{selected_buf ^ 1}"
        f = src_dir / n[key]
        if not f.exists():
            print(f"  Plane {plane} (buf {selected_buf}): file {f.name} not found, skipping")
            continue
        buf = f.read_bytes()
        rgba, n_vis, rows = render_plane(buf, pal, width=width)
        out_h = min(out_h, rows)
        # Also inspect alternate buffer in case the screen just flipped
        f_alt = src_dir / n[alt_key]
        alt_vis = -1
        if f_alt.exists():
            alt_rgba, alt_vis, alt_rows = render_plane(f_alt.read_bytes(), pal, width=width)
            write_png_rgba(out_dir / f"plane{plane}_buf{selected_buf ^ 1}.png", width, alt_rows, alt_rgba)
        hidden = bool(hide_mask & HIDE_BIT[plane])
        print(
            f"  Plane {plane} (buf {selected_buf}, hidden={hidden}, pal_colors={opaque_colors}, {width}x{rows}): "
            f"visible_px={n_vis} (other_buf={alt_vis})"
        )
        write_png_rgba(out_dir / f"plane{plane}_buf{selected_buf}.png", width, rows, rgba)
        if not hidden and n_vis > 0:
            plane_rgba[plane] = rgba

    comp = bytearray(width * out_h * 4)
    for plane in z_order:
        if plane in plane_rgba:
            alpha_over(comp, plane_rgba[plane][: len(comp)])
    write_png_rgba(out_dir / "osd_overlay.png", width, out_h, comp)

    black = bytearray([0, 0, 0, 255] * (width * out_h))
    alpha_over(black, comp)
    write_png_rgba(out_dir / "osd_black.png", width, out_h, black)

    if bg_path is not None:
        bg = load_background(bg_path, width, out_h)
        alpha_over(bg, comp)
        write_png_rgba(out_dir / "osd_composite.png", width, out_h, bg)

    lv = load_live_view(src_dir, yuv_order)
    if lv is not None:
        lv_rgba, lw, lh = lv
        write_png_rgba(out_dir / "live_view.png", lw, lh, lv_rgba)
        # The OSD canvas and the img1 window both cover the whole panel (to be checked on the camera).
        if not plane_rgba:
            out_h = HEIGHT
            comp = bytearray(width * out_h * 4)
        under = scale_nearest(lv_rgba, lw, lh, width, out_h)
        alpha_over(under, comp)
        write_png_rgba(out_dir / "screenshot.png", width, out_h, under)

    print(f"Wrote PNGs to {out_dir}")


def main() -> None:
    ap = argparse.ArgumentParser(description="E-M5 II 4.1 OSD VRAM screenshot decoder")
    ap.add_argument("--commands", action="store_true", help="Print U_SHELL file memdump commands")
    ap.add_argument("--tag", default="", help="Optional 1-char filename prefix (e.g. A, B) for multiple captures")
    ap.add_argument("--src", type=Path, help="Directory containing dumped files (e.g. D:\\)")
    ap.add_argument("--out", type=Path, default=Path("osd_shots"), help="Output directory for PNGs")
    ap.add_argument("--bg", type=Path, help="Optional background JPEG/PNG to composite the OSD over")
    ap.add_argument("--buf", type=int, choices=(0, 1), help="Override double-buffer index (0 or 1)")
    ap.add_argument("--z-order", default="1,2,0", help="Bottom-to-top plane composite order (default: 1,2,0)")
    ap.add_argument("--full-pitch", action="store_true", help="Export full 896x600 pitch instead of 800x600")
    ap.add_argument("--lv-probe", action="store_true", help="Print the commands that read the live-view address")
    ap.add_argument("--lv-commands", metavar="VALUE", help="Print the live-view dump commands for this img1 address (hex)")
    ap.add_argument("--shadow", type=Path, help="Dumped C file (256 B at a1c1cd00): print its img1 address and commands")
    ap.add_argument("--evf", action="store_true", help="Live view on the EVF (1024x768) instead of the LCD (720x480)")
    ap.add_argument("--yuv-order", default="yuyv", choices=("yuyv", "uyvy", "yvyu", "vyuy"),
                    help="Byte order of the live-view pixels (default yuyv)")
    ap.add_argument("--capture", metavar="HOST", nargs="?", const="192.168.0.10",
                    help="One Wi-Fi session: live-view address, frame, OSD (read-only dumps to the card)")
    ap.add_argument("--all-planes", action="store_true", help="With --capture: dump all six OSD buffers")
    args = ap.parse_args()

    if args.capture:
        raise SystemExit(capture(args.capture, "evf" if args.evf else "lcd", args.all_planes))
    if args.lv_probe:
        print_lv_probe()
        return
    if args.lv_commands or args.shadow:
        value = int(args.lv_commands, 16) if args.lv_commands else shadow_value(args.shadow)
        print(f"# img1 address 0x{value:08x} -> uncached 0x{lv_uncached(value):08x}")
        for c in lv_commands(value, "evf" if args.evf else "lcd"):
            print(c)
        return
    if args.commands:
        print_commands(args.tag)
        return
    if not args.src:
        ap.error("Provide --commands or --src <dir>")
    z_order = tuple(int(x) for x in args.z_order.split(","))
    decode_dumps(
        args.src,
        args.out,
        tag=args.tag,
        bg_path=args.bg,
        buf_override=args.buf,
        z_order=z_order,
        full_pitch=args.full_pitch,
        yuv_order=args.yuv_order,
    )


if __name__ == "__main__":
    main()

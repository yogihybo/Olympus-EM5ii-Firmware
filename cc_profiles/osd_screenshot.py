#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Decode live Olympus E-M5 Mark II (fw 4.1) OSD framebuffer dumps to PNG.

All 6 OSD VRAM buffers (3 planes x 2 double-buffers, 8-bpp indexed, 896x600
pitch, 720x480 shown 1:1 on the LCD) live at fixed uncached SDRAM addresses on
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
the LCD (the 4:3 picture with 40-px black bars), 1024 x 768 in the EVF. The camera double-buffers
it at fixed addresses, found by a memory scan (2026-12-06; the same address as fenykl's E-M10 II):
  frame A 0xbe47d3c0, B 0xbe871bc0, C 0xbec663c0 (1080 rows of 3,840 B apart; C is used on the
  Color Creator screen, empty in plain live view)
  a. One Wi-Fi session, the frames and the OSD:  --capture   (EVF: --capture --evf, frame A only)
  b. Decode with --src as below; L, M (A), N, O (B) and Q, R (C) are picked up automatically and
     give live_view.png and screenshot.png (and _b, _c versions).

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
WIDTH = 720          # on the LCD the OSD is 720 x 480 at 1:1 with the live view (all drawn pixels lie inside;
HEIGHT = 480         # camera 2026-12-06): the 896-wide buffers' first 720 x 480
PLANE_SIZE = PITCH * 600     # 537,600 = 0x83400: the whole buffer (600 rows; 480 are shown)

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

# Live view (img1) on E-M5 II 4.1: double-buffered at fixed addresses (memory scan, 2026-12-06)
LV_FRAMES = (0xBE47D3C0, 0xBE871BC0, 0xBEC663C0)   # frames A, B, C (1080 * 3840 apart)
LV_PITCH = 3840                        # 64 * 60, set at 0x60302b38
LV_SIZES = {"lcd": (720, 480), "evf": (1024, 768)}
LV_NAMES = ("L", "M", "N", "O", "Q", "R")
# Display driver state (RAM, read with memdump; the controller's registers are never read):
#   J = 0xa1c1cd00: +0x08 layer-enable copy (0x20 img1, 0x10 img2, 0x08 img3, 0x07 OSD; 0x27 in live view)
#   K = 0xa1c1ab00: +0x50/+0x54/+0x58 img1/img2/img3 address copies (0x602fd1f8; img3 also 0x602fec98)
LAYER_DUMPS = (("J", 0xA1C1CD00, 256), ("K", 0xA1C1AB00, 256))


def print_layer_state(src_dir: Path) -> None:
    j, k = src_dir / "J", src_dir / "K"
    if j.exists():
        en = struct.unpack_from("<I", j.read_bytes(), 0x08)[0]
        names = [n for bit, n in ((0x20, "img1"), (0x10, "img2"), (0x08, "img3"), (0x04, "osd"),
                                  (0x02, "osd"), (0x01, "osd")) if en & bit]
        print(f"Layers on (0xa1c1cd08 = 0x{en:02x}): {', '.join(names)}")
    if k.exists():
        kb = k.read_bytes()
        a1, a2, a3 = struct.unpack_from("<III", kb, 0x50)
        print(f"Layer addresses: img1 0x{a1:08x}, img2 0x{a2:08x}, img3 0x{a3:08x}")
        w = struct.unpack_from("<8I", kb, 0x60)
        print("Driver words 0xa1c1ab60..7c:", " ".join(f"{x:08x}" for x in w),
              "| OSD buffers:", " ".join(f"{n}=0x{a:08x}" for (n, a) in PLANE_ADDRS.items()))


def lv_commands(screen: str = "lcd") -> list[str]:
    """LCD: frames A, B, C as L+M, N+O, Q+R. EVF: frame A as L..O (each command <= 30 chars)."""
    w, h = LV_SIZES[screen]
    total = h * LV_PITCH
    if screen == "lcd":
        size = total // 2
        cmds = [f"file memdump {LV_NAMES[2 * k + i]} {LV_FRAMES[k] + i * size:x} {size}"
                for k in range(3) for i in range(2)]
    else:
        size = total // 4
        cmds = [f"file memdump {LV_NAMES[i]} {LV_FRAMES[0] + i * size:x} {size}" for i in range(4)]
    assert size % LV_PITCH == 0
    for c in cmds:
        assert len(c) <= 30, f"Command too long ({len(c)}): {c}"
    return cmds


def capture(host: str, screen: str, all_planes: bool) -> int:
    """One U_SHELL session (one TCP connection per power-on): the live-view frames, then the OSD.
    Read-only dumps to the card; uses ushell.py's guards and retries."""
    import socket
    import sys
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import ushell

    n = default_names()
    planes = {"p2b0": (2, 0), "p2b1": (2, 1), "p1b0": (1, 0), "p1b1": (1, 1), "p0b0": (0, 0), "p0b1": (0, 1)}
    keys = ["p2b0", "p2b1"] + (["p1b0", "p1b1", "p0b0", "p0b1"] if all_planes else [])
    # the small state blocks first, with many retries (the card answers "busy" at times), then the buffers
    small = [f"file memdump {nm} {a:x} {ln}" for nm, a, ln in LAYER_DUMPS] + [
        f"file memdump {n['pal']} {PAL_DUMP_ADDR:x} {PAL_DUMP_LEN}",
        f"file memdump {n['state']} {STATE_DUMP_ADDR:x} {STATE_DUMP_LEN}"]
    cmds = small + lv_commands(screen) + [f"file memdump {n[k]} {PLANE_ADDRS[planes[k]]:x} {PLANE_SIZE}" for k in keys]
    ok = 0
    with socket.create_connection((host, 23), timeout=5.0) as s:
        s.setblocking(False)
        banner = ushell.recv_idle(s, first_wait=2.0, idle_wait=0.5, max_wait=4.0)
        if b"USR>" not in banner:
            s.sendall(b"\r\n")
            ushell.recv_idle(s, first_wait=3.0, idle_wait=0.5, max_wait=5.0)
        for c in cmds:
            ok += "status = 0x0000" in ushell.send_with_retry(s, c, 8.0, 2.0, retries=25 if c in small else 10)
    print(f"[{ok}/{len(cmds)} dumps written]")
    return 0 if ok == len(cmds) else 2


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


def load_live_view(src_dir: Path, order: str) -> list[tuple[str, bytearray, int, int]]:
    """Frames in src_dir: LCD halves (921,600 B) pair up as L+M (A), N+O (B), Q+R (C); EVF quarters
    (737,280 B) make one frame L..O."""
    files = {nm: (src_dir / nm).read_bytes() for nm in LV_NAMES if (src_dir / nm).exists()}
    lcd_half = LV_SIZES["lcd"][1] * LV_PITCH // 2
    evf_quarter = LV_SIZES["evf"][1] * LV_PITCH // 4
    frames = []
    if files and all(len(files.get(nm, b"")) == evf_quarter for nm in LV_NAMES[:4]):
        frames.append(("", b"".join(files[nm] for nm in LV_NAMES[:4]), "evf"))
    else:
        for tag, (a, b) in (("", ("L", "M")), ("_b", ("N", "O")), ("_c", ("Q", "R"))):
            if len(files.get(a, b"")) == lcd_half and len(files.get(b, b"")) == lcd_half:
                frames.append((tag, files[a] + files[b], "lcd"))
    out = []
    for tag, data, screen in frames:
        w, h = LV_SIZES[screen]
        print(f"Live view{tag or ''}: {len(data)} B -> {screen.upper()} {w}x{h} ({order})")
        out.append((tag, yuyv_to_rgba(data, w, h, order=order), w, h))
    return out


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
    if plane == 0:   # 64 entries: 32..63 follow at +0x635, opaque (the battery and Wi-Fi icons; camera 2026-12-06)
        for i in range(32):
            o = off + count * 4 + i * 4
            r, g, b = pal_dump[o:o + 3] if o + 3 <= len(pal_dump) else (255, 0, 255)
            out.append((r, g, b, 255))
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

    print_layer_state(src_dir)
    frames = load_live_view(src_dir, yuv_order)
    if frames and not plane_rgba:
        out_h = HEIGHT
        comp = bytearray(width * out_h * 4)
    for tag, lv_rgba, lw, lh in frames:
        write_png_rgba(out_dir / f"live_view{tag}.png", lw, lh, lv_rgba)
        # The OSD canvas and the img1 window both cover the whole panel (they line up on the LCD).
        under = scale_nearest(lv_rgba, lw, lh, width, out_h)
        alpha_over(under, comp)
        write_png_rgba(out_dir / f"screenshot{tag}.png", width, out_h, under)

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
    ap.add_argument("--full-pitch", action="store_true", help="Export the full 896-wide pitch instead of 720")
    ap.add_argument("--lv-commands", action="store_true", help="Print the live-view frame dump commands")
    ap.add_argument("--evf", action="store_true", help="Live view on the EVF (1024x768) instead of the LCD (720x480)")
    ap.add_argument("--yuv-order", default="yuyv", choices=("yuyv", "uyvy", "yvyu", "vyuy"),
                    help="Byte order of the live-view pixels (default yuyv)")
    ap.add_argument("--capture", metavar="HOST", nargs="?", const="192.168.0.10",
                    help="One Wi-Fi session: live-view frames and OSD (read-only dumps to the card)")
    ap.add_argument("--main-plane-only", action="store_true",
                    help="With --capture: dump only OSD plane 2 (default: all three planes, e.g. the colour wheel ring)")
    args = ap.parse_args()

    if args.capture:
        raise SystemExit(capture(args.capture, "evf" if args.evf else "lcd", not args.main_plane_only))
    if args.lv_commands:
        for c in lv_commands("evf" if args.evf else "lcd"):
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

# 30 — GUI elements of the E-M5 II 4.1: screen, panels, widgets and images

Reference for drawing on the live-view screen (the focus / DoF HUD, notes/29; battery %, notes/25 §I). Addresses
are E-M5 II 4.1, base `0x60021020`; `0xa…` addresses are uncached RAM aliases. Static facts come from the decoded
main image; "camera" facts from read-only `file memdump` sessions (2026-12-08). The GUI is Genifa (`GScreen`,
`GPanel`, `GControl`, `GLabel`…); fenykl (atx/fenykl, E-M10 II 1.4) uses the same framework, notes/29 §7.

**Olympus artwork is not in this repository.** The image contact sheets are made locally from your own RAM dumps
by [`tools/gui_sheets.py`](../tools/gui_sheets.py) into `firmware/gui_catalog/` (gitignored). The repository keeps
only metadata: [`data/gui_images.csv`](data/gui_images.csv) (ID, size, addresses) and
[`data/panel10_children.csv`](data/panel10_children.csv) (the live-view panel's widgets).

## 1. Screen and panels

| What | Where | Notes |
|---|---|---|
| `GScreen` (the GUI app) | `GetGScreen` `0x60bdc5f1` → `0x619bf8dc` (camera), vtable `0x60df6408` | fenykl's `FW_GUI_APP` |
| current panel | **`GScreen + 412`** (`0x19C`); getter = vtable +536 `0x60bb6998` (`mov (412,a0),a0`) | Panel 10 `0x619ce6bc` in live view (camera) |
| root container | `GScreen + 2080`, vtable `0x60df77b4`; vtable +540 returns it | does **not** list Panel 10 |
| active panel ID | u16 `0x615f7be0` (10 = live-view shooting) | |
| app message handler | GScreen vtable +`0x198` (word `0x60df65a0` = `0x60be2243`) | fenykl replaces this slot |
| Panel 10 (live-view shooting) | class `0x600a`, vtable `0x60eb5ba0`, ID 11 (u16 at +6), parent at +0x14 | ctor `0x60c331ac` (factory `0x60bdce33`) |
| Panel 10 slots (fenykl's hooks) | create +`0x1A8` (word `0x60eb5d48` = `0x60c33267`, builds the 153 children), destroy +`0x98` (`0x60eb5c38` = `0x60beb7bc`), attach +`0x94` (`0x60bea860`) | |
| Panel 10 children | 153 descriptor pointers at `0x601eb608` | table in `data/panel10_children.csv` |
| GUI event loop filter | `call 0x60cec1d1,[d2,a2,a3],168` at **`0x60bb43dc`**; live-view tick **`0xf001`** ≈ 6.6 Hz (camera, EVP2) | our HUD hook; the whole key path is notes/42 |

Panel 10's children by class: 118 image items (`0x8003`), 17 digit widgets (`0x8013`), 9 groups (`0x105`),
6 labels (`0x8010`), 2 containers (`0xc001`).

## 2. Widget framework

| Call | Address | Arguments |
|---|---|---|
| `CreateInstance` | `0x60bdc608` | d0 = class, d1 = parent panel, a1 = descriptor → a0 = widget (`call …,[d2,a2,a3],24`) |
| `GPanel::AddChild` | `0x60bb9761` | a0 = panel, a1 = widget (`[a2],8`) |
| `GControl::OnCreate` (vtable +0x94) | `0x60bbb0c3` | a0 = widget, a1 = panel |
| `GPanel::GetChild` | `0x60bb9838` | a0 = container, d0 = ID → a0 (walks the child list, vtable +440; compares `GetID` = u16 at +6) |
| `SetVisible` | `0x60cd8f7c` | a0 = widget (0 ignored), d0 = 0 / 1 (`[d2,d3,a2],16`) |
| Invalidate (vtable +168) | `0x60bbb834` (labels, images); Panel 10 `0x60bb50e5` | a0, d0 = 1, a1 = rect or 0 |

Widget object: +0 vtable, +4 class (u16) and ID (u16), +8 x / y, +0xC w / h, +0x14 parent, +0x18 key pointer
(from the descriptor's +0x0C), class fields from +0x80.

**IDs:** stock Panel 10 uses IDs up to 251 (251 is a stock digit widget); new widgets need free IDs (our HUD: 496–501).

### 2.1 Label (`GLabel`, class `0x8010`)

Vtable `0x60dfa594`, object 176 B. **Set text `0x60bf4071`** (a0, a1 = UTF-16; `[d2,d3,a2,a3],24`; returns at once if
the text equals `*(widget + 0x9c)`; splits lines on `\n`). Descriptor 92 B (stock example `0x60eb578c`, ID 228):

| Offset | Meaning |
|---|---|
| +0 / +2 | class `0x8010`, ID |
| +4 | rect table pointer: 2 × `{s16 x, y, w, h}` (every stock Panel 10 label has exactly 2) |
| +8 | flags (9) |
| +0x0C | key pointer (8 zero bytes, one per widget) |
| +0x10 | OSD plane (2) |
| **+0x14** | string id (corrected, notes/51; it is not a background colour: 194 is a text) |
| **+0x34 / +0x38** | **fill**: 0 = filled, 0xffff = none / its palette colour |
| +0x18 / +0x1C / +0x20 | text colour (22 white, 25 light grey), 15, 15 |
| +0x24 / +0x25 | horizontal (0 left, 1 centre, 2 right) / vertical alignment |
| +0x30 | font: **1 in every one of 1,599 stock label descriptors** (one UI font, one size) |
| +0x3C | outline on (1) |
| +0x3E | extra line spacing (px) |

Camera: a label added to Panel 10 after it is built draws, but **old text is not erased** when the text changes
(RAM tests 3–4, notes/29 §5–6), even with background 194.

### 2.2 Digit widget (class `0x8013`)

Vtable `0x60df883c`. Used for shutter speed (ID 43), aperture (45), exposure compensation (46), time (92), frames
left (93) and others (210–251). Draws its text with the **factory live-view digit images**; the GUI redraws and
erases it cleanly (camera, RAM test 6). **SetText = vtable +0x240, `0x60bef5d0`** (a0 = widget, a1 = UTF-16; returns
if unchanged; the string pointer lives at +132). Characters: digits, `.`, `:`, `+`, `-` (and the "F" of apertures);
**letters it has no glyph for are drawn as solid boxes** (camera: "m", "cm", "mm"). Descriptor 24 B:

| Offset | Value (shutter-speed example `0x60eb2c48`) |
|---|---|
| +0 / +2 | class `0x8013`, ID |
| +4 | rect table pointer (2 rects) |
| +8 | 1 |
| +0x0C | key pointer |
| +0x10 / +0x12 | plane 2, 0 |
| +0x14 | style: `0x27` live-view digits (shutter, aperture, EV), `0x0e` / `0x0f` smaller (time, frames left) |
| +0x16 | alignment / kind: 5 shutter, 4 aperture, `0x0a` EV, 8 / 4 time and frames |

### 2.3 Image item (class `0x8003`)

Vtable `0x60df8abc`. Shows one image from a list. Fields: +130 mode (u8), **+131 count**, **+132 current index**,
+136 list pointer, +140 per-entry buffer, **+172 + 4·i: per-entry image record pointer** (if non-zero it is used
instead of looking the ID up: fenykl's "set handle"). Methods: **SetIndex** vtable +0x274 `0x60bf05cb` (a0, d0 < count),
SetList +0x254 `0x60befdac` (a1), SetCount +0x244 `0x60befd20`, SetMode +0x23C `0x60befcd8`; image update
`0x60bf088a` (entry = list + 16·index; image ID at entry +12; ID 0 → entry[0] background).

Descriptor 88 B (= fenykl's ISO record; e.g. "ISO-A" label ID 159 `0x60eb3528`, ISO value ID 161 `0x60eb35d8`):
+0x34 mode (2), **+0x35 count**, **+0x38 list pointer**: per image 8 × u16 `{bg 0xFFFF, 0, 7, 0, 7, 0, image ID, 0}`
(16 B), +0x3C extra. ISO value ID 161 lists 25 whole images (1210, 1211, …, one per ISO value).

## 3. Images

**Image table:** pointer at `0x615f553c` (RAM) → **`0xa2cc2e58`** (camera); `lookup(id)` = `0x60bc57a3` returns
`table + 4·id`; each entry points to a record. The records and bitmaps live in RAM at `0xa24e0000..0xa3000000`
(camera, 2026-12-08). **1,924 images decode, IDs 1..4281** (`data/gui_images.csv`).

**Record (20 B):** `{u16 type 0x0E, u16 w, u16 h, u16 bpp 8, u32 0, u32 size, u32 bitmap}`. **Bitmap:** u32 header
(bits 0–11 h-1, 12–23 w-1, 24–31 format `0x03`) then 10-bit codes, six per little-endian u64; code = colour << 2 |
(run - 1), colour = OSD palette index (0 transparent), run 1–4, never across a row. Same format and record as
fenykl's E-M10 II (`hud_rle.c`). Decoder: [`cc_profiles/gui_images.py`](../cc_profiles/gui_images.py).

### 3.1 What the image IDs hold (from the contact sheets)

| IDs | Contents |
|---|---|
| 46–103 | drive / IS / Fn / My icons, small arrows |
| 127–148, 639–726, 820–856, 870–871 | large coloured digits (yellow, green, orange), "x" |
| 152–248, 561–600, 803–910, 1147–1195, 2461–2545, 2328–2364 | SD, ART 1–15 badges, scene and iAUTO icons, mode letters P / A / S / M |
| **289–328** | **"ISO / <value>" two-line labels; 310 = "ISO / AUTO" (50×38)**, 2178–2197 the same at another size |
| 342–354, 1196–1220, 1226, 1608–1610, 2198–2206, 2381–2400 | flash modes, flash compensation "⚡±n.n", "⚡1/n" |
| 359–366, 626–634, 1917–1926, 2093–2105 | S-IS / M-IS / IS modes |
| 367–388, 2207–2217 | white balance |
| 395–408, 2262–2266, 3327–3331 | metering and AF modes (C-AF, S-AF, MF) |
| 434–479, 2079–2082, 2733–3606 | image quality, movie sizes and frame rates (FHD / HD / 4K, 60p … 24p) |
| 502–517, 605, 677–678, 1475, 1907–1908, 1980–1982, 2017–2022, 3598 | drive and self-timer |
| 586–739, 909–1049, 1061, 1143–1146, 1257–1262, 3468–3548 | On / Off switch buttons and touch buttons |
| 860–869, 1482–1485, 2437, 3599 | large pictograms (camera, card, printer, palette, music, clapperboard) |
| 916–1041, 1059–1092 | small digits, "mm" (1017–1020, 1060), "TEST" |
| 1043–1053, 1964–1972, 3539, 3544 | BULB, TIME, LIVE BULB, LIVE TIME, LIVE COMP |
| **1105–1132, 1871** | **live-view digits (13×22): 1120 "-", 1121–1129 "1"–"9", 1130 "0", 1131 ":", 1132 "+"; 1871 "."** (fenykl's same IDs) |
| 1133–1142, 4155–4261 | tone curves (Color Creator / curve screens) |
| 1221–1235, 2449–2452 | My1–My4, BKT, FP, RC, HP |
| **1236–1254** | **"ISO-A / <value>" (bold, as shown in live view)**, 1932 "ISO LOW", 1986 "ISO-A LOW" |
| 1394–1404 | "[n]" counters |
| 1411–1442 | IS / level arrows, Wi-Fi, INFO |
| 1417–1432, 1819–1898, 3622–3632 | exposure / level gauges (horizontal and vertical bars) |
| 1605–1888, 2026–2086, 2144–2149, 3514–3536, 3645–3775, 4025–4099 | small and medium digits in several colours, `+ - . : "` and "F" |
| 1611–1727 | battery icons and bars, AEL/AFL, HDR |
| 2287–2320 | RGB, sRGB / Adobe, face / eye detection, flash RC groups, "ch", LO / MID / HI |
| 2555–2663 | small grey "ISO", "ISO-A", "AUTO" and ISO values 200–25600, B-Fn / L-Fn |
| 2917–2963 | large thin capitals K … S |
| 2997–3480 | "NONE", AF target frames and grids (green), dotted AF point patterns |
| **3679–3681** | **"TC", "NDF", "DF"** (small outlined capitals); 3525 / 2324 / 1060 "mm" |
| 3683–3707 | progress rings |
| 3889–3994 | AF frame corners and grids (large) |
| 4107–4128 | "±", "+", "-", REC |
| 4139–4149 | S-OVF, FHD / 4K, PC |
| 4214–4219, 4262, 4270 | "Highlight", "Shadow", "Midtone", "Color", "Vivid" (Color Creator labels) |
| 4154 | histogram (256×64) |

**Letters available as factory images:** small outlined capitals T, C, N, D, F (3679–3681), "ISO", "AUTO", "mm".
**Not available:** a single "m", "cm", "km", a lowercase "o", an infinity sign.

## 4. Drawing on the live-view screen: what works

| Approach | Result on the camera (notes/29) |
|---|---|
| Label added to Panel 10 after it is built, text changed | drawn; **old text not erased** (also with background 194 and a panel invalidate) |
| Digit widget (`0x8013`) added after the panel is built | **factory digits, clean redraw** (RAM test 6) |
| Image item with our own record in its +172 slot | not yet tried: fenykl's method (it creates the item in Panel 10's create slot) |

## 5. The UI font and fenykl-style live-view letters

The update file's **block 1 (kind `0x101`, flash `0x41760000`) is the GUI "lang" block**, laid out as fenykl's
`py/fenykl/assets.py` describes for the E-M10 II: 70 directory entries of `{u32 flash address, u32 size}`;
entry `0x00` = common resource (RAM `0xA24E2C00`: the image records of §3), `0x01..0x22` strings per language,
**`0x23..0x44` fonts per language (RAM `0xA3122C00`)**, `0x45` image slot. Font resource: +4 → list of 16-B records
`{font_id, key, sets, index}` (ended by `0x93`); pages = `sets[index]`; glyphs = `pages[c >> 8]`; glyph `c & 0xFF` =
8 B, bitmap pointer at +4; bitmap = header `{h-1, w-1, fmt 0x09}` + bytes (colour bits 7..6, run-1 bits 5..0). Each
Latin-language font has one UI font (e.g. dir `0x23`: id 135, key 24; "F" is 12×32); CJK fonts (`0x24`, `0x25`,
`0x33`, `0x34`, `0x42`) have no Latin glyphs. [`cc_profiles/gui_font.py`](../cc_profiles/gui_font.py) extracts them
from your official file.

fenykl has **no pre-made letter or icon images** (only its settings-tab icon); its live-view letters are the UI font
processed at run time (`sdk/lib/hud.c`, MIT). [`cc_profiles/lv_text.py`](../cc_profiles/lv_text.py) does the same
offline: glyph scaled 2/3 (3×3 box on a 2× grid, `(sum + 4) / 9`, nothing when `sum <= 9`), bold (ink also to the
right), outline 16 / 17 / 18, ink 4 / 5 / 6, digits from the factory images 1120–1132 / 1871, 22 px high like the
factory digits. The factory images use exactly these indices (digit 1121: 4, 5, 6, 16, 17, 18). Rendered labels
("FD", "DoF", "mm", "cm", "m", "km", "inf") are derived from Olympus glyphs: they are generated locally and, like the
PEN-F copies, would be built from the user's own firmware file, never shipped.

# Note 29 — Live-View Display Architecture & Stacked Focus / DoF HUD (`hud_dof.s`)

**Body:** E-M5 Mark II (`0x1180`), firmware 4.1.
**Status:** Optical & GUI event probes (`O1..O4`, `EVP2`) verified on camera; stacked `FD` / `DoF` HUD overlay (`cc_profiles/hud_dof.s`) assembled onto `L6h` and verified **9/9** in `om-emu` (`cc_profiles/verify_hud_dof.mjs`); staged for zero-flash Wi-Fi RAM test (`H1..H6`).

---

## 1. How the E-M5 II Live-View Display Is Controlled and Written To

The camera's OSD UI uses Genifa (`GScreen`, `GPanel`, `GControl`, `GLabel`) on an **800×600 / 640×480** logical canvas (OSD Plane 2 for shooting overlays). Earlier notes (`notes/25 I`) assumed Panel 10 used only `0x8003` image widgets and would require a custom 2–4 KB RLE `0x03` glyph renderer; disassembly of `disasm/em5ii.db` plus live camera dumps (`O1..O4`, `EVP2`) showed that Panel 10 already hosts six native **`GLabel` (`class 0x8010`)** text widgets with built-in multi-line UTF-16 rendering and 1-px black outline.

### 1.1 `GScreen` and Live-View Shooting Panel 10 (`class 0x600a`)

| Symbol / Address | Role | Details |
|---|---|---|
| `0x615e9b58` (`GetGScreen` `0x60bdc5f1`) | `GScreen*` singleton | Returns `0x619bf8dc` on camera (`O4`, `EVP2`) |
| `*(u16*)0x615f7be0` (`sub_60cedba6`) | Active panel ID | `10` (`0x0a`) = Live-View shooting screen |
| `GScreen + 0x548` | Modal overlay slot | `0x00000000` during normal Live View (`EVP2` camera dump); **not** the active panel pointer |
| `GScreen + 2080` (`0x820`) | Root panel container | `GScreen::GetPanel` (`vtable 0x60df6408 + 540` = `0x60bebe90`) returns `GScreen + 2080` |
| `GPanel::GetChild` (`0x60bb9838`) | Lookup child by ID | `GPanel_GetChild(GScreen + 2080, 11)` returns the live **Panel 10** instance (`vtable 0x60eb5ba0`) |
| Panel 10 (`class 0x600a`) | LV shooting panel | Ctor `0x60c331ac`, dtor `0x60c331e8`, `CreateChildren` `0x60c33267` (`153` stock children at `0x615efb48` / ROM `0x601eb608`) |

### 1.2 Creating, Attaching, and Writing `GLabel` (`class 0x8010`) Widgets

A `GLabel` is controlled completely through stock GUI functions in main firmware (block `00`), without touching the separate OSD firmware block:

1. **Instantiate:** `CreateInstance(d0=0x8010, d1=panel, a1=descriptor)` (`0x60bdc608`, `[d2,a2,a3],24`) allocates the `176`-B `GLabel` object (vtable `0x60dfa594`) and runs `GLabel::ImportProperty` (`0x60bf3a57`).
2. **Attach & Initialize:** `GPanel::AddChild(a0=panel, a1=widget)` (`0x60bb9761`, `[a2],8`), then `GControl::OnCreate(a0=widget, a1=panel)` (`0x60bbb0c3`, Panel/GLabel `vtable + 148`, called directly via `call` or `calls`).
3. **Write UTF-16 Text:** `TEXT_SETTER(a0=widget, a1=utf16_str)` (`0x60bf4071`, `[d2,d3,a2,a3],24`).
   - Compares `utf16_str` against `*(widget + 0x9c)` via `wcscmp` (`0x60bb4109`) first and **returns immediately** if unchanged (zero heap allocation, zero dirty-rect invalidation, zero flicker).
   - `GDrawCaptionString` (`0x60bbd00c`) natively splits on `\n` (`0x000a`) and `\r\n` (`0x000d, 0x000a`), so a single `GLabel` renders stacked multi-line text (`"FD\n27.0\ncm"`).
4. **Show / Hide:** `SetVisible(a0=widget, d0=0|1)` (`0x60cd8f7c`, `[d2,d3,a2],16`).

### 1.3 `GLabel` (`0x8010`) 92-Byte Descriptor Layout

Cloned from stock multi-line Panel 10 `child[124]` (`0x60eb578c`):

| Offset | Type | Value | Meaning |
|---|---|---|---|
| `+0x00` | `u16` | `0x8010` | `GLabel` class ID |
| `+0x02` | `u16` | `251` / `252` | Custom child widget IDs (above stock `1..246`) |
| `+0x04` | `u32` | `rect_ptr` | Pointer to `2 × 8`-B `{s16 x, s16 y, s16 w, s16 h}` layout rects |
| `+0x08` | `u32, u32` | `9, 0x60eafe44` | Layout flags & stock 8-B zero margin struct |
| `+0x10` | `u16` | `2` | OSD Plane 2 |
| `+0x12` | `u16` | `0` | String resource ID (`0` = dynamic text only) |
| `+0x18..+0x23` | `3 × u32` | `22, 15, 15` | `GCaption` style/foreground white (`15`) |
| `+0x24, +0x25` | `u8, u8` | `0, 0` | `cap+12` H-align (`0`=left, `1`=center, `2`=right); `cap+13` V-align (`0`=top, `1`=middle) |
| `+0x30` | `u16` | `1` | Font resource ID (`1` = stock UI font) |
| `+0x34` | `u16` | `7` | Outline color / style |
| `+0x3c` | `u8` | `1` | Enable 1-px dark text outline |
| `+0x3e` | `u16` | `2` | Multi-line vertical spacing (`px`) |

Widget coordinates (`640×480` Panel 10 space):
- **`FD` label (`id 251`):** `(84, 198, 96, 82)` — stacked right beside `ISO` (`x=13..75, y=206..294`).
- **`DoF` label (`id 252`):** `(84, 282, 96, 82)` — stacked directly below `FD`, clear of bottom bar (`y=376..480`).

### 1.4 GUI Event Loop Driver & Lazy Widget Lifecycle

Every GUI event passes `call 0x60cec1d1,[d2,a2,a3],168` at **`0x60bb43dc`** (`sec4`).
Camera dump `EVP2` (`10 s` in Live View) confirmed event code **`0xf001`** ticks steadily at **~6.6 Hz** (`66` events in `10 s`) while `*(u16*)0x615f7be0 == 10`.

Instead of modifying boot-time `CreateChildren`, `hud_dof.s` lazily creates & attaches both `GLabel`s on the first `0xf001` tick after `LOOKS.BIN` loads (`BSS_PACK_PTR != 0`), caching `(panel_ptr, fd_widget, dof_widget, last_dist, last_fl2, last_av, vis_state)` in **`P + 7360..7391` (`32 B`)**. If Panel 10 is destroyed and recreated (e.g. menu/playback round-trip), `panel_ptr != *(P + 7360)` triggers automatic re-creation on the next LV tick.

---

## 2. Camera-Verified Optical Sources & DoF Math

Verified on-camera via read-only `O1..O4` and `EVP2` (`20 mm` prime):

| Quantity | Source | Camera Observation | Notes |
|---|---|---|---|
| Focus distance $s$ | `*(*(0xa1c00608) + 0x0c)` | `0xffffffff` pre-AF (`O1`), `3660 mm` post-AF (`EVP2`) | `u32` mm; `0` / null `lens_ptr` hides HUD |
| Focal length $f$ | `GetEffFocalHalfMm()` (`0x60175c01`) | `38` = `19.0 mm` (`eff`) on `20 mm` prime | Units are **half-mm** (`2 * f_mm`); `0xa1c1371c` stays `0` on primes |
| Aperture $N$ | `PROP_GET(0xa03a, 0, 0)` → `AvToF256()` (`0x605d5d9d`) | `1194` (`0x04aa`, $Q8.8$ $A_v = 4.664$) → `1280` (`f/5.0`) | `AvToF256` returns `256 * N` |

Integer DoF with MFT circle of confusion $c = 0.015\text{ mm}$ (`4267 = round(256 * 1000 / (4 * 15))`):
- $H_{\text{mm}} = \frac{\text{fl2}^2 \cdot 4267}{N_{256}} + \frac{\text{fl2}}{2}$
- $D_{\text{near}} = \frac{s (H - f)}{H + s - 2f}$, $D_{\text{far}} = \frac{s (H - f)}{H - s}$ (64-bit `mulu` + `div64_32`, no 32-bit overflow), $\text{DoF} = D_{\text{far}} - D_{\text{near}}$ (or `INF` if $s \ge H$ or $s = \text{0xffffffff}$).

---

## 3. Section Allocation & Verification

- **Code (`938 B`):** `sec4` dead debug-shell string `0x60d94ae8` (`"aud device driver debugging tools"`, `989 B`, kept `"aud\n\0"`, code at `0x60d94af0`).
- **Descriptors (`216 B`):** `sec4` dead debug-shell string `0x60dabd72` (`"movp trace"`, `916 B`, kept `"movp\n\0"`, `.rodata` at `0x60dabd78`).
- **Emulator (`node cc_profiles/verify_hud_dof.mjs`):** **9/9 PASS** (`K_ROM` mapped, `P+7360..7391` write-isolated, register/SP/filter-`d0` preserved).
- **Build & Stage (`python cc_profiles/build_hud_dof.py`):** produces `cc_profiles/build/hud_dof/hud_dof_L6h.bin` and 6 delta blocks (`Q1..Q6`, enabling `0x60bb43dc` last) for zero-flash Wi-Fi RAM testing.

---

## 4. RAM test 2 (2026-12-08): reached, but Panel 10 not found

Build 79b1ed5 (event code saved before the filter, descriptor `+0x14 = 0`, stale-panel / leak fixes, debug
markers). `hud_session.py`: D1–D6 = L6h, H1–H6 loaded (`0x0000`), two heap snapshots; user: **not shown** on LCD
or EVF. `hud_read.py`: P = `0xa1468b00`; **dbg[0] = 1** (hud_update reached on `0xf001` ticks: the event fix
works), **`GPanel_GetChild(GScreen + 2080, 11)` = 0**, so it returned before creating anything (the HUD words at
P+7360..7391 still hold the buffer's old contents). The §1.1 claim that this call returns Panel 10 is wrong.

- `GPanel_GetChild` (`0x60bb9838`) walks the container's child list (vtable +440) and compares each child's
  `GetID` (vtable +8 = `movhu (6,a0)`, the u16 at +6) with `d0`.
- Panel 10 (vtable `0x60eb5ba0`) is made by the GUI factory `0x60bdce33` (ctor `0x60c331ac`); its ID comes from
  the descriptor bytes passed to `0x60bb5365` and it is attached with `0x60bb95d7` to the parent the factory was
  given: not necessarily `GScreen + 2080`, and not necessarily ID 11.
- The panel object is not in the dumped heap ranges (`0xa1400000..0xa1500000`, `0xa15d0000..`); `GScreen` is at
  `0x619bf8dc`, so the GUI objects likely live around `0xa19b0000..`.

Next: a read-only dump of that region in live view to find the Panel 10 object (vtable `0x60eb5ba0`), its ID (+6)
and who points to it (its parent's child list); then fix the lookup. If labels added after the panel is built
still do not draw, switch to fenykl's way (attach during the panel's create via its vtable).

**GUI memory dump (2026-12-08, live view, read-only, `firmware/gui_dump_20261208`):** Panel 10 is the object at
`0x619ce6bc` (vtable `0x60eb5ba0`, class `0x600a`, **ID 11** at +6, parent `GScreen` `0x619bf8dc` at +0x14).
`GScreen + 412` points to it: that field is what `GScreen`'s vtable **+536** getter returns (`0x60bb6998`,
`mov (412,a0),a0`); vtable +540 returns the root container `GScreen + 2080`, which does not list Panel 10, hence
the 0 in RAM test 2. Its child widgets (150 refs) carry the panel at +0x14 and their stock descriptor pointers
(`0x60eaf…`). `hud_dof.s` now takes the panel from `GScreen + 412` (vtable check kept); emulator 10/10.

## 5. RAM test 3 (2026-12-08): **shown on the camera**

Build e520618 (panel from `GScreen + 412`). P = `0xa1464ac0`, dbg[0] = 4 (drawn and made visible), panel
`0x619ce6bc`, labels `0x619f6a7c` / `0x619f6b9c`. Screenshots `SHOT0046`–`0048` (our Screenshot button):
"FD / 2.15" and "DoF / 70.2" beside ISO on the LCD. The camera went off normally (no crash). Two faults:
- **Old digits not erased** (new text drawn over the old): descriptor `+0x14` is the label's **background colour**.
  0 = no background painted. Stock live-view labels 216/217 use **194**, a transparent palette entry (plane 2
  `(1,1,1,a0)`), so the label clears its rect before drawing. (The first build's 22 is opaque white.)
- **Layout:** the unit line was cut off (rect 82 px for 3 lines of the 32-px UI font, spacing 2). Every stock
  GLabel uses font 1 (1,599 descriptors), so fenykl's 2/3-size LV style (stock digit images) is not available to
  a GLabel; `+0x18` is the text colour (22 white, 25 light grey), not a size.

**Build 4:** background 194, line spacing 0, rects (100, 200, 72, 96) / (100, 300, 72, 96) (fenykl: x 100, FD y 233,
DoF y 307 with its smaller font), and fenykl's `main_fmt_dist`: "inf"; < 100 mm "<n>\nmm"; otherwise three
significant digits rounded half up with carry, units cm .1 / m .01 / m .1 / m / km .01 / km .1 / km / km ×10; FD and
DoF formatted alike. D_far now goes to "inf" when its quotient would not fit 32 bits. Emulator 11/11 (new: descriptor
values, ten formatting cases from 99 mm to 4290 km).

## 6. RAM test 4 (2026-12-08): layout right, digits still overlaid

Build fe75e5e. `SHOT0049`/`0050`: three lines fit ("FD / 9.80 / m", "DoF / 30.0 / m"), x 100, beside ISO; but old
digits are still not erased, so background 194 alone does not clear them. `TEXT_SETTER` (`0x60bf4071`) frees the
label's cached text bitmaps (`0x60bb5840`, +56 / +60) and calls the label's own Invalidate (`0x60bbb834` = GLabel
vtable +168, `0x60bb50ea`): the label redraws, nothing underneath is repainted. The stock show/hide path
(`0x60bb4b45`) calls vtable +168 with `d0 = 1, a1 = 0`. **Build 5:** after setting the texts, call **Panel 10's**
vtable +168 (`0x60bb50e5`) with `d0 = 1, a1 = 0`, so the panel repaints (as fenykl's image swap makes it do).
Emulator 11/11 with the real vtable mapped (one panel invalidate per change, none when unchanged).

## 7. fenykl's overlay, mapped to the E-M5 II (2026-12-08)

fenykl (atx/fenykl, `sdk/lib/hud.c`, `hud_em10ii.c`, `hud_rle.c`, `docs/hud.md`; read via web) does not use text
labels. Each readout is an **image item** (class `0x8003`) made from a copy of the info panel's ISO item, created
**inside the panel's own build**, showing a bitmap that fenykl renders itself; changing the image makes the GUI
repaint the item (erase included). Its pieces and ours:

| fenykl (E-M10 II) | E-M5 II 4.1 | Status |
|---|---|---|
| GUI app `*FW_GUI_APP`, panel at app + `0x19C` | GScreen `0x619bf8dc`, + 412 = Panel 10 (camera) | same offset: confirmed |
| info panel vtable `0x60C9801C` | Panel 10 vtable `0x60eb5ba0` | known |
| OnCreate slot vtable + `0x1A8` (`0x60C981C4`) | word `0x60eb5d48` = `0x60c33267` (CreateChildren) | static |
| destroy slot vtable + `0x98` | word `0x60eb5c38` = `0x60beb7bc` | static |
| app OnMessage, app vtable + `0x198` | GScreen vtable `0x60df6408` + `0x198`: word `0x60df65a0` = `0x60be2243` | static |
| attach: widget vtable + `0x94` | `0x60bbb0c3` (GControl), Panel `0x60bea860` | used by our build |
| `fw_gui_widget_create(app, 0x8003, panel, rec)` | `CreateInstance` `0x60bdc608` (d0 class, d1 parent, a1 record) | used (GLabel) |
| `fw_gui_container_append` | `GPanel_AddChild` `0x60bb9761` | used |
| ISO record `0x60C95AAC` (0x58 B, type `0x8003`, id `0x91`) | ISO items on Panel 10: "ISO-A" id 159 `0x60eb3528` (19, 206, 50, 38), value id 161 `0x60eb35d8` (13, 256, 62, 38) | static |
| record +0x34 mode 2, +0x35 count, +0x38 list (8 u16 per image: bg `0xFFFF`, …, image id at [6]) | same layout: id 159 list [`0xFFFF`,0,0,0,0,0,**310**,0]; id 161 has 25 images (ISO values **1210, 1211, 1212…**, one whole image per value) | static |
| `fw_gui_image_set_handle(obj, &handle, 0)`: invalidates, GUI repaints | to find (image-item method) | open |
| image table `FW_GUI_IMAGE_TABLE` → record (type `0x0E`, +0x10 bitmap, fmt `0x03` RLE) | to find | open |
| LV digit images 1120–1132, "." 1871 | different ids here (ISO values are whole images 1210…) | open |
| `gpi_get_glyph` (fmt `0x09` glyphs) for letters | to find (`vgcFontState_*` family) | open |
| `fw_gui_post(0x7E47)` + app OnMessage handler | `GuiCallerImp::GESetEvent` (`0x60bad0xx`) | open |
| renderer (2/3-scaled UI glyphs, outline, RLE encoder), 55 KB pool | none: we have no C compiler (binutils only), P is 8 KB | the big part |

**Options.** (A) Full port: vtable-slot hooks + image items + our own renderer and RLE encoder in assembly, buffers in
`scheap_phyalloc` blocks; the most work. (B) Hybrid: keep the static words ("FD", "DoF", units) as GLabels (static
text never needs erasing) and show the changing digits with image items that select **stock digit images** by list
index, no renderer at all, provided the firmware has per-character LV digit images (to find in the image table).
Either way the items are created in the panel's own build (OnCreate slot), as fenykl does.

## 8. Hybrid B: the stock digit widget (2026-12-08)

Panel 10's shutter speed (id 43), aperture (45), exposure compensation (46), time (92) and frames left (93) are
**class `0x8013`** widgets (vtable `0x60df883c`), a text widget that draws in the factory live-view digit style and
is redrawn (and erased) by the GUI as values change. Descriptor 24 B, e.g. shutter `0x60eb2c48`: `{0x8013, id,
rect*, 1, key*, 2, 0, style 0x27, 5}` (aperture: style `0x27`, `4`; time `0x0e`, `8`). **SetText = vtable +0x240,
`0x60bef5d0`** (a0 widget, a1 UTF-16; compares with the current string at +132 and returns if unchanged). Also
found: image items (class `0x8003`, vtable `0x60df8abc`): **SetIndex = vtable +0x274, `0x60bf05cb`** (byte +132, below
the count at +131), list at +136 (16 B per entry, image id at +12), image lookup by id `0x60bc57a3`
(`*(0x615f553c) + 4 * id`, a RAM table). Stock Panel 10 already uses widget **ID 251** (a `0x8013`), so our IDs move to
**496–501**.

**Build 6 (hybrid):** per readout a GLabel header ("FD" / "DoF", set once, never changes) and two digit widgets (value,
unit), stacked at x 100: FD 200 / 232 / 265, DoF 300 / 332 / 365. Values use fenykl's formatting; "inf" and the
units go to the digit widgets too (whether its font has letters is the open question this test answers). The panel
invalidate of build 5 is dropped. Emulator 11/11 (six widgets, IDs, layout, texts, dedup, hide, panel recreate).

## 9. RAM test 6 (2026-12-08): factory digits, clean redraw; units not in the digit font

Build 601e7c8. `SHOT0051`–`0053`: "FD" / **3.26**, DoF **11.3**; FD 5.29 / DoF 6.64; FD 42.0 / DoF 30, in the same
live-view digits as the shutter / aperture readouts, **redrawn cleanly as focus changes** (no overlay). The unit line
shows **solid yellow boxes**, one per character ("m" one, "cm"/"mm" two): the `0x8013` font has no letters (missing
glyph = filled box), so "inf" would also be boxes. P = `0xa1474bc0`, six widgets `0x619f04bc..0x619f0bbc`.

## 10. The factory images (2026-12-08)

Image table at `*(0x615f553c)` = **`0xa2cc2e58`** (RAM; entries point to records at `0xa24e..`–`0xa2ff..`). Three
read-only sessions dumped `0xa15f5400` (pointer), `0xa2480000..0xa2f00000` (images); `cc_profiles/gui_images.py`
decodes them. Record (20 B) and bitmap are **exactly fenykl's**: `{u16 0x0E, w, h, 8, u32 0, u32 size, u32 bitmap}`,
bitmap = header (h-1, w-1, fmt `0x03`) + 10-bit RLE codes, six per u64. Same IDs as the E-M10 II: **LV digits
1120–1132** (13×22: "-", 1–9, 0, ":", "+"), "." **1871** (6×22); 310 = "ISO / AUTO" (50×38), 1236–1254 "ISO-A <n>".

Letters among the stock images (no "m", "cm", "km", "o" or infinity): "TC" 3679, "NDF" 3680, **"DF" 3681** (small
white caps, the timecode labels), **"mm" 1060 / 2324 / 3525**, "ch" 2315, large "F" 967 / 1959, "K", "L", "M"… in
2917–2963 (large, thin). So "FD" can be cut from "DF", and "m" from "mm"; "DoF", "cm", "km" and "inf" have no stock
letters.

## 11. Build 7: fenykl-style letters as image items, digits as the factory digit widget (2026-12-08)

Per readout: header **image item** ("FD" / "DoF"), value **digit widget** (`0x8013`), unit **image item** with five
entries (mm, cm, m, km, inf), chosen with `SetIndex` (`0x60bf05cb`). The letter images are rendered offline in
fenykl's LV style from the camera's own UI font (`cc_profiles/lv_text.py`) and packed by `tools/make_hud_bin.py` into
**`E118MOD/HUD.BIN`** (3,128 B, local only: derived from Olympus glyphs). The HUD reads it once (`fsize`,
`scheap_phyalloc(4096)`, `fopen`, `fread`, `fclose`, magic "HUD1", 7 images), turns record bitmap offsets into
addresses and fills a handle word per image, then gives each image item its handles with the item's **SetHandle**
(`0x60bf0827`: a0 item, d0 entry, a1 handle = address of a word holding the record address; stores it in the item's
32-slot array at +172 and redraws if that entry is shown). Without HUD.BIN the HUD stays off for the boot.
Layout = fenykl's: x 100, rows 21 px apart (FD 233 / 254 / 275, DoF 307 / 328 / 349). Infinity: empty value and the
"inf" unit image. The number formatter moved to a third cave, sec2 "mvr ctrl debug commands" (`0x6064ac20`, 200 of
301 B). Code 914 / 981 B, data 752 / 910 B; 8 RAM-test blocks. Emulator 14/14 (file load and fix-ups, six widgets,
handles, unit indices, the ten formatting cases, hide, panel recreate, P writes in P+7360..7427).

**RAM test 7 (2026-12-08): not shown.** P = `0xa145ca40`, dbg[0] = 2 (Panel 10 found, `0xf001` ticks), but the load
state at P+7424 held old heap bytes ("BA3 " = `0x20334142`), so HUD.BIN was never read. **P is not cleared when
allocated**; earlier builds only worked because their state checks happened to treat garbage as "new panel". Build 8
zeroes P+7360..7427 on first use and marks it "HUDS" at +68 (code 944 / 981 B); the emulator now starts from garbage
state (15/15).

## 12. Branches: text HUD kept, bar HUD next (2026-12-08)

The text HUD (sections 1–11: "FD" / value / unit and "DoF" / value / unit, letters from `E118MOD/HUD.BIN`) is kept
as tag **`hud-text-build8`** (commit 58c6cbd, also the tip of branch `hud-focus-dof`). To rebuild it:
`git switch --detach hud-text-build8`, then `python -I tools/make_hud_bin.py` and `python -I cc_profiles/build_hud_dof.py`
(test: `node cc_profiles/verify_hud_dof.mjs`; RAM test: `cc_profiles/hud_session.py`). Open point for that version:
the camera restarted when the session's first card write began (RAM test 8); suspect: reading HUD.BIN from the
GUI task.

Branch **`hud-dof-bar`** replaces it with a focus-distance bar (scale numbers in the factory digit widget, the bar,
depth-of-field span, focus marker and infinity mark drawn by our code into one image item's bitmap; no card file).

## 13. The distance bar (branch hud-dof-bar, 2026-12-08)

Nine Panel 10 widgets: the **bar** (image item, ID 496, 400 × 12 at x 120, y 398), our **∞ mark** (image item, 497,
21 × 12, static record in the code) and **seven labels** 0.5 1 2 3 5 10 30 (factory digit widgets 498–504, y 374, text
set once). Scale: x = (32 log2(s mm) − L0) · 360 / LSPAN for 0.25–30 m (leading bit + 5-bit fraction table), infinity
at x 390; constants, label positions and the ∞ bitmap come from `tools/make_hud_bar_data.py` →
`cc_profiles/hud_bar_data.inc`. The ∞ is our own drawing (lemniscate, anti-aliased in the factory digit colours), so
the build contains no Olympus artwork and needs **no card file**.

The bar bitmap (fmt 0x03, 12 rows: focus mark white 22 on all rows, track edge black 16 on rows 2 and 9, track
translucent 17 with the depth of field in blue 51 on rows 3–8) is written by our code into one of two buffers in a
4096-B `scheap_phyalloc` block (records at +0 / +20, handle words at +40 / +44, bitmaps at +64 / +1856) and handed to
the bar item with SetHandle; alternating buffers make each change a new handle. Depth of field as before (c = 0.015
mm): focused at infinity → near = H; far = infinity when s ≥ H or the quotient overflows; aperture unknown → focus
mark only. State P+7360..7471 (zeroed once, "HUDB" at +108).

Caves: code 978 / 981 B (sec4 "aud"), scale / colour / RLE writer / divide 298 / 301 B (sec2 "mvr ctrl"), widget
table and label texts 144 / 152 B (sec2 **"mvr out debug commands"**, `0x6064af00`, new), descriptors and ∞ 784 / 910 B
(sec4 "movp"). 9 RAM-test blocks. Two assembler lessons: a leaf that uses `mulu` / `divu` must return with
`ret [],0`, not `retf` (mdr is the return address); and in GAS `-` binds looser than `|` / `<<` (a header constant came
out wrong until parenthesised in an `.equ`). Emulator 13/13: the bar bitmaps are decoded and compared pixel by pixel
with the reference scale for 11 focus / lens / aperture cases.

**RAM test 9 (2026-12-08): the bar works on the camera.** P = `0xa1430780`, nine widgets, buffer `0xa1484cc0`;
`SHOT0054`–`0057`: the bar with the blue depth-of-field span and white focus mark follows focus and aperture (f/2.2
near 0.5–1 m: short span; f/16: span to infinity); labels and ∞ in place; the camera stayed up through the
snapshot's 1.5 MB of card writes (no file is opened from the GUI task any more). User: "a very good first start";
the numbers are a little big; "30" and ∞ touch. **Build 10:** labels in digit style `0x0e` (the clock's smaller
digits), ∞ 17 × 10 moved 6 px right; emulator 13/13.

**RAM test 10 (2026-12-08):** `SHOT0058`–`0060`: smaller labels (style `0x0e`), ∞ clear of "30"; but the "." of
"0.5" is a yellow box: the clock style has no decimal point. Digit-widget styles in the firmware (24-B descriptors):
`0x1` (438), `0x27` (Panel 10 shutter / aperture / EV, 33 px), `0x2b` (shutter / aperture / EV in a compact 22-px row),
`0x0e` (clock), `0x0f` (frames left), `0x1f` (14 px), `0xa`, `0xb`, `0x10`, `0x11`, `0x19`, `0x1d`, `0x21`, `0x22`,
`0x28`, `0x29`. **Build 11:** labels in `0x2b` (aperture values need "." and "+").

**RAM test 11 (2026-12-08):** `SHOT0061`–`0062`: style `0x2b` has a "." but the user prefers the `0x0e` digits
("previous font was better ... just need to solve the decimal"), and the bar should be symmetric on the screen.
**Build 12:** labels back in `0x0e`; "0.5" is three widgets: "0", our dot image and "5". The dot is the bottom dot of
the clock's ":" (`SHOT0060`: 3 × 3, white centre and edges, grey corners, black outline), drawn as a 5 × 5 fmt 0x03
record with its ink on the digits' bottom row (`LAB_Y + 17..19`). The bar is 480 px wide (x 120–600, the same 120-px
margin on both sides of the 720-px screen): scale 0..450, ∞ at 470; 12-px label advance. 11 widgets (IDs 496–506),
8 KB buffer (two 2112-B bitmaps), state P+7360..7479 ("HUDB" at +116). New data cave: sec2 "mdet debugging tools"
(`0x6062fded`, 132 B, one reference, unchanged in L6h) holds the label texts and the dot (`.rodata3`, 100 / 125 B).
Emulator 13/13 (the dot's pixels and placement are checked).

**RAM test 12 (2026-12-08): build 12 works.** P = `0xa146cb40`, 11 widgets, buffer `0xa14347c0`; snapshots at 9.6 m
f/2.0 and 4.3 m f/3.2 (x focus 343 / 265). `SHOT0063`–`0068`: clock-style labels with the dot of "0.5" on the
baseline, matching the digits; the bar spans x 120–600, 80 px in from both edges of the live image (40–680); the DoF
span follows focus and aperture (f/1.7 near 2–3 m: short; f/3.2 at 4–5 m: ~3–10 m). Camera stayed up through both
snapshots.

**Builds 13–14 and RAM test 13 (2026-12-08):** ∞ centred over the bar end (more room after "30"); focus mark 3 px
(`xf - 1 .. xf + 1`; `div64_32` moved into the `.rodata` cave to make room in `.text2`). RAM test 13: P = `0xa1490d80`,
11 widgets; `SHOT0069`–`0076`. **The EVF layout differs:** no black side bands, and the right-hand icon column moves in to
x ~575 (`FHD F` / `50p` at y 359–390), on top of "30" and ∞ (`SHOT0074`–`0076`). The two rects in every stock
descriptor are not an LCD / EVF pair (they match in 151 of 152 Panel 10 widgets). **Build 15:** bar x 160–560 (400 px,
still 120 px in from both edges of the LCD's live image, x 40–680): scale 0..370, ∞ mark at 394; "30" ends at x 542,
∞ at 569. Emulator 13/13. (The first try of this test ended when the battery ran flat.)

**Build 16 and RAM test 14 (2026-12-08): works on the LCD and in the EVF.** Focus mark in the style of the exposure
pointer box (firmware image 1089, 4 × 5 white with a black outline; the exposure scale's centre glyph is part of image
1288, not an image of its own): 4 px white (palette 4) in rows 3–8 with black sides, closed by the track's edge rows,
6 × 8; drawn in our bitmap. P = `0xa1484cc0`, both snapshots (6.3 m f/10, 7.1 m f/11). `SHOT0077`–`0079` (LCD):
the box reads clearly over the blue span. `SHOT0080` (EVF): "30" and ∞ now end left of the movie icon (gap ~5 px).

**Known issue (flashed L6i, 2026-12-08):** the INFO display-mode toggles do not hide or show the bar; it stays
visible whenever there is lens data. Fix planned with the plugin work: follow a stock readout's IsVisible
(vtable +80), see [notes/31](31-plugin-roadmap.md).

**L6i1, labels "J" (2026-12-09).** Mock-ups compared the current scale, a 0.1 m start, Fuji-style equal gaps and
unit placements; chosen for now (no new code): the same log scale with **2.5 replacing 2 and 3**, and **∞ with "m"
under it**, centred over the bar end. The firmware has "m" only inside its "mm" image (ID 3525, focal-length
readout), so the "m" is our own drawing in the same style, combined with our ∞ into one 17 × 21 image. 12 widgets
(a second decimal point); data only, in two more help texts (`.rodata4` `---rec write commands---`, `.rodata5`
`sync upd osdm`); state P+7360..7483. Emulator 13/13. RAM test 15 (P = `0xa149ce40`, `SHOT0081` LCD, `SHOT0082`
EVF): labels and unit as designed, clear of the EVF icons. Flashed 2026-12-09 as ladder step L6i1: PASS (user:
perfect; with focus peaking it works very well). The equal-gap 1-2-5 design ("G") stays the plan for the plugin
version (notes/31).

**L6n lens gate (2026-12-16).** With a manual lens (no electronic contacts) the lens record at `*(0xa1c00608)` stays
in place with stale data, so the bar kept drawing. `hud_update` now gets the record through the stock
`lens_info_get(0)` (`0x6014ff1b`), which returns null unless `0x60147f84(0)` finds lens 0's connection word
`0xa1c00364` non-zero; null takes the existing hide path. 2 bytes more in the `aud` cave (980 / 981 B).
`verify_hud_dof.mjs` 17/17 (new 7b–7e: lens back, manual lens with a stale record hides, no calls while manual,
reattach draws). om-emu on the booted firmware (E118 S-LENS now sets the word, yogihybo/om-emu
`e118-lv-lens-focus` `4bb845f`): word 1 → bar shown, lens picker "No lens" → 0 → hidden, 25 mm F1.8 → shown.
RAM test (sectors `0xa0d94a00` / `c00` / `e00`, `LG0U`–`LG2U`): before-dumps equal flashed L6n, after-dumps equal
the gated build, the connection word read `01 00` with an electronic lens; user: bar shows, hides on a manual lens,
returns on the electronic lens. PASS.

**Fixed: "P" flash when the bar first appears (seen 2026-12-16, present since L6i).** The first time the bar
appeared a cropped "P" showed for a moment before the blue bar. Every image widget is created with `list_one`'s stock
image 1147 (the mode letter P, 54 × 54) as its placeholder; the ∞ and dots get our handle at creation, the bar only
on its first render. No stock image is fully transparent (the two that looked blank in the 2026-12-08 image-table
dump have only their headers in it), so the bar gets our own: `clear_handle` → a 1 × 1 record whose one RLE code is
colour 0 (`.rodata3`, 30 B, now 124 / 125), and its widget table entry becomes kind 1 (static handle at creation),
as the ∞ and dots. Data only: the `.text` is the camera-tested gate. `verify_hud_dof.mjs` 18/18 (new 3d: the bar's
first handle is the 1 × 1 transparent image, then render's, both before any widget is shown; the old build fails
it). om-emu on the booted firmware: shown, hidden on "No lens", shown again. RAM test (five sectors: `0xa062fe00`,
`0xa064ae00`, `0xa0d94a00` / `c00` / `e00`; `PH0U`–`PH4U`): before-dumps equal flashed L6n, after-dumps equal the
build; user: no "P" on the first half-press, the lens gate still works. PASS. Updater 0x0000. L6n update `8920666cdbf98f5e…`.
Flashed 2026-12-16 as L6n with the lens gate: PASS (user: flashed and working).

## INFO: the bar on the standard screen only (L17e, 2027-01-01)

The user, testing L17d: the bar stayed on over the histogram, the level gauge and Image Only. Known since L6i (notes/31), with the rule the user set on 2026-12-09: the standard screen only.

- **The variable:** setting 28 (getter `0x602d6bc4`). The INFO key goes round 1 = standard, 0 = Image Only, 17 = histogram, 18 = level gauge (om-emu, by the key); 16 draws keystone compensation. Live view's builder `0x60ca0a39` reads the same
  setting for stills (844 when setting 44 = 1, movie). Movie mode is panel 11, where the bar never showed.
- **The change:** `hud_update` (`hud_dof.s`) shows the bar in live view only while setting 28 is 1, after the Distance Bar switch. The Preset MF screen (panel 240) comes before both tests and keeps its scale.
- **Checked in om-emu:** the whole set and `ext/infobar.mjs`. With the INFO key round twice, each of the other three screens is pixel for pixel the one with Distance Bar Off; the same in MF and P-MF; the Preset MF screen opened from Image Only keeps its scale.
- **Not checked:** highlight & shadow and a second custom screen (LV-Info can add them). **On the camera:** L17e flashed by the user 2027-01-01: the fix works.
